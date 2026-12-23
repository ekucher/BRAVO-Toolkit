# Вибір цільової версії для deploy\Update-BRAVOServer.ps1.
#
# Порівняння версій (-dev.N / -rc.N) і правило відкату (код 35,
# BRAVO_ALLOW_DOWNGRADE=1) належать BRAVO_RUNTIME_GUARD.ps1. Тут лише виклик
# цих функцій: guard береться з комплекту, з якого запущено скрипт, а якщо
# скопійовано тільки deploy\ - зі встановленого комплекту. Guard має власний
# param(), тому dot-source іде в дочірній області.

Set-StrictMode -Version 2.0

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
            foreach ($name in @('ConvertTo-BRAVOComparableVersion', 'Compare-BRAVOComparableVersion', 'Test-BRAVOVersionDowngrade')) {
                if (-not (Get-Command -Name $name -CommandType Function -ErrorAction SilentlyContinue)) { return }
            }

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
