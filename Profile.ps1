# ══════════════════════════════════════════════════════════════════════════════
# Optimized Roaming PowerShell Profile with Auto-Sync
# ══════════════════════════════════════════════════════════════════════════════
# Optimization pass: 2026-04-10
# Target: <300ms to interactive prompt (git sync moved to background runspace)
# ══════════════════════════════════════════════════════════════════════════════

$ErrorActionPreference = 'SilentlyContinue'

# ── Configuration ──
# Self-locating: resolves to wherever this file actually lives, so the repo
# can move without editing this line. Loader dot-sources us, so $PSScriptRoot
# is this script's own directory.
$script:ProfileRepo = $PSScriptRoot

# ══════════════════════════════════════════════════════════════════════════════
# CBIT Matte Palette + Write-Color (shared by all Functions)
# ══════════════════════════════════════════════════════════════════════════════
# Per the CBIT PowerShell Console Style Guide: matte colors only — no teal,
# cyan, or bright/saturated ConsoleColors. True RGB via ANSI when supported
# (PS7 or Windows Terminal); nearest matte ConsoleColor otherwise.
# Global scope so lazy-loaded Functions and event handlers can use them.

$global:CbitUseAnsi = ($PSVersionTable.PSVersion.Major -ge 7) -or [bool]$env:WT_SESSION
$global:CbitPalette = @{
    Good   = @{ Rgb = '143;168;128'; Fallback = 'DarkGreen'  }  # sage green
    Bad    = @{ Rgb = '150;60;60'  ; Fallback = 'DarkRed'    }  # matte dark red
    Detail = @{ Rgb = '128;128;120'; Fallback = 'DarkGray'   }  # muted gray
    Warn   = @{ Rgb = '176;137;70' ; Fallback = 'DarkYellow' }  # matte amber
    Header = @{ Rgb = '178;178;170'; Fallback = 'Gray'       }  # soft gray
}

# Glyphs via [char] codes — immune to file-encoding problems
$global:CbitCheck = [char]0x2713   # ✓
$global:CbitCross = [char]0x2717   # ✗
$global:CbitWarnGlyph = [char]0x26A0   # ⚠

function global:Write-Color {
    param(
        [string]$Text,
        [string]$Color = '',
        [switch]$NoNewline
    )
    if (-not $Color) {
        Write-Host $Text -NoNewline:$NoNewline
    }
    elseif ($global:CbitUseAnsi) {
        $e = [char]27
        $rgb = $global:CbitPalette[$Color].Rgb
        Write-Host ("{0}[38;2;{1}m{2}{0}[0m" -f $e, $rgb, $Text) -NoNewline:$NoNewline
    }
    else {
        Write-Host $Text -ForegroundColor $global:CbitPalette[$Color].Fallback -NoNewline:$NoNewline
    }
}

# ══════════════════════════════════════════════════════════════════════════════
# Phase 1: Background Git Sync (non-blocking)
# ══════════════════════════════════════════════════════════════════════════════
# Rationale: git fetch was 454ms avg and blocked the prompt. This fires the
# entire fetch/compare/pull sequence in a background runspace. If an update
# is pulled, a flag file is written and the next prompt displays a notice.

$script:GitSyncFlag = Join-Path $env:TEMP 'ps-profile-git-sync-result.txt'

