import AppKit
import SwiftUI

struct UnhingedApp: App {
    @StateObject private var app = AppState()

    var body: some Scene {
        MenuBarExtra {
            MenuView(app: app)
        } label: {
            MenuBarLabel(state: app.menuGlyph)
        }
        .menuBarExtraStyle(.window)
    }
}

/// The menu bar icon. While work is away its spinner turns; at home it is a still image and
/// nothing redraws.
///
/// The spinner steps on a plain loop, ten times a second. Not a TimelineView: a periodic
/// schedule made in `body` restarts at every redraw, and in a menu bar label that redraws
/// without pause and starves the main thread (the menu, the lid and the hand-over with it).
struct MenuBarLabel: View {
    let state: MenuBarGlyph.State
    @State private var phase = 0

    var body: some View {
        Group {
            if state == .away {
                Image(nsImage: MenuBarGlyph.image(.away, phase: phase))
                    .accessibilityLabel("Unhinged, work in the sandbox")
            } else {
                Image(nsImage: MenuBarGlyph.image(.home))
                    .accessibilityLabel("Unhinged")
            }
        }
        .task(id: state) {
            guard state == .away else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(MenuBarGlyph.spinnerStep))
                phase = (phase + 1) % MenuBarGlyph.spinnerSteps
            }
        }
    }
}

struct MenuView: View {
    @ObservedObject var app: AppState
    @Environment(\.colorScheme) private var colorScheme
    @State private var showingSettings: Bool
    @State private var showingDetails: Bool
    @State private var copiedSandboxName = false
    private let animateStage: Bool

    init(app: AppState, showingSettings: Bool = false, showingDetails: Bool = false, animateStage: Bool = true) {
        self.app = app
        _showingSettings = State(initialValue: showingSettings)
        _showingDetails = State(initialValue: showingDetails)
        self.animateStage = animateStage
    }

    var body: some View {
        Group {
            if showingSettings {
                SettingsPane(app: app) {
                    withAnimation(.easeInOut(duration: 0.18)) { showingSettings = false }
                }
                .transition(.move(edge: .trailing).combined(with: .opacity))
            } else if app.showingSetup || !app.config.onboarded {
                SetupPane(app: app)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            } else {
                mainPane
                    .transition(.move(edge: .leading).combined(with: .opacity))
            }
        }
        .padding(14)
        .frame(width: 332)
    }

    // MARK: - Main Pane

    private var mainPane: some View {
        VStack(alignment: .leading, spacing: 11) {
            topBar

            if let update = app.updater.availableBadge {
                UpdateAvailableBanner(info: update) {
                    app.updater.openAvailableUpdate()
                }
            }

            StageCard(app: app, animateStage: animateStage)

            if let err = app.lastError {
                errorBanner(err)
            }

            detailsToggleBar

            if showingDetails {
                expandedDetails
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }

            footerBar
        }
    }

    // MARK: - Top Bar

