[CmdletBinding()]
param(
    [string]$RuntimeRoot = 'C:\Program Files\BRAVO-Toolkit',
    # Обов'язковий: типової версії немає, щоб не поставити застарілу.
    [string]$Tag = '',
    [string]$ZipPath,
    # Застарілий (#545): staging завжди приватний (BRAVO.Deploy.Staging.ps1),
    # значення ігнорується з попередженням. Параметр лишено для сумісності команд.
    [string]$StagingRoot,
    [string]$BackupRoot,
    [switch]$PreflightOnly,
    [switch]$AllowPrereleaseChannel,
    # Свідоме рішення: налаштування BRAVO.config, не перенесені в
    # BRAVO.local.config, після оновлення на 5.3 перейдуть на дефолти.
    [switch]$AcceptConfigDefaults,
    [switch]$Force,
    [switch]$NoElevation,
    [switch]$NoPause
)

# Проміжний помічник розкатки stable-релізу на ОДИН сервер.
#
# Це НЕ P3.2a (ROADMAP.md): немає versioned-каталогів, atomic activation,
# auto-download за розкладом і будь-якого silent-режиму. Запускає оператор
# вручну, з піднятими правами, і спостерігає результат. Коли BRAVO_UPDATE.ps1
# і modules\BRAVO.Update\ буде реалізовано — цей скрипт слід видалити.
#
# ЩО ВІН НІКОЛИ НЕ РОБИТЬ:
#   * не видаляє з runtime жодного файлу при розгортанні (єдиний виняток —
#     автоматичний відкат, #289: він видаляє ЛИШЕ файли, додані цим розгортанням,
#     див. BRAVO.Deploy.Rollback.ps1) (перевірено: між 5.2.3 і 5.2.4
#     не видалено жодного файлу, додано лише один документ — тож копіювання
#     поверх достатнє; для переходу, де файли зникають, потрібен P3.2a);
#   * не чіпає BRAVO.config, BRAVO.local.config, Tools\TOOLS_INTEGRITY.json,
#     LOGS\ і каталоги призначення бекапів;
#   * не перейменовує каталог runtime (ACL-захист BRAVO_TASKS_INSTALL це
#     забороняє навіть адміністратору — ROADMAP P3.2a крок 6).
#
# На час backup і заміни увімкнені завдання BRAVO вимкнено, а operation lock
# утримується (BRAVO.Deploy.Quiesce.ps1). Коди завершення: 0 - успіх; 1 - зупинка
# або успішний відкат; 2 - потрібне ручне втручання.

$ErrorActionPreference = 'Stop'

# Операторський інструмент: помилка має читатися одним рядком, а не
# стек-дампом PowerShell. Код завершення 1 = скрипт зупинився сам.
#
# Це catch, а не trap: тіло скрипта обгорнуте try/finally заради паузи й
# відновлення кодування, а trap спрацював би ПІСЛЯ finally — оператор
# побачив би запит "Натисніть Enter" раніше за причину зупинки.
$script:Failed = $false

# --- Кирилиця в консолі ------------------------------------------------------
# Windows PowerShell 5.1 на серверах з російською локаллю тримає консоль у
# OEM-866, тому UTF-8-вивід дочірніх процесів BRAVO (BRAVO_DRY_RUN,
# BRAVO_TASKS_INSTALL, BRAVO_CREDENTIALS_SETUP) читається як
# "‹®Ј ¤®Ї®¬?¦­®Ј®". Перемикаємо консоль на UTF-8 на час роботи скрипта;
# дочірні процеси успадковують кодову сторінку. Початковий стан
# повертається у finally наприкінці файлу.

$script:PreviousConsoleEncoding = $null
$script:PreviousOutputEncoding = $null
try {
    $script:PreviousConsoleEncoding = [Console]::OutputEncoding
    $script:PreviousOutputEncoding = $OutputEncoding
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    [Console]::OutputEncoding = $utf8NoBom
    $global:OutputEncoding = $utf8NoBom
} catch {
    # Вивід перенаправлено або консолі немає — не критично, працюємо далі.
    Write-Host ('Не вдалося перемкнути консоль на UTF-8: ' + $_.Exception.Message) -ForegroundColor Yellow
}

function Wait-BRAVODeployCompletion {
    # Той самий контракт, що Wait-BRAVOSetupCompletion у BRAVO_SETUP.ps1.
    # Пауза безумовна на КОЖНОМУ шляху завершення — успіх, зупинка, провал
    # гейта, UAC-перезапуск: вікно, відкрите подвійним кліком або UAC-ом,
    # інакше закривається миттєво разом із результатом. Вимикається лише
    # явним -NoPause або відсутністю інтерактивної консолі.
    if ($NoPause -or -not [Environment]::UserInteractive) {
        return
    }
    try {
        if ([Console]::IsInputRedirected) { return }
        [void](Read-Host 'Натисніть Enter для завершення')
    } catch {
        # Фоновий або перенаправлений запуск не має падати через брак консолі.
    }
}

function Restore-BRAVOConsoleEncoding {
    try {
        if ($null -ne $script:PreviousConsoleEncoding) {
            [Console]::OutputEncoding = $script:PreviousConsoleEncoding
        }
        if ($null -ne $script:PreviousOutputEncoding) {
            $global:OutputEncoding = $script:PreviousOutputEncoding
        }
    } catch {
        # Відновлення кодування ніколи не має маскувати результат роботи.
    }
}

function Write-Step { param([string]$T) Write-Host ''; Write-Host ('=== ' + $T) -ForegroundColor Cyan }
function Write-Ok   { param([string]$T) Write-Host ('  [OK]    ' + $T) -ForegroundColor Green }
function Write-Bad  { param([string]$T) Write-Host ('  [FAIL]  ' + $T) -ForegroundColor Red }
function Write-Note { param([string]$T) Write-Host ('  [..]    ' + $T) }
function Write-Warn2{ param([string]$T) Write-Host ('  [УВАГА] ' + $T) -ForegroundColor Yellow }

function Write-BRAVODeployMessageList {
    param([AllowNull()][object[]]$Messages)
    foreach ($message in @($Messages | Where-Object { $null -ne $_ })) {
        switch ($message.Severity) {
            'Ok' { Write-Ok $message.Message }
            'Warning' { Write-Warn2 $message.Message }
            default { Write-Bad $message.Message }
        }
    }
}

function Suspend-BRAVODeployUpdaterTask {
    param([switch]$AfterSetup)
    Suspend-BRAVODeployKitTask -State $script:Quiesce -AfterSetup:$AfterSetup
}

function Wait-BRAVODeployUpdaterTask {
    if ($null -ne $script:Quiesce) { Wait-BRAVODeployKitTaskIdle -State $script:Quiesce }
}

function Remove-BRAVODeployUpdaterNewTask {
    # Повертає те, що прибрати не вдалося.
    if ($null -eq $script:Quiesce) { return }
    $removal = Remove-BRAVODeployNewKitTask -TaskPath $script:Quiesce.TaskPath -OtherTaskPath $script:Quiesce.TaskPaths `
        -NamesBefore $script:Quiesce.NamesBefore -ManagedNames $script:Quiesce.ManagedNames
    foreach ($name in $removal.Removed) { Write-Note ('прибрано нове завдання, якого попередній комплект не знає: ' + $name) }
    return $removal.Failed
}

function Get-BRAVODeployUpdaterNewerVersion {
    # Порівняння бере guard нового комплекту: старий міг не знати -dev.N/-rc.N.
    param(
        [Parameter(Mandatory = $true)][string]$Version,
        # Staged-комплект перерваного прогону (з позначки).
        [string]$StagedRoot = ''
    )
    if (-not $StagedRoot) { $StagedRoot = $staged }
    # Guard встановленого комплекту - останній: коли скопійовано лише deploy\.
    Get-BRAVODeployNewerRecordedVersion -Version $Version -RuntimeRoot $RuntimeRoot `
        -GuardPaths (@((Join-Path $script:KitRoot 'BRAVO_RUNTIME_GUARD.ps1')) +
            @(if ($StagedRoot) { Join-Path $StagedRoot 'BRAVO_RUNTIME_GUARD.ps1' }) +
            @((Join-Path $RuntimeRoot 'BRAVO_RUNTIME_GUARD.ps1'))) `
        -StatePath (Join-Path ([Environment]::GetFolderPath('CommonApplicationData')) 'BRAVO\State\BRAVO_VERSION_STATE.json') `
        -MachineAllowDowngrade ([Environment]::GetEnvironmentVariable('BRAVO_ALLOW_DOWNGRADE', 'Machine'))
}

function Get-BRAVODeployUpdaterKitState {
    if ($script:VersionBlocked) { return 'VersionBlocked' }
    # Комплект тотожний попередньому: повертається все, як було, позначка не потрібна.
    if ($script:RollbackKitRestored -and -not $script:NewTaskRemovalFailed) { return 'Untouched' }
    # Файли підтверджено, не прибрано лише нові завдання.
    if ($script:RollbackKitRestored) { return 'RestoredWithNewTasks' }
    if (@($script:RollbackProblems).Count -gt 0) { return 'Broken' }
    return 'Consistent'
}

