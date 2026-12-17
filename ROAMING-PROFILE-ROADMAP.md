# CBIT roaming PowerShell profile · Review and roadmap

**17 December 2026 · Baseline 6076cd3 on main · 0 of 30 tasks verified**

The goal is a consistent technician environment on every workstation. Keep the fast shell, direct commands, keyboard navigation, matte palette and workstation-specific SSH preferences. Make changes in small steps so a new menu, report or module can ship without disrupting established workflows.

**Start here** — Pick **01a** for the first implementation session. Review the checkout permissions and expected owners before proposing changes. For a development-only starting point, **02a** is an independent loader regression with a reproducible input. No implementation has been approved by this review.

The live record is `ROAMING-PROFILE-ROADMAP.md` in `C:\Git\powershell-profile`. A dated download is a snapshot. Compare its baseline with the current checkout before relying on it. Major sections are the review, work map, regression checks and change log.

## 1. Review snapshot

### Evidence and boundaries

The review inspected the current workstation, loader, repository, configuration and source code. All 48 PowerShell scripts and modules parsed without syntax errors. No profile, utilities, test suites or benchmarks were executed. Remote Git state and other workstations were not verified. Recheck machine-specific findings before acting.

The checkout already contained edits to `Functions/Test-WebsiteCertificate.ps1`, `Tests/Test-WebsiteCertificate.Tests.ps1` and `Tests/WebsiteFixture.cs`. The working tree includes website reporting changes beyond the baseline commit. Preserve that work separately and distinguish it from any new changes. The current sync helper stages the entire tree.

### What loads

Windows Terminal → PowerShell 7 → OneDrive Documents PowerShell current-host loader → `C:\Git\powershell-profile\Profile.ps1` → helpers, lazy tools and background tasks. Development copies under Documents\Git are separate. The loader uses a fixed location while the main profile discovers its own directory.

| Layer | Observed baseline | Preserve or revisit |
|---|---|---|
| Shell | Emacs editing, no bell, history search on arrows, menu completion on Tab, reverse search on Ctrl+R, inline history and plugin suggestions | Preserve bindings and graceful behavior in hosts without virtual terminal support |
| Terminal | One Half Dark, size 10, semi-light, cell height 1.2, opacity 92%, inherited font family | Local preferences. Offer an optional configuration later, preserving personal overrides |
| Profile | 30 files in Functions comprising 29 PowerShell scripts and one module, 14 lazy registrations, 13 TECH entries | Keep direct commands and fast startup. Verify repeat invocation and reload |
| Modules seen | PSReadLine 2.4.5, Terminal-Icons 0.11.0, WinGet.Client 1.29.380, WinGet.CommandNotFound 1.0.6.0, SecretManagement 1.1.2, SecretStore 1.0.6, Pester 3.4.0 | Inventory only. Document supported versions and test requirements |
| Local settings | User config specifies Unrestricted, empty all-hosts file, older loader/config copies, garbled loader decoration | Check effective policy and compare copies before considering cleanup |
| Performance | April 10 benchmark averaged 322.7 ms across three runs, range 82–796 ms. Target under 300 ms to interactive prompt | Historical only. Establish fresh timings before drawing conclusions |

### Current tools and compatibility baseline

| Key | TECH entry | Command | Keep or improve |
|---|---|---|---|
| A | Network Test | `Test-Network` | Distinguish LAN/WAN testing from internet throughput |
| B | Renew Network | `FlushMe` | Preserve remote-session warning even if helper is missing |
| C | Email Auth Check | `Test-EmailAuthentication` | Consistent SPF, DKIM and DMARC summary |
| D | Network Scanner | `Scan-Network` | Preserve vendor lookup and result export behavior |
| E | Speed Test | `Invoke-InternetSpeedTest` | Document binary location, download and license behavior |
| F | System Info | `Get-SystemDetails` | Add structured output without losing console readability |
| G | BitLocker Manager | `Get-BitLockerInformation` | Separate status, sensitive recovery material and state changes |
| H | Pulse Monitor | `Start-Pulse` | Preserve cancellation and summary |
| I | Server Inventory | `Invoke-ServerInventory` | Preserve TXT and HTML, document configurable output path |
| J | SSH Connection Manager | `Manage-RoamingSsh` | Preserve shared destinations, local roles and completion |
| K | Connection Doctor | `Test-ConnectionDoctor` | Reference for noninteractive diagnostics |
| L | Website & Certificate Check | `Test-WebsiteCertificate` | Reference for ticket text and formatted clipboard output |
| M | QR Code Utility | `Start-CBITQRCodeUtility` | Keep standalone offline Windows PowerShell 5.1 STA entry |

