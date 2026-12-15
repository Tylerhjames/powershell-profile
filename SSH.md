# Roaming SSH configuration

See [quick start](SSH-QUICKSTART.md) and [connection manager](SSH-WIZARD.md).

## Data and generated configuration

| Location | Purpose |
| --- | --- |
| `SSH/roaming.conf` | Shared hardware destinations, one host block per endpoint |
| `SSH/destinations.conf` | Shared password, ordinary key and OpenSSH-default shortcuts |
| `SSH/keys.json` and `SSH/PublicKeys/*.pub` | Physical key names, roles, lifecycle status, filenames, fingerprints and public material |
| `SSH/authorizations.json` | Recorded access by endpoint, account and fingerprint |
| `~/.ssh/workstation.json` | Local preferred role |
| `~/.ssh/local.conf` | Computer-only standard destinations |
| `~/.ssh/identities.conf` | Generated snapshot for the installed OpenSSH clients |
| `~/.ssh/config` | Local entry point with a single managed Include |
| `~/.ssh/roaming-wizard/` | Local change journal and backup folders |

Keep private handles, recovery directories, PINs, passwords and known_hosts outside Git. The repository contains internal host data and public keys. Limit write access and review changes to both fingerprints and public files. A fingerprint check detects mismatches but does not establish trust if both files change.

The editor accepts simple explicit blocks and a limited set of directives. Use the manager to edit them. Keep unrelated advanced settings in the local entry point. Matching IdentityFile directives can accumulate. Check for overlapping host patterns before enabling a new destination.

## How role selection works

Each explicit hardware alias has matching endpoint and identity rules. OpenSSH evaluates `Match originalhost` and `tagged`. An untagged connection uses the preferred workstation role. A tagged connection selects one active role. An unknown tag or unavailable default disables public-key login for that selection. This does not change ordinary destinations. Never use `-i` as a substitute for switching roles. It can add a second identity.

The profile's `ssh` function prefers Git for Windows for hardware support. The function restores PATH and propagates the exit code. SCP and SFTP use the installed native programs. Configuration resolution alone cannot prove native signing support or the server's file-transfer capabilities.

## Repair and recovery

- Run **D** for local diagnostics. `Initialize-RoamingSsh` rebuilds and checks the generated snapshot. Refresh also runs after manager edits and when newer inputs are detected on startup or after background sync. Use a fresh PowerShell tab after script upgrades.
- The active snapshot stays under the Windows user's SSH directory. A candidate is checked before activation. The editor uses file replacements and backups and reverses a failed batch. If a refresh fails, check the previous snapshot for stale or retired keys before using it.
- `Protect-RoamingProfile -WhatIf` previews checkout ACL repair. Run `Protect-RoamingProfile` from elevated PowerShell under the same Windows user for an administrator-owned checkout. Review unusual ACLs first. This targets the profile checkout only. `-SshOnly` scopes repair to its SSH subfolder.
- To undo an installation manually, restore the previous local config and matching repository revision together. Keep a working session open until backup access is verified. Never restore a lost authorization just to recover a configuration.
- For a physical device import, use PowerShell 7 as administrator under the normal account. Keep only the selected YubiKey connected. The importer refuses to overwrite existing files, validates the recovered public fingerprint and leaves recovery files in the user's SSH directory.

## Verification

Run the scripts under `Tests` with `pwsh -NoProfile -File`. The SSH suites use isolated temporary repositories and simulated hardware. The walkthrough test runs the Linux authorization body in a disposable Git Bash home. Tests do not connect to managed servers. Live hardware signing, host trust and transfers require separate verification.
