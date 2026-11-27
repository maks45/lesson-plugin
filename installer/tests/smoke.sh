#!/bin/sh

set -u

script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd -P)
installer_dir=$(CDPATH= cd -- "$script_dir/.." && pwd -P)
work=$(mktemp -d "${TMPDIR:-/tmp}/lessons-installer-tests.XXXXXX")
pass_count=0
fail_count=0
run_status=0
output=""
case_dir=""
source_dir=""
device_dir=""

cleanup() {
    rm -rf "$work"
}

trap cleanup EXIT HUP INT TERM

pass() {
    pass_count=$((pass_count + 1))
    printf 'ok - %s\n' "$1"
}

fail() {
    fail_count=$((fail_count + 1))
    printf 'not ok - %s\n' "$1"
    printf '  status: %s\n' "$run_status"
    printf '  output:\n'
    printf '%s\n' "$output" | sed 's/^/    /'
}

check_status() {
    expected=$1
    name=$2
    if [ "$run_status" -eq "$expected" ]; then
        pass "$name"
    else
        fail "$name"
    fi
}

check_contains() {
    needle=$1
    name=$2
    case "$output" in
        *"$needle"*)
            pass "$name"
            ;;
        *)
            fail "$name"
            ;;
    esac
}

check_file() {
    path=$1
    name=$2
    if [ -f "$path" ]; then
        pass "$name"
    else
        fail "$name"
    fi
}

check_missing() {
    path=$1
    name=$2
    if [ ! -e "$path" ]; then
        pass "$name"
    else
        fail "$name"
    fi
}

check_no_temp_files() {
    name=$1
    found=$(find "$case_dir" \( -name '.lessons.koplugin.tmp.*' -o -name '.lessons.koplugin.bak.*' \) -print 2>/dev/null)
    if [ -z "$found" ]; then
        pass "$name"
    else
        fail "$name"
    fi
}

run_installer() {
    run_status=0
    output=$("$@" 2>&1) || run_status=$?
}

run_installer_input() {
    input=$1
    shift
    run_status=0
    output=$(printf '%s' "$input" | "$@" 2>&1) || run_status=$?
}

new_case() {
    case_dir=$(mktemp -d "$work/case.XXXXXX")
}

make_source() {
    version=${1:-v1}
    source_dir="$case_dir/lessons.koplugin"
    mkdir -p "$source_dir/lib"
    printf '%s\n' "$version" > "$source_dir/main.lua"
    printf 'meta\n' > "$source_dir/_meta.lua"
    printf 'format\n' > "$source_dir/lib/lessonsformat.lua"
}

make_device() {
    device_dir="$case_dir/device"
    mkdir -p "$device_dir/koreader"
    : > "$device_dir/koreader/koreader.sh"
}

no_devices_message='No mounted devices found. Connect your e-reader with a USB cable and make sure it is mounted, then try again.'
koreader_not_found_message='KOReader is not found on this device.'
koreader_link_message='Install KOReader first: https://github.com/koreader/koreader'
success_message='Lessons plugin installed to:'
eject_message='Safely eject or unmount the device before disconnecting it.'
already_message='Lessons plugin is already installed at'

new_case
make_source
mkdir -p "$case_dir/empty"
run_installer_input '3
' env LESSONS_INSTALLER_SCAN_DIRS="$case_dir/empty" sh "$installer_dir/install-macos.sh" --source "$source_dir"
check_status 0 "macOS no devices exits 0"
check_contains "$no_devices_message" "macOS no devices message"

new_case
make_source
mkdir -p "$case_dir/empty"
run_installer_input '3
' env LESSONS_INSTALLER_SCAN_DIRS="$case_dir/empty" sh "$installer_dir/install-linux.sh" --source "$source_dir"
check_status 0 "Linux no devices exits 0"
check_contains "$no_devices_message" "Linux no devices message"

new_case
make_source
mkdir -p "$case_dir/bare"
run_installer_input '3
' sh "$installer_dir/install-macos.sh" --device "$case_dir/bare" --source "$source_dir"
check_status 2 "device without KOReader exits 2"
check_contains "$koreader_not_found_message" "device without KOReader message"
check_contains "$koreader_link_message" "device without KOReader link"

