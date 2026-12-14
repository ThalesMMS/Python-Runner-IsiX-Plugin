# Architecture

The plugin is a `.isixplugin` bundle of IsiX plugin API version 1: a Mach-O
bundle written in Swift 6 that links `IsiXPluginKit` from the application (it
carries no copy). `Config/Info.plist` names the entry class in
`NSPrincipalClass` as `PythonRunner.PythonRunnerPlugin` and declares
`IsiXPluginAPIVersion` 1 with viewer.read, viewer.write, roi and database.read.

## Bundle

```
Python-Runner-IsiX-Plugin.isixplugin/Contents/
├── Info.plist
├── MacOS/Python-Runner-IsiX-Plugin
├── Resources/
│   ├── PreferencesWindow.nib
│   ├── python_script/            # main.py, isix.py, requirements.txt, copied as a folder
│   └── IsiXPluginKitSDK.json     # which SDK the plugin was built against
└── _CodeSignature/
```

## Code

| File | Role |
| --- | --- |
| `PythonRunnerPlugin.swift` | Adopts `IsiXPlugin`. `activate(with:)` registers the commands `run-python-script`, `run-python-on-viewer` and `preferences` (identified by id; titles are only shown). Runs the script as an IsiX task, one at a time, and shows the result in an alert. `deactivate()` stops a running script and closes Preferences. |
| `ProcessRunner.swift` | Runs a process and returns its status, stdout and stderr. Each pipe is drained by a single reader until end of file, into a locked buffer, so output is never raced or lost. Stops the process on a timeout or when asked (SIGTERM, then SIGKILL after 5 s). Behind the `ProcessRunning` protocol so `VenvManager` can be tested with a fake. |
| `PythonLocator.swift` | Finds Python 3 in its usual locations instead of `PATH`; skips `/usr/bin/python3` when no developer tools are installed, since it is then only a stub that asks to install them. |
| `VenvManager.swift` | Creates (`python3 -m venv`), validates, installs into (`python3 -m pip install -r`) and lists (`python3 -m pip list`) virtual environments. |
| `VenvSettings.swift` | The selected venv and *Auto-activate*, stored in the plugin's own defaults domain (its bundle identifier). |
| `PreferencesWindowController.swift` | The Preferences window (`PreferencesWindow.xib`); the plugin keeps one instance for its lifetime. Long operations run off the main thread with the buttons disabled. |

## Viewer exchange

`ViewerBridge.swift` snapshots the selected phase one image at a time, writes local files and starts
`python_script/isix.py`. The helper imports the chosen script with a per-run `isix` module.
`ViewerResults.swift` checks returned binary sizes, indices, coordinates and values before updating IsiX.
See [the Python API](VIEWER.md) for the supported operations.

## Running a script

1. **Run Python Script**: if a run is in progress, the plugin offers to stop it
   and starts nothing.
2. Otherwise it starts an IsiX task. The task runs the blocking work on a
   thread of its own: choose the interpreter (the venv's if configured,
   valid and *Auto-activate* is on, else the one `PythonLocator` finds), then
   run `main.py` with no timeout until it ends or the task is cancelled.
3. Back on the main actor, the alert shows stdout on success, stdout and
   stderr (or the exit status) on failure, or that the script was stopped.

Quick checks (`--version`, `pip list`, `xcode-select -p`) time out after 30 s;
scripts, venv creation and `pip install` have no timeout but can be stopped.

## Build

`PythonRunner.xcodeproj` has one target and one scheme; its settings are in
`Config/PythonRunner.xcconfig` and `Config/SDK.xcconfig`. The first build phase
checks the SDK (`script/sdk.py`); `script/build.sh` then checks the bundle the
way IsiX does (`script/verify_bundle.py`). Swift 6 with complete concurrency
checking; macOS 15; Release builds arm64 and x86_64.
