# Only validated, explicit paths enter a batch. Never stage the whole checkout.
function Set-AtomicText([string]$Path,[string]$Text) {
    $dir=Split-Path $Path -Parent
    if (![IO.Directory]::Exists($dir)) {$null=[IO.Directory]::CreateDirectory($dir)}
    $tmp=Join-Path $dir ('.write-'+[guid]::NewGuid().ToString('N'))
    try {
        [IO.File]::WriteAllText($tmp,$Text,[Text.UTF8Encoding]::new($false))
        if ([IO.File]::Exists($Path)) {[IO.File]::Replace($tmp,$Path,[NullString]::Value)}
        else {[IO.File]::Move($tmp,$Path)}
    } finally {if ([IO.File]::Exists($tmp)) {[IO.File]::Delete($tmp)}}
}

function Write-SshBatch($Updates,[scriptblock]$Validate) {
    $undo=[ordered]@{}
    $backup=Join-Path "$sshDir/roaming-wizard" ('backup-'+[guid]::NewGuid().ToString('N'))
    foreach ($path in $Updates.Keys) {
        $old=Read-Text $path
        if ($old -ceq $Updates[$path] -and [IO.File]::Exists($path)) {continue}
        if ([IO.File]::Exists($path)) {
            if ((Get-Item -LiteralPath $path -Force).Attributes -band [IO.FileAttributes]::ReparsePoint) {throw "Refusing to replace link $path."}
            $undo[$path]=$old
            Set-AtomicText (Join-Path $backup (Split-Path $path -Leaf)) $old
        } else {$undo[$path]=$null}
    }
    $written=@()
    try {
        foreach ($path in $undo.Keys) {
            if ((Read-Text $path) -cne [string]$undo[$path]) {throw "Concurrent edit of $path."}
            $written+=$path
            if ($null -eq $Updates[$path]) {[IO.File]::Delete($path)}
            else {Set-AtomicText $path $Updates[$path]}
        }
        if ($Validate) {& $Validate}
    } catch {
        foreach ($path in $written) {
            if ($null -eq $undo[$path]) {[IO.File]::Delete($path)}
            else {Set-AtomicText $path $undo[$path]}
        }
        throw
    }
}

function Invoke-ProfileGit([string[]]$Arguments) {
    $out=& git -C $repo @Arguments 2>&1
    if ($LASTEXITCODE) {throw "Git failed ($($Arguments[0])) $($out -join ' ')"}
    ($out -join "`n").TrimEnd()
}

function Get-BatchHash {
    $content=foreach ($name in @('roaming.conf','destinations.conf','keys.json','authorizations.json')+@(Get-SshRole | ForEach-Object {"PublicKeys/$($_.Name).pub"})) {
        "$name="+(Get-FileHash -LiteralPath "$shared/$name" -Algorithm SHA256).Hash
    }
    [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes(($content -join '|'))))
}

function Get-JournalPath {
    $id=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($repo))).Substring(0,16)
    Join-Path "$sshDir/roaming-wizard" "$id.json"
}

function Get-ChangeState {
    $text=Read-Text (Get-JournalPath)
    if (!$text) {return}
    $pending=ConvertFrom-Json -InputObject $text -AsHashtable
    if ($pending.Version -ne 3) {throw 'Older SSH batch is pending. Review it before making changes.'}
    foreach ($path in $pending.Files) {
        if ($path -cnotmatch '\ASSH/(roaming\.conf|destinations\.conf|keys\.json|authorizations\.json|PublicKeys/[A-Za-z][A-Za-z0-9_-]{0,31}\.pub)\z') {throw 'Invalid journal path.'}
    }
    $pending
}

function Assert-Batch($Pending) {
    $head=Invoke-ProfileGit @('rev-parse','HEAD')
    $branch=Invoke-ProfileGit @('branch','--show-current')
    if (!$branch) {throw 'Check out a branch before editing.'}
    if ($Pending) {
        if ($head -ne ($Pending.Commit ?? $Pending.Base) -or $branch -ne $Pending.Branch -or (Get-BatchHash) -ne $Pending.Hash) {
            throw 'Branch, revision or configuration changed outside this batch. Review it before continuing.'
        }
    }
    $status=Invoke-ProfileGit @('status','--porcelain','--untracked-files=all')
    foreach ($s in ($status -split '\n')) {
        if (!$s) {continue}
        if (!$Pending -or $Pending.Commit -or $s -cnotmatch '^( M|\?\?) (SSH/.+)$' -or $Matches[2] -cnotin $Pending.Files) {
            throw "Review other changes or staged files first ($s)."
        }
    }
}

