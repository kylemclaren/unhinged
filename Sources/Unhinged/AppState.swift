import AppKit
import Combine
import Foundation
import UserNotifications

@MainActor
final class AppState: ObservableObject {
    @Published var config: Config
    @Published var angle: Double?
    @Published var sessions: [LocalSession] = []
    @Published var handovers: [Handover] = []
    @Published var activity: String? {
        didSet {
            if activity == nil { updater.notifyHandoverIdle() }
        }
    }
    @Published var spriteStatus: SpriteRemote.Status = .unknown
    /// Whether this Mac has a Claude Code login to send along.
    @Published var hasClaudeLogin: Bool?
    /// Whether Sprites accepts Unhinged's SSH key.
    @Published var keyApproved: Bool?
    /// Shown while you approve the key at sprites.dev/auth/device.
    @Published var deviceCode: String?
    @Published var lastError: String?
    /// Cached git-repo check per working directory so the UI can flag non-git sessions.
    @Published var gitRepos: [String: Bool] = [:]
    /// When each project's warm copy on the Sprite was last refreshed.
    @Published var lastPresync: [String: Date] = [:]
    /// Latest inline peek summaries fetched from the Sprite per handover id.
    @Published var peekSummaries: [String: String] = [:]
    @Published var peekingID: String?
    // First-run setup (Setup.swift)
    /// Whether the claude command is on this Mac's PATH.
    @Published var claudeInstalled: Bool?
    /// Whether gh has a token to send along, so the agent can push.
    @Published var hasGitHubToken: Bool?
    @Published var notificationsAllowed: Bool?
    @Published var openAtLogin = false
    /// boat.dev: whether an API key is saved in the Keychain.
    @Published var hasBoatKey: Bool?
    /// The menu shows the setup pane (also shown on first run, until setup is finished).
    @Published var showingSetup = false

    let sensor = LidAngleSensor()
    let updater: UpdateController
    private let sleepWatcher = SleepWatcher()
    private(set) var engine: HandoverEngine
    private var updaterSub: AnyCancellable?
    private var timer: Timer?
    private var ticks = 0
    private var lidIsDown = false
    private var upTask: Task<Void, Never>?
    private var downTask: Task<Void, Never>?
    private var activityToken: NSObjectProtocol?
    private var presyncTask: Task<Void, Never>?
    private var gitChecksInFlight: Set<String> = []
    private var lastWarmUp = Date.distantPast
    /// Sessions in folders that are not git repositories stay on the Mac.
    private var notInGit: Set<String> = []

    var hasSensor: Bool { angle != nil }
    var away: [Handover] { handovers.filter { $0.isActive } }
    var recent: [Handover] {
        Array(handovers.filter { !$0.isActive }.sorted { $0.sentAt > $1.sentAt }.prefix(4))
    }
    var busySessions: [LocalSession] { sessions.filter(\.isBusy) }
    var eligibleBusySessions: [LocalSession] { busySessions.filter { gitRepos[$0.cwd] != false } }

    /// The menu bar mark gains a dot while work is moving or on the Sprite.
    var menuGlyph: MenuBarGlyph.State {
        activity != nil || !away.isEmpty ? .away : .home
    }

    init(startMonitoring: Bool = true) {
        let c = Config.load()
        config = c
        updater = UpdateController(startUpdater: startMonitoring)
        engine = HandoverEngine(config: c)
        handovers = engine.handovers
        updater.isHandoverInFlight = { [weak self] in self?.activity != nil }
        updaterSub = updater.objectWillChange.sink { [weak self] _ in
            self?.objectWillChange.send()
        }
        if startMonitoring { start() }
    }

