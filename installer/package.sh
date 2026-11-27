#!/bin/sh

set -eu

script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd -P)
repo_root=$(CDPATH= cd -- "$script_dir/.." && pwd -P)
plugin_dir="$repo_root/lessons.koplugin"
installer_dir="$script_dir"
version="0.0.0-dev"
output_arg="dist"

usage() {
    cat <<EOF
Usage: package.sh [options]

Options:
  --version VERSION    version without the leading v (default: 0.0.0-dev)
  --output DIR         output directory, relative to the repository root
  -h, --help           show this help
EOF
}

die_usage() {
    printf '%s\n' "$1" >&2
    usage >&2
    exit 1
}

while [ $# -gt 0 ]; do
    case "$1" in
        --version)
            [ $# -ge 2 ] || die_usage "Missing value for --version."
            version=$2
            shift 2
            ;;
        --version=*)
            version=${1#*=}
            shift
            ;;
        --output)
            [ $# -ge 2 ] || die_usage "Missing value for --output."
            output_arg=$2
            shift 2
            ;;
        --output=*)
            output_arg=${1#*=}
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            die_usage "Unknown option: $1"
            ;;
    esac
done

case "$version" in
    ""|*[!0-9A-Za-z._-]*)
        die_usage "Invalid version: $version"
        ;;
esac

[ -n "$output_arg" ] || die_usage "Missing value for --output."

case "$output_arg" in
    /*) dist_dir=$output_arg ;;
    *) dist_dir="$repo_root/$output_arg" ;;
esac

top="lessons-plugin-$version"
universal_zip="$dist_dir/$top.zip"
tar_archive="$dist_dir/lessons.koplugin.tar.gz"
zip_archive="$dist_dir/lessons.koplugin.zip"

for required in main.lua _meta.lua lib/lessonsformat.lua; do
    if [ ! -f "$plugin_dir/$required" ]; then
        printf 'Missing required plugin file: %s\n' "$plugin_dir/$required" >&2
        exit 1
    fi
done

for required in install-macos.sh install-linux.sh install-windows.ps1 install-windows.cmd; do
    if [ ! -f "$installer_dir/$required" ]; then
        printf 'Missing required installer file: %s\n' "$installer_dir/$required" >&2
        exit 1
    fi
done

tmp_root=$(mktemp -d "${TMPDIR:-/tmp}/lessons-package.XXXXXX")
cleanup() {
    rm -rf "$tmp_root"
}
trap cleanup EXIT HUP INT TERM

stage="$tmp_root/$top"
mkdir -p "$stage"

cp -p "$installer_dir/install-macos.sh" "$stage/"
cp -p "$installer_dir/install-linux.sh" "$stage/"
cp -p "$installer_dir/install-windows.ps1" "$stage/"
cp -p "$installer_dir/install-windows.cmd" "$stage/"
printf '%s\n' "$version" > "$stage/VERSION"

cat > "$stage/README.txt" <<EOF
Lessons plugin for KOReader
Version: $version

Quick start
1. Connect your e-reader with a USB cable and make sure it is mounted.
2. Run the installer for your platform:
   macOS:   bash install-macos.sh
   Linux:   bash install-linux.sh
   Windows: double-click install-windows.cmd, or run:
            powershell -ExecutionPolicy Bypass -File .\\install-windows.ps1
3. Follow the prompts to select the device and KOReader installation.

The installer copies lessons.koplugin into koreader/plugins/lessons.koplugin.
It never uses sudo and never ejects the device.

If KOReader is not found on this device.
Install KOReader first: https://github.com/koreader/koreader
then run the installer again.

An existing lessons.koplugin installation is kept unless you confirm
replacement or pass --force (-Force on Windows).

Safely eject or unmount the device before disconnecting it.
EOF

COPYFILE_DISABLE=1 tar -cf - -C "$repo_root" \
    --exclude='.DS_Store' \
    --exclude='*.DS_Store' \
    --exclude='__pycache__' \
    --exclude='*/__pycache__' \
    --exclude='*.pyc' \
    --exclude='*.epub' \
    lessons.koplugin | tar -xf - -C "$stage"

mkdir -p "$dist_dir"
rm -f "$universal_zip" "$tar_archive" "$zip_archive"

COPYFILE_DISABLE=1 tar -czf "$tar_archive" -C "$repo_root" \
    --exclude='.DS_Store' \
    --exclude='*.DS_Store' \
    --exclude='__pycache__' \
    --exclude='*/__pycache__' \
    --exclude='*.pyc' \
    --exclude='*.epub' \
    lessons.koplugin

if command -v zip >/dev/null 2>&1; then
    (cd "$tmp_root" && zip -qr "$universal_zip" "$top")
    (cd "$repo_root" && zip -qr "$zip_archive" lessons.koplugin \
        -x '*.DS_Store' \
        -x '*/__pycache__' \
        -x '*/__pycache__/*' \
        -x '*.pyc' \
        -x '*.epub')
elif command -v bsdtar >/dev/null 2>&1; then
    COPYFILE_DISABLE=1 bsdtar -a -cf "$universal_zip" -C "$tmp_root" "$top"
    COPYFILE_DISABLE=1 bsdtar -a -cf "$zip_archive" -C "$repo_root" \
        --exclude='.DS_Store' \
        --exclude='*.DS_Store' \
        --exclude='__pycache__' \
        --exclude='*/__pycache__' \
        --exclude='*.pyc' \
        --exclude='*.epub' \
        lessons.koplugin
else
    printf 'Creating the ZIP archives requires zip or bsdtar.\n' >&2
    exit 1
fi

printf 'Created %s\n' "$universal_zip"
printf 'Created %s\n' "$tar_archive"
printf 'Created %s\n' "$zip_archive"
