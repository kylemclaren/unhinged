import AppKit
import Combine
import Foundation
import Sparkle
import SwiftUI

/// Drives Sparkle 2 updates behind Unhinged's own custom UI (via `SPUUserDriver`),
/// keeps a quiet badge inside the menu bar popover when a background check finds a release,
/// and postpones relaunch if a handover transfer is mid-flight.
@MainActor
final class UpdateController: NSObject, ObservableObject {
    struct UpdateInfo: Equatable {
        let version: String
        let build: String
        let currentVersion: String
        let releaseDate: Date?
        var releaseNotesHTML: String?
        var releaseNotesPlain: String?
        let contentLength: UInt64
        let infoURL: URL?
        let isInformationOnly: Bool
        let isCritical: Bool
    }

    enum AvailableStage: Equatable {
        case notDownloaded
        case downloaded
        case installing
    }

    enum Phase: Equatable {
        case idle
        case checking
        case available(UpdateInfo, stage: AvailableStage)
        case downloading(UpdateInfo, received: UInt64, expected: UInt64)
        case extracting(UpdateInfo, progress: Double)
        case readyToInstall(UpdateInfo)
        case installing(UpdateInfo, waitingForHandover: Bool)
        case upToDate(checkedAt: Date)
        case error(title: String, detail: String?)
    }

    @Published var phase: Phase = .idle
    /// Shown as a subtle pill inside the menu bar drop-down even after the update window is closed.
    @Published var availableBadge: UpdateInfo?
    @Published var canCheckForUpdates = false
    @Published var lastChecked: Date?
    @Published var automaticallyChecks: Bool = true {
        didSet {
            guard !syncingPreferences, let updater else { return }
            updater.automaticallyChecksForUpdates = automaticallyChecks
        }
    }
    @Published var automaticallyDownloads: Bool = false {
        didSet {
            guard !syncingPreferences, let updater else { return }
            updater.automaticallyDownloadsUpdates = automaticallyDownloads
        }
    }
    /// True only when running from a bundled `.app` with `SUFeedURL` and `SUPublicEDKey`.
    @Published private(set) var isConfigured = false
    @Published private(set) var configurationNote: String?

    /// Wired by `AppState` so Sparkle never interrupts an active hand-over transfer.
    var isHandoverInFlight: (() -> Bool)?

    let currentVersion: String
    let currentBuild: String

    private var updater: SPUUpdater?
    private var syncingPreferences = false
    private var activeUpdate: UpdateInfo?
    private var expectedBytes: UInt64 = 0
    private var receivedBytes: UInt64 = 0

    // Sparkle callbacks held while the user interacts with our custom Update Window.
    private var cancelAction: (() -> Void)?
    private var updateChoiceReply: ((SPUUserUpdateChoice) -> Void)?
    private var acknowledgement: (() -> Void)?
    private var postponedRelaunch: (() -> Void)?

    private var windowController: UpdateWindowController?

    init(startUpdater: Bool = true) {
        let info = Bundle.main.infoDictionary
        self.currentVersion = (info?["CFBundleShortVersionString"] as? String) ?? "0.1.0"
        self.currentBuild = (info?["CFBundleVersion"] as? String) ?? "1"
        super.init()

        guard startUpdater else { return }
        configureSparkle()
    }