Preserve `tech`, `techmenu`, `rpl`, `pstat`, `sync`, `save`, `ep`, `sys`, `sysinfo`, `speedtest`, `inventory`, `serverinv`, `pulse`, `net-test`, `Invoke-NetTest`, `Test-EmailDNS`, `Check-EmailDNS`, `Test-DMARC`, `Renew-Safe`, `npp` and `np`. Keep the built-in `ps` alias available.

Direct helpers include `Test-Site`, `Test-Internet`, `Get-ClipLength`, `Repair-Winget`, `Protect-RoamingProfile`, `ssh`, `sshmenu`, `Add-SshDestination` and `Set-SshWorkstationKey`. Retain quick checks alongside deeper diagnostics. Shared implementation can reduce duplication without removing commands.

### Findings that drive the work

| Area | Evidence at review | Consequence |
|---|---|---|
| 01 | Authenticated Users inherited Modify on the checkout, Profile.ps1 and Functions/ssh.ps1. The SSH data directory had narrower permissions | Other authenticated users may be able to modify automatically loaded code. Review the whole executable tree |
| 01 | BitLocker uses a missing USERPROFILE Desktop path on this redirected workstation, reports success without independent verification, converts passwords to plaintext and displays recovery passwords | A save message can be misleading. Do not assume a synced Desktop is suitable recovery storage |
| 01 | Show-TechMenu falls back to direct release/renew if FlushMe is unavailable | A missing helper bypasses the remote-session safeguard |
| 02 | The PowerToys migration expression missed the current CRLF loader and matched its LF equivalent in memory. The fixture covers LF | The unconditional import can survive migration |
| 02 | Background Git checks tracked changes while manual commands use porcelain status. Shared temporary flags and one idle callback can miss late completions. Version checking marks the day before success | Different sessions may disagree about status or miss a notice |
| 02 | Startup suppresses errors broadly and resets preferences to Continue. Reload dot-sources inside a function with mixed scopes | Verify that reloading actually replaces definitions and preserves caller preferences |
| 03–05 | Shared Write-Color coexists with direct host output, copied palettes and standalone QR rendering. Headers, return prompts and copy formats vary | Share presentation rules while preserving standalone fallbacks |
| 04 | The column algorithm starts at one column with zero unused cells. No later candidate can improve it. Q collides with a future seventeenth entry | Wide terminals still get a single column. Reserve navigation keys |
| 06–09 | Tools, aliases, menu metadata and docs are maintained separately. Historical notes mention A–K and a separate version script | Add consistency checks before moving files or centralizing registration |

## 2. Work map

Use stable IDs in reviews, tests and change records. Only tick a task after recording evidence in section 4. For partial work keep the box open and note the remaining check. Update the count at the top when a box changes. Dependencies below describe integration order. Independent investigation and fixture design can begin earlier.

### 01 · Protect workstation and repository

- [ ] **01a** Compare owner, inherited and explicit access on the checkout, executable children and SSH data. Review Protect-RoamingProfile. Verify intended access and a recovery plan before any approved permission change.
- [ ] **01b** Verify BitLocker recovery destination and protector creation before success. Cover cancellation, missing paths and errors with synthetic data. Keep secrets out of routine output and logs.
- [ ] **01c** Remove the unguarded renewal fallback and check native exit results. Verify missing helper, remote refusal and failed renewal with mocks.

### 02 · Make startup, sync and reload reliable

- [ ] **02a** Cover CRLF and LF loaders, preserve custom lines, verify exactly one migration backup and no second edit. Compare legacy copies separately.
- [ ] **02b** Align tracked and untracked change handling, staging preview, ignore rules and pending SSH batches. Test failed fetch, failed push, offline mode and concurrent shells without a live remote.
- [ ] **02c** Preserve error preferences, refresh definitions on reload, avoid duplicate subscriptions, handle delayed completion and dispose runspaces. Retry failed version checks predictably.

### 03 · Define the console style

- [ ] **03a** Document semantic colors, glyphs, spacing, prompts and headers. Check dark red and gray readability on One Half Dark at the current size and opacity.
- [ ] **03b** Prototype shared rendering with plain-text and legacy-console fallbacks. Verify no escape codes or extra objects in captured output. Preserve the standalone QR process.
- [ ] **03c** Document optional Windows Terminal settings and per-machine overrides. Verify a workstation without the preset remains usable.

### 04 · Make TECH navigation predictable

- [ ] **04a** Test automatic and forced layouts at 60, 80, 120 and 160 columns, including long labels and emoji. Verify selection survives redraw and resize.
- [ ] **04b** Preserve A–M and arrow/Enter navigation. Reserve Q and Escape, validate uniqueness and test a synthetic seventeenth entry.
- [ ] **04c** Define one return path per tool. Verify no double prompt after exit, cancellation or errors. Preserve standalone QR 0 and Pulse interruption behavior.

