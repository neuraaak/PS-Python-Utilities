<#
.SYNOPSIS
    Project file detection functions.

.DESCRIPTION
    Functions to detect Python project files (requirements.txt, requirements.in, pyproject.toml).
#>

<#
.SYNOPSIS
    Finds the dependency file (uv.lock or requirements.txt) in a project folder.
.DESCRIPTION
    Searches for uv.lock first, then requirements.txt if the first is not found.
    Returns the path to the found file, or $null if neither exists.
#>
function Get-RequirementsFile {
    param (
        [Parameter(Mandatory = $true)]
        [string]$ProjectFolder
    )

    # Priority: uv.lock first, then requirements.txt
    $uvLock = Join-Path -Path $ProjectFolder -ChildPath "uv.lock"
    $requirementsTxt = Join-Path -Path $ProjectFolder -ChildPath "requirements.txt"

    if (Test-Path -LiteralPath $uvLock) {
        return $uvLock
    }
    elseif (Test-Path -LiteralPath $requirementsTxt) {
        return $requirementsTxt
    }
    else {
        return $null
    }
}

<#
.SYNOPSIS
    Detects if a folder contains a Python project configuration.
.DESCRIPTION
    Checks for Python project configuration files (not dependency files).
    Searches for pyproject.toml or uv.lock to identify a Python project.
    Use Get-RequirementsFile separately to find dependency files.
    Returns a hashtable with Path and Type, or $null if none exists.
#>
function Get-PythonProjectFile {
    param (
        [Parameter(Mandatory = $true)]
        [string]$ProjectFolder
    )

    # Priority: pyproject.toml first (standard Python project), then uv.lock (uv-managed project)
    $pyprojectToml = Join-Path -Path $ProjectFolder -ChildPath "pyproject.toml"
    $uvLock = Join-Path -Path $ProjectFolder -ChildPath "uv.lock"

    if (Test-Path -LiteralPath $pyprojectToml) {
        return @{
            Path = $pyprojectToml
            Type = "pyproject.toml"
        }
    }
    elseif (Test-Path -LiteralPath $uvLock) {
        return @{
            Path = $uvLock
            Type = "uv.lock"
        }
    }
    else {
        return $null
    }
}

<#
.SYNOPSIS
    Validates if a virtual environment is properly configured.
.DESCRIPTION
    Checks if a .venv folder exists and contains the essential Python executable.
    Returns $true if the virtual environment is valid, $false otherwise.
#>
function Test-ValidVirtualEnvironment {
    param (
        [Parameter(Mandatory = $true)]
        [string]$ProjectFolder
    )

    $venvPath = Join-Path -Path $ProjectFolder -ChildPath ".venv"
    $pythonExe = Join-Path -Path $venvPath -ChildPath "Scripts\python.exe"

    # Check if .venv exists and contains python.exe
    if ((Test-Path -LiteralPath $venvPath -PathType Container) -and (Test-Path -LiteralPath $pythonExe -PathType Leaf)) {
        return $true
    }

    return $false
}

<#
.SYNOPSIS
    Detects if a folder contains a build.py file for compilation.
.DESCRIPTION
    Checks for the presence of build.py file which is used for building
    Python packages using 'python build.py'.
    Returns a hashtable with Path and Type, or $null if build.py doesn't exist.
#>
function Get-PythonBuildScriptFile {
    param (
        [Parameter(Mandatory = $true)]
        [string]$ProjectFolder
    )

    $buildPy = Join-Path -Path $ProjectFolder -ChildPath "build.py"

    if (Test-Path -LiteralPath $buildPy -PathType Leaf) {
        return @{
            Path = $buildPy
            Type = "build.py"
        }
    }
    else {
        return $null
    }
}
