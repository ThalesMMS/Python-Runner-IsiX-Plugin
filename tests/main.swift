//
// tests/main.swift
// PythonRunner
//
// Checks of the plugin's code that runs without IsiX: script/test.sh compiles
// this file with the sources it names and runs it. Exits 1 if a check fails.
//

import Foundation

nonisolated(unsafe) var failures = 0

func check(_ condition: Bool, _ what: String, file: StaticString = #file, line: UInt = #line) {
    if condition {
        print("ok    \(what)")
    } else {
        failures += 1
        print("FAIL  \(what) (\(file):\(line))")
    }
}

let runner = ProcessRunner(logLabel: "test")
let shell = URL(fileURLWithPath: "/bin/sh")

// Large output on both streams at once is captured whole.
do {
    let lines = 20_000
    let script = "i=0; while [ $i -lt \(lines) ]; do echo out$i; echo err$i >&2; i=$((i+1)); done"
    let result = runner.run(executableURL: shell, arguments: ["-c", script])
    let out = String(decoding: result.stdout, as: UTF8.self).split(separator: "\n")
    let err = String(decoding: result.stderr, as: UTF8.self).split(separator: "\n")
    check(result.terminationStatus == 0, "status 0")
    check(out.count == lines && out.first == "out0" && out.last == "out\(lines - 1)", "stdout captured whole and in order")
    check(err.count == lines && err.first == "err0" && err.last == "err\(lines - 1)", "stderr captured whole and in order")
}

// A failing process reports its status and output.
do {
    let result = runner.run(executableURL: shell, arguments: ["-c", "echo boom >&2; exit 3"])
    check(result.terminationStatus == 3, "non-zero status reported")
    check(result.combinedOutput == "boom", "combined output trimmed")
    check(result.launchError == nil, "no launch error when the process ran")
}

// A process that cannot be launched reports why.
do {
    let result = runner.run(executableURL: URL(fileURLWithPath: "/nonexistent/python3"), arguments: [])
    check(result.launchError != nil, "launch error reported")
}

// A process that outlives its timeout is stopped.
do {
    let start = Date()
    let result = runner.run(executableURL: shell, arguments: ["-c", "echo started; sleep 30"], timeout: 1)
    check(result.stopReason == .timedOut, "timed-out process reported as such")
    check(Date().timeIntervalSince(start) < 10, "timed-out process stopped promptly")
    check(String(decoding: result.stdout, as: UTF8.self) == "started\n", "output before the timeout kept")
}

// A cancelled process is stopped, and one that ignores SIGTERM is killed.
do {
    let start = Date()
    let result = runner.run(executableURL: shell, arguments: ["-c", "trap '' TERM; sleep 30"], timeout: nil,
                            isCancelled: { Date().timeIntervalSince(start) > 0.5 })
    check(result.stopReason == .cancelled, "cancelled process reported as such")
    check(Date().timeIntervalSince(start) < 15, "process ignoring SIGTERM killed after the grace period")
}

// VenvManager takes an injected runner.
do {
    final class FakeRunner: ProcessRunning, @unchecked Sendable {
        var calls: [[String]] = []
        func run(executableURL: URL, arguments: [String], timeout: TimeInterval?,
                 isCancelled: @escaping @Sendable () -> Bool) -> ProcessExecutionResult {
            calls.append([executableURL.path] + arguments)
            return ProcessExecutionResult(terminationStatus: 0, stdout: Data("pkg==1.0\n".utf8), stderr: Data(), launchError: nil)
        }
    }
    let venv = FileManager.default.temporaryDirectory.appendingPathComponent("pythonrunner-test-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: venv.appendingPathComponent("bin"), withIntermediateDirectories: true)
    FileManager.default.createFile(atPath: venv.appendingPathComponent("bin/python3").path, contents: Data())
    defer { try? FileManager.default.removeItem(at: venv) }

    let fake = FakeRunner()
    let packages = VenvManager(runner: fake).listPackages(venvPath: venv.path)
    check(packages == ["pkg==1.0"], "packages listed through the injected runner")
    check(fake.calls.count == 2, "validation and listing went through the injected runner")
    check(fake.calls.last == [venv.path + "/bin/python3", "-m", "pip", "list", "--format=freeze"],
          "pip runs as a module of the venv's interpreter")
}

// PythonLocator skips missing interpreters and finds a working one.
do {
    let found = PythonLocator.findPython3(in: ["/nonexistent/python3", "/bin/sh"], runner: runner)
    check(found?.path == "/bin/sh", "first working candidate chosen, missing one skipped")
    check(PythonLocator.findPython3(in: ["/nonexistent/python3"], runner: runner) == nil, "nil when no candidate exists")
    if let python = PythonLocator.findPython3(runner: runner) {
        print("info  Python 3 on this Mac: \(python.path)")
    }
}

// The bundled script runs with the interpreter found and prints its message.
do {
    let script = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("python_script/main.py")
    if let python = PythonLocator.findPython3(runner: runner) {
        let result = runner.run(executableURL: python, arguments: [script.path], timeout: 60)
        check(result.terminationStatus == 0 && String(decoding: result.stdout, as: UTF8.self) == "Hello world!!\n",
              "python_script/main.py runs and prints Hello world!!")
    }
}

print(failures == 0 ? "All checks passed." : "\(failures) check(s) failed.")
exit(failures == 0 ? 0 : 1)
