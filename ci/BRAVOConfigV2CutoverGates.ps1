# Канонічна реалізація двох gate-перевірок Config V2 cutover (Issue #216):
# LEGACY_CONFIG_REMOVED (BRAVO.config відсутній у комплекті) і
# LEGACY_CONFIG_AUTOEXEC (кожен production/operator entrypoint блокує
# auto-detect BRAVO.config через -DisallowLegacyPrimaryAutoDetect).
#
# Призначений для dot-source, не для прямого запуску — так само, як
# BRAVO_CONFIG_LOADER.ps1 dot-source'иться entrypoint-ами. Два споживачі:
#   1. ci\New-BRAVOReleaseArtifact.ps1 — на staged-комплекті (після git
#      archive), лише при tag/workflow_dispatch.
#   2. .github\workflows\config-parity.yml (PR-рівня job, issue #216 H-1) —
#      напряму на checked-out repo tree, без повної збірки артефакту:
#      обидва гейти — чисто текстові перевірки, staging-каталог їм не
#      потрібен, потрібен лише корінь, де лежать перелічені нижче файли.
#
# R2 (issue #216, §9 п.3/п.4): попередня перевірка AUTOEXEC регексом
# `-notmatch '(?s)Import-BravoConfiguration.{0,400}?-DisallowLegacyPrimaryAutoDetect'`
# перевіряла лише ТЕКСТОВУ присутність назви прапорця — явний
# `-DisallowLegacyPrimaryAutoDetect:$false` (чи `:0`) проходив би так само,
# як бекар прапорця, хоча ефективно вимикає блокування auto-detect. Нижче —
# фікс: перевіряється, що явна прив'язка (якщо вона є) не встановлює
# протилежне значення.
#
# Issue #154 (B7): поруч — окремий гейт CONFIG_LOADER_CALLER_COMPLETENESS
# (Test-BRAVOConfigLoaderCallerCompleteness): AST-доказ, що фіксований
# перелік AUTOEXEC-цілей не пропускає жодного реального викликача
# Import-BravoConfiguration серед кореневих *.ps1 і modules\.

# Memo розбору одного виклику Test-BRAVOConfigV2CutoverGates; поза викликом завжди $null.
$script:BRAVOCutoverGateParseMemo = $null

function Get-BRAVOCutoverGateParsedSource {
    <#
        Розбір одного файлу AST-гейтів. Усередині ОДНОГО виклику
        Test-BRAVOConfigV2CutoverGates гейти 3, 4 і 5 читають і розбирають
        одні й ті самі файли — тоді результат (текст, AST, помилки)
        береться з локальної memo-таблиці цього виклику (ключ — повний
        шлях). Memo створюється на початку виклику й скидається в finally:
        між викликами та поза викликом (прямі виклики Test-BRAVOConfigLoader-
        CallerCompleteness / Test-BRAVOGeneratedLoaderCallText) кешу немає,
        файл завжди читається з диска. AST лише читається (FindAll), не
        мутується.
    #>
    param([Parameter(Mandatory = $true)][string]$Path)

    $memo = $script:BRAVOCutoverGateParseMemo
    if ($null -ne $memo -and $memo.ContainsKey($Path)) {
        return $memo[$Path]
    }
    $parsedText = [IO.File]::ReadAllText($Path, [Text.Encoding]::UTF8)
    $parsedErrors = $null
    $parsedAst = [System.Management.Automation.Language.Parser]::ParseInput(
        $parsedText, [ref]$null, [ref]$parsedErrors
    )
    $parsedEntry = [pscustomobject]@{ Ast = $parsedAst; Errors = $parsedErrors }
    if ($null -ne $memo) {
        $memo[$Path] = $parsedEntry
    }
    return $parsedEntry
}

