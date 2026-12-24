# Канонічна політика гейта релізу для скриптів розкатки з deploy/.
#
# ЧОМУ ОКРЕМИЙ ФАЙЛ, А НЕ КОПІЯ В КОЖНОМУ СКРИПТІ. Install-BRAVOServer.ps1 і
# Update-BRAVOServer.ps1 ухвалюють ОДНЕ І ТЕ САМЕ рішення: чи можна розгортати
# цей артефакт у production. Дві незалежні копії такої політики розійшлися б
# саме там, де ціна розбіжності найвища, і це прямо заборонено
# docs/engineering/architecture.md («Політика дублікації»). Тому рішення живе
# тут в одному екземплярі, а скрипти лишаються оркестраторами.
#
# ЧОМУ ФУНКЦІЇ ПОВЕРТАЮТЬ ОБ'ЄКТ, А НЕ ДРУКУЮТЬ. Обидва скрипти мають власні
# Write-Ok/Write-Warn2/Write-Bad з однаковим форматом рядка. Якби гейт друкував
# сам, він або залежав би від функцій викликача (неявний контракт, який
# Set-StrictMode не ловить), або завів би третю копію писача. Натомість гейт
# будує КАНОНІЧНИЙ текст повідомлення й рівень, а викликач лише обирає writer —
# політика лишається в одному місці, презентація лишається за entrypoint-ом.
#
# ЦІНА: скрипт розкатки більше не є одним самодостатнім файлом — поруч має
# лежати цей. Це свідомий вибір: відсутність файлу політики зупиняє розкатку з
# явним повідомленням (fail-closed), а не тихо знімає гейт. Обидва файли
# входять у RUNTIME_MANIFEST.json, тож їхня цілісність перевіряється разом.

Set-StrictMode -Version 2.0

# Єдине місце, де записано, який канал вважається придатним для production.
$script:BRAVODeployProductionChannel = 'stable'

function Get-BRAVODeployMetadataValue {
    # Set-StrictMode 2.0 кидає на звернення до неіснуючої властивості, а
    # VERSION.json старішого комплекту може не мати поля взагалі. Одне місце
    # читання — одна семантика "немає значення" ($null), без розсипаних
    # PSObject.Properties по всьому гейту.
    param(
        [Parameter(Mandatory = $true)][AllowNull()]$Source,
        [Parameter(Mandatory = $true)][string]$Name
    )
    if ($null -eq $Source) { return $null }
    if ($Source -is [System.Collections.IDictionary]) {
        if ($Source.Contains($Name)) { return $Source[$Name] }
        return $null
    }
    if ($null -eq $Source.PSObject -or $null -eq $Source.PSObject.Properties[$Name]) { return $null }
    return $Source.PSObject.Properties[$Name].Value
}

function Get-BRAVODeployReleaseChannelDecision {
    <#
        Рішення про канал релізу.

        КОНТРАКТ (fail-closed за замовчуванням):
            releaseChannel = 'stable'          -> дозволено
            будь-який інший, без override      -> ЗАБОРОНЕНО
            будь-який інший, з override        -> дозволено, гучний запис
            releaseChannel відсутній/порожній  -> ЗАБОРОНЕНО (невідомий канал
                                                  не є доказом стабільності)

        Попередня поведінка (Install лише попереджав, Update не перевіряв
        узагалі) призвела до того, що сервер парку тривало працював у production на
        5.2.0-rc.2 — версії, тега якої не існує.
    #>
    param(
        [Parameter(Mandatory = $true)][AllowNull()]$VersionMetadata,
        [switch]$AllowPrereleaseChannel
    )

    $channelValue = Get-BRAVODeployMetadataValue -Source $VersionMetadata -Name 'releaseChannel'
    $channel = if ($null -eq $channelValue) { '' } else { [string]$channelValue }

    if ($channel -eq $script:BRAVODeployProductionChannel) {
        return [pscustomobject]@{
            Allowed      = $true
            Channel      = $channel
            Severity     = 'Ok'
            OverrideUsed = $false
            Message      = ('канал релізу "{0}" — придатний для production' -f $channel)
        }
    }

    $shownChannel = if ([string]::IsNullOrWhiteSpace($channel)) { '(не вказано)' } else { $channel }

    if ($AllowPrereleaseChannel) {
        return [pscustomobject]@{
            Allowed      = $true
            Channel      = $channel
            Severity     = 'Warning'
            OverrideUsed = $true
            Message      = ('НЕ-STABLE КАНАЛ "{0}" РОЗГОРТАЄТЬСЯ ЗА ЯВНИМ РІШЕННЯМ ОПЕРАТОРА ' -f $shownChannel) +
                           '(-AllowPrereleaseChannel). Цей комплект не є stable-релізом: точного тега для ' +
                           'нього може не існувати, і жодна acceptance-процедура до нього не прив''язана. ' +
                           'Зафіксуйте це рішення в журналі розкатки.'
        }
    }

    return [pscustomobject]@{
        Allowed      = $false
        Channel      = $channel
        Severity     = 'Error'
        OverrideUsed = $false
        Message      = ('канал релізу "{0}", а не "{1}" — розгортання зупинено. ' -f $shownChannel, $script:BRAVODeployProductionChannel) +
                       'У production розгортається stable-реліз. Якщо це свідоме рішення (пілот, ' +
                       'перевірка виправлення), повторіть запуск із -AllowPrereleaseChannel і ' +
                       'зафіксуйте рішення в журналі розкатки.'
    }
}

