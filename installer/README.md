# Lessons Plugin Installer

Console installers that copy the Lessons KOReader plugin into a KOReader
installation on a mounted device. No Python or graphical toolkit is required.

## Requirements

- macOS: `/bin/sh`, `curl` or `wget`, and `tar`.
- Linux: `sh`, `curl` or `wget`, and `tar`. `unzip` or `bsdtar` is required
  only when installing from a ZIP archive.
- Windows: Windows PowerShell 5.1 or newer. `tar.exe` is required only when
  installing from a `.tar.gz` archive.

MTP-only Android devices that do not expose a normal filesystem mount are not
supported. Connect the device in a mode that gives it a drive letter or mount
point.

## Download and run

Download the script for your platform from the
[latest release](https://github.com/maks45/lesson-plugin/releases/latest).

### macOS

```sh
bash ~/Downloads/install-macos.sh
```

### Linux

```sh
bash ~/Downloads/install-linux.sh
```

### Windows

Double-click `install-windows.cmd`, or run:

```powershell
powershell -ExecutionPolicy Bypass -File .\install-windows.ps1
```

## Interactive flow

1. The installer prints its version and target plugin.
2. It lists the mounted devices and asks you to choose one by number. Manual
   path entry and quit are available.
3. It scans the selected device for KOReader installations.
4. If none are found, it prints:
   `KOReader is not found on this device.`
   and:
   `Install KOReader first: https://github.com/koreader/koreader`
   You can rescan, enter a KOReader path manually, or quit.
5. If one installation is found, the installer shows its path and marker and
   asks for confirmation.
6. If multiple installations are found, it lists their paths and markers and
   asks you to choose one.
7. If `lessons.koplugin` is already installed, it prints
   `Lessons plugin is already installed at <path>.` and asks
   `Replace it? [y/N]`, defaulting to No.
8. It asks for final confirmation before writing.
9. It copies into a temporary sibling directory, verifies required files, and
   moves the plugin into place.
10. It prints the installed path and reminds you to eject or unmount safely.

The installer never runs `sudo` and never ejects or unmounts the device.

## Options

POSIX scripts (`install-macos.sh`, `install-linux.sh`):

```text
--device PATH        use a device root directly
--koreader PATH      use a KOReader root directly
--source PATH        use a local lessons.koplugin directory or archive
--version TAG        download a specific release tag instead of latest
--yes                accept detected values and confirmations
--force              replace an existing lessons.koplugin
--dry-run            print actions without writing
-h, --help
--version-info
```

Windows (`install-windows.ps1`):

```text
-Device PATH
-Koreader PATH
-Source PATH
-Version TAG
-Yes
-Force
-DryRun
-Help
-VersionInfo
```

Exit codes:

- `0` success, or user cancelled without changes
- `1` usage or validation error
- `2` KOReader not found
- `3` already installed and kept
- `4` permission, copy, or verification failure
- `5` plugin download or extraction failure

## Messages

No mounted devices:

```text
No mounted devices found. Connect your e-reader with a USB cable and make sure it is mounted, then try again.
```

KOReader not found:

```text
KOReader is not found on this device.
Install KOReader first: https://github.com/koreader/koreader
```

Already installed:

```text
Lessons plugin is already installed at <path>.
```

Permission denied:

```text
Permission denied. The installer needs write access to the selected device.
```

Read-only destination:

```text
The destination filesystem is read-only.
```

Success:

```text
Lessons plugin installed to: <path>
Safely eject or unmount the device before disconnecting it.
```

Download failure:

```text
Could not download the Lessons plugin. Check your internet connection or run the installer again with --source <path> (Windows: -Source <path>).
```

## Troubleshooting

### No devices detected

Connect the e-reader with a USB cable and choose a mode that mounts it as a
filesystem. Use the manual path option or pass `--device` / `-Device` if the
device is mounted in a non-standard location.

### KOReader not found

Install KOReader from
[https://github.com/koreader/koreader](https://github.com/koreader/koreader),
then rescan. If KOReader is installed in a non-standard layout, choose the
manual KOReader path option or pass `--koreader` / `-Koreader`.

### Permission denied

The installer needs write access to the selected device. Check the mount
options and file ownership. The installer never uses `sudo`.

### Read-only destination

Remount the device with write access. Some devices expose a read-only
filesystem while locked or while connected in a restricted USB mode.

### macOS Gatekeeper or quarantine

If macOS blocks the downloaded script, remove the quarantine attribute:

```sh
xattr -d com.apple.quarantine ~/Downloads/install-macos.sh
```

### Windows execution policy

Use the `install-windows.cmd` wrapper, which launches PowerShell with
`-ExecutionPolicy Bypass`. You can also run the PowerShell script directly:

```powershell
powershell -ExecutionPolicy Bypass -File .\install-windows.ps1
```

### MTP devices

MTP-only Android devices without a drive letter are not supported. Use a
device mode that exposes a normal filesystem mount.

### Device disconnects during installation

The installer removes temporary files and asks you to reconnect and try
again. Reconnect the device, confirm it is mounted, and rerun the installer.

## Development

Run an installer from a repository checkout:

```sh
sh installer/install-macos.sh
sh installer/install-linux.sh
```

The scripts use a local `lessons.koplugin/` next to the repository when no
`--source` is supplied. To test without a real device, use a temporary
directory as the device and pass `--source` explicitly:

```sh
sh installer/install-macos.sh --device /tmp/fake-device --source lessons.koplugin --yes
```

Run the POSIX smoke tests:

```sh
sh installer/tests/smoke.sh
```

The smoke tests use temporary fake devices and never touch real devices or
download from the network. They set the internal
`LESSONS_INSTALLER_SCAN_DIRS` environment variable to control device
detection.

## Release packaging

Create the release archives without Python:

```sh
sh installer/package.sh
```

This writes:

- `dist/lessons.koplugin.tar.gz`
- `dist/lessons.koplugin.zip`

Both archives contain a top-level `lessons.koplugin/` directory.

Release checklist:

1. Run the Lua syntax check.
2. Run `installer/tests/smoke.sh`.
3. Run `installer/package.sh`.
4. Create a tag and GitHub release.
5. Upload `lessons.koplugin.tar.gz` and `lessons.koplugin.zip`.
6. Attach `install-macos.sh`, `install-linux.sh`, `install-windows.ps1`, and
   `install-windows.cmd` as release downloads.

Do not commit the generated archives; `dist/` is ignored by Git.

## Release workflow

Every `vMAJOR.MINOR.PATCH` tag pushed to `main` creates a GitHub release
automatically. The release contains:

- `lessons-plugin-<version>.zip` — universal archive with all platform
  installers (`install-macos.sh`, `install-linux.sh`,
  `install-windows.ps1`, `install-windows.cmd`) and the complete
  `lessons.koplugin/` tree.
- `lessons.koplugin.tar.gz` — payload for POSIX installer auto-download.
- `lessons.koplugin.zip` — payload for Windows installer auto-download.
- `SHA256SUMS` — checksums for the above assets.

The workflow runs on `ubuntu-latest`, validates the tag commit is on `main`,
builds the archives with `installer/package.sh`, and uses the `gh` CLI to
create or update the release and upload assets. A single universal ZIP is
published so a user can download one archive and install the plugin without
cloning the repository.

Payload asset names (`lessons.koplugin.tar.gz` and `lessons.koplugin.zip`)
are a stable contract used by the standalone installer scripts and must not
change without a coordinated installer update.

Tags on feature branches do not create releases; the workflow verifies that the
tagged commit is reachable from `main` before proceeding.

Maintainer release steps:

1. Merge the release workflow and packaging changes to `main`.
2. Create and push an annotated version tag on `main` (e.g. `v1.2.3`).
3. Wait for the Release workflow to complete.
4. Verify the release assets and checksums on the GitHub release page.
5. Optionally test a manual install from the downloaded ZIP.