### 05 · Standardize reports

- [ ] **05a** Capture representative Connection Doctor and Website Checker fixtures before changing rendering. Check interactive output, -NoPrompt and -PassThru independently.
- [ ] **05b** Define ticket text, optional HTML and structured fields using 03b. Compare results for success, partial failure and timeout. Verify Unicode and plain-text copy.
- [ ] **05c** Keep clipboard and export opt-in. Test redaction and exclude OTP, recovery material and sensitive SSH data from generic reports. Recheck 01b and 04c.

### 06 · Build Profile Doctor

- [ ] **06a** Define read-only checks for loader, paths, dependencies, permissions, local Git status, menu targets and workstation configuration using 01 and 02 findings.
- [ ] **06b** Prove diagnostics work with no startup profile, offline and with missing dependencies. No installs, fetches, generated files or automatic repairs.
- [ ] **06c** Add direct command, optional menu entry and sanitized report using 04b and 05. Verify the tool still works when normal initialization fails.

### 07 · Modernize older tools incrementally

- [ ] **07a** Pilot one diagnostic tool against 03–05. Record before/after command, parameters, aliases, output and return behavior.
- [ ] **07b** Migrate remaining network and email tools one at a time. Keep quick checks, performance tests and sustained monitoring distinct. Record separate evidence for each.
- [ ] **07c** Review system, inventory and management tools. Preserve inventory formats, explicit paths and confirmation behavior. Recheck 01 before accepting management changes.

### 08 · Organize registration and documentation

- [ ] **08a** Inventory commands, aliases, keys, module paths, bundled dependencies and help. Add a consistency test against the current menu before moving files.
- [ ] **08b** Introduce a shared registry incrementally. Check lazy and repeat calls, 02c reload, 04 shortcuts, 06 diagnostics and standalone launches after each move.
- [ ] **08c** Document installation, overrides, recovery, test prerequisites and releases. Keep historical notes dated. Verify paths in a disposable checkout with spaces.

### 09 · Establish performance and regression evidence

- [ ] **09a** Before runtime refactoring, capture an isolated baseline for cold/warm startup, offline mode, concurrent shells and first/repeat calls. Record host, versions, sample count, median and range.
- [ ] **09b** Document supported PowerShell and test runner versions. Build a repeatable isolated test entry point with mocks and fixtures. Include the 5.1 QR path.
- [ ] **09c** Compare post-change results to 09a, investigate regressions and evaluate the under-300-ms target. Record untested hosts, exceptions and remaining risks.

### 10 · Expand selectively

- [ ] **10a** Rank candidates by technician value, overlap, dependencies and maintenance cost. Select one with a defined user workflow.
- [ ] **10b** Add one pilot using the registry, navigation, help, reporting and test conventions. Preserve prior shortcut assignments.
- [ ] **10c** Re-run applicable checks from 01–09, document rollback and collect feedback before adding more tools.

Candidate backlog — DNS Doctor, Microsoft 365 domain checks, Windows health, event summaries, IP/interface information, RDP destinations without stored passwords, certificate inventory, file hashes, subnet calculations, time conversion and text utilities.

## 3. Regression checks in both directions

**Start 09a and 08a early.** Capture the current behavior before changing it. For each edit find its row below and every other row that names its area. Test the affected behavior in both directions. A report change must preserve menu return and secret handling. A menu change must preserve report content and noninteractive calls.

| Change area | Recheck across areas | Observable acceptance check |
|---|---|---|
| 01 Safeguards | 02, 04, 05, 06, 07, 08 | No sensitive data in Git, reports or logs. Missing helpers and declined actions do nothing. Intended user can still load tools |
| 02 Startup and sync | 01, 04, 06, 08, 09 | Load twice, resolve every alias, call a lazy tool twice, preserve local changes and show each delayed notice once |
| 03 Presentation | 04, 05, 06, 07, 09 | No clipping, unrequested color escapes, changed result fields or extra pipeline objects |
| 04 Navigation | 01, 02, 03, 05, 06, 07, 08 | Each key opens the intended tool. Return happens once. Direct calls never require TECH |
| 05 Reports | 01, 03, 04, 06, 07, 09 | Console, copied text and structured results agree. No implicit copy or export. Cancellation stays safe |
| 06 Profile Doctor | 01, 02, 04, 05, 08, 09 | A broken loader or missing module yields an actionable finding without changing the machine |
| 07 Legacy tools | 01–05, 08, 09 | Compare old and new invocations, parameters, aliases, file formats and menu exits for each tool |
| 08 Registry and paths | 01–07, 09 | Every registered target resolves in a clean checkout. Standalone QR, SSH completion and local overrides survive |
| 09 Harness and timing | 01–08 | Test fixtures do not touch real credentials, Git remotes or system state. Compare equivalent startup conditions |
| 10 New tools | 01–09 | Re-run baseline shortcuts and direct commands. Verify new dependencies stay optional until needed |

