<#
    Pester 5 suite for PS-Python-Utilities, non-interactive.

    The Python functions start no process here: each case stops at a validation,
    or covers planning (Get-Python*Command). The availability of uv and python
    is simulated (Mock), so the runner needs neither. Only Invoke-CommandPool
    starts real processes, trivial cmd.exe commands.

    The module targets Windows only. Elsewhere, the cases that depend on cmd.exe
    or .venv\Scripts are skipped: a green run on Linux only covers import,
    detection and validations.

        Invoke-Pester -Path ./tests -Output Detailed
#>

#Requires -Version 5.1

BeforeDiscovery {
    $script:OnWindows = $PSVersionTable.PSEdition -eq 'Desktop' -or $IsWindows
    $script:Exports = @(
        'Get-PythonProjectFile', 'Get-RequirementsFile', 'Get-PythonBuildScriptFile',
        'Test-ValidVirtualEnvironment',
        'Test-PythonProjectStatus', 'Get-VirtualEnvironmentInfo',
        'New-PythonVirtualEnvironment', 'Get-PythonUpdateCommand',
        'Update-PythonVirtualEnvironment',
        'Test-PythonBuildStatus', 'Get-PythonBuildInfo', 'Get-PythonBuildCommand',
        'Invoke-PythonBuild', 'Invoke-CommandPool',
        'Test-PythonAvailable', 'Test-UvAvailable', 'Get-DefaultExcludedFolders',
        'Test-ShouldExcludeFolder'
    ) | ForEach-Object { @{ Name = $_ } }
}

BeforeAll {
    $script:Root = Split-Path -Parent $PSScriptRoot
    $script:Manifest = Join-Path $script:Root 'PS-Python-Utilities/PS-Python-Utilities.psd1'
    Import-Module $script:Manifest -Force

    $script:Missing = 'C:\__ps_python_utilities_nope__'

    # Complete project: build.py, requirements.txt and a fake .venv.
    function New-FakeProject {
        param([string]$Name, [switch]$UvLock)

        $path = Join-Path $TestDrive $Name
        New-Item -ItemType Directory -Path (Join-Path $path '.venv\Scripts') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $path '.venv\Scripts\python.exe') -Value ''
        Set-Content -LiteralPath (Join-Path $path 'build.py') -Value 'print(1)'
        if ($UvLock) { Set-Content -LiteralPath (Join-Path $path 'uv.lock') -Value '' }
        else { Set-Content -LiteralPath (Join-Path $path 'requirements.txt') -Value 'requests' }
        return $path
    }
}

AfterAll {
    Remove-Module PS-Python-Utilities -Force -ErrorAction SilentlyContinue
}

Describe 'Manifest' {
    It 'is valid and targets 5.1 Desktop and Core' {
        $m = Test-ModuleManifest -Path $script:Manifest -ErrorAction Stop
        $m.PowerShellVersion | Should -Be ([version]'5.1')
        $m.CompatiblePSEditions | Should -Be @('Desktop', 'Core')
        $m.LicenseUri | Should -Not -BeNullOrEmpty
        $m.ProjectUri | Should -Not -BeNullOrEmpty
    }
}

Describe 'Module import' {
    It 'exports <Name>' -TestCases $script:Exports {
        Get-Command -Module PS-Python-Utilities -Name $Name -ErrorAction SilentlyContinue |
            Should -Not -BeNullOrEmpty
    }

    It 'keeps the internal pool functions private' {
        $declared = (Import-PowerShellDataFile -LiteralPath $script:Manifest).FunctionsToExport
        (Get-Module PS-Python-Utilities).ExportedFunctions.Count | Should -Be $declared.Count
        Get-Command -Module PS-Python-Utilities -Name 'New-VisibleCommandScript' -ErrorAction SilentlyContinue |
            Should -BeNullOrEmpty
    }
}

