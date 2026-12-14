//
// PythonRunnerPlugin.swift
// PythonRunner
//
// IsiX DICOM Viewer plugin that runs a bundled Python script and shows an alert.
//
// Thales Matheus Mendonca Santos - January 2026
//

import Cocoa
import UniformTypeIdentifiers
import IsiXPluginKit

/// The plugin's entry class. Config/Info.plist names it in `NSPrincipalClass`
/// as `PythonRunner.PythonRunnerPlugin`; IsiX creates it with `init()` and
/// calls `activate(with:)` once, on the main actor.
public final class PythonRunnerPlugin: IsiXPlugin {
    /// Command identifiers: IsiX tells commands apart by them, never by their titles.
    private enum Command {
        static let runScript = "run-python-script"
        static let viewerScript = "run-python-on-viewer"
        static let preferences = "preferences"
    }

    private var context: IsiXPluginContext?
    /// Kept for the plugin's lifetime so the window and its outlets stay alive;
    /// reopening Preferences brings the same window forward.
    private var preferencesController: PreferencesWindowController?
    /// The script run in progress, if any: only one runs at a time.
    private var runningTask: IsiXTask?

    public init() {}

    public func activate(with context: IsiXPluginContext) throws {
        self.context = context
        try context.register(IsiXCommand(id: Command.runScript, title: "Run Python Script")) { [weak self] _ in
            self?.startRunFlow()
        }
        try context.register(IsiXCommand(id: Command.viewerScript, title: "Run Python on Viewer…",
                                         placement: .imageFilters, requirement: .viewer)) { [weak self] invocation in
            guard let viewer = invocation.viewer else { throw BridgeError("Open an image viewer first.") }
            self?.startRunFlow(viewer: viewer)
        }
        try context.register(IsiXCommand(id: Command.preferences, title: "Python Runner Preferences…")) { [weak self] _ in
            self?.showPreferences()
        }
        NSLog("PythonRunnerPlugin loaded and ready.")
    }

    public func deactivate() {
        runningTask?.cancel()
        runningTask = nil
        preferencesController?.close()
        preferencesController = nil
        context = nil
    }

    private func startRunFlow(viewer: IsiXViewer? = nil) {
        // One run at a time: offer to stop the one in progress instead of starting another.
        if let runningTask, !runningTask.isFinished {
            offerToStop(runningTask)
            return
        }

        guard let context else { return }
        do {
            let script: URL
            let bridge: ViewerBridge?
            if let viewer {
                let panel = NSOpenPanel()
                panel.allowedContentTypes = [.pythonScript]
                panel.prompt = "Run Script"
                panel.message = "Choose a trusted Python script. It runs with your account’s permissions and receives pixels, DICOM attributes and ROIs. Data may identify patients."
                let phase = NSButton(checkboxWithTitle: "All slices of the current phase", target: nil, action: nil)
                let files = NSButton(checkboxWithTitle: "Include full DICOM files (may contain other frames and patient data)", target: nil, action: nil)
                let options = NSStackView(views: [phase, files])
                options.orientation = .vertical
                options.alignment = .leading
                options.setFrameSize(options.fittingSize)
                panel.accessoryView = options
                panel.isAccessoryViewDisclosed = true
                guard panel.runModal() == .OK, let file = panel.url else { return }
                guard let helper = context.bundle.url(forResource: "isix", withExtension: "py", subdirectory: "python_script") else {
                    throw BridgeError("Missing python_script/isix.py.")
                }
                script = file
                bridge = ViewerBridge(viewerID: viewer.id, series: try viewer.series(), wholePhase: phase.state == .on,
                                      includeFiles: files.state == .on, helper: helper)
            } else {
                guard let bundled = resolveScriptURL() else { throw BridgeError("Missing python_script/main.py.") }
                script = bundled
                bridge = nil
            }
            runningTask = try context.startTask(named: "Run Python Script") { [weak self] progress in
                let message: String
                do {
                    let python = try Self.interpreter()
                    guard !progress.isCancelled else { throw CancellationError() }
                    if let bridge {
                        message = try await bridge.run(context: context, progress: progress, script: script, python: python)
                    } else {
                        message = try await Self.message(Self.execute(python, ["-B", script.path], progress: progress))
                    }
                } catch is CancellationError {
                    message = "The Python script was stopped."
                } catch {
                    message = error.localizedDescription
                }
                await MainActor.run { [weak self] in
                    guard let self, self.context === context else { return }
                    self.runningTask = nil
                    self.presentAlert(title: "Python Runner", message: String(message.prefix(4000)))
                }
            }
        } catch {
            presentAlert(title: "Python Runner", message: error.localizedDescription)
        }
    }

    /// Tells the user a script is running and lets them stop it.
    private func offerToStop(_ task: IsiXTask) {
        let alert = NSAlert()
        alert.messageText = "Python Runner"
        alert.informativeText = "A Python script is already running. Stop it?"
        alert.addButton(withTitle: "Keep Running")
        alert.addButton(withTitle: "Stop Script")
        if alert.runModal() == .alertSecondButtonReturn, !task.isFinished {
            Self.logToConsole("Stopping the running script")
            task.cancel()
        }
    }

    private func showPreferences() {
        Self.logToConsole("Opening Preferences window")

        // Load the PreferencesWindowController from the XIB once, and keep it.
        let controller = preferencesController ?? PreferencesWindowController(windowNibName: "PreferencesWindow")
        preferencesController = controller

        // Show and bring to front
        controller.showWindow(nil)
        controller.window?.makeKeyAndOrderFront(nil)
    }

    private nonisolated static func interpreter() throws -> URL {
        let settings = VenvSettings.shared
        if settings.autoActivateVenv, let path = settings.selectedVenvPath, VenvManager().validateVenv(at: path) {
            return URL(fileURLWithPath: "\(path)/bin/python3")
        }
        guard let python = PythonLocator.findPython3(runner: ProcessRunner(logLabel: nil)) else {
            throw BridgeError(PythonLocator.notFoundMessage)
        }
        return python
    }

    nonisolated static func execute(_ python: URL, _ arguments: [String],
                                    progress: IsiXTaskProgress) async -> ProcessExecutionResult {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let result = ProcessRunner(logLabel: nil).run(executableURL: python, arguments: arguments,
                    timeout: nil, isCancelled: { progress.isCancelled })
                continuation.resume(returning: result)
            }
        }
    }

    nonisolated static func message(_ result: ProcessExecutionResult) throws -> String {
        if result.stopReason != nil { throw CancellationError() }
        if let error = result.launchError { throw BridgeError(error) }
        guard result.terminationStatus == 0 else {
            throw BridgeError("Python exited with status \(result.terminationStatus).\n" + result.combinedOutput)
        }
        let output = String(decoding: result.stdout, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return output.isEmpty ? "Script completed successfully." : output
    }

    private func resolveScriptURL() -> URL? {
        // Prefer the python_script directory when present inside the bundle.
        let bundle = context?.bundle ?? Bundle(for: PythonRunnerPlugin.self)
        if let url = bundle.url(forResource: "main", withExtension: "py", subdirectory: "python_script") {
            return url
        }
        return bundle.url(forResource: "main", withExtension: "py")
    }

    private func presentAlert(title: String, message: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.alertStyle = .informational

        alert.runModal()
    }

    private nonisolated static func logToConsole(_ message: String) {
        // Avoid logging empty lines.
        let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        NSLog("[PythonRunner] %@", trimmed)
    }
}
