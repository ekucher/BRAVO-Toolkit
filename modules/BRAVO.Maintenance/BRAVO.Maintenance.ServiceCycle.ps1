# ============================================================
# Цикл служб BRAVO (#314, хвиля 2): «зупинка служб -> обробка журналів
# (trace BRAVO / exchangAPI / Apache і BRAVO Web) -> запуск у канонічному
# порядку BRAVO -> exchangAPI -> BRAVO Web».
#
# Файл НЕ є самостійним скриптом і не імпортується як модуль: його
# dot-source-ить Invoke-BRAVOMaintenance (BRAVO.Maintenance.Runtime.ps1) у
# власний scope, тож функції нижче — такі самі функції runtime, як і
# решта: бачать змінні тіла через динамічний scope (Write-Log,
# Send-SlackAlert, Invoke-ServiceStateChange, $script:criticalErrorOccurred,
# конфігурацію журналів прогону) і пишуть стан прогону через $script:.
# Цикл винесено сюди, щоб його без копіювання викликали і нічний
# Maintenance, і профіль -RecoverServices (хвилі 3–4 #314).
#
# Явно, параметрами, передається те, що відрізняє профілі: які служби
# керуються (New-BRAVOMaintenanceServiceSet), lifecycle-контракт
# ownership-маркера (#360) — колбеками, намір перезапуску й результати.
# Тіла функцій перенесено з runtime БЕЗ ЗМІН ПОВЕДІНКИ: локальні змінні
# мають ті самі імена, що й у runtime, тож тексти журналу, порядок дій і
# прапорці помилок збігаються дослівно. Поведінку фіксують характеризаційні
# тести suite ServiceRecovery (selftest\BRAVO_SELF_TEST.ServiceRecovery.ps1).
# ============================================================

function Stop-BRAVOMaintenanceStrayProcess {
    # #316 (реалізовано): фінальна перевірка перед самою зупинкою служби
    # BRAVO — "BIS, відкриту знову, закрити одразу" (пункт 6 рішення
    # власника). Основні ворота (попередження активних сесій, 5-хвилинне
    # очікування, нагадування, примусове закриття з журналом) уже
    # відбулися РАНІШЕ, перед усією фазою "Зупинка служб"
    # (Invoke-BRAVOMaintenanceClientCloseStep, BRAVO.Maintenance.ClientGate.ps1)
    # — тут лише негайне закриття БУДЬ-ЯКОГО BIS, що встиг з'явитись знову
    # за час, доки зупинялись BRAVO Web і exchangAPI; без попередження і
    # без очікування, бо користувача вже попереджали на основному кроці.
    # Викликається з Invoke-BRAVOMaintenanceServiceStopSequence безпосередньо
    # перед зупинкою працюючої служби BRAVO, а при -ForceRestore і Disabled
    # BRAVO (#321) — у Disabled-гілці зупинки. Інших місць, де Maintenance
    # завершує Bis, немає.
    # Класифікація сесій (WTS) тут НЕ потрібна -- на цьому кроці закривається
    # БУДЬ-ЯКИЙ знайдений BIS незалежно від сесії/стану, тому просто
    # Get-Process/Stop-Process, без залежності від wtsapi32.dll.
    $processNames = @("Bis")
    # Test-Path Variable: -- та сама причина, що в Invoke-BRAVOMaintenanceClientCloseStep.
    if ((Test-Path Variable:maintenanceSettings) -and $maintenanceSettings -is [hashtable] -and
        $maintenanceSettings.Restore -is [hashtable] -and
        $maintenanceSettings.Restore.ClientClose -is [hashtable] -and
        $maintenanceSettings.Restore.ClientClose.Contains('ProcessNames')) {
        $processNames = @($maintenanceSettings.Restore.ClientClose.ProcessNames)
    }
    foreach ($procName in $processNames) {
        $process = Get-Process -Name $procName -ErrorAction SilentlyContinue
        if ($process) {
            Write-Log -Message "Завершення процесу $procName..." -Level "INFO"
            $process | Stop-Process -Force
            Start-Sleep -Seconds 1
        }
    }
}

function New-BRAVOMaintenanceServiceSet {
    # Опис трьох керованих служб для циклу: ключ, ім'я, чи керує ними
    # Maintenance (Managed: встановлена й не Disabled оператором) і чи має
    # служба тип запуску Disabled. Значення передаються як є, без
    # перетворення типів: тіла циклу порівнюють їх так само, як змінні runtime.
    param(
        $BravoName,
        $BravoManaged,
        $BravoDisabled,
        $ExchangeApiName,
        $ExchangeApiManaged,
        $ExchangeApiDisabled,
        $BravoWebName,
        $BravoWebManaged
    )
    return [pscustomobject]@{
        Bravo = [pscustomobject]@{ Key = 'Bravo'; Name = $BravoName; Managed = $BravoManaged; Disabled = $BravoDisabled }
        ExchangeApi = [pscustomobject]@{ Key = 'ExchangeApi'; Name = $ExchangeApiName; Managed = $ExchangeApiManaged; Disabled = $ExchangeApiDisabled }
        BravoWeb = [pscustomobject]@{ Key = 'BravoWeb'; Name = $BravoWebName; Managed = $BravoWebManaged; Disabled = $false }
    }
}

function Get-BRAVOMaintenanceServiceConditionSet {
    # Класифікація всіх керованих служб набору (#314 FR-1) єдиною функцією
    # Get-BRAVOManagedServiceCondition (BRAVO.System): ключ служби
    # (Bravo/ExchangeApi/BravoWeb) -> її стан { Name; Status; StartMode;
    # ExitCode; ServiceSpecificExitCode; Condition; ... }. Некеровані служби
    # (не встановлені або Disabled оператором) у результат не потрапляють.
    # Збій класифікації не обриває прогін: служба отримує Condition =
    # 'Unknown' і причину в Error — такою вона не вважається впалою.
    # Лише читає. Нею користуються нічний Maintenance і -RecoverServices.
    param([Parameter(Mandatory = $true)][object]$ServiceSet)

    $conditions = @{}
    foreach ($serviceKey in @('Bravo', 'ExchangeApi', 'BravoWeb')) {
        $managedService = $ServiceSet.$serviceKey
        if (-not [bool]$managedService.Managed -or [string]::IsNullOrWhiteSpace([string]$managedService.Name)) { continue }
        try {
            $conditions[$serviceKey] = Get-BRAVOManagedServiceCondition -Name ([string]$managedService.Name)
        } catch {
            $conditions[$serviceKey] = [pscustomobject]@{
                Name = [string]$managedService.Name; Exists = $null; StartMode = $null; Status = $null
                ExitCode = $null; ServiceSpecificExitCode = $null; Condition = 'Unknown'; Error = $_.Exception.Message
            }
        }
    }
    return $conditions
}

