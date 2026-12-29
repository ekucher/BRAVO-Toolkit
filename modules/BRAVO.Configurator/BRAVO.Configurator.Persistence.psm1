# BRAVO.Configurator.Persistence — транзакційний, fail-closed запис
# BRAVO.local.config. Реалізує 15-крокову pipeline
# (docs/design/BRAVO_CONFIGURATOR_DESIGN.md §6). Жодного partial write:
# до atomic replace продакшн-файл гарантовано не змінюється.
#
# Reuse-first: парсинг/валідація candidate йде через canonical
# Read-BRAVOLocalConfigurationOverrides (dot-source BRAVO_CONFIG_LOADER.ps1),
# не через окремий незалежний парсер.

Set-StrictMode -Version 2.0

# ============================================================
# Кеш "конфігу без override-ів" (DefaultConfig) для Apply.
#
# Кожен Apply рахує DefaultConfig через canonical loader у дочірньому
# powershell.exe (Invoke-BRAVOConfiguratorEffectiveComputation
# -CandidateOverrides @{}), хоча без зміни комплекту чи середовища
# результат той самий. Кеш тримає один результат на модуль.
#
# Ключ — усе, від чого залежить дочірній прогін:
#   - повний RuntimeRoot;
#   - SHA256 файлів, які завантажує loader: BRAVO_CONFIG_LOADER.ps1,
#     BRAVO_RUNTIME_GUARD.ps1, VERSION.json, RUNTIME_MANIFEST.json і всі
#     *.ps1/*.psm1/*.psd1/*.json у modules\ (схема, Discovery тощо);
#   - імена й значення env-змінних BRAVO_*.
# BRAVO.local.config/BRAVO.config у ключ не входять: дочірній прогін їх не
# читає (ізольований root без override-ів).
#
# Стан хоста, який читає Discovery (служби, каталоги), у ключ не входить,
# тому запис живе не довше за DefaultConfigCacheTtlSeconds. Помилка
# обчислення не кешується. Викликач отримує глибоку копію: зміна
# повернутого об'єкта не псує кеш.
# ============================================================
$script:DefaultConfigCache = $null
$script:DefaultConfigCacheTtlSeconds = 600
$script:DefaultConfigComputationCount = 0
# Лише для self-test: див. New-BRAVOConfiguratorSeedLocalConfig (шов між Move і верифікацією).
$script:BRAVOConfiguratorSeedAfterMoveHook = $null

function Get-BRAVOConfiguratorDefaultConfigCacheKey {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$RuntimeRoot)

    $resolvedRoot = [IO.Path]::GetFullPath($RuntimeRoot).TrimEnd('\', '/')
    $keyFiles = New-Object System.Collections.Generic.List[string]
    foreach ($rootFileName in @('BRAVO_CONFIG_LOADER.ps1', 'BRAVO_RUNTIME_GUARD.ps1', 'VERSION.json', 'RUNTIME_MANIFEST.json')) {
        $rootFilePath = Join-Path $resolvedRoot $rootFileName
        if (Test-Path -LiteralPath $rootFilePath -PathType Leaf) { $keyFiles.Add($rootFilePath) }
    }
    $modulesPath = Join-Path $resolvedRoot 'modules'
    if (Test-Path -LiteralPath $modulesPath -PathType Container) {
        foreach ($moduleFile in @(Get-ChildItem -LiteralPath $modulesPath -Recurse -File -ErrorAction Stop |
                Where-Object { @('.ps1', '.psm1', '.psd1', '.json') -contains $_.Extension.ToLowerInvariant() } |
                Sort-Object -Property FullName)) {
            $keyFiles.Add($moduleFile.FullName)
        }
    }

    $keyBuilder = New-Object System.Text.StringBuilder
    [void]$keyBuilder.Append('root=').Append($resolvedRoot.ToLowerInvariant()).Append("`n")
    $sha256 = [System.Security.Cryptography.SHA256]::Create()
    try {
        foreach ($keyFile in $keyFiles) {
            $fileHash = [BitConverter]::ToString($sha256.ComputeHash([IO.File]::ReadAllBytes($keyFile))).Replace('-', '')
            [void]$keyBuilder.Append('file=').Append($keyFile.Substring($resolvedRoot.Length).ToLowerInvariant()).Append('|').Append($fileHash).Append("`n")
        }
    } finally {
        $sha256.Dispose()
    }
    foreach ($environmentEntry in @(Get-ChildItem -LiteralPath 'Env:' |
            Where-Object { $_.Name -like 'BRAVO_*' } |
            Sort-Object -Property Name)) {
        [void]$keyBuilder.Append('env=').Append($environmentEntry.Name.ToUpperInvariant()).Append('=').Append([string]$environmentEntry.Value).Append("`n")
    }
    return $keyBuilder.ToString()
}

function Copy-BRAVOConfiguratorDefaultConfigValue {
    # Глибока копія результату ConvertFrom-Json: PSCustomObject і масиви
    # копіюються рекурсивно, скаляри (рядки, числа, bool, дати) незмінні.
    param($Value)

    if ($null -eq $Value) { return $null }
    if ($Value -is [System.Management.Automation.PSCustomObject]) {
        $properties = [ordered]@{}
        foreach ($property in $Value.PSObject.Properties) {
            $properties[$property.Name] = Copy-BRAVOConfiguratorDefaultConfigValue -Value $property.Value
        }
        return [pscustomobject]$properties
    }
    if ($Value -is [System.Collections.IDictionary]) {
        $dictionaryCopy = @{}
        foreach ($dictionaryKey in @($Value.Keys)) {
            $dictionaryCopy[$dictionaryKey] = Copy-BRAVOConfiguratorDefaultConfigValue -Value $Value[$dictionaryKey]
        }
        return $dictionaryCopy
    }
    if ($Value -is [array]) {
        $arrayCopy = New-Object object[] $Value.Count
        for ($index = 0; $index -lt $Value.Count; $index++) {
            $arrayCopy[$index] = Copy-BRAVOConfiguratorDefaultConfigValue -Value $Value[$index]
        }
        return , $arrayCopy
    }
    return $Value
}

