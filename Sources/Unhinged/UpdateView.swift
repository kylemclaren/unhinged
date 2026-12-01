import AppKit
import SwiftUI

/// Unhinged's custom Sparkle updater window — a tactile hardware-instrument update sheet
/// driven directly by `UpdateController` (`SPUUserDriver`).
struct UpdateWindowView: View {
    @ObservedObject var updater: UpdateController
    var animate: Bool = true
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(spacing: 0) {
            UpdateInstrumentStage(
                phase: updater.phase,
                currentVersion: updater.currentVersion,
                animate: animate
            )
            .frame(height: 158)

            VStack(alignment: .leading, spacing: 12) {
                headerBlock

                if case .downloading(_, let received, let expected) = updater.phase {
                    downloadMeter(received: received, expected: expected)
                } else if case .extracting(_, let progress) = updater.phase {
                    extractingMeter(progress: progress)
                }

                if let info = activeInfo, showsReleaseNotes {
                    ReleaseNotesCard(info: info, bulletTint: bulletAccent)
                }

                if case .installing(_, let waiting) = updater.phase, waiting {
                    handoverWaitCallout
                }

                if case .error(_, let detail) = updater.phase, let detail, !detail.isEmpty {
                    Text(detail)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(Color.primary.opacity(colorScheme == .dark ? 0.05 : 0.04))
                        )
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 16)
            .padding(.bottom, 16)

            Rectangle()
                .fill(Color.primary.opacity(colorScheme == .dark ? 0.09 : 0.08))
                .frame(height: 0.5)

            footerBar
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
        }
        .frame(width: 392)
        .fixedSize(horizontal: false, vertical: true)
        .background(surfaceBackground)
        .ignoresSafeArea(.container, edges: .top)
    }

    private var surfaceBackground: some View {
        Group {
            if colorScheme == .dark {
                Color(red: 0.115, green: 0.12, blue: 0.132)
            } else {
                Color(white: 0.965)
            }
        }
    }

    private var activeInfo: UpdateController.UpdateInfo? {
        switch updater.phase {
        case .available(let i, _),
             .downloading(let i, _, _),
             .extracting(let i, _),
             .readyToInstall(let i),
             .installing(let i, _):
            return i
        default:
            return nil
        }
    }

    private var showsReleaseNotes: Bool {
        switch updater.phase {
        case .available, .readyToInstall:
            return true
        default:
            return false
        }
    }

    private var bulletAccent: Color {
        if case .readyToInstall = updater.phase {
            return Color(red: 0.20, green: 0.80, blue: 0.48)
        }
        return .orange
    }

    // MARK: - Header

    private var headerBlock: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(headline)
                    .font(.system(size: 17.5, weight: .semibold, design: .rounded))
                    .tracking(-0.2)
                Spacer(minLength: 4)
                if let badge = trailingMeta {
                    Text(badge)
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
            }

            Text(subline)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var headline: String {
        switch updater.phase {
        case .idle, .checking:
            return "Checking for updates"
        case .available(let info, let stage):
            return stage == .downloaded ? "Unhinged \(info.version) downloaded" : "Unhinged \(info.version) is ready"
        case .downloading(let info, _, _):
            return "Downloading \(info.version)"
        case .extracting(let info, _):
            return "Verifying \(info.version)"
        case .readyToInstall(let info):
            return "Ready to switch to \(info.version)"
        case .installing(let info, let waiting):
            return waiting ? "Standing by to relaunch" : "Installing \(info.version)"
        case .upToDate:
            return "You're up to date"
        case .error(let title, _):
            return title
        }
    }

    private var trailingMeta: String? {
        switch updater.phase {
        case .available(let info, _):
            return info.contentLength > 0 ? formatBytes(info.contentLength) : nil
        case .downloading(_, let received, let expected):
            guard expected > 0 else { return formatBytes(received) }
            let pct = Int((Double(min(received, expected)) / Double(expected) * 100).rounded())
            return "\(pct)%"
        case .extracting(_, let progress):
            return "\(Int((progress * 100).rounded()))%"
        case .readyToInstall(let info):
            return "build \(info.build)"
        case .upToDate:
            return "v\(updater.currentVersion)"
        default:
            return nil
        }
    }

    private var subline: String {
        switch updater.phase {
        case .idle, .checking:
            return "Checking the release feed for a newer build than \(updater.currentVersion)…"
        case .available(let info, let stage):
            if info.isInformationOnly {
                return "A manual update is posted on the release page."
            }
            var parts = ["You're on \(info.currentVersion)"]
            if let date = info.releaseDate {
                parts.append("released \(Self.shortDate.string(from: date))")
            }
            if stage == .downloaded {
                parts.append("already downloaded")
            }
            return parts.joined(separator: " · ")
        case .downloading(_, let received, let expected):
            if expected > 0 {
                return "\(formatBytes(received)) of \(formatBytes(expected)) downloaded"
            }
            return "\(formatBytes(received)) downloaded"
        case .extracting:
            return "Checking EdDSA signature and unpacking the app bundle…"
        case .readyToInstall(let info):
            return "Signature verified. Relaunch to swap \(info.currentVersion) for \(info.version)."
        case .installing(_, let waiting):
            return waiting
                ? "Your active hand-over will finish first, then Unhinged will restart cleanly."
                : "Swapping the app bundle and reopening in the menu bar…"
        case .upToDate(let checkedAt):
            return "Unhinged \(updater.currentVersion) (build \(updater.currentBuild)) is the latest release · checked \(Self.timeOnly.string(from: checkedAt))."
        case .error:
            return "Check your connection or try again in a moment."
        }
    }

    // MARK: - Live Progress Meters

    private func downloadMeter(received: UInt64, expected: UInt64) -> some View {
        let fraction = expected > 0 ? min(1, Double(received) / Double(expected)) : 0
        return GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.08))
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [Color(red: 0.22, green: 0.74, blue: 0.98), Color(red: 0.15, green: 0.48, blue: 0.98)],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: max(8, geo.size.width * fraction))
            }
        }
        .frame(height: 5)
    }

    private func extractingMeter(progress: Double) -> some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.08))
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [Color(red: 0.22, green: 0.78, blue: 0.76), Color(red: 0.18, green: 0.80, blue: 0.48)],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: max(12, geo.size.width * min(max(progress, 0.08), 1)))
            }
        }
        .frame(height: 5)
    }

    private var handoverWaitCallout: some View {
        HStack(spacing: 8) {
            Image(systemName: "arrow.triangle.2.circlepath")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.orange)
            Text("A hand-over is in flight. Relaunch is queued until it finishes.")
                .font(.system(size: 11.5))
                .foregroundStyle(.primary.opacity(0.9))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color.orange.opacity(colorScheme == .dark ? 0.15 : 0.10))
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(Color.orange.opacity(0.32), lineWidth: 0.5)
                )
        )
    }

    // MARK: - Footer Bar

    @ViewBuilder
    private var footerBar: some View {
        switch updater.phase {
        case .idle, .checking:
            HStack {
                Spacer()
                SecondaryUpdaterButton(title: "Cancel") { updater.cancelActiveOperation() }
            }

        case .available(let info, let stage):
            HStack(spacing: 8) {
                if !info.isCritical {
                    Button("Skip") { updater.skipThisVersion() }
                        .buttonStyle(.plain)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 4)
                }
                Spacer()
                SecondaryUpdaterButton(title: "Later") { updater.deferUpdate() }
                PrimaryUpdaterButton(
                    title: info.isInformationOnly
                        ? "View release"
                        : (stage == .downloaded ? "Install & relaunch" : "Update to \(info.version)"),
                    systemImage: info.isInformationOnly ? "arrow.up.right" : "arrow.down.circle.fill",
                    gradient: [Color.orange, Color(red: 0.94, green: 0.42, blue: 0.12)]
                ) {
                    updater.installOrRelaunch()
                }
            }

        case .downloading:
            HStack {
                Label("Signed release", systemImage: "checkmark.seal")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                Spacer()
                SecondaryUpdaterButton(title: "Cancel") { updater.cancelActiveOperation() }
            }

        case .extracting:
            HStack {
                Label("Verifying EdDSA signature", systemImage: "lock.shield")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                Spacer()
                ProgressView()
                    .controlSize(.small)
            }

        case .readyToInstall(let info):
            HStack(spacing: 8) {
                Label("Verified", systemImage: "checkmark.seal.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color(red: 0.20, green: 0.80, blue: 0.48))
                Spacer()
                SecondaryUpdaterButton(title: "Later") { updater.deferUpdate() }
                PrimaryUpdaterButton(
                    title: "Relaunch to \(info.version)",
                    systemImage: "arrow.clockwise.circle.fill",
                    gradient: [Color(red: 0.16, green: 0.78, blue: 0.48), Color(red: 0.08, green: 0.62, blue: 0.42)]
                ) {
                    updater.installOrRelaunch()
                }
            }

        case .installing(_, let waiting):
            HStack {
                ProgressView().controlSize(.small)
                Text(waiting ? "Waiting for hand-over…" : "Relaunching…")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
                Spacer()
            }

        case .upToDate:
            HStack {
                Label("Automatic checks \(updater.automaticallyChecks ? "on" : "off")", systemImage: "sparkles")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Spacer()
                PrimaryUpdaterButton(
                    title: "Done",
                    systemImage: "checkmark",
                    gradient: [Color.accentColor, Color(red: 0.12, green: 0.44, blue: 0.94)]
                ) {
                    updater.acknowledgeAndClose()
                }
            }

        case .error:
            HStack(spacing: 8) {
                Spacer()
                SecondaryUpdaterButton(title: "Close") { updater.acknowledgeAndClose() }
                if updater.isConfigured {
                    PrimaryUpdaterButton(
                        title: "Try again",
                        systemImage: "arrow.clockwise",
                        gradient: [Color.orange, Color(red: 0.94, green: 0.42, blue: 0.12)]
                    ) {
                        updater.acknowledgeAndClose()
                        updater.checkForUpdates()
                    }
                }
            }
        }
    }

    private static let shortDate: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MMM d"
        return f
    }()

    private static let timeOnly: DateFormatter = {
        let f = DateFormatter()
        f.timeStyle = .short
        f.dateStyle = .none
        return f
    }()

    private func formatBytes(_ bytes: UInt64) -> String {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useMB, .useKB]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: Int64(bytes))
    }
}