    private func start() {
        NSApplication.shared.setActivationPolicy(.accessory)
        // A menu bar app must not be napped, or it misses the lid.
        activityToken = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiatedAllowingIdleSystemSleep], reason: "Watching the lid")
        wireEngine()

        timer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        sleepWatcher.willSleep = { [weak self] allow in
            Task { @MainActor in await self?.beforeSleep(); allow() }
        }
        sleepWatcher.didWake = { [weak self] in
            Task { @MainActor in self?.afterWake() }
        }
        sleepWatcher.start()

        refreshSessions()
        // First run: the menu opens on the setup pane (MenuView), which also asks for
        // notifications, with a reason.
        Task { await refreshSetup() }
    }

    private func wireEngine() {
        engine.onChange = { [weak self] list in
            Task { @MainActor in self?.handovers = list }
        }
    }

    func updateConfig(_ change: (inout Config) -> Void) {
        change(&config)
        config.save()
        engine = HandoverEngine(config: config)
        wireEngine()
    }

    // MARK: - The lid

    private func tick() {
        ticks += 1
        angle = sensor.angle()
        if ticks % 5 == 0 { refreshSessions() }
        // While work is away and the lid is open, watch the Sprite from the control plane,
        // which does not wake it.
        if ticks % 100 == 0, !away.isEmpty { Task { await refreshSpriteStatus() } }

        if ticks % 50 == 0 { keepWarmCopies() }

        guard let a = angle else { return }
        // The lid is on its way down: open the SSH connection (and wake the Sprite) now,
        // so the hand-over does not wait for it at 45°.
        if !lidIsDown, a < config.closeAngle + 30, !busySessions.isEmpty,
           Date().timeIntervalSince(lastWarmUp) > 60 {
            lastWarmUp = Date()
            let remote = engine.remote
            Task.detached { _ = await remote.run("true", stdin: nil, timeout: 20) }
        }
        if !lidIsDown, a < config.closeAngle {
            lidIsDown = true
            Log.write(String(format: "lid at %.0f°: closing", a))
            if config.autoHandover { handOverBusy() }
        } else if lidIsDown, a > config.openAngle {
            lidIsDown = false
            Log.write(String(format: "lid at %.0f°: open", a))
            bringEverythingBack()
        }
    }

    /// The Mac is about to sleep. If the sensor did not start a hand-over (no sensor, or the
    /// lid shut very fast), start one now; macOS waits for us.
    private func beforeSleep() async {
        if upTask == nil, config.autoHandover, !ClaudeSessions.live().filter(\.isBusy).isEmpty,
           hasSensor ? lidIsDown : clamshellClosed() {
            handOverBusy()
        }
        await upTask?.value
    }

    private func afterWake() {
        let lidOpen = hasSensor ? (sensor.angle() ?? 0) > config.openAngle : !clamshellClosed()
        if lidOpen {
            lidIsDown = false
            bringEverythingBack()
        }
    }

    // MARK: - Actions

    func handOverBusy(only sessionId: String? = nil) {
        guard upTask == nil else { return }
        let targets = ClaudeSessions.live().filter { sessionId == nil ? $0.isBusy : $0.sessionId == sessionId }
        guard !targets.isEmpty else { return }
        upTask = Task {
            activity = "Handing over to the sandbox…"
            await presyncTask?.value
            for s in targets {
                guard await Git.toplevel(s.cwd) != nil else {
                    if notInGit.insert(s.sessionId).inserted {
                        Log.write("[\(s.title)] not in a git repository; it stays on this Mac")
                    }
                    continue
                }
                do {
                    let h = try await engine.sendAway(s)
                    notify("\(s.title) is in the sandbox", h.note ?? "Claude keeps working while the lid is shut.")
                } catch {
                    lastError = error.localizedDescription
                    notify("Could not hand over \(s.title)", error.localizedDescription)
                }
            }
            activity = nil
            upTask = nil
            refreshSessions()
        }
    }

    /// While Claude is busy here, refresh the Sprite's copy of its project every few minutes.
    private func keepWarmCopies() {
        guard config.keepWarmCopy, presyncTask == nil, upTask == nil, downTask == nil,
              !lidIsDown, keyApproved == true else { return }
        let due = busySessions.filter {
            !notInGit.contains($0.sessionId) &&
            Date().timeIntervalSince(lastPresync[$0.cwd] ?? .distantPast) > config.warmCopyInterval
        }
        guard !due.isEmpty else { return }
        let engine = self.engine
        presyncTask = Task {
            for s in due {
                lastPresync[s.cwd] = Date()
                if await Git.toplevel(s.cwd) == nil { notInGit.insert(s.sessionId); continue }
                do { try await engine.presync(s) } catch {
                    Log.write("[\(s.title)] warm copy failed: \(error.localizedDescription)")
                }
            }
            presyncTask = nil
        }
    }

    func bringEverythingBack() {
        guard downTask == nil else { return }
        downTask = Task {
            await upTask?.value
            let targets = engine.active.filter { $0.state == .away || $0.state == .returning }
            if !targets.isEmpty { activity = "Bringing the work back…" }
            for h in targets {
                for attempt in 1...8 {
                    do {
                        let report = try await engine.bringBack(h)
                        var body = report.message
                        if let s = report.summary?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty {
                            body += "\n" + String(s.prefix(220))
                        }
                        notify("\(h.title) is back on this Mac", body)
                        if config.resumeOnReturn { engine.resumeLocally(h) }
                        break
                    } catch is Unreachable {
                        Log.write("[\(h.title)] Sandbox not reachable yet (try \(attempt))")
                        try? await Task.sleep(nanoseconds: 4_000_000_000)
                    } catch {
                        lastError = error.localizedDescription
                        notify("Could not bring back \(h.title)", error.localizedDescription)
                        break
                    }
                }
            }
            activity = nil
            downTask = nil
            refreshSessions()
        }
    }

    func bringBack(handover h: Handover) {
        guard downTask == nil else { return }
        downTask = Task {
            await upTask?.value
            activity = "Bringing \(h.title) back…"
            for attempt in 1...4 {
                do {
                    let report = try await engine.bringBack(h)
                    var body = report.message
                    if let s = report.summary?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty {
                        body += "\n" + String(s.prefix(220))
                    }
                    notify("\(h.title) is back on this Mac", body)
                    if config.resumeOnReturn { engine.resumeLocally(h) }
                    break
                } catch is Unreachable {
                    Log.write("[\(h.title)] Sandbox not reachable yet (try \(attempt))")
                    try? await Task.sleep(nanoseconds: 3_000_000_000)
                } catch {
                    lastError = error.localizedDescription
                    notify("Could not bring back \(h.title)", error.localizedDescription)
                    break
                }
            }
            activity = nil
            downTask = nil
            refreshSessions()
        }
    }

    func peek(_ h: Handover) {
        guard peekingID == nil else { return }
        peekingID = h.id
        let engine = self.engine
        Task {
            if let rs = await engine.remoteState(h) {
                if let summary = rs.summary?.trimmingCharacters(in: .whitespacesAndNewlines), !summary.isEmpty {
                    peekSummaries[h.id] = summary
                } else if let err = rs.error, !err.isEmpty {
                    peekSummaries[h.id] = err
                } else {
                    peekSummaries[h.id] = "Remote state: \(rs.state)"
                }
            } else {
                peekSummaries[h.id] = "The sandbox is unreachable right now."
            }
            peekingID = nil
        }
    }

    func resume(_ h: Handover) {
        engine.resumeLocally(h)
    }

    func dismissHandover(_ h: Handover) {
        peekSummaries.removeValue(forKey: h.id)
        engine.remove(id: h.id)
    }

    func clearRecentHandovers() {
        engine.clearInactive()
    }

    func clearError() {
        lastError = nil
    }

    // MARK: - Setup

    func checkSprite() async {
        switch config.sandboxProvider {
        case .boat: await checkBoat()
        case .sprites: await checkSprites()
        }
    }

    private func checkSprites() async {
        guard !config.org.isEmpty else {
            lastError = "Your Sprites account isn't set up yet. Open setup to finish."
            return
        }
        do {
            let sprites = SpriteRemote(config: config)
            try await SpriteRemote.ensureKey()
            keyApproved = await sprites.keyAuthorized()
            guard keyApproved == true else { return }
            lastError = nil
            try await sprites.ensureExists()
            spriteStatus = await sprites.status()
            hasClaudeLogin = await Credentials.readClaude() != nil
        } catch {
            lastError = error.localizedDescription
        }
    }

    /// boat.dev: the API key stands in for both the account and connecting this Mac. The
    /// sandbox is made here; it's woken and the key authorized when work goes up.
    private func checkBoat() async {
        hasBoatKey = await BoatKey.read() != nil
        guard hasBoatKey == true else {
            keyApproved = false
            return
        }
        keyApproved = await BoatAPI.keyWorks()
        guard keyApproved == true else {
            lastError = "boat.dev didn't accept the API key. Paste a new one in setup."
            return
        }
        do {
            lastError = nil
            try await engine.remote.ensureExists()
            spriteStatus = await engine.remote.status()
            hasClaudeLogin = await Credentials.readClaude() != nil
        } catch {
            lastError = error.localizedDescription
        }
    }

    /// Saves a pasted boat.dev key to the Keychain, if boat.dev accepts it.
    func saveBoatKey(_ key: String) async -> Bool {
        let k = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard k.hasPrefix("boat_"), await BoatAPI.keyWorks(k), await BoatKey.save(k) else { return false }
        await BoatWaker.shared.invalidate()
        await refreshSetup()
        return true
    }

    func clearBoatKey() async {
        await BoatKey.delete()
        BoatState.forget()
        await BoatWaker.shared.invalidate()
        keyApproved = false
        spriteStatus = .missing
        await refreshSetup()
    }

    func setProvider(_ p: SandboxProvider) {
        guard p != config.sandboxProvider, away.isEmpty, activity == nil else { return }
        updateConfig { $0.provider = p.rawValue }
        lastPresync.removeAll()
        keyApproved = nil
        spriteStatus = .unknown
        lastError = nil
        Task { await refreshSetup() }
    }

    /// One-time: approve Unhinged's own SSH key for your Sprites org in the browser.
    func connectToSprites() {
        Task {
            activity = "Waiting for you to approve this Mac…"
            do {
                try await SpriteRemote(config: config).authorizeKey { url, code in
                    Task { @MainActor in
                        self.deviceCode = code
                        if let u = URL(string: url) { NSWorkspace.shared.open(u) }
                    }
                }
                deviceCode = nil
                activity = nil
                await checkSprite()
            } catch {
                deviceCode = nil
                activity = nil
                lastError = error.localizedDescription
            }
        }
    }

    func refreshSpriteStatus() async {
        spriteStatus = await engine.remote.status()
    }

    func refreshSessions() {
        sessions = ClaudeSessions.live()
        for s in sessions where gitRepos[s.cwd] == nil && !gitChecksInFlight.contains(s.cwd) {
            let cwd = s.cwd
            gitChecksInFlight.insert(cwd)
            Task {
                let isGit = await Git.toplevel(cwd) != nil
                gitRepos[cwd] = isGit
                gitChecksInFlight.remove(cwd)
            }
        }
    }

    func openLog() {
        NSWorkspace.shared.open(URL(fileURLWithPath: Paths.log))
    }

    private func notify(_ title: String, _ body: String) {
        Log.write("notify: \(title): \(body)")
        guard Bundle.main.bundleIdentifier != nil else { return }
        let c = UNMutableNotificationContent()
        c.title = title
        c.body = body
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: UUID().uuidString, content: c, trigger: nil))
    }
}
