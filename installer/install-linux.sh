#!/bin/sh

INSTALLER_VERSION="1.0.0"
PLUGIN_NAME="lessons.koplugin"
REPO_URL="https://github.com/maks45/lesson-plugin"

DEVICE_ARG=""
KOREADER_ARG=""
SOURCE_ARG=""
VERSION_TAG=""
ASSUME_YES=0
FORCE=0
DRY_RUN=0
DEVICE=""
KOREADER_DIR=""
KOREADER_MARKER=""
DEVICE_PATHS=""
DEVICE_LABELS=""
KO_PATHS=""
KO_MARKERS=""
SCAN_SEEN=""
SRC_DIR=""
TMP_ROOT=""
DEST_TMP=""
BACKUP_PATH=""
BACKUP_ORIGINAL=""
REPLY=""

info() {
    printf '%s\n' "$*"
}

err() {
    printf '%s\n' "$*" >&2
}

cleanup() {
    if [ -n "$BACKUP_PATH" ] && [ -d "$BACKUP_PATH" ]; then
        if [ ! -e "$BACKUP_ORIGINAL" ]; then
            mv "$BACKUP_PATH" "$BACKUP_ORIGINAL" 2>/dev/null || true
        else
            rm -rf "$BACKUP_PATH" 2>/dev/null || true
        fi
    fi
    if [ -n "$DEST_TMP" ] && [ -d "$DEST_TMP" ]; then
        rm -rf "$DEST_TMP" 2>/dev/null || true
    fi
    if [ -n "$TMP_ROOT" ] && [ -d "$TMP_ROOT" ]; then
        rm -rf "$TMP_ROOT" 2>/dev/null || true
    fi
}

trap cleanup EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

usage() {
    cat <<EOF
Usage: install-linux.sh [options]

Options:
  --device PATH        use a device root directly
  --koreader PATH      use a KOReader root directly
  --source PATH        use a local lessons.koplugin directory or archive
  --version TAG        download a specific release tag instead of latest
  --yes                accept detected values and confirmations
  --force              replace an existing lessons.koplugin
  --dry-run            print actions without writing
  -h, --help           show this help
  --version-info       show installer version
EOF
}

die_usage() {
    err "$1"
    usage >&2
    exit 1
}

parse_args() {
    while [ $# -gt 0 ]; do
        case "$1" in
            --device)
                [ $# -ge 2 ] || die_usage "Missing value for --device."
                DEVICE_ARG=$2
                shift 2
                ;;
            --device=*)
                DEVICE_ARG=${1#*=}
                shift
                ;;
            --koreader)
                [ $# -ge 2 ] || die_usage "Missing value for --koreader."
                KOREADER_ARG=$2
                shift 2
                ;;
            --koreader=*)
                KOREADER_ARG=${1#*=}
                shift
                ;;
            --source)
                [ $# -ge 2 ] || die_usage "Missing value for --source."
                SOURCE_ARG=$2
                shift 2
                ;;
            --source=*)
                SOURCE_ARG=${1#*=}
                shift
                ;;
            --version)
                [ $# -ge 2 ] || die_usage "Missing value for --version."
                VERSION_TAG=$2
                shift 2
                ;;
            --version=*)
                VERSION_TAG=${1#*=}
                shift
                ;;
            --yes|-y)
                ASSUME_YES=1
                shift
                ;;
            --force|-f)
                FORCE=1
                shift
                ;;
            --dry-run)
                DRY_RUN=1
                shift
                ;;
            -h|--help)
                usage
                exit 0
                ;;
            --version-info)
                info "lessons.koplugin installer $INSTALLER_VERSION"
                exit 0
                ;;
            *)
                die_usage "Unknown option: $1"
                ;;
        esac
    done
    if [ -n "$DEVICE_ARG" ] && [ ! -d "$DEVICE_ARG" ]; then
        die_usage "Device path not found: $DEVICE_ARG"
    fi
    if [ -n "$KOREADER_ARG" ] && [ ! -d "$KOREADER_ARG" ]; then
        die_usage "KOReader path not found: $KOREADER_ARG"
    fi
    if [ -n "$SOURCE_ARG" ] && [ ! -e "$SOURCE_ARG" ]; then
        die_usage "Source not found: $SOURCE_ARG"
    fi
}