function Save-SshChanges($Changes,[string[]]$RequireTest=@(),[string[]]$Forget=@()) {
    $updates=[ordered]@{}
    $names=@()
    foreach ($name in $Changes.Keys) {
        if ($name -eq 'local.conf') {$path="$sshDir/local.conf"}
        else {
            if ($name -cnotmatch '\A(roaming\.conf|destinations\.conf|keys\.json|authorizations\.json|PublicKeys/[A-Za-z][A-Za-z0-9_-]{0,31}\.pub)\z') {throw 'Unexpected filename.'}
            $path="$shared/$name"
        }
        if ((Read-Text $path) -ceq $Changes[$name]) {continue}
        $updates[$path]=$Changes[$name]
        if ($name -ne 'local.conf') {$names+="SSH/$name"}
    }
    if (!$updates.Count) {return}
    if ($names.Count) {
        $pending=Get-ChangeState
        Assert-Batch $pending
        if (!$pending) {
            $pending=@{Version=3;Base=(Invoke-ProfileGit @('rev-parse','HEAD'));Branch=(Invoke-ProfileGit @('branch','--show-current'));Commit=$null;Files=@();Aliases=@()}
        }
        if ($pending.Commit) {throw 'Finish publishing the pending commit first.'}
        $pending.Files=@(($pending.Files+$names) | Sort-Object -Unique)
        $pending.Aliases=@(($pending.Aliases+$RequireTest) | Where-Object {$_ -and $_ -notin $Forget} | Sort-Object -Unique)
    }
    $oldJournal=Read-Text (Get-JournalPath)
    try {
        Write-SshBatch $updates {
            if ($names.Count) {
                foreach ($key in (Get-SshRole)) {$null=Get-KeyPublicLine $key}
                $pending.Hash=Get-BatchHash
                Set-AtomicText (Get-JournalPath) (ConvertTo-Settings $pending)
            }
            Sync-RoamingSshConfig
        }
    } catch {
        if ($names.Count) {
            if ($oldJournal) {Set-AtomicText (Get-JournalPath) $oldJournal}
            else {[IO.File]::Delete((Get-JournalPath))}
        }
        throw
    }
    if ($names.Count) {Write-Host 'Saved on this computer. Review & publish to sync.'}
}

function Undo-SshChanges {
    $pending=Get-ChangeState
    if (!$pending -or $pending.Commit) {throw 'No uncommitted batch.'}
    Assert-Batch $pending
    if ('SSH/keys.json' -in $pending.Files) {
        Write-Warning 'Rollback also restores prior key statuses. Recheck lost and retired fingerprints before reconnecting.'
    }
    if ((Read-Host "Restore $($pending.Files -join ', ') from Git? Local settings, hardware and server changes remain. Type YES") -ine 'YES') {return}
    Assert-Batch $pending
    $changes=[ordered]@{}
    foreach ($file in $pending.Files) {
        $tracked=Invoke-ProfileGit @('ls-tree','--name-only',$pending.Base,'--',$file)
        if ($tracked) {$changes["$repo/$file"]=(Invoke-ProfileGit @('show',"$($pending.Base):$file"))+"`n"}
        elseif ($file -cmatch '^SSH/PublicKeys/') {$changes["$repo/$file"]=$null}
        else {throw 'Unknown baseline.'}
    }
    Write-SshBatch $changes {Sync-RoamingSshConfig}
    [IO.File]::Delete((Get-JournalPath))
    $verified.Clear()
    Write-Host 'Batch restored. This does not undo work on a server or remove any local identities.'
}

function Publish-SshChanges {
    $pending=Get-ChangeState
    if (!$pending) {Write-Host 'No SSH batch to publish.';return}
    Assert-Batch $pending
    if (!$pending.Commit) {
        Sync-RoamingSshConfig -CheckOnly
        foreach ($alias in $pending.Aliases) {
            if ($verified[$alias] -ne (Get-LoginHash $alias)) {throw "Test $alias with one authorized active key in this session first."}
        }
    }
    $remote=Invoke-ProfileGit @('remote','get-url','--push','origin')
    $ref="refs/heads/$($pending.Branch)"
    $upstream=((Invoke-ProfileGit @('ls-remote','--heads',$remote,$ref)) -split '\s+')[0]
    if ($pending.Commit -and $upstream -eq $pending.Commit) {
        [IO.File]::Delete((Get-JournalPath));Write-Host 'Existing publication confirmed.';return
    }
    if ($upstream -ne $pending.Base) {throw 'Remote branch differs from batch base. Reconcile or publish the profile installation first.'}
    if (!$pending.Commit) {
        Invoke-ProfileGit (@('diff','--')+$pending.Files) | Write-Host
        foreach ($file in $pending.Files) {
            if (!(Invoke-ProfileGit @('ls-files','--',$file))) {Write-Host "$file`n$(Read-Text "$repo/$file")"}
        }
    } else {Invoke-ProfileGit @('show',$pending.Commit) | Write-Host}
    Write-Host "Destination $remote $ref"
    if ((Read-Host 'Commit (if needed) and push this batch? Type YES') -ine 'YES') {return}
    Assert-Batch $pending
    if (!$pending.Commit) {
        Invoke-ProfileGit (@('diff','--check','--')+$pending.Files) | Out-Null
        Invoke-ProfileGit (@('add','--')+$pending.Files) | Out-Null
        if (!(Invoke-ProfileGit @('diff','--cached','--name-only'))) {
            [IO.File]::Delete((Get-JournalPath));Write-Host 'No changes left.';return
        }
        if ((Get-BatchHash) -ne $pending.Hash) {throw 'Changed while staging. Review staged files.'}
        Invoke-ProfileGit (@('commit','-m','Update SSH destinations and key inventory','--')+$pending.Files) | Write-Host
        $pending.Commit=Invoke-ProfileGit @('rev-parse','HEAD')
        Set-AtomicText (Get-JournalPath) (ConvertTo-Settings $pending)
    }
    Assert-Batch $pending
    Invoke-ProfileGit @('push','origin',"$($pending.Commit):$ref") | Write-Host
    if (((Invoke-ProfileGit @('ls-remote','--heads',$remote,$ref)) -split '\s+')[0] -ne $pending.Commit) {throw 'Remote commit not confirmed. Retry publication.'}
    [IO.File]::Delete((Get-JournalPath))
    Write-Host 'Published and confirmed.'
}
