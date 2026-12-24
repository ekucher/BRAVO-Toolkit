[CmdletBinding()]
param(
    [string]$RuntimeRoot = 'C:\Program Files\BRAVO-Toolkit',
    [string]$ConfigRoot,
    [string]$ConfigPath,
    [string]$OutputPath,
    [switch]$IncludeMissingInCandidate,
    # Лише перевірка BRAVO.local.config правилами цього комплекту; BRAVO.config
    # не потрібен і не виконується. Звіт називає ключі, але не значення.
    [switch]$ValidateLocalConfigOnly
)

# Інструмент дельти site-конфігурації (#154, задача B0).
#
# ЩО ВІН ВІДПОВІДАЄ: "що саме на ЦЬОМУ сервері перевизначено в BRAVO.config
# відносно канонічних дефолтів комплекту". Сьогодні цієї відповіді немає ні
# в кого: BRAVO.config епохи 5.2.0 мовчки затінює будь-яке покращення
# дефолтів, і побачити це можна лише побайтовим порівнянням двох файлів на
# 800 рядків.
#
# ЩО ВІН НІКОЛИ НЕ РОБИТЬ:
#   * не змінює жодного файлу на сервері — вивід іде в консоль, і лише за
#     явним -OutputPath записується у ВКАЗАНИЙ файл (наявний файл за цим
#     шляхом не перезаписується: скрипт відмовляє);
#   * не чіпає BRAVO.config, BRAVO.local.config і LOGS\;
#   * не виконує міграцію (це задача B5) — він готує її вхідні дані.
#
# ПОБІЧНИЙ ЕФЕКТ: щоб зчитати raw-значення, BRAVO.config доводиться
# ВИКОНАТИ (це досі PowerShell-скрипт) — тим самим canonical читачем, яким
# його виконує звичайне завантаження (Read-BRAVOLegacyPrimaryRawOverrides).
# Тому інструмент запускають окремим процесом і він нічого не повертає у
# виклик іншого скрипта.

$ErrorActionPreference = 'Stop'

# Коди завершення: 1 — загальна помилка, 2 — не прочитано BRAVO.config,
# 3 — не прочитано BRAVO.local.config. Викликач (Update-BRAVOServer.ps1) називає
# причину за кодом: текст помилки може містити значення з файлу.
$failureExitCode = 1

# Обчислювані значення, за якими комплект 5.2.x вирішує, що копіювати, звідки,
# куди і де тримати стан. 5.3 обчислює їх сам, тож правка в BRAVO.config зникла б
# мовчки. Споживачі в 5.2.6: BRAVO.Archive.Runtime (набір архівів, джерела,
# імена, BAZA, SFTP/SMB, стан), BRAVO.Maintenance.Runtime (archiveDirs,
# effectiveLimsRoot, systemLogRoot, стан відновлення), BRAVO.Health.Runtime,
# BRAVO.DataRestore.Runtime (backupRootPath, bravoDiscoveryResult),
# BRAVO.BazaSync (StateRoot), BRAVO_TASKS_INSTALL (BAZASync.Enabled).
$script:BRAVOSiteDeltaBackupScopePath = @(
    'archiveDefinitions', 'archiveDirs', 'archivePrefix', 'sourcePaths',
    'bazaAppPaths', 'bazaWWWPaths', 'bazaWWWDetection', 'bazaSyncEffective',
    'storageEffective', 'backupRootPath', 'bravoDiscoveryResult',
    'effectiveLimsRoot', 'systemLogRoot', 'stateRoot',
    'backupMonitoring.SFTP.BAZA.StateRoot', 'schedulerSettings.BAZASync.Enabled'
)

# Ключі, які комплект 5.2.x брав із BRAVO.local.config, а 5.3 обчислює сам і
# значення з файлу замінює: похідний -> первинний ('' — первинного немає).
$script:BRAVOSiteDeltaDerivedLocalKey = @{
    'backupMonitoring.InstitutionName' = 'bravoSettings.InstitutionName'
    'backupMonitoring.InstitutionCode' = 'bravoSettings.InstitutionCode'
    'backupMonitoring.NotificationProvider' = 'bravoSettings.NotificationProvider'
    'backupMonitoring.NotificationMode' = 'bravoSettings.NotificationMode'
    'backupMonitoring.NotificationCredentialTargets' = 'credentialSettings.Targets'
    'backupMonitoring.NotificationRequestTimeoutSeconds' = 'bravoSettings.NotificationRequestTimeoutSeconds'
    'backupMonitoring.NotificationRouting' = 'bravoSettings.NotificationRouting'
    'maintenanceSettings.General.ObjectName' = 'bravoSettings.InstitutionName'
    'maintenanceSettings.General.ArchivePrefix' = 'bravoSettings.ArchivePrefix'
    'schedulerSettings.Recovery.Enabled' = 'maintenanceSettings.Restore.BootRestoreMode'
    'schedulerSettings.Recovery.StartupDelayMinutes' = 'maintenanceSettings.Restore.StartupDelayMinutes'
    'schedulerSettings.Recovery.ScriptPath' = ''
    'schedulerSettings.Backup.ScriptPath' = ''
    'schedulerSettings.Maintenance.ScriptPath' = ''
    'schedulerSettings.Health.ScriptPath' = ''
    'schedulerSettings.PowerShellExecutable' = ''
    'schedulerSettings.BAZASync.Enabled' = 'componentSettings.Synchronization'
}