canonical_path() {
    (CDPATH= cd -- "$1" 2>/dev/null && pwd -P)
}

make_tmp_root() {
    if [ -z "$TMP_ROOT" ]; then
        TMP_ROOT=$(mktemp -d "${TMPDIR:-/tmp}/lessons-installer.XXXXXX") || {
            err "Could not create a temporary directory."
            exit 4
        }
    fi
}

prompt() {
    printf '%s' "$1"
    if IFS= read -r REPLY; then
        return 0
    fi
    REPLY=""
    return 1
}

confirm_default_yes() {
    prompt "$1 [Y/n] " || return 1
    case "$REPLY" in
        ""|[yY]|[yY][eE][sS]) return 0 ;;
        *) return 1 ;;
    esac
}

confirm_default_no() {
    prompt "$1 [y/N] " || return 1
    case "$REPLY" in
        [yY]|[yY][eE][sS]) return 0 ;;
        *) return 1 ;;
    esac
}

count_list() {
    if [ -z "$1" ]; then
        printf '0\n'
    else
        printf '%s\n' "$1" | awk 'END { print NR }'
    fi
}

get_list_item() {
    printf '%s\n' "$1" | awk -v n="$2" 'NR == n { print; exit }'
}

device_display() {
    path=$1
    label=$2
    if [ -n "$label" ] && [ "$label" != "${path##*/}" ]; then
        printf '%s (%s)' "$path" "$label"
    else
        printf '%s' "$path"
    fi
}

