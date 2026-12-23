<#
.SYNOPSIS
    Python project build/compilation management functions.

.DESCRIPTION
    Functions to build and compile Python projects using build.py
    with support for virtual environment activation.
#>

<#
.SYNOPSIS
    Plans the build of a Python project without executing it.

.DESCRIPTION
    Runs every validation required to build a project (build.py present, valid
    .venv, folder not excluded) and resolves the command line to run, but does
    not start any process.

    Separating planning from execution lets a caller collect the commands of
    several projects and run them concurrently through Invoke-CommandPool,
    while Invoke-PythonBuild keeps the sequential one-project behaviour.

.PARAMETER FolderPath
    Path to the project folder containing build.py and .venv (required).

.OUTPUTS
    Returns a hashtable with:
    - CanRun: $true if the project can be built
    - Command: command line to pass to 'cmd.exe /c', $null if CanRun is $false
    - Tool: 'uv run' or 'python'
    - Message: reason why the project cannot be built, empty otherwise
    - ProjectPath: resolved path to the project folder

.EXAMPLE
    $plan = Get-PythonBuildCommand -FolderPath "C:\MyProject"
    if ($plan.CanRun) {
        # $plan.Command is ready for cmd.exe
    }
#>
function Get-PythonBuildCommand {
    param (
        [Parameter(Mandatory = $true)]
        [string]$FolderPath
    )

    # Initialize result object.
    # PYTHONIOENCODING: when stdout is redirected to a pipe, Python falls back
    # to the ANSI locale encoding (cp1252) with strict errors, and any character
    # outside that set aborts the build. Attached to a console it would write
    # Unicode natively, so the failure only shows up once output is captured.
    $result = @{
        CanRun      = $false
        Command     = $null
        Tool        = $null
        Message     = ""
        ProjectPath = $null
        Environment = @{ PYTHONIOENCODING = 'utf-8' }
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
        $result.ProjectPath = $resolvedPath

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

        # Step 3: Check if build.py exists
        $buildFile = Get-PythonBuildScriptFile -ProjectFolder $resolvedPath
        if (-not $buildFile) {
            $result.Message = "No build.py file found in project folder"
            Write-Verbose $result.Message
            return $result
        }

        # Step 4: Check if .venv exists and is valid
        $venvPath = Join-Path -Path $resolvedPath -ChildPath ".venv"
        $venvExists = Test-Path -LiteralPath $venvPath -PathType Container

        if (-not $venvExists) {
            $result.Message = "Virtual environment not found at: $venvPath"
            Write-Verbose $result.Message
            return $result
        }

        # Step 5: Check if python.exe exists in venv
        $pythonExe = Join-Path $venvPath "Scripts\python.exe"
        if (-not (Test-Path -LiteralPath $pythonExe)) {
            $result.Message = "python.exe not found in venv: $pythonExe"
            Write-Verbose $result.Message
            return $result
        }

        # Step 6: Build command with venv activation (prefer uv run, fallback to venv python)
        $venvActivateScript = Join-Path $venvPath "Scripts\activate.bat"
        $useUv = Test-UvAvailable

        if ($useUv) {
            $buildCommand = "cd /d `"$resolvedPath`" && call `"$venvActivateScript`" && uv run --no-sync build.py && deactivate"
            $tool = "uv run"
        }
        else {
            $buildCommand = "cd /d `"$resolvedPath`" && call `"$venvActivateScript`" && `"$pythonExe`" build.py && deactivate"
            $tool = "python"
        }

        $result.CanRun = $true
        $result.Command = $buildCommand
        $result.Tool = $tool
        Write-Verbose "Build planned for: $resolvedPath (tool: $tool)"
        return $result

    }
    catch {
        $result.Message = "Critical error: $($_.Exception.Message)"
        Write-Verbose $result.Message
        return $result
    }
}

<#
.SYNOPSIS
    Builds/compiles a Python project using build.py.

.DESCRIPTION
    Activates the project's virtual environment and runs the build.py script.
    Uses 'uv run --no-sync build.py' if uv is available, otherwise falls back to
    '<venv>\Scripts\python.exe build.py'.
    Validates that the project has a build.py file and a valid .venv folder.