# У цих об'єктах комплекти різних версій мають різні пояснювальні поля, тому
# звіряються лише ті, які 5.2.6 справді читає.
$script:BRAVOSiteDeltaComparedMember = @{
    bazaWWWDetection = @('Success', 'Source', 'ServiceName')
    bravoDiscoveryResult = @('BRAVO_ROOT', 'MODEL_SOURCE', 'MODEL_PROJECT_FILE', 'BLOG_SOURCE', 'BRAVOEXCH_SOURCE', 'BAZA_APP', 'BAZA_WWW')
}

function Get-BRAVOSiteDeltaGlobalStatus {
    # Same — комплект обчислює те саме; Changed — інше; NotComputed — такої
    # змінної після розрахунку комплекту немає. Декларовані в BRAVO.config
    # значення прибрано до розрахунку, тож порівняння з самим собою неможливе.
    param([Parameter(Mandatory = $true)][string]$Name, [AllowNull()]$Value)
    $variable = Get-Variable -Name $Name -Scope Global -ErrorAction SilentlyContinue
    if ($null -eq $variable) { return 'NotComputed' }
    $computed = ConvertTo-BRAVOSiteDeltaComparable -Value $variable.Value
    if ($script:BRAVOSiteDeltaComparedMember.ContainsKey($Name) -and $computed -is [hashtable] -and $Value -is [hashtable]) {
        $computedPart = @{}
        $declaredPart = @{}
        foreach ($member in $script:BRAVOSiteDeltaComparedMember[$Name]) {
            $computedPart[$member] = [string]$computed[$member]
            $declaredPart[$member] = [string]$Value[$member]
        }
        $computed = $computedPart
        $Value = $declaredPart
    }
    $differences = @(Compare-BRAVOConfigurationGraph -ReferenceConfiguration @{ v = $computed } `
        -CandidateConfiguration @{ v = $Value } -IncludeMissingInCandidate)
    if ($differences.Count -eq 0) { return 'Same' }
    return 'Changed'
}

function ConvertTo-BRAVOSiteDeltaComparable {
    # Об'єкти й словники -> hashtable, щоб порівнювати вміст, а не посилання.
    # Заодно це знімок: наступний розрахунок комплекту його не змінить.
    param([AllowNull()]$Value, [int]$Depth = 0)
    if ($null -eq $Value -or $Value -is [string] -or $Value -is [ValueType]) { return $Value }
    if ($Depth -ge 10) { return [string]$Value }
    if ($Value -is [System.Collections.IDictionary]) {
        $copy = @{}
        foreach ($key in @($Value.Keys)) { $copy[[string]$key] = ConvertTo-BRAVOSiteDeltaComparable -Value $Value[$key] -Depth ($Depth + 1) }
        return $copy
    }
    if ($Value -is [System.Collections.IEnumerable]) {
        $items = New-Object System.Collections.Generic.List[object]
        foreach ($item in $Value) { $items.Add((ConvertTo-BRAVOSiteDeltaComparable -Value $item -Depth ($Depth + 1))) }
        return , $items.ToArray()
    }
    if ($Value -is [System.Management.Automation.PSCustomObject]) {
        $copy = @{}
        foreach ($property in $Value.PSObject.Properties) { $copy[$property.Name] = ConvertTo-BRAVOSiteDeltaComparable -Value $property.Value -Depth ($Depth + 1) }
        return $copy
    }
    return [string]$Value
}

function Add-BRAVOSiteDeltaLeafValue {
    # Розкладає вкладену форму 'pathSettings' = @{ LIMSRoot = '...' } на
    # dot-шляхи листів: 5.3 приймає її нарівні з пласкою.
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [AllowNull()]$Value,
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][hashtable]$Target
    )
    if ($Value -is [hashtable] -and $Value.Count -gt 0) {
        foreach ($childKey in @($Value.Keys)) {
            Add-BRAVOSiteDeltaLeafValue -Path "$Path.$childKey" -Value $Value[$childKey] -Target $Target
        }
        return
    }
    $Target[$Path] = $Value
}

function Invoke-BRAVOLocalConfigurationOverridePhase {
    # BRAVO.config 5.2.1+ сам викликає функцію з цим ім'ям перед розрахунком
    # шляхів. Без неї сервер, де LIMSRoot/BackupRoot задано лише в
    # BRAVO.local.config, а автовизначення їх не знаходить, не проходив би
    # порівняння взагалі. Застосовуються лише pathSettings: ці ключі однаково
    # позначаються як уже перенесені.
    param([Parameter(Mandatory = $true)]$State)
    foreach ($leafPath in @($State.Overrides.Keys)) {
        $segments = @(([string]$leafPath) -split '\.')
        if ($segments.Count -ne 2 -or $segments[0] -ne 'pathSettings') { continue }
        if ($global:pathSettings -is [hashtable]) {
            $global:pathSettings[$segments[1]] = $State.Overrides[$leafPath]
        }
    }
}

function Copy-BRAVOSiteDeltaKnownNode {
    # Копія вузла без перелічених шляхів (невідомих канонічним дефолтам).
    param(
        [Parameter(Mandatory = $true)][hashtable]$Node,
        [string]$Prefix = '',
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][string[]]$ExcludedPath
    )
    $copy = @{}
    foreach ($key in @($Node.Keys)) {
        $path = "$Prefix$key"
        if ($ExcludedPath -contains $path) { continue }
        if ($Node[$key] -is [hashtable]) {
            $copy[$key] = Copy-BRAVOSiteDeltaKnownNode -Node $Node[$key] -Prefix "$path." -ExcludedPath $ExcludedPath
        } else {
            $copy[$key] = $Node[$key]
        }
    }
    return $copy
}

function Test-BRAVOSiteDeltaDerivedValue {
    # Чи дорівнює значення тому, що комплект щойно обчислив сам. Викликати
    # після Complete-BRAVOConfigurationLoad: читає глобальні змінні процесу.
    param([Parameter(Mandatory = $true)][string]$Path, [AllowNull()]$Value)
    $segments = @($Path -split '\.')
    $variable = Get-Variable -Name $segments[0] -Scope Global -ErrorAction SilentlyContinue
    if ($null -eq $variable) { return $false }
    $node = $variable.Value
    for ($i = 1; $i -lt $segments.Count; $i++) {
        if ($node -isnot [System.Collections.IDictionary] -or -not $node.Contains($segments[$i])) { return $false }
        $node = $node[$segments[$i]]
    }
    $computed = ConvertTo-BRAVOSiteDeltaComparable -Value $node
    $declared = ConvertTo-BRAVOSiteDeltaComparable -Value $Value
    return @(Compare-BRAVOConfigurationGraph -ReferenceConfiguration @{ v = $computed } `
        -CandidateConfiguration @{ v = $declared } -IncludeMissingInCandidate).Count -eq 0
}

