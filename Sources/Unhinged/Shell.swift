import Foundation

struct ShellResult {
    let status: Int32
    let stdout: String
    let stderr: String
    var ok: Bool { status == 0 }
    var trimmed: String { stdout.trimmingCharacters(in: .whitespacesAndNewlines) }
    /// The last useful line of stderr, for error messages.
    var errorLine: String {
        let lines = stderr.split(separator: "\n").map(String.init).filter { !$0.isEmpty }
        return lines.last ?? "exit status \(status)"
    }
}

private final class DataBox: @unchecked Sendable { var data = Data() }

enum Shell {
    /// Runs a program and collects its output. Never throws: failures come back as a non-zero status.
    static func run(
        _ executable: String,
        _ arguments: [String],
        cwd: String? = nil,
        stdin: Data? = nil,
        env: [String: String] = [:],
        timeout: TimeInterval? = nil
    ) async -> ShellResult {
        await withCheckedContinuation { cont in
            DispatchQueue.global().async {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: executable)
                p.arguments = arguments
                if let cwd { p.currentDirectoryURL = URL(fileURLWithPath: cwd) }
                var environment = Shell.cleanEnvironment
                for (k, v) in env { environment[k] = v }
                p.environment = environment

                let out = Pipe(), err = Pipe()
                p.standardOutput = out
                p.standardError = err
                let inPipe = Pipe()
                p.standardInput = stdin == nil ? FileHandle.nullDevice : inPipe

                do { try p.run() } catch {
                    cont.resume(returning: ShellResult(status: -1, stdout: "", stderr: "\(error)"))
                    return
                }
                if let timeout {
                    DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
                        if p.isRunning { p.terminate() }
                    }
                }
                let group = DispatchGroup()
                let outBox = DataBox(), errBox = DataBox()
                group.enter()
                DispatchQueue.global().async { outBox.data = out.fileHandleForReading.readDataToEndOfFile(); group.leave() }
                group.enter()
                DispatchQueue.global().async { errBox.data = err.fileHandleForReading.readDataToEndOfFile(); group.leave() }
                if let stdin {
                    DispatchQueue.global().async {
                        inPipe.fileHandleForWriting.write(stdin)
                        try? inPipe.fileHandleForWriting.close()
                    }
                }
                p.waitUntilExit()
                group.wait()
                cont.resume(returning: ShellResult(
                    status: p.terminationStatus,
                    stdout: String(decoding: outBox.data, as: UTF8.self),
                    stderr: String(decoding: errBox.data, as: UTF8.self)))
            }
        }
    }

    /// The app's environment without anything a Claude Code session put there. If Unhinged
    /// was started from inside Claude Code, markers such as CLAUDE_CODE_CHILD_SESSION would
    /// otherwise reach the `claude` it reopens in Terminal and turn off transcript saving.
    static let cleanEnvironment: [String: String] = {
        var e = ProcessInfo.processInfo.environment.filter { k, _ in
            !((k.hasPrefix("CLAUDE") && k != "CLAUDE_CONFIG_DIR") || k.hasPrefix("ANTHROPIC_"))
        }
        // Apps started from Finder get a bare PATH; ssh, rsync and git live in /usr/bin.
        e["PATH"] = "/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin:" + (e["PATH"] ?? "")
        return e
    }()

    /// Runs a program and hands each line of its output (stdout and stderr together) to
    /// `onLine` as it arrives. Return true from `onLine` to stop the program early.
    static func stream(
        _ executable: String,
        _ arguments: [String],
        onLine: @escaping (String) -> Bool
    ) async -> ShellResult {
        await withCheckedContinuation { cont in
            DispatchQueue.global().async {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: executable)
                p.arguments = arguments
                p.environment = Shell.cleanEnvironment
                p.standardInput = FileHandle.nullDevice
                let pipe = Pipe()
                p.standardOutput = pipe
                p.standardError = pipe
                do { try p.run() } catch {
                    cont.resume(returning: ShellResult(status: -1, stdout: "", stderr: "\(error)"))
                    return
                }
                var all = "", pending = "", stop = false
                let handle = pipe.fileHandleForReading
                while !stop {
                    let chunk = handle.availableData
                    if chunk.isEmpty { break }
                    pending += String(decoding: chunk, as: UTF8.self)
                    while let nl = pending.firstIndex(where: { $0.isNewline }) {
                        let line = String(pending[..<nl]).trimmingCharacters(in: .whitespacesAndNewlines)
                        pending = String(pending[pending.index(after: nl)...])
                        all += line + "\n"
                        if onLine(line) { stop = true; p.terminate(); break }
                    }
                }
                if !stop, !pending.isEmpty { all += pending; _ = onLine(pending) }
                p.waitUntilExit()
                cont.resume(returning: ShellResult(status: p.terminationStatus, stdout: all, stderr: all))
            }
        }
    }

    /// Quotes a value for a POSIX shell command line.
    static func q(_ s: String) -> String {
        "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}

struct LidError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}
