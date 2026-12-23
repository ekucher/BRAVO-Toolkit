# BRAVO.BazaSync — incremental, append-only-aware synchronization engine for
# BAZA_APP/BAZA_WWW (>50 GB, десятки/сотні тисяч файлів, накопичувальний
# SFTP). Використовується і BRAVO_ARCHIV (виконує sync), і BRAVO_HEALTH
# (переоцінює вже готовий SyncResult, або синхронізує сам, якщо його немає).
#
# Архітектурний інваріант (safety-review): SYNC -> VERIFY -> HEALTH RESULT,
# а не "VERIFY знайшов нові локальні файли -> ALERT". Нові файли, що
# з'явилися ПІСЛЯ моменту, коли sync зняв знімок каталогу (Cutoff), належать
# наступному циклу (NewAfterCutoff) — це INFO, не помилка поточного циклу.
#
# ЦЕ НЕ Durable Operation Journal. Персистований стан тут — вузькоспеціальний
# індекс "який локальний файл BAZA вже підтверджено переданим на SFTP", а не
# журнал операцій.
$compatibilityManifest = Join-Path (Split-Path $PSScriptRoot -Parent) 'BRAVO.Compatibility\BRAVO.Compatibility.psd1'
Import-Module -Name $compatibilityManifest -ErrorAction Stop
$archiveRuntimeManifest = Join-Path (Split-Path $PSScriptRoot -Parent) 'BRAVO.ArchiveRuntime\BRAVO.ArchiveRuntime.psd1'
Import-Module -Name $archiveRuntimeManifest -ErrorAction Stop
# #480: ConvertTo-BRAVOSshHostKeyFingerprint — fail-closed валідація sftpHostKey перед WinSCP-сесією.
$configurationSchemaManifest = Join-Path (Split-Path $PSScriptRoot -Parent) 'BRAVO.Configuration\BRAVO.Configuration.Schema.psd1'
Import-Module -Name $configurationSchemaManifest -ErrorAction Stop
# Сповіщення про авто-архівування (Send-BRAVOBazaAutoArchiveNotification).
$loggingManifest = Join-Path (Split-Path $PSScriptRoot -Parent) 'BRAVO.Logging\BRAVO.Logging.psd1'
Import-Module -Name $loggingManifest -ErrorAction Stop
$notificationsManifest = Join-Path (Split-Path $PSScriptRoot -Parent) 'BRAVO.Notifications\BRAVO.Notifications.psd1'
Import-Module -Name $notificationsManifest -ErrorAction Stop

$script:BazaStateSchemaVersion = 1
# Версія ПРАВИЛ Full Audit, за якими виставлено Verified. Записи, зроблені
# старими правилами (до 2), могли хибно підтвердити файли каталогів, яких на
# SFTP немає, тому стан із меншою версією отримує одну позачергову звірку.
# Це додаткове поле стану, а не SchemaVersion: після відкату старіший
# комплект має читати стан, а не вважати його пошкодженим.
$script:BazaAuditRulesVersion = 2

# =====================================================================
# STATE: %ProgramData%\BRAVO\State\BAZA\<Component>.state.json
# =====================================================================
# Формат — JSON (узгоджено з рештою persisted state цього комплекту:
# BRAVO_RESTORE_STATE.json, BRAVO_VSS_OWNERSHIP.json). Scalability
# (див. ТЗ п.4): ConvertTo-Json/ConvertFrom-Json на hashtable із
# сотнями тисяч простих записів (RelativePath/Size/LastWriteTimeUtc/
# UploadedUtc/Verified) вимірювався емпірично на fixture 100k
# записів — секунди, не хвилини; прийнятно для фонового 4-годинного
# циклу і значно дешевше за повне SFTP-порівняння дерева, яке ця
# зміна замінює. Якщо в майбутньому це стане вузьким місцем — заміна
# формату (напр. delimited flat-file) можлива без зміни публічного
# контракту функцій цього модуля (Read-/Save-BRAVOBazaState — єдина
# точка серіалізації).

function Get-BRAVOBazaStateDirectory {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$StateRoot)
    return (Join-Path $StateRoot 'BAZA')
}

function Get-BRAVOBazaStatePath {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$StateRoot,
        [Parameter(Mandatory = $true)][string]$Component
    )
    return (Join-Path (Get-BRAVOBazaStateDirectory -StateRoot $StateRoot) "$Component.state.json")
}

function Enter-BRAVOBazaSyncLock {
    # Machine-wide серіалізація ОДНОГО компонента (BAZA_APP/BAZA_WWW) між
    # процесами (ТЗ п.17: "BAZA sync має не виконуватися паралельно з собою,
    # не дублювати upload між Archive і Health"). Основний захист —
    # SkipIfBackupTaskRunning (Health не запускається, поки Archive тримає
    # BRAVO_OPERATION.lock), але це config-залежне і не діє на ручний запуск
    # BRAVO_HEALTH.ps1 без цього прапорця — цей lock є другим, безумовним
    # рубежем саме навколо read-modify-write persisted state.
    #
    # Fail-fast (без очікування/Start-Sleep): якщо lock зайнятий іншим
    # процесом, чекати нема сенсу — викликач трактує це як "пропущено цим
    # циклом" (Classification=Busy -> SKIPPED_CONCURRENT -> INFO).
    #
    # P1-3 (deep review): Classification РОЗРІЗНЯЄ genuine contention від
    # інфраструктурної помилки. Раніше БУДЬ-ЯКИЙ виняток (ACL denied,
    # каталог стану недоступний, зіпсований шлях, диск відсутній) ставав
    # Success=$false без різниці — виклик-точка тоді ЗАВЖДИ перетворювала
    # це на SKIPPED_CONCURRENT, а Fast Health трактує SKIPPED_CONCURRENT як
    # healthy/INFO. Це маскувало реальні інфраструктурні збої під "просто
    # інший процес зараз синхронізує". Емпірично підтверджено (.NET,
    # Windows): genuine sharing violation (другий File.Open на вже
    # відкритий з FileShare.None файл) дає РІВНО System.IO.IOException з
    # HResult -2147024864 (Win32 ERROR_SHARING_VIOLATION=32, він же
    # 0x80070020) — і ЛИШЕ це вважається Busy. Будь-яка інша IOException
    # (DirectoryNotFoundException — підтверджено емпірично, коли батько
    # шляху насправді файл, не каталог; PathTooLongException; диск
    # від'єднаний), UnauthorizedAccessException (ACL, read-only файл,
    # спроба відкрити каталог як файл — підтверджено емпірично) чи
    # будь-що інше (ArgumentException на некоректних символах шляху) —
    # завжди Error, ніколи Busy.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$StateRoot,
        [Parameter(Mandatory = $true)][string]$Component
    )
    $lockPath = Join-Path (Get-BRAVOBazaStateDirectory -StateRoot $StateRoot) "$Component.sync.lock"
    try {
        $lockDirectory = Split-Path -Path $lockPath -Parent
        if (-not (Test-Path -LiteralPath $lockDirectory -PathType Container)) {
            New-Item -ItemType Directory -Path $lockDirectory -Force -ErrorAction Stop | Out-Null
        }
        $lockStream = [System.IO.File]::Open(
            $lockPath,
            [System.IO.FileMode]::OpenOrCreate,
            [System.IO.FileAccess]::ReadWrite,
            [System.IO.FileShare]::None
        )
        return [pscustomobject]@{ Success = $true; Stream = $lockStream; Path = $lockPath; Classification = 'Acquired'; Error = $null }
    } catch [System.IO.IOException] {
        $isSharingViolation = ($_.Exception.HResult -eq -2147024864)
        return [pscustomobject]@{
            Success = $false; Stream = $null; Path = $lockPath
            Classification = if ($isSharingViolation) { 'Busy' } else { 'Error' }
            Error = $_.Exception.Message
        }
    } catch {
        # UnauthorizedAccessException і все інше (ArgumentException тощо) —
        # ніколи не "інший процес синхронізує", завжди інфраструктурна
        # помилка.
        return [pscustomobject]@{ Success = $false; Stream = $null; Path = $lockPath; Classification = 'Error'; Error = $_.Exception.Message }
    }
}

function New-BRAVOBazaEmptyState {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$Component)
    return [pscustomobject]@{
        SchemaVersion = $script:BazaStateSchemaVersion
        Component = $Component
        LastCycleId = $null
        LastSuccessfulSyncUtc = $null
        LastFullAuditUtc = $null
        # P1-2 (round 6): вузький write-ahead маркер trust-переходу Full
        # Audit (НЕ project-wide Durable Journal). true на диску означає:
        # audit розпочався/інтегрувався, але ФІНАЛЬНЕ збереження стану
        # могло не відбутися — старим Verified-записам довіряти не можна,
        # доки Archive не заверше реконсиляцію і не збереже стан успішно.
        AuditReconciliationPending = $false
        # 0 = жодного Full Audit за чинними правилами ще не було.
        AuditRulesVersion = 0
        # Hashtable, не array: O(1) lookup за RelativePath — критично для
        # сотень тисяч файлів (план інкременту читає це на КОЖЕН локальний
        # файл, щоб вирішити trusted-skip чи candidate).
        Files = @{}
    }
}

function Read-BRAVOBazaState {
    # Повертає керовану відповідь, а не сирий $state — виклик-точка САМА
    # вирішує критичність (той самий принцип, що Resolve-BRAVOInstallationDiscovery
    # уже застосовує для discovery). Відсутність файлу — легітимний перший
    # запуск (Exists=$false, Corrupt=$false): bootstrap. Наявний, але
    # непридатний файл — Corrupt=$true: НІКОЛИ не трактувати старі файли як
    # автоматично verified (ТЗ п.14) — виклик-точка мусить вимагати
    # full reconciliation, а не мовчки почати з порожнього стану (це
    # призвело б до повторного upload УЖЕ переданих файлів, а гірше —
    # замаскувало б реальну проблему зі станом).
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$Path)

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        return [pscustomobject]@{ Exists = $false; Corrupt = $false; State = $null; Reason = $null }
    }
    try {
        $raw = [IO.File]::ReadAllText($Path, [Text.Encoding]::UTF8)
        if ([string]::IsNullOrWhiteSpace($raw)) {
            return [pscustomobject]@{ Exists = $true; Corrupt = $true; State = $null; Reason = 'файл стану порожній' }
        }
        $parsed = $raw | ConvertFrom-Json -ErrorAction Stop
        if ($null -eq $parsed.SchemaVersion -or [int]$parsed.SchemaVersion -ne $script:BazaStateSchemaVersion) {
            return [pscustomobject]@{
                Exists = $true; Corrupt = $true; State = $null
                Reason = "непідтримувана schemaVersion: $($parsed.SchemaVersion) (очікується $script:BazaStateSchemaVersion)"
            }
        }
        # ConvertFrom-Json дає PSCustomObject для вкладеного Files — конвертуємо
        # назад у hashtable для O(1) lookup у решті модуля.
        $filesHashtable = @{}
        if ($null -ne $parsed.Files) {
            foreach ($property in $parsed.Files.PSObject.Properties) {
                $filesHashtable[$property.Name] = $property.Value
            }
        }
        $state = [pscustomobject]@{
            SchemaVersion = [int]$parsed.SchemaVersion
            Component = [string]$parsed.Component
            LastCycleId = [string]$parsed.LastCycleId
            LastSuccessfulSyncUtc = [string]$parsed.LastSuccessfulSyncUtc
            LastFullAuditUtc = [string]$parsed.LastFullAuditUtc
            # Старі файли стану без цього поля -> $false (додаткове поле,
            # без підняття SchemaVersion).
            AuditReconciliationPending = [bool]$parsed.AuditReconciliationPending
            # Немає поля -> 0: стан писали старі правила аудиту.
            AuditRulesVersion = if ($null -ne $parsed.PSObject.Properties['AuditRulesVersion']) { [int]$parsed.AuditRulesVersion } else { 0 }
            Files = $filesHashtable
        }
        return [pscustomobject]@{ Exists = $true; Corrupt = $false; State = $state; Reason = $null }
    } catch {
        return [pscustomobject]@{ Exists = $true; Corrupt = $true; State = $null; Reason = $_.Exception.Message }
    }
}

function Test-BRAVOBazaAuditRulesOutdated {
    # Чи потребує стан позачергової Full Audit: його підтверджено старими
    # правилами, або у знімку знову є файл, якого та звірка не бачила
    # (позначка AuditUnconfirmed: файл був виключений чи відсутній локально).
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory = $true)][object]$State,
        [object]$Snapshot = $null
    )

    if ([int]$State.AuditRulesVersion -lt $script:BazaAuditRulesVersion) { return $true }
    if ($null -eq $Snapshot) { return $false }
    foreach ($relativePath in $State.Files.Keys) {
        $entry = $State.Files[$relativePath]
        if ($null -ne $entry -and $null -ne $entry.PSObject.Properties['AuditUnconfirmed'] -and
            [bool]$entry.AuditUnconfirmed -and $Snapshot.Entries.ContainsKey($relativePath)) { return $true }
    }
    return $false
}

function Save-BRAVOBazaState {
    # Atomic write: temp -> [IO.File]::Replace/Move (той самий прийом, що
    # Save-BRAVOVSSOwnershipState). Crash/reboot посеред запису не повинен
    # лишити частковий/пошкоджений файл поверх валідного попереднього стану
    # (ТЗ п.14) — попередній валідний файл лишається читабельним, доки
    # Replace не завершиться атомарно.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][object]$State
    )

    $stateDirectory = Split-Path -Path $Path -Parent
    if (-not [IO.Directory]::Exists($stateDirectory)) {
        [void][IO.Directory]::CreateDirectory($stateDirectory)
    }
    $serializable = [ordered]@{
        SchemaVersion = $script:BazaStateSchemaVersion
        Component = [string]$State.Component
        LastCycleId = $State.LastCycleId
        LastSuccessfulSyncUtc = $State.LastSuccessfulSyncUtc
        LastFullAuditUtc = $State.LastFullAuditUtc
        AuditReconciliationPending = [bool]$State.AuditReconciliationPending
        AuditRulesVersion = if ($null -ne $State.PSObject.Properties['AuditRulesVersion']) { [int]$State.AuditRulesVersion } else { 0 }
        Files = $State.Files
    }
    $temporaryPath = Join-Path $stateDirectory ('.BRAVO_BAZA_STATE_{0}.tmp' -f [guid]::NewGuid().ToString('N'))
    $backupPath = Join-Path $stateDirectory ('.BRAVO_BAZA_STATE_{0}.bak' -f [guid]::NewGuid().ToString('N'))
    $replaced = $false
    try {
        $json = $serializable | ConvertTo-Json -Depth 6 -Compress
        [IO.File]::WriteAllText($temporaryPath, $json, (New-Object Text.UTF8Encoding($false)))
        if ([IO.File]::Exists($Path)) {
            [IO.File]::Replace($temporaryPath, $Path, $backupPath)
            $replaced = $true
        } else {
            [IO.File]::Move($temporaryPath, $Path)
        }
    } finally {
        if ([IO.File]::Exists($temporaryPath)) {
            [IO.File]::Delete($temporaryPath)
        }
        if ($replaced -and [IO.File]::Exists($backupPath)) {
            Remove-Item -LiteralPath $backupPath -Force -ErrorAction SilentlyContinue
        }
    }
}

# =====================================================================
# CYCLE / SNAPSHOT / PLAN
# =====================================================================

function New-BRAVOBazaCycleId {
    [CmdletBinding()]
    param([datetime]$NowUtc = (Get-Date).ToUniversalTime())
    return ('{0:yyyyMMdd_HHmmss}_{1}' -f $NowUtc, [guid]::NewGuid().ToString('N').Substring(0, 6))
}

# =====================================================================
# ВИКЛЮЧЕННЯ (#561)
# =====================================================================
# Виключені об'єкти фільтруються на рівні знімка/плану, а НЕ маскою
# TransferOptions на PutFiles окремого файла: маска без збігу дала б нуль
# переданих файлів, що читалося б як збій передачі. Виключений файл не
# потрапляє у знімок, тож його не завантажують, не звітують як
# несинхронізований/відсутній і не видаляють у хмарі (рушій не видаляє
# взагалі). Порожній список = жодних змін поведінки.

function Get-BRAVOBazaExclusionProblem {
    # $null, якщо всі шаблони допустимі, інакше текст першої проблеми.
    # Повторна перевірка (fail closed) на випадок, коли шаблон потрапив у
    # рантайм повз валідатор завантаження конфігурації.
    [CmdletBinding()]
    param([AllowEmptyCollection()][string[]]$Exclusions = @())

    foreach ($exclusionPattern in @($Exclusions)) {
        $problem = Test-BRAVOExclusionPattern -Pattern $exclusionPattern
        if ($null -ne $problem) {
            return "недопустимий шаблон виключення '$exclusionPattern': $problem"
        }
    }
    return $null
}