function Add-BRAVOMaintenanceFailedServiceRestartIntent {
    # #314 FR-2: нічний Maintenance піднімає впалі служби. «Мало працювати» =
    # Running ∪ StartPending (вже в -RestartIntent зі знімка) ∪ Failed:
    # керована служба у стані Stopped, яку класифікація FR-1 визнала впалою
    # (не Disabled, не під ownership-маркером; Automatic чи Manual — не
    # важливо). Такій службі тут виставляється намір перезапуску: вона
    # потрапляє в маркер з RestartIntent=$true, її журнали обробляються, а
    # запуск — у канонічному порядку у finally, як для працюючої.
    # Не піднімаються:
    #   - exchangAPI/BRAVO Web, коли BRAVO має тип запуску Disabled (рішення
    #     оператора; вони залежать від BRAVO) — лише INFO, без попередження
    #     (рішення власника #321);
    #   - служба під маркером (OwnedByBravo: зокрема Disabled, виставлений
    #     самим BRAVO на час реставрації, #329, і маркер з restartSuppressed),
    #     призупинена (Paused) чи з нечитабельним станом — WARNING «не
    #     запущені служби» лише в журнал, без окремого сповіщення.
    # Повертає впалі служби, яким виставлено намір: { Key; Name; ExitCode;
    # ServiceSpecificExitCode }.
    param(
        [Parameter(Mandatory = $true)][object]$ServiceSet,
        [Parameter(Mandatory = $true)][hashtable]$RestartIntent
    )

    $conditions = Get-BRAVOMaintenanceServiceConditionSet -ServiceSet $ServiceSet
    $failedServices = @()
    $inactiveServices = @()
    foreach ($serviceKey in @('Bravo', 'ExchangeApi', 'BravoWeb')) {
        if ($RestartIntent[$serviceKey] -or -not $conditions.ContainsKey($serviceKey)) { continue }
        $condition = $conditions[$serviceKey]
        $serviceName = [string]$ServiceSet.$serviceKey.Name
        $serviceStatus = [string]$condition.Status
        if ([string]$condition.Condition -eq 'Running' -or [string]$condition.Condition -eq 'Pending') {
            # Знімок і класифікація читали стан у різні моменти: службу, що
            # тим часом стартувала, веде lifecycle-контракт (#360), а не FR-2.
            continue
        }
        if ([string]$condition.Condition -eq 'Failed' -and $serviceStatus -eq 'Stopped') {
            if ($serviceKey -ne 'Bravo' -and [bool]$ServiceSet.Bravo.Disabled) {
                Write-Log -Message "Служба $serviceName зупинена й не запускатиметься: вона залежить від служби $($ServiceSet.Bravo.Name), яка має тип запуску Disabled" -Level "INFO"
                continue
            }
            $RestartIntent[$serviceKey] = $true
            $failedServices += [pscustomobject]@{
                Key = $serviceKey
                Name = $serviceName
                ExitCode = $condition.ExitCode
                ServiceSpecificExitCode = $condition.ServiceSpecificExitCode
            }
            Write-Log -Message "Служба $serviceName зупинена до обслуговування ($(Format-BRAVOServiceRecoveryExitCode -ExitCode $condition.ExitCode -ServiceSpecificExitCode $condition.ServiceSpecificExitCode)): її журнали буде оброблено, а службу запущено після обслуговування (#314)" -Level "INFO"
            continue
        }
        if ([string]::IsNullOrWhiteSpace($serviceStatus)) { $serviceStatus = [string]$condition.Condition }
        $inactiveServices += "$serviceName ($serviceStatus)"
    }
    if ($inactiveServices.Count -gt 0) {
        Write-Log -Message "До початку maintenance не запущені служби: $($inactiveServices -join ', ')" -Level "WARNING"
    }
    return $failedServices
}

function Get-BRAVOMaintenanceSuppressedMarker {
    # Маркер з restartSuppressed, який не належить поточній реставрації:
    # попередній Maintenance чи DataRestore обірвався посеред зміни MODEL.
    # Викликається лише під operation-lock, тому живий процес-власник нічого не
    # змінює: це або закінчений прогін у ще відкритій консолі (зокрема в цій
    # самій), або обірваний. Саме тому Get-BRAVOForeignServiceQuiescenceContext,
    # який таких власників не показує, тут не підходить.
    # $null = такого маркера немає; інакше { Owner; Message }.
    $state = Read-BRAVOServiceQuiescenceState
    if ($null -eq $state -or -not [bool]$state.restartSuppressed) { return $null }
    return [pscustomobject]@{
        Owner = [string]$state.owner
        Message = "Реставрацію моделі не розпочато: попередній прогін $($state.owner) ($($state.createdAt)) обірвався посеред зміни MODEL, її цілісність не підтверджено, і новий before-архів зберіг би пошкоджену модель замість цілої. Що зробити: 1) відновіть MODEL за OPERATIONS.md (код 43); 2) видаліть %ProgramData%\BRAVO\State\BRAVO_SERVICE_QUIESCENCE.json; 3) повторіть запуск. Журнал перерваного прогону: $($state.logFile)"
    }
}