if (Test-Path "$script:ProfileRepo\.git") {
    $syncRunspace = [runspacefactory]::CreateRunspace()
    $syncRunspace.Open()

    $syncPS = [powershell]::Create().AddScript({
        param($RepoPath, $FlagFile)

        try {
            Set-Location $RepoPath

            # Ensure upstream is configured
            $upstream = & git rev-parse --abbrev-ref '@{u}' 2>$null
            if (-not $upstream) {
                & git branch --set-upstream-to=origin/main main 2>&1 | Out-Null
            }

            # Fetch (this is the expensive network call)
            & git fetch --quiet 2>&1 | Out-Null
            if ($LASTEXITCODE -ne 0) {
                if (Test-Path $FlagFile) { Remove-Item $FlagFile -Force }
                return
            }

            # Check for local changes — skip pull if dirty
            & git diff --quiet HEAD 2>$null
            if ($LASTEXITCODE -ne 0) {
                'local-changes' | Set-Content $FlagFile -Force
                return
            }

            # Compare local vs remote
            $local  = & git rev-parse HEAD 2>$null
            $remote = & git rev-parse '@{u}' 2>$null

            if ($local -ne $remote) {
                & git pull --ff-only --quiet 2>&1 | Out-Null
                if ($LASTEXITCODE -eq 0) {
                    # A local-only commit also makes HEAD differ from upstream.
                    # A successful no-op pull must not request another reload.
                    $after = & git rev-parse HEAD 2>$null
                    if ($LASTEXITCODE -eq 0 -and $after -and $after -ne $local) {
                        if (Test-Path -LiteralPath "$RepoPath/Functions/SshCommands.ps1") {
                            . "$RepoPath/Functions/ssh.ps1"
                            . "$RepoPath/Functions/RoamingSshKeys.ps1"
                            . "$RepoPath/Functions/SshCommands.ps1"
                            Update-ProfileSshConfig
                        }
                        'updated' | Set-Content $FlagFile -Force
                    } elseif (Test-Path $FlagFile) {
                        Remove-Item $FlagFile -Force
                    }
                } else {
                    'pull-failed' | Set-Content $FlagFile -Force
                }
            } else {
                # Up to date — no flag needed
                if (Test-Path $FlagFile) { Remove-Item $FlagFile -Force }
            }
        }
        catch {
            # Swallow — offline/timeout is not an error worth surfacing
            if (Test-Path $FlagFile) { Remove-Item $FlagFile -Force }
        }
    }).AddArgument($script:ProfileRepo).AddArgument($script:GitSyncFlag)

    $syncPS.Runspace = $syncRunspace
    $global:_bgSyncHandle = $syncPS.BeginInvoke()

    # Store references for OnIdle cleanup (global because event actions
    # run in their own session state and cannot see $script: vars)
    $global:_bgSyncPS = $syncPS
    $global:_bgSyncRS = $syncRunspace
}

# ── Next-prompt notification via PSReadLine AddToHistoryHandler ──
# Checks the flag file each time a command completes. Lightweight: just a
# Test-Path + one-line read, no git calls on the hot path.

$script:_gitSyncNotified = $false

# ══════════════════════════════════════════════════════════════════════════════
# Auto-Load Functions (eager + lazy)
# ══════════════════════════════════════════════════════════════════════════════
# Small utilities are dot-sourced immediately. Large functions (~3,800 lines
# total) use lightweight stubs that dot-source on first invocation, avoiding
# the parse cost on every shell open.