function Test-BRAVOBazaPathExcluded {
    # Шлях виключений, якщо під шаблон потрапляє він сам АБО будь-який його
    # каталог-предок (збіглий каталог виключається цілком). Результати для
    # каталогів-предків кешуються в $Cache: на сотнях тисяч файлів кожен
    # каталог перевіряється один раз, а не для кожного файла.
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory = $true)][string]$RelativePath,
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][string[]]$Patterns,
        [Parameter(Mandatory = $true)][hashtable]$Cache,
        [switch]$CacheResult
    )

    if (@($Patterns).Count -eq 0) { return $false }
    $normalized = $RelativePath.Replace('/', '\').Trim('\')
    if ($normalized.Length -eq 0) { return $false }
    if ($Cache.ContainsKey($normalized)) { return [bool]$Cache[$normalized] }
    $excluded = [bool](Test-BRAVOExclusionMatch -RelativePath $normalized -Patterns $Patterns)
    if (-not $excluded) {
        $separatorIndex = $normalized.LastIndexOf('\')
        if ($separatorIndex -gt 0) {
            $excluded = [bool](Test-BRAVOBazaPathExcluded `
                -RelativePath $normalized.Substring(0, $separatorIndex) `
                -Patterns $Patterns `
                -Cache $Cache `
                -CacheResult)
        }
    }
    if ($CacheResult) { $Cache[$normalized] = $excluded }
    return $excluded
}

function Get-BRAVOBazaPrunedTreeItems {
    # #561: перелік дерева по одному каталогу (TopDirectoryOnly) з відсіканням
    # виключених файлів і каталогів ДО спуску. Семантика спуску та сама, що в
    # SearchOption.AllDirectories (зокрема reparse-каталоги проходяться), а
    # помилка переліку НЕвиключеного каталогу так само кидає виняток. Повертає
    # List[FileSystemInfo]: файли і, з -IncludeDirectories, каталоги.
    param(
        [Parameter(Mandatory = $true)][IO.DirectoryInfo]$Root,
        [Parameter(Mandatory = $true)][string]$NormalizedRoot,
        [Parameter(Mandatory = $true)][string[]]$Patterns,
        [Parameter(Mandatory = $true)][hashtable]$Cache,
        [switch]$IncludeDirectories
    )
    $items = New-Object 'System.Collections.Generic.List[System.IO.FileSystemInfo]'
    $pending = New-Object 'System.Collections.Generic.Stack[System.IO.DirectoryInfo]'
    $pending.Push($Root)
    while ($pending.Count -gt 0) {
        $directory = $pending.Pop()
        foreach ($item in $directory.EnumerateFileSystemInfos('*', [IO.SearchOption]::TopDirectoryOnly)) {
            $relativePath = $item.FullName.Substring($NormalizedRoot.Length).TrimStart('\', '/')
            if (Test-BRAVOBazaPathExcluded -RelativePath $relativePath -Patterns $Patterns -Cache $Cache) { continue }
            if ($item -is [IO.DirectoryInfo]) {
                $pending.Push([IO.DirectoryInfo]$item)
                if ($IncludeDirectories) { $items.Add($item) }
            } else {
                $items.Add($item)
            }
        }
    }
    return ,$items
}

function Get-BRAVOBazaLocalSnapshot {
    # Один прохід .NET-переліку (не Get-ChildItem provider layer — той самий
    # підхід, що вже застосований у Maintenance для великих дерев) —
    # ключовий момент Cutoff: файли в ЦЬОМУ знімку належать поточному циклу;
    # усе, що з'явиться ПІСЛЯ (виявлене пізнішим переліком, напр. під час
    # Health) — NewAfterCutoff. Це НЕ залежить від LastWriteTime файла (ТЗ
    # п.7) — залежить лише від моменту самого переліку.
    #
    # #501: legacy-шлях (Sync-FolderToSFTP) класифікує залишок пост-аудиту
    # WinSCP за цим самим знімком. WinSCP бачить і приховані/системні
    # файли, і каталоги, тому для нього потрібні -IncludeHiddenSystem та
    # -IncludeDirectories: об'єкт, якого немає у знімку, вважається новим,
    # і неповний знімок перетворив би справжню непередачу на попередження.
    # Типовий виклик (без прапорців) не змінюється: Directories = $null.
    # ReparsePointDirectoryCount (лише з -IncludeDirectories) — кількість
    # каталогів-junction/mount point у дереві: за ними може бути інший том із
    # власним годинником, тож legacy-шлях тоді не довіряє CreationTime.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$LocalDirectory,
        [switch]$IncludeHiddenSystem,
        [switch]$IncludeDirectories,
        # #561: виключені об'єкти (і все під виключеним каталогом) у знімок не
        # потрапляють. Порожньо — знімок і перелік ті самі, що раніше.
        [AllowEmptyCollection()][string[]]$Exclusions = @()
    )

    $snapshotUtc = (Get-Date).ToUniversalTime()
    $entries = @{}
    # Приховані/системні файли не передаються, але й не зникають безслідно:
    # лічильник і кілька прикладів ідуть у журнал викликача. Виключені (#561)
    # сюди не входять: про них журнал уже повідомляє окремо.
    $hiddenSystemSkipped = 0
    $hiddenSystemExamples = New-Object System.Collections.Generic.List[string]
    $exclusionPatterns = @(@($Exclusions) | Where-Object { -not [string]::IsNullOrEmpty([string]$_) })
    $exclusionCache = @{}
    # Пряме присвоєння, не вираз if: колекція лишається одним об'єктом.
    $directories = $null
    $reparsePointDirectoryCount = $null
    if ($IncludeDirectories) {
        $directories = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
        $reparsePointDirectoryCount = 0
    }
    if (-not [IO.Directory]::Exists($LocalDirectory)) {
        return [pscustomobject]@{ SnapshotUtc = $snapshotUtc; Entries = $entries; Directories = $directories; ReparsePointDirectoryCount = $reparsePointDirectoryCount; HiddenSystemSkipped = $hiddenSystemSkipped; HiddenSystemExamples = $hiddenSystemExamples.ToArray(); Success = $false; Error = "каталог не знайдено: $LocalDirectory" }
    }
    $exclusionProblem = Get-BRAVOBazaExclusionProblem -Exclusions $exclusionPatterns
    if ($null -ne $exclusionProblem) {
        return [pscustomobject]@{ SnapshotUtc = $snapshotUtc; Entries = $entries; Directories = $directories; ReparsePointDirectoryCount = $reparsePointDirectoryCount; HiddenSystemSkipped = $hiddenSystemSkipped; HiddenSystemExamples = $hiddenSystemExamples.ToArray(); Success = $false; Error = $exclusionProblem }
    }
    try {
        $rootInfo = New-Object IO.DirectoryInfo($LocalDirectory)
        $normalizedRoot = $rootInfo.FullName.TrimEnd('\', '/')
        # Пряме присвоєння результату методу зберігає лінивий перелік; вираз
        # if { ... } розгорнув би все дерево в масив до початку циклу.
        if ($exclusionPatterns.Count -gt 0) {
            # #561 (рев'ю Codex): з виключеннями — обхід по одному каталогу з
            # відсіканням виключених ДО спуску, інакше нечитабельний виключений
            # каталог зривав би знімок (AllDirectories спускається в нього).
            $items = Get-BRAVOBazaPrunedTreeItems -Root $rootInfo -NormalizedRoot $normalizedRoot `
                -Patterns $exclusionPatterns -Cache $exclusionCache -IncludeDirectories:$IncludeDirectories
        } elseif ($IncludeDirectories) {
            $items = $rootInfo.EnumerateFileSystemInfos('*', [IO.SearchOption]::AllDirectories)
        } else {
            $items = $rootInfo.EnumerateFiles('*', [IO.SearchOption]::AllDirectories)
        }
        foreach ($item in $items) {
            $relativePath = $item.FullName.Substring($normalizedRoot.Length).TrimStart('\', '/')
            if ($exclusionPatterns.Count -gt 0 -and
                (Test-BRAVOBazaPathExcluded -RelativePath $relativePath -Patterns $exclusionPatterns -Cache $exclusionCache)) {
                continue
            }
            if (-not $IncludeHiddenSystem -and
                ([int]$item.Attributes -band ([IO.FileAttributes]::Hidden -bor [IO.FileAttributes]::System)) -ne 0) {
                if ($item -is [IO.FileInfo]) {
                    $hiddenSystemSkipped++
                    if ($hiddenSystemExamples.Count -lt 3) { $hiddenSystemExamples.Add($relativePath) }
                }
                continue
            }
            if ($item -is [IO.DirectoryInfo]) {
                [void]$directories.Add($relativePath)
                if (([int]$item.Attributes -band [int][IO.FileAttributes]::ReparsePoint) -ne 0) {
                    $reparsePointDirectoryCount++
                }
                continue
            }
            $entries[$relativePath] = [pscustomobject]@{
                RelativePath = $relativePath
                Size = [int64]$item.Length
                LastWriteTimeUtc = $item.LastWriteTimeUtc.ToString('o')
                FullPath = $item.FullName
            }
        }
        return [pscustomobject]@{ SnapshotUtc = $snapshotUtc; Entries = $entries; Directories = $directories; ReparsePointDirectoryCount = $reparsePointDirectoryCount; HiddenSystemSkipped = $hiddenSystemSkipped; HiddenSystemExamples = $hiddenSystemExamples.ToArray(); Success = $true; Error = $null }
    } catch {
        return [pscustomobject]@{ SnapshotUtc = $snapshotUtc; Entries = $entries; Directories = $directories; ReparsePointDirectoryCount = $reparsePointDirectoryCount; HiddenSystemSkipped = $hiddenSystemSkipped; HiddenSystemExamples = $hiddenSystemExamples.ToArray(); Success = $false; Error = $_.Exception.Message }
    }
}

function Compare-BRAVOBazaLocalSnapshotToLiveTree {
    # #501 (follow-up): звіряє знімок (з -IncludeDirectories) із живим деревом
    # тим самим .NET-переліком. Пост-аудит WinSCP порівнює лише ЖИВЕ локальне
    # дерево з хмарою, тож об'єкт знімка, який зник локально, у ньому не
    # з'являється взагалі — виявити його можна лише тут.
    #   Vanished     — шляху знімка в дереві більше немає;
    #   TypeReplaced — шлях є, але іншого типу (файл <-> каталог);
    #   Modified     — файл знімка є, але інші розмір або LastWriteTimeUtc.
    # Один потоковий прохід; пам'ять — HashSet побачених ключів, для файлів
    # той самий екземпляр рядка, що й у знімку (без копій). Нових об'єктів
    # (поза знімком) функція не перелічує — їх класифікує пост-аудит.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][object]$Snapshot,
        [Parameter(Mandatory = $true)][string]$LocalDirectory,
        # #561: виключені об'єкти ігноруються з обох боків (і живе дерево, і
        # записи знімка), тож їхнє зникнення/зміна не є дрейфом знімка.
        [AllowEmptyCollection()][string[]]$Exclusions = @()
    )

    $exclusionPatterns = @(@($Exclusions) | Where-Object { -not [string]::IsNullOrEmpty([string]$_) })
    $exclusionCache = @{}
    $vanished = New-Object System.Collections.Generic.List[object]
    $typeReplaced = New-Object System.Collections.Generic.List[object]
    $modified = New-Object System.Collections.Generic.List[object]
    $result = {
        param([bool]$Success, [string]$ErrorText)
        [pscustomobject]@{
            Success = $Success
            Error = $ErrorText
            CheckedUtc = (Get-Date).ToUniversalTime()
            Vanished = $vanished.ToArray()
            TypeReplaced = $typeReplaced.ToArray()
            Modified = $modified.ToArray()
        }
    }
    if ($null -eq $Snapshot -or -not [bool]$Snapshot.Success -or
        $null -eq $Snapshot.PSObject.Properties['Directories'] -or $null -eq $Snapshot.Directories) {
        return (& $result $false 'знімок недоступний або без каталогів (-IncludeDirectories)')
    }
    if (-not [IO.Directory]::Exists($LocalDirectory)) {
        return (& $result $false "каталог не знайдено: $LocalDirectory")
    }

    $seen = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    try {
        $rootInfo = New-Object IO.DirectoryInfo($LocalDirectory)
        $normalizedRoot = $rootInfo.FullName.TrimEnd('\', '/')
        if ($exclusionPatterns.Count -gt 0) {
            # #561 (рев'ю Codex): відсікання виключених каталогів до спуску.
            $items = Get-BRAVOBazaPrunedTreeItems -Root $rootInfo -NormalizedRoot $normalizedRoot `
                -Patterns $exclusionPatterns -Cache $exclusionCache -IncludeDirectories
        } else {
            $items = $rootInfo.EnumerateFileSystemInfos('*', [IO.SearchOption]::AllDirectories)
        }
        foreach ($item in $items) {
            $relativePath = $item.FullName.Substring($normalizedRoot.Length).TrimStart('\', '/')
            if ($exclusionPatterns.Count -gt 0 -and
                (Test-BRAVOBazaPathExcluded -RelativePath $relativePath -Patterns $exclusionPatterns -Cache $exclusionCache)) {
                continue
            }
            if ($item -is [IO.DirectoryInfo]) {
                if ($Snapshot.Directories.Contains($relativePath)) {
                    [void]$seen.Add($relativePath)
                } elseif ($Snapshot.Entries.ContainsKey($relativePath)) {
                    $snapshotKey = [string]$Snapshot.Entries[$relativePath].RelativePath
                    [void]$seen.Add($snapshotKey)
                    $typeReplaced.Add([pscustomobject]@{ RelativePath = $snapshotKey; WasDirectory = $false })
                }
                continue
            }
            if ($Snapshot.Entries.ContainsKey($relativePath)) {
                $snapshotEntry = $Snapshot.Entries[$relativePath]
                [void]$seen.Add([string]$snapshotEntry.RelativePath)
                if ([int64]$item.Length -ne [int64]$snapshotEntry.Size -or
                    $item.LastWriteTimeUtc.ToString('o') -ne [string]$snapshotEntry.LastWriteTimeUtc) {
                    $modified.Add([pscustomobject]@{ RelativePath = [string]$snapshotEntry.RelativePath; IsDirectory = $false })
                }
            } elseif ($Snapshot.Directories.Contains($relativePath)) {
                [void]$seen.Add($relativePath)
                $typeReplaced.Add([pscustomobject]@{ RelativePath = $relativePath; WasDirectory = $true })
            }
        }
    } catch {
        return (& $result $false $_.Exception.Message)
    }

    foreach ($relativePath in $Snapshot.Entries.Keys) {
        if (-not $seen.Contains($relativePath)) {
            if ($exclusionPatterns.Count -gt 0 -and
                (Test-BRAVOBazaPathExcluded -RelativePath ([string]$relativePath) -Patterns $exclusionPatterns -Cache $exclusionCache)) {
                continue
            }
            $vanished.Add([pscustomobject]@{ RelativePath = [string]$relativePath; IsDirectory = $false })
        }
    }
    foreach ($relativePath in $Snapshot.Directories) {
        if (-not $seen.Contains($relativePath)) {
            if ($exclusionPatterns.Count -gt 0 -and
                (Test-BRAVOBazaPathExcluded -RelativePath ([string]$relativePath) -Patterns $exclusionPatterns -Cache $exclusionCache)) {
                continue
            }
            $vanished.Add([pscustomobject]@{ RelativePath = [string]$relativePath; IsDirectory = $true })
        }
    }
    return (& $result $true $null)
}

function Get-BRAVOBazaSyncPlan {
    # Чиста, тестована функція: знімок + стан -> план. Жодного I/O.
    #
    # Класифікація на файл:
    #   TrustedSkip        — state.Verified=true, і size ТА LastWriteTimeUtc
    #                         locally незмінні відносно запису в state.
    #                         Жодного remote-виклику не потрібно (ТЗ п.5).
    #   ToUpload            — немає в state, або в state Verified=false
    #                         (попередній pending/failed).
    #   MutationViolation   — state.Verified=true, а size АБО LastWriteTimeUtc
    #                         локально ЗМІНИВСЯ (P2, hardening round 2: раніше
    #                         порівнювався лише size, всупереч цьому ж
    #                         контракту — append-only файл, переписаний тим
    #                         самим розміром, але з новим mtime, мовчки
    #                         отримував trusted skip). MutationPolicy=Fail
    #                         (типово) -> файл НЕ включається до ToUpload (без
    #                         мовчазного перезапису remote), лише репортується.
    #
    # Це НЕ timestamp-only discovery (ТЗ п.7 лишається в силі): рішення
    # "новий чи ні" ухвалюється ВИКЛЮЧНО за присутністю шляху в state —
    # новий файл (відсутній у state) підхоплюється ЗАВЖДИ, хоч би який
    # старий LastWriteTime він мав. Timestamp бере участь лише в
    # mutation-детекції ВЖЕ Verified шляху, як другий сигнал зміни поряд
    # із розміром.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][object]$Snapshot,
        [Parameter(Mandatory = $true)][object]$State,
        # F-CROSSCHECK-02: єдине підтримуване значення — 'Fail'. ValidateSet
        # fail-closed на межі параметра — типо (напр. 'Failed') не повинен
        # мовчки поводитись як альтернативна політика й давати
        # $MutationPolicy -ne 'Fail' == $true (мутація йде в ToUpload).
        [ValidateSet('Fail')]
        [string]$MutationPolicy = 'Fail',
        # #561: захисний фільтр плану — навіть якщо знімок побудовано без
        # виключень, виключений шлях не потрапляє ні в ToUpload, ні в
        # TrustedSkip, ні в MutationViolations (його не вантажать і не
        # звітують). Порожньо — план той самий, що раніше.
        [AllowEmptyCollection()][string[]]$Exclusions = @()
    )

    $toUpload = New-Object System.Collections.Generic.List[object]
    $trustedSkip = New-Object System.Collections.Generic.List[object]
    $mutations = New-Object System.Collections.Generic.List[object]
    $exclusionPatterns = @(@($Exclusions) | Where-Object { -not [string]::IsNullOrEmpty([string]$_) })
    $exclusionCache = @{}

    foreach ($relativePath in $Snapshot.Entries.Keys) {
        if ($exclusionPatterns.Count -gt 0 -and
            (Test-BRAVOBazaPathExcluded -RelativePath ([string]$relativePath) -Patterns $exclusionPatterns -Cache $exclusionCache)) {
            continue
        }
        $localEntry = $Snapshot.Entries[$relativePath]
        $stateEntry = $State.Files[$relativePath]

        if ($null -eq $stateEntry) {
            $toUpload.Add($localEntry)
            continue
        }

        $stateVerified = [bool]$stateEntry.Verified
        $stateSize = [int64]$stateEntry.Size

        if (-not $stateVerified) {
            # Попередній цикл не встиг/не зміг підтвердити — повторюємо,
            # незалежно від того, змінився файл локально чи ні.
            $toUpload.Add($localEntry)
            continue
        }

        $sizeChanged = ($stateSize -ne $localEntry.Size)
        $mtimeChanged = $false
        $stateMtimeRaw = [string]$stateEntry.LastWriteTimeUtc
        $localMtimeRaw = [string]$localEntry.LastWriteTimeUtc
        if ($stateMtimeRaw -cne $localMtimeRaw) {
            # Швидкий шлях вище: обидва значення пишуться одним і тим самим
            # ToString('o'), тож для незмінного файлу рядки збігаються без
            # парсингу (важливо на 100k+ Verified записів). Парсимо лише
            # при розбіжності рядків, щоб відрізнити реальну зміну mtime
            # від суто форматної відмінності історичного запису.
            $stateMtimeParsed = [datetime]::MinValue
            $localMtimeParsed = [datetime]::MinValue
            $bothParsed = (
                [datetime]::TryParse($stateMtimeRaw, [Globalization.CultureInfo]::InvariantCulture,
                    [Globalization.DateTimeStyles]::RoundtripKind, [ref]$stateMtimeParsed) -and
                [datetime]::TryParse($localMtimeRaw, [Globalization.CultureInfo]::InvariantCulture,
                    [Globalization.DateTimeStyles]::RoundtripKind, [ref]$localMtimeParsed)
            )
            # Непарсований запис = не можемо ДОВЕСТИ незмінність -> fail
            # visible (mutation), не мовчазний trusted skip.
            $mtimeChanged = -not (
                $bothParsed -and
                $stateMtimeParsed.ToUniversalTime().Ticks -eq $localMtimeParsed.ToUniversalTime().Ticks
            )
        }

        if ($sizeChanged -or $mtimeChanged) {
            $mutation = [pscustomobject]@{
                RelativePath = $relativePath
                PreviousSize = $stateSize
                CurrentSize = $localEntry.Size
                PreviousLastWriteTimeUtc = $stateMtimeRaw
                CurrentLastWriteTimeUtc = $localEntry.LastWriteTimeUtc
            }
            $mutations.Add($mutation)
            if ($MutationPolicy -ne 'Fail') {
                # Свідома, явно налаштована політика перезапису — за
                # замовчуванням недоступна (ТЗ п.6: "не overwrite remote
                # мовчки без окремої свідомої policy").
                $toUpload.Add($localEntry)
            }
            continue
        }

        # Verified=true, size і LastWriteTimeUtc незмінні -> trusted skip.
        $trustedSkip.Add($localEntry)
    }

    return [pscustomobject]@{
        ToUpload = $toUpload.ToArray()
        TrustedSkip = $trustedSkip.ToArray()
        MutationViolations = $mutations.ToArray()
    }
}

function Test-BRAVOBazaRemoteNameCompatibility {
    # Локальна ЛИШЕ перевірка (жодного SFTP I/O, жодного remote listing) —
    # порт того самого правила, що вже роками застосовує legacy
    # Get-BAZARemoteNameCompatibilityIssues (BRAVO.Archive.Runtime.ps1):
    # кожен СЕГМЕНТ відносного шляху (і кожен проміжний каталог, і сам
    # файл) не повинен перевищувати типову межу довжини імені на SFTP-
    # серверах (255 байт у UTF-8). ТЗ P2 ("Preserve SFTP filename
    # compatibility safety"): incremental-шлях раніше повністю пропускав
    # цю перевірку.
    #
    # Викликається ЛИШЕ для кандидатів у ToUpload (Invoke-BRAVOBazaSynchronization),
    # НЕ для всього локального дерева на кожному циклі — інакше сотні тисяч
    # уже Verified файлів отримували б зайву перевірку щоцикл, та сама
    # O(усі файли) вартість, якої incremental engine навмисно уникає.
    #
    # Ліміт ФАЙЛА = 246, а не 255 (P1, hardening round 2): цільовий upload
    # явно вмикає ResumeSupport (див. Invoke-BRAVOBazaFileUpload), а WinSCP
    # при resume додає ".filepart" — 9 UTF-8 байт — до тимчасового імені.
    # Це ТА САМА пара значень, що її роками використовує legacy-шлях
    # (BRAVO.Archive.Runtime.ps1: 246 при -resumesupport=on, інакше 255):
    # ім'я на 247..255 байт пройшло б валідацію і впало б уже ПІД ЧАС
    # передачі, коли сервер відхилить "<ім'я>.filepart". Каталогів resume
    # не стосується — для них лишається 255.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$RelativePath,
        [int]$MaximumFileUtf8Bytes = 246,
        [int]$MaximumDirectoryUtf8Bytes = 255
    )

    $segments = @(
        $RelativePath.Replace('\', '/').Split('/') | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }
    )
    for ($segmentIndex = 0; $segmentIndex -lt $segments.Count; $segmentIndex++) {
        $segment = $segments[$segmentIndex]
        $isLeaf = ($segmentIndex -eq ($segments.Count - 1))
        $maximumUtf8Bytes = if ($isLeaf) { $MaximumFileUtf8Bytes } else { $MaximumDirectoryUtf8Bytes }
        $utf8ByteCount = [System.Text.Encoding]::UTF8.GetByteCount($segment)
        if ($utf8ByteCount -gt $maximumUtf8Bytes) {
            return [pscustomobject]@{
                Compatible = $false
                Segment = $segment
                IsDirectory = -not $isLeaf
                Utf8ByteCount = $utf8ByteCount
                MaximumUtf8Bytes = $maximumUtf8Bytes
                Reason = "ім'я '$segment' довше за допустимі $maximumUtf8Bytes байт у UTF-8 (фактично $utf8ByteCount)"
            }
        }
    }
    return [pscustomobject]@{
        Compatible = $true; Segment = $null; IsDirectory = $false; Utf8ByteCount = 0; MaximumUtf8Bytes = 0; Reason = $null
    }
}

# =====================================================================
# TARGETED UPLOAD (не whole-tree synchronize/CompareDirectories)
# =====================================================================

function Test-BRAVOBazaRemoteDirectoryExists {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)]$Session, [Parameter(Mandatory = $true)][string]$RemotePath)
    try {
        return [bool]$Session.FileExists($RemotePath)
    } catch {
        return $false
    }
}

function New-BRAVOBazaRemoteDirectoryRecursive {
    # session.PutFiles НЕ створює відсутні проміжні remote-каталоги (на
    # відміну від "synchronize", яку цей шлях замінює для targeted upload) —
    # тому створюємо їх самі, сегмент за сегментом, толерантно до гонки
    # (інший процес/попередній цикл міг створити той самий каталог між
    # FileExists і CreateDirectory).
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)]$Session, [Parameter(Mandatory = $true)][string]$RemoteDirectoryPath)

    $normalized = $RemoteDirectoryPath.Replace('\', '/').Trim('/')
    if ([string]::IsNullOrWhiteSpace($normalized)) {
        return
    }
    $segments = $normalized -split '/'
    $current = ''
    foreach ($segment in $segments) {
        if ([string]::IsNullOrWhiteSpace($segment)) { continue }
        $current = "$current/$segment"
        if (-not (Test-BRAVOBazaRemoteDirectoryExists -Session $Session -RemotePath $current)) {
            try {
                $Session.CreateDirectory($current)
            } catch {
                # Гонка (хтось інший щойно створив) — перевіряємо ще раз,
                # перш ніж вважати це реальною помилкою.
                if (-not (Test-BRAVOBazaRemoteDirectoryExists -Session $Session -RemotePath $current)) {
                    throw
                }
            }
        }
    }
}

function Get-BRAVOBazaExistingRemoteUploadOutcome {
    # Приватний хелпер (свідомо НЕ експортується): класифікація випадку
    # "remote-шлях кандидата вже зайнятий". Викликається ДВІЧІ на
    # кандидата — рання дешева перевірка і повторна безпосередньо перед
    # PutFiles (мінімізація TOCTOU-вікна). Повертає $null, якщо remote
    # відсутній (звичайний upload дозволено).
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Session,
        [Parameter(Mandatory = $true)][object]$Entry,
        [Parameter(Mandatory = $true)][string]$RemoteFullPath,
        [switch]$DisallowRecovery
    )

    if (-not [bool]$Session.FileExists($RemoteFullPath)) {
        return $null
    }
    $existingRemoteInfo = $Session.GetFileInfo($RemoteFullPath)
    $existingRemoteSize = if ($null -ne $existingRemoteInfo) { [int64]$existingRemoteInfo.Length } else { [int64](-1) }
    if ($DisallowRecovery) {
        return [pscustomobject]@{
            RelativePath = $Entry.RelativePath; Success = $false; Outcome = 'AuditDrift'
            Error = "remote-файл існує, але ПОТОЧНИЙ Full Audit явно позначив кандидата як pending — generic same-size recovery заборонено, перезапис заборонено (local $($Entry.Size) байт, remote $existingRemoteSize байт)"
            Bytes = 0; RemoteSize = $existingRemoteSize
        }
    }
    if ($existingRemoteSize -eq [int64]$Entry.Size) {
        return [pscustomobject]@{
            RelativePath = $Entry.RelativePath; Success = $true; Outcome = 'AlreadyRemote'
            Error = $null; Bytes = 0; RemoteSize = $existingRemoteSize
        }
    }
    return [pscustomobject]@{
        RelativePath = $Entry.RelativePath; Success = $false; Outcome = 'RemoteConflict'
        Error = "remote-файл уже існує з іншим розміром (local $($Entry.Size) байт, remote $existingRemoteSize байт) — перезапис заборонено append-only контрактом"
        Bytes = 0; RemoteSize = $existingRemoteSize
    }
}

