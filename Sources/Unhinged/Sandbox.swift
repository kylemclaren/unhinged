import AppKit
import Foundation
import SwiftUI

/// Where the work goes while the lid is shut. Each provider is reached over plain SSH; what
/// differs is how the sandbox is made, woken, and told how long to stay up.
///
/// - Sprites (SpriteRemote): SSH through sprites.dev wakes it; it sleeps by itself.
/// - boat.dev (BoatRemote): the REST API makes, resumes and stops it, and authorizes the key;
///   SSH goes to the endpoint the API hands back.
enum SandboxStatus: String { case running, warm, cold, missing, unknown }

enum SandboxProvider: String, CaseIterable, Identifiable {
    case sprites, boat
    var id: String { rawValue }
    var name: String { self == .sprites ? "Sprites" : "boat.dev" }
    var tagline: String { self == .sprites ? "SSH · auto-sleep" : "API key · auto-stop" }
    var accent: Color {
        self == .sprites
            ? Color(red: 0.68, green: 0.50, blue: 0.94)
            : Color(red: 0.24, green: 0.78, blue: 0.88)
    }
    var badgeFill: Color {
        self == .sprites
            ? Color(red: 0.68, green: 0.50, blue: 0.94)
            : Color(red: 0.14, green: 0.25, blue: 0.30)
    }
}

protocol SandboxRemote: Sendable {
    var config: Config { get }
    /// `user@host` for ssh, rsync and git.
    var guest: String { get }
    var sshOptions: [String] { get }

    /// Runs a shell command inside the sandbox, waking it first if needed. Commands that read
    /// stdin must read an exact byte count (`head -c N`).
    func run(_ command: String, stdin: Data?, timeout: TimeInterval) async -> ShellResult
    func rsync(_ arguments: [String], cwd: String?) async -> ShellResult

    func status() async -> SandboxStatus
    /// Makes this Mac's sandbox if it doesn't exist yet.
    func ensureExists() async throws
    /// Ensures the sandbox is awake and its SSH endpoint is current before direct git/SSH calls.
    func prepareConnection() async throws

    /// The work has gone up: keep the sandbox up while you're away.
    func leaving() async
    /// The work is back: let the sandbox stop soon.
    func returned() async
}

extension SandboxRemote {
    func prepareConnection() async throws {}

    /// Only Unhinged's own key, never the SSH agent.
    var keyOptions: [String] {
        ["-i", Paths.sshKey, "-o", "IdentitiesOnly=yes", "-o", "IdentityAgent=none"]
    }

    /// For rsync -e and GIT_SSH_COMMAND. None of the options contain spaces.
    var sshCommandLine: String { (["/usr/bin/ssh"] + sshOptions).joined(separator: " ") }

    func run(_ command: String, stdin: Data? = nil) async -> ShellResult {
        await run(command, stdin: stdin, timeout: 90)
    }

    func rsync(_ arguments: [String]) async -> ShellResult {
        await rsync(arguments, cwd: nil)
    }

    /// `ssh://user@host/path/.git`. The port, when there is one, comes from sshOptions.
    func gitURL(repoRoot: String) -> String { "ssh://\(guest)\(repoRoot)/.git" }

    /// Installs the runner script and makes the project path exist with the same absolute path
    /// as on the Mac, because Claude Code finds a conversation by its working directory.
    func prepare(repoRoot: String, transcriptDir: String) async throws {
        let cmd = [
            "set -e",
            "sudo -n mkdir -p \(Shell.q(repoRoot))",
            "sudo -n chown \"$(id -un):$(id -gn)\" \(Shell.q(repoRoot))",
            "mkdir -p ~/.unhinged/h ~/.claude/projects/\(Shell.q(transcriptDir))",
            "head -c \(Runner.script.utf8.count) > ~/.unhinged/runner.sh",
            "chmod +x ~/.unhinged/runner.sh",
        ].joined(separator: " && ")
        let r = await run(cmd, stdin: Data(Runner.script.utf8))
        if !r.ok { throw LidError("Could not prepare the sandbox: \(r.errorLine)") }
    }
}

extension Config {
    var sandboxProvider: SandboxProvider { SandboxProvider(rawValue: provider) ?? .sprites }

    func makeRemote() -> any SandboxRemote {
        remote(for: provider)
    }

    func remote(for providerRaw: String?) -> any SandboxRemote {
        let p = providerRaw.flatMap(SandboxProvider.init(rawValue:)) ?? sandboxProvider
        return p == .boat ? BoatRemote(config: self) : SpriteRemote(config: self)
    }
}

extension AppState {
    /// The sandbox's name for the menu: the Sprite's name, or boat.dev's sandbox id.
    var sandboxName: String {
        switch config.sandboxProvider {
        case .sprites: return config.spriteName
        case .boat: return BoatState.load()?.sandboxId ?? "boat.dev sandbox"
        }
    }
}

// MARK: - The mark, for the menu

extension SandboxProvider {
    /// Its mark (Resources/Providers), or nil outside the app bundle. Sprites: Fly.io's
    /// balloon on its own (branding.fly.dev/logo#balloon), as it is: the balloon on its lilac
    /// field, which its rules allow in a circular crop. boat.dev's one-colour boat is a
    /// template, so it takes the menu's colour.
    func mark() -> NSImage? {
        guard let url = Bundle.main.url(forResource: rawValue, withExtension: "svg"),
              let img = NSImage(contentsOf: url) else { return nil }
        img.isTemplate = self == .boat
        return img
    }
}

/// A provider's mark at a given height.
struct SandboxMark: View {
    let provider: SandboxProvider
    var height: CGFloat = 11

    var body: some View {
        if let img = provider.mark() {
            if img.isTemplate {
                Image(nsImage: img)
                    .resizable()
                    .renderingMode(.template)
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(height: height)
            } else {
                Image(nsImage: img)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(width: height, height: height)
                    .clipShape(Circle())
            }
        } else {
            Image(systemName: "cloud")
                .font(.system(size: height * 0.9))
        }
    }
}
