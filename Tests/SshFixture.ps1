# Dot-source only inside a test script. No connection, device, clipboard or real ~/.ssh.
$ErrorActionPreference='Stop'
$sourceRoot=Split-Path $PSScriptRoot -Parent
$testRoot=Join-Path ([IO.Path]::GetTempPath()) ('ssh-b2-'+[guid]::NewGuid().ToString('N'))
$repo=Join-Path $testRoot 'repo'
$shared=Join-Path $repo SSH
$sshDir=Join-Path $testRoot 'local'
$verified=@{}
$null=New-Item -Path $repo,$sshDir -ItemType Directory -Force
Copy-Item -LiteralPath "$sourceRoot/SSH" -Destination $shared -Recurse
foreach ($name in 'ssh','RoamingSshKeys','SshConfig','SshChanges','SshAccess','SshManager') {. "$sourceRoot/Functions/$name.ps1"}
function Assert($condition,$label) {if (!$condition) {throw "FAIL $label"};Write-Host "PASS $label"}
function Reject([scriptblock]$action,$message) {
    try {& $action} catch {if ("$_" -notmatch $message) {throw};Write-Host "PASS rejected $message";return}
    throw "Expected failure $message"
}
function Answer([string[]]$Items) {$script:answers=[Collections.Generic.Queue[string]]::new($Items)}
function Read-Host($Prompt) {if (!$script:answers.Count) {throw "Unexpected prompt $Prompt"}; $script:answers.Dequeue()}
function Set-Clipboard($Value) {$script:copied=$Value}
function ssh {throw 'Unexpected live login'}
# With -F, relative Includes still resolve against the real ~/.ssh. Point these
# fixture-only reads directly at our generated snapshot, never the real Include.
$realResolve=(Get-Command Get-EffectiveSsh).ScriptBlock
function Get-EffectiveSsh($Exe,$Alias,$Tag,$Config) {
    if (!$Config -or $Config -eq "$sshDir/config") {$Config="$sshDir/identities.conf"}
    & $realResolve $Exe $Alias $Tag $Config
}
$keys=@(Get-SshRole)
foreach ($k in $keys) {
    Set-AtomicText "$sshDir/$($k.FileName)" 'fixture - not a key'
    Set-AtomicText "$sshDir/$($k.FileName).pub" (Get-KeyPublicLine $k)
}
Set-AtomicText "$shared/roaming.conf" "Host fixture fixture-2`n    HostName example.invalid`n    User test`n    Port 2222`n    IdentitiesOnly yes`n"
Set-AtomicText "$shared/destinations.conf" "# Standard roaming destinations`n"
Set-AtomicText "$shared/authorizations.json" "[]`n"
Set-AtomicText "$repo/.gitattributes" "* text eol=lf`n"
$remote=Join-Path $testRoot 'remote.git'
foreach ($arg in @('init --bare'.Split(' ')+@($remote)),@('init','-b','main'),@('config','user.name','SSH Tests'),@('config','user.email','tests@example.invalid'),@('config','core.autocrlf','false'),@('add','.'),@('commit','-m','fixture'),@('remote','add','origin',$remote),@('push','-u','origin','main')) {
    $null=Invoke-ProfileGit $arg
}
Set-SshDefaultKey laptop
$first=Find-Destination fixture