function Get-BRAVODeployProvenanceVerdict {
    <#
        Перевірка провенансу артефакту, а не його друк.

        ДЖЕРЕЛО ІСТИНИ — release-manifest.json, який публікується ОКРЕМИМ
        ассетом релізу поруч із zip. Доти розкатка звіряла VERSION.json лише
        сам із собою: файл усередині архіву підтверджував архів, у якому лежав.

        Без маніфесту (локальний zip, реліз до появи маніфесту) лишаються
        внутрішні інваріанти, які накладає сам збирач артефакту
        (ci/New-BRAVOReleaseArtifact.ps1): sourceCommit — повний 40-символьний
        git-hash, buildId — його перші 7 символів. Їх порушення означає, що
        комплект зібраний не релізним конвеєром.

        Відсутність маніфесту — ПОПЕРЕДЖЕННЯ, не відмова: інакше оновлення з
        локального архіву (документований і робочий сценарій -ZipPath) зламалось
        би на серверах без доступу до GitHub.
    #>
    param(
        [Parameter(Mandatory = $true)][AllowNull()]$VersionMetadata,
        [AllowNull()]$ReleaseManifest = $null,
        [string]$ArtifactSha256 = '',
        [string]$ExpectedTag = ''
    )

    $problems = New-Object System.Collections.Generic.List[string]
    $checks = New-Object System.Collections.Generic.List[string]

    $sourceCommitValue = Get-BRAVODeployMetadataValue -Source $VersionMetadata -Name 'sourceCommit'
    $buildIdValue = Get-BRAVODeployMetadataValue -Source $VersionMetadata -Name 'buildId'
    $packageVersionValue = Get-BRAVODeployMetadataValue -Source $VersionMetadata -Name 'packageVersion'
    $channelValue = Get-BRAVODeployMetadataValue -Source $VersionMetadata -Name 'releaseChannel'

    $sourceCommit = if ($null -eq $sourceCommitValue) { '' } else { ([string]$sourceCommitValue).Trim() }
    $buildId = if ($null -eq $buildIdValue) { '' } else { ([string]$buildIdValue).Trim() }
    $packageVersion = if ($null -eq $packageVersionValue) { '' } else { ([string]$packageVersionValue).Trim() }
    $channel = if ($null -eq $channelValue) { '' } else { ([string]$channelValue).Trim() }

    # --- Інваріанти, які накладає сам збирач артефакту -----------------------
    if ($sourceCommit -notmatch '^[0-9a-f]{40}$') {
        [void]$problems.Add(('VERSION.json.sourceCommit ("{0}") не є повним 40-символьним git-hash' -f $sourceCommit))
    } else {
        [void]$checks.Add('sourceCommit — повний git-hash')
        if ($buildId -ne $sourceCommit.Substring(0, 7)) {
            [void]$problems.Add(('VERSION.json.buildId ("{0}") не дорівнює short(sourceCommit) ("{1}")' -f
                $buildId, $sourceCommit.Substring(0, 7)))
        } else {
            [void]$checks.Add('buildId = short(sourceCommit)')
        }
    }

    # --- Звірка з незалежним release-manifest.json --------------------------
    if ($null -eq $ReleaseManifest) {
        $message = 'release-manifest.json недоступний — провенанс підтверджено лише самим комплектом ' +
                   '(sourceCommit/buildId), без незалежного джерела. Для stable-розкатки покладіть ' +
                   'release-manifest.json поруч з архівом.'
        if ($problems.Count -gt 0) {
            return [pscustomobject]@{
                IsValid  = $false
                Severity = 'Error'
                Checks   = $checks.ToArray()
                Problems = $problems.ToArray()
                Message  = ('провенанс відхилено: ' + [string]::Join('; ', $problems.ToArray()))
            }
        }
        return [pscustomobject]@{
            IsValid  = $true
            Severity = 'Warning'
            Checks   = $checks.ToArray()
            Problems = @()
            Message  = $message
        }
    }

    $manifestPairs = @(
        @{ Name = 'packageVersion'; Expected = $packageVersion },
        @{ Name = 'sourceCommit';   Expected = $sourceCommit },
        @{ Name = 'buildId';        Expected = $buildId },
        @{ Name = 'releaseChannel'; Expected = $channel }
    )
    foreach ($pair in $manifestPairs) {
        $manifestValueRaw = Get-BRAVODeployMetadataValue -Source $ReleaseManifest -Name $pair.Name
        $manifestValue = if ($null -eq $manifestValueRaw) { '' } else { ([string]$manifestValueRaw).Trim() }
        if ($manifestValue -ne [string]$pair.Expected) {
            [void]$problems.Add(('release-manifest.json.{0} ("{1}") не збігається з VERSION.json ("{2}")' -f
                $pair.Name, $manifestValue, [string]$pair.Expected))
        } else {
            [void]$checks.Add(('{0} збігається з release-manifest.json' -f $pair.Name))
        }
    }

    if (-not [string]::IsNullOrWhiteSpace($ArtifactSha256)) {
        $artifactNode = Get-BRAVODeployMetadataValue -Source $ReleaseManifest -Name 'artifact'
        $manifestShaRaw = Get-BRAVODeployMetadataValue -Source $artifactNode -Name 'sha256'
        $manifestSha = if ($null -eq $manifestShaRaw) { '' } else { ([string]$manifestShaRaw).Trim().ToLowerInvariant() }
        $actualSha = $ArtifactSha256.Trim().ToLowerInvariant()
        if ([string]::IsNullOrWhiteSpace($manifestSha)) {
            [void]$problems.Add('release-manifest.json не містить artifact.sha256')
        } elseif ($manifestSha -ne $actualSha) {
            [void]$problems.Add(('release-manifest.json.artifact.sha256 ("{0}") не збігається з фактичним хешем архіву ("{1}")' -f
                $manifestSha, $actualSha))
        } else {
            [void]$checks.Add('SHA-256 архіву збігається з release-manifest.json')
        }
    }

    if (-not [string]::IsNullOrWhiteSpace($ExpectedTag)) {
        $manifestTagRaw = Get-BRAVODeployMetadataValue -Source $ReleaseManifest -Name 'tag'
        $manifestTag = if ($null -eq $manifestTagRaw) { '' } else { ([string]$manifestTagRaw).Trim() }
        # Порожній tag означає ручний прогін workflow не по тегу: такий артефакт
        # до Release не прикріплюється, тож у розкатці його бути не повинно.
        if ([string]::IsNullOrWhiteSpace($manifestTag)) {
            [void]$problems.Add(('release-manifest.json не містить tag — артефакт зібрано не з тега (очікувався "{0}")' -f $ExpectedTag))
        } elseif ($manifestTag -ne $ExpectedTag) {
            [void]$problems.Add(('release-manifest.json.tag ("{0}") не збігається з запитаним тегом ("{1}")' -f
                $manifestTag, $ExpectedTag))
        } else {
            [void]$checks.Add('tag збігається з release-manifest.json')
        }
    }

    if ($problems.Count -gt 0) {
        return [pscustomobject]@{
            IsValid  = $false
            Severity = 'Error'
            Checks   = $checks.ToArray()
            Problems = $problems.ToArray()
            Message  = ('провенанс відхилено: ' + [string]::Join('; ', $problems.ToArray()))
        }
    }

    return [pscustomobject]@{
        IsValid  = $true
        Severity = 'Ok'
        Checks   = $checks.ToArray()
        Problems = @()
        Message  = ('провенанс підтверджено незалежним release-manifest.json ({0})' -f
                    [string]::Join(', ', $checks.ToArray()))
    }
}

# --- Гейт перенесення BRAVO.config (5.2.x -> 5.3) ---------------------------
#
# У 5.2.x кожне завдання Планувальника передає -ConfigPath на BRAVO.config.
# Оновлення перереєстровує завдання без нього, і з цього моменту діють
# вбудовані дефолти + BRAVO.local.config. Не перенесені налаштування сервера
# зникали б мовчки: завантажувач лише попереджає про проігнорований файл.

