# Python-Runner-IsiX-Plugin

Run Python scripts against an open 2D viewer in IsiX DICOM Viewer. Read image
pixels, DICOM attributes and ROI measurements, then open a derived series or
add new ROIs. The native Swift plugin uses IsiXPluginKit API 1.

## Run a viewer script

1. Install the [signed release](https://github.com/ThalesMMS/Python-Runner-IsiX-Plugin/releases/tag/v2.1.0) from the IsiX plugin catalog or build from source below.
2. Open a study and choose **Plugins › Image Filters › Run Python on Viewer…**.
3. Select [examples/viewer_results.py](examples/viewer_results.py) or another trusted script.
   Choose the current slice or all slices of the current phase. Full DICOM file
   copies are optional. Click **Run Script**.

```python
import isix

image = isix.current
print(image.dicom.get("Modality"), image.width, image.height)
for roi in image.rois:
    print(roi["name"], roi.get("statistics"))
```

See the [Python API and examples](docs/VIEWER.md) for NumPy, pydicom, image
processing, outlines and brush masks. Only run scripts you trust. They run
with your account's permissions and can access identifiable patient data.

## Other commands

Under **Plugins › Others** you can also use the following commands.

- **Run Python Script** — runs `python_script/main.py` (bundled in the plugin)
  as an IsiX task, off the main thread, then shows an alert with what the
  script printed on stdout. If it fails, the alert shows its stdout and stderr
  and exit status. Only one run at a time: choosing the command again while a
  script runs offers to stop it.
- **Python Runner Preferences…** — picks or creates a Python virtual
  environment, installs packages into it from a `requirements.txt` (the
  bundled `python_script/requirements.txt` or another file) and lists what is
  installed. With *Auto-activate* on, scripts run with the venv's interpreter.

Without a venv, the plugin looks for Python 3 where it is usually installed
(`/opt/homebrew/bin`, `/usr/local/bin`, the python.org framework, then
`/usr/bin` when developer tools are installed), not through `PATH`, which is
minimal for an application started from the Finder. If none is found, the
alert says to install Python from python.org or Homebrew.

Release builds produce `Python-Runner-IsiX-Plugin.isixplugin`. Debug builds produce
`Python-Runner-IsiX-Plugin-dev.isixplugin`. Their settings are separate.
If upgrading from the old `PythonRunner.isixplugin` template, remove that
plugin from IsiX and reselect your virtual environment in Preferences.

## Requirements

- macOS 15 or later, Xcode 16 or later.
- IsiX DICOM Viewer 6.0.8 or later with plugin API version 1, on Apple silicon or
  Intel. The Mac App Store edition loads no plugins.
- Python 3.9 or later, from python.org or Homebrew, to run scripts.

The IsiXPluginKit SDK of IsiX DICOM Viewer 6.0.8 is in `SDK/`; nothing needs to
be downloaded to build. A plugin built against it loads in every later IsiX
release that supports plugin API version 1.

## Quick start

```bash
git clone https://github.com/ThalesMMS/Python-Runner-IsiX-Plugin.git
cd Python-Runner-IsiX-Plugin
script/build.sh --configuration Release
```

Quit IsiX DICOM Viewer, install, and start it again:

```bash
script/install.py install --configuration Release
```

Then choose **Plugins › Others › Run Python Script**: the alert shows
`Hello world!!`, printed by `python_script/main.py`.

`script/install.py` installs into `~/Library/Application Support/IsiX/Plugins/`,
checks the bundle the way IsiX does, keeps the version it replaces and can
`restore` or `uninstall` it. A release zip can also be unzipped into that folder.

## Changing the bundled script

- `python_script/` is copied into the bundle as a folder, so `main.py` can
  import other modules placed beside it.
- Put its dependencies in `python_script/requirements.txt` and install them
  from Preferences into a venv.
- Whatever `main.py` prints on stdout is the result shown; a non-zero exit
  status is shown as a failure, with stdout and stderr.
- The script gets no arguments, and its working directory is the
  application's (usually `/`): read and write files by absolute path.

`examples/` holds standalone scripts (DICOM metadata with pydicom, batch
processing of a folder, image filters with numpy/scipy) to adapt; see
[docs/EXAMPLES.md](docs/EXAMPLES.md).

## Building, checking, running

| Command | Does |
| --- | --- |
| `script/build.sh [--configuration Debug\|Release] [--arch …]` | builds `build/Products/<configuration>/<product>.isixplugin`, signs it ad hoc and checks it with `script/verify_bundle.py` |
| `script/test.sh` | compiles and runs the checks of the code that runs without IsiX (process runner, venv manager, Python discovery and viewer exchange) |
| `script/run-isolated.sh --app <IsiX development app>` | runs the IsiX development application with a private database and plugins folder, loading the Debug build |
| `script/install.py install\|restore\|uninstall\|where` | installs the plugin for the current user |
| `script/release.sh [--sign ID] [--notary-profile NAME] [--publish]` | builds the Release zip and, with `--publish`, attaches it to a GitHub Release |

Built plugins are published as GitHub Release assets, never committed. A bundle
for other Macs must be signed with a Developer ID and notarized
(`script/release.sh --sign … --notary-profile …`): macOS refuses a downloaded
bundle signed ad hoc.

For the Run action, set `ISIX_APP` to the development application path or run
`script/build_and_run.sh --app <development.app>`. It builds Debug and uses an isolated database.

The plugin's log lines start with `[PythonRunner]` or `[VenvManager]`; with
the application running, `log stream --predicate 'eventMessage CONTAINS "[PythonRunner]"'`
shows them.

## Repository layout

```
├── PythonRunner.xcodeproj           # one target, one scheme: PythonRunner
├── Config/
│   ├── PythonRunner.xcconfig        # identity, version, build settings
│   ├── SDK.xcconfig                 # where the SDK is (ISIX_SDK_DIR)
│   ├── Info.plist                   # IsiXPluginAPIVersion, NSPrincipalClass, capabilities
│   └── Exports.exp                  # exports no symbol
├── PythonRunner/
│   ├── Sources/
│   │   ├── PythonRunnerPlugin.swift         # entry class: commands, script run, alerts
│   │   ├── ViewerBridge.swift               # snapshot and apply viewer results
│   │   ├── ViewerResults.swift              # validate Python responses
│   │   ├── ProcessRunner.swift              # runs a process, captures output, timeout and stop
│   │   ├── PythonLocator.swift              # finds Python 3 without PATH
│   │   ├── VenvManager.swift                # venv creation, validation, pip install and list
│   │   ├── VenvSettings.swift               # settings in the plugin's own defaults domain
│   │   └── PreferencesWindowController.swift
│   └── Resources/PreferencesWindow.xib
├── python_script/                   # main.py, isix.py, requirements.txt
├── examples/                        # standalone example scripts
├── SDK/                             # IsiXPluginKit SDK of IsiX 6.0.8
├── script/                          # build, test, install, run, release
├── tests/                           # checks run by script/test.sh
└── docs/                            # architecture, examples, troubleshooting
```

More: [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md),
[docs/TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md). Rules for contributors and
agents are in [AGENTS.md](AGENTS.md).

## License

Copyright © 2025–2026 Thales Matheus Mendonça Santos.

Python Runner is free software: you can redistribute it and/or modify it under the terms of the GNU Lesser General
Public License as published by the Free Software Foundation, version 3 of the License (LGPL-3.0-only). It is
distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of
MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. The notice is in [`LICENSE`](LICENSE), the text of the licence
in [`COPYING.LESSER`](COPYING.LESSER) and the text of the GNU General Public License, which it incorporates, in
[`COPYING`](COPYING). Revisions published before 2026-12-07 were under the GNU General Public License, version 3 or
later, and those before 2026-11-25 under the MIT licence.

The SDK in `SDK/` is part of IsiX DICOM Viewer and keeps
its own license (LGPL 3, `SDK/COPYING.LESSER`); the plugin links the
IsiXPluginKit inside the application and carries no copy of it.