function Get-BRAVOInertLocalKey {
    # Ключ, який новий комплект прийме, але не застосує. $null — застосує;
    # інакше первинний ключ ('' — невідомий). discoverySettings.Sources.* є в
    # канонічних дефолтах і сюди не потрапляє.
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][hashtable]$Defaults
    )
    foreach ($derived in @($script:BRAVOSiteDeltaDerivedLocalKey.Keys)) {
        if ($Path -eq $derived -or $Path -like "$derived.*") {
            return $script:BRAVOSiteDeltaDerivedLocalKey[$derived]
        }
    }
    $segments = @($Path -split '\.')
    if ($segments.Count -lt 2) { return $null }
    $node = $Defaults
    for ($i = 0; $i -lt ($segments.Count - 1); $i++) {
        # Невідомий батьківський вузол завантажувач відхиляє сам (UnknownKey).
        if (-not $node.Contains($segments[$i]) -or $node[$segments[$i]] -isnot [hashtable]) { return $null }
        $node = $node[$segments[$i]]
    }
    if ($node.Contains($segments[$segments.Count - 1])) { return $null }
    return ''
}

function Get-BRAVOLocalConfigProblem {
    # Чи прийме цей комплект BRAVO.local.config сервера. Усі правила —
    # канонічні функції завантажувача й схеми; тут лише збір результату як
    # 'категорія|ключ'. Тексти помилок не передаються: у них бувають значення.
    param(
        [Parameter(Mandatory = $true)][string]$ConfigDirectory,
        [Parameter(Mandatory = $true)][string]$KitRoot
    )

    try {
        $state = Read-BRAVOLocalConfigurationOverrides -ConfigDirectory $ConfigDirectory -RuntimeRoot $KitRoot
    } catch {
        if ($_.Exception.Message.Contains("'configSchemaVersion'")) { return 'SchemaVersion|configSchemaVersion' }
        $line = 0
        $tokens = $null
        $parseErrors = $null
        [void][System.Management.Automation.Language.Parser]::ParseInput(
            [System.IO.File]::ReadAllText((Join-Path $ConfigDirectory 'BRAVO.local.config'), [System.Text.Encoding]::UTF8),
            [ref]$tokens, [ref]$parseErrors)
        if (@($parseErrors).Count -gt 0) { $line = @($parseErrors)[0].Extent.StartLineNumber }
        return "Unreadable|$line"
    }
    if (-not $state.Present -or $state.Overrides.Count -eq 0) { return }

    # Не порушення: папка, куди інсталятор запише завдання за цим файлом.
    $leaves = @{}
    foreach ($overridePath in @($state.Overrides.Keys)) {
        Add-BRAVOSiteDeltaLeafValue -Path ([string]$overridePath) -Value $state.Overrides[$overridePath] -Target $leaves
    }
    if ($leaves['schedulerSettings.TaskPath'] -is [string]) {
        'BRAVO_LOCAL_CONFIG_TASKPATH=' + ($leaves['schedulerSettings.TaskPath'] -replace '[\r\n]', '')
    }

    $defaults = Get-BRAVODefaultConfiguration
    $schema = Get-BRAVOConfigurationSchema -ReferenceConfiguration $defaults
    # Не порушення: лише попередження (формат старий оновлювач пропускає).
    foreach ($leafPath in @($leaves.Keys)) {
        $primary = Get-BRAVOInertLocalKey -Path ([string]$leafPath) -Defaults $defaults
        if ($null -ne $primary) {
            "BRAVO_LOCAL_CONFIG_INERT=$(([string]$leafPath) -replace '[\r\n|]', '')|$primary"
        }
    }
    foreach ($violation in @((Test-BRAVOConfigurationOverrideSchema -DotPathOverrides $state.Overrides -Schema $schema).Violations)) {
        "Type|$($violation.Path)"
    }
    foreach ($violation in @((Test-BRAVOConfigurationOverrideAuthorization -DotPathOverrides $state.Overrides -Schema $schema).Violations)) {
        if (Test-BRAVOConfigurationWeakeningEscapeHatchAllowed -Path $violation.Path) { continue }
        if ($violation.Reason -eq 'DeniedClass') { "Denied|$($violation.Path)" } else { "Value|$($violation.Path)" }
    }
    foreach ($overridePath in @($state.Overrides.Keys)) {
        try {
            [void](ConvertTo-BRAVONestedOverride -DotPathOverrides @{ $overridePath = $state.Overrides[$overridePath] } -ReferenceConfiguration $defaults)
        } catch {
            "UnknownKey|$overridePath"
        }
    }
    if ($env:BRAVO_ALLOW_WEAKENED_SECURITY -ne '1' -and $env:BRAVO_RUNTIME_INTEGRITY_MODE -ne 'Warn') {
        foreach ($leafPath in @($leaves.Keys)) {
            # requireAdministrator уже відхилено вище як заборонений ключ.
            if ($leafPath -ne 'requireAdministrator' -and
                (Test-BRAVOSecurityInvariantValueWeakened -Path $leafPath -Value $leaves[$leafPath])) { "Weakened|$leafPath" }
        }
    }
}