$functionsPath = "$script:ProfileRepo\Functions"
if (Test-Path $functionsPath) {
    # ── Eager: small utilities needed immediately (<40 lines each) ──
    foreach ($f in @(
        'Get-ClipLength.ps1', 'npp.ps1',
        'renew-safe.ps1', 'test-site.ps1',
        'Repair-Winget.ps1', 'ssh.ps1', 'Initialize-RoamingSsh.ps1',
        'SshCommands.ps1', 'Protect-RoamingProfile.ps1'
    )) {
        $fp = Join-Path $functionsPath $f
        if (Test-Path $fp) { . $fp }
    }

    if (Get-Command Update-ProfileSshConfig -ErrorAction SilentlyContinue) { Update-ProfileSshConfig }

    # ── Lazy: heavy functions loaded on first call ──
    foreach ($def in @(
        @{ Name = 'Get-BitLockerInformation'; File = 'Get-BitLockerInformation.ps1' }
        @{ Name = 'Get-SystemDetails';        File = 'Get-SystemDetails.ps1';        Aliases = 'sysinfo','sys' }
        @{ Name = 'Invoke-InternetSpeedTest'; File = 'Invoke-InternetSpeedTest.ps1'; Aliases = 'speedtest' }
        @{ Name = 'Invoke-ServerInventory';   File = 'Invoke-ServerInventory.ps1';   Aliases = 'inventory','serverinv' }
        @{ Name = 'Scan-Network';             File = 'Scan-Network.ps1' }
        @{ Name = 'Show-TechMenu';            File = 'Show-TechMenu.ps1';           Aliases = 'tech','techmenu' }
        @{ Name = 'Manage-RoamingSsh';         File = 'Manage-RoamingSsh.ps1' }
        @{ Name = 'Test-ConnectionDoctor';     File = 'Test-ConnectionDoctor.ps1' }
        @{ Name = 'Test-WebsiteCertificate';   File = 'Test-WebsiteCertificate.ps1' }
        @{ Name = 'Start-CBITQRCodeUtility'; File = 'QR-Code-Utility.ps1' }
        @{ Name = 'Start-Pulse';              File = 'Start-Pulse.ps1';             Aliases = 'pulse' }
        @{ Name = 'Test-EmailAuthentication'; File = 'Test-EmailAuthentication.ps1'; Aliases = 'Test-EmailDNS','Check-EmailDNS','Test-DMARC' }
        @{ Name = 'Test-Internet';            File = 'Test-Internet.ps1' }
        @{ Name = 'Test-Network';             File = 'Test-Network.ps1';            Aliases = 'net-test','Invoke-NetTest' }
    )) {
        $filePath = Join-Path $functionsPath $def.File
        $funcName = $def.Name
        Set-Item "Function:\global:$funcName" -Value ([scriptblock]::Create(@"
            Remove-Item Function:\$funcName -Force
            . '$filePath'
            `$_fn = Get-Item Function:\$funcName -ErrorAction SilentlyContinue
            if (`$_fn) { Set-Item Function:\global:$funcName -Value `$_fn.ScriptBlock }
            & $funcName @args
"@))
        if ($def.Aliases) {
            foreach ($a in $def.Aliases) {
                Set-Alias -Name $a -Value $funcName -Scope Global
            }
        }
    }
}

# ══════════════════════════════════════════════════════════════════════════════
# Lazy winget self-heal shim
# ══════════════════════════════════════════════════════════════════════════════
# Why: roaming between machines, winget intermittently disappears (PATH loss or
# per-user package deregistration). Rather than paying a repair cost at every
# startup, this defines a 'winget' function ONLY when winget.exe doesn't
# resolve. First winget invocation triggers Repair-Winget (PATH fix →
# re-register → Repair-WinGetPackageManager), then replays the original
# command. Startup cost when winget is healthy: one Get-Command (~1ms).
# Repair-Winget itself lives in Functions\Repair-Winget.ps1.

if (-not (Get-Command winget.exe -CommandType Application -ErrorAction SilentlyContinue)) {
    function global:winget {
        Write-Color 'winget not found — attempting self-repair...' 'Warn'
        if (Repair-Winget) {
            # Remove the shim so winget.exe resolves normally from here on
            Remove-Item Function:\global:winget -Force -ErrorAction SilentlyContinue
            if ($args.Count -gt 0) { & winget.exe @args }
        } else {
            Write-Color 'Self-repair failed. Run ' 'Bad' -NoNewline
            Write-Color 'Repair-Winget -Verbose' 'Header' -NoNewline
            Write-Color ' for details.' 'Bad'
        }
    }
}

# ══════════════════════════════════════════════════════════════════════════════
# PSReadLine Configuration
# ══════════════════════════════════════════════════════════════════════════════
# Phase 3: Removed the Get-Module -ListAvailable scan (~16ms). On PS 7.4+
# the bundled PSReadLine is current. If you install a newer version manually,
# PS loads it automatically from the module path.

Set-PSReadLineOption -EditMode Emacs -BellStyle None -Colors @{
    Command          = '#D4B847'
    Parameter        = '#C7A8C7'
    Operator         = '#B0C4DE'
    Variable         = '#98C1D9'
    String           = '#B5EAD7'
    Number           = '#E0BFB8'
    InlinePrediction = '#B9ADA2'
    Selection        = '#5C6B7A'
}

# Prediction throws a terminating error on non-VT hosts (legacy conhost,
# piped output). Isolate so those hosts run without inline prediction.
try {
    Set-PSReadLineOption -PredictionSource HistoryAndPlugin -PredictionViewStyle InlineView
}
catch {}

Set-PSReadLineKeyHandler -Key UpArrow -Function HistorySearchBackward
Set-PSReadLineKeyHandler -Key DownArrow -Function HistorySearchForward
Set-PSReadLineKeyHandler -Key Tab -Function MenuComplete
Set-PSReadLineKeyHandler -Chord 'Ctrl+r' -Function ReverseSearchHistory

# ── Muted Sage Green Formatting (palette 'Good' RGB) ──
$PSStyle.Formatting.FormatAccent = "`e[38;2;143;168;128m"
$PSStyle.Formatting.TableHeader = "`e[38;2;143;168;128m"

# ══════════════════════════════════════════════════════════════════════════════
# Module Management
# ══════════════════════════════════════════════════════════════════════════════
# Terminal-Icons import is deferred to the OnIdle handler (~30-50ms saved).
# OnIdle fires before the user's first keystroke, so icons are available for
# the first 'ls'. Lazy modules (Pester, SecretManagement, SecretStore) are
# installed once via bootstrap — no need to verify every shell open.

# ── Install-ProfileModule: kept for manual use, not called at startup ──
function Install-ProfileModule {
    param([string]$ModuleName)
    if (-not (Get-Module -ListAvailable $ModuleName)) {
        Write-Color "Installing $ModuleName..." 'Detail'
        Install-Module $ModuleName -Scope CurrentUser -Force -AllowClobber *>$null
    }
}

# ══════════════════════════════════════════════════════════════════════════════
# Profile Management Functions
# ══════════════════════════════════════════════════════════════════════════════

function Reload-Profile {
    <#
    .SYNOPSIS
    Reloads the PowerShell profile
    #>
    . $PROFILE
    Write-Color "$global:CbitCheck Profile reloaded" 'Good'
}
Set-Alias -Name rpl -Value Reload-Profile -Scope Global

function Update-Profile {
    <#
    .SYNOPSIS
    Force-pulls latest profile from Git
    #>
    Push-Location $script:ProfileRepo

    $status = git status --porcelain 2>$null
    if ([string]::IsNullOrEmpty($status)) {
        git pull --ff-only --quiet *>$null
        if ($LASTEXITCODE -eq 0) {
            Write-Color "$global:CbitCheck Profile force-updated" 'Good'
            . $PROFILE
        } else {
            Write-Color "$global:CbitCross Update failed" 'Bad'
        }
    } else {
        Write-Color "$global:CbitWarnGlyph Local changes present — commit or stash first" 'Warn'
        git status --short
    }

    Pop-Location
}

function Sync-Profile {
    <#
    .SYNOPSIS
    Commits and pushes profile changes to Git
    .PARAMETER Message
    Commit message (defaults to auto-generated message)
    #>
    param(
        [string]$Message = "Auto-sync: $(Get-Date -Format 'yyyy-MM-dd HH:mm')"
    )

    Push-Location $script:ProfileRepo

    try {
        $status = git status --porcelain 2>$null

        if ([string]::IsNullOrEmpty($status)) {
            Write-Color "$global:CbitCheck No changes to sync" 'Detail'
            return
        }

        # Show what's being synced
        Write-Color "Changes to sync:" 'Header'
        git status --short

        # The SSH manager owns its pending batches and verifies hardware logins.
        $repoId=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($script:ProfileRepo))).Substring(0,16)
        if (Test-Path -LiteralPath "$HOME/.ssh/roaming-wizard/$repoId.json") {
            Write-Warning 'Finish the pending SSH batch through SSH Connection Manager first.'
            return
        }
        # Commit and push
        git add -A
        git commit -m $Message *>$null

        if ($LASTEXITCODE -eq 0) {
            git push *>$null
            if ($LASTEXITCODE -eq 0) {
                Write-Color "$global:CbitCheck Profile synced to GitHub" 'Good'
            } else {
                Write-Color "$global:CbitCross Push failed - check network connection" 'Bad'
            }
        } else {
            Write-Color "$global:CbitCross Commit failed" 'Bad'
        }
    }
    catch {
        Write-Color "$global:CbitCross Sync failed: $_" 'Bad'
    }
    finally {
        Pop-Location
    }
}
Set-Alias -Name sync -Value Sync-Profile -Scope Global

function Save-Profile {
    <#
    .SYNOPSIS
    Quick save with custom commit message
    .PARAMETER Message
    Commit message (prompts if not provided)
    #>
    param([string]$Message)

    if (-not $Message) {
        $Message = Read-Host "Commit message"
        if ([string]::IsNullOrWhiteSpace($Message)) {
            $Message = "Profile update: $(Get-Date -Format 'yyyy-MM-dd HH:mm')"
        }
    }

    Sync-Profile -Message $Message
}
# 'sp' is a built-in alias for Set-ItemProperty — use 'save' instead
Set-Alias -Name save -Value Save-Profile -Scope Global

function Edit-Profile {
    <#
    .SYNOPSIS
    Opens profile in default editor (VS Code → Notepad++ → notepad)
    #>
    $target = "$script:ProfileRepo\Profile.ps1"

    if (Get-Command code -ErrorAction SilentlyContinue) {
        code $target
    } elseif (Get-Command npp -ErrorAction SilentlyContinue) {
        npp $target
    } else {
        notepad $target
    }
}
Set-Alias -Name ep -Value Edit-Profile -Scope Global

function Show-ProfileStatus {
    <#
    .SYNOPSIS
    Shows Git status of profile repository
    #>
    Push-Location $script:ProfileRepo
    Write-Color "`nProfile Repository Status:" 'Header'
    git status
    Pop-Location
}
# Phase 4: Renamed from 'ps' which shadows the built-in Get-Process alias
Set-Alias -Name pstat -Value Show-ProfileStatus -Scope Global

# ══════════════════════════════════════════════════════════════════════════════
# Phase 5: Background PS Version Check (daily, non-blocking)
# ══════════════════════════════════════════════════════════════════════════════
# Rationale: winget show can take 1-2s. Same pattern as git sync — fire in a
# background runspace, write result to a flag file, notify via OnIdle event.
# The daily throttle is in the flag file itself (date stamp), so the runspace
# only launches once per day.

$script:PSVersionFlag = Join-Path $env:TEMP 'ps-version-update-available.txt'
$today = (Get-Date).ToString('yyyy-MM-dd')
$script:_psVersionCheckDone = $false

# Only launch the runspace if we haven't checked today
$psVerThrottle = Join-Path $env:TEMP 'ps-version-check.txt'
$shouldCheck = $true
if (Test-Path $psVerThrottle) {
    $lastCheck = (Get-Content $psVerThrottle -Raw -ErrorAction SilentlyContinue).Trim()
    if ($lastCheck -eq $today) { $shouldCheck = $false }
}

if ($shouldCheck) {
    $today | Set-Content $psVerThrottle -Force -ErrorAction SilentlyContinue

    $verRunspace = [runspacefactory]::CreateRunspace()
    $verRunspace.Open()

    $verPS = [powershell]::Create().AddScript({
        param($CurrentMajor, $CurrentMinor, $CurrentPatch, $FlagFile)

        try {
            $output = & winget show Microsoft.PowerShell --accept-source-agreements 2>$null
            if (-not $output) { return }

            $vLine = $output | Where-Object { $_ -match '^\s*Version:\s+(.+)' }
            if (-not $vLine) { return }

            $null = $vLine -match '^\s*Version:\s+(.+)'
            $rawVer = [version]($Matches[1].Trim())
            # Normalize both to 3-part (Major.Minor.Build) to avoid
            # .NET Revision=-1 vs 0 false positive (7.6.0 vs 7.6.0.0)
            $latest  = [version]"$($rawVer.Major).$($rawVer.Minor).$($rawVer.Build)"
            $current = [version]"$CurrentMajor.$CurrentMinor.$CurrentPatch"

            if ($latest -gt $current) {
                "$latest|$current" | Set-Content $FlagFile -Force
            } else {
                if (Test-Path $FlagFile) { Remove-Item $FlagFile -Force }
            }
        }
        catch {
            if (Test-Path $FlagFile) { Remove-Item $FlagFile -Force }
        }
    }).AddArgument($PSVersionTable.PSVersion.Major).AddArgument($PSVersionTable.PSVersion.Minor).AddArgument($PSVersionTable.PSVersion.Patch).AddArgument($script:PSVersionFlag)

    $verPS.Runspace = $verRunspace
    $global:_bgVerHandle = $verPS.BeginInvoke()

    $global:_bgVerPS = $verPS
    $global:_bgVerRS = $verRunspace
}

# ══════════════════════════════════════════════════════════════════════════════
# Consolidated OnIdle Notification (git sync + version check)
# ══════════════════════════════════════════════════════════════════════════════
# Single handler for all background task results. Fires once after the first
# idle tick, checks both flag files, and displays any relevant notifications.

if (Get-Module PSReadLine) {
    $null = Register-EngineEvent -SourceIdentifier PowerShell.OnIdle -MaxTriggerCount 1 -Action {
        # ── Deferred Terminal-Icons import (saves ~30-50ms at startup) ──
        if (-not (Get-Module Terminal-Icons)) {
            Import-Module Terminal-Icons -Global -ErrorAction SilentlyContinue *>$null
        }

        # ── Git sync result ──
        $gitFlag = Join-Path $env:TEMP 'ps-profile-git-sync-result.txt'
        if (Test-Path $gitFlag) {
            $result = (Get-Content $gitFlag -Raw).Trim()
            Remove-Item $gitFlag -Force -ErrorAction SilentlyContinue

            switch ($result) {
                'updated'       { Write-Color "`n$global:CbitCheck Profile updated from GitHub — run " 'Good' -NoNewline
                                  Write-Color "Reload-Profile" 'Header' -NoNewline
                                  Write-Color " to apply" 'Good' }
                'local-changes' { Write-Color "`n$global:CbitWarnGlyph Profile sync skipped — local changes detected" 'Warn' }
                'pull-failed'   { Write-Color "`n$global:CbitCross Profile auto-pull failed — check manually" 'Bad' }
            }
        }

        # ── PS version check result ──
        $verFlag = Join-Path $env:TEMP 'ps-version-update-available.txt'
        if (Test-Path $verFlag) {
            $parts = ((Get-Content $verFlag -Raw).Trim()) -split '\|'
            if ($parts.Count -eq 2) {
                Write-Color "$([char]0x2B06) PowerShell $($parts[0]) available " 'Warn' -NoNewline
                Write-Color "(current: $($parts[1]))" 'Detail' -NoNewline
                Write-Color " — run: " 'Warn' -NoNewline
                Write-Color "winget upgrade Microsoft.PowerShell" 'Header'
            }
            Remove-Item $verFlag -Force -ErrorAction SilentlyContinue
        }

        # ── Dispose background runspaces to prevent memory leaks ──
        foreach ($prefix in @('_bgSync', '_bgVer')) {
            $ps     = (Get-Variable "${prefix}PS"     -Scope Global -ErrorAction SilentlyContinue).Value
            $handle = (Get-Variable "${prefix}Handle" -Scope Global -ErrorAction SilentlyContinue).Value
            $rs     = (Get-Variable "${prefix}RS"     -Scope Global -ErrorAction SilentlyContinue).Value
            if ($ps -and (-not $handle -or $handle.IsCompleted)) {
                try { if ($handle) { $ps.EndInvoke($handle) } } catch {}
                try { $ps.Dispose() } catch {}
                if ($rs) { try { $rs.Dispose() } catch {} }
            }
            # Clear global refs regardless — this is the only OnIdle tick
            # (MaxTriggerCount 1). Any still-running tasks become eligible
            # for GC finalizer cleanup, same as prior behavior.
            Remove-Variable "${prefix}PS","${prefix}Handle","${prefix}RS" -Scope Global -ErrorAction SilentlyContinue
        }
    }
}

# ══════════════════════════════════════════════════════════════════════════════
# Startup Message
# ══════════════════════════════════════════════════════════════════════════════

Write-Color "$global:CbitCheck Roaming PowerShell profile loaded" 'Good'

# Install optional command suggestions and their dependency on each workstation.
. (Join-Path $script:ProfileRepo 'Functions/Initialize-RoamingCommandNotFound.ps1')
Initialize-RoamingCommandNotFound

# Reset error preference
$ErrorActionPreference = 'Continue'
