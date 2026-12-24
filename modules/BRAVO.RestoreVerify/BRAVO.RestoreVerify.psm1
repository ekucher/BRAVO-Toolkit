# BRAVO.RestoreVerify — state-API і health-оцінка планової перевірки
# відновлюваності (restore drill, ROADMAP P1.1).
#
# ВАЖЛИВЕ РОЗМЕЖУВАННЯ: цей модуль володіє BRAVO_RESTORE_VERIFY_STATE.json
# (вік останньої УСПІШНОЇ верифікації відновлюваності drill-ом
# BRAVO_RESTORE_TEST.ps1). Це ІНША машина станів, ніж
# BRAVO_RESTORE_STATE.json у BRAVO.Maintenance (тижнева планова
# реставрація моделі bravocmd; поля ScheduledOccurrence/Status/
# ForcedRestoreCoversSlot/LastSuccessfulRestoreAt) — не об'єднувати їх:
# успішна реставрація моделі не доводить відновлюваність backup-архівів,
# і навпаки.
#
# Два споживачі state: BRAVO_RESTORE_TEST.ps1 пише після кожного прогону,
# BRAVO_HEALTH (крок «Відновлюваність») читає і оцінює вік. Політика
# «LastVerifiedAt оновлюється ЛИШЕ прогоном, що перевірив усе, що є в
# generation» реалізована тут в одному місці
# (Test-BRAVORestoreDrillVerificationSucceeded): WARN означає «частину
# компонентів не перевірено», і такий прогін не має скидати вік
# останньої ДОВЕДЕНОЇ верифікації. Єдиний виняток — WARN про компонент,
# якого в generation законно немає через порожнє джерело (EmptySource,
# #301): перевіряти там нічого, тож вік верифікації оновлюється, а
# попередження лишається видимим (код 10, сповіщення).

Set-StrictMode -Version 2.0

# Канонічний поріг вільного місця (Get-BRAVODiskSpaceEffectiveFloorGB): модуль
# має власний session state, тому імпорт у викликача тут не гарантований.
$diskSpaceManifest = Join-Path (Split-Path $PSScriptRoot -Parent) 'BRAVO.DiskSpace\BRAVO.DiskSpace.psd1'
Import-Module -Name $diskSpaceManifest -ErrorAction Stop

# Get-BRAVOGenerationComponentPresence (склад generation за manifest) — з тієї
# самої причини імпортується тут, а не очікується від викликача.
$archiveHelpersManifest = Join-Path (Split-Path $PSScriptRoot -Parent) 'BRAVO.ArchiveHelpers\BRAVO.ArchiveHelpers.psd1'
Import-Module -Name $archiveHelpersManifest -ErrorAction Stop

$script:RestoreVerifyStateSchemaVersion = 1

function Get-BRAVORestoreVerifyStatePath {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$StateRoot
    )

    return Join-Path $StateRoot 'BRAVO_RESTORE_VERIFY_STATE.json'
}

function Get-BRAVORestoreVerifyState {
    # Контракт результату той самий, що в Read-BRAVOBazaComponentState:
    # {Exists; Corrupt; State; Reason}. Відсутній файл — легальний стан
    # (сервер щойно оновлено, перший scheduled-прогін ще не відбувся),
    # пошкоджений — окремий прапорець для fail-closed рішень споживача.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Path
    )

    if (-not [IO.File]::Exists($Path)) {
        return [pscustomobject]@{ Exists = $false; Corrupt = $false; State = $null; Reason = $null }
    }
    try {
        $parsed = [IO.File]::ReadAllText($Path, [Text.Encoding]::UTF8) | ConvertFrom-Json
        if ($null -eq $parsed.PSObject.Properties['SchemaVersion'] -or
            [int]$parsed.SchemaVersion -ne $script:RestoreVerifyStateSchemaVersion) {
            return [pscustomobject]@{
                Exists = $true
                Corrupt = $true
                State = $null
                Reason = "непідтримувана SchemaVersion state-файла (очікується $($script:RestoreVerifyStateSchemaVersion))"
            }
        }
        $state = [pscustomobject]@{
            SchemaVersion = [int]$parsed.SchemaVersion
            LastRunAt = [string]$parsed.LastRunAt
            LastStatus = [string]$parsed.LastStatus
            LastExitCode = [int]$parsed.LastExitCode
            GenerationId = [string]$parsed.GenerationId
            LastVerifiedAt = [string]$parsed.LastVerifiedAt
            UpdatedAt = [string]$parsed.UpdatedAt
        }
        return [pscustomobject]@{ Exists = $true; Corrupt = $false; State = $state; Reason = $null }
    } catch {
        return [pscustomobject]@{ Exists = $true; Corrupt = $true; State = $null; Reason = $_.Exception.Message }
    }
}

