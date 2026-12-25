# Вибір цільової версії для deploy\Update-BRAVOServer.ps1.
#
# Порівняння версій (-dev.N / -rc.N) і правило відкату (код 35,
# BRAVO_ALLOW_DOWNGRADE=1) належать BRAVO_RUNTIME_GUARD.ps1. Тут лише виклик
# цих функцій: guard береться з комплекту, з якого запущено скрипт, а якщо
# скопійовано тільки deploy\ - зі встановленого комплекту. Guard має власний
# param(), тому dot-source іде в дочірній області.
#
# Тут же читання ефективної конфігурації встановленого комплекту перед оновленням;
# Get-BRAVODeployPrivateDirectoryBase і New-BRAVODeployPrivateDirectory беруться
# з BRAVO.Deploy.Staging.ps1.

Set-StrictMode -Version 2.0

function Test-BRAVODeployGuardDeclares {
    # Функції мусить оголосити саме цей файл: однойменні з батьківської області
    # не роблять старий guard придатним.
    param([Parameter(Mandatory = $true)][string]$Path)
    $full = (Resolve-Path -LiteralPath $Path).ProviderPath
    foreach ($name in @('ConvertTo-BRAVOComparableVersion', 'Compare-BRAVOComparableVersion', 'Test-BRAVOVersionDowngrade')) {
        $command = Get-Command -Name $name -CommandType Function -ErrorAction SilentlyContinue
        if ($null -eq $command -or $command.ScriptBlock.File -ne $full) { return $false }
    }
    return $true
}

function Get-BRAVODeployVersionOrderDecision {
    # Allowed=$false зупиняє оновлення до будь-яких змін. Ціль порівнюється і з
    # встановленою версією, і з найвищою, яку вже запускали на сервері: той
    # самий критерій, за яким новий комплект завершився б кодом 35.
    param(
        [Parameter(Mandatory = $true)][string[]]$GuardPaths,
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$InstalledVersion,
        [Parameter(Mandatory = $true)][string]$TargetVersion,
        [Parameter(Mandatory = $true)][string]$RuntimeRoot,
        [Parameter(Mandatory = $true)][string]$StatePath,
        [AllowNull()][AllowEmptyString()][string]$AllowDowngrade
    )

    $decide = {
        param([bool]$Allowed, [string]$Severity, [string]$Message)
        [pscustomobject]@{ Allowed = $Allowed; Severity = $Severity; Message = $Message }
    }

    foreach ($guardPath in $GuardPaths) {
        if (-not (Test-Path -LiteralPath $guardPath -PathType Leaf)) { continue }
        $result = & {
            param($Path)
            # param() guard-а затінив би однойменний $RuntimeRoot.
            $kitRoot = $RuntimeRoot
            . $Path
            if (-not (Test-BRAVODeployGuardDeclares -Path $Path)) { return }

            $target = ConvertTo-BRAVOComparableVersion -Text $TargetVersion
            if ($null -eq $target) {
                return (& $decide $false 'Error' ('-Tag задає "' + $TargetVersion + '", а це не версія X.Y.Z[-dev.N|-rc.N].'))
            }
            $installed = ConvertTo-BRAVOComparableVersion -Text $InstalledVersion
            if ($null -eq $installed) {
                return (& $decide $false 'Error' ('встановлену версію "' + $InstalledVersion + '" (VERSION.json) не розпізнано: порядок версій перевірити не можна.'))
            }

            $newer = $null
            if ((Compare-BRAVOComparableVersion -Left $target -Right $installed) -lt 0) {
                $newer = 'встановлена ' + $installed.Text
            }
            # -AllowDowngrade '' навмисно: потрібна сама відповідь "це відкат чи ні".
            $state = Test-BRAVOVersionDowngrade -RuntimeRoot $kitRoot -StatePath $StatePath `
                -VersionContent (@{ packageVersion = $TargetVersion } | ConvertTo-Json) -Mode Enforce -AllowDowngrade '' -NoWrite
            if (-not $state.IsValid) {
                if ($null -eq $state.RecordedVersion) { return (& $decide $false 'Error' ([string]$state.Message)) }
                if ($null -eq $newer) { $newer = 'на цьому сервері вже запускали ' + $state.RecordedVersion }
            }

            if ($null -eq $newer) {
                return (& $decide $true 'Ok' ('порядок версій: ' + $installed.Text + ' -> ' + $target.Text))
            }
            if ($AllowDowngrade -eq '1') {
                return (& $decide $true 'Warning' ('ВІДКАТ ВЕРСІЇ за BRAVO_ALLOW_DOWNGRADE=1: цільова ' + $target.Text + ', а ' + $newer + '.'))
            }
            return (& $decide $false 'Error' ('цільова версія ' + $target.Text + ' нижча: ' + $newer +
                '. Нічого не змінено. Новий комплект завершувався б кодом 35; свідомий відкат - BRAVO_ALLOW_DOWNGRADE=1 ' +
                '(порядок дій: docs\BRAVO_526_TO_530_UPGRADE_NOTES.md, "Відкат").'))
        } $guardPath
        if ($null -ne $result) { return $result }
    }

    return (& $decide $false 'Error' ('не знайдено BRAVO_RUNTIME_GUARD.ps1 з порівнянням версій (' + ($GuardPaths -join '; ') +
        '). Нічого не змінено. Запустіть скрипт із повністю розпакованого комплекту цільової версії.'))
}

function Get-BRAVODeployNewerRecordedVersion {
    # Записана на сервері версія, вища за $Version, або $null. Лише читає.
    # Дозвіл на відкат враховується тільки системний: іншого завдання SYSTEM не бачать.
    param(
        [Parameter(Mandatory = $true)][string[]]$GuardPaths,
        [Parameter(Mandatory = $true)][string]$Version,
        [Parameter(Mandatory = $true)][string]$RuntimeRoot,
        [Parameter(Mandatory = $true)][string]$StatePath,
        [AllowNull()][AllowEmptyString()][string]$MachineAllowDowngrade
    )
    if ($MachineAllowDowngrade -eq '1') { return $null }
    foreach ($guardPath in $GuardPaths) {
        if (-not (Test-Path -LiteralPath $guardPath -PathType Leaf)) { continue }
        $state = & {
            param($Path)
            $kitRoot = $RuntimeRoot
            . $Path
            if (-not (Test-BRAVODeployGuardDeclares -Path $Path)) { return }
            Test-BRAVOVersionDowngrade -RuntimeRoot $kitRoot -StatePath $StatePath `
                -VersionContent (@{ packageVersion = $Version } | ConvertTo-Json) -Mode Enforce -AllowDowngrade '' -NoWrite
        } $guardPath
        if ($null -eq $state) { continue }
        if ($state.IsValid) { return $null }
        return [string]$state.RecordedVersion
    }
    throw ('не знайдено BRAVO_RUNTIME_GUARD.ps1 з порівнянням версій (' + ($GuardPaths -join '; ') + ')')
}

