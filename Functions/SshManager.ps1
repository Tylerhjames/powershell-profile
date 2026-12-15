function Read-Setting([string]$Label,[string]$Default,[switch]$Optional) {
    $inputText=(Read-Host "$Label [$Default]").Trim()
    if ($Optional -and $inputText -eq '-') {return ''}
    if ($inputText) {return $inputText}
    $Default
}

function Find-Destination([string]$Alias) {
    if (!$Alias) {$Alias=(Read-Host 'Alias').Trim()}
    $item=Get-SshDestination | Where-Object {$_.Alias -eq $Alias -or $Alias -in $_.Also}
    if (!$item) {throw 'No matching destination.'}
    $item
}

function Save-Destination($Row,$Previous,[switch]$Delete) {
    $rows=@(Get-SshDestination)
    $changes=@{}
    $test=@();$forget=@()
    if ($Previous) {
        $found=$rows | Where-Object Alias -eq $Previous.Alias
        if ((ConvertTo-Settings $found) -cne (ConvertTo-Settings $Previous)) {throw 'Destination changed. Review again.'}
        $rows=@($rows | Where-Object Alias -ne $Previous.Alias)
        $forget=@($Previous.Alias)
    }
    if (!$Delete) {
        Assert-Destination $Row
        $rows+=$Row
        if ($Row.Auth -eq 'YubiKey') {$test=@($Row.Alias);$forget=@($forget | Where-Object {$_ -ne $Row.Alias})}
    }
    $names=@{}
    foreach ($r in $rows) {
        foreach ($name in @($r.Alias)+$r.Also) {
            if ($names[$name]) {throw "Duplicate alias $name."}
            $names[$name]=$true
        }
    }
    if ($Previous.Scope -eq 'Local' -or $Row.Scope -eq 'Local') {
        $changes['local.conf']=Format-HostFile ($rows | Where-Object Scope -eq Local) 'Local destinations'
    }
    if ($Previous.Auth -eq 'YubiKey' -or $Row.Auth -eq 'YubiKey') {
        $changes['roaming.conf']=Format-HostFile ($rows | Where-Object Auth -eq YubiKey) 'Hardware destinations'
    }
    if (($Previous.Scope -eq 'Roaming' -and $Previous.Auth -ne 'YubiKey') -or ($Row.Scope -eq 'Roaming' -and $Row.Auth -ne 'YubiKey')) {
        $changes['destinations.conf']=Format-HostFile ($rows | Where-Object {$_.Scope -eq 'Roaming' -and $_.Auth -ne 'YubiKey'}) 'Standard roaming destinations'
    }
    Save-SshChanges $changes $test $forget
}

function Edit-Destination {
    param($Previous,[string]$Alias,[string]$Address,[string]$User,[int]$Port=22,[string]$Group,[switch]$Import)
    if ($Previous) {
        $Alias=$Previous.Alias;$Address=$Previous.Address;$User=$Previous.User;$Port=$Previous.Port;$Group=$Previous.Group
    }
    Write-Host 'Enter keeps the suggested value. A dash clears optional fields. Q at the alias cancels.'
    $alias=Read-Setting 'Alias' $Alias
    if (!$alias -or $alias -eq 'Q') {return}
    $others=@(Get-SshDestination | Where-Object Alias -ne $Previous.Alias)
    if ($others | Where-Object {$_.Alias -eq $alias -or $alias -in $_.Also}) {throw 'Alias in use. Choose Edit or a different name.'}
    $address=Read-Setting 'Hostname or IP' $Address
    $related=@($others | Where-Object Address -eq $address)
    if ($related.Count) {Write-Host "Also using this address: $($related.Alias -join ', ')"}
    $portText=Read-Setting 'Port' $Port
    $user=Read-Setting 'User (optional except for YubiKey)' $User -Optional
    $groups=@($others.Group | Where-Object {$_} | Sort-Object -Unique)
    if ($groups.Count) {Write-Host "Existing groups: $($groups -join ', ')"}
    $group=Read-Setting 'Group' $Group -Optional
    $description=Read-Setting 'Description' $Previous.Description -Optional
    $also=@((Read-Setting 'Other aliases, comma separated' ($Previous.Also -join ',') -Optional) -split '[,\s]+' | Where-Object {$_})
    $methods=@('Password','YubiKey','Key','Default')
    $method=Read-Setting '[1] Password or interactive  [2] YubiKey  [3] Local key file  [4] OpenSSH defaults' $(if ($Previous) {[array]::IndexOf($methods,$Previous.Auth)+1} else {1})
    if ($method -notmatch '^[1-4]$') {throw 'Unknown method.'}
    $auth=$methods[[int]$method-1]
    $identity=''
    if ($auth -eq 'Key') {
        $identity=Read-Setting 'OpenSSH identity filename under ~/.ssh' $Previous.Identity
        if ($identity -notmatch '^[a-z0-9_][a-z0-9_.-]{0,100}$' -or $identity -match '\.(ppk|pub)$' -or
            !(Test-Path -LiteralPath "$sshDir/$identity" -PathType Leaf)) {throw 'Select an existing local OpenSSH private key filename.'}
        if ($identity -in (Get-SshRole).FileName) {throw 'Choose YubiKey for registered hardware handles.'}
    }
    $scope='Roaming'
    if ($auth -ne 'YubiKey') {
        $scope=Read-Setting 'Storage (Roaming or Local)' ($Previous.Scope ?? 'Roaming')
        if ($scope -eq 'local') {$scope='Local'} elseif ($scope -eq 'roaming') {$scope='Roaming'}
    }
    $row=[pscustomobject]@{Alias=$alias;Also=$also;Address=$address;User=$user;Port=$portText;Group=$group;Description=$description;Identity=$identity;Auth=$auth;Scope=$scope}
    Assert-Destination $row
    Write-Host "$scope / $auth / $alias"
    Format-HostBlock $row | Out-Host
    if ($Previous.Auth -eq 'YubiKey') {Write-Warning 'Previous account authorizations remain on the server. Review them separately.'}
    if ((Read-Host 'Save this configuration? Type YES') -ne 'YES') {return}
    Save-Destination $row $Previous
    Write-Host "Saved. Connect with ssh $alias"
    if ($auth -eq 'YubiKey') {
        if ((Read-Host 'Authorize public keys now? [Y/n]') -notin 'n','no') {Invoke-Authorization $row}
    } elseif (!$Import) {
        switch (Read-Host '[C] Connect  [T] Test port  [P] Publish  [Enter] Back') {
            'C' {ssh $alias}
            'T' {Test-Destination $row}
            'P' {Publish-SshChanges}
        }
    }
}

