# Домен-фрагмент self-test: RestoreVerify (P1.1 — планова перевірка
# відновлюваності): state-API BRAVO.RestoreVerify (атомарний запис,
# політика LastVerifiedAt, fail-closed на пошкодженому state),
# health-оцінка віку верифікації, канонічний DaysOfWeek-mask (BRAVO.System),
# статичні контракти BRAVO_RESTORE_TEST/TASKS_INSTALL/TASKS_UNINSTALL і
# loader-нормалізація legacy-конфігів без RestoreVerify-вузлів.
# Dot-sourced з кореневого BRAVO_SELF_TEST.ps1 -- НЕ запускається напряму.
# Успадковує з викликача: $root, Test-BRAVOCondition, $script:failures,
# New-BRAVOSelfTestSchedulerFixtureConfig (fixture legacy-конфігів).

    Import-Module -Name (Join-Path $root 'modules\BRAVO.RestoreVerify\BRAVO.RestoreVerify.psd1') -Force
    Import-Module -Name (Join-Path $root 'modules\BRAVO.System\BRAVO.System.psd1')

    # --- State-API: атомарний roundtrip і політика LastVerifiedAt ---
    $restoreVerifyTestRoot = Join-Path `
        -Path ([IO.Path]::GetTempPath()) `
        -ChildPath ("BRAVO_RESTORE_VERIFY_SELF_TEST_{0}" -f [guid]::NewGuid().ToString("N"))
    try {
        [void](New-Item -ItemType Directory -Path $restoreVerifyTestRoot -Force)
        $restoreVerifyStatePath = Get-BRAVORestoreVerifyStatePath -StateRoot $restoreVerifyTestRoot

        Save-BRAVORestoreVerifyState -Path $restoreVerifyStatePath `
            -RunAt (Get-Date).AddHours(-2) -Status PASS -ExitCode 0 `
            -GenerationId 'GEN_SELFTEST_1' -VerificationSucceeded $true
        $restoreVerifyPassState = Get-BRAVORestoreVerifyState -Path $restoreVerifyStatePath
        $restoreVerifyStateBytes = [IO.File]::ReadAllBytes($restoreVerifyStatePath)
        Test-BRAVOCondition `
            -Condition (
                [bool]$restoreVerifyPassState.Exists -and
                -not [bool]$restoreVerifyPassState.Corrupt -and
                [string]$restoreVerifyPassState.State.LastStatus -eq 'PASS' -and
                [string]$restoreVerifyPassState.State.GenerationId -eq 'GEN_SELFTEST_1' -and
                -not [string]::IsNullOrWhiteSpace([string]$restoreVerifyPassState.State.LastVerifiedAt) -and
                -not ($restoreVerifyStateBytes.Length -ge 3 -and $restoreVerifyStateBytes[0] -eq 0xEF) -and
                @(Get-ChildItem -LiteralPath $restoreVerifyTestRoot -Force -File |
                    Where-Object { $_.Name -like '.BRAVO_RESTORE_VERIFY_STATE_*' }).Count -eq 0
            ) `
            -Name 'RestoreVerify/StateAtomicWriteRoundTrip' `
            -Failure 'Save/Get-BRAVORestoreVerifyState: чистий PASS має записати LastVerifiedAt (UTF-8 без BOM, без .tmp/.bak-залишків) і прочитатися назад без Corrupt'

        # WARN означає «частину компонентів не перевірено» — вік останньої
        # ДОВЕДЕНОЇ верифікації не скидається слабшим результатом.
        $restoreVerifyPreviousVerifiedAt = [string]$restoreVerifyPassState.State.LastVerifiedAt
        Save-BRAVORestoreVerifyState -Path $restoreVerifyStatePath `
            -RunAt (Get-Date) -Status WARN -ExitCode 10 `
            -GenerationId 'GEN_SELFTEST_2' -VerificationSucceeded $false
        $restoreVerifyWarnState = Get-BRAVORestoreVerifyState -Path $restoreVerifyStatePath
        Test-BRAVOCondition `
            -Condition (
                [string]$restoreVerifyWarnState.State.LastStatus -eq 'WARN' -and
                [string]$restoreVerifyWarnState.State.LastVerifiedAt -eq $restoreVerifyPreviousVerifiedAt
            ) `
            -Name 'RestoreVerify/WarnRunPreservesLastVerifiedAt' `
            -Failure 'WARN-прогін не повинен оновлювати LastVerifiedAt — вік останньої доведеної верифікації зберігається з попереднього чистого PASS'

        $restoreVerifyFreshEvaluation = Get-BRAVORestoreVerifyHealthIssue `
            -StateResult $restoreVerifyWarnState -MaxVerificationAgeHours 216
        Save-BRAVORestoreVerifyState -Path $restoreVerifyStatePath `
            -RunAt (Get-Date) -Status FAIL -ExitCode 41 `
            -GenerationId 'GEN_SELFTEST_3' -VerificationSucceeded $false
        $restoreVerifyFailEvaluation = Get-BRAVORestoreVerifyHealthIssue `
            -StateResult (Get-BRAVORestoreVerifyState -Path $restoreVerifyStatePath) `
            -MaxVerificationAgeHours 216
        Save-BRAVORestoreVerifyState -Path $restoreVerifyStatePath `
            -RunAt (Get-Date).AddDays(-30) -Status PASS -ExitCode 0 `
            -GenerationId 'GEN_SELFTEST_4' -VerificationSucceeded $true
        $restoreVerifyStaleEvaluation = Get-BRAVORestoreVerifyHealthIssue `
            -StateResult (Get-BRAVORestoreVerifyState -Path $restoreVerifyStatePath) `
            -MaxVerificationAgeHours 216
        $restoreVerifyMissingEvaluation = Get-BRAVORestoreVerifyHealthIssue `
            -StateResult (Get-BRAVORestoreVerifyState -Path (Join-Path $restoreVerifyTestRoot 'absent.json')) `
            -MaxVerificationAgeHours 216
        [IO.File]::WriteAllText($restoreVerifyStatePath, 'garbage{{{', (New-Object Text.UTF8Encoding($false)))
        $restoreVerifyCorruptState = Get-BRAVORestoreVerifyState -Path $restoreVerifyStatePath
        $restoreVerifyCorruptEvaluation = Get-BRAVORestoreVerifyHealthIssue `
            -StateResult $restoreVerifyCorruptState -MaxVerificationAgeHours 216
        Test-BRAVOCondition `
            -Condition (
                $null -eq $restoreVerifyFreshEvaluation.Issue -and
                -not [string]::IsNullOrWhiteSpace([string]$restoreVerifyFreshEvaluation.Detail) -and
                -not [string]::IsNullOrWhiteSpace([string]$restoreVerifyFailEvaluation.Issue) -and
                -not [string]::IsNullOrWhiteSpace([string]$restoreVerifyStaleEvaluation.Issue) -and
                $null -eq $restoreVerifyMissingEvaluation.Issue -and
                -not [string]::IsNullOrWhiteSpace([string]$restoreVerifyMissingEvaluation.Warning) -and
                [bool]$restoreVerifyCorruptState.Corrupt -and
                -not [string]::IsNullOrWhiteSpace([string]$restoreVerifyCorruptEvaluation.Issue)
            ) `
            -Name 'RestoreVerify/HealthIssueAgeLogic' `
            -Failure "Get-BRAVORestoreVerifyHealthIssue: свіжий (WARN зі свіжим LastVerifiedAt) -> без issue; FAIL/прострочений/пошкоджений -> issue (fail-closed); відсутній state -> лише Warning (сервер чекає першого прогону). Fresh=$($restoreVerifyFreshEvaluation.Issue); Fail=$($restoreVerifyFailEvaluation.Issue); Stale=$($restoreVerifyStaleEvaluation.Issue); Missing=$($restoreVerifyMissingEvaluation.Issue)/$($restoreVerifyMissingEvaluation.Warning); Corrupt=$($restoreVerifyCorruptEvaluation.Issue)"
    } finally {
        Remove-Item -LiteralPath $restoreVerifyTestRoot -Recurse -Force -ErrorAction SilentlyContinue
    }

    # --- Канонічний DaysOfWeek-mask (спільний Installer/Diagnose) ---
    $restoreVerifyDayMaskExpectations = @(
        @{ Day = 'Sunday'; Mask = 1 }, @{ Day = 'Monday'; Mask = 2 },
        @{ Day = 'Tuesday'; Mask = 4 }, @{ Day = 'Wednesday'; Mask = 8 },
        @{ Day = 'Thursday'; Mask = 16 }, @{ Day = 'Friday'; Mask = 32 },
        @{ Day = 'Saturday'; Mask = 64 }
    )
    $restoreVerifyDayMaskMismatches = @(
        $restoreVerifyDayMaskExpectations | Where-Object {
            (ConvertTo-BRAVODaysOfWeekMask -DayOfWeek $_.Day) -ne [int]$_.Mask
        }
    )
    $restoreVerifyInvalidDayThrew = $false
    try {
        [void](ConvertTo-BRAVODaysOfWeekMask -DayOfWeek 'Субота')
    } catch {
        $restoreVerifyInvalidDayThrew = $true
    }
    Test-BRAVOCondition `
        -Condition ($restoreVerifyDayMaskMismatches.Count -eq 0 -and $restoreVerifyInvalidDayThrew) `
        -Name 'Scheduler/DaysOfWeekMaskCanonical' `
        -Failure "ConvertTo-BRAVODaysOfWeekMask: Sunday=1..Saturday=64 (Task Scheduler bitmask), невідома назва дня -> throw (fail-closed); розбіжності: $(@($restoreVerifyDayMaskMismatches | ForEach-Object { $_.Day }) -join ', ')"

    # --- Статичні контракти drill/scheduler-файлів ---
    $restoreTestTextForVerify = [IO.File]::ReadAllText((Join-Path $root 'BRAVO_RESTORE_TEST.ps1'), [Text.Encoding]::UTF8)
    Test-BRAVOCondition `
        -Condition (
            $restoreTestTextForVerify.Contains('[switch]$NoPause') -and
            $restoreTestTextForVerify.Contains('[switch]$NotifyOnSuccess') -and
            $restoreTestTextForVerify.Contains("BRAVO_RUNTIME_GUARD.ps1") -and
            $restoreTestTextForVerify.Contains('Test-BRAVORuntimeManifestIntegrity') -and
            $restoreTestTextForVerify.Contains('Save-BRAVORestoreVerifyState') -and
            $restoreTestTextForVerify.Contains('-VerificationSucceeded (Test-BRAVORestoreDrillVerificationSucceeded -Results @($script:restoreDrillResults))')
        ) `
        -Name 'RestoreTest/ScheduledModeContract' `
        -Failure 'BRAVO_RESTORE_TEST.ps1 має приймати -NoPause/-NotifyOnSuccess, проходити runtime guard і писати стан верифікації, де LastVerifiedAt оновлюється лише за політикою Test-BRAVORestoreDrillVerificationSucceeded (0 FAIL, є PASS, WARN лише через порожнє джерело)'

    Test-BRAVOCondition `
        -Condition ($restoreTestTextForVerify.Contains('AddDays(-7)') -and
            [regex]::IsMatch($restoreTestTextForVerify, 'Select-Object\s+-First\s+10')) `
        -Name 'RestoreTest/OrphanDrillDirectoryCleanupIsBounded' `
        -Failure 'BRAVO_RESTORE_TEST.ps1 має прибирати покинуті drill-каталоги старші 7 діб, обмежено (не більше 10 за прогін)'

    $taskInstallerTextForVerify = [IO.File]::ReadAllText((Join-Path $root 'BRAVO_TASKS_INSTALL.ps1'), [Text.Encoding]::UTF8)
    $taskUninstallerTextForVerify = [IO.File]::ReadAllText((Join-Path $root 'BRAVO_TASKS_UNINSTALL.ps1'), [Text.Encoding]::UTF8)
    # ValidateSet перевіряється в КОЖНОМУ наборі типів задач інсталятора
    # (New-BRAVOTaskDefinition і план задач), а не за точним хвостом переліку:
    # #314 додав після "BackupCatchUp" тип "ServiceRecovery", і точний рядок
    # перестав збігатися, хоча інваріант не порушено.
    $taskTypeValidateSets = @([regex]::Matches($taskInstallerTextForVerify, '\[ValidateSet\("Backup",[^\)]*\)\]') | ForEach-Object { $_.Value })
    Test-BRAVOCondition `
        -Condition (
            $taskTypeValidateSets.Count -eq 2 -and
            @($taskTypeValidateSets | Where-Object { -not $_.Contains('"BAZASync", "RestoreVerify", "BackupCatchUp"') }).Count -eq 0 -and
            $taskInstallerTextForVerify.Contains('$definition.Triggers.Create(3) # TASK_TRIGGER_WEEKLY') -and
            $taskInstallerTextForVerify.Contains('ConvertTo-BRAVODaysOfWeekMask -DayOfWeek ([string]$TaskSettings.WeeklyOn)') -and
            $taskInstallerTextForVerify.Contains('Type = "RestoreVerify"; Settings = $schedulerSettings.RestoreVerify') -and
            $taskUninstallerTextForVerify.Contains('$schedulerSettings.RestoreVerify.TaskName') -and
            $taskUninstallerTextForVerify.Contains('$schedulerSettings.BAZASync.TaskName')
        ) `
        -Name 'Scheduler/RestoreVerifyTaskTypeRegistered' `
        -Failure 'RestoreVerify має бути повноцінним типом завдання: ValidateSet + weekly-тригер через канонічний DaysOfWeek-mask у TASKS_INSTALL, елемент taskPlans і видалення у TASKS_UNINSTALL (разом із BAZASync — історичний пропуск переліку деінсталяції)'

    # --- Loader: legacy-конфіг без RestoreVerify-вузлів отримує дефолти ---
    # Та сама фікстурна механіка, що ConfigurationLoader/MissingBootRestoreModeDefaultsToNone:
    # реальний site-config старого покоління просто не має нових вузлів.
    $legacyRestoreVerifyFixture = New-BRAVOSelfTestSchedulerFixtureConfig `
        -BreakLimsRootViaFakeService $false -MaintenanceEnabled $true -RecoveryEnabled $false
    $legacyRestoreVerifyConfigText = [IO.File]::ReadAllText($legacyRestoreVerifyFixture.ConfigPath, [Text.Encoding]::UTF8)
    $legacyRestoreVerifyConfigText = [regex]::Replace(
        $legacyRestoreVerifyConfigText, '(?s)    RestoreVerify = @\{.*?\r?\n    \}\r?\n', '', 1)
    $legacyRestoreVerifyConfigText = [regex]::Replace(
        $legacyRestoreVerifyConfigText, '(?s)\$global:restoreVerifySettings = @\{.*?\r?\n\}\r?\n', '', 1)
    [IO.File]::WriteAllText($legacyRestoreVerifyFixture.ConfigPath, $legacyRestoreVerifyConfigText, (New-Object Text.UTF8Encoding($false)))
    $legacyRestoreVerifyProbeOutput = & (Join-Path $env:SystemRoot "System32\WindowsPowerShell\v1.0\powershell.exe") `
        -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -Command (
            "Set-StrictMode -Version 2.0; " +
            ". '$root\BRAVO_CONFIG_LOADER.ps1'; " +
            "[void](Import-BravoConfiguration -ConfigRoot '$($legacyRestoreVerifyFixture.Root)' -RuntimeRoot '$root'); " +
            "'{0}|{1}|{2}|{3}' -f [string]`$global:schedulerSettings.RestoreVerify.WeeklyOn, " +
            "[string]`$global:schedulerSettings.RestoreVerify.At, " +
            "[string]`$global:restoreVerifySettings.MaxVerificationAgeHours, " +
            "[IO.Path]::GetFileName([string]`$global:schedulerSettings.RestoreVerify.ScriptPath)"
        ) 2>&1
    $legacyRestoreVerifyProbeLast = ([string](@($legacyRestoreVerifyProbeOutput)[-1])).Trim()
    Test-BRAVOCondition `
        -Condition (
            -not $legacyRestoreVerifyConfigText.Contains('RestoreVerify = @{') -and
            $legacyRestoreVerifyProbeLast -eq 'Saturday|04:00|216|BRAVO_RESTORE_TEST.ps1' -and
            (($legacyRestoreVerifyProbeOutput | Out-String) -notmatch 'cannot be found')
        ) `
        -Name 'ConfigurationLoader/LegacyConfigSynthesizesRestoreVerifyDefaults' `
        -Failure "loader має синтезувати RestoreVerify-вузли для legacy-конфігів (Saturday/04:00/216/BRAVO_RESTORE_TEST.ps1 зі StrictMode без падінь); отримано: '$legacyRestoreVerifyProbeLast'"

    # --- Restore drill: перевірка вільного місця перед розпакуванням ---
    $drillSpaceListing = [pscustomobject]@{ Success = $true; Error = $null; Entries = @(
        [pscustomobject]@{ IsDirectory = $true; Size = [long](500GB) }
        [pscustomobject]@{ IsDirectory = $false; Size = [long](3GB) }
        [pscustomobject]@{ IsDirectory = $false; Size = [long](2GB) }
    ) }
    $drillSpaceCheck = {
        param([long]$Free, [long]$Total, $Floor = 20, $Listing = $drillSpaceListing)
        Test-BRAVORestoreDrillFreeSpace -Listing $Listing -DrillRoot 'C:\selftest' -MinimumFreeSpaceGB $Floor `
            -Drives @([pscustomobject]@{ Drive = 'C:\'; AvailableFreeSpace = $Free; TotalSize = $Total })
    }
    $drillSpaceExact = & $drillSpaceCheck (25GB) (100GB)
    $drillSpaceShort = & $drillSpaceCheck (25GB - 1) (100GB)
    $drillSpaceSmallExact = & $drillSpaceCheck (6GB) (10GB)
    $drillSpaceSmallShort = & $drillSpaceCheck (6GB - 1) (10GB)
    Test-BRAVOCondition `
        -Condition ($drillSpaceExact.Sufficient -and -not $drillSpaceShort.Sufficient -and
            $drillSpaceShort.Detail.Contains('C:\') -and $drillSpaceShort.Detail.Contains('Звільніть місце') -and
            $drillSpaceSmallExact.Sufficient -and -not $drillSpaceSmallShort.Sufficient) `
        -Name 'RestoreDrill/FreeSpaceThreshold' `
        -Failure "рівно на порозі — розпаковувати, на байт менше — ні; малий том (10 GB при порозі 20) має вироджений поріг 1 GB; отримано: $($drillSpaceExact.Sufficient)/$($drillSpaceShort.Detail)/$($drillSpaceSmallExact.Sufficient)/$($drillSpaceSmallShort.Sufficient)"
    $drillSpaceUnknown = & $drillSpaceCheck (900GB) (999GB) 20 ([pscustomobject]@{ Success = $false; Error = 'selftest listing failure'; Entries = @() })
    $drillSpaceNoFloor = & $drillSpaceCheck (900GB) (999GB) $null
    $drillSpaceBadFloor = & $drillSpaceCheck (900GB) (999GB) -1
    $drillSpaceNoDrive = Test-BRAVORestoreDrillFreeSpace -Listing $drillSpaceListing -DrillRoot 'C:\selftest' -MinimumFreeSpaceGB 20 -Drives @()
    Test-BRAVOCondition `
        -Condition (-not $drillSpaceUnknown.Sufficient -and $drillSpaceUnknown.Detail.Contains('selftest listing failure') -and
            -not $drillSpaceNoFloor.Sufficient -and -not $drillSpaceBadFloor.Sufficient -and -not $drillSpaceNoDrive.Sufficient) `
        -Name 'RestoreDrill/UnknownSizeOrSpaceSkipsExtraction' `
        -Failure 'невідомий розмір архіву, некоректний поріг чи невизначене вільне місце мають забороняти розпакування'

    # --- Вибір місця drill: системний том -> BackupRoot -> ніде ---
    $drillSelect = {
        param([long]$SystemFree, [long]$BackupFree, $BackupRoot = 'D:\backup', $BackupType = 'Fixed', $Listing = $drillSpaceListing)
        Select-BRAVORestoreDrillRoot -Listing $Listing -SystemDrillRoot 'C:\selftest' -BackupRoot $BackupRoot -MinimumFreeSpaceGB 20 `
            -Drives @(
                [pscustomobject]@{ Drive = 'C:\'; AvailableFreeSpace = $SystemFree; TotalSize = [long](999GB); DriveType = 'Fixed' }
                [pscustomobject]@{ Drive = 'D:\'; AvailableFreeSpace = $BackupFree; TotalSize = [long](999GB); DriveType = $BackupType })
    }
    $drillOnSystem = & $drillSelect (500GB) (500GB)
    $drillOnBackup = & $drillSelect (10GB) (500GB)
    $drillNowhere = & $drillSelect (10GB) (10GB)
    $drillUnc = & $drillSelect (10GB) (500GB) '\\selftest\share'
    $drillNetworkDrive = & $drillSelect (10GB) (500GB) 'D:\backup' 'Network'
    $drillRemovable = & $drillSelect (10GB) (500GB) 'D:\backup' 'Removable'
    Test-BRAVOCondition `
        -Condition ($drillOnSystem.Root -eq 'C:\selftest' -and -not $drillOnSystem.Fallback -and
            $drillOnBackup.Root -eq 'D:\backup\RESTORE_DRILL' -and $drillOnBackup.Fallback -and
            $null -eq $drillNowhere.Root -and $drillNowhere.Detail.Contains('D:\backup\RESTORE_DRILL') -and
            $null -eq $drillUnc.Root -and $drillUnc.Detail.Contains('мережевий') -and
            $null -eq $drillNetworkDrive.Root -and $null -eq $drillRemovable.Root) `
        -Name 'RestoreDrill/FallsBackToLocalBackupRootOnly' `
        -Failure "місце drill: системний том, далі локальний фіксований BackupRoot, мережевий і знімний — ні; отримано: $($drillOnSystem.Root) | $($drillOnBackup.Root) | $($drillNowhere.Detail) | $($drillUnc.Detail) | $($drillNetworkDrive.Root)$($drillRemovable.Root)"

    # Справжній junction: літера диска не показує фактичний том.
    $drillLinkRoot = Join-Path ([IO.Path]::GetTempPath()) ("BRAVO_DRILL_LINK_SELF_TEST_{0}" -f [guid]::NewGuid().ToString('N'))
    $drillLink = Join-Path $drillLinkRoot 'link'
    try {
        $drillPlain = Join-Path $drillLinkRoot 'plain'
        [void][IO.Directory]::CreateDirectory((Join-Path $drillLinkRoot 'target\sub'))
        [void][IO.Directory]::CreateDirectory($drillPlain)
        [void](& $env:ComSpec /c mklink /J $drillLink (Join-Path $drillLinkRoot 'target'))
        $drillLinkDrives = @(
            [pscustomobject]@{ Drive = 'Q:\'; AvailableFreeSpace = [long]1; TotalSize = [long](999GB); DriveType = 'Fixed' }
            [pscustomobject]@{ Drive = [IO.Path]::GetPathRoot($drillLinkRoot); AvailableFreeSpace = [long](500GB); TotalSize = [long](999GB); DriveType = 'Fixed' })
        $drillLinkSelect = {
            param($SystemRoot, $BackupRoot)
            Select-BRAVORestoreDrillRoot -Listing $drillSpaceListing -SystemDrillRoot $SystemRoot -BackupRoot $BackupRoot `
                -MinimumFreeSpaceGB 20 -Drives $drillLinkDrives
        }
        $drillLinkSelf = & $drillLinkSelect 'Q:\drill' $drillLink
        $drillLinkAncestor = & $drillLinkSelect 'Q:\drill' (Join-Path $drillLink 'sub')
        $drillLinkPlain = & $drillLinkSelect 'Q:\drill' $drillPlain
        $drillLinkSystem = & $drillLinkSelect (Join-Path $drillLink 'sub') ''
        Test-BRAVOCondition `
            -Condition ((Test-Path -LiteralPath (Join-Path $drillLink 'sub')) -and
                $null -eq $drillLinkSelf.Root -and $drillLinkSelf.Detail.Contains('junction') -and
                $null -eq $drillLinkAncestor.Root -and $drillLinkAncestor.Detail.Contains('junction') -and
                $drillLinkPlain.Root -eq (Join-Path $drillPlain 'RESTORE_DRILL') -and
                $null -eq $drillLinkSystem.Root -and $drillLinkSystem.Detail.Contains('не підтверджено')) `
            -Name 'RestoreDrill/RejectsReparsePointOnDrillPath' `
            -Failure "junction на шляху чи в предку drill — місце відхилено (і системне, і резервне), звичайний шлях — прийнято; отримано: $($drillLinkSelf.Root) | $($drillLinkAncestor.Root) | $($drillLinkPlain.Root) | $($drillLinkSystem.Root)"
    } finally {
        # Спершу саме посилання: Remove-Item -Recurse на PS 5.1 іде крізь junction.
        if ([IO.Directory]::Exists($drillLink)) { [IO.Directory]::Delete($drillLink) }
        Remove-Item -LiteralPath $drillLinkRoot -Recurse -Force -ErrorAction SilentlyContinue
    }

    $drillCleanProbe = & (Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe') `
        -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -Command (
            "Import-Module '$root\modules\BRAVO.RestoreVerify\BRAVO.RestoreVerify.psd1'; " +
            "(Test-BRAVORestoreDrillFreeSpace -Listing ([pscustomobject]@{ Success = `$true; Error = `$null; Entries = @() }) " +
            "-DrillRoot 'C:\selftest' -MinimumFreeSpaceGB 0).Sufficient") 2>&1
    Test-BRAVOCondition `
        -Condition (([string](@($drillCleanProbe)[-1])).Trim() -eq 'True') `
        -Name 'RestoreDrill/ModuleLoadsOwnDependencyInCleanProcess' `
        -Failure "BRAVO.RestoreVerify має сам імпортувати BRAVO.DiskSpace; вивід чистого процесу: $($drillCleanProbe | Out-String)"

    # Дослівний цикл компонентів BRAVO_RESTORE_TEST.ps1 зі стабами 7-Zip.
    $drillLoopAst = [Management.Automation.Language.Parser]::ParseFile((Join-Path $root 'BRAVO_RESTORE_TEST.ps1'), [ref]$null, [ref]$null)
    $drillLoopText = @($drillLoopAst.FindAll({ param($node)
                $node -is [Management.Automation.Language.ForEachStatementAst] -and
                $node.Variable.VariablePath.UserPath -eq 'archiveDefinition' }, $true))[0].Extent.Text
    $drillLoopRoot = Join-Path ([IO.Path]::GetTempPath()) ("BRAVO_DRILL_LOOP_SELF_TEST_{0}" -f [guid]::NewGuid().ToString('N'))
    $drillLoopSettingsBefore = Get-Variable -Name maintenanceSettings -Scope Global -ErrorAction SilentlyContinue
    $drillLoopRun = {
        param([string[]]$Names, [string]$BackupRoot = '')
        $events = New-Object System.Collections.Generic.List[string]
        & {
            function Get-BRAVOVerifiedGenerationArchive { param($Manifest, $Component, $NameTemplate, $ComponentDirectory)
                [pscustomobject]@{ Name = "$Component.7z"; FullName = "$Component.7z" } }
            function Set-BRAVORestoreDrillDirectoryAcl { param($Path) }
            function Test-SevenZipArchiveIntegrity { param($ArchivePath)
                $events.Add("test:$ArchivePath"); $true }
            function Get-BRAVOSevenZipArchiveEntries { param($ArchivePath)
                [pscustomobject]@{ Success = ($ArchivePath -ne 'UNKNOWN.7z'); Error = 'selftest'; Entries = @(
                    [pscustomobject]@{ IsDirectory = $false; Size = $(if ($ArchivePath -eq 'HUGE.7z') { [long](1PB) * 1000 } else { [long]1 }) }) } }
            function Invoke-BRAVOSevenZipExtraction { param($ArchivePath, $ExtractDirectory)
                $events.Add("extract:$ArchivePath")
                [IO.File]::WriteAllText((Join-Path $ExtractDirectory 'f.txt'), 'x')
                if ($ArchivePath -eq 'CRASH.7z') { throw 'selftest crash' }
                [pscustomobject]@{ Success = $true } }
            function Register-BRAVOLegacyBomPasswordFallback { param($Result, $ArchivePath, $Collector) $false }
            function Add-RestoreDrillResult { param($Status, $Component, $ArchiveName, $DurationSeconds, $FileCount, $DirectoryCount, $Detail)
                $events.Add("$($Status):$Component") }
            $componentsToCheck = @($Names | Where-Object { $_ } | ForEach-Object { [pscustomobject]@{ Type = $_; NameTemplate = 'x'; Destination = 'x' } })
            $selectedGeneration = [pscustomobject]@{ Manifest = $null }
            $drillRoot = $drillLoopRoot
            $backupRootPath = $BackupRoot
            $arcPath = 'x'; $archivePassword = 'x'; $TimeoutSeconds = 1; $MinimumFileCount = 1; $AsJson = $true
            $legacyBomFallbackArchives = New-Object 'System.Collections.Generic.List[string]'
            $restoreDrillStepCurrent = 0
            . ([scriptblock]::Create($drillLoopText))
        }
        return ($events -join ',')
    }
    try {
        $global:maintenanceSettings = @{ Limits = @{ MinimumFreeSpaceGB = 0 } }
        $drillLoopZero = & $drillLoopRun @()
        $drillLoopOne = & $drillLoopRun @('HUGE')
        $drillLoopMany = & $drillLoopRun @('MODEL', 'HUGE', 'UNKNOWN', 'BLOG')
        $drillLoopCrash = & $drillLoopRun @('CRASH')
        Test-BRAVOCondition `
            -Condition ($drillLoopCrash -eq 'test:CRASH.7z,extract:CRASH.7z,FAIL:CRASH' -and
                @(Get-ChildItem -LiteralPath $drillLoopRoot -Force -ErrorAction SilentlyContinue).Count -eq 0) `
            -Name 'RestoreDrill/WorkingDirectoryRemovedAfterFailure' `
            -Failure "після збою розпакування робочий каталог має бути прибраний; отримано: '$drillLoopCrash'"
        Test-BRAVOCondition `
            -Condition ($drillLoopZero -eq '' -and $drillLoopOne -eq 'test:HUGE.7z,WARN:HUGE' -and
                $drillLoopMany -eq 'test:MODEL.7z,extract:MODEL.7z,PASS:MODEL,test:HUGE.7z,WARN:HUGE,test:UNKNOWN.7z,WARN:UNKNOWN,test:BLOG.7z,extract:BLOG.7z,PASS:BLOG') `
            -Name 'RestoreDrill/LoopSkipsOnlyComponentsWithoutSpace' `
            -Failure "цикл drill (0/1/N): без місця чи розміру — 7za t, WARN, без розпакування, інші компоненти перевіряються; отримано: '$drillLoopZero' | '$drillLoopOne' | '$drillLoopMany'"
    } finally {
        if ($null -ne $drillLoopSettingsBefore) { $global:maintenanceSettings = $drillLoopSettingsBefore.Value }
        else { Remove-Variable -Name maintenanceSettings -Scope Global -ErrorAction SilentlyContinue }
        Remove-Item -LiteralPath $drillLoopRoot -Recurse -Force -ErrorAction SilentlyContinue
    }

    # --- Склад обраної generation (5.3: COMPLETE без увімкненого компонента) ---
    # #282 NotInstalled / #301 EmptySource: причину фіксує manifest у
    # componentScope. Drill не має давати FAIL за законно відсутній компонент,
    # але й сумнів не має ставати успіхом.
    Import-Module -Name (Join-Path $root 'modules\BRAVO.ArchiveHelpers\BRAVO.ArchiveHelpers.psd1') -ErrorAction Stop
    $drillScopeComponentJson = '{"Enabled":true,"CreateSuccess":true,"IntegritySuccess":true,"HashSuccess":true}'
    $drillScopeManifest = ConvertFrom-Json ('{"generationId":"20261223_230000","status":"COMPLETE","components":{"MODEL":' +
        $drillScopeComponentJson + '},"componentScope":{"MODEL":"Planned","BLOG":"NotInstalled","BRAVOEXCH":"EmptySource"}}')
    $drillScopeLegacyManifest = ConvertFrom-Json ('{"generationId":"20260101_230000","status":"COMPLETE","components":{"MODEL":' +
        $drillScopeComponentJson + '}}')
    $drillScopeOddManifest = ConvertFrom-Json ('{"generationId":"20261223_230000","status":"COMPLETE","components":{"MODEL":' +
        $drillScopeComponentJson + ',"BLOG":' + $drillScopeComponentJson +
        '},"componentScope":{"BLOG":"NotInstalled","BRAVOEXCH":"Missing","BAZA_APP":"notinstalled","BAZA_WWW":true}}')
    $presenceModel = Get-BRAVOGenerationComponentPresence -Manifest $drillScopeManifest -Component 'MODEL'
    $presenceBlog = Get-BRAVOGenerationComponentPresence -Manifest $drillScopeManifest -Component 'BLOG'
    $presenceExch = Get-BRAVOGenerationComponentPresence -Manifest $drillScopeManifest -Component 'BRAVOEXCH'
    $presenceLegacy = Get-BRAVOGenerationComponentPresence -Manifest $drillScopeLegacyManifest -Component 'BLOG'
    $presenceOddPresent = Get-BRAVOGenerationComponentPresence -Manifest $drillScopeOddManifest -Component 'BLOG'
    $presenceOddMissing = Get-BRAVOGenerationComponentPresence -Manifest $drillScopeOddManifest -Component 'BRAVOEXCH'
    $presenceOddCase = Get-BRAVOGenerationComponentPresence -Manifest $drillScopeOddManifest -Component 'BAZA_APP'
    $presenceOddType = Get-BRAVOGenerationComponentPresence -Manifest $drillScopeOddManifest -Component 'BAZA_WWW'
    $presenceNull = Get-BRAVOGenerationComponentPresence -Manifest $null -Component 'MODEL'
    Test-BRAVOCondition `
        -Condition (
            $presenceModel.Present -and $presenceModel.Complete -and $null -eq $presenceModel.AbsenceReason -and
            -not $presenceBlog.Present -and $presenceBlog.AbsenceReason -ceq 'NotInstalled' -and
            -not $presenceExch.Present -and $presenceExch.AbsenceReason -ceq 'EmptySource' -and
            -not $presenceLegacy.Present -and $null -eq $presenceLegacy.AbsenceReason -and
            $presenceOddPresent.Present -and $null -eq $presenceOddPresent.AbsenceReason -and
            -not $presenceOddMissing.Present -and $null -eq $presenceOddMissing.AbsenceReason -and
            $null -eq $presenceOddCase.AbsenceReason -and $null -eq $presenceOddType.AbsenceReason -and
            -not $presenceNull.Present -and $null -eq $presenceNull.AbsenceReason
        ) `
        -Name 'RestoreDrill/GenerationComponentPresenceIsFailClosed' `
        -Failure 'Get-BRAVOGenerationComponentPresence: причина відсутності — лише точне NotInstalled/EmptySource у componentScope для компонента, якого немає в components; manifest без componentScope, інше значення, інший регістр, не-рядок чи $null manifest причини не дають'

    $drillPlanText = {
        param($Manifest, [string[]]$Types, [bool]$Explicit)
        return (@(Resolve-BRAVORestoreDrillComponentPlan -Manifest $Manifest -ComponentTypes $Types -ExplicitComponent $Explicit |
            ForEach-Object { "$($_.Component)=$($_.Action)/$($_.ScopeReason)" }) -join ',')
    }
    $drillPlanZero = & $drillPlanText $drillScopeManifest @() $false
    $drillPlanOne = & $drillPlanText $drillScopeManifest @('MODEL') $false
    $drillPlanMany = & $drillPlanText $drillScopeManifest @('MODEL', 'BLOG', 'BRAVOEXCH') $false
    $drillPlanLegacy = & $drillPlanText $drillScopeLegacyManifest @('MODEL', 'BLOG') $false
    $drillPlanUnknown = & $drillPlanText $drillScopeOddManifest @('MODEL', 'BRAVOEXCH') $false
    $drillPlanExplicitSkip = & $drillPlanText $drillScopeManifest @('BLOG') $true
    $drillPlanExplicitWarn = & $drillPlanText $drillScopeManifest @('BRAVOEXCH') $true
    $drillPlanNothingLeft = & $drillPlanText $drillScopeManifest @('BLOG', 'BRAVOEXCH') $false
    $drillPlanNullManifest = & $drillPlanText $null @('MODEL') $false
    $drillPlanExplicitDetail = [string]@(Resolve-BRAVORestoreDrillComponentPlan -Manifest $drillScopeManifest `
        -ComponentTypes @('BLOG') -ExplicitComponent $true)[0].Detail
    Test-BRAVOCondition `
        -Condition (
            $drillPlanZero -eq '' -and
            $drillPlanOne -eq 'MODEL=Verify/' -and
            $drillPlanMany -eq 'MODEL=Verify/,BLOG=Skip/NotInstalled,BRAVOEXCH=Warn/EmptySource'
        ) `
        -Name 'RestoreDrill/PlanSkipsNotInstalledAndWarnsOnEmptySource' `
        -Failure "план drill (0/1/N): компонент у generation перевіряється, NotInstalled пропускається (SKIPPED), EmptySource дає WARN; отримано: '$drillPlanZero' | '$drillPlanOne' | '$drillPlanMany'"
    Test-BRAVOCondition `
        -Condition (
            $drillPlanLegacy -eq 'MODEL=Verify/,BLOG=Fail/' -and
            $drillPlanUnknown -eq 'MODEL=Verify/,BRAVOEXCH=Fail/' -and
            $drillPlanExplicitSkip -eq 'BLOG=Fail/' -and
            $drillPlanExplicitWarn -eq 'BRAVOEXCH=Fail/' -and
            $drillPlanExplicitDetail.Contains('-GenerationId') -and $drillPlanExplicitDetail.Contains('NotInstalled') -and
            $drillPlanNothingLeft -eq 'BLOG=Skip/NotInstalled,BRAVOEXCH=Warn/EmptySource,Generation=Fail/' -and
            $drillPlanNullManifest -eq 'MODEL=Fail/'
        ) `
        -Name 'RestoreDrill/PlanFailsClosedWithoutConfirmedReason' `
        -Failure "план drill: manifest без componentScope, нерозпізнана причина, явний -Component відсутнього компонента і «не лишилось що перевіряти» — FAIL; отримано: '$drillPlanLegacy' | '$drillPlanUnknown' | '$drillPlanExplicitSkip' | '$drillPlanExplicitWarn' | '$drillPlanNothingLeft' | '$drillPlanNullManifest'"

    $drillResult = { param($Status, $ScopeReason) [pscustomobject]@{ Status = $Status; ScopeReason = $ScopeReason } }
    $drillVerifiedSkip = Test-BRAVORestoreDrillVerificationSucceeded -Results @((& $drillResult 'PASS' $null), (& $drillResult 'SKIPPED' 'NotInstalled'))
    $drillVerifiedEmpty = Test-BRAVORestoreDrillVerificationSucceeded -Results @((& $drillResult 'PASS' $null), (& $drillResult 'WARN' 'EmptySource'))
    $drillVerifiedOtherWarn = Test-BRAVORestoreDrillVerificationSucceeded -Results @((& $drillResult 'PASS' $null), (& $drillResult 'WARN' $null))
    $drillVerifiedFail = Test-BRAVORestoreDrillVerificationSucceeded -Results @((& $drillResult 'PASS' $null), (& $drillResult 'FAIL' $null))
    $drillVerifiedNoPass = Test-BRAVORestoreDrillVerificationSucceeded -Results @((& $drillResult 'SKIPPED' 'NotInstalled'), (& $drillResult 'WARN' 'EmptySource'))
    $drillVerifiedNone = Test-BRAVORestoreDrillVerificationSucceeded -Results @()
    $drillVerifiedLegacyShape = Test-BRAVORestoreDrillVerificationSucceeded -Results @([pscustomobject]@{ Status = 'PASS' }, [pscustomobject]@{ Status = 'WARN' })
    Test-BRAVOCondition `
        -Condition (
            $drillVerifiedSkip -eq $true -and $drillVerifiedEmpty -eq $true -and
            $drillVerifiedOtherWarn -eq $false -and $drillVerifiedFail -eq $false -and
            $drillVerifiedNoPass -eq $false -and $drillVerifiedNone -eq $false -and $drillVerifiedLegacyShape -eq $false
        ) `
        -Name 'RestoreDrill/VerificationSucceededPolicy' `
        -Failure "LastVerifiedAt оновлює лише прогін без FAIL, з щонайменше одним PASS і без WARN, крім законно порожнього джерела (EmptySource); отримано: skip=$drillVerifiedSkip empty=$drillVerifiedEmpty otherWarn=$drillVerifiedOtherWarn fail=$drillVerifiedFail noPass=$drillVerifiedNoPass none=$drillVerifiedNone legacy=$drillVerifiedLegacyShape"

    # WARN через порожнє джерело не лишає вічну тривогу Health: стан WARN зі
    # свіжим LastVerifiedAt — не Issue навіть після тижнів таких прогонів.
    $drillScopeStateRoot = Join-Path ([IO.Path]::GetTempPath()) ("BRAVO_DRILL_SCOPE_SELF_TEST_{0}" -f [guid]::NewGuid().ToString('N'))
    try {
        [void](New-Item -ItemType Directory -Path $drillScopeStateRoot -Force)
        $drillScopeStatePath = Get-BRAVORestoreVerifyStatePath -StateRoot $drillScopeStateRoot
        Save-BRAVORestoreVerifyState -Path $drillScopeStatePath -RunAt (Get-Date).AddDays(-30) -Status PASS -ExitCode 0 `
            -GenerationId '20261101_230000' -VerificationSucceeded $true
        Save-BRAVORestoreVerifyState -Path $drillScopeStatePath -RunAt (Get-Date).AddHours(-1) -Status WARN -ExitCode 10 `
            -GenerationId '20261223_230000' `
            -VerificationSucceeded (Test-BRAVORestoreDrillVerificationSucceeded -Results @((& $drillResult 'PASS' $null), (& $drillResult 'WARN' 'EmptySource')))
        $drillScopeHealth = Get-BRAVORestoreVerifyHealthIssue `
            -StateResult (Get-BRAVORestoreVerifyState -Path $drillScopeStatePath) -MaxVerificationAgeHours 216
        Save-BRAVORestoreVerifyState -Path $drillScopeStatePath -RunAt (Get-Date) -Status WARN -ExitCode 10 `
            -GenerationId '20261223_230000' `
            -VerificationSucceeded (Test-BRAVORestoreDrillVerificationSucceeded -Results @((& $drillResult 'PASS' $null), (& $drillResult 'WARN' $null)))
        $drillScopeOtherWarnState = Get-BRAVORestoreVerifyState -Path $drillScopeStatePath
        Test-BRAVOCondition `
            -Condition (
                $null -eq $drillScopeHealth.Issue -and
                -not [string]::IsNullOrWhiteSpace([string]$drillScopeHealth.Detail) -and
                ([datetime]::Parse([string]$drillScopeOtherWarnState.State.LastVerifiedAt, [Globalization.CultureInfo]::InvariantCulture,
                    [Globalization.DateTimeStyles]::RoundtripKind) -lt (Get-Date).AddMinutes(-30))
            ) `
            -Name 'RestoreDrill/EmptySourceWarnDoesNotAgeHealthIntoError' `
            -Failure "WARN лише через порожнє джерело має оновлювати LastVerifiedAt (Health без Issue), а звичайний WARN — ні; Issue: '$($drillScopeHealth.Issue)'"
    } finally {
        Remove-Item -LiteralPath $drillScopeStateRoot -Recurse -Force -ErrorAction SilentlyContinue
    }

    # Дослівний блок BRAVO_RESTORE_TEST.ps1, що застосовує план до обраної
    # generation: результати SKIPPED/WARN/FAIL і перелік компонентів для циклу.
    $drillScopeBlockAst = @($drillLoopAst.FindAll({ param($node)
                $node -is [Management.Automation.Language.IfStatementAst] -and
                $node.Extent.Text.Contains('Resolve-BRAVORestoreDrillComponentPlan') -and
                -not $node.Extent.Text.Contains('Import-BravoConfiguration') }, $true) |
        Sort-Object { $_.Extent.Text.Length } | Select-Object -First 1)
    $drillScopeBlockRun = {
        param($Manifest, [string[]]$EnabledTypes, [string]$RequestedComponent)
        $events = New-Object System.Collections.Generic.List[string]
        $left = & {
            function Add-RestoreDrillResult { param($Status, $Component, $ArchiveName, $DurationSeconds, $FileCount, $DirectoryCount, $Detail, $ScopeReason)
                $events.Add("$($Status):$($Component):$ScopeReason") }
            $Component = $RequestedComponent
            $componentsToCheck = @($EnabledTypes | ForEach-Object { [pscustomobject]@{ Type = $_; NameTemplate = 'x'; Destination = 'x' } })
            $selectedGeneration = [pscustomobject]@{ Manifest = $Manifest }
            $restoreDrillScopeResults = @()
            . ([scriptblock]::Create($drillScopeBlockAst[0].Extent.Text))
            (@($componentsToCheck | ForEach-Object { [string]$_.Type }) -join '+')
        }
        return ("{0}|{1}" -f ($events -join ','), $left)
    }
    $drillScopeBlockMany = if ($drillScopeBlockAst.Count -eq 1) { & $drillScopeBlockRun $drillScopeManifest @('MODEL', 'BLOG', 'BRAVOEXCH') 'All' } else { 'блок не знайдено' }
    $drillScopeBlockLegacy = if ($drillScopeBlockAst.Count -eq 1) { & $drillScopeBlockRun $drillScopeLegacyManifest @('MODEL', 'BLOG') 'All' } else { 'блок не знайдено' }
    $drillScopeBlockExplicit = if ($drillScopeBlockAst.Count -eq 1) { & $drillScopeBlockRun $drillScopeManifest @('BLOG') 'BLOG' } else { 'блок не знайдено' }
    Test-BRAVOCondition `
        -Condition (
            $drillScopeBlockMany -eq 'SKIPPED:BLOG:NotInstalled,WARN:BRAVOEXCH:EmptySource|MODEL' -and
            $drillScopeBlockLegacy -eq 'FAIL:BLOG:|MODEL' -and
            $drillScopeBlockExplicit -eq 'FAIL:BLOG:|' -and
            $restoreTestTextForVerify.Contains('-VerificationSucceeded (Test-BRAVORestoreDrillVerificationSucceeded -Results @($script:restoreDrillResults))') -and
            $restoreTestTextForVerify.Contains('[ValidateSet("PASS", "WARN", "FAIL", "SKIPPED")]')
        ) `
        -Name 'RestoreTest/DrillChecksCompositionOfSelectedGeneration' `
        -Failure "BRAVO_RESTORE_TEST.ps1 має перевіряти склад САМЕ обраної generation: NotInstalled -> SKIPPED, EmptySource -> WARN, без причини чи явний -Component -> FAIL, у цикл ідуть лише наявні компоненти; отримано: '$drillScopeBlockMany' | '$drillScopeBlockLegacy' | '$drillScopeBlockExplicit'"

    # --- Health: ремонту моделі не було понад 16 діб (BRAVO_RESTORE_STATE.json) ---
    # Справжні функції Health; журнал і класифікація служби — заглушки
    # дочірнього scope (реальні служби не опитуються).
    & {
        $repairHealthAst = (Get-BRAVOSelfTestParsedFile -Path (Join-Path $root 'modules\BRAVO.Health\BRAVO.Health.Runtime.ps1')).Ast
        foreach ($repairFunction in @($repairHealthAst.FindAll({ param($node)
                        $node -is [Management.Automation.Language.FunctionDefinitionAst] -and
                        $node.Name -in @('Get-BRAVOHealthModelRestoreAge', 'Get-BRAVOHealthModelRestoreWarning',
                            'Get-BRAVOHealthCleanRunNotificationPlan', 'Get-BRAVOHealthSuccessFingerprint') }, $true))) {
            . ([scriptblock]::Create($repairFunction.Extent.Text))
        }
        $repairLog = New-Object System.Collections.ArrayList
        $repairCondition = 'Running'
        function Write-HealthLog { param([string]$Message, [string]$Level = 'INFO', [switch]$Environmental) [void]$repairLog.Add("$Level/$([bool]$Environmental)|$Message") }
        function Get-BRAVOManagedServiceCondition { param([string]$Name) return [pscustomobject]@{ Name = $Name; Condition = $repairCondition } }

        $repairRoot = Join-Path ([IO.Path]::GetTempPath()) ("BRAVO_MODEL_REPAIR_HEALTH_SELF_TEST_{0}" -f [guid]::NewGuid().ToString('N'))
        $repairStatePath = Join-Path $repairRoot 'BRAVO_RESTORE_STATE.json'
        $repairNow = [datetime]::new(2026, 12, 25, 9, 0, 0, [DateTimeKind]::Local)
        $repairResults = @{ OverdueText = '' }
        $repairRun = {
            param([string]$Case, [AllowNull()][string]$StateText, [string]$Condition = 'Running', [bool]$TaskEnabled = $true)
            $repairCondition = $Condition
            $repairLog.Clear()
            if ($StateText -ne '<keep>') { [IO.File]::WriteAllText($repairStatePath, $StateText, (New-Object Text.UTF8Encoding($false))) }
            try {
                $warning = Get-BRAVOHealthModelRestoreWarning -StateRoot $repairRoot -Now $repairNow -BravoServiceName 'BRAVO' -MaintenanceTaskEnabled $TaskEnabled
                $repairResults[$Case] = "$(if ($warning) { 'WARN' } else { 'none' });$(@($repairLog | ForEach-Object { ($_ -split '\|')[0] }) -join ',')"
                if ($Case -eq 'Overdue') { $repairResults['OverdueText'] = $warning }
            } catch { $repairResults[$Case] = "THROW $($_.Exception.Message)" }
        }
        $repairState = { param([datetime]$At) '{"Status":"Succeeded","LastSuccessfulRestoreAt":"' + $At.ToString('o') + '"}' }
        try {
            [void][IO.Directory]::CreateDirectory($repairRoot)
            & $repairRun 'Missing' '<keep>'
            & $repairRun 'Fresh' (& $repairState $repairNow.AddDays(-1))
            & $repairRun 'ForcedGap' (& $repairState $repairNow.AddDays(-14).AddHours(-8))
            & $repairRun 'Threshold' (& $repairState $repairNow.AddDays(-16))
            & $repairRun 'Overdue' (& $repairState $repairNow.AddDays(-16).AddMinutes(-1))
            & $repairRun 'OverdueHeld' (& $repairState $repairNow.AddDays(-30)) 'OwnedByBravo'
            & $repairRun 'Disabled' (& $repairState $repairNow.AddDays(-30)) 'Disabled'
            & $repairRun 'NotInstalled' (& $repairState $repairNow.AddDays(-30)) 'NotInstalled'
            & $repairRun 'TaskOff' (& $repairState $repairNow.AddDays(-30)) 'Running' $false
            & $repairRun 'Future' (& $repairState $repairNow.AddDays(3))
            & $repairRun 'NoDate' '{"Status":"Pending","LastSuccessfulRestoreAt":null}'
            & $repairRun 'Legacy' '{"Status":"Succeeded"}'
            & $repairRun 'BadDate' '{"LastSuccessfulRestoreAt":"не дата"}'
            & $repairRun 'BadJson' '{"Status":"Succ'
            & $repairRun 'Empty' ''
            & $repairRun 'NotObject' '[1,2]'

            # Файл, відкритий іншим процесом для запису, читається без збою.
            [IO.File]::WriteAllText($repairStatePath, (& $repairState $repairNow))
            $repairHolder = New-Object IO.FileStream($repairStatePath, [IO.FileMode]::Open, [IO.FileAccess]::ReadWrite, [IO.FileShare]'ReadWrite, Delete')
            try { & $repairRun 'HeldByWriter' '<keep>' } finally { $repairHolder.Dispose() }
        } finally {
            Remove-Item -LiteralPath $repairRoot -Recurse -Force -ErrorAction SilentlyContinue
        }
        $repairText = @($repairResults.Keys | Sort-Object | ForEach-Object { "$_=$($repairResults[$_])" }) -join ' | '
        Test-BRAVOCondition `
            -Condition (
                $repairResults['Fresh'] -eq 'none;INFO/False' -and $repairResults['ForcedGap'] -eq 'none;INFO/False' -and
                $repairResults['Threshold'] -eq 'none;INFO/False' -and
                $repairResults['Overdue'] -eq 'WARN;' -and $repairResults['OverdueHeld'] -eq 'WARN;' -and
                $repairResults['OverdueText'].Contains('понад 16 діб') -and $repairResults['OverdueText'].Contains('BRAVO_MAINTENANCE_*.log')
            ) `
            -Name 'Health/ModelRepairOverdueWarnsOnlyPastThreshold' `
            -Failure "попередження — лише понад 16 діб: рівно 16 і законна перерва після -ForceRestore (14 діб) тихі, тимчасове утримання служби BRAVO не приховує; $repairText"
        Test-BRAVOCondition `
            -Condition (
                @(@('Missing', 'NoDate', 'Legacy', 'HeldByWriter', 'Disabled', 'NotInstalled', 'TaskOff') | Where-Object { $repairResults[$_] -ne 'none;INFO/False' }).Count -eq 0 -and
                @(@('Future', 'BadDate', 'BadJson', 'Empty', 'NotObject') | Where-Object { $repairResults[$_] -ne 'none;WARNING/True' }).Count -eq 0
            ) `
            -Name 'Health/ModelRepairAgeStaysQuietWithoutProof' `
            -Failure "нова інсталяція, старий стан, вимкнена служба чи задача — рядок INFO; зіпсований стан і дата з майбутнього — без тривоги, коду 10 і винятку; $repairText"

        $repairSummary = [pscustomobject]@{ LocalVerified = $true; SftpVerified = $true; SmbVerified = $true }
        $repairPlanError = ''
        $repairPlan = $repairPlanQuiet = [pscustomobject]@{ Send = $false; Severity = '' }
        $repairPrintOld = $repairPrintOff = $repairPrintOn = ''
        try {
            $repairPlan = Get-BRAVOHealthCleanRunNotificationPlan -NotificationMode 'errors_only' -ModelRestoreOverdue $true
            $repairPlanQuiet = Get-BRAVOHealthCleanRunNotificationPlan -NotificationMode 'errors_only' -ModelRestoreOverdue $false
            $repairPrintOld = Get-BRAVOHealthSuccessFingerprint -DestinationSummary $repairSummary
            $repairPrintOff = Get-BRAVOHealthSuccessFingerprint -DestinationSummary $repairSummary -ModelRestoreOverdue $false
            $repairPrintOn = Get-BRAVOHealthSuccessFingerprint -DestinationSummary $repairSummary -ModelRestoreOverdue $true
        } catch { $repairPlanError = $_.Exception.Message }
        $repairHealthText = $repairHealthAst.Extent.Text
        Test-BRAVOCondition `
            -Condition (
                $repairPlanError -eq '' -and
                $repairPlan.Send -and $repairPlan.Severity -eq 'WARNING' -and -not $repairPlanQuiet.Send -and
                $repairPrintOld -eq $repairPrintOff -and $repairPrintOn -ne $repairPrintOff -and
                [regex]::Matches($repairHealthText, [regex]::Escape('-ModelRestoreOverdue ([bool]$script:healthModelRestoreWarning)')).Count -eq 2 -and
                $repairHealthText.Contains('Write-HealthLog $script:healthModelRestoreWarning -Level WARNING') -and
                [regex]::Matches($repairHealthText, [regex]::Escape('$resultLines.Add(":warning: $modelRestoreWarning")')).Count -eq 2
            ) `
            -Name 'Health/ModelRepairOverdueNotifiesOnceAsWarning' `
            -Failure "прострочений ремонт має йти звітом WARNING (і в errors_only) з власним відбитком дедуплікації, не змінюючи відбитка без попередження; error='$repairPlanError'"
    }
