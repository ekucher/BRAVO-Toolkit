# BRAVO.Status — machine-readable status contract v1 (ROADMAP P2.1).
#
# Канонічний власник схеми статусу останнього прогону операції для
# зовнішніх machine-споживачів (моніторинг читає JSON з диска замість
# парсингу консолі). Один файл на операцію:
#     %ProgramData%\BRAVO\State\STATUS\BRAVO_STATUS_<Operation>.json
#
# ІНВАРІАНТИ КОНТРАКТУ (ROADMAP «Telemetry/monitoring не повинні
# змінювати exit code або результат операції»):
# - Write-BRAVOOperationStatus сам може кинути виняток (диск/ACL) —
#   КОЖЕН call-site зобов'язаний обгорнути виклик try/catch і на
#   помилку лише логувати WARNING, ніколи не змінюючи exit code чи
#   результат операції (fail-soft; перевіряється self-test-контрактом).
# - Exit codes лишаються канонічним класифікатором збою: поле status
#   (OK|WARNINGS|ERROR) — лише зручна проєкція exitCode для споживача,
#   деривується в одному місці — Get-BRAVOExitCodeStatus (BRAVO.ExitCodes:
#   0→OK, 10/20→WARNINGS, решта→ERROR; 20 = SkippedLockBusy, рішення D-A).
#   BRAVO.Status імпортує BRAVO.ExitCodes сам (див. нижче): запис статусу
#   не покладається на те, що викликач імпортував ExitCodes у свою сесію.
# - Жодних secret-bearing значень у details: call-site передає лише
#   агрегати (лічильники, ідентифікатори generation, булеві прапорці).
#
# Це фундамент P2.1; транспорт/outbox/Zabbix-інтеграція (P2.2/FEAT-003)
# свідомо НЕ входить — контракт лишається локальним файлом.

Set-StrictMode -Version 2.0

# Залежність від канонічного відображення код -> status (#479, QA-001).
# Імпорт у область цього модуля (без -Global): функція видима лише всередині
# BRAVO.Status і не залежить від сесії викликача. Fail-closed на завантаженні:
# модулі комплекту розгортаються разом (RUNTIME_MANIFEST), тож відсутній
# BRAVO.ExitCodes — пошкоджений комплект, а не привід мовчки писати status
# за власною копією мапінгу.
$script:ExitCodesModulePath = Join-Path (Split-Path -Path $PSScriptRoot -Parent) 'BRAVO.ExitCodes\BRAVO.ExitCodes.psd1'
Import-Module -Name $script:ExitCodesModulePath -ErrorAction Stop

$script:OperationStatusSchemaVersion = 1
$script:OperationStatusWriteLockTimeoutMilliseconds = 5000

function Get-BRAVOOperationStatusPath {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$StateRoot,
        [Parameter(Mandatory = $true)]
        [ValidateSet('Archive', 'Health', 'Maintenance', 'RestoreVerify')]
        [string]$Operation
    )

    return Join-Path (Join-Path $StateRoot 'STATUS') "BRAVO_STATUS_$Operation.json"
}

function Get-BRAVOOperationStatus {
    # Контракт результату той самий, що Read-BRAVOBazaState /
    # Get-BRAVORestoreVerifyState: {Exists; Corrupt; State; Reason}.
    # Невідома schemaVersion → Corrupt (fail-closed для споживача,
    # ніколи не мовчазна міграція).
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Path
    )

    if (-not [IO.File]::Exists($Path)) {
        return [pscustomobject]@{ Exists = $false; Corrupt = $false; State = $null; Reason = $null }
    }
    try {
        $parsed = [IO.File]::ReadAllText($Path, [Text.Encoding]::UTF8) | ConvertFrom-Json
        if ($null -eq $parsed.PSObject.Properties['schemaVersion'] -or
            [int]$parsed.schemaVersion -ne $script:OperationStatusSchemaVersion) {
            return [pscustomobject]@{
                Exists = $true
                Corrupt = $true
                State = $null
                Reason = "непідтримувана schemaVersion status-файла (очікується $($script:OperationStatusSchemaVersion))"
            }
        }
        return [pscustomobject]@{ Exists = $true; Corrupt = $false; State = $parsed; Reason = $null }
    } catch {
        return [pscustomobject]@{ Exists = $true; Corrupt = $true; State = $null; Reason = $_.Exception.Message }
    }
}