    /// Which sandbox the work goes to: its mark and name. Click it to switch between the
    /// sandboxes you've set up, or to set up another.
    private var sandboxChip: some View {
        let p = app.config.sandboxProvider
        let workAway = !app.away.isEmpty || app.activity != nil
        return Menu {
            ForEach(app.configuredProviders) { option in
                Button {
                    app.setProvider(option)
                } label: {
                    if option == p {
                        Label(option.name, systemImage: "checkmark")
                    } else {
                        Text(option.name)
                    }
                }
                .disabled(workAway && option != p)
            }
            if workAway {
                Text("Switch once your work is back")
            }
            Divider()
            Button("Set up another sandbox…") {
                withAnimation(.easeInOut(duration: 0.18)) { app.openSetup() }
            }
        } label: {
            HStack(spacing: 4.5) {
                SandboxMark(provider: p, height: p == .sprites ? 13.5 : 10.5)
                Text(p.name)
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 7.5, weight: .bold))
                    .opacity(0.6)
            }
            .foregroundStyle(.primary.opacity(0.9))
            .padding(.horizontal, 8)
            .padding(.vertical, 3.5)
            .background(
                Capsule()
                    .fill(Color.primary.opacity(colorScheme == .dark ? 0.09 : 0.06))
                    .overlay(
                        Capsule().strokeBorder(Color.primary.opacity(colorScheme == .dark ? 0.14 : 0.12), lineWidth: 0.5)
                    )
            )
            .contentShape(Capsule())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(workAway ? "Work is on \(p.name). Switch once it's back." : "Work goes to \(p.name) when the lid closes. Click to switch.")
        .accessibilityLabel("Sandbox: \(p.name). Switch sandbox")
    }

    private var topBar: some View {
        HStack(spacing: 8) {
            Text("Unhinged")
                .font(.system(size: 14, weight: .semibold))
                .tracking(-0.2)

            if !app.config.autoHandover {
                Text("PAUSED")
                    .font(.system(size: 8.5, weight: .bold))
                    .tracking(0.5)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color.primary.opacity(0.08)))
            }

            Spacer()

            sandboxChip

            if let angle = app.angle {
                let triggered = angle < app.config.closeAngle
                HStack(spacing: 3.5) {
                    Image(systemName: "laptopcomputer")
                        .font(.system(size: 10))
                    Text("\(Int(angle.rounded()))°")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                }
                .foregroundStyle(triggered ? Color.orange : Color.secondary)
                .padding(.horizontal, triggered ? 7.5 : 2)
                .padding(.vertical, 3)
                .background(
                    Capsule().fill(
                        triggered
                            ? Color.orange.opacity(colorScheme == .dark ? 0.18 : 0.14)
                            : Color.clear
                    )
                )
                .help("Live MacBook lid angle. Hands over below \(Int(app.config.closeAngle))°.")
            } else {
                HStack(spacing: 3.5) {
                    Image(systemName: "moon.zzz.fill")
                        .font(.system(size: 9.5))
                    Text("At sleep")
                        .font(.system(size: 10.5, weight: .medium))
                }
                .foregroundStyle(.secondary)
                .padding(.horizontal, 2)
                .padding(.vertical, 3)
                .help("No lid angle sensor — hands over when this Mac sleeps.")
            }
        }
    }

    // MARK: - Details Disclosure Bar

    private var detailsDotColor: Color {
        if !app.away.isEmpty { return .accentColor }
        if !app.eligibleBusySessions.isEmpty { return .orange }
        return .secondary.opacity(0.45)
    }

    private var detailsSummaryParts: [String] {
        var parts: [String] = []
        if !app.away.isEmpty {
            parts.append("\(app.away.count) in cloud")
        }
        let sCount = app.sessions.count
        parts.append("\(sCount) session\(sCount == 1 ? "" : "s")")
        if !app.recent.isEmpty {
            parts.append("\(app.recent.count) recent")
        }
        return parts
    }

    private var detailsToggleBar: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.2)) {
                showingDetails.toggle()
            }
        } label: {
            HStack(spacing: 6) {
                Circle()
                    .fill(detailsDotColor)
                    .frame(width: 6, height: 6)

                HStack(spacing: 5) {
                    ForEach(Array(detailsSummaryParts.enumerated()), id: \.offset) { idx, part in
                        if idx > 0 {
                            Text("·").foregroundStyle(.quaternary)
                        }
                        Text(part)
                            .font(.system(size: 11.5, weight: idx == 0 ? .medium : .regular))
                            .foregroundStyle(idx == 0 ? .primary : .secondary)
                    }
                }
                .lineLimit(1)

                Spacer(minLength: 4)

                HStack(spacing: 3.5) {
                    Text(showingDetails ? "Hide" : "Details")
                        .font(.system(size: 11, weight: .medium))
                    Image(systemName: "chevron.down")
                        .font(.system(size: 9, weight: .semibold))
                        .rotationEffect(.degrees(showingDetails ? 180 : 0))
                }
                .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.primary.opacity(colorScheme == .dark ? 0.055 : 0.04))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(Color.primary.opacity(colorScheme == .dark ? 0.09 : 0.08), lineWidth: 0.5)
                    )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Expanded Details

    private var expandedDetails: some View {
        VStack(alignment: .leading, spacing: 11) {
            spriteStatusStrip

            if !app.away.isEmpty {
                awaySection
            }

            sessionsSection

            if !app.recent.isEmpty {
                recentSection
            }
        }
    }

    private var spriteStatusStrip: some View {
        let p = app.config.sandboxProvider
        return HStack(spacing: 7) {
            StatusDot(
                color: spriteColor,
                glowing: app.spriteStatus == .running
            )
            SandboxMark(provider: p, height: p == .sprites ? 12.5 : 10)
                .foregroundStyle(.secondary)
            Button {
                copyToPasteboard(app.sandboxName)
                copiedSandboxName = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copiedSandboxName = false }
            } label: {
                HStack(spacing: 4) {
                    Text(app.sandboxName)
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(.primary.opacity(0.9))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if copiedSandboxName {
                        Image(systemName: "checkmark")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(.green)
                    }
                }
            }
            .buttonStyle(.plain)
            .help("Click to copy sandbox name")
            Spacer()
            Text(spriteStateLabel)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(app.spriteStatus == .running ? spriteColor : .secondary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color.primary.opacity(colorScheme == .dark ? 0.045 : 0.035))
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.5)
                )
        )
    }

    private var spriteColor: Color {
        switch app.spriteStatus {
        case .running: return Color(red: 0.20, green: 0.80, blue: 0.48)
        case .warm, .cold: return .secondary
        case .missing, .unknown: return .orange
        }
    }

    private var spriteStateLabel: String {
        switch app.spriteStatus {
        case .running: return "VM running"
        case .warm, .cold: return "VM standby"
        case .missing: return "not created"
        case .unknown: return "offline"
        }
    }

    private var awaySection: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionHeader(title: "In the sandbox", count: app.away.count) {
                if app.away.count > 1 {
                    MiniActionButton(
                        title: "Bring all",
                        systemImage: "arrow.down.circle",
                        tint: .accentColor,
                        disabled: app.activity != nil
                    ) {
                        app.bringEverythingBack()
                    }
                }
            }

            VStack(spacing: 6) {
                ForEach(app.away) { h in
                    AwayHandoverCard(app: app, handover: h)
                }
            }
        }
    }

    private var sessionsSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionHeader(title: "This Mac", count: app.sessions.count) {
                if app.eligibleBusySessions.count > 1 {
                    MiniActionButton(
                        title: "Send all",
                        systemImage: "arrow.up.circle.fill",
                        tint: .orange,
                        disabled: app.activity != nil
                    ) {
                        app.handOverBusy()
                    }
                }
            }

            CardContainer {
                if app.sessions.isEmpty {
                    HStack(spacing: 8) {
                        Image(systemName: "terminal")
                            .font(.system(size: 12.5))
                            .foregroundStyle(.tertiary)
                        Text("No Claude Code sessions in a terminal")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 9)
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(app.sessions.enumerated()), id: \.element.id) { index, session in
                            SessionRow(
                                session: session,
                                isGitRepo: app.gitRepos[session.cwd],
                                lastWarmed: app.lastPresync[session.cwd],
                                isBusyGlobally: app.activity != nil
                            ) {
                                app.handOverBusy(only: session.sessionId)
                            }
                            if index < app.sessions.count - 1 {
                                CardSeparator()
                            }
                        }
                    }
                }
            }
        }
    }

    private var recentSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionHeader(title: "Recently back", count: nil) {
                Button("Clear") {
                    withAnimation(.easeOut(duration: 0.16)) {
                        app.clearRecentHandovers()
                    }
                }
                .buttonStyle(.plain)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.tertiary)
                .help("Clear handover history")
            }

            CardContainer {
                VStack(spacing: 0) {
                    ForEach(Array(app.recent.enumerated()), id: \.element.id) { index, handover in
                        RecentHandoverRow(
                            handover: handover,
                            isBusyGlobally: app.activity != nil,
                            onResume: { app.resume(handover) },
                            onRetry: { app.bringBack(handover: handover) },
                            onDismiss: {
                                withAnimation(.easeOut(duration: 0.16)) {
                                    app.dismissHandover(handover)
                                }
                            }
                        )
                        if index < app.recent.count - 1 {
                            CardSeparator()
                        }
                    }
                }
            }
        }
    }

    // MARK: - Error Banner

    private func errorBanner(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.circle.fill")
                .font(.system(size: 12))
                .foregroundStyle(.red)
                .padding(.top, 1)
            Text(message)
                .font(.system(size: 11))
                .foregroundStyle(.primary.opacity(0.9))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Button {
                withAnimation(.easeOut(duration: 0.15)) { app.clearError() }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 18, height: 18)
            }
            .buttonStyle(.plain)
            .help("Dismiss")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.red.opacity(colorScheme == .dark ? 0.14 : 0.08))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Color.red.opacity(0.28), lineWidth: 0.5)
                )
        )
    }

    // MARK: - Footer Bar

    private var footerBar: some View {
        HStack(spacing: 8) {
            AutoHandoverPill(
                isOn: app.config.autoHandover,
                closeAngle: Int(app.config.closeAngle),
                hasSensor: app.hasSensor
            ) {
                app.updateConfig { $0.autoHandover.toggle() }
            }

            Spacer(minLength: 4)

            FooterIconButton(systemImage: "doc.text", help: "Open log") {
                app.openLog()
            }
            FooterIconButton(systemImage: "gearshape", help: "Settings") {
                withAnimation(.easeInOut(duration: 0.18)) { showingSettings = true }
            }
            FooterIconButton(systemImage: "power", help: "Quit Unhinged", tint: .secondary) {
                NSApplication.shared.terminate(nil)
            }
        }
        .padding(.top, 1)
    }
}

// MARK: - The Stage (Centerpiece Hero Card)

private enum StageMode: Equatable {
    case needsAuth
    case needsSetup
    case transferring
    case inCloud(finished: Bool)
    case armed(triggered: Bool, warming: Bool)
    case paused
    case standby
}

private struct StageCard: View {
    @ObservedObject var app: AppState
    let animateStage: Bool
    @Environment(\.colorScheme) private var colorScheme
    @State private var copiedCode = false

    private var mode: StageMode {
        if app.deviceCode != nil { return .needsAuth }
        // Anything required still missing: point at the setup window, not a dead end.
        if !app.accountReady || app.keyApproved == false || app.hasClaudeLogin == false { return .needsSetup }
        if app.activity != nil { return .transferring }
        if !app.away.isEmpty {
            return .inCloud(finished: app.spriteStatus != .running)
        }
        if !app.eligibleBusySessions.isEmpty {
            let a = app.angle ?? 100
            let triggered = a < app.config.closeAngle
            let warming = !triggered && a < app.config.closeAngle + 30
            return .armed(triggered: triggered, warming: warming)
        }
        if !app.config.autoHandover { return .paused }
        return .standby
    }

    private var stageProvider: SandboxProvider {
        if let raw = app.away.first?.provider, let p = SandboxProvider(rawValue: raw) {
            return p
        }
        return app.config.sandboxProvider
    }