function Revoke-BRAVOMaintenanceFailedServiceRestartIntent {
    # #314 FR-2: restartSuppressed діє як і раніше. Якщо попередній прогін
    # перервано посеред реставрації (чужий маркер з restartSuppressed),
    # цілісність моделі не підтверджено — впалі служби НЕ запускаються:
    # намір перезапуску, виставлений Add-BRAVOMaintenanceFailedServiceRestartIntent,
    # знімається, у журнал іде WARNING (службам потрібна ручна дія). Повертає
    # порожній перелік впалих служб для подальшого обліку.
    param(
        [AllowEmptyCollection()][object[]]$FailedServices = @(),
        [Parameter(Mandatory = $true)][hashtable]$RestartIntent,
        [string]$Owner
    )

    $revokedNames = @()
    foreach ($failedService in @($FailedServices)) {
        $RestartIntent[[string]$failedService.Key] = $false
        $revokedNames += [string]$failedService.Name
    }
    if ($revokedNames.Count -gt 0) {
        Write-Log -Message "Впалі служби не запускаються: попередній прогін $Owner перервано посеред реставрації (restartSuppressed), цілісність моделі не підтверджено — $($revokedNames -join ', ') (#314)" -Level "WARNING"
    }
    return @()
}

function Test-BRAVOMaintenanceServiceRecoveryTaskReady {
    # Чи підніме службу задача BRAVO_SERVICE_RECOVERY (кожні 15 хв): вузол
    # увімкнено, задача існує й не вимкнена. Стан не прочитано — $false:
    # викликач лишає ownership-маркер для Health-watchdog.
    param([AllowNull()][object]$SchedulerSettings)

    if ($SchedulerSettings -isnot [System.Collections.IDictionary] -or
        $SchedulerSettings['ServiceRecovery'] -isnot [System.Collections.IDictionary]) { return $false }
    $recoverySettings = $SchedulerSettings['ServiceRecovery']
    if (-not [bool]$recoverySettings['Enabled'] -or [string]::IsNullOrWhiteSpace([string]$recoverySettings['TaskName'])) { return $false }
    try {
        $taskState = Get-BRAVOScheduledTaskState -TaskPath ([string]$SchedulerSettings['TaskPath']) -TaskName ([string]$recoverySettings['TaskName'])
        return ([bool]$taskState.Exists -and @('Ready', 'Running', 'Queued') -contains [string]$taskState.State)
    } catch {
        return $false
    }
}

