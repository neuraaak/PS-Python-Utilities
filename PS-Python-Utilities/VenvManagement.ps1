<#
.SYNOPSIS
    Virtual environment creation functions.

.DESCRIPTION
    Functions to create and manage Python virtual environments (.venv)
    with support for both uv and standard Python tools.
#>

<#
.SYNOPSIS
    Creates a Python virtual environment for a project folder.

.DESCRIPTION
    Creates a .venv folder in the specified project folder if it doesn't already exist.
    Uses 'uv venv' if available, otherwise falls back to 'python -m venv'.
    Validates that the project has valid Python project files (pyproject.toml, uv.lock, or requirements.txt)
    and that Python is available on the system.

.PARAMETER FolderPath
    Path to the project folder where .venv will be created (required).

.PARAMETER Silent
    If specified, runs the venv creation in background without showing console windows.

.PARAMETER ExclusionList
    Folder names to reject. Defaults to Get-DefaultExcludedFolders when omitted.

.OUTPUTS
    Returns a hashtable with:
    - Success: $true if venv was created or already exists, $false otherwise
    - Message: Descriptive message about the operation
    - VenvPath: Full path to the .venv folder
    - Tool: Tool used (uv or python) or null if failed

.EXAMPLE
    $result = New-PythonVirtualEnvironment -FolderPath "C:\MyProject"
    if ($result.Success) {
        $result.VenvPath
    }

.EXAMPLE
    $result = New-PythonVirtualEnvironment -FolderPath "C:\MyProject"
    $result | ForEach-Object { "$($_.Tool): $($_.Message)" }

.EXAMPLE
    $result = New-PythonVirtualEnvironment -FolderPath "C:\MyProject" -Silent
    Creates venv without showing console windows