    private var headline: String {
        switch mode {
        case .needsAuth:
            return app.deviceCode != nil ? "Approve this Mac" : "Connect to Sprites"
        case .needsSetup:
            return "Finish setting up"
        case .transferring:
            return app.activity ?? "Working…"
        case .inCloud(let finished):
            return finished ? "Finished on \(stageProvider.name)" : "Working on \(stageProvider.name)"
        case .armed(let triggered, let warming):
            if triggered { return "Handing off…" }
            if warming { return "Waking the sandbox…" }
            return "Ready for liftoff"
        case .paused:
            return "Hand-over paused"
        case .standby:
            return app.sessions.isEmpty ? "All quiet" : "Standing by"
        }
    }

    private var subline: String {
        switch mode {
        case .needsAuth:
            return app.deviceCode != nil
                ? "Enter this code at sprites.dev/auth/device"
                : "One-time approval to link your cloud Sprite"
        case .needsSetup:
            return "\(app.setupRequiredCount) of \(app.setupRequiredTotal) steps done before you can close the lid"
        case .transferring:
            return "Syncing workspace and conversation"
        case .inCloud(let finished):
            if app.away.count == 1, let first = app.away.first {
                return finished
                    ? "\(first.title) is ready to come back"
                    : "\(first.title) · sent \(relativeTime(since: first.sentAt))"
            }
            return "\(app.away.count) sessions on \(stageProvider.name)"
        case .armed:
            let busy = app.eligibleBusySessions
            if busy.count == 1, let first = busy.first {
                return "\(first.title) is working · close lid to hand off"
            }
            return "\(busy.count) sessions working · close lid to hand off"
        case .paused:
            return "Turn Auto back on to hand off on lid close"
        case .standby:
            return app.sessions.isEmpty
                ? "Start Claude Code in a terminal to arm hand-over"
                : "Close your lid mid-task and Claude keeps going"
        }
    }

    private var stageGlowColors: [Color] {
        let dark = colorScheme == .dark
        switch mode {
        case .inCloud:
            return [
                stageProvider.accent.opacity(dark ? 0.19 : 0.11),
                stageProvider.accent.opacity(dark ? 0.06 : 0.03),
                Color.primary.opacity(dark ? 0.03 : 0.02)
            ]
        case .armed(let triggered, _):
            return [
                Color.orange.opacity(triggered ? (dark ? 0.22 : 0.14) : (dark ? 0.13 : 0.08)),
                stageProvider.accent.opacity(dark ? 0.06 : 0.025),
                Color.primary.opacity(dark ? 0.03 : 0.02)
            ]
        case .transferring:
            return [stageProvider.accent.opacity(dark ? 0.18 : 0.11), Color.primary.opacity(dark ? 0.03 : 0.02)]
        default:
            return [Color.primary.opacity(dark ? 0.07 : 0.045), Color.primary.opacity(dark ? 0.03 : 0.02)]
        }
    }

    private var stageBorderColor: Color {
        switch mode {
        case .inCloud:
            return stageProvider.accent.opacity(0.32)
        case .armed(let triggered, _):
            return triggered ? Color.orange.opacity(0.42) : Color.primary.opacity(colorScheme == .dark ? 0.11 : 0.09)
        default:
            return Color.primary.opacity(colorScheme == .dark ? 0.11 : 0.09)
        }
    }

    private var shouldAnimateSpark: Bool {
        guard animateStage else { return false }
        switch mode {
        case .armed, .inCloud, .transferring: return true
        default: return false
        }
    }

    var body: some View {
        VStack(spacing: 10) {
            if shouldAnimateSpark {
                TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
                    let t = timeline.date.timeIntervalSinceReferenceDate
                    let phase = (t / 2.6).truncatingRemainder(dividingBy: 1.0)
                    BigHingeStage(
                        angle: app.angle ?? 100,
                        closeAngle: app.config.closeAngle,
                        mode: mode,
                        provider: stageProvider,
                        phase: phase
                    )
                    .frame(height: 106)
                }
            } else {
                BigHingeStage(
                    angle: app.angle ?? 100,
                    closeAngle: app.config.closeAngle,
                    mode: mode,
                    provider: stageProvider,
                    phase: 0.56
                )
                .frame(height: 106)
            }

            VStack(spacing: 3) {
                Text(headline)
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                    .multilineTextAlignment(.center)
                Text(subline)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 4)

            stageActionArea
        }
        .padding(.vertical, 14)
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(
                    RadialGradient(
                        colors: stageGlowColors,
                        center: .top,
                        startRadius: 8,
                        endRadius: 190
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(stageBorderColor, lineWidth: 0.75)
                )
        )
    }

    @ViewBuilder
    private var stageActionArea: some View {
        switch mode {
        case .needsAuth:
            if let code = app.deviceCode {
                Button {
                    copyToPasteboard(code)
                    copiedCode = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copiedCode = false }
                } label: {
                    HStack(spacing: 6) {
                        Text(code)
                            .font(.system(size: 13, weight: .bold, design: .monospaced))
                        Image(systemName: copiedCode ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(copiedCode ? .green : .secondary)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(
                        Capsule().fill(Color.primary.opacity(0.09))
                    )
                }
                .buttonStyle(.plain)
                .padding(.top, 2)
            } else {
                StagePillButton(
                    title: "Connect…",
                    systemImage: "key.fill",
                    gradient: [Color.accentColor, Color.accentColor.opacity(0.85)]
                ) {
                    app.connectToSprites()
                }
                .padding(.top, 2)
            }

        case .needsSetup:
            StagePillButton(
                title: "Open setup",
                systemImage: "checklist",
                gradient: [Color.accentColor, Color.accentColor.opacity(0.85)]
            ) {
                withAnimation(.easeInOut(duration: 0.18)) { app.openSetup() }
            }
            .padding(.top, 2)

        case .transferring:
            ProgressView()
                .controlSize(.small)
                .padding(.top, 2)

        case .inCloud:
            VStack(spacing: 8) {
                if app.away.count == 1, let first = app.away.first, let summary = app.peekSummaries[first.id] {
                    Text(summary)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Color.primary.opacity(colorScheme == .dark ? 0.06 : 0.045))
                        )
                }

                HStack(spacing: 8) {
                    if app.away.count == 1, let first = app.away.first {
                        Button {
                            app.peek(first)
                        } label: {
                            HStack(spacing: 4) {
                                if app.peekingID == first.id {
                                    ProgressView().controlSize(.mini)
                                } else {
                                    Image(systemName: "eye")
                                        .font(.system(size: 10.5))
                                }
                                Text("Peek")
                                    .font(.system(size: 11.5, weight: .medium))
                            }
                            .foregroundStyle(.primary)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .background(
                                Capsule().fill(Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.07))
                            )
                        }
                        .buttonStyle(.plain)
                        .disabled(app.peekingID != nil)
                    }

                    StagePillButton(
                        title: app.away.count == 1 ? "Bring back" : "Bring all back",
                        systemImage: "arrow.down.circle.fill",
                        gradient: [Color.accentColor, Color(red: 0.10, green: 0.45, blue: 0.96)]
                    ) {
                        app.bringEverythingBack()
                    }
                }
            }
            .padding(.top, 2)

        case .armed:
            StagePillButton(
                title: app.eligibleBusySessions.count == 1
                    ? "Send to \(stageProvider.name)"
                    : "Send all to \(stageProvider.name)",
                systemImage: "arrow.up.circle.fill",
                gradient: [Color.orange, Color(red: 0.96, green: 0.44, blue: 0.14)]
            ) {
                app.handOverBusy()
            }
            .padding(.top, 2)

        case .paused, .standby:
            EmptyView()
        }
    }
}