function Complete-BRAVODeployUpdaterTask {
    # $true - завдання не повернуто або комплект лишився перерваним.
    $completion = Complete-BRAVODeployQuiesce -State $script:Quiesce -KitState $script:KitState
    Write-BRAVODeployMessageList $completion.Messages
    return $completion.HasFailure
}

function Invoke-BRAVODeployUpdaterRollback {
    # Єдиний шлях відкату (#289): і для провалу гейта, і для винятку/збою
    # robocopy ПІСЛЯ початку розгортання. Повертає список проблем; порожній =
    # відкат успішний. Користується змінними скрипта ($RuntimeRoot, $BackupRoot,
    # $staged, $excludeFiles, $excludeDirs, $currentVersion).
    Write-Note ('точне відновлення з ' + $BackupRoot)

    # Відкат вважається успішним ЛИШЕ коли виконано все: дзеркальне
    # відновлення owned-набору (файли нового релізу видалено, старі повернено),
    # хеші runtime == старий RUNTIME_MANIFEST, VERSION.json == стара, guard 0,
    # Scheduler перереєстровано зі старого комплекту, ValidateOnly пройшов.
    # Будь-який збій = exit 2 ("ВІДКАТ НЕ ВДАВСЯ"), а не exit 1 — інакше
    # частково відкочений комплект виглядав би як успішний відкат.
    $rollbackProblems = New-Object System.Collections.Generic.List[string]
    $script:RollbackKitRestored = $false
    $script:NewTaskRemovalFailed = $false
    $filesRestored = $false
    $removalFailures = @()
    # Проблеми із завданнями оператор має побачити, але про файли вони нічого не кажуть:
    # чи комплект цілий, вирішують помилки відновлення, маніфест, версія і guard.
    $taskProblems = New-Object System.Collections.Generic.List[string]
    try {
        # BRAVO_SETUP нового комплекту вже міг увімкнути завдання.
        foreach ($t in @(Suspend-BRAVODeployUpdaterTask)) { $taskProblems.Add('не вимкнено завдання ' + $t) }
        # Вимкнення не зупиняє вже запущене; процеси не завершуються примусово.
        $running = @(Wait-BRAVODeployUpdaterTask)
        if ($running.Count -gt 0) {
            $taskProblems.Add('файли відкочено, поки виконувалися завдання: ' + ($running -join ', ') +
                ' - перевірте їхні журнали й результат')
        }

        # Копію створено закритою; якщо права відтоді змінено, файли з неї не повертаються.
        $trust = Get-BRAVODeployBackupTrust -RuntimeRoot $RuntimeRoot -BackupRoot $BackupRoot
        if (-not $trust.Allowed) { throw ($trust.Message + '; файли з неї не повернуто') }
        if ($trust.Message) { Write-Warn2 $trust.Message }

        $restore = Invoke-BRAVODeployExactRestore -RuntimeRoot $RuntimeRoot -BackupRoot $BackupRoot `
            -StagedRoot $staged -ExcludeFiles $excludeFiles -ExcludeDirs $excludeDirs
        Write-Note ('відновлено файлів: ' + @($restore.Restored).Count +
            ', видалено доданих новим релізом: ' + @($restore.Removed).Count)
        foreach ($r in @($restore.Removed)) { Write-Note ('видалено: ' + $r) }
        foreach ($e in @($restore.Errors)) { [void]$rollbackProblems.Add('відновлення: ' + $e) }

        $match = Test-BRAVODeployRuntimeMatchesManifest -RuntimeRoot $RuntimeRoot `
            -ManifestPath (Join-Path $BackupRoot 'RUNTIME_MANIFEST.json') -ExcludeDirs $excludeDirs
        foreach ($m in @($match.Problems)) { [void]$rollbackProblems.Add('runtime != старий manifest, ' + $m) }

        $restoredVersion = (Get-Content -LiteralPath (Join-Path $RuntimeRoot 'VERSION.json') -Raw -Encoding UTF8 | ConvertFrom-Json)
        if ([string]$restoredVersion.packageVersion -ne [string]$currentVersion.packageVersion) {
            [void]$rollbackProblems.Add('VERSION.json після відкату = ' + $restoredVersion.packageVersion +
                ', очікувалось ' + $currentVersion.packageVersion)
        }

        $filesRestored = ($rollbackProblems.Count -eq 0)

        # Завдання, які вперше зареєстрував BRAVO_SETUP нового комплекту.
        $removalFailures = @(Remove-BRAVODeployUpdaterNewTask)
        $script:NewTaskRemovalFailed = ($removalFailures.Count -gt 0)
        foreach ($failure in $removalFailures) { [void]$rollbackProblems.Add($failure) }

        # Якщо нову версію вже хтось запускав, старий комплект дав би код 35 і на
        # guard, і на кожному завданні: далі відкат не автоматичний.
        $newer = Get-BRAVODeployUpdaterNewerVersion -Version ([string]$currentVersion.packageVersion)
        if ($newer) {
            # Непідтверджені файли важливіші: тоді стан - Broken, а не «комплект цілий, але старіший».
            $script:VersionBlocked = $filesRestored
            [void]$rollbackProblems.Add('на сервері записано версію ' + $newer + ', вищу за відновлену ' +
                $currentVersion.packageVersion + ': відкат не завершено, BRAVO_SETUP старого комплекту не запускався')
        } else {
            Push-Location $RuntimeRoot
            try {
                $g2 = Invoke-BRAVODeployKitScript -Path (Join-Path $RuntimeRoot 'BRAVO_RUNTIME_GUARD.ps1')
                if ($g2 -ne 0) { [void]$rollbackProblems.Add('guard після відкату exit ' + $g2) }

                # Задачі Планувальника перереєстровуються з ВІДНОВЛЕНОГО комплекту:
                # крок 6 уже міг зареєструвати їх за визначенням нового релізу.
                $s2 = Invoke-BRAVODeployKitScript -Path (Join-Path $RuntimeRoot 'BRAVO_SETUP.ps1') -Arguments @('-Action', 'Scheduler', '-NoPause')
                foreach ($t in @(Suspend-BRAVODeployUpdaterTask -AfterSetup)) { $taskProblems.Add('не вимкнено завдання ' + $t) }
                if ((Get-BRAVODeploySetupExitVerdict -ExitCode $s2) -eq 'FAIL') { [void]$rollbackProblems.Add('BRAVO_SETUP -Action Scheduler після відкату exit ' + $s2) }

                $v2 = Invoke-BRAVODeployKitScript -Path (Join-Path $RuntimeRoot 'BRAVO_SETUP.ps1') -Arguments @('-ValidateOnly', '-NoPause')
                if ((Get-BRAVODeploySetupExitVerdict -ExitCode $v2) -eq 'FAIL') { [void]$rollbackProblems.Add('BRAVO_SETUP -ValidateOnly після відкату exit ' + $v2) }
            } finally {
                Pop-Location
            }
        }
    } catch {
        [void]$rollbackProblems.Add('виняток під час відкату: ' + $_.Exception.Message)
    }
    # Через змінну скрипта, а не return: вивід дочірніх скриптів гейтів потрапляє
    # у конвеєр функції і зіпсував би повернуте значення.
    $script:RollbackProblems = @($rollbackProblems.ToArray()) + @($taskProblems.ToArray())
    # Файли повернуто й підтверджено; не пройшли лише перевірки BRAVO_SETUP,
    # прибирання нових завдань чи пауза завдань.
    $script:RollbackKitRestored = ($filesRestored -and $script:RollbackProblems.Count -gt 0 -and
        @($rollbackProblems | Where-Object { $_ -notlike 'BRAVO_SETUP *' -and $removalFailures -notcontains $_ }).Count -eq 0)
}

$script:DeployStarted = $false
# Стан паузи завдань і комплекту runtime (BRAVO.Deploy.Quiesce.ps1).
$script:Quiesce = $null
$script:KitState = 'Untouched'
$script:VersionBlocked = $false
$script:RollbackKitRestored = $false
$script:NewTaskRemovalFailed = $false
$staged = $null
# Корінь комплекту, з якого запущено скрипт.
$script:KitRoot = Split-Path -Parent $PSScriptRoot
$script:RollbackProblems = @()
$script:RollbackFailed = $false
$script:Blockers = New-Object System.Collections.Generic.List[string]
function Add-Blocker { param([string]$T) Write-Bad $T; [void]$script:Blockers.Add($T) }

