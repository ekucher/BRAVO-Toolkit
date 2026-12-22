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

function Get-BRAVODeployTaskConfigPathReport {
    <#
        Який файл конфігурації передають завдання комплекту. Лише читання.

        Аргументи завдань розбирає BRAVO.SchedulerDiagnostics з комплекту в
        staging (викликач перед цим звірив його з RUNTIME_MANIFEST.json);
        другого розбору тут немає. Елемент Items: Task, Kind, ConfigPath, Detail.

            Root        -ConfigPath вказує на BRAVO.config цього каталогу
            None        -ConfigPath немає
            Other       -ConfigPath вказує на інший файл
            OtherKit    завдання з папки комплекту запускає інший каталог
            Unreadable  дію завдання не розібрано

        Папка \Microsoft пропускається: завдань BRAVO там немає, а нечитабельне
        системне завдання зупиняло б оновлення без причини.
    #>
    param(
        [Parameter(Mandatory = $true)][string]$StagedRoot,
        [Parameter(Mandatory = $true)][string]$RuntimeRoot,
        [Parameter(Mandatory = $true)][string]$TaskPath,
        # Коренева папка Планувальника; за замовчуванням — цього сервера.
        [AllowNull()]$RootFolder
    )

    $classifier = {
        param($Action, [string]$Root)

        $describe = {
            param($Kind, $ConfigPath, $TargetDirectory, $Detail)
            [pscustomobject]@{ Kind = $Kind; ConfigPath = $ConfigPath; TargetDirectory = $TargetDirectory; Detail = $Detail; MentionsKit = $true }
        }
        $findings = @(Get-BRAVOTaskConfigPathFinding -Actions @($Action) -LegacyConfigurationValidator { } -TrustedRuntimeRoot $Root)
        if ($findings.Count -eq 0) { return }

        $definition = Get-BRAVOPowerShellActionDefinition -Arguments ([string]$Action.Arguments)
        $mentionsKit = ("$($Action.Command) $($Action.Arguments) $($Action.WorkingDirectory) $($definition.CommandText)" -match '(?i)BRAVO_[A-Za-z0-9_]*\.ps1')
        if ((Get-BRAVOActionExecutableKind -Command ([string]$Action.Command)) -ne 'PowerShell' -or -not $mentionsKit) {
            $unreadable = & $describe 'Unreadable' $null $null ([string]$findings[0].Detail)
            $unreadable.MentionsKit = $mentionsKit
            return $unreadable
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
    $kitTaskPath = '\' + $TaskPath.Trim('\') + '\'
    if ($kitTaskPath -eq '\\') { $kitTaskPath = '\' }
    $items = New-Object System.Collections.Generic.List[object]
    $problems = New-Object System.Collections.Generic.List[string]
    $module = $null
    $moduleWasLoaded = $false
    try {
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
            # 1 = TASK_ENUM_HIDDEN: приховані завдання теж рахуються.
            foreach ($task in @($folder.GetTasks(1))) {
                $taskName = [string]$task.Path
                $inKitFolder = $taskName.StartsWith($kitTaskPath, [StringComparison]::OrdinalIgnoreCase)
                try {
                    $taskXml = [string]$task.Xml
                    $actions = @(& $module { param($Xml) ConvertFrom-BRAVOTaskXmlExecAction -TaskXml $Xml } $taskXml)
                    foreach ($action in $actions) {
                        if ($null -eq $action) { continue }
                        foreach ($result in @(& $module $classifier $action $root)) {
                            if ($null -eq $result) { continue }
                            $kind = [string]$result.Kind
                            $otherKit = $null -ne $result.TargetDirectory -and
                                -not [string]::Equals(([string]$result.TargetDirectory).TrimEnd('\'), $root, [StringComparison]::OrdinalIgnoreCase)
                            if (-not $inKitFolder) {
                                # Чуже завдання оновлення не зачіпає.
                                if ($otherKit -or -not $result.MentionsKit) { continue }
                            } elseif ($otherKit) {
                                $kind = 'OtherKit'
                            }
                            $items.Add([pscustomobject]@{
                                Task = $taskName
                                Kind = $kind
                                ConfigPath = $result.ConfigPath
                                Detail = $(if ($kind -eq 'OtherKit') { [string]$result.TargetDirectory } else { [string]$result.Detail })
                            })
                        }
                    }
                } catch {
                    $problems.Add("$taskName ($($_.Exception.GetType().Name))")
                }
            }
            foreach ($subFolder in @($folder.GetFolders(0))) {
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
    param(
        [AllowNull()][AllowEmptyCollection()][object[]]$Items,
        [AllowNull()][AllowEmptyCollection()][string[]]$Problems,
        [Parameter(Mandatory = $true)][string]$RuntimeRoot,
        [switch]$AcceptConfigDefaults
    )

    $known = @($Items | Where-Object { $null -ne $_ })
    $foreign = New-Object System.Collections.Generic.List[string]
    $unreadable = New-Object System.Collections.Generic.List[string]
    foreach ($item in $known) {
        switch ([string]$item.Kind) {
            'Other' {
                # Значення, не схоже на файл конфігурації, не друкується.
                $shown = $(if ([string]$item.ConfigPath -match '(?i)\.config$') { [string]$item.ConfigPath } else { 'шлях не .config' })
                $foreign.Add("$($item.Task) (-ConfigPath $shown)")
            }
            'OtherKit' { $foreign.Add("$($item.Task) (комплект у $($item.Detail))") }
            'Unreadable' { $unreadable.Add("$($item.Task) ($($item.Detail))") }
        }
    }
    foreach ($problem in @($Problems)) {
        if (-not [string]::IsNullOrWhiteSpace($problem)) { $unreadable.Add($problem) }
    }

    $allowed = $foreign.Count -eq 0 -and $unreadable.Count -eq 0
    $overrideUsed = (-not $allowed) -and [bool]$AcceptConfigDefaults
    $facts = @()
    if ($foreign.Count -gt 0) {
        $facts += 'завдання Планувальника працюють не з BRAVO.config каталогу ' + $RuntimeRoot + ': ' +
            (@($foreign.ToArray() | Select-Object -Unique) -join '; ') + '.'
    }
    if ($unreadable.Count -gt 0) {
        $facts += 'не вдалося визначити, яку конфігурацію використовують завдання: ' +
            (@($unreadable.ToArray() | Select-Object -Unique) -join '; ') + '.'
    }
    if ($allowed) {
        $severity = 'Ok'
        $message = $(if ($known.Count -eq 0) { 'завдань комплекту в Планувальнику немає' }
            else { 'завдання комплекту не використовують іншого файлу конфігурації' })
    } elseif ($overrideUsed) {
        $severity = 'Warning'
        $message = 'ОНОВЛЕННЯ ТРИВАЄ ЗА ЯВНИМ РІШЕННЯМ ОПЕРАТОРА (-AcceptConfigDefaults): ' + ($facts -join ' ') +
            ' Налаштування, задані лише там, після оновлення не діятимуть.'
    } else {
        $severity = 'Error'
        $message = ($facts -join ' ') + ' Оновлення перереєстровує завдання без -ConfigPath, і налаштування з іншого ' +
            'файлу перестали б діяти. Runtime не змінено. Перенесіть їх у BRAVO.local.config у ' + $RuntimeRoot +
            ', перереєструйте завдання встановленим комплектом (BRAVO_TASKS_INSTALL.ps1 без -ConfigPath) і ' +
            'повторіть запуск. Свідомо продовжити без них можна з -AcceptConfigDefaults.'
    }
    return [pscustomobject]@{
        Allowed              = ($allowed -or $overrideUsed)
        Severity             = $severity
        OverrideUsed         = $overrideUsed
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
    foreach ($line in ([string]$ReportText -split "`r?`n")) {
        if ($line.Trim() -eq 'BRAVO_LOCAL_CONFIG_CHECK=END') { $completed = $true; continue }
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
    return [pscustomobject]@{
        Allowed  = $allowed
        Severity = $(if ($allowed) { 'Ok' } else { 'Error' })
        Message  = $(if ($allowed) { 'BRAVO.local.config приймає новий комплект' } else {
            'новий комплект не прийме BRAVO.local.config: ' + ($reasons -join '; ') +
            '. Runtime не змінено. Виправте файл і повторіть запуск; -AcceptConfigDefaults цієї перевірки не вимикає.'
        })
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
    $isReadable = [string]::IsNullOrWhiteSpace($DeltaError) -and
        -not [string]::IsNullOrWhiteSpace($DeltaText) -and
        [regex]::IsMatch($DeltaText, '(?m)^@\{\s*$') -and [regex]::IsMatch($DeltaText, '(?m)^\}\s*$')

    if ($isReadable) {
        foreach ($line in ($DeltaText -split "`r?`n")) {
            $manual = [regex]::Match($line, "^    # \[УВАГА: .*\] '([^']+)'")
            if ($manual.Success) { [void]$pending.Add($manual.Groups[1].Value); continue }
            $refused = [regex]::Match($line, "^    # \[НЕ (ПЕРЕНОСИТИ|ПРИЙМАЄТЬСЯ): [^\]]*\] '([^']+)'")
            if ($refused.Success) {
                if ($refused.Groups[1].Value -eq 'ПЕРЕНОСИТИ') { [void]$denied.Add($refused.Groups[2].Value) }
                else { [void]$rejected.Add($refused.Groups[2].Value) }
                continue
            }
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

    $lost = @($pending.ToArray()) + @($denied.ToArray()) + @($rejected.ToArray())
    $allowed = $isReadable -and $lost.Count -eq 0
    $overrideUsed = (-not $allowed) -and [bool]$AcceptConfigDefaults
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
        $message = 'BRAVO.config НЕ ПЕРЕНЕСЕНО, ОНОВЛЕННЯ ТРИВАЄ ЗА ЯВНИМ РІШЕННЯМ ОПЕРАТОРА (-AcceptConfigDefaults). ' +
            $(if ($isReadable) { 'На дефолти перейдуть: ' + ($lost -join ', ') + '.' }
              else { 'Порівняти конфігурацію не вдалося, перелік змін невідомий.' })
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
        $message += ' Повторіть запуск; якщо для решти дефолти влаштовують, додайте -AcceptConfigDefaults.'
    } else {
        $severity = 'Error'
        $message = 'не вдалося порівняти BRAVO.config з дефолтами нового комплекту' +
            $(if ([string]::IsNullOrWhiteSpace($DeltaError)) { '' } else { ' (' + $DeltaError + ')' }) +
            '. Runtime не змінено. Без порівняння оновлення могло б мовчки перевести сервер на дефолти. ' +
            'Свідомо продовжити без нього можна з -AcceptConfigDefaults.'
    }
    if ($unknown.Count -gt 0) {
        $message += $(if ($message.EndsWith('.')) { ' ' } else { '. ' }) +
            'У BRAVO.config змінено ключі, яких 5.3 не читає: ' + ($unknown.ToArray() -join ', ') +
            '. Переносити їх марно; перевірте, чи не потрібне інше налаштування.'
    }

    return [pscustomobject]@{
        Allowed          = ($allowed -or $overrideUsed)
        Severity         = $severity
        OverrideUsed     = $overrideUsed
        PendingPaths     = $pending.ToArray()
        FactoryPaths     = $factory.ToArray()
        DeniedPaths      = $denied.ToArray()
        RejectedPaths    = $rejected.ToArray()
        UnknownPaths     = $unknown.ToArray()
        UnknownPathCount = $unknown.Count
        Message          = $message
    }
}