function Remove-BRAVOBazaStaleRemotePartial {
    # Прибирає залишок '<ім'я>.filepart' обірваної передачі ПЕРЕД новою.
    # WinSCP за ResumeSupport=On дописує наявний .filepart, не звіряючи його
    # з локальним файлом: якщо файл між обривом і повтором змінився, у копії
    # опинялася суміш двох версій з правильним розміром. Чиїй версії належить
    # залишок, встановити неможливо, тому передача починається з нуля.
    #
    # Це ЄДИНИЙ вузький виняток із "двигун не видаляє файлів на SFTP": один
    # точний шлях, лише незавершений файл самого WinSCP. Викликач зобов'язаний
    # сам виключити справжній файл із такою назвою.
    # Fail closed: Success=$false означає "передачу не починати".
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Session,
        [Parameter(Mandatory = $true)][string]$RemoteFullPath
    )

    $partialRemotePath = "$RemoteFullPath.filepart"
    if (-not [bool]$Session.FileExists($partialRemotePath)) {
        return [pscustomobject]@{ Success = $true; Error = $null }
    }
    # RemoveFiles приймає МАСКУ: без екранування 'doc[1].pdf.filepart' не
    # знайшовся б, а '*' чи '?' в імені зачепив би сусідні файли.
    $removalResult = $Session.RemoveFiles((ConvertTo-BRAVOWinSCPFileMask -Path $partialRemotePath))
    if (-not $removalResult.IsSuccess -or [bool]$Session.FileExists($partialRemotePath)) {
        return [pscustomobject]@{
            Success = $false
            Error = "не вдалося видалити залишок попередньої передачі $partialRemotePath — файл не передано, щоб не змішати дві версії"
        }
    }
    return [pscustomobject]@{ Success = $true; Error = $null }
}

