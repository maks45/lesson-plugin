# Lessons Format Specification

`lessons.koplugin` reads lesson data from the fixed archive path `OEBPS/lessons/`
in an EPUB and renders interactive lesson UIs with native KOReader widgets. The
runtime looks for `OEBPS/lessons/manifest.json`; it does not locate the package
document or discover a different lessons directory. The companion
`examples/validate_book.py` checks a stricter EPUB packaging contract as well
as the files the plugin reads.

## 1. Container

- The book is an **EPUB 3** archive.
- Lesson data lives under `OEBPS/lessons/`.
- All lesson text files are UTF-8 (no BOM).
- Lesson UI resources are JSON. Chapter content remains EPUB XHTML rendered by
  KOReader.

```
book.epub
├── META-INF/container.xml
├── OEBPS/
│   ├── content.opf
│   ├── chapters/
│   │   ├── c001.xhtml
│   │   └── c002.xhtml
│   └── lessons/
│       ├── manifest.json
│       ├── statistics.json      (optional native Statistics sections)
│       ├── styles.json          (optional widget style overrides)
│       ├── metadata.json        (optional)
│       ├── messages.json        (optional)
│       ├── strings.json         (optional)
│       ├── components/          (optional reusable JSON content)
│       └── tasks/
│           ├── t004.json
│           └── ...
```

## 2. manifest.json

Structural registry. Declares chapters and tasks and their order.

```json
{
  "format": "ilb",
  "version": "3.0",
  "title": "Interactive book sample",
  "author": "Antoine de Saint-Exupéry",
  "cover": "OEBPS/images/cover.jpg",
  "retry_count": 2,
  "chapters": [
    {"id": "c001", "title": "Chapter 1", "file": "OEBPS/chapters/c001.xhtml"},
    {"id": "c002", "title": "Chapter 2", "file": "OEBPS/chapters/c002.xhtml"}
  ],
  "tasks": [
    {"id": "t004", "title": "Task 4", "type": "json_task", "file": "OEBPS/lessons/tasks/t004.json", "mandatory": false}
  ]
}
```

| Field | Required | Notes |
|---|---|---|
| `format` | yes | Always `"ilb"`. |
| `version` | yes | Must be `"3.0"`. |
| `title` | yes | Non-empty string. |
| `author`, `cover` | no | Not currently used by the plugin. |
| `retry_count` | no | Nonnegative integer fallback wrong-answer threshold. |
| `chapters` | yes | Array; validated by the helper, not consumed by the plugin. |
| `tasks` | yes | Ordered task entries with `id`, `title`, `type`, and `file`. |

Task entries:

| Field | Required | Notes |
|---|---|---|
| `id` | yes | Non-empty unique string. |
| `title` | yes | Non-empty string. |
| `type` | yes | Must be `"json_task"`. |
| `file` | yes | JSON task resource under `OEBPS/lessons/tasks/`. |
| `mandatory` | no | Boolean; prevents skipping the task. |

## 3. Chapters

Each chapter is a well-formed XHTML document with an `xmlns` namespace. Task
links use the `lessons:` scheme so the plugin can intercept them:

```html
<a href="lessons:task?id=t004" class="ilb-btn" data-task-id="t004" style="display:none">Start task 4</a>
<a href="lessons:repeat_failed" class="ilb-btn" style="display:none">Repeat failed tasks</a>
<a href="lessons:passed" class="ilb-btn" style="display:none">Repeat passed tasks</a>
<a href="lessons:statistics" class="ilb-btn" style="display:none">View lesson statistics</a>
```

- `lessons:task?id=<id>` — opens the task.
- `lessons:failed` — reopens the task with the highest failure count.
- `lessons:passed` — reopens the task with the highest pass count.
- `lessons:statistics` — opens this book's Statistics page.
- `style="display:none"` keeps controls hidden in readers without the plugin;
  the plugin reveals or hides `.ilb-btn` controls using an injected stylesheet.
  The setting is saved per book.

The Lessons menu also provides a task list, Statistics page, repeat-most-failed/
passed actions, progress reset, and the visibility toggle.

## 4. Tasks (JSON)

A task is a JSON object rendered with native widgets. It has `kind`, `content`,
`options`, and `settings`.

```json
{
  "kind": "single_choice",
  "content": [
    {"type": "text", "role": "instruction", "text": "Pick the best description"},
    {"type": "heading", "role": "question", "text": "boa constrictor"}
  ],
  "options": [
    {"id": "a", "text": "A snake that swallows prey whole", "correct": true},
    {"id": "b", "text": "A bird that flies at night", "correct": false},
    {"id": "c", "text": "A fish that lives in deserts", "correct": false}
  ],
  "settings": {
    "retry_count": 1,
    "show_correct_answers": true,
    "mandatory": false
  }
}
```

### 4.1 Task kinds

| Kind | Behaviour |
|---|---|
| `single_choice` | Exactly one option has `correct: true`; tapping verifies immediately. |
| `multiple_choice` | At least two correct options; toggle options, then press Check. |
| `matching` | Options have `match` and `side`; tap a left item, then its matching right item. |

### 4.2 Content blocks

| Type | Fields | Notes |
|---|---|---|
| `text` | `text`, optional `role` | Body/instruction/question text. |
| `heading` | `text`, optional `role` | Heading text. |
| `component` | `id` | Reusable content loaded from `components/<id>.json`. |

`role` may be `"instruction"`, `"question"`, or `"body"`.

### 4.3 Options

