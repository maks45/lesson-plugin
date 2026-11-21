import argparse
import json
import math
import sys
import zipfile
from pathlib import Path, PurePosixPath
from urllib.parse import unquote, urlsplit
from xml.etree import ElementTree


LESSONS_ROOT = "OEBPS/lessons"
TASKS_ROOT = f"{LESSONS_ROOT}/tasks"
COMPONENTS_ROOT = f"{LESSONS_ROOT}/components"
MANIFEST_PATH = f"{LESSONS_ROOT}/manifest.json"
STATISTICS_PATH = f"{LESSONS_ROOT}/statistics.json"
STYLES_PATH = f"{LESSONS_ROOT}/styles.json"
CONTAINER_PATH = "META-INF/container.xml"
OPF_PATH = "OEBPS/content.opf"
MAX_COMPONENT_DEPTH = 10
TASK_KINDS = {"single_choice", "multiple_choice", "matching"}
STATISTICS_SECTIONS = {"week_title", "legend", "chart", "week_navigation", "task_list"}
TASK_STYLE_RANGES = {
    "content_font_size": (12, 72),
    "heading_font_size": (12, 72),
    "option_font_size": (12, 72),
    "content_padding": (0, 48),
    "spacing": (0, 64),
    "option_padding": (0, 48),
    "option_margin": (0, 32),
    "border_width": (0, 8),
}
STATISTICS_STYLE_RANGES = {
    "title_font_size": (12, 72),
    "body_font_size": (12, 72),
    "small_font_size": (12, 72),
    "content_padding": (0, 48),
    "section_spacing": (0, 64),
    "chart_height": (100, 500),
    "axis_width": (24, 160),
    "bar_width_percent": (20, 100),
    "row_padding": (0, 24),
    "border_width": (0, 8),
    "legend_spacing": (0, 32),
    "hatch_width": (1, 12),
}
OPF_NS = "http://www.idpf.org/2007/opf"
CONTAINER_NS = "urn:oasis:names:tc:opendocument:xmlns:container"
XHTML_NS = "http://www.w3.org/1999/xhtml"


def is_safe_relative_path(value):
    if not isinstance(value, str) or not value or value != value.strip():
        return False
    try:
        split = urlsplit(value)
    except ValueError:
        return False
    if split.scheme or split.netloc or split.query or split.fragment or split.path != value:
        return False
    if value.startswith("/") or "\\" in value or "\x00" in value:
        return False
    return all(part not in ("", ".", "..") for part in value.split("/"))


def is_safe_component_id(value):
    return (
        is_safe_relative_path(value)
        and "%" not in value
        and not value.lower().endswith(".json")
    )


def is_nonempty_string(value):
    return isinstance(value, str) and bool(value.strip())


def is_nonnegative_integer(value):
    return type(value) is int and value >= 0


def number_in_range(value, minimum, maximum):
    if isinstance(value, bool) or not isinstance(value, (int, float)):
        return False
    if isinstance(value, float) and not math.isfinite(value):
        return False
    return minimum <= value <= maximum


