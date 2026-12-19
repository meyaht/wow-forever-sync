# WoW Sync - graphical addon + settings sync between PCs through a GitHub repo.
# Start it with "Start WoW Sync.bat" (kept in the same folder as this file).
# Settings are saved per PC in %APPDATA%\WoWSync\config.json.
# The GitHub repo is cloned to %LOCALAPPDATA%\WoWSync\repo. Each game version
# gets its own folder in the repo (e.g. _forever_\AddOns, _forever_\Account and
# _forever_\last_push.txt). Git only sends what changed, so after the first
# upload a sync moves just the files that were edited.
# Addon folders matching ExcludeAddOns (config.json) are never uploaded,
# downloaded or deleted, so big content such as voiceover packs stays put.
# Needs Git for Windows (git.exe). GitHub sign-in is handled by Git Credential
# Manager, which comes with Git for Windows.

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

$script:CfgDir      = Join-Path $env:APPDATA 'WoWSync'
$script:CfgFile     = Join-Path $script:CfgDir 'config.json'
$script:RepoDir     = Join-Path $env:LOCALAPPDATA 'WoWSync\repo'
$script:GitLog      = Join-Path $script:CfgDir 'last_git.log'
$script:TempDir     = Join-Path $env:TEMP 'WoWSync'
$script:KeepBackups = 5
$script:MaxFileMB   = 95         # GitHub refuses any file over 100 MB
$script:State       = 'Idle'     # Idle | WaitStart | WaitExit | Flush
$script:Busy        = $false
$script:RepoReady   = $false
foreach ($d in @($script:CfgDir, $script:TempDir)) {
    if (-not (Test-Path $d)) { New-Item -ItemType Directory -Path $d | Out-Null }
}

function Find-Git {
    $cmd = Get-Command git.exe -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($cmd) { return $cmd.Path }
    foreach ($guess in @("$env:ProgramFiles\Git\cmd\git.exe", "${env:ProgramFiles(x86)}\Git\cmd\git.exe", "$env:LOCALAPPDATA\Programs\Git\cmd\git.exe")) {
        if (Test-Path $guess) { return $guess }
    }
    return ''
}
$script:Git = Find-Git

# ---------------------------------------------------------------- config ----
function Load-Config {
    $cfg = @{
        WowRoot       = ''
        Flavor        = ''
        RepoUrl       = ''
        LastSeen      = @{}
        ExcludeAddOns = @('SpokenQuestsAudio*', 'SpokenReadablesAudio*', 'SpokenPlacesAudio*')
    }
    foreach ($guess in @('C:\Program Files (x86)\World of Warcraft', 'C:\Program Files\World of Warcraft')) {
        if (Test-Path $guess) { $cfg.WowRoot = $guess; break }
    }
    if (Test-Path $script:CfgFile) {
        try {
            $saved = Get-Content -Raw $script:CfgFile | ConvertFrom-Json
            foreach ($k in @('WowRoot', 'Flavor', 'RepoUrl')) {
                if ($saved.$k) { $cfg[$k] = [string]$saved.$k }
            }
            if ($saved.LastSeen) {
                foreach ($prop in $saved.LastSeen.PSObject.Properties) { $cfg.LastSeen[$prop.Name] = [string]$prop.Value }
            }
            if ($null -ne $saved.ExcludeAddOns) {
                $cfg.ExcludeAddOns = @($saved.ExcludeAddOns | ForEach-Object { [string]$_ } | Where-Object { $_ })
            }
        } catch { }
    }
    return $cfg
}