# Операторський інструмент: помилка має читатися одним рядком, а не
# стек-дампом PowerShell.
try {
    if (-not (Test-Path -LiteralPath $RuntimeRoot -PathType Container)) {
        throw "Не знайдено каталог комплекту: $RuntimeRoot"
    }
    $resolvedRuntimeRoot = [System.IO.Path]::GetFullPath($RuntimeRoot)

    $resolvedConfigRoot = if ([string]::IsNullOrWhiteSpace($ConfigRoot)) {
        $resolvedRuntimeRoot
    } else {
        [System.IO.Path]::GetFullPath($ConfigRoot)
    }

    $resolvedConfigPath = if ([string]::IsNullOrWhiteSpace($ConfigPath)) {
        Join-Path $resolvedConfigRoot 'BRAVO.config'
    } else {
        [System.IO.Path]::GetFullPath($ConfigPath)
    }

    if (-not $ValidateLocalConfigOnly -and -not (Test-Path -LiteralPath $resolvedConfigPath -PathType Leaf)) {
        # Відсутній BRAVO.config — не помилка комплекту (файл опційний з
        # 5.3.0), але для ЦЬОГО інструменту це порожній вхід: порівнювати
        # нема чого, і мовчазний порожній вивід оператор прочитав би як
        # "відмінностей немає".
        throw "Не знайдено BRAVO.config за шляхом '$resolvedConfigPath' — на цьому сервері site-дельти в primary-шарі немає (діють канонічні дефолти + BRAVO.local.config)."
    }

    if (-not [string]::IsNullOrWhiteSpace($OutputPath)) {
        $resolvedOutputPath = [System.IO.Path]::GetFullPath($OutputPath)
        if (Test-Path -LiteralPath $resolvedOutputPath) {
            throw "Файл '$resolvedOutputPath' уже існує — інструмент нічого не перезаписує. Вкажіть інший -OutputPath."
        }
    } else {
        $resolvedOutputPath = $null
    }

    $loaderPath = Join-Path $resolvedRuntimeRoot 'BRAVO_CONFIG_LOADER.ps1'
    if (-not (Test-Path -LiteralPath $loaderPath -PathType Leaf)) {
        throw "Не знайдено BRAVO_CONFIG_LOADER.ps1 у '$resolvedRuntimeRoot' — перевірте -RuntimeRoot."
    }
    . $loaderPath

    Import-Module -Name (Join-Path $resolvedRuntimeRoot 'modules\BRAVO.Configuration\BRAVO.Configuration.psd1') -Force -ErrorAction Stop
    Import-Module -Name (Join-Path $resolvedRuntimeRoot 'modules\BRAVO.Configuration\BRAVO.Configuration.Delta.psd1') -Force -ErrorAction Stop
    Import-Module -Name (Join-Path $resolvedRuntimeRoot 'modules\BRAVO.Configuration\BRAVO.Configuration.Schema.psd1') -ErrorAction Stop
    # Рендеринг літералів — canonical реалізація Configurator-а; другої
    # копії правил екранування в комплекті бути не повинно.
    Import-Module -Name (Join-Path $resolvedRuntimeRoot 'modules\BRAVO.Configurator\BRAVO.Configurator.Effective.psd1') -Force -ErrorAction Stop

    if ($ValidateLocalConfigOnly) {
        # Звіт іде лише у stdout. Останній рядок доводить, що перевірка дійшла
        # до кінця: без нього викликач вважає її невиконаною.
        Get-BRAVOLocalConfigProblem -ConfigDirectory $resolvedConfigRoot -KitRoot $resolvedRuntimeRoot | Sort-Object -Unique
        'BRAVO_LOCAL_CONFIG_CHECK=END'
        return
    }

    # BRAVO.config викликає Resolve-BRAVOInstallationDiscovery — модуль має
    # бути в scope ДО виконання самого config-скрипта (той самий порядок, що
    # й в Import-BravoConfiguration).
    $discoveryModulePath = Join-Path $resolvedRuntimeRoot 'modules\BRAVO.Discovery\BRAVO.Discovery.psd1'
    if (Test-Path -LiteralPath $discoveryModulePath -PathType Leaf) {
        Import-Module -Name $discoveryModulePath -Force -ErrorAction Stop
    }

    $defaultConfiguration = Get-BRAVODefaultConfiguration
    $canonicalSchema = Get-BRAVOConfigurationSchema -ReferenceConfiguration $defaultConfiguration

    # Шляхи, які вже перевизначені в BRAVO.local.config, позначаються
    # окремо: переносити їх ще раз не потрібно, а мовчки видати їх у
    # списку "додайте це в site-файл" означало б штовхати оператора до
    # дубльованого запису.
    $failureExitCode = 3
    $localOverrideState = Read-BRAVOLocalConfigurationOverrides -ConfigDirectory $resolvedConfigRoot -RuntimeRoot $resolvedRuntimeRoot
    $localLeafValues = @{}
    foreach ($localKey in @($localOverrideState.Overrides.Keys)) {
        Add-BRAVOSiteDeltaLeafValue -Path ([string]$localKey) -Value $localOverrideState.Overrides[$localKey] -Target $localLeafValues
    }
    $localOverridePaths = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    foreach ($localLeafPath in @($localLeafValues.Keys)) {
        [void]$localOverridePaths.Add([string]$localLeafPath)
    }

    $failureExitCode = 2
    $declaredGlobalNames = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    $global:BravoLocalConfigOverrideState = [pscustomobject]@{ Overrides = $localLeafValues }
    try {
        $primaryRawOverrides = Read-BRAVOLegacyPrimaryRawOverrides `
            -ConfigPath $resolvedConfigPath `
            -ConfigRoot $resolvedConfigRoot `
            -RuntimeRoot $resolvedRuntimeRoot `
            -DeclaredGlobalNameSink $declaredGlobalNames
    } finally {
        $global:BravoLocalConfigOverrideState = $null
    }
    $failureExitCode = 1

    $differences = @(Compare-BRAVOConfigurationGraph `
        -ReferenceConfiguration $defaultConfiguration `
        -CandidateConfiguration $primaryRawOverrides `
        -IncludeMissingInCandidate:$IncludeMissingInCandidate)

    # Ключ, якого немає в канонічних дефолтах, — або похідне поле, яке комплект
    # обчислює сам, або значення, змінене вручну. Розрізняє їх сам розрахунок
    # комплекту з тих самих первинних налаштувань: збіг означає похідне поле.
    # Якщо розрахунок не вдався, ключ лишається позначеним як невідомий.
    $unknownPaths = @($differences | Where-Object { $null -ne $_ -and $_.Kind -eq 'OnlyInCandidate' } | ForEach-Object { [string]$_.Path })
    # Змінні верхнього рівня поза каноном до графа вище не потрапляють узагалі,
    # тому їхні значення знімаються окремо, поки розрахунок їх не перезаписав.
    $declaredGlobals = @{}
    foreach ($globalName in $declaredGlobalNames) {
        if ($defaultConfiguration.Contains($globalName) -or $globalName -eq 'BravoLocalConfigOverrideState') { continue }
        $globalVariable = Get-Variable -Name $globalName -Scope Global -ErrorAction SilentlyContinue
        if ($null -eq $globalVariable) { continue }
        $declaredGlobals[$globalName] = ConvertTo-BRAVOSiteDeltaComparable -Value $globalVariable.Value
        Remove-Variable -Name $globalName -Scope Global -Force -ErrorAction SilentlyContinue
    }
    $derivationSucceeded = $false
    if ($unknownPaths.Count -gt 0 -or $declaredGlobals.Count -gt 0) {
        try {
            $knownOverrides = Copy-BRAVOSiteDeltaKnownNode -Node $primaryRawOverrides -ExcludedPath $unknownPaths
            # Попередження розрахунку стосуються пробного графа, не сервера.
            Complete-BRAVOConfigurationLoad -RuntimeRoot $resolvedRuntimeRoot -PrimaryOverrides $knownOverrides `
                -LocalOverrides @{} 3>$null | Out-Null
            $derivationSucceeded = $true
        } catch {
            $derivationSucceeded = $false
        }
    }

    # Issue #216 (§9 п.5): дельта раніше показувала перенесені значення без
    # позначки, що якесь з них ЗАБЛОКУЄ активацію на post-merge
    # Test-BRAVOEffectiveSecurityInvariants (BRAVO_CONFIG_LOADER.ps1) —
    # оператор дізнавався про це лише в момент фактичної спроби активації
    # (-Validate), не з самої дельти. Предикат — Test-BRAVOSecurityInvariant
    # ValueWeakened (modules\BRAVO.Configuration, вже імпортований вище) —
    # той самий canonical owner, яким Test-BRAVOEffectiveSecurityInvariants
    # перевіряє ці самі ключі, без окремої копії (`docs/engineering/architecture.md`).

    $lines = New-Object System.Collections.Generic.List[string]
    [void]$lines.Add("# BRAVO.local.config — site-дельта, згенеровано $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')")
    [void]$lines.Add("# Джерело: $resolvedConfigPath")
    [void]$lines.Add("# Комплект: $resolvedRuntimeRoot")
    [void]$lines.Add('#')
    [void]$lines.Add('# Перед перенесенням звірте кожен рядок: наявність значення в BRAVO.config')
    [void]$lines.Add('# не доводить, що воно потрібне саме цій установі — частина відмінностей')
    [void]$lines.Add('# може бути застарілою копією дефолтів попередньої версії комплекту.')
    [void]$lines.Add('#')
    [void]$lines.Add('# Фаза застосування (sftpDirectories, backupMonitoring, schedulerSettings —')
    [void]$lines.Add('# фаза 2) описана в BRAVO.local.config.example; похідні поля туди не')
    [void]$lines.Add('# переносять — перевизначають первинні.')
    [void]$lines.Add('#')
    [void]$lines.Add('# Якщо сервер ще на 5.2.x, переносьте рядки саме в пласкій формі нижче, без')
    [void]$lines.Add('# configSchemaVersion = 2 і без ключів, яких немає в 5.2.x: після відкату')
    [void]$lines.Add('# оновлення цей самий файл читатиме старий комплект.')
    [void]$lines.Add('@{')

    $emitted = 0
    $skippedLocal = 0
    $unrepresentable = 0
    $securityDenied = 0
    $notAccepted = 0
    $computedChanged = 0

    # Значення цих змінних не друкуються: перенести їх у BRAVO.local.config
    # однаково не можна. Не обчислена комплектом змінна зі списку означає, що
    # збіг не доведено, тому це теж зупинка, а не мовчазний пропуск.
    foreach ($globalName in @($declaredGlobals.Keys | Sort-Object)) {
        $globalStatus = Get-BRAVOSiteDeltaGlobalStatus -Name $globalName -Value $declaredGlobals[$globalName]
        if ($globalStatus -eq 'Same') { continue }
        if ($script:BRAVOSiteDeltaBackupScopePath -notcontains $globalName) {
            [void]$lines.Add("    # [ЗМІННА НЕ ПЕРЕНОСИТЬСЯ: новий комплект візьме власне значення] '$globalName'")
            continue
        }
        $computedChanged++
        if ($globalStatus -eq 'Changed') {
            [void]$lines.Add("    # [ЗМІНЕНО ОБЧИСЛЮВАНЕ: визначає, що і куди копіюється] '$globalName'")
        } else {
            [void]$lines.Add("    # [НЕ ЗВІРЕНО ОБЧИСЛЮВАНЕ: комплект не зміг його розрахувати] '$globalName'")
        }
    }

    foreach ($difference in $differences) {
        # Функція, що повертає порожній масив, у PowerShell не повертає
        # нічого: @(<нічого>) дає @(), але @($null) — масив з ОДНИМ
        # елементом. Явна перевірка тут коштує один рядок, а без неї
        # звернення до .Path під Set-StrictMode впало б винятком.
        if ($null -eq $difference) { continue }

        $path = [string]$difference.Path

        if ($difference.Kind -eq 'OnlyInReference') {
            [void]$lines.Add("    # [немає в BRAVO.config, діє дефолт] '$path'")
            continue
        }

        # Зміна ФОРМИ вузла (блок там, де дефолт має скаляр, або навпаки)
        # не має коректного dot-path-подання: це зміна формату конфігурації,
        # а не site-значення. Мовчки пропустити її не можна.
        if ($difference.CandidateValue -is [System.Collections.IDictionary]) {
            [void]$lines.Add("    # [УВАГА: форма вузла відрізняється від канонічної — перенесіть вручну] '$path'")
            $unrepresentable++
            continue
        }

        if ($difference.Kind -eq 'OnlyInCandidate' -and $derivationSucceeded -and
            -not $localOverridePaths.Contains($path) -and
            (Test-BRAVOSiteDeltaDerivedValue -Path $path -Value $difference.CandidateValue)) {
            [void]$lines.Add("    # [похідне поле, комплект обчислює його сам] '$path'")
            continue
        }

        if ($difference.Kind -eq 'OnlyInCandidate' -and $script:BRAVOSiteDeltaBackupScopePath -contains $path) {
            [void]$lines.Add("    # [ЗМІНЕНО ОБЧИСЛЮВАНЕ: визначає, що і куди копіюється] '$path'")
            $computedChanged++
            continue
        }

        # Явний try/catch зі змінною, а не "$literal = try { } catch { }":
        # присвоєння результату try/catch — не гарантована форма у Windows
        # PowerShell 5.1, і операторський інструмент не місце для перевірки
        # межових можливостей парсера.
        $literal = $null
        $literalFailure = $null
        try {
            $literal = ConvertTo-BRAVOConfiguratorPowerShellLiteral -Value $difference.CandidateValue
        } catch {
            $literalFailure = $_.Exception.Message
        }
        if ($null -ne $literalFailure) {
            [void]$lines.Add("    # [УВАГА: значення не серіалізується в data-only літерал] '$path': $literalFailure")
            $unrepresentable++
            continue
        }

        $marker = if ($difference.Kind -eq 'OnlyInCandidate') {
            '  # НЕВІДОМИЙ канонічним дефолтам ключ — звірте назву перед перенесенням'
        } else {
            ''
        }
        if (Test-BRAVOSecurityInvariantValueWeakened -Path $path -Value $difference.CandidateValue) {
            $marker += '  # УВАГА: заблокує активацію (Test-BRAVOEffectiveSecurityInvariants, fail-closed) без BRAVO_ALLOW_WEAKENED_SECURITY=1'
            $securityDenied++
        }

        if ($localOverridePaths.Contains($path)) {
            [void]$lines.Add("    # [уже є в BRAVO.local.config] '$path' = $literal$marker")
            $skippedLocal++
            continue
        }

        # Те, що цей комплект відхилить у BRAVO.local.config, не пропонується
        # до перенесення: рядок закоментовано, причину названо.
        if ($difference.Kind -eq 'Changed') {
            $single = @{ $path = $difference.CandidateValue }
            $refusal = $null
            foreach ($violation in @((Test-BRAVOConfigurationOverrideAuthorization -DotPathOverrides $single -Schema $canonicalSchema).Violations)) {
                # Послаблення з наявним операторським дозволом має власну
                # позначку вище (Test-BRAVOSecurityInvariantValueWeakened).
                if ($violation.WeakeningOverride -ne 'None') { continue }
                $refusal = $(if ($violation.Reason -eq 'DeniedClass') { "[НЕ ПЕРЕНОСИТИ: $($violation.Class)]" } else { '[НЕ ПРИЙМАЄТЬСЯ: значення]' })
            }
            if ($null -eq $refusal -and
                -not (Test-BRAVOConfigurationOverrideSchema -DotPathOverrides $single -Schema $canonicalSchema).IsValid) {
                $refusal = '[НЕ ПРИЙМАЄТЬСЯ: тип значення]'
            }
            if ($null -ne $refusal) {
                $shownLiteral = $(if ($literal -match '[\r\n]') { '(багаторядкове значення)' } else { $literal })
                [void]$lines.Add("    # $refusal '$path' = $shownLiteral$marker")
                $notAccepted++
                continue
            }
        }

        [void]$lines.Add("    '$path' = $literal$marker")
        $emitted++
    }

    # #158: комплект 5.2.x не застосовував discoverySettings із
    # BRAVO.local.config (автовизначення вже відбулося), а 5.3 застосовує.
    # Різні значення означають інший каталог джерел після оновлення.
    $primaryDiscovery = @{}
    if ($primaryRawOverrides.Contains('discoverySettings')) {
        Add-BRAVOSiteDeltaLeafValue -Path 'discoverySettings' -Value $primaryRawOverrides['discoverySettings'] -Target $primaryDiscovery
    }
    foreach ($discoveryPath in @($localLeafValues.Keys | Sort-Object)) {
        if ($discoveryPath -notlike 'discoverySettings.*' -or -not $canonicalSchema.Contains($discoveryPath)) { continue }
        $localValue = ([string]$localLeafValues[$discoveryPath]).Trim()
        $primaryValue = ''
        if ($primaryDiscovery.ContainsKey($discoveryPath)) { $primaryValue = ([string]$primaryDiscovery[$discoveryPath]).Trim() }
        if ($localValue.TrimEnd('\') -ieq $primaryValue.TrimEnd('\')) { continue }
        $shown = @(foreach ($value in @($primaryValue, $localValue)) {
            if ($value -eq '') { '(auto)' } else { "'" + ($value -replace '[\r\n]', ' ') + "'" }
        })
        [void]$lines.Add("    # [РОЗБІЖНІСТЬ DISCOVERY] '$discoveryPath': BRAVO.config = $($shown[0]), BRAVO.local.config = $($shown[1])")
    }

    [void]$lines.Add('}')

    $text = [string]::Join([Environment]::NewLine, $lines.ToArray())
    Write-Output $text

    Write-Output ''
    Write-Output "[INFO] Відмінностей до перенесення: $emitted"
    Write-Output "[INFO] Уже є в BRAVO.local.config: $skippedLocal"
    if ($notAccepted -gt 0) {
        Write-Output "[WARN] Комплект не прийме в BRAVO.local.config: $notAccepted — причину названо в дельті вище"
    }
    if ($computedChanged -gt 0) {
        Write-Output "[WARN] Обчислювані значення, які визначають, що і куди копіюється, відрізняються від розрахунку комплекту: $computedChanged"
    }
    if ($unrepresentable -gt 0) {
        Write-Output "[WARN] Потребують ручного перенесення: $unrepresentable"
    }
    if ($securityDenied -gt 0) {
        Write-Output "[WARN] Заблокують активацію (Test-BRAVOEffectiveSecurityInvariants): $securityDenied — позначено в дельті вище"
    }

    if ($null -ne $resolvedOutputPath) {
        Set-Content -LiteralPath $resolvedOutputPath -Value $text -Encoding UTF8 -ErrorAction Stop
        Write-Output "[INFO] Записано: $resolvedOutputPath"
    }
} catch {
    # $ErrorActionPreference скидається ДО Write-Error: при 'Stop' сам
    # Write-Error кинув би виняток і exit 1 нижче ніколи б не виконався —
    # оператор отримав би стек-дамп замість коду завершення.
    $ErrorActionPreference = 'Continue'
    Write-Error $_.Exception.Message
    exit $failureExitCode
}
