# Домен-фрагмент self-test: Status (P2.1 — machine-readable status
# contract v1): атомарний roundtrip запису/читання, деривація status з
# exitCode, fail-closed на пошкодженій/невідомій схемі, відсутність
# secret-bearing значень і fail-soft контракти всіх чотирьох call-site'ів
# (Archive/Health/Maintenance/RestoreVerify) — телеметрія не має права
# змінювати exit code чи результат операції.
# Dot-sourced з кореневого BRAVO_SELF_TEST.ps1 -- НЕ запускається напряму.
# Успадковує з викликача: $root, Test-BRAVOCondition, $script:failures.

    Import-Module -Name (Join-Path $root 'modules\BRAVO.Status\BRAVO.Status.psd1') -Force

    # --- Roundtrip + деривація status + fail-closed читання ---
    $operationStatusTestRoot = Join-Path `
        -Path ([IO.Path]::GetTempPath()) `
        -ChildPath ("BRAVO_STATUS_SELF_TEST_{0}" -f [guid]::NewGuid().ToString("N"))
    try {
        [void](New-Item -ItemType Directory -Path $operationStatusTestRoot -Force)
        Write-BRAVOOperationStatus -StateRoot $operationStatusTestRoot -Operation Health `
            -ExitCode 0 -ExitCodeName 'Success' -StartedAt (Get-Date).AddMinutes(-2) `
            -Details @{ localVerified = $true; issueCount = 0 }
        $operationStatusPath = Get-BRAVOOperationStatusPath -StateRoot $operationStatusTestRoot -Operation Health
        $operationStatusOk = Get-BRAVOOperationStatus -Path $operationStatusPath
        $operationStatusBytes = [IO.File]::ReadAllBytes($operationStatusPath)
        Write-BRAVOOperationStatus -StateRoot $operationStatusTestRoot -Operation Health `
            -ExitCode 10 -ExitCodeName 'SuccessWithWarnings' -StartedAt (Get-Date)
        $operationStatusWarn = Get-BRAVOOperationStatus -Path $operationStatusPath
        Write-BRAVOOperationStatus -StateRoot $operationStatusTestRoot -Operation Health `
            -ExitCode 43 -ExitCodeName 'RestoreFailed' -StartedAt (Get-Date)
        $operationStatusError = Get-BRAVOOperationStatus -Path $operationStatusPath
        Test-BRAVOCondition `
            -Condition (
                [bool]$operationStatusOk.Exists -and -not [bool]$operationStatusOk.Corrupt -and
                [int]$operationStatusOk.State.schemaVersion -eq 1 -and
                [string]$operationStatusOk.State.operation -eq 'Health' -and
                [string]$operationStatusOk.State.status -eq 'OK' -and
                [string]$operationStatusOk.State.host -eq [string]$env:COMPUTERNAME -and
                [bool]$operationStatusOk.State.details.localVerified -and
                -not ($operationStatusBytes.Length -ge 3 -and $operationStatusBytes[0] -eq 0xEF) -and
                [string]$operationStatusWarn.State.status -eq 'WARNINGS' -and
                [string]$operationStatusError.State.status -eq 'ERROR' -and
                @(Get-ChildItem -LiteralPath (Split-Path $operationStatusPath -Parent) -Force -File |
                    Where-Object { $_.Name -like '.BRAVO_STATUS_*' }).Count -eq 0
            ) `
            -Name 'Status/AtomicWriteRoundTripAndExitCodeDerivation' `
            -Failure 'BRAVO.Status: schemaVersion=1, UTF-8 без BOM, без .tmp/.bak-залишків; status деривується з exitCode в одному місці (0=OK, 10=WARNINGS, інше=ERROR)'

        [IO.File]::WriteAllText($operationStatusPath, '{"schemaVersion":99}', (New-Object Text.UTF8Encoding($false)))
        $operationStatusUnknownSchema = Get-BRAVOOperationStatus -Path $operationStatusPath
        [IO.File]::WriteAllText($operationStatusPath, 'garbage{{{', (New-Object Text.UTF8Encoding($false)))
        $operationStatusGarbage = Get-BRAVOOperationStatus -Path $operationStatusPath
        $operationStatusMissing = Get-BRAVOOperationStatus -Path (Join-Path $operationStatusTestRoot 'absent.json')
        Test-BRAVOCondition `
            -Condition (
                [bool]$operationStatusUnknownSchema.Corrupt -and
                [bool]$operationStatusGarbage.Corrupt -and
                -not [bool]$operationStatusMissing.Exists
            ) `
            -Name 'Status/CorruptedOrUnknownSchemaFailsClosed' `
            -Failure 'Get-BRAVOOperationStatus: невідома schemaVersion або сміття -> Corrupt (без мовчазної міграції); відсутній файл -> Exists=false'

        # Контракт «жодних secret-bearing values»: серіалізований JSON
        # типового запису не містить полів-носіїв секретів.
        Write-BRAVOOperationStatus -StateRoot $operationStatusTestRoot -Operation Archive `
            -ExitCode 0 -ExitCodeName 'Success' -StartedAt (Get-Date) `
            -Details @{ generationId = 'GEN_1'; componentsSucceeded = 3; componentsTotal = 3; totalCreatedBytes = 123456 }
        $operationStatusSerialized = [IO.File]::ReadAllText(
            (Get-BRAVOOperationStatusPath -StateRoot $operationStatusTestRoot -Operation Archive), [Text.Encoding]::UTF8)
        Test-BRAVOCondition `
            -Condition ($operationStatusSerialized -notmatch '(?i)(password|secret|token|webhook|sftp://)') `
            -Name 'Status/NoSecretBearingFields' `
            -Failure 'status-файл не повинен містити secret-bearing значень (password/token/webhook/URI з credentials)'
    } finally {
        Remove-Item -LiteralPath $operationStatusTestRoot -Recurse -Force -ErrorAction SilentlyContinue
    }

    # --- Fail-soft контракти call-site'ів: виклик обгорнутий try/catch і
    # стоїть ПІСЛЯ обчислення exit code (телеметрія не змінює результат) ---
    $statusCallSiteContracts = @(
        @{
            # #291: перший (і для контрольованих виходів єдиний) виклик в
            # Archive — у fail-soft helper'і Write-BRAVOArchiveOperationStatus,
            # який пишуть хвіст Main і ранні виходи; exit code він отримує
            # параметром. Порядок «хвостовий виклик ПІСЛЯ обчислення exit
            # code» перевіряється окремо нижче (CallSiteAfterExitCode).
            Label = 'Archive'
            Path = 'modules\BRAVO.Archive\BRAVO.Archive.Runtime.ps1'
            RequiredAfter = '$writeArchiveEarlyExitStatus = {'
        }
        @{
            Label = 'Health'
            Path = 'modules\BRAVO.Health\BRAVO.Health.Runtime.ps1'
            RequiredAfter = '$script:healthRuntimeExitCode = $healthExitCode'
        }
        @{
            # #478: перший Write-BRAVOOperationStatus у Maintenance — у
            # fail-soft helper'і Write-BRAVOMaintenanceEarlyExitStatus (ранні
            # виходи; exit code він отримує параметром). Порядок «виклик
            # disk-preflight / фінальний ПІСЛЯ обчислення exit code»
            # перевіряється нижче окремо (CallSiteAfterExitCode).
            Label = 'Maintenance'
            Path = 'modules\BRAVO.Maintenance\BRAVO.Maintenance.Runtime.ps1'
            RequiredAfter = 'function Write-BRAVOMaintenanceEarlyExitStatus'
        }
        @{
            Label = 'RestoreVerify'
            Path = 'BRAVO_RESTORE_TEST.ps1'
            RequiredAfter = '$drillExitCodeForState = Resolve-BRAVOExitCode'
        }
    )
    foreach ($statusCallSite in $statusCallSiteContracts) {
        $statusCallSiteText = [IO.File]::ReadAllText((Join-Path $root $statusCallSite.Path), [Text.Encoding]::UTF8)
        $statusWriteIndex = $statusCallSiteText.IndexOf('Write-BRAVOOperationStatus')
        $exitCodeIndex = $statusCallSiteText.IndexOf([string]$statusCallSite.RequiredAfter)
        # try { ... Write-BRAVOOperationStatus ... } catch: перевіряємо, що
        # безпосередньо перед викликом у тому самому файлі є "try {" ближче,
        # ніж будь-який розрив (груба, але стабільна перевірка обгортки).
        $statusTryIndex = if ($statusWriteIndex -ge 0) {
            $statusCallSiteText.LastIndexOf('try {', $statusWriteIndex)
        } else { -1 }
        Test-BRAVOCondition `
            -Condition (
                $statusWriteIndex -ge 0 -and
                $exitCodeIndex -ge 0 -and
                $statusWriteIndex -gt $exitCodeIndex -and
                $statusTryIndex -ge 0 -and
                ($statusWriteIndex - $statusTryIndex) -lt 2500
            ) `
            -Name "Status/CallSiteIsFailSoft[$($statusCallSite.Label)]" `
            -Failure "$($statusCallSite.Path): Write-BRAVOOperationStatus має стояти ПІСЛЯ обчислення exit code і всередині try/catch (fail-soft; телеметрія не змінює результат операції)"
    }

    # #291: Archive пише статус через helper — хвостовий виклик helper'а
    # (останній у файлі; ранні виходи стоять вище) мусить іти ПІСЛЯ
    # остаточного обчислення exit code і передавати саме його, а сам helper
    # — бути першим сирим викликом (контракт [Archive] вище) у try/catch.
    $archiveStatusText = [IO.File]::ReadAllText((Join-Path $root 'modules\BRAVO.Archive\BRAVO.Archive.Runtime.ps1'), [Text.Encoding]::UTF8)
    $archiveStatusExitCodeIndex = $archiveStatusText.IndexOf('$script:processExitCode = Resolve-BRAVOExitCode -HasWarnings')
    # Останній ВИКЛИК (рядок, що починається з імені команди), а не згадка
    # в коментарі чи визначенні функції.
    $archiveStatusCallMatches = [regex]::Matches($archiveStatusText, '(?m)^[ \t]*Write-BRAVOArchiveOperationStatus[ \t]+`')
    $archiveStatusTailCallIndex = if ($archiveStatusCallMatches.Count -gt 0) {
        $archiveStatusLastCall = $archiveStatusCallMatches[$archiveStatusCallMatches.Count - 1]
        $archiveStatusLastCall.Index + $archiveStatusLastCall.Value.IndexOf('Write-BRAVOArchiveOperationStatus')
    } else { -1 }
    $archiveStatusHelperIndex = $archiveStatusText.IndexOf('function Write-BRAVOArchiveOperationStatus')
    $archiveStatusTailCallText = if ($archiveStatusTailCallIndex -ge 0) {
        $archiveStatusText.Substring($archiveStatusTailCallIndex, [Math]::Min(300, $archiveStatusText.Length - $archiveStatusTailCallIndex))
    } else { '' }
    Test-BRAVOCondition `
        -Condition (
            $archiveStatusExitCodeIndex -ge 0 -and
            $archiveStatusHelperIndex -ge 0 -and
            $archiveStatusTailCallIndex -gt $archiveStatusExitCodeIndex -and
            $archiveStatusTailCallText -match '^Write-BRAVOArchiveOperationStatus\s+`?\s*-ExitCode\s+\$script:processExitCode(?!\w)'
        ) `
        -Name 'Status/CallSiteAfterExitCode[ArchiveTail]' `
        -Failure 'modules\BRAVO.Archive\BRAVO.Archive.Runtime.ps1: хвостовий виклик Write-BRAVOArchiveOperationStatus має стояти ПІСЛЯ остаточного обчислення exit code і передавати -ExitCode $script:processExitCode'

    # #291: BRAVO_STATUS_Archive.json — статус нічної копії. Кожен сирий
    # Write-BRAVOOperationStatus в Archive (helper і фатальний catch навколо
    # Main) мусить бути під guard'ом -SyncBAZA, інакше денна синхронізація
    # (зокрема її крах з exit 90) перезапише статус нічної копії.
    $archiveSyncBazaGuardText = '(Test-Path variable:SyncBAZA) -and $SyncBAZA'
    $archiveRawStatusIndexes = New-Object 'System.Collections.Generic.List[int]'
    $archiveRawStatusSearchFrom = 0
    while ($true) {
        $archiveRawStatusIndex = $archiveStatusText.IndexOf('Write-BRAVOOperationStatus `', $archiveRawStatusSearchFrom)
        if ($archiveRawStatusIndex -lt 0) { break }
        $archiveRawStatusIndexes.Add($archiveRawStatusIndex)
        $archiveRawStatusSearchFrom = $archiveRawStatusIndex + 1
    }
    $archiveUnguardedStatusCount = 0
    foreach ($archiveRawStatusIndex in $archiveRawStatusIndexes) {
        $archiveGuardIndex = $archiveStatusText.LastIndexOf($archiveSyncBazaGuardText, $archiveRawStatusIndex)
        if ($archiveGuardIndex -lt 0 -or ($archiveRawStatusIndex - $archiveGuardIndex) -gt 2200) {
            $archiveUnguardedStatusCount++
        }
    }
    Test-BRAVOCondition `
        -Condition ($archiveRawStatusIndexes.Count -ge 2 -and $archiveUnguardedStatusCount -eq 0) `
        -Name 'Status/ArchiveStatusWritesSkipSyncBaza' `
        -Failure "modules\BRAVO.Archive\BRAVO.Archive.Runtime.ps1: кожен Write-BRAVOOperationStatus (helper і фатальний catch) має бути під guard'ом -SyncBAZA; викликів=$($archiveRawStatusIndexes.Count), без guard'а=$archiveUnguardedStatusCount"

    # --- #479/#478 (мінімальний v1-порт частин A+B PR #493; рішення власника
    # D-A: код 20 SkippedLockBusy -> status WARNINGS, схема лишається v1) ---
    $statusExitCodesModulePath = Join-Path $root 'modules\BRAVO.ExitCodes\BRAVO.ExitCodes.psd1'
    Import-Module -Name $statusExitCodesModulePath -ErrorAction Stop
    $statusMappingActual = (@(foreach ($statusMappingCode in 0, 10, 20, 30, 32, 40, 41, 90) {
        try {
            '{0}={1}' -f $statusMappingCode, (Get-BRAVOExitCodeStatus -Code $statusMappingCode)
        } catch {
            '{0}=THROW' -f $statusMappingCode
        }
    })) -join ';'
    Test-BRAVOCondition `
        -Condition ($statusMappingActual -ceq '0=OK;10=WARNINGS;20=WARNINGS;30=ERROR;32=ERROR;40=ERROR;41=ERROR;90=ERROR') `
        -Name 'Status/ExitCodeStatusMapping' `
        -Failure "Get-BRAVOExitCodeStatus (BRAVO.ExitCodes) — єдине джерело: 0=OK, 10/20=WARNINGS, решта=ERROR; фактично: $statusMappingActual"

    $statusLockBusyRoot = Join-Path ([IO.Path]::GetTempPath()) ("BRAVO_STATUS_SELF_TEST_{0}" -f [guid]::NewGuid().ToString("N"))
    try {
        [void](New-Item -ItemType Directory -Path $statusLockBusyRoot -Force)
        Write-BRAVOOperationStatus -StateRoot $statusLockBusyRoot -Operation Health `
            -ExitCode 20 -ExitCodeName 'SkippedLockBusy' -StartedAt (Get-Date)
        $statusLockBusy = Get-BRAVOOperationStatus -Path (Get-BRAVOOperationStatusPath -StateRoot $statusLockBusyRoot -Operation Health)
        Test-BRAVOCondition `
            -Condition (
                -not [bool]$statusLockBusy.Corrupt -and
                [string]$statusLockBusy.State.status -ceq 'WARNINGS' -and
                [int]$statusLockBusy.State.exitCode -eq 20 -and
                [int]$statusLockBusy.State.schemaVersion -eq 1
            ) `
            -Name 'Status/ExitCode20IsWarningsSchemaV1' `
            -Failure 'Write-BRAVOOperationStatus -ExitCode 20 має писати status=WARNINGS (D-A) зі schemaVersion=1'

        # QA-001 (відомий P1 PR #493): запис статусу не залежить від того, чи
        # імпортовано BRAVO.ExitCodes у сесію викликача. Чистий powershell.exe
        # імпортує ЛИШЕ BRAVO.Status.
        $statusCleanScript = Join-Path $statusLockBusyRoot 'clean-session.ps1'
        $statusCleanLines = @(
            'param([string]$StatusModule, [string]$StateRoot)',
            '$ErrorActionPreference = ''Stop''',
            'Import-Module -Name $StatusModule -ErrorAction Stop',
            'if (Get-Command -Name Get-BRAVOExitCodeStatus -ErrorAction SilentlyContinue) { Write-Output ''PRELOADED''; exit 3 }',
            'foreach ($code in 0, 10, 20, 30, 90) {',
            '    Write-BRAVOOperationStatus -StateRoot $StateRoot -Operation Archive -ExitCode $code -StartedAt (Get-Date)',
            '    $parsed = Get-Content -LiteralPath (Get-BRAVOOperationStatusPath -StateRoot $StateRoot -Operation Archive) -Raw | ConvertFrom-Json',
            '    Write-Output (''{0}={1}/v{2}'' -f $code, $parsed.status, $parsed.schemaVersion)',
            '}'
        )
        [IO.File]::WriteAllLines($statusCleanScript, $statusCleanLines, (New-Object Text.UTF8Encoding($true)))
        # Без -ExecutionPolicy: дочірній процес успадковує політику прогону
        # self-test через PSExecutionPolicyPreference (той самий патерн, що
        # дочірні BRAVO_SELF_TEST.ps1 у моноліті); Bypass поза allowlist
        # заборонено ci\Test-BRAVOForbiddenPattern.ps1.
        $statusCleanOutput = @(& powershell.exe -NoProfile -File $statusCleanScript `
                -StatusModule (Join-Path $root 'modules\BRAVO.Status\BRAVO.Status.psd1') -StateRoot $statusLockBusyRoot 2>&1 |
            ForEach-Object { [string]$_ })
        $statusCleanExit = $LASTEXITCODE
        Test-BRAVOCondition `
            -Condition (
                $statusCleanExit -eq 0 -and
                ($statusCleanOutput -join ';') -ceq '0=OK/v1;10=WARNINGS/v1;20=WARNINGS/v1;30=ERROR/v1;90=ERROR/v1'
            ) `
            -Name 'Status/WriteWithoutPreimportedExitCodes' `
            -Failure "QA-001: запис статусу в чистому powershell.exe без попереднього імпорту BRAVO.ExitCodes не має падати; exit=$statusCleanExit; вивід: $($statusCleanOutput -join ' | ')"
    } finally {
        Remove-Item -LiteralPath $statusLockBusyRoot -Recurse -Force -ErrorAction SilentlyContinue
    }

    # --- #478: ранні виходи Maintenance/Archive йдуть через helper, який
    # best-effort пише status (помилка запису -> лише WARNING у лог, exit code
    # не змінюється) і лише потім робить exit. ---
    function Get-BRAVOStatusTestExitLines {
        # Нормалізований текст кожного ExitStatementAst (без Complete-* викликів).
        param([Parameter(Mandatory = $true)][string]$Path)
        $statusParseErrors = $null
        $statusParseTokens = $null
        $statusParsedAst = [Management.Automation.Language.Parser]::ParseFile($Path, [ref]$statusParseTokens, [ref]$statusParseErrors)
        $statusExitNodes = $statusParsedAst.FindAll({ param($node) $node -is [Management.Automation.Language.ExitStatementAst] }, $true)
        return @($statusExitNodes | ForEach-Object { ([string]$_.Extent.Text -replace '\s+', ' ').Trim() })
    }
    function Get-BRAVOStatusTestFunctionText {
        param([Parameter(Mandatory = $true)][string]$Path, [Parameter(Mandatory = $true)][string[]]$Name)
        $statusParseErrors = $null
        $statusParseTokens = $null
        $statusParsedAst = [Management.Automation.Language.Parser]::ParseFile($Path, [ref]$statusParseTokens, [ref]$statusParseErrors)
        $statusFunctionNodes = $statusParsedAst.FindAll({ param($node)
                $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $Name -contains $node.Name }, $true)
        return (@($statusFunctionNodes | ForEach-Object { $_.Extent.Text }) -join "`r`n`r`n")
    }

    function Get-BRAVOStatusTestScriptBlockAssignmentText {
        param([Parameter(Mandatory = $true)][string]$Path, [Parameter(Mandatory = $true)][string]$VariableName)
        $statusParseErrors = $null
        $statusParseTokens = $null
        $statusParsedAst = [Management.Automation.Language.Parser]::ParseFile($Path, [ref]$statusParseTokens, [ref]$statusParseErrors)
        $statusAssignmentNodes = $statusParsedAst.FindAll({ param($node)
                $node -is [Management.Automation.Language.AssignmentStatementAst] -and
                $node.Left.Extent.Text -ceq ('$' + $VariableName) }, $true)
        return (@($statusAssignmentNodes | ForEach-Object { $_.Extent.Text }) -join "`r`n")
    }

    $statusMaintenancePath = Join-Path $root 'modules\BRAVO.Maintenance\BRAVO.Maintenance.Runtime.ps1'
    $statusMaintenanceExits = Get-BRAVOStatusTestExitLines -Path $statusMaintenancePath
    $statusMaintenanceText = [IO.File]::ReadAllText($statusMaintenancePath, [Text.Encoding]::UTF8)
    # Дозволені сирі exit: Recovery/lock-busy/RecoverServices/диск-preflight/
    # дочірній елевований процес/фінальний, а також єдиний exit у helper'і.
    # Чи пише кожен із них статус, перевіряє Status/EveryEarlyExitWritesStatusOrIsExempt.
    $statusMaintenanceAllowedRawExits = @(
        'exit $ExitCode',
        'Exit $elevatedProcess.ExitCode',
        'exit (Invoke-BRAVOMaintenanceRecoverServicesProfile -ForceRestore:$ForceRestore -RunMissedRestoreOnly:$RunMissedRestoreOnly)',
        'exit $recoveryNoWorkExitCode',
        'exit $diskPreflightExitCode',
        'exit (Resolve-BRAVOExitCode -LockBusy)',
        'exit (Resolve-BRAVOExitCode -LockBusy)',
        'exit $recoveryVetoExitCode',
        'exit 20',
        'exit (Resolve-BRAVOExitCode -ToolIntegrityViolation)',
        'exit $script:maintenanceRuntimeExitCode'
    )
    $statusMaintenanceRawExitDiff = @(Compare-Object -ReferenceObject $statusMaintenanceAllowedRawExits -DifferenceObject $statusMaintenanceExits)
    $statusMaintenanceEarlyCalls = @([regex]::Matches($statusMaintenanceText, '(?m)^\s*Complete-BRAVOMaintenanceEarlyExit\s+-ExitCode\s+(\d+|\(Resolve-BRAVOExitCode\s+-\w+\))\s+-Reason\s+''(\w+)''') |
        ForEach-Object { '{0}:{1}' -f $_.Groups[1].Value, $_.Groups[2].Value })
    $statusMaintenanceExpectedEarly = @(
        '30:ConfigurationLoad', '30:MissingConfigParameter', '30:MissingConfigParameter', '30:InvalidConfigValues',
        '30:InvalidExcludedDrives', '30:RangeIdLogPathUndefined', '30:ArchivePasswordInConfig',
        '31:ArchivePasswordMissing', '31:NotificationWebhookMissing', '30:InvalidAutoShutdown',
        '30:InvalidArchiveAfterMaintenance', '90:AdministratorRequired', '90:PowerShellVersion',
        '90:Unsupported32BitOS', '90:UnsupportedWindowsVersion', '30:EffectiveRootsUndefined',
        '90:LogDirectoryCreateFailed', '(Resolve-BRAVOExitCode -InvalidConfiguration):UnsupportedOperatingSystem'
    )
    $statusMaintenanceWriterText = Get-BRAVOStatusTestFunctionText -Path $statusMaintenancePath -Name @('Write-BRAVOMaintenanceEarlyExitStatus')
    $statusMaintenanceHelperText = Get-BRAVOStatusTestFunctionText -Path $statusMaintenancePath -Name @('Complete-BRAVOMaintenanceEarlyExit')
    Test-BRAVOCondition `
        -Condition (
            $statusMaintenanceRawExitDiff.Count -eq 0 -and
            @(Compare-Object -ReferenceObject $statusMaintenanceExpectedEarly -DifferenceObject $statusMaintenanceEarlyCalls).Count -eq 0 -and
            $statusMaintenanceWriterText.Contains('Write-BRAVOOperationStatus') -and
            $statusMaintenanceWriterText.Contains('Get-BRAVOExitCodeName') -and
            $statusMaintenanceWriterText -match '(?s)try\s*\{.*Write-BRAVOOperationStatus.*\}\s*catch\s*\{.*Write-Warning' -and
            $statusMaintenanceHelperText -match '(?s)Write-BRAVOMaintenanceEarlyExitStatus.*exit \$ExitCode' -and
            $statusMaintenanceText -match '(?s)Write-BRAVOMaintenanceEarlyExitStatus -ExitCode \(Resolve-BRAVOExitCode -ToolIntegrityViolation\) -Reason ''ToolIntegrityViolation''\s+exit \(Resolve-BRAVOExitCode -ToolIntegrityViolation\)'
        ) `
        -Name 'Status/MaintenanceEarlyExitsWriteStatus' `
        -Failure "Maintenance: ранні виходи (#478) мають іти через Complete-BRAVOMaintenanceEarlyExit (status, потім exit); сирі exit лише з allowlist (Recovery/lock-busy/RecoverServices/disk-preflight/child/фінальний). Різниця сирих exit: $((@($statusMaintenanceRawExitDiff | ForEach-Object { '{0} {1}' -f $_.SideIndicator, $_.InputObject })) -join ' | '); ранні виклики: $($statusMaintenanceEarlyCalls -join ',')"

    # Запис disk-preflight (власні лічильники) лишається після обчислення exit code, у try/catch.
    $statusDiskExitIndex = $statusMaintenanceText.IndexOf('$script:maintenanceRuntimeExitCode = $diskPreflightExitCode')
    $statusDiskWriteIndex = if ($statusDiskExitIndex -ge 0) { $statusMaintenanceText.IndexOf('Write-BRAVOOperationStatus', $statusDiskExitIndex) } else { -1 }
    $statusDiskTryIndex = if ($statusDiskWriteIndex -ge 0) { $statusMaintenanceText.LastIndexOf('try {', $statusDiskWriteIndex) } else { -1 }
    Test-BRAVOCondition `
        -Condition ($statusDiskWriteIndex -gt $statusDiskExitIndex -and $statusDiskExitIndex -ge 0 -and $statusDiskTryIndex -gt $statusDiskExitIndex -and ($statusDiskWriteIndex - $statusDiskTryIndex) -lt 600) `
        -Name 'Status/CallSiteAfterExitCode[MaintenanceDiskPreflight]' `
        -Failure 'Maintenance: запис статусу disk-preflight має стояти ПІСЛЯ обчислення exit code і всередині try/catch'

    $statusArchivePath = Join-Path $root 'modules\BRAVO.Archive\BRAVO.Archive.Runtime.ps1'
    $statusArchiveExits = Get-BRAVOStatusTestExitLines -Path $statusArchivePath
    $statusArchiveText = [IO.File]::ReadAllText($statusArchivePath, [Text.Encoding]::UTF8)
    # Ранні виходи конфігурації: `& $writeArchiveEarlyExitStatus <код> '<причина>'`
    # і одразу за ним буквальний `Exit <той самий код>` (scriptblock, а не
    # function — див. коментар у runtime). Решта числових exit: forward Health
    # без компонента (90) і фінальний (0); нечислові — child/Test-Compatibility
    # (останні пишуть статус самі) та фінальний.
    $statusArchiveEarlyPairs = @([regex]::Matches($statusArchiveText, '(?m)^[ \t]*&\s+\$writeArchiveEarlyExitStatus\s+(\d+)\s+''(\w+)''\r?\n[ \t]*[Ee]xit\s+\1\b') |
        ForEach-Object { '{0}:{1}' -f $_.Groups[1].Value, $_.Groups[2].Value })
    $statusArchiveExpectedEarly = @(
        '30:ConfigurationLoad', '30:FreeSpaceConfiguration', '36:PrivilegeRequired',
        '30:InstitutionSettings', '30:InstitutionSettings'
    )
    $statusArchiveNumericExits = @($statusArchiveExits | Where-Object { $_ -match '^exit \d+$' } | ForEach-Object { $_.ToLowerInvariant() } | Sort-Object)
    $statusArchiveExpectedNumericExits = @('exit 0', 'exit 30', 'exit 30', 'exit 30', 'exit 30', 'exit 36', 'exit 90')
    $statusArchiveBlockText = Get-BRAVOStatusTestFunctionText -Path $statusArchivePath -Name @('Write-BRAVOArchiveOperationStatus')
    $statusArchiveBlockIndex = $statusArchiveText.IndexOf('$writeArchiveEarlyExitStatus = {')
    Test-BRAVOCondition `
        -Condition (
            @(Compare-Object -ReferenceObject $statusArchiveExpectedEarly -DifferenceObject $statusArchiveEarlyPairs).Count -eq 0 -and
            @(Compare-Object -ReferenceObject $statusArchiveExpectedNumericExits -DifferenceObject $statusArchiveNumericExits).Count -eq 0 -and
            $statusArchiveBlockIndex -ge 0 -and
            $statusArchiveBlockIndex -lt $statusArchiveText.IndexOf('& $writeArchiveEarlyExitStatus 30 ''ConfigurationLoad''') -and
            $statusArchiveText.Substring($statusArchiveBlockIndex, 3000) -match '(?s)try\s*\{.*Write-BRAVOOperationStatus.*\}\s*catch\s*\{.*Write-Log' -and
            $statusArchiveText.Substring($statusArchiveBlockIndex, 3000).Contains('(Test-Path variable:SyncBAZA) -and $SyncBAZA')
        ) `
        -Name 'Status/ArchiveEarlyExitsWriteStatus' `
        -Failure "Archive: ранні виходи конфігурації (#478) мають писати статус через `$writeArchiveEarlyExitStatus перед буквальним Exit; пари: $($statusArchiveEarlyPairs -join ','); числові exit: $($statusArchiveNumericExits -join ',')"

    # #598: кожен exit Maintenance і Archive або має перед собою запис статусу
    # в тому самому блоці, або названий тут як свідомий виняток.
    $statusExitExemptions = @{
        Maintenance = @{
            'Exit $elevatedProcess.ExitCode' = 'статус пише дочірній елевований процес'
            'exit (Invoke-BRAVOMaintenanceRecoverServicesProfile -ForceRestore:$ForceRestore -RunMissedRestoreOnly:$RunMissedRestoreOnly)' = 'окрема операція, не обслуговування'
        }
        Archive = @{
            'exit $LASTEXITCODE' = 'переадресація в BRAVO_HEALTH: Health пише власний статус'
            'Exit $elevatedProcess.ExitCode' = 'статус пише дочірній елевований процес'
            'exit 90' = 'бракує BRAVO_HEALTH.ps1: прогін архівації не починався'
            # Статус пише Main до return. Свідомо не пишуть зайнятий lock (#291),
            # непотрібне підхоплення копії та -SyncBAZA.
            'Exit $script:processExitCode' = 'фінальний вихід після Main'
        }
    }
    $statusExitWriters = @('Write-BRAVOMaintenanceEarlyExitStatus', 'Write-BRAVOArchiveOperationStatus', 'Write-BRAVOOperationStatus')
    $statusExitProblems = @()
    foreach ($statusExitCase in @(@{ Label = 'Maintenance'; Path = $statusMaintenancePath }, @{ Label = 'Archive'; Path = (Join-Path $root 'modules\BRAVO.Archive\BRAVO.Archive.Runtime.ps1') })) {
        $statusParseErrors = $null
        $statusParseTokens = $null
        $statusExitAst = [Management.Automation.Language.Parser]::ParseFile($statusExitCase.Path, [ref]$statusParseTokens, [ref]$statusParseErrors)
        foreach ($statusExitNode in $statusExitAst.FindAll({ param($node) $node -is [Management.Automation.Language.ExitStatementAst] }, $true)) {
            $statusExitText = ([string]$statusExitNode.Extent.Text -replace '\s+', ' ').Trim()
            if ($statusExitExemptions[$statusExitCase.Label].ContainsKey($statusExitText)) { continue }
            $statusExitWritten = $false
            foreach ($statusSibling in @($statusExitNode.Parent.Statements)) {
                if ($statusSibling.Extent.StartOffset -ge $statusExitNode.Extent.StartOffset) { break }
                foreach ($statusSiblingCommand in $statusSibling.FindAll({ param($node) $node -is [Management.Automation.Language.CommandAst] }, $true)) {
                    if ($statusExitWriters -contains $statusSiblingCommand.GetCommandName() -or
                        $statusSiblingCommand.CommandElements[0].Extent.Text -ceq '$writeArchiveEarlyExitStatus') { $statusExitWritten = $true }
                }
            }
            if (-not $statusExitWritten) { $statusExitProblems += ('{0}:{1} {2}' -f $statusExitCase.Label, $statusExitNode.Extent.StartLineNumber, $statusExitText) }
        }
    }
    Test-BRAVOCondition `
        -Condition ($statusExitProblems.Count -eq 0) `
        -Name 'Status/EveryEarlyExitWritesStatusOrIsExempt' `
        -Failure "exit без запису статусу і без явного винятку (#598): $($statusExitProblems -join '; ')"

    # #479/#598: severity події про завершення прогону — лише з BRAVO.ExitCodes.
    $statusSeverityProblems = @()
    foreach ($statusSeverityCase in @(
            @{ Path = $statusMaintenancePath; Variable = '$operationsSeverity' }
            @{ Path = (Join-Path $root 'modules\BRAVO.Archive\BRAVO.Archive.Runtime.ps1'); Variable = '$finalSeverity' }
        )) {
        $statusSeverityErrors = $null
        $statusSeverityTokens = $null
        $statusSeverityAst = [Management.Automation.Language.Parser]::ParseFile($statusSeverityCase.Path, [ref]$statusSeverityTokens, [ref]$statusSeverityErrors)
        $statusSeverityAssignments = @($statusSeverityAst.FindAll({ param($node)
                    $node -is [Management.Automation.Language.AssignmentStatementAst] -and $node.Left.Extent.Text -ceq $statusSeverityCase.Variable }, $true))
        if ($statusSeverityAssignments.Count -ne 1 -or $statusSeverityAssignments[0].Right.Extent.Text -notmatch '^Get-BRAVOExitCodeSeverity -Code \$\w+$') {
            $statusSeverityProblems += "$($statusSeverityCase.Variable): $(@($statusSeverityAssignments | ForEach-Object { $_.Right.Extent.Text }) -join ' | ')"
        }
    }
    Test-BRAVOCondition `
        -Condition ($statusSeverityProblems.Count -eq 0) `
        -Name 'Status/FinalEventSeverityComesFromExitCodes' `
        -Failure "severity фінальної Operations-події має братися з Get-BRAVOExitCodeSeverity: $($statusSeverityProblems -join '; ')"

    # #598: -KeepStronger — слабший результат не затирає помилку чи новіший прогін.
    $statusKeepRoot = Join-Path ([IO.Path]::GetTempPath()) ("BRAVO_STATUS_SELF_TEST_{0}" -f [guid]::NewGuid().ToString("N"))
    $statusKeepModule = Get-Module -Name 'BRAVO.Status'
    $statusKeepTimeout = & $statusKeepModule { $script:OperationStatusWriteLockTimeoutMilliseconds }
    try {
        $statusKeepPath = Get-BRAVOOperationStatusPath -StateRoot $statusKeepRoot -Operation Maintenance
        [void](New-Item -ItemType Directory -Path (Split-Path -Path $statusKeepPath -Parent) -Force)
        $statusKeepNow = Get-Date
        $statusKeepCases = @(
            @{ Name = 'missing'; Code = 20; Written = $true; Final = 'WARNINGS' }
            @{ Name = 'corrupt'; Raw = '{"schemaVersion":1,'; Code = 20; Written = $true; Final = 'WARNINGS' }
            @{ Name = 'legacyNoFinishedAt'; Raw = '{"schemaVersion":1,"status":"OK","exitCode":0}'; Code = 20; Written = $true; Final = 'WARNINGS' }
            @{ Name = 'legacyErrorNoFinishedAt'; Raw = '{"schemaVersion":1,"status":"ERROR","exitCode":60}'; Code = 10; Written = $false; Final = 'ERROR' }
            @{ Name = 'olderOk'; Previous = 0; Finished = $statusKeepNow.AddHours(-10); Code = 20; Written = $true; Final = 'WARNINGS' }
            @{ Name = 'newerOk'; Previous = 0; Finished = $statusKeepNow.AddMinutes(-1); Code = 20; Written = $false; Final = 'OK' }
            @{ Name = 'futureOk'; Previous = 0; Finished = $statusKeepNow.AddDays(2); Code = 20; Written = $true; Final = 'WARNINGS' }
            @{ Name = 'previousError'; Previous = 60; Finished = $statusKeepNow.AddHours(-10); Code = 10; Written = $false; Final = 'ERROR' }
            @{ Name = 'errorOverError'; Previous = 60; Finished = $statusKeepNow.AddHours(-10); Code = 32; Written = $true; Final = 'ERROR' }
        )
        $statusKeepProblems = @()
        foreach ($statusKeepCase in $statusKeepCases) {
            if ([IO.File]::Exists($statusKeepPath)) { [IO.File]::Delete($statusKeepPath) }
            if ($statusKeepCase.ContainsKey('Raw')) { [IO.File]::WriteAllText($statusKeepPath, $statusKeepCase.Raw) }
            if ($statusKeepCase.ContainsKey('Previous')) {
                Write-BRAVOOperationStatus -StateRoot $statusKeepRoot -Operation Maintenance -ExitCode $statusKeepCase.Previous `
                    -StartedAt $statusKeepCase.Finished.AddMinutes(-5) -FinishedAt $statusKeepCase.Finished
            }
            $statusKeepResult = Write-BRAVOOperationStatus -StateRoot $statusKeepRoot -Operation Maintenance -ExitCode $statusKeepCase.Code `
                -StartedAt $statusKeepNow.AddMinutes(-30) -KeepStronger
            $statusKeepFinal = Get-BRAVOOperationStatus -Path $statusKeepPath
            $statusKeepFinalText = if ($statusKeepFinal.Corrupt) { 'CORRUPT' } else { [string]$statusKeepFinal.State.status }
            if ([bool]$statusKeepResult.Written -ne $statusKeepCase.Written -or $statusKeepFinalText -cne $statusKeepCase.Final) {
                $statusKeepProblems += "$($statusKeepCase.Name): written=$($statusKeepResult.Written) final=$statusKeepFinalText"
            }
        }
        # Справжній прогін замінює помилку, як і раніше, і нічого не повертає.
        $statusKeepRealOutput = @(Write-BRAVOOperationStatus -StateRoot $statusKeepRoot -Operation Maintenance -ExitCode 0 -StartedAt $statusKeepNow)
        if ($statusKeepRealOutput.Count -ne 0 -or [string](Get-BRAVOOperationStatus -Path $statusKeepPath).State.status -cne 'OK') { $statusKeepProblems += 'realRun' }
        # Справжній прогін записав ERROR між читанням і заміною слабшого запису.
        $statusKeepOriginal = & $statusKeepModule { ${function:Get-BRAVOOperationStatusKeepReason} }
        try {
            & $statusKeepModule {
                param($Original, $Root)
                $script:SelfTestKeepOriginal = $Original
                $script:SelfTestKeepRoot = $Root
                $script:SelfTestKeepCalls = 0
                function script:Get-BRAVOOperationStatusKeepReason {
                    param($Path, $NewStatus, $StartedAt)
                    $script:SelfTestKeepCalls++
                    $reason = & $script:SelfTestKeepOriginal -Path $Path -NewStatus $NewStatus -StartedAt $StartedAt
                    if ($script:SelfTestKeepCalls -eq 1) {
                        $script:OperationStatusWriteLockTimeoutMilliseconds = 100
                        Write-BRAVOOperationStatus -StateRoot $script:SelfTestKeepRoot -Operation Maintenance -ExitCode 60 -StartedAt (Get-Date)
                    }
                    return $reason
                }
            } $statusKeepOriginal $statusKeepRoot
            $statusKeepRace = Write-BRAVOOperationStatus -StateRoot $statusKeepRoot -Operation Maintenance -ExitCode 20 -StartedAt (Get-Date) -KeepStronger
            $statusKeepRaceFinal = [string](Get-BRAVOOperationStatus -Path $statusKeepPath).State.status
            if ([bool]$statusKeepRace.Written -or [string]$statusKeepRace.Reason -cne 'PreviousError' -or $statusKeepRaceFinal -cne 'ERROR') {
                $statusKeepProblems += "race: written=$($statusKeepRace.Written) final=$statusKeepRaceFinal"
            }
        } finally {
            & $statusKeepModule {
                param($Original)
                Set-Item -LiteralPath 'Function:script:Get-BRAVOOperationStatusKeepReason' -Value $Original
                Remove-Variable -Name SelfTestKeepOriginal, SelfTestKeepRoot, SelfTestKeepCalls -Scope Script -ErrorAction SilentlyContinue
            } $statusKeepOriginal
        }
        # Файл зайнятий іншим записом: слабший результат відступає, справжній пишеться.
        & $statusKeepModule { $script:OperationStatusWriteLockTimeoutMilliseconds = 200 }
        $statusKeepHeld = New-Object IO.FileStream("$statusKeepPath.lock", [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
        try {
            $statusKeepBusy = Write-BRAVOOperationStatus -StateRoot $statusKeepRoot -Operation Maintenance -ExitCode 20 -StartedAt (Get-Date) -KeepStronger
            if ([bool]$statusKeepBusy.Written -or [string]$statusKeepBusy.Reason -cne 'Busy') { $statusKeepProblems += 'busyWeak' }
            Write-BRAVOOperationStatus -StateRoot $statusKeepRoot -Operation Maintenance -ExitCode 60 -StartedAt (Get-Date)
            if ([string](Get-BRAVOOperationStatus -Path $statusKeepPath).State.status -cne 'ERROR') { $statusKeepProblems += 'busyReal' }
        } finally {
            $statusKeepHeld.Dispose()
            Remove-Item -LiteralPath "$statusKeepPath.lock" -Force -ErrorAction SilentlyContinue
        }
        Write-BRAVOOperationStatus -StateRoot $statusKeepRoot -Operation Maintenance -ExitCode 0 -StartedAt (Get-Date)
        $statusKeepLeftovers = @(Get-ChildItem -LiteralPath (Split-Path -Path $statusKeepPath -Parent) -Force | Where-Object { $_.Name -cne 'BRAVO_STATUS_Maintenance.json' })
        if ($statusKeepLeftovers.Count -ne 0) { $statusKeepProblems += "leftovers=$($statusKeepLeftovers.Name -join ',')" }
        Test-BRAVOCondition `
            -Condition ($statusKeepProblems.Count -eq 0) `
            -Name 'Status/WeakerResultKeepsErrorAndNewerRun' `
            -Failure "-KeepStronger (#598): $($statusKeepProblems -join '; ')"
    } finally {
        & $statusKeepModule { param($Value) $script:OperationStatusWriteLockTimeoutMilliseconds = $Value } $statusKeepTimeout
        Remove-Item -LiteralPath $statusKeepRoot -Recurse -Force -ErrorAction SilentlyContinue
    }

    # #598: helper Maintenance за зайнятого й за власного operation lock.
    $statusBusyRoot = Join-Path ([IO.Path]::GetTempPath()) ("BRAVO_STATUS_SELF_TEST_{0}" -f [guid]::NewGuid().ToString("N"))
    try {
        [void](New-Item -ItemType Directory -Path $statusBusyRoot -Force)
        $statusBusyScript = Join-Path $statusBusyRoot 'busy.ps1'
        $statusBusyLines = @(
            'param([string]$Kit, [string]$Base)',
            'Set-StrictMode -Version 2.0',
            'Import-Module -Name (Join-Path $Kit ''modules\BRAVO.ExitCodes\BRAVO.ExitCodes.psd1'') -ErrorAction Stop',
            'Import-Module -Name (Join-Path $Kit ''modules\BRAVO.Status\BRAVO.Status.psd1'') -ErrorAction Stop',
            'function Write-Log { param($Message, $Level) $script:Logged += [string]$Message }',
            '$operationLockSettings = @{ Path = (Join-Path $Base ''BRAVO_OPERATION.lock'') }',
            (Get-BRAVOStatusTestFunctionText -Path $statusMaintenancePath -Name @('Write-BRAVOMaintenanceEarlyExitStatus')),
            '$held = [IO.File]::Open($operationLockSettings.Path, ''OpenOrCreate'', ''ReadWrite'', ''Read'')',
            'foreach ($mode in ''foreign'', ''busyExit'', ''own'', ''busyAfterError'') {',
            '    $script:Logged = @()',
            '    $stateRoot = Join-Path $Base $mode',
            '    $script:maintenanceOperationLock = $(if ($mode -eq ''own'') { $held } else { $null })',
            '    $previous = $(if ($mode -eq ''busyAfterError'') { 60 } else { 0 })',
            '    Write-BRAVOOperationStatus -StateRoot $stateRoot -Operation Maintenance -ExitCode $previous -StartedAt (Get-Date).AddHours(-9) -FinishedAt (Get-Date).AddHours(-8)',
            '    Write-BRAVOMaintenanceEarlyExitStatus -ExitCode 20 -Reason ''SelfTest'' -OperationLockBusy:($mode -like ''busy*'')',
            '    $state = (Get-BRAVOOperationStatus -Path (Get-BRAVOOperationStatusPath -StateRoot $stateRoot -Operation Maintenance)).State',
            '    Write-Output (''{0}={1}/{2}/{3}'' -f $mode, $state.status, $state.exitCode, $script:Logged.Count)',
            '}',
            '$held.Dispose()'
        )
        [IO.File]::WriteAllLines($statusBusyScript, $statusBusyLines, (New-Object Text.UTF8Encoding($true)))
        $statusBusyOutput = (@(& powershell.exe -NoProfile -File $statusBusyScript -Kit $root -Base $statusBusyRoot 2>&1 | ForEach-Object { [string]$_ })) -join ';'
        Test-BRAVOCondition `
            -Condition ($statusBusyOutput -ceq 'foreign=OK/0/1;busyExit=WARNINGS/20/0;own=WARNINGS/20/0;busyAfterError=ERROR/60/1') `
            -Name 'Status/MaintenanceLockExitsRecordDeferredRun' `
            -Failure "зайнятий чи власний lock (#598): $statusBusyOutput"
    } finally {
        Remove-Item -LiteralPath $statusBusyRoot -Recurse -Force -ErrorAction SilentlyContinue
    }

    # Поведінка helper'ів: у дочірньому powershell.exe з реальним текстом
    # функцій. (1) валідний stateRoot -> status ERROR, exit code збережено;
    # (2) недоступний stateRoot (файл замість каталогу) -> exit code збережено;
    # (3) stateRoot не визначено -> нічого не пишеться, exit code збережено.
    $statusEarlyBehaviorRoot = Join-Path ([IO.Path]::GetTempPath()) ("BRAVO_STATUS_SELF_TEST_{0}" -f [guid]::NewGuid().ToString("N"))
    try {
        [void](New-Item -ItemType Directory -Path $statusEarlyBehaviorRoot -Force)
        $statusEarlyFileRoot = Join-Path $statusEarlyBehaviorRoot 'not-a-directory'
        [IO.File]::WriteAllText($statusEarlyFileRoot, 'x')
        $statusEarlyCases = @(
            @{
                Label = 'Maintenance'; Operation = 'Maintenance'; Code = 32
                Functions = Get-BRAVOStatusTestFunctionText -Path $statusMaintenancePath -Name @('Write-BRAVOMaintenanceEarlyExitStatus', 'Complete-BRAVOMaintenanceEarlyExit')
                Call = 'Complete-BRAVOMaintenanceEarlyExit -ExitCode 32 -Reason ''ToolIntegrityViolation'''
            }
            @{
                Label = 'Archive'; Operation = 'Archive'; Code = 30
                Functions = Get-BRAVOStatusTestScriptBlockAssignmentText -Path $statusArchivePath -VariableName 'writeArchiveEarlyExitStatus'
                Call = "& `$writeArchiveEarlyExitStatus 30 'ConfigurationLoad'`r`nExit 30"
            }
        )
        foreach ($statusEarlyCase in $statusEarlyCases) {
            $statusEarlyResults = @()
            foreach ($statusEarlyMode in 'valid', 'locked', 'nolockdir', 'unwritable', 'undefined') {
                $statusEarlyStateRoot = Join-Path $statusEarlyBehaviorRoot ("{0}-{1}" -f $statusEarlyCase.Label, $statusEarlyMode)
                $statusEarlyScriptPath = Join-Path $statusEarlyBehaviorRoot ("early-{0}-{1}.ps1" -f $statusEarlyCase.Label, $statusEarlyMode)
                # ARCH-001: спільний operation lock (файл; Open ReadWrite/FileShare.Read,
                # як в Enter-*OperationLock). 'locked' — його утримує цей (інший) процес.
                $statusEarlyLockDirectory = Join-Path $statusEarlyBehaviorRoot ("lock-{0}-{1}" -f $statusEarlyCase.Label, $statusEarlyMode)
                # 'nolockdir' — свіжа установка: каталогу lock немає, helper має створити його сам.
                if ($statusEarlyMode -eq 'nolockdir') {
                    $statusEarlyLockDirectory = Join-Path $statusEarlyLockDirectory 'Locks'
                } else {
                    [void](New-Item -ItemType Directory -Path $statusEarlyLockDirectory -Force)
                }
                $statusEarlyLockDirExistedBefore = [IO.Directory]::Exists($statusEarlyLockDirectory)
                $statusEarlyLockPath = Join-Path $statusEarlyLockDirectory 'BRAVO_OPERATION.lock'
                $statusEarlyStateLine = switch ($statusEarlyMode) {
                    'valid' { '$stateRoot = ''{0}''' -f $statusEarlyStateRoot }
                    'nolockdir' { '$stateRoot = ''{0}''' -f $statusEarlyStateRoot }
                    'locked' { '$stateRoot = ''{0}''' -f $statusEarlyStateRoot }
                    'unwritable' { '$stateRoot = ''{0}''' -f $statusEarlyFileRoot }
                    default { '' }
                }
                $statusEarlyLockLine = '$operationLockSettings = @{{ Path = ''{0}'' }}' -f $statusEarlyLockPath
                $statusEarlyHeldLock = $null
                $statusEarlyBytesBefore = $null
                if ($statusEarlyMode -eq 'locked') {
                    # Існуючий статус "працюючого" екземпляра + утримуваний ним lock.
                    Write-BRAVOOperationStatus -StateRoot $statusEarlyStateRoot -Operation $statusEarlyCase.Operation `
                        -ExitCode 0 -ExitCodeName 'Success' -StartedAt (Get-Date).AddMinutes(-1)
                    $statusEarlyBytesBefore = [IO.File]::ReadAllBytes((Get-BRAVOOperationStatusPath -StateRoot $statusEarlyStateRoot -Operation $statusEarlyCase.Operation))
                    $statusEarlyHeldLock = [System.IO.File]::Open($statusEarlyLockPath, [System.IO.FileMode]::OpenOrCreate, [System.IO.FileAccess]::ReadWrite, [System.IO.FileShare]::Read)
                }
                $statusEarlyScript = @(
                    'Set-StrictMode -Version 2.0',
                    ('Import-Module -Name ''{0}'' -ErrorAction Stop' -f (Join-Path $root 'modules\BRAVO.ExitCodes\BRAVO.ExitCodes.psd1')),
                    ('Import-Module -Name ''{0}'' -ErrorAction Stop' -f (Join-Path $root 'modules\BRAVO.Status\BRAVO.Status.psd1')),
                    $statusEarlyStateLine,
                    $statusEarlyLockLine,
                    $statusEarlyCase.Functions,
                    $statusEarlyCase.Call
                ) -join "`r`n"
                [IO.File]::WriteAllText($statusEarlyScriptPath, $statusEarlyScript, (New-Object Text.UTF8Encoding($true)))
                try {
                    [void](& powershell.exe -NoProfile -File $statusEarlyScriptPath 2>&1)
                    $statusEarlyExit = $LASTEXITCODE
                } finally {
                    if ($null -ne $statusEarlyHeldLock) { $statusEarlyHeldLock.Dispose() }
                }
                $statusEarlyUnchanged = $true
                if ($statusEarlyMode -eq 'locked') {
                    $statusEarlyBytesAfter = [IO.File]::ReadAllBytes((Get-BRAVOOperationStatusPath -StateRoot $statusEarlyStateRoot -Operation $statusEarlyCase.Operation))
                    $statusEarlyUnchanged = ([Convert]::ToBase64String($statusEarlyBytesBefore) -ceq [Convert]::ToBase64String($statusEarlyBytesAfter))
                }
                $statusEarlyFile = Get-BRAVOOperationStatusPath -StateRoot $statusEarlyStateRoot -Operation $statusEarlyCase.Operation
                $statusEarlyParsed = if ([IO.File]::Exists($statusEarlyFile)) { Get-BRAVOOperationStatus -Path $statusEarlyFile } else { $null }
                $statusEarlyResults += [pscustomobject]@{
                    Mode = $statusEarlyMode
                    Unchanged = $statusEarlyUnchanged
                    LockDirExistedBefore = $statusEarlyLockDirExistedBefore
                    LockDirExistsAfter = [IO.Directory]::Exists($statusEarlyLockDirectory)
                    Exit = $statusEarlyExit
                    Status = if ($null -ne $statusEarlyParsed -and -not $statusEarlyParsed.Corrupt) { [string]$statusEarlyParsed.State.status } else { '' }
                    Early = if ($null -ne $statusEarlyParsed -and -not $statusEarlyParsed.Corrupt) { ($null -ne $statusEarlyParsed.State.details.PSObject.Properties['earlyTermination']) } else { $false }
                    Schema = if ($null -ne $statusEarlyParsed -and -not $statusEarlyParsed.Corrupt) { [int]$statusEarlyParsed.State.schemaVersion } else { 0 }
                }
            }
            $statusEarlyValid = $statusEarlyResults | Where-Object { $_.Mode -eq 'valid' }
            $statusEarlyNoDir = $statusEarlyResults | Where-Object { $_.Mode -eq 'nolockdir' }
            Test-BRAVOCondition `
                -Condition (
                    @($statusEarlyResults | Where-Object { $_.Exit -ne $statusEarlyCase.Code }).Count -eq 0 -and
                    $statusEarlyValid.Status -ceq 'ERROR' -and $statusEarlyValid.Early -and $statusEarlyValid.Schema -eq 1 -and
                    # ARCH-001: lock утримує інший процес -> існуючий статус не змінено (байти до == після).
                    [bool]($statusEarlyResults | Where-Object { $_.Mode -eq 'locked' }).Unchanged -and
                    # Свіжа установка: каталогу lock не було заздалегідь -> helper створив його і записав статус.
                    -not [bool]$statusEarlyNoDir.LockDirExistedBefore -and [bool]$statusEarlyNoDir.LockDirExistsAfter -and
                    $statusEarlyNoDir.Status -ceq 'ERROR' -and $statusEarlyNoDir.Early -and $statusEarlyNoDir.Schema -eq 1
                ) `
                -Name "Status/EarlyExitHelperBehavior[$($statusEarlyCase.Label)]" `
                -Failure "$($statusEarlyCase.Label): helper раннього виходу має записати ERROR/schema 1 (valid) і зберегти exit code $($statusEarlyCase.Code) також при недоступному/невизначеному stateRoot; факт: $(($statusEarlyResults | ForEach-Object { '{0}:exit={1},status={2}' -f $_.Mode, $_.Exit, $_.Status }) -join '; ')"
        }
    } finally {
        Remove-Item -LiteralPath $statusEarlyBehaviorRoot -Recurse -Force -ErrorAction SilentlyContinue
    }

    # Помилка конфігурації (найраніший вихід) зберігає код 30: фінальний блок
    # викликав ще не визначену функцію, і обгортка модуля підміняла код на 90.
    # Прогін закінчується на читанні явно вказаного неіснуючого файла.
    $statusConfigFailRoot = Join-Path ([IO.Path]::GetTempPath()) ("BRAVO_STATUS_SELF_TEST_{0}" -f [guid]::NewGuid().ToString("N"))
    try {
        [void](New-Item -ItemType Directory -Path $statusConfigFailRoot -Force)
        $statusConfigFailScript = Join-Path $statusConfigFailRoot 'config-fail.ps1'
        [IO.File]::WriteAllLines($statusConfigFailScript, @(
                'param([string]$Kit, [string]$MissingConfig)',
                'Import-Module -Name (Join-Path $Kit ''modules\BRAVO.Maintenance\BRAVO.Maintenance.psd1'') -ErrorAction Stop',
                'exit (Invoke-BRAVOMaintenanceEntrypoint -Parameters @{ ConfigPath = $MissingConfig; ConfigPathWasExplicit = $true; NoPause = $true; RuntimeRoot = $Kit; EntryScriptPath = (Join-Path $Kit ''BRAVO_MAINTENANCE.ps1'') })'
            ), (New-Object Text.UTF8Encoding($true)))
        $statusConfigFailOutput = @(& powershell.exe -NoProfile -File $statusConfigFailScript -Kit $root `
                -MissingConfig (Join-Path $statusConfigFailRoot 'missing.config') 2>&1 | ForEach-Object { [string]$_ })
        $statusConfigFailExit = $LASTEXITCODE
        Test-BRAVOCondition `
            -Condition ($statusConfigFailExit -eq 30) `
            -Name 'Maintenance/ConfigurationFailureKeepsExitCode30' `
            -Failure "помилка конфігурації має завершити Maintenance кодом 30; факт: $statusConfigFailExit; $(@($statusConfigFailOutput | Select-Object -Last 6) -join ' / ')"
    } finally {
        Remove-Item -LiteralPath $statusConfigFailRoot -Recurse -Force -ErrorAction SilentlyContinue
    }

    # Maintenance FinalStatus: 0/10/>=30 без змін тексту; 20 -> попередження.
    $statusFinalFunctionText = Get-BRAVOStatusTestFunctionText -Path $statusMaintenancePath -Name @('Get-BRAVOMaintenanceFinalStatus')
    $statusFinalTexts = (@(0, 10, 20, 40) | ForEach-Object {
            $statusFinalCode = $_
            $statusFinalResult = & ([scriptblock]::Create($statusFinalFunctionText + "`r`nGet-BRAVOMaintenanceFinalStatus -ExitCode $statusFinalCode"))
            '{0}={1}' -f $statusFinalCode, $statusFinalResult.Text
        }) -join ';'
    Test-BRAVOCondition `
        -Condition ($statusFinalTexts -ceq '0=УСПІШНО;10=УСПІШНО З ПОПЕРЕДЖЕННЯМИ;20=ПОПЕРЕДЖЕННЯ;40=ПОМИЛКА') `
        -Name 'Status/MaintenanceFinalStatusLockBusyIsWarning' `
        -Failure "Get-BRAVOMaintenanceFinalStatus: 0/10/>=30 без змін, 20 (SkippedLockBusy) -> попередження, не ПОМИЛКА; факт: $statusFinalTexts"
