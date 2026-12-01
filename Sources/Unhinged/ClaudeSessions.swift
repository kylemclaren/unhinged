import Foundation

/// A Claude Code session running on this Mac, from ~/.claude/sessions/<pid>.json: one in a
/// terminal, or one in the Claude desktop app (the same claude underneath, run by the app).
struct LocalSession: Identifiable, Equatable {
    let pid: Int32
    let sessionId: String
    let cwd: String
    let status: String
    let name: String?
    /// The Claude desktop app's own id for the session (local_…), when it runs there.
    var hostSessionId: String? = nil
    var id: String { sessionId }
    var isDesktop: Bool { hostSessionId != nil }

    /// Mid-task. "idle" means Claude is waiting for you, so there is nothing to carry on with.
    var isBusy: Bool { status != "idle" }
    var title: String { name ?? (cwd as NSString).lastPathComponent }
}

enum ClaudeSessions {
    /// Live sessions in a terminal or in the Claude desktop app. IDE sessions are left alone.
    ///
    /// A desktop session is the same claude, run by the app over stdin and stdout. Stopping
    /// it is safe: the app doesn't restart it by itself, and when you next use the session
    /// it resumes from the transcript on disk, so it sees what the sandbox added.
    static func live() -> [LocalSession] {
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: Paths.claudeSessions) else { return [] }
        var out: [LocalSession] = []
        for n in names where n.hasSuffix(".json") {
            let path = Paths.claudeSessions + "/" + n
            guard let data = fm.contents(atPath: path),
                  let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let pid = (o["pid"] as? NSNumber)?.int32Value,
                  let sid = o["sessionId"] as? String,
                  let cwd = o["cwd"] as? String,
                  let entry = o["entrypoint"] as? String,
                  entry == "cli" || entry == "claude-desktop",
                  isAlive(pid) else { continue }
            // A desktop session without the app's id couldn't be reopened there: skip it.
            let host = o["hostSessionId"] as? String
            if entry == "claude-desktop" && host == nil { continue }
            out.append(LocalSession(
                pid: pid, sessionId: sid, cwd: cwd,
                status: o["status"] as? String ?? "unknown",
                name: o["name"] as? String,
                hostSessionId: entry == "claude-desktop" ? host : nil))
        }
        return out.sorted { $0.cwd < $1.cwd }
    }

    static func isAlive(_ pid: Int32) -> Bool { kill(pid, 0) == 0 }

    /// The folder under ~/.claude/projects that holds this session's transcript.
    static func transcriptDir(sessionId: String) -> String? {
        let fm = FileManager.default
        guard let dirs = try? fm.contentsOfDirectory(atPath: Paths.claudeProjects) else { return nil }
        for d in dirs where fm.fileExists(atPath: "\(Paths.claudeProjects)/\(d)/\(sessionId).jsonl") {
            return d
        }
        return nil
    }

    /// Stops the local Claude so the conversation has one writer. Its transcript is written
    /// as it goes, so nothing is lost.
    static func stop(pid: Int32, timeout: TimeInterval = 5) async -> Bool {
        guard isAlive(pid) else { return true }
        kill(pid, SIGTERM)
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if !isAlive(pid) { return true }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        kill(pid, SIGKILL)
        try? await Task.sleep(nanoseconds: 200_000_000)
        return !isAlive(pid)
    }
}

enum Git {
    static func run(_ args: [String], in dir: String, env: [String: String] = [:], stdin: Data? = nil) async -> ShellResult {
        await Shell.run("/usr/bin/git", ["-C", dir] + args, stdin: stdin, env: env)
    }

    static func toplevel(_ dir: String) async -> String? {
        let r = await run(["rev-parse", "--show-toplevel"], in: dir)
        return r.ok ? r.trimmed : nil
    }

    /// A hash of the working folder as git sees it (tracked and untracked, not ignored),
    /// made with a throwaway index so your own index is untouched.
    static func workingTree(_ root: String) async -> String? {
        let index = NSTemporaryDirectory() + "unhinged-index-\(UUID().uuidString)"
        defer { try? FileManager.default.removeItem(atPath: index) }
        let env = ["GIT_INDEX_FILE": index]
        // Start from the real index so unchanged files are not hashed again.
        if let real = await run(["rev-parse", "--git-path", "index"], in: root).stdout
            .trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty {
            let src = real.hasPrefix("/") ? real : root + "/" + real
            try? FileManager.default.copyItem(atPath: src, toPath: index)
        }
        guard await run(["add", "-A"], in: root, env: env).ok else { return nil }
        let r = await run(["write-tree"], in: root, env: env)
        return r.ok ? r.trimmed : nil
    }

    /// Files to send: tracked and untracked, minus anything .gitignore excludes (like .env).
    static func filesToSend(_ root: String) async -> [String]? {
        let r = await run(["ls-files", "-co", "--exclude-standard"], in: root)
        guard r.ok else { return nil }
        let fm = FileManager.default
        return r.stdout.split(separator: "\n").map(String.init)
            .filter { fm.fileExists(atPath: root + "/" + $0) }
    }
}

extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
