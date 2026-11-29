# Windows Debloating Toolkit

Version 0.1.2. Independent, self-contained scripts for removing unwanted OEM
software. Only the selected `.ps1` is needed on a target device.

## Available scripts

- `02-Remove-DellSoftware.ps1`: broad Dell application cleanup, preserving Dell
  Command Update **5.5 and newer**, unknown DCU versions, **Core Services and
  Optimizer at every version**, and audio/firmware exclusions. Older DCU
  installations are eligible for removal independently.
- OEM Microsoft Office and OneNote removal: planned siblings; not implemented.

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

## Results and operational limits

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

## Specification, provenance and validation

See [the canonical specification](docs/00-Toolkit-Specification.md) for policy,
sources, safety boundaries, source provenance and acceptance criteria. The
single-file design is an owner-requested adaptation of repository scaffolding.

Run synthetic regressions from the repository root:

```powershell
powershell.exe -NoProfile -File .\tests\Test-DellSoftwareCleanup.ps1
```

Tests use synthetic inventory and mocked mutation boundaries. They do not prove
vendor uninstall behavior. The owner reported successful MyDell removal on a
test machine on 2026-11-29. Broader Dell uninstall, recovery, and post-reboot
validation remain necessary before production rollout.

Validation on 2026-11-28: script parsing and 246 synthetic assertions passed under
Windows PowerShell 5.1, including complete-script Audit/WhatIf, side-by-side DCU,
package identity handling, native exit codes, failure signaling and JSON evidence.
The tests also cover the MyDell 3.0.412.2 suite fallback in noninteractive mode.
The vendor uninstaller can remove its bundled components; name exclusions only
prevent this script from directly selecting an excluded application. Pilot MyDell
removal with the desired audio/network features and retained Dell apps in mind.

## Changes

- 0.1.2: handle MyDell 3.x InstallShield suite uninstallers without registered
  quiet commands. For the observed `MyDell.exe -remove -runfromtemp` shape,
  append `/silent /clone_wait`; validate name, publisher, version, cache path
  and matching registry GUID. Keep EXE exit-code and absence checks. Regression
  fixture: MyDell 3.0.412.2; owner reported successful removal in device testing.
- 0.1.1: preserve Core Services infrastructure and Optimizer at all versions;
  add preservation regressions and clarify the outstanding recovery policy.
- 0.1.0: initial standalone Dell cleanup with DCU 5.5 retention.
