//
// ProcessRunner.swift
// PythonRunner
//
// Runs an external process and captures its output. Shared by the plugin and
// VenvManager, and behind a protocol so VenvManager can be tested with a fake.
//
// Thales Matheus Mendonca Santos - November 2026
//

import Foundation
import Synchronization

/// What a process left behind when it ended, or why it could not be launched.
struct ProcessExecutionResult: Sendable {
    let terminationStatus: Int32
    let stdout: Data
    let stderr: Data
    /// The reason the process could not be launched; nil if it ran.
    let launchError: String?
    /// Why the runner stopped the process before it ended by itself; nil if it did not.
    var stopReason: StopReason? = nil

    enum StopReason: Sendable {
        case timedOut
        case cancelled
    }

    /// stdout followed by stderr, as text, trimmed.
    var combinedOutput: String {
        String(decoding: stdout + stderr, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Something that runs a process to completion and returns what it printed.
protocol ProcessRunning: Sendable {
    /// Runs the process until it ends. It is terminated if it runs longer than
    /// `timeout` seconds, or as soon as `isCancelled` returns true.
    func run(executableURL: URL, arguments: [String], timeout: TimeInterval?,
             isCancelled: @escaping @Sendable () -> Bool) -> ProcessExecutionResult
}

extension ProcessRunning {
    /// Runs a short process: one that should answer within `timeout` seconds.
    func run(executableURL: URL, arguments: [String], timeout: TimeInterval? = 30) -> ProcessExecutionResult {
        run(executableURL: executableURL, arguments: arguments, timeout: timeout, isCancelled: { false })
    }
}

/// Runs processes with `Process`, blocking the calling thread until they end.
/// Call it off the main thread.
struct ProcessRunner: ProcessRunning {
    /// The prefix of the log lines the process's output is copied to.
    let logLabel: String?

    /// How long a process asked to terminate gets before it is killed, and how
    /// long its output is awaited once it ended.
    private static let terminationGrace: TimeInterval = 5

    func run(executableURL: URL, arguments: [String], timeout: TimeInterval?,
             isCancelled: @escaping @Sendable () -> Bool) -> ProcessExecutionResult {
        let process = Process()
        process.executableURL = executableURL
        process.arguments = arguments

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe
        let exited = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in exited.signal() }

        do {
            try process.run()
        } catch {
            return ProcessExecutionResult(terminationStatus: -1, stdout: Data(), stderr: Data(),
                                          launchError: error.localizedDescription)
        }

        // Each pipe is drained by one reader until end of file, so each buffer
        // has a single writer, and it is read only after that reader finished.
        let readers = DispatchGroup()
        let stdout = drain(stdoutPipe.fileHandleForReading, in: readers)
        let stderr = drain(stderrPipe.fileHandleForReading, in: readers)

        // Wait for the process, checking for cancellation and the deadline.
        let deadline = timeout.map { Date().addingTimeInterval($0) }
        var stopReason: ProcessExecutionResult.StopReason?
        var killDeadline = Date.distantFuture
        while exited.wait(timeout: .now() + 0.2) == .timedOut {
            if stopReason == nil {
                if isCancelled() {
                    stopReason = .cancelled
                } else if let deadline, Date() >= deadline {
                    stopReason = .timedOut
                }
                if stopReason != nil {
                    process.terminate()
                    killDeadline = Date().addingTimeInterval(Self.terminationGrace)
                }
            } else if Date() >= killDeadline {
                kill(process.processIdentifier, SIGKILL)
                killDeadline = .distantFuture
            }
        }
        // The pipes reach end of file when the process exits, unless a child it
        // started still holds them: do not wait for that child. The buffers are
        // locked, so reading them while a reader still runs is safe.
        _ = readers.wait(timeout: .now() + Self.terminationGrace)

        return ProcessExecutionResult(terminationStatus: process.terminationStatus,
                                      stdout: stdout.data, stderr: stderr.data, launchError: nil,
                                      stopReason: stopReason)
    }

    /// Reads `handle` on a background queue until end of file, logging each chunk.
    private func drain(_ handle: FileHandle, in group: DispatchGroup) -> OutputBuffer {
        let buffer = OutputBuffer(limit: logLabel == nil ? 1024 * 1024 : Int.max)
        let label = logLabel
        DispatchQueue.global(qos: .utility).async(group: group) {
            while true {
                let chunk = handle.availableData
                if chunk.isEmpty { break }
                buffer.append(chunk)
                if let label {
                    let text = String(decoding: chunk, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !text.isEmpty { NSLog("[%@] %@", label, text) }
                }
            }
        }
        return buffer
    }
}

/// Output collected from one pipe; every access goes through a lock.
private final class OutputBuffer: Sendable {
    private let storage = Mutex(Data())

    private let limit: Int

    init(limit: Int) { self.limit = limit }

    func append(_ chunk: Data) {
        storage.withLock { $0.append(chunk.prefix(limit - $0.count)) }
    }

    var data: Data { storage.withLock { $0 } }
}