function Invoke-BRAVODeployKitScript {
    # Скрипт комплекту в окремому процесі: у процесі оновлювача лишалися б модулі
    # попередньо запущеної версії. Вивід видимий, повертається лише код.
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [string[]]$Arguments = @()
    )
    $powerShellPath = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    & $powerShellPath -NoLogo -NoProfile -File $Path @Arguments | Out-Host
    return $LASTEXITCODE
}

function Invoke-BRAVODeployInstalledKitConfigurationProbe {
    # Ефективна конфігурація встановленого комплекту - та сама, з якою працюють
    # його завдання. Комплект, що сам не виконує BRAVO.config (5.3), читається як
    # його entrypoint-и: без -ConfigPath і з -DisallowLegacyPrimaryAutoDetect, тож
    # файл, залишений після оновлення з 5.2.x, на результат не впливає. Старіший
    # комплект (5.2.x) читається з явним BRAVO.config.
    #
    # Читання йде в дочірньому powershell.exe: Import-BravoConfiguration змінює
    # глобальний стан процесу (зокрема $global:ScriptVersion зі старої
    # VERSION.json), а далі в цьому ж процесі запускаються гейти нового комплекту.
    # Службовий файл перевірки пишеться в $WorkDirectory; каталог створює й
    # прибирає викликач.
    param(
        [Parameter(Mandatory = $true)][string]$RuntimeRoot,
        [Parameter(Mandatory = $true)][bool]$IgnoresLegacyConfig,
        [Parameter(Mandatory = $true)][string]$WorkDirectory
    )
    $probe = @'
param([string]$RuntimeRoot, [string]$ConfigPath)
$ErrorActionPreference = 'Stop'
. (Join-Path $RuntimeRoot 'BRAVO_CONFIG_LOADER.ps1')
if ([string]::IsNullOrWhiteSpace($ConfigPath)) {
    Import-BravoConfiguration -ConfigRoot $RuntimeRoot -RuntimeRoot $RuntimeRoot -DisallowLegacyPrimaryAutoDetect
} else {
    Import-BravoConfiguration -ConfigRoot $RuntimeRoot -ConfigPath $ConfigPath -RuntimeRoot $RuntimeRoot
}
[pscustomobject]@{
    Floor    = [double]$global:maintenanceSettings.Limits.MinimumFreeSpaceGB
    Excluded = @($global:maintenanceSettings.Limits.ExcludedDrives)
    LimsRoot = [string]$global:effectiveLimsRoot
    DataRoot = [string]$global:backupRootPath
    TaskPath = [string]$global:schedulerSettings.TaskPath
    LockPath = [string]$global:operationLockSettings.Path
    BackupTaskName = [string]$global:schedulerSettings.Backup.TaskName
    TaskNames = @($global:schedulerSettings.Values | Where-Object { $_ -is [System.Collections.IDictionary] -and $_.Contains('TaskName') } |
        ForEach-Object { [string]$_['TaskName'] })
} | ConvertTo-Json -Compress
'@
    $probePath = Join-Path $WorkDirectory 'BRAVO_UPDATE_PROBE.ps1'
    [System.IO.File]::WriteAllText($probePath, $probe, (New-Object System.Text.UTF8Encoding($true)))
    $probeArguments = @('-RuntimeRoot', $RuntimeRoot)
    if (-not $IgnoresLegacyConfig) { $probeArguments += @('-ConfigPath', (Join-Path $RuntimeRoot 'BRAVO.config')) }
    $powerShellPath = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $probeOutput = & $powerShellPath -NoProfile -NonInteractive -File $probePath @probeArguments
    if ($LASTEXITCODE -ne 0) {
        throw ('Не вдалося прочитати ефективну конфігурацію (' + $LASTEXITCODE + '): ' + ($probeOutput -join ' '))
    }
    return (($probeOutput | Where-Object { $_ -match '^\s*\{' } | Select-Object -Last 1) | ConvertFrom-Json)
}

