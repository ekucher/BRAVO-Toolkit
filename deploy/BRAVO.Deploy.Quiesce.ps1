# Пауза завдань Планувальника на час заміни комплекту deploy\Update-BRAVOServer.ps1.
#
# Порядок: operation lock -> знімок увімкнених і вимкнених завдань -> файл-позначка
# -> вимкнення. Повертаються саме ті, що були увімкнені. Позначка лежить у
# $env:ProgramFiles (поза runtime, запис лише адміністраторам) і лишається, якщо
# прогін перервано: наступний запуск пояснює стан за нею.
#
# Файл нічого не друкує: повертає повідомлення, а writer обирає викликач.
# Test-BRAVODeployRuntimeMatchesManifest береться з BRAVO.Deploy.Rollback.ps1.

Set-StrictMode -Version 2.0

function Get-BRAVODeployUpdateMarkerPath {
    return (Join-Path $env:ProgramFiles 'BRAVO-Toolkit.update-pending.json')
}

function New-BRAVODeployMessage {
    param([Parameter(Mandatory = $true)][string]$Severity, [Parameter(Mandatory = $true)][string]$Message)
    return [pscustomobject]@{ Severity = $Severity; Message = $Message }
}

function ConvertTo-BRAVODeployTaskPath {
    param([AllowNull()][AllowEmptyString()][string]$TaskPath)
    $trimmed = ([string]$TaskPath).Trim().Trim('\')
    if ($trimmed -eq '') { return '\' }
    return '\' + $trimmed + '\'
}

function Get-BRAVODeployKitTask {
    # Відсутня папка - це "завдань немає"; будь-яка інша помилка читання летить
    # далі, бо без переліку заміняти файли не можна.
    param([Parameter(Mandatory = $true)][string]$TaskPath)
    try {
        $tasks = @(Get-ScheduledTask -TaskPath $TaskPath -ErrorAction Stop)
    } catch {
        if ($_.CategoryInfo.Category -eq [System.Management.Automation.ErrorCategory]::ObjectNotFound) { return }
        throw
    }
    # У корені Планувальника лежать і чужі завдання.
    if ($TaskPath -eq '\') { $tasks = @($tasks | Where-Object { $_.TaskName -like 'BRAVO*' }) }
    return $tasks
}

function Open-BRAVODeployOperationLock {
    # Той самий файл і режим доступу, що в операцій BRAVO: поки дескриптор
    # відкрито, жодна з них (зокрема запущена вручну) не почнеться.
    param([Parameter(Mandatory = $true)][string]$Path)
    $directory = Split-Path -Parent $Path
    if (-not (Test-Path -LiteralPath $directory -PathType Container)) {
        [void](New-Item -ItemType Directory -Path $directory -Force)
    }
    try {
        $stream = [System.IO.File]::Open($Path, [System.IO.FileMode]::OpenOrCreate,
            [System.IO.FileAccess]::ReadWrite, [System.IO.FileShare]::Read)
    } catch {
        throw ('Операція BRAVO виконується: operation lock ' + $Path + ' зайнятий (' + $_.Exception.Message +
            '). Дочекайтеся її завершення й повторіть запуск.')
    }
    $holder = @{
        pid = $PID; hostname = [Environment]::MachineName; operation = 'Update'
        startedAt = (Get-Date).ToString('o'); generationId = $null
    } | ConvertTo-Json -Compress
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($holder)
    $stream.SetLength(0)
    $stream.Write($bytes, 0, $bytes.Length)
    $stream.Flush()
    return $stream
}

function Test-BRAVODeployOperationLockBusy {
    # Лише читає: для preflight, який нічого не створює.
    param([Parameter(Mandatory = $true)][string]$Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $false }
    try {
        [System.IO.File]::Open($Path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::ReadWrite,
            [System.IO.FileShare]::Read).Dispose()
        return $false
    } catch [System.IO.IOException] {
        return $true
    }
}

function Write-BRAVODeployUpdateMarker {
    param([Parameter(Mandatory = $true)]$State)
    $text = [pscustomobject]@{
        schemaVersion = 1
        stage         = $State.Stage
        runtimeRoot   = $State.RuntimeRoot
        backupRoot    = $State.BackupRoot
        fromVersion   = $State.FromVersion
        toVersion     = $State.ToVersion
        lockPath      = $State.LockPath
        taskPath      = $State.TaskPath
        enabledTasks  = @($State.EnabledBefore)
        createdAt     = (Get-Date).ToString('o')
    } | ConvertTo-Json
    $temporary = $State.MarkerPath + '.tmp'
    [System.IO.File]::WriteAllText($temporary, $text, (New-Object System.Text.UTF8Encoding($true)))
    Move-Item -LiteralPath $temporary -Destination $State.MarkerPath -Force
}

function New-BRAVODeployQuiesce {
    # Нічого не вимикає: спершу викликач отримує стан, щоб його finally міг
    # повернути завдання після збою на будь-якому наступному кроці.
    param(
        [Parameter(Mandatory = $true)][string]$TaskPath,
        [Parameter(Mandatory = $true)][string]$LockPath,
        [Parameter(Mandatory = $true)][string]$MarkerPath,
        [Parameter(Mandatory = $true)][string]$RuntimeRoot,
        [Parameter(Mandatory = $true)][string]$BackupRoot,
        [Parameter(Mandatory = $true)][string]$FromVersion,
        [Parameter(Mandatory = $true)][string]$ToVersion
    )
    $stream = Open-BRAVODeployOperationLock -Path $LockPath
    try {
        $folder = ConvertTo-BRAVODeployTaskPath -TaskPath $TaskPath
        $tasks = @(Get-BRAVODeployKitTask -TaskPath $folder)
        $state = [pscustomobject]@{
            Stage          = 'Prepared'
            TaskPath       = $folder
            LockPath       = $LockPath
            LockStream     = $stream
            MarkerPath     = $MarkerPath
            RuntimeRoot    = $RuntimeRoot
            BackupRoot     = $BackupRoot
            FromVersion    = $FromVersion
            ToVersion      = $ToVersion
            EnabledBefore  = @($tasks | Where-Object { $_.Settings.Enabled } | ForEach-Object { [string]$_.TaskName })
            DisabledBefore = @($tasks | Where-Object { -not $_.Settings.Enabled } | ForEach-Object { [string]$_.TaskName })
            Resumed        = $false
            Completed      = $false
        }
        Write-BRAVODeployUpdateMarker -State $state
    } catch {
        $stream.Dispose()
        throw
    }
    return $state
}

function Set-BRAVODeployQuiesceStage {
    param([Parameter(Mandatory = $true)]$State, [Parameter(Mandatory = $true)][ValidateSet('Prepared', 'Replacing', 'TasksPending')][string]$Stage)
    $State.Stage = $Stage
    Write-BRAVODeployUpdateMarker -State $State
}

function Suspend-BRAVODeployKitTask {
    # Вимикає всі увімкнені зараз (після BRAVO_SETUP це можуть бути й нові).
    # Повертає завдання, які вимкнути не вдалося.
    param([AllowNull()]$State)
    if ($null -eq $State) { return }
    $State.Resumed = $false
    foreach ($task in @(Get-BRAVODeployKitTask -TaskPath $State.TaskPath)) {
        if (-not $task.Settings.Enabled) { continue }
        try {
            [void](Disable-ScheduledTask -TaskPath $State.TaskPath -TaskName $task.TaskName -ErrorAction Stop)
        } catch {
            [string]$task.TaskName + ' (' + $_.Exception.Message + ')'
        }
    }
}

function Wait-BRAVODeployKitTaskIdle {
    # Вимкнення не зупиняє вже запущений екземпляр. Повертає імена тих, що
    # виконуються й після очікування.
    param(
        [Parameter(Mandatory = $true)]$State,
        [int]$TimeoutSeconds = 60,
        [int]$PollSeconds = 5
    )
    $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
    while ($true) {
        $running = @(Get-BRAVODeployKitTask -TaskPath $State.TaskPath |
            Where-Object { $_.State -eq 'Running' -or $_.State -eq 'Queued' } |
            ForEach-Object { [string]$_.TaskName })
        if ($running.Count -eq 0 -or (Get-Date) -ge $deadline) { return $running }
        Start-Sleep -Seconds $PollSeconds
    }
}

function Enable-BRAVODeployTaskByName {
    # Повертає завдання, які лишилися не увімкненими.
    param([Parameter(Mandatory = $true)][string]$TaskPath, [AllowNull()][AllowEmptyCollection()][string[]]$Names)
    foreach ($name in @($Names | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })) {
        try {
            $task = @(Get-BRAVODeployKitTask -TaskPath $TaskPath | Where-Object { $_.TaskName -eq $name })
            if ($task.Count -eq 0) { $name + ' (завдання не знайдено)'; continue }
            if (-not $task[0].Settings.Enabled) {
                [void](Enable-ScheduledTask -TaskPath $TaskPath -TaskName $name -ErrorAction Stop)
            }
        } catch {
            $name + ' (' + $_.Exception.Message + ')'
        }
    }
}

function Resume-BRAVODeployKitTask {
    # Викликається перед BRAVO_SETUP -Action Scheduler: далі Enabled вирішує він
    # за конфігурацією, і після нього завдання повторно не вмикаються.
    param([AllowNull()]$State)
    if ($null -eq $State -or $State.Resumed) { return }
    $failed = @(Enable-BRAVODeployTaskByName -TaskPath $State.TaskPath -Names $State.EnabledBefore)
    $State.Resumed = ($failed.Count -eq 0)
}

function Get-BRAVODeployEnableCommandText {
    param([string]$TaskPath, [string[]]$Names)
    return (@($Names) | ForEach-Object { "Enable-ScheduledTask -TaskPath '" + $TaskPath + "' -TaskName '" + $_ + "'" }) -join '; '
}

function Complete-BRAVODeployQuiesce {
    <#
        Єдине завершення паузи, повторний виклик нічого не робить.

            Untouched / Consistent  завдання повертаються, позначка видаляється
            Broken                  завдання повертаються, позначка лишається
            Replacing (перервано)   завдання лишаються вимкненими, позначка лишається

        Повертає [pscustomobject]@{ HasFailure; Messages }.
    #>
    param(
        [AllowNull()]$State,
        [Parameter(Mandatory = $true)][ValidateSet('Untouched', 'Replacing', 'Consistent', 'Broken')][string]$KitState
    )
    $messages = New-Object System.Collections.Generic.List[object]
    $hasFailure = $false
    if ($null -ne $State -and -not $State.Completed) {
        $State.Completed = $true
        try {
            if ($KitState -eq 'Replacing') {
                $hasFailure = $true
                # Перервано могло бути й після того, як завдання вже ввімкнено.
                foreach ($t in @(Suspend-BRAVODeployKitTask -State $State)) {
                    $messages.Add((New-BRAVODeployMessage 'Error' ('Не вимкнено завдання ' + $t)))
                }
                $messages.Add((New-BRAVODeployMessage 'Error' ('Заміну файлів перервано: завдання BRAVO лишаються вимкненими. ' +
                    'Позначка: ' + $State.MarkerPath + '; backup: ' + $State.BackupRoot + '. Запустіть скрипт ще раз.')))
            } else {
                $failed = @()
                if (-not $State.Resumed) {
                    $failed = @(Enable-BRAVODeployTaskByName -TaskPath $State.TaskPath -Names $State.EnabledBefore)
                }
                # BRAVO_SETUP вмикає завдання за конфігурацією, зокрема й
                # вимкнене оператором до оновлення: таке вимикається знову.
                $reDisabled = @()
                foreach ($task in @(Get-BRAVODeployKitTask -TaskPath $State.TaskPath)) {
                    if (@($State.DisabledBefore) -notcontains [string]$task.TaskName -or -not $task.Settings.Enabled) { continue }
                    try {
                        [void](Disable-ScheduledTask -TaskPath $State.TaskPath -TaskName $task.TaskName -ErrorAction Stop)
                        $reDisabled += [string]$task.TaskName
                    } catch {
                        $hasFailure = $true
                        $messages.Add((New-BRAVODeployMessage 'Error' ('Завдання ' + $task.TaskName + ' було вимкнене до оновлення, ' +
                            'а вимкнути його знову не вдалося: ' + $_.Exception.Message)))
                    }
                }
                if ($reDisabled.Count -gt 0) {
                    $messages.Add((New-BRAVODeployMessage 'Warning' ('Вимкнені до оновлення лишено вимкненими: ' + ($reDisabled -join ', ') +
                        '. Якщо їх потрібно ввімкнути: ' + (Get-BRAVODeployEnableCommandText $State.TaskPath $reDisabled))))
                }

                if ($failed.Count -gt 0) {
                    $hasFailure = $true
                    $messages.Add((New-BRAVODeployMessage 'Error' ('НЕ ПОВЕРНУТО завдання Планувальника в ' + $State.TaskPath + ': ' +
                        ($failed -join '; ') + '. Увімкніть: ' + (Get-BRAVODeployEnableCommandText $State.TaskPath $State.EnabledBefore))))
                    if ($KitState -ne 'Broken') { Set-BRAVODeployQuiesceStage -State $State -Stage 'TasksPending' }
                } else {
                    $messages.Add((New-BRAVODeployMessage 'Ok' ('завдання Планувальника повернуто (увімкнених до оновлення: ' +
                        @($State.EnabledBefore).Count + ')')))
                    if ($KitState -ne 'Broken') { Remove-Item -LiteralPath $State.MarkerPath -Force }
                }
                if ($KitState -eq 'Broken') {
                    $messages.Add((New-BRAVODeployMessage 'Warning' ('Комплект не підтверджено, тому позначка ' + $State.MarkerPath +
                        ' лишається. Видаліть її після ручного відновлення.')))
                }
            }
        } catch {
            $hasFailure = $true
            $messages.Add((New-BRAVODeployMessage 'Error' ('Завершення паузи завдань не виконано: ' + $_.Exception.Message +
                ' Перевірте вручну: ' + (Get-BRAVODeployEnableCommandText $State.TaskPath $State.EnabledBefore))))
        } finally {
            if ($null -ne $State.LockStream) { $State.LockStream.Dispose() }
        }
    }
    return [pscustomobject]@{ HasFailure = $hasFailure; Messages = $messages.ToArray() }
}

function Resolve-BRAVODeployInterruptedUpdate {
    # Позначка попереднього прогону. CanContinue=$false зупиняє скрипт.
    # Завдання вмикаються лише коли комплект цілий: заміна не починалась, уже
    # перевірена або runtime повністю дорівнює комплекту з backup.
    param(
        [Parameter(Mandatory = $true)][string]$MarkerPath,
        [Parameter(Mandatory = $true)][string]$RuntimeRoot,
        [string[]]$ExcludeDirs = @(),
        [switch]$ReadOnly
    )
    $messages = New-Object System.Collections.Generic.List[object]
    $finish = {
        param([bool]$CanContinue)
        [pscustomobject]@{ CanContinue = $CanContinue; Messages = $messages.ToArray() }
    }
    if (-not (Test-Path -LiteralPath $MarkerPath)) { return (& $finish $true) }

    try {
        $marker = Get-Content -LiteralPath $MarkerPath -Raw -Encoding UTF8 | ConvertFrom-Json
        $stage = [string]$marker.stage
        $markerRoot = [string]$marker.runtimeRoot
        $backupRoot = [string]$marker.backupRoot
        $lockPath = [string]$marker.lockPath
        $taskPath = ConvertTo-BRAVODeployTaskPath -TaskPath ([string]$marker.taskPath)
        $enabled = @($marker.enabledTasks | ForEach-Object { [string]$_ })
        if (@('Prepared', 'Replacing', 'TasksPending') -notcontains $stage -or $markerRoot -eq '' -or $lockPath -eq '') {
            throw 'неповний вміст'
        }
    } catch {
        $messages.Add((New-BRAVODeployMessage 'Error' ('Позначку перерваного оновлення ' + $MarkerPath + ' не вдалося прочитати (' +
            $_.Exception.Message + '). Перевірте комплект і завдання Планувальника, потім видаліть її.')))
        return (& $finish $false)
    }

    $messages.Add((New-BRAVODeployMessage 'Warning' ('Попереднє оновлення ' + [string]$marker.fromVersion + ' -> ' + [string]$marker.toVersion +
        ' не завершено (етап ' + $stage + '). Комплект: ' + $markerRoot + '; backup: ' + $backupRoot +
        '; увімкнені до нього завдання в ' + $taskPath + ': ' + ($enabled -join ', '))))

    if (-not [string]::Equals($markerRoot.TrimEnd('\'), $RuntimeRoot.TrimEnd('\'), [StringComparison]::OrdinalIgnoreCase)) {
        $messages.Add((New-BRAVODeployMessage 'Error' ('Спершу запустіть скрипт із -RuntimeRoot ''' + $markerRoot + '''.')))
        return (& $finish $false)
    }
    if ($ReadOnly) {
        $messages.Add((New-BRAVODeployMessage 'Error' '-PreflightOnly нічого не змінює: запустіть скрипт без нього.'))
        return (& $finish $false)
    }

    $stream = $null
    try {
        $stream = Open-BRAVODeployOperationLock -Path $lockPath

        if ($stage -eq 'Replacing') {
            $backupManifest = Join-Path $backupRoot 'RUNTIME_MANIFEST.json'
            $isOldKit = $false
            if (Test-Path -LiteralPath $backupManifest -PathType Leaf) {
                $isOldKit = (Test-BRAVODeployRuntimeMatchesManifest -RuntimeRoot $RuntimeRoot `
                    -ManifestPath $backupManifest -ExcludeDirs $ExcludeDirs).IsMatch
            }
            if (-not $isOldKit) {
                $messages.Add((New-BRAVODeployMessage 'Error' ('Комплект замінено частково або нову версію не перевірено; завдання лишаються вимкненими. ' +
                    'Поверніть файли з backup (robocopy ''' + $backupRoot + ''' ''' + $RuntimeRoot + ''' /E /XF BRAVO.config BRAVO.local.config ' +
                    'і приберіть скрипти, яких немає в backup) або доведіть нову версію: BRAVO_RUNTIME_GUARD.ps1 з кодом 0, ' +
                    'BRAVO_SETUP.ps1 -Action Scheduler, BRAVO_SETUP.ps1 -ValidateOnly. Потім: ' +
                    (Get-BRAVODeployEnableCommandText $taskPath $enabled) + '; і видаліть ' + $MarkerPath)))
                return (& $finish $false)
            }
        }

        $failed = @(Enable-BRAVODeployTaskByName -TaskPath $taskPath -Names $enabled)
        if ($failed.Count -gt 0) {
            $messages.Add((New-BRAVODeployMessage 'Error' ('НЕ ПОВЕРНУТО завдання Планувальника: ' + ($failed -join '; ') +
                '. Увімкніть їх і повторіть запуск.')))
            return (& $finish $false)
        }
        Remove-Item -LiteralPath $MarkerPath -Force
        $messages.Add((New-BRAVODeployMessage 'Ok' 'комплект цілий, завдання попереднього прогону повернуто, позначку видалено'))
        return (& $finish $true)
    } catch {
        $messages.Add((New-BRAVODeployMessage 'Error' $_.Exception.Message))
        return (& $finish $false)
    } finally {
        if ($null -ne $stream) { $stream.Dispose() }
    }
}