function Save-BRAVORestoreVerifyState {
    # Atomic write: temp -> [IO.File]::Replace/Move (канонічний прийом
    # Save-BRAVOBazaState / Save-BRAVOVSSOwnershipState) — crash посеред
    # запису не лишає частковий файл поверх валідного попереднього.
    #
    # LastVerifiedAt: оновлюється значенням RunAt ЛИШЕ коли
    # -VerificationSucceeded (Test-BRAVORestoreDrillVerificationSucceeded); інакше
    # переноситься з попереднього стану — слабший результат не скидає вік
    # останньої доведеної верифікації (та сама філософія, що заборона
    # перезапису термінального стану слабшим).
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][datetime]$RunAt,
        [Parameter(Mandatory = $true)][ValidateSet('PASS', 'WARN', 'FAIL')][string]$Status,
        [Parameter(Mandatory = $true)][int]$ExitCode,
        [AllowNull()][AllowEmptyString()][string]$GenerationId,
        [Parameter(Mandatory = $true)][bool]$VerificationSucceeded
    )

    $previousVerifiedAt = $null
    $previous = Get-BRAVORestoreVerifyState -Path $Path
    if ($previous.Exists -and -not $previous.Corrupt -and
        -not [string]::IsNullOrWhiteSpace([string]$previous.State.LastVerifiedAt)) {
        $previousVerifiedAt = [string]$previous.State.LastVerifiedAt
    }
    $lastVerifiedAt = if ($VerificationSucceeded) { $RunAt.ToString('o') } else { $previousVerifiedAt }

    $stateDirectory = Split-Path -Path $Path -Parent
    if (-not [IO.Directory]::Exists($stateDirectory)) {
        [void][IO.Directory]::CreateDirectory($stateDirectory)
    }
    $serializable = [ordered]@{
        SchemaVersion = $script:RestoreVerifyStateSchemaVersion
        LastRunAt = $RunAt.ToString('o')
        LastStatus = $Status
        LastExitCode = $ExitCode
        GenerationId = [string]$GenerationId
        LastVerifiedAt = $lastVerifiedAt
        UpdatedAt = (Get-Date).ToString('o')
    }
    $temporaryPath = Join-Path $stateDirectory ('.BRAVO_RESTORE_VERIFY_STATE_{0}.tmp' -f [guid]::NewGuid().ToString('N'))
    $backupPath = Join-Path $stateDirectory ('.BRAVO_RESTORE_VERIFY_STATE_{0}.bak' -f [guid]::NewGuid().ToString('N'))
    $replaced = $false
    try {
        $json = $serializable | ConvertTo-Json -Depth 3 -Compress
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

function Test-BRAVORestoreDrillFreeSpace {
    # Перевірка місця ПЕРЕД розпакуванням компонента restore drill: після
    # розпакування на томі drill мусить лишатися не менше канонічного порога.
    # Listing — результат Get-BRAVOSevenZipArchiveEntries (BRAVO.Compatibility).
    # Fail-closed: невідомий розмір, поріг чи вільне місце = не розпаковувати.
    # -Drives — лише для self-test (той самий контракт, що в BRAVO.DiskSpace).
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][object]$Listing,
        [Parameter(Mandatory = $true)][string]$DrillRoot,
        [AllowNull()]$MinimumFreeSpaceGB,
        [object[]]$Drives
    )

    $action = 'Звільніть місце на цьому диску і повторіть BRAVO_RESTORE_TEST.ps1; відновлюваність цього компонента не підтверджена.'
    $volume = [IO.Path]::GetPathRoot([IO.Path]::GetFullPath($DrillRoot))
    $unknown = { param($Reason) [pscustomobject]@{ Sufficient = $false; Detail = "розпакування пропущено (диск $volume): $Reason" } }

    if (-not [bool]$Listing.Success) {
        return (& $unknown "не вдалося визначити розпакований розмір архіву ($([string]$Listing.Error)). Перевірте архів і повторіть BRAVO_RESTORE_TEST.ps1.")
    }
    $minimumGB = [double]0
    if ($null -eq $MinimumFreeSpaceGB -or
        -not [double]::TryParse([string]$MinimumFreeSpaceGB, [ref]$minimumGB) -or
        [double]::IsNaN($minimumGB) -or [double]::IsInfinity($minimumGB) -or $minimumGB -lt 0) {
        return (& $unknown "некоректний maintenanceSettings.Limits.MinimumFreeSpaceGB ('$MinimumFreeSpaceGB'). Виправте BRAVO.local.config.")
    }

    try {
        if ($PSBoundParameters.ContainsKey('Drives')) {
            $driveInfo = @($Drives | Where-Object { ([string]$_.Drive).TrimEnd('\') -eq $volume.TrimEnd('\') })[0]
        } else {
            $driveInfo = New-Object System.IO.DriveInfo($volume)
        }
        $availableBytes = [long]$driveInfo.AvailableFreeSpace
        $totalGB = [double]$driveInfo.TotalSize / 1GB
    } catch {
        return (& $unknown "не вдалося визначити вільне місце ($($_.Exception.Message)). Перевірте диск і повторіть BRAVO_RESTORE_TEST.ps1.")
    }

    $requiredBytes = [long]0
    foreach ($entry in @($Listing.Entries)) {
        if (-not [bool]$entry.IsDirectory) { $requiredBytes += [long]$entry.Size }
    }
    $floorGB = Get-BRAVODiskSpaceEffectiveFloorGB -MinimumGB $minimumGB -TotalGB $totalGB
    if (($availableBytes - $requiredBytes) -ge [long]($floorGB * 1GB)) {
        return [pscustomobject]@{ Sufficient = $true; Detail = $null }
    }
    return [pscustomobject]@{
        Sufficient = $false
        Detail = ("розпакування пропущено: на диску {0} бракує місця — для розпакування треба {1:N2} GB і ще {2:N2} GB резерву, вільно {3:N2} GB. {4}" -f
            $volume, ($requiredBytes / 1GB), $floorGB, ($availableBytes / 1GB), $action)
    }
}

function Test-BRAVORestoreDrillReparseOnPath {
    # Junction чи точка монтування на шляху або в предку означає, що літера
    # диска не показує фактичний том. Fail-closed: помилка читання = $true.
    # Та сама політика, що Test-BRAVODataRestorePathHasReparseAncestor у
    # BRAVO.DataRestore (runtime-скрипт, не модуль).
    param([Parameter(Mandatory = $true)][string]$Path)

    try {
        $current = New-Object System.IO.DirectoryInfo([IO.Path]::GetFullPath($Path))
        while ($null -ne $current) {
            if ((Test-Path -LiteralPath $current.FullName -ErrorAction Stop) -and
                ((Get-Item -LiteralPath $current.FullName -Force -ErrorAction Stop).Attributes -band [IO.FileAttributes]::ReparsePoint)) {
                return $true
            }
            $current = $current.Parent
        }
        return $false
    } catch {
        return $true
    }
}

function Select-BRAVORestoreDrillRoot {
    # Каталог для розпакування компонента: системний, а коли там не вміщується —
    # <BackupRoot>\RESTORE_DRILL, лише на локальному фіксованому диску й за тим
    # самим правилом порога. Retention, Health і пошук generation читають тільки
    # каталоги компонентів, MANIFESTS і файли в корені BackupRoot, тому цей
    # підкаталог копією не вважається. Root = $null — не вміщується ніде.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][object]$Listing,
        [Parameter(Mandatory = $true)][string]$SystemDrillRoot,
        [AllowNull()][AllowEmptyString()][string]$BackupRoot,
        [AllowNull()]$MinimumFreeSpaceGB,
        [object[]]$Drives
    )

    $check = @{ Listing = $Listing; MinimumFreeSpaceGB = $MinimumFreeSpaceGB }
    if ($PSBoundParameters.ContainsKey('Drives')) { $check.Drives = $Drives }
    $system = if (Test-BRAVORestoreDrillReparseOnPath -Path $SystemDrillRoot) {
        [pscustomobject]@{ Sufficient = $false; Detail = "розпакування пропущено: місце в $SystemDrillRoot не підтверджено — на шляху є посилання (junction чи точка монтування) або його не вдалося перевірити." }
    } else {
        Test-BRAVORestoreDrillFreeSpace -DrillRoot $SystemDrillRoot @check
    }
    if ($system.Sufficient) {
        return [pscustomobject]@{ Root = $SystemDrillRoot; Fallback = $false; Detail = $null }
    }
    $none = { param($Detail) [pscustomobject]@{ Root = $null; Fallback = $false; Detail = $Detail } }
    if (-not [bool]$Listing.Success) { return (& $none $system.Detail) }

    $rejected = $null
    $backupDrillRoot = $null
    try {
        if ([string]::IsNullOrWhiteSpace($BackupRoot)) {
            $rejected = 'BackupRoot не визначено'
        } elseif ($BackupRoot.StartsWith('\\')) {
            $rejected = "BackupRoot мережевий ($BackupRoot)"
        } else {
            $backupDrillRoot = [IO.Path]::Combine($BackupRoot, 'RESTORE_DRILL')
            $volume = [IO.Path]::GetPathRoot([IO.Path]::GetFullPath($backupDrillRoot))
            $driveType = if ($PSBoundParameters.ContainsKey('Drives')) {
                [string]@($Drives | Where-Object { ([string]$_.Drive).TrimEnd('\') -eq $volume.TrimEnd('\') })[0].DriveType
            } else {
                [string](New-Object System.IO.DriveInfo($volume)).DriveType
            }
            if ($driveType -ne 'Fixed') {
                $rejected = "том $volume з BackupRoot не є локальним фіксованим диском ($driveType)"
            } elseif (Test-BRAVORestoreDrillReparseOnPath -Path $backupDrillRoot) {
                $rejected = "на шляху $backupDrillRoot є посилання (junction чи точка монтування) або його не вдалося перевірити"
            }
        }
    } catch {
        $rejected = "BackupRoot не перевірено: $($_.Exception.Message)"
    }
    if ($rejected) { return (& $none "$($system.Detail) Резервний каталог drill не використано: $rejected.") }

    $fallback = Test-BRAVORestoreDrillFreeSpace -DrillRoot $backupDrillRoot @check
    if ($fallback.Sufficient) {
        return [pscustomobject]@{ Root = $backupDrillRoot; Fallback = $true; Detail = $null }
    }
    return (& $none "$($system.Detail) Резервний каталог $($backupDrillRoot): $($fallback.Detail)")
}

function Resolve-BRAVORestoreDrillComponentPlan {
    # Що restore drill робить із кожним увімкненим компонентом для САМЕ ЦІЄЇ
    # generation. У 5.3 generation буває COMPLETE без увімкненого компонента
    # (#282 NotInstalled, #301 EmptySource); причину фіксує manifest у
    # componentScope (Get-BRAVOGenerationComponentPresence, BRAVO.ArchiveHelpers).
    #
    #   компонент є в generation                  -> Verify (звичайна перевірка)
    #   немає, componentScope = NotInstalled       -> Skip   (SKIPPED, не помилка)
    #   немає, componentScope = EmptySource        -> Warn   (дані могли зникнути)
    #   немає без такої причини / без componentScope -> Fail (як до 5.3)
    #   явний -Component X, якого немає            -> Fail   (керована відмова)
    #   не лишилось жодного компонента для перевірки -> Fail (не успіх)
    #
    # Сумнів ніколи не стає успіхом: Skip/Warn можливі лише за точної
    # причини в manifest САМЕ цієї generation.
    [CmdletBinding()]
    param(
        [AllowNull()][object]$Manifest,
        [string[]]$ComponentTypes = @(),
        [bool]$ExplicitComponent
    )

    $generationId = ''
    if ($null -ne $Manifest -and $null -ne $Manifest.PSObject.Properties['generationId']) {
        $generationId = [string]$Manifest.generationId
    }
    $plan = @()
    foreach ($componentType in @($ComponentTypes | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })) {
        $presence = Get-BRAVOGenerationComponentPresence -Manifest $Manifest -Component $componentType
        $action = 'Fail'
        $detail = "generation не містить component $componentType"
        if ($presence.Present) {
            $action = 'Verify'
            $detail = $null
        } elseif ($null -ne $presence.AbsenceReason) {
            $reasonText = if ($presence.AbsenceReason -ceq 'NotInstalled') {
                "на момент цієї копії компонент не був встановлений на сервері (componentScope: NotInstalled)"
            } else {
                "на момент цієї копії каталог джерела був порожній (componentScope: EmptySource)"
            }
            if ($ExplicitComponent) {
                $detail = "компонент $componentType запитано явно (-Component), але generation $generationId його не містить: $reasonText. " +
                    "Оберіть старішу generation, де він є (-GenerationId), або запустіть перевірку без -Component"
            } elseif ($presence.AbsenceReason -ceq 'NotInstalled') {
                $action = 'Skip'
                $detail = "не перевіряється: $reasonText"
            } else {
                $action = 'Warn'
                $detail = "архіву в generation $generationId немає: $reasonText. Якщо дані мали бути — вони могли зникнути: " +
                    "перевірте каталог джерела; старіші копії компонента — BRAVO_DATA_RESTORE.ps1 -ListGenerations"
            }
        } elseif (-not [string]::IsNullOrWhiteSpace([string]$presence.ScopeValue)) {
            $detail += " (componentScope: $($presence.ScopeValue) — це не підтверджена причина відсутності)"
        } else {
            $detail += ' (manifest не пояснює його відсутність)'
        }
        $plan += [pscustomobject]@{
            Component = [string]$componentType
            Action = $action
            ScopeReason = $(if ($action -in @('Skip', 'Warn')) { [string]$presence.AbsenceReason } else { $null })
            Detail = $detail
        }
    }
    if ($plan.Count -gt 0 -and
        @($plan | Where-Object { $_.Action -eq 'Verify' -or $_.Action -eq 'Fail' }).Count -eq 0) {
        $plan += [pscustomobject]@{
            Component = 'Generation'
            Action = 'Fail'
            ScopeReason = $null
            Detail = "у generation $generationId не лишилось жодного компонента для перевірки — відновлюваність не підтверджена"
        }
    }
    return @($plan)
}

function Test-BRAVORestoreDrillVerificationSucceeded {
    # Чи оновлює прогін drill LastVerifiedAt: жодного FAIL, щонайменше один
    # PASS і жодного WARN, крім WARN про законно відсутній через порожнє
    # джерело компонент (ScopeReason = EmptySource). Без цього винятку
    # сервер із порожнім каталогом компонента ніколи не оновив би вік
    # верифікації, і Health тримав би «застарілу перевірку» вічно, хоча все,
    # що є в generation, перевірено. SKIPPED на результат не впливає.
    [CmdletBinding()]
    param(
        [AllowNull()][object[]]$Results
    )

    $passCount = 0
    foreach ($result in @($Results | Where-Object { $null -ne $_ })) {
        $status = [string]$result.Status
        if ($status -ceq 'PASS') { $passCount++; continue }
        if ($status -ceq 'SKIPPED') { continue }
        if ($status -ceq 'WARN') {
            $scopeReasonProperty = $result.PSObject.Properties['ScopeReason']
            if ($null -ne $scopeReasonProperty -and [string]$scopeReasonProperty.Value -ceq 'EmptySource') { continue }
        }
        return $false
    }
    return ($passCount -gt 0)
}

function Get-BRAVORestoreVerifyHealthIssue {
    # Чиста функція оцінки для Health-кроку «Відновлюваність»: приймає вже
    # прочитаний StateResult (Get-BRAVORestoreVerifyState) — тестується без
    # файлової системи. Повертає {Issue; Warning; Detail}:
    #   Issue   — текст проблеми (крок стає ERROR) або $null;
    #   Warning — м'яке нагадування (лог, БЕЗ issue) або $null;
    #   Detail  — інформативний рядок про вік останньої верифікації.
    #
    # Відсутній state — Warning, НЕ Issue: кожен сервер після оновлення
    # комплекту чекає першого суботнього прогону; тримати його в ERROR
    # увесь цей час означало б привчити оператора ігнорувати крок.
    # Пошкоджений state або прострочений вік — Issue (fail-closed:
    # недоведена відновлюваність = проблема, яку треба побачити).
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][object]$StateResult,
        [Parameter(Mandatory = $true)][int]$MaxVerificationAgeHours,
        [datetime]$Now = (Get-Date)
    )

    $result = [pscustomobject]@{ Issue = $null; Warning = $null; Detail = $null }

    if (-not [bool]$StateResult.Exists) {
        $result.Warning = "стан перевірки відновлюваності ще не створено — дочекайтеся першого запуску задачі BRAVO_RESTORE_VERIFY або запустіть BRAVO_RESTORE_TEST.ps1 вручну; якщо задача не зареєстрована, перезапустіть BRAVO_TASKS_INSTALL.ps1"
        return $result
    }
    if ([bool]$StateResult.Corrupt) {
        $result.Issue = "state-файл перевірки відновлюваності пошкоджено ($([string]$StateResult.Reason)) — запустіть BRAVO_RESTORE_TEST.ps1 вручну, успішний прогін перезапише стан"
        return $result
    }

    $state = $StateResult.State
    if ([string]$state.LastStatus -eq 'FAIL') {
        $result.Issue = "останній restore drill завершився з FAIL (запуск $([string]$state.LastRunAt), GenerationId $([string]$state.GenerationId)) — резервні копії можуть бути невідновлюваними, перевірте журнал BRAVO_RESTORE_TEST"
        return $result
    }

    if ([string]::IsNullOrWhiteSpace([string]$state.LastVerifiedAt)) {
        $result.Issue = "жодного повністю успішного restore drill ще не зафіксовано (останній прогін: $([string]$state.LastStatus) $([string]$state.LastRunAt)) — відновлюваність резервних копій не доведена"
        return $result
    }

    $verifiedAt = $null
    try {
        $verifiedAt = [datetime]::Parse(
            [string]$state.LastVerifiedAt,
            [Globalization.CultureInfo]::InvariantCulture,
            [Globalization.DateTimeStyles]::RoundtripKind)
    } catch {
        $result.Issue = "не вдалося розпарсити LastVerifiedAt ('$([string]$state.LastVerifiedAt)') у state-файлі перевірки відновлюваності"
        return $result
    }

    $ageHours = ($Now - $verifiedAt).TotalHours
    $ageHoursRounded = [math]::Round($ageHours, 1)
    if ($ageHours -gt $MaxVerificationAgeHours) {
        $result.Issue = "остання успішна перевірка відновлюваності застаріла: $ageHoursRounded год тому (поріг $MaxVerificationAgeHours год; GenerationId $([string]$state.GenerationId)) — перевірте задачу BRAVO_RESTORE_VERIFY"
        return $result
    }

    $result.Detail = "остання успішна верифікація: $ageHoursRounded год тому (GenerationId $([string]$state.GenerationId))"
    return $result
}
