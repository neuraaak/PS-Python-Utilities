<#
.SYNOPSIS
    Concurrent execution of cmd.exe commands, with a concurrency cap.

.DESCRIPTION
    The long operations of Python scripts (build, dependency sync) are not
    PowerShell computation: they are external processes that the calling thread
    merely waits for. Starting them in batches and waiting for the collection is
    therefore enough to parallelize them, with no runspace and no job, and the
    code stays identical in PS 5.1 and PS 7.

    Module contract respected: no console output. Progress is rendered by the
    caller through the callbacks, which run in the main thread.
#>

<#
.SYNOPSIS
    Formats the failure reason of a process from its outputs.

.DESCRIPTION
    Keeps the last useful lines of stderr, or of stdout when stderr is empty,
    and truncates the result. Internal function, not exported.
#>
function Format-PooledFailure {
    param(
        [string]$Output,
        [string]$ErrorOutput
    )

    $source = if ($ErrorOutput -and $ErrorOutput.Trim()) { $ErrorOutput } elseif ($Output) { $Output } else { '' }
    if (-not $source.Trim()) { return 'Unknown error' }

    $lines = $source.Split("`n") | Where-Object { $_.Trim() -ne '' } | Select-Object -Last 5
    $message = ($lines -join ' | ').Trim()
    if ($message.Length -gt 300) { $message = $message.Substring(0, 297) + '...' }
    return $message
}

<#
.SYNOPSIS
    Runs cmd.exe commands in parallel, under a concurrency cap.

.DESCRIPTION
    Starts up to -MaxConcurrency simultaneous 'cmd.exe /c <Command>' processes,
    starts another job as soon as a slot frees up, and returns one result per
    job.

    By default, outputs are captured (hidden window). With -ShowWindow, each job
    opens its own console and its outputs are not captured.
    In hidden mode, stdout/stderr are read from the start so that a full buffer
    never blocks a process.

.PARAMETER Jobs
    Jobs to run. Each item exposes:
    - Name             : job label (required)
    - Command          : command line passed to 'cmd.exe /c' (required)
    - WorkingDirectory : working directory of the process (optional)
    - Environment      : environment variables to impose on the child,
                         overriding the inherited ones (optional)

.PARAMETER MaxConcurrency
    Maximum number of simultaneous processes. 1 is equivalent to sequential
    execution. Default: 4.

.PARAMETER PollIntervalMs
    Polling interval for the running processes, in milliseconds. Default: 150.

.PARAMETER OnCompleted
    Callback invoked in the calling thread each time a job completes, with the
    result as its argument. This is the hook for progress and logging, which
    this module does not do itself.

.PARAMETER ShowWindow
    Opens one console per job. Outputs and Environment overrides (meant for
    redirected streams) are not used in this mode.
    On failure, the console waits for a key press before closing; the result is
    passed to the pool and its slot freed before that wait.

.PARAMETER OnProgress
    Periodic callback, also called before the first completion. Receives
    Completed, Pending and Running: list of active jobs (Index, Name, StartTime,
    Duration). Called when the set of jobs changes and about once per second.

.OUTPUTS
    One object per job, in input order (not in completion order):
    - Index, Name, Command : job identification
    - Success              : $true if the exit code is 0
    - ExitCode             : process exit code, $null if it did not start
    - Message              : failure reason, empty on success
    - Output, ErrorOutput  : captured outputs
    - StartTime, EndTime, Duration : execution bounds

.EXAMPLE
    $jobs = @(
        @{ Name = 'project-a'; Command = 'uv sync'; WorkingDirectory = 'C:\Dev\a' }
        @{ Name = 'project-b'; Command = 'uv sync'; WorkingDirectory = 'C:\Dev\b' }
    )
    $r = @(Invoke-CommandPool -Jobs $jobs -MaxConcurrency 2)
#>
function Get-PooledJobValue {
    param(
        [object]$Job,
        [string]$Name
    )

    # The module runs under StrictMode Latest: reading a missing key throws.
    # Jobs come from the caller, and WorkingDirectory is optional in them.
    if ($Job -is [hashtable]) {
        if ($Job.ContainsKey($Name)) { return $Job[$Name] }
        return $null
    }
    if ($Job.PSObject.Properties.Name -contains $Name) { return $Job.$Name }
    return $null
}