Describe 'Project detection' {
    It 'Get-RequirementsFile prefers uv.lock over requirements.txt' {
        $path = Join-Path $TestDrive 'both'
        New-Item -ItemType Directory -Path $path -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $path 'uv.lock') -Value ''
        Set-Content -LiteralPath (Join-Path $path 'requirements.txt') -Value ''
        Split-Path -Leaf (Get-RequirementsFile -ProjectFolder $path) | Should -Be 'uv.lock'
    }

    It 'Get-PythonProjectFile prefers pyproject.toml' {
        $path = Join-Path $TestDrive 'pyproject'
        New-Item -ItemType Directory -Path $path -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $path 'pyproject.toml') -Value ''
        Set-Content -LiteralPath (Join-Path $path 'uv.lock') -Value ''
        (Get-PythonProjectFile -ProjectFolder $path).Type | Should -Be 'pyproject.toml'
    }

    It 'returns $null for an empty folder' {
        $path = Join-Path $TestDrive 'empty-detect'
        New-Item -ItemType Directory -Path $path -Force | Out-Null
        Get-RequirementsFile -ProjectFolder $path | Should -BeNullOrEmpty
        Get-PythonProjectFile -ProjectFolder $path | Should -BeNullOrEmpty
        Get-PythonBuildScriptFile -ProjectFolder $path | Should -BeNullOrEmpty
        Test-ValidVirtualEnvironment -ProjectFolder $path | Should -BeFalse
    }

    It 'recognizes build.py and a complete .venv' {
        $path = New-FakeProject -Name 'detect-full'
        (Get-PythonBuildScriptFile -ProjectFolder $path).Type | Should -Be 'build.py'
        Test-ValidVirtualEnvironment -ProjectFolder $path | Should -BeTrue
    }

    It 'Get-VirtualEnvironmentInfo and Get-PythonBuildInfo describe the project' -Skip:(-not $script:OnWindows) {
        $path = New-FakeProject -Name 'detect-info'
        (Get-VirtualEnvironmentInfo -FolderPath $path).PythonExecutable | Should -Match '\\Scripts\\python\.exe$'
        (Get-PythonBuildInfo -FolderPath $path).HasVenv | Should -BeTrue
        Get-VirtualEnvironmentInfo -FolderPath $script:Missing | Should -BeNullOrEmpty
        Get-PythonBuildInfo -FolderPath $script:Missing | Should -BeNullOrEmpty
    }
}

Describe 'Special paths' {
    BeforeAll {
        Mock -ModuleName PS-Python-Utilities Test-UvAvailable { $true }
    }

    It 'treats brackets as literal characters' {
        $path = New-FakeProject -Name 'project [x]'
        Set-Content -LiteralPath (Join-Path $path 'pyproject.toml') -Value ''

        (Get-PythonProjectFile -ProjectFolder $path).Type | Should -Be 'pyproject.toml'
        Get-RequirementsFile -ProjectFolder $path | Should -Not -BeNullOrEmpty
        Test-ValidVirtualEnvironment -ProjectFolder $path | Should -BeTrue
        (Test-PythonProjectStatus -FolderPath $path).VenvExists | Should -BeTrue
        (Test-PythonBuildStatus -FolderPath $path).CanBuild | Should -BeTrue
        (Get-VirtualEnvironmentInfo -FolderPath $path).Exists | Should -BeTrue
        (Get-PythonBuildInfo -FolderPath $path).HasVenv | Should -BeTrue
        (New-PythonVirtualEnvironment -FolderPath $path -Silent).Tool | Should -Be 'existing'
        (Get-PythonBuildCommand -FolderPath $path).CanRun | Should -BeTrue
        (Get-PythonUpdateCommand -FolderPath $path).CanRun | Should -BeTrue
    }

    It 'rejects a path that cmd.exe would expand' {
        $path = New-FakeProject -Name 'project %TEMP%'
        foreach ($result in @(
                (New-PythonVirtualEnvironment -FolderPath $path -Silent),
                (Get-PythonBuildCommand -FolderPath $path),
                (Get-PythonUpdateCommand -FolderPath $path)
            )) {
            $result.Message | Should -Match 'cmd\.exe would expand'
        }
    }

    It 'accepts a lone %' {
        (Get-PythonBuildCommand -FolderPath (New-FakeProject -Name 'project 100%')).CanRun | Should -BeTrue
    }
}

Describe 'Exclusion list' {
    It 'Test-ShouldExcludeFolder accepts wildcards' {
        Test-ShouldExcludeFolder -FolderName 'pkg.egg-info' -ExclusionList (Get-DefaultExcludedFolders) | Should -BeTrue
        Test-ShouldExcludeFolder -FolderName 'my-project' -ExclusionList (Get-DefaultExcludedFolders) | Should -BeFalse
    }

    It 'New-PythonVirtualEnvironment -ExclusionList replaces the default list' {
        $path = Join-Path $TestDrive 'house'
        New-Item -ItemType Directory -Path $path -Force | Out-Null
        $result = New-PythonVirtualEnvironment -FolderPath $path -Silent -ExclusionList @('hous*')
        $result.Success | Should -BeFalse
        $result.Message | Should -Match 'exclusion'
    }

    It 'an empty list disables the exclusions' {
        Test-ShouldExcludeFolder -FolderName 'build' -ExclusionList @() | Should -BeFalse
        $path = New-FakeProject -Name 'build'
        (New-PythonVirtualEnvironment -FolderPath $path -Silent -ExclusionList @()).Success | Should -BeTrue
    }
}

