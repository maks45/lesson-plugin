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

Copy `lessons.koplugin/` to `koreader/plugins/`. Open an EPUB with lesson files
under `OEBPS/lessons/`, then use the Lessons entry in KOReader's main menu.

## Example

`examples/sample.epub` is a ready-to-use EPUB with three JSON tasks. Rebuild it
after editing `examples/sample/` with `python3 examples/build_sample.py`.
Validate an EPUB against the plugin's reader contract with
`python3 examples/validate_book.py path/to/book.epub`.

Daily chart history starts when the plugin records daily outcomes. Earlier
per-task totals are retained, but the existing data cannot reconstruct which
past dates those outcomes occurred on.
