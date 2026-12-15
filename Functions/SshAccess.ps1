function Get-Assignments {
    $records=ConvertFrom-Json -InputObject ([IO.File]::ReadAllText("$shared/authorizations.json"))
    foreach ($item in $records) {
        if ($item.State -notin 'Requested','Installed','Verified','RemovalPending','Removed' -or
            $item.Fingerprint -cnotmatch '^SHA256:[A-Za-z0-9+/]{43}$') {throw 'Invalid server access record.'}
        $item
    }
}

function Get-Assignment($Row,$Key,$Records) {
    $Records | Where-Object {$_ -and $_.Address -ieq $Row.Address -and $_.User -ceq $Row.User -and
        $_.Port -eq $Row.Port -and $_.Fingerprint -ceq $Key.Fingerprint} | Select-Object -First 1
}

function Set-Assignment($Row,$Keys,[string]$State) {
    $records=@(Get-Assignments)
    foreach ($key in $Keys) {
        $item=Get-Assignment $Row $key $records
        if (!$item) {
            $item=[pscustomobject]@{Alias=$Row.Alias;Address=$Row.Address;Port=[int]$Row.Port;User=$Row.User
                Key=$key.Name;Fingerprint=$key.Fingerprint;State='';Updated=''}
            $records+=$item
        }
        if ($State -eq 'Requested' -and $item.State -in 'Verified','Installed') {continue}
        if ($State -eq 'Installed' -and $item.State -eq 'Verified') {continue}
        $item.Alias=$Row.Alias
        $item.State=$State
        $item.Updated=[datetime]::UtcNow.ToString('o')
    }
    Save-SshChanges @{'authorizations.json'=(ConvertTo-Settings $records)}
}

function Show-Assignments {
    $records=@(Get-Assignments)
    $keys=@(Get-SshRole)
    $display=foreach ($r in (Get-SshDestination | Where-Object Auth -eq YubiKey)) {
        $fields=[ordered]@{Alias=$r.Alias;User=$r.User;Port=$r.Port}
        foreach ($k in $keys) {
            $entry=Get-Assignment $r $k $records
            $fields[$k.Role+' / '+$k.Name]=if ($entry) {$entry.State} else {'Unknown'}
        }
        [pscustomobject]$fields
    }
    $display | Format-Table -Wrap | Out-Host
    Write-Host 'Requested means selected for installation. Installed means operator confirmed. Verified requires a successful key login.'
    $records | Where-Object State -eq RemovalPending | Format-Table Alias,User,Address,Port,Key,State -AutoSize | Out-Host
}

function New-AuthorizeCommand([string]$User,[string[]]$Lines) {
    if ($User -notmatch '\A[a-z_][a-z0-9_.-]{0,63}[$]?\z' -or !$Lines.Count) {throw 'Check account and public keys.'}
    foreach ($line in $Lines) {
        if ($line -cnotmatch '\A(sk-ssh-ed25519@openssh.com|sk-ecdsa-sha2-nistp256@openssh.com) [A-Za-z0-9+/]+={0,2} [A-Za-z0-9_-]+\z') {throw 'Invalid public key.'}
    }
    # The data arguments are validated and quoted. Match the blob anywhere so
    # restricted or commented entries never get an unrestricted duplicate.
    $scriptText=@'
set -eu
umask 077
mkdir -p "$HOME/.ssh"
f="$HOME/.ssh/authorized_keys"
test ! -L "$f"
touch "$f"
chmod 700 "$HOME/.ssh"
chmod 600 "$f"
for key do
    blob=${key#* }
    blob=${blob%% *}
    if grep -Fq -- "$blob" "$f"; then
        echo "Present or commented, review if needed: ${key##* }"
    else
        rc=$?
        test "$rc" = 1 || exit "$rc"
        printf "\n%s\n" "$key" >> "$f"
        echo "Added ${key##* }"
    fi
done
'@
    $arguments=($Lines | ForEach-Object {"'$_'"}) -join ' '
    ("sudo -u '$User' -H sh -c '$scriptText' sh $arguments").Replace("`r`n","`n")
}

function Select-ActiveKeys {
    $active=@(Get-SshRole | Where-Object Status -eq 'Active')
    if (!$active.Count) {throw 'No active keys.'}
    $active | Format-Table Name,Role,Fingerprint -AutoSize | Out-Host
    $selection=(Read-Host 'Roles to authorize, comma separated [all active] or Q to cancel').Trim()
    if ($selection -eq 'q') {return}
    if (!$selection -or $selection -eq 'all') {return $active}
    $roles=@($selection -split '[,\s]+' | Sort-Object -Unique)
    $chosen=@($active | Where-Object Role -in $roles)
    if ($chosen.Count -ne $roles.Count) {throw 'Unknown or inactive role.'}
    $chosen
}

function Invoke-Authorization($Row) {
    if ($Row.Auth -ne 'YubiKey') {throw 'Select a YubiKey destination.'}
    Write-Host "Authorize keys for $($Row.User)@$($Row.Address) on port $($Row.Port). Keep a working session open."
    $chosen=@(Select-ActiveKeys)
    if (!$chosen.Count) {return}
    $lines=@(foreach ($key in $chosen) {Get-KeyPublicLine $key})
    $command=New-AuthorizeCommand $Row.User $lines
    Write-Host "Selected $($chosen.Name -join ', '). Run only on the intended Linux server in an existing authorized session."
    while ($true) {
        switch ((Read-Host '[S] Copy sudo command  [C] Copy public lines  [I] Confirm installed  [T] Test one key  [Q] Back')) {
            'S' {Set-Assignment $Row $chosen Requested; Set-Clipboard -Value $command;Write-Host 'Command copied. No installation confirmed.'}
            'C' {Set-Assignment $Row $chosen Requested;Set-Clipboard -Value ($lines -join "`n");Write-Host 'Public lines copied.'}
            'I' {
                if ((Read-Host 'Checked ALL selected keys in the intended account on the server? Type YES') -eq 'YES') {Set-Assignment $Row $chosen Installed}
            }
            'T' {Test-Destination $Row;return}
            'Q' {return}
        }
    }
}

function Get-LoginHash($Alias) {
    $r=Get-SshDestination | Where-Object Alias -eq $Alias
    if (!$r) {throw "No such destination $Alias."}
    # Bind each test to this endpoint and the registry. Adding another server
    # or updating its evidence must not invalidate all prior batch tests.
    $route=(Format-HostBlock $r) -join "`n"
    $registryHash=(Get-FileHash -LiteralPath "$shared/keys.json").Hash
    [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($registryHash+$route)))
}