function Show-SshBrowser([string]$Search) {
    while ($true) {
        $rows=@(Get-SshDestination -Search $Search | Sort-Object Group,Alias)
        Write-Host "SSH destinations  |  Default role $(Get-DefaultRole)  |  Filter $Search"
        $index=0; $numbers=@{Value=0}
        $rows | Select-Object @{n='#';e={(++$numbers.Value)}},Group,Alias,Address,Port,User,Auth,Scope,Description | Format-Table -AutoSize -Wrap | Out-Host
        $answer=(Read-Host '[number] Connect  [S] Search  [A] All  [E] Edit  [Q] Back').Trim()
        if (!$answer -or $answer -eq 'q') {return}
        if ($answer -eq 's') {$Search=Read-Host 'Search';continue}
        if ($answer -eq 'a') {$Search='';continue}
        if ($answer -eq 'e') {Edit-Destination -Previous (Find-Destination);continue}
        if (![int]::TryParse($answer,[ref]$index) -or $index -lt 1 -or $index -gt $rows.Count) {continue}
        $row=$rows[$index-1]
        if ($row.Auth -eq 'YubiKey') {
            $roles=@(Get-SshRole | Where-Object Status -eq Active)
            $role=Read-Setting "Role ($($roles.Role -join ', '))" (Get-DefaultRole)
            $selected=$roles | Where-Object Role -eq $role
            if (!$selected -or ![IO.File]::Exists("$sshDir/$($selected.FileName)")) {throw 'Choose an active role with an imported handle.'}
            ssh -P $selected.Role $row.Alias
        } else {ssh $row.Alias}
    }
}

function Import-PuttyDestinations {
    $sessions=@(Get-ChildItem -LiteralPath 'HKCU:\Software\SimonTatham\PuTTY\Sessions' | ForEach-Object {
        $s=Get-ItemProperty -LiteralPath $_.PSPath
        if ($s.Protocol -eq 'ssh' -and $s.HostName) {
            [pscustomobject]@{Alias=[uri]::UnescapeDataString($_.PSChildName);Address=$s.HostName;Port=$s.PortNumber;User=$s.UserName
                PPK=[bool]$s.PublicKeyFile;Advanced=[bool]($s.ProxyMethod -or $s.PortForwardings -or $s.RemoteCommand)}
        }
    })
    foreach ($s in $sessions) {
        $s | Format-Table -AutoSize | Out-Host
        if ($s.PPK -or $s.Advanced) {Write-Warning 'Only the address, user and port can be imported. PPK files and session options are not copied.'}
        if (Get-SshDestination | Where-Object {$_.Alias -eq $s.Alias -or $s.Alias -in $_.Also}) {Write-Host 'Alias already in use. Skipping.';continue}
        $answer=Read-Host '[I] Review and import  [Enter] Skip  [Q] Stop'
        if ($answer -eq 'q') {return}
        if ($answer -eq 'i') {
            Edit-Destination -Alias ($s.Alias -replace '[^a-z0-9._-]','-') -Address $s.Address -User $s.User -Port $s.Port -Import
        }
    }
}

