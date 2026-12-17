function Start-CBITQRCodeUtility {
    <#
    .SYNOPSIS
        Opens the offline QR decoder's source and copy menus.
    .DESCRIPTION
        Select a clipboard image or browse for an image, then copy the Base32
        secret or the full otpauth URI. Both can be copied from the same scan.
        Runs in Windows PowerShell 5.1 STA in this console. Select 0 to return
        to the calling shell or technician menu.
    #>
    [CmdletBinding()]
    param()

    $entry = Join-Path (Split-Path -Parent $PSScriptRoot) 'Tools\QRCode\Decode-QRCode.ps1'
    $engine = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    if (-not [Environment]::Is64BitProcess -and $env:PROCESSOR_ARCHITEW6432) {
        $engine = Join-Path $env:SystemRoot 'Sysnative\WindowsPowerShell\v1.0\powershell.exe'
    }
    if (-not (Test-Path -LiteralPath $engine -PathType Leaf)) { throw 'Windows PowerShell 5.1 is unavailable.' }
    if (-not (Test-Path -LiteralPath $entry -PathType Leaf)) { throw 'The QR utility is missing from the profile checkout.' }

    $startInfo = [System.Diagnostics.ProcessStartInfo]::new()
    $startInfo.FileName = $engine
    $startInfo.Arguments = '-NoLogo -NoProfile -STA -File "{0}" -Menu' -f $entry
    $startInfo.UseShellExecute = $false
    # Let Windows PowerShell rebuild its module path without changing the caller's environment.
    $startInfo.EnvironmentVariables.Remove('PSModulePath')

    $child = [System.Diagnostics.Process]::Start($startInfo)
    try {
        $child.WaitForExit()
        if ($child.ExitCode -ne 0) { throw 'QR Code Utility exited with an error. Review the message above and try again.' }
    }
    finally {
        $child.Dispose()
    }

    if (Get-Command Complete-TechMenuReturn -ErrorAction SilentlyContinue) { Complete-TechMenuReturn }
}
