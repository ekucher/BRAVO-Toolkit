# Пауза завдань Планувальника на час заміни комплекту deploy\Update-BRAVOServer.ps1.
#
# Порядок: operation lock -> знімок увімкнених і вимкнених завдань -> файл-позначка
# -> вимкнення. Завдання лишаються вимкненими, доки не пройдено обидва гейти
# (BRAVO_SETUP -Action Scheduler і -ValidateOnly): інакше нова версія записала б
# себе в стан версії, і після відкату старий комплект завершувався б кодом 35.
# Повертаються ті, що увімкнув BRAVO_SETUP за конфігурацією, і власні (не з його
# переліку), крім вимкнених до оновлення. Позначка лежить у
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
        [Parameter(Mandatory = $true)][string]$ToVersion,
        # Імена, якими керує BRAVO_SETUP: їх Enabled вирішує конфігурація.
        [AllowEmptyCollection()][string[]]$ManagedNames = @()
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
            ManagedNames   = @($ManagedNames)
            SetupEnabled   = @()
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
    param([Parameter(Mandatory = $true)]$State, [Parameter(Mandatory = $true)][ValidateSet('Prepared', 'Replacing', 'TasksPending', 'VersionBlocked')][string]$Stage)
    $State.Stage = $Stage
    Write-BRAVODeployUpdateMarker -State $State
}

function Suspend-BRAVODeployKitTask {
    # Вимикає всі увімкнені зараз (після BRAVO_SETUP це можуть бути й нові).
    # Повертає завдання, які вимкнути не вдалося.
    param(
        [AllowNull()]$State,
        # Одразу після BRAVO_SETUP -Action Scheduler: запам'ятати, що він увімкнув.
        [switch]$AfterSetup
    )
    if ($null -eq $State) { return }
    $enabled = @(Get-BRAVODeployKitTask -TaskPath $State.TaskPath | Where-Object { $_.Settings.Enabled } |
        ForEach-Object { [string]$_.TaskName })
    if ($AfterSetup) { $State.SetupEnabled = $enabled }
    Disable-BRAVODeployTaskByName -TaskPath $State.TaskPath -Names $enabled
}