Choice options require `id`, `text`, and `correct`. Matching options require
`id`, `text`, `match`, and `side` (`"left"` or `"right"`). Option ids must be
non-empty and unique. Matching tasks need exactly one left and one right option
per match key.

### 4.4 Settings

| Field | Notes |
|---|---|
| `retry_count` | Nonnegative integer wrong-answer threshold; overrides the manifest value. |
| `show_correct_answers` | Reveal correct options after a wrong answer. |
| `mandatory` | Prevent skipping. When the retry threshold is reached, prompt to try again, restart the task, or repeat the chapter. |

### 4.5 Reusable components

Components are JSON files under `OEBPS/lessons/components/<id>.json`:

```json
{"content": [{"type": "text", "text": "Shared introduction"}]}
```

Task content may reference them with `{"type": "component", "id": "intro"}`.
Nested references are supported up to 10 levels. Unsafe paths, missing
references, cycles, and depth over 10 are invalid.

## 5. Retry count and pass/fail

`retry_count` controls the wrong-answer threshold for a failed try. Resolution
order: task JSON `settings.retry_count` → manifest `retry_count` → `0`. When the
value is greater than zero, a failed try is recorded when `wrong_count` reaches
`retry_count`. When it is `0`, the first wrong answer records a failed try.

- **Passed** when all answers are correct; the task id, pass count, and latest
  timestamp are stored in the book's DocSettings sidecar.
- **Failed** when the retry threshold is reached; the task id, failure count,
  and latest timestamp are stored in the sidecar.
- A mandatory task may be retried after reaching the threshold. Each later retry
  cycle that reaches the threshold records another failed try.
- Closing or dismissing a task before it passes or reaches the failure
  threshold does not record a pass or failure.

The Lessons menu can reset both passed and failed progress. Repeat actions sort
by count first, then by most recent timestamp.

## 6. Statistics page

The plugin registers a Statistics button in the KOReader Lessons menu. It opens
a native Statistics page and shows the current Monday-through-Sunday week by
default. Previous and next arrows navigate weeks; future weeks are unavailable.

### 6.1 Book-specific configuration

A book may provide `OEBPS/lessons/statistics.json`:

```json
{
  "sections": [
    "week_title",
    "legend",
    "chart",
    "week_navigation",
    "task_list"
  ]
}
```

Allowed sections are `week_title`, `legend`, `chart`, `week_navigation`, and
`task_list`. The plugin bundles an equivalent default configuration.

A book may also provide `OEBPS/lessons/styles.json`:

```json
{
  "task": {
    "content_font_size": 22,
    "heading_font_size": 28,
    "option_font_size": 22,
    "content_padding": 14,
    "spacing": 12,
    "option_padding": 12,
    "option_margin": 6,
    "border_width": 1
  },
  "statistics": {
    "title_font_size": 18,
    "body_font_size": 16,
    "small_font_size": 13,
    "content_padding": 8,
    "section_spacing": 8,
    "chart_height": 300,
    "axis_width": 100,
    "bar_width_percent": 100,
    "row_padding": 5,
    "border_width": 1,
    "legend_spacing": 8,
    "hatch_width": 4,
    "passed_pattern": "outline",
    "failed_pattern": "hatched"
  }
}
```

Style values must be within the documented ranges. `passed_pattern` must be
`"outline"` or `"solid"`; `failed_pattern` must be `"hatched"` or `"solid"`.
The plugin bundles default styles. Only supported widget properties are applied;
arbitrary CSS is not used.

### 6.2 Stored statistics

Per-task pass/fail totals remain in the DocSettings sidecar. The plugin also
stores local-date aggregates under `lessons_daily_outcomes`, with `passed` and
`failed` counts for each `YYYY-MM-DD` date. The chart counts recorded outcomes,
not unique task ids; multiple completed tries of one task count separately.

The Statistics repeat list includes only tasks with a nonzero pass or failure
count, ordered by failed count descending with manifest order as the tie-breaker.

The previous per-task format only retained each task's latest timestamp, so
older daily outcomes cannot be reconstructed. Weeks without new daily data are
shown empty rather than backfilled or estimated. Reset Progress clears both
daily aggregates and per-task totals.

## 7. strings.json

Button labels, keyed by name. The plugin currently uses `submit` for the
multiple-answer Check button and `continue` after a task:

```json
{
  "submit": "Check",
  "continue": "Continue"
}
```

The file may also wrap these keys in a `strings` object.

## 8. messages.json

User-facing messages, keyed by `id`:

```json
{
  "messages": [
    {"id": "task_failed", "type": "error", "title": "Wrong answer", "text": "Wrong answer"},
    {"id": "task_done", "type": "info", "title": "Well done", "text": "Task completed."}
  ]
}
```

The plugin looks up messages by `id` and uses `title` (or `text` when no title
is set) for task completion/failure status.

## 9. Metadata

`metadata.json` is optional. The plugin reads `native_language` and
`target_language` but does not currently use them in task rendering or book
navigation. Other metadata fields are ignored by the runtime.

## 10. Forward compatibility

- Unknown JSON keys are generally ignored by the runtime; the validator may
  enforce additional constraints.
- Unrecognized `lessons:` links are passed to KOReader's normal link handler.
- The manifest task list is authoritative for the task list and order.
- Legacy HTML lesson resources are not supported by the v3 runtime.
- Binary media, if used, remains as ordinary EPUB assets referenced by JSON.
- Chapter XHTML, EPUB chapter CSS, and `.ilb-btn` visibility behavior remain
  because KOReader renders the chapters.