# Заводські значення BRAVO.config 5.2.6, які в 5.3 інші. Вони є в кожному
# незміненому файлі 5.2.6, тож не доводять site-рішення й не зупиняють оновлення.
$script:BRAVODeployLegacyFactoryLiteral = @{
    'hostInformationSettings.PublicIPLookupEnabled' = '$false'
    'lunchArchiveCleanupPath'                       = "'E:\Archiv'"
    'maintenanceSettings.Limits.ExcludedDrives'     = "@('F:\')"
    'maintenanceSettings.Restore.Time'              = "'03:00'"
    'smbSettings.RootPath'                          = "'\\NAS-SERVER\BRAVO_BACKUP'"
}

function Test-BRAVODeployInstalledKitIgnoresLegacyConfig {
    # Чи вміє встановлений комплект не виконувати BRAVO.config, який просто
    # лежить поруч. Доказ — параметр завантажувача, а не номер версії:
    # 5.3.0-rc.1 ще постачає BRAVO.config і живе за ним. Файл лише розбирається.
    param([Parameter(Mandatory = $true)][string]$RuntimeRoot)

    $loaderPath = Join-Path $RuntimeRoot 'BRAVO_CONFIG_LOADER.ps1'
    if (-not (Test-Path -LiteralPath $loaderPath -PathType Leaf)) { return $false }
    $tokens = $null
    $parseErrors = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseFile($loaderPath, [ref]$tokens, [ref]$parseErrors)
    if (@($parseErrors).Count -gt 0) { return $false }
    return @($ast.FindAll({
        param($node)
        $node -is [System.Management.Automation.Language.ParameterAst] -and
        $node.Name.VariablePath.UserPath -eq 'DisallowLegacyPrimaryAutoDetect'
    }, $true)).Count -gt 0
}

function Test-BRAVODeployLegacyConfigCheckRequired {
    # Перевірка потрібна, коли BRAVO.config сервера ще діє, а новий комплект
    # його не читатиме. «Діє» — це або завдання передають його в -ConfigPath,
    # або встановлений комплект виконує його сам. Залишений файл на вже
    # перенесеному сервері не задовольняє жодної умови.
    param(
        [Parameter(Mandatory = $true)][bool]$LegacyConfigPresent,
        [Parameter(Mandatory = $true)][bool]$ArtifactShipsLegacyConfig,
        [Parameter(Mandatory = $true)][bool]$InstalledKitIgnoresLegacyConfig,
        [Parameter(Mandatory = $true)][bool]$TasksUseLegacyConfig
    )
    if (-not $LegacyConfigPresent -or $ArtifactShipsLegacyConfig) { return $false }
    return ($TasksUseLegacyConfig -or -not $InstalledKitIgnoresLegacyConfig)
}

