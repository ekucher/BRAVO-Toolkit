#requires -Version 3.0

Set-StrictMode -Version 2.0

function Resolve-BRAVOReleaseChannelFromGit {
    # Визначає release channel із поточної гілки напряму з файлової
    # системи (.git/HEAD), без виклику git.exe — його може не бути на
    # production-сервері.
    #
    # AUD-016 (аудит): певний час ця функція БУЛА джерелом каналу, бо
    # ручна синхронізація VERSION.json між гілками двічі підвела на
    # fast-forward merge. RELEASE_POLICY.md (розділи 5.3, 5.4) повернув
    # джерело істини в пакет: розгорнутий комплект узагалі не має .git,
    # і канал тоді нізвідки взяти. Причину AUD-016 усунуто інакше —
    # гілки більше ніколи не містять однакової версії (розділ 4), тому
    # fast-forward між ними неможливий, а узгодженість гілки, версії та
    # каналу тепер механічно охороняє ci\Test-BRAVOReleasePolicy.ps1.
    #
    # Тут результат лишається як безкоштовна перехресна перевірка: поки
    # .git поруч, розбіжність із VERSION.json видно (ReleaseChannelMatchesGit).
    #
    # -GitHeadContent дозволяє self-test підставити синтетичний вміст
    # .git/HEAD замість реального файлу (той самий injectable-патерн, що
    # вже використовує BRAVO.Discovery).
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ConfigRoot,
        [string]$GitHeadContent
    )

    # Непереданий [string]-параметр PowerShell дефолтить у "" (не $null),
    # тому "чи викликач передав -GitHeadContent" перевіряємо через
    # PSBoundParameters, а не через порівняння з $null — інакше self-test
    # не зміг би підставити явний порожній вміст (detached HEAD без
    # ref-рядка), і водночас звичайний виклик без параметра завжди
    # "знаходив" би порожній рядок замість читання реального .git/HEAD.
    if (-not $PSBoundParameters.ContainsKey('GitHeadContent')) {
        $gitHeadPath = Join-Path $ConfigRoot '.git\HEAD'
        if (-not (Test-Path -LiteralPath $gitHeadPath -PathType Leaf)) {
            return $null
        }
        try {
            $GitHeadContent = (Get-Content -LiteralPath $gitHeadPath -Raw -ErrorAction Stop).Trim()
        } catch {
            return $null
        }
    }

    if ([string]::IsNullOrWhiteSpace($GitHeadContent)) {
        return $null
    }
    if ($GitHeadContent -notmatch '^ref:\s*refs/heads/(?<Branch>.+)$') {
        # detached HEAD (checkout конкретного коміту/тегу) — неоднозначно,
        # який channel мався на увазі; не перевизначаємо.
        return $null
    }
    $branchName = $Matches.Branch.Trim()

    switch -Regex ($branchName) {
        '^(master|main)$' { return 'stable' }
        '^developer$' { return 'development' }
        default { return $null }
    }
}

function Get-BravoVersionMetadata {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$ConfigRoot
    )

    $versionPath = Join-Path $ConfigRoot 'VERSION.json'

    if (-not (Test-Path -LiteralPath $versionPath -PathType Leaf)) {
        return [pscustomobject]@{
            Product = 'BRAVO Archive'
            PackageVersion = $null
            ConfigSchemaVersion = 1
            StateSchemaVersion = 1
            UpdaterVersion = $null
            ReleaseDate = $null
            ReleaseChannel = 'legacy'
            ReleaseChannelSource = 'legacy'
            GitBranchReleaseChannel = $null
            ReleaseChannelMatchesGit = $null
            BuildId = $null
            SourceCommit = $null
            VersionFilePath = $versionPath
            VersionFilePresent = $false
        }
    }

    try {
        $rawVersion = Get-Content -LiteralPath $versionPath -Raw -Encoding UTF8 -ErrorAction Stop
        $versionData = $rawVersion | ConvertFrom-Json -ErrorAction Stop
    }
    catch {
        throw "Не вдалося прочитати VERSION.json: $($_.Exception.Message)"
    }

    foreach ($requiredProperty in @('product', 'packageVersion', 'configSchemaVersion', 'stateSchemaVersion', 'updaterVersion', 'releaseDate')) {
        if ($null -eq $versionData.PSObject.Properties[$requiredProperty]) {
            throw "VERSION.json не містить обов'язкової властивості '$requiredProperty'."
        }
    }

    if ([string]::IsNullOrWhiteSpace([string]$versionData.packageVersion)) {
        throw 'VERSION.json містить порожню версію пакета.'
    }
    $parsedReleaseDate = [datetime]::MinValue
    if (-not ([datetime]::TryParseExact(
                [string]$versionData.releaseDate,
                'yyyy-MM-dd',
                [Globalization.CultureInfo]::InvariantCulture,
                [Globalization.DateTimeStyles]::None,
                [ref]$parsedReleaseDate
            ))) {
        throw 'VERSION.json містить некоректну releaseDate; очікується формат YYYY-MM-DD.'
    }

    # buildId — свідомо не обов'язковий: старіші VERSION.json (до цієї
    # версії) його не містять, і requiredProperty-перевірка вище не мала б
    # ламатися при оновленні поверх них.
    $buildId = if ($null -ne $versionData.PSObject.Properties['buildId']) {
        [string]$versionData.buildId
    } else {
        $null
    }

    # sourceCommit (аудит P4) — повний git-hash коміту, з якого зібрано
    # комплект. buildId (короткий hash) не дає однозначної відповіді на
    # питання "який саме код зараз на цьому сервері": короткі hash можуть
    # збігатися, і їх неможливо надійно знайти в історії. Поле необов'язкове
    # з тієї ж причини, що й buildId — сумісність зі старішими VERSION.json.
    $sourceCommit = if ($null -ne $versionData.PSObject.Properties['sourceCommit']) {
        [string]$versionData.sourceCommit
    } else {
        $null
    }

    # RELEASE_POLICY.md, розділи 5.3-5.4: канал релізу зберігається в
    # самому пакеті. Пакет на сервері приходить ZIP-ом, копіюванням,
    # SFTP або SMB — .git там немає, і виведений із гілки канал у
    # production просто недоступний. .git, коли він поруч, лишається
    # перехресною перевіркою: розбіжність видно в ReleaseChannelMatchesGit
    # (у CI її ловить ci\Test-BRAVOReleasePolicy.ps1).
    $staticReleaseChannel = [string]$versionData.releaseChannel
    $gitDetectedReleaseChannel = Resolve-BRAVOReleaseChannelFromGit -ConfigRoot $ConfigRoot
    $effectiveReleaseChannel = $staticReleaseChannel
    $releaseChannelSource = 'VERSION.json'
    $releaseChannelMatchesGit = if ([string]::IsNullOrWhiteSpace($gitDetectedReleaseChannel)) {
        # Гілки немає (розгорнутий пакет, detached HEAD, feature/*) —
        # порівнювати нема з чим; це не "не збігається".
        $null
    } elseif ($gitDetectedReleaseChannel -eq 'stable') {
        $staticReleaseChannel -eq 'stable'
    } else {
        # developer несе і 'development' (dev.N), і 'prerelease' (rc.N).
        $staticReleaseChannel -in @('development', 'prerelease')
    }

    return [pscustomobject]@{
        Product = [string]$versionData.product
        PackageVersion = [string]$versionData.packageVersion
        ConfigSchemaVersion = [int]$versionData.configSchemaVersion
        StateSchemaVersion = [int]$versionData.stateSchemaVersion
        UpdaterVersion = [string]$versionData.updaterVersion
        ReleaseDate = [string]$versionData.releaseDate
        ReleaseChannel = $effectiveReleaseChannel
        ReleaseChannelSource = $releaseChannelSource
        GitBranchReleaseChannel = $gitDetectedReleaseChannel
        ReleaseChannelMatchesGit = $releaseChannelMatchesGit
        BuildId = $buildId
        SourceCommit = $sourceCommit
        VersionFilePath = $versionPath
        VersionFilePresent = $true
    }
}

function Test-BravoLegacyConfiguration {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$ConfigPath,

        [Parameter(Mandatory = $true)]
        [string]$ConfigRoot
    )

    if (-not (Test-Path -LiteralPath $ConfigPath -PathType Leaf)) {
        throw "Не знайдено файл конфігурації: $ConfigPath"
    }

    $extension = [System.IO.Path]::GetExtension($ConfigPath)
    if (-not [string]::Equals($extension, '.config', [System.StringComparison]::OrdinalIgnoreCase)) {
        throw "Непідтримуваний формат конфігурації: $extension"
    }

    if (-not (Test-Path -LiteralPath $ConfigRoot -PathType Container)) {
        throw "Не знайдено каталог конфігурації: $ConfigRoot"
    }

    $rootPrefix = $ConfigRoot.TrimEnd(
        [System.IO.Path]::DirectorySeparatorChar,
        [System.IO.Path]::AltDirectorySeparatorChar
    ) + [System.IO.Path]::DirectorySeparatorChar

    if (-not $ConfigPath.StartsWith($rootPrefix, [System.StringComparison]::OrdinalIgnoreCase)) {
        throw "Файл конфігурації повинен знаходитися в каталозі конфігурації '$ConfigRoot': $ConfigPath"
    }
}

