<#
.SYNOPSIS
Audits or removes Dell OEM software, preserving DCU 5.5+, Core Services and Optimizer.
.DESCRIPTION
Self-contained Windows Debloating Toolkit script. Audit is read-only. Remove
uses ShouldProcess, registered uninstall metadata and post-removal inventory.
Requires elevated 64-bit Windows PowerShell 5.1 on a Dell computer. No downloads.
Core Services and Optimizer are preserved at every version, even without DCU.
.PARAMETER Mode
Audit (default) reports the removal plan; Remove executes eligible removals.
.PARAMETER MinimumDcuVersionToKeep
Minimum retained Dell Command Update version. Default 5.5; unknown versions stay.
.PARAMETER ExcludeName
Additional wildcard name exclusions. Built-in audio/firmware exclusions remain.
.PARAMETER ReportPath
Optional JSON evidence file; parent directory must exist. Written even in Audit
or WhatIf, and on workflow failure. Choose a private path outside source control.
.PARAMETER FailOnError
Throw after emitting evidence if any removal fails, is unsupported, or is busy.
.EXAMPLE
.\02-Remove-DellSoftware.ps1
.EXAMPLE
.\02-Remove-DellSoftware.ps1 -Mode Remove -WhatIf
.EXAMPLE
.\02-Remove-DellSoftware.ps1 -Mode Remove -Confirm:$false -FailOnError
.OUTPUTS
PSCustomObject records describing preserved, planned, skipped and removed items.
.NOTES
Windows Debloating Toolkit v0.1.2. Live Dell validation pending.
Source: njearnest/baseline/Dell - Remove Bloatware.ps1
Original blob: 468c74bfa310dd97ea17444971dbade2fb8a8f7c
Fatal errors throw; FailOnError additionally throws for item-level failures.
No explicit exit or automatic reboot. Native installer codes are result fields.
#>
[CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'High')]
param(
    [ValidateSet('Audit', 'Remove')][string]$Mode = 'Audit',
    [ValidateNotNull()][version]$MinimumDcuVersionToKeep = '5.5',
    [string[]]$ExcludeName = @(),
    [string]$ReportPath,
    [switch]$FailOnError
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

function ConvertTo-DellVersion {
    param([string]$Value)
    if ($Value -notmatch '^\s*\d+\.\d+(?:\.\d+){0,2}\s*$') { return $null }
    $parsed = $null
    if (-not [version]::TryParse($Value.Trim(), [ref]$parsed)) { return $null }
    return [version]::new($parsed.Major, $parsed.Minor, [Math]::Max(0, $parsed.Build), [Math]::Max(0, $parsed.Revision))
}

function Test-DcuName {
    param([string]$Name)
    return ($Name -match '^Dell Command\s*(?:\|\s*)?Update(?:$|[\s(])' -or
        $Name -match '^DellInc\.DellCommandUpdate(?:$|[._])')
}

function Get-DellDecision {
    param($Item, [version]$MinimumVersion, [string[]]$Exclusions = @(), [bool]$RetainedDcu = $false)
    $preserved = @('WavesAudio.MaxxAudioProforDell2019', 'Dell - Extension*', 'Dell, Inc. - Firmware*') + $Exclusions
    foreach ($pattern in $preserved) {
        if ($Item.Name -like $pattern) { return 'Preserve: name exclusion' }
    }
    # Shared infrastructure and Optimizer are unconditional keepers. Match before
    # the broad Dell selector, including packaged UI and separately listed agents.
    if ($Item.Name -match '^Dell (?:Core Services|Tech\s?Hub|Client Device Manager)(?:$|[\s(])' -or
        $Item.Name -match '^DellInc\.DellCoreServices(?:$|[._])') {
        return 'Preserve: Dell Core Services infrastructure (all versions)'
    }
    if ($Item.Name -match '^Dell (?:Precision )?Optimizer(?:$|[\s(])' -or
        $Item.Name -match '^DellInc\.Dell(?:Precision)?Optimizer(?:$|[._])') {
        return 'Preserve: Dell Optimizer (all versions)'
    }
    if (Test-DcuName $Item.Name) {
        $version = ConvertTo-DellVersion $Item.Version
        if ($null -eq $version) { return 'Preserve: DCU version unknown' }
        if ($version -ge (ConvertTo-DellVersion $MinimumVersion.ToString())) { return 'Preserve: DCU meets minimum version' }
        return 'Remove: DCU below minimum version'
    }
    if ($RetainedDcu -and $Item.Name -match '^Dell Client Management Service(?:$|\s)') {
        return 'Preserve: shared service for retained DCU'
    }
    if ($Item.Name -like '*Dell*' -or $Item.Publisher -match '^Dell(?:$|[\s,.]|Inc\b)' -or
        $Item.Name -in @('SupportAssist', 'SupportAssist Recovery Assistant')) {
        return 'Remove: Dell OEM software'
    }
    return 'Ignore: outside Dell scope'
}

function Assert-DellEnvironment {
    if ($PSVersionTable.PSEdition -ne 'Desktop' -or $PSVersionTable.PSVersion -lt [version]'5.1' -or
        -not [Environment]::Is64BitProcess) { throw 'Use elevated 64-bit Windows PowerShell 5.1.' }
    $principal = [Security.Principal.WindowsPrincipal]::new([Security.Principal.WindowsIdentity]::GetCurrent())
    if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) { throw 'Administrator rights are required.' }
    $manufacturer = (Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop).Manufacturer
    if ($manufacturer -notlike '*Dell*') { throw "Manufacturer is not Dell: $manufacturer" }
    foreach ($module in @('Appx', 'Dism')) {
        $manifest = Join-Path $env:SystemRoot "System32\WindowsPowerShell\v1.0\Modules\$module\$module.psd1"
        Import-Module -Name $manifest -ErrorAction Stop
    }
    if ($ReportPath) {
        $parent = Split-Path -Parent ([IO.Path]::GetFullPath($ReportPath))
        if (-not (Test-Path -LiteralPath $parent -PathType Container)) { throw 'ReportPath parent directory must exist.' }
        if (Test-Path -LiteralPath $ReportPath) { throw 'ReportPath already exists; choose a new evidence file.' }
    }
}

