import Foundation
import SystemConfiguration

/// The boat.dev API key, kept in the login Keychain. `BOAT_API_KEY` in the environment wins,
/// for the command line and tests.
enum BoatKey {
    static let service = "dev.unhinged.boat"
    static let account = "api-key"

    static func read() async -> String? {
        if let env = ProcessInfo.processInfo.environment["BOAT_API_KEY"], env.hasPrefix("boat_") { return env }
        let r = await Shell.run("/usr/bin/security", ["find-generic-password", "-s", service, "-a", account, "-w"])
        let k = r.trimmed
        return r.ok && k.hasPrefix("boat_") ? k : nil
    }

    /// Saves the key. Passed on stdin (`-w` last, no value), never on a command line.
    static func save(_ key: String) async -> Bool {
        let k = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard k.hasPrefix("boat_") else { return false }
        let r = await Shell.run("/usr/bin/security",
                                ["add-generic-password", "-U", "-s", service, "-a", account, "-l", "Unhinged boat.dev API key", "-w"],
                                stdin: Data((k + "\n" + k + "\n").utf8))
        return r.ok
    }

    static func delete() async {
        _ = await Shell.run("/usr/bin/security", ["delete-generic-password", "-s", service, "-a", account])
    }
}

/// boat.dev's REST API, the little of it Unhinged needs.
enum BoatAPI {
    static let base = URL(string: "https://boat.dev/api/v1")!

    struct Response {
        let status: Int
        let json: [String: Any]
        var ok: Bool { (200..<300).contains(status) }
        var errorMessage: String {
            if let e = json["error"] as? [String: Any], let m = e["message"] as? String { return m }
            return "HTTP \(status)"
        }
    }

    static func call(_ method: String, _ path: String, body: [String: Any]? = nil,
                     headers: [String: String] = [:], key: String? = nil) async -> Response {
        var found = key
        if found == nil { found = await BoatKey.read() }
        guard let key = found else {
            return Response(status: 401, json: ["error": ["message": "No boat.dev API key saved"]])
        }
        var req = URLRequest(url: base.appendingPathComponent(path))
        req.httpMethod = method
        req.timeoutInterval = 30
        req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        if let body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        }
        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            let json = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
            return Response(status: (resp as? HTTPURLResponse)?.statusCode ?? 0, json: json)
        } catch {
            return Response(status: 0, json: ["error": ["message": error.localizedDescription]])
        }
    }

    /// True when boat.dev accepts the key (a read-only call).
    static func keyWorks(_ key: String? = nil) async -> Bool {
        await call("GET", "limits", key: key).ok
    }
}

/// This Mac's boat.dev sandbox: its id, and where to reach it over SSH. The address and host
/// key can change on every resume, so they're refreshed from the API each time it wakes.
struct BoatState: Codable, Equatable {
    var sandboxId: String
    var user = "user"
    var host = ""
    var port = 22
    var hostKey = ""

    static let path = Paths.root + "/boat.json"
    static let knownHosts = Paths.root + "/known_hosts_boat"

    static func load() -> BoatState? {
        guard let d = FileManager.default.contents(atPath: path) else { return nil }
        return try? JSONDecoder().decode(BoatState.self, from: d)
    }

    func save() {
        Paths.ensure()
        if let d = try? JSONEncoder().encode(self) {
            Self.writeAtomically(d, to: Self.path)
        }
        // Pinned from the API, so there's no first-connection prompt. Matched by HostKeyAlias.
        if !hostKey.isEmpty {
            Self.writeAtomically(Data("\(sandboxId) \(hostKey)\n".utf8), to: Self.knownHosts)
        }
    }

    private static func writeAtomically(_ data: Data, to path: String) {
        let tmp = "\(path).tmp.\(UUID().uuidString)"
        guard FileManager.default.createFile(atPath: tmp, contents: data, attributes: [.posixPermissions: 0o600]) else {
            return
        }
        if rename(tmp, path) != 0 {
            try? FileManager.default.removeItem(atPath: tmp)
        }
    }

    static func forget() {
        try? FileManager.default.removeItem(atPath: path)
        try? FileManager.default.removeItem(atPath: knownHosts)
    }
}

