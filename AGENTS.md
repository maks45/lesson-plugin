# AGENTS.md

Guide for developing the **lessons.koplugin** KOReader plugin (interactive
lessons for EPUB3 books).

## Project overview

- Language: Lua (KOReader runtime, Lua 5.1/LuaJIT compatible).
- Entry point: `lessons.koplugin/main.lua` returns the plugin module.
- Plugin id: folder name `lessons.koplugin` (KOReader discovers by folder).
- Depends on KOReader modules: `docsettings`, `ui/uimanager`, `ui/widget/*`,
  `ffi/archiver`, `logger`, `gettext`.

## Structure

```
lessons-plugin/
├── lessons.koplugin/
│   ├── _meta.lua
│   ├── main.lua
│   └── lib/
│       ├── default_statistics.json
│       ├── default_styles.json
│       ├── lessonsformat.lua
│       ├── statisticswidget.lua
│       ├── taskwidget.lua
│       └── progress.lua
├── examples/
│   ├── build_sample.py
│   ├── validate_book.py
│   ├── sample.epub
│   └── sample/
│       ├── content.opf
│       ├── container.xml
│       ├── manifest.json
│       ├── metadata.json
│       ├── messages.json
│       ├── nav.xhtml
│       ├── style.css
│       ├── chapters/
│       │   ├── c001.xhtml
│       │   └── c002.xhtml
│       ├── lessons/
│       │   ├── statistics.json
│       │   ├── styles.json
│       │   └── strings.json
│       ├── media/
│       │   └── cover.jpg
│       └── tasks/
│           ├── t004.json
│           ├── t006.json
│           └── t008.json
├── FORMAT.md
└── README.md
```

## Conventions

- No comments unless requested.
- Preserve existing Lua style (4-space indent, `local` first).
- Plugin reads lesson data from `OEBPS/lessons/` inside EPUB3 archives.
- Supported link scheme: `lessons:task?id=<id>`.
- Progress stored per-book via DocSettings sidecar (`lessons_passed`,
  `lessons_failed`).
- Lesson links visibility toggle stored per-book (`lessons_show_links`).

## Task tracking

- Create a Markdown file for every new task in `tasks/`, using a short task name as the filename, such as `tasks/weekly-lesson-statistics.md`.
- Put a `Status` field near the top of each task file. Use `TODO`, `IN_PROGRESS`, `DONE`, or `CANCELLED` and update it as the task progresses.
- When a task is completed or cancelled, set its status to `DONE` or `CANCELLED` in that same file. Keep the file rather than deleting it.
- The `tasks/` directory is ignored by Git; task files are local planning records and are not staged with project files.

## Verification

```bash
for f in lessons.koplugin/main.lua lessons.koplugin/lib/*.lua; do luac -p "$f" && echo "OK: $f"; done
```

End-to-end: copy `lessons.koplugin/` to `koreader/plugins/`, open
`examples/sample.epub` in KOReader.

- After implementing a task, if a KOReader device is available and connected, deploy the updated `lessons.koplugin/` and relevant example EPUB to the device and perform end-to-end verification. If no device is available or connected, state that and run the available checks instead.
- After each deployment to a mounted device, verify the copied files, then safely eject/unmount the device before finishing.

## Notes

- Plugin is published separately; keep it self-contained.
- Do not commit generated `.epub` outputs.
