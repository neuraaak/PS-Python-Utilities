<#
    Suite Pester 5 de PS-Python-Utilities, non interactive.

    Les fonctions Python ne lancent aucun process ici : chaque cas s'arrete sur
    une validation, ou porte sur la planification (Get-Python*Command). La
    disponibilite de uv et de python est simulee (Mock), le runner n'a besoin
    ni de l'un ni de l'autre. Seul Invoke-CommandPool lance de vrais process,
    des commandes cmd.exe triviales.

    Le module ne vise que Windows. Ailleurs, les cas qui dependent de cmd.exe
    ou de .venv\Scripts sont sautes : un passage vert sous Linux ne couvre que
    l'import, la detection et les validations.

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

    # Projet complet : build.py, requirements.txt et un .venv factice.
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

Describe 'Manifeste' {
    It 'est valide et cible 5.1 Desktop et Core' {
        $m = Test-ModuleManifest -Path $script:Manifest -ErrorAction Stop
        $m.PowerShellVersion | Should -Be ([version]'5.1')
        $m.CompatiblePSEditions | Should -Be @('Desktop', 'Core')
        $m.LicenseUri | Should -Not -BeNullOrEmpty
        $m.ProjectUri | Should -Not -BeNullOrEmpty
    }
}

Describe 'Import du module' {
    It 'exporte <Name>' -TestCases $script:Exports {
        Get-Command -Module PS-Python-Utilities -Name $Name -ErrorAction SilentlyContinue |
            Should -Not -BeNullOrEmpty
    }

    It 'garde les fonctions internes du pool privees' {
        $declared = (Import-PowerShellDataFile -LiteralPath $script:Manifest).FunctionsToExport
        (Get-Module PS-Python-Utilities).ExportedFunctions.Count | Should -Be $declared.Count
        Get-Command -Module PS-Python-Utilities -Name 'New-VisibleCommandScript' -ErrorAction SilentlyContinue |
            Should -BeNullOrEmpty
    }
}

Describe 'Detection de projet' {
    It 'Get-RequirementsFile prefere uv.lock a requirements.txt' {
        $path = Join-Path $TestDrive 'both'
        New-Item -ItemType Directory -Path $path -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $path 'uv.lock') -Value ''
        Set-Content -LiteralPath (Join-Path $path 'requirements.txt') -Value ''
        Split-Path -Leaf (Get-RequirementsFile -ProjectFolder $path) | Should -Be 'uv.lock'
    }

    It 'Get-PythonProjectFile prefere pyproject.toml' {
        $path = Join-Path $TestDrive 'pyproject'
        New-Item -ItemType Directory -Path $path -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $path 'pyproject.toml') -Value ''
        Set-Content -LiteralPath (Join-Path $path 'uv.lock') -Value ''
        (Get-PythonProjectFile -ProjectFolder $path).Type | Should -Be 'pyproject.toml'
    }

    It 'renvoie $null sur un dossier vide' {
        $path = Join-Path $TestDrive 'empty-detect'
        New-Item -ItemType Directory -Path $path -Force | Out-Null
        Get-RequirementsFile -ProjectFolder $path | Should -BeNullOrEmpty
        Get-PythonProjectFile -ProjectFolder $path | Should -BeNullOrEmpty
        Get-PythonBuildScriptFile -ProjectFolder $path | Should -BeNullOrEmpty
        Test-ValidVirtualEnvironment -ProjectFolder $path | Should -BeFalse
    }

    It 'reconnait build.py et un .venv complet' {
        $path = New-FakeProject -Name 'detect-full'
        (Get-PythonBuildScriptFile -ProjectFolder $path).Type | Should -Be 'build.py'
        Test-ValidVirtualEnvironment -ProjectFolder $path | Should -BeTrue
    }

    It 'Get-VirtualEnvironmentInfo et Get-PythonBuildInfo decrivent le projet' -Skip:(-not $script:OnWindows) {
        $path = New-FakeProject -Name 'detect-info'
        (Get-VirtualEnvironmentInfo -FolderPath $path).PythonExecutable | Should -Match '\\Scripts\\python\.exe$'
        (Get-PythonBuildInfo -FolderPath $path).HasVenv | Should -BeTrue
        Get-VirtualEnvironmentInfo -FolderPath $script:Missing | Should -BeNullOrEmpty
        Get-PythonBuildInfo -FolderPath $script:Missing | Should -BeNullOrEmpty
    }
}

