import AppKit
import Foundation

/// One conversation that went to the Sprite.
struct Handover: Codable, Identifiable, Equatable {
    enum State: String, Codable {
        case sending       // copying to the Sprite
        case away          // Claude is working on the Sprite
        case returning     // copying back
        case back          // done
        case failed
    }

    var id: String
    var sessionId: String
    var title: String
    var cwd: String
    var repoRoot: String
    var transcriptDir: String
    /// Hash of the working folder when it left, to tell whether you edited it meanwhile.
    var treeAtSend: String
    /// Hash of the Claude login that went up, to tell whether the Sprite refreshed it.
    var claudeLoginHash: String?
    /// Which sandbox provider ("sprites" or "boat") this hand-over went to.
    var provider: String?
    /// Set when the session came from the Claude desktop app: the app's id for it, to
    /// reopen it there when the work is back.
    var hostSessionId: String?
    var sentAt: Date
    var state: State
    var note: String?
    var branch: String { "unhinged/\(id)" }
    var isActive: Bool { state == .sending || state == .away || state == .returning }
}

/// Saved in ~/.unhinged/handovers.json so a restart (or a sleeping Mac) loses nothing.
enum HandoverStore {
    static func load() -> [Handover] {
        guard let data = FileManager.default.contents(atPath: Paths.handovers) else { return [] }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return (try? dec.decode([Handover].self, from: data)) ?? []
    }

    static func save(_ list: [Handover]) {
        Paths.ensure()
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? enc.encode(list) {
            FileManager.default.createFile(atPath: Paths.handovers, contents: data)
        }
    }
}

enum Log {
    static func write(_ line: String) {
        Paths.ensure()
        let stamp = ISO8601DateFormatter().string(from: Date())
        let text = "\(stamp) \(line)\n"
        if let h = FileHandle(forWritingAtPath: Paths.log) {
            h.seekToEndOfFile()
            h.write(Data(text.utf8))
            try? h.close()
        } else {
            FileManager.default.createFile(atPath: Paths.log, contents: Data(text.utf8))
        }
        FileHandle.standardError.write(Data(text.utf8))
    }
}

struct Unreachable: LocalizedError {
    var errorDescription: String? { "Could not reach the sandbox yet." }
}

/// What came back from the Sprite.
struct ReturnReport {
    var applied: Bool
    var changedFiles: Int
    var summary: String?
    var message: String
}

/// Moves a Claude Code conversation and its project to the Sprite, and back.
final class HandoverEngine: @unchecked Sendable {
    let config: Config
    let remote: any SandboxRemote
    var onChange: (@Sendable ([Handover]) -> Void)?
    private let lock = NSLock()
    private var list: [Handover]

    init(config: Config) {
        self.config = config
        self.remote = config.makeRemote()
        self.list = HandoverStore.load()
    }

    var handovers: [Handover] { lock.withLock { list } }
    var active: [Handover] { handovers.filter { $0.isActive } }

    /// The remote a specific hand-over was sent to, even if the user later switched providers.
    func remote(for h: Handover) -> any SandboxRemote {
        config.remote(for: h.provider)
    }

    private func update(_ h: Handover) {
        let snapshot: [Handover] = lock.withLock {
            if let i = list.firstIndex(where: { $0.id == h.id }) { list[i] = h } else { list.append(h) }
            list = Array(list.suffix(50))
            return list
        }
        HandoverStore.save(snapshot)
        onChange?(snapshot)
    }

    func remove(id: String) {
        let snapshot: [Handover] = lock.withLock {
            list.removeAll { $0.id == id }
            return list
        }
        HandoverStore.save(snapshot)
        onChange?(snapshot)
    }

    func clearInactive() {
        let snapshot: [Handover] = lock.withLock {
            list.removeAll { !$0.isActive }
            return list
        }
        HandoverStore.save(snapshot)
        onChange?(snapshot)
    }