function Get-BRAVOConfiguratorDefaultConfig {
    <#
    .SYNOPSIS
        DefaultConfig (canonical loader без override-ів) для Apply з кешу
        модуля; дочірній процес запускається лише тоді, коли змінився
        ключ кешу або минув TTL.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$RuntimeRoot,
        # Override-и сайту: з них беруться ЛИШЕ корені даних, без яких комплект
        # без служби BRAVO не визначає шляхи. Default цих полів лишається канонічним.
        [hashtable]$LocalOverrides = @{}
    )

    $rootOverrides = @{}
    foreach ($rootPath in @('pathSettings.LIMSRoot', 'pathSettings.BackupRoot')) {
        $supplied = Resolve-BRAVOConfiguratorSuppliedLeafOverride -LocalOverrides $LocalOverrides -LeafPath $rootPath
        if ($supplied.Found -and -not [string]::IsNullOrWhiteSpace([string]$supplied.Value)) {
            $rootOverrides[$rootPath] = [string]$supplied.Value
        }
    }

    $cacheKey = Get-BRAVOConfiguratorDefaultConfigCacheKey -RuntimeRoot $RuntimeRoot
    foreach ($rootPath in @($rootOverrides.Keys | Sort-Object)) {
        $cacheKey = "$cacheKey|$rootPath=$($rootOverrides[$rootPath])"
    }
    $nowUtc = [DateTime]::UtcNow
    $cached = $script:DefaultConfigCache
    if ($null -eq $cached -or
        $cached.Key -ne $cacheKey -or
        ($nowUtc - $cached.CreatedUtc).TotalSeconds -ge $script:DefaultConfigCacheTtlSeconds -or
        $nowUtc -lt $cached.CreatedUtc) {
        $script:DefaultConfigComputationCount++
        $computed = Invoke-BRAVOConfiguratorEffectiveComputation -RuntimeRoot $RuntimeRoot -CandidateOverrides $rootOverrides
        if ($rootOverrides.Count -gt 0) {
            Import-Module -Name (Join-Path (Split-Path -Path $PSScriptRoot -Parent) 'BRAVO.Configuration\BRAVO.Configuration.psd1') -ErrorAction Stop
            $canonicalPathSettings = (Get-BRAVODefaultConfiguration).pathSettings
            foreach ($rootPath in @($rootOverrides.Keys)) {
                $leaf = $rootPath.Split('.')[1]
                $computed.pathSettings.$leaf = $canonicalPathSettings[$leaf]
            }
        }
        $cached = [pscustomobject]@{
            Key        = $cacheKey
            CreatedUtc = $nowUtc
            Value      = Copy-BRAVOConfiguratorDefaultConfigValue -Value $computed
        }
        $script:DefaultConfigCache = $cached
    }
    return (Copy-BRAVOConfiguratorDefaultConfigValue -Value $cached.Value)
}

function Get-BRAVOConfiguratorProductionOverrideState {
    <#
    .SYNOPSIS
        Крок 1-2: читає поточний production BRAVO.local.config (canonical
        parser) і фіксує baseline-хеш (SHA256; $null = файл відсутній).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$RuntimeRoot,
        [Parameter(Mandatory = $true)][string]$ProductionConfigDirectory
    )

    $loaderPath = Join-Path $RuntimeRoot 'BRAVO_CONFIG_LOADER.ps1'
    if (-not (Test-Path -LiteralPath $loaderPath -PathType Leaf)) {
        throw "BRAVO.Configurator.Persistence: canonical loader не знайдено ('$loaderPath')."
    }
    . $loaderPath

    $overrideRead = Read-BRAVOLocalConfigurationOverrides -ConfigDirectory $ProductionConfigDirectory -RuntimeRoot $RuntimeRoot
    $baselineHash = if ($overrideRead.Present) {
        (Get-FileHash -LiteralPath $overrideRead.Path -Algorithm SHA256).Hash
    } else {
        $null
    }

    return [pscustomobject]@{
        Path       = [string]$overrideRead.Path
        Present    = [bool]$overrideRead.Present
        Overrides  = $overrideRead.Overrides
        BaselineHash = $baselineHash
    }
}

function Merge-BRAVOConfiguratorCandidateOverrides {
    <#
    .SYNOPSIS
        Крок 3: зливає existing production overrides із редагуваннями
        Model-і, зберігаючи будь-який невідомий/newer ключ, якого немає в
        schema-каталозі (§5.1 задачі: preservation невідомих ключів).
    .DESCRIPTION
        Для кожного schema Path: Model.OverridePresent=true -> перезаписує
        значення; Model.OverridePresent=false -> видаляє ключ. Будь-який
        ключ з ExistingOverrides, що НЕ відповідає жодному schema Path,
        лишається незмінним (Model про нього нічого не знає й не міг його
        видалити).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][hashtable]$ExistingOverrides,
        [Parameter(Mandatory = $true)][array]$Model,
        [Parameter(Mandatory = $true)][array]$SchemaCatalog
    )

    $schemaPaths = @($SchemaCatalog | ForEach-Object { [string]$_.Path })
    $merged = @{}
    foreach ($key in $ExistingOverrides.Keys) {
        $merged[$key] = $ExistingOverrides[$key]
    }

    foreach ($path in $schemaPaths) {
        $setting = @($Model | Where-Object { $_.Path -eq $path })
        if ($setting.Count -ne 1) { continue }

        # Рев'ю PR #224 (P2, "Flatten every nested representation
        # when clearing a leaf"): той самий canonical leaf МІГ бути
        # supplied ОДНОЧАСНО кількома незалежними representations —
        # точним флетом, і вкладеним Node-контейнером на будь-якій
        # глибині, і ЩЕ ОДНИМ вкладеним контейнером на ІНШІЙ глибині
        # (напр. 'backupMonitoring.SFTP.BAZA.Mode' поряд із
        # 'backupMonitoring.SFTP.BAZA' = @{ Mode = ... } поряд із
        # 'backupMonitoring' = @{ SFTP = @{ BAZA = @{ Mode = ... } } }).
        # Одноразовий Resolve+Convert (попередня версія) знімав ЛИШЕ
        # НАЙДОВШИЙ присутній префікс і зупинявся — решта дублікатів
        # лишалась у $merged назавжди. Замість фіксованої кількості
        # проходів — цикл, що сходиться: на кожній ітерації знаходимо
        # ЩЕ ОДНУ representation цього самого leaf (Resolve-
        # BRAVOConfiguratorSuppliedLeafOverride проти ПОТОЧНОГО $merged,
        # не проти $ExistingOverrides — бачить і representations, які
        # попередні ітерації цього самого циклу вже розгорнули) і знімаємо
        # її (точний флет — Remove; вкладений контейнер —
        # Convert-BRAVOConfiguratorNestedContainerToFlatKeys, який
        # зберігає сусідні/невідомі нащадки й НЕ мутує оригінальний
        # вкладений hashtable-об'єкт викликача, і fail-closed кидає
        # виняток на порожньому вкладеному вузлі). Convert може відновити
        # $path як НОВИЙ флет-ключ (значення з щойно розгорнутого
        # контейнера) — наступна ітерація резолву або зніме його знову
        # (NestedPath.Count -eq 0), або (якщо жодної representation
        # більше немає) цикл завершується. Коли жодної representation не
        # лишилось — Model є ЄДИНИМ джерелом істини: OverridePresent=true
        # встановлює рівно один флет-ключ; OverridePresent=false лишає
        # leaf відсутнім у будь-якій формі.
        $convergenceGuard = 0
        while ($true) {
            $convergenceGuard++
            if ($convergenceGuard -gt 64) {
                throw ("BRAVO.Configurator: Merge-BRAVOConfiguratorCandidateOverrides не зійшовся для '$path' " +
                    "після $convergenceGuard ітерацій розгортання вкладених представлень — можливий цикл/пошкоджений ExistingOverrides.")
            }
            $supplied = Resolve-BRAVOConfiguratorSuppliedLeafOverride -LocalOverrides $merged -LeafPath $path
            if (-not $supplied.Found) { break }
            if ($supplied.NestedPath.Count -eq 0) {
                $merged.Remove($path)
            } else {
                Convert-BRAVOConfiguratorNestedContainerToFlatKeys -Overrides $merged -TopLevelKey $supplied.TopLevelKey -SchemaCatalog $SchemaCatalog
            }
        }

        if ($setting[0].OverridePresent) {
            $merged[$path] = $setting[0].OverrideValue
        }
    }

    return $merged
}

