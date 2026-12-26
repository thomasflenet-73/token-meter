import Foundation
import Synchronization

/// The variables of the person's login shell. An app opened from the Finder
/// does not get what a terminal sets (`export CLAUDE_CONFIG_DIR=…` in
/// `~/.zshrc`): it asks the shell once, at the start of a read, off the
/// main thread, and only for the names it needs.
public enum ShellEnvironment {
    /// `environment`, with each of `names` it lacks taken from the login
    /// shell when the shell has it. Gives `environment` as is when the shell
    /// does not answer within `timeout` seconds.
    public static func completed(_ environment: [String: String], names: [String],
                                 shell: String? = nil, timeout: TimeInterval = 3) -> [String: String] {
        let missing = names.filter { (environment[$0] ?? "").isEmpty }
        guard !missing.isEmpty else { return environment }
        var result = environment
        for (name, value) in values(missing, shell: shell ?? loginShell(), timeout: timeout) where !value.isEmpty {
            result[name] = value
        }
        return result
    }

    /// The person's login shell, from the user database (an app opened from
    /// the Finder may have no `SHELL`).
    static func loginShell() -> String {
        if let entry = getpwuid(getuid()), let shell = entry.pointee.pw_shell {
            let path = String(cString: shell)
            if !path.isEmpty { return path }
        }
        return "/bin/zsh"
    }

    /// Runs `shell -l -i -c` once and reads the variables between markers,
    /// so whatever the shell's startup files print is left out.
    static func values(_ names: [String], shell: String, timeout: TimeInterval) -> [String: String] {
        guard FileManager.default.isExecutableFile(atPath: shell) else { return [:] }
        let marker = "__TOKENMETER_ENV__"
        let script = names.map { "printf '\(marker)%s=%s\(marker)\\n' '\($0)' \"$\($0)\"" }.joined(separator: "; ")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: shell)
        process.arguments = ["-l", "-i", "-c", script]
        process.standardInput = FileHandle.nullDevice
        let output = Pipe()
        defer { try? output.fileHandleForReading.close() }
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        let done = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in done.signal() }
        // Read as it arrives, and keep what arrived: a program the startup
        // files leave running may hold the pipe open long after the answer.
        let received = Received()
        let ended = DispatchSemaphore(value: 0)
        output.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            if chunk.isEmpty { handle.readabilityHandler = nil; ended.signal() } else { received.data.withLock { $0.append(chunk) } }
        }
        do { try process.run() } catch {
            output.fileHandleForReading.readabilityHandler = nil
            return [:]
        }
        if done.wait(timeout: .now() + timeout) == .timedOut {
            // An interactive zsh may ignore SIGTERM: SIGKILL if it stays.
            process.terminate()
            if done.wait(timeout: .now() + 0.5) == .timedOut {
                kill(process.processIdentifier, SIGKILL)
                _ = done.wait(timeout: .now() + 0.5)
            }
            output.fileHandleForReading.readabilityHandler = nil
            return [:]
        }
        // The shell has ended; its last bytes may still be on their way.
        _ = ended.wait(timeout: .now() + 0.3)
        output.fileHandleForReading.readabilityHandler = nil
        let data = received.data.withLock { $0 }
        var found: [String: String] = [:]
        let text = String(decoding: data, as: UTF8.self)
        for part in text.components(separatedBy: marker) {
            guard let eq = part.firstIndex(of: "="), part.firstIndex(of: "\n") == nil else { continue }
            let name = String(part[..<eq])
            if names.contains(name) { found[name] = String(part[part.index(after: eq)...]) }
        }
        return found
    }

    /// What the shell printed so far, shared with the reading handler.
    private final class Received: Sendable {
        let data = Mutex(Data())
    }
}