private struct StagePillButton: View {
    let title: String
    let systemImage: String
    let gradient: [Color]
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: systemImage)
                    .font(.system(size: 11.5))
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .background(
                Capsule().fill(
                    LinearGradient(
                        colors: gradient,
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            )
            .brightness(isHovered ? 0.06 : 0)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

// MARK: - Big Living Hinge-to-Cloud Canvas

private struct BigHingeStage: View {
    let angle: Double
    let closeAngle: Double
    let mode: StageMode
    let provider: SandboxProvider
    let phase: Double
    @Environment(\.colorScheme) private var colorScheme

    private var isCloudActive: Bool {
        if case .inCloud = mode { return true }
        return false
    }

    private var isArmed: Bool {
        if case .armed = mode { return true }
        return false
    }

    private var isTriggered: Bool {
        if case .armed(let triggered, _) = mode { return triggered }
        return angle < closeAngle
    }

    private var isTransferring: Bool {
        mode == .transferring
    }

    private var isEngaged: Bool {
        isCloudActive || isArmed || isTransferring
    }

    var body: some View {
        GeometryReader { geo in
            let badgeCenter = CGPoint(x: geo.size.width * 0.74, y: 28)

            ZStack {
                Canvas { ctx, size in
                    let clamped = min(max(angle, 0), 135)
                    let trigger = min(max(closeAngle, 5), 110)

                    let pivot = CGPoint(x: size.width * 0.40, y: size.height - 14)
                    let baseLen: CGFloat = 58
                    let lidLen: CGFloat = 54
                    let arcR: CGFloat = 44

                    func pt(_ deg: Double, _ r: CGFloat) -> CGPoint {
                        let rad = deg * .pi / 180
                        return CGPoint(
                            x: pivot.x + r * CGFloat(cos(rad)),
                            y: pivot.y - r * CGFloat(sin(rad))
                        )
                    }

                    let lidTip = pt(clamped, lidLen)

                    // 1. Provider destination ambient halo
                    let glowColor: Color = isEngaged ? provider.accent : Color.primary
                    let pulse = isCloudActive
                        ? (0.30 + 0.11 * sin(phase * .pi * 2))
                        : (isArmed || isTransferring ? 0.22 : 0.06)
                    let glowRect = CGRect(x: badgeCenter.x - 42, y: badgeCenter.y - 34, width: 84, height: 68)
                    ctx.fill(
                        Path(ellipseIn: glowRect),
                        with: .radialGradient(
                            Gradient(colors: [glowColor.opacity(pulse), glowColor.opacity(pulse * 0.25), .clear]),
                            center: badgeCenter,
                            startRadius: 6,
                            endRadius: 42
                        )
                    )

                    // 2. Flight path & traveling spark aimed at the provider destination badge
                    let startPt = clamped < 45
                        ? CGPoint(x: lidTip.x + 2, y: lidTip.y - 8)
                        : CGPoint(x: lidTip.x + 8, y: max(lidTip.y + 4, 18))
                    let endPt = CGPoint(x: badgeCenter.x - 22, y: badgeCenter.y + 2)
                    let ctrlPt = clamped < 45
                        ? CGPoint(x: min(startPt.x, endPt.x) - 8, y: (startPt.y + endPt.y) * 0.5 - 10)
                        : CGPoint(x: (startPt.x + endPt.x) * 0.5, y: min(startPt.y, endPt.y) - 18)

                    if isEngaged {
                        var flight = Path()
                        flight.move(to: startPt)
                        flight.addQuadCurve(to: endPt, control: ctrlPt)
                        let pathColor: Color = isCloudActive ? provider.accent : .orange
                        ctx.stroke(
                            flight,
                            with: .color(pathColor.opacity(isCloudActive ? 0.44 : 0.52)),
                            style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [3, 4])
                        )

                        // Point on quadratic Bezier at t
                        let t = CGFloat(phase)
                        let inv = 1 - t
                        let sx = inv * inv * startPt.x + 2 * inv * t * ctrlPt.x + t * t * endPt.x
                        let sy = inv * inv * startPt.y + 2 * inv * t * ctrlPt.y + t * t * endPt.y
                        let sparkFade = sin(Double(t) * .pi)
                        let sparkColor: Color = isCloudActive ? provider.accent : Color.orange
                        ctx.fill(
                            Path(ellipseIn: CGRect(x: sx - 7, y: sy - 7, width: 14, height: 14)),
                            with: .color(sparkColor.opacity(0.30 * sparkFade))
                        )
                        ctx.fill(
                            Path(ellipseIn: CGRect(x: sx - 2.8, y: sy - 2.8, width: 5.6, height: 5.6)),
                            with: .color(sparkColor.opacity(0.95 * max(0.35, sparkFade)))
                        )
                    }

                    // 3. Trigger zone wedge (0° .. closeAngle)
                    var wedge = Path()
                    wedge.move(to: pivot)
                    wedge.addArc(center: pivot, radius: arcR, startAngle: .degrees(0), endAngle: .degrees(-trigger), clockwise: true)
                    wedge.closeSubpath()
                    ctx.fill(
                        wedge,
                        with: .color(Color.orange.opacity(isTriggered ? 0.24 : (isArmed ? 0.14 : 0.08)))
                    )

                    // 4. Full sweep reference arc
                    var fullArc = Path()
                    fullArc.addArc(center: pivot, radius: arcR, startAngle: .degrees(0), endAngle: .degrees(-125), clockwise: true)
                    ctx.stroke(fullArc, with: .color(.primary.opacity(0.11)), lineWidth: 1.1)

                    // 5. Trigger arc highlight + tick
                    var trigArc = Path()
                    trigArc.addArc(center: pivot, radius: arcR, startAngle: .degrees(0), endAngle: .degrees(-trigger), clockwise: true)
                    ctx.stroke(
                        trigArc,
                        with: .color(Color.orange.opacity(isTriggered ? 0.90 : (isArmed ? 0.65 : 0.35))),
                        lineWidth: 1.8
                    )

                    var tick = Path()
                    tick.move(to: pt(trigger, arcR - 3.5))
                    tick.addLine(to: pt(trigger, arcR + 3.5))
                    ctx.stroke(
                        tick,
                        with: .color(Color.orange.opacity(isTriggered || isArmed ? 0.95 : 0.45)),
                        lineWidth: 1.4
                    )

                    // 6. Subtle shadow under laptop base
                    ctx.fill(
                        Path(ellipseIn: CGRect(x: pivot.x - 4, y: pivot.y + 3, width: baseLen + 8, height: 5)),
                        with: .color(.black.opacity(colorScheme == .dark ? 0.32 : 0.10))
                    )

                    // 7. MacBook base
                    var base = Path()
                    base.move(to: pivot)
                    base.addLine(to: CGPoint(x: pivot.x + baseLen, y: pivot.y))
                    ctx.stroke(
                        base,
                        with: .color(.primary.opacity(0.50)),
                        style: StrokeStyle(lineWidth: 4.2, lineCap: .round)
                    )

                    // 8. Live MacBook screen lid
                    var lid = Path()
                    lid.move(to: pivot)
                    lid.addLine(to: lidTip)
                    let lidColor: Color = isTriggered ? .orange : .primary.opacity(0.92)
                    ctx.stroke(
                        lid,
                        with: .color(lidColor),
                        style: StrokeStyle(lineWidth: 4.2, lineCap: .round)
                    )

                    // 9. Hinge pivot dot
                    ctx.fill(
                        Path(ellipseIn: CGRect(x: pivot.x - 3.2, y: pivot.y - 3.2, width: 6.4, height: 6.4)),
                        with: .color(lidColor)
                    )
                }

                // 10. Floating provider destination badge
                destinationBadge
                    .position(badgeCenter)
            }
        }
        .animation(.interactiveSpring(response: 0.25, dampingFraction: 0.8), value: angle)
    }

    private var destinationBadge: some View {
        let rimOpacity: Double = isCloudActive ? 0.72 : (isEngaged ? 0.50 : 0.20)
        return ZStack {
            if provider == .sprites {
                Circle()
                    .fill(provider.badgeFill.opacity(isEngaged ? 0.22 : 0.10))
                    .frame(width: 34, height: 34)
                SandboxMark(provider: .sprites, height: 28)
                    .opacity(isEngaged ? 1.0 : 0.58)
            } else {
                Circle()
                    .fill(isEngaged ? provider.badgeFill : Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.08))
                    .frame(width: 34, height: 34)
                SandboxMark(provider: .boat, height: 12.5)
                    .foregroundStyle(isEngaged ? Color.white : Color.primary.opacity(0.45))
            }
        }
        .overlay(
            Circle()
                .strokeBorder(
                    (isEngaged ? provider.accent : Color.primary).opacity(rimOpacity),
                    lineWidth: isCloudActive ? 1.25 : 0.9
                )
        )
        .shadow(color: isEngaged ? provider.accent.opacity(0.28) : .clear, radius: 7, y: 2)
        .accessibilityLabel("Destination: \(provider.name)")
    }
}