function Save-Config {
    $script:Cfg.WowRoot = $txtRoot.Text.Trim().TrimEnd('\')
    $script:Cfg.Flavor  = $cmbFlavor.Text.Trim()
    $script:Cfg.RepoUrl = $txtRepo.Text.Trim()
    $script:Cfg | ConvertTo-Json | Set-Content -Path $script:CfgFile -Encoding ASCII
}

# --------------------------------------------------------------- helpers ----
function Log([string]$msg) {
    $txtLog.AppendText(('{0}  {1}' -f (Get-Date -Format 'HH:mm:ss'), $msg) + [Environment]::NewLine)
}

function Get-Paths {
    # Returns a hashtable of paths, or $null (after telling the user what is wrong).
    Save-Config
    $root = $script:Cfg.WowRoot; $flavor = $script:Cfg.Flavor; $url = $script:Cfg.RepoUrl
    $problem = $null
    if (-not $script:Git)                       { $problem = 'Git for Windows is not installed (git.exe was not found). Install it from https://git-scm.com, then reopen WoW Sync.' }
    elseif (-not $root -or -not (Test-Path $root)) { $problem = 'The WoW folder does not exist. Use Browse to pick it.' }
    elseif (-not $flavor)                       { $problem = 'Pick the game version.' }
    elseif (-not (Test-Path (Join-Path $root $flavor))) { $problem = "The version folder '$flavor' was not found in the WoW folder." }
    elseif (-not $url)                          { $problem = 'Enter the GitHub repo URL, e.g. https://github.com/you/wow-data.git' }
    if ($problem) {
        [System.Windows.Forms.MessageBox]::Show($problem, 'WoW Sync', 'OK', 'Warning') | Out-Null
        return $null
    }
    $game = Join-Path $root $flavor
    $repoFlavor = Join-Path $script:RepoDir $flavor
    return @{
        Game        = $game
        AddOns      = Join-Path $game 'Interface\AddOns'
        Account     = Join-Path $game 'WTF\Account'
        Backups     = Join-Path $game 'WTF_sync_backups'
        Flavor      = $flavor
        Url         = $url
        Repo        = $script:RepoDir
        RepoFlavor  = $repoFlavor
        RepoAddOns  = Join-Path $repoFlavor 'AddOns'
        RepoAccount = Join-Path $repoFlavor 'Account'
        Stamp       = Join-Path $repoFlavor 'last_push.txt'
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

function Get-ExcludeSwitch {
    # robocopy /XD list: .git folders plus the configured addon patterns.
    $pats = @('.git') + @($script:Cfg.ExcludeAddOns | Where-Object { $_ })
    return ' /XD ' + (($pats | ForEach-Object { '"' + $_ + '"' }) -join ' ')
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
    $url    = $txtRepo.Text.Trim()
    $flavor = $cmbFlavor.Text.Trim()
    if (-not $url -or -not $flavor) { $lblShare.Text = 'GitHub copy:  pick a game version and enter the repo URL'; return }
    $seen = Get-LastSeen $flavor
    if (-not $seen) { $seen = 'never' }
    $lblShare.Text = "Last sync on this PC for ${flavor}:  $seen"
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

# ------------------------------------------------------------ git helpers ----
# git runs through cmd.exe so its output lands in last_git.log, and the window
# stays responsive while it works.

function Quote-Arg([string]$s) {
    if ($s -eq '' -or $s -match '[\s"]') { return '"' + $s.Replace('"', '\"') + '"' }
    return $s
}

function Run-Git([string[]]$gitArgs, [string]$outFile = '') {
    # Returns git's exit code. stderr (and stdout, unless outFile is given)
    # is appended to last_git.log.
    $argText = ($gitArgs | ForEach-Object { Quote-Arg $_ }) -join ' '
    Add-Content -Path $script:GitLog -Value ('> git ' + $argText)
    if ($outFile) { $redirect = '> "{0}" 2>> "{1}"' -f $outFile, $script:GitLog }
    else          { $redirect = '>> "{0}" 2>&1' -f $script:GitLog }
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName        = $env:ComSpec
    $psi.Arguments       = '/d /s /c ""{0}" {1} {2}"' -f $script:Git, $argText, $redirect
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow  = $true
    $psi.EnvironmentVariables['GIT_TERMINAL_PROMPT'] = '0'
    $proc = [System.Diagnostics.Process]::Start($psi)
    while (-not $proc.HasExited) {
        [System.Windows.Forms.Application]::DoEvents()
        Start-Sleep -Milliseconds 100
    }
    $code = $proc.ExitCode
    $proc.Dispose()
    return $code
}

function Git-Ok([string]$what, [string[]]$gitArgs) {
    $code = Run-Git $gitArgs
    if ($code -ne 0) {
        Log "$what FAILED (git exit code $code). Details: $script:GitLog"
        return $false
    }
    return $true
}

function Git-Out([string[]]$gitArgs) {
    # Returns git's output as text, or $null if git failed.
    $out = Join-Path $script:TempDir 'git_out.txt'
    if (Test-Path $out) { Remove-Item $out -Force }
    if ((Run-Git $gitArgs $out) -ne 0) { return $null }
    if (-not (Test-Path $out)) { return '' }
    return [string](Get-Content -Raw -Path $out)
}

function Normalize-Url([string]$u) {
    return (($u.Trim().TrimEnd('/')) -replace '\.git$', '')
}

function Ensure-Repo($p) {
    # Clones the GitHub repo on first use and checks the clone points at it.
    $r = $p.Repo
    if (-not (Test-Path (Join-Path $r '.git'))) {
        if ((Test-Path $r) -and (Get-ChildItem -LiteralPath $r -Force | Select-Object -First 1)) {
            Log "The folder $r is not empty and is not a git repo. Move it away and try again."
            return $false
        }
        if (-not (Test-Path $r)) { New-Item -ItemType Directory -Path $r -Force | Out-Null }
        Log 'Connecting to GitHub for the first time. If a GitHub sign-in window opens, sign in there.'
        if (-not (Git-Ok 'Cloning the repo' @('clone', $p.Url, $r))) { return $false }
        $script:RepoReady = $false
    }
    $origin = Git-Out @('-C', $r, 'remote', 'get-url', 'origin')
    if ($null -eq $origin -or (Normalize-Url $origin) -ne (Normalize-Url $p.Url)) {
        Log "The local repo ($r) belongs to a different GitHub repo: $origin"
        Log "Close WoW Sync, delete that folder, and try again to switch to $($p.Url)."
        return $false
    }
    if (-not $script:RepoReady) {
        $settings = @(
            @('core.autocrlf', 'false'), @('core.longpaths', 'true'), @('core.quotepath', 'false'),
            @('http.postBuffer', '524288000'),
            @('user.name', $env:COMPUTERNAME), @('user.email', ('wowsync@' + $env:COMPUTERNAME.ToLower() + '.local'))
        )
        foreach ($kv in $settings) {
            if (-not (Git-Ok 'Setting up the local repo' @('-C', $r, 'config', $kv[0], $kv[1]))) { return $false }
        }
        $script:RepoReady = $true
    }
    return $true
}

function Fetch-Remote($p) {
    # Fetches from GitHub. Returns @{ Ok; HasRemote; Stamp } where Stamp is line 1
    # of the version's last_push.txt on GitHub, or '' if nothing is there yet.
    $r = @{ Ok = $false; HasRemote = $false; Stamp = '' }
    if (-not (Ensure-Repo $p)) { return $r }
    Log 'Checking GitHub...'
    if (-not (Git-Ok 'Checking GitHub' @('-C', $p.Repo, 'fetch', '--prune', 'origin'))) { return $r }
    $r.Ok = $true
    if ((Run-Git @('-C', $p.Repo, 'rev-parse', '--verify', '--quiet', 'refs/remotes/origin/main')) -ne 0) { return $r }
    $r.HasRemote = $true
    $text = Git-Out @('-C', $p.Repo, 'show', ('origin/main:' + $p.Flavor + '/last_push.txt'))
    if ($text) { $r.Stamp = (($text -split "`r?`n")[0]).Trim() }
    return $r
}

function Checkout-Remote($p, [bool]$hasRemote) {
    # Makes the local clone match GitHub exactly.
    if ($hasRemote) {
        if (-not (Git-Ok 'Updating the local repo' @('-C', $p.Repo, 'checkout', '-f', '-B', 'main', 'origin/main'))) { return $false }
    } else {
        if (-not (Git-Ok 'Preparing the local repo' @('-C', $p.Repo, 'symbolic-ref', 'HEAD', 'refs/heads/main'))) { return $false }
    }
    return (Git-Ok 'Cleaning the local repo' @('-C', $p.Repo, 'clean', '-fdxq'))
}

function Clear-GitLog {
    Set-Content -Path $script:GitLog -Value ('WoW Sync git log ' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss')) -Encoding ASCII
}

# ------------------------------------------------------------ sync steps ----
function Do-Pull($p, $remote) {
    if (-not $remote.Stamp) {
        Log "Nothing has been uploaded for $($p.Flavor) yet. Use Upload only on your main PC first."
        return $false
    }
    Log 'Downloading from GitHub...'
    if (-not (Checkout-Remote $p $true)) { return $false }
    if (-not (Test-Path $p.RepoAddOns) -or -not (Test-Path $p.RepoAccount)) {
        Log 'GitHub has no AddOns or Account folder for this version. Nothing was changed.'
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
    if (-not (Run-Robo $p.RepoAddOns $p.AddOns ('/MIR /XF *.bak' + (Get-ExcludeSwitch)))) { return $false }
    Log 'Installing settings...'
    if (-not (Run-Robo $p.RepoAccount $p.Account '/MIR /XF *.bak')) { return $false }

    $script:Cfg.LastSeen[$p.Flavor] = $remote.Stamp
    Save-Config
    Log 'Download complete.'
    return $true
}

function Do-Push($p, $remote) {
    if (-not (Test-Path $p.AddOns) -or -not (Test-Path $p.Account)) {
        Log 'This PC has no AddOns or WTF\Account folder yet. Log in to the game once first.'
        return $false
    }
    Log 'Preparing the upload...'
    if (-not (Checkout-Remote $p $remote.HasRemote)) { return $false }
    $attr = Join-Path $p.Repo '.gitattributes'
    if (-not (Test-Path $attr)) { Set-Content -Path $attr -Value '* -text' -Encoding ASCII }

    Log 'Copying addons and settings into the local repo...'
    if (-not (Run-Robo $p.AddOns $p.RepoAddOns ('/MIR /XF *.bak' + (Get-ExcludeSwitch)))) { return $false }
    if (-not (Run-Robo $p.Account $p.RepoAccount '/MIR /XF *.bak')) { return $false }

    $big = Get-ChildItem -LiteralPath $p.RepoFlavor -Recurse -File -Force -ErrorAction SilentlyContinue |
        Where-Object { $_.Length -gt ($script:MaxFileMB * 1MB) } | Select-Object -First 5
    if ($big) {
        Log 'Nothing was uploaded. These files are over GitHub''s 100 MB limit:'
        foreach ($f in $big) { Log ('  ' + $f.FullName.Substring($p.Repo.Length + 1) + '  (' + [math]::Round($f.Length / 1MB) + ' MB)') }
        Log 'Add the addon''s folder name to ExcludeAddOns in %APPDATA%\WoWSync\config.json.'
        return $false
    }

    $stamp = '{0} {1}' -f $env:COMPUTERNAME, (Get-Date -Format 'yyyy-MM-dd HH:mm:ss')
    Set-Content -Path $p.Stamp -Value @($stamp, ('Flavor ' + $p.Flavor)) -Encoding ASCII

    Log 'Saving a new version...'
    if (-not (Git-Ok 'Adding files' @('-C', $p.Repo, 'add', '-A', '-f'))) { return $false }
    if (-not (Git-Ok 'Committing' @('-C', $p.Repo, 'commit', '-q', '-m', ($p.Flavor + ' ' + $stamp)))) { return $false }
    Log 'Uploading to GitHub (the first upload can take a while)...'
    if (-not (Git-Ok 'Uploading' @('-C', $p.Repo, 'push', '-u', 'origin', 'main'))) {
        Log 'The new version was saved on this PC but not uploaded. Fix the problem, then press Upload only again.'
        return $false
    }

    $script:Cfg.LastSeen[$p.Flavor] = $stamp
    Save-Config
    Log 'Upload complete.'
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

New-Label 'GitHub repo' 94
$txtRepo = New-Object System.Windows.Forms.TextBox
$txtRepo.Location = New-Object System.Drawing.Point(110, 94)
$txtRepo.Size     = New-Object System.Drawing.Size(454, 23)
$txtRepo.Text     = $script:Cfg.RepoUrl
$grpSettings.Controls.Add($txtRepo)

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
$txtRepo.Add_Leave({ Refresh-Status })

$btnPlay.Add_Click({
    $p = Get-Paths
    if (-not $p) { return }
    if (Test-GameRunning $p.Game) {
        [System.Windows.Forms.MessageBox]::Show('WoW is already running. Exit the game completely first.', 'WoW Sync', 'OK', 'Warning') | Out-Null
        return
    }
    Set-Busy $true
    Clear-GitLog
    $ok = $true
    $remote = Fetch-Remote $p
    if (-not $remote.Ok) {
        $ok = $false
    } elseif (-not $remote.Stamp) {
        Log 'Nothing uploaded yet. This PC''s setup will be uploaded when you exit the game.'
    } elseif ($remote.Stamp -eq (Get-LastSeen $p.Flavor)) {
        Log 'This PC is already up to date.'
    } else {
        $ok = Do-Pull $p $remote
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
        "Replace this PC's addons and settings with the copy on GitHub?`n`nAddons on this PC that are not on GitHub will be removed (excluded addons are left alone). Your current settings are backed up first.",
        'WoW Sync', 'YesNo', 'Question')
    if ($answer -ne 'Yes') { return }
    Set-Busy $true
    Clear-GitLog
    $remote = Fetch-Remote $p
    if ($remote.Ok) { Do-Pull $p $remote | Out-Null }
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
    Set-Busy $true
    Clear-GitLog
    $remote = Fetch-Remote $p
    Set-Busy $false
    if (-not $remote.Ok) { Refresh-Status; return }
    if ($remote.Stamp -and ($remote.Stamp -ne (Get-LastSeen $p.Flavor))) {
        $answer = [System.Windows.Forms.MessageBox]::Show(
            "The copy on GitHub ($($remote.Stamp)) is newer than what this PC last downloaded.`n`nUploading now will replace it. Continue?",
            'WoW Sync', 'YesNo', 'Warning')
        if ($answer -ne 'Yes') { return }
    }
    Set-Busy $true
    Do-Push $p $remote | Out-Null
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
            Clear-GitLog
            $remote = Fetch-Remote $script:Paths
            $pushed = $false
            if ($remote.Ok) { $pushed = Do-Push $script:Paths $remote }
            if (-not $pushed) { Log 'Upload did not complete. Fix the problem, then use Upload only.' }
            Set-Busy $false
            Refresh-Status
        }
    }
})

$form.Add_FormClosing({
    param($sender, $e)
    if ($script:Busy) {
        [System.Windows.Forms.MessageBox]::Show('A sync is in progress. Wait for it to finish.', 'WoW Sync', 'OK', 'Information') | Out-Null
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
    if (-not $script:Git) { Log 'Git for Windows was not found. Install it from https://git-scm.com, then reopen WoW Sync.' }
    $skip = @($script:Cfg.ExcludeAddOns)
    if ($skip.Count -gt 0) { Log ('Addons left out of the sync: ' + ($skip -join ', ')) }
    Log 'First time: press Upload only on the PC whose setup you want to keep.'
    Log 'After that: press Sync & Play on whichever PC you are using.'
    $timer.Start()
})

[System.Windows.Forms.Application]::Run($form)
