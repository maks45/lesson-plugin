[CmdletBinding()]
param(
    [string]$Device,
    [string]$Koreader,
    [string]$Source,
    [string]$Version,
    [switch]$Yes,
    [switch]$Force,
    [switch]$DryRun,
    [switch]$Help,
    [switch]$VersionInfo
)

$ErrorActionPreference = 'Stop'
$InstallerVersion = '1.0.0'
$PluginName = 'lessons.koplugin'
$RepoUrl = 'https://github.com/maks45/lesson-plugin'

$script:DeviceArg = $Device
$script:KoreaderArg = $Koreader
$script:SourceArg = $Source
$script:VersionTag = $Version
$script:AssumeYes = [bool]$Yes
$script:ForceReplace = [bool]$Force
$script:DryRun = [bool]$DryRun
$script:DevicePath = $null
$script:KoreaderPath = $null
$script:KoreaderMarker = $null
$script:DestTmp = $null
$script:BackupPath = $null
$script:BackupOriginal = $null
$script:TempDirs = @()
$script:ExitCode = 0

function Write-Info {
    param([string]$Message = '')
    Write-Host $Message
}

function Write-Err {
    param([string]$Message)
    [Console]::Error.WriteLine($Message)
}

function Stop-Installer {
    param([int]$Code, [string]$Message = '')
    if ($Message) {
        Write-Info $Message
    }
    $script:ExitCode = $Code
    throw [System.OperationCanceledException]::new('installer-stop')
}

function Show-Usage {
    Write-Info @'
Usage: install-windows.ps1 [options]

Options:
  -Device PATH         use a device root directly
  -Koreader PATH       use a KOReader root directly
  -Source PATH         use a local lessons.koplugin directory or archive
  -Version TAG         download a specific release tag instead of latest
  -Yes                 accept detected values and confirmations
  -Force               replace an existing lessons.koplugin
  -DryRun              print actions without writing
  -Help                show this help
  -VersionInfo         show installer version
'@
}

function Get-CanonicalPath {
    param([string]$Path)
    return (Resolve-Path -LiteralPath $Path).Path
}

