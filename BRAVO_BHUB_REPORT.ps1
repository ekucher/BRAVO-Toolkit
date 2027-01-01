# Повідомляє BHub, які файли випущених релізів уже застосовано на цьому
# сервері. Тонкий entrypoint: уся логіка — у modules\BRAVO.BHub.
# Коди завершення — BRAVO.ExitCodes: 0 = звіт надіслано або вимкнено;
# 10 = надіслано, але стан частини файлів не з'ясовано; 30 = конфігурація;
# 31 = немає токена або BHub його не прийняв; 52 = BHub недоступний чи відмовив.
[CmdletBinding()]
param(
    [string]$ConfigPath,

    # Показати стан файлів релізів, але звіт не надсилати.
    [switch]$PreviewOnly,

    [switch]$NoPause
)

# Пауза перед закриттям вікна — самодостатня (без BRAVO.Console): цілісність
# комплекту ще не підтверджена. Той самий блок, що в BRAVO_ARCHIV.ps1 та
# інших guarded-entrypoints.
function Wait-BRAVOEarlyManualExit {
    param([switch]$NoPause)
    if ($NoPause) { return }
    try {
        if (-not [Environment]::UserInteractive) { return }
        if ([Console]::IsInputRedirected) { return }
    } catch {
        return
    }
    Write-Host ""
    Write-Host "Натиснiть будь-яку клавiшу для закриття вiкна..." -ForegroundColor Cyan
    try {
        [void]$Host.UI.RawUI.ReadKey("NoEcho,IncludeKeyDown")
    } catch {
        try {
            [void](Read-Host)
        } catch {
            # Немає інтерактивного вводу — виходимо без паузи.
        }
    }
}

$configPathWasExplicit = $PSBoundParameters.ContainsKey('ConfigPath') -and
    -not [string]::IsNullOrWhiteSpace($ConfigPath)

# Цілісність комплекту перевіряється ДО Import-Module (guard самодостатній).
$effectiveConfigPath = if ([string]::IsNullOrWhiteSpace($ConfigPath)) {
    Join-Path $PSScriptRoot 'BRAVO.config'
} else {
    [Environment]::ExpandEnvironmentVariables($ConfigPath)
}
try {
    $effectiveConfigPath = [System.IO.Path]::GetFullPath($effectiveConfigPath)
} catch {
    $effectiveConfigPath = [string]$effectiveConfigPath
}
$ConfigPath = $effectiveConfigPath

