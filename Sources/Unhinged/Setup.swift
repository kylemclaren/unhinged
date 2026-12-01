import AppKit
import ServiceManagement
import SwiftUI
import UserNotifications

// First-run setup, inside the menu bar drop-down.
//
// The pane leads with the agent route: one command opens Claude Code in a terminal, and the
// agent checks the Mac, logs in to the sandbox and runs `Unhinged setup`, following
// agent-ready.md on the site. Behind it is the same thing by hand: a checklist that checks
// itself every few seconds, with a button to fix each step. Either way the list is live.

/// The prompt behind "Let Claude Code set you up". Kept short; the steps live on the site.
let agentSetupPrompt = "Set me up with Unhinged on this Mac. Read https://unhinged.fly.dev/agent-ready.md and follow it step by step. Ask me before anything that signs in, creates an account or costs money."

extension AppState {
    /// Required steps before a hand-over can work: 4 for Sprites (Claude, org, SSH key, sandbox),
    /// 3 for boat.dev (Claude, verified API key, sandbox).
    var setupRequiredTotal: Int {
        config.sandboxProvider == .boat ? 3 : 4
    }

    var setupRequiredDone: Bool {
        hasClaudeLogin == true && accountReady && keyApproved == true && sandboxReady
    }

    var setupRequiredCount: Int {
        if config.sandboxProvider == .boat {
            return [hasClaudeLogin == true, hasBoatKey == true && keyApproved == true, sandboxReady].filter { $0 }.count
        }
        return [hasClaudeLogin == true, accountReady, keyApproved == true, sandboxReady].filter { $0 }.count
    }

    /// The sandboxes this Mac has an account for: Sprites with an org, boat.dev with a key.
    var configuredProviders: [SandboxProvider] {
        SandboxProvider.allCases.filter { p in
            switch p {
            case .sprites: return !config.org.isEmpty
            case .boat: return hasBoatKey == true
            }
        }
    }

    /// Sprites: an org from the sprite CLI. boat.dev: an API key in the Keychain.
    var accountReady: Bool {
        config.sandboxProvider == .boat ? hasBoatKey == true : !config.org.isEmpty
    }

    var sandboxReady: Bool {
        [.running, .warm, .cold].contains(spriteStatus)
    }

    /// Runs every check. Cheap enough to repeat every few seconds while the window is open.
    func refreshSetup() async {
        claudeInstalled = await Shell.run("/bin/zsh", ["-lc", "command -v claude"], timeout: 10).ok
        hasClaudeLogin = await Credentials.readClaude() != nil
        if config.sandboxProvider == .sprites, config.org.isEmpty, let org = Config.defaultOrg(), !org.isEmpty {
            updateConfig { $0.org = org }
        }
        await checkSprite()
        hasGitHubToken = await Credentials.githubToken() != nil
        // Checked whichever sandbox is in use, so the menu's switcher knows what's set up.
        hasBoatKey = await BoatKey.read() != nil
        if Bundle.main.bundleIdentifier != nil {
            let settings = await UNUserNotificationCenter.current().notificationSettings()
            notificationsAllowed = settings.authorizationStatus == .authorized
        }
        openAtLogin = SMAppService.mainApp.status == .enabled
    }