try {
# Політика "який артефакт можна розгортати" спільна з Install-BRAVOServer.ps1 і
# живе в одному екземплярі. Відсутність файлу зупиняє розкатку явно: тихо
# продовжити означало б оновлювати БЕЗ гейта.
$script:ReleaseGatePath = Join-Path $PSScriptRoot 'BRAVO.Deploy.ReleaseGate.ps1'
if (-not (Test-Path -LiteralPath $script:ReleaseGatePath -PathType Leaf)) {
    throw ('Поруч зі скриптом немає BRAVO.Deploy.ReleaseGate.ps1 (' + $script:ReleaseGatePath +
        '). Це файл політики гейта релізу — скопіюйте весь каталог deploy\, а не один скрипт.')
}
. $script:ReleaseGatePath

# Логіка точного відкату (#289) — окремий файл без robocopy, щоб набір файлів
# виконувався й перевірявся self-test на будь-якій ОС. Fail-closed, як і гейт.
$script:RollbackHelperPath = Join-Path $PSScriptRoot 'BRAVO.Deploy.Rollback.ps1'
if (-not (Test-Path -LiteralPath $script:RollbackHelperPath -PathType Leaf)) {
    throw ('Поруч зі скриптом немає BRAVO.Deploy.Rollback.ps1 (' + $script:RollbackHelperPath +
        '). Без нього автоматичний відкат неможливий — скопіюйте весь каталог deploy\, а не один скрипт.')
}
. $script:RollbackHelperPath

# Приватний staging (#545): каталог із захищеним DACL замість C:\Temp\BRAVO_UPDATE.
# Fail-closed, як і гейт: без нього розпаковувати комплект нема куди.
$script:StagingHelperPath = Join-Path $PSScriptRoot 'BRAVO.Deploy.Staging.ps1'
if (-not (Test-Path -LiteralPath $script:StagingHelperPath -PathType Leaf)) {
    throw ('Поруч зі скриптом немає BRAVO.Deploy.Staging.ps1 (' + $script:StagingHelperPath +
        '). Без нього комплект нема де безпечно розпакувати — скопіюйте весь каталог deploy\, а не один скрипт.')
}
. $script:StagingHelperPath

# Порядок версій, пауза завдань Планувальника й копія комплекту. Fail-closed, як і гейт.
foreach ($helperName in @('BRAVO.Deploy.Version.ps1', 'BRAVO.Deploy.Quiesce.ps1', 'BRAVO.Deploy.Backup.ps1')) {
    $helperPath = Join-Path $PSScriptRoot $helperName
    if (-not (Test-Path -LiteralPath $helperPath -PathType Leaf)) {
        throw ('Поруч зі скриптом немає ' + $helperName + ' (' + $helperPath +
            '). Нічого не змінено — скопіюйте весь каталог deploy\, а не один скрипт.')
    }
    . $helperPath
}

# Шляхи - повні й в одному вигляді ще до UAC: перезапущений процес має інший поточний
# каталог, а виключення даних з копії порівнюються як текст.
foreach ($pathParameter in @('RuntimeRoot', 'BackupRoot', 'ZipPath', 'StagingRoot')) {
    $pathValue = [string](Get-Variable -Name $pathParameter -ValueOnly)
    if (-not [string]::IsNullOrWhiteSpace($pathValue)) {
        Set-Variable -Name $pathParameter -Value (Resolve-BRAVODeployPath -Path $pathValue)
    }
}

# БЕЗ /MIR: нічого не видаляємо. /XF і /XD — site-specific стан, який є в runtime
# і якого немає в артефакті (.gitignore), плюс BRAVO.config, що в артефакті Є,
# але на сервері налаштований під цей сервер.
$excludeFiles = @('BRAVO.config', 'BRAVO.local.config', 'TOOLS_INTEGRITY.json',
                  'WinSCP.ini', 'BRAVO_OPERATION.lock')
# Каталоги даних - усі, які BRAVO створює в BackupRoot (типово це сам каталог
# комплекту). Ті самі імена виключає й копія комплекту на кроці 4.
$excludeDirs  = @('LOGS', 'MODEL', 'BLOG', 'BRAVOEXCH', 'BAZA', 'BAZA_APP', 'BAZA_WWW', 'MANIFESTS',
                  'RESTORE_DRILL', 'RESTORE_STAGING', 'artifacts')

# --- 0. Права й цілісність цілі --------------------------------------------

Write-Step '0. Передумови'

# Expand-Archive (крок 3) з'явився у PowerShell 5.0. Без цієї перевірки сервер
# рівня Legacy best-effort із PowerShell 4.0 проходив би весь preflight і падав
# аж на розпакуванні з невиразним "Expand-Archive не розпізнано".
# Саме 5.1, а не Major 5 (та сама умова, що в Install-BRAVOServer.ps1):
# PowerShell 5.0 runtime класифікує як Unsupported (Get-BRAVOOSSupportTier),
# тож після оновлення кожне завдання завершувалось би кодом 30.
if ([version]$PSVersionTable.PSVersion -lt [version]'5.1') {
    throw ('Для оновлення потрібен Windows PowerShell 5.1 (знайдено ' +
        $PSVersionTable.PSVersion.ToString() + '). Встановіть WMF 5.1 і повторіть запуск.')
}

if ([string]::IsNullOrWhiteSpace($Tag)) {
    throw ('Не задано -Tag: вкажіть версію, на яку оновлюєте, наприклад ' +
        '.\Update-BRAVOServer.ps1 -Tag v5.3.0. Нічого не змінено.')
}

$isElevated = ([Security.Principal.WindowsPrincipal] `
    [Security.Principal.WindowsIdentity]::GetCurrent()
).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
# Права адміністратора обов'язкові: скрипт пише у %ProgramFiles%, читає
# Планувальник і запускає BRAVO_SETUP. Замість відмови пропонуємо UAC —
# той самий контракт, що BRAVO_SETUP.ps1 (-NoElevation вимикає підняття й
# передається у перезапущений процес, щоб не було циклу).
#
# ExecutionPolicy тут НЕ послаблюється: перезапуск іде як
# "-NoLogo -NoProfile -File", без -ExecutionPolicy Bypass.

if (-not $isElevated) {
    if ($NoElevation -or -not [Environment]::UserInteractive) {
        throw ('Потрібні права адміністратора. Запустіть PowerShell від імені ' +
            'адміністратора або приберіть -NoElevation, щоб скрипт сам запросив UAC.')
    }
    if ([string]::IsNullOrWhiteSpace($PSCommandPath)) {
        throw 'Не вдалося визначити власний шлях для перезапуску з правами адміністратора.'
    }

    Write-Note 'права не підняті — запит UAC і перезапуск в елевованій консолі'

    $argumentParts = New-Object System.Collections.Generic.List[string]
    foreach ($fixed in @('-NoLogo', '-NoProfile', '-File', ('"' + $PSCommandPath + '"'))) {
        [void]$argumentParts.Add($fixed)
    }
    if (-not [string]::IsNullOrWhiteSpace($RuntimeRoot)) {
        [void]$argumentParts.Add('-RuntimeRoot'); [void]$argumentParts.Add('"' + $RuntimeRoot + '"')
    }
    if (-not [string]::IsNullOrWhiteSpace($Tag)) {
        [void]$argumentParts.Add('-Tag'); [void]$argumentParts.Add('"' + $Tag + '"')
    }
    if (-not [string]::IsNullOrWhiteSpace($ZipPath)) {
        [void]$argumentParts.Add('-ZipPath'); [void]$argumentParts.Add('"' + $ZipPath + '"')
    }
    if (-not [string]::IsNullOrWhiteSpace($StagingRoot)) {
        [void]$argumentParts.Add('-StagingRoot'); [void]$argumentParts.Add('"' + $StagingRoot + '"')
    }
    if (-not [string]::IsNullOrWhiteSpace($BackupRoot)) {
        [void]$argumentParts.Add('-BackupRoot'); [void]$argumentParts.Add('"' + $BackupRoot + '"')
    }
    if ($PreflightOnly) { [void]$argumentParts.Add('-PreflightOnly') }
    if ($AllowPrereleaseChannel) { [void]$argumentParts.Add('-AllowPrereleaseChannel') }
    if ($AcceptConfigDefaults) { [void]$argumentParts.Add('-AcceptConfigDefaults') }
    if ($Force) { [void]$argumentParts.Add('-Force') }
    if ($NoPause) { [void]$argumentParts.Add('-NoPause') }
    [void]$argumentParts.Add('-NoElevation')

    $powerShellPath = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $elevated = Start-Process -FilePath $powerShellPath `
        -ArgumentList ($argumentParts -join ' ') `
        -Verb RunAs -Wait -PassThru -WindowStyle Normal

    # Елевований прогін іде в ОКРЕМОМУ вікні, тому батьківський процес мусить
    # сказати, чим він скінчився. Без цього оператор бачив лише "запит UAC" і
    # одразу "Натисніть Enter" — без жодної ознаки, спрацювало щось чи ні.
    if ($null -eq $elevated) {
        throw 'UAC-перезапуск не повернув об''єкт процесу — підняття прав не відбулося.'
    }
    $elevatedCode = [int]$elevated.ExitCode
    Write-Host ''
    if ($elevatedCode -eq 0) {
        Write-Ok 'елевований прогін завершився успішно (код 0)'
    } else {
        Write-Bad ('елевований прогін завершився кодом ' + $elevatedCode)
        Write-Host '  Вивід ішов в ОКРЕМЕ вікно. Якщо воно закрилося раніше, ніж ви встигли' -ForegroundColor Yellow
        Write-Host '  прочитати, запустіть скрипт з консолі, відкритої через "Запуск від імені' -ForegroundColor Yellow
        Write-Host '  адміністратора" — тоді весь вивід лишиться в одному вікні.' -ForegroundColor Yellow
    }
    exit $elevatedCode
}
Write-Ok 'запущено з піднятими правами'

# Позначка попереднього прогону читається першою: перерване оновлення могло
# лишити комплект частково заміненим, а завдання вимкненими.
$interrupted = Resolve-BRAVODeployInterruptedUpdate -MarkerPath (Get-BRAVODeployUpdateMarkerPath) `
    -RuntimeRoot $RuntimeRoot -ExcludeDirs $excludeDirs -ExcludeFiles $excludeFiles -ReadOnly:$PreflightOnly `
    -KitRoot $script:KitRoot -ScriptPath $PSCommandPath -NewerVersionCheck {
        param($Version, $StagedRoot)
        Get-BRAVODeployUpdaterNewerVersion -Version $Version -StagedRoot $StagedRoot
    } -TaskRegistration {
        # Той самий порядок, що й у відкаті: guard, потім BRAVO_SETUP відновленого комплекту.
        Push-Location $RuntimeRoot
        try {
            $guardCode = Invoke-BRAVODeployKitScript -Path (Join-Path $RuntimeRoot 'BRAVO_RUNTIME_GUARD.ps1')
            if ($guardCode -ne 0) { return ('BRAVO_RUNTIME_GUARD.ps1 exit ' + $guardCode) }
            $setupCode = Invoke-BRAVODeployKitScript -Path (Join-Path $RuntimeRoot 'BRAVO_SETUP.ps1') -Arguments @('-Action', 'Scheduler', '-NoPause')
            if ((Get-BRAVODeploySetupExitVerdict -ExitCode $setupCode) -eq 'FAIL') { return ('BRAVO_SETUP -Action Scheduler exit ' + $setupCode) }
        } finally {
            Pop-Location
        }
    }
Write-BRAVODeployMessageList $interrupted.Messages
if (-not $interrupted.CanContinue) { exit 2 }

foreach ($required in @('VERSION.json', 'BRAVO_RUNTIME_GUARD.ps1', 'BRAVO_SETUP.ps1', 'BRAVO_CONFIG_LOADER.ps1')) {
    if (-not (Test-Path -LiteralPath (Join-Path $RuntimeRoot $required) -PathType Leaf)) {
        throw ("Не схоже на runtime-корінь BRAVO (немає $required): " + $RuntimeRoot)
    }
}
$currentVersion = (Get-Content -LiteralPath (Join-Path $RuntimeRoot 'VERSION.json') -Raw -Encoding UTF8 | ConvertFrom-Json)
Write-Ok ('runtime: ' + $RuntimeRoot)
Write-Ok ('встановлено зараз: ' + $currentVersion.packageVersion + ' / ' + $currentVersion.releaseChannel +
          ' (buildId ' + $currentVersion.buildId + ')')

$targetVersion = $Tag.TrimStart('v')
$versionOrder = Get-BRAVODeployVersionOrderDecision `
    -GuardPaths @((Join-Path (Split-Path -Parent $PSScriptRoot) 'BRAVO_RUNTIME_GUARD.ps1'),
                  (Join-Path $RuntimeRoot 'BRAVO_RUNTIME_GUARD.ps1')) `
    -InstalledVersion ([string]$currentVersion.packageVersion) -TargetVersion $targetVersion -RuntimeRoot $RuntimeRoot `
    -StatePath (Join-Path ([Environment]::GetFolderPath('CommonApplicationData')) 'BRAVO\State\BRAVO_VERSION_STATE.json') `
    -AllowDowngrade $env:BRAVO_ALLOW_DOWNGRADE
if (-not $versionOrder.Allowed) { throw $versionOrder.Message }
if ($versionOrder.Severity -eq 'Warning') { Write-Warn2 $versionOrder.Message } else { Write-Ok $versionOrder.Message }
if ($currentVersion.packageVersion -eq $targetVersion -and -not $Force) {
    Write-Warn2 ('Версія ' + $targetVersion + ' вже встановлена. Для повторного розгортання додайте -Force.')
    if (-not $PreflightOnly) { exit 0 }
}

# --- 1. Preflight: поріг вільного місця -------------------------------------
# Головна пастка 5.2.4: Archive тепер толерує below-floor, а Maintenance —
# НІ (спільний ключ Limits.MinimumFreeSpaceGB). Сервер із завищеним порогом
# проходить архівацію і мовчки валить нічне обслуговування з exit 60.

Write-Step '1. Preflight: поріг вільного місця (пастка асиметрії Archive/Maintenance)'

$configPath = Join-Path $RuntimeRoot 'BRAVO.config'

# Ефективна конфігурація - та, з якою працюють завдання ВСТАНОВЛЕНОГО комплекту
# (Get-BRAVODeployInstalledKitConfiguration, BRAVO.Deploy.Version.ps1). Комплект
# 5.3 сам BRAVO.config не виконує: якщо файл лишився після оновлення з 5.2.x,
# папку й імена завдань, operation lock і поріг місця з нього брати не можна.
$installedKitIgnoresLegacyConfig = Test-BRAVODeployInstalledKitIgnoresLegacyConfig -RuntimeRoot $RuntimeRoot
$effective = Get-BRAVODeployInstalledKitConfiguration -RuntimeRoot $RuntimeRoot `
    -IgnoresLegacyConfig $installedKitIgnoresLegacyConfig
if ($installedKitIgnoresLegacyConfig -and (Test-Path -LiteralPath $configPath -PathType Leaf)) {
    Write-Note ('встановлений комплект не читає BRAVO.config: конфігурацію взято з вбудованих значень і BRAVO.local.config')
}
$floor = [double]$effective.Floor
$excluded = @($effective.Excluded)
$limsRoot = [string]$effective.LimsRoot
$taskPathFromConfig = [string]$effective.TaskPath
$operationLockPath = [string]$effective.LockPath
if ([string]::IsNullOrWhiteSpace($operationLockPath)) {
    $operationLockPath = Join-Path ([Environment]::GetFolderPath('CommonApplicationData')) 'BRAVO\Locks\BRAVO_OPERATION.lock'
}
Write-Note ('ефективний поріг MinimumFreeSpaceGB: ' + $floor + ' GB')
Write-Note ('виключення ExcludedDrives: ' + $(if ($excluded.Count) { $excluded -join ', ' } else { '(немає)' }))
Write-Note ('EffectiveLIMSRoot (робочий том Maintenance): ' + $limsRoot)

$limsDrive = ''
try { $limsDrive = ([IO.Path]::GetPathRoot($limsRoot)).TrimEnd('\').ToUpperInvariant() } catch { }

$excludedNorm = @($excluded | ForEach-Object { ([string]$_).TrimEnd('\', ':').ToUpperInvariant() })
$rows = New-Object System.Collections.Generic.List[object]
foreach ($d in ([IO.DriveInfo]::GetDrives() | Where-Object { $_.DriveType -eq [IO.DriveType]::Fixed -and $_.IsReady })) {
    $letter = ($d.Name).TrimEnd('\').ToUpperInvariant()
    $totalGB = [math]::Round($d.TotalSize / 1GB, 2)
    $freeGB  = [math]::Round($d.AvailableFreeSpace / 1GB, 2)
    $isExcluded = $excludedNorm -contains $letter.TrimEnd(':')
    $isLims = ($letter -eq $limsDrive)

    $verdict = 'OK'
    if ($totalGB -lt $floor) { $verdict = 'ПОРІГ ВИЩЕ ЗА ЄМНІСТЬ' }
    elseif ($freeGB -lt $floor) { $verdict = 'НИЖЧЕ ПОРОГУ' }

    [void]$rows.Add([pscustomobject]@{
        Диск = $letter; ЄмністьGB = $totalGB; ВільноGB = $freeGB
        ПорігGB = $floor; Виключено = $isExcluded; ROOT_LIMS = $isLims; Вердикт = $verdict
    })
}
$rows | Format-Table -AutoSize | Out-String | Write-Host

foreach ($r in $rows) {
    if ($r.Вердикт -eq 'OK') { continue }
    if ($r.ROOT_LIMS) {
        Add-Blocker ("Том $($r.Диск) — робочий том Maintenance (ROOT_LIMS), і він $($r.Вердикт) " +
            "(вільно $($r.ВільноGB) GB, ємність $($r.ЄмністьGB) GB, поріг $($r.ПорігGB) GB). " +
            "BRAVO_MAINTENANCE впаде з BelowFallbackFloorNoEstimate і exit 60 при першому ж нічному прогоні.")
    } elseif (-not $r.Виключено) {
        Write-Warn2 ("Том $($r.Диск) $($r.Вердикт) — health-попередження на кожному прогоні (exit 10, ALERTS). " +
            "Не блокує оновлення.")
    }
}
if ($script:Blockers.Count -eq 0) { Write-Ok 'поріг сумісний і з архівацією, і з обслуговуванням' }

# --- 2. Preflight: жодне завдання BRAVO не виконується ----------------------

Write-Step '2. Preflight: стан завдань Планувальника'

$taskPath = $taskPathFromConfig
if ([string]::IsNullOrWhiteSpace($taskPath)) { $taskPath = '\BRAVO\' }
$running = @()
try {
    $running = @(Get-ScheduledTask -TaskPath $taskPath -ErrorAction Stop |
        Where-Object { $_.State -eq 'Running' })
} catch {
    Write-Warn2 ('не вдалося прочитати завдання ' + $taskPath + ': ' + $_.Exception.Message)
}
if ($running.Count -gt 0) {
    Add-Blocker ('Виконуються завдання BRAVO: ' + (($running | ForEach-Object { $_.TaskName }) -join ', ') +
        '. Оновлення під час прогону пошкодить комплект.')
} else {
    Write-Ok ('жодне завдання в ' + $taskPath + ' не виконується')
}
# Без цього відкат не має чим підтвердити, що повернув саме те, що було.
$installedMatch = $null
try {
    $installedMatch = Test-BRAVODeployRuntimeMatchesManifest -RuntimeRoot $RuntimeRoot `
        -ManifestPath (Join-Path $RuntimeRoot 'RUNTIME_MANIFEST.json') -ExcludeDirs $excludeDirs
} catch {
    Write-Warn2 ('не вдалося звірити встановлений комплект з RUNTIME_MANIFEST.json: ' + $_.Exception.Message)
}
if ($null -eq $installedMatch -or -not $installedMatch.IsMatch) {
    Write-Warn2 ('встановлений комплект не збігається з власним RUNTIME_MANIFEST.json' +
        $(if ($null -ne $installedMatch) { ' (' + (@($installedMatch.Problems | Select-Object -First 5) -join '; ') + ')' } else { '' }) +
        ': автоматичний відкат неможливо буде підтвердити (код 2), і завдання BRAVO лишаться вимкненими. Усуньте розбіжності до оновлення.')
}
if (Test-BRAVODeployOperationLockBusy -Path $operationLockPath) {
    Add-Blocker ('Операція BRAVO виконується (запущена вручну або за розкладом): зайнятий ' + $operationLockPath +
        '. Дочекайтеся її завершення.')
}

# Місце для копії комплекту - ще до завантаження й вимкнення завдань.
if ([string]::IsNullOrWhiteSpace($BackupRoot)) {
    $BackupRoot = $RuntimeRoot.TrimEnd('\') + '.old_' + $currentVersion.packageVersion +
        '_' + (Get-Date -Format 'yyyyMMdd_HHmmss')
}
$backupExcludePath = @(Get-BRAVODeployBackupExcludePath -RuntimeRoot $RuntimeRoot -DataRoot ([string]$effective.DataRoot) `
    -DirectoryNames $excludeDirs)
$backupPlan = Get-BRAVODeployBackupPlan -RuntimeRoot $RuntimeRoot -BackupRoot $BackupRoot -ExcludePath $backupExcludePath
if (-not $backupPlan.Allowed) { Add-Blocker $backupPlan.Message }
elseif ($backupPlan.Severity -eq 'Warning') { Write-Warn2 $backupPlan.Message }
else { Write-Ok $backupPlan.Message }

# Лише коли решта preflight пройдена: перевірка триває довше за них усі.
if ($script:Blockers.Count -eq 0) {
    Write-Note 'перевірка встановленого комплекту: BRAVO_SETUP.ps1 -ValidateOnly'
    $newerRecorded = Get-BRAVODeployNewerRecordedVersion -Version ([string]$currentVersion.packageVersion) -RuntimeRoot $RuntimeRoot `
        -GuardPaths @((Join-Path (Split-Path -Parent $PSScriptRoot) 'BRAVO_RUNTIME_GUARD.ps1'),
                      (Join-Path $RuntimeRoot 'BRAVO_RUNTIME_GUARD.ps1')) `
        -StatePath (Join-Path ([Environment]::GetFolderPath('CommonApplicationData')) 'BRAVO\State\BRAVO_VERSION_STATE.json')
    $installedCheck = Get-BRAVODeployInstalledKitDecision -RuntimeRoot $RuntimeRoot -NewerRecordedVersion $newerRecorded -Force:$Force
    if (-not $installedCheck.Allowed) { Add-Blocker $installedCheck.Message }
    elseif ($installedCheck.Severity -eq 'Warning') { Write-Warn2 $installedCheck.Message }
    else { Write-Ok $installedCheck.Message }
}

if ($script:Blockers.Count -gt 0) {
    Write-Step 'ЗУПИНЕНО — блокери preflight'
    foreach ($b in $script:Blockers) { Write-Host ('  - ' + $b) -ForegroundColor Red }
    exit 1
}
if ($PreflightOnly) {
    if (Test-Path -LiteralPath $configPath -PathType Leaf) {
        Write-Note ('оновлення на 5.3 ще перевірить, чи перенесено BRAVO.config у BRAVO.local.config і який ' +
            '-ConfigPath мають завдання; для цього потрібен розпакований комплект, тому preflight цього не показує.')
    }
    Write-Step 'Preflight пройдено (-PreflightOnly: нічого не змінено)'
    exit 0
}

# --- 3. Артефакт ------------------------------------------------------------

Write-Step ('3. Артефакт ' + $Tag)

# Staging (#545): щоразу новий приватний каталог (лише Administrators і SYSTEM,
# без успадкування) замість C:\Temp\BRAVO_UPDATE, який може створити й
# контролювати звичайний користувач. Усе, що далі розпаковується й копіюється
# в runtime, лежить лише тут.
if (-not [string]::IsNullOrWhiteSpace($StagingRoot)) {
    Write-Warn2 ('-StagingRoot ' + $StagingRoot + ' ігнорується: staging завжди приватний каталог ' +
        'у $env:SystemRoot\Temp із захищеними правами (#545).')
}
$privateStagingRoot = Join-Path (Get-BRAVODeployPrivateDirectoryBase) ('BRAVO_UPDATE_' + [guid]::NewGuid().ToString('N'))
New-BRAVODeployPrivateDirectory -Path $privateStagingRoot
Write-Ok ('приватний staging: ' + $privateStagingRoot)
$downloadDir = Join-Path $privateStagingRoot 'download'

if ([string]::IsNullOrWhiteSpace($ZipPath)) {
    [void](New-Item -ItemType Directory -Path $downloadDir)
    # TLS 1.2 не є дефолтом на серверах 2016 (ROADMAP P3.2a крок 1).
    [Net.ServicePointManager]::SecurityProtocol =
        [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $zipName = 'BRAVO-Toolkit-' + $targetVersion + '.zip'
    $base = 'https://github.com/ekucher/BRAVO-Toolkit/releases/download/' + $Tag + '/'
    $ZipPath = Join-Path $downloadDir $zipName
    Write-Note ('завантаження ' + $base + $zipName)
    Invoke-WebRequest -Uri ($base + $zipName) -OutFile $ZipPath -UseBasicParsing
    Invoke-WebRequest -Uri ($base + $zipName + '.sha256') -OutFile ($ZipPath + '.sha256') -UseBasicParsing
    # release-manifest.json — окремий ассет релізу, тобто джерело провенансу,
    # незалежне від самого архіву. Помилка завантаження не зупиняє оновлення:
    # релізи до появи маніфесту його не мають, а без нього лишаються внутрішні
    # інваріанти комплекту (їх перевіряє гейт нижче).
    try {
        Invoke-WebRequest -Uri ($base + 'release-manifest.json') `
            -OutFile (Join-Path $downloadDir 'release-manifest.json') -UseBasicParsing
    } catch {
        Write-Warn2 ('release-manifest.json не завантажено: ' + $_.Exception.Message)
    }
} else {
    if (-not (Test-Path -LiteralPath $ZipPath -PathType Leaf)) { throw ('Архів не знайдено: ' + $ZipPath) }
}

# Супутні файли релізу (.sha256, release-manifest.json) — поруч із вихідним
# архівом; читаються один раз, у пам'ять.
$sourceZipPath = $ZipPath
$sourceZipDirectory = Split-Path -Parent $sourceZipPath
$shaFile = $sourceZipPath + '.sha256'
if (-not (Test-Path -LiteralPath $shaFile -PathType Leaf)) {
    throw ('Немає файлу контрольної суми: ' + $shaFile + ' — покладіть його поруч із архівом.')
}
$expected = (((Get-Content -LiteralPath $shaFile -Raw).Trim()) -split '\s+')[0].ToLowerInvariant()

# Архів оператора може лежати в каталозі, доступному іншим на запис. Тому SHA-256
# рахується на копії в приватному staging, і розпаковується саме ця копія: між
# перевіркою й розпакуванням підмінити байти нікому (#545).
$ZipPath = Join-Path $privateStagingRoot (Split-Path -Leaf $sourceZipPath)
if (-not [string]::Equals($sourceZipPath, $ZipPath, [StringComparison]::OrdinalIgnoreCase)) {
    Copy-Item -LiteralPath $sourceZipPath -Destination $ZipPath
}
$actual = (Get-FileHash -LiteralPath $ZipPath -Algorithm SHA256).Hash.ToLowerInvariant()
if ($expected -ne $actual) { throw ('SHA-256 не збігається. очікувано=' + $expected + ' фактично=' + $actual) }
Write-Ok ('sha256 ' + $actual)

$staged = Join-Path $privateStagingRoot 'staged'
Expand-Archive -LiteralPath $ZipPath -DestinationPath $staged

$stagedVersion = (Get-Content -LiteralPath (Join-Path $staged 'VERSION.json') -Raw -Encoding UTF8 | ConvertFrom-Json)
if ([string]$stagedVersion.packageVersion -ne $targetVersion) {
    throw ('У комплекті версія ' + $stagedVersion.packageVersion + ', очікувалась ' + $targetVersion)
}
Write-Ok ('розпаковано: ' + $stagedVersion.packageVersion + ' / ' + $stagedVersion.releaseChannel +
          ' (sourceCommit ' + $stagedVersion.sourceCommit + ')')

# --- Гейт релізу ------------------------------------------------------------
# Доти оновлення НЕ перевіряло канал релізу взагалі — лише друкувало його.
# Тобто prerelease-комплект приїжджав на сервер установи без жодного рішення.
# Політика й тексти — спільні з Install-BRAVOServer.ps1 (BRAVO.Deploy.ReleaseGate.ps1).

# Конвенція одна: release-manifest.json лежить поруч з архівом — і коли його
# завантажив цей скрипт, і коли оператор приніс zip разом з ассетами релізу.
$releaseManifestPath = Join-Path $sourceZipDirectory 'release-manifest.json'
$releaseManifest = $null
if (Test-Path -LiteralPath $releaseManifestPath -PathType Leaf) {
    try {
        $releaseManifest = (Get-Content -LiteralPath $releaseManifestPath -Raw -Encoding UTF8 | ConvertFrom-Json)
    } catch {
        throw ('release-manifest.json пошкоджений (' + $releaseManifestPath + '): ' + $_.Exception.Message +
            ' — провенанс не підтверджується, оновлення зупинено.')
    }
}

$provenance = Get-BRAVODeployProvenanceVerdict -VersionMetadata $stagedVersion `
    -ReleaseManifest $releaseManifest -ArtifactSha256 $actual -ExpectedTag $Tag
if (-not $provenance.IsValid) {
    throw $provenance.Message
}
if ($provenance.Severity -eq 'Warning') { Write-Warn2 $provenance.Message } else { Write-Ok $provenance.Message }

$channelDecision = Get-BRAVODeployReleaseChannelDecision -VersionMetadata $stagedVersion `
    -AllowPrereleaseChannel:$AllowPrereleaseChannel
if (-not $channelDecision.Allowed) {
    throw $channelDecision.Message
}
if ($channelDecision.OverrideUsed) { Write-Warn2 $channelDecision.Message } else { Write-Ok $channelDecision.Message }

# Копіювання поверх НЕ видаляє файлів. Скрипт .ps1/.psm1/.psd1, якого немає
# в новому RUNTIME_MANIFEST.json, після оновлення лишиться в комплекті — і
# BRAVO_RUNTIME_GUARD заблокує запуск кодом 33 ("сторонні скрипти в
# комплекті"). Тому шукаємо такі файли ДО заміни, а не після провалу гейта.
#
# Це загальна перевірка замість припущення "між версією X і цільовою нічого
# не видалено": вона однаково працює для будь-якої встановленої версії.
# Файли не видаляються автоматично — видалення в production-каталозі
# лишається рішенням оператора.

$stagedManifest = Get-Content -LiteralPath (Join-Path $staged 'RUNTIME_MANIFEST.json') `
    -Raw -Encoding UTF8 | ConvertFrom-Json
$expectedRelative = New-Object 'System.Collections.Generic.HashSet[string]' `
    ([StringComparer]::OrdinalIgnoreCase)
foreach ($property in $stagedManifest.files.PSObject.Properties) {
    [void]$expectedRelative.Add($property.Name)
}

# Той самий набір виключень, що в BRAVO_RUNTIME_GUARD.ps1.
$guardExclusion = '^(LOGS|\.git|\.vscode|\.claude|local-backups)[\\/]'
$runtimePrefixLength = $RuntimeRoot.TrimEnd('\', '/').Length + 1
$orphans = New-Object System.Collections.Generic.List[string]
foreach ($file in (Get-ChildItem -LiteralPath $RuntimeRoot -Recurse -File -ErrorAction SilentlyContinue)) {
    if (@('.ps1', '.psm1', '.psd1') -notcontains $file.Extension.ToLowerInvariant()) { continue }
    $relative = $file.FullName.Substring($runtimePrefixLength)
    if ($relative -match $guardExclusion) { continue }
    if (-not $expectedRelative.Contains($relative)) { [void]$orphans.Add($relative) }
}

if ($orphans.Count -gt 0) {
    Write-Bad ('у комплекті ' + $orphans.Count + ' скрипт(ів), яких немає в новому маніфесті:')
    foreach ($o in $orphans) { Write-Host ('      ' + $o) -ForegroundColor Red }
    Write-Host ''
    Write-Host '  Копіювання поверх їх не видалить, і після оновлення BRAVO_RUNTIME_GUARD' -ForegroundColor Yellow
    Write-Host '  заблокує запуск кодом 33. Приберіть їх (зберігши власну копію) і' -ForegroundColor Yellow
    Write-Host '  повторіть. Типові кандидати після давніх оновлень поверх — застарілі' -ForegroundColor Yellow
    Write-Host '  кореневі бібліотеки BRAVO_COMPATIBILITY.ps1, BRAVO_CREDENTIALS.ps1,' -ForegroundColor Yellow
    Write-Host '  BRAVO_HELPER_LOGGING.ps1, BRAVO_NOTIFICATION.ps1, BRAVO_ARCHIVE_HELPERS.ps1,' -ForegroundColor Yellow
    Write-Host '  BRAVO_ARCHIV_RUNTIME.ps1, BRAVO_SYSTEM_HELPERS.ps1 (README §10, пункт 4).' -ForegroundColor Yellow
    exit 1
}
Write-Ok 'сторонніх скриптів у комплекті немає'

# Папка, куди завдання запише інсталятор нового комплекту. Порожньо - та сама,
# що у встановленого (комплект, який ще постачає BRAVO.config).
$installerTaskFolder = ''

# --- Перенесення BRAVO.config ------------------------------------------------
# До backup і першої зміни runtime. Усі перевірки робить код НОВОГО комплекту
# (його правила й діятимуть), лише після звірки staged-дерева з
# RUNTIME_MANIFEST.json. Політика й тексти — BRAVO.Deploy.ReleaseGate.ps1.
# Комплект, який ще постачає BRAVO.config (5.2.x), читає його й далі.
if (-not (Test-Path -LiteralPath (Join-Path $staged 'BRAVO.config') -PathType Leaf)) {
    $deltaIntegrity = Test-BRAVODeployRuntimeMatchesManifest -RuntimeRoot $staged `
        -ManifestPath (Join-Path $staged 'RUNTIME_MANIFEST.json')
    if (-not $deltaIntegrity.IsMatch) {
        throw ('Комплект у staging не збігається з власним RUNTIME_MANIFEST.json (' +
            (@($deltaIntegrity.Problems) -join '; ') + '). Runtime не змінено. Візьміть комплект заново й повторіть запуск.')
    }

    # Результати всіх трьох перевірок показуються разом, і лише потім — зупинка:
    # інакше оператор дізнавався б про них по одній за запуск.
    # -AcceptConfigDefaults стосується тільки третьої.
    $configDecisions = @()

    # 1) BRAVO.local.config сервера за правилами нового комплекту.
    # Дочірній процес: завантажувач змінює глобальний стан. Його stderr може
    # містити рядок із файлу конфігурації, тому не друкується.
    $siteDeltaTool = Join-Path $staged 'deploy\Get-BRAVOConfigSiteDelta.ps1'
    $serverConfigRoot = $RuntimeRoot.TrimEnd('\')
    $invokeSiteDeltaTool = {
        param([string[]]$ToolArguments)
        # Під 'Stop' перенаправлений stderr нативного процесу став би винятком.
        $ErrorActionPreference = 'Continue'
        & powershell.exe -NoProfile -NonInteractive -File $siteDeltaTool -RuntimeRoot $staged `
            -ConfigRoot $serverConfigRoot @ToolArguments 2>$null
    }
    $installerTaskPath = ''
    if (Test-Path -LiteralPath (Join-Path $RuntimeRoot 'BRAVO.local.config') -PathType Leaf) {
        $localConfigReport = (& $invokeSiteDeltaTool @('-ValidateLocalConfigOnly')) -join "`n"
        $localConfigError = $(if ($LASTEXITCODE -ne 0) { Get-BRAVODeployConfigDeltaFailureText -ExitCode $LASTEXITCODE } else { '' })
        $localConfigDecision = Get-BRAVODeployLocalConfigDecision -ReportText $localConfigReport -ReportError $localConfigError
        $installerTaskPath = $localConfigDecision.TaskPath
        $configDecisions += $localConfigDecision
    }

    # 2) Файли конфігурації, з якими насправді працюють завдання.
    $taskConfigReport = Get-BRAVODeployTaskConfigPathReport -StagedRoot $staged -RuntimeRoot $RuntimeRoot -TaskPath $taskPath `
        -InstallerTaskPath $installerTaskPath
    $taskConfigDecision = Get-BRAVODeployTaskConfigPathDecision -Items $taskConfigReport.Items `
        -Problems $taskConfigReport.Problems -RuntimeRoot $RuntimeRoot
    $configDecisions += $taskConfigDecision

    # 3) Неперенесені налаштування BRAVO.config, якщо він ще діє.
    if (Test-BRAVODeployLegacyConfigCheckRequired `
            -LegacyConfigPresent (Test-Path -LiteralPath $configPath -PathType Leaf) `
            -ArtifactShipsLegacyConfig $false `
            -InstalledKitIgnoresLegacyConfig (Test-BRAVODeployInstalledKitIgnoresLegacyConfig -RuntimeRoot $RuntimeRoot) `
            -TasksUseLegacyConfig $taskConfigDecision.TasksUseLegacyConfig) {
        $deltaPath = Join-Path $privateStagingRoot 'BRAVO_CONFIG_DELTA.txt'
        $deltaText = ''
        $deltaError = ''
        try {
            & $invokeSiteDeltaTool @('-OutputPath', $deltaPath) | Out-Null
            if ($LASTEXITCODE -ne 0) { throw (Get-BRAVODeployConfigDeltaFailureText -ExitCode $LASTEXITCODE) }
            $deltaText = [System.IO.File]::ReadAllText($deltaPath, [System.Text.Encoding]::UTF8)
        } catch {
            $deltaError = $_.Exception.Message
        }
        $configDecision = Get-BRAVODeployLegacyConfigDecision -DeltaText $deltaText -DeltaError $deltaError `
            -AcceptConfigDefaults:$AcceptConfigDefaults
        $configDecisions += $configDecision
        if (-not $configDecision.Allowed -and @($configDecision.PendingPaths).Count -gt 0) {
            Write-Note ('готові рядки для BRAVO.local.config: ' + $deltaPath)
        }
    }

    foreach ($decision in $configDecisions) {
        if (-not $decision.Allowed) { Write-Bad $decision.Message }
        elseif ($decision.Severity -eq 'Warning') { Write-Warn2 $decision.Message }
        else { Write-Ok $decision.Message }
    }
    $configStopCount = @($configDecisions | Where-Object { -not $_.Allowed }).Count
    if ($configStopCount -gt 0) {
        throw ('Перехід на новий комплект зупинено до backup, runtime не змінено. Не пройдено перевірок конфігурації: ' +
            $configStopCount + ' (див. рядки вище). Усуньте всі причини й повторіть запуск.')
    }

    # Те саме правило, що в Get-BRAVODeployTaskConfigPathReport: schedulerSettings.TaskPath
    # з BRAVO.local.config, а без нього - папка за замовчуванням нового комплекту.
    $installerTaskFolder = $installerTaskPath
    if ([string]::IsNullOrWhiteSpace($installerTaskFolder)) {
        $installerTaskFolder = [string]@(Get-BRAVODeployInstallerTaskLiteral -StagedRoot $staged -Key TaskPath)[0]
    }
}

# --- 4. Backup копіюванням --------------------------------------------------

Write-Step '4. Backup поточного комплекту'

if (Test-Path -LiteralPath $BackupRoot) { throw ('Каталог backup вже існує: ' + $BackupRoot) }
# Після preflight на том могли писати інші, зокрема й сам staging.
$backupPlan = Get-BRAVODeployBackupPlan -RuntimeRoot $RuntimeRoot -BackupRoot $BackupRoot -ExcludePath $backupExcludePath
if (-not $backupPlan.Allowed) { throw ($backupPlan.Message + ' Runtime і завдання не змінено.') }

# Планувальник не має запустити завдання на напівзаміненому комплекті: ні в папці
# встановленого комплекту, ні в тій, куди завдання запише інсталятор нового.
$script:Quiesce = New-BRAVODeployQuiesce -TaskPath $taskPath -OtherTaskPath @($installerTaskFolder) -LockPath $operationLockPath `
    -MarkerPath (Get-BRAVODeployUpdateMarkerPath) -RuntimeRoot $RuntimeRoot -BackupRoot $BackupRoot `
    -FromVersion ([string]$currentVersion.packageVersion) -ToVersion $targetVersion `
    -StagedRoot $staged `
    -ManagedNames (@($effective.TaskNames) + @(Get-BRAVODeployInstallerTaskLiteral -StagedRoot $staged -Key TaskName))
$notDisabled = @(Suspend-BRAVODeployUpdaterTask)
if ($notDisabled.Count -gt 0) {
    throw ('Не вдалося вимкнути завдання Планувальника: ' + ($notDisabled -join '; ') + '. Runtime не змінено.')
}
Write-Ok ('завдання BRAVO вимкнено на час оновлення: ' + @($script:Quiesce.EnabledBefore).Count)
if (@($script:Quiesce.TaskPaths).Count -gt 1) {
    Write-Note ('папки завдань (встановлений комплект; новий комплект): ' + (@($script:Quiesce.TaskPaths) -join '; '))
}
$stillRunning = @(Wait-BRAVODeployKitTaskIdle -State $script:Quiesce)
if ($stillRunning.Count -gt 0) {
    throw ('Виконуються завдання BRAVO: ' + ($stillRunning -join ', ') + '. Runtime не змінено; повторіть запуск пізніше.')
}

Write-Note ('копіювання (НЕ перейменування) у ' + $BackupRoot)
$rcBackup = New-BRAVODeployBackupCopy -RuntimeRoot $RuntimeRoot -BackupRoot $BackupRoot -ExcludePath $backupExcludePath
# Відкат візьме файли звідси, тому копія звіряється до заміни. Якщо сам комплект не
# збігався з маніфестом, про це вже попередив preflight.
if ($null -ne $installedMatch -and $installedMatch.IsMatch) {
    $backupMatch = Test-BRAVODeployRuntimeMatchesManifest -RuntimeRoot $BackupRoot `
        -ManifestPath (Join-Path $BackupRoot 'RUNTIME_MANIFEST.json') -ExcludeDirs $excludeDirs
    if (-not $backupMatch.IsMatch) {
        throw ('Копія комплекту ' + $BackupRoot + ' не збігається з його RUNTIME_MANIFEST.json (' +
            (@($backupMatch.Problems | Select-Object -First 5) -join '; ') + '). Runtime не змінено. Видаліть копію й повторіть запуск.')
    }
}
$backupSizeText = Format-BRAVODeployByteSize -Bytes $backupPlan.Bytes
Write-Ok ('копію комплекту створено: ' + $BackupRoot + ', ' + $backupSizeText + ' (robocopy код ' + $rcBackup + ')')
$backupSkipped = @($backupExcludePath | Where-Object { Test-Path -LiteralPath $_ -PathType Container })
if ($backupSkipped.Count -gt 0) {
    Write-Note ('журнали й дані до копії не входять, їх не змінюють ні оновлення, ні відкат: ' + ($backupSkipped -join '; '))
}

# --- 5. Розгортання поверх --------------------------------------------------

Write-Step '5. Розгортання комплекту'

# Остання звірка ДО першої зміни runtime (#545). Спершу staged-дерево == усі
# записи перевіреної копії архіву: кожен файл, який скопіює robocopy, будь-якого
# розширення. Далі — RUNTIME_MANIFEST.json комплекту (той самий критерій, що
# BRAVO_RUNTIME_GUARD після заміни). Файл, змінений після SHA-256 архіву,
# зупиняє оновлення тут, а не гейтом після robocopy.
$stagedArchiveMatch = Test-BRAVODeployStagedTreeMatchesArchive -ArchivePath $ZipPath -StagedRoot $staged
if (-not $stagedArchiveMatch.IsMatch) {
    throw ('Staged-комплект не збігається з перевіреним архівом (' +
        (@($stagedArchiveMatch.Problems | Select-Object -First 10) -join '; ') +
        $(if (@($stagedArchiveMatch.Problems).Count -gt 10) { '; ...' } else { '' }) +
        '). Runtime не змінено. Візьміть комплект заново й повторіть запуск.')
}
$stagedIntegrity = Test-BRAVODeployRuntimeMatchesManifest -RuntimeRoot $staged `
    -ManifestPath (Join-Path $staged 'RUNTIME_MANIFEST.json')
if (-not $stagedIntegrity.IsMatch) {
    throw ('Комплект у staging не збігається з власним RUNTIME_MANIFEST.json (' +
        (@($stagedIntegrity.Problems) -join '; ') + '). Runtime не змінено. Візьміть комплект заново й повторіть запуск.')
}
Write-Ok 'staged-комплект звірено з RUNTIME_MANIFEST.json перед розгортанням'

Set-BRAVODeployQuiesceStage -State $script:Quiesce -Stage 'Replacing'
$script:KitState = 'Replacing'

# З цього моменту runtime може бути змінено: будь-який збій далі = відкат.
$script:DeployStarted = $true

$rcArgs = @($staged, $RuntimeRoot, '/E', '/R:2', '/W:2', '/NFL', '/NDL', '/NJH', '/NJS',
            '/XF') + $excludeFiles + @('/XD') + $excludeDirs
$rcDeploy = robocopy @rcArgs
if ($LASTEXITCODE -ge 8) { throw ('robocopy розгортання завершилось з кодом ' + $LASTEXITCODE) }
Write-Ok ('файли скопійовано, robocopy код ' + $LASTEXITCODE)
Write-Note ('збережено без змін: ' + ($excludeFiles -join ', '))

# --- 6. Гейти після заміни --------------------------------------------------

Write-Step '6. Гейти після заміни'

$gateFailures = New-Object System.Collections.Generic.List[string]

$newVersion = (Get-Content -LiteralPath (Join-Path $RuntimeRoot 'VERSION.json') -Raw -Encoding UTF8 | ConvertFrom-Json)
if ([string]$newVersion.packageVersion -eq $targetVersion) {
    Write-Ok ('VERSION.json: ' + $newVersion.packageVersion + ' / ' + $newVersion.releaseChannel)
} else {
    [void]$gateFailures.Add('VERSION.json у runtime = ' + $newVersion.packageVersion + ', очікувалось ' + $targetVersion)
}

Push-Location $RuntimeRoot
try {
    $guard = Invoke-BRAVODeployKitScript -Path (Join-Path $RuntimeRoot 'BRAVO_RUNTIME_GUARD.ps1')
    if ($guard -eq 0) { Write-Ok 'BRAVO_RUNTIME_GUARD.ps1: exit 0' }
    else { [void]$gateFailures.Add('BRAVO_RUNTIME_GUARD.ps1 exit ' + $guard) }

    if ($gateFailures.Count -eq 0) {
        # #330: exit 10 (SuccessWithWarnings) — успіх із попередженням, не
        # провал гейта; відкат лише за FAIL (будь-який інший код).
        $sched = Invoke-BRAVODeployKitScript -Path (Join-Path $RuntimeRoot 'BRAVO_SETUP.ps1') -Arguments @('-Action', 'Scheduler', '-NoPause')
        # Інсталятор завдань реєструє їх увімкненими: вимкнути до кінця гейтів.
        foreach ($t in @(Suspend-BRAVODeployUpdaterTask -AfterSetup)) { [void]$gateFailures.Add('не вимкнено завдання ' + $t) }
        switch (Get-BRAVODeploySetupExitVerdict -ExitCode $sched) {
            'PASS' { Write-Ok 'BRAVO_SETUP -Action Scheduler: exit 0' }
            'PASS_WITH_WARNING' { Write-Warn2 'BRAVO_SETUP -Action Scheduler: exit 10 (успіх із попередженнями, див. журнал BRAVO_SETUP)' }
            default { [void]$gateFailures.Add('BRAVO_SETUP -Action Scheduler exit ' + $sched) }
        }

        $val = Invoke-BRAVODeployKitScript -Path (Join-Path $RuntimeRoot 'BRAVO_SETUP.ps1') -Arguments @('-ValidateOnly', '-NoPause')
        switch (Get-BRAVODeploySetupExitVerdict -ExitCode $val) {
            'PASS' { Write-Ok 'BRAVO_SETUP -ValidateOnly: exit 0' }
            'PASS_WITH_WARNING' { Write-Warn2 'BRAVO_SETUP -ValidateOnly: exit 10 (успіх із попередженнями, див. журнал BRAVO_SETUP)' }
            default { [void]$gateFailures.Add('BRAVO_SETUP -ValidateOnly exit ' + $val) }
        }
    }
} finally {
    Pop-Location
}

# --- 7. Відкат при провалі гейта -------------------------------------------

if ($gateFailures.Count -gt 0) {
    Write-Step 'ПРОВАЛ ГЕЙТА — автоматичний відкат'
    foreach ($f in $gateFailures) { Write-Bad $f }
    Invoke-BRAVODeployUpdaterRollback | Out-Null
    $rollbackProblems = @($script:RollbackProblems)
    $script:KitState = Get-BRAVODeployUpdaterKitState
    $script:DeployStarted = $false
    $tasksFailed = Complete-BRAVODeployUpdaterTask
    if ($rollbackProblems.Count -gt 0) {
        Write-Bad $(if ($script:RollbackKitRestored) {
            'ФАЙЛИ ВІДНОВЛЕНО (збігаються з RUNTIME_MANIFEST.json попереднього комплекту), але після відкату лишилися проблеми (нижче). Усуньте їх; якщо не пройшов BRAVO_SETUP, повторіть BRAVO_SETUP.ps1 -Action Scheduler та -ValidateOnly.'
        } else { 'ВІДКАТ НЕ ВДАВСЯ. Комплект у невизначеному стані, потрібне ручне втручання.' })
        foreach ($p in $rollbackProblems) { Write-Bad $p }
        Write-Bad ('Backup лишається тут: ' + $BackupRoot)
        exit 2
    }
    Write-Ok 'відкат виконано: runtime == попередній реліз, guard 0, Scheduler перереєстровано, ValidateOnly пройдено'
    if ($tasksFailed) { exit 2 }
    exit 1
}

$script:KitState = 'Consistent'
$script:DeployStarted = $false
$tasksFailed = Complete-BRAVODeployUpdaterTask

# --- 8. Підсумок ------------------------------------------------------------

Write-Step 'ГОТОВО'
Write-Host ('  було:   ' + $currentVersion.packageVersion + ' (' + $currentVersion.buildId + ')')
Write-Host ('  стало:  ' + $newVersion.packageVersion + ' (' + $newVersion.buildId + ')')
Write-Host ('  backup: ' + $BackupRoot + ' (' + $backupSizeText + ')')
Write-Host ''
Write-Warn2 'Перевірте перший нічний прогін: і архівацію, і обслуговування.'
Write-Warn2 ('Backup не видаляється автоматично — після успішної доби й перевірки каталог ' + $BackupRoot + ' можна видалити.')
# Приватний staging після успіху більше не потрібен (відкат користується ним лише
# під час прогону). Збій прибирання не змінює результату оновлення.
try {
    Remove-Item -LiteralPath $privateStagingRoot -Recurse -Force -ErrorAction Stop
} catch {
    Write-Warn2 ('не вдалося прибрати приватний staging ' + $privateStagingRoot + ': ' + $_.Exception.Message)
}
if ($tasksFailed) {
    Write-Bad 'Комплект оновлено, але завдання Планувальника повернуто не повністю (див. рядки вище).'
}
# Останнім рядком: без увімкненого завдання архівації копій не буде.
$backupTaskName = [string]$effective.BackupTaskName
if ([string]::IsNullOrWhiteSpace($backupTaskName)) { $backupTaskName = 'BRAVO_ARCHIV' }
$noBackup = Get-BRAVODeployNoBackupWarning -TaskPath $script:Quiesce.TaskPath -OtherTaskPath $script:Quiesce.TaskPaths `
    -BackupTaskName $backupTaskName -ManagedNames $script:Quiesce.ManagedNames
if ($noBackup) { Write-Warn2 $noBackup }
if ($tasksFailed) { exit 2 }
exit 0
} catch {
    Write-Host ''
    Write-Host ('ЗУПИНЕНО: ' + $_.Exception.Message) -ForegroundColor Red
    $script:Failed = $true
    if ($script:DeployStarted) {
        # Виняток або збій robocopy після початку розгортання: без відкату
        # лишився б напіврозгорнутий комплект (guard exit 33, #289).
        Write-Step 'ЗБІЙ ПІСЛЯ ПОЧАТКУ РОЗГОРТАННЯ — автоматичний відкат'
        $script:DeployStarted = $false
        Invoke-BRAVODeployUpdaterRollback | Out-Null
        $catchProblems = @($script:RollbackProblems)
        $script:KitState = Get-BRAVODeployUpdaterKitState
        if ($catchProblems.Count -gt 0) {
            Write-Bad $(if ($script:RollbackKitRestored) {
            'ФАЙЛИ ВІДНОВЛЕНО (збігаються з RUNTIME_MANIFEST.json попереднього комплекту), але після відкату лишилися проблеми (нижче). Усуньте їх; якщо не пройшов BRAVO_SETUP, повторіть BRAVO_SETUP.ps1 -Action Scheduler та -ValidateOnly.'
        } else { 'ВІДКАТ НЕ ВДАВСЯ. Комплект у невизначеному стані, потрібне ручне втручання.' })
            foreach ($p in $catchProblems) { Write-Bad $p }
            Write-Bad ('Backup лишається тут: ' + $BackupRoot)
            $script:RollbackFailed = $true
        } else {
            Write-Ok 'відкат виконано: runtime == попередній реліз, guard 0, Scheduler перереєстровано, ValidateOnly пройдено'
        }
    }
} finally {
    # Тут же опиняється Ctrl+C: перервана заміна лишає завдання вимкненими.
    if ($null -ne $script:Quiesce -and (Complete-BRAVODeployUpdaterTask)) { $script:RollbackFailed = $true }
    Wait-BRAVODeployCompletion
    Restore-BRAVOConsoleEncoding
}

if ($script:RollbackFailed) { exit 2 }
if ($script:Failed) { exit 1 }
