# Windows Debloating Toolkit specification

Status: initial implementation; MyDell removal confirmed by owner in device testing;
broader live uninstall and recovery validation pending.

## Scope and architecture

Provide independent, self-contained cleanup scripts for Windows OEM software.
The scripts handle Dell software, OEM Microsoft 365 and OEM Microsoft OneNote
as independent cleanup operations.

Per the owner's direction, each cleanup operation stays in one PowerShell file:
no shared module, external policy file, or environment initializer is required.
Built-in prerequisites are checked in the operational script. This intentionally
adapts the repository's full toolkit scaffolding to small standalone operations.
Documentation and repository regression tests are not deployment dependencies.

Public distribution v0.3.1 places these files under `windows/debloating/`, with
shared regressions in root `tests/`. The public README follows script order:
Dell (02), Office (03), OneNote (04), then shared deployment and validation.
Earlier tagged releases retain their original directory layout.

## OEM Microsoft 365 policy

`03-Remove-OemMicrosoft365.ps1` adapts Nathan Earnest's snippet supplied on
2026-11-28. Preserve its exact case-insensitive `*Microsoft 365 - *` display-name
filter and HKLM native uninstall-registry scope. This excludes Microsoft 365
Apps for Enterprise and Apps for Business, including their language variants.
Do not broaden the selector to `*Microsoft 365*`. This is a name-based selection
policy, not independent proof of OEM origin.

Materialize matches with `@(...)` and process any positive count, including one.
Use elevated 64-bit Windows PowerShell 5.1, Audit by default, and explicit
`-Mode Remove` with ShouldProcess for execution. Preserve the supplied quoted
executable/registered arguments plus `DisplayLevel=False`; reject malformed
commands instead of guessing. Run uninstallers serially and wait for completion.
Missing command metadata, process errors and nonzero exit codes fail the run.
Do not enumerate the 32-bit registry view, per-user installs, Appx or OneNote.

The Microsoft 365 script returns Name, Status and ExitCode objects. Planned and
Skipped identify Audit and declined/WhatIf execution; UninstallCompleted means
the registered process returned zero, not that package absence was verified.
No reports, automatic reboot, downloads or automatic rollback are implemented.
Restore software using its installer if needed. The registered uninstaller's
effects on shared Office components require live validation; the filter only
controls which entries are selected. The Dell-specific evidence, workflow and
exit-code contracts below apply to the Dell script.

Acceptance: synthetic whole-script tests cover zero/one/multiple matches,
Enterprise/Business exclusions, Audit, WhatIf, quoted arguments, malformed or
missing commands, inventory errors, launch failures and nonzero exit codes.
Tests must never launch real uninstallers. On 2026-11-29 the owner reported
testing the Office script and requested publication. Device details and Intune
execution evidence were not supplied; this does not establish Intune validation.

## OEM OneNote policy and Intune execution

`04-Remove-OemOneNote.ps1` adapts the owner's separate OneNote snippet supplied
on 2026-11-28. It uses the exact `*Microsoft OneNote - *` display-name filter,
with the same array/count fix, native HKLM scope, runtime, Audit/Remove interface,
ShouldProcess boundary, command parser and exit-code contract as script 03.
It does not select Microsoft 365 suites, Microsoft OneNote 2016, or OneNote Appx
packages. A matching OneNote name does not prove OEM origin or unused status.
Selection is independent of license or whether a user actively uses OneNote.

Keep both canonical scripts in Audit by default. Unattended callers explicitly
pass `-Mode Remove -Confirm:$false` from PowerShell. Intune Platform script
uploads need a deployment copy with Mode defaulting to Remove and local
ConfirmPreference set to None; the portal has no script-argument field. This
must be an explicit deployment configuration, never automatic SYSTEM detection.
Use SYSTEM and a 64-bit host. Preserve WhatIf in configured deployment copies.
Document platform timeout, vendor silent-switch limitations, failure signaling
and sequential Office/OneNote execution. No live Intune deployment is part of
repository validation.