function Get-DellInventory {
    param([ValidateSet('All', 'Registry', 'Appx', 'Provisioned')][string]$Kind = 'All')
    if ($Kind -in @('All', 'Registry')) {
        foreach ($view in @([Microsoft.Win32.RegistryView]::Registry64, [Microsoft.Win32.RegistryView]::Registry32)) {
            $base = [Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]::LocalMachine, $view)
            $root = $null
            try {
                $root = $base.OpenSubKey('SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall')
                if ($null -eq $root) { continue }
                foreach ($keyName in $root.GetSubKeyNames()) {
                    $key = $root.OpenSubKey($keyName)
                    if ($null -eq $key) { continue }
                    try {
                        $name = [string]$key.GetValue('DisplayName')
                        if (-not $name) { continue }
                        [pscustomobject]@{
                            Kind = 'Registry'; Identity = "$view\$keyName"; Name = $name
                            Version = [string]$key.GetValue('DisplayVersion'); Publisher = [string]$key.GetValue('Publisher')
                            ProductKey = $keyName; WindowsInstaller = $key.GetValue('WindowsInstaller', 0)
                            UninstallString = [string]$key.GetValue('UninstallString')
                            QuietUninstallString = [string]$key.GetValue('QuietUninstallString')
                        }
                    } finally { $key.Dispose() }
                }
            } finally {
                if ($null -ne $root) { $root.Dispose() }
                $base.Dispose()
            }
        }
    }
    if ($Kind -in @('All', 'Provisioned')) {
        foreach ($package in @(Get-AppxProvisionedPackage -Online -ErrorAction Stop)) {
            [pscustomobject]@{
                Kind = 'Provisioned'; Identity = $package.PackageName; Name = $package.DisplayName
                Version = [string]$package.Version; Publisher = ''
            }
        }
    }
    if ($Kind -in @('All', 'Appx')) {
        $packages = @(Get-AppxPackage -AllUsers -PackageTypeFilter Main, Bundle -ErrorAction Stop)
        foreach ($package in $packages) {
            # All-user removal of bundles must target the parent bundle, not its main child.
            if (-not $package.IsBundle -and @($packages | Where-Object {
                $_.IsBundle -and $_.Name -eq $package.Name -and $_.Version -eq $package.Version
            }).Count -gt 0) { continue }
            [pscustomobject]@{
                Kind = 'Appx'; Identity = $package.PackageFullName; Name = $package.Name
                Version = [string]$package.Version; Publisher = [string]$package.Publisher
            }
        }
    }
}