    private func configureSparkle() {
        let bundle = Bundle.main
        guard bundle.bundlePath.hasSuffix(".app") else {
            configurationNote = "Auto-updates run from Unhinged.app"
            return
        }
        let feedURL = (bundle.object(forInfoDictionaryKey: "SUFeedURL") as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let pubKey = (bundle.object(forInfoDictionaryKey: "SUPublicEDKey") as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !feedURL.isEmpty, !pubKey.isEmpty else {
            configurationNote = "Local build — EdDSA key not embedded"
            return
        }

        let spu = SPUUpdater(
            hostBundle: bundle,
            applicationBundle: bundle,
            userDriver: self,
            delegate: self
        )
        do {
            try spu.start()
            self.updater = spu
            self.isConfigured = true
            self.configurationNote = nil
            syncFromUpdater(spu)
        } catch {
            Log.write("Sparkle failed to start: \(error.localizedDescription)")
            self.configurationNote = error.localizedDescription
        }
    }

    private func syncFromUpdater(_ spu: SPUUpdater) {
        syncingPreferences = true
        automaticallyChecks = spu.automaticallyChecksForUpdates
        automaticallyDownloads = spu.automaticallyDownloadsUpdates
        canCheckForUpdates = spu.canCheckForUpdates
        lastChecked = spu.lastUpdateCheckDate
        syncingPreferences = false
    }

    // MARK: - User Actions

    /// Starts a user-initiated check (or brings the active update window into focus).
    func checkForUpdates() {
        guard let updater else {
            phase = .error(
                title: "Updates aren't enabled in this build",
                detail: configurationNote ?? "Install a signed release of Unhinged to receive automatic updates."
            )
            presentWindow()
            return
        }
        if updater.sessionInProgress {
            showUpdateInFocus()
            return
        }
        updater.checkForUpdates()
    }

    /// Opens the updater window from the in-popover update pill.
    func openAvailableUpdate() {
        if updateChoiceReply != nil || cancelAction != nil || acknowledgement != nil {
            presentWindow()
        } else {
            checkForUpdates()
        }
    }

    func installOrRelaunch() {
        if case .available(let info, _) = phase, info.isInformationOnly {
            if let url = info.infoURL { NSWorkspace.shared.open(url) }
            respondToChoice(.dismiss)
            closeWindow()
            return
        }
        respondToChoice(.install)
    }

    func skipThisVersion() {
        availableBadge = nil
        respondToChoice(.skip)
        closeWindow()
    }

    func deferUpdate() {
        respondToChoice(.dismiss)
        closeWindow()
    }

    func cancelActiveOperation() {
        if let cancel = cancelAction {
            cancelAction = nil
            cancel()
        } else if updateChoiceReply != nil {
            respondToChoice(.dismiss)
        } else if let ack = acknowledgement {
            acknowledgement = nil
            ack()
        }
        closeWindow()
    }

    func acknowledgeAndClose() {
        if let ack = acknowledgement {
            acknowledgement = nil
            ack()
        } else if updateChoiceReply != nil {
            respondToChoice(.dismiss)
        } else if let cancel = cancelAction {
            cancelAction = nil
            cancel()
        }
        closeWindow()
    }

    /// Called by `AppState` when an active handover finishes so any postponed relaunch proceeds.
    func notifyHandoverIdle() {
        guard isHandoverInFlight?() != true, let resume = postponedRelaunch else { return }
        postponedRelaunch = nil
        if let info = activeUpdate {
            phase = .installing(info, waitingForHandover: false)
        }
        resume()
    }

    private func respondToChoice(_ choice: SPUUserUpdateChoice) {
        guard let reply = updateChoiceReply else { return }
        updateChoiceReply = nil
        reply(choice)
    }

    // MARK: - Floating Window

    func presentWindow() {
        if windowController == nil {
            windowController = UpdateWindowController(controller: self)
        }
        windowController?.show()
    }

    func closeWindow() {
        windowController?.close()
    }

    fileprivate func handleWindowClosedByUser() {
        // Never leave Sparkle hanging on an unanswered callback if the user hits the red close button.
        if let ack = acknowledgement {
            acknowledgement = nil
            ack()
        } else if let reply = updateChoiceReply {
            updateChoiceReply = nil
            reply(.dismiss)
        } else if let cancel = cancelAction {
            cancelAction = nil
            cancel()
        }
    }

    // MARK: - Helpers

    private func makeUpdateInfo(from item: SUAppcastItem) -> UpdateInfo {
        let isPlain = item.itemDescriptionFormat?.lowercased().contains("plain") == true
        return UpdateInfo(
            version: item.displayVersionString,
            build: item.versionString,
            currentVersion: currentVersion,
            releaseDate: item.date,
            releaseNotesHTML: isPlain ? nil : item.itemDescription,
            releaseNotesPlain: isPlain ? item.itemDescription : nil,
            contentLength: item.contentLength,
            infoURL: item.infoURL ?? item.fullReleaseNotesURL,
            isInformationOnly: item.isInformationOnlyUpdate,
            isCritical: item.isCriticalUpdate
        )
    }

    private func updateNotes(html: String?, plain: String?) {
        guard var info = activeUpdate else { return }
        info.releaseNotesHTML = html ?? info.releaseNotesHTML
        info.releaseNotesPlain = plain ?? info.releaseNotesPlain
        activeUpdate = info
        if availableBadge?.version == info.version {
            availableBadge = info
        }
        switch phase {
        case .available(_, let stage):
            phase = .available(info, stage: stage)
        case .downloading(_, let r, let e):
            phase = .downloading(info, received: r, expected: e)
        case .extracting(_, let p):
            phase = .extracting(info, progress: p)
        case .readyToInstall:
            phase = .readyToInstall(info)
        default:
            break
        }
    }
}

// MARK: - SPUUserDriver (100% Custom Sparkle UI)

extension UpdateController: SPUUserDriver {
    func show(_ request: SPUUpdatePermissionRequest, reply: @escaping (SUUpdatePermissionResponse) -> Void) {
        // Automatic checks are enabled by default in Info.plist; if Sparkle ever asks, answer cleanly
        // without throwing a legacy modal in front of a menu bar app.
        let response = SUUpdatePermissionResponse(
            automaticUpdateChecks: true,
            sendSystemProfile: false
        )
        reply(response)
    }

    func showUserInitiatedUpdateCheck(cancellation: @escaping () -> Void) {
        cancelAction = cancellation
        phase = .checking
        presentWindow()
    }

    func showUpdateFound(with appcastItem: SUAppcastItem, state: SPUUserUpdateState, reply: @escaping (SPUUserUpdateChoice) -> Void) {
        cancelAction = nil
        let info = makeUpdateInfo(from: appcastItem)
        activeUpdate = info
        availableBadge = info

        let stage: AvailableStage
        switch state.stage {
        case .notDownloaded: stage = .notDownloaded
        case .downloaded: stage = .downloaded
        case .installing: stage = .installing
        @unknown default: stage = .notDownloaded
        }

        updateChoiceReply = reply
        phase = .available(info, stage: stage)

        // User-initiated checks and critical releases open our custom window right away.
        // Quiet background checks surface a subtle pill in the menu bar drop-down instead of stealing focus.
        if state.userInitiated || info.isCritical {
            presentWindow()
        }
    }

    func showUpdateReleaseNotes(with downloadData: SPUDownloadData) {
        let encoding: String.Encoding = {
            if let name = downloadData.textEncodingName {
                let cf = CFStringConvertIANACharSetNameToEncoding(name as CFString)
                if cf != kCFStringEncodingInvalidId {
                    return String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(cf))
                }
            }
            return .utf8
        }()
        guard let text = String(data: downloadData.data, encoding: encoding) else { return }
        let isPlain = downloadData.mimeType?.lowercased().contains("plain") == true
        updateNotes(html: isPlain ? nil : text, plain: isPlain ? text : nil)
    }

    func showUpdateReleaseNotesFailedToDownloadWithError(_ error: Error) {
        Log.write("Sparkle release notes download failed: \(error.localizedDescription)")
    }

    func showUpdateNotFoundWithError(_ error: Error, acknowledgement: @escaping () -> Void) {
        cancelAction = nil
        availableBadge = nil
        lastChecked = Date()
        self.acknowledgement = acknowledgement
        phase = .upToDate(checkedAt: Date())
        presentWindow()
    }

    func showUpdaterError(_ error: Error, acknowledgement: @escaping () -> Void) {
        cancelAction = nil
        updateChoiceReply = nil
        self.acknowledgement = acknowledgement
        let nsErr = error as NSError
        let detail = nsErr.localizedRecoverySuggestion ?? nsErr.localizedFailureReason
        phase = .error(title: nsErr.localizedDescription, detail: detail)
        presentWindow()
    }

    func showDownloadInitiated(cancellation: @escaping () -> Void) {
        cancelAction = cancellation
        receivedBytes = 0
        expectedBytes = activeUpdate?.contentLength ?? 0
        if let info = activeUpdate {
            phase = .downloading(info, received: 0, expected: expectedBytes)
        }
        presentWindow()
    }

    func showDownloadDidReceiveExpectedContentLength(_ expectedContentLength: UInt64) {
        expectedBytes = expectedContentLength
        if let info = activeUpdate {
            phase = .downloading(info, received: receivedBytes, expected: expectedBytes)
        }
    }

    func showDownloadDidReceiveData(ofLength length: UInt64) {
        receivedBytes += length
        if let info = activeUpdate {
            phase = .downloading(info, received: receivedBytes, expected: max(expectedBytes, receivedBytes))
        }
    }

    func showDownloadDidStartExtractingUpdate() {
        cancelAction = nil
        if let info = activeUpdate {
            phase = .extracting(info, progress: 0)
        }
        presentWindow()
    }

    func showExtractionReceivedProgress(_ progress: Double) {
        if let info = activeUpdate {
            phase = .extracting(info, progress: min(max(progress, 0), 1))
        }
    }

    func showReady(toInstallAndRelaunch reply: @escaping (SPUUserUpdateChoice) -> Void) {
        cancelAction = nil
        updateChoiceReply = reply
        if let info = activeUpdate {
            availableBadge = info
            phase = .readyToInstall(info)
        }
        presentWindow()
    }

    func showInstallingUpdate(withApplicationTerminated applicationTerminated: Bool, retryTerminatingApplication: @escaping () -> Void) {
        cancelAction = nil
        updateChoiceReply = nil
        if let info = activeUpdate {
            let waiting = isHandoverInFlight?() == true && !applicationTerminated
            phase = .installing(info, waitingForHandover: waiting)
        }
        if !applicationTerminated {
            presentWindow()
        }
    }

    func showUpdateInstalledAndRelaunched(_ relaunched: Bool, acknowledgement: @escaping () -> Void) {
        acknowledgement()
    }

    func dismissUpdateInstallation() {
        cancelAction = nil
        updateChoiceReply = nil
        acknowledgement = nil
        postponedRelaunch = nil
        closeWindow()
        if let updater { syncFromUpdater(updater) }
    }

    func showUpdateInFocus() {
        presentWindow()
    }
}

// MARK: - SPUUpdaterDelegate

extension UpdateController: SPUUpdaterDelegate {
    func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
        let info = makeUpdateInfo(from: item)
        availableBadge = info
        lastChecked = Date()
        canCheckForUpdates = updater.canCheckForUpdates
    }

