<#
.SYNOPSIS
    Execution concurrente de commandes cmd.exe, avec plafond de concurrence.

.DESCRIPTION
    Les operations longues des scripts Python (build, sync de dependances) ne
    sont pas du calcul PowerShell : ce sont des process externes que le thread
    appelant se contente d'attendre. Les lancer par lots et attendre la
    collection suffit donc a les paralleliser, sans runspace ni job, et le code
    reste identique en PS 5.1 et en PS 7.

    Contrat du module respecte : aucune sortie console. La progression est
    rendue par l'appelant via les rappels, qui s'executent dans le
    thread principal.
#>

<#
.SYNOPSIS
    Formate le motif d'echec d'un process a partir de ses sorties.

.DESCRIPTION
    Retient les dernieres lignes utiles de stderr, a defaut de stdout, et
    tronque le tout. Fonction interne, non exportee.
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
    Execute des commandes cmd.exe en parallele, sous plafond de concurrence.

.DESCRIPTION
    Lance jusqu'a -MaxConcurrency process 'cmd.exe /c <Command>' simultanes,
    relance un travail des qu'un creneau se libere, et renvoie un resultat par
    travail.

    Par defaut, les sorties sont capturees (fenetre masquee). Avec -ShowWindow,
    chaque travail ouvre sa console et ses sorties ne sont pas capturees.
    En mode masque, stdout/stderr sont lus des le lancement pour eviter qu'un
    tampon plein bloque un process.

.PARAMETER Jobs
    Travaux a executer. Chaque element expose :
    - Name             : libelle du travail (obligatoire)
    - Command          : ligne de commande passee a 'cmd.exe /c' (obligatoire)
    - WorkingDirectory : dossier de travail du process (facultatif)
    - Environment      : variables d'environnement a imposer a l'enfant, en
                         surcharge de l'heritage (facultatif)

.PARAMETER MaxConcurrency
    Nombre maximal de process simultanes. 1 equivaut a une execution
    sequentielle. Defaut : 4.

.PARAMETER PollIntervalMs
    Periode de scrutation des process en cours, en millisecondes. Defaut : 150.

.PARAMETER OnCompleted
    Rappel invoque dans le thread appelant a chaque travail termine, avec le
    resultat en argument. C'est le point d'accroche de la progression et de la
    journalisation, que ce module ne fait pas lui-meme.

.PARAMETER ShowWindow
    Ouvre une console par travail. Les sorties et les surcharges Environment
    (destinees aux flux rediriges) ne sont pas utilisees dans ce mode.
    Sur echec, la console attend une touche avant fermeture ; le resultat est
    transmis au pool et son creneau libere avant cette attente.

.PARAMETER OnProgress
    Rappel periodique, y compris avant la premiere fin. Recoit Completed,
    Pending et Running : liste des travaux actifs (Index, Name, StartTime,
    Duration). Appele au changement de travaux et environ une fois par seconde.

.OUTPUTS
    Un objet par travail, dans l'ordre d'entree (et non dans l'ordre de fin) :
    - Index, Name, Command : identification du travail
    - Success              : $true si le code de sortie est 0
    - ExitCode             : code de sortie du process, $null s'il n'a pas demarre
    - Message              : motif d'echec, vide en cas de succes
    - Output, ErrorOutput  : sorties capturees
    - StartTime, EndTime, Duration : bornes d'execution

.EXAMPLE
    $jobs = @(
        @{ Name = 'projet-a'; Command = 'uv sync'; WorkingDirectory = 'C:\Dev\a' }
        @{ Name = 'projet-b'; Command = 'uv sync'; WorkingDirectory = 'C:\Dev\b' }
    )
    $r = @(Invoke-CommandPool -Jobs $jobs -MaxConcurrency 2)
#>
function Get-PooledJobValue {
    param(
        [object]$Job,
        [string]$Name
    )

    # Le module tourne sous StrictMode Latest : lire une cle absente leve. Les
    # travaux viennent de l'appelant et WorkingDirectory y est facultatif.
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
    # Le code est publie AVANT la pause : le pool libere le creneau sans attendre
    # la fermeture de la fenetre. Le batch s'efface lui-meme apres acquittement.
    $batch = @"
@echo off
chcp 65001 >nul
cmd.exe /d /s /c "$Command"
set "poolExitCode=%errorlevel%"
>"$exitCodeFile" echo %poolExitCode%
if not "%poolExitCode%"=="0" (
    echo.
    echo Echec du projet ^(code %poolExitCode%^).
    echo Appuyez sur une touche pour fermer...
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

    # Cloture d'un creneau : construit le resultat, le range et notifie.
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

        # Remplir les creneaux libres.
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

                # Rediriger change l'encodage de sortie de l'enfant : attache a
                # une console, Python ecrit l'Unicode nativement ; sur un tuyau,
                # il retombe sur la locale ANSI (cp1252) en erreurs strictes et
                # le moindre caractere hors de ce jeu le fait planter. L'appelant
                # impose donc son encodage par -Jobs[].Environment, et les flux
                # sont relus dans le meme.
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
                # Amorcer la lecture avant toute attente : un tampon de sortie
                # plein bloque le process qui ecrit, et donc tout le pool.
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

        # Drainer les process termines. Parcours a rebours : on retire pendant
        # l'iteration.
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
                # Le fichier peut etre encore ouvert par le batch : reessayer au prochain tour.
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

    # L'ordre de fin n'est pas celui des projets : le rapport doit rester
    # lisible dans l'ordre demande par l'appelant.
    return ($results | Sort-Object Index)
}