#>
function New-PythonVirtualEnvironment {
    param (
        [Parameter(Mandatory = $true)]
        [string]$FolderPath,

        [Parameter(Mandatory = $false)]
        [switch]$Silent,

        [Parameter(Mandatory = $false)]
        [string[]]$ExclusionList
    )

    if (-not $PSBoundParameters.ContainsKey('ExclusionList')) {
        $ExclusionList = Get-DefaultExcludedFolders
    }

    # Initialize result object
    $result = @{
        Success  = $false
        Message  = ""
        VenvPath = $null
        Tool     = $null
    }

    try {
        # Step 1: Validate that FolderPath exists
        if (-not (Test-Path -LiteralPath $FolderPath -PathType Container)) {
            $result.Message = "Folder does not exist: $FolderPath"
            Write-Verbose $result.Message
            return $result
        }

        # Resolve to absolute path
        $resolvedPath = (Resolve-Path -LiteralPath $FolderPath).Path
        $folderName = Split-Path -Leaf $resolvedPath

        # Step 1.5: Check if folder is in exclusion list
        $shouldExclude = Test-ShouldExcludeFolder -FolderName $folderName -ExclusionList $ExclusionList
        if ($shouldExclude) {
            $result.Message = "Folder is in exclusion list: $folderName"
            Write-Verbose $result.Message
            return $result
        }

        if (Test-CmdExpandablePath -Path $resolvedPath) {
            $result.Message = "Path contains a %...% sequence that cmd.exe would expand: $resolvedPath"
            Write-Verbose $result.Message
            return $result
        }

        # Step 2: Check if project has valid Python project file
        $projectFile = Get-PythonProjectFile -ProjectFolder $resolvedPath
        $requirementsFile = Get-RequirementsFile -ProjectFolder $resolvedPath

        if (-not $projectFile -and -not $requirementsFile) {
            $result.Message = "No valid Python project file found (pyproject.toml, uv.lock, or requirements.txt)"
            Write-Verbose $result.Message
            return $result
        }

        # Step 3: Check if .venv already exists
        $venvPath = Join-Path -Path $resolvedPath -ChildPath ".venv"
        $venvExists = Test-Path -LiteralPath $venvPath -PathType Container

        if ($venvExists) {
            $result.Success = $true
            $result.Message = ".venv already exists"
            $result.VenvPath = $venvPath
            $result.Tool = "existing"
            Write-Verbose "Virtual environment already exists at: $venvPath"
            return $result
        }

        # Step 4: Check if uv is available
        $useUv = Test-UvAvailable

        # Step 5: Check if Python is available (needed if uv is not available)
        if (-not $useUv) {
            if (-not (Test-PythonAvailable)) {
                $result.Message = "Neither Python nor uv is available in PATH"
                Write-Verbose $result.Message
                return $result
            }
        }

        # Step 6: Create virtual environment
        try {
            if ($useUv) {
                $venvCommand = "cd /d `"$resolvedPath`" && uv venv `"$venvPath`""
                $tool = "uv"
            }
            else {
                $venvCommand = "cd /d `"$resolvedPath`" && python -m venv `"$venvPath`""
                $tool = "python"
            }

            Write-Verbose "Creating virtual environment with $tool in: $resolvedPath"

            # Create new CMD process for venv creation
            $processInfo = New-Object System.Diagnostics.ProcessStartInfo
            $processInfo.FileName = "cmd.exe"
            $processInfo.Arguments = "/c $venvCommand"

            if ($Silent) {
                # Silent mode: hide window and redirect output
                $processInfo.UseShellExecute = $false
                $processInfo.RedirectStandardOutput = $true
                $processInfo.RedirectStandardError = $true
                $processInfo.CreateNoWindow = $true
                $processInfo.WindowStyle = [System.Diagnostics.ProcessWindowStyle]::Hidden
            }
            else {
                # Normal mode: show console window
                $processInfo.UseShellExecute = $true
                $processInfo.WindowStyle = [System.Diagnostics.ProcessWindowStyle]::Normal
            }

            $process = [System.Diagnostics.Process]::Start($processInfo)

            # Capture output if redirected (use async to avoid buffer deadlock)
            $output = ""
            $errorMessage = ""
            if ($processInfo.RedirectStandardOutput) {
                $outputTask = $process.StandardOutput.ReadToEndAsync()
                $errorTask = $process.StandardError.ReadToEndAsync()
                $process.WaitForExit()
                $output = $outputTask.Result
                $errorMessage = $errorTask.Result
            }
            else {
                $process.WaitForExit()
            }

            # Check if creation was successful
            if ($process.ExitCode -ne 0) {
                # Capture error details (PowerShell 5.1 compatible)
                $errorMsg = ""
                if ($errorMessage) {
                    $errorLines = $errorMessage.Split("`n") | Where-Object { $_.Trim() -ne "" } | Select-Object -Last 5
                    $errorMsg = ($errorLines -join " | ").Trim()
                }
                elseif ($output) {
                    $errorLines = $output.Split("`n") | Where-Object { $_.Trim() -ne "" } | Select-Object -Last 5
                    $errorMsg = ($errorLines -join " | ").Trim()
                }
                else {
                    $errorMsg = "Unknown error"
                }

                # Truncate if too long
                if ($errorMsg.Length -gt 300) {
                    $errorMsg = $errorMsg.Substring(0, 297) + "..."
                }

                $result.Message = "Failed to create virtual environment with $tool (exit code: $($process.ExitCode)). Details: $errorMsg"
                Write-Verbose $result.Message
                return $result
            }

            # Verify venv was created
            if (-not (Test-Path -LiteralPath $venvPath -PathType Container)) {
                $result.Message = "Virtual environment folder was not created despite successful command execution"
                Write-Verbose $result.Message
                return $result
            }

            # Success
            $result.Success = $true
            $result.Message = "Virtual environment created successfully with $tool"
            $result.VenvPath = $venvPath
            $result.Tool = $tool

            Write-Verbose "Virtual environment created successfully at: $venvPath"
            return $result

        }
        catch {
            $result.Message = "Error during virtual environment creation: $($_.Exception.Message)"
            Write-Verbose $result.Message
            return $result
        }

    }
    catch {
        $result.Message = "Critical error: $($_.Exception.Message)"
        Write-Verbose $result.Message
        return $result
    }
}

<#
.SYNOPSIS
    Tests if a folder has a valid Python project and .venv status.

.DESCRIPTION
    Checks if a folder contains a valid Python project file and whether
    a virtual environment already exists.

.PARAMETER FolderPath
    Path to the project folder to test (required).

.OUTPUTS
    Returns a hashtable with:
    - HasProjectFile: $true if a valid project file exists
    - ProjectFileType: Type of project file found (pyproject.toml, uv.lock, requirements.txt)
    - VenvExists: $true if .venv folder exists
    - VenvPath: Full path to .venv folder if it exists

.EXAMPLE
    $status = Test-PythonProjectStatus -FolderPath "C:\MyProject"
    if ($status.HasProjectFile -and -not $status.VenvExists) {
        # Ready to create venv
    }
