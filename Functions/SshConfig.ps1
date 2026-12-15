function Read-Text([string]$Path) {
    if ([IO.File]::Exists($Path)) {return [IO.File]::ReadAllText($Path)}
    return ''
}

function ConvertTo-Settings($Value) {
    (ConvertTo-Json -InputObject $Value -Depth 8).Replace("`r`n","`n")+"`n"
}

function Get-KeyPublicLine($Key,[string]$Path="$shared/PublicKeys/$($Key.Name).pub") {
    $line=(Read-Text $Path).Trim()
    if ($line -cnotmatch '\A(sk-ssh-ed25519@openssh.com|sk-ecdsa-sha2-nistp256@openssh.com) ([A-Za-z0-9+/]+={0,2})(?: [^\r\n]*)?\z') {
        throw "Missing or invalid FIDO public key for $($Key.Name)."
    }
    $type=$Matches[1]; $encoded=$Matches[2]
    $blob=[Convert]::FromBase64String($encoded)
    $fingerprint='SHA256:'+([Convert]::ToBase64String([Security.Cryptography.SHA256]::HashData($blob))).TrimEnd('=')
    if ($fingerprint -cne $Key.Fingerprint -or $blob.Length -lt 50 -or
        [Text.Encoding]::ASCII.GetString($blob,4,$type.Length) -cne $type) {
        throw "Fingerprint or algorithm mismatch for $($Key.Name)."
    }
    "$type $encoded $($Key.PublicLabel)"
}

function Get-SshRole {
    $roles=@{}
    foreach ($k in (Get-RoamingSshKeys "$shared/keys.json")) {
        if ($k.Role -cnotmatch '\A[a-z][a-z0-9_-]{0,30}\z' -or $k.Status -cnotin 'Active','Lost','Retired') {throw "Invalid role or status for $($k.Name)."}
        if ($k.Status -eq 'Active') {
            if ($roles[$k.Role]) {throw "More than one active key for $($k.Role)."}
            $roles[$k.Role]=$true
        }
        $k
    }
}

function Assert-Destination($Row) {
    foreach ($name in @($Row.Alias)+@($Row.Also | Where-Object {$_})) {
        if ($name -notmatch '\A[a-z0-9][a-z0-9._-]{0,62}\z') {throw "Invalid alias '$name'."}
    }
    $ip=$null
    if (![ipaddress]::TryParse($Row.Address,[ref]$ip) -and
        ($Row.Address -match '^[0-9.]+$' -or $Row.Address.Length -gt 253 -or
        $Row.Address -notmatch '\A[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?(?:\.[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?)*\.?\z')) {
        throw 'Enter a DNS name or IP address without options or port.'
    }
    if ($Row.Address -match '[%\s/\[\]]' -or $Row.Port -notmatch '\A[0-9]{1,5}\z' -or [int]$Row.Port -lt 1 -or [int]$Row.Port -gt 65535) {throw 'Invalid address or port (1–65535).'}
    if (($Row.User -or $Row.Auth -eq 'YubiKey') -and $Row.User -notmatch '\A[a-z_][a-z0-9_.-]{0,63}[$]?\z') {throw 'Enter a plain account name. YubiKey hosts require one.'}
    if ($Row.Auth -notin 'Password','YubiKey','Key','Default') {throw 'Unknown authentication method.'}
    if ($Row.Auth -eq 'Key' -and $Row.Identity -notmatch '\A[a-z0-9_][a-z0-9_.-]{0,100}\z') {throw 'Choose a local identity filename under ~/.ssh.'}
    if ($Row.Scope -notin 'Roaming','Local' -or ($Row.Scope -eq 'Local' -and $Row.Auth -eq 'YubiKey')) {throw 'YubiKey assignments belong in the roaming inventory.'}
    foreach ($label in $Row.Group,$Row.Description) {
        if ($label -match '[\p{Cc}\p{Cf}\p{Zl}\p{Zp}]' -or $label.Length -gt 150) {throw 'Use a single line up to 150 characters.'}
    }
}

