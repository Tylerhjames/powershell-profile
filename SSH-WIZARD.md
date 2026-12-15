# SSH Connection Manager

Run `Manage-RoamingSsh` or open **tech → SSH Connection Manager**. See the [quick start](SSH-QUICKSTART.md) for commands and [configuration reference](SSH.md) for backups and troubleshooting.

| Option | Action |
| --- | --- |
| 1 / 2 | Add a destination or browse and connect |
| 3 / 4 | Edit or remove a block, including its alternate names |
| 5 | Check a TCP port or run an isolated hardware login test |
| K | Workstation preferences, import, registration, replacement and removal tracking |
| A / R | Prepare selected public keys or resume the pending login tests |
| I | Review PuTTY sessions individually |
| D | Check configuration and public fingerprints locally |
| P / U | Review and publish or undo the pending roaming batch |
| Q | Back without publishing |

## New YubiKey server

1. Keep a working administrative session open. Add the server with option 1, specify the target account and select YubiKey. Hardware destinations use the shared inventory.
2. Choose the roles allowed for this account. Enter selects all active keys. Verify the list before copying. Every public key is checked against its registered fingerprint. The other devices can stay at their workstations.
3. **S** copies one Linux command for the existing administrative session. Check the account and server before running it. This assumes a local account, sudo and the standard `~/.ssh/authorized_keys` location. **C** copies only the public lines for manual installation. The toolkit never executes the copied command remotely.
4. The command preserves existing entries. A blob found in a comment or a restricted entry is skipped. Review it before reporting success. **I** records your confirmation for all selected keys. Select a smaller group if only some were installed.
5. Verify the server host fingerprint independently and accept it in a normal connection. **T** tests one active key. The test requires a fresh connection, a pinned host key and the remote command `echo ROAMING_SSH_VERIFIED`. It uses the saved account and port without agent, password or multiplexed-session fallback.
6. Choose **P** to review. One successful login per changed hardware destination is required in this session. Standard hosts can be saved and published offline from their networks. Git publication still requires access to the remote. If you quit, use **5** to retest or **R** to resume the pending batch.

**K → B** shows the inventory. Unknown means there is no record for that account, endpoint and fingerprint. Requested means a key was selected for setup. Installed means operator-confirmed. Verified means a successful historical login. These records are not a live query of the server.

## Add the field laptop

Connect only the field Nano. From elevated PowerShell under the usual account, choose **K → 4**, use role `field` and a unique registered name such as `NanoC`. Choose enrollment only if a new resident SSH credential is needed. Choose recovery for an existing one. Enrollment asks whether signing should require a PIN and verifies recovery from the device. Neither action resets the key.

Use **A** for each approved server, select `field` and verify access with **5**. Set the field laptop's default with `Set-SshWorkstationKey field`. On any other workstation that needs that identity, use **K → 2** to import by registered name. The temporary override is `ssh -P field core1`.

## Replace, retire or report lost hardware

- **Planned replacement** — Register the replacement under an unused temporary role with a new name. Authorize and verify the replacement on the managed accounts before switching. **K → 5** moves the replacement to the old role and retires the old fingerprint. Check machines using the temporary role, then remove the old authorization on each account.
- **Lost or stolen** — Immediately use another trusted login to revoke the missing key wherever authorized. Choose **K → 6** to flag the key, remove it from generated mappings and stop including it in future bundles. Check untracked accounts and any centralized authorization sources too. A local status change, Git push or rollback cannot revoke access remotely. Use `ssh -P nfc core1` if that backup is authorized. Register a replacement under the vacant role after recovery.
- **Retirement** — Confirm another functioning login before using **K → 7**. **K → R** lists fingerprints to check and records removals you have confirmed on the server. No private identity is deleted. If a computer's default role is unavailable, select another valid role explicitly.

## Editing and publication

The editor preserves alternate names in the same block. Enter keeps an existing value and a dash clears optional text. Search uses literal text. PuTTY import skips collisions, flags advanced settings and PPK references and asks for confirmation on each entry. It leaves PuTTY untouched.

Start with a clean checkout. Review the exact diff, branch and destination before confirming **P**. The manager refuses outside edits, staged changes or a moved remote. If a push fails after commit, retry **P**. **U** restores just the uncommitted roaming batch. Local-only edits, device operations and server changes remain. Recheck lost-key flags and any server changes after rollback.