// MARK: - Mini Hinge Gauge (for Settings)

private struct MiniHingeGauge: View {
    let angle: Double
    let closeAngle: Double

    var body: some View {
        Canvas { ctx, size in
            let clamped = min(max(angle, 0), 135)
            let trigger = min(max(closeAngle, 5), 110)
            let warmEnd = min(trigger + 30, 125)
            let triggered = clamped < trigger

            let pivot = CGPoint(x: 22, y: size.height - 6)
            let baseLen: CGFloat = 24
            let lidLen: CGFloat = 23
            let arcRadius: CGFloat = 19

            func point(deg: Double, radius: CGFloat) -> CGPoint {
                let rad = deg * .pi / 180
                return CGPoint(
                    x: pivot.x + radius * CGFloat(cos(rad)),
                    y: pivot.y - radius * CGFloat(sin(rad))
                )
            }

            var wedge = Path()
            wedge.move(to: pivot)
            wedge.addArc(center: pivot, radius: arcRadius, startAngle: .degrees(0), endAngle: .degrees(-trigger), clockwise: true)
            wedge.closeSubpath()
            ctx.fill(wedge, with: .color(.orange.opacity(triggered ? 0.28 : 0.14)))

            var fullArc = Path()
            fullArc.addArc(center: pivot, radius: arcRadius, startAngle: .degrees(0), endAngle: .degrees(-130), clockwise: true)
            ctx.stroke(fullArc, with: .color(.primary.opacity(0.12)), lineWidth: 1)

            var warmArc = Path()
            warmArc.addArc(center: pivot, radius: arcRadius, startAngle: .degrees(-trigger), endAngle: .degrees(-warmEnd), clockwise: true)
            ctx.stroke(warmArc, with: .color(.orange.opacity(0.32)), style: StrokeStyle(lineWidth: 1.25, dash: [2, 2]))

            var trigArc = Path()
            trigArc.addArc(center: pivot, radius: arcRadius, startAngle: .degrees(0), endAngle: .degrees(-trigger), clockwise: true)
            ctx.stroke(trigArc, with: .color(.orange.opacity(triggered ? 0.9 : 0.55)), lineWidth: 1.5)

            var tick = Path()
            tick.move(to: point(deg: trigger, radius: arcRadius - 2.5))
            tick.addLine(to: point(deg: trigger, radius: arcRadius + 2.5))
            ctx.stroke(tick, with: .color(.orange.opacity(0.85)), lineWidth: 1.2)

            var base = Path()
            base.move(to: pivot)
            base.addLine(to: CGPoint(x: pivot.x + baseLen, y: pivot.y))
            ctx.stroke(base, with: .color(.primary.opacity(0.45)), style: StrokeStyle(lineWidth: 2.6, lineCap: .round))

            var lid = Path()
            lid.move(to: pivot)
            lid.addLine(to: point(deg: clamped, radius: lidLen))
            ctx.stroke(lid, with: .color(triggered ? .orange : .primary.opacity(0.92)), style: StrokeStyle(lineWidth: 2.6, lineCap: .round))

            ctx.fill(Path(ellipseIn: CGRect(x: pivot.x - 2.3, y: pivot.y - 2.3, width: 4.6, height: 4.6)), with: .color(triggered ? .orange : .primary))
        }
        .frame(width: 52, height: 34)
        .animation(.interactiveSpring(response: 0.25, dampingFraction: 0.8), value: angle)
    }
}

// MARK: - Active Remote Handover Card

private struct AwayHandoverCard: View {
    @ObservedObject var app: AppState
    let handover: Handover
    @Environment(\.colorScheme) private var colorScheme

    private var stateLabel: String {
        if handover.state == .away && app.spriteStatus != .running {
            return "finished"
        }
        switch handover.state {
        case .sending: return "sending"
        case .away: return "working"
        case .returning: return "returning"
        default: return handover.state.rawValue
        }
    }

    private var isFinished: Bool {
        handover.state == .away && app.spriteStatus != .running
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color.accentColor.opacity(0.16))
                        .frame(width: 24, height: 24)
                    Image(systemName: isFinished ? "cloud.fill" : "icloud.and.arrow.up.fill")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                }

                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 5) {
                        Text(handover.title)
                            .font(.system(size: 12, weight: .semibold))
                            .lineLimit(1)
                        Text(relativeTime(since: handover.sentAt))
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                    Text(abbreviatePath(handover.cwd))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                Text(stateLabel)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(isFinished ? Color.green : Color.accentColor)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(
                        Capsule().fill((isFinished ? Color.green : Color.accentColor).opacity(0.14))
                    )
            }

            if let summary = app.peekSummaries[handover.id] {
                Text(summary)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(Color.primary.opacity(colorScheme == .dark ? 0.06 : 0.04))
                    )
            }

            HStack(spacing: 6) {
                Button {
                    app.peek(handover)
                } label: {
                    HStack(spacing: 4) {
                        if app.peekingID == handover.id {
                            ProgressView().controlSize(.mini)
                        } else {
                            Image(systemName: "eye")
                                .font(.system(size: 10))
                        }
                        Text("Peek")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(Color.primary.opacity(0.07))
                    )
                }
                .buttonStyle(.plain)
                .disabled(app.peekingID != nil)

                Spacer()

                Button {
                    app.bringBack(handover: handover)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.down.circle.fill")
                            .font(.system(size: 10.5))
                        Text("Bring back")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(Color.accentColor)
                    )
                }
                .buttonStyle(.plain)
                .disabled(app.activity != nil)
            }
        }
        .padding(9)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(Color.accentColor.opacity(colorScheme == .dark ? 0.11 : 0.07))
                .overlay(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .strokeBorder(Color.accentColor.opacity(0.26), lineWidth: 0.75)
                )
        )
    }
}

// MARK: - Local Session Row

private struct SessionRow: View {
    let session: LocalSession
    let isGitRepo: Bool?
    let lastWarmed: Date?
    let isBusyGlobally: Bool
    let onSend: () -> Void

    @State private var isHovered = false
    @Environment(\.colorScheme) private var colorScheme

