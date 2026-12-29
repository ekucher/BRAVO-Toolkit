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
# Папок завдань може бути дві: де їх зареєстрував встановлений комплект і куди
# запише інсталятор нового. Перша в переліку - основна: її завдання в стані й
# позначці названо лише іменем (як у позначці попереднього формату), завдання
# іншої - повним шляхом \Папка\Ім'я. Однойменні завдання двох папок так не
# змішуються, а з однією папкою нічого не змінюється.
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

function Get-BRAVODeployTaskFolderList {
    # Папки завдань без повторів; основна - перша.
    param(
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$TaskPath,
        [AllowNull()][AllowEmptyCollection()][string[]]$OtherTaskPath = @()
    )
    $folders = @(ConvertTo-BRAVODeployTaskPath -TaskPath $TaskPath)
    foreach ($other in @($OtherTaskPath | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })) {
        $folder = ConvertTo-BRAVODeployTaskPath -TaskPath $other
        if ($folders -notcontains $folder) { $folders += $folder }
    }
    return $folders
}

function Resolve-BRAVODeployTaskKey {
    # Запис стану чи позначки -> папка й ім'я. Запис без '\' - завдання основної папки.
    param([Parameter(Mandatory = $true)][string]$TaskPath, [Parameter(Mandatory = $true)][string]$Key)
    $cut = $Key.LastIndexOf('\')
    if ($cut -lt 0) { return [pscustomobject]@{ TaskPath = $TaskPath; TaskName = $Key } }
    return [pscustomobject]@{ TaskPath = $Key.Substring(0, $cut + 1); TaskName = $Key.Substring($cut + 1) }
}

function Get-BRAVODeployTaskKeyText {
    # Як назвати завдання операторові: з однією папкою - іменем, з двома - повним шляхом.
    param(
        [Parameter(Mandatory = $true)][string]$TaskPath,
        [AllowNull()][AllowEmptyCollection()][string[]]$Key,
        [switch]$Qualified
    )
    foreach ($item in @($Key | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })) {
        if (-not $Qualified) { $item; continue }
        $task = Resolve-BRAVODeployTaskKey -TaskPath $TaskPath -Key $item
        $task.TaskPath + $task.TaskName
    }
}