function Get-BRAVODeployInstalledKitConfiguration {
    # Службовий файл перевірки створюється в приватному каталозі
    # (BRAVO.Deploy.Staging.ps1) і прибирається разом із ним на будь-якому шляху
    # завершення, тож і -PreflightOnly нічого по собі не лишає.
    param(
        [Parameter(Mandatory = $true)][string]$RuntimeRoot,
        [Parameter(Mandatory = $true)][bool]$IgnoresLegacyConfig
    )
    $probeDirectory = Join-Path (Get-BRAVODeployPrivateDirectoryBase) ('BRAVO_UPDATE_PROBE_' + [guid]::NewGuid().ToString('N'))
    New-BRAVODeployPrivateDirectory -Path $probeDirectory
    try {
        return (Invoke-BRAVODeployInstalledKitConfigurationProbe -RuntimeRoot $RuntimeRoot `
            -IgnoresLegacyConfig $IgnoresLegacyConfig -WorkDirectory $probeDirectory)
    } finally {
        try {
            Remove-Item -LiteralPath $probeDirectory -Recurse -Force -ErrorAction Stop
        } catch {
            Write-Warning ('Не вдалося прибрати службовий каталог перевірки ' + $probeDirectory + ': ' + $_.Exception.Message)
        }
    }
}

function Get-BRAVODeployInstalledKitDecision {
    # Чи проходить BRAVO_SETUP -ValidateOnly встановленого комплекту ще ДО оновлення.
    # Якщо ні, ту саму помилку дали б і гейти, і відкат. Нічого не змінює.
    param(
        [Parameter(Mandatory = $true)][string]$RuntimeRoot,
        # Записана на сервері версія, вища за встановлену: тоді перевірка старого
        # комплекту провалюється завжди, і саме оновлення це виправляє.
        [AllowNull()][AllowEmptyString()][string]$NewerRecordedVersion,
        [switch]$Force
    )
    $decide = {
        param([bool]$Allowed, [string]$Severity, [string]$Message)
        [pscustomobject]@{ Allowed = $Allowed; Severity = $Severity; Message = $Message }
    }
    if ($NewerRecordedVersion) {
        return (& $decide $true 'Warning' ('встановлений комплект не перевіряється: на сервері записано вищу версію ' +
            $NewerRecordedVersion + ', і оновлення повертає комплект, не нижчий за неї'))
    }
    $code = Invoke-BRAVODeployKitScript -Path (Join-Path $RuntimeRoot 'BRAVO_SETUP.ps1') -Arguments @('-ValidateOnly', '-NoPause')
    $verdict = Get-BRAVODeploySetupExitVerdict -ExitCode $code
    if ($verdict -eq 'PASS') { return (& $decide $true 'Ok' 'BRAVO_SETUP -ValidateOnly встановленого комплекту: exit 0') }
    if ($verdict -eq 'PASS_WITH_WARNING') {
        return (& $decide $true 'Warning' 'BRAVO_SETUP -ValidateOnly встановленого комплекту: exit 10 (успіх із попередженнями)')
    }
    $failed = 'BRAVO_SETUP -ValidateOnly ВСТАНОВЛЕНОГО комплекту не пройшов (код ' + $code + ', причини - рядки [FAIL] вище). '
    if ($Force) {
        return (& $decide $true 'Warning' ($failed + 'Оновлення триває за -Force: якщо причина лишиться, гейти після заміни не пройдуть і буде відкат.'))
    }
    return (& $decide $false 'Error' ($failed + 'Runtime і завдання не змінено. Усуньте причину й повторіть запуск; зокрема, запускайте ' +
        'від облікового запису, для якого налаштовано облікові дані BRAVO. Якщо оновлення саме має виправити цю помилку, додайте -Force.'))
}