function Get-BRAVOProductionEntryPointRelativePath {
    <#
        Канонічний перелік production/operator entrypoint-ів (Issue #216),
        які МУСЯТЬ викликати Import-BravoConfiguration
        -DisallowLegacyPrimaryAutoDetect. Єдине попереднє джерело —
        ci\New-BRAVOReleaseArtifact.ps1 ($productionEntryPointGuardTargets);
        інші файли, що згадують підмножину цих імен (ConfigIntent/
        ManualLaunchers selftest-и), перевіряють НАВМИСНО іншу, вужчу
        поведінку (порядок захвату наміру, forwarding конкретних splat-ів)
        і не є дублікатами цього переліку.
    #>
    return @(
        'modules\BRAVO.Archive\BRAVO.Archive.Runtime.ps1',
        'modules\BRAVO.Maintenance\BRAVO.Maintenance.Runtime.ps1',
        'modules\BRAVO.Health\BRAVO.Health.Runtime.ps1',
        'modules\BRAVO.DataRestore\BRAVO.DataRestore.Runtime.ps1',
        'BRAVO_SETUP.ps1',
        'BRAVO_CREDENTIALS_SETUP.ps1',
        'BRAVO_CONFIG_TEST.ps1',
        'BRAVO_BAZA_RECONCILE.ps1',
        'BRAVO_DRY_RUN.ps1',
        'BRAVO_NOTIFICATION_TEST.ps1',
        'BRAVO_RESTORE_TEST.ps1',
        'BRAVO_TASKS_DIAGNOSE.ps1',
        'BRAVO_TASKS_INSTALL.ps1',
        'BRAVO_TASKS_UNINSTALL.ps1',
        # Issue #154 (B7): операторський heartbeat (PR #225) з'явився ПІСЛЯ
        # формування цього переліку й до B7 викликав Import-BravoConfiguration
        # без прапорця — auto-derived BRAVO.config поруч виконувався як
        # primary-шар. Щоб наступний новий entrypoint не випав так само,
        # перелік тепер звіряється з фактичними викликачами AST-інваріантом
        # повноти (Test-BRAVOConfigLoaderCallerCompleteness нижче).
        'BRAVO_OPERATIONS_HEARTBEAT.ps1',
        'BRAVO_BHUB_REPORT.ps1'
    )
}

function Get-BRAVOConfigLoaderSanctionedNonProductionCallerRelativePath {
    <#
        Issue #154 (B7): ЄДИНИЙ файл у межах сканування інваріанта повноти
        (кореневі *.ps1 і modules\), якому дозволено викликати
        Import-BravoConfiguration поза переліком
        Get-BRAVOProductionEntryPointRelativePath. BRAVO_SELF_TEST.ps1 — не
        production-entrypoint, а тестовий harness: він НАВМИСНО викликає
        loader і з прапорцем, і без нього (контрольні прогони Proof B /
        PostUpdateStaleConfig доводять, що без прапорця файл справді
        читається). Migration/deploy-інструменти (deploy\*,
        BRAVO_CONFIG_INTEGRATE.ps1) сюди не потрапляють: deploy\ поза
        обсягом сканування, а BRAVO_CONFIG_INTEGRATE.ps1 містить ім'я
        функції лише в рядкових літералах (AST-виклику немає).
    #>
    return @(
        'BRAVO_SELF_TEST.ps1'
    )
}

function Get-BRAVOConfigLoaderCallerRelativePath {
    <#
        Issue #154 (B7): AST-перелік файлів, що РЕАЛЬНО викликають
        Import-BravoConfiguration (CommandAst.GetCommandName(), без
        урахування регістру) — серед усіх кореневих *.ps1 і всіх
        *.ps1/*.psm1 під modules\. Коментар, рядковий літерал чи
        here-string з тим самим текстом викликом не є (на відміну від
        текстового пошуку). Непрямий виклик (`& $name`, аліас, обчислене
        ім'я) статичний AST не бачить — той самий свідомий межовий
        випадок, що й у гейті LEGACY_READER_ISOLATION (#239).

        Кожен AST-виклик додатково класифікується: FlaglessCall — виклик,
        який НЕ прив'язує -DisallowLegacyPrimaryAutoDetect (відсутній або
        явно :$false/:0), або splat-виклик, прапорець якого статично не
        довести (fail closed). Формат елемента — '<відносний шлях>:<рядок>'.

        Повертає [pscustomobject]@{ CallerRelativePath; FlaglessCall; ParseFailures }:
        відносні шляхи нормалізовано до '\'-роздільника (форма переліку
        Get-BRAVOProductionEntryPointRelativePath незалежно від ОС
        прогону). Файл, який парсер не розібрав, НЕ пропускається мовчки —
        він потрапляє в ParseFailures (fail closed у викликача).
    #>
    param(
        [Parameter(Mandatory = $true)][string]$Root
    )

    $resolvedRoot = (Get-Item -LiteralPath $Root).FullName
    $candidateFiles = New-Object System.Collections.Generic.List[object]
    foreach ($rootScript in @(Get-ChildItem -LiteralPath $resolvedRoot -File -ErrorAction SilentlyContinue |
            Where-Object { $_.Extension -eq '.ps1' })) {
        [void]$candidateFiles.Add($rootScript)
    }
    $modulesPath = Join-Path $resolvedRoot 'modules'
    if (Test-Path -LiteralPath $modulesPath -PathType Container) {
        # `-Include` разом із `-LiteralPath` на Windows PowerShell 5.1
        # ненадійний — розширення фільтруються вручну (той самий прийом,
        # що в гейті LEGACY_READER_ISOLATION).
        foreach ($moduleScript in @(Get-ChildItem -LiteralPath $modulesPath -Recurse -File |
                Where-Object { $_.Extension -eq '.ps1' -or $_.Extension -eq '.psm1' })) {
            [void]$candidateFiles.Add($moduleScript)
        }
    }

    $callers = New-Object System.Collections.Generic.List[string]
    $flaglessCalls = New-Object System.Collections.Generic.List[string]
    $parseFailures = New-Object System.Collections.Generic.List[string]
    foreach ($candidateFile in $candidateFiles) {
        $relativePath = $candidateFile.FullName.Substring($resolvedRoot.Length).TrimStart('\', '/').Replace('/', '\')
        $candidateParsed = Get-BRAVOCutoverGateParsedSource -Path $candidateFile.FullName
        $candidateParseErrors = $candidateParsed.Errors
        $candidateAst = $candidateParsed.Ast
        if ($candidateParseErrors -and $candidateParseErrors.Count -gt 0) {
            [void]$parseFailures.Add("$relativePath ($($candidateParseErrors[0].Message))")
            continue
        }
        $loaderCalls = @($candidateAst.FindAll({
                    param($astNode)
                    ($astNode -is [System.Management.Automation.Language.CommandAst]) -and
                    [string]::Equals([string]$astNode.GetCommandName(), 'Import-BravoConfiguration', [StringComparison]::OrdinalIgnoreCase)
                }, $true))
        if ($loaderCalls.Count -gt 0) {
            [void]$callers.Add($relativePath)
        }
        foreach ($loaderCall in $loaderCalls) {
            $flagBound = $false
            foreach ($callElement in @($loaderCall.CommandElements)) {
                if ($callElement -is [System.Management.Automation.Language.CommandParameterAst] -and
                    [string]::Equals($callElement.ParameterName, 'DisallowLegacyPrimaryAutoDetect', [StringComparison]::OrdinalIgnoreCase)) {
                    $flagArgumentText = if ($null -ne $callElement.Argument) { [string]$callElement.Argument.Extent.Text } else { '' }
                    $flagBound = -not ($flagArgumentText -match '^\$?(false|0)$')
                }
            }
            # Splat без явного прапорця статично не довести — fail closed;
            # явний прапорець поруч зі splat однозначний (дубль параметра
            # у splat — помилка прив'язки, а не тихе :$false).
            if (-not $flagBound) {
                [void]$flaglessCalls.Add($relativePath + ':' + $loaderCall.Extent.StartLineNumber)
            }
        }
    }

    return [pscustomobject]@{
        CallerRelativePath = @($callers.ToArray())
        FlaglessCall       = @($flaglessCalls.ToArray())
        ParseFailures      = @($parseFailures.ToArray())
    }
}

function Test-BRAVOConfigLoaderCallerCompleteness {
    <#
        Issue #154 (B7): інваріант повноти для переліку AUTOEXEC-цілей.
        Гейт LEGACY_CONFIG_AUTOEXEC перевіряє лише ФІКСОВАНИЙ перелік —
        новий entrypoint, що викликає Import-BravoConfiguration без
        -DisallowLegacyPrimaryAutoDetect і якого забули внести в перелік,
        гейт не бачить узагалі (саме так BRAVO_OPERATIONS_HEARTBEAT.ps1
        пройшов повз гейт після PR #225). Тут: кожен фактичний AST-викликач
        (Get-BRAVOConfigLoaderCallerRelativePath) мусить бути або в переліку
        AUTOEXEC-цілей, або в явному санкціонованому винятку
        (Get-BRAVOConfigLoaderSanctionedNonProductionCallerRelativePath).

        Окрема функція, а не розширення гейтів AUTOEXEC чи
        LEGACY_READER_ISOLATION: ті гейти лишаються без змін (#239 — не
        додавати до них евристик). Повертає [pscustomobject]@{ Passed;
        Failures; CallerRelativePath } — НЕ кидає виняток.
    #>
    param(
        [Parameter(Mandatory = $true)][string]$Root,
        [string[]]$ProductionEntryPointRelativePath = (Get-BRAVOProductionEntryPointRelativePath),
        [string[]]$SanctionedNonProductionCallerRelativePath = (Get-BRAVOConfigLoaderSanctionedNonProductionCallerRelativePath)
    )

    $failures = New-Object System.Collections.Generic.List[string]
    $knownCallers = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    foreach ($knownRelativePath in @($ProductionEntryPointRelativePath) + @($SanctionedNonProductionCallerRelativePath)) {
        if (-not [string]::IsNullOrWhiteSpace($knownRelativePath)) {
            [void]$knownCallers.Add($knownRelativePath.Replace('/', '\'))
        }
    }

    $callerScan = Get-BRAVOConfigLoaderCallerRelativePath -Root $Root
    if ($callerScan.ParseFailures.Count -gt 0) {
        [void]$failures.Add(
            'Гейт CONFIG_LOADER_CALLER_COMPLETENESS (issue #154, B7): не вдалося розібрати AST ' + $callerScan.ParseFailures.Count +
            ' файл(ів) — довести, що вони не викликають Import-BravoConfiguration поза переліком, неможливо: ' +
            ([string]::Join(', ', $callerScan.ParseFailures))
        )
    }
    $unlistedCallers = @($callerScan.CallerRelativePath | Where-Object { -not $knownCallers.Contains($_) })
    if ($unlistedCallers.Count -gt 0) {
        [void]$failures.Add(
            'Гейт CONFIG_LOADER_CALLER_COMPLETENESS (issue #154, B7): ' + $unlistedCallers.Count +
            ' файл(и) викликають Import-BravoConfiguration, але відсутні в переліку Get-BRAVOProductionEntryPointRelativePath ' +
            '(ci\BRAVOConfigV2CutoverGates.ps1) — гейт LEGACY_CONFIG_AUTOEXEC їх не перевіряє, і auto-derived BRAVO.config поруч ' +
            'міг би виконуватись без наміру оператора. Внесіть кожен у перелік (і передайте -DisallowLegacyPrimaryAutoDetect) ' +
            'або, для НЕ-production тестового harness-у, у Get-BRAVOConfigLoaderSanctionedNonProductionCallerRelativePath з обґрунтуванням: ' +
            ([string]::Join(', ', $unlistedCallers))
        )
    }

    # Файл у переліку ще не означає, що КОЖЕН його виклик передає прапорець:
    # гейт LEGACY_CONFIG_AUTOEXEC бачить лише перший текстовий збіг. Тут
    # кожен AST-виклик у переліченому production-entrypoint мусить
    # прив'язувати -DisallowLegacyPrimaryAutoDetect (санкціонований тестовий
    # harness навмисно викликає loader і без прапорця).
    # Неперелічений файл уже провалив гейт вище (одна знахідка на файл);
    # тут — лише виклики в ПЕРЕЛІЧЕНИХ production-entrypoint-ах.
    $listedProductionCallers = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    foreach ($productionRelativePath in @($ProductionEntryPointRelativePath)) {
        if (-not [string]::IsNullOrWhiteSpace($productionRelativePath)) {
            [void]$listedProductionCallers.Add($productionRelativePath.Replace('/', '\'))
        }
    }
    $productionFlaglessCalls = @($callerScan.FlaglessCall | Where-Object {
            $listedProductionCallers.Contains($_.Substring(0, $_.LastIndexOf(':')))
        })
    if ($productionFlaglessCalls.Count -gt 0) {
        [void]$failures.Add(
            'Гейт CONFIG_LOADER_CALLER_COMPLETENESS (issue #154, B7): ' + $productionFlaglessCalls.Count +
            ' виклик(и) Import-BravoConfiguration у production-коді не прив''язують -DisallowLegacyPrimaryAutoDetect ' +
            '(відсутній, явно :$false/:0 або splat, який статично не довести) — auto-derived BRAVO.config поруч виконався б: ' +
            ([string]::Join(', ', $productionFlaglessCalls))
        )
    }

    return [pscustomobject]@{
        Passed             = ($failures.Count -eq 0)
        Failures           = @($failures.ToArray())
        CallerRelativePath = @($callerScan.CallerRelativePath)
    }
}

function Get-BRAVOConfigLoaderSanctionedGeneratedTextRelativePath {
    <#
        Issue #320: файли, яким дозволено містити в рядкових літералах текст
        виклику Import-BravoConfiguration БЕЗ -DisallowLegacyPrimaryAutoDetect.
        Це НЕ production-runtime:
          - BRAVO_SELF_TEST.ps1 - тестовий harness; контрольні дочірні прогони
            навмисно виконують legacy-файл, щоб довести, що без прапорця він
            справді читається;
          - BRAVO_CONFIG_INTEGRATE.ps1 - інструмент міграції 5.2, що ГЕНЕРУЄ
            виклик loader-а в старих entrypoint-ах (явна міграційна операція
            оператора, не шлях запуску Configurator чи runtime).
        Решта (зокрема дочірні скрипти Configurator-а) мусить нести прапорець
        у тому самому логічному рядку команди.
    #>
    return @(
        'BRAVO_SELF_TEST.ps1',
        'BRAVO_CONFIG_INTEGRATE.ps1'
    )
}

function Test-BRAVOGeneratedLoaderCallText {
    <#
        Issue #320: цільовий регресійний guard для ТЕКСТУ дочірніх скриптів.
        Configurator.Effective генерує скрипт із рядком
        "Import-BravoConfiguration -ConfigRoot ... -PassThru" і виконує його
        в окремому powershell.exe. Для AST це лише рядковий літерал, а не
        CommandAst, тому гейти AUTOEXEC і CALLER_COMPLETENESS (CommandAst-
        орієнтовані) такий виклик не бачать - саме так legacy BRAVO.config
        виконувався поза гейтом B7.

        Перевірка: у кореневих *.ps1 і modules\*.ps1|psm1 кожен рядковий
        літерал (StringConstant/ExpandableString, включно з here-string),
        що містить "Import-BravoConfiguration" з наступним параметром
        (пробіл + '-' або backtick-продовження), мусить прив'язувати
        -DisallowLegacyPrimaryAutoDetect (не :$false/:0) у ТОМУ САМОМУ
        логічному рядку команди (до першого нового рядка без
        backtick-продовження). Винятки - лише
        Get-BRAVOConfigLoaderSanctionedGeneratedTextRelativePath.

        МЕЖІ (свідомо, #239: не будувати крихкий regex-гейт на все): бачить
        лише текст, написаний ЛІТЕРАЛЬНО в одному рядковому літералі. Не бачить
        виклик, склеєний із фрагментів ('Import-' + 'BravoConfiguration'),
        прочитаний із файлу чи побудований поза обсягом (ci\, deploy\,
        selftest\). Це доказ "відомий патерн не повернувся", а не доказ
        відсутності будь-якого generated-виклику; поведінкову гарантію дає
        self-test Configurator/LegacyConfig/*, який реально виконує дочірній
        процес проти підкладеного BRAVO.config.

        Повертає [pscustomobject]@{ Passed; Failures; FlaglessText;
        ParseFailures } - НЕ кидає виняток; файл, що не розібрався, не
        пропускається мовчки (ParseFailures -> Failures).
    #>
    param(
        [Parameter(Mandatory = $true)][string]$Root,
        [string[]]$SanctionedGeneratedTextRelativePath = (Get-BRAVOConfigLoaderSanctionedGeneratedTextRelativePath)
    )

    $resolvedRoot = (Get-Item -LiteralPath $Root).FullName
    $candidateFiles = New-Object System.Collections.Generic.List[object]
    foreach ($rootScript in @(Get-ChildItem -LiteralPath $resolvedRoot -File -ErrorAction SilentlyContinue |
            Where-Object { $_.Extension -eq '.ps1' })) {
        [void]$candidateFiles.Add($rootScript)
    }
    $modulesPath = Join-Path $resolvedRoot 'modules'
    if (Test-Path -LiteralPath $modulesPath -PathType Container) {
        foreach ($moduleScript in @(Get-ChildItem -LiteralPath $modulesPath -Recurse -File |
                Where-Object { $_.Extension -eq '.ps1' -or $_.Extension -eq '.psm1' })) {
            [void]$candidateFiles.Add($moduleScript)
        }
    }

    $sanctioned = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    foreach ($sanctionedPath in @($SanctionedGeneratedTextRelativePath)) {
        if (-not [string]::IsNullOrWhiteSpace($sanctionedPath)) {
            [void]$sanctioned.Add($sanctionedPath.Replace('/', '\'))
        }
    }

    $flaglessText = New-Object System.Collections.Generic.List[string]
    $parseFailures = New-Object System.Collections.Generic.List[string]
    foreach ($candidateFile in $candidateFiles) {
        $relativePath = $candidateFile.FullName.Substring($resolvedRoot.Length).TrimStart('\', '/').Replace('/', '\')
        if ($sanctioned.Contains($relativePath)) { continue }
        $candidateParsed = Get-BRAVOCutoverGateParsedSource -Path $candidateFile.FullName
        $candidateParseErrors = $candidateParsed.Errors
        $candidateAst = $candidateParsed.Ast
        if ($candidateParseErrors -and $candidateParseErrors.Count -gt 0) {
            [void]$parseFailures.Add("$relativePath ($($candidateParseErrors[0].Message))")
            continue
        }
        $stringLiterals = @($candidateAst.FindAll({
                    param($astNode)
                    ($astNode -is [System.Management.Automation.Language.StringConstantExpressionAst]) -or
                    ($astNode -is [System.Management.Automation.Language.ExpandableStringExpressionAst])
                }, $true))
        foreach ($stringLiteral in $stringLiterals) {
            $literalText = [string]$stringLiteral.Value
            foreach ($loaderTextMatch in [regex]::Matches($literalText, '(?i)Import-BravoConfiguration[ \t]+[-`]')) {
                # Логічний рядок команди: до першого \n, перед яким немає backtick.
                $logicalLineEnd = $loaderTextMatch.Index
                while ($logicalLineEnd -lt $literalText.Length) {
                    $newlineIndex = $literalText.IndexOf("`n", $logicalLineEnd)
                    if ($newlineIndex -lt 0) { $logicalLineEnd = $literalText.Length; break }
                    $beforeNewline = $literalText.Substring($loaderTextMatch.Index, $newlineIndex - $loaderTextMatch.Index).TrimEnd("`r")
                    if ($beforeNewline.EndsWith('`')) { $logicalLineEnd = $newlineIndex + 1; continue }
                    $logicalLineEnd = $newlineIndex
                    break
                }
                $commandText = $literalText.Substring($loaderTextMatch.Index, $logicalLineEnd - $loaderTextMatch.Index)
                $flagMatch = [regex]::Match($commandText, '(?i)-DisallowLegacyPrimaryAutoDetect(?<arg>:\s*\S+)?')
                $flagBound = $flagMatch.Success -and -not (
                    $flagMatch.Groups['arg'].Success -and $flagMatch.Groups['arg'].Value -match '^:\s*\$?(false|0)\s*$')
                if (-not $flagBound) {
                    [void]$flaglessText.Add($relativePath + ':' + $stringLiteral.Extent.StartLineNumber)
                }
            }
        }
    }

    $failures = New-Object System.Collections.Generic.List[string]
    if ($parseFailures.Count -gt 0) {
        [void]$failures.Add(
            'Гейт GENERATED_LOADER_CALL_TEXT (issue #320): не вдалося розібрати AST ' + $parseFailures.Count +
            ' файл(ів) - довести відсутність generated-виклику loader-а без прапорця неможливо: ' +
            ([string]::Join(', ', $parseFailures))
        )
    }
    if ($flaglessText.Count -gt 0) {
        [void]$failures.Add(
            'Гейт GENERATED_LOADER_CALL_TEXT (issue #320): ' + $flaglessText.Count +
            ' рядковий(і) літерал(и) містять виклик Import-BravoConfiguration без -DisallowLegacyPrimaryAutoDetect у тому самому ' +
            'логічному рядку команди (це текст дочірнього скрипта, який виконає інший процес: auto-derived legacy BRAVO.config поруч ' +
            'виконався б поза гейтом B7; AST-гейти AUTOEXEC і CALLER_COMPLETENESS такий текст не бачать): ' +
            ([string]::Join(', ', $flaglessText))
        )
    }

    return [pscustomobject]@{
        Passed        = ($failures.Count -eq 0)
        Failures      = @($failures.ToArray())
        FlaglessText  = @($flaglessText.ToArray())
        ParseFailures = @($parseFailures.ToArray())
    }
}

function Test-BRAVOConfigV2CutoverGates {
    <#
        Публічний вхід гейтів: відкриває memo розбору на час ОДНОГО виклику
        (див. Get-BRAVOCutoverGateParsedSource) і гарантовано скидає її.
        Сам перелік і результат гейтів — у Invoke-BRAVOConfigV2CutoverGatesCore.
    #>
    param(
        [Parameter(Mandatory = $true)][string]$Root,
        [string[]]$ProductionEntryPointRelativePath = (Get-BRAVOProductionEntryPointRelativePath)
    )

    $previousParseMemo = $script:BRAVOCutoverGateParseMemo
    $script:BRAVOCutoverGateParseMemo = New-Object 'System.Collections.Generic.Dictionary[string,object]' ([StringComparer]::OrdinalIgnoreCase)
    try {
        return (Invoke-BRAVOConfigV2CutoverGatesCore -Root $Root -ProductionEntryPointRelativePath $ProductionEntryPointRelativePath)
    } finally {
        $script:BRAVOCutoverGateParseMemo = $previousParseMemo
    }
}

function Invoke-BRAVOConfigV2CutoverGatesCore {
    <#
        -Root: staging-каталог (release-build) або checked-out repo tree
        (PR-check) — обидва гейти читають лише відносні шляхи нижче.

        Повертає [pscustomobject]@{ Passed; Failures } — НЕ кидає виняток:
        викликач вирішує (release-build — throw на першу невдачу,
        зберігаючи попередній текст повідомлень; PR-job — надрукувати
        ВСІ невдачі одразу й вийти з ненульовим кодом).
    #>
    param(
        [Parameter(Mandatory = $true)][string]$Root,
        [string[]]$ProductionEntryPointRelativePath = (Get-BRAVOProductionEntryPointRelativePath)
    )

    $failures = New-Object System.Collections.Generic.List[string]

    # --- Гейт 1: LEGACY_CONFIG_REMOVED ---
    if (Test-Path -LiteralPath (Join-Path $Root 'BRAVO.config') -PathType Leaf) {
        [void]$failures.Add(
            'Гейт LEGACY_CONFIG_REMOVED (issue #216, B4-2): BRAVO.config неочікувано присутній у комплекті — файл мав бути прибраний з git tracking.'
        )
    }

    # --- Гейт 2: LEGACY_CONFIG_AUTOEXEC ---
    $autoExecMissing = New-Object System.Collections.Generic.List[string]
    foreach ($relativeGuardTarget in $ProductionEntryPointRelativePath) {
        $guardTargetPath = Join-Path $Root $relativeGuardTarget
        if (-not (Test-Path -LiteralPath $guardTargetPath -PathType Leaf)) {
            [void]$failures.Add(
                "Гейт LEGACY_CONFIG_AUTOEXEC (issue #216): production entrypoint '$relativeGuardTarget' відсутній у комплекті."
            )
            continue
        }
        $guardTargetText = Get-Content -LiteralPath $guardTargetPath -Raw -Encoding UTF8
        # R2: спершу знаходимо саму появу прапорця біля Import-BravoConfiguration
        # (та сама межа пошуку — 400 символів), потім окремо перевіряємо, чи
        # прапорець явно прив'язаний до негативного значення ($false/0) —
        # текстова присутність назви прапорця сама по собі більше не
        # достатня для PASS.
        $flagMatch = [regex]::Match(
            $guardTargetText,
            '(?s)Import-BravoConfiguration.{0,400}?-DisallowLegacyPrimaryAutoDetect(\s*:\s*(?<binding>\$?\w+))?'
        )
        $explicitlyDisabled = $flagMatch.Success -and
            $flagMatch.Groups['binding'].Success -and
            $flagMatch.Groups['binding'].Value -match '^\$?(false|0)$'
        if (-not $flagMatch.Success -or $explicitlyDisabled) {
            [void]$autoExecMissing.Add($relativeGuardTarget)
        }
    }
    if ($autoExecMissing.Count -gt 0) {
        [void]$failures.Add(
            'LEGACY_CONFIG_AUTOEXEC (issue #216): у комплекті ' + $autoExecMissing.Count +
            ' production entrypoint(и) викликають Import-BravoConfiguration БЕЗ ефективного -DisallowLegacyPrimaryAutoDetect ' +
            '(прапорець відсутній або явно прив''язаний до $false/0) — довільний BRAVO.config, підкладений поруч без наміру оператора, знову виконувався б автоматично: ' +
            ([string]::Join(', ', $autoExecMissing.ToArray()))
        )
    }

    # --- Гейт 3: LEGACY_READER_ISOLATION (issue #216, Phase 11 п.11) ---
    # Import-BravoConfiguration (BRAVO_CONFIG_LOADER.ps1) сама викликає
    # legacy-рідер лише під -DisallowLegacyPrimaryAutoDetect-guard'ом (гейт 2
    # вище доводить, що guard увімкнено скрізь). Але той guard нічого не
    # каже про файл, який обходить публічну Import-BravoConfiguration і
    # звертається до рідера НАПРЯМУ — тому потрібен окремий гейт: жоден файл
    # під modules\ чи серед кореневих BRAVO_*.ps1-скриптів, окрім самого
    # канонічного визначення, не сміє згадувати ці дві функції. Migration-only
    # інструментарій під deploy\ (deploy\Get-BRAVOConfigSiteDelta.ps1 і т.п.)
    # свідомо поза обсягом цього гейту — Issue #216 Phase 6 санкціонує йому
    # прямий доступ до legacy-шару, і BRAVO_SELF_TEST.Configuration.ps1 вже
    # окремо доводить, що той інструмент читає через канонічний
    # Read-BRAVOLegacyPrimaryRawOverrides, а не власну реалізацію.
    #
    # R3 (issue #216, gate-review): текстовий `.IndexOf` бачить кожну
    # ТЕКСТОВУ появу імені функції — включно з коментарями/help-текстом/
    # рядковими літералами у fixture-даних self-test-ів (сам блоковий
    # allowlist для BRAVO_SELF_TEST.ps1 у попередній версії був прямим
    # доказом цього false-positive класу) — і водночас пропустив би
    # реальний виклик через `& $variable`/aliasing. Замість текстового
    # пошуку розбираємо файл через PowerShell AST і зіставляємо лише
    # СПРАВЖНІ виклики команд (CommandAst.GetCommandName()) — коментар чи
    # рядковий літерал з тим самим текстом більше не породжує FAIL, а
    # окремий file-level allowlist для test-харнесу більше не потрібен.
    $legacyReaderFunctionNames = @(
        'Import-BravoLegacyPrimaryConfiguration',
        'Read-BRAVOLegacyPrimaryRawOverrides'
    )
    # R3 (issue #216, gate-review): ci\New-BRAVOReleaseArtifact.ps1 (коментар
    # біля рядка 200) уже документує канонічний перелік migration/deploy-
    # інструментів, чия ЗАЯВЛЕНА мета — читати РЕАЛЬНИЙ встановлений
    # BRAVO.config/legacy-шар (Issue #216 Phase 6 санкціонує це для
    # deploy\Get-BRAVOConfigSiteDelta.ps1 зокрема). Гейт LEGACY_READER_ISOLATION
    # мусить узгоджено виключати той самий перелік — інакше той самий
    # інструмент, що вже офіційно поза гейтом AUTOEXEC, міг би несподівано
    # провалити ЦЕЙ гейт, щойно виконає свою санкціоновану роботу.
    # R5 (issue #216, gate-review): BRAVO_CONFIG_LOADER.ps1 УМИСНО прибрано
    # з цього повного file-level allowlist — на відміну від migration-
    # інструментів нижче (чия ЗАЯВЛЕНА мета — весь файл читати legacy-шар
    # без guard'у), цей файл — канонічний ВЛАСНИК guard'у: повне
    # виключення ховало б МАЙБУТНІЙ негвардований виклик десь-інде в
    # тому самому файлі. Замість цього файл сканується як усі інші, але
    # звіряється проти точного переліку санкціонованих пар (викликана
    # функція -> функція-викликач) нижче — $legacyReaderSanctionedCallSitePairs.
    $legacyReaderAllowedRelativePaths = @(
        'BRAVO_CONFIG_INTEGRATE.ps1',
        'deploy\Get-BRAVOConfigSiteDelta.ps1',
        'deploy\Compare-BRAVOConfigEffectiveSnapshot.ps1',
        'deploy\Start-BRAVOConfigV2Pilot.ps1',
        'deploy\New-BRAVOConfigV2PilotArtifact.ps1',
        'deploy\BRAVOConfigV2Pilot.Runtime.ps1',
        'deploy\Update-BRAVOServer.ps1'
    )
    # R5: точні два реальні внутрішні виклики в BRAVO_CONFIG_LOADER.ps1 —
    # Import-BravoLegacyPrimaryConfiguration викликає
    # Read-BRAVOLegacyPrimaryRawOverrides (винесення в окрему функцію), і
    # Import-BravoConfiguration викликає Import-BravoLegacyPrimaryConfiguration
    # під $legacyConfigFileExists-guard'ом (гейт 2 вище доводить, що
    # -DisallowLegacyPrimaryAutoDetect увімкнено скрізь). Будь-який ІНШИЙ
    # виклик цих двох функцій — навіть у самому BRAVO_CONFIG_LOADER.ps1 —
    # не санкціонований і мусить провалювати гейт.
    $legacyReaderSanctionedCallSitePairs = @{
        'Read-BRAVOLegacyPrimaryRawOverrides'    = 'Import-BravoLegacyPrimaryConfiguration'
        'Import-BravoLegacyPrimaryConfiguration' = 'Import-BravoConfiguration'
    }

    # R9 (issue #216, gate-review): VariablePath.UserPath включає scope-
    # префікс (`script:`, `global:`, `local:`, `private:`) як частину
    # рядка — `$script:reader` і `$reader`, попри те що PowerShell
    # резолвить друге з батьківського scope до того самого значення,
    # порівнювались як РІЗНІ імена. Знімаємо відомий scope-префікс перед
    # порівнянням.
    function Get-BRAVOAstNormalizedVariableName {
        param([string]$UserPath)
        foreach ($scopePrefix in @('script:', 'global:', 'local:', 'private:', 'using:')) {
            if ($UserPath.StartsWith($scopePrefix, [StringComparison]::OrdinalIgnoreCase)) {
                return $UserPath.Substring($scopePrefix.Length)
            }
        }
        return $UserPath
    }

    # #239 (рев'ю PR #497, F1/F2): значення-літерал може бути обгорнуте в
    # константні обгортки - `('Read-...')`, `[string]'Read-...'`,
    # `[string]('Read-...')` (вкладені довільно). Розгортається БУДЬ-ЯКИЙ каст
    # (ConvertExpressionAst) незалежно від типу, а не лише такі, що зберігають
    # значення: це свідомо консервативно (краще зайве спрацювання, ніж обхід).
    # Єдина спільна реалізація розгортання для присвоєнь змінним (R4) і
    # значення Set-Alias/New-Alias. Розгортаються ЛИШЕ ParenExpressionAst,
    # PipelineAst із одним CommandExpressionAst, CommandExpressionAst і
    # ConvertExpressionAst (каст); підвирази `$()`, scriptblock-и,
    # конвеєри з кількох елементів не розгортаються (див. R9).
    # Повертає StringConstantExpressionAst або $null.
    function Get-BRAVOAstConstantStringLiteral {
        param($AstNode)
        $current = $AstNode
        while ($current) {
            if ($current -is [System.Management.Automation.Language.StringConstantExpressionAst]) {
                return $current
            }
            # #239 (рев'ю PR #497, F1): на PS 5.1 "Read-..." у подвійних лапках без
            # $-розширень парситься як StringConstantExpressionAst (перевірено); захисна
            # гілка: Expandable без вкладених виразів теж константа (споживачі читають .Value).
            # З вкладеними виразами ("$x") лишається неконстантною.
            if ($current -is [System.Management.Automation.Language.ExpandableStringExpressionAst]) {
                if ($current.NestedExpressions.Count -eq 0) { return $current }
                return $null
            }
            if ($current -is [System.Management.Automation.Language.ParenExpressionAst]) {
                $current = $current.Pipeline
            } elseif ($current -is [System.Management.Automation.Language.PipelineAst]) {
                if ($current.PipelineElements.Count -ne 1) { return $null }
                $current = $current.PipelineElements[0]
            } elseif ($current -is [System.Management.Automation.Language.CommandExpressionAst]) {
                $current = $current.Expression
            } elseif ($current -is [System.Management.Automation.Language.ConvertExpressionAst]) {
                $current = $current.Child
            } else {
                return $null
            }
        }
        return $null
    }

    # #239 (рев'ю PR #497, G1/G2): єдине розв'язання цілі команди для обох
    # проходів (визначення аліасів і виклики). GetCommandName() повертає null,
    # коли ціль - дужки/лапки/каст. Повертає @{ Name; Variable }: Name -
    # константне ім'я (в т.ч. з дужок, лапок, кастів), Variable -
    # VariableExpressionAst після розгортання дужок і кастів (`& ($cmd)`,
    # `& ([string]$cmd)`); обидва $null, якщо ціль неконстантна й не змінна.
    function Get-BRAVOAstResolvedCommandTarget {
        param($CommandAst)
        $resolvedName = $CommandAst.GetCommandName()
        $resolvedVariable = $null
        if ([string]::IsNullOrEmpty($resolvedName)) {
            $resolvedName = $null
            $first = $CommandAst.CommandElements | Select-Object -First 1
            if ($first -is [System.Management.Automation.Language.VariableExpressionAst]) {
                $resolvedVariable = $first
            } elseif ($first) {
                $literal = Get-BRAVOAstConstantStringLiteral -AstNode $first
                if ($literal) {
                    $resolvedName = $literal.Value
                } elseif ($first -is [System.Management.Automation.Language.ParenExpressionAst] -or
                          $first -is [System.Management.Automation.Language.ConvertExpressionAst]) {
                    $walk = $first
                    while ($walk) {
                        if ($walk -is [System.Management.Automation.Language.VariableExpressionAst]) { $resolvedVariable = $walk; break }
                        if ($walk -is [System.Management.Automation.Language.ParenExpressionAst]) { $walk = $walk.Pipeline }
                        elseif ($walk -is [System.Management.Automation.Language.PipelineAst] -and $walk.PipelineElements.Count -eq 1) { $walk = $walk.PipelineElements[0] }
                        elseif ($walk -is [System.Management.Automation.Language.CommandExpressionAst]) { $walk = $walk.Expression }
                        elseif ($walk -is [System.Management.Automation.Language.ConvertExpressionAst]) { $walk = $walk.Child }
                        else { $walk = $null }
                    }
                }
            }
        }
        return [pscustomobject]@{ Name = $resolvedName; Variable = $resolvedVariable }
    }

    function Get-BRAVOAstEnclosingFunctionName {
        param($AstNode)
        $current = $AstNode.Parent
        while ($current) {
            if ($current -is [System.Management.Automation.Language.FunctionDefinitionAst]) {
                return $current.Name
            }
            $current = $current.Parent
        }
        return $null
    }

    function Get-BRAVOAstEnclosingScriptBlock {
        param($AstNode)
        $current = $AstNode.Parent
        while ($current -and -not ($current -is [System.Management.Automation.Language.ScriptBlockAst])) {
            $current = $current.Parent
        }
        return $current
    }

    # R6 (issue #216, gate-review): PowerShell лексично резолвить змінну
    # НЕ лише в тому самому ScriptBlockAst, а й у ВСІХ охоплюючих (parent)
    # scope — `$reader = '...'` на рівні модуля/скрипта й подальший
    # `& $reader` всередині вкладеної функції реально виконує рідер, хоча
    # це РІЗНІ ScriptBlockAst-об'єкти. Повертаємо весь ланцюжок
    # охоплюючих ScriptBlockAst від найглибшого (сам вузол) до
    # найзовнішнього (корінь файлу), щоб зіставлення могло перевірити
    # кожен рівень.
    function Get-BRAVOAstEnclosingScriptBlockChain {
        param($AstNode)
        $chain = New-Object System.Collections.Generic.List[object]
        $current = Get-BRAVOAstEnclosingScriptBlock -AstNode $AstNode
        while ($current) {
            [void]$chain.Add($current)
            $current = Get-BRAVOAstEnclosingScriptBlock -AstNode $current
        }
        return $chain
    }

    # #239 (прогалини 2 і 5): фіксована структурна перевірка (pin) форми
    # канонічного guard'а в BRAVO_CONFIG_LOADER.ps1 — правила R2-R6 нижче.
    # Це НЕ аналіз control-flow/dataflow: лише точний візерунок AST, який
    # має мати канонічний завантажувач; будь-який рефакторинг форми провалює
    # гейт (fail closed).
    function Get-BRAVOAstSoleExpression {
        param($PipelineNode)
        # Права частина присвоєння на PS 5.1 може бути як PipelineAst з одним
        # CommandExpressionAst, так і самим CommandExpressionAst.
        $soleElement = $PipelineNode
        if ($PipelineNode -is [System.Management.Automation.Language.PipelineAst]) {
            if ($PipelineNode.PipelineElements.Count -ne 1) { return $null }
            $soleElement = $PipelineNode.PipelineElements[0]
        }
        if ($soleElement -isnot [System.Management.Automation.Language.CommandExpressionAst]) { return $null }
        if ($soleElement.Redirections.Count -ne 0) { return $null }
        return $soleElement.Expression
    }

    function Test-BRAVOAstUnqualifiedVariable {
        param($AstNode, [string]$Name)
        return (($AstNode -is [System.Management.Automation.Language.VariableExpressionAst]) -and
            $AstNode.VariablePath.IsUnqualified -and
            ($AstNode.VariablePath.UserPath -ieq $Name))
    }

    function Test-BRAVOAstNotOfUnqualifiedVariable {
        param($AstNode, [string]$Name)
        if ($AstNode -isnot [System.Management.Automation.Language.UnaryExpressionAst]) { return $false }
        if ($AstNode.TokenKind -ne [System.Management.Automation.Language.TokenKind]::Not -and
            $AstNode.TokenKind -ne [System.Management.Automation.Language.TokenKind]::Exclaim) { return $false }
        return (Test-BRAVOAstUnqualifiedVariable -AstNode $AstNode.Child -Name $Name)
    }

    # Плаский список операндів ланцюга -and (лише BinaryExpressionAst з
    # TokenKind.And; дужки не розгортаються).
    function Add-BRAVOAstAndOperands {
        param($AstNode, $Operands)
        if (($AstNode -is [System.Management.Automation.Language.BinaryExpressionAst]) -and
            $AstNode.Operator -eq [System.Management.Automation.Language.TokenKind]::And) {
            Add-BRAVOAstAndOperands -AstNode $AstNode.Left -Operands $Operands
            Add-BRAVOAstAndOperands -AstNode $AstNode.Right -Operands $Operands
        } else {
            [void]$Operands.Add($AstNode)
        }
    }

    # Розгортає AttributedExpressionAst/ConvertExpressionAst до цільового виразу.
    function Resolve-BRAVOAstAssignmentTarget {
        param($AstNode)
        $target = $AstNode
        while ($target -is [System.Management.Automation.Language.AttributedExpressionAst] -or
               $target -is [System.Management.Automation.Language.ConvertExpressionAst]) {
            $target = $target.Child
        }
        return $target
    }

    # Додає до $Sink усі VariableExpressionAst-цілі присвоєння (включно з
    # багатоцільовим `$a, $b = ...` та дужками).
    function Add-BRAVOAstAssignmentTargetVariables {
        param($AstNode, $Sink)
        $target = Resolve-BRAVOAstAssignmentTarget -AstNode $AstNode
        if ($target -is [System.Management.Automation.Language.ArrayLiteralAst]) {
            foreach ($element in $target.Elements) {
                Add-BRAVOAstAssignmentTargetVariables -AstNode $element -Sink $Sink
            }
        } elseif ($target -is [System.Management.Automation.Language.ParenExpressionAst]) {
            $inner = Get-BRAVOAstSoleExpression -PipelineNode $target.Pipeline
            if ($inner) { Add-BRAVOAstAssignmentTargetVariables -AstNode $inner -Sink $Sink }
        } elseif ($target -is [System.Management.Automation.Language.VariableExpressionAst]) {
            [void]$Sink.Add($target)
        }
    }

    function Get-BRAVOAstAssignmentsToVariable {
        param($ScopeAst, [string]$VariableName)
        $found = New-Object System.Collections.Generic.List[object]
        $allAssignments = $ScopeAst.FindAll(
            { param($astNode) $astNode -is [System.Management.Automation.Language.AssignmentStatementAst] },
            $true
        )
        foreach ($assignment in $allAssignments) {
            $targetVariables = New-Object System.Collections.Generic.List[object]
            Add-BRAVOAstAssignmentTargetVariables -AstNode $assignment.Left -Sink $targetVariables
            foreach ($targetVariable in $targetVariables) {
                $targetName = Get-BRAVOAstNormalizedVariableName -UserPath $targetVariable.VariablePath.UserPath
                if ($targetName -ieq $VariableName) { [void]$found.Add($assignment) }
            }
        }
        return ,$found
    }

    # Єдине присвоєння верхнього рівня тіла функції простим `=`; повертає
    # @{ Assignment; Reason } (Assignment = $null, якщо перевірка не пройшла).
    function Get-BRAVOAstSoleTopLevelAssignment {
        param($FunctionAst, [string]$VariableName)
        $assignments = Get-BRAVOAstAssignmentsToVariable -ScopeAst $FunctionAst -VariableName $VariableName
        if ($assignments.Count -ne 1) {
            return [pscustomobject]@{ Assignment = $null; Reason = "присвоєнь `$$VariableName у функції $($assignments.Count), очікується рівно 1" }
        }
        $only = $assignments[0]
        if ($only.Operator -ne [System.Management.Automation.Language.TokenKind]::Equals) {
            return [pscustomobject]@{ Assignment = $null; Reason = "присвоєння `$$VariableName не простим '='" }
        }
        $onlyTarget = Resolve-BRAVOAstAssignmentTarget -AstNode $only.Left
        if (($onlyTarget -isnot [System.Management.Automation.Language.VariableExpressionAst])) {
            return [pscustomobject]@{ Assignment = $null; Reason = "присвоєння `$$VariableName багатоцільове (не одиночна змінна)" }
        }
        if (-not $onlyTarget.VariablePath.IsUnqualified) {
            return [pscustomobject]@{ Assignment = $null; Reason = "присвоєння `$$VariableName з кваліфікатором scope" }
        }
        # Ціль мусить бути голою змінною: обмеження типу чи атрибут на цілі
        # (`[string]$x = ...`) змінює семантику значення (рядок 'False' у
        # `if` істинний), тому будь-яке ConvertExpressionAst/AttributedExpressionAst
        # на цілі провалює pin (fail closed, включно з [bool]).
        if ($only.Left -isnot [System.Management.Automation.Language.VariableExpressionAst]) {
            return [pscustomobject]@{ Assignment = $null; Reason = "присвоєння `$$VariableName з обмеженням типу чи атрибутом на цілі" }
        }
        if (($only.Parent -isnot [System.Management.Automation.Language.NamedBlockAst]) -or
            -not [object]::ReferenceEquals($only.Parent.Parent, $FunctionAst.Body)) {
            return [pscustomobject]@{ Assignment = $null; Reason = "присвоєння `$$VariableName не на верхньому рівні тіла функції" }
        }
        return [pscustomobject]@{ Assignment = $only; Reason = $null }
    }

    # R2-R6: структурний pin виклику Import-BravoLegacyPrimaryConfiguration
    # у Import-BravoConfiguration. Повертає список причин (порожній = чисто).
    function Get-BRAVOLegacyPrimaryGuardPinReasons {
        param($CallAst)
        $reasons = New-Object System.Collections.Generic.List[string]
        $guardIf = $null
        $child = $CallAst
        $walk = $CallAst.Parent
        while ($walk -and $walk -isnot [System.Management.Automation.Language.ScriptBlockAst]) {
            if ($walk -is [System.Management.Automation.Language.IfStatementAst]) {
                foreach ($clause in $walk.Clauses) {
                    if (-not [object]::ReferenceEquals($clause.Item2, $child)) { continue }
                    $conditionExpression = Get-BRAVOAstSoleExpression -PipelineNode $clause.Item1
                    if (Test-BRAVOAstUnqualifiedVariable -AstNode $conditionExpression -Name 'legacyConfigFileExists') {
                        if (-not $guardIf) { $guardIf = $walk }
                    }
                }
            }
            $child = $walk
            $walk = $walk.Parent
        }
        $functionAst = $null
        if ($walk -and ($walk.Parent -is [System.Management.Automation.Language.FunctionDefinitionAst])) {
            $functionAst = $walk.Parent
        } else {
            $functionAst = $CallAst.Parent
            while ($functionAst -and $functionAst -isnot [System.Management.Automation.Language.FunctionDefinitionAst]) {
                $functionAst = $functionAst.Parent
            }
            $guardIf = $null
        }
        if (-not $guardIf) {
            [void]$reasons.Add('R2: виклик Import-BravoLegacyPrimaryConfiguration не стоїть безпосередньо в гілці if ($legacyConfigFileExists) { ... } (else/elseif/інша умова/поза if/в умові/у вкладеному scriptblock) — guard не доведено')
        }
        if (-not $functionAst) {
            [void]$reasons.Add('R2: не знайдено охоплюючу функцію виклику — pin R3-R6 неможливий')
            return ,$reasons
        }

        # R3: $legacyConfigFileExists.
        $existsPin = Get-BRAVOAstSoleTopLevelAssignment -FunctionAst $functionAst -VariableName 'legacyConfigFileExists'
        $existsAssignment = $existsPin.Assignment
        if (-not $existsAssignment) {
            [void]$reasons.Add("R3: $($existsPin.Reason)")
        } elseif ($guardIf -and $existsAssignment.Extent.StartOffset -ge $guardIf.Extent.StartOffset) {
            [void]$reasons.Add('R3: присвоєння $legacyConfigFileExists стоїть не перед guard-if')
        }

        # R4: RHS містить -not $legacyPrimaryAutoDetectBlocked серед операндів -and.
        if ($existsAssignment) {
            $existsOperands = New-Object System.Collections.Generic.List[object]
            $existsExpression = Get-BRAVOAstSoleExpression -PipelineNode $existsAssignment.Right
            if ($existsExpression) { Add-BRAVOAstAndOperands -AstNode $existsExpression -Operands $existsOperands }
            $hasBlockedNegation = $false
            foreach ($existsOperand in $existsOperands) {
                if (Test-BRAVOAstNotOfUnqualifiedVariable -AstNode $existsOperand -Name 'legacyPrimaryAutoDetectBlocked') { $hasBlockedNegation = $true }
            }
            if (-not $hasBlockedNegation) {
                [void]$reasons.Add('R4: значення $legacyConfigFileExists не містить -not $legacyPrimaryAutoDetectBlocked серед операндів ланцюга -and')
            }
        }

        # R5: $legacyPrimaryAutoDetectBlocked.
        $blockedPin = Get-BRAVOAstSoleTopLevelAssignment -FunctionAst $functionAst -VariableName 'legacyPrimaryAutoDetectBlocked'
        $blockedAssignment = $blockedPin.Assignment
        if (-not $blockedAssignment) {
            [void]$reasons.Add("R5: $($blockedPin.Reason)")
        } else {
            if ($existsAssignment -and $blockedAssignment.Extent.StartOffset -ge $existsAssignment.Extent.StartOffset) {
                [void]$reasons.Add('R5: присвоєння $legacyPrimaryAutoDetectBlocked стоїть не перед присвоєнням $legacyConfigFileExists')
            }
            $blockedOperands = New-Object System.Collections.Generic.List[object]
            $blockedExpression = Get-BRAVOAstSoleExpression -PipelineNode $blockedAssignment.Right
            if ($blockedExpression) { Add-BRAVOAstAndOperands -AstNode $blockedExpression -Operands $blockedOperands }
            $seenDisallow = 0
            $seenOnDisk = 0
            $seenNotExplicit = 0
            $seenOther = 0
            foreach ($blockedOperand in $blockedOperands) {
                $disallowCandidate = $blockedOperand
                if ($blockedOperand -is [System.Management.Automation.Language.ConvertExpressionAst] -and
                    ($blockedOperand.Type.TypeName.FullName -ieq 'bool' -or $blockedOperand.Type.TypeName.FullName -ieq 'System.Boolean')) {
                    $disallowCandidate = $blockedOperand.Child
                }
                if (Test-BRAVOAstUnqualifiedVariable -AstNode $disallowCandidate -Name 'DisallowLegacyPrimaryAutoDetect') { $seenDisallow++ }
                elseif (Test-BRAVOAstUnqualifiedVariable -AstNode $blockedOperand -Name 'legacyConfigFileExistsOnDisk') { $seenOnDisk++ }
                elseif (Test-BRAVOAstNotOfUnqualifiedVariable -AstNode $blockedOperand -Name 'configPathWasExplicit') { $seenNotExplicit++ }
                else { $seenOther++ }
            }
            if ($blockedOperands.Count -ne 3 -or $seenDisallow -ne 1 -or $seenOnDisk -ne 1 -or $seenNotExplicit -ne 1 -or $seenOther -ne 0) {
                [void]$reasons.Add('R5: значення $legacyPrimaryAutoDetectBlocked має бути рівно трьома операндами -and: [bool]$DisallowLegacyPrimaryAutoDetect, $legacyConfigFileExistsOnDisk, -not $configPathWasExplicit')
            }
        }

        # R6: параметр -DisallowLegacyPrimaryAutoDetect — [switch] без присвоєнь.
        $disallowParameter = $null
        if ($functionAst.Body.ParamBlock) {
            foreach ($parameterAst in $functionAst.Body.ParamBlock.Parameters) {
                if ($parameterAst.Name.VariablePath.UserPath -ieq 'DisallowLegacyPrimaryAutoDetect') { $disallowParameter = $parameterAst }
            }
        }
        if (-not $disallowParameter) {
            [void]$reasons.Add('R6: у param-блоці функції немає параметра DisallowLegacyPrimaryAutoDetect')
        } elseif ($disallowParameter.StaticType -ne [System.Management.Automation.SwitchParameter]) {
            [void]$reasons.Add('R6: параметр DisallowLegacyPrimaryAutoDetect не має типу [switch]')
        }
        $disallowAssignments = Get-BRAVOAstAssignmentsToVariable -ScopeAst $functionAst -VariableName 'DisallowLegacyPrimaryAutoDetect'
        if ($disallowAssignments.Count -ne 0) {
            [void]$reasons.Add('R6: параметр DisallowLegacyPrimaryAutoDetect перепризначається у функції')
        }
        return ,$reasons
    }
    # R2 (issue #216, gate-review): попередня версія обмежувалась modules\ і
    # лише 14 AUTOEXEC-цілями (Get-BRAVOProductionEntryPointRelativePath), що
    # пропускало кореневі тонкі entrypoint-обгортки поза цим списком (напр.
    # BRAVO_ARCHIV.ps1, BRAVO_HEALTH.ps1, BRAVO_MAINTENANCE.ps1,
    # BRAVO_DATA_RESTORE.ps1, BRAVO_CONFIGURATOR.ps1) — усі кореневі
    # BRAVO_*.ps1-скрипти є production/operator-поверхнею репозиторію
    # (архітектурна політика docs/engineering/architecture.md), тому скануються всі, не
    # лише підмножина з AUTOEXEC-переліку.
    # R3 (issue #216, gate-review): deploy\ раніше не сканувався ЗОВСІМ —
    # додано, щоб deploy\Install-BRAVOServer.ps1 та інші не-migration
    # скрипти цього каталогу теж підлягали ізоляції.
    $legacyReaderRootEntryScripts = @(Get-ChildItem -LiteralPath $Root -File -Filter 'BRAVO_*.ps1' -ErrorAction SilentlyContinue) |
        ForEach-Object { $_.Name }
    $legacyReaderScanTargets = @('modules', 'deploy') + $ProductionEntryPointRelativePath + $legacyReaderRootEntryScripts
    $legacyReaderViolations = New-Object System.Collections.Generic.List[string]
    $legacyReaderScannedRelativePaths = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    $resolvedRootPathItem = Get-Item -LiteralPath $Root
    foreach ($scanTargetRelativePath in $legacyReaderScanTargets) {
        $scanTargetPath = Join-Path $Root $scanTargetRelativePath
        $scanTargetFiles = @()
        if (Test-Path -LiteralPath $scanTargetPath -PathType Container) {
            # R3: `-Include` разом із `-LiteralPath` на Windows PowerShell 5.1
            # ненадійний (відомий gotcha — фільтр мовчки ігнорується), тому
            # розширення відфільтровано вручну після перерахування файлів.
            $scanTargetFiles = @(Get-ChildItem -LiteralPath $scanTargetPath -Recurse -File |
                Where-Object { $_.Extension -eq '.ps1' -or $_.Extension -eq '.psm1' })
        } elseif (Test-Path -LiteralPath $scanTargetPath -PathType Leaf) {
            $scanTargetFiles = @(Get-Item -LiteralPath $scanTargetPath)
        }
        foreach ($scanTargetFile in $scanTargetFiles) {
            $fileRelativePath = $scanTargetFile.FullName.Substring($resolvedRootPathItem.FullName.Length).TrimStart('\', '/')
            if (-not $legacyReaderScannedRelativePaths.Add($fileRelativePath)) {
                continue
            }
            if ($legacyReaderAllowedRelativePaths -contains $fileRelativePath) {
                continue
            }
            $legacyReaderParsed = Get-BRAVOCutoverGateParsedSource -Path $scanTargetFile.FullName
            $legacyReaderParseErrors = $legacyReaderParsed.Errors
            $legacyReaderFileAst = $legacyReaderParsed.Ast
            if ($legacyReaderParseErrors -and $legacyReaderParseErrors.Count -gt 0) {
                # Fail closed: незрозумілий для парсера файл не можна довести
                # безпечним — гейт відмовляє явно, а не мовчки пропускає скан.
                [void]$legacyReaderViolations.Add(
                    "$fileRelativePath (не вдалося розібрати AST для перевірки LEGACY_READER_ISOLATION: $($legacyReaderParseErrors[0].Message))"
                )
                continue
            }
            $legacyReaderIsCanonicalLoaderFile = [string]::Equals(
                $fileRelativePath, 'BRAVO_CONFIG_LOADER.ps1', [StringComparison]::OrdinalIgnoreCase
            )

            # R4 (issue #216, gate-review): найпростіша форма непрямого
            # виклику — `$var = 'Read-BRAVOLegacyPrimaryRawOverrides'; & $var`
            # — CommandAst.GetCommandName() повертає null для команди-змінної,
            # тож нижче окремо збираємо ПРОСТІ прямі присвоєння змінної
            # рядковому літералу з іменем рідера в межах цього ж файлу.
            # R5 (issue #216, gate-review): попередня версія тримала лише
            # плаский HashSet імен змінних на весь файл — reassignment тієї
            # самої змінної на щось безпечне ПІСЛЯ підозрілого присвоєння, чи
            # той самий текстовий варіант імені змінної в ІНШІЙ функції,
            # хибно позначались як FAIL. Тепер для кожного присвоєння
            # запам'ятовуємо охоплюючий ScriptBlockAst і текстовий offset, а
            # для кожного виклику через змінну шукаємо НАЙБЛИЖЧЕ ПОПЕРЕДНЄ
            # (за offset) присвоєння ТІЄЇ Ж змінної в межах ТОГО САМОГО
            # ScriptBlockAst (тобто тієї самої функції чи того самого
            # верхньорівневого скрипта) — це не повна dataflow-аналіза
            # (обчислені/конкатеновані імена, значення з параметра чи іншого
            # файлу — поза межами статичного гейту; таке обфускування
            # статичний CI-лінт принципово не може довести безпечно чи
            # небезпечно без повного виконання), лише порядко- й
            # scope-обізнаний найдешевший практичний випадок.
            $legacyReaderAssignmentRecords = New-Object System.Collections.Generic.List[object]
            $legacyReaderAssignmentAsts = $legacyReaderFileAst.FindAll(
                { param($astNode) $astNode -is [System.Management.Automation.Language.AssignmentStatementAst] },
                $true
            )
            foreach ($legacyReaderAssignmentAst in $legacyReaderAssignmentAsts) {
                $assignmentTarget = $legacyReaderAssignmentAst.Left
                $assignmentValueAst = $legacyReaderAssignmentAst.Right
                # #239 (прогалина 8): `[string]$reader = '...'` має ціль-
                # обгортку (ConvertExpressionAst / AttributedExpressionAst
                # з типом чи атрибутами), а не голу VariableExpressionAst;
                # розгортаємо обгортки до самої змінної.
                while ($assignmentTarget -is [System.Management.Automation.Language.AttributedExpressionAst]) {
                    $assignmentTarget = $assignmentTarget.Child
                }
                if ($assignmentTarget -isnot [System.Management.Automation.Language.VariableExpressionAst]) {
                    continue
                }
                # R8 (issue #216, gate-review): складене присвоєння (`+=` і
                # подібні) НЕ замінює значення змінної — воно доповнює
                # попереднє. Записувати його як "нове" значення (в т.ч. як
                # "безпечне" reassignment) хибно перекрило б реально
                # ризикове попереднє присвоєння. Лише простий `=` трактується
                # як повна заміна; складене присвоєння пропускається зі
                # списку записів, тож попередній простий запис лишається
                # найближчим авторитетним значенням.
                if ($legacyReaderAssignmentAst.Operator -ne [System.Management.Automation.Language.TokenKind]::Equals) {
                    continue
                }
                # R5: записуємо значення КОЖНОГО простого присвоєння рядковому
                # літералу (не лише "ризикових") — інакше reassignment на щось
                # безпечне ПІСЛЯ підозрілого присвоєння не мав би запису, і
                # "найближче попереднє" знову знайшло б застаріле ризикове
                # значення замість актуального.
                # R9 (issue #216, gate-review): попередня версія шукала БУДЬ-
                # ЯКИЙ StringConstantExpressionAst у правій частині рекурсивно
                # через FindAll — це заходило й у ВКЛАДЕНІ scriptblock-и:
                # `$cmd = { 'Read-...' }` записувало ризиковий літерал, хоча
                # `& $cmd` реально виконує СКРИПТБЛОК (що лише повертає текст,
                # не викликає команду). "Проста" форма присвоєння тепер
                # визначена якомога вужче: значення розбирає
                # Get-BRAVOAstConstantStringLiteral, що розгортає лише
                # константні обгортки (ParenExpressionAst, PipelineAst з
                # одним елементом, CommandExpressionAst, будь-який каст
                # ConvertExpressionAst) до StringConstantExpressionAst і НЕ
                # заходить у вкладені scriptblock/підвирази `$()` — це не
                # рекурсивний пошук.
                $assignmentValueLiteralAst = Get-BRAVOAstConstantStringLiteral -AstNode $assignmentValueAst
                if (-not $assignmentValueLiteralAst) {
                    continue
                }
                $matchedReaderFunctionName = $null
                foreach ($legacyReaderFunctionName in $legacyReaderFunctionNames) {
                    if ([string]::Equals($assignmentValueLiteralAst.Value, $legacyReaderFunctionName, [StringComparison]::OrdinalIgnoreCase)) {
                        $matchedReaderFunctionName = $legacyReaderFunctionName
                        break
                    }
                }
                [void]$legacyReaderAssignmentRecords.Add([pscustomobject]@{
                    VariableName       = (Get-BRAVOAstNormalizedVariableName -UserPath $assignmentTarget.VariablePath.UserPath)
                    ScriptBlock        = (Get-BRAVOAstEnclosingScriptBlock -AstNode $legacyReaderAssignmentAst)
                    StartOffset        = $legacyReaderAssignmentAst.Extent.StartOffset
                    ReaderFunctionName = $matchedReaderFunctionName
                    LiteralValue       = $assignmentValueLiteralAst.Value
                })
            }

            # R7 (issue #216, gate-review): "той самий callee викликаний із
            # санкціонованого викликача" перевіряє лише ІМ'Я охоплюючої
            # функції, не ідентичність/control-flow конкретного guard'ованого
            # виклику — додатковий, ще не написаний виклик усередині ТІЄЇ Ж
            # санкціонованої функції (напр. поза $legacyConfigFileExists-
            # guard'ом) пройшов би так само непоміченим. Повна перевірка
            # control-flow guard'у статичним AST-гейтом невиправдано складна
            # (довелося б відтворити семантику довільного if/else); натомість
            # — дешева, детерміністична інваріанта: у кожної санкціонованої
            # пари має бути РІВНО ОДИН виклик з відповідного викликача в
            # усьому файлі. Другий (і будь-який подальший) виклик того самого
            # callee з того самого санкціонованого викликача провалює гейт.
            # #239 (прогалини 2 і 5): додатково для канонічного завантажувача
            # діє ФІКСОВАНИЙ структурний pin його форми (R0: нуль викликів
            # провалює гейт; R2-R6: виклик Import-BravoLegacyPrimaryConfiguration
            # стоїть у гілці if ($legacyConfigFileExists), а присвоєння
            # $legacyConfigFileExists/$legacyPrimaryAutoDetectBlocked і
            # параметр -DisallowLegacyPrimaryAutoDetect мають точну форму).
            # Це все ще НЕ control-flow/dataflow-аналіз: зміна форми
            # завантажувача провалює гейт (fail closed), а не доводиться.
            $legacyReaderSanctionedCallSiteHits = New-Object System.Collections.Generic.List[object]

            $legacyReaderCommandAsts = $legacyReaderFileAst.FindAll(
                { param($astNode) $astNode -is [System.Management.Automation.Language.CommandAst] },
                $true
            )
            # #239 (прогалина 3): `Set-Alias`/`New-Alias` із значенням-
            # рідером і подальший виклик через ім'я аліаса. Збираємо імена
            # аліасів файлу (без урахування порядку й scope - свідомо
            # консервативно: будь-який виклик цього імені у файлі вважається
            # викликом рідера). Ланцюги аліасів, значення зі змінної, splatting
            # і Set-Item Alias: - відомі обмеження (матриця, #239).
            $legacyReaderAliasNames = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
            foreach ($legacyReaderAliasCommandAst in $legacyReaderCommandAsts) {
                # #239 (рев'ю PR #497, G2): `& ('Set-Alias') rdr Read-...` -
                # ім'я сеттера теж розв'язується через дужки/лапки/касти.
                $aliasCmdlet = (Get-BRAVOAstResolvedCommandTarget -CommandAst $legacyReaderAliasCommandAst).Name
                if (-not [string]::IsNullOrEmpty($aliasCmdlet) -and $aliasCmdlet.Contains('\')) {
                    # Ім'я з префіксом модуля (Microsoft.PowerShell.Utility\Set-Alias).
                    $aliasCmdlet = $aliasCmdlet.Substring($aliasCmdlet.LastIndexOf('\') + 1)
                }
                if ([string]::IsNullOrEmpty($aliasCmdlet) -or
                    -not ($aliasCmdlet -ieq 'Set-Alias' -or $aliasCmdlet -ieq 'New-Alias' -or $aliasCmdlet -ieq 'sal' -or $aliasCmdlet -ieq 'nal')) {
                    continue
                }
                $aliasNameText = $null
                $aliasValueText = $null
                $aliasPositional = New-Object System.Collections.Generic.List[string]
                $aliasElements = @($legacyReaderAliasCommandAst.CommandElements | Select-Object -Skip 1)
                for ($aliasElementIndex = 0; $aliasElementIndex -lt $aliasElements.Count; $aliasElementIndex++) {
                    $aliasElement = $aliasElements[$aliasElementIndex]
                    if ($aliasElement -is [System.Management.Automation.Language.CommandParameterAst]) {
                        $aliasParameterName = $aliasElement.ParameterName
                        $aliasParameterArgument = $aliasElement.Argument
                        $aliasIsName = $aliasParameterName.Length -gt 0 -and 'Name'.StartsWith($aliasParameterName, [StringComparison]::OrdinalIgnoreCase)
                        $aliasIsValue = $aliasParameterName.Length -gt 0 -and 'Value'.StartsWith($aliasParameterName, [StringComparison]::OrdinalIgnoreCase)
                        $aliasIsSwitch = $false
                        foreach ($aliasSwitchName in @('PassThru', 'Force', 'WhatIf', 'Confirm', 'Verbose', 'Debug')) {
                            if (-not ($aliasIsName -or $aliasIsValue) -and $aliasParameterName.Length -gt 0 -and $aliasSwitchName.StartsWith($aliasParameterName, [StringComparison]::OrdinalIgnoreCase)) { $aliasIsSwitch = $true }
                        }
                        # Псевдоніми (aliases) switch-параметрів Set-Alias/New-Alias на PS 5.1
                        # ((Get-Command Set-Alias).Parameters): Verbose=vb, Debug=db, WhatIf=wi,
                        # Confirm=cf; вони не споживають наступний елемент. Псевдоніми
                        # value-параметрів (ea, wa, infa, ev, wv, iv, ov, ob, pv) навмисно не
                        # перелічені: вони споживають один аргумент за загальним правилом нижче.
                        if (-not $aliasIsSwitch -and @('vb', 'db', 'wi', 'cf') -contains $aliasParameterName.ToLowerInvariant()) {
                            $aliasIsSwitch = $true
                        }
                        if (-not $aliasParameterArgument -and -not $aliasIsSwitch -and ($aliasElementIndex + 1) -lt $aliasElements.Count) {
                            # параметр зі значенням у наступному елементі
                            # (-Name/-Value/-Option/-Scope/-Description).
                            $aliasElementIndex++
                            $aliasParameterArgument = $aliasElements[$aliasElementIndex]
                        }
                        $aliasArgumentText = $null
                        $aliasArgumentLiteral = Get-BRAVOAstConstantStringLiteral -AstNode $aliasParameterArgument
                        if ($aliasArgumentLiteral) {
                            $aliasArgumentText = $aliasArgumentLiteral.Value
                        }
                        if ($aliasIsName) { $aliasNameText = $aliasArgumentText }
                        elseif ($aliasIsValue) { $aliasValueText = $aliasArgumentText }
                        continue
                    }
                    $aliasPositionalLiteral = Get-BRAVOAstConstantStringLiteral -AstNode $aliasElement
                    if ($aliasPositionalLiteral) {
                        [void]$aliasPositional.Add($aliasPositionalLiteral.Value)
                    } else {
                        [void]$aliasPositional.Add($null)
                    }
                }
                # Позиційні аргументи заповнюють лише ще не задані Name, Value.
                $aliasPositionalIndex = 0
                if ($null -eq $aliasNameText -and $aliasPositionalIndex -lt $aliasPositional.Count) {
                    $aliasNameText = $aliasPositional[$aliasPositionalIndex]
                    $aliasPositionalIndex++
                }
                if ($null -eq $aliasValueText -and $aliasPositionalIndex -lt $aliasPositional.Count) {
                    $aliasValueText = $aliasPositional[$aliasPositionalIndex]
                }
                if ([string]::IsNullOrEmpty($aliasNameText) -or [string]::IsNullOrEmpty($aliasValueText)) {
                    continue
                }
                foreach ($legacyReaderFunctionName in $legacyReaderFunctionNames) {
                    if ([string]::Equals($aliasValueText, $legacyReaderFunctionName, [StringComparison]::OrdinalIgnoreCase)) {
                        [void]$legacyReaderAliasNames.Add($aliasNameText)
                    }
                }
            }

            foreach ($legacyReaderCommandAst in $legacyReaderCommandAsts) {
                $enclosingFunctionName = Get-BRAVOAstEnclosingFunctionName -AstNode $legacyReaderCommandAst
                # #239 (рев'ю PR #497, F2/G1): ціль команди в дужках/лапках/касті
                # розв'язується спільним helper-ом (див. вище).
                $resolvedCommandTarget = Get-BRAVOAstResolvedCommandTarget -CommandAst $legacyReaderCommandAst
                $invokedCommandName = $resolvedCommandTarget.Name
                $firstCommandElement = $resolvedCommandTarget.Variable
                if (-not [string]::IsNullOrEmpty($invokedCommandName)) {
                    if ($legacyReaderAliasNames.Contains($invokedCommandName)) {
                        [void]$legacyReaderViolations.Add("$fileRelativePath (виклик через alias '$invokedCommandName', що вказує на legacy-рідер)")
                        continue
                    }
                    foreach ($legacyReaderFunctionName in $legacyReaderFunctionNames) {
                        if (-not [string]::Equals($invokedCommandName, $legacyReaderFunctionName, [StringComparison]::OrdinalIgnoreCase)) {
                            continue
                        }
                        if ($legacyReaderIsCanonicalLoaderFile -and
                            $legacyReaderSanctionedCallSitePairs.ContainsKey($legacyReaderFunctionName) -and
                            [string]::Equals($legacyReaderSanctionedCallSitePairs[$legacyReaderFunctionName], $enclosingFunctionName, [StringComparison]::OrdinalIgnoreCase)) {
                            [void]$legacyReaderSanctionedCallSiteHits.Add([pscustomobject]@{ Name = $legacyReaderFunctionName; CommandAst = $legacyReaderCommandAst })
                            continue
                        }
                        [void]$legacyReaderViolations.Add("$fileRelativePath ($legacyReaderFunctionName)")
                    }
                    continue
                }
                if ($firstCommandElement -isnot [System.Management.Automation.Language.VariableExpressionAst]) {
                    continue
                }
                # #239 (рев'ю PR #497, G3): `& ${function:Read-...}` виконує вже
                # завантажену функцію через function-drive, а `& ${alias:<аліас>}` -
                # аліас рідера через alias-drive (лише у формі з фігурними
                # дужками: в `$function:Read-...` без дужок `-` обриває ім'я).
                # Залишок після `drive:` нормалізується: початковий `\`/`/` і
                # scope-кваліфікатори (global:/script:/local:/private:) знімаються.
                $driveUserPath = [string]$firstCommandElement.VariablePath.UserPath
                if ($driveUserPath -match '^(?i)(?<d>function|alias):(?<n>.+)$') {
                    $driveKind = $Matches['d'].ToLowerInvariant()
                    $driveName = $Matches['n'].TrimStart('\', '/')
                    do {
                        $driveNameBefore = $driveName
                        $driveName = (Get-BRAVOAstNormalizedVariableName -UserPath $driveName).TrimStart('\', '/')
                    } while ($driveName -ne $driveNameBefore)
                    $driveHit = $false
                    foreach ($legacyReaderFunctionName in $legacyReaderFunctionNames) {
                        if ([string]::Equals($driveName, $legacyReaderFunctionName, [StringComparison]::OrdinalIgnoreCase)) { $driveHit = $true }
                    }
                    if ($driveKind -eq 'alias' -and $legacyReaderAliasNames.Contains($driveName)) { $driveHit = $true }
                    if ($driveHit) {
                        [void]$legacyReaderViolations.Add("$fileRelativePath (виклик через drive `$$driveUserPath, що вказує на legacy-рідер)")
                        continue
                    }
                }                # R6: перевіряємо КОЖЕН рівень охоплюючого scope (від
                # найглибшого до кореня файлу) — лексичний scoping
                # PowerShell резолвить змінну назовні, якщо в поточній
                # функції немає власного присвоєння; перший рівень із
                # найближчим ПОПЕРЕДНІМ присвоєнням (за offset ТОГО САМОГО
                # рівня) вважається джерелом значення — це відтворює
                # звичайне затінення (shadowing), а не повну dataflow.
                # R10 (issue #216, gate-review): R9 знімала scope-префікс з
                # ІМЕНІ змінної для порівняння, але це стирало ЗМІСТ
                # префікса в місці ВИКЛИКУ — явний `& $script:reader`
                # цілеспрямовано звертається ЛИШЕ до script-scope (кореня
                # файлу), навіть якщо вкладена функція має власне
                # незакваліфіковане `$reader` ближче. Тому обхід по scope-
                # ланцюжку тепер звужується залежно від кваліфікатора В
                # МІСЦІ ВИКЛИКУ: незакваліфіковане ім'я — повний ланцюжок
                # (як і раніше); `script:` — лише корінь файлу (найзовнішній
                # рівень ланцюжка); будь-який інший кваліфікатор
                # (`global:`/`local:`/`private:`/drive-qualified) — поза
                # межами цієї статичної евристики, не зіставляється.
                $callScopeChain = @(Get-BRAVOAstEnclosingScriptBlockChain -AstNode $legacyReaderCommandAst)
                $callVariablePath = $firstCommandElement.VariablePath
                if ($callVariablePath.IsScript) {
                    $callScopeLevelsToSearch = @($callScopeChain | Select-Object -Last 1)
                } elseif ($callVariablePath.IsUnqualified) {
                    $callScopeLevelsToSearch = $callScopeChain
                } else {
                    $callScopeLevelsToSearch = @()
                }
                $callOffset = $legacyReaderCommandAst.Extent.StartOffset
                $nearestPrecedingAssignment = $null
                foreach ($callScopeLevel in $callScopeLevelsToSearch) {
                    $nearestPrecedingAssignment = $legacyReaderAssignmentRecords |
                        Where-Object {
                            [string]::Equals($_.VariableName, (Get-BRAVOAstNormalizedVariableName -UserPath $callVariablePath.UserPath), [StringComparison]::OrdinalIgnoreCase) -and
                            [object]::ReferenceEquals($_.ScriptBlock, $callScopeLevel) -and
                            $_.StartOffset -lt $callOffset
                        } |
                        Sort-Object -Property StartOffset -Descending |
                        Select-Object -First 1
                    if ($nearestPrecedingAssignment) {
                        break
                    }
                }
                # #239 (QA-001): змінна з літералом-ІМЕНЕМ ALIAS-а рідера
                # (`Set-Alias rdr Read-...; $cmd = 'rdr'; & $cmd` або `. $cmd`)
                # теж є викликом рідера. Alias-імена зібрано вище; зіставлення
                # з літералом найближчого попереднього присвоєння.
                if ($nearestPrecedingAssignment -and
                    -not $nearestPrecedingAssignment.ReaderFunctionName -and
                    -not [string]::IsNullOrEmpty($nearestPrecedingAssignment.LiteralValue) -and
                    $legacyReaderAliasNames.Contains($nearestPrecedingAssignment.LiteralValue)) {
                    [void]$legacyReaderViolations.Add("$fileRelativePath (виклик через змінну `$$($firstCommandElement.VariablePath.UserPath), присвоєну імені alias-а legacy-рідера '$($nearestPrecedingAssignment.LiteralValue)')")
                    continue
                }
                if (-not $nearestPrecedingAssignment -or -not $nearestPrecedingAssignment.ReaderFunctionName) {
                    continue
                }
                if ($legacyReaderIsCanonicalLoaderFile -and
                    $legacyReaderSanctionedCallSitePairs.ContainsKey($nearestPrecedingAssignment.ReaderFunctionName) -and
                    [string]::Equals($legacyReaderSanctionedCallSitePairs[$nearestPrecedingAssignment.ReaderFunctionName], $enclosingFunctionName, [StringComparison]::OrdinalIgnoreCase)) {
                    [void]$legacyReaderSanctionedCallSiteHits.Add([pscustomobject]@{ Name = $nearestPrecedingAssignment.ReaderFunctionName; CommandAst = $legacyReaderCommandAst })
                    continue
                }
                [void]$legacyReaderViolations.Add("$fileRelativePath (виклик через змінну `$$($firstCommandElement.VariablePath.UserPath), присвоєну імені legacy-рідера)")
            }

            if ($legacyReaderIsCanonicalLoaderFile) {
                # #239 (прогалина 5): R0 - канонічний виклик мусить існувати
                # (Count=0 більше не проходить мовчки); R1 - не більше одного.
                foreach ($sanctionedCallee in @($legacyReaderSanctionedCallSitePairs.Keys | Sort-Object)) {
                    $sanctionedCalleeHits = @($legacyReaderSanctionedCallSiteHits |
                        Where-Object { [string]::Equals($_.Name, $sanctionedCallee, [StringComparison]::OrdinalIgnoreCase) })
                    $sanctionedCaller = $legacyReaderSanctionedCallSitePairs[$sanctionedCallee]
                    if ($sanctionedCalleeHits.Count -eq 0) {
                        [void]$legacyReaderViolations.Add(
                            "$fileRelativePath ($($sanctionedCallee): знайдено 0 викликів із санкціонованого викликача $($sanctionedCaller) — очікується рівно 1; канонічний виклик зник або перенесений, інваріанту не можна довести)"
                        )
                    } elseif ($sanctionedCalleeHits.Count -gt 1) {
                        [void]$legacyReaderViolations.Add(
                            "$fileRelativePath ($($sanctionedCallee): знайдено $($sanctionedCalleeHits.Count) виклик(ів) із санкціонованого викликача — очікується рівно 1; додатковий виклик поза відомим guard'ом підозрілий)"
                        )
                    } elseif ($sanctionedCallee -ieq 'Import-BravoLegacyPrimaryConfiguration') {
                        # #239 (прогалина 2): R2-R6 - структурний pin guard'а.
                        $guardPinReasons = Get-BRAVOLegacyPrimaryGuardPinReasons -CallAst $sanctionedCalleeHits[0].CommandAst
                        foreach ($guardPinReason in $guardPinReasons) {
                            [void]$legacyReaderViolations.Add("$fileRelativePath ($($sanctionedCallee): структура guard'а — $guardPinReason)")
                        }
                    }
                }
            }
        }
    }
    if ($legacyReaderViolations.Count -gt 0) {
        [void]$failures.Add(
            'Гейт LEGACY_READER_ISOLATION (issue #216, Phase 11 п.11): ' + $legacyReaderViolations.Count +
            ' звернення(ь) до legacy-рідера поза канонічним визначенням у modules\ чи кореневому BRAVO_*.ps1 — ' +
            'production-код не сміє викликати Import-BravoLegacyPrimaryConfiguration/Read-BRAVOLegacyPrimaryRawOverrides ' +
            'напряму, минаючи guard Import-BravoConfiguration -DisallowLegacyPrimaryAutoDetect: ' +
            ([string]::Join(', ', $legacyReaderViolations.ToArray()))
        )
    }

    # --- Гейт 4: CONFIG_LOADER_CALLER_COMPLETENESS (issue #154, B7) ---
    # Окрема AST-перевірка повноти переліку AUTOEXEC-цілей (гейти 2 і 3
    # вище не змінюються). Той самий -ProductionEntryPointRelativePath, що
    # й гейт 2, — перелік, який перевіряє гейт 2, і перелік, повноту якого
    # доводить гейт 4, завжди один і той самий.
    $callerCompleteness = Test-BRAVOConfigLoaderCallerCompleteness `
        -Root $Root `
        -ProductionEntryPointRelativePath $ProductionEntryPointRelativePath
    foreach ($callerCompletenessFailure in $callerCompleteness.Failures) {
        [void]$failures.Add($callerCompletenessFailure)
    }

    # --- Гейт 5: GENERATED_LOADER_CALL_TEXT (issue #320) ---
    # Текст дочірніх скриптів (Configurator.Effective), який AST-гейти вище
    # не бачать; межі - у Test-BRAVOGeneratedLoaderCallText.
    $generatedLoaderCallText = Test-BRAVOGeneratedLoaderCallText -Root $Root
    foreach ($generatedLoaderCallTextFailure in $generatedLoaderCallText.Failures) {
        [void]$failures.Add($generatedLoaderCallTextFailure)
    }

    return [pscustomobject]@{
        Passed   = ($failures.Count -eq 0)
        Failures = @($failures.ToArray())
    }
}
