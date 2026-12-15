. "$PSScriptRoot/SshFixture.ps1"
foreach ($client in Get-SshClients) {
    $upper=Get-EffectiveSsh $client FIXTURE '' ''
    Assert ($upper.hostname -eq 'example.invalid' -and $upper.user -ceq 'test') 'Mixed-case aliases retain endpoint'
    foreach ($tag in '','nfc','office','laptop','typo','field') {
        $key=$keys | Where-Object Role -eq $(if ($tag) {$tag} else {'laptop'})
        $values=Get-EffectiveSsh $client fixture $tag ''
        Assert-EffectiveSsh $values $first $key
        Assert ($values.identityfile.Count -eq 1) "One mapping for $tag on $client"
    }
}
Set-SshDefaultKey office
Assert ((Get-DefaultRole) -eq 'office') 'Workstation selection persists independently'
Reject {Set-SshDefaultKey unknown} 'No active'
$before=Read-Text "$sshDir/identities.conf"
Reject {Save-SshChanges @{'roaming.conf'="Host bad`n  ProxyCommand nope"}} 'Unsupported directive'
Assert ((Read-Text "$sshDir/identities.conf") -ceq $before -and !(Test-Path -LiteralPath (Get-JournalPath))) 'Reject without replacing live config or creating stale journal'
$sample="Host old`n    User me`nHost *`nInclude `"identities.conf`"`nHost *.lan`n    User tech`n"
Assert ((Get-LinkedConfig $sample) -ceq $sample) 'Retain local context'
$updated=$first.psobject.Copy()
$updated.Group='Lab'
Save-Destination $updated $first
Reject {Publish-SshChanges} 'Test fixture'
$hash=Get-LoginHash fixture
$verified.fixture=$hash
Answer @('R','Q')
Invoke-SshManager
Assert (!$answers.Count) 'Resume skips verified hosts'
Answer @('NO')
Publish-SshChanges
Assert (!!(Get-ChangeState)) 'Decline leaves batch'
$original=Read-Text "$shared/keys.json"
[IO.File]::AppendAllText("$shared/keys.json"," ")
Reject {Publish-SshChanges} 'outside this batch'
Set-AtomicText "$shared/keys.json" $original
Invoke-ProfileGit @('add','SSH/roaming.conf') | Out-Null
Reject {Publish-SshChanges} 'staged'
Invoke-ProfileGit @('restore','--staged','SSH/roaming.conf') | Out-Null
Answer @('YES')
Undo-SshChanges
Assert (!(Get-ChangeState) -and !(Find-Destination fixture).Group) 'Undo restores configuration'
Save-Destination $updated $first
$verified.fixture=Get-LoginHash fixture
# Fail after commit, then confirm the retry uses that exact commit.
$gitCommand=(Get-Command Invoke-ProfileGit).ScriptBlock
function Invoke-ProfileGit([string[]]$Arguments) {
    if ($Arguments[0] -eq 'push') {throw 'Mocked push failure'}
    & $gitCommand $Arguments
}
Answer @('YES')
Reject {Publish-SshChanges} 'Mocked push failure'
$commit=(Get-ChangeState).Commit
Assert (!!$commit) 'Pending commit retained'
Set-Item Function:Invoke-ProfileGit $gitCommand
Answer @('YES')
Publish-SshChanges
Assert (!(Get-ChangeState) -and (Invoke-ProfileGit @('rev-parse','origin/main')) -eq $commit) 'Local remote confirmed on retry'
