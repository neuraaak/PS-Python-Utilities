<#
.SYNOPSIS
    Tool availability and folder exclusion helpers.

.DESCRIPTION
    Tool detection (python, uv) and the folder exclusion list applied before
    a folder is treated as a Python project.
#>

<#
.SYNOPSIS
    Gets default excluded folders for scanning.
.DESCRIPTION
    Returns the standard list of folders to exclude during recursive scans.
#>
function Get-DefaultExcludedFolders {
    return @(
        # Version Control
        ".cursor",
        ".git",
        ".github",
        ".gitlab",
        ".svn",
        ".hg",

        # Build Outputs
        "build",
        "dist",
        "out",
        "target",
        "bin",
        "obj",

        # Python
        "*.egg-info",
        "*_cache",
        "__pycache__",
        ".pytest_cache",
        ".mypy_cache",
        ".tox",
        ".eggs",
        "htmlcov",
        ".coverage",
        ".venv",
        "venv",
        "env",
        ".env",

        # Node.js
        "node_modules",
        ".npm",
        ".yarn",

        # IDEs
        ".idea",
        ".vscode",
        ".vs",
        ".fleet",

        # OS
        ".DS_Store",
        "Thumbs.db",

        # Temporary
        "tmp",
        "temp",
        "_temp",
        ".tmp"
    )
}

<#
.SYNOPSIS
    Checks if a folder should be excluded from scan.

.DESCRIPTION
    Tests if a folder name matches any pattern in the exclusion list.
    Supports both exact matches and wildcard patterns (e.g., *.egg-info, *_cache).

.PARAMETER FolderName
    The name of the folder to test.

.PARAMETER ExclusionList
    Array of folder names or patterns to match against.

.OUTPUTS
    Returns $true if the folder should be excluded, $false otherwise.

.EXAMPLE
    Test-ShouldExcludeFolder -FolderName "node_modules" -ExclusionList @("node_modules", ".git")
    Returns $true

.EXAMPLE
    Test-ShouldExcludeFolder -FolderName "myproject.egg-info" -ExclusionList @("*.egg-info")
    Returns $true
#>
function Test-ShouldExcludeFolder {
    param (
        [Parameter(Mandatory = $true)]
        [string]$FolderName,

        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [string[]]$ExclusionList
    )

    foreach ($pattern in $ExclusionList) {
        if ($FolderName -like $pattern) {
            return $true
        }
    }

    return $false
}

<#
.SYNOPSIS
    Checks if cmd.exe would expand part of a path as an environment variable.
.DESCRIPTION
    Quotes do not stop %NAME% expansion, and the venv's activate.bat embeds the
    path too: such a path cannot be passed on safely. Internal, not exported.
#>
function Test-CmdExpandablePath {
    param (
        [Parameter(Mandatory = $true)]
        [string]$Path
    )

    return ($Path -match '%[^%]+%')
}

<#
.SYNOPSIS
    Checks if uv is available in the system PATH.
.DESCRIPTION
    Returns $true if uv command is found, $false otherwise.
#>
function Test-UvAvailable {
    try {
        $null = Get-Command -Name "uv" -ErrorAction Stop
        return $true
    }
    catch {
        return $false
    }
}

<#
.SYNOPSIS
    Checks if Python is available in the system PATH.
.DESCRIPTION
    Returns $true if python command is found, $false otherwise.
#>
function Test-PythonAvailable {
    try {
        $null = Get-Command -Name "python" -ErrorAction Stop
        return $true
    }
    catch {
        return $false
    }
}