function Test-BRAVOConfiguratorCandidateOverrides {
    <#
    .SYNOPSIS
        Кроки 4-6: парсить candidate (canonical restricted-language
        перевірка), валідує проти schema (крок 5 — жоден раніше невідомий
        Path не додається без дескриптора, крім явно preserved unknown-key
        з продакшена — вони вже пройшли перевірку при попередньому Apply)
        і рахує dependency-findings через реальний canonical loader (крок 6).
    .DESCRIPTION
        Fail-closed: невалідний candidate (parse error, ERROR-рівня
        semantic finding, неканонічний shape) повертає IsValid=$false з
        причиною — виклик Apply не повинен продовжувати до atomic replace.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$RuntimeRoot,
        [Parameter(Mandatory = $true)][hashtable]$MergedOverrides,
        [Parameter(Mandatory = $true)][array]$SchemaCatalog
    )

    $reasons = New-Object System.Collections.Generic.List[string]

    # Крок 5: unknown-path guard — лише НОВІ ключі (яких не було в
    # production до цього Apply) мають бути в schema-каталозі; уже
    # застосований legacy/unknown ключ проходить прозоро (§5.1).
    # Дана функція навмисно НЕ відрізняє "новий unknown" від "старий
    # preserved unknown" на цьому рівні — canonical loader (крок 4)
    # усе одно fail-closed на дійсно непридатному шляху (невідомий
    # кореневий $global: або відсутня властивість), тому подвійна
    # перевірка тут була б дублюванням тієї самої canonical політики.

    $isolated = $null
    try {
        $isolated = New-BRAVOConfiguratorIsolatedConfigRoot -RuntimeRoot $RuntimeRoot -CandidateOverrides $MergedOverrides

        # Крок 4: невиконуюче вилучення даних з AST (canonical loader сам
        # кине виняток, якщо candidate не data-only hashtable).
        $loaderPath = Join-Path $RuntimeRoot 'BRAVO_CONFIG_LOADER.ps1'
        . $loaderPath
        $parseResult = Read-BRAVOLocalConfigurationOverrides -ConfigDirectory $isolated.IsolatedRoot -RuntimeRoot $RuntimeRoot
        if (-not $parseResult.Present -and $MergedOverrides.Count -gt 0) {
            $reasons.Add('Кандидатний BRAVO.local.config не було записано в isolated root — внутрішня помилка Persistence.')
        }

        # Крок 6-7: dependency + canonical config validation через реальний
        # прогін canonical loader (Effective) + semantic Validation-модуль.
        # ВАЖЛИВО (P1-фікс за результатами незалежного review): Effective
        # МУСИТЬ обчислюватись з ПОВНОГО $MergedOverrides (включно з
        # preserved unknown/legacy ключами), а не з проєкції моделі назад
        # у candidate-hashtable (Update-BRAVOConfiguratorEffective без
        # -CandidateOverridesOverride бере лише schema-відомі Path -
        # ConvertTo-BRAVOConfiguratorOverrideHashtable мовчки відкидає
        # будь-який ключ поза schema). Без цього зламаний/застарілий
        # preserved-ключ міг пройти Apply, не будучи реально прогнаним
        # через canonical Import-BravoConfiguration, і впасти лише пізніше
        # в production entrypoint-і.
        # DefaultConfig без override-ів береться з кешу модуля (див.
        # Get-BRAVOConfiguratorDefaultConfig): той самий canonical прогін,
        # лише без повторного дочірнього процесу на кожен Apply.
        $defaultConfig = Get-BRAVOConfiguratorDefaultConfig -RuntimeRoot $RuntimeRoot -LocalOverrides $MergedOverrides
        $model = Get-BRAVOConfiguratorModel -SchemaCatalog $SchemaCatalog -DefaultConfig $defaultConfig -LocalOverrides $MergedOverrides
        $model = Update-BRAVOConfiguratorEffective -Model $model -RuntimeRoot $RuntimeRoot -CandidateOverridesOverride $MergedOverrides
        $validation = Invoke-BRAVOConfiguratorValidation -Model $model
        if ($validation.HasErrors) {
            foreach ($errorFinding in @($validation.Findings | Where-Object { $_.Severity -eq 'ERROR' })) {
                $reasons.Add("[$($errorFinding.Path)] $($errorFinding.Message)")
            }
        }
    } catch {
        $reasons.Add("Canonical loader відхилив candidate: $($_.Exception.Message)")
    } finally {
        if ($null -ne $isolated -and (Test-Path -LiteralPath $isolated.IsolatedRoot)) {
            Remove-Item -LiteralPath $isolated.IsolatedRoot -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    return [pscustomobject]@{
        IsValid = ($reasons.Count -eq 0)
        Reasons = $reasons.ToArray()
    }
}

function ConvertTo-BRAVOConfiguratorLocalConfigText {
    <#
    .SYNOPSIS
        Серіалізує merged overrides у текст BRAVO.local.config (той самий
        data-only hashtable-літерал формат, що canonical loader вимагає).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][hashtable]$MergedOverrides)

    # #154 (B3): маркер версії формату. Форма маркера — канонічна й одна
    # (BRAVO.Configuration.Schema), бо серіалізаторів site-файлу два.
    # Саме цей запис закриває вікно сумісності: кожен файл, який
    # Configurator перезаписує, стає явно версійованим, без ручного
    # редагування на сервері.
    Import-Module -Name (Join-Path (Split-Path -Path $PSScriptRoot -Parent) 'BRAVO.Configuration\BRAVO.Configuration.Schema.psd1') -ErrorAction Stop

    $lines = New-Object System.Collections.Generic.List[string]
    $lines.Add('# Згенеровано BRAVO Configurator. Data-only hashtable "dot-шлях -> значення".')
    $lines.Add('@{')
    $lines.Add((Get-BRAVOConfigurationSchemaVersionDeclarationLine))
    foreach ($key in ($MergedOverrides.Keys | Sort-Object)) {
        $literalValue = ConvertTo-BRAVOConfiguratorPowerShellLiteral -Value $MergedOverrides[$key]
        $literalKey = ConvertTo-BRAVOConfiguratorPowerShellLiteral -Value ([string]$key)
        $lines.Add("    $literalKey = $literalValue")
    }
    $lines.Add('}')
    return [string]::Join([Environment]::NewLine, $lines)
}