detect_devices() {
    DEVICE_PATHS=""
    DEVICE_LABELS=""
    scan_roots=${LESSONS_INSTALLER_SCAN_DIRS:-}
    if [ -z "$scan_roots" ]; then
        user_name=${USER:-$(id -un)}
        scan_roots="/media/$user_name:/run/media/$user_name:/media:/mnt"
    fi
    old_ifs=$IFS
    IFS=:
    seen_paths=""
    for parent in $scan_roots; do
        [ -d "$parent" ] || continue
        for device_path in "$parent"/*; do
            [ -d "$device_path" ] || continue
            device_name=${device_path##*/}
            case "$device_name" in
                .*) continue ;;
            esac
            resolved=$(canonical_path "$device_path") || continue
            case "$resolved" in
                /|/proc|/proc/*|/sys|/sys/*|/dev|/dev/*) continue ;;
            esac
            case "
$seen_paths
" in
                *"
$resolved
"*) continue ;;
            esac
            seen_paths="${seen_paths}${seen_paths:+
}$resolved"
            label=""
            if command -v lsblk >/dev/null 2>&1; then
                label=$(lsblk -no LABEL "$resolved" 2>/dev/null | awk 'NF { print; exit }')
            fi
            if [ -z "$label" ]; then
                label=$device_name
            fi
            DEVICE_PATHS="${DEVICE_PATHS}${DEVICE_PATHS:+
}$resolved"
            DEVICE_LABELS="${DEVICE_LABELS}${DEVICE_LABELS:+
}$label"
        done
    done
    IFS=$old_ifs
}

manual_device() {
    if ! prompt "Device path: "; then
        return 1
    fi
    [ -n "$REPLY" ] || return 1
    if [ ! -d "$REPLY" ]; then
        err "Not a directory: $REPLY"
        return 1
    fi
    DEVICE=$(canonical_path "$REPLY") || {
        err "Cannot access: $REPLY"
        return 1
    }
    return 0
}

select_device() {
    while :; do
        detect_devices
        count=$(count_list "$DEVICE_PATHS")
        if [ "$count" -eq 0 ]; then
            info "No mounted devices found. Connect your e-reader with a USB cable and make sure it is mounted, then try again."
            info ""
            info "1) Rescan"
            info "2) Enter device path manually"
            info "3) Quit"
            if ! prompt "Choose an option [1-3]: "; then
                info ""
                info "Cancelled."
                exit 0
            fi
            case "$REPLY" in
                1) continue ;;
                2) manual_device && return 0 ;;
                3|"") info "Cancelled."; exit 0 ;;
                *) info "Invalid choice." ;;
            esac
            continue
        fi
        info "Mounted devices:"
        index=1
        while IFS= read -r device_path; do
            [ -n "$device_path" ] || continue
            label=$(get_list_item "$DEVICE_LABELS" "$index")
            printf '  %d) %s\n' "$index" "$(device_display "$device_path" "$label")"
            index=$((index + 1))
        done <<EOF
$DEVICE_PATHS
EOF
        manual_index=$index
        quit_index=$((index + 1))
        info "  $manual_index) Enter device path manually"
        info "  $quit_index) Quit"
        if ! prompt "Choose a device [1-$quit_index]: "; then
            info ""
            info "Cancelled."
            exit 0
        fi
        case "$REPLY" in
            ''|*[!0-9]*)
                info "Invalid choice."
                continue
                ;;
        esac
        if [ "$REPLY" -ge 1 ] && [ "$REPLY" -lt "$manual_index" ]; then
            DEVICE=$(get_list_item "$DEVICE_PATHS" "$REPLY")
            return 0
        elif [ "$REPLY" -eq "$manual_index" ]; then
            manual_device && return 0
        elif [ "$REPLY" -eq "$quit_index" ]; then
            info "Cancelled."
            exit 0
        else
            info "Invalid choice."
        fi
    done
}

koreader_marker() {
    koreader_path=$1
    if [ -f "$koreader_path/koreader.sh" ]; then
        printf '%s\n' "koreader.sh"
        return 0
    fi
    if [ -f "$koreader_path/koreader.appimage" ]; then
        printf '%s\n' "koreader.appimage"
        return 0
    fi
    if [ -f "$koreader_path/koreader" ] && [ -x "$koreader_path/koreader" ]; then
        printf '%s\n' "koreader (executable)"
        return 0
    fi
    return 1
}

validate_koreader_root() {
    koreader_path=$1
    marker=$(koreader_marker "$koreader_path")
    if [ -n "$marker" ]; then
        KOREADER_MARKER=$marker
        return 0
    fi
    if [ -d "$koreader_path/plugins" ]; then
        KOREADER_MARKER="plugins/ (existing installation)"
        return 0
    fi
    return 1
}

add_koreader_candidate() {
    candidate=$1
    [ -d "$candidate" ] || return 0
    resolved=$(canonical_path "$candidate") || return 0
    case "
$SCAN_SEEN
" in
        *"
$resolved
"*) return 0 ;;
    esac
    marker=$(koreader_marker "$resolved") || return 0
    SCAN_SEEN="${SCAN_SEEN}${SCAN_SEEN:+
}$resolved"
    KO_PATHS="${KO_PATHS}${KO_PATHS:+
}$resolved"
    KO_MARKERS="${KO_MARKERS}${KO_MARKERS:+
}$marker"
}

scan_koreader() {
    device_root=$1
    KO_PATHS=""
    KO_MARKERS=""
    SCAN_SEEN=""
    add_koreader_candidate "$device_root"
    add_koreader_candidate "$device_root/koreader"
    add_koreader_candidate "$device_root/.adds/koreader"
    add_koreader_candidate "$device_root/applications/koreader"
    add_koreader_candidate "$device_root/system/koreader"
    for base in .adds applications system; do
        for candidate in "$device_root/$base"/*/koreader; do
            add_koreader_candidate "$candidate"
        done
    done
}