function Complete-BRAVOMaintenanceFailedServiceRecovery {
    # #314 FR-2/FR-5/FR-6, нічний прогін — після запуску служб: для кожної
    # впалої служби, яку справді запускали ($Outcome.Attempted), — рядок
    # підсумку (INFO «була зупинена до обслуговування (ExitCode N),
    # запущена»; збій запуску вже став CRITICAL у
    # Invoke-BRAVOMaintenanceServiceStartSequence), облік спроби в
    # state-файлі (паузу нічний прогін ігнорує, але спробу рахує) і
    # CRITICAL-сповіщення «циклічно падає» з порогу спроб за добу (не
    # частіше разу на добу). Збій обліку — WARNING, на запуск не впливає.
    # Режим і маршрути сповіщень, журнал прогону — з області
    # Invoke-BRAVOMaintenance ($script:SlackMode, $bravoSettings,
    # $script:NotificationWebhookUrls, $LOG_FILE). Повертає текст для
    # підсумку кроку (порожній, якщо впалих служб не запускали).
    param(
        [AllowEmptyCollection()][object[]]$FailedServices = @(),
        [Parameter(Mandatory = $true)][hashtable]$Outcome
    )

    $summary = @()
    $attemptedNames = @()
    foreach ($failedService in @($FailedServices)) {
        if (-not $Outcome.Attempted[[string]$failedService.Key]) { continue }
        $attemptedNames += [string]$failedService.Name
        if ($Outcome.Started[[string]$failedService.Key]) {
            $exitText = Format-BRAVOServiceRecoveryExitCode -ExitCode $failedService.ExitCode -ServiceSpecificExitCode $failedService.ServiceSpecificExitCode
            Write-Log -Message "Служба $($failedService.Name) була зупинена до обслуговування ($exitText), запущена" -Level "INFO"
            $summary += "$($failedService.Name) ($exitText)"
        }
    }
    if ($attemptedNames.Count -eq 0) { return '' }

    $accounting = Invoke-BRAVOServiceRecoveryAttemptAccounting -ServiceNames $attemptedNames
    foreach ($accountingWarning in @($accounting.Warnings)) {
        Write-Log -Message $accountingWarning -Level "WARNING"
    }
    foreach ($registration in @($accounting.Registrations | Where-Object { $_.CyclicCriticalDue })) {
        $cyclicContent = New-BRAVOServiceRecoveryNotificationContent -Kind Cyclic `
            -ServiceName $registration.ServiceName `
            -AttemptNumber $registration.AttemptNumber `
            -FirstAttemptAt $registration.FirstAttemptAt `
            -LogPath $LOG_FILE
        Write-Log -Message "$(@($cyclicContent.Details)[0]) (#314)" -Level "WARNING"
        $routingTable = $null
        if ($bravoSettings -is [System.Collections.IDictionary] -and $bravoSettings['NotificationRouting'] -is [hashtable]) { $routingTable = $bravoSettings['NotificationRouting'] }
        $cyclicDelivery = Send-BRAVOServiceRecoveryNotification -Content $cyclicContent `
            -NotificationMode ([string]$script:SlackMode) `
            -RoutingTable $routingTable `
            -WebhookUrls $script:NotificationWebhookUrls `
            -LogPath $LOG_FILE `
            -Duration ((Get-Date) - $script:ScriptStartTime)
        if (-not [string]::IsNullOrWhiteSpace([string]$cyclicDelivery.Error)) {
            Write-Log -Message "Сповіщення «циклічно падає» для $($registration.ServiceName) не доставлено: $($cyclicDelivery.Error)" -Level "ERROR"
        }
    }
    if ($summary.Count -eq 0) { return '' }
    return "запущено впалі служби: $($summary -join ', ')"
}

function Invoke-BRAVOMaintenanceServiceStopSequence {
    # Зупинка керованих служб у порядку BRAVO Web -> exchangAPI -> BRAVO.
    # Службу зупиняють лише тоді, коли lifecycle-контракт ($ConfirmStopContract,
    # параметри -Key -Name -Status) підтвердив, що чинний ownership-маркер
    # містить її з наміром перезапуску; підсумок кожної зупинки отримує
    # $CompleteStop (-Key -Name -Result). Перед зупинкою BRAVO завершується Bis
    # (Stop-BRAVOMaintenanceStrayProcess, точка розширення #316); при Disabled
    # BRAVO — лише коли -CloseModelClientsWhenBravoDisabled (-ForceRestore, #321).
    # Збій зупинки — ERROR, критичне сповіщення і $script:criticalErrorOccurred.
    param(
        [Parameter(Mandatory = $true)][object]$ServiceSet,
        [Parameter(Mandatory = $true)][scriptblock]$ConfirmStopContract,
        [Parameter(Mandatory = $true)][scriptblock]$CompleteStop,
        [bool]$CloseModelClientsWhenBravoDisabled = $false,
        [Parameter(Mandatory = $true)][int]$StopTimeoutSeconds,
        [Parameter(Mandatory = $true)][int]$PollIntervalSeconds
    )

    $BravoServiceName = $ServiceSet.Bravo.Name
    $BravoMaintenanceEnabled = $ServiceSet.Bravo.Managed
    $BravoServiceDisabledBySystem = $ServiceSet.Bravo.Disabled
    $ExchangAPIServiceName = $ServiceSet.ExchangeApi.Name
    $exchangAPIServiceEnabled = $ServiceSet.ExchangeApi.Managed
    $exchangAPIServiceDisabled = $ServiceSet.ExchangeApi.Disabled
    $BravoWebServiceName = $ServiceSet.BravoWeb.Name
    $BravoWebMaintenanceEnabled = $ServiceSet.BravoWeb.Managed
    $restoreOnDisabledBravo = $CloseModelClientsWhenBravoDisabled
    $ServiceStopTimeoutSeconds = $StopTimeoutSeconds
    $ServicePollIntervalSeconds = $PollIntervalSeconds

    # 1. Зупинка BRAVO Web
    if ($BravoWebMaintenanceEnabled) {
        try {
            $ApacheService = Get-Service -Name $BravoWebServiceName -ErrorAction Stop
            if (& $ConfirmStopContract -Key 'BravoWeb' -Name $BravoWebServiceName -Status ([string]$ApacheService.Status)) {
                Write-Log -Message "Зупинка служби BRAVO Web ($BravoWebServiceName)..." -Level "INFO"
                $serviceResult = Invoke-ServiceStateChange `
                    -Name $BravoWebServiceName `
                    -DesiredStatus Stopped `
                    -TimeoutSeconds $ServiceStopTimeoutSeconds `
                    -PollIntervalSeconds $ServicePollIntervalSeconds `
                    -Force
                & $CompleteStop -Key 'BravoWeb' -Name $BravoWebServiceName -Result $serviceResult
                if ($serviceResult.Success) {
                    Write-Log -Message "Службу BRAVO Web успішно зупинено" -Level "SUCCESS"
                } else {
                    throw $serviceResult.Error
                }
            } elseif ([string]$ApacheService.Status -eq 'Stopped') {
                Write-Log -Message "Служба BRAVO Web вже зупинена - операція не потрібна" -Level "INFO"
            }
        } catch {
            $errorMsg = "Помилка при зупинці служби BRAVO Web ($BravoWebServiceName): $($_.Exception.Message)"
            Write-Log -Message "ПОМИЛКА: $errorMsg" -Level "ERROR"
            Send-SlackAlert -Message $errorMsg -IsCritical
            $script:criticalErrorOccurred = $true
        }
    }

    # 2. Зупинка exchangAPI. Керування дозволене лише через встановлену
    # Windows-службу, тип запуску якої не Disabled.
    if ($exchangAPIServiceEnabled) {
        # #360: свіжий стан — $exchangAPIService знято на старті прогону, і його
        # закешований Status не бачить служби, запущеної після знімка.
        try {
            # Нечитабельний стан — невідомий, а не «зупинена»: збій читання = критична
            # помилка, служба не вважається зупиненою (як для BRAVO і BRAVO Web).
            $serviceStatus = [string](Get-Service -Name $ExchangAPIServiceName -ErrorAction Stop).Status
            if (& $ConfirmStopContract -Key 'ExchangeApi' -Name $ExchangAPIServiceName -Status $serviceStatus) {
                Write-Log -Message "Зупинка служби $ExchangAPIServiceName..." -Level "INFO"
                $serviceResult = Invoke-ServiceStateChange `
                    -Name $ExchangAPIServiceName `
                    -DesiredStatus Stopped `
                    -TimeoutSeconds $ServiceStopTimeoutSeconds `
                    -PollIntervalSeconds $ServicePollIntervalSeconds `
                    -Force
                & $CompleteStop -Key 'ExchangeApi' -Name $ExchangAPIServiceName -Result $serviceResult
                if ($serviceResult.Success) {
                    Write-Log -Message "Служба $ExchangAPIServiceName успішно зупинена" -Level "SUCCESS"
                } else {
                    $errorMsg = "Не вдалося зупинити службу ${ExchangAPIServiceName}: $($serviceResult.Error)"
                    Write-Log -Message "ПОМИЛКА: $errorMsg" -Level "ERROR"
                    Send-SlackAlert -Message $errorMsg -IsCritical
                    $script:criticalErrorOccurred = $true
                }
            } elseif ($serviceStatus -eq 'Stopped') {
                Write-Log -Message "Служба $ExchangAPIServiceName вже зупинена" -Level "INFO"
            }
        } catch {
            $errorMsg = "Помилка при зупинці служби ${ExchangAPIServiceName}: $($_.Exception.Message)"
            Write-Log -Message "ПОМИЛКА: $errorMsg" -Level "ERROR"
            Send-SlackAlert -Message $errorMsg -IsCritical
            $script:criticalErrorOccurred = $true
        }
    } elseif ($exchangAPIServiceDisabled) {
        Write-Log -Message "Служба $ExchangAPIServiceName має тип запуску Disabled - керування пропущено" -Level "INFO"
    }

    # 3. Зупинка служби BRAVO
    if ($BravoMaintenanceEnabled) {
        try {
            $serviceStatus = [string](Get-Service -Name $BravoServiceName).Status

            # #287/#360: зупиняється будь-яка активна служба (зокрема StartPending),
            # а не лише Running — і лише під lifecycle-контрактом маркера.
            if (& $ConfirmStopContract -Key 'Bravo' -Name $BravoServiceName -Status $serviceStatus) {
                Write-Log -Message "Зупинка служби $BravoServiceName..." -Level "INFO"

                # Точка розширення #316: див. Stop-BRAVOMaintenanceStrayProcess.
                Stop-BRAVOMaintenanceStrayProcess

                $serviceResult = Invoke-ServiceStateChange `
                    -Name $BravoServiceName `
                    -DesiredStatus Stopped `
                    -TimeoutSeconds $ServiceStopTimeoutSeconds `
                    -PollIntervalSeconds $ServicePollIntervalSeconds `
                    -Force
                & $CompleteStop -Key 'Bravo' -Name $BravoServiceName -Result $serviceResult
                if ($serviceResult.Success) {
                    Write-Log -Message "Служба $BravoServiceName успішно зупинена" -Level "SUCCESS"
                } else {
                    $errorMsg = "$BravoServiceName не зупинився автоматично: $($serviceResult.Error)"
                    Write-Log -Message "ПОМИЛКА: $errorMsg" -Level "ERROR"
                    Send-SlackAlert -Message $errorMsg -IsCritical
                    $script:criticalErrorOccurred = $true
                }
            }
            elseif ($serviceStatus -eq 'Stopped') {
                Write-Log -Message "Служба $BravoServiceName вже зупинена" -Level "INFO"
            }
        } catch {
            $errorMsg = "Помилка при зупинці ${BravoServiceName}: $($_.Exception.Message)"
            Write-Log -Message "ПОМИЛКА: $errorMsg" -Level "ERROR"
            Send-SlackAlert -Message $errorMsg -IsCritical
            $script:criticalErrorOccurred = $true
        }
    } elseif ($BravoServiceDisabledBySystem) {
        Write-Log -Message "Служба $BravoServiceName має тип запуску Disabled - компонент BRAVO пропущено" -Level "INFO"
        if ($restoreOnDisabledBravo) {
            # #321: службу не чіпаємо (уже зупинена, Disabled), але сторонній Bis
            # може тримати файли моделі під час bravocmd — та сама логіка завершення.
            Stop-BRAVOMaintenanceStrayProcess
        }
    } else {
        Write-Log -Message "Службу $BravoServiceName не встановлено - компонент BRAVO пропущено" -Level "INFO"
    }
}

