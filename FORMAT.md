# Lessons Format Specification

`lessons.koplugin` reads lesson resources from the fixed archive path
`OEBPS/lessons/` in an EPUB 3 book. It looks for
`OEBPS/lessons/manifest.json`; it does not discover a different lessons
directory. The format version covered here is `3.0`. Lesson tasks, reusable
components, and optional statistics presentation settings are JSON, not HTML.

## 1. Container

- Lesson data lives under `OEBPS/lessons/`.
- Lesson JSON and text files are UTF-8 without a byte-order mark.
- Chapters remain XHTML documents and continue to use the book's stylesheet.

```text
book.epub
├── META-INF/container.xml
└── OEBPS/
    ├── content.opf
    ├── style.css
    ├── chapters/
    │   ├── c001.xhtml
    │   └── c002.xhtml
    └── lessons/
        ├── manifest.json
        ├── metadata.json          (optional)
        ├── messages.json          (optional)
        ├── strings.json           (optional)
        ├── statistics.json        (optional)
        ├── styles.json            (optional)
        ├── components/            (optional reusable JSON blocks)
        │   └── common/hint.json
        └── tasks/
            ├── t004.json
            └── ...
```

## 2. `manifest.json`

The manifest gives the book version and declares chapters and tasks in display
order:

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
    {"id": "t004", "title": "Task 4", "type": "json_task", "file": "OEBPS/lessons/tasks/t004.json"}
  ]
}
```

| Field | Required | Meaning |
|---|---|---|
| `format` | yes | Must be `"ilb"`. |
| `version` | yes | Must be `"3.0"`. |
| `title` | yes | Non-empty book title. |
| `author`, `cover` | no | Informational book metadata. |
| `retry_count` | no | Nonnegative integer fallback for task retry settings. |
| `chapters` | yes | Array of chapter records. Each has a non-empty `id` and `file`; `title` is optional. Chapter files are XHTML. |
| `tasks` | yes | Ordered array of task records. |

Each task record has exactly `id`, `title`, `type`, and `file`. `id` and `title`
must be non-empty strings, `type` must be `"json_task"`, and `file` must point
to a `.json` task under `OEBPS/lessons/tasks/`. The task file path is relative
to the EPUB archive root in the example above. No path may escape the archive.

## 3. Chapters and task links

Chapters remain well-formed XHTML with the XHTML namespace. The chapter
stylesheet and hidden `.ilb-btn` controls are unchanged:

```html
<a href="lessons:task?id=t004" class="ilb-btn" data-task-id="t004" style="display:none">Start task 4</a>
<a href="lessons:repeat_failed" class="ilb-btn" style="display:none">Repeat failed tasks</a>
<a href="lessons:passed" class="ilb-btn" style="display:none">Repeat passed tasks</a>
<a href="lessons:statistics" class="ilb-btn" style="display:none">View lesson statistics</a>
```

- `lessons:task?id=<id>` opens a task.
- `lessons:failed` opens the task with the highest failure count.
- `lessons:passed` opens the task with the highest pass count.
- `lessons:statistics` opens the book's Statistics page.
- `style="display:none"` hides plugin controls in readers without the plugin.
  The plugin reveals or hides `.ilb-btn` controls using its injected stylesheet;
  the visibility preference is saved per book.
- `lessons:repeat` and `lessons:repeat_failed` also open the highest-failure
  task. Use `lessons:passed` and `lessons:failed` rather than underscore-suffixed
  aliases such as `lessons:repeat_passed` or `lessons:retry_failed`.

The Lessons menu lists tasks in manifest order and also provides Statistics,
repeat-most-failed and repeat-most-passed actions when progress exists, progress
reset, and the visibility toggle. Unrecognized `lessons:` actions fall through
to KOReader's normal link handling.

## 4. Tasks

Each task is one JSON document. Its root contains exactly `kind`, `content`,
`options`, and `settings`:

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
    "show_correct_answers": true
  }
}
```

### 4.1 Content blocks

`content` is an array of blocks. A text or heading block has a string `text`
and may have a `role` of `instruction`, `question`, or `body`:

