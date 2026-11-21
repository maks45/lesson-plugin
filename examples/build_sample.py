from pathlib import Path, PurePosixPath
from zipfile import ZIP_DEFLATED, ZIP_STORED, ZipFile, ZipInfo


EXAMPLES = Path(__file__).parent
SOURCE = EXAMPLES / "sample"
OUTPUT = EXAMPLES / "sample.epub"


def archive_path(path):
    relative = path.relative_to(SOURCE)
    if relative.name == "container.xml":
        return PurePosixPath("META-INF/container.xml")
    if relative.name in {"manifest.json", "metadata.json", "messages.json"}:
        return PurePosixPath("OEBPS/lessons") / relative.name
    if relative.parts[0] == "lessons":
        return PurePosixPath("OEBPS/lessons").joinpath(*relative.parts[1:])
    if relative.parts[0] == "tasks":
        return PurePosixPath("OEBPS/lessons/tasks").joinpath(*relative.parts[1:])
    if relative.parts[0] == "media":
        return PurePosixPath("OEBPS/images").joinpath(*relative.parts[1:])
    return PurePosixPath("OEBPS") / relative


with ZipFile(OUTPUT, "w") as epub:
    mimetype = ZipInfo("mimetype", (1980, 1, 1, 0, 0, 0))
    mimetype.compress_type = ZIP_STORED
    epub.writestr(mimetype, "application/epub+zip")
    for source in sorted(path for path in SOURCE.rglob("*") if path.is_file()):
        info = ZipInfo(str(archive_path(source)), (1980, 1, 1, 0, 0, 0))
        info.compress_type = ZIP_DEFLATED
        epub.writestr(info, source.read_bytes())