manual_koreader() {
    if ! prompt "KOReader path: "; then
        return 1
    fi
    [ -n "$REPLY" ] || return 1
    if [ ! -d "$REPLY" ]; then
        err "Not a directory: $REPLY"
        return 1
    fi
    path=$(canonical_path "$REPLY") || return 1
    if validate_koreader_root "$path"; then
        KOREADER_DIR=$path
        return 0
    fi
    info "KOReader is not found on this device."
    info "Install KOReader first: https://github.com/koreader/koreader"
    return 1
}

select_koreader() {
    device_root=$1
    while :; do
        scan_koreader "$device_root"
        count=$(count_list "$KO_PATHS")
        if [ "$count" -eq 0 ]; then
            info "KOReader is not found on this device."
            info "Install KOReader first: https://github.com/koreader/koreader"
            info ""
            info "1) Rescan"
            info "2) Enter KOReader path manually"
            info "3) Quit"
            if ! prompt "Choose an option [1-3]: "; then
                info ""
                info "Cancelled."
                exit 2
            fi
            case "$REPLY" in
                1) continue ;;
                2) manual_koreader && return 0 ;;
                3|"") info "Cancelled."; exit 2 ;;
                *) info "Invalid choice." ;;
            esac
            continue
        fi
        if [ "$count" -eq 1 ]; then
            path=$(get_list_item "$KO_PATHS" 1)
            marker=$(get_list_item "$KO_MARKERS" 1)
            info "Found KOReader: $path ($marker)"
            if [ "$ASSUME_YES" -eq 1 ] || confirm_default_yes "Use this installation?"; then
                KOREADER_DIR=$path
                KOREADER_MARKER=$marker
                return 0
            fi
            info "Cancelled."
            exit 0
        fi
        info "Multiple KOReader installations found:"
        index=1
        while IFS= read -r path; do
            [ -n "$path" ] || continue
            marker=$(get_list_item "$KO_MARKERS" "$index")
            printf '  %d) %s (%s)\n' "$index" "$path" "$marker"
            index=$((index + 1))
        done <<EOF
$KO_PATHS
EOF
        manual_index=$index
        quit_index=$((index + 1))
        info "  $manual_index) Enter KOReader path manually"
        info "  $quit_index) Quit"
        if ! prompt "Choose a KOReader installation [1-$quit_index]: "; then
            info ""
            info "Cancelled."
            exit 0
        fi
        case "$REPLY" in
            ''|*[!0-9]*)
                info "Invalid choice."
                continue
                ;;
        esac
        if [ "$REPLY" -ge 1 ] && [ "$REPLY" -lt "$manual_index" ]; then
            KOREADER_DIR=$(get_list_item "$KO_PATHS" "$REPLY")
            KOREADER_MARKER=$(get_list_item "$KO_MARKERS" "$REPLY")
            return 0
        elif [ "$REPLY" -eq "$manual_index" ]; then
            manual_koreader && return 0
        elif [ "$REPLY" -eq "$quit_index" ]; then
            info "Cancelled."
            exit 0
        else
            info "Invalid choice."
        fi
    done
}

archive_names_are_safe() {
    awk '
        {
            name = $0
            if (name ~ /^\// || name ~ /^[A-Za-z]:/) exit 10
            count = split(name, parts, "/")
            for (i = 1; i <= count; i++) {
                if (parts[i] == "..") exit 11
            }
        }
    '
}

tar_archive_is_safe() {
    archive=$1
    case "$archive" in
        *.tar)
            names=$(tar -tf "$archive" 2>/dev/null) || return 1
            ;;
        *)
            names=$(tar -tzf "$archive" 2>/dev/null) || return 1
            ;;
    esac
    printf '%s\n' "$names" | archive_names_are_safe || return 1
    case "$archive" in
        *.tar)
            verbose=$(tar -tvf "$archive" 2>/dev/null) || return 1
            ;;
        *)
            verbose=$(tar -tvzf "$archive" 2>/dev/null) || return 1
            ;;
    esac
    if printf '%s\n' "$verbose" | awk 'substr($0, 1, 1) == "l" || substr($0, 1, 1) == "h" { found = 1 } END { exit found ? 0 : 1 }'; then
        return 1
    fi
    return 0
}