    private var ineligible: Bool { isGitRepo == false }
    private var showSend: Bool { isHovered && !ineligible && !isBusyGlobally }

    var body: some View {
        HStack(spacing: 9) {
            sessionIndicator

            VStack(alignment: .leading, spacing: 1.5) {
                HStack(spacing: 5) {
                    Text(session.title)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(ineligible ? .secondary : .primary)
                        .lineLimit(1)

                    if session.isDesktop {
                        Image(systemName: "macwindow")
                            .font(.system(size: 9.5))
                            .foregroundStyle(.tertiary)
                            .help("A Claude desktop app session. It reopens there when the work is back.")
                    }

                    if let warmed = lastWarmed, !ineligible {
                        Image(systemName: "checkmark.icloud")
                            .font(.system(size: 10))
                            .foregroundStyle(.tertiary)
                            .help("Warm copy synced \(relativeTime(since: warmed)) ago")
                    }
                }

                Text(abbreviatePath(session.cwd))
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary.opacity(ineligible ? 0.75 : 1))
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer(minLength: 6)

            ZStack(alignment: .trailing) {
                Group {
                    if ineligible {
                        Text("no git")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.tertiary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(
                                Capsule().strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5)
                            )
                            .help("Not inside a git repository — stays on this Mac when the lid closes.")
                    } else if session.isBusy {
                        Text("working")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(.orange)
                            .padding(.horizontal, 6.5)
                            .padding(.vertical, 2)
                            .background(
                                Capsule().fill(Color.orange.opacity(0.14))
                            )
                    } else {
                        Text("idle")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.tertiary)
                    }
                }
                .opacity(showSend ? 0 : 1)

                Button(action: onSend) {
                    HStack(spacing: 3) {
                        Text("Send")
                            .font(.system(size: 11, weight: .semibold))
                        Image(systemName: "arrow.up")
                            .font(.system(size: 9.5, weight: .bold))
                    }
                    .foregroundStyle(session.isBusy ? Color.white : Color.primary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3.5)
                    .background(
                        Capsule().fill(
                            session.isBusy
                                ? Color.orange
                                : Color.primary.opacity(colorScheme == .dark ? 0.14 : 0.10)
                        )
                    )
                }
                .buttonStyle(.plain)
                .help("Hand over \(session.title) to the sandbox now")
                .opacity(showSend ? 1 : 0)
                .allowsHitTesting(showSend)
            }
            .frame(height: 22)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7.5)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(isHovered && !ineligible ? Color.primary.opacity(colorScheme == .dark ? 0.06 : 0.045) : .clear)
                .padding(.horizontal, 3)
                .padding(.vertical, 2)
        )
        .contentShape(Rectangle())
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) { isHovered = hovering }
        }
    }

    @ViewBuilder
    private var sessionIndicator: some View {
        ZStack {
            if ineligible {
                Circle()
                    .strokeBorder(Color.secondary.opacity(0.38), lineWidth: 1.2)
                    .frame(width: 7, height: 7)
            } else if session.isBusy {
                StatusDot(color: .orange, glowing: true)
            } else {
                Circle()
                    .fill(Color.secondary.opacity(0.35))
                    .frame(width: 7, height: 7)
            }
        }
        .frame(width: 10, height: 10)
    }
}

// MARK: - Recent Handover Row

private struct RecentHandoverRow: View {
    let handover: Handover
    let isBusyGlobally: Bool
    let onResume: () -> Void
    let onRetry: () -> Void
    let onDismiss: () -> Void

    @State private var isHovered = false
    @State private var copiedBranch = false
    @Environment(\.colorScheme) private var colorScheme

    private var parsed: ParsedHandoverNote {
        ParsedHandoverNote.parse(handover)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 7) {
                Image(systemName: handover.state == .failed ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                    .font(.system(size: 11.5))
                    .foregroundStyle(handover.state == .failed ? Color.orange : Color(red: 0.20, green: 0.78, blue: 0.45))

                Text(handover.title)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)

                Spacer(minLength: 4)

                ZStack(alignment: .trailing) {
                    Text(relativeTime(since: handover.sentAt))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.tertiary)
                        .monospacedDigit()
                        .opacity(isHovered ? 0 : 1)

                    HStack(spacing: 4) {
                        if handover.state == .failed {
                            RowPillButton(title: "Retry", systemImage: "arrow.clockwise", disabled: isBusyGlobally, action: onRetry)
                        } else {
                            RowPillButton(title: "Resume", systemImage: "arrow.uturn.backward", disabled: false, action: onResume)
                        }
                        Button(action: onDismiss) {
                            Image(systemName: "xmark")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(.secondary)
                                .frame(width: 18, height: 18)
                                .background(Circle().fill(Color.primary.opacity(0.07)))
                        }
                        .buttonStyle(.plain)
                        .help("Dismiss")
                    }
                    .opacity(isHovered ? 1 : 0)
                    .allowsHitTesting(isHovered)
                }
            }
            .frame(height: 20)

            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(parsed.summary)
                    .font(.system(size: 11))
                    .foregroundStyle(handover.state == .failed ? Color.orange.opacity(0.95) : .secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .help(handover.note ?? parsed.summary)

                Spacer(minLength: 2)

                if let shortBranch = parsed.shortBranch {
                    Button {
                        copyToPasteboard(handover.branch)
                        withAnimation(.easeOut(duration: 0.15)) { copiedBranch = true }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
                            withAnimation(.easeOut(duration: 0.15)) { copiedBranch = false }
                        }
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: copiedBranch ? "checkmark" : "arrow.triangle.branch")
                                .font(.system(size: 8.5, weight: .semibold))
                            Text(copiedBranch ? "Copied" : shortBranch)
                                .font(.system(size: 10, weight: .medium, design: .monospaced))
                        }
                        .foregroundStyle(copiedBranch ? Color.green : .secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.06))
                        )
                    }
                    .buttonStyle(.plain)
                    .help("Copy branch name: \(handover.branch)")
                }
            }
            .padding(.leading, 18.5)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7.5)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(isHovered ? Color.primary.opacity(colorScheme == .dark ? 0.055 : 0.04) : .clear)
                .padding(.horizontal, 3)
                .padding(.vertical, 2)
        )
        .contentShape(Rectangle())
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) { isHovered = hovering }
        }
    }
}

private struct ParsedHandoverNote {
    let summary: String
    let shortBranch: String?

