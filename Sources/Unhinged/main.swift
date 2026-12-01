import AppKit
import SwiftUI

// `Unhinged` with no arguments runs the menu bar app. With a command it runs the same
// engine from the terminal, which is how the round trip is tested without a lid.
let arguments = Array(CommandLine.arguments.dropFirst())

if arguments.isEmpty {
    UnhingedApp.main()
} else {
    setvbuf(stdout, nil, _IOLBF, 0)
    Task {
        let code = await CLI.run(arguments)
        exit(code)
    }
    // Not dispatchMain(): that retires the main thread, and SwiftUI rendering needs it.
    RunLoop.main.run()
}

enum CLI {
    static func run(_ args: [String]) async -> Int32 {
        var config = Config.load()
        // A config written before `sprite login` has no org: take it from the sprite CLI.
        if config.org.isEmpty, let org = Config.defaultOrg(), !org.isEmpty {
            config.org = org
            config.save()
        }
        let engine = HandoverEngine(config: config)
        let value: @Sendable (String) -> String? = { flag in
            guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
            return args[i + 1]
        }

        switch args[0] {
        case "status":
            let provider = config.sandboxProvider
            let name = provider == .boat ? (BoatState.load()?.sandboxId ?? "not created") : config.spriteName
            print("provider: \(provider.name)")
            if provider == .sprites { print("org:      \(config.org)") }
            print("sandbox:  \(name) (\(await engine.remote.status().rawValue))")
            if let a = LidAngleSensor().angle() { print("lid:      \(Int(a))°") } else { print("lid:      no sensor") }
            print("sessions:")
            for s in ClaudeSessions.live() { print("  \(s.sessionId)  \(s.status.padding(toLength: 6, withPad: " ", startingAt: 0))  \(s.cwd)") }
            print("hand-overs:")
            for h in engine.handovers.suffix(10) { print("  \(h.id)  \(h.state.rawValue.padding(toLength: 9, withPad: " ", startingAt: 0))  \(h.title)  \(h.note ?? "")") }
            return 0

        case "setup":
            guard config.sandboxProvider == .boat || !config.org.isEmpty else {
                print("No Sprites org yet. Log in with the sprite CLI first (sprite login), then run setup again.")
                return 1
            }
            if config.sandboxProvider == .boat {
                // boat.dev: the API key does what approving the key does for Sprites.
                do {
                    guard await BoatKey.read() != nil else {
                        print("No boat.dev API key. Save one in the menu's setup, or set BOAT_API_KEY."); return 1
                    }
                    guard await BoatAPI.keyWorks() else { print("boat.dev didn't accept the API key."); return 1 }
                    print("boat.dev API key: accepted")
                    try await engine.remote.ensureExists()
                    print("Sandbox \(BoatState.load()?.sandboxId ?? "?"): \(await engine.remote.status().rawValue)")
                    let claude = await Credentials.readClaude() != nil
                    let gh = await Credentials.githubToken() != nil
                    print("Claude Code login on this Mac: \(claude ? "found" : "missing")")
                    print("GitHub token on this Mac:      \(gh ? "found" : "missing (git push from the sandbox will not work)")")
                    return claude ? 0 : 2
                } catch {
                    print("error: \(error.localizedDescription)")
                    return 1
                }
            }
            let sprites = SpriteRemote(config: config)
            do {
                try await SpriteRemote.ensureKey()
                if await sprites.keyAuthorized() {
                    print("Unhinged's SSH key: approved")
                } else {
                    print("Approving Unhinged's SSH key (\(Paths.sshKey).pub) for org \(config.org)…")
                    try await sprites.authorizeKey { url, code in
                        print("Open \(url) and enter code \(code). Waiting up to 2 minutes.")
                        Task { _ = await Shell.run("/usr/bin/open", [url]) }
                    }
                    print("Unhinged's SSH key: approved")
                }
                try await sprites.ensureExists()
                print("Sprite \(config.spriteName): \(await sprites.status().rawValue)")
                let claude = await Credentials.readClaude() != nil
                let gh = await Credentials.githubToken() != nil
                print("Claude Code login on this Mac: \(claude ? "found" : "missing")")
                print("GitHub token on this Mac:      \(gh ? "found" : "missing (git push from the sandbox will not work)")")
                return claude ? 0 : 2
            } catch {
                print("error: \(error.localizedDescription)")
                return 1
            }

        case "up":
            // Only the named session, or every busy one.
            let sid = value("--session")
            let targets = ClaudeSessions.live().filter { sid == nil ? $0.isBusy : $0.sessionId == sid }
            if targets.isEmpty { print("No matching Claude Code session is running."); return 1 }
            var code: Int32 = 0
            for s in targets {
                do {
                    let h = try await engine.sendAway(s)
                    print("\(h.id): \(s.title) is in the sandbox. \(h.note ?? "")")
                } catch {
                    print("error: \(error.localizedDescription)")
                    code = 1
                }
            }
            return code

        case "peek":
            for h in engine.active {
                let s = await engine.remoteState(h)
                print("\(h.id)  \(s?.state ?? "unreachable")  \(s?.summary.map { String($0.prefix(300)) } ?? "")")
            }
            return 0

        case "down":
            let id = value("--id")
            let targets = engine.active.filter { id == nil || $0.id == id }
            if targets.isEmpty { print("Nothing is in the sandbox."); return 0 }
            var code: Int32 = 0
            for h in targets {
                do {
                    let r = try await engine.bringBack(h)
                    print("\(h.id): \(r.message)")
                    if let s = r.summary { print("Claude's summary: \(s)") }
                    if args.contains("--resume") { engine.resumeLocally(h) }
                } catch {
                    print("error: \(error.localizedDescription)")
                    code = 1
                }
            }
            return code

        case "render-glyph":
            // Draws the menu bar mark in both states, enlarged, on a light and a dark bar.
            let out = args.count > 1 ? args[1] : "glyph.png"
            return await MainActor.run {
                let states: [MenuBarGlyph.State] = [.home, .away]
                let scale: CGFloat = 8, cell = NSSize(width: 18 * scale, height: 18 * scale), pad: CGFloat = 40
                let size = NSSize(width: pad + (cell.width + pad) * 2, height: (cell.height + pad * 2) * 2)
                let sheet = NSImage(size: size)
                sheet.lockFocus()
                for (row, dark) in [false, true].enumerated() {
                    let y = CGFloat(1 - row) * (cell.height + pad * 2)
                    (dark ? NSColor(white: 0.13, alpha: 1) : NSColor(white: 0.93, alpha: 1)).setFill()
                    NSRect(x: 0, y: y, width: size.width, height: cell.height + pad * 2).fill()
                    for (i, state) in states.enumerated() {
                        let rect = NSRect(x: pad + CGFloat(i) * (cell.width + pad), y: y + pad, width: cell.width, height: cell.height)
                        let tinted = NSImage(size: cell)
                        tinted.lockFocus()
                        MenuBarGlyph.image(state).draw(in: NSRect(origin: .zero, size: cell))
                        (dark ? NSColor.white : NSColor.black).set()
                        NSRect(origin: .zero, size: cell).fill(using: .sourceAtop)
                        tinted.unlockFocus()
                        tinted.draw(in: rect)
                        // True size, beside the enlargement.
                        let small = NSImage(size: NSSize(width: 18, height: 18))
                        small.lockFocus()
                        MenuBarGlyph.image(state).draw(in: NSRect(x: 0, y: 0, width: 18, height: 18))
                        (dark ? NSColor.white : NSColor.black).set()
                        NSRect(x: 0, y: 0, width: 18, height: 18).fill(using: .sourceAtop)
                        small.unlockFocus()
                        small.draw(in: NSRect(x: rect.maxX + 8, y: rect.minY, width: 18, height: 18))
                    }
                }
                sheet.unlockFocus()
                guard let tiff = sheet.tiffRepresentation,
                      let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { return 1 }
                FileManager.default.createFile(atPath: out, contents: png)
                print("wrote \(out)")
                return 0
            }

        case "render-menu":
            // Draws the menu to a PNG, for checking the layout without opening the menu bar.
            let out = args.count > 1 && !args[1].hasPrefix("--") ? args[1] : "menu.png"
            let demo = args.contains("--demo")
            let settings = args.contains("--settings")
            let details = args.contains("--details")
            let away = args.contains("--away")
            let idle = args.contains("--idle")
            let light = args.contains("--light")
            let customAngle = value("--angle").flatMap(Double.init)
            // For drawing a consistent story (the launch video): one session name throughout,
            // how long ago it was sent, and an in-progress message such as "Handing over to the sandbox…".
            let title = value("--title")
            let sentAgo = value("--sent").flatMap(Double.init) ?? 240
            let activity = value("--activity")
            let provider = value("--provider")
            return await MainActor.run {
                let app = AppState(startMonitoring: !demo)
                // The menu itself, not the first-run setup pane (in memory only).
                app.config.onboarded = true
                if let p = provider { app.config.provider = p }
                if demo {
                    app.config.spriteName = "unhinged-fly-m2"
                    app.config.org = "personal"
                    app.angle = customAngle ?? 87
                    app.spriteStatus = away ? .running : .warm
                    app.hasClaudeLogin = true
                    app.hasBoatKey = true
                    app.keyApproved = true
                    app.sessions = [
                        LocalSession(pid: 101, sessionId: "s1", cwd: "\(Paths.home)/Dev/tty7", status: idle ? "idle" : "busy", name: title ?? "tty7-81"),
                        LocalSession(pid: 102, sessionId: "s2", cwd: "\(Paths.home)/Dev/reel-landing", status: "idle", name: "reel-landing-62"),
                        LocalSession(pid: 103, sessionId: "s3", cwd: "\(Paths.home)/Dev", status: "idle", name: "dev-c6"),
                    ]
                    app.gitRepos = [
                        "\(Paths.home)/Dev/tty7": true,
                        "\(Paths.home)/Dev/reel-landing": true,
                        "\(Paths.home)/Dev": false,
                    ]
                    app.lastPresync = ["\(Paths.home)/Dev/tty7": Date().addingTimeInterval(-140)]
                    var hList = [
                        Handover(
                            id: "20261129-222549-48c3", sessionId: "h1", title: "unhinged-testbed-d4",
                            cwd: "\(Paths.home)/Dev/unhinged-testbed", repoRoot: "\(Paths.home)/Dev/unhinged-testbed",
                            transcriptDir: "d", treeAtSend: "t", sentAt: Date().addingTimeInterval(-720),
                            state: .back, note: "3 files updated. Also kept on branch unhinged/20261129-222549-48c3."
                        ),
                        Handover(
                            id: "20261129-221011-9a12", sessionId: "h2", title: "tty7-7a",
                            cwd: "\(Paths.home)/Dev/tty7", repoRoot: "\(Paths.home)/Dev/tty7",
                            transcriptDir: "d", treeAtSend: "t", sentAt: Date().addingTimeInterval(-1800),
                            state: .back, note: "Claude made no file changes."
                        ),
                    ]
                    if away {
                        hList.append(
                            Handover(
                                id: "20261130-003000-7f01", sessionId: "h4", title: title ?? "api-refactor",
                                cwd: "\(Paths.home)/Dev/api-server", repoRoot: "\(Paths.home)/Dev/api-server",
                                transcriptDir: "d", treeAtSend: "t",
                                provider: app.config.sandboxProvider.rawValue,
                                sentAt: Date().addingTimeInterval(-sentAgo),
                                state: .away, note: "Handed over in 4.2 s"
                            )
                        )
                    }
                    app.handovers = hList
                    app.activity = activity
                    if CommandLine.arguments.contains("--update") {
                        app.updater.availableBadge = UpdateController.UpdateInfo(
                            version: "0.2.0",
                            build: "18",
                            currentVersion: app.updater.currentVersion,
                            releaseDate: Date(),
                            releaseNotesHTML: nil,
                            releaseNotesPlain: nil,
                            contentLength: 11_800_000,
                            infoURL: nil,
                            isInformationOnly: false,
                            isCritical: false
                        )
                    }
                } else {
                    app.angle = customAngle ?? LidAngleSensor().angle()
                    app.spriteStatus = .running
                    app.hasClaudeLogin = true
                    app.hasBoatKey = true
                    app.keyApproved = true
                }
                let bg = light ? Color(white: 0.96) : Color(red: 0.13, green: 0.135, blue: 0.145)
                let view = MenuView(app: app, showingSettings: settings, showingDetails: details, animateStage: false)
                    .background(bg)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .environment(\.colorScheme, light ? .light : .dark)
                _ = NSApplication.shared
                let hosting = NSHostingView(rootView: view)
                hosting.appearance = NSAppearance(named: light ? .aqua : .darkAqua)
                let size = hosting.fittingSize
                hosting.frame = NSRect(origin: .zero, size: size)
                let win = NSWindow(
                    contentRect: NSRect(origin: .zero, size: size),
                    styleMask: [.borderless],
                    backing: .buffered,
                    defer: false
                )
                win.appearance = hosting.appearance
                win.isOpaque = false
                win.backgroundColor = .clear
                win.contentView = hosting
                hosting.layoutSubtreeIfNeeded()
                let scale = Int(value("--scale") ?? "") ?? 2
                let w = Int(ceil(size.width)), h = Int(ceil(size.height))
                guard let rep = NSBitmapImageRep(
                    bitmapDataPlanes: nil, pixelsWide: w * scale, pixelsHigh: h * scale,
                    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
                ) else { return 1 }
                rep.size = size
                hosting.cacheDisplay(in: hosting.bounds, to: rep)
                guard let png = rep.representation(using: .png, properties: [:]) else { return 1 }
                FileManager.default.createFile(atPath: out, contents: png)
                print("wrote \(out)")
                return 0
            }

        case "render-setup":
            // The setup window, drawn offscreen to a PNG, for docs and checks:
            //   Unhinged render-setup OUT.png [--state fresh|connecting|ready] [--by-hand] [--light]
            guard let out = CommandLine.arguments.dropFirst(2).first(where: { !$0.hasPrefix("--") }) else {
                print("usage: Unhinged render-setup OUT.png [--state fresh|connecting|ready] [--by-hand] [--light]"); return 64
            }
            let light = CommandLine.arguments.contains("--light")
            let byHand = CommandLine.arguments.contains("--by-hand")
            let state = value("--state") ?? "connecting"
            let boat = value("--provider") == "boat"
            // In memory only: nothing here may save over the real config.
            return await MainActor.run {
                let app = AppState(startMonitoring: false)
                app.claudeInstalled = true
                switch state {
                case "fresh":
                    app.hasClaudeLogin = false; app.config.org = ""; app.keyApproved = nil
                    app.hasGitHubToken = false; app.notificationsAllowed = false
                case "ready":
                    app.hasClaudeLogin = true; app.keyApproved = true; app.spriteStatus = .warm
                    app.hasGitHubToken = true; app.notificationsAllowed = true; app.openAtLogin = true
                    if app.config.org.isEmpty { app.config.org = "your-org" }
                default:
                    app.hasClaudeLogin = true; app.keyApproved = false; app.deviceCode = "KQ7F-2LMX"
                    app.hasGitHubToken = false; app.notificationsAllowed = false; app.openAtLogin = true
                    if app.config.org.isEmpty { app.config.org = "your-org" }
                }
                app.angle = 112
                if boat {
                    app.config.provider = "boat"
                    app.hasBoatKey = state != "fresh" && state != "connecting"
                    app.deviceCode = nil
                    if state == "connecting" { app.keyApproved = nil }
                }
                app.config.onboarded = false
                let view = SetupPane(app: app, byHand: byHand, live: false)
                    .padding(14)
                    .frame(width: 332)
                    .background(light ? Color(white: 0.97) : Color(red: 0.16, green: 0.16, blue: 0.17))
                    .environment(\.colorScheme, light ? .light : .dark)
                _ = NSApplication.shared
                let hosting = NSHostingView(rootView: view)
                hosting.appearance = NSAppearance(named: light ? .aqua : .darkAqua)
                let size = hosting.fittingSize
                hosting.frame = NSRect(origin: .zero, size: size)
                let win = NSWindow(contentRect: hosting.frame, styleMask: [.borderless], backing: .buffered, defer: false)
                win.appearance = hosting.appearance
                win.contentView = hosting
                hosting.layoutSubtreeIfNeeded()
                let w = Int(ceil(size.width)), h = Int(ceil(size.height))
                guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w * 2, pixelsHigh: h * 2,
                                                 bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                                 colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return 1 }
                rep.size = size
                hosting.cacheDisplay(in: hosting.bounds, to: rep)
                guard let png = rep.representation(using: .png, properties: [:]) else { return 1 }
                FileManager.default.createFile(atPath: out, contents: png)
                print("wrote \(out)")
                return 0
            }

        case "render-update":
            // Custom Sparkle updater window, drawn offscreen to a PNG:
            //   Unhinged render-update OUT.png [--state checking|available|downloading|extracting|ready|waiting|upToDate|error] [--light]
            guard let out = CommandLine.arguments.dropFirst(2).first(where: { !$0.hasPrefix("--") }) else {
                print("usage: Unhinged render-update OUT.png [--state checking|available|downloading|extracting|ready|waiting|upToDate|error] [--light]"); return 64
            }
            let light = CommandLine.arguments.contains("--light")
            let state = value("--state") ?? "available"
            return await MainActor.run {
                let controller = UpdateController(startUpdater: false)
                let sample = UpdateController.UpdateInfo(
                    version: "0.2.0",
                    build: "18",
                    currentVersion: "0.1.1",
                    releaseDate: Date(),
                    releaseNotesHTML: """
                    <h3>What's new</h3>
                    <ul>
                      <li><strong>Sparkle auto-updates</strong> with EdDSA signature verification and a quiet menu bar update pill.</li>
                      <li><strong>Hand-over safe relaunch</strong> — defers restarts automatically while a session transfer is in flight.</li>
                      <li>First-class <code>boat.dev</code> away-window and sandbox-size controls in Settings.</li>
                    </ul>
                    """,
                    releaseNotesPlain: nil,
                    contentLength: 11_840_000,
                    infoURL: URL(string: "https://github.com/kylemclaren/unhinged/releases/tag/v0.2.0"),
                    isInformationOnly: false,
                    isCritical: false
                )
                switch state {
                case "checking":
                    controller.phase = .checking
                case "downloading":
                    controller.phase = .downloading(sample, received: 6_867_200, expected: 11_840_000)
                case "extracting":
                    controller.phase = .extracting(sample, progress: 0.72)
                case "ready":
                    controller.phase = .readyToInstall(sample)
                case "waiting":
                    controller.phase = .installing(sample, waitingForHandover: true)
                case "upToDate":
                    controller.phase = .upToDate(checkedAt: Date())
                case "error":
                    controller.phase = .error(
                        title: "Couldn't reach the update feed",
                        detail: "The server at github.com did not respond. Check your network connection and try again."
                    )
                default:
                    controller.phase = .available(sample, stage: .notDownloaded)
                }

                let view = UpdateWindowView(updater: controller, animate: false)
                    .environment(\.colorScheme, light ? .light : .dark)
                _ = NSApplication.shared
                let probe = NSHostingView(rootView: view)
                probe.appearance = NSAppearance(named: light ? .aqua : .darkAqua)
                let size = NSSize(width: 392, height: max(220, ceil(probe.fittingSize.height)))

                let hosting = NSHostingView(rootView: view)
                hosting.appearance = probe.appearance
                hosting.sizingOptions = []
                hosting.safeAreaRegions = []
                hosting.translatesAutoresizingMaskIntoConstraints = true
                hosting.autoresizingMask = [.width, .height]
                hosting.frame = NSRect(origin: .zero, size: size)

                let win = NSWindow(
                    contentRect: NSRect(origin: .zero, size: size),
                    styleMask: [.titled, .closable, .fullSizeContentView],
                    backing: .buffered,
                    defer: false
                )
                win.appearance = hosting.appearance
                win.titlebarAppearsTransparent = true
                win.titleVisibility = .hidden
                win.standardWindowButton(.miniaturizeButton)?.isHidden = true
                win.standardWindowButton(.zoomButton)?.isHidden = true
                win.contentView = hosting
                win.layoutIfNeeded()
                hosting.layoutSubtreeIfNeeded()

                let targetView = win.contentView?.superview ?? hosting
                let bounds = targetView.bounds
                let w = Int(ceil(bounds.width)), h = Int(ceil(bounds.height))
                guard let rep = NSBitmapImageRep(
                    bitmapDataPlanes: nil, pixelsWide: w * 2, pixelsHigh: h * 2,
                    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
                ) else { return 1 }
                rep.size = bounds.size
                targetView.cacheDisplay(in: bounds, to: rep)
                guard let png = rep.representation(using: .png, properties: [:]) else { return 1 }
                FileManager.default.createFile(atPath: out, contents: png)
                print("wrote \(out)")
                return 0
            }

        case "warm":
            // Refresh the Sprite's copy of one project, as the app does while Claude is busy.
            guard let cwd = value("--cwd") else { print("usage: Unhinged warm --cwd DIR"); return 64 }
            let s = LocalSession(pid: 0, sessionId: "", cwd: cwd, status: "busy", name: nil)
            let t = Date()
            do {
                try await engine.presync(s)
                print(String(format: "warm copy of %@ refreshed in %.1f s", cwd, Date().timeIntervalSince(t)))
                return 0
            } catch {
                print("error: \(error.localizedDescription)")
                return 1
            }

        case "check-github":
            // Ships the logins the way a hand-over does, reaches a GitHub repo over HTTPS and
            // over an SSH-style URL (rewritten to HTTPS), then takes the logins off again.
            guard let repo = value("--repo") else { print("usage: Unhinged check-github --repo OWNER/NAME"); return 64 }
            do {
                let creds = try await Credentials.gather()
                guard creds.githubToken != nil else { print("No GitHub token on this Mac."); return 1 }
                try await engine.remote.installCredentials(creds, handoverID: "check")
                let d = "~/.unhinged/h/check"
                let r = await engine.remote.run("""
                GH_TOKEN="$(cat \(d)/secrets)"; rm -f \(d)/secrets; export GH_TOKEN
                git ls-remote https://github.com/\(repo).git HEAD >/dev/null 2>&1 && echo "https: ok" || echo "https: FAILED"
                git ls-remote git@github.com:\(repo).git HEAD >/dev/null 2>&1 && echo "ssh-style URL: ok" || echo "ssh-style URL: FAILED"
                echo "git identity: $(git config --global user.name) <$(git config --global user.email | sed 's/@.*/@…/')>"
                """)
                print(r.trimmed)
                _ = await engine.remote.collectCredentials(handoverID: "check")
                print("logins removed from the sandbox")
                return r.stdout.contains("FAILED") ? 1 : 0
            } catch {
                _ = await engine.remote.collectCredentials(handoverID: "check")
                print("error: \(error.localizedDescription)")
                return 1
            }

        case "lid":
            let sensor = LidAngleSensor()
            guard sensor.isAvailable else { print("No lid angle sensor on this Mac."); return 1 }
            for _ in 0..<20 {
                print("\(Int(sensor.angle() ?? -1))°  clamshell closed: \(clamshellClosed())")
                try? await Task.sleep(nanoseconds: 250_000_000)
            }
            return 0

        default:
            print("""
            usage: Unhinged                      run the menu bar app
                   Unhinged status               show the Sprite, sessions and hand-overs
                   Unhinged setup                create the Sprite, check the logins to send
                   Unhinged up [--session ID]    hand over busy sessions (or one)
                   Unhinged peek                 what Claude is doing on the Sprite
                   Unhinged down [--id ID] [--resume]
                                                  bring the work back
                   Unhinged lid                  print the lid angle for 5 seconds
            """)
            return 64
        }
    }
}
