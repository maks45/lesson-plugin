#!/bin/sh

set -eu

script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd -P)
repo_root=$(CDPATH= cd -- "$script_dir/.." && pwd -P)
plugin_dir="$repo_root/lessons.koplugin"
dist_dir="$repo_root/dist"
tar_archive="$dist_dir/lessons.koplugin.tar.gz"
zip_archive="$dist_dir/lessons.koplugin.zip"

for required in main.lua _meta.lua lib/lessonsformat.lua; do
    if [ ! -f "$plugin_dir/$required" ]; then
        printf 'Missing required plugin file: %s\n' "$plugin_dir/$required" >&2
        exit 1
    fi
done

mkdir -p "$dist_dir"
rm -f "$tar_archive" "$zip_archive"

COPYFILE_DISABLE=1 tar -czf "$tar_archive" -C "$repo_root" --exclude='.DS_Store' --exclude='*.DS_Store' lessons.koplugin

if command -v zip >/dev/null 2>&1; then
    (cd "$repo_root" && zip -qr "$zip_archive" lessons.koplugin -x '*.DS_Store')
elif command -v bsdtar >/dev/null 2>&1; then
    COPYFILE_DISABLE=1 bsdtar -a -cf "$zip_archive" -C "$repo_root" --exclude='.DS_Store' lessons.koplugin
else
    printf 'Creating the ZIP archive requires zip or bsdtar.\n' >&2
    exit 1
fi

printf 'Created %s\n' "$tar_archive"
printf 'Created %s\n' "$zip_archive"