    static func parse(_ h: Handover) -> ParsedHandoverNote {
        let note = (h.note ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !note.isEmpty else {
            return ParsedHandoverNote(summary: h.state == .failed ? "Hand-over failed" : "Returned", shortBranch: nil)
        }

        let suffix = String(h.id.suffix(4))
        let shortBranch = "…\(suffix)"

        if note.hasPrefix("Claude made no file changes") {
            return ParsedHandoverNote(summary: "No file changes", shortBranch: nil)
        }
        if let range = note.range(of: ". Also kept on branch ") {
            return ParsedHandoverNote(summary: String(note[..<range.lowerBound]), shortBranch: shortBranch)
        }
        if note.hasPrefix("You edited the project meanwhile") {
            return ParsedHandoverNote(summary: "Local edits kept · Sandbox work on branch", shortBranch: shortBranch)
        }
        if note.hasPrefix("Claude's changes are on branch") {
            return ParsedHandoverNote(summary: "Patch conflict · saved on branch", shortBranch: shortBranch)
        }
        if h.state == .failed {
            let cleaned = note.replacingOccurrences(of: ": fatal: ", with: ": ")
            return ParsedHandoverNote(summary: cleaned, shortBranch: nil)
        }
        return ParsedHandoverNote(summary: note, shortBranch: nil)
    }
}

// MARK: - In-Popover Settings Pane

private struct SettingsPane: View {
    @ObservedObject var app: AppState
    let onBack: () -> Void
    @State private var refreshing = false
    @State private var copiedSandbox = false

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                Button(action: onBack) {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 11, weight: .semibold))
                        Text("Back")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(Color.primary.opacity(0.06))
                    )
                }
                .buttonStyle(.plain)

                Spacer()

                Text("Settings")
                    .font(.system(size: 13.5, weight: .semibold))

                Spacer()

                Color.clear.frame(width: 48, height: 1)
            }

            VStack(alignment: .leading, spacing: 6) {
                SectionHeader(title: "Lid Triggers", count: nil) { EmptyView() }
                CardContainer {
                    VStack(spacing: 10) {
                        HStack(spacing: 10) {
                            MiniHingeGauge(
                                angle: app.angle ?? app.config.closeAngle,
                                closeAngle: app.config.closeAngle
                            )
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Close <\(Int(app.config.closeAngle))° · open >\(Int(app.config.openAngle))°")
                                    .font(.system(size: 11.5, weight: .medium))
                                    .monospacedDigit()
                                Text("SSH pre-warms at \(Int(app.config.closeAngle + 30))° while busy.")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 0)
                        }

                        VStack(spacing: 6) {
                            HStack {
                                Text("Hand over angle")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Text("\(Int(app.config.closeAngle))°")
                                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                                    .monospacedDigit()
                            }
                            Slider(
                                value: Binding(
                                    get: { app.config.closeAngle },
                                    set: { v in
                                        app.updateConfig {
                                            $0.closeAngle = v
                                            if $0.openAngle < v + 10 { $0.openAngle = v + 10 }
                                        }
                                    }
                                ),
                                in: 15...65,
                                step: 5
                            )
                            .controlSize(.small)

                            HStack {
                                Text("Return angle")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Text("\(Int(app.config.openAngle))°")
                                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                                    .monospacedDigit()
                            }
                            Slider(
                                value: Binding(
                                    get: { app.config.openAngle },
                                    set: { v in
                                        app.updateConfig {
                                            $0.openAngle = max(v, $0.closeAngle + 10)
                                        }
                                    }
                                ),
                                in: 50...110,
                                step: 5
                            )
                            .controlSize(.small)
                        }
                    }
                    .padding(11)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                SectionHeader(title: "Behavior", count: nil) { EmptyView() }
                CardContainer {
                    VStack(spacing: 0) {
                        SettingsSwitchRow(
                            title: "Hand over on lid close",
                            subtitle: nil,
                            isOn: Binding(
                                get: { app.config.autoHandover },
                                set: { v in app.updateConfig { $0.autoHandover = v } }
                            )
                        )
                        CardSeparator()
                        SettingsSwitchRow(
                            title: "Reopen terminal on return",
                            subtitle: nil,
                            isOn: Binding(
                                get: { app.config.resumeOnReturn },
                                set: { v in app.updateConfig { $0.resumeOnReturn = v } }
                            )
                        )
                        CardSeparator()
                        SettingsSwitchRow(
                            title: "Keep warm project copies",
                            subtitle: "Syncs every \(Int(app.config.warmCopyInterval / 60))m while Claude is busy",
                            isOn: Binding(
                                get: { app.config.keepWarmCopy },
                                set: { v in app.updateConfig { $0.keepWarmCopy = v } }
                            )
                        )
                    }
                }
            }

            sandboxCard

            VStack(alignment: .leading, spacing: 6) {
                SectionHeader(title: "Environment", count: nil) { EmptyView() }
                CardContainer {
                    VStack(spacing: 0) {
                        HStack {
                            Text("Terminal")
                                .font(.system(size: 12))
                            Spacer()
                            Picker("", selection: Binding(
                                get: { app.config.terminalApp },
                                set: { v in app.updateConfig { $0.terminalApp = v } }
                            )) {
                                Text("Terminal").tag("Terminal")
                                Text("iTerm").tag("iTerm")
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                            .frame(width: 132)
                            .controlSize(.small)
                        }
                        .padding(.horizontal, 11)
                        .padding(.vertical, 8)

                        CardSeparator()

                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text("Setup")
                                    .font(.system(size: 12))
                                Text(app.setupRequiredDone
                                     ? "All steps done"
                                     : "\(app.setupRequiredCount) of \(app.setupRequiredTotal) required steps done")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Open setup") {
                                withAnimation(.easeInOut(duration: 0.18)) {
                                    onBack()
                                    app.openSetup()
                                }
                            }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                        }
                        .padding(.horizontal, 11)
                        .padding(.vertical, 8)
                    }
                }
            }

            updatesCard
        }
    }

    private var updatesCard: some View {
        let u = app.updater
        return VStack(alignment: .leading, spacing: 6) {
            SectionHeader(title: "Updates", count: nil) { EmptyView() }
            CardContainer {
                VStack(spacing: 0) {
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 1) {
                            HStack(spacing: 5) {
                                Text("Version \(u.currentVersion)")
                                    .font(.system(size: 12, weight: .medium))
                                Text("(\(u.currentBuild))")
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundStyle(.secondary)
                            }
                            Text(updateStatusLine(u))
                                .font(.system(size: 10.5))
                                .foregroundStyle(u.availableBadge != nil ? Color.orange : Color.secondary)
                        }
                        Spacer(minLength: 4)
                        Button(u.availableBadge != nil ? "Update…" : "Check now") {
                            u.availableBadge != nil ? u.openAvailableUpdate() : u.checkForUpdates()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                    .padding(.horizontal, 11)
                    .padding(.vertical, 8)

                    if u.isConfigured {
                        CardSeparator()
                        SettingsSwitchRow(
                            title: "Check automatically",
                            subtitle: nil,
                            isOn: Binding(
                                get: { u.automaticallyChecks },
                                set: { u.automaticallyChecks = $0 }
                            )
                        )
                    }
                }
            }
        }
    }

    private func updateStatusLine(_ u: UpdateController) -> String {
        if let available = u.availableBadge {
            return "Unhinged \(available.version) is available"
        }
        if !u.isConfigured {
            return u.configurationNote ?? "Automatic updates off in local build"
        }
        if let checked = u.lastChecked {
            return "Checked \(relativeTime(since: checked))"
        }
        return "Automatic checks via Sparkle"
    }

    private var sandboxCard: some View {
        let p = app.config.sandboxProvider
        return VStack(alignment: .leading, spacing: 6) {
            SectionHeader(title: "\(p.name) Sandbox", count: nil) { EmptyView() }
            CardContainer {
                VStack(spacing: 0) {
                    HStack(spacing: 9) {
                        ZStack {
                            Circle()
                                .fill(p == .sprites ? p.badgeFill.opacity(0.22) : p.badgeFill)
                                .frame(width: 26, height: 26)
                            if p == .sprites {
                                SandboxMark(provider: .sprites, height: 22)
                            } else {
                                SandboxMark(provider: .boat, height: 10)
                                    .foregroundStyle(.white)
                            }
                        }

                        VStack(alignment: .leading, spacing: 1) {
                            Button {
                                copyToPasteboard(app.sandboxName)
                                copiedSandbox = true
                                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copiedSandbox = false }
                            } label: {
                                HStack(spacing: 4) {
                                    Text(app.sandboxName)
                                        .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                    Image(systemName: copiedSandbox ? "checkmark" : "doc.on.doc")
                                        .font(.system(size: 9))
                                        .foregroundStyle(copiedSandbox ? Color.green : Color.secondary.opacity(0.65))
                                }
                            }
                            .buttonStyle(.plain)
                            .help("Click to copy sandbox name")

                            Text(p == .boat
                                 ? "\(app.config.boatType == "small" ? "Small" : "Default") VM · auto-stops"
                                 : (app.config.org.isEmpty ? "Sprites · no org yet" : "Sprites · org: \(app.config.org)"))
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                        }

                        Spacer(minLength: 4)

                        Button {
                            refreshing = true
                            Task {
                                await app.checkSprite()
                                refreshing = false
                            }
                        } label: {
                            HStack(spacing: 4) {
                                if refreshing {
                                    ProgressView().controlSize(.mini)
                                } else {
                                    Image(systemName: "arrow.clockwise")
                                        .font(.system(size: 10))
                                }
                                Text("Check")
                                    .font(.system(size: 11, weight: .medium))
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(refreshing)
                    }
                    .padding(.horizontal, 11)
                    .padding(.vertical, 8.5)

                    if p == .boat {
                        CardSeparator()

                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("Away window")
                                    .font(.system(size: 12))
                                Spacer()
                                Picker("", selection: Binding(
                                    get: { nearestAwayHours(app.config.awayHours) },
                                    set: { v in app.updateConfig { $0.awayHours = v } }
                                )) {
                                    Text("1h").tag(1.0)
                                    Text("2h").tag(2.0)
                                    Text("4h").tag(4.0)
                                    Text("8h").tag(8.0)
                                }
                                .pickerStyle(.segmented)
                                .labelsHidden()
                                .frame(width: 152)
                                .controlSize(.small)
                            }
                            Text("Auto-stops after this window (trial caps at 2h). Drops to 10m once back.")
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.horizontal, 11)
                        .padding(.vertical, 8.5)

                        CardSeparator()

                        HStack {
                            VStack(alignment: .leading, spacing: 1) {
                                Text("Sandbox size")
                                    .font(.system(size: 12))
                                Text("Used when creating a new sandbox")
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Picker("", selection: Binding(
                                get: { app.config.boatType == "small" ? "small" : "default" },
                                set: { v in app.updateConfig { $0.boatType = v } }
                            )) {
                                Text("Small").tag("small")
                                Text("Default").tag("default")
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                            .frame(width: 128)
                            .controlSize(.small)
                        }
                        .padding(.horizontal, 11)
                        .padding(.vertical, 8.5)
                    }
                }
            }
        }
    }

    private func nearestAwayHours(_ hours: Double) -> Double {
        let choices = [1.0, 2.0, 4.0, 8.0]
        return choices.min(by: { abs($0 - hours) < abs($1 - hours) }) ?? 4.0
    }
}