new_case
make_source
make_device
run_installer sh "$installer_dir/install-macos.sh" --device "$device_dir" --source "$source_dir" --yes
check_status 0 "macOS installs plugin"
check_file "$device_dir/koreader/plugins/lessons.koplugin/main.lua" "macOS installed main.lua"
check_file "$device_dir/koreader/plugins/lessons.koplugin/_meta.lua" "macOS installed _meta.lua"
check_file "$device_dir/koreader/plugins/lessons.koplugin/lib/lessonsformat.lua" "macOS installed lessonsformat.lua"
check_contains "$success_message" "macOS success message"
check_contains "$eject_message" "macOS eject reminder"
check_no_temp_files "macOS leaves no temporary files"

new_case
make_source
make_device
run_installer sh "$installer_dir/install-linux.sh" --device "$device_dir" --source "$source_dir" --yes
check_status 0 "Linux installs plugin"
check_file "$device_dir/koreader/plugins/lessons.koplugin/lib/lessonsformat.lua" "Linux installed lessonsformat.lua"
check_no_temp_files "Linux leaves no temporary files"

new_case
make_source
mkdir -p "$case_dir/scan/device one/koreader" "$case_dir/scan/device two/koreader"
: > "$case_dir/scan/device one/koreader/koreader.sh"
: > "$case_dir/scan/device two/koreader/koreader.sh"
run_installer_input '2
' env LESSONS_INSTALLER_SCAN_DIRS="$case_dir/scan" sh "$installer_dir/install-linux.sh" --source "$source_dir" --yes
check_status 0 "Linux detected devices select second"
check_file "$case_dir/scan/device two/koreader/plugins/lessons.koplugin/main.lua" "detected device installed main.lua"
check_missing "$case_dir/scan/device one/koreader/plugins" "unselected device untouched"

new_case
make_source
make_device
mkdir -p "$device_dir/.adds/koreader"
: > "$device_dir/.adds/koreader/koreader.appimage"
run_installer_input '2
' sh "$installer_dir/install-macos.sh" --device "$device_dir" --source "$source_dir" --yes
check_status 0 "multiple installations select second"
check_file "$device_dir/.adds/koreader/plugins/lessons.koplugin/main.lua" "installed into selected installation"
check_missing "$device_dir/koreader/plugins" "unselected installation untouched"

new_case
make_source
make_device
mkdir -p "$case_dir/scan"
run_installer_input "2
$device_dir
" env LESSONS_INSTALLER_SCAN_DIRS="$case_dir/scan" sh "$installer_dir/install-macos.sh" --source "$source_dir" --yes
check_status 0 "manual device path installs"
check_file "$device_dir/koreader/plugins/lessons.koplugin/main.lua" "manual device installed main.lua"

new_case
make_source
mkdir -p "$case_dir/bare" "$case_dir/ko"
: > "$case_dir/ko/koreader.sh"
run_installer_input "2
$case_dir/ko
" sh "$installer_dir/install-macos.sh" --device "$case_dir/bare" --source "$source_dir" --yes
check_status 0 "manual KOReader path installs"
check_file "$case_dir/ko/plugins/lessons.koplugin/main.lua" "manual KOReader installed main.lua"

new_case
make_source
make_device
run_installer sh "$installer_dir/install-macos.sh" --device "$device_dir" --source "$source_dir" --yes
printf 'keep\n' > "$device_dir/koreader/plugins/lessons.koplugin/keep.txt"
run_installer_input 'n
' sh "$installer_dir/install-macos.sh" --device "$device_dir" --source "$source_dir" --yes
check_status 3 "existing plugin kept by default"
check_contains "$already_message" "existing plugin message"
check_file "$device_dir/koreader/plugins/lessons.koplugin/keep.txt" "existing plugin content preserved"

make_source v2
run_installer sh "$installer_dir/install-macos.sh" --device "$device_dir" --source "$source_dir" --yes --force
check_status 0 "force replaces existing plugin"
check_contains "$success_message" "force install success message"
replaced=$(cat "$device_dir/koreader/plugins/lessons.koplugin/main.lua")
if [ "$replaced" = "v2" ]; then
    pass "force install wrote new content"
else
    fail "force install wrote new content"
