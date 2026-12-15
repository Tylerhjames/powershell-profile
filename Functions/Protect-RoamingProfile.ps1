function Protect-RoamingProfile {
    # Only change the profile checkout (or its SSH child). Leave C:\Git, siblings
    # and existing .ssh credentials alone. Future Git replacements inherit this ACL.
    [CmdletBinding(SupportsShouldProcess)]
    param([switch]$SshOnly)
    if (!$IsWindows) {return}
    $path=Split-Path $PSScriptRoot -Parent
    if ($SshOnly) {$path=Join-Path $path SSH}
    if (!(Test-Path -LiteralPath (Join-Path $path $(if ($SshOnly) {'keys.json'} else {'Profile.ps1'})))) {throw 'Profile not found.'}
    if ((Get-Item -LiteralPath $path -Force).Attributes -band [IO.FileAttributes]::ReparsePoint) {throw 'Declining to change a link.'}
    $acl=Get-Acl -LiteralPath $path -ErrorAction Stop
    $allowed=@([Security.Principal.WindowsIdentity]::GetCurrent().User.Value,'S-1-5-18','S-1-5-32-544')
    if ($acl.GetOwner([Security.Principal.SecurityIdentifier]).Value -notin $allowed) {throw 'Review the profile directory owner first.'}
    $rules=@($acl.GetAccessRules($true,$false,[Security.Principal.SecurityIdentifier]))
    if (@($rules | Where-Object {$_.AccessControlType -eq 'Deny' -or $_.IdentityReference.Value -notin $allowed}).Count) {
        throw "Review custom ACL entries in $path first."
    }
    if ($PSCmdlet.ShouldProcess($path,'Restrict inherited access to current user, Administrators and SYSTEM')) {
        $acl.SetAccessRuleProtection($true,$false)
        foreach ($sid in $allowed) {
            $acl.SetAccessRule([Security.AccessControl.FileSystemAccessRule]::new(
                [Security.Principal.SecurityIdentifier]$sid,'FullControl','ContainerInherit,ObjectInherit','None','Allow'))
        }
        Set-Acl -LiteralPath $path -AclObject $acl -ErrorAction Stop
    }
}
