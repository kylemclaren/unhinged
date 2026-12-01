import CryptoKit
import Foundation
import Security

/// The Mac's own logins, shipped to the Sprite for the length of a hand-over and taken
/// back off it on return.
///
/// - Claude Code: the "Claude Code-credentials" Keychain item, written on the Sprite as
///   ~/.claude/.credentials.json (where Claude Code looks on Linux).
/// - GitHub: the `gh` token, which reaches Claude and its tools only through the runner's
///   environment (GH_TOKEN), never a file that outlives the start of the run.
/// - git identity: user.name and user.email, so Claude's commits are attributed to you.
struct ShippedCredentials {
    var claude: Data
    var githubToken: String?
    var gitName: String?
    var gitEmail: String?

    var claudeHash: String { Credentials.hash(claude) }
}

enum Credentials {
    static let claudeService = "Claude Code-credentials"
    static var account: String { NSUserName() }

    static func hash(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// Reads everything to ship. Throws if Claude's login is missing, before anything is stopped.
    static func gather() async throws -> ShippedCredentials {
        guard let claude = await readClaude() else {
            throw LidError("Could not read Claude Code's login from the Keychain. Is Claude Code signed in on this Mac?")
        }
        async let token = githubToken()
        async let name = Git.run(["config", "--global", "user.name"], in: Paths.home)
        async let email = Git.run(["config", "--global", "user.email"], in: Paths.home)
        return ShippedCredentials(
            claude: claude,
            githubToken: await token,
            gitName: await name.trimmed.nilIfEmpty,
            gitEmail: await email.trimmed.nilIfEmpty)
    }

    /// Uses /usr/bin/security, which the Keychain item already trusts, so no prompt can
    /// stall a hand-over while the lid is closing.
    static func readClaude() async -> Data? {
        let r = await Shell.run("/usr/bin/security",
                                ["find-generic-password", "-s", claudeService, "-a", account, "-w"])
        guard r.ok else { return nil }
        let data = Data(r.trimmed.utf8)
        guard isValidClaude(data) else { return nil }
        return data
    }

    static func isValidClaude(_ data: Data) -> Bool {
        guard let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let oauth = o["claudeAiOauth"] as? [String: Any],
              let token = oauth["accessToken"] as? String else { return false }
        return !token.isEmpty
    }

    /// Puts a login refreshed on the Sprite back in the Keychain. Claude refreshes its token
    /// on its own, and a refresh can retire the one the Mac holds. macOS may ask once
    /// whether Unhinged may change the item; that happens with the lid open.
    static func writeClaude(_ data: Data) -> Bool {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: claudeService,
            kSecAttrAccount as String: account,
        ]
        let status = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        return status == errSecSuccess
    }

    static func githubToken() async -> String? {
        for gh in ["/opt/homebrew/bin/gh", "/usr/local/bin/gh"] where FileManager.default.isExecutableFile(atPath: gh) {
            let r = await Shell.run(gh, ["auth", "token", "--hostname", "github.com"])
            if r.ok, let t = r.trimmed.nilIfEmpty { return t }
        }
        // No gh: ask git's own credential helper (osxkeychain).
        let r = await Shell.run("/usr/bin/git", ["credential", "fill"],
                                stdin: Data("protocol=https\nhost=github.com\n\n".utf8),
                                env: ["GIT_TERMINAL_PROMPT": "0"])
        guard r.ok else { return nil }
        for line in r.stdout.split(separator: "\n") where line.hasPrefix("password=") {
            return String(line.dropFirst("password=".count)).nilIfEmpty
        }
        return nil
    }
}

extension SandboxRemote {
    /// Writes Claude's login and the GitHub setup on the Sprite. The token goes to a 0600 file
    /// the runner reads and deletes as it starts. Everything travels over stdin, never argv.
    func installCredentials(_ c: ShippedCredentials, handoverID: String) async throws {
        var gitSetup = [
            // GitHub over HTTPS with the token from the runner's environment. SSH remotes are
            // rewritten to HTTPS, because the Mac's SSH agent is asleep.
            "git config --global credential.https://github.com.helper '!f() { test \"$1\" = get && test -n \"$GH_TOKEN\" && echo username=x-access-token && echo \"password=$GH_TOKEN\"; }; f'",
            "git config --global url.https://github.com/.insteadOf git@github.com:",
            "git config --global --add url.https://github.com/.insteadOf ssh://git@github.com/",
            "git config --global commit.gpgsign false",
        ]
        if let n = c.gitName { gitSetup.append("git config --global user.name \(Shell.q(n))") }
        if let e = c.gitEmail { gitSetup.append("git config --global user.email \(Shell.q(e))") }

        let dir = "~/.unhinged/h/\(handoverID)"
        let cmd = """
        set -e; umask 077
        mkdir -p ~/.claude \(dir)
        IFS= read -r T
        printf '%s' "$T" > \(dir)/secrets
        head -c \(c.claude.count) > ~/.claude/.credentials.json
        chmod 600 ~/.claude/.credentials.json \(dir)/secrets
        git config --global --unset-all url.https://github.com/.insteadOf || true
        \(gitSetup.joined(separator: "\n"))
        echo ok
        """
        var payload = Data(((c.githubToken ?? "") + "\n").utf8)
        payload.append(c.claude)
        let r = await run(cmd, stdin: payload)
        guard r.ok, r.trimmed.hasSuffix("ok") else {
            throw LidError("Could not put your logins in the sandbox: \(r.errorLine)")
        }
    }

    /// Takes the logins back off the Sprite. Returns Claude's login as it is there now,
    /// which may have been refreshed while you were away.
    func collectCredentials(handoverID: String) async -> Data? {
        let r = await run("cat ~/.claude/.credentials.json 2>/dev/null; rm -f ~/.claude/.credentials.json ~/.unhinged/h/\(handoverID)/secrets")
        guard r.ok else { return nil }
        let data = Data(r.trimmed.utf8)
        return Credentials.isValidClaude(data) ? data : nil
    }
}
