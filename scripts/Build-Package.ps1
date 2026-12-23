<#
.SYNOPSIS
    Builds the PS-Python-Utilities NuGet package and verifies that it installs.

.DESCRIPTION
    Produces PS-Python-Utilities.<version>.nupkg, the one published to the
    PowerShell Gallery and attached to the GitHub release. The module folder is
    copied to a temporary directory to add LICENSE, which the MIT license
    requires to be distributed with the code.

    The package is then installed from a disposable local repository, and
    imported by a fresh PowerShell 7 process AND by a fresh Windows PowerShell
    5.1 process: a forgotten file or a missing export shows up here, not after
    an irreversible publication.

    Requires PowerShell 7.4+ and Microsoft.PowerShell.PSResourceGet 1.1.0+:
    these are build tools, not module requirements.

.PARAMETER OutputPath
    Output folder, created if needed. Default: dist/ at the repository root.

.EXAMPLE
    pwsh -NoProfile -File scripts/Build-Package.ps1
#>
#Requires -Version 7.4
[CmdletBinding()]
param(
    [string]$OutputPath = (Join-Path -Path $PSScriptRoot -ChildPath '..' -AdditionalChildPath 'dist')
)

$ErrorActionPreference = 'Stop'
Import-Module -Name Microsoft.PowerShell.PSResourceGet -MinimumVersion 1.1.0

$moduleName = 'PS-Python-Utilities'
$root = Split-Path -Path $PSScriptRoot -Parent
$temp = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath "$moduleName-$([guid]::NewGuid().ToString('N'))"
$stage = Join-Path -Path $temp -ChildPath 'stage' -AdditionalChildPath $moduleName
$feed = Join-Path -Path $temp -ChildPath 'feed'
$saved = Join-Path -Path $temp -ChildPath 'saved'
$repository = "$moduleName-verify-$PID"

New-Item -ItemType Directory -Force -Path $OutputPath, (Split-Path -Path $stage -Parent), $feed, $saved | Out-Null
$OutputPath = (Resolve-Path -LiteralPath $OutputPath).Path

try {
    Copy-Item -LiteralPath (Join-Path -Path $root -ChildPath $moduleName) -Destination $stage -Recurse
    Copy-Item -LiteralPath (Join-Path -Path $root -ChildPath 'LICENSE') -Destination (Join-Path -Path $stage -ChildPath 'LICENSE.txt')

    $manifest = Import-PowerShellDataFile -LiteralPath (Join-Path -Path $stage -ChildPath "$moduleName.psd1")
    $version = $manifest.ModuleVersion
    $package = Join-Path -Path $OutputPath -ChildPath "$moduleName.$version.nupkg"
    if (Test-Path -LiteralPath $package) { Remove-Item -LiteralPath $package }

    Compress-PSResource -Path $stage -DestinationPath $OutputPath
    if (-not (Test-Path -LiteralPath $package)) {
        throw "Expected package not found: $package"
    }

    # Install into a disposable folder: the machine's environment is untouched.
    Copy-Item -LiteralPath $package -Destination $feed
    Register-PSResourceRepository -Name $repository -Uri $feed -Trusted
    Save-PSResource -Name $moduleName -Version $version -Repository $repository -Path $saved -TrustRepository

    $installed = Join-Path -Path $saved -ChildPath $moduleName -AdditionalChildPath $version
    if (-not (Test-Path -LiteralPath (Join-Path -Path $installed -ChildPath 'LICENSE.txt'))) {
        throw 'LICENSE.txt is missing from the package.'
    }

    $installedManifest = Join-Path -Path $installed -ChildPath "$moduleName.psd1"
    $probe = "`$ErrorActionPreference = 'Stop'; Import-Module '$installedManifest'; (Get-Module '$moduleName').ExportedFunctions.Keys"
    # The module targets both engines: the import is verified in each one.
    $engines = [ordered]@{
        'PowerShell 7'           = { & pwsh -NoProfile -NonInteractive -Command $probe }
        'Windows PowerShell 5.1' = { & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -Command $probe }
    }
    foreach ($engine in $engines.Keys) {
        $exported = @(& $engines[$engine])
        if ($LASTEXITCODE -ne 0) {
            throw "Package import failed under ${engine}: $($exported -join [Environment]::NewLine)"
        }

        $missing = @($manifest.FunctionsToExport | Where-Object { $_ -notin $exported })
        if ($missing.Count -gt 0) {
            throw "Functions missing from the package installed under ${engine}: $($missing -join ', ')"
        }
    }

    Write-Host "Package verified ($($manifest.FunctionsToExport.Count) functions): $package"
}
finally {
    if (Get-PSResourceRepository -Name $repository -ErrorAction SilentlyContinue) {
        Unregister-PSResourceRepository -Name $repository
    }
    Remove-Item -LiteralPath $temp -Recurse -Force -ErrorAction SilentlyContinue
}
