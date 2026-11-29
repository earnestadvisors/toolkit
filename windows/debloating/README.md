# Windows Debloating Toolkit

Version 0.3.1. Independent, self-contained scripts for removing unwanted OEM
software. Only the selected `.ps1` is needed on a target device.

In the public repository, scripts and their documentation are under
`windows/debloating/`. Starting with v0.3.1, the redundant `toolkits/` prefix is
removed; earlier release tags retain their original paths. Update saved download
URLs or checkout paths when moving from an earlier release.

## Available scripts

- [02-Remove-DellSoftware.ps1](02-Remove-DellSoftware.ps1): broad Dell application cleanup, preserving Dell
  Command Update **5.5 and newer**, unknown DCU versions, **Core Services and
  Optimizer at every version**, and audio/firmware exclusions. Older DCU
  installations are eligible for removal independently.
- [03-Remove-OemMicrosoft365.ps1](03-Remove-OemMicrosoft365.ps1): OEM Microsoft 365 cleanup using the narrow
  `*Microsoft 365 - *` filter; excludes Apps for Enterprise and Apps for Business.
- [04-Remove-OemOneNote.ps1](04-Remove-OemOneNote.ps1): separate OneNote cleanup using the exact
  `*Microsoft OneNote - *` filter, with the same single-match correction.

## Dell usage

Use elevated **64-bit Windows PowerShell 5.1** on a Dell Windows computer. The
script uses built-in Appx/DISM modules and registry APIs; no downloads or setup
script are required. PowerShell 7 is not a supported deployment host.

```powershell
# Inventory and removal plan; no uninstall operations.
.\02-Remove-DellSoftware.ps1

# Preview the execution path.
.\02-Remove-DellSoftware.ps1 -Mode Remove -WhatIf

# Execute with per-item confirmation.
.\02-Remove-DellSoftware.ps1 -Mode Remove

# Unattended execution with failure signaling and a new JSON evidence file.
.\02-Remove-DellSoftware.ps1 -Mode Remove -Confirm:$false -FailOnError `
    -ReportPath 'C:\ProgramData\DellCleanup-results.json'

# Optional additional exclusions and an alternate DCU threshold.
.\02-Remove-DellSoftware.ps1 -ExcludeName 'Dell Display Manager*' `
    -MinimumDcuVersionToKeep '5.5'
```

`Mode` is Audit by default. `MinimumDcuVersionToKeep` is a numeric version,
defaulting to 5.5 (equivalent to 5.5.0.0). `ExcludeName` adds wildcard exclusions;
it cannot override the built-in preservation rules. `ReportPath` is optional,
must name a new file in an existing directory, and writes JSON even in preview.
`FailOnError` throws after reporting failed, unsupported or busy removals. Fatal
prerequisite/inventory failures always throw. The script does not call `exit`.

## Dell results and operational limits

Output objects distinguish Planned, Preserved, Skipped, AlreadyAbsent, Removed,
PendingReboot, Unsupported, Busy and Failed. Removed means the specific source
identity is absent after execution. RebootRequired is separate from Status.
Reboot manually when required and rerun Audit after restarting.

The broad policy includes Dell power/display/peripheral and recovery utilities.
It does not remove drivers from the driver store or delete recovery partitions.
MSI product codes come from inventory. EXEs require a registered, unambiguous
quiet uninstall command, with one explicit MyDell 3.x exception below;
unsupported EXEs remain and are reported. Vendor quiet
commands can have their own restart behavior. Per-user desktop installs are not
inventoried; Appx removals cover existing users and provisioned future-user apps.

DCU is not upgraded or installed. Missing/unparseable DCU versions are preserved.
Core Services, its named TechHub/Client Device Manager infrastructure, and
Optimizer (including Core, Service, Precision and Appx variants) are preserved
without version checks, even when no DCU installation is present.
Known Dell Client Management Service entries are retained alongside preserved
DCU. Pilot validation must still verify DCU functionality and vendor dependencies.
Reinstall vendor packages if rollback is needed; there is no automatic rollback.

**Recovery policy remains under review:** the current broad selector still targets
SupportAssist OS Recovery, Remediation and recovery plugins. Removing just the
Windows SupportAssist app is different from removing that entire set. F12
recovery/BIOSConnect is a separate layer, but this script has not been validated
to preserve every recovery function. See the specification's recovery discussion.