Describe 'Chemins speciaux' {
    BeforeAll {
        Mock -ModuleName PS-Python-Utilities Test-UvAvailable { $true }
    }

    It 'traite les crochets comme des caracteres litteraux' {
        $path = New-FakeProject -Name 'projet [x]'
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

    It 'refuse un chemin que cmd.exe developperait' {
        $path = New-FakeProject -Name 'projet %TEMP%'
        foreach ($result in @(
                (New-PythonVirtualEnvironment -FolderPath $path -Silent),
                (Get-PythonBuildCommand -FolderPath $path),
                (Get-PythonUpdateCommand -FolderPath $path)
            )) {
            $result.Message | Should -Match 'cmd\.exe would expand'
        }
    }

    It 'accepte un % isole' {
        (Get-PythonBuildCommand -FolderPath (New-FakeProject -Name 'projet 100%')).CanRun | Should -BeTrue
    }
}

Describe 'Liste d''exclusion' {
    It 'Test-ShouldExcludeFolder accepte les jokers' {
        Test-ShouldExcludeFolder -FolderName 'pkg.egg-info' -ExclusionList (Get-DefaultExcludedFolders) | Should -BeTrue
        Test-ShouldExcludeFolder -FolderName 'mon-projet' -ExclusionList (Get-DefaultExcludedFolders) | Should -BeFalse
    }

    It 'New-PythonVirtualEnvironment -ExclusionList remplace la liste par defaut' {
        $path = Join-Path $TestDrive 'maison'
        New-Item -ItemType Directory -Path $path -Force | Out-Null
        $result = New-PythonVirtualEnvironment -FolderPath $path -Silent -ExclusionList @('mais*')
        $result.Success | Should -BeFalse
        $result.Message | Should -Match 'exclusion'
    }

    It 'une liste vide desactive les exclusions' {
        Test-ShouldExcludeFolder -FolderName 'build' -ExclusionList @() | Should -BeFalse
        $path = New-FakeProject -Name 'build'
        (New-PythonVirtualEnvironment -FolderPath $path -Silent -ExclusionList @()).Success | Should -BeTrue
    }
}

Describe 'Statuts' {
    It 'Test-PythonProjectStatus decrit un projet complet' {
        $status = Test-PythonProjectStatus -FolderPath (New-FakeProject -Name 'status')
        $status.HasProjectFile | Should -BeTrue
        $status.ProjectFileType | Should -Be 'requirements.txt'
        $status.VenvExists | Should -BeTrue
    }

    It 'Test-PythonBuildStatus decrit un projet complet' {
        $status = Test-PythonBuildStatus -FolderPath (New-FakeProject -Name 'build-status')
        $status.CanBuild | Should -BeTrue
        $status.BuildFile | Should -Match 'build\.py$'
    }

    It 'les statuts ne levent rien sur un dossier inexistant' {
        (Test-PythonProjectStatus -FolderPath $script:Missing).HasProjectFile | Should -BeFalse
        (Test-PythonBuildStatus -FolderPath $script:Missing).CanBuild | Should -BeFalse
    }
}

Describe 'Echecs sans execution' {
    BeforeAll {
        $script:Empty = Join-Path $TestDrive 'empty'
        New-Item -ItemType Directory -Path $script:Empty -Force | Out-Null
        $script:NoVenv = Join-Path $TestDrive 'novenv'
        New-Item -ItemType Directory -Path $script:NoVenv -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $script:NoVenv 'requirements.txt') -Value 'x'
    }

    It '<Label> echoue avec un Message' -TestCases @(
        @{ Label = 'New-PythonVirtualEnvironment (dossier absent)'; Call = { New-PythonVirtualEnvironment -FolderPath $script:Missing -Silent } }
        @{ Label = 'New-PythonVirtualEnvironment (sans projet)'; Call = { New-PythonVirtualEnvironment -FolderPath $script:Empty -Silent } }
        @{ Label = 'Update-PythonVirtualEnvironment (dossier absent)'; Call = { Update-PythonVirtualEnvironment -FolderPath $script:Missing -Silent } }
        @{ Label = 'Update-PythonVirtualEnvironment (sans projet)'; Call = { Update-PythonVirtualEnvironment -FolderPath $script:Empty -Silent } }
        @{ Label = 'Update-PythonVirtualEnvironment (sans .venv)'; Call = { Update-PythonVirtualEnvironment -FolderPath $script:NoVenv -Silent } }
        @{ Label = 'Invoke-PythonBuild (dossier absent)'; Call = { Invoke-PythonBuild -FolderPath $script:Missing -Silent } }
        @{ Label = 'Invoke-PythonBuild (sans build.py)'; Call = { Invoke-PythonBuild -FolderPath $script:Empty -Silent } }
    ) {
        $result = & $Call
        $result.Success | Should -BeFalse
        $result.Message | Should -Not -BeNullOrEmpty
    }

    It 'refuse un dossier de la liste d''exclusion' {
        $path = New-FakeProject -Name 'node_modules'
        $plan = Get-PythonBuildCommand -FolderPath $path
        $plan.CanRun | Should -BeFalse
        $plan.Message | Should -Match 'exclusion'
    }
}