/// Serializes sandbox creation and wake-ups, and remembers when the sandbox was last made
/// ready so a burst of commands checks once.
actor BoatWaker {
    static let shared = BoatWaker()
    private var readyAt = Date.distantPast
    private var inFlightWake: Task<Void, Error>?
    private var inFlightCreate: Task<Void, Error>?

    func ensureExists(_ remote: BoatRemote) async throws {
        if let t = inFlightCreate { return try await t.value }
        let t = Task { try await remote.createIfMissing() }
        inFlightCreate = t
        defer { inFlightCreate = nil }
        try await t.value
    }

    func ensureReady(_ remote: BoatRemote) async throws {
        if Date().timeIntervalSince(readyAt) < 45,
           let s = BoatState.load(), !s.host.isEmpty {
            return
        }
        if let t = inFlightWake { return try await t.value }
        let t = Task { try await remote.wake() }
        inFlightWake = t
        defer { inFlightWake = nil }
        try await t.value
        readyAt = Date()
    }

    func invalidate() { readyAt = .distantPast }
}

struct BoatRemote: SandboxRemote {
    let config: Config

    private var state: BoatState? { BoatState.load() }

    var guest: String {
        guard let s = state, !s.host.isEmpty else { return "user@boat-sandbox-not-ready" }
        return "\(s.user)@\(s.host)"
    }

    var sshOptions: [String] {
        sshOptions(for: state)
    }

    private func sshOptions(for s: BoatState?) -> [String] {
        keyOptions + [
            "-p", String(s?.port ?? 22),
            "-o", "StrictHostKeyChecking=yes",
            "-o", "UserKnownHostsFile=\(BoatState.knownHosts)",
            "-o", "HostKeyAlias=\(s?.sandboxId ?? "boat")",
            "-o", "BatchMode=yes",
            "-o", "ConnectTimeout=20",
            "-o", "ServerAliveInterval=10",
            "-o", "ControlMaster=auto",
            "-o", "ControlPath=\(Paths.controlSockets)/%C",
            "-o", "ControlPersist=120",
        ]
    }

    func prepareConnection() async throws {
        try await BoatWaker.shared.ensureReady(self)
    }

    private func closeControlMaster(for s: BoatState?) async {
        guard let s, !s.host.isEmpty else { return }
        _ = await Shell.run("/usr/bin/ssh", sshOptions(for: s) + ["-O", "exit", "\(s.user)@\(s.host)"], timeout: 5)
    }

    func run(_ command: String, stdin: Data?, timeout: TimeInterval) async -> ShellResult {
        for attempt in 0..<2 {
            do { try await BoatWaker.shared.ensureReady(self) } catch {
                return ShellResult(status: 255, stdout: "", stderr: error.localizedDescription)
            }
            let r = await Shell.run("/usr/bin/ssh", sshOptions + ["-T", guest, command], stdin: stdin, timeout: timeout)
            // Exit 255 means SSH transport failed (e.g. sandbox stopped or endpoint rotated
            // inside the waker's cache window): drop the cached state and retry once.
            if r.status == 255, attempt == 0 {
                await closeControlMaster(for: state)
                await BoatWaker.shared.invalidate()
                continue
            }
            return r
        }
        return ShellResult(status: 255, stdout: "", stderr: "Could not reach the boat.dev sandbox.")
    }

    func rsync(_ arguments: [String], cwd: String?) async -> ShellResult {
        for attempt in 0..<2 {
            do { try await BoatWaker.shared.ensureReady(self) } catch {
                return ShellResult(status: 255, stdout: "", stderr: error.localizedDescription)
            }
            let r = await Shell.run("/usr/bin/rsync", ["-az", "-e", sshCommandLine] + arguments, cwd: cwd)
            // rsync exits 255 when the remote shell (ssh) dies with 255.
            if r.status == 255, attempt == 0 {
                await closeControlMaster(for: state)
                await BoatWaker.shared.invalidate()
                continue
            }
            return r
        }
        return ShellResult(status: 255, stdout: "", stderr: "Could not reach the boat.dev sandbox.")
    }

    // MARK: Lifecycle

    private func fetchState() async -> (status: SandboxStatus, raw: String?) {
        guard let id = state?.sandboxId else { return (.missing, nil) }
        let r = await BoatAPI.call("GET", "sandboxes/\(id)")
        if r.status == 404 { return (.missing, "missing") }
        guard r.ok else { return (.unknown, nil) }
        let raw = (r.json["sandbox"] as? [String: Any] ?? r.json)["state"] as? String
        switch raw {
        case "ready", "running": return (.running, raw)
        case "idle", "provisioned", "cloning": return (.warm, raw)
        case "archived", "stopped", "stopping": return (.cold, raw)
        case "deleted", "deleting": return (.missing, raw)
        default: return (.unknown, raw)
        }
    }

    func status() async -> SandboxStatus {
        await fetchState().status
    }

