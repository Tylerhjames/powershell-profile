# SSH quick start

Open a new PowerShell 7 tab after updating the profile. Run `tech` and choose **SSH Connection Manager**, or use `Manage-RoamingSsh`.

| Command | Use |
| --- | --- |
| `sshmenu` or `sshmenu core` | Browse and connect, optionally with a filter |
| `Add-SshDestination` | Add a destination. Enter accepts a suggested value |
| `ssh core1` | Use this computer's preferred key |
| `ssh -P nfc core1` | Use the portable backup for this command |
| `ssh -P office core2` | Use the office key for this command |
| `ssh -P laptop core1` | Use the laptop key for this command |
| `scp -o Tag=nfc .\report.txt core1:/tmp/` | Copy with the backup key |
| `sftp -o Tag=nfc core1` | Start SFTP with the backup key |
| `Set-SshWorkstationKey office` | Change this computer's persistent preference |

Use **Tab** for aliases or the role after `ssh -P`. SCP and SFTP use `-P` for a port. Use `-o Tag=...` for their key selection. The legacy `core1-office` and `core2-office` shortcuts still select the office key. The browser shows one row per server.

## Set up a computer

1. Install the roaming profile and Git for Windows. Use the normal Windows account for this workstation.
2. If the identity pair already exists, run `Initialize-RoamingSsh -DefaultRole office` on the office computer, or choose `laptop` for the primary laptop. This replaces the previous direct Include while preserving unrelated local settings.
3. If the pair is missing, use an elevated PowerShell 7 under the same account with just the intended key connected. For example, run `Initialize-RoamingSsh -ImportKey NanoB -DefaultRole office`. Complete PIN and touch prompts directly in OpenSSH. Existing files are never overwritten.
4. To prepare the backup, connect only the NFC and run `Initialize-RoamingSsh -ImportKey NFC` once if missing. This leaves the default unchanged. Return to a normal PowerShell tab.
5. Check `ssh -G -P nfc core1 | Select-String '^(hostname|user|port|identityfile) '`. This checks routing without signing in. Verify each server fingerprint through a trusted channel before accepting a new host key.

A public key in the inventory does not grant access. Use **A** to authorize a key on an approved account and **5** to test it.

## Add a standard destination

```powershell
Add-SshDestination -Alias lab-switch -HostName 192.0.2.15 -User admin -Port 2222 -Group Lab
```

Choose password/interactive to skip key attempts. Choose a local OpenSSH key filename for a specific software key, or defaults to let OpenSSH choose. Pick **Roaming** for a shared shortcut or **Local** to keep it here. Review the entry and type `YES`. No passwords are saved.

For hardware setup, the field laptop, lost keys and review before publishing, see [the manager guide](SSH-WIZARD.md).