function Invoke-BRAVOBazaFileUpload {
    # Один цільовий upload + легка remote-верифікація (розмір) — O(1) per
    # candidate, не O(усі файли). $Session — injectable (WinSCP.Session або
    # тестовий duck-typed об'єкт з тими самими методами: PutFiles/FileExists/
    # GetFileInfo/CreateDirectory).
    #
    # P1 (hardening round 3): перед PutFiles — цільова перевірка існування
    # САМОГО remote-файлу. WinSCP TransferOptions.OverwriteMode типово =
    # Overwrite, тобто без цієї перевірки кандидат, чий remote-шлях ВЖЕ
    # зайнятий, мовчки ПЕРЕЗАПИСАВ би наявний immutable BAZA-файл. Типовий
    # реальний випадок — crash-вікно: PutFiles попереднього циклу встиг,
    # Save-BRAVOBazaState — ні; наступний цикл знову бачить кандидата.
    # Append-only контракт:
    #   remote відсутній        -> звичайний targeted upload (Outcome=Uploaded)
    #   remote є, розмір збігся -> визнаємо файл уже присутнім/відновленим,
    #                              НУЛЬ PutFiles (Outcome=AlreadyRemote)
    #   remote є, розмір інший  -> Outcome=RemoteConflict, НУЛЬ PutFiles,
    #                              fail visible — ЖОДНОГО overwrite за
    #                              замовчуванням. Якщо колись знадобиться
    #                              overwrite — це мусить бути ОКРЕМА, явно
    #                              названа операторська політика, не тихий
    #                              OverwriteMode=Overwrite.
    # Перевірка цільова (один FileExists, і лише за потреби один GetFileInfo,
    # на КАНДИДАТА): TrustedSkip-записи в цю функцію взагалі не потрапляють,
    # тож O(Verified) remote-викликів не з'являється.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Session,
        [Parameter(Mandatory = $true)][object]$Entry,
        [Parameter(Mandatory = $true)][string]$LocalDirectory,
        [Parameter(Mandatory = $true)][string]$RemoteRootPath,
        # P1 (round 4): кандидат, якого ПОТОЧНИЙ Full Audit явно позначив
        # pending (UploadNew/UploadUpdate), не має права на generic
        # AlreadyRemote same-size recovery: audit уже порівняв за
        # -criteria=time,size і виніс вердикт "не збігається" — збіг ЛИШЕ
        # розміру не сміє його мовчки скасувати. remote відсутній ->
        # звичайний upload; remote існує -> Outcome=AuditDrift (нуль
        # PutFiles, без перезапису).
        [switch]$DisallowExistingRemoteRecovery,
        # Файли стану (ключ — RelativePath): захист справжнього файла з
        # назвою '<ім'я>.filepart', якого локально вже немає.
        [hashtable]$KnownFiles = @{}
    )

    $remoteRelative = $Entry.RelativePath.Replace('\', '/')
    $remoteFullPath = ($RemoteRootPath.TrimEnd('/') + '/' + $remoteRelative)
    $remoteDirectory = Split-Path -Path $remoteFullPath -Parent
    $remoteDirectory = if ([string]::IsNullOrWhiteSpace($remoteDirectory)) { $RemoteRootPath } else { $remoteDirectory.Replace('\', '/') }

    try {
        $existingOutcome = Get-BRAVOBazaExistingRemoteUploadOutcome -Session $Session -Entry $Entry -RemoteFullPath $remoteFullPath -DisallowRecovery:$DisallowExistingRemoteRecovery
        if ($null -ne $existingOutcome) { return $existingOutcome }
        New-BRAVOBazaRemoteDirectoryRecursive -Session $Session -RemoteDirectoryPath $remoteDirectory
        # P2 (round 4): повторна перевірка існування якнайближче до
        # PutFiles (після підготовки remote-каталогів) — звужує TOCTOU-
        # вікно FileExists...PutFiles. Це НЕ розподілена атомарна
        # гарантія: локальний lock — machine-wide, не SFTP-wide;
        # IncrementalAppendOnly вимагає РІВНО ОДНОГО writer-а на кожен
        # керований BAZA remote root (див. OPERATIONS).
        $existingOutcome = Get-BRAVOBazaExistingRemoteUploadOutcome -Session $Session -Entry $Entry -RemoteFullPath $remoteFullPath -DisallowRecovery:$DisallowExistingRemoteRecovery
        if ($null -ne $existingOutcome) { return $existingOutcome }
        if ((Test-Path -LiteralPath "$($Entry.FullPath).filepart") -or $KnownFiles.ContainsKey("$($Entry.RelativePath).filepart")) {
            return [pscustomobject]@{
                RelativePath = $Entry.RelativePath; Success = $false; Outcome = 'Failed'
                Error = "у BAZA є окремий файл '$($Entry.RelativePath).filepart': його назва збігається з тимчасовою назвою передачі, тому файл не передано. Перейменуйте один із них."
                Bytes = 0; RemoteSize = $null
            }
        }
        $partialRemoval = Remove-BRAVOBazaStaleRemotePartial -Session $Session -RemoteFullPath $remoteFullPath
        if (-not $partialRemoval.Success) {
            return [pscustomobject]@{ RelativePath = $Entry.RelativePath; Success = $false; Outcome = 'Failed'; Error = $partialRemoval.Error; Bytes = 0; RemoteSize = $null }
        }
        $transferOptions = New-Object WinSCP.TransferOptions
        $transferOptions.TransferMode = [WinSCP.TransferMode]::Binary
        # P1 (hardening round 2): resume вмикається ЯВНО, а не через
        # built-in default WinSCP (той сам вирішує за порогом розміру,
        # використовувати чи ні тимчасове ".filepart"-ім'я). Явний On
        # робить контракт детермінованим і узгодженим із валідатором імен
        # (Test-BRAVOBazaRemoteNameCompatibility, ліміт файла 246 байт =
        # 255 - 9 байт ".filepart") — legacy-шлях так само працює в парі
        # resumesupport=on + ліміт 246. Свідомо НЕ вимикаємо resume заради
        # "довших імен": без resume обірвана передача лишала б обрізаний
        # файл одразу під остаточним ім'ям. Докачування між циклами немає
        # (залишок видалено вище); у межах однієї передачі WinSCP після
        # обриву зв'язку продовжує її сам.
        $transferOptions.ResumeSupport.State = [WinSCP.TransferResumeSupportState]::On
        # Локальний шлях PutFiles не екранується: WinSCP читає в ньому як
        # маску лише `*` і `?`, а `[`/`]` — буквально (див.
        # ConvertTo-BRAVOWinSCPFileMask); `[[]` — це вже ім'я іншого файлу.
        $transferResult = $Session.PutFiles($Entry.FullPath, $remoteFullPath, $false, $transferOptions)
        if (-not $transferResult.IsSuccess) {
            $failureMessages = @(
                $transferResult.Transfers | Where-Object { $null -ne $_.Error } |
                    ForEach-Object { [string]$_.Error.Message }
            )
            $detail = if ($failureMessages.Count -gt 0) { $failureMessages -join '; ' } else { 'невідома помилка передачі' }
            return [pscustomobject]@{ RelativePath = $Entry.RelativePath; Success = $false; Outcome = 'Failed'; Error = $detail; Bytes = 0; RemoteSize = $null }
        }

        # Легка remote-верифікація: розмір, не checksum (checksum на
        # сотнях тисяч файлів повернув би ту саму O(all) вартість, якої ця
        # зміна навмисно уникає) — targeted, один файл.
        $remoteInfo = $Session.GetFileInfo($remoteFullPath)
        if ($null -eq $remoteInfo -or [int64]$remoteInfo.Length -ne [int64]$Entry.Size) {
            return [pscustomobject]@{
                RelativePath = $Entry.RelativePath; Success = $false; Outcome = 'Failed'
                Error = "remote розмір не збігається після передачі (очікувалось $($Entry.Size))"; Bytes = 0; RemoteSize = $null
            }
        }
        return [pscustomobject]@{ RelativePath = $Entry.RelativePath; Success = $true; Outcome = 'Uploaded'; Error = $null; Bytes = [int64]$Entry.Size; RemoteSize = [int64]$Entry.Size }
    } catch {
        return [pscustomobject]@{ RelativePath = $Entry.RelativePath; Success = $false; Outcome = 'Failed'; Error = $_.Exception.Message; Bytes = 0; RemoteSize = $null }
    }
}

# =====================================================================
# SYNC RESULT
# =====================================================================

function New-BRAVOBazaSyncResult {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Component,
        [Parameter(Mandatory = $true)][string]$CycleId,
        [Parameter(Mandatory = $true)][datetime]$StartedUtc,
        [Parameter(Mandatory = $true)][datetime]$CutoffUtc
    )
    return [pscustomobject]@{
        Component = $Component
        CycleId = $CycleId
        StartedUtc = $StartedUtc
        CutoffUtc = $CutoffUtc
        CompletedUtc = $null
        DiscoveredWithinCutoff = 0
        AlreadyVerified = 0
        Uploaded = 0
        UploadedBytes = [int64]0
        Failed = 0
        FailedFiles = @()
        PendingWithinCutoff = 0
        NewAfterCutoff = 0
        MutationViolations = @()
        # AutoArchivedMutations: $null, доки Status не стане
        # MUTATION_AUTO_ARCHIVED/частково-невдалий MUTATION_VIOLATION через
        # поріг (Invoke-BRAVOBazaMutationAcceptanceCore-результат:
        # Accepted/RenamedRemote/RemoteAbsent/StateRemoved/Failures) —
        # той самий сентинел-патерн, що CutoffSnapshotRelativePaths нижче
        # (StrictMode-безпечне поле в базовій схемі для ВСІХ статусів).
        AutoArchivedMutations = $null
        # P2 (deep review): IncompatibleFiles — кандидати, чиє ім'я/каталог
        # порушує SFTP-обмеження довжини (Test-BRAVOBazaRemoteNameCompatibility)
        # — НЕ upload-яться і НЕ рахуються як Failed/PendingWithinCutoff
        # (це не транзієнтна помилка передачі, перезапуск сам по собі
        # нічого не виправить, доки оператор не скоротить ім'я).
        IncompatibleFiles = @()
        # Текст збою збереження стану циклу; $null — стан збережено.
        StateSaveError = $null
        # Приховані/системні файли, яких двигун не передає (лише видимість:
        # на Status не впливають).
        HiddenSystemSkipped = 0
        HiddenSystemExamples = @()
        # P1 (hardening round 3): захист від перезапису наявних remote-файлів.
        # RecoveredRemote — кандидати, чий remote-шлях уже існував із ТИМ
        # САМИМ розміром (типово: crash-вікно "PutFiles встиг, Save-State ні")
        # — визнані Verified без повторної передачі. RemoteConflicts —
        # кандидати, чий remote-шлях зайнятий файлом ІНШОГО розміру:
        # перезапис заборонено, кожен запис несе RelativePath/LocalSize/
        # RemoteSize.
        RecoveredRemote = 0
        RemoteConflicts = @()
        # P1 (round 4): кандидати, яких ПОТОЧНИЙ Full Audit позначив
        # pending, але їхній remote-шлях зайнятий — generic same-size
        # recovery для них заборонено (Action/Reason з audit + розміри).
        AuditDriftFiles = @()
        # P2 (round 4): відносні шляхи, ПРИСУТНІ у знімку цього циклу
        # (cutoff-membership) — health-time NewAfterCutoff рахує лише
        # файли, яких НЕ БУЛО в знімку, а не "відсутні в persisted state"
        # (несумісні/конфліктні кандидати свідомо не потрапляють у state,
        # але вони існували ДО cutoff і новими не є).
        # P2 (round 5): $null — СЕНТИНЕЛ "знімок недоступний" (цикл не
        # дійшов до знімка або результат синтетичний) -> fallback на
        # persisted state; @() — ВАЛІДНИЙ знімок порожнього каталогу,
        # membership авторитетний (порожній != недоступний).
        CutoffSnapshotRelativePaths = $null
        Status = 'ERROR'
        Error = $null
        Bootstrap = $false
        # P1-3/SKIPPED_CONCURRENT hardening: останній ПІДТВЕРДЖЕНИЙ успішний
        # цикл за даними persisted state (не обов'язково ЦЬОГО результату —
        # для SKIPPED_CONCURRENT це єдиний доступний сигнал "чи є взагалі
        # чому довіряти").
        LastSuccessfulSyncUtc = $null
        # P2 (deep review): видимість періодичного Full Audit — раніше
        # провал НЕ-bootstrap Full Audit залишав LastFullAuditUtc
        # застарілим, але СЛІД цього в SyncResult зникав повністю.
        FullAuditAttempted = $false
        FullAuditSucceeded = $false
        FullAuditError = $null
        LastFullAuditUtc = $null
        # P2 (deep review): видимість публікації remote checkpoint — раніше
        # Write-BRAVOBazaRemoteCheckpoint викликався як [void](...), і
        # Health не мав жодного способу дізнатися, чи публікація вдалась.
        CheckpointAttempted = $false
        CheckpointPublished = $false
        CheckpointError = $null
    }
}

# =====================================================================
# FULL AUDIT ADAPTER
# =====================================================================
# Full Audit НЕ дублює повне SFTP-порівняння (ТЗ п.25: "не дублювати
# business rules"): виклик-точка (Archive/Health) продовжує використовувати
# ІСНУЮЧУ Get-BAZASFTPComparison (WinSCP .NET CompareDirectories, той самий
# механізм, що вже роками працює в production) — цей модуль лише
# перетворює її результат (PendingFiles з абсолютними локальними шляхами)
# у форму, яку Invoke-BRAVOBazaSynchronization розуміє для bootstrap/seed
# (RelativePath-ключі, узгоджені з Get-BRAVOBazaLocalSnapshot). Чиста,
# тестована функція — жодного SFTP I/O тут немає.

function ConvertTo-BRAVOBazaFullAuditResult {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][bool]$ComparisonSuccess,
        [string]$ComparisonError,
        [object[]]$PendingFiles = @(),
        [Parameter(Mandatory = $true)][string]$LocalDirectory,
        [Parameter(Mandatory = $true)][object]$LocalSnapshot,
        # #561: виключені шляхи не потрапляють ні в AlreadyMatching (їх не
        # засівають як Verified), ні в PendingItems (не звітуються як
        # розбіжність). Порожньо — результат той самий, що раніше.
        [AllowEmptyCollection()][string[]]$Exclusions = @()
    )

    $exclusionPatterns = @(@($Exclusions) | Where-Object { -not [string]::IsNullOrEmpty([string]$_) })
    $exclusionCache = @{}
    if (-not $ComparisonSuccess) {
        return [pscustomobject]@{
            Success = $false; Error = $ComparisonError
            AlreadyMatchingRelativePaths = @(); LocalSizes = @{}; LastWriteTimesUtc = @{}
            PendingItems = @()
        }
    }

    # Обидві сторони порівняння нормалізуються ЧЕРЕЗ ТУ САМУ функцію
    # (GetFullPath), а не лише корінь: production PendingFiles[].Path
    # (Get-BAZASFTPComparison) будується через Join-Path $LocalPath
    # $childPath — без канонізації. Якщо нормалізувати лише $normalizedRoot,
    # а pendingFile.Path лишити як є, префіксне порівняння могло мовчки не
    # спрацювати на будь-якому non-canonical вхідному $LocalDirectory
    # (кінцевий "\", змішані роздільники) — файл тоді помилково потрапляв
    # би в "already matching" замість "pending", і drift не виявлявся б.
    $normalizedRoot = ([IO.Path]::GetFullPath($LocalDirectory)).TrimEnd('\', '/')
    $rootPrefix = $normalizedRoot + '\'
    $pendingRelativePaths = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    $missingDirectories = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    # P1 (round 4): pending-вердикт БІЛЬШЕ НЕ втрачається редукцією до
    # "already matching": PendingItems зберігає RelativePath + Action
    # (UploadNew/UploadUpdate з WinSCP ComparisonDifference) + Reason, щоб
    # цикл, який щойно отримав audit-вердикт, міг заборонити generic
    # AlreadyRemote same-size recovery для явно pending кандидатів.
    $pendingItems = New-Object System.Collections.Generic.List[object]
    foreach ($pendingFile in $PendingFiles) {
        # "Збігається" нижче означає лише "різниці немає", тому жодну різницю
        # не можна мовчки пропустити: непередані файли стали б Verified.
        # Різниця, яку не вдалося зіставити з файлами, — провал аудиту.
        $rawPath = [string]$pendingFile.Path
        $pendingAction = if ($null -ne $pendingFile.PSObject.Properties['Action']) { [string]$pendingFile.Action } else { $null }
        $absolutePath = if ([string]::IsNullOrWhiteSpace($rawPath)) { '' } else {
            try { ([IO.Path]::GetFullPath($rawPath)).TrimEnd('\', '/') } catch { '' }
        }
        $isDirectory = [bool]$pendingFile.IsDirectory
        $relative = if ($absolutePath.StartsWith($rootPrefix, [StringComparison]::OrdinalIgnoreCase)) {
            $absolutePath.Substring($rootPrefix.Length)
        } else { '' }
        # #561: виключений шлях (файл чи каталог) аудиту не стосується.
        if ($relative.Length -gt 0 -and $exclusionPatterns.Count -gt 0 -and
            (Test-BRAVOBazaPathExcluded -RelativePath $relative -Patterns $exclusionPatterns -Cache $exclusionCache)) {
            continue
        }
        if ($relative.Length -eq 0 -or ($isDirectory -and $pendingAction -ne 'UploadNew')) {
            return [pscustomobject]@{
                Success = $false
                Error = "різницю порівняння не вдалося зіставити з файлами $normalizedRoot (шлях: '$rawPath', дія: '$pendingAction', каталог: $isDirectory) — результат аудиту не враховано"
                AlreadyMatchingRelativePaths = @(); LocalSizes = @{}; LastWriteTimesUtc = @{}
                PendingItems = @()
            }
        }
        if ($isDirectory) {
            # Відсутній на SFTP каталог WinSCP повертає ОДНІЄЮ різницею, без
            # його файлів: їх додає цикл нижче.
            [void]$missingDirectories.Add($relative)
            continue
        }
        [void]$pendingRelativePaths.Add($relative)
        $pendingReason = if ($null -ne $pendingFile.PSObject.Properties['Reason']) { [string]$pendingFile.Reason } else { $null }
        [void]$pendingItems.Add([pscustomobject]@{
            RelativePath = $relative
            Action = $pendingAction
            Reason = $pendingReason
        })
    }
    if ($missingDirectories.Count -gt 0) {
        # Один прохід за батьківськими каталогами кожного файла, а не
        # "каталоги x файли": і тих, і тих можуть бути тисячі.
        foreach ($relativePath in $LocalSnapshot.Entries.Keys) {
            $parentPath = [string]$relativePath
            while (($separatorIndex = $parentPath.LastIndexOf('\')) -gt 0) {
                $parentPath = $parentPath.Substring(0, $separatorIndex)
                if (-not $missingDirectories.Contains($parentPath)) { continue }
                # Сам каталог не виключений, але окремі файли в ньому можуть бути.
                if ($exclusionPatterns.Count -gt 0 -and
                    (Test-BRAVOBazaPathExcluded -RelativePath ([string]$relativePath) -Patterns $exclusionPatterns -Cache $exclusionCache)) { break }
                if ($pendingRelativePaths.Add([string]$relativePath)) {
                    [void]$pendingItems.Add([pscustomobject]@{
                        RelativePath = [string]$relativePath
                        Action = 'UploadNew'
                        Reason = 'каталог відсутній у хмарі'
                    })
                }
                break
            }
        }
    }

    $alreadyMatching = New-Object System.Collections.Generic.List[string]
    $localSizes = @{}
    $lastWriteTimesUtc = @{}
    foreach ($relativePath in $LocalSnapshot.Entries.Keys) {
        if ($pendingRelativePaths.Contains($relativePath)) { continue }
        if ($exclusionPatterns.Count -gt 0 -and
            (Test-BRAVOBazaPathExcluded -RelativePath ([string]$relativePath) -Patterns $exclusionPatterns -Cache $exclusionCache)) {
            continue
        }
        $entry = $LocalSnapshot.Entries[$relativePath]
        [void]$alreadyMatching.Add($relativePath)
        $localSizes[$relativePath] = $entry.Size
        $lastWriteTimesUtc[$relativePath] = $entry.LastWriteTimeUtc
    }

    return [pscustomobject]@{
        Success = $true; Error = $null
        AlreadyMatchingRelativePaths = $alreadyMatching.ToArray()
        LocalSizes = $localSizes
        LastWriteTimesUtc = $lastWriteTimesUtc
        PendingItems = $pendingItems.ToArray()
    }
}

# =====================================================================
# ORCHESTRATION
# =====================================================================

function Invoke-BRAVOBazaSynchronization {
    # Один sync cycle одного компонента (BAZA_APP або BAZA_WWW). Викликач
    # (Archive або standalone Health) відповідає за:
    #   - серіалізацію з іншими WinSCP-операціями (Enter-BRAVOWinSCPProcessLock);
    #   - передачу вже відкритої $Session АБО параметрів для її відкриття.
    #
    # -Session injectable: реальний WinSCP.Session у production, duck-typed
    # fake у self-test (New-BRAVOSelfTestRuntimeModule + function-local
    # object, той самий injectable-принцип, що вже усюди в цьому комплекті).
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Component,
        [Parameter(Mandatory = $true)][string]$LocalDirectory,
        [Parameter(Mandatory = $true)][string]$RemoteRootPath,
        [Parameter(Mandatory = $true)]$Session,
        [Parameter(Mandatory = $true)][string]$StateRoot,
        # F-CROSSCHECK-02: fail-closed на межі — див. ValidateSet у
        # Get-BRAVOBazaSyncPlan.
        [ValidateSet('Fail')]
        [string]$MutationPolicy = 'Fail',
        # 0 (default) = вимкнено — MUTATION_VIOLATION поводиться як завжди
        # (жорсткий блок). > 0: якщо мутацій за цикл не більше порогу,
        # автоматично виконується та сама rename-preserve операція, що
        # ручний BRAVO_BAZA_RECONCILE.ps1 -AcceptAll (Get-BRAVOBazaSettingsEffective,
        # modules/BRAVO.ArchiveRuntime/BRAVO.ArchiveRuntime.psm1) — опційно,
        # свідомо вмикається оператором проєкту.
        [int]$AutoArchiveMutationThreshold = 0,
        [switch]$BootstrapIfNeeded,
        [scriptblock]$FullAuditProvider,
        # <= 0 вимикає періодичний Full Audit — тільки bootstrap першого
        # запуску лишається дорогим шляхом. Full Audit ловить дрейф, якого
        # incremental-план структурно не бачить (напр. хтось вручну видалив
        # файл на SFTP) — periodic, не на кожному циклі (ТЗ п.12).
        [double]$FullAuditEveryDays = 0,
        # Ручний тригер (напр. майбутній CLI-прапорець ручної синхронізації) —
        # ігнорує вік LastFullAuditUtc і FullAuditEveryDays, але НЕ ігнорує
        # відсутність FullAuditProvider (нема звідки брати audit).
        [switch]$ForceFullAudit,
        # #561: виключення цього компонента (Synchronization.Exclusions.*).
        # Знімок, план і сканування блокерів не бачать виключених шляхів.
        # Порожньо — поведінка і результат без змін.
        [AllowEmptyCollection()][string[]]$Exclusions = @()
    )

    $startedUtc = (Get-Date).ToUniversalTime()
    $cycleId = New-BRAVOBazaCycleId -NowUtc $startedUtc
    $Exclusions = @(@($Exclusions) | Where-Object { -not [string]::IsNullOrEmpty([string]$_) })
    # Fail closed: невалідний шаблон зупиняє цикл ДО будь-якого читання стану
    # чи передачі (ні знімка, ні WinSCP-викликів).
    $exclusionProblem = Get-BRAVOBazaExclusionProblem -Exclusions $Exclusions
    if ($null -ne $exclusionProblem) {
        $result = New-BRAVOBazaSyncResult -Component $Component -CycleId $cycleId -StartedUtc $startedUtc -CutoffUtc $startedUtc
        $result.Status = 'ERROR'
        $result.Error = "$Component — $exclusionProblem; синхронізацію зупинено"
        $result.CompletedUtc = (Get-Date).ToUniversalTime()
        return $result
    }
    $statePath = Get-BRAVOBazaStatePath -StateRoot $StateRoot -Component $Component
    $stateRead = Read-BRAVOBazaState -Path $statePath

    # Спільні прапорці, що заповнюються ОБОМА гілками нижче (пошкоджений
    # стан -> реконсиляція, або звичайний шлях -> можливий bootstrap/
    # periodic audit), і читаються уніфіковано після if/else.
    $isFirstRun = $false
    $state = $null
    $snapshot = $null
    $bootstrapPerformed = $false
    $fullAuditAttemptedThisCycle = $false
    $fullAuditSucceededThisCycle = $false
    $fullAuditErrorThisCycle = $null
    # P1 (round 4): вердикт Full Audit ЦЬОГО циклу — RelativePath ->
    # PendingItem (Action/Reason). Кандидат, якого ПОТОЧНИЙ audit явно
    # позначив pending (напр. UploadUpdate: той самий розмір, інший mtime),
    # НЕ має права на generic AlreadyRemote same-size recovery — інакше
    # цикл мовчки скасовував би щойно отриманий audit-вердикт. Мапа
    # тримає лише СВІЖИЙ вердикт циклу, в якому audit виконався;
    # СТІЙКІСТЬ між циклами забезпечує НЕ вона, а персистований блокер
    # BlockReason=AuditDrift у state-записі шляху (round 5), включно з
    # випадком, коли локальний шлях зник зі знімка (окремий скан, round 6).
    $currentAuditPendingByPath = @{}

    if ($stateRead.Corrupt) {
        # P1-4 (deep review): пошкоджений/несумісний стан раніше ЗАВЖДИ
        # повертав STATE_INVALID негайно, ще ДО того, як -ForceFullAudit/
        # -BootstrapIfNeeded/FullAuditProvider взагалі мали шанс щось
        # виправити — OPERATIONS хибно стверджував, що "наступний Full
        # Audit відновить стан", хоча виконання НІКОЛИ туди не доходило.
        if (-not $BootstrapIfNeeded -or $null -eq $FullAuditProvider) {
            # Health / no recovery authorization: без ОБОХ прапорців немає
            # звідки взяти нове довірене джерело істини — контрольована
            # відмова, старі файли НІКОЛИ не вважаються automatically
            # verified.
            $result = New-BRAVOBazaSyncResult -Component $Component -CycleId $cycleId -StartedUtc $startedUtc -CutoffUtc $startedUtc
            $result.Status = 'STATE_INVALID'
            $result.Error = "стан BAZA пошкоджено або несумісний ($statePath): $($stateRead.Reason). Потрібна повна реконсиляція (Full Audit) — старі файли НЕ вважаються автоматично verified."
            $result.CompletedUtc = (Get-Date).ToUniversalTime()
            return $result
        }

        # Archive / explicit reconciliation path: ОБИДВА -BootstrapIfNeeded
        # і FullAuditProvider присутні — контрольоване відновлення.
        $recoverySnapshot = Get-BRAVOBazaLocalSnapshot -LocalDirectory $LocalDirectory -Exclusions $Exclusions
        if (-not $recoverySnapshot.Success) {
            $result = New-BRAVOBazaSyncResult -Component $Component -CycleId $cycleId -StartedUtc $startedUtc -CutoffUtc $startedUtc
            $result.Status = 'STATE_INVALID'
            $result.Error = "стан пошкоджено ($($stateRead.Reason)); реконсиляцію не вдалося навіть розпочати — не вдалося прочитати локальний каталог: $($recoverySnapshot.Error)"
            $result.CompletedUtc = (Get-Date).ToUniversalTime()
            return $result
        }
        $fullAuditAttemptedThisCycle = $true
        # Error boundary (round 7): виняток провайдера (напр. scope-дефект
        # closure) — це ПРОВАЛ АУДИТУ, а не крах сесії: нормалізуємо в
        # структурований Success=false з точною причиною у FullAuditError,
        # і далі працює звичайний fail-closed шлях провалу аудиту.
        $recoveryAudit = try {
            & $FullAuditProvider $recoverySnapshot
        } catch {
            [pscustomobject]@{
                Success = $false
                Error = "FullAuditProvider кинув виняток: $($_.Exception.Message)"
                AlreadyMatchingRelativePaths = @(); LocalSizes = @{}; LastWriteTimesUtc = @{}; PendingItems = @()
            }
        }
        if (-not $recoveryAudit.Success) {
            # Стара пошкоджена evidence лишається НЕТОРКНУТОЮ на
            # канонічному шляху (ми ще НЕ карантинили її — карантин лише
            # на успішному шляху нижче). Наступне читання знову побачить
            # Corrupt=true, доки причину провалу Full Audit не усунуто.
            $result = New-BRAVOBazaSyncResult -Component $Component -CycleId $cycleId -StartedUtc $startedUtc -CutoffUtc $recoverySnapshot.SnapshotUtc
            $result.Status = 'STATE_INVALID'
            $result.Error = "стан пошкоджено ($($stateRead.Reason)); реконсиляція через Full Audit також не вдалася: $($recoveryAudit.Error). Стара evidence збережена без змін ($statePath) — жоден файл не вважається verified."
            $result.FullAuditAttempted = $true
            $result.FullAuditSucceeded = $false
            $result.FullAuditError = [string]$recoveryAudit.Error
            $result.CompletedUtc = (Get-Date).ToUniversalTime()
            return $result
        }

        # Full Audit успішний — карантинимо СТАРИЙ пошкоджений файл
        # (forensic evidence; best-effort — провал карантину НЕ зупиняє
        # реконсиляцію, бо Save-BRAVOBazaState нижче однаково атомарно
        # перезапише канонічний шлях новим, довіреним станом) і будуємо
        # СВІЖИЙ стан ВИКЛЮЧНО з audit result — жоден запис зі старого
        # (пошкодженого, отже недовіреного) файлу не переноситься.
        $quarantinePath = Join-Path (Split-Path -Path $statePath -Parent) (
            '{0}.state.corrupt.{1}.json' -f $Component, $startedUtc.ToString('yyyyMMdd_HHmmss')
        )
        try {
            if ([IO.File]::Exists($statePath)) {
                [IO.File]::Move($statePath, $quarantinePath)
            }
        } catch {
            # Best-effort forensic copy — див. коментар вище.
        }

        $state = New-BRAVOBazaEmptyState -Component $Component
        foreach ($matchedRelativePath in $recoveryAudit.AlreadyMatchingRelativePaths) {
            $state.Files[$matchedRelativePath] = [pscustomobject]@{
                Size = $recoveryAudit.LocalSizes[$matchedRelativePath]
                LastWriteTimeUtc = $recoveryAudit.LastWriteTimesUtc[$matchedRelativePath]
                UploadedUtc = $startedUtc.ToString('o')
                Verified = $true
            }
        }
        $state.LastFullAuditUtc = $startedUtc.ToString('o')
        $state.AuditRulesVersion = $script:BazaAuditRulesVersion
        $isFirstRun = $false
        $bootstrapPerformed = $true
        $fullAuditSucceededThisCycle = $true
        if ($null -ne $recoveryAudit.PSObject.Properties['PendingItems']) {
            foreach ($auditPendingItem in @($recoveryAudit.PendingItems)) {
                if ($null -eq $auditPendingItem) { continue }
                $currentAuditPendingByPath[[string]$auditPendingItem.RelativePath] = $auditPendingItem
            }
        }
        $snapshot = $recoverySnapshot
    } else {
        $isFirstRun = -not $stateRead.Exists

        # P1-1 (deep review): без -BootstrapIfNeeded (типовий standalone
        # Health fallback, де bootstrap лишається виключною
        # відповідальністю Archive) перший запуск раніше мовчки провалювався
        # у порожній $state -> Get-BRAVOBazaSyncPlan, де КОЖЕН локальний
        # файл виглядав би як "новий" -> ToUpload — для 50+ ГБ дерева це
        # означало б спробу standalone Health перезавантажити ВСЕ заново.
        # Контрольована відмова ДО планувальника/upload — жодного
        # PutFiles-виклику, UploadInvocationCount=0.
        if ($isFirstRun -and -not $BootstrapIfNeeded) {
            $result = New-BRAVOBazaSyncResult -Component $Component -CycleId $cycleId -StartedUtc $startedUtc -CutoffUtc $startedUtc
            $result.Status = 'STATE_NOT_INITIALIZED'
            $result.Error = "$Component — incremental стан не ініціалізовано ($statePath). Спершу виконайте bootstrap через BRAVO_ARCHIV/BAZA."
            $result.CompletedUtc = (Get-Date).ToUniversalTime()
            return $result
        }

        $state = if ($stateRead.Exists) { $stateRead.State } else { New-BRAVOBazaEmptyState -Component $Component }

        # P1-2 (round 6): незавершений trust-перехід Full Audit на диску.
        # Маркер true означає: попередній цикл РОЗПОЧАВ audit-реконсиляцію
        # (write-ahead запис нижче), але фінальне збереження стану могло
        # не відбутись — Verified-записи на диску можуть бути ЗАСТАРІЛОЮ
        # довірою, яку audit уже скасував у пам'яті. Старим записам
        # довіряти не можна, доки реконсиляція не завершиться успішним
        # збереженням.
        $auditReconciliationForced = $false
        if ([bool]$state.AuditReconciliationPending) {
            if (-not $BootstrapIfNeeded -or $null -eq $FullAuditProvider) {
                # Standalone Health: fail closed ДО планувальника — нуль
                # upload, нуль TrustedSkip старих Verified-записів.
                $result = New-BRAVOBazaSyncResult -Component $Component -CycleId $cycleId -StartedUtc $startedUtc -CutoffUtc $startedUtc
                $result.Status = 'RECONCILIATION_REQUIRED'
                $result.Error = "$Component — стан у незавершеній Full Audit реконсиляції (AuditReconciliationPending=true у $statePath): попередній audit міг скасувати довіру до Verified-записів, але фінальне збереження не підтверджене. Потрібен прогін BRAVO_ARCHIV (FullAuditProvider) для повторної реконсиляції."
                $result.CompletedUtc = (Get-Date).ToUniversalTime()
                return $result
            }
            # Archive: примусово повторюємо Full Audit цього ж циклу —
            # маркер знімається лише після успішного ФІНАЛЬНОГО збереження.
            $auditReconciliationForced = $true
        }

        # Знімок ОДИН для всього циклу (і для bootstrap seed, і для плану,
        # і як сам Cutoff) — узгодженість: bootstrap ніколи не бачить
        # ІНШИЙ перелік каталогу, ніж той, що потім планується до upload.
        $snapshot = Get-BRAVOBazaLocalSnapshot -LocalDirectory $LocalDirectory -Exclusions $Exclusions
        if (-not $snapshot.Success) {
            $result = New-BRAVOBazaSyncResult -Component $Component -CycleId $cycleId -StartedUtc $startedUtc -CutoffUtc $startedUtc
            $result.Status = 'ERROR'
            $result.Error = "не вдалося прочитати локальний каталог: $($snapshot.Error)"
            $result.CompletedUtc = (Get-Date).ToUniversalTime()
            return $result
        }

        # Full Audit тригериться або на першому запуску (bootstrap, ТЗ
        # п.15), або періодично, коли попередній Full Audit застарів (ТЗ
        # п.12/13: "Full Audit НЕ запускати після кожного Archive/Health" —
        # тому це виключно ВІК останнього LastFullAuditUtc, а не кожен
        # цикл). FullAuditEveryDays <= 0 вимикає періодичний шлях;
        # лишається лише bootstrap першого запуску.
        $fullAuditOverdue = $false
        # Стан, підтверджений старими правилами аудиту, звіряється один раз
        # незалежно від FullAuditEveryDays: інакше хибні Verified лишалися б
        # до наступного планового аудиту, а за вимкненого аудиту — назавжди.
        $auditRulesOutdated = Test-BRAVOBazaAuditRulesOutdated -State $state -Snapshot $snapshot
        if (-not $isFirstRun -and ($ForceFullAudit -or $auditReconciliationForced -or $auditRulesOutdated)) {
            $fullAuditOverdue = $true
        } elseif (-not $isFirstRun -and $FullAuditEveryDays -gt 0) {
            $lastFullAuditUtc = $null
            if (-not [string]::IsNullOrWhiteSpace([string]$state.LastFullAuditUtc)) {
                try {
                    $lastFullAuditUtc = [DateTime]::Parse(
                        [string]$state.LastFullAuditUtc,
                        [System.Globalization.CultureInfo]::InvariantCulture,
                        [System.Globalization.DateTimeStyles]::RoundtripKind)
                } catch {
                    $lastFullAuditUtc = $null
                }
            }
            # Відсутній/непарсований LastFullAuditUtc у вже-існуючому state
            # (напр. state, створений до появи цього поля) трактується як
            # "прострочено" — консервативно, а не мовчки пропускається
            # назавжди.
            if ($null -eq $lastFullAuditUtc) {
                $fullAuditOverdue = $true
            } else {
                $fullAuditOverdue = ($startedUtc - $lastFullAuditUtc).TotalDays -ge $FullAuditEveryDays
            }
        }

        if (($isFirstRun -or $fullAuditOverdue) -and $BootstrapIfNeeded) {
            # Bootstrap/періодичний Full Audit: одна дорога Full Audit
            # (повне порівняння), щоб НЕ завантажувати повторно файли, які
            # вже фактично є на SFTP (ТЗ п.15), і щоб виявити дрейф (напр.
            # хтось вручну видалив файл на SFTP) — seed/refresh VERIFIED-
            # записів для того, що вже збігається, без жодного upload для
            # них.
            if ($null -eq $FullAuditProvider) {
                if ($isFirstRun) {
                    $result = New-BRAVOBazaSyncResult -Component $Component -CycleId $cycleId -StartedUtc $startedUtc -CutoffUtc $snapshot.SnapshotUtc
                    $result.Status = 'ERROR'
                    $result.Error = 'перший запуск без persisted state вимагає bootstrap Full Audit, але FullAuditProvider не передано'
                    $result.CompletedUtc = (Get-Date).ToUniversalTime()
                    return $result
                }
                # Періодичний Full Audit прострочено, але провайдера немає
                # (напр. виклик з Health, де bootstrap/Full Audit свідомо
                # не передається — Archive's exclusive responsibility). Це
                # НЕ помилка цього циклу: incremental sync продовжується
                # без audit, а прострочення лишається до наступного разу,
                # коли виклик матиме провайдера.
            } else {
                # P1-2 (round 6): write-ahead маркер ПЕРЕД trust-changing
                # Full Audit. Якщо audit скасує довіру до Verified-записів
                # у пам'яті, а фінальне Save-BRAVOBazaState впаде — атомарний
                # запис збереже на диску ПОПЕРЕДНІЙ стан (стара довіра без
                # блокерів), і наступний цикл TrustedSkip-нув би файли,
                # які audit щойно визнав розбіжними. Маркер на диску до
                # аудиту робить це вікно fail-closed: наступний standalone
                # Health відмовляється (RECONCILIATION_REQUIRED), Archive
                # повторює реконсиляцію. Звичайні (без аудиту) цикли
                # маркер НЕ пишуть — їхній збій збереження безпечний
                # (INCOMPLETE, зайва повторна робота, не втрачена довіра).
                $state.AuditReconciliationPending = $true
                try {
                    Save-BRAVOBazaState -Path $statePath -State $state
                } catch {
                    # Маркер зберегти не вдалося -> audit НЕ запускається:
                    # без write-ahead запису trust-перехід був би
                    # незахищеним від збою фінального збереження.
                    $result = New-BRAVOBazaSyncResult -Component $Component -CycleId $cycleId -StartedUtc $startedUtc -CutoffUtc $snapshot.SnapshotUtc
                    $result.Status = 'ERROR'
                    $result.Error = "не вдалося зберегти write-ahead маркер audit-реконсиляції ($statePath): $($_.Exception.Message) — Full Audit НЕ запускався"
                    $result.CompletedUtc = (Get-Date).ToUniversalTime()
                    return $result
                }
                $fullAuditAttemptedThisCycle = $true
                # Error boundary (round 7): див. коментар у recovery-гілці —
                # виняток провайдера нормалізується у провал аудиту
                # (fail-closed: write-ahead маркер уже на диску; для
                # першого запуску цикл поверне ERROR, маркер лишиться true).
                $auditResult = try {
                    & $FullAuditProvider $snapshot
                } catch {
                    [pscustomobject]@{
                        Success = $false
                        Error = "FullAuditProvider кинув виняток: $($_.Exception.Message)"
                        AlreadyMatchingRelativePaths = @(); LocalSizes = @{}; LastWriteTimesUtc = @{}; PendingItems = @()
                    }
                }
                if (-not $auditResult.Success) {
                    $fullAuditErrorThisCycle = [string]$auditResult.Error
                    # Audit провалився -> жодного trust-переходу НЕ було —
                    # маркер знімається (фінальне збереження нижче його
                    # персистує; якщо і воно впаде — на диску лишиться
                    # true, наступний цикл консервативно повторить
                    # реконсиляцію: зайвий audit, не втрачена довіра).
                    $state.AuditReconciliationPending = $false
                    if ($isFirstRun) {
                        # На диску лишається маркер true (записаний вище) —
                        # навмисно: наступний standalone Health на такому
                        # стані відмовиться fail-closed, а Archive повторить
                        # bootstrap-реконсиляцію.
                        $result = New-BRAVOBazaSyncResult -Component $Component -CycleId $cycleId -StartedUtc $startedUtc -CutoffUtc $snapshot.SnapshotUtc
                        $result.Status = 'ERROR'
                        $result.Error = "bootstrap Full Audit не вдався: $($auditResult.Error)"
                        $result.FullAuditAttempted = $true
                        $result.FullAuditSucceeded = $false
                        $result.FullAuditError = $fullAuditErrorThisCycle
                        $result.CompletedUtc = (Get-Date).ToUniversalTime()
                        return $result
                    }
                    # Періодичний (не-bootstrap) Full Audit, що провалився,
                    # не має блокувати вже-працюючий incremental sync —
                    # стан і далі вважається валідним, LastFullAuditUtc НЕ
                    # оновлюється (наступний цикл спробує знову), але це
                    # ПОВИННО бути видимим у SyncResult (P2 review) — не
                    # зникати мовчки.
                } else {
                    $fullAuditSucceededThisCycle = $true
                    if ($null -ne $auditResult.PSObject.Properties['PendingItems']) {
                        foreach ($auditPendingItem in @($auditResult.PendingItems)) {
                            if ($null -eq $auditPendingItem) { continue }
                            $currentAuditPendingByPath[[string]$auditPendingItem.RelativePath] = $auditPendingItem
                        }
                    }
                    $auditMatchedSet = New-Object System.Collections.Generic.HashSet[string]
                    foreach ($matchedRelativePath in $auditResult.AlreadyMatchingRelativePaths) {
                        [void]$auditMatchedSet.Add($matchedRelativePath)
                        $state.Files[$matchedRelativePath] = [pscustomobject]@{
                            Size = $auditResult.LocalSizes[$matchedRelativePath]
                            LastWriteTimeUtc = $auditResult.LastWriteTimesUtc[$matchedRelativePath]
                            UploadedUtc = $startedUtc.ToString('o')
                            Verified = $true
                        }
                    }
                    # Дрейф-реконсиляція: файл, який РАНІШЕ був Verified=true
                    # в state, але повний audit (напр. хтось вручну видалив
                    # його на SFTP) НЕ підтвердив його серед
                    # AlreadyMatchingRelativePaths — це саме "старий
                    # remote-об'єкт зник" (ТЗ п.13). Скидаємо Verified, щоб
                    # звичайний incremental-план цього ж циклу підхопив
                    # його як ToUpload — без цього периодичний Full Audit
                    # був би лише "seed", а не справжньою реконсиляцією.
                    foreach ($localRelativePath in $snapshot.Entries.Keys) {
                        if ($auditMatchedSet.Contains($localRelativePath)) { continue }
                        $existingStateEntry = $state.Files[$localRelativePath]
                        if ($null -ne $existingStateEntry -and $null -ne $existingStateEntry.PSObject.Properties['AuditUnconfirmed']) {
                            $existingStateEntry.PSObject.Properties.Remove('AuditUnconfirmed')
                        }
                        if ($null -ne $existingStateEntry -and [bool]$existingStateEntry.Verified) {
                            $existingStateEntry.Verified = $false
                        }
                    }
                    if ([int]$state.AuditRulesVersion -lt $script:BazaAuditRulesVersion) {
                        # Звірка бачить лише знімок. Старі Verified поза ним
                        # (виключені #561 чи відсутні локально файли) лишаються
                        # недоведеними: щойно файл з'явиться у знімку, звірка
                        # повториться. Verified НЕ скидаємо: інакше зміна файла
                        # того самого розміру минула б контроль мутацій.
                        foreach ($unseenRelativePath in $state.Files.Keys) {
                            if ($snapshot.Entries.ContainsKey($unseenRelativePath)) { continue }
                            $unseenEntry = $state.Files[$unseenRelativePath]
                            if ($null -ne $unseenEntry -and [bool]$unseenEntry.Verified) {
                                $unseenEntry | Add-Member -NotePropertyName AuditUnconfirmed -NotePropertyValue $true -Force
                            }
                        }
                    }
                    $state.LastFullAuditUtc = $startedUtc.ToString('o')
                    $state.AuditRulesVersion = $script:BazaAuditRulesVersion
                    $bootstrapPerformed = $true
                    # P1-2 (round 6): результати audit інтегровано в
                    # пам'ять — маркер знімається В ПАМ'ЯТІ; на диск false
                    # потрапить лише разом з успішним ФІНАЛЬНИМ
                    # Save-BRAVOBazaState наприкінці циклу. Якщо фінальне
                    # збереження впаде — на диску лишиться true (write-
                    # ahead запис вище), і жоден наступний цикл не
                    # довіриться застарілим Verified-записам мовчки.
                    $state.AuditReconciliationPending = $false
                }
            }
        }
    }

    $cutoffUtc = $snapshot.SnapshotUtc
    $plan = Get-BRAVOBazaSyncPlan -Snapshot $snapshot -State $state -MutationPolicy $MutationPolicy -Exclusions $Exclusions

    $result = New-BRAVOBazaSyncResult -Component $Component -CycleId $cycleId -StartedUtc $startedUtc -CutoffUtc $cutoffUtc
    $result.Bootstrap = $bootstrapPerformed
    $result.DiscoveredWithinCutoff = $snapshot.Entries.Count
    $result.HiddenSystemSkipped = $snapshot.HiddenSystemSkipped
    $result.HiddenSystemExamples = $snapshot.HiddenSystemExamples
    $result.CutoffSnapshotRelativePaths = @($snapshot.Entries.Keys)
    $result.AlreadyVerified = $plan.TrustedSkip.Count
    $result.MutationViolations = $plan.MutationViolations
    $result.FullAuditAttempted = $fullAuditAttemptedThisCycle
    $result.FullAuditSucceeded = $fullAuditSucceededThisCycle
    $result.FullAuditError = $fullAuditErrorThisCycle
    $result.LastFullAuditUtc = $state.LastFullAuditUtc

    $uploadedCount = 0
    $uploadedBytes = [int64]0
    $recoveredRemoteCount = 0
    $failedFiles = New-Object System.Collections.Generic.List[object]
    $incompatibleFiles = New-Object System.Collections.Generic.List[object]
    $remoteConflicts = New-Object System.Collections.Generic.List[object]
    $auditDriftFiles = New-Object System.Collections.Generic.List[object]

    # P1-1 (round 6): планувальник ітерує ЛИШЕ знімок, тому persisted
    # AuditDrift-блокер, чий локальний шлях ЗНИК з каталогу, без цього
    # скану ніколи не виринав би — цикл ставав би COMPLETE/Healthy, хоча
    # авторитетний audit-вердикт не розв'язано (локальне зникнення — НЕ
    # позитивна розв'язка). Скан суто локальний по вже завантаженому
    # state (жодного remote-виклику); блокер лишається в state
    # недоторканим, доки оператор не розв'яже розбіжність.
    $blockedExclusionCache = @{}
    foreach ($blockedRelativePath in @($state.Files.Keys)) {
        if ($snapshot.Entries.ContainsKey($blockedRelativePath)) { continue }
        # #561: шлях, що відтоді потрапив під виключення, більше не
        # синхронізується, тож його старий блокер не звітується.
        if ($Exclusions.Count -gt 0 -and
            (Test-BRAVOBazaPathExcluded -RelativePath ([string]$blockedRelativePath) -Patterns $Exclusions -Cache $blockedExclusionCache)) { continue }
        $blockedEntry = $state.Files[$blockedRelativePath]
        if ($null -eq $blockedEntry -or
            $null -eq $blockedEntry.PSObject.Properties['BlockReason'] -or
            [string]$blockedEntry.BlockReason -ne 'AuditDrift') { continue }
        $auditDriftFiles.Add([pscustomobject]@{
            RelativePath = $blockedRelativePath
            Action = if ($null -ne $blockedEntry.PSObject.Properties['AuditAction']) { [string]$blockedEntry.AuditAction } else { $null }
            Reason = if ($null -ne $blockedEntry.PSObject.Properties['AuditReason']) { [string]$blockedEntry.AuditReason } else { $null }
            LocalSize = $null
            RemoteSize = $null
            LocalMissing = $true
            Error = 'локальний файл зник, але audit-drift блокер не розв''язано — зникнення джерела не є позитивною розв''язкою'
        })
    }

    foreach ($candidate in $plan.ToUpload) {
        # P2 (deep review): SFTP filename-compatibility — локальна ЛИШЕ
        # перевірка (жоден remote listing, жоден зайвий stat), рахується
        # лише для candidates у ToUpload, НЕ для сотень тисяч уже Verified
        # файлів.
        $nameCompatibility = Test-BRAVOBazaRemoteNameCompatibility -RelativePath $candidate.RelativePath
        if (-not $nameCompatibility.Compatible) {
            $incompatibleFiles.Add([pscustomobject]@{ RelativePath = $candidate.RelativePath; Reason = $nameCompatibility.Reason })
            # НЕ upload, НЕ Verified=false-pending-retry-forever: ім'я не
            # стане сумісним само по собі, повторна спроба передачі
            # безглузда, доки оператор не скоротить ім'я локально. Стан
            # для нього НЕ записується — наступний цикл побачить того
            # самого кандидата знову (видимий щоразу, точне ім'я в
            # повідомленні), без хибних "upload failed" повідомлень про
            # мережеву/SFTP помилку, якої насправді не було.
            continue
        }
        $candidateAuditPending = $currentAuditPendingByPath[$candidate.RelativePath]
        # P1 (round 5): audit-вердикт СТІЙКИЙ між циклами. Раніше заборона
        # generic recovery жила лише в пам'яті циклу, в якому audit
        # виконався: НАСТУПНИЙ звичайний цикл (без власного аудиту) бачив
        # Verified=false, remote same-size — і мовчки "відновлював" файл,
        # скасовуючи авторитетний вердикт попереднього Full Audit
        # (false-green вікно до наступного планового аудиту). Тепер
        # AUDIT_DRIFT персистує мінімальний блокер у state-записі шляху —
        # звичайні unverified/pending записи (без BlockReason) лишаються
        # придатними до звичайного crash-recovery.
        $candidateStateEntry = $state.Files[$candidate.RelativePath]
        $persistedAuditBlock = (
            $null -ne $candidateStateEntry -and
            $null -ne $candidateStateEntry.PSObject.Properties['BlockReason'] -and
            [string]$candidateStateEntry.BlockReason -eq 'AuditDrift'
        )
        $recoveryDisallowed = ($null -ne $candidateAuditPending) -or $persistedAuditBlock
        $uploadOutcome = Invoke-BRAVOBazaFileUpload -Session $Session -Entry $candidate -LocalDirectory $LocalDirectory -RemoteRootPath $RemoteRootPath -DisallowExistingRemoteRecovery:$recoveryDisallowed -KnownFiles $state.Files
        if ($uploadOutcome.Outcome -eq 'AuditDrift') {
            $blockAction = if ($null -ne $candidateAuditPending) {
                $candidateAuditPending.Action
            } elseif ($persistedAuditBlock -and $null -ne $candidateStateEntry.PSObject.Properties['AuditAction']) {
                [string]$candidateStateEntry.AuditAction
            } else { $null }
            $blockReasonText = if ($null -ne $candidateAuditPending) {
                $candidateAuditPending.Reason
            } elseif ($persistedAuditBlock -and $null -ne $candidateStateEntry.PSObject.Properties['AuditReason']) {
                [string]$candidateStateEntry.AuditReason
            } else { $null }
            $blockDetectedUtc = if ($persistedAuditBlock -and $null -ne $candidateStateEntry.PSObject.Properties['AuditDetectedUtc'] -and
                -not [string]::IsNullOrWhiteSpace([string]$candidateStateEntry.AuditDetectedUtc)) {
                # Первинна дата виявлення дрейфу зберігається — доказ віку
                # проблеми, а не дата останнього повторного спрацювання.
                [string]$candidateStateEntry.AuditDetectedUtc
            } else {
                $startedUtc.ToString('o')
            }
            $auditDriftFiles.Add([pscustomobject]@{
                RelativePath = $candidate.RelativePath
                Action = $blockAction
                Reason = $blockReasonText
                LocalSize = [int64]$candidate.Size
                RemoteSize = $uploadOutcome.RemoteSize
                LocalMissing = $false
                Error = $uploadOutcome.Error
            })
            # Персистуємо блокер (Verified=false + мінімальний audit-доказ).
            # Очищення — ЛИШЕ позитивною розв'язкою: (A) пізніший Full
            # Audit підтвердив збіг — seed перезапише запис начисто; або
            # (B) remote зник — успішний targeted upload + верифікація
            # перезапишуть запис як Verified=true. Збіг розміру НІКОЛИ не
            # очищає блокер — саме цей доказ попередній audit уже визнав
            # недостатнім.
            $state.Files[$candidate.RelativePath] = [pscustomobject]@{
                Size = $candidate.Size
                LastWriteTimeUtc = $candidate.LastWriteTimeUtc
                UploadedUtc = $null
                Verified = $false
                BlockReason = 'AuditDrift'
                AuditAction = $blockAction
                AuditReason = $blockReasonText
                AuditDetectedUtc = $blockDetectedUtc
            }
        } elseif ($uploadOutcome.Outcome -eq 'AlreadyRemote') {
            # P1 (round 3): remote-файл уже існує з тим самим розміром —
            # crash-recovery випадок (upload попереднього циклу пройшов, а
            # state тоді не зберігся). Визнаємо Verified БЕЗ повторної
            # передачі — нуль PutFiles, наявний файл не перезаписується.
            $recoveredRemoteCount++
            $state.Files[$candidate.RelativePath] = [pscustomobject]@{
                Size = $candidate.Size
                LastWriteTimeUtc = $candidate.LastWriteTimeUtc
                UploadedUtc = (Get-Date).ToUniversalTime().ToString('o')
                Verified = $true
            }
        } elseif ($uploadOutcome.Outcome -eq 'RemoteConflict') {
            # P1 (round 3): remote-шлях зайнятий файлом ІНШОГО розміру —
            # перезапис заборонено. Стан для кандидата НЕ пишеться (як і
            # для несумісних імен): наступний цикл знову побачить конфлікт
            # тією самою цільовою перевіркою, доки оператор не вирішить.
            $remoteConflicts.Add([pscustomobject]@{
                RelativePath = $candidate.RelativePath
                LocalSize = [int64]$candidate.Size
                RemoteSize = $uploadOutcome.RemoteSize
                Error = $uploadOutcome.Error
            })
        } elseif ($uploadOutcome.Success) {
            $uploadedCount++
            $uploadedBytes += $uploadOutcome.Bytes
            $state.Files[$candidate.RelativePath] = [pscustomobject]@{
                Size = $candidate.Size
                LastWriteTimeUtc = $candidate.LastWriteTimeUtc
                UploadedUtc = (Get-Date).ToUniversalTime().ToString('o')
                Verified = $true
            }
        } else {
            $failedFiles.Add([pscustomobject]@{ RelativePath = $candidate.RelativePath; Error = $uploadOutcome.Error })
            # Явно НЕ verified — наступний цикл повторить спробу (crash/
            # failure-safe: ТЗ п.4 і сценарій "crash посеред upload").
            $state.Files[$candidate.RelativePath] = [pscustomobject]@{
                Size = $candidate.Size
                LastWriteTimeUtc = $candidate.LastWriteTimeUtc
                UploadedUtc = $null
                Verified = $false
            }
        }
    }

    $result.Uploaded = $uploadedCount
    $result.UploadedBytes = $uploadedBytes
    $result.RecoveredRemote = $recoveredRemoteCount
    $result.Failed = $failedFiles.Count
    $result.FailedFiles = $failedFiles.ToArray()
    $result.PendingWithinCutoff = $failedFiles.Count
    $result.IncompatibleFiles = $incompatibleFiles.ToArray()
    $result.RemoteConflicts = $remoteConflicts.ToArray()
    $result.AuditDriftFiles = $auditDriftFiles.ToArray()

    $completedUtc = (Get-Date).ToUniversalTime()
    $result.CompletedUtc = $completedUtc

    # #293: авто-архівування — побічний ефект, а не статус. Воно виконується за
    # тих самих умов, що й раніше (поріг не змінено), але підсумковий Status
    # визначає драбина нижче: AUDIT_DRIFT/REMOTE_CONFLICT/INCOMPATIBLE_NAME того
    # самого циклу мають пріоритет над MUTATION_AUTO_ARCHIVED і не маскуються.
    $autoArchiveAttempted = $false
    $autoArchiveClean = $false
    if ($failedFiles.Count -eq 0 -and $plan.MutationViolations.Count -gt 0 -and $MutationPolicy -eq 'Fail' -and
        $AutoArchiveMutationThreshold -gt 0 -and $plan.MutationViolations.Count -le $AutoArchiveMutationThreshold) {
        # Поріг-based авто-архівування (опційне, default вимкнено —
        # AutoArchiveMutationThreshold=0). Той самий rename-preserve
        # механізм, що ручний -AcceptAll, викликаний через спільне
        # лок-вільне ядро (lock уже тримає Invoke-BRAVOBazaComponentSyncSession,
        # $state — уже в пам'яті цього циклу, збереження — єдиний
        # Save-BRAVOBazaState нижче разом з рештою змін циклу).
        $autoArchiveMutationPaths = @{}
        foreach ($mutation in @($plan.MutationViolations)) { $autoArchiveMutationPaths[$mutation.RelativePath] = $true }
        $autoArchiveAcceptPaths = @($plan.MutationViolations | ForEach-Object { $_.RelativePath })
        $autoArchiveResult = Invoke-BRAVOBazaMutationAcceptanceCore `
            -State $state `
            -RemoteRootPath $RemoteRootPath `
            -Session $Session `
            -MutationPathLookup $autoArchiveMutationPaths `
            -AcceptRelativePaths $autoArchiveAcceptPaths
        $result.AutoArchivedMutations = $autoArchiveResult
        $autoArchiveAttempted = $true
        $autoArchiveClean = ($autoArchiveResult.Failures.Count -eq 0)
    }

    if ($failedFiles.Count -gt 0) {
        $result.Status = 'INCOMPLETE'
    } elseif ($autoArchiveAttempted -and -not $autoArchiveClean) {
        # Fail-closed: часткова/повна невдача rename — нерозв'язані
        # шляхи лишаються заблокованими рівно як і без порогу.
        $result.Status = 'MUTATION_VIOLATION'
    } elseif ($autoArchiveClean -and $auditDriftFiles.Count -eq 0 -and $remoteConflicts.Count -eq 0 -and $incompatibleFiles.Count -eq 0) {
        $result.Status = 'MUTATION_AUTO_ARCHIVED'
    } elseif (-not $autoArchiveClean -and $plan.MutationViolations.Count -gt 0 -and $MutationPolicy -eq 'Fail') {
        $result.Status = 'MUTATION_VIOLATION'
    } elseif ($auditDriftFiles.Count -gt 0) {
        # P1 (round 4): audit-вердикт не скасовано, але й не виконано —
        # явний не-COMPLETE статус: provenance не просувається, checkpoint
        # не публікується, Health -> CRITICAL. LastFullAuditUtc при цьому
        # МІГ просунутись вище (audit УСПІШНО завершився і виявив drift) —
        # це свіжість аудиту, НЕ успішність синхронізації.
        $result.Status = 'AUDIT_DRIFT'
        $auditDriftPreview = @(
            $auditDriftFiles | Select-Object -First 3 | ForEach-Object {
                if ($_.LocalMissing) {
                    "$($_.RelativePath) [$($_.Action)] (ЛОКАЛЬНЕ ДЖЕРЕЛО ВІДСУТНЄ, блокер не розв'язано)"
                } else {
                    "$($_.RelativePath) [$($_.Action)] (local $($_.LocalSize) байт, remote $($_.RemoteSize) байт)"
                }
            }
        ) -join '; '
        $result.Error = (
            "$($auditDriftFiles.Count) шлях(ів) з нерозв'язаним Full Audit drift-вердиктом: " +
            "$auditDriftPreview — перезапис заборонено, generic same-size recovery не застосовується, цикл не вважається успішним"
        )
    } elseif ($remoteConflicts.Count -gt 0) {
        # P1 (round 3): конфлікт із наявним remote-файлом іншого розміру —
        # явний не-COMPLETE статус: provenance успішного циклу не
        # просувається, checkpoint не публікується, Health -> CRITICAL.
        $result.Status = 'REMOTE_CONFLICT'
        $conflictPreview = @(
            $remoteConflicts | Select-Object -First 3 | ForEach-Object {
                "$($_.RelativePath) (local $($_.LocalSize) байт, remote $($_.RemoteSize) байт)"
            }
        ) -join '; '
        $result.Error = (
            "$($remoteConflicts.Count) кандидат(ів) конфліктують з уже наявними remote-файлами іншого розміру: " +
            "$conflictPreview — перезапис заборонено append-only контрактом, цикл не вважається успішним"
        )
    } elseif ($incompatibleFiles.Count -gt 0) {
        # P1 (hardening round 2): несумісні імена НЕ дають успішного циклу.
        # Раніше Failed=0 при пропущених несумісних кандидатах давав
        # COMPLETE: LastSuccessfulSyncUtc просувався і публікувався
        # "успішний" checkpoint, хоча частину даних свідомо НЕ передано.
        # Явний статус (а не INCOMPLETE) — щоб оператор одразу бачив
        # причину: це не мережевий збій, а імена, які треба скоротити.
        # Provenance успішного циклу (LastCycleId/LastSuccessfulSyncUtc)
        # НЕ просувається; checkpoint не публікується (gate на COMPLETE у
        # Invoke-BRAVOBazaComponentSyncSession); сумісні файли цього ж
        # циклу передано і закомічено в state вище — повторно вони не
        # передаватимуться.
        $result.Status = 'INCOMPATIBLE_NAME'
        $incompatibleNamesPreview = @(
            $incompatibleFiles | Select-Object -First 3 | ForEach-Object { $_.RelativePath }
        ) -join ', '
        $result.Error = (
            "$($incompatibleFiles.Count) кандидат(ів) не передано через несумісні з SFTP імена " +
            "(напр.: $incompatibleNamesPreview) — цикл не вважається успішним"
        )
    } else {
        $result.Status = 'COMPLETE'
        $state.LastCycleId = $cycleId
        $state.LastSuccessfulSyncUtc = $completedUtc.ToString('o')
    }

    try {
        Save-BRAVOBazaState -Path $statePath -State $state
    } catch {
        # Стан не вдалось зберегти — для ЗВИЧАЙНОГО циклу наступний прогін
        # побачить старий (менш повний, але не пошкоджений) стан і визнає
        # вже передані файли через targeted same-size перевірку
        # (AlreadyRemote, round 3) — безпечний degrade (зайва перевірка, не
        # втрачена робота), тому успішний sync не стає ERROR лише через
        # це, але результат мусить це відобразити. Для циклів із Full
        # Audit безпека trust-переходу тримається НЕ на цьому: write-ahead
        # маркер AuditReconciliationPending (round 6) у такому випадку
        # лишається true на диску, і наступний цикл реконсилюється
        # fail-closed замість довіри застарілим Verified-записам.
        # #285: MUTATION_AUTO_ARCHIVED теж успіх (Test-BRAVOBazaSyncStatusSuccess):
        # remote уже перейменовано, а зміну стану не збережено — не успіх.
        if ($result.Status -in @('COMPLETE', 'MUTATION_AUTO_ARCHIVED')) {
            $result.Status = 'INCOMPLETE'
        }
        # Текст REMOTE_CONFLICT/AUDIT_DRIFT/INCOMPATIBLE_NAME (шляхи й розміри) не губиться.
        $stateSaveError = "передачу завершено, але не вдалося зберегти стан: $($_.Exception.Message)"
        $result.StateSaveError = $stateSaveError
        $result.Error = if ([string]::IsNullOrWhiteSpace([string]$result.Error)) { $stateSaveError } else { "$($result.Error); $stateSaveError" }
    }

    # P1-3/SKIPPED_CONCURRENT hardening: LastSuccessfulSyncUtc З ЦЬОГО
    # стану (після можливого оновлення вище) — доступний навіть коли
    # ЦЕЙ цикл сам не COMPLETE, як довідка "коли востаннє точно вдалось".
    $result.LastSuccessfulSyncUtc = $state.LastSuccessfulSyncUtc

    return $result
}

# =====================================================================
# REMOTE CHECKPOINT (metadata only — не заміна persisted state)
# =====================================================================

function Get-BRAVOBazaRemoteCheckpointName {
    return '.bravo-sync.json'
}

function Write-BRAVOBazaRemoteCheckpoint {
    # Публікується ЛИШЕ як останній крок УСПІШНОГО sync (ТЗ п.11) — partial/
    # failed цикл не повинен публікувати "successful" checkpoint. Метадані
    # лише: жодних credentials/webhook/secret значень (ТЗ п.24).
    #
    # #398 (P3): "успішний" тут — те саме канонічне визначення, що й для
    # Archive/Health (Test-BRAVOBazaSyncStatusSuccess: COMPLETE і
    # MUTATION_AUTO_ARCHIVED), а не лише COMPLETE. Раніше checkpoint
    # публікувався ЛИШЕ для COMPLETE: цикл, що завершився MUTATION_AUTO_
    # ARCHIVED (успішний за тим самим контрактом #285/#293), лишав
    # зовнішнього спостерігача (checkpoint-читача) із ЗАСТАРІЛОЮ міткою
    # попереднього COMPLETE-циклу — суто спостережуваність, Health сам
    # checkpoint не читає. Статуси помилок/збоїв (INCOMPLETE,
    # MUTATION_VIOLATION, AUDIT_DRIFT, REMOTE_CONFLICT, INCOMPATIBLE_NAME,
    # ERROR, SKIPPED_CONCURRENT) НЕ входять у Test-BRAVOBazaSyncStatusSuccess
    # і тому й далі не публікують checkpoint.
    #
    # P2 (deep review): результат більше НЕ [bool] — виклик-точка раніше
    # обгортала виклик у [void](...) і повністю викидала результат: Health
    # не мав способу дізнатись, чи публікація насправді вдалась
    # ("write-only" checkpoint). Тепер повертається структурований
    # Attempted/Published/Error, який Invoke-BRAVOBazaComponentSyncSession
    # переносить у SyncResult.
    #
    # Публікація через ТИМЧАСОВЕ remote-ім'я + явна заміна (P2, hardening
    # round 2): вміст завжди спершу ПОВНІСТЮ лягає під тимчасовим іменем —
    # канонічний шлях ніколи не містить частково записаного JSON (crash/
    # розрив мережі посеред PutFiles напряму в .bravo-sync.json лишив би
    # там обрізаний файл). Далі, якщо канонічний checkpoint від
    # попереднього циклу ВЖЕ існує, він явно видаляється перед
    # MoveFile(temp -> canonical): SFTP-rename переносимо НЕ гарантує
    # перезапису наявної цілі (перший цикл проходив, а кожен наступний
    # падав би на rename). Свідомо НЕ заявляємо атомарності заміни:
    # generic SFTP її не дає, а checkpoint — write-only телеметрія для
    # зовнішнього спостерігача, НЕ джерело correctness для Health. Вікно
    # неатомарності вузьке і чесне: між RemoveFiles та MoveFile читач може
    # побачити checkpoint ВІДСУТНІМ — але ніколи частковим.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Session,
        [Parameter(Mandatory = $true)][string]$RemoteRootPath,
        [Parameter(Mandatory = $true)][object]$SyncResult
    )
    if (-not (Test-BRAVOBazaSyncStatusSuccess -Status $SyncResult.Status)) {
        return [pscustomobject]@{ Attempted = $false; Published = $false; Error = $null }
    }
    $checkpoint = [ordered]@{
        cycleId = $SyncResult.CycleId
        lastSuccessfulSyncUtc = $SyncResult.CompletedUtc.ToString('o')
        cutoffUtc = $SyncResult.CutoffUtc.ToString('o')
        uploadedFiles = $SyncResult.Uploaded
        uploadedBytes = $SyncResult.UploadedBytes
        pendingWithinCutoff = $SyncResult.PendingWithinCutoff
        failed = $SyncResult.Failed
        host = [Environment]::MachineName
    }
    $tempLocalPath = Join-Path ([IO.Path]::GetTempPath()) ('bravo-sync-{0}.json' -f [guid]::NewGuid().ToString('N'))
    try {
        $json = $checkpoint | ConvertTo-Json -Depth 3
        [IO.File]::WriteAllText($tempLocalPath, $json, (New-Object Text.UTF8Encoding($false)))
        $canonicalRemoteCheckpointPath = ($RemoteRootPath.TrimEnd('/') + '/' + (Get-BRAVOBazaRemoteCheckpointName))
        $temporaryRemoteCheckpointPath = ($RemoteRootPath.TrimEnd('/') + '/.bravo-sync.json.tmp-' + [guid]::NewGuid().ToString('N'))
        $transferOptions = New-Object WinSCP.TransferOptions
        $transferOptions.TransferMode = [WinSCP.TransferMode]::Binary
        $transferResult = $Session.PutFiles($tempLocalPath, $temporaryRemoteCheckpointPath, $false, $transferOptions)
        if (-not $transferResult.IsSuccess) {
            return [pscustomobject]@{ Attempted = $true; Published = $false; Error = 'не вдалося завантажити тимчасовий checkpoint' }
        }
        try {
            # Явна заміна попереднього checkpoint: RemoveFiles лише для
            # ВЛАСНОГО телеметрійного файлу двигуна — жодні дані бекапів
            # цим шляхом не видаляються ніколи. P2 (round 3): результат
            # RemoveFiles НЕ відкидається — WinSCP репортує per-file збої в
            # RemovalOperationResult без винятку; ігнорування означало б
            # "заміна вдалася", хоча стара ціль лишилась і MoveFile нижче
            # впаде або, гірше, репортнеться неправда.
            if ([bool]$Session.FileExists($canonicalRemoteCheckpointPath)) {
                $canonicalRemovalResult = $Session.RemoveFiles($canonicalRemoteCheckpointPath)
                if ($null -eq $canonicalRemovalResult -or -not [bool]$canonicalRemovalResult.IsSuccess) {
                    try { [void]$Session.RemoveFiles($temporaryRemoteCheckpointPath) } catch {
                        # Best-effort cleanup tmp-файлу: першопричина (збій
                        # видалення попереднього checkpoint) важливіша.
                    }
                    return [pscustomobject]@{
                        Attempted = $true; Published = $false
                        Error = 'не вдалося прибрати попередній checkpoint перед заміною — заміну НЕ виконано, канонічний шлях лишився зі старим checkpoint'
                    }
                }
            }
            $Session.MoveFile($temporaryRemoteCheckpointPath, $canonicalRemoteCheckpointPath)
        } catch {
            # Заміна не вдалася — прибираємо тимчасовий файл (best-effort),
            # щоб не лишати сміття на SFTP; checkpoint вважається
            # неопублікованим.
            try { [void]$Session.RemoveFiles($temporaryRemoteCheckpointPath) } catch {
                # Best-effort cleanup: збій прибирання tmp-файлу не
                # важливіший за ПЕРШУ помилку (збій заміни), яку повертаємо
                # нижче. Осиротілий .tmp-* на SFTP нешкідливий.
            }
            return [pscustomobject]@{ Attempted = $true; Published = $false; Error = "не вдалося замінити checkpoint на канонічному імені: $($_.Exception.Message)" }
        }
        return [pscustomobject]@{ Attempted = $true; Published = $true; Error = $null }
    } catch {
        return [pscustomobject]@{ Attempted = $true; Published = $false; Error = $_.Exception.Message }
    } finally {
        if (Test-Path -LiteralPath $tempLocalPath -PathType Leaf) {
            Remove-Item -LiteralPath $tempLocalPath -Force -ErrorAction SilentlyContinue
        }
    }
}

# =====================================================================
# NEW-AFTER-CUTOFF (легкий, ЛИШЕ локальний перелік — без SFTP)
# =====================================================================

function Update-BRAVOBazaSyncResultNewAfterCutoff {
    # SyncResult.NewAfterCutoff НЕ обчислюється всередині
    # Invoke-BRAVOBazaSynchronization: це за задумом health-time concern
    # (ТЗ п.8/10) — "скільки файлів з'явилося з моменту cutoff ДО ЗАРАЗ",
    # де "зараз" — момент, коли Health (не sync) оцінює результат, можливо
    # хвилини по тому. Дешева ЛИШЕ-локальна перевірка (жодного SFTP-виклику,
    # тому безпечна для Fast Health): свіжий перелік локального каталогу,
    # файли, ЯКИХ немає серед ключів persisted state (щойно оновленого
    # синхронізацією, чий cutoff-знімок ПОВНІСТЮ записується в state.Files
    # — і Verified=true, і Verified=false/pending) — це НОВІ, ще не
    # побачені sync-ом файли. Мутує й повертає той самий SyncResult.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][object]$SyncResult,
        [Parameter(Mandatory = $true)][string]$LocalDirectory,
        [Parameter(Mandatory = $true)][string]$StateRoot,
        # #561: свіжий знімок будується з тими самими виключеннями, що й знімок
        # циклу, інакше виключений файл рахувався б «новим після cutoff».
        [AllowEmptyCollection()][string[]]$Exclusions = @()
    )

    if ($SyncResult.Status -notin @('COMPLETE', 'INCOMPLETE', 'MUTATION_VIOLATION', 'MUTATION_AUTO_ARCHIVED', 'INCOMPATIBLE_NAME', 'REMOTE_CONFLICT', 'AUDIT_DRIFT')) {
        # ERROR/STATE_INVALID: стан ненадійний або синхронізація взагалі не
        # відбулась — NewAfterCutoff тут не має сенсу, лишаємо 0.
        # INCOMPATIBLE_NAME/REMOTE_CONFLICT/AUDIT_DRIFT/MUTATION_AUTO_ARCHIVED
        # дозволені: цикл реально відбувся і state збережено — локальна
        # діагностика "скільки файлів з'явилось після cutoff" для них так
        # само валідна.
        return $SyncResult
    }

    $statePath = Get-BRAVOBazaStatePath -StateRoot $StateRoot -Component $SyncResult.Component
    $stateRead = Read-BRAVOBazaState -Path $statePath
    if (-not $stateRead.Exists -or $stateRead.Corrupt) {
        return $SyncResult
    }

    $freshSnapshot = Get-BRAVOBazaLocalSnapshot -LocalDirectory $LocalDirectory -Exclusions $Exclusions
    if (-not $freshSnapshot.Success) {
        return $SyncResult
    }

    # P2 (round 4): cutoff-membership — ЧЛЕНСТВО У ЗНІМКУ ЦЬОГО ЦИКЛУ, а
    # не "відсутність у persisted state". Несумісні/конфліктні/audit-drift
    # кандидати свідомо НЕ записуються в state, але вони існували ДО
    # cutoff — "новими після cutoff" вони не є. І навпаки: файл, доданий
    # ПІСЛЯ знімка з навмисно старим LastWriteTime (backdated), у знімку
    # відсутній — отже, рахується (timestamp ніколи не є критерієм
    # членства).
    # P2 (round 5): "порожній знімок" != "знімка немає". $null у
    # CutoffSnapshotRelativePaths — сентинел "недоступно" (лише тоді
    # fallback на persisted state); @() — валідний знімок ПОРОЖНЬОГО
    # каталогу, membership авторитетний: файл, що з'явився після такого
    # cutoff, рахується новим навіть якщо старий persisted state ще
    # пам'ятає його з давніших циклів.
    $cutoffSnapshotCaptured = ($null -ne $SyncResult.CutoffSnapshotRelativePaths)
    $cutoffMembership = New-Object System.Collections.Generic.HashSet[string]
    if ($cutoffSnapshotCaptured) {
        foreach ($cutoffSeenPath in @($SyncResult.CutoffSnapshotRelativePaths)) {
            if (-not [string]::IsNullOrWhiteSpace([string]$cutoffSeenPath)) {
                [void]$cutoffMembership.Add([string]$cutoffSeenPath)
            }
        }
    }

    $newCount = 0
    foreach ($relativePath in $freshSnapshot.Entries.Keys) {
        if ($cutoffSnapshotCaptured) {
            if (-not $cutoffMembership.Contains($relativePath)) {
                $newCount++
            }
        } elseif (-not $stateRead.State.Files.ContainsKey($relativePath)) {
            $newCount++
        }
    }
    $SyncResult.NewAfterCutoff = $newCount
    return $SyncResult
}

# =====================================================================
# FAST HEALTH (з уже готового SyncResult — жодного нового порівняння)
# =====================================================================

function Test-BRAVOBazaSyncResultFresh {
    [CmdletBinding()]
    param(
        [object]$SyncResult,
        [Parameter(Mandatory = $true)][double]$MaxAgeMinutes,
        [datetime]$NowUtc = (Get-Date).ToUniversalTime()
    )
    if ($null -eq $SyncResult -or $null -eq $SyncResult.CompletedUtc) {
        return $false
    }
    $ageMinutes = ($NowUtc - $SyncResult.CompletedUtc).TotalMinutes
    return ($ageMinutes -ge 0 -and $ageMinutes -le $MaxAgeMinutes)
}

function Test-BRAVOBazaSyncStatusSuccess {
    # Єдине джерело правди "цикл BAZA-синхронізації успішний" для Archive
    # (-SyncBAZA/Main, exit code) і Health (OPERATIONS.md): COMPLETE та
    # MUTATION_AUTO_ARCHIVED (INFO за контрактом: стару remote-версію збережено
    # rename-ом, нову заллє наступний цикл). Усе інше, включно з незнайомим
    # значенням, — не успіх (fail visible).
    [CmdletBinding()]
    param([AllowNull()][AllowEmptyString()][string]$Status)
    return ($Status -in @('COMPLETE', 'MUTATION_AUTO_ARCHIVED'))
}

function Get-BRAVOBazaSyncResultDetail {
    # Файли й кількість за категоріями циклу одним рядком: для журналу,
    # помилки. Порожньо, коли сказати нічого. Для сповіщення — -AsLines і
    # межа переліку невдалих перейменувань; повний перелік — у журналі.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][object]$SyncResult,
        [int]$MaximumRenameFailures = [int]::MaxValue,
        [switch]$AsLines
    )

    $status = [string]$SyncResult.Status
    # Статус показує лише одну категорію, а в циклі їх може бути кілька:
    # текст двигуна (SyncResult.Error) не замінюється, решта категорій
    # додається кількістю.
    $detailParts = New-Object System.Collections.Generic.List[string]
    $mutations = @($SyncResult.MutationViolations)
    $archivedMutations = $SyncResult.AutoArchivedMutations
    if ($mutations.Count -gt 0) {
        $mutationPreview = @($mutations | Select-Object -First 3 | ForEach-Object { [string]$_.RelativePath }) -join ', '
        $mutationText = "змінено вже підтверджені файли: $($mutations.Count) (напр.: $mutationPreview)"
        if ($status -eq 'MUTATION_VIOLATION') { $mutationText += ' — перезапис заборонено MutationPolicy' }
        $detailParts.Add($mutationText)
    }
    if ($null -ne $archivedMutations) {
        $renamedCount = @($archivedMutations.RenamedRemote).Count
        $absentCount = @($archivedMutations.RemoteAbsent).Count
        if ($renamedCount -gt 0) { $detailParts.Add("попередні версії збережено на SFTP як *.replaced_<дата>: $renamedCount") }
        if ($absentCount -gt 0) { $detailParts.Add("попередньої версії під цим іменем на SFTP уже немає: $absentCount") }
        $renameFailures = @($archivedMutations.Failures)
        foreach ($renameFailure in @($renameFailures | Select-Object -First $MaximumRenameFailures)) {
            $detailParts.Add("не вдалося перейменувати попередню версію на SFTP: $($renameFailure.RelativePath): $($renameFailure.Error)")
        }
        if ($renameFailures.Count -gt $MaximumRenameFailures) {
            $detailParts.Add("не вдалося перейменувати: ще $($renameFailures.Count - $MaximumRenameFailures), повний перелік у журналі")
        }
        if ($status -eq 'MUTATION_AUTO_ARCHIVED') { $detailParts.Add('нові версії передасть наступний цикл') }
    }
    if (@($SyncResult.FailedFiles).Count -gt 0) {
        $failedPreview = @(
            @($SyncResult.FailedFiles) | Select-Object -First 3 | ForEach-Object { "$($_.RelativePath): $($_.Error)" }
        ) -join '; '
        $detailParts.Add("не передано файлів: $(@($SyncResult.FailedFiles).Count) (напр.: $failedPreview)")
    }
    if (-not [string]::IsNullOrWhiteSpace([string]$SyncResult.Error)) { $detailParts.Add([string]$SyncResult.Error) }
    if ($status -ne 'AUDIT_DRIFT' -and @($SyncResult.AuditDriftFiles).Count -gt 0) {
        $detailParts.Add("також шляхи з розбіжністю Full Audit: $(@($SyncResult.AuditDriftFiles).Count)")
    }
    if ($status -ne 'REMOTE_CONFLICT' -and @($SyncResult.RemoteConflicts).Count -gt 0) {
        $detailParts.Add("також конфлікти з файлами іншого розміру на SFTP: $(@($SyncResult.RemoteConflicts).Count)")
    }
    if ($status -ne 'INCOMPATIBLE_NAME' -and @($SyncResult.IncompatibleFiles).Count -gt 0) {
        $detailParts.Add("також несумісні з SFTP імена: $(@($SyncResult.IncompatibleFiles).Count)")
    }
    if ($AsLines) { return $detailParts.ToArray() }
    return ($detailParts.ToArray() -join '; ')
}

function Get-BRAVOBazaAutoArchiveEvent {
    # Подія «цикл заархівував змінені файли» або порожній вивід. #293: статус циклу
    # може бути й іншим (REMOTE_CONFLICT, AUDIT_DRIFT, INCOMPATIBLE_NAME), тож
    # головна ознака — RenamedRemote. Подія не повторюється щоцикла: якщо стан
    # не записався, remote уже перейменовано й наступний цикл нічого не
    # перейменовує; коли запис відновиться, можлива ще одна подія.
    [CmdletBinding()]
    param(
        [AllowNull()][object]$SyncResult,
        [Parameter(Mandatory = $true)][string]$ComponentName,
        [string]$Provider = 'discord'
    )

    if ($null -eq $SyncResult -or $null -eq $SyncResult.AutoArchivedMutations) { return }
    if ($SyncResult.Status -ne 'MUTATION_AUTO_ARCHIVED' -and
        @($SyncResult.AutoArchivedMutations.RenamedRemote).Count -eq 0) { return }

    $archivedCount = @($SyncResult.AutoArchivedMutations.Accepted).Count
    $failedCount = @($SyncResult.AutoArchivedMutations.Failures).Count
    $summaryText = "Автоматично заархівовано: $(Format-BRAVOUkrainianCount -Count $archivedCount -One 'файл' -Few 'файли' -Many 'файлів')."
    if ($failedCount -gt 0) { $summaryText += " Не вдалося: $failedCount." }
    # Сповіщення скорочується по межі рядка (Limit-BRAVONotificationPayload),
    # тому кожна подробиця — окремий рядок обмеженої довжини. Маскування —
    # ДО обрізання: уламок секрету маскувальник уже не впізнав би.
    $maximumDetailLength = 250
    $detailLines = @(
        foreach ($detailLine in @("Статус циклу: $($SyncResult.Status)") + @(Get-BRAVOBazaSyncResultDetail -SyncResult $SyncResult -MaximumRenameFailures 3 -AsLines)) {
            $detailText = [string](Protect-BRAVOEgressText -Text ([string]$detailLine -replace '\s*[\r\n]+\s*', ' ') -Channel 'notification/baza-auto-archive').Text
            if ($detailText.Length -gt $maximumDetailLength) { $detailText = $detailText.Substring(0, $maximumDetailLength) + '…' }
            if ($Provider -eq 'discord') {
                $detailText -replace '([\\*_~|>`])', '\$1'
            } else {
                # Slack трактує <...> як посилання.
                $detailText.Replace('&', '&amp;').Replace('<', '&lt;').Replace('>', '&gt;')
            }
        }
    )
    return [pscustomobject]@{
        ComponentName = $ComponentName
        ArchivedCount = $archivedCount
        SummaryText = $summaryText
        DetailLines = $detailLines
        ActionText = 'перевірити, чи зміна цих файлів легітимна.'
    }
}