function Test-BravoDataRootValue {
    # Валідація значення production data root. Порожнє значення допустиме
    # для LIMSRoot і SystemLogRoot (== AUTO); для непорожнього — розкриття
    # %ENV%, зняття лапок і вимога абсолютного шляху.
    #
    # GetFullPath навмисно застосовується ЛИШЕ до вже абсолютного значення:
    # для відносного він добудував би шлях від поточного каталогу процесу, а
    # під заплановим завданням це C:\Windows\System32. Саме так «тихий
    # відносний шлях» перетворюється на кореневий каталог Windows — тому
    # відносне значення є помилкою конфігурації, а не приводом здогадуватись.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Name,
        [string]$Value,
        [switch]$AllowEmpty
    )

    if ([string]::IsNullOrWhiteSpace($Value)) {
        if ($AllowEmpty) {
            return
        }
        throw "pathSettings.$Name не задано. Залиште """" для AUTO-визначення або задайте явний абсолютний шлях."
    }

    $normalized = $Value.Trim()
    if ($normalized.Length -ge 2 -and $normalized.StartsWith('"') -and $normalized.EndsWith('"')) {
        $normalized = $normalized.Substring(1, $normalized.Length - 2).Trim()
    }
    $normalized = [Environment]::ExpandEnvironmentVariables($normalized)
    if ([string]::IsNullOrWhiteSpace($normalized)) {
        if ($AllowEmpty) {
            return
        }
        throw "pathSettings.$Name порожній після розкриття змінних середовища (вихідне значення: '$Value')."
    }
    if ($normalized -notmatch '^([A-Za-z]:[\\/]|\\\\[^\\/]+[\\/])') {
        throw "pathSettings.$Name повинен бути абсолютним шляхом ('C:\LIMS' або '\\server\share\...'), а не '$Value'."
    }
}

function Assert-BravoDataRootsAreIndependent {
    # CODE IS NOT DATA. RuntimeRoot — місце виконуваного комплекту; LIMSRoot,
    # SystemLogRoot і BackupRoot — місця даних, які НЕ виводяться з
    # розташування комплекту.
    #
    # Контракт значень (ТЗ RuntimeRoot/LIMSRoot §31-§32; ТЗ "1. LIMSRoot"):
    #   LIMSRoot      "" = AUTO через службу BRAVO; непорожнє = абсолютний шлях.
    #   SystemLogRoot "" = <EffectiveLIMSRoot>\ARCHIV\LOGS; непорожнє = абсолютний.
    #   BackupRoot    "" = <EffectiveLIMSRoot>\ARCHIV;      непорожнє = абсолютний.
    # Усі три "" — валідна all-AUTO configuration. Перевірка абсолютності
    # виконується лише для НЕпорожнього значення (звідси -AllowEmpty).
    # Ефективні значення (з урахуванням AUTO) обчислює сам BRAVO.config через
    # Resolve-BRAVOEffectiveLimsRoot / Resolve-BRAVOEffectiveSystemLogRoot /
    # Resolve-BRAVOEffectiveBackupRoot.
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][hashtable]$PathSettings)

    Test-BravoDataRootValue -Name 'LIMSRoot' -Value ([string]$PathSettings['LIMSRoot']) -AllowEmpty
    Test-BravoDataRootValue -Name 'SystemLogRoot' -Value ([string]$PathSettings['SystemLogRoot']) -AllowEmpty
    Test-BravoDataRootValue -Name 'BackupRoot' -Value ([string]$PathSettings['BackupRoot']) -AllowEmpty
}

function Read-BRAVOLocalConfigurationOverrides {
    # BRAVO.local.config (5.2.1) — локальні site-відмінності, що ПЕРЕЖИВАЮТЬ
    # оновлення комплекту: оператор більше не редагує BRAVO.config вручну на
    # нетипових інсталяціях. Файл лежить ПОРЯД з effective config і містить
    # data-only hashtable «dot-шлях -> значення», наприклад:
    #
    #     @{
    #         'pathSettings.BackupRoot' = 'E:\ARCHIV'
    #         'maintenanceSettings.Restore.BootRestoreMode' = 'HoldServices'
    #         'backupMonitoring.SFTP.BAZA.AutoArchiveMutationThreshold' = 50
    #         'sftpHostTemplate' = '{0}.example.com'
    #     }
    #
    # Формат навмисно data-only: локальний файл не є кодом і не може
    # виконувати дії — лише значення. Відсутній файл = штатний no-op.
    #
    # #154 (B1): файл більше НЕ виконується. Раніше було
    # [scriptblock]::Create -> CheckRestrictedLanguage(@(), @(), $false)
    # -> & $scriptBlock, тобто «перевірити обмеженою мовою, потім
    # виконати». Тепер — невиконуюче вилучення літералів з AST
    # (ConvertFrom-BRAVOConfigurationDataFileText). Порожні allow-списки
    # обмеженої мови відхиляли команди/функції/змінні, але сам блок
    # ВИКЛИКАВСЯ, а обмежена мова все ще приймає деякі форми виразів —
    # і такий вираз обчислювався. Тепер перелік дозволених вузлів наш,
    # явний і fail-closed.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ConfigDirectory,

        # Корінь комплекту для пошуку модуля парсера. Дефолт —
        # $PSScriptRoot САМОГО цього файлу: BRAVO_CONFIG_LOADER.ps1
        # завжди лежить у корені комплекту поряд з modules\, а викликач
        # (BRAVO.Configurator.Persistence) дот-сорсить цей loader і
        # викликає функцію БЕЗ RuntimeRoot — додавати йому обов'язковий
        # параметр означало б змінити публічний контракт заради
        # внутрішньої деталі реалізації.
        [string]$RuntimeRoot
    )

    $localOverridePath = Join-Path $ConfigDirectory 'BRAVO.local.config'
    if (-not (Test-Path -LiteralPath $localOverridePath -PathType Leaf)) {
        return [pscustomobject]@{
            Path = $localOverridePath
            Present = $false
            Overrides = @{}
            DeclaredSchemaVersion = $null
            EffectiveSchemaVersion = $null
            SchemaVersionWasDeclared = $false
        }
    }

    $effectiveRuntimeRoot = $RuntimeRoot
    if ([string]::IsNullOrWhiteSpace($effectiveRuntimeRoot)) { $effectiveRuntimeRoot = $PSScriptRoot }
    $dataFileModulePath = Join-Path $effectiveRuntimeRoot 'modules\BRAVO.Configuration\BRAVO.Configuration.DataFile.psd1'
    $versionModulePath = Join-Path $effectiveRuntimeRoot 'modules\BRAVO.Configuration\BRAVO.Configuration.Schema.psd1'
    # Без -Force і без раннього виходу по Get-Module: повторний
    # Import-Module вже завантаженого модуля НЕ перевиконує .psm1 (саме
    # перевиконання ламало б function-shadowing фікстури self-test — через
    # це -Force тут заборонений), але гарантує видимість експортованої
    # функції в ЦІЙ області. Ранній вихід по Get-Module такої гарантії не
    # дає: модуль може бути в таблиці модулів, а його команди —
    # імпортованими в область, якої вже немає.
    Import-Module -Name $dataFileModulePath -ErrorAction Stop
    Import-Module -Name $versionModulePath -ErrorAction Stop

    $localOverrideText = Get-Content -LiteralPath $localOverridePath -Raw -Encoding UTF8 -ErrorAction Stop
    try {
        $localOverrideData = ConvertFrom-BRAVOConfigurationDataFileText `
            -Text ([string]$localOverrideText) -SourceName $localOverridePath
    } catch {
        throw "BRAVO.local.config ('$localOverridePath') мусить бути data-only hashtable без виконуваного коду: $($_.Exception.Message)"
    }
    if ($localOverrideData -isnot [hashtable]) {
        throw "BRAVO.local.config ('$localOverridePath') мусить повертати hashtable «dot-шлях -> значення» (отримано: $(if ($null -eq $localOverrideData) { 'null' } else { $localOverrideData.GetType().Name }))."
    }
    foreach ($overrideKey in @($localOverrideData.Keys)) {
        if ([string]::IsNullOrWhiteSpace([string]$overrideKey)) {
            throw "BRAVO.local.config ('$localOverridePath'): порожній ключ неприпустимий."
        }
    }

    # #154 (B3): версійний диспетч. Маркер знімається ТУТ — у єдиного
    # канонічного читача site-файлу, — а не в кожного з його п'яти
    # споживачів: 'configSchemaVersion' є односегментним dot-шляхом,
    # тобто TOP-LEVEL ключем, і без зняття ConvertTo-BRAVONestedOverride
    # відхилив би його як невідомий (fail-closed). Версія береться з уже
    # вилучених ДАНИХ, тому ніколи не обчислюється виконанням файлу:
    # 'configSchemaVersion = 1 + 1' відхиляє ще AST-парсер як вираз.
    $localSchemaVersion = Resolve-BRAVOConfigurationSchemaVersion `
        -DataFileContent $localOverrideData -SourceName $localOverridePath

    return [pscustomobject]@{
        Path = $localOverridePath
        Present = $true
        Overrides = $localSchemaVersion.Overrides
        DeclaredSchemaVersion = $localSchemaVersion.DeclaredVersion
        EffectiveSchemaVersion = $localSchemaVersion.EffectiveVersion
        SchemaVersionWasDeclared = [bool]$localSchemaVersion.WasDeclared
    }
}

function Assert-BravoLoadedConfiguration {
    [CmdletBinding()]
    param(
        # Каталог комплекту — для синтезу дефолтних ScriptPath при
        # нормалізації legacy-конфігів (RestoreVerify нижче). Порожнє
        # значення легальне: тоді ScriptPath не синтезується.
        [string]$RuntimeRoot
    )

    $requiredGlobalVariables = @(
        'bravoSettings',
        'credentialSettings',
        'pathSettings',
        'maintenanceSettings',
        'componentSettings'
    )

    $missingVariables = New-Object System.Collections.Generic.List[string]

    foreach ($variableName in $requiredGlobalVariables) {
        $variable = Get-Variable -Name $variableName -Scope Global -ErrorAction SilentlyContinue
        if ($null -eq $variable -or $null -eq $variable.Value) {
            $missingVariables.Add($variableName)
        }
    }

    if ($missingVariables.Count -gt 0) {
        throw "BRAVO.config не створив обов'язкові глобальні змінні: $($missingVariables -join ', ')"
    }

    if (-not ($global:bravoSettings -is [hashtable])) {
        throw 'bravoSettings повинен бути хеш-таблицею.'
    }

    # NotificationRouting — необов'язковий підключ (старі config без нього
    # лишаються валідними; BRAVO.Notifications і backupMonitoring-проєкція
    # застосовують безпечний дефолт). Тут лише м'яке попередження, якщо
    # ключ присутній, але має неправильний тип — не throw, щоб не зробити
    # стару/помилкову конфігурацію фатальною через опційне налаштування.
    if ($global:bravoSettings.Contains('NotificationRouting') -and
        -not ($global:bravoSettings.NotificationRouting -is [hashtable])) {
        Write-Warning 'bravoSettings.NotificationRouting має бути хеш-таблицею — застосовується дефолтна маршрутизація (SUCCESS=general, WARNING/ERROR/CRITICAL=alerts).'
    }

    # Restore.BootRestoreMode (5.2.0) замінив Restore.RunMissedOnStartup:
    # семантика boot-recovery змінилась (реставрація ПОЗА вікном з
    # утриманням служб), тому стара назва навмисно не мапиться мовчки —
    # оператор має свідомо обрати профіль сервера.
    if ($global:maintenanceSettings -is [hashtable] -and
        $global:maintenanceSettings.Restore -is [hashtable]) {
        $restoreSettingsForValidation = $global:maintenanceSettings.Restore
        if ($restoreSettingsForValidation.Contains('RunMissedOnStartup')) {
            Write-Warning 'maintenanceSettings.Restore.RunMissedOnStartup застарів і ігнорується — задайте Restore.BootRestoreMode = "None" (24/7-сервер) або "HoldServices" (сервер робочого часу: реставрація при старті з утриманням служб).'
        }
        $bootRestoreModeValue = if ($restoreSettingsForValidation.Contains('BootRestoreMode')) {
            [string]$restoreSettingsForValidation.BootRestoreMode
        } else {
            ''
        }
        if (-not [string]::IsNullOrWhiteSpace($bootRestoreModeValue) -and
            $bootRestoreModeValue -notin @('None', 'HoldServices')) {
            Write-Warning "maintenanceSettings.Restore.BootRestoreMode = '$bootRestoreModeValue' не розпізнано — застосовується безпечний профіль 'None' (24/7: без boot-recovery; пропущену реставрацію підхоплює планове Maintenance)."
            $restoreSettingsForValidation.BootRestoreMode = 'None'
        }
        if (-not $restoreSettingsForValidation.Contains('BootRestoreMode')) {
            # Старий site-config (5.0/5.1) взагалі без нового ключа:
            # ефективна конфігурація МУСИТЬ гарантувати його наявність —
            # консумери (BRAVO_TASKS_INSTALL, Maintenance) читають
            # $maintenanceSettings.Restore.BootRestoreMode напряму й під
            # StrictMode падали на відсутньому ключі ("property cannot be
            # found"), всупереч обіцянці «застарілий ключ ігнорується»
            # (реальний випадок: HOST-11, site-config rc.4-ери). Дефолт —
            # безпечний 24/7-профіль 'None'.
            $restoreSettingsForValidation.BootRestoreMode = 'None'
        }
    }

    # Trace-модель 5.2.0 (добові Trace_YYYYMMDD.mdz): три нові ключі.
    # Старі site-config без них лишаються валідними — ефективна
    # конфігурація МУСИТЬ гарантувати наявність ключів (консумери читають
    # їх напряму і під StrictMode падали б на відсутньому ключі — той
    # самий клас, що інцидент BootRestoreMode вище).
    if ($global:maintenanceSettings -is [hashtable]) {
        if (-not $global:maintenanceSettings.Contains('Trace') -or
            -not ($global:maintenanceSettings.Trace -is [hashtable])) {
            $global:maintenanceSettings.Trace = @{}
        }
        $traceSettingsForValidation = $global:maintenanceSettings.Trace
        if (-not $traceSettingsForValidation.Contains('BISSourcePath')) {
            # Порожньо = AUTO: Maintenance резолвить TraceBIS.out від кореня
            # інсталяції bravo.exe (Resolve-BRAVOTraceBisSourcePath).
            $traceSettingsForValidation.BISSourcePath = ''
        }
        $bisSourcePathValue = [string]$traceSettingsForValidation.BISSourcePath
        if (-not [string]::IsNullOrWhiteSpace($bisSourcePathValue) -and
            -not [string]::Equals($bisSourcePathValue.Trim(), 'off', [System.StringComparison]::OrdinalIgnoreCase) -and
            -not [System.IO.Path]::IsPathRooted($bisSourcePathValue)) {
            throw "maintenanceSettings.Trace.BISSourcePath = '$bisSourcePathValue' має бути абсолютним шляхом до TraceBIS.out, порожнім рядком (AUTO: корінь інсталяції bravo.exe) або 'off' (вимкнути обробку BIS)."
        }

        if ($global:maintenanceSettings.Retention -is [hashtable]) {
            $retentionSettingsForValidation = $global:maintenanceSettings.Retention
            if (-not $retentionSettingsForValidation.Contains('CompressedLogDeletionEnabled')) {
                # Безпечний дефолт: стиснуті .mdz журналів НЕ видаляються
                # автоматично, доки оператор явно не ввімкне політику.
                $retentionSettingsForValidation.CompressedLogDeletionEnabled = $false
            } elseif (-not ($retentionSettingsForValidation.CompressedLogDeletionEnabled -is [bool])) {
                Write-Warning "maintenanceSettings.Retention.CompressedLogDeletionEnabled = '$($retentionSettingsForValidation.CompressedLogDeletionEnabled)' не є `$true/`$false — застосовується безпечне `$false (стиснуті .mdz не видаляються)."
                $retentionSettingsForValidation.CompressedLogDeletionEnabled = $false
            }
            if (-not $retentionSettingsForValidation.Contains('RawSourceGraceDays')) {
                # Безпечний дефолт: 0 = точна попередня поведінка (негайне
                # видалення джерела одразу після успішної архівації).
                $retentionSettingsForValidation.RawSourceGraceDays = 0
            } else {
                $rawSourceGraceDaysValue = 0
                if (-not [int]::TryParse([string]$retentionSettingsForValidation.RawSourceGraceDays, [ref]$rawSourceGraceDaysValue) -or
                    $rawSourceGraceDaysValue -lt 0) {
                    Write-Warning "maintenanceSettings.Retention.RawSourceGraceDays = '$($retentionSettingsForValidation.RawSourceGraceDays)' некоректне — застосовується безпечний дефолт 0 (негайне видалення після успішної архівації, поточна поведінка)."
                    $retentionSettingsForValidation.RawSourceGraceDays = 0
                } else {
                    $retentionSettingsForValidation.RawSourceGraceDays = $rawSourceGraceDaysValue
                }
            }
        }

        # #316: закриття клієнтів BIS перед реставрацією. WaitMinutes=0 —
        # закривати без очікування (валідний явний вибір оператора, не помилка).
        if (-not ($global:maintenanceSettings.Restore -is [hashtable]) -or
            -not $global:maintenanceSettings.Restore.Contains('ClientClose') -or
            -not ($global:maintenanceSettings.Restore.ClientClose -is [hashtable])) {
            if (-not ($global:maintenanceSettings.Restore -is [hashtable])) { $global:maintenanceSettings.Restore = @{} }
            $global:maintenanceSettings.Restore.ClientClose = @{}
        }
        $clientCloseSettingsForValidation = $global:maintenanceSettings.Restore.ClientClose

        if (-not $clientCloseSettingsForValidation.Contains('WaitMinutes')) {
            $clientCloseSettingsForValidation.WaitMinutes = 5
        } else {
            $clientCloseWaitMinutesValue = 0
            if (-not [int]::TryParse([string]$clientCloseSettingsForValidation.WaitMinutes, [ref]$clientCloseWaitMinutesValue) -or
                $clientCloseWaitMinutesValue -lt 0) {
                Write-Warning "maintenanceSettings.Restore.ClientClose.WaitMinutes = '$($clientCloseSettingsForValidation.WaitMinutes)' некоректне — застосовується безпечний дефолт 5 (хв.)."
                $clientCloseSettingsForValidation.WaitMinutes = 5
            } else {
                $clientCloseSettingsForValidation.WaitMinutes = $clientCloseWaitMinutesValue
            }
        }

        if (-not $clientCloseSettingsForValidation.Contains('ReminderMinutes')) {
            $clientCloseSettingsForValidation.ReminderMinutes = 1
        } else {
            $clientCloseReminderMinutesValue = 0
            if (-not [int]::TryParse([string]$clientCloseSettingsForValidation.ReminderMinutes, [ref]$clientCloseReminderMinutesValue) -or
                $clientCloseReminderMinutesValue -le 0) {
                Write-Warning "maintenanceSettings.Restore.ClientClose.ReminderMinutes = '$($clientCloseSettingsForValidation.ReminderMinutes)' некоректне — застосовується безпечний дефолт 1 (хв.)."
                $clientCloseSettingsForValidation.ReminderMinutes = 1
            } else {
                $clientCloseSettingsForValidation.ReminderMinutes = $clientCloseReminderMinutesValue
            }
        }

        if (-not $clientCloseSettingsForValidation.Contains('PollSeconds')) {
            $clientCloseSettingsForValidation.PollSeconds = 10
        } else {
            $clientClosePollSecondsValue = 0
            if (-not [int]::TryParse([string]$clientCloseSettingsForValidation.PollSeconds, [ref]$clientClosePollSecondsValue) -or
                $clientClosePollSecondsValue -le 0) {
                Write-Warning "maintenanceSettings.Restore.ClientClose.PollSeconds = '$($clientCloseSettingsForValidation.PollSeconds)' некоректне — застосовується безпечний дефолт 10 (сек.)."
                $clientCloseSettingsForValidation.PollSeconds = 10
            } else {
                $clientCloseSettingsForValidation.PollSeconds = $clientClosePollSecondsValue
            }
        }

        if (-not $clientCloseSettingsForValidation.Contains('ProcessNames')) {
            $clientCloseSettingsForValidation.ProcessNames = @('Bis')
        } else {
            $clientCloseProcessNamesValue = @(@($clientCloseSettingsForValidation.ProcessNames) | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) })
            if ($clientCloseProcessNamesValue.Count -eq 0) {
                Write-Warning "maintenanceSettings.Restore.ClientClose.ProcessNames порожній або некоректний — застосовується безпечний дефолт @('Bis')."
                $clientCloseSettingsForValidation.ProcessNames = @('Bis')
            } else {
                $clientCloseSettingsForValidation.ProcessNames = $clientCloseProcessNamesValue
            }
        }
    }

    if ($global:sftpDirectories -is [hashtable]) {
        if (-not $global:sftpDirectories.Contains('Trace') -or
            [string]::IsNullOrWhiteSpace([string]$global:sftpDirectories.Trace)) {
            $global:sftpDirectories.Trace = 'trace'
        }
        # Модель logs/: нові каталоги журнальних архівів. Legacy-конфіги без
        # цих ключів отримують канонічні дефолти (compat), Trace лишається
        # джерелом одноразової автоміграції.
        if (-not $global:sftpDirectories.Contains('TraceLogs') -or
            [string]::IsNullOrWhiteSpace([string]$global:sftpDirectories.TraceLogs)) {
            $global:sftpDirectories.TraceLogs = 'logs/trace'
        }
        if (-not $global:sftpDirectories.Contains('ExchangeApiLogs') -or
            [string]::IsNullOrWhiteSpace([string]$global:sftpDirectories.ExchangeApiLogs)) {
            $global:sftpDirectories.ExchangeApiLogs = 'logs/exchangapi'
        }
        # Каталоги власних операційних логів BRAVO (log-lifecycle P1):
        # legacy-конфіги без цих ключів отримують канонічні дефолти — самі
        # вивантаження при цьому лишаються вимкненими окремими opt-in
        # тумблерами componentSettings.SFTP.*UploadEnabled нижче.
        if (-not $global:sftpDirectories.Contains('MaintenanceLog') -or
            [string]::IsNullOrWhiteSpace([string]$global:sftpDirectories.MaintenanceLog)) {
            $global:sftpDirectories.MaintenanceLog = 'logs/maintenance'
        }
        if (-not $global:sftpDirectories.Contains('ArchivLog') -or
            [string]::IsNullOrWhiteSpace([string]$global:sftpDirectories.ArchivLog)) {
            $global:sftpDirectories.ArchivLog = 'logs/archiv'
        }
        # #364: той самий принцип — legacy-конфіги без цього ключа
        # отримують канонічний дефолт; саме вивантаження лишається
        # вимкненим окремим opt-in тумблером нижче.
        if (-not $global:sftpDirectories.Contains('RuntimeLogs') -or
            [string]::IsNullOrWhiteSpace([string]$global:sftpDirectories.RuntimeLogs)) {
            $global:sftpDirectories.RuntimeLogs = 'logs/runtime'
        }
    }

    # RestoreVerify (P1.1, 5.3.0): щотижневий restore drill. Старі
    # site-config без цих вузлів лишаються валідними — ефективна
    # конфігурація МУСИТЬ гарантувати наявність ключів (консумери
    # BRAVO_TASKS_INSTALL/DIAGNOSE, BRAVO_RESTORE_TEST і Health читають їх
    # напряму й під StrictMode падали б на відсутньому ключі — той самий
    # клас, що інцидент BootRestoreMode вище).
    $restoreVerifyScheduleDefaults = @{
        Enabled = $true
        TaskName = 'BRAVO_RESTORE_VERIFY'
        Description = 'Щотижнева перевірка відновлюваності резервних копій (restore drill)'
        WeeklyOn = 'Saturday'
        At = '04:00'
        ExecutionTimeLimitHours = 4
    }
    $schedulerSettingsVariable = Get-Variable -Name 'schedulerSettings' -Scope Global -ErrorAction SilentlyContinue
    if ($null -ne $schedulerSettingsVariable -and $global:schedulerSettings -is [hashtable]) {
        if (-not $global:schedulerSettings.Contains('RestoreVerify') -or
            -not ($global:schedulerSettings.RestoreVerify -is [hashtable])) {
            $global:schedulerSettings.RestoreVerify = @{}
        }
        $restoreVerifyScheduleForValidation = $global:schedulerSettings.RestoreVerify
        foreach ($defaultKey in $restoreVerifyScheduleDefaults.Keys) {
            if (-not $restoreVerifyScheduleForValidation.Contains($defaultKey)) {
                $restoreVerifyScheduleForValidation[$defaultKey] = $restoreVerifyScheduleDefaults[$defaultKey]
            }
        }
        if ((-not $restoreVerifyScheduleForValidation.Contains('ScriptPath') -or
            [string]::IsNullOrWhiteSpace([string]$restoreVerifyScheduleForValidation.ScriptPath)) -and
            -not [string]::IsNullOrWhiteSpace($RuntimeRoot)) {
            $restoreVerifyScheduleForValidation.ScriptPath = Join-Path $RuntimeRoot 'BRAVO_RESTORE_TEST.ps1'
        }
        $weeklyOnValue = [string]$restoreVerifyScheduleForValidation.WeeklyOn
        $validWeekDays = @('Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday')
        if ($weeklyOnValue -notin $validWeekDays) {
            # Fail-closed до безпечного дефолту з видимим попередженням:
            # невалідний день тижня не повинен мовчки вимкнути верифікацію.
            Write-Warning "schedulerSettings.RestoreVerify.WeeklyOn = '$weeklyOnValue' не розпізнано (очікується англійська назва дня тижня, напр. 'Saturday') — застосовується дефолт 'Saturday'."
            $restoreVerifyScheduleForValidation.WeeklyOn = 'Saturday'
        }

        # BackupCatchUp (boot-підхоплення пропущеної нічної копії, #322):
        # legacy site-config без вузла отримує його тут, щоб після
        # переінсталяції задач пропущена копія підхоплювалась на всьому
        # флоті. Похідний Enabled — те саме правило, що в Derivation:
        # лише коли Backup увімкнений, а Recovery (профіль робочого часу,
        # який сам підхоплює пропущений Backup) — ні.
        if (-not $global:schedulerSettings.Contains('BackupCatchUp') -or
            -not ($global:schedulerSettings.BackupCatchUp -is [hashtable])) {
            $catchUpBackupEnabled = $global:schedulerSettings.Contains('Backup') -and
                $global:schedulerSettings.Backup -is [hashtable] -and
                [bool]$global:schedulerSettings.Backup.Enabled
            $catchUpRecoveryEnabled = $global:schedulerSettings.Contains('Recovery') -and
                $global:schedulerSettings.Recovery -is [hashtable] -and
                $global:schedulerSettings.Recovery.Contains('Enabled') -and
                [bool]$global:schedulerSettings.Recovery.Enabled
            $global:schedulerSettings.BackupCatchUp = @{
                Enabled = ($catchUpBackupEnabled -and -not $catchUpRecoveryEnabled)
                TaskName = 'BRAVO_ARCHIV_CATCHUP'
                Description = 'Пропущена нічна архівація BRAVO після старту сервера'
                StartupDelayMinutes = 7
                ExecutionTimeLimitHours = 30
            }
            if (-not [string]::IsNullOrWhiteSpace($RuntimeRoot)) {
                $global:schedulerSettings.BackupCatchUp.ScriptPath = Join-Path $RuntimeRoot 'BRAVO_ARCHIV.ps1'
            }
        }

        # ServiceRecovery (відновлення впалих служб, #314 FR-4): legacy
        # site-config без вузла отримує його тут — після переінсталяції задач
        # BRAVO_SERVICE_RECOVERY з'являється на всьому флоті. Enabled — те
        # саме правило, що в Derivation: задача є, коли увімкнено Maintenance.
        if (-not $global:schedulerSettings.Contains('ServiceRecovery') -or
            -not ($global:schedulerSettings.ServiceRecovery -is [hashtable])) {
            $serviceRecoveryMaintenanceEnabled = $global:schedulerSettings.Contains('Maintenance') -and
                $global:schedulerSettings.Maintenance -is [hashtable] -and
                [bool]$global:schedulerSettings.Maintenance.Enabled
            $global:schedulerSettings.ServiceRecovery = @{
                Enabled = $serviceRecoveryMaintenanceEnabled
                TaskName = 'BRAVO_SERVICE_RECOVERY'
                Description = 'Автоматичне відновлення впалих служб BRAVO (BRAVO_MAINTENANCE.ps1 -RecoverServices)'
                ExecutionTimeLimitHours = 1
            }
            if (-not [string]::IsNullOrWhiteSpace($RuntimeRoot)) {
                $global:schedulerSettings.ServiceRecovery.ScriptPath = Join-Path $RuntimeRoot 'BRAVO_MAINTENANCE.ps1'
            }
        }
    }
    $restoreVerifyVariable = Get-Variable -Name 'restoreVerifySettings' -Scope Global -ErrorAction SilentlyContinue
    if ($null -eq $restoreVerifyVariable -or -not ($global:restoreVerifySettings -is [hashtable])) {
        $global:restoreVerifySettings = @{}
    }
    if (-not $global:restoreVerifySettings.Contains('MinimumFileCount')) {
        $global:restoreVerifySettings.MinimumFileCount = 1
    }
    if (-not $global:restoreVerifySettings.Contains('MaxVerificationAgeHours')) {
        $global:restoreVerifySettings.MaxVerificationAgeHours = 216
    }
    $maxVerificationAgeValue = 0
    if (-not [int]::TryParse([string]$global:restoreVerifySettings.MaxVerificationAgeHours, [ref]$maxVerificationAgeValue) -or
        $maxVerificationAgeValue -le 0) {
        Write-Warning "restoreVerifySettings.MaxVerificationAgeHours = '$($global:restoreVerifySettings.MaxVerificationAgeHours)' не є додатним цілим — застосовується дефолт 216 (9 діб)."
        $global:restoreVerifySettings.MaxVerificationAgeHours = 216
    }

    # Heartbeat в Operations: вузол будується тут, після всіх шарів
    # конфігурації, тож однаково для синтетичної й legacy-конфігурації.
    # Завдання увімкнене лише разом із operationsReportingSettings.Enabled
    # (той самий перелік істинних значень, що в BRAVO.Operations).
    if ($global:schedulerSettings -is [hashtable]) {
        if (-not $global:schedulerSettings.Contains('OperationsHeartbeat') -or
            -not ($global:schedulerSettings.OperationsHeartbeat -is [hashtable])) {
            $global:schedulerSettings.OperationsHeartbeat = @{}
        }
        $heartbeatSchedule = $global:schedulerSettings.OperationsHeartbeat
        $heartbeatReporting = Get-Variable -Name 'operationsReportingSettings' -Scope Global -ValueOnly -ErrorAction SilentlyContinue
        $heartbeatSchedule.Enabled = $heartbeatReporting -is [hashtable] -and
            $heartbeatReporting.Contains('Enabled') -and
            ([string]$heartbeatReporting.Enabled).Trim() -match '^(?i:true|1|yes|on)$'
        # Верхня межа 60 хв: дашборд вважає сервер офлайн після двох
        # пропущених 60-хвилинних інтервалів.
        $heartbeatMinutes = 30
        if ($heartbeatSchedule.Contains('RepeatEveryMinutes')) {
            $heartbeatParsed = 0
            if ([int]::TryParse([string]$heartbeatSchedule.RepeatEveryMinutes, [ref]$heartbeatParsed) -and
                $heartbeatParsed -ge 5 -and $heartbeatParsed -le 60) {
                $heartbeatMinutes = $heartbeatParsed
            } else {
                Write-Warning "schedulerSettings.OperationsHeartbeat.RepeatEveryMinutes = '$($heartbeatSchedule.RepeatEveryMinutes)' не є цілим числом у межах 5..60 — застосовується дефолт 30 хв."
            }
        }
        $heartbeatSchedule.RepeatEveryMinutes = $heartbeatMinutes
        $heartbeatSchedule.TaskName = 'BRAVO_OPERATIONS_HEARTBEAT'
        $heartbeatSchedule.Description = 'Періодичний heartbeat сервера в BSYSTEM Operations'
        $heartbeatSchedule.StartAt = '00:00'
        $heartbeatSchedule.ExecutionTimeLimitHours = 0.25
        if (-not [string]::IsNullOrWhiteSpace($RuntimeRoot)) {
            $heartbeatSchedule.ScriptPath = Join-Path $RuntimeRoot 'BRAVO_OPERATIONS_HEARTBEAT.ps1'
        }
    }

    # Звіт у BHub — так само. Він необов'язковий: конфігурація без bhubSettings
    # лишає його вимкненим і не заважає архівації.
    $bhubValue = Get-Variable -Name 'bhubSettings' -Scope Global -ValueOnly -ErrorAction SilentlyContinue
    if (-not ($bhubValue -is [hashtable])) { $global:bhubSettings = @{} }
    $global:bhubSettings.Enabled = ([string]$global:bhubSettings['Enabled']).Trim() -match '^(?i:true|1|yes|on)$'
    if ($global:schedulerSettings -is [hashtable]) {
        if (-not ($global:schedulerSettings['BHubReport'] -is [hashtable])) {
            $global:schedulerSettings.BHubReport = @{}
        }
        $bhubSchedule = $global:schedulerSettings.BHubReport
        $bhubSchedule.Enabled = $global:bhubSettings.Enabled
        $bhubHours = 4
        if ($bhubSchedule.Contains('RepeatEveryHours')) {
            $bhubParsed = 0
            if ([int]::TryParse([string]$bhubSchedule.RepeatEveryHours, [ref]$bhubParsed) -and
                $bhubParsed -ge 1 -and $bhubParsed -le 24) {
                $bhubHours = $bhubParsed
            } else {
                Write-Warning "schedulerSettings.BHubReport.RepeatEveryHours = '$($bhubSchedule.RepeatEveryHours)' не є цілим числом у межах 1..24 — застосовується дефолт 4 год."
            }
        }
        $bhubSchedule.RepeatEveryHours = $bhubHours
        $bhubSchedule.TaskName = 'BRAVO_BHUB_REPORT'
        $bhubSchedule.Description = 'Звіт у BHub про застосовані файли релізів'
        $bhubSchedule.StartAt = '01:10'
        $bhubSchedule.ExecutionTimeLimitHours = 1
        if (-not [string]::IsNullOrWhiteSpace($RuntimeRoot)) {
            $bhubSchedule.ScriptPath = Join-Path $RuntimeRoot 'BRAVO_BHUB_REPORT.ps1'
        }
    }

    if ($global:schedulerSettings -is [hashtable] -and
        $global:schedulerSettings.Contains('Health') -and
        $global:schedulerSettings.Health -is [hashtable]) {
        # 5.2.1: обмежене очікування звільнення архівації перед відкладенням
        # health-прогону. Legacy-конфіги без ключа отримують канонічний
        # дефолт комплекту (60 хв); явний 0 = негайне відкладення (стара
        # поведінка). Значення поза 0..90 хв — некоректне: ExecutionTimeLimit
        # задачі Health = 2 год, очікування мусить лишати запас на перевірку.
        $healthBusyWaitIsValid = $false
        if ($global:schedulerSettings.Health.Contains('BusyWaitMinutes')) {
            $healthBusyWaitParsed = 0
            if ([int]::TryParse([string]$global:schedulerSettings.Health.BusyWaitMinutes, [ref]$healthBusyWaitParsed) -and
                $healthBusyWaitParsed -ge 0 -and $healthBusyWaitParsed -le 90) {
                $global:schedulerSettings.Health.BusyWaitMinutes = $healthBusyWaitParsed
                $healthBusyWaitIsValid = $true
            } else {
                Write-Warning "schedulerSettings.Health.BusyWaitMinutes = '$($global:schedulerSettings.Health.BusyWaitMinutes)' не є цілим числом у межах 0..90 — застосовується канонічний дефолт 60 хв."
            }
        }
        if (-not $healthBusyWaitIsValid) {
            # Legacy-конфіг без ключа (мовчазний compat-дефолт) або
            # некоректне значення (Warning уже виписано вище).
            $global:schedulerSettings.Health.BusyWaitMinutes = 60
        }
    }

    if ($global:backupMonitoring -is [hashtable]) {
        # 5.2.1: вікно дедуплікації зелених success-звітів Health. Legacy-конфіги
        # без ключа отримують канонічний дефолт комплекту (1380 хв = 23 год:
        # максимум один зелений звіт на добу — post-backup після щоденної
        # архівації); явний 0 = дедуп вимкнено (стара поведінка). Верхня межа
        # 2880 хв (дві доби) — стеля для нестандартних розкладів бекапу.
        $successDedupIsValid = $false
        if ($global:backupMonitoring.Contains('SuccessDedupMinutes')) {
            $successDedupParsed = 0
            if ([int]::TryParse([string]$global:backupMonitoring.SuccessDedupMinutes, [ref]$successDedupParsed) -and
                $successDedupParsed -ge 0 -and $successDedupParsed -le 2880) {
                $global:backupMonitoring.SuccessDedupMinutes = $successDedupParsed
                $successDedupIsValid = $true
            } else {
                Write-Warning "backupMonitoring.SuccessDedupMinutes = '$($global:backupMonitoring.SuccessDedupMinutes)' не є цілим числом у межах 0..2880 — застосовується канонічний дефолт 1380 хв (23 год)."
            }
        }
        if (-not $successDedupIsValid) {
            $global:backupMonitoring.SuccessDedupMinutes = 1380
        }
        # Шлях state-файла дедупу: legacy-конфіг без ключа отримує файл поряд
        # з AlertStatePath (той самий State-каталог).
        if ((-not $global:backupMonitoring.Contains('SuccessNotificationStatePath') -or
                [string]::IsNullOrWhiteSpace([string]$global:backupMonitoring.SuccessNotificationStatePath)) -and
            $global:backupMonitoring.Contains('AlertStatePath') -and
            -not [string]::IsNullOrWhiteSpace([string]$global:backupMonitoring.AlertStatePath)) {
            $global:backupMonitoring.SuccessNotificationStatePath = Join-Path `
                (Split-Path -Path ([string]$global:backupMonitoring.AlertStatePath) -Parent) `
                'BRAVO_HEALTH_SUCCESS_NOTIFICATION_STATE.json'
        }
        # Шлях операційного lifecycle-стану Health (RecoveryPending): та сама
        # legacy-деривація від каталогу AlertStatePath.
        if ((-not $global:backupMonitoring.Contains('OperationalStatePath') -or
                [string]::IsNullOrWhiteSpace([string]$global:backupMonitoring.OperationalStatePath)) -and
            $global:backupMonitoring.Contains('AlertStatePath') -and
            -not [string]::IsNullOrWhiteSpace([string]$global:backupMonitoring.AlertStatePath)) {
            $global:backupMonitoring.OperationalStatePath = Join-Path `
                (Split-Path -Path ([string]$global:backupMonitoring.AlertStatePath) -Parent) `
                'BRAVO_HEALTH_OPERATIONAL_STATE.json'
        }
    }

    if (-not ($global:pathSettings -is [hashtable])) {
        throw 'pathSettings повинен бути хеш-таблицею.'
    }

    if (-not ($global:componentSettings -is [hashtable])) {
        throw 'componentSettings повинен бути хеш-таблицею.'
    }

    # Глобальні вимикачі зовнішніх сховищ (з 5.2.2): деплойнуті
    # BRAVO.config можуть передувати цій версії і не мати ключа Enabled —
    # консумери читають effective-значення напряму й під StrictMode падали
    # б на відсутньому ключі. Відсутній ключ = $true (поведінка 5.2.1).
    # Явне не-bool значення — канонічна помилка конфігурації, а не тихе
    # приведення: помилкове $true продовжило б мережеві операції, які
    # оператор намагався вимкнути, помилкове $false — тихо зупинило б
    # offsite-копії; безпечного напрямку коерції тут немає.
    foreach ($storageDestinationName in @('SFTP', 'SMB')) {
        if (-not $global:componentSettings.Contains($storageDestinationName)) { continue }
        $storageDestinationNode = $global:componentSettings[$storageDestinationName]
        if (-not ($storageDestinationNode -is [hashtable])) { continue }
        if (-not $storageDestinationNode.Contains('Enabled')) {
            $storageDestinationNode.Enabled = $true
        } elseif (-not ($storageDestinationNode.Enabled -is [bool])) {
            throw ("componentSettings.{0}.Enabled = '{1}' некоректне: головний вимикач сховища приймає лише `$true або `$false." -f `
                $storageDestinationName, [string]$storageDestinationNode.Enabled)
        }
    }

    # Opt-in вивантаження власних операційних логів (log-lifecycle P1):
    # legacy-конфіги без цих ключів = $false (точна попередня поведінка,
    # жодних нових мережевих операцій мовчки). На відміну від Enabled вище,
    # некоректне значення НЕ кидає, а деградує до безпечного $false з
    # попередженням: помилкове $false лише пропускає телеметричне
    # вивантаження логу, тоді як помилкове $true увімкнуло б нову вихідну
    # SFTP-поведінку, якої оператор не просив.
    if ($global:componentSettings.Contains('SFTP') -and
        ($global:componentSettings.SFTP -is [hashtable])) {
        foreach ($ownLogUploadToggleName in @('MaintenanceLogUploadEnabled', 'ArchiveLogUploadEnabled', 'RuntimeLogSyncEnabled')) {
            $sftpComponentNode = $global:componentSettings.SFTP
            if (-not $sftpComponentNode.Contains($ownLogUploadToggleName)) {
                $sftpComponentNode[$ownLogUploadToggleName] = $false
            } elseif (-not ($sftpComponentNode[$ownLogUploadToggleName] -is [bool])) {
                Write-Warning ("componentSettings.SFTP.{0} = '{1}' некоректне — застосовується безпечний дефолт `$false (вивантаження власного логу вимкнено)." -f `
                    $ownLogUploadToggleName, [string]$sftpComponentNode[$ownLogUploadToggleName])
                $sftpComponentNode[$ownLogUploadToggleName] = $false
            }
        }
    }

    # Канонічний продюсер $global:storageEffective — Config Loader (тут),
    # ПІСЛЯ нормалізації: новий BRAVO.config обчислює його й сам (він
    # потрібен деривації bazaSyncEffective всередині конфігу), але
    # деплойнутий конфіг 5.2.1 цього коду не має. Перерахунок idempotent —
    # однакові нормалізовані вхідні дані дають однаковий результат.
    if (Get-Command -Name 'Get-BRAVOEffectiveStorageConfiguration' -ErrorAction SilentlyContinue) {
        $global:storageEffective = Get-BRAVOEffectiveStorageConfiguration `
            -ComponentSettings $global:componentSettings
    }

    # Узгодження деривацій для деплойнутого BRAVO.config без підтримки
    # master-вимикача: старий конфіг обчислює bazaSyncEffective і
    # schedulerSettings.BAZASync.Enabled БЕЗ урахування SFTP.Enabled
    # (наприклад, коли оператор вимкнув SFTP через BRAVO.local.config).
    # Новий BRAVO.config робить це сам — тоді значення вже узгоджені й
    # цей блок нічого не змінює.
    if ($null -ne (Get-Variable -Name 'storageEffective' -Scope Global -ErrorAction SilentlyContinue) -and
        -not [bool]$global:storageEffective.SFTP.Enabled) {
        $bazaSyncEffectiveVariable = Get-Variable -Name 'bazaSyncEffective' -Scope Global -ErrorAction SilentlyContinue
        if ($null -ne $bazaSyncEffectiveVariable -and $null -ne $bazaSyncEffectiveVariable.Value) {
            $legacyBazaSyncEffective = $bazaSyncEffectiveVariable.Value
            foreach ($bazaSyncComponent in @($legacyBazaSyncEffective.Components)) {
                $bazaSyncComponent.SftpEnabled = $false
                $bazaSyncComponent.AnyEnabled = [bool]$bazaSyncComponent.LocalEnabled
            }
            $legacyBazaSyncEffective.ScheduledSftpSyncRequired = $false
            $legacyBazaSyncEffective.RequiredSftpDestinations = @()
        }
        $schedulerSettingsVariable = Get-Variable -Name 'schedulerSettings' -Scope Global -ErrorAction SilentlyContinue
        if ($null -ne $schedulerSettingsVariable -and
            $schedulerSettingsVariable.Value -is [hashtable] -and
            $schedulerSettingsVariable.Value.Contains('BAZASync') -and
            $schedulerSettingsVariable.Value.BAZASync -is [hashtable]) {
            $schedulerSettingsVariable.Value.BAZASync.Enabled = $false
        }
    }

    Assert-BravoDataRootsAreIndependent -PathSettings $global:pathSettings
}

function Test-BRAVOEffectiveSecurityInvariants {
    # P0 Configuration Foundation (PR C, Секція 5.4): ФІНАЛЬНА перевірка
    # ЕФЕКТИВНИХ (post-merge: DEFAULT + PRIMARY + LOCAL, УСІ джерела
    # одночасно) значень безпеки — після Complete-BRAVOConfigurationLoad,
    # ДО повернення керування бізнес-операціям (викликається з
    # Import-BravoConfiguration одразу після Assert-BravoLoadedConfiguration).
    #
    # BRAVO_RUNTIME_GUARD.ps1 (pre-trust, ДО Import-Module,
    # Test-BRAVORuntimeSecuritySettings) статично AST-сканує ЛИШЕ текст
    # BRAVO.config — навмисно не бачить BRAVO.local.config (інший формат,
    # інший момент застосування; сам guard це документує). До цієї
    # перевірки те саме послаблення (напр. 'backupConsistency.Mode' =
    # 'Direct'), записане через BRAVO.local.config замість BRAVO.config,
    # проходило б повз pre-trust guard непоміченим і ставало б ефективним
    # — ідентичний за наслідками, лише інший вектор. Ця функція перевіряє
    # РЕАЛЬНЕ post-merge значення (не текстовий літерал), тому ловить
    # послаблення ОДНАКОВО незалежно від того, чи прийшло воно з
    # BRAVO.config, BRAVO.local.config, чи з обох одночасно (Test 5.4 —
    # config-present-режим теж перевірено, не лише no-config).
    #
    # toolIntegritySettings.Mode НЕ raw-configurable (канонічна константа
    # з Resolve-BRAVOConfigurationDerivation, BRAVO.Configuration.Derivation
    # .psm1 — жодне джерело не може її перевизначити raw-шляхом): перевірка
    # тут — дешевий захисний canary на випадок майбутньої архітектурної
    # регресії (якщо колись знову стане raw-configurable), не активний
    # вектор атаки сьогодні.
    #
    # Той самий операторський контракт, що BRAVO_RUNTIME_GUARD.ps1: Mode
    # (Enforce/Warn через BRAVO_RUNTIME_INTEGRITY_MODE) і
    # BRAVO_ALLOW_WEAKENED_SECURITY=1 (свідоме тимчасове послаблення,
    # лишає слід у виводі) — Секція 5.5: НЕ окремий, розбіжний набір
    # перемикачів; ті самі значення ('VSS', 'Enforce'), що очікує
    # pre-trust guard.
    [CmdletBinding()]
    param()

    # Issue #216 (§9): цю функцію можуть викликати одразу після dot-source
    # BRAVO_CONFIG_LOADER.ps1, без попереднього Import-BravoConfiguration
    # (напр. точкові self-test-проби, що ізолюють саме цю перевірку) — тоді
    # BRAVO.Configuration ще не завантажений. Той самий idempotent-паттерн
    # Get-Module-перед-Import, що вже застосовує Import-BravoConfiguration
    # нижче в цьому файлі, тут — гарантія, що Test-BRAVOSecurityInvariant
    # ValueWeakened завжди доступна, без повторного дублювання її логіки.
    if (-not (Get-Command -Name 'Test-BRAVOSecurityInvariantValueWeakened' -ErrorAction SilentlyContinue)) {
        $configurationModulePathForInvariants = Join-Path $PSScriptRoot 'modules\BRAVO.Configuration\BRAVO.Configuration.psd1'
        Import-Module -Name $configurationModulePathForInvariants -ErrorAction Stop
    }

    $integrityMode = if ($env:BRAVO_RUNTIME_INTEGRITY_MODE -eq 'Warn') { 'Warn' } else { 'Enforce' }
    $allowWeakened = [System.Environment]::GetEnvironmentVariable('BRAVO_ALLOW_WEAKENED_SECURITY')

    $weakened = New-Object System.Collections.Generic.List[string]

    # Issue #216 (§9): bool-вердикт "чи це значення саме по собі послаблює
    # інваріант" делегується канонічному Test-BRAVOSecurityInvariantValueWeakened
    # (modules\BRAVO.Configuration) — той самий предикат, яким
    # deploy\Get-BRAVOConfigSiteDelta.ps1 позначає DENY-значення видимо ДО
    # активації. Повідомлення лишаються тут: лише ця функція знає точний
    # операторський контекст (пост-merge ефективна конфігурація).
    if ($global:backupConsistency -is [hashtable] -and
        $global:backupConsistency.Contains('Mode') -and
        (Test-BRAVOSecurityInvariantValueWeakened -Path 'backupConsistency.Mode' -Value $global:backupConsistency.Mode)) {
        [void]$weakened.Add(
            "backupConsistency.Mode = '$($global:backupConsistency.Mode)' замість 'VSS' " +
            "(архів читається з live-каталогу, файли належать різним моментам часу)")
    }

    if ($global:toolIntegritySettings -is [hashtable] -and
        $global:toolIntegritySettings.Contains('Mode') -and
        (Test-BRAVOSecurityInvariantValueWeakened -Path 'toolIntegritySettings.Mode' -Value $global:toolIntegritySettings.Mode)) {
        [void]$weakened.Add(
            "toolIntegritySettings.Mode = '$($global:toolIntegritySettings.Mode)' замість 'Enforce' " +
            "(підмінений 7za.exe/WinSCP більше не блокує запуск)")
    }

    # BRAVO-T001 (аудит 5.2.4, F001): toolIntegritySettings.ManifestPath —
    # так само НЕ raw-configurable (Resolve-BRAVOConfigurationDerivation
    # завжди виводить <RuntimeRoot>\Tools\TOOLS_MANIFEST.json), але Archive/
    # Health/Maintenance/DataRestore беруть шлях еталонного маніфесту саме з
    # цього ключа, а бінарники — з toolsPath. Перенаправлений маніфест тихо
    # легітимізує підмінений бінарник навіть у Enforce, тому — той самий
    # захисний canary, що Mode вище:
    #   * якір довіри — RuntimeRoot, а не toolsPath: якщо регресія
    #     перенаправить і toolsPath, і ManifestPath в один каталог, звірка
    #     лише з toolsPath нічого б не помітила. Тому toolsPath сам має
    #     дорівнювати <RuntimeRoot>\Tools (коли RuntimeRoot відомий; без
    #     нього — точкові проби без повного завантаження — якорем лишається
    #     toolsPath);
    #   * споживачі приймають будь-який IDictionary, тож і тут перевіряється
    #     IDictionary, а не лише [hashtable];
    #   * порівняння ordinal (з урахуванням регістру): на NTFS із
    #     per-directory case sensitivity 'tools_manifest.json' — інший файл,
    #     а споживачі відкривають саме ефективний рядок. Повні шляхи
    #     порівнюються без розв'язання посилань, тож псевдонім (UNC,
    #     junction-шлях) не дорівнює канонічному й блокується.
    $runtimeRootVariable = Get-Variable -Name 'runtimeRoot' -Scope Global -ErrorAction SilentlyContinue
    $toolsPathVariable = Get-Variable -Name 'toolsPath' -Scope Global -ErrorAction SilentlyContinue
    $trustedToolsPath = $null
    if ($null -ne $runtimeRootVariable -and -not [string]::IsNullOrWhiteSpace([string]$runtimeRootVariable.Value)) {
        $trustedToolsPath = [System.IO.Path]::GetFullPath((Join-Path ([string]$runtimeRootVariable.Value) 'Tools'))
        $effectiveToolsPath = if ($null -ne $toolsPathVariable) { [string]$toolsPathVariable.Value } else { '' }
        $effectiveToolsFullPath = $null
        if (-not [string]::IsNullOrWhiteSpace($effectiveToolsPath)) {
            try {
                $effectiveToolsFullPath = [System.IO.Path]::GetFullPath($effectiveToolsPath)
            } catch {
                $effectiveToolsFullPath = $null
            }
        }
        if ($null -eq $effectiveToolsFullPath -or
            -not [string]::Equals($effectiveToolsFullPath, $trustedToolsPath, [System.StringComparison]::Ordinal)) {
            [void]$weakened.Add(
                "toolsPath = '$effectiveToolsPath' замість '$trustedToolsPath' " +
                "(каталог інструментів перенаправлено з <RuntimeRoot>\Tools — перевірка цілісності втрачає якір довіри)")
        }
    } elseif ($null -ne $toolsPathVariable -and -not [string]::IsNullOrWhiteSpace([string]$toolsPathVariable.Value)) {
        $trustedToolsPath = [System.IO.Path]::GetFullPath([string]$toolsPathVariable.Value)
    }
    if ($null -ne $trustedToolsPath -and
        $global:toolIntegritySettings -is [System.Collections.IDictionary] -and
        $global:toolIntegritySettings.Contains('ManifestPath')) {
        $expectedToolManifestPath = Join-Path $trustedToolsPath 'TOOLS_MANIFEST.json'
        $effectiveToolManifestPath = [string]$global:toolIntegritySettings['ManifestPath']
        $effectiveToolManifestFullPath = $null
        if (-not [string]::IsNullOrWhiteSpace($effectiveToolManifestPath)) {
            try {
                $effectiveToolManifestFullPath = [System.IO.Path]::GetFullPath($effectiveToolManifestPath)
            } catch {
                $effectiveToolManifestFullPath = $null
            }
        }
        if ($null -eq $effectiveToolManifestFullPath -or
            -not [string]::Equals($effectiveToolManifestFullPath, $expectedToolManifestPath, [System.StringComparison]::Ordinal)) {
            [void]$weakened.Add(
                "toolIntegritySettings.ManifestPath = '$effectiveToolManifestPath' замість '$expectedToolManifestPath' " +
                "(еталонний маніфест інструментів перенаправлено — підмінений 7za.exe/WinSCP пройде перевірку)")
        }
    }

    # Wave 1B (Issue #216): requireAdministrator — той самий post-merge
    # ефективний контроль, що backupConsistency.Mode/toolIntegritySettings.Mode
    # вище. "Відсутній" не можна змоделювати спільним предикатом (він
    # приймає лише вже наявне значення) — лишається окремою гілкою; "не
    # Boolean"/"Boolean-$false" делегуються тому самому
    # Test-BRAVOSecurityInvariantValueWeakened, що й вище.
    $requireAdministratorVariable = Get-Variable -Name 'requireAdministrator' -Scope Global -ErrorAction SilentlyContinue
    if ($null -eq $requireAdministratorVariable) {
        [void]$weakened.Add(
            "requireAdministrator відсутній в ефективній конфігурації (очікується `$true — " +
            "без нього не гарантована обов'язкова перевірка адміністративних прав)")
    } elseif ($requireAdministratorVariable.Value -isnot [bool]) {
        [void]$weakened.Add(
            "requireAdministrator = '$($requireAdministratorVariable.Value)' не є Boolean-значенням " +
            "(очікується саме `$true — нетипізоване значення не гарантує перевірку прав)")
    } elseif (Test-BRAVOSecurityInvariantValueWeakened -Path 'requireAdministrator' -Value $requireAdministratorVariable.Value) {
        [void]$weakened.Add(
            "requireAdministrator = `$false " +
            "(процес може виконуватись без адміністративних прав — обов'язкова перевірка вимкнена)")
    }

    if ($weakened.Count -eq 0) { return }

    if ($allowWeakened -eq '1') {
        Write-Warning (
            "УВАГА: ЕФЕКТИВНА конфігурація (BRAVO.config + BRAVO.local.config злиті) послаблює захист: " +
            "$($weakened -join '; '). Продовжено через BRAVO_ALLOW_WEAKENED_SECURITY=1. " +
            "Це тимчасовий режим міграції, не для постійної експлуатації."
        )
        return
    }

    $message = (
        "ЕФЕКТИВНА КОНФІГУРАЦІЯ ПОСЛАБЛЮЄ ЗАХИСТ (post-merge, включно з BRAVO.local.config, якщо " +
        "присутній): $($weakened -join '; '). Якщо послаблення свідоме й тимчасове, встановіть " +
        "BRAVO_ALLOW_WEAKENED_SECURITY=1 — тоді воно лишає слід поза комплектом."
    )

    if ($integrityMode -eq 'Enforce') {
        throw $message
    }
    Write-Warning "$message (RuntimeIntegrityMode = Warn — запуск продовжується, але це слід перевірити)"
}

function Complete-BRAVOConfigurationLoad {
    # P0 Configuration Foundation (PR C, Секція 3): ОДИН canonical
    # raw/effective pipeline для ОБОХ шляхів — BRAVO.config присутній чи
    # ні. Різниця між шляхами — лише в тому, що потрапляє в
    # -PrimaryOverrides ($null/порожньо для synthetic; raw-знімок
    # виконаного legacy BRAVO.config для primary-шляху). Усе інше — злиття
    # DEFAULT < PRIMARY < LOCAL (Resolve-BRAVORawConfiguration), проєкція в
    # $global:, і ЄДИНИЙ виклик Resolve-BRAVOConfigurationDerivation —
    # спільне для обох шляхів, а не дві незалежні копії.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$RuntimeRoot,
        [AllowNull()][hashtable]$PrimaryOverrides,
        [Parameter(Mandatory = $true)][hashtable]$LocalOverrides,

        # Діагностика невідомого leaf у BRAVO.local.config (#154, A2):
        # шлях приймається як і раніше, sink лише робить його видимим.
        # Власник стану — викликач (Import-BravoConfiguration), тут жодного
        # нового $global:.
        [AllowNull()][System.Collections.Generic.List[string]]$UnknownLeafPathSink,

        # #154, A3/F1: імена $global:, які встановлює САМ канонічний
        # pipeline (top-level ключі мерджу + явні поля нижче + усе, що
        # створює derivation-резолвер). Викликач порівнює з цим переліком
        # те, що оголосив BRAVO.config — і лише різниця є "ігнорується".
        # Перелік збирається ТУТ, бо саме тут він і виникає: хардкоджений
        # список у викликачі застарів би при першій же зміні деривації.
        [AllowNull()][System.Collections.Generic.HashSet[string]]$CanonicalGlobalNameSink
    )

    # -Force НЕ використовується навмисно: повторний Import-Module тієї
    # самої вже завантаженої модульної функції в цьому ж процесі
    # переустановлює її з нуля (перевірено емпірично) — self-test-фікстури,
    # що підміняють Get-BRAVOCanonicalDiscoverySettings function-shadowing
    # прийомом (як для Get-CimInstance/Get-WmiObject), покладаються саме
    # на ЦЕЙ ранній-вихід, інакше кожен виклик Complete-BRAVOConfigurationLoad
    # мовчки стирав би підміну. Побічний ефект корисний і поза тестами:
    # уникає зайвого перезавантаження модуля на кожному Import-BravoConfiguration.
    $configurationModulePath = Join-Path $RuntimeRoot 'modules\BRAVO.Configuration\BRAVO.Configuration.psd1'
    if (-not (Get-Module -Name 'BRAVO.Configuration')) {
        Import-Module -Name $configurationModulePath -ErrorAction Stop
    }
    $derivationModulePath = Join-Path $RuntimeRoot 'modules\BRAVO.Configuration\BRAVO.Configuration.Derivation.psd1'
    if (-not (Get-Module -Name 'BRAVO.Configuration.Derivation')) {
        Import-Module -Name $derivationModulePath -ErrorAction Stop
    }

    $schemaModulePath = Join-Path $RuntimeRoot 'modules\BRAVO.Configuration\BRAVO.Configuration.Schema.psd1'
    if (-not (Get-Module -Name 'BRAVO.Configuration.Schema')) {
        Import-Module -Name $schemaModulePath -ErrorAction Stop
    }

    $defaultConfiguration = Get-BRAVODefaultConfiguration

    # #154 (B2): валідація ТИПІВ site-шару — місце в канонічному
    # конвеєрі v2 рівно тут: після невиконуючого вилучення даних і ДО
    # мерджу. Схема будується з КАНОНІЧНИХ ДЕФОЛТІВ, а не зі
    # змердженого графа: інакше значення з BRAVO.config могло б
    # розширити схему й узаконити тип, якого канонічна форма не має.
    #
    # Перевіряється лише site-шар. Legacy BRAVO.config навмисно НЕ
    # перевіряється типами: він розгорнутий на серверах, прибирається
    # окремою задачею (#154, B4), і перетворення його розбіжностей на
    # відмову запуску було б зміною поведінки поза обсягом B2 —
    # асиметрія суворості шарів (F1) лишається предметом задачі A3,
    # яка вже робить її ВИДИМОЮ через попередження.
    #
    # Невідомі шляхи тут не класифікуються: top-level/батьківський
    # вузол і далі відхиляє ConvertTo-BRAVONestedOverride, невідомий
    # кінцевий сегмент і далі приймається (рішення власника D3) та
    # обліковується $UnknownLeafPathSink.
    if ($LocalOverrides.Count -gt 0) {
        $canonicalSchemaForLocalOverrides = Get-BRAVOConfigurationSchema -ReferenceConfiguration $defaultConfiguration

        $bhubOverrides = Remove-BRAVOBHubInvalidOverride -DotPathOverrides $LocalOverrides -Schema $canonicalSchemaForLocalOverrides
        $LocalOverrides = $bhubOverrides.Overrides
        foreach ($bhubInvalidPath in $bhubOverrides.InvalidPaths) {
            Write-Warning "BRAVO.local.config: $bhubInvalidPath має недійсний тип значення — ключ пропущено. Решта скриптів працює; виправте його, щоб звіт у BHub працював."
        }

        $localSchemaResult = Test-BRAVOConfigurationOverrideSchema `
            -DotPathOverrides $LocalOverrides `
            -Schema $canonicalSchemaForLocalOverrides
        if (-not $localSchemaResult.IsValid) {
            $localSchemaMessages = @(@($localSchemaResult.Violations) | ForEach-Object { [string]$_.Message })
            throw ("BRAVO.local.config: недійсний тип значення — " + [string]::Join(' ', $localSchemaMessages))
        }

        # Issue #216, Wave 2: авторизація — ОКРЕМИЙ шар від щойно
        # пройденої type-перевірки вище. Type-перевірка каже "значення
        # правильної форми"; ця перевірка каже "BRAVO.local.config МАЄ
        # ПРАВО перевизначати цей лист узагалі". Обидва виклики
        # відбуваються ДО Resolve-BRAVORawConfiguration (merge) — throw
        # тут зупиняє виконання ДО того, як хоч один рядок $LocalOverrides
        # потрапить у мердж, тому відмова атомарна для ВСЬОГО
        # local-override шару: жоден інший, дозволений, override з того
        # самого файлу не застосовується частково (WAVE2-CONTRACT.md,
        # розділ 11.2/11.6, тест-кейс 12).
        $localAuthorizationResult = Test-BRAVOConfigurationOverrideAuthorization `
            -DotPathOverrides $LocalOverrides `
            -Schema $canonicalSchemaForLocalOverrides
        if (-not $localAuthorizationResult.IsValid) {
            # Ескалаційний шлях (owner-approved Wave 2 authorization
            # contract, розділ 5 — планувальний документ узгоджений з
            # власником поза репозиторієм, не файл у дереві коду) — ТОЙ
            # САМИЙ BRAVO_ALLOW_WEAKENED_SECURITY=1 операторський
            # контракт, що Test-BRAVOEffectiveSecurityInvariants нижче
            # вже застосовує до backupConsistency.Mode/
            # toolIntegritySettings.Mode/requireAdministrator, поширений
            # на ЦЕЙ (більш ранній) шар — не новий винахід Wave 2.
            #
            # Owner remediation (Issue #216 Wave 2, PR #224 third review
            # R3-1 cleanup): loader НЕ знає жодної dot-path-назви й НЕ
            # вирішує, який лист має право на цей escape hatch, і більше
            # НЕ інтерпретує Violation.WeakeningOverride/env-змінну
            # самостійно — це питання власника ЄДИНОГО канонічного
            # авторизаційного реєстру (BRAVO.Configuration.Schema.psm1).
            # Loader делегує РІШЕННЯ ЦІЛКОМ (реєстр + фактичний стан
            # BRAVO_ALLOW_WEAKENED_SECURITY у поточному процесі) єдиній
            # canonical функції Test-BRAVOConfigurationWeakeningEscapeHatchAllowed
            # — тій самій, яку викликає Configurator-preview
            # (ConvertTo-BRAVOConfiguratorOverrideHashtable), щоб обидва
            # викликачі не могли розійтись у висновку "чи escapable ЗАРАЗ":
            #   $true  -> цей конкретний DENY_SECURITY_CONTROL-лист МОЖЕ
            #             пройти зараз (сьогодні: лише requireAdministrator,
            #             і лише коли BRAVO_ALLOW_WEAKENED_SECURITY=1).
            #   $false -> безумовна відмова — або тому, що реєстр
            #             позначив цей лист WeakeningOverride='None'
            #             (сьогодні: BAZA.Mode/MutationPolicy — append-
            #             only/mutation-detection цілісність BAZA, той
            #             самий клас гарантії, що
            #             docs/engineering/runtime-invariants.md
            #             вимагає окремого свідомого рішення власника для
            #             послаблення), або тому, що оператор ще не
            #             підтвердив послаблення поточним процесом.
            # ДО цього блоку тут стояв жорстко закодований
            # $localAuthorizationUnconditionalPaths-перелік dot-шляхів —
            # друга, окрема копія тієї самої політики поза реєстром
            # (ризик розбіжності); пізніше — власна WeakeningOverride/env-
            # комбінація тут у loader (PR #224 third review, R3-1) —
            # третя копія ТІЄЇ САМОЇ логіки. Обидві видалені: рішення
            # "чи ЦЕЙ Path escapable ЗАРАЗ" живе ВИКЛЮЧНО в
            # Test-BRAVOConfigurationWeakeningEscapeHatchAllowed тепер.
            $localAuthorizationEscapableViolations = @(@($localAuthorizationResult.Violations) | Where-Object {
                Test-BRAVOConfigurationWeakeningEscapeHatchAllowed -Path $_.Path
            })
            $localAuthorizationHardViolations = @(@($localAuthorizationResult.Violations) | Where-Object {
                -not (Test-BRAVOConfigurationWeakeningEscapeHatchAllowed -Path $_.Path)
            })

            if ($localAuthorizationHardViolations.Count -gt 0) {
                $localAuthorizationMessages = @(@($localAuthorizationResult.Violations) | ForEach-Object { [string]$_.Message })
                throw ("BRAVO.local.config: неавторизоване перевизначення — " + [string]::Join(' ', $localAuthorizationMessages))
            }

            # Лишились ЛИШЕ порушення, для яких canonical helper щойно
            # підтвердив escape ЗАРАЗ (реєстр дозволяє І оператор явно
            # підтвердив BRAVO_ALLOW_WEAKENED_SECURITY=1 поточним
            # процесом) — свідоме послаблення продовжується (лишає
            # видимий слід), а не мовчки застосовується; $LocalOverrides
            # нижче мерджиться ПОВНІСТЮ як завжди, тому дозволене
            # значення реально стає ефективним.
            $localAuthorizationSecurityMessages = @(@($localAuthorizationEscapableViolations) | ForEach-Object { [string]$_.Message })
            Write-Warning (
                "УВАГА: BRAVO.local.config перевизначає security-critical лист(и), заборонені за замовчуванням: " +
                "$([string]::Join(' ', $localAuthorizationSecurityMessages)) Продовжено через BRAVO_ALLOW_WEAKENED_SECURITY=1. " +
                "Це тимчасовий режим міграції, не для постійної експлуатації."
            )
        }
    }

    $mergedConfiguration = Resolve-BRAVORawConfiguration `
        -DefaultConfiguration $defaultConfiguration `
        -PrimaryOverrides $PrimaryOverrides `
        -LocalOverrides $LocalOverrides `
        -UnknownLeafPathSink $UnknownLeafPathSink

    # Проєкція кожного top-level ключа мерджу в $global: — той самий
    # контракт, що BRAVO.config колись встановлював власними
    # $global:-присвоєннями для кожного raw-блоку (bravoSettings,
    # pathSettings, ...).
    foreach ($topLevelKey in @($mergedConfiguration.Keys)) {
        Set-Variable -Name $topLevelKey -Scope Global -Value $mergedConfiguration[$topLevelKey]
    }

    # Поля, які раніше обчислював сам BRAVO.config як тривіальні
    # проєкції/константи, а не через raw-блок (runtimeRoot — параметр
    # виклику; archivePrefix — зручний alias на bravoSettings.ArchivePrefix).
    $global:runtimeRoot = $RuntimeRoot
    $global:archivePrefix = $global:bravoSettings.ArchivePrefix

    # #158 (етап 4): discoverySettings тепер приходить із того самого
    # мерджу, що й решта raw-блоків (проєкція вище вже поклала його в
    # $global:), тому 'discoverySettings.*' у BRAVO.local.config реально
    # діє — і діє ДО discovery. Раніше цей рядок БЕЗУМОВНО перезаписував
    # змерджене значення канонічним літералом, через що site-override не
    # просто не працював, а валив запуск як невідомий top-level ключ.
    #
    # Resolve-BRAVOEffectiveDiscoverySettings не мерджить удруге: мердж
    # уже відбувся фазою вище, тут лише валідація форми (fail-closed для
    # типів і шляхів) та нормалізація. Виклик стоїть ДО
    # Resolve-BRAVOConfigurationDerivation, всередині якої й виконується
    # Resolve-BRAVOInstallationDiscovery.
    # Canonical база резолвиться САМЕ ТУТ, у scope цього скрипта: self-test
    # підміняє Get-BRAVOCanonicalDiscoverySettings через function global:,
    # а така підміна програє module-приватному визначенню (задокументовано
    # в BRAVO.Configuration.Derivation). Two-factor test-only env-seam
    # лишається всередині самої canonical-функції, без змін.
    $global:discoverySettings = Resolve-BRAVOEffectiveDiscoverySettings `
        -CanonicalBase (Get-BRAVOCanonicalDiscoverySettings) `
        -SiteOverrides $global:discoverySettings

    if ($null -ne $CanonicalGlobalNameSink) {
        foreach ($topLevelKey in @($mergedConfiguration.Keys)) {
            [void]$CanonicalGlobalNameSink.Add([string]$topLevelKey)
        }
        # discoverySettings більше не перелічується тут явно: він уже
        # приходить із $mergedConfiguration.Keys вище як звичайний
        # raw-блок (#158, етап 4).
        foreach ($explicitName in @('runtimeRoot', 'archivePrefix')) {
            [void]$CanonicalGlobalNameSink.Add($explicitName)
        }
    }

    $globalNamesBeforeDerivation = $null
    if ($null -ne $CanonicalGlobalNameSink) {
        $globalNamesBeforeDerivation = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
        foreach ($existingVariable in @(Get-Variable -Scope Global -ErrorAction SilentlyContinue)) {
            [void]$globalNamesBeforeDerivation.Add([string]$existingVariable.Name)
        }
    }

    Resolve-BRAVOConfigurationDerivation `
        -runtimeRoot $global:runtimeRoot `
        -bravoSettings $global:bravoSettings `
        -credentialSettings $global:credentialSettings `
        -pathSettings $global:pathSettings `
        -maintenanceSettings $global:maintenanceSettings `
        -componentSettings $global:componentSettings `
        -discoverySettings $global:discoverySettings `
        -sftpDirectories $global:sftpDirectories `
        -backupMonitoring $global:backupMonitoring `
        -schedulerSettings $global:schedulerSettings `
        -restoreVerifySettings $global:restoreVerifySettings

    if ($null -ne $CanonicalGlobalNameSink) {
        # Усе, що з'явилось у глобальній області ПІД ЧАС деривації, належить
        # деривації — і значення BRAVO.config для такого імені все одно було
        # б перезаписане. Знімок "до" береться вже ПІСЛЯ виконання
        # BRAVO.config, тож імена, які оголосив сам config і яких деривація
        # не створює, у перелік канонічних не потраплять — саме вони й є
        # предметом попередження.
        foreach ($afterVariable in @(Get-Variable -Scope Global -ErrorAction SilentlyContinue)) {
            if ($globalNamesBeforeDerivation.Contains([string]$afterVariable.Name)) { continue }
            [void]$CanonicalGlobalNameSink.Add([string]$afterVariable.Name)
        }
    }
}

function Import-BravoSyntheticConfiguration {
    # P0 Configuration Foundation: будує повну ефективну raw-конфігурацію
    # БЕЗ BRAVO.config — канонічні built-in defaults + BRAVO.local.config
    # overrides (precedence DEFAULT < BRAVO.config < BRAVO.local.config,
    # де середній шар просто відсутній). Complete-BRAVOConfigurationLoad —
    # той самий canonical pipeline, яким користується й BRAVO.config-шлях
    # (Import-BravoLegacyPrimaryConfiguration нижче).
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$RuntimeRoot,
        [Parameter(Mandatory = $true)][hashtable]$LocalOverrides,
        [AllowNull()][System.Collections.Generic.List[string]]$UnknownLeafPathSink
    )

    Complete-BRAVOConfigurationLoad `
        -RuntimeRoot $RuntimeRoot `
        -PrimaryOverrides $null `
        -LocalOverrides $LocalOverrides `
        -UnknownLeafPathSink $UnknownLeafPathSink
}

function Get-BRAVODeclaredGlobalVariableName {
    <#
    .SYNOPSIS
        Повертає імена $global:-змінних, яким присвоює значення переданий
        scriptblock (скомпільований BRAVO.config).
    .DESCRIPTION
        Розбір через AST, а не порівняння знімків глобальної області ДО/ПІСЛЯ
        виконання: знімок дав би шум від самого рантайму ($LASTEXITCODE, $?,
        $Matches і будь-якої змінної, що її встановив попередній крок
        entrypoint-а) і мовчки пропустив би присвоєння змінній, яка вже
        існувала. AST відповідає рівно на те питання, яке ставить #154/F1 —
        ЩО ЦЕЙ ФАЙЛ ОГОЛОШУЄ.

        Парситься готовий AST уже скомпільованого scriptblock-а: другий
        розбір того самого тексту був би зайвою роботою на кожному запуску.
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param(
        [Parameter(Mandatory = $true)][scriptblock]$ScriptBlock
    )

    $names = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    $assignments = @($ScriptBlock.Ast.FindAll(
        { param($node) $node -is [System.Management.Automation.Language.AssignmentStatementAst] },
        $true))

    foreach ($assignment in $assignments) {
        $target = $assignment.Left
        # "[string]$global:x = ..." — присвоєння з приведенням типу: сама
        # змінна лежить у Child, і без цього кроку такий рядок був би
        # невидимий для перевірки.
        if ($target -is [System.Management.Automation.Language.ConvertExpressionAst]) {
            $target = $target.Child
        }
        if ($target -isnot [System.Management.Automation.Language.VariableExpressionAst]) { continue }
        if (-not $target.VariablePath.IsGlobal) { continue }
        # UserPath, а не UnqualifiedPath: останньої властивості в
        # System.Management.Automation.VariablePath Windows PowerShell 5.1
        # ПУБЛІЧНО немає — звернення до неї падало з "The property
        # 'UnqualifiedPath' cannot be found on this object" і завалювало
        # завантаження конфігурації цілком (CI 2026-09-14). UserPath для
        # $global:x повертає "global:x", тож префікс знімаємо явно.
        $declaredName = [string]$target.VariablePath.UserPath -replace '^(?i)global:', ''
        if ([string]::IsNullOrWhiteSpace($declaredName)) { continue }
        [void]$names.Add($declaredName)
    }

    # @($names) для порожнього HashSet дає порожній масив, який PowerShell
    # не повертає взагалі ($null у викликача) — тому викликач мусить
    # перевіряти елемент на $null, і він це робить.
    return @($names)
}

function Read-BRAVOLegacyPrimaryRawOverrides {
    # Canonical читач legacy primary-шару: виконує BRAVO.config ЛИШЕ як
    # джерело raw-значень і повертає hashtable з ключами canonical
    # allowlist (Get-BRAVODefaultConfiguration.Keys).
    #
    # Винесено з Import-BravoLegacyPrimaryConfiguration окремою функцією,
    # бо цей самий крок потрібен і поза завантаженням конфігурації —
    # інструменту дельти (deploy\Get-BRAVOConfigSiteDelta.ps1, #154 B0),
    # який порівнює BRAVO.config сервера з canonical defaults. Дублювати
    # [scriptblock]::Create + збирання $global: у другому місці не можна:
    # це політика того, ЩО саме комплект приймає від primary-шару, і вона
    # мусить лишатись в одному екземплярі.
    #
    # ПОБІЧНИЙ ЕФЕКТ (свідомий, наявна поведінка): виконання BRAVO.config
    # створює $global:-змінні в поточному сеансі. Викликач, якому це
    # небажано, мусить працювати в окремому процесі.
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [Parameter(Mandatory = $true)][string]$ConfigPath,
        [Parameter(Mandatory = $true)][string]$ConfigRoot,
        [Parameter(Mandatory = $true)][string]$RuntimeRoot,

        # Діагностика асиметрії суворості шарів (#154, A3/F1): імена
        # top-level $global:, які оголошує BRAVO.config. Порівняння з тим,
        # що канонічний pipeline реально встановлює, робить викликач —
        # тут лише збір факту.
        [AllowNull()][System.Collections.Generic.HashSet[string]]$DeclaredGlobalNameSink
    )

    $configurationModulePath = Join-Path $RuntimeRoot 'modules\BRAVO.Configuration\BRAVO.Configuration.psd1'
    if (-not (Get-Module -Name 'BRAVO.Configuration')) {
        Import-Module -Name $configurationModulePath -ErrorAction Stop
    }

    # Files with a non-.ps1 extension are not reliably dot-sourced by
    # Windows PowerShell. Read the legacy file explicitly and compile it
    # as a script block, preserving its param(ConfigRoot) contract.
    $legacyConfigText = Get-Content -LiteralPath $ConfigPath -Raw -Encoding UTF8 -ErrorAction Stop
    $legacyConfigScript = [scriptblock]::Create($legacyConfigText)

    $declaredGlobalNames = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    foreach ($declaredName in @(Get-BRAVODeclaredGlobalVariableName -ScriptBlock $legacyConfigScript)) {
        if ([string]::IsNullOrWhiteSpace([string]$declaredName)) { continue }
        [void]$declaredGlobalNames.Add([string]$declaredName)
    }
    if ($null -ne $DeclaredGlobalNameSink) {
        foreach ($declaredName in $declaredGlobalNames) {
            [void]$DeclaredGlobalNameSink.Add([string]$declaredName)
        }
    }

    & $legacyConfigScript -ConfigRoot $ConfigRoot -RuntimeRoot $RuntimeRoot

    # Значення береться з $global: ПІСЛЯ виконання файлу, але ключ
    # приймається лише тоді, коли BRAVO.config його СПРАВДІ оголошує (AST,
    # той самий перелік, що йде в DeclaredGlobalNameSink).
    #
    # Без цієї умови "прочитати $global:<ключ> після виконання" не
    # відрізняє "BRAVO.config це оголосив" від "змінна лишилась у процесі
    # від ПОПЕРЕДНЬОГО завантаження конфігурації". Для ключів, які
    # BRAVO.config оголошує, залишок щоразу перезаписується, тому дефект
    # не був видимий. #158 (етап 4) зробив discoverySettings звичайним
    # raw-блоком — а його BRAVO.config НЕ оголошує, тож у довгоживучому
    # процесі (Configurator, self-test, будь-який повторний
    # Import-BravoConfiguration) discoverySettings попереднього прогону
    # мовчки ставав primary-override наступного. Перевірено CI: без цієї
    # умови 7 ProductionConfig/Backup-регресій падають саме через
    # перенесення чужого Sources.MODEL між прогонами.
    $defaultConfiguration = Get-BRAVODefaultConfiguration
    $primaryRawOverrides = @{}
    foreach ($topLevelKey in @($defaultConfiguration.Keys)) {
        if (-not $declaredGlobalNames.Contains([string]$topLevelKey)) { continue }
        $legacyVariable = Get-Variable -Name $topLevelKey -Scope Global -ErrorAction SilentlyContinue
        if ($null -ne $legacyVariable -and $null -ne $legacyVariable.Value) {
            $primaryRawOverrides[$topLevelKey] = $legacyVariable.Value
        }
    }

    return $primaryRawOverrides
}

function Import-BravoLegacyPrimaryConfiguration {
    # P0 Configuration Foundation (PR C, Секція 3): BRAVO.config (legacy
    # primary) виконується, але лише ЯК ДЖЕРЕЛО RAW-значень — файл більше
    # НЕ викликає власний override-phase чи derivation (обидва видалені з
    # самого BRAVO.config цим PR). Captured у $primaryRawOverrides ЛИШЕ
    # ключі з canonical allowlist (Get-BRAVODefaultConfiguration.Keys) —
    # жодного derived/невідомого $global:-значення (runtimeRoot,
    # operationLockSettings, archivePrefix, і будь-яке інше, обчислене
    # derivation-резолвером) сюди НЕ потрапляє: ці поля canonical resolver
    # перераховує ПІСЛЯ фінального merge, а не приймає від primary як
    # необмежений вхід.
    #
    # #158 (етап 4): discoverySettings БІЛЬШЕ НЕ в цьому переліку — він
    # став звичайним raw-блоком, тож legacy BRAVO.config, який усе ще
    # оголошує його інлайн, тепер коректно працює як primary-шар
    # (DEFAULT < BRAVO.config < BRAVO.local.config), а не відкидається.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ConfigPath,
        [Parameter(Mandatory = $true)][string]$ConfigRoot,
        [Parameter(Mandatory = $true)][string]$RuntimeRoot,
        [Parameter(Mandatory = $true)][hashtable]$LocalOverrides,
        [AllowNull()][System.Collections.Generic.List[string]]$UnknownLeafPathSink,

        # #154, A3/F1 — симетрія діагностики шарів. Обидва sink-и опційні;
        # поведінка прийому primary-шару НЕ змінюється, як і в A2.
        [AllowNull()][System.Collections.Generic.HashSet[string]]$DeclaredGlobalNameSink,
        [AllowNull()][System.Collections.Generic.List[string]]$UnknownPrimaryPathSink,
        [AllowNull()][System.Collections.Generic.HashSet[string]]$CanonicalGlobalNameSink,

        # #154 (B4): dot-шляхи, де legacy BRAVO.config РЕАЛЬНО перевизначає
        # канонічний дефолт. Саме вони — єдина причина, чому застарілий файл
        # на сервері має значення: решта його вмісту дублює дефолти.
        [AllowNull()][System.Collections.Generic.List[string]]$LegacyPrimaryOverridePathSink
    )

    $primaryRawOverrides = Read-BRAVOLegacyPrimaryRawOverrides `
        -ConfigPath $ConfigPath `
        -ConfigRoot $ConfigRoot `
        -RuntimeRoot $RuntimeRoot `
        -DeclaredGlobalNameSink $DeclaredGlobalNameSink

    # Невідомі ВКЛАДЕНІ ключі primary-шару (#154, F1): Merge-BRAVOConfiguration
    # приймає їх мовчки — на відміну від site-шару, де невідомий батьківський
    # вузол fail-closed. Поведінку тут НЕ змінюємо (це окреме рішення D3),
    # але робимо факт видимим. Порівняння — canonical
    # Compare-BRAVOConfigurationGraph, а не власний обхід графа.
    # #154 (B4): ТОЙ САМИЙ виклик Compare живить два різні спостереження —
    # невідомі вкладені ключі (F1/A3) і реальні перевизначення канонічних
    # дефолтів (B4). Другого проходу графа не робиться: різниця між ними —
    # лише Kind, а не окреме порівняння.
    if ($null -ne $UnknownPrimaryPathSink -or $null -ne $LegacyPrimaryOverridePathSink) {
        $deltaModulePath = Join-Path $RuntimeRoot 'modules\BRAVO.Configuration\BRAVO.Configuration.Delta.psd1'
        if (-not (Get-Module -Name 'BRAVO.Configuration.Delta')) {
            Import-Module -Name $deltaModulePath -ErrorAction Stop
        }
        $primaryDifferences = @(Compare-BRAVOConfigurationGraph `
            -ReferenceConfiguration (Get-BRAVODefaultConfiguration) `
            -CandidateConfiguration $primaryRawOverrides)
        foreach ($primaryDifference in $primaryDifferences) {
            if ($null -eq $primaryDifference) { continue }
            $primaryDifferenceKind = [string]$primaryDifference.Kind
            if ($primaryDifferenceKind -eq 'OnlyInCandidate' -and $null -ne $UnknownPrimaryPathSink) {
                [void]$UnknownPrimaryPathSink.Add([string]$primaryDifference.Path)
                continue
            }
            # 'Changed' = шлях є в обох графах, але значення різні. Це і є
            # «застарілий BRAVO.config затінює дефолт»: ключ, який комплект
            # уже має, але сервер несе інше значення з попередньої версії.
            if ($primaryDifferenceKind -eq 'Changed' -and $null -ne $LegacyPrimaryOverridePathSink) {
                [void]$LegacyPrimaryOverridePathSink.Add([string]$primaryDifference.Path)
            }
        }
    }

    Complete-BRAVOConfigurationLoad `
        -RuntimeRoot $RuntimeRoot `
        -PrimaryOverrides $primaryRawOverrides `
        -LocalOverrides $LocalOverrides `
        -UnknownLeafPathSink $UnknownLeafPathSink `
        -CanonicalGlobalNameSink $CanonicalGlobalNameSink
}

function Import-BravoConfiguration {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$ConfigRoot,

        [string]$ConfigPath,

        # Каталог самого комплекту (де лежать modules\, Tools\, VERSION.json,
        # RUNTIME_MANIFEST.json). За замовчуванням збігається з ConfigRoot —
        # так було й до появи цього параметра. Але -ConfigPath може вказувати
        # на конфігурацію в іншому каталозі (C:\Program Files\BRAVO-Toolkit\CONFIGS\SERVER1.config),
        # і тоді modules\ треба шукати не поруч із нею, а поруч зі скриптами.
        [string]$RuntimeRoot,

        # P0 Configuration Foundation (PR C): явний namір оператора
        # ("-ConfigPath був справді заданий на виклику скрипта") МУСИТЬ
        # фіксуватись на межі справжнього entrypoint-а — там, де існує
        # РЕАЛЬНИЙ $PSBoundParameters.ContainsKey('ConfigPath') виклику
        # оператора, ДО того, як entrypoint підставить свій auto-derived
        # дефолт. $PSBoundParameters ЦІЄЇ функції для цього не годиться:
        # усі відомі виклики верхнього рівня (BRAVO.Archive/Health/
        # Maintenance.Runtime.ps1 та ін.) заздалегідь резолвлять і ЗАВЖДИ
        # передають сюди вже непорожній -ConfigPath, навіть коли сам
        # оператор нічого не вказував — тож ContainsKey('ConfigPath') тут
        # був би true для кожного виклику. Порівняння РЕЗУЛЬТАТУ шляху з
        # auto-похідним (попередня версія цього коду) теж некоректне:
        # оператор, що явно набрав саме той самий шлях, який дала б
        # auto-похідна, має намір "цей файл МУСИТЬ існувати" — а не
        # "мені байдуже". Тому виклик-caller (кожен entrypoint) сам
        # обчислює intent зі СВОГО $PSBoundParameters і передає його сюди
        # явним параметром — це джерело правди, а не здогад на основі
        # значення шляху.
        [switch]$ConfigPathWasExplicit,

        # Issue #216 (P0 Config V2 cutover, Wave B): вимикає АВТОМАТИЧНЕ
        # підхоплення BRAVO.config, знайденого лише тому, що він фізично
        # лежить за auto-derived шляхом (ConfigRoot\BRAVO.config), коли
        # ОПЕРАТОР ЙОГО НЕ ЗАПИТУВАВ (-ConfigPathWasExplicit не задано).
        # Явний -ConfigPath лишається авторитетним наміром і НЕ блокується
        # цим прапорцем — див. коментар нижче біля обчислення
        # $legacyPrimaryAutoDetectBlocked.
        #
        # ЧОМУ ОПЦІЙНИЙ ПРАПОРЕЦЬ, А НЕ НОВИЙ ДЕФОЛТ ДЛЯ ВСІХ ВИКЛИКАЧІВ.
        # Import-BravoConfiguration має прямих викликачів двох класів (Wave
        # B, issue #216):
        #
        #   ПЕРЕДАЮТЬ прапорець (15, production/operator entrypoint-и —
        #   оператор НЕ очікує, що підкладений поруч BRAVO.config мовчки
        #   стане primary-шаром): 4 канонічні production runtime-
        #   entrypoint-и (Archive/Health/Maintenance/DataRestore через
        #   відповідні *.Runtime.ps1), BRAVO_SETUP.ps1,
        #   BRAVO_CREDENTIALS_SETUP.ps1, BRAVO_CONFIG_TEST.ps1 (перші 7,
        #   первинний Definition of Done issue #216), і після аудиту кроку 2
        #   ще 7: BRAVO_BAZA_RECONCILE.ps1, BRAVO_DRY_RUN.ps1,
        #   BRAVO_NOTIFICATION_TEST.ps1, BRAVO_RESTORE_TEST.ps1,
        #   BRAVO_TASKS_DIAGNOSE.ps1, BRAVO_TASKS_INSTALL.ps1,
        #   BRAVO_TASKS_UNINSTALL.ps1 — усі це штатні інструменти
        #   оператора, а не migration-tooling. Issue #154 (B7): 15-й —
        #   BRAVO_OPERATIONS_HEARTBEAT.ps1 (до B7 викликав цю функцію без
        #   прапорця). Канонічний перелік і AST-інваріант його повноти —
        #   ci\BRAVOConfigV2CutoverGates.ps1.
        #
        #   НЕ передають прапорець (migration/deploy-інструментарій, де
        #   читання РЕАЛЬНОГО поточного/site BRAVO.config — сама мета
        #   інструмента, а не випадковість): deploy\Get-BRAVOConfigSiteDelta.ps1
        #   (site-diff за визначенням читає обидва боки, включно з
        #   реальним поточним BRAVO.config) і deploy\Update-BRAVOServer.ps1
        #   (preflight-пробник явно читає ВЖЕ ВСТАНОВЛЕНИЙ на сервері
        #   BRAVO.config, щоб порівняти пороги перед оновленням).
        #   BRAVO_CONFIG_INTEGRATE.ps1, deploy\Compare-
        #   BRAVOConfigEffectiveSnapshot.ps1, deploy\Start-
        #   BRAVOConfigV2Pilot.ps1, deploy\New-BRAVOConfigV2PilotArtifact.ps1
        #   і deploy\BRAVOConfigV2Pilot.Runtime.ps1 НЕ викликають цю функцію
        #   напряму (інший механізм читання/порівняння конфігурації) —
        #   поза цим прапорцем за визначенням, не через свідоме
        #   виключення.
        #
        # Зміна дефолту для ВСІХ викликачів одночасно означала б
        # непровалідовану зміну поведінки поза межами явно перевіреного
        # execution-контракту. Тому прапорець лишається явним opt-in.
        [switch]$DisallowLegacyPrimaryAutoDetect,

        [switch]$PassThru
    )

    $resolvedConfigRoot = [System.IO.Path]::GetFullPath($ConfigRoot)
    $resolvedRuntimeRoot = if ([string]::IsNullOrWhiteSpace($RuntimeRoot)) {
        $resolvedConfigRoot
    } else {
        [System.IO.Path]::GetFullPath($RuntimeRoot)
    }

    # Порожній/whitespace -ConfigPathWasExplicit-аргумент від caller-а, що
    # сам нічого не отримав від оператора, не є свідомим наміром — навіть
    # якщо помилково передано -ConfigPathWasExplicit разом із порожнім
    # -ConfigPath (захист від помилки виклику, не єдиний механізм). Перевірка
    # МАЄ бути ДО auto-дефолту нижче: після нього $ConfigPath уже ніколи не
    # порожній, і перевірка після мутації завжди дала б $true.
    $configPathWasExplicit = [bool]$ConfigPathWasExplicit -and
        -not [string]::IsNullOrWhiteSpace($ConfigPath)

    if ([string]::IsNullOrWhiteSpace($ConfigPath)) {
        $ConfigPath = Join-Path $resolvedConfigRoot 'BRAVO.config'
    }

    $resolvedConfigPath = [System.IO.Path]::GetFullPath($ConfigPath)
    $legacyConfigFileExistsOnDisk = Test-Path -LiteralPath $resolvedConfigPath -PathType Leaf

    # Issue #216 (Wave B): "STOPPED does not mean owned" — тут еквівалент:
    # "файл присутній не означає, що його треба виконати". Блокуємо лише
    # AUTO-DERIVED, неявний випадок (оператор нічого не запитував); явний
    # -ConfigPath завжди лишається авторитетним наміром і НІКОЛИ не
    # блокується — так само, як явний -ConfigPath завжди вимагав існування
    # файлу до цієї зміни.
    $legacyPrimaryAutoDetectBlocked = [bool]$DisallowLegacyPrimaryAutoDetect -and
        $legacyConfigFileExistsOnDisk -and
        -not $configPathWasExplicit

    # Далі за функцією $legacyConfigFileExists — єдине джерело істини про
    # те, чи діє legacy-primary шар. Коли блоковано, він трактується як
    # "відсутній": Complete-BRAVOConfigurationLoad піде тим самим
    # синтетичним (BuiltInOnly/BuiltIn+Local) шляхом, яким і так вже йде
    # свіжий сервер без BRAVO.config — тут нема нового коду виконання
    # конфігурації, лише блокування auto-detect гілки.
    $legacyConfigFileExists = $legacyConfigFileExistsOnDisk -and -not $legacyPrimaryAutoDetectBlocked

    if ($legacyPrimaryAutoDetectBlocked) {
        Write-Warning (
            "BRAVO.config знайдено за auto-derived шляхом '$resolvedConfigPath', але цей production-" +
            'entrypoint не виконує його автоматично (issue #216, Wave B): файл не був явно запитаний ' +
            '(-ConfigPath). Діють канонічні built-in дефолти + BRAVO.local.config. Якщо цей BRAVO.config ' +
            'дійсно потрібен (legacy 5.2-сервер, ще не мігрований), запустіть цей самий скрипт із явним ' +
            "-ConfigPath '$resolvedConfigPath', або скористайтесь migration-інструментарієм " +
            '(BRAVO_CONFIG_INTEGRATE.ps1 / deploy\\Get-BRAVOConfigSiteDelta.ps1).'
        )
    }

    if ($configPathWasExplicit -or $legacyConfigFileExists) {
        # Явний -ConfigPath завжди мусить існувати (свідомий намір
        # виклику/оператора) — відсутній файл за явно вказаним шляхом
        # лишається помилкою конфігурації, як і раніше. Auto-derived шлях,
        # що не існує, — тепер НЕ помилка: BRAVO.config стає опційним
        # основним override-шаром (Import-BravoSyntheticConfiguration
        # нижче), а не єдиним джерелом дефолтів/деривації.
        Test-BravoLegacyConfiguration `
            -ConfigPath $resolvedConfigPath `
            -ConfigRoot $resolvedConfigRoot
    } elseif (-not (Test-Path -LiteralPath $resolvedConfigRoot -PathType Container)) {
        throw "Не знайдено каталог конфігурації: $resolvedConfigRoot"
    }

    $versionMetadata = Get-BravoVersionMetadata -ConfigRoot $resolvedRuntimeRoot

    # BRAVO.config викликає Resolve-BRAVOInstallationDiscovery, тому цей
    # модуль має бути в scope ще до виконання самого config-скрипта.
    # BRAVO.config сам ніколи не імпортує модулі (покладається на те, що
    # виклик Import-BravoConfiguration уже їх завантажив) — тому це єдина
    # точка, спільна для всіх ~10 entrypoint-ів, які дот-сорсять цей файл.
    $discoveryModulePath = Join-Path $resolvedRuntimeRoot 'modules\BRAVO.Discovery\BRAVO.Discovery.psd1'
    if (Test-Path -LiteralPath $discoveryModulePath -PathType Leaf) {
        Import-Module -Name $discoveryModulePath -ErrorAction Stop
    }

    # Локальні site-overrides (BRAVO.local.config поряд з effective config):
    # читаються ДО виконання BRAVO.config і зливаються ОДНИМ canonical
    # pipeline (Complete-BRAVOConfigurationLoad, Секція 3) — більше НЕ
    # двофазний Invoke-BRAVOLocalConfigurationOverridePhase.
    $localOverrideRead = Read-BRAVOLocalConfigurationOverrides `
        -ConfigDirectory (Split-Path -Path $resolvedConfigPath -Parent) `
        -RuntimeRoot $resolvedRuntimeRoot
    $localOverrideState = $null
    if ($localOverrideRead.Present) {
        $localOverrideState = [pscustomobject]@{
            Path = [string]$localOverrideRead.Path
            Overrides = $localOverrideRead.Overrides
            Applied = New-Object 'System.Collections.Generic.HashSet[string]'
            # Шляхи, чий БАТЬКІВСЬКИЙ вузол існує, а сам leaf канонічній
            # конфігурації невідомий. Такий ключ приймається (forward-compat
            # для новішого Configurator), але НЕ впливає ні на що — без
            # цього переліку оператор вважав би його застосованим (#154, A2).
            UnknownLeafPaths = New-Object 'System.Collections.Generic.List[string]'
            # #154 (B3): версія формату, яку оголосив САМ файл. $null =
            # маркера немає (кожен розгорнутий сьогодні site-файл).
            DeclaredSchemaVersion = $localOverrideRead.DeclaredSchemaVersion
            EffectiveSchemaVersion = $localOverrideRead.EffectiveSchemaVersion
            SchemaVersionWasDeclared = [bool]$localOverrideRead.SchemaVersionWasDeclared
        }
    }
    $global:BravoLocalConfigOverrideState = $localOverrideState
    $effectiveLocalOverrides = if ($null -ne $localOverrideState) { $localOverrideState.Overrides } else { @{} }
    # R2 (Issue #216): НЕ через if-вираз, як $effectiveLocalOverrides вище —
    # PowerShell розгортає порожній IEnumerable (List[string] із Count=0),
    # що виходить із гілки if-виразу через звичайний output-стрім, у $null
    # (перевірено емпірично); непорожній список тієї ж дорогою розгортається
    # в останній елемент, а не в сам список. UnknownLeafPaths стартує
    # порожнім, тож sink завжди був $null у момент передачі нижче — D3
    # unknown-leaf warning (#154/A2) мовчки ніколи не спрацьовувала.
    # Hashtable (рядок вище) цій пастці не піддається — PowerShell не
    # розгортає Hashtable по елементах, тож там той самий паттерн безпечний.
    $effectiveUnknownLeafSink = $null
    if ($null -ne $localOverrideState) {
        $effectiveUnknownLeafSink = $localOverrideState.UnknownLeafPaths
    }

    # #154 (A3/F1): симетрія ДІАГНОСТИКИ шарів. Site-шар fail-closed на
    # невідомий батьківський вузол і (з A2) звітує про невідомий leaf;
    # primary-шар доти мовчав у ОБОХ випадках — невідомий top-level
    # $global: просто не потрапляв у allowlist-збірку, невідомий вкладений
    # ключ мовчки зливався. Стан тут, а не в $global: — власник той самий,
    # що й для A2 (ця функція).
    $primaryOverrideState = $null
    if ($legacyConfigFileExists) {
        $primaryOverrideState = [pscustomobject]@{
            DeclaredGlobalNames = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
            CanonicalGlobalNames = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
            UnknownNestedPaths = New-Object 'System.Collections.Generic.List[string]'
            # #154 (B4): шляхи, де цей BRAVO.config реально відхиляється від
            # канонічного дефолту. На свіжому комплекті перелік порожній
            # (комплектний файл дефолти не змінює — це доводить
            # ConfigLoader/CommittedBravoConfigMatchesCanonicalDefaults);
            # непорожній означає застарілий site-файл, що затінює дефолти.
            LegacyOverridePaths = New-Object 'System.Collections.Generic.List[string]'
        }
    }

    $configurationFormat = if ($legacyConfigFileExists) { 'legacy-config' } else { 'synthetic-no-config' }

    try {
        if ($legacyConfigFileExists) {
            Import-BravoLegacyPrimaryConfiguration `
                -ConfigPath $resolvedConfigPath `
                -ConfigRoot $resolvedConfigRoot `
                -RuntimeRoot $resolvedRuntimeRoot `
                -LocalOverrides $effectiveLocalOverrides `
                -UnknownLeafPathSink $effectiveUnknownLeafSink `
                -DeclaredGlobalNameSink $primaryOverrideState.DeclaredGlobalNames `
                -UnknownPrimaryPathSink $primaryOverrideState.UnknownNestedPaths `
                -CanonicalGlobalNameSink $primaryOverrideState.CanonicalGlobalNames `
                -LegacyPrimaryOverridePathSink $primaryOverrideState.LegacyOverridePaths
        } else {
            Import-BravoSyntheticConfiguration `
                -RuntimeRoot $resolvedRuntimeRoot `
                -LocalOverrides $effectiveLocalOverrides `
                -UnknownLeafPathSink $effectiveUnknownLeafSink
        }
    }
    catch {
        # Реальний DEV-майданчик (2026-08-24, Windows NT 6.2.9200 / PowerShell
        # 3.0 — Get-BRAVOOSSupportTier класифікує PowerShell <4.0 як
        # "Unsupported" незалежно від ОС): помилка виконання BRAVO.config тут
        # спливала як гола .NET NullReferenceException ("Ссылка на объект не
        # указывает на экземпляр объекта") без жодного натяку на причину.
        # Get-BRAVOOSSupportTier (BRAVO.Compatibility) — уже канонічне,
        # протестоване джерело цієї класифікації (використовують Maintenance/
        # Health/Archive), але викликається лише ПІСЛЯ успішного завантаження
        # конфігурації — на ~6000 рядків пізніше в Maintenance — тому жодного
        # шансу спрацювати раніше за цей крах немає. Збагачуємо повідомлення
        # тим самим канонічним висновком тут, а не дублюємо порогове значення
        # версії окремим magic-number: якщо саме збагачення з якоїсь причини
        # не вдається (напр. модуль Compatibility теж не вантажиться на цій
        # системі), мовчазний fallback — оригінальна помилка не повинна
        # загубитися за новою, ще заплутанішою.
        $unsupportedEnvironmentHint = ""
        try {
            $compatibilityModulePath = Join-Path $resolvedRuntimeRoot 'modules\BRAVO.Compatibility\BRAVO.Compatibility.psd1'
            if (Test-Path -LiteralPath $compatibilityModulePath -PathType Leaf) {
                Import-Module -Name $compatibilityModulePath -ErrorAction Stop
                $osSupportTier = Get-BRAVOOSSupportTier
                if ($osSupportTier.Tier -ne 'Supported') {
                    $unsupportedEnvironmentHint = " $($osSupportTier.Message)"
                }
            }
        } catch {
            # Див. коментар вище — діагностичне збагачення не повинне саме
            # кидати нову помилку поверх оригінальної.
        }
        $failedConfigurationDescription = if ($legacyConfigFileExists) {
            "BRAVO.config '$resolvedConfigPath'"
        } else {
            "синтетичну конфігурацію без BRAVO.config (ConfigRoot '$resolvedConfigRoot')"
        }
        throw "Не вдалося завантажити $failedConfigurationDescription`: $($_.Exception.Message).$unsupportedEnvironmentHint"
    }

    if ($null -ne $localOverrideState) {
        # P0 Configuration Foundation (PR C, Секція 3): ОБИДВА шляхи тепер
        # проходять через ОДИН atomic Resolve-BRAVORawConfiguration (через
        # ConvertTo-BRAVONestedOverride) — той уже fail-closed кинув би
        # виняток вище на БУДЬ-який невідомий dot-шлях ОДНИМ проходом, до
        # злиття. Якщо дійшли сюди без винятку, усі ключі гарантовано
        # застосувались для ОБОХ шляхів — позначаємо це тут, щоб перевірка
        # "unappliedOverrideKeys" нижче не спрацювала хибно.
        foreach ($appliedOverrideKey in @($localOverrideState.Overrides.Keys)) {
            [void]$localOverrideState.Applied.Add([string]$appliedOverrideKey)
        }
    }

    # Fail-closed для overrides: ключ, що не застосувався в жодній фазі, —
    # найімовірніше опечатка в шляху або вузол, якого більше немає. Мовчазне
    # ігнорування означало б «конфіг, що бреше» — сервер працює не так, як
    # оператор налаштував.
    if ($null -ne $localOverrideState) {
        $unappliedOverrideKeys = @(
            $localOverrideState.Overrides.Keys |
                Where-Object { -not $localOverrideState.Applied.Contains([string]$_) } |
                Sort-Object
        )
        if (@($unappliedOverrideKeys).Count -gt 0) {
            throw (
                "BRAVO.local.config ('$($localOverrideState.Path)'): не вдалося застосувати ключ(і): " +
                ($unappliedOverrideKeys -join ', ') +
                ". Перевірте dot-шлях (кореневий об'єкт і проміжні вузли мають існувати в BRAVO.config)."
            )
        }

        # #154 (A2): невідомий ОСТАННІЙ сегмент приймається навмисно —
        # forward-compat для новішого Configurator, який може покласти ключ,
        # ще не описаний у схемі цієї версії комплекту. Але прийнятий такий
        # ключ нічого не робить, і доти це було невидимо: оператор, що
        # написав Limits.MinFreeSpaceGB замість Limits.MinimumFreeSpaceGB,
        # вважав поріг зміненим. Тому — попередження в лозі й запис у
        # метадані завантаження. Поведінка прийому НЕ змінюється: це
        # діагностика, а не новий fail-closed (це окреме рішення D3 у #154).
        $unknownLeafOverrideKeys = @(@($localOverrideState.UnknownLeafPaths) | Sort-Object -Unique)
        if ($unknownLeafOverrideKeys.Count -gt 0) {
            Write-Warning (
                "BRAVO.local.config ('$($localOverrideState.Path)'): ключ(і) з невідомим кінцевим сегментом " +
                "прийнято, але вони НЕ впливають на конфігурацію: " + ($unknownLeafOverrideKeys -join ', ') +
                ". Найімовірніша причина — опечатка в назві останнього сегмента; звірте її з коментарями " +
                "відповідного блоку BRAVO.config. Якщо ключ призначений новішій версії комплекту, це очікувано."
            )
        }
    }

    # #154 (B3): маркер версії відсутній — файл написаний до введення
    # версійного контракту. Приймається як v1 (інакше перше ж оновлення
    # зупинило б кожен сервер із site-файлом), але мовчати не можна:
    # доти, доки маркера немає, комплект не може вимагати семантику v2.
    # Configurator дописує маркер при наступному ж записі файлу.
    if ($null -ne $localOverrideState -and -not $localOverrideState.SchemaVersionWasDeclared) {
        Write-Warning (
            "BRAVO.local.config ('$($localOverrideState.Path)'): не оголошено " +
            "configSchemaVersion — файл трактується як версія " +
            "$($localOverrideState.EffectiveSchemaVersion) (формат до введення версійного " +
            "контракту). Маркер з'явиться автоматично при наступному записі файлу " +
            "через BRAVO Configurator; додати вручну — рядок 'configSchemaVersion = 2'."
        )
    }

    # #154 (A3/F1): дзеркало попередження вище для primary-шару.
    # Поведінка прийому НЕ змінюється — ні відмови, ні нового
    # fail-closed: суворість primary-шару лишається окремим рішенням D3.
    $ignoredPrimaryGlobalNames = @()
    if ($null -ne $primaryOverrideState) {
        $ignoredPrimaryGlobalNames = @(
            @($primaryOverrideState.DeclaredGlobalNames) |
                Where-Object { -not $primaryOverrideState.CanonicalGlobalNames.Contains([string]$_) } |
                Sort-Object -Unique
        )
        if ($ignoredPrimaryGlobalNames.Count -gt 0) {
            Write-Warning (
                "BRAVO.config ('$resolvedConfigPath'): top-level `$global:-змінна(і) " +
                ($ignoredPrimaryGlobalNames -join ', ') +
                " НЕ впливають на ефективну конфігурацію — канонічний pipeline їх не приймає й не обчислює. " +
                "Найімовірніша причина — поле застарілої версії комплекту або опечатка в назві блоку."
            )
        }
    }

    # #154 (B4): застарілий BRAVO.config перестає бути МОВЧАЗНИМ.
    # Поведінку НЕ змінено — файл і далі читається як primary-шар, бо
    # site-значення парку сьогодні живуть саме в ньому, а міграція парку
    # (B5) ще не виконана. Прибрати його зараз означало б забрати в
    # серверів їхні налаштування. Але оператор мусить бачити, ЩО САМЕ цей
    # файл змінює відносно дефолтів комплекту — інакше застарілий конфіг
    # епохи 5.2.0 роками тихо тримає сервер на старих значеннях, і ніде
    # цього не видно.
    $legacyPrimaryOverridePaths = @()
    if ($null -ne $primaryOverrideState) {
        $legacyPrimaryOverridePaths = @(@($primaryOverrideState.LegacyOverridePaths) | Sort-Object -Unique)
        if ($legacyPrimaryOverridePaths.Count -gt 0) {
            $legacyPrimaryPreview = @($legacyPrimaryOverridePaths | Select-Object -First 8)
            $legacyPrimarySuffix = ''
            if ($legacyPrimaryOverridePaths.Count -gt $legacyPrimaryPreview.Count) {
                $legacyPrimarySuffix = " (та ще $($legacyPrimaryOverridePaths.Count - $legacyPrimaryPreview.Count))"
            }
            Write-Warning (
                "BRAVO.config ('$resolvedConfigPath') перевизначає $($legacyPrimaryOverridePaths.Count) " +
                "канонічний(их) дефолт(ів) комплекту: " + ($legacyPrimaryPreview -join ', ') + $legacyPrimarySuffix +
                ". Це працює, але BRAVO.config більше не є рекомендованим місцем для site-значень: " +
                "перенесіть їх у BRAVO.local.config (deploy\Get-BRAVOConfigSiteDelta.ps1 друкує готові " +
                "dot-шляхи), після чого BRAVO.config можна прибрати — комплект працює без нього."
            )
        }
    }

    $unknownPrimaryNestedPaths = @()
    if ($null -ne $primaryOverrideState) {
        $unknownPrimaryNestedPaths = @(@($primaryOverrideState.UnknownNestedPaths) | Sort-Object -Unique)
        if ($unknownPrimaryNestedPaths.Count -gt 0) {
            Write-Warning (
                "BRAVO.config ('$resolvedConfigPath'): вкладений(і) ключ(і) " +
                ($unknownPrimaryNestedPaths -join ', ') +
                " канонічній конфігурації невідомі. Вони зливаються в ефективну конфігурацію як є, але жоден " +
                "споживач комплекту їх не читає. Звірте назву з коментарями відповідного блоку."
            )
        }
    }

    $global:BravoLocalConfigOverrideState = $null

    Assert-BravoLoadedConfiguration -RuntimeRoot $resolvedRuntimeRoot

    # Секція 5.4: фінальна перевірка ЕФЕКТИВНИХ (post-merge) значень
    # безпеки — ПІСЛЯ повного злиття (default+primary+local), ДО
    # повернення керування бізнес-операціям entrypoint-а.
    Test-BRAVOEffectiveSecurityInvariants

    $legacyScriptVersionVariable = Get-Variable `
        -Name 'ScriptVersion' `
        -Scope Global `
        -ErrorAction SilentlyContinue

    $legacyScriptVersion = $null
    $versionMatches = $null

    if ($null -ne $legacyScriptVersionVariable) {
        $legacyScriptVersion = [string]$legacyScriptVersionVariable.Value

        if ($versionMetadata.VersionFilePresent) {
            $versionMatches = [string]::Equals(
                $legacyScriptVersion,
                [string]$versionMetadata.PackageVersion,
                [System.StringComparison]::OrdinalIgnoreCase
            )

            if (-not $versionMatches) {
                Write-Warning (
                    "VERSION.json ('$($versionMetadata.PackageVersion)') і BRAVO.config " +
                    "('$legacyScriptVersion') містять різні версії пакета. " +
                    'Це тимчасово допустимо, але вказує на розсинхронізовану конфігурацію.'
                )
            }
        }
    }

    if ($versionMetadata.VersionFilePresent) {
        $global:ScriptVersion = [string]$versionMetadata.PackageVersion
        $global:ScriptDate = [string]$versionMetadata.ReleaseDate
        $global:ScriptBuildId = [string]$versionMetadata.BuildId
    }
    elseif ([string]::IsNullOrWhiteSpace($legacyScriptVersion)) {
        throw (
            'Не вдалося визначити версію пакета: відсутній VERSION.json ' +
            'і BRAVO.config не містить ScriptVersion.'
        )
    }
    else {
        $global:ScriptVersion = $legacyScriptVersion
        $global:ScriptBuildId = $null
    }

    $global:BravoVersionMetadata = $versionMetadata
    # P0 Configuration Foundation (PR C, Секція 10): Mode однозначно
    # показує композицію ефективної конфігурації для операторської
    # діагностики (BRAVO_CONFIG_TEST.ps1, dry-run тощо) — Format лишається
    # (сумісність із наявними консюмерами: BRAVO_DRY_RUN.ps1), Mode —
    # доповнення, не заміна.
    $configurationMode = if ($legacyConfigFileExists) {
        if ($null -ne $localOverrideState) { 'LegacyPrimary+Local' } else { 'LegacyPrimary' }
    } else {
        if ($null -ne $localOverrideState) { 'BuiltIn+Local' } else { 'BuiltInOnly' }
    }
    $global:BravoConfigurationMetadata = [pscustomobject]@{
        Format = $configurationFormat
        Mode = $configurationMode
        ConfigPath = $resolvedConfigPath
        ConfigRoot = $resolvedConfigRoot
        RuntimeRoot = $resolvedRuntimeRoot
        PrimaryConfigPath = $resolvedConfigPath
        PrimaryConfigPresent = $legacyConfigFileExists
        PrimaryConfigWasExplicit = $configPathWasExplicit
        # Issue #216 (Wave B): діагностика для операторів/CONFIG_TEST.
        # PrimaryConfigPresent вище — це ЕФЕКТИВНА присутність (після
        # блокування auto-detect); ці два поля показують СИРИЙ факт "файл
        # фізично лежить на диску" і "чи саме тому його проігноровано" —
        # без них зникнення файлу з ефективної конфігурації виглядало б як
        # "файлу взагалі нема", хоча він є, просто проігнорований навмисно.
        PrimaryConfigPresentOnDisk = $legacyConfigFileExistsOnDisk
        PrimaryConfigAutoDetectBlocked = $legacyPrimaryAutoDetectBlocked
        # Проігнорований BRAVO.config без BRAVO.local.config = сервер працює на
        # вбудованих дефолтах. Текст для журналів і звіту Health ($null = ні).
        LegacyConfigIgnoredWarning = if ($legacyPrimaryAutoDetectBlocked -and $null -eq $localOverrideState) {
            "BRAVO.config ('$resolvedConfigPath') проігноровано, а BRAVO.local.config відсутній: сервер працює на " +
            'вбудованих дефолтах, а не на своїх налаштуваннях. Перенесіть налаштування в BRAVO.local.config ' +
            '(інструкція: docs\BRAVO_526_TO_530_UPGRADE_NOTES.md, розділ 1); BRAVO.config залиште для відкату.'
        } else { $null }
        LocalConfigPath = if ($null -ne $localOverrideState) { [string]$localOverrideState.Path } else { $null }
        LocalConfigPresent = ($null -ne $localOverrideState)
        # Ключі з BRAVO.local.config, реально застосовані цим завантаженням
        # (порожньо = файла немає) — операторська прозорість для dry-run/діагностики.
        LocalConfigOverrides = @(
            if ($null -ne $localOverrideState) { @($localOverrideState.Applied) | Sort-Object } else { @() }
        )
        AppliedLocalOverrideKeys = @(
            if ($null -ne $localOverrideState) { @($localOverrideState.Applied) | Sort-Object } else { @() }
        )
        # Прийняті, але нерезультативні ключі: кінцевий сегмент канонічній
        # конфігурації невідомий (#154, A2). Порожньо = таких немає.
        LocalConfigUnknownLeafOverrides = @(
            if ($null -ne $localOverrideState) { @($localOverrideState.UnknownLeafPaths) | Sort-Object -Unique } else { @() }
        )
        # Оголошені BRAVO.config top-level $global:, які канонічний pipeline
        # не приймає й не обчислює (#154, A3). Порожньо = симетрія
        # дотримана або BRAVO.config відсутній.
        PrimaryConfigIgnoredGlobals = @($ignoredPrimaryGlobalNames)
        # Вкладені ключі BRAVO.config, невідомі канонічній конфігурації
        # (#154, A3/F1) — зливаються, але їх ніхто не читає.
        PrimaryConfigUnknownNestedKeys = @($unknownPrimaryNestedPaths)
        # Шляхи, де BRAVO.config реально відхиляється від канонічних
        # дефолтів (#154, B4). Порожньо = файл нічого не затінює або
        # відсутній; непорожньо = саме ці значення тримає site-файл.
        PrimaryConfigOverridesCanonicalDefaults = @($legacyPrimaryOverridePaths)
        # Версія схеми САМОГО КОМПЛЕКТУ (VERSION.json) — не плутати з
        # версією, яку оголошує site-файл (два поля нижче, #154 B3).
        ConfigSchemaVersion = [int]$versionMetadata.ConfigSchemaVersion
        # Оголошена самим BRAVO.local.config; $null = маркера немає або
        # файл відсутній.
        LocalConfigDeclaredSchemaVersion = if ($null -ne $localOverrideState) { $localOverrideState.DeclaredSchemaVersion } else { $null }
        # Версія, за якою файл фактично оброблено ($null = файла немає).
        LocalConfigEffectiveSchemaVersion = if ($null -ne $localOverrideState) { $localOverrideState.EffectiveSchemaVersion } else { $null }
        LegacyScriptVersion = $legacyScriptVersion
        LegacyScriptVersionPresent = ($null -ne $legacyScriptVersionVariable)
        PackageVersion = [string]$global:ScriptVersion
        PackageVersionMatchesLegacyConfig = $versionMatches
        ReleaseDate = [string]$global:ScriptDate
        BuildId = [string]$global:ScriptBuildId
        LoadedAt = Get-Date
    }

    if ($PassThru) {
        return [pscustomobject]@{
            Version = $global:BravoVersionMetadata
            Configuration = $global:BravoConfigurationMetadata
            BravoSettings = $global:bravoSettings
            CredentialSettings = $global:credentialSettings
            PathSettings = $global:pathSettings
            MaintenanceSettings = $global:maintenanceSettings
            ComponentSettings = $global:componentSettings
        }
    }
}
