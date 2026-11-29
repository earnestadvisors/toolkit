<#
.SYNOPSIS
Audits or removes OEM Microsoft 365 entries while excluding Apps for Enterprise/Business.
.DESCRIPTION
Selects only HKLM native uninstall entries matching '*Microsoft 365 - *'.
Audit is read-only. Remove runs the registered quoted executable and arguments
with DisplayLevel=False. Requires elevated 64-bit Windows PowerShell 5.1.
.PARAMETER Mode
Audit (default) reports matching entries; Remove invokes their uninstallers.
.EXAMPLE
.\03-Remove-OemMicrosoft365.ps1
.EXAMPLE
.\03-Remove-OemMicrosoft365.ps1 -Mode Remove -WhatIf
.EXAMPLE
.\03-Remove-OemMicrosoft365.ps1 -Mode Remove -Confirm:$false
.OUTPUTS
PSCustomObject with Name, Status and ExitCode. UninstallCompleted indicates a
zero process exit code; package absence and shared components are not verified.
.NOTES
Windows Debloating Toolkit v0.2.0. Source: Nathan Earnest's 2026-11-28 snippet.
Fixes the single-match omission with array materialization and a positive count.
No downloads or automatic reboot. Inventory/command/process failures throw;
when invoked with powershell.exe -File, a terminating error signals failure.
Owner reported Office script testing on 2026-11-29; Intune validation pending.
Only this file is needed on the device.
#>
[CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'High')]
param(
    [ValidateSet('Audit', 'Remove')][string]$Mode = 'Audit'
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

function Assert-OemMicrosoft365Environment {
    if ($PSVersionTable.PSEdition -ne 'Desktop' -or
        $PSVersionTable.PSVersion -lt [version]'5.1' -or
        -not [Environment]::Is64BitProcess) {
        throw 'Use elevated 64-bit Windows PowerShell 5.1.'
    }
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    try {
        $principal = New-Object Security.Principal.WindowsPrincipal($identity)
        if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
            throw 'Run Windows PowerShell as Administrator.'
        }
    }
    finally { $identity.Dispose() }
}

Assert-OemMicrosoft365Environment

# Keep this narrow filter: '*Microsoft 365*' would also select Enterprise/Business.
$M365Packages = @(
    Get-ItemProperty 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*' -ErrorAction Stop |
        Where-Object { $_.PSObject.Properties['DisplayName'] -and $_.DisplayName -like '*Microsoft 365 - *' }
)

if ($M365Packages.Count -gt 0) {
    foreach ($M365Package in $M365Packages) {
        $result = [pscustomobject]@{
            Name = $M365Package.DisplayName
            Status = 'Planned'
            ExitCode = $null
        }
        if ($Mode -eq 'Remove') {
            $commandProperty = $M365Package.PSObject.Properties['UninstallString']
            if (-not $commandProperty -or
                [string]$commandProperty.Value -notmatch '^\s*"(?<exe>[A-Za-z]:\\[^"\r\n]+\.exe)"\s*(?<args>[^\r\n]*)$') {
                throw "Unsupported quoted uninstall command for $($M365Package.DisplayName)."
            }
            $uninstallExe = $Matches.exe
            $uninstallArgs = $Matches.args.Trim() + ' DisplayLevel=False'
            if (-not (Test-Path -LiteralPath $uninstallExe -PathType Leaf)) {
                throw "Uninstaller not found for $($M365Package.DisplayName): $uninstallExe"
            }
            if ($PSCmdlet.ShouldProcess($M365Package.DisplayName, 'Uninstall OEM Microsoft 365')) {
                $process = Start-Process -FilePath $uninstallExe -ArgumentList $uninstallArgs -Wait -PassThru -ErrorAction Stop
                $result.ExitCode = $process.ExitCode
                if ($process.ExitCode -ne 0) {
                    $result.Status = 'Failed'
                    $result
                    throw "Uninstaller for $($M365Package.DisplayName) returned exit code $($process.ExitCode)."
                }
                $result.Status = 'UninstallCompleted'
            }
            else { $result.Status = 'Skipped' }
        }
        $result
    }
}
else {
    Write-Host 'None found.' -ForegroundColor Green
}