function Get-BRAVODeployKitTask {
    # Відсутня папка - це "завдань немає"; будь-яка інша помилка читання летить
    # далі, бо без переліку заміняти файли не можна.
    param(
        [Parameter(Mandatory = $true)][string]$TaskPath,
        # Імена комплекту з конфігурації: у корені вони не мусять починатися з BRAVO.
        [AllowNull()][AllowEmptyCollection()][string[]]$Names = @()
    )
    try {
        $tasks = @(Get-ScheduledTask -TaskPath $TaskPath -ErrorAction Stop)
    } catch {
        if ($_.CategoryInfo.Category -eq [System.Management.Automation.ErrorCategory]::ObjectNotFound) { return }
        throw
    }
    # У корені Планувальника лежать і чужі завдання.
    if ($TaskPath -eq '\') { $tasks = @($tasks | Where-Object { $_.TaskName -like 'BRAVO*' -or @($Names) -contains $_.TaskName }) }
    return $tasks
}

function Get-BRAVODeployKitTaskEntry {
    # Завдання комплекту в усіх його папках: Key (запис стану), TaskPath, TaskName, Task.
    param(
        [Parameter(Mandatory = $true)][string[]]$TaskPaths,
        [AllowNull()][AllowEmptyCollection()][string[]]$Names = @()
    )
    # У записах стану ім'я може стояти з папкою; фільтр кореня порівнює самі імена.
    $plain = @($Names | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | ForEach-Object { ($_ -split '\\')[-1] })
    foreach ($folder in $TaskPaths) {
        foreach ($task in @(Get-BRAVODeployKitTask -TaskPath $folder -Names $plain)) {
            if ($null -eq $task) { continue }
            $name = [string]$task.TaskName
            [pscustomobject]@{
                Key      = $(if ($folder -eq $TaskPaths[0]) { $name } else { $folder + $name })
                TaskPath = $folder
                TaskName = $name
                Task     = $task
            }
        }
    }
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
        schemaVersion = 2
        stage         = $State.Stage
        runtimeRoot   = $State.RuntimeRoot
        backupRoot    = $State.BackupRoot
        stagedRoot    = $State.StagedRoot
        fromVersion   = $State.FromVersion
        toVersion     = $State.ToVersion
        lockPath      = $State.LockPath
        taskPath      = $State.TaskPath
        taskPaths     = @($State.TaskPaths)
        enabledTasks  = @($State.EnabledBefore)
        namesBefore   = @($State.NamesBefore)
        managedNames  = @($State.ManagedNames)
        rollbackFailed = [bool]$State.RollbackFailed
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
        [AllowEmptyCollection()][string[]]$ManagedNames = @(),
        # Папка, куди завдання запише інсталятор нового комплекту, якщо вона інша.
        [AllowNull()][AllowEmptyCollection()][string[]]$OtherTaskPath = @(),
        # Перевірений staged-комплект цього прогону: за ним наступний запуск
        # зможе точно відновити runtime після переривання.
        [string]$StagedRoot = ''
    )
    $stream = Open-BRAVODeployOperationLock -Path $LockPath
    try {
        $folders = @(Get-BRAVODeployTaskFolderList -TaskPath $TaskPath -OtherTaskPath $OtherTaskPath)
        $tasks = @(Get-BRAVODeployKitTaskEntry -TaskPaths $folders -Names $ManagedNames)
        $state = [pscustomobject]@{
            Stage          = 'Prepared'
            TaskPath       = $folders[0]
            TaskPaths      = $folders
            LockPath       = $LockPath
            LockStream     = $stream
            MarkerPath     = $MarkerPath
            RuntimeRoot    = $RuntimeRoot
            BackupRoot     = $BackupRoot
            StagedRoot     = $StagedRoot
            FromVersion    = $FromVersion
            ToVersion      = $ToVersion
            EnabledBefore  = @($tasks | Where-Object { $_.Task.Settings.Enabled } | ForEach-Object { $_.Key })
            DisabledBefore = @($tasks | Where-Object { -not $_.Task.Settings.Enabled } | ForEach-Object { $_.Key })
            ManagedNames   = @($ManagedNames)
            NamesBefore    = @($tasks | ForEach-Object { $_.Key })
            SetupEnabled   = @()
            RollbackFailed = $false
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
    $enabled = @(Get-BRAVODeployKitTaskEntry -TaskPaths $State.TaskPaths -Names $State.ManagedNames |
        Where-Object { $_.Task.Settings.Enabled } | ForEach-Object { $_.Key })
    if ($AfterSetup) { $State.SetupEnabled = $enabled }
    Disable-BRAVODeployTaskByName -TaskPath $State.TaskPath -Names $enabled -Qualified:(@($State.TaskPaths).Count -gt 1)
}

function Disable-BRAVODeployTaskByName {
    # Повертає завдання, які вимкнути не вдалося.
    param(
        # Основна папка: записи без папки належать їй.
        [Parameter(Mandatory = $true)][string]$TaskPath,
        [AllowNull()][AllowEmptyCollection()][string[]]$Names,
        [switch]$Qualified
    )
    foreach ($name in @($Names | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })) {
        $task = Resolve-BRAVODeployTaskKey -TaskPath $TaskPath -Key $name
        try {
            [void](Disable-ScheduledTask -TaskPath $task.TaskPath -TaskName $task.TaskName -ErrorAction Stop)
        } catch {
            [string](Get-BRAVODeployTaskKeyText -TaskPath $TaskPath -Key $name -Qualified:$Qualified) + ' (' + $_.Exception.Message + ')'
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
        $running = @(Get-BRAVODeployTaskKeyText -TaskPath $State.TaskPath -Qualified:(@($State.TaskPaths).Count -gt 1) -Key @(
            Get-BRAVODeployKitTaskEntry -TaskPaths $State.TaskPaths -Names $State.ManagedNames |
                Where-Object { $_.Task.State -eq 'Running' -or $_.Task.State -eq 'Queued' } |
                ForEach-Object { $_.Key }))
        if ($running.Count -eq 0 -or (Get-Date) -ge $deadline) { return $running }
        Start-Sleep -Seconds $PollSeconds
    }
}

function Enable-BRAVODeployTaskByName {
    # Повертає завдання, які лишилися не увімкненими.
    param(
        # Основна папка: записи без папки належать їй.
        [Parameter(Mandatory = $true)][string]$TaskPath,
        [AllowNull()][AllowEmptyCollection()][string[]]$Names,
        [switch]$Qualified
    )
    foreach ($name in @($Names | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })) {
        $target = Resolve-BRAVODeployTaskKey -TaskPath $TaskPath -Key $name
        $label = [string](Get-BRAVODeployTaskKeyText -TaskPath $TaskPath -Key $name -Qualified:$Qualified)
        try {
            # Ім'я вже відібране викликачем, тож фільтр кореня його не відсіює.
            $task = @(Get-BRAVODeployKitTask -TaskPath $target.TaskPath -Names @($target.TaskName) |
                Where-Object { $_.TaskName -eq $target.TaskName })
            if ($task.Count -eq 0) { $label + ' (завдання не знайдено)'; continue }
            if (-not $task[0].Settings.Enabled) {
                [void](Enable-ScheduledTask -TaskPath $target.TaskPath -TaskName $target.TaskName -ErrorAction Stop)
            }
        } catch {
            $label + ' (' + $_.Exception.Message + ')'
        }
    }
}

function Remove-BRAVODeployNewKitTask {
    # Відкат: завдання, яких до оновлення не було і які зареєстрував BRAVO_SETUP
    # нового комплекту. Старий комплект їх не знає, а залишені вимкненими вони
    # наступне оновлення прийняло б за вимкнені оператором. Решта не чіпаються.
    param(
        [Parameter(Mandatory = $true)][string]$TaskPath,
        [AllowEmptyCollection()][string[]]$NamesBefore = @(),
        [AllowEmptyCollection()][string[]]$ManagedNames = @(),
        [AllowNull()][AllowEmptyCollection()][string[]]$OtherTaskPath = @()
    )
    $removed = New-Object System.Collections.Generic.List[string]
    $failed = New-Object System.Collections.Generic.List[string]
    $folders = @(Get-BRAVODeployTaskFolderList -TaskPath $TaskPath -OtherTaskPath $OtherTaskPath)
    try {
        $new = @(Get-BRAVODeployKitTaskEntry -TaskPaths $folders -Names $ManagedNames |
            Where-Object { $ManagedNames -contains $_.TaskName -and $NamesBefore -notcontains $_.Key })
    } catch {
        $new = @()
        $failed.Add('не вдалося прочитати завдання ' + ($folders -join ', ') + ' (' + $_.Exception.Message + ')')
    }
    foreach ($entry in $new) {
        $name = [string](Get-BRAVODeployTaskKeyText -TaskPath $folders[0] -Key $entry.Key -Qualified:($folders.Count -gt 1))
        try {
            Unregister-ScheduledTask -TaskPath $entry.TaskPath -TaskName $entry.TaskName -Confirm:$false -ErrorAction Stop
            $removed.Add($name)
        } catch {
            $failed.Add('не прибрано нове завдання ' + $name + ' (' + $_.Exception.Message + '). Приберіть: ' +
                "Unregister-ScheduledTask -TaskPath '" + $entry.TaskPath + "' -TaskName '" + $entry.TaskName + "' -Confirm:`$false")
        }
    }
    return [pscustomobject]@{ Removed = $removed.ToArray(); Failed = $failed.ToArray() }
}

function Get-BRAVODeployEnableCommandText {
    param([string]$TaskPath, [string[]]$Names)
    return (@($Names | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }) | ForEach-Object {
            $task = Resolve-BRAVODeployTaskKey -TaskPath $TaskPath -Key $_
            "Enable-ScheduledTask -TaskPath '" + $task.TaskPath + "' -TaskName '" + $task.TaskName + "'"
        }) -join '; '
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
            RestoredWithNewTasks    як Untouched, але позначка лишається: не прибрано нові завдання
            Replacing (перервано)   завдання лишаються вимкненими, позначка лишається
            Broken                  те саме: відкат не вдався, файли комплекту не підтверджено
            VersionBlocked          те саме: комплект старіший за записану версію

        Повертає [pscustomobject]@{ HasFailure; Messages }.
    #>
    param(
        [AllowNull()]$State,
        [Parameter(Mandatory = $true)][ValidateSet('Untouched', 'Replacing', 'Consistent', 'RestoredWithNewTasks', 'Broken', 'VersionBlocked')][string]$KitState
    )
    $messages = New-Object System.Collections.Generic.List[object]
    $hasFailure = $false
    if ($null -ne $State -and -not $State.Completed) {
        $State.Completed = $true
        $folders = @($State.TaskPaths)
        $qualified = $folders.Count -gt 1
        $text = { param($Keys) @(Get-BRAVODeployTaskKeyText -TaskPath $State.TaskPath -Key $Keys -Qualified:$qualified) }
        try {
            if (@('Replacing', 'Broken', 'VersionBlocked') -contains $KitState) {
                $hasFailure = $true
                $notDisabled = @(Suspend-BRAVODeployKitTask -State $State)
                if ($notDisabled.Count -gt 0) {
                    $messages.Add((New-BRAVODeployMessage 'Error' ('НЕ ВИМКНЕНО завдання, вимкніть вручну: ' + ($notDisabled -join '; '))))
                }
                if ($KitState -eq 'VersionBlocked') {
                    Set-BRAVODeployQuiesceStage -State $State -Stage 'VersionBlocked'
                    $messages.Add((New-BRAVODeployMessage 'Error' (Get-BRAVODeployNewerVersionText -TaskPath $State.TaskPath `
                        -Names $State.EnabledBefore -MarkerPath $State.MarkerPath)))
                } elseif ($KitState -eq 'Broken') {
                    $State.RollbackFailed = $true
                    Set-BRAVODeployQuiesceStage -State $State -Stage 'Replacing'
                    $messages.Add((New-BRAVODeployMessage 'Error' ('Відкат не підтверджено' +
                        $(if ($notDisabled.Count -eq 0) { ', тому завдання BRAVO лишаються вимкненими' } else { '' }) +
                        ': РЕЗЕРВНІ КОПІЇ НЕ СТВОРЮВАТИМУТЬСЯ, доки комплект не відновлено. Скрипти BRAVO вручну не запускайте.')))
                    $messages.Add((New-BRAVODeployMessage 'Error' ('Що робити: 1) усуньте причину з рядків [FAIL] (наприклад, закрийте програму, ' +
                        'що тримає файл); 2) запустіть цей скрипт ще раз із тими самими параметрами: він відновить файли з backup і поверне завдання ' +
                        'або назве наступні команди; 3) якщо не допомогло - docs\BRAVO_526_TO_530_UPGRADE_NOTES.md із комплекту нової версії, розділ "Відкат", "Ручний", а після ' +
                        'відновлення: ' + (Get-BRAVODeployEnableCommandText $State.TaskPath $State.EnabledBefore) +
                        '; Remove-Item -LiteralPath ''' + $State.MarkerPath + '''. Backup: ' + $State.BackupRoot)))
                } else {
                    $messages.Add((New-BRAVODeployMessage 'Error' ('Заміну файлів перервано' +
                        $(if ($notDisabled.Count -eq 0) { ': завдання BRAVO вимкнені' } else { '' }) +
                        '. Позначка: ' + $State.MarkerPath + '; backup: ' + $State.BackupRoot + '. Запустіть скрипт ще раз.')))
                }
            } else {
                $names = @($State.ManagedNames) + @($State.EnabledBefore) + @($State.DisabledBefore)
                $existing = @(Get-BRAVODeployKitTaskEntry -TaskPaths $folders -Names $names | ForEach-Object { $_.Key })
                $wanted = @($State.EnabledBefore)
                if ($KitState -eq 'Consistent') {
                    # Власне - за іменем: однойменне із завданням комплекту в старій папці власним не є.
                    $own = @($State.EnabledBefore | Where-Object {
                            $State.ManagedNames -notcontains (Resolve-BRAVODeployTaskKey -TaskPath $State.TaskPath -Key $_).TaskName -and
                            $existing -contains $_ })
                    $wanted = @(@($State.SetupEnabled) + $own | Select-Object -Unique)
                    $left = @($State.EnabledBefore | Where-Object { $wanted -notcontains $_ })
                    if ($left.Count -gt 0) {
                        # Завдання комплекту в папці, куди новий комплект нічого не записав,
                        # працювали б поруч із новими: вони лишаються вимкненими.
                        $messages.Add((New-BRAVODeployMessage 'Warning' ('За конфігурацією нового комплекту більше не вмикаються: ' +
                            ((& $text $left) -join ', ') + $(if ($qualified) {
                                '. Новий комплект реєструє завдання в ' + $folders[-1] +
                                '; завдання комплекту з іншої папки лишено вимкненими, щоб вони не працювали поруч із новими. Непотрібні видаліть.'
                            } else { '' }))))
                    }
                }
                $kept = @($wanted | Where-Object { $State.DisabledBefore -contains $_ })
                if ($kept.Count -gt 0) {
                    $wanted = @($wanted | Where-Object { $State.DisabledBefore -notcontains $_ })
                    $messages.Add((New-BRAVODeployMessage 'Warning' ('Вимкнені до оновлення лишено вимкненими: ' + ((& $text $kept) -join ', ') +
                        '. Якщо їх потрібно ввімкнути: ' + (Get-BRAVODeployEnableCommandText $State.TaskPath $kept))))
                }
                # Відкат міг не дійти до BRAVO_SETUP, а вимкнене оператором - бути увімкненим.
                $notDisabled = @(Disable-BRAVODeployTaskByName -TaskPath $State.TaskPath -Qualified:$qualified -Names @(
                    Get-BRAVODeployKitTaskEntry -TaskPaths $folders -Names $names |
                        Where-Object { $_.Task.Settings.Enabled -and $State.DisabledBefore -contains $_.Key } |
                        ForEach-Object { $_.Key }))
                if ($notDisabled.Count -gt 0) {
                    $hasFailure = $true
                    $messages.Add((New-BRAVODeployMessage 'Error' ('Вимкнені до оновлення завдання не вдалося вимкнути знову: ' + ($notDisabled -join '; '))))
                }

                $failed = @(Enable-BRAVODeployTaskByName -TaskPath $State.TaskPath -Names $wanted -Qualified:$qualified)
                if ($failed.Count -gt 0) {
                    $hasFailure = $true
                    $messages.Add((New-BRAVODeployMessage 'Error' ('НЕ ПОВЕРНУТО завдання Планувальника в ' + ($folders -join ', ') + ': ' +
                        ($failed -join '; ') + '. Увімкніть: ' + (Get-BRAVODeployEnableCommandText $State.TaskPath $wanted))))
                } else {
                    $messages.Add((New-BRAVODeployMessage 'Ok' ('завдання Планувальника повернуто (увімкнено: ' + $wanted.Count + ')')))
                }
                if ($KitState -ne 'RestoredWithNewTasks') {
                    # Без позначки наступний запуск прийняв би невимкнене за увімкнене оператором.
                    if ($failed.Count -gt 0 -or $notDisabled.Count -gt 0) {
                        $State.EnabledBefore = $wanted
                        Set-BRAVODeployQuiesceStage -State $State -Stage 'TasksPending'
                    } else {
                        Remove-Item -LiteralPath $State.MarkerPath -Force
                    }
                }
                if ($KitState -eq 'RestoredWithNewTasks') {
                    $messages.Add((New-BRAVODeployMessage 'Warning' ('Файли попереднього комплекту повернуто, але прибрано не всі завдання нової версії. ' +
                        'Позначка ' + $State.MarkerPath + ' лишається: приберіть їх названими командами, наступний запуск скрипта перевірить це й видалить її.')))
                }
            }
        } catch {
            $hasFailure = $true
            $messages.Add((New-BRAVODeployMessage 'Error' ('Завершення паузи завдань не виконано: ' + $_.Exception.Message +
                ' Перевірте завдання в ' + ($folders -join ', ') + ' вручну; увімкнені до оновлення: ' + ((& $text $State.EnabledBefore) -join ', '))))
        } finally {
            if ($null -ne $State.LockStream) { $State.LockStream.Dispose() }
        }
    }
    return [pscustomobject]@{ HasFailure = $hasFailure; Messages = $messages.ToArray() }
}

function Get-BRAVODeployRestoreSource {
    # Комплект, за яким можна точно прибрати додане новою версією: окремий від
    # runtime, тієї самої версії й цілий. Інакше $null.
    param(
        [AllowNull()][AllowEmptyCollection()][string[]]$Candidates,
        [Parameter(Mandatory = $true)][string]$RuntimeRoot,
        [Parameter(Mandatory = $true)][string]$Version,
        [string[]]$ExcludeDirs = @()
    )
    $runtime = [System.IO.Path]::GetFullPath($RuntimeRoot).TrimEnd('\') + '\'
    foreach ($candidate in @($Candidates | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })) {
        try {
            $full = [System.IO.Path]::GetFullPath($candidate).TrimEnd('\') + '\'
            # Комплект усередині runtime (чи навпаки) зробив би чужі файли "доданими".
            if ($full.StartsWith($runtime, [StringComparison]::OrdinalIgnoreCase) -or
                $runtime.StartsWith($full, [StringComparison]::OrdinalIgnoreCase)) { continue }
            $kitVersion = (Get-Content -LiteralPath (Join-Path $candidate 'VERSION.json') -Raw -Encoding UTF8 -ErrorAction Stop |
                ConvertFrom-Json).packageVersion
            if ([string]$kitVersion -ne $Version) { continue }
            if ((Test-BRAVODeployRuntimeMatchesManifest -RuntimeRoot $candidate `
                    -ManifestPath (Join-Path $candidate 'RUNTIME_MANIFEST.json') -ExcludeDirs $ExcludeDirs).IsMatch) {
                return $candidate
            }
        } catch {
            continue
        }
    }
    return $null
}

function Get-BRAVODeployNoBackupWarning {
    # Текст, якщо після оновлення копії не створюватимуться; інакше $null.
    param(
        [Parameter(Mandatory = $true)][string]$TaskPath,
        [Parameter(Mandatory = $true)][string]$BackupTaskName,
        [AllowEmptyCollection()][string[]]$ManagedNames = @(),
        [AllowNull()][AllowEmptyCollection()][string[]]$OtherTaskPath = @()
    )
    $folders = @(Get-BRAVODeployTaskFolderList -TaskPath $TaskPath -OtherTaskPath $OtherTaskPath)
    try {
        $tasks = @(Get-BRAVODeployKitTaskEntry -TaskPaths $folders -Names (@($ManagedNames) + $BackupTaskName))
    } catch {
        return ('не вдалося перевірити завдання ' + ($folders -join ', ') + ': переконайтеся, що ' + $BackupTaskName + ' увімкнене, інакше копій не буде.')
    }
    $backup = @($tasks | Where-Object { $_.TaskName -eq $BackupTaskName })
    $backupEnabled = @($backup | Where-Object { $_.Task.Settings.Enabled }).Count -gt 0
    if ($backupEnabled -and @($tasks | Where-Object { $_.Task.Settings.Enabled }).Count -gt 0) { return $null }
    # Остання папка - та, куди завдання записав новий комплект.
    $folder = $(if ($backup.Count -gt 0) { $backup[-1].TaskPath } else { $folders[-1] })
    return ('РЕЗЕРВНІ КОПІЇ НЕ СТВОРЮВАТИМУТЬСЯ, доки завдання не ввімкнуть: ' + $BackupTaskName + ' у ' + $folder +
        ' не ввімкнене. Увімкніть: ' + (Get-BRAVODeployEnableCommandText $folder @($BackupTaskName)))
}

function Resolve-BRAVODeployInterruptedUpdate {
    # Позначка попереднього прогону. CanContinue=$false зупиняє скрипт.
    # Завдання вмикаються лише коли комплект цілий: заміна не починалась, уже
    # перевірена або runtime повністю дорівнює комплекту з backup.
    param(
        [Parameter(Mandatory = $true)][string]$MarkerPath,
        [Parameter(Mandatory = $true)][string]$RuntimeRoot,
        [string[]]$ExcludeDirs = @(),
        [string[]]$ExcludeFiles = @(),
        # Корінь комплекту, з якого запущено скрипт, і сам скрипт.
        [string]$KitRoot = '',
        [string]$ScriptPath = '',
        # param($Version, $StagedRoot): записана на сервері версія, вища за
        # $Version, або $null.
        [AllowNull()][scriptblock]$NewerVersionCheck,
        # Реєструє завдання з комплекту в runtime; повертає текст проблеми або $null.
        [AllowNull()][scriptblock]$TaskRegistration,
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
        # Позначка попереднього формату має одну папку, а завдання в ній названо іменами.
        $folders = @(Get-BRAVODeployTaskFolderList -TaskPath $taskPath -OtherTaskPath $(
            if ($null -ne $marker.PSObject.Properties['taskPaths']) { @($marker.taskPaths | ForEach-Object { [string]$_ }) } else { @() }))
        $qualified = $folders.Count -gt 1
        $enabled = @($marker.enabledTasks | ForEach-Object { [string]$_ })
        $fromVersion = [string]$marker.fromVersion
        $toVersion = [string]$marker.toVersion
        $markerStaged = $(if ($null -ne $marker.PSObject.Properties['stagedRoot']) { [string]$marker.stagedRoot } else { '' })
        $rollbackFailed = ($null -ne $marker.PSObject.Properties['rollbackFailed'] -and [bool]$marker.rollbackFailed)
        # Позначка попередньої збірки цих полів не має: тоді нічого не прибирається.
        $hasSnapshot = ($null -ne $marker.PSObject.Properties['namesBefore'] -and $null -ne $marker.PSObject.Properties['managedNames'])
        $namesBefore = @(); $managedNames = @()
        if ($hasSnapshot) {
            $namesBefore = @($marker.namesBefore | ForEach-Object { [string]$_ })
            $managedNames = @($marker.managedNames | ForEach-Object { [string]$_ })
        }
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
        '; увімкнені до нього завдання в ' + ($folders -join ', ') + ': ' +
        (@(Get-BRAVODeployTaskKeyText -TaskPath $taskPath -Key $enabled -Qualified:$qualified) -join ', '))))
    if ($rollbackFailed) {
        $messages.Add((New-BRAVODeployMessage 'Warning' ('Відкат того оновлення не вдався: файли комплекту не підтверджено, завдання BRAVO ' +
            'вимкнено, резервні копії відтоді не створюються.')))
    }
    if ($stage -eq 'Prepared' -and $backupRoot -ne '' -and (Test-Path -LiteralPath $backupRoot)) {
        $messages.Add((New-BRAVODeployMessage 'Warning' ('Каталог ' + $backupRoot + ' лишився від перерваного прогону: копія в ньому може бути неповною, ' +
            'файли комплекту тоді ще не замінювались. Його можна видалити.')))
    }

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

        $taskNames = @($managedNames) + @($enabled) + @($namesBefore)
        $isOldKit = $false
        $trust = $null
        if (@('Replacing', 'VersionBlocked') -contains $stage) {
            $backupManifest = Join-Path $backupRoot 'RUNTIME_MANIFEST.json'
            # Копію міг створити старий оновлювач, який прав на неї не закривав.
            $trust = Get-BRAVODeployBackupTrust -RuntimeRoot $RuntimeRoot -BackupRoot $backupRoot
            if ($trust.Allowed -and $trust.Message) { $messages.Add((New-BRAVODeployMessage 'Warning' $trust.Message)) }
            if ($trust.Allowed -and (Test-Path -LiteralPath $backupManifest -PathType Leaf)) {
                $isOldKit = (Test-BRAVODeployRuntimeMatchesManifest -RuntimeRoot $RuntimeRoot `
                    -ManifestPath $backupManifest -ExcludeDirs $ExcludeDirs).IsMatch
            }
        }

        $newer = $null
        if (@('Replacing') -contains $stage -and $null -ne $NewerVersionCheck) {
            $newer = & $NewerVersionCheck $fromVersion $markerStaged
        }

        # Замінено частково: файли повертаються лише з підтвердженого backup і
        # лише коли повернутий комплект не впреться в код 35.
        $reason = ''
        if ($stage -eq 'Replacing' -and -not $isOldKit) {
            # Перерваний прогін міг лишити завдання увімкненими або запущеними.
            # Чужі завдання не чіпаються; без знімка в позначці - уся тека комплекту.
            $plainNames = @($taskNames | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | ForEach-Object { (Resolve-BRAVODeployTaskKey -TaskPath $taskPath -Key $_).TaskName })
            $ours = { -not $hasSnapshot -or $plainNames -contains $_.TaskName }
            $stopped = @(Get-BRAVODeployKitTaskEntry -TaskPaths $folders -Names $taskNames | Where-Object $ours |
                Where-Object { $_.Task.Settings.Enabled } | ForEach-Object { $_.Key })
            $notDisabled = @(Disable-BRAVODeployTaskByName -TaskPath $taskPath -Names $stopped -Qualified:$qualified)
            $running = @(Get-BRAVODeployTaskKeyText -TaskPath $taskPath -Qualified:$qualified -Key @(
                Get-BRAVODeployKitTaskEntry -TaskPaths $folders -Names $taskNames | Where-Object $ours |
                    Where-Object { $_.Task.State -eq 'Running' -or $_.Task.State -eq 'Queued' } | ForEach-Object { $_.Key }))
            if ($notDisabled.Count -gt 0 -or $running.Count -gt 0) {
                $messages.Add((New-BRAVODeployMessage 'Error' ('Runtime не змінено. ' +
                    $(if ($notDisabled.Count -gt 0) { 'НЕ ВИМКНЕНО завдання, вимкніть вручну: ' + ($notDisabled -join '; ') + '. ' } else { '' }) +
                    $(if ($running.Count -gt 0) { 'Виконуються завдання: ' + ($running -join ', ') + '. ' } else { '' }) +
                    'Потім запустіть скрипт ще раз.')))
                return (& $finish $false)
            }

            $backupConfirmed = $false
            if ($trust.Allowed -and (Test-Path -LiteralPath $backupManifest -PathType Leaf)) {
                $backupConfirmed = (Test-BRAVODeployRuntimeMatchesManifest -RuntimeRoot $backupRoot `
                    -ManifestPath $backupManifest -ExcludeDirs $ExcludeDirs).IsMatch
            }
            if (-not $trust.Allowed) {
                $reason = $trust.Message
            } elseif (-not $backupConfirmed) {
                $reason = 'backup ' + $backupRoot + ' не збігається з власним RUNTIME_MANIFEST.json'
            } elseif ($null -ne $newer) {
                $reason = 'на сервері вже записано версію ' + $newer + ', і повернутий комплект завершувався б кодом 35'
            } else {
                $source = Get-BRAVODeployRestoreSource -Candidates @($markerStaged, $KitRoot) -RuntimeRoot $RuntimeRoot `
                    -Version $toVersion -ExcludeDirs $ExcludeDirs
                if (-not $source) {
                    $messages.Add((New-BRAVODeployMessage 'Error' ('Комплект замінено частково; runtime не змінено. Запустіть Update-BRAVOServer.ps1 ' +
                        'з повністю розпакованого комплекту ' + $toVersion + ' (не лише deploy\): він відновить файли з backup сам.')))
                    return (& $finish $false)
                }
                $messages.Add((New-BRAVODeployMessage 'Warning' ('Комплект замінено частково: точне відновлення з ' + $backupRoot)))
                $restore = Invoke-BRAVODeployExactRestore -RuntimeRoot $RuntimeRoot -BackupRoot $backupRoot -StagedRoot $source `
                    -ExcludeFiles $ExcludeFiles -ExcludeDirs $ExcludeDirs
                $check = Test-BRAVODeployRuntimeMatchesManifest -RuntimeRoot $RuntimeRoot -ManifestPath $backupManifest -ExcludeDirs $ExcludeDirs
                if (@($restore.Errors).Count -gt 0 -or -not $check.IsMatch) {
                    $messages.Add((New-BRAVODeployMessage 'Error' ('Відновлення не завершено: ' +
                        (@(@($restore.Errors) + @($check.Problems) | Select-Object -First 10) -join '; ') +
                        '. Усуньте причину (наприклад, закрийте програму, що тримає файл) і запустіть скрипт ще раз.')))
                    return (& $finish $false)
                }
                $messages.Add((New-BRAVODeployMessage 'Ok' ('файли відновлено (повернуто ' + @($restore.Restored).Count +
                    ', прибрано доданих ' + @($restore.Removed).Count + '): runtime збігається з RUNTIME_MANIFEST.json версії ' + $fromVersion)))
                $isOldKit = $true
            }
        }

        # Нові завдання перерваного оновлення зайві; повторний прогін створить їх знову.
        if (($isOldKit -or $reason) -and $hasSnapshot) {
            $removal = Remove-BRAVODeployNewKitTask -TaskPath $taskPath -NamesBefore $namesBefore -ManagedNames $managedNames `
                -OtherTaskPath $folders
            if ($removal.Removed.Count -gt 0) {
                $messages.Add((New-BRAVODeployMessage 'Warning' ('прибрано завдання, зареєстровані перерваним оновленням: ' + ($removal.Removed -join ', '))))
            }
            if ($removal.Failed.Count -gt 0) {
                foreach ($failure in $removal.Failed) { $messages.Add((New-BRAVODeployMessage 'Error' $failure)) }
                return (& $finish $false)
            }
        } elseif ($isOldKit -or $reason) {
            $messages.Add((New-BRAVODeployMessage 'Warning' ('позначка без переліку попередніх завдань: перевірте в ' + ($folders -join ', ') +
                ', чи не лишилися вимкнені завдання нової версії')))
        } elseif ($stage -eq 'VersionBlocked') {
            $messages.Add((New-BRAVODeployMessage 'Warning' ('Нові завдання перерваного оновлення не прибрано: ' +
                $(if (-not $trust.Allowed) { $trust.Message } else { 'файли комплекту не збігаються з копією ' + $backupRoot }) +
                '. Перевірте їх у ' + ($folders -join ', ') + '; вони лишаються вимкненими.')))
        }

        $blocked = $null
        if ($reason) {
            # Один блок для копіювання: повторити оновлення поверх.
            $quote = { param([string]$Value) "'" + $Value.Replace("'", "''") + "'" }
            $lines = @($enabled | ForEach-Object { Get-BRAVODeployEnableCommandText $taskPath @($_) })
            $lines += 'Remove-Item -LiteralPath ' + (& $quote $MarkerPath)
            $lines += '& ' + (& $quote $ScriptPath) + ' -RuntimeRoot ' + (& $quote $RuntimeRoot) + ' -Tag ' + (& $quote ('v' + $toVersion)) + ' -Force'
            $blocked = 'Комплект замінено частково, автоматично його не відновлено: ' + $reason +
                ". Runtime не змінено. Виконайте весь блок (за потреби додайте ті самі -ZipPath чи -AllowPrereleaseChannel, що минулого разу):`r`n" +
                ($lines -join "`r`n")
        } elseif ($stage -eq 'VersionBlocked' -or ($stage -eq 'Replacing' -and $isOldKit -and
                $null -ne $NewerVersionCheck -and $null -ne (& $NewerVersionCheck $fromVersion $markerStaged))) {
            $blocked = Get-BRAVODeployNewerVersionText -TaskPath $taskPath -Names $enabled -MarkerPath $MarkerPath
        }
        if ($null -ne $blocked) {
            $notDisabled = @(Disable-BRAVODeployTaskByName -TaskPath $taskPath -Qualified:$qualified -Names @(
                Get-BRAVODeployKitTaskEntry -TaskPaths $folders -Names $taskNames | Where-Object { $_.Task.Settings.Enabled } |
                    ForEach-Object { $_.Key }))
            $messages.Add((New-BRAVODeployMessage 'Error' $(if ($notDisabled.Count -eq 0) { 'Завдання BRAVO вимкнені.' }
                else { 'НЕ ВИМКНЕНО завдання, вимкніть вручну: ' + ($notDisabled -join '; ') + '.' })))
            $messages.Add((New-BRAVODeployMessage 'Error' $blocked))
            return (& $finish $false)
        }

        # Перерваний прогін міг уже зареєструвати завдання за визначенням нової
        # версії. Без знімка вимкнене оператором не розрізнити, тож не чіпаємо.
        $registrationProblem = $null
        if ($stage -eq 'Replacing' -and $hasSnapshot -and $null -ne $TaskRegistration) {
            try { $registrationProblem = [string](& $TaskRegistration) } catch { $registrationProblem = $_.Exception.Message }
        }

        # BRAVO_SETUP цього чи перерваного прогону міг увімкнути вимкнене оператором.
        $notDisabled = @(Disable-BRAVODeployTaskByName -TaskPath $taskPath -Qualified:$qualified -Names @(
            Get-BRAVODeployKitTaskEntry -TaskPaths $folders -Names $taskNames |
                Where-Object { $_.Task.Settings.Enabled -and $namesBefore -contains $_.Key -and $enabled -notcontains $_.Key } |
                ForEach-Object { $_.Key }))
        if ($notDisabled.Count -gt 0) {
            $messages.Add((New-BRAVODeployMessage 'Error' ('Вимкнені до оновлення завдання не вдалося вимкнути знову: ' +
                ($notDisabled -join '; ') + '. Вимкніть їх і повторіть запуск.')))
            return (& $finish $false)
        }
        $failed = @(Enable-BRAVODeployTaskByName -TaskPath $taskPath -Names $enabled -Qualified:$qualified)
        if ($failed.Count -gt 0) {
            $messages.Add((New-BRAVODeployMessage 'Error' ('НЕ ПОВЕРНУТО завдання Планувальника: ' + ($failed -join '; ') +
                '. Увімкніть їх і повторіть запуск.')))
            return (& $finish $false)
        }
        if ($registrationProblem) {
            $messages.Add((New-BRAVODeployMessage 'Error' ('Файли версії ' + $fromVersion + ' на місці, завдання увімкнені, але їх не вдалося ' +
                'перереєструвати: ' + $registrationProblem + '. Усуньте причину й запустіть скрипт ще раз.')))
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