OneNote regressions cover the same cases as Microsoft 365, including one match
and exclusion of both suite editions. Test the documented Platform script
configuration without parameters and with WhatIf in a noninteractive host.

## Approved Dell policy

- Run only on Dell computers, in elevated 64-bit Windows PowerShell 5.1.
- Audit by default; require `-Mode Remove` for removal, honor `-WhatIf`/`-Confirm`.
- Select Dell-named/published applications and known SupportAssist aliases.
- Preserve Dell Command Update (DCU) **5.5 or newer**; remove older versions.
  Compare normalized numeric versions, independently for each installation.
- Preserve DCU with missing/unparseable versions and report the uncertainty.
- Preserve Dell Core Services and Dell Optimizer (including Optimizer Core,
  Service, Precision and Appx variants) regardless of version or DCU presence.
- Preserve separately registered Dell TechHub/Tech Hub and Dell Client Device
  Manager components that provide Core Services infrastructure.
- Preserve known Dell Client Management Service entries when DCU is retained.
- Preserve original Waves audio, Dell extension and firmware exclusions; do not
  enumerate or remove driver-store packages, services, files or recovery partitions.
- Broader software removal includes power, display, peripheral and recovery apps.
- Use registered MSI product identities or registered EXE quiet commands. Skip
  unsupported uninstall commands rather than guessing silent switches.
- MyDell 3.x exception: when no quiet command is registered, accept the observed
  quoted `MyDell.exe -remove -runfromtemp` InstallShield suite command only for
  a Dell-published MyDell entry. Require the GUID directory to match that entry
  and the executable to be in a standard Program Files InstallShield cache.
  Append documented `/silent /clone_wait` switches. Do not treat the suite GUID
  as an MSI product code. Other unrecognized command shapes remain unsupported.

## Evidence sources and data model

Read `Win32_ComputerSystem` for manufacturer, both HKLM uninstall registry views
for machine-wide desktop applications, Appx Main/Bundle inventory for existing
users, and DISM provisioned Appx inventory for future users. Do not use
`Win32_Product`. Per-user desktop registry entries are outside initial scope.

Each inventory record has Kind, Identity, Name, Version, Publisher, registry
uninstall metadata and bundle flag where applicable. Each output record has
timestamp, toolkit version, identity/name/version, decision reason, status, native
exit code, reboot flag and error detail. Unknown collection failures stop the
workflow before the initial removal pass; they never count as an empty inventory.

## Workflow and outputs

Validate prerequisites; collect all sources; classify each candidate; preview or
remove serially; re-read the target source before execution and verify absence
afterwards. Provisioned packages precede installed bundles/main packages, then
desktop programs. Prefer bundles over their matching main-package records.
Evaluate current DCU policy again before removal. Never install or update DCU.

Return structured PowerShell objects. Optional `-ReportPath` writes JSON in a
finally block, including partial results after failure (also during preview).
The caller chooses a private output path; reports must not be committed.
No HTML report bundle is required for this small operational script.

MSI 0 means completed, 3010 means reboot required, 1641 means reboot initiated,
1605/1614 require absence verification, and 1618 means installer busy. EXE exit
codes are not assumed to follow MSI conventions: only 0 is accepted initially.
Record remaining applications as failures or pending reboot, never as removed.
Fatal workflow errors throw after evidence export; `-FailOnError` also throws
for failed, busy, unsupported or unverifiable removals. No explicit process exit
is used, so the script can be invoked from an existing PowerShell session.

## Safety boundaries and rollback

Every actual package/process mutation is protected by ShouldProcess. Audit and
WhatIf invoke no uninstall commands. There is no automatic reboot, dependency
installation, shell evaluation, registry cleanup, or hard-coded product GUID.
Registered quiet EXE commands are trusted local administrator-maintained metadata;
their vendor behavior, including reboot behavior, requires pilot validation.
Restoration requires reinstalling the vendor packages; automatic rollback is not
available. Preserving a DCU entry is not proof that every shared vendor dependency
remains functional; verify DCU after piloting the cleanup.