Describe 'Planification' -Skip:(-not $script:OnWindows) {
    Context 'uv disponible' {
        BeforeAll {
            Mock -ModuleName PS-Python-Utilities Test-UvAvailable { $true }
            Mock -ModuleName PS-Python-Utilities Test-PythonAvailable { $true }
        }

        It 'Get-PythonBuildCommand passe par uv run' {
            $plan = Get-PythonBuildCommand -FolderPath (New-FakeProject -Name 'plan-uv')
            $plan.CanRun | Should -BeTrue
            $plan.Tool | Should -Be 'uv run'
            $plan.Command | Should -Match 'uv run --no-sync build\.py'
        }

        It 'Get-PythonUpdateCommand synchronise un uv.lock' {
            $plan = Get-PythonUpdateCommand -FolderPath (New-FakeProject -Name 'plan-lock' -UvLock)
            $plan.CanRun | Should -BeTrue
            $plan.Tool | Should -Be 'uv sync'
            $plan.RequirementsFileName | Should -Be 'uv.lock'
        }

        It 'Get-PythonUpdateCommand -UpgradePackage cible chaque paquet' {
            $plan = Get-PythonUpdateCommand -FolderPath (New-FakeProject -Name 'plan-pkg' -UvLock) -UpgradePackage 'a; b'
            $plan.Command | Should -Match '--upgrade-package "a" --upgrade-package "b"'
        }

        It 'Get-PythonUpdateCommand refuse un -UpgradePackage sans nom de paquet' {
            $plan = Get-PythonUpdateCommand -FolderPath (New-FakeProject -Name 'plan-nopkg' -UvLock) -UpgradePackage ' ; '
            $plan.CanRun | Should -BeFalse
            $plan.Message | Should -Match 'no package name'
        }

        It 'les plans imposent PYTHONIOENCODING=utf-8' {
            $path = New-FakeProject -Name 'plan-enc'
            foreach ($plan in @((Get-PythonBuildCommand -FolderPath $path), (Get-PythonUpdateCommand -FolderPath $path))) {
                $plan.Environment['PYTHONIOENCODING'] | Should -Be 'utf-8'
            }
        }

        It 'planifier ne construit rien' {
            $path = New-FakeProject -Name 'plan-noop'
            $null = Get-PythonBuildCommand -FolderPath $path
            Test-Path -LiteralPath (Join-Path $path 'dist') | Should -BeFalse
        }
    }

    Context 'uv absent' {
        BeforeAll {
            Mock -ModuleName PS-Python-Utilities Test-UvAvailable { $false }
            Mock -ModuleName PS-Python-Utilities Test-PythonAvailable { $true }
        }

        It 'Get-PythonBuildCommand retombe sur le python du .venv' {
            $plan = Get-PythonBuildCommand -FolderPath (New-FakeProject -Name 'plan-py')
            $plan.Tool | Should -Be 'python'
        }

        It 'Get-PythonUpdateCommand retombe sur pip' {
            $plan = Get-PythonUpdateCommand -FolderPath (New-FakeProject -Name 'plan-pip')
            $plan.Tool | Should -Be 'pip'
        }

        It 'Get-PythonUpdateCommand refuse un uv.lock sans uv' {
            $plan = Get-PythonUpdateCommand -FolderPath (New-FakeProject -Name 'plan-nouv' -UvLock)
            $plan.CanRun | Should -BeFalse
            $plan.Message | Should -Match 'uv'
        }
    }
}

