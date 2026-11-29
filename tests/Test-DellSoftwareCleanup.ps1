<#
.SYNOPSIS
Runs synthetic Dell cleanup regressions without reading or changing installed software.
.PARAMETER RepositoryRoot
Repository containing the standalone Dell cleanup script.
#>
[CmdletBinding()]
param([string]$RepositoryRoot)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2.0
if (-not $RepositoryRoot) { $RepositoryRoot = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path) }
# Public distributions start at windows/; the development source uses toolkits/.
$path = Join-Path $RepositoryRoot 'windows\debloating\02-Remove-DellSoftware.ps1'
if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
    $path = Join-Path $RepositoryRoot 'toolkits\windows\debloating\02-Remove-DellSoftware.ps1'
}
$tokens = $null
$parseErrors = $null
$ast = [Management.Automation.Language.Parser]::ParseFile($path, [ref]$tokens, [ref]$parseErrors)
if ($parseErrors.Count) { throw ($parseErrors | Out-String) }
$definitions = @($ast.FindAll({ param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst] }, $false))
foreach ($definition in $definitions) { . ([scriptblock]::Create($definition.Extent.Text)) }
$script:checks = 0
function Assert-Equal($Actual, $Expected, [string]$Message) {
    $script:checks++
    if ($Actual -cne $Expected) { throw "$Message : expected [$Expected], got [$Actual]" }
}
function New-Fixture([string]$Name = 'Dell SupportAssist', [string]$Version = '1.0', [string]$Kind = 'Registry') {
    [pscustomobject]@{
        Kind = $Kind; Identity = "$Kind-$Name-$Version"; Name = $Name; Version = $Version; Publisher = 'Dell Inc.'
        ProductKey = '{12345678-1234-1234-1234-123456789ABC}'; WindowsInstaller = 1
        UninstallString = ''; QuietUninstallString = ''
    }
}
function New-MyDellFixture {
    $fixture = New-Fixture 'MyDell' '3.0.412.2'
    $fixture.WindowsInstaller = 0
    $fixture.ProductKey = '{E131DFE7-2098-409A-B07F-82F2D76BF17B}'
    $fixture.Publisher = 'Dell, Inc.'
    $path = Join-Path ${env:ProgramFiles(x86)} "InstallShield Installation Information\$($fixture.ProductKey)\MyDell.exe"
    $fixture.UninstallString = '"' + $path + '" -remove -runfromtemp '
    return $fixture
}
$minimum = [version]'5.5'
foreach ($kind in @('Registry', 'Appx', 'Provisioned')) {
    foreach ($version in @('1.0', '99.0', '', 'unknown')) {
        foreach ($name in @('Dell Core Services', 'Dell Core Services (64-bit)', 'Dell TechHub', 'Dell Tech Hub', 'Dell Client Device Manager', 'DellInc.DellCoreServices')) {
            Assert-Equal (Get-DellDecision (New-Fixture $name $version $kind) $minimum) 'Preserve: Dell Core Services infrastructure (all versions)' "$name preserved without DCU regardless of version"
        }
        foreach ($name in @('Dell Optimizer', 'Dell Optimizer Core', 'Dell Optimizer Service', 'Dell Precision Optimizer', 'DellInc.DellOptimizer', 'DellInc.DellPrecisionOptimizer')) {
            Assert-Equal (Get-DellDecision (New-Fixture $name $version $kind) $minimum) 'Preserve: Dell Optimizer (all versions)' "$name preserved without DCU regardless of version"
        }
    }
}
foreach ($version in @('5.5', '5.5.0', '5.5.0.0', '5.10', '6.0')) {
    Assert-Equal (Get-DellDecision (New-Fixture 'Dell Command | Update' $version) $minimum) 'Preserve: DCU meets minimum version' "DCU $version preserved"
}
foreach ($version in @('4.9', '5.4', '5.4.99')) {
    Assert-Equal (Get-DellDecision (New-Fixture 'Dell Command | Update for Windows Universal' $version) $minimum) 'Remove: DCU below minimum version' "Old DCU $version removed"
}
foreach ($version in @('', 'unknown', '5.5-beta', '5', '9999999999999.0')) {
    Assert-Equal (Get-DellDecision (New-Fixture 'DellInc.DellCommandUpdate' $version 'Appx') $minimum) 'Preserve: DCU version unknown' 'Unknown DCU version preserved'
}
foreach ($name in @('WavesAudio.MaxxAudioProforDell2019', 'Dell - Extension 1.2', 'Dell, Inc. - Firmware 1.2')) {
    Assert-Equal (Get-DellDecision (New-Fixture $name) $minimum) 'Preserve: name exclusion' 'Legacy exclusions work'
}
$other = New-Fixture 'Other Vendor Power Manager'
$other.Publisher = 'Other Vendor'
Assert-Equal (Get-DellDecision $other $minimum) 'Ignore: outside Dell scope' 'No regex alternation in literal application names'
Assert-Equal (Get-DellDecision (New-Fixture 'Dell Power Manager') $minimum) 'Remove: Dell OEM software' 'Broad removal retained'
Assert-Equal (Get-DellDecision (New-Fixture 'Dell Peripheral Manager') $minimum @('Dell Peripheral*')) 'Preserve: name exclusion' 'Custom exclusions'
Assert-Equal (Get-DellDecision (New-Fixture 'Dell Client Management Service') $minimum @() $true) 'Preserve: shared service for retained DCU' 'DCU shared service retained'

