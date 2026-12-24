import Foundation
import Darwin

struct CommandResult: Sendable {
    let exitCode: Int32
    let stdout: String
    let stderr: String

    var succeeded: Bool { exitCode == 0 }
}

enum ProcessRunner {
    static func run(
        executable: String,
        arguments: [String] = [],
        environment: [String: String]? = nil,
        currentDirectory: URL? = nil
    ) async throws -> CommandResult {
        try await withCheckedThrowingContinuation { continuation in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: executable)
            process.arguments = arguments
            if let currentDirectory {
                process.currentDirectoryURL = currentDirectory
            }
            if let environment {
                var merged = ProcessInfo.processInfo.environment
                for (k, v) in environment {
                    merged[k] = v
                }
                process.environment = merged
            }

            let outPipe = Pipe()
            let errPipe = Pipe()
            process.standardOutput = outPipe
            process.standardError = errPipe

            let outBuffer = DataAccumulator()
            let errBuffer = DataAccumulator()

            outPipe.fileHandleForReading.readabilityHandler = { handle in
                let chunk = handle.availableData
                if !chunk.isEmpty {
                    outBuffer.append(chunk)
                }
            }
            errPipe.fileHandleForReading.readabilityHandler = { handle in
                let chunk = handle.availableData
                if !chunk.isEmpty {
                    errBuffer.append(chunk)
                }
            }

            process.terminationHandler = { proc in
                outPipe.fileHandleForReading.readabilityHandler = nil
                errPipe.fileHandleForReading.readabilityHandler = nil
                let remOut = outPipe.fileHandleForReading.readDataToEndOfFile()
                let remErr = errPipe.fileHandleForReading.readDataToEndOfFile()
                if !remOut.isEmpty { outBuffer.append(remOut) }
                if !remErr.isEmpty { errBuffer.append(remErr) }

                let stdout = String(data: outBuffer.snapshot(), encoding: .utf8) ?? ""
                let stderr = String(data: errBuffer.snapshot(), encoding: .utf8) ?? ""
                continuation.resume(returning: CommandResult(
                    exitCode: proc.terminationStatus,
                    stdout: stdout,
                    stderr: stderr
                ))
            }

            do {
                try process.run()
            } catch {
                outPipe.fileHandleForReading.readabilityHandler = nil
                errPipe.fileHandleForReading.readabilityHandler = nil
                continuation.resume(throwing: error)
            }
        }
    }

    static func spawnDaemon(
        executable: String,
        arguments: [String],
        environment: [String: String]? = nil,
        logFile: URL? = nil
    ) throws -> Process {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        if let environment {
            var merged = ProcessInfo.processInfo.environment
            for (k, v) in environment {
                merged[k] = v
            }
            process.environment = merged
        }
        process.standardInput = FileHandle.nullDevice

        if let logFile {
            let fm = FileManager.default
            if !fm.fileExists(atPath: logFile.path) {
                try? fm.createDirectory(at: logFile.deletingLastPathComponent(), withIntermediateDirectories: true)
                fm.createFile(atPath: logFile.path, contents: Data())
            }
            if let handle = try? FileHandle(forWritingTo: logFile) {
                _ = try? handle.seekToEnd()
                process.standardOutput = handle
                process.standardError = handle
            }
        } else {
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
        }

        try process.run()
        return process
    }

    static func readPID(from file: URL) -> pid_t? {
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let value = Int32(trimmed), value > 1 else { return nil }
        return pid_t(value)
    }

    static func isProcessRunning(pid: pid_t) -> Bool {
        guard pid > 1 else { return false }
        return Darwin.kill(pid, 0) == 0
    }

    static func terminatePID(_ pid: pid_t, waitTimeoutSeconds: Double = 3.0) async {
        guard isProcessRunning(pid: pid) else { return }
        _ = Darwin.kill(pid, SIGTERM)
        let deadline = Date().addingTimeInterval(waitTimeoutSeconds)
        while Date() < deadline {
            if !isProcessRunning(pid: pid) { return }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        if isProcessRunning(pid: pid) {
            _ = Darwin.kill(pid, SIGKILL)
        }
    }

    static func terminatePIDSync(_ pid: pid_t) {
        guard isProcessRunning(pid: pid) else { return }
        _ = Darwin.kill(pid, SIGTERM)
        for _ in 0..<20 {
            if !isProcessRunning(pid: pid) { return }
            usleep(100_000)
        }
        if isProcessRunning(pid: pid) {
            _ = Darwin.kill(pid, SIGKILL)
        }
    }

    static func isPortInUse(_ port: Int) -> Bool {
        guard port > 0 && port <= 65535 else { return false }
        let sock = socket(AF_INET, SOCK_STREAM, 0)
        guard sock >= 0 else { return false }
        defer { close(sock) }

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = in_port_t(UInt16(port).bigEndian)
        addr.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))

        let result = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(sock, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        return result == 0
    }

    static var machineArchitecture: String {
        #if arch(arm64)
        return "aarch64"
        #else
        return "x86_64"
        #endif
    }
}

private final class DataAccumulator: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()

    func append(_ chunk: Data) {
        lock.lock()
        data.append(chunk)
        lock.unlock()
    }

    func snapshot() -> Data {
        lock.lock()
        let copy = data
        lock.unlock()
        return copy
    }
}