function Send-BRAVOBazaAutoArchiveNotification {
    # Окреме WARNING-сповіщення про авто-архівування: єдина реалізація для
    # Archive і Health. Повідомляє той запуск, який архівував, бо запис
    # одразу прибирається зі стану і пізніший Health бачить уже COMPLETE.
    # Не кидає винятків і нічого не журналює: рядок і рівень обирає викликач
    # (WARNING у журналі змінює код завершення 0 на 10).
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][object]$ArchiveEvent,
        [switch]$NoSlack,
        [string]$NotificationMode,
        [string]$Provider,
        [string]$ProviderDisplayName,
        [hashtable]$RoutingTable,
        [hashtable]$CredentialTargets,
        [int]$TimeoutSeconds = 30,
        [string]$InstitutionName,
        [string]$InstitutionCode,
        [string]$Version,
        [string]$BuildId,
        [string]$LogPath
    )

    $componentName = [string]$ArchiveEvent.ComponentName
    $result = [pscustomobject]@{ Sent = $false; Failed = $false; Message = '' }
    if ($NoSlack -or $NotificationMode -eq 'none') {
        $result.Message = "Сповіщення про авто-архівування $componentName вимкнено параметрами запуску або конфігурацією"
        return $result
    }
    try {
        $message = New-BRAVOOperatorNotificationMessage `
            -Severity 'WARNING' `
            -Operation "$componentName — ЗМІНЕНО ВЖЕ ПЕРЕДАНІ ФАЙЛИ: $($ArchiveEvent.ArchivedCount)" `
            -ActionText $ArchiveEvent.ActionText `
            -InstitutionName $InstitutionName `
            -InstitutionCode $InstitutionCode `
            -HostInformation (Get-HostInformation) `
            -ResultLines (@($ArchiveEvent.SummaryText) + @($ArchiveEvent.DetailLines)) `
            -Timestamp (Get-Date) `
            -ProductName 'BRAVO Archive' `
            -Version $Version `
            -BuildId $(if ([string]::IsNullOrWhiteSpace($BuildId)) { 'невідома' } else { $BuildId }) `
            -LogPath $LogPath `
            -LogLabel 'Журнал'
        $delivery = Send-BRAVONotification `
            -Severity 'WARNING' `
            -Message $message `
            -Provider $Provider `
            -NotificationMode $NotificationMode `
            -RoutingTable $RoutingTable `
            -CredentialTargets $CredentialTargets `
            -TimeoutSeconds $TimeoutSeconds `
            -PassThru
        $result.Sent = [bool]$delivery.Sent
        $result.Message = if ($result.Sent) {
            "Сповіщення про авто-архівування $componentName відправлено у $ProviderDisplayName"
        } else {
            "Сповіщення про авто-архівування $componentName не відправлено: $($delivery.Reason)"
        }
    } catch {
        $result.Failed = $true
        $result.Message = "Не вдалося відправити сповіщення про авто-архівування ${componentName}: $(Protect-BRAVOLogSecret -Text $_.Exception.Message)"
    }
    return $result
}

function Get-BRAVOBazaFastHealthResult {
    # Оцінює здоров'я ВИКЛЮЧНО з уже обчисленого SyncResult — жодного
    # нового SFTP-порівняння (ТЗ п.2, "SYNC -> VERIFY -> HEALTH RESULT").
    #
    # Явне розрізнення (ТЗ п.18):
    #   A. NORMAL NEW DATA (NewAfterCutoff)  -> INFO, не alert;
    #   B. SYNC FAILED (Status != COMPLETE зі своєю причиною) -> ALERT,
    #      "синхронізація не завершена", не "N файлів відсутні";
    #   C. CURRENT CYCLE INCOMPLETE (Failed>0
    #      або PendingWithinCutoff>0)          -> ALERT з деталями what/why.
    #
    # P1-2 (deep review): SUCCESS WHITELIST, не blacklist. Раніше нове/
    # незнайоме значення Status (напр. INCOMPLETE з Failed=0 і
    # PendingWithinCutoff=0 — саме такий стан лишає провал
    # Save-BRAVOBazaState ПІСЛЯ вже успішних uploads) не перехоплювалось
    # ЖОДНИМ if і мовчки провалювалось у фінальну "OK"-гілку. Тепер ЛИШЕ
    # Status=COMPLETE (і без IncompatibleFiles) проходить до звичайної
    # Healthy-оцінки; SKIPPED_CONCURRENT має власну (freshness-aware)
    # гілку; УСЕ інше, включно з будь-яким незнайомим значенням, —
    # Healthy=false. Unknown status fails visible, не fail open.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][object]$SyncResult,
        # SKIPPED_CONCURRENT hardening: "інший процес синхронізує зараз"
        # НЕ є доказом, що хмарна копія актуальна, якщо останній
        # ПІДТВЕРДЖЕНИЙ успішний цикл був давно (або взагалі не було
        # жодного). Той самий порядок величини, що вже усталений в цьому
        # комплекті для "наскільки стара копія — ще нормально"
        # (backupMonitoring.SFTP.RemoteBackupMaxAgeHours = 24 типово).
        [double]$ConcurrentStalenessThresholdHours = 24
    )

    if ($SyncResult.Status -eq 'STATE_INVALID') {
        return [pscustomobject]@{
            Level = 'CRITICAL'; Healthy = $false
            Message = "$($SyncResult.Component): стан синхронізації пошкоджено — потрібна повна реконсиляція. $($SyncResult.Error)"
            Info = @()
        }
    }
    if ($SyncResult.Status -eq 'STATE_NOT_INITIALIZED') {
        return [pscustomobject]@{
            Level = 'CRITICAL'; Healthy = $false
            Message = "$($SyncResult.Component) — incremental стан не ініціалізовано. Спершу виконайте bootstrap через BRAVO_ARCHIV/BAZA. $($SyncResult.Error)"
            Info = @()
        }
    }
    if ($SyncResult.Status -eq 'RECONCILIATION_REQUIRED') {
        # P1-2 (round 6): незавершений trust-перехід Full Audit — старим
        # Verified-записам довіряти не можна, доки Archive не заверше
        # реконсиляцію успішним збереженням стану. Fail closed, не warning.
        return [pscustomobject]@{
            Level = 'CRITICAL'; Healthy = $false
            Message = "$($SyncResult.Component) — потрібна повторна Full Audit реконсиляція (незавершений trust-перехід попереднього аудиту). $($SyncResult.Error)"
            Info = @()
        }
    }
    if ($SyncResult.Status -eq 'ERROR') {
        return [pscustomobject]@{
            Level = 'CRITICAL'; Healthy = $false
            Message = "$($SyncResult.Component) — синхронізація не завершена: $($SyncResult.Error)"
            Info = @()
        }
    }
    if ($SyncResult.Status -eq 'SKIPPED_CONCURRENT') {
        # Інший процес (напр. Archive) якраз синхронізує той самий
        # компонент (Enter-BRAVOBazaSyncLock, Classification=Busy, ТЗ
        # п.17) — саме по собі НЕ проблема. Але "хтось зараз працює" і
        # "хмара актуальна" — РІЗНІ твердження: якщо останній підтверджений
        # успішний цикл або відсутній, або застарів, "пропущено цим
        # циклом" не повинно тихо читатися як "усе гаразд".
        $lastSuccessfulSyncUtcRaw = [string]$SyncResult.LastSuccessfulSyncUtc
        $isFresh = $false
        if (-not [string]::IsNullOrWhiteSpace($lastSuccessfulSyncUtcRaw)) {
            try {
                $lastSuccessfulSyncUtc = [DateTime]::Parse(
                    $lastSuccessfulSyncUtcRaw,
                    [System.Globalization.CultureInfo]::InvariantCulture,
                    [System.Globalization.DateTimeStyles]::RoundtripKind)
                $ageHours = ((Get-Date).ToUniversalTime() - $lastSuccessfulSyncUtc).TotalHours
                $isFresh = ($ageHours -ge 0 -and $ageHours -le $ConcurrentStalenessThresholdHours)
            } catch {
                $isFresh = $false
            }
        }
        if ($isFresh) {
            return [pscustomobject]@{
                Level = 'INFO'; Healthy = $true
                Message = "$($SyncResult.Component) — синхронізацію виконує інший процес одночасно; пропущено цим циклом, останній підтверджений успішний цикл: $lastSuccessfulSyncUtcRaw ($($SyncResult.Error))"
                Info = @()
            }
        }
        # Навмисно НЕ використовується фраза "хмарна копія актуальна" (навіть
        # у запереченні) — рядкове сканування логів/дашбордів за цією
        # фразою не повинно випадково зачепити застережний WARNING як
        # "усе гаразд" (ТЗ: "Do not produce the normal 'хмарна копія
        # актуальна' message for SKIPPED_CONCURRENT").
        return [pscustomobject]@{
            Level = 'WARNING'; Healthy = $false
            Message = (
                "$($SyncResult.Component) — синхронізацію виконує інший процес одночасно, і " +
                $(if ([string]::IsNullOrWhiteSpace($lastSuccessfulSyncUtcRaw)) {
                    "жодного підтвердженого успішного циклу ще не було"
                } else {
                    "останній підтверджений успішний цикл застарів ($lastSuccessfulSyncUtcRaw)"
                }) +
                " — стан хмарної копії цим циклом НЕ підтверджено ($($SyncResult.Error))"
            )
            Info = @()
        }
    }
    # P2 (round 3): якщо в одному циклі співіснують кілька категорій
    # (мутації, remote-конфлікти, несумісні імена) — одна лишається
    # основним Status/Message, але решта НЕ мають зникати до наступного
    # прогону: кожна гілка нижче додає ІНШІ непорожні категорії в Info.
    $mutationSummary = if (@($SyncResult.MutationViolations).Count -gt 0) {
        $names = ($SyncResult.MutationViolations | Select-Object -First 5 | ForEach-Object { $_.RelativePath }) -join ', '
        "append-only мутації: $(@($SyncResult.MutationViolations).Count) файл(ів) ($names)"
    } else { $null }
    $conflictSummary = if (@($SyncResult.RemoteConflicts).Count -gt 0) {
        $names = ($SyncResult.RemoteConflicts | Select-Object -First 5 | ForEach-Object { "$($_.RelativePath) (local $($_.LocalSize) байт, remote $($_.RemoteSize) байт)" }) -join '; '
        "remote-конфлікти розміру: $(@($SyncResult.RemoteConflicts).Count) файл(ів) — $names"
    } else { $null }
    $incompatibleSummary = if (@($SyncResult.IncompatibleFiles).Count -gt 0) {
        $names = ($SyncResult.IncompatibleFiles | Select-Object -First 5 | ForEach-Object { "$($_.RelativePath) ($($_.Reason))" }) -join '; '
        "несумісні з SFTP імена: $(@($SyncResult.IncompatibleFiles).Count) файл(ів) — $names"
    } else { $null }
    $auditDriftSummary = if (@($SyncResult.AuditDriftFiles).Count -gt 0) {
        $names = ($SyncResult.AuditDriftFiles | Select-Object -First 5 | ForEach-Object {
            if ($_.LocalMissing) { "$($_.RelativePath) [$($_.Action)] (локальне джерело відсутнє)" }
            else { "$($_.RelativePath) [$($_.Action)] (local $($_.LocalSize) байт, remote $($_.RemoteSize) байт)" }
        }) -join '; '
        "нерозв'язані audit-drift шляхи: $(@($SyncResult.AuditDriftFiles).Count) файл(ів) — $names"
    } else { $null }

    # #293: MUTATION_AUTO_ARCHIVED — INFO лише коли того самого циклу немає
    # audit-drift/remote-конфлікту/несумісних імен; інакше вони йдуть далі по
    # драбині як CRITICAL (авто-архівування — у Info через $mutationSummary).
    if ($SyncResult.Status -eq 'MUTATION_AUTO_ARCHIVED' -and
        @($SyncResult.AuditDriftFiles).Count -eq 0 -and @($SyncResult.RemoteConflicts).Count -eq 0 -and @($SyncResult.IncompatibleFiles).Count -eq 0) {
        # Опційне поріг-based авто-архівування (AutoArchiveMutationThreshold
        # > 0, default вимкнено) — НЕ CRITICAL, НЕ "ПОТРІБНА ДІЯ": стара
        # remote-версія перейменована (нічого не втрачено), нову заллє
        # наступний цикл. Healthy=true — видимість без блокування.
        $names = ($SyncResult.MutationViolations | Select-Object -First 5 | ForEach-Object { $_.RelativePath }) -join ', '
        return [pscustomobject]@{
            Level = 'INFO'; Healthy = $true
            Message = "$($SyncResult.Component) — автоматично архівовано $($SyncResult.MutationViolations.Count) append-only мутацій (напр.: $names): старі версії збережено на SFTP (*.replaced_*), нові заллє наступний цикл — перевірте за потреби"
            Info = @(@($auditDriftSummary, $conflictSummary, $incompatibleSummary) | Where-Object { $null -ne $_ })
        }
    }
    if ($SyncResult.Status -eq 'MUTATION_VIOLATION') {
        $names = ($SyncResult.MutationViolations | Select-Object -First 5 | ForEach-Object { $_.RelativePath }) -join ', '
        return [pscustomobject]@{
            Level = 'CRITICAL'; Healthy = $false
            Message = "$($SyncResult.Component) — виявлено append-only invariant violation ($($SyncResult.MutationViolations.Count) файл(ів), напр.: $names) — передачу заблоковано, потрібне ручне рішення"
            Info = @(@($auditDriftSummary, $conflictSummary, $incompatibleSummary) | Where-Object { $null -ne $_ })
        }
    }
    if (@($SyncResult.AuditDriftFiles).Count -gt 0) {
        # P1 (round 4): поточний Full Audit позначив кандидата pending, а
        # його remote-шлях зайнятий — вердикт audit не можна мовчки
        # скасувати збігом розміру; точний шлях, audit Action і обидва
        # розміри у повідомленні.
        return [pscustomobject]@{
            Level = 'CRITICAL'; Healthy = $false
            Message = (
                "$($SyncResult.Component) — $(@($SyncResult.AuditDriftFiles).Count) шлях(ів) з нерозв'язаним Full Audit drift-вердиктом: " +
                (($SyncResult.AuditDriftFiles | Select-Object -First 5 | ForEach-Object {
                    if ($_.LocalMissing) { "$($_.RelativePath) [$($_.Action)] (локальне джерело відсутнє, блокер не розв'язано)" }
                    else { "$($_.RelativePath) [$($_.Action)] (local $($_.LocalSize) байт, remote $($_.RemoteSize) байт)" }
                }) -join '; ') +
                " — перезапис заборонено, потрібне ручне рішення оператора"
            )
            Info = @(@($mutationSummary, $conflictSummary, $incompatibleSummary) | Where-Object { $null -ne $_ })
        }
    }
    if (@($SyncResult.RemoteConflicts).Count -gt 0) {
        # P1 (round 3): remote-шлях кандидата зайнятий файлом іншого
        # розміру — перезапис заборонено; точний шлях і обидва розміри в
        # повідомленні, щоб оператор бачив, ЩО саме конфліктує.
        return [pscustomobject]@{
            Level = 'CRITICAL'; Healthy = $false
            Message = (
                "$($SyncResult.Component) — $(@($SyncResult.RemoteConflicts).Count) кандидат(ів) конфліктують з уже наявними remote-файлами: " +
                (($SyncResult.RemoteConflicts | Select-Object -First 5 | ForEach-Object { "$($_.RelativePath) (local $($_.LocalSize) байт, remote $($_.RemoteSize) байт)" }) -join '; ') +
                " — перезапис заборонено append-only контрактом, потрібне ручне рішення оператора"
            )
            Info = @(@($mutationSummary, $auditDriftSummary, $incompatibleSummary) | Where-Object { $null -ne $_ })
        }
    }
    if ($SyncResult.Failed -gt 0 -or $SyncResult.PendingWithinCutoff -gt 0) {
        $failedNames = ($SyncResult.FailedFiles | Select-Object -First 5 | ForEach-Object { $_.RelativePath }) -join ', '
        return [pscustomobject]@{
            Level = 'CRITICAL'; Healthy = $false
            Message = (
                "$($SyncResult.Component) — синхронізація не завершена. Cycle: $($SyncResult.CycleId). " +
                "Виявлено: $($SyncResult.DiscoveredWithinCutoff) • Передано: $($SyncResult.Uploaded) • " +
                "Не передано: $($SyncResult.Failed)$(if ($failedNames) { " ($failedNames)" })"
            )
            Info = @(@($mutationSummary, $auditDriftSummary, $conflictSummary, $incompatibleSummary) | Where-Object { $null -ne $_ })
        }
    }
    if (@($SyncResult.IncompatibleFiles).Count -gt 0) {
        $sortedIncompatiblePaths = [string[]]@($SyncResult.IncompatibleFiles | ForEach-Object { [string]$_.RelativePath })
        [Array]::Sort($sortedIncompatiblePaths, [StringComparer]::Ordinal)
        $incompatibleNames = ($SyncResult.IncompatibleFiles | Select-Object -First 5 | ForEach-Object { "$($_.RelativePath) ($($_.Reason))" }) -join '; '
        $incompatibleStateSaveError = if ($null -ne $SyncResult.PSObject.Properties['StateSaveError']) { [string]$SyncResult.StateSaveError } else { '' }
        $namesAreOnlyProblem = -not $incompatibleStateSaveError -and @($SyncResult.MutationViolations).Count -eq 0
        return [pscustomobject]@{
            Level = 'CRITICAL'; Healthy = $false
            Message = (
                "$($SyncResult.Component) — $(@($SyncResult.IncompatibleFiles).Count) файл(ів) не передано через несумісність імені з SFTP " +
                "(потребує ручного скорочення локального імені): $incompatibleNames" +
                $(if ($incompatibleStateSaveError) { "; $incompatibleStateSaveError" })
            )
            Info = @(@($mutationSummary, $auditDriftSummary, $conflictSummary) | Where-Object { $null -ne $_ })
            # Непорожньо, лише коли імена — єдина проблема. Повний відсортований
            # перелік (не перші п'ять) потрібен Health, щоб нагадувати про
            # незмінний раз на добу.
            IncompatibleNamesOnly = $(if ($namesAreOnlyProblem) { $sortedIncompatiblePaths -join "`n" } else { $null })
        }
    }

    if ($SyncResult.Status -ne 'COMPLETE') {
        # Дійшли сюди з Failed=0, PendingWithinCutoff=0, IncompatibleFiles
        # порожній, АЛЕ Status все одно НЕ COMPLETE — типовий приклад: усі
        # upload УСПІШНІ, але сам Save-BRAVOBazaState провалився
        # (Invoke-BRAVOBazaSynchronization понижує такий цикл до
        # INCOMPLETE саме для цього випадку). "Failed=0" тут НЕ означає
        # "усе гаразд": стан не підтверджено збереженим. Будь-який інший/
        # незнайомий Status так само НЕ проходить мовчки — Healthy=true
        # можливий ЛИШЕ для явного COMPLETE.
        $statusDetail = if ([string]::IsNullOrWhiteSpace([string]$SyncResult.Error)) {
            "Status=$($SyncResult.Status)"
        } else {
            "Status=$($SyncResult.Status): $($SyncResult.Error)"
        }
        return [pscustomobject]@{
            Level = 'CRITICAL'; Healthy = $false
            Message = "$($SyncResult.Component) — синхронізація не в стані COMPLETE, хмарна копія НЕ підтверджена актуальною. $statusDetail"
            Info = @()
        }
    }

    $infoParts = New-Object System.Collections.Generic.List[string]
    if ($SyncResult.NewAfterCutoff -gt 0) {
        [void]$infoParts.Add("нові після cutoff: $($SyncResult.NewAfterCutoff) файл(ів) — будуть передані наступним циклом")
    }
    # P2 (deep review): успішний sync-цикл (Status=COMPLETE) не повинен
    # мовчки звітувати "усе повністю перевірено", коли periodic Full Audit
    # чи checkpoint-публікація цього ж циклу насправді провалились —
    # дані УСЕ ОДНО в хмарі (сам upload успішний), тому це WARNING
    # (Healthy лишається true), а НЕ CRITICAL, але воно МАЄ бути видимим.
    $level = 'OK'
    if ($SyncResult.FullAuditAttempted -and -not $SyncResult.FullAuditSucceeded) {
        $level = 'WARNING'
        [void]$infoParts.Add("періодичний Full Audit цього циклу не вдався: $($SyncResult.FullAuditError)")
    }
    if ($SyncResult.CheckpointAttempted -and -not $SyncResult.CheckpointPublished) {
        $level = 'WARNING'
        [void]$infoParts.Add("публікація remote checkpoint цього циклу не вдалася: $($SyncResult.CheckpointError)")
    }
    return [pscustomobject]@{
        Level = $level; Healthy = $true
        Message = "$($SyncResult.Component) — хмарна копія актуальна. Cycle: $($SyncResult.CycleId). Передано: $($SyncResult.Uploaded) файл(ів) • $($SyncResult.UploadedBytes) байт. Помилок: 0."
        Info = $infoParts.ToArray()
    }
}

