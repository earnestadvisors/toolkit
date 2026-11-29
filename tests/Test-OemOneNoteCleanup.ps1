<#
.SYNOPSIS
Tests OEM Microsoft OneNote cleanup with synthetic registry and process boundaries.
#>
[CmdletBinding()]
param()
Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
# Public distributions start at windows/; the development source uses toolkits/.
$path = Join-Path $root 'windows\debloating\04-Remove-OemOneNote.ps1'
if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
    $path = Join-Path $root 'toolkits\windows\debloating\04-Remove-OemOneNote.ps1'
}
$tokens = $null
$parseErrors = $null
$ast = [Management.Automation.Language.Parser]::ParseFile($path, [ref]$tokens, [ref]$parseErrors)
if ($parseErrors.Count) { throw ($parseErrors | Out-String) }
# Replace only the prerequisite guard; execute the rest of the actual script.
$guard = $ast.Find({ param($node)
    $node -is [Management.Automation.Language.FunctionDefinitionAst] -and
    $node.Name -eq 'Assert-OemOneNoteEnvironment'
}, $false)
if (-not $guard) { throw 'Environment guard not found.' }
$source = [IO.File]::ReadAllText($path).Replace($guard.Extent.Text, 'function Assert-OemOneNoteEnvironment {}')
$run = [scriptblock]::Create($source)
$script:checks = 0
function Assert-Equal($Actual, $Expected, [string]$Message) {
    $script:checks++
    if ($Actual -cne $Expected) { throw "$Message : expected [$Expected], got [$Actual]" }
}
function New-Fixture([string]$Name) {
    [pscustomobject]@{
        DisplayName = $Name
        UninstallString = '"C:\Program Files\Common Files\Microsoft Shared\ClickToRun\OfficeClickToRun.exe" scenario=install productstoremove=OneNoteFreeRetail.16_en-us_x-none culture="en-us"'
    }
}
$script:inventory = @()
$script:calls = @()
$script:exitCode = 0
$script:inventoryFailure = $false
$script:launchFailure = $false
$script:exeExists = $true
function Get-ItemProperty {
    [CmdletBinding()]param($Path)
    Assert-Equal $Path 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*' 'Original registry scope'
    if ($script:inventoryFailure) { throw 'Synthetic inventory failure' }
    $script:inventory
}
function Test-Path { param($LiteralPath, $PathType) $script:exeExists }
function Start-Process {
    [CmdletBinding()]param($FilePath, $ArgumentList, [switch]$Wait, [switch]$PassThru)
    $script:calls += [pscustomobject]@{ FilePath = $FilePath; Arguments = $ArgumentList }
    Assert-Equal $Wait.IsPresent $true 'Wait for each uninstaller'
    Assert-Equal $PassThru.IsPresent $true 'Inspect process exit code'
    if ($script:launchFailure) { throw 'Synthetic launch failure' }
    [pscustomobject]@{ ExitCode = $script:exitCode }
}
function Assert-RemovalThrows([string]$Message) {
    $caught = $false
    try { $null = & $run -Mode Remove -Confirm:$false } catch { $caught = $true }
    Assert-Equal $caught $true $Message
}

Assert-Equal @(& $run -Mode Remove -Confirm:$false).Count 0 'Zero matches'
Assert-Equal $script:calls.Count 0 'No launch for zero matches'
$script:inventory = @(
    New-Fixture 'Microsoft 365 Apps for Enterprise - en-us'
    New-Fixture 'MIcrosoft 365 Apps for Business - en-us'
    New-Fixture 'Microsoft 365 Apps for Enterprise - fr-fr'
    New-Fixture 'Microsoft 365 Apps for Business - de-de'
    New-Fixture 'Microsoft 365 - en-us'
    New-Fixture 'Microsoft OneNote 2016'
    New-Fixture 'Unrelated application'
    [pscustomobject]@{ UninstallString = '' }
)
Assert-Equal @(& $run -Mode Remove -Confirm:$false).Count 0 'Protected and unrelated entries excluded'
Assert-Equal $script:calls.Count 0 'Protected entries never launched'
$script:inventory += New-Fixture 'Microsoft OneNote - en-us'
$result = @(& $run)
Assert-Equal $result.Count 1 'Audit finds one matching entry'
Assert-Equal $result[0].Status 'Planned' 'Audit default'
Assert-Equal $script:calls.Count 0 'Audit never launches'
$result = @(& $run -Mode Remove -WhatIf)
Assert-Equal $result[0].Status 'Skipped' 'WhatIf skips removal'
Assert-Equal $script:calls.Count 0 'WhatIf never launches'
$result = @(& $run -Mode Remove -Confirm:$false)
Assert-Equal $script:calls.Count 1 'Exactly one match is uninstalled'
Assert-Equal $result[0].Status 'UninstallCompleted' 'Zero exit reported'
Assert-Equal $script:calls[0].FilePath 'C:\Program Files\Common Files\Microsoft Shared\ClickToRun\OfficeClickToRun.exe' 'Quoted executable parsed'
Assert-Equal $script:calls[0].Arguments 'scenario=install productstoremove=OneNoteFreeRetail.16_en-us_x-none culture="en-us" DisplayLevel=False' 'Registered arguments preserved'
$script:inventory += New-Fixture 'microsoft onenote - fr-fr'
$script:calls = @()
$result = @(& $run -Mode Remove -Confirm:$false)
Assert-Equal $result.Count 2 'Multiple matches including case variant'
Assert-Equal $script:calls.Count 2 'Each matching entry launched'

$script:inventory = @(New-Fixture 'Microsoft OneNote - en-us')
foreach ($command in @('', 'uninstall.exe /remove', 'C:\Program Files\Office\uninstall.exe /remove')) {
    $script:inventory[0].UninstallString = $command
    $script:calls = @()
    Assert-RemovalThrows 'Malformed command rejected'
    Assert-Equal $script:calls.Count 0 'Malformed command never launched'
}
$script:inventory = @([pscustomobject]@{ DisplayName = 'Microsoft OneNote - en-us' })
Assert-RemovalThrows 'Missing uninstall metadata rejected'
$script:inventory = @(New-Fixture 'Microsoft OneNote - en-us')
$script:exeExists = $false
Assert-RemovalThrows 'Missing executable rejected'
$script:exeExists = $true
$script:inventoryFailure = $true
Assert-RemovalThrows 'Inventory failure is not an empty result'
$script:inventoryFailure = $false
$script:launchFailure = $true
Assert-RemovalThrows 'Launch failure propagated'
$script:launchFailure = $false
$script:exitCode = 1
Assert-RemovalThrows 'Nonzero exit fails the run'

# Exercise the documented Intune Platform upload configuration, with no arguments.
$platformSource = $source.Replace("[string]`$Mode = 'Audit'", "[string]`$Mode = 'Remove'").Replace(
    "`$ErrorActionPreference = 'Stop'", "`$ErrorActionPreference = 'Stop'`r`n`$ConfirmPreference = 'None'")
$platformRun = [scriptblock]::Create($platformSource)
$script:exitCode = 0
$script:calls = @()
$result = @(& $platformRun)
Assert-Equal $script:calls.Count 1 'Platform configuration removes without arguments or prompts'
Assert-Equal $result[0].Status 'UninstallCompleted' 'Platform removal result'
$script:calls = @()
$result = @(& $platformRun -WhatIf)
Assert-Equal $script:calls.Count 0 'Platform configuration still honors WhatIf'
Assert-Equal $result[0].Status 'Skipped' 'Platform WhatIf result'
Write-Host "PASS: $script:checks synthetic assertions; no real inventory or uninstall operations."
