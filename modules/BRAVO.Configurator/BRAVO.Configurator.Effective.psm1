# BRAVO.Configurator.Effective — обчислення Effective-значень через РЕАЛЬНИЙ
# canonical BRAVO_CONFIG_LOADER.ps1 (Import-BravoConfiguration), а не через
# переізобретену в GUI dependency-семантику.
#
# Design decision (docs/design/BRAVO_CONFIGURATOR_DESIGN.md §2): на момент
# написання цього модуля не було єдиної canonical чистої функції для
# SFTP/SMB/Health master-child ефективних значень — логіка була вбудована
# inline у кількох runtime-файлах. Цей модуль НЕ дублює ту логіку: він
# запускає справжній лоадер дочірнім процесом (Windows PowerShell 5.1, не
# pwsh) проти ІЗОЛЬОВАНОГО кандидатного BRAVO.local.config, і зчитує
# результат із тих самих $global:*Settings, які бачить production runtime.
# Це той самий підхід, що й production BRAVO_CONFIG_TEST.ps1 (-PassThru),
# лише розширений на повний набір груп налаштувань, потрібних UI.
#
# P0.7 reconciliation (5.2.2): canonical Get-BRAVOEffectiveStorageConfiguration
# / Get-BRAVOEffectiveSynchronizationConfiguration тепер існують
# (modules/BRAVO.Discovery), але обчислюють лише вузьку підмножину (SFTP/
# SMB.Enabled + 4 залежні поля) — не повний 138-шляховий effective config,
# який UI потребує для КОЖНОГО налаштування. Дочірньо-процесний підхід
# лишається канонічним механізмом отримання ПОВНОГО effective config;
# змінено лише перелік захоплюваних $global:-змінних нижче — додано
# 'storageEffective'/'bazaSyncEffective', щоб Model-шар читав СПРАВЖНІ
# effective-значення й DisabledReason для master-gated полів із canonical
# структур, а не з $componentSettings (який завжди RAW і НІКОЛИ не
# мутується master-ом за дизайном) напряму.
#
# Продакшн BRAVO.local.config НІКОЛИ не читається і не пишеться цим
# модулем — лише ізольований тимчасовий кандидатний файл.

Set-StrictMode -Version 2.0

$script:CapturedGlobalNames = @(
    'bravoSettings', 'credentialSettings', 'hostInformationSettings',
    'pathSettings', 'maintenanceSettings', 'componentSettings',
    'consoleSettings', 'progressSettings', 'backupConsistency',
    'smbSettings', 'sftpDirectories', 'backupMonitoring', 'schedulerSettings',
    'LogLevel', 'logRetentionDays', 'archiveRetentionDays',
    'enableArchiveDeletion', 'minimumRetainedVerifiedBackups',
    'failedArchiveRetentionDays', 'enableFailedArchiveDeletion',
    'enableOrphanTempCleanup', 'orphanTempRetentionHours',
    'enableLunchArchiveCleanup', 'lunchArchiveCleanupPath',
    'lunchArchiveRetentionMonths', 'sftpHostTemplate', 'sftpPort',
    'sftpHostKey', 'sftpConnectionTimeoutSeconds',
    'effectiveLimsRoot', 'systemLogRoot', 'backupRootPath',
    # Issue #216, сьоме коло ревю ("Keep escapable noncatalog overrides in
    # the session model"): requireAdministrator раніше НЕ захоплювався
    # тут — Get-BRAVOConfiguratorModel/Update-BRAVOConfiguratorEffective
    # не могли отримати ані DefaultValue, ані EffectiveValue для цього
    # листа взагалі (порожнє значення завжди), хоча він тепер бере участь
    # у session-preservation Model-рядку (Case C, Model.psm1). Без цього
    # захоплення неможливо довести "Effective дійсно відповідає canonical
    # loader" — ані для non-escapable (canonical default true), ані для
    # escapable-прийнятого (значення override) шляху.
    'requireAdministrator',
    # 5.2.2 reconciliation: canonical storage/synchronization effective-
    # resolvers (modules/BRAVO.Discovery). componentSettings саме по собі
    # завжди RAW (master ніколи не мутує дочірні прапорці) — тому
    # componentSettings.SFTP.ArchiveUpload/SMB.ArchiveCopy/
    # Synchronization.BAZA_APP_SFTP/BAZA_WWW_SFTP не можуть дати правильне
    # Effective-значення без цих двох структур. Захоплюємо canonical
    # результат напряму (включно з DisabledReason), а не переобчислюємо
    # master AND child самостійно.
    'storageEffective', 'bazaSyncEffective',
    # Без цього блока вікно показувало б звіт у BHub з порожніми значеннями.
    'bhubSettings'
)