# =====================================================================
# SESSION ORCHESTRATION (WinSCP.Session lifecycle навколо один cycle)
# =====================================================================
# Спільна точка входу для Archive і Health — ONE synchronization, ONE
# SyncResult (ТЗ п.9): обидва викликають ЦЮ функцію, а не власну копію
# session-open/close коду. -FullAuditProvider приймається ЗЗОВНІ (не
# дублює Get-BAZASFTPComparison, яка вже є в BRAVO.Archive.Runtime.ps1 —
# ТЗ п.25) — викликач сам будує scriptblock навколо своєї вже наявної
# реалізації порівняння.

function Get-BRAVOBazaMutationReport {
    # Read-only звіт про append-only мутації для оператора
    # (BRAVO_BAZA_RECONCILE -ListOnly): знімок + стан -> перелік Verified-
    # файлів, чий локальний size/mtime змінився після успішної передачі.
    # Жодного SFTP I/O і жодних побічних ефектів — безпечно викликати
    # будь-коли (state читається без lock, як усі read-only споживачі).
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Component,
        [Parameter(Mandatory = $true)][string]$LocalDirectory,
        [Parameter(Mandatory = $true)][string]$StateRoot
    )

    $statePath = Get-BRAVOBazaStatePath -StateRoot $StateRoot -Component $Component
    $stateRead = Read-BRAVOBazaState -Path $statePath
    if (-not $stateRead.Exists) {
        return [pscustomobject]@{ Success = $false; Error = "стан $Component ще не ініціалізовано ($statePath) — мутації неможливі без Verified-записів"; Mutations = @() }
    }
    if ($stateRead.Corrupt) {
        return [pscustomobject]@{ Success = $false; Error = "стан $Component непридатний: $($stateRead.Reason) — спершу реконсиляція через BRAVO_ARCHIV"; Mutations = @() }
    }
    $snapshot = Get-BRAVOBazaLocalSnapshot -LocalDirectory $LocalDirectory
    if (-not $snapshot.Success) {
        return [pscustomobject]@{ Success = $false; Error = $snapshot.Error; Mutations = @() }
    }
    $plan = Get-BRAVOBazaSyncPlan -Snapshot $snapshot -State $stateRead.State -MutationPolicy 'Fail'
    $mutationReport = @($plan.MutationViolations | ForEach-Object {
        $stateEntry = $stateRead.State.Files[$_.RelativePath]
        [pscustomobject]@{
            RelativePath = $_.RelativePath
            PreviousSize = $_.PreviousSize
            PreviousLastWriteTimeUtc = $_.PreviousLastWriteTimeUtc
            UploadedUtc = [string]$stateEntry.UploadedUtc
            CurrentSize = $_.CurrentSize
            CurrentLastWriteTimeUtc = $_.CurrentLastWriteTimeUtc
        }
    })
    return [pscustomobject]@{ Success = $true; Error = $null; Mutations = $mutationReport }
}