### SupportAssist recovery distinction

The Windows SupportAssist application, Windows recovery/remediation components,
and firmware-launched F12 SupportAssist OS Recovery/BIOSConnect are separate
layers. Removing the desktop application alone is not equivalent to removing
all recovery components. The current removal policy still selects OS Recovery,
Remediation and recovery update plugins; recovery-preserving policy is under
review. Do not describe the present cleanup as preserving all recovery features.
The script itself does not edit partitions or BIOS settings; vendor uninstallers
may change their installed components. Validate F12 recovery on the target model.

Dell documents [BIOSConnect downloading a recovery environment](https://www.dell.com/support/kbdoc/en-us/000177771/using-biosconnect-to-recover-supportassist-os-recovery-partition)
on supported systems when local recovery is unavailable. This requires supported
hardware, enabled BIOS options and a working network; it is not a universal
guarantee after removing recovery software.

## Acceptance criteria

Synthetic regression coverage must exercise 5.4/5.5/5.5.0/5.10/6.0/unknown DCU,
side-by-side installations, literal exclusions, command quoting, MSI product-code
handling, correct provisioned identity, process errors, absence verification,
installer-busy/reboot states, Audit, WhatIf and partial evidence after failure.
Core Services/Optimizer preservation must cover old, new, empty and malformed
versions across inventory kinds without requiring DCU to be installed.
MyDell regressions must cover the supplied 3.0.412.2 command, another suite GUID,
missing quiet metadata, quiet-command precedence, path/argument/version/publisher
rejection, preview, failure and post-removal verification. The owner reported
successful MyDell removal on a test machine on 2026-11-29; synthetic tests alone
establish command construction, not vendor behavior.
Parsing and synthetic tests must pass in Windows PowerShell 5.1. Pilot on a
disposable representative Dell device before a production rollout, including
DCU launch/update scan, existing/new-user Appx checks and repeat-run behavior.

## Source provenance

Derived from Nathan Earnest's [original Dell cleanup script](https://github.com/njearnest/baseline/blob/main/Dell%20-%20Remove%20Bloatware.ps1),
reviewed 2026-11-28. Original Git blob SHA: `468c74bfa310dd97ea17444971dbade2fb8a8f7c`.
The original remains unchanged. This is a deliberate behavioral revision: audit
default, DCU threshold, reliable exclusions, no CIM product fallback, and verified
execution replace the legacy script's unconditional removal behavior.

Implementation references: [Appx all-user/bundle removal](https://learn.microsoft.com/en-us/powershell/module/appx/remove-appxpackage),
[MSI return codes](https://learn.microsoft.com/en-us/windows/win32/msi/error-codes),
[MSI command syntax](https://learn.microsoft.com/en-us/windows-server/administration/windows-commands/msiexec).

Policy references: [Dell Core Services architecture](https://www.dell.com/support/kbdoc/en-us/000270242/dell-core-services),
[DCU shared-agent removal warning](https://www.dell.com/support/kbdoc/en-us/000177325/dell-command-update),
[Optimizer shared-component dependencies](https://www.dell.com/support/kbdoc/en-us/000216170/dell-optimizer-displays-the-message-dell-optimizer-is-not-running-at-this-time).

MyDell fallback evidence: owner-supplied MyDell 3.0.412.2 registry entry on
2026-11-28 (`-remove -runfromtemp`, no QuietUninstallString),
[InstallShield suite switches](https://docs.revenera.com/installshield31helplib/helplibrary/SteSetupexeParam.htm),
and [InstallShield clone-wait behavior](https://docs.revenera.com/installshield26helplib/helplibrary/IHelpSetup_EXECmdLine.htm).