function Test-Destination($Row) {
    if ($Row.Auth -ne 'YubiKey') {
        $tcp=[Net.Sockets.TcpClient]::new()
        try {
            $task=$tcp.ConnectAsync([string]$Row.Address,[int]$Row.Port)
            if (!$task.Wait(5000)) {throw 'TCP timeout.'}
            Write-Host 'TCP port reachable. Authentication has not been tested.'
        } finally {$tcp.Dispose()}
        return
    }
    $verified.Remove($Row.Alias)
    $hash=Get-LoginHash $Row.Alias
    $role=(Read-Host "Test role [$(Get-DefaultRole)]").Trim()
    if (!$role) {$role=Get-DefaultRole}
    $key=Get-SshRole | Where-Object {$_.Status -eq 'Active' -and $_.Role -eq $role}
    if (!$key) {throw 'Select an active role.'}
    $null=Get-KeyPublicLine $key
    $path=Join-Path $sshDir $key.FileName
    if (![IO.File]::Exists($path)) {throw "Import $($key.Name) on this computer first."}
    $null=Get-KeyPublicLine $key "$path.pub"
    $client=Get-ProfileGitSsh
    if (!$client) {throw 'Git OpenSSH is required for the hardware test.'}
    $resolved=Get-EffectiveSsh $client $Row.Alias $key.Role ''
    Assert-EffectiveSsh $resolved $Row $key
    Write-Host "Testing $($Row.User)@$($Row.Address) port $($Row.Port) with $($key.Name). Verify unknown host fingerprints separately."
    $options=@('-F','none','-o','StrictHostKeyChecking=yes','-o','IdentitiesOnly=yes','-o','IdentityAgent=none',
        '-o','CertificateFile=none','-o','PreferredAuthentications=publickey','-o','PasswordAuthentication=no',
        '-o','KbdInteractiveAuthentication=no','-o','ControlMaster=no','-o','ControlPath=none','-o','ConnectTimeout=15',
        '-i',$path.Replace('\','/'),'-p',$Row.Port,'-l',$Row.User,$Row.Address,'echo ROAMING_SSH_VERIFIED')
    $result=ssh @options
    if ($LASTEXITCODE -or 'ROAMING_SSH_VERIFIED' -notin $result) {throw 'Login or remote echo failed. No verification recorded.'}
    if ($hash -ne (Get-LoginHash $Row.Alias)) {throw 'Configuration changed. Retest.'}
    Set-Assignment $Row @($key) Verified
    $verified[$Row.Alias]=$hash
    Write-Host "Verified $($key.Name) for $($Row.Alias)."
}

function Update-KeyStatus([string]$Action) {
    $keys=@(Get-SshRole)
    $active=@($keys | Where-Object Status -eq Active)
    $active | Format-Table Name,Role,Fingerprint | Out-Host
    $role=(Read-Host "Role to mark $Action").Trim()
    $old=$active | Where-Object Role -eq $role
    if (!$old) {throw 'Unknown active role.'}
    $rows=@(Get-SshDestination | Where-Object Auth -eq YubiKey)
    $records=@(Get-Assignments)
    if ($Action -eq 'Replace') {
        $name=Read-Host 'Replacement key name (register first under a temporary role)'
        $other=$active | Where-Object Name -eq $name
        if (!$other -or $other.Name -eq $old.Name) {throw 'Choose a different active key.'}
        foreach ($row in $rows) {
            $prior=Get-Assignment $row $old $records
            if ($prior.State -eq 'Removed') {continue}
            if ((Get-Assignment $row $other $records).State -ne 'Verified') {
                throw "Verify the replacement on $($row.Alias) first. For lost hardware use Lost immediately."
            }
        }
        Write-Host "$name will move from $($other.Role) to $($old.Role). Review computers using the temporary role."
        $other.Role=$old.Role
    }
    $old.Status=if ($Action -eq 'Lost') {'Lost'} else {'Retired'}
    foreach ($r in $rows) {
        if (!(Get-Assignment $r $old $records)) {
            $records+=[pscustomobject]@{Alias=$r.Alias;Address=$r.Address;User=$r.User;Port=$r.Port;Key=$old.Name;Fingerprint=$old.Fingerprint;State='Unknown';Updated=''}
        }
    }
    foreach ($item in $records) {
        if ($item.Fingerprint -ceq $old.Fingerprint -and $item.State -ne 'Removed') {
            $item.State='RemovalPending';$item.Updated=[datetime]::UtcNow.ToString('o')
        }
    }
    Write-Warning "Disables $($old.Name) in the manager. Revoke on EVERY affected account separately, including untracked servers. Check backup access."
    if ((Read-Host "Type $Action to confirm") -ne $Action) {return}
    Save-SshChanges @{'keys.json'=(ConvertTo-Settings $keys);'authorizations.json'=(ConvertTo-Settings $records)}
    Show-Assignments
}

function Confirm-KeyRemoval {
    $all=@(Get-Assignments)
    $todo=@($all | Where-Object State -eq RemovalPending)
    if (!$todo.Count) {Write-Host 'No recorded removals pending.';return}
    for ($i=0;$i -lt $todo.Count;$i++) {
        $item=$todo[$i]
        Write-Host "[$($i+1)] $($item.User)@$($item.Address) port $($item.Port)  $($item.Key)  $($item.Fingerprint)"
    }
    $n=Read-Host 'Number to review, Enter to return'
    if (!$n) {return}
    if ($n -notmatch '^\d+$' -or [int]$n -lt 1 -or [int]$n -gt $todo.Count) {throw 'Invalid selection.'}
    $item=$todo[[int]$n-1]
    Write-Host "Use another authorized session. Remove only the matching key on $($item.User)@$($item.Address) and verify its absence. Check all authorization sources."
    Write-Host $item.Fingerprint
    if ((Read-Host 'To record a confirmed removal, type REMOVED') -ne 'REMOVED') {return}
    $item.State='Removed';$item.Updated=[datetime]::UtcNow.ToString('o')
    Save-SshChanges @{'authorizations.json'=(ConvertTo-Settings $all)}
}

function Register-SshKey {
    $keys=@(Get-SshRole)
    $role=(Read-Host 'New role, e.g. field').Trim().ToLowerInvariant()
    if ($role -cnotmatch '\A[a-z][a-z0-9_-]{0,30}\z' -or ($keys | Where-Object {$_.Status -eq 'Active' -and $_.Role -eq $role})) {throw 'Choose an available lowercase role.'}
    Assert-Batch (Get-ChangeState)
    $entry=Add-RoamingSshKey -RegisteredKeys $keys
    if (!$entry) {return}
    $entry | Add-Member Role $role
    $entry | Add-Member Status Active
    $line=Get-KeyPublicLine $entry "$sshDir/$($entry.FileName).pub"
    Save-SshChanges @{'keys.json'=(ConvertTo-Settings ($keys+@($entry)));"PublicKeys/$($entry.Name).pub"="$line`n"}
    if ((Read-Host "Make $role this computer's default? [y/N]") -eq 'Y') {Set-SshDefaultKey $role}
    Show-Assignments
    Write-Host 'Choose Authorize to set up existing accounts. Registration alone grants no access.'
}
