import Foundation

/// Runs a child process off the main thread with a timeout. Both pipes are drained concurrently so a chatty
/// plugin can never deadlock on a full pipe, and stdin is closed (some CLIs hang on an open stdin).
enum ProcessRunner {
    struct Output: Sendable {
        var status: Int32
        var stdout: Data
        var stderr: Data
        var timedOut: Bool
        var launchError: String?

        var succeeded: Bool { launchError == nil && !timedOut && status == 0 }
        var errorText: String {
            if let launchError { return launchError }
            if timedOut { return "Timed out" }
            let text = String(decoding: stderr, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? "Exited with status \(status)" : String(text.suffix(300))
        }
    }

    /// Search path for GUI-launched children (an app gets a bare PATH that misses Homebrew).
    static let searchPath = ["/opt/homebrew/bin", "/opt/homebrew/sbin", "/usr/local/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin"]

    static func run(executable: String, arguments: [String] = [], environment: [String: String] = [:],
                    directory: URL? = nil, timeout: TimeInterval) async -> Output {
        await withCheckedContinuation { (cont: CheckedContinuation<Output, Never>) in
            DispatchQueue.global(qos: .utility).async {
                cont.resume(returning: runBlocking(executable: executable, arguments: arguments,
                                                   environment: environment, directory: directory, timeout: timeout))
            }
        }
    }

    private final class Box: @unchecked Sendable {
        private let lock = NSLock()
        private var _data = Data()
        var data: Data { lock.lock(); defer { lock.unlock() }; return _data }
        func set(_ d: Data) { lock.lock(); _data = d; lock.unlock() }
    }

    static func runBlocking(executable: String, arguments: [String], environment: [String: String],
                            directory: URL?, timeout: TimeInterval) -> Output {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        var env = ProcessInfo.processInfo.environment
        let existing = env["PATH"] ?? ""
        env["PATH"] = (searchPath + existing.split(separator: ":").map(String.init)).joined(separator: ":")
        for (k, v) in environment { env[k] = v }
        process.environment = env
        if let directory { process.currentDirectoryURL = directory }
        let out = Pipe(), err = Pipe()
        process.standardOutput = out
        process.standardError = err
        process.standardInput = FileHandle.nullDevice
        do { try process.run() } catch {
            return Output(status: -1, stdout: Data(), stderr: Data(), timedOut: false,
                          launchError: "Could not launch: \(error.localizedDescription)")
        }
        let outBox = Box(), errBox = Box()
        let group = DispatchGroup()
        for (pipe, box) in [(out, outBox), (err, errBox)] {
            group.enter()
            DispatchQueue.global(qos: .utility).async {
                box.set(pipe.fileHandleForReading.readDataToEndOfFile())
                group.leave()
            }
        }
        let timedOut = Box()
        let pid = process.processIdentifier
        let killer = DispatchWorkItem {
            guard process.isRunning else { return }
            timedOut.set(Data([1]))
            process.terminate()
            DispatchQueue.global().asyncAfter(deadline: .now() + 2) { if process.isRunning { kill(pid, SIGKILL) } }
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: killer)
        process.waitUntilExit()
        killer.cancel()
        group.wait()
        return Output(status: process.terminationStatus, stdout: outBox.data, stderr: errBox.data,
                      timedOut: !timedOut.data.isEmpty, launchError: nil)
    }
}