    func updaterDidNotFindUpdate(_ updater: SPUUpdater, error: Error) {
        availableBadge = nil
        lastChecked = Date()
        canCheckForUpdates = updater.canCheckForUpdates
    }

    func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck, error: Error?) {
        syncFromUpdater(updater)
    }

    func updater(
        _ updater: SPUUpdater,
        shouldPostponeRelaunchForUpdate item: SUAppcastItem,
        untilInvokingBlock installHandler: @escaping () -> Void
    ) -> Bool {
        guard isHandoverInFlight?() == true else { return false }
        Log.write("Postponing Sparkle relaunch until active hand-over completes")
        postponedRelaunch = installHandler
        let info = activeUpdate ?? makeUpdateInfo(from: item)
        activeUpdate = info
        phase = .installing(info, waitingForHandover: true)
        presentWindow()
        return true
    }
}

// MARK: - Floating Update Window

@MainActor
private final class UpdateWindowController: NSObject, NSWindowDelegate {
    private unowned let controller: UpdateController
    private var window: NSWindow?
    private var hostingView: NSHostingView<UpdateWindowView>?
    private var phaseSub: AnyCancellable?
    private var resizeScheduled = false

    init(controller: UpdateController) {
        self.controller = controller
    }

    func show() {
        let win: NSWindow
        if let existing = window {
            win = existing
        } else {
            let hosting = NSHostingView(rootView: UpdateWindowView(updater: controller))
            // Keep AppKit's display-cycle constraint pass out of SwiftUI's layout graph:
            // sizingOptions = .preferredContentSize on NSHostingController triggers a re-entrant
            // _postWindowNeedsUpdateConstraints crash on macOS 26 when TimelineView/phase updates fire.
            hosting.sizingOptions = []
            // Draw edge-to-edge into the transparent titlebar so the top instrument chamber
            // fills the rounded window corners cleanly behind the close button.
            hosting.safeAreaRegions = []
            hosting.translatesAutoresizingMaskIntoConstraints = true
            hosting.autoresizingMask = [.width, .height]

            let initialSize = measuredSize()
            let created = NSWindow(
                contentRect: NSRect(origin: .zero, size: initialSize),
                styleMask: [.titled, .closable, .fullSizeContentView],
                backing: .buffered,
                defer: false
            )
            created.titlebarAppearsTransparent = true
            created.titleVisibility = .hidden
            created.isMovableByWindowBackground = true
            created.isReleasedWhenClosed = false
            created.standardWindowButton(.miniaturizeButton)?.isHidden = true
            created.standardWindowButton(.zoomButton)?.isHidden = true
            created.level = .floating
            created.delegate = self
            hosting.frame = NSRect(origin: .zero, size: initialSize)
            created.contentView = hosting
            created.center()

            self.hostingView = hosting
            self.window = created
            self.phaseSub = controller.$phase
                .receive(on: DispatchQueue.main)
                .sink { [weak self] _ in
                    self?.scheduleResize()
                }
            win = created
        }
        NSApplication.shared.activate(ignoringOtherApps: true)
        win.makeKeyAndOrderFront(nil)
        scheduleResize()
    }