    func ensureExists() async throws {
        try await BoatWaker.shared.ensureExists(self)
    }

    fileprivate func createIfMissing() async throws {
        let st = await status()
        if st == .unknown {
            throw LidError("Could not reach boat.dev. Check your connection and API key.")
        }
        if st != .missing { return }
        let host = (SCDynamicStoreCopyLocalHostName(nil) as String?) ?? "mac"
        let r = await BoatAPI.call("POST", "sandboxes", body: [
            "type": config.boatType,
            "ttlSeconds": 600,
            "name": config.spriteName,
            "labels": ["app": "unhinged", "mac": String(host.prefix(60))],
        ])
        guard r.ok, let s = (r.json["sandbox"] as? [String: Any] ?? r.json)["id"] as? String else {
            throw LidError("Could not make your boat.dev sandbox: \(r.errorMessage)")
        }
        BoatState(sandboxId: s).save()
        await BoatWaker.shared.invalidate()
    }

    /// Resumes the sandbox if it's stopped, waits for it, and authorizes Unhinged's key. The
    /// API hands back the SSH endpoint and host key, which may be new after a resume.
    func wake() async throws {
        let previous = state
        try await ensureExists()
        guard var id = state?.sandboxId else { throw LidError("No boat.dev sandbox yet.") }

        var (st, raw) = await fetchState()
        var resumeRequested = false
        for _ in 0..<60 {
            if st == .running || st == .warm { break }
            if st == .unknown { throw LidError("Could not reach boat.dev.") }
            if st == .missing {
                try await ensureExists()
                guard let newID = state?.sandboxId else { throw LidError("No boat.dev sandbox yet.") }
                id = newID
                resumeRequested = false
                (st, raw) = await fetchState()
                continue
            }
            // If it's still stopping, wait for it to finish before asking to resume.
            if raw != "stopping" && !resumeRequested {
                let r = await BoatAPI.call("POST", "sandboxes/\(id)/resume", body: [:])
                if r.ok {
                    resumeRequested = true
                } else if r.status != 409 {
                    throw LidError("Could not resume the boat.dev sandbox: \(r.errorMessage)")
                }
            }
            try await Task.sleep(for: .seconds(1))
            (st, raw) = await fetchState()
        }
        guard st == .running || st == .warm else { throw LidError("The boat.dev sandbox didn't start.") }

        try await SpriteRemote.ensureKey()
        let pub = (try? String(contentsOfFile: Paths.sshKey + ".pub", encoding: .utf8))?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let r = await BoatAPI.call("POST", "sandboxes/\(id)/sshkey", body: ["key": pub])
        guard r.ok, let hostKey = r.json["hostKey"] as? String, !hostKey.isEmpty else {
            throw LidError("Could not authorize this Mac on the boat.dev sandbox: \(r.errorMessage)")
        }
        var s = BoatState(sandboxId: id, user: (r.json["sshUser"] as? String) ?? "user", hostKey: hostKey)
        // An IPv4 endpoint (host:port) is set when the machine has no public IPv4 of its own.
        if let ep = r.json["sshEndpoint"] as? String,
           let colon = ep.lastIndex(of: ":"),
           let p = Int(ep[ep.index(after: colon)...]) {
            var host = String(ep[..<colon])
            if host.hasPrefix("[") && host.hasSuffix("]") {
                host = String(host.dropFirst().dropLast())
            }
            s.host = host
            s.port = p
        } else {
            s.host = (r.json["machineIp"] as? String) ?? ""
            s.port = 22
        }
        guard !s.host.isEmpty else {
            throw LidError("boat.dev didn't return an SSH address for the sandbox.")
        }
        if let previous, previous != s {
            await closeControlMaster(for: previous)
        }
        s.save()
    }

    /// Up for the "away" window. The free trial caps the timer at two hours: try that next.
    func leaving() async {
        guard let id = state?.sandboxId else { return }
        let want = Int(config.awayHours * 3600)
        let r = await BoatAPI.call("PATCH", "sandboxes/\(id)", body: ["ttlSeconds": want])
        if !r.ok && want > 7200 {
            _ = await BoatAPI.call("PATCH", "sandboxes/\(id)", body: ["ttlSeconds": 7200])
        }
    }

    /// The work is home: stop in ten minutes, so a quick close and open finds it warm.
    func returned() async {
        guard let id = state?.sandboxId else { return }
        _ = await BoatAPI.call("PATCH", "sandboxes/\(id)", body: ["ttlSeconds": 600])
    }
}