    private static func newID() -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyyMMdd-HHmmss"
        f.timeZone = TimeZone(identifier: "UTC")
        return f.string(from: Date()) + "-" + String(UUID().uuidString.prefix(4)).lowercased()
    }

    // MARK: - Up: Mac to Sprite

    func sendAway(_ s: LocalSession) async throws -> Handover {
        let t0 = Date()
        func step(_ what: String) { Log.write(String(format: "[%@] %5.2fs %@", s.title, Date().timeIntervalSince(t0), what)) }

        guard let root = await Git.toplevel(s.cwd) else {
            throw LidError("\(s.title) is not in a git repository, so it can't come back on a branch.")
        }
        guard let tdir = ClaudeSessions.transcriptDir(sessionId: s.sessionId) else {
            throw LidError("Could not find the conversation file for \(s.title).")
        }

        // Your logins go with the work. Read them first: if they are missing, nothing has been stopped.
        let creds = try await Credentials.gather()
        if creds.githubToken == nil { step("no GitHub token found; git push from the sandbox will not work") }

        // Warm up the SSH connection while Claude stops.
        async let warm = remote.run("true")

        // One writer at a time: stop Claude here before copying its conversation.
        _ = await ClaudeSessions.stop(pid: s.pid)
        step("stopped local Claude")

        guard let tree = await Git.workingTree(root), let files = await Git.filesToSend(root) else {
            throw LidError("git could not read \(root).")
        }
        var h = Handover(id: Self.newID(), sessionId: s.sessionId, title: s.title, cwd: s.cwd,
                         repoRoot: root, transcriptDir: tdir, treeAtSend: tree,
                         claudeLoginHash: creds.claudeHash, provider: config.provider,
                         hostSessionId: s.hostSessionId, sentAt: Date(), state: .sending)
        update(h)

        do {
            let w = await warm
            guard w.ok else { throw LidError("Could not reach the sandbox: \(w.errorLine)") }
            step("connected")
            try await remote.prepare(repoRoot: root, transcriptDir: tdir)
            step("prepared")

            // The project and the conversation (plus its side folder of subagents and large
            // tool results) travel at the same time over the shared connection.
            var sources = ["\(Paths.claudeProjects)/\(tdir)/\(s.sessionId).jsonl"]
            if FileManager.default.fileExists(atPath: "\(Paths.claudeProjects)/\(tdir)/\(s.sessionId)") {
                sources.append("\(Paths.claudeProjects)/\(tdir)/\(s.sessionId)")
            }
            // Each rsync or SSH command costs a couple of seconds of round trips, whatever it
            // carries, so the logins, .git, the files and the conversation all go at once.
            let conversationArgs = sources + ["\(remote.guest):.claude/projects/\(tdir)/"]
            let handoverID = h.id
            async let logins: Void = remote.installCredentials(creds, handoverID: handoverID)
            async let conversation = remote.rsync(conversationArgs)
            async let project: Void = copyProject(root: root, files: files)
            try await logins
            try await project
            var r = await conversation
            guard r.ok else { throw LidError("Copying the conversation failed: \(r.errorLine)") }
            step("copied \(files.count) files, the conversation and your logins")

            // Remove files deleted on the Mac since an earlier visit (ignored files such as
            // node_modules installed on the Sprite stay), then start Claude, detached.
            let list = Data(files.joined(separator: "\n").appending("\n").utf8)
            let start = """
            cd \(Shell.q(root)) && git ls-files -co --exclude-standard | sort > /tmp/lid-have.$$ && \
            head -c \(list.count) | sort > /tmp/lid-want.$$ && comm -23 /tmp/lid-have.$$ /tmp/lid-want.$$ | while IFS= read -r f; do rm -f -- "$f"; done; \
            rm -f /tmp/lid-have.$$ /tmp/lid-want.$$; \
            mkdir -p ~/.unhinged/h/\(h.id) && \
            ( setsid nohup ~/.unhinged/runner.sh \(h.id) \(Shell.q(root)) \(Shell.q(s.cwd)) \(s.sessionId) \(Shell.q(config.permissionMode)) \(s.isDesktop ? "desktop" : "cli") \
              > ~/.unhinged/h/\(h.id)/runner.log 2>&1 < /dev/null & ) && echo started
            """
            // The runner goes into a subshell that exits at once, so nothing here keeps this
            // SSH session's output open. Standard OpenSSH (boat.dev) waits for every holder to
            // let go before the command returns; Sprites didn't, which hid the problem.
            r = await remote.run(start, stdin: list)
            guard r.ok, r.trimmed.hasSuffix("started") else { throw LidError("Could not start Claude in the sandbox: \(r.errorLine)") }
            step("Claude started in the sandbox")

            h.state = .away
            h.note = String(format: "Handed over in %.1f s", Date().timeIntervalSince(t0))
            update(h)
            await remote.leaving()
            return h
        } catch {
            // Do not leave logins behind for a hand-over that never started.
            _ = await remote.collectCredentials(handoverID: h.id)
            h.state = .failed
            h.note = error.localizedDescription
            update(h)
            throw error
        }
    }

    /// rsync of `.git` (mirrored exactly) and then the working files. Only what changed moves.
    private func copyProject(root: String, files: [String]) async throws {
        let listPath = NSTemporaryDirectory() + "unhinged-files-\(UUID().uuidString)"
        try files.joined(separator: "\n").appending("\n").write(toFile: listPath, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(atPath: listPath) }
        // .git (mirrored exactly) and the working files touch different paths, so they run together.
        async let git = remote.rsync(["--delete", root + "/.git/", "\(remote.guest):\(root)/.git/"])
        async let work = remote.rsync(["--files-from=\(listPath)", root + "/", "\(remote.guest):\(root)/"])
        let (g, w) = await (git, work)
        guard g.ok else { throw LidError("Copying .git failed: \(g.errorLine)") }
        guard w.ok else { throw LidError("Copying files failed: \(w.errorLine)") }
    }

    /// Keeps the Sprite's copy of a project close to the Mac's while Claude works here, so a
    /// hand-over at lid-close only sends the last changes. macOS gives an app about 25 s
    /// before sleep; a first copy of a real repository takes longer than that.
    /// Sends no logins and stops nothing.
    func presync(_ s: LocalSession) async throws {
        guard let root = await Git.toplevel(s.cwd),
              !active.contains(where: { $0.repoRoot == root }),
              let files = await Git.filesToSend(root) else { return }
        let t0 = Date()
        try await remote.prepare(repoRoot: root, transcriptDir: ClaudeSessions.transcriptDir(sessionId: s.sessionId) ?? "_")
        try await copyProject(root: root, files: files)
        Log.write(String(format: "[%@] warm copy refreshed in %.1f s", s.title, Date().timeIntervalSince(t0)))
    }

    /// Takes the logins off the sandbox. If Claude refreshed its login there, and the Mac still
    /// holds the one that went up, the refreshed one replaces it in the Keychain.
    private func reclaimCredentials(_ h: Handover, step: (String) -> Void) async {
        guard let back = await remote(for: h).collectCredentials(handoverID: h.id) else {
            step("logins removed from the sandbox")
            return
        }
        let backHash = Credentials.hash(back)
        guard backHash != h.claudeLoginHash else {
            step("logins removed from the sandbox (Claude's was unchanged)")
            return
        }
        let macHash = await Credentials.readClaude().map(Credentials.hash)
        if macHash == h.claudeLoginHash {
            step(Credentials.writeClaude(back)
                 ? "Claude refreshed its login in the sandbox; saved it to the Keychain"
                 : "Claude refreshed its login in the sandbox, but the Keychain refused the update")
        } else {
            step("logins removed from the sandbox (the Mac's own login is newer, kept it)")
        }
    }

    // MARK: - Status in the sandbox

    struct RemoteState {
        var state: String
        var summary: String?
        var error: String?
    }

    func remoteState(_ h: Handover) async -> RemoteState? {
        let d = "~/.unhinged/h/\(h.id)"
        let r = await remote(for: h).run("cat \(d)/state 2>/dev/null || echo missing; echo ---; cat \(d)/error 2>/dev/null; echo ---; grep '\"type\":\"result\"' \(d)/claude.jsonl 2>/dev/null | tail -1")
        guard r.ok else { return nil }
        let parts = r.stdout.components(separatedBy: "---\n")
        var s = RemoteState(state: parts.first?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "missing")
        if parts.count > 1 { s.error = parts[1].trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty }
        if parts.count > 2, let data = parts[2].data(using: .utf8),
           let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            s.summary = o["result"] as? String
        }
        return s
    }

    // MARK: - Down: Sandbox to Mac

    func bringBack(_ h0: Handover) async throws -> ReturnReport {
        var h = h0
        let sandbox = remote(for: h)
        let t0 = Date()
        func step(_ what: String) { Log.write(String(format: "[%@] %5.2fs %@", h.title, Date().timeIntervalSince(t0), what)) }
        h.state = .returning
        update(h)

        // Straight after wake the network may not be up yet. That is not a failure: stay away and retry.
        guard var rs = await remoteState(h) else {
            h.state = .away
            update(h)
            throw Unreachable()
        }

        do {
            // 1. Stop Claude in the sandbox if it is still working, and let the runner commit.
            step("Sandbox says \(rs.state)")
            if rs.state == "running" || rs.state == "starting" {
                _ = await sandbox.run("kill -TERM $(cat ~/.unhinged/h/\(h.id)/pid) 2>/dev/null; true")
                let deadline = Date().addingTimeInterval(45)
                while Date() < deadline {
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                    if let s = await remoteState(h) { rs = s }
                    if rs.state == "done" || rs.state == "failed" { break }
                }
                step("Claude stopped in the sandbox (\(rs.state))")
            }
            // Once Claude has stopped there, its logins come off the sandbox, whatever happens next.
            if rs.state == "done" || rs.state == "failed" || rs.state == "missing" {
                await reclaimCredentials(h, step: step)
            }
            if rs.state == "failed" || rs.state == "missing" {
                throw LidError(rs.error ?? "The sandbox has no record of this hand-over.")
            }
            guard rs.state == "done" else { throw LidError("Claude in the sandbox did not stop in time.") }

            // 2. Claude's work comes back on its own branch. Your branches are not touched.
            try await sandbox.prepareConnection()
            let fetch = await Git.run(["fetch", "-q", "--no-tags", sandbox.gitURL(repoRoot: h.repoRoot),
                                       "+\(h.branch):refs/heads/\(h.branch)"],
                                      in: h.repoRoot, env: ["GIT_SSH_COMMAND": sandbox.sshCommandLine])
            guard fetch.ok else { throw LidError("Fetching Claude's branch failed: \(fetch.errorLine)") }
            step("fetched \(h.branch)")

            // 3. The conversation, with everything Claude said while you were away.
            let local = "\(Paths.claudeProjects)/\(h.transcriptDir)/\(h.sessionId).jsonl"
            let backup = "\(Paths.backups)/\(h.sessionId)-\(h.id).jsonl"
            try? FileManager.default.copyItem(atPath: local, toPath: backup)
            let rt = await sandbox.rsync(["\(sandbox.guest):.claude/projects/\(h.transcriptDir)/\(h.sessionId).jsonl", local])
            guard rt.ok else { throw LidError("Copying the conversation back failed: \(rt.errorLine)") }
            _ = await sandbox.rsync(["\(sandbox.guest):.claude/projects/\(h.transcriptDir)/\(h.sessionId)/",
                                     "\(Paths.claudeProjects)/\(h.transcriptDir)/\(h.sessionId)/"])
            step("copied conversation back")

            // 4. If you did not touch the folder meanwhile, put Claude's changes in it, uncommitted,
            //    as if Claude had done them here. If you did, your edits win and the work waits on the branch.
            let base = h.branch + "~1"
            let names = await Git.run(["diff", "--name-only", base, h.branch], in: h.repoRoot)
            let changed = names.trimmed.isEmpty ? 0 : names.trimmed.split(separator: "\n").count
            let nowTree = await Git.workingTree(h.repoRoot)
            var report = ReturnReport(applied: false, changedFiles: changed, summary: rs.summary, message: "")

            if changed == 0 {
                report.applied = true
                report.message = "Claude made no file changes."
            } else if nowTree == h.treeAtSend {
                let diff = await Git.run(["diff", "--binary", base, h.branch], in: h.repoRoot)
                let apply = await Git.run(["apply", "--whitespace=nowarn", "-"], in: h.repoRoot, stdin: Data(diff.stdout.utf8))
                if apply.ok {
                    report.applied = true
                    report.message = "\(changed) file\(changed == 1 ? "" : "s") updated. Also kept on branch \(h.branch)."
                } else {
                    report.message = "Claude's changes are on branch \(h.branch) (they did not apply cleanly: \(apply.errorLine))."
                }
            } else {
                report.message = "You edited the project meanwhile, so your edits were kept. Claude's \(changed) changed file\(changed == 1 ? " is" : "s are") on branch \(h.branch)."
            }
            step(report.message)

            h.state = .back
            h.note = report.message
            update(h)
            // Only let the sandbox wind down once nothing else is still running on it.
            let provider = h.provider ?? config.provider
            if !active.contains(where: { ($0.provider ?? config.provider) == provider }) {
                await sandbox.returned()
            }
            return report
        } catch {
            h.state = .failed
            h.note = error.localizedDescription
            update(h)
            throw error
        }
    }

    // MARK: - Resume on the Mac

    /// Opens the conversation again where it came from, a terminal or the Claude desktop app,
    /// with everything Claude did in the sandbox.
    func resumeLocally(_ h: Handover) {
        // A desktop session reopens in the Claude app, which resumes it from the transcript.
        if let host = h.hostSessionId, let url = URL(string: "claude://claude.ai/epitaxy/\(host)") {
            NSWorkspace.shared.open(url)
            return
        }
        let path = "\(Paths.root)/resume-\(h.id).command"
        let script = """
        #!/bin/zsh -l
        # A terminal started from inside a Claude Code session carries its markers, which
        # would make this claude a child session and turn off transcript saving.
        for v in $(env | sed -n 's/^\\(CLAUDE[A-Za-z0-9_]*\\)=.*/\\1/p'); do
          [ "$v" = CLAUDE_CONFIG_DIR ] || unset "$v"
        done
        cd \(Shell.q(h.cwd)) || exit 1
        rm -f \(Shell.q(path))
        exec claude --resume \(h.sessionId)
        """
        FileManager.default.createFile(atPath: path, contents: Data(script.utf8),
                                       attributes: [.posixPermissions: 0o755])
        let app = config.terminalApp == "iTerm" ? "iTerm" : "Terminal"
        Task { _ = await Shell.run("/usr/bin/open", ["-a", app, path]) }
    }
}