function Get-DellUninstallCommand {
    param($Item)
    $guidPattern = '\{[0-9A-Fa-f]{8}-(?:[0-9A-Fa-f]{4}-){3}[0-9A-Fa-f]{12}\}'
    $productCode = $null
    if ($Item.WindowsInstaller -eq 1 -and $Item.ProductKey -match "^$guidPattern`$") {
        $productCode = $Item.ProductKey
    } elseif ($Item.UninstallString -match ('^\s*(?:"[^"]*\\msiexec\.exe"|(?:[A-Za-z]:\\[^"\r\n]*\\)?msiexec(?:\.exe)?)\s+/[ix]\s*(' + $guidPattern + ')(?:\s|$)')) {
        $productCode = $Matches[1]
    }
    if ($productCode) {
        return [pscustomobject]@{ FilePath = (Join-Path $env:SystemRoot 'System32\msiexec.exe'); Arguments = "/x $productCode /qn /norestart"; IsMsi = $true }
    }
    $quiet = [Environment]::ExpandEnvironmentVariables($Item.QuietUninstallString).Trim()
    if (-not $quiet -and $Item.Name -match '^My\s?Dell$' -and $Item.Publisher -match '^Dell(?:$|[\s,.])') {
        $myDellVersion = ConvertTo-DellVersion $Item.Version
        $suitePattern = '^\s*"(?<exe>[A-Za-z]:\\[^"\r\n]+\\InstallShield Installation Information\\(?<key>' + $guidPattern + ')\\MyDell\.exe)"\s+-remove\s+-runfromtemp\s*$'
        if ($null -ne $myDellVersion -and $myDellVersion.Major -eq 3 -and $Item.UninstallString -match $suitePattern) {
            $suitePath = $Matches['exe']
            $suiteKey = $Matches['key']
            $expectedPaths = @(foreach ($root in @(${env:ProgramFiles(x86)}, $env:ProgramW6432) | Select-Object -Unique) {
                if ($root) { Join-Path $root "InstallShield Installation Information\$suiteKey\MyDell.exe" }
            })
            if ($suiteKey -eq $Item.ProductKey -and $suitePath -in $expectedPaths) {
                # Observed MyDell 3.x suite, not an MSI. Wait for its temporary
                # clone before checking absence. Never infer these switches for other EXEs.
                $quiet = $Item.UninstallString.Trim() + ' /silent /clone_wait'
            }
        }
    }
    if (-not $quiet) { throw 'No supported MSI identity or registered quiet EXE command.' }
    if ($quiet -match '^"(?<exe>[^"]+\.exe)"(?:\s+(?<args>.*))?$' -or
        $quiet -match '^(?<exe>[^\s"]+\.exe)(?:\s+(?<args>.*))?$') {
        $executable = $Matches['exe']
        $arguments = [string]$Matches['args']
        if ($executable -notmatch '^[A-Za-z]:\\' -or -not (Test-Path -LiteralPath $executable -PathType Leaf)) {
            throw 'Quiet uninstall executable must be an existing absolute local path.'
        }
        if ([IO.Path]::GetFileName($executable) -match '^(?:cmd|powershell|pwsh|wscript|cscript|mshta|rundll32|msiexec)\.exe$') {
            throw 'Shell/interpreter or unsupported MSI quiet command is not executed.'
        }
        return [pscustomobject]@{ FilePath = $executable; Arguments = $arguments; IsMsi = $false }
    }
    throw 'Ambiguous quiet uninstall command; executable paths containing spaces must be quoted.'
}

function Invoke-DellRemoval {
    [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'High')]
    param($Item)
    $command = $null
    if ($Item.Kind -eq 'Registry') {
        try { $command = Get-DellUninstallCommand $Item }
        catch { return [pscustomobject]@{ Status = 'Unsupported'; ExitCode = $null; RebootRequired = $false; Detail = $_.Exception.Message } }
    }
    if (-not $PSCmdlet.ShouldProcess("$($Item.Name) $($Item.Version) [$($Item.Identity)]", 'Uninstall')) {
        return [pscustomobject]@{ Status = 'Skipped'; ExitCode = $null; RebootRequired = $false; Detail = 'WhatIf or confirmation declined' }
    }
    $code = $null
    $reboot = $false
    try {
        switch ($Item.Kind) {
            'Provisioned' { $null = Remove-AppxProvisionedPackage -Online -PackageName $Item.Identity -ErrorAction Stop }
            'Appx' { Remove-AppxPackage -Package $Item.Identity -AllUsers -ErrorAction Stop }
            'Registry' {
                $processParameters = @{ FilePath = $command.FilePath; Wait = $true; PassThru = $true; ErrorAction = 'Stop' }
                if ($command.Arguments) { $processParameters.ArgumentList = $command.Arguments }
                $process = Start-Process @processParameters
                $code = $process.ExitCode
                if ($command.IsMsi -and $code -eq 1618) {
                    return [pscustomobject]@{ Status = 'Busy'; ExitCode = $code; RebootRequired = $false; Detail = 'Windows Installer is busy; rerun later.' }
                }
                $reboot = $command.IsMsi -and $code -in @(3010, 1641)
                if (($command.IsMsi -and $code -notin @(0, 1605, 1614, 3010, 1641)) -or (-not $command.IsMsi -and $code -ne 0)) {
                    throw "Uninstaller returned exit code $code."
                }
            }
        }
        $remaining = @(Get-DellInventory -Kind $Item.Kind | Where-Object { $_.Identity -eq $Item.Identity })
        $status = 'Removed'
        $detail = 'Absence verified in source inventory.'
        if ($remaining.Count -gt 0) {
            if ($reboot) { $status = 'PendingReboot'; $detail = 'Installer requested reboot; removal not yet verified.' }
            else { throw 'Uninstaller completed but target remains in source inventory.' }
        }
        return [pscustomobject]@{ Status = $status; ExitCode = $code; RebootRequired = $reboot; Detail = $detail }
    } catch {
        return [pscustomobject]@{ Status = 'Failed'; ExitCode = $code; RebootRequired = $reboot; Detail = ($_ | Out-String).Trim() }
    }
}