zip_archive_is_safe() {
    archive=$1
    if command -v unzip >/dev/null 2>&1; then
        names=$(unzip -Z1 "$archive" 2>/dev/null) || return 1
    elif command -v zipinfo >/dev/null 2>&1; then
        names=$(zipinfo -1 "$archive" 2>/dev/null) || return 1
    elif command -v bsdtar >/dev/null 2>&1; then
        names=$(bsdtar -tf "$archive" 2>/dev/null) || return 1
    else
        return 1
    fi
    printf '%s\n' "$names" | archive_names_are_safe || return 1
    if command -v zipinfo >/dev/null 2>&1; then
        if zipinfo -l "$archive" 2>/dev/null | awk 'NR > 2 && substr($1, 1, 1) == "l" { found = 1 } END { exit found ? 0 : 1 }'; then
            return 1
        fi
    fi
    return 0
}

extract_archive() {
    archive=$1
    make_tmp_root
    extract_dir="$TMP_ROOT/extract.$$"
    mkdir -p "$extract_dir" || {
        err "Could not create a temporary extraction directory."
        exit 5
    }
    case "$archive" in
        *.tar.gz|*.tgz)
            if ! tar_archive_is_safe "$archive"; then
                err "The archive is invalid or contains unsafe entries or symbolic links: $archive"
                exit 5
            fi
            if tar -tf "$archive" 2>/dev/null | grep -E '/\.\./' >/dev/null 2>&1; then
                err "The archive is invalid or contains unsafe entries or symbolic links: $archive"
                exit 5
            fi
            tar -xzf "$archive" -C "$extract_dir" 2>/dev/null || {
                err "Could not extract the archive: $archive"
                exit 5
            }
            ;;
        *.tar)
            if ! tar_archive_is_safe "$archive"; then
                err "The archive is invalid or contains unsafe entries or symbolic links: $archive"
                exit 5
            fi
            if tar -tf "$archive" 2>/dev/null | grep -E '/\.\./' >/dev/null 2>&1; then
                err "The archive is invalid or contains unsafe entries or symbolic links: $archive"
                exit 5
            fi
            tar -xf "$archive" -C "$extract_dir" 2>/dev/null || {
                err "Could not extract the archive: $archive"
                exit 5
            }
            ;;
        *.zip)
            if ! zip_archive_is_safe "$archive"; then
                err "The archive is invalid or contains unsafe entries or symbolic links: $archive"
                exit 5
            fi
            if command -v unzip >/dev/null 2>&1; then
                unzip -q "$archive" -d "$extract_dir" 2>/dev/null || {
                    err "Could not extract the archive: $archive"
                    exit 5
                }
            elif command -v bsdtar >/dev/null 2>&1; then
                bsdtar -xf "$archive" -C "$extract_dir" 2>/dev/null || {
                    err "Could not extract the archive: $archive"
                    exit 5
                }
            else
                err "Extracting ZIP archives requires unzip or bsdtar."
                exit 5
            fi
            ;;
        *)
            err "Unsupported archive format: $archive"
            exit 5
            ;;
    esac
    if [ -n "$(find "$extract_dir" -type l -print 2>/dev/null)" ]; then
        err "The archive contains symbolic links: $archive"
        exit 5
    fi
    if [ -d "$extract_dir/$PLUGIN_NAME" ]; then
        SRC_DIR="$extract_dir/$PLUGIN_NAME"
    elif [ -f "$extract_dir/main.lua" ]; then
        SRC_DIR="$extract_dir"
    else
        err "The archive does not contain a $PLUGIN_NAME directory."
        exit 5
    fi
    if [ ! -f "$SRC_DIR/main.lua" ] || [ ! -f "$SRC_DIR/_meta.lua" ]; then
        err "The archive does not contain a complete $PLUGIN_NAME directory."
        exit 5
    fi
}

