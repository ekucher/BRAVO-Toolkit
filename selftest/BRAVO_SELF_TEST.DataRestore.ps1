# Домен-фрагмент self-test: BRAVO_DATA_RESTORE (BRAVO.DataRestore). Dot-sourced
# з кореневого BRAVO_SELF_TEST.ps1 -- НЕ запускається напряму. Успадковує з
# викликача: $root, Test-BRAVOCondition, New-BRAVOSelfTestRuntimeModule,
# $script:failures. Витягнуто без зміни жодного тестового виразу чи -Name
# (behavior-preserving розбиття, Фаза 1 продовження: characterization
# baseline 93 тести DataRestore/*, рядки 7979-11279 оригінального файлу на
# момент витягнення).

    if (Enter-BRAVOSelfTestSection -Name 'DataRestore/PathGuardsFailClosed') { try {
    # ============================================================
    # BRAVO_DATA_RESTORE (rc.2): поведінкові тести чистих функцій
    # відновлення даних. Функції витягуються з runtime за AST в
    # ізольований модуль; залежності від журналу/форматування
    # підмінюються стабами в тому ж SourceText, щоб тест не залежав
    # ані від ініціалізованого журналу, ані від імпорту BRAVO.Console.
    # ============================================================
    $dataRestoreRuntimeTextForTests = [IO.File]::ReadAllText(
        (Join-Path $root "modules\BRAVO.DataRestore\BRAVO.DataRestore.Runtime.ps1"),
        [Text.Encoding]::UTF8
    )
    $dataRestoreTestStubs = @'
function Write-DataRestoreLog {
    param([AllowEmptyString()][string]$Message, [string]$Level = 'INFO', [switch]$Console)
}
function Format-BRAVOFileSize {
    param([long]$Bytes)
    return ("{0} B" -f $Bytes)
}
# Стан для round-5 симуляції служб (fifth restore safety review): реальні
# Get-Service/Stop-Service/Start-Service НІКОЛИ не викликаються цим
# самотестом — ці стаб-функції затінюють однойменні cmdlet-и лише
# всередині ізольованого $dataRestoreModule. New-BRAVOSelfTestRuntimeModule
# екстрагує ЛИШЕ визначення функцій (FunctionDefinitionAst) — верхньорівневі
# `$script:X = @{}` НЕ потрапили б у модуль, тому кожна стаб-функція сама
# лінькво ініціалізує обидва словники при першому виклику.
function Initialize-BRAVOSelfTestServiceState {
    if ($null -eq $script:BRAVOSelfTestServiceStates) { $script:BRAVOSelfTestServiceStates = @{} }
    if ($null -eq $script:BRAVOSelfTestServiceStuck) { $script:BRAVOSelfTestServiceStuck = @{} }
    if ($null -eq $script:BRAVOSelfTestServiceQueryThrows) { $script:BRAVOSelfTestServiceQueryThrows = @{} }
}
function Set-BRAVOSelfTestServiceState {
    param([string]$Name, [string]$Status)
    Initialize-BRAVOSelfTestServiceState
    $script:BRAVOSelfTestServiceStates[$Name] = $Status
}
function Set-BRAVOSelfTestServiceStuck {
    param([string]$Name, [bool]$Stuck)
    Initialize-BRAVOSelfTestServiceState
    $script:BRAVOSelfTestServiceStuck[$Name] = $Stuck
}
function Set-BRAVOSelfTestServiceQueryThrows {
    param([string]$Name, [bool]$Throws)
    Initialize-BRAVOSelfTestServiceState
    $script:BRAVOSelfTestServiceQueryThrows[$Name] = $Throws
}
function Get-Service {
    [CmdletBinding()]
    param([Parameter(Position = 0)][string]$Name)
    Initialize-BRAVOSelfTestServiceState
    # round-7 P1: симуляція транзієнтної помилки SCM-запиту — окремо від
    # "null" (сервіс невідомий), щоб тест міг перевірити both null AND
    # throw незалежно.
    if ($script:BRAVOSelfTestServiceQueryThrows.ContainsKey($Name) -and $script:BRAVOSelfTestServiceQueryThrows[$Name]) {
        throw "симульована транзієнтна помилка SCM для $Name"
    }
    if (-not $script:BRAVOSelfTestServiceStates.ContainsKey($Name)) { return $null }
    # Status уже свіжий на момент створення об'єкта (читання з
    # $script:BRAVOSelfTestServiceStates щойно вище) — Refresh() тут
    # безпечний no-op, а не closure над module-scope зі свого боку.
    $serviceObject = [pscustomobject]@{ Name = $Name; Status = $script:BRAVOSelfTestServiceStates[$Name] }
    Add-Member -InputObject $serviceObject -MemberType ScriptMethod -Name Refresh -Value { }
    return $serviceObject
}
function Stop-Service {
    [CmdletBinding()]
    param([Parameter(Position = 0)][string]$Name, [switch]$Force)
    Initialize-BRAVOSelfTestServiceState
    if (-not ($script:BRAVOSelfTestServiceStuck.ContainsKey($Name) -and $script:BRAVOSelfTestServiceStuck[$Name])) {
        $script:BRAVOSelfTestServiceStates[$Name] = 'Stopped'
    }
}
function Start-Service {
    [CmdletBinding()]
    param([Parameter(Position = 0)][string]$Name)
    Initialize-BRAVOSelfTestServiceState
    $script:BRAVOSelfTestServiceStates[$Name] = 'Running'
}
# Стан для round-6 симуляції KillProcesses (fifth/sixth review): реальні
# Get-Process/Stop-Process НІКОЛИ не викликаються цим самотестом — ті самі
# стаб-функції затінюють однойменні cmdlet-и лише всередині ізольованого
# $dataRestoreModule, ніякий реальний процес не завершується.
function Initialize-BRAVOSelfTestProcessState {
    if ($null -eq $script:BRAVOSelfTestRunningProcessNames) { $script:BRAVOSelfTestRunningProcessNames = @{} }
    if ($null -eq $script:BRAVOSelfTestUnkillableProcessNames) { $script:BRAVOSelfTestUnkillableProcessNames = @{} }
}
function Set-BRAVOSelfTestProcessRunning {
    param([string]$Name, [bool]$Running)
    Initialize-BRAVOSelfTestProcessState
    $script:BRAVOSelfTestRunningProcessNames[$Name] = $Running
}
function Set-BRAVOSelfTestProcessUnkillable {
    param([string]$Name, [bool]$Unkillable)
    Initialize-BRAVOSelfTestProcessState
    $script:BRAVOSelfTestUnkillableProcessNames[$Name] = $Unkillable
}
function Get-Process {
    [CmdletBinding()]
    param([Parameter(Position = 0)][string]$Name)
    Initialize-BRAVOSelfTestProcessState
    if ($script:BRAVOSelfTestRunningProcessNames.ContainsKey($Name) -and $script:BRAVOSelfTestRunningProcessNames[$Name]) {
        return [pscustomobject]@{ Name = $Name; Id = 999999 }
    }
    return $null
}
function Stop-Process {
    [CmdletBinding()]
    param(
        [Parameter(ValueFromPipeline = $true)][object]$InputObject,
        [switch]$Force
    )
    process {
        Initialize-BRAVOSelfTestProcessState
        if ($null -eq $InputObject) { return }
        $procName = [string]$InputObject.Name
        if (-not ($script:BRAVOSelfTestUnkillableProcessNames.ContainsKey($procName) -and $script:BRAVOSelfTestUnkillableProcessNames[$procName])) {
            $script:BRAVOSelfTestRunningProcessNames[$procName] = $false
        }
    }
}
'@
    $dataRestoreModule = New-BRAVOSelfTestRuntimeModule `
        -SourceText ($dataRestoreRuntimeTextForTests + [Environment]::NewLine + $dataRestoreTestStubs) `
        -FunctionNames @(
            'Write-DataRestoreLog',
            'Format-BRAVOFileSize',
            'Initialize-BRAVOSelfTestServiceState',
            'Set-BRAVOSelfTestServiceState',
            'Set-BRAVOSelfTestServiceStuck',
            'Set-BRAVOSelfTestServiceQueryThrows',
            'Get-Service',
            'Stop-Service',
            'Start-Service',
            'Initialize-BRAVOSelfTestProcessState',
            'Set-BRAVOSelfTestProcessRunning',
            'Set-BRAVOSelfTestProcessUnkillable',
            'Get-Process',
            'Stop-Process',
            'Test-BRAVODataRestorePathWithin',
            'Test-BRAVODataRestorePathEquals',
            'Get-BRAVODataRestorePathProbe',
            'Test-BRAVODataRestorePathHasReparseAncestor',
            'Test-BRAVODataRestoreGenerationIdFormat',
            'Test-BRAVODataRestoreMinimumFreeSpaceGB',
            'Test-BRAVODataRestoreFullyQualifiedWindowsPath',
            'ConvertTo-BRAVODataRestoreElevationArgument',
            'Get-BRAVODataRestoreComponentSelection',
            'Get-BRAVODataRestoreOmittedComponentLines',
            'Get-BRAVODataRestoreLiveSourceMap',
            'Test-BRAVODataRestoreStagingSafe',
            'Get-BRAVODataRestoreStagingAdvice',
            'Get-BRAVODataRestorePlan',
            'Get-BRAVODataRestoreGenerationCandidates',
            'Test-BRAVODataRestoreFreeSpace',
            'Test-BRAVODataRestoreServicesAllStopped',
            'Stop-BRAVODataRestoreServices',
            'Restore-BRAVODataRestoreServices',
            'Invoke-BRAVODataRestoreQuiescence',
            'Invoke-BRAVODataRestoreServiceStateChange',
            'Test-BRAVODataRestoreExtractionResult',
            'Get-BRAVODataRestoreLockingProcessText',
            'Invoke-BRAVODataRestoreMoveAside',
            'Undo-BRAVODataRestoreMoveAside',
            'Undo-BRAVODataRestoreCompletedComponents',
            'Get-BRAVODataRestoreRollbackStatusUpdates',
            'Format-BRAVODataRestoreRollbackFailureText',
            'Invoke-BRAVODataRestoreTestFailPoint',
            'Test-BRAVODataRestoreWinSCPListingSucceeded',
            'Test-BRAVODataRestoreArchiveSize',
            'Get-BRAVODataRestoreGenerationIdSortKey',
            'Sort-BRAVODataRestoreManifestNamesByGenerationDescending',
            'New-BRAVODataRestoreWinSCPNamespaceManager'
        ) `
        -PreferLastDefinitionOnDuplicate

    # --- 1. Path guards: некоректний шлях трактується як заборонений ---
    $pathWithinTrue = & $dataRestoreModule {
        Test-BRAVODataRestorePathWithin -Path 'C:\DATA\MODEL\sub' -Directory 'C:\DATA\MODEL'
    }
    $pathWithinFalse = & $dataRestoreModule {
        Test-BRAVODataRestorePathWithin -Path 'C:\DATA\MODEL2' -Directory 'C:\DATA\MODEL'
    }
    $pathWithinSelf = & $dataRestoreModule {
        Test-BRAVODataRestorePathWithin -Path 'C:\DATA\MODEL' -Directory 'C:\DATA\MODEL'
    }
    $pathEqualsTrue = & $dataRestoreModule {
        Test-BRAVODataRestorePathEquals -First 'C:\DATA\model\' -Second 'C:\data\MODEL'
    }
    $pathEqualsInvalid = & $dataRestoreModule {
        Test-BRAVODataRestorePathEquals -First "C:\DATA\`0bad" -Second 'C:\DATA\MODEL'
    }
    Test-BRAVOCondition `
        -Condition (
            $pathWithinTrue -eq $true -and
            $pathWithinFalse -eq $false -and
            $pathWithinSelf -eq $false -and
            $pathEqualsTrue -eq $true -and
            $pathEqualsInvalid -eq $true
        ) `
        -Name "DataRestore/PathGuardsFailClosed" `
        -Failure "Test-BRAVODataRestorePathWithin/PathEquals: 'MODEL2' не всередині 'MODEL', сам каталог не є 'строго всередині', порівняння регістронечутливе, а некоректний шлях має трактуватися як заборонений (true), а не дозволений"

    # --- 2. Вибір компонентів: вимкнений явно запитаний -> відмова ---
    $selectionManifest = ConvertFrom-Json '{"components":{"MODEL":{"Enabled":true},"BLOG":{"Enabled":false},"BRAVOEXCH":{"Enabled":true}}}'
    $selectionAll = & $dataRestoreModule {
        param($m)
        Get-BRAVODataRestoreComponentSelection -Manifest $m -RequestedComponent 'All'
    } $selectionManifest
    $selectionDisabledRejected = $false
    try {
        [void](& $dataRestoreModule {
            param($m)
            Get-BRAVODataRestoreComponentSelection -Manifest $m -RequestedComponent 'BLOG'
        } $selectionManifest)
    } catch {
        $selectionDisabledRejected = $true
    }
    Test-BRAVOCondition `
        -Condition (
            (@($selectionAll) -join ',') -eq 'MODEL,BRAVOEXCH' -and
            $selectionDisabledRejected
        ) `
        -Name "DataRestore/ComponentSelectionRejectsDisabled" `
        -Failure "Get-BRAVODataRestoreComponentSelection має повертати лише увімкнені компоненти в канонічному порядку, а явно запитаний вимкнений компонент — відхиляти помилкою, а не мовчазним пропуском"

    # --- 2a. -Component All: увімкнені компоненти, яких немає в generation ---
    # У 5.3 generation буває COMPLETE без увімкненого компонента; «відновити
    # все» не має мовчки лишати його невідновленим (0 / 1 / N, manifest до 5.3).
    Import-Module -Name (Join-Path $root "modules\BRAVO.ArchiveHelpers\BRAVO.ArchiveHelpers.psd1") -ErrorAction Stop
    $omittedDefinitions = @(
        @{ Type = 'MODEL'; Enabled = $true },
        @{ Type = 'BLOG'; Enabled = $true },
        @{ Type = 'BRAVOEXCH'; Enabled = $true }
    )
    $omittedInvoke = {
        param([string]$ManifestJson, [string]$Requested, [object[]]$Definitions)
        return @(& $dataRestoreModule {
            param($m, $requested, $definitions)
            $selected = @(Get-BRAVODataRestoreComponentSelection -Manifest $m -RequestedComponent $requested)
            @(Get-BRAVODataRestoreOmittedComponentLines -Manifest $m -RequestedComponent $requested `
                -SelectedComponentTypes $selected -ArchiveDefinitions $definitions)
        } (ConvertFrom-Json $ManifestJson) $Requested $Definitions)
    }
    $omittedComponentJson = '{"Enabled":true,"CreateSuccess":true,"IntegritySuccess":true,"HashSuccess":true}'
    $omittedNone = @(& $omittedInvoke ('{"generationId":"20261223_230000","components":{"MODEL":' + $omittedComponentJson + ',"BLOG":' +
        $omittedComponentJson + ',"BRAVOEXCH":' + $omittedComponentJson + '}}') 'All' $omittedDefinitions)
    $omittedOne = @(& $omittedInvoke ('{"generationId":"20261223_230000","components":{"MODEL":' + $omittedComponentJson + ',"BLOG":' +
        $omittedComponentJson + '},"componentScope":{"MODEL":"Planned","BLOG":"Planned","BRAVOEXCH":"NotInstalled"}}') 'All' $omittedDefinitions)
    $omittedMany = @(& $omittedInvoke ('{"generationId":"20261223_230000","components":{"MODEL":' + $omittedComponentJson +
        '},"componentScope":{"MODEL":"Planned","BLOG":"EmptySource","BRAVOEXCH":"NotInstalled"}}') 'All' $omittedDefinitions)
    $omittedLegacy = @(& $omittedInvoke ('{"generationId":"20260101_230000","components":{"MODEL":' + $omittedComponentJson + '}}') 'All' $omittedDefinitions)
    $omittedExplicit = @(& $omittedInvoke ('{"generationId":"20261223_230000","components":{"MODEL":' + $omittedComponentJson +
        '},"componentScope":{"BLOG":"EmptySource"}}') 'MODEL' $omittedDefinitions)
    $omittedDisabledInConfig = @(& $omittedInvoke ('{"generationId":"20261223_230000","components":{"MODEL":' + $omittedComponentJson + '}}') 'All' @(
        @{ Type = 'MODEL'; Enabled = $true }, @{ Type = 'BLOG'; Enabled = $false }, @{ Type = 'BRAVOEXCH'; Enabled = $false }))
    $dataRestoreRuntimeTextForOmitted = [IO.File]::ReadAllText(
        (Join-Path $root 'modules\BRAVO.DataRestore\BRAVO.DataRestore.Runtime.ps1'), [Text.Encoding]::UTF8)
    $omittedPlanIndex = $dataRestoreRuntimeTextForOmitted.IndexOf("Write-BRAVOResultSection -Title 'План відновлення'")
    $omittedConfirmIndex = $dataRestoreRuntimeTextForOmitted.IndexOf('if (-not (Request-BRAVODataRestoreConfirmation')
    $omittedPlanWindow = if ($omittedPlanIndex -ge 0 -and $omittedConfirmIndex -gt $omittedPlanIndex) {
        $dataRestoreRuntimeTextForOmitted.Substring($omittedPlanIndex, $omittedConfirmIndex - $omittedPlanIndex)
    } else { '' }
    Test-BRAVOCondition `
        -Condition (
            $omittedNone.Count -eq 0 -and
            $omittedOne.Count -eq 2 -and
            ([string]$omittedOne[0]).Contains('20261223_230000') -and
            ([string]$omittedOne[0]).Contains('BRAVOEXCH') -and ([string]$omittedOne[0]).Contains('NotInstalled') -and
            -not ([string]$omittedOne[0]).Contains('BLOG') -and
            ([string]$omittedOne[1]).Contains('-GenerationId') -and
            $omittedMany.Count -eq 2 -and
            ([string]$omittedMany[0]).Contains('BLOG') -and ([string]$omittedMany[0]).Contains('EmptySource') -and
            ([string]$omittedMany[0]).Contains('BRAVOEXCH') -and ([string]$omittedMany[0]).Contains('NotInstalled') -and
            $omittedLegacy.Count -eq 2 -and
            ([string]$omittedLegacy[0]).Contains('BLOG') -and ([string]$omittedLegacy[0]).Contains('BRAVOEXCH') -and
            ([string]$omittedLegacy[0]).Contains('причину manifest не фіксує') -and
            $omittedExplicit.Count -eq 0 -and
            $omittedDisabledInConfig.Count -eq 0
        ) `
        -Name "DataRestore/ComponentAllWarnsAboutEnabledComponentsMissingFromGeneration" `
        -Failure "-Component All має видимо попереджати, які увімкнені компоненти не входять до generation і чому (NotInstalled / EmptySource / без причини для manifest до 5.3), з порадою -GenerationId; без пропусків, для явного -Component і для вимкнених у конфігурації — жодного рядка. Отримано: none=$($omittedNone.Count) one='$($omittedOne -join ' | ')' many='$($omittedMany -join ' | ')' legacy='$($omittedLegacy -join ' | ')' explicit=$($omittedExplicit.Count) disabled=$($omittedDisabledInConfig.Count)"
    Test-BRAVOCondition `
        -Condition (
            $omittedPlanWindow.Contains('$script:dataRestoreOmittedComponentLines') -and
            $dataRestoreRuntimeTextForOmitted.Contains('Write-DataRestoreLog -Message $omittedComponentLine -Level ''WARNING'' -Console') -and
            $dataRestoreRuntimeTextForOmitted.Contains('$notificationLines += @($script:dataRestoreOmittedComponentLines)') -and
            [regex]::Matches($dataRestoreRuntimeTextForOmitted, 'foreach \(\$omittedComponentLine in @?\(?\$script:dataRestoreOmittedComponentLines').Count -eq 3 -and
            -not [regex]::IsMatch($dataRestoreRuntimeTextForOmitted,
                'omittedComponentLine[^\r\n]*\r?\n[^\r\n]*dataRestoreWarningCount\+\+')
        ) `
        -Name "DataRestore/OmittedComponentWarningIsInPlanLogSummaryAndNotification" `
        -Failure "попередження про увімкнені компоненти поза generation має бути в плані ДО підтвердження, у журналі (WARNING), підсумку і сповіщенні, і не збільшувати лічильник попереджень (код завершення не змінюється)"

    # --- 2b. План InPlace: попередження ДО підтвердження ---
    # Справжні функції runtime; Get-Process — заглушка дочірнього scope.
    & {
        $planWarningAst = (Get-BRAVOSelfTestParsedFile -Path (Join-Path $root 'modules\BRAVO.DataRestore\BRAVO.DataRestore.Runtime.ps1')).Ast
        foreach ($planWarningFunction in @($planWarningAst.FindAll({ param($node)
                        $node -is [Management.Automation.Language.FunctionDefinitionAst] -and
                        $node.Name -in @('Get-BRAVODataRestoreOpenProcessWarnings', 'Get-BRAVODataRestorePartialSetWarning', 'Get-BRAVODataRestoreComponentSelection',
                            'Get-BRAVODataRestoreUncoveredInterruptedComponents') }, $true))) {
            . ([scriptblock]::Create($planWarningFunction.Extent.Text))
        }
        $planOpenProcesses = @()
        function Get-Process {
            [CmdletBinding()] param([string]$Name)
            return @($planOpenProcesses | Where-Object { $_.Name -eq $Name })
        }
        $planEntry = { param([bool]$Managed) [pscustomobject]@{ Key = 'Bravo'; Name = 'BRAVO'; Managed = $Managed; KillProcesses = @('Bis') } }
        $planOther = [pscustomobject]@{ Key = 'ExchangeApi'; Name = 'exchangAPI'; Managed = $true; KillProcesses = @() }
        $planError = ''
        $planNone = $planOne = $planMany = $planDisabled = @('')
        try {
            $planNone = @(Get-BRAVODataRestoreOpenProcessWarnings -Snapshot @($planOther, (& $planEntry $true)))
            $planOpenProcesses = @([pscustomobject]@{ Name = 'Bis'; SessionId = 1; UserName = 'KLINIKA\olena' })
            $planOne = @(Get-BRAVODataRestoreOpenProcessWarnings -Snapshot @($planOther, (& $planEntry $true)))
            $planOpenProcesses = @(3, 1, 3 | ForEach-Object { [pscustomobject]@{ Name = 'Bis'; SessionId = $_; UserName = 'KLINIKA\olena' } })
            $planMany = @(Get-BRAVODataRestoreOpenProcessWarnings -Snapshot @($planOther, (& $planEntry $true)))
            $planDisabled = @(Get-BRAVODataRestoreOpenProcessWarnings -Snapshot @($planOther, (& $planEntry $false)))
        } catch { $planError = $_.Exception.Message }
        Test-BRAVOCondition `
            -Condition (
                $planError -eq '' -and $planNone.Count -eq 0 -and
                $planOne.Count -eq 1 -and $planOne[0].Contains('процесів: 1, сесії Windows: 1.') -and $planOne[0].Contains('буде закрито примусово') -and
                $planMany.Count -eq 1 -and $planMany[0].Contains('процесів: 3, сесії Windows: 1, 3.') -and
                -not ($planMany[0] + $planDisabled[0]).Contains('olena')
            ) `
            -Name 'DataRestore/InPlacePlanWarnsAboutOpenClientProcesses' `
            -Failure "план InPlace має називати кількість і сесії відкритих KillProcesses (0 / 1 / 3) без імен користувачів; error='$planError' one='$planOne' many='$planMany'"
        Test-BRAVOCondition `
            -Condition (
                $planError -eq '' -and $planDisabled.Count -eq 1 -and
                $planDisabled[0].Contains('процесів: 3') -and $planDisabled[0].Contains('НЕ закриє') -and
                -not $planDisabled[0].Contains('буде закрито примусово')
            ) `
            -Name 'DataRestore/InPlacePlanSaysDisabledServiceProcessesAreNotClosed' `
            -Failure "для некерованої служби (Disabled/відсутня) план не має обіцяти закриття процесів, які Stop-BRAVODataRestoreServices пропускає; error='$planError' disabled='$planDisabled'"

        $planLiveTestRoot = Join-Path ([IO.Path]::GetTempPath()) ("BRAVO_PLAN_WARNING_SELF_TEST_{0}" -f [guid]::NewGuid().ToString('N'))
        try {
            $planLiveSources = @{}
            foreach ($planType in @('MODEL', 'BLOG', 'BRAVOEXCH')) {
                $planLiveSources[$planType] = Join-Path $planLiveTestRoot $planType
                [void][IO.Directory]::CreateDirectory($planLiveSources[$planType])
                [IO.File]::WriteAllText((Join-Path $planLiveSources[$planType] 'data.txt'), 'self-test')
            }
            $planEnabled = '{"Enabled":true}'
            $planFull = ConvertFrom-Json ('{"generationId":"20261223_230000","components":{"MODEL":' + $planEnabled + ',"BLOG":' + $planEnabled + ',"BRAVOEXCH":' + $planEnabled + '}}')
            $planNoBlog = ConvertFrom-Json ('{"generationId":"20261223_230000","components":{"MODEL":' + $planEnabled + ',"BRAVOEXCH":' + $planEnabled + '}}')
            # Обірваний прогін: що відновлення зобов'язане охопити.
            $uncoveredActual = try {
                @(foreach ($uncoveredCase in @(
                            @{ Marker = [pscustomobject]@{ owner = 'BRAVO_MAINTENANCE' }; Selected = @('BLOG') },
                            @{ Marker = [pscustomobject]@{ owner = 'BRAVO_MAINTENANCE' }; Selected = @('MODEL') },
                            @{ Marker = [pscustomobject]@{ owner = 'BRAVO_DATA_RESTORE'; components = @('MODEL', 'BLOG') }; Selected = @('MODEL') },
                            @{ Marker = [pscustomobject]@{ owner = 'BRAVO_DATA_RESTORE'; components = @('MODEL') }; Selected = @('MODEL') },
                            @{ Marker = [pscustomobject]@{ owner = 'BRAVO_DATA_RESTORE' }; Selected = @('MODEL') },
                            @{ Marker = [pscustomobject]@{ owner = 'BRAVO_DATA_RESTORE' }; Selected = @('MODEL', 'BLOG', 'BRAVOEXCH') })) {
                        '[' + (@(Get-BRAVODataRestoreUncoveredInterruptedComponents -MarkerState $uncoveredCase.Marker -Manifest $planFull -SelectedComponentTypes $uncoveredCase.Selected) -join ',') + ']'
                    }) -join ' '
            } catch { "помилка: $($_.Exception.Message)" }
            Test-BRAVOCondition `
                -Condition ($uncoveredActual -ceq '[MODEL] [] [BLOG] [] [BLOG,BRAVOEXCH] []') `
                -Name 'DataRestore/InterruptedRunRequiresItsOwnComponents' `
                -Failure "після обірваного Maintenance відновлення має охоплювати MODEL, після DataRestore — його компоненти, а без запису про них — усі; фактично: $uncoveredActual"

            $partialError = ''
            $partialAll = $partialModel = $partialAbsent = $partialNothingLive = ''
            try {
                $partialAll = Get-BRAVODataRestorePartialSetWarning -Manifest $planFull -SelectedComponentTypes @('MODEL', 'BLOG', 'BRAVOEXCH') -LiveSources $planLiveSources
                $partialModel = [string](Get-BRAVODataRestorePartialSetWarning -Manifest $planFull -SelectedComponentTypes @('MODEL') -LiveSources $planLiveSources)
                $partialAbsent = [string](Get-BRAVODataRestorePartialSetWarning -Manifest $planNoBlog -SelectedComponentTypes @('MODEL', 'BRAVOEXCH') -LiveSources $planLiveSources)
                # Порожній і відсутній live-каталог: розходитися нема чому.
                [IO.File]::Delete((Join-Path $planLiveSources['BLOG'] 'data.txt'))
                $planLiveSources['BRAVOEXCH'] = Join-Path $planLiveTestRoot 'NO_SUCH'
                $partialNothingLive = Get-BRAVODataRestorePartialSetWarning -Manifest $planFull -SelectedComponentTypes @('MODEL') -LiveSources $planLiveSources
            } catch { $partialError = $_.Exception.Message }
            Test-BRAVOCondition `
                -Condition (
                    $partialError -eq '' -and $null -eq $partialAll -and $null -eq $partialNothingLive -and
                    $partialModel.Contains('лише MODEL; BLOG, BRAVOEXCH — без змін') -and
                    $partialModel.Contains('-Component All -GenerationId 20261223_230000') -and
                    $partialAbsent.Contains('лише MODEL, BRAVOEXCH; BLOG — без змін') -and
                    $partialAbsent.Contains('У цій копії немає: BLOG') -and $partialAbsent.Contains('-ListGenerations')
                ) `
                -Name 'DataRestore/InPlacePlanWarnsAboutPartialComponentSet' `
                -Failure "часткове InPlace має попереджати про розбіжність дат і радити повний набір, а повний набір чи відсутні live-дані — ні; error='$partialError' all='$partialAll' model='$partialModel' absent='$partialAbsent' nothing='$partialNothingLive'"
        } finally {
            Remove-Item -LiteralPath $planLiveTestRoot -Recurse -Force -ErrorAction SilentlyContinue
        }

        # Місце в runtime: обидва виклики й цикл друку — лише в гілці InPlace,
        # після знімка служб і ДО підтвердження; лічильник попереджень (код 10)
        # цикл не чіпає. OutOfPlace до цих рядків не доходить.
        $planCommand = { param([string]$Name) @($planWarningAst.FindAll({ param($node)
                        $node -is [Management.Automation.Language.CommandAst] -and $node.GetCommandName() -eq $Name }.GetNewClosure(), $true)) }
        $planConfirmations = @(& $planCommand 'Request-BRAVODataRestoreConfirmation')
        $planSnapshots = @(& $planCommand 'Get-BRAVODataRestoreServiceSnapshot')
        $planLoops = @($planWarningAst.FindAll({ param($node)
                    $node -is [Management.Automation.Language.ForEachStatementAst] -and $node.Condition.Extent.Text -eq '$inPlacePlanWarnings' }, $true))
        $planCalls = @(& $planCommand 'Get-BRAVODataRestoreOpenProcessWarnings') + @(& $planCommand 'Get-BRAVODataRestorePartialSetWarning')
        $planOutside = @(@($planCalls) + @($planLoops) | Where-Object {
                $planNode = $_
                $planInPlace = $false
                for ($planParent = $planNode.Parent; $null -ne $planParent; $planParent = $planParent.Parent) {
                    if ($planParent -is [Management.Automation.Language.IfStatementAst] -and
                        $planParent.Clauses[0].Item1.Extent.Text -eq "`$Mode -eq 'InPlace'" -and
                        $planParent.Clauses[0].Item2.Extent.StartOffset -le $planNode.Extent.StartOffset -and
                        $planParent.Clauses[0].Item2.Extent.EndOffset -ge $planNode.Extent.EndOffset) { $planInPlace = $true; break }
                }
                -not $planInPlace -or $planConfirmations.Count -ne 1 -or $planSnapshots.Count -ne 1 -or
                $planNode.Extent.EndOffset -ge $planConfirmations[0].Extent.StartOffset -or
                $planNode.Extent.StartOffset -le $planSnapshots[0].Extent.EndOffset
            })
        Test-BRAVOCondition `
            -Condition (
                $planCalls.Count -eq 2 -and $planLoops.Count -eq 1 -and $planOutside.Count -eq 0 -and
                [string]($planLoops | ForEach-Object { $_.Body.Extent.Text }) -match 'Write-DataRestoreLog -Message \$inPlacePlanWarning -Level .WARNING.' -and
                [string]($planLoops | ForEach-Object { $_.Body.Extent.Text }) -notmatch 'dataRestoreWarningCount'
            ) `
            -Name 'DataRestore/InPlacePlanWarningsStandBeforeConfirmationAndKeepExitCode' `
            -Failure "попередження плану мають писатися в журнал лише для InPlace, після знімка служб, до підтвердження і без зміни коду завершення; викликів: $($planCalls.Count), циклів: $($planLoops.Count), поза місцем: $($planOutside.Count)"
    }

    # --- 3. План цілей: захищені розташування і непорожня ціль ---
    $planTestRoot = Join-Path ([IO.Path]::GetTempPath()) ("BRAVO_DATA_RESTORE_PLAN_SELF_TEST_{0}" -f [guid]::NewGuid().ToString('N'))
    try {
        $planBackupRoot = Join-Path $planTestRoot 'BACKUP'
        $planRuntimeRoot = Join-Path $planTestRoot 'RUNTIME'
        $planStagingRoot = Join-Path $planBackupRoot 'RESTORE_STAGING'
        $planLiveRoot = Join-Path $planTestRoot 'LIVE'
        $planLiveModel = Join-Path $planLiveRoot 'MODEL'
        $planTarget = Join-Path $planTestRoot 'TARGET'
        foreach ($planDirectory in @($planBackupRoot, $planRuntimeRoot, $planStagingRoot, $planLiveModel, $planTarget)) {
            [void][IO.Directory]::CreateDirectory($planDirectory)
        }
        $planDefinitions = @([pscustomobject]@{ Type = 'MODEL'; Source = (Join-Path $planLiveModel 'model.gdb') })

        # Детермінована імітація недосяжного UNC-хоста. На доменному сервері
        # Test-Path по такому шляху (Windows PowerShell 5.1) піднімає
        # термінальне "The network path was not found", а CI-раннер просто
        # не резолвить ім'я і тихо отримує $false — тому без імітації CI
        # дефекту не бачить, а self-test на реальному хості обривався
        # ("Fatal: The network path was not found"). Заглушка живе лише в
        # script-scope self-test-модуля і прибирається у finally; реальний
        # мережевий запит не робиться взагалі.
        # $Behaviours: префікс шляху -> поведінка провайдера (IOException,
        # Unauthorized, ProviderError — виняток; Exists/Missing — результат);
        # решта шляхів іде в справжній Test-Path.
        $pathProviderInvoke = {
            param($Module, [hashtable]$Behaviours, [scriptblock]$Body, [object[]]$Arguments)
            & $Module {
                param([hashtable]$SelfTestBehaviours)
                $script:BRAVOSelfTestPathBehaviours = $SelfTestBehaviours
                function script:Test-Path {
                    [CmdletBinding()]
                    param([string]$LiteralPath, [string]$PathType = 'Any')
                    foreach ($selfTestPathPrefix in @($script:BRAVOSelfTestPathBehaviours.Keys)) {
                        if ($LiteralPath.IndexOf([string]$selfTestPathPrefix, [StringComparison]::OrdinalIgnoreCase) -lt 0) { continue }
                        switch ([string]$script:BRAVOSelfTestPathBehaviours[$selfTestPathPrefix]) {
                            'IOException' { throw (New-Object System.IO.IOException('The network path was not found.')) }
                            'Unauthorized' { throw (New-Object System.UnauthorizedAccessException('Access to the path is denied.')) }
                            'ProviderError' { throw (New-Object System.Management.Automation.ProviderInvocationException('self-test: збій провайдера FileSystem', (New-Object System.IO.IOException('The specified network name is no longer available.')))) }
                            'Exists' { return $true }
                            'Missing' { return $false }
                            default { throw "self-test: невідома поведінка заглушки Test-Path: $($script:BRAVOSelfTestPathBehaviours[$selfTestPathPrefix])" }
                        }
                    }
                    Microsoft.PowerShell.Management\Test-Path -LiteralPath $LiteralPath -PathType $PathType
                }
            } $Behaviours
            try {
                & $Module $Body @Arguments
            } finally {
                & $Module {
                    Remove-Item -Path 'Function:\Test-Path' -ErrorAction SilentlyContinue
                    Remove-Variable -Name 'BRAVOSelfTestPathBehaviours' -Scope Script -ErrorAction SilentlyContinue
                }
            }
        }
        $unreachableUncInvoke = {
            param($Module, [scriptblock]$Body, [object[]]$Arguments)
            & $pathProviderInvoke $Module @{ '\\nas-host\' = 'IOException' } $Body $Arguments
        }
        # Ізоляція: після виклику в модулі немає ні заглушки, ні її стану.
        $pathProviderStubLeaked = {
            param($Module)
            return [bool](& $Module {
                    [bool](Get-Command -Name 'Test-Path' -CommandType Function -ErrorAction SilentlyContinue) -or
                    [bool](Get-Variable -Name 'BRAVOSelfTestPathBehaviours' -Scope Script -ErrorAction SilentlyContinue)
                })
        }

        $planInvoke = {
            param($Module, $Mode, $TargetPath, $BackupRoot, $RuntimeRoot, $StagingRoot, $Definitions)
            & $Module {
                param($m, $t, $b, $r, $s, $d)
                Get-BRAVODataRestorePlan `
                    -ComponentTypes @('MODEL') `
                    -RestoreMode $m `
                    -RequestedTargetPath $t `
                    -BackupRoot $b `
                    -RuntimeRootPath $r `
                    -StagingRoot $s `
                    -ArchiveDefinitions $d `
                    -RunStamp '20260814_120000'
            } $Mode $TargetPath $BackupRoot $RuntimeRoot $StagingRoot $Definitions
        }

        $planOk = & $planInvoke $dataRestoreModule 'OutOfPlace' $planTarget $planBackupRoot $planRuntimeRoot $planStagingRoot $planDefinitions
        $planIntoBackupRoot = & $planInvoke $dataRestoreModule 'OutOfPlace' (Join-Path $planBackupRoot 'OUT') $planBackupRoot $planRuntimeRoot $planStagingRoot $planDefinitions
        $planAroundBackupRoot = & $planInvoke $dataRestoreModule 'OutOfPlace' $planTestRoot $planBackupRoot $planRuntimeRoot $planStagingRoot $planDefinitions
        $planIntoLiveSource = & $planInvoke $dataRestoreModule 'OutOfPlace' (Join-Path $planLiveModel 'OUT') $planBackupRoot $planRuntimeRoot $planStagingRoot $planDefinitions
        $planRelative = & $planInvoke $dataRestoreModule 'OutOfPlace' 'RELATIVE\PATH' $planBackupRoot $planRuntimeRoot $planStagingRoot $planDefinitions
        $planInPlaceWithTarget = & $planInvoke $dataRestoreModule 'InPlace' $planTarget $planBackupRoot $planRuntimeRoot $planStagingRoot $planDefinitions
        $planInPlaceOk = & $planInvoke $dataRestoreModule 'InPlace' '' $planBackupRoot $planRuntimeRoot $planStagingRoot $planDefinitions
        $planInPlaceNoSource = & $planInvoke $dataRestoreModule 'InPlace' '' $planBackupRoot $planRuntimeRoot $planStagingRoot @([pscustomobject]@{ Type = 'MODEL'; Source = '' })

        # Непорожня ціль компонента: нічого не перезаписуємо.
        [void][IO.Directory]::CreateDirectory((Join-Path $planTarget 'MODEL'))
        [IO.File]::WriteAllText((Join-Path (Join-Path $planTarget 'MODEL') 'existing.txt'), 'x')
        $planNonEmptyTarget = & $planInvoke $dataRestoreModule 'OutOfPlace' $planTarget $planBackupRoot $planRuntimeRoot $planStagingRoot $planDefinitions

        Test-BRAVOCondition `
            -Condition (
                $planOk.Success -and
                ([string]$planOk.Components[0].TargetDirectory) -eq (Join-Path $planTarget 'MODEL') -and
                -not $planIntoBackupRoot.Success -and
                -not $planAroundBackupRoot.Success -and
                -not $planIntoLiveSource.Success -and
                -not $planRelative.Success -and
                -not $planNonEmptyTarget.Success
            ) `
            -Name "DataRestore/PlanRejectsUnsafeOutOfPlaceTargets" `
            -Failure "Get-BRAVODataRestorePlan має відхиляти -TargetPath, що перетинається із захищеним розташуванням у БУДЬ-ЯКУ сторону вкладеності (BackupRoot/RuntimeRoot/staging/live-джерело), відносний шлях і непорожню ціль компонента"

        # Диск-відносне ('C:restore') і корінь-відносне ('\restore') значення
        # IsPathRooted вважає rooted, але вони резолвяться відносно
        # поточного каталогу/диска процесу (елевований — System32).
        $planDriveRelative = & $planInvoke $dataRestoreModule 'OutOfPlace' 'C:restore' $planBackupRoot $planRuntimeRoot $planStagingRoot $planDefinitions
        $planRootRelative = & $planInvoke $dataRestoreModule 'OutOfPlace' '\restore' $planBackupRoot $planRuntimeRoot $planStagingRoot $planDefinitions
        Test-BRAVOCondition `
            -Condition (
                -not $planDriveRelative.Success -and
                -not $planRootRelative.Success -and
                ([string]$planDriveRelative.Error).Contains('повністю кваліфікованим') -and
                ([string]$planRootRelative.Error).Contains('повністю кваліфікованим')
            ) `
            -Name "DataRestore/PlanRejectsDriveAndRootRelativeTargetPath" `
            -Failure "Get-BRAVODataRestorePlan (OutOfPlace) має відхиляти диск-відносне 'C:restore' і корінь-відносне '\restore' -TargetPath (IsPathRooted їх пропускає)"

        # Повна матриця #304: прийнятні форми -TargetPath і всі відносні /
        # device-namespace форми, які мають відхилятися (і валідатором, і
        # Get-BRAVODataRestorePlan).
        $targetPathAcceptCases = @('C:\restore', 'D:\x\restore', '\\server\share\x')
        $targetPathRejectCases = @('C:restore', '\restore', '.\restore', '..\restore', '\\?\C:\restore', '\\.\C:\restore')
        $targetPathMatrixMismatches = New-Object System.Collections.Generic.List[string]
        foreach ($acceptCase in $targetPathAcceptCases) {
            $acceptResult = & $dataRestoreModule { param($v) Test-BRAVODataRestoreFullyQualifiedWindowsPath -Value $v } $acceptCase
            if ($acceptResult -ne $true) { $targetPathMatrixMismatches.Add("ACCEPT очікувалось: $acceptCase") }
        }
        foreach ($rejectCase in $targetPathRejectCases) {
            $rejectResult = & $dataRestoreModule { param($v) Test-BRAVODataRestoreFullyQualifiedWindowsPath -Value $v } $rejectCase
            if ($rejectResult -ne $false) { $targetPathMatrixMismatches.Add("REJECT очікувалось (валідатор): $rejectCase") }
            $rejectPlan = & $planInvoke $dataRestoreModule 'OutOfPlace' $rejectCase $planBackupRoot $planRuntimeRoot $planStagingRoot $planDefinitions
            if ($rejectPlan.Success -or -not ([string]$rejectPlan.Error).Contains('повністю кваліфікованим')) {
                $targetPathMatrixMismatches.Add("REJECT очікувалось (план): $rejectCase")
            }
        }
        Test-BRAVOCondition `
            -Condition ($targetPathMatrixMismatches.Count -eq 0) `
            -Name "DataRestore/TargetPathQualificationMatrix" `
            -Failure ("Матриця -TargetPath (#304) не збігається: " + ($targetPathMatrixMismatches.ToArray() -join '; '))

        # -TargetPath перевіряється ще ДО UAC-релаунчу, де робочий каталог —
        # C:\Windows\System32.
        $targetGuardIndex = $dataRestoreRuntimeTextForTests.IndexOf('Test-BRAVODataRestoreFullyQualifiedWindowsPath -Value ([Environment]::ExpandEnvironmentVariables($TargetPath))')
        $relaunchIndex = $dataRestoreRuntimeTextForTests.IndexOf('Start-Process powershell.exe -ArgumentList $elevatedArguments')
        Test-BRAVOCondition `
            -Condition ($targetGuardIndex -gt 0 -and $relaunchIndex -gt $targetGuardIndex) `
            -Name "DataRestore/TargetPathValidatedBeforeElevation" `
            -Failure "-TargetPath має проходити Test-BRAVODataRestoreFullyQualifiedWindowsPath ДО Start-Process -Verb RunAs, інакше диск-/корінь-відносне значення резолвиться в System32 елевованого процесу"

        # Fourth restore safety review (PR #40): наперед існуюча, але
        # ПОРОЖНЯ ціль компонента теж має відхилятись (не лише непорожня) —
        # інакше runtime не міг би достовірно відрізнити "каталог створив
        # я" від "operator-owned каталог" у тому самому місці, звідки
        # cleanup при відмові пізніше безумовно видаляв би target.
        $planEmptyTargetRoot = Join-Path $planTestRoot 'TARGET_EMPTY'
        [void][IO.Directory]::CreateDirectory($planEmptyTargetRoot)
        [void][IO.Directory]::CreateDirectory((Join-Path $planEmptyTargetRoot 'MODEL'))
        $planPreExistingEmptyTarget = & $planInvoke $dataRestoreModule 'OutOfPlace' $planEmptyTargetRoot $planBackupRoot $planRuntimeRoot $planStagingRoot $planDefinitions
        Test-BRAVOCondition `
            -Condition (-not $planPreExistingEmptyTarget.Success) `
            -Name "DataRestore/PlanRejectsPreExistingEmptyOutOfPlaceComponentTarget" `
            -Failure "Get-BRAVODataRestorePlan (OutOfPlace) має відхиляти наперед існуючу ціль компонента, НАВІТЬ ПОРОЖНЮ — target МУСИТЬ бути відсутнім, щоб runtime міг створити й гарантовано володіти ним (і безпечно видалити лише його при відмові, не чіпаючи operator-owned каталог)"

        Test-BRAVOCondition `
            -Condition (
                -not $planInPlaceWithTarget.Success -and
                -not $planInPlaceNoSource.Success -and
                $planInPlaceOk.Success -and
                ([string]$planInPlaceOk.Components[0].TargetDirectory) -eq $planLiveModel -and
                ([string]$planInPlaceOk.Components[0].PrerestoreDirectory) -eq ("$planLiveModel.prerestore_20260814_120000")
            ) `
            -Name "DataRestore/PlanInPlaceUsesDiscoveryAndPrerestoreName" `
            -Failure "InPlace-план має забороняти -TargetPath, відхиляти невизначене live-джерело і давати ціль discovery разом із prerestore-іменем <live>.prerestore_<stamp>"

        # OutOfPlace на недосяжний UNC -TargetPath: класифікована відмова
        # плану (InvalidConfiguration), а не виняток Test-Path.
        $planUncThrew = $false
        $planUncResult = $null
        try {
            $planUncResult = & $unreachableUncInvoke $dataRestoreModule {
                param($b, $r, $s, $d)
                Get-BRAVODataRestorePlan `
                    -ComponentTypes @('MODEL') `
                    -RestoreMode 'OutOfPlace' `
                    -RequestedTargetPath '\\nas-host\share\restore' `
                    -BackupRoot $b `
                    -RuntimeRootPath $r `
                    -StagingRoot $s `
                    -ArchiveDefinitions $d `
                    -RunStamp '20260814_120000'
            } @($planBackupRoot, $planRuntimeRoot, $planStagingRoot, $planDefinitions)
        } catch {
            $planUncThrew = $true
        }
        Test-BRAVOCondition `
            -Condition (
                -not $planUncThrew -and
                $null -ne $planUncResult -and
                -not $planUncResult.Success -and
                ([string]$planUncResult.Error).Contains('-TargetPath недоступний') -and
                -not (& $pathProviderStubLeaked $dataRestoreModule)
            ) `
            -Name "DataRestore/PlanClassifiesUnreachableUncTarget" `
            -Failure "Get-BRAVODataRestorePlan (OutOfPlace) на недосяжний UNC -TargetPath має повертати Success=false з поясненням недоступності, а не кидати виняток Test-Path"

        # Контракт Get-BRAVODataRestorePathProbe: "шляху немає" (Exists=$false,
        # Error=$null) і "існування не вдалося визначити" (Error заповнено) —
        # різні стани. UNC-поведінку задає заглушка провайдера: мережа й DNS
        # не чіпаються (CI-раннер резолвить вигадане ім'я інакше, ніж
        # доменний сервер, тож на нього не покладаємось).
        $pathProbeCases = $null
        $pathProbeThrew = $false
        try {
            $pathProbeCases = & $pathProviderInvoke $dataRestoreModule @{
                '\\reachable-host\' = 'Exists'
                '\\unresolved-host\' = 'Missing'
                '\\nas-host\' = 'IOException'
                '\\denied-host\' = 'Unauthorized'
                '\\provider-host\' = 'ProviderError'
            } {
                param($existing, $missing)
                [pscustomobject]@{
                    LocalExisting = Get-BRAVODataRestorePathProbe -Path $existing -PathType Container
                    LocalExistingAsLeaf = Get-BRAVODataRestorePathProbe -Path $existing -PathType Leaf
                    LocalMissing = Get-BRAVODataRestorePathProbe -Path $missing
                    ReachableUnc = Get-BRAVODataRestorePathProbe -Path '\\reachable-host\share\data' -PathType Container
                    UnresolvedUnc = Get-BRAVODataRestorePathProbe -Path '\\unresolved-host\share\data'
                    UnreachableUnc = Get-BRAVODataRestorePathProbe -Path '\\nas-host\share\data'
                    AccessDenied = Get-BRAVODataRestorePathProbe -Path '\\denied-host\share\data'
                    ProviderFailure = Get-BRAVODataRestorePathProbe -Path '\\provider-host\share\data'
                }
            } @($planTarget, (Join-Path $planTestRoot 'MISSING'))
        } catch {
            $pathProbeThrew = $true
        }
        $pathProbeIs = {
            param($Probe, [bool]$Exists, [bool]$HasError)
            return ($null -ne $Probe -and [bool]$Probe.Exists -eq $Exists -and (($null -ne $Probe.Error) -eq $HasError))
        }
        Test-BRAVOCondition `
            -Condition (
                -not $pathProbeThrew -and
                $null -ne $pathProbeCases -and
                (& $pathProbeIs $pathProbeCases.LocalExisting $true $false) -and
                (& $pathProbeIs $pathProbeCases.LocalExistingAsLeaf $false $false) -and
                (& $pathProbeIs $pathProbeCases.LocalMissing $false $false) -and
                (& $pathProbeIs $pathProbeCases.ReachableUnc $true $false) -and
                (& $pathProbeIs $pathProbeCases.UnresolvedUnc $false $false) -and
                (& $pathProbeIs $pathProbeCases.UnreachableUnc $false $true) -and
                ([string]$pathProbeCases.UnreachableUnc.Error).Contains('network path was not found') -and
                (& $pathProbeIs $pathProbeCases.AccessDenied $false $true) -and
                (& $pathProbeIs $pathProbeCases.ProviderFailure $false $true) -and
                -not (& $pathProviderStubLeaked $dataRestoreModule)
            ) `
            -Name "DataRestore/PathProbeSeparatesMissingFromUndeterminable" `
            -Failure "Get-BRAVODataRestorePathProbe: наявний/відсутній шлях (локальний чи UNC) -> Exists без Error; IOException, UnauthorizedAccessException і загальна помилка провайдера -> Error заповнено, а не тихе Exists=`$false і не виняток; заглушка не лишається в модулі; результат: $($pathProbeCases | ConvertTo-Json -Compress -Depth 3)"

        # Ціль компонента, існування якої не вдалося перевірити, — відмова
        # плану, а не "відсутня ціль" (інакше runtime прийняв би чужий
        # каталог за створений ним). Контроль: той самий корінь без
        # заглушки дає успішний план.
        $planComponentProbeRoot = Join-Path $planTestRoot 'TARGET_COMPONENT_PROBE'
        [void][IO.Directory]::CreateDirectory($planComponentProbeRoot)
        $planComponentProbeControl = & $planInvoke $dataRestoreModule 'OutOfPlace' $planComponentProbeRoot $planBackupRoot $planRuntimeRoot $planStagingRoot $planDefinitions
        $planComponentProbeThrew = $false
        $planComponentProbeResult = $null
        try {
            $planComponentProbeResult = & $pathProviderInvoke $dataRestoreModule @{ (Join-Path $planComponentProbeRoot 'MODEL') = 'IOException' } {
                param($t, $b, $r, $s, $d)
                Get-BRAVODataRestorePlan `
                    -ComponentTypes @('MODEL') `
                    -RestoreMode 'OutOfPlace' `
                    -RequestedTargetPath $t `
                    -BackupRoot $b `
                    -RuntimeRootPath $r `
                    -StagingRoot $s `
                    -ArchiveDefinitions $d `
                    -RunStamp '20260814_120000'
            } @($planComponentProbeRoot, $planBackupRoot, $planRuntimeRoot, $planStagingRoot, $planDefinitions)
        } catch {
            $planComponentProbeThrew = $true
        }
        Test-BRAVOCondition `
            -Condition (
                $planComponentProbeControl.Success -and
                -not $planComponentProbeThrew -and
                $null -ne $planComponentProbeResult -and
                -not $planComponentProbeResult.Success -and
                ([string]$planComponentProbeResult.Error).Contains('ціль компонента недоступна для перевірки') -and
                -not (& $pathProviderStubLeaked $dataRestoreModule)
            ) `
            -Name "DataRestore/PlanComponentTargetUndeterminableFailsClosed" `
            -Failure "Get-BRAVODataRestorePlan: ціль компонента, яку не вдалося перевірити (помилка провайдера), має давати Success=false з поясненням недоступності, а не вважатися відсутньою; контроль без заглушки має бути успішним; результат: $($planComponentProbeResult | ConvertTo-Json -Compress -Depth 3)"
    } finally {
        if (Test-Path -LiteralPath $planTestRoot) {
            Remove-Item -LiteralPath $planTestRoot -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    # --- 4. Free-space preflight: агрегація по томах + UNC-нотатка ---
    $freeSpaceTestRoot = Join-Path ([IO.Path]::GetTempPath()) ("BRAVO_DATA_RESTORE_SPACE_SELF_TEST_{0}" -f [guid]::NewGuid().ToString('N'))
    try {
        [void][IO.Directory]::CreateDirectory($freeSpaceTestRoot)
        $freeSpaceOk = & $dataRestoreModule {
            param($dir)
            Test-BRAVODataRestoreFreeSpace `
                -Requirements @([pscustomobject]@{ TargetDirectory = $dir; RequiredBytes = [long]1024 }) `
                -MinimumFreeGigabytes 0.001
        } $freeSpaceTestRoot
        $freeSpaceImpossible = & $dataRestoreModule {
            param($dir)
            Test-BRAVODataRestoreFreeSpace `
                -Requirements @([pscustomobject]@{ TargetDirectory = $dir; RequiredBytes = [long]900000000000000 }) `
                -MinimumFreeGigabytes 1
        } $freeSpaceTestRoot
        # UNC-виклики — лише через $unreachableUncInvoke і в try/catch:
        # регресія тут має дати [FAIL] конкретної перевірки, а не обірвати
        # решту DataRestore-сюїти як "Fatal".
        $uncProbeThrew = $false
        $freeSpaceUnc = $null
        try {
            $freeSpaceUnc = & $unreachableUncInvoke $dataRestoreModule {
                Test-BRAVODataRestoreFreeSpace `
                    -Requirements @([pscustomobject]@{ TargetDirectory = '\\nas-host\share\restore'; RequiredBytes = [long]1024 }) `
                    -MinimumFreeGigabytes 1
            } @()
        } catch {
            $uncProbeThrew = $true
        }
        Test-BRAVOCondition `
            -Condition (
                $freeSpaceOk.Success -and
                -not $freeSpaceImpossible.Success -and
                $null -ne $freeSpaceUnc -and
                @($freeSpaceUnc.Notes).Count -gt 0
            ) `
            -Name "DataRestore/FreeSpacePreflightBlocksAndProbes" `
            -Failure "Test-BRAVODataRestoreFreeSpace має пропускати реалістичну вимогу, блокувати завідомо неможливу (з урахуванням резерву MinimumFreeSpaceGB) і для UNC-цілі лишати нотатку замість перевірки обсягу"

        # Регресія (реальні сервери, 2026-09-14 і 2026-10-01): на доменному
        # хості Test-Path по недосяжному UNC піднімає "The network path was
        # not found" замість $false. Під $ErrorActionPreference = 'Stop' це
        # вбивало весь self-test ("Fatal: The network path was not found"),
        # а в production зробило б відновлення на тимчасово недоступний UNC
        # некатегоризованою фатальною помилкою замість класифікованої.
        Test-BRAVOCondition `
            -Condition (
                -not $uncProbeThrew -and
                $null -ne $freeSpaceUnc -and
                -not $freeSpaceUnc.Success -and
                @($freeSpaceUnc.Problems).Count -gt 0 -and
                (@($freeSpaceUnc.Problems) -join ' | ').Contains('ціль недоступна для перевірки') -and
                -not (& $pathProviderStubLeaked $dataRestoreModule)
            ) `
            -Name "DataRestore/UnreachableUncTargetIsClassifiedNotFatal" `
            -Failure "недосяжна UNC-ціль має давати класифіковану проблему 'ціль недоступна для перевірки' (Success=false + Problems), а не термінальну помилку чи 'немає батьківського каталогу'; заглушка Test-Path не має лишатися в self-test-модулі; проблеми: $(@($freeSpaceUnc.Problems) -join ' | ')"

        # Помилка провайдера на перевірці write-probe файлу перед прибиранням
        # — класифікована проблема (fail-closed), а не виняток із finally.
        $freeSpaceCleanupThrew = $false
        $freeSpaceCleanupProbe = $null
        try {
            $freeSpaceCleanupProbe = & $pathProviderInvoke $dataRestoreModule @{ (Join-Path $freeSpaceTestRoot 'BRAVO_DATA_RESTORE_PROBE_') = 'IOException' } {
                param($dir)
                Test-BRAVODataRestoreFreeSpace `
                    -Requirements @([pscustomobject]@{ TargetDirectory = $dir; RequiredBytes = [long]1024 }) `
                    -MinimumFreeGigabytes 0.001
            } @($freeSpaceTestRoot)
        } catch {
            $freeSpaceCleanupThrew = $true
        }
        Test-BRAVOCondition `
            -Condition (
                -not $freeSpaceCleanupThrew -and
                $null -ne $freeSpaceCleanupProbe -and
                -not $freeSpaceCleanupProbe.Success -and
                (@($freeSpaceCleanupProbe.Problems) -join ' | ').Contains('не вдалося перевірити для прибирання') -and
                -not (& $pathProviderStubLeaked $dataRestoreModule)
            ) `
            -Name "DataRestore/FreeSpaceCleanupProbeErrorIsClassified" `
            -Failure "помилка провайдера при перевірці write-probe файлу перед прибиранням має бути проблемою preflight (Success=false), а не винятком; проблеми: $(@($freeSpaceCleanupProbe.Problems) -join ' | ')"
        # Структурна гарантія: у DataRestore runtime жодна перевірка шляху,
        # що може бути UNC-ціллю, не йде повз Get-BRAVODataRestorePathProbe
        # (-ErrorAction SilentlyContinue термінальну помилку провайдера
        # не гарантовано гасить).
        $rawUncTestPathPattern = '(?m)Test-Path -LiteralPath \$(probeDirectory|probeFile|targetRoot|componentTarget|restorePlan\.TargetRoot) -PathType'
        Test-BRAVOCondition `
            -Condition (
                $dataRestoreRuntimeTextForTests -match '(?m)^function Get-BRAVODataRestorePathProbe \{' -and
                $dataRestoreRuntimeTextForTests -notmatch $rawUncTestPathPattern -and
                $dataRestoreRuntimeTextForTests -notmatch '(?m)^\s*if \(Test-Path -LiteralPath \$componentTarget\)'
            ) `
            -Name "DataRestore/WriteProbeWalkUpSuppressesPathProviderErrors" `
            -Failure "перевірки існування UNC-можливих цілей (write-probe, -TargetPath, ціль компонента, out-of-place корінь) мусять іти через Get-BRAVODataRestorePathProbe, інакше недосяжний UNC валить весь виклик"
    } finally {
        if (Test-Path -LiteralPath $freeSpaceTestRoot) {
            Remove-Item -LiteralPath $freeSpaceTestRoot -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    # --- 5. Post-verify: розбіжність із інвентаризацією архіву ---
    $verifyTestRoot = Join-Path ([IO.Path]::GetTempPath()) ("BRAVO_DATA_RESTORE_VERIFY_SELF_TEST_{0}" -f [guid]::NewGuid().ToString('N'))
    try {
        [void][IO.Directory]::CreateDirectory($verifyTestRoot)
        [IO.File]::WriteAllBytes((Join-Path $verifyTestRoot 'a.bin'), (New-Object byte[] 10))
        [IO.File]::WriteAllBytes((Join-Path $verifyTestRoot 'b.bin'), (New-Object byte[] 20))
        $verifyMatch = & $dataRestoreModule {
            param($dir)
            Test-BRAVODataRestoreExtractionResult `
                -TargetDirectory $dir `
                -Inventory ([pscustomobject]@{ FileCount = 2; TotalUncompressedBytes = [long]30 })
        } $verifyTestRoot
        $verifyCountMismatch = & $dataRestoreModule {
            param($dir)
            Test-BRAVODataRestoreExtractionResult `
                -TargetDirectory $dir `
                -Inventory ([pscustomobject]@{ FileCount = 3; TotalUncompressedBytes = [long]30 })
        } $verifyTestRoot
        $verifySizeMismatch = & $dataRestoreModule {
            param($dir)
            Test-BRAVODataRestoreExtractionResult `
                -TargetDirectory $dir `
                -Inventory ([pscustomobject]@{ FileCount = 2; TotalUncompressedBytes = [long]31 })
        } $verifyTestRoot
        Test-BRAVOCondition `
            -Condition (
                $verifyMatch.Success -and
                -not $verifyCountMismatch.Success -and
                -not $verifySizeMismatch.Success
            ) `
            -Name "DataRestore/PostVerifyDetectsIncompleteExtraction" `
            -Failure "Test-BRAVODataRestoreExtractionResult має вимагати ТОЧНОГО збігу кількості файлів і сумарного розміру з інвентаризацією архіву"
    } finally {
        if (Test-Path -LiteralPath $verifyTestRoot) {
            Remove-Item -LiteralPath $verifyTestRoot -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    # --- 6. P1-a: крос-компонентний rollback InPlace ---
    # Збій одного компонента не має лишати production зі змішаними
    # generation: вже відновлені компоненти цього прогону повертаються
    # назад, у зворотному порядку, і відмова одного з них не зупиняє
    # відкат решти.
    $crossRollbackRoot = Join-Path ([IO.Path]::GetTempPath()) ("BRAVO_DATA_RESTORE_ROLLBACK_SELF_TEST_{0}" -f [guid]::NewGuid().ToString('N'))
    $lockedStream = $null
    try {
        [void][IO.Directory]::CreateDirectory($crossRollbackRoot)

        # A: класичний випадок — live замінено, prerestore зберігає старі дані.
        $liveA = Join-Path $crossRollbackRoot 'MODEL'
        $prerestoreA = Join-Path $crossRollbackRoot 'MODEL.prerestore_20260814_120000'
        [void][IO.Directory]::CreateDirectory($liveA)
        [void][IO.Directory]::CreateDirectory($prerestoreA)
        [IO.File]::WriteAllText((Join-Path $liveA 'restored.txt'), 'new')
        [IO.File]::WriteAllText((Join-Path $prerestoreA 'original.txt'), 'old')

        # B: live-каталогу до відновлення не було (MoveAsidePerformed=$false) —
        # відкат означає просто прибрати щойно створений каталог.
        $liveB = Join-Path $crossRollbackRoot 'BLOG'
        [void][IO.Directory]::CreateDirectory($liveB)
        [IO.File]::WriteAllText((Join-Path $liveB 'restored.txt'), 'new')

        $crossRollbackResult = & $dataRestoreModule {
            param($a, $pa, $b)
            Undo-BRAVODataRestoreCompletedComponents -CompletedComponents @(
                [pscustomobject]@{ Type = 'MODEL'; LiveDirectory = $a; PrerestoreDirectory = $pa; MoveAsidePerformed = $true },
                [pscustomobject]@{ Type = 'BLOG'; LiveDirectory = $b; PrerestoreDirectory = "$b.prerestore_x"; MoveAsidePerformed = $false }
            )
        } $liveA $prerestoreA $liveB

        Test-BRAVOCondition `
            -Condition (
                (@($crossRollbackResult.RolledBack) -join ',') -eq 'BLOG,MODEL' -and
                @($crossRollbackResult.Failures).Count -eq 0 -and
                (Test-Path -LiteralPath (Join-Path $liveA 'original.txt')) -and
                -not (Test-Path -LiteralPath (Join-Path $liveA 'restored.txt')) -and
                -not (Test-Path -LiteralPath $prerestoreA) -and
                -not (Test-Path -LiteralPath $liveB)
            ) `
            -Name "DataRestore/CrossComponentRollbackRestoresPreviousState" `
            -Failure "Undo-BRAVODataRestoreCompletedComponents має відкочувати вже відновлені компоненти у ЗВОРОТНОМУ порядку: повертати prerestore-копію на місце (MoveAsidePerformed=true) і прибирати щойно створений каталог (MoveAsidePerformed=false)"

        # Відмова відкату одного компонента не зупиняє відкат решти.
        # Сценарій B (F-2): збійний компонент має оброблятися ПЕРШИМ у
        # фактичному (reverse) порядку відкату, інакше тест не доводить
        # continuation — після нього просто не лишалося б кого відкочувати,
        # і реалізація з `break` після першої помилки пройшла б тест.
        # Вхід [MODEL2, BRAVOEXCH] -> reverse [BRAVOEXCH(fail), MODEL2(success)].
        $liveC = Join-Path $crossRollbackRoot 'BRAVOEXCH'
        $prerestoreC = Join-Path $crossRollbackRoot 'BRAVOEXCH.prerestore_20260814_120000'
        [void][IO.Directory]::CreateDirectory($liveC)
        [void][IO.Directory]::CreateDirectory($prerestoreC)
        [IO.File]::WriteAllText((Join-Path $liveC 'locked.bin'), 'lock me')
        [IO.File]::WriteAllText((Join-Path $prerestoreC 'original.txt'), 'old-bravoexch')
        # MODEL2 після збою BRAVOEXCH: має бути відкочений попри попередню помилку.
        $liveD = Join-Path $crossRollbackRoot 'MODEL2'
        $prerestoreD = Join-Path $crossRollbackRoot 'MODEL2.prerestore_20260814_120000'
        [void][IO.Directory]::CreateDirectory($liveD)
        [void][IO.Directory]::CreateDirectory($prerestoreD)
        [IO.File]::WriteAllText((Join-Path $liveD 'restored.txt'), 'new-model2')
        [IO.File]::WriteAllText((Join-Path $prerestoreD 'original.txt'), 'old-model2')
        $lockedStream = [IO.File]::Open(
            (Join-Path $liveC 'locked.bin'),
            [IO.FileMode]::Open,
            [IO.FileAccess]::ReadWrite,
            [IO.FileShare]::None
        )
        $partialRollbackResult = & $dataRestoreModule {
            param($c, $pc, $d, $pd)
            Undo-BRAVODataRestoreCompletedComponents -CompletedComponents @(
                [pscustomobject]@{ Type = 'MODEL2'; LiveDirectory = $d; PrerestoreDirectory = $pd; MoveAsidePerformed = $true },
                [pscustomobject]@{ Type = 'BRAVOEXCH'; LiveDirectory = $c; PrerestoreDirectory = $pc; MoveAsidePerformed = $true }
            )
        } $liveC $prerestoreC $liveD $prerestoreD

        Test-BRAVOCondition `
            -Condition (
                @($partialRollbackResult.Failures).Count -eq 1 -and
                ([string]@($partialRollbackResult.Failures)[0].Type) -eq 'BRAVOEXCH' -and
                -not [string]::IsNullOrWhiteSpace([string]@($partialRollbackResult.Failures)[0].Error) -and
                (@($partialRollbackResult.RolledBack) -join ',') -eq 'MODEL2' -and
                (Test-Path -LiteralPath $prerestoreC) -and
                (Test-Path -LiteralPath (Join-Path $liveD 'original.txt')) -and
                -not (Test-Path -LiteralPath (Join-Path $liveD 'restored.txt')) -and
                -not (Test-Path -LiteralPath $prerestoreD)
            ) `
            -Name "DataRestore/CrossComponentRollbackContinuesAfterFailure" `
            -Failure "Збій відкату компонента, який обробляється ПЕРШИМ, не повинен зупиняти відкат наступних: BRAVOEXCH має потрапити у Failures (Type+Error) із збереженою prerestore-копією, а MODEL2 — все одно повернутися до попереднього стану (original.txt на місці, prerestore-каталог зник)"

        # Сценарій B (продовження): термінальні статуси. Компонент, відкат
        # якого не завершився, НЕ може лишатися RESTORED.
        $statusUpdatesPartial = & $dataRestoreModule {
            param($r)
            Get-BRAVODataRestoreRollbackStatusUpdates -CrossRollbackResult $r -FailedComponent 'BLOG'
        } $partialRollbackResult
        $rolledBackUpdate = @($statusUpdatesPartial | Where-Object { $_.Component -eq 'MODEL2' })[0]
        $rollbackFailedUpdate = @($statusUpdatesPartial | Where-Object { $_.Component -eq 'BRAVOEXCH' })[0]
        Test-BRAVOCondition `
            -Condition (
                @($statusUpdatesPartial).Count -eq 2 -and
                [string]$rolledBackUpdate.Status -eq 'ROLLED_BACK' -and
                [string]$rollbackFailedUpdate.Status -eq 'ROLLBACK_FAILED' -and
                ([string]$rollbackFailedUpdate.Detail).Contains('відкат не завершено') -and
                ([string]$rollbackFailedUpdate.Detail).Contains('BLOG') -and
                ([string]$rolledBackUpdate.Detail).Contains('BLOG')
            ) `
            -Name "DataRestore/RollbackFailureYieldsTerminalRollbackFailedStatus" `
            -Failure "Компонент з невдалим відкатом має отримати термінальний статус ROLLBACK_FAILED із конкретною причиною й згадкою компонента, що спричинив відкат, а успішно відкочений — ROLLED_BACK"

        # Сценарій A: усі відкати успішні -> усі ROLLED_BACK, жодного
        # ROLLBACK_FAILED (перевірка на попередньому, успішному прогоні).
        $statusUpdatesFull = & $dataRestoreModule {
            param($r)
            Get-BRAVODataRestoreRollbackStatusUpdates -CrossRollbackResult $r -FailedComponent 'BRAVOEXCH'
        } $crossRollbackResult
        Test-BRAVOCondition `
            -Condition (
                @($statusUpdatesFull).Count -eq 2 -and
                @($statusUpdatesFull | Where-Object { [string]$_.Status -eq 'ROLLED_BACK' }).Count -eq 2 -and
                @($statusUpdatesFull | Where-Object { [string]$_.Status -eq 'ROLLBACK_FAILED' }).Count -eq 0 -and
                @($statusUpdatesFull | Where-Object { [string]$_.Status -eq 'RESTORED' }).Count -eq 0
            ) `
            -Name "DataRestore/FullCrossRollbackMarksEveryComponentRolledBack" `
            -Failure "Коли всі відкати успішні, кожен раніше відновлений компонент має стати ROLLED_BACK і жоден не може лишитися RESTORED"

        # Сценарій C: статуси мають бути узгоджені між ValidateSet, рендерингом
        # підсумку і фільтром prerestore-копій — інакше термінальний статус
        # існував би лише в одному місці.
        Test-BRAVOCondition `
            -Condition (
                $dataRestoreRuntimeTextForTests.Contains("'RESTORED', 'ROLLED_BACK', 'ROLLBACK_FAILED', 'FAILED', 'NOT_RUN'") -and
                $dataRestoreRuntimeTextForTests.Contains("'ROLLED_BACK' { 'ВІДКОЧЕНО' }") -and
                $dataRestoreRuntimeTextForTests.Contains("'ROLLBACK_FAILED' { 'ПОМИЛКА ВІДКАТУ' }") -and
                $dataRestoreRuntimeTextForTests.Contains("[string]`$_.Status -ne 'ROLLED_BACK'") -and
                $dataRestoreRuntimeTextForTests.Contains("[string]`$_.Status -eq 'ROLLBACK_FAILED'")
            ) `
            -Name "DataRestore/RollbackStatusesAreSurfacedConsistently" `
            -Failure "ROLLED_BACK і ROLLBACK_FAILED мають бути в ValidateSet, мати operator-facing текст у підсумку ('ВІДКОЧЕНО' / 'ПОМИЛКА ВІДКАТУ') і правильно впливати на список prerestore-копій (успішно відкочені — приховані, ROLLBACK_FAILED — показані з попередженням)"
    } finally {
        if ($null -ne $lockedStream) { $lockedStream.Dispose() }
        if (Test-Path -LiteralPath $crossRollbackRoot) {
            Remove-Item -LiteralPath $crossRollbackRoot -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    # --- 6.1. B20 testability: deterministic cross-component rollback
    # failpoint (Invoke-BRAVODataRestoreTestFailPoint). Ізольовано, без
    # реального restore/Credential Manager/live E:\LIMS. Env-змінні
    # (two-factor guard) очищаються в finally, щоб не протекти в подальші
    # self-tests цього ж процесу. ---------------------------------------
    function Reset-BRAVODataRestoreTestFailPointEnv {
        Remove-Item -Path 'Env:\BRAVO_DATARESTORE_TEST_HOOKS' -ErrorAction SilentlyContinue
        Remove-Item -Path 'Env:\BRAVO_DATARESTORE_TEST_FAILPOINT' -ErrorAction SilentlyContinue
    }
    try {
        # Структурна перевірка: failpoint стоїть ПІСЛЯ підтвердженого
        # move-aside SUCCESS і ДО Invoke-BRAVOSevenZipExtraction, всередині
        # ТОГО САМОГО InPlace-блоку/try, що й реальне відновлення — без
        # окремого test-only catch навколо самого виклику.
        $moveAsideCallIndex = $dataRestoreRuntimeTextForTests.IndexOf('Invoke-BRAVODataRestoreMoveAside `')
        $moveAsidePerformedAssignIndex = $dataRestoreRuntimeTextForTests.IndexOf("`$moveAsidePerformed = [bool]`$moveAsideResult.Performed")
        $failPointCallIndex = $dataRestoreRuntimeTextForTests.IndexOf("Invoke-BRAVODataRestoreTestFailPoint -Point 'AfterMoveAside' -Component `$componentType")
        $extractionCallIndex = $dataRestoreRuntimeTextForTests.IndexOf('Invoke-BRAVOSevenZipExtraction `')
        # Немає окремого catch МІЖ MoveAside-блоком (де стоїть failpoint) і
        # самим циклом: перевіряємо, що між присвоєнням moveAsidePerformed і
        # викликом failpoint немає закриття try/відкриття нового catch —
        # тобто вони лишаються в одному блоці.
        $textBetweenAssignAndFailPoint = if ($moveAsidePerformedAssignIndex -ge 0 -and $failPointCallIndex -gt $moveAsidePerformedAssignIndex) {
            $dataRestoreRuntimeTextForTests.Substring($moveAsidePerformedAssignIndex, $failPointCallIndex - $moveAsidePerformedAssignIndex)
        } else { $null }
        Test-BRAVOCondition `
            -Condition (
                $moveAsideCallIndex -ge 0 -and
                $moveAsidePerformedAssignIndex -gt $moveAsideCallIndex -and
                $failPointCallIndex -gt $moveAsidePerformedAssignIndex -and
                $extractionCallIndex -gt $failPointCallIndex -and
                $null -ne $textBetweenAssignAndFailPoint -and
                -not $textBetweenAssignAndFailPoint.Contains('} catch {') -and
                -not $textBetweenAssignAndFailPoint.Contains('} try {')
            ) `
            -Name "DataRestore/TestFailPointCalledAfterMoveAsideBeforeExtraction" `
            -Failure "Invoke-BRAVODataRestoreTestFailPoint має викликатися СТРОГО між підтвердженим move-aside SUCCESS (`$moveAsidePerformed-присвоєнням) і Invoke-BRAVOSevenZipExtraction, у тому самому try/InPlace-блоці — без окремого test-only catch"

        # A. guard відсутній, failpoint заданий -> NO THROW.
        Reset-BRAVODataRestoreTestFailPointEnv
        $env:BRAVO_DATARESTORE_TEST_FAILPOINT = 'AfterMoveAside:BLOG'
        $threwA = $false
        try { [void](& $dataRestoreModule { Invoke-BRAVODataRestoreTestFailPoint -Point 'AfterMoveAside' -Component 'BLOG' }) } catch { $threwA = $true }

        # B. guard неправильний -> NO THROW.
        Reset-BRAVODataRestoreTestFailPointEnv
        $env:BRAVO_DATARESTORE_TEST_HOOKS = 'wrong'
        $env:BRAVO_DATARESTORE_TEST_FAILPOINT = 'AfterMoveAside:BLOG'
        $threwB = $false
        try { [void](& $dataRestoreModule { Invoke-BRAVODataRestoreTestFailPoint -Point 'AfterMoveAside' -Component 'BLOG' }) } catch { $threwB = $true }

        # C. guard валідний, failpoint відсутній -> NO THROW.
        Reset-BRAVODataRestoreTestFailPointEnv
        $env:BRAVO_DATARESTORE_TEST_HOOKS = 'ACCEPTANCE_ONLY'
        $threwC = $false
        try { [void](& $dataRestoreModule { Invoke-BRAVODataRestoreTestFailPoint -Point 'AfterMoveAside' -Component 'BLOG' }) } catch { $threwC = $true }

        # D. malformed failpoint (без ':') -> NO THROW.
        Reset-BRAVODataRestoreTestFailPointEnv
        $env:BRAVO_DATARESTORE_TEST_HOOKS = 'ACCEPTANCE_ONLY'
        $env:BRAVO_DATARESTORE_TEST_FAILPOINT = 'AfterMoveAsideBLOG'
        $threwD = $false
        try { [void](& $dataRestoreModule { Invoke-BRAVODataRestoreTestFailPoint -Point 'AfterMoveAside' -Component 'BLOG' }) } catch { $threwD = $true }

        # E. point mismatch -> NO THROW.
        Reset-BRAVODataRestoreTestFailPointEnv
        $env:BRAVO_DATARESTORE_TEST_HOOKS = 'ACCEPTANCE_ONLY'
        $env:BRAVO_DATARESTORE_TEST_FAILPOINT = 'AfterMoveAside:BLOG'
        $threwE = $false
        try { [void](& $dataRestoreModule { Invoke-BRAVODataRestoreTestFailPoint -Point 'BeforeExtraction' -Component 'BLOG' }) } catch { $threwE = $true }

        # F. component mismatch -> NO THROW.
        $threwF = $false
        try { [void](& $dataRestoreModule { Invoke-BRAVODataRestoreTestFailPoint -Point 'AfterMoveAside' -Component 'MODEL' }) } catch { $threwF = $true }

        # G. точний (case-insensitive) збіг на КАНОНІЧНИХ Point/Component ->
        # THROW із синтетичним маркером, без реального шляху/пароля/
        # webhook/секрету в тексті винятку.
        Reset-BRAVODataRestoreTestFailPointEnv
        $env:BRAVO_DATARESTORE_TEST_HOOKS = 'ACCEPTANCE_ONLY'
        $env:BRAVO_DATARESTORE_TEST_FAILPOINT = 'AfterMoveAside:BLOG'
        $threwG = $false
        $exceptionMessageG = $null
        try { [void](& $dataRestoreModule { Invoke-BRAVODataRestoreTestFailPoint -Point 'AfterMoveAside' -Component 'BLOG' }) } catch {
            $threwG = $true
            $exceptionMessageG = [string]$_.Exception.Message
        }

        # H. wildcard відхиляється (не exact match) -> NO THROW.
        Reset-BRAVODataRestoreTestFailPointEnv
        $env:BRAVO_DATARESTORE_TEST_HOOKS = 'ACCEPTANCE_ONLY'
        $env:BRAVO_DATARESTORE_TEST_FAILPOINT = 'AfterMoveAside:*'
        $threwH = $false
        try { [void](& $dataRestoreModule { Invoke-BRAVODataRestoreTestFailPoint -Point 'AfterMoveAside' -Component 'BLOG' }) } catch { $threwH = $true }

        # I. canonical allowlist: НЕканонічний Component (синтетичний BAZA)
        # -> NO THROW, навіть попри валідний guard і точний self-match
        # Point/Component. Component-allowlist: лише MODEL/BLOG/BRAVOEXCH.
        Reset-BRAVODataRestoreTestFailPointEnv
        $env:BRAVO_DATARESTORE_TEST_HOOKS = 'ACCEPTANCE_ONLY'
        $env:BRAVO_DATARESTORE_TEST_FAILPOINT = 'AfterMoveAside:BAZA'
        $threwI = $false
        try { [void](& $dataRestoreModule { Invoke-BRAVODataRestoreTestFailPoint -Point 'AfterMoveAside' -Component 'BAZA' }) } catch { $threwI = $true }

        # J. canonical allowlist: НЕканонічна Point (BeforeExtraction — точки
        # такої немає у виклику production pipeline) -> NO THROW, навіть із
        # канонічним Component і точним self-match.
        Reset-BRAVODataRestoreTestFailPointEnv
        $env:BRAVO_DATARESTORE_TEST_HOOKS = 'ACCEPTANCE_ONLY'
        $env:BRAVO_DATARESTORE_TEST_FAILPOINT = 'BeforeExtraction:BLOG'
        $threwJ = $false
        try { [void](& $dataRestoreModule { Invoke-BRAVODataRestoreTestFailPoint -Point 'BeforeExtraction' -Component 'BLOG' }) } catch { $threwJ = $true }

        Test-BRAVOCondition `
            -Condition (-not $threwA -and -not $threwB -and -not $threwC -and -not $threwD -and -not $threwE -and -not $threwF -and -not $threwH) `
            -Name "DataRestore/TestFailPointFailClosedOnGuardOrFormatMismatch" `
            -Failure "Invoke-BRAVODataRestoreTestFailPoint має лишатися no-op (без throw), якщо: guard відсутній (A), guard неправильний (B), failpoint відсутній при валідному guard (C), формат некоректний (D), Point не збігається (E), Component не збігається (F), або задано wildcard замість точного значення (H) — жодна з цих ситуацій не повинна активувати injection"
        Test-BRAVOCondition `
            -Condition (
                $threwG -and
                $exceptionMessageG.Contains('BRAVO_DATARESTORE_TEST_FAILPOINT') -and
                -not ($exceptionMessageG -match 'E:\\|\\LIMS|password|pwd|secret|token|https?://')
            ) `
            -Name "DataRestore/TestFailPointThrowsOnExactMatch" `
            -Failure "при ТОЧНОМУ (case-insensitive) збігу канонічних Point+Component (AfterMoveAside/BLOG) з двома валідними guard-змінними Invoke-BRAVODataRestoreTestFailPoint має кинути виняток із синтетичним маркером BRAVO_DATARESTORE_TEST_FAILPOINT, без жодного реального шляху/секрету в тексті"
        Test-BRAVOCondition `
            -Condition (-not $threwI -and -not $threwJ) `
            -Name "DataRestore/TestFailPointRejectsNonCanonicalPointOrComponent" `
            -Failure "Invoke-BRAVODataRestoreTestFailPoint має лишатися no-op для НЕканонічного Component (I: синтетичний BAZA, поза MODEL/BLOG/BRAVOEXCH) і НЕканонічної Point (J: BeforeExtraction, якої немає в production pipeline) — навіть при валідному guard і точному self-match аргументів виклику"

        # --- Поведінковий тест: production-подібна послідовність
        # MoveAside:A -> MoveAside:B -> FailPoint:B(throw) -> ІСНУЮЧИЙ catch
        # -> Rollback:B (Undo-BRAVODataRestoreMoveAside) -> completed A існує
        # -> Rollback:Completed A (Undo-BRAVODataRestoreCompletedComponents).
        # Використовує РЕАЛЬНІ production-функції (той самий $dataRestoreModule,
        # що й вище) на тимчасових каталогах — не копіює/не дублює алгоритм.
        $sequenceRoot = Join-Path ([IO.Path]::GetTempPath()) ("BRAVO_DATA_RESTORE_FAILPOINT_SEQ_SELF_TEST_{0}" -f [guid]::NewGuid().ToString('N'))
        try {
            [void][IO.Directory]::CreateDirectory($sequenceRoot)
            $liveSeqA = Join-Path $sequenceRoot 'MODEL'
            $prerestoreSeqA = Join-Path $sequenceRoot 'MODEL.prerestore_20260815_000000'
            $liveSeqB = Join-Path $sequenceRoot 'BLOG'
            $prerestoreSeqB = Join-Path $sequenceRoot 'BLOG.prerestore_20260815_000000'

            Reset-BRAVODataRestoreTestFailPointEnv
            $env:BRAVO_DATARESTORE_TEST_HOOKS = 'ACCEPTANCE_ONLY'
            $env:BRAVO_DATARESTORE_TEST_FAILPOINT = 'AfterMoveAside:BLOG'

            $sequenceResult = & $dataRestoreModule {
                param($liveA, $prerestoreA, $liveB, $prerestoreB)

                $sequenceLog = New-Object System.Collections.Generic.List[string]
                $completedInPlaceComponents = New-Object System.Collections.Generic.List[object]

                # --- Component A: move-aside реальний, успішний (real fixture,
                # не production-loop, лише прямий виклик реальної функції) ---
                [void][IO.Directory]::CreateDirectory($liveA)
                [IO.File]::WriteAllText((Join-Path $liveA 'original.txt'), 'old-model')
                [IO.Directory]::Move($liveA, $prerestoreA)
                [void][IO.Directory]::CreateDirectory($liveA)
                [IO.File]::WriteAllText((Join-Path $liveA 'restored.txt'), 'new-model')
                $sequenceLog.Add('MoveAside:A')
                $completedInPlaceComponents.Add([pscustomobject]@{
                    Type = 'MODEL'; LiveDirectory = $liveA; PrerestoreDirectory = $prerestoreA; MoveAsidePerformed = $true
                })

                # --- Component B: move-aside реальний, успішний, ПОТІМ
                # ТОЙ САМИЙ виклик failpoint, що й у production-циклі ---
                [void][IO.Directory]::CreateDirectory($liveB)
                [IO.File]::WriteAllText((Join-Path $liveB 'original.txt'), 'old-blog')
                [IO.Directory]::Move($liveB, $prerestoreB)
                [void][IO.Directory]::CreateDirectory($liveB)
                [IO.File]::WriteAllText((Join-Path $liveB 'restored.txt'), 'new-blog')
                $sequenceLog.Add('MoveAside:B')

                $caughtHere = $false
                try {
                    Invoke-BRAVODataRestoreTestFailPoint -Point 'AfterMoveAside' -Component 'BLOG'
                    $sequenceLog.Add('Extraction:B (НЕ МАЄ ВІДБУТИСЯ)')
                } catch {
                    # ТОЙ САМИЙ catch, що в production: спершу rollback
                    # поточного компонента B, потім — уже завершених (A).
                    $sequenceLog.Add('FailPoint:B')
                    $rollbackB = Undo-BRAVODataRestoreMoveAside `
                        -LiveDirectory $liveB -PrerestoreDirectory $prerestoreB -MoveAsidePerformed $true -TargetCreatedByThisRun $true
                    if ($rollbackB.Success) { $sequenceLog.Add('Rollback:B') }
                    if ($completedInPlaceComponents.Count -gt 0) {
                        $crossRollback = Undo-BRAVODataRestoreCompletedComponents `
                            -CompletedComponents @($completedInPlaceComponents.ToArray())
                        if (@($crossRollback.RolledBack) -contains 'MODEL') { $sequenceLog.Add('RollbackCompleted:A') }
                    }
                    $caughtHere = $true
                }

                [pscustomobject]@{
                    CaughtHere = $caughtHere
                    Sequence = $sequenceLog.ToArray()
                    LiveAHasOriginal = (Test-Path -LiteralPath (Join-Path $liveA 'original.txt'))
                    LiveAHasRestored = (Test-Path -LiteralPath (Join-Path $liveA 'restored.txt'))
                    LiveBHasOriginal = (Test-Path -LiteralPath (Join-Path $liveB 'original.txt'))
                    LiveBHasRestored = (Test-Path -LiteralPath (Join-Path $liveB 'restored.txt'))
                    PrerestoreAGone = -not (Test-Path -LiteralPath $prerestoreA)
                    PrerestoreBGone = -not (Test-Path -LiteralPath $prerestoreB)
                }
            } $liveSeqA $prerestoreSeqA $liveSeqB $prerestoreSeqB

            Test-BRAVOCondition `
                -Condition (
                    $sequenceResult.CaughtHere -and
                    (($sequenceResult.Sequence) -join ',') -eq 'MoveAside:A,MoveAside:B,FailPoint:B,Rollback:B,RollbackCompleted:A' -and
                    $sequenceResult.LiveAHasOriginal -and -not $sequenceResult.LiveAHasRestored -and
                    $sequenceResult.LiveBHasOriginal -and -not $sequenceResult.LiveBHasRestored -and
                    $sequenceResult.PrerestoreAGone -and $sequenceResult.PrerestoreBGone
                ) `
                -Name "DataRestore/TestFailPointFlowsIntoExistingCrossComponentRollback" `
                -Failure "Injected failpoint після move-aside компонента B має потрапляти в ІСНУЮЧИЙ production catch (без окремого test-only rollback шляху): спершу rollback поточного B, потім rollback уже завершеного A (реальні Undo-BRAVODataRestoreMoveAside/Undo-BRAVODataRestoreCompletedComponents) — обидва компоненти мають повернутися РІВНО до pre-run стану"
        } finally {
            if (Test-Path -LiteralPath $sequenceRoot) {
                Remove-Item -LiteralPath $sequenceRoot -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
    } finally {
        Reset-BRAVODataRestoreTestFailPointEnv
    }

    # --- 6.2. Restore safety review (PR #40): move-aside FAILURE ніколи не
    # має видаляти оригінальні live-дані. Для InPlace TargetDirectory ===
    # LiveSourceDirectory — якщо move-aside провалюється (Success=false),
    # ЖОДНОЇ мутації ще не відбулось: production-catch не має права
    # викликати Undo-BRAVODataRestoreMoveAside (яка Remove-Item-ить
    # $LiveDirectory) на ще незайманому оригіналі. Реальна
    # Invoke-BRAVODataRestoreMoveAside на заблокованому каталозі + точна
    # armed-гілка з production-циклу (structural-перевірка нижче). ---------
    $moveAsideFailureRoot = Join-Path ([IO.Path]::GetTempPath()) ("BRAVO_DATA_RESTORE_MOVEASIDE_FAIL_SELF_TEST_{0}" -f [guid]::NewGuid().ToString('N'))
    $lockedLiveStream = $null
    try {
        [void][IO.Directory]::CreateDirectory($moveAsideFailureRoot)
        $liveFail = Join-Path $moveAsideFailureRoot 'MODEL'
        $prerestoreFail = Join-Path $moveAsideFailureRoot 'MODEL.prerestore_20260815_010000'
        [void][IO.Directory]::CreateDirectory($liveFail)
        [IO.File]::WriteAllText((Join-Path $liveFail 'production.txt'), 'live-data-must-survive')
        # Ексклюзивний handle на файл ВСЕРЕДИНІ live-каталогу: на NTFS
        # Directory.Move каталогу з відкритим файлом усередині провалюється
        # (файл, не сам каталог, тримає handle) — той самий сценарій, що й
        # реальний "щось тримає дерево" з production.
        $lockedLiveStream = [IO.File]::Open(
            (Join-Path $liveFail 'production.txt'),
            [IO.FileMode]::Open, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)

        $moveAsideOutcome = & $dataRestoreModule {
            param($live, $prerestore)
            Invoke-BRAVODataRestoreMoveAside -LiveDirectory $live -PrerestoreDirectory $prerestore
        } $liveFail $prerestoreFail

        # Точна гілка з production-циклу (BRAVO.DataRestore.Runtime.ps1):
        # `$moveAsideArmed` стає true ЛИШЕ після Success=true; catch викликає
        # Undo-BRAVODataRestoreMoveAside ЛИШЕ якщо armed. Тут Success=false
        # -> Undo НЕ викликається, що й перевіряється нижче.
        $moveAsideArmedForTest = [bool]$moveAsideOutcome.Success
        if ($moveAsideArmedForTest) {
            [void](& $dataRestoreModule {
                param($live, $prerestore, $performed)
                Undo-BRAVODataRestoreMoveAside -LiveDirectory $live -PrerestoreDirectory $prerestore -MoveAsidePerformed $performed -TargetCreatedByThisRun $true
            } $liveFail $prerestoreFail ([bool]$moveAsideOutcome.Performed))
        }

        $lockedLiveStream.Dispose()
        $lockedLiveStream = $null

        Test-BRAVOCondition `
            -Condition (
                -not [bool]$moveAsideOutcome.Success -and
                -not [bool]$moveAsideOutcome.Performed -and
                -not $moveAsideArmedForTest -and
                (Test-Path -LiteralPath $liveFail -PathType Container) -and
                (Test-Path -LiteralPath (Join-Path $liveFail 'production.txt')) -and
                ([IO.File]::ReadAllText((Join-Path $liveFail 'production.txt'))) -eq 'live-data-must-survive' -and
                -not (Test-Path -LiteralPath $prerestoreFail)
            ) `
            -Name "DataRestore/MoveAsideFailurePreservesOriginalLiveData" `
            -Failure "коли move-aside провалюється (Success=false), транзакція компонента НЕ armed: production-catch не має права викликати Undo-BRAVODataRestoreMoveAside на оригінальному live-каталозі (TargetDirectory===LiveDirectory для InPlace) — інакше реальні production-дані видаляються, хоча жодна мутація ще не відбулась"

        Test-BRAVOCondition `
            -Condition (
                $dataRestoreRuntimeTextForTests.Contains('$moveAsideArmed = $false') -and
                $dataRestoreRuntimeTextForTests.Contains('$moveAsideArmed = $true') -and
                $dataRestoreRuntimeTextForTests.Contains('if ($moveAsideArmed) {') -and
                ($dataRestoreRuntimeTextForTests.IndexOf('$moveAsideArmed = $true') -lt $dataRestoreRuntimeTextForTests.IndexOf("Invoke-BRAVODataRestoreTestFailPoint -Point 'AfterMoveAside'"))
            ) `
            -Name "DataRestore/MoveAsideArmedFlagGatesCurrentComponentRollback" `
            -Failure "production-цикл має явний `$moveAsideArmed прапорець (false за замовчуванням, true лише після move-aside Success=true, до failpoint-виклику), і catch-гілка має перевіряти його ПЕРЕД викликом Undo-BRAVODataRestoreMoveAside для поточного компонента"
    } finally {
        if ($null -ne $lockedLiveStream) { $lockedLiveStream.Dispose() }
        if (Test-Path -LiteralPath $moveAsideFailureRoot) {
            Remove-Item -LiteralPath $moveAsideFailureRoot -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
    } catch { Register-BRAVOSelfTestSectionFault -ErrorRecord $_ } finally { Complete-BRAVOSelfTestSection -Name 'DataRestore/PathGuardsFailClosed' } }
    if (Enter-BRAVOSelfTestSection -Name 'DataRestore/CurrentComponentRollbackFailurePreservesPrerestoreCopy' -DependsOn 'DataRestore/PathGuardsFailClosed') { try {

    # --- 6.3. Restore safety review (PR #40): відкат САМОГО поточного
    # компонента, що провалився, теж може не завершитись — статус має
    # явно стати ROLLBACK_FAILED (не generic FAILED), а PrerestoreDirectory
    # — зберегтися для ручного повернення. ---------------------------------
    $currentRollbackFailureRoot = Join-Path ([IO.Path]::GetTempPath()) ("BRAVO_DATA_RESTORE_CURRENT_ROLLBACK_FAIL_SELF_TEST_{0}" -f [guid]::NewGuid().ToString('N'))
    $lockedPartialStream = $null
    try {
        [void][IO.Directory]::CreateDirectory($currentRollbackFailureRoot)
        $liveRB = Join-Path $currentRollbackFailureRoot 'MODEL'
        $prerestoreRB = Join-Path $currentRollbackFailureRoot 'MODEL.prerestore_20260815_020000'
        # Стан ПІСЛЯ успішного move-aside + New-Item нової цілі + часткової
        # (невдалої) extraction — саме те, що бачить production-catch.
        [void][IO.Directory]::CreateDirectory($prerestoreRB)
        [IO.File]::WriteAllText((Join-Path $prerestoreRB 'original.txt'), 'old')
        [void][IO.Directory]::CreateDirectory($liveRB)
        [IO.File]::WriteAllText((Join-Path $liveRB 'partial.txt'), 'partial-extraction')
        $lockedPartialStream = [IO.File]::Open(
            (Join-Path $liveRB 'partial.txt'),
            [IO.FileMode]::Open, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)

        $rollbackOutcome = & $dataRestoreModule {
            param($live, $prerestore)
            Undo-BRAVODataRestoreMoveAside -LiveDirectory $live -PrerestoreDirectory $prerestore -MoveAsidePerformed $true -TargetCreatedByThisRun $true
        } $liveRB $prerestoreRB

        $lockedPartialStream.Dispose()
        $lockedPartialStream = $null

        Test-BRAVOCondition `
            -Condition (
                -not [bool]$rollbackOutcome.Success -and
                (Test-Path -LiteralPath $prerestoreRB) -and
                ([string]$rollbackOutcome.Error).Contains($prerestoreRB)
            ) `
            -Name "DataRestore/CurrentComponentRollbackFailurePreservesPrerestoreCopy" `
            -Failure "коли rollback самого поточного компонента (Undo-BRAVODataRestoreMoveAside) не вдається, prerestore-копія має лишитись на диску, а помилка — містити шлях до неї для ручного повернення"

        Test-BRAVOCondition `
            -Condition (
                $dataRestoreRuntimeTextForTests.Contains("`$currentComponentStatus = 'ROLLBACK_FAILED'") -and
                $dataRestoreRuntimeTextForTests.Contains('$currentComponentPrerestoreDirectory = $planComponent.PrerestoreDirectory') -and
                $dataRestoreRuntimeTextForTests.Contains('-Status $currentComponentStatus') -and
                $dataRestoreRuntimeTextForTests.Contains('-PrerestoreDirectory $currentComponentPrerestoreDirectory')
            ) `
            -Name "DataRestore/CurrentComponentOwnRollbackFailureYieldsRollbackFailedStatus" `
            -Failure "коли rollback ПОТОЧНОГО (провального) компонента сам не завершується, його термінальний статус має стати ROLLBACK_FAILED (не generic FAILED), а PrerestoreDirectory — потрапити в Add-BRAVODataRestoreComponentResult для показу оператору"
    } finally {
        if ($null -ne $lockedPartialStream) { $lockedPartialStream.Dispose() }
        if (Test-Path -LiteralPath $currentRollbackFailureRoot) {
            Remove-Item -LiteralPath $currentRollbackFailureRoot -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    # --- 6.4. Restore safety review (PR #40): generationId зі ЗМІСТУ
    # manifest-а (недовірений вхід, особливо Source=SFTP) має пройти
    # канонічну формат-перевірку ПЕРЕД участю в Join-Path/staging-шляхах. ---
    $genIdValid1 = & $dataRestoreModule { Test-BRAVODataRestoreGenerationIdFormat -GenerationId '20260814_230004' }
    $genIdValid2 = & $dataRestoreModule { Test-BRAVODataRestoreGenerationIdFormat -GenerationId '20260814_230004_1' }
    $genIdTraversal1 = & $dataRestoreModule { Test-BRAVODataRestoreGenerationIdFormat -GenerationId '..\victim' }
    $genIdTraversal2 = & $dataRestoreModule { Test-BRAVODataRestoreGenerationIdFormat -GenerationId '../victim' }
    $genIdAbsolute = & $dataRestoreModule { Test-BRAVODataRestoreGenerationIdFormat -GenerationId 'C:\victim' }
    $genIdUnc = & $dataRestoreModule { Test-BRAVODataRestoreGenerationIdFormat -GenerationId '\\server\share' }
    $genIdWrongSeparator = & $dataRestoreModule { Test-BRAVODataRestoreGenerationIdFormat -GenerationId '20260814-230004' }
    $genIdArbitrary = & $dataRestoreModule { Test-BRAVODataRestoreGenerationIdFormat -GenerationId 'arbitrary text' }
    $genIdEmpty = & $dataRestoreModule { Test-BRAVODataRestoreGenerationIdFormat -GenerationId '' }
    Test-BRAVOCondition `
        -Condition (
            $genIdValid1 -eq $true -and
            $genIdValid2 -eq $true -and
            $genIdTraversal1 -eq $false -and
            $genIdTraversal2 -eq $false -and
            $genIdAbsolute -eq $false -and
            $genIdUnc -eq $false -and
            $genIdWrongSeparator -eq $false -and
            $genIdArbitrary -eq $false -and
            $genIdEmpty -eq $false
        ) `
        -Name "DataRestore/GenerationIdFormatRejectsPathTraversal" `
        -Failure "Test-BRAVODataRestoreGenerationIdFormat має приймати лише yyyyMMdd_HHmmss(_N) і відхиляти будь-що інше — відносні/абсолютні/UNC шляхи, неправильний роздільник, довільний текст, порожній рядок"

    # Containment-перевірка (defense-in-depth поверх формату): обчислений
    # staging-шлях generation має лежати ВСЕРЕДИНІ staging root — той самий
    # Test-BRAVODataRestorePathWithin, що й для OutOfPlace -TargetPath.
    $genIdContainmentOk = & $dataRestoreModule {
        Test-BRAVODataRestorePathWithin -Path 'C:\BACKUP\RESTORE_STAGING\20260814_230004' -Directory 'C:\BACKUP\RESTORE_STAGING'
    }
    $genIdContainmentEscape = & $dataRestoreModule {
        Test-BRAVODataRestorePathWithin -Path 'C:\BACKUP\RESTORE_STAGING\..\..\Windows\System32' -Directory 'C:\BACKUP\RESTORE_STAGING'
    }
    Test-BRAVOCondition `
        -Condition ($genIdContainmentOk -eq $true -and $genIdContainmentEscape -eq $false) `
        -Name "DataRestore/GenerationIdStagingPathContainmentAssertion" `
        -Failure "обчислений staging-шлях generation (stagingRoot + generationId) має проходити containment-перевірку Test-BRAVODataRestorePathWithin відносно staging root"

    Test-BRAVOCondition `
        -Condition (
            $dataRestoreRuntimeTextForTests.Contains('-not (Test-BRAVODataRestoreGenerationIdFormat -GenerationId $GenerationId)') -and
            $dataRestoreRuntimeTextForTests.Contains('-not (Test-BRAVODataRestoreGenerationIdFormat -GenerationId $script:dataRestoreSelectedGenerationId)') -and
            $dataRestoreRuntimeTextForTests.Contains('-not (Test-BRAVODataRestorePathWithin -Path $script:dataRestoreStagingGenerationRoot -Directory $stagingRootPath)')
        ) `
        -Name "DataRestore/GenerationIdValidatedAtCliAndManifestSelection" `
        -Failure "той самий канонічний Test-BRAVODataRestoreGenerationIdFormat має застосовуватись і до -GenerationId з командного рядка, і до generationId, прочитаного зі ЗМІСТУ обраного manifest-а, ПЕРЕД побудовою staging-шляху, плюс containment-перевірка обчисленого шляху"

    # --- 6.5. Restore safety review (PR #40): OutOfPlace має захищати УСІ
    # discovered live-джерела (MODEL/BLOG/BRAVOEXCH), а не лише запитаний
    # -Component — інакше відновлення MODEL могло б влучити у live BLOG. ---
    $multiSourceTestRoot = Join-Path ([IO.Path]::GetTempPath()) ("BRAVO_DATA_RESTORE_MULTI_SOURCE_SELF_TEST_{0}" -f [guid]::NewGuid().ToString('N'))
    try {
        $multiBackupRoot = Join-Path $multiSourceTestRoot 'BACKUP'
        $multiRuntimeRoot = Join-Path $multiSourceTestRoot 'RUNTIME'
        $multiStagingRoot = Join-Path $multiBackupRoot 'RESTORE_STAGING'
        $multiLiveRoot = Join-Path $multiSourceTestRoot 'LIVE'
        $multiLiveModel = Join-Path $multiLiveRoot 'MODEL'
        $multiLiveBlog = Join-Path $multiLiveRoot 'BLOG'
        $multiLiveBravoexch = Join-Path $multiLiveRoot 'BRAVOEXCH'
        foreach ($multiDirectory in @($multiBackupRoot, $multiRuntimeRoot, $multiStagingRoot, $multiLiveModel, $multiLiveBlog, $multiLiveBravoexch)) {
            [void][IO.Directory]::CreateDirectory($multiDirectory)
        }
        $multiDefinitions = @(
            [pscustomobject]@{ Type = 'MODEL'; Source = (Join-Path $multiLiveModel 'model.gdb') },
            [pscustomobject]@{ Type = 'BLOG'; Source = (Join-Path $multiLiveBlog 'blog.db') },
            [pscustomobject]@{ Type = 'BRAVOEXCH'; Source = (Join-Path $multiLiveBravoexch 'exch.db') }
        )
        $multiPlanInvoke = {
            param($Module, $TargetPath, $Definitions)
            & $Module {
                param($t, $b, $r, $s, $d)
                Get-BRAVODataRestorePlan `
                    -ComponentTypes @('MODEL') `
                    -RestoreMode 'OutOfPlace' `
                    -RequestedTargetPath $t `
                    -BackupRoot $b `
                    -RuntimeRootPath $r `
                    -StagingRoot $s `
                    -ArchiveDefinitions $d `
                    -RunStamp '20260814_120000'
            } $TargetPath $multiBackupRoot $multiRuntimeRoot $multiStagingRoot $Definitions
        }
        # Запитано лише MODEL, але ціль перетинається з BLOG/BRAVOEXCH.
        $multiIntoBlog = & $multiPlanInvoke $dataRestoreModule (Join-Path $multiLiveBlog 'OUT') $multiDefinitions
        $multiEqualsBravoexch = & $multiPlanInvoke $dataRestoreModule $multiLiveBravoexch $multiDefinitions
        $multiParentOfBlog = & $multiPlanInvoke $dataRestoreModule $multiLiveRoot $multiDefinitions
        $multiSafeTarget = & $multiPlanInvoke $dataRestoreModule (Join-Path $multiSourceTestRoot 'SAFE_TARGET') $multiDefinitions

        Test-BRAVOCondition `
            -Condition (
                -not $multiIntoBlog.Success -and
                -not $multiEqualsBravoexch.Success -and
                -not $multiParentOfBlog.Success -and
                $multiSafeTarget.Success
            ) `
            -Name "DataRestore/OutOfPlaceProtectsAllDiscoveredLiveSourcesNotOnlyRequested" `
            -Failure "Get-BRAVODataRestorePlan (OutOfPlace) має відхиляти -TargetPath, що влучає в БУДЬ-ЯКЕ discovered live-джерело (навіть НЕ запитаного зараз компонента) — ціль всередині live BLOG, точний збіг з live BRAVOEXCH, і батьківський каталог, що містить live BLOG, мають відхилятись попри запит лише -Component MODEL; безпечна ціль поза всіма джерелами — приймається"
    } finally {
        if (Test-Path -LiteralPath $multiSourceTestRoot) {
            Remove-Item -LiteralPath $multiSourceTestRoot -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    # --- 6.6. Restore safety review (PR #40): SFTP пошук COMPLETE generation
    # не має обриватись на перших 10 manifest-ах. Ізольований модуль:
    # реальна Invoke-BRAVODataRestoreSftpManifestFetch (той самий батчинг-
    # алгоритм), але з test double замість WinSCP.com (жодного мережевого
    # виклику). ------------------------------------------------------------
    $sftpFetchParseTokens = $null
    $sftpFetchParseErrors = $null
    $sftpFetchAst = [Management.Automation.Language.Parser]::ParseInput(
        $dataRestoreRuntimeTextForTests, [ref]$sftpFetchParseTokens, [ref]$sftpFetchParseErrors)
    $sftpFetchFunctionNames = @('Invoke-BRAVODataRestoreSftpManifestFetch', 'Get-BRAVODataRestoreSftpOperationTimeoutSeconds', 'Get-BRAVODataRestoreWinSCPDownloads', 'New-BRAVODataRestoreWinSCPNamespaceManager', 'Test-BRAVODataRestoreWinSCPListingSucceeded', 'Get-BRAVODataRestoreGenerationIdSortKey', 'Sort-BRAVODataRestoreManifestNamesByGenerationDescending')
    $sftpFetchFunctionTexts = @()
    foreach ($sftpFetchFunctionName in $sftpFetchFunctionNames) {
        $sftpFetchFunctionAst = @($sftpFetchAst.FindAll({
            param($candidate) $candidate -is [Management.Automation.Language.FunctionDefinitionAst] -and
                $candidate.Name -eq $sftpFetchFunctionName
        }, $true)) | Select-Object -First 1
        if ($null -eq $sftpFetchFunctionAst) { throw "function not found for SFTP fetch isolation test: $sftpFetchFunctionName" }
        $sftpFetchFunctionTexts += $sftpFetchFunctionAst.Extent.Text
    }
    $sftpFetchStubs = @'
function Invoke-BRAVODataRestoreWinSCPScript {
    # Test double: без реального WinSCP.com/мережі. 'ls' повертає
    # маркерний Xml (парситься нижче тестовим Get-BRAVODataRestoreWinSCPListingNames);
    # 'get' матеріалізує локальний manifest-файл із фікстур сценарію і
    # будує СПРАВЖНІЙ XmlDocument у WinSCP-схемі (w:download/w:filename/
    # w:result), щоб РЕАЛЬНА Get-BRAVODataRestoreWinSCPDownloads могла його
    # розпарсити — саме так перевіряється fail-closed поведінка на
    # per-download відмові. Файл, відсутній у $script:BRAVOSelfTestSftpManifestContent,
    # симулює провалене завантаження (result success="false").
    param([string[]]$Commands, [int]$TimeoutSeconds)
    if (@($Commands) -match '^ls ') {
        # $script:BRAVOSelfTestSftpListingSucceeded (за замовчуванням true,
        # якщо сценарій не задав інакше) керує w:result success для
        # ls-fail-closed тесту нижче.
        $listingSucceeded = if ($null -eq $script:BRAVOSelfTestSftpListingSucceeded) { $true } else { [bool]$script:BRAVOSelfTestSftpListingSucceeded }
        $listingNamespaceUri = 'http://winscp.net/schema/session/1.0'
        $listingXmlDocument = New-Object System.Xml.XmlDocument
        $listingSessionNode = $listingXmlDocument.CreateElement('session', $listingNamespaceUri)
        [void]$listingXmlDocument.AppendChild($listingSessionNode)
        $lsNode = $listingXmlDocument.CreateElement('ls', $listingNamespaceUri)
        $lsResultNode = $listingXmlDocument.CreateElement('result', $listingNamespaceUri)
        [void]$lsResultNode.SetAttribute('success', $(if ($listingSucceeded) { 'true' } else { 'false' }))
        [void]$lsNode.AppendChild($lsResultNode)
        $filesNode = $listingXmlDocument.CreateElement('files', $listingNamespaceUri)
        foreach ($listingFileName in @($script:BRAVOSelfTestSftpListingNames)) {
            $fileNode = $listingXmlDocument.CreateElement('file', $listingNamespaceUri)
            $filenameNode = $listingXmlDocument.CreateElement('filename', $listingNamespaceUri)
            [void]$filenameNode.SetAttribute('value', $listingFileName)
            [void]$fileNode.AppendChild($filenameNode)
            [void]$filesNode.AppendChild($fileNode)
        }
        [void]$lsNode.AppendChild($filesNode)
        [void]$listingSessionNode.AppendChild($lsNode)
        return [pscustomobject]@{ Success = $true; Xml = $listingXmlDocument; Error = $null }
    }
    $namespaceUri = 'http://winscp.net/schema/session/1.0'
    $xmlDocument = New-Object System.Xml.XmlDocument
    $sessionNode = $xmlDocument.CreateElement('session', $namespaceUri)
    [void]$xmlDocument.AppendChild($sessionNode)
    foreach ($command in @($Commands)) {
        if ($command -match 'get "[^"]*/(?<name>[^"/]+)" "(?<local>[^"]+)"') {
            $manifestName = $Matches['name']
            $manifestContent = $script:BRAVOSelfTestSftpManifestContent[$manifestName]
            $downloadNode = $xmlDocument.CreateElement('download', $namespaceUri)
            $filenameNode = $xmlDocument.CreateElement('filename', $namespaceUri)
            [void]$filenameNode.SetAttribute('value', $manifestName)
            [void]$downloadNode.AppendChild($filenameNode)
            $resultNode = $xmlDocument.CreateElement('result', $namespaceUri)
            if ($null -ne $manifestContent) {
                [IO.File]::WriteAllText($Matches['local'], $manifestContent)
                [void]$resultNode.SetAttribute('success', 'true')
            } else {
                [void]$resultNode.SetAttribute('success', 'false')
                $messageNode = $xmlDocument.CreateElement('message', $namespaceUri)
                $messageNode.InnerText = 'simulated download failure'
                [void]$resultNode.AppendChild($messageNode)
            }
            [void]$downloadNode.AppendChild($resultNode)
            [void]$sessionNode.AppendChild($downloadNode)
        }
    }
    return [pscustomobject]@{ Success = $true; Xml = $xmlDocument; Error = $null }
}
'@
    # Get-BRAVODataRestoreWinSCPListingNames — РЕАЛЬНА production-функція
    # (не stub): тепер, коли 'ls' стаб вище будує справжній
    # schema-конформний XmlDocument, реальний парсер коректно його читає —
    # немає причини дублювати логіку окремим test double.
    $sftpFetchFunctionNames += 'Get-BRAVODataRestoreWinSCPListingNames'
    $sftpFetchFunctionAstForListing = @($sftpFetchAst.FindAll({
        param($candidate) $candidate -is [Management.Automation.Language.FunctionDefinitionAst] -and
            $candidate.Name -eq 'Get-BRAVODataRestoreWinSCPListingNames'
    }, $true)) | Select-Object -First 1
    if ($null -eq $sftpFetchFunctionAstForListing) { throw "function not found for SFTP fetch isolation test: Get-BRAVODataRestoreWinSCPListingNames" }
    $sftpFetchFunctionTexts += $sftpFetchFunctionAstForListing.Extent.Text
    $sftpFetchModule = New-BRAVOSelfTestRuntimeModule `
        -SourceText ($sftpFetchStubs + [Environment]::NewLine + ($sftpFetchFunctionTexts -join [Environment]::NewLine)) `
        -FunctionNames (@('Invoke-BRAVODataRestoreWinSCPScript') + $sftpFetchFunctionNames)

    function New-BRAVOSelfTestSftpManifestFixture {
        param([string]$GenerationId, [string]$Status)
        return (@{ generationId = $GenerationId; status = $Status } | ConvertTo-Json -Compress)
    }

    $sftpFetchTestRoot = Join-Path ([IO.Path]::GetTempPath()) ("BRAVO_DATA_RESTORE_SFTP_FETCH_SELF_TEST_{0}" -f [guid]::NewGuid().ToString('N'))
    try {
        [void][IO.Directory]::CreateDirectory($sftpFetchTestRoot)

        # #1: найновіший manifest уже COMPLETE -> обирається без додаткових батчів.
        $stagingDir1 = Join-Path $sftpFetchTestRoot 'case1'
        $names1 = @("BRAVO_BACKUP_20260814_100000.json", "BRAVO_BACKUP_20260813_100000.json")
        $content1 = @{
            'BRAVO_BACKUP_20260814_100000.json' = (New-BRAVOSelfTestSftpManifestFixture '20260814_100000' 'COMPLETE')
            'BRAVO_BACKUP_20260813_100000.json' = (New-BRAVOSelfTestSftpManifestFixture '20260813_100000' 'COMPLETE')
        }
        $result1 = & $sftpFetchModule {
            param($dir, $names, $content)
            $script:sftpDirectories = @{ Manifest = '/remote/manifests' }
            $script:BRAVOSelfTestSftpListingNames = $names
            $script:BRAVOSelfTestSftpManifestContent = $content
            Invoke-BRAVODataRestoreSftpManifestFetch -StagingManifestDirectory $dir -RequestedGenerationId $null
        } $stagingDir1 $names1 $content1

        # #2: перші 10 (batch 1) — INCOMPLETE/FAILED, 11-й (batch 2) — COMPLETE.
        $stagingDir2 = Join-Path $sftpFetchTestRoot 'case2'
        $names2 = New-Object System.Collections.Generic.List[string]
        $content2 = @{}
        for ($i = 1; $i -le 10; $i++) {
            $genId = "202608{0:D2}_100000" -f (30 - $i)
            $name = "BRAVO_BACKUP_$genId.json"
            $names2.Add($name)
            $content2[$name] = (New-BRAVOSelfTestSftpManifestFixture $genId 'INCOMPLETE')
        }
        $oldestGenId = '20260801_090000'
        $oldestName = "BRAVO_BACKUP_$oldestGenId.json"
        $names2.Add($oldestName)
        $content2[$oldestName] = (New-BRAVOSelfTestSftpManifestFixture $oldestGenId 'COMPLETE')
        $result2 = & $sftpFetchModule {
            param($dir, $names, $content)
            $script:sftpDirectories = @{ Manifest = '/remote/manifests' }
            $script:BRAVOSelfTestSftpListingNames = @($names)
            $script:BRAVOSelfTestSftpManifestContent = $content
            Invoke-BRAVODataRestoreSftpManifestFetch -StagingManifestDirectory $dir -RequestedGenerationId $null
        } $stagingDir2 $names2.ToArray() $content2

        # #3: декілька COMPLETE -> обирається найновіший.
        $stagingDir3 = Join-Path $sftpFetchTestRoot 'case3'
        $names3 = @("BRAVO_BACKUP_20260814_100000.json", "BRAVO_BACKUP_20260813_100000.json", "BRAVO_BACKUP_20260812_100000.json")
        $content3 = @{
            'BRAVO_BACKUP_20260814_100000.json' = (New-BRAVOSelfTestSftpManifestFixture '20260814_100000' 'COMPLETE')
            'BRAVO_BACKUP_20260813_100000.json' = (New-BRAVOSelfTestSftpManifestFixture '20260813_100000' 'COMPLETE')
            'BRAVO_BACKUP_20260812_100000.json' = (New-BRAVOSelfTestSftpManifestFixture '20260812_100000' 'INCOMPLETE')
        }
        $result3 = & $sftpFetchModule {
            param($dir, $names, $content)
            $script:sftpDirectories = @{ Manifest = '/remote/manifests' }
            $script:BRAVOSelfTestSftpListingNames = $names
            $script:BRAVOSelfTestSftpManifestContent = $content
            Invoke-BRAVODataRestoreSftpManifestFetch -StagingManifestDirectory $dir -RequestedGenerationId $null
        } $stagingDir3 $names3 $content3

        # #4: жодного COMPLETE серед усіх кандидатів -> коректна відмова.
        $stagingDir4 = Join-Path $sftpFetchTestRoot 'case4'
        $names4 = @("BRAVO_BACKUP_20260814_100000.json")
        $content4 = @{ 'BRAVO_BACKUP_20260814_100000.json' = (New-BRAVOSelfTestSftpManifestFixture '20260814_100000' 'INCOMPLETE') }
        $threw4 = $false
        $errorMessage4 = $null
        try {
            [void](& $sftpFetchModule {
                param($dir, $names, $content)
                $script:sftpDirectories = @{ Manifest = '/remote/manifests' }
                $script:BRAVOSelfTestSftpListingNames = $names
                $script:BRAVOSelfTestSftpManifestContent = $content
                Invoke-BRAVODataRestoreSftpManifestFetch -StagingManifestDirectory $dir -RequestedGenerationId $null
            } $stagingDir4 $names4 $content4)
        } catch {
            $threw4 = $true
            $errorMessage4 = [string]$_.Exception.Message
        }

        # #5: явний GenerationId -> точна поведінка одного generation (batch-логіка не задіяна).
        $stagingDir5 = Join-Path $sftpFetchTestRoot 'case5'
        $names5 = @('BRAVO_BACKUP_20260810_100000.json')
        $content5 = @{ 'BRAVO_BACKUP_20260810_100000.json' = (New-BRAVOSelfTestSftpManifestFixture '20260810_100000' 'COMPLETE') }
        $result5 = & $sftpFetchModule {
            param($dir, $names, $content)
            $script:sftpDirectories = @{ Manifest = '/remote/manifests' }
            $script:BRAVOSelfTestSftpListingNames = $names
            $script:BRAVOSelfTestSftpManifestContent = $content
            Invoke-BRAVODataRestoreSftpManifestFetch -StagingManifestDirectory $dir -RequestedGenerationId '20260810_100000'
        } $stagingDir5 $names5 $content5

        Test-BRAVOCondition `
            -Condition ([string]$result1.Manifest.generationId -eq '20260814_100000') `
            -Name "DataRestore/SftpManifestSearchSelectsNewestComplete" `
            -Failure "коли найновіший manifest уже COMPLETE, саме він має бути обраний"
        Test-BRAVOCondition `
            -Condition ([string]$result2.Manifest.generationId -eq $oldestGenId) `
            -Name "DataRestore/SftpManifestSearchContinuesBeyondFirstBatchOfTen" `
            -Failure "коли серед перших 10 (найновіших) manifest-ів немає COMPLETE, пошук має продовжуватись на наступний батч, а не обриватись жорстким Select-Object -First 10"
        Test-BRAVOCondition `
            -Condition ([string]$result3.Manifest.generationId -eq '20260814_100000') `
            -Name "DataRestore/SftpManifestSearchSelectsNewestAmongMultipleComplete" `
            -Failure "коли COMPLETE декілька, має обиратись найновіший з-поміж них"
        Test-BRAVOCondition `
            -Condition ($threw4 -and -not [string]::IsNullOrWhiteSpace($errorMessage4)) `
            -Name "DataRestore/SftpManifestSearchFailsCorrectlyWhenNoComplete" `
            -Failure "коли серед УСІХ переглянутих кандидатів немає жодного COMPLETE, функція має завершитись зрозумілою помилкою, а не мовчазним null"
        Test-BRAVOCondition `
            -Condition ([string]$result5.Manifest.generationId -eq '20260810_100000') `
            -Name "DataRestore/SftpManifestSearchExplicitGenerationIdUnaffectedByBatching" `
            -Failure "явний -RequestedGenerationId (генерація #5) має зберігати точну поведінку одного generation, не зачеплену батч-пошуком"
    } finally {
        if (Test-Path -LiteralPath $sftpFetchTestRoot) {
            Remove-Item -LiteralPath $sftpFetchTestRoot -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    # --- 6.6b. Завантаження архіву й sidecar з SFTP (аудит BT-DUET-004):
    # РЕАЛЬНА Invoke-BRAVODataRestoreSftpArchiveFetch з реальними парсером
    # WinSCP-XML і перевіркою ArchiveSize; test double — лише транспорт.
    # Раніше функція не мала жодного посилання в тестах: захист від
    # обрізаного архіву, чужого шляху в manifest-і й відмови передачі не
    # перевірявся. Дочірня область — за конвенцією #163.
    & {
        $fetchStubs = @'
function Write-DataRestoreLog { param([string]$Message, [string]$Level) }
function Invoke-BRAVODataRestoreWinSCPScript {
    param([string[]]$Commands, [int]$TimeoutSeconds)
    $script:FetchCalls.Add([string]::Join("`n", $Commands))
    if ($script:FetchMode -eq 'SessionFailed') { return [pscustomobject]@{ Success = $false; Xml = $null; Error = 'session-failed' } }
    $namespaceUri = 'http://winscp.net/schema/session/1.0'
    $document = New-Object System.Xml.XmlDocument
    $session = $document.CreateElement('session', $namespaceUri)
    [void]$document.AppendChild($session)
    foreach ($command in $Commands) {
        $paths = [regex]::Matches($command, '"([^"]+)"')
        $remotePath = $paths[0].Groups[1].Value
        $localPath = $paths[1].Groups[1].Value
        $isSidecar = $localPath.EndsWith('.sha512')
        if (-not ($isSidecar -and $script:FetchMode -eq 'SidecarMissing')) {
            $length = if ($isSidecar) { 10 } elseif ($script:FetchMode -eq 'Truncated') { 63 } else { 64 }
            [IO.File]::WriteAllBytes($localPath, (New-Object byte[] $length))
        }
        $download = $document.CreateElement('download', $namespaceUri)
        $fileName = $document.CreateElement('filename', $namespaceUri)
        [void]$fileName.SetAttribute('value', $remotePath)
        [void]$download.AppendChild($fileName)
        $result = $document.CreateElement('result', $namespaceUri)
        $isRefused = ($script:FetchMode -eq 'FileRefused' -and -not $isSidecar)
        [void]$result.SetAttribute('success', $(if ($isRefused) { 'false' } else { 'true' }))
        [void]$download.AppendChild($result)
        [void]$session.AppendChild($download)
    }
    return [pscustomobject]@{ Success = $true; Xml = $document; Error = $null }
}
'@
        $fetchModule = New-BRAVOSelfTestRuntimeModule `
            -SourceText ($dataRestoreRuntimeTextForTests + [Environment]::NewLine + $fetchStubs) `
            -PreferLastDefinitionOnDuplicate `
            -FunctionNames @('Write-DataRestoreLog', 'Invoke-BRAVODataRestoreWinSCPScript',
                'Invoke-BRAVODataRestoreSftpArchiveFetch', 'Get-BRAVODataRestoreSftpDirectoryForComponent',
                'Get-BRAVODataRestoreSftpTransferTimeoutSeconds', 'Get-BRAVODataRestoreWinSCPDownloads',
                'New-BRAVODataRestoreWinSCPNamespaceManager', 'Test-BRAVODataRestoreArchiveSize')
        $fetchRoot = Join-Path ([IO.Path]::GetTempPath()) ('bravo_dr_fetch_' + [guid]::NewGuid().ToString('N'))
        $invokeFetch = {
            param([string]$Case, [string]$Mode, [string]$ManifestArchivePath)
            $caseRoot = Join-Path $fetchRoot $Case
            $modelStaging = Join-Path $caseRoot 'MODEL'
            [void][IO.Directory]::CreateDirectory($modelStaging)
            [IO.File]::WriteAllText((Join-Path $modelStaging 'old.mdz.filepart'), 'stale')
            $manifest = [pscustomobject]@{ components = [pscustomobject]@{
                    MODEL = [pscustomobject]@{ ArchivePath = $ManifestArchivePath; ArchiveSize = 64 } } }
            $outcome = & $fetchModule {
                param($Manifest, $StagingRoot, $Mode)
                $script:FetchMode = $Mode
                $script:FetchCalls = New-Object System.Collections.Generic.List[string]
                $script:hashFileExtension = '.sha512'
                $script:sftpDirectories = @{ MODEL = '/remote/model'; Blog = '/remote/blog'; BravoExch = '/remote/exch' }
                $script:backupMonitoring = $null
                $staged = $null
                $message = ''
                try {
                    $staged = Invoke-BRAVODataRestoreSftpArchiveFetch -Manifest $Manifest -ComponentTypes @('MODEL') -StagingGenerationRoot $StagingRoot
                } catch { $message = [string]$_.Exception.Message }
                [pscustomobject]@{ Staged = $staged; Message = $message; Calls = $script:FetchCalls.ToArray() }
            } $manifest $caseRoot $Mode
            $outcome | Add-Member -MemberType NoteProperty -Name ModelStaging -Value $modelStaging
            return $outcome
        }
        try {
            $fetchOk = & $invokeFetch 'ok' 'Ok' 'lab_20260808_154300.mdz'
            Test-BRAVOCondition -Condition (
                $fetchOk.Message -eq '' -and $null -ne $fetchOk.Staged -and
                [string]$fetchOk.Staged['MODEL'].ArchivePath -eq (Join-Path $fetchOk.ModelStaging 'lab_20260808_154300.mdz') -and
                [string]$fetchOk.Staged['MODEL'].HashPath -eq (Join-Path $fetchOk.ModelStaging 'lab_20260808_154300.mdz.sha512') -and
                @($fetchOk.Calls).Count -eq 1 -and
                ([string]$fetchOk.Calls[0]).Contains('get -resumesupport=on "/remote/model/lab_20260808_154300.mdz"') -and
                -not (Test-Path -LiteralPath (Join-Path $fetchOk.ModelStaging 'old.mdz.filepart'))
            ) -Name 'DataRestore/SftpArchiveFetchStagesArchiveAndSidecar' `
                -Failure "архів і sidecar мають потрапити в staging компонента, а застарілий .filepart — зникнути; помилка='$($fetchOk.Message)' виклики=$(@($fetchOk.Calls) -join ' | ')"

            $fetchTruncated = & $invokeFetch 'truncated' 'Truncated' 'lab_20260808_154300.mdz'
            Test-BRAVOCondition -Condition (
                $null -eq $fetchTruncated.Staged -and $fetchTruncated.Message.Contains('63 байт') -and $fetchTruncated.Message.Contains('64 байт')
            ) -Name 'DataRestore/SftpArchiveFetchRejectsTruncatedArchive' `
                -Failure "архів, коротший за ArchiveSize у manifest-і, має бути відхилений, навіть якщо WinSCP повідомив успіх; помилка='$($fetchTruncated.Message)'"

            $fetchProblems = @(foreach ($fetchMode in @('SessionFailed', 'FileRefused', 'SidecarMissing')) {
                    $fetchFailed = & $invokeFetch $fetchMode $fetchMode 'lab_20260808_154300.mdz'
                    if ($null -ne $fetchFailed.Staged -or $fetchFailed.Message -eq '') { $fetchMode }
                })
            Test-BRAVOCondition -Condition ($fetchProblems.Count -eq 0) `
                -Name 'DataRestore/SftpArchiveFetchFailsClosedOnTransferProblems' `
                -Failure "відмова сеансу, відмова окремого файлу й відсутній sidecar мають зупиняти відновлення; пропущено: $($fetchProblems -join ', ')"

            $fetchTraversal = & $invokeFetch 'traversal' 'Ok' '../../outside/evil.mdz'
            $fetchNotArchive = & $invokeFetch 'notarchive' 'Ok' 'evil.exe'
            Test-BRAVOCondition -Condition (
                $null -ne $fetchTraversal.Staged -and
                [string]$fetchTraversal.Staged['MODEL'].ArchivePath -eq (Join-Path $fetchTraversal.ModelStaging 'evil.mdz') -and
                $null -eq $fetchNotArchive.Staged -and $fetchNotArchive.Message -ne '' -and @($fetchNotArchive.Calls).Count -eq 0
            ) -Name 'DataRestore/SftpArchiveFetchUsesOnlySafeBasenameFromManifest' `
                -Failure "шлях origin-сервера з manifest-а має зводитися до basename у staging, а не-.mdz — відхилятися ДО передачі; traversal='$($fetchTraversal.Message)' notArchive='$($fetchNotArchive.Message)'"
        } finally {
            if (Test-Path -LiteralPath $fetchRoot) { Remove-Item -LiteralPath $fetchRoot -Recurse -Force -ErrorAction SilentlyContinue }
        }
    }

    # --- 6.7. Second restore safety review (PR #40): SFTP batch identity +
    # fail-closed on partial download failure. Той самий ізольований
    # $sftpFetchModule (реальна Invoke-BRAVODataRestoreSftpManifestFetch),
    # доповнений сценаріями: (a) filename generationId != JSON generationId,
    # (b) найновіший manifest у батчі FAILED завантаження. -----------------
    $sftpFetchTestRoot2 = Join-Path ([IO.Path]::GetTempPath()) ("BRAVO_DATA_RESTORE_SFTP_FETCH2_SELF_TEST_{0}" -f [guid]::NewGuid().ToString('N'))
    try {
        [void][IO.Directory]::CreateDirectory($sftpFetchTestRoot2)

        # #6: explicit RequestedGenerationId, filename matches, JSON content
        # generationId is a DIFFERENT (but validly-formatted) generation ->
        # REJECT (не accepted лише тому, що формат валідний).
        $stagingDir6 = Join-Path $sftpFetchTestRoot2 'case6'
        $names6 = @('BRAVO_BACKUP_20260815_120000.json')
        $content6 = @{ 'BRAVO_BACKUP_20260815_120000.json' = (New-BRAVOSelfTestSftpManifestFixture '20260814_230004' 'COMPLETE') }
        $threw6 = $false
        try {
            [void](& $sftpFetchModule {
                param($dir, $names, $content)
                $script:sftpDirectories = @{ Manifest = '/remote/manifests' }
                $script:BRAVOSelfTestSftpListingNames = $names
                $script:BRAVOSelfTestSftpManifestContent = $content
                Invoke-BRAVODataRestoreSftpManifestFetch -StagingManifestDirectory $dir -RequestedGenerationId '20260815_120000'
            } $stagingDir6 $names6 $content6)
        } catch { $threw6 = $true }

        # #7: automatic selection (no RequestedGenerationId) — newest manifest
        # has mismatched filename/JSON identity, older one is genuinely
        # COMPLETE and consistent -> fail-closed skip of the suspicious one,
        # older valid one selected (not silently trusting the mismatched JSON).
        $stagingDir7 = Join-Path $sftpFetchTestRoot2 'case7'
        $names7 = @('BRAVO_BACKUP_20260815_120000.json', 'BRAVO_BACKUP_20260814_090000.json')
        $content7 = @{
            'BRAVO_BACKUP_20260815_120000.json' = (New-BRAVOSelfTestSftpManifestFixture '20260814_230004' 'COMPLETE')
            'BRAVO_BACKUP_20260814_090000.json' = (New-BRAVOSelfTestSftpManifestFixture '20260814_090000' 'COMPLETE')
        }
        $result7 = & $sftpFetchModule {
            param($dir, $names, $content)
            $script:sftpDirectories = @{ Manifest = '/remote/manifests' }
            $script:BRAVOSelfTestSftpListingNames = $names
            $script:BRAVOSelfTestSftpManifestContent = $content
            Invoke-BRAVODataRestoreSftpManifestFetch -StagingManifestDirectory $dir -RequestedGenerationId $null
        } $stagingDir7 $names7 $content7

        Test-BRAVOCondition `
            -Condition ($threw6) `
            -Name "DataRestore/SftpManifestRejectsFilenameJsonIdentityMismatchExplicit" `
            -Failure "явний -RequestedGenerationId має відхилятись, якщо ім'я файлу manifest-а і generationId усередині JSON не збігаються, навіть якщо обидва мають валідний формат"
        Test-BRAVOCondition `
            -Condition ([string]$result7.Manifest.generationId -eq '20260814_090000') `
            -Name "DataRestore/SftpManifestAutomaticSelectionSkipsIdentityMismatch" `
            -Failure "автоматичний вибір (без explicit GenerationId) має пропускати manifest із розбіжністю ім'я/JSON generationId fail-closed і обирати наступний дійсно узгоджений COMPLETE"

        # #294: fail-closed пропуск при автоматичному виборі правильний, але
        # мовчазним бути не може: результат SFTP-вибору повертає перелік
        # пропущених аномалій у тій самій формі, що й canonical
        # Get-BRAVORestoreGenerationManifest (SkippedManifests), щоб
        # викликач урахував їх у попередженнях, коді завершення і сповіщенні.
        # if-вираз розгортає одноелементний масив у скаляр (без .Count під
        # StrictMode), тому присвоєння всередині гілки.
        $skipped7 = $null
        if (@($result7.PSObject.Properties.Match('SkippedManifests')).Count -gt 0) { $skipped7 = @($result7.SkippedManifests) }
        Test-BRAVOCondition `
            -Condition (
                $null -ne $skipped7 -and
                $skipped7.Count -eq 1 -and
                ([string]$skipped7[0].ManifestPath).EndsWith('BRAVO_BACKUP_20260815_120000.json') -and
                ([string]$skipped7[0].Reason).Contains('identity mismatch')
            ) `
            -Name "DataRestore/SftpManifestAutomaticSelectionReportsSkippedIdentityMismatch" `
            -Failure "#294: SFTP-вибір має повернути SkippedManifests з одним записом про identity mismatch найновішого manifest-а; факт: $(if ($null -eq $skipped7) { 'властивості SkippedManifests немає' } else { ($skipped7 | ForEach-Object { $_.Reason }) -join '; ' })"

        $stagingDir7b = Join-Path $sftpFetchTestRoot2 'case7b'
        $names7b = @('BRAVO_BACKUP_20260815_120000.json', 'BRAVO_BACKUP_20260814_090000.json')
        $content7b = @{
            'BRAVO_BACKUP_20260815_120000.json' = '{"generationId": "20260815_120000", "status": "COMP'
            'BRAVO_BACKUP_20260814_090000.json' = (New-BRAVOSelfTestSftpManifestFixture '20260814_090000' 'COMPLETE')
        }
        $result7b = & $sftpFetchModule {
            param($dir, $names, $content)
            $script:sftpDirectories = @{ Manifest = '/remote/manifests' }
            $script:BRAVOSelfTestSftpListingNames = $names
            $script:BRAVOSelfTestSftpManifestContent = $content
            Invoke-BRAVODataRestoreSftpManifestFetch -StagingManifestDirectory $dir -RequestedGenerationId $null
        } $stagingDir7b $names7b $content7b
        $skipped7b = $null
        if (@($result7b.PSObject.Properties.Match('SkippedManifests')).Count -gt 0) { $skipped7b = @($result7b.SkippedManifests) }
        Test-BRAVOCondition `
            -Condition (
                [string]$result7b.Manifest.generationId -eq '20260814_090000' -and
                $null -ne $skipped7b -and
                $skipped7b.Count -eq 1 -and
                ([string]$skipped7b[0].ManifestPath).EndsWith('BRAVO_BACKUP_20260815_120000.json') -and
                ([string]$skipped7b[0].Reason).Contains('не прочитано')
            ) `
            -Name "DataRestore/SftpManifestAutomaticSelectionReportsSkippedCorruptManifest" `
            -Failure "#294: обрізаний найновіший SFTP-manifest пропускається, обирається старіший COMPLETE, а пропуск повертається в SkippedManifests; факт: generation=$($result7b.Manifest.generationId), skipped=$(if ($null -eq $skipped7b) { 'властивості немає' } else { ($skipped7b | ForEach-Object { $_.Reason }) -join '; ' })"

        # #8: newest manifest download FAILS in WinSCP per-download XML
        # (Success=true overall, per-file result failed) while an OLDER
        # manifest in the SAME batch downloads fine and is COMPLETE ->
        # MUST throw (fail closed), must NOT silently select the older one.
        $stagingDir8 = Join-Path $sftpFetchTestRoot2 'case8'
        $names8 = @('BRAVO_BACKUP_20260815_120000.json', 'BRAVO_BACKUP_20260814_090000.json')
        $content8 = @{
            # newest deliberately NOT materialized locally (simulates failed download)
            'BRAVO_BACKUP_20260814_090000.json' = (New-BRAVOSelfTestSftpManifestFixture '20260814_090000' 'COMPLETE')
        }
        $threw8 = $false
        $errorMessage8 = $null
        try {
            [void](& $sftpFetchModule {
                param($dir, $names, $content)
                $script:sftpDirectories = @{ Manifest = '/remote/manifests' }
                $script:BRAVOSelfTestSftpListingNames = $names
                $script:BRAVOSelfTestSftpManifestContent = $content
                Invoke-BRAVODataRestoreSftpManifestFetch -StagingManifestDirectory $dir -RequestedGenerationId $null
            } $stagingDir8 $names8 $content8)
        } catch {
            $threw8 = $true
            $errorMessage8 = [string]$_.Exception.Message
        }
        Test-BRAVOCondition `
            -Condition ($threw8 -and -not [string]::IsNullOrWhiteSpace($errorMessage8)) `
            -Name "DataRestore/SftpManifestBatchFailsClosedOnPartialDownloadFailure" `
            -Failure "коли завантаження НАЙНОВІШОГО manifest-а в батчі не підтверджено XML-журналом WinSCP (навіть якщо старіший у тому ж батчі завантажився й є COMPLETE), функція має ЗАВЕРШИТИСЬ ПОМИЛКОЮ — не тихо понижуватись до старішої generation через transient мережеву відмову"
    } finally {
        if (Test-Path -LiteralPath $sftpFetchTestRoot2) {
            Remove-Item -LiteralPath $sftpFetchTestRoot2 -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    # --- 6.8. Second restore safety review (PR #40): Local manifest identity
    # (canonical Get-BRAVORestoreGenerationManifest, BRAVO.ArchiveHelpers —
    # спільний з BRAVO_RESTORE_TEST.ps1, тому виправлення тут закриває обидва
    # споживачі одразу). Реальний Import-Module, реальні файли на диску. ----
    Remove-Module -Name 'BRAVO.ArchiveHelpers' -Force -ErrorAction SilentlyContinue
    Import-Module -Name (Join-Path $root "modules\BRAVO.ArchiveHelpers\BRAVO.ArchiveHelpers.psd1") -Force -ErrorAction Stop

    function New-BRAVOSelfTestLocalManifestFixture {
        param([string]$ManifestsRoot, [string]$FileNameGenerationId, [string]$JsonGenerationId, [string]$Status)
        $manifestPath = Join-Path $ManifestsRoot ("BRAVO_BACKUP_{0}.json" -f $FileNameGenerationId)
        $manifestBody = @{ generationId = $JsonGenerationId; status = $Status } | ConvertTo-Json -Compress
        [IO.File]::WriteAllText($manifestPath, $manifestBody)
    }

    $localIdentityTestRoot = Join-Path ([IO.Path]::GetTempPath()) ("BRAVO_DATA_RESTORE_LOCAL_IDENTITY_SELF_TEST_{0}" -f [guid]::NewGuid().ToString('N'))
    try {
        # Case A: requested=X, filename=X, JSON=X -> PASS.
        $caseARoot = Join-Path $localIdentityTestRoot 'caseA'
        $caseAManifests = Join-Path $caseARoot 'MANIFESTS'
        [void][IO.Directory]::CreateDirectory($caseAManifests)
        New-BRAVOSelfTestLocalManifestFixture -ManifestsRoot $caseAManifests -FileNameGenerationId '20260814_100000' -JsonGenerationId '20260814_100000' -Status 'COMPLETE'
        $selectedA = Get-BRAVORestoreGenerationManifest -BackupRoot $caseARoot -RequestedGenerationId '20260814_100000'

        # Case B: requested=X, filename=X, JSON=Y (mismatch) -> REJECT.
        $caseBRoot = Join-Path $localIdentityTestRoot 'caseB'
        $caseBManifests = Join-Path $caseBRoot 'MANIFESTS'
        [void][IO.Directory]::CreateDirectory($caseBManifests)
        New-BRAVOSelfTestLocalManifestFixture -ManifestsRoot $caseBManifests -FileNameGenerationId '20260814_100000' -JsonGenerationId '20260813_090000' -Status 'COMPLETE'
        $threwB = $false
        try { [void](Get-BRAVORestoreGenerationManifest -BackupRoot $caseBRoot -RequestedGenerationId '20260814_100000') } catch { $threwB = $true }

        # Case C: automatic selection — newest filename=X/JSON=Y mismatched,
        # older filename=Z/JSON=Z consistent -> older selected, fail-closed
        # skip of the mismatched newest (никогда не обираємо lишень за JSON).
        $caseCRoot = Join-Path $localIdentityTestRoot 'caseC'
        $caseCManifests = Join-Path $caseCRoot 'MANIFESTS'
        [void][IO.Directory]::CreateDirectory($caseCManifests)
        New-BRAVOSelfTestLocalManifestFixture -ManifestsRoot $caseCManifests -FileNameGenerationId '20260815_100000' -JsonGenerationId '20260814_010000' -Status 'COMPLETE'
        New-BRAVOSelfTestLocalManifestFixture -ManifestsRoot $caseCManifests -FileNameGenerationId '20260814_090000' -JsonGenerationId '20260814_090000' -Status 'COMPLETE'
        $selectedC = Get-BRAVORestoreGenerationManifest -BackupRoot $caseCRoot

        # Case D: malformed JSON generationId (не проходить canonical формат) -> REJECT.
        $caseDRoot = Join-Path $localIdentityTestRoot 'caseD'
        $caseDManifests = Join-Path $caseDRoot 'MANIFESTS'
        [void][IO.Directory]::CreateDirectory($caseDManifests)
        New-BRAVOSelfTestLocalManifestFixture -ManifestsRoot $caseDManifests -FileNameGenerationId '20260814_100000' -JsonGenerationId 'not-a-generation-id' -Status 'COMPLETE'
        $threwD = $false
        try { [void](Get-BRAVORestoreGenerationManifest -BackupRoot $caseDRoot -RequestedGenerationId '20260814_100000') } catch { $threwD = $true }

        # Case E: автоматичний вибір — НАЙНОВІШИЙ manifest нечитабельний
        # (пошкоджений JSON), старіший валідний -> старіший обирається,
        # але аномалія НЕ мовчазна: повертається у SkippedManifests
        # (P2-дефект «мовчазний пропуск нечитабельного manifest»).
        $caseERoot = Join-Path $localIdentityTestRoot 'caseE'
        $caseEManifests = Join-Path $caseERoot 'MANIFESTS'
        [void][IO.Directory]::CreateDirectory($caseEManifests)
        [IO.File]::WriteAllText((Join-Path $caseEManifests 'BRAVO_BACKUP_20260816_100000.json'), '{ це не валідний JSON !!')
        New-BRAVOSelfTestLocalManifestFixture -ManifestsRoot $caseEManifests -FileNameGenerationId '20260814_090000' -JsonGenerationId '20260814_090000' -Status 'COMPLETE'
        $selectedE = Get-BRAVORestoreGenerationManifest -BackupRoot $caseERoot

        # Case F: той самий пошкоджений manifest, але з явним
        # -RequestedGenerationId -> як і раніше, THROW (поведінка explicit
        # запиту не змінилась).
        $threwF = $false
        try { [void](Get-BRAVORestoreGenerationManifest -BackupRoot $caseERoot -RequestedGenerationId '20260816_100000') } catch { $threwF = $true }

        Test-BRAVOCondition `
            -Condition (
                [string]$selectedE.Manifest.generationId -eq '20260814_090000' -and
                @($selectedE.SkippedManifests).Count -eq 1 -and
                ([string]@($selectedE.SkippedManifests)[0].Reason).Contains('не прочитано') -and
                @($selectedC.SkippedManifests).Count -eq 1 -and
                ([string]@($selectedC.SkippedManifests)[0].Reason).Contains('identity mismatch') -and
                @($selectedA.SkippedManifests).Count -eq 0 -and
                $threwF
            ) `
            -Name "DataRestore/AutoSelectReportsSkippedManifestAnomalies" `
            -Failure "fail-closed пропуск manifest-ів під час АВТОМАТИЧНОГО вибору generation не має бути мовчазним: (E) нечитабельний найновіший manifest -> старіший обраний, аномалія 'не прочитано' у SkippedManifests; (C) identity mismatch звітується; (A) чистий вибір -> SkippedManifests порожній; (F) explicit -RequestedGenerationId на пошкодженому manifest далі кидає помилку"

        Test-BRAVOCondition `
            -Condition (
                [string]$selectedA.Manifest.generationId -eq '20260814_100000' -and
                $threwB -and
                [string]$selectedC.Manifest.generationId -eq '20260814_090000' -and
                $threwD
            ) `
            -Name "DataRestore/LocalManifestIdentityMustMatchFilenameAndRequested" `
            -Failure "Get-BRAVORestoreGenerationManifest (BRAVO.ArchiveHelpers, canonical для Local і SFTP) має вимагати ТОЧНОГО збігу filename-generationId і JSON generationId: (A) requested=filename=JSON проходить; (B) requested=filename != JSON відхиляється; (C) автоматичний вибір пропускає невідповідний найновіший і бере наступний узгоджений; (D) невалідний формат JSON generationId відхиляється"
    } finally {
        Remove-Module -Name 'BRAVO.ArchiveHelpers' -Force -ErrorAction SilentlyContinue
        if (Test-Path -LiteralPath $localIdentityTestRoot) {
            Remove-Item -LiteralPath $localIdentityTestRoot -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    # --- 6.9. Second restore safety review (PR #40): ACL copy failure must
    # roll back the component (not continue extraction with only inherited
    # permissions). Structural: throw replaces silent WARNING+continue, and
    # flows into the SAME catch that already performs Undo-BRAVODataRestoreMoveAside
    # / cross-component rollback — no new ACL-only rollback path. ----------
    Test-BRAVOCondition `
        -Condition (
            $dataRestoreRuntimeTextForTests.Contains('throw "перенесення ACL на $($planComponent.TargetDirectory) не вдалося: $($_.Exception.Message)"') -and
            -not $dataRestoreRuntimeTextForTests.Contains('Не вдалося перенести ACL на $($planComponent.TargetDirectory)')
        ) `
        -Name "DataRestore/AclCopyFailureIsComponentFailureNotWarning" `
        -Failure "провал Copy-BRAVODataRestoreDirectoryAcl для InPlace має кидати виняток (component failure), а не зводитись до WARNING із продовженням extraction у каталог лише з успадкованими правами"
    $aclThrowIndex = $dataRestoreRuntimeTextForTests.IndexOf('throw "перенесення ACL на $($planComponent.TargetDirectory) не вдалося')
    $extractionCallIndexForAcl = $dataRestoreRuntimeTextForTests.IndexOf('Invoke-BRAVOSevenZipExtraction `')
    $catchBlockIndexForAcl = $dataRestoreRuntimeTextForTests.IndexOf('$currentComponentStatus = ''FAILED''')
    Test-BRAVOCondition `
        -Condition (
            $aclThrowIndex -gt 0 -and
            $extractionCallIndexForAcl -gt $aclThrowIndex -and
            $catchBlockIndexForAcl -gt 0 -and
            $catchBlockIndexForAcl -gt $aclThrowIndex
        ) `
        -Name "DataRestore/AclCopyFailureOccursBeforeExtractionAndReusesExistingCatch" `
        -Failure "ACL copy має відбуватись ДО Invoke-BRAVOSevenZipExtraction, а throw при її провалі має потрапляти в ТОЙ САМИЙ catch, що вже виконує rollback (без окремого ACL-only rollback шляху)"

    # --- 6.10. Second restore safety review (PR #40): write-probe не має
    # створюватись усередині InPlace live-каталогу — лише в батьківському. --
    $probeTestRoot = Join-Path ([IO.Path]::GetTempPath()) ("BRAVO_DATA_RESTORE_PROBE_SELF_TEST_{0}" -f [guid]::NewGuid().ToString('N'))
    try {
        $probeLiveParent = Join-Path $probeTestRoot 'LIVE_PARENT'
        $probeLiveDirectory = Join-Path $probeLiveParent 'MODEL'
        [void][IO.Directory]::CreateDirectory($probeLiveDirectory)
        [IO.File]::WriteAllText((Join-Path $probeLiveDirectory 'production.txt'), 'live-data')

        # Без ProbeDirectory (старий контракт / OutOfPlace) — тест лише
        # підтверджує, що явний ProbeDirectory ПЕРЕВАЖАЄ TargetDirectory.
        $probeResultWithDirective = & $dataRestoreModule {
            param($liveDir, $parentDir)
            Test-BRAVODataRestoreFreeSpace `
                -Requirements @([pscustomobject]@{ TargetDirectory = $liveDir; RequiredBytes = [long]1024; ProbeDirectory = $parentDir }) `
                -MinimumFreeGigabytes 0.001
        } $probeLiveDirectory $probeLiveParent

        $liveTreeEntriesAfterProbe = @(Get-ChildItem -LiteralPath $probeLiveDirectory -Force)
        $probeArtifactsLeftInParent = @(Get-ChildItem -LiteralPath $probeLiveParent -Filter 'BRAVO_DATA_RESTORE_PROBE_*.tmp' -File -ErrorAction SilentlyContinue)

        Test-BRAVOCondition `
            -Condition (
                $probeResultWithDirective.Success -and
                $liveTreeEntriesAfterProbe.Count -eq 1 -and
                $liveTreeEntriesAfterProbe[0].Name -eq 'production.txt' -and
                $probeArtifactsLeftInParent.Count -eq 0
            ) `
            -Name "DataRestore/FreeSpaceProbeHonorsExplicitProbeDirectoryOutsideLiveTree" `
            -Failure "коли Requirements містить ProbeDirectory, Test-BRAVODataRestoreFreeSpace має писати write-probe ТУДИ (і гарантовано прибирати його), а НЕ всередину live TargetDirectory — live-дерево має лишитись незмінним (лише production.txt)"

        Test-BRAVOCondition `
            -Condition (
                $dataRestoreRuntimeTextForTests.Contains('$requirementProbeDirectory = Split-Path -Path ([string]$planComponent.TargetDirectory) -Parent') -and
                $dataRestoreRuntimeTextForTests.Contains('if ($Mode -eq ''InPlace'') {') -and
                $dataRestoreRuntimeTextForTests.Contains('ProbeDirectory = $requirementProbeDirectory')
            ) `
            -Name "DataRestore/InPlacePreflightPassesParentAsProbeDirectory" `
            -Failure "виклик Test-BRAVODataRestoreFreeSpace для InPlace має передавати ProbeDirectory = батьківський каталог live-джерела, а не (мовчазний дефолт) сам TargetDirectory"
    } finally {
        if (Test-Path -LiteralPath $probeTestRoot) {
            Remove-Item -LiteralPath $probeTestRoot -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
    } catch { Register-BRAVOSelfTestSectionFault -ErrorRecord $_ } finally { Complete-BRAVOSelfTestSection -Name 'DataRestore/CurrentComponentRollbackFailurePreservesPrerestoreCopy' } }
    if (Enter-BRAVOSelfTestSection -Name 'DataRestore/SftpStagingFreeSpaceRequirementDeclaresProbeDirectory' -DependsOn 'Root/Version', 'DataRestore/CurrentComponentRollbackFailurePreservesPrerestoreCopy') { try {

    # --- 6.10.1. B4 acceptance defect (9257157/PHASE 3): SFTP staging
    # free-space requirement (stagingRequirements) МАЄ оголошувати
    # ProbeDirectory на кожному requirement-об'єкті. Set-StrictMode
    # успадковується від конфігураційного завантажувача (див. коментар на
    # початку Runtime.ps1) — звернення до НЕОГОЛОШЕНОЇ властивості
    # pscustomobject під StrictMode кидає PropertyNotFoundException, а не
    # мовчазно повертає $null. До фіксу stagingRequirements будувався БЕЗ
    # ProbeDirectory -> Test-BRAVODataRestoreFreeSpace падав на першому ж
    # requirement -> НЕОЧІКУВАНА ПОМИЛКА -> exit 90 ще ДО завантаження
    # staging-даних (кожен -Source SFTP restore). Тест відтворює саме цей
    # механізм на РЕАЛЬНІЙ Test-BRAVODataRestoreFreeSpace під явним
    # Set-StrictMode: без ProbeDirectory — кидає; з ProbeDirectory (навіть
    # $null, як фактично будує стейджинг-код) — проходить.
    $stagingProbeTestRoot = Join-Path ([IO.Path]::GetTempPath()) ("BRAVO_DATA_RESTORE_STAGING_PROBE_SELF_TEST_{0}" -f [guid]::NewGuid().ToString('N'))
    try {
        [void][IO.Directory]::CreateDirectory($stagingProbeTestRoot)

        $stagingProbeMissingThrew = & $dataRestoreModule {
            param($dir)
            Set-StrictMode -Version Latest
            try {
                # Той самий "голий" літерал, який мав stagingRequirements ДО
                # фіксу — без властивості ProbeDirectory.
                $requirement = [pscustomobject]@{ TargetDirectory = $dir; RequiredBytes = [long]1024 }
                Test-BRAVODataRestoreFreeSpace -Requirements @($requirement) -MinimumFreeGigabytes 0.001 | Out-Null
                return $false
            } catch [System.Management.Automation.PropertyNotFoundException] {
                return $true
            }
        } $stagingProbeTestRoot

        $stagingProbeDeclaredResult = & $dataRestoreModule {
            param($dir)
            Set-StrictMode -Version Latest
            # Та сама форма, яку зараз (після фіксу) реально будує SFTP
            # staging-preflight: ProbeDirectory явно оголошено як $null
            # (staging-каталог — не live production-джерело, walk-up до
            # найближчого наявного батьківського каталогу лишається у силі).
            $requirement = [pscustomobject]@{ TargetDirectory = $dir; RequiredBytes = [long]1024; ProbeDirectory = $null }
            Test-BRAVODataRestoreFreeSpace -Requirements @($requirement) -MinimumFreeGigabytes 0.001
        } $stagingProbeTestRoot

        Test-BRAVOCondition `
            -Condition (
                $stagingProbeMissingThrew -and
                $stagingProbeDeclaredResult.Success -and
                $dataRestoreRuntimeTextForTests.Contains('$stagingRequirements += [pscustomobject]@{') -and
                $dataRestoreRuntimeTextForTests.Contains('ProbeDirectory = $null')
            ) `
            -Name "DataRestore/SftpStagingFreeSpaceRequirementDeclaresProbeDirectory" `
            -Failure "SFTP staging free-space requirement (stagingRequirements) МАЄ оголошувати ProbeDirectory (навіть `$null) на кожному об'єкті — під успадкованим Set-StrictMode звернення до неоголошеної властивості кидає PropertyNotFoundException -> InternalError exit 90 ще ДО завантаження staging-даних (regression B4, 9257157 PHASE 3 acceptance)"
    } finally {
        if (Test-Path -LiteralPath $stagingProbeTestRoot) {
            Remove-Item -LiteralPath $stagingProbeTestRoot -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    # --- 6.11. Second restore safety review (PR #40): WinSCP-скрипт
    # DataRestore тепер створюється через canonical New-BRAVOWinSCPTemporaryScriptPath
    # (protected DACL з моменту створення), а прибирається через
    # Remove-BRAVOWinSCPSensitiveTemporaryScript — не raw WriteAllLines/Remove-Item. --
    Test-BRAVOCondition `
        -Condition (
            $dataRestoreRuntimeTextForTests.Contains('$temporaryScriptPath = New-BRAVOWinSCPTemporaryScriptPath') -and
            $dataRestoreRuntimeTextForTests.Contains('Remove-BRAVOWinSCPSensitiveTemporaryScript -Path $temporaryScriptPath') -and
            -not $dataRestoreRuntimeTextForTests.Contains('$temporaryScriptPath = Join-Path $temporaryRoot "$temporaryName.txt"')
        ) `
        -Name "DataRestore/WinSCPScriptUsesProtectedCanonicalCreation" `
        -Failure "Invoke-BRAVODataRestoreWinSCPScript має створювати командний файл (містить SFTP URL з обліковими даними) через canonical New-BRAVOWinSCPTemporaryScriptPath (BRAVO.ArchiveRuntime, той самий helper, що Archive) — не через звичайний Join-Path+WriteAllLines у потенційно широкодоступному temp-каталозі"
    Test-BRAVOCondition `
        -Condition (
            $archiveRuntimeModuleText.Contains('function New-BRAVOWinSCPTemporaryScriptPath') -and
            $archiveRuntimeModuleText.Contains('function Remove-BRAVOWinSCPSensitiveTemporaryScript') -and
            $archiveRuntimeModuleText.Contains('function Clear-BRAVOStaleWinSCPSensitiveTemporaryScripts') -and
            -not $archiveScriptText.Contains('function New-BRAVOWinSCPTemporaryScriptPath')
        ) `
        -Name "DataRestore/ProtectedWinSCPScriptCreationIsCanonicalSharedOwner" `
        -Failure "protected WinSCP script creation має мати ОДНУ canonical реалізацію в BRAVO.ArchiveRuntime (спільній для Archive і DataRestore), а не окрему копію в Archive.Runtime.ps1"

    $dataRestoreImportsArchiveRuntime = $dataRestoreRuntimeTextForTests -match "'BRAVO\.ArchiveRuntime'"
    Test-BRAVOCondition `
        -Condition ([bool]$dataRestoreImportsArchiveRuntime) `
        -Name "DataRestore/ImportsArchiveRuntimeForSharedWinSCPScriptHelper" `
        -Failure "BRAVO.DataRestore.Runtime.ps1 має імпортувати BRAVO.ArchiveRuntime, щоб мати доступ до canonical New-BRAVOWinSCPTemporaryScriptPath/Remove-BRAVOWinSCPSensitiveTemporaryScript"

    # --- 6.12. Second restore safety review (PR #40): служби мають
    # лишатись зупиненими, якщо rollback (поточного компонента або раніше
    # завершених) не гарантовано довершився. Structural: явний прапорець
    # виставляється у ROZNI відповідних точках і гейтить фінальний finally. --
    Test-BRAVOCondition `
        -Condition (
            $dataRestoreRuntimeTextForTests.Contains('$script:dataRestoreRollbackIncomplete = $false') -and
            $dataRestoreRuntimeTextForTests.Contains('if ($script:dataRestoreRollbackIncomplete) {') -and
            $dataRestoreRuntimeTextForTests.Contains('} elseif ($script:dataRestoreServicesStopped -and $null -ne $script:dataRestoreServiceSnapshot) {')
        ) `
        -Name "DataRestore/RollbackIncompleteFlagGatesServiceRestoration" `
        -Failure "фінальний finally має пропускати Restore-BRAVODataRestoreServices, коли `$script:dataRestoreRollbackIncomplete=true (elseif, не окрема безумовна гілка) — інакше служби можуть піднятись поверх невизначеного стану filesystem"
    $rollbackIncompleteSetCount = @([regex]::Matches($dataRestoreRuntimeTextForTests, '\$script:dataRestoreRollbackIncomplete = \$true')).Count
    Test-BRAVOCondition `
        -Condition ($rollbackIncompleteSetCount -eq 2) `
        -Name "DataRestore/RollbackIncompleteFlagSetOnBothCurrentAndCrossRollbackFailure" `
        -Failure "`$script:dataRestoreRollbackIncomplete має виставлятись РІВНО у двох місцях: провал rollback поточного компонента і провал крос-компонентного rollback"

    # --- 6.13. Second restore safety review (PR #40): -ListGenerations не
    # має вимагати 7za.exe (лише WinSCP для SFTP-лістингу, якщо взагалі). ---
    Test-BRAVOCondition `
        -Condition (
            $dataRestoreRuntimeTextForTests.Contains('$requiredTools = @()') -and
            $dataRestoreRuntimeTextForTests.Contains('if (-not $ListGenerations) { $requiredTools += ''7za.exe'' }') -and
            $dataRestoreRuntimeTextForTests.Contains("if (`$Source -eq 'SFTP') { `$requiredTools += 'WinSCP.com' }")
        ) `
        -Name "DataRestore/ListGenerationsDoesNotRequireSevenZip" `
        -Failure "required tools мають похідати з фактичної операції: -ListGenerations (Local або SFTP) ніколи не має вимагати 7za.exe; лише реальне відновлення (не -ListGenerations) додає 7za.exe, а SFTP окремо додає WinSCP.com"

    # --- 6.13b. HOST-11 acceptance defect (5.1.0-rc.2, exit 90): для
    # -ListGenerations -Source Local $requiredTools legitimately обчислюється
    # як порожній масив (див. 6.13 вище), але Test-BRAVODataRestoreToolIntegrity
    # мала [Parameter(Mandatory=$true)][string[]]$ToolNames БЕЗ
    # AllowEmptyCollection() — PowerShell 5.1 відхиляє порожній масив, поданий
    # у mandatory-параметр, як "значення не надано", що падало з
    # ParameterBindingException ще ДО Enter-BRAVODataRestoreOperationLock
    # (canonical InternalError, exit 90). Той самий контракт
    # [Parameter(Mandatory = $true)][AllowEmptyCollection()][string[]] вже
    # використовується у цьому файлі для ManifestNames/CompletedComponents/
    # Failures — тепер ToolNames узгоджений з ними. ---------------------------
    Test-BRAVOCondition `
        -Condition (
            $dataRestoreRuntimeTextForTests.Contains('function Test-BRAVODataRestoreToolIntegrity {') -and
            $dataRestoreRuntimeTextForTests.Contains('param([Parameter(Mandatory = $true)][AllowEmptyCollection()][string[]]$ToolNames)')
        ) `
        -Name "DataRestore/ToolIntegrityAllowsEmptyToolSet" `
        -Failure 'Test-BRAVODataRestoreToolIntegrity -ToolNames $ToolNames мусить мати [AllowEmptyCollection()] — для -ListGenerations -Source Local $requiredTools=@() є легітимним, задокументованим (не помилковим) входом; без цього атрибута PowerShell 5.1 відхиляє порожній масив у mandatory string[]-параметрі й canonical B1 (-ListGenerations) завершується exit 90 ще до захоплення operation lock'

    # --- 6.14. Third restore safety review (PR #40): SFTP ls-лістинг має
    # бути fail-closed (Success=true журналу WinSCP не гарантує, що сама
    # ls-операція успішна — той самий контракт, що вже перевіряється для
    # download). ------------------------------------------------------------
    function New-BRAVOSelfTestWinSCPListingXml {
        param([bool]$Success, [string[]]$FileNames)
        $namespaceUri = 'http://winscp.net/schema/session/1.0'
        $xmlDocument = New-Object System.Xml.XmlDocument
        $sessionNode = $xmlDocument.CreateElement('session', $namespaceUri)
        [void]$xmlDocument.AppendChild($sessionNode)
        $lsNode = $xmlDocument.CreateElement('ls', $namespaceUri)
        $resultNode = $xmlDocument.CreateElement('result', $namespaceUri)
        [void]$resultNode.SetAttribute('success', $(if ($Success) { 'true' } else { 'false' }))
        [void]$lsNode.AppendChild($resultNode)
        $filesNode = $xmlDocument.CreateElement('files', $namespaceUri)
        foreach ($fileName in @($FileNames)) {
            $fileNode = $xmlDocument.CreateElement('file', $namespaceUri)
            $filenameNode = $xmlDocument.CreateElement('filename', $namespaceUri)
            [void]$filenameNode.SetAttribute('value', $fileName)
            [void]$fileNode.AppendChild($filenameNode)
            [void]$filesNode.AppendChild($fileNode)
        }
        [void]$lsNode.AppendChild($filesNode)
        [void]$sessionNode.AppendChild($lsNode)
        return $xmlDocument
    }
    $listingSucceededTrue = & $dataRestoreModule {
        param($xml) Test-BRAVODataRestoreWinSCPListingSucceeded -Xml $xml
    } (New-BRAVOSelfTestWinSCPListingXml -Success $true -FileNames @('BRAVO_BACKUP_20260815_120000.json'))
    $listingSucceededFalse = & $dataRestoreModule {
        param($xml) Test-BRAVODataRestoreWinSCPListingSucceeded -Xml $xml
    } (New-BRAVOSelfTestWinSCPListingXml -Success $false -FileNames @('BRAVO_BACKUP_20260814_090000.json'))
    $listingSucceededNoXml = & $dataRestoreModule {
        Test-BRAVODataRestoreWinSCPListingSucceeded -Xml $null
    }
    Test-BRAVOCondition `
        -Condition ($listingSucceededTrue -eq $true -and $listingSucceededFalse -eq $false -and $listingSucceededNoXml -eq $false) `
        -Name "DataRestore/WinSCPListingSuccessIsValidatedFailClosed" `
        -Failure "Test-BRAVODataRestoreWinSCPListingSucceeded має повертати true лише коли XML-журнал МІСТИТЬ ls-результат із success=true; відсутній Xml або result success=false мають fail-closed повертати false"

    Test-BRAVOCondition `
        -Condition (
            $dataRestoreRuntimeTextForTests.Contains('if (-not (Test-BRAVODataRestoreWinSCPListingSucceeded -Xml $listingSession.Xml)) {') -and
            ($dataRestoreRuntimeTextForTests.IndexOf('if (-not (Test-BRAVODataRestoreWinSCPListingSucceeded -Xml $listingSession.Xml)) {') -lt
                $dataRestoreRuntimeTextForTests.IndexOf('Get-BRAVODataRestoreWinSCPListingNames -Xml $listingSession.Xml |'))
        ) `
        -Name "DataRestore/SftpManifestFetchValidatesListingBeforeUsingNames" `
        -Failure "Invoke-BRAVODataRestoreSftpManifestFetch має перевіряти Test-BRAVODataRestoreWinSCPListingSucceeded ПЕРЕД використанням Get-BRAVODataRestoreWinSCPListingNames — інакше перерваний/частковий лістинг може мовчазно приховати найновіші manifest-и"

    # Наскрізний behavioral-тест: ls result success=false, файли в XML
    # ПРИСУТНІ (частковий лістинг) -> реальна Invoke-BRAVODataRestoreSftpManifestFetch
    # має fail-closed кинути виняток, а не мовчазно продовжити з неповним списком.
    $lsFailClosedTestRoot = Join-Path ([IO.Path]::GetTempPath()) ("BRAVO_DATA_RESTORE_LS_FAILCLOSED_SELF_TEST_{0}" -f [guid]::NewGuid().ToString('N'))
    try {
        [void][IO.Directory]::CreateDirectory($lsFailClosedTestRoot)
        $lsFailClosedThrew = $false
        try {
            [void](& $sftpFetchModule {
                param($dir)
                $script:sftpDirectories = @{ Manifest = '/remote/manifests' }
                $script:BRAVOSelfTestSftpListingSucceeded = $false
                $script:BRAVOSelfTestSftpListingNames = @('BRAVO_BACKUP_20260814_090000.json')
                $script:BRAVOSelfTestSftpManifestContent = @{}
                Invoke-BRAVODataRestoreSftpManifestFetch -StagingManifestDirectory $dir -RequestedGenerationId $null
            } $lsFailClosedTestRoot)
        } catch {
            $lsFailClosedThrew = $true
        }
        Test-BRAVOCondition `
            -Condition $lsFailClosedThrew `
            -Name "DataRestore/SftpManifestFetchThrowsOnUnsuccessfulListing" `
            -Failure "коли XML-журнал WinSCP позначає саму ls-операцію як неуспішну (result success=false), навіть якщо в журналі є частковий список файлів, Invoke-BRAVODataRestoreSftpManifestFetch має fail-closed кинути виняток, а не обирати generation з неповного переліку"
    } finally {
        if (Test-Path -LiteralPath $lsFailClosedTestRoot) {
            Remove-Item -LiteralPath $lsFailClosedTestRoot -Recurse -Force -ErrorAction SilentlyContinue
        }
        # $sftpFetchModule — той самий екземпляр модуля переперевикористовується
        # нижче; його script-scope стан (BRAVOSelfTestSftpListingSucceeded)
        # переживає між викликами `& $sftpFetchModule { ... }` — скинути явно,
        # щоб не протекти false у наступні тести цього модуля.
        [void](& $sftpFetchModule { $script:BRAVOSelfTestSftpListingSucceeded = $true })
    }

    # --- 6.15. Third restore safety review (PR #40): числове (не
    # лексикографічне) сортування collision-suffix при виборі SFTP backup-ів. --
    $sortKey9 = & $dataRestoreModule { Get-BRAVODataRestoreGenerationIdSortKey -GenerationId '20260815_120000_9' }
    $sortKey10 = & $dataRestoreModule { Get-BRAVODataRestoreGenerationIdSortKey -GenerationId '20260815_120000_10' }
    $sortKeyNoSuffix = & $dataRestoreModule { Get-BRAVODataRestoreGenerationIdSortKey -GenerationId '20260815_120000' }
    Test-BRAVOCondition `
        -Condition (
            $sortKey9.Timestamp -eq $sortKey10.Timestamp -and
            $sortKey9.Suffix -eq 9 -and $sortKey10.Suffix -eq 10 -and
            $sortKeyNoSuffix.Suffix -eq 0
        ) `
        -Name "DataRestore/GenerationIdSortKeyParsesTimestampAndNumericSuffix" `
        -Failure "Get-BRAVODataRestoreGenerationIdSortKey має розбирати timestamp окремо від suffix (числовий int, 0 за замовчуванням без suffix), а не порівнювати рядок"

    # --- 6.19c. Fourth restore safety review (PR #40): collision-suffix
    # ПОЗА Int32-діапазоном (недовірене SFTP-ім'я) не повинен валити ані
    # формат-валідацію, ані sort-key необробленим OverflowException. ------
    $genIdFormatSuffixMax = & $dataRestoreModule { Test-BRAVODataRestoreGenerationIdFormat -GenerationId '20260815_120000_2147483647' }
    $genIdFormatSuffixOverflow = & $dataRestoreModule { Test-BRAVODataRestoreGenerationIdFormat -GenerationId '20260815_120000_2147483648' }
    $genIdFormatSuffixHugeOverflow = & $dataRestoreModule { Test-BRAVODataRestoreGenerationIdFormat -GenerationId '20260815_120000_999999999999999999999' }
    $sortKeyOverflowThrew = $false
    $sortKeyOverflow = $null
    try {
        $sortKeyOverflow = & $dataRestoreModule { Get-BRAVODataRestoreGenerationIdSortKey -GenerationId '20260815_120000_2147483648' }
    } catch { $sortKeyOverflowThrew = $true }
    Test-BRAVOCondition `
        -Condition (
            $genIdFormatSuffixMax -eq $true -and
            $genIdFormatSuffixOverflow -eq $false -and
            $genIdFormatSuffixHugeOverflow -eq $false -and
            -not $sortKeyOverflowThrew -and $null -ne $sortKeyOverflow -and
            $sortKeyOverflow.Timestamp -eq [datetime]::MinValue -and $sortKeyOverflow.Suffix -eq 0
        ) `
        -Name "DataRestore/GenerationIdSuffixOverflowNeverThrows" `
        -Failure "Test-BRAVODataRestoreGenerationIdFormat має приймати suffix у межах Int32 (напр. 2147483647) і відхиляти будь-який суфікс поза цим діапазоном як недопустимий формат; Get-BRAVODataRestoreGenerationIdSortKey не повинен кидати OverflowException навіть при виклику напряму з недовіреним suffix — некоректний формат трактується як найстаріший ключ, а не crash"

    # --- 6.19d. Fourth restore safety review (PR #40): недовірений
    # component.ArchiveSize (SFTP manifest) — відсутнє/нульове/від'ємне/
    # нечислове значення відхиляється ДО участі в free-space preflight. ----
    $archiveSizeValidBytes = [long]0
    $archiveSizeValidOk = & $dataRestoreModule {
        param($value, [ref]$out)
        Test-BRAVODataRestoreArchiveSize -Value $value -ValidatedBytes $out
    } 123456789 ([ref]$archiveSizeValidBytes)
    $archiveSizeMissingBytes = [long]0
    $archiveSizeMissingOk = & $dataRestoreModule {
        param($value, [ref]$out)
        Test-BRAVODataRestoreArchiveSize -Value $value -ValidatedBytes $out
    } $null ([ref]$archiveSizeMissingBytes)
    $archiveSizeZeroBytes = [long]0
    $archiveSizeZeroOk = & $dataRestoreModule {
        param($value, [ref]$out)
        Test-BRAVODataRestoreArchiveSize -Value $value -ValidatedBytes $out
    } 0 ([ref]$archiveSizeZeroBytes)
    $archiveSizeNegativeBytes = [long]0
    $archiveSizeNegativeOk = & $dataRestoreModule {
        param($value, [ref]$out)
        Test-BRAVODataRestoreArchiveSize -Value $value -ValidatedBytes $out
    } (-1) ([ref]$archiveSizeNegativeBytes)
    $archiveSizeNonNumericBytes = [long]0
    $archiveSizeNonNumericOk = & $dataRestoreModule {
        param($value, [ref]$out)
        Test-BRAVODataRestoreArchiveSize -Value $value -ValidatedBytes $out
    } 'not-a-number' ([ref]$archiveSizeNonNumericBytes)
    Test-BRAVOCondition `
        -Condition (
            $archiveSizeValidOk -eq $true -and $archiveSizeValidBytes -eq 123456789 -and
            $archiveSizeMissingOk -eq $false -and $archiveSizeMissingBytes -eq 0 -and
            $archiveSizeZeroOk -eq $false -and $archiveSizeZeroBytes -eq 0 -and
            $archiveSizeNegativeOk -eq $false -and $archiveSizeNegativeBytes -eq 0 -and
            $archiveSizeNonNumericOk -eq $false -and $archiveSizeNonNumericBytes -eq 0
        ) `
        -Name "DataRestore/ArchiveSizeValidationRejectsUntrustedValues" `
        -Failure "Test-BRAVODataRestoreArchiveSize має приймати лише додатне ціле; відсутнє/нульове/від'ємне/нечислове значення component.ArchiveSize (недовірений SFTP manifest) має відхилятись ДО участі у free-space preflight"

    $unorderedManifestNames = @(
        'BRAVO_BACKUP_20260815_120000_9.json',
        'BRAVO_BACKUP_20260815_120000_10.json',
        'BRAVO_BACKUP_20260815_120000_11.json',
        'BRAVO_BACKUP_20260815_120000_8.json'
    )
    $orderedManifestNames = & $dataRestoreModule {
        param($names) Sort-BRAVODataRestoreManifestNamesByGenerationDescending -ManifestNames $names
    } $unorderedManifestNames
    Test-BRAVOCondition `
        -Condition (($orderedManifestNames -join ',') -eq (
            'BRAVO_BACKUP_20260815_120000_11.json,BRAVO_BACKUP_20260815_120000_10.json,BRAVO_BACKUP_20260815_120000_9.json,BRAVO_BACKUP_20260815_120000_8.json'
        )) `
        -Name "DataRestore/ManifestNamesSortNumericallyNotLexicographically" `
        -Failure "Sort-BRAVODataRestoreManifestNamesByGenerationDescending має впорядковувати _8/_9/_10/_11 ЧИСЛОВО (11,10,9,8), а не лексикографічним рядковим порядком, де '_9' помилково йде перед '_10'"

    # Наскрізний behavioral-тест через реальну Invoke-BRAVODataRestoreSftpManifestFetch:
    # найновіший COMPLETE має ЧИСЛОВИЙ suffix 10, старший (лексикографічно
    # "більший" рядок) suffix 9 теж COMPLETE, але новіший.
    $sftpFetchTestRoot3 = Join-Path ([IO.Path]::GetTempPath()) ("BRAVO_DATA_RESTORE_SFTP_FETCH3_SELF_TEST_{0}" -f [guid]::NewGuid().ToString('N'))
    try {
        [void][IO.Directory]::CreateDirectory($sftpFetchTestRoot3)
        $names9 = @('BRAVO_BACKUP_20260815_120000_9.json', 'BRAVO_BACKUP_20260815_120000_10.json')
        $content9 = @{
            'BRAVO_BACKUP_20260815_120000_9.json' = (New-BRAVOSelfTestSftpManifestFixture '20260815_120000_9' 'COMPLETE')
            'BRAVO_BACKUP_20260815_120000_10.json' = (New-BRAVOSelfTestSftpManifestFixture '20260815_120000_10' 'COMPLETE')
        }
        $result9 = & $sftpFetchModule {
            param($dir, $names, $content)
            $script:sftpDirectories = @{ Manifest = '/remote/manifests' }
            $script:BRAVOSelfTestSftpListingNames = $names
            $script:BRAVOSelfTestSftpManifestContent = $content
            Invoke-BRAVODataRestoreSftpManifestFetch -StagingManifestDirectory $dir -RequestedGenerationId $null
        } $sftpFetchTestRoot3 $names9 $content9
        Test-BRAVOCondition `
            -Condition ([string]$result9.Manifest.generationId -eq '20260815_120000_10') `
            -Name "DataRestore/SftpManifestFetchSelectsNumericallyNewestCollisionSuffix" `
            -Failure "коли доступні _9 і _10 COMPLETE-manifest-и того самого timestamp, має обиратись ЧИСЛОВО новіший _10, а не '_9' (лексикографічно 'більший' рядок)"
    } finally {
        if (Test-Path -LiteralPath $sftpFetchTestRoot3) {
            Remove-Item -LiteralPath $sftpFetchTestRoot3 -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    # --- 6.16. Third restore safety review (PR #40): InPlace-план має
    # відхиляти будь-яку пару селектованих live-джерел, що збігаються чи
    # вкладені одне в одне (в будь-яку сторону), сусідні шляхи — приймати. ---
    $intersectTestRoot = Join-Path ([IO.Path]::GetTempPath()) ("BRAVO_DATA_RESTORE_INTERSECT_SELF_TEST_{0}" -f [guid]::NewGuid().ToString('N'))
    try {
        $intersectBackupRoot = Join-Path $intersectTestRoot 'BACKUP'
        $intersectRuntimeRoot = Join-Path $intersectTestRoot 'RUNTIME'
        $intersectStagingRoot = Join-Path $intersectBackupRoot 'RESTORE_STAGING'
        foreach ($intersectDirectory in @($intersectBackupRoot, $intersectRuntimeRoot, $intersectStagingRoot)) {
            [void][IO.Directory]::CreateDirectory($intersectDirectory)
        }
        $intersectPlanInvoke = {
            param($Module, $Definitions)
            & $Module {
                param($b, $r, $s, $d)
                Get-BRAVODataRestorePlan `
                    -ComponentTypes @('MODEL', 'BLOG') `
                    -RestoreMode 'InPlace' `
                    -RequestedTargetPath '' `
                    -BackupRoot $b `
                    -RuntimeRootPath $r `
                    -StagingRoot $s `
                    -ArchiveDefinitions $d `
                    -RunStamp '20260815_130000'
            } $intersectBackupRoot $intersectRuntimeRoot $intersectStagingRoot $Definitions
        }
        # Child/parent: MODEL = C:\LIMS\MODEL (нижче), BLOG = C:\LIMS (батько).
        $intersectParentChildRoot = Join-Path $intersectTestRoot 'LIMS'
        [void][IO.Directory]::CreateDirectory((Join-Path $intersectParentChildRoot 'MODEL'))
        $childParentDefinitions = @(
            [pscustomobject]@{ Type = 'MODEL'; Source = (Join-Path $intersectParentChildRoot 'MODEL\model.gdb') },
            [pscustomobject]@{ Type = 'BLOG'; Source = (Join-Path $intersectParentChildRoot 'blog.db') }
        )
        $childParentPlan = & $intersectPlanInvoke $dataRestoreModule $childParentDefinitions

        # Точний збіг: MODEL і BLOG обидва в тому самому каталозі.
        $equalRoot = Join-Path $intersectTestRoot 'SAME'
        [void][IO.Directory]::CreateDirectory($equalRoot)
        $equalDefinitions = @(
            [pscustomobject]@{ Type = 'MODEL'; Source = (Join-Path $equalRoot 'model.gdb') },
            [pscustomobject]@{ Type = 'BLOG'; Source = (Join-Path $equalRoot 'blog.db') }
        )
        $equalPlan = & $intersectPlanInvoke $dataRestoreModule $equalDefinitions

        # Сусідні (sibling) каталоги — мають ПРОЙТИ.
        $siblingRoot = Join-Path $intersectTestRoot 'SIBLING'
        [void][IO.Directory]::CreateDirectory((Join-Path $siblingRoot 'Model'))
        [void][IO.Directory]::CreateDirectory((Join-Path $siblingRoot 'Blog'))
        $siblingDefinitions = @(
            [pscustomobject]@{ Type = 'MODEL'; Source = (Join-Path $siblingRoot 'Model\model.gdb') },
            [pscustomobject]@{ Type = 'BLOG'; Source = (Join-Path $siblingRoot 'Blog\blog.db') }
        )
        $siblingPlan = & $intersectPlanInvoke $dataRestoreModule $siblingDefinitions

        Test-BRAVOCondition `
            -Condition (
                -not $childParentPlan.Success -and
                -not $equalPlan.Success -and
                $siblingPlan.Success
            ) `
            -Name "DataRestore/InPlacePlanRejectsIntersectingComponentDirectories" `
            -Failure "Get-BRAVODataRestorePlan (InPlace) має відхиляти пару компонентів, чиї live-джерела збігаються АБО одне вкладене в інше (в будь-яку сторону) — move-aside пізнішого компонента знищив би дані раніше відновленого; сусідні (непересічні) каталоги мають прийматись"
    } finally {
        if (Test-Path -LiteralPath $intersectTestRoot) {
            Remove-Item -LiteralPath $intersectTestRoot -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    # --- 6.19b. Fourth restore safety review (PR #40): коли -Component
    # обирає ЛИШЕ ОДИН компонент, InPlace-план має відхиляти перетин із
    # НЕвибраним компонентом теж — не лише з іншими вибраними. -----------
    $singleSelectIntersectRoot = Join-Path ([IO.Path]::GetTempPath()) ("BRAVO_DATA_RESTORE_SINGLE_SELECT_INTERSECT_{0}" -f [guid]::NewGuid().ToString('N'))
    try {
        $singleSelectBackupRoot = Join-Path $singleSelectIntersectRoot 'BACKUP'
        $singleSelectRuntimeRoot = Join-Path $singleSelectIntersectRoot 'RUNTIME'
        $singleSelectStagingRoot = Join-Path $singleSelectBackupRoot 'RESTORE_STAGING'
        foreach ($singleSelectDirectory in @($singleSelectBackupRoot, $singleSelectRuntimeRoot, $singleSelectStagingRoot)) {
            [void][IO.Directory]::CreateDirectory($singleSelectDirectory)
        }
        $singleSelectPlanInvoke = {
            param($Module, $ComponentTypes, $Definitions)
            & $Module {
                param($b, $r, $s, $d, $c)
                Get-BRAVODataRestorePlan `
                    -ComponentTypes $c `
                    -RestoreMode 'InPlace' `
                    -RequestedTargetPath '' `
                    -BackupRoot $b `
                    -RuntimeRootPath $r `
                    -StagingRoot $s `
                    -ArchiveDefinitions $d `
                    -RunStamp '20260815_190000'
            } $singleSelectBackupRoot $singleSelectRuntimeRoot $singleSelectStagingRoot $Definitions $ComponentTypes
        }
        # MODEL (обраний, самотньо) = C:\LIMS (батько); BLOG (НЕ обраний) =
        # C:\LIMS\BLOG (дитина обраного). Discovery/ArchiveDefinitions
        # завжди містять ОБИДВА (реальна поведінка), навіть коли -Component
        # запитав лише MODEL.
        $singleSelectRoot = Join-Path $singleSelectIntersectRoot 'LIMS'
        [void][IO.Directory]::CreateDirectory((Join-Path $singleSelectRoot 'BLOG'))
        $singleSelectDefinitions = @(
            [pscustomobject]@{ Type = 'MODEL'; Source = (Join-Path $singleSelectRoot 'model.gdb') },
            [pscustomobject]@{ Type = 'BLOG'; Source = (Join-Path $singleSelectRoot 'BLOG\blog.db') }
        )
        $singleSelectModelOnlyPlan = & $singleSelectPlanInvoke $dataRestoreModule @('MODEL') $singleSelectDefinitions
        $singleSelectAllPlan = & $singleSelectPlanInvoke $dataRestoreModule @('MODEL', 'BLOG') $singleSelectDefinitions

        # Контроль: той самий -Component MODEL, але BLOG (НЕ обраний) —
        # безпечний сусідній каталог, має ПРОЙТИ.
        $singleSelectSafeRoot = Join-Path $singleSelectIntersectRoot 'SAFE'
        [void][IO.Directory]::CreateDirectory((Join-Path $singleSelectSafeRoot 'Model'))
        [void][IO.Directory]::CreateDirectory((Join-Path $singleSelectSafeRoot 'Blog'))
        $singleSelectSafeDefinitions = @(
            [pscustomobject]@{ Type = 'MODEL'; Source = (Join-Path $singleSelectSafeRoot 'Model\model.gdb') },
            [pscustomobject]@{ Type = 'BLOG'; Source = (Join-Path $singleSelectSafeRoot 'Blog\blog.db') }
        )
        $singleSelectSafePlan = & $singleSelectPlanInvoke $dataRestoreModule @('MODEL') $singleSelectSafeDefinitions

        Test-BRAVOCondition `
            -Condition (
                -not $singleSelectModelOnlyPlan.Success -and
                -not $singleSelectAllPlan.Success -and
                $singleSelectSafePlan.Success
            ) `
            -Name "DataRestore/InPlacePlanChecksSelectedComponentAgainstAllDiscoveredLiveSources" `
            -Failure "коли -Component обирає ЛИШЕ MODEL, а НЕвибраний BLOG фізично вкладений у MODEL (чи навпаки), Get-BRAVODataRestorePlan має відхиляти план так само, як при явному виборі обох — попарна перевірка лише серед ВИБРАНИХ компонентів пропустила б цей випадок; безпечний (непересічний) сусідній BLOG має й далі проходити при виборі лише MODEL"
    } finally {
        if (Test-Path -LiteralPath $singleSelectIntersectRoot) {
            Remove-Item -LiteralPath $singleSelectIntersectRoot -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    # --- 6.19e. Fourth restore safety review (PR #40): -ListGenerations
    # -Source SFTP (окрема preview-гілка від вибору generation при
    # відновленні) має підтверджувати ls-результат через
    # Test-BRAVODataRestoreWinSCPListingSucceeded, перевіряти per-download
    # результат кожного запитаного manifest-а й не показувати запис із
    # розбіжністю filename/JSON generationId як звичайний валідний. Повний
    # інтерактивний CLI-потік не витягується за AST (не чиста функція) —
    # текстова перевірка коду, той самий підхід, що вже застосовується для
    # ACL-fatal перевірки (6.17) у цьому файлі. ---------------------------
    Test-BRAVOCondition `
        -Condition (
            $dataRestoreRuntimeTextForTests.Contains('-Commands @("ls `"$remoteManifestDirectory`"")') -and
            ($dataRestoreRuntimeTextForTests.IndexOf(
                'if (-not (Test-BRAVODataRestoreWinSCPListingSucceeded -Xml $listingSession.Xml)) {',
                $dataRestoreRuntimeTextForTests.IndexOf('SFTP-перегляд: завантажуємо до 10 найновіших')
            )) -gt 0 -and
            $dataRestoreRuntimeTextForTests.Contains('$listDownloadResults = @(Get-BRAVODataRestoreWinSCPDownloads -Xml $listDownloadSession.Xml)') -and
            $dataRestoreRuntimeTextForTests.Contains('ЗАВАНТАЖЕННЯ НЕ ПІДТВЕРДЖЕНО') -and
            $dataRestoreRuntimeTextForTests.Contains('НЕЗБІЖНІСТЬ generationId')
        ) `
        -Name "DataRestore/ListGenerationsSftpValidatesListingAndPerDownloadResults" `
        -Failure "-ListGenerations -Source SFTP має підтверджувати ls-результат через Test-BRAVODataRestoreWinSCPListingSucceeded (той самий контракт, що вже застосовується при виборі generation), перевіряти per-download результат КОЖНОГО запитаного manifest-а через Get-BRAVODataRestoreWinSCPDownloads, і не показувати manifest із розбіжністю ім'я-файлу/JSON generationId як звичайний валідний запис"

    # --- 6.17. Third restore safety review (PR #40): OutOfPlace protective
    # ACL failure має бути fatal (fail-closed), не WARNING+continue. --------
    Test-BRAVOCondition `
        -Condition (
            $dataRestoreRuntimeTextForTests.Contains('Stop-BRAVODataRestoreRun -Category RestoreFailed -Reason "захисний ACL для нового out-of-place кореня не застосовано: $aclFailureReason"') -and
            -not $dataRestoreRuntimeTextForTests.Contains('Не вдалося застосувати захисний ACL до $($restorePlan.TargetRoot)')
        ) `
        -Name "DataRestore/OutOfPlaceAclFailureIsFatalNotWarning" `
        -Failure "провал Set-BRAVODataRestoreCreatedDirectoryAcl для нового out-of-place кореня має завершувати прогін через Stop-BRAVODataRestoreRun, а не зводитись до WARNING із продовженням extraction у незахищений каталог"
    $aclAbortSetupIndex = $dataRestoreRuntimeTextForTests.IndexOf('$createdTargetRoot = $true')
    $aclAbortCleanupIndex = $dataRestoreRuntimeTextForTests.IndexOf('Remove-Item -LiteralPath $restorePlan.TargetRoot -Recurse -Force -ErrorAction Stop')
    $aclAbortStopIndex = $dataRestoreRuntimeTextForTests.IndexOf('Stop-BRAVODataRestoreRun -Category RestoreFailed -Reason "захисний ACL')
    $extractionLoopIndex = $dataRestoreRuntimeTextForTests.IndexOf('foreach ($planComponent in $restorePlan.Components) {', $aclAbortSetupIndex)
    Test-BRAVOCondition `
        -Condition (
            $aclAbortSetupIndex -gt 0 -and
            $aclAbortCleanupIndex -gt $aclAbortSetupIndex -and
            $aclAbortStopIndex -gt $aclAbortCleanupIndex -and
            $extractionLoopIndex -gt $aclAbortStopIndex
        ) `
        -Name "DataRestore/OutOfPlaceAclFailureCleansUpBeforeAbortingBeforeExtraction" `
        -Failure "при провалі захисного ACL: спершу спроба прибрати ЩОЙНО СТВОРЕНИЙ (цим прогоном) порожній корінь, потім Stop-BRAVODataRestoreRun — усе це СТРОГО до циклу відновлення компонентів (extraction не повинна викликатись)"
    } catch { Register-BRAVOSelfTestSectionFault -ErrorRecord $_ } finally { Complete-BRAVOSelfTestSection -Name 'DataRestore/SftpStagingFreeSpaceRequirementDeclaresProbeDirectory' } }
    if (Enter-BRAVOSelfTestSection -Name 'DataRestore/InPlacePlanUsesCanonicalRestoreTargetWhenBackupSourceMissing' -DependsOn 'DataRestore/PathGuardsFailClosed') { try {

    # --- 6.18. Third restore safety review (PR #40): InPlace restore-target
    # має братись із canonical discovery (RestoreTargetDirectories), а не
    # лише з existence-якісного ArchiveDefinitions.Source — інакше відсутній
    # (видалений) BRAVOEXCH-каталог блокує саме той disaster-restore, що
    # мав би його відновити. -------------------------------------------------
    $missingTargetTestRoot = Join-Path ([IO.Path]::GetTempPath()) ("BRAVO_DATA_RESTORE_MISSING_TARGET_SELF_TEST_{0}" -f [guid]::NewGuid().ToString('N'))
    try {
        $missingBackupRoot = Join-Path $missingTargetTestRoot 'BACKUP'
        $missingRuntimeRoot = Join-Path $missingTargetTestRoot 'RUNTIME'
        $missingStagingRoot = Join-Path $missingBackupRoot 'RESTORE_STAGING'
        foreach ($missingDirectory in @($missingBackupRoot, $missingRuntimeRoot, $missingStagingRoot)) {
            [void][IO.Directory]::CreateDirectory($missingDirectory)
        }
        # BRAVOEXCH фізично відсутній -> ArchiveDefinitions.Source=$null
        # (той самий existence-якісний контракт, що BRAVO.config), АЛЕ
        # canonical RestoreTargetDirectories['BRAVOEXCH'] визначений
        # (bravoDiscoveryResult.BRAVOEXCH_SOURCE) — логічна ціль ІСНУЄ, хоч
        # фізичного каталогу зараз немає.
        $missingBravoexchLogicalParent = Join-Path $missingTargetTestRoot 'LIMS'
        [void][IO.Directory]::CreateDirectory($missingBravoexchLogicalParent)
        $missingDefinitions = @(
            [pscustomobject]@{ Type = 'BRAVOEXCH'; Source = $null }
        )
        $missingRestoreTargets = @{ BRAVOEXCH = (Join-Path $missingBravoexchLogicalParent 'BRAVOEXCH') }

        $noFallbackPlan = & $dataRestoreModule {
            param($b, $r, $s, $d)
            Get-BRAVODataRestorePlan `
                -ComponentTypes @('BRAVOEXCH') `
                -RestoreMode 'InPlace' `
                -RequestedTargetPath '' `
                -BackupRoot $b `
                -RuntimeRootPath $r `
                -StagingRoot $s `
                -ArchiveDefinitions $d `
                -RunStamp '20260815_140000'
        } $missingBackupRoot $missingRuntimeRoot $missingStagingRoot $missingDefinitions

        $withFallbackPlan = & $dataRestoreModule {
            param($b, $r, $s, $d, $rt)
            Get-BRAVODataRestorePlan `
                -ComponentTypes @('BRAVOEXCH') `
                -RestoreMode 'InPlace' `
                -RequestedTargetPath '' `
                -BackupRoot $b `
                -RuntimeRootPath $r `
                -StagingRoot $s `
                -ArchiveDefinitions $d `
                -RestoreTargetDirectories $rt `
                -RunStamp '20260815_140000'
        } $missingBackupRoot $missingRuntimeRoot $missingStagingRoot $missingDefinitions $missingRestoreTargets

        Test-BRAVOCondition `
            -Condition (
                -not $noFallbackPlan.Success -and
                $withFallbackPlan.Success -and
                ([string]$withFallbackPlan.Components[0].TargetDirectory) -eq (Join-Path $missingBravoexchLogicalParent 'BRAVOEXCH') -and
                ([string]$withFallbackPlan.Components[0].PrerestoreDirectory).StartsWith((Join-Path $missingBravoexchLogicalParent 'BRAVOEXCH') + '.prerestore_')
            ) `
            -Name "DataRestore/InPlacePlanUsesCanonicalRestoreTargetWhenBackupSourceMissing" `
            -Failure "коли ArchiveDefinitions.Source відсутній (BRAVOEXCH фізично видалений — типовий disaster-restore сценарій), Get-BRAVODataRestorePlan без RestoreTargetDirectories має fail-closed відмовляти, АЛЕ з canonical RestoreTargetDirectories (bravoDiscoveryResult.BRAVOEXCH_SOURCE) — успішно побудувати план із правильним TargetDirectory/PrerestoreDirectory"
    } finally {
        if (Test-Path -LiteralPath $missingTargetTestRoot) {
            Remove-Item -LiteralPath $missingTargetTestRoot -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    # --- 6.19. Third/fourth restore safety review (PR #40): verified archive
    # має бути прив'язаний до Component+generationId через canonical
    # per-component каталог (НЕ через поточне значення ArchivePrefix —
    # четверта хвиля review: ArchivePrefix ротується з часом (README.md),
    # старі архіви лишаються legitimate під СТАРИМ префіксом), і не лише до
    # integrity/SHA512. Реальний Import-Module ArchiveHelpers, синтетичні
    # артефакти на TEMP. --------------------------
    Remove-Module -Name 'BRAVO.ArchiveHelpers' -Force -ErrorAction SilentlyContinue
    Import-Module -Name (Join-Path $root "modules\BRAVO.ArchiveHelpers\BRAVO.ArchiveHelpers.psd1") -Force -ErrorAction Stop

    function New-BRAVOSelfTestVerifiedArchiveFixture {
        param([string]$Directory, [string]$ArchiveName)
        [void][IO.Directory]::CreateDirectory($Directory)
        $archivePath = Join-Path $Directory $ArchiveName
        [IO.File]::WriteAllBytes($archivePath, (New-Object byte[] 64))
        $hash = (Get-BRAVOFileHash -Path $archivePath -Algorithm SHA512).Hash.ToUpperInvariant()
        $hashPath = "$archivePath.sha512"
        [IO.File]::WriteAllText($hashPath, "$hash *$ArchiveName")
        return [pscustomobject]@{ ArchivePath = $archivePath; HashPath = $hashPath }
    }

    $bindingTestRoot = Join-Path ([IO.Path]::GetTempPath()) ("BRAVO_ARCHIVE_BINDING_SELF_TEST_{0}" -f [guid]::NewGuid().ToString('N'))
    try {
        [void][IO.Directory]::CreateDirectory($bindingTestRoot)
        $modelNameTemplate = '{0}_{1}.mdz'
        $blogNameTemplate = '{0}_blog_{1}.mdz'
        $generationIdFixture = '20260815_150000'
        # Canonical per-component каталоги (аналог archiveDefinitions[Type].Destination) —
        # ЄДИНЕ джерело component identity в новій реалізації.
        $modelComponentDirectory = Join-Path $bindingTestRoot 'MODEL'
        $blogComponentDirectory = Join-Path $bindingTestRoot 'BLOG'

        # PASS: справжній MODEL-архів поточної generation у СВОЄМУ каталозі,
        # з canonical ім'ям (довільний ArchivePrefix — параметр більше не
        # впливає на результат).
        $currentPrefixFixture = 'INST'
        $correctModelName = $modelNameTemplate -f $currentPrefixFixture, $generationIdFixture
        $correctModelArtifact = New-BRAVOSelfTestVerifiedArchiveFixture -Directory $modelComponentDirectory -ArchiveName $correctModelName
        $passManifest = ConvertFrom-Json (@{
            generationId = $generationIdFixture
            components = @{
                MODEL = @{ Enabled = $true; CreateSuccess = $true; IntegritySuccess = $true; HashSuccess = $true; ArchivePath = $correctModelArtifact.ArchivePath; HashPath = $correctModelArtifact.HashPath }
            }
        } | ConvertTo-Json -Depth 5)
        $passResult = $null
        $passThrew = $false
        try {
            $passResult = Get-BRAVOVerifiedGenerationArchive -Manifest $passManifest -Component 'MODEL' -NameTemplate $modelNameTemplate -ComponentDirectory $modelComponentDirectory
        } catch { $passThrew = $true }

        # PASS (четверта хвиля review — ArchivePrefix rotation): архів
        # тієї самої generation, у ТОМУ Ж каталозі компонента, але
        # створений під СТАРИМ, ІНШИМ за поточний, префіксом — має
        # ЛИШАТИСЬ відновлюваним, бо identity більше не залежить від
        # конкретного значення ArchivePrefix.
        $rotatedPrefixFixture = 'OLDPREFIX'
        $rotatedModelName = $modelNameTemplate -f $rotatedPrefixFixture, $generationIdFixture
        $rotatedModelArtifact = New-BRAVOSelfTestVerifiedArchiveFixture -Directory (Join-Path $bindingTestRoot 'MODEL_rotated') -ArchiveName $rotatedModelName
        # Той самий canonical каталог компонента, лише інша generation-тека
        # (ізольований тимчасовий каталог заради чистоти фікстури) — ключове:
        # ComponentDirectory нижче ВКАЗУЄ саме на каталог, де фізично лежить
        # цей ротований архів, так само як реальний Destination завжди
        # вказує на каталог компонента незалежно від того, під яким
        # ArchivePrefix у ньому історично накопичувались архіви.
        $rotatedManifest = ConvertFrom-Json (@{
            generationId = $generationIdFixture
            components = @{
                MODEL = @{ Enabled = $true; CreateSuccess = $true; IntegritySuccess = $true; HashSuccess = $true; ArchivePath = $rotatedModelArtifact.ArchivePath; HashPath = $rotatedModelArtifact.HashPath }
            }
        } | ConvertTo-Json -Depth 5)
        $rotatedResult = $null
        $rotatedThrew = $false
        try {
            $rotatedResult = Get-BRAVOVerifiedGenerationArchive -Manifest $rotatedManifest -Component 'MODEL' -NameTemplate $modelNameTemplate -ComponentDirectory (Join-Path $bindingTestRoot 'MODEL_rotated')
        } catch { $rotatedThrew = $true }

        # REJECT: MODEL-запис вказує на реальний, криптографічно валідний
        # BLOG-артефакт (та узгоджений sidecar) тієї самої generation, що
        # фізично лежить у СВОЄМУ (BLOG) каталозі — не в canonical
        # каталозі MODEL, переданому як ComponentDirectory.
        $substitutedBlogName = $blogNameTemplate -f $currentPrefixFixture, $generationIdFixture
        $substitutedBlogArtifact = New-BRAVOSelfTestVerifiedArchiveFixture -Directory $blogComponentDirectory -ArchiveName $substitutedBlogName
        $substitutedManifest = ConvertFrom-Json (@{
            generationId = $generationIdFixture
            components = @{
                MODEL = @{ Enabled = $true; CreateSuccess = $true; IntegritySuccess = $true; HashSuccess = $true; ArchivePath = $substitutedBlogArtifact.ArchivePath; HashPath = $substitutedBlogArtifact.HashPath }
            }
        } | ConvertTo-Json -Depth 5)
        $substitutedThrew = $false
        try {
            [void](Get-BRAVOVerifiedGenerationArchive -Manifest $substitutedManifest -Component 'MODEL' -NameTemplate $modelNameTemplate -ComponentDirectory $modelComponentDirectory)
        } catch { $substitutedThrew = $true }

        # REJECT: валідний MODEL-артефакт у СВОЄМУ каталозі, але ІНШОЇ
        # generation.
        $wrongGenerationId = '20260810_000000'
        $wrongGenerationName = $modelNameTemplate -f $currentPrefixFixture, $wrongGenerationId
        $wrongGenerationArtifact = New-BRAVOSelfTestVerifiedArchiveFixture -Directory $modelComponentDirectory -ArchiveName $wrongGenerationName
        $wrongGenerationManifest = ConvertFrom-Json (@{
            generationId = $generationIdFixture
            components = @{
                MODEL = @{ Enabled = $true; CreateSuccess = $true; IntegritySuccess = $true; HashSuccess = $true; ArchivePath = $wrongGenerationArtifact.ArchivePath; HashPath = $wrongGenerationArtifact.HashPath }
            }
        } | ConvertTo-Json -Depth 5)
        $wrongGenerationThrew = $false
        try {
            [void](Get-BRAVOVerifiedGenerationArchive -Manifest $wrongGenerationManifest -Component 'MODEL' -NameTemplate $modelNameTemplate -ComponentDirectory $modelComponentDirectory)
        } catch { $wrongGenerationThrew = $true }

        Test-BRAVOCondition `
            -Condition (
                -not $passThrew -and $null -ne $passResult -and ([string]$passResult.Name) -eq $correctModelName -and
                -not $rotatedThrew -and $null -ne $rotatedResult -and ([string]$rotatedResult.Name) -eq $rotatedModelName -and
                $substitutedThrew -and
                $wrongGenerationThrew
            ) `
            -Name "DataRestore/VerifiedArchiveBoundToComponentAndGeneration" `
            -Failure "Get-BRAVOVerifiedGenerationArchive має приймати лише артефакт, що фізично лежить у canonical каталозі запитаного Component і чиє ім'я закінчується суфіксом Manifest.generationId — правильний MODEL (будь-яким ArchivePrefix, у т.ч. відмінним від поточного — ротація префіксу) проходить; криптографічно валідний, але ПІДСТАВЛЕНИЙ BLOG-артефакт (лежить у СВОЄМУ каталозі, не в MODEL) і валідний MODEL-артефакт ІНШОЇ generation мають відхилятись, навіть попри коректний SHA512/sidecar"
    } finally {
        Remove-Module -Name 'BRAVO.ArchiveHelpers' -Force -ErrorAction SilentlyContinue
        if (Test-Path -LiteralPath $bindingTestRoot) {
            Remove-Item -LiteralPath $bindingTestRoot -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    # ================================================================
    # Fifth restore safety review (PR #40): 5 нових findings (1 P1, 4 P2)
    # понад попередні 25. Усі тести нижче — детерміновані, ізольовані
    # (temp-дерева, реальні production-функції через AST-екстракцію того
    # самого $dataRestoreModule; служби симулюються стаб-функціями, що
    # затінюють Get-Service/Stop-Service/Start-Service лише всередині
    # модуля — жодна реальна служба/UAC/SFTP не використовується).
    # ================================================================

    # --- 6.20a. Staging-preflight МУСИТЬ відхиляти -StagingPath, що
    # перетинається з live MODEL/BLOG/BRAVOEXCH, ДО будь-якого SFTP
    # filesystem-запису; типовий staging усередині BackupRoot має
    # проходити. -----------------------------------------------------
    $stagingSafetyTestRoot = Join-Path ([IO.Path]::GetTempPath()) ("BRAVO_DATA_RESTORE_STAGING_SAFETY_{0}" -f [guid]::NewGuid().ToString('N'))
    try {
        $stagingSafetyBackupRoot = Join-Path $stagingSafetyTestRoot 'BACKUP'
        $stagingSafetyRuntimeRoot = Join-Path $stagingSafetyTestRoot 'RUNTIME'
        $stagingSafetyModel = Join-Path $stagingSafetyTestRoot 'LIVE\MODEL'
        $stagingSafetyBlog = Join-Path $stagingSafetyTestRoot 'LIVE\BLOG'
        $stagingSafetyBravoexch = Join-Path $stagingSafetyTestRoot 'LIVE\BRAVOEXCH'
        foreach ($stagingSafetyDirectory in @($stagingSafetyBackupRoot, $stagingSafetyRuntimeRoot, $stagingSafetyModel, $stagingSafetyBlog, $stagingSafetyBravoexch)) {
            [void][IO.Directory]::CreateDirectory($stagingSafetyDirectory)
        }
        $stagingSafetyLiveSources = @{
            MODEL = $stagingSafetyModel
            BLOG = $stagingSafetyBlog
            BRAVOEXCH = $stagingSafetyBravoexch
        }
        $stagingSafetyInvoke = {
            param($Module, $Staging, $Runtime, $LiveSources)
            & $Module {
                param($s, $r, $l)
                Test-BRAVODataRestoreStagingSafe -StagingRoot $s -RuntimeRootPath $r -LiveSources $l
            } $Staging $Runtime $LiveSources
        }
        $stagingEqualsModel = & $stagingSafetyInvoke $dataRestoreModule $stagingSafetyModel $stagingSafetyRuntimeRoot $stagingSafetyLiveSources
        $stagingInsideBlog = & $stagingSafetyInvoke $dataRestoreModule (Join-Path $stagingSafetyBlog 'sub') $stagingSafetyRuntimeRoot $stagingSafetyLiveSources
        $stagingParentOfBravoexch = & $stagingSafetyInvoke $dataRestoreModule (Split-Path $stagingSafetyBravoexch -Parent) $stagingSafetyRuntimeRoot $stagingSafetyLiveSources
        $stagingSafeDefault = Join-Path $stagingSafetyBackupRoot 'RESTORE_STAGING'
        [void][IO.Directory]::CreateDirectory($stagingSafeDefault)
        $stagingSafeResult = & $stagingSafetyInvoke $dataRestoreModule $stagingSafeDefault $stagingSafetyRuntimeRoot $stagingSafetyLiveSources

        Test-BRAVOCondition `
            -Condition (
                -not $stagingEqualsModel.Success -and
                -not $stagingInsideBlog.Success -and
                -not $stagingParentOfBravoexch.Success -and
                $stagingSafeResult.Success
            ) `
            -Name "DataRestore/StagingSafetyRejectsIntersectionWithLiveSources" `
            -Failure "Test-BRAVODataRestoreStagingSafe має відхиляти -StagingPath, що дорівнює, вкладений у, чи є батьківським до будь-якого live MODEL/BLOG/BRAVOEXCH; типовий staging усередині BackupRoot\RESTORE_STAGING має прийматись"

        # Типове розгортання: BackupRoot усередині каталогу комплекту. Відмова
        # лишається, але повідомлення називає -StagingPath.
        $stagingInsideRuntime = & $stagingSafetyInvoke $dataRestoreModule (Join-Path $stagingSafetyRuntimeRoot 'BACKUP\RESTORE_STAGING') $stagingSafetyRuntimeRoot $stagingSafetyLiveSources
        $stagingAdviceDefault = & $dataRestoreModule { Get-BRAVODataRestoreStagingAdvice -RequestedStagingPath '' }
        $stagingAdviceExplicit = & $dataRestoreModule { Get-BRAVODataRestoreStagingAdvice -RequestedStagingPath 'D:\X' }
        $stagingAdviceCalls = [regex]::Matches($dataRestoreRuntimeTextForTests, 'Get-BRAVODataRestoreStagingAdvice -RequestedStagingPath \$StagingPath').Count
        Test-BRAVOCondition `
            -Condition (
                -not $stagingInsideRuntime.Success -and
                $stagingAdviceDefault -like '*-StagingPath*' -and
                $stagingAdviceExplicit -eq '' -and
                $stagingAdviceCalls -eq 2
            ) `
            -Name "DataRestore/DefaultStagingRejectionNamesStagingPath" `
            -Failure "відмова через типовий staging усередині комплекту має підказувати -StagingPath (відновлення і -ListGenerations), а за явного -StagingPath підказки немає; викликів=$stagingAdviceCalls"
    } finally {
        if (Test-Path -LiteralPath $stagingSafetyTestRoot) {
            Remove-Item -LiteralPath $stagingSafetyTestRoot -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    # --- 6.20b. Ordering: staging-preflight МУСИТЬ виконуватись у
    # основному pipeline ДО Invoke-BRAVODataRestoreSftpManifestFetch
    # (перший SFTP filesystem-запис) — текстова перевірка порядку, той
    # самий підхід, що вже застосовується для інших pipeline-інваріантів у
    # цьому файлі. -----------------------------------------------------
    $stagingPreflightCallIndex = $dataRestoreRuntimeTextForTests.IndexOf('$stagingSafety = Test-BRAVODataRestoreStagingSafe')
    $manifestFetchCallIndex = $dataRestoreRuntimeTextForTests.IndexOf('$sftpSelected = Invoke-BRAVODataRestoreSftpManifestFetch')
    Test-BRAVOCondition `
        -Condition (
            $stagingPreflightCallIndex -gt 0 -and
            $manifestFetchCallIndex -gt $stagingPreflightCallIndex
        ) `
        -Name "DataRestore/StagingSafetyPreflightRunsBeforeSftpManifestFetch" `
        -Failure "Test-BRAVODataRestoreStagingSafe має викликатись у основному pipeline ДО Invoke-BRAVODataRestoreSftpManifestFetch — інакше зловмисний/помилковий -StagingPath міг би отримати SFTP-запис ДО перевірки перетину з live-джерелами"

    # --- 6.21a. Reparse-point (junction) alias не повинен обходити
    # перевірку live-джерела/StagingPath — Test-BRAVODataRestorePathHasReparseAncestor
    # має fail-closed відхиляти шлях, чий наявний предок (включно із самим
    # шляхом) є reparse-точкою; звичайний фізичний каталог без
    # reparse-предків має проходити. -----------------------------------
    $reparseTestRoot = Join-Path ([IO.Path]::GetTempPath()) ("BRAVO_DATA_RESTORE_REPARSE_{0}" -f [guid]::NewGuid().ToString('N'))
    try {
        $reparseLiveBlog = Join-Path $reparseTestRoot 'LIVE\BLOG'
        $reparseSafeParent = Join-Path $reparseTestRoot 'SAFE'
        [void][IO.Directory]::CreateDirectory($reparseLiveBlog)
        [void][IO.Directory]::CreateDirectory($reparseSafeParent)
        $reparseDirectLink = Join-Path $reparseTestRoot 'DIRECT_LINK'
        [void](New-Item -ItemType Junction -Path $reparseDirectLink -Target $reparseLiveBlog -ErrorAction Stop)
        $reparseParentLink = Join-Path $reparseTestRoot 'PARENT_LINK'
        [void](New-Item -ItemType Junction -Path $reparseParentLink -Target (Join-Path $reparseTestRoot 'LIVE') -ErrorAction Stop)

        $reparseInvoke = {
            param($Module, $Path)
            & $Module { param($p) Test-BRAVODataRestorePathHasReparseAncestor -Path $p } $Path
        }
        $reparseDirectResult = & $reparseInvoke $dataRestoreModule $reparseDirectLink
        $reparseChildOfDirectResult = & $reparseInvoke $dataRestoreModule (Join-Path $reparseDirectLink 'NEW')
        $reparseChildOfParentLinkResult = & $reparseInvoke $dataRestoreModule (Join-Path $reparseParentLink 'BLOG\NEW')
        $reparseSafeChildResult = & $reparseInvoke $dataRestoreModule (Join-Path $reparseSafeParent 'NEW')
        $reparseMalformedResult = & $reparseInvoke $dataRestoreModule "C:\`0invalid"

        Test-BRAVOCondition `
            -Condition (
                $reparseDirectResult -eq $true -and
                $reparseChildOfDirectResult -eq $true -and
                $reparseChildOfParentLinkResult -eq $true -and
                $reparseSafeChildResult -eq $false -and
                $reparseMalformedResult -eq $true
            ) `
            -Name "DataRestore/ReparseAncestorDetectionFailsClosed" `
            -Failure "Test-BRAVODataRestorePathHasReparseAncestor має fail-closed відхиляти (true) сам junction, дитину під ним, дитину під junction-предком і некоректний шлях; звичайний фізичний каталог без reparse-предків має проходити (false)"

        # --- 6.21b. Інтеграція: OutOfPlace -TargetPath, що є junction-
        # аліасом на live BLOG, має відхилятись планом — лексична
        # перевірка (GetFullPath) не бачить фізичної цілі. -------------
        $reparsePlanInvoke = {
            param($Module, $Target, $Definitions, $Backup, $Runtime, $Staging)
            & $Module {
                param($t, $d, $b, $r, $s)
                Get-BRAVODataRestorePlan `
                    -ComponentTypes @('BLOG') `
                    -RestoreMode 'OutOfPlace' `
                    -RequestedTargetPath $t `
                    -BackupRoot $b `
                    -RuntimeRootPath $r `
                    -StagingRoot $s `
                    -ArchiveDefinitions $d `
                    -RunStamp '20260816_090000'
            } $Target $Definitions $Backup $Runtime $Staging
        }
        $reparsePlanBackup = Join-Path $reparseTestRoot 'BACKUP'
        $reparsePlanRuntime = Join-Path $reparseTestRoot 'RUNTIME'
        $reparsePlanStaging = Join-Path $reparsePlanBackup 'RESTORE_STAGING'
        foreach ($reparsePlanDirectory in @($reparsePlanBackup, $reparsePlanRuntime, $reparsePlanStaging)) {
            [void][IO.Directory]::CreateDirectory($reparsePlanDirectory)
        }
        $reparsePlanDefinitions = @(
            [pscustomobject]@{ Type = 'BLOG'; Source = (Join-Path $reparseLiveBlog 'blog.db') }
        )
        $reparsePlanResult = & $reparsePlanInvoke $dataRestoreModule $reparseDirectLink $reparsePlanDefinitions $reparsePlanBackup $reparsePlanRuntime $reparsePlanStaging

        Test-BRAVOCondition `
            -Condition (-not $reparsePlanResult.Success) `
            -Name "DataRestore/PlanRejectsJunctionAliasedOutOfPlaceTarget" `
            -Failure "Get-BRAVODataRestorePlan (OutOfPlace) має відхиляти -TargetPath, що фізично є junction/symlink (чи має reparse-предка) — лексичне порівняння GetFullPath не бачить фізичної цілі, яка може вести всередину live production-дерева"
    } finally {
        if (Test-Path -LiteralPath $reparseTestRoot) {
            Remove-Item -LiteralPath $reparseTestRoot -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    # --- 6.21c. Regression (#357): провайдерна помилка під час проби
    # НАЯВНОГО reparse-предка (не сам $Path, а предок, до якого цикл
    # піднявся) має призводити до fail-closed ($true), а не до "предка
    # немає" через ErrorActionPreference=Continue. Захищає конкретно
    # семантику `-ErrorAction Stop` на викликові Test-Path усередині
    # Test-BRAVODataRestorePathHasReparseAncestor: мутація, що її прибирає,
    # перетворює термінальну провайдерну помилку в нетермінальну, яку цикл
    # мовчки проковтує й піднімається вище, як якщо б предка не існувало.
    # Seam — ізольований модуль з власним стабом Test-Path (не throw: throw
    # лишився б термінальним і після видалення -ErrorAction Stop, і
    # мутація хибно пройшла б як GREEN): реальний провайдер НІКОЛИ не
    # викликається по недосяжному UNC/мережі; помилка симулюється лише для
    # одного наперед відомого існуючого предка (PARENT) — GetFullPath/
    # Split-Path/дочірні неіснуючі компоненти/предки вище йдуть крізь
    # справжній Test-Path без модифікації, а Get-Item лишається
    # незаторкнутим. Стаб інсталюється як `function script:Test-Path`
    # УСЕРЕДИНІ самого динамічного модуля (а не через -FunctionNames
    # New-BRAVOSelfTestRuntimeModule) — підміняє роздільну здатність лише
    # для коду, dot-sourced у цьому модулі, і ніколи не потрапляє у
    # глобальний Function:-drive caller-сесії, тож інші DataRestore-секції
    # в тому ж suite завжди бачать справжній вбудований Test-Path. Стаб
    # явно перевіряє $PSBoundParameters['ErrorAction'],
    # а НЕ покладається на ambient $ErrorActionPreference: сам self-test
    # (BRAVO_SELF_TEST.ps1:238) ставить $ErrorActionPreference='Stop'
    # глобально для ВСЬОГО прогону, тож $PSCmdlet.WriteError без явного
    # примусу стає термінальним незалежно від того, чи реальний виклик
    # у runtime передав -ErrorAction Stop — мутація, що прибирає
    # -ErrorAction Stop, лишилась би нерозрізненою (вакуумний тест). ------
    $reparseProviderErrorRoot = Join-Path ([IO.Path]::GetTempPath()) ("BRAVO_DATA_RESTORE_REPARSE_PROVIDER_ERROR_{0}" -f [guid]::NewGuid().ToString('N'))
    # Реєстр динамічних модулів ДО створення наших двох (production +
    # mutated) — дає можливість прибрати ЛИШЕ їхню матеріалізовану
    # Test-BRAVODataRestorePathHasReparseAncestor одразу після
    # використання, не чекаючи кінця всього suite DataRestore
    # (New-BRAVOSelfTestRuntimeModule за замовчуванням експортує функції
    # з -FunctionNames у ГЛОБАЛЬНИЙ Function:-drive; без негайного
    # прибирання наступний unqualified виклик цього імені в тому ж suite
    # міг би отримати mutated-версію замість справжньої production-логіки
    # — сам стаб Test-Path тут глобально НЕ матеріалізується, див. коментар
    # нижче). Знято ДО try: має бути завжди визначеним у finally, навіть
    # якщо наступний крок (CreateDirectory) впаде.
    $reparseProviderErrorOwnedStartIndex = $script:BRAVOSelfTestOwnedRuntimeModules.Count
    try {
        $reparseProviderErrorParent = Join-Path $reparseProviderErrorRoot 'PARENT'
        [void][IO.Directory]::CreateDirectory($reparseProviderErrorParent)
        $reparseProviderErrorSentinel = [IO.Path]::GetFullPath($reparseProviderErrorParent).TrimEnd('\', '/')
        $reparseProviderErrorProbePath = Join-Path $reparseProviderErrorParent 'CHILD\NEW'

        # Стаб інсталюється МОДУЛЬ-ЛОКАЛЬНО (function script:Test-Path у
        # власному script-scope динамічного модуля), а не через
        # -FunctionNames New-BRAVOSelfTestRuntimeModule: останній за
        # замовчуванням матеріалізує ім'я у ГЛОБАЛЬНИЙ Function:-drive
        # caller-сесії (прийнятно для project-specific
        # Test-BRAVODataRestorePathHasReparseAncestor, але НЕ для
        # вбудованого Test-Path — звідси й був latent-дефект: інкомплітний
        # глобальний стаб без passthrough `-PathType`, що ламав будь-який
        # інший виклик `Test-Path -PathType ...` у вікні між створенням
        # модуля і прибиранням). `function script:Test-Path` всередині
        # `& $Module { ... }` зв'язується з top-level script-scope САМЕ
        # цього модуля — підміняє роздільну здатність лише для коду,
        # dot-sourced у цьому ж модулі (production/mutated-функція), і
        # ніколи не стає видимим за межами модуля.
        $reparseProviderErrorStubInstaller = {
            function script:Test-Path {
                [CmdletBinding()]
                param(
                    [Parameter(Position = 0)]
                    [string]$LiteralPath,
                    [string]$Path
                )
                $probedPath = if ($PSBoundParameters.ContainsKey('LiteralPath')) { $LiteralPath } else { $Path }
                if ($null -ne $script:BRAVOSelfTestReparseProviderErrorSentinel -and
                    [string]::Equals($probedPath, $script:BRAVOSelfTestReparseProviderErrorSentinel, [StringComparison]::OrdinalIgnoreCase)) {
                    if ($null -eq $script:BRAVOSelfTestReparseProviderErrorHitCount) { $script:BRAVOSelfTestReparseProviderErrorHitCount = 0 }
                    $script:BRAVOSelfTestReparseProviderErrorHitCount++
                    $exception = New-Object System.UnauthorizedAccessException("BRAVO-SELFTEST-SIMULATED-PROVIDER-ERROR: $probedPath")
                    $errorRecord = New-Object System.Management.Automation.ErrorRecord(
                        $exception, 'BRAVOSelfTestSimulatedProviderError',
                        [System.Management.Automation.ErrorCategory]::PermissionDenied, $probedPath)
                    $explicitErrorActionStop = $PSBoundParameters.ContainsKey('ErrorAction') -and
                        $PSBoundParameters['ErrorAction'] -eq [System.Management.Automation.ActionPreference]::Stop
                    if ($explicitErrorActionStop) {
                        $PSCmdlet.ThrowTerminatingError($errorRecord)
                    }
                    # Явно 'Continue' для ЦЬОГО виклику, незалежно від ambient
                    # $ErrorActionPreference='Stop' self-test-у — WriteError має бути
                    # нетермінальним САМЕ тоді, коли викликач НЕ передав -ErrorAction
                    # Stop явно (симуляція мутації, що прибирає цей аргумент).
                    $local:ErrorActionPreference = 'Continue'
                    $PSCmdlet.WriteError($errorRecord)
                    return $false
                }
                return [bool](Microsoft.PowerShell.Management\Test-Path -LiteralPath $probedPath)
            }
        }

        $reparseProviderErrorMutatedText = $dataRestoreRuntimeTextForTests.Replace(
            'Test-Path -LiteralPath $current -ErrorAction Stop',
            'Test-Path -LiteralPath $current'
        )
        Test-BRAVOCondition `
            -Condition ($reparseProviderErrorMutatedText -ne $dataRestoreRuntimeTextForTests) `
            -Name "DataRestore/ReparseAncestorProviderErrorMutationTargetFound" `
            -Failure "Мутаційний seam для #357 не знайшов рядок 'Test-Path -LiteralPath `$current -ErrorAction Stop' у BRAVO.DataRestore.Runtime.ps1 — regression-тест не може довести RED без нього"

        $reparseProviderErrorInvoke = {
            param($Module, $Sentinel, $ProbePath)
            & $Module {
                param($s, $p)
                $script:BRAVOSelfTestReparseProviderErrorSentinel = $s
                $script:BRAVOSelfTestReparseProviderErrorHitCount = 0
                $callError = ''
                $callResult = $null
                try {
                    $callResult = Test-BRAVODataRestorePathHasReparseAncestor -Path $p
                } catch {
                    $callError = $_.Exception.Message
                }
                return [pscustomobject]@{
                    Result   = $callResult
                    HitCount = $script:BRAVOSelfTestReparseProviderErrorHitCount
                    Error    = $callError
                }
            } $Sentinel $ProbePath
        }

        $reparseProviderErrorProductionModule = New-BRAVOSelfTestRuntimeModule `
            -SourceText $dataRestoreRuntimeTextForTests `
            -FunctionNames @('Test-BRAVODataRestorePathHasReparseAncestor')
        & $reparseProviderErrorProductionModule $reparseProviderErrorStubInstaller
        $reparseProviderErrorProductionResult = & $reparseProviderErrorInvoke $reparseProviderErrorProductionModule $reparseProviderErrorSentinel $reparseProviderErrorProbePath

        Test-BRAVOCondition `
            -Condition (
                $reparseProviderErrorProductionResult.Result -eq $true -and
                $reparseProviderErrorProductionResult.HitCount -eq 1
            ) `
            -Name "DataRestore/ReparseAncestorProviderErrorFailsClosed" `
            -Failure "Test-BRAVODataRestorePathHasReparseAncestor має fail-closed повертати `$true, коли Test-Path на НАЯВНОМУ предкові піднімає провайдерну помилку (симульовано non-terminating помилку, що стає термінальною через -ErrorAction Stop); отримано Result=$($reparseProviderErrorProductionResult.Result), HitCount=$($reparseProviderErrorProductionResult.HitCount), Error='$($reparseProviderErrorProductionResult.Error)'"

        $reparseProviderErrorMutatedModule = New-BRAVOSelfTestRuntimeModule `
            -SourceText $reparseProviderErrorMutatedText `
            -FunctionNames @('Test-BRAVODataRestorePathHasReparseAncestor')
        & $reparseProviderErrorMutatedModule $reparseProviderErrorStubInstaller
        $reparseProviderErrorMutatedResult = & $reparseProviderErrorInvoke $reparseProviderErrorMutatedModule $reparseProviderErrorSentinel $reparseProviderErrorProbePath

        Test-BRAVOCondition `
            -Condition (
                $reparseProviderErrorMutatedResult.Result -eq $false -and
                $reparseProviderErrorMutatedResult.HitCount -eq 1
            ) `
            -Name "DataRestore/ReparseAncestorProviderErrorMutationIsCaught" `
            -Failure "Мутаційна перевірка (#357): видалення -ErrorAction Stop з Test-Path усередині Test-BRAVODataRestorePathHasReparseAncestor має перетворювати провайдерну помилку на нетермінальну, через що цикл мовчки піднімається вище і небезпечний шлях помилково приймається (Result=`$false); отримано Result=$($reparseProviderErrorMutatedResult.Result), HitCount=$($reparseProviderErrorMutatedResult.HitCount) — якщо це не так, тест вакуумний і не ловить цю мутацію"
    } finally {
        # Прибрати нашу матеріалізовану Test-BRAVODataRestorePathHasReparseAncestor
        # з глобального Function:-drive негайно (ownership-aware — зачіпає
        # лише наші два модулі), щоб наступні DataRestore-секції в тому ж
        # suite не отримали mutated-версію замість справжньої.
        Clear-BRAVOSelfTestOwnedRuntimeModules -StartIndex $reparseProviderErrorOwnedStartIndex
        if (Test-Path -LiteralPath $reparseProviderErrorRoot) {
            Remove-Item -LiteralPath $reparseProviderErrorRoot -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    # --- 6.22. Служба, чий знімок мав WasRunning=$false (Stopped/
    # StartPending), але яка встигла перейти у нестабільний стан ДО
    # виклику зупинки (гонитва зі знімком), усе одно має бути зупинена;
    # неможливість зупинити (stuck) має провалювати
    # Stop-BRAVODataRestoreServices; фінальний бар'єр
    # Test-BRAVODataRestoreServicesAllStopped має бачити той самий
    # поточний стан. -----------------------------------------------------
    $serviceStopInvoke = {
        param($Module, $Snapshot, $StopTimeout, $PollInterval)
        & $Module {
            param($snap, $stopT, $poll)
            Stop-BRAVODataRestoreServices -Snapshot $snap -StopTimeoutSeconds $stopT -PollIntervalSeconds $poll
        } $Snapshot $StopTimeout $PollInterval
    }
    $serviceBarrierInvoke = {
        param($Module, $Snapshot)
        & $Module { param($snap) Test-BRAVODataRestoreServicesAllStopped -Snapshot $snap } $Snapshot
    }
    $serviceSetStateInvoke = {
        param($Module, $Name, $Status)
        & $Module { param($n, $st) Set-BRAVOSelfTestServiceState -Name $n -Status $st } $Name $Status
    }
    $serviceSetStuckInvoke = {
        param($Module, $Name, $Stuck)
        & $Module { param($n, $s) Set-BRAVOSelfTestServiceStuck -Name $n -Stuck $s } $Name $Stuck
    }

    # Сценарій A: WasRunning=$true (Running на знімку) -> зупиняється, як і раніше.
    [void](& $serviceSetStateInvoke $dataRestoreModule 'SVC_RUNNING' 'Running')
    $snapshotRunning = @([pscustomobject]@{ Key = 'A'; Name = 'SVC_RUNNING'; Managed = $true; WasRunning = $true; KillProcesses = @() })
    $failuresRunning = & $serviceStopInvoke $dataRestoreModule $snapshotRunning 5 1

    # Сценарій B: WasRunning=$false (Stopped на знімку), АЛЕ фактичний
    # поточний стан на момент зупинки — Running (гонитва зі знімком).
    [void](& $serviceSetStateInvoke $dataRestoreModule 'SVC_RACE' 'Running')
    $snapshotRace = @([pscustomobject]@{ Key = 'B'; Name = 'SVC_RACE'; Managed = $true; WasRunning = $false; KillProcesses = @() })
    $failuresRace = & $serviceStopInvoke $dataRestoreModule $snapshotRace 5 1
    $barrierAfterRace = & $serviceBarrierInvoke $dataRestoreModule $snapshotRace

    # Сценарій C: Managed=$true, WasRunning=$false, поточний стан уже
    # Stopped -> без помилок, бар'єр проходить.
    [void](& $serviceSetStateInvoke $dataRestoreModule 'SVC_ALREADY_STOPPED' 'Stopped')
    $snapshotAlreadyStopped = @([pscustomobject]@{ Key = 'C'; Name = 'SVC_ALREADY_STOPPED'; Managed = $true; WasRunning = $false; KillProcesses = @() })
    $failuresAlreadyStopped = & $serviceStopInvoke $dataRestoreModule $snapshotAlreadyStopped 5 1
    $barrierAlreadyStopped = & $serviceBarrierInvoke $dataRestoreModule $snapshotAlreadyStopped

    # Сценарій D: StartPending на знімку (WasRunning=$false), фактичний
    # стан StartPending і НЕ переходить у Stopped (stuck) ->
    # Stop-BRAVODataRestoreServices повертає помилку, фінальний бар'єр теж
    # бачить небезпечний стан.
    [void](& $serviceSetStateInvoke $dataRestoreModule 'SVC_STUCK' 'StartPending')
    [void](& $serviceSetStuckInvoke $dataRestoreModule 'SVC_STUCK' $true)
    $snapshotStuck = @([pscustomobject]@{ Key = 'D'; Name = 'SVC_STUCK'; Managed = $true; WasRunning = $false; KillProcesses = @() })
    $failuresStuck = & $serviceStopInvoke $dataRestoreModule $snapshotStuck 1 1
    $barrierStuck = & $serviceBarrierInvoke $dataRestoreModule $snapshotStuck

    Test-BRAVOCondition `
        -Condition (
            @($failuresRunning).Count -eq 0 -and
            @($failuresRace).Count -eq 0 -and
            @($barrierAfterRace).Count -eq 0 -and
            @($failuresAlreadyStopped).Count -eq 0 -and
            @($barrierAlreadyStopped).Count -eq 0 -and
            @($failuresStuck).Count -gt 0 -and
            @($barrierStuck).Count -gt 0
        ) `
        -Name "DataRestore/StopServicesReevaluatesCurrentStateNotSnapshotIntent" `
        -Failure "Stop-BRAVODataRestoreServices має зупиняти КОЖНУ керовану службу, чий ПОТОЧНИЙ стан відмінний від Stopped, незалежно від WasRunning знімка (гонитва зі знімком), і повертати помилку, якщо службу не вдалось перевести у Stopped; фінальний бар'єр Test-BRAVODataRestoreServicesAllStopped має відображати той самий поточний стан"

    # --- 6.23a. Елевований дочірній процес: GenerationId з впровадженим
    # перемикачем МУСИТЬ провалювати той самий канонічний
    # Test-BRAVODataRestoreGenerationIdFormat, що застосовується скрізь
    # інде — це і є перевірка "ДО елевації" з правильним значенням. -----
    $elevationGenIdInjectedForce = & $dataRestoreModule { Test-BRAVODataRestoreGenerationIdFormat -GenerationId '20260815_120000 -Force' }
    $elevationGenIdInjectedSkipHealth = & $dataRestoreModule { Test-BRAVODataRestoreGenerationIdFormat -GenerationId '20260815_120000 -SkipHealthCheck' }
    $elevationGenIdValid = & $dataRestoreModule { Test-BRAVODataRestoreGenerationIdFormat -GenerationId '20260815_120000' }
    Test-BRAVOCondition `
        -Condition (
            -not $elevationGenIdInjectedForce -and
            -not $elevationGenIdInjectedSkipHealth -and
            $elevationGenIdValid
        ) `
        -Name "DataRestore/ElevationGenerationIdInjectionRejected" `
        -Failure "GenerationId з впровадженим перемикачем ('20260815_120000 -Force' чи '...-SkipHealthCheck') має провалювати Test-BRAVODataRestoreGenerationIdFormat — той самий канонічний контракт, що застосовується ДО елевації; валідний '20260815_120000' має проходити"

    # --- 6.23b. Ordering: канонічна перевірка формату МУСИТЬ виконуватись
    # ДО побудови $elevatedArguments і Start-Process — інакше рядок уже
    # розщепив би CreateProcess дочірнього процесу до моменту перевірки. --
    $elevationValidationIndex = $dataRestoreRuntimeTextForTests.IndexOf('-not (Test-BRAVODataRestoreGenerationIdFormat -GenerationId $GenerationId)) {')
    $elevationArgumentsBuildIndex = $dataRestoreRuntimeTextForTests.IndexOf('$elevatedArguments = @(')
    $elevationStartProcessIndex = $dataRestoreRuntimeTextForTests.IndexOf('Start-Process powershell.exe -ArgumentList $elevatedArguments -Verb RunAs')
    Test-BRAVOCondition `
        -Condition (
            $elevationValidationIndex -gt 0 -and
            $elevationArgumentsBuildIndex -gt $elevationValidationIndex -and
            $elevationStartProcessIndex -gt $elevationArgumentsBuildIndex
        ) `
        -Name "DataRestore/ElevationValidatesGenerationIdBeforeBuildingArguments" `
        -Failure "-GenerationId має валідуватись Test-BRAVODataRestoreGenerationIdFormat ДО побудови `$elevatedArguments і ДО Start-Process -Verb RunAs — перевірка ПІСЛЯ елевації вже не бачить впровадженого вмісту, бо рядок уже розщепив CreateProcess дочірнього процесу"

    # --- 6.23c. ConvertTo-BRAVODataRestoreElevationArgument: кожне
    # значення стає РІВНО одним елементом командного рядка (Win32/
    # CommandLineToArgvW round-trip правило) незалежно від вмісту. -------
    $elevationArgSpace = & $dataRestoreModule { ConvertTo-BRAVODataRestoreElevationArgument -Value '20260815_120000 -Force' }
    $elevationArgPath = & $dataRestoreModule { ConvertTo-BRAVODataRestoreElevationArgument -Value 'C:\Program Files\BRAVO' }
    $elevationArgTrailingBackslash = & $dataRestoreModule { ConvertTo-BRAVODataRestoreElevationArgument -Value 'C:\Program Files\BRAVO\' }
    $elevationArgEmbeddedQuote = & $dataRestoreModule { ConvertTo-BRAVODataRestoreElevationArgument -Value 'C:\evil"desc' }
    Test-BRAVOCondition `
        -Condition (
            $elevationArgSpace -ceq '"20260815_120000 -Force"' -and
            $elevationArgPath -ceq '"C:\Program Files\BRAVO"' -and
            $elevationArgTrailingBackslash -ceq '"C:\Program Files\BRAVO\\"' -and
            $elevationArgEmbeddedQuote -ceq '"C:\evil\"desc"'
        ) `
        -Name "DataRestore/ElevationArgumentQuotingIsSingleTokenSafe" `
        -Failure "ConvertTo-BRAVODataRestoreElevationArgument має обгортати значення в лапки за Win32/CommandLineToArgvW правилом (подвоєння trailing backslash перед закриваючою лапкою, екранування вбудованих лапок) — значення з пробілом (напр. впроваджений перемикач) має ставати РІВНО одним дочірнім аргументом, а не розщеплюватись на кілька"

    # --- 6.23d. Кожне forwarded-значення (GenerationId, TargetPath,
    # StagingPath, ConfigPath, EntryScriptPath) проходить через той самий
    # канонічний ConvertTo-BRAVODataRestoreElevationArgument. -------------
    Test-BRAVOCondition `
        -Condition (
            $dataRestoreRuntimeTextForTests.Contains('(ConvertTo-BRAVODataRestoreElevationArgument -Value $EntryScriptPath)') -and
            $dataRestoreRuntimeTextForTests.Contains('(ConvertTo-BRAVODataRestoreElevationArgument -Value $GenerationId)') -and
            $dataRestoreRuntimeTextForTests.Contains('(ConvertTo-BRAVODataRestoreElevationArgument -Value $TargetPath)') -and
            $dataRestoreRuntimeTextForTests.Contains('(ConvertTo-BRAVODataRestoreElevationArgument -Value $StagingPath)') -and
            $dataRestoreRuntimeTextForTests.Contains('(ConvertTo-BRAVODataRestoreElevationArgument -Value $ConfigPath)')
        ) `
        -Name "DataRestore/ElevationForwardsEveryValueThroughCanonicalQuoting" `
        -Failure "Усі значення, що форвардяться елевованому дочірньому процесу (EntryScriptPath/GenerationId/TargetPath/StagingPath/ConfigPath), мають проходити через один канонічний ConvertTo-BRAVODataRestoreElevationArgument — без цього одне значення могло б стати кількома child-аргументами"

    # --- 6.24. MinimumFreeSpaceGB: 0/позитивне приймається;
    # від'ємне/NaN/+Inf/-Inf/непарсиме відхиляється. ----------------------
    $freeSpaceGbZero = [double]0
    $minFreeGbZeroOk = & $dataRestoreModule { param($v) $out = [double]0; $r = Test-BRAVODataRestoreMinimumFreeSpaceGB -Value $v -ValidatedGigabytes ([ref]$out); [pscustomobject]@{ Result = $r; Validated = $out } } 0
    $minFreeGbPositiveOk = & $dataRestoreModule { param($v) $out = [double]0; $r = Test-BRAVODataRestoreMinimumFreeSpaceGB -Value $v -ValidatedGigabytes ([ref]$out); [pscustomobject]@{ Result = $r; Validated = $out } } 20
    $minFreeGbNegativeRejected = & $dataRestoreModule { param($v) $out = [double]0; Test-BRAVODataRestoreMinimumFreeSpaceGB -Value $v -ValidatedGigabytes ([ref]$out) } (-100)
    $minFreeGbNaNRejected = & $dataRestoreModule { param($v) $out = [double]0; Test-BRAVODataRestoreMinimumFreeSpaceGB -Value $v -ValidatedGigabytes ([ref]$out) } ([double]::NaN)
    $minFreeGbPositiveInfinityRejected = & $dataRestoreModule { param($v) $out = [double]0; Test-BRAVODataRestoreMinimumFreeSpaceGB -Value $v -ValidatedGigabytes ([ref]$out) } ([double]::PositiveInfinity)
    $minFreeGbNegativeInfinityRejected = & $dataRestoreModule { param($v) $out = [double]0; Test-BRAVODataRestoreMinimumFreeSpaceGB -Value $v -ValidatedGigabytes ([ref]$out) } ([double]::NegativeInfinity)
    $minFreeGbUnparseableRejected = & $dataRestoreModule { param($v) $out = [double]0; Test-BRAVODataRestoreMinimumFreeSpaceGB -Value $v -ValidatedGigabytes ([ref]$out) } 'not-a-number'
    Test-BRAVOCondition `
        -Condition (
            $minFreeGbZeroOk.Result -eq $true -and $minFreeGbZeroOk.Validated -eq 0 -and
            $minFreeGbPositiveOk.Result -eq $true -and $minFreeGbPositiveOk.Validated -eq 20 -and
            -not $minFreeGbNegativeRejected -and
            -not $minFreeGbNaNRejected -and
            -not $minFreeGbPositiveInfinityRejected -and
            -not $minFreeGbNegativeInfinityRejected -and
            -not $minFreeGbUnparseableRejected
        ) `
        -Name "DataRestore/MinimumFreeSpaceGBRejectsNegativeNonFiniteValues" `
        -Failure "Test-BRAVODataRestoreMinimumFreeSpaceGB має приймати 0 і додатні значення, і відхиляти від'ємні, NaN, +Infinity, -Infinity та непарсимі значення — інакше free-space preflight міг би хибно пройти з від'ємним резервом"

    # ================================================================
    # Sixth restore safety review (PR #40): 7 нових findings (2 P1, 5 P2)
    # понад попередні 30. Усі тести нижче — детерміновані, ізольовані;
    # служби/процеси симулюються стаб-функціями всередині того самого
    # $dataRestoreModule — жодна реальна служба/процес/UAC/SFTP не
    # використовується.
    # ================================================================

    # --- 6.25a. InPlace live-джерело, що фізично є junction (чи має
    # reparse-предка), має відхилятись планом — той самий канонічний
    # Test-BRAVODataRestorePathHasReparseAncestor, що вже захищає
    # OutOfPlace/staging. -------------------------------------------------
    $inPlaceReparseTestRoot = Join-Path ([IO.Path]::GetTempPath()) ("BRAVO_DATA_RESTORE_INPLACE_REPARSE_{0}" -f [guid]::NewGuid().ToString('N'))
    try {
        $inPlaceReparseBackupRoot = Join-Path $inPlaceReparseTestRoot 'BACKUP'
        $inPlaceReparseRuntimeRoot = Join-Path $inPlaceReparseTestRoot 'RUNTIME'
        $inPlaceReparseStagingRoot = Join-Path $inPlaceReparseBackupRoot 'RESTORE_STAGING'
        $inPlaceReparseRealBlog = Join-Path $inPlaceReparseTestRoot 'REAL\BLOG'
        $inPlaceReparseSafeModel = Join-Path $inPlaceReparseTestRoot 'SAFE\MODEL'
        foreach ($inPlaceReparseDirectory in @($inPlaceReparseBackupRoot, $inPlaceReparseRuntimeRoot, $inPlaceReparseStagingRoot, $inPlaceReparseRealBlog, $inPlaceReparseSafeModel)) {
            [void][IO.Directory]::CreateDirectory($inPlaceReparseDirectory)
        }
        $inPlaceReparseLink = Join-Path $inPlaceReparseTestRoot 'MODEL_LINK'
        [void](New-Item -ItemType Junction -Path $inPlaceReparseLink -Target $inPlaceReparseRealBlog -ErrorAction Stop)

        $inPlacePlanInvoke = {
            param($Module, $Definitions, $Backup, $Runtime, $Staging)
            & $Module {
                param($d, $b, $r, $s)
                Get-BRAVODataRestorePlan `
                    -ComponentTypes @('MODEL') `
                    -RestoreMode 'InPlace' `
                    -RequestedTargetPath '' `
                    -BackupRoot $b `
                    -RuntimeRootPath $r `
                    -StagingRoot $s `
                    -ArchiveDefinitions $d `
                    -RunStamp '20260816_100000'
            } $Definitions $Backup $Runtime $Staging
        }

        $reparseDefinitions = @([pscustomobject]@{ Type = 'MODEL'; Source = (Join-Path $inPlaceReparseLink 'model.gdb') })
        $reparsePlanResult = & $inPlacePlanInvoke $dataRestoreModule $reparseDefinitions $inPlaceReparseBackupRoot $inPlaceReparseRuntimeRoot $inPlaceReparseStagingRoot

        $safeDefinitions = @([pscustomobject]@{ Type = 'MODEL'; Source = (Join-Path $inPlaceReparseSafeModel 'model.gdb') })
        $safePlanResult = & $inPlacePlanInvoke $dataRestoreModule $safeDefinitions $inPlaceReparseBackupRoot $inPlaceReparseRuntimeRoot $inPlaceReparseStagingRoot

        Test-BRAVOCondition `
            -Condition (
                -not $reparsePlanResult.Success -and
                $safePlanResult.Success
            ) `
            -Name "DataRestore/InPlacePlanRejectsReparseAliasedLiveSource" `
            -Failure "Get-BRAVODataRestorePlan (InPlace) має відхиляти обране live-джерело, що фізично є junction/symlink (чи має reparse-предка) — лексичні Test-BRAVODataRestorePathEquals/-PathWithin не бачать, що такий шлях реально веде в інший захищений каталог; звичайне фізичне джерело має проходити"
    } finally {
        if (Test-Path -LiteralPath $inPlaceReparseTestRoot) {
            Remove-Item -LiteralPath $inPlaceReparseTestRoot -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    # --- 6.25b. Ordering: staging-preflight для -ListGenerations -Source
    # SFTP МУСИТЬ виконуватись ДО створення "_list_<guid>", і той самий
    # live-source map, обчислений один раз, використовується і тут, і
    # пізніше нормальним SFTP-потоком (без дублювання виведення). ---------
    $dataRestoreStagingLiveSourcesIndex = $dataRestoreRuntimeTextForTests.IndexOf('$dataRestoreStagingLiveSources = Get-BRAVODataRestoreLiveSourceMap')
    $listModeHeaderIndex = $dataRestoreRuntimeTextForTests.IndexOf('РЕЖИМ ПЕРЕГЛЯДУ')
    $listStagingSafetyCallIndex = $dataRestoreRuntimeTextForTests.IndexOf('$listStagingSafety = Test-BRAVODataRestoreStagingSafe')
    $listStagingDirectoryCreateIndex = $dataRestoreRuntimeTextForTests.IndexOf('$listStagingDirectory = Join-Path')
    $normalStagingSafetyCallIndex = $dataRestoreRuntimeTextForTests.IndexOf('$stagingSafety = Test-BRAVODataRestoreStagingSafe')
    Test-BRAVOCondition `
        -Condition (
            $dataRestoreStagingLiveSourcesIndex -gt 0 -and
            $listModeHeaderIndex -gt $dataRestoreStagingLiveSourcesIndex -and
            $listStagingSafetyCallIndex -gt $listModeHeaderIndex -and
            $listStagingDirectoryCreateIndex -gt $listStagingSafetyCallIndex -and
            $normalStagingSafetyCallIndex -gt $listStagingDirectoryCreateIndex
        ) `
        -Name "DataRestore/ListGenerationsSftpAppliesStagingSafetyBeforeListDirectory" `
        -Failure "-ListGenerations -Source SFTP має викликати Test-BRAVODataRestoreStagingSafe ДО створення _list_<guid> — той самий live-source map (Get-BRAVODataRestoreLiveSourceMap), обчислений один раз РАНІШЕ за режим перегляду, має повторно використовуватись і нормальним SFTP restore-потоком нижче, без дублювання виведення"

    # --- 6.25c. Атомарне володіння новим OutOfPlace TargetRoot: без
    # -Force New-Item провалюється, якщо каталог з'явився паралельно —
    # $createdTargetRoot встановлюється в true ЛИШЕ після підтвердженого
    # створення, а не мовчазного прийняття чужого каталогу. ----------------
    Test-BRAVOCondition `
        -Condition (
            $dataRestoreRuntimeTextForTests.Contains('[void](New-Item -ItemType Directory -Path $restorePlan.TargetRoot -ErrorAction Stop)') -and
            -not $dataRestoreRuntimeTextForTests.Contains('New-Item -ItemType Directory -Path $restorePlan.TargetRoot -Force') -and
            $dataRestoreRuntimeTextForTests.Contains('Stop-BRAVODataRestoreRun -Category RestoreFailed -Reason "ціль out-of-place кореня з''явилася між плануванням і створенням (не створено цим прогоном)') -and
            ($dataRestoreRuntimeTextForTests.IndexOf('$createdTargetRoot = $true', $dataRestoreRuntimeTextForTests.IndexOf('[void](New-Item -ItemType Directory -Path $restorePlan.TargetRoot -ErrorAction Stop)'))) -gt 0
        ) `
        -Name "DataRestore/OutOfPlaceTargetRootCreationIsRaceSafe" `
        -Failure "Створення нового OutOfPlace TargetRoot має відбуватись БЕЗ -Force (щоб New-Item провалився, якщо каталог з'явився паралельно між Test-Path і цим викликом) і абортувати через Stop-BRAVODataRestoreRun замість мовчазного прийняття чужого каталогу як `$createdTargetRoot=true"

    # --- 6.26a. Invoke-BRAVODataRestoreQuiescence: configured KillProcesses
    # завершуються НЕЗАЛЕЖНО від того, чи пов'язана служба вже Stopped. ----
    $quiescenceSetStateInvoke = {
        param($Module, $Name, $Status)
        & $Module { param($n, $st) Set-BRAVOSelfTestServiceState -Name $n -Status $st } $Name $Status
    }
    $quiescenceSetProcessInvoke = {
        param($Module, $Name, $Running)
        & $Module { param($n, $r) Set-BRAVOSelfTestProcessRunning -Name $n -Running $r } $Name $Running
    }
    $quiescenceSetUnkillableInvoke = {
        param($Module, $Name, $Unkillable)
        & $Module { param($n, $u) Set-BRAVOSelfTestProcessUnkillable -Name $n -Unkillable $u } $Name $Unkillable
    }
    $quiescenceProcessRunningInvoke = {
        param($Module, $Name)
        & $Module { param($n) [bool](Get-Process -Name $n -ErrorAction SilentlyContinue) } $Name
    }
    $quiescenceInvoke = {
        param($Module, $Snapshot, $StopTimeout, $PollInterval)
        & $Module {
            param($snap, $stopT, $poll)
            Invoke-BRAVODataRestoreQuiescence -Snapshot $snap -StopTimeoutSeconds $stopT -PollIntervalSeconds $poll
        } $Snapshot $StopTimeout $PollInterval
    }

    # A: служба вже Stopped, orphan-процес живий -> процес завершується
    # навіть без потреби зупиняти службу.
    [void](& $quiescenceSetStateInvoke $dataRestoreModule 'SVC_Q_A' 'Stopped')
    [void](& $quiescenceSetProcessInvoke $dataRestoreModule 'Bis_Q_A' $true)
    $snapshotQA = @([pscustomobject]@{ Key = 'A'; Name = 'SVC_Q_A'; Managed = $true; WasRunning = $false; KillProcesses = @('Bis_Q_A') })
    $failuresQA = & $quiescenceInvoke $dataRestoreModule $snapshotQA 5 1
    $processStillRunningQA = & $quiescenceProcessRunningInvoke $dataRestoreModule 'Bis_Q_A'

    # B: служба Running + процес живий -> обидва приводяться в тишу.
    [void](& $quiescenceSetStateInvoke $dataRestoreModule 'SVC_Q_B' 'Running')
    [void](& $quiescenceSetProcessInvoke $dataRestoreModule 'Bis_Q_B' $true)
    $snapshotQB = @([pscustomobject]@{ Key = 'B'; Name = 'SVC_Q_B'; Managed = $true; WasRunning = $true; KillProcesses = @('Bis_Q_B') })
    $failuresQB = & $quiescenceInvoke $dataRestoreModule $snapshotQB 5 1
    $processStillRunningQB = & $quiescenceProcessRunningInvoke $dataRestoreModule 'Bis_Q_B'

    # C: процес неможливо завершити (симуляція) -> Invoke-BRAVODataRestoreQuiescence
    # має провалитись через фінальний бар'єр, навіть якщо служба в нормі.
    [void](& $quiescenceSetStateInvoke $dataRestoreModule 'SVC_Q_C' 'Stopped')
    [void](& $quiescenceSetProcessInvoke $dataRestoreModule 'Bis_Q_C' $true)
    [void](& $quiescenceSetUnkillableInvoke $dataRestoreModule 'Bis_Q_C' $true)
    $snapshotQC = @([pscustomobject]@{ Key = 'C'; Name = 'SVC_Q_C'; Managed = $true; WasRunning = $false; KillProcesses = @('Bis_Q_C') })
    $failuresQC = & $quiescenceInvoke $dataRestoreModule $snapshotQC 1 1

    Test-BRAVOCondition `
        -Condition (
            @($failuresQA).Count -eq 0 -and -not $processStillRunningQA -and
            @($failuresQB).Count -eq 0 -and -not $processStillRunningQB -and
            @($failuresQC).Count -gt 0
        ) `
        -Name "DataRestore/QuiescenceTerminatesLingeringProcessesIndependentOfServiceState" `
        -Failure "Invoke-BRAVODataRestoreQuiescence (через Stop-BRAVODataRestoreServices) має завершувати configured KillProcesses незалежно від того, чи пов'язана служба вже Stopped — orphan-процес не зникає разом зі станом 'Stopped'; процес, що неможливо завершити, має провалювати фінальний бар'єр"

    # --- 6.26b. Ordering: Invoke-BRAVODataRestoreQuiescence МУСИТЬ
    # викликатись ВСЕРЕДИНІ циклу foreach по компонентах, безпосередньо
    # перед move-aside КОЖНОГО компонента — не лише один раз перед усією
    # транзакцією. -----------------------------------------------------
    $componentForeachIndex = $dataRestoreRuntimeTextForTests.IndexOf('foreach ($planComponent in $restorePlan.Components) {')
    $perComponentQuiescenceCallIndex = $dataRestoreRuntimeTextForTests.IndexOf('$componentQuiescenceFailures = Invoke-BRAVODataRestoreQuiescence', $componentForeachIndex)
    $moveAsideCallIndexInLoop = $dataRestoreRuntimeTextForTests.IndexOf('$moveAsideResult = Invoke-BRAVODataRestoreMoveAside', $componentForeachIndex)
    Test-BRAVOCondition `
        -Condition (
            $componentForeachIndex -gt 0 -and
            $perComponentQuiescenceCallIndex -gt $componentForeachIndex -and
            $moveAsideCallIndexInLoop -gt $perComponentQuiescenceCallIndex
        ) `
        -Name "DataRestore/QuiescenceReestablishedInsideComponentLoopBeforeMoveAside" `
        -Failure "Invoke-BRAVODataRestoreQuiescence має викликатись ВСЕРЕДИНІ циклу foreach по компонентах, безпосередньо перед Invoke-BRAVODataRestoreMoveAside КОЖНОГО компонента — не лише один раз перед усією транзакцією, інакше довга MODEL-екстракція лишає вікно для перезапуску служби/процесу перед BLOG/BRAVOEXCH"

    # --- 6.27. Operation lock: провал запису метаданих (SetLength/Write/
    # Flush) має звільнити відкритий $stream ДО того, як зовнішній catch
    # поверне Success=false — інакше machine-wide lock лишився б захопленим
    # до непередбачуваного GC. -------------------------------------------
    $lockDisposeSetupIndex = $dataRestoreRuntimeTextForTests.IndexOf('Від цього моменту $stream належить ЦІЙ функції')
    $lockDisposeWriteIndex = $dataRestoreRuntimeTextForTests.IndexOf('$stream.SetLength(0)', $lockDisposeSetupIndex)
    $lockDisposeCallIndex = $dataRestoreRuntimeTextForTests.IndexOf('$stream.Dispose()', $lockDisposeWriteIndex)
    $lockDisposeSuccessReturnIndex = $dataRestoreRuntimeTextForTests.IndexOf('Success = $true', $lockDisposeCallIndex)
    Test-BRAVOCondition `
        -Condition (
            $lockDisposeSetupIndex -gt 0 -and
            $lockDisposeWriteIndex -gt $lockDisposeSetupIndex -and
            $lockDisposeCallIndex -gt $lockDisposeWriteIndex -and
            $lockDisposeSuccessReturnIndex -gt $lockDisposeCallIndex
        ) `
        -Name "DataRestore/OperationLockDisposesStreamOnMetadataWriteFailure" `
        -Failure "Enter-BRAVODataRestoreOperationLock має обгортати SetLength/Write/Flush у try/catch, що викликає `$stream.Dispose() ПЕРЕД success-return-ом (і перед виходом у зовнішній catch) — інакше провал запису метаданих лишає machine-wide lock захопленим до непередбачуваного GC"

    # --- 6.28. Local -ListGenerations не повинен показувати JSON-only
    # generationId як звичайного selectable candidate, коли filename-
    # identity не збігається — той самий контракт, що вже застосовує SFTP-
    # перегляд, через канонічний Get-BRAVOBackupManifestFilenameGenerationId
    # (BRAVO.ArchiveHelpers, без дублювання regex у DataRestore). --------
    Import-Module -Name (Join-Path $root "modules\BRAVO.ArchiveHelpers\BRAVO.ArchiveHelpers.psd1") -Force -ErrorAction Stop
    $localIdentityTestRoot = Join-Path ([IO.Path]::GetTempPath()) ("BRAVO_DATA_RESTORE_LOCAL_IDENTITY_{0}" -f [guid]::NewGuid().ToString('N'))
    try {
        [void][IO.Directory]::CreateDirectory($localIdentityTestRoot)
        $matchName = 'BRAVO_BACKUP_20260810_100000.json'
        [IO.File]::WriteAllText(
            (Join-Path $localIdentityTestRoot $matchName),
            (@{ generationId = '20260810_100000'; status = 'COMPLETE' } | ConvertTo-Json -Compress))
        $mismatchName = 'BRAVO_BACKUP_20260811_100000.json'
        [IO.File]::WriteAllText(
            (Join-Path $localIdentityTestRoot $mismatchName),
            (@{ generationId = '20260812_999999'; status = 'COMPLETE' } | ConvertTo-Json -Compress))

        $localIdentityCandidates = @(& $dataRestoreModule {
            param($backupRoot)
            Get-BRAVODataRestoreGenerationCandidates -BackupRoot $backupRoot -Limit 25
        } $localIdentityTestRoot)

        $matchCandidate = @($localIdentityCandidates | Where-Object { [string]$_.GenerationId -eq '20260810_100000' })
        $mismatchCandidate = @($localIdentityCandidates | Where-Object { ([string]$_.GenerationId) -match 'НЕЗБІЖНІСТЬ' })

        Test-BRAVOCondition `
            -Condition (
                $matchCandidate.Count -eq 1 -and
                $mismatchCandidate.Count -eq 1 -and
                ([string]$mismatchCandidate[0].GenerationId).Contains('20260812_999999')
            ) `
            -Name "DataRestore/LocalListingFlagsFilenameJsonIdentityMismatch" `
            -Failure "Get-BRAVODataRestoreGenerationCandidates має явно позначати кандидата, чий filename generationId (канонічний Get-BRAVOBackupManifestFilenameGenerationId) не збігається з JSON generationId, а не показувати JSON-значення як звичайний selectable candidate; коректний збіг має відображатись нормально"
    } finally {
        Remove-Module -Name 'BRAVO.ArchiveHelpers' -Force -ErrorAction SilentlyContinue
        if (Test-Path -LiteralPath $localIdentityTestRoot) {
            Remove-Item -LiteralPath $localIdentityTestRoot -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    # ================================================================
    # Seventh restore safety review (PR #40 -> developer, post-merge round):
    # 7 нових findings (2 P1, 5 P2) понад попередні 37. Усі тести нижче —
    # детерміновані, ізольовані; служби/процеси симулюються стаб-функціями
    # всередині того самого $dataRestoreModule — жодна реальна служба/
    # процес/UAC/SFTP не використовується.
    # ================================================================

    # --- 7.1. P1: Managed-служба, яку неможливо опитати (null АБО throw),
    # МУСИТЬ трактуватись як провал тиші (fail-closed), а не мовчазний
    # "continue". ------------------------------------------------------
    $svcQueryInvoke = {
        param($Module, $Snapshot, $StopTimeout, $PollInterval)
        & $Module {
            param($snap, $stopT, $poll)
            Stop-BRAVODataRestoreServices -Snapshot $snap -StopTimeoutSeconds $stopT -PollIntervalSeconds $poll
        } $Snapshot $StopTimeout $PollInterval
    }
    $svcBarrierInvoke = {
        param($Module, $Snapshot)
        & $Module { param($snap) Test-BRAVODataRestoreServicesAllStopped -Snapshot $snap } $Snapshot
    }
    $svcQuiesceInvoke = {
        param($Module, $Snapshot, $StopTimeout, $PollInterval)
        & $Module {
            param($snap, $stopT, $poll)
            Invoke-BRAVODataRestoreQuiescence -Snapshot $snap -StopTimeoutSeconds $stopT -PollIntervalSeconds $poll
        } $Snapshot $StopTimeout $PollInterval
    }

    # A: Managed, служба взагалі невідома стабу (Get-Service -> null,
    # НІКОЛИ не викликався Set-BRAVOSelfTestServiceState) -> fail-closed.
    $snapshotUnknown = @([pscustomobject]@{ Key = 'A'; Name = 'SVC_UNKNOWN_Q7'; Managed = $true; WasRunning = $false; ShouldRestartAfterRestore = $false; KillProcesses = @() })
    $failuresUnknown = & $svcQueryInvoke $dataRestoreModule $snapshotUnknown 1 1
    $barrierUnknown = & $svcBarrierInvoke $dataRestoreModule $snapshotUnknown

    # B: Managed, запит кидає виняток (симуляція транзієнтної помилки SCM)
    # -> fail-closed так само, як і null.
    [void](& $dataRestoreModule { param($n, $t) Set-BRAVOSelfTestServiceQueryThrows -Name $n -Throws $t } 'SVC_THROWS_Q7' $true)
    $snapshotThrows = @([pscustomobject]@{ Key = 'B'; Name = 'SVC_THROWS_Q7'; Managed = $true; WasRunning = $false; ShouldRestartAfterRestore = $false; KillProcesses = @() })
    $failuresThrows = & $svcQueryInvoke $dataRestoreModule $snapshotThrows 1 1
    $barrierThrows = & $svcBarrierInvoke $dataRestoreModule $snapshotThrows

    # C: контроль — Managed, служба нормально Running -> досі зупиняється
    # (регресія: fail-closed для null/throw не повинен був зламати
    # звичайний happy-path зупинки).
    [void](& $dataRestoreModule { param($n, $s) Set-BRAVOSelfTestServiceState -Name $n -Status $s } 'SVC_NORMAL_Q7' 'Running')
    $snapshotNormal = @([pscustomobject]@{ Key = 'C'; Name = 'SVC_NORMAL_Q7'; Managed = $true; WasRunning = $true; ShouldRestartAfterRestore = $true; KillProcesses = @() })
    $failuresNormal = & $svcQueryInvoke $dataRestoreModule $snapshotNormal 5 1
    $barrierNormal = & $svcBarrierInvoke $dataRestoreModule $snapshotNormal

    # D: Unmanaged -> як і раніше, повністю ігнорується (жодного запиту).
    $snapshotUnmanaged = @([pscustomobject]@{ Key = 'D'; Name = 'SVC_UNMANAGED_Q7'; Managed = $false; WasRunning = $false; ShouldRestartAfterRestore = $false; KillProcesses = @() })
    $failuresUnmanaged = & $svcQueryInvoke $dataRestoreModule $snapshotUnmanaged 1 1
    $barrierUnmanaged = & $svcBarrierInvoke $dataRestoreModule $snapshotUnmanaged

    # E: той самий контракт через композитний Invoke-BRAVODataRestoreQuiescence
    # (per-component виклик у циклі) — throw теж має провалити композит.
    $quiesceThrowsFailures = & $svcQuiesceInvoke $dataRestoreModule $snapshotThrows 1 1

    Test-BRAVOCondition `
        -Condition (
            @($failuresUnknown).Count -gt 0 -and @($barrierUnknown).Count -gt 0 -and
            @($failuresThrows).Count -gt 0 -and @($barrierThrows).Count -gt 0 -and
            @($failuresNormal).Count -eq 0 -and @($barrierNormal).Count -eq 0 -and
            @($failuresUnmanaged).Count -eq 0 -and @($barrierUnmanaged).Count -eq 0 -and
            @($quiesceThrowsFailures).Count -gt 0
        ) `
        -Name "DataRestore/ManagedServiceQueryFailureFailsClosed" `
        -Failure "Stop-BRAVODataRestoreServices/Test-BRAVODataRestoreServicesAllStopped мають трактувати null АБО виняток від Get-Service для Managed-запису як провал тиші (unsafe/failure), а не мовчазний 'continue'; unmanaged-записи лишаються повністю ігнорованими, а нормальна Running-служба й далі зупиняється без помилок"
    } catch { Register-BRAVOSelfTestSectionFault -ErrorRecord $_ } finally { Complete-BRAVOSelfTestSection -Name 'DataRestore/InPlacePlanUsesCanonicalRestoreTargetWhenBackupSourceMissing' } }
    if (Enter-BRAVOSelfTestSection -Name 'DataRestore/RestoreServicesUsesRestartIntentNotLiteralWasRunning' -DependsOn 'DataRestore/PathGuardsFailClosed') { try {

    # --- 7.2a. P2: Restore-BRAVODataRestoreServices відновлює службу за
    # ShouldRestartAfterRestore (намір "працювати": Running АБО StartPending
    # на знімку), а НЕ за буквальним WasRunning — інакше служба, що на
    # знімку лише розпочала запуск (StartPending), назавжди лишалась би
    # Stopped. ------------------------------------------------------------
    $restoreInvoke = {
        param($Module, $Snapshot, $StartTimeout, $PollInterval)
        & $Module {
            param($snap, $startT, $poll)
            Restore-BRAVODataRestoreServices -Snapshot $snap -StartTimeoutSeconds $startT -PollIntervalSeconds $poll
        } $Snapshot $StartTimeout $PollInterval
    }
    $svcStatusInvoke = {
        param($Module, $Name)
        & $Module { param($n) $s = Get-Service -Name $n -ErrorAction SilentlyContinue; if ($null -eq $s) { $null } else { [string]$s.Status } } $Name
    }

    # Running на знімку -> ShouldRestartAfterRestore=true -> відновлюється.
    [void](& $dataRestoreModule { param($n, $s) Set-BRAVOSelfTestServiceState -Name $n -Status $s } 'SVC_RESTART_RUNNING' 'Stopped')
    $snapshotRestartRunning = @([pscustomobject]@{ Key = 'R1'; Name = 'SVC_RESTART_RUNNING'; Managed = $true; WasRunning = $true; ShouldRestartAfterRestore = $true; KillProcesses = @() })
    [void](& $restoreInvoke $dataRestoreModule $snapshotRestartRunning 5 1)
    $stateAfterRestartRunning = & $svcStatusInvoke $dataRestoreModule 'SVC_RESTART_RUNNING'

    # StartPending на знімку -> WasRunning=false, АЛЕ ShouldRestartAfterRestore=true
    # (StartPending = намір "працювати") -> МУСИТЬ відновитись.
    [void](& $dataRestoreModule { param($n, $s) Set-BRAVOSelfTestServiceState -Name $n -Status $s } 'SVC_RESTART_STARTPENDING' 'Stopped')
    $snapshotRestartStartPending = @([pscustomobject]@{ Key = 'R2'; Name = 'SVC_RESTART_STARTPENDING'; Managed = $true; WasRunning = $false; ShouldRestartAfterRestore = $true; KillProcesses = @() })
    [void](& $restoreInvoke $dataRestoreModule $snapshotRestartStartPending 5 1)
    $stateAfterRestartStartPending = & $svcStatusInvoke $dataRestoreModule 'SVC_RESTART_STARTPENDING'

    # Stopped на знімку -> WasRunning=false, ShouldRestartAfterRestore=false
    # -> лишається Stopped (не запускається).
    [void](& $dataRestoreModule { param($n, $s) Set-BRAVOSelfTestServiceState -Name $n -Status $s } 'SVC_RESTART_STOPPED' 'Stopped')
    $snapshotRestartStopped = @([pscustomobject]@{ Key = 'R3'; Name = 'SVC_RESTART_STOPPED'; Managed = $true; WasRunning = $false; ShouldRestartAfterRestore = $false; KillProcesses = @() })
    [void](& $restoreInvoke $dataRestoreModule $snapshotRestartStopped 5 1)
    $stateAfterRestartStopped = & $svcStatusInvoke $dataRestoreModule 'SVC_RESTART_STOPPED'

    Test-BRAVOCondition `
        -Condition (
            $stateAfterRestartRunning -eq 'Running' -and
            $stateAfterRestartStartPending -eq 'Running' -and
            $stateAfterRestartStopped -eq 'Stopped'
        ) `
        -Name "DataRestore/RestoreServicesUsesRestartIntentNotLiteralWasRunning" `
        -Failure "Restore-BRAVODataRestoreServices має відновлювати службу за ShouldRestartAfterRestore (намір 'працювати': Running або StartPending на знімку), а не за буквальним WasRunning — інакше служба, що лише розпочала запуск на момент знімка, назавжди лишається Stopped після відновлення"

    # --- 7.2b. Текстова перевірка політики мапування в
    # Get-BRAVODataRestoreServiceSnapshot: Running/StartPending -> true,
    # поле зберігається як ShouldRestartAfterRestore і саме воно (а не
    # WasRunning) використовується гейтом Restore-BRAVODataRestoreServices.
    Test-BRAVOCondition `
        -Condition (
            $dataRestoreRuntimeTextForTests.Contains("`$shouldRestartAfterRestore = (`$stateStatus -eq 'Running' -or `$stateStatus -eq 'StartPending')") -and
            $dataRestoreRuntimeTextForTests.Contains('ShouldRestartAfterRestore = $shouldRestartAfterRestore') -and
            $dataRestoreRuntimeTextForTests.Contains('-not $entry.Managed -or -not $entry.ShouldRestartAfterRestore')
        ) `
        -Name "DataRestore/ShouldRestartAfterRestorePolicyDocumentedAndUsed" `
        -Failure "Get-BRAVODataRestoreServiceSnapshot має обчислювати ShouldRestartAfterRestore як Running-АБО-StartPending, і саме це поле (не WasRunning) має гейтувати Restore-BRAVODataRestoreServices"

    # --- 7.3+7.6. P2: InPlace-ціль, що з'явилася ПІСЛЯ move-aside (чужий
    # каталог), НІКОЛИ не видаляється й не перезаписується під час
    # rollback; повідомлення про відновлення НЕ стверджує існування
    # prerestore-копії, якої не було (MoveAsidePerformed=false). ----------
    $undoOwnershipRoot = Join-Path ([IO.Path]::GetTempPath()) ("BRAVO_DATA_RESTORE_UNDO_OWNERSHIP_{0}" -f [guid]::NewGuid().ToString('N'))
    try {
        [void][IO.Directory]::CreateDirectory($undoOwnershipRoot)
        $undoInvoke = {
            param($Module, $Live, $Prerestore, $Performed, $CreatedByThisRun)
            & $Module {
                param($l, $p, $mp, $c)
                Undo-BRAVODataRestoreMoveAside -LiveDirectory $l -PrerestoreDirectory $p -MoveAsidePerformed $mp -TargetCreatedByThisRun $c
            } $Live $Prerestore $Performed $CreatedByThisRun
        }

        # A: TargetCreatedByThisRun=false, чужий каталог існує на місці
        # LiveDirectory (watchdog відновив після move-aside) — MUST NOT
        # delete/overwrite; rollback провалюється явним повідомленням.
        $foreignLive = Join-Path $undoOwnershipRoot 'MODEL_A'
        $foreignPrerestore = Join-Path $undoOwnershipRoot 'MODEL_A.prerestore_20260816_010000'
        [void][IO.Directory]::CreateDirectory($foreignLive)
        [IO.File]::WriteAllText((Join-Path $foreignLive 'foreign.txt'), 'not-ours')
        [void][IO.Directory]::CreateDirectory($foreignPrerestore)
        [IO.File]::WriteAllText((Join-Path $foreignPrerestore 'original.txt'), 'old')
        $undoForeign = & $undoInvoke $dataRestoreModule $foreignLive $foreignPrerestore $true $false
        $foreignStillIntact = (Test-Path -LiteralPath (Join-Path $foreignLive 'foreign.txt')) -and
            ([IO.File]::ReadAllText((Join-Path $foreignLive 'foreign.txt'))) -eq 'not-ours'
        $prerestoreUntouchedAfterForeign = Test-Path -LiteralPath (Join-Path $foreignPrerestore 'original.txt')

        # B: TargetCreatedByThisRun=true, звичайний власний частковий
        # результат — видаляється, prerestore переноситься назад (щасливий
        # шлях без регресії).
        $ownLive = Join-Path $undoOwnershipRoot 'MODEL_B'
        $ownPrerestore = Join-Path $undoOwnershipRoot 'MODEL_B.prerestore_20260816_010000'
        [void][IO.Directory]::CreateDirectory($ownLive)
        [IO.File]::WriteAllText((Join-Path $ownLive 'partial.txt'), 'partial')
        [void][IO.Directory]::CreateDirectory($ownPrerestore)
        [IO.File]::WriteAllText((Join-Path $ownPrerestore 'original.txt'), 'old')
        $undoOwn = & $undoInvoke $dataRestoreModule $ownLive $ownPrerestore $true $true
        $ownRestored = (Test-Path -LiteralPath (Join-Path $ownLive 'original.txt')) -and
            -not (Test-Path -LiteralPath $ownPrerestore)

        # C: MoveAsidePerformed=false (live був відсутній ще ДО прогону,
        # типовий disaster-сценарій для BRAVOEXCH) + подальший провал ->
        # повідомлення НЕ стверджує "дані збережені" і НЕ містить Rename-Item.
        $absentLive = Join-Path $undoOwnershipRoot 'BRAVOEXCH_C'
        $neverExistedPrerestore = Join-Path $undoOwnershipRoot 'BRAVOEXCH_C.prerestore_20260816_010000'
        # Чужий каталог на місці live -> Test-Path -PathType Container true,
        # TargetCreatedByThisRun=false -> внутрішній throw -> catch-гілка
        # повідомлення.
        [void][IO.Directory]::CreateDirectory($absentLive)
        [IO.File]::WriteAllText((Join-Path $absentLive 'foreign.txt'), 'not-ours')
        $undoNeverExisted = & $undoInvoke $dataRestoreModule $absentLive $neverExistedPrerestore $false $false

        Test-BRAVOCondition `
            -Condition (
                -not [bool]$undoForeign.Success -and
                ([string]$undoForeign.Error) -match 'не створював' -and
                $foreignStillIntact -and
                $prerestoreUntouchedAfterForeign -and
                [bool]$undoOwn.Success -and
                $ownRestored -and
                -not [bool]$undoNeverExisted.Success -and
                -not (([string]$undoNeverExisted.Error) -match 'Дані збережені') -and
                -not (([string]$undoNeverExisted.Error) -match 'Rename-Item') -and
                (([string]$undoNeverExisted.Error) -match 'був відсутній')
            ) `
            -Name "DataRestore/UndoMoveAsideRespectsOwnershipAndPrerestoreExistence" `
            -Failure "Undo-BRAVODataRestoreMoveAside НЕ повинен видаляти/перезаписувати каталог, якого цей прогін не створював (TargetCreatedByThisRun=false), і НЕ повинен стверджувати наявність prerestore-копії чи пропонувати Rename-Item на неіснуючий шлях, коли MoveAsidePerformed=false (live був відсутній ще до прогону); звичайний власний rollback (TargetCreatedByThisRun=true) має продовжувати працювати без регресії"
    } finally {
        if (Test-Path -LiteralPath $undoOwnershipRoot) {
            Remove-Item -LiteralPath $undoOwnershipRoot -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    # --- 7.3c. Текстова перевірка: InPlace-створення цілі в основному
    # pipeline тепер БЕЗ -Force, і $inPlaceTargetCreatedByThisRun
    # передається в Undo-BRAVODataRestoreMoveAside. ------------------------
    Test-BRAVOCondition `
        -Condition (
            -not $dataRestoreRuntimeTextForTests.Contains('New-Item -ItemType Directory -Path $planComponent.TargetDirectory -Force -ErrorAction Stop') -and
            $dataRestoreRuntimeTextForTests.Contains('$inPlaceTargetCreatedByThisRun = $true') -and
            $dataRestoreRuntimeTextForTests.Contains('-TargetCreatedByThisRun $inPlaceTargetCreatedByThisRun')
        ) `
        -Name "DataRestore/InPlaceTargetCreationOmitsForce" `
        -Failure "InPlace-створення TargetDirectory (після move-aside) не повинно використовувати -Force (інакше чужий каталог, що з'явився після move-aside, приймається мовчазно); `$inPlaceTargetCreatedByThisRun має передаватись у Undo-BRAVODataRestoreMoveAside як -TargetCreatedByThisRun"

    # --- 7.4. P2: -StagingPath МУСИТЬ бути абсолютним; відносний/malformed
    # шлях -> InvalidConfiguration (exit 30), не generic internal error 90. -
    $stagingRootedCheckIndex = $dataRestoreRuntimeTextForTests.IndexOf('Test-BRAVODataRestoreFullyQualifiedWindowsPath -Value $expandedStagingPath')
    $stagingExit30Index = $dataRestoreRuntimeTextForTests.IndexOf('exit 30', $stagingRootedCheckIndex)
    $stagingGetFullPathTryIndex = $dataRestoreRuntimeTextForTests.IndexOf('[System.IO.Path]::GetFullPath($expandedStagingPath)', $stagingRootedCheckIndex)
    Test-BRAVOCondition `
        -Condition (
            $stagingRootedCheckIndex -gt 0 -and
            $stagingExit30Index -gt $stagingRootedCheckIndex -and
            $stagingGetFullPathTryIndex -gt $stagingExit30Index -and
            $dataRestoreRuntimeTextForTests.Contains('-StagingPath має бути повністю кваліфікованим шляхом')
        ) `
        -Name "DataRestore/StagingPathMustBeAbsolute" `
        -Failure "Ненульовий -StagingPath має проходити Test-BRAVODataRestoreFullyQualifiedWindowsPath ДО GetFullPath і провалюватись через InvalidConfiguration (exit 30) при відносному/диск-відносному/корінь-відносному чи некоректному значенні — інакше такий шлях резолвиться відносно поточного (диска/елевованого процесу) контексту, а malformed шлях провалюється як generic internal error"

    # --- 7.4b. P2 follow-up: Test-BRAVODataRestoreFullyQualifiedWindowsPath
    # приймає лише СПРАВДІ фіксовані форми (буква-диска:\ або UNC
    # \\сервер\ресурс) — IsPathRooted() сам по собі вважав rooted і
    # диск-відносні ('C:RESTORE_STAGING'), і корінь-відносні
    # ('\RESTORE_STAGING') значення, хоча обидва фактично резолвуються
    # відносно поточного диска/контексту процесу (той самий клас
    # небезпеки, що round-7 уже закрив для звичайних відносних шляхів). ---
    $fqInvoke = {
        param($Module, $Value)
        & $Module { param($v) Test-BRAVODataRestoreFullyQualifiedWindowsPath -Value $v } $Value
    }
    $fqDriveBackslash = & $fqInvoke $dataRestoreModule 'C:\RESTORE_STAGING'
    $fqDriveForwardSlash = & $fqInvoke $dataRestoreModule 'C:/RESTORE_STAGING'
    $fqUnc = & $fqInvoke $dataRestoreModule '\\server\share\RESTORE_STAGING'
    $fqBareRelative = & $fqInvoke $dataRestoreModule 'RESTORE_STAGING'
    $fqDotRelative = & $fqInvoke $dataRestoreModule '.\RESTORE_STAGING'
    $fqDriveRelative = & $fqInvoke $dataRestoreModule 'C:RESTORE_STAGING'
    $fqRootRelative = & $fqInvoke $dataRestoreModule '\RESTORE_STAGING'
    $fqMalformedUncShareOnly = & $fqInvoke $dataRestoreModule '\\server'
    $fqEmpty = & $fqInvoke $dataRestoreModule ''
    Test-BRAVOCondition `
        -Condition (
            $fqDriveBackslash -eq $true -and
            $fqDriveForwardSlash -eq $true -and
            $fqUnc -eq $true -and
            $fqBareRelative -eq $false -and
            $fqDotRelative -eq $false -and
            $fqDriveRelative -eq $false -and
            $fqRootRelative -eq $false -and
            $fqMalformedUncShareOnly -eq $false -and
            $fqEmpty -eq $false
        ) `
        -Name "DataRestore/StagingPathRejectsDriveAndRootRelativeForms" `
        -Failure "Test-BRAVODataRestoreFullyQualifiedWindowsPath має приймати лише 'C:\...'/'C:/...' та валідний UNC '\\сервер\ресурс\...', і відхиляти голе ім'я, '.\...', диск-відносне 'C:...' (без роздільника після ':'), корінь-відносне '\...' (без другого провідного backslash), неповний UNC (лише сервер, без ресурсу) та порожнє значення"

    # --- 7.4c. P1 follow-up (review 4945915094, thread 3791473832):
    # Win32 File/Device Namespace префікси ('\\?\...', '\\.\...',
    # включно з device-wrapped UNC '\\?\UNC\сервер\ресурс\...') МУСЯТЬ
    # бути відхилені — GetFullPath зберігає їх дослівно, тому такий
    # псевдонім не збігається лексично зі звичайною формою того самого
    # фізичного шляху в подальших перевірках перетину. -------------------
    $fqDeviceFileNamespace = & $fqInvoke $dataRestoreModule '\\?\C:\RESTORE_STAGING'
    $fqDeviceNamespace = & $fqInvoke $dataRestoreModule '\\.\C:\RESTORE_STAGING'
    $fqDeviceWrappedUncFile = & $fqInvoke $dataRestoreModule '\\?\UNC\server\share\RESTORE_STAGING'
    $fqDeviceWrappedUncDevice = & $fqInvoke $dataRestoreModule '\\.\UNC\server\share\RESTORE_STAGING'
    Test-BRAVOCondition `
        -Condition (
            $fqDeviceFileNamespace -eq $false -and
            $fqDeviceNamespace -eq $false -and
            $fqDeviceWrappedUncFile -eq $false -and
            $fqDeviceWrappedUncDevice -eq $false
        ) `
        -Name "DataRestore/StagingPathRejectsDeviceNamespaceForms" `
        -Failure "Test-BRAVODataRestoreFullyQualifiedWindowsPath має відхиляти Win32 File Namespace ('\\?\...') і Device Namespace ('\\.\...') префікси, включно з device-wrapped UNC ('\\?\UNC\...', '\\.\UNC\...') — наївний UNC-regex трактував '?'/'.' як звичайний односимвольний 'сервер', а GetFullPath зберігає ці префікси дослівно замість нормалізації, тому такий псевдонім не збігається лексично зі звичайною формою того самого фізичного шляху"

    # --- 7.4d. P1 follow-up: критичний alias-сценарій — device-namespace
    # псевдонім захищеного live-шляху МУСИТЬ бути відхилений
    # Test-BRAVODataRestoreStagingSafe (defense-in-depth усередині самої
    # функції, не лише на вході pipeline), і жодної filesystem-мутації
    # (New-Item) при цьому статися НЕ повинно — перевіряємо целим
    # відсутність побічних ефектів. --------------------------------------
    $stagingSafeInvoke = {
        param($Module, $StagingRoot, $RuntimeRootPath, $LiveSources)
        & $Module {
            param($s, $r, $l)
            Test-BRAVODataRestoreStagingSafe -StagingRoot $s -RuntimeRootPath $r -LiveSources $l
        } $StagingRoot $RuntimeRootPath $LiveSources
    }
    $aliasProtectedLive = Join-Path ([IO.Path]::GetTempPath()) ("BRAVO_DEVICE_NAMESPACE_ALIAS_LIVE_{0}" -f [guid]::NewGuid().ToString('N'))
    try {
        [void][IO.Directory]::CreateDirectory($aliasProtectedLive)
        $aliasLiveSources = @{ MODEL = $aliasProtectedLive }
        $aliasRuntimeRoot = Join-Path ([IO.Path]::GetTempPath()) ("BRAVO_DEVICE_NAMESPACE_ALIAS_RUNTIME_{0}" -f [guid]::NewGuid().ToString('N'))

        # Device File Namespace псевдонім ('\\?\' + той самий фізичний шлях).
        # "Відсутність мутації" перевіряємо через $aliasRuntimeRoot — свіжий
        # guid-шлях, що НІКОЛИ не створювався: якби Test-BRAVODataRestoreStagingSafe
        # (read-only preflight, жодного New-Item у власному тілі) чи будь-
        # який виклик у цьому тесті торкнувся файлової системи за межами
        # завідомо існуючого $aliasProtectedLive, цей шлях перестав би бути
        # відсутнім. (Test-Path на самому $aliasFileNamespaceStaging НЕ
        # підходить для цієї перевірки: він фізично ІСНУЄ від початку —
        # це той самий каталог, що й $aliasProtectedLive, під псевдонімом.)
        $aliasFileNamespaceStaging = "\\?\$aliasProtectedLive"
        $aliasFileNamespaceResult = & $stagingSafeInvoke $dataRestoreModule $aliasFileNamespaceStaging $aliasRuntimeRoot $aliasLiveSources
        $aliasNoMutationAfterFileNamespace = -not (Test-Path -LiteralPath $aliasRuntimeRoot -ErrorAction SilentlyContinue)

        # Device Namespace псевдонім ('\\.\' + той самий фізичний шлях).
        $aliasDeviceNamespaceStaging = "\\.\$aliasProtectedLive"
        $aliasDeviceNamespaceResult = & $stagingSafeInvoke $dataRestoreModule $aliasDeviceNamespaceStaging $aliasRuntimeRoot $aliasLiveSources
        $aliasNoMutationAfterDeviceNamespace = -not (Test-Path -LiteralPath $aliasRuntimeRoot -ErrorAction SilentlyContinue)

        # Контроль: звичайна форма того самого шляху й далі коректно
        # відхиляється як "перетинається з live-джерелом" (регресія
        # попереднього раунду не зламана цим фіксом).
        $aliasNormalFormResult = & $stagingSafeInvoke $dataRestoreModule $aliasProtectedLive $aliasRuntimeRoot $aliasLiveSources

        Test-BRAVOCondition `
            -Condition (
                -not [bool]$aliasFileNamespaceResult.Success -and
                $aliasNoMutationAfterFileNamespace -and
                -not [bool]$aliasDeviceNamespaceResult.Success -and
                $aliasNoMutationAfterDeviceNamespace -and
                -not [bool]$aliasNormalFormResult.Success
            ) `
            -Name "DataRestore/StagingSafeRejectsDeviceNamespaceAliasOfLiveSource" `
            -Failure "Test-BRAVODataRestoreStagingSafe МУСИТЬ відхиляти StagingRoot, переданий у формі Win32 File/Device Namespace ('\\?\...'/'\\.\...'), навіть коли він фізично збігається із захищеним live-джерелом — інакше лексичне порівняння (GetFullPath) не бачить перетину і псевдонім проходить preflight; жодної filesystem-мутації (New-Item) відбуватись не повинно"
    } finally {
        if (Test-Path -LiteralPath $aliasProtectedLive) {
            Remove-Item -LiteralPath $aliasProtectedLive -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    # --- 7.5. P2: локальні артефакти мають переживати relocation
    # backup-root — leaf-ім'я з manifest-шляху (недовірений вхід)
    # переприв'язується до ПОТОЧНОГО canonical каталогу компонента, а не
    # довіряється старому абсолютному шляху продюсера. Post-round-7
    # follow-up (review 4945879933): ці функції promoted у
    # BRAVO.ArchiveHelpers (Get-BRAVOVerifiedArtifactLeafName,
    # ConvertTo-BRAVORebasedLocalGenerationManifest) — реальний
    # Import-Module, не ізольований $dataRestoreModule (canonical
    # implementation тепер спільна з BRAVO_RESTORE_TEST.ps1). -------------
    Remove-Module -Name 'BRAVO.ArchiveHelpers' -Force -ErrorAction SilentlyContinue
    Import-Module -Name (Join-Path $root "modules\BRAVO.ArchiveHelpers\BRAVO.ArchiveHelpers.psd1") -Force -ErrorAction Stop

    $leafNormal = Get-BRAVOVerifiedArtifactLeafName -Value 'E:\OLD_BACKUP\MODEL\OLDPREFIX_20260815_120000.mdz'
    $leafTraversal = Get-BRAVOVerifiedArtifactLeafName -Value '..\..\Windows\System32\evil.dll'
    $leafEmpty = Get-BRAVOVerifiedArtifactLeafName -Value ''
    $leafDotDot = Get-BRAVOVerifiedArtifactLeafName -Value '..'

    $rebaseManifest = ConvertFrom-Json (@{
        generationId = '20260815_120000'
        status = 'COMPLETE'
        components = @{
            MODEL = @{
                Enabled = $true
                ArchivePath = 'E:\OLD_BACKUP\MODEL\OLDPREFIX_20260815_120000.mdz'
                HashPath = 'E:\OLD_BACKUP\MODEL\OLDPREFIX_20260815_120000.mdz.sha512'
            }
        }
    } | ConvertTo-Json -Depth 6)
    # $env:SystemDrive (не жорстко закодований F:) — Join-Path у
    # ConvertTo-BRAVORebasedLocalGenerationManifest резолвиться через
    # provider і вимагає, щоб буква диска була наявним PSDrive; довільна
    # незамаплена буква (F:) є на робочій станції розробника, але
    # відсутня на CI runner-і — SystemDrive гарантовано існує всюди.
    # "Інший корінь" тут — інший ПІДКАТАЛОГ (RECOVERY_BACKUP замість
    # OLD_BACKUP), той самий сценарій relocation, що й у фіндингу.
    $rebaseDestinationRoot = Join-Path $env:SystemDrive 'RECOVERY_BACKUP\MODEL'
    $rebaseDefinitions = @([pscustomobject]@{ Type = 'MODEL'; Destination = $rebaseDestinationRoot })
    $rebasedManifest = ConvertTo-BRAVORebasedLocalGenerationManifest -Manifest $rebaseManifest -ComponentTypes @('MODEL') -ArchiveDefinitions $rebaseDefinitions
    $rebasedArchivePath = [string]$rebasedManifest.components.MODEL.ArchivePath
    $rebasedHashPath = [string]$rebasedManifest.components.MODEL.HashPath
    $expectedRebasedArchivePath = Join-Path $rebaseDestinationRoot 'OLDPREFIX_20260815_120000.mdz'
    $expectedRebasedHashPath = Join-Path $rebaseDestinationRoot 'OLDPREFIX_20260815_120000.mdz.sha512'

    Test-BRAVOCondition `
        -Condition (
            $leafNormal -eq 'OLDPREFIX_20260815_120000.mdz' -and
            $leafTraversal -eq 'evil.dll' -and
            $null -eq $leafEmpty -and
            $null -eq $leafDotDot -and
            $rebasedArchivePath -eq $expectedRebasedArchivePath -and
            $rebasedHashPath -eq $expectedRebasedHashPath
        ) `
        -Name "DataRestore/LocalManifestRebasedOntoCurrentComponentDestination" `
        -Failure "Get-BRAVOVerifiedArtifactLeafName (BRAVO.ArchiveHelpers) має витягувати БЕЗПЕЧНЕ leaf-ім'я (traversal-сегменти відкидаються GetFileName, порожнє/'.'/'..' відхиляється), а ConvertTo-BRAVORebasedLocalGenerationManifest — переписувати ArchivePath/HashPath на ПОТОЧНИЙ canonical каталог компонента (archiveDefinitions[Type].Destination) + це ім'я, а не довіряти старому абсолютному шляху продюсера — інакше скопійований під іншим коренем backup-репозиторій відхиляється, хоча архів/sidecar/manifest валідні"

    # Ordering: рескладка Local-манифесту в BRAVO_DATA_RESTORE МУСИТЬ
    # відбуватись ДО строгого gate (крок 5), той самий момент, що вже
    # застосовує SFTP-рескладку.
    $localRebaseCallIndex = $dataRestoreRuntimeTextForTests.IndexOf('ConvertTo-BRAVORebasedLocalGenerationManifest ')
    $strictGateCommentIndex = $dataRestoreRuntimeTextForTests.IndexOf('Строгий gate по кожному компоненту')
    Test-BRAVOCondition `
        -Condition (
            $localRebaseCallIndex -gt 0 -and
            $strictGateCommentIndex -gt $localRebaseCallIndex
        ) `
        -Name "DataRestore/LocalManifestRebaseRunsBeforeStrictGate" `
        -Failure "ConvertTo-BRAVORebasedLocalGenerationManifest має викликатись ДО строгого gate (крок 5) в BRAVO_DATA_RESTORE — той самий момент pipeline, де SFTP вже переписує шляхи на staging"

    # --- 7.5b. Post-round-7 follow-up (P2, review 4945879933, thread
    # 3791434142): BRAVO_RESTORE_TEST.ps1 (pre-restore drill) МУСИТЬ
    # застосовувати ТУ САМУ canonical rebasing-політику ДО виклику
    # Get-BRAVOVerifiedGenerationArchive, а не довіряти сирому manifest-у —
    # інакше relocated local repository проходить BRAVO_DATA_RESTORE, але
    # провалює drill. Текстова перевірка + перевірка порядку (rebasing ДО
    # виклику Get-BRAVOVerifiedGenerationArchive в циклі компонентів). ----
    $restoreTestScriptTextForRebaseParity = [IO.File]::ReadAllText((Join-Path $root "BRAVO_RESTORE_TEST.ps1"), [Text.Encoding]::UTF8)
    $restoreTestRebaseCallIndex = $restoreTestScriptTextForRebaseParity.IndexOf('ConvertTo-BRAVORebasedLocalGenerationManifest')
    # Файл згадує Get-BRAVOVerifiedGenerationArchive і в doc-коментарі на
    # початку (спільний selector/gate) — шукаємо ФАКТИЧНИЙ виклик у циклі
    # компонентів, тобто ПІСЛЯ виклику rebasing, а не перше входження.
    $restoreTestVerifyLoopIndex = $restoreTestScriptTextForRebaseParity.IndexOf('Get-BRAVOVerifiedGenerationArchive', [Math]::Max($restoreTestRebaseCallIndex, 0))
    Test-BRAVOCondition `
        -Condition (
            $restoreTestRebaseCallIndex -gt 0 -and
            $restoreTestVerifyLoopIndex -gt $restoreTestRebaseCallIndex -and
            -not $restoreTestScriptTextForRebaseParity.Contains('function ConvertTo-BRAVORebasedLocalGenerationManifest') -and
            -not $restoreTestScriptTextForRebaseParity.Contains('function Get-BRAVOVerifiedArtifactLeafName')
        ) `
        -Name "RestoreTest/UsesCanonicalLocalManifestRebasingBeforeVerification" `
        -Failure "BRAVO_RESTORE_TEST.ps1 має викликати спільний ConvertTo-BRAVORebasedLocalGenerationManifest (BRAVO.ArchiveHelpers) ДО Get-BRAVOVerifiedGenerationArchive в циклі компонентів, і НЕ визначати власну копію rebasing-логіки — інакше drill і реальне відновлення (BRAVO_DATA_RESTORE) можуть розійтися в поведінці для relocated local repository"

    # Behavioral parity: обидва споживачі отримують ІДЕНТИЧНИЙ результат
    # rebasing для того самого relocated-сценарію (E: OLD_BACKUP -> поточний
    # SystemDrive RECOVERY_BACKUP), включно з BLOG/BRAVOEXCH, і rebased
    # шлях і надалі проходить звичайну Get-BRAVOVerifiedGenerationArchive
    # перевірку (containment/generation/hash), а не якийсь спрощений шлях.
    $parityFixtureRoot = Join-Path ([IO.Path]::GetTempPath()) ("BRAVO_RESTORE_TEST_REBASE_PARITY_{0}" -f [guid]::NewGuid().ToString('N'))
    try {
        [void][IO.Directory]::CreateDirectory($parityFixtureRoot)
        $parityComponentDirs = @{}
        foreach ($parityType in @('MODEL', 'BLOG', 'BRAVOEXCH')) {
            $parityComponentDirs[$parityType] = Join-Path $parityFixtureRoot $parityType
            [void][IO.Directory]::CreateDirectory($parityComponentDirs[$parityType])
        }
        $parityNameTemplates = @{ MODEL = '{0}_{1}.mdz'; BLOG = '{0}_blog_{1}.mdz'; BRAVOEXCH = '{0}_exch_{1}.mdz' }
        $parityGenerationId = '20260816_090000'
        $parityManifestComponents = @{}
        $parityArchiveDefinitions = @()
        foreach ($parityType in @('MODEL', 'BLOG', 'BRAVOEXCH')) {
            $parityArchiveName = $parityNameTemplates[$parityType] -f 'INST', $parityGenerationId
            $parityArchivePath = Join-Path $parityComponentDirs[$parityType] $parityArchiveName
            [IO.File]::WriteAllBytes($parityArchivePath, (New-Object byte[] 32))
            $parityHash = (Get-BRAVOFileHash -Path $parityArchivePath -Algorithm SHA512).Hash.ToUpperInvariant()
            $parityHashPath = "$parityArchivePath.sha512"
            [IO.File]::WriteAllText($parityHashPath, "$parityHash *$parityArchiveName")
            # Manifest-шлях НАВМИСНО вказує на неіснуючий старий продюсер-
            # корінь — саме сценарій, що провалював drill до цього фіксу.
            $parityManifestComponents[$parityType] = @{
                Enabled = $true
                CreateSuccess = $true
                IntegritySuccess = $true
                HashSuccess = $true
                ArchivePath = "Z:\OBSOLETE_PRODUCER_ROOT\$parityType\$parityArchiveName"
                HashPath = "Z:\OBSOLETE_PRODUCER_ROOT\$parityType\$parityArchiveName.sha512"
                SHA512 = $parityHash
            }
            $parityArchiveDefinitions += [pscustomobject]@{ Type = $parityType; Destination = $parityComponentDirs[$parityType]; NameTemplate = $parityNameTemplates[$parityType] }
        }
        $parityManifest = ConvertFrom-Json (@{
            generationId = $parityGenerationId
            status = 'COMPLETE'
            components = $parityManifestComponents
        } | ConvertTo-Json -Depth 8)

        $parityRebased = ConvertTo-BRAVORebasedLocalGenerationManifest -Manifest $parityManifest -ComponentTypes @('MODEL', 'BLOG', 'BRAVOEXCH') -ArchiveDefinitions $parityArchiveDefinitions
        $parityVerifiedResults = @{}
        $parityVerifyFailed = $false
        foreach ($parityType in @('MODEL', 'BLOG', 'BRAVOEXCH')) {
            try {
                $parityVerifiedResults[$parityType] = Get-BRAVOVerifiedGenerationArchive `
                    -Manifest $parityRebased `
                    -Component $parityType `
                    -NameTemplate $parityNameTemplates[$parityType] `
                    -ComponentDirectory $parityComponentDirs[$parityType]
            } catch {
                $parityVerifyFailed = $true
            }
        }

        # Path-escape manifest value (malicious/traversal ArchivePath) —
        # leaf-валідатор (Get-BRAVOVerifiedArtifactLeafName) бере ЛИШЕ
        # ім'я файлу після останнього роздільника ([System.IO.Path]::GetFileName,
        # чиста рядкова операція), тому traversal-СЕГМЕНТИ ('..\..\..\Windows\System32\')
        # відкидаються цілком — rebased ArchivePath стає leaf-only шляхом
        # УСЕРЕДИНІ canonical каталогу компонента (не "неперезаписаним", як
        # можна було б наївно очікувати: сам "evil.mdz" — валідне ім'я
        # файлу). Це й Є захист: жоден traversal-сегмент фізично не
        # потрапляє в результуючий шлях. Файл із таким ім'ям фізично НЕ
        # існує в canonical каталозі компонента, тому подальший
        # Get-BRAVOVerifiedGenerationArchive все одно провалюється
        # (Test-Path на відсутньому артефакті) — REJECT, не silent
        # fallback на producer-шлях і не траверсал за межі каталогу.
        $parityEscapeManifest = ConvertFrom-Json (@{
            generationId = $parityGenerationId
            status = 'COMPLETE'
            components = @{
                MODEL = @{
                    Enabled = $true; CreateSuccess = $true; IntegritySuccess = $true; HashSuccess = $true
                    ArchivePath = '..\..\..\Windows\System32\evil.mdz'
                    HashPath = '..\..\..\Windows\System32\evil.mdz.sha512'
                    SHA512 = 'DEADBEEF'
                }
            }
        } | ConvertTo-Json -Depth 8)
        $parityEscapeRebased = ConvertTo-BRAVORebasedLocalGenerationManifest -Manifest $parityEscapeManifest -ComponentTypes @('MODEL') -ArchiveDefinitions @([pscustomobject]@{ Type = 'MODEL'; Destination = $parityComponentDirs['MODEL'] })
        $parityEscapeRebasedPath = [string]$parityEscapeRebased.components.MODEL.ArchivePath
        $parityEscapeContainedSafely = ($parityEscapeRebasedPath -eq (Join-Path $parityComponentDirs['MODEL'] 'evil.mdz')) -and
            (-not $parityEscapeRebasedPath.Contains('..')) -and
            (-not $parityEscapeRebasedPath.Contains('System32'))
        $parityEscapeRejected = $false
        try {
            [void](Get-BRAVOVerifiedGenerationArchive -Manifest $parityEscapeRebased -Component 'MODEL' -NameTemplate $parityNameTemplates['MODEL'] -ComponentDirectory $parityComponentDirs['MODEL'])
        } catch {
            $parityEscapeRejected = $true
        }

        # Missing archive after legitimate rebasing (component directory
        # exists, canonical, але артефакт фізично відсутній) -> FAIL, не
        # silent fallback на (недосяжний) producer-шлях.
        $parityMissingComponentDir = Join-Path $parityFixtureRoot 'MODEL_EMPTY'
        [void][IO.Directory]::CreateDirectory($parityMissingComponentDir)
        $parityMissingManifest = ConvertFrom-Json (@{
            generationId = $parityGenerationId
            status = 'COMPLETE'
            components = @{
                MODEL = @{
                    Enabled = $true; CreateSuccess = $true; IntegritySuccess = $true; HashSuccess = $true
                    ArchivePath = 'Z:\OBSOLETE_PRODUCER_ROOT\MODEL\missing.mdz'
                    HashPath = 'Z:\OBSOLETE_PRODUCER_ROOT\MODEL\missing.mdz.sha512'
                    SHA512 = 'DEADBEEF'
                }
            }
        } | ConvertTo-Json -Depth 8)
        $parityMissingRebased = ConvertTo-BRAVORebasedLocalGenerationManifest -Manifest $parityMissingManifest -ComponentTypes @('MODEL') -ArchiveDefinitions @([pscustomobject]@{ Type = 'MODEL'; Destination = $parityMissingComponentDir })
        $parityMissingRejected = $false
        try {
            [void](Get-BRAVOVerifiedGenerationArchive -Manifest $parityMissingRebased -Component 'MODEL' -NameTemplate $parityNameTemplates['MODEL'] -ComponentDirectory $parityMissingComponentDir)
        } catch {
            $parityMissingRejected = $true
        }

        # Жоден зі старих producer-шляхів (Z:\OBSOLETE_PRODUCER_ROOT) не
        # використовується після rebasing — перевіряємо, що успішно
        # верифікований архів фізично лежить у НОВОМУ canonical каталозі.
        $parityNoProducerPathAccessed = $true
        foreach ($parityType in @('MODEL', 'BLOG', 'BRAVOEXCH')) {
            if ($null -ne $parityVerifiedResults[$parityType]) {
                if (([string]$parityVerifiedResults[$parityType].FullName).StartsWith('Z:\OBSOLETE_PRODUCER_ROOT', [StringComparison]::OrdinalIgnoreCase)) {
                    $parityNoProducerPathAccessed = $false
                }
            }
        }

        Test-BRAVOCondition `
            -Condition (
                -not $parityVerifyFailed -and
                $parityVerifiedResults.Count -eq 3 -and
                $parityNoProducerPathAccessed -and
                $parityEscapeContainedSafely -and
                $parityEscapeRejected -and
                $parityMissingRejected
            ) `
            -Name "RestoreTest/LocalManifestRebasingParityAcrossComponentsAndFailureModes" `
            -Failure "ConvertTo-BRAVORebasedLocalGenerationManifest + Get-BRAVOVerifiedGenerationArchive мають: (a) успішно верифікувати MODEL/BLOG/BRAVOEXCH після rebasing на новий canonical каталог, без жодного звернення до старого producer-кореня; (b) traversal-сегменти path-escape ArchivePath МАЮТЬ бути відкинуті (leaf-only rebased шлях суворо всередині canonical каталогу компонента), і подальша верифікація МУСИТЬ провалитись (файла з таким ім'ям там немає), а не silently fallback на producer-шлях; (c) відхиляти легітимно rebased, але фізично відсутній архів явним FAIL"
    } finally {
        if (Test-Path -LiteralPath $parityFixtureRoot) {
            Remove-Item -LiteralPath $parityFixtureRoot -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    # --- 7.7. P1 (документація): OPERATIONS.md більше не радить брати
    # "найстаріший" .prerestore_* — це відкочує компонент на generation
    # далі, ніж треба, коли ПІЗНІШИЙ прогін перервався. -------------------
    $operationsTextForRound7 = [IO.File]::ReadAllText((Join-Path $root "OPERATIONS.md"), [Text.Encoding]::UTF8)
    Test-BRAVOCondition `
        -Condition (
            -not $operationsTextForRound7.Contains('беріть **найстаріший**') -and
            ($operationsTextForRound7 -match 'НІКОЛИ не беріть\s+найстаріший') -and
            $operationsTextForRound7.Contains('Поточні дані знесено вбік')
        ) `
        -Name "DataRestore/OperationsRunbookRecoversInterruptedRunCopyNotOldest" `
        -Failure "OPERATIONS.md не повинен радити брати найстаріший .prerestore_* при відновленні після переривання — потрібна прив'язка до ТОЧНОГО прогону через рядок 'Поточні дані знесено вбік' у журналі саме перерваного прогону (Крок 0), інакше компонент відкочується на generation далі, ніж треба"

    # --- 7.8. P2 follow-up: Get-BRAVODataRestoreServiceSnapshot зберігає
    # InitialStatus у кожному записі знімка (окремо від WasRunning/
    # ShouldRestartAfterRestore) — саме воно потрібне для точного
    # операторського аудиту (не лише true/false Running). ------------------
    Test-BRAVOCondition `
        -Condition (
            $dataRestoreRuntimeTextForTests.Contains('Status = if ($null -ne $service) { [string]$service.Status } else { $null }') -and
            $dataRestoreRuntimeTextForTests.Contains('InitialStatus = $stateStatus')
        ) `
        -Name "DataRestore/ServiceSnapshotPreservesInitialStatus" `
        -Failure "Get-BRAVODataRestoreServiceSnapshot має зберігати InitialStatus (точний рядок стану служби на момент знімка, напр. 'StartPending') у кожному записі — потрібно для операторського аудиту, а не лише булевого WasRunning"

    # --- 7.9. P2 follow-up: план/лог перед move-aside НЕ повинен зводити
    # "служби для зупинки" до фільтра WasRunning — квієсценція діє на ВСІ
    # Managed-записи (initially-Stopped служба, що встигла запуститись до
    # move-aside, теж має бути зупинена). Restart-intent показується
    # ОКРЕМО. Аудиторський рядок пишеться в ЛОГ (Write-DataRestoreLog) ДО
    # move-aside, щоб пережити переривання прогону до фінального
    # restart-кроку. -------------------------------------------------------
    Test-BRAVOCondition `
        -Condition (
            -not $dataRestoreRuntimeTextForTests.Contains('$servicesToStop = @($script:dataRestoreServiceSnapshot | Where-Object { $_.Managed -and $_.WasRunning })') -and
            $dataRestoreRuntimeTextForTests.Contains('$managedServicesForQuiescence = @($script:dataRestoreServiceSnapshot | Where-Object { $_.Managed })') -and
            $dataRestoreRuntimeTextForTests.Contains('$servicesWithRestartIntent = @($script:dataRestoreServiceSnapshot | Where-Object { $_.Managed -and $_.ShouldRestartAfterRestore })') -and
            $dataRestoreRuntimeTextForTests.Contains('Знімок служби {0}: initial={1}, restart-after-recovery={2}') -and
            $dataRestoreRuntimeTextForTests.IndexOf('Write-DataRestoreLog -Message ("Знімок служби') -lt $dataRestoreRuntimeTextForTests.IndexOf('Invoke-BRAVODataRestoreMoveAside `')
        ) `
        -Name "DataRestore/ServiceSnapshotAuditTrailPrecedesMoveAside" `
        -Failure "Операторський план/лог не повинен зводити квієсценцію до 'лише WasRunning'-фільтра (вона діє на ВСІ Managed-записи); restart-intent має показуватись окремо; кожен Managed-запис має логуватись ('Знімок служби {Name}: initial=..., restart-after-recovery=...') через Write-DataRestoreLog СТРОГО ДО першого move-aside — інакше запис може ніколи не потрапити в лог, якщо прогін перерветься раніше"

    # --- 7.10. P2 follow-up: OPERATIONS.md більше не радить '"лише
    # Running"'/"BRAVO зупиняє тільки Running-служби" — квієсценція діє на
    # всі Managed-служби, а restart-intent (Running АБО StartPending)
    # береться саме з залогованого запису знімка, не з поточного стану
    # служб після аварії/перезавантаження. ---------------------------------
    Test-BRAVOCondition `
        -Condition (
            -not $operationsTextForRound7.Contains('BRAVO зупиняє тільки Running-служби') -and
            -not $operationsTextForRound7.Contains('ТІЛЬКИ ті, що були Running') -and
            $operationsTextForRound7.Contains('StartPending') -and
            $operationsTextForRound7.Contains('restart-after-recovery') -and
            $operationsTextForRound7.Contains('Знімок служби')
        ) `
        -Name "DataRestore/OperationsRunbookRestartGuidanceMatchesStartPendingPolicy" `
        -Failure "OPERATIONS.md не повинен стверджувати, що BRAVO зупиняє/відновлює лише Running-служби (квієсценція діє на всі Managed, а restart-intent = Running АБО StartPending); операторська інструкція має спиратись на залогований запис 'Знімок служби ...: restart-after-recovery=...' точно перерваного прогону, а не на поточний стан служб після аварії"

    # --- 8. rc.4: severity-routing сповіщень DataRestore (GENERAL/ALERTS).
    # Send-BRAVODataRestoreNotification має обирати канал через канонічний
    # ланцюжок BRAVO.Notifications: Resolve-BRAVONotificationRoute (реальна
    # функція, витягнута за AST з модуля) -> Resolve-BRAVONotificationEndpoint
    # (заглушений: єдина ланка з доступом до Credential Manager) ->
    # ConvertTo-BRAVONotificationPayloadText -> Send-BRAVONotificationChunks
    # з таймаутом із конфігурації. Каналів рівно ДВА: SUCCESS -> general,
    # WARNING/CRITICAL -> alerts; legacy-target — лише backward-compat
    # fallback усередині канонічного endpoint-резолвера, НЕ третій канал.
    # Регресія: старий legacy-шлях (прямий Get-BRAVOCredentialSecret +
    # Send-BRAVOWebhookNotification без routing) провалює ці тести.
    $notificationsModuleTextForDataRestore = [IO.File]::ReadAllText(
        (Join-Path $root "modules\BRAVO.Notifications\BRAVO.Notifications.psm1"),
        [Text.Encoding]::UTF8
    )
    $routingTokensForDataRestore = $null
    $routingErrorsForDataRestore = $null
    $routingAstForDataRestore = [Management.Automation.Language.Parser]::ParseInput(
        $notificationsModuleTextForDataRestore,
        [ref]$routingTokensForDataRestore,
        [ref]$routingErrorsForDataRestore
    )
    $routeFunctionAstForDataRestore = @(
        $routingAstForDataRestore.FindAll(
            {
                param($candidate)
                $candidate -is [Management.Automation.Language.FunctionDefinitionAst] -and
                $candidate.Name -eq 'Resolve-BRAVONotificationRoute'
            },
            $true
        )
    ) | Select-Object -First 1
    # BRAVO-T023: DataRestore шле через канонічну Send-BRAVONotification —
    # вона теж береться справжньою (AST модуля); її внутрішні виклики
    # нижчих стадій потрапляють у заглушки нижче.
    $composedFunctionAstForDataRestore = @(
        $routingAstForDataRestore.FindAll(
            {
                param($candidate)
                $candidate -is [Management.Automation.Language.FunctionDefinitionAst] -and
                $candidate.Name -eq 'Send-BRAVONotification'
            },
            $true
        )
    ) | Select-Object -First 1
    Test-BRAVOCondition `
        -Condition ($null -ne $composedFunctionAstForDataRestore) `
        -Name "DataRestore/NotificationComposedFunctionAvailable" `
        -Failure "Send-BRAVONotification не знайдено в modules\BRAVO.Notifications\BRAVO.Notifications.psm1"
    Test-BRAVOCondition `
        -Condition ($null -ne $routeFunctionAstForDataRestore) `
        -Name "DataRestore/NotificationRoutingCanonicalFunctionAvailable" `
        -Failure "Resolve-BRAVONotificationRoute не знайдено в modules\BRAVO.Notifications\BRAVO.Notifications.psm1 — канонічний severity-routing зник або перейменований"

    # Стаб журналу визначається НЕ в SourceText (Runtime.ps1 починається з
    # top-level param(), тому будь-який текст перед ним ламає парсинг), а
    # всередині &-блоку модуля нижче — function-statement у module scope
    # перекриває витягнуту реалізацію, як у Archive/Maintenance-пробах.
    $dataRestoreNotificationModule = New-BRAVOSelfTestRuntimeModule `
        -SourceText $dataRestoreRuntimeTextForTests `
        -FunctionNames @('Send-BRAVODataRestoreNotification')

    $dataRestoreNotificationProbe = if ($null -eq $routeFunctionAstForDataRestore -or $null -eq $composedFunctionAstForDataRestore) {
        [pscustomobject]@{ ResolvedEndpointRoutes = @(); SentBatches = @(); WarningCount = -1; Logs = @(); MissingEndpoint = $null; DeliveryFailure = $null }
    } else {
        & $dataRestoreNotificationModule {
            param([string]$RoutingDefinition, [string]$ComposedDefinition)

            # Реальні Resolve-BRAVONotificationRoute і Send-BRAVONotification
            # у scope модуля разом з module-scope дефолтною таблицею, на яку
            # посилається routing.
            . ([scriptblock]::Create($RoutingDefinition))
            . ([scriptblock]::Create($ComposedDefinition))
            $script:BRAVODefaultNotificationRouting = @{
                SUCCESS = 'general'; WARNING = 'alerts'; ERROR = 'alerts'; CRITICAL = 'alerts'
            }

            $script:bravoSettings = @{
                NotificationProvider = 'discord'
                InstitutionName = 'TEST'
                InstitutionCode = '00000000'
            }
            $script:credentialSettings = @{ Targets = @{
                DiscordWebhookGeneral = 'BRAVO_DISCORD_GENERAL_URL'
                DiscordWebhookAlerts = 'BRAVO_DISCORD_ALERTS_URL'
            } }
            $script:backupMonitoring = @{
                NotificationRouting = @{ SUCCESS = 'general'; WARNING = 'alerts'; ERROR = 'alerts'; CRITICAL = 'alerts' }
                NotificationCredentialTargets = @{
                    DiscordWebhookGeneral = 'BRAVO_DISCORD_GENERAL_URL'
                    DiscordWebhookAlerts = 'BRAVO_DISCORD_ALERTS_URL'
                }
                NotificationRequestTimeoutSeconds = 7
            }
            $script:ScriptVersion = '5.1.0-test'
            $script:ScriptBuildId = 'self-test'
            $script:dataRestoreLogFile = 'C:\BRAVO_TEST\BRAVO_DATA_RESTORE.log'
            $script:dataRestoreWarningCount = 0
            $script:BRAVOSelfTestNotificationLogs = New-Object System.Collections.Generic.List[string]
            $script:resolvedEndpointRoutes = New-Object System.Collections.Generic.List[string]
            $script:sentChunkBatches = New-Object System.Collections.Generic.List[object]

            function Write-DataRestoreLog {
                param([AllowEmptyString()][string]$Message, [string]$Level = 'INFO', [switch]$Console)
                [void]$script:BRAVOSelfTestNotificationLogs.Add("$Level|$Message")
            }
            function Get-HostInformation {
                [pscustomobject]@{ MachineName = 'TEST-HOST'; LocalIP = '127.0.0.1'; PublicIP = 'вимкнено' }
            }
            $script:endpointMissing = $false
            function Resolve-BRAVONotificationEndpoint {
                param([string]$Provider, [string]$Route, [hashtable]$CredentialTargets)
                [void]$script:resolvedEndpointRoutes.Add("$Provider/$Route")
                if ($script:endpointMissing) {
                    throw "Webhook для $Provider/$Route не налаштовано в Credential Manager"
                }
                return "https://example.invalid/$Route"
            }
            function New-BRAVOOperatorNotificationMessage {
                param(
                    [string]$Severity, [string]$Operation, [string]$ActionText, [string[]]$ReasonLines,
                    [string]$InstitutionName, [string]$InstitutionCode, $HostInformation,
                    [string[]]$ResultLines, [datetime]$Timestamp, [string]$ProductName,
                    [string]$Version, [string]$BuildId, [string]$LogPath, [string]$LogLabel
                )
                return (@($Severity, $Operation) + $ResultLines) -join [Environment]::NewLine
            }
            function ConvertTo-BRAVONotificationPayloadText {
                param([string]$Provider, [string]$Message)
                return @($Message)
            }
            $script:deliveryFails = $false
            function Send-BRAVONotificationChunks {
                param([string]$Provider, [string]$WebhookUrl, [string[]]$MessageChunks, [int]$TimeoutSeconds)
                if ($script:deliveryFails) {
                    throw 'self-test: імітований збій транспорту webhook'
                }
                [void]$script:sentChunkBatches.Add([pscustomobject]@{
                    WebhookUrl = $WebhookUrl
                    ChunkCount = @($MessageChunks).Count
                    TimeoutSeconds = $TimeoutSeconds
                })
            }
            # Legacy-шлях: якщо код усе ще звертається напряму до Credential
            # Manager або шле без чанкінгу/таймауту — впасти явно (outer
            # catch функції перетворить це на WarningCount > 0 і нуль
            # відправлень, що провалює assertions нижче).
            function Get-BRAVOCredentialSecret {
                param([string]$Target)
                throw "legacy-шлях: прямий Get-BRAVOCredentialSecret (target '$Target') замість Resolve-BRAVONotificationEndpoint"
            }
            function Send-BRAVOWebhookNotification {
                param([string]$Provider, [string]$WebhookUrl, [string]$Message, [int]$TimeoutSeconds)
                throw 'legacy-шлях: прямий Send-BRAVOWebhookNotification замість Send-BRAVONotificationChunks'
            }

            Send-BRAVODataRestoreNotification -Severity 'CRITICAL' -ResultLines @('Відновлення завершилось помилкою (код 43).') -ActionText 'перевірити журнал'
            Send-BRAVODataRestoreNotification -Severity 'SUCCESS' -ResultLines @('Відновлення завершено успішно.')

            $resolvedEndpointRoutesSnapshot = $script:resolvedEndpointRoutes.ToArray()
            $sentChunkBatchesSnapshot = $script:sentChunkBatches.ToArray()
            $warningCountSnapshot = $script:dataRestoreWarningCount
            $logsSnapshot = $script:BRAVOSelfTestNotificationLogs.ToArray()

            # BRAVO-T023: ненастроєний webhook — штатний пропуск (WARNING у
            # журналі), не збій доставки: лічильник WARNING не зростає і
            # нічого не надсилається.
            $script:endpointMissing = $true
            $script:BRAVOSelfTestNotificationLogs.Clear()
            $sentBeforeMissing = $script:sentChunkBatches.Count
            Send-BRAVODataRestoreNotification -Severity 'WARNING' -ResultLines @('Відновлення завершено з попередженнями.')
            $missingEndpointResult = [pscustomobject]@{
                SentDelta = $script:sentChunkBatches.Count - $sentBeforeMissing
                WarningCount = $script:dataRestoreWarningCount
                Logs = $script:BRAVOSelfTestNotificationLogs.ToArray()
            }

            # Збій доставки (endpoint є, транспорт кидає) — на відміну від
            # ненастроєного webhook — лишається збоєм: лічильник WARNING
            # зростає рівно на 1, журнал містить причину, а виняток не
            # виходить за межі функції (сповіщення не валить відновлення).
            $script:endpointMissing = $false
            $script:deliveryFails = $true
            $script:BRAVOSelfTestNotificationLogs.Clear()
            $warningBeforeDeliveryFailure = $script:dataRestoreWarningCount
            $deliveryFailureEscaped = $false
            try {
                Send-BRAVODataRestoreNotification -Severity 'CRITICAL' -ResultLines @('Відновлення завершилось помилкою.')
            } catch {
                $deliveryFailureEscaped = $true
            }
            $deliveryFailureResult = [pscustomobject]@{
                WarningDelta = $script:dataRestoreWarningCount - $warningBeforeDeliveryFailure
                Escaped = $deliveryFailureEscaped
                LastRoute = $script:resolvedEndpointRoutes[$script:resolvedEndpointRoutes.Count - 1]
                Logs = $script:BRAVOSelfTestNotificationLogs.ToArray()
            }
            $script:deliveryFails = $false

            [pscustomobject]@{
                ResolvedEndpointRoutes = $resolvedEndpointRoutesSnapshot
                SentBatches = $sentChunkBatchesSnapshot
                WarningCount = $warningCountSnapshot
                Logs = $logsSnapshot
                MissingEndpoint = $missingEndpointResult
                DeliveryFailure = $deliveryFailureResult
            }
        } $routeFunctionAstForDataRestore.Extent.Text $composedFunctionAstForDataRestore.Extent.Text
    }

    Test-BRAVOCondition `
        -Condition (
            $null -ne $dataRestoreNotificationProbe.MissingEndpoint -and
            $dataRestoreNotificationProbe.MissingEndpoint.SentDelta -eq 0 -and
            $dataRestoreNotificationProbe.MissingEndpoint.WarningCount -eq 0 -and
            @($dataRestoreNotificationProbe.MissingEndpoint.Logs | Where-Object { $_ -eq "WARNING|Webhook для 'discord/alerts' не налаштовано — сповіщення пропущено" }).Count -eq 1
        ) `
        -Name "DataRestore/NotificationMissingEndpointSkipsWithoutWarningCount" `
        -Failure "ненастроєний webhook має давати один WARNING 'не налаштовано — сповіщення пропущено' без зростання лічильника WARNING і без відправлення; отримано: $(@($dataRestoreNotificationProbe.MissingEndpoint.Logs) -join ' || ')"

    Test-BRAVOCondition `
        -Condition (
            $null -ne $dataRestoreNotificationProbe.DeliveryFailure -and
            $dataRestoreNotificationProbe.DeliveryFailure.WarningDelta -eq 1 -and
            -not [bool]$dataRestoreNotificationProbe.DeliveryFailure.Escaped -and
            $dataRestoreNotificationProbe.DeliveryFailure.LastRoute -eq 'discord/alerts' -and
            @($dataRestoreNotificationProbe.DeliveryFailure.Logs | Where-Object { $_ -like 'WARNING|Не вдалося надіслати сповіщення:*імітований збій транспорту*' }).Count -eq 1 -and
            @($dataRestoreNotificationProbe.DeliveryFailure.Logs | Where-Object { $_ -like '*не налаштовано*' }).Count -eq 0
        ) `
        -Name "DataRestore/NotificationDeliveryFailureCountsWarning" `
        -Failure "збій доставки (endpoint налаштовано, транспорт кидає) має збільшити лічильник WARNING рівно на 1, записати причину й не виходити за межі функції — і не плутатися з ненастроєним webhook; отримано: $($dataRestoreNotificationProbe.DeliveryFailure | ConvertTo-Json -Compress -Depth 3)"
    } catch { Register-BRAVOSelfTestSectionFault -ErrorRecord $_ } finally { Complete-BRAVOSelfTestSection -Name 'DataRestore/RestoreServicesUsesRestartIntentNotLiteralWasRunning' } }
    if (Enter-BRAVOSelfTestSection -Name 'DataRestore/NotificationCriticalRoutesToAlerts' -DependsOn 'DataRestore/RestoreServicesUsesRestartIntentNotLiteralWasRunning') { try {

    Test-BRAVOCondition `
        -Condition (
            @($dataRestoreNotificationProbe.ResolvedEndpointRoutes).Count -eq 2 -and
            $dataRestoreNotificationProbe.ResolvedEndpointRoutes[0] -eq 'discord/alerts' -and
            @($dataRestoreNotificationProbe.SentBatches).Count -eq 2 -and
            $dataRestoreNotificationProbe.SentBatches[0].WebhookUrl -eq 'https://example.invalid/alerts' -and
            $dataRestoreNotificationProbe.WarningCount -eq 0
        ) `
        -Name "DataRestore/NotificationCriticalRoutesToAlerts" `
        -Failure "CRITICAL-сповіщення DataRestore має резолвитись через Resolve-BRAVONotificationEndpoint у route 'alerts' і доставлятись через Send-BRAVONotificationChunks без WARNING (fail B19-класу: FAILED-звіт падав у GENERAL через legacy webhook)"

    Test-BRAVOCondition `
        -Condition (
            @($dataRestoreNotificationProbe.ResolvedEndpointRoutes).Count -eq 2 -and
            $dataRestoreNotificationProbe.ResolvedEndpointRoutes[1] -eq 'discord/general' -and
            $dataRestoreNotificationProbe.SentBatches[1].WebhookUrl -eq 'https://example.invalid/general'
        ) `
        -Name "DataRestore/NotificationSuccessRoutesToGeneral" `
        -Failure "SUCCESS-сповіщення DataRestore має резолвитись у route 'general' — каналів рівно два (general/alerts), третього 'legacy'-каналу не існує"

    Test-BRAVOCondition `
        -Condition (
            @($dataRestoreNotificationProbe.SentBatches).Count -eq 2 -and
            $dataRestoreNotificationProbe.SentBatches[0].TimeoutSeconds -eq 7 -and
            $dataRestoreNotificationProbe.SentBatches[1].TimeoutSeconds -eq 7
        ) `
        -Name "DataRestore/NotificationUsesConfiguredRequestTimeout" `
        -Failure "Send-BRAVODataRestoreNotification має передавати NotificationRequestTimeoutSeconds з конфігурації (backupMonitoring) у Send-BRAVONotificationChunks, а не мовчазний дефолт"

    # --- DataRestore: componentSettings.SFTP.Enabled (5.2.2) — фіксація
    # семантики disaster recovery. Глобальний вимикач керує АВТОМАТИЧНИМИ/
    # запланованими операціями та Health-моніторингом; -Source SFTP —
    # явна, ручна дія оператора (default -Source Local) і НЕ має
    # блокуватися master-вимикачем. Ця регресія фіксує інваріант, щоб
    # майбутній рефактор випадково не додав таку залежність.
    Test-BRAVOCondition `
        -Condition (-not $dataRestoreRuntimeTextForTests.Contains('storageEffective')) `
        -Name "DataRestore/SftpRestoreDoesNotDependOnGlobalStorageSwitch" `
        -Failure "modules\BRAVO.DataRestore\BRAVO.DataRestore.Runtime.ps1 не повинен посилатися на storageEffective — явний -Source SFTP лишається доступним незалежно від componentSettings.SFTP.Enabled (disaster recovery не має ставати заручником master-вимикача автоматичних операцій)"

    $bazaReconcileScriptTextForStorageSwitch = [IO.File]::ReadAllText(
        (Join-Path $root "BRAVO_BAZA_RECONCILE.ps1"),
        [Text.Encoding]::UTF8
    )
    Test-BRAVOCondition `
        -Condition (-not $bazaReconcileScriptTextForStorageSwitch.Contains('storageEffective')) `
        -Name "DataRestore/BazaReconcileDoesNotDependOnGlobalStorageSwitch" `
        -Failure "BRAVO_BAZA_RECONCILE.ps1 (операторський, ручний виклик) не повинен посилатися на storageEffective — узгодження мутацій має лишатися доступним незалежно від componentSettings.SFTP.Enabled"

    # --- DataRestore: gate рівня підтримки ОС (T019). До фіксу DataRestore
    # взагалі не викликав Get-BRAVOOSSupportTier і на Unsupported ОС
    # запускав відновлення без блокування та без override — всупереч
    # Archive/Maintenance/Health і README (розділ 1). Поведінковий тест:
    # реальна Invoke-BRAVODataRestoreOSSupportGate з runtime в ізольованому
    # модулі; seam — стаб Get-BRAVOOSSupportTier (класифікацію саму
    # покривають окремі Runtime/OSSupportTier* тести), журнал —
    # стаб-перехоплювач Write-DataRestoreLog. Resolve-BRAVOExitCode —
    # справжній (BRAVO.ExitCodes, імпортований кореневим self-test).
    $dataRestoreOSGateStubs = @'
function Write-DataRestoreLog {
    param([AllowEmptyString()][string]$Message, [string]$Level = 'INFO', [switch]$Console)
    if ($null -eq $script:BRAVOSelfTestOSGateLogs) { $script:BRAVOSelfTestOSGateLogs = New-Object System.Collections.ArrayList }
    [void]$script:BRAVOSelfTestOSGateLogs.Add([pscustomobject]@{ Message = $Message; Level = $Level })
}
function Get-BRAVOOSSupportTier {
    return $script:BRAVOSelfTestOSGateTier
}
'@
    $dataRestoreOSGateModule = $null
    $dataRestoreOSGateModuleError = ''
    try {
        $dataRestoreOSGateModule = New-BRAVOSelfTestRuntimeModule `
            -SourceText ($dataRestoreRuntimeTextForTests + [Environment]::NewLine + $dataRestoreOSGateStubs) `
            -FunctionNames @('Invoke-BRAVODataRestoreOSSupportGate', 'Write-DataRestoreLog', 'Get-BRAVOOSSupportTier') `
            -PreferLastDefinitionOnDuplicate
    } catch {
        $dataRestoreOSGateModuleError = $_.Exception.Message
    }

    function Invoke-BRAVOSelfTestDataRestoreOSGate {
        param([string]$Tier, [AllowNull()][string]$OverrideValue)
        if ($null -eq $dataRestoreOSGateModule) {
            return [pscustomobject]@{ Result = $null; Logs = @(); Error = "gate недоступний: $dataRestoreOSGateModuleError" }
        }
        $previousOverride = $env:BRAVO_ALLOW_UNSUPPORTED_OS
        try {
            if ($null -eq $OverrideValue) {
                Remove-Item -Path Env:\BRAVO_ALLOW_UNSUPPORTED_OS -ErrorAction SilentlyContinue
            } else {
                $env:BRAVO_ALLOW_UNSUPPORTED_OS = $OverrideValue
            }
            return (& $dataRestoreOSGateModule {
                param([string]$TierName)
                $script:BRAVOSelfTestOSGateLogs = New-Object System.Collections.ArrayList
                $script:BRAVOSelfTestOSGateTier = [pscustomobject]@{
                    Tier = $TierName
                    OperatingSystem = 'SELFTEST'
                    OperatingSystemVersion = '0.0'
                    Build = 0
                    PowerShellVersion = '0.0'
                    DotNetRelease = 0
                    Message = "SELFTEST-OS-TIER-MESSAGE-$TierName"
                }
                $gateError = ''
                $gateResult = $null
                try {
                    $gateResult = Invoke-BRAVODataRestoreOSSupportGate
                } catch {
                    $gateError = $_.Exception.Message
                }
                return [pscustomobject]@{ Result = $gateResult; Logs = @($script:BRAVOSelfTestOSGateLogs); Error = $gateError }
            } $Tier)
        } finally {
            if ($null -eq $previousOverride) {
                Remove-Item -Path Env:\BRAVO_ALLOW_UNSUPPORTED_OS -ErrorAction SilentlyContinue
            } else {
                $env:BRAVO_ALLOW_UNSUPPORTED_OS = $previousOverride
            }
        }
    }

    $osGateUnsupported = Invoke-BRAVOSelfTestDataRestoreOSGate -Tier 'Unsupported' -OverrideValue $null
    $osGateUnsupportedNonOneOverride = Invoke-BRAVOSelfTestDataRestoreOSGate -Tier 'Unsupported' -OverrideValue 'true'
    $osGateUnsupportedOverride = Invoke-BRAVOSelfTestDataRestoreOSGate -Tier 'Unsupported' -OverrideValue '1'
    $osGateLegacy = Invoke-BRAVOSelfTestDataRestoreOSGate -Tier 'LegacyBestEffort' -OverrideValue $null
    $osGateSupported = Invoke-BRAVOSelfTestDataRestoreOSGate -Tier 'Supported' -OverrideValue $null

    Test-BRAVOCondition `
        -Condition (
            $null -ne $osGateUnsupported.Result -and
            $osGateUnsupported.Result.Blocked -eq $true -and
            $osGateUnsupported.Result.ExitCode -eq (Resolve-BRAVOExitCode -InvalidConfiguration) -and
            $osGateUnsupported.Result.ExitCode -eq 30 -and
            @($osGateUnsupported.Logs | Where-Object { $_.Level -eq 'ERROR' -and $_.Message -eq 'SELFTEST-OS-TIER-MESSAGE-Unsupported' }).Count -eq 1 -and
            @($osGateUnsupported.Logs | Where-Object { $_.Level -eq 'WARNING' }).Count -eq 0 -and
            $null -ne $osGateUnsupportedNonOneOverride.Result -and
            $osGateUnsupportedNonOneOverride.Result.Blocked -eq $true -and
            $osGateUnsupportedNonOneOverride.Result.ExitCode -eq 30
        ) `
        -Name "DataRestore/UnsupportedOSBlocksWithInvalidConfiguration" `
        -Failure "Invoke-BRAVODataRestoreOSSupportGate на Unsupported ОС без BRAVO_ALLOW_UNSUPPORTED_OS=1 (у т.ч. зі значенням 'true') має логувати ERROR і блокувати запуск кодом Resolve-BRAVOExitCode -InvalidConfiguration (30), як Archive/Maintenance. $($osGateUnsupported.Error)"

    Test-BRAVOCondition `
        -Condition (
            $null -ne $osGateUnsupportedOverride.Result -and
            $osGateUnsupportedOverride.Result.Blocked -eq $false -and
            $osGateUnsupportedOverride.Result.HasWarning -eq $true -and
            $null -eq $osGateUnsupportedOverride.Result.ExitCode -and
            @($osGateUnsupportedOverride.Logs | Where-Object { $_.Level -eq 'WARNING' -and $_.Message.Contains('SELFTEST-OS-TIER-MESSAGE-Unsupported') -and $_.Message.Contains('BRAVO_ALLOW_UNSUPPORTED_OS=1') }).Count -eq 1 -and
            @($osGateUnsupportedOverride.Logs | Where-Object { $_.Level -eq 'ERROR' }).Count -eq 0
        ) `
        -Name "DataRestore/UnsupportedOSOverrideContinuesWithWarning" `
        -Failure "BRAVO_ALLOW_UNSUPPORTED_OS=1 на Unsupported ОС має дозволити DataRestore продовжити з WARNING (без ERROR і без блокування). $($osGateUnsupportedOverride.Error)"

    Test-BRAVOCondition `
        -Condition (
            $null -ne $osGateLegacy.Result -and
            $osGateLegacy.Result.Blocked -eq $false -and
            $osGateLegacy.Result.HasWarning -eq $false -and
            @($osGateLegacy.Logs | Where-Object { $_.Level -eq 'INFO' -and $_.Message -eq 'SELFTEST-OS-TIER-MESSAGE-LegacyBestEffort' }).Count -eq 1 -and
            @($osGateLegacy.Logs | Where-Object { $_.Level -eq 'WARNING' -or $_.Level -eq 'ERROR' }).Count -eq 0
        ) `
        -Name "DataRestore/LegacyOSContinuesWithInfo" `
        -Failure "LegacyBestEffort ОС: DataRestore має продовжити й логувати повідомлення рівня як INFO (environmental-метрика, як в Archive/Maintenance), без WARNING/ERROR. $($osGateLegacy.Error)"

    Test-BRAVOCondition `
        -Condition (
            $null -ne $osGateSupported.Result -and
            $osGateSupported.Result.Blocked -eq $false -and
            $osGateSupported.Result.HasWarning -eq $false -and
            @($osGateSupported.Logs | Where-Object { $_.Level -eq 'INFO' -and $_.Message.StartsWith('Підтримка ОС: Supported') }).Count -eq 1 -and
            @($osGateSupported.Logs | Where-Object { $_.Level -eq 'WARNING' -or $_.Level -eq 'ERROR' }).Count -eq 0
        ) `
        -Name "DataRestore/SupportedOSContinues" `
        -Failure "Supported ОС: DataRestore має продовжити без WARNING/ERROR, записавши рівень підтримки ОС у журнал. $($osGateSupported.Error)"

    # Головний потік мусить реально застосувати рішення gate — до режиму
    # перегляду (-ListGenerations теж блокується, як BRAVO_HEALTH) і до
    # захоплення operation lock/будь-якої мутації.
    $osGateCallIndex = $dataRestoreRuntimeTextForTests.IndexOf('$osSupportGate = Invoke-BRAVODataRestoreOSSupportGate')
    $osGateExitIndex = $dataRestoreRuntimeTextForTests.IndexOf('exit $osSupportGate.ExitCode')
    $osGateListModeIndex = $dataRestoreRuntimeTextForTests.IndexOf('# ===== РЕЖИМ ПЕРЕГЛЯДУ =====')
    $osGateLockIndex = $dataRestoreRuntimeTextForTests.IndexOf('$lockAcquisition = Enter-BRAVODataRestoreOperationLock')
    Test-BRAVOCondition `
        -Condition (
            $osGateCallIndex -ge 0 -and
            $osGateExitIndex -gt $osGateCallIndex -and
            $osGateListModeIndex -gt $osGateExitIndex -and
            $osGateLockIndex -gt $osGateExitIndex
        ) `
        -Name "DataRestore/OSSupportGateAppliedBeforeAnyAction" `
        -Failure "Головний потік BRAVO.DataRestore.Runtime.ps1 має викликати Invoke-BRAVODataRestoreOSSupportGate і виходити з його ExitCode до режиму -ListGenerations і до захоплення operation lock"

    # ============================================================
    # T011: поведінкова перевірка оркестрації DataRestore.
    #
    # Фази InPlace (знімок служб -> маркер -> зупинка -> move-aside ->
    # розпакування -> відновлення служб у finally -> Health) і OutOfPlace
    # (служби не чіпаються), відмови ДО деструктивної фази, після зупинки
    # служб і під час розпакування, прибирання у finally та фінальний код.
    # Повний прогін Invoke-BRAVODataRestore неможливий без конфігурації,
    # архівів, служб і прав адміністратора, тому дочірній процес збирає
    # runtime з ДОСЛІВНОГО тексту BRAVO.DataRestore.Runtime.ps1 (AST):
    # справжні функції тіла (знімок служб, quiescence, зупинка/запуск через
    # Invoke-BRAVODataRestoreServiceStateChange, вибір компонентів,
    # контрольований abort, Send-BRAVODataRestoreNotification), справжня
    # оркестрація від Initialize-BRAVOConsole до фінального exit (lock,
    # pipeline, catch, finally відновлення служб, Resolve-BRAVOExitCode,
    # вибір severity сповіщення) і справжній зовнішній finally. Преамбулу
    # (імпорт модулів, конфігурацію, елевацію) замінює seed змінних плюс
    # дослівні top-level присвоєння стану прогону.
    #
    # Межа стабів сповіщень (після BRAVO-T023, PR #275): обгортка
    # Send-BRAVODataRestoreNotification і справжній
    # New-BRAVOOperatorNotificationMessage (BRAVO.Notifications) виконуються;
    # стабовано лише транспорт Send-BRAVONotification — з ДОСЛІВНИМ
    # param-блоком канонічної функції (AST), тож розбіжність сигнатури
    # виклику ламає тест — і Get-HostInformation (мережевий lookup IP).
    # Маршрут/endpoint/payload самої доставки покриває окремий тест
    # DataRestore/NotificationUsesCanonicalRoute* вище. Служби, lock, маркер
    # quiescence, 7-Zip, move-aside/rollback і Health — стаби, що пишуть
    # події у журнал. Зібраний runtime запускається через справжній
    # Invoke-BRAVODataRestoreEntrypoint (& runtime, $LASTEXITCODE,
    # catch -> 90). Стаби живуть лише в дочірньому процесі; реальні служби,
    # мережа й webhook не чіпаються.
    # ============================================================
    & {
        $dataRestoreOrchestrationRoot = Join-Path `
            -Path ([IO.Path]::GetTempPath()) `
            -ChildPath ("BRAVO_DATA_RESTORE_ORCHESTRATION_SELF_TEST_{0}" -f [guid]::NewGuid().ToString("N"))
        try {
            [void][IO.Directory]::CreateDirectory($dataRestoreOrchestrationRoot)
            $dataRestoreOrchestrationStubs = @'
function Add-ProbeEvent { param([string]$Text) [IO.File]::AppendAllText($script:ProbeEventsPath, $Text + "`n", (New-Object Text.UTF8Encoding($false))) }
function New-ProbeServiceObject {
    param([string]$Name)
    $probeService = [pscustomobject]@{ Name = $Name; DisplayName = $Name; Status = [string]$script:ProbeServices[$Name]; StartType = 'Automatic' }
    $probeService | Add-Member -MemberType ScriptMethod -Name Refresh -Value { $this.Status = [string]$script:ProbeServices[$this.Name] }
    return $probeService
}
function Get-Service {
    param([string]$Name, $ErrorAction)
    if ([string]::IsNullOrEmpty($Name)) {
        return @($script:ProbeServices.Keys | Sort-Object | ForEach-Object { New-ProbeServiceObject -Name $_ })
    }
    if (-not $script:ProbeServices.ContainsKey($Name)) { throw "self-test: невідома служба $Name" }
    return (New-ProbeServiceObject -Name $Name)
}
function Start-Service {
    param([string]$Name, $WarningAction, $ErrorAction, $ErrorVariable)
    Add-ProbeEvent "START $Name"
    # #333: SCM не стартує службу з типом Disabled і службу з інжектованою відмовою.
    if ($script:ProbeStartModes.ContainsKey($Name) -and [string]$script:ProbeStartModes[$Name] -eq 'Disabled') { Add-ProbeEvent "START-BLOCKED-DISABLED $Name"; return }
    if (@($script:ProbeStartFailures) -contains $Name) { return }
    $script:ProbeServices[$Name] = 'Running'
}
function Stop-Service {
    param([string]$Name, [switch]$Force, $WarningAction, $ErrorAction, $ErrorVariable)
    Add-ProbeEvent "STOP $Name"
    $script:ProbeServices[$Name] = 'Stopped'
}
# #333: шви типу запуску (реєстр/sc.exe) і живості власника — in-memory; реальні
# служби, реєстр і маркер ProgramData НІКОЛИ не чіпаються.
function Get-BRAVOServiceRegistryStartMode {
    param([string]$ServiceName)
    # Не-SM сценарії (таблиця типів порожня): утримання не активне, служби вважаються вимкненими.
    if ($script:ProbeStartModes.Count -eq 0) { return 'Disabled' }
    if (@($script:ProbeRegistryThrows) -contains $ServiceName) { throw 'self-test: імітована відмова читання реєстру' }
    if ($script:ProbeStartModes.ContainsKey($ServiceName)) { return [string]$script:ProbeStartModes[$ServiceName] }
    return $null
}
function Set-BRAVOServiceStartMode {
    param([string]$ServiceName, [string]$StartMode)
    $probeKey = "$ServiceName=$StartMode"
    Add-ProbeEvent "SETMODE $probeKey"
    # Інжектовані відмови sc.exe: Noop — успіх без зміни; FailApply — код помилки, але
    # зміну застосовано; Failures — стійка відмова; FailuresOnce — відмова лише раз.
    if (@($script:ProbeSetNoop) -contains $probeKey) { return $true }
    if (@($script:ProbeSetFailApply) -contains $probeKey) { $script:ProbeStartModes[$ServiceName] = $StartMode; return $false }
    if (@($script:ProbeSetFailures) -contains $probeKey) { return $false }
    if (@($script:ProbeSetFailuresOnce) -contains $probeKey) {
        $script:ProbeSetFailuresOnce = @($script:ProbeSetFailuresOnce | Where-Object { $_ -ne $probeKey })
        return $false
    }
    $script:ProbeStartModes[$ServiceName] = $StartMode
    return $true
}
function Test-BRAVOProcessAlive { param([int]$ProcessId, [string]$ProcessStartTime) return [bool]$script:ProbeOwnerAlive }
function Get-BRAVOServiceQuiescenceStatePath { return $script:ProbeStatePath }
function Get-ProbeModesText {
    return ((@($script:ProbeStartModes.Keys) | Sort-Object | ForEach-Object { '{0}={1}' -f $_, $script:ProbeStartModes[$_] }) -join ';')
}
# Типові (не-SM) сценарії: утримання не активне. SM-сценарії підміняють ці стаби
# дослівними функціями BRAVO.System (див. probe).
function Repair-BRAVOOrphanedServiceStartTypes { param([string[]]$AllowedServiceNames) return [pscustomobject]@{ Status = 'NoMarker'; Owner = $null; Snapshot = @(); Restored = @(); Failed = @(); Foreign = @() } }
function Get-BRAVOForeignServiceQuiescenceContext { return [pscustomobject]@{ Present = $false; OwnerAlive = $false; Owner = $null; RestartSuppressed = $false; RestartIntentNames = @(); HeldSnapshot = @() } }
function Read-BRAVOServiceQuiescenceState { return $null }
function New-BRAVOServiceStartTypeSnapshot { param([string[]]$ServiceNames) return @() }
# WMI StartMode відображає стан типів запуску проби (Disabled — як у SCM), інакше 'Auto'.
function Get-BRAVOWmiInstance {
    param($ClassName, $Filter)
    $probeWmiMode = 'Auto'
    if ([string]$Filter -match "Name = '([^']+)'" -and $script:ProbeStartModes.ContainsKey($Matches[1]) -and [string]$script:ProbeStartModes[$Matches[1]] -eq 'Disabled') { $probeWmiMode = 'Disabled' }
    return [pscustomobject]@{ StartMode = $probeWmiMode }
}
function Get-Process { param($Name, $Id, $ErrorAction) }
function Stop-Process { param([switch]$Force) Add-ProbeEvent 'STOP-PROCESS' }
function Start-Sleep { param($Seconds, $Milliseconds) }
function Write-BRAVOLog {
    param([string]$Message, [string]$Level = 'INFO', [string]$Component, [switch]$Console)
    if ($Level -eq 'ERROR' -or $Level -eq 'WARNING') { Add-ProbeEvent ("LOG-{0} {1}" -f $Level, $Message) }
}
# T019: gate рівня підтримки ОС (справжній Invoke-BRAVODataRestoreOSSupportGate
# лишається в збірці): стаб «Supported» не блокує прогін.
function Get-BRAVOOSSupportTier {
    return [pscustomobject]@{ Tier = 'Supported'; OperatingSystem = 'self-test'; OperatingSystemVersion = '10.0'; Build = '0'; PowerShellVersion = '5.1'; DotNetRelease = '0'; Message = '' }
}
# T006: legacy BOM-у-паролі fallback (BRAVO.ArchiveHelpers) у пробі не імпортується;
# сценарії проби його не використовують: fallback не спрацьовує, рядків сповіщення немає.
function Register-BRAVOLegacyBomPasswordFallback { param($Result, $ArchivePath, $Collector, $Logger) return $false }
function Get-BRAVOLegacyBomFallbackNotificationLines { param($ArchiveNames) return @() }
function Initialize-BRAVOConsole { }
function Initialize-BRAVOProgress { param($Enabled) }
function Write-BRAVOHeader { param($Title, $Institution, $InstitutionCode, $Mode) }
function Write-BRAVOResultSection { param($Title) }
function Write-BRAVOResultNote { param($Text) }
function Write-BRAVOResultField { param($Label, $Value) }
function Write-BRAVOResultFooter { param($LogFile) }
function Write-BRAVOResultHeader {
    param($Status, $StatusColor, $ExitCode, $ExitCodeName, $Reason)
    Add-ProbeEvent ("RESULT {0} {1}" -f $Status, $ExitCode)
}
function Write-BRAVOOperationResult {
    param([string]$Name, [string]$Status, $Duration, $Details)
    Add-ProbeEvent ("OP {0} {1}" -f $Name, $Status)
}
function Format-BRAVOFileSize { param($Bytes) return 'self-test' }
function Format-BRAVODuration { param($Duration) return 'self-test' }
function Test-BRAVODataRestoreToolIntegrity { param($ToolNames) return [pscustomobject]@{ Problems = @(); Mode = 'Enforce' } }
function Initialize-BRAVOCredentialManager { }
function Get-BRAVOCredentialSecret { param($Target) return 'self-test-placeholder' }
# #417: runtime розв'язує ім'я запису через канонічний resolver BRAVO.Credentials;
# модуль у пробі не імпортується, тож resolver — стаб поруч із Get-BRAVOCredentialSecret.
function Get-BRAVOCredentialTargetName { param($CredentialSettings, [string]$Key) return "self-test-$Key" }
function Enter-BRAVODataRestoreOperationLock {
    Add-ProbeEvent 'LOCK-ENTER'
    return [pscustomobject]@{ Success = $true; Stream = $null; Path = 'self-test-lock'; Error = $null }
}
function Exit-BRAVODataRestoreOperationLock { Add-ProbeEvent 'LOCK-EXIT' }
function Get-BRAVORestoreGenerationManifest {
    param($BackupRoot, $RequestedGenerationId)
    return [pscustomobject]@{ Manifest = $script:ProbeManifest; SkippedManifests = @() }
}
function ConvertTo-BRAVORebasedLocalGenerationManifest { param($Manifest, $ComponentTypes, $ArchiveDefinitions) return $Manifest }
function Get-BRAVODataRestorePlan {
    param($ComponentTypes, $RestoreMode, $RequestedTargetPath, $BackupRoot, $RuntimeRootPath, $StagingRoot, $ArchiveDefinitions, $RestoreTargetDirectories, $RunStamp)
    if ($RestoreMode -eq 'InPlace') {
        $probePlanComponents = @([pscustomobject]@{
                Type = 'MODEL'; TargetDirectory = $script:ProbeLiveDirectory; LiveSourceDirectory = $script:ProbeLiveDirectory
                PrerestoreDirectory = ($script:ProbeLiveDirectory + '.prerestore_selftest') })
        if ($script:ProbeScenario -eq 'SMHoldLostBetweenComponents') {
            $probeBlogDirectory = Join-Path (Split-Path -Parent $script:ProbeLiveDirectory) 'Blog'
            $probePlanComponents += [pscustomobject]@{
                Type = 'BLOG'; TargetDirectory = $probeBlogDirectory; LiveSourceDirectory = $probeBlogDirectory
                PrerestoreDirectory = ($probeBlogDirectory + '.prerestore_selftest') }
        }
        return [pscustomobject]@{ Success = $true; Error = $null; TargetRoot = $null; Components = $probePlanComponents }
    }
    return [pscustomobject]@{ Success = $true; Error = $null; TargetRoot = $RequestedTargetPath; Components = @([pscustomobject]@{
                Type = 'MODEL'; TargetDirectory = (Join-Path $RequestedTargetPath 'MODEL'); LiveSourceDirectory = $script:ProbeLiveDirectory
                PrerestoreDirectory = $null }) }
}
function Get-BRAVOVerifiedGenerationArchive {
    param($Manifest, $Component, $NameTemplate, $ComponentDirectory)
    return [pscustomobject]@{ FullName = $script:ProbeArchivePath; Name = (Split-Path -Leaf $script:ProbeArchivePath) }
}
function Test-SevenZipArchiveIntegrity {
    Add-ProbeEvent 'INTEGRITY'
    return ($script:ProbeScenario -ne 'InPlaceIntegrityFails')
}
function Get-BRAVOSevenZipArchiveInventory { return [pscustomobject]@{ Success = $true; FileCount = 1; DirectoryCount = 0; TotalUncompressedBytes = 1; Description = '' } }
function Test-BRAVODataRestoreFreeSpace { param($Requirements, $MinimumFreeGigabytes) return [pscustomobject]@{ Success = $true; Notes = @(); Problems = @() } }
function Write-BRAVOServiceQuiescenceState {
    param([string]$Owner, [object[]]$Services, [string]$LogFile, [switch]$RestartSuppressed, [string[]]$Components, [switch]$PreserveForeignStartTypeSnapshot)
    Add-ProbeEvent ("MARKER-WRITE " + ((@($Services) | ForEach-Object { $_.Name }) -join ','))
}
function Clear-BRAVOServiceQuiescenceState { param($ExpectedState) Add-ProbeEvent 'MARKER-CLEAR'; return $true }
function Set-BRAVOServiceQuiescenceRestartSuppressed { param([bool]$Suppressed) Add-ProbeEvent 'MARKER-SUPPRESS' }
function Invoke-BRAVODataRestoreMoveAside {
    param($LiveDirectory, $PrerestoreDirectory)
    Add-ProbeEvent 'MOVE-ASIDE'
    $probeMoveMarkerNames = '-'
    if (Test-Path -LiteralPath $script:ProbeStatePath -PathType Leaf) {
        try { $probeMoveMarkerNames = (@(([IO.File]::ReadAllText($script:ProbeStatePath) | ConvertFrom-Json).startTypeSnapshot | ForEach-Object { [string]$_.Name } | Sort-Object) -join ',') } catch { $probeMoveMarkerNames = 'invalid' }
    }
    Add-ProbeEvent ('AT-MOVE-ASIDE-MARKER-SNAPSHOT ' + $probeMoveMarkerNames)
    Add-ProbeEvent ('MODES-AT-MOVE-ASIDE ' + (Get-ProbeModesText))
    # #345 (F3): утримання втрачено під час розпакування ПЕРШОГО компонента
    # (сторонній актор повернув Automatic) — другий компонент має бути заблоковано.
    if ($script:ProbeScenario -eq 'SMHoldLostBetweenComponents' -and -not $script:ProbeHoldLost) {
        $script:ProbeHoldLost = $true
        $script:ProbeStartModes['exchangAPI'] = 'Automatic'
        Add-ProbeEvent 'HOLD-LOST exchangAPI'
    }
    if ($script:ProbeScenario -eq 'InPlaceMoveAsideFails') {
        return [pscustomobject]@{ Success = $false; Performed = $false; Error = 'self-test: імітована відмова move-aside' }
    }
    return [pscustomobject]@{ Success = $true; Performed = $true; Error = $null }
}
function Undo-BRAVODataRestoreMoveAside {
    param($LiveDirectory, $PrerestoreDirectory, $MoveAsidePerformed, $TargetCreatedByThisRun)
    Add-ProbeEvent 'ROLLBACK'
    if ($script:ProbeUndoFails) { return [pscustomobject]@{ Success = $false; Error = 'self-test: імітована відмова rollback' } }
    return [pscustomobject]@{ Success = $true; Error = $null }
}
function Copy-BRAVODataRestoreDirectoryAcl { param($SourceDirectory, $DestinationDirectory) }
function Set-BRAVODataRestoreCreatedDirectoryAcl { param($Path) }
function Invoke-BRAVOSevenZipExtraction {
    Add-ProbeEvent 'EXTRACT'
    if ($script:ProbeScenario -eq 'SMProviderErrorAfterQuiescence') { throw (New-Object System.IO.IOException('The network path was not found.')) }
    if ($script:ProbeScenario -eq 'InPlaceThrowInExtraction' -or $script:ProbeThrowInExtraction) { throw 'self-test: імітований збій розпакування' }
    return [pscustomobject]@{ Success = $true; Description = '' }
}
function Test-BRAVODataRestoreExtractionResult { param($TargetDirectory, $Inventory) return [pscustomobject]@{ Success = $true; FileCount = 1; ByteCount = 1; Problems = @() } }
function Invoke-BRAVODataRestorePostHealth { Add-ProbeEvent 'HEALTH'; return 0 }
function Get-HostInformation { return [pscustomobject]@{ MachineName = 'self-test-host'; LocalIP = '192.0.2.10'; PublicIP = 'вимкнено' } }
function Wait-BRAVOManualExit {
    param([switch]$NoPause)
    Add-ProbeEvent ('FINAL-MODES ' + (Get-ProbeModesText))
    if (Test-Path -LiteralPath $script:ProbeStatePath -PathType Leaf) {
        $probeFinalMarker = $null
        try { $probeFinalMarker = [IO.File]::ReadAllText($script:ProbeStatePath) | ConvertFrom-Json } catch { }
        if ($null -eq $probeFinalMarker) { Add-ProbeEvent 'FINAL-MARKER invalid' } else {
            Add-ProbeEvent ('FINAL-MARKER present suppressed={0} snapshot={1}' -f $probeFinalMarker.restartSuppressed, @($probeFinalMarker.startTypeSnapshot).Count)
        }
    } else { Add-ProbeEvent 'FINAL-MARKER absent' }
    Add-ProbeEvent 'MANUAL-EXIT'
}
'@
            # Тіло транспортного стабу; param-блок (разом з атрибутами) проба
            # бере ДОСЛІВНО з канонічної Send-BRAVONotification.
            $dataRestoreOrchestrationTransportBody = @'
    Add-ProbeEvent "NOTIFY $Severity"
    Add-ProbeEvent ("NOTIFY-TEXT " + ($Message -replace '\r?\n', ' || '))
    if ($script:ProbeScenario -eq 'InPlaceNotificationThrows') { throw 'self-test: імітований збій доставки сповіщення' }
    return [pscustomobject]@{ Sent = $true; Route = 'self-test'; Reason = $null }
'@
            $dataRestoreOrchestrationSeed = @'
$script:ScriptVersion = 'self-test'
$script:ScriptBuildId = 'self-test'
$bravoScriptDirectory = $probeWorkRoot
$global:runtimeLogRoot = Join-Path $probeWorkRoot 'logs'
$backupRootPath = Join-Path $probeWorkRoot 'backup'
$arcPath = 'self-test-7za'
$winSCPScriptEncoding = 'UTF8'
$bravoSettings = [pscustomobject]@{ InstitutionName = 'self-test'; InstitutionCode = 'SELFTEST'; NotificationMode = 'errors_only'; NotificationProvider = 'discord' }
$credentialSettings = @{ Targets = @{ ArchivePassword = 'BRAVO_SELF_TEST_TARGET' } }
$backupMonitoring = @{ NotificationRouting = @{ SUCCESS = 'general'; WARNING = 'alerts'; ERROR = 'alerts'; CRITICAL = 'alerts' }; NotificationCredentialTargets = @{}; NotificationRequestTimeoutSeconds = 30 }
$progressSettings = @{ SevenZipTimeoutSeconds = 1 }
$maintenanceSettings = @{
    Services = @{ BravoName = 'BRAVO'; ExchangeApiName = 'exchangAPI'; BravoWebEnabled = $true; BravoWebCandidates = @('BravoWeb'); StartTimeoutSeconds = 1; StopTimeoutSeconds = 1; PollIntervalSeconds = 1 }
    Limits = @{ MinimumFreeSpaceGB = 0 }
}
$script:ProbeLiveDirectory = Join-Path (Join-Path $probeWorkRoot 'lims') 'Model'
$probeComponentDirectory = Join-Path $backupRootPath 'MODEL'
[void][IO.Directory]::CreateDirectory($probeComponentDirectory)
$script:ProbeArchivePath = Join-Path $probeComponentDirectory 'MODEL_20260101_000000.7z'
$probeHashPath = $script:ProbeArchivePath + '.sha512'
[IO.File]::WriteAllText($script:ProbeArchivePath, 'self-test')
[IO.File]::WriteAllText($probeHashPath, 'self-test')
$global:archiveDefinitions = @([pscustomobject]@{ Type = 'MODEL'; Source = (Join-Path $script:ProbeLiveDirectory '*'); Destination = $probeComponentDirectory; NameTemplate = 'MODEL_{0}.7z' })
$global:bravoDiscoveryResult = [pscustomobject]@{ MODEL_SOURCE = $script:ProbeLiveDirectory; BLOG_SOURCE = ''; BRAVOEXCH_SOURCE = '' }
$script:ProbeManifest = [pscustomobject]@{
    generationId = '20260101_000000'
    components = [pscustomobject]@{
        MODEL = [pscustomobject]@{ Enabled = $true; CreateSuccess = $true; IntegritySuccess = $true; HashSuccess = $true; ArchivePath = $script:ProbeArchivePath; HashPath = $probeHashPath; SHA512 = ''; ArchiveSize = 1 }
    }
}
if ($script:ProbeScenario -eq 'SMHoldLostBetweenComponents') {
    # Два компоненти (MODEL + BLOG): утримання втрачається між ними.
    $probeBlogBackupDirectory = Join-Path $backupRootPath 'BLOG'
    [void][IO.Directory]::CreateDirectory($probeBlogBackupDirectory)
    $probeBlogArchivePath = Join-Path $probeBlogBackupDirectory 'BLOG_20260101_000000.7z'
    [IO.File]::WriteAllText($probeBlogArchivePath, 'self-test')
    [IO.File]::WriteAllText($probeBlogArchivePath + '.sha512', 'self-test')
    $probeBlogLiveDirectory = Join-Path (Split-Path -Parent $script:ProbeLiveDirectory) 'Blog'
    $global:archiveDefinitions = @($global:archiveDefinitions) + @([pscustomobject]@{ Type = 'BLOG'; Source = (Join-Path $probeBlogLiveDirectory '*'); Destination = $probeBlogBackupDirectory; NameTemplate = 'BLOG_{0}.7z' })
    $global:bravoDiscoveryResult = [pscustomobject]@{ MODEL_SOURCE = $script:ProbeLiveDirectory; BLOG_SOURCE = $probeBlogLiveDirectory; BRAVOEXCH_SOURCE = '' }
    $script:ProbeManifest.components | Add-Member -NotePropertyName BLOG -NotePropertyValue ([pscustomobject]@{ Enabled = $true; CreateSuccess = $true; IntegritySuccess = $true; HashSuccess = $true; ArchivePath = $probeBlogArchivePath; HashPath = ($probeBlogArchivePath + '.sha512'); SHA512 = ''; ArchiveSize = 1 })
}
'@
            $dataRestoreOrchestrationProbeScript = @'
param([string]$Scenarios, [string]$RepositoryRoot, [string]$ProbeParent)
# Усі сценарії в ОДНОМУ дочірньому процесі (раніше: процес на сценарій).
# Ізоляція сценарію: власний дочірній scope (& { }), власні ProbeRoot,
# runtime.ps1 і result.json, свіжий Import-Module -Force; глобальні змінні,
# створені сценарієм, прибираються перед наступним. Згенерований runtime
# виконується як окремий скрипт (exit завершує лише його, не процес), а
# do/while($false) не дає випадковому break/continue обірвати решту.
# Сценарій без result.json батьківська частина вважає ProbeError (fail-closed).
$probeBaselineGlobals = @{}
foreach ($probeGlobal in @(Get-Variable -Scope Global)) { $probeBaselineGlobals[$probeGlobal.Name] = $true }
foreach ($probeScenarioName in @($Scenarios -split ',')) {
    do {
        try {
            & {
param([string]$Scenario, [string]$RepositoryRoot, [string]$ProbeRoot)
$ErrorActionPreference = 'Stop'
# Канарки ізоляції: жодна не має бути видна з попереднього сценарію.
$probeLeaks = @()
if ($null -ne (Get-Variable -Name 'probeIsolationCanary' -ErrorAction SilentlyContinue)) { $probeLeaks += 'probeIsolationCanary' }
if ($null -ne (Get-Variable -Name 'BRAVOOrchestrationProbeCanary' -Scope Global -ErrorAction SilentlyContinue)) { $probeLeaks += 'global:BRAVOOrchestrationProbeCanary' }
$probeIsolationCanary = $Scenario
$global:BRAVOOrchestrationProbeCanary = $Scenario
$probeResultPath = Join-Path $ProbeRoot 'result.json'
$probeUtf8 = New-Object Text.UTF8Encoding($false)
try {
    Remove-Item -Path 'Env:BRAVO_DATARESTORE_TEST_HOOKS', 'Env:BRAVO_DATARESTORE_TEST_FAILPOINT' -ErrorAction SilentlyContinue
    $probeRuntimeText = [IO.File]::ReadAllText(
        (Join-Path $RepositoryRoot 'modules\BRAVO.DataRestore\BRAVO.DataRestore.Runtime.ps1'), [Text.Encoding]::UTF8)
    $probeParseErrors = $null
    $probeAst = [Management.Automation.Language.Parser]::ParseInput($probeRuntimeText, [ref]$null, [ref]$probeParseErrors)
    if (@($probeParseErrors).Count -gt 0) { throw "runtime не парситься: $($probeParseErrors[0].Message)" }
    $probeWrapper = @($probeAst.EndBlock.Statements | Where-Object {
            $_ -is [Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -eq 'Invoke-BRAVODataRestore'
        }) | Select-Object -First 1
    if ($null -eq $probeWrapper) { throw 'у runtime немає функції Invoke-BRAVODataRestore' }
    $probeOuterTry = @($probeWrapper.Body.EndBlock.Statements | Where-Object {
            $_ -is [Management.Automation.Language.TryStatementAst]
        }) | Select-Object -First 1
    if ($null -eq $probeOuterTry -or $null -eq $probeOuterTry.Finally) { throw 'у тілі немає зовнішнього try/finally' }
    $probeStatements = @($probeOuterTry.Body.Statements)
    $probeMainStart = -1
    $probeConfigTry = -1
    for ($probeIndex = 0; $probeIndex -lt $probeStatements.Count; $probeIndex++) {
        if ($probeConfigTry -lt 0 -and $probeStatements[$probeIndex] -is [Management.Automation.Language.TryStatementAst] -and
            $probeStatements[$probeIndex].Extent.Text.Contains('Import-BravoConfiguration')) {
            $probeConfigTry = $probeIndex
        }
        if ($probeStatements[$probeIndex].Extent.Text -match '^Initialize-BRAVOConsole\s*$') {
            $probeMainStart = $probeIndex
            break
        }
    }
    if ($probeConfigTry -lt 0) { throw 'у тілі немає try завантаження конфігурації' }
    if ($probeMainStart -lt 0) { throw 'у тілі немає Initialize-BRAVOConsole (початок головного потоку)' }

    # Транспортний стаб із дослівною сигнатурою канонічної
    # Send-BRAVONotification (атрибути + param-блок з AST).
    $probeNotificationsText = [IO.File]::ReadAllText(
        (Join-Path $RepositoryRoot 'modules\BRAVO.Notifications\BRAVO.Notifications.psm1'), [Text.Encoding]::UTF8)
    $probeTransport = [Management.Automation.Language.Parser]::ParseInput($probeNotificationsText, [ref]$null, [ref]$null).Find({
            param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Send-BRAVONotification'
        }, $true)
    if ($null -eq $probeTransport -or $null -eq $probeTransport.Body.ParamBlock) { throw 'у BRAVO.Notifications немає Send-BRAVONotification з param-блоком' }
    $probeStubs = @(
        [IO.File]::ReadAllText((Join-Path (Split-Path -Parent $ProbeRoot) 'stubs.ps1'), [Text.Encoding]::UTF8),
        'function Send-BRAVONotification {',
        (@($probeTransport.Body.ParamBlock.Attributes | ForEach-Object { $_.Extent.Text }) -join "`n"),
        $probeTransport.Body.ParamBlock.Extent.Text,
        [IO.File]::ReadAllText((Join-Path (Split-Path -Parent $ProbeRoot) 'transport.ps1'), [Text.Encoding]::UTF8),
        '}'
    ) -join "`n"
    $probeStubNames = @{}
    foreach ($probeStubAst in @([Management.Automation.Language.Parser]::ParseInput($probeStubs, [ref]$null, [ref]$null).EndBlock.Statements)) {
        if ($probeStubAst -is [Management.Automation.Language.FunctionDefinitionAst]) { $probeStubNames[$probeStubAst.Name] = $true }
    }
    # Справжні функції: top-level файлу (крім обгортки) і тіла до головного
    # потоку (крім затінених стабами). Дослівні присвоєння змінних
    # преамбули — ті, що після try конфігурації, і весь $script:-стан
    # прогону (елевацію, ідентичність і конфігурацію замінює seed).
    $probeFunctionTexts = New-Object System.Collections.Generic.List[string]
    foreach ($probeStatement in @($probeAst.EndBlock.Statements)) {
        if ($probeStatement -is [Management.Automation.Language.FunctionDefinitionAst] -and
            $probeStatement.Name -ne 'Invoke-BRAVODataRestore' -and -not $probeStubNames.ContainsKey($probeStatement.Name)) {
            $probeFunctionTexts.Add($probeStatement.Extent.Text)
        }
    }
    $probeStateTexts = New-Object System.Collections.Generic.List[string]
    for ($probeIndex = 0; $probeIndex -lt $probeMainStart; $probeIndex++) {
        $probeStatement = $probeStatements[$probeIndex]
        if ($probeStatement -is [Management.Automation.Language.FunctionDefinitionAst]) {
            if (-not $probeStubNames.ContainsKey($probeStatement.Name)) { $probeFunctionTexts.Add($probeStatement.Extent.Text) }
        } elseif ($probeStatement -is [Management.Automation.Language.AssignmentStatementAst] -and
            $probeStatement.Left -is [Management.Automation.Language.VariableExpressionAst] -and
            ($probeIndex -gt $probeConfigTry -or $probeStatement.Left.VariablePath.IsScript)) {
            $probeStateTexts.Add($probeStatement.Extent.Text)
        }
    }
    # Дослівний головний потік до кінця зовнішнього try (включно з exit).
    # Затінені стабами визначення функцій усередині нього замінюються
    # пробілами, інакше вони перевизначили б стаб під час виконання.
    $probeRegionStart = $probeStatements[$probeMainStart].Extent.StartOffset
    $probeRegionEnd = $probeStatements[$probeStatements.Count - 1].Extent.EndOffset
    $probeRegion = New-Object Text.StringBuilder($probeRuntimeText.Substring($probeRegionStart, $probeRegionEnd - $probeRegionStart))
    foreach ($probeDefinition in @($probeOuterTry.Body.FindAll({
                    param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst]
                }, $true) | Where-Object {
                $_.Extent.StartOffset -ge $probeRegionStart -and $probeStubNames.ContainsKey($_.Name)
            })) {
        $probeLength = $probeDefinition.Extent.EndOffset - $probeDefinition.Extent.StartOffset
        [void]$probeRegion.Remove($probeDefinition.Extent.StartOffset - $probeRegionStart, $probeLength)
        [void]$probeRegion.Insert($probeDefinition.Extent.StartOffset - $probeRegionStart, (' ' * $probeLength))
    }

    $probeEventsPath = Join-Path $ProbeRoot 'events.txt'
    $probeServiceTable = if ($Scenario -eq 'InPlaceThrowInExtraction') {
        "@{ 'BRAVO' = 'Running'; 'exchangAPI' = 'Stopped'; 'BravoWeb' = 'Running' }"
    } else {
        "@{ 'BRAVO' = 'Running'; 'exchangAPI' = 'Running'; 'BravoWeb' = 'Running' }"
    }
    # #333: сценарії типів запуску (SM*). Services/Modes — початковий стан;
    # Marker — попередньо записаний ЧУЖИЙ маркер (немає ключа = маркера немає;
    # 'garbage' = зіпсований файл); Intent/Snapshot/Suppressed — його вміст.
    $probeAllRunning = @{ BRAVO = 'Running'; exchangAPI = 'Running'; BravoWeb = 'Running' }
    $probeOriginalModes = @{ BRAVO = 'AutomaticDelayed'; exchangAPI = 'Automatic'; BravoWeb = 'Manual' }
    $probeAllStopped = @{ BRAVO = 'Stopped'; exchangAPI = 'Stopped'; BravoWeb = 'Stopped' }
    $probeAllDisabled = @{ BRAVO = 'Disabled'; exchangAPI = 'Disabled'; BravoWeb = 'Disabled' }
    $probeStartModeScenarios = @{
        SMNormal = @{ Services = $probeAllRunning; Modes = $probeOriginalModes }
        SMManualStopped = @{ Services = @{ BRAVO = 'Running'; exchangAPI = 'Stopped'; BravoWeb = 'Running' }; Modes = @{ BRAVO = 'AutomaticDelayed'; exchangAPI = 'Manual'; BravoWeb = 'Automatic' } }
        SMDelayedAutomaticStopped = @{ Services = @{ BRAVO = 'Stopped'; exchangAPI = 'Running'; BravoWeb = 'Running' }; Modes = @{ BRAVO = 'AutomaticDelayed'; exchangAPI = 'Automatic'; BravoWeb = 'Manual' } }
        SMOperatorDisabled = @{ Services = @{ BRAVO = 'Running'; exchangAPI = 'Stopped'; BravoWeb = 'Running' }; Modes = @{ BRAVO = 'AutomaticDelayed'; exchangAPI = 'Disabled'; BravoWeb = 'Manual' } }
        SMForeignSnapshotHeld = @{ Services = $probeAllStopped; Modes = $probeAllDisabled
            Marker = 'foreign'; Suppressed = $true; Intent = @('BRAVO', 'exchangAPI'); Snapshot = @{ BRAVO = 'AutomaticDelayed'; exchangAPI = 'Automatic' } }
        # Обірваний DataRestore змінював BLOG, а відновлюють MODEL.
        SMInterruptedOtherComponent = @{ Services = $probeAllStopped; Modes = $probeAllDisabled; Owner = 'BRAVO_DATA_RESTORE'; Components = @('BLOG')
            Marker = 'foreign'; Suppressed = $true; Intent = @('BRAVO', 'exchangAPI'); Snapshot = @{ BRAVO = 'AutomaticDelayed'; exchangAPI = 'Automatic' } }
        # Обірваний -ForceRestore за служб, вимкнених оператором: ні наміру, ні знімка.
        SMInterruptedAllDisabled = @{ Services = $probeAllStopped; Modes = $probeAllDisabled; NoIntent = $true
            Marker = 'foreign'; Suppressed = $true; Intent = @('BRAVO'); Snapshot = @{} }
        SMInterruptedSameConsole = @{ Services = $probeAllStopped; Modes = $probeAllDisabled; OwnerPid = $PID
            Marker = 'foreign'; Suppressed = $true; Intent = @('BRAVO', 'exchangAPI'); Snapshot = @{ BRAVO = 'AutomaticDelayed'; exchangAPI = 'Automatic' } }
        SMForeignSnapshotRepairable = @{ Services = $probeAllStopped; Modes = $probeAllDisabled
            Marker = 'foreign'; Suppressed = $false; Intent = @('BRAVO', 'exchangAPI'); Snapshot = @{ BRAVO = 'AutomaticDelayed'; exchangAPI = 'Automatic' } }
        SMMissingSnapshot = @{ Services = @{ BRAVO = 'Stopped'; exchangAPI = 'Running'; BravoWeb = 'Running' }; Modes = @{ BRAVO = 'Automatic'; exchangAPI = 'Automatic'; BravoWeb = 'Manual' }
            Marker = 'foreign'; Suppressed = $false; Intent = @('BRAVO'); Snapshot = @{} }
        SMMalformedMarker = @{ Services = $probeAllRunning; Modes = $probeOriginalModes; Marker = 'garbage' }
        SMFailureDuringRestore = @{ Services = $probeAllRunning; Modes = $probeOriginalModes; Throw = $true }
        SMFailureDuringServiceRestart = @{ Services = $probeAllRunning; Modes = $probeOriginalModes; StartFailures = @('BRAVO') }
        SMLiveForeignOwner = @{ Services = $probeAllStopped; Modes = $probeAllDisabled; OwnerAlive = $true
            Marker = 'foreign'; Suppressed = $false; Intent = @('BRAVO', 'exchangAPI'); Snapshot = @{ BRAVO = 'AutomaticDelayed'; exchangAPI = 'Automatic' } }
        SMHoldFailureAborts = @{ Services = $probeAllRunning; Modes = $probeOriginalModes; SetFailApply = @('exchangAPI=Disabled') }
        SMSnapshotFailureAborts = @{ Services = $probeAllRunning; Modes = $probeOriginalModes; RegistryThrows = @('exchangAPI') }
        SMUnreadableModeAborts = @{ Services = $probeAllRunning; Modes = @{ BRAVO = 'AutomaticDelayed'; exchangAPI = 'Other'; BravoWeb = 'Manual' } }
        SMForeignDisallowedEntry = @{ Services = $probeAllStopped; Modes = $probeAllDisabled
            Marker = 'foreign'; Suppressed = $true; Intent = @('BRAVO', 'exchangAPI'); Snapshot = @{ BRAVO = 'AutomaticDelayed'; exchangAPI = 'Automatic'; EvilSvc = 'Manual' } }
        SMInheritedSuppressedFailureKeepsHold = @{ Services = $probeAllStopped; Modes = $probeAllDisabled; Throw = $true
            Marker = 'foreign'; Suppressed = $true; Intent = @('BRAVO', 'exchangAPI'); Snapshot = @{ BRAVO = 'AutomaticDelayed'; exchangAPI = 'Automatic' } }
        SMHoldLostBetweenComponents = @{ Services = $probeAllRunning; Modes = $probeOriginalModes }
        SMProviderErrorAfterQuiescence = @{ Services = $probeAllRunning; Modes = $probeOriginalModes }
        SMConfirmFailureAborts = @{ Services = $probeAllRunning; Modes = $probeOriginalModes; SetNoop = @('BRAVO=Disabled') }
        SMTypeRestoreFailureKeepsMarker = @{ Services = @{ BRAVO = 'Running'; exchangAPI = 'Stopped'; BravoWeb = 'Running' }; Modes = @{ BRAVO = 'AutomaticDelayed'; exchangAPI = 'Manual'; BravoWeb = 'Automatic' }; SetFailures = @('exchangAPI=Manual') }
        SMRollbackIncomplete = @{ Services = $probeAllRunning; Modes = $probeOriginalModes; Throw = $true; UndoFails = $true }
        SMRepairFailedRecovers = @{ Services = $probeAllStopped; Modes = $probeAllDisabled; SetFailuresOnce = @('BRAVO=AutomaticDelayed')
            Marker = 'foreign'; Suppressed = $false; Intent = @('BRAVO', 'exchangAPI'); Snapshot = @{ BRAVO = 'AutomaticDelayed'; exchangAPI = 'Automatic' } }
    }
    $probeStartModeScenario = $probeStartModeScenarios[$Scenario]
    $probeStatePath = Join-Path (Join-Path $ProbeRoot 'state') 'BRAVO_SERVICE_QUIESCENCE.json'
    $probeRealSystem = ''
    $probeStartModesLiteral = '@{}'
    $probeStartFailuresLiteral = '@()'
    $probeThrowLiteral = '$false'
    $probeOwnerAliveLiteral = '$false'
    $probeUndoFailsLiteral = '$false'
    $probeListLiterals = @{ SetNoop = '@()'; SetFailApply = '@()'; SetFailures = '@()'; SetFailuresOnce = '@()'; RegistryThrows = '@()' }
    if ($null -ne $probeStartModeScenario) {
        $probeServiceTable = '@{ ' + ((@($probeStartModeScenario.Services.Keys) | ForEach-Object { "'{0}' = '{1}'" -f $_, $probeStartModeScenario.Services[$_] }) -join '; ') + ' }'
        $probeStartModesLiteral = '@{ ' + ((@($probeStartModeScenario.Modes.Keys) | ForEach-Object { "'{0}' = '{1}'" -f $_, $probeStartModeScenario.Modes[$_] }) -join '; ') + ' }'
        if ($probeStartModeScenario.ContainsKey('StartFailures')) {
            $probeStartFailuresLiteral = '@(' + ((@($probeStartModeScenario.StartFailures) | ForEach-Object { "'$_'" }) -join ',') + ')'
        }
        if ($probeStartModeScenario.ContainsKey('Throw')) { $probeThrowLiteral = '$true' }
        if ($probeStartModeScenario.ContainsKey('OwnerAlive')) { $probeOwnerAliveLiteral = '$true' }
        if ($probeStartModeScenario.ContainsKey('UndoFails')) { $probeUndoFailsLiteral = '$true' }
        foreach ($probeListKey in @('SetNoop', 'SetFailApply', 'SetFailures', 'SetFailuresOnce', 'RegistryThrows')) {
            if ($probeStartModeScenario.ContainsKey($probeListKey)) {
                $probeListLiterals[$probeListKey] = '@(' + ((@($probeStartModeScenario[$probeListKey]) | ForEach-Object { "'$_'" }) -join ',') + ')'
            }
        }
        # Дослівні функції BRAVO.System (канонічний контракт утримання) замість
        # стабів: тест виконує РЕАЛЬНІ Write/Read/Clear маркера, знімок,
        # Suspend/Restore/Repair/Confirm — затінені лише шви реєстру/sc/pid.
        $probeSystemAst = [Management.Automation.Language.Parser]::ParseInput(
            [IO.File]::ReadAllText((Join-Path $RepositoryRoot 'modules\BRAVO.System\BRAVO.System.psm1'), [Text.Encoding]::UTF8), [ref]$null, [ref]$null)
        $probeSystemWanted = @(
            'Write-BRAVOStateTemporaryText', 'Write-BRAVOStateFileAtomic', 'Sync-BRAVOStateFileToDisk', 'Get-BRAVOCurrentProcessStartTimeText',
            'Test-BRAVOServiceQuiescenceStateOwnedByCurrentProcess', 'Write-BRAVOServiceQuiescenceState',
            'Read-BRAVOServiceQuiescenceState', 'Clear-BRAVOServiceQuiescenceState', 'Set-BRAVOServiceQuiescenceRestartSuppressed',
            'New-BRAVOServiceStartTypeSnapshot', 'Suspend-BRAVOServiceAutostart', 'Restore-BRAVOServiceStartTypeSnapshot',
            'Repair-BRAVOOrphanedServiceStartTypes', 'Confirm-BRAVOServicesQuiesced', 'Get-BRAVOForeignServiceQuiescenceContext')
        $probeSystemFunctions = @($probeSystemAst.EndBlock.Statements | Where-Object {
                $_ -is [Management.Automation.Language.FunctionDefinitionAst] -and $probeSystemWanted -contains $_.Name })
        if ($probeSystemFunctions.Count -ne $probeSystemWanted.Count) { throw "BRAVO.System: знайдено $($probeSystemFunctions.Count) із $($probeSystemWanted.Count) потрібних функцій" }
        $probeRealSystem = ($probeSystemFunctions | ForEach-Object { $_.Extent.Text }) -join "`n`n"
        if ($probeStartModeScenario.ContainsKey('Marker')) {
            [void][IO.Directory]::CreateDirectory((Split-Path -Parent $probeStatePath))
            if ($probeStartModeScenario.Marker -eq 'garbage') {
                [IO.File]::WriteAllText($probeStatePath, '{ not json', (New-Object Text.UTF8Encoding($false)))
            } else {
                $probeMarker = [ordered]@{
                    schemaVersion = 1; owner = $(if ($probeStartModeScenario.ContainsKey('Owner')) { $probeStartModeScenario.Owner } else { 'BRAVO_MAINTENANCE' })
                    hostname = [Environment]::MachineName; pid = $(if ($probeStartModeScenario.ContainsKey('OwnerPid')) { $probeStartModeScenario.OwnerPid } else { 999999 })
                    processStartTime = 'self-test'; createdAt = (Get-Date).ToString('o'); logFile = 'self-test.log'
                    restartSuppressed = [bool]$probeStartModeScenario.Suppressed
                    services = @($probeStartModeScenario.Intent | ForEach-Object { [ordered]@{ Name = $_; RestartIntent = -not $probeStartModeScenario.ContainsKey('NoIntent') } })
                }
                if ($probeStartModeScenario.ContainsKey('Components')) { $probeMarker['components'] = @($probeStartModeScenario.Components) }
                # Маркер старішої версії (сценарій MissingSnapshot) не має поля знімка взагалі.
                if ($probeStartModeScenario.Snapshot.Count -gt 0) {
                    $probeMarker['startTypeSnapshot'] = @($probeStartModeScenario.Snapshot.Keys | ForEach-Object { [ordered]@{ Name = $_; StartMode = $probeStartModeScenario.Snapshot[$_] } })
                }
                [IO.File]::WriteAllText($probeStatePath, ($probeMarker | ConvertTo-Json -Depth 5), (New-Object Text.UTF8Encoding($false)))
            }
        }
    }
    $probeScenarioSeed = @(
        ('$script:ProbeEventsPath = ''{0}''' -f $probeEventsPath.Replace("'", "''")),
        ('$script:ProbeScenario = ''{0}''' -f $Scenario.Replace("'", "''")),
        ('$probeWorkRoot = ''{0}''' -f $ProbeRoot.Replace("'", "''")),
        ('$script:ProbeServices = {0}' -f $probeServiceTable),
        ('$script:ProbeStartModes = {0}' -f $probeStartModesLiteral),
        ('$script:ProbeStartFailures = {0}' -f $probeStartFailuresLiteral),
        ('$script:ProbeThrowInExtraction = {0}' -f $probeThrowLiteral),
        ('$script:ProbeOwnerAlive = {0}' -f $probeOwnerAliveLiteral),
        ('$script:ProbeUndoFails = {0}' -f $probeUndoFailsLiteral),
        '$script:ProbeHoldLost = $false',
        ('$script:ProbeSetNoop = {0}' -f $probeListLiterals['SetNoop']),
        ('$script:ProbeSetFailApply = {0}' -f $probeListLiterals['SetFailApply']),
        ('$script:ProbeSetFailures = {0}' -f $probeListLiterals['SetFailures']),
        ('$script:ProbeSetFailuresOnce = {0}' -f $probeListLiterals['SetFailuresOnce']),
        ('$script:ProbeRegistryThrows = {0}' -f $probeListLiterals['RegistryThrows']),
        ('$script:ProbeStatePath = ''{0}''' -f $probeStatePath.Replace("'", "''"))
    ) -join "`n"
    # #342: недосяжна (UNC) out-of-place ціль. Заглушка Test-Path живе лише
    # в цьому дочірньому процесі й кидає помилку провайдера на заданому
    # префіксі шляху; решта шляхів — справжній Test-Path.
    $probeUnreachablePrefix = switch ($Scenario) {
        'OutOfPlaceTargetUnreachable' { Join-Path $ProbeRoot 'target' }
        'OutOfPlaceComponentTargetUnreachable' { Join-Path (Join-Path $ProbeRoot 'target') 'MODEL' }
        default { $null }
    }
    if ($null -ne $probeUnreachablePrefix) {
        $probeScenarioSeed = @(
            $probeScenarioSeed,
            ('$script:ProbeUnreachablePrefix = ''{0}''' -f $probeUnreachablePrefix.Replace("'", "''")),
            'function Test-Path {',
            '    [CmdletBinding()]',
            '    param([string]$LiteralPath, [string]$PathType = ''Any'')',
            '    if ($LiteralPath.StartsWith($script:ProbeUnreachablePrefix, [StringComparison]::OrdinalIgnoreCase)) {',
            '        Add-ProbeEvent (''PROBE-UNREACHABLE '' + (Split-Path -Leaf $LiteralPath))',
            '        throw (New-Object System.IO.IOException(''The network path was not found.''))',
            '    }',
            '    Microsoft.PowerShell.Management\Test-Path -LiteralPath $LiteralPath -PathType $PathType',
            '}'
        ) -join "`n"
    }
    $probeGenerated = @(
        $probeAst.ParamBlock.Extent.Text,
        'function Invoke-BRAVODataRestoreOrchestrationProbe {',
        'Set-StrictMode -Version 2.0',
        ($probeFunctionTexts -join "`n`n"),
        $probeStubs,
        $probeRealSystem,
        $probeScenarioSeed,
        [IO.File]::ReadAllText((Join-Path (Split-Path -Parent $ProbeRoot) 'seed.ps1'), [Text.Encoding]::UTF8),
        ($probeStateTexts -join "`n"),
        'try {',
        $probeRegion.ToString(),
        ('} finally ' + $probeOuterTry.Finally.Extent.Text),
        '}',
        'Invoke-BRAVODataRestoreOrchestrationProbe'
    ) -join "`n"
    $probeGeneratedPath = Join-Path $ProbeRoot 'runtime.ps1'
    [IO.File]::WriteAllText($probeGeneratedPath, $probeGenerated, (New-Object Text.UTF8Encoding($true)))

    foreach ($probeModule in @('BRAVO.ExitCodes', 'BRAVO.Notifications', 'BRAVO.DataRestore')) {
        Import-Module -Name (Join-Path $RepositoryRoot "modules\$probeModule\$probeModule.psd1") -Force
    }
    & (Get-Module -Name 'BRAVO.DataRestore') { param($Path) $script:runtimePath = $Path } $probeGeneratedPath
    $probeParameters = @{
        RuntimeRoot = $ProbeRoot
        EntryScriptPath = (Join-Path $ProbeRoot 'BRAVO_DATA_RESTORE.ps1')
        Component = 'All'
        Source = 'Local'
        Force = $true
        NoPause = $true
    }
    if ($Scenario -like 'OutOfPlace*') {
        $probeParameters['Mode'] = 'OutOfPlace'
        $probeParameters['TargetPath'] = (Join-Path $ProbeRoot 'target')
    } else {
        $probeParameters['Mode'] = 'InPlace'
    }
    $global:LASTEXITCODE = 77
    $probeErrors = $null
    $ErrorActionPreference = 'Continue'
    $probeExitCode = Invoke-BRAVODataRestoreEntrypoint -Parameters $probeParameters -ErrorVariable probeErrors 2>$null
    $probeEvents = @()
    if (Test-Path -LiteralPath $probeEventsPath -PathType Leaf) {
        $probeEvents = @([IO.File]::ReadAllLines($probeEventsPath, [Text.Encoding]::UTF8))
    }
    $probeResult = [pscustomobject]@{
        ExitCode = [int]$probeExitCode
        ExitCodeName = [string](Get-BRAVOExitCodeName -Code ([int]$probeExitCode))
        Events = $probeEvents
        Errors = @(@($probeErrors) | ForEach-Object { [string]$_ })
    }
} catch {
    $probeResult = [pscustomobject]@{ ProbeError = [string]$_.Exception.Message }
}
$probeResult | Add-Member -NotePropertyName ProbeProcessId -NotePropertyValue $PID -Force
$probeResult | Add-Member -NotePropertyName ProbeLeaks -NotePropertyValue @($probeLeaks) -Force
[IO.File]::WriteAllText($probeResultPath, ($probeResult | ConvertTo-Json -Compress -Depth 4), $probeUtf8)
            } -Scenario $probeScenarioName -RepositoryRoot $RepositoryRoot -ProbeRoot (Join-Path $ProbeParent $probeScenarioName)
        } catch {
            # result.json не записано: батьківська частина дасть ProbeError.
            $null = $_
        }
    } while ($false)
    foreach ($probeGlobal in @(Get-Variable -Scope Global)) {
        if (-not $probeBaselineGlobals.ContainsKey($probeGlobal.Name)) {
            Remove-Variable -Name $probeGlobal.Name -Scope Global -Force -ErrorAction SilentlyContinue
        }
    }
}
'@
            $dataRestoreOrchestrationUtf8 = New-Object Text.UTF8Encoding($false)
            [IO.File]::WriteAllText((Join-Path $dataRestoreOrchestrationRoot 'stubs.ps1'), $dataRestoreOrchestrationStubs, $dataRestoreOrchestrationUtf8)
            [IO.File]::WriteAllText((Join-Path $dataRestoreOrchestrationRoot 'transport.ps1'), $dataRestoreOrchestrationTransportBody, $dataRestoreOrchestrationUtf8)
            [IO.File]::WriteAllText((Join-Path $dataRestoreOrchestrationRoot 'seed.ps1'), $dataRestoreOrchestrationSeed, $dataRestoreOrchestrationUtf8)
            $dataRestoreOrchestrationProbePath = Join-Path $dataRestoreOrchestrationRoot 'probe.ps1'
            [IO.File]::WriteAllText($dataRestoreOrchestrationProbePath, $dataRestoreOrchestrationProbeScript, (New-Object Text.UTF8Encoding($true)))
            $dataRestoreOrchestrationHost = [Diagnostics.Process]::GetCurrentProcess().MainModule.FileName
            $dataRestoreOrchestrationResults = @{}
            $dataRestoreOrchestrationScenarios = @('InPlaceHappy', 'InPlaceIntegrityFails', 'InPlaceMoveAsideFails', 'InPlaceThrowInExtraction', 'InPlaceNotificationThrows', 'OutOfPlace', 'SMNormal', 'SMManualStopped', 'SMDelayedAutomaticStopped', 'SMOperatorDisabled', 'SMForeignSnapshotHeld', 'SMInterruptedOtherComponent', 'SMInterruptedAllDisabled', 'SMInterruptedSameConsole', 'SMForeignSnapshotRepairable', 'SMMissingSnapshot', 'SMMalformedMarker', 'SMFailureDuringRestore', 'SMFailureDuringServiceRestart', 'SMLiveForeignOwner', 'SMHoldFailureAborts', 'SMSnapshotFailureAborts', 'SMUnreadableModeAborts', 'SMForeignDisallowedEntry', 'SMInheritedSuppressedFailureKeepsHold', 'SMHoldLostBetweenComponents', 'SMConfirmFailureAborts', 'SMTypeRestoreFailureKeepsMarker', 'SMRollbackIncomplete', 'SMRepairFailedRecovers', 'OutOfPlaceTargetUnreachable', 'OutOfPlaceComponentTargetUnreachable', 'SMProviderErrorAfterQuiescence')
            foreach ($dataRestoreOrchestrationScenario in $dataRestoreOrchestrationScenarios) {
                [void][IO.Directory]::CreateDirectory((Join-Path $dataRestoreOrchestrationRoot $dataRestoreOrchestrationScenario))
            }
            # Один дочірній процес на всі сценарії (ізоляція сценаріїв — у probe.ps1).
            # Без -ExecutionPolicy Bypass навмисно (ci\Test-BRAVOForbiddenPattern.ps1
            # не дозволяє нових Bypass-місць; той самий підхід, що в T011
            # Archive): дочірній процес успадковує політику батьківського
            # прогону self-test.
            $null = & $dataRestoreOrchestrationHost -NoLogo -NoProfile -NonInteractive `
                -File $dataRestoreOrchestrationProbePath `
                -Scenarios ($dataRestoreOrchestrationScenarios -join ',') -RepositoryRoot $root -ProbeParent $dataRestoreOrchestrationRoot
            foreach ($dataRestoreOrchestrationScenario in $dataRestoreOrchestrationScenarios) {
                $dataRestoreOrchestrationScenarioRoot = Join-Path $dataRestoreOrchestrationRoot $dataRestoreOrchestrationScenario
                $dataRestoreOrchestrationResultPath = Join-Path $dataRestoreOrchestrationScenarioRoot 'result.json'
                $dataRestoreOrchestrationResults[$dataRestoreOrchestrationScenario] = if (Test-Path -LiteralPath $dataRestoreOrchestrationResultPath -PathType Leaf) {
                    [IO.File]::ReadAllText($dataRestoreOrchestrationResultPath, [Text.Encoding]::UTF8) | ConvertFrom-Json
                } else {
                    [pscustomobject]@{ ProbeError = "проба не записала result.json (код виходу $LASTEXITCODE)" }
                }
            }
            # Усі сценарії пройшли в одному дочірньому процесі й ізольовано: кожен
            # записав result.json з тим самим PID, і жоден не бачив канарок
            # (локальної чи глобальної) попереднього сценарію.
            $dataRestoreOrchestrationProcessIds = @($dataRestoreOrchestrationScenarios | ForEach-Object {
                    $orchestrationProcessIdProperty = $dataRestoreOrchestrationResults[$_].PSObject.Properties['ProbeProcessId']
                    if ($null -ne $orchestrationProcessIdProperty) { [string]$orchestrationProcessIdProperty.Value }
                } | Sort-Object -Unique)
            $dataRestoreOrchestrationLeaks = @($dataRestoreOrchestrationScenarios | Where-Object {
                    $orchestrationLeaksProperty = $dataRestoreOrchestrationResults[$_].PSObject.Properties['ProbeLeaks']
                    $null -eq $orchestrationLeaksProperty -or @($orchestrationLeaksProperty.Value).Count -gt 0
                })
            Test-BRAVOCondition `
                -Condition (
                    $dataRestoreOrchestrationResults.Count -eq $dataRestoreOrchestrationScenarios.Count -and
                    $dataRestoreOrchestrationProcessIds.Count -eq 1 -and
                    $dataRestoreOrchestrationLeaks.Count -eq 0
                ) `
                -Name "DataRestore/OrchestrationScenariosShareOneChildProcess" `
                -Failure "Сценарії оркестрації мають виконатися в одному дочірньому процесі, кожен ізольовано й із власним result.json; PID: $($dataRestoreOrchestrationProcessIds -join ', '); без результату або з витоком: $($dataRestoreOrchestrationLeaks -join ', ')"
            $dataRestoreOrchestrationEvents = {
                param($Result)
                if ($null -ne $Result.PSObject.Properties['ProbeError']) { return @() }
                return @($Result.Events | ForEach-Object { [string]$_ })
            }
            $dataRestoreOrchestrationEventIndex = {
                param([object[]]$Events, [string]$Pattern)
                for ($eventIndex = 0; $eventIndex -lt $Events.Count; $eventIndex++) {
                    if ([string]$Events[$eventIndex] -match $Pattern) { return $eventIndex }
                }
                return -1
            }
            # Події, що визначають контракт фаз (журнал, текст сповіщення і
            # проміжні OP-рядки вибору/перевірки generation сюди не входять).
            $dataRestoreOrchestrationPhasePattern = '^(LOCK-|MARKER-|STOP |START |INTEGRITY$|MOVE-ASIDE$|EXTRACT$|ROLLBACK$|HEALTH$|RESULT |NOTIFY |MANUAL-EXIT$|OP (Знімок стану служб|Зупинка служб|Відновлення .+|Health після відновлення) (OK|FAIL|WARN|SKIPPED)$)'
            $dataRestoreOrchestrationPhases = {
                param([object[]]$Events)
                return @($Events | Where-Object { $_ -match $dataRestoreOrchestrationPhasePattern })
            }

            # (1) Щасливий InPlace: перевірка архіву -> знімок -> маркер (лише
            # служби з наміром відновлення) -> зупинка BravoWeb, exchangAPI,
            # BRAVO -> крок зупинки -> move-aside -> розпакування -> компонент OK
            # -> запуск у зворотному порядку -> крок відновлення служб -> маркер
            # прибрано -> lock звільнено -> Health -> підсумок 0 -> сповіщення
            # SUCCESS (InPlace шле SUCCESS навіть за errors_only) -> пауза
            # зовнішнього finally; Invoke-BRAVODataRestoreEntrypoint повертає 0.
            # Сповіщення проходить крізь справжню обгортку й справжній
            # New-BRAVOOperatorNotificationMessage: текст несе рядок компонента.
            $dataRestoreHappy = $dataRestoreOrchestrationResults['InPlaceHappy']
            $dataRestoreHappyEvents = @(& $dataRestoreOrchestrationEvents $dataRestoreHappy)
            $dataRestoreHappyPhases = @(& $dataRestoreOrchestrationPhases $dataRestoreHappyEvents)
            $dataRestoreExpectedHappyPhases = @(
                'LOCK-ENTER',
                'INTEGRITY',
                'OP Знімок стану служб OK',
                'MARKER-WRITE BravoWeb,exchangAPI,BRAVO',
                'STOP BravoWeb',
                'STOP exchangAPI',
                'STOP BRAVO',
                'OP Зупинка служб OK',
                'MOVE-ASIDE',
                'EXTRACT',
                'OP Відновлення MODEL OK',
                'START BRAVO',
                'START exchangAPI',
                'START BravoWeb',
                'OP Відновлення стану служб OK',
                'MARKER-CLEAR',
                'LOCK-EXIT',
                'HEALTH',
                'OP Health після відновлення OK',
                'RESULT УСПІШНО 0',
                'NOTIFY SUCCESS',
                'MANUAL-EXIT'
            )
            $dataRestoreHappyNotificationText = @($dataRestoreHappyEvents | Where-Object { $_ -like 'NOTIFY-TEXT *' })
            Test-BRAVOCondition `
                -Condition (
                    $null -eq $dataRestoreHappy.PSObject.Properties['ProbeError'] -and
                    $dataRestoreHappy.ExitCode -eq 0 -and
                    $dataRestoreHappy.ExitCodeName -eq 'Success' -and
                    ($dataRestoreHappyPhases -join '|') -ceq ($dataRestoreExpectedHappyPhases -join '|') -and
                    $dataRestoreHappyNotificationText.Count -eq 1 -and
                    $dataRestoreHappyNotificationText[0].Contains(':white_check_mark: MODEL') -and
                    @($dataRestoreHappyEvents | Where-Object { $_ -like 'LOG-ERROR *' }).Count -eq 0
                ) `
                -Name "DataRestore/OrchestrationInPlaceRunsPhasesInContractOrder" `
                -Failure "InPlace на щасливому шляху має пройти фази в затвердженому порядку (зупинка служб до move-aside, запуск у зворотному порядку після розпакування, маркер прибрано, lock звільнено до Health), надіслати одне SUCCESS-сповіщення з рядком компонента, без ERROR у журналі, і завершитися кодом 0; проба: $($dataRestoreHappy | ConvertTo-Json -Compress -Depth 4)"

            # (2) Відмова ДО деструктивної фази (7-Zip integrity): служби не
            # знімаються, не зупиняються й не запускаються, маркер не пишеться,
            # move-aside/розпакування не починаються, lock звільнено; код 41
            # (IntegrityTestFailed), підсумок ПОМИЛКА, сповіщення CRITICAL.
            $dataRestoreIntegrity = $dataRestoreOrchestrationResults['InPlaceIntegrityFails']
            $dataRestoreIntegrityPhases = @(& $dataRestoreOrchestrationPhases @(& $dataRestoreOrchestrationEvents $dataRestoreIntegrity))
            Test-BRAVOCondition `
                -Condition (
                    $null -eq $dataRestoreIntegrity.PSObject.Properties['ProbeError'] -and
                    $dataRestoreIntegrity.ExitCode -eq 41 -and
                    $dataRestoreIntegrity.ExitCodeName -eq 'IntegrityTestFailed' -and
                    ($dataRestoreIntegrityPhases -join '|') -ceq (@('LOCK-ENTER', 'INTEGRITY', 'LOCK-EXIT', 'RESULT ПОМИЛКА 41', 'NOTIFY CRITICAL', 'MANUAL-EXIT') -join '|')
                ) `
                -Name "DataRestore/OrchestrationFailureBeforeRestoreLeavesServicesUntouched" `
                -Failure "відмова перевірки архіву до деструктивної фази InPlace не повинна торкатися служб, маркера чи даних: лише lock -> перевірка -> звільнення lock, код 41 (IntegrityTestFailed), CRITICAL; проба: $($dataRestoreIntegrity | ConvertTo-Json -Compress -Depth 4)"

            # (3) Відмова move-aside ПІСЛЯ зупинки служб, але до будь-якої
            # мутації даних: rollback НЕ виконується (live-каталог не
            # торкався), розпакування не починається, finally запускає служби
            # у зворотному порядку, маркер прибрано, lock звільнено; код 43.
            $dataRestoreMoveAside = $dataRestoreOrchestrationResults['InPlaceMoveAsideFails']
            $dataRestoreMoveAsidePhases = @(& $dataRestoreOrchestrationPhases @(& $dataRestoreOrchestrationEvents $dataRestoreMoveAside))
            Test-BRAVOCondition `
                -Condition (
                    $null -eq $dataRestoreMoveAside.PSObject.Properties['ProbeError'] -and
                    $dataRestoreMoveAside.ExitCode -eq 43 -and
                    $dataRestoreMoveAside.ExitCodeName -eq 'RestoreFailed' -and
                    ($dataRestoreMoveAsidePhases -join '|') -ceq (@(
                            'LOCK-ENTER', 'INTEGRITY', 'OP Знімок стану служб OK', 'MARKER-WRITE BravoWeb,exchangAPI,BRAVO',
                            'STOP BravoWeb', 'STOP exchangAPI', 'STOP BRAVO', 'OP Зупинка служб OK',
                            'MOVE-ASIDE', 'OP Відновлення MODEL FAIL',
                            'START BRAVO', 'START exchangAPI', 'START BravoWeb', 'OP Відновлення стану служб OK',
                            'MARKER-CLEAR', 'LOCK-EXIT', 'RESULT ПОМИЛКА 43', 'NOTIFY CRITICAL', 'MANUAL-EXIT') -join '|')
                ) `
                -Name "DataRestore/OrchestrationMoveAsideFailureRestartsServicesWithoutRollback" `
                -Failure "відмова move-aside після зупинки служб не повинна відкочувати незмінений live-каталог чи розпаковувати; finally має запустити служби, прибрати маркер і звільнити lock, код 43 (RestoreFailed); проба: $($dataRestoreMoveAside | ConvertTo-Json -Compress -Depth 4)"

            # (4) Виняток під час розпакування: компонент відкочено, finally
            # усе одно запускає служби, що працювали до прогону (після збою й
            # до звільнення lock), маркер прибрано; контрольований abort дає
            # RestoreFailed (43) за контрактом BRAVO.ExitCodes — жодного
            # «успіху»: компонент не OK, Health не запускається, підсумок
            # ПОМИЛКА, сповіщення CRITICAL, а не SUCCESS.
            $dataRestoreThrow = $dataRestoreOrchestrationResults['InPlaceThrowInExtraction']
            $dataRestoreThrowEvents = @(& $dataRestoreOrchestrationEvents $dataRestoreThrow)
            $dataRestoreThrowComponentFail = & $dataRestoreOrchestrationEventIndex $dataRestoreThrowEvents '^OP Відновлення MODEL FAIL$'
            $dataRestoreThrowRollback = & $dataRestoreOrchestrationEventIndex $dataRestoreThrowEvents '^ROLLBACK$'
            $dataRestoreThrowServicesStep = & $dataRestoreOrchestrationEventIndex $dataRestoreThrowEvents '^OP Відновлення стану служб OK$'
            $dataRestoreThrowMarkerClear = & $dataRestoreOrchestrationEventIndex $dataRestoreThrowEvents '^MARKER-CLEAR$'
            $dataRestoreThrowLockExit = & $dataRestoreOrchestrationEventIndex $dataRestoreThrowEvents '^LOCK-EXIT$'
            $dataRestoreThrowStarts = @(foreach ($dataRestoreOrchestrationServiceName in @('BRAVO', 'BravoWeb')) { & $dataRestoreOrchestrationEventIndex $dataRestoreThrowEvents ('^START {0}$' -f $dataRestoreOrchestrationServiceName) })
            Test-BRAVOCondition `
                -Condition (
                    $null -eq $dataRestoreThrow.PSObject.Properties['ProbeError'] -and
                    $dataRestoreThrow.ExitCode -eq 43 -and
                    $dataRestoreThrow.ExitCodeName -eq 'RestoreFailed' -and
                    @($dataRestoreThrowEvents | Where-Object { $_ -like 'LOG-ERROR *self-test: імітований збій розпакування*' }).Count -gt 0 -and
                    $dataRestoreThrowRollback -ge 0 -and
                    $dataRestoreThrowComponentFail -gt $dataRestoreThrowRollback -and
                    @($dataRestoreThrowStarts | Where-Object { $_ -le $dataRestoreThrowComponentFail -or $_ -ge $dataRestoreThrowServicesStep }).Count -eq 0 -and
                    $dataRestoreThrowMarkerClear -gt $dataRestoreThrowServicesStep -and
                    $dataRestoreThrowLockExit -gt $dataRestoreThrowMarkerClear -and
                    @($dataRestoreThrowEvents | Where-Object { $_ -ceq 'RESULT ПОМИЛКА 43' }).Count -eq 1 -and
                    @($dataRestoreThrowEvents | Where-Object { $_ -ceq 'NOTIFY CRITICAL' }).Count -eq 1 -and
                    @($dataRestoreThrowEvents | Where-Object {
                            $_ -eq 'OP Відновлення MODEL OK' -or $_ -eq 'HEALTH' -or $_ -eq 'NOTIFY SUCCESS' -or $_ -like 'RESULT УСПІШНО*'
                        }).Count -eq 0 -and
                    $dataRestoreThrowEvents.Count -gt 0 -and
                    $dataRestoreThrowEvents[$dataRestoreThrowEvents.Count - 1] -eq 'MANUAL-EXIT'
                ) `
                -Name "DataRestore/OrchestrationRestoresServicesWhenRestoreThrows" `
                -Failure "виняток під час розпакування InPlace має пройти крізь rollback і finally служб: служби, що працювали до прогону, запущено, маркер прибрано, lock звільнено, код 43 (RestoreFailed) без жодного звіту про успіх; проба: $($dataRestoreThrow | ConvertTo-Json -Compress -Depth 4)"

            # (5) Служба, що була зупинена ДО прогону (exchangAPI), не
            # потрапляє в маркер, не зупиняється й не запускається
            # відновленням; на щасливому шляху (працювала) — запускається.
            Test-BRAVOCondition `
                -Condition (
                    $null -eq $dataRestoreThrow.PSObject.Properties['ProbeError'] -and
                    (@($dataRestoreThrowEvents | Where-Object { $_ -like 'MARKER-WRITE *' }) -join '|') -ceq 'MARKER-WRITE BravoWeb,BRAVO' -and
                    @($dataRestoreThrowEvents | Where-Object { $_ -ceq 'STOP exchangAPI' -or $_ -ceq 'START exchangAPI' }).Count -eq 0 -and
                    @($dataRestoreHappyEvents | Where-Object { $_ -ceq 'START exchangAPI' }).Count -eq 1
                ) `
                -Name "DataRestore/OrchestrationRestoreSkipsServicesStoppedBeforeRun" `
                -Failure "відновлення служб DataRestore має запускати лише служби з наміром 'працювати' на момент знімка (зупинена exchangAPI не запускається й не пишеться в маркер); події: $($dataRestoreThrowEvents -join ' || ')"

            # (6) Збій доставки сповіщення ніколи не змінює результат
            # відновлення: код обчислено й підсумок надруковано ДО сповіщення,
            # обгортка перехоплює виняток транспорту (WARNING), прогін
            # завершується кодом 0 і проходить зовнішній finally.
            $dataRestoreNotifyThrow = $dataRestoreOrchestrationResults['InPlaceNotificationThrows']
            $dataRestoreNotifyThrowEvents = @(& $dataRestoreOrchestrationEvents $dataRestoreNotifyThrow)
            $dataRestoreNotifyThrowPhases = @(& $dataRestoreOrchestrationPhases $dataRestoreNotifyThrowEvents)
            Test-BRAVOCondition `
                -Condition (
                    $null -eq $dataRestoreNotifyThrow.PSObject.Properties['ProbeError'] -and
                    $dataRestoreNotifyThrow.ExitCode -eq 0 -and
                    ($dataRestoreNotifyThrowPhases -join '|') -ceq ($dataRestoreExpectedHappyPhases -join '|') -and
                    @($dataRestoreNotifyThrowEvents | Where-Object { $_ -like 'LOG-WARNING *self-test: імітований збій доставки сповіщення*' }).Count -eq 1
                ) `
                -Name "DataRestore/OrchestrationNotificationFailureKeepsRestoreResult" `
                -Failure "виняток транспорту сповіщення має лишатися WARNING у журналі без зміни коду завершення (0) і без пропуску зовнішнього finally; проба: $($dataRestoreNotifyThrow | ConvertTo-Json -Compress -Depth 4)"

            # (7) OutOfPlace не торкається служб: ані знімка, ані маркера, ані
            # зупинки/запуску, ані Health — лише розпакування в нову ціль і код
            # 0; успішний OutOfPlace за errors_only не шле сповіщення.
            $dataRestoreOutOfPlace = $dataRestoreOrchestrationResults['OutOfPlace']
            $dataRestoreOutOfPlacePhases = @(& $dataRestoreOrchestrationPhases @(& $dataRestoreOrchestrationEvents $dataRestoreOutOfPlace))
            Test-BRAVOCondition `
                -Condition (
                    $null -eq $dataRestoreOutOfPlace.PSObject.Properties['ProbeError'] -and
                    $dataRestoreOutOfPlace.ExitCode -eq 0 -and
                    ($dataRestoreOutOfPlacePhases -join '|') -ceq (@('LOCK-ENTER', 'INTEGRITY', 'EXTRACT', 'OP Відновлення MODEL OK', 'LOCK-EXIT', 'RESULT УСПІШНО 0', 'MANUAL-EXIT') -join '|')
                ) `
                -Name "DataRestore/OrchestrationOutOfPlaceLeavesServicesUntouched" `
                -Failure "OutOfPlace не повинен знімати стан, зупиняти чи запускати служби або писати маркер quiescence — лише розпакувати компонент і завершитися кодом 0 без SUCCESS-сповіщення за errors_only; проба: $($dataRestoreOutOfPlace | ConvertTo-Json -Compress -Depth 4)"

            # (7a) #342: out-of-place корінь або ціль компонента стали недосяжні
            # (UNC, помилка провайдера) уже ПІСЛЯ плану: класифікована відмова
            # RestoreFailed (43), без розпакування, без створення цілі
            # компонента, без жодної дії зі службами; lock звільнено й
            # зовнішній finally виконано (не некатегоризований виняток).
            $dataRestoreUncOutcome = {
                param([string]$Scenario, [string]$ProbeLeaf, [string]$ReasonText)
                $uncResult = $dataRestoreOrchestrationResults[$Scenario]
                $uncEvents = @(& $dataRestoreOrchestrationEvents $uncResult)
                return ($null -eq $uncResult.PSObject.Properties['ProbeError'] -and
                    $uncResult.ExitCode -eq 43 -and
                    [string]$uncResult.ExitCodeName -ceq 'RestoreFailed' -and
                    @($uncEvents | Where-Object { $_ -ceq ('PROBE-UNREACHABLE ' + $ProbeLeaf) }).Count -ge 1 -and
                    @($uncEvents | Where-Object { $_ -like ('LOG-ERROR *' + $ReasonText + '*') }).Count -ge 1 -and
                    @($uncEvents | Where-Object { $_ -match '^(STOP |START |MARKER-|MOVE-ASIDE$|EXTRACT$|SETMODE )' }).Count -eq 0 -and
                    (& $dataRestoreOrchestrationEventIndex $uncEvents ('^PROBE-UNREACHABLE ' + [regex]::Escape($ProbeLeaf) + '$')) -lt (& $dataRestoreOrchestrationEventIndex $uncEvents '^LOCK-EXIT$') -and
                    (& $dataRestoreOrchestrationEventIndex $uncEvents '^LOCK-EXIT$') -lt (& $dataRestoreOrchestrationEventIndex $uncEvents '^MANUAL-EXIT$') -and
                    -not (Test-Path -LiteralPath (Join-Path (Join-Path (Join-Path $dataRestoreOrchestrationRoot $Scenario) 'target') 'MODEL')))
            }
            Test-BRAVOCondition `
                -Condition (
                    (& $dataRestoreUncOutcome 'OutOfPlaceTargetUnreachable' 'target' 'ціль out-of-place недоступна') -and
                    -not (Test-Path -LiteralPath (Join-Path (Join-Path $dataRestoreOrchestrationRoot 'OutOfPlaceTargetUnreachable') 'target'))
                ) `
                -Name "DataRestore/OrchestrationOutOfPlaceUnreachableTargetIsClassified" `
                -Failure "недосяжний out-of-place корінь (помилка провайдера після плану) має дати RestoreFailed (43) без створення кореня, розпакування й дій зі службами, зі звільненим lock і виконаним finally; проба: $($dataRestoreOrchestrationResults['OutOfPlaceTargetUnreachable'] | ConvertTo-Json -Compress -Depth 4)"
            Test-BRAVOCondition `
                -Condition (& $dataRestoreUncOutcome 'OutOfPlaceComponentTargetUnreachable' 'MODEL' 'ціль компонента недоступна для перевірки') `
                -Name "DataRestore/OrchestrationOutOfPlaceUnreachableComponentTargetIsClassified" `
                -Failure "ціль компонента, яку не вдалося перевірити перед створенням, має дати відмову компонента RestoreFailed (43) без створення цілі й розпакування, зі звільненим lock і виконаним finally; проба: $($dataRestoreOrchestrationResults['OutOfPlaceComponentTargetUnreachable'] | ConvertTo-Json -Compress -Depth 4)"

            # ----------------------------------------------------------------
            # #333: тимчасове утримання типу запуску служб на час restore — той
            # самий контракт, що Maintenance (#297/#329): знімок -> тимчасовий
            # Disabled -> restore -> типи повертаються у finally ПЕРЕД стартом
            # служб. Реальні Write/Read/Clear маркера, знімок і Suspend/Restore/
            # Repair — дослівні функції BRAVO.System; затінені лише шви реєстру/
            # sc.exe/живості pid (стани й маркер — у каталозі проби).
            # ----------------------------------------------------------------
            $smEvents = {
                param($Result)
                if ($null -ne $Result.PSObject.Properties['ProbeError']) { return @() }
                return @($Result.Events | ForEach-Object { [string]$_ })
            }
            $smModes = {
                param([object[]]$Events, [string]$Prefix)
                $table = @{}
                $line = @($Events | Where-Object { $_ -like "$Prefix *" }) | Select-Object -First 1
                if ($null -eq $line) { return $table }
                foreach ($pair in (([string]$line).Substring($Prefix.Length + 1) -split ';')) {
                    if ($pair -match '^(?<n>[^=]+)=(?<m>.+)$') { $table[$Matches['n']] = $Matches['m'] }
                }
                return $table
            }
            $smModesEqual = {
                param($Actual, [hashtable]$Expected)
                if (@($Actual.Keys).Count -ne $Expected.Count) { return $false }
                foreach ($key in $Expected.Keys) { if (-not $Actual.ContainsKey($key) -or [string]$Actual[$key] -ne [string]$Expected[$key]) { return $false } }
                return $true
            }
            $smIndex = {
                param([object[]]$Events, [string]$Pattern, [switch]$Last)
                $found = -1
                for ($i = 0; $i -lt $Events.Count; $i++) { if ([string]$Events[$i] -match $Pattern) { $found = $i; if (-not $Last) { break } } }
                return $found
            }
            $smOriginal = @{ BRAVO = 'AutomaticDelayed'; exchangAPI = 'Automatic'; BravoWeb = 'Manual' }
            $smAllDisabled = @{ BRAVO = 'Disabled'; exchangAPI = 'Disabled'; BravoWeb = 'Disabled' }
            # Спільна перевірка успішного прогону: вікно утримання (Disabled у момент move-aside),
            # точні типи після, повернення типів ПЕРЕД першим стартом, маркер прибрано, код 0.
            $smSuccessCheck = {
                param($Result, [hashtable]$ExpectedFinal, [hashtable]$ExpectedDuring, [string[]]$ExpectedStarts, [string[]]$ForbiddenStarts, [int]$ExpectedExitCode = 0)
                $ev = @(& $smEvents $Result)
                $lastSet = & $smIndex $ev '^SETMODE ' -Last
                $firstStart = & $smIndex $ev '^START '
                $starts = @($ev | Where-Object { $_ -like 'START *' -and $_ -notlike 'START-*' } | ForEach-Object { ([string]$_).Substring(6) })
                return (
                    $null -eq $Result.PSObject.Properties['ProbeError'] -and
                    $Result.ExitCode -eq $ExpectedExitCode -and
                    (& $smModesEqual (& $smModes $ev 'MODES-AT-MOVE-ASIDE') $ExpectedDuring) -and
                    (& $smModesEqual (& $smModes $ev 'FINAL-MODES') $ExpectedFinal) -and
                    @($ev | Where-Object { $_ -like 'START-BLOCKED-DISABLED *' }).Count -eq 0 -and
                    (($starts | Sort-Object) -join ',') -ceq (($ExpectedStarts | Sort-Object) -join ',') -and
                    @($ForbiddenStarts | Where-Object { $starts -contains $_ }).Count -eq 0 -and
                    ($firstStart -lt 0 -or $lastSet -lt $firstStart) -and
                    @($ev | Where-Object { $_ -ceq 'FINAL-MARKER absent' }).Count -eq 1
                )
            }

            # (SM1) Звичайний прогін: у вікні всі Disabled, після — точні типи
            # (Delayed/Automatic/Manual), старт усіх, маркер прибрано, код 0.
            Test-BRAVOCondition `
                -Condition (& $smSuccessCheck $dataRestoreOrchestrationResults['SMNormal'] $smOriginal $smAllDisabled @('BRAVO', 'exchangAPI', 'BravoWeb') @()) `
                -Name "DataRestore/StartModeHeldAndRestoredNormalService" `
                -Failure "DataRestore InPlace має тимчасово переводити керовані служби в Disabled, у finally повертати точні типи (AutomaticDelayed/Automatic/Manual) ПЕРЕД стартом і прибирати маркер; проба: $($dataRestoreOrchestrationResults['SMNormal'] | ConvertTo-Json -Compress -Depth 4)"

            # (SM2) Ручна служба, що була зупинена: утримується, тип Manual повертається, службу не стартує.
            Test-BRAVOCondition `
                -Condition (& $smSuccessCheck $dataRestoreOrchestrationResults['SMManualStopped'] @{ BRAVO = 'AutomaticDelayed'; exchangAPI = 'Manual'; BravoWeb = 'Automatic' } $smAllDisabled @('BRAVO', 'BravoWeb') @('exchangAPI')) `
                -Name "DataRestore/StartModeManualStoppedStaysManualAndStopped" `
                -Failure "зупинена служба з типом Manual має пережити restore з типом Manual і не стартувати; проба: $($dataRestoreOrchestrationResults['SMManualStopped'] | ConvertTo-Json -Compress -Depth 4)"

            # (SM3) Delayed automatic, але зупинена (SCM міг її підняти посеред restore): утримується, тип повертається, не стартує.
            Test-BRAVOCondition `
                -Condition (& $smSuccessCheck $dataRestoreOrchestrationResults['SMDelayedAutomaticStopped'] $smOriginal $smAllDisabled @('exchangAPI', 'BravoWeb') @('BRAVO')) `
                -Name "DataRestore/StartModeDelayedAutomaticStoppedHeldAndRestored" `
                -Failure "зупинена служба з AutomaticDelayed має бути утримана Disabled на час restore й повернена в AutomaticDelayed без старту; проба: $($dataRestoreOrchestrationResults['SMDelayedAutomaticStopped'] | ConvertTo-Json -Compress -Depth 4)"

            # (SM4) Оператор вимкнув службу ДО прогону: лишається Disabled і зупиненою,
            # жодного sc config для неї, не в маркері, не стартується.
            $smOperator = $dataRestoreOrchestrationResults['SMOperatorDisabled']
            $smOperatorEvents = @(& $smEvents $smOperator)
            Test-BRAVOCondition `
                -Condition (
                    (& $smSuccessCheck $smOperator @{ BRAVO = 'AutomaticDelayed'; exchangAPI = 'Disabled'; BravoWeb = 'Manual' } @{ BRAVO = 'Disabled'; exchangAPI = 'Disabled'; BravoWeb = 'Disabled' } @('BRAVO', 'BravoWeb') @('exchangAPI')) -and
                    @($smOperatorEvents | Where-Object { $_ -like 'SETMODE exchangAPI=*' }).Count -eq 0 -and
                    @($smOperatorEvents | Where-Object { $_ -match '^(START|STOP) exchangAPI$' }).Count -eq 0
                ) `
                -Name "DataRestore/StartModeOperatorDisabledStaysDisabled" `
                -Failure "служба, вимкнена оператором ДО прогону, лишається Disabled і зупиненою (ніколи не Automatic, жодного sc config і старту); проба: $($smOperator | ConvertTo-Json -Compress -Depth 4)"

            # (SM5) Аварійний Maintenance: служби тимчасово Disabled, чужий знімок у маркері
            # (а) restartSuppressed (загинув у bravocmd) і (б) без suppression. В обох випадках
            # DataRestore повертає ОРИГІНАЛЬНІ типи (не Disabled), запускає служби з наміром
            # маркера, а маркер не лишається назавжди.
            $smForeignExpected = @{ BRAVO = 'AutomaticDelayed'; exchangAPI = 'Automatic'; BravoWeb = 'Disabled' }
            $smHeld = $dataRestoreOrchestrationResults['SMForeignSnapshotHeld']
            Test-BRAVOCondition `
                -Condition (& $smSuccessCheck $smHeld $smForeignExpected $smAllDisabled @('BRAVO', 'exchangAPI') @('BravoWeb') 10) `
                -Name "DataRestore/StartModeForeignSuppressedSnapshotMergedAndRestored" `
                -Failure "чужий знімок restartSuppressed-маркера має бути злитий і повернути ОРИГІНАЛЬНІ типи BRAVO/exchangAPI (служби запущено, маркер прибрано, код 10); проба: $($smHeld | ConvertTo-Json -Compress -Depth 4)"
            # (SM5б) Відновлення, яке не охоплює обірваний компонент, або запуск у
            # тій самій консолі: відмова 30 до будь-яких змін, маркер лишається.
            $smRefusalFailures = @(foreach ($smRefusedScenario in @('SMInterruptedOtherComponent', 'SMInterruptedSameConsole')) {
                    $smRefused = $dataRestoreOrchestrationResults[$smRefusedScenario]
                    $smRefusedEvents = @(& $smEvents $smRefused)
                    if (-not ($null -eq $smRefused.PSObject.Properties['ProbeError'] -and $smRefused.ExitCode -eq 30 -and
                            @($smRefusedEvents | Where-Object { $_ -match '^(SETMODE|START|STOP|MOVE-ASIDE)' }).Count -eq 0 -and
                            @($smRefusedEvents | Where-Object { $_ -like 'FINAL-MARKER *' -and $_ -cne 'FINAL-MARKER absent' }).Count -eq 1)) {
                        "${smRefusedScenario}: $($smRefused | ConvertTo-Json -Compress -Depth 4)"
                    }
                })
            Test-BRAVOCondition `
                -Condition ($smRefusalFailures.Count -eq 0) `
                -Name "DataRestore/InterruptedComponentMustBeCoveredByRestore" `
                -Failure "відновлення, яке не охоплює компоненти обірваного прогону, має відмовити кодом 30 без змін і лишити маркер; $($smRefusalFailures -join ' || ')"
            # (SM5в) Маркер без наміру й знімка (усі служби вимкнув оператор): успішне відновлення його прибирає.
            Test-BRAVOCondition `
                -Condition (& $smSuccessCheck $dataRestoreOrchestrationResults['SMInterruptedAllDisabled'] $smAllDisabled $smAllDisabled @() @('BRAVO', 'exchangAPI', 'BravoWeb')) `
                -Name "DataRestore/InterruptedMarkerWithoutServicesIsClearedBySuccess" `
                -Failure "успішне відновлення MODEL має прибрати маркер обірваної реставрації й тоді, коли всі служби вимкнено; проба: $($dataRestoreOrchestrationResults['SMInterruptedAllDisabled'] | ConvertTo-Json -Compress -Depth 4)"
            $smRepairable = $dataRestoreOrchestrationResults['SMForeignSnapshotRepairable']
            Test-BRAVOCondition `
                -Condition (& $smSuccessCheck $smRepairable $smForeignExpected $smAllDisabled @('BRAVO', 'exchangAPI') @('BravoWeb') 10) `
                -Name "DataRestore/StartModeForeignRepairableSnapshotRecoveredBeforeRestore" `
                -Failure "знімок осиротілого (не suppressed) маркера має бути відновлений самовідновленням ДО знімка служб; служби з наміром запущено, маркер прибрано, код 10; проба: $($smRepairable | ConvertTo-Json -Compress -Depth 4)"

            # (SM6) Маркер без знімка (старша версія): типи не чіпаються, служба з наміром стартує, маркер прибрано.
            Test-BRAVOCondition `
                -Condition (& $smSuccessCheck $dataRestoreOrchestrationResults['SMMissingSnapshot'] @{ BRAVO = 'Automatic'; exchangAPI = 'Automatic'; BravoWeb = 'Manual' } $smAllDisabled @('BRAVO', 'exchangAPI', 'BravoWeb') @()) `
                -Name "DataRestore/StartModeMissingSnapshotKeepsModesAndHonoursIntent" `
                -Failure "чужий маркер без знімка: типи без змін, службу з RestartIntent запущено, маркер прибрано; проба: $($dataRestoreOrchestrationResults['SMMissingSnapshot'] | ConvertTo-Json -Compress -Depth 4)"

            # (SM7) Зіпсований маркер: ігнорується, перезаписується власним і прибирається.
            Test-BRAVOCondition `
                -Condition (& $smSuccessCheck $dataRestoreOrchestrationResults['SMMalformedMarker'] $smOriginal $smAllDisabled @('BRAVO', 'exchangAPI', 'BravoWeb') @()) `
                -Name "DataRestore/StartModeMalformedMarkerReplacedAndCleared" `
                -Failure "зіпсований маркер не має блокувати утримання: його замінює власний маркер, який прибирається; типи повертаються; проба: $($dataRestoreOrchestrationResults['SMMalformedMarker'] | ConvertTo-Json -Compress -Depth 4)"

            # (SM8) Збій під час restore: rollback завершено, типи повернуто, служби
            # запущено, маркер прибрано; код 43.
            $smRestoreFail = $dataRestoreOrchestrationResults['SMFailureDuringRestore']
            $smRestoreFailEvents = @(& $smEvents $smRestoreFail)
            Test-BRAVOCondition `
                -Condition (
                    $null -eq $smRestoreFail.PSObject.Properties['ProbeError'] -and
                    $smRestoreFail.ExitCode -eq 43 -and
                    (& $smModesEqual (& $smModes $smRestoreFailEvents 'MODES-AT-MOVE-ASIDE') $smAllDisabled) -and
                    (& $smModesEqual (& $smModes $smRestoreFailEvents 'FINAL-MODES') $smOriginal) -and
                    @($smRestoreFailEvents | Where-Object { $_ -like 'START-BLOCKED-DISABLED *' }).Count -eq 0 -and
                    @($smRestoreFailEvents | Where-Object { $_ -match '^START (BRAVO|exchangAPI|BravoWeb)$' }).Count -eq 3 -and
                    @($smRestoreFailEvents | Where-Object { $_ -ceq 'FINAL-MARKER absent' }).Count -eq 1
                ) `
                -Name "DataRestore/StartModeRestoredWhenRestoreFails" `
                -Failure "збій restore (виняток у розпакуванні, rollback завершено): finally має повернути точні типи й запустити служби, маркер прибрано, код 43; проба: $($smRestoreFail | ConvertTo-Json -Compress -Depth 4)"

            # (SM8a) #342: помилка провайдера ("The network path was not found",
            # IOException) уже ПІСЛЯ зупинки й утримання служб: класифікована
            # відмова компонента (43), rollback, finally повертає точні типи
            # запуску й запускає служби за наміром, маркер прибрано.
            $smProviderFail = $dataRestoreOrchestrationResults['SMProviderErrorAfterQuiescence']
            $smProviderFailEvents = @(& $smEvents $smProviderFail)
            Test-BRAVOCondition `
                -Condition (
                    $null -eq $smProviderFail.PSObject.Properties['ProbeError'] -and
                    $smProviderFail.ExitCode -eq 43 -and
                    (& $smModesEqual (& $smModes $smProviderFailEvents 'MODES-AT-MOVE-ASIDE') $smAllDisabled) -and
                    @($smProviderFailEvents | Where-Object { $_ -ceq 'ROLLBACK' }).Count -eq 1 -and
                    @($smProviderFailEvents | Where-Object { $_ -like 'LOG-ERROR *network path was not found*' }).Count -ge 1 -and
                    (& $smModesEqual (& $smModes $smProviderFailEvents 'FINAL-MODES') $smOriginal) -and
                    @($smProviderFailEvents | Where-Object { $_ -match '^START (BRAVO|exchangAPI|BravoWeb)$' }).Count -eq 3 -and
                    @($smProviderFailEvents | Where-Object { $_ -ceq 'FINAL-MARKER absent' }).Count -eq 1
                ) `
                -Name "DataRestore/StartModeRestoredWhenProviderErrorAfterQuiescence" `
                -Failure "помилка провайдера після утримання служб: відмова компонента з кодом 43 і rollback, finally повертає точні типи запуску й запускає служби, маркер прибрано; проба: $($smProviderFail | ConvertTo-Json -Compress -Depth 4)"

            # (SM9) Збій старту служби: типи повернуто ДО спроби старту, код 43,
            # маркер лишається suppressed (Health алертить), а не зникає й не стартує сам.
            $smStartFail = $dataRestoreOrchestrationResults['SMFailureDuringServiceRestart']
            $smStartFailEvents = @(& $smEvents $smStartFail)
            Test-BRAVOCondition `
                -Condition (
                    $null -eq $smStartFail.PSObject.Properties['ProbeError'] -and
                    $smStartFail.ExitCode -eq 43 -and
                    (& $smModesEqual (& $smModes $smStartFailEvents 'FINAL-MODES') $smOriginal) -and
                    (& $smIndex $smStartFailEvents '^SETMODE ' -Last) -lt (& $smIndex $smStartFailEvents '^START ') -and
                    @($smStartFailEvents | Where-Object { $_ -ceq 'FINAL-MARKER present suppressed=True snapshot=3' }).Count -eq 1
                ) `
                -Name "DataRestore/StartModeRestoredWhenServiceStartFails" `
                -Failure "збій старту служби: типи запуску вже повернуто (до старту), код 43, маркер лишається suppressed зі знімком; проба: $($smStartFail | ConvertTo-Json -Compress -Depth 4)"

            # --- #345 review: шляхи відмови (fail-closed) ---
            $smNoDataChange = {
                param([object[]]$Events)
                return (@($Events | Where-Object { $_ -match '^(MOVE-ASIDE|EXTRACT)$' }).Count -eq 0)
            }
            # (SM10) Живий чужий власник: аборт 43 ДО змін; маркер і типи не чіпаються.
            $smLive = $dataRestoreOrchestrationResults['SMLiveForeignOwner']
            $smLiveEvents = @(& $smEvents $smLive)
            Test-BRAVOCondition `
                -Condition (
                    $null -eq $smLive.PSObject.Properties['ProbeError'] -and $smLive.ExitCode -eq 43 -and
                    (& $smNoDataChange $smLiveEvents) -and
                    @($smLiveEvents | Where-Object { $_ -match '^(SETMODE|START|STOP) ' }).Count -eq 0 -and
                    (& $smModesEqual (& $smModes $smLiveEvents 'FINAL-MODES') $smAllDisabled) -and
                    @($smLiveEvents | Where-Object { $_ -ceq 'FINAL-MARKER present suppressed=False snapshot=2' }).Count -eq 1
                ) `
                -Name "DataRestore/StartModeLiveForeignOwnerBlocksRestore" `
                -Failure "маркер ЖИВОГО власника має блокувати DataRestore (43) до будь-яких змін: типи/служби/маркер недоторкані; проба: $($smLive | ConvertTo-Json -Compress -Depth 4)"

            # (SM11) Збій утримання (sc повернув помилку): аборт 43 ДО змін даних; типи повернуто, маркер прибрано.
            $smHold = $dataRestoreOrchestrationResults['SMHoldFailureAborts']
            $smHoldEvents = @(& $smEvents $smHold)
            Test-BRAVOCondition `
                -Condition (
                    $null -eq $smHold.PSObject.Properties['ProbeError'] -and $smHold.ExitCode -eq 43 -and
                    (& $smNoDataChange $smHoldEvents) -and
                    @($smHoldEvents | Where-Object { $_ -like 'STOP *' }).Count -eq 0 -and
                    (& $smModesEqual (& $smModes $smHoldEvents 'FINAL-MODES') $smOriginal) -and
                    @($smHoldEvents | Where-Object { $_ -ceq 'FINAL-MARKER absent' }).Count -eq 1
                ) `
                -Name "DataRestore/StartModeHoldFailureAbortsBeforeDataChange" `
                -Failure "збій тимчасового Disabled має скасувати restore (43) до зупинки служб і змін даних; типи повернуто; проба: $($smHold | ConvertTo-Json -Compress -Depth 4)"

            # (SM12) Збій знімка типів: аборт 43 ДО змін даних.
            $smSnap = $dataRestoreOrchestrationResults['SMSnapshotFailureAborts']
            $smSnapEvents = @(& $smEvents $smSnap)
            Test-BRAVOCondition `
                -Condition (
                    $null -eq $smSnap.PSObject.Properties['ProbeError'] -and $smSnap.ExitCode -eq 43 -and
                    (& $smNoDataChange $smSnapEvents) -and
                    @($smSnapEvents | Where-Object { $_ -match '^(SETMODE|STOP) ' }).Count -eq 0 -and
                    (& $smModesEqual (& $smModes $smSnapEvents 'FINAL-MODES') $smOriginal)
                ) `
                -Name "DataRestore/StartModeSnapshotFailureAbortsBeforeDataChange" `
                -Failure "збій знімка типів запуску має скасувати restore (43) до змін; проба: $($smSnap | ConvertTo-Json -Compress -Depth 4)"

            # (SM12b) #345 P1: керована служба з нечитаним/Other start type не потрапляє у знімок,
            # але буде зупинена — restore має скасуватися (43) ДО змін даних; жодна служба не
            # лишається Disabled (типи повернуто), маркера не лишилось.
            $smOther = $dataRestoreOrchestrationResults['SMUnreadableModeAborts']
            $smOtherEvents = @(& $smEvents $smOther)
            Test-BRAVOCondition `
                -Condition (
                    $null -eq $smOther.PSObject.Properties['ProbeError'] -and $smOther.ExitCode -eq 43 -and
                    (& $smNoDataChange $smOtherEvents) -and
                    @($smOtherEvents | Where-Object { $_ -match '^STOP ' }).Count -eq 0 -and
                    @($smOtherEvents | Where-Object { $_ -like 'LOG-ERROR*exchangAPI*' }).Count -ge 1 -and
                    (& $smModesEqual (& $smModes $smOtherEvents 'FINAL-MODES') @{ BRAVO = 'AutomaticDelayed'; exchangAPI = 'Other'; BravoWeb = 'Manual' }) -and
                    @($smOtherEvents | Where-Object { $_ -ceq 'FINAL-MARKER absent' }).Count -eq 1
                ) `
                -Name "DataRestore/StartModeUnreadableModeAbortsBeforeDataChange" `
                -Failure "керована служба з типом запуску Other/нечитаним має скасувати restore (43) ДО змін даних, без залишку Disabled і маркера; проба: $($smOther | ConvertTo-Json -Compress -Depth 4)"

            # (SM12c) #345 P2: чужий знімок із записом поза керованим набором не потрапляє
            # у збережений маркер (перевірка маркера на момент move-aside), решта відновлюється.
            $smDisallowed = $dataRestoreOrchestrationResults['SMForeignDisallowedEntry']
            $smDisallowedEvents = @(& $smEvents $smDisallowed)
            Test-BRAVOCondition `
                -Condition (
                    (& $smSuccessCheck $smDisallowed $smForeignExpected $smAllDisabled @('BRAVO', 'exchangAPI') @('BravoWeb') 10) -and
                    @($smDisallowedEvents | Where-Object { $_ -ceq 'AT-MOVE-ASIDE-MARKER-SNAPSHOT BRAVO,exchangAPI' }).Count -eq 1 -and
                    @($smDisallowedEvents | Where-Object { $_ -like '*EvilSvc*' -and $_ -notlike 'LOG-WARNING*' }).Count -eq 0 -and
                    @($smDisallowedEvents | Where-Object { $_ -like 'LOG-WARNING*EvilSvc*' }).Count -ge 1
                ) `
                -Name "DataRestore/StartModeForeignDisallowedSnapshotEntryNotPersisted" `
                -Failure "запис чужого знімка поза керованим набором має бути відкинутий ДО запису маркера (WARNING), збережений маркер його не містить; проба: $($smDisallowed | ConvertTo-Json -Compress -Depth 4)"

            # (SM12d) #345 P1 (F2): успадкований restartSuppressed-маркер мертвого власника +
            # збій ПІЗНІШЕ в цьому прогоні (розпакування кидає, rollback чистий) — утримання
            # не знімається: служби не стартують, типи лишаються Disabled, маркер лишається
            # suppressed (зі знімком), код 43.
            $smInherit = $dataRestoreOrchestrationResults['SMInheritedSuppressedFailureKeepsHold']
            $smInheritEvents = @(& $smEvents $smInherit)
            Test-BRAVOCondition `
                -Condition (
                    $null -eq $smInherit.PSObject.Properties['ProbeError'] -and $smInherit.ExitCode -eq 43 -and
                    @($smInheritEvents | Where-Object { $_ -ceq 'EXTRACT' }).Count -eq 1 -and
                    @($smInheritEvents | Where-Object { $_ -ceq 'ROLLBACK' }).Count -ge 1 -and
                    @($smInheritEvents | Where-Object { $_ -like 'START *' }).Count -eq 0 -and
                    @($smInheritEvents | Where-Object { $_ -match '^SETMODE .*=(Automatic|AutomaticDelayed|Manual)$' }).Count -eq 0 -and
                    (& $smModesEqual (& $smModes $smInheritEvents 'FINAL-MODES') $smAllDisabled) -and
                    @($smInheritEvents | Where-Object { $_ -ceq 'FINAL-MARKER present suppressed=True snapshot=2' }).Count -eq 1
                ) `
                -Name "DataRestore/StartModeInheritedSuppressionPersistsWhenThisRunFails" `
                -Failure "успадкований restartSuppressed-маркер: збій цього прогону (навіть із чистим rollback) не має знімати утримання — служби не стартують, типи Disabled, маркер suppressed лишається, код 43; проба: $($smInherit | ConvertTo-Json -Compress -Depth 4)"

            # (SM12e) #345 P1 (F3): утримання втрачено між компонентами (під час розпакування
            # першого) — другий компонент не торкається (жодного move-aside/extraction для нього), код 43.
            $smLost = $dataRestoreOrchestrationResults['SMHoldLostBetweenComponents']
            $smLostEvents = @(& $smEvents $smLost)
            Test-BRAVOCondition `
                -Condition (
                    $null -eq $smLost.PSObject.Properties['ProbeError'] -and $smLost.ExitCode -eq 43 -and
                    @($smLostEvents | Where-Object { $_ -ceq 'HOLD-LOST exchangAPI' }).Count -eq 1 -and
                    @($smLostEvents | Where-Object { $_ -ceq 'MOVE-ASIDE' }).Count -eq 1 -and
                    @($smLostEvents | Where-Object { $_ -ceq 'EXTRACT' }).Count -eq 1 -and
                    @($smLostEvents | Where-Object { $_ -like 'LOG-ERROR*утримання служб від автостарту втрачено перед компонентом BLOG*' }).Count -ge 1
                ) `
                -Name "DataRestore/StartModeHoldLostBetweenComponentsAbortsBeforeNextComponent" `
                -Failure "утримання від автостарту втрачено між компонентами: наступний компонент (BLOG) не має торкатися — fail-closed (43) ДО його move-aside/extraction; проба: $($smLost | ConvertTo-Json -Compress -Depth 4)"

            # (SM12f) #345 P1 (F1): прод імпортує BRAVO.System як модуль — приватні (неекспортовані)
            # функції звідти не резолвляться. Проба вставляє дослівні функції в один scope, тож
            # приватний виклик вона не ловить; цей статичний тест ловить: runtime DataRestore
            # не викликає жодної функції BRAVO.System, якої немає у FunctionsToExport.
            # Обидва файли репо — через кеш розбору прогону (той самий ParseFile).
            $smSystemPsm1Ast = Get-BRAVOSelfTestParsedFileAst -Path (Join-Path $root 'modules\BRAVO.System\BRAVO.System.psm1')
            $smSystemAllFunctions = @($smSystemPsm1Ast.FindAll({ param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst] }, $true) | ForEach-Object { [string]$_.Name })
            $smSystemPsd1Text = [IO.File]::ReadAllText((Join-Path $root 'modules\BRAVO.System\BRAVO.System.psd1'), [Text.Encoding]::UTF8)
            $smSystemExported = @()
            if ($smSystemPsd1Text -match '(?s)FunctionsToExport\s*=\s*@\((?<List>[^)]*)\)') {
                $smSystemExported = @([regex]::Matches($Matches['List'], "'([^']+)'") | ForEach-Object { $_.Groups[1].Value })
            }
            $smSystemPrivate = @($smSystemAllFunctions | Where-Object { $smSystemExported -notcontains $_ })
            $smRuntimeAst = Get-BRAVOSelfTestParsedFileAst -Path (Join-Path $root 'modules\BRAVO.DataRestore\BRAVO.DataRestore.Runtime.ps1')
            $smRuntimeLocalFunctions = @($smRuntimeAst.FindAll({ param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst] }, $true) | ForEach-Object { [string]$_.Name })
            $smPrivateCalls = @($smRuntimeAst.FindAll({ param($node) $node -is [Management.Automation.Language.CommandAst] }, $true) |
                    ForEach-Object { [string]$_.GetCommandName() } |
                    Where-Object { $smSystemPrivate -contains $_ -and $smRuntimeLocalFunctions -notcontains $_ } | Select-Object -Unique)
            Test-BRAVOCondition `
                -Condition ($smSystemExported.Count -gt 10 -and $smSystemPrivate.Count -gt 0 -and $smPrivateCalls.Count -eq 0) `
                -Name "DataRestore/RuntimeCallsOnlyExportedBravoSystemFunctions" `
                -Failure "runtime DataRestore викликає приватні (неекспортовані з BRAVO.System) функції — у проді вони не резолвляться (CommandNotFound, код 43): $($smPrivateCalls -join ', ') (експортовано: $($smSystemExported.Count), приватних: $($smSystemPrivate.Count))"

            # (SM13) Утримання не діє (sc «успішний», але тип не змінився): Confirm виявляє — аборт 43 ДО змін.
            $smConf = $dataRestoreOrchestrationResults['SMConfirmFailureAborts']
            $smConfEvents = @(& $smEvents $smConf)
            Test-BRAVOCondition `
                -Condition (
                    $null -eq $smConf.PSObject.Properties['ProbeError'] -and $smConf.ExitCode -eq 43 -and
                    (& $smNoDataChange $smConfEvents) -and
                    (& $smModesEqual (& $smModes $smConfEvents 'FINAL-MODES') $smOriginal)
                ) `
                -Name "DataRestore/StartModeConfirmFailureAbortsBeforeDataChange" `
                -Failure "якщо утримання не діє (Confirm-BRAVOServicesQuiesced), restore має скасуватися (43) до змін даних; проба: $($smConf | ConvertTo-Json -Compress -Depth 4)"

            # (SM14) Збій повернення типу у finally: 43, тип лишається Disabled, маркер лишається (suppressed зі знімком).
            $smTypeFail = $dataRestoreOrchestrationResults['SMTypeRestoreFailureKeepsMarker']
            $smTypeFailEvents = @(& $smEvents $smTypeFail)
            Test-BRAVOCondition `
                -Condition (
                    $null -eq $smTypeFail.PSObject.Properties['ProbeError'] -and $smTypeFail.ExitCode -eq 43 -and
                    (& $smModesEqual (& $smModes $smTypeFailEvents 'FINAL-MODES') @{ BRAVO = 'AutomaticDelayed'; exchangAPI = 'Disabled'; BravoWeb = 'Automatic' }) -and
                    @($smTypeFailEvents | Where-Object { $_ -ceq 'FINAL-MARKER present suppressed=True snapshot=3' }).Count -eq 1
                ) `
                -Name "DataRestore/StartModeTypeRestoreFailureGives43AndKeepsMarker" `
                -Failure "збій повернення типу запуску у finally: код 43, маркер зі знімком лишається; проба: $($smTypeFail | ConvertTo-Json -Compress -Depth 4)"

            # (SM15) Незавершений rollback: служби свідомо лишаються Disabled і зупиненими, маркер лишається.
            $smRb = $dataRestoreOrchestrationResults['SMRollbackIncomplete']
            $smRbEvents = @(& $smEvents $smRb)
            Test-BRAVOCondition `
                -Condition (
                    $null -eq $smRb.PSObject.Properties['ProbeError'] -and $smRb.ExitCode -eq 43 -and
                    (& $smModesEqual (& $smModes $smRbEvents 'FINAL-MODES') $smAllDisabled) -and
                    @($smRbEvents | Where-Object { $_ -like 'START *' }).Count -eq 0 -and
                    @($smRbEvents | Where-Object { $_ -ceq 'FINAL-MARKER present suppressed=True snapshot=3' }).Count -eq 1
                ) `
                -Name "DataRestore/StartModeIncompleteRollbackLeavesTypesDisabledAndMarker" `
                -Failure "незавершений rollback: типи лишаються Disabled, служби не стартують, маркер suppressed зі знімком лишається; проба: $($smRb | ConvertTo-Json -Compress -Depth 4)"

            # (SM16) RepairFailed: частина типів не повернута самовідновленням — решту
            # (і провалений запис) повертає finally зі злитого знімка; служби стартують; код 10.
            Test-BRAVOCondition `
                -Condition (& $smSuccessCheck $dataRestoreOrchestrationResults['SMRepairFailedRecovers'] $smForeignExpected $smAllDisabled @('BRAVO', 'exchangAPI') @('BravoWeb') 10) `
                -Name "DataRestore/StartModeRepairFailedRecoveredInFinally" `
                -Failure "RepairFailed: тип, не повернутий самовідновленням, має бути повернутий у finally зі злитого знімка, служби запущено, маркер прибрано, код 10; проба: $($dataRestoreOrchestrationResults['SMRepairFailedRecovers'] | ConvertTo-Json -Compress -Depth 4)"
        } finally {
            if (Test-Path -LiteralPath $dataRestoreOrchestrationRoot -PathType Container) {
                Remove-Item -LiteralPath $dataRestoreOrchestrationRoot -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
    }
    } catch { Register-BRAVOSelfTestSectionFault -ErrorRecord $_ } finally { Complete-BRAVOSelfTestSection -Name 'DataRestore/NotificationCriticalRoutesToAlerts' } }

    if (Enter-BRAVOSelfTestSection -Name 'DataRestore/SftpConnectionTimeoutKeepsLockWhileWinSCPAlive') { try {
    # #290: поведінковий аналог Health/SftpConnectionTimeoutKeepsLockWhileWinSCPAlive.
    # Справжні Invoke-BRAVODataRestoreWinSCPScript, Start-BRAVOProcessOutputCapture
    # і BRAVO_WINSCP lock; WinSCP.com — стаб, що висне. Невбивний процес
    # імітується заміною $process.Kill() на throw у тексті функції.
    # Test-BRAVOWinSCPAvailable навмисно каже "вільно": другий запуск має
    # зупинити саме lock, а не перелік процесів.
    & {
        $keepLockOwnedStart = $script:BRAVOSelfTestOwnedRuntimeModules.Count
        $keepLockRoot = Join-Path ([IO.Path]::GetTempPath()) ("BRAVOSelfTest_DrKeepLock_{0}" -f [guid]::NewGuid().ToString('N'))
        $keepLockStubPath = Join-Path $keepLockRoot 'WinSCP.com'
        $keepLockHadLogPath = Test-Path -LiteralPath 'Variable:global:logPath'
        $keepLockPreviousLogPath = if ($keepLockHadLogPath) { $global:logPath } else { $null }
        $keepLockModule = $null
        # Стаби затіняють однойменні експорти BRAVO.ArchiveRuntime: оригінали
        # повертає Clear-BRAVOSelfTestOwnedRuntimeModules у finally.
        $keepLockFunctionNames = @(
            'Write-DataRestoreLog', 'Get-BRAVODataRestoreTemporaryRoot', 'New-BRAVOWinSCPTemporaryScriptPath',
            'Remove-BRAVOWinSCPSensitiveTemporaryScript', 'ConvertTo-BRAVOSshHostKeyFingerprint',
            'Test-BRAVOWinSCPAvailable', 'Invoke-BRAVODataRestoreWinSCPScript')
        $keepLockFunctionBaseline = @{}
        # [Diagnostics.Process], а не Get-Process: його затіняє стаб
        # $dataRestoreModule цього ж suite. Власний процес розпізнається за
        # унікальним каталогом фікстури у шляху.
        $keepLockRootName = Split-Path -Leaf $keepLockRoot
        $keepLockGetStubProcesses = {
            @([Diagnostics.Process]::GetProcessesByName('WinSCP.com') | Where-Object {
                    try { $_.MainModule.FileName.Contains($keepLockRootName) } catch { $false }
                })
        }
        try {
            Import-Module -Name (Join-Path $root 'modules\BRAVO.Compatibility\BRAVO.Compatibility.psd1') -Force -ErrorAction Stop
            Import-Module -Name (Join-Path $root 'modules\BRAVO.ArchiveRuntime\BRAVO.ArchiveRuntime.psd1') -Force -ErrorAction Stop
            [void](New-Item -ItemType Directory -Path (Join-Path $keepLockRoot 'logs') -Force -ErrorAction Stop)
            $global:logPath = Join-Path $keepLockRoot 'logs'

            $keepLockCompilerParameters = New-Object System.CodeDom.Compiler.CompilerParameters
            $keepLockCompilerParameters.GenerateExecutable = $true
            $keepLockCompilerParameters.OutputAssembly = Join-Path $keepLockRoot 'stub.exe'
            [void](New-Object Microsoft.CSharp.CSharpCodeProvider).CompileAssemblyFromSource(
                $keepLockCompilerParameters,
                'public static class BRAVODrHangStub { public static void Main() { System.Threading.Thread.Sleep(120000); } }')
            Copy-Item -LiteralPath $keepLockCompilerParameters.OutputAssembly -Destination $keepLockStubPath -Force -ErrorAction Stop

            $keepLockRuntimeText = [IO.File]::ReadAllText(
                (Join-Path $root 'modules\BRAVO.DataRestore\BRAVO.DataRestore.Runtime.ps1'), [Text.Encoding]::UTF8)
            $keepLockKillCall = '$process.Kill();'
            $keepLockAnchor = [regex]::Match($keepLockRuntimeText,
                '(?s)function Invoke-BRAVODataRestoreWinSCPScript \{.*?(?=\r?\nfunction )').Value
            if (-not $keepLockAnchor.Contains($keepLockKillCall)) { throw "у функції немає '$keepLockKillCall'" }
            $keepLockStubs = @'
function Write-DataRestoreLog { param([string]$Message, [string]$Level = 'INFO', [switch]$Console) }
function Get-BRAVODataRestoreTemporaryRoot { $script:keepLockRoot }
function New-BRAVOWinSCPTemporaryScriptPath { Join-Path $script:keepLockRoot ([guid]::NewGuid().ToString('N') + '.txt') }
function Remove-BRAVOWinSCPSensitiveTemporaryScript { param($Path) Remove-Item -LiteralPath $Path -Force }
function ConvertTo-BRAVOSshHostKeyFingerprint { param($Value) $Value }
function Test-BRAVOWinSCPAvailable { param($WinSCPPath) [pscustomobject]@{ Available = $true } }
'@
            foreach ($keepLockFunctionName in $keepLockFunctionNames) {
                $keepLockPriorFunction = Get-Item -LiteralPath "function:$keepLockFunctionName" -ErrorAction SilentlyContinue
                if ($null -ne $keepLockPriorFunction) { $keepLockFunctionBaseline[$keepLockFunctionName] = $keepLockPriorFunction.ScriptBlock }
            }
            $keepLockModule = New-BRAVOSelfTestRuntimeModule `
                -SourceText ($keepLockStubs + "`n" + $keepLockAnchor.Replace($keepLockKillCall, "throw 'self-test: Kill failed';")) `
                -FunctionNames $keepLockFunctionNames
            $keepLockInvoke = {
                param($TestRoot, $StubPath)
                $script:keepLockRoot = $TestRoot
                $script:winSCPPath = $StubPath
                $script:winSCPIniPath = 'nul'
                $script:winSCPScriptEncoding = 'utf-8'
                $script:sftpHostKey = 'self-test'
                $script:sftpConnectionTimeoutSeconds = 1
                $script:dataRestoreSftpUrl = 'sftp://selftest@127.0.0.1/'
                Invoke-BRAVODataRestoreWinSCPScript -Commands @('ls') -TimeoutSeconds 1
            }
            $keepLockFirst = & $keepLockModule $keepLockInvoke $keepLockRoot $keepLockStubPath
            [GC]::Collect()
            [GC]::WaitForPendingFinalizers()
            $keepLockAliveAfterFirst = @(& $keepLockGetStubProcesses).Count
            $keepLockProbe = Enter-BRAVOWinSCPProcessLock -LogPath $global:logPath
            if ($keepLockProbe.Success) { $keepLockProbe.Stream.Dispose() }
            $keepLockSecond = & $keepLockModule $keepLockInvoke $keepLockRoot $keepLockStubPath
            $keepLockAliveAfterSecond = @(& $keepLockGetStubProcesses).Count

            Test-BRAVOCondition `
                -Condition (
                    -not $keepLockFirst.Success -and
                    $keepLockAliveAfterFirst -eq 1 -and
                    -not $keepLockProbe.Success -and
                    -not $keepLockSecond.Success -and
                    [string]$keepLockSecond.Error -like '*атомарним lock*' -and
                    $keepLockAliveAfterSecond -eq 1
                ) `
                -Name 'DataRestore/SftpConnectionTimeoutKeepsLockWhileWinSCPAlive' `
                -Failure "якщо після таймауту WinSCP не завершився, BRAVO_WINSCP lock лишається захопленим і другий сеанс не стартує; перший: $($keepLockFirst.Error); lock вільний: $($keepLockProbe.Success); другий: $($keepLockSecond.Error); процесів після першого/другого: $keepLockAliveAfterFirst/$keepLockAliveAfterSecond"
        } finally {
            foreach ($keepLockProcess in @(& $keepLockGetStubProcesses)) {
                try { $keepLockProcess.Kill(); [void]$keepLockProcess.WaitForExit(5000) } catch { Write-Host "self-test cleanup: не вдалося завершити стаб WinSCP: $($_.Exception.Message)" }
            }
            if ($null -ne $keepLockModule) {
                & $keepLockModule {
                    $held = Get-Variable -Name dataRestoreWinSCPLockHeldForLiveProcess -Scope Script -ErrorAction SilentlyContinue
                    if ($null -ne $held -and $null -ne $held.Value) { $held.Value.WinSCPProcessLock.Dispose() }
                }
            }
            Clear-BRAVOSelfTestOwnedRuntimeModules -StartIndex $keepLockOwnedStart -FunctionBaseline $keepLockFunctionBaseline
            if ($keepLockHadLogPath) { $global:logPath = $keepLockPreviousLogPath }
            else { Remove-Variable -Name logPath -Scope Global -ErrorAction SilentlyContinue }
            Remove-Item -LiteralPath $keepLockRoot -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
    } catch { Register-BRAVOSelfTestSectionFault -ErrorRecord $_ } finally { Complete-BRAVOSelfTestSection -Name 'DataRestore/SftpConnectionTimeoutKeepsLockWhileWinSCPAlive' } }

    if (Enter-BRAVOSelfTestSection -Name 'DataRestore/OperationLockWaitLogsOnceWithHolder') { try {
    # Очікування операційного lock: одне повідомлення з власником (консоль і
    # журнал), а власні метадані читаються, поки lock утримується. Start-Sleep
    # підмінено: на 3-му опитуванні holder відпускає lock.
    & {
        $opLockOwnedStart = $script:BRAVOSelfTestOwnedRuntimeModules.Count
        $opLockRoot = Join-Path ([IO.Path]::GetTempPath()) ("BRAVOSelfTest_DrOpLock_{0}" -f [guid]::NewGuid().ToString('N'))
        $opLockHolder = $null
        $opLockFunctionNames = @('Start-Sleep', 'Write-DataRestoreLog', 'Enter-BRAVODataRestoreOperationLock', 'Read-BRAVOOperationLockHolder')
        $opLockFunctionBaseline = @{}
        foreach ($opLockFunctionName in $opLockFunctionNames) {
            $opLockPriorFunction = Get-Item -LiteralPath "function:$opLockFunctionName" -ErrorAction SilentlyContinue
            if ($null -ne $opLockPriorFunction) { $opLockFunctionBaseline[$opLockFunctionName] = $opLockPriorFunction.ScriptBlock }
        }
        try {
            [void](New-Item -ItemType Directory -Path $opLockRoot -Force -ErrorAction Stop)
            $opLockPath = Join-Path $opLockRoot 'BRAVO_OPERATION.lock'
            $opLockStubs = @'
function Start-Sleep {
    param([int]$Seconds)
    $script:opLockSleepCalls++
    if ($script:opLockSleepCalls -ge 3) { $script:opLockHolder.Dispose() }
}
function Write-DataRestoreLog { param([string]$Message, [string]$Level = 'INFO', [switch]$Console) $script:opLockEntries.Add("$Level|$Message") }
'@
            $opLockModule = New-BRAVOSelfTestRuntimeModule `
                -SourceText (
                    [IO.File]::ReadAllText((Join-Path $root 'modules\BRAVO.DataRestore\BRAVO.DataRestore.Runtime.ps1'), [Text.Encoding]::UTF8) + "`n" +
                    [IO.File]::ReadAllText((Join-Path $root 'modules\BRAVO.System\BRAVO.System.psm1'), [Text.Encoding]::UTF8) + "`n" +
                    $opLockStubs) `
                -FunctionNames $opLockFunctionNames `
                -PreferLastDefinitionOnDuplicate
            $opLockHolder = [IO.File]::Open($opLockPath, [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::Read)
            $opLockBytes = [Text.Encoding]::UTF8.GetBytes('{"pid":4242,"operation":"Archive","startedAt":"2026-09-30T23:00:00.0000000+03:00"}')
            $opLockHolder.Write($opLockBytes, 0, $opLockBytes.Length)
            $opLockHolder.Flush()

            $opLockRun = & $opLockModule {
                param($LockPath, $Holder)
                $script:opLockHolder = $Holder
                $script:opLockSleepCalls = 0
                $script:opLockEntries = New-Object 'System.Collections.Generic.List[string]'
                $script:operationLockSettings = @{ Path = $LockPath }
                $script:schedulerSettings = @{ OperationLockWaitMinutes = 360 }
                $script:ScriptVersion = 'self-test'
                $script:ConfigPath = 'self-test'
                $output = @(Enter-BRAVODataRestoreOperationLock 6>&1)
                $result = @($output | Where-Object { $_ -isnot [Management.Automation.InformationRecord] })[0]
                try {
                    $held = Read-BRAVOOperationLockHolder -Path $LockPath
                    $secondWriterBlocked = $false
                    try {
                        ([IO.File]::Open($LockPath, [IO.FileMode]::Open, [IO.FileAccess]::ReadWrite, [IO.FileShare]::ReadWrite)).Dispose()
                    } catch {
                        $secondWriterBlocked = $true
                    }
                } finally {
                    if ($null -ne $result.Stream) { $result.Stream.Dispose() }
                }
                [pscustomobject]@{
                    Success = [bool]$result.Success
                    SleepCalls = $script:opLockSleepCalls
                    Console = @($output | Where-Object { $_ -is [Management.Automation.InformationRecord] } | ForEach-Object { [string]$_.MessageData })
                    Entries = @($script:opLockEntries)
                    Held = $held
                    SecondWriterBlocked = $secondWriterBlocked
                }
            } $opLockPath $opLockHolder

            Test-BRAVOCondition `
                -Condition (
                    $opLockRun.Success -and $opLockRun.SleepCalls -ge 3 -and
                    $opLockRun.Console.Count -eq 1 -and
                    $opLockRun.Console[0].Contains('operation=Archive') -and
                    $opLockRun.Console[0].Contains('pid=4242') -and
                    $opLockRun.Entries.Count -eq 1 -and
                    $opLockRun.Entries[0] -ceq ('INFO|' + $opLockRun.Console[0])
                ) `
                -Name 'DataRestore/OperationLockWaitLogsOnceWithHolder' `
                -Failure "очікування операційного lock має давати рівно одне повідомлення з власником (консоль і INFO); опитувань: $($opLockRun.SleepCalls); консоль: $($opLockRun.Console -join ' | '); журнал: $($opLockRun.Entries -join ' | ')"
            Test-BRAVOCondition `
                -Condition (
                    $null -ne $opLockRun.Held -and
                    $opLockRun.Held.Operation -ceq 'DataRestore' -and
                    $opLockRun.Held.Pid -eq $PID -and
                    $opLockRun.SecondWriterBlocked
                ) `
                -Name 'DataRestore/OperationLockHolderReadableWhileHeld' `
                -Failure "поки DataRestore тримає lock, метадані власника мають читатися, а другий записувач — не проходити; власник: $($opLockRun.Held | ConvertTo-Json -Compress); другий записувач заблокований: $($opLockRun.SecondWriterBlocked)"
        } finally {
            if ($null -ne $opLockHolder) { $opLockHolder.Dispose() }
            Clear-BRAVOSelfTestOwnedRuntimeModules -StartIndex $opLockOwnedStart -FunctionBaseline $opLockFunctionBaseline
            Remove-Item -LiteralPath $opLockRoot -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
    } catch { Register-BRAVOSelfTestSectionFault -ErrorRecord $_ } finally { Complete-BRAVOSelfTestSection -Name 'DataRestore/OperationLockWaitLogsOnceWithHolder' } }