private struct SettingsSwitchRow: View {
    let title: String
    let subtitle: String?
    @Binding var isOn: Bool

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 12))
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            Toggle("", isOn: $isOn)
                .toggleStyle(.switch)
                .labelsHidden()
                .controlSize(.small)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
    }
}

// MARK: - Reusable Primitives

private struct SectionHeader<Trailing: View>: View {
    let title: String
    let count: Int?
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 6) {
            Text(title.uppercased())
                .font(.system(size: 10, weight: .semibold))
                .tracking(0.6)
                .foregroundStyle(.secondary)

            if let count, count > 0 {
                Text("\(count)")
                    .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(Capsule().fill(Color.primary.opacity(0.08)))
            }

            Spacer()

            trailing()
        }
        .padding(.horizontal, 3)
    }
}

private struct CardContainer<Content: View>: View {
    @Environment(\.colorScheme) private var colorScheme
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(Color.primary.opacity(colorScheme == .dark ? 0.05 : 0.035))
            )
            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.08), lineWidth: 0.5)
            )
    }
}

private struct CardSeparator: View {
    var body: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.07))
            .frame(height: 0.5)
    }
}

private struct StatusDot: View {
    let color: Color
    let glowing: Bool

    var body: some View {
        ZStack {
            if glowing {
                Circle()
                    .fill(color.opacity(0.28))
                    .frame(width: 13, height: 13)
            }
            Circle()
                .fill(color)
                .frame(width: 7, height: 7)
        }
        .frame(width: 10, height: 10)
    }
}

private struct AutoHandoverPill: View {
    let isOn: Bool
    let closeAngle: Int
    let hasSensor: Bool
    let action: () -> Void

    @State private var isHovered = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Circle()
                    .fill(isOn ? Color(red: 0.20, green: 0.80, blue: 0.48) : Color.secondary.opacity(0.4))
                    .frame(width: 6.5, height: 6.5)
                Text(isOn ? "Auto on lid close" : "Auto-handover off")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(isOn ? .primary : .secondary)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(
                Capsule()
                    .fill(
                        isHovered
                            ? Color.primary.opacity(colorScheme == .dark ? 0.12 : 0.09)
                            : Color.primary.opacity(colorScheme == .dark ? 0.07 : 0.05)
                    )
                    .overlay(
                        Capsule()
                            .strokeBorder(Color.primary.opacity(0.09), lineWidth: 0.5)
                    )
            )
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(
            hasSensor
                ? "Toggle automatic hand-over when the lid closes below \(closeAngle)°"
                : "Toggle automatic hand-over when this Mac sleeps"
        )
    }
}

private struct FooterIconButton: View {
    let systemImage: String
    let help: String
    var tint: Color = .secondary
    let action: () -> Void

    @State private var isHovered = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(isHovered ? .primary : tint)
                .frame(width: 26, height: 26)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(isHovered ? Color.primary.opacity(colorScheme == .dark ? 0.12 : 0.09) : .clear)
                )
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(help)
    }
}

private struct MiniActionButton: View {
    let title: String
    let systemImage: String
    let tint: Color
    let disabled: Bool
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: systemImage)
                    .font(.system(size: 10))
                Text(title)
                    .font(.system(size: 10.5, weight: .semibold))
            }
            .foregroundStyle(tint)
            .padding(.horizontal, 7)
            .padding(.vertical, 2.5)
            .background(
                Capsule().fill(tint.opacity(isHovered ? 0.20 : 0.12))
            )
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.45 : 1)
        .onHover { isHovered = $0 }
    }
}

private struct RowPillButton: View {
    let title: String
    let systemImage: String
    let disabled: Bool
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Button(action: action) {
            HStack(spacing: 3) {
                Image(systemName: systemImage)
                    .font(.system(size: 9, weight: .semibold))
                Text(title)
                    .font(.system(size: 10.5, weight: .medium))
            }
            .foregroundStyle(.primary)
            .padding(.horizontal, 7)
            .padding(.vertical, 2.5)
            .background(
                Capsule().fill(Color.primary.opacity(colorScheme == .dark ? 0.13 : 0.09))
            )
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.45 : 1)
    }
}

// MARK: - Formatting Helpers

private func abbreviatePath(_ path: String) -> String {
    path.hasPrefix(Paths.home) ? "~" + path.dropFirst(Paths.home.count) : path
}

private func relativeTime(since date: Date) -> String {
    let seconds = max(0, Int(Date().timeIntervalSince(date)))
    if seconds < 45 { return "just now" }
    let minutes = seconds / 60
    if minutes < 60 { return "\(minutes)m ago" }
    let hours = minutes / 60
    if hours < 24 { return "\(hours)h ago" }
    let days = hours / 24
    return "\(days)d ago"
}

private func copyToPasteboard(_ text: String) {
    let pb = NSPasteboard.general
    pb.clearContents()
    pb.setString(text, forType: .string)
}