// MARK: - Kinetic Instrument Stage Hero

private struct UpdateInstrumentStage: View {
    let phase: UpdateController.Phase
    let currentVersion: String
    let animate: Bool
    @Environment(\.colorScheme) private var colorScheme

    private var targetVersion: String? {
        switch phase {
        case .available(let i, _),
             .downloading(let i, _, _),
             .extracting(let i, _),
             .readyToInstall(let i),
             .installing(let i, _):
            return i.version
        default:
            return nil
        }
    }

    private var shouldAnimate: Bool {
        guard animate else { return false }
        switch phase {
        case .checking, .available, .downloading, .extracting, .installing:
            return true
        default:
            return false
        }
    }

    private var accentColor: Color {
        switch phase {
        case .checking: return Color(red: 0.30, green: 0.72, blue: 0.98)
        case .available: return Color.orange
        case .downloading: return Color(red: 0.24, green: 0.74, blue: 0.98)
        case .extracting: return Color(red: 0.20, green: 0.80, blue: 0.72)
        case .readyToInstall, .installing, .upToDate: return Color(red: 0.20, green: 0.80, blue: 0.48)
        case .error: return Color(red: 0.95, green: 0.36, blue: 0.32)
        case .idle: return .secondary
        }
    }

    var body: some View {
        ZStack {
            // Recessed instrument chamber gradient
            RadialGradient(
                colors: [
                    accentColor.opacity(colorScheme == .dark ? 0.20 : 0.13),
                    accentColor.opacity(colorScheme == .dark ? 0.05 : 0.03),
                    Color.primary.opacity(colorScheme == .dark ? 0.025 : 0.015)
                ],
                center: UnitPoint(x: targetVersion != nil ? 0.68 : 0.50, y: 0.42),
                startRadius: 8,
                endRadius: 200
            )

            if shouldAnimate {
                TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
                    let t = timeline.date.timeIntervalSinceReferenceDate
                    let cycle = (t / 2.4).truncatingRemainder(dividingBy: 1.0)
                    stageCanvas(cycle: cycle)
                }
            } else {
                stageCanvas(cycle: 0.62)
            }

            // Quiet signature mark in upper-right corner
            VStack {
                HStack {
                    Spacer()
                    if let pill = cornerPill {
                        Text(pill)
                            .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(accentColor)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2.5)
                            .background(
                                Capsule()
                                    .fill(accentColor.opacity(colorScheme == .dark ? 0.16 : 0.12))
                                    .overlay(Capsule().strokeBorder(accentColor.opacity(0.30), lineWidth: 0.5))
                            )
                    }
                }
                Spacer()
            }
            .padding(.top, 10)
            .padding(.trailing, 14)