Describe 'Statuses' {
    It 'Test-PythonProjectStatus describes a complete project' {
        $status = Test-PythonProjectStatus -FolderPath (New-FakeProject -Name 'status')
        $status.HasProjectFile | Should -BeTrue
        $status.ProjectFileType | Should -Be 'requirements.txt'
        $status.VenvExists | Should -BeTrue
    }

    It 'Test-PythonBuildStatus describes a complete project' {
        $status = Test-PythonBuildStatus -FolderPath (New-FakeProject -Name 'build-status')
        $status.CanBuild | Should -BeTrue
        $status.BuildFile | Should -Match 'build\.py$'
    }

    It 'statuses do not throw on a nonexistent folder' {
        (Test-PythonProjectStatus -FolderPath $script:Missing).HasProjectFile | Should -BeFalse
        (Test-PythonBuildStatus -FolderPath $script:Missing).CanBuild | Should -BeFalse
    }
}

Describe 'Failures without execution' {
    BeforeAll {
        $script:Empty = Join-Path $TestDrive 'empty'
        New-Item -ItemType Directory -Path $script:Empty -Force | Out-Null
        $script:NoVenv = Join-Path $TestDrive 'novenv'
        New-Item -ItemType Directory -Path $script:NoVenv -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $script:NoVenv 'requirements.txt') -Value 'x'
    }

    It '<Label> fails with a Message' -TestCases @(
        @{ Label = 'New-PythonVirtualEnvironment (missing folder)'; Call = { New-PythonVirtualEnvironment -FolderPath $script:Missing -Silent } }
        @{ Label = 'New-PythonVirtualEnvironment (no project)'; Call = { New-PythonVirtualEnvironment -FolderPath $script:Empty -Silent } }
        @{ Label = 'Update-PythonVirtualEnvironment (missing folder)'; Call = { Update-PythonVirtualEnvironment -FolderPath $script:Missing -Silent } }
        @{ Label = 'Update-PythonVirtualEnvironment (no project)'; Call = { Update-PythonVirtualEnvironment -FolderPath $script:Empty -Silent } }
        @{ Label = 'Update-PythonVirtualEnvironment (no .venv)'; Call = { Update-PythonVirtualEnvironment -FolderPath $script:NoVenv -Silent } }
        @{ Label = 'Invoke-PythonBuild (missing folder)'; Call = { Invoke-PythonBuild -FolderPath $script:Missing -Silent } }
        @{ Label = 'Invoke-PythonBuild (no build.py)'; Call = { Invoke-PythonBuild -FolderPath $script:Empty -Silent } }
    ) {
        $result = & $Call
        $result.Success | Should -BeFalse
        $result.Message | Should -Not -BeNullOrEmpty
    }

    It 'rejects a folder from the exclusion list' {
        $path = New-FakeProject -Name 'node_modules'
        $plan = Get-PythonBuildCommand -FolderPath $path
        $plan.CanRun | Should -BeFalse
        $plan.Message | Should -Match 'exclusion'
    }
}