    func close() {
        window?.orderOut(nil)
    }

    /// Measures the exact SwiftUI height using a detached hosting view so the live window's
    /// `NSHostingView` can keep `sizingOptions = []` without ever hitting AppKit constraint loops.
    private func measuredSize() -> NSSize {
        let probe = NSHostingView(rootView: UpdateWindowView(updater: controller, animate: false))
        let fit = probe.fittingSize
        return NSSize(width: 392, height: max(220, ceil(fit.height)))
    }

    private func scheduleResize() {
        guard !resizeScheduled else { return }
        resizeScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.resizeScheduled = false
            guard let win = self.window, win.isVisible else { return }
            let target = self.measuredSize()
            let currentContent = win.contentRect(forFrameRect: win.frame)
            guard abs(currentContent.height - target.height) > 0.5 || abs(currentContent.width - target.width) > 0.5 else {
                return
            }
            // Pin the top edge so the window expands/contracts smoothly downward.
            var nextFrame = win.frameRect(forContentRect: NSRect(origin: .zero, size: target))
            nextFrame.origin.x = win.frame.origin.x
            nextFrame.origin.y = win.frame.maxY - nextFrame.height
            win.setFrame(nextFrame, display: true, animate: true)
        }
    }

    func windowWillClose(_ notification: Notification) {
        controller.handleWindowClosedByUser()
    }
}