function Read-Destinations([string]$Text,[string]$Kind) {
    # Accept the managed subset only. Never silently discard hand-edited directives.
    $row=$null
    foreach ($raw in (($Text -split '\r?\n')+@('Host *'))) {
        $line=$raw.Trim()
        if (!$line) {continue}
        if ($line -match '^Host\s+(.+)$') {
            $names=$Matches[1] -split '\s+'
            if ($row) {
                if ($Kind -eq 'Hardware') {
                    if ($row.Identity -or $row.Auth -ne 'YubiKey') {throw 'Unexpected identity in managed hardware block.'}
                } elseif ($row.Auth -eq 'Key' -and !$seen.IdentitiesOnly) {throw 'Key entry requires IdentitiesOnly yes.'}
                Assert-Destination $row
                $row
            }
            $row=$null
            if ($names[0] -eq '*' -and $names.Count -eq 1) {continue}
            $row=[pscustomobject]@{
                Alias=$names[0]; Also=@($names | Select-Object -Skip 1); Address=''; User=''; Port=22
                Group=''; Description=''; Identity=''
                Auth=$(if ($Kind -eq 'Hardware') {'YubiKey'} else {'Default'})
                Scope=$(if ($Kind -eq 'Local') {'Local'} else {'Roaming'})
            }
            $seen=@{}
        } elseif ($line -match '^# (RoamingGroup|Description):\s*(.*)$' -and $row) {
            if ($Matches[1] -eq 'RoamingGroup') {$row.Group=$Matches[2]} else {$row.Description=$Matches[2]}
        } elseif ($line -in '# Hardware destinations','# Standard roaming destinations','# Local destinations') {continue}
        elseif (!$row -or $line -notmatch '^(\w+)\s+(\S+)$' -or $seen[$Matches[1]]) {
            throw "Unmanaged or duplicate setting in $Kind configuration. Review manually."
        } else {
            $field=$Matches[1];$value=$Matches[2];$seen[$field]=$true
            switch ($field) {
                'HostName' {$row.Address=$value}
                'User' {$row.User=$value}
                'Port' {$row.Port=$value}
                'IdentitiesOnly' {if ($value -ne 'yes') {throw 'Expected IdentitiesOnly yes.'}}
                'IdentityFile' {
                    if ($value -notmatch '^~/\.ssh/([^/]+)$' -or $seen.PubkeyAuthentication) {throw 'Use a local identity under ~/.ssh.'}
                    $row.Identity=$Matches[1];$row.Auth='Key'
                }
                'PubkeyAuthentication' {
                    if ($value -ne 'no' -or $seen.IdentityFile) {throw 'Expected PubkeyAuthentication no.'}
                    $row.Auth='Password'
                }
                default {throw "Unsupported directive $field. Use ~/.ssh/config for advanced settings."}
            }
        }
    }
}

function Get-SshDestination {
    param([string]$Search)
    $taken=@{}
    $rows=@(
        Read-Destinations ([IO.File]::ReadAllText("$shared/roaming.conf")) Hardware
        Read-Destinations ([IO.File]::ReadAllText("$shared/destinations.conf")) Standard
        Read-Destinations (Read-Text "$sshDir/local.conf") Local
    )
    foreach ($r in $rows) {
        foreach ($name in @($r.Alias)+$r.Also) {
            if ($taken[$name]) {throw "Alias $name is duplicated."}
            $taken[$name]=$true
        }
        if (!$Search -or ((($r.psobject.Properties | ForEach-Object Value) -join ' ').IndexOf($Search,[StringComparison]::OrdinalIgnoreCase) -ge 0)) {$r}
    }
}

function Format-HostBlock($Row) {
    Assert-Destination $Row
    "Host $((@($Row.Alias)+@($Row.Also | Where-Object {$_})) -join ' ')"
    if ($Row.Group) {"    # RoamingGroup: $($Row.Group)"}
    if ($Row.Description) {"    # Description: $($Row.Description)"}
    "    HostName $($Row.Address)"
    if ($Row.User) {"    User $($Row.User)"}
    if ($Row.Port -ne 22) {"    Port $($Row.Port)"}
    switch ($Row.Auth) {
        'YubiKey' {'    IdentitiesOnly yes'}
        'Password' {'    PubkeyAuthentication no'}
        'Key' {'    IdentitiesOnly yes'; "    IdentityFile ~/.ssh/$($Row.Identity)"}
    }
    ''
}

function Format-HostFile($Rows,$Heading) {
    $lines=@("# $Heading") + @(foreach ($r in $Rows) {Format-HostBlock $r})
    ($lines -join "`n").TrimEnd()+"`n"
}

function Get-DefaultRole {
    $pref=Read-Text "$sshDir/workstation.json"
    if ($pref) {
        $settings=ConvertFrom-Json -InputObject $pref
        if ($settings.Version -ne 1 -or $settings.DefaultRole -cnotmatch '\A[a-z][a-z0-9_-]{0,30}\z') {throw 'Invalid workstation settings.'}
        return $settings.DefaultRole
    }
}