function Invoke-BRAVOBazaMutationAcceptanceCore {
    # Лок-вільне ядро "прийняти мутацію" — СПІЛЬНЕ для двох викликачів:
    #   1) Invoke-BRAVOBazaMutationReconciliation (операторський -Accept):
    #      сам акврайрить sync-lock, читає state з диска, викликає це
    #      ядро, і сам зберігає state одним Save-BRAVOBazaState.
    #   2) Invoke-BRAVOBazaSynchronization (порогове авто-архівування):
    #      уже виконується під lock'ом виклику
    #      Invoke-BRAVOBazaComponentSyncSession і вже тримає в пам'яті
    #      $state цього циклу — повторний Enter-BRAVOBazaSyncLock тут
    #      призвів би до самоблокування (той самий lock-файл у тому ж
    #      процесі). Ядро НЕ чіпає lock/read/save — лише мутує переданий
    #      $State.Files IN-PLACE і повертає результат; збереження — на
    #      відповідальності викликача (в обох випадках уже є єдина
    #      атомарна точка Save-BRAVOBazaState).
    # Семантика rename-not-delete і fail-closed на першій помилці —
    # незмінна: одна канонічна реалізація, без дублювання policy
    # (docs/engineering/architecture.md, "Single implementation policy").
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$State,
        [Parameter(Mandatory = $true)][string]$RemoteRootPath,
        [Parameter(Mandatory = $true)]$Session,
        [Parameter(Mandatory = $true)][hashtable]$MutationPathLookup,
        [Parameter(Mandatory = $true)][string[]]$AcceptRelativePaths
    )

    $result = [pscustomobject]@{
        Accepted = @()
        RenamedRemote = @()
        RemoteAbsent = @()
        StateRemoved = @()
        Failures = @()
        StateChanged = $false
    }

    $renameSuffix = '.replaced_' + (Get-Date).ToString('yyyyMMdd_HHmmss')
    foreach ($acceptPath in $AcceptRelativePaths) {
        # Захист від помилкового -Accept довільного шляху: працюємо
        # ЛИШЕ з фактичними мутаціями поточного плану.
        if (-not $MutationPathLookup.ContainsKey($acceptPath)) {
            $result.Failures += [pscustomobject]@{ RelativePath = $acceptPath; Stage = 'Validate'; Error = 'шлях не є поточною мутацією (можливо, вже розв''язаний або хибне ім''я)' }
            break
        }
        $remoteFullPath = ($RemoteRootPath.TrimEnd('/') + '/' + $acceptPath.Replace('\', '/'))
        try {
            if ($Session.FileExists($remoteFullPath)) {
                # Джерело MoveFile — маска WinSCP (#366).
                $Session.MoveFile((ConvertTo-BRAVOWinSCPFileMask -Path $remoteFullPath), $remoteFullPath + $renameSuffix)
                $result.RenamedRemote += [pscustomobject]@{ RelativePath = $acceptPath; RemotePath = $remoteFullPath; RenamedTo = $remoteFullPath + $renameSuffix }
            } else {
                # Remote відсутній (нетиповий стан: state вірив, файлу
                # немає) — rename не потрібен, шлях і так вільний.
                $result.RemoteAbsent += $acceptPath
            }
        } catch {
            $result.Failures += [pscustomobject]@{ RelativePath = $acceptPath; Stage = 'RemoteRename'; Error = $_.Exception.Message }
            break
        }
        $State.Files.Remove($acceptPath)
        $result.StateChanged = $true
        $result.StateRemoved += $acceptPath
        $result.Accepted += $acceptPath
    }
    return $result
}

function Invoke-BRAVOBazaMutationReconciliation {
    # Свідоме операторське розв'язання мутацій (BRAVO_BAZA_RECONCILE
    # -Accept): для КОЖНОГО прийнятого шляху, який СПРАВДІ є в поточних
    # MutationViolations:
    #   1) стара remote-версія (якщо існує) перейменовується в
    #      <ім'я>.replaced_<yyyyMMdd_HHmmss> — НІКОЛИ не видаляється
    #      (історію додатково тримають снапшоти сховища);
    #   2) запис прибирається зі state (наступний плановий цикл побачить
    #      файл як нового кандидата і заллє нову версію на вільний шлях).
    # Fail-closed: state-ключ видаляється ЛИШЕ після успішного кроку 1;
    # перша помилка зупиняє обробку решти шляхів; state зберігається одним
    # атомарним Save-BRAVOBazaState наприкінці (лише якщо є що зберігати).
    # Жодного PutFiles/RemoveFiles тут немає за конструкцією — інструмент
    # не заливає і не видаляє, тільки звільняє шлях і довіру.
    # Виконується під компонентним sync-lock — не перетинається з
    # Archive/Health-синхронізацією. Сама rename/state-мутація винесена в
    # спільне лок-вільне ядро Invoke-BRAVOBazaMutationAcceptanceCore (той
    # самий код обслуговує і автоматичне порогове архівування всередині
    # Invoke-BRAVOBazaSynchronization) — тут лишається lock+read+save.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Component,
        [Parameter(Mandatory = $true)][string]$LocalDirectory,
        [Parameter(Mandatory = $true)][string]$StateRoot,
        [Parameter(Mandatory = $true)][string]$RemoteRootPath,
        [Parameter(Mandatory = $true)]$Session,
        [Parameter(Mandatory = $true)][string[]]$AcceptRelativePaths
    )

    $result = [pscustomobject]@{
        Success = $false
        Component = $Component
        Accepted = @()
        RenamedRemote = @()
        RemoteAbsent = @()
        StateRemoved = @()
        Failures = @()
        Error = $null
    }

    $syncLock = Enter-BRAVOBazaSyncLock -StateRoot $StateRoot -Component $Component
    if (-not $syncLock.Success) {
        $result.Error = if ($syncLock.Classification -eq 'Busy') {
            "інший процес зараз синхронізує ${Component}: $($syncLock.Error) — повторіть після завершення циклу"
        } else {
            "не вдалося отримати sync-lock ${Component}: $($syncLock.Error)"
        }
        return $result
    }
    try {
        $statePath = Get-BRAVOBazaStatePath -StateRoot $StateRoot -Component $Component
        $stateRead = Read-BRAVOBazaState -Path $statePath
        if (-not $stateRead.Exists -or $stateRead.Corrupt) {
            $result.Error = if ($stateRead.Corrupt) { "стан непридатний: $($stateRead.Reason)" } else { "стан не ініціалізовано: $statePath" }
            return $result
        }
        $state = $stateRead.State
        $snapshot = Get-BRAVOBazaLocalSnapshot -LocalDirectory $LocalDirectory
        if (-not $snapshot.Success) {
            $result.Error = $snapshot.Error
            return $result
        }
        $plan = Get-BRAVOBazaSyncPlan -Snapshot $snapshot -State $state -MutationPolicy 'Fail'
        $mutationPaths = @{}
        foreach ($mutation in @($plan.MutationViolations)) { $mutationPaths[$mutation.RelativePath] = $true }

        $coreResult = Invoke-BRAVOBazaMutationAcceptanceCore `
            -State $state `
            -RemoteRootPath $RemoteRootPath `
            -Session $Session `
            -MutationPathLookup $mutationPaths `
            -AcceptRelativePaths $AcceptRelativePaths
        $result.Accepted = $coreResult.Accepted
        $result.RenamedRemote = $coreResult.RenamedRemote
        $result.RemoteAbsent = $coreResult.RemoteAbsent
        $result.StateRemoved = $coreResult.StateRemoved
        $result.Failures = $coreResult.Failures

        if ($coreResult.StateChanged) {
            try {
                Save-BRAVOBazaState -Path $statePath -State $state
            } catch {
                # Remote уже перейменовано, а state зберегти не вдалося:
                # наступний цикл побачить ті самі мутації, але remote-шлях
                # вільний -> після повторного reconcile (validate пройде,
                # rename пропуститься як RemoteAbsent) стан зійдеться.
                $result.Error = "remote-кроки виконано, але state не збережено: $($_.Exception.Message) — повторіть reconcile для тих самих шляхів"
                return $result
            }
        }
        $result.Success = ($result.Failures.Count -eq 0 -and $null -eq $result.Error)
        return $result
    } finally {
        if ($null -ne $syncLock.Stream) {
            try { $syncLock.Stream.Dispose() } catch {
                # Lock-файл звільниться із завершенням процесу; результат
                # reconcile уже обчислено — збій Dispose не критичний.
            }
        }
    }
}

function Invoke-BRAVOBazaComponentSyncSession {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Component,
        [Parameter(Mandatory = $true)][string]$LocalDirectory,
        [Parameter(Mandatory = $true)][string]$RemoteRootPath,
        [Parameter(Mandatory = $true)][string]$RepositorySFTPUrl,
        [Parameter(Mandatory = $true)][string]$HostKey,
        [Parameter(Mandatory = $true)][string]$WinSCPAssemblyPath,
        [Parameter(Mandatory = $true)][string]$WinSCPExecutablePath,
        [Parameter(Mandatory = $true)][string]$StateRoot,
        [int]$ConnectionTimeoutSeconds = 30,
        [int]$OperationTimeoutSeconds = 1800,
        # F-CROSSCHECK-02: fail-closed на межі — див. ValidateSet у
        # Get-BRAVOBazaSyncPlan.
        [ValidateSet('Fail')]
        [string]$MutationPolicy = 'Fail',
        [int]$AutoArchiveMutationThreshold = 0,
        [switch]$BootstrapIfNeeded,
        [scriptblock]$FullAuditProvider,
        [double]$FullAuditEveryDays = 0,
        [switch]$ForceFullAudit,
        [switch]$WriteCheckpoint,
        # #561: виключення компонента (Synchronization.Exclusions.*), передаються
        # у знімок/план Invoke-BRAVOBazaSynchronization. Порожньо — без змін.
        [AllowEmptyCollection()][string[]]$Exclusions = @()
    )

    $cycleId = New-BRAVOBazaCycleId
    $startedUtc = (Get-Date).ToUniversalTime()
    $Exclusions = @(@($Exclusions) | Where-Object { -not [string]::IsNullOrEmpty([string]$_) })
    # Fail closed ДО lock і WinSCP-сесії: невалідний шаблон не доходить ні до
    # знімка, ні до жодного виклику WinSCP.
    $sessionExclusionProblem = Get-BRAVOBazaExclusionProblem -Exclusions $Exclusions
    if ($null -ne $sessionExclusionProblem) {
        $result = New-BRAVOBazaSyncResult -Component $Component -CycleId $cycleId -StartedUtc $startedUtc -CutoffUtc $startedUtc
        $result.Status = 'ERROR'
        $result.Error = "$Component — $sessionExclusionProblem; синхронізацію зупинено"
        $result.CompletedUtc = (Get-Date).ToUniversalTime()
        return $result
    }

    # Machine-wide серіалізація ЦЬОГО компонента (ТЗ п.17) — аквайриться ДО
    # відкриття WinSCP-сесії, щоб не платити за зайве з'єднання, коли інший
    # процес (напр. Archive, поки standalone Health запущено вручну без
    # -SkipIfBackupTaskRunning) вже синхронізує той самий компонент.
    #
    # P1-3 (deep review): лише Classification=Busy (genuine sharing
    # violation — інший процес ЗАРАЗ тримає lock) стає SKIPPED_CONCURRENT.
    # Classification=Error (ACL, недоступний каталог стану, зіпсований
    # шлях) — це ERROR: інфраструктурна помилка НІКОЛИ не маскується під
    # "просто інший процес синхронізує".
    $syncLock = Enter-BRAVOBazaSyncLock -StateRoot $StateRoot -Component $Component
    if (-not $syncLock.Success) {
        $result = New-BRAVOBazaSyncResult -Component $Component -CycleId $cycleId -StartedUtc $startedUtc -CutoffUtc $startedUtc
        if ($syncLock.Classification -eq 'Busy') {
            $result.Status = 'SKIPPED_CONCURRENT'
            $result.Error = "інший процес зараз синхронізує $Component ($($syncLock.Path)): $($syncLock.Error)"
            # SKIPPED_CONCURRENT hardening: сам факт "зайнято" не є доказом,
            # що хмарна копія актуальна — читаємо LastSuccessfulSyncUtc
            # (read-only, без lock — читання persisted state не потребує
            # ексклюзивного доступу) для health-time freshness-рішення
            # (Get-BRAVOBazaFastHealthResult).
            try {
                $concurrentStateRead = Read-BRAVOBazaState -Path (Get-BRAVOBazaStatePath -StateRoot $StateRoot -Component $Component)
                if ($concurrentStateRead.Exists -and -not $concurrentStateRead.Corrupt) {
                    $result.LastSuccessfulSyncUtc = $concurrentStateRead.State.LastSuccessfulSyncUtc
                }
            } catch {
                # Читання стану під час SKIPPED_CONCURRENT — best-effort
                # діагностика; провал не повинен перетворювати "зайнято" на
                # щось інше.
            }
        } else {
            $result.Status = 'ERROR'
            $result.Error = "не вдалося отримати lock синхронізації для ${Component}: $($syncLock.Error)"
        }
        $result.CompletedUtc = (Get-Date).ToUniversalTime()
        return $result
    }

    $session = $null
    try {
        # #480: невалідний/accept-any host key -> throw ДО Add-Type і створення WinSCP-сесії (catch -> ERROR).
        $validatedHostKey = ConvertTo-BRAVOSshHostKeyFingerprint -Value $HostKey
        # Guard (acceptance HOST-11, 2026-08-13): .NET-асемблі потрібен
        # САМЕ winscp.exe. Якщо сюди передати WinSCP.com (консольний
        # CLI-стаб), Session.Open запускає ІНТЕРАКТИВНУ консоль — у вікні
        # оператора з'являється голий промпт "winscp>", а сесія висне з
        # CPU~0 до таймауту. Fail fast із точною причиною замість зависання.
        if ([IO.Path]::GetFileName($WinSCPExecutablePath) -match '(?i)^winscp\.com$') {
            throw "WinSCPExecutablePath вказує на WinSCP.com ($WinSCPExecutablePath) — .NET-асемблі WinSCP потрібен winscp.exe; з .com-стабом сесія зависає на інтерактивному промпті winscp>. Використайте Get-BRAVOWinSCPDotNetComponents для резолвінгу пари dll+exe."
        }
        if ($null -eq ('WinSCP.Session' -as [type])) {
            Add-Type -Path $WinSCPAssemblyPath -ErrorAction Stop
        }
        $sessionOptions = New-Object WinSCP.SessionOptions
        $sessionOptions.ParseUrl($RepositorySFTPUrl)
        $sessionOptions.SshHostKeyFingerprint = $validatedHostKey
        $sessionOptions.Timeout = [timespan]::FromSeconds([math]::Max(1, $ConnectionTimeoutSeconds))

        $session = New-Object WinSCP.Session
        $session.ExecutablePath = $WinSCPExecutablePath
        $session.Timeout = [timespan]::FromSeconds([math]::Max(1, $OperationTimeoutSeconds))
        $session.Open($sessionOptions)

        $syncResult = Invoke-BRAVOBazaSynchronization `
            -Component $Component `
            -LocalDirectory $LocalDirectory `
            -RemoteRootPath $RemoteRootPath `
            -Session $session `
            -StateRoot $StateRoot `
            -MutationPolicy $MutationPolicy `
            -AutoArchiveMutationThreshold $AutoArchiveMutationThreshold `
            -BootstrapIfNeeded:$BootstrapIfNeeded `
            -FullAuditProvider $FullAuditProvider `
            -FullAuditEveryDays $FullAuditEveryDays `
            -ForceFullAudit:$ForceFullAudit `
            -Exclusions $Exclusions

        if ($WriteCheckpoint -and (Test-BRAVOBazaSyncStatusSuccess -Status $syncResult.Status)) {
            # P2 (deep review): результат публікації більше НЕ відкидається
            # — Health бачить, чи checkpoint дійсно опублікувався.
            # #398 (P3): той самий канонічний success-gate, що й у самій
            # Write-BRAVOBazaRemoteCheckpoint (COMPLETE/MUTATION_AUTO_ARCHIVED)
            # — цей зовнішній виклик лише узгоджує умову виклику з тим, що
            # функція однаково перевіряє всередині; дублюючої гілки це не
            # створює (внутрішня перевірка лишається defense-in-depth).
            $checkpointOutcome = Write-BRAVOBazaRemoteCheckpoint -Session $session -RemoteRootPath $RemoteRootPath -SyncResult $syncResult
            $syncResult.CheckpointAttempted = $checkpointOutcome.Attempted
            $syncResult.CheckpointPublished = $checkpointOutcome.Published
            $syncResult.CheckpointError = $checkpointOutcome.Error
        }
        return $syncResult
    } catch {
        $result = New-BRAVOBazaSyncResult -Component $Component -CycleId $cycleId -StartedUtc $startedUtc -CutoffUtc $startedUtc
        $result.Status = 'ERROR'
        $result.Error = "не вдалося відкрити SFTP-сесію або виконати синхронізацію ${Component}: $($_.Exception.Message)"
        $result.CompletedUtc = (Get-Date).ToUniversalTime()
        return $result
    } finally {
        if ($null -ne $session) {
            try { $session.Dispose() } catch {
                # Сесія й так закривається (успішно чи ні) — синхронізація вже
                # завершена, результат обчислено; помилка Dispose тут не
                # впливає на нього і логувати нема що діяти.
            }
        }
        if ($null -ne $syncLock.Stream) {
            try { $syncLock.Stream.Dispose() } catch {
                # Те саме: файловий handle звільниться при завершенні процесу
                # навіть якщо Dispose кине виняток — не критично для результату.
            }
        }
    }
}

Export-ModuleMember -Function @(
    'Get-BRAVOBazaStateDirectory',
    'Get-BRAVOBazaStatePath',
    'Enter-BRAVOBazaSyncLock',
    'New-BRAVOBazaEmptyState',
    'Read-BRAVOBazaState',
    'Save-BRAVOBazaState',
    'Test-BRAVOBazaAuditRulesOutdated',
    'New-BRAVOBazaCycleId',
    'Get-BRAVOBazaLocalSnapshot',
    'Compare-BRAVOBazaLocalSnapshotToLiveTree',
    'Get-BRAVOBazaSyncPlan',
    'Test-BRAVOBazaRemoteNameCompatibility',
    'Test-BRAVOBazaRemoteDirectoryExists',
    'New-BRAVOBazaRemoteDirectoryRecursive',
    'Remove-BRAVOBazaStaleRemotePartial',
    'Invoke-BRAVOBazaFileUpload',
    'New-BRAVOBazaSyncResult',
    'ConvertTo-BRAVOBazaFullAuditResult',
    'Invoke-BRAVOBazaSynchronization',
    'Get-BRAVOBazaRemoteCheckpointName',
    'Write-BRAVOBazaRemoteCheckpoint',
    'Update-BRAVOBazaSyncResultNewAfterCutoff',
    'Test-BRAVOBazaSyncResultFresh',
    'Test-BRAVOBazaSyncStatusSuccess',
    'Get-BRAVOBazaSyncResultDetail',
    'Get-BRAVOBazaAutoArchiveEvent',
    'Send-BRAVOBazaAutoArchiveNotification',
    'Get-BRAVOBazaFastHealthResult',
    'Invoke-BRAVOBazaComponentSyncSession',
    'Get-BRAVOBazaMutationReport',
    'Invoke-BRAVOBazaMutationReconciliation'
)