Describe 'Planning' -Skip:(-not $script:OnWindows) {
    Context 'uv available' {
        BeforeAll {
            Mock -ModuleName PS-Python-Utilities Test-UvAvailable { $true }
            Mock -ModuleName PS-Python-Utilities Test-PythonAvailable { $true }
        }

        It 'Get-PythonBuildCommand uses uv run' {
            $plan = Get-PythonBuildCommand -FolderPath (New-FakeProject -Name 'plan-uv')
            $plan.CanRun | Should -BeTrue
            $plan.Tool | Should -Be 'uv run'
            $plan.Command | Should -Match 'uv run --no-sync build\.py'
        }

        It 'Get-PythonUpdateCommand syncs a uv.lock' {
            $plan = Get-PythonUpdateCommand -FolderPath (New-FakeProject -Name 'plan-lock' -UvLock)
            $plan.CanRun | Should -BeTrue
            $plan.Tool | Should -Be 'uv sync'
            $plan.RequirementsFileName | Should -Be 'uv.lock'
        }

        It 'Get-PythonUpdateCommand -UpgradePackage targets each package' {
            $plan = Get-PythonUpdateCommand -FolderPath (New-FakeProject -Name 'plan-pkg' -UvLock) -UpgradePackage 'a; b'
            $plan.Command | Should -Match '--upgrade-package "a" --upgrade-package "b"'
        }

        It 'Get-PythonUpdateCommand rejects an -UpgradePackage without a package name' {
            $plan = Get-PythonUpdateCommand -FolderPath (New-FakeProject -Name 'plan-nopkg' -UvLock) -UpgradePackage ' ; '
            $plan.CanRun | Should -BeFalse
            $plan.Message | Should -Match 'no package name'
        }

        It 'plans enforce PYTHONIOENCODING=utf-8' {
            $path = New-FakeProject -Name 'plan-enc'
            foreach ($plan in @((Get-PythonBuildCommand -FolderPath $path), (Get-PythonUpdateCommand -FolderPath $path))) {
                $plan.Environment['PYTHONIOENCODING'] | Should -Be 'utf-8'
            }
        }

        It 'planning builds nothing' {
            $path = New-FakeProject -Name 'plan-noop'
            $null = Get-PythonBuildCommand -FolderPath $path
            Test-Path -LiteralPath (Join-Path $path 'dist') | Should -BeFalse
        }
    }

    Context 'uv missing' {
        BeforeAll {
            Mock -ModuleName PS-Python-Utilities Test-UvAvailable { $false }
            Mock -ModuleName PS-Python-Utilities Test-PythonAvailable { $true }
        }

        It 'Get-PythonBuildCommand falls back to the .venv python' {
            $plan = Get-PythonBuildCommand -FolderPath (New-FakeProject -Name 'plan-py')
            $plan.Tool | Should -Be 'python'
        }

        It 'Get-PythonUpdateCommand falls back to pip' {
            $plan = Get-PythonUpdateCommand -FolderPath (New-FakeProject -Name 'plan-pip')
            $plan.Tool | Should -Be 'pip'
        }

        It 'Get-PythonUpdateCommand rejects a uv.lock without uv' {
            $plan = Get-PythonUpdateCommand -FolderPath (New-FakeProject -Name 'plan-nouv' -UvLock)
            $plan.CanRun | Should -BeFalse
            $plan.Message | Should -Match 'uv'
        }
    }
}

