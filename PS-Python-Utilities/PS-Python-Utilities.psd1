@{
    # Script module or binary module file associated with this manifest.
    RootModule           = 'PS-Python-Utilities.psm1'

    # Version number of this module. Single source of truth: bump it with
    # scripts/Update-Version.ps1.
    ModuleVersion        = '0.1.0'

    # ID used to uniquely identify this module
    GUID                 = '2b0d8490-9444-4055-86d5-65335b4dc785'

    # Author of this module
    Author               = 'Neuraaak'

    # Company or vendor of this module
    CompanyName          = 'Neuraaak'

    # Copyright statement for this module
    Copyright            = '(c) 2026 Neuraaak. MIT License.'

    # Description of the functionality provided by this module
    Description          = 'PS-Python-Utilities - Python project detection, virtual environments (uv or venv/pip) and build.py builds, with a capped parallel process pool, as structured results with no console output. Windows PowerShell 5.1 and PowerShell 7+, Windows only.'

    # Minimum version of the PowerShell engine required by this module
    PowerShellVersion    = '5.1'

    # Editions of PowerShell supported by this module
    CompatiblePSEditions = @('Desktop', 'Core')

    # Functions to export from this module
    FunctionsToExport    = @(
        # Project detection
        'Get-PythonProjectFile',
        'Get-RequirementsFile',
        'Get-PythonBuildScriptFile',
        'Test-ValidVirtualEnvironment',

        # Virtual environments
        'Test-PythonProjectStatus',
        'Get-VirtualEnvironmentInfo',
        'New-PythonVirtualEnvironment',
        'Get-PythonUpdateCommand',
        'Update-PythonVirtualEnvironment',

        # Builds
        'Test-PythonBuildStatus',
        'Get-PythonBuildInfo',
        'Get-PythonBuildCommand',
        'Invoke-PythonBuild',

        # Parallel execution of the planned commands
        'Invoke-CommandPool',

        # Tooling
        'Test-PythonAvailable',
        'Test-UvAvailable',
        'Get-DefaultExcludedFolders',
        'Test-ShouldExcludeFolder'
    )

    # Cmdlets to export from this module
    CmdletsToExport      = @()

    # Variables to export from this module
    VariablesToExport    = @()

    # Aliases to export from this module
    AliasesToExport      = @()

    # Private data to pass to the module specified in RootModule/ModuleToProcess
    PrivateData          = @{
        PSData = @{
            Tags         = @('PowerShell', 'Python', 'venv', 'uv', 'pip', 'Build', 'PSEdition_Desktop', 'PSEdition_Core', 'Windows')
            LicenseUri   = 'https://github.com/neuraaak/PS-Python-Utilities/blob/main/LICENSE'
            ProjectUri   = 'https://github.com/neuraaak/PS-Python-Utilities'
            ReleaseNotes = @'
0.1.0
- Premiere version : detection de projet Python, creation et mise a jour
  d'environnements virtuels (uv, a defaut venv/pip), compilation par build.py.
- Invoke-CommandPool : execution parallele des commandes planifiees, sous
  plafond de concurrence.
'@
        }
    }
}
