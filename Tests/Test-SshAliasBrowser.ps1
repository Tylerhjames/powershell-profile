. "$PSScriptRoot/SshFixture.ps1"
$sample=[pscustomobject]@{Alias='sw1';Also=@('sw-one');Address='192.0.2.5';User='admin';Port=2223;Auth='Password';Group='RDC';Description='Core switch';Scope='Roaming';Identity=''}
Save-Destination $sample
foreach ($word in 'sw1','sw-one','192.0.2','rdc','admin','switch','password') {
    Assert (@(Get-SshDestination $word).Count -eq 1) "Literal search $word"
}
Assert (@(Get-SshDestination '*').Count -eq 0) 'Literal asterisk'
$before=Get-BatchHash
Answer @('s','none','a','q')
Show-SshBrowser
Assert ($before -eq (Get-BatchHash) -and !$answers.Count) 'Browser read-only'
$edit=Find-Destination sw1
$changed=$edit.psobject.Copy()
$changed.Port=2022
Save-Destination $changed $edit
Assert ((Find-Destination sw-one).Port -eq 2022) 'Alternate names retained on edit'
$local=$sample.psobject.Copy(); $local.Scope='Local'
Reject {Save-Destination $local} 'Duplicate'
$local.Alias='temporary';$local.Also=@();$local.Description="bad`nHost evil"
Reject {Save-Destination $local} 'single line'
$local.Description='';$local.Address='-oBad'
Reject {Save-Destination $local} 'DNS name'
$local.Address='192.0.2.7';$local.Port=65536
Reject {Save-Destination $local} 'port'
$local.Port=22
$before=Get-BatchHash
Save-Destination $local
Assert ($before -eq (Get-BatchHash) -and (Find-Destination temporary).Scope -eq 'Local') 'Local-only host'
$client=@(Get-SshClients)[0]
Assert-EffectiveSsh (Get-EffectiveSsh $client sw1 '' '') (Find-Destination sw1) $null
Save-Destination $null (Find-Destination sw1) -Delete
Assert (!(Get-SshDestination sw1)) 'Remove a destination'
Answer @('YES')
Undo-SshChanges
Assert (!!(Find-Destination temporary)) 'Local-only host survives rollback'