fi
check_no_temp_files "force install leaves no temporary files"

new_case
make_source
make_device
mkdir -p "$case_dir/fakebin"
printf '#!/bin/sh\nexit 1\n' > "$case_dir/fakebin/cp"
chmod +x "$case_dir/fakebin/cp"
run_status=0
output=$(printf '' | env PATH="$case_dir/fakebin:$PATH" sh "$installer_dir/install-macos.sh" --device "$device_dir" --source "$source_dir" --yes 2>&1) || run_status=$?
check_status 4 "failed copy exits 4"
check_missing "$device_dir/koreader/plugins/lessons.koplugin" "failed copy leaves no destination"
check_no_temp_files "failed copy cleans temporary files"

new_case
source_dir="$case_dir/plugin source/lessons.koplugin"
mkdir -p "$source_dir/lib"
printf 'v1\n' > "$source_dir/main.lua"
printf 'meta\n' > "$source_dir/_meta.lua"
printf 'format\n' > "$source_dir/lib/lessonsformat.lua"
device_dir="$case_dir/fake device"
mkdir -p "$device_dir/my koreader"
: > "$device_dir/my koreader/koreader.sh"
run_installer sh "$installer_dir/install-macos.sh" --device "$device_dir" --koreader "$device_dir/my koreader" --source "$source_dir" --yes
check_status 0 "paths with spaces install"
check_file "$device_dir/my koreader/plugins/lessons.koplugin/main.lua" "paths with spaces installed main.lua"

new_case
make_source
make_device
(cd "$case_dir" && tar -czf "$case_dir/good.tar.gz" lessons.koplugin)
run_installer sh "$installer_dir/install-macos.sh" --device "$device_dir" --source "$case_dir/good.tar.gz" --yes
check_status 0 "tar.gz source installs"
check_file "$device_dir/koreader/plugins/lessons.koplugin/main.lua" "tar.gz source installed main.lua"

new_case
make_source
make_device
mkdir -p "$case_dir/stage/sub"
printf 'bad\n' > "$case_dir/stage/evil"
(cd "$case_dir/stage" && tar -czf "$case_dir/bad.tar.gz" sub/../evil)
run_installer sh "$installer_dir/install-macos.sh" --device "$device_dir" --source "$case_dir/bad.tar.gz" --yes
check_status 5 "archive traversal rejected"
check_contains 'unsafe entries' "archive traversal message"
check_missing "$device_dir/koreader/plugins" "archive traversal writes nothing"

new_case
make_source
make_device
mkdir -p "$case_dir/stage"
ln -s /etc/passwd "$case_dir/stage/link"
(cd "$case_dir/stage" && tar -czf "$case_dir/symlink.tar.gz" link)
run_installer sh "$installer_dir/install-macos.sh" --device "$device_dir" --source "$case_dir/symlink.tar.gz" --yes
check_status 5 "archive symlink rejected"
check_contains 'symbolic links' "archive symlink message"
check_missing "$device_dir/koreader/plugins" "archive symlink writes nothing"

new_case
make_source
make_device
ln -s /etc/passwd "$source_dir/link"
run_installer sh "$installer_dir/install-macos.sh" --device "$device_dir" --source "$source_dir" --yes
check_status 1 "source symlink rejected"
check_contains 'source contains symbolic links' "source symlink message"
check_missing "$device_dir/koreader/plugins" "source symlink writes nothing"

new_case
make_source
make_device
run_installer sh "$installer_dir/install-macos.sh" --device "$device_dir" --source "$source_dir" --yes --dry-run
check_status 0 "dry run exits 0"
check_contains 'Dry run' "dry run message"
check_missing "$device_dir/koreader/plugins" "dry run writes nothing"

new_case
run_installer sh "$installer_dir/install-macos.sh" --version-info
check_status 0 "version info exits 0"
check_contains 'lessons.koplugin installer' "version info message"

new_case
run_installer sh "$installer_dir/install-macos.sh" --help
check_status 0 "help exits 0"
check_contains '--device PATH' "help lists device option"

printf '\n%d passed, %d failed\n' "$pass_count" "$fail_count"
if [ "$fail_count" -ne 0 ]; then
    exit 1
fi