    func allowNotifications() {
        guard Bundle.main.bundleIdentifier != nil else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in
            Task { @MainActor in await self.refreshSetup() }
        }
    }

    func setOpenAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            lastError = "Couldn't change Open at login: \(error.localizedDescription)"
        }
        openAtLogin = SMAppService.mainApp.status == .enabled
    }

    func setOrg(_ org: String) {
        let o = org.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !o.isEmpty else { return }
        updateConfig { $0.org = o }
        Task { await refreshSetup() }
    }

    /// Opens a terminal running a command, the way resuming a conversation does.
    func runInTerminal(_ command: String, name: String) {
        let path = "\(Paths.root)/\(name).command"
        let script = """
        #!/bin/zsh -l
        rm -f \(Shell.q(path))
        \(command)
        """
        FileManager.default.createFile(atPath: path, contents: Data(script.utf8),
                                       attributes: [.posixPermissions: 0o755])
        let app = config.terminalApp == "iTerm" ? "iTerm" : "Terminal"
        Task { _ = await Shell.run("/usr/bin/open", ["-a", app, path]) }
    }

    /// The agent route: Claude Code in a terminal, given the setup prompt.
    func startAgentSetup() {
        runInTerminal("claude \(Shell.q(agentSetupPrompt))", name: "setup-agent")
    }

    /// Claude Code with no prompt, so it can sign in.
    func signInToClaude() {
        runInTerminal("claude", name: "setup-claude")
    }

    /// Shows the setup pane in the menu.
    func openSetup() {
        showingSetup = true
    }

    /// "Done", or "Finish later": back to the menu. The menu keeps pointing at setup while a
    /// required step is missing.
    func finishSetup() {
        updateConfig { $0.onboarded = true }
        showingSetup = false
    }
}

// MARK: - The pane, inside the menu bar drop-down

struct SetupPane: View {
    @ObservedObject var app: AppState
    /// The agent route first; "Set up by hand" shows the full checklist.
    @State var byHand: Bool
    /// False for offscreen renders: no checks, so nothing touches the real config.
    var live = true
    @State private var orgDraft = ""
    @State private var keyDraft = ""
    @State private var keyState: KeyState = .idle
    @State private var replacingKey = false
    @State private var copied: String?

    enum KeyState: Equatable { case idle, checking, rejected }