function Disable-BRAVODeployTaskByName {
    # Повертає завдання, які вимкнути не вдалося.
    param([Parameter(Mandatory = $true)][string]$TaskPath, [AllowNull()][AllowEmptyCollection()][string[]]$Names)
    foreach ($name in @($Names | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })) {
        try {
            [void](Disable-ScheduledTask -TaskPath $TaskPath -TaskName $name -ErrorAction Stop)
        } catch {
            $name + ' (' + $_.Exception.Message + ')'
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

function Get-BRAVODeployEnableCommandText {
    param([string]$TaskPath, [string[]]$Names)
    return (@($Names) | ForEach-Object { "Enable-ScheduledTask -TaskPath '" + $TaskPath + "' -TaskName '" + $_ + "'" }) -join '; '
}

function Get-BRAVODeployNewerVersionText {
    # Інструкція, коли на сервері вже записано вищу версію, ніж комплект у runtime.
    param(
        [Parameter(Mandatory = $true)][string]$TaskPath,
        [AllowEmptyCollection()][string[]]$Names = @(),
        [Parameter(Mandatory = $true)][string]$MarkerPath
    )
    return ('На сервері записано вищу версію, ніж у комплекті runtime: його завдання завершувалися б кодом 35 і копій не було б, ' +
        'тому вони лишаються вимкненими. Дія - за docs\BRAVO_526_TO_530_UPGRADE_NOTES.md із комплекту нової версії, розділ "Відкат", ' +
        '"Ручний: 5.3 уже працювала на сервері": або (A) завершити відкат (кроки 0, 4-7) і видалити ' + $MarkerPath +
        '; або (B) повернутися на нову версію: ' + (Get-BRAVODeployEnableCommandText $TaskPath $Names) +
        '; Remove-Item -LiteralPath ''' + $MarkerPath + '''; і одразу запустити Update-BRAVOServer.ps1 з -Tag нової версії.')
}

function Complete-BRAVODeployQuiesce {
    <#
        Єдине завершення паузи, повторний виклик нічого не робить.

            Untouched               повертаються увімкнені до оновлення
            Consistent              увімкнене BRAVO_SETUP і власні, крім вимкнених до оновлення
            Broken                  повертаються увімкнені до оновлення, позначка лишається
            Replacing (перервано)   завдання лишаються вимкненими, позначка лишається
            VersionBlocked          те саме: комплект старіший за записану версію

        Повертає [pscustomobject]@{ HasFailure; Messages }.
    #>
    param(
        [AllowNull()]$State,
        [Parameter(Mandatory = $true)][ValidateSet('Untouched', 'Replacing', 'Consistent', 'Broken', 'VersionBlocked')][string]$KitState
    )
    $messages = New-Object System.Collections.Generic.List[object]
    $hasFailure = $false
    if ($null -ne $State -and -not $State.Completed) {
        $State.Completed = $true
        try {
            if ($KitState -eq 'Replacing' -or $KitState -eq 'VersionBlocked') {
                $hasFailure = $true
                $notDisabled = @(Suspend-BRAVODeployKitTask -State $State)
                if ($notDisabled.Count -gt 0) {
                    $messages.Add((New-BRAVODeployMessage 'Error' ('НЕ ВИМКНЕНО завдання, вимкніть вручну: ' + ($notDisabled -join '; '))))
                }
                if ($KitState -eq 'VersionBlocked') {
                    Set-BRAVODeployQuiesceStage -State $State -Stage 'VersionBlocked'
                    $messages.Add((New-BRAVODeployMessage 'Error' (Get-BRAVODeployNewerVersionText -TaskPath $State.TaskPath `
                        -Names $State.EnabledBefore -MarkerPath $State.MarkerPath)))
                } else {
                    $messages.Add((New-BRAVODeployMessage 'Error' ('Заміну файлів перервано' +
                        $(if ($notDisabled.Count -eq 0) { ': завдання BRAVO вимкнені' } else { '' }) +
                        '. Позначка: ' + $State.MarkerPath + '; backup: ' + $State.BackupRoot + '. Запустіть скрипт ще раз.')))
                }
            } else {
                $existing = @(Get-BRAVODeployKitTask -TaskPath $State.TaskPath | ForEach-Object { [string]$_.TaskName })
                $wanted = @($State.EnabledBefore)
                if ($KitState -eq 'Consistent') {
                    $own = @($State.EnabledBefore | Where-Object { $State.ManagedNames -notcontains $_ -and $existing -contains $_ })
                    $wanted = @(@($State.SetupEnabled) + $own | Select-Object -Unique)
                    $left = @($State.EnabledBefore | Where-Object { $wanted -notcontains $_ })
                    if ($left.Count -gt 0) {
                        $messages.Add((New-BRAVODeployMessage 'Warning' ('За конфігурацією нового комплекту більше не вмикаються: ' + ($left -join ', '))))
                    }
                }
                $kept = @($wanted | Where-Object { $State.DisabledBefore -contains $_ })
                if ($kept.Count -gt 0) {
                    $wanted = @($wanted | Where-Object { $State.DisabledBefore -notcontains $_ })
                    $messages.Add((New-BRAVODeployMessage 'Warning' ('Вимкнені до оновлення лишено вимкненими: ' + ($kept -join ', ') +
                        '. Якщо їх потрібно ввімкнути: ' + (Get-BRAVODeployEnableCommandText $State.TaskPath $kept))))
                }
                # Відкат міг не дійти до BRAVO_SETUP, а вимкнене оператором - бути увімкненим.
                $notDisabled = @(Disable-BRAVODeployTaskByName -TaskPath $State.TaskPath -Names @(
                    Get-BRAVODeployKitTask -TaskPath $State.TaskPath |
                        Where-Object { $_.Settings.Enabled -and $State.DisabledBefore -contains $_.TaskName } |
                        ForEach-Object { [string]$_.TaskName }))
                if ($notDisabled.Count -gt 0) {
                    $hasFailure = $true
                    $messages.Add((New-BRAVODeployMessage 'Error' ('Вимкнені до оновлення завдання не вдалося вимкнути знову: ' + ($notDisabled -join '; '))))
                }

                $failed = @(Enable-BRAVODeployTaskByName -TaskPath $State.TaskPath -Names $wanted)
                if ($failed.Count -gt 0) {
                    $hasFailure = $true
                    $messages.Add((New-BRAVODeployMessage 'Error' ('НЕ ПОВЕРНУТО завдання Планувальника в ' + $State.TaskPath + ': ' +
                        ($failed -join '; ') + '. Увімкніть: ' + (Get-BRAVODeployEnableCommandText $State.TaskPath $wanted))))
                    if ($KitState -ne 'Broken') {
                        $State.EnabledBefore = $wanted
                        Set-BRAVODeployQuiesceStage -State $State -Stage 'TasksPending'
                    }
                } else {
                    $messages.Add((New-BRAVODeployMessage 'Ok' ('завдання Планувальника повернуто (увімкнено: ' + $wanted.Count + ')')))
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
                ' Перевірте завдання в ' + $State.TaskPath + ' вручну; увімкнені до оновлення: ' + (@($State.EnabledBefore) -join ', '))))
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
        # Викликається лише для заміненого комплекту: записана на сервері версія,
        # вища за нього, або $null.
        [AllowNull()][scriptblock]$NewerVersionCheck,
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
        if (@('Prepared', 'Replacing', 'TasksPending', 'VersionBlocked') -notcontains $stage -or $markerRoot -eq '' -or $lockPath -eq '') {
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

        $blocked = $null
        if ($stage -eq 'VersionBlocked') {
            $blocked = Get-BRAVODeployNewerVersionText -TaskPath $taskPath -Names $enabled -MarkerPath $MarkerPath
        } elseif ($stage -eq 'Replacing') {
            $backupManifest = Join-Path $backupRoot 'RUNTIME_MANIFEST.json'
            $isOldKit = $false
            if (Test-Path -LiteralPath $backupManifest -PathType Leaf) {
                $isOldKit = (Test-BRAVODeployRuntimeMatchesManifest -RuntimeRoot $RuntimeRoot `
                    -ManifestPath $backupManifest -ExcludeDirs $ExcludeDirs).IsMatch
            }
            if (-not $isOldKit) {
                $blocked = 'Комплект замінено частково або нову версію не перевірено. ' +
                    'Поверніть файли з backup (robocopy ''' + $backupRoot + ''' ''' + $RuntimeRoot + ''' /E /XF BRAVO.config BRAVO.local.config ' +
                    'і приберіть скрипти, яких немає в backup) або доведіть нову версію: BRAVO_RUNTIME_GUARD.ps1 з кодом 0, ' +
                    'BRAVO_SETUP.ps1 -Action Scheduler, BRAVO_SETUP.ps1 -ValidateOnly. Потім: ' +
                    (Get-BRAVODeployEnableCommandText $taskPath $enabled) + '; і видаліть ' + $MarkerPath
            } elseif ($null -ne $NewerVersionCheck -and $null -ne (& $NewerVersionCheck)) {
                $blocked = Get-BRAVODeployNewerVersionText -TaskPath $taskPath -Names $enabled -MarkerPath $MarkerPath
            }
        }
        if ($null -ne $blocked) {
            # Прогін могли обірвати, коли завдання вже були увімкнені.
            $notDisabled = @(Disable-BRAVODeployTaskByName -TaskPath $taskPath -Names @(
                Get-BRAVODeployKitTask -TaskPath $taskPath | Where-Object { $_.Settings.Enabled } | ForEach-Object { [string]$_.TaskName }))
            $messages.Add((New-BRAVODeployMessage 'Error' $(if ($notDisabled.Count -eq 0) { 'Завдання BRAVO вимкнені.' }
                else { 'НЕ ВИМКНЕНО завдання, вимкніть вручну: ' + ($notDisabled -join '; ') + '.' })))
            $messages.Add((New-BRAVODeployMessage 'Error' $blocked))
            return (& $finish $false)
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
