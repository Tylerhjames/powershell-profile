. "$PSScriptRoot/SshFixture.ps1"
Answer @('','s','q')
Invoke-Authorization $first
Assert (($copied -split 'sk-ssh-ed25519@openssh.com').Count -eq 4 -and $copied.Contains("sudo -u 'test'")) 'One command for three public keys'
Assert (@(Get-Assignments | Where-Object State -eq Requested).Count -eq 3) 'Copy alone never confirms server installation'
Reject {New-AuthorizeCommand test @("unsafe'wrong")} 'Invalid public'
Reject {New-AuthorizeCommand "wrong'acc" @('test')} 'account'
# Exercise the generated shell body inside a throwaway home, without sudo.
$bash=Join-Path (Split-Path (Get-ProfileGitSsh) -Parent) bash.exe
$homeDir=Join-Path $testRoot 'server'
$null=New-Item -ItemType Directory -Path "$homeDir/.ssh"
$existing=Get-KeyPublicLine $keys[0]
$seed='restrict '+($existing -replace ' [a-z0-9_-]+$',' custom-label')
[IO.File]::WriteAllText("$homeDir/.ssh/authorized_keys",$seed)
$cmd=$copied.Substring($copied.IndexOf("sh -c '"))
if (!$cmd.StartsWith("sh -c 'set -eu")) {throw 'Unexpected command'}
$run='export PATH=/usr/bin:/bin; export HOME="$1"; cd "$HOME" || exit 1; '+$cmd
foreach ($attempt in 1,2) {
    & $bash --noprofile --norc -c $run test ($homeDir.Replace('\','/'))
    if ($LASTEXITCODE) {throw 'Authorization simulation failed'}
}
$serverKeys=@(Get-Content -LiteralPath "$homeDir/.ssh/authorized_keys" | Where-Object {$_})
Assert ($serverKeys.Count -eq 3 -and $serverKeys[0] -ceq $seed) 'Rerun preserves restricted entries without duplicates'
Answer @('office,nfc','i','YES','q')
Invoke-Authorization $first
Assert (@(Get-Assignments | Where-Object State -eq Installed).Count -eq 2) 'Only selected keys confirmed'
function ssh {
    Assert ($args[1] -eq 'none' -and 'IdentityAgent=none' -in $args -and 'ControlPath=none' -in $args -and
        'PasswordAuthentication=no' -in $args -and 'StrictHostKeyChecking=yes' -in $args -and '2222' -in $args) 'Isolated key-only test honors port'
    $global:LASTEXITCODE=0
    'ROAMING_SSH_VERIFIED'
}
Answer @('laptop')
Test-Destination $first
Assert (@(Get-Assignments | Where-Object State -eq Verified).Count -eq 1) 'Live login verifies only one key'
function ssh {$global:LASTEXITCODE=255}
Answer @('laptop')
Reject {Test-Destination $first} 'Login or remote echo failed'
Assert (!$verified.fixture) 'Failed retest invalidates publication'
Answer @('office','NFC')
Reject {Update-KeyStatus Replace} 'Verify the replacement'
Answer @('office','Lost')
Update-KeyStatus Lost
Assert ((Get-SshRole | Where-Object Name -eq NanoB).Status -eq 'Lost') 'Lost key disabled'
Assert (@(Get-Assignments | Where-Object State -eq RemovalPending).Count -eq 1) 'Explicit removal pending'
$cfg=Read-Text "$sshDir/identities.conf"
Assert (!$cfg.Contains($keys[2].FileName) -and $cfg.Contains($keys[0].FileName)) 'Only lost identity removed'
Answer @('1','REMOVED')
Confirm-KeyRemoval
Assert (@(Get-Assignments | Where-Object State -eq Removed).Count -eq 1) 'Manual removal tracked'
Answer @('YES')
Undo-SshChanges
Assert (@(Get-SshRole | Where-Object Status -eq Active).Count -eq 3) 'Undo restores baseline'
