import Foundation
import SystemConfiguration

/// Where Unhinged keeps its state on the Mac. A short path, because SSH control sockets
/// must fit in 104 bytes.
enum Paths {
    static let home = FileManager.default.homeDirectoryForCurrentUser.path
    static let root = home + "/.unhinged"
    static let config = root + "/config.json"
    static let handovers = root + "/handovers.json"
    static let log = root + "/unhinged.log"
    static let controlSockets = root + "/cm"
    static let backups = root + "/backups"
    /// Unhinged's own SSH key. It must not live in an agent that asks for approval
    /// (1Password, for example): nobody is there to approve when the lid shuts.
    static let sshKey = root + "/id_ed25519"
    static let claudeProjects = home + "/.claude/projects"
    static let claudeSessions = home + "/.claude/sessions"

    /// The app was called LidSprite at first and kept its state in ~/.lidsprite. Move that
    /// folder across once, so the approved SSH key, settings and history carry over.
    static func migrateFromLidSprite() {
        let fm = FileManager.default
        let old = home + "/.lidsprite"
        guard fm.fileExists(atPath: old), !fm.fileExists(atPath: root) else { return }
        do {
            try fm.moveItem(atPath: old, toPath: root)
            try? fm.moveItem(atPath: root + "/lidsprite.log", toPath: log)
            // Control sockets belong to connections under the old path.
            try? fm.removeItem(atPath: controlSockets)
        } catch {
            FileHandle.standardError.write(Data("Could not move ~/.lidsprite to ~/.unhinged: \(error.localizedDescription)\n".utf8))
        }
    }

    static func ensure() {
        migrateFromLidSprite()
        for dir in [root, controlSockets, backups] {
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        }
    }
}

struct Config: Codable, Equatable {
    /// Sprites organization slug.
    var org: String
    /// One persistent Sprite per Mac. Claude is signed in on it once.
    var spriteName: String
    var cluster: String = "default"
    /// Permission mode for the Claude that runs on the Sprite while you are away.
    var permissionMode: String = "bypassPermissions"
    /// Hand over when the lid goes below this angle.
    var closeAngle: Double = 45
    /// Bring the work back when the lid goes above this angle.
    var openAngle: Double = 70
    var autoHandover: Bool = true
    /// Open the conversation in a terminal when the work comes back.
    var resumeOnReturn: Bool = true
    /// While Claude is busy, keep a copy of the project on the Sprite so lid-close only sends
    /// the last changes. Wakes the Sprite for a few seconds each time.
    var keepWarmCopy: Bool = true
    var warmCopyInterval: TimeInterval = 300
    /// "Terminal" or "iTerm".
    var terminalApp: String = "Terminal"
    /// Whether the first-run setup window has been finished (or dismissed for good).
    var onboarded: Bool = false

    init(org: String, spriteName: String) {
        self.org = org
        self.spriteName = spriteName
    }

    /// Missing keys (from an older config file) take their defaults instead of failing.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        var d = Config(org: try c.decode(String.self, forKey: .org),
                       spriteName: try c.decode(String.self, forKey: .spriteName))
        func take<T: Decodable>(_ key: CodingKeys, _ path: WritableKeyPath<Config, T>) {
            if let v = try? c.decodeIfPresent(T.self, forKey: key) { d[keyPath: path] = v }
        }
        take(.cluster, \.cluster)
        take(.permissionMode, \.permissionMode)
        take(.closeAngle, \.closeAngle)
        take(.openAngle, \.openAngle)
        take(.autoHandover, \.autoHandover)
        take(.resumeOnReturn, \.resumeOnReturn)
        take(.keepWarmCopy, \.keepWarmCopy)
        take(.warmCopyInterval, \.warmCopyInterval)
        take(.terminalApp, \.terminalApp)
        take(.onboarded, \.onboarded)
        self = d
    }

    static func load() -> Config {
        Paths.ensure()
        if let data = FileManager.default.contents(atPath: Paths.config),
           let c = try? JSONDecoder().decode(Config.self, from: data) {
            return c
        }
        let c = Config(org: defaultOrg() ?? "", spriteName: defaultSpriteName())
        c.save()
        return c
    }

    func save() {
        Paths.ensure()
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? enc.encode(self) {
            FileManager.default.createFile(atPath: Paths.config, contents: data)
        }
    }

    /// The org the `sprite` CLI is using, from ~/.sprites/sprites.json.
    static func defaultOrg() -> String? {
        let path = Paths.home + "/.sprites/sprites.json"
        guard let data = FileManager.default.contents(atPath: path),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let sel = obj["current_selection"] as? [String: Any],
              let org = sel["org"] as? String, !org.isEmpty else { return nil }
        return org
    }

    static func defaultSpriteName() -> String {
        let local = SCDynamicStoreCopyLocalHostName(nil) as String?
        let host = (local ?? ProcessInfo.processInfo.hostName).lowercased()
        let slug = host.map { $0.isLetter || $0.isNumber ? $0 : "-" }
            .reduce(into: "") { s, c in if !(c == "-" && s.hasSuffix("-")) { s.append(c) } }
            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        return "unhinged-" + (slug.isEmpty ? "mac" : String(slug.prefix(40)))
    }
}
