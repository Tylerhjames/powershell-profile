# Keep heavy editor code out of the prompt startup path.
function global:Import-ProfileSshManager {
    if (!(Get-Module RoamingSsh)) {
        Import-Module (Join-Path $PSScriptRoot 'RoamingSsh.psm1') -Global -ErrorAction Stop
    }
}

function global:sshmenu {
    param([string]$Search)
    Import-ProfileSshManager
    Invoke-SshManager -Action Browse -Search $Search
}

function global:Add-SshDestination {
    param([string]$Alias,[Alias('HostName')][string]$Address,[string]$User,[ValidateRange(1,65535)][int]$Port=22,[string]$Group)
    Import-ProfileSshManager
    Invoke-SshManager -Action Add -Options $PSBoundParameters
}

function global:Set-SshWorkstationKey {
    param([Parameter(Mandatory)][string]$Role)
    Import-ProfileSshManager
    Set-SshDefaultKey -Role $Role
}

function global:Update-ProfileSshConfig {
    $dir=Join-Path $HOME '.ssh'
    $prefs=Join-Path $dir 'workstation.json'
    $live=Join-Path $dir 'identities.conf'
    $root=Join-Path (Split-Path $PSScriptRoot -Parent) SSH
    if (!(Test-Path -LiteralPath $prefs)) {
        if (Test-Path -LiteralPath "$dir/config") {
            $oldPath=[IO.Path]::GetRelativePath($dir,"$root/roaming.conf").Replace('\','/')
            if ([IO.File]::ReadAllText("$dir/config").Contains($oldPath)) {
                Write-Warning 'Choose your workstation default with Initialize-RoamingSsh -DefaultRole office (or laptop) before using managed aliases.'
            }
        }
        return
    }
    $last=[IO.File]::GetLastWriteTimeUtc($live)
    foreach ($file in @($prefs,"$dir/local.conf","$root/roaming.conf","$root/destinations.conf","$root/keys.json","$PSScriptRoot/SshConfig.ps1")) {
        if ([IO.File]::GetLastWriteTimeUtc($file) -gt $last) {
            try {
                Import-ProfileSshManager
                Sync-RoamingSshConfig -ErrorAction Stop
            } catch {Write-Warning "SSH refresh failed. Previous configuration retained. $_"}
            break
        }
    }
}

$completeSsh={
    param($wordToComplete,$commandAst,$cursorPosition)
    Import-ProfileSshManager
    $parts=@($commandAst.CommandElements | Where-Object {$_.Extent.EndOffset -le $cursorPosition} | ForEach-Object {$_.Extent.Text})
    $cmd=$parts[0] -replace '\.exe$',''
    $word=[string]$wordToComplete
    $before=if ($word) {$parts.Count-2} else {$parts.Count-1}
    if ($cmd -eq 'ssh' -and $before -ge 1 -and $parts[$before] -ceq '-P') {
        Get-SshRole | Where-Object {$_.Status -eq 'Active' -and $_.Role.StartsWith($word,[StringComparison]::OrdinalIgnoreCase)} | ForEach-Object {$_.Role}
        return
    }
    if ($word -match '^[-.]|[/\\:]') {return}
    $prefix=if ($word -match '^([^@]+@)') {$Matches[1]} else {''}
    $partial=$word.Substring($prefix.Length)
    $suffix=if ($cmd -eq 'scp') {':'} else {''}
    foreach ($row in (Get-SshDestination)) {
        if ($row.Alias.StartsWith($partial,[StringComparison]::OrdinalIgnoreCase)) {
            [Management.Automation.CompletionResult]::new("$prefix$($row.Alias)$suffix",$row.Alias,'ParameterValue',"$($row.Group) $($row.Address) $($row.Auth)")
        }
    }
    if ($cmd -eq 'scp' -and !$prefix) {
        [Management.Automation.CompletionCompleters]::CompleteFilename($word)
    }
}
Register-ArgumentCompleter -Native -CommandName ssh,ssh.exe,scp,scp.exe,sftp,sftp.exe -ScriptBlock $completeSsh
