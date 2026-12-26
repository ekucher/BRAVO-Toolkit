##########
# BravoSoft
# Author: Evgeniy Kucher
# Version metadata is loaded from VERSION.json through BRAVO_CONFIG_LOADER.ps1.
##########

param (
    [switch]$ForceRestore,
    [switch]$RunMissedRestoreOnly,
    [switch]$RecoverServices,
    [switch]$DisableSizeCheck,
    [switch]$EnableAllSlack,
    [switch]$DisableAllSlack,
    [ValidateSet("on", "off")]
    [string]$AutoShutdown,
    [Alias("ArchivLims")]
    [ValidateSet("on", "off")]
    [string]$ArchiveAfterMaintenance,
    [string]$ConfigPath,
    [bool]$ConfigPathWasExplicit = $false,
    [switch]$NoPause,
    [Parameter(Mandatory = $true)][string]$RuntimeRoot,
    [Parameter(Mandatory = $true)][string]$EntryScriptPath
)

# Тіло runtime — одна функція, за зразком BRAVO.Health.Runtime.ps1
# (Invoke-BRAVOHealth): прямий запуск файлу (& у BRAVO.Maintenance.psm1)
# виконує тіло через invocation guard наприкінці файлу, а dot-source лише
# визначає функцію й нічого не виконує. param() функції повторює param()
# скрипта один в один (типи, атрибути, alias, ValidateSet, значення за
# замовчуванням), а guard передає лише $PSBoundParameters скрипта: тіло
# читає $PSBoundParameters.ContainsKey('AutoShutdown'/'ArchiveAfterMaintenance'),
# тому всередині функції він мусить містити рівно ті ключі, які викликач
# справді передав, а незадані параметри отримують ті самі значення за
# замовчуванням з ідентичного param(). Функції runtime визначаються в scope
# обгортки й, як і раніше, бачать змінні тіла через динамічний scope (усі
# вони викликаються зсередини обгортки); стан, який читають через $script:
# або Get-Variable -Scope Script, тіло пише явно через $script:, а exit
# усередині функції завершує весь скрипт тим самим кодом.
function Invoke-BRAVOMaintenance {
    # PSSA PSAvoidUsingUsernameAndPasswordParams збирає параметри з УСІХ
    # вкладених функцій обгортки разом: UserSid (Get-BRAVOMaintenanceExecutionMode)
    # і ArchivePassword (Trace-функції) дають хибне спрацювання на самій
    # Invoke-BRAVOMaintenance. Жодна окрема вкладена функція не має обох —
    # це стереже Console/MaintenanceRuntimeNestedFunctionsNoUserAndPasswordParams.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute(
        'PSAvoidUsingUsernameAndPasswordParams', '',
        Justification = 'Хибне спрацювання від агрегації параметрів вкладених функцій; кожну вкладену функцію перевіряє окремий self-test.')]
    param (
        [switch]$ForceRestore,
        [switch]$RunMissedRestoreOnly,
        [switch]$RecoverServices,
        [switch]$DisableSizeCheck,
        [switch]$EnableAllSlack,
        [switch]$DisableAllSlack,
        [ValidateSet("on", "off")]
        [string]$AutoShutdown,
        [Alias("ArchivLims")]
        [ValidateSet("on", "off")]
        [string]$ArchiveAfterMaintenance,
        [string]$ConfigPath,
        [bool]$ConfigPathWasExplicit = $false,
        [switch]$NoPause,
        [Parameter(Mandatory = $true)][string]$RuntimeRoot,
        [Parameter(Mandatory = $true)][string]$EntryScriptPath
    )

$bravoScriptDirectory = $RuntimeRoot

# Спільні PowerShell-модулі runtime.
# BRAVO.Discovery тут явно, а не "його ж імпортує BRAVO_CONFIG_LOADER.ps1":
# ротація Trace й exchangAPI читає з нього Get-BRAVOServiceExecutablePath і
# ConvertTo-BRAVOIniPathValue, а покладатися на порядок чужих імпортів для
# власних залежностей — рівно та помилка, яку вже задокументовано в шапці
# самого BRAVO.Discovery.
# BRAVO.BazaSync — рівно заради канонічного рекурсивного creator'а
# remote-каталогів (New-BRAVOBazaRemoteDirectoryRecursive), який потрібен
# добовій Trace-передачі. Функція duck-typed по $Session і не пов'язана з
# BAZA-станом; сам імпорт побічних ефектів не має (тягне лише
# BRAVO.Compatibility і BRAVO.ArchiveRuntime, вже імпортовані тут).
# Архітектурний борг: префікс Baza в Trace-контексті — свідомий компроміс
# проти другої власної реалізації; нейтральний власник SFTP-примітивів —
# тема окремого рефактора.
foreach ($moduleName in @('BRAVO.Compatibility', 'BRAVO.Credentials', 'BRAVO.ArchiveHelpers', 'BRAVO.ArchiveRuntime', 'BRAVO.Logging', 'BRAVO.Console', 'BRAVO.ExitCodes', 'BRAVO.Discovery', 'BRAVO.System', 'BRAVO.BazaSync', 'BRAVO.Status', 'BRAVO.DiskSpace', 'BRAVO.Operations', 'BRAVO.LogSync')) {
    $modulePath = Join-Path $bravoScriptDirectory "modules\$moduleName\$moduleName.psd1"
    if (-not (Test-Path -LiteralPath $modulePath -PathType Leaf)) {
        throw "Не знайдено спільний PowerShell-модуль: $modulePath"
    }
    Import-Module -Name $modulePath -ErrorAction Stop
}
# #480: формат-валідація sftpHostKey (ConvertTo-BRAVOSshHostKeyFingerprint) у кожному споживачі.
$hostKeySchemaModulePath = Join-Path $bravoScriptDirectory 'modules\BRAVO.Configuration\BRAVO.Configuration.Schema.psd1'
if (-not (Test-Path -LiteralPath $hostKeySchemaModulePath -PathType Leaf)) {
    throw "Не знайдено PowerShell-модуль схеми конфігурації: $hostKeySchemaModulePath"
}
Import-Module -Name $hostKeySchemaModulePath -ErrorAction Stop
Assert-BRAVOPowerShellCompatibility
[void](Initialize-BRAVOConsoleEncoding -CodePage 65001)
$script:BRAVOCompatibility = Get-BRAVOCompatibilityInfo
$script:BRAVOPowerShellUpdate = Get-BRAVOPowerShellUpdateRecommendation
# Свіжість накопичувальних оновлень Windows Toolkit не перевіряє ніде
# (ні тут, ні в BRAVO_HEALTH). Тут вона лише додавала WARNING (а
# отже, ненульовий код завершення 10) до операції, на результат якої вік
# патчів не впливає. Перевірки платформи (ОС, build, PowerShell, .NET,
# архітектура, API) лишаються вище й на місці.
$notificationHelpersPath = Join-Path $bravoScriptDirectory 'modules\BRAVO.Notifications\BRAVO.Notifications.psd1'
if (-not (Test-Path -LiteralPath $notificationHelpersPath -PathType Leaf)) {
    throw "Не знайдено PowerShell-модуль notifications: $notificationHelpersPath"
}
Import-Module -Name $notificationHelpersPath -ErrorAction Stop

# #478: точка раннього виходу Maintenance (ДО фінального запису) — спершу
# best-effort machine-readable status-файл, лише потім exit. Раніше ранні
# виходи (ToolIntegrity 32, помилки конфігурації 30/31, середовище 90)
# завершували процес без запису, і BRAVO_STATUS_Maintenance.json лишався з
# попереднім "OK", хоча Task Scheduler показував ненульовий код.
# Визначено ДО розбору конфігурації: перші виходи (код 30) трапляються ще до
# визначення $stateRoot — тоді запис неможливий і пропускається (лише
# WARNING у лог; нічого не вигадується). Fail-soft: збій запису або логування
# (Write-Log може ще не існувати) НЕ змінює код завершення.
# НЕ використовується (навмисно) для: lock-busy (прогін не відбувся — статус
# останнього реального прогону не затирається), Recovery-виходів
# (відкладено до 5.3 разом із lock/preservation), дочірнього елевованого
# процесу (статус пише він сам), disk-preflight (пише статус із власними
# лічильниками) і фінального exit.
function Write-BRAVOMaintenanceEarlyExitStatus {
    # Лише запис (fail-soft, без exit): окремою функцією, бо exit
    # блокування цілісності інструментів лишається буквальним
    # `exit (Resolve-BRAVOExitCode -ToolIntegrityViolation)` (на нього
    # спирається статичний тест #299 Maintenance/ToolIntegrityExitSendsCriticalImmediately).
    param(
        [Parameter(Mandatory = $true)][int]$ExitCode,
        [Parameter(Mandatory = $true)][string]$Reason,
        # Вихід саме через зайнятий operation lock (#598): нічна робота не
        # виконана, і це має бути видно. Новіший результат власника lock і
        # попередню помилку захищає -KeepStronger, тож перевірка lock зайва.
        [switch]$OperationLockBusy
    )

    try {
        $earlyStateRootVariable = Get-Variable -Name stateRoot -ErrorAction SilentlyContinue
        $earlyStateRoot = if ($null -ne $earlyStateRootVariable) { [string]$earlyStateRootVariable.Value } else { '' }
        if ([string]::IsNullOrWhiteSpace($earlyStateRoot)) {
            throw 'stateRoot ще не визначено'
        }
        $earlyStartedAtVariable = Get-Variable -Name ScriptStartTime -Scope Script -ErrorAction SilentlyContinue
        $earlyStartedAt = if ($null -ne $earlyStartedAtVariable -and $earlyStartedAtVariable.Value -is [datetime]) {
            [datetime]$earlyStartedAtVariable.Value
        } else {
            Get-Date
        }
        # ARCH-001: ранні виходи йдуть ДО Enter-BRAVOMaintenanceOperationLock,
        # тож другий екземпляр міг би затерти статус того, що працює (і пізніше
        # його успішний фінальний запис). Статус пишеться лише коли спільний
        # operation lock (Maintenance і Archive) вільний: короткочасно
        # захоплюємо той самий lock-файл (ті ж Open-параметри, що в
        # Enter-BRAVOMaintenanceOperationLock) на час запису. Зайнятий або
        # невизначений стан — fail-closed: не пишемо, лише лог із причиною.
        $earlyLockSettingsVariable = Get-Variable -Name operationLockSettings -ErrorAction SilentlyContinue
        $earlyLockPath = if ($null -ne $earlyLockSettingsVariable -and $null -ne $earlyLockSettingsVariable.Value) { [string]$earlyLockSettingsVariable.Value.Path } else { '' }
        if ([string]::IsNullOrWhiteSpace($earlyLockPath)) {
            throw 'шлях operation lock невідомий — статус не записано (захист від перезапису статусу іншого екземпляра)'
        }
        $earlyLockStream = $null
        # Власний lock цього прогону вже захищає запис (recovery guard, вето):
        # повторне відкриття того самого файла лише дало б хибне «зайнято».
        $earlyOwnLockVariable = Get-Variable -Name maintenanceOperationLock -Scope Script -ErrorAction SilentlyContinue
        $earlyLockNeeded = -not $OperationLockBusy -and ($null -eq $earlyOwnLockVariable -or $null -eq $earlyOwnLockVariable.Value)
        if ($earlyLockNeeded) { try {
            # Як в Enter-BRAVOMaintenanceOperationLock: на свіжій установці каталогу lock ще немає.
            $earlyLockDirectory = Split-Path -Path $earlyLockPath -Parent
            if (-not (Test-Path -LiteralPath $earlyLockDirectory -PathType Container)) {
                [void](New-Item -ItemType Directory -Path $earlyLockDirectory -Force -ErrorAction Stop)
            }
            $earlyLockStream = [System.IO.File]::Open($earlyLockPath, [System.IO.FileMode]::OpenOrCreate, [System.IO.FileAccess]::ReadWrite, [System.IO.FileShare]::Read)
        } catch {
            throw 'operation lock зайнятий іншим екземпляром або недоступний — статус не записано (захист від перезапису статусу іншого екземпляра)'
        } }
        try {
            # Без сирих повідомлень, шляхів чи секретів — лише маркери.
            $earlyWriteResult = Write-BRAVOOperationStatus `
                -KeepStronger `
                -StateRoot $earlyStateRoot `
                -Operation Maintenance `
                -ExitCode $ExitCode `
                -ExitCodeName (Get-BRAVOExitCodeName -Code $ExitCode) `
                -StartedAt $earlyStartedAt `
                -Details @{ earlyTermination = $true; earlyExitReason = $Reason }
        } finally {
            if ($null -ne $earlyLockStream) { $earlyLockStream.Dispose() }
        }
        if (-not $earlyWriteResult.Written -and $null -ne (Get-Command -Name Write-Log -CommandType Function -ErrorAction SilentlyContinue)) {
            $earlyKeepText = switch ([string]$earlyWriteResult.Reason) {
                'PreviousError' { 'попередній прогін завершився помилкою' }
                'NewerResult' { 'інший прогін завершився пізніше' }
                default { 'файл зайнятий іншим процесом' }
            }
            Write-Log -Message "Status-файл Maintenance лишено без змін ($Reason, код $ExitCode): $earlyKeepText" -Level 'INFO'
        }
    } catch {
        $earlyStatusFailureMessage = "ПОПЕРЕДЖЕННЯ: не вдалося записати machine-readable status-файл Maintenance ($Reason): $($_.Exception.Message)"
        try {
            if ($null -ne (Get-Command -Name Write-Log -CommandType Function -ErrorAction SilentlyContinue)) {
                Write-Log -Message $earlyStatusFailureMessage
            } else {
                Write-Warning $earlyStatusFailureMessage
            }
        } catch {
            $null = $_
        }
    }
}

function Complete-BRAVOMaintenanceEarlyExit {
    param(
        [Parameter(Mandatory = $true)][int]$ExitCode,
        [Parameter(Mandatory = $true)][string]$Reason
    )

    Write-BRAVOMaintenanceEarlyExitStatus -ExitCode $ExitCode -Reason $Reason
    exit $ExitCode
}

# Пауза при ручному запуску мала охопити геть усі точки виходу нижче
# (їх багато, розкидані по всьому файлу), а не лише останню. exit
# всередині try ГАРАНТОВАНО проходить крізь усі finally на своєму шляху
# (перевірено емпірично, включно з вкладеними try/catch/finally) — тому
# один зовнішній try/finally навколо решти файлу безпечніше й надійніше,
# ніж вставляти виклик паузи перед кожним окремим exit.
try {

# P0 Configuration Foundation: справжня межа виклику оператора — root
# entrypoint, і лише ВІН знає, чи -ConfigPath був реально переданий: сюди
# ConfigPath завжди приходить уже резолвленим і непорожнім, тому
# $PSBoundParameters тут відновити намір не може (acceptance-клас дефектів
# CF-17/AUTO-intent). Намір приймається явним -ConfigPathWasExplicit;
# додаткова перевірка порожнього шляху страхує від помилкового виклику з
# прапорцем без шляху (та сама семантика, що в Import-BravoConfiguration).
$configPathWasExplicit = $ConfigPathWasExplicit -and
    -not [string]::IsNullOrWhiteSpace($ConfigPath)
if ([string]::IsNullOrWhiteSpace($ConfigPath)) {
    $ConfigPath = Join-Path $bravoScriptDirectory "BRAVO.config"
}

# Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass –Force

# За потреби запит на підвищення дозволу виконання скрипта. SYSTEM не має
# інтерактивного UAC-сеансу, а Start-Process -Verb RunAs там повертає 0x80070001.
$currentIdentity = [Security.Principal.WindowsIdentity]::GetCurrent()
$currentPrincipal = New-Object Security.Principal.WindowsPrincipal($currentIdentity)
$isLocalSystem = $currentIdentity.User.Value -eq 'S-1-5-18'
If (-not $isLocalSystem -and -not $currentPrincipal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
	$elevatedArguments = @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", "`"$EntryScriptPath`"")
	if ($ForceRestore) { $elevatedArguments += "-ForceRestore" }
	if ($RunMissedRestoreOnly) { $elevatedArguments += "-RunMissedRestoreOnly" }
	if ($RecoverServices) { $elevatedArguments += "-RecoverServices" }
	if ($DisableSizeCheck) { $elevatedArguments += "-DisableSizeCheck" }
	if ($EnableAllSlack) { $elevatedArguments += "-EnableAllSlack" }
	if ($DisableAllSlack) { $elevatedArguments += "-DisableAllSlack" }
	if ($PSBoundParameters.ContainsKey('AutoShutdown')) { $elevatedArguments += @("-AutoShutdown", $AutoShutdown) }
	if ($PSBoundParameters.ContainsKey('ArchiveAfterMaintenance')) {
        $elevatedArguments += @("-ArchiveAfterMaintenance", $ArchiveAfterMaintenance)
    }
    # AUTO -> не вбудовувати -ConfigPath: elevated-процес сам повторить ту
    # саму auto-derivation проти свого RuntimeRoot. EXPLICIT -> зберегти
    # точний шлях (свідомий намір оператора не губиться при елевації).
    if ($configPathWasExplicit) {
        $elevatedArguments += @("-ConfigPath", "`"$ConfigPath`"")
    }
	$elevatedProcess = Start-Process powershell.exe -ArgumentList $elevatedArguments -Verb RunAs -Wait -PassThru
	Exit $elevatedProcess.ExitCode
}

# Вмикаємо TLS 1.2 АДИТИВНО (канонічний Enable-BRAVOTls12 з BRAVO.Compatibility,
# імпортованого вище з -ErrorAction Stop): уже ввімкнені протоколи
# (напр. Tls13, Tls11) зберігаються, а не затираються значенням 3072.
Enable-BRAVOTls12
[Net.ServicePointManager]::Expect100Continue = $false

# Очистка терміналу
Clear-Host

# Стан lock-а операції обслуговування. Exit-BRAVOMaintenanceOperationLock
# читає ці змінні у шляхах очищення, які можуть спрацювати ще до захоплення
# lock-а, а Set-StrictMode (успадкований від конфігураційного завантажувача)
# робить читання неоголошеної змінної помилкою.
$script:maintenanceOperationLock = $null
$script:maintenanceOperationLockPath = $null

# P2-6 (PR #136 review): чи ОРГАНІЧНО дійшло виконання до точки, де раніше
# викликався Invoke-AutoShutdown (тобто жодна попередня операція в try не
# кинула необроблений виняток) — фактичний виклик shutdown.exe тепер
# відкладений до кінця скрипта (після best-effort вивантаження власних
# логів), а цей прапорець відтворює ТУ САМУ семантику "виняток раніше ->
# автовимкнення взагалі не намагається виконатись", яка діяла до
# рефактору. Ініціалізовано тут (а не лише в місці встановлення) з тієї ж
# причини, що lock-змінні вище: читається під Set-StrictMode навіть на
# шляхах дуже раннього виходу, де точка встановлення нижче не досягається.
$script:autoShutdownReachable = $false

# R3-1 (PR #136, третє коло review): ідемпотентний прапорець
# Invoke-BRAVOMaintenanceOwnLogUpload — ініціалізовано тут (а не лише в
# точці встановлення) з тієї ж причини, що autoShutdownReachable вище:
# читається під Set-StrictMode навіть на шляхах дуже раннього виходу.
$script:maintenanceOwnLogUploadAttempted = $false
# #364: той самий принцип для Invoke-BRAVOMaintenanceRuntimeLogSync.
$script:maintenanceRuntimeLogSyncAttempted = $false

# ===== ЗАВАНТАЖЕННЯ НАЛАШТУВАНЬ =====
# P0 Configuration Foundation: BRAVO.config став опційним основним
# override-шаром — попередня жорстка "файл мусить існувати" перевірка тут
# дублювала (і випереджала) те саме рішення, яке Import-BravoConfiguration
# приймає коректно сама: auto-derived відсутній BRAVO.config -> canonical
# built-in defaults + BRAVO.local.config; явно вказаний відсутній
# -ConfigPath -> як і раніше, помилка конфігурації (exit 30 через catch
# нижче). GetFullPath замість Resolve-Path — нормалізація шляху без вимоги
# існування файлу (той самий канон, що Archive/Health/DataRestore).
try {
    $ConfigPath = [System.IO.Path]::GetFullPath($ConfigPath)
    $configRoot = Split-Path -Path $ConfigPath -Parent
    # Завантажувач і modules\ беруться з КОМПЛЕКТУ, а не з каталогу
    # конфігурації: -ConfigPath може вказувати на C:\Program Files\BRAVO-Toolkit\CONFIGS\SERVER1.config,
    # де немає ні BRAVO_CONFIG_LOADER.ps1, ні modules\.
    $configurationLoaderPath = Join-Path $bravoScriptDirectory 'BRAVO_CONFIG_LOADER.ps1'
    if (-not (Test-Path -LiteralPath $configurationLoaderPath -PathType Leaf)) {
        throw "Configuration loader not found: $configurationLoaderPath"
    }
    . $configurationLoaderPath
    # Issue #216 (Wave B): production runtime entrypoint — не виконує
    # BRAVO.config автоматично лише тому, що він опинився поруч на диску;
    # див. коментар біля $DisallowLegacyPrimaryAutoDetect у
    # BRAVO_CONFIG_LOADER.ps1.
    Import-BravoConfiguration `
        -ConfigRoot $configRoot `
        -ConfigPath $ConfigPath `
        -RuntimeRoot $bravoScriptDirectory `
        -ConfigPathWasExplicit:$configPathWasExplicit `
        -DisallowLegacyPrimaryAutoDetect
    $script:ScriptVersion = [string]$global:ScriptVersion
    $script:ScriptDate = [string]$global:ScriptDate
    $script:ScriptBuildId = [string]$global:ScriptBuildId

    if ($null -eq $credentialSettings -or
        $null -eq (Get-Command -Name Initialize-BRAVOCredentialManager -ErrorAction SilentlyContinue)) {
        throw "вбудований Credential Manager недоступний"
    }
    [void](Import-BRAVOInstitutionSettings `
        -CredentialSettings $credentialSettings `
        -BravoSettings $bravoSettings)

    $MaintenanceConfig = $maintenanceSettings
    if ($null -eq $MaintenanceConfig) {
        throw "У BRAVO.config відсутня секція maintenanceSettings"
    }
    if ($null -eq $pathSettings -or
        [string]::IsNullOrWhiteSpace([string]$effectiveLimsRoot) -or
        [string]::IsNullOrWhiteSpace([string]$systemLogRoot) -or
        [string]::IsNullOrWhiteSpace([string]$backupRootPath)) {
        throw "У BRAVO.config не вдалося визначити ефективні корені (EffectiveLIMSRoot/SystemLogRoot/BackupRoot)"
    }
} catch {
    Write-Host "ПОМИЛКА читання конфігурації '$ConfigPath': $(Protect-BRAVOLogSecret -Text $_.Exception.Message)" -ForegroundColor Red
    Complete-BRAVOMaintenanceEarlyExit -ExitCode 30 -Reason 'ConfigurationLoad'
}

$requiredConfigPaths = @(
    "General.ObjectName",
    "General.ArchivePrefix",
    "Services.BravoName",
    "Services.ExchangeApiName",
    "Restore.Day",
    "Restore.Time",
    "Restore.ArchivesKeepCount",
    "Retention.ArchiveDays",
    "Retention.LogDays",
    "Limits.MinimumFreeSpaceGB",
    "Limits.MaximumMdFileSizeGB",
    "Limits.MdFileSizeExclusions",
    "Automation.AutoShutdown",
    "Automation.ShutdownTimeoutSeconds",
    "Automation.ArchiveAfterMaintenance",
    "RangeIdMonitoring.Enabled",
    "RangeIdMonitoring.ThresholdPercent",
    "RangeIdMonitoring.CheckDelaySeconds",
    "Archiver.Parameters",
    "Logging.Level"
)

foreach ($requiredPath in $requiredConfigPaths) {
    $currentNode = $MaintenanceConfig
    foreach ($segment in $requiredPath.Split('.')) {
        if ($currentNode -is [System.Collections.IDictionary]) {
            if (-not $currentNode.Contains($segment) -or $null -eq $currentNode[$segment]) {
                Write-Host "ПОМИЛКА: У конфігурації відсутній обов'язковий параметр '$requiredPath'" -ForegroundColor Red
                Complete-BRAVOMaintenanceEarlyExit -ExitCode 30 -Reason 'MissingConfigParameter'
            }
            $currentNode = $currentNode[$segment]
        } else {
            $property = $currentNode.PSObject.Properties[$segment]
            if ($null -eq $property -or $null -eq $property.Value) {
                Write-Host "ПОМИЛКА: У конфігурації відсутній обов'язковий параметр '$requiredPath'" -ForegroundColor Red
                Complete-BRAVOMaintenanceEarlyExit -ExitCode 30 -Reason 'MissingConfigParameter'
            }
            $currentNode = $property.Value
        }
    }
}

$script:ObjectName = [string]$MaintenanceConfig.General.ObjectName
$ArchivePrefix = [string]$MaintenanceConfig.General.ArchivePrefix
$ArchivePrefixRegex = [regex]::Escape($ArchivePrefix)
$BRAVO_WEB_DIR = [Environment]::ExpandEnvironmentVariables([string]$MaintenanceConfig.General.BravoWebDirectory)
$BravoServiceName = [string]$MaintenanceConfig.Services.BravoName
$BravoWebComponentEnabled = if ($MaintenanceConfig.Services -is [System.Collections.IDictionary] -and
    $MaintenanceConfig.Services.Contains("BravoWebEnabled")) {
    [System.Convert]::ToBoolean($MaintenanceConfig.Services.BravoWebEnabled)
} else {
    # Старі конфігурації без перемикача зберігають попередню поведінку.
    $true
}
$BravoWebServiceCandidates = @($MaintenanceConfig.Services.BravoWebCandidates | ForEach-Object { ([string]$_).Trim() } | Where-Object { $_ })
$ExchangAPIServiceName = [string]$MaintenanceConfig.Services.ExchangeApiName
$ServiceStartTimeoutSeconds = if ([int]$MaintenanceConfig.Services.StartTimeoutSeconds -gt 0) {
    [int]$MaintenanceConfig.Services.StartTimeoutSeconds
} else {
    180
}
$ServiceStopTimeoutSeconds = if ([int]$MaintenanceConfig.Services.StopTimeoutSeconds -gt 0) {
    [int]$MaintenanceConfig.Services.StopTimeoutSeconds
} else {
    120
}
$ServicePollIntervalSeconds = if ([int]$MaintenanceConfig.Services.PollIntervalSeconds -gt 0) {
    [int]$MaintenanceConfig.Services.PollIntervalSeconds
} else {
    2
}
$RestoreDay = [int]$MaintenanceConfig.Restore.Day
$RestoreTime = [string]$MaintenanceConfig.Restore.Time
# Безпечне вікно АВТОМАТИЧНОЇ реставрації. Операція зупиняє служби BRAVO і
# монопольно тримає модель, тому випадковий запуск у робочий час
# неприпустимий. Вікно може перетинати північ (типово 21:00 -> 03:00).
# Конфігурації без цих ключів отримують типове вікно, а не цілодобовий
# дозвіл: відсутність явного обмеження не має означати "будь-коли".
# -ForceRestore вікном НЕ обмежується — це свідома дія оператора.
$RestoreWindowStart = if ($MaintenanceConfig.Restore -is [System.Collections.IDictionary] -and
    -not [string]::IsNullOrWhiteSpace([string]$MaintenanceConfig.Restore.WindowStart)) {
    [string]$MaintenanceConfig.Restore.WindowStart
} else {
    "21:00"
}
$RestoreWindowEnd = if ($MaintenanceConfig.Restore -is [System.Collections.IDictionary] -and
    -not [string]::IsNullOrWhiteSpace([string]$MaintenanceConfig.Restore.WindowEnd)) {
    [string]$MaintenanceConfig.Restore.WindowEnd
} else {
    "03:00"
}
$RESTORE_ARCHIVES_KEEP_COUNT = [int]$MaintenanceConfig.Restore.ArchivesKeepCount
# Поріг «малого» файлу MODEL для самоперевірки реставрації (Compare-FileSizes).
# Файли, менші за поріг ДО реставрації, НЕ оцінюються відсотковим правилом
# (>= 50%) і правилом «після <= MinSizeBytes»: легітимне ущільнення
# невеликої таблиці під час repair (реальний випадок: 4,5 КБ -> 2,0 КБ,
# -55,6%) давало хибний CRITICAL, відкат моделі й exit 43. Критичними для
# малих файлів лишаються лише зникнення файлу (незмінна логіка відсутніх
# файлів) та обнулення до 0 байт. Файли від порогу й більші перевіряються
# незмінним правилом (>= 50% або <= MinSizeBytes після реставрації).
#
# Fail-closed: некоректне значення (не ціле число, від'ємне, понад 100 МБ)
# НЕ вимикає перевірку і НЕ розширює послаблення на великі файли — замість
# нього діє типовий поріг 1 МБ, а викликач логує WARNING. 0 — найсуворіший
# режим: відсоткове правило для всіх файлів, як до цього порогу. Верхня
# межа 100 МБ гарантує, що основна модель (гігабайтні .md) ніколи не
# потрапить під послаблене правило через помилку в конфігурації.
function Resolve-BRAVORestoreSmallFileThresholdBytes {
    param([AllowNull()]$Value)

    $defaultBytes = [long]1048576
    $maximumBytes = [long]104857600
    if ($null -eq $Value) {
        return [pscustomobject]@{ ThresholdBytes = $defaultBytes; InvalidValue = $null }
    }
    $valueText = ([string]$Value).Trim()
    $parsedBytes = [long]0
    $isValid = (
        -not ($Value -is [bool]) -and
        -not ($Value -is [array]) -and
        -not [string]::IsNullOrWhiteSpace($valueText) -and
        [long]::TryParse(
            $valueText,
            [System.Globalization.NumberStyles]::Integer,
            [System.Globalization.CultureInfo]::InvariantCulture,
            [ref]$parsedBytes) -and
        $parsedBytes -ge 0 -and
        $parsedBytes -le $maximumBytes
    )
    if (-not $isValid) {
        return [pscustomobject]@{ ThresholdBytes = $defaultBytes; InvalidValue = $valueText }
    }
    return [pscustomobject]@{ ThresholdBytes = $parsedBytes; InvalidValue = $null }
}
$restoreSmallFileThresholdRawValue = $null
if ($MaintenanceConfig.Restore -is [System.Collections.IDictionary] -and
    $MaintenanceConfig.Restore.Contains("IntegritySmallFileThresholdBytes")) {
    $restoreSmallFileThresholdRawValue = $MaintenanceConfig.Restore["IntegritySmallFileThresholdBytes"]
}
$RestoreSmallFileThreshold = Resolve-BRAVORestoreSmallFileThresholdBytes -Value $restoreSmallFileThresholdRawValue
$ARCHIVE_RETENTION_DAYS = [int]$MaintenanceConfig.Retention.ArchiveDays
$LOG_RETENTION_DAYS = [int]$MaintenanceConfig.Retention.LogDays
# Скільки днів зберігати вже стиснуті .mdz програмних журналів. Окрема
# політика від ArchiveDays: та відповідає за момент пакування каталогу-дати,
# ця — за момент видалення архіву. Старі конфігурації без ключа зберігають
# архіви за тим самим строком, що й службові журнали Maintenance.
$COMPRESSED_LOG_RETENTION_DAYS = if ($MaintenanceConfig.Retention -is [System.Collections.IDictionary] -and
    $MaintenanceConfig.Retention.Contains("CompressedLogDays") -and
    $null -ne $MaintenanceConfig.Retention.CompressedLogDays) {
    [math]::Max(1, [int]$MaintenanceConfig.Retention.CompressedLogDays)
} else {
    $LOG_RETENTION_DAYS
}
# 5.2.0: явний вимикач автоматичного видалення стиснутих .mdz за віком
# (включно з добовими Trace_YYYYMMDD.mdz). Типово $false — жоден .mdz не
# видаляється, доки оператор свідомо не ввімкне політику; CompressedLogDays
# діє лише разом із прапорцем. Дефолт для старих site-config гарантує
# конфіг-лоадер, тут — захисне читання тим самим Contains-патерном.
$COMPRESSED_LOG_DELETION_ENABLED = if ($MaintenanceConfig.Retention -is [System.Collections.IDictionary] -and
    $MaintenanceConfig.Retention.Contains("CompressedLogDeletionEnabled")) {
    [bool]$MaintenanceConfig.Retention.CompressedLogDeletionEnabled
} else {
    $false
}
$FAILED_ARCHIVE_RETENTION_DAYS = if ($null -ne $MaintenanceConfig.Retention.FailedArchiveDays) {
    [math]::Max(1, [int]$MaintenanceConfig.Retention.FailedArchiveDays)
} else {
    30
}
# P5 (2026-09): скільки днів понад LastWriteTime лишати локально ПОВНІСТЮ
# верифіковане джерело (.out/.log) після успішної архівації+SFTP, перш
# ніж видалити. 0 = точна попередня поведінка (видалення одразу, щойно
# безпечно). Той самий захисний Contains-патерн, що CompressedLogDays/
# CompressedLogDeletionEnabled вище — старі site-config без ключа
# зберігають поточну (негайну) поведінку без винятків.
$RAW_SOURCE_GRACE_DAYS = if ($MaintenanceConfig.Retention -is [System.Collections.IDictionary] -and
    $MaintenanceConfig.Retention.Contains("RawSourceGraceDays") -and
    $null -ne $MaintenanceConfig.Retention.RawSourceGraceDays) {
    [math]::Max(0, [int]$MaintenanceConfig.Retention.RawSourceGraceDays)
} else {
    0
}
$MIN_FREE_SPACE = [double]$MaintenanceConfig.Limits.MinimumFreeSpaceGB
$FREE_SPACE_EXCLUDED_DRIVES = @()
$invalidExcludedDrives = @()
$configuredExcludedDrives = if (
    $MaintenanceConfig.Limits -is [System.Collections.IDictionary] -and
    $MaintenanceConfig.Limits.Contains("ExcludedDrives")
) {
    @($MaintenanceConfig.Limits.ExcludedDrives)
} else {
    @()
}
foreach ($configuredDrive in $configuredExcludedDrives) {
    $normalizedDrive = ([string]$configuredDrive).Trim().TrimEnd('\').ToUpperInvariant()
    if ($normalizedDrive -match '^[A-Z]$') {
        $normalizedDrive += ":"
    }
    if ($normalizedDrive -notmatch '^[A-Z]:$') {
        $invalidExcludedDrives += [string]$configuredDrive
        continue
    }
    if ($FREE_SPACE_EXCLUDED_DRIVES -notcontains $normalizedDrive) {
        $FREE_SPACE_EXCLUDED_DRIVES += $normalizedDrive
    }
}
$MAX_MD_FILE_SIZE = [double]$MaintenanceConfig.Limits.MaximumMdFileSizeGB * 1GB
$MD_FILE_SIZE_EXCLUSIONS = @($MaintenanceConfig.Limits.MdFileSizeExclusions | ForEach-Object { ([string]$_).Trim() } | Where-Object { $_ })
$ShutdownTimeout = [int]$MaintenanceConfig.Automation.ShutdownTimeoutSeconds
$NotificationProvider = ([string]$bravoSettings.NotificationProvider).ToLowerInvariant()
if ([string]::IsNullOrWhiteSpace($NotificationProvider)) {
    # Старі конфігурації без вибору каналу використовують Discord.
    $NotificationProvider = "discord"
}

$configuredNotificationMode = [string]$bravoSettings.NotificationMode
if ([string]::IsNullOrWhiteSpace($configuredNotificationMode)) {
    # Сумісність зі старим BRAVO.config.
    $configuredNotificationMode = [string]$bravoSettings.SlackMode
}
if ([string]::IsNullOrWhiteSpace($configuredNotificationMode) -and $MaintenanceConfig.Slack) {
    # Сумісність зі старим BRAVO.config.
    $configuredNotificationMode = [string]$MaintenanceConfig.Slack.Mode
}
# Явно $script: — до обгортання в Invoke-BRAVOMaintenance сирий і
# ефективний режим були однією script-змінною: присвоєння
# $script:SlackMode нижче перезаписувало сирий $SlackMode, і валідація
# конфігурації нижче (-notin none/errors_only/all) читала вже ЕФЕКТИВНИЙ
# режим. Некваліфіковане присвоєння всередині функції створило б окрему
# локальну змінну з СИРИМ значенням і змінило б цю поведінку.
$script:SlackMode = $configuredNotificationMode.ToLowerInvariant()

# -EnableAllSlack/-DisableAllSlack обчислюється ТУТ, одразу після
# сирого конфігураційного значення, а не лише пізніше перед основною
# роботою: нижчий preflight (резолв route->webhook URL і валідація, що
# кожен REACHABLE маршрут дійсно налаштований) мусить бачити ЕФЕКТИВНИЙ
# режим. Раніше preflight резолвив/валідував лише той набір маршрутів,
# що досяжний за СИРИМ $SlackMode, а рантайм-споживачі (Send-SlackAlert,
# Send-FinalReport) вже читали
# $script:SlackMode ПІСЛЯ override — при NotificationMode=none/
# errors_only + -EnableAllSlack це лишало $script:NotificationWebhookUrls
# недорезолвленим для нового ефективного маршруту: кожен наступний send
# мовчки провалювався на відсутньому URL (Mandatory-параметр отримував
# $null), а сам прапорець ставав no-op. Єдине джерело істини для
# ЕФЕКТИВНОГО режиму — тут; банер-повідомлення нижче (де раніше й
# відбувалось саме це присвоєння) лише друкує вже обчислене значення.
$script:SlackMode = if ($DisableAllSlack) {
    "none"
} elseif ($EnableAllSlack) {
    "all"
} else {
    $SlackMode
}

$NotificationRequestTimeoutSeconds = if ($null -ne $bravoSettings.NotificationRequestTimeoutSeconds) {
    [math]::Max(1, [int]$bravoSettings.NotificationRequestTimeoutSeconds)
} else {
    30
}
$NotificationProviderDisplayName = if ($NotificationProvider -eq "discord") { "Discord" } else { "Slack" }

# Банер режиму повідомлень. Саме присвоєння $script:SlackMode уже
# зроблено вище (одразу після обчислення сирого $SlackMode) — preflight-
# резолв webhook-URL і його валідація мають бачити ефективний режим до
# цього моменту, тому логіка -DisableAllSlack/-EnableAllSlack там не
# дублюється, лише перевіряється тут для друку того самого банера.
if ($DisableAllSlack) {
    Write-Host "Повідомлення: ВИМКНЕНО (none)" -ForegroundColor Yellow
} elseif ($EnableAllSlack) {
    Write-Host "Повідомлення через ${NotificationProviderDisplayName}: УСІ ПОВІДОМЛЕННЯ (all)" -ForegroundColor Green
}

# Маршрутизація (GENERAL/ALERTS) і резолв webhook — виключно через
# централізований API BRAVO.Notifications; Maintenance сам канал не
# обирає. Гейт — ЕФЕКТИВНИЙ $script:SlackMode (уже враховує
# -DisableAllSlack/-EnableAllSlack, обчислений вище): резолвити routes
# за сирим $SlackMode тут було б помилкою — рантайм-споживачі нижче
# читають саме $script:SlackMode.
$script:NotificationWebhookUrls = @{}
$NotificationCredentialError = $null
if ($script:SlackMode -ne "none") {
    try {
        if ($null -eq $credentialSettings -or
            $null -eq (Get-Command -Name Initialize-BRAVOCredentialManager -ErrorAction SilentlyContinue)) {
            throw "вбудований Credential Manager недоступний"
        }
        $reachableNotificationRoutes = @("alerts")
        if ($script:SlackMode -eq "all") {
            $reachableNotificationRoutes += "general"
        }
        foreach ($reachableRoute in $reachableNotificationRoutes) {
            try {
                $script:NotificationWebhookUrls[$reachableRoute] = Resolve-BRAVONotificationEndpoint `
                    -Provider $NotificationProvider `
                    -Route $reachableRoute `
                    -CredentialTargets $credentialSettings.Targets
            } catch {
                if (-not $NotificationCredentialError) {
                    $NotificationCredentialError = Protect-BRAVOLogSecret -Text $_.Exception.Message
                }
            }
        }
    } catch {
        $NotificationCredentialError = Protect-BRAVOLogSecret -Text $_.Exception.Message
    }
}

$script:ArchivePassword = $null
$ArchiveCredentialError = $null
try {
    if ($null -eq $credentialSettings -or
        $null -eq (Get-Command -Name Initialize-BRAVOCredentialManager -ErrorAction SilentlyContinue)) {
        throw "вбудований Credential Manager недоступний"
    }
    $archiveCredentialTarget = Get-BRAVOCredentialTargetName -CredentialSettings $credentialSettings -Key 'ArchivePassword'
    $script:ArchivePassword = Get-BRAVOCredentialSecret -Target $archiveCredentialTarget
    if ([string]::IsNullOrWhiteSpace($script:ArchivePassword)) {
        throw "запис Credential Manager '$archiveCredentialTarget' не знайдено або він порожній для $([Security.Principal.WindowsIdentity]::GetCurrent().Name)"
    }
    if ($script:ArchivePassword.IndexOfAny([char[]]"`r`n") -ge 0) {
        throw "пароль архівів не може містити символи нового рядка"
    }
} catch {
    $ArchiveCredentialError = Protect-BRAVOLogSecret -Text $_.Exception.Message
}

# F4/#481: джерело секретів для єдиного egress-шару маскування
# (Protect-BRAVOEgressText). Реєструється одразу після появи
# $credentialSettings і ДО будь-якого сповіщення; викликається на кожну
# подію без кешу, тож значення, прочитані пізніше, теж маскуються.
Register-BRAVOEgressSecretSource -Resolver { (Get-BRAVOLogMaskSecretSet -CredentialSettings (Get-Variable -Name credentialSettings -ValueOnly -ErrorAction SilentlyContinue)).Secrets }

$RangeIdMonitoringEnabled = [System.Convert]::ToBoolean($MaintenanceConfig.RangeIdMonitoring.Enabled)
$RangeIdLogPath = if ($RangeIdMonitoringEnabled) {
    Get-BRAVOSystemRangeIdLogPath
} else {
    $null
}
$RangeIdThresholdPercent = [double]$MaintenanceConfig.RangeIdMonitoring.ThresholdPercent
$RangeIdCheckDelaySeconds = [int]$MaintenanceConfig.RangeIdMonitoring.CheckDelaySeconds
$arcCommonParams = @($MaintenanceConfig.Archiver.Parameters | ForEach-Object { [string]$_ })
$NativeCommandTimeoutSeconds = if (
    $null -ne $MaintenanceConfig.Archiver.CommandTimeoutSeconds
) {
    [math]::Max(1, [int]$MaintenanceConfig.Archiver.CommandTimeoutSeconds)
} else {
    14400
}
$SevenZipIntegrityTestTimeoutSeconds = if (
    $null -ne $MaintenanceConfig.Archiver.IntegrityTestTimeoutSeconds
) {
    [math]::Max(0, [int]$MaintenanceConfig.Archiver.IntegrityTestTimeoutSeconds)
} else {
    43200
}
$archivePasswordPresentInConfig = @($arcCommonParams | Where-Object { $_ -match '(?i)^-p' }).Count -gt 0
if (-not [string]::IsNullOrWhiteSpace($script:ArchivePassword)) {
    # -p без значення: пароль буде передано 7-Zip через stdin.
    $arcCommonParams += "-p"
}
# Параметри 7-Zip для накопичувального добового Trace-архіву (модель
# 5.2.0): базові Archiver.Parameters (включно з успадкованим bare -p) без
#   'a'    — команда додається явно першою;
#   '-r'   — рекурсія небезпечна для точкових додавань (7-Zip трактує
#            імена як патерни і підтягнув би однойменні файли з підкаталогів);
#   '-aoa' — overwrite-режим суперечить immutable-контракту entries;
#   '-mhe' — шифрований заголовок вимагає ДРУГОГО вводу пароля при
#            додаванні в існуючий архів, і 7-Zip читає його не з
#            redirected stdin надійно (див. Update-BRAVOTraceDailyArchive).
$traceArchiveAddParams = @('a') + @($arcCommonParams | Where-Object {
    $_ -ne 'a' -and $_ -ne '-r' -and $_ -ne '-aoa' -and $_ -notmatch '^(?i)-mhe'
})
# Модель logs/: нові добові архіви йдуть у logs/trace та logs/exchangapi;
# legacy-каталог trace лишається лише джерелом одноразової автоміграції.
$traceSftpRemoteDirectory = [string]$sftpDirectories.TraceLogs
$traceLegacySftpRemoteDirectory = [string]$sftpDirectories.Trace
$exchangeApiSftpRemoteDirectory = [string]$sftpDirectories.ExchangeApiLogs
$MoveRetryCount = if ($MaintenanceConfig.FileOperations -and
    $null -ne $MaintenanceConfig.FileOperations.MoveRetryCount) {
    [math]::Max(1, [int]$MaintenanceConfig.FileOperations.MoveRetryCount)
} else {
    3
}
$MoveRetryDelaySeconds = if ($MaintenanceConfig.FileOperations -and
    $null -ne $MaintenanceConfig.FileOperations.MoveRetryDelaySeconds) {
    [math]::Max(0, [int]$MaintenanceConfig.FileOperations.MoveRetryDelaySeconds)
} else {
    5
}
$script:LogLevel = ([string]$MaintenanceConfig.Logging.Level).ToUpperInvariant()

if (-not $PSBoundParameters.ContainsKey('AutoShutdown')) {
    $AutoShutdown = [string]$MaintenanceConfig.Automation.AutoShutdown
}
if (-not $PSBoundParameters.ContainsKey('ArchiveAfterMaintenance')) {
    $ArchiveAfterMaintenance = [string]$MaintenanceConfig.Automation.ArchiveAfterMaintenance
}

# Вікно може перетинати північ, тому це не звичайне порівняння діапазону:
# для 21:00->03:00 дозволені і 23:30, і 01:15, але не 12:00. Рівні межі
# трактуються як цілодобове вікно (обмеження фактично вимкнене).
function Test-BRAVORestoreTimeWindow {
    param(
        [Parameter(Mandatory = $true)][datetime]$Now,
        [Parameter(Mandatory = $true)][TimeSpan]$WindowStart,
        [Parameter(Mandatory = $true)][TimeSpan]$WindowEnd
    )

    if ($WindowStart -eq $WindowEnd) { return $true }
    $nowSpan = $Now.TimeOfDay
    if ($WindowStart -lt $WindowEnd) {
        return ($nowSpan -ge $WindowStart -and $nowSpan -lt $WindowEnd)
    }
    return ($nowSpan -ge $WindowStart -or $nowSpan -lt $WindowEnd)
}

# TOCTOU-бар'єр: $shouldRestore/$restoreWindowOpen обчислюються один раз, до
# Enter-BRAVOMaintenanceOperationLock (очікування до OperationLockWaitMinutes,
# типово 360 хв), зупинки служб і архівації моделі перед реставрацією. За цей
# час вікно могло закритися — стара перевірка НЕ є остаточним дозволом на
# деструктивний bravocmd.exe. Тому це окрема, injectable-за-часом функція:
# викликається ЗАНОВО безпосередньо перед входом у restore sequence і ще раз
# безпосередньо перед самим bravocmd.exe (два незалежних бар'єри, той самий
# критерій). -ForceRestore жодним із них не обмежується — свідома дія
# оператора. $NowProvider — єдина точка ін'єкції часу для self-test (не
# підміняє глобальний Get-Date).
function Test-BRAVORestoreExecutionStillAllowed {
    param(
        [Parameter(Mandatory = $true)][TimeSpan]$WindowStart,
        [Parameter(Mandatory = $true)][TimeSpan]$WindowEnd,
        [bool]$ForceRestore,
        [scriptblock]$NowProvider = { Get-Date }
    )
    if ($ForceRestore) { return $true }
    $now = & $NowProvider
    return Test-BRAVORestoreTimeWindow -Now $now -WindowStart $WindowStart -WindowEnd $WindowEnd
}

# Рішення про реставрацію моделі цього прогону (#321). Чиста функція — щоб
# self-test перевіряв рішення на значеннях, а не regex-ом по тексту.
#
# Нормальна гілка: реставрація можлива лише при ввімкненому компоненті BRAVO
# (служба встановлена й не Disabled); -ForceRestore вікном і квотою не
# обмежується, автоматична — лише у вікні (або boot-recovery профілю
# робочого часу).
#
# Виняток (#321): -ForceRestore + служба BRAVO має тип запуску Disabled
# (ручна дія на хості; toolkit сам службу в Disabled не переводить) —
# оператор свідомо просить реставрацію, а служба вже зупинена, тож
# реставрація ВИКОНУЄТЬСЯ (RestoreOnDisabledBravo). Тип запуску не
# змінюється, службу після реставрації не стартуємо. Звичайний
# (не примусовий) Maintenance + Disabled поводиться як раніше — без
# реставрації. Не встановлена служба (не Disabled) винятком не є.
function Get-BRAVOMaintenanceRestoreDecision {
    param(
        [bool]$BravoMaintenanceEnabled,
        [bool]$BravoServiceDisabled,
        [bool]$ForceRestore,
        [bool]$automaticRestoreDue,
        [bool]$restoreWindowOpen,
        [bool]$bootRestoreIgnoresWindow,
        # #438: після N поспіль відкотів на тому самому наборі файлів
        # (Issue #438 — реставрація інакше повторюється щоночі без ліміту).
        # Той самий принцип, що тижнева квота: -ForceRestore НЕ обмежується
        # (окремий диз'юнкт нижче) — свідома дія оператора завжди проходить.
        [bool]$automaticRestoreRetryBlocked
    )
    $shouldRestore = $BravoMaintenanceEnabled -and ($ForceRestore -or ($automaticRestoreDue -and -not $automaticRestoreRetryBlocked -and ($restoreWindowOpen -or $bootRestoreIgnoresWindow)))
    $restoreOnDisabledBravo = [bool]($ForceRestore -and $BravoServiceDisabled -and -not $BravoMaintenanceEnabled)
    return [pscustomobject]@{
        ShouldRestore = [bool]($shouldRestore -or $restoreOnDisabledBravo)
        RestoreOnDisabledBravo = $restoreOnDisabledBravo
    }
}

# Знімок рішення про реставрацію (#476). Чиста функція: читає лише ФАЙЛИ
# (restore state, два маркери), нічого не логує й не пише. Усі похідні від
# часу значення (день/час/вікно/boot-профіль) передаються ЗАМОРОЖЕНИМИ з
# початку прогону, тож два знімки одного прогону відрізняються лише тим, що
# за цей час змінили інші прогони у файлах. Той самий код рахує знімок ДО
# lock (PreLock — джерело рішення прогону), ПІСЛЯ lock (PostLock — єдине
# авторитетне джерело перед 'Pending' і зупинкою клієнтів) та безпосередньо
# перед bravocmd.exe (PreDestructive). Тіло — рівно та логіка, що раніше
# стояла в Main; імена локальних змінних збережено навмисно.
function Get-BRAVOMaintenanceRestoreDecisionSnapshot {
    param(
        [Parameter(Mandatory = $true)][ValidateSet('PreLock', 'PostLock', 'PreDestructive')][string]$Purpose,
        [Parameter(Mandatory = $true)][datetime]$ScheduledOccurrence,
        [Parameter(Mandatory = $true)][string]$ScheduledMarkerFile,
        [Parameter(Mandatory = $true)][string]$TodayMarkerFile,
        [bool]$IsRestoreDay,
        [bool]$IsAfterRestoreTime,
        [bool]$RestoreWindowOpen,
        [bool]$BootRestoreIgnoresWindow,
        [bool]$ForceRestore,
        [bool]$BravoMaintenanceEnabled,
        [bool]$BravoServiceDisabled,
        [int]$Limit = 2
    )
    # Імена параметрів збігаються з локальними іменами тіла (PowerShell не
    # розрізняє регістр): $scheduledOccurrence, $restoreWindowOpen,
    # $bootRestoreIgnoresWindow, $ForceRestore читаються прямо з параметрів.
    $RestoreRollbackRetryLimit = $Limit
    # #438 (P2-2): пошкоджений (існує, але не читається) restore state — НЕ
    # "стану немає": лічильник невідомий, автоматична реставрація блокується.
    $restoreStateReadResult = Get-BRAVORestoreStateReadResult
    $restoreState = $restoreStateReadResult.State
    $restoreStateCorrupt = ($restoreStateReadResult.Status -ceq 'Corrupt')
    $todayMarkerPresent = (Test-Path -LiteralPath $TodayMarkerFile)
    $scheduledSucceeded = (Test-Path -LiteralPath $ScheduledMarkerFile) -or (
        $null -ne $restoreState -and
        # #438 (P3-4): StrictMode-безпечне читання — стан, записаний вручну
        # оператором, може не мати Status/ScheduledOccurrence (BRAVO сам пише їх
        # завжди, при невдалому -ForceRestore — порожніми).
        $null -ne $restoreState.PSObject.Properties['Status'] -and
        $null -ne $restoreState.PSObject.Properties['ScheduledOccurrence'] -and
        [string]$restoreState.Status -eq 'Succeeded' -and
        [string]$restoreState.ScheduledOccurrence -eq $scheduledOccurrence.ToString('o')
    )
    $missedRestore = -not $scheduledSucceeded
    $scheduledRestoreDue = $IsRestoreDay -and $IsAfterRestoreTime -and -not $todayMarkerPresent
    $missedRestoreDue = $missedRestore
    # Тижнева квота: АВТОМАТИЧНА реставрація виконується не частіше разу на
    # тиждень, і успішна ПРИМУСОВА зараховується в цей самий тиждень. Успішний
    # -ForceRestore записує слот, який він покриває (наступний плановий);
    # квота вважається спожитою для поточного слоту, якщо він <= покритого
    # (Test-BRAVORestoreWeeklyQuotaConsumed): це закриває і «пропущений»
    # МИНУЛИЙ слот (строга рівність тут давала подвійну реставрацію в один
    # вечір — інцидент 2026-08-26), і сам покритий; наступний слот (+7 днів)
    # строго більший — квота знімається вчасно, без арифметики
    # "різниця < 7 діб" з її межовою помилкою.
    #
    # Гейт стоїть саме на $automaticRestoreDue, а не всередині
    # $scheduledSucceeded: $scheduledRestoreDue рахується від СЬОГОДНІШНЬОГО
    # маркера, а не від персистованого стану, тож обійшов би правило в сам
    # плановий день.
    #
    # -ForceRestore квотою НЕ обмежується (окремий диз'юнкт у $shouldRestore
    # нижче): свідома дія оператора може повторюватись будь-скільки разів.
    $forcedRestoreCoveredSlot = Get-BRAVORestoreForcedCoveredSlot -State $restoreState
    $weeklyRestoreQuotaConsumed = Test-BRAVORestoreWeeklyQuotaConsumed `
        -ForcedCoveredSlot $forcedRestoreCoveredSlot `
        -ScheduledOccurrence $scheduledOccurrence
    $automaticRestoreDue = ($scheduledRestoreDue -or $missedRestoreDue) -and -not $weeklyRestoreQuotaConsumed
    # #438: ліміт поспіль-відкотів на ТОМУ САМОМУ наборі критичних файлів.
    # Без цього "Rollback=SUCCESS, модель консистентна" (repair не вдався, але
    # цілісність доведено) ніколи не пише Status='Succeeded' — $missedRestoreDue
    # лишається true назавжди, і автоматичний шлях зупиняє служби й запускає
    # bravocmd r щоночі без кінця (реальний інцидент, Issue #438). Поріг і
    # fingerprint-логіка підтверджені власником (N=2); -ForceRestore не
    # обмежується (окремий диз'юнкт у Get-BRAVOMaintenanceRestoreDecision).
    $restoreRetryDecision = Get-BRAVORestoreRollbackRetryDecision -State $restoreState -Phase 'Evaluate' `
        -StateCorrupt $restoreStateCorrupt -Limit $RestoreRollbackRetryLimit
    # Явний прапорець "автоматична реставрація заблокована лімітом" (P2-1):
    # його читає і HoldServices-гейт (RecoverServices.ps1) — служби НЕ
    # утримуються заради заблокованої реставрації (модель не змінюється).
    $automaticRestoreRetryBlocked = [bool]$restoreRetryDecision.Blocked
    $restoreSkippedByWindow = $automaticRestoreDue -and -not $restoreWindowOpen -and -not $ForceRestore -and -not $bootRestoreIgnoresWindow
    # #438: той самий диз'юнкт, що $restoreSkippedByWindow, але для причини
    # "ліміт поспіль-відкотів", а не "поза вікном" — текст і severity у Main
    # свідомо РІЗНІ (це не штатна відкладена ситуація).
    $restoreSkippedByRetryBlock = $automaticRestoreDue -and $automaticRestoreRetryBlocked -and -not $ForceRestore
    $restoreRetryBlockedMessage = if ($automaticRestoreRetryBlocked) {
        Get-BRAVORestoreRetryBlockedMessage -Count $restoreRetryDecision.Count -Limit $RestoreRollbackRetryLimit `
            -StateCorrupt $restoreStateCorrupt -Signature (Get-BRAVORestoreRollbackSignature -State $restoreState)
    } else { '' }
    $restoreDecision = Get-BRAVOMaintenanceRestoreDecision `
        -BravoMaintenanceEnabled $BravoMaintenanceEnabled `
        -BravoServiceDisabled $BravoServiceDisabled `
        -ForceRestore $ForceRestore `
        -automaticRestoreDue ([bool]$automaticRestoreDue) `
        -restoreWindowOpen ([bool]$restoreWindowOpen) `
        -bootRestoreIgnoresWindow ([bool]$bootRestoreIgnoresWindow) `
        -automaticRestoreRetryBlocked ([bool]$automaticRestoreRetryBlocked)
    return [pscustomobject]@{
        Purpose = $Purpose
        ScheduledOccurrence = $scheduledOccurrence
        StateStatus = [string]$restoreStateReadResult.Status
        StateCorrupt = [bool]$restoreStateCorrupt
        StateError = [string]$restoreStateReadResult.Error
        State = $restoreState
        TodayMarkerPresent = [bool]$todayMarkerPresent
        ScheduledSucceeded = [bool]$scheduledSucceeded
        MissedRestoreDue = [bool]$missedRestoreDue
        ScheduledRestoreDue = [bool]$scheduledRestoreDue
        ForcedCoveredSlot = $forcedRestoreCoveredSlot
        WeeklyQuotaConsumed = [bool]$weeklyRestoreQuotaConsumed
        AutomaticRestoreDue = [bool]$automaticRestoreDue
        RetryDecision = $restoreRetryDecision
        AutomaticRestoreRetryBlocked = [bool]$automaticRestoreRetryBlocked
        RestoreSkippedByWindow = [bool]$restoreSkippedByWindow
        RestoreSkippedByRetryBlock = [bool]$restoreSkippedByRetryBlock
        RetryBlockedMessage = [string]$restoreRetryBlockedMessage
        Decision = $restoreDecision
        ShouldRestore = [bool]$restoreDecision.ShouldRestore
        RestoreOnDisabledBravo = [bool]$restoreDecision.RestoreOnDisabledBravo
    }
}

# Порівняння знімка ДО lock зі знімком після lock / перед bravocmd (#476).
# Чиста функція. Вето лише в бік ЗАБОРОНИ: було "реставрувати", стало "ні" —
# тоді інший прогін, поки цей очікував lock, уже виконав слот, спожив квоту,
# заблокував ліміт чи пошкодив стан. Перехід false -> true реставрацію НІКОЛИ
# не вмикає (рішення про старт приймає лише знімок до lock). -ForceRestore —
# свідома дія оператора, вето не стосується. Причина — за пріоритетом:
# StateCorrupt > RetryBlocked > SucceededByOtherRun > WeeklyQuotaConsumed >
# NoLongerDue (пошкоджений стан / вичерпаний ліміт не ховаються за INFO
# "слот виконано іншим прогоном").
function Get-BRAVOMaintenanceRestoreSnapshotVeto {
    param(
        [Parameter(Mandatory = $true)]$Before,
        [Parameter(Mandatory = $true)]$After,
        [bool]$ForceRestore
    )
    $veto = [bool]($Before.ShouldRestore -and -not $After.ShouldRestore -and -not $ForceRestore)
    if (-not $veto) {
        return [pscustomobject]@{ Veto = $false; Reason = 'None'; ShortReason = ''; Level = 'INFO'; Message = '' }
    }
    $slotText = ([datetime]$After.ScheduledOccurrence).ToString('yyyy-MM-dd HH:mm')
    if ($After.StateCorrupt) {
        $reason = 'StateCorrupt'
        $shortReason = 'restore state пошкоджено'
        $level = 'WARNING'
        $message = "Реставрацію скасовано після отримання lock. $($After.RetryBlockedMessage)"
    } elseif ($After.AutomaticRestoreRetryBlocked) {
        $reason = 'RetryBlocked'
        $shortReason = 'ліміт поспіль-невдалих спроб'
        $level = 'WARNING'
        $message = "Реставрацію скасовано після отримання lock. $($After.RetryBlockedMessage)"
    } elseif ($After.ScheduledSucceeded -or $After.TodayMarkerPresent) {
        $reason = 'SucceededByOtherRun'
        $shortReason = 'слот уже виконано іншим прогоном'
        $level = 'INFO'
        $message = "Реставрацію скасовано після отримання lock: слот $slotText уже виконано іншим прогоном, поки цей очікував lock (маркер / BRAVO_RESTORE_STATE.json Status=Succeeded). bravocmd.exe не викликається; решта обслуговування продовжується."
    } elseif ($After.WeeklyQuotaConsumed) {
        $reason = 'WeeklyQuotaConsumed'
        $shortReason = 'тижнева квота спожита примусовою'
        $level = 'INFO'
        $coveredText = if ($null -ne $After.ForcedCoveredSlot) { ([datetime]$After.ForcedCoveredSlot).ToString('yyyy-MM-dd HH:mm') } else { 'невідомо' }
        $message = "Реставрацію скасовано після отримання lock: тижневу квоту спожито примусовою реставрацією іншого прогону (покритий слот $coveredText); слот $slotText більше не потребує реставрації. bravocmd.exe не викликається; решта обслуговування продовжується."
    } else {
        $reason = 'NoLongerDue'
        $shortReason = 'слот більше не потребує реставрації'
        $level = 'INFO'
        $message = "Реставрацію скасовано після отримання lock: слот $slotText більше не потребує реставрації (стан змінився, поки цей прогін очікував lock). bravocmd.exe не викликається; решта обслуговування продовжується."
    }
    return [pscustomobject]@{ Veto = $true; Reason = $reason; ShortReason = $shortReason; Level = $level; Message = $message }
}

# Класифікація винятку у фазі реставрації (#477). Чиста функція. Виняток ПІСЛЯ
# запуску bravocmd.exe, коли цілісність моделі не встановлено, — це НЕ збій
# створення архіву (40): деструктив міг тривати чи завершитись, модель може бути
# напіввідновленою. Тоді (Unverified) код = 43 (RestoreFailed), прапорці
# архіву/цілісності повертаються до значень ДО сесії, спробу рахує облік
# (клас CLASS:EXCEPTION-AFTER-BRAVOCMD, якщо ще не пораховано). Інакше —
# попередня поведінка (код 40): RestoreArchiveFailed=true, інші прапорці не
# змінюються (повертається $null).
function Get-BRAVORestoreExceptionDisposition {
    param(
        [bool]$DestructiveStarted,
        [bool]$IntegrityEstablished,
        [bool]$AlreadyAccounted,
        [bool]$ArchiveFailedBefore,
        [bool]$IntegrityFailedBefore
    )
    $unverified = [bool]($DestructiveStarted -and -not $IntegrityEstablished)
    return [pscustomobject]@{
        Unverified = $unverified
        RestoreFailed = $unverified
        RestoreArchiveFailed = $(if ($unverified) { [bool]$ArchiveFailedBefore } else { $true })
        RestoreIntegrityFailed = $(if ($unverified) { [bool]$IntegrityFailedBefore } else { $null })
        AccountingFingerprint = $(if ($unverified -and -not $AlreadyAccounted) { 'CLASS:EXCEPTION-AFTER-BRAVOCMD' } else { $null })
    }
}

$parsedRestoreTime = [TimeSpan]::Zero
$parsedRestoreWindowStart = [TimeSpan]::Zero
$parsedRestoreWindowEnd = [TimeSpan]::Zero
if ([string]::IsNullOrWhiteSpace($script:ObjectName) -or
    [string]::IsNullOrWhiteSpace($ArchivePrefix) -or
    [string]::IsNullOrWhiteSpace($BravoServiceName) -or
    ($BravoWebComponentEnabled -and [string]::IsNullOrWhiteSpace($BRAVO_WEB_DIR)) -or
    ($BravoWebComponentEnabled -and $BravoWebServiceCandidates.Count -eq 0) -or
    $RestoreDay -notin 1..7 -or
    -not [TimeSpan]::TryParse($RestoreTime, [ref]$parsedRestoreTime) -or
    -not [TimeSpan]::TryParse($RestoreWindowStart, [ref]$parsedRestoreWindowStart) -or
    -not [TimeSpan]::TryParse($RestoreWindowEnd, [ref]$parsedRestoreWindowEnd) -or
    $ARCHIVE_RETENTION_DAYS -lt 0 -or
    $LOG_RETENTION_DAYS -lt 0 -or
    $RESTORE_ARCHIVES_KEEP_COUNT -lt 0 -or
    $MIN_FREE_SPACE -lt 0 -or
    $MAX_MD_FILE_SIZE -le 0 -or
    $ShutdownTimeout -lt 0 -or
    $RangeIdThresholdPercent -lt 0 -or
    $RangeIdThresholdPercent -gt 100 -or
    $RangeIdCheckDelaySeconds -lt 0 -or
    $NotificationProvider -notin @("slack", "discord") -or
    $SlackMode -notin @("none", "errors_only", "all") -or
    $script:LogLevel -notin @("DEBUG", "INFO", "WARNING", "ERROR", "SUCCESS") -or
    $arcCommonParams.Count -eq 0) {
    Write-Host "ПОМИЛКА: BRAVO.config містить некоректні значення" -ForegroundColor Red
    Complete-BRAVOMaintenanceEarlyExit -ExitCode 30 -Reason 'InvalidConfigValues'
}

if ($invalidExcludedDrives.Count -gt 0) {
    Write-Host "ПОМИЛКА: Некоректні значення Limits.ExcludedDrives: $($invalidExcludedDrives -join ', ')" -ForegroundColor Red
    Complete-BRAVOMaintenanceEarlyExit -ExitCode 30 -Reason 'InvalidExcludedDrives'
}

if ($RangeIdMonitoringEnabled -and [string]::IsNullOrWhiteSpace($RangeIdLogPath)) {
    Write-Host "ПОМИЛКА: Не вдалося визначити системний шлях до файлу контролю діапазонів ID" -ForegroundColor Red
    Complete-BRAVOMaintenanceEarlyExit -ExitCode 30 -Reason 'RangeIdLogPathUndefined'
}

if ($archivePasswordPresentInConfig) {
    Write-Host "ПОМИЛКА: Видаліть параметр -p<пароль> із Maintenance.Archiver.Parameters у BRAVO.config. Пароль має зберігатися лише у Credential Manager." -ForegroundColor Red
    Complete-BRAVOMaintenanceEarlyExit -ExitCode 30 -Reason 'ArchivePasswordInConfig'
}

if ([string]::IsNullOrWhiteSpace($script:ArchivePassword)) {
    $archiveCredentialDetails = if ($ArchiveCredentialError) { ": $ArchiveCredentialError" } else { "" }
    Write-Host "ПОМИЛКА: Не знайдено пароль архівів 7-Zip у Credential Manager$archiveCredentialDetails" -ForegroundColor Red
    Complete-BRAVOMaintenanceEarlyExit -ExitCode 31 -Reason 'ArchivePasswordMissing'
}

if ($script:SlackMode -ne "none") {
    # Перевіряються ті routes, що реально досяжні за ЕФЕКТИВНОГО
    # $script:SlackMode (уже враховує -DisableAllSlack/-EnableAllSlack) —
    # інакше ця перевірка мовчки пропускала б відсутній webhook саме
    # тоді, коли оператор явно попросив увімкнути повідомлення.
    $requiredNotificationRoutes = @("alerts")
    if ($script:SlackMode -eq "all") {
        $requiredNotificationRoutes += "general"
    }
    $notificationConfigurationValid = $true
    foreach ($requiredRoute in $requiredNotificationRoutes) {
        $requiredRouteUrl = [string]$script:NotificationWebhookUrls[$requiredRoute]
        if ([string]::IsNullOrWhiteSpace($requiredRouteUrl) -or -not $requiredRouteUrl.StartsWith("https://")) {
            $notificationConfigurationValid = $false
        }
    }
    if (-not $notificationConfigurationValid) {
        $credentialDetails = if ($NotificationCredentialError) { ": $NotificationCredentialError" } else { "" }
        if ($RecoverServices) {
            # #314: підняти впалу службу важливіше за сповіщення про це.
            # Профіль працює і без webhook; налаштований канал (наприклад,
            # ALERTS без GENERAL) далі отримує сповіщення. Кожна недоставка —
            # ERROR у журналі прогону, а коли lock тримає BRAVO_ARCHIV —
            # WARNING у RECOVER_PAUSE.log
            # (Send-BRAVOMaintenanceServiceRecoveryNotification).
            Write-Host "УВАГА: Для каналу $NotificationProviderDisplayName не знайдено коректний HTTPS webhook у Credential Manager$credentialDetails. Відновлення служб триває; сповіщення в канал без webhook не надсилаються." -ForegroundColor Yellow
        } else {
            Write-Host "ПОМИЛКА: Для каналу $NotificationProviderDisplayName не знайдено коректний HTTPS webhook у Credential Manager$credentialDetails" -ForegroundColor Red
            Complete-BRAVOMaintenanceEarlyExit -ExitCode 31 -Reason 'NotificationWebhookMissing'
        }
    }
}

# #297: самовідновлення після аварійного виходу попереднього прогону.
# Якщо попередній Maintenance/Recovery загинув у вікні тимчасового
# утримання служб (start type = Disabled, див. Suspend-BRAVOServiceAutostart),
# початкові типи запуску лежать у ownership-маркері. Це МУСИТЬ статися ДО
# будь-якого читання start type нижче: інакше тимчасово Disabled служба
# була б прийнята за «вимкнену оператором» і лишилась би вимкненою назавжди.
# Крок не кидає виняток; результат логується пізніше (Write-Log ще не
# визначено), а тут — одразу в консоль.
$script:startModeRepairResult = $null
$startModeRepairAllowedNames = @()
try {
    $startModeRepairAllowedNames = @($BravoServiceName, $ExchangAPIServiceName)
    foreach ($startModeRepairWebCandidate in $BravoWebServiceCandidates) {
        $startModeRepairAllowedNames += [string]$startModeRepairWebCandidate
        $startModeRepairWebService = Get-Service -DisplayName ([string]$startModeRepairWebCandidate) -ErrorAction SilentlyContinue |
            Select-Object -First 1
        if ($null -ne $startModeRepairWebService) { $startModeRepairAllowedNames += [string]$startModeRepairWebService.Name }
    }
    $script:startModeRepairResult = Repair-BRAVOOrphanedServiceStartTypes `
        -AllowedServiceNames @($startModeRepairAllowedNames | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
} catch {
    $script:startModeRepairResult = [pscustomobject]@{
        Status = 'RepairFailed'; Owner = $null; Snapshot = @(); Restored = @(); Foreign = @()
        Failed = @("виняток: $($_.Exception.Message)")
    }
}
if ($script:startModeRepairResult.Status -in @('Repaired', 'RepairFailed', 'HeldSuppressed')) {
    Write-Host " УВАГА (#297): виявлено слід аварійно перерваного утримання служб — стан: $($script:startModeRepairResult.Status); відновлено: $(@($script:startModeRepairResult.Restored) -join ', '); помилки: $(@($script:startModeRepairResult.Failed) -join '; ')" -ForegroundColor Yellow
}

# Автоматичне визначення служби Apache для BRAVO Web.
# Спочатку шукаємо службу за шляхом до httpd.exe, потім за відомими варіантами імен.
$BravoWebServiceName = $null
$BravoWebServiceDisplayName = $null
$BravoWebServiceMatchCount = 0
$ApacheServiceInfo = $null
$ApacheService = $null
$ExpectedApacheExecutable = if ($BravoWebComponentEnabled) {
    Join-Path $BRAVO_WEB_DIR "apache\bin\httpd.exe"
} else {
    $null
}
$WindowsServices = if ($BravoWebComponentEnabled) {
    try {
        @(Get-BRAVOServiceInventory)
    } catch {
        @()
    }
} else {
    @()
}

$ApacheServiceMatches = @($WindowsServices | Where-Object {
    $pathName = [Environment]::ExpandEnvironmentVariables([string]$_.PathName).Trim()
    if ($pathName -match '^\s*"([^"]+)"') {
        $serviceExecutable = $matches[1]
    } elseif ($pathName -match '^\s*([^\s]+)') {
        $serviceExecutable = $matches[1]
    } else {
        $serviceExecutable = $null
    }

    $serviceExecutable -and ($serviceExecutable -ieq $ExpectedApacheExecutable)
})

if ($ApacheServiceMatches.Count -gt 0) {
    $BravoWebServiceMatchCount = $ApacheServiceMatches.Count

    # Якщо залишилися дублікати реєстрації, керуємо тією службою, яка фактично працює.
    $ApacheServiceInfo = $ApacheServiceMatches | Where-Object {
        $_.State -eq 'Running'
    } | Select-Object -First 1

    if (-not $ApacheServiceInfo) {
        foreach ($candidate in $BravoWebServiceCandidates) {
            $ApacheServiceInfo = $ApacheServiceMatches | Where-Object {
                $_.Name -ieq $candidate -or $_.DisplayName -ieq $candidate
            } | Select-Object -First 1

            if ($ApacheServiceInfo) { break }
        }
    }

    if (-not $ApacheServiceInfo) {
        $ApacheServiceInfo = $ApacheServiceMatches | Select-Object -First 1
    }
}

if (-not $ApacheServiceInfo) {
    foreach ($candidate in $BravoWebServiceCandidates) {
        $ApacheServiceInfo = $WindowsServices | Where-Object {
            $_.Name -ieq $candidate -or $_.DisplayName -ieq $candidate
        } | Select-Object -First 1

        if ($ApacheServiceInfo) { break }
    }
}

if ($ApacheServiceInfo) {
    $BravoWebServiceName = $ApacheServiceInfo.Name
    $BravoWebServiceDisplayName = $ApacheServiceInfo.DisplayName
    $ApacheService = Get-Service -Name $BravoWebServiceName -ErrorAction SilentlyContinue
}

if ($BravoWebComponentEnabled -and -not $ApacheService) {
    # Резервний пошук, якщо CIM недоступний.
    $InstalledServices = @(Get-Service -ErrorAction SilentlyContinue)
    foreach ($candidate in $BravoWebServiceCandidates) {
        $ApacheService = $InstalledServices | Where-Object {
            $_.Name -ieq $candidate -or $_.DisplayName -ieq $candidate
        } | Select-Object -First 1

        if ($ApacheService) {
            $BravoWebServiceName = $ApacheService.Name
            $BravoWebServiceDisplayName = $ApacheService.DisplayName
            break
        }
    }
}

function Get-BRAVOMaintenanceUnrestorableServiceNames {
    # #349: служба, яку буде зупинено, але яка НЕ потрапила у знімок типів
    # запуску й не Disabled (нечитаний/Other/відсутній start type), не може
    # бути утримана від автостарту й повернена — вона могла б перезапуститись
    # посеред реставрації. Служба, що вже Disabled (рішення оператора),
    # легітимно лишається поза знімком. Той самий інваріант, що в DataRestore (#345).
    param(
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][string[]]$ManagedNames,
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][object[]]$Snapshot
    )

    $unrestorable = @()
    foreach ($managedName in @($ManagedNames | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -Unique)) {
        if (@($Snapshot | Where-Object { [string]$_.Name -ieq $managedName }).Count -gt 0) { continue }
        $currentMode = $null
        try { $currentMode = Get-BRAVOServiceRegistryStartMode -ServiceName $managedName } catch { $currentMode = $null }
        if ($null -ne $currentMode -and [string]$currentMode -eq 'Disabled') { continue }
        $modeText = if ($null -eq $currentMode) { 'не прочитано' } else { [string]$currentMode }
        $unrestorable += ('{0} (тип запуску: {1})' -f $managedName, $modeText)
    }
    return @($unrestorable)
}

function Test-BRAVOServiceDisabledBySystem {
    # StartType відсутній у ServiceController на .NET < 4.6.1 (#319), тож
    # читається лише через Get-BRAVOServiceStartMode (під StrictMode 2.0
    # пряме звернення кинуло б виняток ще до рішення про керування службою).
    # CIM StartMode уже отриманий викликачем — другий WMI-запит не потрібен.
    param($Service, [string]$CimStartMode)

    if ($CimStartMode -ieq "Disabled") { return $true }
    $startModeResult = Get-BRAVOServiceStartMode -Service $Service -NoWmiQuery
    return ($startModeResult.StartMode -eq "Disabled")
}

$ApacheServiceExists = ($null -ne $ApacheService)
$BravoWebServiceDisabledBySystem = $false
if ($ApacheServiceExists) {
    $cimStartMode = if ($ApacheServiceInfo) { [string]$ApacheServiceInfo.StartMode } else { "" }
    $BravoWebServiceDisabledBySystem = Test-BRAVOServiceDisabledBySystem `
        -Service $ApacheService `
        -CimStartMode $cimStartMode
}
function Get-BRAVOBravoWebComponentPlan {
    [CmdletBinding()]
    param(
        [bool]$ComponentEnabled,
        [bool]$ServiceExists,
        [bool]$ServiceDisabled,
        [int]$ServiceMatchCount
    )

    $manageInstalledService = $ComponentEnabled -and $ServiceExists -and -not $ServiceDisabled
    return [pscustomobject]@{
        SilentlySkipped = $ComponentEnabled -and -not $ServiceExists
        ManageService = $manageInstalledService
        WarnDuplicateService = $ServiceExists -and $ServiceMatchCount -gt 1
        WarningCountDelta = 0
        # Legacy web data is part of the optional component: it is handled
        # only when BRAVO Web is enabled and an installed service identifies
        # the component. A disabled installed service still keeps its data.
        IncludeLegacyWebData = $ComponentEnabled -and $ServiceExists
    }
}

function Get-BRAVOOptionalServiceComponentPlan {
    [CmdletBinding()]
    param(
        [bool]$ServiceExists,
        [bool]$ServiceDisabled
    )

    return [pscustomobject]@{
        SilentlySkipped = -not $ServiceExists
        ManageService = $ServiceExists -and -not $ServiceDisabled
        IncludeLegacyData = $ServiceExists
    }
}

$bravoWebComponentPlan = Get-BRAVOBravoWebComponentPlan `
    -ComponentEnabled $BravoWebComponentEnabled `
    -ServiceExists $ApacheServiceExists `
    -ServiceDisabled $BravoWebServiceDisabledBySystem `
    -ServiceMatchCount $BravoWebServiceMatchCount
$BravoWebMaintenanceEnabled = [bool]$bravoWebComponentPlan.ManageService
$BravoWebLegacyDataEnabled = [bool]$bravoWebComponentPlan.IncludeLegacyWebData

# Стан основних служб визначається до будь-яких дій з їх компонентами.
# Відсутня або системно відключена служба повністю вимикає свій компонент.
function Get-ConfiguredServiceState {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Name
    )

    $service = Get-Service -Name $Name -ErrorAction SilentlyContinue
    $serviceInfo = $null
    $startMode = ""

    if ($service) {
        try {
            $escapedName = $Name.Replace("'", "''")
            $serviceInfo = Get-BRAVOWmiInstance `
                -ClassName Win32_Service `
                -Filter "Name = '$escapedName'" |
                Select-Object -First 1
        } catch {
            $serviceInfo = $null
        }
        $startMode = if ($serviceInfo) {
            [string]$serviceInfo.StartMode
        } else {
            # StartType відсутній на .NET < 4.6.1 (#319): безпечне читання.
            [string](Get-BRAVOServiceStartMode -Service $service -NoWmiQuery).StartMode
        }
    }

    [PSCustomObject]@{
        Service  = $service
        Exists   = ($null -ne $service)
        Disabled = ($startMode -ieq "Disabled")
        Enabled  = ($null -ne $service -and $startMode -ine "Disabled")
    }
}

# #314: цикл служб (+#316), облік відновлення й сповіщення, профіль -RecoverServices —
# у сусідніх файлах модуля. Dot-source у scope цієї функції (foreach не створює
# scope): як і решта функцій runtime, вони бачать змінні тіла динамічно.
foreach ($maintenancePartName in @('BRAVO.Maintenance.ServiceCycle.ps1', 'BRAVO.Maintenance.ServiceRecovery.ps1', 'BRAVO.Maintenance.RecoverServices.ps1', 'BRAVO.Maintenance.ClientGate.ps1')) {
    $maintenancePartPath = Join-Path $PSScriptRoot $maintenancePartName
    if (-not (Test-Path -LiteralPath $maintenancePartPath -PathType Leaf)) { throw "Не знайдено частину модуля Maintenance: $maintenancePartPath" }
    . $maintenancePartPath
}

function Wait-BRAVOServiceStartPendingSettled {
    # #287: службі у StartPending SCM не передає stop (служба ще не приймає
    # керування) — перед зупинкою треба дочекатися завершення старту до
    # $Deadline, інакше stop відхиляється, а служба доходить до Running і
    # лишається працювати. Повертає свіжий об'єкт служби.
    param(
        [Parameter(Mandatory = $true)]
        [string]$Name,

        [Parameter(Mandatory = $true)]
        [datetime]$Deadline,

        [int]$PollIntervalSeconds = 2
    )
    $service = Get-Service -Name $Name -ErrorAction Stop
    $service.Refresh()
    while ([string]$service.Status -eq 'StartPending' -and (Get-Date) -lt $Deadline) {
        Start-Sleep -Seconds ([math]::Max(1, $PollIntervalSeconds))
        $service = Get-Service -Name $Name -ErrorAction Stop
        $service.Refresh()
    }
    return $service
}

function Invoke-ServiceStateChange {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Name,

        [Parameter(Mandatory = $true)]
        [ValidateSet("Running", "Stopped")]
        [string]$DesiredStatus,

        [Parameter(Mandatory = $true)]
        [int]$TimeoutSeconds,

        [int]$PollIntervalSeconds = 2,

        [switch]$Force
    )

    $operationErrors = @()
    # #360: чи ця операція сама надіслала Start-Service/Stop-Service. Служба,
    # що дійшла до цільового стану без команди (напр. невдалий старт зі
    # StartPending), змінилась сама — викликач не приписує цю зміну собі.
    $stateChangeIssued = $false
    try {
        $service = Get-Service -Name $Name -ErrorAction Stop
        $service.Refresh()
        if ([string]$service.Status -eq $DesiredStatus) {
            return [pscustomobject]@{
                Success = $true
                AlreadyInState = $true
                StateChangeIssued = $false
                FinalStatus = [string]$service.Status
                Error = $null
            }
        }

        $deadline = (Get-Date).AddSeconds([math]::Max(1, $TimeoutSeconds))
        $pollSeconds = [math]::Max(1, $PollIntervalSeconds)
        if ($DesiredStatus -eq "Running") {
            $stateChangeIssued = $true
            Start-Service `
                -Name $Name `
                -WarningAction SilentlyContinue `
                -ErrorAction SilentlyContinue `
                -ErrorVariable operationErrors
        } else {
            # #287: StartPending — спершу дочекатися завершення старту в межах
            # того самого таймауту.
            if ([string]$service.Status -eq 'StartPending') {
                $service = Wait-BRAVOServiceStartPendingSettled -Name $Name -Deadline $deadline -PollIntervalSeconds $pollSeconds
            }
            # #360: призупинену оператором службу не зупиняємо (зупинка й
            # перезапуск перетворили б паузу на Running) — за свіжим станом,
            # безпосередньо перед Stop-Service.
            if ([string]$service.Status -in @('Paused', 'PausePending', 'ContinuePending')) {
                return [pscustomobject]@{
                    Success = $false
                    AlreadyInState = $false
                    StateChangeIssued = $false
                    FinalStatus = [string]$service.Status
                    Error = "службу призупинено (стан: $($service.Status)) — не зупинено, пауза зберігається (#360)"
                }
            }
            # StopPending: службу вже зупиняє інший актор — Stop-Service не
            # надсилається, операція лише чекає Stopped і не приписує зупинку
            # собі (StateChangeIssued=$false, #360).
            if ([string]$service.Status -notin @('Stopped', 'StopPending')) {
                $stateChangeIssued = $true
                Stop-Service `
                    -Name $Name `
                    -Force:$Force `
                    -WarningAction SilentlyContinue `
                    -ErrorAction SilentlyContinue `
                    -ErrorVariable operationErrors
                # Відхилений запит (помилка Stop-Service) — не зупинка Maintenance:
                # якщо служба все ж стане Stopped, її зупинив інший актор (#360).
                if (@($operationErrors).Count -gt 0) { $stateChangeIssued = $false }
            }
        }

        do {
            $service = Get-Service -Name $Name -ErrorAction Stop
            $service.Refresh()
            if ([string]$service.Status -eq $DesiredStatus) {
                return [pscustomobject]@{
                    Success = $true
                    AlreadyInState = $false
                    StateChangeIssued = $stateChangeIssued
                    FinalStatus = [string]$service.Status
                    Error = $null
                }
            }
            if ((Get-Date) -ge $deadline) {
                break
            }
            Start-Sleep -Seconds $pollSeconds
        } while ($true)

        $operationErrorText = @($operationErrors | ForEach-Object {
            $_.Exception.Message
        } | Where-Object {
            -not [string]::IsNullOrWhiteSpace([string]$_)
        }) -join "; "
        $details = if ([string]::IsNullOrWhiteSpace($operationErrorText)) {
            "перевищено таймаут $TimeoutSeconds сек."
        } else {
            "$operationErrorText; після очікування $TimeoutSeconds сек. стан: $($service.Status)"
        }
        return [pscustomobject]@{
            Success = $false
            AlreadyInState = $false
            StateChangeIssued = $stateChangeIssued
            FinalStatus = [string]$service.Status
            Error = $details
        }
    } catch {
        return [pscustomobject]@{
            Success = $false
            AlreadyInState = $false
            StateChangeIssued = $stateChangeIssued
            FinalStatus = "Unknown"
            Error = $_.Exception.Message
        }
    }
}

$bravoServiceState = Get-ConfiguredServiceState -Name $BravoServiceName
$bravoService = $bravoServiceState.Service
$BravoServiceDisabledBySystem = $bravoServiceState.Disabled
$BravoMaintenanceEnabled = $bravoServiceState.Enabled

$exchangAPIServiceState = Get-ConfiguredServiceState -Name $ExchangAPIServiceName
$exchangAPIService = $exchangAPIServiceState.Service
$exchangAPIServiceDisabled = $exchangAPIServiceState.Disabled
$exchangeApiComponentPlan = Get-BRAVOOptionalServiceComponentPlan `
    -ServiceExists $exchangAPIServiceState.Exists `
    -ServiceDisabled $exchangAPIServiceDisabled
$exchangAPIServiceEnabled = [bool]$exchangeApiComponentPlan.ManageService
$exchangAPILegacyDataEnabled = [bool]$exchangeApiComponentPlan.IncludeLegacyData

# ===== ГЛОБАЛЬНІ ЗМІННІ (НЕ ЗМІНЮВАТИ) =====
$script:ScriptStartTime = [DateTime]::Now
$script:CriticalErrors = $false
$script:CriticalErrorsList = New-Object 'System.Collections.Generic.List[string]'
# Окрема черга для notification-only WARNING/ERROR (Send-SlackAlert
# -Severity без -IsCritical): CriticalErrorsList лишається виключно для
# фактичних execution-critical подій (-IsCritical/$isSpaceError), щоб
# Send-FinalReport не ескалював notification-severity WARNING до
# "КРИТИЧНІ ПОМИЛКИ ОБСЛУГОВУВАННЯ"/CRITICAL (review finding #2).
$script:NotificationAlertQueue = New-Object 'System.Collections.Generic.List[object]'
# #299: скільки записів CriticalErrorsList/NotificationAlertQueue уже
# передано на доставку (Send-FinalReport або Send-BRAVOMaintenanceEarlyExitAlerts).
# Ранні виходи надсилають лише записи після цих індексів, тож нічого не
# дублюється, а алерт, піднятий після підсумкового звіту, не губиться.
$script:maintenanceDeliveredCriticalAlertCount = 0
$script:maintenanceDeliveredAlertQueueCount = 0
# T006: імена архівів, що пройшли 7z t лише через legacy BOM-у-паролі
# fallback (колектор Register-BRAVOLegacyBomPasswordFallback, BRAVO.ArchiveHelpers).
# Один WARNING-запис у NotificationAlertQueue на прогін — перед Send-FinalReport.
$script:MaintenanceLegacyBomFallbackArchives = New-Object 'System.Collections.Generic.List[string]'
$script:criticalErrorOccurred = $false
# Лічильник WARNING для контракту кодів завершення: успіх без жодного
# попередження -> 0, успіх із попередженнями -> 10 (Resolve-BRAVOExitCode).
$script:BRAVOWarningCount = 0
$script:BRAVOErrorLogCount = 0
# Уточнення категорії всередині $criticalErrorOccurred для операцій
# створення/відновлення локального архіву (40) і перевірки його цілісності
# (41) — решта відмов (сервіси, диск, файлове господарство, оркестрація
# BRAVO_ARCHIV) лишаються загальним бакетом 60, як і раніше.
$script:restoreArchiveFailed = $false
$script:restoreIntegrityFailed = $false
# Реставрація провалилась і знадобився (або мав знадобитися) відкат із
# before-архіву — окремо від restoreArchiveFailed (збій СТВОРЕННЯ архіву).
# Мапиться в RestoreFailed (43).
$script:restoreFailed = $false
# Чи доведено консистентність моделі після фази реставрації. Дефолт true:
# коли реставрації не було, або вона успішна/успішно відкочена — модель
# консистентна. false лише коли деструктив виконувався, а цілісність НЕ
# встановлено (відкат провалився або before-архів невалідний) — тоді служби
# НЕ піднімати (гейт нижче), fail-closed. false також від миті запуску
# bravocmd.exe до результату recovery (песимістично, #477): виняток посеред
# деструктивної фази не лишає прапорець у хибному true.
$script:modelIntegrityEstablished = $true
# true лише з моменту, коли деструктивний bravocmd.exe вже запускався (#477).
# Разом із modelIntegrityEstablished відрізняє виняток ДО деструктиву (модель
# не торкнута, код 40) від винятку ПІСЛЯ нього (цілісність не перевірено, код 43).
$script:restoreDestructiveStarted = $false

function Enter-BRAVOMaintenanceOperationLock {
    param(
        # Задача Планувальника, у якій іде прогін: визначає ліміт очікування
        # lock (Get-BRAVOOperationLockWaitBudget, BRAVO.System).
        [Parameter(Mandatory = $true)][ValidateSet('Maintenance', 'Recovery')][string]$TaskType,
        [switch]$NoWait  # #314 FR-3: профіль -RecoverServices — одна спроба без очікування.
    )
    $lockPath = [string]$operationLockSettings.Path
    try {
        if ([string]::IsNullOrWhiteSpace($lockPath)) {
            throw 'operationLockSettings.Path не задано'
        }
        $lockDirectory = Split-Path -Path $lockPath -Parent
        if (-not (Test-Path -LiteralPath $lockDirectory -PathType Container)) {
            [void](New-Item -ItemType Directory -Path $lockDirectory -Force -ErrorAction Stop)
        }
        # T025: той самий канонічний бюджет, що й у Archive — очікування не
        # довше за ExecutionTimeLimit задачі $TaskType мінус запас.
        $lockWaitBudget = Get-BRAVOOperationLockWaitBudget `
            -SchedulerSettings $schedulerSettings `
            -TaskType $TaskType
        $waitMinutes = if ($NoWait) { 0 } else { $lockWaitBudget.EffectiveMinutes }
        $waitLimitDescription = [string]$lockWaitBudget.LimitDescription
        $deadline = (Get-Date).AddMinutes($waitMinutes)
        $stream = $null
        $lastLockError = $null
        # #321: очікування lock було мовчазним (у проді 30 хв без жодного
        # рядка), а пізніша версія писала INFO кожні 30 с. Тепер рівно ДВА
        # INFO за весь прогін: один на початку очікування (з метаданими
        # власника, якщо JSON читається) і один після отримання lock із
        # тривалістю очікування. INFO, не WARNING — штатне очікування не
        # має змінювати лічильник попереджень.
        $lockWaitStartedAt = $null
        do {
            try {
                # FileShare.Read (не .None): дозволяє чужому read-only peek
                # побачити, хто тримає lock, поки він ще активний — не
                # послаблює саму ексклюзивність, бо конкуруючий acquire
                # (той самий ReadWrite/Read виклик) усе одно провалиться
                # проти вже відкритого handle. Раніше .None робив holder-а
                # непрозорим навіть для власної діагностики очікування
                # (порт 127e7e4 з backup/local-developer-rc2-line).
                $stream = [System.IO.File]::Open(
                    $lockPath,
                    [System.IO.FileMode]::OpenOrCreate,
                    [System.IO.FileAccess]::ReadWrite,
                    [System.IO.FileShare]::Read
                )
            } catch {
                $lastLockError = $_.Exception.Message
                if ((Get-Date) -lt $deadline) {
                    if ($null -eq $lockWaitStartedAt) {
                        $lockWaitStartedAt = Get-Date
                        # Оператор бачив лише мовчазний Start-Sleep до
                        # OperationLockWaitMinutes і жодного натяку, хто саме
                        # тримає lock, хоча holder уже пише в цей файл JSON із
                        # operation/pid/hostname/generationId (HOST-11
                        # acceptance 2026-08-23). Читання — best-effort: holder
                        # тримає файл із FileShare.Read, тому в звичайному разі
                        # peek вдається; вузьке вікно між OpenOrCreate і Write
                        # лишається, і тоді просто немає що показати — це не
                        # привід перетворити діагностичний peek на ще одну
                        # причину провалити захоплення lock.
                        # Peek — канонічний Read-BRAVOOperationLockHolder (BRAVO.System);
                        # $null (гонка з holder-ом) лишає дефолтний опис.
                        $holderDescription = "невідомо (lock ще не опубліковано або читання наразі неможливе)"
                        $holderInfo = Read-BRAVOOperationLockHolder -Path $lockPath
                        if ($null -ne $holderInfo) { $holderDescription = [string]$holderInfo.Description }
                        Write-Log "Очікую звільнення операційного lock ($lockPath); тримає: $holderDescription; максимум очікування $waitMinutes хв.$waitLimitDescription" -Level "INFO"
                    }
                    Start-Sleep -Seconds 30
                }
            }
        } while ($null -eq $stream -and (Get-Date) -lt $deadline)
        if ($null -eq $stream) {
            throw "lock не звільнився за $waitMinutes хв.$($waitLimitDescription): $lastLockError"
        }
        if ($null -ne $lockWaitStartedAt) {
            $lockWaited = (Get-Date) - $lockWaitStartedAt
            Write-Log "Операційний lock отримано після очікування $([int][math]::Floor($lockWaited.TotalMinutes)) хв $($lockWaited.Seconds) с" -Level "INFO"
        }
        # JSON замість "Operation=...; PID=...; Started=..." (аудит P1.8):
        # той самий формат, що й у спільному lock з Archive.Runtime.ps1.
        $lockProcessStartTime = try {
            (Get-Process -Id $PID -ErrorAction Stop).StartTime.ToString("o")
        } catch {
            $null
        }
        $lockText = ([pscustomobject]@{
            pid = $PID
            processStartTime = $lockProcessStartTime
            hostname = [Environment]::MachineName
            operation = "Maintenance"
            startedAt = (Get-Date).ToString("o")
            packageVersion = [string]$script:ScriptVersion
            config = $ConfigPath
            generationId = $null
        } | ConvertTo-Json -Compress)
        $bytes = [System.Text.Encoding]::UTF8.GetBytes($lockText)
        $stream.SetLength(0)
        $stream.Write($bytes, 0, $bytes.Length)
        $stream.Flush()
        return [pscustomobject]@{
            Success = $true
            Stream = $stream
            Path = $lockPath
            Error = $null
        }
    } catch {
        return [pscustomobject]@{
            Success = $false
            Stream = $null
            Path = $lockPath
            Error = $_.Exception.Message
        }
    }
}

function Exit-BRAVOMaintenanceOperationLock {
    if ($script:maintenanceOperationLock) {
        $script:maintenanceOperationLock.Dispose()
        $script:maintenanceOperationLock = $null
    }
    # Stale metadata file is expected; only the exclusive handle indicates
    # that Archive or Maintenance is currently active.
    $script:maintenanceOperationLockPath = $null
}

# Визначаємо режим автоматичного вимкнення
# Якщо параметр передано через командний рядок - використовуємо його, інакше - значення з налаштувань
if ($PSBoundParameters.ContainsKey('AutoShutdown')) {
    # Використовуємо значення з параметра командного рядка
    $AutoShutdown = $AutoShutdown.ToLower()
} else {
    # Використовуємо значення з налаштувань
    $AutoShutdown = $AutoShutdown.ToLower()
}

if ($AutoShutdown -notin @("on", "off")) {
    Write-Host "ПОМИЛКА: Параметр AutoShutdown має бути 'on' або 'off'. Поточне значення: $AutoShutdown" -ForegroundColor Red
    Complete-BRAVOMaintenanceEarlyExit -ExitCode 30 -Reason 'InvalidAutoShutdown'
}

$script:EnableAutoShutdown = ($AutoShutdown -eq "on")

# ===== ПЕРЕВІРКА АВТОМАТИЧНОГО ЗАПУСКУ BRAVO_ARCHIV =====
# Якщо параметр передано через командний рядок - використовуємо його, інакше - значення з налаштувань
if ($PSBoundParameters.ContainsKey('ArchiveAfterMaintenance')) {
    # Використовуємо значення з параметра командного рядка
    $ArchiveAfterMaintenance = $ArchiveAfterMaintenance.ToLower()
} else {
    # Використовуємо значення з налаштувань
    $ArchiveAfterMaintenance = $ArchiveAfterMaintenance.ToLower()
}

if ($ArchiveAfterMaintenance -notin @("on", "off")) {
    Write-Host "ПОМИЛКА: Параметр ArchiveAfterMaintenance має бути 'on' або 'off'. Поточне значення: $ArchiveAfterMaintenance" -ForegroundColor Red
    Complete-BRAVOMaintenanceEarlyExit -ExitCode 30 -Reason 'InvalidArchiveAfterMaintenance'
}

$script:EnableArchiveAfterMaintenance = ($ArchiveAfterMaintenance -eq "on")

# dev.14 (round 3): -NoPause керує ЛИШЕ тим, чи скрипт чекає на клавішу
# наприкінці (Wait-BRAVOManualExit) — це UX-перемикач, який адміністратор
# може передати вручну (наприклад, з CI чи скрипта), не перетворюючись від
# цього на "заплановане завдання". Режим у заголовку має відображати
# ФАКТИЧНЕ джерело запуску: SYSTEM (S-1-5-18, той самий SID, що вже
# визначає гілку елевації вище) — це SCHEDULED; будь-хто інший — MANUAL,
# незалежно від -NoPause. Pure-функція: жодного власного звернення до
# WindowsIdentity/WindowsPrincipal — SID завжди приходить від виклику
# (вже обчислений $currentIdentity.User.Value вище), щоб залишатися
# тестованою на детермінованих вхідних без реальної системної ідентичності.
function Get-BRAVOMaintenanceExecutionMode {
    param([Parameter(Mandatory = $true)][string]$UserSid)

    if ($UserSid -eq 'S-1-5-18') {
        return 'SCHEDULED'
    }
    return 'MANUAL'
}

# ===== ОПЕРАЦІЙНА КОНСОЛЬ =====
# Нумерація етапів: [1/8], [2/8], ... Ті самі елементи виводу, що в Archive
# і Health: заголовок, етапи, підсумок.
$script:BRAVOMaintenanceStepCurrent = 0
$script:BRAVOMaintenanceStepTotal = 0
$script:BRAVOMaintenanceLastStepTime = $null
# dev.14 (round 2): підсумкові лічильники operator console ("Кроків/
# Успішно/Попереджень/Пропущено/Помилок" у фінальному РЕЗУЛЬТАТ) — той
# самий підхід, що BRAVOHealthStepOkCount/.../BRAVOHealthStepErrorCount
# у BRAVO.Health.Runtime.ps1, лише з додатковим SKIPPED-лічильником
# (Maintenance, на відміну від Health, регулярно показує SKIPPED-кроки).
$script:BRAVOMaintenanceStepOkCount = 0
$script:BRAVOMaintenanceStepWarnCount = 0
$script:BRAVOMaintenanceStepSkippedCount = 0
$script:BRAVOMaintenanceStepFailCount = 0
# Журнал кроків (Name/Status/Details) — фактичний результат кожного етапу.
# Потрібен фінальному сповіщенню: раніше блок "Виконано" будувався суто з
# КОНФІГУРАЦІЙНИХ прапорців (компонент увімкнено -> ✅), тому збійний етап
# (напр. Trace) показувався зеленим, а оператор не бачив, що саме не так.
$script:BRAVOMaintenanceStepLog = New-Object System.Collections.Generic.List[object]

function Initialize-BRAVOMaintenanceSteps {
    param([Parameter(Mandatory = $true)][int]$Total)

    $script:BRAVOMaintenanceStepCurrent = 0
    $script:BRAVOMaintenanceStepTotal = [Math]::Max(1, $Total)
    $script:BRAVOMaintenanceLastStepTime = Get-Date
    $script:BRAVOMaintenanceStepOkCount = 0
    $script:BRAVOMaintenanceStepWarnCount = 0
    $script:BRAVOMaintenanceStepSkippedCount = 0
    $script:BRAVOMaintenanceStepFailCount = 0
    $script:BRAVOMaintenanceStepLog = New-Object System.Collections.Generic.List[object]
}

# Останній зафіксований статус етапу за іменем. Етап може звітувати кілька
# разів (напр. 'Обробка trace і логів' у різних гілках) — операторові
# важливий підсумковий стан, тому береться ОСТАННІЙ запис.
function Get-BRAVOMaintenanceStepOutcome {
    param([Parameter(Mandatory = $true)][string]$Name)

    for ($index = $script:BRAVOMaintenanceStepLog.Count - 1; $index -ge 0; $index--) {
        $entry = $script:BRAVOMaintenanceStepLog[$index]
        if ([string]$entry.Name -eq $Name) {
            return $entry
        }
    }
    return $null
}

# Статус етапу рахується від ЗРІЗУ лічильників перед блоком, а не від
# їхнього абсолютного значення: $script:criticalErrorOccurred накопичується
# до кінця запуску, тому без зрізу одна рання помилка пофарбувала б у
# червоне всі наступні етапи, які насправді відпрацювали.
#
# dev.14 (round 2): словник статусів operator console — рівно OK/SKIPPED/
# WARN/FAIL (docs/OPERATOR_CONSOLE_UX.md), без WARNING/ERROR/SUCCESS/PASS,
# щоб таблиця кроків Maintenance не змішувала кілька словників в одному
# прогоні.
function Get-BRAVOMaintenanceStepStatus {
    param(
        [bool]$CriticalBefore,
        [int]$WarningsBefore,
        # Зріз $script:BRAVOErrorLogCount; -1 — викликач його не передав.
        [int]$ErrorsBefore = -1,
        [switch]$Skipped
    )

    if ($Skipped) {
        return 'SKIPPED'
    }
    if ($script:criticalErrorOccurred -and -not $CriticalBefore) {
        return 'FAIL'
    }
    # criticalErrorOccurred не скидається, тому після першої критичної помилки
    # він не показує наступних: другий збійний етап виглядав успішним. Новий
    # запис ERROR у межах етапу після ранішого збою теж означає FAIL.
    if ($script:criticalErrorOccurred -and $ErrorsBefore -ge 0 -and $script:BRAVOErrorLogCount -gt $ErrorsBefore) {
        return 'FAIL'
    }
    if ($script:BRAVOWarningCount -gt $WarningsBefore) {
        return 'WARN'
    }
    return 'OK'
}

# dev.19 (виправлено): ЄДИНА канонічна точка числового exit-code —
# та сама пріоритетна політика (критичний > попередження > успіх, з
# розподілом critical на 40/41/60 через Resolve-BRAVOExitCode), яка
# раніше була inline-блоком нижче ($script:maintenanceRuntimeExitCode =
# if (...) {...}). Вона не дублюється — і "поточний знімок" для
# Send-FinalReport (виконується ВСЕРЕДИНІ зовнішнього try, ДО його catch
# — стан теоретично ще може змінитися до кінця try), і СПРАВЖНЄ фінальне
# значення (після catch, перед ЗАВЕРШЕННЯМ СКРИПТУ) отримують число
# через РІВНО цей виклик. Resolve-BRAVOExitCode лишається джерелом істини для самих
# кодів; тут лише те саме зведення трьох script-scope прапорців, що
# раніше було записане прямо в місці присвоєння.
function Get-BRAVOMaintenanceResolvedExitCode {
    if ($script:criticalErrorOccurred) {
        return Resolve-BRAVOExitCode `
            -LocalArchiveFailed:$script:restoreArchiveFailed `
            -IntegrityTestFailed:$script:restoreIntegrityFailed `
            -RestoreFailed:$script:restoreFailed `
            -MaintenanceFailed
    }
    if ($script:BRAVOWarningCount -gt 0) {
        return Resolve-BRAVOExitCode -HasWarnings
    }
    return 0
}

# dev.19 (виправлено): єдина канонічна точка "людський текст фінального
# статусу" — ЛОГ (=== СТАТУС: ... ===), консольне РЕЗУЛЬТАТ (поле
# "Статус") і фінальне success-повідомлення (Send-FinalReport) читають
# текст ЗВІДСИ. На відміну від першої версії dev.19, ця функція більше
# НЕ інспектує $script:criticalErrorOccurred/$script:BRAVOWarningCount
# самостійно (те була паралельна, хоч і узгоджена, класифікаційна
# політика) — вона класифікує РЕЗОЛЬВЛЕНИЙ числовий код через
# Get-BRAVOExitCodeName (BRAVO.ExitCodes, те саме джерело істини, що
# вже показує "Код завершення:" у РЕЗУЛЬТАТ нижче). default-гілка
# покриває 40/41/60 і будь-який інший неуспішний/не-warning код без
# перелічення кожного окремо. Реальний HOST-11 запуск: відсутній
# Range ID log (WARN-only, семантика НЕ змінена) -> exit 10
# (SuccessWithWarnings), але ЛОГ і фінальне повідомлення раніше
# незалежно показували "УСПІШНО" без жодної згадки про попередження.
function Get-BRAVOMaintenanceFinalStatus {
    param([Parameter(Mandatory = $true)][int]$ExitCode)

    switch (Get-BRAVOExitCodeName -Code $ExitCode) {
        'Success' {
            return [pscustomobject]@{
                Text = 'УСПІШНО'
                Color = [ConsoleColor]::Green
            }
        }
        'SuccessWithWarnings' {
            return [pscustomobject]@{
                Text = 'УСПІШНО З ПОПЕРЕДЖЕННЯМИ'
                Color = [ConsoleColor]::Yellow
            }
        }
        'SkippedLockBusy' {
            # 20 — не відмова (інший екземпляр уже працює): severity WARNING,
            # status-файл WARNINGS (рішення D-A, BRAVO.ExitCodes).
            return [pscustomobject]@{
                Text = 'ПОПЕРЕДЖЕННЯ'
                Color = [ConsoleColor]::Yellow
            }
        }
        default {
            return [pscustomobject]@{
                Text = 'ПОМИЛКА'
                Color = [ConsoleColor]::Red
            }
        }
    }
}

# Облік exit-коду дочірнього BRAVO_ARCHIV (архівація після maintenance).
# Раніше будь-який ненульовий код, включно з 10 (SuccessWithWarnings —
# архів створено, але з попередженнями), логувався як ERROR і виставляв
# $script:criticalErrorOccurred, тож Maintenance завершувався кодом 60
# (MaintenanceFailed) за успішної архівації. Класифікація — за назвою коду
# з BRAVO.ExitCodes (Get-BRAVOExitCodeName), без власної числової таблиці:
#   Success             -> SUCCESS, без деталей;
#   SuccessWithWarnings -> WARNING (інкрементує $script:BRAVOWarningCount,
#                          тож операція стає WARN, а прогін — 10), не critical;
#   будь-що інше (і $null) -> ERROR + $script:criticalErrorOccurred, як і раніше.
# Повертає текст Details для операції 'Архівація після maintenance' або $null.
function Register-BRAVOMaintenanceArchiveChildResult {
    param(
        [Parameter(Mandatory = $true)]
        [AllowNull()]
        [object]$ExitCode
    )

    # $null не приводиться до [int] (це дало б 0 = Success): невідомий код
    # дочірнього процесу лишається помилкою, як і в попередній перевірці -eq 0.
    $exitCodeName = if ($null -eq $ExitCode) { $null } else { Get-BRAVOExitCodeName -Code ([int]$ExitCode) }
    switch ($exitCodeName) {
        'Success' {
            Write-Log -Message "Скрипт BRAVO_ARCHIV.ps1 успішно виконано" -Level "SUCCESS"
            return $null
        }
        'SuccessWithWarnings' {
            $exitCodeText = "{0} — {1}" -f $ExitCode, $exitCodeName
            Write-Log -Message "Скрипт BRAVO_ARCHIV.ps1 завершено з попередженнями (код $exitCodeText); деталі — у журналі BRAVO_ARCHIV" -Level "WARNING"
            return "BRAVO_ARCHIV завершився з попередженнями (код $exitCodeText)"
        }
        default {
            Write-Log -Message "Скрипт BRAVO_ARCHIV.ps1 завершено з кодом помилки: $ExitCode" -Level "ERROR"
            $script:criticalErrorOccurred = $true
            return "BRAVO_ARCHIV завершився з кодом $ExitCode"
        }
    }
}

# ЄДИНА канонічна точка обліку результату етапу — і лічильники підсумкового
# блоку РЕЗУЛЬТАТ, і журнал для фінального сповіщення. Викликається з ОБОХ
# рендерів: Write-BRAVOMaintenanceStep (пронумеровані [N/Total]) і
# Write-BRAVOMaintenanceOperation (ненумеровані операції).
#
# Реальний HOST-11 прогін 19:26 показав, чому облік мусить бути спільним:
# ненумеровані операції рендерилися прямо через Write-BRAVOOperationResult
# (BRAVO.Console), тому FAIL-операція "Trace: добовий архів і SFTP" не
# потрапляла ані в лічильники (підсумок брехав "Помилок: 0" при exit 60),
# ані в журнал (сповіщення показувало "✅ Trace" замість ❌ і зовсім не
# показувало рядок "Очистка").
#
# Нумератор $script:BRAVOMaintenanceStepCurrent тут НЕ чіпається свідомо:
# його інкрементує лише Write-BRAVOMaintenanceStep, інакше зсунеться
# нумерація [N/Total] пронумерованих кроків.
function Add-BRAVOMaintenanceStepOutcome {
    param(
        [Parameter(Mandatory = $true)][string]$Name,
        [ValidateSet('OK', 'SKIPPED', 'WARN', 'FAIL')]
        [string]$Status = 'OK',
        [string]$Details
    )

    switch ($Status) {
        'OK'      { $script:BRAVOMaintenanceStepOkCount++ }
        'WARN'    { $script:BRAVOMaintenanceStepWarnCount++ }
        'SKIPPED' { $script:BRAVOMaintenanceStepSkippedCount++ }
        'FAIL'    { $script:BRAVOMaintenanceStepFailCount++ }
    }
    # Той самий запис, що йде в консоль, зберігається для фінального
    # сповіщення (див. коментар біля BRAVOMaintenanceStepLog вище).
    #
    # WarningCountAtOutcome (#175): зріз $script:BRAVOWarningCount у момент
    # фіксації результату. Записи журналу йдуть у хронологічному порядку,
    # тому попередження, що виникли між двома сусідніми результатами,
    # належать пізнішому з них — а різниця «усього попереджень мінус
    # приписані крокам» дає точну кількість попереджень, яких не забрав
    # жоден крок (Resolve-BRAVOMaintenanceUnattributedWarningCount нижче).
    [void]$script:BRAVOMaintenanceStepLog.Add([pscustomobject]@{
        Name = $Name
        Status = $Status
        Details = [string]$Details
        WarningCountAtOutcome = [int]$script:BRAVOWarningCount
    })
}

function Resolve-BRAVOMaintenanceUnattributedWarningCount {
    <#
    .SYNOPSIS
        Кількість попереджень прогону, яких не забрав жоден крок (#175).
    .DESCRIPTION
        $script:BRAVOWarningCount рахує ЗАПИСИ Write-Log -Level WARNING і
        визначає exit-code (10 = SuccessWithWarnings).
        $script:BRAVOMaintenanceStepWarnCount рахує КРОКИ зі статусом WARN
        і йде в підсумок. Це різні одиниці, і попередження, яке виникло
        поза будь-яким кроком (preflight, конфігураційна фаза, ділянка
        після останнього кроку), не потрапляло в жодну з них — звідси
        суперечність «Попереджень: 0» при «Код завершення: 10».

        Тут рахується саме РІЗНИЦЯ, а не повторний обхід журналу: для
        кожного кроку зі статусом WARN приписані йому попередження — це
        приріст лічильника від попереднього результату до його власного.
        Кроки з іншим статусом нічого не «забирають»: якщо під час кроку
        виникло попередження, Get-BRAVOMaintenanceStepStatus уже дав би
        йому WARN.
    #>
    $attributed = 0
    $previousWarningCount = 0
    foreach ($entry in $script:BRAVOMaintenanceStepLog) {
        # Захищене читання, а не $entry.WarningCountAtOutcome напряму: під
        # Set-StrictMode звернення до відсутньої властивості фатальне, а
        # записи журналу конструюють і тести (вони перевіряють рендер
        # сповіщення й не знають про цей зріз). Запис без зрізу нічого не
        # «забирає» — попередження лишаються неприписаними, тобто помилка
        # в безпечний бік: оператор побачить попередження, а не втратить.
        $entryWarningProperty = $entry.PSObject.Properties['WarningCountAtOutcome']
        if ($null -eq $entryWarningProperty) { continue }
        $entryWarningCount = [int]$entryWarningProperty.Value
        if ([string]$entry.Status -eq 'WARN') {
            $attributed += [Math]::Max(0, $entryWarningCount - $previousWarningCount)
        }
        $previousWarningCount = $entryWarningCount
    }
    return [Math]::Max(0, [int]$script:BRAVOWarningCount - $attributed)
}

function Add-BRAVOMaintenanceUnattributedWarningOutcome {
    <#
    .SYNOPSIS
        Зводить попередження поза кроками в один явний результат (#175).
    .DESCRIPTION
        Викликається РІВНО перед рендером підсумку. Якщо попередження
        поточного прогону лишились не приписаними жодному кроку, вони
        отримують власний ненумерований результат — і тоді підсумковий
        лічильник «Попереджень» їх бачить.

        Чому окремий результат, а не просто інша формула поля: поля
        «Кроків/Успішно/Попереджень/Пропущено/Помилок» арифметично
        узгоджені з довжиною журналу етапів (див. коментар у фінальному
        блоці про прогін 20:29). Додати число прямо в поле означало б
        зламати цю узгодженість; окремий запис зберігає її і водночас
        показує оператору, що попередження БУЛО, але жоден крок його не
        пояснює.

        Повідомлення не дублюється: сам текст попередження вже в журналі,
        тут лише КІЛЬКІСТЬ. Лічильник не накручується штучно — за
        відсутності таких попереджень результат не додається зовсім.
    #>
    $unattributedWarningCount = Resolve-BRAVOMaintenanceUnattributedWarningCount
    if ($unattributedWarningCount -le 0) { return 0 }

    Add-BRAVOMaintenanceStepOutcome `
        -Name 'Попередження поза кроками' `
        -Status 'WARN' `
        -Details ("попереджень: {0} (див. журнал)" -f $unattributedWarningCount)
    return $unattributedWarningCount
}

# Ненумерована операція Maintenance (Trace-SFTP, Очистка, Міграція,
# Архівація, Автовимкнення): той самий консольний рендер, що й раніше
# (Write-BRAVOOperationResult з BRAVO.Console — спільна межа рендеру, яку
# використовують і Archive, і DataRestore, тому maintenance-специфічний
# облік у неї не вбудовується), плюс той самий облік, що в пронумерованих
# кроків.
function Write-BRAVOMaintenanceOperation {
    param(
        [Parameter(Mandatory = $true)][string]$Name,
        [ValidateSet('OK', 'SKIPPED', 'WARN', 'FAIL')]
        [string]$Status = 'OK',
        [Nullable[timespan]]$Duration,
        [string]$Details
    )

    Add-BRAVOMaintenanceStepOutcome -Name $Name -Status $Status -Details $Details
    Write-BRAVOOperationResult -Name $Name -Status $Status -Duration $Duration -Details $Details
}

function Write-BRAVOMaintenanceStep {
    param(
        [Parameter(Mandatory = $true)][string]$Name,
        [ValidateSet('OK', 'SKIPPED', 'WARN', 'FAIL')]
        [string]$Status = 'OK',
        [string]$Details
    )

    $script:BRAVOMaintenanceStepCurrent++
    Add-BRAVOMaintenanceStepOutcome -Name $Name -Status $Status -Details $Details
    # Тривалість кроку — час від попереднього кроку (чи від Initialize, для
    # першого). Той самий підхід, що в Health: жоден із ~9 кроків не має
    # власного таймера, і додавати його кожному окремо — набагато більший
    # ризик регресії, ніж один спільний облік тут.
    $stepDuration = $null
    if ($null -ne $script:BRAVOMaintenanceLastStepTime) {
        $stepDuration = (Get-Date) - $script:BRAVOMaintenanceLastStepTime
    }
    $script:BRAVOMaintenanceLastStepTime = Get-Date
    Write-BRAVOStepResult `
        -Current $script:BRAVOMaintenanceStepCurrent `
        -Total $script:BRAVOMaintenanceStepTotal `
        -Name $Name `
        -Status $Status `
        -Duration $stepDuration

    # -Duration і -Details у Write-BRAVOStepResult взаємовиключні за
    # дизайном (перше вже зайняло рядок статусу) — тому Details, коли є,
    # друкується під рядком етапу окремим викликом.
    #
    # dev.14 (round 3): рівно 6 пробілів відступу, БЕЗ автоматичного
    # префіксу "Причина:"/"Деталі:" для жодного статусу (OK/WARN/FAIL/
    # SKIPPED) — сам колір/слово статусу в рядку етапу вище вже пояснює
    # severity, дублювати її текстовим підписом під деталлю не потрібно.
    # Write-BRAVOConsoleDetail — єдиний спільний рендерер із таким
    # відступом (Write-BRAVOStepDetail відступу не додає; Write-BRAVOSkipReason/
    # Write-BRAVOOperatorReason — не той стиль, що потрібен тут). Details
    # може бути багаторядковим (наприклад "причина:`nшлях") — Write-Host
    # додає відступ лише перед ПЕРШИМ рядком свого аргументу, тому кожен
    # рядок друкується окремим викликом, щоб відступ був однаковий на всіх.
    if (-not [string]::IsNullOrWhiteSpace($Details)) {
        foreach ($detailLine in ($Details -split "`r?`n")) {
            Write-BRAVOConsoleDetail -Message $detailLine
        }
    }
}

# ===== ФУНКЦІЯ ЛОГУВАННЯ =====
function Write-Log {
    param(
        [string]$Message,
        [string]$Level = "INFO",
        [int]$SeparatorLength = 100,
        [switch]$NoTimestamp,
        # dev.15: для повідомлень, які й так вже показані оператору іншим
        # шляхом (наприклад Details операційного кроку) — LOG-файл і
        # сповіщення (Send-SlackAlert викликається окремо, не звідси)
        # лишаються незмінними, друк у консоль пропускається. За
        # замовчуванням вимкнено — жоден існуючий виклик Write-Log не змінює
        # поведінку.
        [switch]$NoConsole,

        # Environmental-нагадування (застарілі оновлення ОС/PowerShell) —
        # це стан середовища, а не результат операції. Такий запис лишається
        # видимим як WARNING, але НЕ інкрементує лічильник попереджень:
        # інакше кожен успішний прогін на невідновленому сервері назавжди
        # завершувався б кодом 10 (SuccessWithWarnings) зі статусом ЧАСТКОВО,
        # поки адміністратор не встановить оновлення Windows.
        [switch]$Environmental
    )

    # Пароль архіву, webhook чи URL з обліковими даними можуть потрапити
    # сюди через повідомлення винятку — маскуємо перед виводом у консоль
    # чи запис у файл, до будь-якого з можливих виходів функції нижче.
    $Message = Protect-BRAVOLogSecret -Text $Message
    if ($Level -eq "WARNING" -and -not $Environmental) {
        $script:BRAVOWarningCount++
    }
    if ($Level -in @('ERROR', 'FATAL')) {
        # Get-Variable: Write-Log може бути викликано до ініціалізації лічильника.
        $script:BRAVOErrorLogCount = 1 + [int](Get-Variable -Name BRAVOErrorLogCount -Scope Script -ValueOnly -ErrorAction SilentlyContinue)
    }

    # Шкала спільна з BRAVO.Logging. SUCCESS свідомо НИЖЧЕ за WARNING:
    # у старій локальній шкалі (SUCCESS=4, ERROR=3) значення LogLevel="SUCCESS"
    # відсікало помилки й попередження, тобто найвища детальність ховала
    # рівно те, заради чого журнал читають.
    $logLevels = @{"TRACE"=0; "DEBUG"=1; "INFO"=2; "SUCCESS"=3; "WARNING"=4; "ERROR"=5; "FATAL"=6}

    # Отримуємо поточний рівень логування з глобальної змінної
    $currentLogLevel = if ($script:LogLevel -and $logLevels.ContainsKey($script:LogLevel)) {
        $logLevels[$script:LogLevel]
    } else {
        $logLevels["INFO"]
    }

    $messageLevel = if ($logLevels.ContainsKey($Level)) {
        $logLevels[$Level]
    } else {
        $logLevels["INFO"]
    }

    # Поріг консолі — окремий від файлового, з тієї самої секції BRAVO.config,
    # що й в Archive та Health.
    $consoleLevelName = if ($null -ne $consoleSettings.ConsoleLevel) {
        [string]$consoleSettings.ConsoleLevel
    } else {
        'WARNING'
    }
    $consoleThreshold = if ($logLevels.ContainsKey($consoleLevelName)) {
        $logLevels[$consoleLevelName]
    } else {
        $logLevels["WARNING"]
    }
    $normalizedLevel = if ($logLevels.ContainsKey($Level)) { $Level } else { 'INFO' }
    
    # Пропускаємо повідомлення нижчого рівня
    if ($messageLevel -lt $currentLogLevel) {
        return
    }
    
    # Роздільники й заголовки формували структуру старої консолі. Тепер її
    # задають етапи (Write-BRAVOMaintenanceStep), тому в консоль вони більше
    # не йдуть.
    # dev.19: голий роздільник "==="/"=" БІЛЬШЕ НЕ пише окремий запис у
    # журнал (той самий підхід, що вже Archive dev.18). Реальний HOST-11
    # лог показав рядки лише зі 100 символами "=" між звичайними секціями
    # — без жодної діагностичної цінності, бо кожен такий виклик стоїть
    # безпосередньо перед "=== ЗАГОЛОВОК ===", який і так фіксує ту саму
    # мить повним текстом. Застосовано однаково і до звичайних секцій, і
    # до початкового/фінального банера (той самий виклик, той самий
    # аргумент "===" — немає окремого "banner-only" шляху в коді; два
    # сусідні реальні заголовки банера ("СИСТЕМА ОБСЛУГОВУВАННЯ..."/
    # "УСТАНОВА: ...") лишаються чіткими і без обрамляючих "===" рядків).
    # Заголовки нижче (гілка "=== ... ===") лишаються повністю без змін.
    if ($Message -eq "=" -or $Message -eq "===") {
        return
    }

    if ($Message -match "^=== .* ===$") {
        Write-BRAVOMaintenanceLogFile -Entry $Message
        return
    }

    # Звичайні повідомлення
    if ($NoTimestamp) {
        $logEntry = $Message
        $consoleEntry = $Message
    } else {
        $timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
        $logEntry = "[$timestamp] [$Level] $Message"
        $consoleEntry = if ($consoleSettings.ShowTimestampsInConsole) {
            $logEntry
        } else {
            $Message
        }
    }

    if (-not $NoConsole -and $messageLevel -ge $consoleThreshold) {
        Write-BRAVOConsoleMessage -Message $consoleEntry -Level $normalizedLevel
    }

    Write-BRAVOMaintenanceLogFile -Entry $logEntry
}

# Виділено з Write-Log: запис у файл повторювався чотири рази, і в кожній
# копії помилка запису йшла в консоль власним Write-Host повз розмітку.
function Write-BRAVOMaintenanceLogFile {
    param([Parameter(Mandatory = $true)][AllowEmptyString()][string]$Entry)

    try {
        if (-not (Test-Path $LOG_DIR)) {
            New-Item -ItemType Directory -Path $LOG_DIR -Force | Out-Null
        }
        $Entry | Out-File -FilePath $LOG_FILE -Append -Encoding UTF8
    } catch {
        # Не через Write-Log: журнал саме зараз недоступний, і рекурсія лише
        # поглибила б проблему.
        Write-BRAVOConsoleMessage `
            -Message "Помилка запису у файл логу: $($_.Exception.Message)" `
            -Level 'WARNING'
    }
}

# ===== ФУНКЦІЯ АВТОМАТИЧНОГО ВИМКНЕННЯ =====
function Invoke-AutoShutdown {
    param(
        [int]$Timeout = 120
    )
    
    Write-Log -Message "==="
    Write-Log -Message "=== АВТОМАТИЧНЕ ВИМКНЕННЯ СИСТЕМИ ==="

    try {
        # Команда вимкнення
        $shutdownCommand = "shutdown /s /t $Timeout /c `"Система буде вимкнена через $Timeout секунд через завершення обслуговування BravoSoft. Для скасування виконайте: shutdown /a`""
        
        Write-Log -Message "Ініціювання вимкнення системи..." -Level "INFO"
        
        # Запускаємо вимкнення
        $process = Start-Process -FilePath "cmd.exe" -ArgumentList "/c $shutdownCommand" -Wait -PassThru -NoNewWindow
        
        if ($process.ExitCode -eq 0) {
            Write-Log -Message "Система буде вимкнена через $Timeout секунд" -Level "SUCCESS"
            
            # Просте вікно підтвердження
            Add-Type -AssemblyName System.Windows.Forms
            
            $message = "Система буде вимкнена через $Timeout секунд через завершення обслуговування BravoSoft.`n`nБажаєте скасувати вимкнення?"
            $caption = "BravoSoft - Завершення обслуговування"
            $buttons = [System.Windows.Forms.MessageBoxButtons]::YesNo
            $icon = [System.Windows.Forms.MessageBoxIcon]::Question
            
            $result = [System.Windows.Forms.MessageBox]::Show($message, $caption, $buttons, $icon)
            
            if ($result -eq [System.Windows.Forms.DialogResult]::Yes) {
                Write-Log -Message "Користувач скасував вимкнення системи" -Level "INFO"

                # Скасовуємо вимкнення
                $cancelProcess = Start-Process "shutdown" -ArgumentList "/a" -Wait -PassThru -NoNewWindow

                if ($cancelProcess.ExitCode -eq 0) {
                    Write-Log -Message "Вимкнення успішно скасовано" -Level "SUCCESS"
                    [System.Windows.Forms.MessageBox]::Show("Вимкнення скасовано! Система продовжить роботу.", "BravoSoft",
                        [System.Windows.Forms.MessageBoxButtons]::OK,
                        [System.Windows.Forms.MessageBoxIcon]::Information)
                    # dev.16: оператор інтерактивно скасував УЖЕ заплановане
                    # вимкнення, і команда /a відпрацювала штатно — системного
                    # вимкнення не відбудеться. Відрізняється від "Failed"
                    # (сама scheduling-команда вище виконалась успішно).
                    return 'Cancelled'
                } else {
                    Write-Log -Message "Не вдалося скасувати вимкнення" -Level "ERROR"
                    [System.Windows.Forms.MessageBox]::Show("Не вдалося скасувати вимкнення. Спробуйте виконати команду вручну: shutdown /a", "Помилка",
                        [System.Windows.Forms.MessageBoxButtons]::OK,
                        [System.Windows.Forms.MessageBoxIcon]::Warning)
                    # Спроба скасування не вдалась — вимкнення лишається
                    # запланованим (shutdown-команда вище виконалась штатно),
                    # система фактично вимкнеться.
                    return 'Scheduled'
                }
            } else {
                Write-Log -Message "Користувач підтвердив вимкнення системи" -Level "INFO"
                [System.Windows.Forms.MessageBox]::Show("Система буде вимкнена через $Timeout секунд.", "BravoSoft",
                    [System.Windows.Forms.MessageBoxButtons]::OK,
                    [System.Windows.Forms.MessageBoxIcon]::Information)
                return 'Scheduled'
            }
        } else {
            Write-Log -Message "Помилка ініціювання вимкнення системи. Код помилки: $($process.ExitCode)" -Level "ERROR"
            return 'Failed'
        }
    }
    catch {
        Write-Log -Message "Помилка під час спроби вимкнення системи: $($_.Exception.Message)" -Level "ERROR"
        return 'Failed'
    }
}

# ===== ДОПОМІЖНІ ФУНКЦІЇ =====

# Функція форматування часу
function Format-Duration {
    param([TimeSpan]$duration)
    if ($duration.TotalHours -ge 1) {
        $hours = [math]::Floor($duration.TotalHours)
        $minutes = $duration.Minutes
        $seconds = $duration.Seconds
        return "$hours год. ${minutes}хв. ${seconds}сек."
    } elseif ($duration.TotalMinutes -ge 1) {
        return "$($duration.Minutes)хв. $($duration.Seconds)сек."
    } else {
        return "$($duration.Seconds) сек."
    }
}

function Write-BRAVOMaintenanceEarlyFailureSummary {
    param(
        [Parameter(Mandatory = $true)][datetime]$EndedAt,
        [Parameter(Mandatory = $true)][int]$ExitCode
    )

    $duration = $EndedAt - $script:ScriptStartTime
    $finalStatus = Get-BRAVOMaintenanceFinalStatus -ExitCode $ExitCode

    Write-Log -Message "==="
    Write-Log -Message "=== СИСТЕМА ОБСЛУГОВУВАННЯ BRAVOSOFT ЗАВЕРШИЛА РОБОТУ ==="
    Write-Log -Message "=== УСТАНОВА: $($script:ObjectName) ==="
    Write-Log -Message "=== ЧАС ВИКОНАННЯ: $(Format-Duration $duration) ==="
    Write-Log -Message "=== СТАТУС: $($finalStatus.Text) ==="
    Write-Log -Message "==="

    Write-BRAVOFinalSummaryHeader `
        -Title 'BRAVO MAINTENANCE' `
        -Status $finalStatus.Text `
        -StatusColor $finalStatus.Color
    $earlySummaryFields = [ordered]@{
        'Статус' = $finalStatus.Text
        'Код завершення' = ("{0} — {1}" -f $ExitCode, (Get-BRAVOExitCodeName -Code $ExitCode))
        'Початок' = $script:ScriptStartTime.ToString('dd.MM.yyyy HH:mm:ss')
        'Завершення' = $EndedAt.ToString('dd.MM.yyyy HH:mm:ss')
        'Тривалість' = Format-BRAVODuration -Duration $duration
    }
    foreach ($field in $earlySummaryFields.GetEnumerator()) {
        if ($field.Key -eq 'Статус') {
            Write-BRAVOResultField -Label ([string]$field.Key) -Value ([string]$field.Value) -Color $finalStatus.Color
        } else {
            Write-BRAVOResultField -Label ([string]$field.Key) -Value ([string]$field.Value)
        }
    }
    Write-BRAVOResultBlankLine
    $earlySummaryCounters = [ordered]@{
        'Кроків' = $script:BRAVOMaintenanceStepCurrent
        'Успішно' = $script:BRAVOMaintenanceStepOkCount
        'Попереджень' = $script:BRAVOMaintenanceStepWarnCount
        'Пропущено' = $script:BRAVOMaintenanceStepSkippedCount
        'Помилок' = $script:BRAVOMaintenanceStepFailCount
    }
    foreach ($counter in $earlySummaryCounters.GetEnumerator()) {
        Write-BRAVOResultField -Label ([string]$counter.Key) -Value ([string]$counter.Value)
    }
    Write-BRAVOFinalSummaryFooter -LogFile $LOG_FILE
}

# Перетворення числового дня в об'єкт DayOfWeek
$restoreDayMap = @{
    1 = [DayOfWeek]::Monday
    2 = [DayOfWeek]::Tuesday
    3 = [DayOfWeek]::Wednesday
    4 = [DayOfWeek]::Thursday
    5 = [DayOfWeek]::Friday
    6 = [DayOfWeek]::Saturday
    7 = [DayOfWeek]::Sunday
}
$RestoreDayOfWeek = $restoreDayMap[$RestoreDay]
$RestoreDayName = $RestoreDayOfWeek.ToString()

function Get-BRAVORestoreScheduledOccurrence {
    param([datetime]$Now = [datetime]::Now)

    $daysBack = (([int]$Now.DayOfWeek - [int]$RestoreDayOfWeek + 7) % 7)
    $candidate = $Now.Date.AddDays(-$daysBack).Add([TimeSpan]::Parse($RestoreTime))
    if ($candidate -gt $Now) { $candidate = $candidate.AddDays(-7) }
    return $candidate
}

# Результат читання restore state: Status = Missing (файлу немає), Ok або
# Corrupt (файл є, але порожній / не читається / не парситься / не є
# JSON-об'єктом). Функція без логування і без запису — наслідки Corrupt
# визначає викликач.
# #438 (P2-2): Corrupt — це НЕ "стану немає". Лічильник поспіль-відкотів
# у такому файлі невідомий, тож автоматична реставрація блокується
# (fail-closed), а файл не перезаписується без quarantine-копії.
function Get-BRAVORestoreStateReadResult {
    $path = Join-Path $stateRoot 'BRAVO_RESTORE_STATE.json'
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
        return [pscustomobject]@{ Status = 'Missing'; State = $null; Path = $path; Error = '' }
    }
    try {
        $rawStateText = Get-Content -LiteralPath $path -Raw -Encoding UTF8 -ErrorAction Stop
        if ([string]::IsNullOrWhiteSpace([string]$rawStateText)) { throw 'файл порожній' }
        $parsedState = $rawStateText | ConvertFrom-Json -ErrorAction Stop
        if ($parsedState -isnot [System.Management.Automation.PSCustomObject]) { throw 'вміст не є JSON-об''єктом' }
        return [pscustomobject]@{ Status = 'Ok'; State = $parsedState; Path = $path; Error = '' }
    } catch {
        return [pscustomobject]@{ Status = 'Corrupt'; State = $null; Path = $path; Error = [string]$_.Exception.Message }
    }
}

# Сумісний читач: пошкоджений стан -> $null + один WARNING (поведінка
# для читачів, яким важлива лише дата останньої реставрації / квота).
# Рішення про блокування автоматичної реставрації приймає Main за
# Get-BRAVORestoreStateReadResult, а не за цим $null.
function Read-BRAVORestoreState {
    $readResult = Get-BRAVORestoreStateReadResult
    if ($readResult.Status -ceq 'Corrupt') {
        Write-Log -Message "Не вдалося прочитати restore state: $($readResult.Error)" -Level 'WARNING'
    }
    return $readResult.State
}

# #438 (P2-2): quarantine-копія пошкодженого стану перед будь-яким
# записом. Помилка копіювання пробивається викликачеві: без копії
# пошкоджений файл не перезаписується (доказ для оператора не губиться).
function Save-BRAVORestoreStateCorruptCopy {
    param([Parameter(Mandatory = $true)][string]$Path)
    $copyPath = '{0}.corrupt-{1}' -f $Path, (Get-Date).ToString('yyyyMMdd_HHmmss_fff')
    [IO.File]::Copy($Path, $copyPath, $false)
    return $copyPath
}

# Слот, покритий успішною ПРИМУСОВОЮ реставрацією (тижнева квота).
# Читається StrictMode-безпечно: стан, збережений попередньою версією,
# цього поля не має — відсутність означає "квота не спожита", тобто рівно
# попередню поведінку.
function Get-BRAVORestoreForcedCoveredSlot {
    param($State)

    if ($null -eq $State) { return $null }
    if ($null -eq $State.PSObject.Properties['ForcedRestoreCoversSlot']) { return $null }
    $raw = [string]$State.ForcedRestoreCoversSlot
    if ([string]::IsNullOrWhiteSpace($raw)) { return $null }
    [datetime]$parsed = [datetime]::MinValue
    if ([datetime]::TryParse(
            $raw,
            [Globalization.CultureInfo]::InvariantCulture,
            [Globalization.DateTimeStyles]::RoundtripKind,
            [ref]$parsed)) {
        return $parsed
    }
    return $null
}

# Чи спожита тижнева квота автоматичної реставрації успішною ПРИМУСОВОЮ.
# Успішний -ForceRestore записує ПОКРИТИЙ слот = наступний плановий
# (+7 днів) і НЕ закриває поточний плановий слот маркером/Status —
# тому «пропущений» МИНУЛИЙ слот лишається formally missed. Строга
# рівність (ForcedCoveredSlot -eq ScheduledOccurrence) через це давала
# подвійну реставрацію: примусова о 22:00, і того ж вечора звичайний
# прогін у вікні бачив missed-слот минулого тижня (< покритого) і
# запускав реставрацію ВДРУГЕ (реальний інцидент 2026-08-26). Правильна
# семантика «не частіше разу на тиждень»: покритий слот закриває СОБОЮ
# і всі попередні (<=). Наступний плановий слот (+7 днів після
# покритого) строго більший — квота знімається рівно вчасно, без
# межової помилки арифметики «різниця < 7 діб».
function Test-BRAVORestoreWeeklyQuotaConsumed {
    param(
        [AllowNull()]$ForcedCoveredSlot,
        [Parameter(Mandatory = $true)][datetime]$ScheduledOccurrence
    )

    if ($null -eq $ForcedCoveredSlot) { return $false }
    return ($ScheduledOccurrence -le [datetime]$ForcedCoveredSlot)
}

# Дата ОСТАННЬОЇ успішної реставрації — будь-якої, і планової, і
# примусової. Окреме поле потрібне тому, що оператору показується "остання:
# <дата>", а історичне джерело цієї дати (файли restore_done_*.marker)
# примусову реставрацію не бачить: маркер свідомо створюється лише
# автоматичним шляхом. Через це реальне повідомлення показувало "ще не
# виконувалася" через 20 хвилин після успішної примусової реставрації.
function Get-BRAVORestoreLastSuccessfulAt {
    param($State)

    if ($null -eq $State) { return $null }
    if ($null -eq $State.PSObject.Properties['LastSuccessfulRestoreAt']) { return $null }
    $raw = [string]$State.LastSuccessfulRestoreAt
    if ([string]::IsNullOrWhiteSpace($raw)) { return $null }
    [datetime]$parsed = [datetime]::MinValue
    if ([datetime]::TryParse(
            $raw,
            [Globalization.CultureInfo]::InvariantCulture,
            [Globalization.DateTimeStyles]::RoundtripKind,
            [ref]$parsed)) {
        return $parsed
    }
    return $null
}

# Результат успішної ПРИМУСОВОЇ реставрації: тижнева квота + дата останньої.
# ScheduledOccurrence/Status/Reason НЕ чіпаються — це принципово: примусова
# реставрація не закриває плановий слот (маркер і Status='Succeeded'
# лишаються за автоматичним шляхом), тому записати сюди поточний слот зі
# старим Status='Succeeded' не можна — $scheduledSucceeded помилково визнав
# би поточний слот виконаним.
# #438 (P2-6): read-merge-write — невідомі/нові поля стану переносяться
# без змін. Лічильник відкотів скидається ЯВНО: успішна примусова
# реставрація довела, що модель відновлюється, тож блокування автоматичної
# реставрації знімається (це рішення, а не побічний ефект фіксованого
# набору полів, як було раніше). Пошкоджений стан спершу копіюється в
# BRAVO_RESTORE_STATE.json.corrupt-<мітка>.
function Write-BRAVORestoreForcedOutcome {
    param(
        [Parameter(Mandatory = $true)][datetime]$CoveredSlot,
        [Parameter(Mandatory = $true)][datetime]$CompletedAt
    )

    $path = Join-Path $stateRoot 'BRAVO_RESTORE_STATE.json'
    if (-not (Test-Path -LiteralPath $stateRoot -PathType Container)) {
        [void](New-Item -ItemType Directory -Path $stateRoot -Force -ErrorAction Stop)
    }
    $readResult = Get-BRAVORestoreStateReadResult
    if ($readResult.Status -ceq 'Corrupt') {
        $corruptCopyPath = Save-BRAVORestoreStateCorruptCopy -Path $path
        Write-Log -Message "restore state пошкоджено ($($readResult.Error)); копію збережено: $corruptCopyPath. Успішна примусова реставрація записує новий стан." -Level 'ERROR'
    }
    $map = ConvertTo-BRAVORestoreStateMap -State $readResult.State
    foreach ($legacyKey in @('ScheduledOccurrence', 'Status', 'Reason')) {
        if (-not $map.Contains($legacyKey)) { $map[$legacyKey] = '' }
    }
    $map['ForcedRestoreCoversSlot'] = $CoveredSlot.ToString('o')
    $map['LastSuccessfulRestoreAt'] = $CompletedAt.ToString('o')
    $map['RollbackRetryCount'] = 0
    $map['RollbackSignature'] = ''
    $map['RestoreAttemptInProgress'] = $null
    $map['UpdatedAt'] = ([datetime]::Now).ToString('o')
    Write-BRAVOStateFileAtomic -Path $path -Text ($map | ConvertTo-Json -Depth 10)
}


# ===== #438: ліміт поспіль-невдалих автоматичних реставрацій =====
#
# ЩО РАХУЄТЬСЯ СПРОБОЮ. Спроба починається в момент, коли лічильник
# записано write-ahead (атомарно, у той самий BRAVO_RESTORE_STATE.json)
# НЕПОСЕРЕДНЬО перед деструктивним `bravocmd r`. Усе, що відбулося ПІСЛЯ
# цієї точки й не завершилось чистим успіхом, лишається в лічильнику:
# жорстке переривання процесу, `bravocmd` з кодом != 0 без відкату
# (RollbackStatus='NONE'), відкат моделі, збій відкату, не готовий
# after-архів. Припинення ДО цієї точки (немає lock, вікно закрилось,
# before-архів не створено, службу не зупинено, quiescence-маркер не
# переведено в suppressed) спробою НЕ є: модель не торкнута.
# Чистий результат (модель відреставрована й after-архів готовий)
# скидає лічильник: автоматичний шлях — Status='Succeeded'
# (Write-BRAVORestoreState), примусовий — Write-BRAVORestoreForcedOutcome.
#
# ЯК ЗНІМАЄТЬСЯ БЛОКУВАННЯ. Лише дією оператора: успішний -ForceRestore
# (скидає лічильник) або обнулення RollbackRetryCount у
# BRAVO_RESTORE_STATE.json. Сам по собі інший набір файлів, нова ніч чи
# новий плановий слот блокування НЕ знімають: заблокований автоматичний
# шлях взагалі не виконує реставрацію, тож нової класифікації збою немає.
# Лічильник переживає зміну планового слоту — РІШЕННЯ ВЛАСНИКА ЩЕ
# ОЧІКУЄТЬСЯ (чи скидати лічильник при переході на новий слот); поки
# поведінка саме така.
#
# ЩО ТАКЕ "ТОЙ САМИЙ ЗБІЙ". Клас збою = Get-BRAVORestoreRollbackFingerprint:
# відсортований набір імен критичних файлів + підмножина Missing, БЕЗ
# розмірів (розміри на робочій моделі LIMS змінюються щоночі, і fingerprint
# з ними скидав би лічильник на 1 щоразу). Ранні виходи Compare-FileSizes
# (немає before-CSV, порожній before-CSV, порожній каталог MODEL, виняток)
# не мають файлів — для них клас задається ПРИЧИНОЮ (CLASS:EMPTY-MODEL
# тощо) і порожній клас НЕ скидає лічильник. Невизначений попередній клас
# (спробу перервано до класифікації) зливається з наступним.
function Get-BRAVORestoreRollbackRetryLimit { return 2 }

# StrictMode-безпечне читання (той самий ідіом, що
# Get-BRAVORestoreForcedCoveredSlot вище): стан, збережений попередньою
# версією, цього поля не має — відсутність означає "лічильник = 0", тобто
# точну попередню поведінку.
function Get-BRAVORestoreRollbackRetryCount {
    param($State)
    if ($null -eq $State) { return 0 }
    if ($null -eq $State.PSObject.Properties['RollbackRetryCount']) { return 0 }
    [int]$parsed = 0
    if ([int]::TryParse([string]$State.RollbackRetryCount, [ref]$parsed) -and $parsed -ge 0) { return $parsed }
    return 0
}

function Get-BRAVORestoreRollbackSignature {
    param($State)
    if ($null -eq $State) { return '' }
    if ($null -eq $State.PSObject.Properties['RollbackSignature']) { return '' }
    return [string]$State.RollbackSignature
}

# Write-ahead прапорець: попередня спроба стартувала, але не завершилась
# чистим результатом (мітка часу старту; порожньо/відсутньо = немає).
function Get-BRAVORestoreAttemptInProgress {
    param($State)
    if ($null -eq $State) { return $false }
    if ($null -eq $State.PSObject.Properties['RestoreAttemptInProgress']) { return $false }
    return (-not [string]::IsNullOrWhiteSpace([string]$State.RestoreAttemptInProgress))
}

# Детерміністичний fingerprint КЛАСУ збою. Без розмірів (див. вище).
# Формат: 'FILES:<f1>|<f2>||MISSING:<f1>' — '|' не може бути в імені
# файлу Windows, тож роздільники однозначні (на відміну від ';', який
# допустимий в іменах). Імена нормалізуються до нижнього регістру
# (NTFS регістронезалежна) і сортуються Ordinal. Без файлів — причина
# ('CLASS:<ПРИЧИНА>'; порожня причина -> COMPARE-FAILED), ніколи не ''.
function Get-BRAVORestoreRollbackFingerprint {
    param(
        [array]$CriticalFiles = @(),
        [AllowEmptyString()][string]$FailureClass = ''
    )
    $items = @($CriticalFiles | Where-Object { $null -ne $_ })
    if ($items.Count -eq 0) {
        $reasonToken = if ([string]::IsNullOrWhiteSpace($FailureClass)) { 'COMPARE-FAILED' } else { $FailureClass.Trim().ToUpperInvariant() }
        return "CLASS:$reasonToken"
    }
    $allNames = New-Object 'System.Collections.Generic.SortedSet[string]' ([StringComparer]::Ordinal)
    $missingNames = New-Object 'System.Collections.Generic.SortedSet[string]' ([StringComparer]::Ordinal)
    foreach ($item in $items) {
        $fileName = ([string]$item.File).ToLowerInvariant()
        [void]$allNames.Add($fileName)
        $isMissing = ($null -ne $item.PSObject.Properties['Missing']) -and [bool]$item.Missing
        if ($isMissing) { [void]$missingNames.Add($fileName) }
    }
    return ('FILES:{0}||MISSING:{1}' -f [string]::Join('|', @($allNames)), [string]::Join('|', @($missingNames)))
}

# Клас збою спроби за результатом Invoke-BRAVOModelRestoreRecovery.
# Файлові збої -> fingerprint набору; решта -> причина.
# Ненульовий код bravocmd.exe завжди веде до відкату, тож клас визначає він, а
# не набір файлів: два таймаути обривають repair у різних місцях, набір щоразу
# інший, і лічильник однакових невдач ніколи не дійшов би до ліміту.
function Get-BRAVORestoreAttemptFailureClass {
    param(
        [int]$BravocmdExitCode = 0,
        [AllowEmptyString()][string]$RollbackStatus = 'NONE',
        [bool]$HasCriticalChanges = $false,
        [bool]$IntegrityEstablished = $true,
        [array]$CriticalFiles = @(),
        [AllowEmptyString()][string]$FailureClass = ''
    )
    if ($RollbackStatus -ceq 'FAILED') { return 'CLASS:ROLLBACK-FAILED' }
    if ($BravocmdExitCode -ne 0 -and $IntegrityEstablished) { return 'CLASS:BRAVOCMD-FAILED' }
    if ($HasCriticalChanges) {
        return (Get-BRAVORestoreRollbackFingerprint -CriticalFiles $CriticalFiles -FailureClass $FailureClass)
    }
    if (-not $IntegrityEstablished) { return 'CLASS:INTEGRITY-NOT-ESTABLISHED' }
    return 'CLASS:BRAVOCMD-FAILED'
}

# ЧИСТЕ рішення про лічильник (без IO) — єдине місце арифметики.
#   Phase Evaluate : поточний стан, Blocked = Count >= Limit.
#   Phase Begin    : write-ahead ПЕРЕД bravocmd (лише автоматичний шлях;
#                    примусовий не пише write-ahead — оператор присутній).
#                    Count+1, клас не змінюється, AttemptInProgress=true.
#   Phase Failed   : підтвердження збою спроби з класом -Fingerprint.
#                    Той самий клас (або невизначений попередній) —
#                    лічильник лишається/зростає, інший клас — 1.
#                    -ForceRestore НІКОЛИ не знижує вже досягнутий ліміт:
#                    при Count >= Limit стан не змінюється (Write=false).
#   Phase Clean    : чистий успіх — повний скид.
# -StateCorrupt: лічильник невідомий -> Blocked, ліміт ніколи не знижується.
function Get-BRAVORestoreRollbackRetryDecision {
    param(
        [AllowNull()]$State,
        [ValidateSet('Evaluate', 'Begin', 'Failed', 'Clean')][string]$Phase = 'Evaluate',
        [AllowEmptyString()][string]$Fingerprint = '',
        [bool]$ForceRestore = $false,
        [bool]$StateCorrupt = $false,
        [int]$Limit = 2
    )
    $priorCount = Get-BRAVORestoreRollbackRetryCount -State $State
    $priorSignature = Get-BRAVORestoreRollbackSignature -State $State
    $priorInProgress = Get-BRAVORestoreAttemptInProgress -State $State
    $count = $priorCount
    $signature = $priorSignature
    $inProgress = $priorInProgress
    $write = $false

    if ($Phase -ceq 'Clean') {
        $count = 0
        $signature = ''
        $inProgress = $false
        $write = $true
    } elseif ($StateCorrupt) {
        $count = $Limit
        $signature = 'CORRUPT-STATE-QUARANTINED'
        $inProgress = $false
        $write = ($Phase -ceq 'Failed')
    } elseif ($Phase -ceq 'Begin') {
        if (-not $ForceRestore) {
            $count = $priorCount + 1
            $inProgress = $true
            $write = $true
        }
    } elseif ($Phase -ceq 'Failed') {
        if ($ForceRestore -and $priorCount -ge $Limit) {
            $write = $false
        } else {
            $failureClass = if ([string]::IsNullOrWhiteSpace($Fingerprint)) { 'CLASS:UNCLASSIFIED' } else { $Fingerprint }
            $sameClass = ($failureClass -ceq $priorSignature) -or ([string]::IsNullOrEmpty($priorSignature) -and $priorCount -gt 0)
            $alreadyCounted = $priorInProgress -and -not $ForceRestore
            if ($alreadyCounted) {
                $count = if ($sameClass) { $priorCount } else { 1 }
            } else {
                $count = if ($sameClass -and $priorCount -gt 0) { $priorCount + 1 } else { 1 }
            }
            $signature = $failureClass
            $inProgress = $false
            $write = $true
        }
    }
    return [pscustomobject]@{
        Phase = $Phase
        Count = [int]$count
        Signature = [string]$signature
        AttemptInProgress = [bool]$inProgress
        Blocked = [bool]($count -ge $Limit)
        Write = [bool]$write
    }
}

# Захист retention (P2-3): поки лічильник > 0 (або спробу перервано, або
# стан пошкоджено), before-only сесії не рахуються до KeepCount і не
# видаляються — інакше щонічна невдала спроба (before-архів без after)
# витісняє останню повну пару before/after.
function Test-BRAVORestoreRetentionProtectionActive {
    param([AllowNull()]$State, [bool]$StateCorrupt = $false)
    if ($StateCorrupt) { return $true }
    return [bool]((Get-BRAVORestoreRollbackRetryCount -State $State) -gt 0 -or (Get-BRAVORestoreAttemptInProgress -State $State))
}

# Копія всіх полів стану в упорядкований словник — основа read-merge-write:
# невідомі/нові поля (іншої версії BRAVO) не губляться при записі.
function ConvertTo-BRAVORestoreStateMap {
    param([AllowNull()]$State)
    $map = [ordered]@{}
    if ($null -ne $State) {
        foreach ($property in $State.PSObject.Properties) { $map[[string]$property.Name] = $property.Value }
    }
    return $map
}

function Write-BRAVORestoreState {
    param(
        [datetime]$ScheduledOccurrence,
        [string]$Status,
        [string]$Reason,
        [int]$RollbackRetryCount,
        [string]$RollbackSignature
    )
    $path = Join-Path $stateRoot 'BRAVO_RESTORE_STATE.json'
    if (-not (Test-Path -LiteralPath $stateRoot -PathType Container)) {
        [void](New-Item -ItemType Directory -Path $stateRoot -Force -ErrorAction Stop)
    }
    # Файл перезаписується цілком, а функція викликається і зі статусом
    # 'Pending' (постановка слоту на паузу), і зі 'Succeeded'. Без цього
    # переносу будь-який із них тихо стер би тижневу квоту, і планова
    # реставрація виконалась би вдруге за тиждень.
    # #438 (P2-2/P2-6): read-merge-write; пошкоджений стан спершу
    # копіюється в .corrupt-<мітка> (без копії запису немає).
    $readResult = Get-BRAVORestoreStateReadResult
    $existingStateCorrupt = ($readResult.Status -ceq 'Corrupt')
    if ($existingStateCorrupt) {
        $corruptCopyPath = Save-BRAVORestoreStateCorruptCopy -Path $path
        Write-Log -Message "restore state пошкоджено ($($readResult.Error)); копію збережено: $corruptCopyPath" -Level 'ERROR'
    }
    $existingRestoreState = $readResult.State
    $map = ConvertTo-BRAVORestoreStateMap -State $existingRestoreState
    $preservedForcedCoversSlot = Get-BRAVORestoreForcedCoveredSlot -State $existingRestoreState
    # Дата останньої успішної реставрації оновлюється САМЕ тут для
    # автоматичного шляху (Status='Succeeded'); при 'Pending' переноситься
    # попереднє значення. Примусовий шлях пише її через
    # Write-BRAVORestoreForcedOutcome.
    $lastSuccessfulRestoreAt = if ($Status -eq 'Succeeded') {
        [datetime]::Now
    } else {
        Get-BRAVORestoreLastSuccessfulAt -State $existingRestoreState
    }
    # Status='Succeeded' завжди скидає лічильник/клас/write-ahead —
    # проблему вирішено. Якщо викликач ці параметри не передав (наприклад,
    # 'Pending' при lock-skip), значення зберігається. Пошкоджений
    # попередній стан не знижує блокування: лічильник = ліміт.
    $resolvedRollbackRetryCount = if ($Status -eq 'Succeeded') {
        0
    } elseif ($PSBoundParameters.ContainsKey('RollbackRetryCount')) {
        $RollbackRetryCount
    } elseif ($existingStateCorrupt) {
        Get-BRAVORestoreRollbackRetryLimit
    } else {
        Get-BRAVORestoreRollbackRetryCount -State $existingRestoreState
    }
    $resolvedRollbackSignature = if ($Status -eq 'Succeeded') {
        ''
    } elseif ($PSBoundParameters.ContainsKey('RollbackSignature')) {
        $RollbackSignature
    } elseif ($existingStateCorrupt) {
        'CORRUPT-STATE-QUARANTINED'
    } else {
        Get-BRAVORestoreRollbackSignature -State $existingRestoreState
    }
    $resolvedAttemptInProgress = if ($Status -eq 'Succeeded') {
        $null
    } elseif ($map.Contains('RestoreAttemptInProgress')) {
        $map['RestoreAttemptInProgress']
    } else {
        $null
    }
    $map['ScheduledOccurrence'] = $ScheduledOccurrence.ToString('o')
    $map['Status'] = $Status
    $map['Reason'] = $Reason
    $map['ForcedRestoreCoversSlot'] = $(if ($null -ne $preservedForcedCoversSlot) { ([datetime]$preservedForcedCoversSlot).ToString('o') } else { $null })
    $map['LastSuccessfulRestoreAt'] = $(if ($null -ne $lastSuccessfulRestoreAt) { ([datetime]$lastSuccessfulRestoreAt).ToString('o') } else { $null })
    $map['RollbackRetryCount'] = $resolvedRollbackRetryCount
    $map['RollbackSignature'] = $resolvedRollbackSignature
    $map['RestoreAttemptInProgress'] = $resolvedAttemptInProgress
    $map['UpdatedAt'] = ([datetime]::Now).ToString('o')
    Write-BRAVOStateFileAtomic -Path $path -Text ($map | ConvertTo-Json -Depth 10)
}

# #438: запис ЛИШЕ лічильника/класу/write-ahead за рішенням
# Get-BRAVORestoreRollbackRetryDecision. ScheduledOccurrence/Status/Reason
# наявного стану НЕ чіпаються (ні в автоматичному, ні в примусовому шляху):
# 'Succeeded' слоту не можна знижувати до 'Pending' — це дало б ще одну
# автоматичну реставрацію тієї ж ночі (клас інциденту guard-а
# "recovery guard" у Main). Якщо стану ще немає, автоматичний шлях створює
# мінімальний запис (поточний слот, Status='Pending'); примусовий шлях
# (-ForceRestore) поля слоту не створює взагалі. Пошкоджений стан копіюється в
# .corrupt-<мітка> і записується з лічильником = ліміт (блок лишається).
function Write-BRAVORestoreRetryState {
    param(
        [Parameter(Mandatory = $true)][datetime]$ScheduledOccurrence,
        [Parameter(Mandatory = $true)]$Decision,
        [string]$Reason = '',
        [bool]$ForceRestore = $false
    )
    $path = Join-Path $stateRoot 'BRAVO_RESTORE_STATE.json'
    if (-not (Test-Path -LiteralPath $stateRoot -PathType Container)) {
        [void](New-Item -ItemType Directory -Path $stateRoot -Force -ErrorAction Stop)
    }
    $readResult = Get-BRAVORestoreStateReadResult
    if ($readResult.Status -ceq 'Corrupt') {
        $corruptCopyPath = Save-BRAVORestoreStateCorruptCopy -Path $path
        Write-Log -Message "restore state пошкоджено ($($readResult.Error)); копію збережено: $corruptCopyPath. Блокування автоматичної реставрації збережено." -Level 'ERROR'
    }
    $map = ConvertTo-BRAVORestoreStateMap -State $readResult.State
    # #438 (P3-4): примусовий шлях НІКОЛИ не вигадує слот: невдалий
    # -ForceRestore при відсутньому чи пошкодженому стані не пише 'Pending'
    # для планового слоту (це замовляло б автоматичну реставрацію). Відсутні
    # поля слоту (ScheduledOccurrence/Status/Reason) він створює ПОРОЖНІМИ,
    # як Write-BRAVORestoreForcedOutcome: читач v5.2.4 звертається до
    # $restoreState.Status напряму під StrictMode 2.0, і файл без цих полів
    # ламав би кожен прогін Maintenance після rollback на 5.2.4.
    if ($ForceRestore) {
        foreach ($legacyKey in @('ScheduledOccurrence', 'Status', 'Reason')) {
            if (-not $map.Contains($legacyKey)) { $map[$legacyKey] = '' }
        }
    } else {
        if (-not $map.Contains('ScheduledOccurrence')) { $map['ScheduledOccurrence'] = $ScheduledOccurrence.ToString('o') }
        if (-not $map.Contains('Status')) { $map['Status'] = 'Pending' }
        if (-not $map.Contains('Reason')) { $map['Reason'] = $Reason }
    }
    if (-not $map.Contains('ForcedRestoreCoversSlot')) { $map['ForcedRestoreCoversSlot'] = $null }
    if (-not $map.Contains('LastSuccessfulRestoreAt')) { $map['LastSuccessfulRestoreAt'] = $null }
    $map['RollbackRetryCount'] = [int]$Decision.Count
    $map['RollbackSignature'] = [string]$Decision.Signature
    $map['RestoreAttemptInProgress'] = $(if ([bool]$Decision.AttemptInProgress) { ([datetime]::Now).ToString('o') } else { $null })
    $map['UpdatedAt'] = ([datetime]::Now).ToString('o')
    Write-BRAVOStateFileAtomic -Path $path -Text ($map | ConvertTo-Json -Depth 10)
}

# #438: чесний текст про блокування (лог + Slack). Блок знімає ЛИШЕ оператор.
function Get-BRAVORestoreRetryBlockedMessage {
    param(
        [int]$Count,
        [int]$Limit,
        [bool]$StateCorrupt = $false,
        [AllowEmptyString()][string]$Signature = '',
        [bool]$Escalation = $false
    )
    if ($StateCorrupt) {
        return (
            "Автоматичну реставрацію ЗАБЛОКОВАНО: файл BRAVO_RESTORE_STATE.json існує, але не читається " +
            "(пошкоджений чи порожній), тож лічильник невдалих спроб невідомий (fail-closed, Issue #438). " +
            "Ця перевірка файл не змінює; будь-який наступний запис стану спершу зберігає копію BRAVO_RESTORE_STATE.json.corrupt-<мітка>. " +
            "Служби не зупиняються заради реставрації, модель не змінюється. ПОТРІБНА ДІЯ ОПЕРАТОРА: " +
            "блок знімає лише оператор — виправте чи видаліть файл, або запустіть реставрацію вручну " +
            "(-ForceRestore; перед записом нового стану пошкоджений файл копіюється як " +
            "BRAVO_RESTORE_STATE.json.corrupt-<мітка>)."
        )
    }
    $signatureText = if ([string]::IsNullOrWhiteSpace($Signature)) { 'невідомий' } elseif ($Signature.Length -gt 300) { $Signature.Substring(0, 300) + '...' } else { $Signature }
    $escalationText = if ($Escalation) { 'Ліміт досягнуто під час цього прогону. ' } else { '' }
    return (
        "Автоматичну реставрацію ЗАБЛОКОВАНО: $Count поспіль невдалих спроб (ліміт $Limit; клас збою: $signatureText), " +
        "Issue #438. ${escalationText}Служби не зупиняються заради реставрації, модель не змінюється. ПОТРІБНА ДІЯ ОПЕРАТОРА: " +
        "дослідити причину; блок знімає лише оператор — запустіть реставрацію вручну (-ForceRestore; " +
        "успішний запуск скидає лічильник) або обнуліть RollbackRetryCount у BRAVO_RESTORE_STATE.json " +
        "після розбору. Нова ніч, новий плановий слот чи інший набір файлів блок НЕ знімають."
    )
}

# #438: write-ahead — лічильник спроби атомарно записується НЕПОСЕРЕДНЬО
# перед bravocmd (див. блок-коментар вище). Помилка пробивається
# викликачеві, який скасовує реставрацію ДО деструктивного кроку.
function Register-BRAVORestoreAttemptBegin {
    param(
        [Parameter(Mandatory = $true)][datetime]$ScheduledOccurrence,
        [string]$Reason = '',
        [int]$Limit = 2
    )
    $readResult = Get-BRAVORestoreStateReadResult
    $stateCorrupt = ($readResult.Status -ceq 'Corrupt')
    $decision = Get-BRAVORestoreRollbackRetryDecision -State $readResult.State -Phase 'Begin' -StateCorrupt $stateCorrupt -Limit $Limit
    if (-not $decision.Write) {
        throw 'restore state пошкоджено: write-ahead лічильника неможливий (fail-closed)'
    }
    # #476: останній захист від гонитви "очікування lock". Стан читається ЗАНОВО
    # саме тут, безпосередньо перед записом лічильника: якщо інший прогін, поки
    # цей очікував lock чи архівував модель, вже вичерпав ліміт, write-ahead
    # відхиляється ДО деструктивного кроку (модель не торкнута).
    $evaluate = Get-BRAVORestoreRollbackRetryDecision -State $readResult.State -Phase 'Evaluate' -Limit $Limit
    if ($evaluate.Blocked) {
        throw "ліміт поспіль-невдалих спроб реставрації досягнуто ($($evaluate.Count)/$Limit): write-ahead відхилено (fail-closed)"
    }
    Write-BRAVORestoreRetryState -ScheduledOccurrence $ScheduledOccurrence -Decision $decision -Reason $Reason
    return $decision
}

# #438: підтвердження збою спроби з класом -Fingerprint (авто і Force).
function Register-BRAVORestoreAttemptFailure {
    param(
        [Parameter(Mandatory = $true)][datetime]$ScheduledOccurrence,
        [Parameter(Mandatory = $true)][string]$Fingerprint,
        [bool]$ForceRestore = $false,
        [string]$Reason = '',
        [int]$Limit = 2
    )
    $readResult = Get-BRAVORestoreStateReadResult
    $stateCorrupt = ($readResult.Status -ceq 'Corrupt')
    $decision = Get-BRAVORestoreRollbackRetryDecision -State $readResult.State -Phase 'Failed' -Fingerprint $Fingerprint `
        -ForceRestore $ForceRestore -StateCorrupt $stateCorrupt -Limit $Limit
    if ($decision.Write) {
        Write-BRAVORestoreRetryState -ScheduledOccurrence $ScheduledOccurrence -Decision $decision -Reason $Reason -ForceRestore $ForceRestore
    }
    return $decision
}

# #438: облік збою спроби для Main. Збій ЗАПИСУ лічильника не кидає
# виняток (інакше зовнішній catch реставрації підмінив би код завершення
# 43 на 40): ERROR + критичний алерт, код завершення лишається за
# restoreFailed. Ескалація (критичний алерт) — коли ліміт досягнуто цим
# записом.
function Invoke-BRAVORestoreAttemptFailureAccounting {
    param(
        [Parameter(Mandatory = $true)][datetime]$ScheduledOccurrence,
        [Parameter(Mandatory = $true)][string]$Fingerprint,
        [bool]$ForceRestore = $false,
        [string]$Reason = '',
        [int]$Limit = 2
    )
    $decision = $null
    try {
        $decision = Register-BRAVORestoreAttemptFailure -ScheduledOccurrence $ScheduledOccurrence -Fingerprint $Fingerprint `
            -ForceRestore $ForceRestore -Reason $Reason -Limit $Limit
    } catch {
        $accountingErrorMessage = "Не вдалося записати лічильник невдалих спроб реставрації (Issue #438) у BRAVO_RESTORE_STATE.json: $($_.Exception.Message). Код завершення не змінюється; автоматичний ліміт може не спрацювати — перевірте стан вручну."
        Write-Log -Message $accountingErrorMessage -Level 'ERROR'
        Send-SlackAlert -Message $accountingErrorMessage -IsCritical
        return $null
    }
    if ($decision.Write -and $decision.Blocked) {
        $escalationMessage = Get-BRAVORestoreRetryBlockedMessage -Count $decision.Count -Limit $Limit -Signature $decision.Signature -Escalation $true
        Write-Log -Message "КРИТИЧНО: $escalationMessage" -Level 'ERROR'
        Send-SlackAlert -Message $escalationMessage -IsCritical
    }
    return $decision
}

function Get-BRAVOTaskExecutionState {
    $path = Join-Path $stateRoot 'BRAVO_TASK_EXECUTION_STATE.json'
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { return @{} }
    try {
        $state = Get-Content -LiteralPath $path -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
        return @{ Maintenance = [string]$state.Maintenance; Backup = [string]$state.Backup }
    } catch { return @{} }
}

function Write-BRAVOTaskExecutionState {
    param([ValidateSet('Maintenance')][string]$TaskName)
    $path = Join-Path $stateRoot 'BRAVO_TASK_EXECUTION_STATE.json'
    if (-not (Test-Path -LiteralPath $stateRoot -PathType Container)) {
        [void](New-Item -ItemType Directory -Path $stateRoot -Force -ErrorAction Stop)
    }
    $state = Get-BRAVOTaskExecutionState
    $state[$TaskName] = ([datetime]::Now).ToString('o')
    Write-BRAVOStateFileAtomic -Path $path -Text ($state | ConvertTo-Json)
}



function New-MaintenanceNotificationMessage {
    param(
        [string]$Title,
        [string]$TitleEmoji,
        [timespan]$Duration,
        [string]$DurationLabel = "Тривалість виконання",
        [string[]]$StatusLines = @(),
        [string[]]$Details = @(),
        [string]$LogPath,

        # Явна канонічна NotificationSeverity. Якщо caller уже знає точну
        # severity (напр. Send-FinalReport для NotificationAlertQueue —
        # WARNING/ERROR/CRITICAL, review finding: notification-only
        # ERROR/CRITICAL не повинні "downgrade"-итись до WARNING лише
        # через спільний TitleEmoji ":warning:"), її треба передавати сюди
        # напряму — вона стає source of truth і inference з TitleEmoji/Title
        # нижче пропускається. Якщо не передано — поведінка ідентична
        # попередній (backward compatibility для наявних викликів).
        [ValidateSet("SUCCESS", "WARNING", "ERROR", "CRITICAL")]
        [string]$Severity,

        # Готові заголовок і дія (сповіщення про служби, #314). Не передано —
        # два фіксовані заголовки й типова дія, як раніше.
        [string]$Operation,
        [string]$ActionText
    )

    $hostInformation = Get-HostInformation
    # dev.19 (виправлено): ":warning:" перевіряється ПЕРШИМ. Раніше
    # "$Title -match 'УСПІШ'" мав пріоритет над TitleEmoji, тому
    # виклик Send-FinalReport з Title "... УСПІШНО З ПОПЕРЕДЖЕННЯМИ" і
    # TitleEmoji ":warning:" усе одно отримував би severity=SUCCESS
    # (Title і далі містить підрядок "УСПІШ") — суперечлива презентація:
    # ⚠️-іконка зовні, але "Дій не потрібно"/SUCCESS-набір рядків
    # усередині. Для трьох інших наявних викликів New-MaintenanceNotificationMessage
    # результат ідентичний обом порядкам (жоден не поєднує ":warning:" з
    # Title, що містить "УСПІШ").
    $severity = if ($Severity) {
        $Severity
    } elseif ($TitleEmoji -eq ":warning:") {
        "WARNING"
    } elseif ($TitleEmoji -eq ":white_check_mark:" -or $Title -match "УСПІШ") {
        "SUCCESS"
    } else {
        "CRITICAL"
    }
    $operation = if (-not [string]::IsNullOrWhiteSpace($Operation)) {
        $Operation
    } elseif ($severity -eq "SUCCESS") {
        "BRAVO MAINTENANCE — УСПІШНО"
    } else {
        "BRAVO MAINTENANCE — ПОТРІБНА ДІЯ"
    }
    $detailsTextForAction = (@($Details) -join "`n")
    $actionText = if (-not [string]::IsNullOrWhiteSpace($ActionText)) {
        $ActionText
    } elseif ($severity -eq "SUCCESS") {
        "Дій не потрібно"
    } elseif ($Title -match "місц|диск|space" -or $detailsTextForAction -match "Недостатньо вільного місця|залишилось .* потрібно мінімум") {
        "звільнити місце на проблемному диску або перевірити доступність дисків."
    } else {
        "перевірити журнал BRAVO_MAINTENANCE."
    }
    $buildIdText = if ([string]::IsNullOrWhiteSpace([string]$script:ScriptBuildId)) {
        "невідома"
    } else {
        [string]$script:ScriptBuildId
    }

    $resultLines = New-Object System.Collections.Generic.List[string]
    $nonEmptyStatusLines = @($StatusLines | Where-Object {
        -not [string]::IsNullOrWhiteSpace([string]$_)
    })
    if ($nonEmptyStatusLines.Count -gt 0) {
        foreach ($line in $nonEmptyStatusLines) {
            $resultLines.Add([string]$line)
        }
    }

    $detailLines = New-Object System.Collections.Generic.List[string]
    foreach ($detail in @($Details)) {
        foreach ($detailLine in ([string]$detail -split "\r?\n")) {
            # При копіюванні деякі клієнти додають коми до порожніх рядків.
            # Нормалізуємо їх і зберігаємо початкове маркування деталей.
            $trimmedDetail = $detailLine.Trim().TrimEnd(",").Trim()
            if (-not [string]::IsNullOrWhiteSpace($trimmedDetail)) {
                $detailLines.Add($trimmedDetail)
            }
        }
    }
    if ($detailLines.Count -gt 0) {
        $spaceDetailRendered = $false
        foreach ($detailLine in $detailLines) {
            # Подробиці про місце замінюють лише власні пояснення, а не блок
            # стану етапів: раніше після них зникало все до кінця.
            if ($detailLine -eq 'Стан етапів:') { $spaceDetailRendered = $false }
            if ($severity -ne "SUCCESS" -and
                [string]$detailLine -match 'диск\s+([A-Z]:):?\s+залишилось\s+([0-9]+([.,][0-9]+)?)\s+GB,\s+потрібно мінімум\s+([0-9]+([.,][0-9]+)?)\s+GB') {
                $driveName = [string]$Matches[1]
                $freeGb = [double](([string]$Matches[2]).Replace(',', '.'))
                $minimumGb = [double](([string]$Matches[4]).Replace(',', '.'))
                $deficitGb = [math]::Round(($minimumGb - $freeGb), 2)
                $resultLines.Add(":x: Недостатньо вільного місця на диску $driveName")
                $resultLines.Add("Потрібна дія: звільнити щонайменше $deficitGb ГБ.")
                $resultLines.Add("")
                $resultLines.Add(":floppy_disk: $driveName")
                $resultLines.Add("Вільно: $freeGb ГБ")
                $resultLines.Add("Мінімум: $minimumGb ГБ")
                $resultLines.Add("Дефіцит: $deficitGb ГБ")
                $spaceDetailRendered = $true
            } elseif (-not $spaceDetailRendered) {
                $resultLines.Add($detailLine)
            }
        }
    }

    return New-BRAVOOperatorNotificationMessage `
        -Severity $severity `
        -Operation $operation `
        -ActionText $actionText `
        -InstitutionName ([string]$script:ObjectName) `
        -HostInformation $hostInformation `
        -ResultLines $resultLines.ToArray() `
        -Timestamp (Get-Date) `
        -Duration $Duration `
        -TimestampLabel "Перевірено" `
        -ProductName "BRAVO Maintenance" `
        -Version ([string]$script:ScriptVersion) `
        -BuildId $buildIdText `
        -LogPath $LogPath `
        -LogLabel "Журнал"
}

function Get-MaintenanceMinimumFreeSpaceLines {
    $minimumLine = $null
    $minimumFreeGb = $null
    foreach ($driveLine in @($script:freeSpaceSummary)) {
        if ([string]$driveLine -match '^([A-Z]:)\s+([0-9]+([.,][0-9]+)?)\s+GB') {
            $freeGb = [double](([string]$Matches[2]).Replace(',', '.'))
            if ($null -eq $minimumFreeGb -or $freeGb -lt $minimumFreeGb) {
                $minimumFreeGb = $freeGb
                $minimumLine = "$($Matches[1]) $freeGb ГБ"
            }
        }
    }
    if ([string]::IsNullOrWhiteSpace($minimumLine)) {
        return @(":floppy_disk: Мінімальний запас: немає даних")
    }
    return @(
        ":floppy_disk: Мінімальний запас:",
        $minimumLine,
        "Порогове значення: $MIN_FREE_SPACE ГБ"
    )
}

# Компактний однорядковий варіант того самого запасу — для згрупованого
# рядка "Вільне місце" у сповіщенні (три окремі рядки погано читалися на
# мобільних). Джерело даних те саме, що Get-MaintenanceMinimumFreeSpaceLines.
function Get-MaintenanceFreeSpaceInlineText {
    $minimumLine = $null
    $minimumFreeGb = $null
    foreach ($driveLine in @($script:freeSpaceSummary)) {
        if ([string]$driveLine -match '^([A-Z]:)\s+([0-9]+([.,][0-9]+)?)\s+GB') {
            $freeGb = [double](([string]$Matches[2]).Replace(',', '.'))
            if ($null -eq $minimumFreeGb -or $freeGb -lt $minimumFreeGb) {
                $minimumFreeGb = $freeGb
                $minimumLine = "$($Matches[1]) $freeGb ГБ"
            }
        }
    }
    if ([string]::IsNullOrWhiteSpace($minimumLine)) {
        return "запас: немає даних"
    }
    return ":floppy_disk: $minimumLine · поріг: $MIN_FREE_SPACE ГБ"
}

# Блок "Стан етапів" сповіщення. Джерело істини —
# ФАКТИЧНІ статуси етапів ($script:BRAVOMaintenanceStepLog), а не
# конфігураційні прапорці: саме через прапорці збійний етап (Trace) раніше
# показувався ✅ і оператор не бачив причини попередження.
#
# Показується КОЖЕН етап (вимога власника 2026-12-23): пропущений — із
# причиною, а той, до якого прогін не дійшов, — як «не виконано». Інакше за
# помилки одного етапу стан решти невідомий. Для не-OK етапу деталь беремо з
# самого етапу (там причина), а не декоративний текст успіху.
function New-BRAVOMaintenanceCompletedLines {
    param(
        [string]$LastRestoreText,
        [string]$FreeSpaceInlineText,
        [string]$TraceCountText,
        [string]$ExchangeCountText,
        # Етап, що саме зараз зазнав збою і ще не має запису в журналі
        # (негайне сповіщення про місце надсилається до запису етапу).
        [string]$FailingStepName,
        [string]$FailingStepDetails
    )

    $statusEmoji = @{ 'OK' = ':white_check_mark:'; 'WARN' = ':warning:'; 'FAIL' = ':x:'; 'SKIPPED' = ':fast_forward:' }
    # Порядок = порядок виконання; Steps — імена етапів, що покривають пункт
    # (гірший статус серед них перемагає: FAIL > WARN > OK).
    $map = @(
        @{ Label = 'Зупинка служб'; Steps = @('Зупинка служб'); OkDetail = 'виконано' }
        @{ Label = 'Реставрація'; Steps = @('Реставрація моделі'); OkDetail = 'за планом' }
        @{ Label = '.md-файли'; Steps = @('Перевірка розмірів .md'); OkDetail = 'перевірено' }
        @{ Label = 'Інтервали ID'; Steps = @('Контроль діапазонів ID'); OkDetail = 'у нормі' }
        @{ Label = 'Trace'; Steps = @('Обробка trace і логів'); OkDetail = $null }
        # Окремий рядок: спільний ховав, що саме не вдалося, обробка чи передача.
        @{ Label = 'Trace: архів і SFTP'; Steps = @('Trace: добовий архів і SFTP'); OkDetail = 'виконано' }
        @{ Label = 'Очистка'; Steps = @('Очистка старих даних/логів'); OkDetail = 'виконано' }
        @{ Label = 'Вільне місце'; Steps = @('Перевірка вільного місця'); OkDetail = 'достатньо' }
    )

    $lines = New-Object System.Collections.Generic.List[string]
    $problems = New-Object System.Collections.Generic.List[string]
    $lines.Add('Стан етапів:')

    foreach ($item in $map) {
        $worst = $null
        # Пропуск — кандидат нижчого рангу: реальний OK/WARN/FAIL
        # будь-якого з Steps завжди його перекриває.
        $skippedFallback = $null
        foreach ($stepName in @($item.Steps)) {
            $outcome = Get-BRAVOMaintenanceStepOutcome -Name $stepName
            if ($null -eq $outcome) { continue }
            if ([string]$outcome.Status -eq 'SKIPPED') {
                if ($null -eq $skippedFallback) { $skippedFallback = $outcome }
                continue
            }
            $rank = switch ([string]$outcome.Status) { 'FAIL' { 3 } 'WARN' { 2 } default { 1 } }
            $worstRank = if ($null -eq $worst) { 0 } else {
                switch ([string]$worst.Status) { 'FAIL' { 3 } 'WARN' { 2 } default { 1 } }
            }
            if ($rank -ge $worstRank) { $worst = $outcome }
        }
        if ($null -eq $worst) { $worst = $skippedFallback }
        if ($null -eq $worst) {
            $worst = if (-not [string]::IsNullOrWhiteSpace($FailingStepName) -and @($item.Steps) -contains $FailingStepName) {
                [pscustomobject]@{ Status = 'FAIL'; Details = $FailingStepDetails }
            } else {
                [pscustomobject]@{ Status = 'SKIPPED'; Details = 'не виконано' }
            }
        }

        $status = [string]$worst.Status
        $detail = if ($status -eq 'OK') {
            switch ([string]$item.Label) {
                'Trace' { if ([string]::IsNullOrWhiteSpace($TraceCountText)) { 'оброблено' } else { "оброблено $TraceCountText" } }
                default { [string]$item.OkDetail }
            }
        } elseif (-not [string]::IsNullOrWhiteSpace([string]$worst.Details)) {
            [string]$worst.Details
        } elseif ($status -eq 'SKIPPED') {
            'пропущено'
        } else {
            'перевірте журнал'
        }

        # Групування пов'язаних даних в один рядок (окремі рядки погано
        # читалися на мобільних).
        if ([string]$item.Label -eq 'Реставрація' -and -not [string]::IsNullOrWhiteSpace($LastRestoreText)) {
            $detail = "$detail · :arrows_counterclockwise: остання: $LastRestoreText"
        }
        if ([string]$item.Label -eq 'Вільне місце' -and -not [string]::IsNullOrWhiteSpace($FreeSpaceInlineText)) {
            $detail = "$detail · $FreeSpaceInlineText"
        }

        $emoji = [string]$statusEmoji[$status]
        $lines.Add("$emoji $($item.Label) — $detail")
    }

    if (-not [string]::IsNullOrWhiteSpace($ExchangeCountText)) {
        $lines.Add(":white_check_mark: exchangAPI — оброблено $ExchangeCountText")
    }

    # Проблемні етапи, яких НЕМАЄ у списку вище (зупинка/відновлення служб,
    # архівація після maintenance тощо) — щоб жодна причина попередження не
    # лишилась невидимою. Етапи зі списку не дублюються: вони вже показані
    # з ❌/⚠️ і причиною.
    # Hashtable, а не -contains над колекціями: під Set-StrictMode PS 5.1
    # порівняння List/масивів різних типів дає "Argument types do not match".
    $mappedStepNames = @{}
    foreach ($item in $map) {
        foreach ($stepName in @($item.Steps)) { $mappedStepNames[[string]$stepName] = $true }
    }
    $reportedProblemNames = @{}
    for ($logIndex = 0; $logIndex -lt $script:BRAVOMaintenanceStepLog.Count; $logIndex++) {
        $entry = $script:BRAVOMaintenanceStepLog[$logIndex]
        $entryStatus = [string]$entry.Status
        if ($entryStatus -ne 'FAIL' -and $entryStatus -ne 'WARN') { continue }
        $entryName = [string]$entry.Name
        if ($mappedStepNames.ContainsKey($entryName)) { continue }
        if ($reportedProblemNames.ContainsKey($entryName)) { continue }
        $reportedProblemNames[$entryName] = $true
        $entryDetail = if (-not [string]::IsNullOrWhiteSpace([string]$entry.Details)) {
            [string]$entry.Details
        } else {
            'перевірте журнал'
        }
        $problems.Add("$([string]$statusEmoji[$entryStatus]) $entryName — $entryDetail")
    }
    # Решта етапів поза списком (директорії, архівація після maintenance,
    # автовимкнення тощо) — теж зі станом, останнім за журналом.
    $listedOtherNames = @{}
    for ($logIndex = 0; $logIndex -lt $script:BRAVOMaintenanceStepLog.Count; $logIndex++) {
        $entryName = [string]$script:BRAVOMaintenanceStepLog[$logIndex].Name
        if ($mappedStepNames.ContainsKey($entryName) -or $reportedProblemNames.ContainsKey($entryName) -or
            $listedOtherNames.ContainsKey($entryName)) { continue }
        $listedOtherNames[$entryName] = $true
        $entry = Get-BRAVOMaintenanceStepOutcome -Name $entryName
        $entryLine = "$([string]$statusEmoji[[string]$entry.Status]) $entryName"
        if (-not [string]::IsNullOrWhiteSpace([string]$entry.Details)) { $entryLine += " — $([string]$entry.Details)" }
        $lines.Add($entryLine)
    }
    # Служби, які прогін не дійшов відновити, — теж явно.
    if (-not $reportedProblemNames.ContainsKey('Відновлення стану служб') -and
        -not $listedOtherNames.ContainsKey('Відновлення стану служб')) {
        $lines.Add("$([string]$statusEmoji['SKIPPED']) Відновлення стану служб — не виконано")
    }
    if ($problems.Count -gt 0) {
        # Порожні рядки рендерер сповіщення відкидає, тому заголовок блоку
        # виділяється власним маркером, а не відступом.
        $lines.Add(":mag: Також потребує уваги:")
        foreach ($problem in $problems) { $lines.Add($problem) }
    }
    return $lines.ToArray()
}

# Стан етапів для негайних і дострокових сповіщень: прогін ще не дійшов до
# Send-FinalReport, тож даних фінального звіту може не бути. Збій побудови
# блоку не забирає саме сповіщення і не додає WARNING (змінив би код завершення).
function Get-BRAVOMaintenanceInterimStageLines {
    param([string]$FailingStepName, [string]$FailingStepDetails)

    # Профіль -RecoverServices етапів обслуговування не має: «не виконано»
    # біля кожного було б неправдою.
    if ([bool](Get-Variable -Name RecoverServices -ValueOnly -ErrorAction SilentlyContinue)) { return @() }
    try {
        return @(New-BRAVOMaintenanceCompletedLines -FailingStepName $FailingStepName -FailingStepDetails $FailingStepDetails)
    } catch {
        Write-Log "Не вдалося додати стан етапів до сповіщення: $($_.Exception.Message)" -Level "INFO"
        return @()
    }
}

function Invoke-NotificationWebhook {
    param(
        [string]$Message,
        [Parameter(Mandatory = $true)][string]$WebhookUrl
    )

    try {
        $outboundMessages = ConvertTo-BRAVONotificationPayloadText -Provider $NotificationProvider -Message $Message -OmittedContext "Maintenance"
        Send-BRAVONotificationChunks `
            -Provider $NotificationProvider `
            -WebhookUrl $WebhookUrl `
            -MessageChunks $outboundMessages `
            -TimeoutSeconds $NotificationRequestTimeoutSeconds
    } catch {
        $webhookError = $_.Exception.Message
        if ($webhookError -match "SSL/TLS|secure channel|защищенн|захищен") {
            throw "Не вдалося встановити TLS 1.2 з $NotificationProviderDisplayName. " +
                "На Windows $([Environment]::OSVersion.Version) перевірте оновлення Schannel, " +
                ".NET Framework і підтримку сучасних TLS-шифрів. Початкова помилка: $webhookError"
        }
        throw
    }
}

# Функція підготовки повідомлень для вибраного каналу.
function Send-SlackAlert {
    param(
        [string]$Message,
        [switch]$IsCritical,
        # Необов'язковий параметр: NotificationSeverity (маршрутизація —
        # який канал, GENERAL чи ALERTS, і чи гарантована доставка в
        # errors_only) — ОКРЕМЕ поняття від OperationSeverity
        # ($script:criticalErrorOccurred, що керує exit code Maintenance).
        # Якщо -Severity не передано, поведінка ідентична попередній: severity
        # виводиться з -IsCritical/$isSpaceError, як і раніше. -Severity САМА
        # ПО СОБІ ніколи не встановлює $script:criticalErrorOccurred — це
        # й дозволяє гарантувати доставку в ALERTS під errors_only (напр.
        # Send-SlackAlert -Message $x -Severity WARNING, без -IsCritical),
        # не перетворюючи операцію на critical.
        [ValidateSet("SUCCESS", "WARNING", "ERROR", "CRITICAL")]
        [string]$Severity
    )

    # Перевірка режиму "none" - повне вимкнення всіх повідомлень
    if ($script:SlackMode -eq "none") {
        return
    }

    # Автоматично визначаємо критичність для помилок місця
    $isSpaceError = $Message -match (
        "Недостатньо вільного місця|не вистачає місця|" +
        "Помилка перевірки місця|Локальні диски типу Fixed|" +
        "Шлях .* не існує або недоступний"
    )

    $effectiveSeverity = if ($Severity) {
        $Severity
    } elseif ($IsCritical -or $isSpaceError) {
        "CRITICAL"
    } else {
        "SUCCESS"
    }

    if ($IsCritical -or $isSpaceError) {
        # OperationSeverity ($script:criticalErrorOccurred) — керується
        # виключно -IsCritical/$isSpaceError, так само як і раніше;
        # -Severity на це НЕ впливає.
        $script:CriticalErrors = $true
        $script:criticalErrorOccurred = $true
    }

    if ($effectiveSeverity -eq "SUCCESS") {
        # 5.2.1: SUCCESS-гілка НЕ надсилає окремих повідомлень — покрокові
        # інформаційні статуси представлені підсумковим Send-FinalReport
        # (один звіт на прогін). Раніше тут стояв $script:SlackMessageBuffer,
        # який лише накопичував повідомлення і НІКОЛИ не читався (мовчазна
        # втрата) — буфер видалено; аудит показав, що 6 із 7 викликів цієї
        # гілки насправді були ERROR-сценаріями і переведені на -IsCritical.
        return
    }

    # WARNING/ERROR/CRITICAL: маршрутизація (GENERAL/ALERTS) — виключно
    # через централізований Resolve-BRAVONotificationRoute. Для викликів
    # без -Severity (effectiveSeverity=CRITICAL, виведений з -IsCritical/
    # $isSpaceError) це функціонально еквівалентно старій перевірці
    # "SlackMode -eq errors_only -or -eq all" (яка тут завжди була true,
    # оскільки mode=none вже вийшов на початку функції). Для нового шляху
    # -Severity WARNING/ERROR (без -IsCritical) це дозволяє гарантовану
    # доставку в ALERTS під errors_only без побічного впливу на
    # OperationSeverity вище.
    $notificationRoute = Resolve-BRAVONotificationRoute `
        -Severity $effectiveSeverity `
        -NotificationMode $script:SlackMode `
        -RoutingTable $bravoSettings.NotificationRouting
    if ($notificationRoute -eq "none") {
        return
    }

    # F4/#481: текст алерта проходить єдиний egress-шар ПІСЛЯ $isSpaceError
    # та ПІСЛЯ ранніх виходів (SUCCESS/route=none: без зайвих CredRead)
    # (регекс працює на сирому локальному тексті) і ДО будь-якої черги
    # (CriticalErrorsList, NotificationAlertQueue) та негайної відправки:
    # у чергах, а отже й у Send-FinalReport, лежить уже замаскований текст.
    # У ізольованому харнесі без Logging — заглушка, а не сирий текст.
    if (-not [string]::IsNullOrEmpty($Message)) {
        if ($null -ne (Get-Command -Name Protect-BRAVOEgressText -ErrorAction SilentlyContinue)) {
            $Message = (Protect-BRAVOEgressText -Text $Message -Channel 'maintenance/alert').Text
        } else {
            $Message = '[деталі приховано: маскування секретів не вдалося — див. журнал BRAVO на сервері]'
        }
    }

    if ($isSpaceError) {
        # Для помилок місця - негайна відправка (незмінно для legacy
        # -IsCritical/дефолтного шляху — effectiveSeverity=CRITICAL, той
        # самий Title/TitleEmoji, що й завжди). Якщо викликач явно передав
        # -Severity (WARNING/ERROR, без -IsCritical) для повідомлення, яке
        # ЗБІГАЄТЬСЯ з space-error регексом — Title/TitleEmoji/-Severity
        # узгоджені з effectiveSeverity, а не жорстко CRITICAL.
        $spaceErrorTitleEmoji = switch ($effectiveSeverity) {
            "WARNING" { ":warning:" }
            "ERROR" { ":x:" }
            default { ":rotating_light:" }
        }
        $spaceErrorTitle = if ($effectiveSeverity -eq "CRITICAL") {
            "КРИТИЧНА ПОМИЛКА ОБСЛУГОВУВАННЯ"
        } else {
            "ПОМИЛКА ОБСЛУГОВУВАННЯ"
        }
        try {
            $outboundMessage = New-MaintenanceNotificationMessage `
                -Title $spaceErrorTitle `
                -TitleEmoji $spaceErrorTitleEmoji `
                -Severity $effectiveSeverity `
                -Duration ((Get-Date) - $script:ScriptStartTime) `
                -Details (@($Message) + @(Get-BRAVOMaintenanceInterimStageLines `
                    -FailingStepName 'Перевірка вільного місця' `
                    -FailingStepDetails 'недостатньо місця або диск недоступний')) `
                -LogPath $LOG_FILE
            Invoke-NotificationWebhook -Message $outboundMessage -WebhookUrl $script:NotificationWebhookUrls[$notificationRoute]
            Write-Log "Критичне повідомлення (помилки місця) відправлено в $NotificationProviderDisplayName" -Level "INFO"
        }
        catch {
            Write-Log "ПОМИЛКА негайної відправки: $($_.Exception.Message)" -Level "ERROR"
        }
    }
    elseif ($IsCritical) {
        # Фактична execution-critical подія — та сама черга, що й раніше,
        # без жодної зміни (CriticalErrorsList лишається виключно для
        # -IsCritical, review finding #2).
        $script:CriticalErrorsList.Add($Message)
    }
    else {
        # Notification-only WARNING/ERROR (-Severity, без -IsCritical) —
        # окрема черга: NotificationSeverity лишається WARNING/ERROR аж до
        # Send-FinalReport, не "успадковує" CRITICAL-презентацію
        # CriticalErrorsList.
        $script:NotificationAlertQueue.Add([pscustomobject]@{
            Severity = $effectiveSeverity
            Message = $Message
        })
    }
}

# #299: ранні виходи (recovery guard, збій quiescence-маркера, цілісність
# інструментів, lock) і необроблені винятки не доходять до Send-FinalReport,
# тож накопичені Send-SlackAlert -IsCritical раніше губилися. Ця функція
# одразу надсилає ще не доставлені записи CriticalErrorsList і
# NotificationAlertQueue одним повідомленням. Ідемпотентна: повторний виклик
# (явний перед виходом + страховка у спільному finally) нічого не дублює.
# Під StrictMode може викликатися до ініціалізації сповіщень (дуже ранній
# exit) — тоді просто нічого не робить.
function Send-BRAVOMaintenanceEarlyExitAlerts {
    param(
        [Parameter(Mandatory = $true)][string]$Reason
    )

    $slackModeVariable = Get-Variable -Name SlackMode -Scope Script -ErrorAction SilentlyContinue
    $criticalListVariable = Get-Variable -Name CriticalErrorsList -Scope Script -ErrorAction SilentlyContinue
    $alertQueueVariable = Get-Variable -Name NotificationAlertQueue -Scope Script -ErrorAction SilentlyContinue
    if ($null -eq $slackModeVariable -or $null -eq $criticalListVariable -or $null -eq $alertQueueVariable -or
        $null -eq $criticalListVariable.Value -or $null -eq $alertQueueVariable.Value) {
        return
    }
    if ([string]$slackModeVariable.Value -eq "none") {
        return
    }

    $deliveredCriticalCount = Get-Variable -Name maintenanceDeliveredCriticalAlertCount -Scope Script -ValueOnly -ErrorAction SilentlyContinue
    if ($null -eq $deliveredCriticalCount) { $deliveredCriticalCount = 0 }
    $deliveredQueueCount = Get-Variable -Name maintenanceDeliveredAlertQueueCount -Scope Script -ValueOnly -ErrorAction SilentlyContinue
    if ($null -eq $deliveredQueueCount) { $deliveredQueueCount = 0 }

    $criticalList = $criticalListVariable.Value
    $alertQueue = $alertQueueVariable.Value
    $pendingCritical = New-Object 'System.Collections.Generic.List[string]'
    for ($criticalIndex = [int]$deliveredCriticalCount; $criticalIndex -lt $criticalList.Count; $criticalIndex++) {
        $pendingCritical.Add([string]$criticalList[$criticalIndex])
    }
    $pendingQueue = New-Object 'System.Collections.Generic.List[object]'
    for ($queueIndex = [int]$deliveredQueueCount; $queueIndex -lt $alertQueue.Count; $queueIndex++) {
        $pendingQueue.Add($alertQueue[$queueIndex])
    }
    if ($pendingCritical.Count -eq 0 -and $pendingQueue.Count -eq 0) {
        return
    }

    # Позначаємо доставленим до спроби: збій webhook не має призводити до
    # повторної відправки того самого тексту зі страховки у finally.
    $script:maintenanceDeliveredCriticalAlertCount = $criticalList.Count
    $script:maintenanceDeliveredAlertQueueCount = $alertQueue.Count

    $queuedSeverities = @($pendingQueue | ForEach-Object { [string]$_.Severity })
    $earlyExitSeverity = if ($pendingCritical.Count -gt 0 -or $queuedSeverities -contains "CRITICAL") {
        "CRITICAL"
    } elseif ($queuedSeverities -contains "ERROR") {
        "ERROR"
    } else {
        "WARNING"
    }
    $earlyExitTitleEmoji = switch ($earlyExitSeverity) {
        "CRITICAL" { ":rotating_light:" }
        "ERROR" { ":x:" }
        default { ":warning:" }
    }
    $earlyExitDetails = @($pendingCritical.ToArray()) +
        @($pendingQueue | ForEach-Object { [string]$_.Message }) +
        @("Обслуговування завершено достроково: $Reason") +
        @(Get-BRAVOMaintenanceInterimStageLines)

    try {
        $notificationRoute = Resolve-BRAVONotificationRoute `
            -Severity $earlyExitSeverity `
            -NotificationMode $script:SlackMode `
            -RoutingTable $bravoSettings.NotificationRouting
        if ($notificationRoute -eq "none") {
            return
        }
        $earlyExitMessage = New-MaintenanceNotificationMessage `
            -Title "ОБСЛУГОВУВАННЯ ПЕРЕРВАНО" `
            -TitleEmoji $earlyExitTitleEmoji `
            -Severity $earlyExitSeverity `
            -Duration ((Get-Date) - $script:ScriptStartTime) `
            -Details $earlyExitDetails `
            -LogPath $LOG_FILE
        Invoke-NotificationWebhook -Message $earlyExitMessage -WebhookUrl $script:NotificationWebhookUrls[$notificationRoute]
        Write-Log "Сповіщення про дострокове завершення ($Reason) відправлено в $NotificationProviderDisplayName" -Level "INFO"
    }
    catch {
        Write-Log "ПОМИЛКА відправки сповіщення про дострокове завершення ($Reason): $($_.Exception.Message)" -Level "ERROR"
    }
}

# #299: плановий прогін пропущено повністю (lock) — оператор має дізнатися
# одразу: ERROR (прогін не стає critical, код завершення не змінюється).
# Recovery-тик лише логує: він повторюється за розкладом, і алерт на кожен
# тик був би шумом.
function Send-BRAVOMaintenanceSkippedRunAlert {
    param(
        [Parameter(Mandatory = $true)][string]$Message,
        [Parameter(Mandatory = $true)][string]$Reason,
        [switch]$RecoveryTick
    )

    if ($RecoveryTick) {
        return
    }
    Send-SlackAlert -Message "Плановий прогін обслуговування пропущено, нічого не виконано. $Message" -Severity "ERROR"
    Send-BRAVOMaintenanceEarlyExitAlerts -Reason $Reason
}

# Bounded-очікування появи файла контролю діапазонів ID після запуску
# служби BRAVO. Служба створює range_id_log.json асинхронно вже після
# старту, тому одразу після Start-Service (особливо перший старт після
# реставрації) файл може ще не існувати — одноразова перевірка давала
# false WARNING. Цикл жорстко обмежений дедлайном (без нескінченних
# циклів); проміжні стани — лише INFO (жодного WARNING звідси: фінальний
# WARNING за таймаутом формує Test-RangeIdUsage нижче, рівно один раз).
# Якщо файл уже існує — повертається одразу, без жодної затримки.
function Wait-BRAVORangeIdLogFile {
    param(
        [string]$Path,
        [int]$TimeoutSeconds,
        [int]$IntervalSeconds = 5
    )

    if (Test-Path -LiteralPath $Path -PathType Leaf) {
        return $true
    }
    if ($TimeoutSeconds -le 0) {
        return $false
    }

    Write-Log -Message "Файл контролю діапазонів ID ще не створено службою BRAVO; очікування до $TimeoutSeconds сек. (інтервал $IntervalSeconds сек.): $Path" -Level "INFO"
    $waitStartedAt = Get-Date
    $deadline = $waitStartedAt.AddSeconds($TimeoutSeconds)
    $interval = [Math]::Max(1, $IntervalSeconds)
    while ((Get-Date) -lt $deadline) {
        # TimeoutSeconds — справжня верхня межа: кожен sleep обмежується
        # залишком бюджету, інакше останній повний інтервал міг би
        # перевищити дедлайн на величину до IntervalSeconds.
        $remainingSeconds = ($deadline - (Get-Date)).TotalSeconds
        if ($remainingSeconds -le 0) { break }
        $sleepSeconds = [Math]::Min($interval, [Math]::Max(1, [int][Math]::Ceiling($remainingSeconds)))
        Start-Sleep -Seconds $sleepSeconds
        if (Test-Path -LiteralPath $Path -PathType Leaf) {
            $waitedSeconds = [int][Math]::Ceiling(((Get-Date) - $waitStartedAt).TotalSeconds)
            Write-Log -Message "Файл контролю діапазонів ID з'явився через $waitedSeconds сек. після запуску BRAVO: $Path" -Level "INFO"
            return $true
        }
    }
    return $false
}

# Перевірка заповнення діапазонів ID за даними служби BRAVO
function Test-RangeIdUsage {
    param(
        [string]$Path,
        [double]$ThresholdPercent,
        # > 0 — call-site уже виконав bounded-очікування файла після запуску
        # служби BRAVO (Wait-BRAVORangeIdLogFile) і не дочекався; WARNING
        # тоді пояснює таймаут очікування, а не просто "не знайдено".
        [int]$WaitedForFileSeconds = 0
    )

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        $missingLabel = if ($WaitedForFileSeconds -gt 0) {
            "Файл контролю діапазонів ID не з'явився протягом $WaitedForFileSeconds сек. після запуску BRAVO"
        } else {
            "Файл контролю діапазонів ID не знайдено"
        }
        $errorMessage = "${missingLabel}: $Path"
        # dev.15: -NoConsole — виклик кроку нижче й так друкує Reason як
        # Details під рядком [N/8] (WARN), тому голий Write-Log у консоль
        # був би тим самим повідомленням удруге. LOG-файл і сповіщення
        # (Send-SlackAlert -IsCritical, errors_only) лишаються незмінними.
        Write-Log $errorMessage -Level "WARNING" -NoConsole
        # Без вихідного файла неможливо підтвердити стан ID-інтервалів.
        # Критичний статус забезпечує сповіщення і в режимі errors_only.
        Send-SlackAlert -Message $errorMessage -IsCritical
        # Details під кроком — два рядки (мітка + шлях окремо), а не один
        # довгий рядок; LOG/Slack і далі отримують односрядковий $errorMessage.
        return [pscustomobject]@{
            HasIssue = $true
            Reason = "${missingLabel}:`n$Path"
        }
    }

    $rangeData = $null
    $readError = $null
    $detectedEncoding = $null

    for ($attempt = 1; $attempt -le 3; $attempt++) {
        try {
            $bytes = [System.IO.File]::ReadAllBytes($Path)
            try {
                $utf8Strict = New-Object System.Text.UTF8Encoding($false, $true)
                $jsonText = $utf8Strict.GetString($bytes)
                $detectedEncoding = "UTF-8"
            } catch {
                $jsonText = [System.Text.Encoding]::GetEncoding(1251).GetString($bytes)
                $detectedEncoding = "Windows-1251"
            }

            $jsonText = $jsonText.TrimStart([char]0xFEFF)
            $rangeData = $jsonText | ConvertFrom-BRAVOJson
            $readError = $null
            break
        } catch {
            $readError = $_
            if ($attempt -lt 3) {
                Start-Sleep -Seconds 1
            }
        }
    }

    if ($readError -or -not $rangeData) {
        $readErrorMessage = "Не вдалося прочитати файл контролю діапазонів ID '$Path': $($readError.Exception.Message)"
        Write-Log $readErrorMessage -Level "WARNING" -NoConsole
        return [pscustomobject]@{ HasIssue = $true; Reason = $readErrorMessage }
    }

    $rangeEntries = @()
    foreach ($sectionName in @("critical", "warning_client", "warning_server", "info")) {
        $section = $rangeData.PSObject.Properties[$sectionName]
        if ($section) {
            $rangeEntries += @($section.Value)
        }
    }

    $exceededRanges = @()
    $seenRanges = @{}
    foreach ($entry in $rangeEntries) {
        if ($null -eq $entry -or
            $null -eq $entry.PSObject.Properties['file'] -or
            $null -eq $entry.PSObject.Properties['filled']) {
            continue
        }

        try {
            $filledPercent = [System.Convert]::ToDouble($entry.filled, [System.Globalization.CultureInfo]::InvariantCulture)
        } catch {
            Write-Log "Некоректне значення filled для '$($entry.file)' у файлі $Path" -Level "WARNING"
            continue
        }

        if ($filledPercent -gt $ThresholdPercent) {
            $rangeName = [string]$entry.file
            $rangeKey = "$rangeName|$filledPercent"
            if (-not $seenRanges.ContainsKey($rangeKey)) {
                $seenRanges[$rangeKey] = $true
                $exceededRanges += [PSCustomObject]@{
                    Name = $rangeName
                    Percent = $filledPercent
                }
            }
        }
    }

    if ($exceededRanges.Count -eq 0) {
        Write-Log "Діапазони ID не перевищують поріг $($ThresholdPercent)% (файл: $Path, кодування: $detectedEncoding)" -Level "INFO"
        return [pscustomobject]@{ HasIssue = $false; Reason = $null }
    }

    $thresholdText = $ThresholdPercent.ToString("0.##", [System.Globalization.CultureInfo]::InvariantCulture)
    $alertLines = $exceededRanges |
        Sort-Object Percent -Descending |
        ForEach-Object {
            $percentText = $_.Percent.ToString("0.##", [System.Globalization.CultureInfo]::InvariantCulture)
            "- $($_.Name): ${percentText}%"
        }

    $sourceFileName = [System.IO.Path]::GetFileName($Path)
    # `time` необов'язкове: під StrictMode 2.0 пряме $rangeData.time для
    # відсутньої властивості кидає виняток (обрив нічного прогону), тому
    # читаємо через PSObject.Properties, як і решту полів.
    $rangeTimeProperty = $rangeData.PSObject.Properties['time']
    $rangeTime = if ($rangeTimeProperty) { $rangeTimeProperty.Value } else { $null }
    $message = "Перевищено поріг використання діапазонів ID (${thresholdText}%):`n$($alertLines -join "`n")"
    $message += "`nФайл: $sourceFileName"
    if ($rangeTime) {
        $message += "`nЧас оновлення даних: $rangeTime"
    }

    # Повний перелік діапазонів — у журналі; операторський alert —
    # count + канонічна вибірка прикладів (compact notification).
    $rangeAlertCompactLines = @(
        "Перевищено поріг використання діапазонів ID (${thresholdText}%): $(Format-BRAVOUkrainianCount -Count $exceededRanges.Count -One 'діапазон' -Few 'діапазони' -Many 'діапазонів')."
        ''
    ) + @(Format-BRAVONotificationListSummary `
        -ExampleLines @($alertLines | ForEach-Object { ([string]$_).TrimStart('-', ' ') }) `
        -TotalCount $exceededRanges.Count `
        -RemainderNounOne 'діапазон' -RemainderNounFew 'діапазони' -RemainderNounMany 'діапазонів') + @(
        ''
        "Файл: $sourceFileName"
    )
    if ($rangeTime) {
        $rangeAlertCompactLines += "Час оновлення даних: $rangeTime"
    }

    Write-Log $message -Level "WARNING" -NoConsole
    Send-SlackAlert -Message ($rangeAlertCompactLines -join "`n") -IsCritical
    $exceededSummary = "перевищено поріг {0}%: {1}" -f $thresholdText, ($exceededRanges.Count)
    return [pscustomobject]@{ HasIssue = $true; Reason = $exceededSummary }
}

# Функція форматування виводу команд
function Format-CommandOutput {
    param([string]$Output)
    return "`n" + ($Output -replace "`r?`n", "`n    ") + "`n"
}

# Функція форматування розміру файлу
function Format-FileSize {
    param([long]$size)
    switch ($size) {
        { $_ -ge 1GB } { return "{0:N2} ГБ" -f ($size / 1GB) }
        { $_ -ge 1MB } { return "{0:N2} МБ" -f ($size / 1MB) }
        { $_ -ge 1KB } { return "{0:N2} КБ" -f ($size / 1KB) }
        default { return "$size байт" }
    }
}

# ===== РОТАЦІЯ ПРОГРАМНИХ ЖУРНАЛІВ =====
# Спільний механізм для BRAVO Trace, exchangAPI, Apache і BRAVO Web
# application logs: одна нумерація, одна перевірка результату переміщення,
# один формат журналювання. Раніше кожен компонент мав власну копію циклу
# переміщення — і саме тому вони розійшлися в поведінці: exchangAPI
# перезаписував файл призначення (-Force з тим самим іменем), Trace
# нумерував як _000001, а джерела шукались за здогадками відносно LIMSRoot.
#
# Функції навмисно не читають ані script-scope змінні, ані Write-Log:
# retry-політика й журналювання приходять параметрами. Це те, що робить їх
# перевіряними в BRAVO_SELF_TEST.ps1 на справжніх файлах у тимчасовому
# каталозі, а не лише текстовим пошуком по вихідному коду.

function Write-BRAVOLogRotationMessage {
    param(
        [AllowNull()][scriptblock]$Logger,
        [string]$Message,
        [string]$Level = "INFO"
    )

    if ($null -ne $Logger) {
        # [void] обов'язковий: функції ротації повертають об'єкт-підсумок
        # через конвеєр, тому будь-який вихід журнального адаптера домішався
        # б до результату й перетворив підсумок на масив.
        [void](& $Logger $Message $Level)
    }
}

function Get-BRAVONextLogSequence {
    # MAX(існуючих) + 1, а НЕ перший вільний номер: пропуск у нумерації
    # (файл видалили вручну, каталог частково заархівували) не має
    # перевикористовуватись — інакше новий журнал отримає ім'я, яке в
    # історії вже означало іншу подію, і порядок імен перестане
    # відповідати порядку записів.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$DestinationDirectory,
        [Parameter(Mandatory = $true)][string]$BaseName,
        [string]$Extension = ""
    )

    if (-not (Test-Path -LiteralPath $DestinationDirectory -PathType Container)) {
        return 1
    }

    # Regex.Escape обов'язковий з обох боків: і BaseName ("ssl_error",
    # "exchangAPI"), і Extension (".out") містять символи, які інакше
    # тлумачаться як метасимволи регулярного виразу.
    $sequencePattern = '^' + [regex]::Escape($BaseName) + '_(\d+)' + [regex]::Escape($Extension) + '$'
    $maxSequence = 0
    foreach ($existingFile in @(Get-BRAVOFiles -LiteralPath $DestinationDirectory)) {
        $sequenceMatch = [regex]::Match(
            $existingFile.Name,
            $sequencePattern,
            [System.Text.RegularExpressions.RegexOptions]::IgnoreCase
        )
        if (-not $sequenceMatch.Success) {
            continue
        }
        $parsedSequence = 0
        # TryParse, а не [int]: номер із занадто довгих цифр (пошкоджене
        # ім'я) не повинен валити ротацію винятком переповнення.
        if (-not [int]::TryParse($sequenceMatch.Groups[1].Value, [ref]$parsedSequence)) {
            continue
        }
        if ($parsedSequence -gt $maxSequence) {
            $maxSequence = $parsedSequence
        }
    }
    return ($maxSequence + 1)
}

function Get-BRAVOFileLockingProcess {
    # Хто саме тримає файл. Windows повідомляє лише "The process cannot access
    # the file because it is being used by another process", не називаючи
    # винуватця — і оператор лишається без єдиного факту, потрібного для
    # рішення. Реальний випадок: невдала реставрація (bravocmd.exe) залишала
    # процес, який тримав TraceSRV.out, і ротація trace падала вже після того,
    # як служби були зупинені.
    #
    # Restart Manager (rstrtmgr.dll) — штатний API Windows саме для цього
    # питання; він лише ЧИТАЄ список і нічого не зупиняє. Функція суто
    # діагностична: будь-яка її помилка не має впливати на результат ротації,
    # тому вона ніколи не кидає виняток і повертає порожній масив, коли
    # визначити тримача не вдалося.
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$Path)

    $lockingProcesses = New-Object System.Collections.Generic.List[string]
    if ([string]::IsNullOrWhiteSpace($Path)) {
        return $lockingProcesses.ToArray()
    }

    try {
        if (-not ('BRAVOFileLockInspector' -as [type])) {
            Add-Type -ErrorAction Stop -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;

public static class BRAVOFileLockInspector
{
    [StructLayout(LayoutKind.Sequential)]
    private struct RM_UNIQUE_PROCESS
    {
        public int dwProcessId;
        public System.Runtime.InteropServices.ComTypes.FILETIME ProcessStartTime;
    }

    private const int CCH_RM_MAX_APP_NAME = 255;
    private const int CCH_RM_MAX_SVC_NAME = 63;
    private const int ERROR_MORE_DATA = 234;

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    private struct RM_PROCESS_INFO
    {
        public RM_UNIQUE_PROCESS Process;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = CCH_RM_MAX_APP_NAME + 1)]
        public string strAppName;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = CCH_RM_MAX_SVC_NAME + 1)]
        public string strServiceShortName;
        public int ApplicationType;
        public uint AppStatus;
        public uint TSSessionId;
        [MarshalAs(UnmanagedType.Bool)]
        public bool bRestartable;
    }

    [DllImport("rstrtmgr.dll", CharSet = CharSet.Unicode)]
    private static extern int RmStartSession(out uint pSessionHandle, int dwSessionFlags, string strSessionKey);

    [DllImport("rstrtmgr.dll")]
    private static extern int RmEndSession(uint pSessionHandle);

    [DllImport("rstrtmgr.dll", CharSet = CharSet.Unicode)]
    private static extern int RmRegisterResources(uint pSessionHandle, uint nFiles, string[] rgsFilenames,
        uint nApplications, [In] RM_UNIQUE_PROCESS[] rgApplications, uint nServices, string[] rgsServiceNames);

    [DllImport("rstrtmgr.dll")]
    private static extern int RmGetList(uint dwSessionHandle, out uint pnProcInfoNeeded,
        ref uint pnProcInfo, [In, Out] RM_PROCESS_INFO[] rgAffectedApps, ref uint lpdwRebootReasons);

    public static List<string> GetHolders(string path)
    {
        List<string> holders = new List<string>();
        uint sessionHandle;
        if (RmStartSession(out sessionHandle, 0, Guid.NewGuid().ToString()) != 0)
        {
            return holders;
        }
        try
        {
            string[] resources = new string[] { path };
            if (RmRegisterResources(sessionHandle, (uint)resources.Length, resources, 0, null, 0, null) != 0)
            {
                return holders;
            }
            uint needed = 0;
            uint count = 0;
            uint reasons = 0;
            int result = RmGetList(sessionHandle, out needed, ref count, null, ref reasons);
            if (result != ERROR_MORE_DATA || needed == 0)
            {
                return holders;
            }
            RM_PROCESS_INFO[] infos = new RM_PROCESS_INFO[needed];
            count = needed;
            if (RmGetList(sessionHandle, out needed, ref count, infos, ref reasons) != 0)
            {
                return holders;
            }
            for (int i = 0; i < count; i++)
            {
                string name = infos[i].strAppName;
                try
                {
                    name = System.Diagnostics.Process.GetProcessById(infos[i].Process.dwProcessId).ProcessName;
                }
                catch
                {
                    // Процес міг завершитися між запитом і уточненням імені —
                    // тоді лишається ім'я, яке повернув Restart Manager.
                }
                string service = infos[i].strServiceShortName;
                if (!string.IsNullOrEmpty(service))
                {
                    holders.Add(name + " (PID " + infos[i].Process.dwProcessId + ", служба " + service + ")");
                }
                else
                {
                    holders.Add(name + " (PID " + infos[i].Process.dwProcessId + ")");
                }
            }
        }
        finally
        {
            RmEndSession(sessionHandle);
        }
        return holders;
    }
}
'@
        }
        foreach ($holder in [BRAVOFileLockInspector]::GetHolders($Path)) {
            if (-not [string]::IsNullOrWhiteSpace($holder)) {
                [void]$lockingProcesses.Add([string]$holder)
            }
        }
    } catch {
        # Restart Manager недоступний, компіляція не вдалася або доступ
        # обмежено. Це лише діагностика — мовчки віддаємо порожній результат,
        # а викликач напише, що тримача визначити не вдалося.
    }

    # .ToArray(), а не @($lockingProcesses): загортання порожнього
    # System.Collections.Generic.List[string]... тут безпечне, але масив
    # робить контракт функції однозначним для викликача під Set-StrictMode.
    return $lockingProcesses.ToArray()
}

function Move-BRAVOLogWithSequence {
    # Переміщення одного журналу в <DestinationDirectory>\<BaseName>_<N><Ext>.
    #
    # LogicalBaseName потрібен для exchangAPI: у джерелі лежать exchangAPI.log,
    # exchangAPI_1.log, exchangAPI_2.log — усі це один логічний журнал, і без
    # явного логічного імені другий із них перетворився б на exchangAPI_1_1.log.
    # Номер джерела ніколи не переноситься в призначення: там діє власна
    # нумерація каталогу-дати.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$SourcePath,
        [Parameter(Mandatory = $true)][string]$DestinationDirectory,
        [string]$LogicalBaseName,
        # Лише для журналу: відносний підкаталог у дереві BRAVO Web, щоб
        # рядок читався як "API\request.log -> API\request_2.log", а не як
        # два однакові "request.log" з різних гілок.
        [string]$RelativeDirectory,
        # Політика імен призначення. 'Sequence' (типово) — історична
        # <Base>_<N><Ext> (exchangAPI/Apache/BravoWeb, семантика незмінна).
        # 'Timestamp' — Trace-модель 5.2.0: <Base>_<yyyyMMdd_HHmmss><Ext>;
        # колізія імені розв'язується наступною вільною секундою (без
        # -Force, без суфіксів _1/_copy).
        [ValidateSet('Sequence', 'Timestamp', 'Original')][string]$NamingPolicy = 'Sequence',
        # Лише для NamingPolicy='Timestamp': момент, з якого формується
        # ім'я. Типово — LastWriteTime джерела («дата даних»: ротований
        # уночі вчорашній trace потрапляє у вчорашній добовий архів, бо
        # дата MDZ визначається з імені ротованого файла).
        [Nullable[datetime]]$TimestampSource,
        [bool]$SkipIfEmpty = $true,
        [int]$RetryCount = 3,
        [int]$RetryDelaySeconds = 5,
        [AllowNull()][scriptblock]$Logger
    )

    $sourceName = [System.IO.Path]::GetFileName($SourcePath)
    $displayPrefix = if ([string]::IsNullOrWhiteSpace($RelativeDirectory)) {
        ""
    } else {
        ($RelativeDirectory.Trim('\', '/') + '\')
    }
    $attemptsUsed = 0
    # Чи остання відмова Move-Item — «файл зайнятий іншим процесом»
    # (ERROR_SHARING_VIOLATION 32 / ERROR_LOCK_VIOLATION 33 за HResult, а не
    # за локалізованим текстом). Потрапляє в результат як Busy: профіль
    # -RecoverServices за ним відрізняє зайнятий trace від справжнього збою.
    $lastErrorBusy = $false
    $buildResult = {
        param(
            [string]$Status,
            [string]$DestinationName,
            [string]$DestinationPath,
            [int64]$SourceSize,
            [Nullable[int64]]$DestinationSize,
            [Nullable[int]]$Sequence,
            [string]$ErrorText
        )
        [pscustomobject]@{
            Status = $Status
            SourceName = $sourceName
            SourcePath = $SourcePath
            RelativeDirectory = $RelativeDirectory
            DestinationName = $DestinationName
            DestinationPath = $DestinationPath
            SourceSize = $SourceSize
            DestinationSize = $DestinationSize
            Sequence = $Sequence
            Attempts = $attemptsUsed
            Error = $ErrorText
            Busy = ($Status -eq 'ERROR' -and [bool]$lastErrorBusy)
        }
    }

    if (-not (Test-Path -LiteralPath $SourcePath -PathType Leaf)) {
        return (& $buildResult 'MISSING' $null $null 0 $null $null "файл не знайдено")
    }

    $sourceItem = Get-Item -LiteralPath $SourcePath -ErrorAction SilentlyContinue
    if ($null -eq $sourceItem) {
        return (& $buildResult 'MISSING' $null $null 0 $null $null "файл не знайдено")
    }
    $originalLength = [int64]$sourceItem.Length
    if ($originalLength -eq 0 -and $SkipIfEmpty) {
        # Порожній файл лишається на місці: не переміщується, не видаляється,
        # не перейменовується і не займає номер у послідовності.
        Write-BRAVOLogRotationMessage `
            -Logger $Logger `
            -Message "Файл порожній, ротацію пропущено: $SourcePath" `
            -Level "INFO"
        return (& $buildResult 'SKIPPED_EMPTY' $null $null 0 $null $null $null)
    }

    if (-not (Test-Path -LiteralPath $DestinationDirectory -PathType Container)) {
        try {
            [void](New-Item -Path $DestinationDirectory -ItemType Directory -Force -ErrorAction Stop)
        } catch {
            $createError = "не вдалося створити каталог призначення $DestinationDirectory : $($_.Exception.Message)"
            Write-BRAVOLogRotationMessage -Logger $Logger -Message "ПОМИЛКА: $createError" -Level "ERROR"
            return (& $buildResult 'ERROR' $null $null $originalLength $null $null $createError)
        }
    }

    $extension = [System.IO.Path]::GetExtension($sourceName)
    $baseName = if (-not [string]::IsNullOrWhiteSpace($LogicalBaseName)) {
        $LogicalBaseName
    } else {
        [System.IO.Path]::GetFileNameWithoutExtension($sourceName)
    }

    $attemptLimit = [math]::Max(1, $RetryCount)
    $lastError = $null
    for ($attempt = 1; $attempt -le $attemptLimit; $attempt++) {
        $attemptsUsed = $attempt
        # Ім'я підбирається безпосередньо перед КОЖНОЮ спробою: між
        # обчисленням MAX+1 і самим Move файл із цим номером міг з'явитися
        # (паралельний запуск, ручне копіювання в каталог). Перезапис
        # існуючого журналу неприпустимий, тому -Force тут немає й не буде:
        # замість нього — новий номер.
        $destinationName = $null
        $destinationPath = $null
        $destinationSequence = $null
        $timestampBase = if ($NamingPolicy -eq 'Timestamp') {
            if ($null -ne $TimestampSource) { $TimestampSource } else { $sourceItem.LastWriteTime }
        } else {
            $null
        }
        if ($NamingPolicy -eq 'Original') {
            # Контракт оператора (exchangAPI): ім'я джерела зберігається ЯК Є,
            # без нумерації і timestamp-суфіксів. Колізія з наявним файлом
            # призначення — ПОМИЛКА (джерело лишається на місці, нічого не
            # перезаписується і не перейменовується) — fail-closed, бо
            # однакове ім'я з різним вмістом означало б втрату журналу.
            $candidateOriginalPath = Join-Path -Path $DestinationDirectory -ChildPath $sourceName
            if (Test-Path -LiteralPath $candidateOriginalPath) {
                $collisionError = "у каталозі призначення вже існує файл з ім'ям $sourceName — оригінальне ім'я зберегти неможливо, джерело залишено на місці"
                Write-BRAVOLogRotationMessage -Logger $Logger -Message "ПОМИЛКА: $collisionError" -Level "ERROR"
                return (& $buildResult 'ERROR' $sourceName $candidateOriginalPath $originalLength $null $null $collisionError)
            }
            $destinationName = $sourceName
            $destinationPath = $candidateOriginalPath
            $destinationSequence = $null
        }
        for ($nameAttempt = 1; ($nameAttempt -le 100) -and ($null -eq $destinationPath); $nameAttempt++) {
            if ($NamingPolicy -eq 'Timestamp') {
                # Колізія (два джерела з тим самим LastWriteTime, повторна
                # ротація в ту саму секунду) — наступна вільна секунда в
                # тому самому форматі; існуючий файл ніколи не перезаписується.
                $candidateStamp = $timestampBase.AddSeconds($nameAttempt - 1)
                $candidateName = '{0}_{1:yyyyMMdd_HHmmss}{2}' -f $baseName, $candidateStamp, $extension
                $candidateSequence = $null
            } else {
                $nextSequence = Get-BRAVONextLogSequence `
                    -DestinationDirectory $DestinationDirectory `
                    -BaseName $baseName `
                    -Extension $extension
                $candidateName = "${baseName}_${nextSequence}${extension}"
                $candidateSequence = [int]$nextSequence
            }
            $candidatePath = Join-Path -Path $DestinationDirectory -ChildPath $candidateName
            if (-not (Test-Path -LiteralPath $candidatePath)) {
                $destinationName = $candidateName
                $destinationPath = $candidatePath
                $destinationSequence = $candidateSequence
                break
            }
        }
        if ($null -eq $destinationPath) {
            $lastError = "не вдалося підібрати вільне ім'я для $sourceName у $DestinationDirectory"
            $lastErrorBusy = $false
            break
        }

        try {
            Move-Item -LiteralPath $SourcePath -Destination $destinationPath -ErrorAction Stop
            # Перевірка результату (а не лише відсутності винятку): джерело
            # зникло, призначення існує, розмір збігся. Move-Item мовчки
            # "успішний" при частковому переміщенні мережевого файлу — саме
            # тут це виявляється, доки джерело ще можна відновити.
            if (-not (Test-Path -LiteralPath $destinationPath -PathType Leaf)) {
                throw "файл призначення $destinationName не створено"
            }
            if (Test-Path -LiteralPath $SourcePath) {
                throw "джерело $sourceName залишилося на місці після переміщення"
            }
            $movedItem = Get-Item -LiteralPath $destinationPath -ErrorAction Stop
            if ([int64]$movedItem.Length -ne $originalLength) {
                throw "розмір після переміщення ($($movedItem.Length) байт) не збігається з вихідним ($originalLength байт)"
            }
            Write-BRAVOLogRotationMessage `
                -Logger $Logger `
                -Message "Переміщено ${displayPrefix}${sourceName} -> ${displayPrefix}${destinationName}" `
                -Level "SUCCESS"
            return (& $buildResult 'MOVED' $destinationName $destinationPath $originalLength ([int64]$movedItem.Length) $destinationSequence $null)
        } catch {
            $lastError = $_.Exception.Message
            $lastErrorBusy = $false
            for ($busyException = $_.Exception; $null -ne $busyException; $busyException = $busyException.InnerException) {
                if ($busyException -is [System.IO.IOException] -and @(32, 33) -contains ([int]$busyException.HResult -band 0xFFFF)) {
                    $lastErrorBusy = $true
                    break
                }
            }
            if (-not (Test-Path -LiteralPath $SourcePath -PathType Leaf)) {
                # Джерела вже немає — повторна спроба нічого не виправить,
                # лише замінить справжню причину на "файл не знайдено".
                break
            }
            if ($attempt -lt $attemptLimit) {
                Write-BRAVOLogRotationMessage `
                    -Logger $Logger `
                    -Message "Не вдалося перемістити ${displayPrefix}${sourceName} ($lastError); спроба $($attempt + 1) з ${attemptLimit} через $RetryDelaySeconds сек." `
                    -Level "WARNING"
                if ($RetryDelaySeconds -gt 0) {
                    Start-Sleep -Seconds $RetryDelaySeconds
                }
            }
        }
    }

    # Тримача файлу з'ясовуємо РІВНО один раз — на фінальній відмові, а не в
    # кожній спробі: запит до Restart Manager коштує часу, а для рішення
    # оператора достатньо одного разу. Перевірка не залежить від тексту
    # системного повідомлення (він локалізований і покладатися на англійський
    # рядок не можна) — тому виконується завжди, поки джерело ще на місці.
    $lockingSuffix = ''
    if (Test-Path -LiteralPath $SourcePath -PathType Leaf) {
        $lockingProcesses = @(Get-BRAVOFileLockingProcess -Path $SourcePath)
        $lockingSuffix = if ($lockingProcesses.Count -gt 0) {
            "; файл утримує: $($lockingProcesses -join ', ')"
        } else {
            '; тримача файлу визначити не вдалося'
        }
    }
    Write-BRAVOLogRotationMessage `
        -Logger $Logger `
        -Message "ПОМИЛКА: не вдалося перемістити ${displayPrefix}${sourceName} до $DestinationDirectory після $attemptsUsed спроб: ${lastError}${lockingSuffix}" `
        -Level "ERROR"
    return (& $buildResult 'ERROR' $null $null $originalLength $null $null "${lastError}${lockingSuffix}")
}

function New-BRAVOLogRotationSummary {
    param(
        [string]$ComponentName,
        [int]$Found = 0,
        [int]$NonEmpty = 0,
        [int]$Moved = 0,
        [int]$Empty = 0,
        [int]$Missing = 0,
        [int]$Errors = 0,
        [string]$Note
    )

    [pscustomobject]@{
        ComponentName = $ComponentName
        Found = $Found
        NonEmpty = $NonEmpty
        Moved = $Moved
        Empty = $Empty
        Missing = $Missing
        # Пропущено = порожні + зниклі між discovery і переміщенням. Обидва
        # випадки не є помилкою, але й не є переміщенням — без окремого
        # лічильника "знайдено 5, переміщено 3" читалося б як утрата двох.
        Skipped = ($Empty + $Missing)
        Errors = $Errors
        Note = $Note
    }
}

function Get-BRAVOExchangeApiLogFiles {
    # Історично журнали exchangAPI траплялися під двома шаблонами імен, і
    # жоден із них не є надмножиною іншого в намірі: "exchangAPI_*.log" не
    # ловить поточний exchangAPI.log, а "exchangAPI*.log" писався не всюди.
    # Тому шукаємо за обома й ОБОВ'ЯЗКОВО дедуплікуємо за FullName —
    # exchangAPI_1.log відповідає обом, і без дедуплікації той самий
    # фізичний файл потрапив би в обробку двічі.
    #
    # Пошук лише по безпосередніх файлах каталогу: підкаталоги службі не
    # належать, і рекурсія тут означала б чужі журнали.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Directory,
        [string[]]$Patterns = @("exchangAPI_*.log", "exchangAPI*.log")
    )

    if (-not (Test-Path -LiteralPath $Directory -PathType Container)) {
        return @()
    }

    $seenPaths = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    $uniqueFiles = New-Object System.Collections.Generic.List[object]
    foreach ($pattern in @($Patterns)) {
        foreach ($file in @(Get-BRAVOFiles -LiteralPath $Directory -Filter $pattern)) {
            if ($seenPaths.Add([string]$file.FullName)) {
                $uniqueFiles.Add($file)
            }
        }
    }

    return @($uniqueFiles | Sort-Object -Property LastWriteTime, Name)
}

function Test-BRAVOIsTimestampedExchangeApiLogName {
    # exchangAPI (5.2.2): відрізняє вже унікальне джерельне ім'я
    # "<Base>_yyyy-MM-dd_HHmmss.log" (сучасний формат — timestamp сам собою є
    # частиною ідентичності/audit trail файла, той самий формат, що поточна
    # НЕ-legacy ротація exchangAPI зберігає через NamingPolicy='Original')
    # від старих sequence-стильних legacy-імен (exchangAPI.log/exchangAPI_1.log/
    # exchangAPI_2.log), які й далі проходять стару послідовну нумерацію під
    # час одноразової legacy-міграції нижче (Invoke-BRAVOLegacyLogMigration).
    # Виявлено на продакшені: sequence-гілка перейменовувала такі файли в
    # exchangAPI_N.log, знищуючи timestamp безповоротно.
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$Name)

    return [regex]::IsMatch(
        $Name,
        '^exchangAPI_\d{4}-\d{2}-\d{2}_\d{6}\.log$',
        [Text.RegularExpressions.RegexOptions]::IgnoreCase)
}

function Get-BRAVOApacheLogFiles {
    # Тільки журнали. У apache\logs поруч лежать httpd.pid, *.lock і
    # тимчасові файли: переміщення httpd.pid зупиненого Apache — це
    # службовий файл, який httpd очікує знайти на місці після старту.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Directory,
        [string]$Filter = "*.log"
    )

    if (-not (Test-Path -LiteralPath $Directory -PathType Container)) {
        return @()
    }
    return @(Get-BRAVOFiles -LiteralPath $Directory -Filter $Filter |
        Sort-Object -Property LastWriteTime, Name)
}

function Get-BRAVOWebApplicationLogFiles {
    # На відміну від Apache, www\log має вкладені каталоги (API\,
    # Integration\API\ тощо), і в різних гілках трапляються файли з
    # однаковим іменем. Тому обхід рекурсивний, а разом із файлом
    # повертається його відносний каталог: сплющування дерева в один
    # каталог-дату склеїло б різні request.log в одну послідовність і
    # знищило б контекст походження.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Directory,
        [string]$Filter = "*.log"
    )

    if (-not (Test-Path -LiteralPath $Directory -PathType Container)) {
        return @()
    }

    $rootFullPath = ([string](Get-Item -LiteralPath $Directory).FullName).TrimEnd('\', '/')
    $items = New-Object System.Collections.Generic.List[object]
    foreach ($file in @(Get-BRAVOFiles -LiteralPath $Directory -Filter $Filter -Recurse)) {
        $parentPath = ([string](Split-Path -Path $file.FullName -Parent)).TrimEnd('\', '/')
        $relativeDirectory = if ([string]::Equals($parentPath, $rootFullPath, [StringComparison]::OrdinalIgnoreCase)) {
            ""
        } elseif ($parentPath.StartsWith($rootFullPath + '\', [StringComparison]::OrdinalIgnoreCase)) {
            $parentPath.Substring($rootFullPath.Length + 1)
        } else {
            # Junction/симлінк вивів обхід за межі кореня — такий файл не
            # належить дереву журналів застосунку, і його відносний шлях
            # обчислити чесно неможливо.
            continue
        }
        $items.Add([pscustomobject]@{
            File = $file
            RelativeDirectory = $relativeDirectory
        })
    }

    return @($items | Sort-Object -Property @{ Expression = { $_.RelativeDirectory } }, @{ Expression = { $_.File.LastWriteTime } }, @{ Expression = { $_.File.Name } })
}

function Write-BRAVOLogRotationSummary {
    # Агрегований результат замість мовчазного пропуску (ТЗ §17):
    # оператор бачить усі чотири числа навіть тоді, коли переміщувати не
    # було чого — саме це відрізняє "нічого не знайдено" від "не дійшли".
    param(
        [Parameter(Mandatory = $true)][object]$Summary,
        [AllowNull()][scriptblock]$Logger
    )

    $level = if ($Summary.Errors -gt 0) {
        "ERROR"
    } elseif ($Summary.Moved -gt 0) {
        "SUCCESS"
    } else {
        "INFO"
    }
    Write-BRAVOLogRotationMessage `
        -Logger $Logger `
        -Message ("{0}: знайдено: {1}, непорожніх: {2}, переміщено: {3}, порожніх: {4}, пропущено: {5}, помилок: {6}" -f `
            $Summary.ComponentName, $Summary.Found, $Summary.NonEmpty, $Summary.Moved,
            $Summary.Empty, $Summary.Skipped, $Summary.Errors) `
        -Level $level
}

function New-BRAVOLogRotationItem {
    # Одиниця роботи рушія ротації: фізичний файл + відносний підкаталог,
    # у який він має лягти всередині каталогу-дати. Для Trace/exchangAPI/
    # Apache відносний підкаталог завжди порожній, для BRAVO Web — шлях
    # усередині www\log.
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [string]$RelativeDirectory = ""
    )

    [pscustomobject]@{
        Path = $Path
        RelativeDirectory = $RelativeDirectory
    }
}

function Invoke-BRAVOLogRotation {
    # Спільний рушій для всіх чотирьох компонентів. Три-чотири окремі майже
    # однакові функції (як пропонує ТЗ) розійшлися б так само, як розійшлися
    # старі Move-WithSequence/Move-ExchangAPILogs: різниця між компонентами
    # вичерпується списком файлів, логічним іменем і вкладеністю — усе інше
    # (нумерація, перевірка після Move, підсумок) має бути одним кодом.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ComponentName,
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][object[]]$Items,
        [Parameter(Mandatory = $true)][string]$DestinationRoot,
        [string]$LogicalBaseName,
        [ValidateSet('Sequence', 'Timestamp', 'Original')][string]$NamingPolicy = 'Sequence',
        [int]$RetryCount = 3,
        [int]$RetryDelaySeconds = 5,
        [AllowNull()][scriptblock]$Logger
    )

    if (@($Items).Count -eq 0) {
        $emptySummary = New-BRAVOLogRotationSummary -ComponentName $ComponentName -Note 'файлів немає'
        Write-BRAVOLogRotationSummary -Summary $emptySummary -Logger $Logger
        return $emptySummary
    }

    $foundCount = 0
    $nonEmptyCount = 0
    $movedCount = 0
    $emptyCount = 0
    $missingCount = 0
    $errorCount = 0
    foreach ($item in @($Items)) {
        $foundCount++
        $relativeDirectory = [string]$item.RelativeDirectory
        # Кожен відносний підкаталог має власну послідовність: request_1.log
        # в API\ і request_1.log в Integration\API\ — різні журнали, і
        # спільна нумерація злила б їх в один ряд.
        $destinationDirectory = if ([string]::IsNullOrWhiteSpace($relativeDirectory)) {
            $DestinationRoot
        } else {
            Join-Path $DestinationRoot $relativeDirectory
        }

        $moveResult = Move-BRAVOLogWithSequence `
            -SourcePath ([string]$item.Path) `
            -DestinationDirectory $destinationDirectory `
            -LogicalBaseName $LogicalBaseName `
            -NamingPolicy $NamingPolicy `
            -RelativeDirectory $relativeDirectory `
            -RetryCount $RetryCount `
            -RetryDelaySeconds $RetryDelaySeconds `
            -Logger $Logger
        switch ([string]$moveResult.Status) {
            'MOVED' { $nonEmptyCount++; $movedCount++ }
            'SKIPPED_EMPTY' { $emptyCount++ }
            'MISSING' { $missingCount++ }
            default { $nonEmptyCount++; $errorCount++ }
        }
    }

    $summary = New-BRAVOLogRotationSummary `
        -ComponentName $ComponentName `
        -Found $foundCount `
        -NonEmpty $nonEmptyCount `
        -Moved $movedCount `
        -Empty $emptyCount `
        -Missing $missingCount `
        -Errors $errorCount
    Write-BRAVOLogRotationSummary -Summary $summary -Logger $Logger
    return $summary
}

function Invoke-BRAVOTraceRotation {
    # BRAVO Trace — довільний перелік *.out-джерел
    # (Get-BRAVOInstallationTraceOutSources: скан кореня інсталяції +
    # SRV/BIS поза коренем). Імена призначення — Timestamp-політика
    # (<Name>_<yyyyMMdd_HHmmss>.out, ПЛОСКО у Trace\, без каталогів-дат) —
    # далі дата добового Trace_YYYYMMDD.mdz визначається саме з імені
    # ротованого файла.
    # Ані ненаналаштоване, ані відсутнє, ані порожнє джерело не є помилкою
    # обслуговування, і жодне з них не блокує ротацію другого джерела:
    # BRAVO міг просто не писати trace від минулого запуску.
    [CmdletBinding()]
    param(
        # @([pscustomobject]@{ Name='TraceSRV'; Path='...' },
        #   [pscustomobject]@{ Name='TraceBIS'; Path='' })
        # Порожній Path = джерело не налаштовано (INFO, не помилка).
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][object[]]$Sources,
        [Parameter(Mandatory = $true)][string]$DestinationDirectory,
        [int]$RetryCount = 3,
        [int]$RetryDelaySeconds = 5,
        [AllowNull()][scriptblock]$Logger
    )

    $foundCount = 0
    $nonEmptyCount = 0
    $movedCount = 0
    $emptyCount = 0
    $missingCount = 0
    $errorCount = 0
    $notes = @()
    $results = @()
    foreach ($source in @($Sources)) {
        $sourceName = [string]$source.Name
        $sourcePath = [string]$source.Path
        if ([string]::IsNullOrWhiteSpace($sourcePath)) {
            Write-BRAVOLogRotationMessage `
                -Logger $Logger `
                -Message "BRAVO Trace: джерело $sourceName не налаштовано — пропущено" `
                -Level "INFO"
            $notes += "$sourceName не налаштовано"
            continue
        }
        $foundCount++
        if (-not (Test-Path -LiteralPath $sourcePath -PathType Leaf)) {
            Write-BRAVOLogRotationMessage `
                -Logger $Logger `
                -Message "BRAVO Trace: файл $sourcePath ($sourceName) ще не створено — ротація не потрібна" `
                -Level "INFO"
            $missingCount++
            $notes += "$sourceName відсутній"
            continue
        }
        $moveResult = Move-BRAVOLogWithSequence `
            -SourcePath $sourcePath `
            -DestinationDirectory $DestinationDirectory `
            -LogicalBaseName $sourceName `
            -NamingPolicy 'Timestamp' `
            -RetryCount $RetryCount `
            -RetryDelaySeconds $RetryDelaySeconds `
            -Logger $Logger
        $results += $moveResult
        switch ([string]$moveResult.Status) {
            'MOVED' { $nonEmptyCount++; $movedCount++ }
            'SKIPPED_EMPTY' { $emptyCount++ }
            'MISSING' { $missingCount++ }
            default { $nonEmptyCount++; $errorCount++ }
        }
    }

    $summary = New-BRAVOLogRotationSummary `
        -ComponentName 'Trace' `
        -Found $foundCount `
        -NonEmpty $nonEmptyCount `
        -Moved $movedCount `
        -Empty $emptyCount `
        -Missing $missingCount `
        -Errors $errorCount `
        -Note $(if (@($notes).Count -gt 0) { $notes -join '; ' } else { $null })
    Write-BRAVOLogRotationSummary -Summary $summary -Logger $Logger
    # Move-результати потрібні добовій MDZ-фазі та dry-run; summary-контракт
    # (Slack-рядок «Trace — оброблено N файлів») при цьому незмінний.
    Add-Member -InputObject $summary -MemberType NoteProperty -Name 'Results' -Value @($results) -Force
    return $summary
}

function Invoke-BRAVOExchangeApiLogRotation {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$SourceDirectory,
        [Parameter(Mandatory = $true)][string]$DestinationDirectory,
        [string[]]$Patterns = @("exchangAPI_*.log", "exchangAPI*.log"),
        [string]$LogicalBaseName = "exchangAPI",
        [int]$RetryCount = 3,
        [int]$RetryDelaySeconds = 5,
        [AllowNull()][scriptblock]$Logger
    )

    if (-not (Test-Path -LiteralPath $SourceDirectory -PathType Container)) {
        Write-BRAVOLogRotationMessage `
            -Logger $Logger `
            -Message "exchangAPI: робочий каталог $SourceDirectory не знайдено — ротація пропущена" `
            -Level "WARNING"
        return (New-BRAVOLogRotationSummary -ComponentName 'exchangAPI' -Note 'каталог джерела відсутній')
    }

    $sourceFiles = @(Get-BRAVOExchangeApiLogFiles -Directory $SourceDirectory -Patterns $Patterns)
    Write-BRAVOLogRotationMessage `
        -Logger $Logger `
        -Message "exchangAPI: унікальних файлів знайдено: $($sourceFiles.Count)" `
        -Level "INFO"
    # Контракт оператора: імена exchangAPI-логів зберігаються ЯК Є
    # (NamingPolicy 'Original', без exchangAPI_N.log), плоско в каталозі
    # призначення — далі добовий exchangAPI_YYYYMMDD.mdz групує їх за
    # LastWriteTime і після SFTP-верифікації джерела видаляються.
    return (Invoke-BRAVOLogRotation `
        -ComponentName 'exchangAPI' `
        -Items @($sourceFiles | ForEach-Object { New-BRAVOLogRotationItem -Path $_.FullName }) `
        -DestinationRoot $DestinationDirectory `
        -NamingPolicy 'Original' `
        -RetryCount $RetryCount `
        -RetryDelaySeconds $RetryDelaySeconds `
        -Logger $Logger)
}

function Invoke-BRAVOApacheLogRotation {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$SourceDirectory,
        [Parameter(Mandatory = $true)][string]$DestinationDirectory,
        [string]$Filter = "*.log",
        [int]$RetryCount = 3,
        [int]$RetryDelaySeconds = 5,
        [AllowNull()][scriptblock]$Logger
    )

    if (-not (Test-Path -LiteralPath $SourceDirectory -PathType Container)) {
        Write-BRAVOLogRotationMessage `
            -Logger $Logger `
            -Message "Apache: каталог джерела $SourceDirectory не знайдено — ротація пропущена" `
            -Level "WARNING"
        return (New-BRAVOLogRotationSummary -ComponentName 'Apache' -Note 'каталог джерела відсутній')
    }

    $sourceFiles = @(Get-BRAVOApacheLogFiles -Directory $SourceDirectory -Filter $Filter)
    return (Invoke-BRAVOLogRotation `
        -ComponentName 'Apache' `
        -Items @($sourceFiles | ForEach-Object { New-BRAVOLogRotationItem -Path $_.FullName }) `
        -DestinationRoot $DestinationDirectory `
        -RetryCount $RetryCount `
        -RetryDelaySeconds $RetryDelaySeconds `
        -Logger $Logger)
}

function Invoke-BRAVOWebApplicationLogRotation {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$SourceDirectory,
        [Parameter(Mandatory = $true)][string]$DestinationDirectory,
        [string]$Filter = "*.log",
        [int]$RetryCount = 3,
        [int]$RetryDelaySeconds = 5,
        [AllowNull()][scriptblock]$Logger
    )

    if (-not (Test-Path -LiteralPath $SourceDirectory -PathType Container)) {
        Write-BRAVOLogRotationMessage `
            -Logger $Logger `
            -Message "BravoWeb: каталог джерела $SourceDirectory не знайдено — ротація пропущена" `
            -Level "WARNING"
        return (New-BRAVOLogRotationSummary -ComponentName 'BravoWeb' -Note 'каталог джерела відсутній')
    }

    $sourceItems = @(Get-BRAVOWebApplicationLogFiles -Directory $SourceDirectory -Filter $Filter)
    return (Invoke-BRAVOLogRotation `
        -ComponentName 'BravoWeb' `
        -Items @($sourceItems | ForEach-Object {
            New-BRAVOLogRotationItem -Path $_.File.FullName -RelativeDirectory $_.RelativeDirectory
        }) `
        -DestinationRoot $DestinationDirectory `
        -RetryCount $RetryCount `
        -RetryDelaySeconds $RetryDelaySeconds `
        -Logger $Logger)
}

function Get-BRAVOTraceConfiguration {
    # Runtime-контекст ротації Trace, який має бути відомий ДО зупинки
    # BRAVO (ТЗ §7): сам bravo.ini, значення [Debug] FILE і каталог
    # призначення. Джерело — Resolve-BRAVOInstallationDiscovery, той самий,
    # з якого вже беруться MODEL/BLOG: другого читача bravo.ini в комплекті
    # бути не повинно.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][object]$DiscoveryResult,
        [Parameter(Mandatory = $true)][string]$TraceRootDirectory,
        [Parameter(Mandatory = $true)][string]$DateFolderName
    )

    $iniPath = [string]$DiscoveryResult.BravoIniPath
    $tracePath = [string]$DiscoveryResult.TRACE_FILE
    $reason = [string]$DiscoveryResult.Reasons.TRACE_FILE
    $installationDirectory = [string]$DiscoveryResult.BRAVO_ROOT
    $outsideInstallation = [bool]$DiscoveryResult.TRACE_FILE_OUTSIDE_INSTALLATION

    if ([string]::IsNullOrWhiteSpace($tracePath)) {
        return [pscustomobject]@{
            IsValid = $false
            IniPath = $iniPath
            InstallationDirectory = $installationDirectory
            TracePath = $null
            DestinationDirectory = $null
            IsOutsideInstallation = $false
            Reason = $reason
        }
    }

    return [pscustomobject]@{
        IsValid = $true
        IniPath = $iniPath
        InstallationDirectory = $installationDirectory
        TracePath = $tracePath
        DestinationDirectory = (Join-Path $TraceRootDirectory $DateFolderName)
        IsOutsideInstallation = $outsideInstallation
        Reason = $reason
    }
}

# Перелік trace-джерел (*.out) для ротації. За фактичною розкладкою
# інсталяцій bravo.exe пише .out-файли (TraceSRV.out, traceBIS.out і їхні
# варіанти на кшталт TraceSRV2.out, traceBIS1.out, !TraceSRV.out) у корінь
# інсталяції — тому скануються ВСІ *.out цього каталогу (нерекурсивно),
# а не два фіксовані імені. Додатково включаються, якщо лежать ПОЗА
# коренем: SRV-шлях з bravo.ini [Debug] FILE і явний
# maintenanceSettings.Trace.BISSourcePath (порожньо/'off' — нічого
# додаткового: корінь і так покривається скануванням). Ім'я джерела =
# basename без розширення (ротація дасть <basename>_<ts>.out).
function Get-BRAVOInstallationTraceOutSources {
    [CmdletBinding()]
    param(
        [AllowNull()][AllowEmptyString()][string]$InstallationRoot,
        [AllowNull()][AllowEmptyString()][string]$LimsRoot,
        [AllowNull()][AllowEmptyString()][string]$SrvTracePath,
        [AllowNull()][AllowEmptyString()][string]$ExplicitBisPath
    )

    $scanRoot = ''
    $scanRootReason = ''
    if (-not [string]::IsNullOrWhiteSpace($InstallationRoot)) {
        $scanRoot = $InstallationRoot
        $scanRootReason = 'корінь інсталяції bravo.exe (Discovery)'
    } elseif (-not [string]::IsNullOrWhiteSpace($LimsRoot)) {
        $scanRoot = $LimsRoot
        $scanRootReason = 'фолбек LIMSRoot: каталог інсталяції bravo.exe невизначений'
    } else {
        $scanRootReason = 'скан неможливий: невизначені і каталог інсталяції bravo.exe, і LIMSRoot'
    }

    $sources = New-Object System.Collections.Generic.List[object]
    $seenPaths = New-Object System.Collections.Generic.HashSet[string] ([System.StringComparer]::OrdinalIgnoreCase)
    $seenNames = New-Object System.Collections.Generic.HashSet[string] ([System.StringComparer]::OrdinalIgnoreCase)

    $addSource = {
        param([string]$FullPath)
        if ([string]::IsNullOrWhiteSpace($FullPath)) { return }
        if (-not $seenPaths.Add($FullPath)) { return }
        $baseName = [System.IO.Path]::GetFileNameWithoutExtension($FullPath)
        if ([string]::IsNullOrWhiteSpace($baseName)) { return }
        # Колізія логічних імен (однаковий basename з різних каталогів) —
        # унікалізуємо суфіксом, щоб ротовані <Name>_<ts>.out не змішувались.
        $candidateName = $baseName
        $suffix = 2
        while (-not $seenNames.Add($candidateName)) {
            $candidateName = "${baseName}_$suffix"
            $suffix++
        }
        [void]$sources.Add([pscustomobject]@{ Name = $candidateName; Path = $FullPath })
    }

    if (-not [string]::IsNullOrWhiteSpace($scanRoot) -and
        (Test-Path -LiteralPath $scanRoot -PathType Container)) {
        foreach ($outFile in @(Get-BRAVOFiles -LiteralPath $scanRoot -Filter '*.out' |
                Sort-Object -Property Name)) {
            & $addSource ([string]$outFile.FullName)
        }
    }

    foreach ($extraPath in @($SrvTracePath, $ExplicitBisPath)) {
        if ([string]::IsNullOrWhiteSpace($extraPath)) { continue }
        $trimmedExtra = $extraPath.Trim()
        if ([string]::Equals($trimmedExtra, 'off', [System.StringComparison]::OrdinalIgnoreCase)) { continue }
        & $addSource $trimmedExtra
    }

    return [pscustomobject]@{
        ScanRoot = $scanRoot
        ScanRootReason = $scanRootReason
        Sources = @($sources.ToArray())
    }
}

# ===== ДОБОВИЙ TRACE-АРХІВ (Trace_YYYYMMDD.mdz), МОДЕЛЬ 5.2.0 =====
# Ротовані timestamp-файли (TraceSRV_/TraceBIS_<yyyyMMdd>_<HHmmss>.out)
# пакуються в ОДИН накопичувальний архів на календарну дату в тому самому
# запуску Maintenance. Інваріанти: entries, що вже в архіві, — immutable
# (лише ADD нових; ніколи UPDATE/REPLACE/DELETE); попередня валідна
# локальна версія переживає будь-який збій оновлення (транзакційний .work
# + атомарна публікація); джерельні .out видаляються ЛИШЕ після повного
# ланцюга archive+integrity+SFTP+remote-verify (оркестратор нижче).
# Дата визначається З ІМЕНІ ротованого файла, не з CreationTime.

function Get-BRAVOTraceArchiveBacklog {
    # Скан УСІХ дат (backlog після минулих збоїв, не лише сьогодні),
    # oldest -> newest. Плоский перелік каталогу без рекурсії.
    # Два режими групування:
    #   ByName (Trace) — дата з timestamp-імені ротованого файла
    #     (<basename>_<yyyyMMdd>_<HHmmss>.out, basename довільний: скан
    #     усіх *.out кореня інсталяції дає й TraceSRV2, !traceBIS тощо);
    #     legacy (TraceSRV_1.out, каталоги-дати, Trace_YYYY-MM-DD.mdz)
    #     патерном не матчиться і не чіпається.
    #   ByLastWriteTime (exchangAPI) — файли зберігають ОРИГІНАЛЬНІ імена
    #     (контракт оператора: без перейменувань), тому дата групи
    #     береться з LastWriteTime файла.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$TraceDirectory,
        [string]$FileNamePattern = '^(.+)_(\d{8})_(\d{6})\.out$',
        [string]$ArchiveNamePrefix = 'Trace',
        [ValidateSet('ByName', 'ByLastWriteTime')][string]$GroupBy = 'ByName',
        [string]$FileFilter = '*.out'
    )

    $groups = @{}
    if (-not (Test-Path -LiteralPath $TraceDirectory -PathType Container)) {
        return @()
    }
    foreach ($file in @(Get-BRAVOFiles -Path $TraceDirectory -Filter $FileFilter)) {
        $dateKey = $null
        if ($GroupBy -eq 'ByName') {
            if ($file.Name -notmatch $FileNamePattern) { continue }
            $dateKey = $matches[2]
            $parsedDate = [datetime]::MinValue
            if (-not [datetime]::TryParseExact($dateKey, 'yyyyMMdd', [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::None, [ref]$parsedDate)) {
                # Ім'я схоже на нове, але дата неможлива — не створювати
                # сміттєвий <Prefix>_99999999.mdz; файл лишається оператору.
                continue
            }
        } else {
            # ByLastWriteTime: артефакти самого конвеєра (<Prefix>_*.mdz,
            # sidecar, .work) відфільтровує $FileFilter викликача.
            $dateKey = $file.LastWriteTime.ToString('yyyyMMdd', [Globalization.CultureInfo]::InvariantCulture)
        }
        if (-not $groups.ContainsKey($dateKey)) {
            $groups[$dateKey] = New-Object System.Collections.Generic.List[object]
        }
        [void]$groups[$dateKey].Add($file)
    }

    $result = @()
    foreach ($dateKey in @($groups.Keys | Sort-Object)) {
        $archiveName = "${ArchiveNamePrefix}_${dateKey}.mdz"
        $archivePath = Join-Path $TraceDirectory $archiveName
        $result += [pscustomobject]@{
            DateKey = $dateKey
            ArchiveName = $archiveName
            ArchivePath = $archivePath
            SidecarPath = "$archivePath.sha512"
            Files = @($groups[$dateKey] | Sort-Object Name)
        }
    }
    return @($result)
}

function Get-BRAVOTraceArchiveUpdatePlan {
    # Класифікація кандидатів ДО формування аргументів 7-Zip — це
    # критичний інваріант: `7za a` мовчки ОНОВЛЮЄ однойменний entry, тому
    # в команду додавання потрапляють ВИКЛЮЧНО NewFiles.
    #   NewFiles       — імені немає в архіві (додати);
    #   DuplicateFiles — ім'я є і Size+CRC збігаються (нормальний слід
    #                    минулого «MDZ OK / SFTP FAIL»: не додавати, лише
    #                    повторити SFTP і потім прибрати джерело);
    #   ConflictFiles  — ім'я є, але контент інший (ПОМИЛКА: archived
    #                    entry недоторканий, локальний файл не видаляється).
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute(
        'PSAvoidUsingPlainTextForPassword', 'ArchivePassword',
        Justification = 'Пароль передається 7-Zip через redirected stdin (не в аргументи процесу); SecureString довелося б розгортати тут же — той самий контракт, що канонічні 7z-обгортки BRAVO.Compatibility.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][object]$BacklogGroup,
        [Parameter(Mandatory = $true)][string]$SevenZipPath,
        [Parameter(Mandatory = $true)][string]$ArchivePassword,
        [int]$TimeoutSeconds = 3600,
        [AllowNull()][scriptblock]$Logger
    )

    $archiveExists = Test-Path -LiteralPath $BacklogGroup.ArchivePath -PathType Leaf
    $existingEntries = @()
    if ($archiveExists) {
        $inventory = Get-BRAVOSevenZipArchiveEntries `
            -SevenZipPath $SevenZipPath `
            -ArchivePath $BacklogGroup.ArchivePath `
            -Password $ArchivePassword `
            -TimeoutSeconds $TimeoutSeconds
        if (-not $inventory.Success) {
            Write-BRAVOLogRotationMessage -Logger $Logger `
                -Message "ПОМИЛКА: inventory $($BacklogGroup.ArchiveName) не вдався: $($inventory.Error)" -Level "ERROR"
            return [pscustomobject]@{
                ArchiveExists = $true; ExistingEntries = @(); NewFiles = @()
                DuplicateFiles = @(); ConflictFiles = @()
                HasConflicts = $false; InventoryFailed = $true
                Error = [string]$inventory.Error
            }
        }
        $existingEntries = @($inventory.Entries | Where-Object { -not $_.IsDirectory })
    }

    $entriesByName = @{}
    foreach ($entry in $existingEntries) {
        # 7za a з абсолютними шляхами файлів зберігає плоскі імена; про
        # всяк випадок нормалізуємо можливий підкаталог у Path.
        $entriesByName[[System.IO.Path]::GetFileName([string]$entry.Path)] = $entry
    }

    $newFiles = @()
    $duplicateFiles = @()
    $conflictFiles = @()
    foreach ($file in @($BacklogGroup.Files)) {
        if (-not $entriesByName.ContainsKey($file.Name)) {
            $newFiles += $file
            continue
        }
        $entry = $entriesByName[$file.Name]
        if ([int64]$entry.Size -ne [int64]$file.Length) {
            $conflictFiles += [pscustomobject]@{
                File = $file
                Reason = "розмір локального файла ($($file.Length) байт) не збігається з archived entry ($($entry.Size) байт)"
            }
            continue
        }
        if ([string]::IsNullOrWhiteSpace([string]$entry.Crc)) {
            # Legacy/порожній CRC в архіві — порівняння лише за розміром.
            Write-BRAVOLogRotationMessage -Logger $Logger `
                -Message "archived entry $($file.Name) без CRC — звірка лише за розміром" -Level "WARNING"
            $duplicateFiles += $file
            continue
        }
        $localCrc = Get-BRAVOSevenZipFileCrc -SevenZipPath $SevenZipPath -FilePath $file.FullName
        if (-not $localCrc.Success) {
            $conflictFiles += [pscustomobject]@{
                File = $file
                Reason = "не вдалося обчислити локальний CRC: $($localCrc.Error)"
            }
            continue
        }
        if ([string]$localCrc.Crc -ne [string]$entry.Crc) {
            $conflictFiles += [pscustomobject]@{
                File = $file
                Reason = "CRC локального файла ($($localCrc.Crc)) не збігається з archived entry ($($entry.Crc))"
            }
            continue
        }
        $duplicateFiles += $file
    }

    return [pscustomobject]@{
        ArchiveExists = $archiveExists
        ExistingEntries = @($existingEntries)
        NewFiles = @($newFiles)
        DuplicateFiles = @($duplicateFiles)
        ConflictFiles = @($conflictFiles)
        HasConflicts = (@($conflictFiles).Count -gt 0)
        InventoryFailed = $false
        Error = $null
    }
}

function New-BRAVOTraceWorkArchivePath {
    # Транзакційний робочий артефакт у <Trace>\.work — той самий
    # .work\<base>.<guid>.partial<ext> патерн, що в backup-конвеєрі
    # (New-BRAVOTemporaryArchivePath, BRAVO.Archive.Runtime) — Archive
    # Runtime не імпортується Maintenance-ом, тому патерн локально
    # віддзеркалено (~15 рядків; борг консолідації за канонічним власником
    # зафіксовано в CHANGELOG). Розташування всередині Trace\ гарантує той
    # самий том для атомарного [IO.File]::Replace.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$TraceDirectory,
        [Parameter(Mandatory = $true)][string]$ArchiveName
    )

    $workDirectory = Join-Path $TraceDirectory '.work'
    if (-not (Test-Path -LiteralPath $workDirectory -PathType Container)) {
        [void](New-Item -Path $workDirectory -ItemType Directory -Force -ErrorAction Stop)
    }
    $baseName = [System.IO.Path]::GetFileNameWithoutExtension($ArchiveName)
    $extension = [System.IO.Path]::GetExtension($ArchiveName)
    $workName = '{0}.{1}.partial{2}' -f $baseName, ([guid]::NewGuid().ToString('N')), $extension
    return [pscustomobject]@{
        WorkDirectory = $workDirectory
        WorkArchivePath = (Join-Path $workDirectory $workName)
    }
}

function Remove-BRAVOTraceWorkArtifacts {
    # Best-effort прибирання work-артефактів після збою або публікації;
    # порожній .work прибирається, непорожній (чужі артефакти) — ні.
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$WorkArchivePath)

    foreach ($artifact in @($WorkArchivePath, "$WorkArchivePath.sha512")) {
        if (Test-Path -LiteralPath $artifact -PathType Leaf) {
            Remove-Item -LiteralPath $artifact -Force -ErrorAction SilentlyContinue
        }
    }
    $workDirectory = Split-Path -Path $WorkArchivePath -Parent
    if ((Test-Path -LiteralPath $workDirectory -PathType Container) -and
        @(Get-BRAVOFiles -Path $workDirectory).Count -eq 0) {
        Remove-Item -LiteralPath $workDirectory -Force -ErrorAction SilentlyContinue
    }
}

function Clear-BRAVOTraceOrphanWorkArtifacts {
    # Cross-run прибирання осиротілих .partial-артефактів (crash посеред
    # минулого оновлення) — аналог orphan sweep backup-конвеєра. Свіжі
    # артефакти не чіпаються (їх може тримати паралельний процес — хоча
    # операційний lock цього й не допускає, поріг лишається захисним).
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$TraceDirectory,
        [int]$RetentionHours = 48,
        [AllowNull()][scriptblock]$Logger
    )

    $workDirectory = Join-Path $TraceDirectory '.work'
    if (-not (Test-Path -LiteralPath $workDirectory -PathType Container)) { return 0 }
    $cutoff = (Get-Date).AddHours(-[math]::Max(1, $RetentionHours))
    $removed = 0
    foreach ($file in @(Get-BRAVOFiles -Path $workDirectory)) {
        if ($file.Name -notmatch '\.partial\.mdz(\.sha512)?$') { continue }
        if ($file.LastWriteTime -ge $cutoff) { continue }
        Remove-Item -LiteralPath $file.FullName -Force -ErrorAction SilentlyContinue
        if (-not (Test-Path -LiteralPath $file.FullName)) {
            $removed++
            Write-BRAVOLogRotationMessage -Logger $Logger `
                -Message "Прибрано осиротілий work-артефакт Trace: $($file.Name)" -Level "INFO"
        }
    }
    return $removed
}

function Write-BRAVOTraceArchiveSidecar {
    # Формат sidecar — точний стандарт backup-конвеєра
    # (Write-BRAVOFinalHashFile): "{sha512-lowercase} *{ім'я архіву}",
    # UTF-8 без BOM, без завершального переводу рядка.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ArchivePath,
        [Parameter(Mandatory = $true)][string]$SidecarPath,
        # Ім'я, під яким архів БУДЕ опублікований: під час транзакційного
        # оновлення хеш рахується з .work-копії, але sidecar мусить
        # посилатися на фінальне Trace_YYYYMMDD.mdz, не на .partial-ім'я.
        [string]$ArchiveLeafName
    )

    $hashValue = ([string](Get-BRAVOFileHash -Path $ArchivePath -Algorithm SHA512).Hash).ToLowerInvariant()
    $archiveLeafName = if ([string]::IsNullOrWhiteSpace($ArchiveLeafName)) {
        [System.IO.Path]::GetFileName($ArchivePath)
    } else {
        $ArchiveLeafName
    }
    [System.IO.File]::WriteAllText(
        $SidecarPath,
        "$hashValue *$archiveLeafName",
        (New-Object System.Text.UTF8Encoding($false))
    )
    return $hashValue
}

function Test-BRAVOTraceArchiveSidecarCurrent {
    # true, якщо sidecar існує і відповідає фактичному архіву (ім'я+хеш).
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ArchivePath,
        [Parameter(Mandatory = $true)][string]$SidecarPath
    )

    if (-not (Test-Path -LiteralPath $SidecarPath -PathType Leaf)) { return $false }
    try {
        $sidecarText = [System.IO.File]::ReadAllText($SidecarPath, [System.Text.Encoding]::UTF8)
    } catch {
        return $false
    }
    if ($sidecarText -notmatch '^(?<Hash>[a-fA-F0-9]{128})\s+\*(?<FileName>.+)$') { return $false }
    # $matches фіксується в локальні змінні ОДРАЗУ: наступні виклики
    # (Get-BRAVOFileHash) можуть виконати власний -match і перезаписати його.
    $sidecarHash = [string]$matches.Hash
    $sidecarFileName = [string]$matches.FileName
    if ($sidecarFileName -cne [System.IO.Path]::GetFileName($ArchivePath)) { return $false }
    $actualHash = ([string](Get-BRAVOFileHash -Path $ArchivePath -Algorithm SHA512).Hash).ToLowerInvariant()
    return $sidecarHash.ToLowerInvariant() -eq $actualHash
}

function Update-BRAVOTraceDailyArchive {
    # Транзакційне накопичувальне оновлення ОДНОГО добового архіву:
    #   copy існуючого -> .work partial (перший запуск дати — з нуля)
    #   -> 7za a ЛИШЕ NewFiles -> 7z t -> re-inventory (старі entries
    #   незмінні за Path+Size+CRC, нові присутні) -> SHA512 sidecar
    #   -> атомарна публікація ([IO.File]::Replace / Move-Item).
    # Будь-який збій до публікації лишає попередній валідний архів
    # недоторканим; work-артефакти прибираються.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute(
        'PSAvoidUsingPlainTextForPassword', 'ArchivePassword',
        Justification = 'Пароль передається 7-Zip через redirected stdin (не в аргументи процесу); SecureString довелося б розгортати тут же — той самий контракт, що канонічні 7z-обгортки BRAVO.Compatibility.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][object]$BacklogGroup,
        [Parameter(Mandatory = $true)][object]$Plan,
        [Parameter(Mandatory = $true)][string]$SevenZipPath,
        [Parameter(Mandatory = $true)][string[]]$AddParameters,
        [Parameter(Mandatory = $true)][string]$ArchivePassword,
        [int]$CommandTimeoutSeconds = 14400,
        [int]$IntegrityTimeoutSeconds = 43200,
        [AllowNull()][scriptblock]$Logger
    )

    $buildResult = {
        param([string]$Status, [int]$AddedCount, [string]$ErrorText)
        [pscustomobject]@{
            Status = $Status
            ArchivePath = [string]$BacklogGroup.ArchivePath
            SidecarPath = [string]$BacklogGroup.SidecarPath
            AddedCount = $AddedCount
            Error = $ErrorText
        }
    }

    if ($Plan.InventoryFailed) {
        return (& $buildResult 'FAILED' 0 "inventory існуючого архіву не вдався: $($Plan.Error)")
    }
    if ($Plan.HasConflicts) {
        $conflictText = (@($Plan.ConflictFiles | ForEach-Object { "$($_.File.Name): $($_.Reason)" }) -join '; ')
        return (& $buildResult 'FAILED' 0 "конфлікт імен з archived entries (перезапис заборонено): $conflictText")
    }

    if (@($Plan.NewFiles).Count -eq 0) {
        if ($Plan.ArchiveExists) {
            # Restart-safe: якщо минулий прогін опублікував архів, але впав
            # до/під час запису sidecar — доганяємо sidecar тут.
            if (-not (Test-BRAVOTraceArchiveSidecarCurrent -ArchivePath $BacklogGroup.ArchivePath -SidecarPath $BacklogGroup.SidecarPath)) {
                try {
                    [void](Write-BRAVOTraceArchiveSidecar -ArchivePath $BacklogGroup.ArchivePath -SidecarPath $BacklogGroup.SidecarPath)
                    Write-BRAVOLogRotationMessage -Logger $Logger `
                        -Message "SHA512 sidecar $($BacklogGroup.ArchiveName) регенеровано (був відсутній або застарілий)" -Level "WARNING"
                } catch {
                    return (& $buildResult 'FAILED' 0 "не вдалося регенерувати sidecar: $($_.Exception.Message)")
                }
            }
            return (& $buildResult 'UP_TO_DATE' 0 $null)
        }
        return (& $buildResult 'FAILED' 0 'немає ані нових файлів, ані існуючого архіву — порожня група (внутрішня помилка планування)')
    }

    $work = $null
    try {
        $work = New-BRAVOTraceWorkArchivePath `
            -TraceDirectory (Split-Path -Path $BacklogGroup.ArchivePath -Parent) `
            -ArchiveName $BacklogGroup.ArchiveName
    } catch {
        return (& $buildResult 'FAILED' 0 "не вдалося підготувати робочий каталог .work: $($_.Exception.Message)")
    }
    $workArchivePath = [string]$work.WorkArchivePath

    try {
        if ($Plan.ArchiveExists) {
            $existingItem = Get-Item -LiteralPath $BacklogGroup.ArchivePath -ErrorAction Stop
            Copy-Item -LiteralPath $BacklogGroup.ArchivePath -Destination $workArchivePath -ErrorAction Stop
            $workCopyItem = Get-Item -LiteralPath $workArchivePath -ErrorAction Stop
            if ([int64]$workCopyItem.Length -ne [int64]$existingItem.Length) {
                throw "розмір робочої копії ($($workCopyItem.Length)) не збігається з оригіналом ($($existingItem.Length))"
            }
        }

        # ЛИШЕ NewFiles: existing entry ніколи не потрапляє в команду
        # додавання (див. коментар Get-BRAVOTraceArchiveUpdatePlan).
        # AddParameters НЕ повинні містити -mhe: із шифрованим заголовком
        # `7za a` в існуючий архів запитує пароль ДВІЧІ, і другий запит він
        # читає не з redirected stdin надійно — на UTF-8-хості це давало
        # "Everything is Ok" з фактично биті архівом (характеризація
        # 2026-08-22). Без -mhe запит рівно один: заголовки добових
        # Trace-архівів нешифровані (імена видимі) — як і в усіх backup
        # .mdz продукту; вміст шифрований.
        $addArguments = @($AddParameters) + @($workArchivePath) + @($Plan.NewFiles | ForEach-Object { [string]$_.FullName })
        $addExitCode = Invoke-CommandWithLog `
            -Command $SevenZipPath `
            -Arguments $addArguments `
            -Description "Додавання $(@($Plan.NewFiles).Count) файл(ів) до $($BacklogGroup.ArchiveName)" `
            -TimeoutSeconds $CommandTimeoutSeconds `
            -StandardInputText $ArchivePassword
        if ($addExitCode -ne 0) {
            $exitDescription = Get-BRAVOSevenZipExitCodeDescription -ExitCode $addExitCode
            throw "7-Zip завершився кодом $addExitCode — $exitDescription"
        }

        $integrityValid = Test-SevenZipArchiveIntegrity `
            -SevenZipPath $SevenZipPath `
            -ArchivePath $workArchivePath `
            -Password $ArchivePassword `
            -TimeoutSeconds $IntegrityTimeoutSeconds `
            -Logger $Logger
        if (-not $integrityValid) {
            throw "оновлений архів не пройшов перевірку цілісності 7-Zip (7z t)"
        }

        # Верифікація immutability: усі старі entries присутні з тими
        # самими Path+Size+CRC; усі нові додано з правильним розміром.
        $verifyInventory = Get-BRAVOSevenZipArchiveEntries `
            -SevenZipPath $SevenZipPath `
            -ArchivePath $workArchivePath `
            -Password $ArchivePassword `
            -TimeoutSeconds $IntegrityTimeoutSeconds
        if (-not $verifyInventory.Success) {
            throw "контрольний inventory оновленого архіву не вдався: $($verifyInventory.Error)"
        }
        $verifiedByName = @{}
        foreach ($entry in @($verifyInventory.Entries | Where-Object { -not $_.IsDirectory })) {
            $verifiedByName[[System.IO.Path]::GetFileName([string]$entry.Path)] = $entry
        }
        foreach ($oldEntry in @($Plan.ExistingEntries)) {
            $oldName = [System.IO.Path]::GetFileName([string]$oldEntry.Path)
            if (-not $verifiedByName.ContainsKey($oldName)) {
                throw "старий entry '$oldName' зник після оновлення — публікацію скасовано"
            }
            $newEntry = $verifiedByName[$oldName]
            if ([int64]$newEntry.Size -ne [int64]$oldEntry.Size -or
                ([string]$newEntry.Crc) -ne ([string]$oldEntry.Crc)) {
                throw "старий entry '$oldName' змінився (Size/CRC) після оновлення — публікацію скасовано"
            }
        }
        foreach ($newFile in @($Plan.NewFiles)) {
            if (-not $verifiedByName.ContainsKey($newFile.Name)) {
                throw "новий файл '$($newFile.Name)' відсутній в оновленому архіві"
            }
            if ([int64]$verifiedByName[$newFile.Name].Size -ne [int64]$newFile.Length) {
                throw "новий entry '$($newFile.Name)' має неочікуваний розмір"
            }
        }

        # Хеш обчислюється з work-копії ДО публікації; вміст після
        # Replace/Move байт-у-байт той самий.
        $publishedHash = Write-BRAVOTraceArchiveSidecar `
            -ArchivePath $workArchivePath `
            -SidecarPath "$workArchivePath.sha512" `
            -ArchiveLeafName $BacklogGroup.ArchiveName

        $statusOnPublish = if ($Plan.ArchiveExists) { 'UPDATED' } else { 'CREATED' }
        if ($Plan.ArchiveExists) {
            try {
                # Атомарна заміна на тому самому томі (.work усередині Trace\).
                [System.IO.File]::Replace($workArchivePath, $BacklogGroup.ArchivePath, $null)
            } catch {
                # Fallback (нетипові FS без підтримки Replace): rename-стратегія;
                # попередня версія тримається як .bak до успішного Move.
                $backupPath = "$($BacklogGroup.ArchivePath).bak_$([guid]::NewGuid().ToString('N'))"
                Move-Item -LiteralPath $BacklogGroup.ArchivePath -Destination $backupPath -ErrorAction Stop
                try {
                    Move-Item -LiteralPath $workArchivePath -Destination $BacklogGroup.ArchivePath -ErrorAction Stop
                } catch {
                    Move-Item -LiteralPath $backupPath -Destination $BacklogGroup.ArchivePath -ErrorAction Stop
                    throw
                }
                Remove-Item -LiteralPath $backupPath -Force -ErrorAction SilentlyContinue
            }
        } else {
            Move-Item -LiteralPath $workArchivePath -Destination $BacklogGroup.ArchivePath -ErrorAction Stop
        }
        # Sidecar публікується ПІСЛЯ архіву; збій тут доганяється
        # sidecar-регенерацією гілки UP_TO_DATE наступного прогону.
        Move-Item -LiteralPath "$workArchivePath.sha512" -Destination $BacklogGroup.SidecarPath -Force -ErrorAction Stop

        Write-BRAVOLogRotationMessage -Logger $Logger `
            -Message "Добовий архів $($BacklogGroup.ArchiveName): $statusOnPublish, додано $(@($Plan.NewFiles).Count) файл(ів), SHA512 $publishedHash" -Level "SUCCESS"
        return (& $buildResult $statusOnPublish (@($Plan.NewFiles).Count) $null)
    } catch {
        Write-BRAVOLogRotationMessage -Logger $Logger `
            -Message "ПОМИЛКА: оновлення $($BacklogGroup.ArchiveName) не вдалося: $($_.Exception.Message) — попередня версія архіву недоторкана" -Level "ERROR"
        return (& $buildResult 'FAILED' 0 $_.Exception.Message)
    } finally {
        Remove-BRAVOTraceWorkArtifacts -WorkArchivePath $workArchivePath
    }
}

function Send-BRAVOTraceArchiveFile {
    # Безпечна передача ОДНОГО файла з transactional publication: спочатку
    # ПОВНА передача у <ім'я>.new (Resume=On, .filepart усередині WinSCP),
    # верифікація розміру .new, і лише потім заміна фінального імені —
    # попередня валідна remote-версія не втрачається до підтвердження
    # нової. Duck-typed $Session (PutFiles/FileExists/GetFileInfo/
    # MoveFile/RemoveFiles) — той самий контракт, що BazaSync-двигун і
    # фейк-сесія self-test.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Session,
        [Parameter(Mandatory = $true)][string]$LocalPath,
        [Parameter(Mandatory = $true)][string]$RemoteFinalPath,
        [AllowNull()][scriptblock]$Logger
    )

    $localItem = Get-Item -LiteralPath $LocalPath -ErrorAction Stop
    $remoteTempPath = "$RemoteFinalPath.new"
    $transferOptions = New-Object WinSCP.TransferOptions
    $transferOptions.TransferMode = [WinSCP.TransferMode]::Binary
    $transferOptions.ResumeSupport.State = [WinSCP.TransferResumeSupportState]::On

    # Добовий архів між прогонами змінюється, а ім'я те саме: залишок
    # обірваної передачі старої версії не можна докачувати новою.
    $partialRemoval = Remove-BRAVOBazaStaleRemotePartial -Session $Session -RemoteFullPath $remoteTempPath
    if (-not $partialRemoval.Success) {
        return [pscustomobject]@{ Success = $false; RemoteSize = $null; Error = $partialRemoval.Error }
    }
    # Remote-шлях RemoveFiles і джерело MoveFile — маски WinSCP (#366):
    # екрануються, щоб ім'я з `[`/`]` не зачепило сусідній файл. Локальний
    # шлях PutFiles — ні: у ньому `[`/`]` буквальні.
    $transferResult = $Session.PutFiles($LocalPath, $remoteTempPath, $false, $transferOptions)
    if (-not $transferResult.IsSuccess) {
        $failureMessages = @(
            $transferResult.Transfers | Where-Object { $null -ne $_.Error } |
                ForEach-Object { [string]$_.Error.Message }
        )
        $detail = if ($failureMessages.Count -gt 0) { $failureMessages -join '; ' } else { 'невідома помилка передачі' }
        return [pscustomobject]@{ Success = $false; RemoteSize = $null; Error = "передача $remoteTempPath не вдалася: $detail" }
    }
    $tempInfo = $Session.GetFileInfo($remoteTempPath)
    if ($null -eq $tempInfo -or [int64]$tempInfo.Length -ne [int64]$localItem.Length) {
        return [pscustomobject]@{ Success = $false; RemoteSize = $null; Error = "remote розмір $remoteTempPath не збігається з локальним ($($localItem.Length) байт) — публікацію скасовано, попередня версія недоторкана" }
    }
    # Стара версія прибирається ЛИШЕ після верифікованого .new: SFTP-rename
    # не перезаписує ціль, тому шлях звільняється явним RemoveFiles.
    if ($Session.FileExists($RemoteFinalPath)) {
        $removeResult = $Session.RemoveFiles((ConvertTo-BRAVOWinSCPFileMask -Path $RemoteFinalPath))
        if (-not $removeResult.IsSuccess) {
            return [pscustomobject]@{ Success = $false; RemoteSize = $null; Error = "не вдалося звільнити $RemoteFinalPath для публікації нової версії (верифікований .new залишено)" }
        }
    }
    $Session.MoveFile((ConvertTo-BRAVOWinSCPFileMask -Path $remoteTempPath), $RemoteFinalPath)
    $finalInfo = $Session.GetFileInfo($RemoteFinalPath)
    if ($null -eq $finalInfo -or [int64]$finalInfo.Length -ne [int64]$localItem.Length) {
        return [pscustomobject]@{ Success = $false; RemoteSize = $null; Error = "фінальна верифікація $RemoteFinalPath не пройдена після публікації" }
    }
    Write-BRAVOLogRotationMessage -Logger $Logger `
        -Message "SFTP: $RemoteFinalPath опубліковано ($($localItem.Length) байт)" -Level "SUCCESS"
    return [pscustomobject]@{ Success = $true; RemoteSize = [int64]$finalInfo.Length; Error = $null }
}

function Send-BRAVOTraceArchive {
    # Комплект добового архіву: спочатку .mdz, потім .sha512 (sidecar
    # завжди відповідає вже опублікованому архіву; обрив між ними дає
    # застарілий sidecar, який наступний прогін просто перезаллє).
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Session,
        [Parameter(Mandatory = $true)][string]$ArchivePath,
        [Parameter(Mandatory = $true)][string]$SidecarPath,
        [Parameter(Mandatory = $true)][string]$RemoteDirectory,
        [AllowNull()][scriptblock]$Logger
    )

    try {
        $normalizedRemoteDirectory = ([string]$RemoteDirectory).Trim().Trim('/').Replace('\', '/')
        $remoteRoot = if ([string]::IsNullOrWhiteSpace($normalizedRemoteDirectory)) { '' } else { "/$normalizedRemoteDirectory" }
        $remoteArchivePath = "$remoteRoot/$([System.IO.Path]::GetFileName($ArchivePath))"
        # session.PutFiles НЕ створює відсутні remote-каталоги: реальний
        # HOST-11 прогін падав на кожному запуску з "Cannot create remote
        # file '/trace/Trace_YYYYMMDD.mdz.new.filepart'. No such file or
        # directory", бо /trace/ на сервері не існував — і це давало exit 60
        # обслуговування, яке насправді відпрацювало. Канонічний рекурсивний
        # creator уже є в BRAVO.BazaSync (duck-typed по $Session, толерантний
        # до гонки) — використовуємо його, а не другу власну реалізацію.
        # Викликається ОДИН раз на комплект, до обох передач.
        if (-not [string]::IsNullOrWhiteSpace($normalizedRemoteDirectory)) {
            New-BRAVOBazaRemoteDirectoryRecursive -Session $Session -RemoteDirectoryPath $normalizedRemoteDirectory
        }
        $archiveResult = Send-BRAVOTraceArchiveFile `
            -Session $Session `
            -LocalPath $ArchivePath `
            -RemoteFinalPath $remoteArchivePath `
            -Logger $Logger
        if (-not $archiveResult.Success) {
            return [pscustomobject]@{ Success = $false; RemoteArchivePath = $remoteArchivePath; RemoteSize = $null; Error = $archiveResult.Error }
        }
        $sidecarResult = Send-BRAVOTraceArchiveFile `
            -Session $Session `
            -LocalPath $SidecarPath `
            -RemoteFinalPath "$remoteRoot/$([System.IO.Path]::GetFileName($SidecarPath))" `
            -Logger $Logger
        if (-not $sidecarResult.Success) {
            return [pscustomobject]@{ Success = $false; RemoteArchivePath = $remoteArchivePath; RemoteSize = $null; Error = "архів опубліковано, але sidecar не передано: $($sidecarResult.Error)" }
        }
        return [pscustomobject]@{ Success = $true; RemoteArchivePath = $remoteArchivePath; RemoteSize = [int64]$archiveResult.RemoteSize; Error = $null }
    } catch {
        return [pscustomobject]@{ Success = $false; RemoteArchivePath = $null; RemoteSize = $null; Error = $_.Exception.Message }
    }
}

function Connect-BRAVOOwnLogSftpSession {
    # Коротко-живуча SFTP-сесія для вивантаження власного логу наприкінці
    # прогону: Trace-сесія відкривається і закривається всередині фази
    # "TRACE: ДОБОВИЙ АРХІВ І SFTP" — задовго до фінального звіту, тому
    # ПОВНИЙ лог через неї передати неможливо. Той самий канонічний
    # bootstrap-ланцюг, що Trace-фаза (Credential Manager ->
    # Resolve-BRAVOSftpHostName -> New-BRAVOSftpUrl -> WinSCP .NET),
    # включно з обов'язковим SshHostKeyFingerprint — жодних послаблень
    # host-key-перевірки. Будь-який провал -> WARNING і $null: вивантаження
    # власного логу — другорядний/телеметричний ефект, ніколи не критичний.
    [CmdletBinding()]
    param()

    $ownLogSession = $null
    try {
        # #365: імена target-ів — канонічний resolver BRAVO.Credentials (той
        # самий, що збирає секрети для маскування вивантажуваного логу).
        $ownLogLoginTarget = Get-BRAVOCredentialTargetName -CredentialSettings $credentialSettings -Key 'SFTPLogin'
        $ownLogPasswordTarget = Get-BRAVOCredentialTargetName -CredentialSettings $credentialSettings -Key 'SFTPPassword'
        $ownLogLogin = Get-BRAVOCredentialSecret -Target $ownLogLoginTarget
        $ownLogPassword = Get-BRAVOCredentialSecret -Target $ownLogPasswordTarget
        if ([string]::IsNullOrWhiteSpace($ownLogLogin) -or [string]::IsNullOrWhiteSpace($ownLogPassword)) {
            throw "записи Credential Manager '$ownLogLoginTarget'/'$ownLogPasswordTarget' недоступні"
        }
        $ownLogLogin = ([string]$ownLogLogin).Trim()
        $ownLogResolvedHost = Resolve-BRAVOSftpHostName `
            -UserName $ownLogLogin `
            -HostTemplate ([string]$sftpHostTemplate) `
            -FallbackHostName $(if ($null -ne (Get-Variable -Name 'sftpHost' -Scope Global -ErrorAction SilentlyContinue)) { [string](Get-Variable -Name 'sftpHost' -Scope Global).Value } else { $null })
        $ownLogSftpUrl = New-BRAVOSftpUrl `
            -HostName $ownLogResolvedHost `
            -Port ([int]$sftpPort) `
            -UserName $ownLogLogin `
            -Password ([string]$ownLogPassword)
        $ownLogPassword = $null
        $ownLogWinScpComponents = Get-BRAVOWinSCPDotNetComponents -WinSCPPath ([string]$winSCPPath)
        if ($null -eq $ownLogWinScpComponents) {
            throw 'WinSCP .NET-компоненти (WinSCPnet.dll + winscp.exe) не знайдено'
        }
        if ($null -eq ('WinSCP.Session' -as [type])) {
            Add-Type -Path $ownLogWinScpComponents.AssemblyPath -ErrorAction Stop
        }
        $ownLogSessionOptions = New-Object WinSCP.SessionOptions
        $ownLogSessionOptions.ParseUrl($ownLogSftpUrl)
        $ownLogSftpUrl = $null
        $ownLogSessionOptions.SshHostKeyFingerprint = ConvertTo-BRAVOSshHostKeyFingerprint -Value $sftpHostKey
        $ownLogSessionOptions.Timeout = [timespan]::FromSeconds([math]::Max(15, [int]$sftpConnectionTimeoutSeconds))
        $ownLogSession = New-Object WinSCP.Session
        $ownLogSession.ExecutablePath = $ownLogWinScpComponents.ExecutablePath
        $ownLogSession.Open($ownLogSessionOptions)
        return $ownLogSession
    } catch {
        if ($null -ne $ownLogSession) {
            try { $ownLogSession.Dispose() } catch {
                # Прибирання після провалу відкриття — початкова помилка
                # (WARNING нижче) важливіша за помилку Dispose.
            }
        }
        Write-Log "Власний лог: SFTP-сесію не відкрито: $($_.Exception.Message)" -Level "WARNING"
        return $null
    }
}

function Send-BRAVOOwnLogFile {
    # Best-effort вивантаження ОДНОГО власного файлу (live-лог прогону,
    # знімок range_id_log.json) на SFTP. Другорядний/телеметричний ефект для
    # ДВОХ наявних (не змінених) викликів нижче — провал лише WARNING,
    # ніколи не встановлює $script:criticalErrorOccurred і не впливає на
    # exit code; обидва викликають функцію як bare statement і НЕ читають
    # результат.
    #
    # #364 (review, P0): для Invoke-BRAVOMaintenanceRuntimeLogSync (нижче)
    # функція ПОВЕРТАЄ Success/Error явно -- раніше не повертала нічого, і
    # викликач вважав спробу успішною, якщо функція просто не кинула виняток
    # (а вона НІКОЛИ не кидає -- усе ловиться тут же). Це означало, що
    # реальний провал передачі (мережа, диск на віддаленому боці, збій
    # сесії) усе одно писався в ledger як доставлений і НІКОЛИ не
    # повторювався -- мовчазна втрата файлу, той самий клас, що й #332, яку
    # цей PR мав фіксувати. [pscustomobject] Success/Error тут не псує два
    # наявні bare-виклики: вони результат не читають.
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]$Session,
        [Parameter(Mandatory = $true)][string]$LocalLogPath,
        [Parameter(Mandatory = $true)][string]$RemoteDirectory,
        # Remote-ім'я за замовчуванням — локальне ім'я файлу; для файлів із
        # константним локальним ім'ям (range_id_log.json) передається
        # унікальне ім'я з run-id, щоб прогони не перезаписували один одного.
        [string]$RemoteFileName,
        [AllowNull()][scriptblock]$Logger
    )
    try {
        if (-not (Test-Path -LiteralPath $LocalLogPath -PathType Leaf)) {
            # Локального файлу зараз немає -- нічого вивантажувати, це не
            # відмова передачі (не варто позначати як Failed для retry-логіки).
            return [pscustomobject]@{ Success = $true; Error = $null }
        }
        if ([string]::IsNullOrWhiteSpace($RemoteFileName)) {
            $RemoteFileName = [System.IO.Path]::GetFileName($LocalLogPath)
        }
        $normalizedRemoteDirectory = ([string]$RemoteDirectory).Trim().Trim('/').Replace('\', '/')
        $remoteRoot = if ([string]::IsNullOrWhiteSpace($normalizedRemoteDirectory)) { '' } else { "/$normalizedRemoteDirectory" }
        if (-not [string]::IsNullOrWhiteSpace($normalizedRemoteDirectory)) {
            New-BRAVOBazaRemoteDirectoryRecursive -Session $Session -RemoteDirectoryPath $normalizedRemoteDirectory
        }
        $ownLogResult = Send-BRAVOTraceArchiveFile `
            -Session $Session `
            -LocalPath $LocalLogPath `
            -RemoteFinalPath "$remoteRoot/$RemoteFileName" `
            -Logger $Logger
        if (-not $ownLogResult.Success) {
            Write-Log "Власний лог: передача $LocalLogPath не вдалася: $($ownLogResult.Error)" -Level "WARNING"
        }
        return [pscustomobject]@{ Success = [bool]$ownLogResult.Success; Error = $ownLogResult.Error }
    } catch {
        Write-Log "Власний лог: передача $LocalLogPath не вдалася: $($_.Exception.Message)" -Level "WARNING"
        return [pscustomobject]@{ Success = $false; Error = $_.Exception.Message }
    }
}

# ===== R3-1/R3-3 (PR #136, третє коло review): гарантований, ідемпотентний
# epilogue вивантаження власного логу Maintenance =====
function Invoke-BRAVOMaintenanceOwnLogUpload {
    # Попередня реалізація викликалась РІВНО ОДИН РАЗ послідовним кодом
    # безпосередньо ПЕРЕД AutoShutdown — тобто лише на "щасливому" шляху
    # завершення. Кожен ранній `exit N` у цьому файлі (no-op recovery,
    # provал preflight вільного місця, зайнятий lock, провал відновлення
    # служб) обходив цей код повністю — саме на цих шляхах діагностичний
    # лог найпотрібніший, і саме там він ніколи не вивантажувався.
    #
    # Функція тепер ідемпотентна ($script:maintenanceOwnLogUploadAttempted)
    # і має ДВА call site:
    #   1) той самий, що й раніше — ПЕРЕД AutoShutdown (зберігає вже
    #      закритий P2-6 ordering: upload СТРОГО до shutdown на щасливому
    #      шляху, інакше довелося б заново відкривати той тред);
    #   2) у зовнішньому `finally`, що обгортає ввесь файл (рядок ~70) —
    #      покриває будь-який ранній `exit` і необроблений виняток.
    # Ідемпотентний прапорець гарантує "рівно один раз" незалежно від
    # того, який з двох call site спрацював першим, і ніколи не вантажить
    # лог удруге на щасливому шляху.
    if ($script:maintenanceOwnLogUploadAttempted) { return }
    $script:maintenanceOwnLogUploadAttempted = $true

    try {
        # P1-паралель (round-2 review, той самий баг колись був у Archive):
        # Complete-BRAVOConfigurationLoad проєктує componentSettings/
        # storageEffective ЛИШЕ у $global:, ніколи у script-scope. Крах ДО
        # завантаження конфігурації (componentSettings ще не існує) —
        # трактується як "вивантажити нічого", а не друга помилка.
        if (-not (Get-Variable -Name componentSettings -Scope Global -ErrorAction SilentlyContinue) -or
            -not (Get-Variable -Name storageEffective -Scope Global -ErrorAction SilentlyContinue)) {
            return
        }
        if (-not ([bool]$componentSettings.SFTP.MaintenanceLogUploadEnabled -and
                [bool]$storageEffective.SFTP.Enabled)) {
            return
        }
        if (-not (Get-Variable -Name LOG_FILE -Scope Script -ErrorAction SilentlyContinue) -or
            [string]::IsNullOrWhiteSpace([string]$LOG_FILE) -or
            -not (Test-Path -LiteralPath $LOG_FILE -PathType Leaf)) {
            return
        }

        $ownLogUploadSession = $null
        $ownRangeIdLogSnapshotPath = $null
        $ownLogMaskedCopyPath = $null
        $ownRangeIdLogMaskedCopyPath = $null
        try {
            # #365: на SFTP іде лише МАСКОВАНА копія — точні значення секретів
            # Credential Manager замінено на *** незалежно від ключових слів.
            # Недоступний/відсутній target пропускається з INFO (вивантаження
            # триває, решта секретів маскується); збій самого маскування —
            # виняток -> catch нижче -> WARNING і НІЧОГО не вивантажено
            # (fail-closed: немаскований лог ніколи не йде назовні). Секрети
            # збираються ДО копії, тож INFO-рядок потрапляє у вивантажену копію.
            $ownLogMaskSet = Get-BRAVOLogMaskSecretSet -CredentialSettings (Get-Variable -Name credentialSettings -ValueOnly -ErrorAction SilentlyContinue)
            if (@($ownLogMaskSet.Skipped).Count -gt 0) {
                Write-Log ("Власний лог: маскування — target-и Credential Manager пропущено: " +
                    ((@($ownLogMaskSet.Skipped) | ForEach-Object { "$($_.Target) ($($_.Reason))" }) -join ', ')) -Level "INFO"
            }
            $ownLogMaskedCopyPath = New-BRAVOMaskedLogCopy -Path $LOG_FILE -KnownSecret $ownLogMaskSet.Secrets
            $ownLogUploadSession = Connect-BRAVOOwnLogSftpSession
            if ($null -ne $ownLogUploadSession) {
                $ownLogRemoteDirectory = [string]$sftpDirectories.MaintenanceLog
                # Копія має те саме ім'я файлу, що й живий лог, тому
                # remote-ім'я не змінюється.
                [void](Send-BRAVOOwnLogFile `
                    -Session $ownLogUploadSession `
                    -LocalLogPath $ownLogMaskedCopyPath `
                    -RemoteDirectory $ownLogRemoteDirectory `
                    -Logger $null)

                # R3-3 (round-3 review): range_id_log.json пише служба
                # BRAVO КОНКУРЕНТНО з цим прогоном (toolkit його лише
                # читає). Пряме читання живого шляху ДВІЧІ (розмір у
                # Get-Item всередині Send-BRAVOTraceArchiveFile, потім
                # вміст під час PutFiles) створювало TOCTOU-вікно: append
                # між ними ламав перевірку розміру, а перезапис тієї самої
                # довжини проходив перевірку, вивантаживши неузгоджений
                # проміжний стан. Один локальний snapshot СТВОРЮЄТЬСЯ ПЕРШИМ,
                # і розмір/hash/upload/verification відбуваються ЛИШЕ на
                # ньому — живий шлях після цього моменту більше не
                # читається. Знімок прибирається у внутрішньому finally
                # незалежно від успіху/провалу.
                $ownRangeIdLogPath = Get-BRAVOSystemRangeIdLogPath
                if (-not [string]::IsNullOrWhiteSpace([string]$ownRangeIdLogPath) -and
                    (Test-Path -LiteralPath $ownRangeIdLogPath -PathType Leaf)) {
                    $ownRangeIdLogSnapshotPath = Join-Path ([System.IO.Path]::GetTempPath()) `
                        ("BRAVO_range_id_log_snapshot_{0}.json" -f [guid]::NewGuid().ToString('N'))
                    try {
                        [System.IO.File]::Copy($ownRangeIdLogPath, $ownRangeIdLogSnapshotPath, $true)
                        $ownRangeIdLogSnapshotHash = (Get-BRAVOFileHash -Path $ownRangeIdLogSnapshotPath -Algorithm SHA256).Hash
                        Write-Log "Власний лог: знімок range_id_log.json створено ($ownRangeIdLogSnapshotPath, SHA256=$ownRangeIdLogSnapshotHash)" -Level "DEBUG"
                        # #365: маскована копія знімка; збій -> catch нижче,
                        # знімок НЕ вивантажується (fail-closed).
                        $ownRangeIdLogMaskedCopyPath = New-BRAVOMaskedLogCopy -Path $ownRangeIdLogSnapshotPath -KnownSecret $ownLogMaskSet.Secrets
                        [void](Send-BRAVOOwnLogFile `
                            -Session $ownLogUploadSession `
                            -LocalLogPath $ownRangeIdLogMaskedCopyPath `
                            -RemoteDirectory $ownLogRemoteDirectory `
                            -RemoteFileName ("range_id_log_{0}.json" -f $maintenanceLogRunId) `
                            -Logger $null)
                    } catch {
                        Write-Log "Власний лог: не вдалося створити знімок range_id_log.json: $($_.Exception.Message)" -Level "WARNING"
                    }
                }
            }
        } catch {
            Write-Log "Власний лог: вивантаження на SFTP не вдалося: $($_.Exception.Message)" -Level "WARNING"
        } finally {
            if ($null -ne $ownLogUploadSession) {
                try { $ownLogUploadSession.Dispose() } catch {
                    # Best-effort закриття сесії — помилка Dispose тут уже ні
                    # на що не впливає (лог передано або WARNING вже записано).
                }
            }
            if (-not [string]::IsNullOrWhiteSpace([string]$ownRangeIdLogSnapshotPath) -and
                (Test-Path -LiteralPath $ownRangeIdLogSnapshotPath -PathType Leaf)) {
                Remove-Item -LiteralPath $ownRangeIdLogSnapshotPath -Force -ErrorAction SilentlyContinue
            }
            Remove-BRAVOMaskedLogCopy -Path $ownLogMaskedCopyPath
            Remove-BRAVOMaskedLogCopy -Path $ownRangeIdLogMaskedCopyPath
        }
    } catch {
        try {
            Write-Log "Власний лог: вивантаження на SFTP не вдалося: $($_.Exception.Message)" -Level "WARNING"
        } catch {
            # Найранніший крах: навіть Write-Log може бути недоступний.
        }
    }
}

# #364: синхронізація ДОЗВОЛЕНИХ runtime-журналів (allowlist, BRAVO.LogSync)
# на SFTP. Той самий ідемпотентний прапорець-за-функцією, що
# Invoke-BRAVOMaintenanceOwnLogUpload, але call site лише ОДИН — свідомо
# НЕ у зовнішньому `finally` (issue #364: "Без виклику з finally після
# ранніх виходів") — ранній exit означає, що lock і підсумок прогону ще
# не визначені, а саме це вимога архітектури issue ("лише коли процес
# володіє operation lock і вже визначено підсумок прогону"). Другорядний/
# телеметричний ефект: провал — лише WARNING (SuccessWithWarnings(10) за
# наявний канонічний шлях Write-Log, без нового коду виходу), ніколи не
# $script:criticalErrorOccurred.
function Invoke-BRAVOMaintenanceRuntimeLogSync {
    if ($script:maintenanceRuntimeLogSyncAttempted) { return }
    $script:maintenanceRuntimeLogSyncAttempted = $true

    try {
        if (-not (Get-Variable -Name componentSettings -Scope Global -ErrorAction SilentlyContinue) -or
            -not (Get-Variable -Name storageEffective -Scope Global -ErrorAction SilentlyContinue)) {
            return
        }
        # #364 рішення власника #2: окремий тумблер, дефолт $false для
        # наявних установок (componentSettings.SFTP.RuntimeLogSyncEnabled).
        if (-not ([bool]$componentSettings.SFTP.RuntimeLogSyncEnabled -and
                [bool]$storageEffective.SFTP.Enabled)) {
            return
        }
        # $LOG_DIR — незкваліфіковане присвоєння всередині ОБГОРТКИ
        # Invoke-BRAVOMaintenance (не $script:/$global:); ця функція вкладена
        # в ту саму обгортку, тож звичайний (без scope) доступ коректно
        # резолвиться через lexical scope chain — саме так уже читає
        # $LOG_FILE/$ARC_DIR решта файлу. Get-Variable -Scope Script/Global
        # тут НЕ підійшов би: $LOG_DIR не живе в жодному з цих двох scope.
        if ([string]::IsNullOrWhiteSpace([string]$LOG_DIR) -or
            -not (Test-Path -LiteralPath $LOG_DIR -PathType Container)) {
            return
        }
        # $stateRoot — $global: (BRAVO.Configuration.Derivation.psm1), той
        # самий принцип, що componentSettings/storageEffective вище.
        if (-not (Get-Variable -Name stateRoot -Scope Global -ErrorAction SilentlyContinue) -or
            [string]::IsNullOrWhiteSpace([string]$stateRoot)) {
            return
        }

        $runtimeLogSyncSession = $null
        try {
            $runtimeLogSyncSession = Connect-BRAVOOwnLogSftpSession
            if ($null -eq $runtimeLogSyncSession) { return }

            $runtimeLogSyncMaskSet = Get-BRAVOLogMaskSecretSet -CredentialSettings (Get-Variable -Name credentialSettings -ValueOnly -ErrorAction SilentlyContinue)
            # #364 рішення власника #4: сегмент хоста у віддаленому шляху —
            # computername відповідає за розрізнення серверів парку на
            # спільному SFTP-акаунті (альтернатива "один акаунт = один
            # сервер" задокументована в issue, але явний сегмент безпечніший
            # за мовчазне припущення).
            $runtimeLogSyncRemoteDirectory = "$([string]$sftpDirectories.RuntimeLogs)/$env:COMPUTERNAME"

            $runtimeLogSyncResult = Invoke-BRAVOLogSyncRun `
                -LogsDirectory $LOG_DIR `
                -StateRoot $stateRoot `
                -RemoteDirectory $runtimeLogSyncRemoteDirectory `
                -MaskFile { param($localPath) New-BRAVOMaskedLogCopy -Path $localPath -KnownSecret $runtimeLogSyncMaskSet.Secrets } `
                -RemoveMaskedCopy { param($maskedPath) Remove-BRAVOMaskedLogCopy -Path $maskedPath } `
                -UploadFile {
                    param($localPath, $remoteDirectory, $remoteFileName)
                    try {
                        # Review (P0): Send-BRAVOOwnLogFile тепер явно повертає
                        # Success/Error -- раніше тут вважали спробу успішною,
                        # якщо функція просто не кинула виняток (а вона ніколи
                        # не кидає, бо ловить усе сама), тож реальний провал
                        # передачі писався в ledger як доставлений і ніколи не
                        # повторювався.
                        Send-BRAVOOwnLogFile `
                            -Session $runtimeLogSyncSession `
                            -LocalLogPath $localPath `
                            -RemoteDirectory $remoteDirectory `
                            -RemoteFileName $remoteFileName `
                            -Logger $null
                    } catch {
                        [pscustomobject]@{ Success = $false; Error = $_.Exception.Message }
                    }
                } `
                -IsSessionHealthy { [bool]$runtimeLogSyncSession.Opened }

            if ($runtimeLogSyncResult.OversizedSkipped.Count -gt 0) {
                Write-Log ("Runtime-логи: файл(и) більші за MaxTotalBytes пропущено назавжди (ніколи не влізуть у бюджет): " +
                    ($runtimeLogSyncResult.OversizedSkipped -join ', ')) -Level "WARNING"
            }
            if ($runtimeLogSyncResult.Failed -gt 0) {
                Write-Log ("Runtime-логи: $($runtimeLogSyncResult.Failed) з $($runtimeLogSyncResult.Attempted) файл(ів) не вивантажено: " +
                    ($runtimeLogSyncResult.Errors -join '; ')) -Level "WARNING"
            } elseif ($runtimeLogSyncResult.Uploaded -gt 0) {
                Write-Log "Runtime-логи: вивантажено $($runtimeLogSyncResult.Uploaded) файл(ів) -> $runtimeLogSyncRemoteDirectory" -Level "SUCCESS"
            }
        } catch {
            Write-Log "Runtime-логи: синхронізація на SFTP не вдалася: $($_.Exception.Message)" -Level "WARNING"
        } finally {
            if ($null -ne $runtimeLogSyncSession) {
                try { $runtimeLogSyncSession.Dispose() } catch {
                    # Best-effort закриття сесії.
                }
            }
        }
    } catch {
        try {
            Write-Log "Runtime-логи: синхронізація на SFTP не вдалася: $($_.Exception.Message)" -Level "WARNING"
        } catch {
            # Найранніший крах: навіть Write-Log може бути недоступний.
        }
    }
}

# Одноразова (idempotent) автоміграція журнальних архівів на SFTP зі
# старого плаского каталогу (типово trace/) у нову структуру logs/
# (типово logs/trace/). Лише remote-move з верифікацією, БЕЗ видалень:
# файл або доведено з'явився в цілі і зник із джерела, або лишається в
# legacy до наступного прогону. Конфлікт імені в цілі — ERROR, нічого не
# перезаписується. Помилки видимі, але не блокують подальші передачі.
function Invoke-BRAVOTraceRemoteLogMigration {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Session,
        [Parameter(Mandatory = $true)][string]$LegacyDirectory,
        [Parameter(Mandatory = $true)][string]$TargetDirectory,
        [AllowNull()][scriptblock]$Logger,
        # 5.2.1: рівень колізії імені в цільовому каталозі. 'ERROR' (дефолт,
        # семантика trace-міграції незмінна) рахує колізію в Errors;
        # 'WARNING' (міграція legacy archiv -> model, рішення власника)
        # лишає файл на місці з попередженням, без Errors — колізія там
        # означає, що АКТУАЛЬНІША копія вже в цілі, і це не привід для
        # критичного статусу прогону.
        [ValidateSet('ERROR', 'WARNING')][string]$ConflictLevel = 'ERROR'
    )

    $result = [pscustomobject]@{
        Attempted = 0
        Moved = 0
        Conflicts = 0
        Errors = 0
    }

    $legacyNormalized = ([string]$LegacyDirectory).Trim().Trim('/').Replace('\', '/')
    $targetNormalized = ([string]$TargetDirectory).Trim().Trim('/').Replace('\', '/')
    if ([string]::IsNullOrWhiteSpace($legacyNormalized) -or
        [string]::IsNullOrWhiteSpace($targetNormalized) -or
        [string]::Equals($legacyNormalized, $targetNormalized, [System.StringComparison]::OrdinalIgnoreCase)) {
        return $result
    }
    $legacyRoot = "/$legacyNormalized"
    $targetRoot = "/$targetNormalized"

    try {
        if (-not $Session.FileExists($legacyRoot)) {
            return $result
        }
        $legacyListing = $Session.ListDirectory($legacyRoot)
        $legacyArchiveFiles = @($legacyListing.Files | Where-Object {
            -not $_.IsDirectory -and $_.Name -match '\.mdz(\.sha512)?$'
        })
        if (@($legacyArchiveFiles).Count -eq 0) {
            return $result
        }

        Write-BRAVOLogRotationMessage -Logger $Logger `
            -Message "Міграція SFTP: $legacyRoot -> $targetRoot — файлів до перенесення: $(@($legacyArchiveFiles).Count)" -Level "INFO"
        New-BRAVOBazaRemoteDirectoryRecursive -Session $Session -RemoteDirectoryPath $targetNormalized

        foreach ($legacyFile in $legacyArchiveFiles) {
            $result.Attempted++
            $sourcePath = "$legacyRoot/$($legacyFile.Name)"
            $targetPath = "$targetRoot/$($legacyFile.Name)"
            try {
                if ($Session.FileExists($targetPath)) {
                    $result.Conflicts++
                    if ($ConflictLevel -eq 'ERROR') {
                        $result.Errors++
                        Write-BRAVOLogRotationMessage -Logger $Logger `
                            -Message "ПОМИЛКА: міграція SFTP — у $targetRoot вже існує $($legacyFile.Name); файл залишено в $legacyRoot (нічого не перезаписано)" -Level "ERROR"
                    } else {
                        Write-BRAVOLogRotationMessage -Logger $Logger `
                            -Message "Міграція SFTP: у $targetRoot вже існує $($legacyFile.Name); файл залишено в $legacyRoot (нічого не перезаписано)" -Level "WARNING"
                    }
                    continue
                }
                $Session.MoveFile((ConvertTo-BRAVOWinSCPFileMask -Path $sourcePath), $targetPath)
                if ($Session.FileExists($targetPath) -and -not $Session.FileExists($sourcePath)) {
                    $result.Moved++
                    Write-BRAVOLogRotationMessage -Logger $Logger `
                        -Message "Міграція SFTP: $($legacyFile.Name) -> $targetRoot" -Level "SUCCESS"
                } else {
                    $result.Errors++
                    Write-BRAVOLogRotationMessage -Logger $Logger `
                        -Message "ПОМИЛКА: міграція SFTP — стан $($legacyFile.Name) після MoveFile не підтверджено (ціль: $($Session.FileExists($targetPath)); джерело зникло: $(-not $Session.FileExists($sourcePath)))" -Level "ERROR"
                }
            } catch {
                $result.Errors++
                Write-BRAVOLogRotationMessage -Logger $Logger `
                    -Message "ПОМИЛКА: міграція SFTP $($legacyFile.Name): $($_.Exception.Message) — файл залишено в $legacyRoot" -Level "ERROR"
            }
        }
        Write-BRAVOLogRotationMessage -Logger $Logger `
            -Message "Міграція SFTP завершена: перенесено $($result.Moved) з $($result.Attempted); помилок: $($result.Errors)" `
            -Level $(if ([int]$result.Errors -gt 0) { 'WARNING' } else { 'SUCCESS' })
    } catch {
        $result.Errors++
        Write-BRAVOLogRotationMessage -Logger $Logger `
            -Message "ПОМИЛКА: міграція SFTP $legacyRoot -> $targetRoot не виконана: $($_.Exception.Message)" -Level "ERROR"
    }
    return $result
}

function Invoke-BRAVOLegacyModelArchiveLocalMigration {
    # Одноразова (idempotent) міграція legacy-розкладки локальних архівів
    # MODEL: старий комплект (ARCHIV_LIMS-ера) писав архіви у
    # <BackupRoot>\ARCHIV\LIMS, поточний — у <BackupRoot>\MODEL. Переносимо
    # вміст пофайлово (той самий принцип, що SFTP-міграція trace/ вище):
    # НІЧОГО не перезаписуємо і не видаляємо — колізія імені лишає старий
    # файл на місці з WARNING (рішення власника 2026-08-26); невдалий
    # перенос (файл залочено) — WARNING, наступний нічний прогін повторить.
    # Порожній legacy-каталог (і його порожній батько ARCHIV) прибираються.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$LegacyDirectory,
        [Parameter(Mandatory = $true)][string]$TargetDirectory
    )

    $result = [pscustomobject]@{
        Attempted = 0
        Moved = 0
        Conflicts = 0
        Errors = 0
    }

    try {
        if (-not (Test-Path -LiteralPath $LegacyDirectory -PathType Container)) {
            return $result
        }
        $legacyFiles = @((New-Object System.IO.DirectoryInfo($LegacyDirectory)).EnumerateFiles())
        if (@($legacyFiles).Count -gt 0) {
            Write-Log -Message ("Міграція legacy-архівів MODEL: $LegacyDirectory -> $TargetDirectory — " +
                "файлів до перенесення: $(@($legacyFiles).Count)") -Level "INFO"
            if (-not (Test-Path -LiteralPath $TargetDirectory -PathType Container)) {
                [void](New-Item -ItemType Directory -Path $TargetDirectory -Force -ErrorAction Stop)
            }
            foreach ($legacyFile in $legacyFiles) {
                $result.Attempted++
                $targetPath = Join-Path $TargetDirectory $legacyFile.Name
                try {
                    if (Test-Path -LiteralPath $targetPath) {
                        $result.Conflicts++
                        Write-Log -Message ("Міграція legacy-архівів MODEL: у $TargetDirectory вже існує " +
                            "$($legacyFile.Name); файл залишено в $LegacyDirectory (нічого не перезаписано)") -Level "WARNING"
                        continue
                    }
                    [System.IO.File]::Move($legacyFile.FullName, $targetPath)
                    $result.Moved++
                } catch {
                    $result.Errors++
                    Write-Log -Message ("Міграція legacy-архівів MODEL: не вдалося перенести " +
                        "$($legacyFile.Name): $($_.Exception.Message) — файл залишено, наступний прогін повторить") -Level "WARNING"
                }
            }
            Write-Log -Message ("Міграція legacy-архівів MODEL завершена: перенесено $($result.Moved) з " +
                "$($result.Attempted); колізій: $($result.Conflicts); помилок: $($result.Errors)") `
                -Level $(if ([int]$result.Errors -gt 0 -or [int]$result.Conflicts -gt 0) { 'WARNING' } else { 'INFO' })
        }

        # Прибирання порожніх legacy-каталогів: спершу LIMS, потім батько
        # ARCHIV — лише коли вони СПРАВДІ порожні (жодних файлів і
        # підкаталогів; будь-який залишок робить прибирання неможливим і
        # видимим у лозі вище — нічого не видаляємо рекурсивно).
        $legacyDirectoryInfo = New-Object System.IO.DirectoryInfo($LegacyDirectory)
        if ($legacyDirectoryInfo.Exists -and
            @($legacyDirectoryInfo.EnumerateFileSystemInfos()).Count -eq 0) {
            $legacyDirectoryInfo.Delete()
            Write-Log -Message "Порожній legacy-каталог видалено: $LegacyDirectory" -Level "INFO"
            $legacyParent = $legacyDirectoryInfo.Parent
            if ($null -ne $legacyParent -and $legacyParent.Exists -and
                [string]::Equals($legacyParent.Name, 'ARCHIV', [System.StringComparison]::OrdinalIgnoreCase) -and
                @($legacyParent.EnumerateFileSystemInfos()).Count -eq 0) {
                $legacyParent.Delete()
                Write-Log -Message "Порожній legacy-каталог видалено: $($legacyParent.FullName)" -Level "INFO"
            }
        }
    } catch {
        $result.Errors++
        Write-Log -Message ("Міграція legacy-архівів MODEL не виконана: $($_.Exception.Message) — " +
            "наявні архіви не зачеплено, наступний прогін повторить") -Level "WARNING"
    }
    return $result
}

# ===== P2-7 (PR #136 review): persisted completion state для
# RawSourceGraceDays =====
# Без цього стану КОЖЕН Maintenance-прогін під час grace-вікна знову бачив
# grace-retained джерела в backlog (Get-BRAVOTraceArchiveBacklog сканує
# файли на диску, а не "чи вже опубліковано") -> повторний
# Update-BRAVOTraceDailyArchive + повторний Send-BRAVOTraceArchive
# незмінного архіву щодня, аж до кінця grace-вікна. Той самий
# self-contained підхід (CommonApplicationData\BRAVO\State, атомарний
# temp+File.Replace), що BRAVO_LEGACY_SWEEP_STATE.json вище — окремий файл
# на ComponentLabel (Trace/exchangAPI не діляться станом).
function Get-BRAVOTraceGraceCompletionStatePath {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$ComponentLabel)

    $programDataRoot = [Environment]::GetFolderPath('CommonApplicationData')
    if ([string]::IsNullOrWhiteSpace($programDataRoot)) {
        throw 'CommonApplicationData недоступний для grace-completion state'
    }
    $safeLabel = ([string]$ComponentLabel) -replace '[^A-Za-z0-9_-]', '_'
    return Join-Path $programDataRoot "BRAVO\State\BRAVO_TRACE_GRACE_COMPLETION_$safeLabel.json"
}

function Read-BRAVOTraceGraceCompletionState {
    # Порожній Hashtable = маркера немає АБО він нечитабельний/пошкоджений/
    # незнайомий schemaVersion. НАВМИСНО протилежний fail-напрям до Legacy
    # Sweep: там corrupt state -> не повторювати (одноразова зручність).
    # Тут corrupt/невідомий state -> ЗАВЖДИ реобробити дату повністю
    # (заново verify+upload) — краще зайва передача незмінного архіву, ніж
    # помилково пропущена реальна зміна джерела/архіву і, як наслідок,
    # видалення джерела, яке насправді розійшлося з опублікованим станом.
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$Path)

    if (-not [IO.File]::Exists($Path)) { return @{} }
    try {
        $raw = [IO.File]::ReadAllText($Path, (New-Object Text.UTF8Encoding($false)))
        $parsed = $raw | ConvertFrom-Json -ErrorAction Stop
        if ($null -eq $parsed.PSObject.Properties['schemaVersion'] -or [int]$parsed.schemaVersion -ne 1) { return @{} }
        if ($null -eq $parsed.PSObject.Properties['entries']) { return @{} }
        $result = @{}
        foreach ($property in $parsed.entries.PSObject.Properties) {
            $result[$property.Name] = $property.Value
        }
        return $result
    } catch {
        return @{}
    }
}

function Write-BRAVOTraceGraceCompletionState {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][hashtable]$Entries
    )

    $stateDirectory = Split-Path -Path $Path -Parent
    if (-not [IO.Directory]::Exists($stateDirectory)) {
        [void][IO.Directory]::CreateDirectory($stateDirectory)
    }
    $state = [ordered]@{
        schemaVersion = 1
        entries = $Entries
    }
    $temporaryStatePath = Join-Path $stateDirectory ('.BRAVO_TRACE_GRACE_{0}.tmp' -f [guid]::NewGuid().ToString('N'))
    $backupStatePath = Join-Path $stateDirectory ('.BRAVO_TRACE_GRACE_{0}.bak' -f [guid]::NewGuid().ToString('N'))
    $stateReplaced = $false
    try {
        $json = $state | ConvertTo-Json -Depth 8
        [IO.File]::WriteAllText($temporaryStatePath, $json, (New-Object Text.UTF8Encoding($false)))
        if ([IO.File]::Exists($Path)) {
            # .NET Framework відхиляє null-backup у Replace — тому явний шлях.
            [IO.File]::Replace($temporaryStatePath, $Path, $backupStatePath)
            $stateReplaced = $true
        } else {
            [IO.File]::Move($temporaryStatePath, $Path)
        }
    } finally {
        if ([IO.File]::Exists($temporaryStatePath)) {
            [IO.File]::Delete($temporaryStatePath)
        }
        if ($stateReplaced -and [IO.File]::Exists($backupStatePath)) {
            Remove-Item -LiteralPath $backupStatePath -Force -ErrorAction SilentlyContinue
        }
    }
}

function Test-BRAVOTraceGraceCompletionCurrent {
    # Ідентичність джерела НЕ лише ім'я файлу (вимога review): ім'я + Size +
    # LastWriteTimeUtc порівнюються для КОЖНОГО ще не видаленого джерела в
    # групі, плюс Size і SHA512 самого локального .mdz. Будь-яка
    # розбіжність (з'явився новий файл, розмір/час джерела змінився,
    # локальний архів перезаписано/зник) -> $false -> викликач повторює
    # повну верифікацію+передачу замість помилкового skip.
    #
    # P2 (PR #136 review, r3943997861): SidecarPath ТЕЖ входить в
    # ідентичність, не лише .mdz. Без цього пошкоджений/видалений .sha512
    # лишався б непоміченим — skip-шлях ніколи не викликає
    # Update-BRAVOTraceDailyArchive (а отже й
    # Test-BRAVOTraceArchiveSidecarCurrent-репарацію всередині нього), і
    # після видалення сирих джерел та очищення grace-стану полагодити
    # sidecar вже нізвідки.
    #
    # R3-2 (PR #136, третє коло review): DestinationIdentity/RemoteDirectory
    # ТЕЖ входять в ідентичність. Без цього зміна SFTP-акаунта чи
    # sftpDirectories.TraceLogs/ExchangeApiLogs під час grace-вікна
    # лишалась непоміченою — skip продовжувався на СТАРЕ (уже незмінне)
    # призначення, а після завершення grace джерело видалялось, попри те
    # що новий сервер його ніколи не отримував.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Entry,
        [Parameter(Mandatory = $true)][string]$ArchivePath,
        [Parameter(Mandatory = $true)][string]$SidecarPath,
        [Parameter(Mandatory = $true)][array]$CurrentSources,
        [string]$DestinationIdentity = '',
        [string]$RemoteDirectory = ''
    )

    if ($null -eq $Entry) { return $false }
    foreach ($requiredProperty in @('archiveSize', 'archiveHash', 'publishedNames', 'sources', 'verifiedAtUtc',
            'destinationIdentity', 'remoteDirectory', 'remoteFinalPath', 'remoteSize')) {
        if ($null -eq $Entry.PSObject.Properties[$requiredProperty]) { return $false }
    }
    if (-not (Test-Path -LiteralPath $ArchivePath -PathType Leaf)) { return $false }
    if (-not (Test-BRAVOTraceArchiveSidecarCurrent -ArchivePath $ArchivePath -SidecarPath $SidecarPath)) { return $false }

    $currentNormalizedRemoteDirectory = ([string]$RemoteDirectory).Trim().Trim('/').Replace('\', '/')
    if ([string]$Entry.destinationIdentity -ne [string]$DestinationIdentity -or
        [string]$Entry.remoteDirectory -ne $currentNormalizedRemoteDirectory) {
        return $false
    }
    # Той самий умовний формат, що Send-BRAVOTraceArchive/Send-
    # BRAVOTraceArchiveFile нижче: порожній RemoteDirectory дає "/<файл>",
    # а НЕ "//<файл>" — інакше цей запис ніколи б не збігся з реально
    # опублікованим шляхом при порожньому/кореневому призначенні.
    $expectedRemoteRoot = if ([string]::IsNullOrWhiteSpace($currentNormalizedRemoteDirectory)) { '' } else { "/$currentNormalizedRemoteDirectory" }
    $expectedRemoteFinalPath = "$expectedRemoteRoot/$([System.IO.Path]::GetFileName($ArchivePath))"
    if ([string]$Entry.remoteFinalPath -ne $expectedRemoteFinalPath) { return $false }

    $storedSources = @($Entry.sources)
    if (@($CurrentSources).Count -ne $storedSources.Count) { return $false }
    for ($i = 0; $i -lt $storedSources.Count; $i++) {
        if ([string]$storedSources[$i].name -ne [string]$CurrentSources[$i].Name -or
            [int64]$storedSources[$i].size -ne [int64]$CurrentSources[$i].Size -or
            [string]$storedSources[$i].lastWriteTimeUtc -ne [string]$CurrentSources[$i].LastWriteTimeUtc) {
            return $false
        }
    }

    try {
        $currentArchiveInfo = Get-Item -LiteralPath $ArchivePath -ErrorAction Stop
        if ([int64]$currentArchiveInfo.Length -ne [int64]$Entry.archiveSize) { return $false }
        $currentHash = (Get-BRAVOFileHash -Path $ArchivePath -Algorithm SHA512).Hash
        if ([string]$currentHash -ne [string]$Entry.archiveHash) { return $false }
    } catch {
        return $false
    }
    return $true
}

# ===== R4-3 (PR #136, четверте коло review): persisted local
# completion-state НЕ Є достатньою гарантією для skip/видалення джерела —
# сервер міг видалити/затерти remote-архів чи sidecar ПІСЛЯ публікації
# (ручне втручання оператора, ротація на боці сховища, збій диска). Перед
# тим, як довіряти кешованому "вже опубліковано" запису для (а) skip
# повторного upload, або (б) видалення сирих джерел по завершенню grace,
# виконується ЖИВА SFTP-перевірка: remote final path і sidecar існують, і
# їхні розміри збігаються з очікуваними. SFTP/WinSCP не дає server-side
# hash без повного завантаження файлу — розмір (Session.GetFileInfo) є
# практичним компромісом; повне завантаження+хешування ЩОНОЧІ для
# підтвердження вже опублікованого архіву суперечило б самій ідеї
# grace-skip (уникнути зайвого мережевого навантаження). Host/port/login/
# remoteDirectory вже гарантовано збігаються структурно: $Session
# відкрито ТИМИ Ж змінними, що побудували DestinationIdentity/
# RemoteDirectory, звірені Test-BRAVOTraceGraceCompletionCurrent раніше в
# тому ж виклику — окрема повторна перевірка тут була б суто косметичною.
function Test-BRAVOTraceRemoteArchivePublicationCurrent {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Session,
        [Parameter(Mandatory = $true)]$Entry,
        [Parameter(Mandatory = $true)][string]$SidecarPath,
        [AllowNull()][scriptblock]$Logger
    )

    try {
        $remoteFinalPath = [string]$Entry.remoteFinalPath
        if ([string]::IsNullOrWhiteSpace($remoteFinalPath)) {
            return [pscustomobject]@{ Current = $false; Reason = 'remoteFinalPath відсутній у стані' }
        }
        if (-not $Session.FileExists($remoteFinalPath)) {
            return [pscustomobject]@{ Current = $false; Reason = "remote-архів $remoteFinalPath не знайдено" }
        }
        $remoteArchiveInfo = $Session.GetFileInfo($remoteFinalPath)
        if ($null -eq $remoteArchiveInfo -or [int64]$remoteArchiveInfo.Length -ne [int64]$Entry.remoteSize) {
            $actualLength = if ($null -ne $remoteArchiveInfo) { [int64]$remoteArchiveInfo.Length } else { 'н/д' }
            return [pscustomobject]@{ Current = $false; Reason = "remote-архів $remoteFinalPath має інший розмір (очікувалось $([int64]$Entry.remoteSize), факт $actualLength)" }
        }
        # Той самий канонічний remoteRoot-формат, що Send-BRAVOTraceArchive/
        # Test-BRAVOTraceGraceCompletionCurrent — обчислюється з persisted
        # remoteDirectory, а не з $remoteFinalPath рядково, щоб уникнути
        # розбіжностей у трактуванні розділювачів шляху.
        $expectedRemoteRoot = if ([string]::IsNullOrWhiteSpace([string]$Entry.remoteDirectory)) { '' } else { "/$([string]$Entry.remoteDirectory)" }
        $remoteSidecarPath = "$expectedRemoteRoot/$([System.IO.Path]::GetFileName($SidecarPath))"
        if (-not $Session.FileExists($remoteSidecarPath)) {
            return [pscustomobject]@{ Current = $false; Reason = "remote-sidecar $remoteSidecarPath не знайдено" }
        }
        $localSidecarInfo = Get-Item -LiteralPath $SidecarPath -ErrorAction Stop
        $remoteSidecarInfo = $Session.GetFileInfo($remoteSidecarPath)
        if ($null -eq $remoteSidecarInfo -or [int64]$remoteSidecarInfo.Length -ne [int64]$localSidecarInfo.Length) {
            return [pscustomobject]@{ Current = $false; Reason = "remote-sidecar $remoteSidecarPath має інший розмір" }
        }
        return [pscustomobject]@{ Current = $true; Reason = $null }
    } catch {
        return [pscustomobject]@{ Current = $false; Reason = "SFTP-перевірка не вдалася: $($_.Exception.Message)" }
    }
}

function Invoke-BRAVOTraceArchiveMaintenance {
    # Оркестратор фази «добовий Trace-архів»: backlog (усі дати,
    # oldest->newest) -> per-date план -> транзакційний update -> SFTP ->
    # cleanup джерел. Джерельні .out (NewFiles І DuplicateFiles — сліди
    # минулого «MDZ OK / SFTP FAIL») видаляються ЛИШЕ коли для дати
    # одночасно: entry верифіковано в ОПУБЛІКОВАНОМУ архіві, 7z t OK,
    # SFTP Success, remote-верифікація OK. Session=$null (SFTP недоступний/
    # ненаналаштований) — архіви оновлюються, джерела НЕ видаляються,
    # передача відкладається на наступний прогін. Локальний .mdz тут не
    # видаляється НІКОЛИ (лише retention-політика з явним прапорцем).
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute(
        'PSAvoidUsingPlainTextForPassword', 'ArchivePassword',
        Justification = 'Пароль передається 7-Zip через redirected stdin (не в аргументи процесу); SecureString довелося б розгортати тут же — той самий контракт, що канонічні 7z-обгортки BRAVO.Compatibility.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$TraceDirectory,
        [Parameter(Mandatory = $true)][string]$SevenZipPath,
        [Parameter(Mandatory = $true)][string[]]$AddParameters,
        [Parameter(Mandatory = $true)][string]$ArchivePassword,
        [int]$CommandTimeoutSeconds = 14400,
        [int]$IntegrityTimeoutSeconds = 43200,
        [AllowNull()]$Session,
        [string]$RemoteDirectory,
        # SFTP свідомо вимкнено конфігурацією (componentSettings.SFTP.Enabled
        # = false): $Session=$null тут — не збій, а local-only режим, тож
        # відкладення передачі логується INFO і не інкрементує лічильник
        # попереджень (інакше щоночі exit 10). Без прапорця (SFTP увімкнено,
        # але сесії немає: креденшли/WinSCP/мережа) — WARNING, як і раніше.
        [switch]$RemoteDisabled,
        # R3-2 (PR #136, третє коло review): ідентичність SFTP-призначення
        # (типово "логін@хост") цього $Session — записується у grace-
        # completion state РАЗОМ із RemoteDirectory, щоб зміна акаунта чи
        # каталогу під час grace-вікна інвалідувала skip, а не залишалась
        # непоміченою. Порожньо (дефолт, як і раніше для викликів без цього
        # параметра, напр. self-test) — grace-запис зберігає порожню
        # ідентичність послідовно для першого й другого прогону, тож
        # порівняння лишається коректним.
        [string]$DestinationIdentity = '',
        # Той самий движок обслуговує і Trace (*.out, дата з timestamp-імені),
        # і exchangAPI (*.log з оригінальними іменами, дата з LastWriteTime).
        [string]$ComponentLabel = 'Trace',
        [string]$ArchiveNamePrefix = 'Trace',
        [ValidateSet('ByName', 'ByLastWriteTime')][string]$BacklogGroupBy = 'ByName',
        [string]$BacklogFileFilter = '*.out',
        # P5 (2026-09): grace-період локального зберігання ПОВНІСТЮ
        # верифікованого джерела понад момент його LastWriteTime. 0
        # (дефолт) = точна попередня поведінка — видалення одразу, щойно
        # безпечно (усі 4 умови success виконано), без винятків.
        # Відраховується від LastWriteTime файлу, а не від моменту
        # успішної архівації/вивантаження. Наслідок (задокументоване
        # обмеження, не недолік): якщо SFTP довго був недоступний і
        # накопичилась пачка старих файлів, після відновлення вони
        # видаляться одразу першим успішним циклом — не отримають
        # "свіжий" N-денний grace від моменту вивантаження.
        [int]$RawSourceRetentionDays = 0,
        # P2-7 (PR #136 review): шлях persisted completion-state
        # (Get-BRAVOTraceGraceCompletionStatePath), що дозволяє пропустити
        # повторний Update/Send/inventory-check для дати, яка вже
        # ПІДТВЕРДЖЕНО опублікована і жодне джерело в ній не змінилось.
        # Порожньо/не передано -> та сама поведінка, що й раніше (кожен
        # прогін re-verify, лише $RawSourceRetentionDays керує видаленням).
        [string]$GraceCompletionStatePath,
        [AllowNull()][scriptblock]$Logger
    )

    $result = [pscustomobject]@{
        DatesProcessed = 0
        ArchivesUpdated = 0
        Uploaded = 0
        SourcesDeleted = 0
        SourcesRetainedForGrace = 0
        Conflicts = 0
        Errors = 0
        UploadsDeferred = 0
    }

    [void](Clear-BRAVOTraceOrphanWorkArtifacts -TraceDirectory $TraceDirectory -Logger $Logger)

    # P2-7: grace-completion state читається/пишеться лише коли функція
    # реально в grace-режимі — RawSourceRetentionDays=0 (дефолт) лишає
    # $graceFeatureActive=$false і, відповідно, ЖОДНОГО читання/запису
    # стану чи зміни поведінки порівняно з попередньою версією.
    $graceFeatureActive = $RawSourceRetentionDays -gt 0 -and
        -not [string]::IsNullOrWhiteSpace($GraceCompletionStatePath)
    $graceState = @{}
    $graceStateDirty = $false
    if ($graceFeatureActive) {
        $graceState = Read-BRAVOTraceGraceCompletionState -Path $GraceCompletionStatePath
    }

    $backlog = @(Get-BRAVOTraceArchiveBacklog `
        -TraceDirectory $TraceDirectory `
        -ArchiveNamePrefix $ArchiveNamePrefix `
        -GroupBy $BacklogGroupBy `
        -FileFilter $BacklogFileFilter)
    if (@($backlog).Count -eq 0) {
        Write-BRAVOLogRotationMessage -Logger $Logger `
            -Message "${ComponentLabel}: ротованих файлів для добової архівації немає" -Level "INFO"
        # Нічого на диску — нічому й лишатись "pending grace" у стані.
        if ($graceFeatureActive -and $graceState.Count -gt 0) {
            try {
                Write-BRAVOTraceGraceCompletionState -Path $GraceCompletionStatePath -Entries @{}
            } catch {
                Write-BRAVOLogRotationMessage -Logger $Logger `
                    -Message "${ComponentLabel}: не вдалося очистити grace-completion state: $($_.Exception.Message)" -Level "WARNING"
            }
        }
        return $result
    }

    foreach ($group in $backlog) {
        $result.DatesProcessed++
        Write-BRAVOLogRotationMessage -Logger $Logger `
            -Message "${ComponentLabel}: дата $($group.DateKey) — файлів у черзі: $(@($group.Files).Count); архів: $($group.ArchiveName)" -Level "INFO"

        $plan = Get-BRAVOTraceArchiveUpdatePlan `
            -BacklogGroup $group `
            -SevenZipPath $SevenZipPath `
            -ArchivePassword $ArchivePassword `
            -TimeoutSeconds $IntegrityTimeoutSeconds `
            -Logger $Logger
        if ($plan.InventoryFailed) {
            $result.Errors++
            continue
        }
        if ($plan.HasConflicts) {
            $result.Conflicts += @($plan.ConflictFiles).Count
            $result.Errors++
            foreach ($conflict in @($plan.ConflictFiles)) {
                Write-BRAVOLogRotationMessage -Logger $Logger `
                    -Message "ПОМИЛКА: $ComponentLabel-конфлікт $($conflict.File.Name): $($conflict.Reason) — archived entry і локальний файл недоторкані" -Level "ERROR"
            }
            continue
        }
        Write-BRAVOLogRotationMessage -Logger $Logger `
            -Message "${ComponentLabel}: вже в архіві: $(@($plan.ExistingEntries).Count); нових: $(@($plan.NewFiles).Count); пропущено вже наявних: $(@($plan.DuplicateFiles).Count)" -Level "INFO"

        # P2-7: кандидати на grace-видалення — той самий набір, що й раніше
        # (NewFiles+DuplicateFiles), лише винесений в окрему змінну: тепер
        # використовується і для перевірки "чи можна пропустити republish",
        # і для самого циклу видалення нижче.
        $graceCandidates = @(@($plan.NewFiles) + @($plan.DuplicateFiles))
        $graceCurrentSnapshot = @($graceCandidates | ForEach-Object {
            [pscustomobject]@{
                Name = $_.Name
                Size = [int64]$_.Length
                LastWriteTimeUtc = $_.LastWriteTimeUtc.ToString('o')
            }
        } | Sort-Object Name)

        # $plan.NewFiles.Count -eq 0 — немає нічого нового додавати в архів;
        # разом із Test-BRAVOTraceGraceCompletionCurrent (незмінний
        # локальний .mdz за hash+size, той самий набір джерел за
        # ім'я+розмір+LastWriteTimeUtc) це доводить, що повторний
        # Update/Send/inventory-check для цієї дати НІЧОГО нового не дав би
        # порівняно з попереднім підтвердженим прогоном.
        $canSkipRepublish = $false
        $publishedNames = $null
        if ($graceFeatureActive -and $plan.NewFiles.Count -eq 0 -and $graceState.ContainsKey($group.DateKey)) {
            if (Test-BRAVOTraceGraceCompletionCurrent -Entry $graceState[$group.DateKey] -ArchivePath $group.ArchivePath -SidecarPath $group.SidecarPath -CurrentSources $graceCurrentSnapshot -DestinationIdentity $DestinationIdentity -RemoteDirectory $RemoteDirectory) {
                # R4-3 (PR #136, четверте коло review): локальний запис
                # "вже опубліковано" НЕ достатній сам по собі — жива
                # SFTP-перевірка обов'язкова перед skip/видаленням джерел.
                # Без активної сесії ЦЬОГО прогону підтвердити remote
                # неможливо — fail-safe: НЕ пропускаємо (canSkipRepublish
                # лишається false), нижче спрацює звичайний шлях повторної
                # верифікації+передачі (або UploadsDeferred, якщо сесії
                # взагалі немає — джерела в обох випадках НЕ видаляються
                # цього прогону).
                if ($null -ne $Session) {
                    $remoteVerify = Test-BRAVOTraceRemoteArchivePublicationCurrent `
                        -Session $Session -Entry $graceState[$group.DateKey] -SidecarPath $group.SidecarPath -Logger $Logger
                    if ($remoteVerify.Current) {
                        $canSkipRepublish = $true
                        $publishedNames = @{}
                        foreach ($storedName in @($graceState[$group.DateKey].publishedNames)) {
                            $publishedNames[[string]$storedName] = $true
                        }
                        Write-BRAVOLogRotationMessage -Logger $Logger `
                            -Message "${ComponentLabel}: дата $($group.DateKey) — архів і джерела не змінились з попередньої підтвердженої публікації, remote-архів+sidecar верифіковано наживо, повторна передача пропущена (grace)" -Level "INFO"
                    } else {
                        Write-BRAVOLogRotationMessage -Logger $Logger `
                            -Message "${ComponentLabel}: дата $($group.DateKey) — кешований запис публікації НЕ підтверджено на remote ($($remoteVerify.Reason)) — виконується повторна верифікація+передача" -Level "WARNING"
                    }
                } else {
                    Write-BRAVOLogRotationMessage -Logger $Logger `
                        -Message "${ComponentLabel}: дата $($group.DateKey) — SFTP-сесія недоступна цього прогону, remote-публікацію не підтверджено, skip неможливий (fail-safe)" -Level "INFO"
                }
            }
        }

        if (-not $canSkipRepublish) {
            $update = Update-BRAVOTraceDailyArchive `
                -BacklogGroup $group `
                -Plan $plan `
                -SevenZipPath $SevenZipPath `
                -AddParameters $AddParameters `
                -ArchivePassword $ArchivePassword `
                -CommandTimeoutSeconds $CommandTimeoutSeconds `
                -IntegrityTimeoutSeconds $IntegrityTimeoutSeconds `
                -Logger $Logger
            if ([string]$update.Status -eq 'FAILED') {
                $result.Errors++
                continue
            }
            if ([string]$update.Status -in @('CREATED', 'UPDATED')) {
                $result.ArchivesUpdated++
            }

            if ($null -eq $Session) {
                $result.UploadsDeferred++
                if ($RemoteDisabled) {
                    Write-BRAVOLogRotationMessage -Logger $Logger `
                        -Message "${ComponentLabel}: SFTP вимкнено конфігурацією — передачу $($group.ArchiveName) відкладено; джерельні файли збережено (local-only)" -Level "INFO"
                } else {
                    Write-BRAVOLogRotationMessage -Logger $Logger `
                        -Message "${ComponentLabel}: SFTP-сесія недоступна — передачу $($group.ArchiveName) відкладено; джерельні файли збережено для наступного прогону" -Level "WARNING"
                }
                continue
            }

            $send = Send-BRAVOTraceArchive `
                -Session $Session `
                -ArchivePath $group.ArchivePath `
                -SidecarPath $group.SidecarPath `
                -RemoteDirectory $RemoteDirectory `
                -Logger $Logger
            if (-not $send.Success) {
                $result.Errors++
                Write-BRAVOLogRotationMessage -Logger $Logger `
                    -Message "ПОМИЛКА: SFTP-передача $($group.ArchiveName) не вдалася: $($send.Error) — локальний архів і джерельні файли збережено, повтор наступним прогоном" -Level "ERROR"
                continue
            }
            $result.Uploaded++

            # Контрольний inventory ОПУБЛІКОВАНОГО архіву перед видаленням
            # джерел: видаляти можна лише те, що гарантовано в архіві.
            $publishedInventory = Get-BRAVOSevenZipArchiveEntries `
                -SevenZipPath $SevenZipPath `
                -ArchivePath $group.ArchivePath `
                -Password $ArchivePassword `
                -TimeoutSeconds $IntegrityTimeoutSeconds
            if (-not $publishedInventory.Success) {
                $result.Errors++
                Write-BRAVOLogRotationMessage -Logger $Logger `
                    -Message "ПОМИЛКА: контрольний inventory $($group.ArchiveName) перед очищенням джерел не вдався: $($publishedInventory.Error) — джерельні файли збережено" -Level "ERROR"
                continue
            }
            $publishedNames = @{}
            foreach ($entry in @($publishedInventory.Entries | Where-Object { -not $_.IsDirectory })) {
                $publishedNames[[System.IO.Path]::GetFileName([string]$entry.Path)] = $true
            }
        }

        $graceRetainedThisGroup = New-Object System.Collections.Generic.List[object]
        foreach ($sourceFile in @($graceCandidates)) {
            if (-not $publishedNames.ContainsKey($sourceFile.Name)) {
                $result.Errors++
                Write-BRAVOLogRotationMessage -Logger $Logger `
                    -Message "ПОМИЛКА: $($sourceFile.Name) відсутній в опублікованому архіві — джерело збережено" -Level "ERROR"
                continue
            }
            if ($RawSourceRetentionDays -gt 0 -and
                ((Get-Date) - $sourceFile.LastWriteTime) -lt [timespan]::FromDays($RawSourceRetentionDays)) {
                $result.SourcesRetainedForGrace++
                [void]$graceRetainedThisGroup.Add($sourceFile)
                # Оператору показується фактичний залишок grace-вікна від
                # LastWriteTime, а не повний $RawSourceRetentionDays — файл
                # міг пролежати частину вікна ще до цього прогону.
                $graceRemainingDays = [math]::Ceiling(
                    ([timespan]::FromDays($RawSourceRetentionDays) - ((Get-Date) - $sourceFile.LastWriteTime)).TotalDays
                )
                Write-BRAVOLogRotationMessage -Logger $Logger `
                    -Message "${ComponentLabel}: $($sourceFile.Name) верифіковано, але лишено локально ще ~$graceRemainingDays дн. (grace-період $RawSourceRetentionDays дн. від останньої зміни)" -Level "INFO"
                continue
            }
            Remove-Item -LiteralPath $sourceFile.FullName -Force -ErrorAction SilentlyContinue
            if (Test-Path -LiteralPath $sourceFile.FullName) {
                $result.Errors++
                Write-BRAVOLogRotationMessage -Logger $Logger `
                    -Message "ПОМИЛКА: не вдалося видалити передане джерело $($sourceFile.Name)" -Level "ERROR"
            } else {
                $result.SourcesDeleted++
            }
        }

        # P2-7: після grace-видалення оновлюємо/чистимо completion-state
        # для ЦІЄЇ дати. Порожньо-retained -> нема чого відстежувати далі
        # (видалено остаточно або grace взагалі не застосовувався) —
        # запис прибирається. Ще є retained candidates І щойно пройшла
        # СПРАВЖНЯ (не-skip) верифікація+передача -> фіксуємо свіжий стан;
        # на skip-шляху стан уже актуальний, перезапис не потрібен.
        if ($graceFeatureActive) {
            if ($graceRetainedThisGroup.Count -eq 0) {
                if ($graceState.ContainsKey($group.DateKey)) {
                    $graceState.Remove($group.DateKey)
                    $graceStateDirty = $true
                }
            } elseif (-not $canSkipRepublish) {
                try {
                    $graceArchiveInfo = Get-Item -LiteralPath $group.ArchivePath -ErrorAction Stop
                    $graceArchiveHash = (Get-BRAVOFileHash -Path $group.ArchivePath -Algorithm SHA512).Hash
                    # R3-2 (PR #136, третє коло review): повна ідентичність
                    # SFTP-призначення записується РАЗОМ із архівом/джерелами
                    # — Test-BRAVOTraceGraceCompletionCurrent звіряє все це
                    # на наступному прогоні, перш ніж дозволити skip.
                    $graceNormalizedRemoteDirectory = ([string]$RemoteDirectory).Trim().Trim('/').Replace('\', '/')
                    $graceState[$group.DateKey] = @{
                        archiveSize        = [int64]$graceArchiveInfo.Length
                        archiveHash        = [string]$graceArchiveHash
                        publishedNames     = @($publishedNames.Keys)
                        sources            = @($graceRetainedThisGroup | ForEach-Object {
                            @{
                                name             = $_.Name
                                size             = [int64]$_.Length
                                lastWriteTimeUtc = $_.LastWriteTimeUtc.ToString('o')
                            }
                        } | Sort-Object { $_.name })
                        verifiedAtUtc      = (Get-Date).ToUniversalTime().ToString('o')
                        destinationIdentity = [string]$DestinationIdentity
                        remoteDirectory    = $graceNormalizedRemoteDirectory
                        remoteFinalPath    = [string]$send.RemoteArchivePath
                        remoteSize         = [int64]$send.RemoteSize
                    }
                    $graceStateDirty = $true
                } catch {
                    Write-BRAVOLogRotationMessage -Logger $Logger `
                        -Message "${ComponentLabel}: не вдалося зафіксувати grace-completion state для $($group.DateKey): $($_.Exception.Message) — наступний прогін повторить повну перевірку" -Level "WARNING"
                }
            }
        }

        Write-BRAVOLogRotationMessage -Logger $Logger `
            -Message "${ComponentLabel}: дата $($group.DateKey) завершена — видалено переданих джерел: $($result.SourcesDeleted); локальний MDZ: ЗАЛИШЕНО" -Level "SUCCESS"
    }

    if ($graceFeatureActive -and $graceStateDirty) {
        try {
            Write-BRAVOTraceGraceCompletionState -Path $GraceCompletionStatePath -Entries $graceState
        } catch {
            Write-BRAVOLogRotationMessage -Logger $Logger `
                -Message "${ComponentLabel}: не вдалося зберегти grace-completion state: $($_.Exception.Message)" -Level "WARNING"
        }
    }

    return $result
}


# ===== МІГРАЦІЯ СТАРОЇ СТРУКТУРИ ЖУРНАЛІВ =====
# До переїзду під <ArchiveRoot>\LOGS програмні журнали лежали у трьох
# каталогах кореня ArchiveRoot. Просто перестати туди писати недостатньо:
# накопичена історія (каталоги-дати й .mdz) залишилася б поза retention і
# поза очима оператора — тобто вічно займала б місце й ніколи не знайшлася б
# при розборі інциденту.
#
# Міграція навмисно ідемпотентна й неруйнівна: джерело видаляється лише
# після підтвердженого переміщення, часткова невдача лишає решту для
# наступного запуску, перезапис призначення неможливий у жодному випадку.

function Get-BRAVOLegacyLogMigrationPlan {
    # Пари "старий корінь -> новий корінь". Окремою функцією, щоб і
    # Maintenance, і self-тести бачили один і той самий список, а не дві
    # копії, які згодом розійдуться.
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$ArchiveRoot, [Parameter(Mandatory = $true)][string]$LogRoot)

    return @(
        [pscustomobject]@{
            ComponentName = 'Trace'
            LegacyPath = (Join-Path $ArchiveRoot 'Trace')
            DestinationPath = (Join-Path $LogRoot 'Trace')
            LogicalBaseName = $null
        },
        [pscustomobject]@{
            ComponentName = 'exchangAPI'
            LegacyPath = (Join-Path $ArchiveRoot 'exchangAPI')
            DestinationPath = (Join-Path $LogRoot 'exchangAPI')
            # У старому каталозі exchangAPI лежали ПЛОСКІ файли з іменами
            # джерела (exchangAPI_1.log). Логічне ім'я потрібне, щоб вони
            # влилися в ту саму послідовність, а не стали exchangAPI_1_1.log.
            LogicalBaseName = 'exchangAPI'
        },
        [pscustomobject]@{
            ComponentName = 'BravoWeb'
            LegacyPath = (Join-Path $ArchiveRoot 'Br-a-vo.web')
            DestinationPath = (Join-Path $LogRoot 'BravoWeb')
            LogicalBaseName = $null
        }
    )
}

function Get-BRAVOFreeMigrationPath {
    # Безконфліктне ім'я для файла, який НЕ є журналом (насамперед .mdz):
    # sequence engine тут не підходить, бо "Trace_2026-07-01.mdz" це не
    # <BaseName>_<N>.<ext>, а дата в імені. Тому — суфікс _migrated_N,
    # який ніколи не збігається з робочим форматом імен.
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$DestinationPath)

    if (-not (Test-Path -LiteralPath $DestinationPath)) {
        return $DestinationPath
    }
    $directory = Split-Path -Path $DestinationPath -Parent
    $baseName = [System.IO.Path]::GetFileNameWithoutExtension($DestinationPath)
    $extension = [System.IO.Path]::GetExtension($DestinationPath)
    for ($suffix = 1; $suffix -le 1000; $suffix++) {
        $candidate = Join-Path $directory ("{0}_migrated_{1}{2}" -f $baseName, $suffix, $extension)
        if (-not (Test-Path -LiteralPath $candidate)) {
            return $candidate
        }
    }
    return $null
}

function Move-BRAVOLegacyLogFile {
    # Один файл legacy -> нове дерево. Повертає $true лише тоді, коли
    # призначення реально існує, джерела вже немає і розміри збіглися:
    # видаляти щось на підставі "Move-Item не кинув винятку" — саме той
    # клас рішень, через який зникають архіви.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$SourcePath,
        [Parameter(Mandatory = $true)][string]$DestinationPath,
        [AllowNull()][scriptblock]$Logger
    )

    $sourceItem = Get-Item -LiteralPath $SourcePath -ErrorAction SilentlyContinue
    if ($null -eq $sourceItem) {
        return $false
    }
    $sourceLength = [int64]$sourceItem.Length

    $destinationDirectory = Split-Path -Path $DestinationPath -Parent
    if (-not (Test-Path -LiteralPath $destinationDirectory -PathType Container)) {
        try {
            [void](New-Item -Path $destinationDirectory -ItemType Directory -Force -ErrorAction Stop)
        } catch {
            Write-BRAVOLogRotationMessage `
                -Logger $Logger `
                -Message "ПОМИЛКА міграції: не вдалося створити каталог $destinationDirectory : $($_.Exception.Message)" `
                -Level "ERROR"
            return $false
        }
    }

    $freePath = Get-BRAVOFreeMigrationPath -DestinationPath $DestinationPath
    if ([string]::IsNullOrWhiteSpace($freePath)) {
        Write-BRAVOLogRotationMessage `
            -Logger $Logger `
            -Message "ПОМИЛКА міграції: не вдалося підібрати вільне ім'я для $SourcePath у $destinationDirectory" `
            -Level "ERROR"
        return $false
    }

    try {
        Move-Item -LiteralPath $SourcePath -Destination $freePath -ErrorAction Stop
    } catch {
        Write-BRAVOLogRotationMessage `
            -Logger $Logger `
            -Message "ПОМИЛКА міграції: $SourcePath -> $freePath : $($_.Exception.Message)" `
            -Level "ERROR"
        return $false
    }

    $movedItem = Get-Item -LiteralPath $freePath -ErrorAction SilentlyContinue
    if ($null -eq $movedItem -or
        (Test-Path -LiteralPath $SourcePath) -or
        [int64]$movedItem.Length -ne $sourceLength) {
        Write-BRAVOLogRotationMessage `
            -Logger $Logger `
            -Message "ПОМИЛКА міграції: результат переміщення $SourcePath не підтверджено (призначення: $freePath)" `
            -Level "ERROR"
        return $false
    }

    Write-BRAVOLogRotationMessage `
        -Logger $Logger `
        -Message "Мігровано: $SourcePath -> $freePath" `
        -Level "SUCCESS"
    return $true
}

function Remove-BRAVOEmptyLegacyDirectory {
    # Порожні каталоги знизу вгору. Каталог із залишками не видаляється
    # НІКОЛИ: те, що не мігрувало, має дочекатися наступного запуску, а не
    # зникнути разом із текою.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [AllowNull()][scriptblock]$Logger
    )

    if (-not (Test-Path -LiteralPath $Path -PathType Container)) {
        return $true
    }
    foreach ($childDirectory in @(Get-BRAVODirectories -Path $Path)) {
        [void](Remove-BRAVOEmptyLegacyDirectory -Path $childDirectory.FullName -Logger $Logger)
    }
    $remaining = @(Get-ChildItem -LiteralPath $Path -Force -ErrorAction SilentlyContinue)
    if ($remaining.Count -gt 0) {
        return $false
    }
    try {
        Remove-Item -LiteralPath $Path -Force -ErrorAction Stop
        return $true
    } catch {
        Write-BRAVOLogRotationMessage `
            -Logger $Logger `
            -Message "Не вдалося видалити порожній legacy-каталог ${Path}: $($_.Exception.Message)" `
            -Level "WARNING"
        return $false
    }
}

function Invoke-BRAVOLegacyLogMigration {
    # Один legacy-корінь -> нове дерево.
    #
    # Правила розкладки:
    #   * усе, що лежить у підкаталогах, зберігає відносний шлях —
    #     каталоги-дати переїжджають як є;
    #   * .mdz у корені legacy переїжджає в корінь призначення (там на нього
    #     вже чекає retention стиснутих архівів);
    #   * решта файлів У КОРЕНІ legacy — це плоскі журнали старого формату
    #     (так їх складав колишній exchangAPI-код). Вони отримують каталог-дату
    #     за власним LastWriteTime і проходять через sequence engine, тобто
    #     одразу стають частиною нормального життєвого циклу, а не осідають
    #     назавжди поза межами будь-якої політики. Виняток (5.2.2):
    #     exchangAPI-файли, чиє ім'я вже унікальне (timestamped формат
    #     застосунку, exchangAPI_yyyy-MM-dd_HHmmss.log) — вони зберігають
    #     оригінальне ім'я плоско в корені призначення (Test-BRAVOIsTimestampedExchangeApiLogName),
    #     той самий контракт, що поточна НЕ-legacy ротація exchangAPI.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$LegacyPath,
        [Parameter(Mandatory = $true)][string]$DestinationPath,
        [string]$LogicalBaseName,
        [int]$RetryCount = 3,
        [int]$RetryDelaySeconds = 5,
        [AllowNull()][scriptblock]$Logger
    )

    $summary = [pscustomobject]@{
        LegacyPath = $LegacyPath
        DestinationPath = $DestinationPath
        Migrated = 0
        Failed = 0
        LegacyRemoved = $false
        Performed = $false
    }

    if (-not (Test-Path -LiteralPath $LegacyPath -PathType Container)) {
        return $summary
    }

    $legacyFullPath = ([string](Get-Item -LiteralPath $LegacyPath).FullName).TrimEnd('\', '/')
    $destinationFullPath = if (Test-Path -LiteralPath $DestinationPath -PathType Container) {
        ([string](Get-Item -LiteralPath $DestinationPath).FullName).TrimEnd('\', '/')
    } else {
        ([string]$DestinationPath).TrimEnd('\', '/')
    }
    if ([string]::Equals($legacyFullPath, $destinationFullPath, [StringComparison]::OrdinalIgnoreCase)) {
        return $summary
    }

    $legacyFiles = @(Get-BRAVOFiles -LiteralPath $LegacyPath -Recurse -Force)
    if ($legacyFiles.Count -eq 0) {
        # Каталог порожній: лишилася сама тека від попереднього успішного
        # запуску — прибираємо й нічого не рахуємо як міграцію.
        $summary.LegacyRemoved = Remove-BRAVOEmptyLegacyDirectory -Path $LegacyPath -Logger $Logger
        return $summary
    }

    $summary.Performed = $true
    Write-BRAVOLogRotationMessage `
        -Logger $Logger `
        -Message "Міграція старого каталогу журналів: $LegacyPath -> $DestinationPath (файлів: $($legacyFiles.Count))" `
        -Level "INFO"

    $migratedCount = 0
    $failedCount = 0
    foreach ($legacyFile in $legacyFiles) {
        $parentPath = ([string](Split-Path -Path $legacyFile.FullName -Parent)).TrimEnd('\', '/')
        $isAtLegacyRoot = [string]::Equals($parentPath, $legacyFullPath, [StringComparison]::OrdinalIgnoreCase)
        $relativeDirectory = if ($isAtLegacyRoot) {
            ""
        } elseif ($parentPath.StartsWith($legacyFullPath + '\', [StringComparison]::OrdinalIgnoreCase)) {
            $parentPath.Substring($legacyFullPath.Length + 1)
        } else {
            continue
        }

        $isLooseLogAtRoot = $isAtLegacyRoot -and
            ([string]$legacyFile.Extension) -ine '.mdz'
        if ($isLooseLogAtRoot) {
            # exchangAPI (5.2.2, продакшен-знахідка): джерело вже може мати
            # унікальне timestamped ім'я застосунку (exchangAPI_yyyy-MM-dd_
            # HHmmss.log) — sequence-гілка нижче знищила б timestamp,
            # перейменувавши файл у exchangAPI_N.log. Такі імена зберігаються
            # ЯК Є (NamingPolicy='Original', плоско в корінь призначення —
            # той самий контракт, що вже застосовує поточна НЕ-legacy
            # ротація, Invoke-BRAVOExchangeApiLogRotation). Старі sequence-
            # стильні legacy-імена (exchangAPI.log/exchangAPI_1.log) й далі
            # йдуть через попередню гілку нижче без змін.
            if (([string]$LogicalBaseName) -ieq 'exchangAPI' -and
                (Test-BRAVOIsTimestampedExchangeApiLogName -Name $legacyFile.Name)) {
                $originalMoveResult = Move-BRAVOLogWithSequence `
                    -SourcePath $legacyFile.FullName `
                    -DestinationDirectory $DestinationPath `
                    -NamingPolicy 'Original' `
                    -SkipIfEmpty $false `
                    -RetryCount $RetryCount `
                    -RetryDelaySeconds $RetryDelaySeconds `
                    -Logger $Logger
                if ([string]$originalMoveResult.Status -eq 'MOVED') {
                    $migratedCount++
                } else {
                    $failedCount++
                }
                continue
            }

            $dateFolder = $legacyFile.LastWriteTime.ToString('yyyy-MM-dd')
            $moveResult = Move-BRAVOLogWithSequence `
                -SourcePath $legacyFile.FullName `
                -DestinationDirectory (Join-Path $DestinationPath $dateFolder) `
                -LogicalBaseName $LogicalBaseName `
                -SkipIfEmpty $false `
                -RetryCount $RetryCount `
                -RetryDelaySeconds $RetryDelaySeconds `
                -Logger $Logger
            if ([string]$moveResult.Status -eq 'MOVED') {
                $migratedCount++
            } else {
                $failedCount++
            }
            continue
        }

        $targetDirectory = if ([string]::IsNullOrWhiteSpace($relativeDirectory)) {
            $DestinationPath
        } else {
            Join-Path $DestinationPath $relativeDirectory
        }
        if (Move-BRAVOLegacyLogFile `
                -SourcePath $legacyFile.FullName `
                -DestinationPath (Join-Path $targetDirectory $legacyFile.Name) `
                -Logger $Logger) {
            $migratedCount++
        } else {
            $failedCount++
        }
    }

    $summary.Migrated = $migratedCount
    $summary.Failed = $failedCount

    if ($failedCount -eq 0) {
        $summary.LegacyRemoved = Remove-BRAVOEmptyLegacyDirectory -Path $LegacyPath -Logger $Logger
        if ($summary.LegacyRemoved) {
            Write-BRAVOLogRotationMessage `
                -Logger $Logger `
                -Message "Старий каталог видалено після підтвердженої міграції: $LegacyPath (перенесено файлів: $migratedCount)" `
                -Level "SUCCESS"
        } else {
            $migratedCountText = Format-BRAVOUkrainianCount -Count $migratedCount -One "файл" -Few "файли" -Many "файлів"
            Write-BRAVOLogRotationMessage `
                -Logger $Logger `
                -Message "Міграцію завершено ($migratedCountText), але каталог $LegacyPath не порожній — залишено без змін" `
                -Level "WARNING"
        }
    } else {
        Write-BRAVOLogRotationMessage `
            -Logger $Logger `
            -Message "Міграція неповна: перенесено $migratedCount, не вдалося $failedCount; $LegacyPath збережено для наступного запуску" `
            -Level "WARNING"
    }

    return $summary
}

function Remove-BRAVOExpiredCompressedLogs {
    # Retention стиснутих архівів — окрема політика від ArchiveDays.
    # ArchiveDays відповідає на питання "коли пакувати каталог-дату",
    # CompressedLogDays — "коли видаляти вже спакований .mdz". Змішувати їх
    # не можна: перше вимірюється тижнями, друге — місяцями, і спільне
    # число означало б або роздутий диск, або втрату історії.
    #
    # Фільтр строго за очікуваним іменем компонента: узагальнене "*.mdz"
    # у цьому ж дереві зачепило б чужі архіви, які сюди не належать.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$ArchiveNamePrefix,
        [Parameter(Mandatory = $true)][int]$RetentionDays,
        [AllowNull()][scriptblock]$Logger
    )

    $result = [pscustomobject]@{
        Deleted = 0
        Failed = 0
        Candidates = 0
    }

    if ($RetentionDays -le 0 -or -not (Test-Path -LiteralPath $Path -PathType Container)) {
        return $result
    }

    $cutoffDate = (Get-Date).AddDays(-$RetentionDays)
    # Два формати дат: legacy YYYY-MM-DD (архіви каталогів-дат) і новий
    # компактний YYYYMMDD (добові Trace-архіви моделі 5.2.0) — обидва
    # підпадають під ту саму (явно ввімкнену) політику видалення за віком.
    $archivePattern = '^' + [regex]::Escape($ArchiveNamePrefix) + '_(\d{4}-\d{2}-\d{2}|\d{8})\.mdz$'
    foreach ($archiveFile in @(Get-BRAVOFiles -LiteralPath $Path -Filter "*.mdz")) {
        $archiveMatch = [regex]::Match($archiveFile.Name, $archivePattern, [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)
        if (-not $archiveMatch.Success) {
            continue
        }
        # Вік визначається за датою В ІМЕНІ архіву, а не за LastWriteTime:
        # час файлу змінює будь-яке копіювання комплекту, а дата в імені —
        # це фактичний період, за який журнали були зібрані.
        [datetime]$archiveDate = [datetime]::MinValue
        if (-not [datetime]::TryParseExact(
                $archiveMatch.Groups[1].Value,
                [string[]]@('yyyy-MM-dd', 'yyyyMMdd'),
                [System.Globalization.CultureInfo]::InvariantCulture,
                [System.Globalization.DateTimeStyles]::None,
                [ref]$archiveDate)) {
            continue
        }
        $result.Candidates++
        if ($archiveDate -ge $cutoffDate) {
            continue
        }
        try {
            Remove-Item -LiteralPath $archiveFile.FullName -Force -ErrorAction Stop
            $result.Deleted++
            Write-BRAVOLogRotationMessage `
                -Logger $Logger `
                -Message "Видалено стиснутий журнал за retention ($RetentionDays дн.): $($archiveFile.Name)" `
                -Level "SUCCESS"
        } catch {
            $result.Failed++
            Write-BRAVOLogRotationMessage `
                -Logger $Logger `
                -Message "ПОМИЛКА видалення стиснутого журналу $($archiveFile.Name): $($_.Exception.Message)" `
                -Level "ERROR"
        }
    }

    return $result
}
function Resolve-BRAVOExchangeApiRuntimeDirectory {
    # Робочий каталог служби exchangAPI, а не глобальний LIMSRoot: журнали
    # лежать поруч із самим застосунком, і збіг цих двох шляхів — окремий
    # факт конкретної інсталяції, а не правило.
    #
    # Служба може бути обгорнута NSSM: тоді Win32_Service.PathName вказує на
    # nssm.exe (каталог самого NSSM, не застосунку), а справжні шляхи лежать
    # у HKLM\SYSTEM\CurrentControlSet\Services\<Name>\Parameters:
    # AppDirectory (робочий каталог) і Application (виконуваний файл).
    #
    # -ServiceInstance/-NssmParameters дозволяють self-test підставити
    # синтетичні значення замість WMI й реєстру — той самий injectable-
    # патерн, що вже застосований у BRAVO.Discovery (-Services).
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ServiceName,
        [string]$FallbackDirectory,
        [object]$ServiceInstance,
        [hashtable]$NssmParameters
    )

    $buildResult = {
        param([string]$Directory, [string]$Reason)
        [pscustomobject]@{
            Directory = $Directory
            Reason = $Reason
        }
    }

    $servicePathName = $null
    if ($null -ne $ServiceInstance) {
        $servicePathName = [string]$ServiceInstance.PathName
    } else {
        try {
            $wmiService = @(
                Get-BRAVOWmiInstance -ClassName Win32_Service |
                    Where-Object { $_.Name -ieq $ServiceName }
            ) | Select-Object -First 1
            if ($null -ne $wmiService) {
                $servicePathName = [string]$wmiService.PathName
            }
        } catch {
            $servicePathName = $null
        }
    }

    $resolvedNssmParameters = $NssmParameters
    if ($null -eq $resolvedNssmParameters) {
        $resolvedNssmParameters = @{}
        $nssmRegistryPath = "HKLM:\SYSTEM\CurrentControlSet\Services\$ServiceName\Parameters"
        try {
            if (Test-Path -LiteralPath $nssmRegistryPath) {
                $nssmProperties = Get-ItemProperty -LiteralPath $nssmRegistryPath -ErrorAction Stop
                foreach ($parameterName in @('Application', 'AppDirectory')) {
                    if ($null -ne $nssmProperties.PSObject.Properties[$parameterName]) {
                        $resolvedNssmParameters[$parameterName] = [string]$nssmProperties.$parameterName
                    }
                }
            }
        } catch {
            # Немає доступу до гілки служби — не привід валити ротацію:
            # нижче лишаються PathName і явний fallback.
            $resolvedNssmParameters = @{}
        }
    }

    $nssmAppDirectory = if ($resolvedNssmParameters.ContainsKey('AppDirectory')) {
        ConvertTo-BRAVOIniPathValue -Value ([string]$resolvedNssmParameters['AppDirectory'])
    } else {
        $null
    }
    if (-not [string]::IsNullOrWhiteSpace($nssmAppDirectory)) {
        return (& $buildResult $nssmAppDirectory.TrimEnd('\', '/') "NSSM AppDirectory служби '$ServiceName'")
    }

    $nssmApplication = if ($resolvedNssmParameters.ContainsKey('Application')) {
        ConvertTo-BRAVOIniPathValue -Value ([string]$resolvedNssmParameters['Application'])
    } else {
        $null
    }
    if (-not [string]::IsNullOrWhiteSpace($nssmApplication)) {
        return (& $buildResult (Split-Path -Path $nssmApplication -Parent) "NSSM Application служби '$ServiceName': $nssmApplication")
    }

    if (-not [string]::IsNullOrWhiteSpace($servicePathName)) {
        $serviceExecutable = Get-BRAVOServiceExecutablePath -PathName $servicePathName
        if (-not [string]::IsNullOrWhiteSpace($serviceExecutable)) {
            return (& $buildResult (Split-Path -Path $serviceExecutable -Parent) "Win32_Service.PathName служби '$ServiceName': $serviceExecutable")
        }
    }

    if (-not [string]::IsNullOrWhiteSpace($FallbackDirectory)) {
        return (& $buildResult $FallbackDirectory "fallback: LIMSRoot (робочий каталог служби '$ServiceName' не визначено)")
    }
    return (& $buildResult $null "робочий каталог служби '$ServiceName' не визначено")
}

# Функція порівняння розмірів файлів
#
# Повертає структурований результат (не bool), щоб виклик і компактне
# сповіщення могли звітувати кількість без повторного обчислення:
#   HasCriticalChanges   — чи потрібен відкат
#   CriticalFiles         — file-level деталі критичних змін (для логу/алерту)
#   RemovedByRepairFiles  — файли, відсутні після repair, що НЕ є MAIN_MODEL_FILE
#   RemovedByRepairCount  — @() .Count вище (PS 5.1 collection semantics)
#   MainModelValid        — чи основна модель пройшла перевірку
#
# Єдине правило деривації відносного шляху файлу MODEL від кореня.
# Регістронезалежне (OrdinalIgnoreCase): $MODEL_PATH походить із bravo.ini
# і може мати інший регістр (напр. "d:\LIMS\Model"), ніж FullName від
# Get-ChildItem, який FileSystem-провайдер нормалізує ("D:\LIMS\Model\...").
# Ordinal String.Replace на такому розсинхроні мовчки НЕ зрізав корінь,
# ключі порівняння ставали абсолютними шляхами і ВСІ файли before-CSV
# оголошувались відсутніми — хибний CRITICAL + rollback (реальний інцидент
# ЛАБОРАТОРІЯ-6 2026-08-25, exit 43). Windows-шляхи регістронезалежні, тому
# OrdinalIgnoreCase тут коректний і не залежить від локалі ОС.
function Get-BRAVOModelRelativePath {
    param(
        [Parameter(Mandatory = $true)][string]$FullName,
        [Parameter(Mandatory = $true)][string]$RootPath
    )
    $normalizedRoot = $RootPath.TrimEnd('\')
    if ($FullName.StartsWith($normalizedRoot + '\', [System.StringComparison]::OrdinalIgnoreCase)) {
        return $FullName.Substring($normalizedRoot.Length + 1)
    }
    if ([string]::Equals($FullName, $normalizedRoot, [System.StringComparison]::OrdinalIgnoreCase)) {
        return ''
    }
    # Шлях поза коренем (нетипово): повертаємо як є — абсолютний шлях
    # діагностично видимий у звітах і, як і раніше, не зіставиться з
    # відносними записами before-CSV (fail-closed).
    return $FullName
}

# -MainModelRelativePath звужує "відсутній файл = CRITICAL" лише до основної
# моделі. Сегментні файли (*.000, *.002, ...), яких bravocmd.exe штатно
# перебудовує/прибирає під час repair, самі по собі більше НЕ є критичними —
# лише RemovedByRepair-діагностикою. Якщо MainModelRelativePath не передано
# (викликач не зміг визначити основну модель), поведінка fail-closed —
# ЛЮБИЙ відсутній файл лишається критичним, як і раніше.
function New-BRAVOCompareFileSizesResult {
    param(
        [bool]$HasCriticalChanges,
        [array]$CriticalFiles = @(),
        [array]$RemovedByRepairFiles = @(),
        [bool]$MainModelValid = $true,
        [array]$SmallFileReductionFiles = @(),
        # #438: ранні виходи Compare-FileSizes (немає/порожній before-CSV,
        # порожній каталог MODEL, виняток) повертають HasCriticalChanges
        # БЕЗ списку файлів. Причина тут дає викликачеві стабільний клас
        # збою для лічильника відкотів (інакше порожній fingerprint
        # скидав би лічильник щоразу).
        [AllowEmptyString()][string]$FailureClass = ''
    )
    return [PSCustomObject]@{
        HasCriticalChanges = $HasCriticalChanges
        FailureClass = $FailureClass
        CriticalFiles = @($CriticalFiles)
        RemovedByRepairFiles = @($RemovedByRepairFiles)
        RemovedByRepairCount = @($RemovedByRepairFiles).Count
        MainModelValid = $MainModelValid
        # Малі файли (до реставрації < SmallFileThresholdBytes), що
        # зменшились за старим правилом, але НЕ є критичними — лише INFO.
        SmallFileReductionFiles = @($SmallFileReductionFiles)
        SmallFileReductionCount = @($SmallFileReductionFiles).Count
    }
}

function Compare-FileSizes {
    param(
        [string]$BeforeFile,
        [string]$ModelPath,
        [int]$MinSizeBytes = 2048,
        [AllowNull()][string]$MainModelRelativePath = $null,
        # Settle-retry (порт 67f3ad3+e2c61e1 з backup/local-developer-rc2-line):
        # двічі підтверджено на реальному HOST-11 (2026-08-23/24, byte-точний
        # збіг розмірів на диску одразу після хибного rollback) — активний
        # антивірус із real-time захистом тримав щойно записані гігабайтні
        # .md залоченими одразу після bravocmd repair/екстракції, і
        # enumeration тихо пропускала залоченого кандидата. КАНОНІЧНИЙ фікс —
        # AV-виняток для каталогів LIMS Model/ARCHIV на сервері
        # (Add-MpPreference -ExclusionPath, див. OPERATIONS.md, код 43);
        # цей retry — лише другий рубіж (defense-in-depth) для серверів з
        # іншим/неналаштованим AV. 12×15с = 180с бюджет (розраховано під
        # сканування ~7 ГБ моделі) — мізерний на тлі
        # ExecutionTimeLimitHours=18 задачі Maintenance. Чистий прохід
        # завершується миттєво: retry вмикається ЛИШЕ коли перший прохід
        # знайшов критичні розбіжності. Fail-closed не послаблено: справжня
        # відсутність файлу після всіх спроб лишається критичною.
        # Параметризовано явно заради self-test (короткі значення в
        # детерміністичних сценаріях).
        [int]$MaxSettleAttempts = 12,
        [int]$SettleDelaySeconds = 15,
        # Поріг «малого» файлу (байти, розмір ДО реставрації): для файлів,
        # менших за нього, критичними є лише зникнення та обнулення (0 байт);
        # див. Resolve-BRAVORestoreSmallFileThresholdBytes. Від'ємне значення
        # трактується як типовий 1 МБ (fail-closed), 0 — правило для всіх.
        [long]$SmallFileThresholdBytes = 1048576
    )

    if ($SmallFileThresholdBytes -lt 0) {
        $SmallFileThresholdBytes = 1048576
    }

    try {
        if (-not (Test-Path $BeforeFile)) {
            Write-Log "Файл з початковими розмірами не знайдено: $BeforeFile" -Level "ERROR"
            $script:criticalErrorOccurred = $true
            $script:restoreIntegrityFailed = $true
            return New-BRAVOCompareFileSizesResult -HasCriticalChanges $true -MainModelValid $false -FailureClass 'BEFORE-CSV-MISSING'
        }

        $initialData = @(Import-Csv -Path $BeforeFile)
        if ($initialData.Count -eq 0) {
            Write-Log "Початковий список файлів MODEL порожній; цілісність після реставрації неможливо підтвердити" -Level "ERROR"
            $script:criticalErrorOccurred = $true
            $script:restoreIntegrityFailed = $true
            return New-BRAVOCompareFileSizesResult -HasCriticalChanges $true -MainModelValid $false -FailureClass 'BEFORE-CSV-EMPTY'
        }

        # Fail-closed guard: hint передано, але його немає у before-CSV —
        # деривацію головної моделі не можна вважати достовірною (нетипове
        # MODEL= у bravo.ini, Hidden/System-атрибути на .md, розбіжність
        # шляхів). Мовчазне продовження перетворило б УСІ зниклі файли на
        # RemovedByRepair і пропустило б знищену модель без rollback.
        # Повертаємось до строгого legacy-режиму: будь-який відсутній файл
        # знову критичний.
        if (-not [string]::IsNullOrWhiteSpace($MainModelRelativePath)) {
            $hintFoundInInitial = $false
            foreach ($item in $initialData) {
                if ([string]$item.RelativePath -ieq $MainModelRelativePath) {
                    $hintFoundInInitial = $true
                    break
                }
            }
            if (-not $hintFoundInInitial) {
                Write-Log ("Головну модель '$MainModelRelativePath' не знайдено у початковій інвентаризації MODEL " +
                    "($(@($initialData).Count) файл(ів) у $BeforeFile); активовано строгий режим перевірки: " +
                    "будь-який відсутній файл вважається критичним") -Level "WARNING"
                $MainModelRelativePath = $null
            }
        }

        $criticalFiles = @()
        $removedByRepairFiles = @()
        $smallFileReductionFiles = @()
        $mainModelValid = $true
        $missingFileCount = 0
        $currentLookup = @{}
        for ($settleAttempt = 1; $settleAttempt -le $MaxSettleAttempts; $settleAttempt++) {
        # Кожна ітерація починається з чистого стану — включно з
        # $missingFileCount, який живить tripwire ПІСЛЯ циклу: накопичення
        # між спробами дало б хибний ERROR про розсинхрон шляхів.
        $criticalFiles = @()
        $removedByRepairFiles = @()
        $smallFileReductionFiles = @()
        $mainModelValid = $true
        $missingFileCount = 0
        $currentLookup = @{}
        # Пряма .NET enumeration замість Get-BRAVOFiles/Get-ChildItem -Recurse
        # (порт f7f6628): PowerShell-провайдер на великих/глибоких деревах з
        # -ErrorAction SilentlyContinue мовчки повертав НЕПОВНИЙ список —
        # реальний детермінований інцидент ЛАБОРАТОРІЯ-6 2026-08-24 (~364 «зниклі»
        # файли 4/4 рази, незалежно від settle-вікна, дані фізично цілі).
        # Той самий канонічний механізм, що вже використовують дві інші
        # enumeration-точки цього flow (Check-MdFileSizes і before-CSV
        # snapshot); Hidden/System-фільтр відтворює поведінку Get-ChildItem
        # без -Force, щоб набір файлів не змінився.
        $modelDirectoryInfo = New-Object System.IO.DirectoryInfo($ModelPath)
        foreach ($file in $modelDirectoryInfo.EnumerateFiles('*', [System.IO.SearchOption]::AllDirectories)) {
            if (($file.Attributes -band ([IO.FileAttributes]::Hidden -bor [IO.FileAttributes]::System)) -ne 0) {
                continue
            }
            $relativePath = Get-BRAVOModelRelativePath -FullName $file.FullName -RootPath $ModelPath
            $currentLookup[$relativePath] = [long]$file.Length
        }

        # Каталог MODEL повністю порожній після repair — критично незалежно
        # від того, що показує посегментне порівняння нижче (defense-in-depth
        # для випадку, коли before-CSV сам по собі валідний, але repair
        # знищив усе). Порожній каталог не самозцілюється — retry тут
        # зайвий, fail-closed негайно.
        if ($currentLookup.Count -eq 0) {
            $errorMsg = "Каталог MODEL порожній після реставрації: $ModelPath"
            Write-Log $errorMsg -Level "ERROR"
            Send-SlackAlert -Message $errorMsg -IsCritical
            $script:criticalErrorOccurred = $true
            $script:restoreIntegrityFailed = $true
            return New-BRAVOCompareFileSizesResult -HasCriticalChanges $true -MainModelValid $false -FailureClass 'EMPTY-MODEL'
        }

        # Перевіряємо початковий набір, а не лише поточні файли. Інакше повністю
        # видалений bravocmd.exe файл не потрапляв до результату порівняння.
        foreach ($item in $initialData) {
            $relativePath = [string]$item.RelativePath
            $initialSizeBytes = [long]$item.SizeBytes
            $currentSizeBytes = if ($currentLookup.ContainsKey($relativePath)) {
                [long]$currentLookup[$relativePath]
            } else {
                -1
            }
            $isMissing = $currentSizeBytes -lt 0
            if ($isMissing) { $missingFileCount++ }
            $isMainModelFile = (
                -not [string]::IsNullOrWhiteSpace($MainModelRelativePath) -and
                $relativePath -ieq $MainModelRelativePath
            )
            $reductionPercent = if (-not $isMissing -and $initialSizeBytes -gt 0) {
                (($initialSizeBytes - $currentSizeBytes) / [double]$initialSizeBytes) * 100
            } else {
                100
            }
            $isSizeRuleReduction = (
                $initialSizeBytes -gt $MinSizeBytes -and
                $currentSizeBytes -lt $initialSizeBytes -and
                ($currentSizeBytes -le $MinSizeBytes -or $reductionPercent -ge 50)
            )
            # Малий файл (до реставрації < SmallFileThresholdBytes): відсоткове
            # правило і «<= MinSizeBytes» не застосовуються — repair штатно
            # ущільнює невеликі таблиці (4,5 КБ -> 2,0 КБ = -55,6% без втрати
            # даних). Критичним лишається обнулення наявного файлу; зникнення
            # обробляє незмінна логіка відсутніх файлів нижче. Великі файли —
            # без змін.
            $isSmallFile = (
                $SmallFileThresholdBytes -gt 0 -and
                $initialSizeBytes -lt $SmallFileThresholdBytes
            )
            if ($isSmallFile) {
                $isCriticalReduction = (
                    -not $isMissing -and
                    $initialSizeBytes -gt $MinSizeBytes -and
                    $currentSizeBytes -eq 0
                )
            } else {
                $isCriticalReduction = $isSizeRuleReduction
            }
            # Fail-closed: без відомого MainModelRelativePath (викликач не
            # зміг визначити основну модель) будь-який відсутній файл лишається
            # критичним — стара поведінка. З відомим MainModelRelativePath
            # не критичним є зникнення ЛИШЕ транзитних артефактів bravocmd:
            #   *.NNN (тризначне розширення) — сегментні файли, які repair
            #     (mdrepair/db_remove/db_commit) штатно перебудовує;
            #   *.$$$ — тимчасові робочі файли bravocmd (пише перебудоване,
            #     потім перейменовує/видаляє). Їх наявність = залишок
            #     перерваного repair, а не дані; зникнення НЕ критичне.
            # .md (зокрема lims0.md/lims1.md — продовження основної моделі — чи
            # табличні DEPART.md), файли ієрархії (.h1/.h2) та будь-що інше при
            # зникненні — критична втрата даних, rollback-тригер.
            $isTransientRepairArtifact = $relativePath -match '(\.\d{3}$)|(\.\$\$\$$)'
            $isCriticalMissing = $isMissing -and (
                $isMainModelFile -or
                [string]::IsNullOrWhiteSpace($MainModelRelativePath) -or
                -not $isTransientRepairArtifact
            )

            if ($isMissing -and -not $isCriticalMissing) {
                $removedByRepairFiles += [PSCustomObject]@{
                    File = $relativePath
                    BeforeSizeBytes = $initialSizeBytes
                }
                continue
            }

            if ($isSmallFile -and $isSizeRuleReduction -and -not $isMissing -and -not $isCriticalReduction) {
                $smallFileReductionFiles += [PSCustomObject]@{
                    File = $relativePath
                    BeforeSizeBytes = $initialSizeBytes
                    AfterSizeBytes = $currentSizeBytes
                    ReductionPercent = $reductionPercent
                }
            }

            if ($isCriticalMissing -or $isCriticalReduction) {
                if ($isMainModelFile) {
                    $mainModelValid = $false
                }
                $criticalFiles += [PSCustomObject]@{
                    File = $relativePath
                    BeforeSizeBytes = $initialSizeBytes
                    AfterSizeBytes = $currentSizeBytes
                    Missing = $isMissing
                }
            }
        }

        # Чистий прохід — миттєвий вихід без жодної затримки; retry лише
        # коли знайдено критичні розбіжності (можливий AV-рейс видимості
        # щойно записаних файлів, див. коментар у param-блоці).
        if (@($criticalFiles).Count -eq 0 -or $settleAttempt -ge $MaxSettleAttempts) {
            break
        }
        Write-Log ("Знайдено $(@($criticalFiles).Count) критичних розбіжностей MODEL (спроба $settleAttempt з $MaxSettleAttempts); " +
            "можлива затримка видимості щойно записаних файлів (антивірус/кеш) — повторна перевірка через $SettleDelaySeconds с...") -Level "WARNING"
        Start-Sleep -Seconds $SettleDelaySeconds
        }

        # Діагностичний tripwire: каталог MODEL не порожній, але ЖОДЕН запис
        # before-CSV не зіставився з поточним вмістом. Реальна тотальна втрата
        # так не виглядає (тоді каталог порожній — окремий guard вище);
        # найімовірніша причина — розсинхрон деривації шляхів (корінь/регістр)
        # між writer-ом CSV і цим порівнянням. Поведінка НЕ послаблюється
        # (critical -> rollback лишається), лише правильна підказка оператору.
        if ($missingFileCount -eq @($initialData).Count -and $currentLookup.Count -gt 0) {
            Write-Log ("ЖОДЕН із $missingFileCount файлів before-CSV не знайдений у поточному вмісті MODEL, " +
                "хоча каталог містить $($currentLookup.Count) файл(ів). Це схоже не на втрату даних, а на " +
                "розсинхрон деривації відносних шляхів (корінь/регістр MODEL між before-CSV і порівнянням). " +
                "Перевірте значення MODEL= у bravo.ini і фактичний шлях каталогу.") -Level "ERROR"
        }

        if (@($removedByRepairFiles).Count -gt 0) {
            $removedSummary = "Repair видалив/перебудував $(@($removedByRepairFiles).Count) файл(ів) MODEL (не основна модель, критичним НЕ вважається):`n"
            foreach ($file in $removedByRepairFiles) {
                $removedSummary += " - $($file.File) (було: $(Format-FileSize $file.BeforeSizeBytes))`n"
            }
            Write-Log $removedSummary -Level "INFO"
        }

        # Малі файли, що зменшились за старим правилом: оператор бачить їх у
        # журналі, але це НЕ критична зміна — без alert і без відкату.
        if (@($smallFileReductionFiles).Count -gt 0) {
            $smallFileSummary = ("Зменшення розміру малих файлів MODEL після реставрації (до реставрації менше " +
                "$(Format-FileSize $SmallFileThresholdBytes); критичним НЕ вважається, відкат не потрібен): " +
                "$(@($smallFileReductionFiles).Count) файл(ів):`n")
            foreach ($file in $smallFileReductionFiles) {
                $smallFileSummary += (" - $($file.File): $(Format-FileSize $file.BeforeSizeBytes) → " +
                    "$(Format-FileSize $file.AfterSizeBytes) (-$(([double]$file.ReductionPercent).ToString('0.0'))%)`n")
            }
            Write-Log $smallFileSummary -Level "INFO"
        }

        if ($criticalFiles.Count -gt 0) {
            # Розділені представлення (compact notification):
            #   DetailedDiagnostic (4 рядки/файл, УСІ файли) -> Write-Log —
            #     авторитетна повна діагностика лишається в
            #     BRAVO_MAINTENANCE_*.log без жодних скорочень;
            #   OperatorSummary (count + до N прикладів + «…і ще N») ->
            #     Send-SlackAlert — операторський alert не повинен нести
            #     сотні рядків і перетворювати транспорт на переглядач
            #     журналу (реальний інцидент: 364 файли ≈ 1456 рядків →
            #     серія Discord-повідомлень). Шлях до журналу додає
            #     канонічний шаблон повідомлення (-LogPath у фінальному
            #     звіті), тут не дублюється.
            $criticalMessage = "Знайдено $($criticalFiles.Count) файлів з критичною зміною розміру після реставрації:`n"
            $criticalExampleLines = New-Object System.Collections.Generic.List[string]
            foreach ($file in $criticalFiles) {
                $beforeFormatted = Format-FileSize $file.BeforeSizeBytes
                $afterFormatted = if ($file.Missing) { "ФАЙЛ ВІДСУТНІЙ" } else { Format-FileSize $file.AfterSizeBytes }
                $reductionPercent = if ($file.Missing -or $file.BeforeSizeBytes -le 0) {
                    100
                } else {
                    ($file.BeforeSizeBytes - $file.AfterSizeBytes) / $file.BeforeSizeBytes * 100
                }

                $criticalMessage += " - $($file.File):`n"
                $criticalMessage += "   Розмір до реставрації: $beforeFormatted ($($file.BeforeSizeBytes) байт)`n"
                $criticalMessage += "   Розмір після реставрації: $afterFormatted ($($file.AfterSizeBytes) байт)`n"
                $statusText = if ($file.Missing) { "ФАЙЛ ВИДАЛЕНО" } else { "РЕДУКЦІЯ" }
                $criticalMessage += "   Статус: ❌ $statusText (зменшено на $($reductionPercent.ToString('0.00'))%)`n"

                # Один файл = один короткий рядок для operator summary;
                # missing і редукція розрізняються (structured поля, без
                # повторного parsing тексту).
                [void]$criticalExampleLines.Add($(if ($file.Missing) {
                    "$($file.File) — файл відсутній (було $beforeFormatted)"
                } else {
                    "$($file.File) — $beforeFormatted → $afterFormatted (-$($reductionPercent.ToString('0.0'))%)"
                }))
            }

            $criticalAlertLines = @(
                "Знайдено $(Format-BRAVOUkrainianCount -Count $criticalFiles.Count -One 'файл' -Few 'файли' -Many 'файлів') з критичною зміною розміру після реставрації."
                ''
            ) + @(Format-BRAVONotificationListSummary `
                -ExampleLines $criticalExampleLines.ToArray() `
                -TotalCount $criticalFiles.Count) + @(
                ''
                'Повний перелік — у журналі BRAVO_MAINTENANCE.'
            )

            Write-Log $criticalMessage -Level "ERROR"
            Send-SlackAlert -Message ($criticalAlertLines -join "`n") -IsCritical
            $script:criticalErrorOccurred = $true
            $script:restoreIntegrityFailed = $true

            return New-BRAVOCompareFileSizesResult `
                -HasCriticalChanges $true `
                -CriticalFiles $criticalFiles `
                -RemovedByRepairFiles $removedByRepairFiles `
                -MainModelValid $mainModelValid `
                -SmallFileReductionFiles $smallFileReductionFiles
        } else {
            Write-Log "Критичних змін розміру не знайдено (RemovedByRepair: $(@($removedByRepairFiles).Count))" -Level "INFO"
            return New-BRAVOCompareFileSizesResult `
                -HasCriticalChanges $false `
                -RemovedByRepairFiles $removedByRepairFiles `
                -MainModelValid $mainModelValid `
                -SmallFileReductionFiles $smallFileReductionFiles
        }
    }
    catch {
        $errorMsg = "Помилка при порівнянні розмірів файлів: $_"
        Write-Log $errorMsg -Level "ERROR"
        Send-SlackAlert -Message $errorMsg -IsCritical
        $script:criticalErrorOccurred = $true
        $script:restoreIntegrityFailed = $true
        # Неможливість довести цілісність MODEL є критичною подією. Повертаємо
        # HasCriticalChanges = $true, щоб викликач виконав відкат і не
        # створив маркер успіху.
        return New-BRAVOCompareFileSizesResult -HasCriticalChanges $true -MainModelValid $false -FailureClass 'COMPARE-FAILED'
    }
}

# Функція відновлення з архіву (для відкату при помилках)
#
# -CleanDestinationFirst: перед розпакуванням очистити вміст каталогу
# призначення. Потрібно для відкату після перерваного bravocmd repair,
# який міг створити зайві (orphan) сегментні файли, відсутні в архіві:
# просте `7z x` їх би не прибрало. Очистка виконується ЛИШЕ ПІСЛЯ успішної
# перевірки цілісності before-архіву (нижче) — before-архів є єдиною копією
# для відкату, тому спорожняти модель, не переконавшись, що є з чого
# відновлюватись, заборонено (fail-closed).
function Restore-FromArchive {
    param(
        [string]$ArchivePath,
        [string]$Destination,
        $ARC_PATH,
        [switch]$CleanDestinationFirst
    )

    if (-not (Test-Path $ArchivePath)) {
        $errorMsg = "Архів для відновлення не знайдено: $ArchivePath"
        Write-Log "ПОМИЛКА: $errorMsg" -Level "ERROR"
        Send-SlackAlert -Message $errorMsg -IsCritical
        $script:criticalErrorOccurred = $true
        $script:restoreArchiveFailed = $true
        return 1
    }

    if (-not (Test-BRAVOMaintenanceSevenZipArchiveIntegrity `
            -SevenZipPath $ARC_PATH `
            -ArchivePath $ArchivePath)) {
        $errorMsg = "Відновлення скасовано: архів не пройшов перевірку цілісності 7-Zip: $ArchivePath"
        Write-Log "ПОМИЛКА: $errorMsg" -Level "ERROR"
        Send-SlackAlert -Message $errorMsg -IsCritical
        $script:criticalErrorOccurred = $true
        $script:restoreIntegrityFailed = $true
        return 2
    }

    if ($CleanDestinationFirst) {
        # before-архів щойно підтверджено вище — тепер безпечно спорожнити
        # каталог MODEL перед точним розпакуванням.
        if ([string]::IsNullOrWhiteSpace($Destination) -or
            -not (Test-Path -LiteralPath $Destination -PathType Container)) {
            $errorMsg = "Відкат скасовано: каталог MODEL для очистки не знайдено або не заданий: $Destination"
            Write-Log "ПОМИЛКА: $errorMsg" -Level "ERROR"
            Send-SlackAlert -Message $errorMsg -IsCritical
            $script:criticalErrorOccurred = $true
            $script:restoreArchiveFailed = $true
            return 3
        }
        $cleanupStarted = $false
        try {
            foreach ($child in @(Get-ChildItem -LiteralPath $Destination -Force -ErrorAction Stop)) {
                $cleanupStarted = $true
                Remove-Item -LiteralPath $child.FullName -Recurse -Force -ErrorAction Stop
            }
            Write-Log "Каталог MODEL очищено перед відкатом: $Destination" -Level "INFO"
        } catch {
            $errorMsg = if ($cleanupStarted) {
                "Відкат не завершено: каталог MODEL очищено не повністю, тож MODEL може бути частковою (частину файлів уже видалено, архів не розпаковано). Відновіть її вручну з before-архіву $ArchivePath. Причина: $($_.Exception.Message)"
            } else {
                "Відкат скасовано: не вдалося прочитати вміст каталогу MODEL перед очищенням, файли не видалялись. before-архів: $ArchivePath. Причина: $($_.Exception.Message)"
            }
            Write-Log "ПОМИЛКА: $errorMsg" -Level "ERROR"
            Send-SlackAlert -Message $errorMsg -IsCritical
            $script:criticalErrorOccurred = $true
            $script:restoreArchiveFailed = $true
            return 3
        }
    }

    $extractParams = @(
        'x',
        "-o$Destination",
        "-y",
        $ArchivePath
    )
    
    $exitCode = Invoke-CommandWithLog `
        -Command $ARC_PATH `
        -Arguments $extractParams `
        -Description "Відновлення моделі з архіву" `
        -StandardInputText $script:ArchivePassword
    
    if ($exitCode -eq 0) {
        Write-Log "Модель успішно відновлена з архіву: $([System.IO.Path]::GetFileName($ArchivePath))" -Level "SUCCESS"
    } else {
        $exitDescription = Get-BRAVOSevenZipExitCodeDescription -ExitCode $exitCode
        $errorMsg = "Не вдалося відновити модель з архіву! Код 7-Zip: $exitCode — $exitDescription"
        if ($CleanDestinationFirst) {
            $errorMsg += ". Каталог MODEL уже очищено, тож MODEL може бути частковою; before-архів: $ArchivePath"
        }
        Write-Log "ПОМИЛКА: $errorMsg" -Level "ERROR"
        Send-SlackAlert -Message $errorMsg -IsCritical
        $script:criticalErrorOccurred = $true
        $script:restoreArchiveFailed = $true
    }

    return $exitCode
}

# Рішення відновлення після фази bravocmd repair — єдиний власник логіки
# «перевірити → за потреби відкотити» для ОБОХ шляхів (repair exit 0 та
# перерваний/провальний repair exit≠0). Раніше відкат викликався лише на
# шляху exit 0 з критичними змінами; перерваний bravocmd (exit≠0) лишав
# модель без перевірки й без відкату.
#
# Механізм перевірки розмірів тут — невідʼємна частина реставрації і
# виконується завжди (незалежно від окремого прапорця -DisableSizeCheck,
# що керує лише окремим кроком Check-MdFileSizes «.md > ліміт»).
#
# Незмінні розміри доводять цілісність ЛИШЕ після коду 0: перерваний repair
# міг переписати сторінки файлів, не змінивши їхнього розміру. Тому:
#   - bravocmd.exe ще працює (завершення не підтверджено) -> файли не чіпаємо
#     взагалі: відкат змагався б із живим процесом за ту саму модель;
#   - запустився і завершився з кодом, відмінним від 0 (зокрема таймаут) ->
#     завжди відкат із before-архіву і повторна перевірка;
#   - код 0 або процес не запустився -> відкат лише за критичних змін.
# Повертає структурований результат; script-прапорці exit-коду/гейта
# служб виставляє викликач за цим результатом.
function Invoke-BRAVOModelRestoreRecovery {
    param(
        [int]$BravocmdExitCode,
        # Чим закінчився запуск — див. Invoke-CommandWithLog -ProcessOutcome
        # (код 258 сам по собі не розрізняє цих випадків).
        [bool]$BravocmdStarted = $true,
        [bool]$BravocmdExitConfirmed = $true,
        [string]$BravocmdProcessId = '',
        [Parameter(Mandatory = $true)][string]$BeforeFile,
        [Parameter(Mandatory = $true)][string]$ModelPath,
        [AllowNull()][string]$MainModelRelativePath = $null,
        [Parameter(Mandatory = $true)][string]$BeforeArchivePath,
        [Parameter(Mandatory = $true)]$ARC_PATH,
        [int]$MinSizeBytes = 2048,
        [long]$SmallFileThresholdBytes = 1048576
    )

    if ($BravocmdStarted -and -not $BravocmdExitConfirmed) {
        $errorMsg = "bravocmd.exe (PID $BravocmdProcessId) ще працює: його не вдалося завершити після збою чи таймауту. Відкат не виконувався, бо процес може далі змінювати MODEL. Завершіть процес, відновіть MODEL вручну з before-архіву $BeforeArchivePath і лише тоді запускайте служби BRAVO (OPERATIONS.md, код 43)."
        Write-Log -Message "КРИТИЧНО: $errorMsg" -Level "ERROR"
        Send-SlackAlert -Message $errorMsg -IsCritical
        $script:criticalErrorOccurred = $true
        return [PSCustomObject]@{
            IntegrityEstablished = $false
            RollbackStatus       = 'NONE'
            HasCriticalChanges   = $false
            RemovedByRepairCount = 0
            CriticalCount        = 0
            CriticalFiles        = @()
            FailureClass         = ''
            MainModelValid       = $false
        }
    }

    $compare = Compare-FileSizes `
        -BeforeFile $BeforeFile `
        -ModelPath $ModelPath `
        -MinSizeBytes $MinSizeBytes `
        -MainModelRelativePath $MainModelRelativePath `
        -SmallFileThresholdBytes $SmallFileThresholdBytes

    $rollbackStatus = 'NONE'
    $integrityEstablished = -not $compare.HasCriticalChanges -and $compare.MainModelValid
    $repairInterrupted = $BravocmdStarted -and $BravocmdExitCode -ne 0

    if ($compare.HasCriticalChanges -or $repairInterrupted) {
        if ($compare.HasCriticalChanges) {
            Write-Log -Message "Виявлено критичні зміни моделі після repair — відкат із before-архіву..." -Level "WARNING"
        } else {
            Write-Log -Message "bravocmd.exe завершився з кодом $BravocmdExitCode посеред зміни моделі; незмінні розміри файлів не доводять її цілісності — відкат із before-архіву..." -Level "WARNING"
        }
        $rollbackExit = Restore-FromArchive `
            -ArchivePath $BeforeArchivePath `
            -Destination $ModelPath `
            -ARC_PATH $ARC_PATH `
            -CleanDestinationFirst
        if ($rollbackExit -eq 0) {
            # Відкат виконано — повторно доводимо, що модель тепер консистентна.
            $postRollback = Compare-FileSizes `
                -BeforeFile $BeforeFile `
                -ModelPath $ModelPath `
                -MinSizeBytes $MinSizeBytes `
                -MainModelRelativePath $MainModelRelativePath `
                -SmallFileThresholdBytes $SmallFileThresholdBytes
            if (-not $postRollback.HasCriticalChanges -and $postRollback.MainModelValid) {
                Write-Log -Message "Модель успішно відновлена з before-архіву; консистентність підтверджено" -Level "SUCCESS"
                $rollbackStatus = 'SUCCESS'
                $integrityEstablished = $true
            } else {
                $errorMsg = "Відкат виконано, але модель усе одно не консистентна — потрібне ручне відновлення."
                Write-Log -Message "ПОМИЛКА: $errorMsg" -Level "ERROR"
                Send-SlackAlert -Message $errorMsg -IsCritical
                $script:criticalErrorOccurred = $true
                $script:restoreIntegrityFailed = $true
                $rollbackStatus = 'FAILED'
                $integrityEstablished = $false
            }
        } else {
            $errorMsg = "Відкат MODEL із before-архіву не виконано (код: $rollbackExit) — потрібне ручне відновлення."
            Write-Log -Message "ПОМИЛКА: $errorMsg" -Level "ERROR"
            Send-SlackAlert -Message $errorMsg -IsCritical
            $script:criticalErrorOccurred = $true
            $rollbackStatus = 'FAILED'
            $integrityEstablished = $false
        }
    }

    return [PSCustomObject]@{
        IntegrityEstablished = $integrityEstablished
        RollbackStatus       = $rollbackStatus
        HasCriticalChanges   = $compare.HasCriticalChanges
        RemovedByRepairCount = $compare.RemovedByRepairCount
        CriticalCount        = @($compare.CriticalFiles).Count
        # #438: file-level деталі (File/BeforeSizeBytes/AfterSizeBytes/Missing)
        # потрібні викликачу для Get-BRAVORestoreRollbackFingerprint — лише
        # CriticalCount не розрізняє "той самий" набір файлів від "іншого"
        # набору того самого розміру.
        CriticalFiles        = @($compare.CriticalFiles)
        # #438: причина для ранніх виходів Compare-FileSizes без файлів
        # (див. New-BRAVOCompareFileSizesResult); порожньо, коли файли є.
        FailureClass         = $(if ($null -ne $compare.PSObject.Properties['FailureClass']) { [string]$compare.FailureClass } else { '' })
        MainModelValid       = $compare.MainModelValid
    }
}

# Функція виконання команд з логуванням
function Invoke-CommandWithLog {
    param(
        [string]$Command,
        [array]$Arguments,
        [string]$Description,
        [int]$TimeoutSeconds = $NativeCommandTimeoutSeconds,
        [AllowNull()][string]$StandardInputText = $null,
        # Код 258 означає і таймаут, і «процес не запустився», і «процес не
        # вдалося завершити». Кому різниця важлива, передає hashtable:
        #   Started       - процес запустився;
        #   ExitConfirmed - процес точно не працює (зокрема не запускався);
        #   ProcessId     - PID запущеного процесу або $null.
        # Дочірні процеси команди тут не відстежуються.
        [AllowNull()][hashtable]$ProcessOutcome = $null
    )
    
    Write-Log "$Description..." -Level "INFO"
    if ($null -ne $ProcessOutcome) {
        $ProcessOutcome['Started'] = $false
        $ProcessOutcome['ExitConfirmed'] = $true
        $ProcessOutcome['ProcessId'] = $null
    }
    $process = $null
    $outputCapture = $null
    $commandStopwatch = [System.Diagnostics.Stopwatch]::StartNew()
    try {
        $processInfo = New-Object System.Diagnostics.ProcessStartInfo
        $processInfo.FileName = $Command
        $processInfo.Arguments = (
            @($Arguments | ForEach-Object {
                ConvertTo-BRAVOWindowsCommandLineArgument -Argument ([string]$_)
            }) -join " "
        )
        $processInfo.RedirectStandardInput = $null -ne $StandardInputText
        $processInfo.RedirectStandardOutput = $true
        $processInfo.RedirectStandardError = $true
        $processInfo.UseShellExecute = $false
        $processInfo.CreateNoWindow = $true

        $process = New-Object System.Diagnostics.Process
        $process.StartInfo = $processInfo
        $outputCapture = Start-BRAVOProcessOutputCapture -Process $process
        if ($null -ne $StandardInputText) {
            # UTF-8 без BOM через канонічний хелпер: під UTF-8-консоллю
            # WriteLine додав би BOM перед паролем (див. Write-BRAVOProcessInputText).
            Write-BRAVOProcessInputText -Process $process -Text $StandardInputText
        }
        $timeoutMilliseconds = [int][math]::Min(
            [double][int]::MaxValue,
            [double][math]::Max(1, $TimeoutSeconds) * 1000
        )
        # Живий підстатус (контракт docs/MANUAL_RUN_CONSOLE_UX.md): тривалі
        # native-операції (bravocmd-реставрація, 7-Zip архівації до/після)
        # раніше блокувались у суцільному WaitForExit(timeout) — оператор
        # бачив застиглу смугу без жодного підстатусу. Polling кожні 500 мс
        # оновлює прогрес канонічним running-рядком BRAVO.Console з НАЗВОЮ
        # поточної операції ("<Фаза> — <Опис операції> — Виконується N
        # сек."): багатохвилинний крок на кшталт "Реставрація моделі"
        # складається з кількох native-фаз (архівація до, bravocmd,
        # архівація після), і без $Description усі вони виглядали однаково
        # (звіт оператора з acceptance rc.12). Сумарний таймаут і
        # kill-семантика після нього не змінені.
        $waitDeadlineUtc = [DateTime]::UtcNow.AddMilliseconds($timeoutMilliseconds)
        $completed = $false
        while (-not $completed) {
            $completed = $process.WaitForExit(500)
            if ($completed) { break }
            Write-BRAVOProgressDetail -Detail (
                "$Description — " +
                (Format-BRAVORunningDetail -ElapsedSeconds ([int][math]::Floor($commandStopwatch.Elapsed.TotalSeconds)))
            )
            if ([DateTime]::UtcNow -ge $waitDeadlineUtc) { break }
        }
        Write-BRAVOProgressDetail -Detail ''
        if (-not $completed) {
            try {
                $process.Kill()
            } catch {
                Write-Log "Не вдалося завершити процес після таймауту: $($_.Exception.Message)" -Level "WARNING"
            }
            # Чекаємо й після збою Kill(): він відмовляє і процесу, який саме
            # завершується.
            [void]$process.WaitForExit(5000)
            if (-not $process.HasExited) {
                throw "${Description}: процес (PID $($process.Id)) не завершився після таймауту"
            }
        }

        $capturedOutput = Complete-BRAVOProcessOutputCapture -Capture $outputCapture
        $outputCapture = $null
        $output = @(
            [string]$capturedOutput.StandardOutput,
            [string]$capturedOutput.StandardError
        ) -join [Environment]::NewLine
        $exitCode = if ($completed) { [int]$process.ExitCode } else { 258 }
    } catch {
        $commandStopwatch.Stop()
        # F7/#481: текст винятку запуску процесу (Win32Exception тощо) може
        # нести командний рядок із паролем; маскується ДО журналу. Пароль
        # архіву (StandardInputText) — відоме значення, шаблони ловлять
        # `-p<пароль>`. Слак додатково маскує Send-SlackAlert.
        $errorMsg = "ПОМИЛКА під час ${Description}: $($_.Exception.Message)"
        $errorMaskFailed = $false
        try {
            $maskedErrorMsg = Protect-BRAVOLogSecretBounded -Text $errorMsg -KnownSecret @($StandardInputText)
            if ($maskedErrorMsg.Omitted) { $errorMaskFailed = $true } else { $errorMsg = [string]$maskedErrorMsg.Text }
        } catch {
            $errorMaskFailed = $true
        }
        if ($errorMaskFailed) {
            $errorMsg = "ПОМИЛКА під час ${Description}: текст помилки не записано (маскування секретів не вдалося)"
        }
        Write-Log $errorMsg -Level "ERROR"
        Send-SlackAlert -Message $errorMsg -IsCritical
        $script:criticalErrorOccurred = $true
        $script:restoreArchiveFailed = $true
        return 258
    } finally {
        if ($null -ne $outputCapture) {
            try {
                [void](Complete-BRAVOProcessOutputCapture -Capture $outputCapture)
            } catch {
                # Дренаж потоків уже завершеного процесу. Виконується у
                # finally на шляху обробки помилки — початкова причина
                # важливіша, тому DEBUG, але без запису незрозуміло, чому
                # в лозі немає виводу 7-Zip.
                Write-BRAVOLog `
                    -Component 'MAINTENANCE' `
                    -Message "Не вдалося завершити збір виводу процесу: $($_.Exception.Message)" `
                    -Level "DEBUG"
            }
        }
        if ($null -ne $process) {
            # PowerShell не кидає винятків геттерів .NET, а повертає $null: Id
            # порожній у процесу, що не запустився, а непрочитаний HasExited
            # дає $false, тобто «завершення не підтверджено».
            if ($null -ne $ProcessOutcome -and $process.Id) {
                $ProcessOutcome['Started'] = $true
                $ProcessOutcome['ProcessId'] = [int]$process.Id
                $ProcessOutcome['ExitConfirmed'] = [bool]$process.HasExited
            }
            $process.Dispose()
        }
    }

    $commandStopwatch.Stop()
    # F7/#481: вивід 7-Zip/bravocmd містить імена записів і, за збою, може
    # цитувати командний рядок із паролем. Маскується ЦІЛИМ текстом ДО
    # Format-CommandOutput (форматування розриває рядки, а маскування
    # лапкових значень через розрив потребує -QuotedValueSpansLines).
    # Fail-closed: коли маскування пропущено/впало, пишеться лише
    # позначка з довжиною, а не сирий вивід.
    $outputLength = ([string]$output).Length
    try {
        $maskedCommandOutput = Protect-BRAVOLogSecretBounded -Text ([string]$output) -KnownSecret @($StandardInputText) -QuotedValueSpansLines
        if ($maskedCommandOutput.Omitted) {
            $output = "(вивід $outputLength символів не записано: надто великий або з надто довгим суцільним фрагментом для безпечного маскування)"
        } else {
            $output = [string]$maskedCommandOutput.Text
        }
    } catch {
        $output = "(вивід $outputLength символів не записано: маскування секретів недоступне)"
    }
    $formattedOutput = Format-CommandOutput -Output $output

    if ($exitCode -eq 0) {
        Write-Log "$Description успішно завершено" -Level "SUCCESS"
    } else {
        $errorMsg = "ПОМИЛКА під час $Description. Код: $exitCode"
        Write-Log $errorMsg -Level "ERROR"
        Send-SlackAlert -Message $errorMsg -IsCritical
        $script:criticalErrorOccurred = $true
        $script:restoreArchiveFailed = $true
    }

    # Структурований заголовок діагностики (Executable/Arguments/ExitCode/
    # Duration) — той самий канонічний хелпер обслуговує bravocmd.exe і всі
    # 7-Zip виклики цього файлу, тому це одне місце, а не дублювання per
    # caller. $StandardInputText (пароль архіву) сюди ніколи не потрапляє —
    # він іде через stdin, не через Arguments.
    $diagnosticsHeader = (
        "`n  Executable : $Command`n" +
        "  Arguments  : $($processInfo.Arguments)`n" +
        "  ExitCode   : $exitCode`n" +
        "  Duration   : $(Format-BRAVODuration -Duration $commandStopwatch.Elapsed)"
    )

    # На успіху це шум, на помилці — єдине джерело причини. Вивід
    # bravocmd/7-Zip писався в DEBUG, а промислові розгортання працюють
    # на INFO: коли реставрація впала з кодом 11153, у журналі лишився
    # сам код без жодного пояснення від інструмента.
    $outputLevel = if ($exitCode -eq 0) { "DEBUG" } else { "ERROR" }
    if (-not [string]::IsNullOrWhiteSpace($formattedOutput)) {
        Write-Log "Деталі виконання:$diagnosticsHeader`n`n  Output:$formattedOutput" -Level $outputLevel
    } else {
        Write-Log "Деталі виконання:$diagnosticsHeader" -Level $outputLevel
    }

    return $exitCode
}

function Test-BRAVOMaintenanceSevenZipArchiveIntegrity {
    param(
        [string]$SevenZipPath,
        [string]$ArchivePath,
        # #300: лише для retention (Remove-OldRestoreArchives) і лише для
        # СТАРІШИХ (не найновішої) сесій, які він ОЦІНЮЄ: archive-specific
        # збій (7-Zip відпрацював і забракував архів) дає WARNING, але не
        # виставляє criticalErrorOccurred/restoreIntegrityFailed (інакше
        # зламаний старий архів робить кожен нічний прогін exit 41).
        # Збій ВИКОНАННЯ перевірки (немає 7-Zip, помилка запуску, таймаут)
        # прапорці виставляє і з цим перемикачем — це не доказ проти
        # архіву, а непрацююча перевірка (fail-safe).
        [switch]$NoFailureFlags,
        # #422: необов'язковий hashtable, у який передається класифікація
        # збою з Test-SevenZipArchiveIntegrity (ArchiveSpecific, ExitCode,
        # TimedOut) — за нею retention вирішує, чи доведено пошкодження
        # вмісту. Bool-контракт повернення і політика прапорців не змінені.
        # #424: FailureFlagsSet = $true, коли ця обгортка виставила
        # criticalErrorOccurred/restoreIntegrityFailed (облік кроку очистки).
        [AllowNull()][hashtable]$FailureInfo
    )

    # T006: fallback-успіх пише WARNING через цей самий Logger (Write-Log
    # -> BRAVOWarningCount -> код 10) і реєструє ім'я архіву в колекторі
    # прогону для одного сповіщення (Add-BRAVOMaintenanceLegacyBomFallbackAlert).
    $integrityArguments = @{
        SevenZipPath = $SevenZipPath
        ArchivePath = $ArchivePath
        Password = $script:ArchivePassword
        TimeoutSeconds = $SevenZipIntegrityTestTimeoutSeconds
        Logger = { param($Message, $Level) Write-Log $Message -Level $Level }
        LegacyBomFallbackCollector = $script:MaintenanceLegacyBomFallbackArchives
    }
    # Без -NoFailureFlags і -FailureInfo виклик ідентичний попередньому
    # (без нових параметрів); з -NoFailureFlags рядок archive-specific
    # збою пишеться WARNING, а класифікація збою повертається через
    # FailureInfo (#422: і в hashtable викликача, якщо його передано).
    $integrityFailureInfo = $null
    if ($null -ne $FailureInfo) {
        $integrityFailureInfo = $FailureInfo
    } elseif ($NoFailureFlags) {
        $integrityFailureInfo = @{}
    }
    if ($NoFailureFlags) {
        $integrityArguments['ArchiveFailureLevel'] = 'WARNING'
    }
    if ($null -ne $integrityFailureInfo) {
        $integrityArguments['FailureInfo'] = $integrityFailureInfo
    }
    $integrityValid = Test-SevenZipArchiveIntegrity @integrityArguments
    if (-not $integrityValid) {
        $archiveSpecificFailure = (
            $null -ne $integrityFailureInfo -and
            $integrityFailureInfo.ContainsKey('ArchiveSpecific') -and
            [bool]$integrityFailureInfo['ArchiveSpecific']
        )
        if (-not $NoFailureFlags -or -not $archiveSpecificFailure) {
            $script:criticalErrorOccurred = $true
            $script:restoreIntegrityFailed = $true
            if ($null -ne $FailureInfo) {
                $FailureInfo['FailureFlagsSet'] = $true
            }
        }
    }
    return $integrityValid
}

function Add-BRAVOMaintenanceLegacyBomFallbackAlert {
    # T006: РІВНО одне WARNING-сповіщення на прогін про архіви, відкриті
    # лише через legacy BOM-у-паролі fallback — через наявну чергу
    # Send-SlackAlert -Severity WARNING (NotificationAlertQueue), яку
    # Send-FinalReport надсилає одним повідомленням. Код завершення тут не
    # змінюється: WARNING-запис кожного такого архіву вже підняв
    # BRAVOWarningCount (Get-BRAVOMaintenanceResolvedExitCode -> 10).
    $archiveNames = @($script:MaintenanceLegacyBomFallbackArchives)
    if ($archiveNames.Count -eq 0) {
        return
    }
    $alertLines = @(Get-BRAVOLegacyBomFallbackNotificationLines -ArchiveNames $archiveNames)
    Send-SlackAlert -Message ($alertLines -join "`n") -Severity WARNING
}

# Функція архівації старих даних
function Compress-OldData {
    param(
        [string]$ParentPath,
        [string]$ArchiveNamePrefix,
        [int]$RetentionDays,
        $arcCommonParams,
        $ARC_PATH
    )
    
    if (-not (Test-Path $ParentPath)) {
        Write-Log "Директорія $ParentPath не знайдена. Архівація пропущена." -Level "ERROR"
        return
    }
    
    $cutoffDate = (Get-Date).AddDays(-$RetentionDays)
    $oldDirs = @(
        Get-BRAVODirectories -Path $ParentPath |
            Where-Object {
                $_.Name -match '^\d{4}-\d{2}-\d{2}$' -and
                $_.CreationTime -lt $cutoffDate
            } |
            Sort-Object Name
    )
    
    if (-not $oldDirs) {
        Write-Log "Немає старих директорій для архівації у $ParentPath" -Level "DEBUG"
        return
    }

    $archivedCount = 0
    $errorCount = 0
    $directoryIndex = 0
    Write-Log "Знайдено $($oldDirs.Count) старих директорій для архівації у $ParentPath" -Level "INFO"

    foreach ($dir in $oldDirs) {
        $directoryIndex++
        $dirName = $dir.Name
        $archiveName = "${ArchiveNamePrefix}_$dirName.mdz"
        $archivePath = Join-Path -Path $ParentPath -ChildPath $archiveName
        $progressPercent = [math]::Floor(($directoryIndex * 100.0) / [math]::Max(1, $oldDirs.Count))
        Write-Progress `
            -Id 20 `
            -Activity "BRAVO_MAINTENANCE — архівація старих даних" `
            -Status "$dirName ($directoryIndex з $($oldDirs.Count))" `
            -PercentComplete $progressPercent
        
        try {
            $arcArgs = $arcCommonParams + @("$archivePath", "$($dir.FullName)")
            $exitCode = Invoke-CommandWithLog `
                -Command $ARC_PATH `
                -Arguments $arcArgs `
                -Description "Архівація $dirName -> $archiveName" `
                -StandardInputText $script:ArchivePassword
            
            if ($exitCode -eq 0 -and
                (Test-BRAVOMaintenanceSevenZipArchiveIntegrity `
                    -SevenZipPath $ARC_PATH `
                    -ArchivePath $archivePath)) {
                Remove-Item -Path $dir.FullName -Recurse -Force -ErrorAction Stop
                $archivedCount++
            } else {
                if ($exitCode -eq 0) {
                    Write-Log "Каталог $($dir.FullName) не видалено: створений архів не пройшов перевірку 7-Zip" -Level "ERROR"
                } else {
                    $exitDescription = Get-BRAVOSevenZipExitCodeDescription -ExitCode $exitCode
                    Write-Log "Каталог $($dir.FullName) не видалено: створення архіву завершилося кодом 7-Zip $exitCode — $exitDescription" -Level "ERROR"
                }
                $errorCount++
            }
        }
        catch {
            $errorCount++
            Write-Log "ПОМИЛКА при архівації ${dirName}: $($_.Exception.Message)" -Level "ERROR"
        }
    }
    Write-Progress -Id 20 -Activity "BRAVO_MAINTENANCE — архівація старих даних" -Completed
    
    if ($archivedCount -gt 0) {
        Write-Log "Архівовано $archivedCount директорій" -Level "SUCCESS"
    }
    if ($errorCount -gt 0) {
        $errorMsg = "Виникло $errorCount помилок під час архівації"
        Write-Log "$errorMsg" -Level "ERROR"
        Send-SlackAlert -Message $errorMsg -IsCritical
        $script:criticalErrorOccurred = $true
        $script:restoreArchiveFailed = $true
    }
}

# Функція видалення старих лог-файлів
function Remove-OldLogFiles {
    param(
        [string]$Path,
        [int]$RetentionDays
    )

    if (-not (Test-Path $Path)) {
        Write-Log "Директорія логів $Path не знайдена. Видалення пропущено." -Level "INFO"
        return
    }

    $cutoffDate = (Get-Date).AddDays(-$RetentionDays)
    # Включаємо журнали maintenance, застарілий формат, розміри файлів і маркери.
    $oldFiles = Get-BRAVOFiles -Path $Path |
        Where-Object { 
            $_.CreationTime -lt $cutoffDate -and 
            ($_.Name -like "BRAVO_MAINTENANCE_*.log" -or
             $_.Name -like "script_log_*.txt" -or
             $_.Name -like "file_sizes_*.csv" -or 
             $_.Name -like "restore_done_*.marker")
        }

    if (-not $oldFiles) {
        Write-Log "Немає старих лог-файлів для видалення у $Path" -Level "DEBUG"
        return
    }

    $deletedCount = 0
    $errorCount = 0

    foreach ($file in $oldFiles) {
        try {
            Remove-Item -Path $file.FullName -Force -ErrorAction Stop
            $deletedCount++
            Write-Log "Видалено лог-файл: $($file.Name)" -Level "SUCCESS"
        }
        catch {
            $errorCount++
            Write-Log "ПОМИЛКА при видаленні $($file.Name): $($_.Exception.Message)" -Level "ERROR"
        }
    }

    if ($deletedCount -gt 0) {
        Write-Log "Видалено $deletedCount старих лог-файлів" -Level "SUCCESS"
    }
    if ($errorCount -gt 0) {
        $errorMsg = "Виникло $errorCount помилок під час видалення лог-файлів"
        Write-Log "$errorMsg" -Level "ERROR"
    }
}

# Функція обробки старих даних
function Process-OldData {
    param(
        [string]$Path,
        [string]$ArchiveNamePrefix,
        [int]$RetentionDays,
        $arcCommonParams,
        $ARC_PATH
    )
    
    # Compress-OldData самостійно видаляє каталог лише після успішного
    # завершення 7-Zip. Повторне безумовне видалення тут неприпустиме:
    # воно знищувало саме ті каталоги, архівація яких завершилася помилкою.
    Compress-OldData -ParentPath $Path -ArchiveNamePrefix $ArchiveNamePrefix -RetentionDays $RetentionDays -arcCommonParams $arcCommonParams -ARC_PATH $ARC_PATH
}

# #424 (review): канонічний перелік основних архівів реставрації
# (before/after .mdz, без .sha512) для Main і для Remove-OldRestoreArchives.
# Відсутній каталог — успішний порожній перелік (Missing = $true), як і
# раніше. Збій самого переліку чи перевірки наявності каталогу (відмова
# доступу, ACL, збій провайдера) НЕ плутається з порожнім чи відсутнім
# каталогом:
# ERROR, прапорці critical/restoreIntegrityFailed (exit 41) і Failed =
# $true, а частковий перелік не повертається. Викликач за Failed не
# перевіряє й не видаляє жодної сесії в цьому циклі (#422: невідомий стан
# → не видаляти).
function Get-BRAVORestoreArchiveMainFiles {
    param(
        [string]$Path,
        [string]$ArchivePrefix
    )

    $enumeratedFiles = @()
    try {
        # рев'ю P2 (раунд 2): Test-Path за ACL / збою провайдера може
        # записати non-terminating error і нічого не повернути — це не
        # доказ відсутності каталогу, тож -ErrorAction Stop веде в той
        # самий fail-closed catch, що й збій Get-ChildItem.
        # рев'ю P2 (раунд 3): налаштований каталог — буквальний шлях
        # (-LiteralPath): з -Path символи [ / ] у назві каталогу були б
        # шаблоном (наявний каталог «відсутній» чи збіг із сусіднім).
        # Шаблон імені файлу лишається в -Filter.
        if (-not (Test-Path -LiteralPath $Path -ErrorAction Stop)) {
            # #428: сам Test-Path вище міг мовчки повернути $false (без
            # жодної non-terminating помилки) навіть тоді, коли $Path
            # насправді недоступний через ШИРШУ проблему доступу до
            # БАТЬКІВСЬКОГО каталогу (відпав мережевий диск, зникла точка
            # монтування, ACL на рівні батька) — у такому разі цільовий
            # каталог архівів лише ВИГЛЯДАЄ відсутнім. Відрізняємо
            # легітимну відсутність від цього, перевіряючи батьківський
            # каталог окремо:
            #   - батьківський каталог існує й доступний -> цільовий
            #     підкаталог справді відсутній -> легітимно порожній
            #     перелік (Missing), як і раніше;
            #   - батьківський каталог ТЕЖ не існує чи недоступний (сам
            #     Test-Path над ним кидає виняток чи повертає $false) ->
            #     ознака ширшої проблеми доступу на рівень вище, а не
            #     свідомої відсутності каталогу архівів -> fail-closed
            #     (Failed), так само, як збій самого переліку чи
            #     перевірки $Path (catch нижче).
            $parentPath = Split-Path -Path $Path -Parent
            $parentExists = $true
            if (-not [string]::IsNullOrEmpty($parentPath)) {
                try {
                    $parentExists = [bool](Test-Path -LiteralPath $parentPath -ErrorAction Stop)
                } catch {
                    $parentExists = $false
                }
            }
            if (-not $parentExists) {
                Write-Log "Каталог архівів реставрації $Path виглядає відсутнім, але й батьківський каталог $parentPath недоступний або не існує — це ознака ширшої проблеми доступу, а не свідомої відсутності каталогу архівів. Перевірку придатності й retention сесій реставрації в цьому циклі пропущено, жодну сесію не видалено." -Level "ERROR"
                $script:criticalErrorOccurred = $true
                $script:restoreIntegrityFailed = $true
                return @{ Files = @(); Failed = $true; Missing = $false }
            }
            return @{ Files = @(); Failed = $false; Missing = $true }
        }
        foreach ($archivePattern in @("${ArchivePrefix}_before_*.mdz", "${ArchivePrefix}_after_*.mdz")) {
            $enumeratedFiles += @(Get-ChildItem -LiteralPath $Path -Filter $archivePattern -ErrorAction Stop)
        }
    } catch {
        Write-Log "Не вдалося отримати перелік архівів реставрації у ${Path}: $($_.Exception.Message). Перевірку придатності й retention сесій реставрації в цьому циклі пропущено, жодну сесію не видалено." -Level "ERROR"
        $script:criticalErrorOccurred = $true
        $script:restoreIntegrityFailed = $true
        return @{ Files = @(); Failed = $true; Missing = $false }
    }
    return @{ Files = $enumeratedFiles; Failed = $false; Missing = $false }
}

# Функція видалення старих архівів реставрації (за кількістю версій)
function Remove-OldRestoreArchives {
    # #428: advanced-функція — раніше невідомий/помилково написаний параметр
    # (напр. друкарська помилка в імені) мовчки потрапляв у $args замість
    # явної помилки виклику. Усі виклики в репозиторії (Main — іменовані
    # параметри, self-test — іменовані параметри чи splatting через
    # @retentionArgs) сумісні без змін; Windows PowerShell 5.1 підтримує
    # advanced-функції з таким набором параметрів (string/int/switch/
    # [AllowNull()][hashtable]) без додаткових застережень.
    [CmdletBinding()]
    param(
        [string]$Path,
        [string]$ArchivePrefix,
        [int]$KeepCount = 2,
        [int]$InvalidRetentionDays = 30,
        # #424: лише перевірка й діагностика придатності сесій (SHA512 +
        # 7z t, ті самі WARNING/ERROR і прапорці exit 41), БЕЗ жодного
        # видалення. Main використовує його, коли сесій ≤ ArchivesKeepCount.
        [switch]$ReportOnly,
        # #424 (рев'ю P2, раунд 3): необов'язковий облік кроку очистки:
        # IntegrityFailed = $true, коли цей виклик виставив прапорці exit 41
        # (збій переліку, 7z t, жодної підтвердженої точки відновлення).
        # Глобальний Boolean не показує нового збою, якщо попередня фаза
        # вже виставила criticalErrorOccurred.
        [AllowNull()][hashtable]$Outcome,
        # #438 (P2-3): поки активний лічильник невдалих реставрацій, сесії
        # БЕЗ after-архіву (before-only: невдала спроба) не зараховуються до
        # KeepCount і не видаляються — інакше щонічна невдала спроба
        # витісняє останню повну пару before/after, з якої можна відновитись.
        [switch]$ProtectBeforeOnlySessions
    )

    # Збираємо основні архіви (без контрольних сум). #424 (review): збій
    # переліку чи перевірки наявності каталогу — ERROR і прапорці exit 41
    # уже записано; жодної перевірки чи видалення за неповним переліком.
    # Наявність каталогу перевіряє лише канонічний перелік: окремий
    # незахищений Test-Path тут мовчки сприйняв би збій ACL / провайдера
    # як відсутній каталог.
    $mainArchiveEnumeration = Get-BRAVORestoreArchiveMainFiles -Path $Path -ArchivePrefix $ArchivePrefix
    if ($mainArchiveEnumeration.Failed) {
        if ($null -ne $Outcome) { $Outcome['IntegrityFailed'] = $true }
        return
    }
    if ($mainArchiveEnumeration.Missing) {
        Write-Log "Директорія архівів $Path не знайдена. Видалення пропущено." -Level "DEBUG"
        return
    }
    $mainArchiveFiles = @($mainArchiveEnumeration.Files)

    if (-not $mainArchiveFiles -or $mainArchiveFiles.Count -eq 0) {
        Write-Log "Немає основних архівів реставрації для обробки у $Path" -Level "DEBUG"
        return
    }

    $archiveGroups = $mainArchiveFiles | Group-Object { 
        if ($_.Name -match "${ArchivePrefixRegex}_(before|after)_(\d{8}_\d{4})\.mdz") {
            $Matches[2]
        } else {
            $_.CreationTime.ToString("yyyyMMdd_HHmm")
        }
    }

    # До ліміту версій зараховуються лише сесії, що мають хоча б один
    # повністю перевірений архів. Неповна нова сесія не повинна витіснити
    # стару придатну точку відновлення.
    # #300: сесії обходяться від найновішої (Name = мітка часу
    # yyyyMMdd_HHmm, той самий порядок, що й retention нижче). -NoFailureFlags
    # отримує лише сесія, СТАРША за вже підтверджену придатну точку
    # відновлення: збій 7z t найновішої сесії або будь-якої сесії, новішої
    # за всі придатні (зокрема коли найновіша непридатна лише через hash),
    # лишається критичним (exit 41), як до #300.
    $validRestorePointNewerSeen = $false
    $validGroups = @()
    $invalidGroups = @()
    # #422: явний стан кожної непридатної сесії для aging (InvalidRetentionDays):
    # PROVEN_DELETABLE — 7-Zip сам забракував вміст УСІХ її архівів;
    # UNKNOWN — усе інше (hash-файл відсутній/некоректний/не читається/не
    # збігається, виняток чи збій виконання 7z t). Неможливість довести,
    # що сесію безпечно видаляти, не є доказом, що її можна видалити.
    $invalidGroupStates = @{}
    foreach ($group in @($archiveGroups | Sort-Object Name -Descending)) {
        $validArchiveCount = 0
        $isOlderGroup = $validRestorePointNewerSeen
        $groupAllArchivesProvenCorrupt = $true
        $groupUnknownReason = $null
        foreach ($archive in @($group.Group)) {
            $hashPath = "$($archive.FullName).sha512"
            $archiveValid = $false
            # #422: VALID / PROVEN_CORRUPT / UNKNOWN; типово UNKNOWN —
            # будь-який шлях, що не дійшов до доказу, лишається невідомим.
            $archiveState = 'UNKNOWN'
            try {
                if (-not (Test-Path -LiteralPath $hashPath -PathType Leaf)) {
                    throw "відсутній hash-файл"
                }
                $hashText = ([System.IO.File]::ReadAllText($hashPath)).Trim([char]0xFEFF).Trim()
                if ($hashText -notmatch '^(?<Hash>[a-fA-F0-9]{128})\s+\*(?<FileName>.+)$') {
                    throw "некоректний формат hash-файлу"
                }
                if ($Matches.FileName -cne $archive.Name) {
                    throw "hash-файл належить іншому архіву"
                }
                $expectedHash = $Matches.Hash.ToUpperInvariant()
                $actualHash = Get-SHA512HashCompatible -FilePath $archive.FullName
                if ($actualHash -cne $expectedHash) {
                    throw "SHA512 не збігається"
                }
                # #300: виняток самої перевірки (а не результат) — перевірку не
                # виконано, це збій виконання, не доказ пошкодження архіву:
                # fail-closed, прапорці навіть для старшої сесії.
                $integrityPassed = $false
                $integrityFailureInfo = @{}
                try {
                    $integrityPassed = Test-BRAVOMaintenanceSevenZipArchiveIntegrity `
                        -SevenZipPath $ARC_PATH `
                        -ArchivePath $archive.FullName `
                        -NoFailureFlags:$isOlderGroup `
                        -FailureInfo $integrityFailureInfo
                } catch {
                    Write-Log "Перевірку 7z t не виконано: $($archive.Name) — $($_.Exception.Message)" -Level "ERROR"
                    $script:criticalErrorOccurred = $true
                    $script:restoreIntegrityFailed = $true
                    if ($null -ne $Outcome) { $Outcome['IntegrityFailed'] = $true }
                    throw "перевірку 7z t не виконано"
                }
                if ($null -ne $Outcome -and $integrityFailureInfo.ContainsKey('FailureFlagsSet') -and
                    [bool]$integrityFailureInfo['FailureFlagsSet']) {
                    $Outcome['IntegrityFailed'] = $true
                }
                if (-not $integrityPassed) {
                    # #422: доказ пошкодження вмісту — лише archive-specific
                    # збій за канонічним класифікатором (7-Zip відпрацював і
                    # сам забракував архів); решта — збій виконання перевірки.
                    # Відхилений пароль — не доказ: байти архіву вже збіглися
                    # з перевіреним .sha512, тож змінився пароль, а не вміст.
                    if ($integrityFailureInfo.ContainsKey('PasswordRejected') -and
                        [bool]$integrityFailureInfo['PasswordRejected']) {
                        throw "перевірка 7z t не пройдена (7-Zip відхилив пароль — це не доказ пошкодження архіву: SHA512 збігається з перевіреним)"
                    }
                    # Доказ — лише власні повідомлення 7-Zip про пошкоджені
                    # дані (ContentCorruption); непідтримуваний метод чи
                    # формат — несумісність інструмента, не вмісту.
                    if ($integrityFailureInfo.ContainsKey('ArchiveSpecific') -and
                        [bool]$integrityFailureInfo['ArchiveSpecific']) {
                        if ($integrityFailureInfo.ContainsKey('ContentCorruption') -and
                            [bool]$integrityFailureInfo['ContentCorruption']) {
                            $archiveState = 'PROVEN_CORRUPT'
                            throw "перевірка 7z t не пройдена (7-Zip забракував вміст архіву)"
                        }
                        throw "перевірка 7z t не пройдена (7-Zip не зміг перевірити архів: метод стиснення, формат чи версія 7-Zip — це не доказ пошкодження архіву: SHA512 збігається з перевіреним)"
                    }
                    throw "перевірка 7z t не пройдена (збій виконання перевірки, не доказ пошкодження архіву)"
                }
                $archiveValid = $true
                $archiveState = 'VALID'
                $validArchiveCount++
            } catch {
                Write-Log "Архів реставрації не зараховано як точку відновлення: $($archive.Name) — $($_.Exception.Message)" -Level "WARNING"
                if ($archiveState -cne 'PROVEN_CORRUPT' -and $null -eq $groupUnknownReason) {
                    $groupUnknownReason = "$($archive.Name) — $($_.Exception.Message)"
                }
            }
            if ($archiveState -cne 'PROVEN_CORRUPT') {
                $groupAllArchivesProvenCorrupt = $false
            }
        }

        if ($validArchiveCount -gt 0) {
            $validGroups += $group
            $validRestorePointNewerSeen = $true
        } else {
            $invalidGroups += $group
            $invalidGroupState = 'UNKNOWN'
            if ($groupAllArchivesProvenCorrupt) {
                $invalidGroupState = 'PROVEN_DELETABLE'
            }
            $invalidGroupStates[[string]$group.Name] = @{
                State = $invalidGroupState
                Reason = $groupUnknownReason
            }
        }
    }

    # #300 / #424: жодної придатної точки відновлення не лишилось —
    # критично (exit 41) незалежно від етапу, на якому забраковано сесії
    # (SHA512 чи 7z t), навіть якщо окремі збої старіших сесій були лише
    # WARNING. рев'ю P1 (раунд 3): раніше умова вимагала збою 7z t, і сесії,
    # забраковані вже на SHA512 (hash-файл відсутній / некоректний / не
    # збігається / не читається), давали лише exit 10. Видалення це не
    # розширює: без підтвердженої точки $groupsToKeep і $groupsToDelete
    # порожні, тож непридатні сесії не видаляються (#422).
    if (@($validGroups).Count -eq 0) {
        Write-Log "Не лишилось жодної придатної точки відновлення у $Path (жодна сесія не пройшла перевірку SHA512 і 7z t)" -Level "ERROR"
        $script:criticalErrorOccurred = $true
        $script:restoreIntegrityFailed = $true
        if ($null -ne $Outcome) { $Outcome['IntegrityFailed'] = $true }
    }

    # F8 (security review): KeepCount < 1 за Select-Skip означає "видалити всі
    # придатні сесії". Fail-closed: схема має відхиляти таке значення, а тут
    # (захисно, ПІСЛЯ діагностики цілісності вище, але ДО першого
    # Select-Object -First/-Skip $KeepCount: від'ємне значення дає ERROR, а не
    # ParameterBinding exception) retention пропускається цілком.
    # #484/#494: guard НЕ переносити перед перевірками SHA512/7z t:
    # ArchivesKeepCount = 0 проходить preflight (відхиляє лише < 0) і схему
    # Configurator, а ранній return без сканування лишав би Outcome,
    # criticalErrorOccurred і restoreIntegrityFailed невиставленими (втрата exit 41).
    if ($KeepCount -lt 1) {
        Write-Log "ArchivesKeepCount = $KeepCount (< 1): retention архівів реставрації ПРОПУЩЕНО, щоб не видалити всі точки відновлення. Вкажіть значення не менше 1." -Level "ERROR"
        return
    }
    $sortedGroups = @($validGroups | Sort-Object Name -Descending)
    if ($ProtectBeforeOnlySessions) {
        $beforeOnlyProtectedGroups = @($sortedGroups | Where-Object {
                @($_.Group | Where-Object { $_.Name -like "*_after_*" }).Count -eq 0
            })
        if ($beforeOnlyProtectedGroups.Count -gt 0) {
            Write-Log "Retention: активний лічильник невдалих реставрацій (Issue #438) — before-only сесії ($($beforeOnlyProtectedGroups.Count)) не зараховуються до KeepCount і не видаляються" -Level "INFO"
        }
        $sortedGroups = @($sortedGroups | Where-Object {
                @($_.Group | Where-Object { $_.Name -like "*_after_*" }).Count -gt 0
            })
    }
    $groupsToKeep = @($sortedGroups | Select-Object -First $KeepCount)
    $groupsToDelete = @($sortedGroups | Select-Object -Skip $KeepCount)
    $invalidCutoff = (Get-Date).AddDays(-[math]::Max(1, $InvalidRetentionDays))
    $staleInvalidGroups = @(
        $invalidGroups | Where-Object {
            $newestInvalidFile = $_.Group | Sort-Object LastWriteTime -Descending | Select-Object -First 1
            $null -ne $newestInvalidFile -and $newestInvalidFile.LastWriteTime -lt $invalidCutoff
        }
    )
    # #422: стару непридатну сесію видаляємо лише за доказом (PROVEN_DELETABLE)
    # і лише поки після цього прогону лишається хоча б одна підтверджена
    # точка відновлення ($groupsToKeep, а не всі $validGroups: за
    # ArchivesKeepCount = 0 придатні сесії теж видаляються): коли
    # непридатне все, причина швидше системна (пароль, 7-Zip, доступ), ніж
    # пошкодження кожного архіву. Решта лишається з WARNING, що називає
    # сесію і причину.
    $staleDeletableGroups = @()
    foreach ($staleGroup in $staleInvalidGroups) {
        $staleGroupState = $invalidGroupStates[[string]$staleGroup.Name]
        $staleGroupProven = ($null -ne $staleGroupState -and $staleGroupState['State'] -ceq 'PROVEN_DELETABLE')
        if ($staleGroupProven -and @($groupsToKeep).Count -gt 0) {
            $staleDeletableGroups += $staleGroup
        } elseif ($staleGroupProven) {
            Write-Log "Непридатну сесію $($staleGroup.Name) (старшу за $InvalidRetentionDays днів) НЕ видалено: після прогону не лишається жодної підтвердженої точки відновлення — непридатність усіх сесій може бути системною (пароль, 7-Zip, доступ), а не пошкодженням архівів. Перевірте архіви сесії вручну." -Level "WARNING"
        } else {
            $staleGroupReason = 'причину не визначено'
            if ($null -ne $staleGroupState -and $null -ne $staleGroupState['Reason']) {
                $staleGroupReason = [string]$staleGroupState['Reason']
            }
            Write-Log "Непридатну сесію $($staleGroup.Name) (старшу за $InvalidRetentionDays днів) НЕ видалено: непридатність не доведена — $staleGroupReason. Автоматично видаляється лише сесія, вміст усіх архівів якої забракував 7-Zip; перевірте архіви сесії вручну." -Level "WARNING"
        }
    }
    # #424: у режимі лише перевірки вся діагностика вище вже записана;
    # повертаємось до будь-якого видалення (ні сесій понад KeepCount, ні
    # доведено непридатних). Інваріант #422: перевірка без видалення.
    if ($ReportOnly) {
        foreach ($staleGroup in $staleDeletableGroups) {
            Write-Log "Непридатну сесію $($staleGroup.Name) (старшу за $InvalidRetentionDays днів) НЕ видалено: retention працює лише в режимі перевірки (сесій не більше за ArchivesKeepCount = $KeepCount). 7-Zip забракував вміст усіх її архівів; звичайний retention видалить її, коли сесій стане більше за ArchivesKeepCount." -Level "WARNING"
        }
        return
    }

    if ($staleDeletableGroups.Count -gt 0) {
        Write-Log "Видаляємо $($staleDeletableGroups.Count) непридатних сесій, старших за $InvalidRetentionDays днів (7-Zip забракував вміст усіх їхніх архівів)" -Level "WARNING"
        $groupsToDelete = @($groupsToDelete) + @($staleDeletableGroups)
    }

    if ($groupsToDelete.Count -eq 0) {
        # Не виводимо повідомлення, якщо немає що видаляти
        return
    }

    Write-Log "Знайдено $($mainArchiveFiles.Count) архівів реставрації" -Level "INFO"
    Write-Log "Зберігаємо $($groupsToKeep.Count) найсвіжіших сесій архівів, видаляємо $($groupsToDelete.Count) найстаріших сесій" -Level "INFO"

    # Показуємо які сесії зберігаємо (тільки в режимі DEBUG)
    Write-Log "Сесії для збереження (найсвіжіші):" -Level "DEBUG"
    foreach ($group in $groupsToKeep) {
        $sessionTime = $group.Name
        # dev.16: явна array-матеріалізація через @(...) — під PowerShell
        # 5.1 + Set-StrictMode, коли Where-Object повертає рівно один
        # результат, pipeline віддає скалярний FileInfo замість масиву, і
        # .Count на ньому кидає "The property 'Count' cannot be found on
        # this object": підтверджено реальним acceptance-прогоном dev.15
        # на HOST-11 (виняток після [8/8], перехоплений fail-safe catch).
        $beforeCount = @($group.Group | Where-Object { $_.Name -like "*_before_*" }).Count
        $afterCount = @($group.Group | Where-Object { $_.Name -like "*_after_*" }).Count
        Write-Log "  - $sessionTime (before: $beforeCount, after: $afterCount)" -Level "DEBUG"
    }

    $deletedCount = 0
    $errorCount = 0

    # Видаляємо найстаріші сесії (всі файли пов'язані з цими сесіями)
    foreach ($group in $groupsToDelete) {
        $sessionTime = $group.Name
        Write-Log "Видалення сесії: $sessionTime ($($group.Count) файлів)..." -Level "INFO"
        
        # Видаляємо всі файли цієї сесії (основні архіви та контрольні суми)
        # #424 (рев'ю P2, раунд 3): -LiteralPath — той самий буквальний
        # каталог, який перевіряв Get-BRAVORestoreArchiveMainFiles, а не
        # сусідній, що збігся б із шаблоном [ / ].
        $sessionFiles = Get-ChildItem -LiteralPath $Path -ErrorAction SilentlyContinue | 
            Where-Object { 
                $_.Name -match "${ArchivePrefixRegex}_(before|after)_${sessionTime}" 
            }
        
        foreach ($file in $sessionFiles) {
            try {
                Write-Log "  Видалення: $($file.Name)..." -Level "DEBUG"
                Remove-Item -LiteralPath $file.FullName -Force -ErrorAction Stop
                $deletedCount++
                Write-Log "  Старий архів видалено: $($file.Name)" -Level "SUCCESS"
            }
            catch {
                $errorCount++
                Write-Log "  ПОМИЛКА при видаленні $($file.Name): $($_.Exception.Message)" -Level "ERROR"
            }
        }
    }

    # Логуємо результати
    if ($deletedCount -gt 0) {
        Write-Log "Видалено $deletedCount файлів зі старих сесій архівів (збережено $KeepCount найсвіжіших сесій)" -Level "SUCCESS"
        
        # Показуємо що залишилось (тільки в режимі DEBUG)
        # dev.16: та сама scalar-Count проблема, що вище — Get-ChildItem
        # повертає одиничний FileInfo (не масив), коли залишається рівно
        # один файл; @(...) гарантує масив незалежно від кількості
        # результатів (0/1/N), тому .Count і foreach лишаються безпечними.
        $remainingFiles = @(
            Get-ChildItem -Path $Path -Filter "${ArchivePrefix}_*" -ErrorAction SilentlyContinue
        )
        if ($remainingFiles.Count -gt 0) {
            Write-Log "Залишилось архівів: $($remainingFiles.Count)" -Level "DEBUG"
            foreach ($file in $remainingFiles) {
                Write-Log "  - $($file.Name)" -Level "DEBUG"
            }
        }
    }
    
    if ($errorCount -gt 0) {
        $errorMsg = "Виникло $errorCount помилок під час видалення старих архівів"
        Write-Log "$errorMsg" -Level "ERROR"
    }
}

# ===== ФУНКЦІЯ ПЕРЕВІРКИ ВІЛЬНОГО МІСЦЯ =====
function Get-BRAVOMaintenanceDiskSpaceEntities {
    # Будує per-entity вхід для Invoke-BRAVODiskSpaceClassifier (заміна
    # колишнього Check-FreeSpace, fix/5.2.3-operation-aware-disk-space):
    #   - health-only sweep усіх локальних Fixed-дисків (§11 — health
    #     monitoring не прибирається, RequiresFreeSpace=false);
    #   - $ROOT_LIMS як єдиний write-required MaintenanceWorkingVolume.
    #     Phase 0 characterization (BRAVO_5_2_2_DISK_SPACE_TASK_FINAL.md
    #     §5.3) підтвердила: ARC_DIR/TRACE_DIR/LOG_DIR/EXCHANGE_LOG_DIR/
    #     APACHE_DAILY_LOG_DIR/BRAVOWEB_APP_DAILY_LOG_DIR — усі похідні
    #     від дерева ROOT_LIMS, і жодна поточна Maintenance-операція не
    #     надає exact/verified розрахунок вимоги (на відміну від Archive,
    #     де є Get-BRAVOArchiveEstimatedSpaceRequirement). Тому
    #     RequirementGranularity='Unknown' — чесне відображення поточного
    #     стану, не евристична вигадка; звужується до
    #     KnownRequiredLowerBoundGB=0/ResidualAvailableGB=AvailableGB, тобто
    #     legacy floor fallback (§45), АЛЕ коректно застосований лише до
    #     тому ROOT_LIMS, а не до КОЖНОГО Fixed-диска, як робив
    #     Check-FreeSpace у 5.2.1 — саме це усуває false-positive blocking
    #     для непов'язаних дисків (§1), не послаблюючи захист самого
    #     робочого тому.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$RootLimsPath,
        [Parameter(Mandatory = $true)][double]$MinimumFreeSpaceGB,
        [object[]]$Drives
    )

    $entitySpecs = New-Object System.Collections.Generic.List[object]

    $usingInjectedDrives = $PSBoundParameters.ContainsKey('Drives')
    $healthDrives = @(if ($usingInjectedDrives) {
        $Drives | Where-Object { $_.DriveType -eq [System.IO.DriveType]::Fixed }
    } else {
        [System.IO.DriveInfo]::GetDrives() | Where-Object { $_.DriveType -eq [System.IO.DriveType]::Fixed }
    })
    foreach ($driveInfo in $healthDrives) {
        $driveName = if ($usingInjectedDrives) {
            ([string]$driveInfo.Drive).TrimEnd('\').ToUpperInvariant()
        } else {
            ([string]$driveInfo.Name).TrimEnd('\').ToUpperInvariant()
        }
        [void]$entitySpecs.Add([pscustomobject]@{
            DisplayPath = "$driveName\"
            Roles = @('HealthOnly')
            RequiresAccess = $false
            RequiresFreeSpace = $false
            MinimumFreeSpaceGB = $MinimumFreeSpaceGB
        })
    }

    if (-not [string]::IsNullOrWhiteSpace($RootLimsPath)) {
        [void]$entitySpecs.Add([pscustomobject]@{
            DisplayPath = $RootLimsPath
            Roles = @('MaintenanceWorkingVolume')
            RequiresAccess = $true
            RequiresFreeSpace = $true
            RequirementGranularity = 'Unknown'
        })
    }

    return $entitySpecs.ToArray()
}

function Invoke-BRAVOMaintenanceDiskSpaceCheck {
    # Замінює Check-FreeSpace (5.2.1) — видалено в 5.2.3 разом з переходом
    # на спільний BRAVO.DiskSpace-класифікатор
    # (fix/5.2.3-operation-aware-disk-space). Той самий boolean-контракт
    # виклик-сайту: $true = продовжувати (успіх або non-blocking WARNING),
    # $false = критична відмова ($script:criticalErrorOccurred=$true,
    # той самий generic exit 60 MaintenanceFailed — новий exit code НЕ
    # вводиться, §56.1).
    [CmdletBinding()]
    param(
        [string]$ROOT_LIMS,
        [string[]]$ExcludedDrives = @(),
        [object[]]$Drives
    )

    Write-Log "Перевірка вільного місця на всіх локальних дисках..." -Level "DEBUG"
    # Пояснення для кроку; без відповіді класифікатора місце не перевірено.
    $script:BRAVOMaintenanceDiskSpaceDetails = 'місце не перевірено'

    try {
        # M10: активна write-heavy Maintenance-операція (Maintenance
        # завжди потенційно пише під ROOT_LIMS — ARC_DIR/LOG_DIR/трасування),
        # але цільовий том визначити не вдалося (порожній/невизначений
        # ROOT_LIMS) => fail-closed BLOCK, не мовчазний ALLOW і не вгаданий
        # диск.
        if ([string]::IsNullOrWhiteSpace($ROOT_LIMS)) {
            $errorMsg = "MaintenanceTargetUndetermined: ROOT_LIMS не визначено, цільовий том для write-heavy операції встановити неможливо"
            Write-Log "ПОМИЛКА: $errorMsg" -Level "ERROR"
            if ($script:SlackMode -ne "none") {
                Send-SlackAlert -Message $errorMsg -IsCritical
            }
            $script:criticalErrorOccurred = $true
            return $false
        }

        $entityParams = @{ RootLimsPath = $ROOT_LIMS; MinimumFreeSpaceGB = $MIN_FREE_SPACE }
        if ($PSBoundParameters.ContainsKey('Drives')) { $entityParams.Drives = $Drives }
        $entitySpecs = Get-BRAVOMaintenanceDiskSpaceEntities @entityParams

        $classifierParams = @{
            EntitySpecs = $entitySpecs
            MinimumFreeSpaceGB = $MIN_FREE_SPACE
            ExcludedDrives = $ExcludedDrives
            RequirementPolicy = 'MaintenanceExactOnly'
        }
        if ($PSBoundParameters.ContainsKey('Drives')) { $classifierParams.Drives = $Drives }
        $classified = Invoke-BRAVODiskSpaceClassifier @classifierParams
        Write-BRAVODiskSpaceDecisionLog -Results $classified.Results -Logger { param($line) Write-Log $line -Level 'INFO' }
        $script:BRAVOMaintenanceDiskSpaceDetails = Get-BRAVODiskSpaceStepDetails -Results $classified.Results

        foreach ($result in $classified.Results) {
            if ($result.Roles -contains 'HealthOnly' -and $result.CapacityState -eq 'Known') {
                Write-Log (
                    "Диск $($result.Drive): доступно $($result.AvailableGB) GB з $($result.TotalGB) GB " +
                    "(потрібно мінімум: $MIN_FREE_SPACE GB)"
                ) -Level 'INFO'
            }
        }
        foreach ($warningText in @($classified.Warnings)) {
            Write-Log $warningText -Level 'WARNING'
        }

        if (-not $classified.Success) {
            $errorMsg = "Недостатньо вільного місця або не вдалося перевірити необхідний том: $(@($classified.Problems) -join '; ')"
            Write-Log "ПОМИЛКА: $errorMsg" -Level "ERROR"
            if ($script:SlackMode -ne "none") {
                Send-SlackAlert -Message $errorMsg -IsCritical
            }
            $script:criticalErrorOccurred = $true
            return $false
        }

        # Зведення по дисках потрапляє у фінальний звіт через
        # $script:freeSpaceSummary — той самий текстовий формат, що 5.2.1,
        # щоб не міняти виклик-сайти цієї змінної нижче за течією.
        $script:freeSpaceSummary = @($classified.Results | Where-Object { $_.Roles -contains 'HealthOnly' -and $_.CapacityState -eq 'Known' } | ForEach-Object {
            "$($_.Drive) $($_.AvailableGB) GB з $($_.TotalGB) GB"
        })

        return $true
    }
    catch {
        $script:BRAVOMaintenanceDiskSpaceDetails = 'місце не перевірено'
        $errorMsg = "Помилка перевірки місця: $($_.Exception.Message)"
        Write-Log "ПОМИЛКА: $errorMsg" -Level "ERROR"
        # В режимі "none" не відправляємо повідомлення
        if ($script:SlackMode -ne "none") {
            Send-SlackAlert -Message $errorMsg -IsCritical
        }
        $script:criticalErrorOccurred = $true
        return $false
    }
}

# Функція перевірки контрольних сум архіву
function Get-SHA512HashCompatible {
    param([string]$FilePath)

    return (Get-BRAVOFileHash -Path $FilePath -Algorithm SHA512).Hash.ToUpperInvariant()
}

function Verify-Backup {
    # Повна перевірка before/after-архіву моделі: канонічна перевірка
    # цілісності 7-Zip (7z t через Test-BRAVOMaintenanceSevenZipArchiveIntegrity
    # -> BRAVO.ArchiveHelpers\Test-SevenZipArchiveIntegrity — та сама, що в
    # Archive) і лише для ПЕРЕВІРЕНОГО архіву — запис .sha512. Раніше функція
    # лише рахувала SHA512 і повертала $true для будь-якого наявного файлу,
    # а 7z t жив окремо на кожному call site; тепер «перевірено» означає
    # саме перевірено, а пошкоджений архів / невірний пароль / збій чи
    # відсутність 7-Zip дають $false (fail-closed) без .sha512.
    param(
        [string]$SevenZipPath,
        [string]$ArchivePath
    )
    
    Write-Log "Перевірка архіву (7z t + SHA512): $([System.IO.Path]::GetFileName($ArchivePath))" -Level "INFO"
    
    if (-not (Test-Path $ArchivePath)) {
        $errorMsg = "Архів не знайдено: $ArchivePath"
        Write-Log "ПОМИЛКА: $errorMsg" -Level "ERROR"
        $script:criticalErrorOccurred = $true
        $script:restoreIntegrityFailed = $true
        return $false
    }

    $shaFile = "$ArchivePath.sha512"
    $fileName = [System.IO.Path]::GetFileName($ArchivePath)

    # Прапорці criticalErrorOccurred/restoreIntegrityFailed на збій 7z t
    # виставляє сам Test-BRAVOMaintenanceSevenZipArchiveIntegrity (єдина
    # політика Maintenance для всіх перевірок 7-Zip).
    if (-not (Test-BRAVOMaintenanceSevenZipArchiveIntegrity `
            -SevenZipPath $SevenZipPath `
            -ArchivePath $ArchivePath)) {
        Write-Log "ПОМИЛКА: Архів $fileName не пройшов перевірку цілісності 7-Zip; SHA512 не створено" -Level "ERROR"
        # Застарілий .sha512 від попереднього прогону не має лишатися
        # поруч із архівом, що не пройшов перевірку.
        if (Test-Path -LiteralPath $shaFile -PathType Leaf) {
            Remove-Item -LiteralPath $shaFile -Force -ErrorAction SilentlyContinue
        }
        return $false
    }

    $valid = $true

    try {
        # Генерація контрольної суми
        $hash = Get-SHA512HashCompatible -FilePath $ArchivePath
        "$hash *$fileName" | Out-File -FilePath $shaFile -Encoding ASCII
        
        # Повний шлях до архіву без зайвого розширення
        Write-Log "Контрольна сума архіву збережена для -> $ArchivePath" -Level "SUCCESS"
    }
    catch {
        Write-Log "ПОМИЛКА: Помилка перевірки архіву $fileName - $($_.Exception.Message)" -Level "ERROR"
        # 7z t пройшов, але SHA512 не пораховано чи не записано: архів не
        # «перевірений» (контракт .sha512 лише для перевіреного архіву),
        # тож напівзаписаний sidecar прибираємо, а збій позначаємо
        # критичним і для прямого виклику (call sites виставляють його теж).
        if (Test-Path -LiteralPath $shaFile -PathType Leaf) {
            Remove-Item -LiteralPath $shaFile -Force -ErrorAction SilentlyContinue
        }
        $script:criticalErrorOccurred = $true
        $valid = $false
    }

    return $valid
}

# Функція перевірки розмірів .md файлів. Повертає пояснення для кроку: які
# саме файли завеликі (до трьох найбільших) і яка межа; без таких — нічого.
function Check-MdFileSizes {
    param(
        $MODEL_PATH,
        $MAX_MD_FILE_SIZE,
        [string[]]$ExcludePatterns = @()
    )
    
    Write-Log "==="
    Write-Log "=== ПЕРЕВІРКА РОЗМІРІВ .MD ФАЙЛІВ ==="
    Write-Log "Перевірка розмірів файлів .md..." -Level "INFO"
    
    # [IO.DirectoryInfo]::EnumerateFiles замість Get-ChildItem -Recurse: на
    # непатчених білдах Windows Server 2016 (RTM, без Cumulative Update)
    # рекурсивний PowerShell-провайдер FileSystemProvider.Dir падає з
    # AccessViolationException у clr.dll на великих деревах каталогів.
    # Пряме звернення до .NET минає цей шар і дає ті самі об'єкти FileInfo.
    $modelDirectoryInfo = New-Object System.IO.DirectoryInfo($MODEL_PATH)
    $oversizedFiles = @(
        $modelDirectoryInfo.EnumerateFiles('*.md', [System.IO.SearchOption]::AllDirectories) |
        Where-Object {
            # EnumerateFiles, на відміну від Get-ChildItem без -Force, не
            # пропускає приховані й системні файли — фільтруємо їх самі,
            # щоб не змінити поведінку.
            ($_.Attributes -band ([IO.FileAttributes]::Hidden -bor [IO.FileAttributes]::System)) -eq 0 -and
            $_.Length -gt $MAX_MD_FILE_SIZE
        }
    )
    $largeFiles = @()
    $excludedFiles = @()

    foreach ($file in $oversizedFiles) {
        $relativePath = Get-BRAVOModelRelativePath -FullName $file.FullName -RootPath $MODEL_PATH
        $isExcluded = $false

        foreach ($pattern in $ExcludePatterns) {
            $normalizedPattern = $pattern.Replace('/', '\')
            if ($file.Name -like $normalizedPattern -or
                $relativePath -like $normalizedPattern -or
                $file.FullName -like $normalizedPattern) {
                $isExcluded = $true
                break
            }
        }

        if ($isExcluded) {
            $excludedFiles += $relativePath
        } else {
            $largeFiles += $file
        }
    }

    if ($excludedFiles.Count -gt 0) {
        $excludedList = ($excludedFiles | ForEach-Object { "- $_" }) -join "`n"
        Write-Log "Виключено з контролю розміру $($excludedFiles.Count) файлів .md згідно з конфігурацією:`n$excludedList" -Level "DEBUG"
    }

    if ($largeFiles.Count -gt 0) {
        # Формуємо список файлів через StringBuilder
        $fileListBuilder = New-Object System.Text.StringBuilder
        foreach ($file in $largeFiles) {
            $sizeFormatted = Format-FileSize $file.Length
            $relativePath = Get-BRAVOModelRelativePath -FullName $file.FullName -RootPath $MODEL_PATH
            [void]$fileListBuilder.AppendLine("- $relativePath : $sizeFormatted")
        }
        $fileList = $fileListBuilder.ToString()

        $message = "Знайдено $($largeFiles.Count) файлів .md, розмір яких перевищує $($MAX_MD_FILE_SIZE / 1MB) МБ:`n$fileList"
        # Повний перелік — у журналі; alert — count + вибірка (compact).
        $largeMdAlertLines = @(
            "Знайдено $(Format-BRAVOUkrainianCount -Count $largeFiles.Count -One 'файл' -Few 'файли' -Many 'файлів') .md, розмір яких перевищує $($MAX_MD_FILE_SIZE / 1MB) МБ."
            ''
        ) + @(Format-BRAVONotificationListSummary `
            -ExampleLines @($largeFiles | ForEach-Object {
                "$(Get-BRAVOModelRelativePath -FullName $_.FullName -RootPath $MODEL_PATH) : $(Format-FileSize $_.Length)"
            }) `
            -TotalCount $largeFiles.Count) + @(
            ''
            'Повний перелік — у журналі BRAVO_MAINTENANCE.'
        )
        Write-Log $message -Level "WARNING"
        $null = Send-SlackAlert -Message ($largeMdAlertLines -join "`n") -IsCritical

        $detailParts = @($largeFiles | Sort-Object -Property Length -Descending | Select-Object -First 3 | ForEach-Object {
                "$(Get-BRAVOModelRelativePath -FullName $_.FullName -RootPath $MODEL_PATH): $(Format-FileSize $_.Length)"
            })
        if ($largeFiles.Count -gt 3) { $detailParts += "ще файлів: $($largeFiles.Count - 3)" }
        return (($detailParts + "межа: $(Format-FileSize $MAX_MD_FILE_SIZE)") -join '; ')
    } elseif ($oversizedFiles.Count -gt 0) {
        Write-Log "Усі великі файли .md виключені з контролю розміру налаштуваннями конфігурації." -Level "DEBUG"
    } else {
        Write-Log "Файли .md з розміром більше $($MAX_MD_FILE_SIZE / 1MB) МБ не знайдено." -Level "INFO"
    }
}

# Блок "Стан етапів:" (стани всіх етапів прогону) для фінального сповіщення.
# Винесено з Send-FinalReport, щоб той самий блок потрапляв у КОЖНУ гілку
# звіту, а не лише в успішну: раніше, щойно Test-RangeIdUsage клав запис у
# CriticalErrorsList (перевищення порогу діапазонів ID), фінальне
# сповіщення містило ЛИШЕ цей запис — статуси реставрації, .md, trace,
# очистки, вільного місця і попередження з NotificationAlertQueue
# оператор не бачив.
function Get-BRAVOMaintenanceFinalReportCheckLines {
    $completedCheckLines = New-Object 'System.Collections.Generic.List[string]'
    $lastRestoreTime = $restoreCompletedAt
    # Персистована дата — джерело істини для ОБОХ шляхів: маркери
    # restore_done_*.marker бачать лише автоматичну реставрацію
    # (примусова їх свідомо не створює), тому реальне повідомлення
    # показувало "ще не виконувалася" через 20 хвилин після успішної
    # примусової. Маркери лишаються legacy-fallback для станів,
    # записаних попередніми версіями.
    if ($null -eq $lastRestoreTime) {
        $lastRestoreTime = Get-BRAVORestoreLastSuccessfulAt -State (Read-BRAVORestoreState)
    }
    if ($null -eq $lastRestoreTime) {
        $lastRestoreMarker = @(Get-BRAVOFiles -Path $LOG_DIR -Filter "restore_done_*.marker" |
            Sort-Object LastWriteTime -Descending |
            Select-Object -First 1)
        if ($lastRestoreMarker.Count -gt 0) {
            $lastRestoreTime = [datetime]$lastRestoreMarker[0].LastWriteTime
        }
    }
    $lastRestoreText = if ($null -ne $lastRestoreTime) {
        $lastRestoreTime.ToString("dd.MM.yyyy HH:mm")
    } elseif (-not $BravoMaintenanceEnabled) {
        "немає даних (компонент BRAVO вимкнено)"
    } else {
        "ще не виконувалася"
    }
    # Блок будується з ФАКТИЧНИХ статусів етапів (див.
    # New-BRAVOMaintenanceCompletedLines): збійний етап отримує ❌/⚠️
    # і причину, а не ✅ від самої лише наявності компонента.
    $traceCountText = if ($BravoMaintenanceEnabled -and $traceOutputProcessed) {
        Format-BRAVOUkrainianCount -Count $traceOutputProcessedCount -One "файл" -Few "файли" -Many "файлів"
    } else {
        $null
    }
    $exchangeCountText = if ($exchangAPILogsProcessedCount -gt 0) {
        Format-BRAVOUkrainianCount -Count $exchangAPILogsProcessedCount -One "файл" -Few "файли" -Many "файлів"
    } else {
        $null
    }
    foreach ($completedLine in @(New-BRAVOMaintenanceCompletedLines `
            -LastRestoreText $lastRestoreText `
            -FreeSpaceInlineText (Get-MaintenanceFreeSpaceInlineText) `
            -TraceCountText $traceCountText `
            -ExchangeCountText $exchangeCountText)) {
        $completedCheckLines.Add([string]$completedLine)
    }
    return $completedCheckLines.ToArray()
}

# Для гілок з проблемами: збій побудови блоку статусів не повинен
# забрати в оператора саме сповіщення про проблему.
function Get-BRAVOMaintenanceFinalReportCheckLinesSafe {
    try {
        return @(Get-BRAVOMaintenanceFinalReportCheckLines)
    } catch {
        Write-Log -Message "Не вдалося додати статуси етапів до фінального сповіщення: $($_.Exception.Message)" -Level "WARNING"
        return @()
    }
}

# #398 (рефакторинг, без зміни поведінки): спільна побудова CRITICAL-
# повідомлення для ОБОХ гілок Send-FinalReport нижче (CriticalErrorsList і
# криticalErrorOccurred-без-записів) — відрізняються лише самі "первинні"
# деталі (конкретні помилки або узагальнена причина), решта (Title/
# TitleEmoji/Severity/чергa сповіщень/блок статусів етапів/LogPath)
# ідентична в обох.
function Get-BRAVOMaintenanceCriticalAlertMessage {
    param(
        [string[]]$PrimaryDetails,
        [TimeSpan]$Duration,
        $LOG_FILE
    )
    return New-MaintenanceNotificationMessage `
        -Title "КРИТИЧНІ ПОМИЛКИ ОБСЛУГОВУВАННЯ" `
        -TitleEmoji ":rotating_light:" `
        -Severity "CRITICAL" `
        -Duration $Duration `
        -Details (@($PrimaryDetails) +
            @($script:NotificationAlertQueue | ForEach-Object { [string]$_.Message }) +
            @(Get-BRAVOMaintenanceFinalReportCheckLinesSafe)) `
        -LogPath $LOG_FILE
}

# Функція для відправки фінального звіту
function Send-FinalReport {
    param(
        $LOG_FILE
    )

    # #299: усе, що вже в чергах, передається цьому звіту; страховка
    # Send-BRAVOMaintenanceEarlyExitAlerts надсилатиме лише пізніші записи.
    # Знімок береться тут, а доставленими записи позначаються лише перед
    # самою відправкою (або коли звіт свідомо нічого не надсилає): якщо
    # побудова тексту чи маршрутизація кине виняток, страховка у finally
    # надішле їх.
    $finalReportCriticalSnapshot = $script:CriticalErrorsList.Count
    $finalReportAlertQueueSnapshot = $script:NotificationAlertQueue.Count

    # Перевірка режиму "none" - повне вимкнення
    if ($script:SlackMode -eq "none") {
        $script:maintenanceDeliveredCriticalAlertCount = $finalReportCriticalSnapshot
        $script:maintenanceDeliveredAlertQueueCount = $finalReportAlertQueueSnapshot
        return
    }

    $elapsedTime = (Get-Date) - $script:ScriptStartTime
    $notificationMessage = ""
    $shouldSend = $false
    $notificationSeverity = "SUCCESS"

    if ($script:CriticalErrorsList.Count -gt 0) {
        # Є критичні помилки - відправляємо в режимах "errors_only" та "all"
        $notificationMessage = Get-BRAVOMaintenanceCriticalAlertMessage `
            -PrimaryDetails $script:CriticalErrorsList.ToArray() `
            -Duration $elapsedTime `
            -LOG_FILE $LOG_FILE
        $notificationSeverity = "CRITICAL"
        $shouldSend = $true
    }
    # Get-Variable замість прямого читання: під StrictMode Send-FinalReport
    # може викликатися там, де criticalErrorOccurred ще не ініціалізовано
    # (ізольований виклик у self-test); тоді гілка просто не спрацьовує.
    elseif ((Get-Variable -Name criticalErrorOccurred -Scope Script -ValueOnly -ErrorAction SilentlyContinue) -eq $true) {
        # #298: багато місць лише ставлять criticalErrorOccurred (-> exit 60)
        # і не додають запис у CriticalErrorsList. Без цієї гілки errors_only
        # мовчки повертався б. Окрема причина алерту: узагальнене CRITICAL
        # без деталей; записи NotificationAlertQueue (якщо є) додаються, щоб
        # не загубитись. Коди завершення не змінюються.
        $notificationMessage = Get-BRAVOMaintenanceCriticalAlertMessage `
            -PrimaryDetails @("Maintenance завершився з критичною помилкою без детальної причини. Подробиці дивіться в журналі.") `
            -Duration $elapsedTime `
            -LOG_FILE $LOG_FILE
        $notificationSeverity = "CRITICAL"
        $shouldSend = $true
    }
    elseif ($script:NotificationAlertQueue.Count -gt 0) {
        # Notification-only WARNING/ERROR/CRITICAL (Send-SlackAlert
        # -Severity, без -IsCritical) — окрема гілка від справжніх
        # execution-critical подій (CriticalErrorsList) вище: жодна з них
        # не встановлює criticalErrorOccurred і не потрапляє в
        # CriticalErrorsList/execution exit code (review finding #2), але
        # CONTENT-severity в самому повідомленні має відповідати
        # НАЙВИЩІЙ severity у черзі (CRITICAL > ERROR > WARNING) — не
        # downgrade-итись до WARNING лише тому, що всі вони маршрутизуються
        # в один ALERTS-канал (review, повторна знахідка після 95c05d7).
        # Відправляється в режимах "errors_only" та "all" (WARNING/ERROR/
        # CRITICAL завжди -> ALERTS).
        $queuedSeverities = @($script:NotificationAlertQueue | ForEach-Object { [string]$_.Severity })
        $notificationSeverity = if ($queuedSeverities -contains "CRITICAL") {
            "CRITICAL"
        } elseif ($queuedSeverities -contains "ERROR") {
            "ERROR"
        } else {
            "WARNING"
        }
        # Title/TitleEmoji узгоджені з тією самою обчисленою
        # notificationSeverity (не окремий, розбіжний inference) —
        # New-MaintenanceNotificationMessage отримує -Severity явно, тому
        # TitleEmoji тут суто презентаційний і не впливає на content severity.
        $alertQueueTitleEmoji = switch ($notificationSeverity) {
            "CRITICAL" { ":rotating_light:" }
            "ERROR" { ":x:" }
            default { ":warning:" }
        }
        $alertQueueTitle = if ($notificationSeverity -eq "CRITICAL") {
            "BRAVO MAINTENANCE — ПОТРІБНА ДІЯ (CRITICAL)"
        } else {
            "BRAVO MAINTENANCE — ПОТРІБНА ДІЯ"
        }
        $notificationMessage = New-MaintenanceNotificationMessage `
            -Title $alertQueueTitle `
            -TitleEmoji $alertQueueTitleEmoji `
            -Severity $notificationSeverity `
            -Duration $elapsedTime `
            -Details (@($script:NotificationAlertQueue | ForEach-Object { [string]$_.Message }) +
                @(Get-BRAVOMaintenanceFinalReportCheckLinesSafe)) `
            -LogPath $LOG_FILE
        $shouldSend = $true
    }
    else {
        # Немає критичних помилок - відправляємо тільки в режимі "all"
        if ($script:SlackMode -eq "all") {
            $completedCheckLines = @(Get-BRAVOMaintenanceFinalReportCheckLines)

            # dev.19 (виправлено): той самий канонічний
            # Get-BRAVOMaintenanceFinalStatus, що ЛОГ/консоль — раніше
            # Title завжди був "УСПІШНО" тут, навіть коли резолвиться
            # exit 10 (SuccessWithWarnings). Ця функція виконується
            # ВСЕРЕДИНІ зовнішнього try (Main, нижче), ДО його catch і ДО
            # фінального обчислення $script:maintenanceRuntimeExitCode
            # (після catch), тому тут беремо
            # "поточний знімок" через Get-BRAVOMaintenanceResolvedExitCode
            # — ТУ САМУ пріоритетну політику, не окрему копію; якщо після
            # цього виклику (напр. у Write-BRAVOTaskExecutionState чи
            # десь між ним і кінцем try) станеться необроблений виняток,
            # СПРАВЖНЄ $script:maintenanceRuntimeExitCode (обчислене
            # пізніше, після catch) може відрізнятися — і саме воно, а не
            # це повідомлення, керує процесним exit code.
            #
            # TitleEmoji тепер узгоджений із самим текстом (не завжди
            # ":white_check_mark:"): "УСПІШНО З ПОПЕРЕДЖЕННЯМИ" зі
            # ✅-іконкою була б суперечливою презентацією — канонічний
            # warning-маркер репозиторію ":warning:" (той самий контракт, що
            # й решта WARNING-сповіщень). Це вимагало узгодити й порядок
            # перевірок severity всередині New-MaintenanceNotificationMessage
            # (нижче за визначенням) — інакше "$Title -match 'УСПІШ'"
            # все одно перебивав би ":warning:" і severity лишався б
            # SUCCESS всупереч TitleEmoji. Ця гілка ніколи не викликається
            # для critical-помилок (той шлях — окрема, вища за пріоритетом
            # гілка Send-FinalReport, не змінена); тому тут можливі лише
            # 'УСПІШНО'/'УСПІШНО З ПОПЕРЕДЖЕННЯМИ'.
            $maintenanceNotificationExitCodeSnapshot = Get-BRAVOMaintenanceResolvedExitCode
            $maintenanceNotificationStatus = Get-BRAVOMaintenanceFinalStatus -ExitCode $maintenanceNotificationExitCodeSnapshot
            # NotificationSeverity (маршрутизація) виводиться з ТОГО САМОГО
            # канонічного final status, що визначає TitleEmoji/текст
            # повідомлення — єдине джерело істини, щоб фактичний вміст
            # ("УСПІШНО З ПОПЕРЕДЖЕННЯМИ" + :warning:) і канал доставки
            # (GENERAL/ALERTS) ніколи не розходились (review finding #1).
            $maintenanceIsPureSuccess = $maintenanceNotificationStatus.Text -eq 'УСПІШНО'
            $maintenanceNotificationTitleEmoji = if ($maintenanceIsPureSuccess) {
                ':white_check_mark:'
            } else {
                ':warning:'
            }
            $notificationSeverity = if ($maintenanceIsPureSuccess) { "SUCCESS" } else { "WARNING" }
            $notificationMessage = New-MaintenanceNotificationMessage `
                -Title "BRAVO MAINTENANCE — $($maintenanceNotificationStatus.Text)" `
                -TitleEmoji $maintenanceNotificationTitleEmoji `
                -Severity $notificationSeverity `
                -Duration $elapsedTime `
                -StatusLines @() `
                -Details $completedCheckLines `
                -LogPath $LOG_FILE
            $shouldSend = $true
        } else {
            # Режим "errors_only" - не відправляємо успішні повідомлення, просто виходимо
            return
        }
    }

    # Якщо повідомлення не повинно відправлятися - виходимо
    if (-not $shouldSend) {
        $script:maintenanceDeliveredCriticalAlertCount = $finalReportCriticalSnapshot
        $script:maintenanceDeliveredAlertQueueCount = $finalReportAlertQueueSnapshot
        return
    }

    # Показуємо заголовок тільки якщо відправка дійсно відбувається
    Write-Log -Message "==="
    Write-Log -Message "=== ВІДПРАВКА ПОВІДОМЛЕННЯ ПРО ПОДІЮ ==="
    Write-Log -Message "Відправка повідомлення в $NotificationProviderDisplayName" -Level "INFO"

    $notificationRoute = Resolve-BRAVONotificationRoute `
        -Severity $notificationSeverity `
        -NotificationMode $script:SlackMode `
        -RoutingTable $bravoSettings.NotificationRouting
    $script:maintenanceDeliveredCriticalAlertCount = $finalReportCriticalSnapshot
    $script:maintenanceDeliveredAlertQueueCount = $finalReportAlertQueueSnapshot
    try {
        Invoke-NotificationWebhook -Message $notificationMessage -WebhookUrl $script:NotificationWebhookUrls[$notificationRoute]
        Write-Log -Message "Фінальне повідомлення відправлено в $NotificationProviderDisplayName" -Level "SUCCESS"
    }
    catch {
        $errorDetails = $_.Exception.Message
        if ($_.ErrorDetails) {
            $errorDetails += " | Response: " + $_.ErrorDetails
        }
        Write-Log -Message "ПОМИЛКА відправки фінального повідомлення: $errorDetails" -Level "ERROR"
    }

    Write-Log -Message "==="
}

function Send-BRAVOMaintenanceOperationsEvent {
    # Канонічне, ЄДИНЕ місце відправлення Operations-події про
    # завершення Maintenance-прогону. НЕ викликається зсередини
    # Send-FinalReport (де жила попередня версія цього блоку) — Send-
    # FinalReport виконується ВСЕРЕДИНІ зовнішнього try, ДО catch і ДО
    # фінального обчислення $script:maintenanceRuntimeExitCode, тому подія
    # звідти бачила лише "поточний знімок" на момент виклику: якщо виняток
    # стався ПІСЛЯ Send-FinalReport (напр. Write-BRAVOTaskExecutionState),
    # Operations уже отримав SUCCESS/WARNING, хоча прогін щойно позначено
    # critical у зовнішньому catch; а якщо виняток стався РАНІШЕ (Cleanup/
    # Archive/AutoShutdown-намір), Send-FinalReport узагалі не встигав
    # виконатись — Operations не бачив події про цей прогін ВЗАГАЛІ (review
    # finding). Викликається рівно один раз, ПІСЛЯ закриття зовнішнього
    # try/catch і ПІСЛЯ обчислення фінального
    # $script:maintenanceRuntimeExitCode — той самий канонічний
    # Get-BRAVOMaintenanceResolvedExitCode/Get-BRAVOMaintenanceFinalStatus,
    # що вже керує процесним exit code, тож Operations завжди бачить ТОЙ
    # САМИЙ фінальний результат, що й оператор у "=== СТАТУС ===" нижче —
    # незалежно від NotificationMode/SlackMode (навмисно НЕ гейтиться тут:
    # той самий review finding, що для Send-FinalReport — dashboard не
    # повинен мовчки не побачити подію лише тому, що Slack/Discord
    # вимкнено чи в режимі errors_only на цьому сервері).
    param(
        [Parameter(Mandatory = $true)][int]$ExitCode,
        [Parameter(Mandatory = $true)][TimeSpan]$ElapsedTime
    )

    if ($null -eq $operationsReportingSettings) {
        return
    }

    try {
        # Severity — лише з канонічної таблиці, як в Archive (#479): відмова
        # обслуговування (40/41/43/60) — ERROR, CRITICAL лишається за подіями безпеки.
        $operationsSeverity = Get-BRAVOExitCodeSeverity -Code $ExitCode

        # $script:BRAVOMaintenanceStepLog — той самий журнал, що вже живить
        # фінальне Slack/Discord-повідомлення (New-BRAVOMaintenanceCompletedLines)
        # і консольний РЕЗУЛЬТАТ: реальні кроки (Trace/Очистка/Міграція/
        # Архівація/Автовимкнення тощо) з фактичним Status/Details, а не
        # єдиний узагальнений 'Maintenance'-рядок.
        $maintenanceStages = @($script:BRAVOMaintenanceStepLog | ForEach-Object {
            [ordered]@{
                name = [string]$_.Name
                status = [string]$_.Status
                details = if ([string]::IsNullOrWhiteSpace([string]$_.Details)) { $null } else { [string]$_.Details }
            }
        })
        Send-BRAVOOperationsEventSafely `
            -OperationsReportingSettings $operationsReportingSettings `
            -CredentialTargets $credentialSettings.Targets `
            -InstitutionCode ([string]$bravoSettings.InstitutionCode) `
            -Category 'maintenance' -Severity $operationsSeverity `
            -Component 'Maintenance' `
            -Message "Обслуговування завершено: $operationsSeverity" `
            -Details @{
                durationMs = [Math]::Round($ElapsedTime.TotalMilliseconds)
                exitCode = $ExitCode
                exitCodeName = [string](Get-BRAVOExitCodeName -Code $ExitCode)
                okCount = $script:BRAVOMaintenanceStepOkCount
                warnCount = $script:BRAVOMaintenanceStepWarnCount
                skippedCount = $script:BRAVOMaintenanceStepSkippedCount
                failCount = $script:BRAVOMaintenanceStepFailCount
                stages = $maintenanceStages
            }
    } catch {
        Write-Log -Message "Не вдалося відправити подію в Operations: $($_.Exception.Message)" -Level "WARNING"
    }
}

# ===== ОСНОВНИЙ КОД СКРИПТУ =====

# Перевірити права адміна. LocalSystem є допустимим контекстом для завдання
# Планувальника, навіть якщо роль Administrators не відобразилась через UAC API.
if (-not $isLocalSystem -and -not $currentPrincipal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Host "ЗАПУСТІТЬ СКРИПТ ВІД ІМЕНІ АДМІНІСТРАТОРА!" -ForegroundColor Red
    Complete-BRAVOMaintenanceEarlyExit -ExitCode 90 -Reason 'AdministratorRequired'
}

# Перевірка версії PowerShell. Для PowerShell 3.0 використовується сумісна
# реалізація SHA512 та доступні в цій версії системні командлети.
if ($PSVersionTable.PSVersion.Major -lt 3) {
    Write-Host "ПОМИЛКА: Необхідна версія PowerShell 3.0 або вище. Поточна версія: $($PSVersionTable.PSVersion)" -ForegroundColor Red
    Complete-BRAVOMaintenanceEarlyExit -ExitCode 90 -Reason 'PowerShellVersion'
}
if ($PSVersionTable.PSVersion.Major -lt 5) {
    Write-Host "УВАГА: PowerShell $($PSVersionTable.PSVersion) — увімкнено режим сумісності." -ForegroundColor Yellow
}

# Перевірка архітектури ОС
if (-not [Environment]::Is64BitOperatingSystem) {
    Write-Host "ПОМИЛКА: Скрипт працює тільки на 64-бітних системах" -ForegroundColor Red
    Complete-BRAVOMaintenanceEarlyExit -ExitCode 90 -Reason 'Unsupported32BitOS'
}

# Перевірка версії ОС. Environment.OSVersion без application manifest може
# повертати 6.2 навіть у новіших Windows, тому значення не використовується
# для вимоги Windows 8.1 / Server 2012 R2.
$osVersion = [System.Environment]::OSVersion.Version
if ($osVersion.Major -lt 6 -or ($osVersion.Major -eq 6 -and $osVersion.Minor -lt 1)) {
    Write-Host "ПОМИЛКА: Необхідна Windows 7/Windows Server 2008 R2 або новіша версія" -ForegroundColor Red
    Complete-BRAVOMaintenanceEarlyExit -ExitCode 90 -Reason 'UnsupportedWindowsVersion'
}
if ($osVersion.Major -eq 6 -and $osVersion.Minor -lt 3) {
    Write-Host "УВАГА: Windows версії $osVersion — увімкнено сумісний режим роботи." -ForegroundColor Yellow
}

# Автоматична перевірка наявності директорії BRAVO_WEB
$ApacheEnabled = $false
if ($BravoWebMaintenanceEnabled -and (Test-Path $BRAVO_WEB_DIR)) {
    $Apache = "$BRAVO_WEB_DIR\apache\bin\httpd.exe"
    
    # Перевірка наявності Apache та лог-директорій
    $ApacheExists = Test-Path $Apache
    $ApacheLogsExist = (Test-Path "$BRAVO_WEB_DIR\apache\logs") -and (Test-Path "$BRAVO_WEB_DIR\www\log")
    $ApacheEnabled = $ApacheExists -and $ApacheLogsExist
    if (-not $ApacheEnabled) {
        Write-Host "Apache не знайдено або відсутні лог-директорії - обробка логів вимкнена"
    }
}

# Робочі шляхи беруться зі спільної секції pathSettings у BRAVO.config,
# а не з імені каталогу скрипта. Раніше тут була жорстка вимога "каталог
# скрипта має називатись буквально ARCHIV" — той самий крихкий здогад,
# що вже прибрано з ArchiveRoot (pathSettings): він працював лише
# випадково, коли комплект справді розгорнутий у теці з таким іменем, і
# блокував Maintenance у будь-якому іншому розташуванні (наприклад,
# git-чекаут з іменем репозиторію) без жодної реальної причини —
# ArchiveRoot/LIMSRoot і так явно задані нижче.
# Ефективні корені обчислює BRAVO.config: EffectiveLIMSRoot (explicit/AUTO),
# SystemLogRoot (системні журнали), runtimeLogRoot (журнали скриптів),
# stateRoot (машинний стан). Maintenance їх лише споживає.
$ROOT_LIMS = [string]$effectiveLimsRoot
$SYSTEM_LOG_ROOT = [string]$systemLogRoot
if ([string]::IsNullOrWhiteSpace($ROOT_LIMS) -or
    [string]::IsNullOrWhiteSpace($SYSTEM_LOG_ROOT)) {
    Write-Host "ПОМИЛКА: У BRAVO.config не визначено EffectiveLIMSRoot або SystemLogRoot" -ForegroundColor Red
    Complete-BRAVOMaintenanceEarlyExit -ExitCode 30 -Reason 'EffectiveRootsUndefined'
}
# Похідні шляхи
# MODEL_PATH: джерело істини — Resolve-BRAVOInstallationDiscovery
# (bravoDiscoveryResult.MODEL_SOURCE, той самий, що вже читає Archive).
# Discovery сам деградує до "$ROOT_LIMS\Model", якщо bravo.ini недоступний
# — тому це не звужує сумісність, лише замінює локальний здогад на вже
# перевірене джерело: раніше LIMSRoot-відносний шлях завжди мав збігатися
# з реальним розташуванням MODEL випадково (лише коли LIMSRoot і справді
# вказує на корінь інсталяції), а на цій-таки машині вже не збігався.
$MODEL_PATH = if (-not [string]::IsNullOrWhiteSpace([string]$bravoDiscoveryResult.MODEL_SOURCE)) {
    [string]$bravoDiscoveryResult.MODEL_SOURCE
} else {
    "$ROOT_LIMS\Model"
}
# Повний шлях до файлу проєкту (значення MODEL= з bravo.ini як є) — саме
# те, що приймає bravocmd.exe. Без bravo.ini (Discovery не дав значення)
# лишається старий здогад "$ROOT_LIMS\MODEL\lims".
$MODEL_PROJECT_PATH = if (-not [string]::IsNullOrWhiteSpace([string]$bravoDiscoveryResult.MODEL_PROJECT_FILE)) {
    [string]$bravoDiscoveryResult.MODEL_PROJECT_FILE
} else {
    "$ROOT_LIMS\MODEL\lims"
}
# bravocmd.exe стоїть поруч із bravo.exe (BRAVO_ROOT), не обов'язково в
# LIMSRoot. Discovery НЕ деградує BRAVO_ROOT (без служби повертає $null з
# reason) — фолбек до LIMSRoot локальний, тут (той самий, що й раніше).
$BRAVOCMD_PATH = if (-not [string]::IsNullOrWhiteSpace([string]$bravoDiscoveryResult.BRAVO_ROOT)) {
    Join-Path ([string]$bravoDiscoveryResult.BRAVO_ROOT) "bravocmd.exe"
} else {
    "$ROOT_LIMS\bravocmd.exe"
}
# MODEL-контракт (тільки похідні значення, без hardcode назви проєкту):
#   MODEL_BASE_PATH == $MODEL_PROJECT_PATH (значення MODEL= з bravo.ini як є)
#   MODEL_DIRECTORY == $MODEL_PATH         (батьківський каталог MODEL_BASE_PATH)
# Обидва вже похідні від Discovery вище. MAIN_MODEL_FILE потрібен для
# post-repair валідації (hint для Compare-FileSizes нижче), MODEL_NAME —
# лише для діагностичного логу; bravocmd.exe як і раніше отримує
# $MODEL_PROJECT_PATH без жодних змін.
$MODEL_NAME = Split-Path -Path $MODEL_PROJECT_PATH -Leaf
$MAIN_MODEL_FILE = "$MODEL_PROJECT_PATH.md"
# Два різні корені (ТЗ RuntimeRoot/SystemLogRoot):
#   $LOG_DIR         — власні журнали Maintenance (BRAVO_MAINTENANCE_*.log,
#                      file_sizes_*.csv, restore_done_*.marker) — RuntimeRoot\LOGS.
#   $SYSTEM_LOG_ROOT — СИСТЕМНІ журнали BRAVO (Trace/exchangAPI/BravoWeb),
#                      кожен компонент у власній гілці.
# Їх навмисно не змішують: script-log retention і system-log retention —
# дві незалежні політики над двома різними каталогами.
$LOG_DIR = [string]$runtimeLogRoot
$TRACE_DIR = Join-Path $SYSTEM_LOG_ROOT "Trace"
$EXCHANGE_LOG_DIR = Join-Path $SYSTEM_LOG_ROOT "exchangAPI"
$BRAVOWEB_LOG_DIR = Join-Path $SYSTEM_LOG_ROOT "BravoWeb"
$APACHE_LOG_DIR = Join-Path $BRAVOWEB_LOG_DIR "Apache"
$BRAVOWEB_APP_LOG_DIR = Join-Path $BRAVOWEB_LOG_DIR "Application"
# Сам застосунок уже ротує свої журнали: у робочому каталозі одночасно
# лежать exchangAPI.log, exchangAPI_1.log, exchangAPI_2.log. Історично
# траплялися обидва шаблони імен, тому шукаємо за обома — з обов'язковою
# дедуплікацією за FullName усередині Get-BRAVOExchangeApiLogFiles: старий
# фільтр "exchangAPI_*.log" пропускав саме поточний файл (без номера), а
# сам по собі "exchangAPI*.log" не покриває історичних розгортань.
$EXCHANGAPI_LOG_FILTERS = @("exchangAPI_*.log", "exchangAPI*.log")
# Apache тримає в apache\logs не лише журнали: httpd.pid, *.lock і тимчасові
# файли — це службові файли, які httpd очікує знайти на місці після старту.
$APACHE_LOG_FILTER = "*.log"
$BRAVOWEB_APP_LOG_FILTER = "*.log"
# Каталог контрольних архівів MODEL (before/after реставрації) — той самий
# BackupRoot\MODEL, що й щоденні backup MODEL (archiveDirs.Model). Fallback
# лишається BackupRoot-відносним, а не ArchiveRoot-відносним.
$ARC_DIR = if ($archiveDirs -and
    -not [string]::IsNullOrWhiteSpace([string]$archiveDirs.Model)) {
    [string]$archiveDirs.Model
} else {
    Join-Path ([string]$backupRootPath) "MODEL"
}
# 7za.exe — runtime-залежність комплекту, тому джерело істини те саме, що й
# для Archive: $arcPath з BRAVO.config (RuntimeRoot\Tools). Раніше тут стояв
# власний Join-Path від ARCHIVE_ROOT — і на розгортанні, де архіви лежать не
# поруч зі скриптами, Maintenance шукав архіватор там, де його немає, тоді як
# Archive у тому самому запуску знаходив його правильно.
$ARC_PATH = if (-not [string]::IsNullOrWhiteSpace([string]$arcPath)) {
    [string]$arcPath
} else {
    Join-Path $bravoScriptDirectory "Tools\7za.exe"
}

if ($BravoWebMaintenanceEnabled -and $ApacheEnabled) {
    $APACHE_LOGS_DIR = "$BRAVO_WEB_DIR\apache\logs"
    $WWW_LOGS_DIR = "$BRAVO_WEB_DIR\www\log"
}

# Переконатися, що директорія логів існує
if (-not (Test-Path $LOG_DIR)) {
    try {
        New-Item -Path $LOG_DIR -ItemType Directory -Force | Out-Null
        Write-Host "Створено директорію для логів: $LOG_DIR" -ForegroundColor Green
    }
    catch {
        Write-Host "Не вдалося створити директорію для логів $LOG_DIR : $($_.Exception.Message)" -ForegroundColor Red
        Complete-BRAVOMaintenanceEarlyExit -ExitCode 90 -Reason 'LogDirectoryCreateFailed'
    }
}

# Ініціалізація дати
$currentDate = Get-Date
$NOW = $currentDate.ToString("yyyyMMdd_HHmm")
$maintenanceLogRunId = "{0}_PID{1}" -f $currentDate.ToString("yyyyMMdd_HHmmss"), $PID
$YYYY = $currentDate.Year.ToString("0000")
$MM = $currentDate.Month.ToString("00")
$DD = $currentDate.Day.ToString("00")

# Похідні параметри
$isRestoreDay = ($currentDate.DayOfWeek -eq $RestoreDayOfWeek)
$restoreTimeSpan = [TimeSpan]::Parse($RestoreTime)
$isAfterRestoreTime = ($currentDate.TimeOfDay -ge $restoreTimeSpan)

# Визначаємо MARKER_FILE до використання в shouldRestore
$MARKER_FILE = "$LOG_DIR\restore_done_$YYYY$MM$DD.marker"

$scheduledOccurrence = Get-BRAVORestoreScheduledOccurrence -Now $currentDate
$scheduledMarkerFile = Join-Path $LOG_DIR ('restore_done_{0}.marker' -f $scheduledOccurrence.ToString('yyyyMMdd'))
$taskExecutionState = Get-BRAVOTaskExecutionState
function Test-BRAVOTaskWasMissed {
    param([string]$TaskName, [string]$ScheduledTime)
    $expected = $currentDate.Date.Add([TimeSpan]::Parse($ScheduledTime))
    if ($expected -gt $currentDate) { $expected = $expected.AddDays(-1) }
    [datetime]$lastSuccess = [datetime]::MinValue
    $hasLastSuccess = $false
    if ($taskExecutionState.ContainsKey($TaskName)) {
        $hasLastSuccess = [datetime]::TryParse(
            [string]$taskExecutionState[$TaskName],
            [ref]$lastSuccess
        )
    }
    return (-not $hasLastSuccess -or $lastSuccess -lt $expected)
}
$missedMaintenanceTask = Test-BRAVOTaskWasMissed -TaskName 'Maintenance' -ScheduledTime ([string]$schedulerSettings.Maintenance.DailyAt)
$missedBackupTask = Test-BRAVOTaskWasMissed -TaskName 'Backup' -ScheduledTime ([string]$schedulerSettings.Backup.DailyAt)
$missedDailyWork = $missedMaintenanceTask -or $missedBackupTask
$restoreWindowOpen = Test-BRAVORestoreTimeWindow `
    -Now $currentDate `
    -WindowStart $parsedRestoreWindowStart `
    -WindowEnd $parsedRestoreWindowEnd
# Перевірка узгодженості конфігурації: якщо Maintenance.DailyAt НЕ
# потрапляє у вікно Restore.WindowStart/WindowEnd, нічний прогін
# Maintenance не підхопить $missedRestoreDue — а на 24/7-профілі
# (Restore.BootRestoreMode="None", 5.2.0) це ЄДИНИЙ автоматичний шлях
# пропущеної реставрації (daily-тригер Recovery о WindowStart прибрано).
# Попередження нижче ($maintenanceDailyAtInsideRestoreWindow) тому
# важливіше, ніж раніше: розсинхрон DailyAt і вікна на 24/7-сервері
# означає, що пропущений слот не виконається автоматично взагалі.
$maintenanceDailyAtSpan = [TimeSpan]::Zero
$maintenanceDailyAtInsideRestoreWindow = [TimeSpan]::TryParse([string]$schedulerSettings.Maintenance.DailyAt, [ref]$maintenanceDailyAtSpan) -and
    (Test-BRAVORestoreTimeWindow -Now $currentDate.Date.Add($maintenanceDailyAtSpan) -WindowStart $parsedRestoreWindowStart -WindowEnd $parsedRestoreWindowEnd)
# Вікном обмежені АВТОМАТИЧНІ шляхи 24/7-профілю. Єдиний свідомий виняток —
# boot-recovery профілю робочого часу (Restore.BootRestoreMode=
# "HoldServices", див. $bootRestoreIgnoresWindow нижче): там реставрація
# зранку одразу після вмикання сервера — задумана поведінка, і клієнтів у
# програмі ще немає, бо служби (Automatic Delayed Start) утримуються
# зупиненими до її завершення.
# Профіль сервера РОБОЧОГО ЧАСУ (Restore.BootRestoreMode="HoldServices"):
# Recovery-прогін, запущений boot-тригером, ігнорує вікно реставрації —
# служби (Automatic Delayed Start) ще не запущені, клієнтів у програмі
# немає, і іншої нагоди виконати пропущений слот такий сервер не матиме
# (його вимикають до нічного вікна). На 24/7-профілі ("None")
# -RunMissedRestoreOnly поводиться як раніше — вікно обов'язкове.
$bootRestoreIgnoresWindow = $RunMissedRestoreOnly -and
    ([string]$maintenanceSettings.Restore.BootRestoreMode -eq 'HoldServices')
$RestoreRollbackRetryLimit = Get-BRAVORestoreRollbackRetryLimit
# #476: рішення про реставрацію рахує Get-BRAVOMaintenanceRestoreDecisionSnapshot
# (restore state, маркери, тижнева квота, ліміт поспіль-відкотів, вікно).
# Цей знімок ДО lock визначає, чи прогін ВЗАГАЛІ планує реставрацію; після
# Enter-BRAVOMaintenanceOperationLock той самий розрахунок виконується ЗАНОВО
# ($postLockRestoreSnapshot) і може лише ЗАБОРОНИТИ реставрацію, якщо інший
# прогін виконав слот, поки цей очікував lock. Час (день/година/вікно/boot-профіль)
# заморожено з початку прогону.
#
# НЕ прив'язуємо до -RunMissedRestoreOnly: той прапорець позначає лише те,
# що цей конкретний прогін BRAVO_MAINTENANCE.ps1 стартував через
# Recovery-завдання (5.2.0: єдиний його тригер — boot, профіль робочого
# часу Restore.BootRestoreMode="HoldServices"). Автоматичних шляхів
# пропущеної реставрації два, за профілем: 24/7 — щонічний Maintenance
# (DailyAt у вікні реставрації); робочий час — boot-recovery одразу після
# старту сервера. $missedRestore сам по собі персистентний
# (BRAVO_RESTORE_STATE.json / маркер конкретного $scheduledOccurrence),
# тому перевірка на будь-якому з цих прогонів не створює дублювання.
$preLockRestoreSnapshot = Get-BRAVOMaintenanceRestoreDecisionSnapshot `
    -Purpose 'PreLock' `
    -ScheduledOccurrence $scheduledOccurrence `
    -ScheduledMarkerFile $scheduledMarkerFile `
    -TodayMarkerFile $MARKER_FILE `
    -IsRestoreDay ([bool]$isRestoreDay) `
    -IsAfterRestoreTime ([bool]$isAfterRestoreTime) `
    -RestoreWindowOpen ([bool]$restoreWindowOpen) `
    -BootRestoreIgnoresWindow ([bool]$bootRestoreIgnoresWindow) `
    -ForceRestore ([bool]$ForceRestore) `
    -BravoMaintenanceEnabled ([bool]$BravoMaintenanceEnabled) `
    -BravoServiceDisabled ([bool]$BravoServiceDisabledBySystem) `
    -Limit $RestoreRollbackRetryLimit
$restoreState = $preLockRestoreSnapshot.State
$restoreStateCorrupt = [bool]$preLockRestoreSnapshot.StateCorrupt
if ($restoreStateCorrupt) {
    Write-Log -Message "BRAVO_RESTORE_STATE.json пошкоджено або не читається ($($preLockRestoreSnapshot.StateError)); автоматична реставрація заблокована (fail-closed); ця перевірка файл не змінює (наступний запис стану спершу збереже копію .corrupt-<мітка>)." -Level "ERROR"
}
$scheduledSucceeded = [bool]$preLockRestoreSnapshot.ScheduledSucceeded
$missedRestore = -not $scheduledSucceeded
$missedRestoreDue = $missedRestore
$weeklyRestoreQuotaConsumed = [bool]$preLockRestoreSnapshot.WeeklyQuotaConsumed
$automaticRestoreDue = [bool]$preLockRestoreSnapshot.AutomaticRestoreDue
$restoreRetryDecision = $preLockRestoreSnapshot.RetryDecision
$automaticRestoreRetryBlocked = [bool]$preLockRestoreSnapshot.AutomaticRestoreRetryBlocked
$restoreSkippedByWindow = [bool]$preLockRestoreSnapshot.RestoreSkippedByWindow
$restoreSkippedByRetryBlock = [bool]$preLockRestoreSnapshot.RestoreSkippedByRetryBlock
$restoreRetryBlockedMessage = [string]$preLockRestoreSnapshot.RetryBlockedMessage
$restoreDecision = $preLockRestoreSnapshot.Decision
$shouldRestore = [bool]$restoreDecision.ShouldRestore
# true = -ForceRestore при службі BRAVO з типом запуску Disabled (#321).
# Компонент BRAVO лишається вимкненим для решти операцій (trace, .md,
# RangeId, retention, RangeId) — виконується лише реставрація моделі.
$restoreOnDisabledBravo = [bool]$restoreDecision.RestoreOnDisabledBravo
# #476: причина, з якої реставрацію скасовано ПІСЛЯ отримання lock (текст
# вето). Ініціалізується безумовно — Set-StrictMode не дозволяє читати
# невстановлену змінну в SKIPPED-деталях нижче.
$restoreVetoedAfterLockReason = $null
$restoreReason = if ($ForceRestore) { "Примусово" } elseif ($missedRestoreDue) { "Пропущений плановий слот $($scheduledOccurrence.ToString('yyyy-MM-dd HH:mm'))$(if ($bootRestoreIgnoresWindow -and -not $restoreWindowOpen) { ' (boot-recovery поза вікном, профіль робочого часу)' })" } else { "$RestoreDayName, після $RestoreTime" }
$CheckSize = -not $DisableSizeCheck
if ($RunMissedRestoreOnly -and $missedDailyWork) {
    # Recovery завжди завершується актуальним backup після maintenance.
    $script:EnableArchiveAfterMaintenance = $true
}

# Похідні файлові шляхи
$ARCH_NAME1 = "${ArchivePrefix}_before_$NOW.mdz"
$ARCH_NAME2 = "${ArchivePrefix}_after_$NOW.mdz"
# Явно $script: — Invoke-BRAVOMaintenanceOwnLogUpload перевіряє
# Get-Variable -Name LOG_FILE -Scope Script; некваліфіковане присвоєння
# всередині Invoke-BRAVOMaintenance створило б локальну змінну, і upload
# власного журналу мовчки перестав би працювати.
$script:LOG_FILE = "$LOG_DIR\BRAVO_MAINTENANCE_$maintenanceLogRunId.log"
$SIZES_FILE = "$LOG_DIR\file_sizes_before_$NOW.csv"
# Каталог-дата спільний для всіх компонентів: нумерація журналів рахується
# в межах конкретної дати, тому TraceSRV_1.out існує і сьогодні, і вчора —
# у різних каталогах, без жодного зв'язку між номерами.
$LOG_DATE_FOLDER = "$YYYY-$MM-$DD"
$TRACE_ARCHIV_DIR = Join-Path $TRACE_DIR $LOG_DATE_FOLDER
$APACHE_DAILY_LOG_DIR = Join-Path $APACHE_LOG_DIR $LOG_DATE_FOLDER
$BRAVOWEB_APP_DAILY_LOG_DIR = Join-Path $BRAVOWEB_APP_LOG_DIR $LOG_DATE_FOLDER
$freeSpaceExclusionsText = if ($FREE_SPACE_EXCLUDED_DRIVES.Count -gt 0) {
    $FREE_SPACE_EXCLUDED_DRIVES -join ", "
} else {
    "немає"
}

if ($RecoverServices) {  # #314 FR-3: лише відновлення впалих служб.
    exit (Invoke-BRAVOMaintenanceRecoverServicesProfile -ForceRestore:$ForceRestore -RunMissedRestoreOnly:$RunMissedRestoreOnly)
}
# ===== СТВОРЕННЯ НЕОБХІДНИХ ДИРЕКТОРІЙ =====
# ===== ПОЧАТОК ВИКОНАННЯ =====
$maintenanceConfiguredStepWidth = if ($null -ne $consoleSettings.StepWidth) {
    [int]$consoleSettings.StepWidth
} else {
    58
}
Initialize-BRAVOConsole -StepWidth $maintenanceConfiguredStepWidth
Initialize-BRAVOProgress `
    -Activity 'BRAVO MAINTENANCE' `
    -Enabled ([bool]$progressSettings.Enabled)

# Вимкнений у конфігурації блок не показуємо й не рахуємо — етап існує лише
# для того, що справді виконуватиметься (так само, як в Archive і Health).
#
$script:BRAVOMaintenanceCheckSizeStepEnabled = $BravoMaintenanceEnabled -and $CheckSize
# Реставрація показується лише тоді, коли вона справді виконуватиметься
# цього запуску: $shouldRestore уже враховує -ForceRestore, пропущений слот
# і збіг дня/часу з маркером. У решту днів рядка немає взагалі.
#
# Якщо реставрація запланована, але службу BRAVO не вдалося зупинити, етап
# усе одно друкується — як SKIPPED. Це не «не настав час», а заплановане
# й невиконане: рівно те, про що оператор мусить дізнатися.
$script:BRAVOMaintenanceRestoreStepEnabled = $shouldRestore
$script:BRAVOMaintenanceLogsStepEnabled = $BravoMaintenanceEnabled
$script:BRAVOMaintenanceArchiveStepEnabled = [bool]$script:EnableArchiveAfterMaintenance
# dev.14 (round 2): контроль діапазонів ID раніше не мав власного
# консольного кроку — Test-RangeIdUsage виконувалась мовчки для оператора
# (лише лог і Slack). Той самий "вимкнене — не рахується" принцип, що й
# решта опційних кроків вище.
$script:BRAVOMaintenanceRangeIdStepEnabled = $BravoMaintenanceEnabled -and $RangeIdMonitoringEnabled
# Міграція старої структури журналів — разова операція. Етап існує лише
# тоді, коли хоча б один legacy-каталог справді є на диску: на вже
# мігрованій інсталяції рядок "нічого не мігровано" щодня не потрібен.
$script:BRAVOMaintenanceLegacyMigrationPlan = @(
    Get-BRAVOLegacyLogMigrationPlan -ArchiveRoot (Split-Path -Path $SYSTEM_LOG_ROOT -Parent) -LogRoot $SYSTEM_LOG_ROOT |
        Where-Object {
            ($_.ComponentName -ne 'BravoWeb' -or $BravoWebLegacyDataEnabled) -and
                ($_.ComponentName -ne 'exchangAPI' -or $exchangAPILegacyDataEnabled) -and
                (Test-Path -LiteralPath $_.LegacyPath -PathType Container)
        }
)
$script:BRAVOMaintenanceMigrationStepEnabled = ($script:BRAVOMaintenanceLegacyMigrationPlan.Count -gt 0)
# dev.15: стабільний операційний цикл — РІВНО 8 кроків завжди рендеряться,
# номер кроку НІКОЛИ не пропускається (лише статус OK/WARN/FAIL/SKIPPED
# залежить від того, чи ввімкнена/потрібна дія цього прогону):
#   [1/8] Перевірка вільного місця
#   [2/8] Створення необхідних директорій
#   [3/8] Зупинка служб
#   [4/8] Реставрація моделі
#   [5/8] Перевірка розмірів .md
#   [6/8] Обробка trace і логів
#   [7/8] Відновлення стану служб
#   [8/8] Контроль діапазонів ID
# Раніше CheckSize/Restore/Logs/RangeId пропускали крок ЦІЛКОМ, коли
# вимкнені/не заплановані — номер зсувався, і на реальній інсталяції
# прогін міг "закінчитись" на [7/N] замість очікуваного останнього
# кроку. Total — буквальний літерал 8, НЕ вираз: Міграція старих
# журналів, Очистка старих даних і запуск BRAVO_ARCHIV — по-справжньому
# опційні операції поза цим затвердженим контрактом (detailed LOG,
# видимі в Плані операцій, але БЕЗ власного [N/8] і без виклику
# Write-BRAVOMaintenanceStep) — тому не додаються до Total.
Initialize-BRAVOMaintenanceSteps -Total 8
Write-BRAVOHeader `
    -Title ("BRAVO MAINTENANCE {0}" -f $global:ScriptVersion) `
    -Institution ([string]$bravoSettings.InstitutionName) `
    -InstitutionCode ([string]$bravoSettings.InstitutionCode) `
    -Mode (Get-BRAVOMaintenanceExecutionMode -UserSid $currentIdentity.User.Value) `
    -StartedAt $script:ScriptStartTime

# AutoShutdown=on вимикає сервер ПІСЛЯ успішного завершення — оператор має
# побачити це до того, як почнеться виконання, а не дізнатися постфактум
# із логу (docs/OPERATOR_CONSOLE_UX.md §5, "критичний інваріант": скрипт
# може змінювати систему).
if ($script:EnableAutoShutdown) {
    Write-Host ''
    Write-Host 'УВАГА:' -ForegroundColor Yellow
    Write-Host '  Після успішного завершення сервер буде вимкнено.' -ForegroundColor Yellow
}

# План операцій: те саме "plan-first" правило, що вже застосовано в Dry
# Run/Setup — оператор бачить, ЩО саме виконуватиметься, ще до першого
# кроку. Джерело значень — ті самі прапорці, що вже визначають нумерацію
# кроків нижче (Initialize-BRAVOMaintenanceSteps), тому план і фактичне
# виконання не можуть розійтися.
$maintenancePlanEntries = [ordered]@{
    'Міграція старих журналів'        = [bool]$script:BRAVOMaintenanceMigrationStepEnabled
    # dev.14 (round 3): два окремі operator decisions, не один bool.
    # "Відновлення пропущених операцій" — чи активний цього прогону
    # механізм відновлення пропущеної роботи ($RunMissedRestoreOnly і
    # справді щось пропущено, $missedDailyWork) — та сама умова, що вище
    # (рядок ~3957) вмикає EnableArchiveAfterMaintenance для recovery, і
    # нижче (~4151, ~4467) керує іншими recovery-гілками; це ширше, ніж
    # сама реставрація моделі. "Реставрація моделі" — чи фактично
    # виконається крок реставрації в ЦЬОМУ прогоні ($shouldRestore:
    # -ForceRestore АБО ця сама missed-recovery умова, АБО плановий
    # день/час) — саме те, що показує крок [N/TOTAL] нижче.
    'Відновлення пропущених операцій' = [bool]($RunMissedRestoreOnly -and $missedDailyWork)
    'Maintenance BRAVO'               = [bool]$BravoMaintenanceEnabled
    'Реставрація моделі'              = [bool]$script:BRAVOMaintenanceRestoreStepEnabled
    'Перевірка розмірів'              = [bool]$script:BRAVOMaintenanceCheckSizeStepEnabled
    # dev.16: очистка не має власного on/off прапорця — політика
    # оцінюється КОЖЕН прогін (немає гілки, яка пропускає весь блок
    # "===== ОЧИСТКА СТАРИХ ДАНИХ ====="), тому це не UI-only "ТАК", а
    # буквальне відображення того, що секція завжди виконується. ТАК тут
    # означає "перевірку буде проведено", а не "щось буде видалено" —
    # порожній результат (немає застарілих даних) рендериться SKIPPED
    # на самій операції нижче, план про це не сигналить окремо.
    'Очистка старих даних/логів'      = $true
    'Архівація після maintenance'     = [bool]$script:BRAVOMaintenanceArchiveStepEnabled
    'Автоматичне вимкнення сервера'   = [bool]$script:EnableAutoShutdown
}
$maintenancePlanLabelWidth = (
    $maintenancePlanEntries.Keys | ForEach-Object { $_.Length } | Measure-Object -Maximum
).Maximum + 3
Write-Host ''
Write-Host 'План операцій:'
Write-Host ''
foreach ($planEntry in $maintenancePlanEntries.GetEnumerator()) {
    $planLabel = ("{0}:" -f $planEntry.Key).PadRight($maintenancePlanLabelWidth)
    $planValue = if ($planEntry.Value) { 'ТАК' } else { 'НІ' }
    Write-Host ("  {0}{1}" -f $planLabel, $planValue)
}
Write-Host ''
# dev.15: '='-роздільник (Write-BRAVOHeaderSeparator), не '-'
# (Write-BRAVOSeparator) — План операцій є продовженням того самого
# титульного блоку, що відкрив Write-BRAVOHeader вище, а не окремим
# блоком РЕЗУЛЬТАТ.
Write-BRAVOHeaderSeparator

Write-Log -Message "==="
Write-Log -Message "=== СИСТЕМА ОБСЛУГОВУВАННЯ BRAVOSOFT ЗАПУЩЕНА ==="
Write-Log -Message "=== УСТАНОВА: $($script:ObjectName) ==="
Write-Log -Message "==="
Write-Log -Message "Коренева директорія: $ROOT_LIMS" -NoTimestamp
Write-Log -Message "Конфігурація: $ConfigPath" -NoTimestamp
Write-Log -Message "Сумісність: Windows $($BRAVOCompatibility.WindowsVersion); PowerShell $($BRAVOCompatibility.PowerShellVersion); WMI=$($BRAVOCompatibility.WmiProvider); Hash=$($BRAVOCompatibility.FileHashProvider); Files=$($BRAVOCompatibility.ChildItemProvider)" -NoTimestamp
if ($BRAVOPowerShellUpdate.IsUpdateRecommended) {
    Write-Log -Message $BRAVOPowerShellUpdate.Message -Level "WARNING" -Environmental
}
$configurationMetadata = Get-Variable -Name BravoConfigurationMetadata -ValueOnly -ErrorAction SilentlyContinue
if ($null -ne $configurationMetadata -and $null -ne $configurationMetadata.PSObject.Properties['LegacyConfigIgnoredWarning'] -and
    $configurationMetadata.LegacyConfigIgnoredWarning) {
    Write-Log -Message $configurationMetadata.LegacyConfigIgnoredWarning -Level "WARNING" -Environmental
}
$script:BRAVOOSSupportTier = Get-BRAVOOSSupportTier
Write-Log -Message "Підтримка ОС: $($script:BRAVOOSSupportTier.Tier) — Windows $($script:BRAVOOSSupportTier.OperatingSystem) ($($script:BRAVOOSSupportTier.OperatingSystemVersion), build $($script:BRAVOOSSupportTier.Build)); PowerShell $($script:BRAVOOSSupportTier.PowerShellVersion); .NET release $($script:BRAVOOSSupportTier.DotNetRelease)" -NoTimestamp
if ($script:BRAVOOSSupportTier.Tier -eq "LegacyBestEffort") {
    # Рівень INFO навмисно: legacy-tier — environmental-метрика, а не
    # результат обслуговування. WARNING тут інкрементував лічильник
    # попереджень, і КОЖЕН успішний прогін на Server 2012 R2/2016
    # завершувався кодом 10 (SuccessWithWarnings), а звіт ішов у канал
    # ALERTS замість GENERAL — хоча на maintenance рівень ОС не впливає.
    # Постійне нагадування про legacy-ОС — відповідальність BRAVO_HEALTH
    # (там воно лишається WARNING), той самий принцип, що вже застосовано
    # до віку Windows-оновлень (health-метрика, а не умова запуску — див.
    # BRAVO_TASKS_INSTALL.ps1).
    Write-Log -Message $script:BRAVOOSSupportTier.Message -Level "INFO"
} elseif ($script:BRAVOOSSupportTier.Tier -eq "Unsupported") {
    if ($env:BRAVO_ALLOW_UNSUPPORTED_OS -eq "1") {
        Write-Log -Message "$($script:BRAVOOSSupportTier.Message) Продовжено через BRAVO_ALLOW_UNSUPPORTED_OS=1." -Level "WARNING"
    } else {
        Write-Log -Message $script:BRAVOOSSupportTier.Message -Level "ERROR"
        Complete-BRAVOMaintenanceEarlyExit -ExitCode (Resolve-BRAVOExitCode -InvalidConfiguration) -Reason 'UnsupportedOperatingSystem'
    }
}
$script:BRAVOToolIntegrity = Get-BRAVOToolIntegrityRecommendation `
    -ToolPaths @($arcPath, $winSCPPath, $winSCPAssemblyPath) `
    -ManifestPath (Join-Path $toolsPath "TOOLS_INTEGRITY.json")
if ($script:BRAVOToolIntegrity.HasIntegrityIssue) {
    Write-Log -Message $script:BRAVOToolIntegrity.Message -Level "WARNING"
}

# Еталонний version-controlled маніфест: на відміну від TOFU-лінії вище,
# здатний заблокувати запуск. Maintenance викликає архіватор і WinSCP,
# тому підмінений інструмент так само отримав би права SYSTEM.
$script:BRAVOToolManifestMode = 'Enforce'
$script:BRAVOToolManifestPath = Join-Path $toolsPath "TOOLS_MANIFEST.json"
if ($toolIntegritySettings -is [System.Collections.IDictionary]) {
    if (-not [string]::IsNullOrWhiteSpace([string]$toolIntegritySettings.Mode)) {
        $script:BRAVOToolManifestMode = [string]$toolIntegritySettings.Mode
    }
    if (-not [string]::IsNullOrWhiteSpace([string]$toolIntegritySettings.ManifestPath)) {
        $script:BRAVOToolManifestPath = [string]$toolIntegritySettings.ManifestPath
    }
}
if ($script:BRAVOToolManifestMode -ne 'Enforce') {
    Write-Log -Message (
        "УВАГА: перевірку цілісності інструментів послаблено в конфігурації " +
        "(toolIntegritySettings.Mode = $($script:BRAVOToolManifestMode)). Підміна 7za/WinSCP НЕ заблокує запуск."
    ) -Level "WARNING"
}
$script:BRAVOToolManifest = Test-BRAVOToolManifestIntegrity `
    -ToolsDirectory $toolsPath `
    -ManifestPath $script:BRAVOToolManifestPath `
    -Mode $script:BRAVOToolManifestMode
if (-not $script:BRAVOToolManifest.IsValid) {
    $manifestLevel = if ($script:BRAVOToolManifest.ShouldBlock) { "ERROR" } else { "WARNING" }
    Write-Log -Message $script:BRAVOToolManifest.Message -Level $manifestLevel
    if ($script:BRAVOToolManifest.ShouldBlock) {
        # #299 (рішення власника): підмінений 7za/WinSCP — CRITICAL одразу,
        # а не лише рядок ERROR у лозі.
        Send-SlackAlert -Message "Обслуговування заблоковано перевіркою цілісності інструментів: $($script:BRAVOToolManifest.Message)" -IsCritical
        Send-BRAVOMaintenanceEarlyExitAlerts -Reason "перевірка цілісності інструментів"
        Write-BRAVOMaintenanceEarlyExitStatus -ExitCode (Resolve-BRAVOExitCode -ToolIntegrityViolation) -Reason 'ToolIntegrityViolation'
        exit (Resolve-BRAVOExitCode -ToolIntegrityViolation)
    }
} elseif (-not [string]::IsNullOrWhiteSpace([string]$script:BRAVOToolManifest.Message)) {
    Write-Log -Message $script:BRAVOToolManifest.Message -Level "WARNING"
}
Write-Log -Message "Перевірка вільного місця: усі локальні диски; виключення: $freeSpaceExclusionsText" -NoTimestamp
if ($BravoMaintenanceEnabled -and $RangeIdMonitoringEnabled) {
    # Формулювання називає поріг контролю, а не поточний стан: старий текст
    # "понад N% у <файл>" читався так, ніби використання ВЖЕ перевищило поріг.
    Write-Log -Message "Контроль діапазонів ID: УВІМКНЕНО; поріг >$($RangeIdThresholdPercent)%; файл: $RangeIdLogPath" -NoTimestamp
}
Write-Log -Message "Дата: $($currentDate.ToString('yyyy-MM-dd'))" -NoTimestamp
Write-Log -Message "Час: $($currentDate.ToString('HH:mm:ss'))" -NoTimestamp
# $missedDailyWork (пропущений денний Backup/Maintenance) — не єдина причина
# продовжувати: якщо пропущено САМЕ реставрацію ($missedRestoreDue) і вона
# зараз здійсненна (вікно відкрите АБО boot-recovery профілю робочого часу,
# який вікно ігнорує), Recovery має дійти до звичайного кроку реставрації
# нижче, а не вийти без дій. Інакше — компактний no-op-вихід. Гілка
# «поза вікном» тепер можлива лише при РУЧНОМУ -RunMissedRestoreOnly на
# 24/7-профілі: Scheduler-Repetition 15-хвилинних повторів прибрано у
# 5.2.0, тому жодного «повторна спроба за N хв» тут більше немає.
# #438 (P2-1): заблокована лімітом реставрація не "дійсна зараз" — інакше
# boot-прогін HoldServices щоранку зупиняв/запускав служби заради
# реставрації, яка не виконається. -ForceRestore ліміт не обмежує.
# Те саме з тижневою квотою: слот, покритий примусовою реставрацією, не
# виконується, тож зупиняти заради нього служби не можна.
$missedRestoreActionableNow = $missedRestoreDue -and (-not $automaticRestoreRetryBlocked -or $ForceRestore) -and ($restoreWindowOpen -or $bootRestoreIgnoresWindow) -and (-not $weeklyRestoreQuotaConsumed -or $ForceRestore)
if ($RunMissedRestoreOnly -and -not $missedDailyWork -and -not $missedRestoreActionableNow) {
    if ($restoreSkippedByRetryBlock) {
        # #438 (P2-4): заблокована ніч НЕ мовчазна — WARNING у журналі й
        # критичний алерт тим самим хелпером, що й ніч ескалації.
        Write-Log -Message "Recovery: $restoreRetryBlockedMessage" -Level 'WARNING'
        Send-SlackAlert -Message $restoreRetryBlockedMessage -IsCritical
    } elseif ($missedRestoreDue -and $weeklyRestoreQuotaConsumed) {
        Write-Log -Message "Recovery: реставрацію цього тижня вже виконано примусово; завершення без дій" -Level 'INFO'
    } elseif ($missedRestoreDue) {
        Write-Log -Message "Recovery: пропущена реставрація поза вікном $RestoreWindowStart-$RestoreWindowEnd; вона виконається у вікні (плановим Maintenance) або запустіть -ForceRestore свідомо" -Level 'INFO'
    } else {
        Write-Log -Message "Recovery: пропущених Backup/Maintenance не знайдено; завершення без дій" -Level 'INFO'
    }
    # dev.16: раніше тут був голий "exit 0" без жодного підсумку —
    # оператор бачив заголовок і План операцій (вище), а потім одразу
    # "Натисніть будь-яку клавішу..." від зовнішнього finally, без
    # жодного результату. [1/8]...[8/8] свідомо НЕ запускаються: реальних
    # операцій цього прогону немає, фальшиві numbered steps ввели б в
    # оману (не основний 8-step run, окремий compact no-op summary).
    # Зовнішній try/finally (рядок ~55) все одно охоплює цей exit —
    # Wait-BRAVOManualExit спрацьовує так само, як і завжди.
    Complete-BRAVOProgress
    # #438 (P3-1): заблокована лімітом ніч — НЕ чистий успіх (WARNING у
    # журналі + критичний алерт вище), тож підсумок жовтий, а код завершення
    # 10 (SuccessWithWarnings, наявний код) — це й обіцяє OPERATIONS.md.
    # Прогін без блокування лишається чистим успіхом: код 0.
    $recoveryNoWorkExitCode = $(if ($restoreSkippedByRetryBlock) { 10 } else { 0 })
    $recoveryNoWorkStatus = Get-BRAVOMaintenanceFinalStatus -ExitCode $recoveryNoWorkExitCode
    Write-BRAVOFinalSummaryHeader `
        -Title 'BRAVO MAINTENANCE' `
        -Status $recoveryNoWorkStatus.Text `
        -StatusColor $recoveryNoWorkStatus.Color
    Write-BRAVOResultField -Label 'Статус' -Value $recoveryNoWorkStatus.Text -Color $recoveryNoWorkStatus.Color
    Write-BRAVOResultField -Label 'Код завершення' -Value ("{0} — {1}" -f $recoveryNoWorkExitCode, (Get-BRAVOExitCodeName -Code $recoveryNoWorkExitCode))
    Write-BRAVOResultField -Label 'Результат' -Value $(if ($restoreSkippedByRetryBlock) { 'Автоматичну реставрацію заблоковано — потрібна дія оператора (див. журнал)' } else { 'Пропущених операцій не знайдено' })
    Write-BRAVOFinalSummaryFooter -LogFile $LOG_FILE
    # Код 0 статус не змінює: прогін нічого не робив, і «OK» приховав би
    # результат останнього справжнього обслуговування (#598).
    if ($recoveryNoWorkExitCode -ne 0) {
        Write-BRAVOMaintenanceEarlyExitStatus -ExitCode $recoveryNoWorkExitCode -Reason 'RestoreRetryBlocked'
    }
    exit $recoveryNoWorkExitCode
}
Write-Log -Message "Повідомлення: $NotificationProviderDisplayName; режим $(switch ($script:SlackMode) {'none' {'ВИМКНЕНО'} 'errors_only' {'ЛИШЕ ПОМИЛКИ'} 'all' {'УСІ ПОВІДОМЛЕННЯ'}})" -NoTimestamp

# Показуємо статус автоматичного вимкнення тільки якщо воно УВІМКНЕНО
if ($script:EnableAutoShutdown) {
    Write-Log -Message "Автоматичне вимкнення: УВІМКНЕНО" -NoTimestamp
}

# Відображаємо стан компонента й результат автоматичного визначення служби Apache.
if (-not $BravoWebComponentEnabled) {
    Write-Log -Message "Компонент BRAVO Web: ВИМКНЕНО в конфiгурацiї" -NoTimestamp
} elseif ($BravoWebServiceDisabledBySystem) {
    Write-Log -Message "Компонент BRAVO Web: ВИМКНЕНО (служба $BravoWebServiceName має тип запуску Disabled)" -NoTimestamp
} elseif ($ApacheServiceExists) {
    Write-Log -Message "Служба BRAVO Web: $BravoWebServiceDisplayName [$BravoWebServiceName]" -NoTimestamp
    if ($bravoWebComponentPlan.WarnDuplicateService) {
        Write-Log -Message "Знайдено $BravoWebServiceMatchCount служб для одного httpd.exe; обрано службу [$BravoWebServiceName] зі станом $($ApacheService.Status)" -Level "WARNING"
    }
    Write-Log -Message "Обробка веб-логів: $(if ($ApacheEnabled) {'Увімкнена'} else {'Вимкнена'})" -NoTimestamp
}

if (-not $BravoMaintenanceEnabled -and $restoreOnDisabledBravo) {
    # #321: компонент BRAVO вимкнено (Disabled), але оператор передав
    # -ForceRestore — заголовок усе одно показує, що реставрація буде
    # виконана. Решта рядків блоку (розміри, умови вікна) стосується
    # звичайного плану й тут не потрібна.
    Write-Log -Message "Реставрація моделі: АКТИВОВАНА ($restoreReason)" -NoTimestamp
    Write-Log -Message "Служба $BravoServiceName має тип запуску Disabled: реставрацію буде виконано без керування службою (тип запуску не змінюється, службу не запускаємо)" -Level "INFO"
}
if ($BravoMaintenanceEnabled) {
    if ($isRestoreDay -and $isAfterRestoreTime -and (Test-Path $MARKER_FILE)) {
        Write-Log -Message "РЕСТАВРАЦІЯ СЬОГОДНІ ВЖЕ ВИКОНУВАЛАСЬ (знайдено маркер $([System.IO.Path]::GetFileName($MARKER_FILE)))" -Level "INFO"
    }

    Write-Log -Message "Реставрація моделі: $(if ($shouldRestore) {"АКТИВОВАНА ($restoreReason)"} else {"ВИМКНЕНА"})" -NoTimestamp
    Write-Log -Message "Перевірка розмірів файлів: $(if ($CheckSize) {'УВІМКНЕНО'} else {'ВИМКНЕНО'})" -NoTimestamp
    Write-Log -Message "Умови: заданий день=$isRestoreDay, після $RestoreTime=$isAfterRestoreTime; вікно $RestoreWindowStart-$RestoreWindowEnd=$restoreWindowOpen" -NoTimestamp
    # Пропуск за тижневою квотою — не тиха відмова: без цього рядка оператор
    # бачив би лише "ВИМКНЕНА" в плановий день і не мав би причини.
    # INFO, не WARNING: це штатне планове рішення, а не аномалія (той самий
    # принцип, що для -ForceRestore поза вікном нижче).
    if ($weeklyRestoreQuotaConsumed) {
        Write-Log -Message (
            "Планову реставрацію слоту $($scheduledOccurrence.ToString('yyyy-MM-dd HH:mm')) пропущено: " +
            "цього тижня вже виконано примусову реставрацію. Автоматична реставрація виконується " +
            "не частіше разу на тиждень; -ForceRestore обмежень не має."
        ) -Level "INFO"
    }
    # Пропуск через вікно — не тиха відмова: без цього рядка оператор бачив
    # би лише "ВИМКНЕНА" й не мав би причини.
    #
    # INFO, не WARNING (5.2.1; рішення власника після реального прогону
    # ЛАБОРАТОРІЯ-12 2026-08-26 16:42): ручний денний прогін Maintenance
    # поза вікном 21:00-03:00 — штатна ситуація, а не аномалія: пропущений
    # слот НЕ втрачається (його підхоплює нічний Maintenance у вікні на
    # 24/7-профілі або boot-Recovery на профілі робочого часу). WARNING тут
    # інкрементував BRAVOWarningCount -> severity WARNING -> exit 10 -> алерт
    # «ПОТРІБНА ДІЯ» при повністю зеленому списку етапів. Розсинхрон
    # конфігурації, за якого слот справді НЕ виконався б автоматично,
    # покриває окреме попередження $maintenanceDailyAtInsideRestoreWindow
    # нижче. Текст лишається в лозі повністю — змінюється лише рівень.
    if ($restoreSkippedByWindow) {
        Write-Log -Message (
            "Реставрацію пропущено: поточний час $($currentDate.ToString('HH:mm')) поза дозволеним вікном " +
            "$RestoreWindowStart-$RestoreWindowEnd. Слот буде підхоплено автоматично у вікні; " +
            "для позапланового запуску зараз використайте -ForceRestore."
        ) -Level "INFO"
    }
    # #438: WARNING, не INFO — на відміну від $restoreSkippedByWindow вище,
    # це НЕ штатна відкладена ситуація: автоматичні повтори зупинено, і
    # слот сам по собі не виконається — блок знімає лише оператор
    # (-ForceRestore або обнулення RollbackRetryCount). Тому кожна
    # заблокована ніч — ще й критичний алерт (P2-4), а не лише рядок у
    # журналі з exit 10.
    if ($restoreSkippedByRetryBlock) {
        Write-Log -Message "Реставрацію пропущено. $restoreRetryBlockedMessage" -Level "WARNING"
        Send-SlackAlert -Message $restoreRetryBlockedMessage -IsCritical
    }
    if ($ForceRestore -and -not $restoreWindowOpen) {
        # INFO, не WARNING: це констатація СВІДОМОЇ дії оператора (він сам
        # передав -ForceRestore), а не аномалія. Будь-який WARNING інкрементує
        # $script:BRAVOWarningCount (Write-Log вище), а той піднімає severity
        # сповіщення й дає exit 10 (SuccessWithWarnings) — реальний HOST-11
        # прогін 20:29 показав оператору жовте "ПОТРІБНА ДІЯ: перевірити
        # журнал" при повністю зеленому списку етапів, без жодної підказки,
        # що саме не так. Текст лишається в лозі повністю — змінюється лише
        # рівень, тобто участь у severity/exit-коді.
        #
        # (5.2.1) Сусідня гілка $restoreSkippedByWindow тепер теж INFO — той
        # самий клас хибного «ПОТРІБНА ДІЯ», підтверджений реальним денним
        # прогоном ЛАБОРАТОРІЯ-12; обґрунтування в коментарі тієї гілки.
        Write-Log -Message (
            "Примусова реставрація поза дозволеним вікном $RestoreWindowStart-$RestoreWindowEnd " +
            "(поточний час $($currentDate.ToString('HH:mm'))): служби BRAVO будуть зупинені."
        ) -Level "INFO"
    }
    if (-not $maintenanceDailyAtInsideRestoreWindow) {
        # Recovery-завдання має лише boot-тригер і лише на профілі робочого часу
        # (Restore.BootRestoreMode="HoldServices"); на 24/7-профілі за такого
        # розсинхрону пропущену реставрацію не підхоплює ніщо.
        Write-Log -Message (
            "Maintenance.DailyAt ($($schedulerSettings.Maintenance.DailyAt)) поза вікном Restore " +
            "$RestoreWindowStart-${RestoreWindowEnd}: підхоплення пропущеної реставрації цим нічним " +
            "прогоном недоступне. Автоматично її виконає лише boot-recovery після запуску сервера " +
            "(Restore.BootRestoreMode=HoldServices); інакше перенесіть Maintenance.DailyAt у вікно Restore " +
            "або запустіть -ForceRestore."
        ) -Level "INFO"
    }
}
# ===== ВИЯВЛЕННЯ ДЖЕРЕЛ ЖУРНАЛІВ =====
# Виконується ДО зупинки служб і до будь-якого переміщення: коли служби вже
# зупинені, з'ясовувати "а звідки взагалі брати trace" пізно — кожна секунда
# тут це простій BRAVO. Мовчазного пропуску немає: журнал показує і джерело,
# і призначення для кожного з чотирьох компонентів, навіть якщо джерела
# зараз немає.
Write-Log -Message "==="
Write-Log -Message "=== ДЖЕРЕЛА ЖУРНАЛІВ ==="

$traceConfiguration = $null
if ($BravoMaintenanceEnabled) {
    $traceConfiguration = Get-BRAVOTraceConfiguration `
        -DiscoveryResult $bravoDiscoveryResult `
        -TraceRootDirectory $TRACE_DIR `
        -DateFolderName $LOG_DATE_FOLDER
    $bravoIniDisplayPath = if ([string]::IsNullOrWhiteSpace($traceConfiguration.IniPath)) {
        "не знайдено"
    } else {
        $traceConfiguration.IniPath
    }
    Write-Log -Message "BRAVO INI: $bravoIniDisplayPath" -Level "INFO"
    Write-Log -Message "Каталог інсталяції BRAVO: $(if ([string]::IsNullOrWhiteSpace($traceConfiguration.InstallationDirectory)) { 'не визначено' } else { $traceConfiguration.InstallationDirectory })" -Level "INFO"
    if ($traceConfiguration.IsValid) {
        Write-Log -Message "BRAVO Trace [Debug]/FILE: $($traceConfiguration.TracePath)" -Level "INFO"
        Write-Log -Message "BRAVO Trace призначення: $($traceConfiguration.DestinationDirectory)" -Level "INFO"
        if ([bool]$traceConfiguration.IsOutsideInstallation) {
            Write-Log -Message "BRAVO Trace розташований поза каталогом інсталяції BRAVO ($($traceConfiguration.InstallationDirectory)): $($traceConfiguration.TracePath)" -Level "WARNING"
        }
    } else {
        # ТЗ §22: неможливість визначити trace — саме конфігураційна
        # помилка, а не інформаційне повідомлення. Обслуговування далі
        # виконується (реставрація важливіша за ротацію), але запуск
        # завершиться ненульовим кодом, а причина названа поіменно.
        $traceConfigurationError = (
            "Не вдалося визначити журнал BRAVO Trace: файл конфігурації bravo.ini, " +
            "секція [Debug], ключ FILE. Причина: $($traceConfiguration.Reason)"
        )
        Write-Log -Message "ПОМИЛКА: $traceConfigurationError" -Level "ERROR"
        Send-SlackAlert -Message $traceConfigurationError -IsCritical
        $script:criticalErrorOccurred = $true
    }
}

# Trace-модель: усі *.out з кореня інсталяції bravo.exe за прохід
# (Get-BRAVOInstallationTraceOutSources вище) + SRV з bravo.ini і явний
# BISSourcePath, якщо вони поза коренем. Порожній/'off' BISSourcePath —
# нічого додаткового (корінь покривається скануванням; rooted-валідність
# явного шляху гарантована конфіг-лоадером). Ротовані .out усіх джерел
# ідуть ПЛОСКО у Trace\ (timestamp-імена), каталоги-дати лишаються
# тільки за legacy-ланцюгом.
$traceOutSources = @()
if ($BravoMaintenanceEnabled) {
    $traceSrvPathForEnumeration = if ($null -ne $traceConfiguration -and $traceConfiguration.IsValid) {
        [string]$traceConfiguration.TracePath
    } else { '' }
    $traceOutEnumeration = Get-BRAVOInstallationTraceOutSources `
        -InstallationRoot ([string]$bravoDiscoveryResult.BRAVO_ROOT) `
        -LimsRoot $ROOT_LIMS `
        -SrvTracePath $traceSrvPathForEnumeration `
        -ExplicitBisPath ([string]$MaintenanceConfig.Trace.BISSourcePath)
    $traceOutSources = @($traceOutEnumeration.Sources)
    if ([string]::IsNullOrWhiteSpace([string]$traceOutEnumeration.ScanRoot)) {
        Write-Log -Message "BRAVO Trace *.out: $($traceOutEnumeration.ScanRootReason)" -Level "WARNING"
    } else {
        Write-Log -Message "BRAVO Trace *.out: скан $($traceOutEnumeration.ScanRoot) ($($traceOutEnumeration.ScanRootReason)) — джерел: $(@($traceOutSources).Count)" -Level "INFO"
        foreach ($traceOutSource in $traceOutSources) {
            Write-Log -Message "BRAVO Trace джерело: $($traceOutSource.Path)" -Level "INFO"
        }
    }
    Write-Log -Message "BRAVO Trace призначення ротації: $TRACE_DIR" -Level "INFO"
}

$exchangeApiRuntime = $null
if ($exchangAPIServiceEnabled) {
    $exchangeApiRuntime = Resolve-BRAVOExchangeApiRuntimeDirectory `
        -ServiceName $ExchangAPIServiceName `
        -FallbackDirectory $ROOT_LIMS
    Write-Log -Message "exchangAPI робочий каталог: $($exchangeApiRuntime.Directory) ($($exchangeApiRuntime.Reason))" -Level "INFO"
    Write-Log -Message "exchangAPI шаблони джерела: $($EXCHANGAPI_LOG_FILTERS -join '; ')" -Level "INFO"
    Write-Log -Message "exchangAPI призначення: $EXCHANGE_LOG_DIR (оригінальні імена; добовий exchangAPI_YYYYMMDD.mdz -> SFTP $exchangeApiSftpRemoteDirectory)" -Level "INFO"
}

if ($BravoWebMaintenanceEnabled -and $ApacheEnabled) {
    Write-Log -Message "Apache джерело: $APACHE_LOGS_DIR (фільтр: $APACHE_LOG_FILTER, без рекурсії)" -Level "INFO"
    Write-Log -Message "Apache призначення: $APACHE_DAILY_LOG_DIR" -Level "INFO"
    Write-Log -Message "BravoWeb корінь журналів: $WWW_LOGS_DIR (фільтр: $BRAVOWEB_APP_LOG_FILTER)" -Level "INFO"
    Write-Log -Message "BravoWeb рекурсивний обхід: увімкнено (відносна структура каталогів зберігається)" -Level "INFO"
    Write-Log -Message "BravoWeb призначення: $BRAVOWEB_APP_DAILY_LOG_DIR" -Level "INFO"
}

Write-Log -Message "==="
Write-Log -Message "=== ПЕРЕВІРКА ВІЛЬНОГО МІСЦЯ ==="
Write-BRAVOProgressPhase -Phase 'Перевірка вільного місця' -PercentComplete 5
# #175: зріз лічильників ПЕРЕД preflight — той самий патерн, що в усіх
# інших кроків (Зупинка служб, Перевірка розмірів .md тощо). Без нього
# крок нижче штампувався 'OK' навіть тоді, коли класифікатор місця
# видав non-blocking WARNING: Invoke-BRAVOMaintenanceDiskSpaceCheck
# повертає $true і для успіху, і для попередження, а самі попередження
# він пише через Write-Log -Level WARNING, тобто вони інкрементують
# $script:BRAVOWarningCount -> exit 10. Підсумок при цьому читав
# $script:BRAVOMaintenanceStepWarnCount, куди цей крок нічого не додавав,
# і оператор бачив "Попереджень: 0" поряд з "Код завершення: 10".
$spaceCheckCriticalBefore = $script:criticalErrorOccurred
$spaceCheckWarningsBefore = $script:BRAVOWarningCount
$spaceCheckErrorsBefore = $script:BRAVOErrorLogCount
$script:BRAVOMaintenanceDiskSpaceDetails = ''
$spaceCheckResult = Invoke-BRAVOMaintenanceDiskSpaceCheck -ROOT_LIMS $ROOT_LIMS -ExcludedDrives $FREE_SPACE_EXCLUDED_DRIVES

# Перевірка критичних помилок після перевірки місця
if (-not $spaceCheckResult) {
    Write-BRAVOMaintenanceStep -Name 'Перевірка вільного місця' -Status 'FAIL' -Details $script:BRAVOMaintenanceDiskSpaceDetails
    Write-Log -Message "Критична помилка перевірки місця. Завершення скрипта." -Level "ERROR"
    $diskPreflightExitCode = Get-BRAVOMaintenanceResolvedExitCode
    $script:maintenanceRuntimeExitCode = $diskPreflightExitCode
    # #175: той самий звід, що у фінальному блоці. Ранній вихід оминає
    # його, тому виклик потрібен і тут — інакше прогін, який спершу видав
    # попередження, а потім упав на місці, показував би "Попереджень: 0".
    [void](Add-BRAVOMaintenanceUnattributedWarningOutcome)
    # Ранній вихід оминає фінальний блок — machine-readable статус (P2.1)
    # пишеться й тут, fail-soft (див. коментар у фінальному блоці).
    try {
        Write-BRAVOOperationStatus `
            -StateRoot $stateRoot `
            -Operation Maintenance `
            -ExitCode $diskPreflightExitCode `
            -ExitCodeName (Get-BRAVOExitCodeName -Code $diskPreflightExitCode) `
            -StartedAt $script:ScriptStartTime `
            -Details @{
                stepsTotal = [int]$script:BRAVOMaintenanceStepLog.Count
                stepsOk = [int]$script:BRAVOMaintenanceStepOkCount
                stepsWarning = [int]$script:BRAVOMaintenanceStepWarnCount
                stepsSkipped = [int]$script:BRAVOMaintenanceStepSkippedCount
                stepsError = [int]$script:BRAVOMaintenanceStepFailCount
                criticalErrorOccurred = [bool]$script:criticalErrorOccurred
            }
    } catch {
        Write-Log -Message "ПОПЕРЕДЖЕННЯ: не вдалося записати machine-readable status-файл Maintenance: $($_.Exception.Message)"
    }
    Write-BRAVOMaintenanceEarlyFailureSummary `
        -EndedAt (Get-Date) `
        -ExitCode $diskPreflightExitCode
    Complete-BRAVOProgress
    Wait-BRAVOManualExit -NoPause:$NoPause
    exit $diskPreflightExitCode
}
Write-BRAVOMaintenanceStep `
    -Name 'Перевірка вільного місця' `
    -Status (Get-BRAVOMaintenanceStepStatus `
        -CriticalBefore $spaceCheckCriticalBefore `
        -WarningsBefore $spaceCheckWarningsBefore -ErrorsBefore $spaceCheckErrorsBefore) `
    -Details $script:BRAVOMaintenanceDiskSpaceDetails

# ===== СТВОРЕННЯ НЕОБХІДНИХ ДИРЕКТОРІЙ =====
# Перевіряємо, чи потрібно створювати будь-які директорії
$dirsToCreate = @()
if ($BravoMaintenanceEnabled) {
    $dirsToCreate += $ARC_DIR
    # Каталог-дата Trace створюється лише тоді, коли є що в нього класти:
    # без валідного [Debug]/FILE він був би порожньою теку-обіцянкою, яку
    # потім довелося б архівувати як "старі дані".
    if ($null -ne $traceConfiguration -and $traceConfiguration.IsValid) {
        $dirsToCreate += $TRACE_DIR, $TRACE_ARCHIV_DIR
    }
} elseif ($restoreOnDisabledBravo) {
    # #321: реставрація при Disabled пише before/after-архіви в $ARC_DIR —
    # каталог має існувати, хоча решта BRAVO-каталогів (Trace) не потрібна.
    $dirsToCreate += $ARC_DIR
}
if ($exchangAPIServiceEnabled) {
    # Нова модель — плоский EXCHANGE_LOG_DIR (оригінальні імена + добовий
    # exchangAPI_YYYYMMDD.mdz); каталоги-дати більше не створюються
    # (legacy-каталоги обробляє лише retention/compress-ланцюг).
    $dirsToCreate += $EXCHANGE_LOG_DIR
}
if ($BravoWebMaintenanceEnabled -and $ApacheEnabled) {
    $dirsToCreate += $BRAVOWEB_LOG_DIR, $APACHE_LOG_DIR, $APACHE_DAILY_LOG_DIR,
        $BRAVOWEB_APP_LOG_DIR, $BRAVOWEB_APP_DAILY_LOG_DIR
}

# Перевіряємо, які директорії потрібно створити.
# @() обовʼязкове: Where-Object повертає один обʼєкт, а не масив, коли збіг
# рівно один, і тоді .Count під Set-StrictMode кидає PropertyNotFoundStrict.
$missingDirs = @($dirsToCreate | Where-Object { -not (Test-Path $_) })

# dev.14 (round 2): консольний крок 'Створення необхідних директорій'
# друкується НИЖЧЕ, після lock — об'єднаний з ініціалізацією/міграцією
# MANIFESTS в один рядок оператора (Не створювати окремий шумний крок
# щодня). Тут лише виконання й накопичення результату; сам New-Item і
# позиція відносно lock не змінені.
$createdDirs = New-Object 'System.Collections.Generic.List[string]'
if ($missingDirs.Count -gt 0 -or $script:criticalErrorOccurred) {
    Write-Log -Message "==="
    Write-Log -Message "=== СТВОРЕННЯ НЕОБХІДНИХ ДИРЕКТОРІЙ ==="

    foreach ($dir in $dirsToCreate) {
        if (-not (Test-Path $dir)) {
            try {
                New-Item -Path $dir -ItemType Directory -Force -ErrorAction Stop | Out-Null
                Write-Log -Message "Створено директорію: $dir" -Level "SUCCESS"
                $createdDirs.Add($dir)
            }
            catch {
                $errorMsg = "Не вдалося створити директорію $dir : $($_.Exception.Message)"
                Write-Log -Message "ПОМИЛКА: $errorMsg" -Level "ERROR"
                Send-SlackAlert -Message $errorMsg -IsCritical
                $script:criticalErrorOccurred = $true
            }
        }
    }

    # Показуємо повідомлення тільки якщо були створені директорії
    if ($createdDirs.Count -gt 0) {
        Write-Log -Message "Створено $($createdDirs.Count) директорій" -Level "SUCCESS"
    }
}
$directoryCreationFailed = $script:criticalErrorOccurred

# #297: підсумок самовідновлення типів запуску (див. початок скрипта) — тепер
# Write-Log доступний. Лише WARNING (лічильник попереджень), без фатальності.
switch ([string]$script:startModeRepairResult.Status) {
    'Repaired' {
        $startModeRepairMessage = "Попередній прогін $($script:startModeRepairResult.Owner) завершився аварійно під час утримання служб від автостарту (#297): початкові типи запуску відновлено автоматично ($(@($script:startModeRepairResult.Restored) -join ', ')); перевірте причину переривання"
        Write-Log -Message $startModeRepairMessage -Level 'WARNING'
        Send-SlackAlert -Message $startModeRepairMessage -Severity WARNING
    }
    'RepairFailed' {
        $startModeRepairMessage = "Не вдалося повністю відновити типи запуску служб після аварійного переривання попереднього прогону (#297): $(@($script:startModeRepairResult.Failed) -join '; '). Службу з типом Disabled, яку не вимикав оператор, слід повернути вручну; маркер залишено — Health-watchdog повторить спробу"
        Write-Log -Message $startModeRepairMessage -Level 'WARNING'
        Send-SlackAlert -Message $startModeRepairMessage -Severity WARNING
    }
    'HeldSuppressed' {
        $startModeRepairMessage = "Попередній прогін $($script:startModeRepairResult.Owner) перервано посеред реставрації (restartSuppressed): служби свідомо лишаються Disabled до ручного відновлення (OPERATIONS.md, код 43). Початкові типи запуску: $(@($script:startModeRepairResult.Snapshot | ForEach-Object { '{0}={1}' -f $_.Name, $_.StartMode }) -join ', ')"
        Write-Log -Message $startModeRepairMessage -Level 'WARNING'
        Send-SlackAlert -Message $startModeRepairMessage -Severity WARNING
    }
}
if (@($script:startModeRepairResult.Foreign).Count -gt 0) {
    Write-Log -Message "Типи запуску не повернуто, бо їх змінив оператор після аварії (#297): $(@($script:startModeRepairResult.Foreign) -join '; ')" -Level 'WARNING'
}

Write-BRAVOProgressPhase -Phase 'Зупинка служб' -PercentComplete 20
$maintenanceLockResult = Enter-BRAVOMaintenanceOperationLock `
    -TaskType $(if ($RunMissedRestoreOnly) { 'Recovery' } else { 'Maintenance' })
if (-not $maintenanceLockResult.Success) {
    $maintenanceLockSkipMessage = (
        "Maintenance відкладено: BRAVO_ARCHIV або інший maintenance уже працює; " +
        "lock=$($maintenanceLockResult.Path); $($maintenanceLockResult.Error)"
    )
    Write-Log -Message $maintenanceLockSkipMessage -Level "ERROR"
    Send-BRAVOMaintenanceSkippedRunAlert -Message $maintenanceLockSkipMessage -Reason "операційний lock не отримано" -RecoveryTick:$RunMissedRestoreOnly
    Complete-BRAVOProgress
    # Код з канонічного контракту BRAVO.ExitCodes (SkippedLockBusy = 20),
    # а не літерал: ця ж гілка тепер завершує й вичерпаний бюджет очікування
    # lock (T025) замість примусового зупинення задачі Планувальником.
    Write-BRAVOMaintenanceEarlyExitStatus -ExitCode (Resolve-BRAVOExitCode -LockBusy) -Reason 'OperationLockBusy' -OperationLockBusy
    exit (Resolve-BRAVOExitCode -LockBusy)
}
$script:maintenanceOperationLock = $maintenanceLockResult.Stream
$script:maintenanceOperationLockPath = $maintenanceLockResult.Path

# #297 (клас гонитви): класифікація Disabled/Enabled (~рядки 830/1010) і
# $shouldRestore обчислені ДО очікування lock. Якщо тоді живий інший прогін
# тримав служби в тимчасовому Disabled (Repair -> 'OwnerAlive'), служба
# хибно класифікована як «вимкнена оператором», а до моменту отримання lock
# той прогін уже повернув типи. Тут (lock отримано, власник завершився)
# повторюємо самовідновлення й ПЕРЕВІРЯЄМО класифікацію. Якщо вона змінилась,
# похідні рішення (restore, кроки, підсумок) обчислені зі застарілих
# прапорців, а їх перерахунок інвазивний — тож прогін завершується
# fail-closed (код 20, нічого не зроблено) і наступний запуск рахує все
# заново. Незмінна класифікація — продовжуємо.
if ([string]$script:startModeRepairResult.Status -eq 'OwnerAlive') {
    $postLockRepair = Repair-BRAVOOrphanedServiceStartTypes `
        -AllowedServiceNames @($startModeRepairAllowedNames | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    Write-Log -Message "Повторне самовідновлення типів запуску після отримання lock (#297): $($postLockRepair.Status)" -Level "INFO"
    $reBravoEnabled = [bool](Get-ConfiguredServiceState -Name $BravoServiceName).Enabled
    $reExchangeState = Get-ConfiguredServiceState -Name $ExchangAPIServiceName
    $reExchangeEnabled = [bool](Get-BRAVOOptionalServiceComponentPlan `
        -ServiceExists $reExchangeState.Exists -ServiceDisabled $reExchangeState.Disabled).ManageService
    $reWebEnabled = [bool]$BravoWebMaintenanceEnabled
    if (-not [string]::IsNullOrWhiteSpace([string]$BravoWebServiceName)) {
        $reWebState = Get-ConfiguredServiceState -Name $BravoWebServiceName
        $reWebEnabled = [bool](Get-BRAVOBravoWebComponentPlan `
            -ComponentEnabled $BravoWebComponentEnabled `
            -ServiceExists $reWebState.Exists `
            -ServiceDisabled $reWebState.Disabled `
            -ServiceMatchCount $BravoWebServiceMatchCount).ManageService
    }
    if ($reBravoEnabled -ne [bool]$BravoMaintenanceEnabled -or
        $reExchangeEnabled -ne [bool]$exchangAPIServiceEnabled -or
        $reWebEnabled -ne [bool]$BravoWebMaintenanceEnabled) {
        Write-Log -Message "Класифікація служб змінилась, поки очікувався lock (інший прогін тимчасово утримував служби Disabled, #297): Bravo $BravoMaintenanceEnabled->$reBravoEnabled, exchangAPI $exchangAPIServiceEnabled->$reExchangeEnabled, Web $BravoWebMaintenanceEnabled->$reWebEnabled. Рішення цього прогону обчислені зі застарілих даних — прогін завершено без дій, наступний запуск повторить" -Level "WARNING"
        Send-BRAVOMaintenanceSkippedRunAlert -Message "Класифікація служб змінилась, поки очікувався lock (#297); наступний запуск повторить." -Reason "класифікація служб змінилась під час очікування lock" -RecoveryTick:$RunMissedRestoreOnly
        Write-BRAVOMaintenanceEarlyExitStatus -ExitCode (Resolve-BRAVOExitCode -LockBusy) -Reason 'ServiceClassificationChanged'
        Exit-BRAVOMaintenanceOperationLock
        Complete-BRAVOProgress
        exit (Resolve-BRAVOExitCode -LockBusy)
    }
}

# #476 (клас гонитви "очікування lock"): $shouldRestore і $missedRestoreDue
# обчислені ДО Enter-BRAVOMaintenanceOperationLock, а очікування lock триває
# до OperationLockWaitMinutes (типово 360 хв). Інший прогін (Maintenance чи
# Recovery) за цей час міг ВИКОНАТИ той самий слот (маркер, Status=Succeeded),
# спожити тижневу квоту примусовою реставрацією, вичерпати ліміт
# поспіль-невдалих спроб або залишити пошкоджений стан — а цей прогін,
# діючи за застарілим знімком, повторив би деструктивну реставрацію
# (клієнтів уже вигнано, служби зупинено, модель вдруге перезаписано).
# Тому відразу після отримання lock рішення рахується ЗАНОВО з тих самих
# файлів і тих самих заморожених часових вхідних; цей знімок — єдине
# авторитетне джерело (до запису 'Pending' і до вигнання клієнтів). Він може
# лише ЗАБОРОНИТИ реставрацію (вето); перехід "не планувалась -> тепер потрібна"
# реставрацію не вмикає. -ForceRestore вето не стосується.
$postLockRestoreSnapshot = Get-BRAVOMaintenanceRestoreDecisionSnapshot `
    -Purpose 'PostLock' `
    -ScheduledOccurrence $scheduledOccurrence `
    -ScheduledMarkerFile $scheduledMarkerFile `
    -TodayMarkerFile $MARKER_FILE `
    -IsRestoreDay ([bool]$isRestoreDay) `
    -IsAfterRestoreTime ([bool]$isAfterRestoreTime) `
    -RestoreWindowOpen ([bool]$restoreWindowOpen) `
    -BootRestoreIgnoresWindow ([bool]$bootRestoreIgnoresWindow) `
    -ForceRestore ([bool]$ForceRestore) `
    -BravoMaintenanceEnabled ([bool]$BravoMaintenanceEnabled) `
    -BravoServiceDisabled ([bool]$BravoServiceDisabledBySystem) `
    -Limit $RestoreRollbackRetryLimit
# Повторна перевірка лише ВЕТУЄ (strict): pre=false/post=true не вмикає реставрацію.
$missedRestoreDue = $missedRestoreDue -and [bool]$postLockRestoreSnapshot.MissedRestoreDue
# Слот, покритий примусовою реставрацією цього тижня, не «пропущений»: recovery
# guard нижче не має писати 'Pending' і повідомляти про невиконану реставрацію.
if ([bool]$postLockRestoreSnapshot.WeeklyQuotaConsumed -and -not $ForceRestore) { $missedRestoreDue = $false }
$restoreVeto = Get-BRAVOMaintenanceRestoreSnapshotVeto `
    -Before $preLockRestoreSnapshot -After $postLockRestoreSnapshot -ForceRestore ([bool]$ForceRestore)
if ($restoreVeto.Veto) {
    $shouldRestore = $false
    $restoreVetoedAfterLockReason = [string]$restoreVeto.Message
    Write-Log -Message $restoreVeto.Message -Level $restoreVeto.Level
    if ($restoreVeto.Reason -ceq 'RetryBlocked' -or $restoreVeto.Reason -ceq 'StateCorrupt') {
        # Заблокована лімітом чи пошкодженим станом ніч — не штатна ситуація:
        # критичний алерт (окрема змінна, щоб не змішувати з алертами
        # $restoreRetryBlockedMessage вище).
        $restoreVetoMessage = [string]$restoreVeto.Message
        Send-SlackAlert -Message $restoreVetoMessage -IsCritical
    }
    # Recovery без пропущеної денної роботи прийшов сюди лише заради цієї
    # реставрації. Її скасовано — дій немає: lock звільняється, служби не
    # чіпаються, compact-підсумок (без [1/8]...[8/8]) і код 0 (10, коли
    # скасування — блокування лімітом чи пошкоджений стан, як у ранньому
    # виході Recovery вище).
    if ($RunMissedRestoreOnly -and -not $missedDailyWork) {
        $recoveryVetoBlocked = ($restoreVeto.Reason -ceq 'RetryBlocked' -or $restoreVeto.Reason -ceq 'StateCorrupt')
        $recoveryVetoExitCode = $(if ($recoveryVetoBlocked) { 10 } else { 0 })
        # Код 0 статус не змінює — як у ранньому виході Recovery вище (#598).
        if ($recoveryVetoExitCode -ne 0) {
            Write-BRAVOMaintenanceEarlyExitStatus -ExitCode $recoveryVetoExitCode -Reason 'RestoreVetoedAfterLock'
        }
        Exit-BRAVOMaintenanceOperationLock
        Complete-BRAVOProgress
        $recoveryVetoStatus = Get-BRAVOMaintenanceFinalStatus -ExitCode $recoveryVetoExitCode
        Write-BRAVOFinalSummaryHeader `
            -Title 'BRAVO MAINTENANCE' `
            -Status $recoveryVetoStatus.Text `
            -StatusColor $recoveryVetoStatus.Color
        Write-BRAVOResultField -Label 'Статус' -Value $recoveryVetoStatus.Text -Color $recoveryVetoStatus.Color
        Write-BRAVOResultField -Label 'Код завершення' -Value ("{0} — {1}" -f $recoveryVetoExitCode, (Get-BRAVOExitCodeName -Code $recoveryVetoExitCode))
        Write-BRAVOResultField -Label 'Результат' -Value $(if ($recoveryVetoBlocked) { 'Автоматичну реставрацію заблоковано — потрібна дія оператора (див. журнал)' } else { "Реставрацію скасовано після lock ($($restoreVeto.ShortReason)); інших операцій немає" })
        Write-BRAVOFinalSummaryFooter -LogFile $LOG_FILE
        exit $recoveryVetoExitCode
    }
}

$bravoLogRotationLogger = { param($Message, $Level) Write-Log -Message $Message -Level $Level }

# ===== ІНІЦІАЛІЗАЦІЯ/МІГРАЦІЯ MANIFESTS (dev.14) =====
# Під lock, але ДО зупинки служб — та сама причина, що й міграція старих
# журналів нижче: не потребує зупинених служб. Ідемпотентно переносить
# legacy BRAVO_BACKUP_*.json з кореня BackupRoot у MANIFESTS\
# (BRAVO.ArchiveHelpers). Ніколи не блокує Maintenance — конфлікт (різні
# версії того самого generationId в корені й у MANIFESTS) чи помилка лишає
# legacy-файл на місці й лише пишеться у лог; наступний запуск повторить
# спробу. Консольний результат — не окремий крок, а деталь кроку
# 'Створення необхідних директорій' нижче: на вже мігрованій інсталяції
# тут щодня немає чого показувати оператору.
$manifestMigrationResult = Initialize-BRAVOBackupManifestStorage `
    -BackupRoot $backupRootPath `
    -Logger $bravoLogRotationLogger
if ($manifestMigrationResult.Errors.Count -gt 0) {
    foreach ($manifestMigrationError in $manifestMigrationResult.Errors) {
        Write-Log -Message "Міграція manifest-ів backup: $manifestMigrationError" -Level "WARNING"
    }
}
if ($manifestMigrationResult.Migrated.Count -gt 0 -or
    $manifestMigrationResult.Deduplicated.Count -gt 0 -or
    $manifestMigrationResult.Conflicts.Count -gt 0) {
    Write-Log -Message (
        "Міграція manifest-ів backup у MANIFESTS: перенесено " +
        "$($manifestMigrationResult.Migrated.Count); дедубльовано " +
        "$($manifestMigrationResult.Deduplicated.Count); конфліктів " +
        "$($manifestMigrationResult.Conflicts.Count)"
    ) -Level $(if ($manifestMigrationResult.Conflicts.Count -gt 0) { "WARNING" } else { "SUCCESS" })
}

# Об'єднаний консольний результат кроку 'Створення необхідних директорій':
# звичайне створення LOGS-каталогів (вище, до lock) + MANIFESTS init/
# migration (вище, після lock) — оператор бачить один рядок, а не два
# майже завжди порожніх кроки. FAIL має пріоритет (реальна відмова), потім
# WARN (конфлікт міграції — нічого не втрачено, але потребує уваги),
# інакше OK, інакше SKIPPED, коли жодна з двох дій нічого не зробила.
$directoryStepDetailParts = New-Object System.Collections.Generic.List[string]
if ($createdDirs.Count -gt 0) {
    $directoryStepDetailParts.Add("створено директорій: $($createdDirs.Count)")
}
if ($manifestMigrationResult.ManifestRootCreated) {
    $directoryStepDetailParts.Add("створено: $($manifestMigrationResult.ManifestRoot)")
}
if ($manifestMigrationResult.Migrated.Count -gt 0) {
    $directoryStepDetailParts.Add("перенесено manifest-ів: $($manifestMigrationResult.Migrated.Count)")
}
if ($manifestMigrationResult.Deduplicated.Count -gt 0) {
    $directoryStepDetailParts.Add("дедубльовано manifest-ів: $($manifestMigrationResult.Deduplicated.Count)")
}
if ($manifestMigrationResult.Conflicts.Count -gt 0) {
    $directoryStepDetailParts.Add("конфліктів manifest-ів: $($manifestMigrationResult.Conflicts.Count)")
}
if ($manifestMigrationResult.Errors.Count -gt 0) {
    $directoryStepDetailParts.Add("помилок міграції manifest-ів: $($manifestMigrationResult.Errors.Count)")
}

# dev.14 (round 3): manifest migration контракт лишається non-fatal/
# retryable (round 1) — FAIL тут означає лише РЕАЛЬНУ відмову створення
# LOGS-каталогів (директорія, потрібна Maintenance/трасуванню, не
# з'явилась). Конфлікт чи помилка міграції manifest-ів — WARN: нічого не
# втрачено (legacy-файл лишається на місці, наступний запуск повторить
# спробу), Maintenance через це не вважається failed.
$directoryStepStatus = if ($directoryCreationFailed) {
    'FAIL'
} elseif ($manifestMigrationResult.Conflicts.Count -gt 0 -or $manifestMigrationResult.Errors.Count -gt 0) {
    'WARN'
} elseif ($directoryStepDetailParts.Count -gt 0) {
    'OK'
} else {
    'SKIPPED'
}
if ($directoryStepStatus -eq 'SKIPPED') {
    Write-BRAVOMaintenanceStep `
        -Name 'Створення необхідних директорій' `
        -Status 'SKIPPED' `
        -Details 'усі вже існують'
} else {
    Write-BRAVOMaintenanceStep `
        -Name 'Створення необхідних директорій' `
        -Status $directoryStepStatus `
        -Details ($directoryStepDetailParts -join "`n")
}

# ===== МІГРАЦІЯ СТАРОЇ СТРУКТУРИ ЖУРНАЛІВ =====
# Під lock, але ДО зупинки служб: міграція торкається лише вже заархівованих
# журналів у ArchiveRoot, тримати заради неї BRAVO зупиненим не потрібно.
# Виконується перед ротацією, щоб нові файли лягали у вже впорядковане дерево.
$migrationOperationStartedAt = Get-Date
if ($script:BRAVOMaintenanceMigrationStepEnabled) {
    Write-Log -Message "==="
    Write-Log -Message "=== МІГРАЦІЯ СТАРОЇ СТРУКТУРИ ЖУРНАЛІВ ==="
    $migratedTotal = 0
    $migrationFailedTotal = 0
    foreach ($migrationEntry in $script:BRAVOMaintenanceLegacyMigrationPlan) {
        try {
            $migrationResult = Invoke-BRAVOLegacyLogMigration `
                -LegacyPath $migrationEntry.LegacyPath `
                -DestinationPath $migrationEntry.DestinationPath `
                -LogicalBaseName ([string]$migrationEntry.LogicalBaseName) `
                -RetryCount $MoveRetryCount `
                -RetryDelaySeconds $MoveRetryDelaySeconds `
                -Logger $bravoLogRotationLogger
            $migratedTotal += [int]$migrationResult.Migrated
            $migrationFailedTotal += [int]$migrationResult.Failed
        } catch {
            $migrationFailedTotal++
            Write-Log -Message "ПОМИЛКА міграції каталогу $($migrationEntry.LegacyPath): $($_.Exception.Message)" -Level "ERROR"
        }
    }
    # dev.15: міграція — опційна разова операція поза затвердженим [N/8]
    # контрактом (не numbered main step); підсумок лишається в LOG, без
    # Write-BRAVOMaintenanceStep і без власного номера кроку. Невдала
    # міграція не знищує нічого: джерело лишається на місці й переїде
    # наступного запуску, тому рівень лишається INFO (як і раніше — per-
    # directory помилки вище вже логуються окремо рівнем ERROR).
    Write-Log -Message $(if ($migratedTotal -gt 0 -or $migrationFailedTotal -gt 0) {
        "Міграція старої структури журналів завершена: перенесено $migratedTotal; не вдалося $migrationFailedTotal"
    } else {
        "Міграція старої структури журналів: нічого переносити"
    })
    # dev.16: та сама причина, що execution result нижче для Cleanup/
    # Archive/AutoShutdown — операція РЕАЛЬНО виконується щоразу, коли
    # увімкнена, але досі мала лише LOG-видимість. WARN, а не FAIL: невдала
    # міграція не критична (semantics вище незмінні — це той самий
    # $migrationFailedTotal, що вже керував рівнем LOG-повідомлення).
    Write-BRAVOMaintenanceOperation `
        -Name 'Міграція старих журналів' `
        -Status $(if ($migrationFailedTotal -gt 0) { 'WARN' } else { 'OK' }) `
        -Duration ((Get-Date) - $migrationOperationStartedAt) `
        -Details $(if ($migrationFailedTotal -gt 0) {
            "перенесено: $migratedTotal; не вдалося: $migrationFailedTotal"
        } elseif ($migratedTotal -gt 0) {
            "перенесено файлів: $migratedTotal"
        } else {
            "нічого переносити"
        })
} else {
    # dev.16: немає застарілих каталогів для міграції цього прогону —
    # той самий SKIPPED/'не заплановано на цей запуск' контраст, що вже
    # застосований до Restore/SizeCheck/Logs/RangeId.
    Write-BRAVOMaintenanceOperation `
        -Name 'Міграція старих журналів' `
        -Status 'SKIPPED' `
        -Duration ((Get-Date) - $migrationOperationStartedAt) `
        -Details 'не заплановано на цей запуск'
}

$traceOutputProcessed = $false
$traceOutputProcessedCount = 0
$exchangAPILogsFoundCount = 0
$exchangAPILogsProcessedCount = 0
$webApacheLogsProcessedCount = 0
$webWwwLogsProcessedCount = 0
$restoreCompletedAt = $null
# Чи запускала службу BRAVO САМЕ ця сесія maintenance (блок відновлення
# стану служб нижче). Одразу після такого старту range_id_log.json може ще
# не існувати (служба створює його асинхронно) — крок контролю діапазонів
# ID використовує прапорець, щоб дочекатися файла замість false WARNING.
$script:bravoServiceStartedThisRun = $false
# true = bravocmd.exe не вдалося завершити: він може далі змінювати MODEL, тож
# архів моделі після обслуговування і вимкнення сервера цей прогін пропускає.
$script:restoreBravocmdStillRunning = $false

try {
# StartPending рахується як «працювала»: служба, що саме стартує на
# момент знімка, все одно буде зупинена секцією нижче (вона зупиняє за
# ФАКТИЧНИМ станом), і без restart-intent лишилася б лежати після
# обслуговування; та сама семантика, що ShouldRestartAfterRestore у
# DataRestore.
$serviceWasRunning = @{
    Bravo = $BravoMaintenanceEnabled -and
        (Get-Service -Name $BravoServiceName -ErrorAction SilentlyContinue).Status -in @('Running', 'StartPending')
    ExchangeApi = $exchangAPIServiceEnabled -and
        (Get-Service -Name $ExchangAPIServiceName -ErrorAction SilentlyContinue).Status -in @('Running', 'StartPending')
    BravoWeb = $BravoWebMaintenanceEnabled -and
        (Get-Service -Name $BravoWebServiceName -ErrorAction SilentlyContinue).Status -in @('Running', 'StartPending')
}
# Профіль робочого часу (boot-recovery, $bootRestoreIgnoresWindow):
# «hold» — це ДЕТЕРМІНОВАНИЙ кінцевий стан (служби зупинені на час
# реставрації, запущені після неї), а НЕ знімок гонитви з Automatic
# (Delayed Start): службу, що ще НЕ встигла піднятися на момент знімка,
# SCM запустив би ПОСЕРЕД деструктивної фази реставрації, а після
# жорсткого переривання вона не мала б restart-intent у
# ownership-маркері. Тому кожна УВІМКНЕНА керована служба примусово
# трактується як «працювала»: зупинка нижче ідемпотентна (перевіряє
# фактичний стан), маркер покриває всі керовані служби, finally поверне
# все у Running.
if ($bootRestoreIgnoresWindow) {
    $serviceWasRunning.Bravo = $BravoMaintenanceEnabled
    $serviceWasRunning.ExchangeApi = $exchangAPIServiceEnabled
    $serviceWasRunning.BravoWeb = $BravoWebMaintenanceEnabled
}
# У boot-recovery профілю робочого часу ($bootRestoreIgnoresWindow) цей
# guard НЕ діє: прогін стартує одразу після boot, і якщо служби
# (Automatic Delayed Start) встигли піднятися раніше за задачу — зупинити
# їх негайно і є задачею утримання (клієнти ще не встигли зайти). На
# 24/7-профілі поведінка колишня: Recovery не зупиняє працюючі служби.
if ($RunMissedRestoreOnly -and $missedDailyWork -and -not $bootRestoreIgnoresWindow) {
    $runningServices = @()
    if ($serviceWasRunning.Bravo) { $runningServices += $BravoServiceName }
    if ($serviceWasRunning.ExchangeApi) { $runningServices += $ExchangAPIServiceName }
    if ($serviceWasRunning.BravoWeb) { $runningServices += $BravoWebServiceName }
    if ($runningServices.Count -gt 0) {
        # 'Pending' пишеться ЛИШЕ коли реставрація слоту реально ще не
        # виконана ($missedRestoreDue). Раніше state перезаписувався тут
        # БЕЗУМОВНО — і деградував уже записаний 'Succeeded' до
        # 'Pending', замовляючи ПОВТОРНУ реставрацію наступному прогону.
        # Реальний інцидент (production-сервер, 2026-08-20): Recovery-тик
        # 23:04 збігся з нічним BRAVO_ARCHIV (мітка Backup у
        # BRAVO_TASK_EXECUTION_STATE ще не оновлена -> хибний
        # $missedBackupTask -> ця гілка), guard затер Succeeded від 21:08
        # -> тик 23:18 виконав повну реставрацію слоту ВДРУГЕ за день.
        $message = if ($missedRestoreDue) {
            "Пропущена реставрація не виконана: уже працюють служби $($runningServices -join ', '). Recovery не зупиняє служби."
        } else {
            "Пропущені Backup/Maintenance не виконані: уже працюють служби $($runningServices -join ', '). Recovery не зупиняє служби. Реставрація слоту вже виконана раніше — її стан не змінюється."
        }
        Write-Log -Message $message -Level 'WARNING'
        if ($missedRestoreDue) {
            Write-BRAVORestoreState -ScheduledOccurrence $scheduledOccurrence -Status 'Pending' -Reason $message
        }
        Send-SlackAlert -Message $message -IsCritical
        Send-BRAVOMaintenanceEarlyExitAlerts -Reason "recovery guard: служби вже працюють"
        Write-BRAVOMaintenanceEarlyExitStatus -ExitCode 20 -Reason 'RecoveryServicesRunning'
        exit 20
    }
}
# Ті самі три служби — для циклу зупинка -> журнали -> запуск (#314).
$maintenanceServiceSet = New-BRAVOMaintenanceServiceSet `
    -BravoName $BravoServiceName -BravoManaged $BravoMaintenanceEnabled -BravoDisabled $BravoServiceDisabledBySystem `
    -ExchangeApiName $ExchangAPIServiceName -ExchangeApiManaged $exchangAPIServiceEnabled -ExchangeApiDisabled $exchangAPIServiceDisabled `
    -BravoWebName $BravoWebServiceName -BravoWebManaged $BravoWebMaintenanceEnabled
# #314 FR-2: впала (Failed) служба теж «мала працювати» — намір перезапуску, маркер, журнали, запуск у finally.
# Крім -RunMissedRestoreOnly («без змін»): впалі піднімає BRAVO_SERVICE_RECOVERY (рев'ю PR #432, B-P3-5).
$failedServicesAtStart = @(if (-not $RunMissedRestoreOnly) { Add-BRAVOMaintenanceFailedServiceRestartIntent -ServiceSet $maintenanceServiceSet -RestartIntent $serviceWasRunning })

# #349: намір перезапуску служб, які зупинив аварійно перерваний прогін
# (маркер мертвого власника без restartSuppressed), успадковується: власний
# маркер цього прогону перезаписує чужий, і без успадкування RestartIntent
# став би false — finally не підняв би ці служби, а очищений наприкінці
# маркер не дав би Health-watchdog відновити їх. Та сама модель, що в
# DataRestore (#333): такі служби трактуються як «працювали на старті».
# Після перевірки Recovery (вона дивиться на ФАКТИЧНО працюючі служби) і
# після попередження про неактивні служби (вони справді зупинені).
$inheritedRestartIntentNames = @()
$foreignQuiescenceContext = Get-BRAVOForeignServiceQuiescenceContext
if ($foreignQuiescenceContext.Present -and -not $foreignQuiescenceContext.OwnerAlive -and
    -not $foreignQuiescenceContext.RestartSuppressed) {
    $foreignRestartIntentNames = @($foreignQuiescenceContext.RestartIntentNames | ForEach-Object { [string]$_ })
    if ($BravoMaintenanceEnabled -and -not $serviceWasRunning.Bravo -and
        @($foreignRestartIntentNames | Where-Object { $_ -ieq $BravoServiceName }).Count -gt 0) {
        $serviceWasRunning.Bravo = $true
        $inheritedRestartIntentNames += $BravoServiceName
    }
    if ($exchangAPIServiceEnabled -and -not $serviceWasRunning.ExchangeApi -and
        @($foreignRestartIntentNames | Where-Object { $_ -ieq $ExchangAPIServiceName }).Count -gt 0) {
        $serviceWasRunning.ExchangeApi = $true
        $inheritedRestartIntentNames += $ExchangAPIServiceName
    }
    if ($BravoWebMaintenanceEnabled -and -not $serviceWasRunning.BravoWeb -and
        @($foreignRestartIntentNames | Where-Object { $_ -ieq $BravoWebServiceName }).Count -gt 0) {
        $serviceWasRunning.BravoWeb = $true
        $inheritedRestartIntentNames += $BravoWebServiceName
    }
    if ($inheritedRestartIntentNames.Count -gt 0) {
        Write-Log -Message "Успадковано намір перезапуску служб від аварійно перерваного прогону $($foreignQuiescenceContext.Owner): $($inheritedRestartIntentNames -join ', ') — їх буде запущено після обслуговування (#349)" -Level "INFO"
    }
}
# Слід реставрації, обірваної посеред зміни моделі. Доки оператор його не
# прибере, цей прогін не починає реставрації (before-архів зняв би вже
# пошкоджену копію) і не зупиняє та не запускає служб: для зупинки потрібен
# власний ownership-маркер, а він перезаписав би цей слід і прибрав його в кінці.
$suppressedQuiescenceMarker = Get-BRAVOMaintenanceSuppressedMarker
$restoreBlockedBySuppressedMarker = $false
if ($null -ne $suppressedQuiescenceMarker) {
    $failedServicesAtStart = @(Revoke-BRAVOMaintenanceFailedServiceRestartIntent -FailedServices $failedServicesAtStart -RestartIntent $serviceWasRunning -Owner $suppressedQuiescenceMarker.Owner)
    foreach ($serviceKey in @('Bravo', 'ExchangeApi', 'BravoWeb')) { $serviceWasRunning[$serviceKey] = $false }
    if ($shouldRestore) {
        $shouldRestore = $false
        # Без реставрації немає підстав закривати BIS при Disabled BRAVO.
        $restoreOnDisabledBravo = $false
        $restoreBlockedBySuppressedMarker = $true
        if ($ForceRestore) {
            # Оператор просив саме реставрацію, і її не виконано: код 60.
            Write-Log -Message "ПОМИЛКА: $($suppressedQuiescenceMarker.Message)" -Level "ERROR"
            Send-SlackAlert -Message $suppressedQuiescenceMarker.Message -IsCritical
            $script:criticalErrorOccurred = $true
        } else {
            # Решта обслуговування триває: той самий рівень, що й у
            # попередження про утримані служби (HeldSuppressed) вище.
            Write-Log -Message $suppressedQuiescenceMarker.Message -Level "WARNING"
            Send-SlackAlert -Message $suppressedQuiescenceMarker.Message -Severity WARNING
        }
    }
}

# #360: lifecycle-контракт служб (склад маркера, утримання, намір
# перезапуску) фіксується за ФАКТИЧНИМ станом безпосередньо перед зупинкою,
# а не лише за знімком $serviceWasRunning. Між знімком і зупинкою
# (сповіщення про неактивні служби, читання чужого маркера) SCM autostart,
# recovery action чи інший актор може запустити службу, а фаза зупинки діє
# за фактичним станом: без цього служба була б зупинена поза маркером і
# утриманням, без наміру перезапуску, і лишилася б лежати після
# обслуговування (після аварії — без сліду власника). Канонічний намір
# перезапуску: служба працювала (Running/StartPending) на старті АБО перед
# зупинкою, або його успадковано від аварійно перерваного прогону (#349).
# Disabled-служби (вимкнені оператором) не керуються і сюди не потрапляють.
# Призупинена (Paused) чи інша перехідна служба активною не вважається: без
# наміру перезапуску Maintenance її не зупиняє, щоб не лишити зупиненою.
$maintenanceManagedServices = @(
    @{ Key = 'Bravo'; Name = [string]$BravoServiceName; Enabled = [bool]$BravoMaintenanceEnabled },
    @{ Key = 'ExchangeApi'; Name = [string]$ExchangAPIServiceName; Enabled = [bool]$exchangAPIServiceEnabled },
    @{ Key = 'BravoWeb'; Name = [string]$BravoWebServiceName; Enabled = [bool]$BravoWebMaintenanceEnabled }
)
$serviceActiveBeforeStop = @{ Bravo = $false; ExchangeApi = $false; BravoWeb = $false }
# Намір перезапуску, записаний Confirm-BRAVOMaintenanceServiceStopContract у
# поточній операції зупинки (див. Complete-BRAVOMaintenanceServiceStop).
$serviceIntentPromotedAtStop = @{ Bravo = $false; ExchangeApi = $false; BravoWeb = $false }
# Чи пропустив контракт хоча б одну зупинку в цьому прогоні: крок [3/8] не
# звітує SKIPPED після фактичної спроби зупинки, навіть коли на обох читаннях
# стану (знімок і повторне читання) служби стояли (#360).
$script:maintenanceServiceStopAttempted = $false
$lateStartedServiceNames = @()
foreach ($managedService in $maintenanceManagedServices) {
    if (-not $managedService.Enabled -or $null -ne $suppressedQuiescenceMarker) { continue }
    # Нечитабельний стан тут не вважається активним (і не обриває прогін під
    # Set-StrictMode): фаза зупинки перечитує стан і обробляє збій як помилку.
    $managedServiceObject = Get-Service -Name $managedService.Name -ErrorAction SilentlyContinue
    $managedServiceStatus = if ($managedServiceObject) { [string]$managedServiceObject.Status } else { '' }
    if ($managedServiceStatus -notin @('Running', 'StartPending')) { continue }
    $serviceActiveBeforeStop[$managedService.Key] = $true
    # Намір перезапуску тут НЕ записується: служба може зупинитися сама до
    # фази зупинки. Його записує Confirm-BRAVOMaintenanceServiceStopContract
    # за свіжим станом безпосередньо перед зупинкою (#360).
    if (-not $serviceWasRunning[$managedService.Key]) {
        $lateStartedServiceNames += "$($managedService.Name) ($managedServiceStatus)"
    }
}
if ($lateStartedServiceNames.Count -gt 0) {
    Write-Log -Message "Службу(и) запущено після початкового знімка стану (SCM autostart/recovery або інший актор): $($lateStartedServiceNames -join ', ') — якщо вони лишаться активними до фази зупинки, Maintenance запише намір їх перезапуску в ownership-маркер, зупинить їх і запустить після обслуговування (#360)" -Level "INFO"
}

# #316 (рішення власника 2026-09-30): перед зупинкою служб (коли планується
# реставрація) — попередити активні сесії з відкритою BIS, зачекати, примусово
# закрити тих, хто не встиг. Невдача (BIS не вдалося закрити) скасовує
# реставрацію ($shouldRestore=$false), але НЕ саму зупинку служб нижче — вона
# керується фактичним станом служб ($stopServicesRequired), не $shouldRestore.
if ($shouldRestore) {
    if (-not (Invoke-BRAVOMaintenanceClientCloseStep)) {
        $shouldRestore = $false
    }
}

# Усі операції зі зупиненими службами захищені finally. Навіть необроблена
# помилка повинна повернути до роботи лише ті служби, які працювали на початку.
try {
$stopServicesRequired = $serviceWasRunning.Bravo -or
    $serviceWasRunning.ExchangeApi -or
    $serviceWasRunning.BravoWeb -or
    $serviceActiveBeforeStop.Bravo -or
    $serviceActiveBeforeStop.ExchangeApi -or
    $serviceActiveBeforeStop.BravoWeb
    # ===== ЗУПИНКА СЛУЖБ =====
    if ($stopServicesRequired) {
        Write-Log -Message "==="
        Write-Log -Message "=== ЗУПИНКА СЛУЖБ ==="
    }

$stopServicesCriticalBefore = $script:criticalErrorOccurred
$stopServicesWarningsBefore = $script:BRAVOWarningCount
$stopServicesErrorsBefore = $script:BRAVOErrorLogCount

# Ownership-маркер зупинки служб — ПЕРЕД першою зупинкою. Якщо процес
# загине жорстко (kill/живлення) до finally, задача BRAVO_SERVICE_RECOVERY
# (перейняття осиротілого маркера без restartSuppressed, 5.3.0-rc.3) або
# Health-watchdog за осиротілим маркером підніме РІВНО ці служби; ручні зупинки
# техпідтримки (без маркера) BRAVO не чіпає ніколи. Збій запису маркера
# абортує зупинку (fail-closed): без маркера аварія знову була б
# «мовчазною» — служби б лишились лежати без сліду власника.
$script:quiescenceMarkerWrittenThisRun = $false
# true = маркер зараз suppressed на час деструктивної фази реставрації
# (bravocmd) — див. Restore-BRAVOMaintenanceQuiescenceAutostart нижче.
$script:quiescenceMarkerSuppressedForRestore = $false
# #297: тимчасове утримання від автостарту (start type -> Disabled) на ВСЕ
# вікно «служби зупинені». Знімок точних початкових типів іде в маркер ДО
# зміни (write-ahead); Disabled служби у знімок не потрапляють (вони й так
# не стартують і ніколи не змінюються). Збій зняття знімка/застосування не
# фатальний для обслуговування, але робить реставрацію fail-closed (див.
# Confirm-BRAVOServicesQuiesced перед before-archive і bravocmd).
$script:quiescedServiceNames = @()
$script:startTypeSnapshot = @()
$script:startModeSuppressionFailures = @()
$script:startModeRestoreIncomplete = $false
# #349: коли заплановано реставрацію, утримується КОЖНА увімкнена керована
# служба, а не лише ті, що працювали на старті: зупинка нижче діє за
# ФАКТИЧНИМ станом, тож служба, що встигла запуститися після знімка
# $serviceWasRunning, інакше була б зупинена поза знімком типів запуску,
# утриманням і бар'єрами перед before-archive/bravocmd. Та сама модель, що
# в DataRestore (#333/#345): квієсценція — усі керовані служби, намір
# перезапуску (RestartIntent, старт у finally, Health-watchdog) — лише ті,
# що працювали на старті.
$quiescenceHoldAllManaged = [bool]$shouldRestore
# #360: до маркера потрапляє й кожна служба, що працювала (Running/
# StartPending) перед зупинкою; намір її перезапуску записується лише тоді,
# коли свіжий стан у фазі зупинки підтвердить, що її справді зупиняють.
$quiescenceServices = @()
if ($serviceWasRunning.Bravo -or $serviceActiveBeforeStop.Bravo -or ($quiescenceHoldAllManaged -and $BravoMaintenanceEnabled)) {
    $quiescenceServices += @{ Name = $BravoServiceName; RestartIntent = [bool]$serviceWasRunning.Bravo }
}
if ($serviceWasRunning.ExchangeApi -or $serviceActiveBeforeStop.ExchangeApi -or ($quiescenceHoldAllManaged -and $exchangAPIServiceEnabled)) {
    $quiescenceServices += @{ Name = $ExchangAPIServiceName; RestartIntent = [bool]$serviceWasRunning.ExchangeApi }
}
if ($serviceWasRunning.BravoWeb -or $serviceActiveBeforeStop.BravoWeb -or ($quiescenceHoldAllManaged -and $BravoWebMaintenanceEnabled)) {
    $quiescenceServices += @{ Name = $BravoWebServiceName; RestartIntent = [bool]$serviceWasRunning.BravoWeb }
}
if ($quiescenceServices.Count -gt 0) {
    $script:quiescedServiceNames = @($quiescenceServices | ForEach-Object { [string]$_.Name })
    try {
        $script:startTypeSnapshot = @(New-BRAVOServiceStartTypeSnapshot -ServiceNames $script:quiescedServiceNames)
    } catch {
        $script:startTypeSnapshot = @()
        $script:startModeSuppressionFailures += "знімок типів запуску не знято: $($_.Exception.Message)"
    }
    # #349: служба, яку буде зупинено, але неможливо утримати/повернути
    # (start type не прочитано або Other), — fail-closed як і збій утримання.
    if ($script:startModeSuppressionFailures.Count -eq 0) {
        $unrestorableQuiesced = @(Get-BRAVOMaintenanceUnrestorableServiceNames `
                -ManagedNames @($script:quiescedServiceNames) `
                -Snapshot @($script:startTypeSnapshot))
        if ($unrestorableQuiesced.Count -gt 0) {
            $unrestorableQuiescedText = $unrestorableQuiesced -join ', '
            Write-Log -Message "Службу(и) не можна утримати від автостарту — тип запуску не прочитано або не підтримується: $unrestorableQuiescedText (#349)" -Level "ERROR"
            $script:startModeSuppressionFailures += "службу(и) неможливо утримати від автостарту та повернути її тип запуску: $unrestorableQuiescedText"
        }
    }
    try {
        [void](Write-BRAVOServiceQuiescenceState `
            -Owner 'BRAVO_MAINTENANCE' `
            -Services $quiescenceServices `
            -LogFile ([string]$LOG_FILE) `
            -StartTypeSnapshot $script:startTypeSnapshot)
        $script:quiescenceMarkerWrittenThisRun = $true
    } catch {
        $quiescenceMarkerError = "Не вдалося записати ownership-маркер зупинки служб — зупинку служб і обслуговування перервано (без маркера аварійне переривання лишило б служби зупиненими без автоматичного відновлення): $($_.Exception.Message)"
        Write-Log -Message $quiescenceMarkerError -Level 'ERROR'
        Send-SlackAlert -Message $quiescenceMarkerError -IsCritical
        Send-BRAVOMaintenanceEarlyExitAlerts -Reason "збій запису ownership-маркера зупинки служб"
        throw $quiescenceMarkerError
    }
    if ($script:startTypeSnapshot.Count -gt 0) {
        $startModeSuppression = Suspend-BRAVOServiceAutostart -Snapshot $script:startTypeSnapshot
        $script:startModeSuppressionFailures += @($startModeSuppression.Failed)
        if (@($startModeSuppression.Applied).Count -gt 0) {
            Write-Log -Message "Служби утримано від автостарту на час реставрації (start type -> Disabled; початкові типи збережено в маркері): $(@($script:startTypeSnapshot | ForEach-Object { '{0}={1}' -f $_.Name, $_.StartMode }) -join ', ')" -Level "INFO"
        }
    }
    if ($script:startModeSuppressionFailures.Count -gt 0) {
        Write-Log -Message "Не вдалося утримати служби від автостарту (#297): $($script:startModeSuppressionFailures -join '; ') — реставрація моделі (before-archive/bravocmd) буде скасована fail-closed, решта обслуговування триває" -Level "WARNING"
    }
}

function Restore-BRAVOMaintenanceQuiescenceAutostart {
    # Зворотний бік suppressed-фази реставрації: модель знову
    # консистентна (успішний bravocmd без критичних змін АБО успішний
    # відкат з архіву перед реставрацією) — маркер перезаписується без
    # suppression, щоб при жорсткому перериванні РЕШТИ прогону watchdog
    # знову мав право підняти служби автоматично. Збій тут не фатальний:
    # suppressed-маркер безпечний (watchdog лише алертить), а graceful
    # finally і так стартує служби та прибере власний маркер.
    if (-not $script:quiescenceMarkerSuppressedForRestore) { return }
    try {
        [void](Write-BRAVOServiceQuiescenceState `
            -Owner 'BRAVO_MAINTENANCE' `
            -Services $quiescenceServices `
            -LogFile ([string]$LOG_FILE) `
            -StartTypeSnapshot $script:startTypeSnapshot)
        $script:quiescenceMarkerSuppressedForRestore = $false
        Write-Log -Message "Ownership-маркер повернуто в режим автостарту: модель консистентна після фази реставрації" -Level "INFO"
    } catch {
        Write-Log -Message "Не вдалося зняти suppressed з ownership-маркера після фази реставрації: $($_.Exception.Message) — при жорсткому перериванні решти прогону watchdog лише алертитиме (без автостарту), мовчазної шкоди немає" -Level "WARNING"
    }
}

function Revoke-BRAVOMaintenanceServiceRestartIntent {
    # #360: знімає намір перезапуску служби і в прогоні ($serviceWasRunning), і
    # в ownership-маркері (RestartIntent=false): інакше finally чи
    # Health-watchdog за осиротілим маркером запустили б службу, яку
    # Maintenance не зупиняла. Збій запису маркера не фатальний (WARNING):
    # graceful finally її вже не запускає.
    param(
        [string]$Key,
        [string]$Name,
        [string]$Reason
    )
    $serviceWasRunning[$Key] = $false
    foreach ($intentEntry in @($quiescenceServices | Where-Object { [string]$_.Name -ieq $Name })) { $intentEntry.RestartIntent = $false }
    if (-not $script:quiescenceMarkerWrittenThisRun) { return }
    try {
        [void](Write-BRAVOServiceQuiescenceState `
            -Owner 'BRAVO_MAINTENANCE' `
            -Services $quiescenceServices `
            -LogFile ([string]$LOG_FILE) `
            -RestartSuppressed:([bool]$script:quiescenceMarkerSuppressedForRestore) `
            -StartTypeSnapshot $script:startTypeSnapshot)
        Write-Log -Message "Намір перезапуску служби $Name знято з ownership-маркера: $Reason (#360)" -Level "INFO"
    } catch {
        Write-Log -Message "Не вдалося зняти намір перезапуску служби $Name з ownership-маркера ($Reason) (#360): $($_.Exception.Message) — при жорсткому перериванні прогону Health-watchdog може її запустити" -Level "WARNING"
    }
}

function Clear-BRAVOMaintenancePausedServiceRestartIntent {
    # #360: призупинену службу Maintenance не зупиняє й не запускає. Якщо в неї
    # був намір перезапуску (працювала на старті), його знято: інакше
    # Health-watchdog за осиротілим маркером запустив би призупинену службу.
    param(
        [string]$Key,
        [string]$Name,
        [string]$Status
    )
    if ($Status -notin @('Paused', 'PausePending', 'ContinuePending') -or -not $serviceWasRunning[$Key]) { return }
    Revoke-BRAVOMaintenanceServiceRestartIntent -Key $Key -Name $Name -Reason "службу призупинено (стан: $Status)"
}

function Complete-BRAVOMaintenanceServiceStop {
    # #360: підсумок операції зупинки для lifecycle-контракту. Призупинена
    # служба втрачає намір перезапуску. Намір, записаний Confirm-контрактом
    # саме для цієї зупинки, знімається, якщо Invoke-ServiceStateChange не
    # надсилав Stop-Service (успішно чи ні): служба зупинилася сама (напр. невдалий старт зі
    # StartPending), Maintenance її не зупиняла й не повинна запускати.
    param(
        [string]$Key,
        [string]$Name,
        [object]$Result
    )
    Clear-BRAVOMaintenancePausedServiceRestartIntent -Key $Key -Name $Name -Status ([string]$Result.FinalStatus)
    # Незалежно від Success: і після таймауту чи помилки операції служба, якій
    # Maintenance не надсилала Stop-Service, може зупинитися сама — тоді
    # finally чи watchdog запустили б її без підстав.
    if ($serviceIntentPromotedAtStop[$Key] -and $serviceWasRunning[$Key] -and
        -not [bool]$Result.StateChangeIssued) {
        Revoke-BRAVOMaintenanceServiceRestartIntent -Key $Key -Name $Name -Reason 'служба зупинилася сама до того, як Maintenance її зупинила'
    }
    $serviceIntentPromotedAtStop[$Key] = $false
}

function Confirm-BRAVOMaintenanceServiceStopContract {
    # #360: lifecycle-інваріант — службу зупиняють лише тоді, коли чинний
    # ownership-маркер уже містить її з наміром перезапуску. $true = можна
    # зупиняти. Утримувана служба без наміру (зупинена на старті), яка зараз
    # активна (її запустив SCM/recovery/інший актор), отримує намір ДО
    # зупинки: маркер перезаписується; збій запису — fail-closed, службу не
    # зупиняємо. Служба поза маркером (запущена вже після його запису в
    # не-restore прогоні) не зупиняється: зупинка лишила б її лежати без
    # контракту, а її журнали пропускаються за фактичним станом (WARNING).
    param(
        [string]$Key,
        [string]$Name,
        [string]$Status
    )
    $serviceIntentPromotedAtStop[$Key] = $false
    if ([string]::IsNullOrEmpty($Status) -or $Status -eq 'Stopped') { return $false }
    if ($null -ne $suppressedQuiescenceMarker) {
        Write-Log -Message "Служба $Name у стані $Status — Maintenance її не зупиняє: чинний маркер обірваної реставрації (restartSuppressed) не можна перезаписати" -Level "WARNING"
        return $false
    }
    if ($Status -notin @('Running', 'StartPending', 'StopPending') -or
        ($Status -eq 'StopPending' -and -not $serviceWasRunning[$Key])) {
        # Призупинена (Paused/PausePending/ContinuePending) служба не
        # зупиняється незалежно від наміру: зупинка й перезапуск перетворили б
        # паузу оператора на Running. StopPending без наміру зупиняється сама,
        # без контракту на перезапуск. Стан зберігається, як і до #360.
        Write-Log -Message "Служба $Name у стані $Status — Maintenance її не зупиняє, стан збережено (#360)" -Level "INFO"
        Clear-BRAVOMaintenancePausedServiceRestartIntent -Key $Key -Name $Name -Status $Status
        return $false
    }
    if (@($script:quiescedServiceNames | Where-Object { [string]$_ -ieq $Name }).Count -eq 0) {
        Write-Log -Message "Службу $Name (стан: $Status) запущено вже після запису ownership-маркера — вона поза lifecycle-контрактом цього прогону, тому Maintenance її не зупиняє (#360)" -Level "WARNING"
        return $false
    }
    # Сюди без наміру доходить лише Running/StartPending (див. перевірку вище).
    if (-not $serviceWasRunning[$Key]) {
        $intentEntries = @($quiescenceServices | Where-Object { [string]$_.Name -ieq $Name })
        foreach ($intentEntry in $intentEntries) { $intentEntry.RestartIntent = $true }
        try {
            [void](Write-BRAVOServiceQuiescenceState `
                -Owner 'BRAVO_MAINTENANCE' `
                -Services $quiescenceServices `
                -LogFile ([string]$LOG_FILE) `
                -RestartSuppressed:([bool]$script:quiescenceMarkerSuppressedForRestore) `
                -StartTypeSnapshot $script:startTypeSnapshot)
        } catch {
            foreach ($intentEntry in $intentEntries) { $intentEntry.RestartIntent = $false }
            $errorMsg = "Службу $Name (стан: $Status) не зупинено: не вдалося записати намір її перезапуску в ownership-маркер (#360): $($_.Exception.Message)"
            Write-Log -Message "ПОМИЛКА: $errorMsg" -Level "ERROR"
            Send-SlackAlert -Message $errorMsg -IsCritical
            $script:criticalErrorOccurred = $true
            return $false
        }
        $serviceWasRunning[$Key] = $true
        $serviceIntentPromotedAtStop[$Key] = $true
        Write-Log -Message "Службу $Name запущено після початкового знімка (стан: $Status) — намір перезапуску записано в ownership-маркер до її зупинки (#360)" -Level "INFO"
    }
    $script:maintenanceServiceStopAttempted = $true
    return $true
}

function Get-BRAVOMaintenancePreArchiveBarrierPlan {
    # #360/#287: підготовка бар'єра перед before-архівом. Утримувану службу,
    # яку запустили вже після зупинки, Maintenance зупиняє сама — тією самою
    # канонічною операцією, що й у фазі зупинки: спершу
    # Confirm-BRAVOMaintenanceServiceStopContract (намір перезапуску в
    # маркері ДО зупинки), потім Invoke-ServiceStateChange (власний таймаут
    # для кожної служби, очікування StartPending). Не пропущена контрактом
    # служба в бар'єр не передається (інакше він зупинив би її без наміру),
    # а ContractFailures скасовує реставрацію fail-closed. Бар'єр
    # Confirm-BRAVOServicesQuiesced лишається останньою перевіркою (без
    # власної зупинки: активна служба для нього — порушник).
    $contractFailures = @()
    $stoppedAgain = @()
    foreach ($managedService in $maintenanceManagedServices) {
        if (-not $managedService.Enabled -or
            @($script:quiescedServiceNames | Where-Object { [string]$_ -ieq $managedService.Name }).Count -eq 0) { continue }
        $barrierService = Get-Service -Name $managedService.Name -ErrorAction SilentlyContinue
        if (-not $barrierService) {
            # Стан невідомий — не «зупинена»: реставрацію скасовано fail-closed.
            $contractFailures += "$($managedService.Name): стан служби не прочитано (#360)"
            continue
        }
        $serviceStatus = [string]$barrierService.Status
        if ([string]::IsNullOrEmpty($serviceStatus) -or $serviceStatus -eq 'Stopped') { continue }
        if (-not (Confirm-BRAVOMaintenanceServiceStopContract `
                    -Key $managedService.Key `
                    -Name $managedService.Name `
                    -Status $serviceStatus)) {
            $contractFailures += "$($managedService.Name): стан $serviceStatus, Maintenance її не зупиняє (#360)"
            continue
        }
        $serviceResult = Invoke-ServiceStateChange `
            -Name $managedService.Name `
            -DesiredStatus Stopped `
            -TimeoutSeconds $ServiceStopTimeoutSeconds `
            -PollIntervalSeconds $ServicePollIntervalSeconds `
            -Force
        Complete-BRAVOMaintenanceServiceStop -Key $managedService.Key -Name $managedService.Name -Result $serviceResult
        if ($serviceResult.Success) {
            # Служба, що зупинилась сама (без Stop-Service), не «зупинена повторно».
            if ($serviceResult.StateChangeIssued) { $stoppedAgain += $managedService.Name }
        } elseif ([string]$serviceResult.FinalStatus -in @('Paused', 'PausePending', 'ContinuePending')) {
            # Призупинену службу бар'єр теж не зупиняє — реставрацію скасовано.
            $contractFailures += "$($managedService.Name): $($serviceResult.Error)"
        }
        # Не зупинилась з іншої причини — бар'єр нижче зафіксує її як порушника.
    }
    if ($stoppedAgain.Count -gt 0) {
        Write-Log -Message "Перед архівацією повторно зупинено служби, запущені після зупинки Maintenance (SCM autostart/recovery/інший актор): $($stoppedAgain -join ', ')" -Level "WARNING"
        # Крок [3/8] уже звітував про фазу зупинки (зокрема SKIPPED, коли на
        # той момент усі служби стояли), тому зупинку бар'єром фіксує окремий
        # результат: консоль, підсумок і фінальне сповіщення бачать її (#360).
        Write-BRAVOMaintenanceOperation `
            -Name 'Повторна зупинка служб перед архівацією' `
            -Status 'WARN' `
            -Details "зупинено: $($stoppedAgain -join ', ')"
    }
    $barrierNames = @($script:quiescedServiceNames | Where-Object {
            $barrierName = [string]$_
            @($contractFailures | Where-Object { $_.StartsWith($barrierName + ':', [StringComparison]::OrdinalIgnoreCase) }).Count -eq 0
        })
    return [pscustomobject]@{
        BarrierNames = @($barrierNames)
        ContractFailures = @($contractFailures)
    }
}

# Зупинка BRAVO Web -> exchangAPI -> BRAVO (Bis перед BRAVO, #316) під
# lifecycle-контрактом ownership-маркера (#360) — BRAVO.Maintenance.ServiceCycle.ps1.
Invoke-BRAVOMaintenanceServiceStopSequence `
    -ServiceSet $maintenanceServiceSet `
    -ConfirmStopContract { param($Key, $Name, $Status) Confirm-BRAVOMaintenanceServiceStopContract -Key $Key -Name $Name -Status $Status } `
    -CompleteStop { param($Key, $Name, $Result) Complete-BRAVOMaintenanceServiceStop -Key $Key -Name $Name -Result $Result } `
    -CloseModelClientsWhenBravoDisabled $restoreOnDisabledBravo `
    -StopTimeoutSeconds $ServiceStopTimeoutSeconds `
    -PollIntervalSeconds $ServicePollIntervalSeconds

Write-BRAVOMaintenanceStep `
    -Name 'Зупинка служб' `
    -Status (Get-BRAVOMaintenanceStepStatus `
        -CriticalBefore $stopServicesCriticalBefore `
        -WarningsBefore $stopServicesWarningsBefore -ErrorsBefore $stopServicesErrorsBefore `
        -Skipped:(-not $stopServicesRequired -and -not $script:maintenanceServiceStopAttempted -and
            $script:BRAVOWarningCount -eq $stopServicesWarningsBefore -and
            $script:criticalErrorOccurred -eq $stopServicesCriticalBefore))

# ===== ОПЕРАЦІЇ ПІСЛЯ ЗУПИНКИ СЕРВІСІВ =====
Write-BRAVOProgressPhase -Phase 'Реставрація моделі' -PercentComplete 35
$restoreCriticalBefore = $script:criticalErrorOccurred
$restoreWarningsBefore = $script:BRAVOWarningCount
$restoreErrorsBefore = $script:BRAVOErrorLogCount
$restoreStepReported = $false
# Ініціалізується безумовно (не лише всередині бар'єрів нижче) — інакше під
# Set-StrictMode посилання на неї у fallback Details ('Реставрація моделі')
# кидає виняток, коли до бар'єрів узагалі не доходимо ($shouldRestore=false
# від самого початку, або службу BRAVO не вдалося зупинити).
$restorePostponedByWindowClosing = $false
# Знімок ДО restore-сесії — той самий безумовний-ініт ідіом, що вище: без
# цього снепшоту retention-гейт нижче (§9 задачі) не зможе відрізнити збій
# САМЕ цієї restore-сесії від збою якоїсь незалежної Trace-операції, що теж
# використовує ці два прапорці через Invoke-CommandWithLog.
$restoreArchiveFailedBefore = $script:restoreArchiveFailed
$restoreIntegrityFailedBefore = $script:restoreIntegrityFailed
$restoreSessionUnsafeForRetention = $false
# Компактні деталі кроку/сповіщення (task item 13) — безумовний-ініт, щоб
# Details нижче лишався валідним, навіть якщо repair цього циклу взагалі не
# запускався.
$restoreBravocmdExitCode = $null
$restoreRemovedByRepairCount = 0
$restoreCriticalCount = 0
$restoreRollbackStatus = 'NOT REQUIRED'
$restoreMainModelValid = $true
# true = реставрацію скасовано ДО bravocmd через збій переведення
# ownership-маркера в suppressed (fail-closed, критична помилка вже
# зарапортована в місці скасування).
$restoreAbortedBeforeDestructivePhase = $false
# true = скасування саме через клієнт BIS, відкритий під час архівації моделі.
$restoreAbortedByReopenedClient = $false
# true = реставрацію скасовано безпосередньо перед bravocmd.exe, бо повторне
# читання стану (бар'єр 2, #476) показало, що слот уже виконано чи заблоковано
# іншим прогоном. Це не збій: bravocmd.exe не викликався, модель не торкнута,
# прапорці помилок не виставляються.
$restoreVetoedBeforeBravocmd = $false
# true = невдалу спробу цієї restore-сесії вже пораховано обліком
# (Invoke-BRAVORestoreAttemptFailureAccounting); catch не додає другу (#477).
$restoreFailureAccounted = $false
# Текст INFO про реставрацію при Disabled (#321); заповнюється лише після
# УСПІШНОЇ реставрації — збій реставрації визначає статус сам по собі.
$restoreDisabledBravoInfo = $null
# Базові лічильники етапу «Обробка trace і логів» — до розгалуження за
# станом служби: підсумок етапу друкується в усіх гілках, зокрема й тоді,
# коли BRAVO зупинити не вдалося. Тут лише ІНІЦІАЛІЗАЦІЯ (щоб під
# Set-StrictMode змінні існували в кожній гілці рендеру); справжній зріз
# знімається безпосередньо перед фазою обробки логів — див. нижче.
$logsCriticalBefore = $script:criticalErrorOccurred
$logsWarningsBefore = $script:BRAVOWarningCount
$logsErrorsBefore = $script:BRAVOErrorLogCount
$bravoStatus = if ($BravoMaintenanceEnabled -or $restoreOnDisabledBravo) { [string](Get-Service -Name $BravoServiceName).Status } else { 'Unavailable' }
# #287: реставрація й обробка trace — лише над фактично ЗУПИНЕНОЮ службою
# (StartPending/StopPending — служба ще працює з файлами). Призупинену
# оператором (Paused) службу Maintenance не зупиняє (#360), а обробку
# trace, як і до #360, вона не блокує.
# Один знімок дозволу на файлові операції BRAVO для обох фаз нижче
# (реставрація, потім trace): між ними тепер стоїть перевірка розмірів .md,
# і обидві гілки мусять бачити той самий стан служби.
$bravoFilePhaseAllowed = (($BravoMaintenanceEnabled -or $restoreOnDisabledBravo) -and $bravoStatus -in @('Stopped', 'Paused'))
if ($bravoFilePhaseAllowed) {
    # P0 TOCTOU barrier 1 (перед входом у restore sequence): $shouldRestore
    # обчислений задовго до цього місця (до Enter-BRAVOMaintenanceOperationLock,
    # тобто до OperationLockWaitMinutes очікування, і до зупинки служб вище)
    # — вікно могло вже закритися. Переоцінюємо ЗАРАЗ, а не довіряємо
    # старому знімку. Барʼєром не обмежуються -ForceRestore і boot-recovery
    # профілю робочого часу ($bootRestoreIgnoresWindow) — для них вікно не
    # є умовою легітимності операції.
    if ($shouldRestore -and -not $ForceRestore -and -not $bootRestoreIgnoresWindow -and
        -not (Test-BRAVORestoreExecutionStillAllowed `
            -WindowStart $parsedRestoreWindowStart -WindowEnd $parsedRestoreWindowEnd `
            -ForceRestore $ForceRestore)) {
        $restorePostponedByWindowClosing = $true
        $shouldRestore = $false
        Write-Log -Message (
            "Реставрацію відкладено: вікно $RestoreWindowStart-$RestoreWindowEnd закрилося під час " +
            "очікування lock/підготовки (заплановано було: $restoreReason). Плановий слот лишається " +
            "непозначеним як виконаний — наступний плановий Maintenance повторить спробу в межах вікна."
        ) -Level "WARNING"
    }
    if ($shouldRestore) {
        try {
            Write-Log -Message "==="
            Write-Log -Message "=== РЕСТАВРАЦІЯ МОДЕЛІ ==="
            Write-Log -Message "MODEL: base=$MODEL_PROJECT_PATH, directory=$MODEL_PATH, name=$MODEL_NAME, mainModelFile=$MAIN_MODEL_FILE" -Level "DEBUG"

            # before-CSV — невідʼємна частина реставрації: її self-валідація
            # (Compare-FileSizes нижче) виконується ЗАВЖДИ, незалежно від
            # окремого прапорця -DisableSizeCheck (той керує лише кроком
            # Check-MdFileSizes «.md > ліміт»). Без цього знімка перерваний/
            # провальний repair неможливо відрізнити від пошкодження.
            Write-Log -Message "Збереження розмірів файлів перед реставрацією..." -Level "INFO"
            # Той самий обхід провайдерного шару PowerShell, що й у
            # Check-MdFileSizes. EnumerateFiles не пропускає приховані й
            # системні файли, тому фільтруємо їх самі — Get-BRAVOFiles
            # без -Force теж їх виключав.
            $modelSizeDirectoryInfo = New-Object System.IO.DirectoryInfo($MODEL_PATH)
            $initialSizes = $modelSizeDirectoryInfo.EnumerateFiles('*', [System.IO.SearchOption]::AllDirectories) |
                Where-Object {
                    ($_.Attributes -band ([IO.FileAttributes]::Hidden -bor [IO.FileAttributes]::System)) -eq 0
                } |
                ForEach-Object {
                    [PSCustomObject]@{
                        RelativePath = Get-BRAVOModelRelativePath -FullName $_.FullName -RootPath $MODEL_PATH
                        SizeBytes = $_.Length
                    }
                }

            # Запис без BOM
            $utf8NoBom = New-Object System.Text.UTF8Encoding $false
            $csvData = $initialSizes | ConvertTo-Csv -NoTypeInformation
            [System.IO.File]::WriteAllLines($SIZES_FILE, $csvData, $utf8NoBom)

            Write-Log -Message "Розміри файлів збережено: $SIZES_FILE" -Level "SUCCESS"

            # Архівація перед реставрацією
            $beforeArchivePath = Join-Path $ARC_DIR $ARCH_NAME1
            $beforeHashPath = "$beforeArchivePath.sha512"
            if (Test-Path -LiteralPath $beforeHashPath -PathType Leaf) {
                Remove-Item -LiteralPath $beforeHashPath -Force -ErrorAction Stop
                Write-Log "Видалено попередній hash-файл перед повторним створенням архіву: $beforeHashPath" -Level "WARNING"
            }
            # Повторно, бо між першою перевіркою і цим місцем минають закриття
            # BIS і зупинка служб. До плану бар'єра: той може записати маркер.
            $preArchiveSuppressedMarker = Get-BRAVOMaintenanceSuppressedMarker
            if ($null -ne $preArchiveSuppressedMarker) { throw $preArchiveSuppressedMarker.Message }
            # #297: жорстка перевірка ДО before-архіву. Служба, яку SCM
            # (Delayed Start) чи recovery action підняв після зупинки, до
            # утримання або попри його збій, зупиняється знову — архів іще
            # не почато, тож це безпечно. Не вдалося утримати/зупинити —
            # реставрація скасовується fail-closed (модель не торкнута).
            # #360/#287: повторна зупинка під lifecycle-контрактом — див.
            # Get-BRAVOMaintenancePreArchiveBarrierPlan. Сам бар'єр служби більше
            # не зупиняє: його Stop-Service обійшов би контракт маркера (служба
            # лишилась би зупиненою без наміру перезапуску). Служба, яку
            # запустили вже після плану, — порушник, реставрацію скасовано
            # fail-closed. Утримання Disabled, як і раніше, перезастосовується.
            $preArchivePlan = Get-BRAVOMaintenancePreArchiveBarrierPlan
            $preArchiveContractFailures = @($preArchivePlan.ContractFailures)
            $preArchiveBarrierNames = @($preArchivePlan.BarrierNames)
            $preArchiveHold = Confirm-BRAVOServicesQuiesced `
                -ServiceNames @() `
                -Snapshot $script:startTypeSnapshot `
                -StopRunning `
                -StopTimeoutSeconds $ServiceStopTimeoutSeconds `
                -PollIntervalSeconds $ServicePollIntervalSeconds
            $preArchiveQuiescence = Confirm-BRAVOServicesQuiesced `
                -ServiceNames $preArchiveBarrierNames
            $preArchiveQuiescenceOk = $preArchiveQuiescence.Ok -and $preArchiveHold.Ok -and
                ($script:startModeSuppressionFailures.Count -eq 0) -and
                ($preArchiveContractFailures.Count -eq 0)
            $arcArgs = $arcCommonParams + @($beforeArchivePath, "$MODEL_PATH\*")
            if ($preArchiveQuiescenceOk) {
                $exitCode = Invoke-CommandWithLog `
                    -Command $ARC_PATH `
                    -Arguments $arcArgs `
                    -Description "Архівація моделі перед реставрацією" `
                    -StandardInputText $script:ArchivePassword
            } else {
                $exitCode = $null
            }

            if (-not $preArchiveQuiescenceOk) {
                $errorMsg = "Реставрацію скасовано ДО архівації: не гарантовано, що служби не працюють під час реставрації (#297): $(@($preArchiveQuiescence.Offenders + $preArchiveHold.Offenders + $script:startModeSuppressionFailures + $preArchiveContractFailures) -join '; '). Модель не торкнута."
                Write-Log -Message "ПОМИЛКА: $errorMsg" -Level "ERROR"
                Send-SlackAlert -Message $errorMsg -IsCritical
                $script:criticalErrorOccurred = $true
                $script:restoreArchiveFailed = $true
            } elseif ($exitCode -ne 0) {
                $exitDescription = Get-BRAVOSevenZipExitCodeDescription -ExitCode $exitCode
                $errorMsg = "Архівація моделі перед реставрацією не вдалася! Код 7-Zip: $exitCode — $exitDescription. Реставрація скасована."
                Write-Log -Message "ПОМИЛКА: $errorMsg" -Level "ERROR"
                Send-SlackAlert -Message $errorMsg -IsCritical
                $script:criticalErrorOccurred = $true
                $script:restoreArchiveFailed = $true
            } elseif (-not (Verify-Backup -SevenZipPath $ARC_PATH -ArchivePath $beforeArchivePath)) {
                $errorMsg = "Архів моделі перед реставрацією не пройшов перевірку (7z t або SHA512). Реставрація скасована. Архів залишено для діагностики: $beforeArchivePath"
                Write-Log -Message "ПОМИЛКА: $errorMsg" -Level "ERROR"
                Send-SlackAlert -Message $errorMsg -IsCritical
                $script:criticalErrorOccurred = $true
                $script:restoreIntegrityFailed = $true
            } else {
                Write-Log -Message "Архів моделі перед реставрацією створено та перевірено -> $beforeArchivePath" -Level "SUCCESS"

                # P0 TOCTOU barrier 2 (point-of-no-return): останній момент
                # перед ДЕСТРУКТИВНИМ bravocmd.exe. Barrier 1 (перед входом у
                # цю послідовність) не покриває час самої архівації моделі
                # перед реставрацією (7-Zip на великій моделі може тривати
                # довго) — вікно могло закритися саме тут. Барʼєром не
                # обмежуються -ForceRestore і boot-recovery профілю робочого
                # часу ($bootRestoreIgnoresWindow).
                #
                # #476: той самий бар'єр перечитує й СТАН реставрації (маркер,
                # restore state, ліміт, квота): за час архівації моделі інший
                # прогін міг виконати слот чи вичерпати ліміт. Знімок рахується
                # заново з тих самих заморожених часових вхідних і порівнюється зі
                # знімком ДО lock; лише в бік заборони. -ForceRestore не обмежується.
                $preDestructiveRestoreSnapshot = Get-BRAVOMaintenanceRestoreDecisionSnapshot `
                    -Purpose 'PreDestructive' `
                    -ScheduledOccurrence $scheduledOccurrence `
                    -ScheduledMarkerFile $scheduledMarkerFile `
                    -TodayMarkerFile $MARKER_FILE `
                    -IsRestoreDay ([bool]$isRestoreDay) `
                    -IsAfterRestoreTime ([bool]$isAfterRestoreTime) `
                    -RestoreWindowOpen ([bool]$restoreWindowOpen) `
                    -BootRestoreIgnoresWindow ([bool]$bootRestoreIgnoresWindow) `
                    -ForceRestore ([bool]$ForceRestore) `
                    -BravoMaintenanceEnabled ([bool]$BravoMaintenanceEnabled) `
                    -BravoServiceDisabled ([bool]$BravoServiceDisabledBySystem) `
                    -Limit $RestoreRollbackRetryLimit
                $preDestructiveVeto = Get-BRAVOMaintenanceRestoreSnapshotVeto `
                    -Before $preLockRestoreSnapshot -After $preDestructiveRestoreSnapshot -ForceRestore ([bool]$ForceRestore)
                if (-not $bootRestoreIgnoresWindow -and
                    -not (Test-BRAVORestoreExecutionStillAllowed `
                        -WindowStart $parsedRestoreWindowStart -WindowEnd $parsedRestoreWindowEnd `
                        -ForceRestore $ForceRestore)) {
                    $restorePostponedByWindowClosing = $true
                    $exitCode = $null
                    Write-Log -Message (
                        "Реставрацію скасовано безпосередньо перед bravocmd.exe: вікно " +
                        "$RestoreWindowStart-$RestoreWindowEnd закрилося під час архівації моделі перед " +
                        "реставрацією. bravocmd.exe НЕ викликано; архів перед реставрацією збережено: " +
                        "$beforeArchivePath. Плановий слот лишається непозначеним як виконаний — " +
                        "наступний плановий Maintenance повторить спробу в межах вікна."
                    ) -Level "WARNING"
                } elseif (-not $ForceRestore -and $preDestructiveVeto.Veto) {
                    $restoreVetoedBeforeBravocmd = $true
                    $exitCode = $null
                    Write-Log -Message (
                        "Реставрацію скасовано безпосередньо перед bravocmd.exe: стан реставрації змінився " +
                        "під час архівації моделі ($($preDestructiveVeto.ShortReason)). bravocmd.exe НЕ викликано; " +
                        "модель не торкнута; архів перед реставрацією збережено: $beforeArchivePath."
                    ) -Level "WARNING"
                } else {
                    # Suppressed-фаза (quiescence): на час деструктивного
                    # bravocmd маркер перемикається в suppressed — якщо процес
                    # загине ЖОРСТКО посеред реставрації, Health-watchdog НЕ
                    # підніме служби поверх напіввідновленої моделі, а лише
                    # дасть CRITICAL-алерт про ручне відновлення (та сама
                    # семантика, що маркер DataRestore). Збій suppression =
                    # реставрація НЕ починається (fail-closed: модель ще не
                    # торкнута, збереження поточного стану безпечне).
                    $quiescenceSuppressionReady = $true
                    # #297: ОСТАННЯ перевірка безпосередньо перед bravocmd.
                    # Утримання Disabled закриває вікно (запуск неможливий),
                    # а тут перевіряємо, що воно ще діє й жодна служба не
                    # піднялась за час багатохвилинного before-архіву. Служба
                    # запущена => before-архів міг бути неконсистентним, а
                    # bravocmd працював би під живою службою: НЕ повторюємо
                    # зупинку мовчки, а скасовуємо fail-closed (модель
                    # ще не торкнута). Залишкове вікно: від цієї перевірки
                    # до старту bravocmd — лише для актора, що спершу змінить
                    # start type (потрібні права адміністратора).
                    $preRestoreQuiescence = Confirm-BRAVOServicesQuiesced `
                        -ServiceNames $script:quiescedServiceNames `
                        -Snapshot $script:startTypeSnapshot
                    if (-not $preRestoreQuiescence.Ok) {
                        $quiescenceSuppressionReady = $false
                        $restoreAbortedBeforeDestructivePhase = $true
                        $exitCode = $null
                        $errorMsg = "Реставрацію скасовано перед bravocmd.exe (#297): під час before-архіву службу запущено або утримання від автостарту перестало діяти: $($preRestoreQuiescence.Offenders -join '; '). bravocmd.exe НЕ викликано; модель не торкнута; архів перед реставрацією збережено: $beforeArchivePath"
                        Write-Log -Message "ПОМИЛКА: $errorMsg" -Level "ERROR"
                        Send-SlackAlert -Message $errorMsg -IsCritical
                        $script:criticalErrorOccurred = $true
                        $script:restoreArchiveFailed = $true
                    }
                    # Клієнти BIS: ворота (#316) відпрацювали до зупинки служб, а
                    # архівація моделі могла тривати довго. Перевірка стоїть ДО
                    # suppression і write-ahead: маркер лишається з правом
                    # автостарту, а лічильник спроб не зростає.
                    if ($quiescenceSuppressionReady -and -not (Test-BRAVOMaintenanceClientsStillClosed)) {
                        $quiescenceSuppressionReady = $false
                        $restoreAbortedBeforeDestructivePhase = $true
                        $restoreAbortedByReopenedClient = $true
                        $exitCode = $null
                    }
                    if ($quiescenceSuppressionReady) {
                        try {
                            if ($script:quiescenceMarkerWrittenThisRun) {
                                [void](Set-BRAVOServiceQuiescenceRestartSuppressed)
                            } else {
                                # -ForceRestore, коли зупиняти й утримувати нічого (усі служби
                                # Disabled): маркера ще немає, а без нього обірвана реставрація
                                # не лишила б сліду.
                                $quiescenceServices = @(@{ Name = $BravoServiceName; RestartIntent = $false })
                                [void](Write-BRAVOServiceQuiescenceState `
                                    -Owner 'BRAVO_MAINTENANCE' `
                                    -Services $quiescenceServices `
                                    -LogFile ([string]$LOG_FILE) `
                                    -RestartSuppressed)
                                $script:quiescenceMarkerWrittenThisRun = $true
                            }
                            $script:quiescenceMarkerSuppressedForRestore = $true
                        } catch {
                            # Маркер, записаний саме тут, міг лягти на диск до збою:
                            # модель не торкнута, тож сліду аварії лишати не можна
                            # (Clear прибирає лише власний маркер).
                            if (-not $script:quiescenceMarkerWrittenThisRun) {
                                try { [void](Clear-BRAVOServiceQuiescenceState) } catch { Write-Log -Message "Не вдалося прибрати ownership-маркер: $($_.Exception.Message)" -Level "WARNING" }
                            }
                            $quiescenceSuppressionReady = $false
                            $restoreAbortedBeforeDestructivePhase = $true
                            $exitCode = $null
                            $errorMsg = "Реставрацію скасовано перед bravocmd.exe: не вдалося перевести ownership-маркер у suppressed (жорстке переривання посеред реставрації призвело б до автостарту служб поверх напіввідновленої моделі): $($_.Exception.Message). Модель не торкнута; архів перед реставрацією збережено: $beforeArchivePath"
                            Write-Log -Message "ПОМИЛКА: $errorMsg" -Level "ERROR"
                            Send-SlackAlert -Message $errorMsg -IsCritical
                            $script:criticalErrorOccurred = $true
                            $script:restoreArchiveFailed = $true
                        }
                    }
                    # #438 (P1-3): write-ahead лічильника спроби — атомарно, в
                    # той самий BRAVO_RESTORE_STATE.json, НЕПОСЕРЕДНЬО перед
                    # деструктивним bravocmd. Жорстке переривання, bravocmd
                    # exit != 0 без відкату чи не готовий after-архів після цієї
                    # точки лишаються в лічильнику (чистий результат його
                    # скидає). Збій запису = реставрація НЕ починається
                    # (модель ще не торкнута). Примусовий шлях write-ahead не
                    # пише: оператор присутній і ліміт його не обмежує.
                    if ($quiescenceSuppressionReady -and -not $ForceRestore) {
                        try {
                            $restoreAttemptBegin = Register-BRAVORestoreAttemptBegin `
                                -ScheduledOccurrence $scheduledOccurrence -Reason $restoreReason -Limit $RestoreRollbackRetryLimit
                            Write-Log -Message "Лічильник спроби реставрації записано перед bravocmd.exe (write-ahead): спроба $($restoreAttemptBegin.Count) з $RestoreRollbackRetryLimit до блокування автоматичних повторів." -Level "INFO"
                        } catch {
                            $quiescenceSuppressionReady = $false
                            $restoreAbortedBeforeDestructivePhase = $true
                            $exitCode = $null
                            $errorMsg = "Реставрацію скасовано перед bravocmd.exe (Issue #438): не вдалося атомарно записати лічильник спроби (write-ahead) у BRAVO_RESTORE_STATE.json: $($_.Exception.Message). bravocmd.exe НЕ викликано; модель не торкнута; архів перед реставрацією збережено: $beforeArchivePath"
                            Write-Log -Message "ПОМИЛКА: $errorMsg" -Level "ERROR"
                            Send-SlackAlert -Message $errorMsg -IsCritical
                            $script:criticalErrorOccurred = $true
                            $script:restoreArchiveFailed = $true
                            # #438 (P3-3): модель не торкнута, а маркер уже
                            # переведено в suppressed — повертаємо право
                            # автостарту (no-op, якщо маркер не suppressed).
                            # Менша й безпечніша зміна, ніж переставляти
                            # write-ahead ПЕРЕД suppression: тоді збій
                            # suppression лишав би лічильник збільшеним без
                            # жодної спроби bravocmd.
                            Restore-BRAVOMaintenanceQuiescenceAutostart
                        }
                    }
                    if ($quiescenceSuppressionReady) {
                        # #477: від цієї миті деструктив ПОЧАТО, а цілісність моделі
                        # НЕ доведено — аж до результату Invoke-BRAVOModelRestoreRecovery
                        # (він поверне true лише з доведеною цілісністю). Виняток
                        # посеред цієї фази (Invoke-CommandWithLog, recovery, після-
                        # архівація) тоді не лишить прапорець у хибному true: служби
                        # не стартують над напіввідновленою моделлю (fail-closed).
                        $script:restoreDestructiveStarted = $true
                        $script:modelIntegrityEstablished = $false
                        # Виконання реставрації через bravocmd.exe (як в еталоні)
                        $restoreArgs = @("r", "null", $MODEL_PROJECT_PATH)
                        # Без суфікса продукту в описі: проєкт моделі може бути
                        # будь-яким (назва деривується з bravo.ini MODEL=), тож
                        # операторський підстатус показує фактичне ім'я моделі.
                        $bravocmdOutcome = @{ Started = $true; ExitConfirmed = $true; ProcessId = $null }
                        $exitCode = Invoke-CommandWithLog -Command $BRAVOCMD_PATH -Arguments $restoreArgs -Description "Виконання реставрації моделі ($MODEL_NAME)" -ProcessOutcome $bravocmdOutcome
                        $restoreBravocmdExitCode = $exitCode
                        $script:restoreBravocmdStillRunning = -not [bool]$bravocmdOutcome.ExitConfirmed
                    }
                }

                if ($restorePostponedByWindowClosing -or $restoreAbortedBeforeDestructivePhase -or $restoreVetoedBeforeBravocmd) {
                    # bravocmd не викликаний (пауза через вікно чи вето за станом
                    # реставрації — не помилка; скасування через suppression уже
                    # зарапортоване вище як критичне), маркер/state не пишуться, гілки exitCode
                    # -eq/-ne 0 нижче свідомо не виконуються (exitCode -eq
                    # $null для обох).
                } else {
                    # bravocmd викликано (не пауза/скасування): результат
                    # обробляє єдина функція відновлення, яка САМА вирішує, чи
                    # потрібен відкат — за фактичним станом моделі, а не лише за
                    # кодом виходу. Перерваний/провальний repair (exit≠0) тепер
                    # теж проходить перевірку й, за потреби, відкат (раніше він
                    # лишав модель без перевірки й без відкату).
                    $restoreBravocmdSucceeded = ($exitCode -eq 0)
                    if ($restoreBravocmdSucceeded) {
                        Write-Log -Message "bravocmd.exe завершено, код 0. Перевірка результату repair..." -Level "INFO"
                    } elseif (-not $bravocmdOutcome.Started) {
                        Write-Log -Message "bravocmd.exe не запустився — модель він не змінював. Перевірка стану моделі..." -Level "WARNING"
                    } elseif ($bravocmdOutcome.ExitConfirmed) {
                        Write-Log -Message "bravocmd.exe завершено з кодом $exitCode — реставрацію не підтверджено. Перевірка стану моделі..." -Level "WARNING"
                    }

                    # Hint головної моделі — від канонічного $MAIN_MODEL_FILE тим
                    # самим правилом Get-BRAVOModelRelativePath, що й writer
                    # before-CSV (покриває MODEL= у підкаталозі). Якщо .md не під
                    # $MODEL_PATH — hint не передаємо: строгий режим (будь-який
                    # відсутній файл критичний).
                    $mainModelRelativeHint = Get-BRAVOModelRelativePath -FullName $MAIN_MODEL_FILE -RootPath $MODEL_PATH
                    if ([string]::IsNullOrWhiteSpace($mainModelRelativeHint) -or
                        $mainModelRelativeHint -ieq $MAIN_MODEL_FILE) {
                        Write-Log -Message ("Головна модель '$MAIN_MODEL_FILE' не знаходиться в каталозі MODEL " +
                            "'$MODEL_PATH'; перевірка виконується у строгому режимі (будь-який відсутній файл критичний)") -Level "WARNING"
                        $mainModelRelativeHint = $null
                    }

                    if ($null -ne $RestoreSmallFileThreshold.InvalidValue) {
                        Write-Log -Message ("Некоректне значення Restore.IntegritySmallFileThresholdBytes " +
                            "'$($RestoreSmallFileThreshold.InvalidValue)' (очікується ціле число байт від 0 до 104857600); " +
                            "використано типовий поріг $($RestoreSmallFileThreshold.ThresholdBytes) байт") -Level "WARNING"
                    }
                    Write-Log -Message ("Поріг малого файлу для перевірки розмірів MODEL: " +
                        "$($RestoreSmallFileThreshold.ThresholdBytes) байт (менші файли критичні лише при зникненні або обнуленні)") -Level "INFO"

                    # Механізм перевірки+відкату — невідʼємна частина реставрації,
                    # виконується завжди (незалежно від -DisableSizeCheck).
                    $recovery = Invoke-BRAVOModelRestoreRecovery `
                        -BravocmdExitCode $exitCode `
                        -BravocmdStarted ([bool]$bravocmdOutcome.Started) `
                        -BravocmdExitConfirmed ([bool]$bravocmdOutcome.ExitConfirmed) `
                        -BravocmdProcessId ([string]$bravocmdOutcome.ProcessId) `
                        -BeforeFile $SIZES_FILE `
                        -ModelPath $MODEL_PATH `
                        -MainModelRelativePath $mainModelRelativeHint `
                        -BeforeArchivePath "$ARC_DIR\$ARCH_NAME1" `
                        -ARC_PATH $ARC_PATH `
                        -MinSizeBytes 2048 `
                        -SmallFileThresholdBytes $RestoreSmallFileThreshold.ThresholdBytes
                    $restoreRemovedByRepairCount = $recovery.RemovedByRepairCount
                    $restoreCriticalCount = $recovery.CriticalCount
                    $restoreMainModelValid = $recovery.MainModelValid
                    $restoreRollbackStatus = $recovery.RollbackStatus
                    $script:modelIntegrityEstablished = $recovery.IntegrityEstablished

                    # Модель консистентна (repair ok / ціла після переривання /
                    # успішний відкат) — повертаємо watchdog право автостарту.
                    if ($recovery.IntegrityEstablished) {
                        Restore-BRAVOMaintenanceQuiescenceAutostart
                    }

                    # Справжній успіх лише коли bravocmd завершився 0 І модель
                    # консистентна БЕЗ відкату (repair дійсно вдався).
                    $restoreTrulySucceeded = (
                        $restoreBravocmdSucceeded -and
                        -not $recovery.HasCriticalChanges -and
                        $recovery.IntegrityEstablished
                    )

                    if ($restoreTrulySucceeded) {
                        $restoreCompletedAt = Get-Date
                        # Валідація пройдена — лише тепер репарацію можна
                        # вважати успішною.
                        $removedByRepairSuffix = if ($restoreRemovedByRepairCount -gt 0) {
                            " (repair прибрав $restoreRemovedByRepairCount сегментних файл(ів), критичних змін немає)"
                        } else {
                            ""
                        }
                        Write-Log -Message "Модель успішно відреставрована$removedByRepairSuffix" -Level "SUCCESS"
                        if ($restoreOnDisabledBravo) {
                            # #321: INFO, не WARNING — оператор сам передав
                            # -ForceRestore і знає, що службу вимкнено; служба
                            # лишається зупиненою й Disabled (її не стартуємо:
                            # serviceWasRunning.Bravo=false, finally нічого не
                            # запускає й не змінює StartupType).
                            $restoreDisabledBravoInfo = "Реставрацію виконано; служба $BravoServiceName має тип Disabled — не запускалась"
                            Write-Log -Message $restoreDisabledBravoInfo -Level "INFO"
                        }

                        # Реставрація успішна, критичних змін немає — модель
                        # консистентна; повертаємо watchdog право автостарту
                        # ЩЕ ДО тривалої архівації після реставрації.
                        Restore-BRAVOMaintenanceQuiescenceAutostart
                        $afterArchivePath = Join-Path $ARC_DIR $ARCH_NAME2
                        $afterHashPath = "$afterArchivePath.sha512"
                        if (Test-Path -LiteralPath $afterHashPath -PathType Leaf) {
                            Remove-Item -LiteralPath $afterHashPath -Force -ErrorAction Stop
                            Write-Log "Видалено попередній hash-файл перед повторним створенням архіву: $afterHashPath" -Level "WARNING"
                        }
                        $arcArgs = $arcCommonParams + @($afterArchivePath, "$MODEL_PATH\*")
                        $exitCode = Invoke-CommandWithLog `
                            -Command $ARC_PATH `
                            -Arguments $arcArgs `
                            -Description "Архівація моделі після реставрації" `
                            -StandardInputText $script:ArchivePassword
                        $afterArchiveReady = (
                            $exitCode -eq 0 -and
                            (Verify-Backup -SevenZipPath $ARC_PATH -ArchivePath $afterArchivePath)
                        )
                        if ($afterArchiveReady) {
                            Write-Log -Message "Архів моделі після реставрації створено та перевірено -> $afterArchivePath" -Level "SUCCESS"
                        } else {
                            $failureDetail = if ($exitCode -eq 0) {
                                "створення завершилося кодом 0, але перевірка 7z t або SHA512 не пройдена"
                            } else {
                                $exitDescription = Get-BRAVOSevenZipExitCodeDescription -ExitCode $exitCode
                                "код 7-Zip: $exitCode — $exitDescription"
                            }
                            $errorMsg = "Архів моделі після реставрації не готовий: $failureDetail. Маркер успішної реставрації не створено."
                            Write-Log -Message "ПОМИЛКА: $errorMsg" -Level "ERROR"
                            Send-SlackAlert -Message $errorMsg -IsCritical
                            $script:criticalErrorOccurred = $true
                            $script:restoreArchiveFailed = $true
                            # #438 (P1-3): слот не закрито (маркер/Succeeded не
                            # створюються) — без обліку така ніч повторювалась би
                            # щоночі без ліміту. Це спроба, що не завершилась чистим
                            # результатом.
                            # Прапорець — ДО виклику: виняток із хвоста обліку не має
                            # призвести до другого обліку (скидання ліміту спроб).
                            $restoreFailureAccounted = $true
                            [void](Invoke-BRAVORestoreAttemptFailureAccounting `
                                -ScheduledOccurrence $scheduledOccurrence -Fingerprint 'CLASS:AFTER-ARCHIVE-NOT-READY' `
                                -ForceRestore ([bool]$ForceRestore) -Reason $restoreReason -Limit $RestoreRollbackRetryLimit)
                        }
                        
                        # Створення маркера ЛИШЕ при успішній реставрації без критичних змін
                        if ($afterArchiveReady -and -not $ForceRestore) {
                            $temporaryMarkerFile = "$MARKER_FILE.tmp"
                            $markerEncoding = New-Object System.Text.UTF8Encoding($false)
                            [System.IO.File]::WriteAllText(
                                $temporaryMarkerFile,
                                "Реставрація виконана $NOW`r`n",
                                $markerEncoding
                            )
                            Move-Item `
                                -LiteralPath $temporaryMarkerFile `
                                -Destination $MARKER_FILE `
                                -Force `
                                -ErrorAction Stop
                            Write-BRAVORestoreState -ScheduledOccurrence $scheduledOccurrence -Status 'Succeeded' -Reason $restoreReason
                            Write-Log -Message "Створено маркерний файл: $MARKER_FILE" -Level "SUCCESS"
                        } elseif ($afterArchiveReady -and $ForceRestore) {
                            # Примусова реставрація свідомо НЕ закриває плановий
                            # слот (маркер і Status='Succeeded' лишаються за
                            # автоматичним шляхом), але СПОЖИВАЄ тижневу квоту:
                            # модель уже реставрували, тож наступний плановий
                            # слот пропускається. Записуємо саме той слот, який
                            # покрито, — наступний після поточного.
                            $forcedCoversSlot = $scheduledOccurrence.AddDays(7)
                            Write-BRAVORestoreForcedOutcome -CoveredSlot $forcedCoversSlot -CompletedAt ([datetime]::Now)
                            Write-Log -Message (
                                "Примусова реставрація виконана успішно: плановий слот " +
                                "$($forcedCoversSlot.ToString('yyyy-MM-dd HH:mm')) буде пропущено " +
                                "(автоматична реставрація — не частіше разу на тиждень)."
                            ) -Level "INFO"
                        }
                    } else {
                        # Реставрація НЕ успішна: bravocmd перервано/впав, або
                        # repair дав критичні зміни (виконано/спробувано відкат).
                        # after-архів і маркер успіху НЕ створюються.
                        $script:restoreFailed = $true
                        $script:criticalErrorOccurred = $true
                        if ($recovery.IntegrityEstablished) {
                            # Модель консистентна (ціла після переривання або
                            # успішно відкочена) — служби можна піднімати.
                            # Категоризація коду виходу: це саме RestoreFailed
                            # (43), а не LocalArchiveFailed(40)/IntegrityTest(41).
                            # Ті два прапорці тут хибно виставлені як побічний
                            # ефект: Invoke-CommandWithLog ставить
                            # restoreArchiveFailed на будь-який ненульовий код
                            # (вбитий bravocmd), а Compare-FileSizes —
                            # restoreIntegrityFailed на первинних критичних
                            # змінах ДО відкату. Фінальний стан — відновлено й
                            # консистентно, тож скидаємо їх і лишаємо лише
                            # restoreFailed(43). before-архів створено успішно
                            # (інакше до цієї гілки не дійшли б), тож справжнього
                            # LocalArchiveFailed тут бути не може.
                            $script:restoreArchiveFailed = $false
                            $script:restoreIntegrityFailed = $false
                            $stateSuffix = if ($restoreRollbackStatus -eq 'SUCCESS') {
                                'модель відновлено з before-архіву'
                            } else {
                                'модель не постраждала'
                            }
                            Write-Log -Message "Реставрація не завершилась успішно (bravocmd exit=$restoreBravocmdExitCode, rollback=$restoreRollbackStatus); $stateSuffix. Архів до реставрації збережено: $ARC_DIR\$ARCH_NAME1. after-архів і маркер успіху не створюються." -Level "ERROR"
                            Send-SlackAlert -Message "Реставрація не завершилась успішно, але модель консистентна ($stateSuffix). Плановий слот не позначено виконаним." -IsCritical
                        } else {
                            # Цілісність НЕ встановлено (відкат провалився або
                            # before-архів невалідний) — служби НЕ піднімати
                            # (гейт нижче), потрібне ручне відновлення.
                            # CRITICAL-алерт уже надіслано у Invoke-BRAVOModelRestoreRecovery.
                            # Код завершення — RestoreFailed (43), а не 40: ненульовий
                            # код bravocmd.exe виставляє restoreArchiveFailed як побічний
                            # ефект Invoke-CommandWithLog (а в Resolve-BRAVOExitCode
                            # 40 стоїть вище за 43), хоча before-архів створено успішно.
                            # Повертаємо ОБИДВА прапорці до значень ДО сесії. Compare-FileSizes
                            # /відкат виставляють restoreIntegrityFailed (41) ще до провалу
                            # відкату (CRITICAL-алерти вже надіслано), а Resolve-BRAVOExitCode
                            # перевіряє 40 -> 41 -> 43: без скидання найнебезпечніший стан
                            # (модель не верифіковано, служби утримано, маркер suppressed)
                            # звітувався б як 41, тоді як OPERATIONS і catch-шлях (#477) кажуть
                            # 43. Справжній 41 лишається, лише коли деструктивну фазу
                            # не було розпочато.
                            $script:restoreArchiveFailed = $restoreArchiveFailedBefore
                            $script:restoreIntegrityFailed = $restoreIntegrityFailedBefore
                            Write-Log -Message "Реставрація провалилась і цілісність моделі НЕ встановлено (rollback=$restoreRollbackStatus). Служби BRAVO не піднімаються — потрібне ручне відновлення з $ARC_DIR\$ARCH_NAME1." -Level "ERROR"
                        }
                        # #438 (P1-1/P1-3): КОЖНА невдала спроба після початку
                        # деструктивного кроку підтверджує свій клас збою (набір
                        # критичних файлів без розмірів, або причина для ранніх
                        # виходів порівняння / bravocmd exit != 0 без відкату /
                        # збою відкату). Write-ahead уже порахував спробу; тут
                        # лише уточнюється клас. Збій запису лічильника не
                        # змінює код завершення (43 лишається за restoreFailed).
                        $restoreFailureClass = Get-BRAVORestoreAttemptFailureClass `
                            -BravocmdExitCode ([int]$restoreBravocmdExitCode) `
                            -RollbackStatus ([string]$restoreRollbackStatus) `
                            -HasCriticalChanges ([bool]$recovery.HasCriticalChanges) `
                            -IntegrityEstablished ([bool]$recovery.IntegrityEstablished) `
                            -CriticalFiles @($recovery.CriticalFiles) `
                            -FailureClass ([string]$recovery.FailureClass)
                        # Прапорець — ДО виклику (див. вище): другий облік недопустимий.
                        $restoreFailureAccounted = $true
                        [void](Invoke-BRAVORestoreAttemptFailureAccounting `
                            -ScheduledOccurrence $scheduledOccurrence -Fingerprint $restoreFailureClass `
                            -ForceRestore ([bool]$ForceRestore) -Reason $restoreReason -Limit $RestoreRollbackRetryLimit)
                    }
                }
            }
        }
        catch {
            $restoreExceptionText = $_.Exception.Message
            # #477: виняток ПІСЛЯ запуску bravocmd.exe, коли цілісність моделі не
            # встановлено, — не збій архівації (40), а невірифікована деструктивна
            # фаза: модель може бути напіввідновленою. Класифікує чиста функція.
            $restoreExceptionDisposition = Get-BRAVORestoreExceptionDisposition `
                -DestructiveStarted ([bool]$script:restoreDestructiveStarted) `
                -IntegrityEstablished ([bool]$script:modelIntegrityEstablished) `
                -AlreadyAccounted ([bool]$restoreFailureAccounted) `
                -ArchiveFailedBefore ([bool]$restoreArchiveFailedBefore) `
                -IntegrityFailedBefore ([bool]$restoreIntegrityFailedBefore)
            if ($restoreExceptionDisposition.Unverified) {
                # Прапорці — першими, ще до обліку: збій обліку не повинен
                # змінити код завершення. Прапорці архіву/цілісності повертаються
                # до значень ДО сесії (побічні ефекти Invoke-CommandWithLog), тож
                # код — RestoreFailed (43). Рекавері тут не викликається: стан
                # моделі невідомий, служби не стартують, quiescence-маркер лишається
                # suppressed (Restore-BRAVOMaintenanceQuiescenceAutostart не викликається).
                $script:restoreFailed = $true
                $script:criticalErrorOccurred = $true
                $script:restoreArchiveFailed = $restoreExceptionDisposition.RestoreArchiveFailed
                $script:restoreIntegrityFailed = $restoreExceptionDisposition.RestoreIntegrityFailed
                if ($null -ne $restoreExceptionDisposition.AccountingFingerprint) {
                    # Прапорець — ДО виклику: виняток із хвоста обліку (лог/алерт)
                    # не має призвести до другого обліку (скидання ліміту спроб).
                    $restoreFailureAccounted = $true
                    [void](Invoke-BRAVORestoreAttemptFailureAccounting `
                        -ScheduledOccurrence $scheduledOccurrence -Fingerprint 'CLASS:EXCEPTION-AFTER-BRAVOCMD' `
                        -ForceRestore ([bool]$ForceRestore) -Reason $restoreReason -Limit $RestoreRollbackRetryLimit)
                }
                $errorMsg = "КРИТИЧНО: виняток після запуску bravocmd.exe (деструктивна фаза реставрації): $restoreExceptionText. Цілісність моделі НЕ перевірено — служби BRAVO не стартують (fail-closed), quiescence-маркер лишається suppressed. Потрібне ручне відновлення MODEL з before-архіву $ARC_DIR\$ARCH_NAME1."
                Write-Log -Message "ПОМИЛКА: $errorMsg" -Level "ERROR"
                Send-SlackAlert -Message $errorMsg -IsCritical
            } else {
                $errorMsg = "Критична помилка під час реставрації: $restoreExceptionText"
                Write-Log -Message "ПОМИЛКА: $errorMsg" -Level "ERROR"
                Send-SlackAlert -Message $errorMsg -IsCritical
                $script:criticalErrorOccurred = $true
                $script:restoreArchiveFailed = $true
            }
        }
        # Retention-гейт (task item 9): знімок ДО/ПІСЛЯ (той самий ідіом, що
        # $restoreCriticalBefore/$restoreWarningsBefore вище) — а не сирі
        # поточні значення прапорців, бо ті самі два прапорці також
        # виставляє незалежна Trace-архівація через Invoke-CommandWithLog
        # (напр. рядок ~3315). Розширювати гейт на такі несуміжні збої не
        # потрібно — лише на збій САМЕ цієї restore-сесії.
        # Умова обчислюється всередині if ($shouldRestore) — додатковий
        # $shouldRestore тут завжди був true.
        # #477: невірифікована деструктивна фаза (цілісність моделі не
        # встановлено) теж небезпечна для retention — навіть коли прапорці
        # архіву/цілісності повернуто до значень ДО сесії (код 43).
        $restoreSessionUnsafeForRetention = (
            ($script:restoreArchiveFailed -and -not $restoreArchiveFailedBefore) -or
            ($script:restoreIntegrityFailed -and -not $restoreIntegrityFailedBefore) -or
            (-not $script:modelIntegrityEstablished) -or
            # BIS могла писати під час архівації: цей before-архів не має витіснити
            # старіші точки. Окремо від restoreArchiveFailed, бо той змінив би код 60.
            $restoreAbortedByReopenedClient
        )
        # Компактні деталі кроку (task item 13) — повний файловий список
        # лишається лише в Write-Log/Send-SlackAlert вище (authoritative log).
        $restoreStepDetails = $restoreReason
        if ($null -ne $restoreBravocmdExitCode) {
            $mainModelStatusText = if ($restoreMainModelValid) { 'OK' } else { 'FAIL' }
            $restoreStepDetails += (
                " | bravocmd exit=$restoreBravocmdExitCode | RemovedByRepair=$restoreRemovedByRepairCount " +
                "| Critical=$restoreCriticalCount | Rollback=$restoreRollbackStatus | MainModel=$mainModelStatusText"
            )
        }
        if ($null -ne $restoreDisabledBravoInfo) {
            $restoreStepDetails += " | $restoreDisabledBravoInfo"
        }
        if ($restoreVetoedBeforeBravocmd) {
            $restoreStepDetails += " | скасовано перед bravocmd: $($preDestructiveVeto.ShortReason)"
        }
        if ($restoreAbortedByReopenedClient) {
            $restoreStepDetails += " | скасовано перед bravocmd: BIS знову відкрито"
        }
        Write-BRAVOMaintenanceStep `
            -Name 'Реставрація моделі' `
            -Status (Get-BRAVOMaintenanceStepStatus `
                -CriticalBefore $restoreCriticalBefore `
                -WarningsBefore $restoreWarningsBefore -ErrorsBefore $restoreErrorsBefore) `
            -Details $restoreStepDetails
        $restoreStepReported = $true
    }

}
elseif ($BravoMaintenanceEnabled -or $restoreOnDisabledBravo) {
    # #321: Disabled-служба, що фактично працює (тип запуску змінили, не
    # зупинивши її), реставрацію не отримує — модель під живим процесом
    # не торкаємо; fail-closed, як і для ввімкненої служби.
    $errorMsg = "Сервіс $($BravoServiceName) все ще працює. Операції з файлами пропущено."
    Write-Log -Message $errorMsg -Level "ERROR"
    Send-SlackAlert -Message $errorMsg -IsCritical
    $script:criticalErrorOccurred = $true
}

# Реставрація моделі — стабільний крок [4/8], завжди рендериться, і має
# рендеритись ДО «Перевірка розмірів .md» [5/8] і «Обробка trace і логів»
# [6/8] — той самий порядок, що в затвердженому operator contract,
# незалежно від того, чи справді
# виконувалась реставрація цього прогону. Сюди потрапляємо, якщо основна
# гілка ($shouldRestore, вище) її не надрукувала — з трьох причин,
# які варто розрізняти в Details:
# - вікно закрилося під час очікування lock/підготовки (Barrier 1) — було
#   заплановано, безпечно відкладено, наступний плановий прогін повторить;
# - $shouldRestore було true, але службу BRAVO не вдалося зупинити —
#   заплановане й невиконане, а не «не настав час»;
# - $shouldRestore було false від самого початку — реставрація цього
#   прогону не планувалась взагалі (dev.15: раніше цей випадок не
#   рендерив крок взагалі, номер кроку "з'їдався").
# dev.15 (виправлення порядку): цей fallback раніше стояв ПІСЛЯ рендеру
# «Обробка trace і логів» нижче — коли $shouldRestore=false (типовий
# щоденний прогін без запланованої реставрації), Logs встигав зайняти
# номер [5/8], а Restore-SKIPPED зсувався на [6/8], міняючи затверджений
# порядок місцями. Переміщено вище рендеру Logs, щоб порядок номерів
# лишався стабільним у БУДЬ-якому сценарії.
if ($restoreBlockedBySuppressedMarker) {
    Write-BRAVOMaintenanceStep `
        -Name 'Реставрація моделі' `
        -Status $(if ($ForceRestore) { 'FAIL' } else { 'SKIPPED' }) `
        -Details 'не розпочато: попередню реставрацію обірвано, MODEL не підтверджено (OPERATIONS.md, код 43)'
    $restoreStepReported = $true
}
if (-not $restoreStepReported) {
    Write-BRAVOMaintenanceStep `
        -Name 'Реставрація моделі' `
        -Status 'SKIPPED' `
        -Details $(
            if ($restorePostponedByWindowClosing) { 'вікно закрилося під час очікування lock/підготовки' }
            elseif ($restoreVetoedAfterLockReason) { "скасовано після lock: $($restoreVeto.ShortReason)" }
            elseif ($shouldRestore) { 'службу BRAVO не було зупинено' }
            elseif ($weeklyRestoreQuotaConsumed) { 'цього тижня вже виконано примусову' }
            else { 'не заплановано на цей запуск' }
        )
}

# ===== ПЕРЕВІРКА РОЗМІРІВ ФАЙЛІВ .md =====
# Виконується ПІСЛЯ реставрації: bravocmd repair штатно стискає .md
# (реальний прогін: 1,64 ГБ до реставрації -> 1,21 ГБ після), тож знімок
# до неї давав хибну тривогу «.md > ліміт» про файл, який реставрація
# щойно зменшила. Зменшення файлу тут не тривога; зниклий чи обнулений
# після repair файл ловить самоперевірка реставрації (Compare-FileSizes).
Write-BRAVOProgressPhase -Phase 'Перевірка розмірів .md' -PercentComplete 55
$checkSizeCriticalBefore = $script:criticalErrorOccurred
$checkSizeWarningsBefore = $script:BRAVOWarningCount
$checkSizeErrorsBefore = $script:BRAVOErrorLogCount
# dev.15: крок завжди рендериться (стабільна нумерація [N/8]) — SKIPPED
# 'вимкнено', коли перевірку розмірів вимкнено, а не пропуск номера кроку.
if ($script:BRAVOMaintenanceCheckSizeStepEnabled) {
    $checkSizeDetails = [string](Check-MdFileSizes -MODEL_PATH $MODEL_PATH -MAX_MD_FILE_SIZE $MAX_MD_FILE_SIZE -ExcludePatterns $MD_FILE_SIZE_EXCLUSIONS |
            Select-Object -Last 1)
    Write-BRAVOMaintenanceStep `
        -Name 'Перевірка розмірів .md' `
        -Status (Get-BRAVOMaintenanceStepStatus `
            -CriticalBefore $checkSizeCriticalBefore `
            -WarningsBefore $checkSizeWarningsBefore -ErrorsBefore $checkSizeErrorsBefore) `
        -Details $checkSizeDetails
} else {
    Write-BRAVOMaintenanceStep `
        -Name 'Перевірка розмірів .md' `
        -Status 'SKIPPED' `
        -Details 'вимкнено'
}

# Обробка Trace належить лише до компонента основної служби BRAVO.
#
# Зріз лічильників пересвіжується САМЕ ТУТ, після реставрації і перевірки
# розмірів .md: початкова ініціалізація вище знімається ДО них, тому
# критична помилка реставрації опинялася "новою" для цього етапу і
# фарбувала його в FAIL. Реальний HOST-11 негативний прогін 19:48
# (bravocmd вбито -> exit 43) показав [6/8] FAIL з деталями
# "оброблено файлів: 2" — тобто етап відпрацював, а червоним був через
# чужу помилку. Статус етапу мусить відображати ЙОГО ВЛАСНИЙ результат.
$logsCriticalBefore = $script:criticalErrorOccurred
$logsWarningsBefore = $script:BRAVOWarningCount
$logsErrorsBefore = $script:BRAVOErrorLogCount
if ($bravoFilePhaseAllowed) {
    Write-BRAVOProgressPhase -Phase 'Обробка trace і логів' -PercentComplete 60
}
# Trace BRAVO, журнали exchangAPI, Apache і BRAVO Web — лише над фактично
# зупиненими службами (BRAVO.Maintenance.ServiceCycle.ps1). Лічильники
# повертаються в змінні прогону й тоді, коли обробка обірвалась винятком.
$serviceLogCounters = @{
    TraceOutputProcessed = $traceOutputProcessed
    TraceOutputProcessedCount = $traceOutputProcessedCount
    ExchangeApiLogsFoundCount = $exchangAPILogsFoundCount
    ExchangeApiLogsProcessedCount = $exchangAPILogsProcessedCount
    WebApacheLogsProcessedCount = $webApacheLogsProcessedCount
    WebWwwLogsProcessedCount = $webWwwLogsProcessedCount
}
try {
    Invoke-BRAVOMaintenanceServiceLogProcessing `
        -ServiceSet $maintenanceServiceSet `
        -TraceAllowed $bravoFilePhaseAllowed `
        -WebLogsEnabled $ApacheEnabled `
        -Counters $serviceLogCounters
} finally {
    $traceOutputProcessed = $serviceLogCounters.TraceOutputProcessed
    $traceOutputProcessedCount = $serviceLogCounters.TraceOutputProcessedCount
    $exchangAPILogsFoundCount = $serviceLogCounters.ExchangeApiLogsFoundCount
    $exchangAPILogsProcessedCount = $serviceLogCounters.ExchangeApiLogsProcessedCount
    $webApacheLogsProcessedCount = $serviceLogCounters.WebApacheLogsProcessedCount
    $webWwwLogsProcessedCount = $serviceLogCounters.WebWwwLogsProcessedCount
}

# Підсумковий рядок етапу — поза блоком BRAVO Web. Раніше він стояв
# усередині нього, тому на інсталяції без Apache етап «Обробка trace і
# логів» щоразу друкувався як SKIPPED «службу BRAVO не було зупинено»,
# хоча trace і exchangAPI щойно успішно оброблені.
# dev.15: крок завжди рендериться (стабільна нумерація [N/8]); окремий
# SKIPPED 'вимкнено', коли компонент BRAVO взагалі вимкнено.
if (-not $script:BRAVOMaintenanceLogsStepEnabled) {
    Write-BRAVOMaintenanceStep `
        -Name 'Обробка trace і логів' `
        -Status 'SKIPPED' `
        -Details 'вимкнено'
} elseif (($BravoMaintenanceEnabled -or $restoreOnDisabledBravo) -and $bravoStatus -notin @('Stopped', 'Paused')) {
    # Заплановане й невиконане, а не «не настав час»: службу BRAVO не
    # вдалося зупинити, тому жодного журналу не чіпали.
    Write-BRAVOMaintenanceStep `
        -Name 'Обробка trace і логів' `
        -Status 'SKIPPED' `
        -Details 'службу BRAVO не було зупинено'
} else {
    $processedLogCounts = $traceOutputProcessedCount +
        $exchangAPILogsProcessedCount +
        $webApacheLogsProcessedCount +
        $webWwwLogsProcessedCount
    $logsStepStatus = Get-BRAVOMaintenanceStepStatus `
        -CriticalBefore $logsCriticalBefore `
        -WarningsBefore $logsWarningsBefore -ErrorsBefore $logsErrorsBefore
    # Без слова про збій рядок «❌ Trace — оброблено файлів: 3» читався як успіх.
    $logsStepDetails = @(
        if ($logsStepStatus -eq 'FAIL') { 'помилка обробки, перевірте журнал' }
        if ($logsStepStatus -eq 'WARN') { 'є попередження, перевірте журнал' }
        if ($processedLogCounts -gt 0) { "оброблено файлів: $processedLogCounts" }
    ) -join '; '
    Write-BRAVOMaintenanceStep `
        -Name 'Обробка trace і логів' `
        -Status $logsStepStatus `
        -Details $logsStepDetails
}

} finally {
Write-BRAVOProgressPhase -Phase 'Відновлення стану служб' -PercentComplete 75
$restoreServicesCriticalBefore = $script:criticalErrorOccurred
$restoreServicesWarningsBefore = $script:BRAVOWarningCount
$restoreServicesErrorsBefore = $script:BRAVOErrorLogCount
Write-Log -Message "==="
Write-Log -Message "=== ВІДНОВЛЕННЯ ПОЧАТКОВОГО СТАНУ СЛУЖБ ==="
# Ownership-маркер можна прибрати лише коли ВСІ старти нижче успішні;
# інакше він лишається, і Health-watchdog доспробує підняти служби.
$serviceRestartFailed = $false

# Fail-closed гейт (інваріант 07): якщо після ДЕСТРУКТИВНОЇ фази реставрації
# цілісність моделі НЕ встановлено (перерваний repair без успішного відкату
# чи невалідний before-архів) — служби BRAVO НЕ піднімаємо, щоб не подавати
# неперевірену/пошкоджену модель. Маркер quiescence лишається suppressed
# ($serviceRestartFailed=$true нижче не дає його прибрати), тож Health-watchdog
# служби теж не підніме, лише алертитиме — до ручного відновлення оператором.
if (-not $script:modelIntegrityEstablished) {
    $errorMsg = "Служби BRAVO НЕ піднято: цілісність моделі не встановлено після перерваної реставрації — потрібне ручне відновлення з before-архіву ($ARC_DIR\$ARCH_NAME1)."
    Write-Log -Message "ПОМИЛКА: $errorMsg" -Level "ERROR"
    Send-SlackAlert -Message $errorMsg -IsCritical
    $script:criticalErrorOccurred = $true
    $serviceRestartFailed = $true
}

# #297: повернути ТОЧНІ початкові типи запуску (включно з Delayed Start) —
# ПЕРЕД стартом служб (Disabled блокує Start-Service). Лише коли цілісність
# моделі встановлена: інакше служби свідомо лишаються Disabled разом із
# suppressed-маркером (інакше SCM підняв би їх на пошкодженій моделі при
# наступному boot) — початкові типи лишаються в маркері для ручного
# відновлення. Збій відновлення = $serviceRestartFailed (маркер лишається,
# Health-watchdog / наступний прогін повторить).
if ($script:modelIntegrityEstablished -and $script:startTypeSnapshot.Count -gt 0) {
    $startModeRestore = Restore-BRAVOServiceStartTypeSnapshot -Snapshot $script:startTypeSnapshot
    if (@($startModeRestore.Failed).Count -gt 0) {
        $errorMsg = "Не вдалося повернути початкові типи запуску служб після реставрації (#297): $(@($startModeRestore.Failed) -join '; '). Службу, яку не вимикав оператор, поверніть вручну: sc config <служба> start= auto|delayed-auto|demand"
        Write-Log -Message "ПОМИЛКА: $errorMsg" -Level "ERROR"
        Send-SlackAlert -Message $errorMsg -IsCritical
        $script:criticalErrorOccurred = $true
        $serviceRestartFailed = $true
        $script:startModeRestoreIncomplete = $true
    } else {
        Write-Log -Message "Початкові типи запуску служб повернуто (#297): $(@($startModeRestore.Restored) -join ', ')" -Level "INFO"
    }
    if (@($startModeRestore.Foreign).Count -gt 0) {
        Write-Log -Message "Тип запуску не повернуто — його змінив оператор під час прогону: $(@($startModeRestore.Foreign) -join '; ')" -Level "WARNING"
    }
} elseif ($script:startTypeSnapshot.Count -gt 0) {
    $startModeHeldMessage = "Служби лишаються Disabled (утримання від автостарту, #297) до ручного відновлення моделі. Початкові типи запуску: $(@($script:startTypeSnapshot | ForEach-Object { '{0}={1}' -f $_.Name, $_.StartMode }) -join ', ') — після відновлення: sc config <служба> start= auto|delayed-auto|demand"
    Write-Log -Message $startModeHeldMessage -Level "WARNING"
    Send-SlackAlert -Message $startModeHeldMessage -IsCritical
}

# Запуск BRAVO -> exchangAPI -> BRAVO Web для служб з наміром перезапуску
# (той самий гейт цілісності моделі) — BRAVO.Maintenance.ServiceCycle.ps1.
$serviceStartOutcome = @{ RestartFailed = $false }
Invoke-BRAVOMaintenanceServiceStartSequence `
    -ServiceSet $maintenanceServiceSet `
    -RestartIntent $serviceWasRunning `
    -TraceConfiguration $traceConfiguration `
    -StartTimeoutSeconds $ServiceStartTimeoutSeconds `
    -PollIntervalSeconds $ServicePollIntervalSeconds `
    -Outcome $serviceStartOutcome
if ($serviceStartOutcome.RestartFailed) {
    # Прогін завершується штатно, лише служба не стартувала: маркер затулив би
    # її від задачі відновлення (OwnedByBravo) до Health, тобто до 4 год (#314).
    # Без маркера вона — впала, і задача повторює запуск за паузами FR-5.
    # Цілісність моделі чи типи запуску не відновлено, задачі немає — маркер
    # лишається Health-watchdog-у.
    if (-not $serviceRestartFailed -and (Test-BRAVOMaintenanceServiceRecoveryTaskReady -SchedulerSettings $schedulerSettings)) {
        Write-Log -Message "Не всі служби запустились — повторні спроби робитиме задача $($schedulerSettings.ServiceRecovery.TaskName)" -Level "WARNING"
    } else {
        $serviceRestartFailed = $true
    }
}
# #314 FR-2/5/6: підсумок і облік спроб запуску впалих служб.
$failedServicesRecoveryText = Complete-BRAVOMaintenanceFailedServiceRecovery -FailedServices $failedServicesAtStart -Outcome $serviceStartOutcome

# Ownership-маркер: прибираємо лише ВЛАСНИЙ (записаний цим прогоном) і
# лише після ПОВНОГО відновлення служб. Чужий/осиротілий маркер від
# попереднього аварійного прогону цей код не чіпає — його опрацьовує
# Health-watchdog. Частковий збій старту → маркер лишається.
if ($script:quiescenceMarkerWrittenThisRun -and -not $serviceRestartFailed) {
    try {
        # Clear захищений: видаляє лише маркер, записаний ЦИМ процесом
        # (pid+processStartTime). Якщо маркер перезаписав інший власник
        # (перетин з DataRestore) — повертає $false і не чіпає чужий.
        $quiescenceMarkerCleared = Clear-BRAVOServiceQuiescenceState
        if (-not $quiescenceMarkerCleared) {
            Write-Log -Message "Ownership-маркер зупинки служб не видалено: він уже належить іншому процесу (перетин власників) — залишено без змін" -Level "WARNING"
        }
    } catch {
        Write-Log -Message "Не вдалося прибрати ownership-маркер зупинки служб: $($_.Exception.Message) — Health-watchdog побачить осиротілий маркер і мовчазної шкоди не буде" -Level "WARNING"
    }
} elseif ($script:quiescenceMarkerWrittenThisRun) {
    Write-Log -Message "Ownership-маркер зупинки служб збережено: не всі служби запустились — Health-watchdog повторить спробу автоматично" -Level "WARNING"
}

Write-BRAVOMaintenanceStep `
    -Name 'Відновлення стану служб' `
    -Status (Get-BRAVOMaintenanceStepStatus `
        -CriticalBefore $restoreServicesCriticalBefore `
        -WarningsBefore $restoreServicesWarningsBefore -ErrorsBefore $restoreServicesErrorsBefore) `
    -Details $failedServicesRecoveryText
}

# dev.15: усе від Range ID до Send-FinalReport раніше не мало жодного
# захисту від винятків — необроблена помилка будь-де в цьому діапазоні
# (Cleanup/Archive-launch/AutoShutdown/Send-FinalReport) пропускала решту
# зовнішнього try (4474) аж до фінального summary й одразу потрапляла у
# зовнішній finally (Wait-BRAVOManualExit, рядок ~5512) — оператор бачив
# останній надрукований крок і одразу "Натисніть будь-яку клавішу...",
# без жодного підсумку. Тепер будь-яка помилка тут логується/позначає
# criticalErrorOccurred, але виконання ГАРАНТОВАНО доходить до обчислення
# exit code і друку фінального summary нижче.
#
# dev.16: $script:currentMaintenanceOperation називає активну операцію
# цього діапазону для catch нижче — щоб повідомлення про необроблену
# помилку називало конкретну дію ("Помилка операції ..."), а не
# generic "Range ID/очистка/BRAVO_ARCHIV/AutoShutdown/фінальний звіт".
# Кожен подальший блок оновлює цю змінну перед своїм початком.
try {

$script:currentMaintenanceOperation = 'Контроль діапазонів ID'
if ($BravoMaintenanceEnabled -and $RangeIdMonitoringEnabled) {
    if ($RangeIdCheckDelaySeconds -gt 0) {
        Start-Sleep -Seconds $RangeIdCheckDelaySeconds
    }
    # dev.14 (round 3): відсутній/непрочитаний/перевищений Range ID —
    # non-blocking WARN, а не критична помилка Maintenance. Test-RangeIdUsage
    # усередині й далі викликає Send-SlackAlert -IsCritical — це навмисно
    # НЕ чіпаємо (delivery severity): -IsCritical гарантує, що сповіщення
    # дійде навіть у NotificationMode=errors_only, і ця частина поведінки
    # незмінна. Але Send-SlackAlert -IsCritical заразом ставить
    # $script:criticalErrorOccurred = $true — а ЦЕ вже execution severity
    # Maintenance (веде до "ПОМИЛКА"/exit 60). Ці два свідомо розв'язані:
    # снепшот/відкат нижче скасовує ЛИШЕ прапорець критичності, і ЛИШЕ якщо
    # саме цей виклик його підняв (якщо він уже був true до виклику —
    # від чогось іншого, — не займаємо його). CriticalErrorsList/сповіщення
    # errors_only Send-SlackAlert формує так само, як і раніше.
    # Якщо службу BRAVO запускав саме цей прогін, файл діапазонів ID може
    # ще не існувати — BRAVO створює його асинхронно після старту. Bounded-
    # очікування (до 30 сек., крок 5 сек.) застосовується ЛИШЕ коли файл
    # відсутній І службу запускали ми: звичайний прогін з наявним файлом не
    # отримує жодної затримки, а прогін без рестарту служби зберігає
    # негайний WARNING, як раніше. Якщо файл так і не з'явився —
    # Test-RangeIdUsage нижче формує рівно один WARNING з текстом таймауту.
    $rangeIdWaitTimeoutSeconds = if ($script:bravoServiceStartedThisRun) { 30 } else { 0 }
    $rangeIdFileAppeared = Wait-BRAVORangeIdLogFile `
        -Path $RangeIdLogPath `
        -TimeoutSeconds $rangeIdWaitTimeoutSeconds
    $rangeIdWaitedForFileSeconds = if (-not $rangeIdFileAppeared -and $rangeIdWaitTimeoutSeconds -gt 0) {
        $rangeIdWaitTimeoutSeconds
    } else {
        0
    }
    $rangeIdWarningsBefore = $script:BRAVOWarningCount
    $rangeIdCriticalBefore = $script:criticalErrorOccurred
    $rangeIdCheckResult = Test-RangeIdUsage -Path $RangeIdLogPath -ThresholdPercent $RangeIdThresholdPercent -WaitedForFileSeconds $rangeIdWaitedForFileSeconds
    $rangeIdHasWarning = $script:BRAVOWarningCount -gt $rangeIdWarningsBefore
    if (-not $rangeIdCriticalBefore -and $script:criticalErrorOccurred) {
        $script:criticalErrorOccurred = $false
    }
    $rangeIdDetail = if (-not $rangeIdHasWarning) {
        $null
    } elseif ($null -ne $rangeIdCheckResult -and -not [string]::IsNullOrWhiteSpace([string]$rangeIdCheckResult.Reason)) {
        [string]$rangeIdCheckResult.Reason
    } else {
        'перевірте лог для деталей'
    }
    Write-BRAVOMaintenanceStep `
        -Name 'Контроль діапазонів ID' `
        -Status $(if ($rangeIdHasWarning) { 'WARN' } else { 'OK' }) `
        -Details $rangeIdDetail
} else {
    # dev.15: крок завжди рендериться (стабільна нумерація [N/8]) — SKIPPED
    # 'вимкнено', коли компонент BRAVO або сам контроль діапазонів вимкнено.
    Write-BRAVOMaintenanceStep `
        -Name 'Контроль діапазонів ID' `
        -Status 'SKIPPED' `
        -Details 'вимкнено'
}

# Порожні каталоги-дати — незалежно від віку: нема чого втрачати, тому
# без ARCHIVE_RETENTION_DAYS-gate. Регресія (2026-09, сервер парку):
# поточна ("5.2.0") модель Trace/exchangAPI/BravoWeb пише лише пласкі
# timestamped-файли — жоден чинний код більше не пише у каталоги-дати
# YYYY-MM-DD, тож щойно така тека спорожніла (увесь вміст архівовано),
# вона гарантовано вже НЕ отримає нового вмісту. Проте
# Get-BRAVOExpiredLogDateDirectories все одно чекала би повні
# ARCHIVE_RETENTION_DAYS (14) днів, перш ніж її прибрати — попри
# відсутність будь-яких даних, які можна втратити. Непорожні
# каталоги-дати лишаються завданням наявного age-gated Compress-OldData-
# шляху (Get-BRAVOExpiredLogDateDirectories нижче за файлом) без змін.
#
# Означення обох функцій навмисно поставлено ПЕРЕД секцією "Первинна
# очистка legacy-артефактів" (нижче) — Invoke-BRAVOLegacySweep викликає
# Remove-BRAVOEmptyLogDateDirectories, а сам Invoke-BRAVOLegacySweep
# виконується топ-рівнево ще ДО фізичного кінця цього файлу; .ps1
# виконується послідовно (не модуль з попереднім парсингом усіх
# function-тверджень), тож функція мусить бути визначена РАНІШЕ за
# перший виклик за порядком виконання, інакше — CommandNotFoundException
# у проді (реальний регрес, знайдений review 5803859, виправлено цим
# переміщенням).
function Get-BRAVOEmptyLogDateDirectories {
    # Enumeration — best-effort: candidate може зникнути між
    # Get-BRAVODirectories і EnumerateFileSystemInfos() (паралельний
    # видалювач/архіватор), або доступ може бути раптово заборонений
    # (ACL/антивірус). EnumerateFileSystemInfos() у такому разі кидає
    # виняток — БЕЗ per-candidate try/catch він вилітав би з усього
    # Where-Object-пайплайна назовні й перетворював чисто best-effort
    # cleanup на critical failure всього прогону Maintenance (P2-2).
    # Непідтверджену порожнечу трактуємо fail-safe: каталог НЕ
    # потрапляє в результат (і, відповідно, не видаляється нижче) —
    # краще пропустити цикл, ніж видалити каталог, що міг щойно
    # отримати новий вміст.
    # $DiscoveredCandidatesOut/$EnumerationWarningsOut (P2-2/P2-3, PR #136
    # review) — необовʼязкові [ref]-виходи для Remove-BRAVOEmptyLogDateDirectories,
    # щоб той міг звести повний структурований результат (скільки
    # каталогів-дат узагалі знайдено ДО спроби enumeration, і скільки з
    # них не вдалося підтвердити) без повторного сканування диска. Основний
    # (позиційний) контракт повернення — масив ПІДТВЕРДЖЕНО порожніх
    # каталогів — лишається незмінним для наявних викликів.
    param([string]$Path, [string]$Label, [ref]$DiscoveredCandidatesOut, [ref]$EnumerationWarningsOut)

    if ([string]::IsNullOrWhiteSpace($Path)) {
        if ($DiscoveredCandidatesOut) { $DiscoveredCandidatesOut.Value = 0 }
        if ($EnumerationWarningsOut) { $EnumerationWarningsOut.Value = 0 }
        return @()
    }
    $labelPrefix = if ([string]::IsNullOrWhiteSpace($Label)) { '' } else { "${Label}: " }
    $candidates = @(Get-BRAVODirectories -Path $Path |
        Where-Object { $_.Name -match '^\d{4}-\d{2}-\d{2}$' })
    if ($DiscoveredCandidatesOut) { $DiscoveredCandidatesOut.Value = $candidates.Count }
    $emptyDirs = New-Object System.Collections.Generic.List[object]
    $enumerationWarnings = 0
    foreach ($candidate in $candidates) {
        try {
            if (@((New-Object System.IO.DirectoryInfo($candidate.FullName)).EnumerateFileSystemInfos()).Count -eq 0) {
                [void]$emptyDirs.Add($candidate)
            }
        } catch {
            Write-Log "${labelPrefix}не вдалося підтвердити порожнечу каталогу $($candidate.FullName): $($_.Exception.Message)" -Level "WARNING"
            $enumerationWarnings++
        }
    }
    if ($EnumerationWarningsOut) { $EnumerationWarningsOut.Value = $enumerationWarnings }
    # .ToArray(), а не @($emptyDirs): той самий PS 5.1 гейт, що
    # Get-BRAVOFileLockingProcesses вище — @() напряму на
    # System.Collections.Generic.List[T] кидає "Argument types do not
    # match" (емпірично відтворено, версія 5.1.26100.9168).
    return $emptyDirs.ToArray()
}

function Remove-BRAVOEmptyLogDateDirectories {
    # Best-effort негайне видалення порожніх каталогів-дат. Некритичний
    # ефект — провал видалення одного каталогу не зупиняє обробку решти
    # й не встановлює $script:criticalErrorOccurred (чиста зручність
    # очищення диска, не data-integrity операція).
    #
    # Повертає структурований результат (P2-3): виклик цієї функції —
    # єдина реальна робота, коли всі дані вже заархівовано і лишилися
    # тільки спорожнілі legacy-каталоги-дати; без цього результату
    # виклик обробляв candidates/Deleted мовчки, і підсумковий крок
    # очистки показував SKIPPED/«даних для очищення немає» попри
    # реальне видалення каталогів з диска.
    param([string]$Path, [string]$Label)

    $discoveredCandidates = 0
    $enumerationWarnings = 0
    $candidates = @(Get-BRAVOEmptyLogDateDirectories -Path $Path -Label $Label `
        -DiscoveredCandidatesOut ([ref]$discoveredCandidates) -EnumerationWarningsOut ([ref]$enumerationWarnings))
    $deleted = New-Object System.Collections.Generic.List[string]
    $deletionWarnings = 0
    foreach ($emptyDir in $candidates) {
        try {
            (New-Object System.IO.DirectoryInfo($emptyDir.FullName)).Delete()
            Write-Log "Порожній legacy-каталог ${Label} видалено: $($emptyDir.FullName)" -Level "INFO"
            [void]$deleted.Add($emptyDir.FullName)
        } catch {
            Write-Log "ПОМИЛКА видалення порожнього каталогу ${Label} $($emptyDir.FullName): $($_.Exception.Message)" -Level "WARNING"
            $deletionWarnings++
        }
    }
    # .ToArray(), а не @($deleted) — той самий PS 5.1 гейт, що вище.
    #
    # DiscoveredCandidates/ConfirmedEmpty/Deleted/EnumerationWarnings/
    # DeletionWarnings (P2-2/P2-3, PR #136 review) — розрізняють "скільки
    # каталогів-дат узагалі знайдено", "скільки з них підтверджено
    # порожніми" і "скільки видалено", а також ДВА типи warnings (не
    # вдалося підтвердити порожнечу vs не вдалося видалити) окремо, щоб
    # обидва типи можна було показати в підсумку очистки. CandidateCount/
    # DeletedCount/DeletedPaths/WarningCount лишаються для зворотної
    # сумісності з наявними викликами (WarningCount — сума обох типів).
    return [pscustomobject]@{
        DiscoveredCandidates = $discoveredCandidates
        ConfirmedEmpty       = $candidates.Count
        Deleted              = $deleted.Count
        EnumerationWarnings  = $enumerationWarnings
        DeletionWarnings     = $deletionWarnings
        CandidateCount       = $candidates.Count
        DeletedCount         = $deleted.Count
        DeletedPaths         = $deleted.ToArray()
        WarningCount         = $enumerationWarnings + $deletionWarnings
    }
}

# ---------------------------------------------------------------------------
# Первинна (одноразова) очистка legacy-артефактів ери ARCHIV_LIMS-предка.
# Маркер-гейтована: виконується РІВНО один раз (перший прогін, де маркер
# ще відсутній), потім ПОСТІЙНО пропускається — на відміну від
# Remove-BRAVOEmptyLogDateDirectories (P2, щопрогінна, без стану), яка
# продовжує діяти завжди. Той самий атомарний GUID-tmp+[IO.File]::Replace
# патерн, що BRAVO_SERVICE_QUIESCENCE.json/BRAVO_VSS_OWNERSHIP.json
# (modules\BRAVO.System\BRAVO.System.psm1) — свідомо самодостатня (без
# залежності від Configuration.Derivation $stateRoot), як і той зразок.
# ---------------------------------------------------------------------------

function Get-BRAVOLegacySweepStatePath {
    $programDataRoot = [Environment]::GetFolderPath('CommonApplicationData')
    if ([string]::IsNullOrWhiteSpace($programDataRoot)) {
        throw 'CommonApplicationData недоступний для legacy-sweep state'
    }
    return Join-Path $programDataRoot 'BRAVO\State\BRAVO_LEGACY_SWEEP_STATE.json'
}

function Get-BRAVOCanonicalBackupRootIdentity {
    # Канонічна ідентичність BackupRoot для прив'язки legacy-sweep
    # маркера (R4-4, PR #136 review, 4-е коло): та сама лексична
    # нормалізація (GetFullPath + TrimEnd + OrdinalIgnoreCase), що вже
    # використовує Test-BRAVODataRestorePathEquals/-PathHasReparseAncestor
    # у BRAVO.DataRestore — відрізняє РІЗНІ корені (root A vs root B) від
    # того самого кореня, лише записаного в іншому лексичному форматі
    # (кінцевий '\', регістр літери диска), без хибного повторного sweep
    # при фактично незмінному корені.
    param([Parameter(Mandatory = $true)][string]$BackupRoot)

    if ([string]::IsNullOrWhiteSpace($BackupRoot)) {
        throw 'BackupRoot не вказано для canonical-ідентичності legacy-sweep'
    }
    $fullPath = [System.IO.Path]::GetFullPath($BackupRoot).TrimEnd('\', '/')
    return [pscustomobject]@{
        Canonical = $fullPath.ToUpperInvariant()
        FullPath  = $fullPath
    }
}

function Write-BRAVOLegacySweepState {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$BackupRoot,
        [string]$SweptBy
    )

    $stateDirectory = Split-Path -Path $Path -Parent
    if (-not [IO.Directory]::Exists($stateDirectory)) {
        [void][IO.Directory]::CreateDirectory($stateDirectory)
    }
    $backupRootIdentity = Get-BRAVOCanonicalBackupRootIdentity -BackupRoot $BackupRoot
    $state = [ordered]@{
        schemaVersion       = 2
        canonicalBackupRoot = $backupRootIdentity.Canonical
        backupRootFullPath  = $backupRootIdentity.FullPath
        sweptAt = (Get-Date).ToString('o')
        sweptBy = [string]$SweptBy
    }
    $temporaryStatePath = Join-Path $stateDirectory ('.BRAVO_LEGACY_SWEEP_{0}.tmp' -f [guid]::NewGuid().ToString('N'))
    $backupStatePath = Join-Path $stateDirectory ('.BRAVO_LEGACY_SWEEP_{0}.bak' -f [guid]::NewGuid().ToString('N'))
    $stateReplaced = $false
    try {
        $json = $state | ConvertTo-Json -Depth 5
        [IO.File]::WriteAllText($temporaryStatePath, $json, (New-Object Text.UTF8Encoding($false)))
        if ([IO.File]::Exists($Path)) {
            # .NET Framework відхиляє null-backup у Replace — тому явний шлях.
            [IO.File]::Replace($temporaryStatePath, $Path, $backupStatePath)
            $stateReplaced = $true
        } else {
            [IO.File]::Move($temporaryStatePath, $Path)
        }
    } finally {
        if ([IO.File]::Exists($temporaryStatePath)) {
            [IO.File]::Delete($temporaryStatePath)
        }
        if ($stateReplaced -and [IO.File]::Exists($backupStatePath)) {
            Remove-Item -LiteralPath $backupStatePath -Force -ErrorAction SilentlyContinue
        }
    }
    return $state
}

function Read-BRAVOLegacySweepState {
    # $null = маркера немає АБО він нечитабельний/пошкоджений/незнайомий
    # schemaVersion (включно з pre-R4-4 schemaVersion=1 маркером, який не
    # містить canonicalBackupRoot). Fail-closed: у ВСІХ цих випадках
    # виклик-сайт трактує це як "вже виметено" (пропустити sweep), НЕ як
    # "повторити sweep" — sweep є одноразовою зручністю очищення диска, не
    # data-integrity операцією; безпечніший режим відмови — не повторювати
    # деструктивну дію при сумніві в стані, а не ризикувати повторним
    # sweep-ом legacy-вмісту, який оператор міг навмисно відновити для
    # інспекції.
    #
    # Порівняння canonicalBackupRoot із ПОТОЧНИМ BackupRoot навмисно НЕ
    # виконується тут — це відповідальність Invoke-BRAVOLegacySweep
    # (R4-4): валідний schemaVersion=2 стан для ІНШОГО кореня має
    # трактуватись як "потрібен новий sweep", а не як "пошкоджений", тому
    # ця функція повертає стан як є, а розрізнення "не для цього кореня"
    # vs "справді нечитабельний" відбувається у виклик-сайту, де відомий
    # актуальний BackupRoot.
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$Path)

    if (-not [IO.File]::Exists($Path)) { return $null }
    try {
        $raw = [IO.File]::ReadAllText($Path, (New-Object Text.UTF8Encoding($false)))
        $state = $raw | ConvertFrom-Json -ErrorAction Stop
        # Схема валідується всередині try: валідний JSON із нечисловим
        # schemaVersion (напр. "abc") кидав би на [int]-касті ПОЗА try —
        # помилковий record у консоль і повернення зіпсованого стану як
        # валідного (code-review 5c14a70, знахідка 1).
        if ($null -eq $state.PSObject.Properties['schemaVersion'] -or [int]$state.schemaVersion -ne 2) { return $null }
        if ($null -eq $state.PSObject.Properties['sweptAt'] -or [string]::IsNullOrWhiteSpace([string]$state.sweptAt)) { return $null }
        if ($null -eq $state.PSObject.Properties['canonicalBackupRoot'] -or [string]::IsNullOrWhiteSpace([string]$state.canonicalBackupRoot)) { return $null }
    } catch {
        return $null
    }
    return $state
}

function Invoke-BRAVOLegacySweep {
    # Одноразове (маркер-гейтоване) best-effort очищення відомих legacy-
    # артефактів ери ARCHIV_LIMS-предка. Виконується ДО фаз Trace/
    # exchangAPI/BravoWeb (нижче), щоб їхнє перше після-оновлення
    # переміщення не наштовхувалось на застарілі сторонні файли. Ніколи
    # не чіпає нічого поза явно переліченими legacy-патернами; ніколи не
    # чіпає поточно-модельний вміст. Провал — WARNING-рівень, некритичний
    # (не встановлює $script:criticalErrorOccurred): це одноразова
    # зручність очищення диска, не операція, від якої залежить
    # коректність/цілісність даних.
    #
    # Непорожні legacy Trace-каталоги-дати СВІДОМО НЕ архівуються тут
    # bypass-ом віку — лишаються для звичайного age-gated
    # Compress-OldData-шляху (той самий принцип обережності, що й у
    # Get-BRAVOEmptyLogDateDirectories/P2): одноразовий bypass поза
    # протестованим Compress-OldData-контуром — саме той вузький виняток,
    # якого застерігають fail-closed-правила проєкту.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$LogDir,
        [Parameter(Mandatory = $true)][string]$TraceDir,
        [Parameter(Mandatory = $true)][string]$StateFilePath,
        [Parameter(Mandatory = $true)][string]$BackupRoot,
        [string]$SweptBy
    )

    # Нульовий структурований результат за замовчуванням (R4-2, PR #136
    # review, 4-е коло) — повертається З УСІХ гілок (early-return на
    # "вже виметено"/"пошкоджений маркер" включно), щоб виклик-сайт міг
    # покладатись на стабільну форму результату незалежно від шляху
    # виконання.
    $dateDirResult = [pscustomobject]@{
        DiscoveredCandidates = 0
        ConfirmedEmpty       = 0
        Deleted              = 0
        EnumerationWarnings  = 0
        DeletionWarnings     = 0
    }

    $backupRootIdentity = Get-BRAVOCanonicalBackupRootIdentity -BackupRoot $BackupRoot

    # Розрізняємо "маркера ще не існувало" (безпечно замітати) від "файл
    # існує, але нечитабельний/пошкоджений" (fail-closed: пропустити, а НЕ
    # повторити sweep) — обидва Read-BRAVOLegacySweepState повертає як
    # $null, тому існування файлу перевіряємо окремо.
    $stateFileExisted = [IO.File]::Exists($StateFilePath)
    $state = Read-BRAVOLegacySweepState -Path $StateFilePath
    if ($null -ne $state) {
        # R4-4: валідний (schemaVersion=2) маркер для ІНШОГО BackupRoot —
        # не "пошкоджений", а сигнал, що поточний корінь ще не виметено;
        # sweep повторюється для нового кореня. Той самий корінь, лише
        # записаний в іншому лексичному форматі (кінцевий '\', регістр
        # диска), дає той самий canonicalBackupRoot і НЕ тригерить повтор.
        if ([string]::Equals([string]$state.canonicalBackupRoot, $backupRootIdentity.Canonical, [StringComparison]::Ordinal)) {
            Write-Log "Первинна очистка legacy-артефактів для BackupRoot $($backupRootIdentity.FullPath) вже виконана $($state.sweptAt) — пропущено." -Level "DEBUG"
            return $dateDirResult
        }
        Write-Log "BackupRoot змінився з часу останнього legacy-sweep ($($state.backupRootFullPath) -> $($backupRootIdentity.FullPath)) — повторний sweep для нового кореня." -Level "INFO"
    } elseif ($stateFileExisted) {
        Write-Log "Стан-маркер первинної очистки пошкоджений/нечитабельний — sweep пропущено (fail-closed). Для повторного запуску видаліть вручну: $StateFilePath" -Level "WARNING"
        return $dateDirResult
    }
    Write-Log "=== ПЕРВИННА ОЧИСТКА LEGACY-АРТЕФАКТІВ (одноразово) ===" -Level "INFO"
    $removed = 0
    # P2 (PR #136 review, r3943997855): якщо будь-який кандидат не вдалося
    # видалити (заблокований файл тощо), маркер НЕ пишемо — інакше цей
    # об'єкт (напр. ARCHIV_LIMS_*.log поза звичайним retention-фільтром)
    # лишався б назавжди, бо повторний sweep уже не відбудеться. Успішно
    # видалені об'єкти при повторному прогоні просто не будуть знайдені
    # знову (ідемпотентно) — повторний Remove-Item на них не знадобиться.
    $sweepHadFailures = $false
    try {
        $legacyFiles = @(Get-BRAVOFiles -Path $LogDir | Where-Object {
            $_.Name -like 'script_log_*.txt' -or $_.Name -like 'ARCHIV_LIMS_*.log'
        })
        foreach ($f in $legacyFiles) {
            try {
                Remove-Item -LiteralPath $f.FullName -Force -ErrorAction Stop
                $removed++
            } catch {
                Write-Log "Legacy-очистка: не вдалося видалити $($f.Name): $($_.Exception.Message)" -Level "WARNING"
                $sweepHadFailures = $true
            }
        }
        # R4-2 (PR #136 review, 4-е коло): каталоги-дати обробляються через
        # КАНОНІЧНУ Get-BRAVOEmptyLogDateDirectories/
        # Remove-BRAVOEmptyLogDateDirectories (той самий per-candidate
        # try/catch навколо EnumerateFileSystemInfos(), що вже захищає
        # звичайний P2 empty-date-dir cleanup нижче в основному потоці
        # Maintenance) — замість другої паралельної копії того самого
        # enumeration-захисту (єдина канонічна реалізація policy, а не
        # copy/paste). Провал enumerate() для ОДНОГО candidate більше не
        # зупиняє обробку решти й логується як WARNING з точним шляхом
        # (EnumerationWarnings); жоден непідтверджено-порожній каталог не
        # видаляється. EnumerationWarnings (не вдалося підтвердити
        # порожнечу) НЕ блокує запис маркера — трактується так само, як
        # свідомо залишений непорожній каталог-дата (нема що втрачати,
        # просто лишається для звичайного age-gated шляху нижче); лише
        # справжній провал ВИДАЛЕННЯ (DeletionWarnings) — як і раніше для
        # файлів вище — блокує маркер і дає повторну спробу наступним
        # прогоном.
        $dateDirResult = Remove-BRAVOEmptyLogDateDirectories -Path $TraceDir -Label 'Legacy'
        $removed += $dateDirResult.Deleted
        if ($dateDirResult.DeletionWarnings -gt 0) {
            $sweepHadFailures = $true
        }
        if ($sweepHadFailures) {
            Write-Log "Первинна очистка завершена частково: видалено $removed об'єкт(ів), є невдалі видалення — маркер НЕ записано, повтор наступним прогоном." -Level "WARNING"
        } else {
            Write-BRAVOLegacySweepState -Path $StateFilePath -BackupRoot $BackupRoot -SweptBy $SweptBy | Out-Null
            Write-Log "Первинна очистка завершена: видалено $removed об'єкт(ів)." -Level "SUCCESS"
        }
    } catch {
        Write-Log "Первинна очистка legacy-артефактів не завершена: $($_.Exception.Message) — маркер НЕ записано, повтор наступним прогоном." -Level "WARNING"
    }
    return $dateDirResult
}

if ($BravoMaintenanceEnabled) {
    Invoke-BRAVOLegacySweep -LogDir $LOG_DIR -TraceDir $TRACE_DIR `
        -StateFilePath (Get-BRAVOLegacySweepStatePath) -BackupRoot $backupRootPath -SweptBy $script:ScriptVersion | Out-Null
}

# ===== TRACE: ДОБОВИЙ АРХІВ І SFTP =====
# Unnumbered операція ПІСЛЯ відновлення служб (Total=8 незмінний, як
# cleanup/archive/shutdown нижче): архівація і мережева передача не мають
# додавати ані секунди downtime — служби вже працюють, ротовані .out
# обробляються у фоні цього ж запуску. SFTP-збій тут не блокує решту
# Maintenance: файли лишаються, retry — наступним прогоном.
Write-BRAVOProgressPhase -Phase 'Trace: добовий архів і SFTP' -PercentComplete 84
# Одноразова (idempotent) міграція legacy-розкладки локальних архівів
# MODEL: <BackupRoot>\ARCHIV\LIMS -> <BackupRoot>\MODEL (старий комплект
# ARCHIV_LIMS-ери). Best-effort: помилки — WARNING, наступний нічний
# прогін повторить; функція no-op, коли legacy-каталогу немає (тобто на
# всіх уже мігрованих/нових серверах). Віддалена частина (archiv ->
# model) — нижче, у SFTP-сесії Trace-блоку.
$legacyModelLocalDirectory = [System.IO.Path]::Combine([string]$backupRootPath, 'ARCHIV', 'LIMS')
[void](Invoke-BRAVOLegacyModelArchiveLocalMigration `
    -LegacyDirectory $legacyModelLocalDirectory `
    -TargetDirectory ([string]$archiveDirs.Model))

$script:currentMaintenanceOperation = 'Trace: добовий архів і SFTP'
$traceArchiveOperationStartedAt = Get-Date
$traceArchiveCriticalBefore = $script:criticalErrorOccurred
$traceArchiveWarningsBefore = $script:BRAVOWarningCount
$traceArchiveErrorsBefore = $script:BRAVOErrorLogCount
$traceArchiveErrorCount = 0
$traceArchiveOperationDetail = $null
if (-not $BravoMaintenanceEnabled) {
    Write-BRAVOMaintenanceOperation `
        -Name 'Trace: добовий архів і SFTP' `
        -Status 'SKIPPED' `
        -Duration ((Get-Date) - $traceArchiveOperationStartedAt) `
        -Details 'вимкнено'
} elseif ([string]::IsNullOrWhiteSpace($script:ArchivePassword)) {
    Write-Log -Message "Trace: добова архівація пропущена — пароль архівів недоступний ($ArchiveCredentialError)" -Level "WARNING"
    Write-BRAVOMaintenanceOperation `
        -Name 'Trace: добовий архів і SFTP' `
        -Status 'WARN' `
        -Duration ((Get-Date) - $traceArchiveOperationStartedAt) `
        -Details 'пароль архівів недоступний'
} else {
    $traceSftpSession = $null
    try {
        Write-Log -Message "==="
        Write-Log -Message "=== TRACE: ДОБОВИЙ АРХІВ І SFTP ===" -Level "INFO"
        # SFTP-сесія — той самий канонічний ланцюг, що standalone-інструменти
        # (Credential Manager -> Resolve-BRAVOSftpHostName -> New-BRAVOSftpUrl
        # -> WinSCP .NET). Недоступність креденшлів/WinSCP — НЕ критична:
        # архіви оновлюються локально, передача відкладається.
        #
        # componentSettings.SFTP.Enabled=false (5.2.2): цей блок раніше
        # не мав ЖОДНОГО SFTP-гейта й відкривав сесію щоночі незалежно від
        # конфігурації дестинацій. Тепер при глобально вимкненому SFTP
        # credential-читання і спроба WinSCP-з'єднання пропускаються
        # ПОВНІСТЮ (нуль Credential Manager, нуль WinSCP) — $traceSftpSession
        # лишається $null, і решта блоку (Invoke-BRAVOTraceArchiveMaintenance,
        # remote-міграції) деградує до локального режиму так само, як і при
        # недоступності SFTP з будь-якої іншої причини нижче; різниця лише
        # у рівні логу (INFO замість WARNING — це не збій, а свідома
        # конфігурація).
        if (-not [bool]$storageEffective.SFTP.Enabled) {
            Write-Log -Message ([string]$storageEffective.SFTP.DisabledReason) -Level "INFO"
        } else {
            try {
                $traceSftpLoginTarget = Get-BRAVOCredentialTargetName -CredentialSettings $credentialSettings -Key 'SFTPLogin'
                $traceSftpPasswordTarget = Get-BRAVOCredentialTargetName -CredentialSettings $credentialSettings -Key 'SFTPPassword'
                $traceSftpLogin = Get-BRAVOCredentialSecret -Target $traceSftpLoginTarget
                $traceSftpPassword = Get-BRAVOCredentialSecret -Target $traceSftpPasswordTarget
                if ([string]::IsNullOrWhiteSpace($traceSftpLogin) -or [string]::IsNullOrWhiteSpace($traceSftpPassword)) {
                    throw "записи Credential Manager '$traceSftpLoginTarget'/'$traceSftpPasswordTarget' недоступні"
                }
                $traceSftpLogin = ([string]$traceSftpLogin).Trim()
                $traceResolvedSftpHost = Resolve-BRAVOSftpHostName `
                    -UserName $traceSftpLogin `
                    -HostTemplate ([string]$sftpHostTemplate) `
                    -FallbackHostName $(if ($null -ne (Get-Variable -Name 'sftpHost' -Scope Global -ErrorAction SilentlyContinue)) { [string](Get-Variable -Name 'sftpHost' -Scope Global).Value } else { $null })
                $traceRepositorySftpUrl = New-BRAVOSftpUrl `
                    -HostName $traceResolvedSftpHost `
                    -Port ([int]$sftpPort) `
                    -UserName $traceSftpLogin `
                    -Password ([string]$traceSftpPassword)
                $traceSftpPassword = $null
                $traceWinScpComponents = Get-BRAVOWinSCPDotNetComponents -WinSCPPath ([string]$winSCPPath)
                if ($null -eq $traceWinScpComponents) {
                    throw 'WinSCP .NET-компоненти (WinSCPnet.dll + winscp.exe) не знайдено'
                }
                if ($null -eq ('WinSCP.Session' -as [type])) {
                    Add-Type -Path $traceWinScpComponents.AssemblyPath -ErrorAction Stop
                }
                $traceSessionOptions = New-Object WinSCP.SessionOptions
                $traceSessionOptions.ParseUrl($traceRepositorySftpUrl)
                $traceRepositorySftpUrl = $null
                $traceSessionOptions.SshHostKeyFingerprint = ConvertTo-BRAVOSshHostKeyFingerprint -Value $sftpHostKey
                $traceSessionOptions.Timeout = [timespan]::FromSeconds([math]::Max(15, [int]$sftpConnectionTimeoutSeconds))
                $traceSftpSession = New-Object WinSCP.Session
                $traceSftpSession.ExecutablePath = $traceWinScpComponents.ExecutablePath
                $traceSftpSession.Open($traceSessionOptions)
            } catch {
                if ($null -ne $traceSftpSession) {
                    try { $traceSftpSession.Dispose() } catch {
                        # Сесія так і не відкрилась; збій Dispose не значущий.
                    }
                }
                $traceSftpSession = $null
                Write-Log -Message "Trace: SFTP-сесія недоступна ($($_.Exception.Message)) — добові архіви оновлюються локально, передачу відкладено" -Level "WARNING"
            }
        }

        # Одноразова (idempotent) автоміграція legacy /trace -> /logs/trace:
        # виконується до передач, лише за живої сесії; помилки видимі, але
        # не блокують оновлення/передачу нових архівів.
        if ($null -ne $traceSftpSession) {
            $traceMigrationResult = Invoke-BRAVOTraceRemoteLogMigration `
                -Session $traceSftpSession `
                -LegacyDirectory $traceLegacySftpRemoteDirectory `
                -TargetDirectory $traceSftpRemoteDirectory `
                -Logger $bravoLogRotationLogger
            if ([int]$traceMigrationResult.Errors -gt 0) {
                $script:criticalErrorOccurred = $true
                $traceArchiveErrorCount += [int]$traceMigrationResult.Errors
            }

            # Одноразова (idempotent) міграція legacy-архівів MODEL на SFTP:
            # archiv -> model (той самий канонічний механізм, що trace/ вище;
            # фільтр .mdz/.sha512 покриває архіви MODEL). ConflictLevel
            # WARNING (рішення власника): колізія означає, що актуальніша
            # копія вже в model — файл лишається в archiv без критичного
            # статусу. Помилки переносу логуються самою функцією рядками
            # «ПОМИЛКА: міграція SFTP...»; статус прогону свідомо НЕ
            # ескалюється (на відміну від trace-міграції вище): legacy-
            # перенос — best-effort і повториться наступної ночі.
            [void](Invoke-BRAVOTraceRemoteLogMigration `
                -Session $traceSftpSession `
                -LegacyDirectory 'archiv' `
                -TargetDirectory ([string]$sftpDirectories.MODEL) `
                -Logger $bravoLogRotationLogger `
                -ConflictLevel 'WARNING')
            # Її помилки (best-effort) не роблять збійним етап trace.
            $traceArchiveErrorsBefore = $script:BRAVOErrorLogCount
        }

        # R3-2 (PR #136, третє коло review): "призначення" для grace-
        # completion state — той самий SFTP-акаунт/хост, що фактично
        # відкрив $traceSftpSession вище (SFTP.Enabled=false або провал
        # credential-читання лишають ці змінні невстановленими — тоді
        # ідентичність порожня, і grace-стан просто ніколи не звірятиметься
        # проти неї, бо без сесії реальної публікації й не станеться).
        # R4-1 (PR #136, четверте коло review): порт ТЕЖ входить в
        # ідентичність — без цього зміна sftpPort при незмінному login@host
        # лишалась непоміченою (той самий login/host здатен з'єднатися з
        # ІНШИМ endpoint при зміні порту). $sftpPort — канонічна
        # конфігураційна змінна, завжди визначена (дефолт 22), незалежно
        # від того, чи вдалося відкрити сесію.
        $traceDestinationIdentity = ''
        if ((Get-Variable -Name 'traceSftpLogin' -ErrorAction SilentlyContinue) -and
            (Get-Variable -Name 'traceResolvedSftpHost' -ErrorAction SilentlyContinue) -and
            -not [string]::IsNullOrWhiteSpace([string]$traceSftpLogin) -and
            -not [string]::IsNullOrWhiteSpace([string]$traceResolvedSftpHost)) {
            $traceDestinationIdentity = "$traceSftpLogin@${traceResolvedSftpHost}:$([int]$sftpPort)"
        }

        $traceMaintenanceResult = Invoke-BRAVOTraceArchiveMaintenance `
            -TraceDirectory $TRACE_DIR `
            -SevenZipPath $ARC_PATH `
            -AddParameters $traceArchiveAddParams `
            -ArchivePassword $script:ArchivePassword `
            -CommandTimeoutSeconds $NativeCommandTimeoutSeconds `
            -IntegrityTimeoutSeconds $SevenZipIntegrityTestTimeoutSeconds `
            -Session $traceSftpSession `
            -RemoteDisabled:(-not [bool]$storageEffective.SFTP.Enabled) `
            -RemoteDirectory $traceSftpRemoteDirectory `
            -DestinationIdentity $traceDestinationIdentity `
            -RawSourceRetentionDays $RAW_SOURCE_GRACE_DAYS `
            -GraceCompletionStatePath (Get-BRAVOTraceGraceCompletionStatePath -ComponentLabel 'Trace') `
            -Logger $bravoLogRotationLogger
        if ([int]$traceMaintenanceResult.Errors -gt 0) {
            $script:criticalErrorOccurred = $true
        }

        # exchangAPI: той самий движок добових архівів (оригінальні імена,
        # групування за LastWriteTime) — logs/exchangapi на SFTP.
        $exchangeArchiveMaintenanceResult = $null
        if ($exchangAPIServiceEnabled) {
            Write-Log -Message "==="
            Write-Log -Message "=== EXCHANGAPI: ДОБОВИЙ АРХІВ І SFTP ===" -Level "INFO"
            $exchangeArchiveMaintenanceResult = Invoke-BRAVOTraceArchiveMaintenance `
                -TraceDirectory $EXCHANGE_LOG_DIR `
                -SevenZipPath $ARC_PATH `
                -AddParameters $traceArchiveAddParams `
                -ArchivePassword $script:ArchivePassword `
                -CommandTimeoutSeconds $NativeCommandTimeoutSeconds `
                -IntegrityTimeoutSeconds $SevenZipIntegrityTestTimeoutSeconds `
                -Session $traceSftpSession `
                -RemoteDisabled:(-not [bool]$storageEffective.SFTP.Enabled) `
                -RemoteDirectory $exchangeApiSftpRemoteDirectory `
                -DestinationIdentity $traceDestinationIdentity `
                -ComponentLabel 'exchangAPI' `
                -ArchiveNamePrefix 'exchangAPI' `
                -BacklogGroupBy 'ByLastWriteTime' `
                -BacklogFileFilter '*.log' `
                -RawSourceRetentionDays $RAW_SOURCE_GRACE_DAYS `
                -GraceCompletionStatePath (Get-BRAVOTraceGraceCompletionStatePath -ComponentLabel 'exchangAPI') `
                -Logger $bravoLogRotationLogger
            if ([int]$exchangeArchiveMaintenanceResult.Errors -gt 0) {
                $script:criticalErrorOccurred = $true
            }
        }

        $traceArchiveOperationDetail = if (
            [int]$traceMaintenanceResult.DatesProcessed -eq 0 -and
            ($null -eq $exchangeArchiveMaintenanceResult -or [int]$exchangeArchiveMaintenanceResult.DatesProcessed -eq 0)
        ) {
            'файлів у черзі немає'
        } else {
            $traceDetailParts = @(
                "дат: $($traceMaintenanceResult.DatesProcessed)",
                "оновлено архівів: $($traceMaintenanceResult.ArchivesUpdated)",
                "передано на SFTP: $($traceMaintenanceResult.Uploaded)",
                "видалено переданих джерел: $($traceMaintenanceResult.SourcesDeleted)"
            )
            if ([int]$traceMaintenanceResult.UploadsDeferred -gt 0) {
                $traceDetailParts += "відкладено передач: $($traceMaintenanceResult.UploadsDeferred)"
            }
            if ([int]$traceMaintenanceResult.Conflicts -gt 0) {
                $traceDetailParts += "конфліктів: $($traceMaintenanceResult.Conflicts)"
            }
            if ($null -ne $exchangeArchiveMaintenanceResult -and [int]$exchangeArchiveMaintenanceResult.DatesProcessed -gt 0) {
                $traceDetailParts += "exchangAPI: дат $($exchangeArchiveMaintenanceResult.DatesProcessed), передано $($exchangeArchiveMaintenanceResult.Uploaded)"
            }
            $traceDetailParts -join '; '
        }
        $traceArchiveErrorCount += [int]$traceMaintenanceResult.Errors
        if ($null -ne $exchangeArchiveMaintenanceResult) { $traceArchiveErrorCount += [int]$exchangeArchiveMaintenanceResult.Errors }
        if ($traceArchiveErrorCount -gt 0) {
            $traceArchiveOperationDetail = "помилок: $traceArchiveErrorCount, перевірте журнал; $traceArchiveOperationDetail"
        }
    } catch {
        $script:criticalErrorOccurred = $true
        $traceArchiveErrorCount++
        $traceArchiveOperationDetail = $_.Exception.Message
        Write-Log -Message "ПОМИЛКА: Trace добовий архів/SFTP: $($_.Exception.Message)" -Level "ERROR"
        Send-SlackAlert -Message "Trace добовий архів/SFTP: $($_.Exception.Message)" -IsCritical
    } finally {
        if ($null -ne $traceSftpSession) {
            try { $traceSftpSession.Dispose() } catch {
                # Результат фази вже зафіксовано; збій Dispose не критичний.
            }
        }
    }
    $traceArchiveOperationStatus = if ($traceArchiveErrorCount -gt 0) {
        'FAIL'
    } else {
        Get-BRAVOMaintenanceStepStatus `
            -CriticalBefore $traceArchiveCriticalBefore `
            -WarningsBefore $traceArchiveWarningsBefore -ErrorsBefore $traceArchiveErrorsBefore
    }
    Write-BRAVOMaintenanceOperation `
        -Name 'Trace: добовий архів і SFTP' `
        -Status $traceArchiveOperationStatus `
        -Duration ((Get-Date) - $traceArchiveOperationStartedAt) `
        -Details $traceArchiveOperationDetail
}

# ===== ОЧИСТКА СТАРИХ ДАНИХ =====
Write-BRAVOProgressPhase -Phase 'Очистка старих даних' -PercentComplete 88
# dev.16: точна атрибуція для outer fail-safe catch нижче (рядок ~5180) —
# якщо необроблена помилка станеться десь у Cleanup/Archive/AutoShutdown/
# фінальному звіті, catch називає САМЕ цю операцію, а не generic список.
$script:currentMaintenanceOperation = 'Очистка старих даних/логів'
$cleanupOperationStartedAt = Get-Date
$cleanupCriticalBefore = $script:criticalErrorOccurred
$cleanupWarningsBefore = $script:BRAVOWarningCount
$cleanupErrorsBefore = $script:BRAVOErrorLogCount
# "Reported" — чи встиг цей блок надрукувати свій Write-BRAVOMaintenanceOperation
# до того, як (якщо) стався виняток: outer catch перевіряє прапорець, щоб
# не показати FAIL result двічі й не пропустити його, якщо виняток стався
# ДО власного рендеру блоку.
$script:cleanupOperationReported = $false

# Перевіряємо, чи є що очищати
$hasDataToClean = $false

# Сумарний результат Remove-BRAVOEmptyLogDateDirectories по всіх
# компонентах (P2-3): якщо єдиною реальною роботою циклу було видалення
# вже спорожнілих legacy-каталогів-дат, це МАЄ враховуватись у
# $hasDataToClean і підсумковому Details — інакше цикл, що реально
# прибрав каталоги з диска, звітував би SKIPPED/«даних для очищення
# немає».
$emptyLogDateDirDeletedCount = 0
$emptyLogDateDirWarningCount = 0
# EnumerationWarnings/DeletionWarnings окремо (P2-2/P2-3, PR #136 review):
# обидва типи warnings мусять бути видимі в підсумку очистки, не лише
# врахованими у сумарному $emptyLogDateDirWarningCount мовчки.
$emptyLogDateDirEnumerationWarningCount = 0
$emptyLogDateDirDeletionWarningCount = 0

# Каталоги-дати програмних журналів старші за retention. Перевіряються
# лише БЕЗПОСЕРЕДНІ дочірні каталоги кожної гілки (Get-BRAVODirectories
# без -Recurse) — обхід від <ArchiveRoot>\LOGS вниз зачепив би службові
# журнали самого Maintenance, які живуть на верхньому рівні.
function Get-BRAVOExpiredLogDateDirectories {
    param([string]$Path, [int]$RetentionDays)

    if ([string]::IsNullOrWhiteSpace($Path)) {
        return @()
    }
    $cutoff = (Get-Date).AddDays(-$RetentionDays)
    return @(Get-BRAVODirectories -Path $Path |
        Where-Object {
            $_.Name -match '^\d{4}-\d{2}-\d{2}$' -and $_.CreationTime -lt $cutoff
        })
}

# Перевірка даних основного компонента BRAVO
$traceOldDirs = @()
$traceOldLogs = @()
# dev.16: власна, окремо названа Main-scope змінна — НЕ $groupsToDelete
# (та назва зарезервована за function Remove-OldRestoreArchives, де вона
# локальна й враховує SHA512/7z-валідність та stale-invalid групи; тут —
# лише грубий candidate-count для Details нижче, без тієї валідації).
# Однакова назва в різних scope вводила б в оману, ніби це те саме
# значення.
$restoreArchiveDeleteCandidateGroups = @()
# #424: кількість усіх сесій архівів реставрації (без валідації) — для
# гілки «лише перевірка», коли сесій ≤ ArchivesKeepCount.
$restoreArchiveGroupCount = 0
# #424 (рев'ю P2, раунд 3): власний облік збою цілісності архівів
# реставрації для статусу кроку очистки (Remove-OldRestoreArchives -Outcome
# і збій переліку нижче). Глобальний criticalErrorOccurred не показує нового
# збою, якщо його вже виставила попередня фаза.
$restoreArchiveIntegrityOutcome = @{ IntegrityFailed = $false }
if ($BravoMaintenanceEnabled) {
    $emptyLogDateDirResult = Remove-BRAVOEmptyLogDateDirectories -Path $TRACE_DIR -Label 'Trace'
    $emptyLogDateDirDeletedCount += $emptyLogDateDirResult.DeletedCount
    $emptyLogDateDirWarningCount += $emptyLogDateDirResult.WarningCount
    $emptyLogDateDirEnumerationWarningCount += $emptyLogDateDirResult.EnumerationWarnings
    $emptyLogDateDirDeletionWarningCount += $emptyLogDateDirResult.DeletionWarnings
    $traceOldDirs = @(Get-BRAVOExpiredLogDateDirectories -Path $TRACE_DIR -RetentionDays $ARCHIVE_RETENTION_DAYS)
    $traceOldLogs = @(Get-BRAVOFiles -Path $LOG_DIR |
        Where-Object {
            $_.CreationTime -lt (Get-Date).AddDays(-$LOG_RETENTION_DAYS) -and
            ($_.Name -like "BRAVO_MAINTENANCE_*.log" -or
             $_.Name -like "script_log_*.txt" -or
             $_.Name -like "file_sizes_*.csv" -or
             $_.Name -like "restore_done_*.marker")
        })

    # #424 (review): той самий канонічний перелік, що й у
    # Remove-OldRestoreArchives. За збою (ERROR і прапорці exit 41 уже
    # записано) груп 0, тож гейт нижче не запускає ні retention, ні
    # перевірку: за невідомого стану нічого не видаляється.
    $restoreArchiveEnumeration = Get-BRAVORestoreArchiveMainFiles -Path $ARC_DIR -ArchivePrefix $ArchivePrefix
    if ($restoreArchiveEnumeration.Failed) {
        $restoreArchiveIntegrityOutcome['IntegrityFailed'] = $true
    }
    $mainArchiveFiles = @($restoreArchiveEnumeration.Files)

    if ($mainArchiveFiles.Count -gt 0) {
        $archiveGroups = $mainArchiveFiles | Group-Object {
            if ($_.Name -match "${ArchivePrefixRegex}_(before|after)_(\d{8}_\d{4})\.mdz") {
                $Matches[2]
            } else {
                $_.CreationTime.ToString("yyyyMMdd_HHmm")
            }
        }
        $sortedGroups = $archiveGroups | Sort-Object Name -Descending
        $restoreArchiveGroupCount = @($sortedGroups).Count
        $restoreArchiveDeleteCandidateGroups = @($sortedGroups | Select-Object -Skip $RESTORE_ARCHIVES_KEEP_COUNT)
        $hasDataToClean = $hasDataToClean -or ($restoreArchiveDeleteCandidateGroups.Count -gt 0)
    }
}

# Перевірка каталогів-дат exchangAPI лише для активного компонента
$exchangAPIOldDirs = @()
if ($exchangAPIServiceEnabled) {
    $emptyLogDateDirResult = Remove-BRAVOEmptyLogDateDirectories -Path $EXCHANGE_LOG_DIR -Label 'exchangAPI'
    $emptyLogDateDirDeletedCount += $emptyLogDateDirResult.DeletedCount
    $emptyLogDateDirWarningCount += $emptyLogDateDirResult.WarningCount
    $emptyLogDateDirEnumerationWarningCount += $emptyLogDateDirResult.EnumerationWarnings
    $emptyLogDateDirDeletionWarningCount += $emptyLogDateDirResult.DeletionWarnings
    $exchangAPIOldDirs = @(Get-BRAVOExpiredLogDateDirectories -Path $EXCHANGE_LOG_DIR -RetentionDays $ARCHIVE_RETENTION_DAYS)
}

# Перевірка BRAVO Web (якщо Apache встановлений). Apache і application
# logs — дві незалежні гілки з власними .mdz: змішувати їх в один архів
# означало б розпаковувати весь веб-компонент, щоб дістати один access.log.
$apacheOldDirs = @()
$bravoWebAppOldDirs = @()
if ($BravoWebMaintenanceEnabled -and $ApacheEnabled) {
    $emptyLogDateDirResult = Remove-BRAVOEmptyLogDateDirectories -Path $APACHE_LOG_DIR -Label 'Apache'
    $emptyLogDateDirDeletedCount += $emptyLogDateDirResult.DeletedCount
    $emptyLogDateDirWarningCount += $emptyLogDateDirResult.WarningCount
    $emptyLogDateDirEnumerationWarningCount += $emptyLogDateDirResult.EnumerationWarnings
    $emptyLogDateDirDeletionWarningCount += $emptyLogDateDirResult.DeletionWarnings
    $emptyLogDateDirResult = Remove-BRAVOEmptyLogDateDirectories -Path $BRAVOWEB_APP_LOG_DIR -Label 'BravoWeb-App'
    $emptyLogDateDirDeletedCount += $emptyLogDateDirResult.DeletedCount
    $emptyLogDateDirWarningCount += $emptyLogDateDirResult.WarningCount
    $emptyLogDateDirEnumerationWarningCount += $emptyLogDateDirResult.EnumerationWarnings
    $emptyLogDateDirDeletionWarningCount += $emptyLogDateDirResult.DeletionWarnings
    $apacheOldDirs = @(Get-BRAVOExpiredLogDateDirectories -Path $APACHE_LOG_DIR -RetentionDays $ARCHIVE_RETENTION_DAYS)
    $bravoWebAppOldDirs = @(Get-BRAVOExpiredLogDateDirectories -Path $BRAVOWEB_APP_LOG_DIR -RetentionDays $ARCHIVE_RETENTION_DAYS)
}
# Каталоги-дати, що приїхали міграцією зі старого <ArchiveRoot>\Br-a-vo.web,
# лежать безпосередньо в LOGS\BravoWeb (тоді Apache і www\log ще не були
# розділені). Без окремого рядка вони лишилися б поза будь-яким retention.
$bravoWebLegacyOldDirs = @()
if ($BravoWebLegacyDataEnabled) {
    $emptyLogDateDirResult = Remove-BRAVOEmptyLogDateDirectories -Path $BRAVOWEB_LOG_DIR -Label 'BravoWeb-Legacy'
    $emptyLogDateDirDeletedCount += $emptyLogDateDirResult.DeletedCount
    $emptyLogDateDirWarningCount += $emptyLogDateDirResult.WarningCount
    $emptyLogDateDirEnumerationWarningCount += $emptyLogDateDirResult.EnumerationWarnings
    $emptyLogDateDirDeletionWarningCount += $emptyLogDateDirResult.DeletionWarnings
    $bravoWebLegacyOldDirs = @(Get-BRAVOExpiredLogDateDirectories -Path $BRAVOWEB_LOG_DIR -RetentionDays $ARCHIVE_RETENTION_DAYS)
}

# Стиснуті .mdz програмних журналів мають ВЛАСНИЙ строк зберігання
# (CompressedLogDays), незалежний від ArchiveDays: перший визначає, коли
# каталог-дата пакується, другий — коли спакований архів видаляється.
$compressedLogRetentionTargets = @()
if ($BravoMaintenanceEnabled) {
    $compressedLogRetentionTargets += [pscustomobject]@{ Path = $TRACE_DIR; Prefix = 'Trace' }
}
if ($exchangAPIServiceEnabled) {
    $compressedLogRetentionTargets += [pscustomobject]@{ Path = $EXCHANGE_LOG_DIR; Prefix = 'exchangAPI' }
}
if ($BravoWebMaintenanceEnabled -and $ApacheEnabled) {
    $compressedLogRetentionTargets += [pscustomobject]@{ Path = $APACHE_LOG_DIR; Prefix = 'Apache' }
    $compressedLogRetentionTargets += [pscustomobject]@{ Path = $BRAVOWEB_APP_LOG_DIR; Prefix = 'BravoWeb' }
}
# Легасі-каталоги-дати, що переїхали в LOGS\BravoWeb безпосередньо (до
# розділення на Apache\ і Application\), пакуються з тим самим префіксом.
if ($BravoWebLegacyDataEnabled) {
    $compressedLogRetentionTargets += [pscustomobject]@{ Path = $BRAVOWEB_LOG_DIR; Prefix = 'BravoWeb' }
}

$expiredCompressedLogCount = 0
# Скан кандидатів виконується ЛИШЕ при явно ввімкненій політиці видалення
# стиснутих логів: із вимкненим прапорцем (типово) жоден .mdz не
# видаляється за віком — незалежно від CompressedLogDays.
if ($COMPRESSED_LOG_DELETION_ENABLED) {
    $compressedLogCutoff = (Get-Date).AddDays(-$COMPRESSED_LOG_RETENTION_DAYS)
    foreach ($compressedTarget in $compressedLogRetentionTargets) {
        if (-not (Test-Path -LiteralPath $compressedTarget.Path -PathType Container)) {
            continue
        }
        $archivePattern = '^' + [regex]::Escape([string]$compressedTarget.Prefix) + '_(\d{4}-\d{2}-\d{2}|\d{8})\.mdz$'
        foreach ($archiveFile in @(Get-BRAVOFiles -LiteralPath ([string]$compressedTarget.Path) -Filter "*.mdz")) {
            $archiveMatch = [regex]::Match($archiveFile.Name, $archivePattern, [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)
            if (-not $archiveMatch.Success) { continue }
            [datetime]$archiveDate = [datetime]::MinValue
            if ([datetime]::TryParseExact(
                    $archiveMatch.Groups[1].Value,
                    [string[]]@('yyyy-MM-dd', 'yyyyMMdd'),
                    [System.Globalization.CultureInfo]::InvariantCulture,
                    [System.Globalization.DateTimeStyles]::None,
                    [ref]$archiveDate) -and $archiveDate -lt $compressedLogCutoff) {
                $expiredCompressedLogCount++
            }
        }
    }
}

# Загальна перевірка наявності даних для очищення. $emptyLogDateDirDeletedCount
# (P2-3) враховано нарівні з age-gated кандидатами: видалення вже
# спорожнілих legacy-каталогів-дат — реальна робота циклу очистки, а не
# щось окреме від нього.
$hasDataToClean = $hasDataToClean -or
    ($traceOldDirs.Count -gt 0) -or
    ($traceOldLogs.Count -gt 0) -or
    ($exchangAPIOldDirs.Count -gt 0) -or
    ($apacheOldDirs.Count -gt 0) -or
    ($bravoWebAppOldDirs.Count -gt 0) -or
    ($bravoWebLegacyOldDirs.Count -gt 0) -or
    ($expiredCompressedLogCount -gt 0) -or
    ($emptyLogDateDirDeletedCount -gt 0)

# Якщо є дані для очищення - показуємо заголовок
if ($hasDataToClean) {
    Write-Log -Message "==="
    Write-Log -Message "=== ОЧИСТКА СТАРИХ ДАНИХ ==="
} else {
    # dev.15: очистка — progress phase поза затвердженим [N/8] контрактом
    # (не numbered main step); "немає чого видаляти" лишається лише в LOG.
    Write-Log -Message "Очистка старих даних: немає чого видаляти." -Level "DEBUG"
}

# Обробка Trace (тільки якщо є що обробляти)
if ($BravoMaintenanceEnabled -and $traceOldDirs.Count -gt 0) {
    Process-OldData -Path $TRACE_DIR -ArchiveNamePrefix "Trace" -RetentionDays $ARCHIVE_RETENTION_DAYS -arcCommonParams $arcCommonParams -ARC_PATH $ARC_PATH
}

# Обробка каталогів-дат exchangAPI
if ($exchangAPIServiceEnabled -and $exchangAPIOldDirs.Count -gt 0) {
    Process-OldData -Path $EXCHANGE_LOG_DIR -ArchiveNamePrefix "exchangAPI" -RetentionDays $ARCHIVE_RETENTION_DAYS -arcCommonParams $arcCommonParams -ARC_PATH $ARC_PATH
}

# Обробка логів BRAVO Web (лише якщо служба Apache встановлена і є дані)
if ($BravoWebMaintenanceEnabled -and $ApacheEnabled -and $apacheOldDirs.Count -gt 0) {
    Process-OldData -Path $APACHE_LOG_DIR -ArchiveNamePrefix "Apache" -RetentionDays $ARCHIVE_RETENTION_DAYS -arcCommonParams $arcCommonParams -ARC_PATH $ARC_PATH
}
if ($BravoWebMaintenanceEnabled -and $ApacheEnabled -and $bravoWebAppOldDirs.Count -gt 0) {
    Process-OldData -Path $BRAVOWEB_APP_LOG_DIR -ArchiveNamePrefix "BravoWeb" -RetentionDays $ARCHIVE_RETENTION_DAYS -arcCommonParams $arcCommonParams -ARC_PATH $ARC_PATH
}
if ($BravoWebLegacyDataEnabled -and $bravoWebLegacyOldDirs.Count -gt 0) {
    Process-OldData -Path $BRAVOWEB_LOG_DIR -ArchiveNamePrefix "BravoWeb" -RetentionDays $ARCHIVE_RETENTION_DAYS -arcCommonParams $arcCommonParams -ARC_PATH $ARC_PATH
}

# Очистка службових журналів самого Maintenance — суворо верхній рівень
# <ArchiveRoot>\LOGS і суворо за whitelist імен. Ані -Recurse, ані
# узагальненого "*.log": і те, і те дотягнулося б до Trace\, exchangAPI\
# та BravoWeb\, тобто видаляло б програмні журнали за політикою, писаною
# для власних логів скрипта.
if ($BravoMaintenanceEnabled -and $traceOldLogs.Count -gt 0) {
    Remove-OldLogFiles -Path $LOG_DIR -RetentionDays $LOG_RETENTION_DAYS
}

# Видалення стиснутих журналів, старших за CompressedLogDays. Виконується
# ПІСЛЯ Process-OldData: спочатку сьогоднішні застарілі каталоги-дати стають
# архівами, і лише потім перевіряється вік самих архівів. Гейт
# CompressedLogDeletionEnabled — подвійний захист (скан вище вже нульовий
# при вимкненій політиці).
if ($COMPRESSED_LOG_DELETION_ENABLED -and $expiredCompressedLogCount -gt 0) {
    foreach ($compressedTarget in $compressedLogRetentionTargets) {
        [void](Remove-BRAVOExpiredCompressedLogs `
            -Path ([string]$compressedTarget.Path) `
            -ArchiveNamePrefix ([string]$compressedTarget.Prefix) `
            -RetentionDays $COMPRESSED_LOG_RETENTION_DAYS `
            -Logger $bravoLogRotationLogger)
    }
}

# Видалення старих архівів реставрації - тільки якщо є що видаляти І поточна
# restore-сесія (якщо вона була цього циклу) завершилась чисто успішно —
# інакше pruning під час аварійного run міг би зачепити щойно створені
# діагностичні before/after-архіви цієї ж сесії (task item 9).
# #438 (P2-3): стан читається ТУТ (після реставрації цього прогону), а не
# зі знімка на старті — щойно записаний лічильник теж захищає сесії.
$restoreRetentionStateRead = Get-BRAVORestoreStateReadResult
$restoreRetentionProtectBeforeOnly = Test-BRAVORestoreRetentionProtectionActive `
    -State $restoreRetentionStateRead.State -StateCorrupt ($restoreRetentionStateRead.Status -ceq 'Corrupt')
# За чинного маркера обірваної реставрації before-архів може бути єдиною цілою
# копією моделі: сесії лише перевіряються, жодну не видалено.
if ($restoreArchiveDeleteCandidateGroups.Count -gt 0 -and $null -ne (Get-BRAVOMaintenanceSuppressedMarker)) {
    $restoreArchiveDeleteCandidateGroups = @()
    Write-Log -Message "Архіви реставрації не видаляються: діє маркер обірваної реставрації (restartSuppressed), before-архів може знадобитися для відновлення MODEL." -Level "INFO"
}
if ($BravoMaintenanceEnabled -and $restoreArchiveDeleteCandidateGroups.Count -gt 0 -and -not $restoreSessionUnsafeForRetention) {
    Remove-OldRestoreArchives `
        -Path $ARC_DIR `
        -ArchivePrefix $ArchivePrefix `
        -KeepCount $RESTORE_ARCHIVES_KEEP_COUNT `
        -InvalidRetentionDays $FAILED_ARCHIVE_RETENTION_DAYS `
        -ProtectBeforeOnlySessions:$restoreRetentionProtectBeforeOnly `
        -Outcome $restoreArchiveIntegrityOutcome
} elseif ($restoreSessionUnsafeForRetention) {
    Write-Log -Message "Retention архівів реставрації пропущено: поточна restore-сесія завершилась помилкою або rollback." -Level "WARNING"
} elseif ($BravoMaintenanceEnabled -and $restoreArchiveGroupCount -gt 0) {
    # #424: сесій ≤ ArchivesKeepCount — видаляти нічого, але придатність
    # сесій перевіряється щоночі з тією самою діагностикою (WARNING → exit
    # 10; немає жодної придатної точки → ERROR, exit 41). Без видалення.
    # Сюди ж потрапляє прогін за чинного маркера обірваної реставрації.
    Write-Log -Message "Retention архівів реставрації: сесій $restoreArchiveGroupCount, ArchivesKeepCount $RESTORE_ARCHIVES_KEEP_COUNT — лише перевірка придатності, без видалення." -Level "DEBUG"
    Remove-OldRestoreArchives `
        -Path $ARC_DIR `
        -ArchivePrefix $ArchivePrefix `
        -KeepCount $RESTORE_ARCHIVES_KEEP_COUNT `
        -InvalidRetentionDays $FAILED_ARCHIVE_RETENTION_DAYS `
        -ProtectBeforeOnlySessions:$restoreRetentionProtectBeforeOnly `
        -ReportOnly `
        -Outcome $restoreArchiveIntegrityOutcome
}

# dev.16: execution result очистки — unnumbered top-level операція (не
# [N/8], не рахується в Кроків/Успішно/Попереджень/Пропущено/Помилок).
# Статус — той самий before/after-снепшот, що вже керує 8 numbered
# кроками (Get-BRAVOMaintenanceStepStatus); SKIPPED, коли перевірка не
# знайшла нічого застарілого. Details — компактний агрегат КАНДИДАТІВ,
# знайдених вище (не "видалено": жодна з Process-OldData/Remove-*
# функцій не повертає структурованих success-лічильників, а вигадувати
# їх тут — не мета цього proходу); повний перелік файлів і будь-які
# індивідуальні збої лишаються тільки в LOG, як і раніше.
$cleanupOperationDirCandidateCount = $traceOldDirs.Count + $exchangAPIOldDirs.Count +
    $apacheOldDirs.Count + $bravoWebAppOldDirs.Count + $bravoWebLegacyOldDirs.Count
$cleanupOperationFileCandidateCount = $traceOldLogs.Count + $expiredCompressedLogCount
# #424 (review): WARN/FAIL мають пріоритет над SKIPPED. Перевірка сесій
# реставрації в режимі лише перевірки чи збій їх переліку не роблять
# $hasDataToClean істинним, але можуть дати WARNING або ERROR із exit 41;
# крок і stepsError не повинні це приховувати. Без нових попереджень і
# помилок за $hasDataToClean = false крок, як і раніше, SKIPPED.
$cleanupOperationStatus = Get-BRAVOMaintenanceStepStatus `
    -CriticalBefore $cleanupCriticalBefore `
    -WarningsBefore $cleanupWarningsBefore -ErrorsBefore $cleanupErrorsBefore
# #424 (рев'ю P2, раунд 3): збій цілісності архівів реставрації в цьому
# кроці — FAIL і тоді, коли criticalErrorOccurred уже виставила попередня
# фаза (снепшот $cleanupCriticalBefore тоді не бачить нового збою).
if ([bool]$restoreArchiveIntegrityOutcome['IntegrityFailed']) {
    $cleanupOperationStatus = 'FAIL'
}
if ($cleanupOperationStatus -eq 'OK' -and -not $hasDataToClean) {
    $cleanupOperationStatus = 'SKIPPED'
}
$cleanupOperationDetails = if ($cleanupOperationStatus -eq 'SKIPPED') {
    'даних для очищення немає'
} elseif ($cleanupOperationStatus -eq 'WARN' -or $cleanupOperationStatus -eq 'FAIL') {
    'перевірте LOG для деталей'
} else {
    $cleanupDetailParts = @()
    if ($cleanupOperationDirCandidateCount -gt 0) {
        $cleanupDetailParts += "каталогів: $cleanupOperationDirCandidateCount"
    }
    if ($cleanupOperationFileCandidateCount -gt 0) {
        $cleanupDetailParts += "файлів: $cleanupOperationFileCandidateCount"
    }
    if ($restoreArchiveDeleteCandidateGroups.Count -gt 0) {
        $cleanupDetailParts += "сесій архівів реставрації: $($restoreArchiveDeleteCandidateGroups.Count)"
    }
    if ($emptyLogDateDirDeletedCount -gt 0) {
        $cleanupDetailParts += "порожніх legacy-каталогів видалено: $emptyLogDateDirDeletedCount"
    }
    # P2-2/P2-3 (PR #136 review): обидва типи best-effort warnings
    # (не вдалося підтвердити порожнечу / не вдалося видалити) мають
    # лишатись видимими оператору в підсумку очистки, а не лише
    # мовчки накопичуватись у $emptyLogDateDirWarningCount.
    if ($emptyLogDateDirEnumerationWarningCount -gt 0) {
        $cleanupDetailParts += "не вдалося підтвердити порожнечу каталогів: $emptyLogDateDirEnumerationWarningCount"
    }
    if ($emptyLogDateDirDeletionWarningCount -gt 0) {
        $cleanupDetailParts += "не вдалося видалити порожні каталоги: $emptyLogDateDirDeletionWarningCount"
    }
    if ($cleanupDetailParts.Count -gt 0) { $cleanupDetailParts -join '; ' } else { $null }
}
Write-BRAVOMaintenanceOperation `
    -Name 'Очистка старих даних/логів' `
    -Status $cleanupOperationStatus `
    -Duration ((Get-Date) - $cleanupOperationStartedAt) `
    -Details $cleanupOperationDetails
$script:cleanupOperationReported = $true

# ===== ЗАПУСК ДОДАТКОВОГО СКРИПТУ BRAVO_ARCHIV =====
Write-BRAVOProgressPhase -Phase 'Запуск BRAVO_ARCHIV' -PercentComplete 95
$script:currentMaintenanceOperation = 'Архівація після maintenance'
$archiveOperationStartedAt = Get-Date
$archiveCriticalBefore = $script:criticalErrorOccurred
$archiveWarningsBefore = $script:BRAVOWarningCount
$archiveErrorsBefore = $script:BRAVOErrorLogCount
$script:archiveOperationReported = $false
$archiveOperationDetail = $null
if ($script:EnableArchiveAfterMaintenance -and $script:restoreBravocmdStillRunning) {
    # Резервна копія моделі, яку bravocmd.exe ще змінює, була б непридатною.
    Write-Log -Message "BRAVO_ARCHIV не запущено: bravocmd.exe ще працює з MODEL" -Level "WARNING"
    $archiveOperationDetail = 'не запущено: bravocmd.exe ще працює з MODEL'
} elseif ($script:EnableArchiveAfterMaintenance) {
    # Дочірній BRAVO_ARCHIV сам захоплює той самий lock. Перед передачею
    # керування звільняємо maintenance-lock; служби вже повернуті до
    # початкового стану блоком finally вище.
    Exit-BRAVOMaintenanceOperationLock
    Write-Log -Message "==="
    Write-Log -Message "=== ЗАПУСК СКРИПТУ BRAVO_ARCHIV ==="

    try {
        $bravoArchivePath = [string]$schedulerSettings.Backup.ScriptPath

        if (Test-Path -LiteralPath $bravoArchivePath -PathType Leaf) {
            Write-Log -Message "Запуск скрипту BRAVO_ARCHIV.ps1..." -Level "INFO"

            # AUTO-намір: -ConfigPath вбудовується лише за explicit (той
            # самий гейт, що UAC-relaunch вище) — інакше дочірній Archive
            # трактував би auto-derived відсутній шлях як explicit і
            # завершувався configuration error замість власного AUTO.
            $archiveConfigArgumentText = if ($configPathWasExplicit) {
                " -ConfigPath `"$ConfigPath`""
            } else {
                ''
            }
            $archiveArguments = "-NoProfile -ExecutionPolicy Bypass -File `"$bravoArchivePath`"$archiveConfigArgumentText -NoPause"
            $archivProcess = Start-Process -FilePath $schedulerSettings.PowerShellExecutable `
                -ArgumentList $archiveArguments `
                -Wait `
                -PassThru `
                -NoNewWindow

            # 0 -> SUCCESS; 10 (SuccessWithWarnings) -> WARNING, не critical;
            # інше -> ERROR + critical (див. Register-BRAVOMaintenanceArchiveChildResult).
            $archiveOperationDetail = Register-BRAVOMaintenanceArchiveChildResult -ExitCode $archivProcess.ExitCode
        } else {
            Write-Log -Message "Скрипт BRAVO_ARCHIV.ps1 не знайдено за шляхом: $bravoArchivePath" -Level "ERROR"
            $script:criticalErrorOccurred = $true
            $archiveOperationDetail = "скрипт не знайдено: $bravoArchivePath"
        }
    }
    catch {
        Write-Log -Message "Помилка під час запуску скрипту BRAVO_ARCHIV.ps1: $($_.Exception.Message)" -Level "ERROR"
        $script:criticalErrorOccurred = $true
        $archiveOperationDetail = 'перевірте LOG для деталей'
    }
    # dev.16: execution result — unnumbered top-level операція (не [N/8],
    # не рахується в Кроків/Успішно/Попереджень/Пропущено/Помилок).
    # Дочірній процес/lock/exit-code semantics вище не змінені — лише
    # обгорнуті трекінгом статусу/тривалості для консолі.
    Write-BRAVOMaintenanceOperation `
        -Name 'Архівація після maintenance' `
        -Status (Get-BRAVOMaintenanceStepStatus `
            -CriticalBefore $archiveCriticalBefore `
            -WarningsBefore $archiveWarningsBefore -ErrorsBefore $archiveErrorsBefore) `
        -Duration ((Get-Date) - $archiveOperationStartedAt) `
        -Details $archiveOperationDetail
    $script:archiveOperationReported = $true
} else {
    # Лише у журнал: вимкнений компонент не займає рядка в консолі.
    Write-Log -Message "Запуск BRAVO_ARCHIV: вимкнено" -Level "DEBUG"
    Write-BRAVOMaintenanceOperation `
        -Name 'Архівація після maintenance' `
        -Status 'SKIPPED' `
        -Duration ((Get-Date) - $archiveOperationStartedAt) `
        -Details 'вимкнено'
    $script:archiveOperationReported = $true
}

# ===== НАМІР АВТОМАТИЧНОГО ВИМКНЕННЯ (лише позначка reachability) =====
# P2-6 (PR #136 review): раніше тут одразу викликався Invoke-AutoShutdown
# (сам shutdown.exe + інтерактивний діалог скасування). Це стартувало
# 60-секундний countdown вимкнення сервера ЗАДОВГО до того, як власний лог
# прогону взагалі почав вивантажуватись на SFTP (own-log upload — окремий
# блок далеко в кінці файлу, після фінального summary/footer) — реальний
# ризик: сервер вимикається посеред best-effort передачі логу. Фактичний
# виклик Invoke-AutoShutdown перенесено в самий кінець скрипта, ПІСЛЯ
# вивантаження й закриття SFTP-сесії, безпосередньо перед exit. Тут
# лишається лише $script:autoShutdownReachable = $true — доказ, що
# виконання дійшло до цієї точки try БЕЗ необробленого винятку (та сама
# семантика, що раніше: виняток у Cleanup/Archive й тоді пропускав спробу
# автовимкнення повністю, бо код нижче в try просто не виконувався).
$script:currentMaintenanceOperation = 'Автоматичне вимкнення сервера'
# $autoShutdownOperationStartedAt тут — лише страховка для Set-StrictMode:
# fallback-рендер у catch нижче (рядок з 'Автоматичне вимкнення сервера')
# читає цю змінну, якщо виняток стався РІВНО в цій точці (вкрай
# малоймовірно, самі присвоєння нижче не кидають). Реальний вимір
# тривалості — фреш Get-Date у відкладеному виклику в самому кінці файлу,
# ця точка лише перезаписується там.
$autoShutdownOperationStartedAt = Get-Date
$script:autoShutdownOperationReported = $false
$script:autoShutdownReachable = $true

# Відправляємо фінальний звіт
$script:currentMaintenanceOperation = 'Відправлення фінального звіту'
Add-BRAVOMaintenanceLegacyBomFallbackAlert
Send-FinalReport -LOG_FILE $LOG_FILE

if (-not $script:criticalErrorOccurred) {
    Write-BRAVOTaskExecutionState -TaskName 'Maintenance'
}

# Додаємо інформацію про статус відправки Slack
# if ($script:SlackMode -ne "none") {
    # Видаліть перевірку $slackReportSent, оскільки тепер функція нічого не повертає
#     Write-Log -Message "Фінальний звіт оброблено" -Level "INFO"
# }

} catch {
    # dev.15: див. коментар біля відкриття try вище — мета лише в тому,
    # щоб жодна необроблена помилка тут не "з'їла" код завершення й
    # фінальний summary нижче. Причина повністю потрапляє в LOG і в
    # errors_only-сповіщення (той самий Send-SlackAlert -IsCritical
    # контракт, що й решта критичних помилок Maintenance).
    #
    # СПОЧАТКУ безумовно позначаємо критичну помилку — до будь-яких
    # diagnostic дій нижче, які самі теоретично можуть кинути виняток.
    # Якщо цього не зробити першим, а Write-Log/Send-SlackAlert кинуть
    # власний exception, catch завершиться без встановленого прапорця, і
    # виконання все одно дійде до summary нижче, але зі стертим статусом
    # помилки.
    $script:criticalErrorOccurred = $true
    # dev.16: точна атрибуція замість generic "Range ID/очистка/
    # BRAVO_ARCHIV/AutoShutdown/фінальний звіт" — $script:currentMaintenanceOperation
    # оновлюється перед кожним блоком вище (Контроль діапазонів ID/
    # Очистка старих даних/логів/Архівація після maintenance/Автоматичне
    # вимкнення сервера/Відправлення фінального звіту), тому тут завжди
    # відома САМЕ активна на момент винятку операція.
    $errorMsg = "Помилка операції `"$($script:currentMaintenanceOperation)`": $($_.Exception.Message)"

    # Логування й сповіщення виконуються ІЗОЛЬОВАНО одне від одного: збій
    # будь-якого з них (наприклад, недоступний LOG-файл або мережева
    # помилка webhook) не повинен rethrow-нути й обійти обчислення exit
    # code/фінальний summary нижче.
    try {
        Write-Log -Message "ПОМИЛКА: $errorMsg" -Level "ERROR"
    } catch {
        # не rethrow: збій логування не повинен знищити finalization.
        # Свідомо не Write-Log/Send-SlackAlert/throw/exit/return тут — це
        # саме той збій, який ця гілка ізолює; лише прибирає порожній catch
        # (PSAvoidUsingEmptyCatchBlock) без нових side effects.
        $null = $_
    }
    try {
        Send-SlackAlert -Message $errorMsg -IsCritical
    } catch {
        # не rethrow: збій сповіщення не повинен знищити finalization.
        # Та сама причина, що вище — без Write-Log/Send-SlackAlert/throw/
        # exit/return.
        $null = $_
    }

    # dev.16: якщо виняток стався ВСЕРЕДИНІ операції з власним execution
    # result (Cleanup/Archive/AutoShutdown), її рядок так і не встиг
    # надрукуватись — оператор побачив би лише generic ПОМИЛКА без
    # result-рядка для конкретної операції. Друкуємо її FAIL РІВНО ОДИН
    # РАЗ тут, лише якщо вона ще не відзвітувала сама (прапорець
    # *Reported, встановлюється в кінці кожного блоку вище). Контроль
    # діапазонів ID — numbered [8/8] крок, тут не чіпаємо; Відправлення
    # фінального звіту — notification transport без власного
    # console-result (лише причина в $errorMsg вище).
    try {
        switch ($script:currentMaintenanceOperation) {
            'Очистка старих даних/логів' {
                if (-not $script:cleanupOperationReported) {
                    Write-BRAVOMaintenanceOperation `
                        -Name 'Очистка старих даних/логів' `
                        -Status 'FAIL' `
                        -Duration ((Get-Date) - $cleanupOperationStartedAt) `
                        -Details 'перевірте LOG для деталей'
                }
            }
            'Архівація після maintenance' {
                if (-not $script:archiveOperationReported) {
                    Write-BRAVOMaintenanceOperation `
                        -Name 'Архівація після maintenance' `
                        -Status 'FAIL' `
                        -Duration ((Get-Date) - $archiveOperationStartedAt) `
                        -Details 'перевірте LOG для деталей'
                }
            }
            'Автоматичне вимкнення сервера' {
                if (-not $script:autoShutdownOperationReported) {
                    Write-BRAVOMaintenanceOperation `
                        -Name 'Автоматичне вимкнення сервера' `
                        -Status 'FAIL' `
                        -Duration ((Get-Date) - $autoShutdownOperationStartedAt) `
                        -Details 'перевірте LOG для деталей'
                }
            }
        }
    } catch {
        # не rethrow: та сама ізоляція, що Write-Log/Send-SlackAlert вище —
        # навіть fallback-рендер не повинен знищити finalization.
        $null = $_
    }
}

# ===== ЗАВЕРШЕННЯ СКРИПТУ =====
# dev.19 (виправлено): $script:maintenanceRuntimeExitCode обчислюється
# ТУТ — одразу після закриття зовнішнього try/catch вище (усі бізнес-
# операції й fail-safe обробка, включно з випадком, коли сам catch щойно
# підняв criticalErrorOccurred, уже завершились) і ДО друку "=== СТАТУС:
# ... ===" нижче, а не після нього. У першій версії dev.19 ЛОГ-рядок
# СТАТУС друкувався РАНІШЕ цього обчислення, тому Get-BRAVOMaintenanceFinalStatus
# незалежно інспектував ті самі прапорці — паралельна, хоч і узгоджена,
# класифікаційна політика замість фактичного резолвленого коду.
# Get-BRAVOMaintenanceResolvedExitCode — ТА САМА пріоритетна політика
# (critical > warnings > success, 40/41/60 через Resolve-BRAVOExitCode),
# що раніше стояла inline нижче за друком РЕЗУЛЬТАТ; сама формула не
# змінена, лише піднята вище й винесена в один спільний виклик (той
# самий, що вже дає "поточний знімок" для Send-FinalReport вище).
$script:maintenanceRuntimeExitCode = Get-BRAVOMaintenanceResolvedExitCode

# #175: попередження, яких не забрав жоден крок (preflight, конфігураційна
# фаза, ділянка після останнього кроку), зводяться в один явний результат
# ДО запису machine-readable статусу, ДО рендера підсумку і (review, PR
# #225 раунд 3) ДО Operations-події нижче — інакше stepsWarning у JSON,
# поле "Попереджень" на консолі, і warnCount у Operations-payload
# розходились би: перші два показували б реальний warnCount, а
# Operations бачив би 0 лише тому, що подія відправлялась до цього
# зведення. Викликається саме тут, після резолву exit-code (сама формула
# exit-code не залежить від зведення — критичність/warnings/success уже
# визначені), але ДО Send-BRAVOMaintenanceOperationsEvent: пізніше
# попереджень уже не виникає, тож зріз повний і Operations бачить той
# самий warnCount, що й усі інші споживачі.
[void](Add-BRAVOMaintenanceUnattributedWarningOutcome)

# Operations-подія про завершення прогону — навмисно ТУТ, після фінального
# резолву exit code (а не всередині Send-FinalReport вище): бачить ТОЙ
# САМИЙ результат, що й "=== СТАТУС ===" нижче, включно з винятком,
# спійманим зовнішнім catch ПІСЛЯ виклику Send-FinalReport (див. коментар
# у визначенні Send-BRAVOMaintenanceOperationsEvent).
Send-BRAVOMaintenanceOperationsEvent `
    -ExitCode $script:maintenanceRuntimeExitCode `
    -ElapsedTime ((Get-Date) - $script:ScriptStartTime)

$maintenanceEndedAt = Get-Date
$totalTime = $maintenanceEndedAt - $script:ScriptStartTime

# Machine-readable status contract v1 (ROADMAP P2.1, BRAVO.Status):
# ПІСЛЯ резолву exit code, fail-soft — помилка запису лише логується і
# ніколи не змінює результат Maintenance (інваріант «telemetry не змінює
# exit code»).
try {
    Write-BRAVOOperationStatus `
        -StateRoot $stateRoot `
        -Operation Maintenance `
        -ExitCode $script:maintenanceRuntimeExitCode `
        -ExitCodeName (Get-BRAVOExitCodeName -Code $script:maintenanceRuntimeExitCode) `
        -StartedAt $script:ScriptStartTime `
        -FinishedAt $maintenanceEndedAt `
        -Details @{
            stepsTotal = [int]$script:BRAVOMaintenanceStepLog.Count
            stepsOk = [int]$script:BRAVOMaintenanceStepOkCount
            stepsWarning = [int]$script:BRAVOMaintenanceStepWarnCount
            stepsSkipped = [int]$script:BRAVOMaintenanceStepSkippedCount
            stepsError = [int]$script:BRAVOMaintenanceStepFailCount
            criticalErrorOccurred = [bool]$script:criticalErrorOccurred
        }
} catch {
    Write-Log -Message "ПОПЕРЕДЖЕННЯ: не вдалося записати machine-readable status-файл Maintenance: $($_.Exception.Message)"
}

# ФІНАЛЬНИЙ БЛОК ЗАВЕРШЕННЯ
Write-Log -Message "==="
Write-Log -Message "=== СИСТЕМА ОБСЛУГОВУВАННЯ BRAVOSOFT ЗАВЕРШИЛА РОБОТУ ==="
Write-Log -Message "=== УСТАНОВА: $($script:ObjectName) ==="
Write-Log -Message "=== ЧАС ВИКОНАННЯ: $(Format-Duration $totalTime) ==="
# dev.19 (виправлено): Get-BRAVOMaintenanceFinalStatus тепер приймає
# ВЖЕ резолвлений $script:maintenanceRuntimeExitCode (обчислений вище,
# до цього рядка) — не незалежну перевірку BRAVOWarningCount/
# criticalErrorOccurred.
Write-Log -Message "=== СТАТУС: $((Get-BRAVOMaintenanceFinalStatus -ExitCode $script:maintenanceRuntimeExitCode).Text) ==="
Write-Log -Message "==="

Complete-BRAVOProgress

# dev.19 (виправлено): раніше тут стояло inline-обчислення
# $script:maintenanceRuntimeExitCode (переміщено вище, до друку ЛОГ
# "=== СТАТУС ===" — Get-BRAVOMaintenanceResolvedExitCode, той самий
# принцип "обчислити ДО друку РЕЗУЛЬТАТ", що вже застосований в
# Archive/Health, лише тепер поширений і на ЛОГ). Операції створення/
# відновлення локального архіву й перевірки його цілісності виділені
# окремими прапорцями (restoreArchiveFailed/restoreIntegrityFailed,
# 19 точок) на 40/41; решта ~23 точок criticalErrorOccurred (сервіси,
# диск, файлове господарство, оркестрація BRAVO_ARCHIV) і далі
# схлопуються в загальний бакет 60. Resolve-BRAVOExitCode сам віддає
# пріоритет 40/41 над 60, якщо передані одночасно.
#
# dev.19 (виправлено): той самий резолвлений $script:maintenanceRuntimeExitCode
# і той самий Get-BRAVOMaintenanceFinalStatus, що ЛОГ вище — консоль і
# ЛОГ фізично не можуть розійтися, бо обидва читають ОДНЕ значення.
$maintenanceFinalStatus = Get-BRAVOMaintenanceFinalStatus -ExitCode $script:maintenanceRuntimeExitCode
$maintenanceSummaryResult = $maintenanceFinalStatus.Text
$maintenanceSummaryStatusColor = $maintenanceFinalStatus.Color
# dev.14 (round 3): окремий стиль заголовка підсумку для Maintenance —
# "BRAVO MAINTENANCE — СТАТУС" в одному рядку (Write-BRAVOFinalSummaryHeader,
# той самий =-роздільник, що заголовок прогону) — плюс окреме поле
# "Статус:" нижче, той самий текст "N — Назва", що Write-BRAVOResultHeader
# формував для "Код завершення" (BRAVO.ExitCodes, ніколи native tool code).
Write-BRAVOFinalSummaryHeader `
    -Title 'BRAVO MAINTENANCE' `
    -Status $maintenanceSummaryResult `
    -StatusColor $maintenanceSummaryStatusColor
Write-BRAVOResultField -Label 'Статус' -Value $maintenanceSummaryResult -Color $maintenanceSummaryStatusColor
$maintenanceExitCodeText = "{0} — {1}" -f $script:maintenanceRuntimeExitCode, (Get-BRAVOExitCodeName -Code $script:maintenanceRuntimeExitCode)
Write-BRAVOResultField -Label 'Код завершення' -Value $maintenanceExitCodeText
Write-BRAVOResultField -Label 'Початок' -Value $script:ScriptStartTime.ToString('dd.MM.yyyy HH:mm:ss')
Write-BRAVOResultField -Label 'Завершення' -Value $maintenanceEndedAt.ToString('dd.MM.yyyy HH:mm:ss')
Write-BRAVOResultField -Label 'Тривалість' -Value (Format-BRAVODuration -Duration $totalTime)
Write-BRAVOResultBlankLine
# dev.14 (round 2): той самий підхід, що Health (Перевірок/Успішно/
# Попереджень/Помилок, ConsoleUX/15-HealthSummaryCounters) — тут ще й
# Пропущено, бо, на відміну від Health, Maintenance регулярно показує
# SKIPPED-кроки. Лічильники накопичуються в Add-BRAVOMaintenanceStepOutcome
# — спільній точці обліку пронумерованих кроків І ненумерованих операцій.
#
# "Кроків" береться з довжини журналу етапів, а НЕ з нумератора
# $script:BRAVOMaintenanceStepCurrent: той рахує лише пронумеровані [N/8],
# тому після включення ненумерованих операцій в облік підсумок ставав
# арифметично неспроможним (реальний прогін 20:29 показав "Кроків: 8" при
# "Успішно: 9" + "Пропущено: 4").
Write-BRAVOResultField -Label 'Кроків' -Value ([string]$script:BRAVOMaintenanceStepLog.Count)
Write-BRAVOResultField -Label 'Успішно' -Value ([string]$script:BRAVOMaintenanceStepOkCount)
Write-BRAVOResultField -Label 'Попереджень' -Value ([string]$script:BRAVOMaintenanceStepWarnCount)
Write-BRAVOResultField -Label 'Пропущено' -Value ([string]$script:BRAVOMaintenanceStepSkippedCount)
Write-BRAVOResultField -Label 'Помилок' -Value ([string]$script:BRAVOMaintenanceStepFailCount)
# dev.14 (round 5): Maintenance/Архівація/Shutdown прибрано з compact
# operator summary — не входять у затверджений набір полів (Статус/Код
# завершення/Початок/Завершення/Тривалість/Кроків/Успішно/Попереджень/
# Пропущено/Помилок/Журнал). Ці факти вже видно в "Плані операцій" на
# початку прогону (Maintenance BRAVO/Архівація після maintenance/
# Автоматичне вимкнення сервера — ті самі прапорці) і в детальному
# LOG-файлі — тут вони лише дублювали б інформацію, а не додавали нову.
# dev.14 (round 4): парний до Write-BRAVOFinalSummaryHeader — мітка
# "Журнал" і шлях, закриваючий =-роздільник, той самий стиль, що заголовок
# прогону. Старий '-'-роздільник і довший підпис лишаються контрактом
# Archive/Health/інших — тут навмисно окрема функція, не той самий виклик.
Write-BRAVOFinalSummaryFooter -LogFile $LOG_FILE

# Вивантаження ВЛАСНОГО повного логу прогону (+ знімок range_id_log.json)
# на SFTP — opt-in (componentSettings.SFTP.MaintenanceLogUploadEnabled,
# дефолт $false). Розміщено ПІСЛЯ резолву $script:maintenanceRuntimeExitCode
# і фінального підсумку: провал передачі структурно не може змінити
# результат прогону (другорядний/телеметричний ефект). Виклик тут —
# call site №1 (щасливий шлях, ПЕРЕД AutoShutdown — P2-6 ordering);
# call site №2 у зовнішньому `finally` покриває ранні exit/exception
# (Invoke-BRAVOMaintenanceOwnLogUpload, R3-1); ідемпотентний прапорець
# гарантує рівно одну спробу незалежно від того, який спрацював першим.
Invoke-BRAVOMaintenanceOwnLogUpload

# #364: синхронізація дозволених runtime-журналів (allowlist) — opt-in
# (componentSettings.SFTP.RuntimeLogSyncEnabled, дефолт $false). Лише ЦЕЙ
# call site (не у зовнішньому finally — issue #364 вимагає "без виклику
# з finally після ранніх виходів": ранній exit означає, що lock і
# підсумок прогону ще не визначені).
Invoke-BRAVOMaintenanceRuntimeLogSync

if ($script:EnableAutoShutdown -and $script:restoreBravocmdStillRunning) {
    Write-Log -Message "Автоматичне вимкнення сервера скасовано: bravocmd.exe ще працює з MODEL" -Level "WARNING"
    $script:EnableAutoShutdown = $false
}
# ===== ВИКЛИК ФУНКЦІЇ АВТОМАТИЧНОГО ВИМКНЕННЯ (P2-6: після SFTP-вивантаження) =====
# Свідомо ПІСЛЯ Send-BRAVOOwnLogFile/Dispose вище — фактичний shutdown.exe
# і 60-секундний countdown НЕ повинні стартувати до того, як власний лог
# уже завантажено (або спроба завершилась WARNING-ом). Помилка upload не
# скасовує дозволене вимкнення ($script:autoShutdownReachable і
# $script:EnableAutoShutdown нижче ніяк не залежать від результату
# upload-блоку вище). Помилка самого Invoke-AutoShutdown (внутрішній
# try/catch функції вже повертає 'Failed', зовнішній тут — друга лінія
# захисту) НЕ чіпає $script:maintenanceRuntimeExitCode: код завершення й
# фінальний summary вище вже резолвлені та надруковані незалежно від
# цього блоку.
if ($script:autoShutdownReachable) {
    $autoShutdownOperationStartedAt = Get-Date
    if ($script:EnableAutoShutdown) {
        # dev.16: Invoke-AutoShutdown повертає фінальний символьний стан
        # (Scheduled/Cancelled/Failed), не просто "чи команда планування
        # відпрацювала" — оператор має бачити РЕАЛЬНИЙ результат, включно з
        # інтерактивним скасуванням, а не тільки той факт, що виклик колись
        # відбувся. Сама логіка планування/діалогу/скасування не змінена.
        try {
            $autoShutdownOutcome = Invoke-AutoShutdown -Timeout $ShutdownTimeout
        } catch {
            Write-Log -Message "Помилка під час відкладеного виклику автовимкнення: $($_.Exception.Message)" -Level "ERROR"
            $autoShutdownOutcome = 'Failed'
        }
        Write-BRAVOMaintenanceOperation `
            -Name 'Автоматичне вимкнення сервера' `
            -Status $(switch ($autoShutdownOutcome) {
                'Scheduled' { 'OK' }
                'Cancelled' { 'SKIPPED' }
                default     { 'FAIL' }
            }) `
            -Duration ((Get-Date) - $autoShutdownOperationStartedAt) `
            -Details $(switch ($autoShutdownOutcome) {
                'Scheduled' { "заплановано через $ShutdownTimeout с" }
                'Cancelled' { 'скасовано користувачем' }
                default     { 'не вдалося ініціювати вимкнення — перевірте LOG' }
            })
    } else {
        # Мінімальне інформаційне повідомлення без заголовків
        Write-Log -Message "Автоматичне вимкнення: вимкнено" -Level "DEBUG"
        Write-BRAVOMaintenanceOperation `
            -Name 'Автоматичне вимкнення сервера' `
            -Status 'SKIPPED' `
            -Duration ((Get-Date) - $autoShutdownOperationStartedAt) `
            -Details 'вимкнено'
    }
    $script:autoShutdownOperationReported = $true
}
} finally {
    Exit-BRAVOMaintenanceOperationLock
}

exit $script:maintenanceRuntimeExitCode

} finally {
    # Закриває try, відкритий одразу після імпорту модулів. exit усередині
    # try проходить крізь finally перед тим, як процес справді завершиться
    # (перевірено емпірично) — тому це охоплює геть усі ~28 точок exit
    # вище, включно з рідко відвідуваними (config не знайдено, lock
    # зайнятий, tool integrity) — саме там, де оператору найпотрібніше
    # встигнути прочитати повідомлення до закриття вікна.
    #
    # R3-1 (PR #136, третє коло review): call site №2 для
    # Invoke-BRAVOMaintenanceOwnLogUpload — покриває будь-який ранній exit
    # і необроблений виняток, які обходять call site №1 (перед
    # AutoShutdown). Ідемпотентний прапорець гарантує, що на щасливому
    # шляху тут не станеться повторної спроби. Виклик ДО Wait-
    # BRAVOManualExit: оператор має побачити результат upload (або
    # WARNING) у консолі до паузи, а не після.
    #
    # #299: страховка для будь-якого раннього exit/throw — ще не доставлені
    # критичні алерти надсилаються тут (ідемпотентно; після Send-FinalReport
    # нічого не дублюється). До upload, щоб рядок про відправку потрапив у лог.
    # Get-Command: дуже ранній exit стається ще до визначення функції.
    if (Get-Command -Name Send-BRAVOMaintenanceEarlyExitAlerts -CommandType Function -ErrorAction SilentlyContinue) {
        Send-BRAVOMaintenanceEarlyExitAlerts -Reason "дострокове завершення прогону"
    }
    # Та сама причина: помилка конфігурації завершує прогін ще до визначення
    # функції, і виклик без перевірки підміняв код 30 на 90.
    if (Get-Command -Name Invoke-BRAVOMaintenanceOwnLogUpload -CommandType Function -ErrorAction SilentlyContinue) {
        Invoke-BRAVOMaintenanceOwnLogUpload
    }
    Wait-BRAVOManualExit -NoPause:$NoPause
}
}
# END BRAVO MAINTENANCE RUNTIME
if ($MyInvocation.InvocationName -ne '.') {
    Invoke-BRAVOMaintenance @PSBoundParameters
}
