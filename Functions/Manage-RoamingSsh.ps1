function Manage-RoamingSsh {
    Import-ProfileSshManager
    Invoke-SshManager
    if (Get-Command Complete-TechMenuReturn -ErrorAction SilentlyContinue) {Complete-TechMenuReturn}
}