.PARAMETER FolderPath
    Path to the project folder containing build.py and .venv (required).

.PARAMETER Silent
    If specified, runs the build in background without showing console windows.

.OUTPUTS
    Returns a hashtable with:
    - Success: $true if build completed successfully, $false otherwise
    - Message: Descriptive message about the operation
    - ProjectPath: Full path to the project folder
    - BuildOutput: Build output (if available)

.EXAMPLE
    $result = Invoke-PythonBuild -FolderPath "C:\MyProject"
    if ($result.Success) {
        # Project built successfully
    }

.EXAMPLE
    $result = Invoke-PythonBuild -FolderPath "C:\MyProject" -Silent
    Builds project in background without showing console windows
#>
function Invoke-PythonBuild {
    param (
        [Parameter(Mandatory = $true)]
        [string]$FolderPath,

        [Parameter(Mandatory = $false)]
        [switch]$Silent
    )

    # Initialize result object
    $result = @{
        Success     = $false
        Message     = ""
        ProjectPath = $null
        BuildOutput = $null
    }

    # Steps 1 to 6: validations and command resolution.
    $plan = Get-PythonBuildCommand -FolderPath $FolderPath
    $result.ProjectPath = $plan.ProjectPath
    if (-not $plan.CanRun) {
        $result.Message = $plan.Message
        Write-Verbose $result.Message
        return $result
    }
    $resolvedPath = $plan.ProjectPath
    $buildCommand = $plan.Command

    try {
        Write-Verbose "Building project in: $resolvedPath (tool: $($plan.Tool))"

        # Step 7: Execute build
        try {
            # Create new CMD process for build
            $processInfo = New-Object System.Diagnostics.ProcessStartInfo
            $processInfo.FileName = "cmd.exe"
            $processInfo.Arguments = "/c $buildCommand"
            $processInfo.WorkingDirectory = $resolvedPath

            if ($Silent) {
                # Silent mode: hide window and redirect output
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
                # Normal mode: show console window (separate popup)
                $processInfo.UseShellExecute = $true
                $processInfo.WindowStyle = [System.Diagnostics.ProcessWindowStyle]::Normal
            }

            $process = [System.Diagnostics.Process]::Start($processInfo)

            $output = ""
            $errorMessage = ""
            if ($processInfo.RedirectStandardOutput) {
                # Read output streams BEFORE WaitForExit to avoid buffer deadlock
                # Use async reading to prevent blocking
                $outputTask = $process.StandardOutput.ReadToEndAsync()
                $errorTask = $process.StandardError.ReadToEndAsync()
                $process.WaitForExit()
                # Get the captured output
                $output = $outputTask.Result
                $errorMessage = $errorTask.Result
            }
            else {
                $process.WaitForExit()
            }

            # Check if build was successful
            if ($process.ExitCode -ne 0) {
                # Capture error details (PowerShell 5.1 compatible)
                $errorMsg = ""
                if ($errorMessage) {
                    # Filter out empty lines and get meaningful error lines
                    $errorLines = $errorMessage.Split("`n") | Where-Object { $_.Trim() -ne "" } | Select-Object -Last 5
                    $errorMsg = ($errorLines -join " | ").Trim()
                }
                elseif ($output) {
                    # Filter out empty lines and get meaningful output lines
                    $outputLines = $output.Split("`n") | Where-Object { $_.Trim() -ne "" } | Select-Object -Last 5
                    $errorMsg = ($outputLines -join " | ").Trim()
                }
                else {
                    $errorMsg = "Unknown error"
                }

                # Truncate if too long
                if ($errorMsg.Length -gt 300) {
                    $errorMsg = $errorMsg.Substring(0, 297) + "..."
                }

                $result.Message = "Build failed (exit code: $($process.ExitCode)). Details: $errorMsg"
                $result.BuildOutput = $output + "`n" + $errorMessage
                Write-Verbose $result.Message
                return $result
            }

            # Success
            $result.Success = $true
            $result.Message = "Project built successfully"
            $result.BuildOutput = $output

            Write-Verbose "Build completed successfully for: $resolvedPath"
            return $result

        }
        catch {
            $result.Message = "Error during build execution: $($_.Exception.Message)"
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
    Tests if a project is ready for building/compilation.

.DESCRIPTION
    Checks if a folder has all requirements for Python build:
    - build.py file exists
    - .venv folder exists with python.exe

.PARAMETER FolderPath
    Path to the project folder to test (required).

.OUTPUTS
    Returns a hashtable with:
    - CanBuild: $true if project can be built
    - HasBuildScript: $true if build.py exists
    - HasVenv: $true if .venv exists
    - HasPython: $true if python.exe exists in venv
    - BuildFile: Path to build.py if exists

.EXAMPLE
    $status = Test-PythonBuildStatus -FolderPath "C:\MyProject"
    if ($status.CanBuild) {
        # Ready to build
    }
#>
function Test-PythonBuildStatus {
    param (
        [Parameter(Mandatory = $true)]
        [string]$FolderPath
    )

    $status = @{
        CanBuild       = $false
        HasBuildScript = $false
        HasVenv        = $false
        HasPython      = $false
        BuildFile      = $null
    }

    try {
        # Validate folder exists
        if (-not (Test-Path -LiteralPath $FolderPath -PathType Container)) {
            return $status
        }

        $resolvedPath = (Resolve-Path -LiteralPath $FolderPath).Path

        # Check for build.py
        $buildFile = Get-PythonBuildScriptFile -ProjectFolder $resolvedPath
        if ($buildFile) {
            $status.HasBuildScript = $true
            $status.BuildFile = $buildFile.Path
        }

        # Check for .venv
        $venvPath = Join-Path -Path $resolvedPath -ChildPath ".venv"
        if (Test-Path -LiteralPath $venvPath -PathType Container) {
            $status.HasVenv = $true

            # Check for python.exe
            $pythonExe = Join-Path $venvPath "Scripts\python.exe"
            if (Test-Path -LiteralPath $pythonExe -PathType Leaf) {
                $status.HasPython = $true
            }
        }

        # Determine if project can be built
        $status.CanBuild = $status.HasBuildScript -and $status.HasVenv -and $status.HasPython

        return $status
    }
    catch {
        Write-Verbose "Error checking build status: $($_.Exception.Message)"
        return $status
    }
}

<#
.SYNOPSIS
    Gets build information for a Python project.

.DESCRIPTION
    Returns detailed information about a project's build configuration
    including paths to build.py and build output folder.

.PARAMETER FolderPath
    Path to the project folder (required).

.OUTPUTS
    Returns a hashtable with build information or $null if not a buildable project.

.EXAMPLE
    $buildInfo = Get-PythonBuildInfo -FolderPath "C:\MyProject"
    if ($buildInfo) {
        $buildInfo.BuildFile
    }
#>
function Get-PythonBuildInfo {
    param (
        [Parameter(Mandatory = $true)]
        [string]$FolderPath
    )

    try {
        if (-not (Test-Path -LiteralPath $FolderPath -PathType Container)) {
            return $null
        }

        $resolvedPath = (Resolve-Path -LiteralPath $FolderPath).Path

        # Check for build.py
        $buildFile = Get-PythonBuildScriptFile -ProjectFolder $resolvedPath
        if (-not $buildFile) {
            return $null
        }

        $venvPath = Join-Path -Path $resolvedPath -ChildPath ".venv"
        $buildPath = Join-Path -Path $resolvedPath -ChildPath "build"

        $info = @{
            ProjectPath      = $resolvedPath
            BuildFile        = $buildFile.Path
            VenvPath         = $venvPath
            BuildOutputPath  = $buildPath
            HasVenv          = Test-Path -LiteralPath $venvPath -PathType Container
            HasBuildOutput   = Test-Path -LiteralPath $buildPath -PathType Container
            PythonExecutable = Join-Path $venvPath "Scripts\python.exe"
        }

        return $info
    }
    catch {
        Write-Verbose "Error getting build info: $($_.Exception.Message)"
        return $null
    }
}