function New-VisibleCommandScript {
    param([string]$Command)

    $basePath = Join-Path ([IO.Path]::GetTempPath()) ('pspython-console-' + [guid]::NewGuid().ToString('N'))
    $commandFile = $basePath + '.cmd'
    $exitCodeFile = $basePath + '.exit'
    # The code is published BEFORE the pause: the pool frees the slot without
    # waiting for the window to close. The batch deletes itself once acknowledged.
    $batch = @"
@echo off
chcp 65001 >nul
cmd.exe /d /s /c "$Command"
set "poolExitCode=%errorlevel%"
>"$exitCodeFile" echo %poolExitCode%
if not "%poolExitCode%"=="0" (
    echo.
    echo Project failed ^(code %poolExitCode%^).
    echo Press any key to close...
    pause >nul
)
del "%~f0" & exit %poolExitCode%
"@
    [IO.File]::WriteAllText($commandFile, ($batch -replace '\r?\n', "`r`n"), (New-Object Text.UTF8Encoding($false)))
    return @{ CommandFile = $commandFile; ExitCodeFile = $exitCodeFile }
}

function Invoke-CommandPool {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [object[]]$Jobs,

        [ValidateRange(1, 64)]
        [int]$MaxConcurrency = 4,

        [ValidateRange(10, 5000)]
        [int]$PollIntervalMs = 150,

        [scriptblock]$OnCompleted,

        [switch]$ShowWindow,

        [scriptblock]$OnProgress
    )

    $results = New-Object 'System.Collections.Generic.List[object]'
    $total = $Jobs.Count
    if ($total -eq 0) { return $results }

    $running = New-Object 'System.Collections.Generic.List[object]'
    $next = 0
    $lastProgress = [datetime]::MinValue
    $lastProgressVersion = ''

    # Closes a slot: builds the result, stores it and notifies.
    $close = {
        param($slot, $exitCode, $message, $output, $errorOutput)

        $end = Get-Date
        $res = [pscustomobject]@{
            Index       = $slot.Index
            Name        = $slot.Name
            Command     = $slot.Command
            Success     = ($exitCode -eq 0)
            ExitCode    = $exitCode
            Message     = $message
            Output      = $output
            ErrorOutput = $errorOutput
            StartTime   = $slot.StartTime
            EndTime     = $end
            Duration    = ($end - $slot.StartTime)
        }
        $results.Add($res)
        if ($OnCompleted) { $null = & $OnCompleted $res }
    }

    while ($next -lt $total -or $running.Count -gt 0) {

        # Fill the free slots.
        while ($running.Count -lt $MaxConcurrency -and $next -lt $total) {
            $job = $Jobs[$next]
            $workingDirectory = Get-PooledJobValue -Job $job -Name 'WorkingDirectory'
            $slot = @{
                Index     = $next
                Name      = (Get-PooledJobValue -Job $job -Name 'Name')
                Command   = (Get-PooledJobValue -Job $job -Name 'Command')
                StartTime = Get-Date
            }
            $next++

            try {
                $info = New-Object System.Diagnostics.ProcessStartInfo
                $info.FileName = 'cmd.exe'
                $info.Arguments = "/c $($slot.Command)"
                if ($ShowWindow) {
                    $slot.ConsoleFiles = New-VisibleCommandScript -Command $slot.Command
                    $info.Arguments = '/d /c ""{0}""' -f $slot.ConsoleFiles.CommandFile
                }
                if ($workingDirectory) { $info.WorkingDirectory = $workingDirectory }
                $info.UseShellExecute = [bool]$ShowWindow
                $info.RedirectStandardOutput = -not $ShowWindow
                $info.RedirectStandardError = -not $ShowWindow
                $info.CreateNoWindow = -not $ShowWindow
                $info.WindowStyle = if ($ShowWindow) { [System.Diagnostics.ProcessWindowStyle]::Normal } else { [System.Diagnostics.ProcessWindowStyle]::Hidden }

                # Redirecting changes the child's output encoding: attached to a
                # console, Python writes Unicode natively; on a pipe, it falls
                # back to the ANSI locale (cp1252) with strict errors, and any
                # character outside that set crashes it. The caller therefore
                # imposes its encoding through -Jobs[].Environment, and the
                # streams are read back in the same one.
                if (-not $ShowWindow) {
                    $info.StandardOutputEncoding = New-Object System.Text.UTF8Encoding($false)
                    $info.StandardErrorEncoding = New-Object System.Text.UTF8Encoding($false)
                    $environment = Get-PooledJobValue -Job $job -Name 'Environment'
                    if ($environment) {
                        foreach ($key in $environment.Keys) {
                            $info.EnvironmentVariables[$key] = $environment[$key]
                        }
                    }
                }

                $slot.Process = [System.Diagnostics.Process]::Start($info)
                # Start reading before any wait: a full output buffer blocks the
                # process that writes, and therefore the whole pool.
                if (-not $ShowWindow) {
                    $slot.OutTask = $slot.Process.StandardOutput.ReadToEndAsync()
                    $slot.ErrTask = $slot.Process.StandardError.ReadToEndAsync()
                }
                $running.Add($slot)
            }
            catch {
                if ($ShowWindow -and $slot.ContainsKey('ConsoleFiles')) {
                    Remove-Item -LiteralPath $slot.ConsoleFiles.CommandFile, $slot.ConsoleFiles.ExitCodeFile -ErrorAction SilentlyContinue
                }
                & $close $slot $null "Failed to start process: $($_.Exception.Message)" '' ''
            }
        }

        $now = Get-Date
        $progressVersion = "$next/$($results.Count)"
        if ($OnProgress -and ($progressVersion -ne $lastProgressVersion -or ($now - $lastProgress).TotalSeconds -ge 1)) {
            $active = @(foreach ($slot in $running) {
                    [pscustomobject]@{
                        Index     = $slot.Index
                        Name      = $slot.Name
                        StartTime = $slot.StartTime
                        Duration  = ($now - $slot.StartTime)
                    }
                })
            $null = & $OnProgress ([pscustomobject]@{
                    Completed = $results.Count
                    Pending   = $total - $next
                    Running   = $active
                })
            $lastProgress = $now
            $lastProgressVersion = $progressVersion
        }

        if ($running.Count -eq 0) { continue }

        Start-Sleep -Milliseconds $PollIntervalMs

        # Drain the finished processes. Iterate backwards: items are removed
        # during the iteration.
        for ($i = $running.Count - 1; $i -ge 0; $i--) {
            $slot = $running[$i]
            $code = $null
            if ($ShowWindow -and [IO.File]::Exists($slot.ConsoleFiles.ExitCodeFile)) {
                try {
                    $parsedCode = 0
                    if ([int]::TryParse([IO.File]::ReadAllText($slot.ConsoleFiles.ExitCodeFile).Trim(), [ref]$parsedCode)) {
                        $code = $parsedCode
                    }
                }
                # The batch may still have the file open: retry on the next pass.
                catch { }
            }
            if ($null -eq $code) {
                if (-not $slot.Process.HasExited) { continue }
                $code = $slot.Process.ExitCode
            }
            $running.RemoveAt($i)

            $output = ''
            $errorOutput = ''
            try {
                if (-not $ShowWindow) {
                    $output = $slot.OutTask.Result
                    $errorOutput = $slot.ErrTask.Result
                }
            }
            catch { }

            if ($ShowWindow) {
                Remove-Item -LiteralPath $slot.ConsoleFiles.ExitCodeFile -ErrorAction SilentlyContinue
                if ($slot.Process.HasExited) {
                    Remove-Item -LiteralPath $slot.ConsoleFiles.CommandFile -ErrorAction SilentlyContinue
                }
            }
            $message = if ($code -eq 0) { '' } elseif ($ShowWindow) {
                "Exit code $code. Details in project console; press a key to close it."
            }
            else {
                "Exit code $code. Details: $(Format-PooledFailure -Output $output -ErrorOutput $errorOutput)"
            }
            $slot.Process.Dispose()

            & $close $slot $code $message $output $errorOutput
        }
    }

    # Completion order is not project order: the report must stay readable in
    # the order requested by the caller.
    return ($results | Sort-Object Index)
}