#>
function Test-PythonProjectStatus {
    param (
        [Parameter(Mandatory = $true)]
        [string]$FolderPath
    )

    $status = @{
        HasProjectFile  = $false
        ProjectFileType = $null
        VenvExists      = $false
        VenvPath        = $null
    }

    try {
        # Validate folder exists
        if (-not (Test-Path -LiteralPath $FolderPath -PathType Container)) {
            return $status
        }

        $resolvedPath = (Resolve-Path -LiteralPath $FolderPath).Path

        # Check for project file
        $projectFile = Get-PythonProjectFile -ProjectFolder $resolvedPath
        $requirementsFile = Get-RequirementsFile -ProjectFolder $resolvedPath

        if ($projectFile) {
            $status.HasProjectFile = $true
            $status.ProjectFileType = $projectFile.Type
        }
        elseif ($requirementsFile) {
            $status.HasProjectFile = $true
            $status.ProjectFileType = Split-Path -Leaf $requirementsFile
        }

        # Check for .venv
        $venvPath = Join-Path -Path $resolvedPath -ChildPath ".venv"
        if (Test-Path -LiteralPath $venvPath -PathType Container) {
            $status.VenvExists = $true
            $status.VenvPath = $venvPath
        }

        return $status
    }
    catch {
        Write-Verbose "Error checking project status: $($_.Exception.Message)"
        return $status
    }
}

<#
.SYNOPSIS
    Gets information about the virtual environment status.

.DESCRIPTION
    Returns detailed information about a project's Python virtual environment
    including activation scripts and Python version if it exists.

.PARAMETER FolderPath
    Path to the project folder (required).

.OUTPUTS
    Returns a hashtable with venv information or $null if no venv exists.

.EXAMPLE
    $venvInfo = Get-VirtualEnvironmentInfo -FolderPath "C:\MyProject"
    if ($venvInfo) {
        $venvInfo.ActivateScript
    }
#>
function Get-VirtualEnvironmentInfo {
    param (
        [Parameter(Mandatory = $true)]
        [string]$FolderPath
    )

    try {
        if (-not (Test-Path -LiteralPath $FolderPath -PathType Container)) {
            return $null
        }

        $resolvedPath = (Resolve-Path -LiteralPath $FolderPath).Path
        $venvPath = Join-Path -Path $resolvedPath -ChildPath ".venv"

        if (-not (Test-Path -LiteralPath $venvPath -PathType Container)) {
            return $null
        }

        $info = @{
            VenvPath         = $venvPath
            ActivateScript   = Join-Path $venvPath "Scripts\activate.bat"
            ActivatePs1      = Join-Path $venvPath "Scripts\Activate.ps1"
            PythonExecutable = Join-Path $venvPath "Scripts\python.exe"
            PipExecutable    = Join-Path $venvPath "Scripts\pip.exe"
            Exists           = $true
        }

        return $info
    }
    catch {
        Write-Verbose "Error getting venv info: $($_.Exception.Message)"
        return $null
    }
}

<#
.SYNOPSIS
    Plans the dependency update of a Python project without executing it.

.DESCRIPTION
    Runs every validation required to update a virtual environment (dependency
    file present, .venv present, matching tool available) and resolves the
    command line to run, but does not start any process.

    Separating planning from execution lets a caller collect the commands of
    several projects and run them concurrently through Invoke-CommandPool,
    while Update-PythonVirtualEnvironment keeps the sequential one-project
    behaviour.

.PARAMETER FolderPath
    Path to the project folder with an existing .venv (required).

.PARAMETER UpgradePackage
    One or more package names (semicolon-separated) to upgrade instead of the
    whole dependency set.

.PARAMETER Upgrade
    If specified, upgrades dependencies to their latest allowed versions.

.OUTPUTS
    Returns a hashtable with:
    - CanRun: $true if the environment can be updated
    - Command: command line to pass to 'cmd.exe /c', $null if CanRun is $false
    - Tool: resolved tool label (uv sync, uv, pip, ...)
    - Message: reason why the project cannot be updated, empty otherwise
    - VenvPath: full path to the .venv folder
    - ProjectPath: resolved path to the project folder
    - RequirementsFileName: name of the dependency file driving the update

.EXAMPLE
    $plan = Get-PythonUpdateCommand -FolderPath "C:\MyProject"
    if ($plan.CanRun) {
        # $plan.Command is ready for cmd.exe
    }