function Get-BRAVOOperationStatusKeepReason {
    # Чи має наявний status-файл лишитися замість слабшого результату запуску,
    # який роботи не виконав (#598). Повертає причину або $null (записувати):
    # - PreviousError: файл фіксує ERROR, а новий статус слабший;
    # - NewerResult: інший прогін завершився вже після старту цього (типово —
    #   поки цей чекав на операційний lock).
    # Відсутній, пошкоджений чи неповний файл запису не блокує.
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$NewStatus,
        [Parameter(Mandatory = $true)][datetime]$StartedAt
    )

    if ($NewStatus -ceq 'ERROR') { return $null }
    $existing = Get-BRAVOOperationStatus -Path $Path
    if (-not $existing.Exists -or $existing.Corrupt) { return $null }
    $statusProperty = $existing.State.PSObject.Properties['status']
    if ($null -eq $statusProperty -or @('OK', 'WARNINGS', 'ERROR') -cnotcontains [string]$statusProperty.Value) { return $null }
    if ([string]$statusProperty.Value -ceq 'ERROR') { return 'PreviousError' }
    $finishedProperty = $existing.State.PSObject.Properties['finishedAt']
    if ($null -ne $finishedProperty) {
        try {
            $existingFinishedAt = [datetime]$finishedProperty.Value
            # Час із майбутнього (переведений годинник) новішим не вважається.
            if ($existingFinishedAt -gt $StartedAt -and $existingFinishedAt -le (Get-Date)) { return 'NewerResult' }
        } catch {
            return $null
        }
    }
    return $null
}