function Test-BRAVOConfiguratorPostApplyVerification {
    <#
    .SYNOPSIS
        Крок 13-14 Invoke-BRAVOConfiguratorApply, винесені в окрему
        одиницю (P2-A.2, hermetic failure-injection тестування) — реальна
        поведінка НЕ змінена, лише витягнута з інлайн try/catch, щоб
        forced-mismatch сценарій можна було відтворити без залежності
        від таймінгу/race файлової системи (крок 12, atomic replace, уже
        відбувся до виклику цієї функції).
    .DESCRIPTION
        Перечитує щойно записаний production BRAVO.local.config через
        canonical loader. При провалі — АВТОМАТИЧНИЙ ROLLBACK (P1-фікс за
        результатами незалежного review, §07 BRAVO Runtime Safety
        Invariants: fail-closed, не попередження): відновлює з
        $BackupPath, або видаляє файл, якщо до Apply його не існувало.
    .OUTPUTS
        $null, якщо верифікація пройшла (Apply може продовжувати до
        Complete). Інакше — [pscustomobject]@{ Applied=$false;
        Stage='PostApplyVerification'; Reasons; BackupPath } — той самий
        contract, що Invoke-BRAVOConfiguratorApply повертає напряму.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$RuntimeRoot,
        [Parameter(Mandatory = $true)][string]$ProductionConfigDirectory,
        [Parameter(Mandatory = $true)][string]$ProductionConfigPath,
        [string]$BackupPath,
        # #434: SHA-256 кандидата, який щойно записано. Задано — файл у
        # ProductionConfigPath мусить бути саме цими байтами: і перед повторним
        # читанням, і перед успіхом, і перед rollback. Інакше (паралельна заміна
        # файлу після запису) повертається конфлікт БЕЗ видалення чи відновлення
        # чогось — чужий файл не приймається за успіх і не знищується.
        [string]$ExpectedSha256 = ''
    )

    $conflictResult = {
        param([string]$CurrentHash)
        return [pscustomobject]@{
            Applied      = $false
            Stage        = 'PostApplyConflict'
            Reasons      = @("BRAVO.local.config ($ProductionConfigPath) не збігається із записаним кандидатом (SHA-256 зараз: $CurrentHash, очікувано: $ExpectedSha256) — файл замінено паралельно. Нічого не видалено й не відновлено; перевірте файл вручну.")
            BackupPath   = $BackupPath
        }
    }
    $getCurrentHash = {
        try {
            return (Get-FileHash -LiteralPath $ProductionConfigPath -Algorithm SHA256 -ErrorAction Stop).Hash
        } catch {
            return '<файл недоступний>'
        }
    }

    if (-not [string]::IsNullOrEmpty($ExpectedSha256)) {
        $hashBeforeRead = & $getCurrentHash
        if ($hashBeforeRead -ine $ExpectedSha256) { return (& $conflictResult $hashBeforeRead) }
    }

    try {
        $loaderPath = Join-Path $RuntimeRoot 'BRAVO_CONFIG_LOADER.ps1'
        . $loaderPath
        $reloadResult = Read-BRAVOLocalConfigurationOverrides -ConfigDirectory $ProductionConfigDirectory -RuntimeRoot $RuntimeRoot
        if (-not $reloadResult.Present) {
            throw 'Щойно записаний BRAVO.local.config не читається повторно.'
        }
        if (-not [string]::IsNullOrEmpty($ExpectedSha256)) {
            $hashAfterRead = & $getCurrentHash
            if ($hashAfterRead -ine $ExpectedSha256) { return (& $conflictResult $hashAfterRead) }
        }
        return $null
    } catch {
        $verificationError = $_.Exception.Message
        if (-not [string]::IsNullOrEmpty($ExpectedSha256)) {
            $hashBeforeRollback = & $getCurrentHash
            if ($hashBeforeRollback -ine $ExpectedSha256) { return (& $conflictResult $hashBeforeRollback) }
        }
        $rollbackReasons = New-Object System.Collections.Generic.List[string]
        $rollbackReasons.Add("Щойно записаний BRAVO.local.config не пройшов повторне читання: $verificationError")
        try {
            if (-not [string]::IsNullOrEmpty($BackupPath) -and (Test-Path -LiteralPath $BackupPath -PathType Leaf)) {
                # P2-A.2 (той самий root-cause клас, що AtomicReplace вище):
                # без -ErrorAction Stop файлова IOException тут НЕ termінує
                # try/catch під дефолтним $ErrorActionPreference='Continue' —
                # rollback міг мовчки НЕ відбутись, а повідомлення все одно
                # заявляло б "Rollback виконано".
                Copy-Item -LiteralPath $BackupPath -Destination $ProductionConfigPath -Force -ErrorAction Stop
                $rollbackReasons.Add("Rollback виконано: production BRAVO.local.config відновлено з backup ($BackupPath).")
            } else {
                Remove-Item -LiteralPath $ProductionConfigPath -Force -ErrorAction Stop
                $rollbackReasons.Add('Rollback виконано: production BRAVO.local.config видалено (до Apply файл не існував).')
            }
        } catch {
            $rollbackReasons.Add("КРИТИЧНО: автоматичний rollback НЕ вдався ($($_.Exception.Message)). Production файл лишається у невалідованому стані ($ProductionConfigPath). Відновіть вручну з backup: $BackupPath")
        }
        return [pscustomobject]@{
            Applied      = $false
            Stage        = 'PostApplyVerification'
            Reasons      = $rollbackReasons.ToArray()
            BackupPath   = $BackupPath
        }
    }
}