            // Subtle bottom seam
            VStack {
                Spacer()
                Rectangle()
                    .fill(Color.primary.opacity(colorScheme == .dark ? 0.09 : 0.08))
                    .frame(height: 0.5)
            }
        }
    }

    private var cornerPill: String? {
        switch phase {
        case .available(let i, _): return i.isCritical ? "Critical" : "New release"
        case .downloading: return "Downloading"
        case .extracting: return "Verifying"
        case .readyToInstall: return "Verified"
        case .upToDate: return "Latest"
        default: return nil
        }
    }

    @ViewBuilder
    private func stageCanvas(cycle: Double) -> some View {
        if let target = targetVersion {
            transitionBridge(targetVersion: target, cycle: cycle)
        } else {
            singleCenterInstrument(cycle: cycle)
        }
    }

    private var stageCurrentVersion: String {
        switch phase {
        case .available(let i, _),
             .downloading(let i, _, _),
             .extracting(let i, _),
             .readyToInstall(let i),
             .installing(let i, _):
            return i.currentVersion
        default:
            return currentVersion
        }
    }

    private static let stageWidth: CGFloat = 392
    private static let stageHeight: CGFloat = 158

    /// Left-to-right kinetic version bridge: current hinge → parabolic spark arc → illuminated target version dial.
    private func transitionBridge(targetVersion: String, cycle: Double) -> some View {
        let dialCenter = CGPoint(x: Self.stageWidth * 0.72, y: Self.stageHeight * 0.52)
        let hingePivot = CGPoint(x: Self.stageWidth * 0.22, y: Self.stageHeight * 0.66)

        let bridgeProgress: Double = {
            switch phase {
            case .downloading(_, let r, let e):
                return e > 0 ? min(1, Double(r) / Double(e)) : 0.25
            case .extracting, .readyToInstall, .installing:
                return 1.0
            default:
                return 0.0
            }
        }()

        let dialProgress: Double = {
            switch phase {
            case .downloading(_, let r, let e):
                return e > 0 ? min(1, Double(r) / Double(e)) : 0.25
            case .extracting(_, let p):
                return max(0.08, p)
            case .readyToInstall, .installing:
                return 1.0
            default:
                return 0.0
            }
        }()

        let isDownloadingOrMore: Bool = {
            switch phase {
            case .downloading, .extracting, .readyToInstall, .installing: return true
            default: return false
            }
        }()

        return ZStack {
                Canvas { ctx, size in
                    let baseLen: CGFloat = 52
                    let lidLen: CGFloat = 48
                    let arcR: CGFloat = 38
                    let lidAngle: Double = 82

                    func pt(_ deg: Double, _ r: CGFloat) -> CGPoint {
                        let rad = deg * .pi / 180
                        return CGPoint(
                            x: hingePivot.x + r * CGFloat(cos(rad)),
                            y: hingePivot.y - r * CGFloat(sin(rad))
                        )
                    }

                    // 1. Subtle protractor degree ticks around the hinge
                    var outerGuide = Path()
                    outerGuide.addArc(center: hingePivot, radius: arcR + 12, startAngle: .degrees(0), endAngle: .degrees(-120), clockwise: true)
                    ctx.stroke(outerGuide, with: .color(.primary.opacity(0.06)), style: StrokeStyle(lineWidth: 1, dash: [2, 5]))

                    for deg in stride(from: 0.0, through: 120.0, by: 30.0) {
                        var tick = Path()
                        tick.move(to: pt(deg, arcR - 2))
                        tick.addLine(to: pt(deg, arcR + 3))
                        ctx.stroke(tick, with: .color(.primary.opacity(0.14)), lineWidth: 1)
                    }

                    // 2. Hinge arc & trigger zone
                    var wedge = Path()
                    wedge.move(to: hingePivot)
                    wedge.addArc(center: hingePivot, radius: arcR, startAngle: .degrees(0), endAngle: .degrees(-45), clockwise: true)
                    wedge.closeSubpath()
                    ctx.fill(wedge, with: .color(accentColor.opacity(0.10)))

                    var sweepArc = Path()
                    sweepArc.addArc(center: hingePivot, radius: arcR, startAngle: .degrees(0), endAngle: .degrees(-120), clockwise: true)
                    ctx.stroke(sweepArc, with: .color(.primary.opacity(0.12)), lineWidth: 1.1)

                    // 3. Soft ambient bloom behind target dial
                    let haloPulse = 0.24 + 0.08 * sin(cycle * .pi * 2)
                    ctx.fill(
                        Path(ellipseIn: CGRect(x: dialCenter.x - 56, y: dialCenter.y - 56, width: 112, height: 112)),
                        with: .radialGradient(
                            Gradient(colors: [accentColor.opacity(haloPulse), accentColor.opacity(haloPulse * 0.25), .clear]),
                            center: dialCenter,
                            startRadius: 16,
                            endRadius: 56
                        )
                    )

                    // 4. Parabolic flight bridge from lid tip to target dial
                    let lidTip = pt(lidAngle, lidLen)
                    let startPt = CGPoint(x: lidTip.x + 10, y: lidTip.y + 4)
                    let endPt = CGPoint(x: dialCenter.x - 38, y: dialCenter.y - 4)
                    let ctrlPt = CGPoint(x: (startPt.x + endPt.x) * 0.5, y: min(startPt.y, endPt.y) - 24)

                    var fullBridge = Path()
                    fullBridge.move(to: startPt)
                    fullBridge.addQuadCurve(to: endPt, control: ctrlPt)
                    ctx.stroke(
                        fullBridge,
                        with: .color(accentColor.opacity(isDownloadingOrMore ? 0.25 : 0.45)),
                        style: StrokeStyle(lineWidth: 1.6, lineCap: .round, dash: [3.5, 4.5])
                    )

                    // Active solid filament for download/extract/ready progress
                    if isDownloadingOrMore {
                        let trimmed = fullBridge.trimmedPath(from: 0, to: CGFloat(max(0.05, bridgeProgress)))
                        ctx.stroke(
                            trimmed,
                            with: .color(accentColor.opacity(0.90)),
                            style: StrokeStyle(lineWidth: 2.2, lineCap: .round)
                        )
                    }

                    // Traveling spark comet
                    let sparkT: CGFloat = {
                        switch phase {
                        case .downloading: return CGFloat(bridgeProgress)
                        case .extracting, .readyToInstall, .installing: return 1.0
                        default: return CGFloat(cycle)
                        }
                    }()
                    let inv = 1 - sparkT
                    let sx = inv * inv * startPt.x + 2 * inv * sparkT * ctrlPt.x + sparkT * sparkT * endPt.x
                    let sy = inv * inv * startPt.y + 2 * inv * sparkT * ctrlPt.y + sparkT * sparkT * endPt.y
                    let fade = isDownloadingOrMore ? 1.0 : sin(Double(sparkT) * .pi)
                    ctx.fill(
                        Path(ellipseIn: CGRect(x: sx - 8, y: sy - 8, width: 16, height: 16)),
                        with: .color(accentColor.opacity(0.30 * fade))
                    )
                    ctx.fill(
                        Path(ellipseIn: CGRect(x: sx - 3, y: sy - 3, width: 6, height: 6)),
                        with: .color(accentColor.opacity(0.95 * max(0.35, fade)))
                    )

                    // 5. Drafted MacBook base + lid
                    ctx.fill(
                        Path(ellipseIn: CGRect(x: hingePivot.x - 4, y: hingePivot.y + 3, width: baseLen + 8, height: 4.5)),
                        with: .color(.black.opacity(colorScheme == .dark ? 0.30 : 0.10))
                    )

                    var base = Path()
                    base.move(to: hingePivot)
                    base.addLine(to: CGPoint(x: hingePivot.x + baseLen, y: hingePivot.y))
                    ctx.stroke(base, with: .color(.primary.opacity(0.48)), style: StrokeStyle(lineWidth: 4, lineCap: .round))

                    var lid = Path()
                    lid.move(to: hingePivot)
                    lid.addLine(to: lidTip)
                    ctx.stroke(lid, with: .color(.primary.opacity(0.90)), style: StrokeStyle(lineWidth: 4, lineCap: .round))

                    ctx.fill(
                        Path(ellipseIn: CGRect(x: hingePivot.x - 3, y: hingePivot.y - 3, width: 6, height: 6)),
                        with: .color(.primary.opacity(0.92))
                    )
                }

                // Current version caption anchored beneath the laptop base
                Text("v\(stageCurrentVersion)")
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .position(x: hingePivot.x + 26, y: hingePivot.y + 22)

            // Target version precision dial on the right
            targetDial(version: targetVersion, progress: dialProgress, cycle: cycle)
                .position(dialCenter)
        }
        .frame(width: Self.stageWidth, height: Self.stageHeight)
    }

    private func targetDial(version: String, progress: Double, cycle: Double) -> some View {
        let isExtracting: Bool = {
            if case .extracting = phase { return true }
            return false
        }()
        let isReady: Bool = {
            if case .readyToInstall = phase { return true }
            if case .installing = phase { return true }
            return false
        }()

        return ZStack {
            // Core machined disc
            Circle()
                .fill(colorScheme == .dark
                      ? Color(red: 0.14, green: 0.15, blue: 0.17)
                      : Color.white)
                .frame(width: 66, height: 66)
                .shadow(color: accentColor.opacity(colorScheme == .dark ? 0.25 : 0.18), radius: 10, y: 2)

            // Track ring
            Circle()
                .stroke(Color.primary.opacity(colorScheme == .dark ? 0.12 : 0.09), lineWidth: 2.5)
                .frame(width: 66, height: 66)

            // Active progress / verification ring
            if isExtracting {
                Circle()
                    .trim(from: 0, to: 0.34)
                    .stroke(accentColor, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .frame(width: 66, height: 66)
                    .rotationEffect(.degrees(cycle * 360 - 90))
            } else if progress > 0 {
                Circle()
                    .trim(from: 0, to: CGFloat(progress))
                    .stroke(accentColor, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .frame(width: 66, height: 66)
                    .rotationEffect(.degrees(-90))
            } else {
                Circle()
                    .stroke(accentColor.opacity(0.65), lineWidth: 2)
                    .frame(width: 66, height: 66)
            }

            // Version text inside dial
            VStack(spacing: 1) {
                Text(version)
                    .font(.system(size: version.count > 5 ? 12.5 : 14.5, weight: .bold, design: .rounded))
                    .foregroundStyle(.primary)
                    .monospacedDigit()
                if isReady {
                    Image(systemName: "checkmark")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(accentColor)
                } else {
                    Text(isExtracting ? "verify" : "latest")
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(accentColor)
                }
            }
        }
    }

    /// Centered instrument for checking, up-to-date, and error states.
    private func singleCenterInstrument(cycle: Double) -> some View {
        let isChecking: Bool = {
            if case .checking = phase { return true }
            if case .idle = phase { return true }
            return false
        }()
        let isError: Bool = {
            if case .error = phase { return true }
            return false
        }()

        let pivot = CGPoint(x: Self.stageWidth * 0.42, y: Self.stageHeight * 0.72)

        return ZStack {
                Canvas { ctx, size in
                    let baseLen: CGFloat = 56
                    let lidLen: CGFloat = 52
                    let arcR: CGFloat = 44

                    func pt(_ deg: Double, _ r: CGFloat) -> CGPoint {
                        let rad = deg * .pi / 180
                        return CGPoint(
                            x: pivot.x + r * CGFloat(cos(rad)),
                            y: pivot.y - r * CGFloat(sin(rad))
                        )
                    }

                    // Concentric radar rings
                    for (idx, r) in [arcR, arcR + 18, arcR + 34].enumerated() {
                        var ring = Path()
                        ring.addArc(center: pivot, radius: r, startAngle: .degrees(0), endAngle: .degrees(-130), clockwise: true)
                        ctx.stroke(
                            ring,
                            with: .color(accentColor.opacity(idx == 0 ? 0.24 : 0.08)),
                            style: StrokeStyle(lineWidth: idx == 0 ? 1.4 : 1, dash: idx == 0 ? [] : [3, 5])
                        )
                    }

                    // Radar sweep beam when checking
                    if isChecking {
                        let sweepDeg = 15 + 95 * (0.5 - 0.5 * cos(cycle * .pi * 2))
                        var beam = Path()
                        beam.move(to: pivot)
                        beam.addArc(
                            center: pivot,
                            radius: arcR + 30,
                            startAngle: .degrees(-max(0, sweepDeg - 26)),
                            endAngle: .degrees(-sweepDeg),
                            clockwise: true
                        )
                        beam.closeSubpath()
                        ctx.fill(beam, with: .color(accentColor.opacity(0.18)))

                        var ray = Path()
                        ray.move(to: pivot)
                        ray.addLine(to: pt(sweepDeg, arcR + 30))
                        ctx.stroke(ray, with: .color(accentColor.opacity(0.75)), style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
                    } else {
                        var filled = Path()
                        filled.move(to: pivot)
                        filled.addArc(center: pivot, radius: arcR, startAngle: .degrees(0), endAngle: .degrees(-92), clockwise: true)
                        filled.closeSubpath()
                        ctx.fill(filled, with: .color(accentColor.opacity(0.12)))
                    }

                    // Laptop base & lid
                    let lidTip = pt(92, lidLen)
                    ctx.fill(
                        Path(ellipseIn: CGRect(x: pivot.x - 4, y: pivot.y + 3, width: baseLen + 8, height: 4.5)),
                        with: .color(.black.opacity(colorScheme == .dark ? 0.30 : 0.10))
                    )
                    var base = Path()
                    base.move(to: pivot)
                    base.addLine(to: CGPoint(x: pivot.x + baseLen, y: pivot.y))
                    ctx.stroke(base, with: .color(.primary.opacity(0.48)), style: StrokeStyle(lineWidth: 4.2, lineCap: .round))

                    var lid = Path()
                    lid.move(to: pivot)
                    lid.addLine(to: lidTip)
                    ctx.stroke(lid, with: .color(.primary.opacity(0.92)), style: StrokeStyle(lineWidth: 4.2, lineCap: .round))

                    ctx.fill(
                        Path(ellipseIn: CGRect(x: pivot.x - 3.2, y: pivot.y - 3.2, width: 6.4, height: 6.4)),
                        with: .color(accentColor)
                    )
                }

                if !isChecking {
                    ZStack {
                        Circle()
                            .fill(accentColor)
                            .frame(width: 24, height: 24)
                            .shadow(color: accentColor.opacity(0.4), radius: 6, y: 1)
                        Image(systemName: isError ? "exclamationmark" : "checkmark")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.white)
                    }
                    .position(x: pivot.x + 36, y: pivot.y - 34)
                }
        }
        .frame(width: Self.stageWidth, height: Self.stageHeight)
    }
}

// MARK: - Native Release Notes Card

private struct ReleaseNotesCard: View {
    let info: UpdateController.UpdateInfo
    var bulletTint: Color = .orange
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let blocks = ReleaseNotesParser.parse(html: info.releaseNotesHTML, plain: info.releaseNotesPlain)
        if !blocks.isEmpty {
            ScrollView {
                VStack(alignment: .leading, spacing: 7) {
                    ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                        switch block {
                        case .heading(let text):
                            Text(text)
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(.primary.opacity(0.9))
                                .padding(.top, 2)
                        case .bullet(let text):
                            HStack(alignment: .top, spacing: 7) {
                                Circle()
                                    .fill(bulletTint.opacity(0.85))
                                    .frame(width: 4.5, height: 4.5)
                                    .padding(.top, 5)
                                formattedInline(text)
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.primary.opacity(0.85))
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        case .paragraph(let text):
                            formattedInline(text)
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(11)
            }
            .frame(maxHeight: 152)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.primary.opacity(colorScheme == .dark ? 0.048 : 0.035))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(Color.primary.opacity(colorScheme == .dark ? 0.09 : 0.08), lineWidth: 0.5)
                    )
            )
        }
    }

    private func formattedInline(_ raw: String) -> Text {
        if let attr = try? AttributedString(markdown: raw, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)) {
            return Text(attr)
        }
        return Text(raw)
    }
}