Describe 'Invoke-CommandPool' -Skip:(-not $script:OnWindows) {
    It 'an empty list returns nothing' {
        @(Invoke-CommandPool -Jobs @() -MaxConcurrency 2).Count | Should -Be 0
    }

    It 'distinguishes success from failure, with the exit code and stderr' {
        $jobs = @(
            @{ Name = 'ok'; Command = 'exit /b 0' }
            @{ Name = 'ko'; Command = 'echo BOOM 1>&2 & exit /b 3' }
        )
        $r = @(Invoke-CommandPool -Jobs $jobs -MaxConcurrency 2)
        ($r | Where-Object Name -EQ 'ok').Success | Should -BeTrue
        $ko = $r | Where-Object Name -EQ 'ko'
        $ko.Success | Should -BeFalse
        $ko.ExitCode | Should -Be 3
        $ko.Message | Should -Match 'BOOM'
    }

    It 'returns the results in input order' {
        # The first job finishes last.
        $jobs = @(
            @{ Name = 'a'; Command = 'ping -n 3 127.0.0.1 >nul' }
            @{ Name = 'b'; Command = 'exit /b 0' }
            @{ Name = 'c'; Command = 'exit /b 0' }
        )
        (@(Invoke-CommandPool -Jobs $jobs -MaxConcurrency 3) | ForEach-Object { $_.Name }) -join ',' |
            Should -Be 'a,b,c'
    }

    It 'respects the concurrency cap' {
        $jobs = @(1..6 | ForEach-Object { @{ Name = "j$_"; Command = 'ping -n 3 127.0.0.1 >nul' } })
        $r = @(Invoke-CommandPool -Jobs $jobs -MaxConcurrency 2)
        # Without this check, six instant failures would give an overlap of 1
        # and the test would pass vacuously.
        @($r | Where-Object { -not $_.Success }).Count | Should -Be 0
        # Active jobs at each start. Counting the intervals that touch a job's
        # own overestimates: a long job overlaps its predecessor and then its
        # successor, which never run together.
        $max = 0
        foreach ($x in $r) {
            $n = @($r | Where-Object { $_.StartTime -le $x.StartTime -and $_.EndTime -gt $x.StartTime }).Count
            if ($n -gt $max) { $max = $n }
        }
        $max | Should -Be 2
    }

    It 'calls OnCompleted once per job' {
        $jobs = @(1..4 | ForEach-Object { @{ Name = "j$_"; Command = 'exit /b 0' } })
        $seen = New-Object 'System.Collections.Generic.List[string]'
        $null = Invoke-CommandPool -Jobs $jobs -MaxConcurrency 2 -OnCompleted { param($res) $seen.Add($res.Name) }
        $seen.Count | Should -Be 4
    }

    It 'calls OnProgress before the first completion' {
        $states = New-Object 'System.Collections.Generic.List[object]'
        $jobs = @(
            @{ Name = 'slow'; Command = 'ping -n 3 127.0.0.1 >nul' }
            @{ Name = 'waiting'; Command = 'exit /b 0' }
        )
        $r = @(Invoke-CommandPool -Jobs $jobs -MaxConcurrency 1 -OnProgress { param($state) $states.Add($state) })
        @($r | Where-Object { -not $_.Success }).Count | Should -Be 0
        $early = @($states | Where-Object { $_.Completed -eq 0 -and $_.Running.Count -eq 1 -and $_.Pending -eq 1 })
        $early.Count | Should -BeGreaterOrEqual 2
        $early[0].Running[0].Name | Should -Be 'slow'
        $early[-1].Running[0].Duration | Should -BeGreaterThan $early[0].Running[0].Duration
    }

    It 'honors WorkingDirectory' {
        $path = Join-Path $TestDrive 'pool-wd'
        New-Item -ItemType Directory -Path $path -Force | Out-Null
        $r = @(Invoke-CommandPool -Jobs @(@{ Name = 'cd'; Command = 'cd'; WorkingDirectory = $path }) -MaxConcurrency 1)
        $r[0].Output | Should -Match ([regex]::Escape('pool-wd'))
    }

    It 'Environment overrides inherited variables' {
        $saved = $env:PYTHONIOENCODING
        $env:PYTHONIOENCODING = 'cp1252'
        try {
            $job = @{ Name = 'env'; Command = 'echo %PYTHONIOENCODING%'; Environment = @{ PYTHONIOENCODING = 'utf-8' } }
            @(Invoke-CommandPool -Jobs @($job) -MaxConcurrency 1)[0].Output | Should -Match 'utf-8'
        }
        finally { $env:PYTHONIOENCODING = $saved }
    }

    It 'the visible console publishes the code before the pause, and only pauses on failure' -TestCases @(
        @{ Code = 0 }, @{ Code = 3 }
    ) {
        $files = & (Get-Module PS-Python-Utilities) { param($c) New-VisibleCommandScript -Command "exit /b $c" } $Code
        $process = $null
        try {
            $info = New-Object System.Diagnostics.ProcessStartInfo
            $info.FileName = 'cmd.exe'
            $info.Arguments = '/d /c ""{0}""' -f $files.CommandFile
            $info.UseShellExecute = $false
            $info.CreateNoWindow = $true
            $info.RedirectStandardInput = $true
            $info.RedirectStandardOutput = $true
            $info.RedirectStandardError = $true
            $process = [Diagnostics.Process]::Start($info)
            $stdout = $process.StandardOutput.ReadToEndAsync()
            $null = $process.StandardError.ReadToEndAsync()
            if ($Code -ne 0) {
                $watch = [Diagnostics.Stopwatch]::StartNew()
                while (-not [IO.File]::Exists($files.ExitCodeFile) -and $watch.Elapsed.TotalSeconds -lt 5) {
                    Start-Sleep -Milliseconds 20
                }
                [IO.File]::Exists($files.ExitCodeFile) | Should -BeTrue -Because 'the code is published before the acknowledgment'
            }
            # Simulated acknowledgment: no input required.
            if (-not $process.HasExited) {
                $process.StandardInput.WriteLine('x')
                $process.StandardInput.Close()
            }
            $process.WaitForExit(10000) | Should -BeTrue
            $process.ExitCode | Should -Be $Code
            [int](Get-Content -LiteralPath $files.ExitCodeFile -Raw) | Should -Be $Code
            ($stdout.Result -match 'Press any key to close') | Should -Be ($Code -ne 0)
        }
        finally {
            if ($process) {
                if (-not $process.HasExited) { $process.Kill() }
                $process.Dispose()
            }
            Remove-Item -LiteralPath $files.CommandFile, $files.ExitCodeFile -ErrorAction SilentlyContinue
        }
    }
}
