# Private module. Managed files are data, never dot-sourced or passed to Invoke-Expression.
$ErrorActionPreference='Stop'
$repo=Split-Path $PSScriptRoot -Parent
$shared=Join-Path $repo SSH
$sshDir=Join-Path $HOME '.ssh'
$verified=@{}
. "$PSScriptRoot/SshConfig.ps1"
. "$PSScriptRoot/SshChanges.ps1"
. "$PSScriptRoot/SshAccess.ps1"
. "$PSScriptRoot/SshManager.ps1"
Export-ModuleMember -Function Invoke-SshManager,Sync-RoamingSshConfig,Get-SshDestination,Set-SshDefaultKey,Get-SshRole