function New-IdentityConfig($Rows,$Keys,[string]$DefaultRole) {
    $active=@($Keys | Where-Object Status -eq Active)
    $lines=@('# Generated by Initialize-RoamingSsh. Edit destinations with tech.')
    foreach ($r in $Rows) {
        # Host patterns can be case-sensitive on Windows. Match originalhost
        # uses hostname matching consistently for the endpoint and key.
        $aliases=(@($r.Alias)+$r.Also) -join ','
        $lines+="Match originalhost $($aliases.ToLowerInvariant())"
        $lines+=@(Format-HostBlock $r | Select-Object -Skip 1 | Where-Object {$_})
        if ($r.Auth -ne 'YubiKey') {continue}
        # Match originalhost is evaluated before HostName expansion. Only the two
        # historical office aliases have a fixed default. Explicit tags still win.
        $lines+=@('    IdentityAgent none','    PreferredAuthentications publickey','    ControlPath none')
        $plain=@($r.Alias.ToLowerInvariant())
        $office=@()
        foreach ($name in $r.Also) {
            $name=$name.ToLowerInvariant()
            if ($name -in 'core1-office','core2-office') {$office+=$name} else {$plain+=$name}
        }
        $all=($plain+$office) -join ','
        foreach ($k in $active) {
            $lines+="Match originalhost $all tagged $($k.Role)"
            $lines+="    IdentityFile ~/.ssh/$($k.FileName)"
        }
        # Windows 9.5 treats '*' as matching an absent tag. '?*' requires one character.
        foreach ($group in @(@{Names=$plain;Role=$DefaultRole},@{Names=$office;Role='office'})) {
            if (!$group.Names.Count) {continue}
            $lines+="Match originalhost $($group.Names -join ',') !tagged ?*"
            $k=$active | Where-Object Role -eq $group.Role
            if ($k) {$lines+="    IdentityFile ~/.ssh/$($k.FileName)"}
            else {$lines+=@('    IdentityFile none','    PubkeyAuthentication no')}
        }
        $exclude=($active | ForEach-Object {" !tagged $($_.Role)"}) -join ''
        $lines+=@("Match originalhost $all tagged ?*$exclude",'    IdentityFile none','    PubkeyAuthentication no','')
    }
    ($lines -join "`n").TrimEnd()+"`nHost *`n"
}

function Get-SshClients {
    $gitClient=Get-ProfileGitSsh
    if ($gitClient) {$gitClient}
    $native=Join-Path $env:WINDIR 'System32/OpenSSH/ssh.exe'
    if (Test-Path -LiteralPath $native) {$native}
}