function Enter-BRAVOOperationStatusWriteLock {
    # Коротке блокування на час «прочитати -> вирішити -> замінити»: без нього
    # слабший результат міг би затерти ERROR, записаний між читанням і заміною.
    # Файл зникає разом із handle, тож аварійне завершення нічого не лишає.
    # $null — блокування не отримано за відведений час.
    param(
        [Parameter(Mandatory = $true)][string]$StatusPath
    )

    $stopwatch = [Diagnostics.Stopwatch]::StartNew()
    while ($true) {
        try {
            return (New-Object IO.FileStream("$StatusPath.lock", [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None, 1, [IO.FileOptions]::DeleteOnClose))
        } catch {
            if ($stopwatch.ElapsedMilliseconds -ge $script:OperationStatusWriteLockTimeoutMilliseconds) { return $null }
            Start-Sleep -Milliseconds 50
        }
    }
}

function Write-BRAVOOperationStatus {
    # Atomic write: temp -> [IO.File]::Replace/Move (канонічний прийом
    # Save-BRAVOBazaState / Save-BRAVORestoreVerifyState) — crash посеред
    # запису не лишає частковий файл поверх валідного попереднього.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$StateRoot,
        [Parameter(Mandatory = $true)]
        [ValidateSet('Archive', 'Health', 'Maintenance', 'RestoreVerify')]
        [string]$Operation,
        [Parameter(Mandatory = $true)][int]$ExitCode,
        [Parameter(Mandatory = $true)][datetime]$StartedAt,
        [datetime]$FinishedAt = (Get-Date),
        # Операційно-специфічні агрегати (лічильники/ідентифікатори/булеві).
        # Call-site НЕ передає сюди секрети, повні шляхи з credentials чи
        # сирі повідомлення винятків — self-test перевіряє серіалізацію.
        [hashtable]$Details = @{},
        # Ім'я exit-коду з канонічного BRAVO.ExitCodes; параметр лишається
        # (call-site уже має Get-BRAVOExitCodeName у scope), сигнатура
        # сумісна: нових обов'язкових параметрів немає.
        [AllowNull()][AllowEmptyString()][string]$ExitCodeName,
        # Для запуску, який роботи не виконав: не затирати сильніший або новіший
        # результат. Лише з цим перемикачем функція повертає {Written; Reason}.
        [switch]$KeepStronger
    )

    # Якщо хтось зробив Remove-Module/Import-Module -Force для BRAVO.ExitCodes
    # після завантаження Status, вкладений імпорт зникає разом із ним —
    # повторний імпорт у область цього модуля (власним шляхом, а не станом
    # сесії викликача), а не падіння запису статусу.
    if ($null -eq (Get-Command -Name Get-BRAVOExitCodeStatus -CommandType Function -ErrorAction SilentlyContinue)) {
        Import-Module -Name $script:ExitCodesModulePath -ErrorAction Stop
    }
    $status = Get-BRAVOExitCodeStatus -Code $ExitCode

    $packageVersion = ''
    $packageVersionVariable = Get-Variable -Name 'ScriptVersion' -Scope Global -ErrorAction SilentlyContinue
    if ($null -ne $packageVersionVariable) {
        $packageVersion = [string]$packageVersionVariable.Value
    }

    $serializable = [ordered]@{
        schemaVersion = $script:OperationStatusSchemaVersion
        host = [string]$env:COMPUTERNAME
        packageVersion = $packageVersion
        operation = $Operation
        status = $status
        exitCode = $ExitCode
        exitCodeName = [string]$ExitCodeName
        startedAt = $StartedAt.ToString('o')
        finishedAt = $FinishedAt.ToString('o')
        durationSeconds = [math]::Round(($FinishedAt - $StartedAt).TotalSeconds, 1)
        details = $Details
    }

    $statusPath = Get-BRAVOOperationStatusPath -StateRoot $StateRoot -Operation $Operation
    $statusDirectory = Split-Path -Path $statusPath -Parent
    if (-not [IO.Directory]::Exists($statusDirectory)) {
        [void][IO.Directory]::CreateDirectory($statusDirectory)
    }
    $temporaryPath = Join-Path $statusDirectory ('.BRAVO_STATUS_{0}.tmp' -f [guid]::NewGuid().ToString('N'))
    $backupPath = Join-Path $statusDirectory ('.BRAVO_STATUS_{0}.bak' -f [guid]::NewGuid().ToString('N'))
    $replaced = $false
    $writeLock = Enter-BRAVOOperationStatusWriteLock -StatusPath $statusPath
    try {
        if ($KeepStronger) {
            # Без блокування рішення ненадійне: наявний файл лишається. Звичайний
            # прогін пише й без блокування — його результат губити не можна.
            $keepReason = if ($null -eq $writeLock) { 'Busy' } else {
                Get-BRAVOOperationStatusKeepReason -Path $statusPath -NewStatus $status -StartedAt $StartedAt
            }
            if ($null -ne $keepReason) {
                return [pscustomobject]@{ Written = $false; Reason = [string]$keepReason }
            }
        }
        $json = $serializable | ConvertTo-Json -Depth 4 -Compress
        [IO.File]::WriteAllText($temporaryPath, $json, (New-Object Text.UTF8Encoding($false)))
        if ([IO.File]::Exists($statusPath)) {
            [IO.File]::Replace($temporaryPath, $statusPath, $backupPath)
            $replaced = $true
            if ($KeepStronger) {
                # Справжній прогін пише й без блокування, коли не дочекався його,
                # тож міг встигнути між читанням і заміною. $backupPath — саме те,
                # що було замінено: сильніший результат повертається на місце.
                $keepReason = Get-BRAVOOperationStatusKeepReason -Path $backupPath -NewStatus $status -StartedAt $StartedAt
                if ($null -ne $keepReason) {
                    # $temporaryPath тут — лише місце для відкинутого запису; його прибирає finally.
                    [IO.File]::Replace($backupPath, $statusPath, $temporaryPath)
                    return [pscustomobject]@{ Written = $false; Reason = [string]$keepReason }
                }
            }
        } else {
            [IO.File]::Move($temporaryPath, $statusPath)
        }
    } finally {
        if ([IO.File]::Exists($temporaryPath)) {
            [IO.File]::Delete($temporaryPath)
        }
        if ($replaced -and [IO.File]::Exists($backupPath)) {
            Remove-Item -LiteralPath $backupPath -Force -ErrorAction SilentlyContinue
        }
        if ($null -ne $writeLock) { $writeLock.Dispose() }
    }
    if ($KeepStronger) { return [pscustomobject]@{ Written = $true; Reason = $null } }
}