function New-BRAVOConfiguratorIsolatedConfigRoot {
    <#
    .SYNOPSIS
        Створює ізольований тимчасовий каталог із копією canonical
        BRAVO.config, якщо він фізично присутній (опційний legacy-primary
        шар — P0 Configuration Foundation, Секція 8), і (опційно) кандидатним
        BRAVO.local.config — ніколи не торкається production ConfigRoot.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$RuntimeRoot,
        [Parameter(Mandatory = $true)][hashtable]$CandidateOverrides
    )

    # Issue #320 (Config V2 B7): legacy BRAVO.config поруч із RuntimeRoot НЕ
    # потрапляє в ізольований root. 5.3-runtime (усі production-entrypoint-и)
    # викликає Import-BravoConfiguration -DisallowLegacyPrimaryAutoDetect і
    # ігнорує цей файл; Configurator мусить показувати РІВНО ті effective-
    # значення, які побачить runtime, а не виконувати чужий код з файлу,
    # що лишився після Update-BRAVOServer (той не видаляє BRAVO.config).
    # Ізольований root містить лише кандидатний BRAVO.local.config (нижче) —
    # той самий built-in-only/built-in+local синтетичний шлях canonical
    # loader-а, що й на свіжому сервері без BRAVO.config. Другий захист —
    # прапорець -DisallowLegacyPrimaryAutoDetect у дочірньому скрипті
    # (Invoke-BRAVOConfiguratorEffectiveComputation): навіть якщо хтось
    # знову покладе BRAVO.config в ізольований root, loader його не виконає.
    # Явного migration-шляху тут немає свідомо: міграцію виконують
    # BRAVO_CONFIG_INTEGRATE.ps1 / deploy\Get-BRAVOConfigSiteDelta.ps1 з
    # явним -ConfigPath, а не Configurator.
    $isolatedRoot = Join-Path ([System.IO.Path]::GetTempPath()) ('BRAVO_CONFIGURATOR_EFFECTIVE_' + [Guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $isolatedRoot -Force -ErrorAction Stop | Out-Null

    if ($CandidateOverrides.Count -gt 0) {
        # #154 (B3): кандидат мусить нести ТУ САМУ версію формату, що й
        # production-файл, інакше ізольоване обчислення effective
        # відповідало б іншій версії, ніж те, що буде записано.
        Import-Module -Name (Join-Path (Split-Path -Path $PSScriptRoot -Parent) 'BRAVO.Configuration\BRAVO.Configuration.Schema.psd1') -ErrorAction Stop

        $localConfigLines = New-Object System.Collections.Generic.List[string]
        $localConfigLines.Add('@{')
        $localConfigLines.Add((Get-BRAVOConfigurationSchemaVersionDeclarationLine))
        foreach ($key in $CandidateOverrides.Keys) {
            $literalValue = ConvertTo-BRAVOConfiguratorPowerShellLiteral -Value $CandidateOverrides[$key]
            $literalKey = ConvertTo-BRAVOConfiguratorPowerShellLiteral -Value ([string]$key)
            $localConfigLines.Add("    $literalKey = $literalValue")
        }
        $localConfigLines.Add('}')
        $localConfigText = [string]::Join([Environment]::NewLine, $localConfigLines)
        [IO.File]::WriteAllText((Join-Path $isolatedRoot 'BRAVO.local.config'), $localConfigText, (New-Object System.Text.UTF8Encoding($false)))
    }

    return [pscustomobject]@{ IsolatedRoot = $isolatedRoot }
}

function ConvertTo-BRAVOConfiguratorSingleQuotedContent {
    # #307: токенізатор PowerShell вважає одинарною лапкою не лише ASCII
    # `'`, а й U+2018–U+201B (‘ ’ ‚ ‛); кожна з них закриває літерал.
    # Подвоєння тієї самої лапки — її екранування (як і
    # CodeGeneration.EscapeSingleQuotedStringContent).
    param([AllowEmptyString()][string]$Value)
    return ($Value -replace "['\u2018\u2019\u201A\u201B]", '$0$0')
}

function ConvertTo-BRAVOConfiguratorPowerShellLiteral {
    <#
    .SYNOPSIS
        Серіалізує .NET-значення в літерал data-only PowerShell hashtable
        (той самий рестрикт-мовний контракт, що й BRAVO.local.config).
    #>
    [CmdletBinding()]
    param($Value)

    if ($null -eq $Value) { return '$null' }
    if ($Value -is [bool]) { return $(if ($Value) { '$true' } else { '$false' }) }
    if ($Value -is [int] -or $Value -is [long]) { return [string]$Value }
    if ($Value -is [double] -or $Value -is [decimal] -or $Value -is [float]) { return [string]$Value }
    # Fail-closed, не мовчазний recurse (P2-фікс за результатами незалежного
    # review): hashtable/IDictionary теж [System.Collections.IEnumerable], і
    # раніше потрапляв у гілку нижче — але піпа хеш-таблиці через
    # ForEach-Object повертає ЇЇ Ж САМУ як єдиний елемент (не пари
    # ключ/значення), тому рекурсивний виклик отримував той самий $Value і
    # йшов у нескінченну рекурсію до "call depth overflow". Документований
    # контракт BRAVO.local.config — плаский 'dot.path' = скаляр|масив;
    # вкладена hashtable ніколи не мала тут з'являтись, але
    # Merge-BRAVOConfiguratorCandidateOverrides зберігає preserved
    # unknown-ключі без перевірки типу, тому явна відмова тут потрібна.
    if ($Value -is [System.Collections.IDictionary]) {
        throw "BRAVO.Configurator.Effective: неможливо серіалізувати hashtable-значення в data-only BRAVO.local.config літерал (очікується скаляр або масив скалярів)."
    }
    if ($Value -is [array] -or $Value -is [System.Collections.IEnumerable] -and $Value -isnot [string]) {
        $items = @($Value | ForEach-Object { ConvertTo-BRAVOConfiguratorPowerShellLiteral -Value $_ })
        return '@(' + [string]::Join(', ', $items) + ')'
    }
    $escaped = ConvertTo-BRAVOConfiguratorSingleQuotedContent -Value ([string]$Value)
    return "'$escaped'"
}

function Invoke-BRAVOConfiguratorEffectiveComputation {
    <#
    .SYNOPSIS
        Запускає canonical Import-BravoConfiguration дочірнім процесом
        Windows PowerShell 5.1 проти ізольованого кандидатного конфігу й
        повертає результуючі $global:*Settings як structured object.
    .DESCRIPTION
        Fail-closed: будь-яка помилка лоадера (invalid override key,
        parser error, unsupported environment) кидає виняток із повним
        stderr/stdout дочірнього процесу — не повертає частковий/
        замовчуваний результат.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$RuntimeRoot,
        [Parameter(Mandatory = $true)][hashtable]$CandidateOverrides,
        [int]$TimeoutSeconds = 120
    )

    $isolated = New-BRAVOConfiguratorIsolatedConfigRoot -RuntimeRoot $RuntimeRoot -CandidateOverrides $CandidateOverrides
    $isolatedRoot = $isolated.IsolatedRoot
    $resultJsonPath = Join-Path $isolatedRoot 'effective-result.json'
    $errorJsonPath = Join-Path $isolatedRoot 'effective-error.json'

    try {
        $childScriptPath = Join-Path $isolatedRoot 'Invoke-EffectiveChild.ps1'
        # Жоден шлях НЕ вбудовується в текст дочірнього скрипта: ні
        # $isolatedRoot/$resultJsonPath/$errorJsonPath (лежать під
        # [IO.Path]::GetTempPath(), тобто в профілі оператора, який може
        # містити кирилицю або апостроф), ні RuntimeRoot. Раніше вони йшли
        # single-quoted літералами; скрипт без BOM Windows PowerShell 5.1
        # читає в ANSI-кодовій сторінці, тож байт 0x82 кириличної «т»
        # (cp1251) ставав U+201A (типографська лапка) і ламав літерал, а
        # апостроф (O'Neil) ламав його навіть із BOM. Тепер значення
        # передаються аргументами після -File (param-блок; імена змінних — одним
        # рядком через ';'; локальна змінна в дочірньому скрипті НЕ може мати
        # ім'я param-а з точністю до регістру), а сам скрипт
        # пишеться UTF-8 З BOM.
        $childScriptLines = @(
            'param([string]$IsolatedRoot, [string]$RuntimeRoot, [string]$ResultJsonPath, [string]$ErrorJsonPath, [string]$CapturedNames)',
            'Set-StrictMode -Version 2.0',
            '$ErrorActionPreference = ''Stop''',
            'try {',
            '    . (Join-Path $RuntimeRoot ''BRAVO_CONFIG_LOADER.ps1'')',
            '    $null = Import-BravoConfiguration -ConfigRoot $IsolatedRoot -RuntimeRoot $RuntimeRoot -DisallowLegacyPrimaryAutoDetect -PassThru',
            '    $nameList = @($CapturedNames -split '';'')',
            '    $snapshot = [ordered]@{}',
            '    foreach ($name in $nameList) {',
            '        $variable = Get-Variable -Name $name -Scope Global -ErrorAction SilentlyContinue',
            '        $snapshot[$name] = $null',
            '        if ($null -ne $variable) { $snapshot[$name] = $variable.Value }',
            '    }',
            # Правило «BAZA без жодної копії» рахується тут, над справжніми
            # глобальними значеннями loader-а (зокрема discovery), а не
            # відтворюється в GUI.
            '    Import-Module -Name (Join-Path $RuntimeRoot ''modules\BRAVO.Discovery\BRAVO.Discovery.psd1'') -ErrorAction Stop',
            '    Import-Module -Name (Join-Path $RuntimeRoot ''modules\BRAVO.Configuration\BRAVO.Configuration.psd1'') -ErrorAction Stop',
            '    $snapshot[''bazaWithoutCopy''] = @(Get-BRAVOBazaComponentWithoutCopy -EffectiveSynchronization $global:bazaSyncEffective -Synchronization $global:componentSettings.Synchronization -DefaultSynchronization (Get-BRAVODefaultConfiguration).componentSettings.Synchronization -BazaWWWPresence ([string]$global:bazaWWWDetection.Presence))',
            '    $snapshot | ConvertTo-Json -Depth 12 | Set-Content -LiteralPath $ResultJsonPath -Encoding UTF8',
            '} catch {',
            '    $errorDetail = [pscustomobject]@{ Message = $_.Exception.Message; ScriptStackTrace = $_.ScriptStackTrace }',
            '    $errorDetail | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $ErrorJsonPath -Encoding UTF8',
            '    exit 1',
            '}'
        )
        [IO.File]::WriteAllText($childScriptPath, [string]::Join([Environment]::NewLine, $childScriptLines), (New-Object System.Text.UTF8Encoding($true)))

        # Start-Process -ArgumentList (масив) у PS 5.1 з'єднує елементи
        # пробілами БЕЗ лапок, тож кожне значення лапкуємо самі (CommandLineToArgvW-
        # правила): шлях зі пробілами/апострофом/кирилицею лишається одним
        # аргументом; кінцеві '\' перед закриваючою лапкою подвоюються.
        $quoteChildArgument = {
            param([string]$Value)
            '"' + ([regex]::Replace($Value, '(\\*)$', '$1$1')) + '"'
        }
        $processArgs = @('-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File', (& $quoteChildArgument $childScriptPath),
            (& $quoteChildArgument $isolatedRoot), (& $quoteChildArgument $RuntimeRoot),
            (& $quoteChildArgument $resultJsonPath), (& $quoteChildArgument $errorJsonPath),
            (& $quoteChildArgument (@($script:CapturedGlobalNames) -join ';')))
        # -Wait без обмеження в часі дав би незавершуваному canonical
        # loader-у (напр. Resolve-BRAVOInstallationDiscovery зависає на
        # недоступному WMI/службі) шанс заблокувати Configurator назавжди.
        # -PassThru (без -Wait) + WaitForExit(timeout) — реальний, а не
        # оманливий таймаут-контракт: TimeoutSeconds раніше приймався, але
        # ніколи не застосовувався (PSSA PSReviewUnusedParameter це виявив).
        $process = Start-Process -FilePath 'powershell.exe' -ArgumentList $processArgs -NoNewWindow -PassThru `
            -RedirectStandardOutput (Join-Path $isolatedRoot 'stdout.log') `
            -RedirectStandardError (Join-Path $isolatedRoot 'stderr.log')
        # Start-Process -PassThru БЕЗ -Wait: доступ до .Handle одразу після
        # старту — задокументований обхід .NET/PS-квірку, коли пізніше
        # читання .ExitCode повертає порожнє значення без цього дотику
        # (процес технічно ще не "прив'язаний" повністю до об'єкта).
        $null = $process.Handle
        $exited = $process.WaitForExit($TimeoutSeconds * 1000)
        if (-not $exited) {
            # taskkill /T (process tree) — не лише сам powershell.exe: якщо
            # canonical loader завис усередині виклику зовнішнього
            # інструменту (WMI/service query — саме той сценарій, що
            # мотивував timeout), $process.Kill() прибирає тільки батька й
            # лишає осиротілий дочірній процес (P2-фікс за результатами
            # незалежного review).
            try { & taskkill.exe /PID $process.Id /T /F 2>&1 | Out-Null } catch { <# найкраще-зусилля cleanup: процес міг уже завершитися сам між WaitForExit і цим викликом — свідомо не логуємо, кидати тут нема чим завадити fail-closed throw нижче #> }
            try { $process.Kill() } catch { <# те саме: Kill() на вже завершеному/недоступному процесі — очікувана гонитва, не помилка, яку варто діагностувати окремо від throw нижче #> }
            throw "BRAVO.Configurator.Effective: canonical loader не завершився за $TimeoutSeconds с — процес (і дерево процесів) примусово завершено (fail-closed, timeout)."
        }

        if ($process.ExitCode -ne 0 -or (Test-Path -LiteralPath $errorJsonPath -PathType Leaf)) {
            $stderrText = if (Test-Path -LiteralPath (Join-Path $isolatedRoot 'stderr.log')) { Get-Content -LiteralPath (Join-Path $isolatedRoot 'stderr.log') -Raw } else { '' }
            $errorDetailText = if (Test-Path -LiteralPath $errorJsonPath -PathType Leaf) { Get-Content -LiteralPath $errorJsonPath -Raw -Encoding UTF8 } else { '' }
            throw "BRAVO.Configurator.Effective: canonical loader завершився з помилкою (ExitCode=$($process.ExitCode)). $errorDetailText $stderrText"
        }

        if (-not (Test-Path -LiteralPath $resultJsonPath -PathType Leaf)) {
            throw 'BRAVO.Configurator.Effective: дочірній процес завершився без помилки, але результат відсутній — fail-closed.'
        }

        $resultJson = Get-Content -LiteralPath $resultJsonPath -Raw -Encoding UTF8
        $resultObject = ConvertFrom-Json -InputObject $resultJson
        return $resultObject
    }
    finally {
        # P2 (незалежне рев'ю D): -ErrorAction SilentlyContinue тут
        # свідомо, не недбало — AV lock/ще-не-звільнений handle на щойно
        # завершеному дочірньому процесі не повинні перетворювати успішний
        # Effective-результат на помилку. Рідкісний залишений
        # BRAVO_CONFIGURATOR_EFFECTIVE_*-каталог у %TEMP% — гігієнічний
        # артефакт (унікальний GUID, ніколи не використовується повторно,
        # ніякого секрету в ньому), не функціональний дефект.
        Remove-Item -LiteralPath $isolatedRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}

Export-ModuleMember -Function @(
    'New-BRAVOConfiguratorIsolatedConfigRoot',
    'ConvertTo-BRAVOConfiguratorPowerShellLiteral',
    'Invoke-BRAVOConfiguratorEffectiveComputation'
)