function Get-EffectiveSsh($Exe,$Alias,$Tag,$Config) {
    $options=@('-G','-T')
    if ($Config) {$options+=@('-F',$Config.Replace('\','/'))}
    if ($Tag) {$options+=@('-P',$Tag)}
    $lines=& $Exe @options $Alias 2>&1
    if ($LASTEXITCODE) {throw "$Exe failed to read SSH configuration. $($lines -join ' ')"}
    $values=@{identityfile=@()}
    foreach ($line in $lines) {
        if ($line -match '^identityfile (.+)$') {$values.identityfile+=$Matches[1]}
        elseif ($line -match '^(\w+) (.+)$') {$values[$Matches[1]]=$Matches[2]}
    }
    $values
}

function Assert-EffectiveSsh($Values,$Row,$Key) {
    if ($Values.hostname -ine $Row.Address -or ($Row.User -and $Values.user -cne $Row.User) -or $Values.port -ne [string]$Row.Port) {
        throw "Effective endpoint differs for $($Row.Alias). Check local overrides."
    }
    if ($Row.Auth -ne 'YubiKey') {$Key=$null}
    if ($Row.Auth -eq 'Password' -or ($Row.Auth -eq 'YubiKey' -and !$Key)) {
        if ($Values.pubkeyauthentication -notin 'no','false') {throw "Unexpected key authentication for $($Row.Alias)."}
    } elseif ($Row.Auth -in 'YubiKey','Key') {
        $file=if ($Key) {$Key.FileName} else {$Row.Identity}
        if ($Values.identitiesonly -ne 'yes' -or $Values.identityfile.Count -ne 1 -or $Values.identityfile[0] -cne "~/.ssh/$file" -or
            $Values.pubkeyauthentication -in 'no','false') {throw "Unexpected identity for $($Row.Alias). Check overlapping Host settings."}
    }
}

function Get-LinkedConfig([string]$Old) {
    $include='Include "identities.conf"'
    $legacy=[IO.Path]::GetRelativePath($sshDir,"$shared/roaming.conf").Replace('\','/')
    $linked=$false
    $out=foreach ($line in ($Old -split '\r?\n')) {
        if ($line.Trim() -in @($include,"Include `"$legacy`"","Include $legacy")) {
            if (!$linked) {$include;$linked=$true}
        } else {$line}
    }
    if (!$linked) {return $Old.TrimEnd()+"`n`n# Roaming profile host settings`nHost *`n$include`nHost *`n"}
    ($out -join "`n").TrimEnd()+"`n"
}

function Sync-RoamingSshConfig {
    [CmdletBinding()]
    param([string]$DefaultRole,[switch]$CheckOnly,[switch]$Force)
    $null=New-Item -Path $sshDir -ItemType Directory -Force
    $keys=@(Get-SshRole)
    $rows=@(Get-SshDestination)
    if (!$DefaultRole) {$DefaultRole=Get-DefaultRole}
    $selected=$keys | Where-Object {$_.Role -eq $DefaultRole -and $_.Status -eq 'Active'}
    foreach ($key in $keys) {$null=Get-KeyPublicLine $key}
    $desired=New-IdentityConfig $rows $keys $DefaultRole
    $old=Read-Text "$sshDir/config"
    $link=Get-LinkedConfig $old
    $changes=[ordered]@{}
    if (!(Test-Path -LiteralPath "$sshDir/local.conf")) {$changes["$sshDir/local.conf"]="# Local destinations`n"}
    if ($DefaultRole) {
        $changes["$sshDir/workstation.json"]=ConvertTo-Settings ([ordered]@{Version=1;DefaultRole=$DefaultRole})
    }
    if ($old -match '(?im)^\s*Include\s+"?identities\.conf"?\s*$' -and !(Test-Path -LiteralPath "$sshDir/workstation.json") -and
        !(Test-Path -LiteralPath "$sshDir/identities.conf")) {throw 'Unrecognized identities.conf Include. Review it first.'}
    $current=Read-Text "$sshDir/identities.conf"
    if ($current -and !$current.StartsWith('# Generated by Initialize-RoamingSsh.')) {throw 'An unrelated identities.conf already exists. Preserved.'}
    $changes["$sshDir/identities.conf"]=$desired
    $changes["$sshDir/config"]=$link
    $different=@($changes.Keys | Where-Object {(Read-Text $_) -cne $changes[$_]})
    if (!$Force -and !$different.Count -and !$CheckOnly) {return}
    if ($CheckOnly -and $different.Count) {throw 'Local configuration is stale. Run Initialize-RoamingSsh.'}
    if (!$selected) {Write-Warning 'No active workstation default. Use an explicit active tag or Set-SshWorkstationKey.'}
    $clients=@(Get-SshClients)
    if (!$clients.Count) {throw 'No OpenSSH client found.'}
    # Only generated, whitelisted directives enter the candidate. Do not run local
    # Match exec directives just to preview a managed edit.
    $candidate=Join-Path $sshDir ("check-"+[guid]::NewGuid().ToString('N')+'.conf')
    try {
        [IO.File]::WriteAllText($candidate,$desired)
        foreach ($client in $clients) {
            $null=Get-EffectiveSsh $client 'test.invalid' '' $candidate
            foreach ($row in $rows) {
                Assert-EffectiveSsh (Get-EffectiveSsh $client $row.Alias '' $candidate) $row $selected
            }
        }
    } finally {if ([IO.File]::Exists($candidate)) {[IO.File]::Delete($candidate)}}
    $check={
        foreach ($client in $clients) {
            foreach ($row in $rows) {
                # Read through the real entry point so Windows checks Include ACLs.
                Assert-EffectiveSsh (Get-EffectiveSsh $client $row.Alias '' '') $row $selected
            }
        }
    }
    if ($different.Count) {Write-SshBatch $changes $check} else {& $check}
}

function Set-SshDefaultKey {
    param([Parameter(Mandatory)][string]$Role)
    $k=Get-SshRole | Where-Object {$_.Role -eq $Role -and $_.Status -eq 'Active'}
    if (!$k) {throw "No active key for $Role."}
    if (!(Test-Path -LiteralPath "$sshDir/$($k.FileName)" -PathType Leaf)) {throw "Import $($k.Name) on this computer first."}
    $null=Get-KeyPublicLine $k "$sshDir/$($k.FileName).pub"
    Sync-RoamingSshConfig -DefaultRole $k.Role -Force
    Write-Host "This computer now uses $($k.Role) by default."
}