Reports can contain machine-specific installed-software evidence. Store privately,
outside source control. With `powershell.exe -File`, a terminating error normally
produces a nonzero process exit; callers invoking the script in-session should
catch errors and inspect the result objects and reboot flags.

## OEM Microsoft 365 usage

Use elevated **64-bit Windows PowerShell 5.1**. Copy just the script to the target
device; it has no external dependencies and is not restricted to Dell devices.

```powershell
# Audit matching entries (default).
.\03-Remove-OemMicrosoft365.ps1

# Preview, then execute with per-item confirmation.
.\03-Remove-OemMicrosoft365.ps1 -Mode Remove -WhatIf
.\03-Remove-OemMicrosoft365.ps1 -Mode Remove

# Unattended execution.
.\03-Remove-OemMicrosoft365.ps1 -Mode Remove -Confirm:$false
```

This preserves the owner's original name filter and native HKLM uninstall scope.
The corrected array/count logic handles a single match as well as multiple
matches. Apps for Enterprise/Business are never selected, regardless of locale.
It does not scan the 32-bit registry view, per-user installations or Appx packages.

Removal requires a quoted absolute EXE path in `UninstallString`, preserves its
arguments and appends the supplied `DisplayLevel=False` switch. Malformed/missing
commands, missing executables, inventory errors and process failures terminate
the run. Nonzero process exits emit a Failed record and then throw.

Results contain Name, Status and ExitCode. Audit returns Planned; WhatIf or a
declined confirmation returns Skipped. UninstallCompleted means the process
returned zero; it does not verify package absence or shared Office components.
Validate those on a pilot device. The name filter controls selected entries,
not the internal behavior of the registered vendor uninstaller. No automatic
rollback or reboot is implemented; reinstall the software if restoration is needed.
The owner reported testing the Office script on 2026-11-29 and authorized
publication. Device details and Intune execution evidence were not supplied;
silent SYSTEM deployment and shared-component behavior still need validation.

## OEM OneNote usage

The separate OneNote script has the same prerequisites, modes, output and error
handling as the Microsoft 365 script:

```powershell
.\04-Remove-OemOneNote.ps1
.\04-Remove-OemOneNote.ps1 -Mode Remove -WhatIf
.\04-Remove-OemOneNote.ps1 -Mode Remove -Confirm:$false
```

It selects only names matching `*Microsoft OneNote - *`. It does not select
Microsoft 365 Apps for Enterprise/Business, Microsoft 365 suite entries,
Microsoft OneNote 2016 or OneNote Appx packages. Matching the name does not prove
OEM origin or that OneNote is unused; a separately installed OneNote with the
same display-name shape is also eligible. Live OneNote uninstall testing is pending.

## Silent deployment through Intune (Microsoft 365 and OneNote)

Both scripts support unattended invocation from PowerShell with
`-Mode Remove -Confirm:$false`; `DisplayLevel=False` is passed to the registered
uninstaller. The canonical files default to Audit, so uploading them unchanged
as Platform scripts will report candidates without uninstalling anything.

### Platform scripts

The Platform script upload workflow has no script-argument field. In a deployment
copy of **each** script, make these two explicit configuration changes:

1. In `param(...)`, change `[string]$Mode = 'Audit'` to `[string]$Mode = 'Remove'`.
2. Immediately after `$ErrorActionPreference = 'Stop'`, add:

   ```powershell
   $ConfirmPreference = 'None'
   ```

That copy removes matching entries when run without arguments. WhatIf remains
effective. Do not change the package-name filters. These edits are tested
synthetically; deployment copies are not separate maintained repository scripts.

Upload each configured copy under **Devices > Scripts and remediations >
Platform scripts > Add > Windows 10 and later**, using:

| Setting | Value |
| --- | --- |
| Run this script using the logged on credentials | **No** (SYSTEM) |
| Run script in 64-bit PowerShell host | **Yes** |
| Enforce script signature check | **No** for these unsigned files; **Yes** after signing with a trusted publisher |

