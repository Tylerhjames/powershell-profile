. "$PSScriptRoot/SshFixture.ps1"
Answer @('','','','','RDC','Router','','1','Roaming','YES','','Q')
Edit-Destination -Alias 'router' -Address '192.0.2.10' -User 'tech' -Port 2222
$router=Find-Destination router
Assert ($router.Port -eq 2222 -and $router.Auth -eq 'Password' -and $router.Group -eq 'RDC') 'Quick add accepts provided properties'
Assert ($answers.Count -eq 1) 'No hardware prompts for password destinations'
Invoke-SshManager
Answer @('YES')
Publish-SshChanges
Assert ((Invoke-ProfileGit @('diff','HEAD~1','HEAD','--name-only')) -eq 'SSH/destinations.conf') 'Standard host publish only includes destinations'
Answer @('K','1','nfc','q','q')
Invoke-SshManager
Assert ((Get-DefaultRole) -eq 'nfc') 'Key menu sets workstation preference'
Answer @('K','2','NanoC','q','q')
function Initialize-RoamingSsh {param($ImportKey) $script:imported=$ImportKey}
Invoke-SshManager
Assert ($imported -eq 'NanoC') 'Key import menu'
# Synthetic fourth registry entry and public blob. No device required.
function Add-RoamingSshKey {
    param($RegisteredKeys)
    $p=(Get-KeyPublicLine $RegisteredKeys[0]).Split(' ')
    $blob=[Convert]::FromBase64String($p[1])
    $blob[40]=$blob[40] -bxor 1
    $fp='SHA256:'+([Convert]::ToBase64String([Security.Cryptography.SHA256]::HashData($blob))).TrimEnd('=')
    Set-AtomicText "$sshDir/id_fixture.pub" "$($p[0]) $([Convert]::ToBase64String($blob)) mock"
    Set-AtomicText "$sshDir/id_fixture" 'test'
    [pscustomobject]@{Name='NanoC';FileName='id_fixture';PublicLabel='mock';Fingerprint=$fp}
}
Answer @('field','n')
Register-SshKey
Assert (@(Get-SshRole).Count -eq 4 -and (Test-Path "$shared/PublicKeys/NanoC.pub")) 'New role and public key added together'
Answer @('YES')
Publish-SshChanges
$changed=(Invoke-ProfileGit @('diff','HEAD~1','HEAD','--name-only')) -split '\n'
Assert ($changed.Count -eq 2 -and 'SSH/PublicKeys/NanoC.pub' -in $changed -and 'SSH/keys.json' -in $changed) 'New public file and registry only'
Set-Assignment $first @((Get-SshRole | Where-Object Role -eq field)) Verified
Answer @('office','NanoC','Replace')
Update-KeyStatus Replace
Assert ((Get-SshRole | Where-Object {$_.Role -eq 'office' -and $_.Status -eq 'Active'}).Name -eq 'NanoC') 'Replacement preserves stable role'
Assert ((Get-DefaultRole) -eq 'nfc') 'Other roles unchanged'
