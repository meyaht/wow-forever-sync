# WoW Sync - graphical addon + settings sync between two PCs via a shared folder.
# Start it with "Start WoW Sync.bat" (kept in the same folder as this file).
# Settings are saved per PC in %APPDATA%\WoWSync\config.json.
# Each game version gets its own subfolder in the shared folder
# (e.g. WoWSync\_classic_era_) holding one sync.zip, so OneDrive syncs a
# single file and syncing one version never touches another.

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

$script:CfgDir      = Join-Path $env:APPDATA 'WoWSync'
$script:CfgFile     = Join-Path $script:CfgDir 'config.json'
$script:KeepBackups = 5
$script:State       = 'Idle'     # Idle | WaitStart | WaitExit | Flush
$script:Busy        = $false
$script:TempDir     = Join-Path $env:TEMP 'WoWSync'
if (-not (Test-Path $script:TempDir)) { New-Item -ItemType Directory -Path $script:TempDir | Out-Null }

# ---------------------------------------------------------------- config ----
function Load-Config {
    $cfg = @{ WowRoot = ''; Flavor = ''; Share = ''; LastSeen = @{} }
    foreach ($guess in @('C:\Program Files (x86)\World of Warcraft', 'C:\Program Files\World of Warcraft')) {
        if (Test-Path $guess) { $cfg.WowRoot = $guess; break }
    }
    if ($env:OneDrive) { $cfg.Share = Join-Path $env:OneDrive 'WoWSync' }
    if (Test-Path $script:CfgFile) {
        try {
            $saved = Get-Content -Raw $script:CfgFile | ConvertFrom-Json
            foreach ($k in @('WowRoot', 'Flavor', 'Share')) {
                if ($saved.$k) { $cfg[$k] = [string]$saved.$k }
            }
            if ($saved.LastSeen) {
                foreach ($prop in $saved.LastSeen.PSObject.Properties) { $cfg.LastSeen[$prop.Name] = [string]$prop.Value }
            }
        } catch { }
    }
    return $cfg
}