$runtimeGuardPath = Join-Path $PSScriptRoot 'BRAVO_RUNTIME_GUARD.ps1'
if (Test-Path -LiteralPath $runtimeGuardPath -PathType Leaf) {
    try {
        . $runtimeGuardPath
    } catch {
        Write-Host "КРИТИЧНА ПОМИЛКА: не вдалося завантажити BRAVO_RUNTIME_GUARD.ps1: $($_.Exception.Message)" -ForegroundColor Red
        Wait-BRAVOEarlyManualExit -NoPause:$NoPause
        exit 33
    }
    foreach ($guardFunction in @(
        'Test-BRAVORuntimeManifestIntegrity',
        'Test-BRAVORuntimeSecuritySettings',
        'Test-BRAVOVersionDowngrade'
    )) {
        if (-not (Get-Command -Name $guardFunction -CommandType Function -ErrorAction SilentlyContinue)) {
            Write-Host "КРИТИЧНА ПОМИЛКА: BRAVO_RUNTIME_GUARD.ps1 не оголосив $guardFunction — цілісність комплекту не підтверджена" -ForegroundColor Red
            Wait-BRAVOEarlyManualExit -NoPause:$NoPause
            exit 33
        }
    }
    $runtimeIntegrityMode = if ($env:BRAVO_RUNTIME_INTEGRITY_MODE -eq 'Warn') { 'Warn' } else { 'Enforce' }
    $runtimeIntegrity = Test-BRAVORuntimeManifestIntegrity `
        -RuntimeRoot $PSScriptRoot `
        -ManifestPath (Join-Path $PSScriptRoot 'RUNTIME_MANIFEST.json') `
        -Mode $runtimeIntegrityMode
    if (-not $runtimeIntegrity.IsValid) {
        Write-Host $runtimeIntegrity.Message -ForegroundColor Red
        if ($runtimeIntegrity.ShouldBlock) { Wait-BRAVOEarlyManualExit -NoPause:$NoPause; exit 33 }
    }
    $securitySettings = Test-BRAVORuntimeSecuritySettings `
        -ConfigPath $effectiveConfigPath `
        -Mode $runtimeIntegrityMode
    if (-not $securitySettings.IsValid) {
        $securityColor = if ($securitySettings.ShouldBlock) { 'Red' } else { 'Yellow' }
        Write-Host $securitySettings.Message -ForegroundColor $securityColor
        if ($securitySettings.ShouldBlock) { Wait-BRAVOEarlyManualExit -NoPause:$NoPause; exit 34 }
    }
    $versionState = Test-BRAVOVersionDowngrade `
        -RuntimeRoot $PSScriptRoot `
        -StatePath (Join-Path ([Environment]::GetFolderPath('CommonApplicationData')) 'BRAVO\State\BRAVO_VERSION_STATE.json') `
        -Mode $runtimeIntegrityMode
    if (-not $versionState.IsValid) {
        $versionColor = if ($versionState.ShouldBlock) { 'Red' } else { 'Yellow' }
        Write-Host $versionState.Message -ForegroundColor $versionColor
        if ($versionState.ShouldBlock) { Wait-BRAVOEarlyManualExit -NoPause:$NoPause; exit 35 }
    }
} else {
    Write-Host "КРИТИЧНА ПОМИЛКА: відсутній BRAVO_RUNTIME_GUARD.ps1 — цілісність комплекту не підтверджена" -ForegroundColor Red
    Wait-BRAVOEarlyManualExit -NoPause:$NoPause
    exit 33
}

$ErrorActionPreference = 'Stop'

Import-Module -Name (Join-Path $PSScriptRoot 'modules\BRAVO.HelperLogging\BRAVO.HelperLogging.psd1') -ErrorAction Stop
$null = Start-BRAVOHelperLog -ScriptPath $PSCommandPath -ConfigPath $ConfigPath

$exitCode = 90 # InternalError: сам BRAVO.ExitCodes міг не завантажитись
try {
    Import-Module -Name (Join-Path $PSScriptRoot 'modules\BRAVO.ExitCodes\BRAVO.ExitCodes.psd1') -ErrorAction Stop
    Import-Module -Name (Join-Path $PSScriptRoot 'modules\BRAVO.BHub\BRAVO.BHub.psd1') -ErrorAction Stop
    Import-Module -Name (Join-Path $PSScriptRoot 'modules\BRAVO.Credentials\BRAVO.Credentials.psd1') -ErrorAction Stop

    $exitCode = Resolve-BRAVOExitCode -InvalidConfiguration
    . (Join-Path $PSScriptRoot 'BRAVO_CONFIG_LOADER.ps1')
    Import-BravoConfiguration `
        -ConfigRoot (Split-Path -Path $ConfigPath -Parent) `
        -ConfigPath $ConfigPath `
        -RuntimeRoot $PSScriptRoot `
        -ConfigPathWasExplicit:$configPathWasExplicit `
        -DisallowLegacyPrimaryAutoDetect

    $exitCode = Resolve-BRAVOExitCode -InternalError
    $exitCode = Invoke-BRAVOBHubReport `
        -Settings $global:bhubSettings `
        -DiscoveryResult $global:bravoDiscoveryResult `
        -TokenTarget (Get-BRAVOCredentialTargetName -CredentialSettings $global:credentialSettings -Key 'BHubToken') `
        -ToolkitVersion ([string]$global:ScriptVersion) `
        -OperationLockPath ([string]$global:operationLockSettings.Path) `
        -PreviewOnly:$PreviewOnly
} catch {
    Write-Host "ПОМИЛКА: $($_.Exception.Message)" -ForegroundColor Red
}

Wait-BRAVOEarlyManualExit -NoPause:$NoPause
Complete-BRAVOHelperLog -ExitCode $exitCode
