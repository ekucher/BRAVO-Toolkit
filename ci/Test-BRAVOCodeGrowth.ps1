[CmdletBinding()]
param(
    [string]$Root,

    # З чим порівнювати. Локально перед перевіркою оновіть: git fetch origin developer.
    [string]$BaseRef = 'origin/developer'
)

# Гейт розміру production-коду: нова функція чи файл не перевищують межу, а
# вже завеликі не ростуть. Еталонних розмірів у репозиторії немає: базою є
# merge-base з BaseRef, тож оновлювати нічого. Правила й межі -
# ci\BRAVOCodeSize.ps1, опис - docs\engineering\architecture.md.
#
# Так само перевіряються коментарі всіх PowerShell-файлів, разом із тестами:
# нова згадка номера PR блокується, наявні ні (ci\BRAVOCommentHistory.ps1).
#
# Свідомий виняток для розміру - запис у ci\CODE_SIZE_EXCEPTIONS.json з причиною.
#
# Окремий файл, а не `run:` у ci.yml: `run:` записується без BOM, і Windows
# PowerShell 5.1 ламає кириличні рядки.

$ErrorActionPreference = 'Stop'

if ([string]::IsNullOrWhiteSpace($Root)) {
    $Root = Split-Path -Parent $PSScriptRoot
}
if (-not (Test-Path -LiteralPath (Join-Path $Root 'BRAVO_SELF_TEST.ps1') -PathType Leaf)) {
    Write-Host "::error::Не схоже на корінь репозиторію BRAVO (немає BRAVO_SELF_TEST.ps1): $Root"
    exit 1
}

. (Join-Path $PSScriptRoot 'BRAVOChangedPath.ps1')
. (Join-Path $PSScriptRoot 'BRAVOCodeSize.ps1')
. (Join-Path $PSScriptRoot 'BRAVOCommentHistory.ps1')

$changes = Get-BRAVOChangedPathSet -RepositoryRoot $Root -BaseRef $BaseRef
if ($changes.Status -in @('EMPTY-DIFF', 'BASE-EQUALS-HEAD')) {
    Write-Host 'CODE_GROWTH (0): змін немає.'
    exit 0
}
if ($changes.Status -cne 'Ok') {
    # Без бази порівняння зростання невідоме: гейт не вважає це успіхом.
    Write-Host "::error::CODE_GROWTH_BASE_UNKNOWN: $($changes.Status) $($changes.Message)"
    exit 1
}

$base = @{}
$current = @{}
$baseText = @{}
$currentText = @{}
$findings = @()
$historyLines = @()
try {
    foreach ($gitPath in @($changes.ChangedPath | Where-Object { $_ -match '\.(ps1|psm1|psd1)$' })) {
        $path = $gitPath.Replace('/', '\')
        # Без цього запиту новий файл не відрізнити від збою git show.
        $listed = Invoke-BRAVOGitCommand -RepositoryRoot $Root -Argument @('ls-tree', '--name-only', '-z', $changes.MergeBaseSha, '--', $gitPath)
        if ($listed.ExitCode -ne 0) { throw "git ls-tree для $path завершився з кодом $($listed.ExitCode)" }
        if ($listed.StdOut.Length -gt 0) {
            $shown = Invoke-BRAVOGitCommand -RepositoryRoot $Root -Argument @('show', ($changes.MergeBaseSha + ':' + $gitPath))
            if ($shown.ExitCode -ne 0) { throw "git show для $path завершився з кодом $($shown.ExitCode)" }
            $baseText[$path] = $shown.StdOut
        }
        $fullPath = Join-Path $Root $gitPath
        if (Test-Path -LiteralPath $fullPath -PathType Leaf) {
            $currentText[$path] = [IO.File]::ReadAllText($fullPath, [Text.Encoding]::UTF8)
        }
    }
    foreach ($path in @($baseText.Keys | Where-Object { Test-BRAVOCodeSizeScope -RelativePath $_ })) {
        $base[$path] = Measure-BRAVOCodeSize -Text $baseText[$path]
    }
    foreach ($path in @($currentText.Keys | Where-Object { Test-BRAVOCodeSizeScope -RelativePath $_ })) {
        $current[$path] = Measure-BRAVOCodeSize -Text $currentText[$path]
    }
    $historyLines = @(Get-BRAVONewCommentHistoryLine -Base $baseText -Current $currentText)

    $exceptions = @()
    $exceptionPath = Join-Path $Root 'ci/CODE_SIZE_EXCEPTIONS.json'
    if (Test-Path -LiteralPath $exceptionPath -PathType Leaf) {
        $exceptions = @(ConvertFrom-BRAVOCodeSizeException -Json ([IO.File]::ReadAllText($exceptionPath, [Text.Encoding]::UTF8)))
    }
    $findings = @(Compare-BRAVOCodeSize -Base $base -Current $current -Exception $exceptions)
} catch {
    Write-Host "::error::CODE_GROWTH_CHECK_FAILED: $($_.Exception.Message)"
    exit 1
}

$severity = @{ Error = 'error'; Warning = 'warning'; Excepted = 'notice' }
foreach ($finding in $findings) {
    $suffix = if ($finding.Level -eq 'Excepted') { ' (дозволено винятком)' } else { '' }
    Write-Host ('::{0} file={1},line={2}::{3}: {4}: {5}{6}' -f $severity[$finding.Level],
        $finding.Path.Replace('\', '/'), $finding.Line, $finding.Code, $finding.Path, $finding.Message, $suffix)
}
foreach ($entry in $historyLines) {
    Write-Host ('::error file={0},line={1}::PR_NUMBER_IN_COMMENT: {2}: номер PR у коментарі' -f $entry.Path.Replace('\', '/'), $entry.Line, $entry.Path)
}
if ($historyLines.Count -gt 0) {
    Write-Host ("PR_NUMBER_IN_COMMENT ($($historyLines.Count)): залиште в коментарі причину без номера PR. " +
        'Посилання на issue, що пояснює обхід, дозволене: #123.')
}
$errorCount = @($findings | Where-Object { $_.Level -eq 'Error' }).Count
if ($errorCount -gt 0) {
    Write-Host ("CODE_SIZE ($errorCount): винесіть нову частину в окрему функцію чи файл. Якщо це зробило б термінове " +
        'виправлення ризикованішим, додайте виняток із причиною в ci\CODE_SIZE_EXCEPTIONS.json.')
}
if ($errorCount -gt 0 -or $historyLines.Count -gt 0) { exit 1 }
Write-Host "CODE_GROWTH (0): файлів перевірено: $($currentText.Count), порушень немає."
exit 0