    init(app: AppState, byHand: Bool = false, live: Bool = true) {
        self.app = app
        _byHand = State(initialValue: byHand)
        self.live = live
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            header

            if app.setupRequiredDone {
                readyBanner
            } else if !byHand {
                agentCard
            }

            providerPicker

            VStack(spacing: 0) {
                claudeRow
                Divider()
                accountRow
                if app.config.sandboxProvider == .sprites {
                    Divider()
                    connectRow
                }
                Divider()
                sandboxRow
                if byHand || app.setupRequiredDone {
                    Divider()
                    githubRow
                    Divider()
                    lidRow
                    Divider()
                    notificationsRow
                    Divider()
                    loginRow
                }
            }
            .padding(.horizontal, 11)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.035)))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.primary.opacity(0.07)))

            footer
        }
        .animation(.easeInOut(duration: 0.18), value: byHand)
        .animation(.easeInOut(duration: 0.18), value: app.setupRequiredDone)
        // Live while the pane is showing. Each check talks to Sprites over SSH, so one at a time.
        .task {
            while live && !Task.isCancelled {
                await app.refreshSetup()
                try? await Task.sleep(for: .seconds(4))
            }
        }
    }

    // MARK: Header and the two routes

    private var header: some View {
        HStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 34, height: 34)
            VStack(alignment: .leading, spacing: 1) {
                Text(app.setupRequiredDone ? "You're set" : "Get ready to close the lid")
                    .font(.system(size: 14, weight: .semibold))
                Text(app.setupRequiredDone
                     ? "Everything a hand-over needs is in place."
                     : "\(app.setupRequiredCount) of \(app.setupRequiredTotal) steps done")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var agentCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "sparkles").foregroundStyle(Color.orange)
                Text("Let Claude Code set you up")
                    .font(.system(size: 12.5, weight: .semibold))
            }
            Text(app.config.sandboxProvider == .boat
                 ? "It opens in a terminal and checks this Mac. Paste your boat.dev key below, and the sandbox is made for you."
                 : "It opens in a terminal, checks this Mac and connects your sandbox. Approve this Mac in the browser when it asks.")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 6) {
                Button {
                    app.startAgentSetup()
                } label: {
                    Label("Open in Terminal", systemImage: "terminal")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(app.claudeInstalled == false)
                Button {
                    copy("claude \(Shell.q(agentSetupPrompt))", tag: "agent")
                } label: {
                    Image(systemName: copied == "agent" ? "checkmark" : "doc.on.doc")
                }
                .help("Copy the command")
            }
            .controlSize(.regular)
            if app.claudeInstalled == false {
                Text("Install Claude Code first, or set up by hand.")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(11)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.orange.opacity(0.07)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.orange.opacity(0.18)))
    }

    private var readyBanner: some View {
        let busy = app.eligibleBusySessions.first
        return HStack(alignment: .top, spacing: 9) {
            Image(systemName: busy == nil ? "checkmark.seal.fill" : "arrow.down.right.circle.fill")
                .font(.system(size: 16))
                .foregroundStyle(.green)
            VStack(alignment: .leading, spacing: 2) {
                Text(busy == nil ? "Try your first hand-over" : "Ready for liftoff")
                    .font(.system(size: 12.5, weight: .semibold))
                Text(busy == nil
                     ? "Start a Claude Code session in a git project and give it a task. Then close the lid, or press Send now."
                     : "\(busy!.title) is working. Close the lid, or press Send now.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.green.opacity(0.09)))
    }

    private var providerPicker: some View {
        let locked = !app.away.isEmpty || app.activity != nil
        return HStack(spacing: 8) {
            ForEach(SandboxProvider.allCases) { provider in
                let selected = app.config.sandboxProvider == provider
                let configured = app.configuredProviders.contains(provider)
                Button {
                    app.setProvider(provider)
                } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            SandboxMark(provider: provider, height: provider == .sprites ? 18 : 13.5)
                                .foregroundStyle(.primary)
                            Spacer()
                            if configured {
                                Text("Ready")
                                    .font(.system(size: 9, weight: .semibold))
                                    .foregroundStyle(.green)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1.5)
                                    .background(Capsule().fill(Color.green.opacity(0.15)))
                            } else if selected {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.system(size: 12))
                                    .foregroundStyle(Color.accentColor)
                            }
                        }
                        .frame(height: 20)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(provider.name)
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(.primary)
                            Text(provider.tagline)
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(9)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(selected ? Color.accentColor.opacity(0.12) : Color.primary.opacity(0.04))
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .strokeBorder(
                                        selected ? Color.accentColor.opacity(0.55) : Color.primary.opacity(0.08),
                                        lineWidth: selected ? 1.2 : 0.5
                                    )
                            )
                    )
                    .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(locked && !selected)
                .opacity(locked && !selected ? 0.55 : 1)
            }
        }
        .help(locked ? "Switch once your work is back." : "Choose where your work goes when the lid closes.")
    }

    private var footer: some View {
        HStack {
            if !app.setupRequiredDone {
                Button(byHand ? "Let Claude Code do it" : "Set up by hand") {
                    byHand.toggle()
                }
                .buttonStyle(.link)
                .font(.system(size: 11.5))
            }
            Spacer()
            Button(app.setupRequiredDone ? "Done" : "Finish later") {
                withAnimation(.easeInOut(duration: 0.18)) { app.finishSetup() }
            }
            .controlSize(.small)
        }
    }

    // MARK: Rows

    private var claudeRow: some View {
        SetupRow(
            status: app.hasClaudeLogin == true ? .done : (app.claudeInstalled == nil ? .checking : .todo),
            title: "Claude Code",
            detail: app.hasClaudeLogin == true ? "Signed in on this Mac"
                : app.claudeInstalled == false ? "Not installed yet"
                : "Installed, but not signed in"
        ) {
            if app.claudeInstalled == false {
                Button("Get it") { open("https://claude.com/product/claude-code") }
            } else if app.hasClaudeLogin == false {
                Button("Sign in") { app.signInToClaude() }
            }
        }
    }

    @ViewBuilder private var accountRow: some View {
        if app.config.sandboxProvider == .boat {
            boatAccountRow
        } else {
            spritesAccountRow
        }
    }

    private var boatAccountRow: some View {
        let savedRejected = app.hasBoatKey == true && app.keyApproved == false
        let checking = keyState == .checking || (app.hasBoatKey == true && app.keyApproved == nil)
        let verified = app.hasBoatKey == true && app.keyApproved == true
        let showInput = !verified && !checking || replacingKey
        return SetupRow(
            status: verified ? .done : checking ? .working : .todo,
            title: "boat.dev API key",
            detail: savedRejected ? "Saved API key was rejected by boat.dev"
                : verified ? "Key saved & verified with boat.dev"
                : checking ? "Checking key with boat.dev…"
                : keyState == .rejected ? "boat.dev didn't accept that key"
                : "Stored in Keychain · auto-connects this Mac"
        ) {
            if !verified {
                Button("Get a key") { open("https://boat.dev") }
            } else if byHand {
                Button(replacingKey ? "Cancel" : "Replace") { replacingKey.toggle() }
            }
        } below: {
            if showInput {
                HStack(spacing: 5) {
                    SecureField(savedRejected ? "Paste a new boat_… key" : "boat_…", text: $keyDraft)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit(saveKey)
                    Button("Paste") {
                        if let text = NSPasteboard.general.string(forType: .string)?
                            .trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty {
                            keyDraft = text
                            if text.hasPrefix("boat_") { saveKey() }
                        }
                    }
                    .disabled(keyState == .checking)
                    Button("Save", action: saveKey)
                        .disabled(!keyDraft.trimmingCharacters(in: .whitespaces).hasPrefix("boat_") || keyState == .checking)
                }
                .controlSize(.small)
                .font(.system(size: 11))
            }
        }
    }

    private func saveKey() {
        keyState = .checking
        Task {
            let ok = await app.saveBoatKey(keyDraft)
            keyState = ok ? .idle : .rejected
            if ok {
                keyDraft = ""
                replacingKey = false
            }
        }
    }

    private var spritesAccountRow: some View {
        SetupRow(
            status: app.config.org.isEmpty ? .todo : .done,
            title: "Sprites account",
            detail: app.config.org.isEmpty ? "Log in with the sprite CLI" : "Org: \(app.config.org)"
        ) {
            if app.config.org.isEmpty {
                Button(copied == "login" ? "Copied" : "Copy login") { copy("sprite login", tag: "login") }
            }
        } below: {
            if app.config.org.isEmpty && byHand {
                HStack(spacing: 5) {
                    TextField("or type your org", text: $orgDraft)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { app.setOrg(orgDraft) }
                    Button("Save") { app.setOrg(orgDraft) }
                        .disabled(orgDraft.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                .controlSize(.small)
                .font(.system(size: 11))
            }
        }
    }

    @ViewBuilder private var connectRow: some View {
        if app.config.sandboxProvider == .boat {
            SetupRow(
                status: app.keyApproved == true ? .done
                    : app.keyApproved == false ? .todo
                    : app.hasBoatKey == true ? .working : .waiting,
                title: "Connect this Mac",
                detail: app.keyApproved == true ? "Connected with your API key"
                    : app.keyApproved == false ? "API key wasn't accepted"
                    : app.hasBoatKey == true ? "Checking the key…"
                    : "Done for you once the key is saved"
            ) { EmptyView() }
        } else {
            spritesConnectRow
        }
    }

    private var spritesConnectRow: some View {
        SetupRow(
            status: app.keyApproved == true ? .done
                : app.config.org.isEmpty ? .waiting
                : app.deviceCode != nil ? .working : .todo,
            title: "Connect this Mac",
            detail: app.keyApproved == true ? "Approved for your org"
                : app.config.org.isEmpty ? "After your Sprites account"
                : app.deviceCode != nil ? "Enter the code at sprites.dev/auth/device"
                : "A one-time approval in your browser"
        ) {
            if let code = app.deviceCode {
                Button {
                    copy(code, tag: "code")
                } label: {
                    HStack(spacing: 4) {
                        Text(code).font(.system(size: 11.5, weight: .bold, design: .monospaced))
                        Image(systemName: copied == "code" ? "checkmark" : "doc.on.doc").font(.system(size: 9))
                    }
                }
            } else if app.keyApproved == false && !app.config.org.isEmpty {
                Button("Connect") { app.connectToSprites() }
            }
        }
    }

    private var sandboxRow: some View {
        SetupRow(
            status: app.sandboxReady ? .done : app.keyApproved != true ? .waiting : .working,
            title: "Your sandbox",
            detail: app.sandboxReady
                ? (app.config.sandboxProvider == .boat ? "Your boat.dev sandbox is ready" : "\(app.config.spriteName) is ready")
                : app.keyApproved != true ? "Made once this Mac is connected"
                : "Making \(app.config.spriteName)…"
        ) { EmptyView() }
    }

    private var githubRow: some View {
        SetupRow(
            status: app.hasGitHubToken == true ? .done : .warning,
            title: "GitHub",
            optional: true,
            detail: app.hasGitHubToken == true ? "The agent can push" : "No token, so the agent can't push"
        ) {
            if app.hasGitHubToken == false {
                Button(copied == "gh" ? "Copied" : "Copy fix") { copy("gh auth login", tag: "gh") }
                    .help("Copies gh auth login")
            }
        }
    }

    private var lidRow: some View {
        SetupRow(
            status: app.hasSensor ? .done : .info,
            title: "Lid sensor",
            detail: app.hasSensor
                ? String(format: "Reading the hinge: %.0f°", app.angle ?? 0)
                : "None here: it hands over at sleep"
        ) { EmptyView() }
    }

    private var notificationsRow: some View {
        SetupRow(
            status: app.notificationsAllowed == true ? .done : .info,
            title: "Notifications",
            detail: "Know when work comes back"
        ) {
            if app.notificationsAllowed != true {
                Button("Allow") { app.allowNotifications() }
            }
        }
    }

    private var loginRow: some View {
        SetupRow(
            status: app.openAtLogin ? .done : .info,
            title: "Open at login",
            detail: "Running when the lid closes"
        ) {
            Toggle("", isOn: Binding(get: { app.openAtLogin }, set: { app.setOpenAtLogin($0) }))
                .toggleStyle(.switch)
                .labelsHidden()
                .controlSize(.mini)
        }
    }

    // MARK: Helpers

    private func copy(_ text: String, tag: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        copied = tag
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { if copied == tag { copied = nil } }
    }

    private func open(_ url: String) {
        if let u = URL(string: url) { NSWorkspace.shared.open(u) }
    }
}

/// One step: a status mark, a title and a line of detail, and room on the right for a fix.
struct SetupRow<Action: View, Below: View>: View {
    enum Status { case done, todo, working, waiting, checking, warning, info }
    let status: Status
    let title: String
    var optional = false
    let detail: String
    @ViewBuilder let action: () -> Action
    @ViewBuilder let below: () -> Below

    init(status: Status, title: String, optional: Bool = false, detail: String,
         @ViewBuilder action: @escaping () -> Action, @ViewBuilder below: @escaping () -> Below) {
        self.status = status
        self.title = title
        self.optional = optional
        self.detail = detail
        self.action = action
        self.below = below
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 9) {
                mark.frame(width: 16)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 5) {
                        Text(title).font(.system(size: 12, weight: .medium))
                        if optional {
                            Text("optional").font(.system(size: 10)).foregroundStyle(.tertiary)
                        }
                    }
                    .foregroundStyle(status == .waiting ? .secondary : .primary)
                    Text(detail)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 6)
                action().controlSize(.small)
            }
            below().padding(.leading, 25)
        }
        .padding(.vertical, 7)
    }

    @ViewBuilder private var mark: some View {
        switch status {
        case .done: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        case .todo: Image(systemName: "circle").foregroundStyle(.orange)
        case .working, .checking: ProgressView().controlSize(.small)
        case .waiting: Image(systemName: "circle.dashed").foregroundStyle(.tertiary)
        case .warning: Image(systemName: "exclamationmark.circle").foregroundStyle(.orange)
        case .info: Image(systemName: "info.circle").foregroundStyle(.secondary)
        }
    }
}

extension SetupRow where Below == EmptyView {
    init(status: Status, title: String, optional: Bool = false, detail: String,
         @ViewBuilder action: @escaping () -> Action) {
        self.init(status: status, title: title, optional: optional, detail: detail, action: action, below: { EmptyView() })
    }
}