function Get-BRAVODeployInstallerTaskLiteral {
    # TaskName — імена завдань, які інсталятор нового комплекту створює або
    # перезаписує; TaskPath — їхня папка за замовчуванням. Беруться з літералів його модуля BRAVO.Configuration (файли лише
    # розбираються), щоб тут не було другого переліку.
    param(
        [Parameter(Mandatory = $true)][string]$StagedRoot,
        [Parameter(Mandatory = $true)][ValidateSet('TaskName', 'TaskPath')][string]$Key
    )

    $names = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    foreach ($fileName in @('BRAVO.Configuration.psm1', 'BRAVO.Configuration.Derivation.psm1')) {
        $tokens = $null
        $parseErrors = $null
        $ast = [System.Management.Automation.Language.Parser]::ParseFile(
            (Join-Path $StagedRoot ('modules\BRAVO.Configuration\' + $fileName)), [ref]$tokens, [ref]$parseErrors)
        foreach ($table in @($ast.FindAll({ param($node) $node -is [System.Management.Automation.Language.HashtableAst] }, $true))) {
            foreach ($pair in $table.KeyValuePairs) {
                if ([string]$pair.Item1.Extent.Text -ne $Key) { continue }
                $literal = $pair.Item2.Find({ param($node) $node -is [System.Management.Automation.Language.StringConstantExpressionAst] }, $true)
                if ($null -ne $literal) { [void]$names.Add([string]$literal.Value) }
            }
        }
    }
    return @($names)
}

function Get-BRAVODeployTaskConfigPathReport {
    <#
        Який файл конфігурації передають завдання комплекту. Лише читання.

        Аргументи завдань розбирає BRAVO.SchedulerDiagnostics з комплекту в
        staging (викликач перед цим звірив його з RUNTIME_MANIFEST.json);
        другого розбору тут немає. Елемент Items: Task, Kind, ConfigPath,
        Detail, InstallerOwned (ім'я, яке інсталятор перезапише).

            Root        -ConfigPath вказує на BRAVO.config цього каталогу
            None        -ConfigPath немає
            Other       -ConfigPath вказує на інший файл
            OtherKit    завдання з іменем інсталятора запускає інший каталог
            Wrapper     завдання з іменем інсталятора запускає не скрипт комплекту
            Unreadable  дію, пов'язану з цим комплектом, не розібрано
            Unrelated   зв'язку з цим комплектом не видно: лише попередження
            Unseen      сторонню папку чи завдання не прочитано: попередження

        Папок комплекту може бути дві: де завдання зареєстровано зараз
        (TaskPath) і куди їх запише оновлення (InstallerTaskPath). Імена
        інсталятора мають значення лише в другій: завдань з першої він там не
        торкнеться, і вони працювали б далі поруч з новими.

        Папка \Microsoft пропускається: завдань BRAVO там немає, а нечитабельне
        системне завдання зупиняло б оновлення без причини.
    #>
    param(
        [Parameter(Mandatory = $true)][string]$StagedRoot,
        [Parameter(Mandatory = $true)][string]$RuntimeRoot,
        [Parameter(Mandatory = $true)][string]$TaskPath,
        # schedulerSettings.TaskPath з BRAVO.local.config; порожньо — дефолт комплекту.
        [AllowNull()][AllowEmptyString()][string]$InstallerTaskPath,
        # Коренева папка Планувальника; за замовчуванням — цього сервера.
        [AllowNull()]$RootFolder
    )

    $classifier = {
        param($Action, [string]$Root)

        $definition = Get-BRAVOPowerShellActionDefinition -Arguments ([string]$Action.Arguments)
        # Чи названо в тексті дії каталог цього комплекту: для форм, де ціль не
        # розібрати, це єдина ознака, що дія стосується його.
        $actionText = "$($Action.Command) $($Action.Arguments) $($Action.WorkingDirectory) $($definition.CommandText)"
        $expandedText = ([string](Expand-BRAVOTaskActionVariable -Text $actionText).Text).Replace('/', '\')
        $namesKit = $expandedText -match ('(?i)' + [regex]::Escape($Root) + '(?![^\\"''\s;,)])')
        $mentionsKit = $actionText -match '(?i)BRAVO_[A-Za-z0-9_]*\.ps1'
        $describe = {
            param($Kind, $ConfigPath, $TargetDirectory, $Detail)
            [pscustomobject]@{
                Kind = $Kind; ConfigPath = $ConfigPath; TargetDirectory = $TargetDirectory
                Detail = $Detail; MentionsKit = $mentionsKit; NamesKit = $namesKit
            }
        }
        $findings = @(Get-BRAVOTaskConfigPathFinding -Actions @($Action) -LegacyConfigurationValidator { } -TrustedRuntimeRoot $Root)
        if ($findings.Count -eq 0) { return (& $describe 'Wrapper' $null $null 'дія запускає не скрипт BRAVO_*.ps1') }

        # powershell.exe без повного шляху розбирається так само: тут важливо,
        # куди вказує дія, а не який бінарник знайдеться в PATH. Правила pwsh.exe
        # інші, тому з нього береться лише каталог скрипта з явного -File.
        $executableKind = Get-BRAVOActionExecutableKind -Command ([string]$Action.Command)
        $isWindowsPowerShell = @('PowerShell', 'PowerShellUnverified') -contains $executableKind
        $isPwshFile = $executableKind -eq 'Pwsh' -and $definition.Mode -eq 'File'
        if (-not $mentionsKit -or -not ($isWindowsPowerShell -or $isPwshFile)) {
            return (& $describe 'Unreadable' $null $null ([string]$findings[0].Detail))
        }

        # Клас знахідки залежить від ACL і наявності файлу. Тут важливо лише,
        # куди вказує шлях, тому береться саме посилання.
        $workingDirectory = [string]$Action.WorkingDirectory
        $analysis = Get-BRAVOTaskActionConfigPathReference -Definition $definition -WorkingDirectory $workingDirectory -TrustedRuntimeRoot $Root
        $targetPath = $null
        $targetDirectory = $null
        if (-not [string]::IsNullOrWhiteSpace([string]$analysis.TargetScript)) {
            $targetPath = (Resolve-BRAVOTaskActionPath -Path ([string]$analysis.TargetScript) -WorkingDirectory $workingDirectory).Path
            if ($null -ne $targetPath) { $targetDirectory = [IO.Path]::GetDirectoryName($targetPath) }
        }

        if ($isPwshFile) { return (& $describe 'Unreadable' $null $targetDirectory ([string]$findings[0].Detail)) }

        $references = @($analysis.References)
        foreach ($reference in $references) {
            if ($null -ne $reference.Problem) { & $describe 'Unreadable' $null $targetDirectory ([string]$reference.Problem); continue }
            $resolution = Resolve-BRAVOTaskActionPath -Path ([string]$reference.RawValue) -WorkingDirectory $workingDirectory
            if ($null -eq $resolution.Path) { & $describe 'Unreadable' $null $targetDirectory ([string]$resolution.Reason); continue }
            $kind = $(if ([string]::Equals($resolution.Path, (Join-Path $Root 'BRAVO.config'), [StringComparison]::OrdinalIgnoreCase)) { 'Root' } else { 'Other' })
            & $describe $kind $resolution.Path $targetDirectory $null
        }
        if ($references.Count -gt 0) { return }

        $withoutConfigPath = [bool]$analysis.Modelled
        if (-not $withoutConfigPath -and $definition.Mode -eq 'File' -and $null -eq $definition.Problem -and
            -not (Get-BRAVOScriptDeclaredParameter -ScriptPath $targetPath -TrustedRuntimeRoot $Root).Known) {
            # Модуль не читає param() скрипта, якщо ACL каталогу слабкий чи цілі
            # немає. Відсутність -ConfigPath видно й без нього: усі токени після
            # скрипта — звичайні прапорці або значення, жоден не схожий на
            # скорочення -ConfigPath (довші за три літери вже дали б посилання).
            $tail = @(@($definition.Tokens) | Select-Object -Skip ([int]$definition.ModeIndex + 2))
            $withoutConfigPath = @($tail | Where-Object { $_ -match '^-' -and $_ -notmatch '(?i)^-(?!c(o(n)?)?$)[a-z][a-z0-9_]*$' }).Count -eq 0
        }
        if ($withoutConfigPath) { return (& $describe 'None' $null $targetDirectory $null) }
        return (& $describe 'Unreadable' $null $targetDirectory ([string]$analysis.Reason))
    }

    $root = [IO.Path]::GetFullPath($RuntimeRoot).TrimEnd('\')
    $toFolder = { param([string]$Path) ('\' + $Path.Trim('\') + '\').Replace('\\', '\') }
    $items = New-Object System.Collections.Generic.List[object]
    $problems = New-Object System.Collections.Generic.List[string]
    $module = $null
    $moduleWasLoaded = $false
    try {
        $installerNames = @(Get-BRAVODeployInstallerTaskLiteral -StagedRoot $StagedRoot -Key TaskName)
        if ([string]::IsNullOrWhiteSpace($InstallerTaskPath)) {
            $InstallerTaskPath = [string]@(Get-BRAVODeployInstallerTaskLiteral -StagedRoot $StagedRoot -Key TaskPath)[0]
        }
        if ($installerNames.Count -eq 0 -or [string]::IsNullOrWhiteSpace($InstallerTaskPath)) { throw 'у новому комплекті не знайдено імен або папки завдань' }
        $installerFolder = & $toFolder $InstallerTaskPath
        $kitFolders = @((& $toFolder $TaskPath), $installerFolder)
        $modulePath = Join-Path $StagedRoot 'modules\BRAVO.SchedulerDiagnostics\BRAVO.SchedulerDiagnostics.psd1'
        $moduleBase = [IO.Path]::GetDirectoryName([IO.Path]::GetFullPath($modulePath))
        $moduleWasLoaded = @(Get-Module -Name 'BRAVO.SchedulerDiagnostics' | Where-Object { $_.ModuleBase -eq $moduleBase }).Count -gt 0
        $module = Import-Module -Name $modulePath -PassThru -ErrorAction Stop
        if ($null -eq $RootFolder) {
            $service = New-Object -ComObject 'Schedule.Service'
            $service.Connect()
            $RootFolder = $service.GetFolder('\')
        }

        $pending = New-Object 'System.Collections.Generic.Queue[object]'
        $pending.Enqueue($RootFolder)
        while ($pending.Count -gt 0) {
            $folder = $pending.Dequeue()
            $folderPath = & $toFolder ([string]$folder.Path)
            $inKitFolder = $kitFolders -contains $folderPath
            # Збій у сторонній папці не приховує решти й не зупиняє: чужого
            # оператор не виправить. Зупиняє лише те, що закриває папку комплекту.
            $folderTasks = @()
            $subFolders = @()
            # 1 = TASK_ENUM_HIDDEN: приховані завдання теж рахуються.
            try { $folderTasks = @($folder.GetTasks(1)) } catch {
                if ($inKitFolder) { $problems.Add("папка $folderPath ($($_.Exception.GetType().Name))") }
                else { $items.Add([pscustomobject]@{ Task = "папка $folderPath"; Kind = 'Unseen'; ConfigPath = $null; Detail = $null; InstallerOwned = $false }) }
            }
            try { $subFolders = @($folder.GetFolders(0)) } catch {
                if (@($kitFolders | Where-Object { $_ -ne $folderPath -and $_.StartsWith($folderPath, [StringComparison]::OrdinalIgnoreCase) }).Count -gt 0) {
                    $problems.Add("підпапки $folderPath ($($_.Exception.GetType().Name))")
                } else { $items.Add([pscustomobject]@{ Task = "підпапки $folderPath"; Kind = 'Unseen'; ConfigPath = $null; Detail = $null; InstallerOwned = $false }) }
            }
            foreach ($task in $folderTasks) {
                $taskName = $folderPath + '?'
                $taskXml = ''
                try {
                    $taskName = [string]$task.Path
                    $installerOwned = $folderPath -eq $installerFolder -and $installerNames -contains ($taskName -split '\\')[-1]
                    $taskXml = [string]$task.Xml
                    $actions = @(& $module { param($Xml) ConvertFrom-BRAVOTaskXmlExecAction -TaskXml $Xml } $taskXml)
                    foreach ($action in $actions) {
                        # $null — дія не Exec (COM-обробник): запускає не скрипт.
                        $results = $(if ($null -eq $action) {
                            [pscustomobject]@{ Kind = 'Wrapper'; ConfigPath = $null; TargetDirectory = $null; Detail = 'дія не запускає програму'; MentionsKit = $false; NamesKit = $false }
                        } else { & $module $classifier $action $root })
                        foreach ($result in @($results)) {
                            if ($null -eq $result) { continue }
                            $kind = [string]$result.Kind
                            $detail = [string]$result.Detail
                            $targetDirectory = [string]$result.TargetDirectory
                            $otherKit = $targetDirectory -ne '' -and
                                -not [string]::Equals($targetDirectory.TrimEnd('\'), $root, [StringComparison]::OrdinalIgnoreCase)
                            $tied = -not $otherKit -and ($targetDirectory -ne '' -or $kind -eq 'Root' -or $result.NamesKit)
                            if ($installerOwned) {
                                if ($otherKit) { $kind = 'OtherKit'; $detail = $targetDirectory }
                            } else {
                                # Таке завдання оновлення не перезаписує. Поза папкою
                                # комплекту чуже завдання не згадується взагалі.
                                if (-not $inKitFolder -and -not $tied -and ($otherKit -or -not $result.MentionsKit)) { continue }
                                if (-not $tied -or $kind -eq 'Wrapper') { $kind = 'Unrelated' }
                            }
                            $items.Add([pscustomobject]@{
                                Task = $taskName
                                Kind = $kind
                                ConfigPath = $result.ConfigPath
                                Detail = $detail
                                InstallerOwned = $installerOwned
                            })
                        }
                    }
                } catch {
                    # Нерозібране стороннє завдання, у тексті якого є каталог комплекту, — наше.
                    if ($inKitFolder -or $taskXml.IndexOf($root, [StringComparison]::OrdinalIgnoreCase) -ge 0) {
                        $problems.Add("$taskName ($($_.Exception.GetType().Name))")
                    } else { $items.Add([pscustomobject]@{ Task = $taskName; Kind = 'Unseen'; ConfigPath = $null; Detail = $null; InstallerOwned = $false }) }
                }
            }
            foreach ($subFolder in $subFolders) {
                if ([string]$subFolder.Path -eq '\Microsoft') { continue }
                $pending.Enqueue($subFolder)
            }
        }
    } catch {
        $problems.Add("перелік завдань ($($_.Exception.Message))")
    } finally {
        if ($null -ne $module -and -not $moduleWasLoaded) { Remove-Module -ModuleInfo $module -Force -ErrorAction SilentlyContinue }
    }

    return [pscustomobject]@{ Items = $items.ToArray(); Problems = $problems.ToArray() }
}

function Get-BRAVODeployTaskConfigPathDecision {
    # Оновлення перереєстровує завдання без -ConfigPath. Завдання, яке працює з
    # іншим файлом або каталогом, мовчки втратило б свої налаштування; дію, яку
    # не вдалося прочитати, вважаємо таким завданням. Немає завдань — немає ризику.
    # Обходу немає навмисно, тому кожна зупинка називає дію, яка її знімає.
    param(
        [AllowNull()][AllowEmptyCollection()][object[]]$Items,
        [AllowNull()][AllowEmptyCollection()][string[]]$Problems,
        [Parameter(Mandatory = $true)][string]$RuntimeRoot
    )

    $known = @($Items | Where-Object { $null -ne $_ })
    $foreign = New-Object System.Collections.Generic.List[string]
    $foreignManual = New-Object System.Collections.Generic.List[string]
    $overwritten = New-Object System.Collections.Generic.List[string]
    $unreadable = New-Object System.Collections.Generic.List[string]
    $unrelated = New-Object System.Collections.Generic.List[string]
    $leftover = New-Object System.Collections.Generic.List[string]
    $unseen = New-Object System.Collections.Generic.List[string]
    foreach ($item in $known) {
        $label = "$($item.Task) ($($item.Detail))"
        switch ([string]$item.Kind) {
            'Other' {
                # Значення, не схоже на файл конфігурації, не друкується.
                $label = "$($item.Task) (-ConfigPath " + $(if ([string]$item.ConfigPath -match '(?i)\.config$') { [string]$item.ConfigPath } else { 'шлях не .config' }) + ')'
                if ($item.InstallerOwned) { $foreign.Add($label) } else { $foreignManual.Add($label) }
            }
            'OtherKit' { $foreign.Add("$($item.Task) (комплект у $($item.Detail))") }
            'Root' { if (-not $item.InstallerOwned) { $leftover.Add([string]$item.Task) } }
            'Unseen' { $unseen.Add([string]$item.Task) }
            'Wrapper' { $overwritten.Add($label) }
            'Unreadable' { if ($item.InstallerOwned) { $overwritten.Add($label) } else { $unreadable.Add($label) } }
            'Unrelated' { $unrelated.Add([string]$item.Task) }
        }
    }
    $broken = @(@($Problems) | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })

    $list = { param($Values) (@($Values | Select-Object -Unique) -join '; ') + '. ' }
    $facts = @()
    if ($foreign.Count -gt 0) {
        $facts += 'завдання працюють не з BRAVO.config каталогу ' + $RuntimeRoot + ': ' + (& $list $foreign.ToArray()) +
            'Перенесіть потрібні налаштування звідти в BRAVO.local.config у ' + $RuntimeRoot +
            ' і перереєструйте завдання встановленим там комплектом: BRAVO_TASKS_INSTALL.ps1 без -ConfigPath. ' +
            'Завдання, яке й тоді лишиться в переліку, видаліть: потрібне оновлення створить заново. ' +
            'Якщо комплект з іншого каталогу має працювати й далі, задайте цьому окрему папку завдань: schedulerSettings.TaskPath у BRAVO.local.config.'
    }
    if ($leftover.Count -gt 0) {
        # Ні інсталятор, ні деінсталятор 5.3 завдань з іншим іменем чи папкою не чіпають.
        $facts += 'оновлення створить завдання поруч з наявними, а ці лишаться й далі працюватимуть зі старим BRAVO.config: ' + (& $list $leftover.ToArray()) +
            'Перенесіть потрібні налаштування в BRAVO.local.config. Якщо папку завдань задано в BRAVO.config, перенесіть і schedulerSettings.TaskPath. ' +
            'Решту цих завдань видаліть безпосередньо перед повторним запуском; якщо це окреме власне завдання, досить прибрати з нього -ConfigPath.'
    }
    if ($foreignManual.Count -gt 0) {
        $facts += 'власні завдання запускають цей комплект з іншою конфігурацією: ' + (& $list $foreignManual.ToArray()) +
            'Перенесіть потрібні налаштування в BRAVO.local.config, а в цих завданнях приберіть -ConfigPath або видаліть їх.'
    }
    if ($overwritten.Count -gt 0) {
        $facts += 'оновлення замінить своїми завдання, дію яких не розпізнано як запуск комплекту: ' + (& $list $overwritten.ToArray()) +
            'Якщо власна дія потрібна, перенесіть її в завдання з іншим іменем (а налаштування, які вона передає, — у BRAVO.local.config), ' +
            'а ці видаліть: оновлення створить свої.'
    }
    if ($unreadable.Count -gt 0) {
        $facts += 'не вдалося визначити, з якою конфігурацією власні завдання запускають цей комплект: ' + (& $list $unreadable.ToArray()) +
            'Запишіть їхню дію як ' + (Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe') +
            ' -NoProfile -File "' + (Join-Path $RuntimeRoot 'BRAVO_ARCHIV.ps1') + '" (або інший скрипт комплекту) без -ConfigPath, або видаліть їх.'
    }
    if ($broken.Count -gt 0) {
        $facts += 'не вдалося прочитати завдання: ' + (& $list $broken) +
            'Виправте або видаліть назване завдання; якщо названо папку чи весь перелік, перевірте доступ до неї і чи працює служба Schedule.'
    }

    $allowed = $facts.Count -eq 0
    if (-not $allowed) {
        $severity = 'Error'
        $message = 'Планувальник: ' + ($facts -join ' Також: ') + ' Runtime не змінено. -AcceptConfigDefaults цієї перевірки не вимикає.'
    } else {
        $severity = 'Ok'
        $message = $(if ($known.Count -eq $unrelated.Count + $unseen.Count) { 'завдань комплекту в Планувальнику немає' }
            else { 'завдання комплекту не використовують іншого файлу конфігурації' })
    }
    if ($unrelated.Count -gt 0) {
        if ($allowed) { $severity = 'Warning'; $message += '.' }
        $message += " Зв'язку цих завдань з комплектом у " + $RuntimeRoot + ' не встановлено, оновлення їх не змінює: ' +
            (& $list $unrelated.ToArray()) + 'Якщо вони його запускають, перевірте, яку конфігурацію передають.'
    }
    if ($unseen.Count -gt 0) {
        if ($allowed) { if ($severity -eq 'Ok') { $message += '.' }; $severity = 'Warning' }
        $message += ' Не вдалося прочитати сторонні завдання чи папки: ' + (& $list $unseen.ToArray()) +
            'Оновлення їх не змінює; перевірте самі, чи не запускають вони комплект у ' + $RuntimeRoot + '.'
    }
    return [pscustomobject]@{
        Allowed              = $allowed
        Severity             = $severity
        TasksUseLegacyConfig = (@($known | Where-Object { [string]$_.Kind -eq 'Root' }).Count -gt 0)
        Message              = $message
    }
}

function Get-BRAVODeployLocalConfigDecision {
    # Рішення за звітом Get-BRAVOConfigSiteDelta.ps1 -ValidateLocalConfigOnly.
    # Файл, який новий комплект відхилить, зупиняє оновлення завжди:
    # -AcceptConfigDefaults стосується дефолтів, а з таким файлом комплект
    # узагалі не запуститься. Значень у звіті немає, лише ключі.
    param(
        [AllowNull()][AllowEmptyString()][string]$ReportText,
        [AllowNull()][AllowEmptyString()][string]$ReportError
    )

    $captions = [ordered]@{
        Unreadable    = 'файл не читається як набір даних @{ ... }'
        SchemaVersion = 'непідтримуване значення configSchemaVersion'
        Denied        = 'ключі, які новий комплект не дозволяє задавати в цьому файлі (приберіть їх)'
        Type          = 'неправильний тип значення'
        Value         = 'недопустиме значення'
        UnknownKey    = 'невідомі ключі'
        Weakened      = 'значення послаблює захист'
        Other         = 'інші порушення'
    }
    $found = @{}
    $completed = $false
    $localTaskPath = ''
    $inert = New-Object System.Collections.Generic.List[string]
    foreach ($line in ([string]$ReportText -split "`r?`n")) {
        if ($line.Trim() -eq 'BRAVO_LOCAL_CONFIG_CHECK=END') { $completed = $true; continue }
        if ($line.StartsWith('BRAVO_LOCAL_CONFIG_TASKPATH=')) { $localTaskPath = $line.Substring(28).Trim(); continue }
        $inertMatch = [regex]::Match($line.Trim(), '^BRAVO_LOCAL_CONFIG_INERT=([^|]+)\|(.*)$')
        if ($inertMatch.Success) {
            $primary = $inertMatch.Groups[2].Value
            $inert.Add($inertMatch.Groups[1].Value + $(if ($primary) { " (задавайте $primary)" } else { '' }))
            continue
        }
        $match = [regex]::Match($line.Trim(), '^([A-Za-z]+)\|(.*)$')
        if (-not $match.Success) { continue }
        $category = $match.Groups[1].Value
        if (-not $captions.Contains($category)) { $category = 'Other' }
        if (-not $found.ContainsKey($category)) { $found[$category] = New-Object System.Collections.Generic.List[string] }
        $found[$category].Add($match.Groups[2].Value)
    }

    $reasons = @()
    foreach ($category in @($captions.Keys)) {
        if (-not $found.ContainsKey($category)) { continue }
        if ($category -eq 'Unreadable') {
            $lineNumber = [string]$found[$category][0]
            $reasons += $captions[$category] + $(if ($lineNumber -match '^[1-9]\d*$') { " (помилка в рядку $lineNumber)" } else { '' })
        } elseif ($category -eq 'SchemaVersion') {
            $reasons += $captions[$category]
        } else {
            $reasons += $captions[$category] + ': ' + ($found[$category].ToArray() -join ', ')
        }
    }
    if ($reasons.Count -eq 0 -and (-not $completed -or -not [string]::IsNullOrWhiteSpace($ReportError))) {
        $reasons += 'перевірку не виконано' + $(if ([string]::IsNullOrWhiteSpace($ReportError)) { '' } else { " ($ReportError)" })
    }

    $allowed = $reasons.Count -eq 0
    $message = $(if ($allowed) {
        'BRAVO.local.config: синтаксис, ключі, типи значень і правила захисту нового комплекту дотримано; ' +
        'повне завантаження конфігурації перевіряється лише після заміни файлів'
    } else {
        'новий комплект не прийме BRAVO.local.config: ' + ($reasons -join '; ') +
        '. Runtime не змінено. Виправте файл і повторіть запуск; -AcceptConfigDefaults цієї перевірки не вимикає.'
    })
    if ($inert.Count -gt 0) {
        $message += $(if ($message.EndsWith('.')) { ' ' } else { '. ' }) +
            'Ключі BRAVO.local.config, які новий комплект не застосовує: ' + ($inert.ToArray() -join ', ') + '.'
    }
    return [pscustomobject]@{
        Allowed  = $allowed
        Severity = $(if (-not $allowed) { 'Error' } elseif ($inert.Count -gt 0) { 'Warning' } else { 'Ok' })
        TaskPath = $localTaskPath
        Message  = $message
    }
}

function Get-BRAVODeployConfigDeltaFailureText {
    # Причина за кодом завершення Get-BRAVOConfigSiteDelta.ps1. Його stderr
    # може містити рядок із файлу, тому оператор бачить лише цей текст.
    param([Parameter(Mandatory = $true)][int]$ExitCode)
    switch ($ExitCode) {
        2 { return 'BRAVO.config не вдалося виконати, код 2' }
        3 { return 'BRAVO.local.config не читається, код 3' }
        default { return "Get-BRAVOConfigSiteDelta.ps1 завершився кодом $ExitCode" }
    }
}

function Get-BRAVODeployLegacyConfigDecision {
    <#
        Рішення за текстом Get-BRAVOConfigSiteDelta.ps1 (файл -OutputPath).

            є неперенесені налаштування сервера       -> ЗАБОРОНЕНО
            те саме з -AcceptConfigDefaults           -> дозволено, гучний запис
            лише заводські значення 5.2.6             -> дозволено, попередження
            порівняння не виконалось                  -> ЗАБОРОНЕНО; той самий
                                                         override, гучний запис
            змінено обчислюване: що і куди копіюється -> ЗАБОРОНЕНО; той самий
                                                         override
            змінено лише невідомі дефолтам ключі      -> дозволено, попередження

        Ключі, які 5.3 не дозволяє в BRAVO.local.config або чиї значення не
        прийме, теж зупиняють, але названі окремо: порада «перенесіть» для них
        завела б оператора у відмову завантажувача.

        Повідомлення називають лише ключі: значення можуть бути чутливими.
        Похідні поля дельта відсіює сама; невідомий ключ, що лишився, змінено
        вручну або він більше не використовується.
    #>
    param(
        [AllowNull()][AllowEmptyString()][string]$DeltaText,
        [AllowNull()][AllowEmptyString()][string]$DeltaError,
        [switch]$AcceptConfigDefaults
    )

    $pending = New-Object System.Collections.Generic.List[string]
    $factory = New-Object System.Collections.Generic.List[string]
    $unknown = New-Object System.Collections.Generic.List[string]
    $denied = New-Object System.Collections.Generic.List[string]
    $rejected = New-Object System.Collections.Generic.List[string]
    $computed = New-Object System.Collections.Generic.List[string]
    $discovery = New-Object System.Collections.Generic.List[string]
    $isReadable = [string]::IsNullOrWhiteSpace($DeltaError) -and
        -not [string]::IsNullOrWhiteSpace($DeltaText) -and
        [regex]::IsMatch($DeltaText, '(?m)^@\{\s*$') -and [regex]::IsMatch($DeltaText, '(?m)^\}\s*$')

    if ($isReadable) {
        foreach ($line in ($DeltaText -split "`r?`n")) {
            $conflict = [regex]::Match($line, "^    # \[РОЗБІЖНІСТЬ DISCOVERY\] '([^']+)': (.*)$")
            if ($conflict.Success) { [void]$discovery.Add($conflict.Groups[1].Value + ': ' + $conflict.Groups[2].Value.Trim()); continue }
            $manual = [regex]::Match($line, "^    # \[УВАГА: .*\] '([^']+)'")
            if ($manual.Success) { [void]$pending.Add($manual.Groups[1].Value); continue }
            $refused = [regex]::Match($line, "^    # \[НЕ (ПЕРЕНОСИТИ|ПРИЙМАЄТЬСЯ): [^\]]*\] '([^']+)'")
            if ($refused.Success) {
                if ($refused.Groups[1].Value -eq 'ПЕРЕНОСИТИ') { [void]$denied.Add($refused.Groups[2].Value) }
                else { [void]$rejected.Add($refused.Groups[2].Value) }
                continue
            }
            $scope = [regex]::Match($line, "^    # \[(?:ЗМІНЕНО|НЕ ЗВІРЕНО) ОБЧИСЛЮВАНЕ: [^\]]*\] '([^']+)'")
            if ($scope.Success) { [void]$computed.Add($scope.Groups[1].Value); continue }
            $ignored = [regex]::Match($line, "^    # \[ЗМІННА НЕ ПЕРЕНОСИТЬСЯ: [^\]]*\] '([^']+)'")
            if ($ignored.Success) { [void]$unknown.Add($ignored.Groups[1].Value); continue }
            $entry = [regex]::Match($line, "^    '([^']+)' = (.*)$")
            if (-not $entry.Success) { continue }
            $path = $entry.Groups[1].Value
            $value = $entry.Groups[2].Value
            if ($value.Contains('  # НЕВІДОМИЙ ')) { [void]$unknown.Add($path); continue }
            if ($value.Contains('  # УВАГА: заблокує активацію ')) { [void]$rejected.Add($path); continue }
            if ($script:BRAVODeployLegacyFactoryLiteral.ContainsKey($path) -and
                $script:BRAVODeployLegacyFactoryLiteral[$path] -ceq $value.Trim()) {
                [void]$factory.Add($path)
                continue
            }
            [void]$pending.Add($path)
        }
    }

    $lost = @($pending.ToArray()) + @($denied.ToArray()) + @($rejected.ToArray()) + @($computed.ToArray())
    # Розбіжність discoverySettings -AcceptConfigDefaults не обходить: це не
    # перехід на дефолт, а інший каталог джерел.
    $allowed = $isReadable -and $lost.Count -eq 0 -and $discovery.Count -eq 0
    $overrideUsed = (-not $allowed) -and [bool]$AcceptConfigDefaults -and $discovery.Count -eq 0
    if ($allowed) {
        $severity = 'Ok'
        $message = 'налаштування BRAVO.config перенесено в BRAVO.local.config'
        if ($factory.Count -gt 0) {
            $severity = 'Warning'
            $message = 'власних неперенесених налаштувань у BRAVO.config немає. Після оновлення діятимуть ' +
                'нові дефолти 5.3 для: ' + ($factory.ToArray() -join ', ') +
                '. Якщо старе значення потрібне, перенесіть його в BRAVO.local.config.'
        }
        if ($unknown.Count -gt 0) { $severity = 'Warning' }
    } elseif ($overrideUsed) {
        $severity = 'Warning'
        $message = 'BRAVO.config НЕ ПЕРЕНЕСЕНО, цю перевірку пропущено ЗА ЯВНИМ РІШЕННЯМ ОПЕРАТОРА (-AcceptConfigDefaults). ' +
            $(if ($isReadable) { 'На дефолти перейдуть: ' + ($lost -join ', ') + '.' }
              else { 'Порівняти конфігурацію не вдалося, перелік змін невідомий.' })
    } elseif ($isReadable -and $lost.Count -eq 0) {
        $severity = 'Error'
        $message = ''
    } elseif ($isReadable) {
        $severity = 'Error'
        $message = 'налаштування BRAVO.config після оновлення не діятимуть: файл більше не читається. Runtime не змінено.'
        if ($pending.Count -gt 0) {
            $message += ' Не перенесено в BRAVO.local.config: ' + ($pending.ToArray() -join ', ') +
                '. Перенесіть потрібні рядки в пласкій формі ''ключ'' = значення, без configSchemaVersion = 2 ' +
                'і без ключів, яких немає у встановленій версії: після відкату цей самий файл читатиме старий комплект.'
        }
        if ($denied.Count -gt 0) {
            $message += ' НЕ переносьте, новий комплект не дозволяє їх у BRAVO.local.config: ' + ($denied.ToArray() -join ', ') +
                '. Для них діятимуть значення комплекту; якщо сервер без старих значень не працює, не оновлюйте його.'
        }
        if ($rejected.Count -gt 0) {
            $message += ' Старе значення новий комплект не прийме: ' + ($rejected.ToArray() -join ', ') +
                '. Перенесіть їх з допустимим значенням або лишіть дефолт.'
        }
        if ($computed.Count -gt 0) {
            $message += ' Змінено обчислювані значення, які визначають, що і куди копіюється: ' + ($computed.ToArray() -join ', ') +
                '. Новий комплект обчислює їх сам, тож, наприклад, додатковий архів перестав би створюватися. ' +
                'Приберіть ці зміни з BRAVO.config і задайте потрібне ключами pathSettings, discoverySettings, componentSettings ' +
                'або bravoSettings.ArchivePrefix; якщо ними цього не виразити, не оновлюйте сервер.'
        }
        $message += ' Повторіть запуск; якщо для решти дефолти влаштовують, додайте -AcceptConfigDefaults.'
    } else {
        $severity = 'Error'
        $message = 'не вдалося порівняти BRAVO.config з дефолтами нового комплекту' +
            $(if ([string]::IsNullOrWhiteSpace($DeltaError)) { '' } else { ' (' + $DeltaError + ')' }) +
            '. Runtime не змінено. Без порівняння оновлення могло б мовчки перевести сервер на дефолти. ' +
            'Свідомо продовжити без нього можна з -AcceptConfigDefaults; інших перевірок цей параметр не вимикає.'
    }
    if ($unknown.Count -gt 0) {
        $message += $(if ($message.EndsWith('.')) { ' ' } else { '. ' }) +
            'У BRAVO.config є змінені або власні значення, яких 5.3 звідти не бере: ' + ($unknown.ToArray() -join ', ') +
            '. Переносити їх марно; перевірте, чи не потрібне інше налаштування.'
    }
    if ($discovery.Count -gt 0) {
        $message = ($message + ' Значення discoverySettings у BRAVO.config і BRAVO.local.config різні: ' +
            ($discovery.ToArray() -join '; ') +
            '. Досі діяло значення BRAVO.config, після оновлення діятиме BRAVO.local.config, тобто архівуватиметься інший каталог. ' +
            'Runtime не змінено. Щоб лишити поточний каталог, впишіть у BRAVO.local.config значення з BRAVO.config ' +
            '(якщо там (auto) — приберіть ключ); щоб свідомо перейти на новий, впишіть те саме значення в BRAVO.config. ' +
            'Повторіть запуск; -AcceptConfigDefaults цієї перевірки не вимикає.').TrimStart()
    }

    return [pscustomobject]@{
        Allowed          = ($allowed -or $overrideUsed)
        Severity         = $severity
        OverrideUsed     = $overrideUsed
        PendingPaths     = $pending.ToArray()
        FactoryPaths     = $factory.ToArray()
        DeniedPaths      = $denied.ToArray()
        RejectedPaths    = $rejected.ToArray()
        ComputedPaths    = $computed.ToArray()
        DiscoveryConflicts = $discovery.ToArray()
        UnknownPaths     = $unknown.ToArray()
        UnknownPathCount = $unknown.Count
        Message          = $message
    }
}