function Save-Config {
    $script:Cfg.WowRoot = $txtRoot.Text.Trim().TrimEnd('\')
    $script:Cfg.Flavor  = $cmbFlavor.Text.Trim()
    $script:Cfg.Share   = $txtShare.Text.Trim().TrimEnd('\')
    if (-not (Test-Path $script:CfgDir)) { New-Item -ItemType Directory -Path $script:CfgDir | Out-Null }
    $script:Cfg | ConvertTo-Json | Set-Content -Path $script:CfgFile -Encoding ASCII
}

# --------------------------------------------------------------- helpers ----
function Log([string]$msg) {
    $txtLog.AppendText(('{0}  {1}' -f (Get-Date -Format 'HH:mm:ss'), $msg) + [Environment]::NewLine)
}

function Get-Paths {
    # Returns a hashtable of paths, or $null (after telling the user what is wrong).
    Save-Config
    $root = $script:Cfg.WowRoot; $flavor = $script:Cfg.Flavor; $share = $script:Cfg.Share
    $problem = $null
    if (-not $root -or -not (Test-Path $root)) { $problem = 'The WoW folder does not exist. Use Browse to pick it.' }
    elseif (-not $flavor)                       { $problem = 'Pick the game version.' }
    elseif (-not (Test-Path (Join-Path $root $flavor))) { $problem = "The version folder '$flavor' was not found in the WoW folder." }
    elseif (-not $share)                        { $problem = 'Pick a shared folder.' }
    if ($problem) {
        [System.Windows.Forms.MessageBox]::Show($problem, 'WoW Sync', 'OK', 'Warning') | Out-Null
        return $null
    }
    $game = Join-Path $root $flavor
    return @{
        Game    = $game
        AddOns  = Join-Path $game 'Interface\AddOns'
        Account = Join-Path $game 'WTF\Account'
        Backups = Join-Path $game 'WTF_sync_backups'
        Flavor  = $flavor
        Share   = Join-Path $share $flavor
        Stamp   = Join-Path (Join-Path $share $flavor) 'last_push.txt'
        Zip     = Join-Path (Join-Path $share $flavor) 'sync.zip'
    }
}

function Test-GameRunning([string]$gameDir) {
    if (-not $gameDir) { return $false }
    $prefix = $gameDir.TrimEnd('\') + '\'
    $hit = Get-Process -ErrorAction SilentlyContinue | Where-Object {
        $_.Path -and $_.Path.StartsWith($prefix, [System.StringComparison]::OrdinalIgnoreCase)
    } | Select-Object -First 1
    return [bool]$hit
}

function Get-ShareStamp($p) {
    if (Test-Path $p.Stamp) {
        $line = Get-Content -Path $p.Stamp -TotalCount 1 -ErrorAction SilentlyContinue
        if ($line) { return ([string]$line).Trim() }
    }
    return ''
}

function Run-Robo([string]$src, [string]$dst, [string]$extra) {
    # Runs robocopy without freezing the window. Returns $true on success.
    $logFile = Join-Path $script:CfgDir 'last_robocopy.log'
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName        = 'robocopy.exe'
    $psi.Arguments       = ('"{0}" "{1}" {2} /R:2 /W:2 /MT:16 /NFL /NDL /NJH /NJS /NP /LOG:"{3}"' -f $src, $dst, $extra, $logFile)
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow  = $true
    $proc = [System.Diagnostics.Process]::Start($psi)
    while (-not $proc.HasExited) {
        [System.Windows.Forms.Application]::DoEvents()
        Start-Sleep -Milliseconds 100
    }
    $code = $proc.ExitCode
    $proc.Dispose()
    if ($code -ge 8) {
        Log "Copy FAILED (robocopy code $code). Details: $logFile"
        return $false
    }
    return $true
}

function Set-Busy([bool]$on) {
    $script:Busy = $on
    $idle = (-not $on) -and ($script:State -eq 'Idle')
    $btnPlay.Enabled = $idle
    $btnPull.Enabled = $idle
    $btnPush.Enabled = $idle
    $btnCancel.Enabled = (-not $on) -and ($script:State -ne 'Idle')
    $grpSettings.Enabled = $idle
}

function Get-LastSeen([string]$flavor) {
    if ($flavor -and $script:Cfg.LastSeen.ContainsKey($flavor)) { return $script:Cfg.LastSeen[$flavor] }
    return ''
}

function Refresh-Status {
    $share  = $txtShare.Text.Trim().TrimEnd('\')
    $flavor = $cmbFlavor.Text.Trim()
    if (-not $share -or -not $flavor) { $lblShare.Text = 'Shared copy:  pick a game version and shared folder'; return }
    $stamp = ''
    $f = Join-Path (Join-Path $share $flavor) 'last_push.txt'
    if (Test-Path $f) { $stamp = ([string](Get-Content -Path $f -TotalCount 1 -ErrorAction SilentlyContinue)).Trim() }
    if (-not $stamp) {
        $lblShare.Text = "Shared copy of ${flavor}:  nothing uploaded yet"
    } elseif ($stamp -eq (Get-LastSeen $flavor)) {
        $lblShare.Text = "Shared copy of ${flavor}:  $stamp   (this PC is up to date)"
    } else {
        $lblShare.Text = "Shared copy of ${flavor}:  $stamp   (newer than this PC)"
    }
}

function Fill-Flavors {
    $current = $cmbFlavor.Text
    $cmbFlavor.Items.Clear()
    $root = $txtRoot.Text.Trim()
    if ($root -and (Test-Path $root)) {
        Get-ChildItem -Path $root -Directory -Filter '_*_' -ErrorAction SilentlyContinue | ForEach-Object {
            $cmbFlavor.Items.Add($_.Name) | Out-Null
        }
    }
    if ($current) { $cmbFlavor.Text = $current }
    elseif ($cmbFlavor.Items.Count -eq 1) { $cmbFlavor.SelectedIndex = 0 }
}

# ---------------------------------------------------------- zip helpers ----
# The shared folder holds ONE zip per game version instead of thousands of
# loose files, so OneDrive only has to sync a single file.
# Heavy work (zip, unzip, hash) runs in a child PowerShell so the window
# stays responsive.

function Quote-PS([string]$s) { return "'" + $s.Replace("'", "''") + "'" }

function Run-Child([string]$code, [string]$what) {
    $errFile = Join-Path $script:CfgDir 'last_error.log'
    if (Test-Path $errFile) { Remove-Item $errFile -Force -ErrorAction SilentlyContinue }
    $wrapped = @"
`$ErrorActionPreference = 'Stop'
try {
$code
    exit 0
} catch {
    `$_ | Out-String | Set-Content -Path $(Quote-PS $errFile)
    exit 1
}
"@
    $enc = [Convert]::ToBase64String([System.Text.Encoding]::Unicode.GetBytes($wrapped))
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName        = 'powershell.exe'
    $psi.Arguments       = "-NoProfile -ExecutionPolicy Bypass -EncodedCommand $enc"
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow  = $true
    $proc = [System.Diagnostics.Process]::Start($psi)
    while (-not $proc.HasExited) {
        [System.Windows.Forms.Application]::DoEvents()
        Start-Sleep -Milliseconds 100
    }
    $exit = $proc.ExitCode
    $proc.Dispose()
    if ($exit -ne 0) {
        Log "$what FAILED. Details: $errFile"
        return $false
    }
    return $true
}

function Get-ZipHash([string]$zip) {
    # Returns "<sha256> <bytes>", or '' on failure.
    $out = Join-Path $script:TempDir 'hash.txt'
    $code = @"
    `$f = Get-Item -LiteralPath $(Quote-PS $zip)
    `$h = (Get-FileHash -LiteralPath `$f.FullName -Algorithm SHA256).Hash
    Set-Content -Path $(Quote-PS $out) -Value ("`$h " + `$f.Length) -Encoding ASCII
"@
    if (-not (Run-Child $code 'Checking the zip')) { return '' }
    return ([string](Get-Content -Path $out -TotalCount 1)).Trim()
}

function New-SyncZip([string]$addOns, [string]$account, [string]$zip) {
    $code = @"
    Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
    if (Test-Path -LiteralPath $(Quote-PS $zip)) { Remove-Item -LiteralPath $(Quote-PS $zip) -Force }
    `$z = [System.IO.Compression.ZipFile]::Open($(Quote-PS $zip), 'Create')
    try {
        foreach (`$pair in @(@('AddOns', $(Quote-PS $addOns)), @('Account', $(Quote-PS $account)))) {
            `$prefix = `$pair[0]; `$base = (Resolve-Path -LiteralPath `$pair[1]).Path.TrimEnd('\')
            foreach (`$item in Get-ChildItem -LiteralPath `$base -Recurse -Force) {
                `$rel = `$item.FullName.Substring(`$base.Length + 1).Replace('\', '/')
                if (`$item.PSIsContainer) {
                    if (-not (Get-ChildItem -LiteralPath `$item.FullName -Force | Select-Object -First 1)) {
                        [void]`$z.CreateEntry("`$prefix/`$rel/")
                    }
                } elseif (`$item.Extension -ne '.bak') {
                    [void][System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile(`$z, `$item.FullName, "`$prefix/`$rel", 'Fastest')
                }
            }
        }
    } finally { `$z.Dispose() }
"@
    return (Run-Child $code 'Zipping')
}

function Expand-SyncZip([string]$zip, [string]$dest) {
    $code = @"
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    if (Test-Path -LiteralPath $(Quote-PS $dest)) { Remove-Item -LiteralPath $(Quote-PS $dest) -Recurse -Force }
    [System.IO.Compression.ZipFile]::ExtractToDirectory($(Quote-PS $zip), $(Quote-PS $dest))
"@
    return (Run-Child $code 'Unzipping')
}

function Get-ShareManifest($p) {
    # last_push.txt: line 1 = "<PC> <time>", then "Flavor <name>" and "Zip <sha256> <bytes>".
    $m = @{}
    if (Test-Path $p.Stamp) {
        foreach ($line in (Get-Content -Path $p.Stamp -ErrorAction SilentlyContinue | Select-Object -Skip 1)) {
            $parts = ([string]$line).Trim() -split ' ', 2
            if ($parts.Count -eq 2) { $m[$parts[0]] = $parts[1] }
        }
    }
    return $m
}

function Remove-LegacyShareFiles($p) {
    # Older versions of WoW Sync stored loose AddOns/Account folders in the shared
    # folder. They are no longer used and slow OneDrive down, so clear them out.
    $root = Split-Path $p.Share -Parent
    foreach ($dir in @($p.Share, $root)) {
        foreach ($name in @('AddOns', 'Account')) {
            $old = Join-Path $dir $name
            if (Test-Path -LiteralPath $old) {
                Log "Removing old loose $name folder from the shared folder..."
                Remove-Item -LiteralPath $old -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
    }
    $oldStamp = Join-Path $root 'last_push.txt'
    if (Test-Path -LiteralPath $oldStamp) { Remove-Item -LiteralPath $oldStamp -Force -ErrorAction SilentlyContinue }
}

# ------------------------------------------------------------ sync steps ----
function Do-Pull($p) {
    $stamp = Get-ShareStamp $p
    if (-not $stamp) {
        Log "Nothing has been uploaded for $($p.Flavor) yet. Use Upload only on your main PC first."
        return $false
    }
    $manifest = Get-ShareManifest $p
    if (-not $manifest['Zip']) {
        Log 'The shared copy was made by an older version of WoW Sync.'
        Log 'Press Upload only once on the PC that was played last (with this version), then try again here.'
        return $false
    }
    if ($manifest['Flavor'] -and ($manifest['Flavor'] -ne $p.Flavor)) {
        Log "The shared copy is from game version $($manifest['Flavor']), but this PC is set to $($p.Flavor)."
        Log 'Nothing was changed.'
        return $false
    }
    if (-not (Test-Path -LiteralPath $p.Zip)) {
        Log 'The zip has not arrived in the shared folder yet. Wait for OneDrive to finish and try again.'
        return $false
    }

    Log 'Checking that the zip finished syncing...'
    $hash = Get-ZipHash $p.Zip
    if (-not $hash) { return $false }
    if ($hash -ne $manifest['Zip']) {
        Log "The zip doesn't match the last upload yet; OneDrive is probably still syncing it."
        Log 'Nothing was changed. Wait for OneDrive to finish (check its icon) and try again.'
        return $false
    }

    Log 'Unzipping...'
    $extract = Join-Path $script:TempDir "$($p.Flavor)-extract"
    if (-not (Expand-SyncZip $p.Zip $extract)) { return $false }
    $srcAddOns  = Join-Path $extract 'AddOns'
    $srcAccount = Join-Path $extract 'Account'
    if (-not (Test-Path $srcAddOns) -or -not (Test-Path $srcAccount)) {
        Log 'The zip is missing its AddOns or Account folder. Nothing was changed.'
        return $false
    }

    if (Test-Path $p.Account) {
        Log 'Backing up this PC''s current settings...'
        $bk = Join-Path $p.Backups (Get-Date -Format 'yyyyMMdd-HHmmss')
        if (-not (Run-Robo $p.Account $bk '/E')) { return $false }
        Get-ChildItem -Path $p.Backups -Directory -ErrorAction SilentlyContinue |
            Sort-Object Name -Descending | Select-Object -Skip $script:KeepBackups |
            Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
    }

    Log 'Installing addons...'
    if (-not (Run-Robo $srcAddOns $p.AddOns '/MIR /XF *.bak')) { return $false }
    Log 'Installing settings...'
    if (-not (Run-Robo $srcAccount $p.Account '/MIR /XF *.bak')) { return $false }
    Remove-Item -LiteralPath $extract -Recurse -Force -ErrorAction SilentlyContinue

    $script:Cfg.LastSeen[$p.Flavor] = $stamp
    Save-Config
    Log 'Download complete.'
    return $true
}

function Do-Push($p) {
    if (-not (Test-Path $p.AddOns) -or -not (Test-Path $p.Account)) {
        Log 'This PC has no AddOns or WTF\Account folder yet. Log in to the game once first.'
        return $false
    }
    if (-not (Test-Path $p.Share)) {
        try { New-Item -ItemType Directory -Path $p.Share -Force -ErrorAction Stop | Out-Null }
        catch { Log "Could not create the shared folder: $($p.Share)"; return $false }
    }

    Log 'Zipping addons and settings...'
    $tmpZip = Join-Path $script:TempDir "$($p.Flavor)-upload.zip"
    if (-not (New-SyncZip $p.AddOns $p.Account $tmpZip)) { return $false }
    $hash = Get-ZipHash $tmpZip
    if (-not $hash) { return $false }
    $mb = [math]::Round((Get-Item $tmpZip).Length / 1MB, 1)

    Log "Uploading zip ($mb MB)..."
    try { Move-Item -LiteralPath $tmpZip -Destination $p.Zip -Force -ErrorAction Stop }
    catch { Log "Could not write the zip to the shared folder: $($_.Exception.Message)"; return $false }

    $stamp = '{0} {1}' -f $env:COMPUTERNAME, (Get-Date -Format 'yyyy-MM-dd HH:mm:ss')
    Set-Content -Path $p.Stamp -Value @($stamp, ('Flavor ' + $p.Flavor), ('Zip ' + $hash)) -Encoding ASCII
    $script:Cfg.LastSeen[$p.Flavor] = $stamp
    Save-Config
    Remove-LegacyShareFiles $p
    Log 'Upload complete. OneDrive will sync the zip in the background.'
    return $true
}

# -------------------------------------------------------------------- UI ----
$script:Cfg = Load-Config

$form = New-Object System.Windows.Forms.Form
$form.Text            = 'WoW Sync'
$form.ClientSize      = New-Object System.Drawing.Size(600, 520)
$form.StartPosition   = 'CenterScreen'
$form.FormBorderStyle = 'FixedSingle'
$form.MaximizeBox     = $false
$form.Font            = New-Object System.Drawing.Font('Segoe UI', 9)

$grpSettings = New-Object System.Windows.Forms.GroupBox
$grpSettings.Text     = 'Settings for this PC'
$grpSettings.Location = New-Object System.Drawing.Point(12, 10)
$grpSettings.Size     = New-Object System.Drawing.Size(576, 130)
$form.Controls.Add($grpSettings)

function New-Label([string]$text, [int]$y) {
    $l = New-Object System.Windows.Forms.Label
    $l.Text = $text; $l.AutoSize = $true
    $l.Location = New-Object System.Drawing.Point(12, ($y + 3))
    $grpSettings.Controls.Add($l)
}

New-Label 'WoW folder' 26
$txtRoot = New-Object System.Windows.Forms.TextBox
$txtRoot.Location = New-Object System.Drawing.Point(110, 26)
$txtRoot.Size     = New-Object System.Drawing.Size(370, 23)
$txtRoot.Text     = $script:Cfg.WowRoot
$grpSettings.Controls.Add($txtRoot)
$btnRoot = New-Object System.Windows.Forms.Button
$btnRoot.Text = 'Browse...'
$btnRoot.Location = New-Object System.Drawing.Point(488, 25)
$btnRoot.Size     = New-Object System.Drawing.Size(76, 25)
$grpSettings.Controls.Add($btnRoot)

New-Label 'Game version' 60
$cmbFlavor = New-Object System.Windows.Forms.ComboBox
$cmbFlavor.Location = New-Object System.Drawing.Point(110, 60)
$cmbFlavor.Size     = New-Object System.Drawing.Size(200, 23)
$cmbFlavor.DropDownStyle = 'DropDown'
$cmbFlavor.Text     = $script:Cfg.Flavor
$grpSettings.Controls.Add($cmbFlavor)

New-Label 'Shared folder' 94
$txtShare = New-Object System.Windows.Forms.TextBox
$txtShare.Location = New-Object System.Drawing.Point(110, 94)
$txtShare.Size     = New-Object System.Drawing.Size(370, 23)
$txtShare.Text     = $script:Cfg.Share
$grpSettings.Controls.Add($txtShare)
$btnShare = New-Object System.Windows.Forms.Button
$btnShare.Text = 'Browse...'
$btnShare.Location = New-Object System.Drawing.Point(488, 93)
$btnShare.Size     = New-Object System.Drawing.Size(76, 25)
$grpSettings.Controls.Add($btnShare)

$lblShare = New-Object System.Windows.Forms.Label
$lblShare.Location = New-Object System.Drawing.Point(14, 150)
$lblShare.Size     = New-Object System.Drawing.Size(572, 20)
$form.Controls.Add($lblShare)

$lblGame = New-Object System.Windows.Forms.Label
$lblGame.Location = New-Object System.Drawing.Point(14, 172)
$lblGame.Size     = New-Object System.Drawing.Size(572, 20)
$lblGame.Text     = 'Game:  not running'
$form.Controls.Add($lblGame)

$btnPlay = New-Object System.Windows.Forms.Button
$btnPlay.Text     = 'Sync && Play'
$btnPlay.Location = New-Object System.Drawing.Point(12, 202)
$btnPlay.Size     = New-Object System.Drawing.Size(200, 44)
$btnPlay.Font     = New-Object System.Drawing.Font('Segoe UI', 11, [System.Drawing.FontStyle]::Bold)
$form.Controls.Add($btnPlay)

$btnPull = New-Object System.Windows.Forms.Button
$btnPull.Text     = 'Download only'
$btnPull.Location = New-Object System.Drawing.Point(222, 202)
$btnPull.Size     = New-Object System.Drawing.Size(115, 44)
$form.Controls.Add($btnPull)

$btnPush = New-Object System.Windows.Forms.Button
$btnPush.Text     = 'Upload only'
$btnPush.Location = New-Object System.Drawing.Point(347, 202)
$btnPush.Size     = New-Object System.Drawing.Size(115, 44)
$form.Controls.Add($btnPush)

$btnCancel = New-Object System.Windows.Forms.Button
$btnCancel.Text     = 'Stop waiting'
$btnCancel.Location = New-Object System.Drawing.Point(472, 202)
$btnCancel.Size     = New-Object System.Drawing.Size(116, 44)
$btnCancel.Enabled  = $false
$form.Controls.Add($btnCancel)

$txtLog = New-Object System.Windows.Forms.TextBox
$txtLog.Location   = New-Object System.Drawing.Point(12, 258)
$txtLog.Size       = New-Object System.Drawing.Size(576, 250)
$txtLog.Multiline  = $true
$txtLog.ReadOnly   = $true
$txtLog.ScrollBars = 'Vertical'
$txtLog.BackColor  = [System.Drawing.Color]::White
$txtLog.Font       = New-Object System.Drawing.Font('Consolas', 9)
$form.Controls.Add($txtLog)

# ---------------------------------------------------------------- events ----
$btnRoot.Add_Click({
    $dlg = New-Object System.Windows.Forms.FolderBrowserDialog
    $dlg.Description = 'Pick the World of Warcraft folder (the one that contains _retail_, _classic_, etc.)'
    if ($txtRoot.Text -and (Test-Path $txtRoot.Text)) { $dlg.SelectedPath = $txtRoot.Text }
    if ($dlg.ShowDialog() -eq 'OK') { $txtRoot.Text = $dlg.SelectedPath; Fill-Flavors }
})
$txtRoot.Add_Leave({ Fill-Flavors; Refresh-Status })
$cmbFlavor.Add_SelectedIndexChanged({ Refresh-Status })
$cmbFlavor.Add_Leave({ Refresh-Status })

$btnShare.Add_Click({
    $dlg = New-Object System.Windows.Forms.FolderBrowserDialog
    $dlg.Description = 'Pick a folder both PCs can see (OneDrive, Dropbox, NAS, USB stick)'
    if ($txtShare.Text -and (Test-Path $txtShare.Text)) { $dlg.SelectedPath = $txtShare.Text }
    if ($dlg.ShowDialog() -eq 'OK') { $txtShare.Text = $dlg.SelectedPath; Refresh-Status }
})
$txtShare.Add_Leave({ Refresh-Status })

$btnPlay.Add_Click({
    $p = Get-Paths
    if (-not $p) { return }
    if (Test-GameRunning $p.Game) {
        [System.Windows.Forms.MessageBox]::Show('WoW is already running. Exit the game completely first.', 'WoW Sync', 'OK', 'Warning') | Out-Null
        return
    }
    Set-Busy $true
    $ok = $true
    $stamp = Get-ShareStamp $p
    if (-not $stamp) {
        Log 'No shared copy yet. This PC''s setup will be uploaded when you exit the game.'
    } elseif ($stamp -eq (Get-LastSeen $p.Flavor)) {
        Log 'This PC is already up to date.'
    } else {
        $ok = Do-Pull $p
    }
    if ($ok) {
        $script:Paths = $p
        $script:State = 'WaitStart'
        Log 'Ready. Launch WoW from Battle.net now. Leave this window open.'
    } else {
        Log 'Sync did not complete. Nothing further was changed.'
    }
    Set-Busy $false
    Refresh-Status
})

$btnPull.Add_Click({
    $p = Get-Paths
    if (-not $p) { return }
    if (Test-GameRunning $p.Game) {
        [System.Windows.Forms.MessageBox]::Show('WoW is running. Exit the game completely first.', 'WoW Sync', 'OK', 'Warning') | Out-Null
        return
    }
    $answer = [System.Windows.Forms.MessageBox]::Show(
        "Replace this PC's addons and settings with the shared copy?`n`nAddons on this PC that are not in the shared copy will be removed. Your current settings are backed up first.",
        'WoW Sync', 'YesNo', 'Question')
    if ($answer -ne 'Yes') { return }
    Set-Busy $true
    Do-Pull $p | Out-Null
    Set-Busy $false
    Refresh-Status
})

$btnPush.Add_Click({
    $p = Get-Paths
    if (-not $p) { return }
    if (Test-GameRunning $p.Game) {
        [System.Windows.Forms.MessageBox]::Show('WoW is running. Exit the game completely first.', 'WoW Sync', 'OK', 'Warning') | Out-Null
        return
    }
    $stamp = Get-ShareStamp $p
    if ($stamp -and ($stamp -ne (Get-LastSeen $p.Flavor))) {
        $answer = [System.Windows.Forms.MessageBox]::Show(
            "The shared copy ($stamp) is newer than what this PC last downloaded.`n`nUploading now will overwrite it. Continue?",
            'WoW Sync', 'YesNo', 'Warning')
        if ($answer -ne 'Yes') { return }
    }
    Set-Busy $true
    Do-Push $p | Out-Null
    Set-Busy $false
    Refresh-Status
})

$btnCancel.Add_Click({
    $script:State = 'Idle'
    Log 'Stopped waiting. Nothing will be uploaded automatically; use Upload only when you are done playing.'
    Set-Busy $false
})

$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = 3000
$timer.Add_Tick({
    if ($script:Busy) { return }
    $gameDir = ''
    if ($script:State -ne 'Idle' -and $script:Paths) {
        $gameDir = $script:Paths.Game
    } else {
        $root = $txtRoot.Text.Trim().TrimEnd('\'); $flavor = $cmbFlavor.Text.Trim()
        if ($root -and $flavor) { $gameDir = Join-Path $root $flavor }
    }
    $running = Test-GameRunning $gameDir
    if ($running) { $lblGame.Text = 'Game:  running' } else { $lblGame.Text = 'Game:  not running' }

    switch ($script:State) {
        'WaitStart' {
            if ($running) { $script:State = 'WaitExit'; Log 'WoW is running. Waiting for it to close...' }
        }
        'WaitExit' {
            # One extra tick after exit lets the client finish writing its files.
            if (-not $running) { $script:State = 'Flush' }
        }
        'Flush' {
            if ($running) { $script:State = 'WaitExit'; break }
            $script:State = 'Idle'
            Log 'WoW closed.'
            Set-Busy $true
            if (-not (Do-Push $script:Paths)) { Log 'Upload did not complete. Fix the problem, then use Upload only.' }
            Set-Busy $false
            Refresh-Status
        }
    }
})

$form.Add_FormClosing({
    param($sender, $e)
    if ($script:Busy) {
        [System.Windows.Forms.MessageBox]::Show('A copy is in progress. Wait for it to finish.', 'WoW Sync', 'OK', 'Information') | Out-Null
        $e.Cancel = $true
        return
    }
    if ($script:State -ne 'Idle') {
        $answer = [System.Windows.Forms.MessageBox]::Show(
            'WoW Sync is waiting to upload your changes when the game closes. Close anyway?',
            'WoW Sync', 'YesNo', 'Warning')
        if ($answer -ne 'Yes') { $e.Cancel = $true; return }
    }
    Save-Config
})

$form.Add_Shown({
    Fill-Flavors
    Refresh-Status
    Set-Busy $false
    Log 'First time: press Upload only on the PC whose setup you want to keep.'
    Log 'After that: press Sync & Play on whichever PC you are using.'
    $timer.Start()
})

[System.Windows.Forms.Application]::Run($form)