function Show-KeyMenu {
    while ($true) {
        Write-Host "YubiKey management  |  Default role $(Get-DefaultRole)"
        Get-SshRole | Select-Object Name,Role,Status,@{n='Local pair';e={
            [IO.File]::Exists("$sshDir/$($_.FileName)") -and [IO.File]::Exists("$sshDir/$($_.FileName).pub")
        }},Fingerprint | Format-Table -Wrap | Out-Host
        Write-Host '[1] Set default role   [2] Import registered key   [3] Repair settings'
        Write-Host '[4] Register key       [5] Replace key             [6] Report lost'
        Write-Host '[7] Retire key         [A] Authorize on a server   [B] Review assignments'
        Write-Host '[R] Review removals    [T] Test a login            [Q] Back'
        switch (Read-Host 'Choose') {
            '1' {Set-SshDefaultKey (Read-Host 'Role')}
            '2' {Initialize-RoamingSsh -ImportKey (Read-Host 'Registered name')}
            '3' {Sync-RoamingSshConfig -Force}
            '4' {Register-SshKey}
            '5' {Update-KeyStatus Replace}
            '6' {Update-KeyStatus Lost}
            '7' {Update-KeyStatus Retired}
            'A' {Invoke-Authorization (Find-Destination)}
            'B' {Show-Assignments}
            'R' {Confirm-KeyRemoval}
            'T' {Test-Destination (Find-Destination)}
            'Q' {return}
        }
    }
}

function Invoke-SshManager {
    param([ValidateSet('Menu','Browse','Add','Diagnostics')]$Action='Menu',[string]$Search,[hashtable]$Options=@{})
    if ($Action -eq 'Browse') {Show-SshBrowser $Search;return}
    if ($Action -eq 'Add') {Edit-Destination @Options;return}
    if ($Action -eq 'Diagnostics') {
        Write-Host "Workstation role $(Get-DefaultRole)"
        Get-SshClients | ForEach-Object {Write-Host $_; & $_ -V}
        Sync-RoamingSshConfig -CheckOnly
        foreach ($k in (Get-SshRole)) {$null=Get-KeyPublicLine $k}
        Write-Host 'Configuration and public fingerprints validated. No login attempted.'
        return
    }
    while ($true) {
        $title="`nSSH Connection Manager  |  Default role $(Get-DefaultRole)"
        if (Get-Command Write-Color -ErrorAction SilentlyContinue) {Write-Color $title 'Header'} else {Write-Host $title}
        Write-Host '[1] Add SSH destination'
        Write-Host '[2] Browse / connect'
        Write-Host '[3] Edit destination'
        Write-Host '[4] Remove destination'
        Write-Host '[5] Test connection'
        Write-Host '[K] YubiKey management'
        Write-Host '[A] Authorize keys on a server'
        Write-Host '[R] Resume pending login tests'
        Write-Host '[I] Review PuTTY sessions for import'
        Write-Host '[D] Diagnostics'
        Write-Host '[P] Review & publish'
        Write-Host '[U] Undo pending roaming batch'
        Write-Host '[Q] Return'
        try {
            $state=$null
            try {$state=Get-ChangeState} catch {Write-Warning $_}
            if ($state) {Write-Host "Pending $($state.Files -join ', ')  |  Required tests $($state.Aliases -join ', ')"}
            switch ((Read-Host 'Choose').Trim()) {
                '1' {Edit-Destination}
                '2' {Show-SshBrowser}
                '3' {Edit-Destination -Previous (Find-Destination)}
                '4' {
                    $r=Find-Destination
                    $r | Format-List | Out-Host
                    if ((Read-Host 'Delete this block and all its aliases? Server access is unchanged. Type DELETE') -eq 'DELETE') {
                        Save-Destination $null $r -Delete
                    }
                }
                '5' {Test-Destination (Find-Destination)}
                'K' {Show-KeyMenu}
                'A' {Invoke-Authorization (Find-Destination)}
                'R' {
                    $needsTest=@($state.Aliases | Where-Object {$_ -and $verified[$_] -ne (Get-LoginHash $_)})
                    if (!$needsTest.Count) {Write-Host 'No pending logins.'}
                    foreach ($name in $needsTest) {
                        $step=Read-Host "$name  [A] Authorize  [T] Test  [Q] Back"
                        if ($step -eq 'A') {Invoke-Authorization (Find-Destination $name)}
                        elseif ($step -eq 'T') {Test-Destination (Find-Destination $name)}
                        else {break}
                        if ($verified[$name] -ne (Get-LoginHash $name)) {break}
                    }
                }
                'I' {Import-PuttyDestinations}
                'D' {Invoke-SshManager Diagnostics}
                'P' {Publish-SshChanges}
                'U' {Undo-SshChanges}
                'Q' {if ($state) {Write-Host 'Pending work retained locally.'};return}
            }
        } catch {Write-Warning $_}
    }
}