function New-TempDirectory {
    $path = Join-Path ([System.IO.Path]::GetTempPath()) ('lessons-installer.' + [System.Guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $path -Force | Out-Null
    $script:TempDirs += $path
    return $path
}

function Read-Answer {
    param([string]$Prompt)
    try {
        return Read-Host $Prompt
    } catch {
        return $null
    }
}

function Confirm-YesDefault {
    param([string]$Question)
    $answer = Read-Answer "$Question [Y/n]"
    if ($null -eq $answer) {
        return $false
    }
    if ([string]::IsNullOrWhiteSpace($answer)) {
        return $true
    }
    return ($answer -match '^(?i)y(es)?$')
}

function Confirm-NoDefault {
    param([string]$Question)
    $answer = Read-Answer "$Question [y/N]"
    if ($null -eq $answer) {
        return $false
    }
    return ($answer -match '^(?i)y(es)?$')
}

function Get-Devices {
    $result = @()
    foreach ($drive in [System.IO.DriveInfo]::GetDrives()) {
        try {
            if (-not $drive.IsReady) {
                continue
            }
            if ($drive.DriveType -ne [System.IO.DriveType]::Removable -and $drive.DriveType -ne [System.IO.DriveType]::Fixed) {
                continue
            }
            $root = $drive.RootDirectory.FullName
            if ($root.TrimEnd('\') -ieq $env:SystemDrive.TrimEnd('\')) {
                continue
            }
            $result += [pscustomobject]@{
                Path = $root
                Label = $drive.VolumeLabel
                Free = $drive.AvailableFreeSpace
            }
        } catch {
            continue
        }
    }
    return $result
}

function Format-Device {
    param($Device)
    $label = $Device.Label
    if ([string]::IsNullOrWhiteSpace($label)) {
        $label = 'no label'
    }
    $freeGb = [math]::Round($Device.Free / 1073741824, 1)
    return ('{0} ({1}, {2} GB free)' -f $Device.Path, $label, $freeGb)
}

function Read-ManualDevice {
    $answer = Read-Answer 'Device path'
    if ($null -eq $answer -or [string]::IsNullOrWhiteSpace($answer)) {
        return $false
    }
    if (-not (Test-Path -LiteralPath $answer -PathType Container)) {
        Write-Err "Not a directory: $answer"
        return $false
    }
    try {
        $script:DevicePath = Get-CanonicalPath $answer
    } catch {
        Write-Err "Cannot access: $answer"
        return $false
    }
    return $true
}

function Select-Device {
    while ($true) {
        $devices = @(Get-Devices)
        if ($devices.Count -eq 0) {
            Write-Info 'No mounted devices found. Connect your e-reader with a USB cable and make sure it is mounted, then try again.'
            Write-Info ''
            Write-Info '1) Rescan'
            Write-Info '2) Enter device path manually'
            Write-Info '3) Quit'
            $answer = Read-Answer 'Choose an option [1-3]'
            if ($null -eq $answer -or $answer -eq '3' -or [string]::IsNullOrWhiteSpace($answer)) {
                Write-Info 'Cancelled.'
                return $false
            }
            if ($answer -eq '1') {
                continue
            }
            if ($answer -eq '2') {
                if (Read-ManualDevice) {
                    return $true
                }
                continue
            }
            Write-Info 'Invalid choice.'
            continue
        }
        Write-Info 'Mounted devices:'
        $index = 1
        foreach ($item in $devices) {
            Write-Info ("  {0}) {1}" -f $index, (Format-Device $item))
            $index++
        }
        $manualIndex = $index
        $quitIndex = $index + 1
        Write-Info "  $manualIndex) Enter device path manually"
        Write-Info "  $quitIndex) Quit"
        $answer = Read-Answer "Choose a device [1-$quitIndex]"
        if ($null -eq $answer -or [string]::IsNullOrWhiteSpace($answer)) {
            Write-Info 'Cancelled.'
            return $false
        }
        if ($answer -notmatch '^\d+$') {
            Write-Info 'Invalid choice.'
            continue
        }
        $number = [int]$answer
        if ($number -ge 1 -and $number -lt $manualIndex) {
            $script:DevicePath = $devices[$number - 1].Path
            return $true
        }
        if ($number -eq $manualIndex) {
            if (Read-ManualDevice) {
                return $true
            }
            continue
        }
        if ($number -eq $quitIndex) {
            Write-Info 'Cancelled.'
            return $false
        }
        Write-Info 'Invalid choice.'
    }
}

function Get-KoreaderMarker {
    param([string]$Path)
    if (Test-Path -LiteralPath (Join-Path $Path 'koreader.sh') -PathType Leaf) {
        return 'koreader.sh'
    }
    if (Test-Path -LiteralPath (Join-Path $Path 'koreader.appimage') -PathType Leaf) {
        return 'koreader.appimage'
    }
    if (Test-Path -LiteralPath (Join-Path $Path 'koreader') -PathType Leaf) {
        return 'koreader'
    }
    return $null
}

function Get-KoreaderRootInfo {
    param([string]$Path)
    $marker = Get-KoreaderMarker $Path
    if (-not $marker) {
        if (Test-Path -LiteralPath (Join-Path $Path 'plugins') -PathType Container) {
            $marker = 'plugins/ (existing installation)'
        }
    }
    if (-not $marker) {
        return $null
    }
    return [pscustomobject]@{
        Path = $Path
        Marker = $marker
    }
}

function Get-KoreaderInstallations {
    param([string]$DeviceRoot)
    $candidates = @()
    $candidates += $DeviceRoot
    foreach ($sub in @('koreader', '.adds\koreader', 'applications\koreader', 'system\koreader')) {
        $candidates += (Join-Path $DeviceRoot $sub)
    }
    foreach ($base in @('.adds', 'applications', 'system')) {
        $basePath = Join-Path $DeviceRoot $base
        if (Test-Path -LiteralPath $basePath -PathType Container) {
            foreach ($child in @(Get-ChildItem -LiteralPath $basePath -Directory -ErrorAction SilentlyContinue)) {
                $candidates += (Join-Path $child.FullName 'koreader')
            }
        }
    }
    $seen = @{}
    $result = @()
    foreach ($candidate in $candidates) {
        if (-not (Test-Path -LiteralPath $candidate -PathType Container)) {
            continue
        }
        $resolved = Get-CanonicalPath $candidate
        $key = $resolved.ToLowerInvariant()
        if ($seen.ContainsKey($key)) {
            continue
        }
        $seen[$key] = $true
        $info = Get-KoreaderRootInfo -Path $resolved
        if ($info) {
            $result += $info
        }
    }
    return $result
}

function Read-ManualKoreader {
    $answer = Read-Answer 'KOReader path'
    if ($null -eq $answer -or [string]::IsNullOrWhiteSpace($answer)) {
        return $false
    }
    if (-not (Test-Path -LiteralPath $answer -PathType Container)) {
        Write-Err "Not a directory: $answer"
        return $false
    }
    try {
        $path = Get-CanonicalPath $answer
    } catch {
        Write-Err "Cannot access: $answer"
        return $false
    }
    $info = Get-KoreaderRootInfo -Path $path
    if (-not $info) {
        Write-Info 'KOReader is not found on this device.'
        Write-Info 'Install KOReader first: https://github.com/koreader/koreader'
        return $false
    }
    $script:KoreaderPath = $path
    $script:KoreaderMarker = $info.Marker
    return $true
}

function Select-Koreader {
    param([string]$DeviceRoot)
    while ($true) {
        $found = @(Get-KoreaderInstallations -DeviceRoot $DeviceRoot)
        if ($found.Count -eq 0) {
            Write-Info 'KOReader is not found on this device.'
            Write-Info 'Install KOReader first: https://github.com/koreader/koreader'
            Write-Info ''
            Write-Info '1) Rescan'
            Write-Info '2) Enter KOReader path manually'
            Write-Info '3) Quit'
            $answer = Read-Answer 'Choose an option [1-3]'
            if ($null -eq $answer -or $answer -eq '3' -or [string]::IsNullOrWhiteSpace($answer)) {
                Stop-Installer 2 'Cancelled.'
            }
            if ($answer -eq '1') {
                continue
            }
            if ($answer -eq '2') {
                if (Read-ManualKoreader) {
                    return $true
                }
                continue
            }
            Write-Info 'Invalid choice.'
            continue
        }
        if ($found.Count -eq 1) {
            Write-Info ("Found KOReader: {0} ({1})" -f $found[0].Path, $found[0].Marker)
            if ($script:AssumeYes -or (Confirm-YesDefault 'Use this installation?')) {
                $script:KoreaderPath = $found[0].Path
                $script:KoreaderMarker = $found[0].Marker
                return $true
            }
            Write-Info 'Cancelled.'
            return $false
        }
        Write-Info 'Multiple KOReader installations found:'
        $index = 1
        foreach ($item in $found) {
            Write-Info ("  {0}) {1} ({2})" -f $index, $item.Path, $item.Marker)
            $index++
        }
        $manualIndex = $index
        $quitIndex = $index + 1
        Write-Info "  $manualIndex) Enter KOReader path manually"
        Write-Info "  $quitIndex) Quit"
        $answer = Read-Answer "Choose a KOReader installation [1-$quitIndex]"
        if ($null -eq $answer -or [string]::IsNullOrWhiteSpace($answer)) {
            Write-Info 'Cancelled.'
            return $false
        }
        if ($answer -notmatch '^\d+$') {
            Write-Info 'Invalid choice.'
            continue
        }
        $number = [int]$answer
        if ($number -ge 1 -and $number -lt $manualIndex) {
            $script:KoreaderPath = $found[$number - 1].Path
            $script:KoreaderMarker = $found[$number - 1].Marker
            return $true
        }
        if ($number -eq $manualIndex) {
            if (Read-ManualKoreader) {
                return $true
            }
            continue
        }
        if ($number -eq $quitIndex) {
            Write-Info 'Cancelled.'
            return $false
        }
        Write-Info 'Invalid choice.'
    }
}

function Test-ArchiveEntryName {
    param([string]$Name)
    if ([string]::IsNullOrEmpty($Name)) {
        return $false
    }
    if ($Name.StartsWith('/') -or $Name.StartsWith('\') -or $Name -match '^[A-Za-z]:') {
        return $false
    }
    foreach ($part in ($Name -split '[\\/]')) {
        if ($part -eq '..') {
            return $false
        }
    }
    return $true
}

function Expand-PluginArchive {
    param([string]$ArchivePath)
    $temp = New-TempDirectory
    $extractDir = Join-Path $temp 'extract'
    if ($ArchivePath -match '\.zip$') {
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        try {
            $zip = [System.IO.Compression.ZipFile]::OpenRead($ArchivePath)
        } catch {
            Stop-Installer 5 "Could not open the archive: $ArchivePath"
        }
        try {
            foreach ($entry in $zip.Entries) {
                if (-not (Test-ArchiveEntryName $entry.FullName)) {
                    Stop-Installer 5 "The archive contains unsafe entries: $ArchivePath"
                }
                $unixMode = ($entry.ExternalAttributes -shr 16) -band 0xF000
                if ($unixMode -eq 0xA000) {
                    Stop-Installer 5 "The archive contains symbolic links: $ArchivePath"
                }
            }
        } finally {
            $zip.Dispose()
        }
        try {
            [System.IO.Compression.ZipFile]::ExtractToDirectory($ArchivePath, $extractDir)
        } catch {
            Stop-Installer 5 "Could not extract the archive: $ArchivePath"
        }
    } elseif ($ArchivePath -match '\.(tar\.gz|tgz)$') {
        $tar = Get-Command tar.exe -ErrorAction SilentlyContinue
        if (-not $tar) {
            Stop-Installer 5 'Extracting .tar.gz archives requires tar.exe.'
        }
        New-Item -ItemType Directory -Path $extractDir -Force | Out-Null
        try {
            $names = & $tar.Source -tzf $ArchivePath
            if ($LASTEXITCODE -ne 0) {
                Stop-Installer 5 "Could not read the archive: $ArchivePath"
            }
            foreach ($name in $names) {
                if (-not (Test-ArchiveEntryName $name)) {
                    Stop-Installer 5 "The archive contains unsafe entries: $ArchivePath"
                }
            }
            $verbose = & $tar.Source -tvzf $ArchivePath
            if ($LASTEXITCODE -ne 0) {
                Stop-Installer 5 "Could not read the archive: $ArchivePath"
            }
            foreach ($line in $verbose) {
                if ($line.Length -gt 0 -and ($line[0] -eq 'l' -or $line[0] -eq 'h')) {
                    Stop-Installer 5 "The archive contains symbolic links: $ArchivePath"
                }
            }
            & $tar.Source -xzf $ArchivePath -C $extractDir
            if ($LASTEXITCODE -ne 0) {
                Stop-Installer 5 "Could not extract the archive: $ArchivePath"
            }
        } catch [System.OperationCanceledException] {
            throw
        } catch {
            Stop-Installer 5 "Could not extract the archive: $ArchivePath"
        }
    } else {
        Stop-Installer 5 "Unsupported archive format: $ArchivePath"
    }
    $links = @(Get-ChildItem -LiteralPath $extractDir -Recurse -Force -ErrorAction SilentlyContinue | Where-Object { $_.Attributes -band [System.IO.FileAttributes]::ReparsePoint })
    if ($links.Count -gt 0) {
        Stop-Installer 5 "The archive contains symbolic links: $ArchivePath"
    }
    $nested = Join-Path $extractDir $PluginName
    if (Test-Path -LiteralPath (Join-Path $nested 'main.lua') -PathType Leaf) {
        return $nested
    }
    if (Test-Path -LiteralPath (Join-Path $extractDir 'main.lua') -PathType Leaf) {
        return $extractDir
    }
    Stop-Installer 5 "The archive does not contain a $PluginName directory."
}

function Download-Plugin {
    $temp = New-TempDirectory
    $archive = Join-Path $temp "$PluginName.zip"
    if ($script:VersionTag) {
        $url = "$RepoUrl/releases/download/$($script:VersionTag)/$PluginName.zip"
    } else {
        $url = "$RepoUrl/releases/latest/download/$PluginName.zip"
    }
    Write-Info "Downloading $url"
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        Invoke-WebRequest -Uri $url -OutFile $archive -UseBasicParsing -ErrorAction Stop
    } catch {
        Stop-Installer 5 'Could not download the Lessons plugin. Check your internet connection or run the installer again with --source <path> (Windows: -Source <path>).'
    }
    return Expand-PluginArchive -ArchivePath $archive
}

function Resolve-PluginSource {
    if ($script:SourceArg) {
        $source = $script:SourceArg
        if (Test-Path -LiteralPath $source) {
            $sourceItem = Get-Item -LiteralPath $source -Force
            if ($sourceItem.Attributes -band [System.IO.FileAttributes]::ReparsePoint) {
                Stop-Installer 1 'The source directory must not be a symbolic link.'
            }
        }
        if (Test-Path -LiteralPath $source -PathType Container) {
            if (Test-Path -LiteralPath (Join-Path $source 'main.lua') -PathType Leaf) {
                return Get-CanonicalPath $source
            }
            $nested = Join-Path $source $PluginName
            if (Test-Path -LiteralPath (Join-Path $nested 'main.lua') -PathType Leaf) {
                return Get-CanonicalPath $nested
            }
            throw "Source directory does not contain main.lua: $source"
        }
        if (Test-Path -LiteralPath $source -PathType Leaf) {
            return Expand-PluginArchive -ArchivePath $source
        }
        throw "Source not found: $source"
    }
    $scriptDir = $PSScriptRoot
    $candidates = @(
        (Join-Path $scriptDir $PluginName),
        (Join-Path (Split-Path -Parent $scriptDir) $PluginName),
        (Join-Path (Get-Location).Path $PluginName)
    )
    foreach ($candidate in $candidates) {
        if (Test-Path -LiteralPath (Join-Path $candidate 'main.lua') -PathType Leaf) {
            return Get-CanonicalPath $candidate
        }
    }
    return Download-Plugin
}

function Handle-WriteError {
    param([string]$Message)
    if ($Message -match 'Read-only|read-only') {
        Write-Err 'The destination filesystem is read-only.'
    } elseif ($Message -match 'denied|Unauthorized|permission') {
        Write-Err 'Permission denied. The installer needs write access to the selected device.'
    } elseif ($Message -match 'No space|not enough space|disk full|Disk full') {
        Write-Err 'The destination device is full.'
    } elseif ($Message -match 'not found|does not exist|Cannot find') {
        Write-Err 'The device is no longer connected.'
    } else {
        Write-Err "Could not write to the device: $Message"
    }
    Stop-Installer 4 'Reconnect the device and try again.'
}

function Install-Plugin {
    $pluginsDir = Join-Path $script:KoreaderPath 'plugins'
    $dest = Join-Path $pluginsDir $PluginName
    if (Test-Path -LiteralPath $dest) {
        Write-Info "Lessons plugin is already installed at $dest."
        if ($script:ForceReplace) {
            Write-Info 'Replacing the existing installation.'
        } elseif (-not (Confirm-NoDefault 'Replace it?')) {
            Write-Info 'Keeping the existing installation.'
            Stop-Installer 3
        }
    }
    if (-not $script:AssumeYes) {
        Write-Info "Install to: $dest"
        if (-not (Confirm-YesDefault 'Proceed?')) {
            Write-Info 'Cancelled.'
            Stop-Installer 0
        }
    }
    $source = Resolve-PluginSource
    $sourceItem = Get-Item -LiteralPath $source -Force
    if ($sourceItem.Attributes -band [System.IO.FileAttributes]::ReparsePoint) {
        Stop-Installer 1 'The source directory must not be a symbolic link.'
    }
    $links = @(Get-ChildItem -LiteralPath $source -Recurse -Force -ErrorAction SilentlyContinue | Where-Object { $_.Attributes -band [System.IO.FileAttributes]::ReparsePoint })
    if ($links.Count -gt 0) {
        Stop-Installer 1 'The source contains symbolic links. Refusing to install.'
    }
    if ($script:DryRun) {
        Write-Info "Dry run: would install $source to $dest."
        Write-Info 'Dry run: no changes were made.'
        Stop-Installer 0
    }
    try {
        if (-not (Test-Path -LiteralPath $pluginsDir -PathType Container)) {
            New-Item -ItemType Directory -Path $pluginsDir -Force -ErrorAction Stop | Out-Null
        }
    } catch {
        Handle-WriteError $_.Exception.Message
    }
    $temp = Join-Path $pluginsDir ('.' + $PluginName + '.tmp.' + $PID)
    $script:DestTmp = $temp
    if (Test-Path -LiteralPath $temp) {
        Remove-Item -LiteralPath $temp -Recurse -Force -ErrorAction SilentlyContinue
    }
    try {
        New-Item -ItemType Directory -Path $temp -ErrorAction Stop | Out-Null
        foreach ($item in @(Get-ChildItem -LiteralPath $source -Force)) {
            Copy-Item -LiteralPath $item.FullName -Destination $temp -Recurse -Force -ErrorAction Stop
        }
    } catch {
        Remove-Item -LiteralPath $temp -Recurse -Force -ErrorAction SilentlyContinue
        $script:DestTmp = $null
        Handle-WriteError $_.Exception.Message
    }
    foreach ($required in @('main.lua', '_meta.lua', (Join-Path 'lib' 'lessonsformat.lua'))) {
        if (-not (Test-Path -LiteralPath (Join-Path $temp $required) -PathType Leaf)) {
            Remove-Item -LiteralPath $temp -Recurse -Force -ErrorAction SilentlyContinue
            $script:DestTmp = $null
            Stop-Installer 4 "Installation verification failed: missing $required."
        }
    }
    try {
        if (Test-Path -LiteralPath $dest) {
            $backup = Join-Path $pluginsDir ('.' + $PluginName + '.bak.' + $PID)
            if (Test-Path -LiteralPath $backup) {
                Remove-Item -LiteralPath $backup -Recurse -Force -ErrorAction SilentlyContinue
            }
            $script:BackupPath = $backup
            $script:BackupOriginal = $dest
            Move-Item -LiteralPath $dest -Destination $backup -ErrorAction Stop
            try {
                Move-Item -LiteralPath $temp -Destination $dest -ErrorAction Stop
            } catch {
                try {
                    Move-Item -LiteralPath $backup -Destination $dest -ErrorAction Stop
                    $script:BackupPath = $null
                } catch {
                }
                throw
            }
            $script:DestTmp = $null
            try {
                Remove-Item -LiteralPath $backup -Recurse -Force -ErrorAction Stop
                $script:BackupPath = $null
            } catch {
            }
        } else {
            Move-Item -LiteralPath $temp -Destination $dest -ErrorAction Stop
            $script:DestTmp = $null
        }
    } catch [System.OperationCanceledException] {
        throw
    } catch {
        if ($script:DestTmp -and (Test-Path -LiteralPath $script:DestTmp)) {
            Remove-Item -LiteralPath $script:DestTmp -Recurse -Force -ErrorAction SilentlyContinue
        }
        $script:DestTmp = $null
        Handle-WriteError $_.Exception.Message
    }
    Write-Info "Lessons plugin installed to: $dest"
    Write-Info 'Safely eject or unmount the device before disconnecting it.'
}

function Invoke-Main {
    if ($Help) {
        Show-Usage
        return 0
    }
    if ($VersionInfo) {
        Write-Info "lessons.koplugin installer $InstallerVersion"
        return 0
    }
    Write-Info "Lessons plugin installer $InstallerVersion"
    Write-Info "Target: $PluginName for KOReader"
    Write-Info ''
    if ($script:KoreaderArg) {
        if (-not (Test-Path -LiteralPath $script:KoreaderArg -PathType Container)) {
            throw "KOReader path not found: $($script:KoreaderArg)"
        }
        $resolved = Get-CanonicalPath $script:KoreaderArg
        $info = Get-KoreaderRootInfo -Path $resolved
        if (-not $info) {
            Write-Info 'KOReader is not found on this device.'
            Write-Info 'Install KOReader first: https://github.com/koreader/koreader'
            return 2
        }
        $script:KoreaderPath = $resolved
        $script:KoreaderMarker = $info.Marker
    } else {
        if ($script:DeviceArg) {
            if (-not (Test-Path -LiteralPath $script:DeviceArg -PathType Container)) {
                throw "Device path not found: $($script:DeviceArg)"
            }
            $script:DevicePath = Get-CanonicalPath $script:DeviceArg
        } else {
            if (-not (Select-Device)) {
                return 0
            }
        }
        if (-not (Select-Koreader -DeviceRoot $script:DevicePath)) {
            return 0
        }
    }
    Install-Plugin
    return 0
}

function Cleanup {
    if ($script:BackupPath -and (Test-Path -LiteralPath $script:BackupPath)) {
        if (-not (Test-Path -LiteralPath $script:BackupOriginal)) {
            Move-Item -LiteralPath $script:BackupPath -Destination $script:BackupOriginal -ErrorAction SilentlyContinue
        } else {
            Remove-Item -LiteralPath $script:BackupPath -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
    if ($script:DestTmp -and (Test-Path -LiteralPath $script:DestTmp)) {
        Remove-Item -LiteralPath $script:DestTmp -Recurse -Force -ErrorAction SilentlyContinue
    }
    foreach ($dir in $script:TempDirs) {
        if (Test-Path -LiteralPath $dir) {
            Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}

try {
    $script:ExitCode = Invoke-Main
} catch [System.OperationCanceledException] {
} catch {
    Write-Err $_.Exception.Message
    $script:ExitCode = 1
} finally {
    Cleanup
}
exit $script:ExitCode