$item = New-Fixture
$command = Get-DellUninstallCommand $item
Assert-Equal $command.Arguments '/x {12345678-1234-1234-1234-123456789ABC} /qn /norestart' 'MSI command from product identity'
$item.WindowsInstaller = 0
$item.UninstallString = '"C:\Windows\System32\msiexec.exe" /I{12345678-1234-1234-1234-123456789ABC} /quiet'
Assert-Equal (Get-DellUninstallCommand $item).IsMsi $true 'Quoted MSI path recognized'
$item.UninstallString = 'msiexec /I {12345678-1234-1234-1234-123456789ABC}'
Assert-Equal (Get-DellUninstallCommand $item).IsMsi $true 'MSI without extension recognized'

# EXE parser uses a real existing shell path only as a fixture; process execution is mocked below.
$item.UninstallString = ''
$item.QuietUninstallString = '"C:\Program Files\Dell\uninstall.exe" /silent /norestart'
function Test-Path { param($LiteralPath, $PathType) return $true }
$command = Get-DellUninstallCommand $item
Assert-Equal $command.FilePath 'C:\Program Files\Dell\uninstall.exe' 'Quoted path split'
Assert-Equal $command.Arguments '/silent /norestart' 'Quiet arguments retained'
foreach ($quiet in @('C:\Program Files\Dell\uninstall.exe /silent', '"C:\Windows\System32\cmd.exe" /c remove', 'uninstall.exe /silent', '')) {
    $item.QuietUninstallString = $quiet
    $rejected = $false
    try { $null = Get-DellUninstallCommand $item } catch { $rejected = $true }
    Assert-Equal $rejected $true 'Unsafe/unsupported EXE rejected'
}
Remove-Item Function:\Test-Path