Platform scripts time out after 30 minutes. See
[Microsoft's Platform scripts documentation](https://learn.microsoft.com/en-us/intune/device-management/tools/run-powershell-scripts-windows).

### Win32 app packaging

The canonical files need no edits when packaged with a small PowerShell launcher
that passes the required arguments. For Microsoft 365, the launcher contains:

```powershell
$ErrorActionPreference = 'Stop'
try {
    & "$PSScriptRoot\03-Remove-OemMicrosoft365.ps1" -Mode Remove -Confirm:$false
    exit 0
}
catch {
    Write-Output $_.Exception.Message
    exit 1
}
```

For a separate OneNote package, substitute `04-Remove-OemOneNote.ps1`.
Package the launcher alongside its cleanup script, use **System** install
behavior, and use this install command (with the launcher named `Install.ps1`):

```text
%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File Install.ps1
```

This explicitly selects the 64-bit host from Intune's 32-bit command context.
Define detection based on absence of the matching registry entries, not just a
successful process exit. These scripts map nonzero uninstaller results to failure;
they do not forward vendor reboot codes. See
[Microsoft's Win32 deployment documentation](https://learn.microsoft.com/en-us/intune/app-management/deployment/add-win32).

Run Office and OneNote cleanup sequentially; independently assigned Platform
scripts do not establish an ordering dependency. For a combined deployment,
one launcher can invoke both scripts in sequence, or Win32 dependencies can
control ordering. Pilot under SYSTEM: the supplied `DisplayLevel=False` argument
requests silent operation, but actual uninstaller behavior, open-app handling
and shared Office components have not been validated under Intune. No forced app
closure is added. Console output is diagnostic logging, not a user prompt.

## Specification, provenance and validation

See [the canonical specification](docs/00-Toolkit-Specification.md) for policy,
sources, safety boundaries, source provenance and acceptance criteria. The
single-file design is an owner-requested adaptation of repository scaffolding.

Run synthetic regressions from the repository root:

```powershell
powershell.exe -NoProfile -File .\tests\Test-DellSoftwareCleanup.ps1
powershell.exe -NoProfile -File .\tests\Test-OemMicrosoft365Cleanup.ps1
powershell.exe -NoProfile -File .\tests\Test-OemOneNoteCleanup.ps1
```

Tests use synthetic inventory and mocked mutation boundaries. They do not prove
vendor uninstall behavior. The owner reported successful MyDell removal on a
test machine on 2026-11-29. Broader Dell uninstall, recovery, and post-reboot
validation remain necessary before production rollout.

Microsoft 365 and OneNote validation on 2026-11-28: 58 assertions per script
passed in noninteractive Windows PowerShell 5.1, including the documented
Platform upload configuration. No real registry inventory or uninstallers ran.

Validation on 2026-11-28: script parsing and 246 synthetic assertions passed under
Windows PowerShell 5.1, including complete-script Audit/WhatIf, side-by-side DCU,
package identity handling, native exit codes, failure signaling and JSON evidence.
The tests also cover the MyDell 3.0.412.2 suite fallback in noninteractive mode.
The vendor uninstaller can remove its bundled components; name exclusions only
prevent this script from directly selecting an excluded application. Pilot MyDell
removal with the desired audio/network features and retained Dell apps in mind.

## Changes

- 0.3.1: flatten the public layout to `windows/debloating/`; order usage sections
  as Dell, Office, then OneNote; update links, publication mappings and test paths.
  Cleanup script behavior is unchanged.
- 0.3.0: add separate OEM OneNote cleanup with the single-match fix; document
  silent Intune Platform/Win32 deployment and test both scripts' Platform
  configuration with no parameters and with WhatIf.
- 0.2.0: add standalone OEM Microsoft 365 cleanup from the owner-supplied snippet;
  fix single-match handling, retain Enterprise/Business exclusions, and add Audit,
  WhatIf, command validation, exit-code handling and synthetic regressions.
- 0.1.2: handle MyDell 3.x InstallShield suite uninstallers without registered
  quiet commands. For the observed `MyDell.exe -remove -runfromtemp` shape,
  append `/silent /clone_wait`; validate name, publisher, version, cache path
  and matching registry GUID. Keep EXE exit-code and absence checks. Regression
  fixture: MyDell 3.0.412.2; owner reported successful removal in device testing.
- 0.1.1: preserve Core Services infrastructure and Optimizer at all versions;
  add preservation regressions and clarify the outstanding recovery policy.
- 0.1.0: initial standalone Dell cleanup with DCU 5.5 retention.