private enum ReleaseNotesBlock: Equatable {
    case heading(String)
    case bullet(String)
    case paragraph(String)
}

private enum ReleaseNotesParser {
    static func parse(html: String?, plain: String?) -> [ReleaseNotesBlock] {
        if let html, !html.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return parseHTML(html)
        }
        if let plain, !plain.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return parsePlain(plain)
        }
        return []
    }

    private static func parseHTML(_ raw: String) -> [ReleaseNotesBlock] {
        // Normalize simple appcast HTML (<h2/h3>, <li>, <p>, <code>) into clean native blocks.
        var s = raw
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: #"<code[^>]*>(.*?)</code>"#, with: "`$1`", options: .regularExpression)
            .replacingOccurrences(of: #"<(?:strong|b)[^>]*>(.*?)</(?:strong|b)>"#, with: "**$1**", options: .regularExpression)
            .replacingOccurrences(of: #"<br\s*/?>"#, with: "\n", options: .regularExpression)

        // Tag structural boundaries with sentinel prefixes before stripping remaining HTML tags.
        s = s.replacingOccurrences(of: #"<h[1-6][^>]*>(.*?)</h[1-6]>"#, with: "\n@@H@@$1\n", options: [.regularExpression, .caseInsensitive])
        s = s.replacingOccurrences(of: #"<li[^>]*>(.*?)</li>"#, with: "\n@@B@@$1\n", options: [.regularExpression, .caseInsensitive])
        s = s.replacingOccurrences(of: #"<p[^>]*>(.*?)</p>"#, with: "\n@@P@@$1\n", options: [.regularExpression, .caseInsensitive])
        s = s.replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
        s = decodeEntities(s)

        var blocks: [ReleaseNotesBlock] = []
        for rawLine in s.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }
            if line.hasPrefix("@@H@@") {
                let text = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                if !text.isEmpty { blocks.append(.heading(text)) }
            } else if line.hasPrefix("@@B@@") {
                let text = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                if !text.isEmpty { blocks.append(.bullet(text)) }
            } else if line.hasPrefix("@@P@@") {
                let text = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                if !text.isEmpty { blocks.append(.paragraph(text)) }
            } else {
                blocks.append(.paragraph(line))
            }
        }
        return blocks
    }

    private static func parsePlain(_ raw: String) -> [ReleaseNotesBlock] {
        var blocks: [ReleaseNotesBlock] = []
        for rawLine in raw.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }
            if line.hasPrefix("#") {
                let text = line.drop(while: { $0 == "#" || $0 == " " })
                if !text.isEmpty { blocks.append(.heading(String(text))) }
            } else if line.hasPrefix("- ") || line.hasPrefix("* ") || line.hasPrefix("• ") {
                blocks.append(.bullet(String(line.dropFirst(2)).trimmingCharacters(in: .whitespaces)))
            } else {
                blocks.append(.paragraph(line))
            }
        }
        return blocks
    }

    private static func decodeEntities(_ s: String) -> String {
        s.replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&mdash;", with: "—")
            .replacingOccurrences(of: "&ndash;", with: "–")
    }
}