function New-DellResult {
    param($Item, [string]$Status, [string]$Reason, $ExitCode = $null, [bool]$RebootRequired = $false, [string]$Detail = '')
    [pscustomobject]@{
        TimestampUtc = [DateTime]::UtcNow.ToString('o'); ToolkitVersion = '0.1.2'
        Kind = $Item.Kind; Identity = $Item.Identity; Name = $Item.Name; Version = $Item.Version
        Status = $Status; Reason = $Reason; ExitCode = $ExitCode; RebootRequired = $RebootRequired; Detail = $Detail
    }
}

function Invoke-DellWorkflow {
    [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'High')]
    param()
    Assert-DellEnvironment
    $inventory = @(Get-DellInventory)
    $retainedDcu = @($inventory | Where-Object {
        (Test-DcuName $_.Name) -and (Get-DellDecision $_ $MinimumDcuVersionToKeep $ExcludeName) -like 'Preserve:*'
    }).Count -gt 0
    $ordered = @($inventory | Sort-Object @{ Expression = { switch ($_.Kind) { 'Provisioned' { 0 } 'Appx' { 1 } 'Registry' { 2 } } } }, Identity)
    foreach ($item in $ordered) {
        $decision = Get-DellDecision $item $MinimumDcuVersionToKeep $ExcludeName $retainedDcu
        if ($decision -like 'Ignore:*') { continue }
        if ($decision -like 'Preserve:*') { $results.Add((New-DellResult $item 'Preserved' $decision)); continue }
        if ($Mode -eq 'Audit') { $results.Add((New-DellResult $item 'Planned' $decision)); continue }
        try {
            $current = @(Get-DellInventory -Kind $item.Kind | Where-Object { $_.Identity -eq $item.Identity })
            if ($current.Count -eq 0) { $results.Add((New-DellResult $item 'AlreadyAbsent' $decision)); continue }
            $item = $current[0]
            $decision = Get-DellDecision $item $MinimumDcuVersionToKeep $ExcludeName $retainedDcu
            if ($decision -notlike 'Remove:*') { $results.Add((New-DellResult $item 'Preserved' $decision)); continue }
            # Forward caller intent through both advanced-function boundaries.
            $outcome = Invoke-DellRemoval $item -WhatIf:$WhatIfPreference -Confirm:($ConfirmPreference -ne 'None')
            $results.Add((New-DellResult $item $outcome.Status $decision $outcome.ExitCode $outcome.RebootRequired $outcome.Detail))
        } catch {
            $results.Add((New-DellResult $item 'Failed' $decision -Detail ($_ | Out-String).Trim()))
        }
    }
}

$results = [System.Collections.Generic.List[object]]::new()
$fatal = $null
$reportAllowed = $false
try {
    # Never overwrite an existing file, including when prerequisite validation fails.
    $reportAllowed = $ReportPath -and -not (Test-Path -LiteralPath $ReportPath)
    Invoke-DellWorkflow -WhatIf:$WhatIfPreference -Confirm:($ConfirmPreference -ne 'None')
} catch {
    $fatal = $_
    $workflow = [pscustomobject]@{ Kind = 'Workflow'; Identity = 'EXEC.ERROR'; Name = 'Dell cleanup'; Version = '' }
    $results.Add((New-DellResult $workflow 'Failed' 'Fatal workflow error' -Detail ($_ | Out-String).Trim()))
} finally {
    $results.ToArray() | Write-Output
    if ($reportAllowed) {
        # Evidence is intentionally written in Audit/WhatIf too; CreateNew prevents overwrite races.
        $json = ConvertTo-Json -InputObject @($results.ToArray()) -Depth 5
        $stream = [IO.File]::Open([IO.Path]::GetFullPath($ReportPath), [IO.FileMode]::CreateNew, [IO.FileAccess]::Write)
        try {
            $bytes = [Text.UTF8Encoding]::new($false).GetBytes($json)
            $stream.Write($bytes, 0, $bytes.Length)
        } finally { $stream.Dispose() }
    }
}
if ($null -ne $fatal) { throw $fatal }
if ($FailOnError -and @($results | Where-Object { $_.Status -in @('Failed', 'Busy', 'Unsupported') }).Count -gt 0) {
    throw 'One or more removals failed or require operator attention; inspect result records.'
}