#>
function Get-PythonUpdateCommand {
    param (
        [Parameter(Mandatory = $true)]
        [string]$FolderPath,

        [Parameter(Mandatory = $false)]
        [string]$UpgradePackage,

        [Parameter(Mandatory = $false)]
        [switch]$Upgrade
    )

    # Initialize result object
    # PYTHONIOENCODING: see Get-PythonBuildCommand. Captured output puts Python
    # back on the ANSI locale encoding, which aborts on non-cp1252 characters.
    $result = @{
        CanRun               = $false
        Command              = $null
        Tool                 = $null
        Message              = ""
        VenvPath             = $null
        ProjectPath          = $null
        RequirementsFileName = $null
        Environment          = @{ PYTHONIOENCODING = 'utf-8' }
    }

    try {
        # Step 1: Validate that FolderPath exists
        if (-not (Test-Path -LiteralPath $FolderPath -PathType Container)) {
            $result.Message = "Folder does not exist: $FolderPath"
            Write-Verbose $result.Message
            return $result
        }

        # Resolve to absolute path
        $resolvedPath = (Resolve-Path -LiteralPath $FolderPath).Path
        $folderName = Split-Path -Leaf $resolvedPath

        # Step 2: Check if folder is in exclusion list
        $exclusionList = Get-DefaultExcludedFolders
        $shouldExclude = Test-ShouldExcludeFolder -FolderName $folderName -ExclusionList $exclusionList
        if ($shouldExclude) {
            $result.Message = "Folder is in exclusion list: $folderName"
            Write-Verbose $result.Message
            return $result
        }

        if (Test-CmdExpandablePath -Path $resolvedPath) {
            $result.Message = "Path contains a %...% sequence that cmd.exe would expand: $resolvedPath"
            Write-Verbose $result.Message
            return $result
        }

        # Step 3: Check if dependency file exists
        $requirementsFile = Get-RequirementsFile -ProjectFolder $resolvedPath
        if (-not $requirementsFile) {
            $result.Message = "No dependency file found (uv.lock or requirements.txt)"
            Write-Verbose $result.Message
            return $result
        }
        $requirementsFileName = Split-Path -Leaf $requirementsFile
        $isUvLock = ($requirementsFileName -ieq "uv.lock")

        # Step 4: Check if .venv exists
        $venvPath = Join-Path -Path $resolvedPath -ChildPath ".venv"
        $venvExists = Test-Path -LiteralPath $venvPath -PathType Container

        if (-not $venvExists) {
            $result.Message = "Virtual environment not found at: $venvPath"
            Write-Verbose $result.Message
            return $result
        }

        # Step 5: Resolve tool based on dependency file
        $useUv = Test-UvAvailable

        if ($isUvLock) {
            # uv.lock requires uv (uv sync) - no pip fallback possible
            if (-not $useUv) {
                $result.Message = "uv.lock detected but 'uv' is not available in PATH (required for 'uv sync')"
                Write-Verbose $result.Message
                return $result
            }
        }
        elseif (-not $useUv) {
            # requirements.txt fallback path needs Python/pip
            if (-not (Test-PythonAvailable)) {
                $result.Message = "Neither Python nor uv is available in PATH"
                Write-Verbose $result.Message
                return $result
            }
        }

        # Step 6: Build update command based on file type and available tool
        try {
            $venvActivateScript = Join-Path $venvPath "Scripts\activate.bat"

            if ($UpgradePackage) {
                # One or more packages (semicolon-separated)
                $packageList = @($UpgradePackage -split ';' | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne '' })
                if ($packageList.Count -eq 0) {
                    $result.Message = "UpgradePackage contains no package name: '$UpgradePackage'"
                    Write-Verbose $result.Message
                    return $result
                }

                if ($isUvLock -and $useUv) {
                    # uv.lock: update lockfile for each package, then sync
                    $lockUpgradeArgs = ($packageList | ForEach-Object { "--upgrade-package `"$_`"" }) -join ' '
                    $updateCommand = "cd /d `"$resolvedPath`" && uv lock $lockUpgradeArgs && call `"$venvActivateScript`" && uv sync --locked --all-extras --all-groups && deactivate"
                    $tool = "uv lock --upgrade-package + sync"
                }
                elseif ($useUv) {
                    # requirements.txt + uv: direct pip install --upgrade
                    $upgradeArgs = "--upgrade " + (($packageList | ForEach-Object { "`"$_`"" }) -join ' ')
                    $updateCommand = "cd /d `"$resolvedPath`" && call `"$venvActivateScript`" && uv pip install $upgradeArgs && deactivate"
                    $tool = "uv"
                }
                else {
                    # pip fallback
                    $pipExecutable = Join-Path $venvPath "Scripts\pip.exe"
                    $upgradeArgs = "--upgrade " + (($packageList | ForEach-Object { "`"$_`"" }) -join ' ')
                    $updateCommand = "cd /d `"$resolvedPath`" && call `"$venvActivateScript`" && `"$pipExecutable`" install $upgradeArgs && deactivate"
                    $tool = "pip"
                }
            }
            elseif ($isUvLock) {
                if ($Upgrade) {
                    # Regenerate lockfile with latest versions, then sync
                    $updateCommand = "cd /d `"$resolvedPath`" && uv lock --upgrade && call `"$venvActivateScript`" && uv sync --locked --all-extras --all-groups && deactivate"
                    $tool = "uv lock --upgrade + sync"
                }
                else {
                    # Install from existing lockfile (no version bumps)
                    $updateCommand = "cd /d `"$resolvedPath`" && call `"$venvActivateScript`" && uv sync --locked --all-extras --all-groups && deactivate"
                    $tool = "uv sync"
                }
            }
            elseif ($useUv) {
                $upgradeFlag = if ($Upgrade) { "--upgrade " } else { "" }
                $updateCommand = "cd /d `"$resolvedPath`" && call `"$venvActivateScript`" && uv pip install $($upgradeFlag)-r `"$requirementsFile`" && deactivate"
                $tool = "uv"
            }
            else {
                $pipExecutable = Join-Path $venvPath "Scripts\pip.exe"
                $upgradeFlag = if ($Upgrade) { "--upgrade " } else { "" }
                $updateCommand = "cd /d `"$resolvedPath`" && call `"$venvActivateScript`" && `"$pipExecutable`" install $($upgradeFlag)-r `"$requirementsFile`" && deactivate"
                $tool = "pip"
            }

            $result.CanRun = $true
            $result.Command = $updateCommand
            $result.Tool = $tool
            $result.VenvPath = $venvPath
            $result.ProjectPath = $resolvedPath
            $result.RequirementsFileName = $requirementsFileName
            Write-Verbose "Update planned with $tool in: $resolvedPath"
            return $result

        }
        catch {
            $result.Message = "Error while resolving the update command: $($_.Exception.Message)"
            Write-Verbose $result.Message
            return $result
        }

    }
    catch {
        $result.Message = "Critical error: $($_.Exception.Message)"
        Write-Verbose $result.Message
        return $result
    }
}

<#
.SYNOPSIS
    Updates dependencies in an existing Python virtual environment.

.DESCRIPTION
    Updates the dependencies in an existing .venv folder using uv.lock or requirements.txt.
    Behavior depends on the dependency file and tools available:
      - uv.lock + uv available  -> 'uv sync --locked --all-extras --all-groups'
      - requirements.txt + uv   -> 'uv pip install -r requirements.txt'
      - requirements.txt + pip  -> 'pip install -r requirements.txt'
      - uv.lock + uv missing    -> skipped (uv is required for lock-based sync)
    Validates that the project has a dependency file and a .venv folder exists.

.PARAMETER FolderPath
    Path to the project folder with an existing .venv (required).

.PARAMETER Silent
    If specified, runs the dependency update in background without showing console windows.

.PARAMETER UpgradePackage
    One or more package names (semicolon-separated) to upgrade instead of the
    whole dependency set.

.PARAMETER Upgrade
    If specified, upgrades dependencies to their latest allowed versions.

.OUTPUTS
    Returns a hashtable with:
    - Success: $true if dependencies were updated, $false otherwise
    - Message: Descriptive message about the operation
    - VenvPath: Full path to the .venv folder
    - Tool: Tool used (uv or pip) or null if failed

.EXAMPLE
    $result = Update-PythonVirtualEnvironment -FolderPath "C:\MyProject"
    if ($result.Success) {
        # Dependencies updated successfully
    }

.EXAMPLE
    $result = Update-PythonVirtualEnvironment -FolderPath "C:\MyProject" -Silent
    Updates dependencies in background without showing console windows
#>
function Update-PythonVirtualEnvironment {
    param (
        [Parameter(Mandatory = $true)]
        [string]$FolderPath,

        [Parameter(Mandatory = $false)]
        [switch]$Silent,

        [Parameter(Mandatory = $false)]
        [string]$UpgradePackage,

        [Parameter(Mandatory = $false)]
        [switch]$Upgrade
    )

    # Initialize result object
    $result = @{
        Success  = $false
        Message  = ""
        VenvPath = $null
        Tool     = $null
    }

    # Steps 1 to 6: validations and command resolution.
    $plan = Get-PythonUpdateCommand -FolderPath $FolderPath -UpgradePackage $UpgradePackage -Upgrade:$Upgrade
    if (-not $plan.CanRun) {
        $result.Message = $plan.Message
        Write-Verbose $result.Message
        return $result
    }
    $tool = $plan.Tool
    $venvPath = $plan.VenvPath
    $resolvedPath = $plan.ProjectPath
    $requirementsFileName = $plan.RequirementsFileName
    $updateCommand = $plan.Command

    try {
        try {
            Write-Verbose "Updating dependencies with $tool in: $resolvedPath"

            $processInfo = New-Object System.Diagnostics.ProcessStartInfo
            $processInfo.FileName = "cmd.exe"
            $processInfo.Arguments = "/c $updateCommand"

            if ($Silent) {
                # Silent: capture stdout/stderr for error reporting and log file
                $processInfo.UseShellExecute = $false
                $processInfo.RedirectStandardOutput = $true
                $processInfo.RedirectStandardError = $true
                $processInfo.CreateNoWindow = $true
                $processInfo.WindowStyle = [System.Diagnostics.ProcessWindowStyle]::Hidden
                # Redirecting moves Python off the console and onto the ANSI
                # locale encoding: impose UTF-8 on both ends.
                $processInfo.StandardOutputEncoding = New-Object System.Text.UTF8Encoding($false)
                $processInfo.StandardErrorEncoding = New-Object System.Text.UTF8Encoding($false)
                foreach ($key in $plan.Environment.Keys) {
                    $processInfo.EnvironmentVariables[$key] = $plan.Environment[$key]
                }
            }
            else {
                # Default: visible console window per venv
                $processInfo.UseShellExecute = $true
                $processInfo.WindowStyle = [System.Diagnostics.ProcessWindowStyle]::Normal
            }

            $process = [System.Diagnostics.Process]::Start($processInfo)

            $output = ""
            $errorMessage = ""
            if ($processInfo.RedirectStandardOutput) {
                $outputTask = $process.StandardOutput.ReadToEndAsync()
                $errorTask = $process.StandardError.ReadToEndAsync()
                $process.WaitForExit()
                $output = $outputTask.Result
                $errorMessage = $errorTask.Result
            }
            else {
                $process.WaitForExit()
            }

            # Check if update was successful
            if ($process.ExitCode -ne 0) {
                # Capture error details (PowerShell 5.1 compatible)
                $errorMsg = ""
                if ($errorMessage) {
                    $errorLines = $errorMessage.Split("`n") | Where-Object { $_.Trim() -ne "" } | Select-Object -Last 5
                    $errorMsg = ($errorLines -join " | ").Trim()
                }
                elseif ($output) {
                    $errorLines = $output.Split("`n") | Where-Object { $_.Trim() -ne "" } | Select-Object -Last 5
                    $errorMsg = ($errorLines -join " | ").Trim()
                }
                else {
                    $errorMsg = "Unknown error"
                }

                # Truncate if too long
                if ($errorMsg.Length -gt 300) {
                    $errorMsg = $errorMsg.Substring(0, 297) + "..."
                }

                $result.Message = "Failed to update dependencies with $tool (exit code: $($process.ExitCode)). Details: $errorMsg"
                Write-Verbose $result.Message
                return $result
            }

            # Success
            $result.Success = $true
            $result.Message = if ($UpgradePackage) {
                $packageList = (@($UpgradePackage -split ';' | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne '' })) -join ', '
                "Package(s) '$packageList' upgraded successfully with $tool"
            }
            else {
                "Dependencies updated successfully with $tool from $requirementsFileName"
            }
            $result.VenvPath = $venvPath
            $result.Tool = $tool

            Write-Verbose "Dependencies updated successfully at: $venvPath"
            return $result

        }
        catch {
            $result.Message = "Error during dependency update: $($_.Exception.Message)"
            Write-Verbose $result.Message
            return $result
        }

    }
    catch {
        $result.Message = "Critical error: $($_.Exception.Message)"
        Write-Verbose $result.Message
        return $result
    }
}
