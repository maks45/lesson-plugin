# lessons.koplugin

KOReader plugin that adds interactive lessons to EPUB books.

## What it does

- Reads lesson data from `OEBPS/lessons/` inside an EPUB.
- Reveals task links in chapters and intercepts the `lessons:` link scheme.
- Renders single-choice, multiple-choice, and matching tasks from native JSON
  task documents.
- Supports reusable JSON content components and per-book task/Statistics style
  overrides.
- Tracks per-book passed and failed counts and timestamps in the DocSettings
  sidecar.
- Tracks daily pass/fail outcomes and shows weekly statistics from the Lessons
  menu.
- Adds a Lessons menu with a task list, Statistics page, repeat-most-failed/
  passed actions, progress reset, and a per-book lesson-link visibility toggle.
- Uses optional `statistics.json` and `styles.json` book configuration, with
  bundled defaults.
- Supports `lessons:statistics` links in book chapters to open that book's
  Statistics page.
- Preserves chapter XHTML, the chapter stylesheet, and `.ilb-btn` visibility
  behavior.

## Format

Full spec in [FORMAT.md](FORMAT.md).

## Structure

```
lessons.koplugin/
├── _meta.lua
├── main.lua
└── lib/
    ├── default_statistics.json # bundled native Statistics sections
    ├── default_styles.json     # bundled widget style defaults
    ├── lessonsformat.lua       # JSON parsing and schema validation
    ├── progress.lua            # per-book passed/failed and daily storage
    ├── statisticswidget.lua    # native weekly Statistics UI
    └── taskwidget.lua          # native task UI

installer/
├── README.md
├── install-macos.sh
├── install-linux.sh
├── install-windows.ps1
├── install-windows.cmd
├── package.sh
└── tests/
    └── smoke.sh

examples/
├── validate_book.py
├── build_sample.py
└── sample/
    ├── container.xml
    ├── content.opf
    ├── manifest.json
    ├── metadata.json
    ├── messages.json
    ├── nav.xhtml
    ├── style.css
    ├── chapters/
    │   ├── c001.xhtml
    │   └── c002.xhtml
    ├── lessons/
    │   ├── statistics.json
    │   ├── styles.json
    │   └── strings.json
    ├── media/
    │   └── cover.jpg
    └── tasks/
        ├── t004.json  # multiple choice
        ├── t006.json  # single choice
        └── t008.json  # matching
```

## Install

The console installers are the primary installation method and require no
Python. Download the script for your platform from the
[latest release](https://github.com/maks45/lesson-plugin/releases/latest):

- macOS: [install-macos.sh](https://github.com/maks45/lesson-plugin/releases/latest/download/install-macos.sh)
- Linux: [install-linux.sh](https://github.com/maks45/lesson-plugin/releases/latest/download/install-linux.sh)
- Windows: [install-windows.cmd](https://github.com/maks45/lesson-plugin/releases/latest/download/install-windows.cmd) or [install-windows.ps1](https://github.com/maks45/lesson-plugin/releases/latest/download/install-windows.ps1)

Run the script:

```sh
# macOS
bash ~/Downloads/install-macos.sh

# Linux
bash ~/Downloads/install-linux.sh
```

On Windows, double-click `install-windows.cmd`, or run:

```powershell
powershell -ExecutionPolicy Bypass -File .\install-windows.ps1
```

Connect and mount the device first. The installer lists the mounted devices,
asks you to choose one, finds KOReader installations on it, and asks you to
choose one when more than one is found. It then confirms the destination and
installs `lessons.koplugin/` into `koreader/plugins/lessons.koplugin/`.

If KOReader is not found on the selected device, the installer prints:

> KOReader is not found on this device.

Install KOReader first from
[https://github.com/koreader/koreader](https://github.com/koreader/koreader),
then run the installer again.

An existing `lessons.koplugin` installation is kept unless you confirm
replacement or pass `--force` (`-Force` on Windows). The installer never runs
`sudo` and never ejects the device automatically. After installation, safely
eject or unmount the device before disconnecting it.

As a manual fallback, copy `lessons.koplugin/` to `koreader/plugins/`. Open an
EPUB with lesson files under `OEBPS/lessons/`, then use the Lessons entry in
KOReader's main menu.

See `installer/README.md` for download, run, option, and troubleshooting
details.

## Releases and downloads

Every `vMAJOR.MINOR.PATCH` tag creates a GitHub release automatically. Download
`lessons-plugin-<version>.zip`, extract it, and run the installer for the current
OS, following the interactive prompts. The payload archives
`lessons.koplugin.tar.gz` (POSIX) and `lessons.koplugin.zip` (Windows) are only
needed for standalone installer auto-download.

The latest release is always available at
<https://github.com/maks45/lesson-plugin/releases/latest>.

Keep the manual installation instructions as a fallback. Do not describe
PyInstaller, Tkinter, `.app`, or `.exe` builds.

## Example

`examples/sample.epub` is a ready-to-use EPUB with three JSON tasks. Rebuild it
after editing `examples/sample/` with `python3 examples/build_sample.py`.
Validate an EPUB against the plugin's reader contract with
`python3 examples/validate_book.py path/to/book.epub`.

## License

This project is licensed under the [Apache License 2.0](LICENSE). See
[Apache License 2.0](https://www.apache.org/licenses/LICENSE-2.0) for the
full license text.
