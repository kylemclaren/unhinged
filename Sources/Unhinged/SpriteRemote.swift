import Foundation
import SystemConfiguration

/// Talks to the Sprite over SSH: `ORG@sprites.dev` for the control plane, and
/// `NAME--CLUSTER--ORG@sprites.dev` for the inside of the Sprite. One shared SSH
/// connection (ControlMaster) keeps each hand-over to a few round trips.
struct SpriteRemote: SandboxRemote {
    let config: Config

    var guest: String { "\(config.spriteName)--\(config.cluster)--\(config.org)@sprites.dev" }
    var controlPlane: String { "\(config.org)@sprites.dev" }

    var sshOptions: [String] {
        keyOptions + [
            "-o", "BatchMode=yes",
            "-o", "ConnectTimeout=20",
            "-o", "ServerAliveInterval=10",
            "-o", "ControlMaster=auto",
            "-o", "ControlPath=\(Paths.controlSockets)/%C",
            "-o", "ControlPersist=120",
        ]
    }

    /// Runs a shell command inside the Sprite. Connecting wakes it. Commands that read stdin
    /// must read an exact byte count (`head -c N`): stdin's end does not always reach the Sprite.
    func run(_ command: String, stdin: Data?, timeout: TimeInterval) async -> ShellResult {
        await Shell.run("/usr/bin/ssh", sshOptions + ["-T", guest, command], stdin: stdin, timeout: timeout)
    }

    /// Runs a control-plane command, such as `sprite get NAME`. This does not wake the Sprite.
    func control(_ command: String) async -> ShellResult {
        await Shell.run("/usr/bin/ssh", sshOptions + ["-T", controlPlane, command], timeout: 60)
    }

    func rsync(_ arguments: [String], cwd: String?) async -> ShellResult {
        await Shell.run("/usr/bin/rsync", ["-az", "-e", sshCommandLine] + arguments, cwd: cwd)
    }

    // MARK: - Sprite lifecycle

    typealias Status = SandboxStatus

    /// Sprites sleep by themselves, and SSH wakes them: nothing to do either way.
    func leaving() async {}
    func returned() async {}

    func status() async -> SandboxStatus {
        let r = await control("sprite get \(config.spriteName)")
        if r.stdout.contains("not found") || r.stderr.contains("not found") { return .missing }
        guard r.ok, let data = r.stdout.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let d = obj["data"] as? [String: Any], let s = d["status"] as? String else { return .unknown }
        switch s {
        case "running": return .running
        case "warm", "warm_stopped": return .warm
        case "cold", "stopped": return .cold
        default: return .unknown
        }
    }

    // MARK: - Unhinged's key

    static func ensureKey() async throws {
        Paths.ensure()
        guard !FileManager.default.fileExists(atPath: Paths.sshKey) else { return }
        let host = (SCDynamicStoreCopyLocalHostName(nil) as String?) ?? "mac"
        let r = await Shell.run("/usr/bin/ssh-keygen",
                                ["-q", "-t", "ed25519", "-N", "", "-C", "unhinged@\(host)", "-f", Paths.sshKey])
        if !r.ok { throw LidError("Could not make an SSH key: \(r.errorLine)") }
    }

    /// True when the control plane accepts Unhinged's key. An unapproved key makes Sprites
    /// start a device-code login and wait; that is stopped at once and counts as "no".
    func keyAuthorized() async -> Bool {
        var prompted = false
        let r = await Shell.stream("/usr/bin/ssh", keyOptions + [
            "-o", "BatchMode=yes", "-o", "ConnectTimeout=15", "-o", "ControlMaster=no",
            "-T", controlPlane, "sprite list"]) { line in
            if line.contains("SSH key authorization") || line.hasPrefix("Open: ") { prompted = true; return true }
            return false
        }
        return !prompted && r.ok && r.stdout.hasPrefix("{")
    }

    /// The first time a key connects, Sprites prints a device code to approve at
    /// sprites.dev/auth/device and waits up to two minutes. `onCode` gets the URL and code.
    func authorizeKey(onCode: @escaping @Sendable (_ url: String, _ code: String) -> Void) async throws {
        try await Self.ensureKey()
        var url: String?
        let r = await Shell.stream("/usr/bin/ssh", keyOptions + [
            "-o", "BatchMode=yes", "-o", "ConnectTimeout=15", "-o", "ControlMaster=no",
            "-T", controlPlane, "sprite list"]) { line in
            if line.hasPrefix("Open: ") { url = String(line.dropFirst(6)) }
            if line.hasPrefix("Code: "), let u = url { onCode(u, String(line.dropFirst(6))) }
            return false
        }
        guard await keyAuthorized() else {
            throw LidError("The key was not approved: \(r.errorLine)")
        }
    }

    /// Creates the Sprite if this Mac does not have one yet.
    func ensureExists() async throws {
        let s = await status()
        if s == .missing {
            let r = await control("sprite create \(config.spriteName)")
            if r.stdout.contains("\"type\":\"error\"") || !r.ok {
                throw LidError("Could not create Sprite \(config.spriteName): \(r.errorLine)")
            }
        } else if s == .unknown {
            throw LidError("Could not reach the Sprites control plane as \(controlPlane). Is your SSH key registered?")
        }
    }
}