```json
{"type": "text", "role": "instruction", "text": "Select all that apply"}
{"type": "heading", "role": "question", "text": "Which are animals?"}
```

A reusable component is inserted as a block with a component ID:

```json
{"type": "component", "id": "common/hint"}
```

`type` and `text` are required for text/heading blocks; `role` is optional.
Component blocks require `type` and `id`. Other block fields are not part of
the v3 schema.

### 4.2 Task kinds and options

The `kind` determines how options are interpreted. Choice options require a
unique, non-empty `id`, non-empty `text`, and boolean `correct`:

| Kind | Correct options | Interaction |
|---|---|---|
| `single_choice` | Exactly one | Select one answer; it is checked immediately. |
| `multiple_choice` | At least two | Select answers, then submit/check. |
| `matching` | No `correct` field | Pair one left option with one right option per `match` key. |

For `matching`, each option has a unique, non-empty `id`, non-empty `text`,
non-empty `match` string, and `side` set to `left` or `right`. Each match key
must occur exactly once on each side. Matching options must not contain
`correct`.

Example matching options:

```json
[
  {"id": "w1", "text": "cat", "match": "1", "side": "left"},
  {"id": "t1", "text": "gato", "match": "1", "side": "right"}
]
```

The kind is explicit in v3. The former `multiple` flag is not supported.

### 4.3 Task settings

The `settings` object is required; its fields are optional:

| Field | Type | Meaning |
|---|---|---|
| `retry_count` | Nonnegative integer | Wrong-answer threshold for recording a failed try. Overrides manifest `retry_count`. |
| `show_correct_answers` | Boolean | Reveal correct options after a wrong answer. |
| `mandatory` | Boolean | Prevent skipping. After the retry threshold, prompt to retry, restart, or repeat the chapter. |

There is no `multiple` setting. Unsupported settings are rejected by the
validator.

## 5. Reusable components

Component files are JSON resources beneath
`OEBPS/lessons/components/`. A component ID maps directly to its path under
that directory without the `.json` extension. For example, ID
`common/hint` maps to `OEBPS/lessons/components/common/hint.json`:

```json
{
  "content": [
    {"type": "text", "role": "body", "text": "Think about the meaning of the word."}
  ]
}
```

The component payload contains exactly a `content` array using the same block
schema as tasks. Components may reference other components, including nested
paths. IDs must be safe relative paths: absolute paths, empty path segments,
`.`/`..`, backslashes, encoded paths, and a `.json` suffix are not allowed.
Every reference must resolve to a component resource. Cycles and reference
chains deeper than ten components are invalid. Components listed in the EPUB
package must use media type `application/json`.

## 6. Retry count and progress

The effective retry count is task `settings.retry_count`, then manifest
`retry_count`, then `0`. With a value greater than zero, a failed try is
recorded when the wrong-answer count reaches that threshold. With `0`, the
first wrong answer records a failed try.

- A task passes when all answers are correct. The task ID, pass count, and
  latest timestamp are stored in the book's DocSettings sidecar.
- A task fails when its retry threshold is reached. The task ID, failure count,
  and latest timestamp are stored in the sidecar.
- A mandatory task may be retried after reaching the threshold; each later
  retry cycle that reaches the threshold records another failed try.
- Closing a task before it passes or reaches its failure threshold records
  neither a pass nor a failure.

The Lessons menu can reset passed and failed progress. Repeat actions sort by
count first, then by most recent timestamp.

## 7. Statistics and styles

The Statistics page shows the current Monday-through-Sunday week by default.
Previous and next week controls navigate the chart; future weeks are unavailable.
The task list shows every manifest task, sorted by failed count descending and
then by manifest order. It displays failed/passed counts and opens tasks through
plugin-handled links.

### 7.1 `statistics.json`

Book-specific Statistics section order is optional. When present, the file has
one `sections` array containing known, unique section names:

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

The array order controls layout order. Supported names are `week_title`,
`legend`, `chart`, `week_navigation`, and `task_list`. An omitted file uses the
plugin's bundled default Statistics configuration (equivalent to
`default_statistics.json`). Unknown or repeated section names are invalid.