# Field regression: MyDell 3.0.412.2 registers a suite EXE without a quiet string.
function Test-Path { param($LiteralPath, $PathType) return $true }
$myDell = New-MyDellFixture
$command = Get-DellUninstallCommand $myDell
Assert-Equal $command.FilePath (Join-Path ${env:ProgramFiles(x86)} "InstallShield Installation Information\$($myDell.ProductKey)\MyDell.exe") 'MyDell uses its registered EXE'
Assert-Equal $command.Arguments '-remove -runfromtemp /silent /clone_wait' 'MyDell silent mode and clone completion'
Assert-Equal $command.IsMsi $false 'MyDell suite GUID is not an MSI product identity'
$alternate = $myDell.PSObject.Copy()
$alternate.ProductKey = '{12345678-1234-1234-1234-123456789ABC}'
$alternate.UninstallString = $alternate.UninstallString.Replace($myDell.ProductKey, $alternate.ProductKey)
Assert-Equal (Get-DellUninstallCommand $alternate).IsMsi $false 'Another discovered suite GUID supported'
$alternate.QuietUninstallString = '"C:\Program Files\Dell\registered.exe" /vendor-quiet'
Assert-Equal (Get-DellUninstallCommand $alternate).Arguments '/vendor-quiet' 'Registered quiet command takes precedence'
foreach ($change in @(
    @{ Name = 'Other Dell App' }, @{ Version = '2.0' }, @{ Version = '4.0' }, @{ Version = '' },
    @{ Publisher = 'Other vendor' }, @{ ProductKey = '{22345678-1234-1234-1234-123456789ABC}' },
    @{ UninstallString = ($myDell.UninstallString + ' /install') },
    @{ UninstallString = $myDell.UninstallString.Replace('-remove', '-repair') },
    @{ UninstallString = $myDell.UninstallString.Replace('MyDell.exe', 'setup.exe') },
    @{ UninstallString = $myDell.UninstallString.Replace(${env:ProgramFiles(x86)}, 'C:\Temp') }
)) {
    $invalid = $myDell.PSObject.Copy()
    foreach ($key in $change.Keys) { $invalid.$key = $change[$key] }
    $rejected = $false
    try { $null = Get-DellUninstallCommand $invalid } catch { $rejected = $true }
    Assert-Equal $rejected $true 'MyDell fallback rejects unrecognized identity or command'
}
function Test-Path { param($LiteralPath, $PathType) return $false }
$rejected = $false
try { $null = Get-DellUninstallCommand $myDell } catch { $rejected = $true }
Assert-Equal $rejected $true 'Missing MyDell executable rejected'
Remove-Item Function:\Test-Path

# Exercise the real package collector with synthetic OS-command responses.
function Get-AppxProvisionedPackage {
    param([switch]$Online, $ErrorAction)
    [pscustomobject]@{ DisplayName = 'DellInc.PartnerPromo'; PackageName = 'DellInc.PartnerPromo_1.0_neutral'; Version = '1.0' }
}
Assert-Equal @(Get-DellInventory -Kind Provisioned)[0].Name 'DellInc.PartnerPromo' 'Provisioned DisplayName mapping'
function Get-AppxPackage {
    param([switch]$AllUsers, $PackageTypeFilter, $ErrorAction)
    foreach ($bundle in @($false, $true)) {
        [pscustomobject]@{ Name = 'DellInc.PartnerPromo'; Version = [version]'1.0'; IsBundle = $bundle; PackageFullName = "promo-$bundle"; Publisher = 'Dell Inc.' }
    }
}
$collected = @(Get-DellInventory -Kind Appx)
Assert-Equal $collected.Count 1 'Bundle/main deduplicated'
Assert-Equal $collected[0].Identity 'promo-True' 'Parent bundle selected'

