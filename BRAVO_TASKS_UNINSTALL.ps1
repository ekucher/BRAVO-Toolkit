[CmdletBinding()]
param(
    [string]$ConfigPath,
    [switch]$ValidateOnly,
    [switch]$StopRunningTasks
)

$helperLoggingPath = Join-Path $PSScriptRoot "modules\BRAVO.HelperLogging\BRAVO.HelperLogging.psd1"
Import-Module -Name $helperLoggingPath -ErrorAction Stop
$null = Start-BRAVOHelperLog -ScriptPath $PSCommandPath -ConfigPath $ConfigPath

$bravoScriptDirectory = if (-not [string]::IsNullOrWhiteSpace($PSCommandPath)) {
    Split-Path -Path $PSCommandPath -Parent
} elseif (-not [string]::IsNullOrWhiteSpace($MyInvocation.MyCommand.Path)) {
    Split-Path -Path $MyInvocation.MyCommand.Path -Parent
} else {
    [Environment]::CurrentDirectory
}

$compatibilityModulePath = Join-Path $bravoScriptDirectory "modules\BRAVO.Compatibility\BRAVO.Compatibility.psd1"
$systemModulePath = Join-Path $bravoScriptDirectory "modules\BRAVO.System\BRAVO.System.psd1"
if (-not (Test-Path -LiteralPath $compatibilityModulePath -PathType Leaf)) {
    Write-Error "Не знайдено модуль сумісності: $compatibilityModulePath"
    Complete-BRAVOHelperLog -ExitCode 1
}
try {
    Import-Module -Name $compatibilityModulePath -ErrorAction Stop
    Import-Module -Name $systemModulePath -ErrorAction Stop
    Assert-BRAVOPowerShellCompatibility
    [void](Initialize-BRAVOConsoleEncoding -CodePage 65001)
    $script:BRAVOPowerShellUpdate = Get-BRAVOPowerShellUpdateRecommendation
} catch {
    Write-Error "Помилка сумісності: $($_.Exception.Message)"
    Complete-BRAVOHelperLog -ExitCode 1
}
if ($BRAVOPowerShellUpdate.IsUpdateRecommended) {
    Write-Warning $BRAVOPowerShellUpdate.Message
}
# Свіжість накопичувальних оновлень Windows — health-метрика, а не умова
# запуску. Її місце в BRAVO_HEALTH, який для цього й існує: тут вона лише
# додавала WARNING (а отже, ненульовий код завершення 10) до операції, на
# результат якої вік патчів не впливає жодним чином. Перевірки платформи
# (ОС, build, PowerShell, .NET, архітектура, API) лишаються на місці.
# P0 Configuration Foundation (PR C): свідомий намір оператора фіксується
# ТУТ, на межі справжнього виклику скрипта, ДО підстановки auto-дефолту.
$configPathWasExplicit = $PSBoundParameters.ContainsKey('ConfigPath') -and
    -not [string]::IsNullOrWhiteSpace($ConfigPath)
if ([string]::IsNullOrWhiteSpace($ConfigPath)) {
    $ConfigPath = Join-Path $bravoScriptDirectory "BRAVO.config"
}

$ErrorActionPreference = "Stop"





