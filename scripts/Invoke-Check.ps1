<#
.SYNOPSIS
    Lance les contrôles qualité de PS-Python-Utilities, en local comme en CI.

.DESCRIPTION
    Point d'entrée unique : la CI, la publication et les hooks pre-commit
    appellent ce script, pour qu'un contrôle vert en local le soit aussi là-bas.

    - Encoding : BOM UTF-8 sur toutes les sources PowerShell suivies par git.
    - Version  : un seul manifeste, dont la version est décrite dans
      CHANGELOG.md et dans ReleaseNotes.
    - Lint     : PSScriptAnalyzer (échec sur la sévérité Error uniquement).
    - Test     : suite Pester 5.

.PARAMETER Task
    Contrôle à lancer. All (défaut) les enchaîne tous.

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
        $prefix = if ($File) { "$File : " } else { '' }
        Write-Host "  $prefix$Message" -ForegroundColor Red
    }
}

function Assert-DevModule {
    param([string]$Name, [version]$MinimumVersion)

    $found = Get-Module -ListAvailable -Name $Name |
        Where-Object { $_.Version -ge $MinimumVersion }
    if (-not $found) {
        throw "$Name >= $MinimumVersion requis : Install-Module $Name -MinimumVersion $MinimumVersion -Scope CurrentUser -Force -SkipPublisherCheck"
    }
    Import-Module -Name $Name -MinimumVersion $MinimumVersion
}

function Test-SourceEncoding {
    $files = @(git -C $root ls-files '*.ps1' '*.psm1' '*.psd1')
    if ($LASTEXITCODE -ne 0 -or $files.Count -eq 0) {
        throw 'Aucune source PowerShell listée par git.'
    }

    $ok = $true
    foreach ($file in $files) {
        $path = Join-Path -Path $root -ChildPath $file
        # Supprimé de l'arbre de travail mais pas encore de l'index.
        if (-not (Test-Path -LiteralPath $path)) { continue }

        $bytes = [System.IO.File]::ReadAllBytes($path)
        if ($bytes.Length -lt 3 -or $bytes[0] -ne 0xEF -or $bytes[1] -ne 0xBB -or $bytes[2] -ne 0xBF) {
            Write-Failure -Message 'BOM UTF-8 absent' -File $file
            $ok = $false
        }
    }
    return $ok
}

function Test-VersionConsistency {
    $moduleRoot = Join-Path -Path $root -ChildPath $moduleName
    $manifests = @(Get-ChildItem -Path $moduleRoot -Recurse -File -Filter '*.psd1')
    if ($manifests.Count -ne 1) {
        Write-Failure -Message "1 manifeste attendu, $($manifests.Count) trouvé(s)"
        return $false
    }

    $versions = @($manifests |
            ForEach-Object { (Import-PowerShellDataFile -LiteralPath $_.FullName).ModuleVersion } |
            Sort-Object -Unique)
    if ($versions.Count -ne 1) {
        Write-Failure -Message "ModuleVersion divergent entre les manifestes : $($versions -join ', ')"
        return $false
    }

    $version = $versions[0]
    $escaped = [regex]::Escape($version)
    $ok = $true

    $changelog = [System.IO.File]::ReadAllText((Join-Path -Path $root -ChildPath 'CHANGELOG.md'))
    if ($changelog -notmatch "(?m)^## \[$escaped\]") {
        Write-Failure -Message "Section [$version] absente" -File 'CHANGELOG.md'
        $ok = $false
    }

    $rootManifest = Join-Path -Path $moduleRoot -ChildPath "$moduleName.psd1"
    $releaseNotes = (Import-PowerShellDataFile -LiteralPath $rootManifest).PrivateData.PSData.ReleaseNotes
    if ($releaseNotes -notmatch "(?m)^v?$escaped\s*$") {
        Write-Failure -Message "ReleaseNotes ne décrit pas $version" -File "$moduleName/$moduleName.psd1"
        $ok = $false
    }

    Write-Host "  Version : $version"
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
        Write-Failure -Message "$($item.RuleName) ligne $($item.Line) : $($item.Message)" -File $item.ScriptName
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
        Write-Host "  $name : OK" -ForegroundColor Green
    }
    else {
        $failed += $name
    }
}

if ($failed.Count -gt 0) {
    throw "Contrôle(s) en échec : $($failed -join ', ')"
}