# Replace inventory and mutation boundaries. No system software is inspected or changed.
function Assert-DellEnvironment { }
function Get-DellInventory { param($Kind = 'All') $script:fixtureInventory | Where-Object { $Kind -eq 'All' -or $_.Kind -eq $Kind } }
function Start-Process {
    param($FilePath, $ArgumentList, [switch]$Wait, [switch]$PassThru, $ErrorAction)
    $script:mutations++
    $script:lastArguments = $ArgumentList
    $script:lastWait = $Wait.IsPresent
    if ($script:throwProcess) { throw 'Synthetic launch failure' }
    if ($script:disappear) {
        if ($script:removeOne) {
            $script:fixtureInventory = @($script:fixtureInventory | Where-Object { $ArgumentList -notlike "*$($_.ProductKey)*" })
        } else { $script:fixtureInventory = @() }
    }
    [pscustomobject]@{ ExitCode = $script:nativeCode }
}
function Remove-AppxPackage {
    param($Package, [switch]$AllUsers, $ErrorAction)
    $script:mutations++
    $script:removedIdentity = $Package
    $script:fixtureInventory = @()
}
function Remove-AppxProvisionedPackage {
    param($PackageName, [switch]$Online, $ErrorAction)
    $script:mutations++
    $script:removedIdentity = $PackageName
    $script:fixtureInventory = @()
}
$script:mutations = 0
$script:nativeCode = 0
$script:throwProcess = $false
$script:disappear = $true
$script:removeOne = $false
$script:fixtureInventory = @(New-Fixture)
$item = $script:fixtureInventory[0]
$outcome = Invoke-DellRemoval $item -WhatIf
Assert-Equal $script:mutations 0 'WhatIf invokes no mutation'
Assert-Equal $outcome.Status 'Skipped' 'WhatIf status'
foreach ($case in @(
    @(0, $true, 'Removed', $false), @(0, $false, 'Failed', $false),
    @(3010, $false, 'PendingReboot', $true), @(3010, $true, 'Removed', $true),
    @(1641, $true, 'Removed', $true), @(1618, $false, 'Busy', $false),
    @(1603, $false, 'Failed', $false), @(1605, $true, 'Removed', $false),
    @(1605, $false, 'Failed', $false), @(1614, $true, 'Removed', $false)
)) {
    $script:nativeCode = $case[0]; $script:disappear = $case[1]; $script:fixtureInventory = @($item)
    $outcome = Invoke-DellRemoval $item -Confirm:$false
    Assert-Equal $outcome.Status $case[2] "MSI outcome $($case[0])"
    Assert-Equal $outcome.RebootRequired $case[3] 'Reboot state'
}
$script:throwProcess = $true
Assert-Equal (Invoke-DellRemoval $item -Confirm:$false).Status 'Failed' 'Launch errors captured'
$script:throwProcess = $false
foreach ($kind in @('Appx', 'Provisioned')) {
    $package = New-Fixture 'DellInc.PartnerPromo' '1.0' $kind
    $script:fixtureInventory = @($package)
    Assert-Equal (Invoke-DellRemoval $package -Confirm:$false).Status 'Removed' 'Package absence verified'
    Assert-Equal $script:removedIdentity $package.Identity 'Correct package identity passed'
}

$Mode = 'Audit'; $MinimumDcuVersionToKeep = [version]'5.5'; $ExcludeName = @()
$script:fixtureInventory = @((New-Fixture 'Dell Command | Update' '5.4'), (New-Fixture 'Dell Command | Update' '5.5'), (New-Fixture))
$results = [Collections.Generic.List[object]]::new()
$before = $script:mutations
Invoke-DellWorkflow -Confirm:$false
Assert-Equal $script:mutations $before 'Audit invokes no mutation'
Assert-Equal @($results | Where-Object Status -eq 'Preserved').Count 1 'New DCU preserved beside old copy'
Assert-Equal @($results | Where-Object Status -eq 'Planned').Count 2 'Old DCU and other Dell app selected'
$Mode = 'Remove'; $results.Clear()
Invoke-DellWorkflow -WhatIf
Assert-Equal $script:mutations $before 'Workflow WhatIf invokes no mutation'
Assert-Equal @($results | Where-Object Status -eq 'Skipped').Count 2 'WhatIf reaches both removal candidates'
$script:fixtureInventory[1].ProductKey = '{22345678-1234-1234-1234-123456789ABC}'
$script:fixtureInventory[2].ProductKey = '{32345678-1234-1234-1234-123456789ABC}'
$script:removeOne = $true; $script:disappear = $true; $script:nativeCode = 0; $results.Clear()
Invoke-DellWorkflow -Confirm:$false
Assert-Equal @($results | Where-Object Status -eq 'Removed').Count 2 'Old DCU removal continues to other Dell software'
Assert-Equal $script:fixtureInventory.Count 1 'New DCU remains installed'
Assert-Equal $script:fixtureInventory[0].Version '5.5' 'Retained version is 5.5'

# All-version keepers never reach an uninstaller even when DCU is absent.
$script:fixtureInventory = @((New-Fixture 'Dell Core Services' ''), (New-Fixture 'Dell Optimizer Core' '1.0'), (New-Fixture 'DellInc.DellOptimizer' 'unknown' 'Appx'))
$results.Clear(); $before = $script:mutations
Invoke-DellWorkflow -Confirm:$false
Assert-Equal $script:mutations $before 'No mutation for Core Services or Optimizer without DCU'
Assert-Equal @($results | Where-Object Status -eq 'Preserved').Count 3 'All keepers recorded as preserved in Remove mode'