function Invoke-BRAVOMaintenanceServiceLogProcessing {
    # Обробка журналів служб після їх зупинки: trace BRAVO (лише коли
    # -TraceAllowed: служба BRAVO фактично зупинена), журнали exchangAPI і
    # журнали Apache та застосунку BRAVO Web (-WebLogsEnabled) — кожен лише
    # над фактично зупиненою службою, інакше WARNING і журнал не чіпається.
    # Кількості оброблених файлів пишуться в -Counters (ключі
    # TraceOutputProcessed, TraceOutputProcessedCount, ExchangeApiLogsFoundCount,
    # ExchangeApiLogsProcessedCount, WebApacheLogsProcessedCount,
    # WebWwwLogsProcessedCount) у міру обробки. Джерела, каталоги призначення,
    # фільтри, повтори переміщення і $bravoLogRotationLogger — конфігурація
    # прогону з області Invoke-BRAVOMaintenance.
    #
    # -TraceBusyIsWarning (лише профіль -RecoverServices; нічний Maintenance
    # його не передає, і для нього нічого не змінюється): trace-файл, зайнятий
    # іншим процесом, не робить прогін критичним і не затримує запуск служби.
    # Замість повторів прогону (до MoveRetryCount спроб із паузою
    # MoveRetryDelaySeconds на кожен файл) — не більше двох спроб з паузою 1 с;
    # якщо ВСІ відмови ротації trace — саме «файл зайнятий» (Busy у результаті
    # Move-BRAVOLogWithSequence), у журнал іде WARNING, а
    # $script:criticalErrorOccurred не ставиться: файл лишається на місці, його
    # обробить нічний Maintenance. Будь-яка інша відмова ротації trace лишається
    # критичною, як і раніше.
    param(
        [Parameter(Mandatory = $true)][object]$ServiceSet,
        [bool]$TraceAllowed = $false,
        [bool]$WebLogsEnabled = $false,
        [Parameter(Mandatory = $true)][hashtable]$Counters,
        [bool]$TraceBusyIsWarning = $false
    )

    $BravoServiceName = $ServiceSet.Bravo.Name
    $BravoMaintenanceEnabled = $ServiceSet.Bravo.Managed
    $ExchangAPIServiceName = $ServiceSet.ExchangeApi.Name
    $exchangAPIServiceEnabled = $ServiceSet.ExchangeApi.Managed
    $BravoWebServiceName = $ServiceSet.BravoWeb.Name
    $BravoWebMaintenanceEnabled = $ServiceSet.BravoWeb.Managed
    $bravoFilePhaseAllowed = $TraceAllowed
    $ApacheEnabled = $WebLogsEnabled

    # Рядки ERROR ротації trace у режимі -TraceBusyIsWarning пишуться після
    # того, як стане відомо, чи це лише зайняті файли (тоді WARNING) чи
    # справжній збій (ERROR). Поза цим режимом перелік завжди порожній.
    $traceDeferredErrors = New-Object System.Collections.Generic.List[string]
    if ($bravoFilePhaseAllowed) {
        try {
            if ($BravoMaintenanceEnabled) {
                Write-Log -Message "==="
                Write-Log -Message "=== ОБРОБКА TRACE-ФАЙЛІВ ===" -Level "INFO"
                # SRV з невалідною конфігурацією вже прапорцьований критичною
                # помилкою у блоці джерел — тут він просто пропускається
                # (порожній Path), НЕ блокуючи ротацію BIS.
                # Джерела вже перелічені один раз у блоці "ДЖЕРЕЛА ЖУРНАЛІВ"
                # (скан усіх *.out кореня інсталяції + SRV/BIS поза коренем).
                # Порожній перелік — легальний стан (скан неможливий/файлів
                # немає): ротація сама віддасть підсумок "файлів немає".
                # #360/#287: стан BRAVO перечитується безпосередньо перед ротацією —
                # знімок воріт вище знято до реставрації, а службу після нього міг
                # підняти SCM recovery (коли утримання від автостарту не діє).
                $traceRotationBravoStatus = [string](Get-Service -Name $BravoServiceName -ErrorAction SilentlyContinue).Status
                if ($traceRotationBravoStatus -notin @('Stopped', 'Paused')) {
                    throw "службу $BravoServiceName запущено після її зупинки (стан: $traceRotationBravoStatus) — trace-файли не переміщено (#360)"
                }
                $traceRetryCount = $MoveRetryCount
                $traceRetryDelaySeconds = $MoveRetryDelaySeconds
                $traceRotationLogger = $bravoLogRotationLogger
                if ($TraceBusyIsWarning) {
                    $traceRetryCount = 2
                    $traceRetryDelaySeconds = 1
                    $traceRotationLogger = {
                        param($Message, $Level)
                        if ([string]$Level -eq 'ERROR') { $traceDeferredErrors.Add([string]$Message) } else { & $bravoLogRotationLogger $Message $Level }
                    }
                }
                $traceRotationSummary = Invoke-BRAVOTraceRotation `
                    -Sources @($traceOutSources) `
                    -DestinationDirectory $TRACE_DIR `
                    -RetryCount $traceRetryCount `
                    -RetryDelaySeconds $traceRetryDelaySeconds `
                    -Logger $traceRotationLogger
                $Counters.TraceOutputProcessedCount = [int]$traceRotationSummary.Moved
                $Counters.TraceOutputProcessed = ($Counters.TraceOutputProcessedCount -gt 0)
                $traceBusyNames = @()
                if ($TraceBusyIsWarning -and [int]$traceRotationSummary.Errors -gt 0) {
                    $traceResultsProperty = $traceRotationSummary.PSObject.Properties['Results']
                    $traceErrorResults = @()
                    if ($null -ne $traceResultsProperty) {
                        $traceErrorResults = @(@($traceResultsProperty.Value) | Where-Object { $null -ne $_ -and [string]$_.Status -eq 'ERROR' })
                    }
                    $traceBusyResults = @($traceErrorResults | Where-Object { $null -ne $_.PSObject.Properties['Busy'] -and [bool]$_.Busy })
                    if ($traceBusyResults.Count -gt 0 -and $traceBusyResults.Count -eq $traceErrorResults.Count -and
                        $traceErrorResults.Count -eq [int]$traceRotationSummary.Errors) {
                        $traceBusyNames = @($traceBusyResults | ForEach-Object { [string]$_.SourceName })
                    }
                }
                if ($traceBusyNames.Count -gt 0) {
                    foreach ($traceDeferredError in $traceDeferredErrors) { Write-Log -Message $traceDeferredError -Level "WARNING" }
                    $traceDeferredErrors.Clear()
                    Write-Log -Message "Trace-файл(и) зайнято іншим процесом, не переміщено: $($traceBusyNames -join ', '). Відновлення служби через це не зупиняється й не вважається невдалим; файл лишився на місці, його обробить нічний Maintenance" -Level "WARNING"
                } else {
                    foreach ($traceDeferredError in $traceDeferredErrors) { Write-Log -Message $traceDeferredError -Level "ERROR" }
                    $traceDeferredErrors.Clear()
                    if ([int]$traceRotationSummary.Errors -gt 0) {
                        $script:criticalErrorOccurred = $true
                    }
                }
            }
        }
        catch {
            foreach ($traceDeferredError in $traceDeferredErrors) { Write-Log -Message $traceDeferredError -Level "ERROR" }
            $traceDeferredErrors.Clear()
            $errorMsg = "Помилка при обробці Trace-файлів: $($_.Exception.Message)"
            Write-Log -Message "ПОМИЛКА: $errorMsg" -Level "ERROR"
            Send-SlackAlert -Message $errorMsg -IsCritical
            $script:criticalErrorOccurred = $true
        }
    }

    # Компонент exchangAPI обробляється незалежно, але лише за наявності
    # встановленої та не відключеної служби — і лише коли вона фактично
    # зупинена: переміщувати журнал з-під працюючого застосунку означає або
    # отримати відмову доступу, або відрізати частину записів.
    if ($exchangAPIServiceEnabled) {
        $exchangAPIStatus = try {
            [string](Get-Service -Name $ExchangAPIServiceName -ErrorAction Stop).Status
        } catch {
            'Unknown'
        }
        if ($exchangAPIStatus -eq 'Stopped') {
            try {
                Write-Log "==="
                Write-Log -Message "=== ОБРОБКА ЛОГІВ EXCHANGAPI ===" -Level "INFO"
                # Плоске призначення (без каталогу-дати): нова модель зберігає
                # оригінальні імена і пакує їх у добовий exchangAPI_YYYYMMDD.mdz
                # тим самим движком, що Trace; legacy каталоги-дати не чіпаються.
                $exchangeRotationSummary = Invoke-BRAVOExchangeApiLogRotation `
                    -SourceDirectory ([string]$exchangeApiRuntime.Directory) `
                    -DestinationDirectory $EXCHANGE_LOG_DIR `
                    -Patterns $EXCHANGAPI_LOG_FILTERS `
                    -RetryCount $MoveRetryCount `
                    -RetryDelaySeconds $MoveRetryDelaySeconds `
                    -Logger $bravoLogRotationLogger
                $Counters.ExchangeApiLogsFoundCount = [int]$exchangeRotationSummary.Found
                $Counters.ExchangeApiLogsProcessedCount = [int]$exchangeRotationSummary.Moved
                if ([int]$exchangeRotationSummary.Errors -gt 0) {
                    $script:criticalErrorOccurred = $true
                }
            } catch {
                $errorMsg = "Помилка при обробці логів exchangAPI: $($_.Exception.Message)"
                Write-Log -Message "ПОМИЛКА: $errorMsg" -Level "ERROR"
                Send-SlackAlert -Message $errorMsg -IsCritical
                $script:criticalErrorOccurred = $true
            }
        } else {
            Write-Log -Message "Ротацію логів exchangAPI пропущено: службу $ExchangAPIServiceName не зупинено (стан: $exchangAPIStatus)" -Level "WARNING"
        }
    }

    # Компонент BRAVO Web обробляється лише за наявності активної служби,
    # необхідних каталогів і фактично зупиненого Apache: httpd тримає
    # access.log/error.log відкритими, доки працює.
    if ($BravoWebMaintenanceEnabled -and $ApacheEnabled) {
        $bravoWebStatus = try {
            [string](Get-Service -Name $BravoWebServiceName -ErrorAction Stop).Status
        } catch {
            'Unknown'
        }
        if ($bravoWebStatus -eq 'Stopped') {
            try {
                Write-Log "==="
                Write-Log -Message "=== ОБРОБКА ЛОГІВ APACHE ===" -Level "INFO"
                $apacheRotationSummary = Invoke-BRAVOApacheLogRotation `
                    -SourceDirectory $APACHE_LOGS_DIR `
                    -DestinationDirectory $APACHE_DAILY_LOG_DIR `
                    -Filter $APACHE_LOG_FILTER `
                    -RetryCount $MoveRetryCount `
                    -RetryDelaySeconds $MoveRetryDelaySeconds `
                    -Logger $bravoLogRotationLogger
                $Counters.WebApacheLogsProcessedCount = [int]$apacheRotationSummary.Moved

                Write-Log -Message "==="
                Write-Log -Message "=== ОБРОБКА ЛОГІВ BRAVO WEB APPLICATION ===" -Level "INFO"
                $webApplicationRotationSummary = Invoke-BRAVOWebApplicationLogRotation `
                    -SourceDirectory $WWW_LOGS_DIR `
                    -DestinationDirectory $BRAVOWEB_APP_DAILY_LOG_DIR `
                    -Filter $BRAVOWEB_APP_LOG_FILTER `
                    -RetryCount $MoveRetryCount `
                    -RetryDelaySeconds $MoveRetryDelaySeconds `
                    -Logger $bravoLogRotationLogger
                $Counters.WebWwwLogsProcessedCount = [int]$webApplicationRotationSummary.Moved

                if ([int]$apacheRotationSummary.Errors -gt 0 -or
                    [int]$webApplicationRotationSummary.Errors -gt 0) {
                    $script:criticalErrorOccurred = $true
                }
            } catch {
                $errorMsg = "Помилка при обробці логів BRAVO Web: $($_.Exception.Message)"
                Write-Log -Message "ПОМИЛКА: $errorMsg" -Level "ERROR"
                Send-SlackAlert -Message $errorMsg -IsCritical
                $script:criticalErrorOccurred = $true
            }
        } else {
            Write-Log -Message "Ротацію логів BRAVO Web пропущено: службу $BravoWebServiceName не зупинено (стан: $bravoWebStatus)" -Level "WARNING"
        }
    }
}

function Invoke-BRAVOMaintenanceServiceStartSequence {
    # Запуск служб у канонічному порядку BRAVO -> exchangAPI -> BRAVO Web.
    # Запускається лише служба з наміром перезапуску (-RestartIntent: ключі
    # Bravo/ExchangeApi/BravoWeb) і лише коли цілісність моделі встановлено
    # ($script:modelIntegrityEstablished); призупинену оператором службу не
    # запускають (#360). Після спроби запуску BRAVO (і лише тоді, #314 FR-2)
    # в журнал іде діагностичний рядок про BRAVO Trace (-TraceConfiguration).
    # Будь-який збій запуску — ERROR, критичне сповіщення,
    # $script:criticalErrorOccurred і $Outcome.RestartFailed = $true
    # (ownership-маркер тоді лишається). $Outcome.Attempted / $Outcome.Started
    # (ключ служби -> $true) — чи запускали службу і чи вона запустилась:
    # з них облік спроб відновлення впалих служб (#314 FR-5).
    param(
        [Parameter(Mandatory = $true)][object]$ServiceSet,
        [Parameter(Mandatory = $true)][hashtable]$RestartIntent,
        [AllowNull()][object]$TraceConfiguration,
        [Parameter(Mandatory = $true)][int]$StartTimeoutSeconds,
        [Parameter(Mandatory = $true)][int]$PollIntervalSeconds,
        [Parameter(Mandatory = $true)][hashtable]$Outcome
    )

    $BravoServiceName = $ServiceSet.Bravo.Name
    $BravoMaintenanceEnabled = $ServiceSet.Bravo.Managed
    $ExchangAPIServiceName = $ServiceSet.ExchangeApi.Name
    $BravoWebServiceName = $ServiceSet.BravoWeb.Name
    $serviceWasRunning = $RestartIntent
    $traceConfiguration = $TraceConfiguration
    $ServiceStartTimeoutSeconds = $StartTimeoutSeconds
    $ServicePollIntervalSeconds = $PollIntervalSeconds
    $Outcome.Attempted = @{}
    $Outcome.Started = @{}

    # 1. Запуск служби BRAVO
    try {
        # Призупинену оператором службу (Paused, а також PausePending /
        # ContinuePending — той самий набір, що й у фазі зупинки) не запускаємо:
        # Maintenance її не зупиняв, пауза зберігається (#360).
        if ($script:modelIntegrityEstablished -and $serviceWasRunning.Bravo -and [string](Get-Service -Name $BravoServiceName).Status -notin @('Running', 'Paused', 'PausePending', 'ContinuePending')) {
            Write-Log -Message "Запуск служби $BravoServiceName..." -Level "INFO"
            $Outcome.Attempted.Bravo = $true
            $serviceResult = Invoke-ServiceStateChange `
                -Name $BravoServiceName `
                -DesiredStatus Running `
                -TimeoutSeconds $ServiceStartTimeoutSeconds `
                -PollIntervalSeconds $ServicePollIntervalSeconds
            if ($serviceResult.Success) {
                Write-Log -Message "Служба $BravoServiceName успішно запущена" -Level "SUCCESS"
                $script:bravoServiceStartedThisRun = $true
                $Outcome.Started.Bravo = $true
            } else {
                $errorMsg = "$BravoServiceName не запустився автоматично: $($serviceResult.Error)"
                Write-Log -Message "ПОМИЛКА: $errorMsg" -Level "ERROR"
                Send-SlackAlert -Message $errorMsg -IsCritical
                $script:criticalErrorOccurred = $true
                $Outcome.RestartFailed = $true
            }
        }
    } catch {
        $errorMsg = "Помилка при запуску ${BravoServiceName}: $($_.Exception.Message)"
        Write-Log -Message "ПОМИЛКА: $errorMsg" -Level "ERROR"
        Send-SlackAlert -Message $errorMsg -IsCritical
        $script:criticalErrorOccurred = $true
        $Outcome.RestartFailed = $true
    }

    # Діагностика, не перевірка: BRAVO створює trace лише під час першої
    # debug-події, тому його відсутність одразу після старту нормальна. Рядок
    # у журналі потрібен лише для того, щоб при розборі інциденту було видно
    # фактичний стан, а не доводилося здогадуватись. На exit code не впливає.
    # Лише коли службу BRAVO справді запускали (#314 FR-2): інакше рядок
    # «після запуску» вводив би в оману.
    if ($Outcome.Attempted['Bravo'] -and $BravoMaintenanceEnabled -and $null -ne $traceConfiguration -and $traceConfiguration.IsValid) {
        $traceRecreated = Test-Path -LiteralPath $traceConfiguration.TracePath -PathType Leaf
        Write-Log -Message (
            "BRAVO Trace після запуску служби: $(if ($traceRecreated) { 'створено заново' } else { 'ще не створено (очікувано до першої debug-події)' }) — $($traceConfiguration.TracePath)"
        ) -Level "INFO"
    }

    # 2. Запуск exchangAPI лише через встановлену та не відключену Windows-службу
    # (не піднімаємо, якщо цілісність моделі не встановлено — той самий гейт).
    if ($script:modelIntegrityEstablished -and $serviceWasRunning.ExchangeApi) {
        try {
            $serviceStatus = [string](Get-Service -Name $ExchangAPIServiceName -ErrorAction Stop).Status
            # Призупинену оператором службу (Paused/PausePending/ContinuePending) не запускаємо (#360).
            if ($serviceStatus -notin @('Running', 'Paused', 'PausePending', 'ContinuePending')) {
                Write-Log -Message "Запуск служби $ExchangAPIServiceName..." -Level "INFO"
                $Outcome.Attempted.ExchangeApi = $true
                $serviceResult = Invoke-ServiceStateChange `
                    -Name $ExchangAPIServiceName `
                    -DesiredStatus Running `
                    -TimeoutSeconds $ServiceStartTimeoutSeconds `
                    -PollIntervalSeconds $ServicePollIntervalSeconds
                if ($serviceResult.Success) {
                    Write-Log -Message "Служба $ExchangAPIServiceName успішно запущена" -Level "SUCCESS"
                    $Outcome.Started.ExchangeApi = $true
                } else {
                    throw $serviceResult.Error
                }
            } else {
                Write-Log -Message "Служба $ExchangAPIServiceName вже запущена" -Level "INFO"
            }
        } catch {
            $errorMsg = "Помилка при запуску служби ${ExchangAPIServiceName}: $($_.Exception.Message)"
            Write-Log -Message "ПОМИЛКА: $errorMsg" -Level "ERROR"
            Send-SlackAlert -Message $errorMsg -IsCritical
            $script:criticalErrorOccurred = $true
            $Outcome.RestartFailed = $true
        }
    }

    # 3. Запуск BRAVO Web (виконується останнім; той самий гейт цілісності)
    if ($script:modelIntegrityEstablished -and $serviceWasRunning.BravoWeb) {
        try {
            $ApacheService = Get-Service -Name $BravoWebServiceName -ErrorAction Stop
            # Призупинену оператором службу (Paused/PausePending/ContinuePending) не запускаємо (#360).
            if ([string]$ApacheService.Status -notin @('Running', 'Paused', 'PausePending', 'ContinuePending')) {
                Write-Log -Message "Запуск служби BRAVO Web ($BravoWebServiceName)..." -Level "INFO"
                $Outcome.Attempted.BravoWeb = $true
                $serviceResult = Invoke-ServiceStateChange `
                    -Name $BravoWebServiceName `
                    -DesiredStatus Running `
                    -TimeoutSeconds $ServiceStartTimeoutSeconds `
                    -PollIntervalSeconds $ServicePollIntervalSeconds
                if ($serviceResult.Success) {
                    Write-Log -Message "Службу BRAVO Web успішно запущено" -Level "SUCCESS"
                    $Outcome.Started.BravoWeb = $true
                } else {
                    throw $serviceResult.Error
                }
            } else {
                Write-Log -Message "Служба BRAVO Web вже запущена - операція не потрібна" -Level "INFO"
            }
        } catch {
            $errorMsg = "Помилка при запуску служби BRAVO Web ($BravoWebServiceName): $($_.Exception.Message)"
            Write-Log -Message "ПОМИЛКА: $errorMsg" -Level "ERROR"
            Send-SlackAlert -Message $errorMsg -IsCritical
            $script:criticalErrorOccurred = $true
            $Outcome.RestartFailed = $true
        }
    }
}
