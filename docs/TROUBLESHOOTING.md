# Troubleshooting

## The commands are not in the Plugins menu

- IsiX loads plugins when it starts: quit and start it again after installing.
- Check the bundle: `python3 script/verify_bundle.py <Python-Runner-IsiX-Plugin.isixplugin>`
  reports anything IsiX would refuse (API version, architecture, entry class,
  signature).
- The Plugins window of IsiX shows the plugin's state (*Incompatible*,
  *Blocked*, *Load failed*) and the reason.
- A bundle changed after it was signed is refused: rebuild or re-sign it, never
  edit files inside an installed bundle.
- A bundle downloaded from another Mac must be signed with a Developer ID and
  notarized (`script/release.sh --sign … --notary-profile …`).
- The Mac App Store edition of IsiX loads no plugins.

## "Python 3 was not found"

Install Python 3 from python.org or with Homebrew (`brew install python`). The
plugin looks in `/opt/homebrew/bin`, `/usr/local/bin`, the python.org framework
and, when Xcode or the Command Line Tools are installed, `/usr/bin`. A Python
elsewhere (pyenv, conda) can be used through a venv created with it: select
that venv in Preferences and turn on *Auto-activate*.

## The script fails

The alert shows its stdout, stderr and exit status. Common causes:

- `ModuleNotFoundError`: install the package into the selected venv
  (Preferences › Install Packages), and check that *Auto-activate* is on.
- A relative path: the working directory is the application's, usually `/`.
- Script output is shown in the alert and is excluded from the plugin log.
  For viewer scripts use **Run Python on Viewer…** so that `import isix` resolves.

## The script does not finish

Choose **Run Python Script** again and **Stop Script**. A script that waits for
keyboard input (`input()`) never gets any: nothing is typed into it.

## Preferences

- "Invalid Virtual Environment": the folder must contain a working
  `bin/python3`. Choose the venv's folder itself, not its `bin`.
- Package installation fails: the alert shows pip's output. A venv created
  `--without-pip` needs `python3 -m ensurepip` first.
