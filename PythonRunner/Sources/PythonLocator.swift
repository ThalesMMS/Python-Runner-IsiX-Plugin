//
// PythonLocator.swift
// PythonRunner
//
// Finds a Python 3 interpreter without relying on PATH. Applications started
// from the Finder or the Dock get a minimal PATH (/usr/bin:/bin:/usr/sbin:/sbin),
// so `/usr/bin/env python3` misses Homebrew and python.org installations and
// can hit the Command Line Tools stub instead.
//
// Thales Matheus Mendonca Santos - November 2026
//

import Foundation

enum PythonLocator {
    /// Where Python 3 is usually installed, in order of preference.
    static let knownLocations = [
        "/opt/homebrew/bin/python3",                                         // Homebrew, Apple silicon
        "/usr/local/bin/python3",                                            // Homebrew (Intel), python.org links
        "/Library/Frameworks/Python.framework/Versions/Current/bin/python3",  // python.org installer
        "/usr/bin/python3",                                                  // Xcode or Command Line Tools
    ]

    /// Shown when no interpreter is found.
    static let notFoundMessage = "Python 3 was not found. Install it from python.org or with Homebrew (brew install python), then try again."

    /// The first location that holds a working Python 3, or nil.
    /// Runs processes: call it off the main thread.
    static func findPython3(in locations: [String] = knownLocations, runner: any ProcessRunning) -> URL? {
        for path in locations where FileManager.default.isExecutableFile(atPath: path) {
            // /usr/bin/python3 is a stub that asks to install the Command Line
            // Tools when no developer tools are installed: do not run it then.
            if path == "/usr/bin/python3", !developerToolsInstalled(runner: runner) { continue }
            let url = URL(fileURLWithPath: path)
            if runner.run(executableURL: url, arguments: ["--version"]).terminationStatus == 0 {
                return url
            }
        }
        return nil
    }

    /// Whether Xcode or the Command Line Tools are installed; `xcode-select -p`
    /// fails, without asking anything, when neither is.
    private static func developerToolsInstalled(runner: any ProcessRunning) -> Bool {
        runner.run(executableURL: URL(fileURLWithPath: "/usr/bin/xcode-select"), arguments: ["-p"]).terminationStatus == 0
    }
}