function Test-Path { param($LiteralPath, $PathType) return $true }
$script:fixtureInventory = @($myDell); $script:removeOne = $false
$before = $script:mutations
Assert-Equal (Invoke-DellRemoval $myDell -WhatIf).Status 'Skipped' 'MyDell WhatIf supported'
Assert-Equal $script:mutations $before 'MyDell preview executes no process'
$script:nativeCode = 0; $script:disappear = $true
Assert-Equal (Invoke-DellRemoval $myDell -Confirm:$false).Status 'Removed' 'MyDell removal absence verified'
Assert-Equal $script:lastArguments '-remove -runfromtemp /silent /clone_wait' 'Silent MyDell arguments reach process boundary'
Assert-Equal $script:lastWait $true 'Wait for MyDell process completion'
$script:fixtureInventory = @($myDell); $script:disappear = $false
Assert-Equal (Invoke-DellRemoval $myDell -Confirm:$false).Status 'Failed' 'MyDell still present is not a successful removal'
$script:nativeCode = 1603
Assert-Equal (Invoke-DellRemoval $myDell -Confirm:$false).Status 'Failed' 'MyDell native failure retained'
Remove-Item Function:\Test-Path

# An EXE's 3010 is not automatically an MSI reboot-success code.
function Get-DellUninstallCommand { param($Item) [pscustomobject]@{ FilePath = 'mock.exe'; Arguments = ''; IsMsi = $false } }
$script:nativeCode = 3010; $script:disappear = $false
$outcome = Invoke-DellRemoval (New-Fixture) -Confirm:$false
Assert-Equal $outcome.Status 'Failed' 'Nonzero EXE result fails'
Assert-Equal $outcome.RebootRequired $false 'EXE code not interpreted as MSI'
$originalCommand = $definitions | Where-Object Name -eq 'Get-DellUninstallCommand'
. ([scriptblock]::Create($originalCommand.Extent.Text))

# Exercise the complete entry point with substituted boundaries, including finally export.
$source = Get-Content -LiteralPath $path -Raw
foreach ($name in @('Assert-DellEnvironment', 'Get-DellInventory')) {
    $definition = $definitions | Where-Object Name -eq $name
    $replacement = if ($name -eq 'Assert-DellEnvironment') { 'function Assert-DellEnvironment { }' } else {
        'function Get-DellInventory { throw "Synthetic inventory failure" }'
    }
    $source = $source.Replace($definition.Extent.Text, $replacement)
}
$report = Join-Path ([IO.Path]::GetTempPath()) ('dell-cleanup-test-' + [guid]::NewGuid().ToString() + '.json')
try {
    $failed = $false
    try { $null = & ([scriptblock]::Create($source)) -ReportPath $report } catch { $failed = $true }
    Assert-Equal $failed $true 'Fatal inventory failure throws'
    $evidence = @(Get-Content -LiteralPath $report -Raw | ConvertFrom-Json)
    Assert-Equal $evidence[0].Identity 'EXEC.ERROR' 'Failure evidence survives in JSON'
    Assert-Equal $evidence[0].Status 'Failed' 'Failure never reported as empty inventory success'
} finally { if (Test-Path -LiteralPath $report) { Remove-Item -LiteralPath $report } }

$source = $source.Replace('function Get-DellInventory { throw "Synthetic inventory failure" }', 'function Get-DellInventory { New-Fixture }')
$script:nativeCode = 1603
$failed = $false
try { $null = & ([scriptblock]::Create($source)) -Mode Remove -Confirm:$false -FailOnError } catch { $failed = $true }
Assert-Equal $failed $true 'FailOnError throws for an unsuccessful uninstaller'
$before = $script:mutations
$preview = @(& ([scriptblock]::Create($source)) -Mode Remove -WhatIf)
Assert-Equal $script:mutations $before 'Complete script WhatIf invokes no mutation'
Assert-Equal $preview[0].Status 'Skipped' 'Complete script forwards WhatIf'
$audit = @(& ([scriptblock]::Create($source)))
Assert-Equal $script:mutations $before 'Complete script defaults to audit'
Assert-Equal $audit[0].Status 'Planned' 'Default audit reports plan'
Write-Output "PASS: $script:checks synthetic Dell cleanup assertions. No live inventory or uninstall operations."