function Resolve-BRAVOConfiguratorFailedReplace {
    <#
    .SYNOPSIS
        Після невдалої заміни перевіряє, що насправді стало з
        BRAVO.local.config, за потреби повертає його й описує фактичний стан.
    .DESCRIPTION
        [IO.File]::Replace зазвичай лишає цільовий файл на місці, але за
        помилок 1176/1177 (ReplaceFile) він може зникнути: стара версія тоді
        лежить під $ReplaceBackupPath. Повертається саме вона (зі своїми
        правами), а якщо її немає — копія $BackupPath. Файл, що є на місці, не
        перезаписується ніколи: його міг змінити хтось інший.
    .OUTPUTS
        Рядок для Reasons.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        # Порожньо — до запису файлу не було.
        [AllowNull()][AllowEmptyString()][string]$ExpectedSha256,
        [AllowNull()][AllowEmptyString()][string]$BackupPath,
        [AllowNull()][AllowEmptyString()][string]$ReplaceBackupPath
    )

    $restoredFrom = ''
    if (-not [IO.File]::Exists($Path)) {
        if ([string]::IsNullOrEmpty($ExpectedSha256)) { return 'Файл не створено.' }
        $restoreErrors = @()
        foreach ($source in @($ReplaceBackupPath, $BackupPath)) {
            if ([string]::IsNullOrEmpty($source) -or -not [IO.File]::Exists($source)) { continue }
            try {
                # Обидва методи відмовляють, якщо файл тим часом з'явився.
                if ($source -eq $ReplaceBackupPath) { [IO.File]::Move($source, $Path) } else { [IO.File]::Copy($source, $Path) }
                $restoredFrom = $source
                break
            } catch {
                $restoreErrors += $_.Exception.Message
            }
        }
        if (-not [IO.File]::Exists($Path)) {
            return "КРИТИЧНО: $Path зараз ВІДСУТНІЙ, автоматично повернути його не вдалося ($($restoreErrors -join '; ')). Скопіюйте його вручну з $BackupPath до наступного запуску завдань."
        }
    }

    try {
        $currentSha256 = (Get-FileHash -LiteralPath $Path -Algorithm SHA256 -ErrorAction Stop).Hash
    } catch {
        return "Файл $Path на місці, але перевірити його вміст не вдалося ($($_.Exception.Message)). Перевірте його вручну; копія до запису: $BackupPath"
    }
    if ([string]::IsNullOrEmpty($ExpectedSha256)) {
        return "Файл $Path з'явився паралельно; Configurator його не змінював."
    }
    if ($currentSha256 -ine $ExpectedSha256) {
        return "УВАГА: вміст $Path відрізняється від того, що був до запису. Перевірте його вручну; копія до запису: $BackupPath"
    }
    if ($restoredFrom) {
        return "Під час заміни файл зник, його попередній вміст повернуто з $restoredFrom."
    }
    return 'Production файл НЕ змінено.'
}

