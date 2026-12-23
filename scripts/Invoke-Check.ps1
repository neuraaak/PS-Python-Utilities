<#
.SYNOPSIS
    Runs the PS-Python-Utilities quality checks, locally and in CI.

.DESCRIPTION
    Single entry point: CI, publishing and the pre-commit hooks all call this
    script, so that a check that is green locally is green there too.

    - Encoding: UTF-8 BOM on every PowerShell source tracked by git.
    - Version:  a single manifest, whose version is described in CHANGELOG.md
      and in ReleaseNotes.
    - Lint:     PSScriptAnalyzer (fails on Error severity only).
    - Test:     Pester 5 suite.

.PARAMETER Task
    Check to run. All (default) runs every one of them.

.EXAMPLE
    ./scripts/Invoke-Check.ps1

.EXAMPLE
    ./scripts/Invoke-Check.ps1 -Task Lint
#>
#Requires -Version 5.1
[CmdletBinding()]
param(
    [ValidateSet('All', 'Encoding', 'Version', 'Lint', 'Test')]
    [string]$Task = 'All'
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Path $PSScriptRoot -Parent
$moduleName = 'PS-Python-Utilities'

function Write-Failure {
    param([string]$Message, [string]$File)

    if ($env:GITHUB_ACTIONS) {
        $location = if ($File) { " file=$File" } else { '' }
        Write-Host "::error$location::$Message"
    }
    else {
        $prefix = if ($File) { "${File}: " } else { '' }
        Write-Host "  $prefix$Message" -ForegroundColor Red
    }
}

function Assert-DevModule {
    param([string]$Name, [version]$MinimumVersion)

    $found = Get-Module -ListAvailable -Name $Name |
        Where-Object { $_.Version -ge $MinimumVersion }
    if (-not $found) {
        throw "$Name >= $MinimumVersion required: Install-Module $Name -MinimumVersion $MinimumVersion -Scope CurrentUser -Force -SkipPublisherCheck"
    }
    Import-Module -Name $Name -MinimumVersion $MinimumVersion
}

function Test-SourceEncoding {
    $files = @(git -C $root ls-files '*.ps1' '*.psm1' '*.psd1')
    if ($LASTEXITCODE -ne 0 -or $files.Count -eq 0) {
        throw 'No PowerShell source listed by git.'
    }

    $ok = $true
    foreach ($file in $files) {
        $path = Join-Path -Path $root -ChildPath $file
        # Deleted from the working tree but not yet from the index.
        if (-not (Test-Path -LiteralPath $path)) { continue }

        $bytes = [System.IO.File]::ReadAllBytes($path)
        if ($bytes.Length -lt 3 -or $bytes[0] -ne 0xEF -or $bytes[1] -ne 0xBB -or $bytes[2] -ne 0xBF) {
            Write-Failure -Message 'UTF-8 BOM missing' -File $file
            $ok = $false
        }
    }
    return $ok
}

function Test-VersionConsistency {
    $moduleRoot = Join-Path -Path $root -ChildPath $moduleName
    $manifests = @(Get-ChildItem -Path $moduleRoot -Recurse -File -Filter '*.psd1')
    if ($manifests.Count -ne 1) {
        Write-Failure -Message "Expected 1 manifest, found $($manifests.Count)"
        return $false
    }

    $versions = @($manifests |
            ForEach-Object { (Import-PowerShellDataFile -LiteralPath $_.FullName).ModuleVersion } |
            Sort-Object -Unique)
    if ($versions.Count -ne 1) {
        Write-Failure -Message "ModuleVersion differs between manifests: $($versions -join ', ')"
        return $false
    }

    $version = $versions[0]
    $escaped = [regex]::Escape($version)
    $ok = $true

    $changelog = [System.IO.File]::ReadAllText((Join-Path -Path $root -ChildPath 'CHANGELOG.md'))
    if ($changelog -notmatch "(?m)^## \[$escaped\]") {
        Write-Failure -Message "Section [$version] missing" -File 'CHANGELOG.md'
        $ok = $false
    }

    $rootManifest = Join-Path -Path $moduleRoot -ChildPath "$moduleName.psd1"
    $releaseNotes = (Import-PowerShellDataFile -LiteralPath $rootManifest).PrivateData.PSData.ReleaseNotes
    if ($releaseNotes -notmatch "(?m)^v?$escaped\s*$") {
        Write-Failure -Message "ReleaseNotes does not describe $version" -File "$moduleName/$moduleName.psd1"
        $ok = $false
    }

    Write-Host "  Version: $version"
    return $ok
}

function Test-Lint {
    Assert-DevModule -Name 'PSScriptAnalyzer' -MinimumVersion '1.21.0'

    $settings = Join-Path -Path $root -ChildPath 'PSScriptAnalyzerSettings.psd1'
    $results = @(Invoke-ScriptAnalyzer -Path $root -Recurse -Settings $settings)
    if ($results.Count -gt 0) {
        $results |
            Format-Table -AutoSize -Property RuleName, Severity, ScriptName, Line, Message |
            Out-String -Width 4096 |
            Write-Host
    }

    $errors = @($results | Where-Object { "$($_.Severity)" -in 'Error', 'ParseError' })
    foreach ($item in $errors) {
        Write-Failure -Message "$($item.RuleName) line $($item.Line): $($item.Message)" -File $item.ScriptName
    }
    return ($errors.Count -eq 0)
}

function Test-Suite {
    Assert-DevModule -Name 'Pester' -MinimumVersion '5.5.0'

    $config = New-PesterConfiguration
    $config.Run.Path = Join-Path -Path $root -ChildPath 'tests'
    $config.Run.PassThru = $true
    $config.Output.Verbosity = 'Detailed'
    $result = Invoke-Pester -Configuration $config
    return ($result.Result -eq 'Passed')
}

$checks = [ordered]@{
    Encoding = { Test-SourceEncoding }
    Version  = { Test-VersionConsistency }
    Lint     = { Test-Lint }
    Test     = { Test-Suite }
}

$failed = @()
foreach ($name in $checks.Keys) {
    if ($Task -ne 'All' -and $Task -ne $name) { continue }

    Write-Host "== $name"
    if (& $checks[$name]) {
        Write-Host "  ${name}: OK" -ForegroundColor Green
    }
    else {
        $failed += $name
    }
}

if ($failed.Count -gt 0) {
    throw "Failed check(s): $($failed -join ', ')"
}