### Existing checks to start from

Paths below are relative to the repository. These are starting points, not claims of full coverage or passing results. Inspect side effects before execution. Use disposable directories, mock services and synthetic inputs. A normal profile launch can pull changes, install dependencies or regenerate SSH configuration.

| Scope | Existing files |
|---|---|
| Startup and sync | `Tests/Test-ProfileSyncNotice.ps1`, `Tests/Test-RoamingCommandNotFound.ps1` |
| Navigation | `Tests/Test-TechMenuReturn.Tests.ps1`, `Tools/QRCode/tests/Test-QRCodeMenu.ps1` |
| Diagnostics | `Tests/Test-ConnectionDoctor.Tests.ps1`, `Tests/Test-WebsiteCertificate.Tests.ps1`, `Tests/WebsiteFixture.cs` |
| SSH | `Tests/SshFixture.ps1`, `Tests/Test-RoamingSshKeys.ps1`, `Tests/Test-RoamingSshMenu.ps1`, `Tests/Test-RoamingSshWizard.ps1`, `Tests/Test-SshAliasBrowser.ps1`, `Tests/Test-SshWalkthrough.ps1` |
| QR decoding | `Tools/QRCode/tests/Test-QRCodeUtility.ps1` |
| Timing | `Profile-Benchmark.ps1` and historical `Profile-Benchmark-Results.txt`. Review before running because full loading can have side effects |

### Example change walkthrough

For **04a**, first record A–M, expected layout and return behavior. Use sample widths and simulated keys. Recheck **03** alignment, **05** unchanged ticket text, **07** cancellation, **08** key mapping and **09** redraw behavior. If the Website Checker returns twice, leave 04a open, record the failure and narrow the change. If a later report edit causes the same issue, reopen the affected item and reference the failing fixture.

## 4. Change log and handoff

Keep a record for every implementation attempt, including partial work. A checkbox means the acceptance check passed with evidence. Mark skipped checks explicitly. Reopen affected items if later changes break them. Preserve prior entries for history.

| Date | IDs and status | Change and evidence | Remaining work |
|---|---|---|---|
| 2026-12-17 | Baseline recorded | Static review at 6076cd3 plus three existing website edits. 48 PowerShell files parsed. Loader match compared in memory. No runtime tests | Start 01a or 02a. Capture 09a before runtime refactoring |

### Copy for the next session

```markdown
#### YYYY-MM-DD · ID · Open / In progress / Blocked / Verified / Reopened
- Starting revision and unrelated working-tree changes —
- Intended behavior and affected IDs in both directions —
- Files changed and reason —
- Before and after evidence, including host and versions —
- Checks run and results, including failures or skipped checks —
- Rollback for this change only —
- Commit or review reference if available —
- Next task and outstanding decision —
```

When a change is ready, review the exact diff and keep unrelated edits out of the proposed commit. Record how to reverse the specific change without overwriting someone else's work. Never paste real keys, tokens, OTP data or recovery passwords into this record.

## 5. Longer-term design

Keep four responsibilities distinct. The shell owns editing and completion. Profile management owns startup, updates and health. Shared presentation owns colors, navigation and report formatting. Independent tools own diagnostic and management behavior. A small registry can connect the four once the current interfaces have tests.

Suggested future layout — `Config/` for defaults, theme and registry, `Core/` for lifecycle and diagnostics, `UI/` for rendering, `Functions/` for shell helpers and `Tools/` for complete utilities. Keep shared SSH data separate from local preferences. Move one component at a time and retain compatibility until callers have migrated.

| Role | Current RGB hex | Intended use |
|---|---|---|
| Good | `#8FA880` | Verified success |
| Bad | `#963C3C` | Failure with a readable label |
| Detail | `#808078` | Secondary context |
| Warn | `#B08946` | Warning or selection |
| Header | `#B2B2AA` | Title and section heading |

Suggested diagnostic layout, using illustrative values only.

```text
CBIT  /  CONNECTION DOCTOR
DNS · Routing · Connectivity
────────────────────────────────────────────────────
Target    server.example.com        Port    443

✓  DNS resolution       Successful
✓  TCP connection       Successful
⚠  Response time        Elevated latency

Assessment
The destination is reachable. Response time is elevated.
────────────────────────────────────────────────────
[R] Run again      [C] Copy summary      [Q] Return
```

Use labels as well as color. Keep failure details readable, sensitive output deliberate and direct commands usable without an interactive menu.