class BookValidator:
    def __init__(self, path):
        self.path = path
        self.errors = []
        self.error_set = set()
        self.names = set()
        self.archive = None
        self.opf_resources = set()
        self.opf_media_types = {}
        self.components = {}
        self.task_component_refs = []
        self.chapter_count = 0
        self.task_count = 0

    def error(self, location, message):
        error = f"{location}: {message}"
        if error not in self.error_set:
            self.error_set.add(error)
            self.errors.append(error)

    def read(self, path, required=False):
        if path not in self.names:
            if required:
                self.error(path, "missing archive entry")
            return None
        try:
            return self.archive.read(path)
        except (KeyError, OSError, zipfile.BadZipFile) as exc:
            self.error(path, f"cannot read archive entry: {exc}")
            return None

    def parse_json(self, path, required=False):
        raw = self.read(path, required)
        if raw is None:
            return None
        try:
            value = json.loads(raw.decode("utf-8"))
        except (UnicodeDecodeError, json.JSONDecodeError) as exc:
            self.error(path, f"invalid UTF-8 JSON: {exc}")
            return None
        if not isinstance(value, dict):
            self.error(path, "expected a JSON object")
            return None
        return value

    def validate_fields(self, value, location, allowed, required=()):
        for key in sorted(set(required) - value.keys()):
            self.error(location, f"missing required field: {key}")
        for key in sorted(value.keys() - allowed):
            self.error(location, f"unsupported field: {key}")

    def resolve_manifest_path(self, value, location):
        if not is_safe_relative_path(value):
            self.error(location, "file path must be a safe relative archive path")
            return None
        candidates = [value]
        if not value.startswith("OEBPS/"):
            candidates.extend((f"{LESSONS_ROOT}/{value}", f"OEBPS/{value}"))
        for candidate in candidates:
            if candidate in self.names:
                return candidate
        self.error(location, f"file does not resolve to an archive entry: {value}")
        return None

    def validate_archive(self):
        try:
            self.archive = zipfile.ZipFile(self.path)
        except (OSError, zipfile.BadZipFile) as exc:
            self.error(str(self.path), f"not a readable EPUB/ZIP archive: {exc}")
            return False

        entries = self.archive.infolist()
        self.names = {entry.filename for entry in entries}
        if not entries or entries[0].filename != "mimetype":
            self.error("mimetype", "must be the first ZIP entry")
        elif entries[0].compress_type != zipfile.ZIP_STORED:
            self.error("mimetype", "must be stored without compression")
        if self.read("mimetype") != b"application/epub+zip":
            self.error("mimetype", "must contain application/epub+zip")
        if len(self.names) != len(entries):
            self.error(str(self.path), "archive contains duplicate entry names")

        for entry in entries:
            name = entry.filename
            parts = name.rstrip("/").split("/")
            if (
                name.startswith("/")
                or "\\" in name
                or not name
                or any(part in ("", ".", "..") for part in parts)
            ):
                self.error(name, "unsafe or non-portable archive path")

        try:
            bad_entry = self.archive.testzip()
        except (OSError, zipfile.BadZipFile) as exc:
            self.error(str(self.path), f"archive integrity check failed: {exc}")
            return False
        if bad_entry:
            self.error(bad_entry, "ZIP CRC check failed")
        return True

    def validate_container_and_opf(self):
        raw = self.read(CONTAINER_PATH, required=True)
        if raw is not None:
            try:
                container = ElementTree.fromstring(raw)
                rootfile = container.find(f".//{{{CONTAINER_NS}}}rootfile")
                package_path = rootfile.get("full-path") if rootfile is not None else None
                if package_path != OPF_PATH:
                    self.error(CONTAINER_PATH, f"plugin expects rootfile {OPF_PATH}")
            except ElementTree.ParseError as exc:
                self.error(CONTAINER_PATH, f"invalid XML: {exc}")

        raw = self.read(OPF_PATH, required=True)
        if raw is None:
            return
        try:
            package = ElementTree.fromstring(raw)
        except ElementTree.ParseError as exc:
            self.error(OPF_PATH, f"invalid XML: {exc}")
            return

        items = package.findall(f".//{{{OPF_NS}}}manifest/{{{OPF_NS}}}item")
        item_by_id = {}
        for item in items:
            item_id = item.get("id")
            href = item.get("href")
            media_type = item.get("media-type")
            if not item_id or not href or not media_type:
                self.error(OPF_PATH, "manifest items need id, href, and media-type attributes")
                continue
            if item_id in item_by_id:
                self.error(OPF_PATH, f"duplicate manifest id: {item_id}")
            item_by_id[item_id] = item
            try:
                split = urlsplit(href)
            except ValueError:
                self.error(OPF_PATH, f"invalid manifest href: {href}")
                continue
            if split.scheme or split.netloc:
                continue
            path = unquote(split.path)
            if not is_safe_relative_path(path):
                self.error(OPF_PATH, f"unsafe manifest href: {href}")
                continue
            target = str(PurePosixPath(OPF_PATH).parent / path)
            self.opf_resources.add(target)
            self.opf_media_types.setdefault(target, []).append(media_type)
            if target not in self.names:
                self.error(OPF_PATH, f"manifest resource is missing: {target}")
            elif media_type == "application/xhtml+xml":
                self.validate_xml(target)

        if not any("nav" in (item.get("properties") or "").split() for item in items):
            self.error(OPF_PATH, "manifest must include a navigation document")

        for itemref in package.findall(f".//{{{OPF_NS}}}spine/{{{OPF_NS}}}itemref"):
            idref = itemref.get("idref")
            if not idref or idref not in item_by_id:
                self.error(OPF_PATH, f"spine references unknown manifest id: {idref}")

    def require_opf_media_type(self, path, expected, location):
        media_types = self.opf_media_types.get(path)
        if not media_types:
            self.error(location, f"resource is not listed in the OPF manifest: {path}")
        elif any(media_type != expected for media_type in media_types):
            self.error(location, f"OPF media-type for {path} must be {expected}")

    def validate_xml(self, path):
        raw = self.read(path)
        if raw is None:
            return
        try:
            root = ElementTree.fromstring(raw)
        except ElementTree.ParseError as exc:
            self.error(path, f"invalid XML: {exc}")
            return
        if path.lower().endswith(".xhtml") and root.tag != f"{{{XHTML_NS}}}html":
            self.error(path, "XHTML document root must be html in the XHTML namespace")

    def validate_legacy_lesson_html(self):
        task_prefix = f"{TASKS_ROOT}/".lower()
        component_prefix = f"{COMPONENTS_ROOT}/".lower()
        legacy_statistics = {
            f"{LESSONS_ROOT}/statistics.html".lower(),
            f"{LESSONS_ROOT}/statistics.htm".lower(),
        }
        for path in sorted(self.names | self.opf_resources):
            normalized = path.lower()
            is_lesson_task_or_component = normalized.startswith((task_prefix, component_prefix))
            if normalized.endswith((".html", ".htm")) and (
                is_lesson_task_or_component or normalized in legacy_statistics
            ):
                self.error(path, "legacy lesson HTML resources are not supported; use JSON")

    def validate_optional_json(self):
        json_paths = (
            MANIFEST_PATH,
            f"{LESSONS_ROOT}/metadata.json",
            f"{LESSONS_ROOT}/messages.json",
            f"{LESSONS_ROOT}/strings.json",
        )
        for path in json_paths:
            if path in self.names:
                self.require_opf_media_type(path, "application/json", path)

        metadata_path = f"{LESSONS_ROOT}/metadata.json"
        metadata = self.parse_json(metadata_path)
        if metadata is not None:
            for key in ("native_language", "target_language"):
                if key in metadata and not isinstance(metadata[key], str):
                    self.error(metadata_path, f"{key} must be a string")

        messages_path = f"{LESSONS_ROOT}/messages.json"
        messages = self.parse_json(messages_path)
        if messages is not None and "messages" in messages:
            if not isinstance(messages["messages"], list):
                self.error(messages_path, "messages must be an array")
            else:
                for index, message in enumerate(messages["messages"]):
                    if not isinstance(message, dict) or not is_nonempty_string(message.get("id")):
                        self.error(messages_path, f"messages[{index}] needs a non-empty string id")

        strings_path = f"{LESSONS_ROOT}/strings.json"
        strings = self.parse_json(strings_path)
        if strings is not None and "strings" in strings and not isinstance(strings["strings"], dict):
            self.error(strings_path, "strings must be an object")

    def validate_statistics_config(self):
        if STATISTICS_PATH not in self.names:
            return
        self.require_opf_media_type(STATISTICS_PATH, "application/json", STATISTICS_PATH)
        statistics = self.parse_json(STATISTICS_PATH)
        if statistics is None:
            return
        self.validate_fields(statistics, STATISTICS_PATH, {"sections"}, {"sections"})
        sections = statistics.get("sections")
        if not isinstance(sections, list):
            self.error(STATISTICS_PATH, "sections must be an array")
            return
        seen = set()
        for index, section in enumerate(sections):
            location = f"{STATISTICS_PATH}:sections[{index}]"
            if not isinstance(section, str) or section not in STATISTICS_SECTIONS:
                self.error(location, f"section must be one of: {', '.join(sorted(STATISTICS_SECTIONS))}")
            elif section in seen:
                self.error(location, f"duplicate section: {section}")
            else:
                seen.add(section)

    def validate_style_group(self, styles, location, ranges, patterns=False):
        allowed = set(ranges)
        if patterns:
            allowed.update(("passed_pattern", "failed_pattern"))
        self.validate_fields(styles, location, allowed)
        for key, value in styles.items():
            if key in ranges:
                minimum, maximum = ranges[key]
                if not number_in_range(value, minimum, maximum):
                    self.error(location, f"{key} must be a number in [{minimum}, {maximum}]")
            elif key == "passed_pattern" and value not in ("outline", "solid"):
                self.error(location, 'passed_pattern must be "outline" or "solid"')
            elif key == "failed_pattern" and value not in ("hatched", "solid"):
                self.error(location, 'failed_pattern must be "hatched" or "solid"')

    def validate_styles_config(self):
        if STYLES_PATH not in self.names:
            return
        self.require_opf_media_type(STYLES_PATH, "application/json", STYLES_PATH)
        styles = self.parse_json(STYLES_PATH)
        if styles is None:
            return
        self.validate_fields(styles, STYLES_PATH, {"task", "statistics"})
        for group, ranges, patterns in (
            ("task", TASK_STYLE_RANGES, False),
            ("statistics", STATISTICS_STYLE_RANGES, True),
        ):
            if group not in styles:
                continue
            location = f"{STYLES_PATH}:{group}"
            group_styles = styles[group]
            if not isinstance(group_styles, dict):
                self.error(location, "style group must be an object")
                continue
            self.validate_style_group(group_styles, location, ranges, patterns)

    def validate_blocks(self, blocks, location):
        references = []
        for index, block in enumerate(blocks):
            block_location = f"{location}:content[{index}]"
            if not isinstance(block, dict):
                self.error(block_location, "block must be an object")
                continue
            block_type = block.get("type")
            if block_type in ("text", "heading"):
                self.validate_fields(block, block_location, {"type", "text", "role"}, {"type", "text"})
                if not isinstance(block.get("text"), str):
                    self.error(block_location, "text must be a string")
                if "role" in block and block["role"] not in ("instruction", "question", "body"):
                    self.error(block_location, 'role must be "instruction", "question", or "body"')
            elif block_type == "component":
                self.validate_fields(block, block_location, {"type", "id"}, {"type", "id"})
                component_id = block.get("id")
                if not isinstance(component_id, str) or not is_safe_component_id(component_id):
                    self.error(block_location, "component id must be a safe relative path without a .json suffix")
                else:
                    references.append(component_id)
            else:
                self.error(block_location, 'type must be "text", "heading", or "component"')
        return references

    def validate_options(self, kind, options, location):
        correct_count = 0
        option_ids = set()
        pairs = {}
        for index, option in enumerate(options):
            option_location = f"{location}:options[{index}]"
            if not isinstance(option, dict):
                self.error(option_location, "option must be an object")
                continue

            if kind in ("single_choice", "multiple_choice"):
                fields = {"id", "text", "correct"}
                self.validate_fields(option, option_location, fields, fields)
                option_id = option.get("id")
                if not is_nonempty_string(option_id):
                    self.error(option_location, "id must be a non-empty string")
                elif option_id in option_ids:
                    self.error(option_location, f"duplicate option id: {option_id}")
                else:
                    option_ids.add(option_id)
                if not is_nonempty_string(option.get("text")):
                    self.error(option_location, "text must be a non-empty string")
                correct = option.get("correct")
                if not isinstance(correct, bool):
                    self.error(option_location, "correct must be a boolean")
                elif correct:
                    correct_count += 1
            else:
                fields = {"id", "text", "match", "side"}
                self.validate_fields(option, option_location, fields, fields)
                option_id = option.get("id")
                if not is_nonempty_string(option_id):
                    self.error(option_location, "id must be a non-empty string")
                elif option_id in option_ids:
                    self.error(option_location, f"duplicate option id: {option_id}")
                else:
                    option_ids.add(option_id)
                if not is_nonempty_string(option.get("text")):
                    self.error(option_location, "text must be a non-empty string")
                match = option.get("match")
                if not is_nonempty_string(match):
                    self.error(option_location, "match must be a non-empty string")
                else:
                    pairs.setdefault(match, []).append(option.get("side"))
                if option.get("side") not in ("left", "right"):
                    self.error(option_location, 'side must be "left" or "right"')

        if kind == "single_choice" and correct_count != 1:
            self.error(location, "single_choice requires exactly one correct option")
        elif kind == "multiple_choice" and correct_count < 2:
            self.error(location, "multiple_choice requires at least two correct options")
        elif kind == "matching":
            if not pairs:
                self.error(location, "matching requires at least one pair")
            for match, sides in pairs.items():
                if len(sides) != 2 or sides.count("left") != 1 or sides.count("right") != 1:
                    self.error(location, f'match "{match}" must have exactly one left and one right option')

    def validate_task_json(self, path, task):
        fields = {"kind", "content", "options", "settings"}
        self.validate_fields(task, path, fields, fields)
        kind = task.get("kind")
        if not isinstance(kind, str) or kind not in TASK_KINDS:
            self.error(path, f"kind must be one of: {', '.join(sorted(TASK_KINDS))}")

        content = task.get("content")
        references = []
        if not isinstance(content, list):
            self.error(path, "content must be an array")
        else:
            references = self.validate_blocks(content, path)

        options = task.get("options")
        if not isinstance(options, list):
            self.error(path, "options must be an array")
        elif isinstance(kind, str) and kind in TASK_KINDS:
            self.validate_options(kind, options, path)

        settings = task.get("settings")
        if not isinstance(settings, dict):
            self.error(path, "settings must be an object")
        else:
            allowed = {"retry_count", "show_correct_answers", "mandatory"}
            self.validate_fields(settings, f"{path}:settings", allowed)
            if "retry_count" in settings and not is_nonnegative_integer(settings["retry_count"]):
                self.error(f"{path}:settings", "retry_count must be a nonnegative integer")
            for key in ("show_correct_answers", "mandatory"):
                if key in settings and not isinstance(settings[key], bool):
                    self.error(f"{path}:settings", f"{key} must be a boolean")
        return references

    def validate_chapters(self, chapters):
        ids = set()
        for index, chapter in enumerate(chapters):
            location = f"{MANIFEST_PATH}:chapters[{index}]"
            if not isinstance(chapter, dict):
                self.error(location, "chapter entry must be an object")
                continue
            self.validate_fields(chapter, location, {"id", "title", "file"}, {"id", "file"})
            chapter_id = chapter.get("id")
            if not is_nonempty_string(chapter_id):
                self.error(location, "id must be a non-empty string")
            elif chapter_id in ids:
                self.error(location, f"duplicate chapter id: {chapter_id}")
            else:
                ids.add(chapter_id)
            if "title" in chapter and not is_nonempty_string(chapter["title"]):
                self.error(location, "title must be a non-empty string")
            chapter_path = self.resolve_manifest_path(chapter.get("file"), location)
            if chapter_path:
                self.chapter_count += 1
                if not chapter_path.lower().endswith(".xhtml"):
                    self.error(location, "chapter file must have an .xhtml extension")
                self.require_opf_media_type(chapter_path, "application/xhtml+xml", location)
                self.validate_xml(chapter_path)

    def validate_tasks(self, tasks):
        ids = set()
        paths = set()
        for index, task in enumerate(tasks):
            location = f"{MANIFEST_PATH}:tasks[{index}]"
            if not isinstance(task, dict):
                self.error(location, "task entry must be an object")
                continue
            fields = {"id", "title", "type", "file"}
            self.validate_fields(task, location, fields, fields)
            task_id = task.get("id")
            if not is_nonempty_string(task_id):
                self.error(location, "id must be a non-empty string")
            elif task_id in ids:
                self.error(location, f"duplicate task id: {task_id}")
            else:
                ids.add(task_id)
            if not is_nonempty_string(task.get("title")):
                self.error(location, "title must be a non-empty string")
            if task.get("type") != "json_task":
                self.error(location, 'type must be "json_task"')

            raw_path = task.get("file")
            if not isinstance(raw_path, str) or not raw_path.endswith(".json"):
                self.error(location, "file must use the .json extension")
                continue
            task_path = self.resolve_manifest_path(raw_path, location)
            if not task_path:
                continue
            if not task_path.startswith(f"{TASKS_ROOT}/"):
                self.error(location, f"task file must be under {TASKS_ROOT}/")
                continue
            if task_path in paths:
                self.error(location, f"duplicate task file: {task_path}")
            paths.add(task_path)
            self.task_count += 1
            self.require_opf_media_type(task_path, "application/json", location)
            task_data = self.parse_json(task_path, required=True)
            if task_data is not None:
                references = self.validate_task_json(task_path, task_data)
                self.task_component_refs.append((task_path, references))

    def validate_manifest(self):
        manifest = self.parse_json(MANIFEST_PATH, required=True)
        if MANIFEST_PATH in self.names:
            self.require_opf_media_type(MANIFEST_PATH, "application/json", MANIFEST_PATH)
        if manifest is None:
            return

        fields = {"format", "version", "title", "author", "cover", "retry_count", "chapters", "tasks"}
        required = {"format", "version", "title", "chapters", "tasks"}
        self.validate_fields(manifest, MANIFEST_PATH, fields, required)
        if manifest.get("format") != "ilb":
            self.error(MANIFEST_PATH, 'format must be "ilb"')
        if manifest.get("version") != "3.0":
            self.error(MANIFEST_PATH, 'version must be "3.0"')
        if not is_nonempty_string(manifest.get("title")):
            self.error(MANIFEST_PATH, "title must be a non-empty string")
        for key in ("author", "cover"):
            if key in manifest and not isinstance(manifest[key], str):
                self.error(MANIFEST_PATH, f"{key} must be a string")
        if "retry_count" in manifest and not is_nonnegative_integer(manifest["retry_count"]):
            self.error(MANIFEST_PATH, "retry_count must be a nonnegative integer")

        chapters = manifest.get("chapters")
        if not isinstance(chapters, list):
            self.error(MANIFEST_PATH, "chapters must be an array")
        else:
            self.validate_chapters(chapters)
        tasks = manifest.get("tasks")
        if not isinstance(tasks, list):
            self.error(MANIFEST_PATH, "tasks must be an array")
        else:
            self.validate_tasks(tasks)

    def validate_components(self):
        prefix = f"{COMPONENTS_ROOT}/"
        for path in sorted(self.names):
            if not path.startswith(prefix) or path.endswith("/"):
                continue
            relative_path = path[len(prefix):]
            if not relative_path.endswith(".json"):
                self.error(path, "component resources must use the .json extension")
                continue
            component_id = relative_path[:-5]
            if not is_safe_component_id(component_id):
                self.error(path, "component resource path is unsafe")
                continue
            if component_id in self.components:
                self.error(path, f"duplicate component id: {component_id}")
                continue

            self.components[component_id] = {"path": path, "references": []}
            self.require_opf_media_type(path, "application/json", path)
            component = self.parse_json(path, required=True)
            if component is None:
                continue
            self.validate_fields(component, path, {"content"}, {"content"})
            content = component.get("content")
            if not isinstance(content, list):
                self.error(path, "content must be an array")
            else:
                self.components[component_id]["references"] = self.validate_blocks(content, path)

    def walk_component(self, component_id, stack, depth, location):
        if depth > MAX_COMPONENT_DEPTH:
            self.error(location, f"component nesting exceeds the limit of {MAX_COMPONENT_DEPTH}")
            return
        if component_id in stack:
            self.error(location, f"cyclic component reference: {component_id}")
            return
        component = self.components.get(component_id)
        if component is None:
            self.error(location, f"missing component reference: {component_id}")
            return
        next_stack = stack + (component_id,)
        for reference in component["references"]:
            self.walk_component(reference, next_stack, depth + 1, component["path"])

    def validate_component_graph(self):
        for location, references in self.task_component_refs:
            for reference in references:
                self.walk_component(reference, (), 1, location)
        for component_id, component in sorted(self.components.items()):
            self.walk_component(component_id, (), 1, component["path"])

    def validate(self):
        if not self.validate_archive():
            return
        self.validate_container_and_opf()
        self.validate_legacy_lesson_html()
        self.validate_manifest()
        self.validate_optional_json()
        self.validate_statistics_config()
        self.validate_styles_config()
        self.validate_components()
        self.validate_component_graph()


def main():
    default_epub = Path(__file__).with_name("sample.epub")
    parser = argparse.ArgumentParser(description="Validate a v3 ILB EPUB against the lessons.koplugin reader contract.")
    parser.add_argument("epub", nargs="?", type=Path, default=default_epub)
    args = parser.parse_args()

    validator = BookValidator(args.epub)
    validator.validate()
    if validator.archive:
        validator.archive.close()
    if validator.errors:
        for error in validator.errors:
            print(f"ERROR: {error}", file=sys.stderr)
        return 1

    print(f"Valid: {args.epub} ({validator.chapter_count} chapters, {validator.task_count} tasks)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