The legend is rendered as one row. The default grayscale distinction uses an
outlined passed bar and a diagonally hatched failed bar, with matching legend
swatches. The daily chart scales each outcome's pixel height to the largest
daily total in the selected week; empty days have zero-height bars. Weekday
labels use Monday-to-Sunday order. The repeat heading and failed/passed label
share a row, and task rows keep the task title and counts on one line when space
allows.

### 7.2 `styles.json`

Book-specific styles are optional overrides. The root may contain `task`,
`statistics`, or both. Each group may specify any subset of its supported keys.
Numeric size and spacing values are pixels; `bar_width_percent` is a percentage.
When the file or a style value is absent, the plugin uses its bundled defaults
(equivalent to `default_styles.json`).

Task style numeric keys:

| Key | Inclusive range |
|---|---:|
| `content_font_size` | 12–72 |
| `heading_font_size` | 12–72 |
| `option_font_size` | 12–72 |
| `content_padding` | 0–48 |
| `spacing` | 0–64 |
| `option_padding` | 0–48 |
| `option_margin` | 0–32 |
| `border_width` | 0–8 |

Statistics style numeric keys:

| Key | Inclusive range |
|---|---:|
| `title_font_size` | 12–72 |
| `body_font_size` | 12–72 |
| `small_font_size` | 12–72 |
| `content_padding` | 0–48 |
| `section_spacing` | 0–64 |
| `chart_height` | 100–500 |
| `axis_width` | 24–160 |
| `bar_width_percent` | 20–100 |
| `row_padding` | 0–24 |
| `border_width` | 0–8 |
| `legend_spacing` | 0–32 |
| `hatch_width` | 1–12 |

Statistics pattern keys are `passed_pattern` (`outline` or `solid`) and
`failed_pattern` (`hatched` or `solid`). The plugin defaults include a 300 px
chart, `passed_pattern: "outline"`, and `failed_pattern: "hatched"`. The sample
overrides `axis_width` to 100 px and explicitly retains the 300 px chart and
grayscale patterns.

The plugin stores per-task totals in the DocSettings sidecar and daily outcome
counts under `lessons_daily_outcomes`, keyed by local `YYYY-MM-DD` date. The
chart counts recorded outcomes, not unique task IDs; repeated completed tries
count separately. Older per-task-only data cannot reconstruct historical daily
outcomes, so weeks without daily data are empty rather than estimated. Reset
Progress clears daily aggregates and per-task totals.

## 8. Other JSON resources

The existing `metadata.json`, `messages.json`, and `strings.json` resources
remain JSON. They are optional and keep their current roles.

`metadata.json` may provide `native_language` and `target_language` strings.
The plugin does not currently use them in task rendering or book navigation.

`messages.json` provides user-facing messages keyed by `id`:

```json
{
  "messages": [
    {"id": "task_failed", "type": "error", "title": "Wrong answer", "text": "Wrong answer"},
    {"id": "task_done", "type": "info", "title": "Well done", "text": "Task completed."}
  ]
}
```

The plugin uses `title`, or `text` when no title is set, for task status.
Missing IDs use built-in defaults.

`strings.json` supplies button labels. The plugin currently uses `submit` for
multiple-choice checking and `continue` after a task:

```json
{
  "submit": "Check",
  "continue": "Continue"
}
```

The file may also wrap these keys in a `strings` object. `skip` is currently
unused.

## 9. EPUB package and validation

The package document is `OEBPS/content.opf`. The validator checks the EPUB ZIP
container, archive paths, manifest and task schemas, referenced components,
chapter XHTML, and resource declarations. Chapters must be listed as
`application/xhtml+xml`. Task, statistics, styles, and component JSON resources
must be listed as `application/json`; the manifest and optional JSON resources
should also be declared as `application/json`.

The validator rejects legacy `.html`/`.htm` task, component, or Statistics
resources. A book-specific Statistics page is now configured through
`statistics.json`; there is no lesson HTML template or task HTML sidecar in v3.
Run it with:

```bash
python3 examples/validate_book.py path/to/book.epub
```

The validator has no external Python dependencies. The manifest task list is
authoritative for task order; chapter entries are checked by the helper, while
the EPUB package and spine control chapter navigation.