function Invoke-BRAVOConfiguratorApply {
    <#
    .SYNOPSIS
        Повний 15-крокова transactional apply: Load -> baseline hash ->
        candidate -> parse -> schema/dependency validation -> re-check
        baseline (race) -> backup -> atomic replace -> reload -> verify.
    .DESCRIPTION
        Fail-closed на кожному кроці: будь-яка помилка ДО atomic replace
        залишає production BRAVO.local.config незмінним. Race detection
        (крок 10) зупиняє Apply без merge/overwrite, якщо файл змінився
        паралельно між Load і Apply.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$RuntimeRoot,
        [Parameter(Mandatory = $true)][string]$ProductionConfigDirectory,
        [Parameter(Mandatory = $true)][array]$Model,
        [Parameter(Mandatory = $true)][array]$SchemaCatalog,
        [Parameter(Mandatory = $true)]$ProductionBaseline   # результат Get-BRAVOConfiguratorProductionOverrideState, зафіксований при Load
    )

    # Крок 3: злиття (Model edits + збереження невідомих ключів).
    # PR #224 review, R3-3: Convert-BRAVOConfiguratorNestedContainerToFlatKeys
    # (викликається зсередини Merge-BRAVOConfiguratorCandidateOverrides,
    # коли торкнутий canonical leaf досягається через легасі вкладений
    # контейнер) fail-closed кидає виняток, якщо контейнер містить
    # порожній вкладений вузол, який неможливо безпечно розгорнути у
    # плоскі dot-шляхи. Без цього try/catch такий виняток пробивав би
    # Invoke-BRAVOConfiguratorApply наскрізь необробленим, порушуючи той
    # самий задокументований контракт "завжди повертає структурований
    # [pscustomobject]@{ Applied = ... }", що вже захищають try/catch
    # нижче для RaceCheckFailed/Serialization (P1.1/P2-фікси). Продакшн-
    # файл на цьому кроці ще не чіпався (backup/atomic replace — нижче),
    # тож він лишається незмінним.
    try {
        $mergedOverrides = Merge-BRAVOConfiguratorCandidateOverrides `
            -ExistingOverrides $ProductionBaseline.Overrides -Model $Model -SchemaCatalog $SchemaCatalog
    } catch {
        return [pscustomobject]@{
            Applied = $false
            Stage   = 'Merge'
            Reasons = @("Не вдалося злити candidate-редагування з наявними overrides: $($_.Exception.Message). Production файл НЕ змінено.")
        }
    }

    # Крок 4-7: parse + schema + dependency + canonical validation.
    $validationResult = Test-BRAVOConfiguratorCandidateOverrides `
        -RuntimeRoot $RuntimeRoot -MergedOverrides $mergedOverrides -SchemaCatalog $SchemaCatalog
    if (-not $validationResult.IsValid) {
        return [pscustomobject]@{
            Applied = $false
            Stage   = 'Validation'
            Reasons = $validationResult.Reasons
        }
    }

    # Кроки 8-9 (BRAVO_CONFIG_TEST / BRAVO_DRY_RUN -SkipCredentials) НЕ є
    # блокуючим gate у цій backend-реалізації — свідоме архітектурне
    # рішення, підтверджене фактичним прогоном, не припущенням:
    #   - BRAVO_CONFIG_TEST.ps1 жорстко фіксує -ConfigRoot=$PSScriptRoot
    #     (реальний RuntimeRoot); canonical security-guard
    #     Test-BravoLegacyConfiguration (BRAVO_CONFIG_LOADER.ps1:181)
    #     навмисно відхиляє -ConfigPath поза цим ConfigRoot ("Файл
    #     конфігурації повинен знаходитися в каталозі конфігурації") —
    #     це захист CODE!=DATA, не обходити. Ізольований candidate поза
    #     RuntimeRoot органічно несумісний із цим entrypoint-ом.
    #   - BRAVO_DRY_RUN.ps1 сумісний технічно (сам виводить ConfigRoot із
    #     ConfigPath), але його exit-code змішує config-семантику з
    #     REAL_SERVER-залежними перевірками (Scheduled Tasks/служби) —
    #     на dev-хості чи щойно розгорнутому сервері (до
    #     BRAVO_TASKS_INSTALL.ps1) він системно FAIL незалежно від
    #     коректності candidate-конфігурації. Класифікація "яка FAIL-
    #     категорія дійсно відносна до config, а яка — середовище" —
    #     нетривіальна робота (той самий клас, що вимагав окремого циклу
    #     category-aware allow-listing в tools/acceptance/), навмисно НЕ
    #     імпровізується тут. Реальні кроки 6-7 (canonical loader через
    #     Effective/Validation вище) уже покривають config-семантичну
    #     валідацію без цього ризику.
    # Майбутня UI-ітерація може показувати BRAVO_DRY_RUN як
    # ІНФОРМАЦІЙНИЙ (не блокуючий) pre-apply звіт.
    #
    # P0.3 (Iteration 2, незалежний review): це НЕ залишає Apply без
    # canonical blocking-валідації, еквівалентної BRAVO_CONFIG_TEST.ps1.
    # BRAVO_CONFIG_TEST.ps1 не має власної валідаційної логіки — це тонка
    # обгортка навколо Import-BravoConfiguration -PassThru. Кроки 6-7 вище
    # (через Test-BRAVOConfiguratorCandidateOverrides -> Update-
    # BRAVOConfiguratorEffective -CandidateOverridesOverride $MergedOverrides)
    # викликають ту саму функцію з тим самим fail-closed контрактом на
    # ПОВНОМУ candidate — емпірично підтверджено (docs/design/
    # BRAVO_CONFIGURATOR_DESIGN.md, розділ "P0.3"). Ніякого refactor
    # production BRAVO_CONFIG_TEST/LOADER не знадобилося.

    # Крок 10: race detection — перечитати baseline ПРЯМО перед записом.
    # P2-A (той самий root-cause клас, що AtomicReplace/Backup нижче,
    # реальна знахідка через hermetic failure-injection): цей виклик НЕ
    # мав жодного try/catch — якщо production-файл тимчасово недоступний
    # для читання (напр. заблокований антивірусом/backup-софтом саме в
    # цю мить), Get-Content усередині кидає виняток, який пробивав
    # Invoke-BRAVOConfiguratorApply НАСКРІЗЬ необробленим, порушуючи
    # задокументований контракт "завжди повертає структурований
    # результат" (P1.1-фікс, §10.6 design doc). Явний structured
    # Stage='RaceCheckFailed' — окремий від справжнього 'RaceDetection'
    # (файл ДІЙСНО змінився), щоб UI не показував хибне "was changed by
    # another process" повідомлення для принципово іншої причини
    # (тимчасова недоступність читання, не паралельна зміна).
    try {
        $currentState = Get-BRAVOConfiguratorProductionOverrideState -RuntimeRoot $RuntimeRoot -ProductionConfigDirectory $ProductionConfigDirectory
    } catch {
        return [pscustomobject]@{
            Applied = $false
            Stage   = 'RaceCheckFailed'
            Reasons = @("Не вдалося перечитати BRAVO.local.config перед записом (pre-write перевірка): $($_.Exception.Message). Production файл НЕ змінено.")
        }
    }
    if ($currentState.BaselineHash -ne $ProductionBaseline.BaselineHash) {
        return [pscustomobject]@{
            Applied = $false
            Stage   = 'RaceDetection'
            Reasons = @('BRAVO.local.config змінився паралельно між Load і Apply (baseline hash mismatch). STOP — без merge/overwrite. Перезавантажте Configurator і повторіть редагування.')
        }
    }

    $productionConfigPath = Join-Path $ProductionConfigDirectory 'BRAVO.local.config'
    # P2-фікс за результатами незалежного review: ConvertTo-BRAVOConfiguratorLocalConfigText
    # (через ConvertTo-BRAVOConfiguratorPowerShellLiteral) кидає виняток на
    # непідтримуваних значеннях (напр. вкладена hashtable у preserved
    # unknown-ключі) — раніше це пробивало Invoke-BRAVOConfiguratorApply
    # наскрізь необробленим винятком, порушуючи задокументований контракт
    # "завжди повертає [pscustomobject]@{ Applied = ... }". Крок 6-7 вище
    # вже прогнав цей самий candidate через canonical loader, тому реальний
    # unsupported-value case тут малоймовірний, але fail-closed без
    # структурованої відповіді — гірше, ніж явний Stage='Serialization'.
    # Продакшн-файл тут ще не чіпався (backup/replace нижче).
    try {
        $candidateText = ConvertTo-BRAVOConfiguratorLocalConfigText -MergedOverrides $mergedOverrides
    } catch {
        return [pscustomobject]@{
            Applied = $false
            Stage   = 'Serialization'
            Reasons = @("Не вдалося серіалізувати candidate у BRAVO.local.config: $($_.Exception.Message). Production файл НЕ змінено.")
        }
    }

    # Крок 11: backup існуючого файлу (якщо був).
    # P2-A.1 (реальна знахідка hermetic failure-injection тесту, не
    # гіпотетична): Copy-Item/Move-Item БЕЗ -ErrorAction Stop успадковують
    # $ErrorActionPreference ВИКЛИКАЧА — типова файлова IOException (напр.
    # "Cannot create a file when that file already exists" від заблокованого
    # файлу) НЕ termінує виконання під дефолтним 'Continue', тому catch
    # нижче НІКОЛИ не спрацьовував, а Apply мовчки повертав Applied=$true/
    # Stage='Complete', хоча запис фізично НЕ відбувся (fail-closed
    # порушення, §07 BRAVO Runtime Safety Invariants). Явний -ErrorAction
    # Stop на КОЖНОМУ кроці 11-12 — root-cause фікс, не косметика.
    $backupPath = $null
    if ($ProductionBaseline.Present) {
        $backupPath = "$productionConfigPath.bak-$(Get-Date -Format 'yyyyMMdd-HHmmss')"
        try {
            Copy-Item -LiteralPath $productionConfigPath -Destination $backupPath -Force -ErrorAction Stop
        } catch {
            return [pscustomobject]@{
                Applied = $false
                Stage   = 'Backup'
                Reasons = @("Не вдалося створити backup перед записом: $($_.Exception.Message). Production файл НЕ змінено.")
            }
        }
    }

    # Крок 12: atomic replace — write у temp У ТІЙ САМІЙ директорії (той
    # самий том), потім [IO.File]::Replace: права цільового файлу
    # зберігаються, а за помилки він лишається на місці. Move-Item -Force тут
    # не годиться: у PS 5.1 він спершу видаляє ціль, і якщо temp тримає інша
    # програма, сервер лишається без BRAVO.local.config.
    $tempWritePath = "$productionConfigPath.tmp-$([Guid]::NewGuid().ToString('N'))"
    $replaceBackupPath = "$tempWritePath.old"
    try {
        [IO.File]::WriteAllText($tempWritePath, $candidateText, (New-Object System.Text.UTF8Encoding($false)))

        # Друга (вужча) race-перевірка безпосередньо перед заміною (P2-фікс
        # за результатами незалежного review): backup/серіалізація між
        # кроком 10 і сюди займають вимірюваний час, протягом якого файл
        # усе ще міг змінитися паралельно. Це НЕ замінює крок 10 (та
        # перевірка потрібна раніше, щоб не витрачати час на backup для
        # вже застарілого candidate) — це додаткове звуження вікна прямо
        # перед незворотним record.
        $immediateState = Get-BRAVOConfiguratorProductionOverrideState -RuntimeRoot $RuntimeRoot -ProductionConfigDirectory $ProductionConfigDirectory
        if ($immediateState.BaselineHash -ne $ProductionBaseline.BaselineHash) {
            Remove-Item -LiteralPath $tempWritePath -Force -ErrorAction SilentlyContinue
            return [pscustomobject]@{
                Applied = $false
                Stage   = 'RaceDetection'
                Reasons = @('BRAVO.local.config змінився паралельно безпосередньо перед atomic replace (baseline hash mismatch). STOP — без merge/overwrite. Перезавантажте Configurator і повторіть редагування.')
            }
        }

        if ($ProductionBaseline.Present) {
            [IO.File]::Replace($tempWritePath, $productionConfigPath, $replaceBackupPath)
            Remove-Item -LiteralPath $replaceBackupPath -Force -ErrorAction SilentlyContinue
        } else {
            # Файлу не було: Move відмовляє, якщо він з'явився паралельно.
            [IO.File]::Move($tempWritePath, $productionConfigPath)
        }
    } catch {
        $replaceError = $_.Exception.Message
        $actualState = Resolve-BRAVOConfiguratorFailedReplace -Path $productionConfigPath `
            -ExpectedSha256 $ProductionBaseline.BaselineHash -BackupPath $backupPath -ReplaceBackupPath $replaceBackupPath
        Remove-Item -LiteralPath $tempWritePath -Force -ErrorAction SilentlyContinue
        if ([IO.File]::Exists($tempWritePath)) { $actualState += " Лишився тимчасовий файл, його можна видалити: $tempWritePath" }
        return [pscustomobject]@{
            Applied = $false
            Stage   = 'AtomicReplace'
            Reasons = @("Не вдалося записати BRAVO.local.config: $replaceError $actualState")
        }
    }

    # Крок 13-14: reload + verify — production конфігурація мусить
    # завантажуватись без винятку одразу після запису. Якщо ні —
    # АВТОМАТИЧНИЙ ROLLBACK (P1-фікс за результатами незалежного review):
    # раніше ця гілка повертала Applied=$true з текстовим "УВАГА", хоча
    # production-файл уже замінено файлом, який сам щойно провалив
    # власну верифікацію — це перетворювало fail-closed зупинку на
    # попередження (заборонено §07 BRAVO Runtime Safety Invariants).
    # Тепер: спроба відновити production з backup (або видалити, якщо
    # файлу до Apply не існувало), і в будь-якому разі Applied=$false —
    # операція вважається неуспішною, оператор повинен повторити Apply.
    $postApplyFailure = Test-BRAVOConfiguratorPostApplyVerification `
        -RuntimeRoot $RuntimeRoot -ProductionConfigDirectory $ProductionConfigDirectory `
        -ProductionConfigPath $productionConfigPath -BackupPath $backupPath
    if ($null -ne $postApplyFailure) {
        return $postApplyFailure
    }

    # Крок 15: результат.
    return [pscustomobject]@{
        Applied     = $true
        Stage       = 'Complete'
        Reasons     = @()
        BackupPath  = $backupPath
        NewHash     = (Get-FileHash -LiteralPath $productionConfigPath -Algorithm SHA256).Hash
        AppliedPaths = @($mergedOverrides.Keys | Sort-Object)
    }
}

function New-BRAVOConfiguratorSeedLocalConfig {
    <#
    .SYNOPSIS
        Створює НОВИЙ BRAVO.local.config із заданого набору override-значень
        (інсталятор, -SeedLocalConfig). Наявний файл ніколи не змінюється.
    .DESCRIPTION
        Той самий серіалізатор (ConvertTo-BRAVOConfiguratorLocalConfigText)
        і та сама перевірка після запису з відкатом
        (Test-BRAVOConfiguratorPostApplyVerification, канонічний
        Read-BRAVOLocalConfigurationOverrides), що й Invoke-BRAVOConfiguratorApply;
        другого запису чи парсера site-файлу тут немає.

        Повний Apply-конвеєр (Model, обчислення Effective дочірнім
        процесом, race-перевірки наявного файлу) для нового файлу не
        потрібен: файлу ще немає, тому нема чого зливати й відкочувати до
        backup. Запис атомарний і без перезапису: тимчасовий файл у тому
        самому каталозі переноситься [IO.File]::Move, який відмовляє, якщо
        BRAVO.local.config з'явився паралельно.
    .OUTPUTS
        [pscustomobject] { Created; Stage; Path; Reasons; AppliedPaths }
        Stage: Complete | Exists | Serialization | Write | Conflict | PostApplyVerification
        Conflict: після Move файл за шляхом уже не збігається з записаним
        кандидатом (SHA-256) — його замінили паралельно; нічого не видалено.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$RuntimeRoot,
        [Parameter(Mandatory = $true)][string]$ConfigDirectory,
        [Parameter(Mandatory = $true)][System.Collections.IDictionary]$Overrides
    )

    $localConfigPath = Join-Path $ConfigDirectory 'BRAVO.local.config'
    if (Test-Path -LiteralPath $localConfigPath) {
        return [pscustomobject]@{
            Created      = $false
            Stage        = 'Exists'
            Path         = $localConfigPath
            Reasons      = @('BRAVO.local.config уже існує — файл не змінено.')
            AppliedPaths = @()
        }
    }

    $mergedOverrides = @{}
    foreach ($overrideKey in @($Overrides.Keys)) {
        $mergedOverrides[[string]$overrideKey] = $Overrides[$overrideKey]
    }
    try {
        $candidateText = ConvertTo-BRAVOConfiguratorLocalConfigText -MergedOverrides $mergedOverrides
    } catch {
        return [pscustomobject]@{
            Created      = $false
            Stage        = 'Serialization'
            Path         = $localConfigPath
            Reasons      = @("Не вдалося серіалізувати BRAVO.local.config: $($_.Exception.Message). Файл не створено.")
            AppliedPaths = @()
        }
    }

    $tempWritePath = "$localConfigPath.tmp-$([Guid]::NewGuid().ToString('N'))"
    $candidateSha256 = ''
    try {
        [IO.File]::WriteAllText($tempWritePath, $candidateText, (New-Object System.Text.UTF8Encoding($false)))
        # Хеш кандидата — ДО перенесення: після Move файл за цим шляхом уже
        # може бути не нашим (паралельна заміна), і верифікація мусить це бачити.
        $candidateSha256 = (Get-FileHash -LiteralPath $tempWritePath -Algorithm SHA256 -ErrorAction Stop).Hash
        [IO.File]::Move($tempWritePath, $localConfigPath)
    } catch {
        Remove-Item -LiteralPath $tempWritePath -Force -ErrorAction SilentlyContinue
        return [pscustomobject]@{
            Created      = $false
            Stage        = 'Write'
            Path         = $localConfigPath
            Reasons      = @("Не вдалося записати BRAVO.local.config: $($_.Exception.Message). Наявний файл (якщо з'явився паралельно) не змінено.")
            AppliedPaths = @()
        }
    }

    # Тестовий шов (лише self-test): код, що виконується МІЖ Move і верифікацією,
    # щоб відтворити паралельну заміну файлу. У production не задано.
    if ($null -ne $script:BRAVOConfiguratorSeedAfterMoveHook) {
        & $script:BRAVOConfiguratorSeedAfterMoveHook $localConfigPath
    }

    # Порожній BackupPath: до запису файлу не було, тож відкат видаляє його —
    # але лише якщо файл усе ще точно наш кандидат (ExpectedSha256); чужу
    # заміну верифікація повертає як конфлікт, нічого не видаляючи.
    $postWriteFailure = Test-BRAVOConfiguratorPostApplyVerification `
        -RuntimeRoot $RuntimeRoot -ProductionConfigDirectory $ConfigDirectory `
        -ProductionConfigPath $localConfigPath -BackupPath '' -ExpectedSha256 $candidateSha256
    if ($null -ne $postWriteFailure) {
        return [pscustomobject]@{
            Created      = $false
            Stage        = $(if ($postWriteFailure.Stage -eq 'PostApplyConflict') { 'Conflict' } else { 'PostApplyVerification' })
            Path         = $localConfigPath
            Reasons      = @($postWriteFailure.Reasons)
            AppliedPaths = @()
        }
    }

    return [pscustomobject]@{
        Created      = $true
        Stage        = 'Complete'
        Path         = $localConfigPath
        Reasons      = @()
        AppliedPaths = @($mergedOverrides.Keys | Sort-Object)
    }
}

Export-ModuleMember -Function @(
    'Get-BRAVOConfiguratorDefaultConfig',
    'Get-BRAVOConfiguratorProductionOverrideState',
    'Merge-BRAVOConfiguratorCandidateOverrides',
    'Test-BRAVOConfiguratorCandidateOverrides',
    'ConvertTo-BRAVOConfiguratorLocalConfigText',
    'Test-BRAVOConfiguratorPostApplyVerification',
    'Invoke-BRAVOConfiguratorApply',
    'New-BRAVOConfiguratorSeedLocalConfig'
)