download_failure() {
    err "Could not download the Lessons plugin. Check your internet connection or run the installer again with --source <path> (Windows: -Source <path>)."
    exit 5
}

download_plugin() {
    make_tmp_root
    archive="$TMP_ROOT/$PLUGIN_NAME.tar.gz"
    if [ -n "$VERSION_TAG" ]; then
        url="$REPO_URL/releases/download/$VERSION_TAG/$PLUGIN_NAME.tar.gz"
    else
        url="$REPO_URL/releases/latest/download/$PLUGIN_NAME.tar.gz"
    fi
    info "Downloading $url"
    if command -v curl >/dev/null 2>&1; then
        curl -fL --retry 2 -o "$archive" "$url" || download_failure
    elif command -v wget >/dev/null 2>&1; then
        wget -O "$archive" "$url" || download_failure
    else
        err "Neither curl nor wget is available."
        download_failure
    fi
    extract_archive "$archive"
}

resolve_source() {
    if [ -n "$SOURCE_ARG" ]; then
        if [ -L "$SOURCE_ARG" ]; then
            err "The source directory must not be a symbolic link."
            exit 1
        fi
        if [ -d "$SOURCE_ARG" ]; then
            if [ -f "$SOURCE_ARG/main.lua" ]; then
                SRC_DIR=$(canonical_path "$SOURCE_ARG") || {
                    err "Cannot access source: $SOURCE_ARG"
                    exit 1
                }
            elif [ -L "$SOURCE_ARG/$PLUGIN_NAME" ]; then
                err "The source directory must not be a symbolic link."
                exit 1
            elif [ -f "$SOURCE_ARG/$PLUGIN_NAME/main.lua" ]; then
                SRC_DIR=$(canonical_path "$SOURCE_ARG/$PLUGIN_NAME") || {
                    err "Cannot access source: $SOURCE_ARG"
                    exit 1
                }
            else
                err "Source directory does not contain main.lua: $SOURCE_ARG"
                exit 1
            fi
        else
            extract_archive "$SOURCE_ARG"
        fi
        return 0
    fi
    script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd -P)
    for candidate in "$script_dir/$PLUGIN_NAME" "$script_dir/../$PLUGIN_NAME" "$PWD/$PLUGIN_NAME"; do
        if [ -L "$candidate" ]; then
            err "The source directory must not be a symbolic link."
            exit 1
        fi
        if [ -d "$candidate" ] && [ -f "$candidate/main.lua" ]; then
            SRC_DIR=$(canonical_path "$candidate") || {
                err "Cannot access source: $candidate"
                exit 1
            }
            return 0
        fi
    done
    download_plugin
}

handle_write_error() {
    message=$1
    case "$message" in
        *"Read-only file system"*|*"Read-only"*)
            err "The destination filesystem is read-only."
            ;;
        *"Permission denied"*|*"Operation not permitted"*)
            err "Permission denied. The installer needs write access to the selected device."
            ;;
        *"No space left on device"*|*"No space left"*)
            err "The destination device is full."
            ;;
        *"No such file or directory"*)
            err "The device is no longer connected."
            ;;
        *)
            err "Could not write to the device: $message"
            ;;
    esac
    err "Reconnect the device and try again."
    exit 4
}