// MARK: - Updater Action Buttons

private struct PrimaryUpdaterButton: View {
    let title: String
    let systemImage: String
    let gradient: [Color]
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5.5) {
                Image(systemName: systemImage)
                    .font(.system(size: 11.5, weight: .semibold))
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 13)
            .padding(.vertical, 6.5)
            .background(
                Capsule().fill(
                    LinearGradient(colors: gradient, startPoint: .topLeading, endPoint: .bottomTrailing)
                )
            )
            .brightness(hovered ? 0.06 : 0)
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
    }
}

private struct SecondaryUpdaterButton: View {
    let title: String
    let action: () -> Void
    @Environment(\.colorScheme) private var colorScheme
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.primary.opacity(0.88))
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(
                    Capsule()
                        .fill(Color.primary.opacity(colorScheme == .dark ? (hovered ? 0.14 : 0.09) : (hovered ? 0.10 : 0.06)))
                )
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
    }
}

// MARK: - In-Popover Gentle Update Pill (for MenuView)

struct UpdateAvailableBanner: View {
    let info: UpdateController.UpdateInfo
    let onOpen: () -> Void
    @Environment(\.colorScheme) private var colorScheme
    @State private var hovered = false

    var body: some View {
        Button(action: onOpen) {
            HStack(spacing: 8) {
                ZStack {
                    Circle()
                        .fill(Color.orange.opacity(0.24))
                        .frame(width: 14, height: 14)
                    Circle()
                        .fill(Color.orange)
                        .frame(width: 6.5, height: 6.5)
                }

                Text("Unhinged \(info.version) available")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.primary)

                Spacer(minLength: 4)

                HStack(spacing: 3) {
                    Text("Update")
                        .font(.system(size: 11, weight: .semibold))
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .bold))
                }
                .foregroundStyle(.orange)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 7.5)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.orange.opacity(colorScheme == .dark ? (hovered ? 0.17 : 0.12) : (hovered ? 0.13 : 0.09)))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(Color.orange.opacity(0.32), lineWidth: 0.5)
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
    }
}