function Remove-TaskFolderIfEmpty {
    param([string]$TaskPath)

    if ($TaskPath -eq "\") {
        return
    }

    $service = New-Object -ComObject "Schedule.Service"
    $service.Connect()

    try {
        $folder = $service.GetFolder($TaskPath.TrimEnd("\"))
    } catch {
        return
    }

    if ($folder.GetTasks(0).Count -gt 0 -or $folder.GetFolders(0).Count -gt 0) {
        Write-Host "Каталог планувальника не порожній і залишений без змін: $TaskPath" -ForegroundColor Yellow
        return
    }

    $segments = @($TaskPath.Trim("\").Split("\"))
    $folderName = $segments[-1]
    $parentPath = if ($segments.Count -le 1) {
        "\"
    } else {
        "\" + (($segments[0..($segments.Count - 2)]) -join "\") + "\"
    }

    $parentFolder = $service.GetFolder($parentPath)
    $parentFolder.DeleteFolder($folderName, 0)
    Write-Host "Порожній каталог планувальника видалено: $TaskPath" -ForegroundColor Green
}



# P0 Configuration Foundation: BRAVO.config став опційним основним
# override-шаром — попередня жорстка "файл мусить існувати" перевірка
# (і Resolve-Path, який теж вимагав існування) дублювала те саме
# рішення, яке Import-BravoConfiguration тепер приймає коректно сама.
# GetFullPath (а не Resolve-Path) нормалізує шлях без вимоги існування.
# Прибирання завдань планувальника залежить лише від schedulerSettings.*
# .TaskName (raw-configurable зі своїм canonical дефолтом), не від
# наявності самого BRAVO.config.
$resolvedConfigPath = [System.IO.Path]::GetFullPath($ConfigPath)
try {
    $configRoot = Split-Path -Path $resolvedConfigPath -Parent
    $configurationLoaderPath = Join-Path $bravoScriptDirectory 'BRAVO_CONFIG_LOADER.ps1'
    if (-not (Test-Path -LiteralPath $configurationLoaderPath -PathType Leaf)) {
        throw "Configuration loader not found: $configurationLoaderPath"
    }
    . $configurationLoaderPath
    # Issue #216 (Wave B): production operator entrypoint — не виконує
    # BRAVO.config автоматично лише тому, що він опинився поруч на диску;
    # див. коментар біля $DisallowLegacyPrimaryAutoDetect у
    # BRAVO_CONFIG_LOADER.ps1.
    Import-BravoConfiguration -ConfigRoot $configRoot -ConfigPath $resolvedConfigPath -RuntimeRoot $bravoScriptDirectory -ConfigPathWasExplicit:$configPathWasExplicit -DisallowLegacyPrimaryAutoDetect
    $taskService = New-Object -ComObject "Schedule.Service"
    $taskService.Connect()
    $taskPath = ConvertTo-BRAVOTaskPath -TaskPath $schedulerSettings.TaskPath
    $taskNames = @(
        [string]$schedulerSettings.Backup.TaskName,
        [string]$schedulerSettings.Maintenance.TaskName,
        [string]$schedulerSettings.Health.TaskName,
        [string]$schedulerSettings.Recovery.TaskName,
        # BAZASync історично був відсутній у цьому переліку (вузол з'явився
        # в schedulerSettings уже після останнього дотику до uninstall) —
        # після деінсталяції задача «BRAVO BAZA Synchronization» лишалась
        # і блокувала видалення порожнього каталогу планувальника.
        [string]$schedulerSettings.BAZASync.TaskName,
        [string]$schedulerSettings.RestoreVerify.TaskName
    )
    $expectedTaskNameCount = 6
    # BackupCatchUp (boot-підхоплення пропущеної нічної копії) відсутній у
    # legacy-конфігурації — тоді нема чого видаляти.
    if ($schedulerSettings.Contains('BackupCatchUp') -and
        $schedulerSettings.BackupCatchUp -is [System.Collections.IDictionary]) {
        $taskNames += [string]$schedulerSettings.BackupCatchUp.TaskName
        $expectedTaskNameCount++
    }
    # ServiceRecovery (BRAVO_SERVICE_RECOVERY, відновлення впалих служб, #314).
    if ($schedulerSettings.Contains('ServiceRecovery') -and
        $schedulerSettings.ServiceRecovery -is [System.Collections.IDictionary]) {
        $taskNames += [string]$schedulerSettings.ServiceRecovery.TaskName
        $expectedTaskNameCount++
    }
    if ($schedulerSettings.Contains('OperationsHeartbeat') -and
        $schedulerSettings.OperationsHeartbeat -is [System.Collections.IDictionary]) {
        $taskNames += [string]$schedulerSettings.OperationsHeartbeat.TaskName
        $expectedTaskNameCount++
    }
    if ($schedulerSettings.Contains('BHubReport') -and
        $schedulerSettings.BHubReport -is [System.Collections.IDictionary]) {
        $taskNames += [string]$schedulerSettings.BHubReport.TaskName
        $expectedTaskNameCount++
    }
    if ($taskNames.Count -ne $expectedTaskNameCount -or
        @($taskNames | Where-Object { [string]::IsNullOrWhiteSpace($_) -or $_ -match '[\\/]' }).Count -gt 0) {
        throw "У конфігурації вказано некоректні імена завдань"
    }
    if (-not (Test-Path -Path $schedulerSettings.PowerShellExecutable -PathType Leaf)) {
        throw "PowerShellExecutable не знайдено"
    }
    $taskTargets = @(
        $taskNames | ForEach-Object {
            [pscustomobject]@{ TaskPath = $taskPath; TaskName = [string]$_ }
        }
    )
    if ($schedulerSettings.LegacyTaskPath -and $schedulerSettings.LegacyTaskNames) {
        $legacyTaskPath = ConvertTo-BRAVOTaskPath -TaskPath ([string]$schedulerSettings.LegacyTaskPath)
        $taskTargets += @(
            $schedulerSettings.LegacyTaskNames | ForEach-Object {
                [pscustomobject]@{ TaskPath = $legacyTaskPath; TaskName = [string]$_ }
            }
        )
    }
} catch {
    Write-Error "Помилка конфігурації планувальника: $($_.Exception.Message)"
    Complete-BRAVOHelperLog -ExitCode 1
}

if (-not $ValidateOnly -and -not (Test-IsAdministrator)) {
    Write-Host "Потрібні права адміністратора. Відкривається запит UAC..." -ForegroundColor Yellow
    # P0 Configuration Foundation (PR C, Секція 6): зберігаємо AUTO/EXPLICIT
    # намір при UAC relaunch — той самий контракт, що BRAVO_TASKS_INSTALL.ps1.
    $elevationArguments = "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`""
    if ($configPathWasExplicit) {
        $elevationArguments += " -ConfigPath `"$resolvedConfigPath`""
    }
    if ($StopRunningTasks) {
        $elevationArguments += " -StopRunningTasks"
    }

    try {
        $elevatedProcess = Start-Process `
            -FilePath $schedulerSettings.PowerShellExecutable `
            -ArgumentList $elevationArguments `
            -Verb RunAs `
            -Wait `
            -PassThru `
            -WindowStyle Normal
        Complete-BRAVOHelperLog -ExitCode $elevatedProcess.ExitCode
    } catch {
        Write-Error "Не вдалося отримати права адміністратора: $($_.Exception.Message)"
        Complete-BRAVOHelperLog -ExitCode 1
    }
}

try {
    $existingTasks = @()
    foreach ($taskTarget in $taskTargets) {
        $folder = $null
        $task = $null
        try {
            $folderPath = if ($taskTarget.TaskPath -eq "\") {
                "\"
            } else {
                $taskTarget.TaskPath.TrimEnd("\")
            }
            $folder = $taskService.GetFolder($folderPath)
            $task = $folder.GetTask($taskTarget.TaskName)
        } catch {
            $task = $null
        }
        if ($task) {
            $existingTasks += [pscustomobject]@{
                Task = $task
                Folder = $folder
                TaskPath = [string]$taskTarget.TaskPath
                TaskName = [string]$taskTarget.TaskName
            }
        } else {
            Write-Host "Завдання не знайдено: $($taskTarget.TaskPath)$($taskTarget.TaskName)" -ForegroundColor DarkGray
        }
    }

    $runningTasks = @($existingTasks | Where-Object { [int]$_.Task.State -eq 4 })

    if ($ValidateOnly) {
        foreach ($taskRecord in $existingTasks) {
            $stateText = Get-BRAVOTaskStateName -State ([int]$taskRecord.Task.State)
            Write-Host "[ПЕРЕВІРКА] Буде видалено: $($taskRecord.TaskPath)$($taskRecord.TaskName) — $stateText" -ForegroundColor Cyan
        }
        if ($runningTasks.Count -gt 0) {
            Write-Host "Запущені завдання без -StopRunningTasks видалятися не будуть." -ForegroundColor Yellow
        }
        Write-Host "Системні зміни не виконувалися." -ForegroundColor Green
        Complete-BRAVOHelperLog -ExitCode 0
    }

    if ($runningTasks.Count -gt 0 -and -not $StopRunningTasks) {
        $runningNames = ($runningTasks | ForEach-Object {
            "$($_.TaskPath)$($_.TaskName)"
        }) -join ", "
        throw "Завдання зараз виконуються: $runningNames. Дочекайтеся завершення або явно використайте -StopRunningTasks"
    }

    if ($StopRunningTasks) {
        foreach ($taskRecord in $runningTasks) {
            $taskRecord.Task.Stop(0)
            Write-Host "Виконання завдання зупинено: $($taskRecord.TaskPath)$($taskRecord.TaskName)" -ForegroundColor Yellow
        }
    }

    foreach ($taskRecord in $existingTasks) {
        $taskRecord.Folder.DeleteTask($taskRecord.TaskName, 0)
        Write-Host "Завдання видалено: $($taskRecord.TaskPath)$($taskRecord.TaskName)" -ForegroundColor Green
    }

    Remove-TaskFolderIfEmpty -TaskPath $taskPath
    if ($legacyTaskPath) {
        Remove-TaskFolderIfEmpty -TaskPath $legacyTaskPath
    }
    Write-Host "Видалення завдань BRAVO завершено." -ForegroundColor Green
    Complete-BRAVOHelperLog -ExitCode 0
} catch {
    Write-Error "Не вдалося видалити завдання: $($_.Exception.Message)"
    Complete-BRAVOHelperLog -ExitCode 1
}