install_plugin() {
    plugins_dir="$KOREADER_DIR/plugins"
    dest="$plugins_dir/$PLUGIN_NAME"
    if [ -e "$dest" ] || [ -L "$dest" ]; then
        info "Lessons plugin is already installed at $dest."
        if [ "$FORCE" -eq 1 ]; then
            info "Replacing the existing installation."
        elif ! confirm_default_no "Replace it?"; then
            info "Keeping the existing installation."
            exit 3
        fi
    fi
    if [ "$ASSUME_YES" -eq 0 ]; then
        info "Install to: $dest"
        if ! confirm_default_yes "Proceed?"; then
            info "Cancelled."
            exit 0
        fi
    fi
    resolve_source
    if [ -L "$SRC_DIR" ]; then
        err "The source directory must not be a symbolic link."
        exit 1
    fi
    if [ -n "$(find "$SRC_DIR" -type l -print 2>/dev/null)" ]; then
        err "The source contains symbolic links. Refusing to install."
        exit 1
    fi
    if [ "$DRY_RUN" -eq 1 ]; then
        info "Dry run: would install $SRC_DIR to $dest."
        info "Dry run: no changes were made."
        exit 0
    fi
    if [ ! -d "$plugins_dir" ]; then
        message=$(mkdir -p "$plugins_dir" 2>&1) || handle_write_error "$message"
    fi
    DEST_TMP="$plugins_dir/.$PLUGIN_NAME.tmp.$$"
    rm -rf "$DEST_TMP" 2>/dev/null || true
    message=$(mkdir "$DEST_TMP" 2>&1) || {
        DEST_TMP=""
        handle_write_error "$message"
    }
    if ! message=$(cp -R "$SRC_DIR/." "$DEST_TMP/" 2>&1); then
        rm -rf "$DEST_TMP"
        DEST_TMP=""
        handle_write_error "$message"
    fi
    for required in main.lua _meta.lua lib/lessonsformat.lua; do
        if [ ! -f "$DEST_TMP/$required" ]; then
            err "Installation verification failed: missing $required."
            rm -rf "$DEST_TMP"
            DEST_TMP=""
            exit 4
        fi
    done
    if [ -e "$dest" ] || [ -L "$dest" ]; then
        backup="$plugins_dir/.$PLUGIN_NAME.bak.$$"
        rm -rf "$backup" 2>/dev/null || true
        message=$(mv "$dest" "$backup" 2>&1) || {
            rm -rf "$DEST_TMP"
            DEST_TMP=""
            handle_write_error "$message"
        }
        BACKUP_PATH=$backup
        BACKUP_ORIGINAL=$dest
        message=$(mv "$DEST_TMP" "$dest" 2>&1) || {
            if mv "$backup" "$dest" 2>/dev/null; then
                BACKUP_PATH=""
            fi
            rm -rf "$DEST_TMP"
            DEST_TMP=""
            handle_write_error "$message"
        }
        DEST_TMP=""
        if rm -rf "$backup" 2>/dev/null; then
            BACKUP_PATH=""
        fi
    else
        message=$(mv "$DEST_TMP" "$dest" 2>&1) || {
            rm -rf "$DEST_TMP"
            DEST_TMP=""
            handle_write_error "$message"
        }
        DEST_TMP=""
    fi
    info "Lessons plugin installed to: $dest"
    info "Safely eject or unmount the device before disconnecting it."
}

main() {
    parse_args "$@"
    info "Lessons plugin installer $INSTALLER_VERSION"
    info "Target: $PLUGIN_NAME for KOReader"
    info ""
    if [ -n "$KOREADER_ARG" ]; then
        KOREADER_DIR=$(canonical_path "$KOREADER_ARG") || {
            err "Cannot access KOReader path: $KOREADER_ARG"
            exit 1
        }
        if ! validate_koreader_root "$KOREADER_DIR"; then
            info "KOReader is not found on this device."
            info "Install KOReader first: https://github.com/koreader/koreader"
            exit 2
        fi
    else
        if [ -n "$DEVICE_ARG" ]; then
            DEVICE=$(canonical_path "$DEVICE_ARG") || {
                err "Cannot access device path: $DEVICE_ARG"
                exit 1
            }
        else
            select_device
        fi
        select_koreader "$DEVICE"
    fi
    install_plugin
}

main "$@"