Describe 'Invoke-CommandPool' -Skip:(-not $script:OnWindows) {
    It 'une liste vide ne renvoie rien' {
        @(Invoke-CommandPool -Jobs @() -MaxConcurrency 2).Count | Should -Be 0
    }

    It 'distingue succes et echec, avec le code et stderr' {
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

    It 'renvoie les resultats dans l''ordre d''entree' {
        # Le premier travail finit en dernier.
        $jobs = @(
            @{ Name = 'a'; Command = 'ping -n 3 127.0.0.1 >nul' }
            @{ Name = 'b'; Command = 'exit /b 0' }
            @{ Name = 'c'; Command = 'exit /b 0' }
        )
        (@(Invoke-CommandPool -Jobs $jobs -MaxConcurrency 3) | ForEach-Object { $_.Name }) -join ',' |
            Should -Be 'a,b,c'
    }

    It 'respecte le plafond de concurrence' {
        $jobs = @(1..6 | ForEach-Object { @{ Name = "j$_"; Command = 'ping -n 3 127.0.0.1 >nul' } })
        $r = @(Invoke-CommandPool -Jobs $jobs -MaxConcurrency 2)
        # Sans ce controle, six echecs instantanes donneraient un recouvrement
        # de 1 et le test passerait a vide.
        @($r | Where-Object { -not $_.Success }).Count | Should -Be 0
        # Travaux actifs a chaque demarrage. Compter les intervalles qui
        # touchent celui d'un travail surestime : un travail long chevauche son
        # predecesseur puis son successeur, qui ne tournent jamais ensemble.
        $max = 0
        foreach ($x in $r) {
            $n = @($r | Where-Object { $_.StartTime -le $x.StartTime -and $_.EndTime -gt $x.StartTime }).Count
            if ($n -gt $max) { $max = $n }
        }
        $max | Should -Be 2
    }

    It 'appelle OnCompleted une fois par travail' {
        $jobs = @(1..4 | ForEach-Object { @{ Name = "j$_"; Command = 'exit /b 0' } })
        $seen = New-Object 'System.Collections.Generic.List[string]'
        $null = Invoke-CommandPool -Jobs $jobs -MaxConcurrency 2 -OnCompleted { param($res) $seen.Add($res.Name) }
        $seen.Count | Should -Be 4
    }

    It 'appelle OnProgress avant la premiere fin' {
        $states = New-Object 'System.Collections.Generic.List[object]'
        $jobs = @(
            @{ Name = 'lent'; Command = 'ping -n 3 127.0.0.1 >nul' }
            @{ Name = 'attente'; Command = 'exit /b 0' }
        )
        $r = @(Invoke-CommandPool -Jobs $jobs -MaxConcurrency 1 -OnProgress { param($state) $states.Add($state) })
        @($r | Where-Object { -not $_.Success }).Count | Should -Be 0
        $early = @($states | Where-Object { $_.Completed -eq 0 -and $_.Running.Count -eq 1 -and $_.Pending -eq 1 })
        $early.Count | Should -BeGreaterOrEqual 2
        $early[0].Running[0].Name | Should -Be 'lent'
        $early[-1].Running[0].Duration | Should -BeGreaterThan $early[0].Running[0].Duration
    }

    It 'honore WorkingDirectory' {
        $path = Join-Path $TestDrive 'pool-wd'
        New-Item -ItemType Directory -Path $path -Force | Out-Null
        $r = @(Invoke-CommandPool -Jobs @(@{ Name = 'cd'; Command = 'cd'; WorkingDirectory = $path }) -MaxConcurrency 1)
        $r[0].Output | Should -Match ([regex]::Escape('pool-wd'))
    }

    It 'Environment surcharge l''heritage' {
        $saved = $env:PYTHONIOENCODING
        $env:PYTHONIOENCODING = 'cp1252'
        try {
            $job = @{ Name = 'env'; Command = 'echo %PYTHONIOENCODING%'; Environment = @{ PYTHONIOENCODING = 'utf-8' } }
            @(Invoke-CommandPool -Jobs @($job) -MaxConcurrency 1)[0].Output | Should -Match 'utf-8'
        }
        finally { $env:PYTHONIOENCODING = $saved }
    }

    It 'la console visible publie le code avant la pause, et ne pause que sur echec' -TestCases @(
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
                [IO.File]::Exists($files.ExitCodeFile) | Should -BeTrue -Because 'le code est publie avant l''acquittement'
            }
            # Acquittement simule : aucune saisie demandee.
            if (-not $process.HasExited) {
                $process.StandardInput.WriteLine('x')
                $process.StandardInput.Close()
            }
            $process.WaitForExit(10000) | Should -BeTrue
            $process.ExitCode | Should -Be $Code
            [int](Get-Content -LiteralPath $files.ExitCodeFile -Raw) | Should -Be $Code
            ($stdout.Result -match 'Appuyez sur une touche pour fermer') | Should -Be ($Code -ne 0)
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
