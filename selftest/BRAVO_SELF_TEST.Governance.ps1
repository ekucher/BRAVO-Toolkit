# Домен-фрагмент self-test: Governance (документація і політики репо):
# Documentation/* (SECURITY.md, THREAT_MODEL.md, RELEASE_CHECKLIST.md,
# RELEASE_POLICY.md, README.md, OPERATIONS.md -- обов'язкові розділи,
# відповідність реалізованим контролям), StaticAnalysis/* (PSScriptAnalyzer
# settings, ci.yml: блокуючі security-правила; усі .github\workflows:
# ASCII-only run-блоки, pinned action SHA), ReleasePolicy/* (CI-гейт гілка/версія/канал).
# Dot-sourced з кореневого BRAVO_SELF_TEST.ps1 -- НЕ запускається напряму.
# Успадковує з викликача: $root, Test-BRAVOCondition, $script:failures.
# Зовнішніх source-text залежностей не має: всі документи й конфіги
# читаються локально в цьому фрагменті.

    if (Enter-BRAVOSelfTestSection -Name 'Governance/Documentation') { try {
    # P2.4 аудиту: SECURITY.md — обов'язковий, легко забути оновити після
    # security-релевантних змін. Перевіряємо лише структуру (розділи є),
    # не зміст — зміст неможливо валідувати автоматично.
    $securityDocPath = Join-Path $root "SECURITY.md"
    Test-BRAVOCondition `
        -Condition (Test-Path -LiteralPath $securityDocPath -PathType Leaf) `
        -Name "Documentation/SecurityMdExists" `
        -Failure "SECURITY.md має існувати в корені репозиторію"
    if (Test-Path -LiteralPath $securityDocPath -PathType Leaf) {
        $securityDocText = [IO.File]::ReadAllText($securityDocPath, [Text.Encoding]::UTF8)
        Test-BRAVOCondition `
            -Condition (
                $securityDocText.Contains("Підтримувані версії") -and
                $securityDocText.Contains("Порядок повідомлення про вразливості") -and
                $securityDocText.Contains("Модель секретів") -and
                $securityDocText.Contains("Модель довіри до Tools") -and
                $securityDocText.Contains("Модель ACL") -and
                $securityDocText.Contains("Обмеження Credential Manager")
            ) `
            -Name "Documentation/SecurityMdCoversRequiredSections" `
            -Failure "SECURITY.md має покривати підтримувані версії, порядок повідомлення про вразливості, модель секретів/Tools/ACL і обмеження Credential Manager"

        # Аудит 2026-09-14 (P1): SECURITY.md посилався на приватний
        # репозиторій ekucher/ARCHIV_LIMS_MONOLITH і радив подавати
        # вразливість через Issue. Репозиторій публічний з 2026-08-26
        # (ROADMAP.md P0.2), тож та порада означала публічне розкриття
        # вразливості до випуску виправлення. Застаріла ідентичність
        # репозиторію в security-документі — не косметика: саме за нею
        # дослідник обирає канал.
        Test-BRAVOCondition `
            -Condition (-not $securityDocText.Contains('ARCHIV_LIMS_MONOLITH')) `
            -Name "Documentation/SecurityMdHasNoStaleRepositoryIdentity" `
            -Failure "SECURITY.md не повинен посилатися на застарілий репозиторій ARCHIV_LIMS_MONOLITH — канонічна ідентичність: ekucher/BRAVO-Toolkit"
        Test-BRAVOCondition `
            -Condition ($securityDocText.Contains('ekucher/BRAVO-Toolkit')) `
            -Name "Documentation/SecurityMdNamesCanonicalRepository" `
            -Failure "SECURITY.md має називати канонічний репозиторій ekucher/BRAVO-Toolkit"
        Test-BRAVOCondition `
            -Condition (
                $securityDocText.Contains('Private Vulnerability Reporting') -and
                $securityDocText.Contains('Не подавайте вразливість через Issue')
            ) `
            -Name "Documentation/SecurityMdRequiresPrivateDisclosureChannel" `
            -Failure "SECURITY.md має називати приватний канал (GitHub Private Vulnerability Reporting) основним і прямо забороняти подання вразливості через публічний Issue"
        # Формулювання-пастка: будь-яка порада "подавайте Issue" у
        # security-документі публічного репозиторію означає публічне
        # розкриття. Перевіряємо саме заклик до дії, а не будь-яку згадку
        # слова Issue (розділ вище свідомо пояснює, ЧОМУ Issue не можна).
        Test-BRAVOCondition `
            -Condition (-not [regex]::IsMatch(
                $securityDocText,
                '(?i)подавайте\s+(вразливість\s+)?Issue'
            )) `
            -Name "Documentation/SecurityMdNeverAdvisesPublicIssueDisclosure" `
            -Failure "SECURITY.md не повинен радити подавати вразливість через Issue — репозиторій публічний, це розкриття до випуску виправлення"
    }

    # Аудит P1 (PSScriptAnalyzer майже не блокує небезпечні патерни):
    # security-правила НЕ повинні виключатись глобально. Обґрунтовані
    # місця мають точковий SuppressMessageAttribute, а не -ExcludeRule у
    # workflow — інакше НОВИЙ небезпечний код теж мовчки пройде CI.
    $analyzerSettingsPath = Join-Path $root "PSScriptAnalyzerSettings.psd1"
    Test-BRAVOCondition `
        -Condition (Test-Path -LiteralPath $analyzerSettingsPath -PathType Leaf) `
        -Name "StaticAnalysis/AnalyzerSettingsExist" `
        -Failure "PSScriptAnalyzerSettings.psd1 має існувати в корені репозиторію"

    $requiredBlockingRules = @(
        'PSAvoidUsingConvertToSecureStringWithPlainText',
        'PSAvoidUsingPlainTextForPassword',
        'PSAvoidUsingUsernameAndPasswordParams',
        'PSAvoidUsingInvokeExpression',
        'PSAvoidUsingComputerNameHardcoded'
    )
    if (Test-Path -LiteralPath $analyzerSettingsPath -PathType Leaf) {
        $analyzerSettings = Import-PowerShellDataFile -LiteralPath $analyzerSettingsPath
        $blockingRules = @($analyzerSettings.IncludeRules)
        $missingBlockingRules = @(
            $requiredBlockingRules | Where-Object { $blockingRules -notcontains $_ }
        )
        Test-BRAVOCondition `
            -Condition ($missingBlockingRules.Count -eq 0) `
            -Name "StaticAnalysis/SecurityRulesAreBlocking" `
            -Failure "PSScriptAnalyzerSettings.psd1 має блокувати security-правила; відсутні: $($missingBlockingRules -join ', ')"
    }

    # Той самий набір не повинен повернутись у workflow як -ExcludeRule.
    $ciWorkflowPath = Join-Path $root ".github\workflows\ci.yml"
    Test-BRAVOCondition `
        -Condition (Test-Path -LiteralPath $ciWorkflowPath -PathType Leaf) `
        -Name "StaticAnalysis/CiWorkflowExists" `
        -Failure ".github\workflows\ci.yml має існувати"
    if (Test-Path -LiteralPath $ciWorkflowPath -PathType Leaf) {
        $ciWorkflowText = [IO.File]::ReadAllText($ciWorkflowPath, [Text.Encoding]::UTF8)
        # Рядок з -ExcludeRule дозволений рівно один — інформаційний
        # прохід, який виключає САМЕ блокуючий набір (щоб не дублювати
        # його вивід), а не приховує security-правила.
        $globallyExcluded = @(
            $requiredBlockingRules | Where-Object {
                $ciWorkflowText -match "ExcludeRule[^\r\n]*$([regex]::Escape($_))"
            }
        )
        Test-BRAVOCondition `
            -Condition ($globallyExcluded.Count -eq 0) `
            -Name "StaticAnalysis/NoGlobalSecurityRuleExclusions" `
            -Failure "ci.yml не повинен виключати security-правила поіменно: $($globallyExcluded -join ', ')"

        Test-BRAVOCondition `
            -Condition (
                $ciWorkflowText.Contains('Invoke-BRAVOSecurityAnalysis.ps1') -and
                $ciWorkflowText.Contains('Test-BRAVOForbiddenPattern.ps1')
            ) `
            -Name "StaticAnalysis/CiUsesSettingsAndForbiddenPatterns" `
            -Failure "ci.yml має викликати ci\Invoke-BRAVOSecurityAnalysis.ps1 і ci\Test-BRAVOForbiddenPattern.ps1"

        # Ручний прогін (workflow_dispatch) gitleaks-action сканує без
        # діапазону, тобто `git log --all`: без обмеження він падав на
        # фікстурах із чужих покинутих гілок, хоча перевірена гілка чиста.
        # Обмеження мусить лишатися вузьким: лише workflow_dispatch, лише
        # локальні refs/remotes раннера, повна історія (fetch-depth: 0) —
        # інакше «зелений» скан перестає означати «вся історія гілки чиста».
        $secretScanFindViolations = {
            param([string]$WorkflowText)
            $jobMatch = [regex]::Match($WorkflowText, '(?ms)^  secret-scan:\r?\n.*?(?=^  [A-Za-z0-9_-]+:\r?$|\z)')
            if (-not $jobMatch.Success) { return 'задача secret-scan відсутня' }
            $jobText = $jobMatch.Value
            if ($jobText -notmatch '(?m)^\s+fetch-depth:\s*0\s*$') { 'secret-scan мусить мати fetch-depth: 0' }
            $stepMatch = [regex]::Match($jobText, '(?ms)^      - name:[^\r\n]*\r?\n(?:(?!^      - ).)*update-ref(?:(?!^      - ).)*')
            if (-not $stepMatch.Success) { return 'secret-scan мусить обмежувати скан workflow_dispatch запущеною гілкою' }
            $stepText = $stepMatch.Value
            if ($stepText -notmatch "(?m)^\s+if:\s*github\.event_name == 'workflow_dispatch'\s*$") {
                'крок обмеження скану мусить виконуватися лише на workflow_dispatch'
            }
            if ($stepText -notmatch "for-each-ref --format='%\(refname\)' refs/remotes/ \|" -or
                $stepText -notmatch 'update-ref --no-deref -d "\$ref"' -or
                @([regex]::Matches($stepText, 'update-ref')).Count -ne 1) {
                'крок обмеження скану може видаляти лише refs/remotes/* (з --no-deref)'
            }
            if ($stepText -notmatch 'test -z "\$\(git for-each-ref refs/remotes/\)"') {
                'крок обмеження скану мусить перевіряти, що refs/remotes/ порожній'
            }
            if ([regex]::Match($jobText, '(?ms)update-ref.*^      - name: gitleaks\s*$').Success -eq $false) {
                'крок обмеження скану мусить стояти перед кроком gitleaks'
            }
        }
        $secretScanViolations = @(& $secretScanFindViolations $ciWorkflowText)
        $secretScanStepPattern = "if: github.event_name == 'workflow_dispatch'"
        $secretScanMutants = @(
            @{ Name = 'BezIf'; Text = $ciWorkflowText.Replace($secretScanStepPattern, "if: always()") },
            @{ Name = 'Heads'; Text = $ciWorkflowText.Replace("for-each-ref --format='%(refname)' refs/remotes/ |", "for-each-ref --format='%(refname)' refs/ |") },
            @{ Name = 'Shallow'; Text = [regex]::Replace($ciWorkflowText, '(?ms)(^  secret-scan:.*?fetch-depth:\s*)0', '${1}1') }
        )
        $secretScanMutantsMissed = @(
            $secretScanMutants | Where-Object { @(& $secretScanFindViolations $_.Text).Count -eq 0 } |
                ForEach-Object { $_.Name }
        )
        Test-BRAVOCondition `
            -Condition ($secretScanViolations.Count -eq 0 -and $secretScanMutantsMissed.Count -eq 0) `
            -Name "StaticAnalysis/SecretScanDispatchScopeIsNarrow" `
            -Failure ("secret-scan у ci.yml: на workflow_dispatch скан обмежується запущеною гілкою лише через " +
                "видалення локальних refs/remotes, з повною історією. Порушення: [$($secretScanViolations -join '; ')]; " +
                "непомічені мутанти: [$($secretScanMutantsMissed -join ', ')]")
    }

    # T015: статичний конструктор `[T]::new(...)` існує лише з PowerShell
    # 5.0, а маніфести декларують PowerShellVersion = '3.0'. Реальний
    # дефект: Maintenance будував блок успішного сповіщення
    # (NotificationMode=all) через List[string]::new() — на 3.0/4.0 гілка
    # падала б лише в момент надсилання. Той самий AST-детектор і той
    # самий production-набір, що й CI-гейт ci\Test-BRAVOForbiddenPattern.ps1
    # (обидва — з ci\BRAVOAnalyzableFiles.ps1), тож self-test і CI не
    # можуть розійтись у визначенні.
    . (Join-Path $root 'ci\BRAVOAnalyzableFiles.ps1')

    # Детектор не повинен бути ні сліпим, ні шумним: згадка в коментарі,
    # у рядковому літералі та в here-string — НЕ виклик; реальний виклик
    # (включно з регістром 'New') — виклик.
    $staticNewProbePath = Join-Path ([IO.Path]::GetTempPath()) ("BRAVO_STATIC_NEW_PROBE_{0}.ps1" -f [guid]::NewGuid().ToString('N'))
    try {
        $staticNewProbeLines = @(
            '# коментар: [Uri]::new($base, $relative)',
            '$text = "[System.Text.StringBuilder]::new()"',
            '$here = @''',
            '[Collections.Generic.List[string]]::new()',
            '''@',
            '$list = New-Object ''System.Collections.Generic.List[string]''',
            '$real = [System.Collections.Generic.List[string]]::New()',
            '$other = [string]::Join(",", @("a"))'
        )
        [IO.File]::WriteAllText($staticNewProbePath, ($staticNewProbeLines -join "`r`n"), (New-Object System.Text.UTF8Encoding($true)))
        $staticNewProbeFindings = @(Find-BRAVOStaticNewInvocation -LiteralPath $staticNewProbePath)
        Test-BRAVOCondition `
            -Condition (
                $staticNewProbeFindings.Count -eq 1 -and
                $staticNewProbeFindings[0].Line -eq 7
            ) `
            -Name "StaticAnalysis/StaticNewDetectorMatchesOnlyRealInvocations" `
            -Failure "Find-BRAVOStaticNewInvocation мав знайти рівно один виклик (рядок 7) і пропустити коментар/рядок/here-string; знайдено: $(@($staticNewProbeFindings | ForEach-Object { '{0}:{1}' -f $_.Line, $_.Text }) -join ' | ')"
    } finally {
        Remove-Item -LiteralPath $staticNewProbePath -Force -ErrorAction SilentlyContinue
    }

    $staticNewProductionFiles = @(Get-BRAVOProductionPowerShellFile -Root $root)
    $staticNewProductionFindings = @(
        foreach ($staticNewProductionFile in $staticNewProductionFiles) {
            Find-BRAVOStaticNewInvocation -LiteralPath $staticNewProductionFile.FullName
        }
    )
    $staticNewScopeNames = @($staticNewProductionFiles | ForEach-Object { $_.Name })
    Test-BRAVOCondition `
        -Condition (
            $staticNewProductionFiles.Count -gt 0 -and
            $staticNewScopeNames -contains 'BRAVO.Maintenance.Runtime.ps1' -and
            $staticNewScopeNames -notcontains 'BRAVO_SELF_TEST.ps1' -and
            $staticNewProductionFindings.Count -eq 0
        ) `
        -Name "StaticAnalysis/NoStaticNewConstructorInProductionCode" `
        -Failure "production PowerShell-код не повинен викликати [T]::new() (потрібен PowerShell 5.0+, маніфести декларують 3.0) — використовуйте New-Object; знайдено: $(@($staticNewProductionFindings | ForEach-Object { '{0}:{1}: {2}' -f $_.Path, $_.Line, $_.Text }) -join ' | ')"

    # --- Інваріанти, спільні для ВСІХ workflow (T022) ---------------------
    # Раніше ASCII-only і pin на SHA перевірялися лише для ci.yml, тож
    # порушення в інших workflow (release-artifact.yml мав кирилицю у
    # `run:`) лишалося непоміченим: той workflow запускається лише від
    # тега, і жоден PR-прогін його не виконує. Перелік файлів береться
    # динамічно, щоб новий workflow потрапляв під ті самі правила без
    # правки тесту. ci.yml-специфічні інваріанти (ExcludeRule,
    # -RequiredVersion PSScriptAnalyzer, виклики ci\*.ps1) лишаються вище
    # і нижче лише на ci.yml.
    #
    # GitHub Actions записує вміст `run:` у тимчасовий .ps1 БЕЗ BOM,
    # і Windows PowerShell 5.1 читає його в системній ANSI-кодовій
    # сторінці — не-ASCII там декодується в сміття, а окремі байти
    # стають control-символами або типографськими лапками, які парсер
    # сприймає як межу рядка. Реальне падіння CI сталося саме через це;
    # гірший варіант — скрипт парситься без помилки, але з іншою
    # структурою (зсунуті лапки ковтають `exit 1`). Логіку з кирилицею
    # тримаємо у файлах репозиторію (мають BOM), а виконувані рядки
    # workflow лишаються ASCII-only. Коментарі й `name:` не виконуються
    # PowerShell-ом, тому їх дозволено.
    $workflowGovFindNonAsciiLines = {
        param([string]$WorkflowText)
        $workflowLines = @($WorkflowText -split '\r?\n')
        for ($lineIndex = 0; $lineIndex -lt $workflowLines.Count; $lineIndex++) {
            $workflowLine = $workflowLines[$lineIndex]
            if ($workflowLine -match '[^\x00-\x7F]' -and
                $workflowLine -notmatch '^\s*#' -and
                $workflowLine -notmatch '^\s*-?\s*name:') {
                "{0}: {1}" -f ($lineIndex + 1), $workflowLine.Trim()
            }
        }
    }
    # Аудит P3: сторонні actions зафіксовані на повний commit SHA, а не
    # на рухомий тег. Тег можна переписати — pin на SHA цього не
    # дозволяє.
    $workflowGovFindUnpinnedActions = {
        param([string]$WorkflowText)
        [regex]::Matches($WorkflowText, 'uses:\s*(?<Ref>[^\r\n]+)') |
            ForEach-Object { $_.Groups['Ref'].Value.Trim() } |
            Where-Object { $_ -notmatch '@[0-9a-f]{40}\b' }
    }

    # Предикати мусять ловити порушення в будь-якому workflow, а не лише
    # в уже відомих: синтетичний новий workflow з кирилицею в `run:` і
    # action на рухомому тезі має бути знайдений, а коментар і `name:` з
    # кирилицею — ні.
    $workflowGovSyntheticText = (@(
        'name: Synthetic new workflow',
        'jobs:',
        '  demo:',
        '    runs-on: windows-latest',
        '    steps:',
        '      # коментар кирилицею дозволений',
        '      - uses: actions/checkout@v4',
        '      - name: Крок з кириличною назвою',
        '        uses: actions/upload-artifact@043fb46d1a93c77aae656e7c1c64a875d1fc6a0a # v7.0.1',
        '      - shell: powershell',
        '        run: |',
        '          Write-Host "::error::тег не опублікований"',
        '          exit 1'
    ) -join "`r`n")
    $workflowGovSyntheticNonAscii = @(& $workflowGovFindNonAsciiLines $workflowGovSyntheticText)
    $workflowGovSyntheticUnpinned = @(& $workflowGovFindUnpinnedActions $workflowGovSyntheticText)
    Test-BRAVOCondition `
        -Condition (
            $workflowGovSyntheticNonAscii.Count -eq 1 -and
            $workflowGovSyntheticNonAscii[0] -like '12: Write-Host*' -and
            $workflowGovSyntheticUnpinned.Count -eq 1 -and
            $workflowGovSyntheticUnpinned[0] -eq 'actions/checkout@v4'
        ) `
        -Name "StaticAnalysis/WorkflowInvariantsCatchNewWorkflow" `
        -Failure ("предикати workflow-інваріантів мусять ловити синтетичний новий workflow: не-ASCII рядки " +
            "[$($workflowGovSyntheticNonAscii -join ' | ')] (очікується рівно рядок 12), не закріплені actions " +
            "[$($workflowGovSyntheticUnpinned -join ', ')] (очікується рівно actions/checkout@v4)")

    $workflowGovRoot = Join-Path $root ".github\workflows"
    $workflowGovFiles = @(
        if (Test-Path -LiteralPath $workflowGovRoot -PathType Container) {
            Get-ChildItem -LiteralPath $workflowGovRoot -File |
                Where-Object { $_.Extension -eq '.yml' -or $_.Extension -eq '.yaml' } |
                Sort-Object Name
        }
    )
    # Порожній перелік зробив би обидві перевірки нижче зеленими ні на
    # чому. На момент T022 у репозиторії 4 workflow: ci.yml,
    # config-parity.yml, config-v2-pilot-artifact.yml, release-artifact.yml.
    $workflowGovNames = @($workflowGovFiles | ForEach-Object { $_.Name })
    Test-BRAVOCondition `
        -Condition (
            $workflowGovFiles.Count -ge 4 -and
            $workflowGovNames -contains 'ci.yml' -and
            $workflowGovNames -contains 'release-artifact.yml'
        ) `
        -Name "StaticAnalysis/WorkflowEnumerationIsNotEmpty" `
        -Failure "перелік .github\workflows\*.yml|*.yaml має містити щонайменше 4 файли, включно з ci.yml і release-artifact.yml; знайдено: $($workflowGovNames -join ', ')"

    $workflowGovNonAsciiViolations = New-Object System.Collections.Generic.List[string]
    $workflowGovUnpinnedViolations = New-Object System.Collections.Generic.List[string]
    foreach ($workflowGovFile in $workflowGovFiles) {
        $workflowGovText = [IO.File]::ReadAllText($workflowGovFile.FullName, [Text.Encoding]::UTF8)
        foreach ($workflowGovLine in @(& $workflowGovFindNonAsciiLines $workflowGovText)) {
            [void]$workflowGovNonAsciiViolations.Add("$($workflowGovFile.Name):$workflowGovLine")
        }
        foreach ($workflowGovRef in @(& $workflowGovFindUnpinnedActions $workflowGovText)) {
            [void]$workflowGovUnpinnedViolations.Add("$($workflowGovFile.Name): $workflowGovRef")
        }
    }
    Test-BRAVOCondition `
        -Condition ($workflowGovFiles.Count -gt 0 -and $workflowGovNonAsciiViolations.Count -eq 0) `
        -Name "StaticAnalysis/CiRunBlocksAreAsciiOnly" `
        -Failure "workflow: виконуваний не-ASCII рядок поза коментарем/name (GitHub Actions пише run: без BOM, PowerShell 5.1 ламається): $($workflowGovNonAsciiViolations -join ' | ')"
    Test-BRAVOCondition `
        -Condition ($workflowGovFiles.Count -gt 0 -and $workflowGovUnpinnedViolations.Count -eq 0) `
        -Name "StaticAnalysis/ActionsPinnedToCommitSha" `
        -Failure "усі GitHub Actions в усіх workflow мають бути зафіксовані на повний commit SHA; не закріплені: $($workflowGovUnpinnedViolations -join ', ')"

    # Версія PSScriptAnalyzer зафіксована, інакше нове правило або зміна
    # поведінки ламає CI без жодної зміни коду. Аналізатор запускає лише
    # ci.yml, тому інваріант — ci.yml-специфічний.
    if (Test-Path -LiteralPath $ciWorkflowPath -PathType Leaf) {
        Test-BRAVOCondition `
            -Condition ($ciWorkflowText -match 'PSScriptAnalyzer\s+-RequiredVersion\s+\d+\.\d+') `
            -Name "StaticAnalysis/AnalyzerVersionPinned" `
            -Failure "версія PSScriptAnalyzer має бути зафіксована через -RequiredVersion"
    }

    # T030: [Net.ServicePointManager]::SecurityProtocol у production-коді
    # змінюється лише АДИТИВНО (поточне значення -bor прапор). Пряме
    # присвоєння (`= 3072`) мовчки вимикало протоколи, вже ввімкнені
    # хостом (напр. Tls13, Tls11) — так було в Maintenance/DataRestore
    # runtime і dry-run. Канонічна форма — Enable-BRAVOTls12
    # (BRAVO.Compatibility). Аналіз через AST, тож коментарі та рядкові
    # літерали не дають хибних збігів, а багаторядкові присвоєння
    # розпізнаються так само, як однорядкові. Self-test (корінь і
    # selftest\) виключено: він мусить відновлювати початкове значення.
    function Get-BRAVOSelfTestSecurityProtocolOverwrite {
        param(
            [Parameter(Mandatory = $true)][Management.Automation.Language.Ast]$Ast,
            [Parameter(Mandatory = $true)][string]$Label
        )
        $isSecurityProtocolMember = {
            param($node)
            while ($node -is [Management.Automation.Language.ParenExpressionAst]) {
                $node = $node.Pipeline
                if ($node -is [Management.Automation.Language.PipelineAst] -and $node.PipelineElements.Count -eq 1 -and
                    $node.PipelineElements[0] -is [Management.Automation.Language.CommandExpressionAst]) {
                    $node = $node.PipelineElements[0].Expression
                }
            }
            if (-not ($node -is [Management.Automation.Language.MemberExpressionAst]) -or -not $node.Static) { return $false }
            if (-not ($node.Expression -is [Management.Automation.Language.TypeExpressionAst])) { return $false }
            if (-not ($node.Member -is [Management.Automation.Language.StringConstantExpressionAst])) { return $false }
            $typeName = $node.Expression.TypeName.FullName -replace '^(?i)System\.', ''
            return ($typeName -eq 'Net.ServicePointManager' -and $node.Member.Value -eq 'SecurityProtocol')
        }
        $findings = @()
        $assignments = @($Ast.FindAll({
                    param($candidate)
                    $candidate -is [Management.Automation.Language.AssignmentStatementAst]
                }, $true))
        foreach ($assignment in $assignments) {
            if (-not (& $isSecurityProtocolMember $assignment.Left)) { continue }
            $right = $assignment.Right
            if ($right -is [Management.Automation.Language.PipelineAst] -and $right.PipelineElements.Count -eq 1) {
                $right = $right.PipelineElements[0]
            }
            if ($right -is [Management.Automation.Language.CommandExpressionAst]) {
                $right = $right.Expression
            }
            $isAdditive = (
                $assignment.Operator -eq [Management.Automation.Language.TokenKind]::Equals -and
                $right -is [Management.Automation.Language.BinaryExpressionAst] -and
                $right.Operator -eq [Management.Automation.Language.TokenKind]::Bor -and
                ((& $isSecurityProtocolMember $right.Left) -or (& $isSecurityProtocolMember $right.Right))
            )
            if (-not $isAdditive) {
                $findings += "${Label}:$($assignment.Extent.StartLineNumber)"
            }
        }
        return $findings
    }

    $securityProtocolGuardFixtures = @(
        @{ Expected = 1; Text = '[Net.ServicePointManager]::SecurityProtocol = [Enum]::ToObject([Net.SecurityProtocolType], 3072)' },
        @{ Expected = 1; Text = "[System.Net.ServicePointManager]::SecurityProtocol =`n    [Net.SecurityProtocolType]::Tls12" },
        @{ Expected = 1; Text = 'function f { [Net.ServicePointManager]::SecurityProtocol = 3072 -bor 768 }' },
        @{ Expected = 0; Text = "[Net.ServicePointManager]::SecurityProtocol =`n    [Net.ServicePointManager]::SecurityProtocol -bor [Enum]::ToObject([Net.SecurityProtocolType], 3072)" },
        @{ Expected = 0; Text = '[System.Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 -bor [System.Net.ServicePointManager]::SecurityProtocol' },
        @{ Expected = 0; Text = "# [Net.ServicePointManager]::SecurityProtocol = 3072`n`$x = '[Net.ServicePointManager]::SecurityProtocol = 3072'" }
    )
    $securityProtocolGuardMismatches = @()
    for ($securityProtocolFixtureIndex = 0; $securityProtocolFixtureIndex -lt $securityProtocolGuardFixtures.Count; $securityProtocolFixtureIndex++) {
        $securityProtocolFixture = $securityProtocolGuardFixtures[$securityProtocolFixtureIndex]
        $securityProtocolFixtureAst = [Management.Automation.Language.Parser]::ParseInput(
            $securityProtocolFixture.Text, [ref]$null, [ref]$null)
        $securityProtocolFixtureFindings = @(Get-BRAVOSelfTestSecurityProtocolOverwrite `
                -Ast $securityProtocolFixtureAst -Label "fixture$securityProtocolFixtureIndex")
        if (@($securityProtocolFixtureFindings).Count -ne $securityProtocolFixture.Expected) {
            $securityProtocolGuardMismatches += "fixture$securityProtocolFixtureIndex (очікувано $($securityProtocolFixture.Expected), знайдено $(@($securityProtocolFixtureFindings).Count))"
        }
    }
    Test-BRAVOCondition `
        -Condition ($securityProtocolGuardMismatches.Count -eq 0) `
        -Name "StaticAnalysis/SecurityProtocolGuardDetectsOverwrite" `
        -Failure "AST-guard SecurityProtocol мусить ловити пряме присвоєння (одно- й багаторядкове, [System.Net.]/[Net.]) і пропускати адитивне -bor, коментарі та рядки: $($securityProtocolGuardMismatches -join '; ')"

    $analyzableFilesHelperPath = Join-Path $root 'ci\BRAVOAnalyzableFiles.ps1'
    $securityProtocolOverwrites = @()
    $securityProtocolScannedCount = 0
    if (Test-Path -LiteralPath $analyzableFilesHelperPath -PathType Leaf) {
        . $analyzableFilesHelperPath
        $securityProtocolProductionFiles = @(
            Get-BRAVOAnalyzableFile -Root $root | Where-Object {
                ($_.FullName -replace '/', '\') -notlike '*\selftest\*' -and
                $_.Name -ne 'BRAVO_SELF_TEST.ps1'
            }
        )
        foreach ($securityProtocolProductionFile in $securityProtocolProductionFiles) {
            # Через кеш розбору прогону: той самий ParseFile файлу репо.
            $securityProtocolProductionAst = Get-BRAVOSelfTestParsedFileAst -Path $securityProtocolProductionFile.FullName
            $securityProtocolOverwrites += @(Get-BRAVOSelfTestSecurityProtocolOverwrite `
                    -Ast $securityProtocolProductionAst `
                    -Label $securityProtocolProductionFile.FullName)
            $securityProtocolScannedCount++
        }
    }
    Test-BRAVOCondition `
        -Condition ($securityProtocolScannedCount -gt 0 -and $securityProtocolOverwrites.Count -eq 0) `
        -Name "StaticAnalysis/SecurityProtocolAssignmentsAreAdditive" `
        -Failure "production-код мусить вмикати протоколи адитивно ([Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor ... або Enable-BRAVOTls12); пряме присвоєння затирає вже ввімкнені протоколи (перевірено файлів: $securityProtocolScannedCount): $($securityProtocolOverwrites -join ', ')"
    } catch { Register-BRAVOSelfTestSectionFault -ErrorRecord $_ } finally { Complete-BRAVOSelfTestSection -Name 'Governance/Documentation' } }
    if (Enter-BRAVOSelfTestSection -Name 'Governance/Documentation.ThreatModelExists') { try {

    # Аудит P5: threat model як окремий документ із чесним розділом
    # залишкового ризику для кожного сценарію.
    $threatModelPath = Join-Path $root "THREAT_MODEL.md"
    Test-BRAVOCondition `
        -Condition (Test-Path -LiteralPath $threatModelPath -PathType Leaf) `
        -Name "Documentation/ThreatModelExists" `
        -Failure "THREAT_MODEL.md має існувати в корені репозиторію"
    if (Test-Path -LiteralPath $threatModelPath -PathType Leaf) {
        $threatModelText = [IO.File]::ReadAllText($threatModelPath, [Text.Encoding]::UTF8)
        $requiredScenarios = @(
            "Компрометація локального адміністратора",
            "Підміна інструментів",
            "Підміна runtime",
            "Витік облікових даних",
            "Ransomware",
            "VSS",
            "Підміна SFTP/SMB призначення",
            "Rollback",
            "Паралельні запуски"
        )
        $missingScenarios = @(
            $requiredScenarios | Where-Object { -not $threatModelText.Contains($_) }
        )
        Test-BRAVOCondition `
            -Condition ($missingScenarios.Count -eq 0) `
            -Name "Documentation/ThreatModelCoversRequiredScenarios" `
            -Failure "THREAT_MODEL.md має покривати всі сценарії; відсутні: $($missingScenarios -join ', ')"

        # Модель без залишкового ризику — це реклама, а не аналіз.
        Test-BRAVOCondition `
            -Condition (
                ([regex]::Matches($threatModelText, 'Залишковий ризик').Count -ge 8)
            ) `
            -Name "Documentation/ThreatModelStatesResidualRisk" `
            -Failure "кожен сценарій THREAT_MODEL.md має мати явний розділ залишкового ризику"
    }

    # P2.6 аудиту: RELEASE_CHECKLIST.md.
    $releaseChecklistPath = Join-Path $root "RELEASE_CHECKLIST.md"
    Test-BRAVOCondition `
        -Condition (Test-Path -LiteralPath $releaseChecklistPath -PathType Leaf) `
        -Name "Documentation/ReleaseChecklistExists" `
        -Failure "RELEASE_CHECKLIST.md має існувати в корені репозиторію"
    if (Test-Path -LiteralPath $releaseChecklistPath -PathType Leaf) {
        $releaseChecklistText = [IO.File]::ReadAllText($releaseChecklistPath, [Text.Encoding]::UTF8)
        Test-BRAVOCondition `
            -Condition (
                $releaseChecklistText.Contains("VERSION.json") -and
                $releaseChecklistText.Contains("CHANGELOG.md") -and
                $releaseChecklistText.Contains("BRAVO_SELF_TEST.ps1") -and
                $releaseChecklistText.Contains("BOM") -and
                $releaseChecklistText.Contains("tag")
            ) `
            -Name "Documentation/ReleaseChecklistCoversRequiredSteps" `
            -Failure "RELEASE_CHECKLIST.md має покривати VERSION.json, CHANGELOG.md, self-test, BOM і git tag"
    }

    # RELEASE_POLICY.md: яка версія в якій гілці дозволена. Чек-лист
    # відповідає на питання "що зробити перед випуском", політика — на
    # питання "що взагалі дозволено випускати з цієї гілки".
    $releasePolicyPath = Join-Path $root "RELEASE_POLICY.md"
    Test-BRAVOCondition `
        -Condition (Test-Path -LiteralPath $releasePolicyPath -PathType Leaf) `
        -Name "Documentation/ReleasePolicyExists" `
        -Failure "RELEASE_POLICY.md має існувати в корені репозиторію"
    if (Test-Path -LiteralPath $releasePolicyPath -PathType Leaf) {
        $releasePolicyText = [IO.File]::ReadAllText($releasePolicyPath, [Text.Encoding]::UTF8)
        Test-BRAVOCondition `
            -Condition (
                $releasePolicyText.Contains('X.Y.Z-dev.N') -and
                $releasePolicyText.Contains('X.Y.Z-rc.N') -and
                $releasePolicyText.Contains('releaseChannel') -and
                $releasePolicyText.Contains('ci\Test-BRAVOReleasePolicy.ps1') -and
                $releasePolicyText.Contains('ModuleVersion')
            ) `
            -Name "Documentation/ReleasePolicyCoversVersionModel" `
            -Failure "RELEASE_POLICY.md має описувати prerelease-формати (dev/rc), releaseChannel, правило ModuleVersion і CI-gate ci\Test-BRAVOReleasePolicy.ps1"

        # Паритет-harness конфігурації: політика мусить називати його
        # обов'язковим кроком для змін конфігураційного пайплайна. Без
        # цього єдиний доказ збереження повного графа $global: лишається
        # інструментом, про який ніхто не знає (знахідка F4 аудиту
        # 2026-09-14, задача A4 у #154).
        Test-BRAVOCondition `
            -Condition (
                $releasePolicyText.Contains('ci\Test-BRAVOConfigFoundationParity.ps1') -and
                $releasePolicyText.Contains('BRAVO_CONFIG_LOADER.ps1')
            ) `
            -Name "Documentation/ReleasePolicyRequiresConfigParityHarness" `
            -Failure "RELEASE_POLICY.md має називати ci\Test-BRAVOConfigFoundationParity.ps1 обов'язковим кроком для PR, що змінюють конфігураційний пайплайн (BRAVO_CONFIG_LOADER.ps1 та ін.)"
    }

    # Дефолтна база harness-а мусить бути НЕЗМІННИМ комітом, а не іменем
    # гілки: гілку feature/config-foundation-derivation уже влито, і
    # прибирання стале гілок мовчки зламало б інструмент. Перевіряється
    # саме форма дефолту, бо це єдине, що governance може довести без git.
    $parityHarnessPath = Join-Path $root "ci\Test-BRAVOConfigFoundationParity.ps1"
    if (Test-Path -LiteralPath $parityHarnessPath -PathType Leaf) {
        $parityHarnessText = [IO.File]::ReadAllText($parityHarnessPath, [Text.Encoding]::UTF8)
        $parityBaseRefMatch = [regex]::Match($parityHarnessText, '\[string\]\$BaseRef\s*=\s*''([^'']*)''')
        Test-BRAVOCondition `
            -Condition ($parityBaseRefMatch.Success -and $parityBaseRefMatch.Groups[1].Value -match '^[0-9a-f]{40}$') `
            -Name "Governance/ConfigParityHarnessBaseRefIsImmutableCommit" `
            -Failure "дефолтний -BaseRef у ci\Test-BRAVOConfigFoundationParity.ps1 має бути повним SHA-1 коміта, а не іменем гілки (гілку може видалити прибирання стале гілок); отримано: '$(if ($parityBaseRefMatch.Success) { $parityBaseRefMatch.Groups[1].Value } else { '<не знайдено>' })'"
    }

    # Політика, яку ніхто не перевіряє механічно, тримається лише на
    # людській дисципліні — а саме вона вже двічі підвела на
    # fast-forward merge (AUD-016). Тому gate має бути і в репозиторії,
    # і в workflow.
    $releasePolicyGatePath = Join-Path $root 'ci\Test-BRAVOReleasePolicy.ps1'
    $ciWorkflowTextForPolicy = [IO.File]::ReadAllText(
        (Join-Path $root '.github\workflows\ci.yml'),
        [Text.Encoding]::UTF8
    )
    # Шукаємо саме КРОК `run:`, а не згадку шляху будь-де у файлі.
    # Підрядковий пошук був хибним: пояснювальний коментар біля
    # fetch-depth: 0 містить той самий шлях, тому видалення справжнього
    # кроку `run:` лишило б обидва guard-и зеленими — вони перевіряли б
    # наявність коментаря про перевірку замість самої перевірки.
    $releasePolicyRunStepPattern = '(?m)^\s*run:\s*\.\\ci\\Test-BRAVOReleasePolicy\.ps1\s*$'

    Test-BRAVOCondition `
        -Condition (
            (Test-Path -LiteralPath $releasePolicyGatePath -PathType Leaf) -and
            ($ciWorkflowTextForPolicy -match $releasePolicyRunStepPattern)
        ) `
        -Name "ReleasePolicy/CiGateEnforcesBranchVersionChannel" `
        -Failure "ci\Test-BRAVOReleasePolicy.ps1 має існувати і викликатися з .github\workflows\ci.yml — інакше відповідність гілки, версії та каналу тримається лише на пам'яті людини"

    # Перевірка провенансу в ci\Test-BRAVOReleasePolicy.ps1 читає VERSION.json
    # у коміті sourceCommit. При shallow-checkout той коміт недосяжний, і
    # перевірка ТИХО вимикається: гейт лишається в workflow, але перестає
    # щось охороняти. Саме цей клас — «обов'язок без механізму» — уже
    # коштував трьох діб неконсистентного провенансу на developer, тому
    # fetch-depth: 0 тримається тестом, а не домовленістю.
    #
    # Розбираємо блок задачі текстово: у Windows PowerShell 5.1 немає
    # вбудованого YAML-парсера, а тягнути модуль заради однієї перевірки
    # означало б зробити self-test залежним від галереї.
    $releasePolicyJobMatch = [regex]::Match(
        $ciWorkflowTextForPolicy,
        '(?ms)^  static-checks:\r?$(?<Body>.*?)(?=^  [A-Za-z0-9_-]+:\r?$|\z)')
    $releasePolicyJobBody = if ($releasePolicyJobMatch.Success) { $releasePolicyJobMatch.Groups['Body'].Value } else { '' }
    Test-BRAVOCondition `
        -Condition (
            $releasePolicyJobMatch.Success -and
            ($releasePolicyJobBody -match $releasePolicyRunStepPattern) -and
            $releasePolicyJobBody -match '(?m)^\s*fetch-depth:\s*0\s*$'
        ) `
        -Name "Governance/ReleasePolicyJobFetchesFullHistory" `
        -Failure "задача static-checks у .github\workflows\ci.yml має і викликати ci\Test-BRAVOReleasePolicy.ps1, і задавати fetch-depth: 0 — без повної історії перевірка провенансу sourceCommit мовчки вимикається"

    # Функціональна перевірка самого gate-скрипта, а не лише факту його
    # існування. X.Y.Z завжди є підрядком X.Y.Z-dev.N/-rc.N — саме в
    # момент promotion у master, де ця перевірка найважливіша,
    # .Contains() дав би хибний PASS на забутому старому заголовку
    # ("## 4.5.0-dev.1" містить підрядок "4.5.0"). Ізольований мінімальний
    # комплект відтворює обидва випадки: справжнє оновлення і забутий крок.
    $releasePolicyProbeRoot = Join-Path ([IO.Path]::GetTempPath()) ("BRAVO_RELEASE_POLICY_PROBE_{0}" -f [guid]::NewGuid().ToString('N'))
    $releasePolicyProbeResults = @{}
    try {
        [void][IO.Directory]::CreateDirectory((Join-Path $releasePolicyProbeRoot 'modules\BRAVO.Fake'))
        # Маркер кореня репозиторію для власної перевірки скрипта; вміст
        # не читається, потрібен лише факт існування файлу.
        [IO.File]::WriteAllText((Join-Path $releasePolicyProbeRoot 'BRAVO_SELF_TEST.ps1'), '', (New-Object Text.UTF8Encoding($true)))
        Copy-Item -LiteralPath (Join-Path $root 'BRAVO_CONFIG_LOADER.ps1') -Destination (Join-Path $releasePolicyProbeRoot 'BRAVO_CONFIG_LOADER.ps1') -Force
        [IO.File]::WriteAllText(
            (Join-Path $releasePolicyProbeRoot 'modules\BRAVO.Fake\BRAVO.Fake.psd1'),
            "@{`r`n    ModuleVersion = '4.5.0'`r`n    GUID = '11111111-1111-1111-1111-111111111111'`r`n    Author = 'BRAVO self-test'`r`n}`r`n",
            (New-Object Text.UTF8Encoding($true))
        )

        function Set-BRAVOReleasePolicyProbeContent {
            param(
                [Parameter(Mandatory = $true)][string]$ProbeRoot,
                [Parameter(Mandatory = $true)][string]$ChangelogHeading,
                [Parameter(Mandatory = $true)][string]$ReadmeHeader,
                # RELEASE_POLICY 5.3: releaseDate звіряється з датою
                # заголовка CHANGELOG.md. Дефолт збігається з датою в
                # заголовках нижче, щоб наявні випадки перевіряли рівно
                # те, що перевіряли; розбіжність задається явно.
                [string]$ReleaseDate = '2026-08-05'
            )
            $utf8NoBom = New-Object Text.UTF8Encoding($false)
            # buildId/sourceCommit: RELEASE_POLICY 7.2 вимагає провенанс, і без
            # нього гейт відмовляє ще до перевірок нижче. Значення синтетичні
            # й самоузгоджені (buildId = перші 7 символів sourceCommit); у
            # probe-корені немає .git, тому звірка провенансу з історією тут
            # лише попереджає — саме те, що треба, щоб ці випадки перевіряли
            # CHANGELOG і заголовки, а не щось інше.
            [IO.File]::WriteAllText((Join-Path $ProbeRoot 'VERSION.json'), ('{{"packageVersion":"4.5.0","releaseChannel":"stable","releaseDate":"{0}","buildId":"0123456","sourceCommit":"0123456789abcdef0123456789abcdef01234567"}}' -f $ReleaseDate), $utf8NoBom)
            [IO.File]::WriteAllText((Join-Path $ProbeRoot 'CHANGELOG.md'), "# Changelog`r`n`r`n$ChangelogHeading`r`n`r`nОпис.`r`n", $utf8NoBom)
            [IO.File]::WriteAllText((Join-Path $ProbeRoot 'README.md'), "$ReadmeHeader`r`n", $utf8NoBom)
            [IO.File]::WriteAllText((Join-Path $ProbeRoot 'BRAVO_SETUP.md'), "$ReadmeHeader`r`n", $utf8NoBom)
        }

        $releasePolicyGateScript = Join-Path $root 'ci\Test-BRAVOReleasePolicy.ps1'
        # Без пониження ErrorActionPreference stderr дочірнього процесу
        # ронить увесь прогін замість чистого [FAIL] (той самий патерн,
        # що й у RuntimeGuard/EntrypointsFailClosedWhenGuardUnloadable).
        $previousErrorAction = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'
        try {
            # Справжній promotion: CHANGELOG і заголовки дійсно оновлені
            # на stable-версію.
            Set-BRAVOReleasePolicyProbeContent -ProbeRoot $releasePolicyProbeRoot -ChangelogHeading '## 4.5.0 — 2026-08-05' -ReadmeHeader '# BRAVO 4.5.0 — опис'
            $null = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $releasePolicyGateScript -Root $releasePolicyProbeRoot -Branch 'master' 2>&1
            $releasePolicyProbeResults['Genuine'] = $LASTEXITCODE

            # Забутий крок promotion: CHANGELOG і заголовки лишились зі
            # старої prerelease-версії.
            Set-BRAVOReleasePolicyProbeContent -ProbeRoot $releasePolicyProbeRoot -ChangelogHeading '## 4.5.0-dev.1 — 2026-08-05' -ReadmeHeader '# BRAVO 4.5.0-dev.1 — опис'
            $null = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $releasePolicyGateScript -Root $releasePolicyProbeRoot -Branch 'master' 2>&1
            $releasePolicyProbeResults['StaleFromDev'] = $LASTEXITCODE

            # Дрейф releaseDate: CHANGELOG і заголовки коректні, але
            # VERSION.json несе іншу дату. Рівно так поле й поїхало на
            # developer — лишалось датою штампу 5.3.0-rc.1 через три
            # подальші штампи, і не ловилось нічим.
            Set-BRAVOReleasePolicyProbeContent -ProbeRoot $releasePolicyProbeRoot -ChangelogHeading '## 4.5.0 — 2026-08-05' -ReadmeHeader '# BRAVO 4.5.0 — опис' -ReleaseDate '2026-08-04'
            $null = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $releasePolicyGateScript -Root $releasePolicyProbeRoot -Branch 'master' 2>&1
            $releasePolicyProbeResults['StaleReleaseDate'] = $LASTEXITCODE

            # Недатований заголовок stable-версії: звіряти немає з чим,
            # і на master це відмова, а не мовчазний пропуск.
            Set-BRAVOReleasePolicyProbeContent -ProbeRoot $releasePolicyProbeRoot -ChangelogHeading '## 4.5.0 (у розробці)' -ReadmeHeader '# BRAVO 4.5.0 — опис'
            $null = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $releasePolicyGateScript -Root $releasePolicyProbeRoot -Branch 'master' 2>&1
            $releasePolicyProbeResults['UndatedStableHeading'] = $LASTEXITCODE
        } finally {
            $ErrorActionPreference = $previousErrorAction
        }
    } finally {
        Remove-Item -LiteralPath $releasePolicyProbeRoot -Recurse -Force -ErrorAction SilentlyContinue
    }

    Test-BRAVOCondition `
        -Condition ($releasePolicyProbeResults['Genuine'] -eq 0) `
        -Name "ReleasePolicy/AcceptsGenuineStableRelease" `
        -Failure "ci\Test-BRAVOReleasePolicy.ps1 має пропускати комплект, де CHANGELOG.md і заголовки дійсно оновлені на stable-версію (код виходу: $($releasePolicyProbeResults['Genuine']))"

    Test-BRAVOCondition `
        -Condition ($releasePolicyProbeResults['StaleFromDev'] -ne 0) `
        -Name "ReleasePolicy/RejectsStaleChangelogAndHeaderOnPromotion" `
        -Failure "ci\Test-BRAVOReleasePolicy.ps1 має блокувати promotion, якщо CHANGELOG.md і заголовки README.md/BRAVO_SETUP.md лишились зі старої prerelease-версії — X.Y.Z як підрядок X.Y.Z-dev.N не повинен рахуватись збігом; код виходу: $($releasePolicyProbeResults['StaleFromDev'])"

    Test-BRAVOCondition `
        -Condition ($releasePolicyProbeResults['StaleReleaseDate'] -ne 0) `
        -Name "ReleasePolicy/RejectsReleaseDateDriftFromChangelog" `
        -Failure "ci\Test-BRAVOReleasePolicy.ps1 має блокувати комплект, де releaseDate у VERSION.json не збігається з датою заголовка CHANGELOG.md — саме так поле лишалось датою штампу 5.3.0-rc.1 через три подальші штампи; код виходу: $($releasePolicyProbeResults['StaleReleaseDate'])"

    Test-BRAVOCondition `
        -Condition ($releasePolicyProbeResults['UndatedStableHeading'] -ne 0) `
        -Name "ReleasePolicy/RejectsUndatedStableChangelogHeading" `
        -Failure "ci\Test-BRAVOReleasePolicy.ps1 має блокувати promotion, якщо заголовок CHANGELOG.md для stable-версії не датований — звіряти releaseDate немає з чим; код виходу: $($releasePolicyProbeResults['UndatedStableHeading'])"

    # --- Провенанс: sourceCommit має нести ТУ САМУ packageVersion --------
    # Потрібен справжній git-репозиторій: перевірка читає VERSION.json у
    # коміті sourceCommit. Фікстура вище його не має, тому тут окремий
    # тимчасовий репозиторій із двох комітів.
    #
    # Відтворюємо рівно те, що сталося з 5.3.0-dev.3: коміт A несе одну
    # packageVersion, робоче дерево — іншу, а sourceCommit лишився вказувати
    # на A. buildId при цьому узгоджений із sourceCommit, тобто наявний
    # Version/StampConsistency такий стан пропускає.
    $provenanceProbeRoot = Join-Path ([IO.Path]::GetTempPath()) ("BRAVO_PROVENANCE_PROBE_{0}" -f [guid]::NewGuid().ToString('N'))
    $provenanceProbeExit = $null
    $provenanceProbeOutput = ''
    $provenanceProbeLimitation = ''
    # Ініціалізація ДО try: під Set-StrictMode звертання до невизначеної
    # змінної нижче замаскувало б справжню причину відмови git. Дефолти —
    # найсуворіші (git не спрацював).
    $gitInitOk = $false
    $probeBaseCommit = ''
    # Встановлений комплект працює й без git: виклик неіснуючої команди дав би
    # виняток і обірвав би всю секцію разом із перевірками після цієї.
    $probeGitAvailable = (@(Get-Command -Name 'git' -CommandType Application -ErrorAction SilentlyContinue).Count -gt 0)
    try {
        [void][IO.Directory]::CreateDirectory((Join-Path $provenanceProbeRoot 'modules\BRAVO.Fake'))
        $utf8NoBomProbe = New-Object Text.UTF8Encoding($false)
        [IO.File]::WriteAllText((Join-Path $provenanceProbeRoot 'BRAVO_SELF_TEST.ps1'), '', (New-Object Text.UTF8Encoding($true)))
        Copy-Item -LiteralPath (Join-Path $root 'BRAVO_CONFIG_LOADER.ps1') -Destination (Join-Path $provenanceProbeRoot 'BRAVO_CONFIG_LOADER.ps1') -Force
        [IO.File]::WriteAllText(
            (Join-Path $provenanceProbeRoot 'modules\BRAVO.Fake\BRAVO.Fake.psd1'),
            "@{`r`n    ModuleVersion = '4.5.0'`r`n    GUID = '22222222-2222-2222-2222-222222222222'`r`n    Author = 'BRAVO self-test'`r`n}`r`n",
            (New-Object Text.UTF8Encoding($true))
        )
        foreach ($documentName in @('README.md', 'BRAVO_SETUP.md')) {
            [IO.File]::WriteAllText((Join-Path $provenanceProbeRoot $documentName), "# BRAVO 4.5.0 — опис`r`n", $utf8NoBomProbe)
        }
        [IO.File]::WriteAllText(
            (Join-Path $provenanceProbeRoot 'CHANGELOG.md'),
            "# Changelog`r`n`r`n## 4.5.0 — 2026-08-05`r`n`r`nОпис.`r`n",
            $utf8NoBomProbe)

        # Коміт A: packageVersion 4.4.0 (СТАРА версія лінії).
        [IO.File]::WriteAllText(
            (Join-Path $provenanceProbeRoot 'VERSION.json'),
            '{"packageVersion":"4.4.0","releaseChannel":"stable","releaseDate":"2026-08-05"}',
            $utf8NoBomProbe)

        $previousErrorActionForGit = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'
        try {
            # -c замість git config: ідентичність коммітера на раннері може
            # бути не задана, і тоді git відмовить створювати коміт.
            # Гілку фікстури задаємо ЯВНО. Без цього на машині з
            # init.defaultBranch=developer фікстура опинилась би на
            # developer, перехресна перевірка каналу з .git/HEAD дала б
            # 'development' проти 'stable' у VERSION.json, і скрипт вийшов
            # би ненульовим ЧЕРЕЗ КАНАЛ — тобто тест лишався б зеленим
            # навіть із повністю зламаною перевіркою провенансу.
            if ($probeGitAvailable) {
                $null = & git -C $provenanceProbeRoot -c init.defaultBranch=master init --quiet 2>&1
                $gitInitOk = ($LASTEXITCODE -eq 0)
            }
            if ($gitInitOk) {
                $null = & git -C $provenanceProbeRoot add -A 2>&1
                $null = & git -C $provenanceProbeRoot -c user.email='selftest@bravo.local' -c user.name='BRAVO self-test' commit -m 'probe base' --quiet 2>&1
                $gitInitOk = ($LASTEXITCODE -eq 0)
            }
            if ($gitInitOk) {
                $probeBaseCommit = (& git -C $provenanceProbeRoot rev-parse HEAD 2>&1 | Out-String).Trim()
                $gitInitOk = ($LASTEXITCODE -eq 0 -and $probeBaseCommit -match '^[0-9a-f]{40}$')
            }
        } finally {
            $ErrorActionPreference = $previousErrorActionForGit
        }

        if (-not $gitInitOk) {
            $provenanceProbeLimitation = 'git недоступний або не може створити коміт у тимчасовому репозиторії'
        } else {
            # Робоче дерево: packageVersion 4.5.0, а провенанс лишився від
            # коміта A (4.4.0). buildId узгоджений із sourceCommit навмисно.
            [IO.File]::WriteAllText(
                (Join-Path $provenanceProbeRoot 'VERSION.json'),
                ('{{"packageVersion":"4.5.0","releaseChannel":"stable","releaseDate":"2026-08-05","buildId":"{0}","sourceCommit":"{1}"}}' -f $probeBaseCommit.Substring(0, 7), $probeBaseCommit),
                $utf8NoBomProbe)

            $previousErrorActionForProbe = $ErrorActionPreference
            $ErrorActionPreference = 'Continue'
            try {
                $provenanceProbeOutput = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'ci\Test-BRAVOReleasePolicy.ps1') -Root $provenanceProbeRoot -Branch 'master' 2>&1 | Out-String
                $provenanceProbeExit = $LASTEXITCODE
            } finally {
                $ErrorActionPreference = $previousErrorActionForProbe
            }
        }
    } finally {
        Remove-Item -LiteralPath $provenanceProbeRoot -Recurse -Force -ErrorAction SilentlyContinue
    }

    Test-BRAVOCondition `
        -Condition (
            $null -ne $provenanceProbeExit -and
            $provenanceProbeExit -ne 0 -and
            $provenanceProbeOutput.Contains('RELEASE_POLICY 7.2')
        ) `
        -Name "ReleasePolicy/RejectsProvenanceFromDifferentVersion" `
        -EnvironmentLimitation $provenanceProbeLimitation `
        -Failure "ci\Test-BRAVOReleasePolicy.ps1 має блокувати комплект, де VERSION.json у коміті sourceCommit несе іншу packageVersion, і назвати саме цю причину (маркер 'RELEASE_POLICY 7.2'), а не вийти ненульовим через щось інше; код виходу: $provenanceProbeExit"

    # --- Володіння шляхом legacy BRAVO.config у self-test (#154, B4-2) ---
    # Кореневий BRAVO.config зникне з пакета на кроці B4-2. Доки кожне
    # місце будувало шлях самостійно, той крок означав переписати
    # фікстурну тканину ОДНОЧАСНО зі зміною runtime-контракту — саме тому
    # #154 і вважав його заблокованим.
    #
    # Тепер шлях знає рівно одна функція, і guard тримає це: у
    # BRAVO_SELF_TEST.ps1 допускається РІВНО одне входження (тіло
    # Get-BRAVOSelfTestLegacyConfigPath), у фрагментах — жодного.
    #
    # Сам цей файл виключено зі сканування: він містить шаблон як
    # рядковий літерал і інакше ловив би сам себе. Компроміс свідомий —
    # альтернатива (складніші межі сканування) коштувала б більше, ніж
    # дає.
    # Шаблон ловить співпадіння в ОДНОМУ РЯДКУ посилання на корінь
    # репозиторію ($root / $PSScriptRoot) з іменем BRAVO.config — у будь-
    # якому порядку. Це покриває позиційний Join-Path, іменовані
    # параметри (-Path/-ChildPath, у будь-якій послідовності) та
    # інтерполяцію, зокрема через вкладений вираз з екрануванням лапок:
    # саме остання форма пройшла повз першу редакцію guard-а, і перевірка
    # тоді звітувала PASS при живій прямій залежності.
    #
    # Межа чесна й названа: розрив виразу на кілька рядків шаблон не
    # ловить. Це defence-in-depth, а не останній рубіж — остаточну
    # відповідь дає сам крок B4-2, де зниклий файл валить будь-яке
    # уціліле пряме читання. Точніший варіант — розбір AST — свідомо не
    # вводиться тут: він коштує більше коду, ніж дає понад це.
    #
    # $scenarioRoot і подібні НЕ ловляться: \$root вимагає, щоб одразу
    # після $ ішло саме "root", а \b відсікає $rootSomething.
    # (?<!`) відсікає ЕКРАНОВАНИЙ долар: `$PSScriptRoot усередині
    # подвійних лапок — це літерал у тексті про код (наприклад у
    # -Failure іншого guard-а), а не звернення до змінної. Без цього
    # шаблон рахував два таких описи як живі залежності.
    #
    # ІМ'Я ФАЙЛУ звіряється РЕГІСТРОНЕЗАЛЕЖНО: цільова ФС регістру не
    # розрізняє, тож Join-Path $root 'bravo.config' читається успішно, а
    # статичні перевантаження [regex]::Matches/IsMatch за замовчуванням
    # регістрочутливі — без (?i:...) guard звітував би PASS при живій
    # прямій залежності.
    #
    # Ціна — обов'язкова МЕЖА імені файлу: без неї "BRAVO.config" збігся б
    # усередині "BRAVO.Configuration" (modules\BRAVO.Configuration\...),
    # якого тут багато. (?![A-Za-z0-9_]) вимагає, щоб після "config" не
    # йшов символ імені; у реальних посиланнях там лапка або роздільник.
    #
    # ІМ'Я ЗМІННОЇ, навпаки, лишається регістрочутливим, хоч змінні
    # PowerShell регістру не розрізняють. Це СВІДОМИЙ вибір, перевірений
    # на фактичному файлі: з (?i) на весь шаблон з'являється четвертий
    # збіг — $fixtureConfigPath = Join-Path $Root 'BRAVO.config' у
    # New-BRAVOProductionConfigFixtureResult, де $Root — ПАРАМЕТР функції
    # (тимчасовий fixture-корінь), а не корінь репозиторію. Тобто guard
    # падав би на коректному коді. Конвенція цього файлу: $root —
    # репозиторій, $Root — локальний параметр фікстури.
    $legacyConfigRootReference = '(?<!`)\$(root|PSScriptRoot)\b'
    $legacyConfigFileReference = '(?i:BRAVO\.config)(?![A-Za-z0-9_])'
    $legacyConfigPathPattern = ('({0}[^\r\n]{{0,80}}{1})|({1}[^\r\n]{{0,80}}{0})' -f $legacyConfigRootReference, $legacyConfigFileReference)
    $legacyConfigOwnerText = [IO.File]::ReadAllText((Join-Path $root 'BRAVO_SELF_TEST.ps1'), [Text.Encoding]::UTF8)
    $legacyConfigOwnerMatches = @([regex]::Matches($legacyConfigOwnerText, $legacyConfigPathPattern))
    $legacyConfigOwnerHits = $legacyConfigOwnerMatches.Count

    # Самої КІЛЬКОСТІ замало: якби одне з легальних посилань прибрали, а
    # натомість додали пряме читання деінде, лічильник лишився б 2 і guard
    # звітував би PASS при живому обході. Тому звіряються самі РЯДКИ, у
    # яких стався збіг.
    # Порівняння -ceq, а не -eq: рядкові оператори PowerShell за
    # замовчуванням регістронезалежні, тож зміна регістру в тілі
    # власника проїхала б повз звірку.
    $legacyConfigOwnerLines = @(
        $legacyConfigOwnerMatches | ForEach-Object {
            $matchIndex = $_.Index
            $lineStart = $legacyConfigOwnerText.LastIndexOf("`n", $matchIndex) + 1
            $lineEnd = $legacyConfigOwnerText.IndexOf("`n", $matchIndex)
            if ($lineEnd -lt 0) { $lineEnd = $legacyConfigOwnerText.Length }
            $legacyConfigOwnerText.Substring($lineStart, $lineEnd - $lineStart).Trim()
        } | Sort-Object -Unique
    )
    $legacyConfigExpectedLines = @(
        '$ConfigPath = Join-Path $root "BRAVO.config"'
    ) | Sort-Object -Unique
    $legacyConfigOwnerLinesText = [string]::Join(' | ', $legacyConfigOwnerLines)
    $legacyConfigExpectedLinesText = [string]::Join(' | ', $legacyConfigExpectedLines)

    $legacyConfigFragmentOffenders = New-Object System.Collections.ArrayList
    foreach ($fragmentFile in @(Get-ChildItem -LiteralPath (Join-Path $root 'selftest') -Filter '*.ps1' -File)) {
        if ($fragmentFile.Name -eq 'BRAVO_SELF_TEST.Governance.ps1') { continue }
        $fragmentText = [IO.File]::ReadAllText($fragmentFile.FullName, [Text.Encoding]::UTF8)
        if ([regex]::IsMatch($fragmentText, $legacyConfigPathPattern)) {
            [void]$legacyConfigFragmentOffenders.Add($fragmentFile.Name)
        }
    }

    # Рівно ТРИ легальні входження в кореневому файлі — три РІЗНІ
    # відповідальності, а не дублі:
    #   1) тіло Get-BRAVOSelfTestLegacyConfigPath — джерело legacy-тексту
    #      для фікстур (клас A). На B4-2 перейде на заморожений актив;
    #   2) тіло Get-BRAVOSelfTestShippedConfigPath — конфігурація, ЩО
    #      ВІДВАНТАЖУЄТЬСЯ, для тверджень про пакет (клас B). На B4-2
    #      перейде на канонічні дефолти, тобто В ІНШИЙ бік, ніж (1);
    #   3) дефолт -ConfigPath — ОПЕРАЦІЙНИЙ конфіг, з якого виводиться
    #      $configRoot і поруч з яким мусить лежати BRAVO_CONFIG_LOADER.ps1.
    #
    # Кожне злиття цих ролей уже було помилкою в цьому ж PR: (1)+(3) дало
    # б "Configuration loader not found" на старті, (1)+(2) — мовчазну
    # втрату покриття тверджень про пакет.
    #
    # B4-2 ВИКОНАНО (issue #216, Wave B): кореневий BRAVO.config прибрано
    # з git-tracking і з пакета. Get-BRAVOSelfTestLegacyConfigPath і
    # Get-BRAVOSelfTestShippedConfigPath тепер повертають шлях до
    # замороженого тестового активу (selftest\fixtures\
    # BravoConfigLegacyFrozen.config) — їхні тіла більше НЕ згадують
    # $root поруч з "BRAVO.config" (ім'я fixture-файлу навмисно не
    # містить літералу "BRAVO.config", тож і не збігається з цим
    # patterns). Лишається рівно ОДНЕ легітимне посилання — дефолт
    # -ConfigPath (операційний конфіг комплекту, якого це прибирання не
    # стосується: оператор і сьогодні може покласти явний BRAVO.config
    # поруч з entrypoint-ом через -ConfigPath).
    Test-BRAVOCondition `
        -Condition (
            $legacyConfigOwnerHits -eq 1 -and
            $legacyConfigOwnerLinesText -ceq $legacyConfigExpectedLinesText -and
            $legacyConfigFragmentOffenders.Count -eq 0
        ) `
        -Name "Governance/LegacyConfigPathHasSingleOwner" `
        -Failure "у BRAVO_SELF_TEST.ps1 дозволене рівно одне посилання на кореневий BRAVO.config (дефолт -ConfigPath; B4-2 прибрав файл з пакета, тож accessor-и фікстур більше не читають кореневий шлях), у фрагментах — жодного. Знайдено: $legacyConfigOwnerHits у корені, $($legacyConfigFragmentOffenders.Count) у фрагментах ($([string]::Join(', ', $legacyConfigFragmentOffenders.ToArray()))). Рядки збігів: [$legacyConfigOwnerLinesText]; очікувані: [$legacyConfigExpectedLinesText]"

    # --- D-1: версійна фікстура self-test не читає BRAVO.config хоста ---
    # За дефолтного -ConfigPath файл у install root може бути site-конфігом
    # мігрованого хосту; він не повинен ставати фікстурою. Проба бере
    # РЕАЛЬНИЙ оператор `$versionConfigText = if ...` з AST кореня і
    # виконує його в дочірньому scope із заглушкою замороженого аксесора.
    & {
        $d1Sandbox = $null
        $d1SavedFlag = $script:selfTestConfigPathWasDefaulted
        $d1DefaultedOk = $false
        $d1DefaultedFailure = ''
        $d1ExplicitOk = $false
        $d1ExplicitFailure = ''
        try {
            $d1Sandbox = Join-Path ([IO.Path]::GetTempPath()) ('BRAVO_D1_' + [guid]::NewGuid().ToString('N'))
            [void][IO.Directory]::CreateDirectory($d1Sandbox)
            $d1HostLike = Join-Path $d1Sandbox 'BRAVO.config'
            [IO.File]::WriteAllText($d1HostLike, 'D1_HOST_SENTINEL PublicIPLookupEnabled = $false', (New-Object Text.UTF8Encoding($false)))

            $d1Ast = Get-BRAVOSelfTestOwnSourceAst
            $d1Stmts = @($d1Ast.FindAll({
                param($d1Node)
                ($d1Node -is [Management.Automation.Language.AssignmentStatementAst]) -and
                ($d1Node.Left.Extent.Text -ceq '$versionConfigText') -and
                ($null -ne $d1Node.Right.Find({ param($d1Inner) $d1Inner -is [Management.Automation.Language.IfStatementAst] }, $true))
            }, $true))
            if ($d1Stmts.Count -ne 1) {
                throw ("не знайдено рівно один оператор versionConfigText = if ...; знайдено: " + $d1Stmts.Count)
            }
            $d1Runner = [scriptblock]::Create($d1Stmts[0].Extent.Text + "`r`n" + 'return $versionConfigText')

            $d1Run = {
                param([scriptblock]$Body, [string]$SourceConfigPath, [bool]$Defaulted)
                function Get-BRAVOSelfTestLegacyConfigText { return 'D1_FROZEN' }
                $script:selfTestConfigPathWasDefaulted = $Defaulted
                $sourceConfigPath = $SourceConfigPath
                return (& $Body)
            }

            $d1DefaultedText = [string](& $d1Run $d1Runner $d1HostLike $true)
            $d1DefaultedOk = ($d1DefaultedText -ceq 'D1_FROZEN')
            $d1DefaultedFailure = "за дефолтного -ConfigPath існуючий BRAVO.config хоста не повинен ставати версійною фікстурою; очікувано заморожений текст, отримано: [$d1DefaultedText]"

            $d1ExplicitText = [string](& $d1Run $d1Runner $d1HostLike $false)
            $d1MissingThrew = $false
            try {
                [void](& $d1Run $d1Runner (Join-Path $d1Sandbox 'missing.config') $false)
            } catch {
                $d1MissingThrew = $true
            }
            $d1ExplicitOk = ($d1ExplicitText.Contains('D1_HOST_SENTINEL') -and $d1MissingThrew)
            $d1ExplicitFailure = "явний -ConfigPath має читатися з файлу, а відсутній файл — завершуватися помилкою (файл прочитано: $($d1ExplicitText.Contains('D1_HOST_SENTINEL')); виняток для відсутнього: $d1MissingThrew)"
        } catch {
            $d1DefaultedFailure = 'не вдалося виконати пробу D-1: ' + $_.Exception.Message
            $d1ExplicitFailure = $d1DefaultedFailure
        } finally {
            $script:selfTestConfigPathWasDefaulted = $d1SavedFlag
            if ($null -ne $d1Sandbox -and [IO.Directory]::Exists($d1Sandbox)) {
                [IO.Directory]::Delete($d1Sandbox, $true)
            }
        }
        Test-BRAVOCondition `
            -Condition $d1DefaultedOk `
            -Name 'Governance/SelfTestVersionFixtureIgnoresHostConfigWhenPathDefaulted' `
            -Failure $d1DefaultedFailure
        Test-BRAVOCondition `
            -Condition $d1ExplicitOk `
            -Name 'Governance/SelfTestVersionFixtureHonorsExplicitConfigPath' `
            -Failure $d1ExplicitFailure
    }

    # --- Провенанс артефакту: sourceCommit описує САМЕ спаковане дерево ---
    # #199. Форма sourceCommit і рівність packageVersion нічого не кажуть
    # про вміст: перештампування однієї версії штатне, тому залишений
    # старий sourceCommit проходив би обидві перевірки. Інваріант
    # ci\New-BRAVOReleaseArtifact.ps1: між sourceCommit і комітом архіву
    # відрізняються РІВНО VERSION.json і RUNTIME_MANIFEST.json.
    #
    # Перевірка провенансу в скрипті стоїть ДО git archive, тому фікстурі
    # не потрібен справжній комплект: негативний випадок падає саме на
    # ній, а позитивний — гарантовано ПІСЛЯ неї, і це й перевіряється
    # (відсутність маркера), а не код виходу.
    #
    # Маркери PROVENANCE_* свідомо ASCII: stderr дочірнього процесу
    # кодується кодовою сторінкою консолі (CP437/CP866), і кириличний
    # Contains давав би хибний результат залежно від chcp.
    $artifactProbeRoot = Join-Path ([IO.Path]::GetTempPath()) ("BRAVO_ARTIFACT_PROV_{0}" -f [guid]::NewGuid().ToString('N'))
    $artifactProbeStale = ''
    $artifactProbeFresh = ''
    $artifactProbeLightweightTag = ''
    $artifactProbeAnnotatedTag = ''
    $artifactProbeLimitation = ''
    $artifactProbeReady = $false
    try {
        [void][IO.Directory]::CreateDirectory($artifactProbeRoot)
        $utf8NoBomArtifact = New-Object Text.UTF8Encoding($false)
        $writeProbeVersion = {
            param([string]$SourceCommit)
            [IO.File]::WriteAllText(
                (Join-Path $artifactProbeRoot 'VERSION.json'),
                ('{{"product":"BRAVO-Toolkit","packageVersion":"4.5.0","releaseChannel":"stable","releaseDate":"2026-08-05","buildId":"{0}","sourceCommit":"{1}"}}' -f $SourceCommit.Substring(0, 7), $SourceCommit),
                $utf8NoBomArtifact)
        }

        $previousErrorActionArtifact = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'
        try {
            $artifactGitInitOk = $false
            if ($probeGitAvailable) {
                $null = & git -C $artifactProbeRoot -c init.defaultBranch=master init --quiet 2>&1
                $artifactGitInitOk = ($LASTEXITCODE -eq 0)
            }
            if ($artifactGitInitOk) {
                [IO.File]::WriteAllText((Join-Path $artifactProbeRoot 'code.txt'), "v1`r`n", $utf8NoBomArtifact)
                [IO.File]::WriteAllText((Join-Path $artifactProbeRoot 'RUNTIME_MANIFEST.json'), "{}`r`n", $utf8NoBomArtifact)
                & $writeProbeVersion '0000000000000000000000000000000000000000'
                $null = & git -C $artifactProbeRoot add -A 2>&1
                $null = & git -C $artifactProbeRoot -c user.email='selftest@bravo.local' -c user.name='BRAVO self-test' commit -m 'code' --quiet 2>&1
                $artifactProbeBase = (& git -C $artifactProbeRoot rev-parse HEAD 2>&1 | Out-String).Trim()
                $artifactProbeReady = ($LASTEXITCODE -eq 0 -and $artifactProbeBase -match '^[0-9a-f]{40}$')
            }

            if ($artifactProbeReady) {
                # ЧИСТИЙ штамп: відносно бази змінені лише два метаданих файли.
                & $writeProbeVersion $artifactProbeBase
                [IO.File]::WriteAllText((Join-Path $artifactProbeRoot 'RUNTIME_MANIFEST.json'), "{ }`r`n", $utf8NoBomArtifact)
                $null = & git -C $artifactProbeRoot add -A 2>&1
                $null = & git -C $artifactProbeRoot -c user.email='selftest@bravo.local' -c user.name='BRAVO self-test' commit -m 'stamp' --quiet 2>&1
                $artifactProbeFresh = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'ci\New-BRAVOReleaseArtifact.ps1') -RepositoryRoot $artifactProbeRoot -Ref 'HEAD' -OutputDir (Join-Path $artifactProbeRoot 'out') 2>&1 | Out-String

                # Тег релізу (D8): на тому самому чистому штампі lightweight-тег
                # відхиляється, annotated — ні.
                $null = & git -C $artifactProbeRoot tag v4.5.0 2>&1
                $artifactProbeLightweightTag = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'ci\New-BRAVOReleaseArtifact.ps1') -RepositoryRoot $artifactProbeRoot -Ref 'v4.5.0' -ExpectedTag 'v4.5.0' -OutputDir (Join-Path $artifactProbeRoot 'out') 2>&1 | Out-String
                $null = & git -C $artifactProbeRoot tag -d v4.5.0 2>&1
                $null = & git -C $artifactProbeRoot -c user.email='selftest@bravo.local' -c user.name='BRAVO self-test' tag -a v4.5.0 -m 'BRAVO-Toolkit 4.5.0' 2>&1
                $artifactProbeAnnotatedTag = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'ci\New-BRAVOReleaseArtifact.ps1') -RepositoryRoot $artifactProbeRoot -Ref 'v4.5.0' -ExpectedTag 'v4.5.0' -OutputDir (Join-Path $artifactProbeRoot 'out') 2>&1 | Out-String

                # СТАЛЕ: штамп зачіпає ще й код, тобто провенанс його не описує.
                [IO.File]::WriteAllText((Join-Path $artifactProbeRoot 'code.txt'), "v2`r`n", $utf8NoBomArtifact)
                $null = & git -C $artifactProbeRoot add -A 2>&1
                $null = & git -C $artifactProbeRoot -c user.email='selftest@bravo.local' -c user.name='BRAVO self-test' commit -m 'stale stamp' --quiet 2>&1
                $artifactProbeStale = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'ci\New-BRAVOReleaseArtifact.ps1') -RepositoryRoot $artifactProbeRoot -Ref 'HEAD' -OutputDir (Join-Path $artifactProbeRoot 'out') 2>&1 | Out-String
            } else {
                $artifactProbeLimitation = 'git недоступний або не може створити коміт у тимчасовому репозиторії'
            }
        } finally {
            $ErrorActionPreference = $previousErrorActionArtifact
        }
    } finally {
        Remove-Item -LiteralPath $artifactProbeRoot -Recurse -Force -ErrorAction SilentlyContinue
    }

    Test-BRAVOCondition `
        -Condition ($artifactProbeStale.Contains('PROVENANCE_STALE')) `
        -Name "ReleaseArtifact/RejectsStaleProvenanceContent" `
        -EnvironmentLimitation $artifactProbeLimitation `
        -Failure "ci\New-BRAVOReleaseArtifact.ps1 має відмовляти, коли між sourceCommit і комітом архіву змінені не лише VERSION.json і RUNTIME_MANIFEST.json (маркер PROVENANCE_STALE); вивід: $artifactProbeStale"

    Test-BRAVOCondition `
        -Condition (-not $artifactProbeFresh.Contains('PROVENANCE_STALE')) `
        -Name "ReleaseArtifact/AcceptsCleanStampProvenance" `
        -EnvironmentLimitation $artifactProbeLimitation `
        -Failure "ci\New-BRAVOReleaseArtifact.ps1 НЕ має відхиляти чистий коміт-штамп (змінені лише VERSION.json і RUNTIME_MANIFEST.json); вивід: $artifactProbeFresh"

    Test-BRAVOCondition `
        -Condition ($artifactProbeLightweightTag.Contains('RELEASE_TAG_NOT_ANNOTATED')) `
        -Name "ReleaseArtifact/RejectsLightweightReleaseTag" `
        -EnvironmentLimitation $artifactProbeLimitation `
        -Failure "ci\New-BRAVOReleaseArtifact.ps1 з -ExpectedTag має відмовляти на lightweight-тегу (маркер RELEASE_TAG_NOT_ANNOTATED, RELEASE_POLICY.md 15); вивід: $artifactProbeLightweightTag"

    # Annotated-тег проходить перевірку тега й доходить до провенансу:
    # позитивний випадок — відсутність обох маркерів, а не код виходу
    # (фікстура не є справжнім комплектом).
    Test-BRAVOCondition `
        -Condition (-not $artifactProbeAnnotatedTag.Contains('RELEASE_TAG_NOT_ANNOTATED') -and -not $artifactProbeAnnotatedTag.Contains('PROVENANCE_')) `
        -Name "ReleaseArtifact/AcceptsAnnotatedReleaseTag" `
        -EnvironmentLimitation $artifactProbeLimitation `
        -Failure "ci\New-BRAVOReleaseArtifact.ps1 НЕ має відхиляти annotated-тег на чистому штампі; вивід: $artifactProbeAnnotatedTag"

    # ROADMAP P0.2: гейт master-промоції має вимагати СЕМАНТИЧНЕ збільшення
    # stable-версії, а не лише нерівність рядків (стара реалізація
    # пропускала downgrade і prerelease). Реальна функція екстрагується з
    # канонічного ci-скрипта — жодної другої копії правила.
    $masterMergePolicyText = [IO.File]::ReadAllText(
        (Join-Path $root "ci\Test-BRAVOMasterMergePolicy.ps1"),
        [Text.Encoding]::UTF8
    )
    $stableVersionModule = New-BRAVOSelfTestRuntimeModule `
        -SourceText $masterMergePolicyText `
        -FunctionNames @('Test-BRAVOStableVersionPromotion', 'Test-BRAVOMasterMergeSource')
    $stableVersionScenarios = @(
        @{ Head = '5.2.0';      Master = '5.1.0';   ExpectFailures = 0; Label = 'GenuineIncrease' }
        @{ Head = '5.2.1';      Master = '5.2.0';   ExpectFailures = 0; Label = 'PatchIncrease' }
        @{ Head = '5.3.0';      Master = '5.2.9';   ExpectFailures = 0; Label = 'MinorRolloverIncrease' }
        @{ Head = '5.10.0';     Master = '5.9.0';   ExpectFailures = 0; Label = 'SemanticNotLexical' }
        @{ Head = '5.2.0';      Master = '';        ExpectFailures = 0; Label = 'NoMasterVersionYet' }
        @{ Head = '5.2.0-rc.9'; Master = '5.1.0';   ExpectFailures = 1; Label = 'PrereleaseRejected' }
        @{ Head = '5.1.0';      Master = '5.1.0';   ExpectFailures = 1; Label = 'SameVersionRejected' }
        @{ Head = '5.0.9';      Master = '5.1.0';   ExpectFailures = 1; Label = 'DowngradeRejected' }
        @{ Head = '5.2.0';      Master = 'garbage'; ExpectFailures = 1; Label = 'UnparsableMasterFailsClosed' }
    )
    foreach ($scenario in $stableVersionScenarios) {
        $scenarioFailures = @(& $stableVersionModule {
            param($HeadVersion, $MasterVersion)
            Test-BRAVOStableVersionPromotion -HeadPackageVersion $HeadVersion -MasterPackageVersion $MasterVersion
        } $scenario.Head $scenario.Master)
        Test-BRAVOCondition `
            -Condition (@($scenarioFailures).Count -eq [int]$scenario.ExpectFailures) `
            -Name "ReleasePolicy/StableVersionPromotion[$($scenario.Label)]" `
            -Failure "Test-BRAVOStableVersionPromotion('$($scenario.Head)' vs '$($scenario.Master)') має дати $($scenario.ExpectFailures) порушень; отримано $(@($scenarioFailures).Count): $($scenarioFailures -join ' | ')"
    }
    } catch { Register-BRAVOSelfTestSectionFault -ErrorRecord $_ } finally { Complete-BRAVOSelfTestSection -Name 'Governance/Documentation.ThreatModelExists' } }
    if (Enter-BRAVOSelfTestSection -Name 'Governance/ReleasePolicy' -DependsOn 'Governance/Documentation.ThreatModelExists') { try {

    # ROADMAP P0.2 (repository identity): ім'я head-гілки не ідентифікує
    # репозиторій — fork з гілкою 'developer'/'hotfix/*' не повинен
    # проходити гейт промоції в master. Невизначений head-репозиторій —
    # теж FAIL (fail-closed), а не мовчазний skip. Та сама екстракція з
    # канонічного ci-скрипта — жодної другої копії правила.
    $mergeSourceScenarios = @(
        @{ HeadRef = 'developer';   HeadRepo = 'ekucher/BRAVO-Toolkit'; BaseRepo = 'ekucher/BRAVO-Toolkit'; ExpectFailures = 0; Label = 'SameRepoDeveloper' }
        @{ HeadRef = 'hotfix/x';    HeadRepo = 'ekucher/BRAVO-Toolkit'; BaseRepo = 'ekucher/BRAVO-Toolkit'; ExpectFailures = 0; Label = 'SameRepoHotfix' }
        @{ HeadRef = 'developer';   HeadRepo = 'EKUCHER/BRAVO-TOOLKIT'; BaseRepo = 'ekucher/BRAVO-Toolkit'; ExpectFailures = 0; Label = 'SameRepoCaseInsensitive' }
        @{ HeadRef = 'feature/x';   HeadRepo = 'ekucher/BRAVO-Toolkit'; BaseRepo = 'ekucher/BRAVO-Toolkit'; ExpectFailures = 1; Label = 'SameRepoFeatureRejected' }
        @{ HeadRef = 'developer';   HeadRepo = 'attacker/BRAVO-Toolkit'; BaseRepo = 'ekucher/BRAVO-Toolkit'; ExpectFailures = 1; Label = 'ForkDeveloperRejected' }
        @{ HeadRef = 'hotfix/x';    HeadRepo = 'attacker/BRAVO-Toolkit'; BaseRepo = 'ekucher/BRAVO-Toolkit'; ExpectFailures = 1; Label = 'ForkHotfixRejected' }
        @{ HeadRef = 'developer';   HeadRepo = '';                       BaseRepo = 'ekucher/BRAVO-Toolkit'; ExpectFailures = 1; Label = 'UnknownHeadRepoFailsClosed' }
        @{ HeadRef = 'feature/x';   HeadRepo = 'attacker/BRAVO-Toolkit'; BaseRepo = 'ekucher/BRAVO-Toolkit'; ExpectFailures = 2; Label = 'ForkFeatureBothViolations' }
    )
    foreach ($scenario in $mergeSourceScenarios) {
        $scenarioFailures = @(& $stableVersionModule {
            param($ScenarioHeadRef, $ScenarioHeadRepo, $ScenarioBaseRepo)
            Test-BRAVOMasterMergeSource -HeadRef $ScenarioHeadRef -HeadRepository $ScenarioHeadRepo -BaseRepository $ScenarioBaseRepo
        } $scenario.HeadRef $scenario.HeadRepo $scenario.BaseRepo)
        Test-BRAVOCondition `
            -Condition (@($scenarioFailures).Count -eq [int]$scenario.ExpectFailures) `
            -Name "ReleasePolicy/MasterMergeSource[$($scenario.Label)]" `
            -Failure "Test-BRAVOMasterMergeSource('$($scenario.HeadRef)' з '$($scenario.HeadRepo)' у '$($scenario.BaseRepo)') має дати $($scenario.ExpectFailures) порушень; отримано $(@($scenarioFailures).Count): $($scenarioFailures -join ' | ')"
    }

    # Пастка циклу 5.2.0-rc: збірник артефакту навмисно лишає
    # artifacts\release\staging (повну копію комплекту), і без виключення
    # каталогу генератор маніфесту вносив staging-дублікати -> exit 33 на
    # сервері. Виключення має лишатись у патерні назавжди.
    $runtimeManifestGeneratorText = [IO.File]::ReadAllText(
        (Join-Path $root "ci\Update-BRAVORuntimeManifest.ps1"),
        [Text.Encoding]::UTF8
    )
    Test-BRAVOCondition `
        -Condition ($runtimeManifestGeneratorText -match '\$excludedDirectoryPattern\s*=\s*''[^'']*\|artifacts\)') `
        -Name "ReleasePolicy/RuntimeManifestGeneratorExcludesArtifacts" `
        -Failure "ci\Update-BRAVORuntimeManifest.ps1 має виключати каталог artifacts\ з enumeration (staging збірки артефакту — повна копія комплекту, її потрапляння в маніфест ламає розгортання кодом 33)"

    # Скрипти маніфестів без -Apply завжди завершувались кодом 0, тож
    # перевірка $LASTEXITCODE у ci.yml і збірнику артефакту не спрацьовувала
    # за розбіжності. -FailOnDrift мусить давати 2 саме за дрейфу, 0 — для
    # актуального маніфесту; без ключа дрейф і далі дає 0 (перегляд
    # розробником). Справжні скрипти запускаються в дочірньому процесі на
    # тимчасовому корені; маніфест без -Apply не змінюється.
    $manifestDriftHost = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $manifestDriftUtf8 = New-Object Text.UTF8Encoding($false)
    foreach ($manifestDriftKind in @('Tools', 'Runtime')) {
        $manifestDriftRoot = Join-Path ([IO.Path]::GetTempPath()) ('BRAVO_MANIFEST_DRIFT_{0}' -f [guid]::NewGuid().ToString('N'))
        $manifestDriftOutcomes = New-Object System.Collections.Generic.List[string]
        $manifestDriftPreviousErrorAction = $ErrorActionPreference
        try {
            [void][IO.Directory]::CreateDirectory((Join-Path $manifestDriftRoot 'Tools'))
            $manifestDriftMarker = Join-Path $manifestDriftRoot 'BRAVO_SELF_TEST.ps1'
            [IO.File]::WriteAllText($manifestDriftMarker, '# fixture', $manifestDriftUtf8)
            if ($manifestDriftKind -eq 'Tools') {
                $manifestDriftScript = Join-Path $root 'ci\Update-BRAVOToolsManifest.ps1'
                $manifestDriftExtraArguments = @()
                $manifestDriftTarget = Join-Path $manifestDriftRoot 'Tools\fixture.exe'
                [IO.File]::WriteAllText($manifestDriftTarget, 'fixture', $manifestDriftUtf8)
                $manifestDriftPath = Join-Path $manifestDriftRoot 'Tools\TOOLS_MANIFEST.json'
                $manifestDriftContent = @{ schemaVersion = 1; tools = @{
                    'fixture.exe' = (Get-FileHash -LiteralPath $manifestDriftTarget -Algorithm SHA256).Hash } }
            } else {
                $manifestDriftScript = Join-Path $root 'ci\Update-BRAVORuntimeManifest.ps1'
                # Тимчасовий корінь — не git-репозиторій.
                $manifestDriftExtraArguments = @('-SkipEolCheck')
                $manifestDriftTarget = $manifestDriftMarker
                $manifestDriftPath = Join-Path $manifestDriftRoot 'RUNTIME_MANIFEST.json'
                $manifestDriftContent = @{ schemaVersion = 1; files = @{
                    'BRAVO_SELF_TEST.ps1' = (Get-FileHash -LiteralPath $manifestDriftTarget -Algorithm SHA256).Hash } }
            }
            $manifestDriftText = $manifestDriftContent | ConvertTo-Json -Depth 5
            [IO.File]::WriteAllText($manifestDriftPath, $manifestDriftText, $manifestDriftUtf8)
            # Stop перетворив би stderr дочірнього процесу на виняток.
            $ErrorActionPreference = 'Continue'
            foreach ($manifestDriftScenario in @('Current+Switch', 'Drift', 'Drift+Switch')) {
                if ($manifestDriftScenario -eq 'Drift') {
                    [IO.File]::WriteAllText($manifestDriftTarget, '# changed', $manifestDriftUtf8)
                }
                $manifestDriftArguments = @('-NoLogo', '-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass',
                    '-File', $manifestDriftScript, '-Root', $manifestDriftRoot) + $manifestDriftExtraArguments
                if ($manifestDriftScenario -like '*+Switch') { $manifestDriftArguments += '-FailOnDrift' }
                $null = & $manifestDriftHost $manifestDriftArguments 2>&1
                $manifestDriftOutcomes.Add(('{0}={1}' -f $manifestDriftScenario, $LASTEXITCODE))
            }
            $manifestDriftOutcomes.Add(('Unchanged={0}' -f
                ([IO.File]::ReadAllText($manifestDriftPath) -ceq $manifestDriftText)))
        } finally {
            $ErrorActionPreference = $manifestDriftPreviousErrorAction
            Remove-Item -LiteralPath $manifestDriftRoot -Recurse -Force -ErrorAction SilentlyContinue
        }
        $manifestDriftSummary = $manifestDriftOutcomes -join ';'
        Test-BRAVOCondition `
            -Condition ($manifestDriftSummary -ceq 'Current+Switch=0;Drift=0;Drift+Switch=2;Unchanged=True') `
            -Name "ReleasePolicy/ManifestDriftExitCode[$manifestDriftKind]" `
            -Failure "ci\Update-BRAVO$($manifestDriftKind)Manifest.ps1: очікується код 0 для актуального маніфесту з -FailOnDrift, 0 за дрейфу без ключа, 2 за дрейфу з -FailOnDrift і незмінний маніфест; отримано: $manifestDriftSummary"
    }

    # Ключ нічого не вартий, якщо гейт викликає скрипт без нього: кожен
    # виклик у ci.yml і збірнику мусить мати -FailOnDrift, а ci.yml — ще й
    # рядок ::error::, інакше причина видна лише всередині логу кроку.
    $manifestGateProblems = @(
        foreach ($manifestGateFile in @('.github\workflows\ci.yml', 'ci\New-BRAVOReleaseArtifact.ps1')) {
            $manifestGateText = [IO.File]::ReadAllText((Join-Path $root $manifestGateFile), [Text.Encoding]::UTF8)
            foreach ($manifestGateScript in @('Update-BRAVOToolsManifest.ps1', 'Update-BRAVORuntimeManifest.ps1')) {
                $manifestGateCalls = @([regex]::Matches($manifestGateText,
                    '(?m)^[ \t]*(?:& )?\.\\ci\\' + [regex]::Escape($manifestGateScript) + '(?<Arguments>[^\r\n]*)\r?\n(?<Next>(?:[^\r\n]*\r?\n){2})'))
                if ($manifestGateCalls.Count -eq 0) { "${manifestGateFile}: немає виклику $manifestGateScript" }
                foreach ($manifestGateCall in $manifestGateCalls) {
                    if ($manifestGateCall.Groups['Arguments'].Value -notmatch '(?:^|\s)-FailOnDrift(?:\s|$)') {
                        "${manifestGateFile}: $manifestGateScript без -FailOnDrift"
                    }
                    if ($manifestGateFile -like '*.yml' -and -not $manifestGateCall.Groups['Next'].Value.Contains('::error::')) {
                        "${manifestGateFile}: після $manifestGateScript немає рядка ::error::"
                    }
                }
            }
        }
    )
    Test-BRAVOCondition `
        -Condition ($manifestGateProblems.Count -eq 0) `
        -Name "ReleasePolicy/ManifestGatesFailOnDrift" `
        -Failure "гейти маніфестів мусять викликати скрипти з -FailOnDrift, а ci.yml — виводити ::error::; порушення: $($manifestGateProblems -join ' | ')"

    # P2.7 аудиту: дрібні зауваження документації. Дерево каталогів мало
    # дублікат "BRAVO_*.ps1" двома окремими рядками; додано матрицю
    # діагностики за кодом завершення (розділ 12).
    $readmeTextForDocFixes = [IO.File]::ReadAllText(
        (Join-Path $root "README.md"),
        [Text.Encoding]::UTF8
    )
    Test-BRAVOCondition `
        -Condition (
            ([regex]::Matches($readmeTextForDocFixes, [regex]::Escape('BRAVO_*.ps1')).Count -eq 0) -and
            $readmeTextForDocFixes.Contains("credentialInitializationError") -and
            $readmeTextForDocFixes.Contains('| `31` |') -and
            $readmeTextForDocFixes.Contains('| `90` |')
        ) `
        -Name "Documentation/ReadmeDirectoryTreeAndTroubleshootingMatrix" `
        -Failure "README.md не повинен містити дублікат-заглушку 'BRAVO_*.ps1' і має містити матрицю діагностики за кодом завершення"

    # Зовнішнє рев'ю 2026-08-05, P1: README описував модель довіри до Tools
    # як trust-on-first-use і радив "видаліть TOOLS_INTEGRITY.json, щоб
    # прийняти нову базову лінію". Код на той момент уже блокував запуск за
    # TOOLS_MANIFEST.json. Небезпека не теоретична: адміністратор, який
    # після security-алерту сумлінно виконає застарілу інструкцію, власноруч
    # легітимізує підмінений бінарник. Документація не повинна пропонувати
    # процедуру, яка вимикає діючий контроль безпеки.
    Test-BRAVOCondition `
        -Condition (
            $readmeTextForDocFixes.Contains("TOOLS_MANIFEST.json") -and
            $readmeTextForDocFixes.Contains("Enforce") -and
            $readmeTextForDocFixes.Contains("Update-BRAVOToolsManifest.ps1")
        ) `
        -Name "Documentation/ReadmeDescribesManifestToolTrust" `
        -Failure "README.md має описувати саме TOOLS_MANIFEST.json + режим Enforce як модель довіри до Tools, із посиланням на ci\Update-BRAVOToolsManifest.ps1"

    # Та сама вимога з іншого боку: README не має радити видалення жодного
    # з маніфестів як спосіб "полагодити" помилку цілісності.
    Test-BRAVOCondition `
        -Condition (
            -not [regex]::IsMatch(
                $readmeTextForDocFixes,
                '(?i)видал[а-яіїєґ]*\s+(файл\s+)?`?(TOOLS_INTEGRITY|TOOLS_MANIFEST|RUNTIME_MANIFEST)'
            )
        ) `
        -Name "Documentation/ReadmeNeverAdvisesDeletingManifest" `
        -Failure "README.md не повинен радити видаляти маніфест цілісності — це вимикає перевірку, а не усуває причину"

    # T026: README (розділи 3.3 і «Оновлення з 5.2.2») та OPERATIONS.md
    # (розділ 40, «Archive preflight») після 5.2.4 описували поведінку 5.2.3:
    # below-floor при достатній оцінці нібито БЛОКУЄ архівацію причиною
    # BelowFloorEstimateNotPeakSafe, а компонент без історії «пропускається»
    # оцінкою. З 5.2.4 Resolve-BRAVOArchiveSpaceDecision передає
    # класифікатору RequirementPolicy='ArchivePeakSafe', і відома вимога, що
    # вміщається, дає WARNING BelowHealthFloorButRequirementSatisfied без
    # блокування (Archive/A24). Застаріла обіцянка блоку штовхає оператора
    # знижувати поріг або звільняти місце без потреби.
    #
    # Перевірка прив'язана до коду, а не до зафіксованих рядків: політику
    # Archive, назву політики, яка блокує below-floor, і назви причин вона
    # ВИТЯГУЄ з production-коду. Тож вона падає, якщо (а) Archive перейде на
    # блокуючу політику, (б) у класифікаторі зміниться назва політики чи
    # причини, а документація лишиться старою, або (в) документація
    # розійдеться з кодом.
    $diskSpaceModuleTextForDoc = [IO.File]::ReadAllText(
        (Join-Path $root "modules\BRAVO.DiskSpace\BRAVO.DiskSpace.psm1"),
        [Text.Encoding]::UTF8
    )
    $archiveRuntimeTextForDiskSpaceDoc = [IO.File]::ReadAllText(
        (Join-Path $root "modules\BRAVO.Archive\BRAVO.Archive.Runtime.ps1"),
        [Text.Encoding]::UTF8
    )
    $operationsTextForDiskSpaceDoc = [IO.File]::ReadAllText(
        (Join-Path $root "OPERATIONS.md"),
        [Text.Encoding]::UTF8
    )
    # Рядки коментарів не враховуються: якір на початок рядка + лише пробіли.
    $archivePolicyMatches = [regex]::Matches(
        $archiveRuntimeTextForDiskSpaceDoc,
        "(?m)^\s*RequirementPolicy\s*=\s*'([A-Za-z]+)'\s*$"
    )
    $archiveRequirementPolicy = if ($archivePolicyMatches.Count -eq 1) { $archivePolicyMatches[0].Groups[1].Value } else { $null }
    $blockingBelowFloorMatch = [regex]::Match(
        $diskSpaceModuleTextForDoc,
        "if \(\`$RequirementPolicy -eq '([A-Za-z]+)'\) \{\s*\`$groupStatus = 'Error'; \`$groupBlocks = \`$true; \`$groupReason = '([A-Za-z]+)'"
    )
    $satisfiedBelowFloorMatches = [regex]::Matches(
        $diskSpaceModuleTextForDoc,
        "\`$groupStatus = 'Warning'; \`$groupBlocks = \`$false; \`$groupReason = '([A-Za-z]+)'"
    )
    $requirementNotMetMatches = [regex]::Matches(
        $diskSpaceModuleTextForDoc,
        "\`$groupStatus = 'Error'; \`$groupBlocks = \`$true; \`$groupReason = '(EstimatedRequirementNotMet)'"
    )
    $diskSpaceContractExtracted = (
        -not [string]::IsNullOrEmpty($archiveRequirementPolicy) -and
        $blockingBelowFloorMatch.Success -and
        $satisfiedBelowFloorMatches.Count -eq 1 -and
        $requirementNotMetMatches.Count -ge 1
    )
    $diskSpaceDocsMatchCode = $false
    if ($diskSpaceContractExtracted) {
        $blockingBelowFloorPolicy = $blockingBelowFloorMatch.Groups[1].Value
        $blockingBelowFloorReason = $blockingBelowFloorMatch.Groups[2].Value
        $satisfiedBelowFloorReason = $satisfiedBelowFloorMatches[0].Groups[1].Value
        $staleBlockPattern = '(?i)блок[а-яіїєґ'']*[^.;]{0,200}' + [regex]::Escape($blockingBelowFloorReason)
        $staleBootstrapPattern = '(?i)без\s+(валідної\s+)?історії[^.]{0,120}пропускається'
        # Семантика, а не лише наявність назви: кожне ВИЗНАЧЕННЯ причини
        # виконаної вимоги — рядок таблиці README чи пункт-визначення
        # "- **`<причина>`**" в OPERATIONS — має описувати її як неблокуючу
        # і не приписувати їй блокування; хоча б одне визначення мусить бути.
        $satisfiedReasonToken = '`' + $satisfiedBelowFloorReason + '`'
        $satisfiedDefinitionPattern = '(?m)^\|[^\r\n]*' + [regex]::Escape($satisfiedReasonToken) + '[^\r\n]*|^- \*\*' + [regex]::Escape($satisfiedReasonToken) + '\*\*(?:[^\r\n]*\r?\n(?!- |\r?\n))*[^\r\n]*'
        $satisfiedClaimsBlockPattern = '(?i)(?<![Нн]е\s)(?<![Нн]е\s\*\*)\bблоку(є|ється|ють)\b|Blocks=True|\*\*зупиня'
        $satisfiedStatesNonBlockingPattern = '(?i)не\s+блоку|Blocks=False'
        $diskSpaceDocsMatchCode = ($archiveRequirementPolicy -ne $blockingBelowFloorPolicy)
        foreach ($diskSpaceDocText in @($readmeTextForDocFixes, $operationsTextForDiskSpaceDoc)) {
            if (-not $diskSpaceDocText.Contains($archiveRequirementPolicy) -or
                -not $diskSpaceDocText.Contains($satisfiedBelowFloorReason) -or
                -not $diskSpaceDocText.Contains('EstimatedRequirementNotMet') -or
                [regex]::IsMatch($diskSpaceDocText, $staleBlockPattern) -or
                [regex]::IsMatch($diskSpaceDocText, $staleBootstrapPattern) -or
                [regex]::Matches($diskSpaceDocText, $satisfiedDefinitionPattern).Count -eq 0) {
                $diskSpaceDocsMatchCode = $false
            }
            foreach ($satisfiedDefinition in [regex]::Matches($diskSpaceDocText, $satisfiedDefinitionPattern)) {
                if (-not [regex]::IsMatch($satisfiedDefinition.Value, $satisfiedStatesNonBlockingPattern) -or
                    [regex]::IsMatch($satisfiedDefinition.Value, $satisfiedClaimsBlockPattern)) {
                    $diskSpaceDocsMatchCode = $false
                }
            }
        }
    }
    Test-BRAVOCondition `
        -Condition ($diskSpaceContractExtracted -and $diskSpaceDocsMatchCode) `
        -Name "Documentation/ReadmeArchiveBelowFloorMatchesPeakSafePolicy" `
        -Failure "README.md і OPERATIONS.md мають описувати поточну політику Archive (RequirementPolicy з BRAVO.Archive.Runtime.ps1, не блокуючу below-floor у BRAVO.DiskSpace.psm1): below-floor при виконаній вимозі — WARNING $(if ($satisfiedBelowFloorMatches.Count -gt 0) { $satisfiedBelowFloorMatches[0].Groups[1].Value } else { '<не знайдено в коді>' }) без блокування, блокує EstimatedRequirementNotMet; без обіцянки блоку $(if ($blockingBelowFloorMatch.Success) { $blockingBelowFloorMatch.Groups[2].Value } else { '<не знайдено в коді>' }) і без тези, що компонент без історії пропускається оцінкою. Витягнуто з коду: policy=$archiveRequirementPolicy"

    # Зовнішнє рев'ю 2026-08-05, P1: SECURITY.md публікував порядок
    # повідомлення про вразливості із заглушками "[заповнити]" замість SLA.
    # Політика без строків не є політикою.
    $securityTextForContact = [IO.File]::ReadAllText(
        (Join-Path $root "SECURITY.md"),
        [Text.Encoding]::UTF8
    )
    Test-BRAVOCondition `
        -Condition (-not $securityTextForContact.Contains("[заповнити]")) `
        -Name "Documentation/SecurityPolicyHasNoPlaceholders" `
        -Failure "SECURITY.md не повинен містити заглушок '[заповнити]' — контакт і строки реакції мають бути конкретними"

    # Зовнішнє рев'ю 2026-08-05: операторський runbook. README пояснює, як
    # налаштувати; OPERATIONS.md — що робити, коли вже зламалось. Найдорожча
    # помилка в історії цього репозиторію (застаріла порада видалити
    # TOOLS_INTEGRITY.json) належала саме до категорії "чого не робити", якої
    # в документації не існувало як окремого розділу.
    $operationsPath = Join-Path $root "OPERATIONS.md"
    Test-BRAVOCondition `
        -Condition (Test-Path -LiteralPath $operationsPath -PathType Leaf) `
        -Name "Documentation/OperationsRunbookExists" `
        -Failure "OPERATIONS.md має існувати в корені репозиторію"
    if (Test-Path -LiteralPath $operationsPath -PathType Leaf) {
        $operationsText = [IO.File]::ReadAllText($operationsPath, [Text.Encoding]::UTF8)

        # Кожен код контракту BRAVO.ExitCodes, який реально може побачити
        # оператор, повинен мати розділ у runbook. 0 і 10 — успішні, їх не
        # діагностують; решта означає, що щось потребує рішення людини.
        $runbookCodes = @('20', '30', '31', '32', '33', '34', '35', '40', '41', '50', '51', '60', '70', '90')
        $missingCodes = @(
            $runbookCodes | Where-Object { -not $operationsText.Contains("## ``$_`` —") }
        )
        Test-BRAVOCondition `
            -Condition ($missingCodes.Count -eq 0) `
            -Name "Documentation/OperationsRunbookCoversAllExitCodes" `
            -Failure "OPERATIONS.md має мати розділ для кожного коду завершення; відсутні: $($missingCodes -join ', ')"

        # Runbook без "чого не робити" — це переказ README іншими словами.
        # Саме цей розділ відрізняє його від матриці діагностики.
        Test-BRAVOCondition `
            -Condition (
                ([regex]::Matches($operationsText, '(?i)Чого (категорично )?не робити').Count -ge 8)
            ) `
            -Name "Documentation/OperationsRunbookStatesWhatNotToDo" `
            -Failure "OPERATIONS.md має містити розділ 'Чого не робити' для більшості сценаріїв — саме він відрізняє runbook від переліку симптомів"

        # Сценарії поза кодами завершення, які рев'ю вимагало окремо.
        $runbookScenarios = @(
            'ransomware',
            'Відновлення на чистий сервер',
            'Discovery',
            'fingerprint',
            'VSS',
            'SYSTEM'
        )
        $missingScenarios = @(
            $runbookScenarios | Where-Object { -not $operationsText.Contains($_) }
        )
        Test-BRAVOCondition `
            -Condition ($missingScenarios.Count -eq 0) `
            -Name "Documentation/OperationsRunbookCoversCriticalScenarios" `
            -Failure "OPERATIONS.md має покривати сценарії поза кодами завершення; відсутні: $($missingScenarios -join ', ')"

        # Та сама заборона, що й для README, але runbook читають саме в стані
        # інциденту — там порада видалити маніфест найнебезпечніша. Проста
        # заборона підрядка тут не працює: сам runbook мусить писати "не
        # видаляти TOOLS_MANIFEST.json". Тому перевіряємо кожне входження
        # окремо й вимагаємо, щоб перед ним стояло заперечення.
        $deleteManifestMentions = [regex]::Matches(
            $operationsText,
            '(?i)(?<negation>не\s+)?видал[а-яіїєґ]*[\s*`]+(файл[\s*`]+)?(TOOLS_INTEGRITY|TOOLS_MANIFEST|RUNTIME_MANIFEST)'
        )
        $affirmativeDeleteAdvice = @(
            $deleteManifestMentions | Where-Object { -not $_.Groups['negation'].Success }
        )
        Test-BRAVOCondition `
            -Condition ($affirmativeDeleteAdvice.Count -eq 0) `
            -Name "Documentation/OperationsRunbookNeverAdvisesDeletingManifest" `
            -Failure "OPERATIONS.md не повинен радити видаляти маніфест цілісності; знайдено без заперечення: $(($affirmativeDeleteAdvice | ForEach-Object { $_.Value }) -join '; ')"
    }

    # THREAT_MODEL.md — та сама категорія дефекту, що й README у PR #19:
    # документ описував залишкові ризики, які код уже закрив (коди 34 і 35,
    # SecureString). Модель загроз, що перебільшує ризик, шкодить не менше
    # за ту, що применшує: власник ухвалює інфраструктурні рішення саме за
    # її списком пріоритетів.
    $threatModelText = [IO.File]::ReadAllText(
        (Join-Path $root "THREAT_MODEL.md"),
        [Text.Encoding]::UTF8
    )
    $closedControls = @(
        @{ Marker = '`34`'; What = 'блокування послаблених перемикачів безпеки' },
        @{ Marker = '`35`'; What = 'блокування відкату версії' },
        @{ Marker = 'SecureString'; What = 'секрет як SecureString' }
    )
    $unmentionedControls = @(
        $closedControls | Where-Object { -not $threatModelText.Contains($_.Marker) }
    )
    Test-BRAVOCondition `
        -Condition ($unmentionedControls.Count -eq 0) `
        -Name "Documentation/ThreatModelReflectsImplementedControls" `
        -Failure "THREAT_MODEL.md має описувати вже реалізовані контролі; не згадані: $(($unmentionedControls | ForEach-Object { $_.What }) -join '; ')"

    # Конкретні застарілі твердження, які вже були в документі й описували
    # закритий ризик як відкритий.
    $staleThreatClaims = @(
        'Downgrade **не блокується**',
        'Секрет проходить через звичайний .NET `string`'
    )
    $foundStaleClaims = @(
        $staleThreatClaims | Where-Object { $threatModelText.Contains($_) }
    )
    Test-BRAVOCondition `
        -Condition ($foundStaleClaims.Count -eq 0) `
        -Name "Documentation/ThreatModelHasNoStaleResidualRisk" `
        -Failure "THREAT_MODEL.md містить твердження про залишковий ризик, який код уже закрив: $($foundStaleClaims -join '; ')"
    } catch { Register-BRAVOSelfTestSectionFault -ErrorRecord $_ } finally { Complete-BRAVOSelfTestSection -Name 'Governance/ReleasePolicy' } }
if (Enter-BRAVOSelfTestSection -Name 'Governance/RequiredChecksListCoversCiWorkflowJobs') { try {

# =====================================================================
# T027: посилання в документації ведуть на те, що існує
# =====================================================================
# Аудит 5.2.4 знайшов у документах перейменовані функції, неіснуючі шляхи
# й биті посилання; ручна звірка після кожного перейменування файлу,
# функції чи заголовка не масштабується. Посилання розрізняються за родом,
# бо в різних родів різна правильна відповідь на «ціль не існує»:
#  1. Навігаційне посилання `[текст](ціль)` / reference-визначення — у
#     ВСІХ tracked *.md, включно з історичними: клікабельне посилання
#     мусить вести на наявний файл/каталог і наявний #якір (slug ATX- чи
#     Setext-заголовка за алгоритмом GitHub або явний `<a id|name>`)
#     незалежно від віку документа; `[текст][мітка]` мусить мати
#     визначення мітки в тому самому документі. Шлях з `/` — від кореня
#     репозиторію (як на GitHub), `//хост` — зовнішній, `?запит` —
#     не частина шляху.
#  2. Посилання на код в inline-коді живих документів (`Verb-Noun`,
#     `шлях.ps1 -Аргумент`, `VERSION.json`, `modules/...`, `BRAVO.Модуль`)
#     — функція мусить бути оголошена в робочому коді (не в self-test-і;
#     що вважається функцією — див. Find-BRAVODocReferenceProblem),
#     файл/каталог — tracked, модуль — каталогом у modules/.
#     Історичні документи (CHANGELOG, ROADMAP, TODO_FEATURES, docs/ з
#     датованими evidence/runbook/design) свідомо називають
#     старі й заплановані назви та не перевіряються.
#  3. Літеральний приклад — fenced-блок (зокрема в пункті списку),
#     HTML-коментар, екранована розмітка (`\[`), placeholder (<...>, %VAR%,
#     $var), wildcard, абсолютний або runtime-шлях (LOGS\, C:\...) — не є
#     посиланням на репозиторій і не перевіряється за побудовою.
#  4. Історична, запланована чи зовнішня згадка в живому документі —
#     лише через реєстр винятків нижче, з категорією. Реєстр перевіряється
#     сам: виняток, який більше ніде не згадується, або ціль, яка тепер
#     існує в репозиторії, — провал, тож реєстр не накопичує мертвих
#     записів і не маскує справжні посилання.
#  5. Номер розділу — лише коли документ-ціль названо явно поруч
#     (`SECURITY.md` розділ 3, розділ 6.1 README.md, RELEASE_CHECKLIST
#     §1.1, `X.md`, розділи 2 і 5.3 — кожен номер переліку, зокрема
#     записаний inline-кодом: розділ `40`) або `§N` без
#     назви документа (той самий документ). Голе
#     «розділ N» і «README, розділ N» без .md не перевіряються:
#     живі документи так посилаються і на власні розділи, і на розділи
#     README, тож ціль механічно неоднозначна.
# Усі роди читають документ через спільний шар розбору Markdown (див.
# Get-BRAVODocModel нижче), а не сирий текст. Кожна перевірка повідомляє
# `файл:рядок` і має негативний контроль на фікстурі: для кожного
# правила розбору — бите посилання, яке мусить знайтись, і сусідній
# валідний або нерендерний випадок, який не мусить. Блок у & { }, щоб
# допоміжні функції не лишались у сесії.
& {
    # ---- Канонічний шар розбору Markdown -------------------------------
    # Жодна перевірка нижче не шукає посилання в сирому тексті: спершу
    # документ нормалізується за семантикою рендера GitHub (CommonMark), і
    # всі роди посилань, якорі й номери розділів витягуються з цієї моделі.
    # Так кожне правило рендера описане рівно один раз, а не повторюється
    # (з різними дірками) у регулярному виразі кожної перевірки.
    #  Рівень блоків (Get-BRAVODocModel, по рядках):
    #   - fenced-блок ``` / ~~~: відкривальний fence має відступ до 3
    #     пробілів ВІДНОСНО контейнера — вмісту пункту списку (`1. `, `- `)
    #     чи цитати (`>`), тож блок усередині пункту списку з відступом 4
    #     теж код; info-рядок ```-fence не містить бектиків; закриває лише
    #     той самий символ не коротшої довжини без info-рядка (вкладений
    #     коротший fence лишається вмістом); рядок із відступом меншим за
    #     контейнер (або з меншою глибиною цитати) завершує контейнер, а
    #     з ним і fenced-блок;
    #     Кореневий fence із відступом 1–3 не закривається рядком із
    #     меншим відступом (CommonMark знімає лише наявний відступ);
    #     усередині блоку знімається рівно стільки `>`, скільки мав
    #     відкривальний рядок (глибший `> ```` — вміст, а не закриття);
    #   - HTML-коментар, що починає рядок (`<!--` … до рядка з `-->`,
    #     одно- чи багаторядковий), — HTML-блок: увесь не рендериться;
    #   - такі рядки позначено IsCode; решта отримує роль Kind (Heading —
    #     ATX-заголовок і в пункті списку чи цитаті, Break — лінія чи
    #     Setext-підкреслення, Start — новий пункт списку чи початок
    #     цитати, Text) і групується в абзаци, які межа блоку розриває:
    #     inline-розбір (бектики, дужки) не переходить через заголовок,
    #     лінію чи новий пункт/цитату.
    #  Рівень абзацу (Get-BRAVODocInlineProjection, зліва направо, як
    #  парсер inline-розмітки): backslash-екранування ASCII-пунктуації
    #  (`\[` не відкриває посилання, `\`` — inline-код); серія бектиків
    #  будь-якої довжини відкриває inline-код, який закриває рівно така
    #  сама серія (без пари — літеральні бектики); `<!-- … -->` усередині
    #  абзацу (зокрема через кілька рядків). Абзац має три проєкції ОДНАКОВОЇ
    #  довжини: Text — сирий; Visible — HTML-коментарі замінено пробілами;
    #  Masked — додатково inline-код замінено пробілами, а екрановані пари
    #  — `__`. Синтаксис посилань шукається в Masked, ціль береться з Text
    #  за тією самою позицією. CodeSpans — вміст inline-коду з позицією.
    #  Свідомо НЕ моделюється (відомі межі; помилка тут дає або зайвий
    #  провал, який видно, або пропуск у рідкісній розмітці):
    #   - відступний code block (4 пробіли поза контейнером) — без повного
    #     розбору лінивих продовжень його не відрізнити від продовження
    #     пункту, а помилка в бік «код» ховала б справжні посилання;
    #   - цитата всередині пункту списку (`1. ` → `    > …`) — `>` після
    #     відступу контейнера не знімається; лінивий рядок абзацу з меншим
    #     відступом закриває пункт; нумерований пункт з номером ≠ 1 теж
    #     вважається початком блоку (у CommonMark він не перериває абзац);
    #   - номер розділу в заголовку-версії `## [5.2.4]` не рахується
    #     (у репозиторії такого стилю немає; `5)` і `3\.` рахуються);
    #   - HTML-блоки, крім коментарів (`<div>`, `<table>`), — вміст
    #     розбирається як Markdown; таблиці — як абзаци (`\|` у коді
    #     не обробляється);
    #   - autolink-и `<https://…>`, `href` в inline-HTML,
    #     посилання з переносом рядка всередині цілі й коротка форма
    #     reference-посилання `[мітка]` — не перевіряються;
    #   - Setext-заголовок, чий абзац починається з `<` чи `|`, не
    #     розпізнається (як HTML-блок чи таблиця).
    $docModelCache = @{}
    $docInlineTokenRegex = New-Object regex '\\[!-/:-@\[-`{-~]|`+|<!--[\s\S]*?-->'
    $docBacktickCloserRegex = @{}

    function Get-BRAVODocInlineProjection {
        param([string]$Text)
        $ranges = New-Object Collections.Generic.List[object]
        $spans = New-Object Collections.Generic.List[object]
        $pos = 0
        while ($pos -lt $Text.Length) {
            $m = $docInlineTokenRegex.Match($Text, $pos)
            if (-not $m.Success) { break }
            $first = $m.Value[0]
            if ($first -eq [char]'\') {
                $ranges.Add(([pscustomobject]@{ Start = $m.Index; Length = 2; Kind = 'Escape' }))
                $pos = $m.Index + 2
                continue
            }
            if ($first -eq [char]'<') {
                $ranges.Add(([pscustomobject]@{ Start = $m.Index; Length = $m.Length; Kind = 'Comment' }))
                $pos = $m.Index + $m.Length
                continue
            }
            # Серія бектиків: закриває перша серія рівно тієї самої довжини.
            $runLength = $m.Length
            if (-not $docBacktickCloserRegex.ContainsKey($runLength)) {
                $docBacktickCloserRegex[$runLength] = New-Object regex ('(?<!`)`{' + $runLength + '}(?!`)')
            }
            $close = $docBacktickCloserRegex[$runLength].Match($Text, $m.Index + $runLength)
            if (-not $close.Success) { $pos = $m.Index + $runLength; continue }
            $contentStart = $m.Index + $runLength
            $content = $Text.Substring($contentStart, $close.Index - $contentStart).Replace("`n", ' ')
            if ($content.Length -ge 2 -and $content.StartsWith(' ') -and $content.EndsWith(' ') -and $content.Trim().Length -gt 0) {
                $content = $content.Substring(1, $content.Length - 2)
            }
            $spans.Add(([pscustomobject]@{ Index = $contentStart; Content = $content; Start = $m.Index; End = $close.Index + $runLength }))
            $ranges.Add(([pscustomobject]@{ Start = $m.Index; Length = $close.Index + $runLength - $m.Index; Kind = 'Code' }))
            $pos = $close.Index + $runLength
        }
        $masked = New-Object Text.StringBuilder
        $visible = New-Object Text.StringBuilder
        $cursor = 0
        foreach ($r in $ranges) {
            $plain = $Text.Substring($cursor, $r.Start - $cursor)
            [void]$masked.Append($plain)
            [void]$visible.Append($plain)
            $segment = $Text.Substring($r.Start, $r.Length)
            $blank = [regex]::Replace($segment, '[^\n]', ' ')
            if ($r.Kind -eq 'Escape') { [void]$masked.Append('__'); [void]$visible.Append($segment) }
            elseif ($r.Kind -eq 'Comment') { [void]$masked.Append($blank); [void]$visible.Append($blank) }
            else { [void]$masked.Append($blank); [void]$visible.Append($segment) }
            $cursor = $r.Start + $r.Length
        }
        [void]$masked.Append($Text.Substring($cursor))
        [void]$visible.Append($Text.Substring($cursor))
        return [pscustomobject]@{ Masked = $masked.ToString(); Visible = $visible.ToString(); CodeSpans = $spans }
    }

    function Get-BRAVODocModel {
        param([string]$FullPath)
        $source = [IO.File]::ReadAllText($FullPath, [Text.Encoding]::UTF8)
        if ($docModelCache.ContainsKey($FullPath) -and [string]::Equals($docModelCache[$FullPath].Source, $source, [StringComparison]::Ordinal)) {
            return $docModelCache[$FullPath]
        }
        $rawLines = [regex]::Split($source, '\r?\n')
        $lines = New-Object Collections.Generic.List[object]
        # Стек колонок вмісту відкритих пунктів списку.
        $containers = New-Object Collections.Generic.List[int]
        $fence = $null
        $inComment = $false
        $previousQuote = 0
        for ($i = 0; $i -lt $rawLines.Length; $i++) {
            $line = $rawLines[$i]
            if ($null -ne $fence) {
                # Усередині блоку знімається рівно стільки рівнів `>`, скільки
                # мав відкривальний fence: глибший `> ` — уже вміст блоку.
                $inner = $line
                $quoteHolds = $true
                for ($q = 0; $q -lt $fence.Quote; $q++) {
                    $quoteMarker = [regex]::Match($inner, '^ {0,3}> ?')
                    if (-not $quoteMarker.Success) { $quoteHolds = $false; break }
                    $inner = $inner.Substring($quoteMarker.Length)
                }
                $innerContent = $inner.Replace("`t", '    ')
                $innerBody = $innerContent.TrimStart(' ')
                $innerIndent = $innerContent.Length - $innerBody.Length
                if ($quoteHolds -and ($innerBody.Trim().Length -eq 0 -or $innerIndent -ge $fence.Indent)) {
                    $close = [regex]::Match($innerBody, '^(`{3,}|~{3,})\s*$')
                    if ($innerIndent - $fence.Indent -le 3 -and $close.Success -and
                        $close.Groups[1].Value[0] -eq $fence.FenceChar -and $close.Groups[1].Value.Length -ge $fence.FenceLength) {
                        $fence = $null
                    }
                    $lines.Add(([pscustomobject]@{ Number = $i + 1; Text = $line; IsCode = $true; Kind = 'Code'; Block = $null; Container = 0; Quote = 0 }))
                    continue
                }
                # Контейнер (пункт списку чи цитата) скінчився — з ним і блок;
                # цей рядок розбирається далі як звичайний.
                $fence = $null
            }
            $quote = [regex]::Match($line, '^(?: {0,3}> ?)*')
            $quoteDepth = $quote.Value.Split('>').Length - 1
            $content = $line.Substring($quote.Length).Replace("`t", '    ')
            $body = $content.TrimStart(' ')
            $indent = $content.Length - $body.Length
            $blank = ($body.Trim().Length -eq 0)
            if ($inComment) {
                if ($line.Contains('-->')) { $inComment = $false }
                $lines.Add(([pscustomobject]@{ Number = $i + 1; Text = $line; IsCode = $true; Kind = 'Code'; Block = $null; Container = 0; Quote = 0 }))
                continue
            }
            if ($blank) {
                $previousQuote = $quoteDepth
                $lines.Add(([pscustomobject]@{ Number = $i + 1; Text = $line; IsCode = $false; Kind = 'Blank'; Block = ''; Container = 0; Quote = $quoteDepth }))
                continue
            }
            while ($containers.Count -gt 0 -and $indent -lt $containers[$containers.Count - 1]) { $containers.RemoveAt($containers.Count - 1) }
            $base = 0
            if ($containers.Count -gt 0) { $base = $containers[$containers.Count - 1] }
            $column = $indent
            $rest = $body
            $startsItem = $false
            if ($indent - $base -le 3) {
                # Маркери пунктів (зокрема вкладені в одному рядку: `- 1. `).
                # Горизонтальна лінія `- - -` / `***` — не пункт.
                while ($rest -notmatch '^([-*_])(?:\s*\1){2,}\s*$') {
                    $marker = [regex]::Match($rest, '^(?:[-*+]|\d{1,9}[.)])( {1,4})(?=\S)')
                    if (-not $marker.Success) { break }
                    $column += $marker.Length
                    $containers.Add($column)
                    $base = $column
                    $rest = $rest.Substring($marker.Length)
                    $startsItem = $true
                }
            }
            # Kind — роль рядка на рівні блоків (після зняття `>` і відступу
            # контейнера): Heading (ATX), Break (лінія або Setext-
            # підкреслення), Start (новий пункт списку чи початок цитати —
            # новий блок, inline-розбір не з'єднується з попереднім), Text.
            # Block — вміст рядка для розпізнавання заголовків.
            $kind = 'Text'
            $block = $null
            if ($column - $base -le 3) {
                $block = $rest
                if ($rest -match '^#{1,6}(\s|$)') { $kind = 'Heading' }
                elseif ($rest -match '^(=+|-+)\s*$' -or $rest -match '^([-*_])(?:\s*\1){2,}\s*$') { $kind = 'Break' }
                elseif ($startsItem -or $quoteDepth -gt $previousQuote) { $kind = 'Start' }
            }
            $previousQuote = $quoteDepth
            if ($kind -ne 'Heading' -and $kind -ne 'Break') {
                if ($column - $base -le 3) {
                    $open = [regex]::Match($rest, '^(`{3,}(?=[^`]*$)|~{3,})')
                    if ($open.Success) {
                        $fence = [pscustomobject]@{
                            FenceChar = $open.Groups[1].Value[0]; FenceLength = $open.Groups[1].Value.Length
                            Indent = $base; Quote = $quoteDepth
                        }
                        $lines.Add(([pscustomobject]@{ Number = $i + 1; Text = $line; IsCode = $true; Kind = 'Code'; Block = $null; Container = 0; Quote = 0 }))
                        continue
                    }
                    if ($rest.StartsWith('<!--')) {
                        $inComment = -not $rest.Substring(4).Contains('-->')
                        $lines.Add(([pscustomobject]@{ Number = $i + 1; Text = $line; IsCode = $true; Kind = 'Code'; Block = $null; Container = 0; Quote = 0 }))
                        continue
                    }
                }
            }
            $lines.Add(([pscustomobject]@{ Number = $i + 1; Text = $line; IsCode = $false; Kind = $kind; Block = $block; Container = $base; Quote = $quoteDepth }))
        }

        # Абзаци (послідовні непорожні рендерні рядки) як один текст із мапою
        # зсувів на номери рядків: посилання, inline-код і «розділ N
        # файл.md» переносяться на наступний рядок. Абзац (і з ним
        # inline-розбір: бектики й дужки не з'єднуються через межу блоку)
        # закінчують порожній рядок, код, ATX-заголовок (сам — окремий
        # однорядковий блок), лінія / Setext-підкреслення і початок нового
        # пункту списку чи цитати: reference-визначення одразу під
        # заголовком починає новий блок.
        $paragraphs = New-Object Collections.Generic.List[object]
        $current = New-Object Collections.Generic.List[object]
        $entries = New-Object Collections.Generic.List[object]
        $separator = [pscustomobject]@{ Number = 0; Text = ''; IsCode = $true }
        foreach ($line in $lines) {
            if ($line.Kind -eq 'Heading') {
                $entries.Add($separator)
                $entries.Add($line)
                $entries.Add($separator)
                continue
            }
            if ($line.Kind -eq 'Break') { $entries.Add($separator); continue }
            if ($line.Kind -eq 'Start') { $entries.Add($separator) }
            $entries.Add($line)
        }
        # Сторож наприкінці закриває останній абзац.
        $entries.Add(([pscustomobject]@{ Number = 0; Text = ''; IsCode = $true }))
        foreach ($entry in $entries) {
            if ($entry.IsCode -or [string]::IsNullOrEmpty($entry.Text.Trim())) {
                if ($current.Count -gt 0) {
                    $sb = New-Object Text.StringBuilder
                    $offsets = New-Object Collections.Generic.List[object]
                    foreach ($line in $current) {
                        $offsets.Add(([pscustomobject]@{ Offset = $sb.Length; Number = $line.Number }))
                        [void]$sb.Append($line.Text).Append("`n")
                    }
                    $paragraphText = $sb.ToString()
                    $projection = Get-BRAVODocInlineProjection -Text $paragraphText
                    $paragraphs.Add(([pscustomobject]@{
                                Lines = $current; Text = $paragraphText; Offsets = $offsets
                                Masked = $projection.Masked; Visible = $projection.Visible; CodeSpans = $projection.CodeSpans
                            }))
                    $current = New-Object Collections.Generic.List[object]
                }
                continue
            }
            $current.Add($entry)
        }
        $model = [pscustomobject]@{ Source = $source; Lines = $lines; Paragraphs = $paragraphs }
        $docModelCache[$FullPath] = $model
        return $model
    }

    # Slug заголовка як у GitHub: текст рендеру без розмітки. Вміст
    # inline-коду — літеральний текст (`<BackupRoot>` там не HTML-тег,
    # `_x_` — не курсив), тож його підміняємо заповнювачами до зачистки
    # посилань, HTML і emphasis і повертаємо перед фільтром символів.
    function Get-BRAVODocLinkAnchorSlug {
        param([string]$Text)
        $codeText = New-Object Collections.Generic.List[string]
        $protected = New-Object Text.StringBuilder
        $cursor = 0
        foreach ($span in (Get-BRAVODocInlineProjection -Text $Text).CodeSpans) {
            [void]$protected.Append($Text.Substring($cursor, $span.Start - $cursor))
            [void]$protected.Append([char](0xE000 + $codeText.Count))
            $codeText.Add($span.Content)
            $cursor = $span.End
        }
        [void]$protected.Append($Text.Substring($cursor))
        $t = [regex]::Replace($protected.ToString(), '!?\[([^\]]*)\]\([^)]*\)', '$1')
        $t = [regex]::Replace($t, '!?\[([^\]]*)\]\[[^\]]*\]', '$1')
        $t = [regex]::Replace($t, '<[^>]+>', '')
        # Сутності (`&amp;`, `&#x41;`) — як у рендері; у коді вони літеральні.
        $t = [Net.WebUtility]::HtmlDecode($t)
        $t = $t.Replace('`', '')
        $t = [regex]::Replace($t, '(\*\*|__)(.+?)\1', '$2')
        $t = [regex]::Replace($t, '(?<![\w])[*_](.+?)[*_](?![\w])', '$1')
        for ($k = 0; $k -lt $codeText.Count; $k++) { $t = $t.Replace([string][char](0xE000 + $k), $codeText[$k]) }
        $t = $t.Trim().ToLowerInvariant()
        $sb = New-Object Text.StringBuilder
        foreach ($ch in $t.ToCharArray()) {
            $category = [Globalization.CharUnicodeInfo]::GetUnicodeCategory($ch)
            if ($ch -eq '-' -or $ch -eq '_' -or [char]::IsLetterOrDigit($ch) -or
                $category -eq [Globalization.UnicodeCategory]::NonSpacingMark -or
                $category -eq [Globalization.UnicodeCategory]::SpacingCombiningMark -or
                $category -eq [Globalization.UnicodeCategory]::EnclosingMark -or
                $category -eq [Globalization.UnicodeCategory]::LetterNumber -or
                $category -eq [Globalization.UnicodeCategory]::OtherNumber) {
                [void]$sb.Append($ch)
            }
            elseif ($ch -eq ' ') {
                [void]$sb.Append('-')
            }
        }
        return $sb.ToString()
    }

    # Рядки документа з позначкою IsCode (fenced-блок або HTML-коментар).
    function Get-BRAVODocLinkLines {
        param([string]$FullPath)
        return ,((Get-BRAVODocModel -FullPath $FullPath).Lines)
    }

    function Get-BRAVODocParagraphs {
        param([string]$FullPath)
        return ,((Get-BRAVODocModel -FullPath $FullPath).Paragraphs)
    }

    function Get-BRAVODocParagraphLineNumber {
        param($Paragraph, [int]$Index)
        $lineNumber = $Paragraph.Offsets[0].Number
        foreach ($o in $Paragraph.Offsets) { if ($o.Offset -le $Index) { $lineNumber = $o.Number } }
        return $lineNumber
    }

    # Тексти заголовків документа в порядку появи: ATX (`# Текст`) і
    # Setext (рядки абзацу, підкреслені `===` або `---`). Рядок списку,
    # цитати, таблиці чи HTML перед `---` не є абзацом — там `---`
    # лишається горизонтальною лінією, як у GitHub.
    function Get-BRAVODocHeadingText {
        param([string]$FullPath)
        $headings = New-Object Collections.Generic.List[string]
        $paragraph = New-Object Collections.Generic.List[string]
        $paragraphKey = ''
        foreach ($entry in (Get-BRAVODocLinkLines -FullPath $FullPath)) {
            if ($entry.IsCode -or $entry.Kind -eq 'Blank') { $paragraph.Clear(); continue }
            # Заголовок — і в пункті списку чи цитаті (`> ## Відновлення`).
            if ($entry.Kind -eq 'Heading') {
                $atx = [regex]::Match($entry.Block, '^#{1,6}(?:\s+(.*?))?\s*#*\s*$')
                $headings.Add($atx.Groups[1].Value)
                $paragraph.Clear()
                continue
            }
            $key = '{0}/{1}' -f $entry.Container, $entry.Quote
            # Setext: підкреслення в тому самому контейнері, що й абзац.
            # `---` під пунктом списку (менший відступ) — лінія, як у GitHub.
            if ($entry.Kind -eq 'Break') {
                if ($paragraph.Count -gt 0 -and $key -eq $paragraphKey -and $entry.Block -match '^(=+|-+)\s*$') {
                    # Рядки багаторядкового Setext GitHub з'єднує переносом,
                    # який slug відкидає: «Multi line / setext» →
                    # multi-linesetext.
                    $headings.Add((($paragraph.ToArray()) -join "`n"))
                }
                $paragraph.Clear()
                continue
            }
            if ($null -eq $entry.Block) {
                if ($paragraph.Count -gt 0) { $paragraph.Add($entry.Text.Trim()) }
                continue
            }
            # Таблиця й HTML-блок під `---` лишаються собою.
            if ($entry.Block -match '^(<|\|)') { $paragraph.Clear(); continue }
            if ($entry.Kind -eq 'Start' -or $paragraph.Count -eq 0) {
                $paragraph.Clear()
                $paragraphKey = $key
            }
            $paragraph.Add($entry.Block.Trim())
        }
        return ,$headings
    }

    # Якорі документа. Slugs — зі заголовків за алгоритмом GitHub
    # (github-slugger): дубль отримує перший вільний суфікс -1, -2, …,
    # причому «вільний» — серед УСІХ уже виданих якорів, тож заголовки
    # `Foo`, `Foo-1`, `Foo` дають foo, foo-1, foo-2. Explicit — явні
    # `id=…` будь-якого тегу (`<h2 id>`, `<span id>`) і `<a name=…>` поза
    # кодом і коментарями: будь-який порядок
    # атрибутів, лапки "…", '…' або без лапок, регістр імен тегу й
    # атрибута не важить; значення зберігається дослівно.
    function Get-BRAVODocLinkAnchorSet {
        param([string]$FullPath)
        $slugs = New-Object 'Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
        $occurrences = New-Object 'Collections.Generic.Dictionary[string,int]' ([StringComparer]::Ordinal)
        foreach ($headingText in (Get-BRAVODocHeadingText -FullPath $FullPath)) {
            $originalSlug = Get-BRAVODocLinkAnchorSlug -Text $headingText
            $slug = $originalSlug
            while ($occurrences.ContainsKey($slug)) {
                $occurrences[$originalSlug] = $occurrences[$originalSlug] + 1
                $slug = '{0}-{1}' -f $originalSlug, $occurrences[$originalSlug]
            }
            $occurrences[$slug] = 0
            [void]$slugs.Add($slug)
        }
        $explicit = New-Object 'Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
        foreach ($paragraph in (Get-BRAVODocParagraphs -FullPath $FullPath)) {
            foreach ($tag in [regex]::Matches($paragraph.Masked, '(?i)<([a-z][a-z0-9-]*)(?=[\s/>])[^>]*>')) {
                $isAnchorTag = ($tag.Groups[1].Value -eq 'a')
                foreach ($attr in [regex]::Matches($tag.Value, '(?i)(?<=\s)(name|id)\s*=\s*(?:"([^"]*)"|''([^'']*)''|([^\s"''=<>`]+))')) {
                    if ($attr.Groups[1].Value -eq 'name' -and -not $isAnchorTag) { continue }
                    $value = $attr.Groups[2].Value + $attr.Groups[3].Value + $attr.Groups[4].Value
                    if ($value.Length -gt 0) { [void]$explicit.Add($value) }
                }
            }
        }
        return New-Object PSObject -Property @{ Slugs = $slugs; Explicit = $explicit }
    }

    # Відносні шляхи tracked-файлів + усі їхні каталоги-предки.
    function Get-BRAVODocKnownPathSet {
        param([string[]]$KnownPath)
        $known = New-Object 'Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
        foreach ($p in $KnownPath) {
            $parts = $p.Split('/')
            [void]$known.Add($p)
            for ($k = 1; $k -lt $parts.Length; $k++) {
                [void]$known.Add(($parts[0..($k - 1)] -join '/'))
            }
        }
        return ,$known
    }

    # Ціль посилання як URL відносно документа $MdPath: <…> і
    # backslash-екранування знято; схема чи //хост — External; шлях з `/`
    # — від кореня репозиторію (як на GitHub), інакше від каталогу
    # документа; ?запит відкидається, #фрагмент повертається окремо;
    # порожній шлях — сам документ. Спільне для навігаційних посилань і
    # назви документа-посилання в посиланні на розділ.
    function Resolve-BRAVODocLinkTarget {
        param([string]$MdPath, [string]$Target)
        $clean = $Target.Trim('<', '>')
        $clean = [regex]::Replace($clean, '\\([!-/:-@\[-`{-~])', '$1')
        $result = New-Object PSObject -Property @{ Target = $clean; External = $false; HasPath = $false; Resolved = $MdPath; Escapes = $false; Fragment = '' }
        if ($clean -match '^[A-Za-z][A-Za-z0-9+.-]*:' -or $clean.StartsWith('//')) { $result.External = $true; return $result }
        $pathPart = $clean
        $hashIndex = $clean.IndexOf('#')
        if ($hashIndex -ge 0) {
            $pathPart = $clean.Substring(0, $hashIndex)
            $result.Fragment = $clean.Substring($hashIndex + 1)
        }
        $queryIndex = $pathPart.IndexOf('?')
        if ($queryIndex -ge 0) { $pathPart = $pathPart.Substring(0, $queryIndex) }
        $pathPart = [Uri]::UnescapeDataString($pathPart)
        if ($pathPart.Length -eq 0) { return $result }
        $result.HasPath = $true
        $mdDir = ''
        if ($MdPath.Contains('/')) { $mdDir = $MdPath.Substring(0, $MdPath.LastIndexOf('/')) }
        $combined = $pathPart.TrimStart('/')
        if (-not $pathPart.StartsWith('/') -and $mdDir.Length -gt 0) { $combined = $mdDir + '/' + $pathPart }
        $segments = New-Object Collections.Generic.List[string]
        foreach ($segment in $combined.Split('/')) {
            if ($segment -eq '' -or $segment -eq '.') { continue }
            if ($segment -eq '..') {
                if ($segments.Count -eq 0) { $result.Escapes = $true; break }
                $segments.RemoveAt($segments.Count - 1)
                continue
            }
            $segments.Add($segment)
        }
        $result.Resolved = ($segments.ToArray() -join '/')
        return $result
    }

    # Позиції `[`, чия парна `]` (стек, один лінійний прохід) одразу
    # продовжується `(` або `[` — лише звідти може початися посилання.
    # Регулярний вираз посилання запускається тільки з цих позицій
    # (\G), тож довгий ряд незбалансованих `[` не дає квадратичного
    # перебору.
    function Get-BRAVODocBracketStart {
        param([string]$Text)
        $starts = New-Object Collections.Generic.List[int]
        $stack = New-Object Collections.Generic.Stack[int]
        # IndexOfAny замість [regex]::Matches: той самий лінійний прохід по
        # дужках без об'єкта Match на кожну дужку.
        $bracketChars = [char[]]@([char]'[', [char]']')
        $at = $Text.IndexOfAny($bracketChars)
        while ($at -ge 0) {
            if ($Text[$at] -eq [char]'[') { $stack.Push($at) }
            elseif ($stack.Count -gt 0) {
                $open = $stack.Pop()
                $next = $at + 1
                if ($next -lt $Text.Length -and ($Text[$next] -eq [char]'(' -or $Text[$next] -eq [char]'[')) { $starts.Add($open) }
            }
            $at = $Text.IndexOfAny($bracketChars, $at + 1)
        }
        $starts.Sort()
        return ,$starts
    }

    # Збіги якірного виразу з позицій-кандидатів зліва направо без
    # перекриття — як [regex]::Matches, але без спроб з кожного символу.
    function Find-BRAVODocAnchoredMatch {
        param([string]$Text, $Start, [regex]$Pattern)
        $found = New-Object Collections.Generic.List[object]
        $end = -1
        foreach ($s in $Start) {
            if ($s -lt $end) { continue }
            $m = $Pattern.Match($Text, $s)
            if ($m.Success) { $found.Add($m); $end = $m.Index + $m.Length }
        }
        return ,$found
    }

    # Рід 1. Повертає масив "файл:рядок: причина -> ціль" (порожній = OK).
    # Порівняння шляхів регістрозалежне, як на GitHub. Ціль розбирається як
    # URL: шлях?запит#фрагмент — запит відкидається, фрагмент звіряється з
    # якорями. Фрагмент порівнюється з явним id дослівно, а зі slug-ом
    # заголовка — у нижньому регістрі (slug завжди малими).
    function Find-BRAVOBrokenDocLink {
        param(
            [string]$Root,
            [string[]]$MarkdownPath,
            [string[]]$KnownPath
        )
        $known = Get-BRAVODocKnownPathSet -KnownPath $KnownPath
        $anchorCache = @{}
        $broken = New-Object Collections.Generic.List[string]
        # Заголовок посилання — у "…", '…' або (…), як і в reference-визначенні.
        $titlePattern = '("[^"]*"|''[^'']*''|\([^)]*\))'
        # Ціль без <…> може містити екрановані \( \) і один рівень
        # збалансованих дужок: [x](docs/spec(v2).md) — ціль docs/spec(v2).md.
        $destinationPattern = '(?:[^()\s\\]|\\.|\((?:[^()\s\\]|\\.)*\))+'
        # Текст посилання — з довільною вкладеністю збалансованих дужок
        # ([outer [inner [detail]]](x.md)): балансувальна група .NET.
        # Серії без дужок поглинаються атомарно цілими, тож незбалансований
        # ряд `[` не дає квадратичного перебору посимвольно.
        $linkTextPattern = '(?>[^\[\]]+|\[(?<bracket>)|\](?<-bracket>))*(?(bracket)(?!))'
        $linkPattern = '!?\[' + $linkTextPattern + '\]\(\s*(<[^>]*>|' + $destinationPattern + ')(?:\s+' + $titlePattern + ')?\s*\)'
        # [^1]: — визначення виноски, не посилання.
        $refPattern = '^\s{0,3}\[(?!\^)([^\]]+)\]:\s*(<[^>]*>|\S+)(\s+' + $titlePattern + ')?\s*$'
        # Використання reference-посилання: [текст][мітка] або [мітка][].
        # Коротку форму [мітка] не перевіряємо: її не відрізнити від
        # звичайного тексту в квадратних дужках.
        $refUsePattern = '!?\[(' + $linkTextPattern + ')\]\[([^\]]*)\]'
        $anchoredLinkRegex = New-Object regex ('\G' + $linkPattern)
        $anchoredRefUseRegex = New-Object regex ('\G' + $refUsePattern)
        foreach ($mdPath in $MarkdownPath) {
            # Мітки нормалізуються як у CommonMark: регістр і пробіли не важать.
            $refDefined = New-Object 'Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
            $refUsed = New-Object Collections.Generic.List[object]
            foreach ($paragraph in (Get-BRAVODocParagraphs -FullPath (Join-Path $Root $mdPath))) {
                $targets = New-Object Collections.Generic.List[object]
                # Синтаксис — у Masked (без коду, коментарів, екранувань),
                # значення — з сирого тексту за тією самою позицією.
                $blockText = $paragraph.Masked
                $bracketStarts = Get-BRAVODocBracketStart -Text $blockText
                $inlineLinkMatches = Find-BRAVODocAnchoredMatch -Text $blockText -Start $bracketStarts -Pattern $anchoredLinkRegex
                $refUseMatches = Find-BRAVODocAnchoredMatch -Text $blockText -Start $bracketStarts -Pattern $anchoredRefUseRegex
                foreach ($m in $inlineLinkMatches) {
                    $lineNumber = Get-BRAVODocParagraphLineNumber -Paragraph $paragraph -Index $m.Groups[1].Index
                    $targets.Add((New-Object PSObject -Property @{ Number = $lineNumber; Target = $paragraph.Text.Substring($m.Groups[1].Index, $m.Groups[1].Length) }))
                }
                foreach ($m in $refUseMatches) {
                    $linkText = $paragraph.Text.Substring($m.Groups[1].Index, $m.Groups[1].Length)
                    $label = $paragraph.Text.Substring($m.Groups[2].Index, $m.Groups[2].Length)
                    if ($label.Trim().Length -eq 0) { $label = $linkText }
                    # CommonMark: [текст][мітка] без визначення рендериться як
                    # звичайний текст, тож дужки в прозі (`$m[0][1]`,
                    # `[A-Z][a-z]+`) не є посиланням. Биттям вважаємо лише те,
                    # що схоже на задум автора: мітка без regex-метасимволів
                    # і зі словом (дві літери поспіль) або числова мітка при
                    # тексті зі словом ([посібник][1]). Виноска `[^1]` має
                    # метасимвол `^` і теж не є reference-посиланням.
                    if ($label -match '[\\^$*+?{}|()]' -or
                        -not ($label -match '\p{L}{2}' -or ($label -match '^\s*\d+\s*$' -and $linkText -match '\p{L}{2}'))) { continue }
                    $lineNumber = Get-BRAVODocParagraphLineNumber -Paragraph $paragraph -Index $m.Index
                    $refUsed.Add((New-Object PSObject -Property @{ Number = $lineNumber; Label = $label }))
                }
                # Reference-визначення валідні лише на початку абзацу —
                # зокрема в цитаті чи пункті списку (`> [x]: ціль`,
                # `- [x]: ціль`): префікс контейнера знімається.
                for ($k = 0; $k -lt $paragraph.Lines.Count; $k++) {
                    $entry = $paragraph.Lines[$k]
                    $lineOffset = $paragraph.Offsets[$k].Offset
                    $prefix = 0
                    if ($null -ne $entry.Block -and $entry.Text.EndsWith($entry.Block)) { $prefix = $entry.Text.Length - $entry.Block.Length }
                    $ref = [regex]::Match($blockText.Substring($lineOffset + $prefix, $entry.Text.Length - $prefix), $refPattern)
                    if (-not $ref.Success) { break }
                    $refLabel = $entry.Text.Substring($prefix + $ref.Groups[1].Index, $ref.Groups[1].Length)
                    [void]$refDefined.Add(([regex]::Replace($refLabel.Trim(), '\s+', ' ')).ToLowerInvariant())
                    $targets.Add((New-Object PSObject -Property @{ Number = $entry.Number; Target = $entry.Text.Substring($prefix + $ref.Groups[2].Index, $ref.Groups[2].Length) }))
                }

                foreach ($item in $targets) {
                    $link = Resolve-BRAVODocLinkTarget -MdPath $mdPath -Target $item.Target
                    if ($link.External) { continue }
                    $target = $link.Target
                    $resolved = $link.Resolved
                    $fragment = $link.Fragment
                    if ($link.HasPath -and ($link.Escapes -or $resolved.Length -eq 0 -or -not $known.Contains($resolved))) {
                        $broken.Add(('{0}:{1}: файл не існує -> {2}' -f $mdPath, $item.Number, $target))
                        continue
                    }
                    # Розширення Markdown — без урахування регістру (GitHub
                    # рендерить і GUIDE.MD), як і при відборі документів.
                    if ($fragment.Length -gt 0 -and $resolved -match '\.md$' -and
                        (Test-Path -LiteralPath (Join-Path $Root $resolved) -PathType Leaf)) {
                        if (-not $anchorCache.ContainsKey($resolved)) {
                            $anchorCache[$resolved] = Get-BRAVODocLinkAnchorSet -FullPath (Join-Path $Root $resolved)
                        }
                        $wanted = [Uri]::UnescapeDataString($fragment)
                        if (-not $anchorCache[$resolved].Explicit.Contains($wanted) -and
                            -not $anchorCache[$resolved].Slugs.Contains($wanted.ToLowerInvariant())) {
                            $broken.Add(('{0}:{1}: якір не існує -> {2}' -f $mdPath, $item.Number, $target))
                        }
                    }
                }
            }
            foreach ($use in $refUsed) {
                $key = ([regex]::Replace($use.Label.Trim(), '\s+', ' ')).ToLowerInvariant()
                if (-not $refDefined.Contains($key)) {
                    $broken.Add(('{0}:{1}: reference-визначення не існує -> [{2}]' -f $mdPath, $use.Number, $use.Label))
                }
            }
        }
        return $broken.ToArray()
    }

    # Рід 2 + 4. Повертає об'єкт: Problems — непідтверджені посилання;
    # StaleExceptions — записи реєстру, які більше не згадуються або чия
    # ціль уже існує. Реєстр: масив @{ Kind; Target }, Kind —
    #   Cmdlet           — зовнішня команда PowerShell/Windows (не з репо);
    #   NotCommand       — слово з дефісом форми Verb-Noun, що не є
    #                      командою (назва версії, режиму);
    #   Historical       — видалена з репозиторію назва, свідомо названа
    #                      в інструкції оновлення;
    #   Planned          — заплановано, ще не існує;
    #   ExternalBranch   — лежить в іншій гілці, не в цьому дереві;
    #   RuntimeGenerated — існує лише на сервері чи в збірці, не в дереві:
    #                      створюється під час роботи, встановлення або
    #                      випуску чи належить зовнішньому продукту (bravo.ini).
    # Cmdlet і RuntimeGenerated не мусять бути відсутніми в дереві (stub у
    # тестах чи згенерований файл у робочій копії — не помилка документа);
    # решта — мусять: щойно ціль з'явилась, згадка стала звичайним
    # посиланням і виняток треба прибрати.
    function Find-BRAVODocReferenceProblem {
        param(
            [string]$Root,
            [string[]]$MarkdownPath,
            [string[]]$KnownPath,
            [object[]]$Exception
        )
        $known = Get-BRAVODocKnownPathSet -KnownPath $KnownPath
        $topDirs = New-Object 'Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
        $baseNames = New-Object 'Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
        # Функція «визначена», лише якщо її оголошує робочий код (корінь,
        # modules/, ci/, deploy/), а не набір self-test-ів: stub-и в тестах і
        # код фікстур у here-string-ах не доводять, що функція існує.
        # Regex лише звужує коло файлів-кандидатів; остаточну відповідь дає
        # синтаксичний розбір (FunctionDefinitionAst), тож оголошення в
        # рядку чи коментарі не рахується. Розбираються лише файли, чиї
        # функції справді згадано, — повний розбір усіх файлів дорогий.
        #
        # Який inline-токен вважається посиланням на функцію: КОЖНЕ перше
        # слово inline-коду форми `Слово-Слово` (`^[A-Z][a-z]+(?:[A-Z][a-z]+)*-
        # [A-Za-z]\w*$`, зокрема складені дієслова ConvertFrom-/ConvertTo-)
        # — незалежно від того, чи дієслово схвалене (Get-Verb) і чи ним
        # сьогодні названо якусь функцію. Правило не залежить від живого
        # набору функцій: інакше видалення єдиної Verify-Backup вимкнуло б
        # перевірку всіх згадок Verify-*. Токен форми, що не є командою
        # (`Config-V2`), чи зовнішній cmdlet (Get-Content) — лише через
        # реєстр винятків (категорії NotCommand / Cmdlet), тож кожне таке
        # слово — явне рішення, а мертвий запис ловить перевірка реєстру.
        $functionCandidateFile = @{}
        $parsedFunctionSet = @{}
        # Назви модулів: каталог modules/<назва> або вкладений файл модуля
        # modules/…/<назва>.ps1|psm1|psd1 (BRAVO.Configuration.Schema).
        $moduleNames = New-Object 'Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
        foreach ($p in $KnownPath) {
            $parts = $p.Split('/')
            if ($parts.Length -gt 2 -and $parts[0] -eq 'modules') {
                [void]$moduleNames.Add($parts[1])
                $moduleFile = [regex]::Match($parts[$parts.Length - 1], '^(.+)\.ps(?:m|d)?1$')
                if ($moduleFile.Success) { [void]$moduleNames.Add($moduleFile.Groups[1].Value) }
            }
            [void]$baseNames.Add($parts[$parts.Length - 1])
            if ($parts.Length -gt 1) { [void]$topDirs.Add($parts[0]) }
            if ($p -match '\.ps(m)?1$' -and $p -notmatch '^(selftest/|BRAVO_SELF_TEST)|(^|/)tests/') {
                $source = [IO.File]::ReadAllText((Join-Path $Root $p), [Text.Encoding]::UTF8)
                foreach ($fm in [regex]::Matches($source, '(?im)^\s*function\s+(?:global:|script:)?([A-Za-z]+-[A-Za-z0-9_]+)')) {
                    $fnKey = $fm.Groups[1].Value.ToLowerInvariant()
                    if (-not $functionCandidateFile.ContainsKey($fnKey)) { $functionCandidateFile[$fnKey] = New-Object Collections.Generic.List[string] }
                    if (-not $functionCandidateFile[$fnKey].Contains($p)) { $functionCandidateFile[$fnKey].Add($p) }
                }
            }
        }
        $isDefined = {
            param([string]$Name)
            $fnKey = $Name.ToLowerInvariant()
            if (-not $functionCandidateFile.ContainsKey($fnKey)) { return $false }
            foreach ($candidate in $functionCandidateFile[$fnKey]) {
                if (-not $parsedFunctionSet.ContainsKey($candidate)) {
                    $names = New-Object 'Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
                    $parseTokens = $null
                    $parseErrors = $null
                    $ast = [Management.Automation.Language.Parser]::ParseFile((Join-Path $Root $candidate), [ref]$parseTokens, [ref]$parseErrors)
                    foreach ($fd in $ast.FindAll((Get-BRAVOSelfTestAstTypePredicate -Type @([Management.Automation.Language.FunctionDefinitionAst])), $true)) {
                        [void]$names.Add(($fd.Name -replace '^(global|script):', ''))
                    }
                    $parsedFunctionSet[$candidate] = $names
                }
                if ($parsedFunctionSet[$candidate].Contains($Name)) { return $true }
            }
            return $false
        }
        $exceptionByTarget = @{}
        foreach ($e in $Exception) { $exceptionByTarget[[string]$e.Target] = $e }
        $usedException = New-Object 'Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)

        $problems = New-Object Collections.Generic.List[string]
        foreach ($mdPath in $MarkdownPath) {
            # Inline-код будь-якої довжини бектиків, зокрема перенесений на
            # наступний рядок; код у fenced-блоках і коментарях не рендериться.
            foreach ($paragraph in (Get-BRAVODocParagraphs -FullPath (Join-Path $Root $mdPath))) {
                foreach ($span in $paragraph.CodeSpans) {
                    $lineNumber = Get-BRAVODocParagraphLineNumber -Paragraph $paragraph -Index $span.Index
                    $token = $span.Content.Trim()
                    if ($token.Length -eq 0) { continue }
                    # Виклик через оператор (`& Fn`, `. .\x.ps1`) чи хост
                    # (`pwsh -File шлях`, `powershell.exe -File шлях`) —
                    # перевіряється викликане, а не оператор чи хост.
                    $words = @($token -split '\s+')
                    $firstWord = $words[0]
                    if (($firstWord -eq '&' -or $firstWord -eq '.') -and $words.Length -gt 1) { $firstWord = $words[1] }
                    elseif ($firstWord -match '^(?i)(pwsh|powershell)(\.exe)?$') {
                        $firstWord = ''
                        for ($w = 1; $w -lt $words.Length - 1; $w++) {
                            if ($words[$w] -match '^(?i)-File$') { $firstWord = $words[$w + 1]; break }
                        }
                        if ($firstWord.Length -eq 0) { continue }
                    }
                    if ($firstWord -cmatch '^[A-Z][a-z]+(?:[A-Z][a-z]+)*-[A-Za-z][A-Za-z0-9]*$') {
                        if (& $isDefined $firstWord) { continue }
                        if ($exceptionByTarget.ContainsKey($firstWord)) { [void]$usedException.Add([string]$exceptionByTarget[$firstWord].Target); continue }
                        $problems.Add(('{0}:{1}: функцію не визначено -> {2}' -f $mdPath, $lineNumber, $firstWord))
                        continue
                    }
                    # Виклик скрипта з аргументами (`BRAVO_SETUP.ps1 -ValidateOnly`):
                    # перевіряється шлях — перше слово; аргументи відкидаються.
                    # URL (`https://…`, `file:///…`, `git@хост:…`), абсолютний шлях
                    # (`C:\…`, `\\сервер`, `/etc/…`, `~/…`) — не шлях репозиторію.
                    $pathToken = $firstWord
                    if ($pathToken -match '[<>*%?${}|"'']' -or $pathToken -match '^[A-Za-z]:' -or
                        $pathToken -match '^[A-Za-z][A-Za-z0-9+.-]*://' -or $pathToken -match '^[A-Za-z0-9._-]+@[A-Za-z0-9.-]+:' -or
                        $pathToken.StartsWith('\\') -or $pathToken.StartsWith('/') -or $pathToken.StartsWith('~') -or
                        $pathToken.StartsWith('-')) { continue }
                    # Суфікс рядка (`file.ps1:120`, `file.ps1:10-20`) і #якір
                    # (`docs/x.md#розділ`) — не частина шляху.
                    $path = [regex]::Replace($pathToken.Replace('\', '/'), ':\d+(-\d+)?$', '')
                    $path = [regex]::Replace($path, '^([^#]*\.[A-Za-z0-9]+)#[^/]*$', '$1')
                    if ($path.StartsWith('./')) { $path = $path.Substring(2) }
                    $path = $path.TrimEnd('/')
                    if ($path.Length -eq 0) { continue }
                    # Модуль — BRAVO.Назва з будь-якою кількістю компонентів
                    # (`BRAVO.DataRestore.MatrixTest`); `BRAVO.X.psm1` — файл.
                    if ($path -cmatch '^BRAVO(?:\.[A-Z][A-Za-z0-9]+)+$') {
                        if ($moduleNames.Contains($path)) { continue }
                        if ($exceptionByTarget.ContainsKey($path)) { [void]$usedException.Add([string]$exceptionByTarget[$path].Target); continue }
                        $problems.Add(('{0}:{1}: модуля не існує в modules/ -> {2}' -f $mdPath, $lineNumber, $token))
                        continue
                    }
                    $isCodeFile = $path -match '[^/.][^/]*\.(ps1|psm1|psd1|md|json|txt|yml|yaml|xml|config|cmd|bat|csv|ini|sh|py)$'
                    $segments = $path.Split('/')
                    $underRepoDir = ($segments.Length -gt 1 -and $topDirs.Contains($segments[0]))
                    if (-not $isCodeFile -and -not $underRepoDir) { continue }
                    if ($known.Contains($path)) { continue }
                    if ($segments.Length -eq 1 -and $baseNames.Contains($path)) { continue }
                    if ($exceptionByTarget.ContainsKey($path)) { [void]$usedException.Add([string]$exceptionByTarget[$path].Target); continue }
                    $problems.Add(('{0}:{1}: шлях не існує в репозиторії -> {2}' -f $mdPath, $lineNumber, $token))
                }
            }
        }

        $stale = New-Object Collections.Generic.List[string]
        foreach ($e in $Exception) {
            $target = [string]$e.Target
            $kind = [string]$e.Kind
            if (@('Cmdlet', 'NotCommand', 'Historical', 'Planned', 'ExternalBranch', 'RuntimeGenerated') -notcontains $kind) {
                $stale.Add(('{0}: невідома категорія винятку {1}' -f $target, $kind))
                continue
            }
            if ($kind -ne 'Cmdlet' -and $kind -ne 'RuntimeGenerated') {
                $exists = (& $isDefined $target) -or $known.Contains($target) -or $moduleNames.Contains($target) -or
                    ($target.IndexOf('/') -lt 0 -and $baseNames.Contains($target))
                if ($exists) {
                    $stale.Add(('{0} ({1}): ціль тепер існує в репозиторії — це вже звичайне посилання, прибрати з реєстру' -f $target, $kind))
                    continue
                }
            }
            if (-not $usedException.Contains($target)) {
                $stale.Add(('{0} ({1}): більше не згадується в живих документах — прибрати з реєстру' -f $target, $kind))
            }
        }
        return New-Object PSObject -Property @{ Problems = $problems.ToArray(); StaleExceptions = $stale.ToArray() }
    }

    # Номери розділів документа: "N.M" -> кількість заголовків із ним.
    # Номер може бути inline-кодом (`## `40` — …` в OPERATIONS.md), так
    # само як і в посиланні на нього.
    function Get-BRAVODocSectionNumberCount {
        param([string]$FullPath)
        $counts = @{}
        foreach ($headingText in (Get-BRAVODocHeadingText -FullPath $FullPath)) {
            # `5)` і екранований `3\.` рендеряться як «5)» / «3.».
            $heading = [regex]::Match(($headingText -replace '^(\d+(?:\.\d+)*)\\([.)])', '$1$2'), '^(`?)(\d+(?:\.\d+)*)\1[.)]?(?:\s|$)')
            if (-not $heading.Success) { continue }
            $number = $heading.Groups[2].Value
            $seen = 0
            if ($counts.ContainsKey($number)) { $seen = $counts[$number] }
            $counts[$number] = $seen + 1
        }
        return $counts
    }

    # Рід 5. Повертає масив "файл:рядок: причина -> посилання".
    function Find-BRAVODocSectionReferenceProblem {
        param(
            [string]$Root,
            [string[]]$MarkdownPath,
            [string[]]$KnownPath
        )
        $known = Get-BRAVODocKnownPathSet -KnownPath $KnownPath
        $sectionCache = @{}
        $problems = New-Object Collections.Generic.List[string]
        # Назва документа: `X.md`, X.md (від кореня репозиторію) або
        # посилання [X.md](ціль) / [`X.md`](ціль) — тоді перевіряється ЦІЛЬ,
        # розібрана як у навігаційному посиланні (від каталогу документа).
        $docName = '(?<doc>(?:[A-Za-z0-9_.-]+/)*[A-Za-z0-9_.-]+\.(?i:md))'
        $doc = '(?:\[`?' + $docName + '`?\]\((?<dest>[^)\s]*)\)|`?' + $docName + '`?)'
        $docOf = {
            param($Match)
            if (-not $Match.Groups['dest'].Success) { return $Match.Groups['doc'].Value }
            $link = Resolve-BRAVODocLinkTarget -MdPath $mdPath -Target $Match.Groups['dest'].Value
            if ($link.External) { return $null }
            if ($link.Escapes) { return '' }
            return $link.Resolved
        }
        $word = '(?:[Рр]озділ[а-яіїєґ]*|§)'
        # Номер або перелік/діапазон номерів до того самого документа:
        # «розділи 2 і 5.3», «розділи 3–7», «§1, 2». Перевіряється кожен
        # записаний номер (у діапазоні — обидва кінці). Кожен номер може
        # бути inline-кодом: «`OPERATIONS.md`, розділ `40`».
        $oneNumber = '`?\d+(?:\.\d+)*`?'
        $number = '(?<num>' + $oneNumber + '(?:\s*(?:,|і|й|та|або|–|—|-)\s*' + $oneNumber + ')*)'
        $docThenNumber = $doc + '[,:]?\s+' + $word + '\s*' + $number
        $numberThenDoc = $word + '\s*' + $number + '\.?\s+(?:(?:у|в)\s+)?' + $doc
        # «RELEASE_CHECKLIST §1.1» — назва документа без .md перед §.
        $nameThenSign = '(?<![A-Za-z0-9_./-])(?<name>[A-Z][A-Z0-9_]*[A-Z0-9])\s*§\s*' + $number
        $bareParagraphSign = '§\s*' + $number
        foreach ($mdPath in $MarkdownPath) {
            foreach ($paragraph in (Get-BRAVODocParagraphs -FullPath (Join-Path $Root $mdPath))) {
                # Visible: HTML-коментарі не рендеряться; inline-код лишається —
                # назву документа й номер часто пишуть саме в ньому.
                $text = $paragraph.Visible
                $refs = New-Object Collections.Generic.List[object]
                # Позиції вже врахованих номерів: «розділ 2 `X.md`, розділ 3»
                # ділить назву документа між двома посиланнями, тож
                # дедуплікується номер, а не весь збіг.
                $claimed = New-Object 'Collections.Generic.HashSet[int]'
                foreach ($m in [regex]::Matches($text, $docThenNumber)) {
                    [void]$claimed.Add($m.Groups['num'].Index)
                    $refDoc = & $docOf $m
                    if ($null -eq $refDoc) { continue }
                    $refs.Add((New-Object PSObject -Property @{ Index = $m.Index; Doc = $refDoc; Number = $m.Groups['num'].Value; Text = $m.Value }))
                }
                foreach ($m in [regex]::Matches($text, $numberThenDoc)) {
                    if (-not $claimed.Add($m.Groups['num'].Index)) { continue }
                    $refDoc = & $docOf $m
                    if ($null -eq $refDoc) { continue }
                    $refs.Add((New-Object PSObject -Property @{ Index = $m.Index; Doc = $refDoc; Number = $m.Groups['num'].Value; Text = $m.Value }))
                }
                foreach ($m in [regex]::Matches($text, $nameThenSign)) {
                    if (-not $claimed.Add($m.Groups['num'].Index)) { continue }
                    # Велике слово, що не є назвою документа (напр. абревіатура),
                    # лишає ціль невідомою — такий § не перевіряється взагалі.
                    $namedDoc = $m.Groups['name'].Value + '.md'
                    if (-not $known.Contains($namedDoc)) { continue }
                    $refs.Add((New-Object PSObject -Property @{ Index = $m.Index; Doc = $namedDoc; Number = $m.Groups['num'].Value; Text = $m.Value }))
                }
                foreach ($m in [regex]::Matches($text, $bareParagraphSign)) {
                    if (-not $claimed.Add($m.Groups['num'].Index)) { continue }
                    $refs.Add((New-Object PSObject -Property @{ Index = $m.Index; Doc = $mdPath; Number = $m.Groups['num'].Value; Text = $m.Value }))
                }
                $refs = @($refs | Sort-Object -Property Index)
                foreach ($ref in $refs) {
                    $lineNumber = Get-BRAVODocParagraphLineNumber -Paragraph $paragraph -Index $ref.Index
                    $shown = [regex]::Replace($ref.Text, '\s+', ' ')
                    $target = $ref.Doc
                    if (-not $known.Contains($target)) {
                        $problems.Add(('{0}:{1}: документа не існує -> {2}' -f $mdPath, $lineNumber, $shown))
                        continue
                    }
                    if (-not $sectionCache.ContainsKey($target)) {
                        $sectionCache[$target] = Get-BRAVODocSectionNumberCount -FullPath (Join-Path $Root $target)
                    }
                    foreach ($numberMatch in [regex]::Matches($ref.Number, '\d+(?:\.\d+)*')) {
                        $sectionNumber = $numberMatch.Value
                        $count = 0
                        if ($sectionCache[$target].ContainsKey($sectionNumber)) { $count = $sectionCache[$target][$sectionNumber] }
                        if ($count -eq 0) {
                            $problems.Add(('{0}:{1}: розділу {2} немає в {3} -> {4}' -f $mdPath, $lineNumber, $sectionNumber, $target, $shown))
                        }
                        elseif ($count -gt 1) {
                            $problems.Add(('{0}:{1}: номер розділу {2} неоднозначний ({3} заголовки в {4}) -> {5}' -f $mdPath, $lineNumber, $sectionNumber, $count, $target, $shown))
                        }
                    }
                }
            }
        }
        return $problems.ToArray()
    }

    # Tracked-файли з git (як бачить GitHub); без git (розгорнутий комплект)
    # — усі файли дерева поза .git. Шлях із не-ASCII символами git видає
    # у лапках (core.quotepath), і його неможливо надійно декодувати з
    # консолі Windows PowerShell 5.1 — тоді теж файлова система.
    $docLinkKnownPath = @()
    $gitListing = $null
    try {
        $gitListing = @(& git -C $root ls-files 2>$null)
        if ($LASTEXITCODE -ne 0) { $gitListing = $null }
        elseif (@($gitListing | Where-Object { ([string]$_).StartsWith('"') }).Count -gt 0) { $gitListing = $null }
    }
    catch {
        $gitListing = $null
    }
    if ($null -ne $gitListing -and $gitListing.Count -gt 0) {
        $docLinkKnownPath = @($gitListing | ForEach-Object { [string]$_ })
    }
    else {
        # #575: runtime-каталоги кореня з .gitignore — не дерево комплекту.
        # LOGS\HELPERS створює сам self-test (Start-BRAVOHelperLog) ще до цієї
        # перевірки; без виключення LOGS ставав «каталогом репозиторію», і
        # згадка runtime-шляху `LOGS\exchangAPI` у README давала хибний FAIL
        # у кожному розгорнутому комплекті без .git. Так само — каталоги
        # призначення бекапів. git ls-files цих каталогів теж не повертає,
        # тож обидві гілки перевіряють те саме дерево.
        $rootFull = (Resolve-Path -LiteralPath $root).ProviderPath.TrimEnd('\', '/')
        $docLinkKnownPath = @(Get-ChildItem -LiteralPath $rootFull -Recurse -File -Force |
            ForEach-Object { $_.FullName.Substring($rootFull.Length + 1).Replace('\', '/') } |
            Where-Object { $_ -notmatch '^(\.git|LOGS|MODEL|BLOG|BRAVOEXCH|BAZA|BAZA_WWW|artifacts)(/|$)' })
    }
    # -match без урахування регістру: GUIDE.MD — теж Markdown.
    $docLinkMarkdownPath = @($docLinkKnownPath | Where-Object { $_ -match '\.md$' })
    $docLinkBroken = @(Find-BRAVOBrokenDocLink -Root $root -MarkdownPath $docLinkMarkdownPath -KnownPath $docLinkKnownPath)
    Test-BRAVOCondition `
        -Condition ($docLinkMarkdownPath.Count -gt 0 -and $docLinkBroken.Count -eq 0) `
        -Name "Documentation/RelativeLinksResolve" `
        -Failure ("биті відносні посилання в документації ({0} md-файлів перевірено): {1}" -f $docLinkMarkdownPath.Count, ($docLinkBroken -join ' | '))

    # Живі документи (роди 2, 4, 5). Відсутній у дереві документ зі списку
    # — теж провал: інакше перейменування документа мовчки вимкнуло б
    # перевірку.
    $docRefMarkdownPath = @(
        'README.md', 'SECURITY.md', 'OPERATIONS.md', 'RELEASE_CHECKLIST.md',
        'RELEASE_POLICY.md', 'THREAT_MODEL.md', 'BRAVO_SETUP.md', 'PROJECT.md',
        'deploy/README.md'
    )
    # Реєстр винятків (рід 4). Кожен новий запис — свідоме рішення з
    # категорією; мертві записи ловить сама перевірка.
    $docRefException = @(
        # Зовнішні cmdlet-и PowerShell / Windows Defender у прикладах команд.
        @{ Kind = 'Cmdlet'; Target = 'Add-MpPreference' },
        @{ Kind = 'Cmdlet'; Target = 'ConvertTo-SecureString' },
        @{ Kind = 'Cmdlet'; Target = 'Get-CimInstance' },
        @{ Kind = 'Cmdlet'; Target = 'Get-Command' },
        @{ Kind = 'Cmdlet'; Target = 'Get-ChildItem' },
        @{ Kind = 'Cmdlet'; Target = 'Get-Content' },
        @{ Kind = 'Cmdlet'; Target = 'Get-Item' },
        @{ Kind = 'Cmdlet'; Target = 'Import-Module' },
        @{ Kind = 'Cmdlet'; Target = 'Get-MpComputerStatus' },
        @{ Kind = 'Cmdlet'; Target = 'Invoke-Expression' },
        @{ Kind = 'Cmdlet'; Target = 'New-ModuleManifest' },
        @{ Kind = 'Cmdlet'; Target = 'Read-Host' },
        @{ Kind = 'Cmdlet'; Target = 'Get-Service' },
        @{ Kind = 'Cmdlet'; Target = 'Remove-Item' },
        @{ Kind = 'Cmdlet'; Target = 'Rename-Item' },
        @{ Kind = 'Cmdlet'; Target = 'Select-String' },
        @{ Kind = 'Cmdlet'; Target = 'Set-Acl' },
        @{ Kind = 'Cmdlet'; Target = 'Set-Content' },
        @{ Kind = 'Cmdlet'; Target = 'Start-Process' },
        @{ Kind = 'Cmdlet'; Target = 'Start-Service' },
        @{ Kind = 'Cmdlet'; Target = 'Start-Transcript' },
        @{ Kind = 'Cmdlet'; Target = 'Stop-Process' },
        @{ Kind = 'Cmdlet'; Target = 'Test-Path' },
        @{ Kind = 'Cmdlet'; Target = 'Write-Error' },
        @{ Kind = 'Cmdlet'; Target = 'Add-Type' },
        # Видалено в 5.2.3; README згадує в примітці про оновлення з 5.2.1/5.2.2.
        @{ Kind = 'Historical'; Target = 'Merge-BRAVOArchiveSpaceCheckResults' },
        # Застарілі root-бібліотеки, які README велить видалити при оновленні.
        @{ Kind = 'Historical'; Target = 'BRAVO_COMPATIBILITY.ps1' },
        @{ Kind = 'Historical'; Target = 'BRAVO_CREDENTIALS.ps1' },
        @{ Kind = 'Historical'; Target = 'BRAVO_HELPER_LOGGING.ps1' },
        @{ Kind = 'Historical'; Target = 'BRAVO_NOTIFICATION.ps1' },
        @{ Kind = 'Historical'; Target = 'BRAVO_ARCHIVE_HELPERS.ps1' },
        @{ Kind = 'Historical'; Target = 'BRAVO_ARCHIV_RUNTIME.ps1' },
        @{ Kind = 'Historical'; Target = 'BRAVO_SYSTEM_HELPERS.ps1' },
        # ROADMAP P3.2a, ще не реалізовано.
        @{ Kind = 'Planned'; Target = 'BRAVO_UPDATE.ps1' },
        @{ Kind = 'Planned'; Target = 'modules/BRAVO.Update' },
        # Evidence у гілці evidence/219c55b-rc4-host11-acceptance-pass.
        @{ Kind = 'ExternalBranch'; Target = 'docs/BRAVO_DATA_RESTORE_RC4_HOST11_ACCEPTANCE_20260820.md' },
        # TOFU-базова лінія, створюється на кожному сервері (.gitignore).
        @{ Kind = 'RuntimeGenerated'; Target = 'Tools/TOOLS_INTEGRITY.json' },
        @{ Kind = 'RuntimeGenerated'; Target = 'TOOLS_INTEGRITY.json' },
        # Конфігурація сайту: у дереві лише BRAVO.local.config.example.
        @{ Kind = 'RuntimeGenerated'; Target = 'BRAVO.config' },
        @{ Kind = 'RuntimeGenerated'; Target = 'BRAVO.local.config' },
        # Конфігурація LIMS BRAVO (%SystemRoot%\SysWOW64), не частина комплекту.
        @{ Kind = 'RuntimeGenerated'; Target = 'bravo.ini' },
        # Файли стану, які runtime пише на сервері.
        @{ Kind = 'RuntimeGenerated'; Target = 'BRAVO_VERSION_STATE.json' },
        @{ Kind = 'RuntimeGenerated'; Target = 'BRAVO_VSS_OWNERSHIP.json' },
        @{ Kind = 'RuntimeGenerated'; Target = 'BRAVO_SERVICE_RECOVERY_STATE.json' },
        @{ Kind = 'RuntimeGenerated'; Target = 'BRAVO_RESTORE_STATE.json' },
        @{ Kind = 'RuntimeGenerated'; Target = '.bravo-sync.json' },
        # Маніфест релізного артефакта, створює ci/New-BRAVOReleaseArtifact.ps1.
        @{ Kind = 'RuntimeGenerated'; Target = 'release-manifest.json' }
    )
    $docRefExisting = @($docRefMarkdownPath | Where-Object { $docLinkKnownPath -contains $_ })
    $docRefResult = Find-BRAVODocReferenceProblem -Root $root -MarkdownPath $docRefExisting `
        -KnownPath $docLinkKnownPath -Exception $docRefException
    Test-BRAVOCondition `
        -Condition ($docRefExisting.Count -eq $docRefMarkdownPath.Count -and @($docRefResult.Problems).Count -eq 0) `
        -Name "Documentation/InlineReferencesResolve" `
        -Failure ("застарілі функції/шляхи/модулі в документації (перевірено: {0}): {1}" -f ($docRefExisting -join ', '), (@($docRefResult.Problems) -join ' | '))
    Test-BRAVOCondition `
        -Condition (@($docRefResult.StaleExceptions).Count -eq 0) `
        -Name "Documentation/InlineReferenceExceptionsAreCurrent" `
        -Failure ("реєстр винятків inline-посилань застарів: {0}" -f (@($docRefResult.StaleExceptions) -join ' | '))

    $docSectionProblems = @(Find-BRAVODocSectionReferenceProblem -Root $root -MarkdownPath $docRefExisting -KnownPath $docLinkKnownPath)
    Test-BRAVOCondition `
        -Condition ($docRefExisting.Count -eq $docRefMarkdownPath.Count -and $docSectionProblems.Count -eq 0) `
        -Name "Documentation/SectionNumberReferencesResolve" `
        -Failure ("посилання на номер розділу не ведуть на єдиний наявний розділ: {0}" -f ($docSectionProblems -join ' | '))

    # Негативні контролі: ті самі перевіряльники на фікстурі мусять знайти
    # рівно биті посилання кожного роду й не зачепити приклади, історичні
    # згадки з реєстру та валідні посилання (кирилиця, дубльований
    # заголовок, http/mailto, inline-код, fenced-блок, перенос рядка,
    # заголовок посилання в '…'/(…), Setext-заголовок, мітки reference-
    # посилань, довший fence навколо коротшого, виклик скрипта з
    # аргументами, stub у self-test-і, перелік номерів розділів). Рядки
    # README 42+ — правила шару розбору, кожне парою «ловиться / не
    # ловиться»: inline-код із ``…`` і перенесений на інший рядок;
    # `\[` і `\`` проти `\\[`; HTML-коментар у рядку, блоком (з
    # порожнім рядком і хвостом після `-->`); fence у пункті списку з
    # відступом 4 і кінець пункту, що закриває fence; ~~~ навколо ```;
    # ?запит; / від кореня з docs/; суфікси slug-ів Foo, Foo-1, Foo;
    # синтаксис і регістр явних якорів, <a> в inline-коді й data-id;
    # кожен Verb-Noun незалежно від Get-Verb і живого набору функцій
    # (Verify-Backup, Normalize-SFTPPath, ConvertTo-…) проти слова з
    # реєстру NotCommand; номери розділів у бектиках (і в заголовку) та
    # назва документа посиланням; визначення під заголовком і після лінії;
    # код і <тег>/_x_/&amp; у slug-у заголовка; `>` усередині fence;
    # URL-и, абсолютні шляхи й #якір в inline-шляху; модулі з кількома
    # крапками; вкладені дужки в тексті посилання; заголовки в цитаті й
    # пункті; кореневий fence із відступом 2; бектик, що не з'єднується
    # через межу пункту чи цитати; вкладений файл модуля; ціль посилання
    # як документ розділу (docs/sections.md); визначення в `>`/`- `;
    # виноски; дужки в прозі; id на будь-якому тезі; багаторядковий
    # Setext; `& Fn` і `pwsh -File`; заголовки `5)` і `3\.`.
    $docFixtureRoot = Join-Path ([IO.Path]::GetTempPath()) ("BRAVO_DOCREF_{0}" -f [guid]::NewGuid().ToString('N'))
    try {
        $utf8NoBom = New-Object Text.UTF8Encoding($false)
        [void][IO.Directory]::CreateDirectory((Join-Path $docFixtureRoot 'docs'))
        [void][IO.Directory]::CreateDirectory((Join-Path $docFixtureRoot 'modules\BRAVO.Fixture'))
        [void][IO.Directory]::CreateDirectory((Join-Path $docFixtureRoot 'modules\BRAVO.Fixture.Sub'))
        [IO.File]::WriteAllText((Join-Path $docFixtureRoot 'modules\BRAVO.Fixture.Sub\BRAVO.Fixture.Sub.psm1'), "# fixture`n", $utf8NoBom)
        [IO.File]::WriteAllText((Join-Path $docFixtureRoot 'modules\BRAVO.Fixture\BRAVO.Fixture.Nested.psm1'), "# fixture`n", $utf8NoBom)
        [void][IO.Directory]::CreateDirectory((Join-Path $docFixtureRoot 'selftest'))
        # Оголошення в here-string робочого модуля і stub у self-test-і не
        # визначають функцію.
        [IO.File]::WriteAllText((Join-Path $docFixtureRoot 'modules\BRAVO.Fixture\BRAVO.Fixture.psm1'),
            "function Get-BRAVOFixtureDefined { }`nfunction Ensure-FixtureFolder { }`nfunction Test-Backup { }`nfunction ConvertFrom-FixtureSecret { }`n`$fixtureCode = @'`nfunction Get-BRAVOHereStringOnly { }`n'@`n", $utf8NoBom)
        [IO.File]::WriteAllText((Join-Path $docFixtureRoot 'selftest\BRAVO_SELF_TEST.Fixture.ps1'),
            "function Get-BRAVOStubOnly { }`n", $utf8NoBom)
        [IO.File]::WriteAllText((Join-Path $docFixtureRoot 'docs\guide.md'), (@(
                    '# Посібник',
                    '',
                    '## 1. Код 43 — не вдалося відновити (`BRAVO_DATA_RESTORE.ps1`)',
                    '',
                    '## 2. Повтор',
                    '',
                    '## 2. Повтор',
                    '',
                    'Історія: `Remove-BRAVOGone`, `modules/Gone.psm1`, розділ 9 README.md.',
                    '',
                    'Setext заголовок',
                    '----------------',
                    '',
                    '- пункт',
                    '---',
                    '',
                    '7 Сьомий',
                    '========',
                    '',
                    '## Foo',
                    '',
                    '## Foo-1',
                    '',
                    '## Foo',
                    '',
                    '## `12` — код',
                    '',
                    '<a id=''single-q''></a> <a class="legacy" id="after-class"></a> <A ID="UPPER-TAG"></A> <a name=unquoted></a>',
                    '<a id="FAQ"></a> `<a id="in-code">` <a data-id="fake"></a>',
                    '',
                    '[ok-root-from-docs](/README.md)',
                    '',
                    '## Структура `<BackupRoot>\MODEL`',
                    '',
                    '## `_private_` var',
                    '',
                    '> ## Відновлення',
                    '',
                    '- ## У пункті',
                    '',
                    '## A &amp; B',
                    '',
                    '## Код `&amp;`',
                    '',
                    '<h2 id="html-h2">Html</h2> <span id="span-id">x</span> <span name="span-name">y</span>',
                    '',
                    'Багато рядків',
                    'заголовок Setext',
                    '===',
                    '',
                    '## Посилання [ref-text][r] тут',
                    '',
                    '[r]: ../README.md'
                ) -join "`n"), $utf8NoBom)
        # Розширення .MD великими — теж Markdown.
        [IO.File]::WriteAllText((Join-Path $docFixtureRoot 'docs\UPPER.MD'), "# Верхній`n`n## 1. Перший`n", $utf8NoBom)
        # Посилання на розділи з документа в підкаталозі: ціль посилання —
        # від каталогу документа; заголовки `5)` і `3\.`.
        [IO.File]::WriteAllText((Join-Path $docFixtureRoot 'docs\sections.md'), (@(
                    'Див. розділ 1 [guide.md](guide.md) і [README.md](../README.md), розділ 3; розділ 1 [README.md](README.md); [guide.md](/docs/guide.md), розділ 9.',
                    '',
                    '## 5) Дужка',
                    '',
                    '3\. Екранований',
                    '---------------',
                    '',
                    'Тут §5, §3 і §6.'
                ) -join "`n"), $utf8NoBom)
        [IO.File]::WriteAllText((Join-Path $docFixtureRoot 'README.md'), (@(
                    '[ok-file](docs/guide.md)',
                    '[ok-anchor](docs/guide.md#1-код-43--не-вдалося-відновити-bravo_data_restoreps1)',
                    '[ok-dup](docs/guide.md#2-повтор-1) [ok-dir](docs/) [ok-self](#3-заголовок)',
                    '[ok-web](https://example.invalid/x.md) [ok-mail](mailto:a@example.invalid)',
                    '`[code](missing-in-code.md)` `Get-BRAVOFixtureDefined -Name x` `Get-Content` `BRAVO.Fixture`',
                    '```',
                    '[fenced](missing-in-fence.md) `Remove-BRAVOInsideFence` `modules/InFence.psm1`',
                    '```',
                    '',
                    '# 3. Заголовок',
                    '',
                    '`modules\BRAVO.Fixture\BRAVO.Fixture.psm1:1`, `BRAVO.Fixture.psm1`, `<BackupRoot>\MODEL\x.mdz`,',
                    '`C:\ProgramData\BRAVO\State\s.json`, `LOGS\`, `.ps1`, `Config-V2`, `Gone.ps1` (видалено).',
                    'Див. розділ 1 `docs/guide.md`, `docs/guide.md` §1 і §3, README §3, CI §9; голе «розділ 7» — ні.',
                    '',
                    '[bad-file](docs/missing.md)',
                    '[bad-anchor](docs/guide.md#немає-такого)',
                    'текст [перенесеного',
                    'посилання](../outside.md)',
                    'Застаріле: `Test-SftpReadOnlyAccess`,',
                    'і `modules/Missing.psm1`, `BRAVO.Missing`.',
                    'Розділ 4 `docs/guide.md`, розділ 2',
                    '`docs/guide.md`. Окремо §8, README §5 і розділ 1 `docs/absent.md`.',
                    "[ok-single](docs/guide.md 'заголовок') [ok-paren](docs/guide.md (заголовок)) [ok-proto](//example.invalid/x.md) [ok-root](/docs/guide.md)",
                    "[bad-single](docs/missing-single.md 'заголовок') [bad-paren](docs/missing-paren.md (заголовок))",
                    '[ok-setext](docs/guide.md#setext-заголовок) [bad-hr](docs/guide.md#пункт) [ok-ref][Defined  Label] [defined label][] [bad-ref][missing-label]',
                    '',
                    '[defined label]: docs/guide.md',
                    '',
                    '````markdown',
                    '```',
                    '[inner](missing-in-long-fence.md) `Remove-BRAVOInLongFence`',
                    '```',
                    '````',
                    '',
                    '`modules\BRAVO.Fixture\BRAVO.Fixture.psm1 -Verbose` `ci\Missing.ps1 -Apply` `VERSION.json` `MISSING.json`',
                    '`Get-BRAVOStubOnly`, `Get-BRAVOHereStringOnly`.',
                    'Див. `docs/guide.md`, розділи 1 і 7; розділи 2, 9 `docs/guide.md`.',
                    '```inline``` [bad-after-inline](docs/missing-inline.md)',
                    '[ok-balanced](docs/spec(v2).md) [ok-escaped](docs/spec\(v2\).md) [bad-balanced](docs/missing(v2).md)',
                    '',
                    '``Remove-BRAVODoubleTick`` `` `[in-double-code](docs/missing-in-double-code.md)` `` ``modules/DoubleMissing.psm1``',
                    '\[escaped](docs/missing-escaped.md) \\[bad-double-backslash](docs/missing-double-backslash.md) \`[bad-escaped-tick](docs/missing-escaped-tick.md)\`',
                    'Текст <!-- [in-comment](docs/missing-in-comment.md) `Remove-BRAVOInlineComment` розділ 9 `docs/guide.md` --> і [bad-after-comment](docs/missing-after-comment.md).',
                    '<!--',
                    '[in-comment-block](docs/missing-in-comment-block.md) `Remove-BRAVOInCommentBlock`, розділ 9 `docs/guide.md`.',
                    '',
                    '--> [in-comment-tail](docs/missing-in-comment-tail.md)',
                    '1. Крок',
                    '',
                    '    ```powershell',
                    '    [in-list-fence](docs/missing-in-list-fence.md) `Remove-BRAVOInListFence`',
                    '    ````',
                    '    [bad-after-list-fence](docs/missing-after-list-fence.md)',
                    '',
                    '- пункт',
                    '  ```',
                    '  [in-item-fence](docs/missing-in-item-fence.md)',
                    '[bad-after-container](docs/missing-after-container.md)',
                    '',
                    '~~~',
                    '```',
                    '[in-tilde](docs/missing-in-tilde.md)',
                    '~~~',
                    '[ok-query](docs/guide.md?plain=1#foo-1) [bad-query](docs/missing-query.md?plain=1#x) [bad-root](/docs/missing-root.md)',
                    '[ok-reserved](docs/guide.md#foo-2) [bad-reserved](docs/guide.md#foo-3)',
                    '[ok-sq](docs/guide.md#single-q) [ok-class](docs/guide.md#after-class) [ok-upper](docs/guide.md#UPPER-TAG) [ok-unquoted](docs/guide.md#unquoted)',
                    '[ok-case](docs/guide.md#FAQ) [bad-case](docs/guide.md#Faq) [bad-code-anchor](docs/guide.md#in-code) [bad-data-id](docs/guide.md#fake)',
                    '`Ensure-FixtureFolder` `Ensure-FixtureGone` `Frobnicate-BRAVOThing` `Frobnicate-Thing` `Remove-BRAVOWrapped',
                    '-Force` Див. `docs/guide.md`, розділ `4`; `docs/guide.md`, розділи `1` і `9`; `docs/guide.md`, розділ `12`.',
                    'Застаріле: `Verify-Backup`, `Normalize-SFTPPath -Path x`; `Test-Backup` є.',
                    '',
                    '## Посилання',
                    '[g]: docs/guide.md',
                    '[o]: docs/missing-o.md',
                    '',
                    'Див. [guide][g] і [other][o].',
                    '',
                    'Абзац над лінією',
                    '***',
                    '[t]: docs/missing-t.md',
                    '[ok-code-html](docs/guide.md#структура-backuprootmodel) [ok-code-emph](docs/guide.md#_private_-var) [bad-code-emph](docs/guide.md#private-var)',
                    'Розділ 11 [docs/guide.md](docs/guide.md); [`docs/guide.md`](docs/guide.md), розділ 12; [docs/guide.md](docs/guide.md) розділ 13.',
                    '`https://example.invalid/x/README.md` `git@example.invalid:org/x.md` `/etc/x.ini` `~/x.json` `docs/guide.md#foo` `docs/missing-frag.md#x`',
                    '',
                    '```text',
                    '> ```',
                    '[in-code-after-quoted-line](docs/missing-in-quoted-line.md)',
                    '```',
                    '[bad-after-quoted-fence](docs/missing-after-quoted-fence.md)',
                    '',
                    '`ConvertFrom-FixtureSecret` `ConvertTo-FixtureGone` `BRAVO.Fixture.Sub` `BRAVO.Fixture.Gone` `BRAVO.Fixture.psm1`',
                    '[outer [inner [detail]]](docs/missing-nested.md) [ok [inner [detail]]](docs/guide.md)',
                    '[ok-quoted-heading](docs/guide.md#відновлення) [ok-item-heading](docs/guide.md#у-пункті) [ok-entity](docs/guide.md#a--b) [bad-entity](docs/guide.md#a-amp-b) [ok-code-entity](docs/guide.md#код-amp)',
                    '',
                    '  ```',
                    '[in-root-fence](docs/missing-in-root-fence.md)',
                    '  ```',
                    '[bad-after-root-fence](docs/missing-after-root-fence.md)',
                    '',
                    'Непарний бектик `',
                    '- [bad-list-after-tick](docs/missing-list-after-tick.md) `',
                    '',
                    'Ще непарний `',
                    '> [bad-quote-after-tick](docs/missing-quote-after-tick.md) `',
                    '',
                    '`BRAVO.Fixture.Nested` `BRAVO.Fixture.Absent` `& Remove-BRAVOAmpGone` `& Get-BRAVOFixtureDefined` `pwsh -File ci\MissingHost.ps1` `powershell.exe -File modules\BRAVO.Fixture\BRAVO.Fixture.psm1` `pwsh -Command x`',
                    '[README.md](docs/guide.md), розділ 3.',
                    '',
                    '[in-quote-def][qd] [in-item-def][ld]',
                    '> [qd]: docs/missing-quote-def.md',
                    '',
                    '- [ld]: docs/guide.md',
                    '',
                    'Виноска[^1] тут.',
                    '',
                    '[^1]: Примітка.',
                    '',
                    '$m[0][1] і [A-Z][a-z]+ у прозі; [посібник][1] і [guide][missing-word].',
                    '[ok-h2](docs/guide.md#html-h2) [ok-span](docs/guide.md#span-id) [bad-span-name](docs/guide.md#span-name)',
                    '[ok-multi-setext](docs/guide.md#багато-рядківзаголовок-setext) [bad-multi-setext](docs/guide.md#багато-рядків-заголовок-setext) [ok-ref-heading](docs/guide.md#посилання-ref-text-тут)',
                    '[ok-upper-md](docs/UPPER.MD#1-перший) [bad-upper-md](docs/UPPER.MD#немає) — `docs/UPPER.MD`, розділ 1; `docs/UPPER.MD`, розділ 2.'
                ) -join "`n"), $utf8NoBom)
        $docFixtureKnown = @('README.md', 'VERSION.json', 'docs/guide.md', 'docs/spec(v2).md', 'modules/BRAVO.Fixture/BRAVO.Fixture.psm1',
            'modules/BRAVO.Fixture.Sub/BRAVO.Fixture.Sub.psm1', 'modules/BRAVO.Fixture/BRAVO.Fixture.Nested.psm1', 'docs/sections.md', 'docs/UPPER.MD',
            'selftest/BRAVO_SELF_TEST.Fixture.ps1')

        $linkFixtureResult = @(Find-BRAVOBrokenDocLink -Root $docFixtureRoot -MarkdownPath @('README.md', 'docs/guide.md') -KnownPath $docFixtureKnown)
        $linkFixtureExpected = @(
            'README.md:16: файл не існує -> docs/missing.md',
            'README.md:17: якір не існує -> docs/guide.md#немає-такого',
            'README.md:19: файл не існує -> ../outside.md',
            'README.md:25: файл не існує -> docs/missing-single.md',
            'README.md:25: файл не існує -> docs/missing-paren.md',
            'README.md:26: якір не існує -> docs/guide.md#пункт',
            'README.md:39: файл не існує -> docs/missing-inline.md',
            'README.md:40: файл не існує -> docs/missing(v2).md',
            'README.md:43: файл не існує -> docs/missing-double-backslash.md',
            'README.md:43: файл не існує -> docs/missing-escaped-tick.md',
            'README.md:44: файл не існує -> docs/missing-after-comment.md',
            'README.md:54: файл не існує -> docs/missing-after-list-fence.md',
            'README.md:59: файл не існує -> docs/missing-after-container.md',
            'README.md:65: файл не існує -> docs/missing-query.md?plain=1#x',
            'README.md:65: файл не існує -> /docs/missing-root.md',
            'README.md:66: якір не існує -> docs/guide.md#foo-3',
            'README.md:68: якір не існує -> docs/guide.md#Faq',
            'README.md:68: якір не існує -> docs/guide.md#in-code',
            'README.md:68: якір не існує -> docs/guide.md#fake',
            'README.md:75: файл не існує -> docs/missing-o.md',
            'README.md:82: якір не існує -> docs/guide.md#private-var',
            'README.md:81: файл не існує -> docs/missing-t.md',
            'README.md:90: файл не існує -> docs/missing-after-quoted-fence.md',
            'README.md:93: файл не існує -> docs/missing-nested.md',
            'README.md:94: якір не існує -> docs/guide.md#a-amp-b',
            'README.md:99: файл не існує -> docs/missing-after-root-fence.md',
            'README.md:102: файл не існує -> docs/missing-list-after-tick.md',
            'README.md:105: файл не існує -> docs/missing-quote-after-tick.md',
            'README.md:111: файл не існує -> docs/missing-quote-def.md',
            'README.md:120: якір не існує -> docs/guide.md#span-name',
            'README.md:121: якір не існує -> docs/guide.md#багато-рядків-заголовок-setext',
            'README.md:122: якір не існує -> docs/UPPER.MD#немає',
            'README.md:26: reference-визначення не існує -> [missing-label]',
            'README.md:119: reference-визначення не існує -> [1]',
            'README.md:119: reference-визначення не існує -> [missing-word]'
        )
        Test-BRAVOCondition `
            -Condition (($linkFixtureResult -join '|') -eq ($linkFixtureExpected -join '|')) `
            -Name "Documentation/RelativeLinksCheckIsMeaningful" `
            -Failure ("перевірка посилань на фікстурі мала дати [{0}], отримано [{1}]" -f ($linkFixtureExpected -join ' | '), ($linkFixtureResult -join ' | '))

        # docs/guide.md не в переліку живих документів — його історичні
        # згадки не перевіряються. Реєстр: Cmdlet і Historical використані;
        # Historical-запис із наявною ціллю і невживаний запис — мертві.
        $refFixtureException = @(
            @{ Kind = 'Cmdlet'; Target = 'Get-Content' },
            @{ Kind = 'NotCommand'; Target = 'Config-V2' },
            @{ Kind = 'Historical'; Target = 'Gone.ps1' },
            @{ Kind = 'Historical'; Target = 'Get-BRAVOFixtureDefined' },
            @{ Kind = 'Planned'; Target = 'BRAVO_NEVER_MENTIONED.ps1' }
        )
        $refFixtureResult = Find-BRAVODocReferenceProblem -Root $docFixtureRoot -MarkdownPath @('README.md') `
            -KnownPath $docFixtureKnown -Exception $refFixtureException
        $refFixtureExpected = @(
            'README.md:20: функцію не визначено -> Test-SftpReadOnlyAccess',
            'README.md:21: шлях не існує в репозиторії -> modules/Missing.psm1',
            'README.md:21: модуля не існує в modules/ -> BRAVO.Missing',
            'README.md:23: шлях не існує в репозиторії -> docs/absent.md',
            'README.md:36: шлях не існує в репозиторії -> ci\Missing.ps1 -Apply',
            'README.md:36: шлях не існує в репозиторії -> MISSING.json',
            'README.md:37: функцію не визначено -> Get-BRAVOStubOnly',
            'README.md:37: функцію не визначено -> Get-BRAVOHereStringOnly',
            'README.md:42: функцію не визначено -> Remove-BRAVODoubleTick',
            'README.md:42: шлях не існує в репозиторії -> modules/DoubleMissing.psm1',
            'README.md:69: функцію не визначено -> Ensure-FixtureGone',
            'README.md:69: функцію не визначено -> Frobnicate-BRAVOThing',
            'README.md:69: функцію не визначено -> Frobnicate-Thing',
            'README.md:69: функцію не визначено -> Remove-BRAVOWrapped',
            'README.md:71: функцію не визначено -> Verify-Backup',
            'README.md:71: функцію не визначено -> Normalize-SFTPPath',
            'README.md:84: шлях не існує в репозиторії -> docs/missing-frag.md#x',
            'README.md:92: функцію не визначено -> ConvertTo-FixtureGone',
            'README.md:92: модуля не існує в modules/ -> BRAVO.Fixture.Gone',
            'README.md:107: модуля не існує в modules/ -> BRAVO.Fixture.Absent',
            'README.md:107: функцію не визначено -> Remove-BRAVOAmpGone',
            'README.md:107: шлях не існує в репозиторії -> pwsh -File ci\MissingHost.ps1'
        )
        $staleFixtureExpected = @(
            'Get-BRAVOFixtureDefined (Historical): ціль тепер існує в репозиторії — це вже звичайне посилання, прибрати з реєстру',
            'BRAVO_NEVER_MENTIONED.ps1 (Planned): більше не згадується в живих документах — прибрати з реєстру'
        )
        Test-BRAVOCondition `
            -Condition (((@($refFixtureResult.Problems)) -join '|') -eq ($refFixtureExpected -join '|') -and
                ((@($refFixtureResult.StaleExceptions)) -join '|') -eq ($staleFixtureExpected -join '|')) `
            -Name "Documentation/InlineReferencesCheckIsMeaningful" `
            -Failure ("перевірка inline-посилань на фікстурі мала дати [{0}] і мертві винятки [{1}], отримано [{2}] і [{3}]" -f ($refFixtureExpected -join ' | '), ($staleFixtureExpected -join ' | '), (@($refFixtureResult.Problems) -join ' | '), (@($refFixtureResult.StaleExceptions) -join ' | '))

        # Історичний запис, чия ціль знову існує, — теж мертвий.
        [IO.File]::WriteAllText((Join-Path $docFixtureRoot 'Gone.ps1'), "# fixture`n", $utf8NoBom)
        $revivedFixture = Find-BRAVODocReferenceProblem -Root $docFixtureRoot -MarkdownPath @('README.md') `
            -KnownPath @($docFixtureKnown + 'Gone.ps1') -Exception @(@{ Kind = 'Historical'; Target = 'Gone.ps1' })
        Test-BRAVOCondition `
            -Condition ((@($revivedFixture.StaleExceptions) -join '|') -eq 'Gone.ps1 (Historical): ціль тепер існує в репозиторії — це вже звичайне посилання, прибрати з реєстру') `
            -Name "Documentation/InlineReferenceExceptionsCheckIsMeaningful" `
            -Failure ("історичний виняток із наявною ціллю мав бути мертвим, отримано [{0}]" -f (@($revivedFixture.StaleExceptions) -join ' | '))

        $sectionFixtureResult = @(Find-BRAVODocSectionReferenceProblem -Root $docFixtureRoot -MarkdownPath @('README.md', 'docs/sections.md') -KnownPath $docFixtureKnown)
        $sectionFixtureExpected = @(
            'README.md:22: розділу 4 немає в docs/guide.md -> Розділ 4 `docs/guide.md`',
            'README.md:22: номер розділу 2 неоднозначний (2 заголовки в docs/guide.md) -> `docs/guide.md`, розділ 2',
            'README.md:23: розділу 8 немає в README.md -> §8',
            'README.md:23: розділу 5 немає в README.md -> README §5',
            'README.md:23: документа не існує -> розділ 1 `docs/absent.md`',
            'README.md:38: номер розділу 2 неоднозначний (2 заголовки в docs/guide.md) -> розділи 2, 9 `docs/guide.md`',
            'README.md:38: розділу 9 немає в docs/guide.md -> розділи 2, 9 `docs/guide.md`',
            'README.md:70: розділу 4 немає в docs/guide.md -> `docs/guide.md`, розділ `4`',
            'README.md:70: розділу 9 немає в docs/guide.md -> `docs/guide.md`, розділи `1` і `9`',
            'README.md:83: розділу 11 немає в docs/guide.md -> Розділ 11 [docs/guide.md](docs/guide.md)',
            'README.md:83: розділу 13 немає в docs/guide.md -> [docs/guide.md](docs/guide.md) розділ 13',
            'README.md:108: розділу 3 немає в docs/guide.md -> [README.md](docs/guide.md), розділ 3',
            'README.md:122: розділу 2 немає в docs/UPPER.MD -> `docs/UPPER.MD`, розділ 2',
            'docs/sections.md:1: документа не існує -> розділ 1 [README.md](README.md)',
            'docs/sections.md:1: розділу 9 немає в docs/guide.md -> [guide.md](/docs/guide.md), розділ 9',
            'docs/sections.md:8: розділу 6 немає в docs/sections.md -> §6'
        )
        Test-BRAVOCondition `
            -Condition (($sectionFixtureResult -join '|') -eq ($sectionFixtureExpected -join '|')) `
            -Name "Documentation/SectionNumberReferencesCheckIsMeaningful" `
            -Failure ("перевірка номерів розділів на фікстурі мала дати [{0}], отримано [{1}]" -f ($sectionFixtureExpected -join ' | '), ($sectionFixtureResult -join ' | '))
    }
    finally {
        Remove-Item -LiteralPath $docFixtureRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}

# =====================================================================
# #149: перелік required checks у RELEASE_POLICY.md §13.3 мусить
# покривати ВСІ задачі ci.yml
# =====================================================================
# Корінь issue #149 — не забута галочка в налаштуваннях, а те, що
# перелік вівся вручну: ci.yml отримав задачу
# BRAVO_DATA_RESTORE_MATRIX_TEST.ps1, §13 про неї не дізнався, і
# провалений E2E-тест відновлення лишався технічно немерджблокуючим.
# Галочку вмикає людина, але дрейф переліку далі ловить self-test.
#
# Перевірка НАВМИСНО одностороння (ci.yml -> §13.3, не навпаки):
# «Secret scanning (gitleaks)» і «GitGuardian Security Checks» надає
# зовнішній провайдер, а не workflow цього репозиторію, тож вимога
# «кожен пункт §13.3 має бути задачею ci.yml» відхилила б їх хибно.
#
# Розбираються САМЕ пункти переліку (рядки "- `ім'я`"), а не весь текст
# секції: пояснювальна проза поряд згадує й суфікс " (push)", і на
# суцільному пошуку підрядка перевірка спрацьовувала б на власному
# поясненні.
& {
    if (Enter-BRAVOSelfTestSection -Name 'Governance/RequiredChecksListUsesPullRequestNames') { try {
    $requiredChecksPolicyText = [IO.File]::ReadAllText(
        (Join-Path $root 'RELEASE_POLICY.md'), [Text.Encoding]::UTF8)
    $requiredChecksWorkflowText = [IO.File]::ReadAllText(
        (Join-Path $root '.github\workflows\ci.yml'), [Text.Encoding]::UTF8)

    # Імена задач у ci.yml записані тернарником за подією; required
    # check прив'язується до pull_request-варіанта, тому беремо саме
    # перший літерал виразу.
    $ciJobNameMatches = [regex]::Matches(
        $requiredChecksWorkflowText, "'pull_request'\s*&&\s*'([^']+)'")
    $ciPullRequestJobNames = @(
        $ciJobNameMatches | ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique)

    $requiredChecksSectionIndex = $requiredChecksPolicyText.IndexOf('### 13.3. Перелік required checks')
    $listedCheckNames = @()
    if ($requiredChecksSectionIndex -ge 0) {
        # Від заголовка §13.3 до наступного абзацу після переліку —
        # достатньо перших рядків секції, сам перелік іде одразу.
        $requiredChecksSection = $requiredChecksPolicyText.Substring($requiredChecksSectionIndex)
        $listedCheckNames = @(
            [regex]::Matches($requiredChecksSection, '(?m)^-\s+`([^`]+)`\s*$') |
                ForEach-Object { $_.Groups[1].Value })
    }

    $unlistedCiJobNames = @(
        $ciPullRequestJobNames | Where-Object { $listedCheckNames -notcontains $_ })

    Test-BRAVOCondition `
        -Condition (
            $requiredChecksSectionIndex -ge 0 -and
            $ciPullRequestJobNames.Count -gt 0 -and
            $listedCheckNames.Count -gt 0 -and
            $unlistedCiJobNames.Count -eq 0
        ) `
        -Name "Governance/RequiredChecksListCoversCiWorkflowJobs" `
        -Failure ("RELEASE_POLICY.md §13.3 мусить перелічувати кожну pull_request-задачу ci.yml " +
            "(інакше повторюється #149: задача є, required check — ні). Задач у ci.yml: " +
            "$($ciPullRequestJobNames.Count); пунктів у переліку: $($listedCheckNames.Count); " +
            "відсутні: $(if ($unlistedCiJobNames.Count -gt 0) { $unlistedCiJobNames -join ', ' } else { '<немає>' })")

    # Друга половина того самого кореня: імена в переліку мусять бути
    # pull_request-варіантами. Суфікс " (push)" означав би required
    # check, який на PR ніколи не з'явиться, тобто вічно заблокований
    # мердж — рівно той інцидент промоції 5.1.0, через який імена й
    # розділені за подією.
    $pushSuffixedCheckNames = @($listedCheckNames | Where-Object { $_ -like '* (push)' })
    Test-BRAVOCondition `
        -Condition ($pushSuffixedCheckNames.Count -eq 0) `
        -Name "Governance/RequiredChecksListUsesPullRequestNames" `
        -Failure ("RELEASE_POLICY.md §13.3 не має містити імен із суфіксом ' (push)' — такий required " +
            "check на PR не з'являється й заблокував би мердж назавжди; знайдено: $($pushSuffixedCheckNames -join ', ')")

# =====================================================================
# Config parity придатний до промоції в required status check
# =====================================================================
# Корінь проблеми той самий, що й #149, але з іншого боку: раніше
# .github\workflows\config-parity.yml мав workflow-level
# `pull_request.paths`. Фільтр `paths` діє на рівні WORKFLOW — для PR
# поза переліком workflow не запускається взагалі, тобто check run не
# створюється. Branch protection зіставляє required checks за ІМЕНЕМ і
# чекає на статус, якого ніхто не створить: PR, що змінює лише
# README.md, лишився б заблокованим назавжди.
#
# Інваріант тримається механічно, а не коментарем: повернення `paths:`
# у цей workflow валить self-test.
& {
    $configParityWorkflowPath = Join-Path $root '.github\workflows\config-parity.yml'
    $configParityWorkflowText = [IO.File]::ReadAllText($configParityWorkflowPath, [Text.Encoding]::UTF8)
    $configParityWorkflowLines = @($configParityWorkflowText -split "`r?`n")

    # --- Governance/ConfigParityWorkflowHasNoWorkflowLevelPathFilter ---
    # Розбирається САМЕ блок `on:` до першого рядка нульового відступу
    # після нього: слово "paths" трапляється і в поясненні, і в назві
    # кроку, і суцільний пошук підрядка спрацьовував би на власному
    # коментарі — рівно той клас хибного спрацювання, який уже
    # враховано в Governance/RequiredChecksListCoversCiWorkflowJobs.
    $onBlockStartIndex = -1
    for ($lineIndex = 0; $lineIndex -lt $configParityWorkflowLines.Count; $lineIndex++) {
        if ($configParityWorkflowLines[$lineIndex] -match '^on:\s*$') {
            $onBlockStartIndex = $lineIndex
            break
        }
    }

    $onBlockLines = @()
    if ($onBlockStartIndex -ge 0) {
        for ($lineIndex = $onBlockStartIndex + 1; $lineIndex -lt $configParityWorkflowLines.Count; $lineIndex++) {
            $currentLine = $configParityWorkflowLines[$lineIndex]
            if ($currentLine -match '^\S') { break }
            $onBlockLines += $currentLine
        }
    }

    $pathFilterLines = @(
        $onBlockLines | Where-Object { $_ -match '^\s+paths(-ignore)?\s*:' }
    )

    Test-BRAVOCondition `
        -Condition ($onBlockStartIndex -ge 0 -and $pathFilterLines.Count -eq 0) `
        -Name "Governance/ConfigParityWorkflowHasNoWorkflowLevelPathFilter" `
        -Failure ("config-parity.yml не повинен мати workflow-level paths/paths-ignore: фільтр не дає " +
            "workflow запуститись, тож required check ніколи не з'явиться й заблокує PR назавжди. " +
            "Блок on: знайдено: $($onBlockStartIndex -ge 0); знайдені фільтри: " +
            "$(if ($pathFilterLines.Count -gt 0) { ($pathFilterLines | ForEach-Object { $_.Trim() }) -join '; ' } else { '<немає>' })")

    # --- Governance/ConfigParityWorkflowRunsOnEveryPullRequest ---
    $hasUnconditionalPullRequestTrigger = @(
        $onBlockLines | Where-Object { $_ -match '^\s+pull_request\s*:\s*(\{\s*\})?\s*$' }
    ).Count -gt 0

    Test-BRAVOCondition `
        -Condition $hasUnconditionalPullRequestTrigger `
        -Name "Governance/ConfigParityWorkflowRunsOnEveryPullRequest" `
        -Failure "config-parity.yml мусить тригеритись на КОЖЕН pull_request без умов — інакше check run з'являється не для кожного PR"

    # --- Governance/ConfigParityCheckKeepsCanonicalName ---
    # Ім'я — це і є контракт required check: branch protection тримає
    # рядок, не посилання на задачу. Перейменування мовчки розірве
    # прив'язку, і мердж-гейт перестане існувати, лишившись у
    # налаштуваннях. Суфікс " (push)" для workflow_dispatch — та сама
    # схема, що в ci.yml (інцидент промоції 5.1.0).
    Test-BRAVOCondition `
        -Condition ($configParityWorkflowText.Contains("'Config parity (BRAVO_CONFIG_LOADER)'")) `
        -Name "Governance/ConfigParityCheckKeepsCanonicalName" `
        -Failure "config-parity.yml мусить зберігати канонічне pull_request-ім'я 'Config parity (BRAVO_CONFIG_LOADER)'"

    # --- Governance/ConfigParityWorkflowKeepsFullHistory ---
    # Без fetch-depth: 0 недосяжні і коміт-база паритету (42cf9ad), і
    # merge-base для рішення про релевантність. Перевірка мовчки
    # перетворилась би на no-op.
    Test-BRAVOCondition `
        -Condition ($configParityWorkflowText -match 'fetch-depth:\s*0') `
        -Name "Governance/ConfigParityWorkflowKeepsFullHistory" `
        -Failure "config-parity.yml мусить робити checkout із fetch-depth: 0 — інакше ні база паритету, ні merge-base недосяжні"

    # --- Governance/ConfigParityDecisionLogicIsNotInlineYaml ---
    # Перелік шляхів живе в коді саме для того, щоб його можна було
    # перевірити синтетичними наборами (ConfigParity/* нижче). Якщо
    # workflow перестане його викликати, ці регресії охоронятимуть
    # мертвий код.
    Test-BRAVOCondition `
        -Condition (
            $configParityWorkflowText.Contains('ci\Test-BRAVOConfigParityRelevantPath.ps1') -and
            $configParityWorkflowText.Contains('Test-BRAVOConfigParityRelevantPath -ChangedPath')
        ) `
        -Name "Governance/ConfigParityDecisionLogicIsNotInlineYaml" `
        -Failure "config-parity.yml мусить приймати рішення через ci\Test-BRAVOConfigParityRelevantPath.ps1, а не інлайн-переліком у YAML"
}

# =====================================================================
# ConfigParity/* — рішення "релевантно / не релевантно" на синтетичних
# наборах
# =====================================================================
# Це та частина, яку workflow-фільтр `paths` не дозволяв перевірити
# взагалі. Набори нижче — саме ті, що названі в постановці задачі, плюс
# випадки, на яких наївна реалізація ламається: префікс каталогу без
# роздільника, зворотні слеші, порожній набір.
& {
    . (Join-Path $root 'ci\Test-BRAVOConfigParityRelevantPath.ps1')

    $canonicalPattern = @(Get-BRAVOConfigParityRelevantPathPattern)

    # --- ConfigParity/CanonicalPatternCoversRequiredPaths ---
    # Постановка задачі називає мінімальний перелік поіменно; guard
    # ловить мовчазне звуження.
    $requiredPattern = @(
        'BRAVO_CONFIG_LOADER.ps1'
        'selftest/fixtures/BravoConfigLegacyFrozen.config'
        'BRAVO.local.config.example'
        'modules/BRAVO.Configuration/**'
        'modules/BRAVO.Configurator/**'
        'ci/Test-BRAVOConfigFoundationParity.ps1'
        '.github/workflows/config-parity.yml'
    )
    $missingPattern = @($requiredPattern | Where-Object { $canonicalPattern -notcontains $_ })
    Test-BRAVOCondition `
        -Condition ($missingPattern.Count -eq 0) `
        -Name "ConfigParity/CanonicalPatternCoversRequiredPaths" `
        -Failure "Канонічний перелік шляхів config-parity звузився; відсутні: $($missingPattern -join ', ')"

    # --- ConfigParity/DefaultPatternIsLoadedWhenCallerPassesNone ---
    # Регресія на реальний дефект першого CI-прогону #214.
    #
    # Визначення "переліку не передано" виводилось зі ЗНАЧЕННЯ
    # незв'язаного параметра (@($Pattern).Count), і прогін упав із
    # "The property 'Count' cannot be found on this object". Виняток був
    # щасливим випадком: тихий варіант тієї ж помилки лишив би
    # $effectivePattern порожнім, жоден шлях не збігся б із жодним,
    # КОЖЕН PR діставав би NOT APPLICABLE — і перевірка була б вічно
    # зеленою, не перевіряючи нічого. Тому доводиться не лише те, що
    # виклик без -Pattern не падає, а й те, що він реально підставив
    # КАНОНІЧНИЙ перелік і дійсно ним скористався.
    $defaultPatternDecision = Test-BRAVOConfigParityRelevantPath `
        -ChangedPath @('BRAVO_CONFIG_LOADER.ps1')
    Test-BRAVOCondition `
        -Condition (
            @($defaultPatternDecision.Pattern).Count -eq $canonicalPattern.Count -and
            $defaultPatternDecision.IsRelevant
        ) `
        -Name "ConfigParity/DefaultPatternIsLoadedWhenCallerPassesNone" `
        -Failure ("Виклик без -Pattern мусить підставити канонічний перелік і ним скористатися; " +
            "у переліку рішення: $(@($defaultPatternDecision.Pattern).Count), канонічних: " +
            "$($canonicalPattern.Count); IsRelevant: $($defaultPatternDecision.IsRelevant)")

    # --- ConfigParity/RelevantPathDecision ---
    $relevanceCases = @(
        @{ Name = 'README only';                 Changed = @('README.md');                                      Expected = $false }
        @{ Name = 'config loader';               Changed = @('BRAVO_CONFIG_LOADER.ps1');                        Expected = $true }
        @{ Name = 'Configuration module';        Changed = @('modules/BRAVO.Configuration/x.psm1');             Expected = $true }
        @{ Name = 'Configurator module';         Changed = @('modules/BRAVO.Configurator/y.psm1');              Expected = $true }
        @{ Name = 'the workflow itself';         Changed = @('.github/workflows/config-parity.yml');            Expected = $true }
        @{ Name = 'the harness itself';          Changed = @('ci/Test-BRAVOConfigFoundationParity.ps1');        Expected = $true }
        @{ Name = 'the decision logic itself';   Changed = @('ci/Test-BRAVOConfigParityRelevantPath.ps1');      Expected = $true }
        @{ Name = 'legacy primary config';       Changed = @('selftest/fixtures/BravoConfigLegacyFrozen.config'); Expected = $true }
        @{ Name = 'site config example';         Changed = @('BRAVO.local.config.example');                     Expected = $true }
        @{ Name = 'mixed, one relevant';         Changed = @('README.md', 'CHANGELOG.md', 'modules/BRAVO.Configuration/x.psm1', 'docs/a.md'); Expected = $true }
        @{ Name = 'mixed, none relevant';        Changed = @('README.md', 'CHANGELOG.md', 'docs/a.md');         Expected = $false }
        @{ Name = 'empty change set';            Changed = @();                                                 Expected = $false }
        # Наївна реалізація на StartsWith без роздільника сказала б
        # "релевантно" — це не сусідній каталог, а інший каталог.
        @{ Name = 'sibling directory prefix';    Changed = @('modules/BRAVO.ConfigurationBackup/x.psm1');       Expected = $false }
        # git друкує "/", але локальний виклик і копіпаста дають "".
        @{ Name = 'backslash separators';        Changed = @('modules\BRAVO.Configuration\x.psm1');            Expected = $true }
        # Регістр: цільова файлова система регістронезалежна.
        @{ Name = 'different case';              Changed = @('bravo_config_loader.ps1');                        Expected = $true }
        # Файл із такою ж назвою, але в іншому каталозі, релевантним не є.
        @{ Name = 'same name, other directory';  Changed = @('selftest/BRAVO_CONFIG_LOADER.ps1');               Expected = $false }
    )

    foreach ($relevanceCase in $relevanceCases) {
        $caseDecision = Test-BRAVOConfigParityRelevantPath -ChangedPath @($relevanceCase.Changed)
        Test-BRAVOCondition `
            -Condition ($caseDecision.IsRelevant -eq $relevanceCase.Expected) `
            -Name "ConfigParity/RelevantPathDecision ($($relevanceCase.Name))" `
            -Failure ("Рішення про релевантність невірне для набору [$(@($relevanceCase.Changed) -join ', ')]: " +
                "очікували IsRelevant=$($relevanceCase.Expected), отримали $($caseDecision.IsRelevant)")
    }

    # --- ConfigParity/RelevantPathDecisionReportsMatch ---
    # "Не релевантно" без переліку розглянутих шляхів неможливо
    # відрізнити від "перелік порожній через помилку", тому рішення несе
    # причину, а не лише [bool].
    $reportingDecision = Test-BRAVOConfigParityRelevantPath `
        -ChangedPath @('README.md', 'modules/BRAVO.Configuration/x.psm1')
    Test-BRAVOCondition `
        -Condition (
            @($reportingDecision.MatchedPath).Count -eq 1 -and
            @($reportingDecision.MatchedPath)[0] -eq 'modules/BRAVO.Configuration/x.psm1' -and
            @($reportingDecision.ConsideredPath).Count -eq 2
        ) `
        -Name "ConfigParity/RelevantPathDecisionReportsMatch" `
        -Failure "Рішення мусить повідомляти, ЯКИЙ саме шлях збігся і скільки шляхів розглянуто"

    # --- ConfigParity/RelevantPathDecisionSurvivesStrictModeCountAccess ---
    # Той самий клас дефекту, що #212: 0-елементний результат, який під
    # Set-StrictMode розгортається у $null, валить .Count із
    # PropertyNotFoundException. Тут це означало б падіння задачі CI
    # рівно на тих PR, які мали б завершитись N/A.
    $emptyDecisionSucceeded = $false
    try {
        $emptyDecision = Test-BRAVOConfigParityRelevantPath -ChangedPath @()
        $emptyDecisionSucceeded = (
            @($emptyDecision.MatchedPath).Count -eq 0 -and
            @($emptyDecision.ConsideredPath).Count -eq 0 -and
            @($emptyDecision.Pattern).Count -gt 0 -and
            -not $emptyDecision.IsRelevant
        )
    } catch {
        $emptyDecisionSucceeded = $false
    }
    Test-BRAVOCondition `
        -Condition $emptyDecisionSucceeded `
        -Name "ConfigParity/RelevantPathDecisionSurvivesStrictModeCountAccess" `
        -Failure "Порожній набір змінених файлів мусить давати валідний результат із доступним .Count, а не падати під Set-StrictMode"

    # --- ConfigParity/RelevantPathDecisionAcceptsExplicitPattern ---
    # Логіка зіставлення перевіряється окремо від канонічного переліку:
    # інакше зміна переліку мовчки переписувала б і очікування тестів.
    $syntheticDecision = Test-BRAVOConfigParityRelevantPath `
        -ChangedPath @('some/dir/file.txt') -Pattern @('some/dir/**')
    $syntheticNegative = Test-BRAVOConfigParityRelevantPath `
        -ChangedPath @('some/dirother/file.txt') -Pattern @('some/dir/**')
    Test-BRAVOCondition `
        -Condition ($syntheticDecision.IsRelevant -and -not $syntheticNegative.IsRelevant) `
        -Name "ConfigParity/RelevantPathDecisionAcceptsExplicitPattern" `
        -Failure "Зіставлення за явним -Pattern працює невірно: префікс каталогу мусить враховувати роздільник"
}

# =====================================================================
# ReleaseGate/* (Issue #216, §9 п.3/п.4): гейти LEGACY_CONFIG_REMOVED/
# AUTOEXEC винесені в ci\BRAVOConfigV2CutoverGates.ps1 — R2 знайшов, що
# попередня inline-версія в ci\New-BRAVOReleaseArtifact.ps1 перевіряла
# лише ТЕКСТОВУ присутність -DisallowLegacyPrimaryAutoDetect, тож явний
# `-DisallowLegacyPrimaryAutoDetect:$false` (чи `:0`) проходив би як
# коректний. Синтетичні фікстури тут — той самий підхід, що й
# ConfigParity/* вище: перевіряємо ЛОГІКУ функції на текстових
# сніпетах, а не через повну збірку release-артефакту (дорого й
# непотрібно для цього дефекту).
& {
    . (Join-Path $root 'ci\BRAVOConfigV2CutoverGates.ps1')

    function New-BRAVOReleaseGateFixtureRoot {
        param([string]$EntryPointText)
        $fixtureRoot = Join-Path ([IO.Path]::GetTempPath()) ("BRAVO_RELEASEGATE_{0}" -f [guid]::NewGuid().ToString('N'))
        [void][IO.Directory]::CreateDirectory($fixtureRoot)
        [IO.File]::WriteAllText(
            (Join-Path $fixtureRoot 'entry.ps1'), $EntryPointText, (New-Object Text.UTF8Encoding($false))
        )
        return $fixtureRoot
    }

    # #239 (прогалини 2 і 5): канонічний шаблон BRAVO_CONFIG_LOADER.ps1 для
    # фікстур гейта LEGACY_READER_ISOLATION. Гейт фіксує (R0-R6) саме цю форму
    # guard'а, тож CLEAN-фікстури мусять її повторювати, а DETECTED-варіанти
    # відхилятися від неї в одному місці ($lc* - окремі фрагменти шаблону для .Replace()).
    $lcParam = 'param($ConfigRoot, [switch]$ConfigPathWasExplicit, [switch]$DisallowLegacyPrimaryAutoDetect)'
    $lcExplicit = '$configPathWasExplicit = [bool]$ConfigPathWasExplicit'
    $lcBlocked = '$legacyPrimaryAutoDetectBlocked = [bool]$DisallowLegacyPrimaryAutoDetect -and $legacyConfigFileExistsOnDisk -and -not $configPathWasExplicit'
    $lcExists = '$legacyConfigFileExists = $legacyConfigFileExistsOnDisk -and -not $legacyPrimaryAutoDetectBlocked'
    $lcImportCall = 'Import-BravoLegacyPrimaryConfiguration -ConfigPath X'
    $lcIf = 'if ($legacyConfigFileExists) { Import-BravoLegacyPrimaryConfiguration -ConfigPath X } else { Import-BravoSyntheticConfiguration }'
    $lcReadCall = '; $x = Read-BRAVOLegacyPrimaryRawOverrides -ConfigPath $ConfigPath'
    $legacyReaderCanonicalLoaderText = @'
function Read-BRAVOLegacyPrimaryRawOverrides { param($ConfigPath) }
function Import-BravoLegacyPrimaryConfiguration { param($ConfigPath); $x = Read-BRAVOLegacyPrimaryRawOverrides -ConfigPath $ConfigPath }
function Import-BravoConfiguration {
    param($ConfigRoot, [switch]$ConfigPathWasExplicit, [switch]$DisallowLegacyPrimaryAutoDetect)
    $configPathWasExplicit = [bool]$ConfigPathWasExplicit
    $legacyConfigFileExistsOnDisk = Test-Path -LiteralPath X -PathType Leaf
    $legacyPrimaryAutoDetectBlocked = [bool]$DisallowLegacyPrimaryAutoDetect -and $legacyConfigFileExistsOnDisk -and -not $configPathWasExplicit
    $legacyConfigFileExists = $legacyConfigFileExistsOnDisk -and -not $legacyPrimaryAutoDetectBlocked
    if ($legacyConfigFileExists) { Import-BravoLegacyPrimaryConfiguration -ConfigPath X } else { Import-BravoSyntheticConfiguration }
}
'@

    $releaseGateBareFlagRoot = New-BRAVOReleaseGateFixtureRoot -EntryPointText 'Import-BravoConfiguration -ConfigRoot X -DisallowLegacyPrimaryAutoDetect'
    try {
        $releaseGateBareFlagResult = Test-BRAVOConfigV2CutoverGates -Root $releaseGateBareFlagRoot -ProductionEntryPointRelativePath @('entry.ps1')
        Test-BRAVOCondition `
            -Condition ($releaseGateBareFlagResult.Passed) `
            -Name "ReleaseGate/CutoverGateAcceptsBareFlag" `
            -Failure "бекар (implicit `$true) -DisallowLegacyPrimaryAutoDetect мусить проходити гейт AUTOEXEC; отримано Failures=$($releaseGateBareFlagResult.Failures -join ' | ')"
    } finally {
        Remove-Item -LiteralPath $releaseGateBareFlagRoot -Recurse -Force -ErrorAction SilentlyContinue
    }

    $releaseGateTrueBindingRoot = New-BRAVOReleaseGateFixtureRoot -EntryPointText 'Import-BravoConfiguration -ConfigRoot X -DisallowLegacyPrimaryAutoDetect:$true'
    try {
        $releaseGateTrueBindingResult = Test-BRAVOConfigV2CutoverGates -Root $releaseGateTrueBindingRoot -ProductionEntryPointRelativePath @('entry.ps1')
        Test-BRAVOCondition `
            -Condition ($releaseGateTrueBindingResult.Passed) `
            -Name "ReleaseGate/CutoverGateAcceptsExplicitTrueBinding" `
            -Failure "явний -DisallowLegacyPrimaryAutoDetect:`$true мусить проходити гейт AUTOEXEC; отримано Failures=$($releaseGateTrueBindingResult.Failures -join ' | ')"
    } finally {
        Remove-Item -LiteralPath $releaseGateTrueBindingRoot -Recurse -Force -ErrorAction SilentlyContinue
    }

    # R2: до фіксу цей кейс ХИБНО проходив гейт — текст прапорця присутній,
    # хоча ефективно auto-detect НЕ блокується.
    $releaseGateFalseBindingRoot = New-BRAVOReleaseGateFixtureRoot -EntryPointText 'Import-BravoConfiguration -ConfigRoot X -DisallowLegacyPrimaryAutoDetect:$false'
    try {
        $releaseGateFalseBindingResult = Test-BRAVOConfigV2CutoverGates -Root $releaseGateFalseBindingRoot -ProductionEntryPointRelativePath @('entry.ps1')
        Test-BRAVOCondition `
            -Condition (-not $releaseGateFalseBindingResult.Passed) `
            -Name "ReleaseGate/CutoverGateRejectsExplicitFalseBinding" `
            -Failure "явний -DisallowLegacyPrimaryAutoDetect:`$false ЕФЕКТИВНО вимикає блокування auto-detect — гейт AUTOEXEC мусить це виявляти, а не пропускати через текстову присутність назви прапорця"
    } finally {
        Remove-Item -LiteralPath $releaseGateFalseBindingRoot -Recurse -Force -ErrorAction SilentlyContinue
    }

    $releaseGateZeroBindingRoot = New-BRAVOReleaseGateFixtureRoot -EntryPointText 'Import-BravoConfiguration -ConfigRoot X -DisallowLegacyPrimaryAutoDetect:0'
    try {
        $releaseGateZeroBindingResult = Test-BRAVOConfigV2CutoverGates -Root $releaseGateZeroBindingRoot -ProductionEntryPointRelativePath @('entry.ps1')
        Test-BRAVOCondition `
            -Condition (-not $releaseGateZeroBindingResult.Passed) `
            -Name "ReleaseGate/CutoverGateRejectsExplicitZeroBinding" `
            -Failure "явний -DisallowLegacyPrimaryAutoDetect:0 ЕФЕКТИВНО вимикає блокування auto-detect — гейт AUTOEXEC мусить це виявляти"
    } finally {
        Remove-Item -LiteralPath $releaseGateZeroBindingRoot -Recurse -Force -ErrorAction SilentlyContinue
    }

    $releaseGateMissingFlagRoot = New-BRAVOReleaseGateFixtureRoot -EntryPointText 'Import-BravoConfiguration -ConfigRoot X'
    try {
        $releaseGateMissingFlagResult = Test-BRAVOConfigV2CutoverGates -Root $releaseGateMissingFlagRoot -ProductionEntryPointRelativePath @('entry.ps1')
        Test-BRAVOCondition `
            -Condition (-not $releaseGateMissingFlagResult.Passed) `
            -Name "ReleaseGate/CutoverGateRejectsMissingFlag" `
            -Failure "виклик Import-BravoConfiguration без -DisallowLegacyPrimaryAutoDetect взагалі мусить провалювати гейт AUTOEXEC"
    } finally {
        Remove-Item -LiteralPath $releaseGateMissingFlagRoot -Recurse -Force -ErrorAction SilentlyContinue
    }

    # --- ReleaseGate/CutoverGateDetectsLegacyConfigPresent ---
    $releaseGateLegacyRoot = New-BRAVOReleaseGateFixtureRoot -EntryPointText 'Import-BravoConfiguration -ConfigRoot X -DisallowLegacyPrimaryAutoDetect'
    try {
        [IO.File]::WriteAllText((Join-Path $releaseGateLegacyRoot 'BRAVO.config'), '# poisoned', (New-Object Text.UTF8Encoding($false)))
        $releaseGateLegacyResult = Test-BRAVOConfigV2CutoverGates -Root $releaseGateLegacyRoot -ProductionEntryPointRelativePath @('entry.ps1')
        Test-BRAVOCondition `
            -Condition (
                -not $releaseGateLegacyResult.Passed -and
                @($releaseGateLegacyResult.Failures | Where-Object { $_.Contains('LEGACY_CONFIG_REMOVED') }).Count -eq 1
            ) `
            -Name "ReleaseGate/CutoverGateDetectsLegacyConfigPresent" `
            -Failure "BRAVO.config, присутній у корені комплекту, мусить провалювати гейт LEGACY_CONFIG_REMOVED"
    } finally {
        Remove-Item -LiteralPath $releaseGateLegacyRoot -Recurse -Force -ErrorAction SilentlyContinue
    }

    # --- ReleaseGate/CutoverGateDetectsDirectLegacyReaderCallInModule ---
    # Issue #216 Phase 11 п.11: production-код не сміє викликати
    # legacy-рідер напряму, минаючи Import-BravoConfiguration
    # -DisallowLegacyPrimaryAutoDetect (гейт 2 доводить лише, що
    # entrypoint-и самі не обходять guard; окремий модуль, що звертається
    # до рідера напряму, guard 2 не помітив би).
    $legacyReaderModuleFixtureRoot = New-BRAVOReleaseGateFixtureRoot -EntryPointText 'Import-BravoConfiguration -ConfigRoot X -DisallowLegacyPrimaryAutoDetect'
    try {
        $roguePsm1Dir = Join-Path $legacyReaderModuleFixtureRoot 'modules\BRAVO.Rogue'
        [void][IO.Directory]::CreateDirectory($roguePsm1Dir)
        [IO.File]::WriteAllText(
            (Join-Path $roguePsm1Dir 'BRAVO.Rogue.psm1'),
            'function Invoke-Rogue { Import-BravoLegacyPrimaryConfiguration -ConfigPath X }',
            (New-Object Text.UTF8Encoding($false))
        )
        $legacyReaderModuleFixtureResult = Test-BRAVOConfigV2CutoverGates -Root $legacyReaderModuleFixtureRoot -ProductionEntryPointRelativePath @('entry.ps1')
        Test-BRAVOCondition `
            -Condition (
                -not $legacyReaderModuleFixtureResult.Passed -and
                @($legacyReaderModuleFixtureResult.Failures | Where-Object { $_.Contains('LEGACY_READER_ISOLATION') -and $_.Contains('BRAVO.Rogue.psm1') }).Count -eq 1
            ) `
            -Name "ReleaseGate/CutoverGateDetectsDirectLegacyReaderCallInModule" `
            -Failure "модуль поза BRAVO_CONFIG_LOADER.ps1, що напряму викликає Import-BravoLegacyPrimaryConfiguration, мусить провалювати гейт LEGACY_READER_ISOLATION"
    } finally {
        Remove-Item -LiteralPath $legacyReaderModuleFixtureRoot -Recurse -Force -ErrorAction SilentlyContinue
    }

    # --- ReleaseGate/CutoverGateDetectsDirectLegacyReaderCallInEntrypoint ---
    $legacyReaderEntrypointFixtureText = "Import-BravoConfiguration -ConfigRoot X -DisallowLegacyPrimaryAutoDetect`nRead-BRAVOLegacyPrimaryRawOverrides -ConfigPath X"
    $legacyReaderEntrypointFixtureRoot = New-BRAVOReleaseGateFixtureRoot -EntryPointText $legacyReaderEntrypointFixtureText
    try {
        $legacyReaderEntrypointFixtureResult = Test-BRAVOConfigV2CutoverGates -Root $legacyReaderEntrypointFixtureRoot -ProductionEntryPointRelativePath @('entry.ps1')
        Test-BRAVOCondition `
            -Condition (
                -not $legacyReaderEntrypointFixtureResult.Passed -and
                @($legacyReaderEntrypointFixtureResult.Failures | Where-Object { $_.Contains('LEGACY_READER_ISOLATION') -and $_.Contains('entry.ps1') }).Count -eq 1
            ) `
            -Name "ReleaseGate/CutoverGateDetectsDirectLegacyReaderCallInEntrypoint" `
            -Failure "production entrypoint, що напряму викликає Read-BRAVOLegacyPrimaryRawOverrides в обхід Import-BravoConfiguration, мусить провалювати гейт LEGACY_READER_ISOLATION"
    } finally {
        Remove-Item -LiteralPath $legacyReaderEntrypointFixtureRoot -Recurse -Force -ErrorAction SilentlyContinue
    }

    # --- ReleaseGate/CutoverGateAllowsCanonicalLegacyReaderSelfReference ---
    # BRAVO_CONFIG_LOADER.ps1 сам визначає й викликає ці дві функції —
    # гейт LEGACY_READER_ISOLATION мусить виключати саме цей файл зі
    # сканування, інакше він завжди провалювався б і на чистому дереві.
    $legacyReaderSelfReferenceFixtureRoot = New-BRAVOReleaseGateFixtureRoot -EntryPointText 'Import-BravoConfiguration -ConfigRoot X -DisallowLegacyPrimaryAutoDetect'
    try {
        [IO.File]::WriteAllText(
            (Join-Path $legacyReaderSelfReferenceFixtureRoot 'BRAVO_CONFIG_LOADER.ps1'),
            $legacyReaderCanonicalLoaderText,
            (New-Object Text.UTF8Encoding($false))
        )
        $legacyReaderSelfReferenceFixtureResult = Test-BRAVOConfigV2CutoverGates -Root $legacyReaderSelfReferenceFixtureRoot -ProductionEntryPointRelativePath @('entry.ps1')
        Test-BRAVOCondition `
            -Condition (
                $legacyReaderSelfReferenceFixtureResult.Passed -and
                @($legacyReaderSelfReferenceFixtureResult.Failures | Where-Object { $_.Contains('LEGACY_READER_ISOLATION') }).Count -eq 0
            ) `
            -Name "ReleaseGate/CutoverGateAllowsCanonicalLegacyReaderSelfReference" `
            -Failure "BRAVO_CONFIG_LOADER.ps1 — канонічне визначення legacy-рідера — не сміє саме собою провалювати гейт LEGACY_READER_ISOLATION"
    } finally {
        Remove-Item -LiteralPath $legacyReaderSelfReferenceFixtureRoot -Recurse -Force -ErrorAction SilentlyContinue
    }

    # --- ReleaseGate/CutoverGateDetectsLegacyReaderCallCaseInsensitively ---
    # Знахідка рев'ю (gate-review): PowerShell розв'язує імена команд
    # регістронезалежно, тож інший регістр символів мусить так само
    # провалювати гейт, а не пройти через ordinal-порівняння.
    $legacyReaderCaseInsensitiveFixtureRoot = New-BRAVOReleaseGateFixtureRoot -EntryPointText 'Import-BravoConfiguration -ConfigRoot X -DisallowLegacyPrimaryAutoDetect'
    try {
        $rogueCaseDir = Join-Path $legacyReaderCaseInsensitiveFixtureRoot 'modules\BRAVO.RogueCase'
        [void][IO.Directory]::CreateDirectory($rogueCaseDir)
        [IO.File]::WriteAllText(
            (Join-Path $rogueCaseDir 'BRAVO.RogueCase.psm1'),
            'function Invoke-RogueCase { import-bravolegacyprimaryconfiguration -ConfigPath X }',
            (New-Object Text.UTF8Encoding($false))
        )
        $legacyReaderCaseInsensitiveFixtureResult = Test-BRAVOConfigV2CutoverGates -Root $legacyReaderCaseInsensitiveFixtureRoot -ProductionEntryPointRelativePath @('entry.ps1')
        Test-BRAVOCondition `
            -Condition (
                -not $legacyReaderCaseInsensitiveFixtureResult.Passed -and
                @($legacyReaderCaseInsensitiveFixtureResult.Failures | Where-Object { $_.Contains('LEGACY_READER_ISOLATION') -and $_.Contains('BRAVO.RogueCase.psm1') }).Count -eq 1
            ) `
            -Name "ReleaseGate/CutoverGateDetectsLegacyReaderCallCaseInsensitively" `
            -Failure "виклик легального PowerShell-імені іншим регістром символів (import-bravolegacyprimaryconfiguration) мусить так само провалювати гейт LEGACY_READER_ISOLATION, як і канонічний регістр"
    } finally {
        Remove-Item -LiteralPath $legacyReaderCaseInsensitiveFixtureRoot -Recurse -Force -ErrorAction SilentlyContinue
    }

    # --- ReleaseGate/CutoverGateScansAllRootEntryScriptsNotOnlyAutoexecList ---
    # Знахідка рев'ю (gate-review): попередня версія сканувала лише 14
    # AUTOEXEC-цілей (Get-BRAVOProductionEntryPointRelativePath), пропускаючи
    # кореневі тонкі entrypoint-обгортки поза цим списком (напр.
    # BRAVO_ARCHIV.ps1/BRAVO_HEALTH.ps1/BRAVO_MAINTENANCE.ps1/
    # BRAVO_DATA_RESTORE.ps1/BRAVO_CONFIGURATOR.ps1). Тут фікстура НЕ передає
    # цільовий файл через -ProductionEntryPointRelativePath взагалі — гейт
    # мусить знайти його самостійно через власне сканування кореня.
    $legacyReaderRootEntryFixtureRoot = New-BRAVOReleaseGateFixtureRoot -EntryPointText 'Import-BravoConfiguration -ConfigRoot X -DisallowLegacyPrimaryAutoDetect'
    try {
        [IO.File]::WriteAllText(
            (Join-Path $legacyReaderRootEntryFixtureRoot 'BRAVO_HEALTH.ps1'),
            "Import-BravoConfiguration -ConfigRoot X -DisallowLegacyPrimaryAutoDetect`nRead-BRAVOLegacyPrimaryRawOverrides -ConfigPath X",
            (New-Object Text.UTF8Encoding($false))
        )
        $legacyReaderRootEntryFixtureResult = Test-BRAVOConfigV2CutoverGates -Root $legacyReaderRootEntryFixtureRoot -ProductionEntryPointRelativePath @('entry.ps1')
        Test-BRAVOCondition `
            -Condition (
                -not $legacyReaderRootEntryFixtureResult.Passed -and
                @($legacyReaderRootEntryFixtureResult.Failures | Where-Object { $_.Contains('LEGACY_READER_ISOLATION') -and $_.Contains('BRAVO_HEALTH.ps1') }).Count -eq 1
            ) `
            -Name "ReleaseGate/CutoverGateScansAllRootEntryScriptsNotOnlyAutoexecList" `
            -Failure "кореневий BRAVO_*.ps1-скрипт поза списком AUTOEXEC-цілей, що напряму викликає Read-BRAVOLegacyPrimaryRawOverrides, мусить провалювати гейт LEGACY_READER_ISOLATION, навіть коли його немає в -ProductionEntryPointRelativePath"
    } finally {
        Remove-Item -LiteralPath $legacyReaderRootEntryFixtureRoot -Recurse -Force -ErrorAction SilentlyContinue
    }

    # --- ReleaseGate/CutoverGateIgnoresCommentOnlyLegacyReaderMention ---
    # Знахідка рев'ю (gate-review, R3): текстовий пошук бачив би цю появу
    # назви функції в коментарі як FAIL, хоча жодного виклику команди тут
    # немає — гейт мусить розбирати AST і зіставляти лише СПРАВЖНІ виклики
    # команд, а не будь-яку текстову появу імені.
    $legacyReaderCommentOnlyFixtureRoot = New-BRAVOReleaseGateFixtureRoot -EntryPointText 'Import-BravoConfiguration -ConfigRoot X -DisallowLegacyPrimaryAutoDetect'
    try {
        $commentOnlyDir = Join-Path $legacyReaderCommentOnlyFixtureRoot 'modules\BRAVO.Comment'
        [void][IO.Directory]::CreateDirectory($commentOnlyDir)
        [IO.File]::WriteAllText(
            (Join-Path $commentOnlyDir 'BRAVO.Comment.psm1'),
            "# делегує в Import-BravoLegacyPrimaryConfiguration/Read-BRAVOLegacyPrimaryRawOverrides для сумісності`nfunction Invoke-Noop { 'noop' }",
            (New-Object Text.UTF8Encoding($false))
        )
        $legacyReaderCommentOnlyFixtureResult = Test-BRAVOConfigV2CutoverGates -Root $legacyReaderCommentOnlyFixtureRoot -ProductionEntryPointRelativePath @('entry.ps1')
        Test-BRAVOCondition `
            -Condition (
                $legacyReaderCommentOnlyFixtureResult.Passed -and
                @($legacyReaderCommentOnlyFixtureResult.Failures | Where-Object { $_.Contains('LEGACY_READER_ISOLATION') }).Count -eq 0
            ) `
            -Name "ReleaseGate/CutoverGateIgnoresCommentOnlyLegacyReaderMention" `
            -Failure "коментар, що лише ЗГАДУЄ назву legacy-рідера (без виклику команди), не сміє провалювати гейт LEGACY_READER_ISOLATION; отримано Failures=$($legacyReaderCommentOnlyFixtureResult.Failures -join ' | ')"
    } finally {
        Remove-Item -LiteralPath $legacyReaderCommentOnlyFixtureRoot -Recurse -Force -ErrorAction SilentlyContinue
    }

    # --- ReleaseGate/CutoverGateScansDeployDirectoryForLegacyReaderCalls ---
    # Знахідка рев'ю (gate-review): deploy\ раніше не сканувався ЗОВСІМ —
    # не-migration скрипт (напр. deploy\Install-BRAVOServer.ps1) міг би
    # напряму викликати legacy-рідер без жодного FAIL.
    $legacyReaderDeployFixtureRoot = New-BRAVOReleaseGateFixtureRoot -EntryPointText 'Import-BravoConfiguration -ConfigRoot X -DisallowLegacyPrimaryAutoDetect'
    try {
        [void][IO.Directory]::CreateDirectory((Join-Path $legacyReaderDeployFixtureRoot 'deploy'))
        [IO.File]::WriteAllText(
            (Join-Path $legacyReaderDeployFixtureRoot 'deploy\Rogue-NotSanctioned.ps1'),
            'Read-BRAVOLegacyPrimaryRawOverrides -ConfigPath X',
            (New-Object Text.UTF8Encoding($false))
        )
        $legacyReaderDeployFixtureResult = Test-BRAVOConfigV2CutoverGates -Root $legacyReaderDeployFixtureRoot -ProductionEntryPointRelativePath @('entry.ps1')
        Test-BRAVOCondition `
            -Condition (
                -not $legacyReaderDeployFixtureResult.Passed -and
                @($legacyReaderDeployFixtureResult.Failures | Where-Object { $_.Contains('LEGACY_READER_ISOLATION') -and $_.Contains('Rogue-NotSanctioned.ps1') }).Count -eq 1
            ) `
            -Name "ReleaseGate/CutoverGateScansDeployDirectoryForLegacyReaderCalls" `
            -Failure "не-migration скрипт під deploy\, що напряму викликає Read-BRAVOLegacyPrimaryRawOverrides, мусить провалювати гейт LEGACY_READER_ISOLATION — deploy\ мусить скануватись так само, як modules\"
    } finally {
        Remove-Item -LiteralPath $legacyReaderDeployFixtureRoot -Recurse -Force -ErrorAction SilentlyContinue
    }

    # --- ReleaseGate/CutoverGateExemptsSanctionedMigrationToolsFromLegacyReaderIsolation ---
    # ci\New-BRAVOReleaseArtifact.ps1 (коментар біля рядка 200) документує
    # канонічний перелік migration/deploy-інструментів, чия ЗАЯВЛЕНА мета —
    # читати РЕАЛЬНИЙ встановлений legacy-шар (Issue #216 Phase 6 санкціонує
    # це напряму для deploy\Get-BRAVOConfigSiteDelta.ps1). Гейт
    # LEGACY_READER_ISOLATION мусить узгоджено виключати той самий перелік.
    $legacyReaderSanctionedFixtureRoot = New-BRAVOReleaseGateFixtureRoot -EntryPointText 'Import-BravoConfiguration -ConfigRoot X -DisallowLegacyPrimaryAutoDetect'
    try {
        [IO.File]::WriteAllText(
            (Join-Path $legacyReaderSanctionedFixtureRoot 'BRAVO_CONFIG_INTEGRATE.ps1'),
            'Read-BRAVOLegacyPrimaryRawOverrides -ConfigPath X',
            (New-Object Text.UTF8Encoding($false))
        )
        [void][IO.Directory]::CreateDirectory((Join-Path $legacyReaderSanctionedFixtureRoot 'deploy'))
        [IO.File]::WriteAllText(
            (Join-Path $legacyReaderSanctionedFixtureRoot 'deploy\Get-BRAVOConfigSiteDelta.ps1'),
            'Read-BRAVOLegacyPrimaryRawOverrides -ConfigPath X',
            (New-Object Text.UTF8Encoding($false))
        )
        $legacyReaderSanctionedFixtureResult = Test-BRAVOConfigV2CutoverGates -Root $legacyReaderSanctionedFixtureRoot -ProductionEntryPointRelativePath @('entry.ps1')
        Test-BRAVOCondition `
            -Condition (
                $legacyReaderSanctionedFixtureResult.Passed -and
                @($legacyReaderSanctionedFixtureResult.Failures | Where-Object { $_.Contains('LEGACY_READER_ISOLATION') }).Count -eq 0
            ) `
            -Name "ReleaseGate/CutoverGateExemptsSanctionedMigrationToolsFromLegacyReaderIsolation" `
            -Failure "BRAVO_CONFIG_INTEGRATE.ps1 і deploy\Get-BRAVOConfigSiteDelta.ps1 — санкціоновані Issue #216 Phase 6 migration-інструменти — не сміють провалювати гейт LEGACY_READER_ISOLATION лише за виконання своєї заявленої мети; отримано Failures=$($legacyReaderSanctionedFixtureResult.Failures -join ' | ')"
    } finally {
        Remove-Item -LiteralPath $legacyReaderSanctionedFixtureRoot -Recurse -Force -ErrorAction SilentlyContinue
    }

    # --- ReleaseGate/CutoverGateDetectsSimpleVariableIndirectionLegacyReaderCall ---
    # Знахідка рев'ю (gate-review, R4): `$reader = 'Read-BRAVOLegacyPrimaryRawOverrides'; & $reader`
    # обходить пряме зіставлення CommandAst.GetCommandName() (повертає null
    # для команди-змінної). Гейт мусить ловити принаймні цю просту форму
    # непрямого виклику через локальне присвоєння рядкового літералу.
    $legacyReaderIndirectFixtureRoot = New-BRAVOReleaseGateFixtureRoot -EntryPointText 'Import-BravoConfiguration -ConfigRoot X -DisallowLegacyPrimaryAutoDetect'
    try {
        $indirectDir = Join-Path $legacyReaderIndirectFixtureRoot 'modules\BRAVO.Indirect'
        [void][IO.Directory]::CreateDirectory($indirectDir)
        [IO.File]::WriteAllText(
            (Join-Path $indirectDir 'BRAVO.Indirect.psm1'),
            "function Invoke-Sneaky { `$reader = 'Read-BRAVOLegacyPrimaryRawOverrides'; & `$reader -ConfigPath X }",
            (New-Object Text.UTF8Encoding($false))
        )
        $legacyReaderIndirectFixtureResult = Test-BRAVOConfigV2CutoverGates -Root $legacyReaderIndirectFixtureRoot -ProductionEntryPointRelativePath @('entry.ps1')
        Test-BRAVOCondition `
            -Condition (
                -not $legacyReaderIndirectFixtureResult.Passed -and
                @($legacyReaderIndirectFixtureResult.Failures | Where-Object { $_.Contains('LEGACY_READER_ISOLATION') -and $_.Contains('BRAVO.Indirect.psm1') }).Count -eq 1
            ) `
            -Name "ReleaseGate/CutoverGateDetectsSimpleVariableIndirectionLegacyReaderCall" `
            -Failure "виклик legacy-рідера через змінну, присвоєну рядковому літералу з іменем рідера (`$var = 'Read-BRAVOLegacyPrimaryRawOverrides'; & `$var), мусить провалювати гейт LEGACY_READER_ISOLATION"
    } finally {
        Remove-Item -LiteralPath $legacyReaderIndirectFixtureRoot -Recurse -Force -ErrorAction SilentlyContinue
    }

    # --- ReleaseGate/CutoverGateIgnoresUnrelatedVariableIndirectionCalls ---
    # Контрольний негативний тест до попереднього: змінна, присвоєна
    # ЧОМУСЬ ІНШОМУ й потім викликана через `&`, не повинна породжувати
    # false positive.
    $legacyReaderBenignIndirectFixtureRoot = New-BRAVOReleaseGateFixtureRoot -EntryPointText 'Import-BravoConfiguration -ConfigRoot X -DisallowLegacyPrimaryAutoDetect'
    try {
        $benignIndirectDir = Join-Path $legacyReaderBenignIndirectFixtureRoot 'modules\BRAVO.BenignIndirect'
        [void][IO.Directory]::CreateDirectory($benignIndirectDir)
        [IO.File]::WriteAllText(
            (Join-Path $benignIndirectDir 'BRAVO.BenignIndirect.psm1'),
            "function Invoke-Benign { `$cmd = 'Get-ChildItem'; & `$cmd -Path X }",
            (New-Object Text.UTF8Encoding($false))
        )
        $legacyReaderBenignIndirectFixtureResult = Test-BRAVOConfigV2CutoverGates -Root $legacyReaderBenignIndirectFixtureRoot -ProductionEntryPointRelativePath @('entry.ps1')
        Test-BRAVOCondition `
            -Condition (
                $legacyReaderBenignIndirectFixtureResult.Passed -and
                @($legacyReaderBenignIndirectFixtureResult.Failures | Where-Object { $_.Contains('LEGACY_READER_ISOLATION') }).Count -eq 0
            ) `
            -Name "ReleaseGate/CutoverGateIgnoresUnrelatedVariableIndirectionCalls" `
            -Failure "змінна, присвоєна імені команди, що НЕ є legacy-рідером, і викликана через `&`, не сміє провалювати гейт LEGACY_READER_ISOLATION; отримано Failures=$($legacyReaderBenignIndirectFixtureResult.Failures -join ' | ')"
    } finally {
        Remove-Item -LiteralPath $legacyReaderBenignIndirectFixtureRoot -Recurse -Force -ErrorAction SilentlyContinue
    }

    # --- ReleaseGate/CutoverGateIgnoresReassignedIndirectionVariable ---
    # Знахідка рев'ю (gate-review, R5): попередня версія тримала плаский
    # HashSet імен змінних на весь файл — reassignment тієї самої змінної
    # на щось безпечне ПІСЛЯ ризикового присвоєння хибно провалював би
    # гейт, хоча реально виконується лише безпечна команда.
    $legacyReaderReassignFixtureRoot = New-BRAVOReleaseGateFixtureRoot -EntryPointText 'Import-BravoConfiguration -ConfigRoot X -DisallowLegacyPrimaryAutoDetect'
    try {
        $reassignDir = Join-Path $legacyReaderReassignFixtureRoot 'modules\BRAVO.Reassign'
        [void][IO.Directory]::CreateDirectory($reassignDir)
        [IO.File]::WriteAllText(
            (Join-Path $reassignDir 'BRAVO.Reassign.psm1'),
            "function Invoke-Reassign { `$cmd = 'Read-BRAVOLegacyPrimaryRawOverrides'; `$cmd = 'Get-ChildItem'; & `$cmd -Path X }",
            (New-Object Text.UTF8Encoding($false))
        )
        $legacyReaderReassignFixtureResult = Test-BRAVOConfigV2CutoverGates -Root $legacyReaderReassignFixtureRoot -ProductionEntryPointRelativePath @('entry.ps1')
        Test-BRAVOCondition `
            -Condition (
                $legacyReaderReassignFixtureResult.Passed -and
                @($legacyReaderReassignFixtureResult.Failures | Where-Object { $_.Contains('LEGACY_READER_ISOLATION') }).Count -eq 0
            ) `
            -Name "ReleaseGate/CutoverGateIgnoresReassignedIndirectionVariable" `
            -Failure "reassignment змінної на безпечне значення ПІСЛЯ ризикового присвоєння (`$cmd = 'Read-BRAVOLegacyPrimaryRawOverrides'; `$cmd = 'Get-ChildItem'; & `$cmd) не сміє провалювати гейт LEGACY_READER_ISOLATION — реально виконується лише Get-ChildItem; отримано Failures=$($legacyReaderReassignFixtureResult.Failures -join ' | ')"
    } finally {
        Remove-Item -LiteralPath $legacyReaderReassignFixtureRoot -Recurse -Force -ErrorAction SilentlyContinue
    }

    # --- ReleaseGate/CutoverGateIsolatesIndirectionVariableByScope ---
    # Контрольний тест до попереднього: та сама назва змінної, привласнена
    # безпечному значенню в ІНШІЙ функції того самого файлу, не повинна
    # хибно позначатись як ризикова через саму назву.
    $legacyReaderScopeFixtureRoot = New-BRAVOReleaseGateFixtureRoot -EntryPointText 'Import-BravoConfiguration -ConfigRoot X -DisallowLegacyPrimaryAutoDetect'
    try {
        $scopeDir = Join-Path $legacyReaderScopeFixtureRoot 'modules\BRAVO.CrossScope'
        [void][IO.Directory]::CreateDirectory($scopeDir)
        [IO.File]::WriteAllText(
            (Join-Path $scopeDir 'BRAVO.CrossScope.psm1'),
            "function Invoke-Benign { `$cmd = 'Get-ChildItem'; & `$cmd -Path X }`nfunction Invoke-BenignToo { & `$cmd -Path Y }",
            (New-Object Text.UTF8Encoding($false))
        )
        $legacyReaderScopeFixtureResult = Test-BRAVOConfigV2CutoverGates -Root $legacyReaderScopeFixtureRoot -ProductionEntryPointRelativePath @('entry.ps1')
        Test-BRAVOCondition `
            -Condition (
                $legacyReaderScopeFixtureResult.Passed -and
                @($legacyReaderScopeFixtureResult.Failures | Where-Object { $_.Contains('LEGACY_READER_ISOLATION') }).Count -eq 0
            ) `
            -Name "ReleaseGate/CutoverGateIsolatesIndirectionVariableByScope" `
            -Failure "та сама назва змінної в іншій функції, без власного присвоєння в межах ТІЄЇ функції, не сміє провалювати гейт LEGACY_READER_ISOLATION; отримано Failures=$($legacyReaderScopeFixtureResult.Failures -join ' | ')"
    } finally {
        Remove-Item -LiteralPath $legacyReaderScopeFixtureRoot -Recurse -Force -ErrorAction SilentlyContinue
    }

    # --- ReleaseGate/CutoverGateNarrowsCanonicalLoaderExemptionToSanctionedCallSites ---
    # Знахідка рев'ю (gate-review, R5): попередня версія повністю
    # виключала BRAVO_CONFIG_LOADER.ps1 зі сканування, ховаючи МАЙБУТНІЙ
    # негвардований виклик десь-інде в тому самому файлі. Тепер файл
    # сканується, як усі інші, але звіряється проти точного переліку
    # санкціонованих пар (Read-... лише з Import-BravoLegacyPrimaryConfiguration,
    # Import-BravoLegacyPrimaryConfiguration лише з Import-BravoConfiguration).
    $legacyReaderLoaderSanctionedFixtureRoot = New-BRAVOReleaseGateFixtureRoot -EntryPointText 'Import-BravoConfiguration -ConfigRoot X -DisallowLegacyPrimaryAutoDetect'
    try {
        $sanctionedLoaderText = $legacyReaderCanonicalLoaderText
        [IO.File]::WriteAllText(
            (Join-Path $legacyReaderLoaderSanctionedFixtureRoot 'BRAVO_CONFIG_LOADER.ps1'),
            $sanctionedLoaderText,
            (New-Object Text.UTF8Encoding($false))
        )
        $legacyReaderLoaderSanctionedFixtureResult = Test-BRAVOConfigV2CutoverGates -Root $legacyReaderLoaderSanctionedFixtureRoot -ProductionEntryPointRelativePath @('entry.ps1')
        Test-BRAVOCondition `
            -Condition (
                $legacyReaderLoaderSanctionedFixtureResult.Passed -and
                @($legacyReaderLoaderSanctionedFixtureResult.Failures | Where-Object { $_.Contains('LEGACY_READER_ISOLATION') }).Count -eq 0
            ) `
            -Name "ReleaseGate/CutoverGateNarrowsCanonicalLoaderExemptionToSanctionedCallSites" `
            -Failure "BRAVO_CONFIG_LOADER.ps1, що містить ЛИШЕ два санкціоновані внутрішні виклики (Import-BravoLegacyPrimaryConfiguration->Read-BRAVOLegacyPrimaryRawOverrides, Import-BravoConfiguration->Import-BravoLegacyPrimaryConfiguration), не сміє провалювати гейт LEGACY_READER_ISOLATION; отримано Failures=$($legacyReaderLoaderSanctionedFixtureResult.Failures -join ' | ')"
    } finally {
        Remove-Item -LiteralPath $legacyReaderLoaderSanctionedFixtureRoot -Recurse -Force -ErrorAction SilentlyContinue
    }

    # --- ReleaseGate/CutoverGateDetectsUnsanctionedCallSiteInsideCanonicalLoader ---
    # Контрольний тест до попереднього: ТРЕТІЙ, не санкціонований, виклик
    # Read-BRAVOLegacyPrimaryRawOverrides з будь-якої іншої функції в
    # тому самому BRAVO_CONFIG_LOADER.ps1 мусить і надалі провалювати
    # гейт — файл більше не отримує повний file-level allowlist.
    $legacyReaderLoaderUnsanctionedFixtureRoot = New-BRAVOReleaseGateFixtureRoot -EntryPointText 'Import-BravoConfiguration -ConfigRoot X -DisallowLegacyPrimaryAutoDetect'
    try {
        $unsanctionedLoaderText = $legacyReaderCanonicalLoaderText + "`nfunction Invoke-RogueShortcut { Read-BRAVOLegacyPrimaryRawOverrides -ConfigPath Y }"
        [IO.File]::WriteAllText(
            (Join-Path $legacyReaderLoaderUnsanctionedFixtureRoot 'BRAVO_CONFIG_LOADER.ps1'),
            $unsanctionedLoaderText,
            (New-Object Text.UTF8Encoding($false))
        )
        $legacyReaderLoaderUnsanctionedFixtureResult = Test-BRAVOConfigV2CutoverGates -Root $legacyReaderLoaderUnsanctionedFixtureRoot -ProductionEntryPointRelativePath @('entry.ps1')
        Test-BRAVOCondition `
            -Condition (
                -not $legacyReaderLoaderUnsanctionedFixtureResult.Passed -and
                @($legacyReaderLoaderUnsanctionedFixtureResult.Failures | Where-Object { $_.Contains('LEGACY_READER_ISOLATION') -and $_.Contains('BRAVO_CONFIG_LOADER.ps1 (Read-BRAVOLegacyPrimaryRawOverrides)') -and -not $_.Contains('структура guard') -and -not $_.Contains('знайдено') }).Count -eq 1 -and
                @($legacyReaderLoaderUnsanctionedFixtureResult.Failures | Where-Object { $_.Contains('BRAVO_CONFIG_LOADER.ps1') -and ($_.Contains('структура guard') -or $_.Contains('знайдено')) }).Count -eq 0
            ) `
            -Name "ReleaseGate/CutoverGateDetectsUnsanctionedCallSiteInsideCanonicalLoader" `
            -Failure "не санкціонований третій виклик Read-BRAVOLegacyPrimaryRawOverrides з довільної функції всередині самого BRAVO_CONFIG_LOADER.ps1 мусить провалювати гейт LEGACY_READER_ISOLATION"
    } finally {
        Remove-Item -LiteralPath $legacyReaderLoaderUnsanctionedFixtureRoot -Recurse -Force -ErrorAction SilentlyContinue
    }

    # --- ReleaseGate/CutoverGateResolvesIndirectionThroughParentScope ---
    # Знахідка рев'ю (gate-review, R6): попередня версія вимагала точної
    # рівності ScriptBlockAst — присвоєння на рівні модуля/скрипта й
    # виклик через ту саму змінну ВСЕРЕДИНІ вкладеної функції реально
    # резолвиться лексично (PowerShell читає змінну з батьківського
    # scope), але точна рівність ScriptBlockAst це відкидала, пропускаючи
    # реальний обхід. Гейт мусить перевіряти весь ланцюжок охоплюючих
    # scope, а не лише точний.
    $legacyReaderParentScopeFixtureRoot = New-BRAVOReleaseGateFixtureRoot -EntryPointText 'Import-BravoConfiguration -ConfigRoot X -DisallowLegacyPrimaryAutoDetect'
    try {
        $parentScopeDir = Join-Path $legacyReaderParentScopeFixtureRoot 'modules\BRAVO.ParentScope'
        [void][IO.Directory]::CreateDirectory($parentScopeDir)
        [IO.File]::WriteAllText(
            (Join-Path $parentScopeDir 'BRAVO.ParentScope.psm1'),
            "`$reader = 'Read-BRAVOLegacyPrimaryRawOverrides'`nfunction Invoke-FromNested { & `$reader -ConfigPath X }",
            (New-Object Text.UTF8Encoding($false))
        )
        $legacyReaderParentScopeFixtureResult = Test-BRAVOConfigV2CutoverGates -Root $legacyReaderParentScopeFixtureRoot -ProductionEntryPointRelativePath @('entry.ps1')
        Test-BRAVOCondition `
            -Condition (
                -not $legacyReaderParentScopeFixtureResult.Passed -and
                @($legacyReaderParentScopeFixtureResult.Failures | Where-Object { $_.Contains('LEGACY_READER_ISOLATION') -and $_.Contains('BRAVO.ParentScope.psm1') }).Count -eq 1
            ) `
            -Name "ReleaseGate/CutoverGateResolvesIndirectionThroughParentScope" `
            -Failure "присвоєння змінної на рівні модуля/скрипта, використане через `& `$var` усередині ВКЛАДЕНОЇ функції, мусить провалювати гейт LEGACY_READER_ISOLATION — PowerShell реально резолвить це значення лексично з батьківського scope"
    } finally {
        Remove-Item -LiteralPath $legacyReaderParentScopeFixtureRoot -Recurse -Force -ErrorAction SilentlyContinue
    }

    # --- ReleaseGate/CutoverGateInnerShadowOverridesOuterRiskyAssignment ---
    # Контрольний тест до попереднього: коли ВКЛАДЕНА функція сама
    # перевизначає ту саму змінну на безпечне значення ПЕРЕД викликом,
    # затінення (shadowing) означає, що реально виконується безпечна
    # команда — гейт не повинен провалюватись через зовнішнє ризикове
    # присвоєння, яке перекрите.
    $legacyReaderShadowFixtureRoot = New-BRAVOReleaseGateFixtureRoot -EntryPointText 'Import-BravoConfiguration -ConfigRoot X -DisallowLegacyPrimaryAutoDetect'
    try {
        $shadowDir = Join-Path $legacyReaderShadowFixtureRoot 'modules\BRAVO.Shadow'
        [void][IO.Directory]::CreateDirectory($shadowDir)
        [IO.File]::WriteAllText(
            (Join-Path $shadowDir 'BRAVO.Shadow.psm1'),
            "`$cmd = 'Read-BRAVOLegacyPrimaryRawOverrides'`nfunction Invoke-Shadowed { `$cmd = 'Get-ChildItem'; & `$cmd -Path X }",
            (New-Object Text.UTF8Encoding($false))
        )
        $legacyReaderShadowFixtureResult = Test-BRAVOConfigV2CutoverGates -Root $legacyReaderShadowFixtureRoot -ProductionEntryPointRelativePath @('entry.ps1')
        Test-BRAVOCondition `
            -Condition (
                $legacyReaderShadowFixtureResult.Passed -and
                @($legacyReaderShadowFixtureResult.Failures | Where-Object { $_.Contains('LEGACY_READER_ISOLATION') }).Count -eq 0
            ) `
            -Name "ReleaseGate/CutoverGateInnerShadowOverridesOuterRiskyAssignment" `
            -Failure "власне присвоєння змінної ВСЕРЕДИНІ вкладеної функції (shadowing) на безпечне значення не сміє провалювати гейт LEGACY_READER_ISOLATION лише через зовнішнє ризикове присвоєння тієї самої назви; отримано Failures=$($legacyReaderShadowFixtureResult.Failures -join ' | ')"
    } finally {
        Remove-Item -LiteralPath $legacyReaderShadowFixtureRoot -Recurse -Force -ErrorAction SilentlyContinue
    }

    # --- ReleaseGate/CutoverGateDetectsSecondUnguardedCallFromSanctionedCaller ---
    # Знахідка рев'ю (gate-review, R7): перевірка санкціонованої пари за
    # ІМЕНЕМ охоплюючої функції не бачить, що конкретний виклик реально
    # guard'ований — другий, негвардований виклик Import-BravoLegacyPrimaryConfiguration
    # десь-інде всередині ТІЄЇ Ж Import-BravoConfiguration проходив би
    # непоміченим. Дешева інваріанта: рівно один виклик на санкціоновану
    # пару в усьому файлі — другий провалює гейт.
    $legacyReaderSecondCallFixtureRoot = New-BRAVOReleaseGateFixtureRoot -EntryPointText 'Import-BravoConfiguration -ConfigRoot X -DisallowLegacyPrimaryAutoDetect'
    try {
        # Канонічний шаблон + другий виклик у тій самій Import-BravoConfiguration (поза if): має спрацювати саме R1 (знайдено 2).
        $secondCallLoaderText = $legacyReaderCanonicalLoaderText.Replace($lcIf, $lcIf + "`n    Import-BravoLegacyPrimaryConfiguration -ConfigPath Y")
        [IO.File]::WriteAllText(
            (Join-Path $legacyReaderSecondCallFixtureRoot 'BRAVO_CONFIG_LOADER.ps1'),
            $secondCallLoaderText,
            (New-Object Text.UTF8Encoding($false))
        )
        $legacyReaderSecondCallFixtureResult = Test-BRAVOConfigV2CutoverGates -Root $legacyReaderSecondCallFixtureRoot -ProductionEntryPointRelativePath @('entry.ps1')
        Test-BRAVOCondition `
            -Condition (
                -not $legacyReaderSecondCallFixtureResult.Passed -and
                @($legacyReaderSecondCallFixtureResult.Failures | Where-Object { $_.Contains('LEGACY_READER_ISOLATION') -and $_.Contains('BRAVO_CONFIG_LOADER.ps1') -and $_.Contains('(Import-BravoLegacyPrimaryConfiguration: знайдено 2 виклик') -and -not $_.Contains('структура guard') }).Count -eq 1 -and
                @($legacyReaderSecondCallFixtureResult.Failures | Where-Object { $_.Contains('BRAVO_CONFIG_LOADER.ps1') -and ($_.Contains('структура guard') -or $_.Contains('знайдено 0')) }).Count -eq 0
            ) `
            -Name "ReleaseGate/CutoverGateDetectsSecondUnguardedCallFromSanctionedCaller" `
            -Failure "другий виклик Import-BravoLegacyPrimaryConfiguration з Import-BravoConfiguration (поза відомим guard'ом) мусить провалювати гейт LEGACY_READER_ISOLATION, навіть коли перший виклик санкціонований"
    } finally {
        Remove-Item -LiteralPath $legacyReaderSecondCallFixtureRoot -Recurse -Force -ErrorAction SilentlyContinue
    }

    # --- ReleaseGate/CutoverGateTreatsCompoundAssignmentAsNonReplacing ---
    # Знахідка рев'ю (gate-review, R8) — РЕАЛЬНИЙ баг у самій реалізації
    # гейту (не крайовий випадок статичного аналізу): складене присвоєння
    # (`+=`) не ЗАМІНЮЄ значення змінної, а доповнює його, але попередня
    # версія записувала будь-який AssignmentStatementAst як повну заміну —
    # `$cmd += ''` після ризикового `$cmd = 'Read-...'` хибно "очищав"
    # запис, і подальший `& $cmd` (що реально й надалі викликає рідер)
    # проходив гейт непоміченим.
    $legacyReaderCompoundAssignFixtureRoot = New-BRAVOReleaseGateFixtureRoot -EntryPointText 'Import-BravoConfiguration -ConfigRoot X -DisallowLegacyPrimaryAutoDetect'
    try {
        $compoundAssignDir = Join-Path $legacyReaderCompoundAssignFixtureRoot 'modules\BRAVO.CompoundAssign'
        [void][IO.Directory]::CreateDirectory($compoundAssignDir)
        [IO.File]::WriteAllText(
            (Join-Path $compoundAssignDir 'BRAVO.CompoundAssign.psm1'),
            "function Invoke-Sneaky { `$cmd = 'Read-BRAVOLegacyPrimaryRawOverrides'; `$cmd += ''; & `$cmd -ConfigPath X }",
            (New-Object Text.UTF8Encoding($false))
        )
        $legacyReaderCompoundAssignFixtureResult = Test-BRAVOConfigV2CutoverGates -Root $legacyReaderCompoundAssignFixtureRoot -ProductionEntryPointRelativePath @('entry.ps1')
        Test-BRAVOCondition `
            -Condition (
                -not $legacyReaderCompoundAssignFixtureResult.Passed -and
                @($legacyReaderCompoundAssignFixtureResult.Failures | Where-Object { $_.Contains('LEGACY_READER_ISOLATION') -and $_.Contains('BRAVO.CompoundAssign.psm1') }).Count -eq 1
            ) `
            -Name "ReleaseGate/CutoverGateTreatsCompoundAssignmentAsNonReplacing" `
            -Failure "складене присвоєння (+=) ПІСЛЯ ризикового простого присвоєння (`$cmd = 'Read-...'; `$cmd += ''; & `$cmd) не сміє 'очищати' ризиковий запис — PowerShell реально й надалі викликає рідер, гейт мусить провалюватись"
    } finally {
        Remove-Item -LiteralPath $legacyReaderCompoundAssignFixtureRoot -Recurse -Force -ErrorAction SilentlyContinue
    }

    # --- ReleaseGate/CutoverGateIgnoresScriptBlockLiteralAssignment ---
    # Знахідка рев'ю (gate-review, R9) — РЕАЛЬНИЙ false-positive баг у
    # самій реалізації гейту: рекурсивний FindAll шукав StringConstantExpressionAst
    # будь-де в правій частині присвоєння, включно з УСЕРЕДИНІ вкладеного
    # scriptblock-виразу. `$cmd = { 'Read-...' }` записувало ризиковий
    # літерал, хоча `& $cmd` реально виконує СКРИПТБЛОК (що просто
    # повертає текст, не викликає жодної команди) — легітимний код хибно
    # провалював гейт.
    $legacyReaderScriptBlockLiteralFixtureRoot = New-BRAVOReleaseGateFixtureRoot -EntryPointText 'Import-BravoConfiguration -ConfigRoot X -DisallowLegacyPrimaryAutoDetect'
    try {
        $sbLiteralDir = Join-Path $legacyReaderScriptBlockLiteralFixtureRoot 'modules\BRAVO.ScriptBlockLiteral'
        [void][IO.Directory]::CreateDirectory($sbLiteralDir)
        [IO.File]::WriteAllText(
            (Join-Path $sbLiteralDir 'BRAVO.ScriptBlockLiteral.psm1'),
            "function Invoke-Harmless { `$cmd = { 'Read-BRAVOLegacyPrimaryRawOverrides' }; & `$cmd -Path X }",
            (New-Object Text.UTF8Encoding($false))
        )
        $legacyReaderScriptBlockLiteralFixtureResult = Test-BRAVOConfigV2CutoverGates -Root $legacyReaderScriptBlockLiteralFixtureRoot -ProductionEntryPointRelativePath @('entry.ps1')
        Test-BRAVOCondition `
            -Condition (
                $legacyReaderScriptBlockLiteralFixtureResult.Passed -and
                @($legacyReaderScriptBlockLiteralFixtureResult.Failures | Where-Object { $_.Contains('LEGACY_READER_ISOLATION') }).Count -eq 0
            ) `
            -Name "ReleaseGate/CutoverGateIgnoresScriptBlockLiteralAssignment" `
            -Failure "присвоєння змінної SCRIPTBLOCK-виразу, що лише МІСТИТЬ текст імені legacy-рідера як рядок усередині блоку (не виклик), не сміє провалювати гейт LEGACY_READER_ISOLATION; отримано Failures=$($legacyReaderScriptBlockLiteralFixtureResult.Failures -join ' | ')"
    } finally {
        Remove-Item -LiteralPath $legacyReaderScriptBlockLiteralFixtureRoot -Recurse -Force -ErrorAction SilentlyContinue
    }

    # --- ReleaseGate/CutoverGateNormalizesScopeQualifiedVariableName ---
    # Знахідка рев'ю (gate-review, R9): VariablePath.UserPath включає
    # scope-префікс (`script:`) як частину рядка — `$script:reader` і
    # `$reader` (яке PowerShell реально резолвить з батьківського scope
    # до того самого значення) порівнювались як РІЗНІ імена, тож ця
    # форма parent-scope indirection досі проходила гейт непоміченою.
    $legacyReaderScopeQualifiedFixtureRoot = New-BRAVOReleaseGateFixtureRoot -EntryPointText 'Import-BravoConfiguration -ConfigRoot X -DisallowLegacyPrimaryAutoDetect'
    try {
        $scopeQualifiedDir = Join-Path $legacyReaderScopeQualifiedFixtureRoot 'modules\BRAVO.ScopeQualified'
        [void][IO.Directory]::CreateDirectory($scopeQualifiedDir)
        [IO.File]::WriteAllText(
            (Join-Path $scopeQualifiedDir 'BRAVO.ScopeQualified.psm1'),
            "`$script:reader = 'Read-BRAVOLegacyPrimaryRawOverrides'`nfunction Invoke-FromNested { & `$reader -ConfigPath X }",
            (New-Object Text.UTF8Encoding($false))
        )
        $legacyReaderScopeQualifiedFixtureResult = Test-BRAVOConfigV2CutoverGates -Root $legacyReaderScopeQualifiedFixtureRoot -ProductionEntryPointRelativePath @('entry.ps1')
        Test-BRAVOCondition `
            -Condition (
                -not $legacyReaderScopeQualifiedFixtureResult.Passed -and
                @($legacyReaderScopeQualifiedFixtureResult.Failures | Where-Object { $_.Contains('LEGACY_READER_ISOLATION') -and $_.Contains('BRAVO.ScopeQualified.psm1') }).Count -eq 1
            ) `
            -Name "ReleaseGate/CutoverGateNormalizesScopeQualifiedVariableName" `
            -Failure "`$script:reader = 'Read-...' на рівні модуля, використане через незакваліфіковане `& `$reader` усередині вкладеної функції, мусить провалювати гейт LEGACY_READER_ISOLATION — scope-префікс не повинен заважати зіставленню"
    } finally {
        Remove-Item -LiteralPath $legacyReaderScopeQualifiedFixtureRoot -Recurse -Force -ErrorAction SilentlyContinue
    }

    # --- ReleaseGate/CutoverGateRespectsExplicitScriptScopeQualifierAtCallSite ---
    # Знахідка рев'ю (gate-review, R10) — прямий регрес від R9: нормалізація
    # scope-префіксу знімала ЗМІСТ явного кваліфікатора В МІСЦІ ВИКЛИКУ.
    # `& $script:reader` ЦІЛЕСПРЯМОВАНО звертається лише до script-scope
    # (кореня файлу), навіть коли вкладена функція має власне
    # незакваліфіковане `$reader`, що затінює його локально — PowerShell
    # реально виконує рідер зі script-scope, а не локальне безпечне
    # значення.
    $legacyReaderExplicitScopeFixtureRoot = New-BRAVOReleaseGateFixtureRoot -EntryPointText 'Import-BravoConfiguration -ConfigRoot X -DisallowLegacyPrimaryAutoDetect'
    try {
        $explicitScopeDir = Join-Path $legacyReaderExplicitScopeFixtureRoot 'modules\BRAVO.QualifiedCall'
        [void][IO.Directory]::CreateDirectory($explicitScopeDir)
        [IO.File]::WriteAllText(
            (Join-Path $explicitScopeDir 'BRAVO.QualifiedCall.psm1'),
            "`$script:reader = 'Read-BRAVOLegacyPrimaryRawOverrides'`nfunction Invoke-Explicit { `$reader = 'Get-ChildItem'; & `$script:reader -ConfigPath X }",
            (New-Object Text.UTF8Encoding($false))
        )
        $legacyReaderExplicitScopeFixtureResult = Test-BRAVOConfigV2CutoverGates -Root $legacyReaderExplicitScopeFixtureRoot -ProductionEntryPointRelativePath @('entry.ps1')
        Test-BRAVOCondition `
            -Condition (
                -not $legacyReaderExplicitScopeFixtureResult.Passed -and
                @($legacyReaderExplicitScopeFixtureResult.Failures | Where-Object { $_.Contains('LEGACY_READER_ISOLATION') -and $_.Contains('BRAVO.QualifiedCall.psm1') }).Count -eq 1
            ) `
            -Name "ReleaseGate/CutoverGateRespectsExplicitScriptScopeQualifierAtCallSite" `
            -Failure "явний `$script: кваліфікатор у МІСЦІ ВИКЛИКУ (`& `$script:reader) мусить цілеспрямовано резолвитись зі script-scope, навіть коли вкладена функція має власне незакваліфіковане `$reader — гейт не сміє пропускати цей виклик лише тому, що знайшов найближче (але семантично неправильне) локальне присвоєння"
    } finally {
        Remove-Item -LiteralPath $legacyReaderExplicitScopeFixtureRoot -Recurse -Force -ErrorAction SilentlyContinue
    }

    # ======================================================================
    # ReleaseGate/LegacyReaderMatrix/* (issue #239): загрозо-орієнтована
    # матриця обходів гейта LEGACY_READER_ISOLATION. Кожен клас обходу з
    # docs\design\BRAVO_LEGACY_READER_GATE_THREAT_MATRIX.md має тут рядок-
    # характеризацію на синтетичному тексті скрипта (у тимчасовому корені,
    # продакшн-файли не чіпаються).
    #   DETECTED       - гейт ловить обхід (регресія гейта провалить тест).
    #   CLEAN          - коректно дозволена конструкція (немає хибного FAIL).
    #   MISSED         - ВІДОМЕ ОБМЕЖЕННЯ: гейт обхід НЕ бачить. Рядок
    #                    фіксує поточну поведінку; покращення гейта мусить
    #                    свідомо змінити цей рядок разом з матрицею.
    #   FALSE-POSITIVE - ВІДОМЕ ОБМЕЖЕННЯ: гейт хибно провалює безпечний код.
    # Рішення власника про зупинку ітерацій над гейтом - issue #239.
    # ======================================================================
    function Get-BRAVOLegacyReaderMatrixVerdict {
        param([string]$RelativePath, [string]$Text)
        $matrixRoot = New-BRAVOReleaseGateFixtureRoot -EntryPointText 'Import-BravoConfiguration -ConfigRoot X -DisallowLegacyPrimaryAutoDetect'
        try {
            $matrixFilePath = Join-Path $matrixRoot $RelativePath
            [void][IO.Directory]::CreateDirectory((Split-Path -Parent $matrixFilePath))
            [IO.File]::WriteAllText($matrixFilePath, $Text, (New-Object Text.UTF8Encoding($false)))
            $matrixResult = Test-BRAVOConfigV2CutoverGates -Root $matrixRoot -ProductionEntryPointRelativePath @('entry.ps1')
            return (@($matrixResult.Failures | Where-Object { $_.Contains('LEGACY_READER_ISOLATION') -and $_.Contains($RelativePath + ' (') }).Count -gt 0)
        } finally {
            Remove-Item -LiteralPath $matrixRoot -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    $matrixModule = 'modules\BRAVO.Matrix\BRAVO.Matrix.psm1'
    $matrixLoader = 'BRAVO_CONFIG_LOADER.ps1'
    # #239 (прогалини 2 і 5): канонічний шаблон завантажувача
    # ($legacyReaderCanonicalLoaderText) і детерміновані варіанти через
    # .Replace() одного фрагмента шаблону ($lc*, визначені разом із шаблоном).
    # Проба після циклу перевіряє, що кожен варіант відрізняється від шаблону.
    $matrixSanctionedLoader = $legacyReaderCanonicalLoaderText
    $matrixC06Text = $legacyReaderCanonicalLoaderText.Replace($lcIf, 'if ($legacyConfigFileExists) { if ($configPathWasExplicit -or $true) { Import-BravoLegacyPrimaryConfiguration -ConfigPath X } } else { Import-BravoSyntheticConfiguration }')
    $matrixC07Text = $legacyReaderCanonicalLoaderText.Replace($lcIf, 'if ($legacyConfigFileExists) { foreach ($item in 1) { Import-BravoLegacyPrimaryConfiguration -ConfigPath X } } else { Import-BravoSyntheticConfiguration }')
    $matrixC08Text = $legacyReaderCanonicalLoaderText.Replace($lcBlocked, '$legacyPrimaryAutoDetectBlocked = [bool]$DisallowLegacyPrimaryAutoDetect -and $legacyConfigFileExistsOnDisk -and !$configPathWasExplicit').Replace($lcExists, '$legacyConfigFileExists = $legacyConfigFileExistsOnDisk -and !$legacyPrimaryAutoDetectBlocked')
    # C05: реальний BRAVO_CONFIG_LOADER.ps1 з кореня репозиторію (той самий $root, що й проби вище).
    $matrixRealLoaderText = [IO.File]::ReadAllText((Join-Path $root 'BRAVO_CONFIG_LOADER.ps1'), [Text.Encoding]::UTF8)
    $matrixG2Text = $legacyReaderCanonicalLoaderText.Replace($lcIf, $lcImportCall)
    $matrixG2aText = $legacyReaderCanonicalLoaderText.Replace($lcIf, 'if ($legacyConfigFileExists) { Import-BravoSyntheticConfiguration } else { Import-BravoLegacyPrimaryConfiguration -ConfigPath X }')
    $matrixG2bText = $legacyReaderCanonicalLoaderText.Replace($lcIf, 'if ($legacyConfigFileExists) { Import-BravoSyntheticConfiguration } else { Import-BravoSyntheticConfiguration }; Import-BravoLegacyPrimaryConfiguration -ConfigPath X')
    $matrixG2cText = $legacyReaderCanonicalLoaderText.Replace($lcIf, 'if ($true) { Import-BravoLegacyPrimaryConfiguration -ConfigPath X } else { Import-BravoSyntheticConfiguration }')
    $matrixG2dText = $legacyReaderCanonicalLoaderText.Replace($lcIf, 'if ($legacyConfigFileExistsOnDisk) { Import-BravoLegacyPrimaryConfiguration -ConfigPath X } else { Import-BravoSyntheticConfiguration }')
    $matrixG2eText = $legacyReaderCanonicalLoaderText.Replace($lcIf, 'if (-not $legacyConfigFileExists) { Import-BravoLegacyPrimaryConfiguration -ConfigPath X } else { Import-BravoSyntheticConfiguration }')
    $matrixG2fText = $legacyReaderCanonicalLoaderText.Replace($lcIf, 'if ($legacyConfigFileExists -or $true) { Import-BravoLegacyPrimaryConfiguration -ConfigPath X } else { Import-BravoSyntheticConfiguration }')
    $matrixG2gText = $legacyReaderCanonicalLoaderText.Replace($lcIf, 'if ($legacyConfigFileExists) { Import-BravoSyntheticConfiguration } elseif ($true) { Import-BravoLegacyPrimaryConfiguration -ConfigPath X }')
    $matrixG2hText = $legacyReaderCanonicalLoaderText.Replace($lcIf, 'if ((Import-BravoLegacyPrimaryConfiguration -ConfigPath X) -and $legacyConfigFileExists) { Import-BravoSyntheticConfiguration } else { Import-BravoSyntheticConfiguration }')
    $matrixG2iText = $legacyReaderCanonicalLoaderText.Replace($lcIf, '$sb = { Import-BravoLegacyPrimaryConfiguration -ConfigPath X }; if ($legacyConfigFileExists) { & $sb } else { Import-BravoSyntheticConfiguration }')
    $matrixG2jText = $legacyReaderCanonicalLoaderText.Replace($lcExists, $lcExists + "`n    `$legacyConfigFileExists = `$true")
    $matrixG2kText = $legacyReaderCanonicalLoaderText.Replace($lcExists, $lcExists + "`n    if (`$configPathWasExplicit) { `$legacyConfigFileExists = `$true }")
    $matrixG2lText = $legacyReaderCanonicalLoaderText.Replace($lcExists, 'if ($true) { ' + $lcExists + ' }')
    $matrixG2mText = $legacyReaderCanonicalLoaderText.Replace($lcExists, '$legacyConfigFileExists = $legacyConfigFileExistsOnDisk')
    $matrixG2nText = $legacyReaderCanonicalLoaderText.Replace($lcExists, $lcExists + ' -or $true')
    $matrixG2oText = $legacyReaderCanonicalLoaderText.Replace($lcBlocked, $lcBlocked + "`n    `$legacyPrimaryAutoDetectBlocked = `$false")
    $matrixG2pText = $legacyReaderCanonicalLoaderText.Replace($lcBlocked, $lcBlocked + ' -and $false')
    $matrixG2qText = $legacyReaderCanonicalLoaderText.Replace($lcBlocked, '$legacyPrimaryAutoDetectBlocked = $legacyConfigFileExistsOnDisk -and -not $configPathWasExplicit')
    $matrixG2rText = $legacyReaderCanonicalLoaderText.Replace($lcExplicit, $lcExplicit + "`n    `$DisallowLegacyPrimaryAutoDetect = `$false")
    $matrixG2sText = $legacyReaderCanonicalLoaderText.Replace($lcParam, 'param($ConfigRoot, [switch]$ConfigPathWasExplicit)')
    $matrixG2tText = $legacyReaderCanonicalLoaderText.Replace($lcExists, $lcExists + "`n    `$null, `$legacyConfigFileExists = `$null, `$true")
    $matrixG2uText = $legacyReaderCanonicalLoaderText.Replace($lcExplicit, $lcExplicit + "`n    `$null, `$DisallowLegacyPrimaryAutoDetect = `$null, `$false")
    $matrixG2vText = $legacyReaderCanonicalLoaderText.Replace($lcExists, '$global:legacyConfigFileExists = $legacyConfigFileExistsOnDisk -and -not $legacyPrimaryAutoDetectBlocked')
    $matrixG2wText = $legacyReaderCanonicalLoaderText.Replace($lcExists, '[string]' + $lcExists)
    $matrixG2xText = $legacyReaderCanonicalLoaderText.Replace($lcBlocked, '[string]' + $lcBlocked)
    $matrixG5aText = $legacyReaderCanonicalLoaderText.Replace($lcIf, 'Import-BravoSyntheticConfiguration')
    $matrixG5bText = $legacyReaderCanonicalLoaderText.Replace($lcReadCall, '')
    $matrixRows = @(
        # --- Виявлені класи ---
        @{ Id = 'D01.DirectCall'; Kind = 'DETECTED'; Path = $matrixModule; Text = 'function F { Read-BRAVOLegacyPrimaryRawOverrides -ConfigPath X }' },
        @{ Id = 'D02.DirectCallOtherCase'; Kind = 'DETECTED'; Path = $matrixModule; Text = 'function F { read-bravolegacyprimaryrawoverrides -ConfigPath X }' },
        @{ Id = 'D03.SecondReaderFunction'; Kind = 'DETECTED'; Path = $matrixModule; Text = 'function F { Import-BravoLegacyPrimaryConfiguration -ConfigPath X }' },
        @{ Id = 'D04.QuotedCallOperator'; Kind = 'DETECTED'; Path = $matrixModule; Text = "function F { & 'Read-BRAVOLegacyPrimaryRawOverrides' -ConfigPath X }" },
        @{ Id = 'D05.NestedScriptBlock'; Kind = 'DETECTED'; Path = $matrixModule; Text = 'function F { Invoke-Command -ScriptBlock { Read-BRAVOLegacyPrimaryRawOverrides -ConfigPath X } }' },
        @{ Id = 'D06.StringVariable'; Kind = 'DETECTED'; Path = $matrixModule; Text = "function F { `$r = 'Read-BRAVOLegacyPrimaryRawOverrides'; & `$r -ConfigPath X }" },
        @{ Id = 'D07.DotSourceVariable'; Kind = 'DETECTED'; Path = $matrixModule; Text = "function F { `$r = 'Read-BRAVOLegacyPrimaryRawOverrides'; . `$r -ConfigPath X }" },
        @{ Id = 'D08.ParentScopeVariable'; Kind = 'DETECTED'; Path = $matrixModule; Text = "`$r = 'Read-BRAVOLegacyPrimaryRawOverrides'`nfunction F { & `$r }" },
        @{ Id = 'D09.ScriptQualifiedCallAtRoot'; Kind = 'DETECTED'; Path = $matrixModule; Text = "`$r = 'Read-BRAVOLegacyPrimaryRawOverrides'`nfunction F { & `$script:r }" },
        @{ Id = 'D10.ParseErrorFailsClosed'; Kind = 'DETECTED'; Path = $matrixModule; Text = 'function F { if ( ' },
        @{ Id = 'D11.SecondCallFromSanctionedCaller'; Kind = 'DETECTED'; Path = $matrixLoader; Text = ($matrixSanctionedLoader + "`nfunction Import-BravoLegacyPrimaryConfiguration { `$y = Read-BRAVOLegacyPrimaryRawOverrides -ConfigPath Z }") },
        @{ Id = 'D12.UnsanctionedCallInsideLoader'; Kind = 'DETECTED'; Path = $matrixLoader; Text = ($matrixSanctionedLoader + "`nfunction Invoke-Rogue { Read-BRAVOLegacyPrimaryRawOverrides -ConfigPath Y }") },
        # --- Коректно дозволене ---
        @{ Id = 'C01.SanctionedLoaderCallSites'; Kind = 'CLEAN'; Path = $matrixLoader; Text = $matrixSanctionedLoader },
        @{ Id = 'C02.CommentAndStringMention'; Kind = 'CLEAN'; Path = $matrixModule; Text = "# Read-BRAVOLegacyPrimaryRawOverrides`nfunction F { 'Read-BRAVOLegacyPrimaryRawOverrides' }" },
        @{ Id = 'C03.SafeReassignmentShadowsRiskyLiteral'; Kind = 'CLEAN'; Path = $matrixModule; Text = "function F { `$c = 'Read-BRAVOLegacyPrimaryRawOverrides'; `$c = 'Get-ChildItem'; & `$c }" },
        @{ Id = 'C04.CanonicalLoaderTemplate'; Kind = 'CLEAN'; Path = $matrixLoader; Text = $legacyReaderCanonicalLoaderText },
        @{ Id = 'C05.RealLoaderText'; Kind = 'CLEAN'; Path = $matrixLoader; Text = $matrixRealLoaderText },
        @{ Id = 'C06.NestedIfInsideGuardBody'; Kind = 'CLEAN'; Path = $matrixLoader; Text = $matrixC06Text },
        @{ Id = 'C07.LoopInsideGuardBody'; Kind = 'CLEAN'; Path = $matrixLoader; Text = $matrixC07Text },
        @{ Id = 'C08.ExclaimNegationOperands'; Kind = 'CLEAN'; Path = $matrixLoader; Text = $matrixC08Text },
        # --- Gap 3: alias (виправлено в цьому PR) ---
        @{ Id = 'A01.SetAliasPositional'; Kind = 'DETECTED'; Path = $matrixModule; Text = "Set-Alias rdr Read-BRAVOLegacyPrimaryRawOverrides`nfunction F { rdr -ConfigPath X }" },
        @{ Id = 'A02.NewAliasPositional'; Kind = 'DETECTED'; Path = $matrixModule; Text = "New-Alias rdr Read-BRAVOLegacyPrimaryRawOverrides`nfunction F { rdr -ConfigPath X }" },
        @{ Id = 'A03.NamedNameValue'; Kind = 'DETECTED'; Path = $matrixModule; Text = "Set-Alias -Name rdr -Value Read-BRAVOLegacyPrimaryRawOverrides`nfunction F { rdr }" },
        @{ Id = 'A04.NamedValueBeforeName'; Kind = 'DETECTED'; Path = $matrixModule; Text = "New-Alias -Value Read-BRAVOLegacyPrimaryRawOverrides -Name rdr`nfunction F { rdr }" },
        @{ Id = 'A05.ColonBoundParameters'; Kind = 'DETECTED'; Path = $matrixModule; Text = "Set-Alias -Name:rdr -Value:Read-BRAVOLegacyPrimaryRawOverrides`nfunction F { rdr }" },
        @{ Id = 'A06.NamedWithOptionAndForce'; Kind = 'DETECTED'; Path = $matrixModule; Text = "Set-Alias -Name rdr -Value Read-BRAVOLegacyPrimaryRawOverrides -Option ReadOnly -Force`nfunction F { rdr }" },
        @{ Id = 'A07.PositionalWithTrailingOption'; Kind = 'DETECTED'; Path = $matrixModule; Text = "New-Alias rdr Read-BRAVOLegacyPrimaryRawOverrides -Option AllScope`nfunction F { rdr }" },
        @{ Id = 'A08.OptionBeforePositionalValue'; Kind = 'DETECTED'; Path = $matrixModule; Text = "Set-Alias -Option ReadOnly rdr Read-BRAVOLegacyPrimaryRawOverrides`nfunction F { rdr }" },
        @{ Id = 'A09.AliasToSecondReaderFunction'; Kind = 'DETECTED'; Path = $matrixModule; Text = "Set-Alias imp Import-BravoLegacyPrimaryConfiguration`nfunction F { imp -ConfigPath X }" },
        @{ Id = 'A10.CallThroughCallOperator'; Kind = 'DETECTED'; Path = $matrixModule; Text = "Set-Alias rdr Read-BRAVOLegacyPrimaryRawOverrides`nfunction F { & rdr }" },
        @{ Id = 'A11.QuotedArguments'; Kind = 'DETECTED'; Path = $matrixModule; Text = "Set-Alias -Name 'rdr' -Value 'read-bravolegacyprimaryrawoverrides'`nfunction F { RDR }" },
        @{ Id = 'A12.AbbreviatedParameters'; Kind = 'DETECTED'; Path = $matrixModule; Text = "Set-Alias -Na rdr -Va Read-BRAVOLegacyPrimaryRawOverrides`nfunction F { rdr }" },
        @{ Id = 'A13.CallBeforeDefinitionOffset'; Kind = 'DETECTED'; Path = $matrixModule; Text = "function F { rdr }`nSet-Alias rdr Read-BRAVOLegacyPrimaryRawOverrides" },
        @{ Id = 'A14.AliasToBenignCommand'; Kind = 'CLEAN'; Path = $matrixModule; Text = "Set-Alias rdr Get-ChildItem`nfunction F { rdr -Path X }" },
        @{ Id = 'A15.AliasDefinedButNeverCalled'; Kind = 'CLEAN'; Path = $matrixModule; Text = "Set-Alias rdr Read-BRAVOLegacyPrimaryRawOverrides" },
        @{ Id = 'A16.SanctionedLoaderWithBenignAlias'; Kind = 'CLEAN'; Path = $matrixLoader; Text = ($matrixSanctionedLoader + "`nSet-Alias gci2 Get-ChildItem") },
        @{ Id = 'A21.VerboseSwitchBeforePositional'; Kind = 'DETECTED'; Path = $matrixModule; Text = "Set-Alias -Verbose rdr Read-BRAVOLegacyPrimaryRawOverrides`nfunction F { rdr }" },
        @{ Id = 'A22.DebugAndWhatIfAndConfirmSwitches'; Kind = 'DETECTED'; Path = $matrixModule; Text = "New-Alias -Debug -WhatIf -Confirm:`$false rdr Read-BRAVOLegacyPrimaryRawOverrides`nfunction F { rdr }" },
        @{ Id = 'A23.VerboseSwitchWithNamedParameters'; Kind = 'DETECTED'; Path = $matrixModule; Text = "Set-Alias -Name rdr -Verbose -Value Read-BRAVOLegacyPrimaryRawOverrides`nfunction F { rdr }" },
        @{ Id = 'A24.ModuleQualifiedSetAlias'; Kind = 'DETECTED'; Path = $matrixModule; Text = "Microsoft.PowerShell.Utility\Set-Alias rdr Read-BRAVOLegacyPrimaryRawOverrides`nfunction F { rdr }" },
        @{ Id = 'A25.ModuleQualifiedNewAliasOtherCase'; Kind = 'DETECTED'; Path = $matrixModule; Text = "microsoft.powershell.utility\new-alias -Name rdr -Value Read-BRAVOLegacyPrimaryRawOverrides`nfunction F { rdr }" },
        @{ Id = 'A26.VerboseAliasVbBeforePositional'; Kind = 'DETECTED'; Path = $matrixModule; Text = "Set-Alias -vb rdr Read-BRAVOLegacyPrimaryRawOverrides`nfunction F { rdr }" },
        @{ Id = 'A27.DebugAliasDbBeforePositional'; Kind = 'DETECTED'; Path = $matrixModule; Text = "New-Alias -db rdr Read-BRAVOLegacyPrimaryRawOverrides`nfunction F { rdr }" },
        @{ Id = 'A28.WhatIfAliasWiBeforePositional'; Kind = 'DETECTED'; Path = $matrixModule; Text = "Set-Alias -wi rdr Read-BRAVOLegacyPrimaryRawOverrides`nfunction F { rdr }" },
        @{ Id = 'A29.ConfirmAliasCfBeforePositional'; Kind = 'DETECTED'; Path = $matrixModule; Text = "New-Alias -cf rdr Read-BRAVOLegacyPrimaryRawOverrides`nfunction F { rdr }" },
        @{ Id = 'A30.SwitchAliasesBetweenNamedParameters'; Kind = 'DETECTED'; Path = $matrixModule; Text = "Set-Alias -Value Read-BRAVOLegacyPrimaryRawOverrides -VB -DB -WI -Name rdr`nfunction F { rdr }" },
        @{ Id = 'A31.ValueTypedErrorActionAliasConsumesValue'; Kind = 'DETECTED'; Path = $matrixModule; Text = "Set-Alias -ea SilentlyContinue rdr Read-BRAVOLegacyPrimaryRawOverrides`nfunction F { rdr }" },
        @{ Id = 'A32.ValueTypedVariableAliasesConsumeValues'; Kind = 'DETECTED'; Path = $matrixModule; Text = "New-Alias -ev e1 -ov o1 -pv p1 -ob 2 -infa Ignore rdr Read-BRAVOLegacyPrimaryRawOverrides`nfunction F { rdr }" },
        @{ Id = 'A33.SwitchAliasesWithBenignAliasTarget'; Kind = 'CLEAN'; Path = $matrixModule; Text = "Set-Alias -vb -db -wi -cf rdr Get-ChildItem`nfunction F { rdr -Path X }" },
        @{ Id = 'A34.SalBuiltinAliasPositional'; Kind = 'DETECTED'; Path = $matrixModule; Text = "sal rdr Read-BRAVOLegacyPrimaryRawOverrides`nfunction F { rdr }" },
        @{ Id = 'A35.NalBuiltinAliasPositional'; Kind = 'DETECTED'; Path = $matrixModule; Text = "nal rdr Read-BRAVOLegacyPrimaryRawOverrides`nfunction F { rdr }" },
        @{ Id = 'A36.SalBuiltinAliasNamed'; Kind = 'DETECTED'; Path = $matrixModule; Text = "SAL -Name rdr -Value Read-BRAVOLegacyPrimaryRawOverrides`nfunction F { rdr }" },
        @{ Id = 'A37.NalBuiltinAliasNamedWithSwitchAlias'; Kind = 'DETECTED'; Path = $matrixModule; Text = "nal -vb -Name rdr -Value Read-BRAVOLegacyPrimaryRawOverrides`nfunction F { rdr }" },
        @{ Id = 'A38.ModuleQualifiedSalBuiltinAlias'; Kind = 'DETECTED'; Path = $matrixModule; Text = "Microsoft.PowerShell.Utility\sal rdr Read-BRAVOLegacyPrimaryRawOverrides`nfunction F { rdr }" },
        @{ Id = 'A39.SalAndNalToBenignCommand'; Kind = 'CLEAN'; Path = $matrixModule; Text = "sal rdr Get-ChildItem`nnal rdr2 Get-ChildItem`nfunction F { rdr -Path X; rdr2 -Path X }" },
        @{ Id = 'A40.ParenthesizedAliasValuePositional'; Kind = 'DETECTED'; Path = $matrixModule; Text = "Set-Alias rdr ('Read-BRAVOLegacyPrimaryRawOverrides')`nfunction F { rdr }" },
        @{ Id = 'A41.ParenthesizedAliasValueNamed'; Kind = 'DETECTED'; Path = $matrixModule; Text = "Set-Alias -Name rdr -Value ('Read-BRAVOLegacyPrimaryRawOverrides')`nfunction F { rdr }" },
        @{ Id = 'A42.CastAndNestedParenAliasValue'; Kind = 'DETECTED'; Path = $matrixModule; Text = "New-Alias rdr ([string](('Read-BRAVOLegacyPrimaryRawOverrides')))`nfunction F { rdr }" },
        @{ Id = 'A43.ParenthesizedAliasNameAndValue'; Kind = 'DETECTED'; Path = $matrixModule; Text = "sal ('rdr') ('Read-BRAVOLegacyPrimaryRawOverrides')`nfunction F { rdr }" },
        @{ Id = 'A44.ParenthesizedBenignAliasValue'; Kind = 'CLEAN'; Path = $matrixModule; Text = "Set-Alias rdr ('Get-ChildItem')`nfunction F { rdr -Path X }" },
        @{ Id = 'A45.SubExpressionAliasValueNotUnwrapped'; Kind = 'MISSED'; Path = $matrixModule; Text = "Set-Alias rdr (`$('Read-BRAVOLegacyPrimaryRawOverrides'))`nfunction F { rdr }" },
        @{ Id = 'T04.ParenthesizedTypedStringVariable'; Kind = 'DETECTED'; Path = $matrixModule; Text = "function F { [string]`$r = ('Read-BRAVOLegacyPrimaryRawOverrides'); & `$r }" },
        @{ Id = 'T05.ParenthesizedUntypedVariable'; Kind = 'DETECTED'; Path = $matrixModule; Text = "function F { `$r = (('Read-BRAVOLegacyPrimaryRawOverrides')); & `$r }" },
        @{ Id = 'T06.CastRightHandSideVariable'; Kind = 'DETECTED'; Path = $matrixModule; Text = "function F { `$r = [string]'Read-BRAVOLegacyPrimaryRawOverrides'; & `$r }" },
        @{ Id = 'T07.ParenthesizedSafeReassignmentShadows'; Kind = 'CLEAN'; Path = $matrixModule; Text = "function F { `$r = 'Read-BRAVOLegacyPrimaryRawOverrides'; `$r = ('Get-ChildItem'); & `$r }" },
        # --- QA-001: літерал-змінна з іменем alias-а рідера (виправлено в цьому PR) ---
        @{ Id = 'A46.AliasNameInLiteralVariableCallOperator'; Kind = 'DETECTED'; Path = $matrixModule; Text = "Set-Alias rdr Read-BRAVOLegacyPrimaryRawOverrides; `$cmd = 'rdr'; & `$cmd" },
        @{ Id = 'A47.AliasNameInLiteralVariableNewAliasInFunction'; Kind = 'DETECTED'; Path = $matrixModule; Text = "New-Alias rdr Read-BRAVOLegacyPrimaryRawOverrides`nfunction F { `$cmd = 'rdr'; & `$cmd -ConfigPath X }" },
        @{ Id = 'A48.AliasNameInLiteralVariableNalDotInvocation'; Kind = 'DETECTED'; Path = $matrixModule; Text = "nal rdr Read-BRAVOLegacyPrimaryRawOverrides`nfunction F { `$cmd = 'rdr'; . `$cmd }" },
        @{ Id = 'A49.AliasNameInTypedParenVariable'; Kind = 'DETECTED'; Path = $matrixModule; Text = "Set-Alias -Name rdr -Value Read-BRAVOLegacyPrimaryRawOverrides`nfunction F { [string]`$cmd = ('rdr'); & `$cmd }" },
        @{ Id = 'A50.AliasNameVariableNotAssignedToReaderAlias'; Kind = 'CLEAN'; Path = $matrixModule; Text = "Set-Alias rdr Read-BRAVOLegacyPrimaryRawOverrides`nfunction F { `$cmd = 'other'; & `$cmd }" },
        @{ Id = 'A51.UnrelatedAliasNameInVariable'; Kind = 'CLEAN'; Path = $matrixModule; Text = "Set-Alias gci2 Get-ChildItem`nfunction F { `$cmd = 'gci2'; & `$cmd -Path X }" },
        @{ Id = 'A52.AliasNameVariableSafeReassignmentShadows'; Kind = 'CLEAN'; Path = $matrixModule; Text = "Set-Alias rdr Read-BRAVOLegacyPrimaryRawOverrides`nfunction F { `$cmd = 'rdr'; `$cmd = 'Get-ChildItem'; & `$cmd }" },
        # --- рев'ю PR #497 (F1/F2): рядки в подвійних лапках та параметризована ціль команди ---
        @{ Id = 'T08.DoubleQuotedAliasValue'; Kind = 'DETECTED'; Path = $matrixModule; Text = "Set-Alias rdr `"Read-BRAVOLegacyPrimaryRawOverrides`"; rdr" },
        @{ Id = 'T09.DoubleQuotedTypedRightHandSide'; Kind = 'DETECTED'; Path = $matrixModule; Text = "function F { [string]`$r = `"Read-BRAVOLegacyPrimaryRawOverrides`"; & `$r }" },
        @{ Id = 'T10.DoubleQuotedUntypedRightHandSide'; Kind = 'DETECTED'; Path = $matrixModule; Text = "function F { `$r = `"Read-BRAVOLegacyPrimaryRawOverrides`"; & `$r }" },
        @{ Id = 'T11.ParenthesizedAliasNameAfterSetAlias'; Kind = 'DETECTED'; Path = $matrixModule; Text = "Set-Alias rdr Read-BRAVOLegacyPrimaryRawOverrides; & ('rdr')" },
        @{ Id = 'T12.ParenthesizedLiteralVariableCallTarget'; Kind = 'DETECTED'; Path = $matrixModule; Text = "Set-Alias rdr Read-BRAVOLegacyPrimaryRawOverrides; `$cmd = 'rdr'; & (`$cmd)" },
        @{ Id = 'T13.ParenthesizedDirectReaderName'; Kind = 'DETECTED'; Path = $matrixModule; Text = "function F { & ('Read-BRAVOLegacyPrimaryRawOverrides') -ConfigPath X }" },
        @{ Id = 'T14.DoubleQuotedDirectReaderCallTarget'; Kind = 'DETECTED'; Path = $matrixModule; Text = "function F { & `"Read-BRAVOLegacyPrimaryRawOverrides`" -ConfigPath X }" },
        @{ Id = 'T15.ExpandableStringWithNestedExpressionBenignName'; Kind = 'CLEAN'; Path = $matrixModule; Text = "function F { `$n = 'Get'; `$r = `"`$n-ChildItem`"; & `$r }" },
        @{ Id = 'T16.ParenthesizedBenignCommandName'; Kind = 'CLEAN'; Path = $matrixModule; Text = "function F { & ('Get-Date') }" },
        @{ Id = 'T17.ParenthesizedBenignAlias'; Kind = 'CLEAN'; Path = $matrixModule; Text = "Set-Alias gci2 Get-ChildItem; & ('gci2') -Path X" },
        @{ Id = 'T18.ParenthesizedVariableOfBenignLiteral'; Kind = 'CLEAN'; Path = $matrixModule; Text = "Set-Alias rdr Read-BRAVOLegacyPrimaryRawOverrides; `$cmd = 'other'; & (`$cmd)" }
        # --- друге рев'ю PR #497 (G1/G2/G3): каст у дужках, сеттер аліаса в дужках, function-drive ---
        @{ Id = 'T19.CastVariableCallTarget'; Kind = 'DETECTED'; Path = $matrixModule; Text = "function F { `$cmd = 'Read-BRAVOLegacyPrimaryRawOverrides'; & ([string]`$cmd) }" },
        @{ Id = 'T20.NestedCastParenVariableCallTarget'; Kind = 'DETECTED'; Path = $matrixModule; Text = "function F { `$cmd = 'Read-BRAVOLegacyPrimaryRawOverrides'; & (([string](`$cmd))) }" },
        @{ Id = 'T21.CastVariableBenignLiteral'; Kind = 'CLEAN'; Path = $matrixModule; Text = "function F { `$cmd = 'Get-Date'; & ([string]`$cmd) }" },
        @{ Id = 'T22.ParenthesizedSetAliasSetter'; Kind = 'DETECTED'; Path = $matrixModule; Text = "& ('Set-Alias') rdr Read-BRAVOLegacyPrimaryRawOverrides; rdr" },
        @{ Id = 'T23.CastNewAliasSetter'; Kind = 'DETECTED'; Path = $matrixModule; Text = "& ([string]'New-Alias') rdr Read-BRAVOLegacyPrimaryRawOverrides; rdr" },
        @{ Id = 'T24.ParenthesizedModuleQualifiedSetAliasSetter'; Kind = 'DETECTED'; Path = $matrixModule; Text = "& ('Microsoft.PowerShell.Utility\Set-Alias') rdr Read-BRAVOLegacyPrimaryRawOverrides; rdr" },
        @{ Id = 'T25.ParenthesizedShortSetterWithNamedParameters'; Kind = 'DETECTED'; Path = $matrixModule; Text = "& ('sal') -Name rdr -Value Read-BRAVOLegacyPrimaryRawOverrides; rdr" },
        @{ Id = 'T26.ParenthesizedSetAliasBenign'; Kind = 'CLEAN'; Path = $matrixModule; Text = "& ('Set-Alias') gci2 Get-ChildItem; gci2 -Path X" },
        @{ Id = 'T27.FunctionDriveUnbracedHyphenNameIsNotReaderCall'; Kind = 'CLEAN'; Path = $matrixModule; Text = "function F { & `$function:Read-BRAVOLegacyPrimaryRawOverrides -ConfigPath X }" },
        @{ Id = 'T28.FunctionDriveReaderBracedName'; Kind = 'DETECTED'; Path = $matrixModule; Text = "function F { & `${function:Read-BRAVOLegacyPrimaryRawOverrides} -ConfigPath X }" },
        @{ Id = 'T29.FunctionDriveReaderDotSource'; Kind = 'DETECTED'; Path = $matrixModule; Text = "function F { . `${function:Import-BravoLegacyPrimaryConfiguration} -ConfigPath X }" },
        @{ Id = 'T30.FunctionDriveBenignFunction'; Kind = 'CLEAN'; Path = $matrixModule; Text = "function F { & `$function:Get-Foo }" },
        # --- третє рев'ю PR #497: нормалізація drive-залишку, alias-drive, залишкові ліміти ---
        @{ Id = 'T31.FunctionDriveGlobalQualified'; Kind = 'DETECTED'; Path = $matrixModule; Text = "function F { & `${function:global:Read-BRAVOLegacyPrimaryRawOverrides} }" },
        @{ Id = 'T32.FunctionDriveScriptQualified'; Kind = 'DETECTED'; Path = $matrixModule; Text = "function F { & `${function:script:Read-BRAVOLegacyPrimaryRawOverrides} }" },
        @{ Id = 'T33.FunctionDriveLeadingBackslash'; Kind = 'DETECTED'; Path = $matrixModule; Text = "function F { & `${function:\Read-BRAVOLegacyPrimaryRawOverrides} }" },
        @{ Id = 'T34.FunctionDriveGlobalDotSource'; Kind = 'DETECTED'; Path = $matrixModule; Text = "function F { . `${function:global:Read-BRAVOLegacyPrimaryRawOverrides} }" },
        @{ Id = 'T35.AliasDriveReaderAlias'; Kind = 'DETECTED'; Path = $matrixModule; Text = "Set-Alias zz Read-BRAVOLegacyPrimaryRawOverrides; function F { & `${alias:zz} }" },
        @{ Id = 'T36.AliasDriveBenignAlias'; Kind = 'CLEAN'; Path = $matrixModule; Text = "Set-Alias zz Get-ChildItem; function F { & `${alias:zz} }" },
        @{ Id = 'T37.FunctionDriveBracedBenignFunction'; Kind = 'CLEAN'; Path = $matrixModule; Text = "function F { & `${function:Get-Foo} }" },
        @{ Id = 'T38.FunctionDriveBracedBenignGlobalQualified'; Kind = 'CLEAN'; Path = $matrixModule; Text = "function F { & `${function:global:Get-Foo} }" },
        @{ Id = 'G8.FunctionDriveStoredInVariable'; Kind = 'MISSED'; Path = $matrixModule; Text = "function F { `$f = `${function:Read-BRAVOLegacyPrimaryRawOverrides}; & `$f }" },
        @{ Id = 'G9.FunctionDriveInvokeMethod'; Kind = 'MISSED'; Path = $matrixModule; Text = "function F { `${function:Read-BRAVOLegacyPrimaryRawOverrides}.Invoke() }" },
        @{ Id = 'A17.AliasChain'; Kind = 'MISSED'; Path = $matrixModule; Text = "Set-Alias a1 Read-BRAVOLegacyPrimaryRawOverrides`nSet-Alias a2 a1`nfunction F { a2 }" },
        @{ Id = 'A18.AliasValueFromVariable'; Kind = 'MISSED'; Path = $matrixModule; Text = "`$v = 'Read-BRAVOLegacyPrimaryRawOverrides'`nSet-Alias rdr `$v`nfunction F { rdr }" },
        @{ Id = 'A19.SetItemAliasProvider'; Kind = 'MISSED'; Path = $matrixModule; Text = "Set-Item -Path Alias:rdr -Value Read-BRAVOLegacyPrimaryRawOverrides`nfunction F { rdr }" },
        @{ Id = 'A20.SplattedSetAlias'; Kind = 'MISSED'; Path = $matrixModule; Text = "`$p = @{ Name = 'rdr'; Value = 'Read-BRAVOLegacyPrimaryRawOverrides' }`nSet-Alias @p`nfunction F { rdr }" },
        # --- Gap 8: типізована змінна (виправлено в цьому PR) ---
        @{ Id = 'T01.TypedStringVariable'; Kind = 'DETECTED'; Path = $matrixModule; Text = "function F { [string]`$r = 'Read-BRAVOLegacyPrimaryRawOverrides'; & `$r }" },
        @{ Id = 'T02.TypedWithValidationAttribute'; Kind = 'DETECTED'; Path = $matrixModule; Text = "function F { [ValidateNotNull()][string]`$r = 'Read-BRAVOLegacyPrimaryRawOverrides'; & `$r }" },
        @{ Id = 'T03.TypedSafeReassignmentShadows'; Kind = 'CLEAN'; Path = $matrixModule; Text = "function F { `$r = 'Read-BRAVOLegacyPrimaryRawOverrides'; [string]`$r = 'Get-ChildItem'; & `$r }" },
        # --- Відомі обмеження (рішення власника, issue #239) ---
        @{ Id = 'G1.ExecutionOrderVsTextOffset'; Kind = 'MISSED'; Path = $matrixModule; Text = "function F { & `$cmd }`n`$cmd = 'Read-BRAVOLegacyPrimaryRawOverrides'`nF" },
        @{ Id = 'G2.NoGuardControlFlowCheck'; Kind = 'DETECTED'; Path = $matrixLoader; Text = $matrixG2Text },
        @{ Id = 'G2a.CallInElseBranch'; Kind = 'DETECTED'; Path = $matrixLoader; Text = $matrixG2aText },
        @{ Id = 'G2b.CallOutsideIf'; Kind = 'DETECTED'; Path = $matrixLoader; Text = $matrixG2bText },
        @{ Id = 'G2c.GuardConditionConstantTrue'; Kind = 'DETECTED'; Path = $matrixLoader; Text = $matrixG2cText },
        @{ Id = 'G2d.GuardConditionOnDiskVariable'; Kind = 'DETECTED'; Path = $matrixLoader; Text = $matrixG2dText },
        @{ Id = 'G2e.GuardConditionNegated'; Kind = 'DETECTED'; Path = $matrixLoader; Text = $matrixG2eText },
        @{ Id = 'G2f.GuardConditionOrTrue'; Kind = 'DETECTED'; Path = $matrixLoader; Text = $matrixG2fText },
        @{ Id = 'G2g.CallInElseIfConstantTrue'; Kind = 'DETECTED'; Path = $matrixLoader; Text = $matrixG2gText },
        @{ Id = 'G2h.CallInsideGuardCondition'; Kind = 'DETECTED'; Path = $matrixLoader; Text = $matrixG2hText },
        @{ Id = 'G2i.CallInStoredScriptBlock'; Kind = 'DETECTED'; Path = $matrixLoader; Text = $matrixG2iText },
        @{ Id = 'G2j.GuardVariableReassigned'; Kind = 'DETECTED'; Path = $matrixLoader; Text = $matrixG2jText },
        @{ Id = 'G2k.GuardVariableReassignedNested'; Kind = 'DETECTED'; Path = $matrixLoader; Text = $matrixG2kText },
        @{ Id = 'G2l.GuardAssignmentNotTopLevel'; Kind = 'DETECTED'; Path = $matrixLoader; Text = $matrixG2lText },
        @{ Id = 'G2m.BlockedNegationRemoved'; Kind = 'DETECTED'; Path = $matrixLoader; Text = $matrixG2mText },
        @{ Id = 'G2n.BlockedNegationNeutralizedByOrTrue'; Kind = 'DETECTED'; Path = $matrixLoader; Text = $matrixG2nText },
        @{ Id = 'G2o.BlockedVariableReassigned'; Kind = 'DETECTED'; Path = $matrixLoader; Text = $matrixG2oText },
        @{ Id = 'G2p.BlockedExtraAndFalseOperand'; Kind = 'DETECTED'; Path = $matrixLoader; Text = $matrixG2pText },
        @{ Id = 'G2q.BlockedWithoutDisallowOperand'; Kind = 'DETECTED'; Path = $matrixLoader; Text = $matrixG2qText },
        @{ Id = 'G2r.DisallowParameterReassigned'; Kind = 'DETECTED'; Path = $matrixLoader; Text = $matrixG2rText },
        @{ Id = 'G2s.DisallowParameterMissing'; Kind = 'DETECTED'; Path = $matrixLoader; Text = $matrixG2sText },
        @{ Id = 'G2t.MultiTargetReassignmentOfExistsVariable'; Kind = 'DETECTED'; Path = $matrixLoader; Text = $matrixG2tText },
        @{ Id = 'G2u.MultiTargetAssignmentOfDisallowParameter'; Kind = 'DETECTED'; Path = $matrixLoader; Text = $matrixG2uText },
        @{ Id = 'G2v.ScopeQualifiedPinnedAssignment'; Kind = 'DETECTED'; Path = $matrixLoader; Text = $matrixG2vText },
        @{ Id = 'G2w.TypeConstrainedExistsAssignment'; Kind = 'DETECTED'; Path = $matrixLoader; Text = $matrixG2wText },
        @{ Id = 'G2x.TypeConstrainedBlockedAssignment'; Kind = 'DETECTED'; Path = $matrixLoader; Text = $matrixG2xText },
        @{ Id = 'G4.MutuallyExclusiveIfElse'; Kind = 'MISSED'; Path = $matrixModule; Text = "function F { param(`$u); if (`$u) { `$cmd = 'Read-BRAVOLegacyPrimaryRawOverrides' } else { `$cmd = 'Get-ChildItem' }; & `$cmd }" },
        @{ Id = 'G5.SanctionedCallRemovedCountZero'; Kind = 'DETECTED'; Path = $matrixLoader; Text = "function Read-BRAVOLegacyPrimaryRawOverrides { param(`$ConfigPath) }`nfunction Import-BravoLegacyPrimaryConfiguration { param(`$ConfigPath) }`nfunction Import-BravoConfiguration { param(`$ConfigRoot) }" },
        @{ Id = 'G5a.ImportCallDeletedCountZero'; Kind = 'DETECTED'; Path = $matrixLoader; Text = $matrixG5aText },
        @{ Id = 'G5b.ReadCallDeletedCountZero'; Kind = 'DETECTED'; Path = $matrixLoader; Text = $matrixG5bText },
        @{ Id = 'G6.NonLiteralReassignmentDoesNotShadow'; Kind = 'FALSE-POSITIVE'; Path = $matrixModule; Text = "function F { `$cmd = 'Read-BRAVOLegacyPrimaryRawOverrides'; `$cmd = Get-SafeCommand; & `$cmd }" },
        @{ Id = 'G7a.ScriptQualifiedAssignmentInFunctionCalledElsewhere'; Kind = 'MISSED'; Path = $matrixModule; Text = "function Set-It { `$script:r = 'Read-BRAVOLegacyPrimaryRawOverrides' }`nfunction Use-It { & `$script:r }" },
        @{ Id = 'G7b.ScriptQualifiedAssignmentAndCallSameFunction'; Kind = 'MISSED'; Path = $matrixModule; Text = "function F { `$script:r = 'Read-BRAVOLegacyPrimaryRawOverrides'; & `$script:r }" },
        # --- Додаткові класи, виявлені під час аналізу (не з переліку #239) ---
        @{ Id = 'X1.StringConcatenation'; Kind = 'MISSED'; Path = $matrixModule; Text = "function F { `$c = 'Read-BRAVOLegacy' + 'PrimaryRawOverrides'; & `$c }" },
        # X2: `& 'iex' '<літерал>'` (квотоване ім'я через оператор виклику) обходить і цей гейт, і
        # ci/Test-BRAVOForbiddenPattern.ps1 (його регекс вимагає пропуск одразу після iex/Invoke-Expression).
        @{ Id = 'X2.QuotedInvokeExpressionWithLiteral'; Kind = 'MISSED'; Path = $matrixModule; Text = "function F { & 'iex' 'Read-BRAVOLegacyPrimaryRawOverrides -ConfigPath X' }" },
        @{ Id = 'X3.GetCommandSubexpression'; Kind = 'MISSED'; Path = $matrixModule; Text = "function F { & (Get-Command 'Read-BRAVOLegacyPrimaryRawOverrides') -ConfigPath X }" },
        @{ Id = 'X4.ModuleQualifiedName'; Kind = 'MISSED'; Path = $matrixModule; Text = "function F { BRAVO.Configuration\Read-BRAVOLegacyPrimaryRawOverrides -ConfigPath X }" },
        @{ Id = 'X5.FileOutsideScanTargets'; Kind = 'MISSED'; Path = 'ci\Rogue.ps1'; Text = 'Read-BRAVOLegacyPrimaryRawOverrides -ConfigPath X' },
        @{ Id = 'X6.UninspectedCommandStringNotExecutableAsWritten'; Kind = 'MISSED'; Path = $matrixModule; Text = "function F { powershell.exe -NoProfile -Command 'Read-BRAVOLegacyPrimaryRawOverrides' }" },
        @{ Id = 'X7.ParameterSuppliedName'; Kind = 'MISSED'; Path = $matrixModule; Text = 'function F { param($c); & $c }' },
        @{ Id = 'X8.HashtableMemberAsCommand'; Kind = 'MISSED'; Path = $matrixModule; Text = "function F { `$h = @{ c = 'Read-BRAVOLegacyPrimaryRawOverrides' }; & `$h.c }" }
    )
    foreach ($matrixRow in $matrixRows) {
        $matrixViolation = Get-BRAVOLegacyReaderMatrixVerdict -RelativePath $matrixRow.Path -Text $matrixRow.Text
        $matrixExpectViolation = ($matrixRow.Kind -eq 'DETECTED' -or $matrixRow.Kind -eq 'FALSE-POSITIVE')
        $matrixLabel = if ($matrixRow.Kind -eq 'MISSED' -or $matrixRow.Kind -eq 'FALSE-POSITIVE') { 'KnownLimit.' + $matrixRow.Kind } else { $matrixRow.Kind }
        Test-BRAVOCondition `
            -Condition ($matrixViolation -eq $matrixExpectViolation) `
            -Name ("ReleaseGate/LegacyReaderMatrix/" + $matrixRow.Id + "." + $matrixLabel) `
            -Failure ("рядок матриці " + $matrixRow.Id + " (" + $matrixRow.Kind + "): очікувано violation=" + $matrixExpectViolation + ", отримано " + $matrixViolation + ". Для KnownLimit-рядків зміну результату (покращення гейта) треба свідомо відобразити тут і в docs\design\BRAVO_LEGACY_READER_GATE_THREAT_MATRIX.md (issue #239)")
    }

    # #239: кожен варіант канонічного завантажувача (C06-C08, G2*, G5*) мусить
    # справді відрізнятися від шаблону і від решти варіантів - інакше рядок
    # перевіряв би не те, що заявлено в Id.
    $matrixVariantRows = @($matrixRows | Where-Object { $_.Path -eq $matrixLoader -and $_.Id -match '^(C0[678]|G2[a-x]?|G5[ab]?)\.' })
    $matrixVariantTexts = @($matrixVariantRows | ForEach-Object { $_.Text })
    $matrixVariantsEqualToCanonical = @($matrixVariantTexts | Where-Object { $_ -ceq $legacyReaderCanonicalLoaderText })
    $matrixVariantsDistinctCount = @($matrixVariantTexts | Sort-Object -Unique).Count
    Test-BRAVOCondition `
        -Condition ($matrixVariantRows.Count -eq 31 -and $matrixVariantsEqualToCanonical.Count -eq 0 -and $matrixVariantsDistinctCount -eq $matrixVariantRows.Count) `
        -Name "ReleaseGate/LegacyReaderMatrix/LoaderVariantsDifferFromCanonicalAndEachOther" `
        -Failure ("варіанти канонічного завантажувача мусять відрізнятися від шаблону й один від одного; рядків=" + $matrixVariantRows.Count + " (очікувано 31), збігаються з шаблоном=" + $matrixVariantsEqualToCanonical.Count + ", унікальних=" + $matrixVariantsDistinctCount)

    # --- ReleaseGate/CutoverGateSharedByReleaseArtifactAndPRWorkflow ---
    # Той самий клас перевірки, що ConfigParity/DecisionLogicIsNotInlineYaml
    # вище: обидва споживачі мусять dot-source'ити ОДНУ канонічну
    # реалізацію, а не тримати незалежні копії регексу/переліку.
    $releaseArtifactBuilderText = [IO.File]::ReadAllText((Join-Path $root 'ci\New-BRAVOReleaseArtifact.ps1'), [Text.Encoding]::UTF8)
    $prGateScriptText = [IO.File]::ReadAllText((Join-Path $root 'ci\Test-BRAVOConfigV2CutoverGatesOnPullRequest.ps1'), [Text.Encoding]::UTF8)
    Test-BRAVOCondition `
        -Condition (
            $releaseArtifactBuilderText.Contains('BRAVOConfigV2CutoverGates.ps1') -and
            $releaseArtifactBuilderText.Contains('Test-BRAVOConfigV2CutoverGates') -and
            $prGateScriptText.Contains('BRAVOConfigV2CutoverGates.ps1') -and
            $prGateScriptText.Contains('Test-BRAVOConfigV2CutoverGates')
        ) `
        -Name "ReleaseGate/CutoverGateSharedByReleaseArtifactAndPRWorkflow" `
        -Failure "ci\New-BRAVOReleaseArtifact.ps1 (release-шлях) і ci\Test-BRAVOConfigV2CutoverGatesOnPullRequest.ps1 (PR-шлях, issue #216 H-1) мусять dot-source'ити ОДНУ спільну ci\BRAVOConfigV2CutoverGates.ps1, а не тримати незалежні копії гейту"

    # --- ReleaseGate/PullRequestWorkflowInvokesCutoverGateUnconditionally ---
    $configParityWorkflowTextForGate = [IO.File]::ReadAllText((Join-Path $root '.github\workflows\config-parity.yml'), [Text.Encoding]::UTF8)
    Test-BRAVOCondition `
        -Condition ($configParityWorkflowTextForGate.Contains('Test-BRAVOConfigV2CutoverGatesOnPullRequest.ps1')) `
        -Name "ReleaseGate/PullRequestWorkflowInvokesCutoverGateUnconditionally" `
        -Failure "config-parity.yml (issue #216, H-1) мусить викликати ci\Test-BRAVOConfigV2CutoverGatesOnPullRequest.ps1 — інакше гейт LEGACY_CONFIG_REMOVED/AUTOEXEC і далі спрацьовує лише при tag/workflow_dispatch, ніколи на pull_request"
}
    } catch { Register-BRAVOSelfTestSectionFault -ErrorRecord $_ } finally { Complete-BRAVOSelfTestSection -Name 'Governance/RequiredChecksListUsesPullRequestNames' } }
if (Enter-BRAVOSelfTestSection -Name 'Governance/ConfigParity') { try {

# =====================================================================
# ReleaseGate/CallerCompleteness* (issue #154, B7): AST-інваріант повноти
# переліку AUTOEXEC-цілей (Test-BRAVOConfigLoaderCallerCompleteness у
# ci\BRAVOConfigV2CutoverGates.ps1). Підстава — підтверджений дефект:
# BRAVO_OPERATIONS_HEARTBEAT.ps1 (PR #225) викликав Import-BravoConfiguration
# без -DisallowLegacyPrimaryAutoDetect і не був у фіксованому переліку, тож
# гейт LEGACY_CONFIG_AUTOEXEC його не бачив. Синтетичні фікстури —
# логіка інваріанта; два останні тести — фактичне дерево репозиторію
# (обидва провалюються на heartbeat до B7).
# =====================================================================
& {
    . (Join-Path $root 'ci\BRAVOConfigV2CutoverGates.ps1')

    function New-BRAVOCallerCompletenessFixtureRoot {
        # Hashtable «відносний шлях -> текст»; каталоги створюються за потреби.
        param([hashtable]$File)
        $fixtureRoot = Join-Path ([IO.Path]::GetTempPath()) ("BRAVO_CALLERCOMPLETENESS_{0}" -f [guid]::NewGuid().ToString('N'))
        [void][IO.Directory]::CreateDirectory($fixtureRoot)
        foreach ($relativePath in @($File.Keys)) {
            $filePath = Join-Path $fixtureRoot $relativePath
            [void][IO.Directory]::CreateDirectory((Split-Path -Path $filePath -Parent))
            [IO.File]::WriteAllText($filePath, [string]$File[$relativePath], (New-Object Text.UTF8Encoding($false)))
        }
        return $fixtureRoot
    }

    $callerCompletenessListedCall = 'Import-BravoConfiguration -ConfigRoot X -DisallowLegacyPrimaryAutoDetect'

    # --- ReleaseGate/CallerCompletenessDetectsUnlistedRootCaller ---
    $callerCompletenessRootFixture = New-BRAVOCallerCompletenessFixtureRoot -File @{
        'entry.ps1' = $callerCompletenessListedCall
        'BRAVO_NEW_OPERATOR_TOOL.ps1' = 'Import-BravoConfiguration -ConfigRoot X'
    }
    try {
        $callerCompletenessRootResult = Test-BRAVOConfigLoaderCallerCompleteness -Root $callerCompletenessRootFixture -ProductionEntryPointRelativePath @('entry.ps1')
        Test-BRAVOCondition `
            -Condition (
                -not $callerCompletenessRootResult.Passed -and
                @($callerCompletenessRootResult.Failures | Where-Object { $_.Contains('CONFIG_LOADER_CALLER_COMPLETENESS') -and $_.Contains('BRAVO_NEW_OPERATOR_TOOL.ps1') }).Count -eq 1
            ) `
            -Name "ReleaseGate/CallerCompletenessDetectsUnlistedRootCaller" `
            -Failure "кореневий скрипт, що викликає Import-BravoConfiguration, але відсутній у переліку AUTOEXEC-цілей (клас дефекту heartbeat, PR #225), мусить провалювати CONFIG_LOADER_CALLER_COMPLETENESS; отримано Failures=$($callerCompletenessRootResult.Failures -join ' | ')"
    } finally {
        Remove-Item -LiteralPath $callerCompletenessRootFixture -Recurse -Force -ErrorAction SilentlyContinue
    }

    # --- ReleaseGate/CallerCompletenessDetectsUnlistedModuleCaller ---
    $callerCompletenessModuleFixture = New-BRAVOCallerCompletenessFixtureRoot -File @{
        'entry.ps1' = $callerCompletenessListedCall
        'modules\BRAVO.NewDomain\BRAVO.NewDomain.Runtime.ps1' = "function Invoke-X {`r`n    import-bravoconfiguration -ConfigRoot X -DisallowLegacyPrimaryAutoDetect`r`n}"
    }
    try {
        $callerCompletenessModuleResult = Test-BRAVOConfigLoaderCallerCompleteness -Root $callerCompletenessModuleFixture -ProductionEntryPointRelativePath @('entry.ps1')
        Test-BRAVOCondition `
            -Condition (
                -not $callerCompletenessModuleResult.Passed -and
                @($callerCompletenessModuleResult.Failures | Where-Object { $_.Contains('modules\BRAVO.NewDomain\BRAVO.NewDomain.Runtime.ps1') }).Count -eq 1
            ) `
            -Name "ReleaseGate/CallerCompletenessDetectsUnlistedModuleCaller" `
            -Failure "новий *.Runtime.ps1 під modules\, що викликає Import-BravoConfiguration (у будь-якому регістрі, усередині функції), мусить провалювати CONFIG_LOADER_CALLER_COMPLETENESS, доки його не внесено в перелік — навіть із прапорцем (гейт AUTOEXEC перевіряє лише перелічені файли); отримано Failures=$($callerCompletenessModuleResult.Failures -join ' | ')"
    } finally {
        Remove-Item -LiteralPath $callerCompletenessModuleFixture -Recurse -Force -ErrorAction SilentlyContinue
    }

    # --- ReleaseGate/CallerCompletenessIgnoresNonCallMentions ---
    # Коментар, рядковий літерал, here-string і визначення функції з тим
    # самим ім'ям — не виклик (реальні форми в дереві:
    # BRAVO_CONFIG_INTEGRATE.ps1 — regex-рядок, BRAVO_CONFIG_LOADER.ps1 —
    # визначення, BRAVO.Configurator.Effective.psm1 — текст дочірнього процесу).
    $callerCompletenessNonCallFixture = New-BRAVOCallerCompletenessFixtureRoot -File @{
        'entry.ps1' = $callerCompletenessListedCall
        'BRAVO_COMMENT_ONLY.ps1' = "# Import-BravoConfiguration -ConfigRoot X`r`n`$pattern = 'Import-BravoConfiguration\s+-ConfigRoot'`r`n`$child = @`"`r`nImport-BravoConfiguration -ConfigRoot X`r`n`"@`r`n"
        'BRAVO_DEFINES_ONLY.ps1' = "function Import-BravoConfiguration { param(`$ConfigRoot) }"
    }
    try {
        $callerCompletenessNonCallResult = Test-BRAVOConfigLoaderCallerCompleteness -Root $callerCompletenessNonCallFixture -ProductionEntryPointRelativePath @('entry.ps1')
        Test-BRAVOCondition `
            -Condition ($callerCompletenessNonCallResult.Passed -and @($callerCompletenessNonCallResult.CallerRelativePath).Count -eq 1) `
            -Name "ReleaseGate/CallerCompletenessIgnoresNonCallMentions" `
            -Failure "коментар/рядковий літерал/here-string/визначення функції Import-BravoConfiguration не є викликом і не сміють провалювати CONFIG_LOADER_CALLER_COMPLETENESS (AST, не текстовий пошук); отримано Callers=$(@($callerCompletenessNonCallResult.CallerRelativePath) -join ', ') Failures=$($callerCompletenessNonCallResult.Failures -join ' | ')"
    } finally {
        Remove-Item -LiteralPath $callerCompletenessNonCallFixture -Recurse -Force -ErrorAction SilentlyContinue
    }

    # --- ReleaseGate/CallerCompletenessAllowsSanctionedHarnessOnly ---
    $callerCompletenessHarnessFixture = New-BRAVOCallerCompletenessFixtureRoot -File @{
        'entry.ps1' = $callerCompletenessListedCall
        'BRAVO_SELF_TEST.ps1' = 'Import-BravoConfiguration -ConfigRoot X'
    }
    try {
        $callerCompletenessHarnessResult = Test-BRAVOConfigLoaderCallerCompleteness -Root $callerCompletenessHarnessFixture -ProductionEntryPointRelativePath @('entry.ps1')
        Test-BRAVOCondition `
            -Condition (
                $callerCompletenessHarnessResult.Passed -and
                @(Get-BRAVOConfigLoaderSanctionedNonProductionCallerRelativePath).Count -eq 1 -and
                @(Get-BRAVOConfigLoaderSanctionedNonProductionCallerRelativePath)[0] -eq 'BRAVO_SELF_TEST.ps1'
            ) `
            -Name "ReleaseGate/CallerCompletenessAllowsSanctionedHarnessOnly" `
            -Failure "єдиний санкціонований НЕ-production викликач — тестовий harness BRAVO_SELF_TEST.ps1; розширення винятку потребує окремого обґрунтування; отримано Passed=$($callerCompletenessHarnessResult.Passed), виняток=$(@(Get-BRAVOConfigLoaderSanctionedNonProductionCallerRelativePath) -join ', ')"
    } finally {
        Remove-Item -LiteralPath $callerCompletenessHarnessFixture -Recurse -Force -ErrorAction SilentlyContinue
    }

    # --- ReleaseGate/CallerCompletenessDetectsFlaglessCallInListedEntrypoint ---
    # Файл у переліку з ПЕРШИМ викликом із прапорцем проходить текстовий
    # гейт LEGACY_CONFIG_AUTOEXEC, навіть якщо далі є другий виклик без
    # прапорця, з явним :$false або через splat без прапорця. Кожен
    # AST-виклик у production-entrypoint мусить прив'язувати прапорець.
    $callerCompletenessFlaglessFixture = New-BRAVOCallerCompletenessFixtureRoot -File @{
        'entry.ps1' = $callerCompletenessListedCall + "`r`nfunction Invoke-Second { Import-BravoConfiguration -ConfigRoot Y }"
        'entry2.ps1' = $callerCompletenessListedCall + "`r`nImport-BravoConfiguration -ConfigRoot Y -DisallowLegacyPrimaryAutoDetect:`$false"
        'entry3.ps1' = "`$loaderArgs = @{ ConfigRoot = 'Y' }`r`nImport-BravoConfiguration @loaderArgs"
    }
    $callerCompletenessFlaggedFixture = New-BRAVOCallerCompletenessFixtureRoot -File @{
        'entry.ps1' = $callerCompletenessListedCall + "`r`nfunction Invoke-Second { Import-BravoConfiguration -ConfigRoot Y -DisallowLegacyPrimaryAutoDetect:`$true }"
        'entry2.ps1' = "`$loaderArgs = @{ ConfigRoot = 'Y' }`r`nImport-BravoConfiguration @loaderArgs -DisallowLegacyPrimaryAutoDetect"
    }
    try {
        $callerCompletenessFlaglessResult = Test-BRAVOConfigLoaderCallerCompleteness -Root $callerCompletenessFlaglessFixture -ProductionEntryPointRelativePath @('entry.ps1', 'entry2.ps1', 'entry3.ps1')
        $callerCompletenessFlaggedResult = Test-BRAVOConfigLoaderCallerCompleteness -Root $callerCompletenessFlaggedFixture -ProductionEntryPointRelativePath @('entry.ps1', 'entry2.ps1')
        $callerCompletenessFlaglessText = [string]::Join(' | ', @($callerCompletenessFlaglessResult.Failures))
        Test-BRAVOCondition `
            -Condition (
                -not $callerCompletenessFlaglessResult.Passed -and
                $callerCompletenessFlaglessText.Contains('entry.ps1:2') -and
                $callerCompletenessFlaglessText.Contains('entry2.ps1:2') -and
                $callerCompletenessFlaglessText.Contains('entry3.ps1:2') -and
                -not $callerCompletenessFlaglessText.Contains('entry.ps1:1') -and
                $callerCompletenessFlaggedResult.Passed
            ) `
            -Name "ReleaseGate/CallerCompletenessDetectsFlaglessCallInListedEntrypoint" `
            -Failure "кожен виклик Import-BravoConfiguration у переліченому production-entrypoint мусить прив'язувати -DisallowLegacyPrimaryAutoDetect (другий виклик без прапорця, :`$false і splat без прапорця — FAIL; :`$true і splat із явним прапорцем — PASS); отримано Flagless.Failures=$callerCompletenessFlaglessText Flagged.Passed=$($callerCompletenessFlaggedResult.Passed) Flagged.Failures=$([string]::Join(' | ', @($callerCompletenessFlaggedResult.Failures)))"
    } finally {
        Remove-Item -LiteralPath $callerCompletenessFlaglessFixture -Recurse -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath $callerCompletenessFlaggedFixture -Recurse -Force -ErrorAction SilentlyContinue
    }

    # --- ReleaseGate/CallerCompletenessFailsClosedOnParseError ---
    $callerCompletenessParseFixture = New-BRAVOCallerCompletenessFixtureRoot -File @{
        'entry.ps1' = $callerCompletenessListedCall
        'BRAVO_BROKEN.ps1' = "if (`$true) {`r`n    Import-BravoConfiguration -ConfigRoot X`r`n"
    }
    try {
        $callerCompletenessParseResult = Test-BRAVOConfigLoaderCallerCompleteness -Root $callerCompletenessParseFixture -ProductionEntryPointRelativePath @('entry.ps1')
        Test-BRAVOCondition `
            -Condition (
                -not $callerCompletenessParseResult.Passed -and
                @($callerCompletenessParseResult.Failures | Where-Object { $_.Contains('BRAVO_BROKEN.ps1') }).Count -eq 1
            ) `
            -Name "ReleaseGate/CallerCompletenessFailsClosedOnParseError" `
            -Failure "файл, який AST-парсер не розібрав, не можна довести безпечним — CONFIG_LOADER_CALLER_COMPLETENESS мусить відмовити явно, а не пропустити його; отримано Failures=$($callerCompletenessParseResult.Failures -join ' | ')"
    } finally {
        Remove-Item -LiteralPath $callerCompletenessParseFixture -Recurse -Force -ErrorAction SilentlyContinue
    }

    # --- ReleaseGate/CutoverGatesEnforceCallerCompleteness ---
    # Спільна функція гейтів (release-artifact + PR-workflow) мусить
    # застосовувати інваріант, а не лише мати його поруч.
    $callerCompletenessCutoverFixture = New-BRAVOCallerCompletenessFixtureRoot -File @{
        'entry.ps1' = $callerCompletenessListedCall
        'BRAVO_NEW_OPERATOR_TOOL.ps1' = 'Import-BravoConfiguration -ConfigRoot X'
    }
    try {
        $callerCompletenessCutoverResult = Test-BRAVOConfigV2CutoverGates -Root $callerCompletenessCutoverFixture -ProductionEntryPointRelativePath @('entry.ps1')
        Test-BRAVOCondition `
            -Condition (
                -not $callerCompletenessCutoverResult.Passed -and
                @($callerCompletenessCutoverResult.Failures | Where-Object { $_.Contains('CONFIG_LOADER_CALLER_COMPLETENESS') -and $_.Contains('BRAVO_NEW_OPERATOR_TOOL.ps1') }).Count -eq 1
            ) `
            -Name "ReleaseGate/CutoverGatesEnforceCallerCompleteness" `
            -Failure "Test-BRAVOConfigV2CutoverGates (спільна для ci\New-BRAVOReleaseArtifact.ps1 і PR-workflow) мусить провалюватись на неперелічених викликачах Import-BravoConfiguration; отримано Failures=$($callerCompletenessCutoverResult.Failures -join ' | ')"
    } finally {
        Remove-Item -LiteralPath $callerCompletenessCutoverFixture -Recurse -Force -ErrorAction SilentlyContinue
    }

    # --- ReleaseGate/CallerCompletenessHoldsOnRepositoryTree ---
    # Фактичне дерево: кожен кореневий *.ps1 і кожен файл modules\, що
    # викликає Import-BravoConfiguration, перелічений. До B7 провалювався
    # на BRAVO_OPERATIONS_HEARTBEAT.ps1.
    $callerCompletenessRepositoryResult = Test-BRAVOConfigLoaderCallerCompleteness -Root $root
    Test-BRAVOCondition `
        -Condition (
            $callerCompletenessRepositoryResult.Passed -and
            @($callerCompletenessRepositoryResult.CallerRelativePath | Where-Object { $_ -eq 'BRAVO_OPERATIONS_HEARTBEAT.ps1' }).Count -eq 1
        ) `
        -Name "ReleaseGate/CallerCompletenessHoldsOnRepositoryTree" `
        -Failure "кожен фактичний викликач Import-BravoConfiguration серед кореневих *.ps1 і modules\ мусить бути в Get-BRAVOProductionEntryPointRelativePath (або в санкціонованому винятку); отримано Callers=$(@($callerCompletenessRepositoryResult.CallerRelativePath) -join ', ') Failures=$($callerCompletenessRepositoryResult.Failures -join ' | ')"

    # --- ReleaseGate/AutoExecGuardHoldsForEveryRepositoryTarget ---
    # Гейт LEGACY_CONFIG_AUTOEXEC на ФАКТИЧНОМУ вмісті кожної цілі переліку.
    # Копії цілей — у тимчасове дзеркало, а не -Root $root: на встановленому
    # сервері поруч із комплектом законно може лежати застарілий BRAVO.config
    # (Update-BRAVOServer.ps1 його не видаляє), і гейт LEGACY_CONFIG_REMOVED
    # хибно провалив би self-test там, де він не про це. До B7 провалювався
    # на BRAVO_OPERATIONS_HEARTBEAT.ps1 (виклик без прапорця).
    $autoExecMirrorRoot = Join-Path ([IO.Path]::GetTempPath()) ("BRAVO_AUTOEXEC_MIRROR_{0}" -f [guid]::NewGuid().ToString('N'))
    try {
        $autoExecMirrorFiles = @{}
        foreach ($autoExecTargetRelativePath in @(Get-BRAVOProductionEntryPointRelativePath)) {
            $autoExecTargetSourcePath = Join-Path $root $autoExecTargetRelativePath
            if (Test-Path -LiteralPath $autoExecTargetSourcePath -PathType Leaf) {
                $autoExecMirrorFiles[$autoExecTargetRelativePath] = [IO.File]::ReadAllText($autoExecTargetSourcePath, [Text.Encoding]::UTF8)
            }
        }
        [void][IO.Directory]::CreateDirectory($autoExecMirrorRoot)
        foreach ($autoExecMirrorRelativePath in @($autoExecMirrorFiles.Keys)) {
            $autoExecMirrorPath = Join-Path $autoExecMirrorRoot $autoExecMirrorRelativePath
            [void][IO.Directory]::CreateDirectory((Split-Path -Path $autoExecMirrorPath -Parent))
            [IO.File]::WriteAllText($autoExecMirrorPath, [string]$autoExecMirrorFiles[$autoExecMirrorRelativePath], (New-Object Text.UTF8Encoding($false)))
        }
        $autoExecMirrorResult = Test-BRAVOConfigV2CutoverGates -Root $autoExecMirrorRoot
        Test-BRAVOCondition `
            -Condition (
                $autoExecMirrorResult.Passed -and
                $autoExecMirrorFiles.Count -eq @(Get-BRAVOProductionEntryPointRelativePath).Count
            ) `
            -Name "ReleaseGate/AutoExecGuardHoldsForEveryRepositoryTarget" `
            -Failure "кожна ціль Get-BRAVOProductionEntryPointRelativePath мусить існувати в дереві й передавати ефективний -DisallowLegacyPrimaryAutoDetect; знайдено $($autoExecMirrorFiles.Count) з $(@(Get-BRAVOProductionEntryPointRelativePath).Count) цілей, Failures=$($autoExecMirrorResult.Failures -join ' | ')"
    } finally {
        Remove-Item -LiteralPath $autoExecMirrorRoot -Recurse -Force -ErrorAction SilentlyContinue
    }

    # =====================================================================
    # ReleaseGate/GeneratedLoaderCallText* (issue #320): цільовий guard для
    # ТЕКСТУ дочірніх скриптів. Configurator.Effective генерував і виконував
    # "Import-BravoConfiguration -ConfigRoot ... -PassThru" без прапорця;
    # CommandAst-орієнтовані гейти AUTOEXEC/CALLER_COMPLETENESS рядковий
    # літерал не бачать. Межі guard-а (літеральний текст у одному рядковому
    # літералі; склеєні/зчитані з файлу/поза обсягом - не бачить) описані в
    # Test-BRAVOGeneratedLoaderCallText; поведінкову гарантію дає
    # Configurator/LegacyConfig/* (реальний дочірній процес).
    # =====================================================================
    $generatedTextFlagged = "function New-Child {`r`n    `$lines = @(`r`n        '    `$null = Import-BravoConfiguration -ConfigRoot X -DisallowLegacyPrimaryAutoDetect -PassThru'`r`n    )`r`n}`r`n"

    # --- ReleaseGate/GeneratedLoaderCallTextFlagsFlaglessChildScript ---
    $generatedTextFlaglessFixture = New-BRAVOCallerCompletenessFixtureRoot -File @{
        'modules\BRAVO.Fake\BRAVO.Fake.psm1' = "function New-Child {`r`n    `$lines = @(`r`n        '    `$null = Import-BravoConfiguration -ConfigRoot X -PassThru'`r`n    )`r`n}`r`n"
    }
    try {
        $generatedTextFlaglessResult = Test-BRAVOGeneratedLoaderCallText -Root $generatedTextFlaglessFixture
        Test-BRAVOCondition `
            -Condition (
                -not $generatedTextFlaglessResult.Passed -and
                @($generatedTextFlaglessResult.FlaglessText | Where-Object { $_.StartsWith('modules\BRAVO.Fake\BRAVO.Fake.psm1:') }).Count -eq 1
            ) `
            -Name "ReleaseGate/GeneratedLoaderCallTextFlagsFlaglessChildScript" `
            -Failure "рядковий літерал з Import-BravoConfiguration -ConfigRoot ... -PassThru без -DisallowLegacyPrimaryAutoDetect (форма дочірнього скрипта Configurator.Effective до #320) мусить провалювати GENERATED_LOADER_CALL_TEXT; отримано Passed=$($generatedTextFlaglessResult.Passed) Flagless=$($generatedTextFlaglessResult.FlaglessText -join ', ')"
    } finally {
        Remove-Item -LiteralPath $generatedTextFlaglessFixture -Recurse -Force -ErrorAction SilentlyContinue
    }

    # --- ReleaseGate/GeneratedLoaderCallTextAcceptsFlaggedAndRejectsFalseBinding ---
    $generatedTextFlaggedFixture = New-BRAVOCallerCompletenessFixtureRoot -File @{
        'modules\BRAVO.Fake\BRAVO.Fake.psm1' = $generatedTextFlagged
        'BRAVO_HERE.ps1' = "`$child = @'`r`nImport-BravoConfiguration ```r`n    -ConfigRoot X ```r`n    -DisallowLegacyPrimaryAutoDetect`r`n'@`r`n"
    }
    $generatedTextFalseFixture = New-BRAVOCallerCompletenessFixtureRoot -File @{
        'modules\BRAVO.Fake\BRAVO.Fake.psm1' = "function New-Child {`r`n    '`$null = Import-BravoConfiguration -ConfigRoot X -DisallowLegacyPrimaryAutoDetect:`$false -PassThru'`r`n}`r`n"
        'BRAVO_HERE2.ps1' = "`$child = @'`r`nImport-BravoConfiguration -ConfigRoot X`r`n# -DisallowLegacyPrimaryAutoDetect у ІНШОМУ рядку не рахується`r`n'@`r`n"
    }
    try {
        $generatedTextFlaggedResult = Test-BRAVOGeneratedLoaderCallText -Root $generatedTextFlaggedFixture
        $generatedTextFalseResult = Test-BRAVOGeneratedLoaderCallText -Root $generatedTextFalseFixture
        Test-BRAVOCondition `
            -Condition (
                $generatedTextFlaggedResult.Passed -and
                -not $generatedTextFalseResult.Passed -and
                @($generatedTextFalseResult.FlaglessText).Count -eq 2
            ) `
            -Name "ReleaseGate/GeneratedLoaderCallTextAcceptsFlaggedAndRejectsFalseBinding" `
            -Failure "літерал із прапорцем (у т.ч. here-string із backtick-продовженням) мусить проходити; :`$false і прапорець в іншому логічному рядку - ні; Flagged.Passed=$($generatedTextFlaggedResult.Passed) FalseFlagless=$($generatedTextFalseResult.FlaglessText -join ', ')"
    } finally {
        Remove-Item -LiteralPath $generatedTextFlaggedFixture -Recurse -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath $generatedTextFalseFixture -Recurse -Force -ErrorAction SilentlyContinue
    }

    # --- ReleaseGate/GeneratedLoaderCallTextIgnoresCommentsAndSanctioned ---
    $generatedTextSanctionedFixture = New-BRAVOCallerCompletenessFixtureRoot -File @{
        'modules\BRAVO.Fake\BRAVO.Fake.psm1' = "# '`$null = Import-BravoConfiguration -ConfigRoot X -PassThru'`r`nfunction Get-X { 1 }`r`n"
        'BRAVO_SELF_TEST.ps1' = "`$child = 'Import-BravoConfiguration -ConfigRoot X'`r`n"
    }
    try {
        $generatedTextSanctionedResult = Test-BRAVOGeneratedLoaderCallText -Root $generatedTextSanctionedFixture
        Test-BRAVOCondition `
            -Condition ($generatedTextSanctionedResult.Passed) `
            -Name "ReleaseGate/GeneratedLoaderCallTextIgnoresCommentsAndSanctioned" `
            -Failure "коментар не є рядковим літералом, а BRAVO_SELF_TEST.ps1 - санкціонований harness; обидва не сміють провалювати GENERATED_LOADER_CALL_TEXT; Flagless=$($generatedTextSanctionedResult.FlaglessText -join ', ')"
    } finally {
        Remove-Item -LiteralPath $generatedTextSanctionedFixture -Recurse -Force -ErrorAction SilentlyContinue
    }

    # --- ReleaseGate/GeneratedLoaderCallTextHoldsOnRepositoryTree ---
    # Фактичне дерево (кореневі *.ps1 і modules\): жоден generated-текст
    # поза санкціонованим переліком не викликає loader без прапорця.
    # До #320 провалювався на BRAVO.Configurator.Effective.psm1.
    $generatedTextRepositoryResult = Test-BRAVOGeneratedLoaderCallText -Root $root
    Test-BRAVOCondition `
        -Condition ($generatedTextRepositoryResult.Passed) `
        -Name "ReleaseGate/GeneratedLoaderCallTextHoldsOnRepositoryTree" `
        -Failure "дочірні скрипти, згенеровані кодом комплекту, мусять передавати -DisallowLegacyPrimaryAutoDetect; Failures=$($generatedTextRepositoryResult.Failures -join ' | ')"

    # --- ReleaseGate/CutoverGatesEnforceGeneratedLoaderCallText ---
    $generatedTextCutoverFixture = New-BRAVOCallerCompletenessFixtureRoot -File @{
        'entry.ps1' = $callerCompletenessListedCall
        'modules\BRAVO.Fake\BRAVO.Fake.psm1' = "function New-Child {`r`n    '`$null = Import-BravoConfiguration -ConfigRoot X -PassThru'`r`n}`r`n"
    }
    try {
        $generatedTextCutoverResult = Test-BRAVOConfigV2CutoverGates -Root $generatedTextCutoverFixture -ProductionEntryPointRelativePath @('entry.ps1')
        Test-BRAVOCondition `
            -Condition (
                -not $generatedTextCutoverResult.Passed -and
                @($generatedTextCutoverResult.Failures | Where-Object { $_.Contains('GENERATED_LOADER_CALL_TEXT') }).Count -eq 1
            ) `
            -Name "ReleaseGate/CutoverGatesEnforceGeneratedLoaderCallText" `
            -Failure "Test-BRAVOConfigV2CutoverGates (release-artifact + PR-workflow) мусить застосовувати GENERATED_LOADER_CALL_TEXT; Failures=$($generatedTextCutoverResult.Failures -join ' | ')"
    } finally {
        Remove-Item -LiteralPath $generatedTextCutoverFixture -Recurse -Force -ErrorAction SilentlyContinue
    }
}

# =====================================================================
# Health — Config V2 контракт (issue #216, §9 п.9): Health був єдиним
# доменом без ЖОДНОГО прямого доказу дотримання Config V2 (лише
# опосередковано — через свою присутність у канонічному списку 14
# production entrypoint'ів гейту AUTOEXEC, ReleaseGate/* вище). Повний
# Invoke-BRAVOHealth тут НЕ запускається — той самий принцип, що вже
# документований на початку BRAVO_SELF_TEST.Archive.ps1 ("Main() ... не
# запускається тут повністю"): реальні health-перевірки дисків/сервісів
# нереалістично й небезпечно відтворювати в self-test. Натомість —
# структурна перевірка того самого класу, що вже існує для інших
# доменів у цьому файлі: Health.Runtime.ps1 отримує ефективну
# конфігурацію ВИКЛЮЧНО через канонічний Import-BravoConfiguration і
# ніде незалежно не парсить BRAVO.config сам (що відкрило б другий,
# непокритий Proof B шлях просочування legacy-значень).
& {
    $healthRuntimeTextForConfigV2 = [IO.File]::ReadAllText(
        (Join-Path $root 'modules\BRAVO.Health\BRAVO.Health.Runtime.ps1'), [Text.Encoding]::UTF8)

    # --- ConfigParity/HealthRuntimeUsesCanonicalLoaderOnly ---
    Test-BRAVOCondition `
        -Condition (
            $healthRuntimeTextForConfigV2.Contains('Import-BravoConfiguration') -and
            $healthRuntimeTextForConfigV2.Contains('-DisallowLegacyPrimaryAutoDetect')
        ) `
        -Name "ConfigParity/HealthRuntimeUsesCanonicalLoaderOnly" `
        -Failure "BRAVO.Health.Runtime.ps1 мусить завантажувати конфігурацію через Import-BravoConfiguration -DisallowLegacyPrimaryAutoDetect (той самий гейт, що ReleaseGate/CutoverGateSharedByReleaseArtifactAndPRWorkflow вище перевіряє текстово через AUTOEXEC-регекс)"

    # --- ConfigParity/HealthRuntimeNoIndependentLegacyConfigParsing ---
    $healthIndependentConfigParsingPattern = [regex]::Matches(
        $healthRuntimeTextForConfigV2,
        '(?i)Get-Content[^\n]*BRAVO\.config|ConvertFrom-StringData[^\n]*BRAVO\.config'
    )
    Test-BRAVOCondition `
        -Condition ($healthIndependentConfigParsingPattern.Count -eq 0) `
        -Name "ConfigParity/HealthRuntimeNoIndependentLegacyConfigParsing" `
        -Failure "BRAVO.Health.Runtime.ps1 не повинен незалежно парсити BRAVO.config поза канонічним Import-BravoConfiguration — знайдено $($healthIndependentConfigParsingPattern.Count) підозрілих збігів; такий другий шлях не покривався би Proof B (ConfigLoader.ps1)"
}

# =====================================================================
# Володіння site-конфігурацією при розкатці (#154, B6)
# =====================================================================
# Site-файл — стан ОПЕРАТОРА, комплект — стан вендора. Ці перевірки
# статичні (реальні deploy-скрипти вимагають Windows-сервера, robocopy,
# служб і Планувальника), але вони ловлять саме той клас регресії, який
# коштує оператору втрати налаштувань: поява /MIR, зникнення /XF,
# автоматичне створення активного override з прикладу.
$deployUpdateText = [IO.File]::ReadAllText((Join-Path $root 'deploy\Update-BRAVOServer.ps1'), [Text.Encoding]::UTF8)
$deployInstallText = [IO.File]::ReadAllText((Join-Path $root 'deploy\Install-BRAVOServer.ps1'), [Text.Encoding]::UTF8)
$deployReadmeText = [IO.File]::ReadAllText((Join-Path $root 'deploy\README.md'), [Text.Encoding]::UTF8)

# --- Update/PreservesExistingLocalConfig ---
# Виключення з копіювання — єдине, що стоїть між оновленням і site-файлом.
Test-BRAVOCondition `
    -Condition (
        $deployUpdateText.Contains("'BRAVO.local.config'") -and
        $deployUpdateText.Contains('$excludeFiles') -and
        $deployUpdateText.Contains("'/XF'")
    ) `
    -Name "Update/PreservesExistingLocalConfig" `
    -Failure "deploy\Update-BRAVOServer.ps1 мусить виключати BRAVO.local.config з копіювання через /XF — інакше оновлення затирає site-налаштування сервера"

# --- Update/DoesNotDeleteLocalConfig ---
# /MIR і /PURGE роблять robocopy знищувальним: усе, чого немає в джерелі,
# зникає з призначення. Site-файлу в артефакті немає за визначенням, тому
# поява будь-якого з цих ключів = мовчазне видалення налаштувань.
# Порівнюється ВИКОНУВАНИЙ код, не коментарі: обидва скрипти навмисно
# пояснюють у коментарях, ЧОМУ /MIR і /PURGE тут заборонені, і наївний
# пошук по всьому тексту спрацював би саме на цих поясненнях.
$deployDestructiveSwitches = @('/MIR', '/PURGE')
$deployExecutableDeployLines = @(
    @($deployUpdateText -split "`r?`n") + @($deployInstallText -split "`r?`n") |
        Where-Object { -not ($_.TrimStart().StartsWith('#')) }
)
$deployDestructiveFound = @($deployDestructiveSwitches | Where-Object {
    $switchName = $_
    @($deployExecutableDeployLines | Where-Object { $_.Contains($switchName) }).Count -gt 0
})
Test-BRAVOCondition `
    -Condition ($deployDestructiveFound.Count -eq 0) `
    -Name "Update/DoesNotDeleteLocalConfig" `
    -Failure "скрипти розкатки не мають права використовувати знищувальні ключі robocopy; знайдено: $($deployDestructiveFound -join ', ')"

# --- Update/DoesNotReplaceLocalConfigWithExample ---
# Оновлення не має жодної причини торкатись прикладу як джерела для
# активного файлу: відсутній site-файл — легальний стан, а не дефект.
Test-BRAVOCondition `
    -Condition (-not ($deployUpdateText -match 'Copy-Item[^\r\n]*BRAVO\.local\.config\.example')) `
    -Name "Update/DoesNotReplaceLocalConfigWithExample" `
    -Failure "deploy\Update-BRAVOServer.ps1 не повинен створювати активний BRAVO.local.config із прикладу — мовчазний override є зміною конфігурації, якої оператор не просив"

# --- Install/DoesNotTreatExampleAsActiveConfig ---
# Інсталяція створює site-файл ЛИШЕ на явний -SeedLocalConfig (з #282,
# хвиля 2, — профілем напрямків, а не копією прикладу) і ніколи не
# перезаписує наявний файл.
Test-BRAVOCondition `
    -Condition (
        $deployInstallText.Contains('$SeedLocalConfig') -and
        $deployInstallText.Contains('BRAVO.local.config уже існує') -and
        ($deployInstallText -match '(?s)Test-Path -LiteralPath \$localConfig[^\r\n]*\r?\n[^}]*?\} elseif \(\$SeedLocalConfig\)')
    ) `
    -Name "Install/DoesNotTreatExampleAsActiveConfig" `
    -Failure "deploy\Install-BRAVOServer.ps1 мусить створювати BRAVO.local.config з прикладу ЛИШЕ за -SeedLocalConfig і не чіпати наявний файл"

# --- Install/UnknownFreeSpaceIsNotZero, Install/InsufficientFreeSpaceStillRefused ---
# Невідоме вільне місце — попередження, а не 0 байтів і відмова. Виконуються
# справжні оператори кроку 2 інсталятора; підмінено лише джерело даних про том.
& {
    $freeSpaceAst = [System.Management.Automation.Language.Parser]::ParseInput($deployInstallText, [ref]$null, [ref]$null)
    $freeSpaceMainTry = @($freeSpaceAst.EndBlock.Statements | Where-Object {
        $_ -is [System.Management.Automation.Language.TryStatementAst] -and $_.Body.Extent.Text.Contains("Write-Step '2.")
    })
    $freeSpaceStatements = @()
    if ($freeSpaceMainTry.Count -eq 1) {
        $freeSpaceInside = $false
        foreach ($freeSpaceStatement in @($freeSpaceMainTry[0].Body.Statements)) {
            $freeSpaceStatementText = $freeSpaceStatement.Extent.Text
            if ($freeSpaceStatementText -match "^Write-Step\s+'2\.") { $freeSpaceInside = $true; continue }
            if ($freeSpaceStatementText -match "^Write-Step\s+'3\.") { break }
            if ($freeSpaceInside) { $freeSpaceStatements += $freeSpaceStatementText }
        }
    }
    $freeSpaceBody = ($freeSpaceStatements -join "`r`n")
    $freeSpaceStaged = Join-Path ([IO.Path]::GetTempPath()) ('BRAVO_SELFTEST_FREESPACE_' + [guid]::NewGuid().ToString('N'))
    $freeSpaceOutcome = @{}
    try {
        [void](New-Item -ItemType Directory -Path $freeSpaceStaged -Force)
        [IO.File]::WriteAllBytes((Join-Path $freeSpaceStaged 'kit.bin'), (New-Object byte[] 1024))
        foreach ($freeSpaceScenario in @('Unknown', 'Zero', 'Enough')) {
            $freeSpaceOutcome[$freeSpaceScenario] = & (New-Module -ScriptBlock {}) {
                param([string]$Body, [string]$StagedPath, [string]$Scenario)
                $script:freeSpaceWarnings = 0
                function Write-Note { param([string]$T) $null = $T }
                function Write-Ok { param([string]$T) $null = $T }
                function Write-Warn2 { param([string]$T) $null = $T; $script:freeSpaceWarnings++ }
                function New-Object {
                    param([Parameter(Position = 0)][string]$TypeName, [Parameter(Position = 1)][object[]]$ArgumentList)
                    $null = $ArgumentList
                    if ($TypeName -ne 'System.IO.DriveInfo') { throw "неочікуваний тип $TypeName" }
                    if ($Scenario -eq 'Unknown') { throw 'дані про том недоступні' }
                    return [pscustomobject]@{ AvailableFreeSpace = $(if ($Scenario -eq 'Zero') { [long]0 } else { [long]1GB }) }
                }
                $staged = $StagedPath
                $RuntimeRoot = 'C:\BRAVO'
                $null = $staged; $null = $RuntimeRoot
                try {
                    . ([scriptblock]::Create($Body))
                    "OK;warnings=$($script:freeSpaceWarnings)"
                } catch {
                    "THROW;warnings=$($script:freeSpaceWarnings);$($_.Exception.Message)"
                }
            } $freeSpaceBody $freeSpaceStaged $freeSpaceScenario
        }
    } finally {
        Remove-Item -LiteralPath $freeSpaceStaged -Recurse -Force -ErrorAction SilentlyContinue
    }
    Test-BRAVOCondition `
        -Condition (
            $freeSpaceStatements.Count -gt 0 -and
            [string]$freeSpaceOutcome['Unknown'] -eq 'OK;warnings=1' -and
            [string]$freeSpaceOutcome['Enough'] -eq 'OK;warnings=0'
        ) `
        -Name 'Install/UnknownFreeSpaceIsNotZero' `
        -Failure "невідоме вільне місце має давати попередження, а не відмову; Unknown='$($freeSpaceOutcome['Unknown'])' Enough='$($freeSpaceOutcome['Enough'])'"
    Test-BRAVOCondition `
        -Condition ([string]$freeSpaceOutcome['Zero'] -like 'THROW;warnings=0;Недостатньо місця*') `
        -Name 'Install/InsufficientFreeSpaceStillRefused' `
        -Failure "справжня нестача місця має зупиняти інсталяцію; отримано: '$($freeSpaceOutcome['Zero'])'"
}

# --- Update/NewRuntimeKeepsOperatorOwnedConfigAccordingToMigrationContract ---
# Автоматичного перенесення runtime-каталогу не існує — і саме тому
# site-файл не може зникнути під час "переїзду". Контракт мусить бути
# записаний в обох місцях: у самому скрипті й у документації розкатки.
Test-BRAVOCondition `
    -Condition (
        $deployUpdateText.Contains('не перейменовує каталог runtime') -and
        $deployReadmeText.Contains('перенесення runtime-каталогу — ручна операція')
    ) `
    -Name "Update/NewRuntimeKeepsOperatorOwnedConfigAccordingToMigrationContract" `
    -Failure "контракт «оновлення розгортає на місці, перенесення каталогу — ручна операція оператора» мусить бути зафіксований і в deploy\Update-BRAVOServer.ps1, і в deploy\README.md"

# --- Deploy/LocalConfigNeverShipsInArtifact ---
# Site-файл одного сервера не може приїхати на інший: він git-ignored, а
# артефакт збирається виключно git archive.
$deployGitignoreText = [IO.File]::ReadAllText((Join-Path $root '.gitignore'), [Text.Encoding]::UTF8)
$deployArtifactText = [IO.File]::ReadAllText((Join-Path $root 'ci\New-BRAVOReleaseArtifact.ps1'), [Text.Encoding]::UTF8)
Test-BRAVOCondition `
    -Condition (
        ($deployGitignoreText -match '(?m)^BRAVO\.local\.config\s*$') -and
        $deployArtifactText.Contains('archive --format=zip')
    ) `
    -Name "Deploy/LocalConfigNeverShipsInArtifact" `
    -Failure "BRAVO.local.config мусить лишатись git-ignored, а артефакт — збиратись через git archive, інакше site-файл одного сервера потрапить у комплект для інших"

# --- Deploy/OwnershipDocumentedForOperator ---
Test-BRAVOCondition `
    -Condition (
        $deployReadmeText.Contains('Володіння: що належить оператору') -and
        $deployReadmeText.Contains('оновлення ніколи не створює site-файл із прикладу')
    ) `
    -Name "Deploy/OwnershipDocumentedForOperator" `
    -Failure "deploy\README.md мусить описувати межу володіння site-конфігурацією — інакше контракт існує лише в коді"
} catch { Register-BRAVOSelfTestSectionFault -ErrorRecord $_ } finally { Complete-BRAVOSelfTestSection -Name 'Governance/ConfigParity' } }

}
} catch { Register-BRAVOSelfTestSectionFault -ErrorRecord $_ } finally { Complete-BRAVOSelfTestSection -Name 'Governance/RequiredChecksListCoversCiWorkflowJobs' } }
if (Enter-BRAVOSelfTestSection -Name 'Governance/Deploy') { try {

# --- #152: гейт релізу в скриптах розкатки ---------------------------------
# Дефект, який закриває цей блок: prerelease-комплект розгортався в установі
# без жодного свідомого рішення оператора (Install лише попереджав, Update не
# перевіряв канал узагалі). Саме так сервер парку тривало
# працював у production на
# 5.2.0-rc.2 — версії, тега якої в репозиторії не існує.
#
# Блок виконується у власній області (& { ... }) за конвенцією #163.

& {
    $deployRoot = Join-Path $root 'deploy'
    $releaseGatePath = Join-Path $deployRoot 'BRAVO.Deploy.ReleaseGate.ps1'
    $installText = [IO.File]::ReadAllText((Join-Path $deployRoot 'Install-BRAVOServer.ps1'), [Text.Encoding]::UTF8)
    $updateText = [IO.File]::ReadAllText((Join-Path $deployRoot 'Update-BRAVOServer.ps1'), [Text.Encoding]::UTF8)

    # --- Структурні guard-и: одна реалізація політики, а не дві ------------

    Test-BRAVOCondition `
        -Condition (Test-Path -LiteralPath $releaseGatePath -PathType Leaf) `
        -Name "Deploy/ReleaseGatePolicyFileExists" `
        -Failure "deploy\BRAVO.Deploy.ReleaseGate.ps1 — канонічний власник політики гейта релізу; без нього обидва скрипти розкатки завели б власні копії"

    Test-BRAVOCondition `
        -Condition (
            $installText.Contains("Join-Path `$PSScriptRoot 'BRAVO.Deploy.ReleaseGate.ps1'") -and
            $updateText.Contains("Join-Path `$PSScriptRoot 'BRAVO.Deploy.ReleaseGate.ps1'")
        ) `
        -Name "Deploy/BothDeployScriptsUseSingleReleaseGate" `
        -Failure "обидва скрипти розкатки мусять брати політику гейта з BRAVO.Deploy.ReleaseGate.ps1 — інакше рішення 'що можна розгортати' існує у двох копіях, які розійдуться"

    # Копія рядка політики в самому скрипті розкатки означала б другу
    # реалізацію: назва каналу мусить жити рівно в одному файлі.
    Test-BRAVOCondition `
        -Condition (
            -not $installText.Contains("-ne 'stable'") -and
            -not $updateText.Contains("-ne 'stable'") -and
            -not $installText.Contains("-eq 'stable'") -and
            -not $updateText.Contains("-eq 'stable'")
        ) `
        -Name "Deploy/NoSecondChannelPolicyCopyInDeployScripts" `
        -Failure "скрипти розкатки не повинні самі порівнювати releaseChannel зі 'stable' — це робота BRAVO.Deploy.ReleaseGate.ps1"

    # Найпідступніша регресія: елевований перезапуск губить рішення оператора,
    # гейт спрацьовує вже під UAC, і причина виглядає як дефект комплекту.
    Test-BRAVOCondition `
        -Condition (
            $installText.Contains("if (`$AllowPrereleaseChannel) { [void]`$argumentParts.Add('-AllowPrereleaseChannel') }") -and
            $updateText.Contains("if (`$AllowPrereleaseChannel) { [void]`$argumentParts.Add('-AllowPrereleaseChannel') }")
        ) `
        -Name "Deploy/ElevationForwardsPrereleaseOverride" `
        -Failure "UAC-перезапуск мусить передавати -AllowPrereleaseChannel далі — інакше явне рішення оператора зникає при підйомі прав"

    # release-manifest.json — незалежне джерело провенансу. Доти розкатка
    # звіряла VERSION.json архіву сам із собою.
    Test-BRAVOCondition `
        -Condition (
            $installText.Contains("'release-manifest.json'") -and
            $updateText.Contains("'release-manifest.json'")
        ) `
        -Name "Deploy/BothDeployScriptsConsultReleaseManifest" `
        -Failure "обидва скрипти розкатки мусять звірятися з release-manifest.json — VERSION.json усередині архіву підтверджує лише сам себе"

    # --- Поведінкові перевірки самої політики ------------------------------
    # Файл — чисті функції без побічних ефектів, тому dot-source у ЦЮ область
    # безпечний і не лишає нічого після себе.
    . $releaseGatePath

    $stableVersion = [pscustomobject]@{
        packageVersion = '5.2.4'
        releaseChannel = 'stable'
        buildId        = '91db94c'
        sourceCommit   = '91db94c00000000000000000000000000000abcd'
    }
    $prereleaseVersion = [pscustomobject]@{
        packageVersion = '5.2.0-rc.2'
        releaseChannel = 'prerelease'
        buildId        = 'f7f6628'
        sourceCommit   = 'f7f66280000000000000000000000000000012ab'
    }

    $stableDecision = Get-BRAVODeployReleaseChannelDecision -VersionMetadata $stableVersion
    Test-BRAVOCondition `
        -Condition ($stableDecision.Allowed -and -not $stableDecision.OverrideUsed -and $stableDecision.Severity -eq 'Ok') `
        -Name "Deploy/ReleaseGateStableChannelIsAllowed" `
        -Failure "stable-канал мусить проходити гейт без override і без попередження"

    $refused = Get-BRAVODeployReleaseChannelDecision -VersionMetadata $prereleaseVersion
    Test-BRAVOCondition `
        -Condition (
            -not $refused.Allowed -and $refused.Severity -eq 'Error' -and
            $refused.Message.Contains('prerelease') -and
            $refused.Message.Contains('-AllowPrereleaseChannel')
        ) `
        -Name "Deploy/ReleaseGatePrereleaseIsRefusedByDefault" `
        -Failure "prerelease без явного рішення оператора мусить зупиняти розкатку, і повідомлення мусить називати канал і спосіб свідомо продовжити"

    $overridden = Get-BRAVODeployReleaseChannelDecision -VersionMetadata $prereleaseVersion -AllowPrereleaseChannel
    Test-BRAVOCondition `
        -Condition (
            $overridden.Allowed -and $overridden.OverrideUsed -and $overridden.Severity -eq 'Warning' -and
            $overridden.Message.Contains('журналі розкатки')
        ) `
        -Name "Deploy/ReleaseGatePrereleaseNeedsExplicitOverride" `
        -Failure "з -AllowPrereleaseChannel розкатка триває, але рішення мусить бути гучним і вимагати запису в журнал розкатки"

    # Відсутній канал — не доказ стабільності. Найтиповіше джерело: комплект,
    # зібраний не релізним конвеєром.
    $noChannel = Get-BRAVODeployReleaseChannelDecision -VersionMetadata ([pscustomobject]@{ packageVersion = '9.9.9' })
    Test-BRAVOCondition `
        -Condition (-not $noChannel.Allowed -and $noChannel.Message.Contains('(не вказано)')) `
        -Name "Deploy/ReleaseGateMissingChannelFailsClosed" `
        -Failure "VERSION.json без releaseChannel мусить зупиняти розкатку fail-closed, а не трактуватись як stable"

    # --- Перенесення BRAVO.config (5.2.x -> 5.3) ---------------------------

    # Стовпці: файл є; комплект його постачає; встановлений комплект ігнорує;
    # завдання його передають; очікувано.
    $legacyCheckMatrix = @(
        @($true, $false, $false, $true, $true), @($true, $false, $false, $false, $true),
        @($true, $false, $true, $true, $true), @($true, $false, $true, $false, $false),
        @($false, $false, $false, $true, $false), @($true, $true, $false, $true, $false)
    )
    $legacyCheckWrong = @($legacyCheckMatrix | Where-Object {
        (Test-BRAVODeployLegacyConfigCheckRequired -LegacyConfigPresent $_[0] -ArtifactShipsLegacyConfig $_[1] `
            -InstalledKitIgnoresLegacyConfig $_[2] -TasksUseLegacyConfig $_[3]) -ne $_[4]
    } | ForEach-Object { $_ -join ',' })
    Test-BRAVOCondition `
        -Condition ($legacyCheckWrong.Count -eq 0) `
        -Name "Deploy/LegacyConfigCheckOnlyWhenLeavingLegacy" `
        -Failure "перевірка BRAVO.config потрібна, лише коли він ще діє, а новий комплект його не читає; залишений файл на перенесеному сервері не зупиняє; хибно: $($legacyCheckWrong -join '; ')"

    $legacyFixtureRoot = Join-Path ([IO.Path]::GetTempPath()) ('BRAVO_LEGACYGATE_' + [guid]::NewGuid().ToString('N'))
    $legacyUtf8 = New-Object Text.UTF8Encoding($false)
    try {
        # --- Встановлений комплект: доказ у коді, а не у версії ------------
        # 5.3.0-rc.1 має версію 5.3, але його завантажувач ще живе за BRAVO.config.
        $legacyRcKit = Join-Path $legacyFixtureRoot 'RC1'
        [void][IO.Directory]::CreateDirectory($legacyRcKit)
        [IO.File]::WriteAllText((Join-Path $legacyRcKit 'VERSION.json'), '{ "packageVersion": "5.3.0-rc.1" }', $legacyUtf8)
        [IO.File]::WriteAllText((Join-Path $legacyRcKit 'BRAVO_CONFIG_LOADER.ps1'),
            "# DisallowLegacyPrimaryAutoDetect`r`nfunction Import-BravoConfiguration { param([string]`$ConfigPath) }`r`n", $legacyUtf8)
        Test-BRAVOCondition `
            -Condition (
                -not (Test-BRAVODeployInstalledKitIgnoresLegacyConfig -RuntimeRoot $legacyRcKit) -and
                -not (Test-BRAVODeployInstalledKitIgnoresLegacyConfig -RuntimeRoot (Join-Path $legacyFixtureRoot 'NONE')) -and
                (Test-BRAVODeployInstalledKitIgnoresLegacyConfig -RuntimeRoot $root)
            ) `
            -Name "Deploy/LegacyConfigKitDecidedByLoaderNotVersion" `
            -Failure "5.3.0-rc.1 ще виконує BRAVO.config, тому номер версії 5.3 не доводить перенесення; доказ — параметр DisallowLegacyPrimaryAutoDetect завантажувача"

        # --- Завдання Планувальника ----------------------------------------
        $legacyKit = Join-Path $legacyFixtureRoot 'KIT'
        [void][IO.Directory]::CreateDirectory($legacyKit)
        [IO.File]::WriteAllText((Join-Path $legacyKit 'BRAVO_ARCHIV.ps1'), "param([string]`$ConfigPath, [switch]`$NoPause)`r`n", $legacyUtf8)
        $legacyExe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
        $newLegacyTask = {
            param([string]$Path, [string[]]$Arguments, [string]$Command = $legacyExe)
            $execs = @($Arguments | ForEach-Object {
                '<Exec><Command>' + [Security.SecurityElement]::Escape($Command) + '</Command><Arguments>' +
                [Security.SecurityElement]::Escape($_) + '</Arguments></Exec>' }) -join ''
            [pscustomobject]@{ Path = $Path; Xml = '<Task xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task"><Actions>' + $execs + '</Actions></Task>' }
        }
        $newLegacyFolder = {
            param([string]$Path, [object[]]$Tasks, [object[]]$SubFolders, [switch]$Broken)
            $folder = [pscustomobject]@{ Path = $Path; Tasks = @($Tasks | Where-Object { $null -ne $_ }); SubFolders = @($SubFolders | Where-Object { $null -ne $_ }) }
            $getTasks = $(if ($Broken) { { param($flags) throw 'access denied' } } else { { param($flags) , @($this.Tasks) } })
            Add-Member -InputObject $folder -MemberType ScriptMethod -Name GetTasks -Value $getTasks
            Add-Member -InputObject $folder -MemberType ScriptMethod -Name GetFolders -Value { param($flags) , @($this.SubFolders) }
            $folder
        }
        $legacyRun = '-NoLogo -NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File "' + $legacyKit + '\BRAVO_ARCHIV.ps1"'
        $legacyRootArguments = $legacyRun + ' -ConfigPath "' + $legacyKit + '\BRAVO.config" -NoPause'
        $legacyOtherArguments = $legacyRun + ' -ConfigPath "D:\SITE\SERVER1.config" -NoPause'
        $legacyOldKitArguments = $legacyRootArguments.Replace($legacyKit, 'C:\OLDKIT')
        $assessLegacyTasks = {
            param([object[]]$KitTasks, [object[]]$OutsideTasks, [switch]$BrokenFolder, [object[]]$ExtraFolders, [string]$TaskPath = '\BRAVO\', [string]$InstallerTaskPath)
            $folder = & $newLegacyFolder '\' $OutsideTasks (@(
                (& $newLegacyFolder '\BRAVO' $KitTasks @() -Broken:$BrokenFolder),
                (& $newLegacyFolder '\Microsoft' @() @() -Broken)) + @($ExtraFolders))
            $report = Get-BRAVODeployTaskConfigPathReport -StagedRoot $root -RuntimeRoot $legacyKit -TaskPath $TaskPath `
                -InstallerTaskPath $InstallerTaskPath -RootFolder $folder
            Get-BRAVODeployTaskConfigPathDecision -Items $report.Items -Problems $report.Problems -RuntimeRoot $legacyKit
        }
        $legacyRootTask = & $newLegacyTask '\BRAVO\BRAVO_ARCHIV' @($legacyRootArguments)
        $legacyAutoTask = & $newLegacyTask '\BRAVO\BRAVO_ARCHIV_HEALTH' @($legacyRun + ' -NoPause')

        $legacyNoTasks = & $assessLegacyTasks @() @()
        $legacyOneTask = & $assessLegacyTasks @($legacyRootTask) @()
        $legacyManyTasks = & $assessLegacyTasks @($legacyRootTask, $legacyAutoTask) @()
        $legacyAutoOnly = & $assessLegacyTasks @($legacyAutoTask) @()
        # Скрипта немає, тож param() недоступний (те саме буває зі слабким ACL).
        $legacyNoParam = $legacyRun.Replace('BRAVO_ARCHIV.ps1', 'BRAVO_ABSENT.ps1')
        $legacyNoParamAuto = & $assessLegacyTasks @((& $newLegacyTask '\BRAVO\Auto' @($legacyNoParam + ' -NoPause -SyncBAZA'))) @()
        Test-BRAVOCondition `
            -Condition (
                $legacyNoTasks.Allowed -and -not $legacyNoTasks.TasksUseLegacyConfig -and
                $legacyOneTask.Allowed -and $legacyOneTask.TasksUseLegacyConfig -and
                $legacyManyTasks.Allowed -and $legacyManyTasks.TasksUseLegacyConfig -and
                $legacyAutoOnly.Allowed -and -not $legacyAutoOnly.TasksUseLegacyConfig -and
                $legacyNoParamAuto.Allowed
            ) `
            -Name "Deploy/LegacyConfigTasksOnRootConfigPass" `
            -Failure "нуль, одне чи кілька завдань на BRAVO.config цього каталогу (або без -ConfigPath) не мусять зупиняти оновлення; отримано: $($legacyNoTasks.Message) | $($legacyOneTask.Message) | $($legacyManyTasks.Message) | $($legacyAutoOnly.Message) | $($legacyNoParamAuto.Message)"

        $legacyOtherPath = & $assessLegacyTasks @($legacyRootTask, (& $newLegacyTask '\BRAVO\BRAVO_MAINTENANCE' @($legacyOtherArguments))) @()
        $legacySecondAction = & $assessLegacyTasks @((& $newLegacyTask '\BRAVO\Two' @($legacyRootArguments, $legacyOtherArguments))) @()
        $legacyOtherKit = & $assessLegacyTasks @((& $newLegacyTask '\BRAVO\BRAVO_ARCHIV' @($legacyOldKitArguments))) @()
        $legacyMovedFolder = & $assessLegacyTasks @() @((& $newLegacyTask '\SITE\Archive' @($legacyOtherArguments)))
        Test-BRAVOCondition `
            -Condition (
                -not $legacyOtherPath.Allowed -and $legacyOtherPath.Message.Contains('\BRAVO\BRAVO_MAINTENANCE') -and
                $legacyOtherPath.Message.Contains('D:\SITE\SERVER1.config') -and -not $legacyOtherPath.Message.Contains('\BRAVO\BRAVO_ARCHIV ') -and
                -not $legacySecondAction.Allowed -and -not $legacyOtherKit.Allowed -and $legacyOtherKit.Message.Contains('C:\OLDKIT') -and
                -not $legacyMovedFolder.Allowed
            ) `
            -Name "Deploy/LegacyConfigTaskOnOtherConfigIsRefused" `
            -Failure "завдання з іншим -ConfigPath (у будь-якій дії чи папці) або з іншого каталогу мусить зупиняти оновлення з назвою завдання; отримано: $($legacyOtherPath.Message) | $($legacySecondAction.Message) | $($legacyOtherKit.Message) | $($legacyMovedFolder.Message)"

        $legacyWrapper = & $newLegacyTask '\BRAVO\Wrapped' @('/c "' + $legacyKit + '\BRAVO_ARCHIV.ps1" -Token HIDDEN-VALUE') 'C:\Windows\System32\cmd.exe'
        $legacyUnreadable = & $assessLegacyTasks @($legacyRootTask, $legacyWrapper) @()
        $legacyShortened = & $assessLegacyTasks @((& $newLegacyTask '\BRAVO\Short' @($legacyRun + ' -con "D:\SITE\SERVER1.config"'))) @()
        $legacyShortNoParam = & $assessLegacyTasks @((& $newLegacyTask '\BRAVO\Short' @($legacyNoParam + ' -con "D:\SITE\SERVER1.cfg"'))) @()
        $legacyBadXml = & $assessLegacyTasks @([pscustomobject]@{ Path = '\BRAVO\Broken'; Xml = '<Task' }) @()
        $legacyNoFolder = & $assessLegacyTasks @() @() -BrokenFolder
        Test-BRAVOCondition `
            -Condition (
                -not $legacyUnreadable.Allowed -and $legacyUnreadable.Message.Contains('\BRAVO\Wrapped') -and
                -not $legacyUnreadable.Message.Contains('HIDDEN-VALUE') -and
                -not $legacyShortened.Allowed -and -not $legacyShortNoParam.Allowed -and
                -not $legacyBadXml.Allowed -and $legacyBadXml.Message.Contains('\BRAVO\Broken') -and -not $legacyNoFolder.Allowed -and
                -not (Get-Command -Name Get-BRAVODeployTaskConfigPathDecision).Parameters.ContainsKey('AcceptConfigDefaults')
            ) `
            -Name "Deploy/LegacyConfigUnreadableTaskFailsClosed" `
            -Failure "нечитабельне завдання мусить зупиняти оновлення й бути названим без аргументів і без обходу -AcceptConfigDefaults; отримано: $($legacyUnreadable.Message) | $($legacyShortened.Message) | $($legacyShortNoParam.Message) | $($legacyBadXml.Message) | $($legacyNoFolder.Message)"

        $legacyForeignTasks = & $assessLegacyTasks @($legacyRootTask) @(
            (& $newLegacyTask '\OldKit' @($legacyOldKitArguments)),
            (& $newLegacyTask '\Vendor' @('-File "%LOCALAPPDATA%\vendor.ps1"')))
        Test-BRAVOCondition `
            -Condition $legacyForeignTasks.Allowed `
            -Name "Deploy/LegacyConfigUnrelatedTasksAreIgnored" `
            -Failure "завдання поза папкою комплекту, які його не запускають, і нечитабельна папка \Microsoft не мусять зупиняти оновлення; отримано: $($legacyForeignTasks.Message)"

        # Під іменем, яке інсталятор перезапише, чужа дія зникла б мовчки; під
        # іншим іменем у тій самій папці оновлення її не чіпає.
        $legacyWrapperActions = @(
            @{ Command = 'D:\SITE\nightly.bat'; Arguments = '' },
            @{ Command = 'C:\Windows\System32\cmd.exe'; Arguments = '/c D:\SITE\nightly.bat' },
            @{ Command = $legacyExe; Arguments = '-NoProfile -File "D:\SITE\nightly.ps1"' })
        $legacyWrapperWrong = @()
        foreach ($legacyWrapperAction in $legacyWrapperActions) {
            foreach ($legacyOwnedName in @('BRAVO_ARCHIV', 'BRAVO BAZA Synchronization', 'BRAVO_SERVICE_RECOVERY')) {
                $legacyOwned = & $assessLegacyTasks @((& $newLegacyTask ('\BRAVO\' + $legacyOwnedName) @($legacyWrapperAction.Arguments) $legacyWrapperAction.Command)) @()
                if ($legacyOwned.Allowed -or -not $legacyOwned.Message.Contains($legacyOwnedName)) { $legacyWrapperWrong += "$legacyOwnedName $($legacyWrapperAction.Command): $($legacyOwned.Message)" }
            }
            $legacyExtra = & $assessLegacyTasks @((& $newLegacyTask '\BRAVO\SITE_NIGHTLY' @($legacyWrapperAction.Arguments) $legacyWrapperAction.Command)) @()
            if (-not $legacyExtra.Allowed -or $legacyExtra.Severity -ne 'Warning' -or -not $legacyExtra.Message.Contains('SITE_NIGHTLY')) { $legacyWrapperWrong += "SITE_NIGHTLY: $($legacyExtra.Message)" }
        }
        $legacyComTask = [pscustomobject]@{ Path = '\BRAVO\BRAVO_MAINTENANCE'; Xml = '<Task xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task"><Actions><ComHandler><ClassId>{0}</ClassId></ComHandler></Actions></Task>' }
        if ((& $assessLegacyTasks @($legacyComTask) @()).Allowed) { $legacyWrapperWrong += 'ComHandler' }
        Test-BRAVOCondition `
            -Condition ($legacyWrapperWrong.Count -eq 0) `
            -Name "Deploy/LegacyConfigWrapperUnderInstallerNameIsRefused" `
            -Failure "власна дія під іменем завдання інсталятора мусить зупиняти оновлення, а під іншим іменем — лише попереджати; хибно: $($legacyWrapperWrong -join ' || ')"

        # Дія без повного шляху до powershell.exe. Каталог із подібною назвою —
        # не цей комплект.
        $legacyBare = 'powershell.exe'
        $legacyBareCases = @(
            @{ Task = (& $newLegacyTask '\OtherSite' @('-File "C:\OTHER\BRAVO_ARCHIV.ps1"') $legacyBare); Allowed = $true; Severity = 'Ok' },
            @{ Task = (& $newLegacyTask '\OtherPwsh' @('-File "C:\OTHER\BRAVO_ARCHIV.ps1"') 'pwsh.exe'); Allowed = $true; Severity = 'Ok' },
            @{ Task = (& $newLegacyTask '\Similar' @('/c "' + $legacyKit + '_OLD\BRAVO_ARCHIV.ps1"') 'cmd.exe'); Allowed = $true; Severity = 'Warning' },
            @{ Task = (& $newLegacyTask '\Untied' @('/c "%SITE_HOME%\BRAVO_ARCHIV.ps1"') 'cmd.exe'); Allowed = $true; Severity = 'Warning' },
            @{ Task = (& $newLegacyTask '\OwnBare' @($legacyOtherArguments) $legacyBare); Allowed = $false; Severity = 'Error' },
            @{ Task = (& $newLegacyTask '\OwnPwsh' @('-File "' + $legacyKit + '\BRAVO_ARCHIV.ps1"') 'pwsh.exe'); Allowed = $false; Severity = 'Error' },
            @{ Task = (& $newLegacyTask '\OwnCmd' @('/c "' + $legacyKit + '\BRAVO_ARCHIV.ps1"') 'cmd.exe'); Allowed = $false; Severity = 'Error' },
            @{ Task = (& $newLegacyTask '\OwnFixed' @('-NoProfile -File "' + $legacyKit + '\BRAVO_ARCHIV.ps1"')); Allowed = $true; Severity = 'Ok' })
        $legacyBareWrong = @($legacyBareCases | ForEach-Object {
            $legacyBareDecision = & $assessLegacyTasks @() @($_.Task)
            if ($legacyBareDecision.Allowed -ne $_.Allowed -or $legacyBareDecision.Severity -ne $_.Severity) { "$($_.Task.Path): $($legacyBareDecision.Message)" }
        })
        $legacyBareRoot = & $assessLegacyTasks @((& $newLegacyTask '\BRAVO\BRAVO_ARCHIV' @($legacyRootArguments) $legacyBare)) @()
        Test-BRAVOCondition `
            -Condition ($legacyBareWrong.Count -eq 0 -and $legacyBareRoot.Allowed -and $legacyBareRoot.TasksUseLegacyConfig) `
            -Name "Deploy/LegacyConfigTaskTiedToKitByTarget" `
            -Failure "завдання іншого комплекту не мусить зупиняти оновлення, непов'язане — лише попереджати, а дія в каталог цього комплекту — враховуватися; хибно: $($legacyBareWrong -join ' || ') | $($legacyBareRoot.Message)"

        # Стороння нечитабельна папка чи завдання не зупиняє, але й не ховає
        # решти: читабельне завдання на цей комплект в іншій папці враховується.
        $legacyBrokenVendor = & $newLegacyFolder '\VendorX' @() @() -Broken
        $legacyBrokenTask = [pscustomobject]@{ Path = '\VendorTask'; Xml = '<Task' }
        $legacyVendorOnly = & $assessLegacyTasks @($legacyRootTask) @($legacyBrokenTask) -ExtraFolders @($legacyBrokenVendor)
        $legacyVendorThenOwn = & $assessLegacyTasks @($legacyRootTask) @($legacyBrokenTask) -ExtraFolders @($legacyBrokenVendor,
            (& $newLegacyFolder '\SITE' @((& $newLegacyTask '\SITE\Archive' @($legacyOtherArguments))) @()))
        $legacyBrokenOwn = & $assessLegacyTasks @() @([pscustomobject]@{ Path = '\OwnBroken'; Xml = '<Task' + $legacyKit })
        $legacyDeadParent = & $newLegacyFolder '\PARENT' @() @()
        Add-Member -InputObject $legacyDeadParent -MemberType ScriptMethod -Name GetFolders -Value { param($flags) throw 'access denied' } -Force
        $legacyHiddenKit = & $assessLegacyTasks @() @() -ExtraFolders @($legacyDeadParent) -InstallerTaskPath '\PARENT\KIT\'
        Test-BRAVOCondition `
            -Condition (
                $legacyVendorOnly.Allowed -and $legacyVendorOnly.Severity -eq 'Warning' -and $legacyVendorOnly.TasksUseLegacyConfig -and
                $legacyVendorOnly.Message.Contains('\VendorX') -and $legacyVendorOnly.Message.Contains('\VendorTask') -and
                -not $legacyVendorThenOwn.Allowed -and $legacyVendorThenOwn.Message.Contains('\SITE\Archive') -and
                -not $legacyBrokenOwn.Allowed -and -not $legacyHiddenKit.Allowed
            ) `
            -Name "Deploy/LegacyConfigForeignReadErrorsOnlyWarn" `
            -Failure "нечитабельна стороння папка чи завдання мусять лише попереджати й не обривати перелік, а недоступна папка комплекту — зупиняти; отримано: $($legacyVendorOnly.Message) | $($legacyVendorThenOwn.Message) | $($legacyBrokenOwn.Message) | $($legacyHiddenKit.Message)"

        # Інсталятор створює канонічні імена в папці нового комплекту. Старе
        # завдання з іншим іменем чи папкою лишилося б поруч зі старим файлом.
        $legacyCustomName = & $assessLegacyTasks @((& $newLegacyTask '\BRAVO\SITE_ARCHIV' @($legacyRootArguments))) @()
        $legacyCustomNameFixed = & $assessLegacyTasks @((& $newLegacyTask '\BRAVO\SITE_ARCHIV' @($legacyRun))) @()
        $legacySiteFolder = & $newLegacyFolder '\SITE' @((& $newLegacyTask '\SITE\BRAVO_ARCHIV' @($legacyRootArguments))) @()
        $legacyCustomPath = & $assessLegacyTasks @() @() -ExtraFolders @($legacySiteFolder) -TaskPath '\SITE\'
        $legacyCustomPathMoved = & $assessLegacyTasks @() @() -ExtraFolders @($legacySiteFolder) -TaskPath '\SITE\' -InstallerTaskPath '\SITE'
        $legacyKitInNewFolder = & $assessLegacyTasks @((& $newLegacyTask '\BRAVO\BRAVO_ARCHIV' @($legacyOldKitArguments))) @() -TaskPath '\SITE\'
        $legacyKitSeparated = & $assessLegacyTasks @((& $newLegacyTask '\BRAVO\BRAVO_ARCHIV' @($legacyOldKitArguments))) @() -ExtraFolders @($legacySiteFolder) -TaskPath '\SITE\' -InstallerTaskPath '\SITE\'
        Test-BRAVOCondition `
            -Condition (
                -not $legacyCustomName.Allowed -and $legacyCustomName.Message.Contains('\BRAVO\SITE_ARCHIV') -and $legacyCustomNameFixed.Allowed -and
                -not $legacyCustomPath.Allowed -and $legacyCustomPath.Message.Contains('\SITE\BRAVO_ARCHIV') -and $legacyCustomPathMoved.Allowed -and
                -not $legacyKitInNewFolder.Allowed -and $legacyKitInNewFolder.Message.Contains('C:\OLDKIT') -and $legacyKitSeparated.Allowed
            ) `
            -Name "Deploy/LegacyConfigLeftoverTaskIsRefused" `
            -Failure "завдання цього комплекту зі старим -ConfigPath, якого інсталятор не перезапише, і чужий комплект у новій папці мусять зупиняти, а виконана порада — знімати зупинку; отримано: $($legacyCustomName.Message) | $($legacyCustomNameFixed.Message) | $($legacyCustomPath.Message) | $($legacyCustomPathMoved.Message) | $($legacyKitInNewFolder.Message) | $($legacyKitSeparated.Message)"

        # --- Справжній інструмент комплекту на фікстурі ---------------------
        $invokeLegacyTool = {
            param([string]$ConfigRoot, [string[]]$ToolArguments)
            $ErrorActionPreference = 'Continue'
            $output = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass `
                -File (Join-Path $root 'deploy\Get-BRAVOConfigSiteDelta.ps1') -RuntimeRoot $root -ConfigRoot $ConfigRoot @ToolArguments 2>$null
            [pscustomobject]@{ ExitCode = $LASTEXITCODE; Text = (@($output) -join "`n") }
        }
        $newLegacySite = {
            param([string]$Name, [string]$ConfigTail, [string]$LocalText)
            $site = Join-Path $legacyFixtureRoot $Name
            [void][IO.Directory]::CreateDirectory($site)
            if (-not [string]::IsNullOrEmpty($ConfigTail)) {
                [IO.File]::WriteAllText((Join-Path $site 'BRAVO.config'),
                    [IO.File]::ReadAllText((Join-Path $root 'selftest\fixtures\BravoConfigLegacyFrozen.config'), [Text.Encoding]::UTF8) +
                    "`r`n" + $ConfigTail + "`r`n", $legacyUtf8)
            }
            if (-not [string]::IsNullOrEmpty($LocalText)) {
                [IO.File]::WriteAllText((Join-Path $site 'BRAVO.local.config'), $LocalText, $legacyUtf8)
            }
            $site
        }
        $decideLegacySite = {
            param([string]$Site)
            $deltaFile = Join-Path $Site 'delta.txt'
            $run = & $invokeLegacyTool $Site @('-OutputPath', $deltaFile)
            $text = $(if (Test-Path -LiteralPath $deltaFile -PathType Leaf) { [IO.File]::ReadAllText($deltaFile, [Text.Encoding]::UTF8) } else { '' })
            $failure = $(if ($run.ExitCode -ne 0) { Get-BRAVODeployConfigDeltaFailureText -ExitCode $run.ExitCode } else { '' })
            Get-BRAVODeployLegacyConfigDecision -DeltaText $text -DeltaError $failure
        }

        # BRAVO.config 5.2.x сам застосовує site-шар і падає без BackupRoot.
        $legacyPhase = @(
            'if ($null -ne $global:BravoLocalConfigOverrideState) { Invoke-BRAVOLocalConfigurationOverridePhase -State $global:BravoLocalConfigOverrideState }',
            'if ([string]::IsNullOrEmpty([string]$global:pathSettings.BackupRoot)) { throw "BackupRoot HIDDEN-VALUE" }'
        ) -join "`r`n"
        $legacyBackupRoot = Join-Path $legacyFixtureRoot 'BACKUP'
        $legacyFlat = & $decideLegacySite (& $newLegacySite 'FLAT' $legacyPhase "@{ 'pathSettings.BackupRoot' = '$legacyBackupRoot' }")
        $legacyNested = & $decideLegacySite (& $newLegacySite 'NESTED' ($legacyPhase + "`r`n`$global:pathSettings.LIMSRoot = 'D:\OLD'") `
            "@{ 'pathSettings' = @{ BackupRoot = '$legacyBackupRoot'; LIMSRoot = 'D:\LIMS' } }")
        $legacyNoRoot = & $decideLegacySite (& $newLegacySite 'NOROOT' $legacyPhase '')
        Test-BRAVOCondition `
            -Condition (
                $legacyFlat.Allowed -and $legacyNested.Allowed -and
                -not $legacyNoRoot.Allowed -and $legacyNoRoot.Message.Contains('BRAVO.config не вдалося виконати') -and
                -not $legacyNoRoot.Message.Contains('HIDDEN-VALUE')
            ) `
            -Name "Deploy/LegacyConfigMigratedSiteFormsPass" `
            -Failure "перенесені пласка й вкладена форми мусять проходити, а збій BRAVO.config — бути названим без тексту файлу; отримано: $($legacyFlat.Message) | $($legacyNested.Message) | $($legacyNoRoot.Message)"

        $legacyMixed = & $decideLegacySite (& $newLegacySite 'MIXED' (@(
            "`$global:pathSettings.BackupRoot = 'D:\HIDDEN-VALUE'",
            "`$global:archiveParams = 'HIDDEN-VALUE'",
            "`$global:schedulerSettings.RunAsUser = 'HIDDEN-VALUE'",
            "`$global:backupConsistency.Mode = 'Direct'",
            "`$global:maintenanceSettings.General.ObjectName = 'HIDDEN-VALUE'",
            "`$global:credentialSettings.HelperPath = Join-Path `$RuntimeRoot 'modules\BRAVO.Credentials\BRAVO.Credentials.psd1'"
        ) -join "`r`n") '')
        Test-BRAVOCondition `
            -Condition (
                -not $legacyMixed.Allowed -and
                (@($legacyMixed.PendingPaths) -join ',') -eq 'pathSettings.BackupRoot' -and
                (@($legacyMixed.DeniedPaths) -join ',') -eq 'archiveParams,schedulerSettings.RunAsUser' -and
                (@($legacyMixed.RejectedPaths) -join ',') -eq 'backupConsistency.Mode' -and
                (@($legacyMixed.UnknownPaths) -join ',') -eq 'maintenanceSettings.General.ObjectName' -and
                $legacyMixed.Message.Contains('НЕ переносьте') -and $legacyMixed.Message.Contains('maintenanceSettings.General.ObjectName') -and $legacyMixed.Message.Contains('configSchemaVersion = 2') -and
                -not $legacyMixed.Message.Contains('HIDDEN-VALUE')
            ) `
            -Name "Deploy/LegacyConfigForbiddenKeysAreNamedSeparately" `
            -Failure "ключі, які 5.3 забороняє чи не прийме в BRAVO.local.config, мусять бути названі окремо від тих, що переносяться, а похідні поля — відсіяні; отримано: pending=$($legacyMixed.PendingPaths -join ',') denied=$($legacyMixed.DeniedPaths -join ',') rejected=$($legacyMixed.RejectedPaths -join ',') unknown=$($legacyMixed.UnknownPaths -join ',') | $($legacyMixed.Message)"

        # Обчислювані змінні поза каноном. Заморожена фікстура їх не має, тому
        # базові значення бере з розрахунку комплекту, як це робив BRAVO.config 5.2.x.
        $legacyComputedHead = @(
            "`$global:pathSettings.LIMSRoot = 'D:\LIMS'",
            "`$global:pathSettings.BackupRoot = 'D:\B'",
            "`$global:backupRootPath = 'D:\B'",
            "`$global:archiveDirs = @{ Model = 'D:\B\MODEL'; Blog = 'D:\B\BLOG'; BravoExch = 'D:\B\BRAVOEXCH' }",
            "`$global:stateRoot = Join-Path `$env:ProgramData 'BRAVO\State'"
        ) -join "`r`n"
        $legacyComputedLocal = "@{ 'pathSettings.LIMSRoot' = 'D:\LIMS'; 'pathSettings.BackupRoot' = 'D:\B' }"
        $legacyComputedSame = & $decideLegacySite (& $newLegacySite 'COMPUTEDSAME' $legacyComputedHead $legacyComputedLocal)
        $legacyComputedChanged = & $decideLegacySite (& $newLegacySite 'COMPUTEDCHANGED' ($legacyComputedHead + "`r`n" + (@(
            "`$global:archiveDirs.Model = 'D:\HIDDEN-VALUE'",
            "`$global:stateRoot = 'D:\HIDDEN-VALUE'",
            "`$global:archiveDefinitions = @(@{ Type = 'EXTRA'; Enabled = `$true; Source = 'D:\HIDDEN-VALUE' })",
            "`$global:siteOwnVariable = 'HIDDEN-VALUE'"
        ) -join "`r`n")) $legacyComputedLocal)
        # Вилучений елемент — теж зміна: архів BLOG пішов би в інше місце.
        $legacyComputedRemoved = & $decideLegacySite (& $newLegacySite 'COMPUTEDREMOVED' ($legacyComputedHead + "`r`n`$global:archiveDirs.Remove('Blog')") $legacyComputedLocal)
        Test-BRAVOCondition `
            -Condition (
                (@($legacyComputedRemoved.ComputedPaths) -join ',') -eq 'archiveDirs' -and
                $legacyComputedSame.Allowed -and @($legacyComputedSame.UnknownPaths).Count -eq 0 -and
                -not $legacyComputedChanged.Allowed -and
                (@($legacyComputedChanged.ComputedPaths) -join ',') -eq 'archiveDefinitions,archiveDirs,stateRoot' -and
                (@($legacyComputedChanged.UnknownPaths) -join ',') -eq 'siteOwnVariable' -and
                $legacyComputedChanged.Message.Contains('archiveDefinitions') -and -not $legacyComputedChanged.Message.Contains('HIDDEN-VALUE')
            ) `
            -Name "Deploy/LegacyConfigComputedGlobalsAreCompared" `
            -Failure "змінені поза каноном archiveDefinitions, archiveDirs, stateRoot мусять зупиняти оновлення, власна змінна — попереджати, незмінені — проходити; отримано: $($legacyComputedSame.Message) unknown=$($legacyComputedSame.UnknownPaths -join ',') | computed=$($legacyComputedChanged.ComputedPaths -join ',') unknown=$($legacyComputedChanged.UnknownPaths -join ',') | $($legacyComputedChanged.Message)"

        $legacyLocalCases = @(
            @{ Name = 'LOCALOK'; Text = "@{ 'pathSettings.BackupRoot' = 'D:\B'; 'pathSettings' = @{ LIMSRoot = 'D:\L' } }"; Expect = '' },
            @{ Name = 'LOCALDENY'; Text = "@{ 'archiveParams' = 'HIDDEN-VALUE' }"; Expect = 'не дозволяє задавати в цьому файлі (приберіть їх): archiveParams' },
            @{ Name = 'LOCALDENYNESTED'; Text = "@{ 'schedulerSettings' = @{ RunAsUser = 'HIDDEN-VALUE' } }"; Expect = 'schedulerSettings.RunAsUser' },
            @{ Name = 'LOCALTYPE'; Text = "@{ 'archiveRetentionDays' = 'HIDDEN-VALUE' }"; Expect = 'неправильний тип значення: archiveRetentionDays' },
            @{ Name = 'LOCALUNKNOWN'; Text = "@{ 'noSuchKey' = 'HIDDEN-VALUE' }"; Expect = 'невідомі ключі: noSuchKey' },
            @{ Name = 'LOCALWEAK'; Text = "@{ 'backupConsistency.Mode' = 'Direct' }"; Expect = 'послаблює захист: backupConsistency.Mode' },
            @{ Name = 'LOCALVERSION'; Text = "@{ configSchemaVersion = 77 }"; Expect = 'непідтримуване значення configSchemaVersion' },
            @{ Name = 'LOCALBROKEN'; Text = "@{`r`n    'a' = 'HIDDEN-VALUE`r`n"; Expect = 'не читається як набір даних' }
        )
        $legacyLocalWrong = @()
        foreach ($legacyLocalCase in $legacyLocalCases) {
            $legacyLocalRun = & $invokeLegacyTool (& $newLegacySite $legacyLocalCase.Name $null $legacyLocalCase.Text) @('-ValidateLocalConfigOnly')
            $legacyLocalDecision = Get-BRAVODeployLocalConfigDecision -ReportText $legacyLocalRun.Text -ReportError ''
            if ($legacyLocalDecision.Allowed -ne ($legacyLocalCase.Expect -eq '') -or
                -not $legacyLocalDecision.Message.Contains($legacyLocalCase.Expect) -or
                "$($legacyLocalRun.Text)$($legacyLocalDecision.Message)".Contains('HIDDEN-VALUE')) {
                $legacyLocalWrong += "$($legacyLocalCase.Name): $($legacyLocalDecision.Message)"
            }
        }
        $legacyLocalTaskPath = @(@("@{ 'schedulerSettings.TaskPath' = '\SITE\' }", "@{ 'schedulerSettings' = @{ TaskPath = '\SITE\' } }") | ForEach-Object {
            $legacyLocalRun = & $invokeLegacyTool (& $newLegacySite ('LOCALPATH' + $_.Length) $null $_) @('-ValidateLocalConfigOnly')
            (Get-BRAVODeployLocalConfigDecision -ReportText $legacyLocalRun.Text -ReportError '') | ForEach-Object { "$($_.Allowed)$($_.TaskPath)" }
        }) -join ','
        $legacyLocalAborted = Get-BRAVODeployLocalConfigDecision -ReportText '' -ReportError 'код 1'
        Test-BRAVOCondition `
            -Condition (
                $legacyLocalWrong.Count -eq 0 -and $legacyLocalTaskPath -eq 'True\SITE\,True\SITE\' -and
                -not $legacyLocalAborted.Allowed -and $legacyLocalAborted.Message.Contains('код 1') -and
                -not (Get-Command -Name Get-BRAVODeployLocalConfigDecision).Parameters.ContainsKey('AcceptConfigDefaults')
            ) `
            -Name "Deploy/LegacyConfigInvalidLocalConfigIsRefused" `
            -Failure "BRAVO.local.config, який новий комплект відхилить, мусить зупиняти оновлення з назвою причини без значень і без обходу -AcceptConfigDefaults; хибно: $($legacyLocalWrong -join ' || ') TaskPath=$legacyLocalTaskPath"
    } finally {
        Remove-Item -LiteralPath $legacyFixtureRoot -Recurse -Force -ErrorAction SilentlyContinue
    }

    $legacyDeltaHead = "# BRAVO.local.config`r`n@{`r`n"
    $legacyDeltaFactory = "    'maintenanceSettings.Restore.Time' = '03:00'`r`n    'maintenanceSettings.Limits.ExcludedDrives' = @('F:\')`r`n" +
        "    'schedulerSettings.Health.ScriptPath' = 'C:\X.ps1'  # НЕВІДОМИЙ канонічним дефолтам ключ — звірте назву перед перенесенням`r`n"
    $legacyDeltaSite = "    'pathSettings.LIMSRoot' = 'D:\SECRET-VALUE'`r`n    # [уже є в BRAVO.local.config] 'sftpHostKey' = 'x'`r`n"

    $legacyRefused = Get-BRAVODeployLegacyConfigDecision -DeltaText ($legacyDeltaHead + $legacyDeltaFactory + $legacyDeltaSite + "}`r`n")
    Test-BRAVOCondition `
        -Condition (
            -not $legacyRefused.Allowed -and $legacyRefused.Severity -eq 'Error' -and
            (@($legacyRefused.PendingPaths) -join ',') -eq 'pathSettings.LIMSRoot' -and
            $legacyRefused.UnknownPathCount -eq 1 -and
            $legacyRefused.Message.Contains('-AcceptConfigDefaults') -and
            -not $legacyRefused.Message.Contains('SECRET-VALUE')
        ) `
        -Name "Deploy/LegacyConfigUnmigratedSiteValueIsRefused" `
        -Failure "неперенесене налаштування сервера мусить зупиняти оновлення й бути назване ключем, без значення; отримано: $($legacyRefused.Message)"

    $legacyFactoryOnly = Get-BRAVODeployLegacyConfigDecision -DeltaText ($legacyDeltaHead + $legacyDeltaFactory + "}`r`n")
    $legacyChangedTime = Get-BRAVODeployLegacyConfigDecision -DeltaText ($legacyDeltaHead + "    'maintenanceSettings.Restore.Time' = '22:30'`r`n}`r`n")
    $legacyClean = Get-BRAVODeployLegacyConfigDecision -DeltaText ($legacyDeltaHead + "}`r`n")
    Test-BRAVOCondition `
        -Condition (
            $legacyFactoryOnly.Allowed -and $legacyFactoryOnly.Severity -eq 'Warning' -and
            @($legacyFactoryOnly.FactoryPaths).Count -eq 2 -and $legacyFactoryOnly.Message.Contains('schedulerSettings.Health.ScriptPath') -and -not $legacyFactoryOnly.OverrideUsed -and
            -not $legacyChangedTime.Allowed -and
            $legacyClean.Allowed -and $legacyClean.Severity -eq 'Ok'
        ) `
        -Name "Deploy/LegacyConfigFactoryValuesOnlyWarn" `
        -Failure "заводські значення 5.2.6 і ключі, яких 5.3 не читає, мусять лише попереджати поіменно, а змінене значення заводського ключа — зупиняти"

    $legacyManual = Get-BRAVODeployLegacyConfigDecision -DeltaText ($legacyDeltaHead + "    # [УВАГА: форма вузла відрізняється від канонічної — перенесіть вручну] 'smbSettings'`r`n}`r`n")
    $legacyFailed = Get-BRAVODeployLegacyConfigDecision -DeltaText '' -DeltaError 'код 1'
    $legacyTruncated = Get-BRAVODeployLegacyConfigDecision -DeltaText $legacyDeltaHead
    Test-BRAVOCondition `
        -Condition (-not $legacyManual.Allowed -and -not $legacyFailed.Allowed -and $legacyFailed.Message.Contains('код 1') -and -not $legacyTruncated.Allowed) `
        -Name "Deploy/LegacyConfigUnreadableDeltaFailsClosed" `
        -Failure "збій порівняння, обрізаний результат або вузол для ручного перенесення мусять зупиняти оновлення"

    $legacyAccepted = Get-BRAVODeployLegacyConfigDecision -DeltaText ($legacyDeltaHead + $legacyDeltaSite + "}`r`n") -AcceptConfigDefaults
    Test-BRAVOCondition `
        -Condition ($legacyAccepted.Allowed -and $legacyAccepted.OverrideUsed -and $legacyAccepted.Severity -eq 'Warning' -and $legacyAccepted.Message.Contains('pathSettings.LIMSRoot')) `
        -Name "Deploy/LegacyConfigDefaultsNeedExplicitOverride" `
        -Failure "з -AcceptConfigDefaults оновлення триває, але мусить назвати ключі, які перейдуть на дефолти"

    # Порядок: цілісність комплекту -> BRAVO.local.config -> завдання ->
    # порівняння -> одна спільна зупинка -> backup. Код комплекту до звірки
    # не виконується, а до спільної зупинки жодна перевірка не кидає виняток.
    $legacyGateOrder = @(
        'Test-BRAVODeployRuntimeMatchesManifest -RuntimeRoot $staged',
        '$installerTaskPath = $localConfigDecision.TaskPath',
        '$configDecisions += $localConfigDecision',
        '-InstallerTaskPath $installerTaskPath',
        '$configDecisions += $taskConfigDecision',
        '$configDecisions += $configDecision',
        'if (-not $decision.Allowed) { Write-Bad $decision.Message }',
        'if ($configStopCount -gt 0) {',
        "Write-Step '4. Backup"
    ) | ForEach-Object { $updateText.IndexOf($_) }
    $legacyGateAt = $legacyGateOrder[6]
    $legacyGateText = $updateText.Substring([Math]::Max(0, $legacyGateOrder[1]), [Math]::Max(0, $legacyGateOrder[6] - $legacyGateOrder[1]))
    Test-BRAVOCondition `
        -Condition (
            $legacyGateAt -gt 0 -and $legacyGateOrder[0] -gt 0 -and
            (@($legacyGateOrder) -join ',') -eq (@($legacyGateOrder | Sort-Object) -join ',') -and
            $legacyGateAt -lt $updateText.IndexOf("Write-Step '4. Backup") -and
            $legacyGateAt -lt $updateText.IndexOf('$script:DeployStarted = $true') -and
            $updateText.Contains("`$argumentParts.Add('-AcceptConfigDefaults')") -and
            $updateText.Contains('@ToolArguments 2>$null') -and
            $legacyGateText -notmatch 'Allowed\)\s*\{\s*throw' -and
            ([regex]::Matches($legacyGateText, '\$AcceptConfigDefaults')).Count -eq 1
        ) `
        -Name "Update/LegacyConfigGateBeforeFirstChange" `
        -Failure "deploy\Update-BRAVOServer.ps1 мусить перевіряти завдання, BRAVO.local.config і перенесення BRAVO.config після звірки комплекту, показувати всі результати до єдиної зупинки, але до backup і першої зміни runtime, не друкувати stderr дочірнього процесу, а UAC-перезапуск — передавати -AcceptConfigDefaults"

    # --- Провенанс ---------------------------------------------------------

    $goodManifest = [pscustomobject]@{
        schemaVersion  = 1
        packageVersion = '5.2.4'
        releaseChannel = 'stable'
        sourceCommit   = '91db94c00000000000000000000000000000abcd'
        buildId        = '91db94c'
        tag            = 'v5.2.4'
        artifact       = [pscustomobject]@{ name = 'BRAVO-Toolkit-5.2.4.zip'; sha256 = 'aa11bb22' }
    }

    $verdict = Get-BRAVODeployProvenanceVerdict -VersionMetadata $stableVersion `
        -ReleaseManifest $goodManifest -ArtifactSha256 'AA11BB22' -ExpectedTag 'v5.2.4'
    Test-BRAVOCondition `
        -Condition ($verdict.IsValid -and $verdict.Severity -eq 'Ok') `
        -Name "Deploy/ProvenanceAcceptsMatchingReleaseManifest" `
        -Failure "узгоджений release-manifest.json мусить підтверджувати провенанс; порівняння SHA-256 нечутливе до регістру"

    $shaMismatch = Get-BRAVODeployProvenanceVerdict -VersionMetadata $stableVersion `
        -ReleaseManifest $goodManifest -ArtifactSha256 'deadbeef' -ExpectedTag 'v5.2.4'
    Test-BRAVOCondition `
        -Condition (-not $shaMismatch.IsValid -and $shaMismatch.Message.Contains('sha256')) `
        -Name "Deploy/ProvenanceRejectsArtifactHashMismatch" `
        -Failure "архів, хеш якого не збігається з release-manifest.json, мусить відхилятись"

    $foreignManifest = [pscustomobject]@{
        packageVersion = '5.2.4'
        releaseChannel = 'stable'
        sourceCommit   = '0000000000000000000000000000000000000000'
        buildId        = '0000000'
        tag            = 'v5.2.4'
        artifact       = [pscustomobject]@{ sha256 = 'aa11bb22' }
    }
    $foreign = Get-BRAVODeployProvenanceVerdict -VersionMetadata $stableVersion `
        -ReleaseManifest $foreignManifest -ArtifactSha256 'aa11bb22' -ExpectedTag 'v5.2.4'
    Test-BRAVOCondition `
        -Condition (-not $foreign.IsValid -and $foreign.Message.Contains('sourceCommit')) `
        -Name "Deploy/ProvenanceRejectsForeignSourceCommit" `
        -Failure "розбіжність sourceCommit між VERSION.json і release-manifest.json мусить зупиняти розкатку"

    $tagMismatch = Get-BRAVODeployProvenanceVerdict -VersionMetadata $stableVersion `
        -ReleaseManifest $goodManifest -ArtifactSha256 'aa11bb22' -ExpectedTag 'v5.2.5'
    Test-BRAVOCondition `
        -Condition (-not $tagMismatch.IsValid -and $tagMismatch.Message.Contains('v5.2.5')) `
        -Name "Deploy/ProvenanceRejectsTagMismatch" `
        -Failure "артефакт іншого тега мусить відхилятись — інакше -Tag перестає щось означати"

    # Той самий інваріант, що накладає ci\New-BRAVOReleaseArtifact.ps1: його
    # порушення означає, що комплект зібраний не релізним конвеєром.
    $truncated = Get-BRAVODeployProvenanceVerdict -VersionMetadata ([pscustomobject]@{
        packageVersion = '5.2.4'; releaseChannel = 'stable'; buildId = '91db94c'; sourceCommit = '91db94c'
    })
    Test-BRAVOCondition `
        -Condition (-not $truncated.IsValid -and $truncated.Message.Contains('40-символьним')) `
        -Name "Deploy/ProvenanceRejectsTruncatedSourceCommit" `
        -Failure "sourceCommit, що не є повним git-hash, мусить відхилятись навіть без release-manifest.json"

    $wrongBuildId = Get-BRAVODeployProvenanceVerdict -VersionMetadata ([pscustomobject]@{
        packageVersion = '5.2.4'; releaseChannel = 'stable'; buildId = 'deadbee'
        sourceCommit = '91db94c00000000000000000000000000000abcd'
    })
    Test-BRAVOCondition `
        -Condition (-not $wrongBuildId.IsValid -and $wrongBuildId.Message.Contains('buildId')) `
        -Name "Deploy/ProvenanceRejectsBuildIdMismatch" `
        -Failure "buildId, що не є short(sourceCommit), мусить відхилятись"

    # Локальний zip без маніфесту — документований сценарій -ZipPath на сервері
    # без доступу до GitHub. Він мусить попереджати, а не блокувати.
    $noManifest = Get-BRAVODeployProvenanceVerdict -VersionMetadata $stableVersion
    Test-BRAVOCondition `
        -Condition (
            $noManifest.IsValid -and $noManifest.Severity -eq 'Warning' -and
            $noManifest.Message.Contains('release-manifest.json')
        ) `
        -Name "Deploy/ProvenanceWithoutManifestWarnsButDoesNotBlock" `
        -Failure "відсутній release-manifest.json мусить давати явне попередження, але не ламати документований сценарій -ZipPath"

    # Форма реального маніфесту не повинна розійтися з тим, що читає розкатка.
    $artifactBuilderText = [IO.File]::ReadAllText((Join-Path $root 'ci\New-BRAVOReleaseArtifact.ps1'), [Text.Encoding]::UTF8)
    $manifestFieldsUsedByDeploy = @('packageVersion', 'releaseChannel', 'sourceCommit', 'buildId', 'tag')
    $missingManifestFields = @(
        $manifestFieldsUsedByDeploy | Where-Object { -not $artifactBuilderText.Contains($_) }
    )
    Test-BRAVOCondition `
        -Condition (@($missingManifestFields).Count -eq 0) `
        -Name "Deploy/ReleaseManifestShapeMatchesArtifactBuilder" `
        -Failure ("release-manifest.json мусить містити поля, які читає розкатка; ci\New-BRAVOReleaseArtifact.ps1 не згадує: " +
            [string]::Join(', ', @($missingManifestFields)))
}

# --- #153: RC-матриця приймання по ОС --------------------------------------
# Дефект, який закриває цей блок: промоція RC -> stable не вимагала доказів
# з реальних хостів, а формальної матриці ОС у RELEASE_POLICY.md не було —
# лише епізодична згадка Server 2022/2016 у нотатці про acceptance 5.2.x.
# Підстава емпірична: обидва дефекти PR #148 відтворювались лише на реальних
# хостах і були невидимі для CI.
#
# Перевірки навмисно НЕ переписують класифікацію ОС: вона належить
# modules\BRAVO.Compatibility і SECURITY.md. Тут доводиться лише те, що
# матриця не винаходить паралельну класифікацію і не осиротіла.
#
# Блок виконується у власній області (& { ... }) за конвенцією #163.

& {
    $osMatrixPolicyText = [IO.File]::ReadAllText(
        (Join-Path $root 'RELEASE_POLICY.md'), [Text.Encoding]::UTF8)
    $osMatrixSecurityText = [IO.File]::ReadAllText(
        (Join-Path $root 'SECURITY.md'), [Text.Encoding]::UTF8)
    $osMatrixCompatibilityText = [IO.File]::ReadAllText(
        (Join-Path $root 'modules\BRAVO.Compatibility\BRAVO.Compatibility.psm1'), [Text.Encoding]::UTF8)

    $osMatrixHeading = '### 9.4. RC-матриця приймання по ОС'
    $osMatrixStart = $osMatrixPolicyText.IndexOf($osMatrixHeading)
    $osMatrixSection = ''
    if ($osMatrixStart -ge 0) {
        $osMatrixEnd = $osMatrixPolicyText.IndexOf('## 10. Promotion', $osMatrixStart)
        $osMatrixSection = if ($osMatrixEnd -gt $osMatrixStart) {
            $osMatrixPolicyText.Substring($osMatrixStart, $osMatrixEnd - $osMatrixStart)
        } else {
            $osMatrixPolicyText.Substring($osMatrixStart)
        }
    }

    Test-BRAVOCondition `
        -Condition ($osMatrixStart -ge 0 -and $osMatrixSection.Length -gt 0) `
        -Name "Governance/ReleasePolicyHasOsAcceptanceMatrix" `
        -Failure "RELEASE_POLICY.md мусить містити розділ «$osMatrixHeading» — інакше промоція stable не має контракту приймання на реальних хостах"

    # Матриця, на яку ніхто не посилається, — мертвий текст. Критерії
    # готовності RC (§9.3) мусять її вимагати.
    $osMatrixReadinessIndex = $osMatrixPolicyText.IndexOf("### 9.3. Критерії готовності")
    $osMatrixReadinessSection = if ($osMatrixReadinessIndex -ge 0 -and $osMatrixStart -gt $osMatrixReadinessIndex) {
        $osMatrixPolicyText.Substring($osMatrixReadinessIndex, $osMatrixStart - $osMatrixReadinessIndex)
    } else { '' }
    Test-BRAVOCondition `
        -Condition ($osMatrixReadinessSection.Contains('§9.4')) `
        -Name "Governance/OsAcceptanceMatrixIsWiredIntoRcReadiness" `
        -Failure "критерії готовності RC (RELEASE_POLICY.md §9.3) мусять вимагати докази по матриці §9.4 — інакше матриця лишається текстом, який нічого не блокує"

    # Обидві обов'язкові цілі мусять бути названі. Клієнтська Windows тут не
    # косметика: саме на ній немає diskshadow.exe, і саме там знайдено
    # перший дефект PR #148.
    $osMatrixRequiredTargets = @('Windows Server 2022', 'Windows 11')
    $osMatrixMissingTargets = @(
        $osMatrixRequiredTargets | Where-Object { -not $osMatrixSection.Contains($_) })
    Test-BRAVOCondition `
        -Condition (@($osMatrixMissingTargets).Count -eq 0) `
        -Name "Governance/OsAcceptanceMatrixNamesMandatoryTargets" `
        -Failure ("матриця §9.4 мусить називати обов'язкові цілі приймання; бракує: " +
            [string]::Join(', ', @($osMatrixMissingTargets)))

    # Класифікація ОС належить modules\BRAVO.Compatibility і SECURITY.md.
    # Матриця мусить користуватись ТИМИ САМИМИ рівнями, а не власними.
    $osMatrixTierNames = @('Supported', 'LegacyBestEffort')
    $osMatrixUnknownTiers = @(
        $osMatrixTierNames | Where-Object { -not $osMatrixCompatibilityText.Contains($_) })
    Test-BRAVOCondition `
        -Condition (
            @($osMatrixUnknownTiers).Count -eq 0 -and
            $osMatrixSection.Contains('BRAVO.Compatibility') -and
            $osMatrixSection.Contains('Supported') -and
            $osMatrixSection.Contains('LegacyBestEffort')
        ) `
        -Name "Governance/OsAcceptanceMatrixReusesCompatibilityTiers" `
        -Failure ("матриця §9.4 мусить посилатися на рівні modules\BRAVO.Compatibility, а не вводити " +
            "паралельну класифікацію; невідомі модулю рівні: " +
            [string]::Join(', ', @($osMatrixUnknownTiers)))

    # Реальна суперечність, яку варто ловити механічно: ціль приймання з
    # рівня Unsupported. Production-запуск на ній блокується кодом 30, тобто
    # «приймання» там неможливе за побудовою.
    $osMatrixUnsupportedRowIndex = $osMatrixSecurityText.IndexOf('**Unsupported**')
    $osMatrixUnsupportedRow = if ($osMatrixUnsupportedRowIndex -ge 0) {
        $osMatrixSecurityText.Substring($osMatrixUnsupportedRowIndex).Split([char]10)[0]
    } else { '' }
    $osMatrixUnsupportedNames = @(
        @('Windows 7', 'Windows Server 2008 R2') |
            Where-Object { $osMatrixUnsupportedRow.Contains($_) })
    $osMatrixForbiddenTargets = @(
        $osMatrixUnsupportedNames | Where-Object { $osMatrixSection.Contains($_) })
    Test-BRAVOCondition `
        -Condition (
            $osMatrixUnsupportedRowIndex -ge 0 -and
            @($osMatrixUnsupportedNames).Count -gt 0 -and
            @($osMatrixForbiddenTargets).Count -eq 0
        ) `
        -Name "Governance/OsAcceptanceMatrixExcludesUnsupportedSystems" `
        -Failure ("матриця §9.4 не може містити ціль приймання з рівня Unsupported (SECURITY.md): " +
            "production-запуск там блокується кодом 30. Знайдено: " +
            [string]::Join(', ', @($osMatrixForbiddenTargets)))

    # Недоступність self-test на жорсткому хості мусить бути описана саме як
    # класифікований стан, інакше оператор читає [FAIL] як дефект комплекту.
    Test-BRAVOCondition `
        -Condition (
            $osMatrixSection.Contains('Constrained Language Mode') -and
            $osMatrixSection.Contains('НЕДОСТУПНИЙ')
        ) `
        -Name "Governance/OsAcceptanceMatrixClassifiesUnavailableSelfTest" `
        -Failure "матриця §9.4 мусить окремо класифікувати недоступність self-test на жорстко налаштованому хості — інакше провал приймання й обмеження хоста виглядають однаково"
}
} catch { Register-BRAVOSelfTestSectionFault -ErrorRecord $_ } finally { Complete-BRAVOSelfTestSection -Name 'Governance/Deploy' } }
if (Enter-BRAVOSelfTestSection -Name 'Governance/ValidateOnlyNeverPersistsDiscoveryBaseline') { try {

& {
    # Configuration v2 Pilot Preparation (незалежний аудит, 2026-09-16):
    # -ValidateOnly мусить лишатись цілком read-only — це передумова
    # безпечного pilot-переносу на реальному сервері (оператор запускає
    # -ValidateOnly ПЕРЕД будь-якою реальною зміною, і має право
    # покладатись на те, що сам прогін нічого не змінив). Статична
    # текстова перевірка, а не функціональний прогін: BRAVO_SETUP.ps1
    # вимагає адміністративних прав/scheduler/Credential Manager для
    # повного шляху, які self-test-середовище відтворити не зобов'язане;
    # ті самі self-test-файли вже покладаються на текстові guard-перевірки
    # для аналогічних інваріантів (див. Delta/SiteDeltaToolNeverOverwrites
    # у BRAVO_SELF_TEST.Configuration.ps1).
    $setupScriptText = [IO.File]::ReadAllText((Join-Path $root 'BRAVO_SETUP.ps1'), [Text.Encoding]::UTF8)

    # Регресія на реальний P1-дефект (той самий аудит): Save-
    # BRAVODiscoveryBaseline викликався БЕЗ перевірки -ValidateOnly, тобто
    # "BRAVO_SETUP.ps1 -ValidateOnly -ConfirmDiscoveryBaseline" persisted
    # discovery-baseline файл попри ValidateOnly. Єдиний знайдений виняток
    # із контракту "жодних записів під ValidateOnly" в усьому скрипті.
    Test-BRAVOCondition `
        -Condition (
            $setupScriptText -match '(?s)if\s*\(\s*\$ConfirmDiscoveryBaseline\s+-and\s+-not\s+\$ValidateOnly\s*\)\s*\{\s*\r?\n\s*Save-BRAVODiscoveryBaseline'
        ) `
        -Name "Governance/ValidateOnlyNeverPersistsDiscoveryBaseline" `
        -Failure "Save-BRAVODiscoveryBaseline у BRAVO_SETUP.ps1 мусить викликатись лише коли (-ConfirmDiscoveryBaseline -and -not -ValidateOnly) — інакше -ValidateOnly не є read-only"

    # Негативний контроль: переконуємось, що правило вище дійсно ловить
    # регресію, а не завжди повертає true через слабкий патерн — старий
    # (дефектний) вигляд рядка не повинен випадково теж матчитись.
    $setupScriptRegressionShape = $setupScriptText -replace `
        '(?s)if\s*\(\s*\$ConfirmDiscoveryBaseline\s+-and\s+-not\s+\$ValidateOnly\s*\)', `
        'if ($ConfirmDiscoveryBaseline)'
    Test-BRAVOCondition `
        -Condition (
            $setupScriptRegressionShape -notmatch '(?s)if\s*\(\s*\$ConfirmDiscoveryBaseline\s+-and\s+-not\s+\$ValidateOnly\s*\)\s*\{\s*\r?\n\s*Save-BRAVODiscoveryBaseline'
        ) `
        -Name "Governance/ValidateOnlyDiscoveryBaselineGuardPatternIsMeaningful" `
        -Failure "перевірка вище не відрізняє захищений виклик від незахищеного (patern занадто слабкий) — тест-негативний контроль провалився"

    # Регресія на ГЛИБШИЙ P1-дефект того самого класу (незалежне
    # рев'ю PR #207, знайдений ПІСЛЯ фіксу вище): Import-
    # BRAVODiscoveryBaseline сам може мігрувати legacy-baseline файл у
    # canonical розташування (запис у $StateRoot) незалежно від
    # -ConfirmDiscoveryBaseline — на самому лише виклику під час читання.
    # Перевірка вище (Save-BRAVODiscoveryBaseline guard) цей шлях не
    # покриває: рев'ю явно вказало, що "the new regex test also misses
    # this path". -ReadOnly:$ValidateOnly у виклику нижче — фікс.
    Test-BRAVOCondition `
        -Condition (
            $setupScriptText -match '(?s)Import-BRAVODiscoveryBaseline\s*`\s*\r?\n\s*-StateRoot\s+\$global:stateRoot\s*`\s*\r?\n\s*-RuntimeRoot\s+\$PSScriptRoot\s*`\s*\r?\n\s*-ReadOnly:\$ValidateOnly'
        ) `
        -Name "Governance/ValidateOnlyNeverPersistsMigratedDiscoveryBaseline" `
        -Failure "виклик Import-BRAVODiscoveryBaseline у BRAVO_SETUP.ps1 мусить передавати -ReadOnly:`$ValidateOnly — інакше legacy->canonical міграція baseline записує стан машини навіть під -ValidateOnly"

    # Негативний контроль для перевірки вище.
    $setupScriptImportRegressionShape = $setupScriptText -replace `
        '-ReadOnly:\$ValidateOnly', `
        ''
    Test-BRAVOCondition `
        -Condition (
            $setupScriptImportRegressionShape -notmatch '(?s)Import-BRAVODiscoveryBaseline\s*`\s*\r?\n\s*-StateRoot\s+\$global:stateRoot\s*`\s*\r?\n\s*-RuntimeRoot\s+\$PSScriptRoot\s*`\s*\r?\n\s*-ReadOnly:\$ValidateOnly'
        ) `
        -Name "Governance/ValidateOnlyMigratedDiscoveryBaselineGuardPatternIsMeaningful" `
        -Failure "перевірка вище не відрізняє захищений виклик Import-BRAVODiscoveryBaseline від незахищеного (patern занадто слабкий) — тест-негативний контроль провалився"
}
} catch { Register-BRAVOSelfTestSectionFault -ErrorRecord $_ } finally { Complete-BRAVOSelfTestSection -Name 'Governance/ValidateOnlyNeverPersistsDiscoveryBaseline' } }
if (Enter-BRAVOSelfTestSection -Name 'Governance/GenericObjectListBinderGate') { try {

# =====================================================================
# A5: канонічний guard binder-гейту @($List[object]) по всьому репозиторію
# =====================================================================
# `@($x)`, де $x тримає System.Collections.Generic.List[object],
# створений через New-Object, кидає ArgumentException "Argument types do
# not match" (PSToObjectArrayBinder) і в Windows PowerShell 5.1, і в
# PowerShell 7 — незалежно від вмісту списку, включно з порожнім.
# Тригер — PSObject-обгортка, яку дає вивід cmdlet-а New-Object; вона
# переживає присвоєння, аліас, return ,$list і передачу в параметр без
# типу або типу [object]. Параметр [object[]] чи [List[object]] обгортку
# знімає, .ToArray() і [object[]]-каст безпечні.
#
# Раніше цей клас тримався точковими виправленнями й коментарями
# ($probeGroupList, $generationResults, $emptyDirs, $model,
# $pendingByKey, Timings) і точковим guard-ом
# Archive/StepHistoryPayloadUsesToArrayNotArraySubexpression. PR #225
# знайшов ще три входження (stages в Archive і Health), яких точкові
# guard-и не бачили. Тут — одна перевірка по AST усіх PowerShell-файлів
# репозиторію (той самий перелік, що аналізує CI: Get-BRAVOAnalyzableFile).
#
# Ім'я змінної нормалізується через VariablePath.UserPath зі зрізанням
# префікса scope ($script:X і X — одна змінна), а не через DriveName:
# для $script:X DriveName порожній, і саме на цьому спроба загального
# guard-а в PR #225 дала 2192 хибні спрацювання. PSObject-обгортка
# переживає й зберігання списку у властивості чи елементі словника:
# @($group.Owners) і @($byKey[$k]) кидають так само. Властивість
# зіставляється за іменем лише в межах того самого файлу (між
# непов'язаними файлами збіг за іменем члена дає хибні спрацювання),
# елемент словника — за іменем змінної-словника з тим самим scope-правилом,
# що й для звичайної змінної.
#
# Після двох раундів review PR #259 детектор — не набір точкових
# патернів, а одна потокова модель: джерело -> scope -> присвоєння ->
# аліас -> властивість/елемент -> read-back -> прив'язка параметра ->
# пересилання -> аргумент виклику -> вихід функції, ітерована до нерухомої
# точки, і sink @(). Опис місць і правил — у коментарі функції нижче;
# рантайм-передумови моделі перевіряє GenericObjectListBinderPremisesHold.
& {
    function Find-BRAVOObjectListArraySubexpression {
        <#
            Повертає рядки "<Name>:<рядок>: <вираз> (<причина>; джерело
            <Name>:<рядок>)" для кожного @(<вираз>), де вираз тримає
            PSObject-обгорнутий List[object] з New-Object.
            -Source: об'єкти з властивостями Name і Text.

            Модель — одна потокова (dataflow) задача з нерухомою точкою:
            джерело -> правила переносу -> sink. Абстрактні місця:
              змінна       '<scope>|<ім'я>' у Sources свого файлу, де scope —
                           зсув визначення функції або '<script>'
                           ($global: — ще й спільна таблиця всіх файлів);
              параметр     те саме місце, що локальна змінна функції;
              ключ         рядковий ключ і властивість — одне місце: ім'я
                           в межах файлу (Members), $d['K'] і $d.K однакові;
              елемент      довільний індекс: '<scope>|[]<ім'я словника>',
                           для словника-властивості — Members '[]<член>';
              вихід        визначення функції: файл + зсув (FunctionOutputs) —
                           список серед емітованих об'єктів;
              значення     $( ... ) чи if/try/switch/цикл як права частина
                           присвоєння (NodeValues, ключ — сам вузол).
            Окремо від самого списку (вид L) модель знає вид W — масив з
            одним елементом-списком ($w = ,$list): @($w) безпечний, але
            емітований $w розгортається рівно в список.
            Значення виразу обчислює одна функція $getTaint: змінна (з
            динамічним scope, затіненням параметром і локальним
            присвоєнням), властивість і елемент (read-back), каст
            [object]/[psobject] (не знімає обгортку), виклик New-Object
            (тип — лише аргумент, прив'язаний до -TypeName, зокрема
            Microsoft.PowerShell.Utility\New-Object), виклик функції, чий
            вихід несе список, і значення $( ... )/оператора. Правила
            переносу (всі — "значення -> місце"): присвоєння (ліва частина з
            типом [object]/[psobject] розгортається, інший тип конвертує й
            обгортку знімає), ключ hashtable-літерала, значення параметра за
            замовчуванням, прив'язка аргументу виклику до параметра (іменна
            з префіксом і AliasAttribute, позиційна за рангом; аргумент —
            будь-який вираз, зокрема (New-Object ...) чи (Get-X)), і
            емісія: конвеєр, що реально потрапляє у вихід контейнера (тіла
            функції, $( ... ) чи присвоєного if/try/switch/циклу, а не в
            присвоєння, аргумент чи умову), передає далі виклик-команду без
            розгортання, а вираз — розгорнутим на один рівень (,$x, (,$x) і
            W-змінна дають список, голий $list — ні). Правила ітеруються,
            доки жодне місце не стає новим; тому ланцюги функцій,
            параметри-пересилання і read-back після зберігання сходяться
            без окремих проходів. [List[object]]::new() джерелом не є: без
            cmdlet-а обгортки немає, @() такий список не ламає.

            Прив'язка до параметрів іде і з конвеєра: попередній елемент
            (команда — цілим виходом, вираз — розгорнутим на один рівень) у
            параметр з ValueFromPipeline, і зі splatting @p: ключ, що за
            іменем, аліасом чи префіксом збігається з параметром, — місце
            ключа в Members (@{ K = ... }, $p['K'] = ..., $p.K = ...).
            Виклик резолвиться до визначень із власного файлу, а якщо там
            такої функції немає — до всіх однойменних (dot-source); вихід
            функції — місце самого визначення (файл + зсув). Статичні
            Set-Alias/New-Alias з рядковими -Name/-Value резолвляться до
            функції. $script:x і $global:x — різні місця; некваліфіковане
            читання бачить обидва. Ланцюгове $a = $b = <x> передає <x> далі
            (крім типізованої внутрішньої лівої частини); Write-Output
            -NoEnumerate <список> — емісія цілим, без -NoEnumerate — як
            емітований вираз; $w[...] з W-обгортки — сам список. Локальне
            присвоєння затіняє зовнішню змінну лише коли домінує над
            читанням (оператор блоку, що охоплює читання й завершився до
            нього); присвоєння в гілці чи циклі поруч — ні.

            Порядок виконання: читання $x у тому самому scope, доведено
            раніше за кожне присвоєння, що може забруднити його місце
            (жодне з них не в іншому блоці, не до читання, а над блоком до
            меж scope немає циклу, switch, trap чи скриптблок-виразу; $x не
            параметр), бачить значення до цих присвоєнь — домінуюче раніше
            присвоєння чи зовнішній scope. Що не доведено — позначається.
            Кардинальність: функція, чий end-блок до будь-якого можливого
            раннього виходу має два оператори, кожен з яких безумовно емітує
            рівно один об'єкт (рядок, число, hashtable-літерал, ,<x>; без
            перенаправлення), віддає масив: зібраний вихід ($v = Get-X,
            (Get-X)) — вид W, а не сам список; у конвеєр і в емісію далі
            (Get-X у тілі іншої функції) список іде окремим об'єктом, як і
            раніше. Гілки не рахуються: рання return в if лишає вихід
            позначеним.

            Чого модель свідомо НЕ моделює (оголошена межа guard-а):
              - порядок виконання поза доведеним випадком вище (читання
                після присвоєння в іншій гілці, у циклі, у вкладеній функції
                щодо зовнішньої змінної) — консервативно позначається;
                dot-source виклик (. Get-X), що присвоює змінні scope
                викликача, не моделюється;
              - splatting хештаблиці невідомого походження (ключі не зі
                статичних місць) і масиву (@args), $PSBoundParameters;
              - ValueFromPipelineByPropertyName і конвеєр через невідомі
                команди (Where-Object, ForEach-Object ...);
              - кількість виходів поза безумовними емісіями верхнього рівня
                (гілки, цикли, виклики інших команд) — вихід позначається як
                список (консервативно); значення, зібране з кількох виходів
                у параметр ((Get-X) як аргумент) чи в ланцюг $a = $b = Get-X,
                виду W не отримує;
              - список без New-Object, який обгортає інший cmdlet
                (Write-Output -NoEnumerate [List[object]]::new() тощо):
                джерелом є лише New-Object;
              - $using:, Set-Variable/Get-Variable, -OutVariable, члени
                класів, Invoke-Command, & $scriptblock, динамічні імена
                команд і аліаси з нерядковими аргументами.
        #>
        param([Parameter(Mandatory = $true)][object[]]$Source)

        # Продуктивність: guard розбирає весь репозиторій, тож помічники-
        # скриптблоки нижче викликаються через .InvokeReturnAsIs(...), а не
        # & $помічник: прив'язка через & у рази дорожча (у PS 5.1 guard
        # інакше займав хвилини). Змінні детектора помічники читають за
        # динамічним scope, як і з &.

        $listTypePattern = '^(System\.)?(Collections\.)?(Generic\.)?List\[(System\.)?Object\]$'
        # Тип, що не знімає PSObject-обгортку (параметр, ліва частина
        # присвоєння, каст): без типу, [object] або [psobject] у будь-якому
        # написанні простору імен, зокрема [System.Management.Automation.PSObject].
        $unsafeTypePattern = '^$|^(System\.)?Object$|^((System\.)?Management\.Automation\.|System\.)?PSObject$'
        # Параметри з автоматичного набору, що не беруть значення.
        $commonSwitchNames = @('verbose', 'debug', 'whatif', 'confirm')

        $getNormalizedName = {
            param([string]$UserPath)
            ($UserPath -replace '^(script|global|local|private|using):', '').ToLowerInvariant()
        }
        # 'script', 'global' або '' (некваліфіковане ім'я).
        $getScopeQualifier = {
            param($VariableNode)
            if ($VariableNode.VariablePath.UserPath -match '^(script|global):') { return $Matches[1].ToLowerInvariant() }
            return ''
        }
        $getScopeNode = {
            param($Node)
            $parentNode = $Node.Parent
            while ($null -ne $parentNode) {
                if ($parentNode -is [System.Management.Automation.Language.FunctionDefinitionAst]) { return $parentNode }
                $parentNode = $parentNode.Parent
            }
            return $null
        }
        $getScopeId = {
            param($Node)
            $scopeNode = $getScopeNode.InvokeReturnAsIs($Node)
            if ($null -eq $scopeNode) { return '<script>' }
            return [string]$scopeNode.Extent.StartOffset
        }
        $getFunctionParameters = {
            param($FunctionNode)
            $declaredParameters = @()
            if ($null -ne $FunctionNode.Body.ParamBlock) { $declaredParameters += @($FunctionNode.Body.ParamBlock.Parameters) }
            if ($null -ne $FunctionNode.Parameters) { $declaredParameters += @($FunctionNode.Parameters) }
            return ,$declaredParameters
        }
        $getParameterTypeName = {
            param($ParameterNode)
            foreach ($attribute in $ParameterNode.Attributes) {
                if ($attribute -is [System.Management.Automation.Language.TypeConstraintAst]) { return $attribute.TypeName.FullName }
            }
            return ''
        }
        # Ранги параметрів серед позиційних, у порядку $Parameters (0 —
        # перший позиційний аргумент), -1 — параметр не позиційний, -2 —
        # позицію статично не визначити (ParameterSetName, неконстантні
        # Position/PositionalBinding): тоді позиційний аргумент
        # зіставляється з параметром консервативно. PowerShell віддає
        # позиційні аргументи параметрам у порядку значень Position (це
        # порядок, а не абсолютний індекс); якщо Position не задано ніде —
        # у порядку оголошення без [switch].
        $getParameterRanks = {
            param($FunctionNode, $Parameters)
            $ranks = New-Object 'int[]' $Parameters.Count
            $unknownRanks = New-Object 'int[]' $Parameters.Count
            for ($index = 0; $index -lt $Parameters.Count; $index++) { $ranks[$index] = -1; $unknownRanks[$index] = -2 }
            $positionalBinding = $true
            if ($null -ne $FunctionNode.Body.ParamBlock) {
                foreach ($blockAttribute in $FunctionNode.Body.ParamBlock.Attributes) {
                    if ($blockAttribute.TypeName.Name -notmatch '^((System\.)?Management\.Automation\.)?CmdletBinding(Attribute)?$') { continue }
                    foreach ($namedArgument in $blockAttribute.NamedArguments) {
                        if ($namedArgument.ArgumentName -ne 'PositionalBinding') { continue }
                        if ($namedArgument.Argument -isnot [System.Management.Automation.Language.VariableExpressionAst]) { return ,$unknownRanks }
                        $bindingValue = $namedArgument.Argument.VariablePath.UserPath
                        if ($bindingValue -eq 'false') { $positionalBinding = $false } elseif ($bindingValue -ne 'true') { return ,$unknownRanks }
                    }
                }
            }
            $explicitPositions = @{}
            for ($index = 0; $index -lt $Parameters.Count; $index++) {
                foreach ($attribute in $Parameters[$index].Attributes) {
                    if ($attribute -isnot [System.Management.Automation.Language.AttributeAst] -or
                        $attribute.TypeName.Name -notmatch '^((System\.)?Management\.Automation\.)?Parameter(Attribute)?$') { continue }
                    foreach ($namedArgument in $attribute.NamedArguments) {
                        if ($namedArgument.ArgumentName -eq 'ParameterSetName') { return ,$unknownRanks }
                        if ($namedArgument.ArgumentName -ne 'Position') { continue }
                        if ($namedArgument.Argument -isnot [System.Management.Automation.Language.ConstantExpressionAst]) { return ,$unknownRanks }
                        $explicitPositions[$index] = [int]$namedArgument.Argument.Value
                    }
                }
            }
            if ($explicitPositions.Count -gt 0) {
                # Сортування за (Position, порядок оголошення).
                $ordered = @($explicitPositions.Keys | Sort-Object { $explicitPositions[$_] }, { $_ })
                for ($rank = 0; $rank -lt $ordered.Count; $rank++) { $ranks[$ordered[$rank]] = $rank }
            } elseif ($positionalBinding) {
                $rank = 0
                for ($index = 0; $index -lt $Parameters.Count; $index++) {
                    if (($getParameterTypeName.InvokeReturnAsIs($Parameters[$index])) -match '^((System\.)?Management\.Automation\.)?Switch(Parameter)?$') { continue }
                    $ranks[$index] = $rank
                    $rank++
                }
            }
            return ,$ranks
        }
        $unwrapExpression = {
            param($Node)
            $current = $Node
            while ($true) {
                if ($current -is [System.Management.Automation.Language.PipelineAst] -and
                    $current.PipelineElements.Count -eq 1 -and
                    $current.PipelineElements[0] -is [System.Management.Automation.Language.CommandExpressionAst]) {
                    $current = $current.PipelineElements[0].Expression
                    continue
                }
                if ($current -is [System.Management.Automation.Language.CommandExpressionAst]) { $current = $current.Expression; continue }
                if ($current -is [System.Management.Automation.Language.ParenExpressionAst]) { $current = $current.Pipeline; continue }
                # Ланцюгове присвоєння $a = $b = <x>: значення — те саме <x>,
                # якщо внутрішня ліва частина не конвертує його типом
                # ([object[]]$b = <x> дає масив).
                if ($current -is [System.Management.Automation.Language.AssignmentStatementAst]) {
                    $chainedLeft = $current.Left
                    while ($chainedLeft -is [System.Management.Automation.Language.AttributedExpressionAst]) {
                        if ($chainedLeft -is [System.Management.Automation.Language.ConvertExpressionAst] -and
                            $chainedLeft.Type.TypeName.FullName -notmatch $unsafeTypePattern) { return $current }
                        $chainedLeft = $chainedLeft.Child
                    }
                    $current = $current.Right
                    continue
                }
                return $current
            }
        }
        # Ім'я команди для порівняння з вбудованими cmdlet-ами: модульна
        # кваліфікація Microsoft.PowerShell.Utility\ знімається (той самий
        # cmdlet), будь-яка інша лишається. Для функцій репозиторію
        # кваліфікація знімається повністю.
        $getBuiltinName = {
            param($CommandNode)
            $commandName = $CommandNode.GetCommandName()
            if (-not $commandName) { return '' }
            return ($commandName.ToLowerInvariant() -replace '^microsoft\.powershell\.utility\\', '')
        }
        # Ключ функції для виклику: кваліфікація знімається, статичний
        # аліас (Set-Alias/New-Alias) резолвиться до функції.
        $getFunctionKey = {
            param($CommandNode)
            $commandName = $CommandNode.GetCommandName()
            if (-not $commandName) { return '' }
            $functionKey = $commandName.ToLowerInvariant() -replace '^.*\\', ''
            $aliasHops = 0
            while (-not $definitions.ContainsKey($functionKey) -and $commandAliases.ContainsKey($functionKey) -and $aliasHops -lt 8) {
                $functionKey = $commandAliases[$functionKey]
                $aliasHops++
            }
            return $functionKey
        }
        # Визначення, до яких резолвиться виклик: однойменні з того самого
        # файлу, а якщо там їх немає — усі однойменні (dot-source).
        $resolveDefinitions = {
            param($Unit, [string]$FunctionKey)
            $localKey = $Unit.Name + '|' + $FunctionKey
            if ($localDefinitions.ContainsKey($localKey)) { return ,$localDefinitions[$localKey] }
            if ($definitions.ContainsKey($FunctionKey)) { return ,$definitions[$FunctionKey] }
            return ,@()
        }
        # Статичний Set-Alias/New-Alias: рядкові -Name і -Value (іменні або
        # позиційні 0/1) -> @(ім'я, ціль), інакше $null.
        $getAliasDeclaration = {
            param($CommandNode)
            $elements = $CommandNode.CommandElements
            $aliasName = $null
            $aliasValue = $null
            $positionalValues = @()
            for ($elementIndex = 1; $elementIndex -lt $elements.Count; $elementIndex++) {
                $element = $elements[$elementIndex]
                if ($element -is [System.Management.Automation.Language.CommandParameterAst]) {
                    $parameterName = $element.ParameterName.ToLowerInvariant()
                    $isSwitch = ($parameterName.Length -gt 0 -and ('passthru'.StartsWith($parameterName) -or 'force'.StartsWith($parameterName) -or
                            'whatif'.StartsWith($parameterName) -or 'confirm'.StartsWith($parameterName) -or 'verbose'.StartsWith($parameterName) -or 'debug'.StartsWith($parameterName)))
                    $value = $element.Argument
                    if ($null -eq $value -and -not $isSwitch -and $elementIndex + 1 -lt $elements.Count -and
                        $elements[$elementIndex + 1] -isnot [System.Management.Automation.Language.CommandParameterAst]) {
                        $elementIndex++
                        $value = $elements[$elementIndex]
                    }
                    if ($parameterName.Length -gt 0 -and 'name'.StartsWith($parameterName)) { $aliasName = $value }
                    elseif ($parameterName.Length -gt 1 -and 'value'.StartsWith($parameterName)) { $aliasValue = $value }
                } else {
                    $positionalValues += $element
                }
            }
            $positionalIndex = 0
            if ($null -eq $aliasName -and $positionalIndex -lt $positionalValues.Count) { $aliasName = $positionalValues[$positionalIndex]; $positionalIndex++ }
            if ($null -eq $aliasValue -and $positionalIndex -lt $positionalValues.Count) { $aliasValue = $positionalValues[$positionalIndex] }
            if ($aliasName -isnot [System.Management.Automation.Language.StringConstantExpressionAst] -or
                $aliasValue -isnot [System.Management.Automation.Language.StringConstantExpressionAst]) { return $null }
            return ,@($aliasName.Value.ToLowerInvariant(), ($aliasValue.Value.ToLowerInvariant() -replace '^.*\\', ''))
        }
        # Значення, прив'язане до -TypeName у New-Object: іменний -TypeName
        # (будь-який однозначний префікс, -TypeName:<x>) має перевагу над
        # позиційним; інакше перший позиційний аргумент. Значення інших
        # параметрів (-ArgumentList, -Property, -ComObject) типом не є.
        $getNewObjectTypeName = {
            param($CommandNode)
            $elements = $CommandNode.CommandElements
            $firstPositional = $null
            for ($elementIndex = 1; $elementIndex -lt $elements.Count; $elementIndex++) {
                $element = $elements[$elementIndex]
                if ($element -is [System.Management.Automation.Language.CommandParameterAst]) {
                    $parameterName = $element.ParameterName.ToLowerInvariant()
                    $isSwitch = ($parameterName.Length -gt 0 -and ('strict'.StartsWith($parameterName) -or 'verbose'.StartsWith($parameterName) -or 'debug'.StartsWith($parameterName)))
                    $value = $element.Argument
                    if ($null -eq $value -and -not $isSwitch -and $elementIndex + 1 -lt $elements.Count -and
                        $elements[$elementIndex + 1] -isnot [System.Management.Automation.Language.CommandParameterAst]) {
                        $elementIndex++
                        $value = $elements[$elementIndex]
                    }
                    if ($parameterName.Length -gt 0 -and 'typename'.StartsWith($parameterName)) {
                        if ($value -is [System.Management.Automation.Language.StringConstantExpressionAst]) { return $value.Value }
                        return ''
                    }
                } elseif ($null -eq $firstPositional) {
                    $firstPositional = $element
                }
            }
            if ($firstPositional -is [System.Management.Automation.Language.StringConstantExpressionAst]) { return $firstPositional.Value }
            return ''
        }

        $units = New-Object System.Collections.Generic.List[object]
        $globalSources = @{}
        $functionOutputs = @{}
        $definitions = @{}
        $localDefinitions = @{}
        # Імена змінних, яким десь присвоєно ,<x> (кандидати виду W).
        $wrapperCandidates = @{}
        # Імена функцій, end-блок яких має >= 2 оператори верхнього рівня
        # виду $isDefiniteEmission без перевірки виходів і перенаправлень
        # (надмножина Multi; дешевий відсів правил виду W для $v = Get-X).
        $multiCandidates = @{}
        $commandAliases = @{}
        # Імена, що хоч десь стали джерелом: швидкий відсів читань змінних.
        $taintedNames = @{}

        # Порядок виконання (sound kill): читання $x у scope S бачить власне
        # місце S лише після присвоєння. Місце пропускається, коли доведено
        # все: $x не параметр S; кожне присвоєння, що пише це місце, — оператор
        # того самого блоку, що й оператор читання, і починається після його
        # кінця; між блоком і S немає циклу, switch, trap чи скриптблок-виразу
        # (там оператор читання може виконатися вдруге, вже після запису).
        # Будь-що недоведене — місце лишається (fail-closed). Записи через
        # параметр і $script:x з функції цій умові не відповідають за
        # побудовою.
        $isReadBeforeWriters = {
            param($Unit, $Node, [string]$ScopeKey, $ScopeNode)
            $cacheKey = [string]$Node.Extent.StartOffset + '|' + $ScopeKey
            if ($Unit.ReadOrder.ContainsKey($cacheKey)) { return $Unit.ReadOrder[$cacheKey] }
            $provenBefore = $false
            $writerStatements = $Unit.Writers[$ScopeKey]
            $variableName = ($ScopeKey.Substring($ScopeKey.IndexOf('|') + 1)) -replace '^(#|\[\])', ''
            $parameterNames = if ($null -eq $ScopeNode) { $Unit.ScriptParameters } else { $Unit.ParameterNames[[string]$ScopeNode.Extent.StartOffset] }
            if ($null -ne $writerStatements -and -not ($null -ne $parameterNames -and $parameterNames.ContainsKey($variableName))) {
                $readStatement = $Node
                while ($null -ne $readStatement.Parent -and
                    $readStatement.Parent -isnot [System.Management.Automation.Language.StatementBlockAst] -and
                    $readStatement.Parent -isnot [System.Management.Automation.Language.NamedBlockAst]) { $readStatement = $readStatement.Parent }
                $readBlock = $readStatement.Parent
                if ($null -ne $readBlock) {
                    $provenBefore = $true
                    $ancestor = $readBlock.Parent
                    while ($null -ne $ancestor -and -not [object]::ReferenceEquals($ancestor, $ScopeNode)) {
                        if ($ancestor -is [System.Management.Automation.Language.LoopStatementAst] -or
                            $ancestor -is [System.Management.Automation.Language.SwitchStatementAst] -or
                            $ancestor -is [System.Management.Automation.Language.TrapStatementAst] -or
                            $ancestor -is [System.Management.Automation.Language.ScriptBlockExpressionAst] -or
                            $ancestor -is [System.Management.Automation.Language.FunctionDefinitionAst]) { $provenBefore = $false; break }
                        $ancestor = $ancestor.Parent
                    }
                    if ($provenBefore) {
                        foreach ($writerStatement in $writerStatements) {
                            if (-not [object]::ReferenceEquals($writerStatement.Parent, $readBlock) -or
                                $writerStatement.Extent.StartOffset -lt $readStatement.Extent.EndOffset) { $provenBefore = $false; break }
                        }
                    }
                }
            }
            $Unit.ReadOrder[$cacheKey] = $provenBefore
            return $provenBefore
        }
        # Оператор, що на будь-якому шляху емітує рівно один об'єкт:
        # конвеєр-вираз без перенаправлення з рядка, числа, hashtable-
        # літерала чи ,<x> (один елемент, навіть $null).
        $isDefiniteEmission = {
            param($Node)
            if ($Node -isnot [System.Management.Automation.Language.PipelineAst] -or $Node.PipelineElements.Count -ne 1) { return $false }
            $element = $Node.PipelineElements[0]
            if ($element -isnot [System.Management.Automation.Language.CommandExpressionAst] -or $element.Redirections.Count -gt 0) { return $false }
            $emitted = $element.Expression
            return ($emitted -is [System.Management.Automation.Language.ConstantExpressionAst] -or
                $emitted -is [System.Management.Automation.Language.ExpandableStringExpressionAst] -or
                $emitted -is [System.Management.Automation.Language.HashtableAst] -or
                ($emitted -is [System.Management.Automation.Language.ArrayLiteralAst] -and $emitted.Elements.Count -eq 1))
        }
        # Кардинальність виходу: функція, чий end-блок до будь-якого
        # можливого раннього виходу (return/exit/break/continue усередині
        # оператора) містить щонайменше два оператори $isDefiniteEmission,
        # на кожному шляху віддає >= 2 об'єкти — зібраний вихід є масивом.
        # Інші блоки й гілки лише додають об'єкти. Гілки не рахуються.
        $isMultiOutput = {
            param($FunctionNode)
            if ($FunctionNode.IsFilter -or $null -eq $FunctionNode.Body.EndBlock) { return $false }
            $emissionCount = 0
            foreach ($statement in $FunctionNode.Body.EndBlock.Statements) {
                $isReturn = $statement -is [System.Management.Automation.Language.ReturnStatementAst]
                $emittedNode = if ($isReturn) { $statement.Pipeline } else { $statement }
                if ($isDefiniteEmission.InvokeReturnAsIs($emittedNode)) {
                    $emissionCount++
                    if ($emissionCount -ge 2) { return $true }
                }
                if ($isReturn -or $null -ne $statement.Find({
                            $args[0] -is [System.Management.Automation.Language.ReturnStatementAst] -or
                            $args[0] -is [System.Management.Automation.Language.ExitStatementAst] -or
                            $args[0] -is [System.Management.Automation.Language.BreakStatementAst] -or
                            $args[0] -is [System.Management.Automation.Language.ContinueStatementAst]
                        }, $true)) { return $false }
            }
            return $false
        }
        # Змінна в місці читання: ланцюг охоплюючих функцій від найближчої
        # (T010: вкладені функції обгортки Invoke-BRAVO<X> читають її
        # змінні за динамічним scope), далі '<script>' файлу і спільна
        # таблиця $global:. Параметр функції — її локальна змінна: його
        # місце перевіряється першим, а незабруднений параметр затіняє
        # зовнішню змінну. Так само затіняє локальне присвоєння без
        # префікса scope, що завершилось до місця читання. Читання з
        # префіксом $script:/$global: функції пропускає й бачить лише своє
        # місце: $script:x — '<script>' файлу, $global:x — спільну таблицю.
        # Власне місце найближчого scope пропускається, якщо читання
        # доведено передує кожному присвоєнню, що може його забруднити
        # ($isReadBeforeWriters): тоді читається те, що було до них, —
        # домінуюче раніше присвоєння або зовнішній scope.
        $resolveVariable = {
            param($Unit, $Node, [string]$NormalizedName, [string]$Qualifier)
            $innermostScope = $true
            if ($Qualifier -eq '') {
                $parentNode = $Node.Parent
                while ($null -ne $parentNode) {
                    if ($parentNode -is [System.Management.Automation.Language.FunctionDefinitionAst]) {
                        $scopeKey = [string]$parentNode.Extent.StartOffset + '|' + $NormalizedName
                        if ($Unit.Sources.ContainsKey($scopeKey) -and
                            -not ($innermostScope -and ($isReadBeforeWriters.InvokeReturnAsIs($Unit, $Node, $scopeKey, $parentNode)))) { return $Unit.Sources[$scopeKey] }
                        $parameterNames = $Unit.ParameterNames[[string]$parentNode.Extent.StartOffset]
                        if ($null -ne $parameterNames -and $parameterNames.ContainsKey($NormalizedName)) { return $null }
                        if ($Unit.LocalAssignments.ContainsKey($scopeKey)) {
                            foreach ($shadowAssignment in $Unit.LocalAssignments[$scopeKey]) {
                                if ($shadowAssignment.End -le $Node.Extent.StartOffset -and
                                    $shadowAssignment.BlockStart -le $Node.Extent.StartOffset -and $Node.Extent.EndOffset -le $shadowAssignment.BlockEnd) { return $null }
                            }
                        }
                        $innermostScope = $false
                    }
                    $parentNode = $parentNode.Parent
                }
            }
            if ($Qualifier -ne 'global' -and $Unit.Sources.ContainsKey('<script>|' + $NormalizedName) -and
                -not ($Qualifier -eq '' -and $innermostScope -and ($isReadBeforeWriters.InvokeReturnAsIs($Unit, $Node, ('<script>|' + $NormalizedName), $null)))) { return $Unit.Sources['<script>|' + $NormalizedName] }
            if ($Qualifier -ne 'script' -and $globalSources.ContainsKey($NormalizedName)) { return $globalSources[$NormalizedName] }
            return $null
        }
        # Ключ вузла-значення ($( ... ) чи присвоєний оператор) у NodeValues.
        $getNodeKey = {
            param($Node)
            return ([string]$Node.Extent.StartOffset + '|' + [string]$Node.Extent.EndOffset + '|' + $Node.GetType().Name)
        }
        # Рядковий ключ індексу $x['K'] — те саме місце, що $x.K.
        $getConstantIndexKey = {
            param($IndexNode)
            if ($IndexNode.Index -is [System.Management.Automation.Language.StringConstantExpressionAst]) { return $IndexNode.Index.Value.ToLowerInvariant() }
            return $null
        }
        $isValueStatement = {
            param($Node)
            return ($Node -is [System.Management.Automation.Language.SubExpressionAst] -or
                $Node -is [System.Management.Automation.Language.IfStatementAst] -or
                $Node -is [System.Management.Automation.Language.TryStatementAst] -or
                $Node -is [System.Management.Automation.Language.SwitchStatementAst] -or
                $Node -is [System.Management.Automation.Language.LoopStatementAst])
        }
        # Джерело, яке несе значення виразу (вид L — сам список), або $null.
        $getTaint = {
            param($Unit, $Node)
            $valueNode = $unwrapExpression.InvokeReturnAsIs($Node)
            if ($valueNode -is [System.Management.Automation.Language.VariableExpressionAst]) {
                $valueName = $getNormalizedName.InvokeReturnAsIs($valueNode.VariablePath.UserPath)
                if (-not $taintedNames.ContainsKey($valueName)) { return $null }
                return ($resolveVariable.InvokeReturnAsIs($Unit, $valueNode, $valueName, ($getScopeQualifier.InvokeReturnAsIs($valueNode))))
            }
            if ($valueNode -is [System.Management.Automation.Language.InvokeMemberExpressionAst]) { return $null }
            if ($valueNode -is [System.Management.Automation.Language.MemberExpressionAst]) {
                if ($valueNode.Static -or $valueNode.Member -isnot [System.Management.Automation.Language.StringConstantExpressionAst]) { return $null }
                return $Unit.Members[$valueNode.Member.Value.ToLowerInvariant()]
            }
            if ($valueNode -is [System.Management.Automation.Language.IndexExpressionAst]) {
                $indexKey = $getConstantIndexKey.InvokeReturnAsIs($valueNode)
                if ($null -ne $indexKey -and $Unit.Members.ContainsKey($indexKey)) { return $Unit.Members[$indexKey] }
                $indexTarget = $valueNode.Target
                if ($indexTarget -is [System.Management.Automation.Language.VariableExpressionAst]) {
                    # Елемент W-обгортки ($w = ,$list; $w[0]) — сам список.
                    $wrapperName = '#' + ($getNormalizedName.InvokeReturnAsIs($indexTarget.VariablePath.UserPath))
                    if ($taintedNames.ContainsKey($wrapperName)) {
                        $wrapperOrigin = $resolveVariable.InvokeReturnAsIs($Unit, $valueNode, $wrapperName, ($getScopeQualifier.InvokeReturnAsIs($indexTarget)))
                        if ($null -ne $wrapperOrigin) { return $wrapperOrigin }
                    }
                    $valueName = '[]' + ($getNormalizedName.InvokeReturnAsIs($indexTarget.VariablePath.UserPath))
                    if (-not $taintedNames.ContainsKey($valueName)) { return $null }
                    return ($resolveVariable.InvokeReturnAsIs($Unit, $valueNode, $valueName, ($getScopeQualifier.InvokeReturnAsIs($indexTarget))))
                }
                if ($indexTarget -is [System.Management.Automation.Language.MemberExpressionAst] -and
                    $indexTarget -isnot [System.Management.Automation.Language.InvokeMemberExpressionAst] -and
                    -not $indexTarget.Static -and $indexTarget.Member -is [System.Management.Automation.Language.StringConstantExpressionAst]) {
                    return $Unit.Members['[]' + $indexTarget.Member.Value.ToLowerInvariant()]
                }
                return $null
            }
            if ($valueNode -is [System.Management.Automation.Language.ConvertExpressionAst]) {
                if ($valueNode.Type.TypeName.FullName -notmatch $unsafeTypePattern) { return $null }
                return ($getTaint.InvokeReturnAsIs($Unit, $valueNode.Child))
            }
            if ($isValueStatement.InvokeReturnAsIs($valueNode)) { return $Unit.NodeValues[($getNodeKey.InvokeReturnAsIs($valueNode))] }
            if ($valueNode -is [System.Management.Automation.Language.PipelineAst]) {
                # Значення конвеєра — вихід останньої команди.
                $lastElement = $valueNode.PipelineElements[$valueNode.PipelineElements.Count - 1]
                if ($lastElement -is [System.Management.Automation.Language.CommandAst]) { return ($getCommandTaint.InvokeReturnAsIs($Unit, $lastElement, 'collected')) }
            }
            return $null
        }
        # Вихід команди: New-Object List[object] або виклик функції, вихід
        # визначення якої несе список. -Shape: 'stream' — список серед
        # емітованих об'єктів (конвеєр, емісія далі); 'collected' — зібране
        # значення є самим списком (визначення з Multi пропускаються: там
        # масив); 'wrapper' — зібране значення є масивом із цим списком
        # (лише визначення з Multi).
        $getCommandTaint = {
            param($Unit, $CommandNode, [string]$Shape = 'stream')
            $builtinName = $getBuiltinName.InvokeReturnAsIs($CommandNode)
            if ($Shape -eq 'wrapper' -and ($builtinName -eq 'new-object' -or $builtinName -eq 'write-output')) { return $null }
            if ($builtinName -eq 'new-object') {
                if (($getNewObjectTypeName.InvokeReturnAsIs($CommandNode)) -match $listTypePattern) { return ($Unit.Name + ':' + $CommandNode.Extent.StartLineNumber) }
                return $null
            }
            if ($builtinName -eq 'write-output') {
                # Write-Output -NoEnumerate <L> передає список цілим; без
                # -NoEnumerate значення розгортається, як емітований вираз.
                $noEnumerate = $false
                $valueNodes = @()
                $elements = $CommandNode.CommandElements
                for ($elementIndex = 1; $elementIndex -lt $elements.Count; $elementIndex++) {
                    $element = $elements[$elementIndex]
                    if ($element -is [System.Management.Automation.Language.CommandParameterAst]) {
                        $parameterName = $element.ParameterName.ToLowerInvariant()
                        if ($parameterName.Length -gt 0 -and 'noenumerate'.StartsWith($parameterName)) { $noEnumerate = $true; continue }
                        if ($parameterName.Length -gt 2 -and 'inputobject'.StartsWith($parameterName)) {
                            if ($null -ne $element.Argument) { $valueNodes += $element.Argument }
                            elseif ($elementIndex + 1 -lt $elements.Count) { $elementIndex++; $valueNodes += $elements[$elementIndex] }
                        }
                        continue
                    }
                    $valueNodes += $element
                }
                foreach ($valueNode in $valueNodes) {
                    $valueOrigin = if ($noEnumerate) { $getTaint.InvokeReturnAsIs($Unit, $valueNode) } else { $getWrapped.InvokeReturnAsIs($Unit, $valueNode) }
                    if ($null -ne $valueOrigin) { return $valueOrigin }
                }
                return $null
            }
            foreach ($definition in ($resolveDefinitions.InvokeReturnAsIs($Unit, ($getFunctionKey.InvokeReturnAsIs($CommandNode))))) {
                if (-not $functionOutputs.ContainsKey($definition.OutputKey)) { continue }
                if ($Shape -ne 'stream') {
                    # Multi обчислюється ліниво: лише для визначень, чий
                    # вихід уже несе список.
                    if ($null -eq $definition.Multi) { $definition.Multi = $isMultiOutput.InvokeReturnAsIs($definition.Node) }
                    if (($Shape -eq 'collected') -eq $definition.Multi) { continue }
                }
                return $functionOutputs[$definition.OutputKey]
            }
            return $null
        }
        $canCarryCommand = {
            param($CommandNode)
            $builtinName = $getBuiltinName.InvokeReturnAsIs($CommandNode)
            return ($builtinName -eq 'new-object' -or $builtinName -eq 'write-output' -or $definitions.ContainsKey(($getFunctionKey.InvokeReturnAsIs($CommandNode))))
        }
        # Значення виразу після розгортання на один рівень (так його
        # емітує конвеєр-вираз): ,<L> і (,<L>) дають список, W-змінна
        # ($w = ,$list) — теж; голий список розгортається в елементи;
        # зібраний вихід функції з Multi — масив, елемент якого список.
        $getWrapped = {
            param($Unit, $Node)
            $valueNode = $unwrapExpression.InvokeReturnAsIs($Node)
            if ($valueNode -is [System.Management.Automation.Language.PipelineAst]) {
                $lastElement = $valueNode.PipelineElements[$valueNode.PipelineElements.Count - 1]
                if ($lastElement -is [System.Management.Automation.Language.CommandAst]) { return ($getCommandTaint.InvokeReturnAsIs($Unit, $lastElement, 'wrapper')) }
                return $null
            }
            if ($valueNode -is [System.Management.Automation.Language.ArrayLiteralAst]) {
                if ($valueNode.Elements.Count -ne 1) { return $null }
                return ($getTaint.InvokeReturnAsIs($Unit, $valueNode.Elements[0]))
            }
            if ($valueNode -is [System.Management.Automation.Language.VariableExpressionAst]) {
                $valueName = '#' + ($getNormalizedName.InvokeReturnAsIs($valueNode.VariablePath.UserPath))
                if (-not $taintedNames.ContainsKey($valueName)) { return $null }
                return ($resolveVariable.InvokeReturnAsIs($Unit, $valueNode, $valueName, ($getScopeQualifier.InvokeReturnAsIs($valueNode))))
            }
            return $null
        }
        # Статичний відсів: чи може вираз узагалі нести джерело.
        $canCarry = {
            param($Node, [string]$Mode)
            if ($Mode -eq 'key') { return $true }
            if ($Mode -eq 'stream') { return ($canCarryCommand.InvokeReturnAsIs($Node)) }
            if ($Mode -eq 'upstream') {
                if ($Node -is [System.Management.Automation.Language.CommandAst]) { return ($canCarryCommand.InvokeReturnAsIs($Node)) }
                if ($Node -is [System.Management.Automation.Language.CommandExpressionAst]) { return ($canCarry.InvokeReturnAsIs($Node.Expression, 'wrapped')) }
                return $false
            }
            $valueNode = $unwrapExpression.InvokeReturnAsIs($Node)
            if ($Mode -eq 'wrapped') {
                if ($valueNode -is [System.Management.Automation.Language.PipelineAst]) {
                    $lastElement = $valueNode.PipelineElements[$valueNode.PipelineElements.Count - 1]
                    return ($lastElement -is [System.Management.Automation.Language.CommandAst] -and ($canCarryCommand.InvokeReturnAsIs($lastElement)))
                }
                return (($valueNode -is [System.Management.Automation.Language.ArrayLiteralAst] -and $valueNode.Elements.Count -eq 1) -or
                    $valueNode -is [System.Management.Automation.Language.VariableExpressionAst])
            }
            if ($valueNode -is [System.Management.Automation.Language.ConvertExpressionAst]) {
                return ($valueNode.Type.TypeName.FullName -match $unsafeTypePattern -and ($canCarry.InvokeReturnAsIs($valueNode.Child, 'taint')))
            }
            if ($valueNode -is [System.Management.Automation.Language.PipelineAst]) {
                $lastElement = $valueNode.PipelineElements[$valueNode.PipelineElements.Count - 1]
                return ($lastElement -is [System.Management.Automation.Language.CommandAst] -and ($canCarryCommand.InvokeReturnAsIs($lastElement)))
            }
            return ($valueNode -is [System.Management.Automation.Language.VariableExpressionAst] -or
                $valueNode -is [System.Management.Automation.Language.MemberExpressionAst] -or
                $valueNode -is [System.Management.Automation.Language.IndexExpressionAst] -or
                ($isValueStatement.InvokeReturnAsIs($valueNode)))
        }
        # Ліва частина присвоєння як місця: змінна, елемент словника чи
        # властивість. Каст [object]/[psobject] розгортається, інший тип
        # ([object[]], [List[object]], [string] ...) конвертує значення й
        # обгортку знімає — місця немає. Рядковий індекс $x['K'] — місце
        # ключа 'k' (як $x.K) і водночас місце довільного елемента $x[...];
        # словник-властивість $o.P[...] — місце '[]p' у Members. -Wrapped:
        # місце виду W ($w = ,$list) — лише для змінної.
        $getAssignmentPlaces = {
            param($Unit, $Assignment, [bool]$Wrapped)
            $left = $Assignment.Left
            while ($left -is [System.Management.Automation.Language.AttributedExpressionAst]) {
                if ($left -is [System.Management.Automation.Language.ConvertExpressionAst] -and
                    $left.Type.TypeName.FullName -notmatch $unsafeTypePattern) { return ,@() }
                $left = $left.Child
            }
            $places = @()
            $targetPath = $null
            if ($left -is [System.Management.Automation.Language.VariableExpressionAst]) {
                $targetPath = $left.VariablePath.UserPath
                $placeName = $getNormalizedName.InvokeReturnAsIs($targetPath)
                if ($Wrapped) { $placeName = '#' + $placeName }
            } elseif ($Wrapped) {
                return ,@()
            } elseif ($left -is [System.Management.Automation.Language.IndexExpressionAst]) {
                $indexKey = $getConstantIndexKey.InvokeReturnAsIs($left)
                if ($null -ne $indexKey) { $places += [pscustomobject]@{ Table = $Unit.Members; Key = $indexKey; Name = $null } }
                if ($left.Target -is [System.Management.Automation.Language.VariableExpressionAst]) {
                    $targetPath = $left.Target.VariablePath.UserPath
                    $placeName = '[]' + ($getNormalizedName.InvokeReturnAsIs($targetPath))
                } elseif ($left.Target -is [System.Management.Automation.Language.MemberExpressionAst] -and
                    $left.Target -isnot [System.Management.Automation.Language.InvokeMemberExpressionAst] -and
                    -not $left.Target.Static -and $left.Target.Member -is [System.Management.Automation.Language.StringConstantExpressionAst]) {
                    $places += [pscustomobject]@{ Table = $Unit.Members; Key = ('[]' + $left.Target.Member.Value.ToLowerInvariant()); Name = $null }
                }
            } elseif ($left -is [System.Management.Automation.Language.MemberExpressionAst] -and
                -not $left.Static -and $left.Member -is [System.Management.Automation.Language.StringConstantExpressionAst]) {
                $places += [pscustomobject]@{ Table = $Unit.Members; Key = $left.Member.Value.ToLowerInvariant(); Name = $null }
            }
            if ($null -ne $targetPath) {
                if ($targetPath -match '^global:') {
                    $places += [pscustomobject]@{ Table = $globalSources; Key = $placeName; Name = $placeName }
                } else {
                    $placeScope = if ($targetPath -match '^script:') { '<script>' } else { $getScopeId.InvokeReturnAsIs($Assignment) }
                    $places += [pscustomobject]@{ Table = $Unit.Sources; Key = ($placeScope + '|' + $placeName); Name = $placeName }
                }
            }
            return ,$places
        }
        # Місце, у яке реально потрапляє вихід конвеєра: сам він — оператор
        # блоку чи return, а над ним лише оператори керування (if/цикл/try/
        # switch/trap) до найближчого контейнера виходу: тіла функції
        # (FunctionOutputs), $( ... ) чи if/try/switch/циклу, що сам є
        # правою частиною присвоєння (NodeValues). Присвоєння, аргумент,
        # умова, (...) чи скриптблок-вираз вихід не формують.
        $getEmissionPlace = {
            param($Unit, $Pipeline)
            $parentNode = $Pipeline.Parent
            if ($parentNode -isnot [System.Management.Automation.Language.StatementBlockAst] -and
                $parentNode -isnot [System.Management.Automation.Language.NamedBlockAst] -and
                $parentNode -isnot [System.Management.Automation.Language.ReturnStatementAst]) { return $null }
            while ($null -ne $parentNode) {
                if ($parentNode -is [System.Management.Automation.Language.ScriptBlockAst]) {
                    if ($parentNode.Parent -is [System.Management.Automation.Language.FunctionDefinitionAst]) {
                        return [pscustomobject]@{ Table = $functionOutputs; Key = ($Unit.Name + '|' + [string]$parentNode.Parent.Extent.StartOffset); Name = $null }
                    }
                    return $null
                }
                if ($parentNode -is [System.Management.Automation.Language.SubExpressionAst] -or
                    (($isValueStatement.InvokeReturnAsIs($parentNode)) -and $parentNode.Parent -is [System.Management.Automation.Language.AssignmentStatementAst])) {
                    return [pscustomobject]@{ Table = $Unit.NodeValues; Key = ($getNodeKey.InvokeReturnAsIs($parentNode)); Name = $null }
                }
                if ($parentNode -isnot [System.Management.Automation.Language.StatementBlockAst] -and
                    $parentNode -isnot [System.Management.Automation.Language.NamedBlockAst] -and
                    $parentNode -isnot [System.Management.Automation.Language.ReturnStatementAst] -and
                    $parentNode -isnot [System.Management.Automation.Language.IfStatementAst] -and
                    $parentNode -isnot [System.Management.Automation.Language.LoopStatementAst] -and
                    $parentNode -isnot [System.Management.Automation.Language.TryStatementAst] -and
                    $parentNode -isnot [System.Management.Automation.Language.CatchClauseAst] -and
                    $parentNode -isnot [System.Management.Automation.Language.SwitchStatementAst] -and
                    $parentNode -isnot [System.Management.Automation.Language.TrapStatementAst]) { return $null }
                $parentNode = $parentNode.Parent
            }
            return $null
        }
        # Параметри визначення, до яких прив'язується -<Name>: точний збіг
        # імені чи AliasAttribute має перевагу; інакше всі, для яких Name —
        # префікс імені чи аліасу (неоднозначний префікс PowerShell
        # відхиляє, тож консервативно — усі).
        $matchNamedParameter = {
            param($Definition, [string]$Name)
            if ($Definition.ByName.ContainsKey($Name)) { return ,@($Definition.ByName[$Name]) }
            $prefixMatches = @()
            foreach ($candidateName in $Definition.ByName.Keys) {
                if ($candidateName.StartsWith($Name)) { $prefixMatches += $Definition.ByName[$candidateName] }
            }
            return ,$prefixMatches
        }

        # Крок 1: розбір, вузли, визначення функцій з метаданими параметрів,
        # локальні присвоєння для затінення.
        $unitNodePredicate = Get-BRAVOSelfTestAstTypePredicate -Type @(
            [System.Management.Automation.Language.AssignmentStatementAst],
            [System.Management.Automation.Language.CommandAst],
            [System.Management.Automation.Language.CommandExpressionAst],
            [System.Management.Automation.Language.ArrayExpressionAst],
            [System.Management.Automation.Language.HashtableAst],
            [System.Management.Automation.Language.FunctionDefinitionAst])
        foreach ($sourceItem in $Source) {
            # Файл репозиторію (є Path) уже розібрано кешем прогону — беремо
            # його AST, але лише якщо текст кореня цього AST ТОЧНО (ordinal)
            # дорівнює переданому Text: тоді це той самий розбір того самого
            # тексту (Extent.File аналізатор не читає). Інакше, як і для
            # рядкових фікстур, — ParseInput.
            $unitAst = $null
            if ($null -ne $sourceItem.PSObject.Properties['Path']) {
                $cachedUnitAst = Get-BRAVOSelfTestParsedFileAst -Path ([string]$sourceItem.Path)
                if ([string]::Equals($cachedUnitAst.Extent.Text, [string]$sourceItem.Text, [StringComparison]::Ordinal)) {
                    $unitAst = $cachedUnitAst
                }
            }
            if ($null -eq $unitAst) {
                $unitAst = [System.Management.Automation.Language.Parser]::ParseInput([string]$sourceItem.Text, [ref]$null, [ref]$null)
            }
            # Предикат скомпільовано один раз (Get-BRAVOSelfTestAstTypePredicate):
            # scriptblock на кожному вузлі AST був основною вартістю обходу.
            $unitNodes = @($unitAst.FindAll($unitNodePredicate, $true))
            $unit = [pscustomobject]@{
                Name             = [string]$sourceItem.Name
                Sources          = @{}
                Members          = @{}
                LocalAssignments = @{}
                ParameterNames   = @{}
                NodeValues       = @{}
                Writers          = @{}
                ReadOrder        = @{}
                ScriptParameters = @{}
                Assignments      = New-Object System.Collections.Generic.List[object]
                Hashtables       = New-Object System.Collections.Generic.List[object]
                Expressions      = New-Object System.Collections.Generic.List[object]
                ArrayExpressions = New-Object System.Collections.Generic.List[object]
                Commands         = New-Object System.Collections.Generic.List[object]
            }
            [void]$units.Add($unit)
            if ($null -ne $unitAst.ParamBlock) {
                foreach ($scriptParameter in $unitAst.ParamBlock.Parameters) { $unit.ScriptParameters[($getNormalizedName.InvokeReturnAsIs($scriptParameter.Name.VariablePath.UserPath))] = $true }
            }
            foreach ($node in $unitNodes) {
                if ($node -is [System.Management.Automation.Language.FunctionDefinitionAst]) {
                    $scopeId = [string]$node.Extent.StartOffset
                    $parameterRecords = @()
                    $nameSet = @{}
                    $declaredParameters = $getFunctionParameters.InvokeReturnAsIs($node)
                    $parameterRanks = $getParameterRanks.InvokeReturnAsIs($node, $declaredParameters)
                    $parameterIndex = -1
                    foreach ($parameterNode in $declaredParameters) {
                        $parameterIndex++
                        $parameterName = $getNormalizedName.InvokeReturnAsIs($parameterNode.Name.VariablePath.UserPath)
                        $nameSet[$parameterName] = $true
                        $aliases = @()
                        foreach ($attribute in $parameterNode.Attributes) {
                            if ($attribute -isnot [System.Management.Automation.Language.AttributeAst] -or
                                $attribute.TypeName.Name -notmatch '^((System\.)?Management\.Automation\.)?Alias(Attribute)?$') { continue }
                            foreach ($aliasArgument in $attribute.PositionalArguments) {
                                if ($aliasArgument -is [System.Management.Automation.Language.StringConstantExpressionAst]) { $aliases += $aliasArgument.Value.ToLowerInvariant() }
                            }
                        }
                        $fromPipeline = $false
                        foreach ($attribute in $parameterNode.Attributes) {
                            if ($attribute -isnot [System.Management.Automation.Language.AttributeAst] -or
                                $attribute.TypeName.Name -notmatch '^((System\.)?Management\.Automation\.)?Parameter(Attribute)?$') { continue }
                            foreach ($namedArgument in $attribute.NamedArguments) {
                                if ($namedArgument.ArgumentName -ne 'ValueFromPipeline') { continue }
                                if ($namedArgument.ExpressionOmitted -or ($namedArgument.Argument -is [System.Management.Automation.Language.VariableExpressionAst] -and
                                        $namedArgument.Argument.VariablePath.UserPath -eq 'true')) { $fromPipeline = $true }
                            }
                        }
                        $parameterTypeName = $getParameterTypeName.InvokeReturnAsIs($parameterNode)
                        $parameterRecords += [pscustomobject]@{
                            Node     = $parameterNode
                            Name     = $parameterName
                            Aliases  = $aliases
                            Unsafe   = ($parameterTypeName -match $unsafeTypePattern)
                            IsSwitch = ($parameterTypeName -match '^((System\.)?Management\.Automation\.)?Switch(Parameter)?$')
                            Rank     = $parameterRanks[$parameterIndex]
                            Pipeline = $fromPipeline
                        }
                    }
                    $unit.ParameterNames[$scopeId] = $nameSet
                    $functionKey = $node.Name.ToLowerInvariant()
                    if (-not $definitions.ContainsKey($functionKey)) { $definitions[$functionKey] = @() }
                    # Індекси для прив'язки: ім'я чи аліас -> параметр, ранг -> параметри.
                    $byName = @{}
                    $byRank = @{}
                    foreach ($parameterRecord in $parameterRecords) {
                        foreach ($bindingName in (@($parameterRecord.Name) + @($parameterRecord.Aliases))) { $byName[$bindingName] = $parameterRecord }
                        if (-not $byRank.ContainsKey($parameterRecord.Rank)) { $byRank[$parameterRecord.Rank] = @() }
                        $byRank[$parameterRecord.Rank] += $parameterRecord
                    }
                    $hasUnsafe = $false
                    foreach ($parameterRecord in $parameterRecords) { if ($parameterRecord.Unsafe) { $hasUnsafe = $true } }
                    $definitionRecord = [pscustomobject]@{ Unit = $unit; Node = $node; ScopeId = $scopeId; OutputKey = ($unit.Name + '|' + $scopeId); Parameters = $parameterRecords; ByName = $byName; ByRank = $byRank; HasUnsafe = $hasUnsafe; Multi = $null }
                    $definitions[$functionKey] += $definitionRecord
                    if (-not $node.IsFilter -and $null -ne $node.Body.EndBlock) {
                        $emissionCount = 0
                        foreach ($statement in $node.Body.EndBlock.Statements) {
                            if ($statement -is [System.Management.Automation.Language.ReturnStatementAst]) { $statement = $statement.Pipeline }
                            if ($statement -isnot [System.Management.Automation.Language.PipelineAst] -or $statement.PipelineElements.Count -ne 1 -or
                                $statement.PipelineElements[0] -isnot [System.Management.Automation.Language.CommandExpressionAst]) { continue }
                            $emitted = $statement.PipelineElements[0].Expression
                            if ($emitted -is [System.Management.Automation.Language.ConstantExpressionAst] -or
                                $emitted -is [System.Management.Automation.Language.ExpandableStringExpressionAst] -or
                                $emitted -is [System.Management.Automation.Language.HashtableAst] -or
                                $emitted -is [System.Management.Automation.Language.ArrayLiteralAst]) { $emissionCount++ }
                        }
                        if ($emissionCount -ge 2) { $multiCandidates[$functionKey] = $true }
                    }
                    $localKey = $unit.Name + '|' + $functionKey
                    if (-not $localDefinitions.ContainsKey($localKey)) { $localDefinitions[$localKey] = @() }
                    $localDefinitions[$localKey] += $definitionRecord
                } elseif ($node -is [System.Management.Automation.Language.CommandExpressionAst]) {
                    [void]$unit.Expressions.Add($node)
                } elseif ($node -is [System.Management.Automation.Language.HashtableAst]) {
                    [void]$unit.Hashtables.Add($node)
                } elseif ($node -is [System.Management.Automation.Language.ArrayExpressionAst]) {
                    [void]$unit.ArrayExpressions.Add($node)
                } elseif ($node -is [System.Management.Automation.Language.CommandAst]) {
                    $commandName = $node.GetCommandName()
                    if (-not $commandName) { continue }
                    [void]$unit.Commands.Add($node)
                    if ($commandName -match '^(Microsoft\.PowerShell\.Utility\\)?(Set|New)-Alias$') {
                        $aliasDeclaration = $getAliasDeclaration.InvokeReturnAsIs($node)
                        if ($null -ne $aliasDeclaration) { $commandAliases[$aliasDeclaration[0]] = $aliasDeclaration[1] }
                    }
                } elseif ($node -is [System.Management.Automation.Language.AssignmentStatementAst]) {
                    [void]$unit.Assignments.Add($node)
                    # Локальне присвоєння (без префікса $script:/$global:, з
                    # типом чи без) затіняє зовнішню змінну лише там, де воно
                    # домінує над читанням: оператор блоку, що охоплює місце
                    # читання, і завершився до нього. Присвоєння в гілці
                    # if/try чи в тілі циклу, що не охоплює читання, не
                    # затіняє (гілка може не виконатись).
                    $assignedNode = $node.Left
                    while ($assignedNode -is [System.Management.Automation.Language.AttributedExpressionAst]) { $assignedNode = $assignedNode.Child }
                    if ($assignedNode -isnot [System.Management.Automation.Language.VariableExpressionAst]) { continue }
                    $assignedName = ($assignedNode.VariablePath.UserPath -replace '^(script|global|local|private|using):', '').ToLowerInvariant()
                    if ($node.Right -is [System.Management.Automation.Language.CommandExpressionAst] -and
                        ($unwrapExpression.InvokeReturnAsIs($node.Right)) -is [System.Management.Automation.Language.ArrayLiteralAst]) {
                        $wrapperCandidates[$assignedName] = $true
                    }
                    if ($assignedNode.VariablePath.UserPath -notmatch '^(script|global):') {
                        $assignmentScopeNode = $node.Parent
                        while ($null -ne $assignmentScopeNode -and $assignmentScopeNode -isnot [System.Management.Automation.Language.FunctionDefinitionAst]) { $assignmentScopeNode = $assignmentScopeNode.Parent }
                        if ($null -ne $assignmentScopeNode) {
                            $localKey = [string]$assignmentScopeNode.Extent.StartOffset + '|' + $assignedName
                            if ($node.Parent -is [System.Management.Automation.Language.StatementBlockAst] -or
                                $node.Parent -is [System.Management.Automation.Language.NamedBlockAst]) {
                                $shadowRecord = [pscustomobject]@{
                                    End        = $node.Extent.EndOffset
                                    BlockStart = $node.Parent.Extent.StartOffset
                                    BlockEnd   = $node.Parent.Extent.EndOffset
                                }
                                if ($unit.LocalAssignments.ContainsKey($localKey)) { $unit.LocalAssignments[$localKey] += $shadowRecord } else { $unit.LocalAssignments[$localKey] = @($shadowRecord) }
                            }
                        }
                    }
                }
            }
        }

        # Крок 2: правила переносу "значення -> місце". Правило, чиє
        # значення статично не може нести джерело, відкидається одразу.
        $rules = New-Object System.Collections.Generic.List[object]
        # -Mode: 'taint' — значення виразу; 'wrapped' — як емітоване
        # ($getWrapped); 'upstream' — те, що попередній елемент конвеєра
        # подає далі; 'stream' — вихід команди, емітований далі цілим
        # потоком ($getCommandTaint 'stream'); 'key' — ключ splat-
        # хештаблиці для параметра (Value — запис параметра).
        $addRule = {
            param($Unit, $Value, $Place, [string]$Mode = 'taint', [bool]$Checked = $false)
            if ($null -eq $Place -or $null -eq $Value -or (-not $Checked -and -not ($canCarry.InvokeReturnAsIs($Value, $Mode)))) { return }
            [void]$rules.Add([pscustomobject]@{ Unit = $Unit; Value = $Value; Mode = $Mode; Table = $Place.Table; Key = $Place.Key; Name = $Place.Name })
        }
        # Ключ splat-хештаблиці, що прив'язується до параметра: місце
        # ключа в Members, чиє ім'я збігається з іменем чи аліасом
        # параметра або є їх префіксом.
        $getSplatKeyTaint = {
            param($Unit, $ParameterRecord)
            $parameterNames = @($ParameterRecord.Name) + @($ParameterRecord.Aliases)
            foreach ($memberKey in @($Unit.Members.Keys)) {
                if ($memberKey.Length -eq 0 -or $memberKey.StartsWith('[]')) { continue }
                foreach ($parameterName in $parameterNames) {
                    if ($parameterName.StartsWith($memberKey)) { return $Unit.Members[$memberKey] }
                }
            }
            return $null
        }
        # $v = Get-X, де Get-X — кандидат Multi: місце виду W для $v.
        $wrapperAssignments = @{}
        if ($multiCandidates.Count -gt 0) {
            foreach ($unit in $units) {
                foreach ($node in $unit.Assignments) {
                    if ($node.Operator -ne [System.Management.Automation.Language.TokenKind]::Equals) { continue }
                    if ($node.Right -isnot [System.Management.Automation.Language.PipelineAst]) { continue }
                    $lastElement = $node.Right.PipelineElements[$node.Right.PipelineElements.Count - 1]
                    if ($lastElement -isnot [System.Management.Automation.Language.CommandAst] -or -not $multiCandidates.ContainsKey(($getFunctionKey.InvokeReturnAsIs($lastElement)))) { continue }
                    $wrapperAssignments[$node] = $true
                    $assignedNode = $node.Left
                    while ($assignedNode -is [System.Management.Automation.Language.AttributedExpressionAst]) { $assignedNode = $assignedNode.Child }
                    if ($assignedNode -is [System.Management.Automation.Language.VariableExpressionAst]) { $wrapperCandidates[($getNormalizedName.InvokeReturnAsIs($assignedNode.VariablePath.UserPath))] = $true }
                }
            }
        }
        $sinks = New-Object System.Collections.Generic.List[object]
        foreach ($unit in $units) {
            foreach ($node in $unit.Assignments) {
                # Присвоєння: $x = ..., [object]$x = ..., $d[k] = ..., $o.P = ...
                if ($node.Operator -ne [System.Management.Automation.Language.TokenKind]::Equals) { continue }
                # Кожне присвоєння змінній, що дає правило, — записувач її
                # місця для $isReadBeforeWriters (Writers).
                $assignedPlaces = $null
                $assignedMode = 'taint'
                if ($canCarry.InvokeReturnAsIs($node.Right, 'taint')) {
                    $assignedPlaces = $getAssignmentPlaces.InvokeReturnAsIs($unit, $node, $false)
                } elseif (($unwrapExpression.InvokeReturnAsIs($node.Right)) -is [System.Management.Automation.Language.ArrayLiteralAst]) {
                    # $w = ,$list: місце виду W.
                    $assignedPlaces = $getAssignmentPlaces.InvokeReturnAsIs($unit, $node, $true)
                    $assignedMode = 'wrapped'
                }
                for ($placePass = 0; $placePass -lt 2; $placePass++) {
                    if ($placePass -eq 1) {
                        # $v = Get-X, де Get-X на кожному шляху емітує
                        # щонайменше два об'єкти: $v — масив, серед елементів
                        # якого список (вид W).
                        if ($wrapperAssignments.Count -eq 0 -or -not $wrapperAssignments.ContainsKey($node)) { break }
                        $assignedPlaces = $getAssignmentPlaces.InvokeReturnAsIs($unit, $node, $true)
                        $assignedMode = 'wrapped'
                    }
                    if ($null -eq $assignedPlaces) { continue }
                    foreach ($place in $assignedPlaces) {
                        $addRule.InvokeReturnAsIs($unit, $node.Right, $place, $assignedMode, ($assignedMode -eq 'taint' -or $placePass -eq 1))
                        if ($null -eq $place.Name -or [object]::ReferenceEquals($place.Table, $globalSources)) { continue }
                        if ($unit.Writers.ContainsKey($place.Key)) { $unit.Writers[$place.Key] += $node } else { $unit.Writers[$place.Key] = @($node) }
                    }
                }
            }
            foreach ($node in $unit.Hashtables) {
                # Ключ hashtable-літерала: @{ Owners = <значення> }.
                foreach ($pair in $node.KeyValuePairs) {
                    if ($pair.Item1 -isnot [System.Management.Automation.Language.StringConstantExpressionAst] -or -not ($canCarry.InvokeReturnAsIs($pair.Item2, 'taint'))) { continue }
                    $addRule.InvokeReturnAsIs($unit, $pair.Item2, ([pscustomobject]@{ Table = $unit.Members; Key = $pair.Item1.Value.ToLowerInvariant(); Name = $null }), 'taint', $true)
                }
            }
            foreach ($node in $unit.Expressions) {
                # Емісія виразу: увесь емітований конвеєр-вираз (return
                # ,$x, return (,$x), оператор ,$x, return $w) дає
                # контейнеру значення, розгорнуте на один рівень.
                if ($node.Parent -isnot [System.Management.Automation.Language.PipelineAst] -or $node.Parent.PipelineElements.Count -ne 1) { continue }
                # Відсів: лише ,<x> або змінна, яка десь отримує ,<x>.
                $emittedValue = $unwrapExpression.InvokeReturnAsIs($node.Expression)
                if ($emittedValue -is [System.Management.Automation.Language.VariableExpressionAst]) {
                    if (-not $wrapperCandidates.ContainsKey(($getNormalizedName.InvokeReturnAsIs($emittedValue.VariablePath.UserPath)))) { continue }
                } elseif ($emittedValue -is [System.Management.Automation.Language.PipelineAst]) {
                    # return (Get-X): зібраний вихід розгортається; з Multi —
                    # список серед елементів.
                    $lastElement = $emittedValue.PipelineElements[$emittedValue.PipelineElements.Count - 1]
                    if ($lastElement -isnot [System.Management.Automation.Language.CommandAst] -or -not $multiCandidates.ContainsKey(($getFunctionKey.InvokeReturnAsIs($lastElement)))) { continue }
                } elseif ($emittedValue -isnot [System.Management.Automation.Language.ArrayLiteralAst] -or $emittedValue.Elements.Count -ne 1) { continue }
                $addRule.InvokeReturnAsIs($unit, $node.Parent, ($getEmissionPlace.InvokeReturnAsIs($unit, $node.Parent)), 'wrapped')
            }
            foreach ($node in $unit.ArrayExpressions) {
                # Sink: @(<вираз>) з одним оператором-виразом. @(Get-X)
                # (команда) безпечний: вихід команди не обгорнутий.
                $statements = $node.SubExpression.Statements
                if ($statements.Count -ne 1 -or $statements[0] -isnot [System.Management.Automation.Language.PipelineAst] -or
                    $statements[0].PipelineElements.Count -ne 1 -or
                    $statements[0].PipelineElements[0] -isnot [System.Management.Automation.Language.CommandExpressionAst]) { continue }
                [void]$sinks.Add([pscustomobject]@{ Unit = $unit; Node = $node; Value = $statements[0] })
            }
            foreach ($node in $unit.Commands) {
                # Відсів: команда, що не може ні нести список, ні
                # прив'язати аргумент до функції репозиторію, — пропуск.
                if (-not ($canCarryCommand.InvokeReturnAsIs($node))) { continue }
                # Емісія команди: виклик як останній елемент емітованого
                # конвеєра (Get-X, return Get-X, $x | Get-X, гілка
                # присвоєного if, $(Get-X)) передає її вихід далі без
                # розгортання; return (Get-X) — вираз, розгортає.
                $pipelineElements = $null
                $pipelineIndex = -1
                if ($node.Parent -is [System.Management.Automation.Language.PipelineAst]) {
                    $pipelineElements = $node.Parent.PipelineElements
                    for ($elementIndex = 0; $elementIndex -lt $pipelineElements.Count; $elementIndex++) {
                        if ([object]::ReferenceEquals($pipelineElements[$elementIndex], $node)) { $pipelineIndex = $elementIndex; break }
                    }
                    if ($pipelineIndex -eq $pipelineElements.Count - 1) {
                        $addRule.InvokeReturnAsIs($unit, $node, ($getEmissionPlace.InvokeReturnAsIs($unit, $node.Parent)), 'stream', $true)
                    }
                }
                # Прив'язка аргументів до параметрів визначень, до яких
                # резолвиться виклик: іменна з префіксом і аліасами,
                # позиційна за рангом, splat @p за ключами, конвеєрна
                # (ValueFromPipeline) з попереднього елемента. Аргумент —
                # будь-який вираз; місце — параметр визначення, якщо його
                # тип обгортку не знімає.
                $functionKey = $getFunctionKey.InvokeReturnAsIs($node)
                if (-not $definitions.ContainsKey($functionKey)) { continue }
                $elements = $node.CommandElements
                $carryCache = @{}
                foreach ($definition in ($resolveDefinitions.InvokeReturnAsIs($unit, $functionKey))) {
                    if (-not $definition.HasUnsafe) { continue }
                    if ($pipelineIndex -gt 0) {
                        foreach ($parameterRecord in $definition.Parameters) {
                            if (-not $parameterRecord.Pipeline -or -not $parameterRecord.Unsafe) { continue }
                            $addRule.InvokeReturnAsIs($unit, $pipelineElements[$pipelineIndex - 1], ([pscustomobject]@{ Table = $definition.Unit.Sources; Key = ($definition.ScopeId + '|' + $parameterRecord.Name); Name = $parameterRecord.Name }), 'upstream')
                        }
                    }
                    $positionalIndex = 0
                    for ($elementIndex = 1; $elementIndex -lt $elements.Count; $elementIndex++) {
                        $element = $elements[$elementIndex]
                        $argumentNode = $null
                        $boundParameters = @()
                        if ($element -is [System.Management.Automation.Language.VariableExpressionAst] -and $element.Splatted) {
                            foreach ($parameterRecord in $definition.Parameters) {
                                if (-not $parameterRecord.Unsafe) { continue }
                                $addRule.InvokeReturnAsIs($unit, $parameterRecord, ([pscustomobject]@{ Table = $definition.Unit.Sources; Key = ($definition.ScopeId + '|' + $parameterRecord.Name); Name = $parameterRecord.Name }), 'key')
                            }
                            continue
                        }
                        if ($element -is [System.Management.Automation.Language.CommandParameterAst]) {
                            $parameterName = $element.ParameterName.ToLowerInvariant()
                            $boundParameters = $matchNamedParameter.InvokeReturnAsIs($definition, $parameterName)
                            $takesValue = ($boundParameters.Count -eq 0 -and $commonSwitchNames -notcontains $parameterName)
                            foreach ($boundParameter in $boundParameters) { if (-not $boundParameter.IsSwitch) { $takesValue = $true } }
                            if ($null -ne $element.Argument) {
                                $argumentNode = $element.Argument
                            } elseif ($takesValue -and $elementIndex + 1 -lt $elements.Count -and
                                $elements[$elementIndex + 1] -isnot [System.Management.Automation.Language.CommandParameterAst]) {
                                $elementIndex++
                                $argumentNode = $elements[$elementIndex]
                            }
                        } else {
                            $argumentNode = $element
                            $argumentPosition = $positionalIndex
                            $positionalIndex++
                            $boundParameters = @()
                            if ($definition.ByRank.ContainsKey(-2)) { $boundParameters += $definition.ByRank[-2] }
                            if ($definition.ByRank.ContainsKey($argumentPosition)) { $boundParameters += $definition.ByRank[$argumentPosition] }
                        }
                        if ($null -eq $argumentNode) { continue }
                        if (-not $carryCache.ContainsKey($elementIndex)) { $carryCache[$elementIndex] = $canCarry.InvokeReturnAsIs($argumentNode, 'taint') }
                        if (-not $carryCache[$elementIndex]) { continue }
                        foreach ($boundParameter in $boundParameters) {
                            if (-not $boundParameter.Unsafe) { continue }
                            $addRule.InvokeReturnAsIs($unit, $argumentNode, ([pscustomobject]@{ Table = $definition.Unit.Sources; Key = ($definition.ScopeId + '|' + $boundParameter.Name); Name = $boundParameter.Name }), 'taint', $true)
                        }
                    }
                }
            }
        }
        # Значення параметра за замовчуванням ($Items = (New-Object ...))
        # для параметра, чий тип обгортку не знімає.
        foreach ($functionKey in @($definitions.Keys)) {
            foreach ($definition in $definitions[$functionKey]) {
                foreach ($parameterRecord in $definition.Parameters) {
                    if (-not $parameterRecord.Unsafe -or $null -eq $parameterRecord.Node.DefaultValue) { continue }
                    $addRule.InvokeReturnAsIs($definition.Unit, $parameterRecord.Node.DefaultValue, ([pscustomobject]@{ Table = $definition.Unit.Sources; Key = ($definition.ScopeId + '|' + $parameterRecord.Name); Name = $parameterRecord.Name }))
                }
            }
        }

        # Крок 3: нерухома точка. Правило, чиє місце вже джерело, більше не
        # потрібне; решта перевіряються знову, доки хоч одне місце нове.
        $pendingRules = $rules
        do {
            $changed = $false
            $remainingRules = New-Object System.Collections.Generic.List[object]
            foreach ($rule in $pendingRules) {
                if ($rule.Table.ContainsKey($rule.Key)) { continue }
                $origin = if ($rule.Mode -eq 'wrapped') {
                    $getWrapped.InvokeReturnAsIs($rule.Unit, $rule.Value)
                } elseif ($rule.Mode -eq 'key') {
                    $getSplatKeyTaint.InvokeReturnAsIs($rule.Unit, $rule.Value)
                } elseif ($rule.Mode -eq 'stream') {
                    $getCommandTaint.InvokeReturnAsIs($rule.Unit, $rule.Value, 'stream')
                } elseif ($rule.Mode -eq 'upstream') {
                    if ($rule.Value -is [System.Management.Automation.Language.CommandAst]) { $getCommandTaint.InvokeReturnAsIs($rule.Unit, $rule.Value, 'stream') } else { $getWrapped.InvokeReturnAsIs($rule.Unit, $rule.Value.Expression) }
                } else {
                    $getTaint.InvokeReturnAsIs($rule.Unit, $rule.Value)
                }
                if ($null -eq $origin) { [void]$remainingRules.Add($rule); continue }
                $rule.Table[$rule.Key] = $origin
                if ($null -ne $rule.Name) { $taintedNames[$rule.Name] = $true }
                $changed = $true
            }
            $pendingRules = $remainingRules
        } while ($changed)

        # Крок 4: sink-и.
        $findings = New-Object System.Collections.Generic.List[string]
        foreach ($sink in $sinks) {
            $origin = $getTaint.InvokeReturnAsIs($sink.Unit, $sink.Value)
            if ($null -eq $origin) { continue }
            $sinkValue = $unwrapExpression.InvokeReturnAsIs($sink.Value)
            $reason = if ($sinkValue -is [System.Management.Automation.Language.IndexExpressionAst]) {
                'елемент словника тримає New-Object List[object]'
            } elseif ($sinkValue -is [System.Management.Automation.Language.MemberExpressionAst]) {
                'властивості в цьому файлі присвоєно New-Object List[object]'
            } elseif ($sinkValue -is [System.Management.Automation.Language.PipelineAst]) {
                'виклик повертає New-Object List[object] через ,$list'
            } else {
                'змінна чи параметр тримає New-Object List[object]'
            }
            [void]$findings.Add($sink.Unit.Name + ':' + $sink.Node.Extent.StartLineNumber + ': ' + $sink.Node.Extent.Text + ' (' + $reason + '; джерело ' + $origin + ')')
        }
        return ,$findings.ToArray()
    }

    # --- Governance/GenericObjectListNeverWrappedInArraySubexpression ---
    $binderGateFiles = & {
        . (Join-Path $root 'ci\BRAVOAnalyzableFiles.ps1')
        @(Get-BRAVOAnalyzableFile -Root $root | Where-Object { $_.Extension -in @('.ps1', '.psm1') })
    }
    $binderGateRootPrefix = $root.TrimEnd('\', '/')
    $binderGateSources = New-Object System.Collections.Generic.List[object]
    foreach ($binderGateFile in @($binderGateFiles)) {
        [void]$binderGateSources.Add([pscustomobject]@{
            Name = $binderGateFile.FullName.Substring($binderGateRootPrefix.Length).TrimStart('\', '/')
            Text = [IO.File]::ReadAllText($binderGateFile.FullName, [Text.Encoding]::UTF8)
            Path = $binderGateFile.FullName
        })
    }
    $binderGateFindings = Find-BRAVOObjectListArraySubexpression -Source $binderGateSources.ToArray()
    Test-BRAVOCondition `
        -Condition ($binderGateSources.Count -gt 0 -and $binderGateFindings.Count -eq 0) `
        -Name "Governance/GenericObjectListNeverWrappedInArraySubexpression" `
        -Failure ("@(<List[object] з New-Object>) кидає ArgumentException 'Argument types do not match' " +
            "у Windows PowerShell 5.1 і PowerShell 7 — використовуйте .ToArray() або параметр [object[]]. " +
            "Проскановано файлів: $($binderGateSources.Count); знахідки: " +
            $(if ($binderGateFindings.Count -gt 0) { $binderGateFindings -join '; ' } else { '<немає>' }))

    # --- Governance/GenericObjectListBinderGuardIsMeaningful ---
    # Негативний контроль: форми, які під PowerShell дійсно кидають
    # (локальна змінна, $script:, аліас, параметр без типу чи [object],
    # return ,$list, змінна обгортки T010, властивість, елемент словника),
    # мусять знаходитись, а безпечні форми (.ToArray(), параметр
    # [object[]], список [psobject], сирий виклик @(Get-X), @($d.Keys)) — ні.
    # Рядки 26-44 тримають виправлення за review PR #259: ланцюг return ,$v
    # (27), аліас у словник і властивість (28-29), позиційні аргументи за
    # порядком параметрів (30-35), [System.Management.Automation.PSObject]
    # (36), затінення локальним присвоєнням (38-39), $global: з іншого файлу
    # (40), значення параметра за замовчуванням (41-42) і однойменні функції
    # в різних файлах (43 проти fixture-typed). Рядки 45-82 — другий раунд
    # review, по парі "небезпечна форма / безпечний сусід" на кожен клас
    # потокової моделі: вбудований аргумент-вираз (45-50, ::new() — не
    # джерело), read-back з властивості й елемента (51-54), параметр-
    # пересилання (55-60), AliasAttribute з перевагою точного збігу (61-64),
    # вихід функції лише з реально емітованого ,$x чи виклику (65-73),
    # тип лише з -TypeName (74-76), ліва частина [object]/[psobject] проти
    # [object[]]/[List[object]] (77-80), Microsoft.PowerShell.Utility\New-Object
    # (81-82). Рядки 83-103 — незалежне review моделі: значення присвоєного
    # if/try/switch — те, що емітують гілки (83-87: голий список і
    # .ToArray() у гілці безпечні), $d['K'] і $d.K — одне місце, словник-
    # властивість $o.P[...] (88-93: .Count і .Keys безпечні), return (,$x)
    # зберігає список, а $p = (,$x) — ні (94-96), $( ... ) як значення й
    # аргумент (97-100), $w = ,$list; return $w (101-103: @($w) безпечний).
    # Рядки 104-127 — третій раунд review: hashtable-літерал і $map['key']
    # (104), splat @p з літерала і зі збереженого ключа (105-110: параметр
    # [object[]] безпечний), конвеєр у ValueFromPipeline (111-116: голий
    # $list | ... розгортається і безпечний), Set-Alias/New-Alias (117-122),
    # $script:x і $global:x — різні місця (123-124), вихід функції за
    # визначенням: локальне визначення Get-SharedOutput затіняє небезпечне з
    # fixture-output (125-126), а функція лише з fixture-output резолвиться
    # до нього (127). Рядки 128-137 — четвертий раунд: $a = $b = <список>
    # (128; [object[]]$b конвертує — 129), Write-Output -NoEnumerate
    # зберігає список, а без нього розгортає (130-133), $w[0] з W-обгортки
    # (134; $w.Count безпечний — 135), присвоєння в невиконаній гілці
    # вкладеної функції не затіняє список обгортки (136), а безумовне —
    # затіняє (137). Рядки 138-152 — кардинальність і порядок: функція з
    # двома безумовними емісіями (,$items; 'tail') віддає масив — @($r)
    # безпечний (139), але $r[0] — список (140); рання return у гілці
    # перед двома емісіями (141-142), конвеєр (143), повторна емісія $r
    # (144) і return (Get-X) (145) список зберігають, як і емісія з
    # перенаправленням > $null, що не рахується (146-147). Копія
    # $copy = $items до першого присвоєння списку в тому самому блоці
    # безпечна (148), але не в циклі (149), не після іншого присвоєння
    # списку (150), не коли $items до того несе зовнішній scope (151: там
    # список з'являється лише на другому кроці нерухомої точки) і не для
    # параметра (152).
    # Кожен знайдений рядок справді кидає під PowerShell, кожен
    # безпечний — ні (крім 14 і 18: вкладена функція там не викликається).
    $binderGateFixture = @'
$script:History = New-Object System.Collections.Generic.List[object]
function Get-LocalForm { $items = New-Object System.Collections.Generic.List[object]; return @($items) }
function Get-ScriptForm { return @($script:History) }
function Get-AliasForm { $items = New-Object 'System.Collections.Generic.List[System.Object]'; $copy = $items; return @($copy) }
function Get-UntypedParameterForm($Items) { return @($Items) }
function Invoke-UntypedParameterForm { $items = New-Object System.Collections.Generic.List[object]; Get-UntypedParameterForm -Items $items }
function Get-WrappedList { $items = New-Object System.Collections.Generic.List[object]; return ,$items }
function Get-ReturnedForm { $returned = Get-WrappedList; return @($returned) }
function Get-SafeToArray { $items = New-Object System.Collections.Generic.List[object]; return @($items.ToArray()) }
function Get-SafeTypedParameter([object[]]$Items) { return @($Items) }
function Invoke-SafeTypedParameter { $items = New-Object System.Collections.Generic.List[object]; Get-SafeTypedParameter -Items $items }
function Get-SafePsObjectList { $items = New-Object System.Collections.Generic.List[psobject]; return @($items) }
function Get-SafeCommand { return @(Get-LocalForm) }
function Invoke-RuntimeWrapper { $items = New-Object System.Collections.Generic.List[object]; function Get-NestedForm { return @($items) }; return $null }
function Invoke-RuntimeWrapper2 { $items = New-Object System.Collections.Generic.List[object]; function Get-NestedParam($Items) { return @($Items) }; Get-NestedParam -Items $items }
function Invoke-RuntimeWrapper3 { $items = New-Object System.Collections.Generic.List[object]; function Get-NestedSafe { return @($items.ToArray()) }; return $null }
function Invoke-RuntimeWrapper4 { $items = New-Object System.Collections.Generic.List[object]; function Get-NestedTyped([object[]]$Items) { return @($Items) }; Get-NestedTyped -Items $items }
function Invoke-RuntimeWrapper5 { $items = New-Object System.Collections.Generic.List[object]; function Get-NestedAlias { $copy = $items; return @($copy) }; return $null }
function Invoke-RuntimeWrapper6 { $items = New-Object System.Collections.Generic.List[object]; function Get-NestedObj([object]$Items) { return @($Items) }; Get-NestedObj -Items $items }
function Get-PropertyForm { $group = [pscustomobject]@{ Owners = (New-Object System.Collections.Generic.List[object]) }; return @($group.Owners) }
function Get-PropertyAssignedForm { $state = @{}; $state.Pending = New-Object System.Collections.Generic.List[object]; return @($state.Pending) }
function Get-DictionaryForm { $byKey = @{}; $byKey['a'] = New-Object System.Collections.Generic.List[object]; return @($byKey['a']) }
function Get-SafePropertyToArray { $group = [pscustomobject]@{ Owners = (New-Object System.Collections.Generic.List[object]) }; return @($group.Owners.ToArray()) }
function Get-SafeDictionaryKeys { $byKey = @{}; $byKey['a'] = New-Object System.Collections.Generic.List[object]; return @($byKey.Keys) }
function Get-SafePsObjectProperty { $group = [pscustomobject]@{ Rows = (New-Object System.Collections.Generic.List[psobject]) }; return @($group.Rows) }
function Get-WrappedTwice { $inner = Get-WrappedList; return ,$inner }
function Get-ChainedForm { $chained = Get-WrappedTwice; return @($chained) }
function Get-DictionaryAliasForm { $items = New-Object System.Collections.Generic.List[object]; $byKey = @{}; $byKey['a'] = $items; return @($byKey['a']) }
function Get-PropertyAliasForm { $items = New-Object System.Collections.Generic.List[object]; $holder = @{}; $holder.Queued = $items; return @($holder.Queued) }
function Show-SafeSecond([object[]]$First, $Second) { return @($Second) }
function Invoke-SafeSecond { $items = New-Object System.Collections.Generic.List[object]; Show-SafeSecond $items 'x' }
function Show-First($First, [object[]]$Second) { return @($First) }
function Invoke-First { $items = New-Object System.Collections.Generic.List[object]; Show-First $items 'x' }
function Show-SafeOrdered { param([Parameter(Position = 1)][object[]]$Head, [Parameter(Position = 0)]$Tail) return @($Tail) }
function Invoke-SafeOrdered { $items = New-Object System.Collections.Generic.List[object]; Show-SafeOrdered 'x' $items }
function Get-FullPsObjectParameter([System.Management.Automation.PSObject]$Items) { return @($Items) }
function Invoke-FullPsObjectParameter { $items = New-Object System.Collections.Generic.List[object]; Get-FullPsObjectParameter -Items $items }
function Get-SafeShadowedForm { $history = @(1, 2); return @($history) }
function Get-ReadBeforeShadowForm { $copy = @($history); $history = $null; return $copy }
function Get-GlobalForm { return @($global:BinderGateShared) }
function Get-DefaultForm($Items = (New-Object System.Collections.Generic.List[object])) { return @($Items) }
function Get-SafeTypedDefault([object[]]$Items = (New-Object System.Collections.Generic.List[object])) { return @($Items) }
function Show-SharedName($Items) { return @($Items) }
function Invoke-SharedName { $items = New-Object System.Collections.Generic.List[object]; Show-SharedName -Items $items }
function Show-InlineArgument($Items) { return @($Items) }
function Invoke-InlineArgument { Show-InlineArgument -Items (New-Object System.Collections.Generic.List[object]) }
function Show-InlineCallArgument($Items) { return @($Items) }
function Invoke-InlineCallArgument { Show-InlineCallArgument -Items (Get-WrappedList) }
function Show-SafeInlineArgument($Items) { return @($Items) }
function Invoke-SafeInlineArgument { Show-SafeInlineArgument -Items ([System.Collections.Generic.List[object]]::new()) }
function Get-PropertyReadBackForm { $holder = @{}; $holder.Parked = New-Object System.Collections.Generic.List[object]; $parked = $holder.Parked; return @($parked) }
function Get-IndexReadBackForm { $slots = @{}; $slots['a'] = New-Object System.Collections.Generic.List[object]; $slot = $slots['a']; return @($slot) }
function Get-SafePropertyReadBack { $holder = @{}; $holder.Parked = New-Object System.Collections.Generic.List[object]; $parkedCount = $holder.Parked.Count; return @($parkedCount) }
function Get-SafeIndexReadBack { $slots = @{}; $slots['a'] = New-Object System.Collections.Generic.List[object]; $slotItems = $slots['a'].ToArray(); return @($slotItems) }
function Show-ForwardedSink($Items) { return @($Items) }
function Invoke-ForwardingHop($Relay) { Show-ForwardedSink -Items $Relay }
function Invoke-ForwardingStart { $items = New-Object System.Collections.Generic.List[object]; Invoke-ForwardingHop -Relay $items }
function Show-SafeForwardedSink($Items) { return @($Items) }
function Invoke-SafeForwardingHop([object[]]$Relay) { Show-SafeForwardedSink -Items $Relay }
function Invoke-SafeForwardingStart { $items = New-Object System.Collections.Generic.List[object]; Invoke-SafeForwardingHop -Relay $items }
function Show-AliasedSink { param([Alias('Value')]$Items) return @($Items) }
function Invoke-AliasedSink { $items = New-Object System.Collections.Generic.List[object]; Show-AliasedSink -Value $items }
function Show-SafeAliasedSink { param([Alias('Value')][object[]]$Items, $Values) return @($Values) }
function Invoke-SafeAliasedSink { $items = New-Object System.Collections.Generic.List[object]; Show-SafeAliasedSink -Value $items }
function Get-CommaDiscarded { $items = New-Object System.Collections.Generic.List[object]; $ignored = ,$items; return 'safe' }
function Get-SafeCommaDiscardedForm { $result = Get-CommaDiscarded; return @($result) }
function Get-EmittedComma { $items = New-Object System.Collections.Generic.List[object]; ,$items }
function Get-EmittedCommaForm { $result = Get-EmittedComma; return @($result) }
function Get-PassThroughList { Get-WrappedList }
function Get-PassThroughForm { $result = Get-PassThroughList; return @($result) }
function Get-ParenReturnList { return (Get-WrappedList) }
function Get-SafeParenReturnForm { $result = Get-ParenReturnList; return @($result) }
function Get-ParenCallForm { return @((Get-WrappedList)) }
function Get-TypeNameForm { $items = New-Object -TypeName System.Collections.Generic.List[object]; return @($items) }
function Get-NamedAfterArgumentForm { $items = New-Object -ArgumentList 4 -TypeName System.Collections.Generic.List[object]; return @($items) }
function Get-SafeArgumentListForm { $builder = New-Object System.Text.StringBuilder -ArgumentList 'System.Collections.Generic.List[object]'; return @($builder) }
function Get-ObjectTypedTarget { [object]$items = New-Object System.Collections.Generic.List[object]; return @($items) }
function Get-PsObjectTypedTarget { [psobject]$items = New-Object System.Collections.Generic.List[object]; return @($items) }
function Get-SafeArrayTypedTarget { [object[]]$items = New-Object System.Collections.Generic.List[object]; return @($items) }
function Get-SafeListTypedTarget { [System.Collections.Generic.List[object]]$items = New-Object System.Collections.Generic.List[object]; return @($items) }
function Get-QualifiedNewObjectForm { $items = Microsoft.PowerShell.Utility\New-Object System.Collections.Generic.List[object]; return @($items) }
function Get-SafeQualifiedPsObjectList { $items = Microsoft.PowerShell.Utility\New-Object System.Collections.Generic.List[psobject]; return @($items) }
function Get-IfValueForm($Existing) { $items = if ($null -ne $Existing) { $Existing } else { New-Object System.Collections.Generic.List[object] }; return @($items) }
function Get-TryValueForm { $items = try { New-Object System.Collections.Generic.List[object] } catch { $null }; return @($items) }
function Get-SwitchValueForm { $items = switch ('a') { 'a' { New-Object System.Collections.Generic.List[object] } }; return @($items) }
function Get-SafeIfEnumeratedForm { $source = New-Object System.Collections.Generic.List[object]; $items = if ($true) { $source } else { $null }; return @($items) }
function Get-SafeIfToArrayForm { $items = if ($true) { (New-Object System.Collections.Generic.List[object]).ToArray() } else { @() }; return @($items) }
function Get-KeyLiteralIndexForm { $state = @{ Waiting = (New-Object System.Collections.Generic.List[object]) }; return @($state['Waiting']) }
function Get-IndexKeyMemberForm { $state = @{}; $state['Held'] = New-Object System.Collections.Generic.List[object]; return @($state.Held) }
function Get-MemberTargetIndexForm { $script:BinderGateState = @{ ByKey = @{} }; $script:BinderGateState.ByKey['k'] = New-Object System.Collections.Generic.List[object]; return @($script:BinderGateState.ByKey['k']) }
function Get-MemberTargetDynamicForm($Key = 'k') { $script:BinderGateQueue = @{ ByName = @{} }; $script:BinderGateQueue.ByName[$Key] = New-Object System.Collections.Generic.List[object]; return @($script:BinderGateQueue.ByName[$Key]) }
function Get-SafeIndexCountForm { $state = @{}; $state['Held'] = New-Object System.Collections.Generic.List[object]; return @($state.Count) }
function Get-SafeMemberTargetKeysForm { $script:BinderGateState = @{ ByKey = @{} }; $script:BinderGateState.ByKey['k'] = New-Object System.Collections.Generic.List[object]; return @($script:BinderGateState.ByKey.Keys) }
function Get-ParenCommaList { $items = New-Object System.Collections.Generic.List[object]; return (,$items) }
function Get-ParenCommaForm { $result = Get-ParenCommaList; return @($result) }
function Get-SafeParenCommaAssigned { $items = New-Object System.Collections.Generic.List[object]; $pair = (,$items); return @($pair) }
function Get-SubExpressionForm { $items = $(New-Object System.Collections.Generic.List[object]); return @($items) }
function Show-SubExpressionArgument($Items) { return @($Items) }
function Invoke-SubExpressionArgument { Show-SubExpressionArgument -Items $(New-Object System.Collections.Generic.List[object]) }
function Get-SafeSubExpressionForm { $source = New-Object System.Collections.Generic.List[object]; $items = $($source); return @($items) }
function Get-WrappedVariableList { $items = New-Object System.Collections.Generic.List[object]; $wrapper = ,$items; return $wrapper }
function Get-WrappedVariableForm { $result = Get-WrappedVariableList; return @($result) }
function Get-SafeWrappedVariable { $items = New-Object System.Collections.Generic.List[object]; $wrapper = ,$items; return @($wrapper) }
function Get-MapLiteralIndexForm { $map = @{ key = (New-Object System.Collections.Generic.List[object]) }; return @($map['key']) }
function Show-SplatSink($Payload) { return @($Payload) }
function Invoke-SplatLiteral { $splat = @{ Payload = New-Object System.Collections.Generic.List[object] }; Show-SplatSink @splat }
function Show-SplatStoredSink($Cargo) { return @($Cargo) }
function Invoke-SplatStored { $splat = @{}; $splat['Cargo'] = New-Object System.Collections.Generic.List[object]; Show-SplatStoredSink @splat }
function Show-SafeSplatSink([object[]]$Freight) { return @($Freight) }
function Invoke-SafeSplat { $splat = @{ Freight = New-Object System.Collections.Generic.List[object] }; Show-SafeSplatSink @splat }
function Show-PipelineSink { param([Parameter(ValueFromPipeline = $true)]$Items) process { return @($Items) } }
function Invoke-PipelineSink { New-Object System.Collections.Generic.List[object] | Show-PipelineSink }
function Show-PipelineCommaSink { param([Parameter(ValueFromPipeline)]$Items) process { return @($Items) } }
function Invoke-PipelineCommaSink { $items = New-Object System.Collections.Generic.List[object]; ,$items | Show-PipelineCommaSink }
function Show-SafePipelineSink { param([Parameter(ValueFromPipeline = $true)]$Items) process { return @($Items) } }
function Invoke-SafePipelineSink { $items = New-Object System.Collections.Generic.List[object]; $items | Show-SafePipelineSink }
function Show-AliasTargetSink($Items) { return @($Items) }
Set-Alias -Name Show-AliasedList -Value Show-AliasTargetSink
function Invoke-AliasedList { $items = New-Object System.Collections.Generic.List[object]; Show-AliasedList -Items $items }
function Show-SafeAliasTargetSink([object[]]$Items) { return @($Items) }
New-Alias Show-SafeAliasedList Show-SafeAliasTargetSink
function Invoke-SafeAliasedList { $items = New-Object System.Collections.Generic.List[object]; Show-SafeAliasedList -Items $items }
function Get-SafeGlobalDistinctForm { $script:BinderGateSplit = New-Object System.Collections.Generic.List[object]; $global:BinderGateSplit = @(); return @($global:BinderGateSplit) }
function Get-GlobalQualifiedForm { $global:BinderGateJoined = New-Object System.Collections.Generic.List[object]; return @($global:BinderGateJoined) }
function Get-SharedOutput { return 'safe' }
function Get-SafeSharedOutputForm { $result = Get-SharedOutput; return @($result) }
function Get-DotSourcedOutputForm { $result = Get-DotSourcedOutput; return @($result) }
function Get-ChainedAssignmentForm { $outer = $inner = New-Object System.Collections.Generic.List[object]; return @($outer) }
function Get-SafeChainedTypedForm { $outer = [object[]]$inner = New-Object System.Collections.Generic.List[object]; return @($outer) }
function Get-NoEnumerateList { $items = New-Object System.Collections.Generic.List[object]; Write-Output -NoEnumerate $items }
function Get-NoEnumerateForm { $result = Get-NoEnumerateList; return @($result) }
function Get-PlainWriteOutputList { $items = New-Object System.Collections.Generic.List[object]; Write-Output $items }
function Get-SafePlainWriteOutputForm { $result = Get-PlainWriteOutputList; return @($result) }
function Get-WrapperIndexForm { $items = New-Object System.Collections.Generic.List[object]; $wrapper = ,$items; return @($wrapper[0]) }
function Get-SafeWrapperCountForm { $items = New-Object System.Collections.Generic.List[object]; $wrapper = ,$items; return @($wrapper.Count) }
function Invoke-ConditionalShadowWrapper { $items = New-Object System.Collections.Generic.List[object]; function Get-ConditionalShadowForm { if ($false) { $items = @() }; return @($items) }; Get-ConditionalShadowForm }
function Invoke-StraightShadowWrapper { $items = New-Object System.Collections.Generic.List[object]; function Get-StraightShadowForm { $items = @(); return @($items) }; Get-StraightShadowForm }
function Get-MultiOutputList { $items = New-Object System.Collections.Generic.List[object]; ,$items; 'tail' }
function Get-SafeMultiOutputForm { $result = Get-MultiOutputList; return @($result) }
function Get-MultiOutputIndexForm { $result = Get-MultiOutputList; return @($result[0]) }
function Get-MultiOutputBranchList([bool]$Early = $true) { $items = New-Object System.Collections.Generic.List[object]; if ($Early) { return ,$items }; ,$items; 'tail' }
function Get-MultiOutputBranchForm { $result = Get-MultiOutputBranchList; return @($result) }
function Show-MultiOutputStreamSink { param([Parameter(ValueFromPipeline = $true)]$Entry) process { return @($Entry) } }; function Invoke-MultiOutputStream { Get-MultiOutputList | Show-MultiOutputStreamSink }
function Get-MultiOutputRewrapList { $result = Get-MultiOutputList; return $result }; function Show-MultiOutputRewrapSink { param([Parameter(ValueFromPipeline = $true)]$Entry) process { return @($Entry) } }; function Invoke-MultiOutputRewrap { Get-MultiOutputRewrapList | Show-MultiOutputRewrapSink }
function Get-MultiOutputParenList { return (Get-MultiOutputList) }; function Show-MultiOutputParenSink { param([Parameter(ValueFromPipeline = $true)]$Entry) process { return @($Entry) } }; function Invoke-MultiOutputParen { Get-MultiOutputParenList | Show-MultiOutputParenSink }
function Get-MultiOutputRedirectedList { $items = New-Object System.Collections.Generic.List[object]; ,$items; 'tail' > $null }
function Get-MultiOutputRedirectedForm { $result = Get-MultiOutputRedirectedList; return @($result) }
function Get-SafeFlowOrderForm { $items = @(); $copy = $items; $items = New-Object System.Collections.Generic.List[object]; return @($copy) }
function Get-FlowOrderLoopForm { $items = @(); foreach ($round in 1..2) { $copy = $items; $items = New-Object System.Collections.Generic.List[object] }; return @($copy) }
function Get-FlowOrderTwiceForm { $items = New-Object System.Collections.Generic.List[object]; $copy = $items; $items = New-Object System.Collections.Generic.List[object]; return @($copy) }
function Get-FlowOrderOuterForm { $items = Get-NoEnumerateList; function Get-FlowOrderInnerForm { $copy = $items; $items = New-Object System.Collections.Generic.List[object]; return @($copy) }; Get-FlowOrderInnerForm }
function Show-FlowOrderParamForm($Items) { $copy = $Items; $Items = New-Object System.Collections.Generic.List[object]; return @($copy) }; function Invoke-FlowOrderParam { $list = New-Object System.Collections.Generic.List[object]; Show-FlowOrderParamForm $list }
'@
    $binderGateFixtureFindings = Find-BRAVOObjectListArraySubexpression -Source @(
        [pscustomobject]@{ Name = 'fixture'; Text = $binderGateFixture },
        [pscustomobject]@{ Name = 'fixture-global'; Text = '$global:BinderGateShared = New-Object System.Collections.Generic.List[object]' },
        [pscustomobject]@{ Name = 'fixture-typed'; Text = 'function Show-SharedName([object[]]$Items) { return @($Items) }' },
        [pscustomobject]@{ Name = 'fixture-output'; Text = ('function Get-SharedOutput { $items = New-Object System.Collections.Generic.List[object]; return ,$items }' + "`n" +
                'function Get-DotSourcedOutput { $items = New-Object System.Collections.Generic.List[object]; return ,$items }') })
    # Знахідки поза основною фікстурою (fixture-global, fixture-typed,
    # fixture-output) — хибні спрацювання: ці файли безпечні самі по собі.
    $binderGateFixtureLines = @($binderGateFixtureFindings | ForEach-Object {
            $findingParts = $_ -split ':'
            if ($findingParts[0] -eq 'fixture') { [string][int]$findingParts[1] } else { $findingParts[0] + ':' + $findingParts[1] }
        } | Sort-Object { if ($_ -match '^\d+$') { [int]$_ } else { [int]::MaxValue } })
    Test-BRAVOCondition `
        -Condition (($binderGateFixtureLines -join ',') -eq '2,3,4,5,8,14,15,18,19,20,21,22,27,28,29,32,36,39,40,41,43,45,47,51,52,55,61,68,70,73,74,75,77,78,81,83,84,85,88,89,90,91,95,97,98,102,104,105,107,111,113,117,124,127,128,131,134,136,140,142,143,144,145,147,149,150,151,152') `
        -Name "Governance/GenericObjectListBinderGuardIsMeaningful" `
        -Failure ("detector binder-гейту має знаходити рівно рядки 2,3,4,5,8,14,15,18,19,20,21,22,27,28,29,32,36,39,40,41,43,45,47,51,52,55,61,68,70,73,74,75,77,78,81,83,84,85,88,89,90,91,95,97,98,102,104,105,107,111,113,117,124,127,128,131,134,136,140,142,143,144,145,147,149,150,151,152 синтетичної фікстури (14-19 — форми всередині обгортки Invoke-BRAVO<X> після T010; 20-22 — список у властивості й елементі словника; 27-43 — форми з review PR #259; 45-81 — класи потокової моделі з другого раунду review; 83-102 — значення операторів, ключі, (,`$x), `$( ) і W-змінна; 104-127 — третій раунд: splat, конвеєр, аліаси команд, `$script: проти `$global:, вихід за визначенням; 128-137 — четвертий раунд: ланцюгове присвоєння, Write-Output -NoEnumerate, `$w[0], затінення лише домінуючим присвоєнням; 138-152 — кардинальність виходу і порядок виконання) " +
            "(небезпечні форми) і не знаходити безпечні; фактично: " +
            $(if ($binderGateFixtureFindings.Count -gt 0) { $binderGateFixtureFindings -join '; ' } else { '<нічого>' }))

    # --- Governance/GenericObjectListBinderPremisesHold ---
    # Рантайм-передумови моделі на цьому хості (у Windows CI — PS 5.1): що
    # детектор вважає небезпечним — справді кидає ArgumentException, що
    # безпечним — ні. Код — рядки, тож сам guard їх як live-входження не
    # бачить; функції живуть лише в дочірньому scope проби. Кожна проба
    # самодостатня під Set-StrictMode -Version Latest, а будь-який інший
    # виняток — названий провал саме цієї проби, а не Fatal усього прогону.
    $binderGatePremises = @(
        @{ Throws = $true; Code = '$l = New-Object System.Collections.Generic.List[object]; @($l)' },
        @{ Throws = $true; Code = '$l = Microsoft.PowerShell.Utility\New-Object -ArgumentList 4 -TypeName System.Collections.Generic.List[object]; @($l)' },
        @{ Throws = $true; Code = '[psobject]$l = New-Object System.Collections.Generic.List[object]; @($l)' },
        @{ Throws = $true; Code = '$h = @{}; $h.P = New-Object System.Collections.Generic.List[object]; $l = $h.P; @($l)' },
        @{ Throws = $true; Code = 'function Get-L { $l = New-Object System.Collections.Generic.List[object]; ,$l }; function Get-P { Get-L }; $l = Get-P; @($l)' },
        @{ Throws = $true; Code = 'function Show-L { param([Alias(''Value'')]$Items) @($Items) }; function Send-L($Relay) { Show-L -Value $Relay }; Send-L -Relay (New-Object System.Collections.Generic.List[object])' },
        @{ Throws = $false; Code = '$l = [System.Collections.Generic.List[object]]::new(); @($l)' },
        @{ Throws = $false; Code = '[object[]]$l = New-Object System.Collections.Generic.List[object]; @($l)' },
        @{ Throws = $false; Code = '$l = New-Object System.Text.StringBuilder -ArgumentList ''System.Collections.Generic.List[object]''; @($l)' },
        @{ Throws = $false; Code = 'function Get-L { $l = New-Object System.Collections.Generic.List[object]; $x = ,$l; return ''safe'' }; $l = Get-L; @($l)' },
        @{ Throws = $false; Code = 'function Get-L { $l = New-Object System.Collections.Generic.List[object]; ,$l }; function Get-P { return (Get-L) }; $l = Get-P; @($l)' },
        @{ Throws = $false; Code = '$l = New-Object System.Collections.Generic.List[psobject]; @($l)' },
        @{ Throws = $true; Code = '$l = if ($true) { New-Object System.Collections.Generic.List[object] }; @($l)' },
        @{ Throws = $false; Code = '$s = New-Object System.Collections.Generic.List[object]; $l = if ($true) { $s }; @($l)' },
        @{ Throws = $true; Code = '$h = @{}; $h[''K''] = New-Object System.Collections.Generic.List[object]; @($h.K)' },
        @{ Throws = $true; Code = 'function Get-L { $l = New-Object System.Collections.Generic.List[object]; return (,$l) }; $l = Get-L; @($l)' },
        @{ Throws = $true; Code = 'function Get-L { $l = New-Object System.Collections.Generic.List[object]; $w = ,$l; return $w }; $l = Get-L; @($l)' },
        @{ Throws = $false; Code = '$s = New-Object System.Collections.Generic.List[object]; $l = (,$s); @($l)' },
        @{ Throws = $true; Code = 'function Show-L($Items) { @($Items) }; $p = @{ Items = New-Object System.Collections.Generic.List[object] }; Show-L @p' },
        @{ Throws = $true; Code = 'function Show-L { param([Parameter(ValueFromPipeline = $true)]$Items) process { @($Items) } }; New-Object System.Collections.Generic.List[object] | Show-L' },
        @{ Throws = $false; Code = 'function Show-L { param([Parameter(ValueFromPipeline = $true)]$Items) process { @($Items) } }; $s = New-Object System.Collections.Generic.List[object]; $s.Add(1); $s | Show-L' },
        @{ Throws = $true; Code = 'function Show-L($Items) { @($Items) }; Set-Alias -Name Show-A -Value Show-L; Show-A -Items (New-Object System.Collections.Generic.List[object])' },
        @{ Throws = $false; Code = '$script:BinderGatePremise = New-Object System.Collections.Generic.List[object]; $global:BinderGatePremise = @(); @($global:BinderGatePremise); Remove-Variable -Name BinderGatePremise -Scope Global' },
        @{ Throws = $true; Code = '$outer = $inner = New-Object System.Collections.Generic.List[object]; @($outer)' },
        @{ Throws = $false; Code = '$outer = [object[]]$inner = New-Object System.Collections.Generic.List[object]; @($outer)' },
        @{ Throws = $true; Code = 'function Get-L { $l = New-Object System.Collections.Generic.List[object]; Write-Output -NoEnumerate $l }; $l = Get-L; @($l)' },
        @{ Throws = $false; Code = 'function Get-L { $l = New-Object System.Collections.Generic.List[object]; Write-Output $l }; $l = Get-L; @($l)' },
        @{ Throws = $true; Code = '$s = New-Object System.Collections.Generic.List[object]; $w = ,$s; @($w[0])' },
        @{ Throws = $true; Code = 'function Get-O { $items = New-Object System.Collections.Generic.List[object]; function Get-I { if ($false) { $items = @() }; @($items) }; Get-I }; Get-O' },
        @{ Throws = $false; Code = 'function Get-O { $items = New-Object System.Collections.Generic.List[object]; function Get-I { $items = @(); @($items) }; Get-I }; Get-O' },
        @{ Throws = $false; Code = 'function Get-L { $l = New-Object System.Collections.Generic.List[object]; ,$l; ''tail'' }; $v = Get-L; @($v)' },
        @{ Throws = $true; Code = 'function Get-L { $l = New-Object System.Collections.Generic.List[object]; ,$l; ''tail'' }; $v = Get-L; @($v[0])' },
        @{ Throws = $true; Code = 'function Get-L { $l = New-Object System.Collections.Generic.List[object]; ,$l; ''tail'' }; function Show-L { param([Parameter(ValueFromPipeline = $true)]$Items) process { @($Items) } }; Get-L | Show-L' },
        @{ Throws = $true; Code = 'function Get-L { $l = New-Object System.Collections.Generic.List[object]; ,$l; ''tail'' > $null }; $v = Get-L; @($v)' },
        @{ Throws = $false; Code = '$items = @(); $copy = $items; $items = New-Object System.Collections.Generic.List[object]; @($copy)' },
        @{ Throws = $true; Code = '$items = @(); foreach ($r in 1..2) { $copy = $items; $items = New-Object System.Collections.Generic.List[object] }; @($copy)' },
        @{ Throws = $true; Code = '$outer = $inner = New-Object System.Collections.Generic.List[object]; @($inner)' })
    $binderGatePremiseMismatches = @(foreach ($binderGatePremise in $binderGatePremises) {
            $binderGatePremiseOutcome = 'не кидає'
            try { $null = & ([scriptblock]::Create('Set-StrictMode -Version Latest; ' + $binderGatePremise.Code)) } catch {
                # ArgumentException може прийти загорнутою: шукаємо по ланцюгу InnerException.
                $binderGatePremiseOutcome = $_.Exception.GetType().FullName
                $binderGatePremiseException = $_.Exception
                while ($null -ne $binderGatePremiseException) {
                    if ($binderGatePremiseException -is [System.ArgumentException]) { $binderGatePremiseOutcome = 'System.ArgumentException'; break }
                    $binderGatePremiseException = $binderGatePremiseException.InnerException
                }
            }
            if (($binderGatePremiseOutcome -eq 'System.ArgumentException') -ne $binderGatePremise.Throws) { $binderGatePremise.Code + ' => ' + $binderGatePremiseOutcome }
        })
    Test-BRAVOCondition `
        -Condition ($binderGatePremiseMismatches.Count -eq 0) `
        -Name "Governance/GenericObjectListBinderPremisesHold" `
        -Failure ("рантайм не збігається з моделлю детектора binder-гейту (джерела, перенос, безпечні форми): " + ($binderGatePremiseMismatches -join '; '))
}

# =====================================================================
# Точний відкат Update-BRAVOServer.ps1 (#289)
# =====================================================================
# Раніше відкат копіював backup ПОВЕРХ runtime без видалення: файли нового
# релізу лишались, старий RUNTIME_MANIFEST.json їх не знав, а guard блокував
# Archive/Maintenance/Health/DataRestore кодом 33. Логіка набору файлів тепер у
# deploy\BRAVO.Deploy.Rollback.ps1 (без robocopy) і виконується тут реально, на
# будь-якій ОС. Блок — у власній області (& { ... }) за конвенцією #163.
& {
    $rollbackPath = Join-Path (Join-Path $root 'deploy') 'BRAVO.Deploy.Rollback.ps1'
    $updaterText = [IO.File]::ReadAllText((Join-Path (Join-Path $root 'deploy') 'Update-BRAVOServer.ps1'), [Text.Encoding]::UTF8)
    . $rollbackPath

    $sandbox = Join-Path ([IO.Path]::GetTempPath()) ('bravo_rb289_' + [guid]::NewGuid().ToString('N'))
    $utf8 = New-Object System.Text.UTF8Encoding($false)
    $utf8Bom = New-Object System.Text.UTF8Encoding($true)
    function Write-RbFile { param([string]$Root, [string]$Rel, [string]$Text)
        $full = Join-Path $Root ($Rel -replace '\\', [IO.Path]::DirectorySeparatorChar)
        $dir = [IO.Path]::GetDirectoryName($full)
        if (-not [IO.Directory]::Exists($dir)) { [void][IO.Directory]::CreateDirectory($dir) }
        # Згенеровані .ps1 пишемо з BOM: Windows PowerShell 5.1 без BOM читає файл
        # в ANSI-кодовій сторінці (cp1251), і не-ASCII шлях у тексті ламає парсинг.
        $enc = if ($Rel -like '*.ps1') { $utf8Bom } else { $utf8 }
        [IO.File]::WriteAllText($full, $Text, $enc)
    }
    function Write-RbManifest { param([string]$Root, [string[]]$Rels)
        $files = [ordered]@{}
        foreach ($r in $Rels) {
            $files[$r] = Get-BRAVODeployFileSha256 -Path (Join-Path $Root ($r -replace '\\', [IO.Path]::DirectorySeparatorChar))
        }
        Write-RbFile -Root $Root -Rel 'RUNTIME_MANIFEST.json' -Text ((@{ schemaVersion = 1; files = $files } | ConvertTo-Json -Depth 4))
    }
    function Read-RbFile { param([string]$Root, [string]$Rel)
        $full = Join-Path $Root ($Rel -replace '\\', [IO.Path]::DirectorySeparatorChar)
        if (-not [IO.File]::Exists($full)) { return $null }
        return [IO.File]::ReadAllText($full)
    }
    function Copy-RbTree { param([string]$From, [string]$To)
        # Імітація розгортання/backup поверх (без видалення), з виключеннями.
        foreach ($f in [IO.Directory]::GetFiles($From, '*', [IO.SearchOption]::AllDirectories)) {
            $rel = $f.Substring($From.Length + 1)
            $key = ConvertTo-BRAVODeployRelativeKey -Path $rel
            if (Test-BRAVODeployPathExcluded -RelativeKey $key -ExcludeFiles $script:RbExF -ExcludeDirs $script:RbExD) { continue }
            $dst = Join-Path $To $rel
            $d = [IO.Path]::GetDirectoryName($dst)
            if (-not [IO.Directory]::Exists($d)) { [void][IO.Directory]::CreateDirectory($d) }
            [IO.File]::Copy($f, $dst, $true)
        }
    }
    $script:RbExF = @('BRAVO.config', 'BRAVO.local.config', 'TOOLS_INTEGRITY.json', 'WinSCP.ini', 'BRAVO_OPERATION.lock')
    $script:RbExD = @('LOGS', 'MODEL', 'BLOG', 'BRAVOEXCH', 'BAZA', 'BAZA_WWW', 'artifacts')

    try {
        $rt = Join-Path $sandbox 'runtime'; $new = Join-Path $sandbox 'staged'; $bak = Join-Path $sandbox 'backup'

        # --- старий реліз: A, B, D (+ manifest); site-стан оператора ---
        Write-RbFile $rt 'A.ps1' 'A-old'
        Write-RbFile $rt 'B.ps1' 'B-old'
        Write-RbFile $rt 'modules\M\D.psm1' 'D-old'
        Write-RbManifest -Root $rt -Rels @('A.ps1', 'B.ps1', 'modules\M\D.psm1')
        Write-RbFile $rt 'BRAVO.local.config' 'site-old'
        Write-RbFile $rt 'BRAVO.config' 'cfg-old'
        Write-RbFile $rt 'LOGS\x.log' 'log-old'
        Write-RbFile $rt 'MODEL\state.dat' 'model-old'
        Write-RbFile $rt 'notes_operator.txt' 'op-old'
        Write-RbFile $rt 'sitelocal\custom.txt' 'site-script'   # файл оператора поза manifest

        # --- backup (як robocopy, LOGS виключено) ---
        $script:RbExD = @('LOGS')   # backup виключає лише LOGS
        Copy-RbTree -From $rt -To $bak
        $script:RbExD = @('LOGS', 'MODEL', 'BLOG', 'BRAVOEXCH', 'BAZA', 'BAZA_WWW', 'artifacts')

        # --- новий реліз: A, B змінено, C додано, D видалено ---
        Write-RbFile $new 'A.ps1' 'A-new'
        Write-RbFile $new 'B.ps1' 'B-new'
        Write-RbFile $new 'C.ps1' 'C-new'
        Write-RbFile $new 'deploy\E.ps1' 'E-new'
        Write-RbFile $new 'docs\NEW.md' 'doc-new'
        Write-RbFile $new 'BRAVO.config' 'cfg-NEW-from-artifact'
        Write-RbManifest -Root $new -Rels @('A.ps1', 'B.ps1', 'C.ps1', 'deploy\E.ps1')

        # --- розгортання поверх (без видалення) + дія оператора/сервера ---
        Copy-RbTree -From $new -To $rt
        Remove-Item -LiteralPath (Join-Path $rt 'modules\M\D.psm1') -Force   # "новий реліз видалив D"
        Write-RbFile $rt 'LOGS\x.log' 'log-grew-after-deploy'
        Write-RbFile $rt 'BRAVO.local.config' 'site-edited-after-deploy'

        $before = Test-BRAVODeployRuntimeMatchesManifest -RuntimeRoot $rt -ManifestPath (Join-Path $bak 'RUNTIME_MANIFEST.json')
        Test-BRAVOCondition `
            -Condition (-not $before.IsMatch) `
            -Name "Rollback/PremiseNewReleaseBreaksOldManifest" `
            -Failure "передумова тесту: розгорнутий новий реліз мусить розходитись зі старим manifest (C, E, A, B, D), інакше тест порожній"

        $rep = Invoke-BRAVODeployExactRestore -RuntimeRoot $rt -BackupRoot $bak -StagedRoot $new `
            -ExcludeFiles $script:RbExF -ExcludeDirs $script:RbExD
        $after = Test-BRAVODeployRuntimeMatchesManifest -RuntimeRoot $rt -ManifestPath (Join-Path $bak 'RUNTIME_MANIFEST.json')

        Test-BRAVOCondition `
            -Condition (@($rep.Errors).Count -eq 0 -and (Read-RbFile $rt 'A.ps1') -eq 'A-old' -and (Read-RbFile $rt 'B.ps1') -eq 'B-old') `
            -Name "Rollback/ChangedFilesRestoredToOldContent" `
            -Failure "після відкату A і B мусять бути старими (A-old/B-old), помилок відновлення немає"

        Test-BRAVOCondition `
            -Condition ($null -eq (Read-RbFile $rt 'C.ps1') -and $null -eq (Read-RbFile $rt 'deploy\E.ps1') -and $null -eq (Read-RbFile $rt 'docs\NEW.md')) `
            -Name "Rollback/FilesAddedByNewReleaseRemoved" `
            -Failure "файли, додані новим релізом (C.ps1, deploy\E.ps1, docs\NEW.md), мусять зникнути — інакше guard дасть exit 33 (#289)"

        Test-BRAVOCondition `
            -Condition ((Read-RbFile $rt 'modules\M\D.psm1') -eq 'D-old') `
            -Name "Rollback/FileDeletedByNewReleaseIsRestored" `
            -Failure "файл D, якого немає після нового релізу, мусить повернутися зі старого комплекту"

        Test-BRAVOCondition `
            -Condition ($after.IsMatch -and @($after.Problems).Count -eq 0) `
            -Name "Rollback/RuntimeEqualsOldManifestAfterRollback" `
            -Failure ("runtime після відкату мусить збігатися зі старим manifest і не мати сторонніх скриптів (guard-критерій): " + (@($after.Problems) -join '; '))

        Test-BRAVOCondition `
            -Condition (
                (Read-RbFile $rt 'BRAVO.local.config') -eq 'site-edited-after-deploy' -and
                (Read-RbFile $rt 'BRAVO.config') -eq 'cfg-old' -and
                (Read-RbFile $rt 'LOGS\x.log') -eq 'log-grew-after-deploy' -and
                (Read-RbFile $rt 'MODEL\state.dat') -eq 'model-old' -and
                (Read-RbFile $rt 'notes_operator.txt') -eq 'op-old' -and
                (Read-RbFile $rt 'sitelocal\custom.txt') -eq 'site-script'
            ) `
            -Name "Rollback/OperatorOwnedStateSurvivesUntouched" `
            -Failure "відкат не має чіпати BRAVO.local.config, BRAVO.config, LOGS, MODEL, файли й каталоги оператора (контракт власності розгортання)"

        # Верифікація має ловити і зайвий скрипт, і зміну вмісту (loud failure).
        Write-RbFile $rt 'leftover.ps1' 'x'
        $v1 = Test-BRAVODeployRuntimeMatchesManifest -RuntimeRoot $rt -ManifestPath (Join-Path $bak 'RUNTIME_MANIFEST.json')
        Remove-Item -LiteralPath (Join-Path $rt 'leftover.ps1') -Force
        Write-RbFile $rt 'A.ps1' 'A-tampered'
        $v2 = Test-BRAVODeployRuntimeMatchesManifest -RuntimeRoot $rt -ManifestPath (Join-Path $bak 'RUNTIME_MANIFEST.json')
        Test-BRAVOCondition `
            -Condition (-not $v1.IsMatch -and -not $v2.IsMatch) `
            -Name "Rollback/VerificationDetectsStrayScriptAndHashDrift" `
            -Failure "верифікація відкату мусить відхиляти сторонній скрипт і розбіжність хешу"
    } finally {
        if (Test-Path -LiteralPath $sandbox) { Remove-Item -LiteralPath $sandbox -Recurse -Force -ErrorAction SilentlyContinue }
    }

    # --- небезпечні ключі manifest: відкат падає ГУЧНО й нічого не чіпає поза коренем ---
    $sb2 = Join-Path ([IO.Path]::GetTempPath()) ('bravo_rb289b_' + [guid]::NewGuid().ToString('N'))
    try {
        $rt2 = Join-Path (Join-Path $sb2 'a\b') 'runtime'; $st2 = Join-Path $sb2 'staged'; $bk2 = Join-Path $sb2 'backup'
        Write-RbFile $rt2 'A.ps1' 'A'
        Write-RbFile $bk2 'A.ps1' 'A'
        Write-RbManifest -Root $bk2 -Rels @('A.ps1')
        $canary = Join-Path $sb2 'X'
        [IO.File]::WriteAllText($canary, 'canary')
        $badKeys = @('..\..\X', '..\..\..\X', 'C:\x', '\\srv\share\x', '/etc/x', 'a\..\..\X')
        $allRejected = $true; $reasons = @()
        foreach ($bad in $badKeys) {
            Write-RbFile $st2 'A.ps1' 'A'
            $json = (@{ schemaVersion = 1; files = @{ 'A.ps1' = 'X'; $bad = 'X' } } | ConvertTo-Json -Depth 4)
            [IO.File]::WriteAllText((Join-Path $st2 'RUNTIME_MANIFEST.json'), $json)
            $threw = $false
            try {
                [void](Invoke-BRAVODeployExactRestore -RuntimeRoot $rt2 -BackupRoot $bk2 -StagedRoot $st2 `
                    -ExcludeFiles $script:RbExF -ExcludeDirs $script:RbExD)
            } catch { $threw = $true }
            if (-not $threw) { $allRejected = $false; $reasons += $bad }
        }
        Test-BRAVOCondition `
            -Condition ($allRejected -and (Read-RbFile $sb2 'X') -eq 'canary') `
            -Name "Rollback/UnsafeManifestKeysRejectedLoudlyAndNothingOutsideRootTouched" `
            -Failure ("ключі manifest з '..', диском, UNC чи коренем мусять давати виняток (відкат не вдався), а файли поза RuntimeRoot — лишатись; не відхилено: " + ($reasons -join ', '))
        $resolverThrew = $false
        try { [void](Resolve-BRAVODeployTargetPath -Root $rt2 -Key 'sub/../../../X') } catch { $resolverThrew = $true }
        $resolverOk = ((Resolve-BRAVODeployTargetPath -Root $rt2 -Key 'sub/f.ps1').Length -gt $rt2.Length)
        Test-BRAVOCondition `
            -Condition ($resolverThrew -and $resolverOk) `
            -Name "Rollback/ResolvedTargetMustStayUnderRoot" `
            -Failure "Resolve-BRAVODeployTargetPath мусить відхиляти шлях, що виходить за корінь, і приймати вкладений"

        # P3: виключені каталоги не обходяться при верифікації.
        $rt3 = Join-Path $sb2 'rt3'
        Write-RbFile $rt3 'A.ps1' 'A'
        Write-RbManifest -Root $rt3 -Rels @('A.ps1')
        Write-RbFile $rt3 'LOGS\deep\stray.ps1' 'x'
        Write-RbFile $rt3 'MODEL\stray2.ps1' 'x'
        $okExcl = Test-BRAVODeployRuntimeMatchesManifest -RuntimeRoot $rt3 -ManifestPath (Join-Path $rt3 'RUNTIME_MANIFEST.json') -ExcludeDirs $script:RbExD
        $walked = @(Get-BRAVODeployTreeKeys -Root $rt3 -ExcludeDirs $script:RbExD)
        Write-RbFile $rt3 'other\stray3.ps1' 'x'
        $badOther = Test-BRAVODeployRuntimeMatchesManifest -RuntimeRoot $rt3 -ManifestPath (Join-Path $rt3 'RUNTIME_MANIFEST.json') -ExcludeDirs $script:RbExD
        Test-BRAVOCondition `
            -Condition ($okExcl.IsMatch -and -not ($walked -match '^(LOGS|MODEL)/') -and -not $badOther.IsMatch) `
            -Name "Rollback/VerificationSkipsExcludedDirsButStillCatchesStrayScripts" `
            -Failure "верифікація мусить не заходити у виключені каталоги (LOGS/MODEL...), але ловити сторонні скрипти в решті дерева"
        # Поведінково «не зайшли» на Windows/root не довести (недоступний каталог
        # не відтворюється без ACL), тому структурно: рекурсія пропускає виключені каталоги.
        $rollbackSrc = [IO.File]::ReadAllText($rollbackPath, [Text.Encoding]::UTF8)
        Test-BRAVOCondition `
            -Condition ($rollbackSrc.Contains('if (-not $skip) { $stack.Push($sub) }') -and -not $rollbackSrc.Contains('SearchOption]::AllDirectories')) `
            -Name "Rollback/TreeWalkDoesNotEnterExcludedDirs" `
            -Failure "обхід дерева в BRAVO.Deploy.Rollback.ps1 мусить пропускати виключені каталоги цілком (не GetFiles AllDirectories): величезний/недоступний LOGS/MODEL/BAZA не має валити відкат"
    } finally {
        if (Test-Path -LiteralPath $sb2) { Remove-Item -LiteralPath $sb2 -Recurse -Force -ErrorAction SilentlyContinue }
    }

    # --- поведінкова перевірка оркестратора відкату (рев'ю merge train) ---
    # Invoke-BRAVODeployUpdaterRollback виконується реально: фейкові
    # BRAVO_RUNTIME_GUARD.ps1/BRAVO_SETUP.ps1 у старому комплекті пишуть журнал
    # викликів і повертають задані коди. Перевіряється: Scheduler і ValidateOnly
    # перереєструються зі ВІДНОВЛЕНОГО комплекту після guard; exit 10 (PASS WITH
    # WARNING) не є збоєм відкату; ненульовий guard, збій Scheduler чи
    # ValidateOnly і чужа VERSION.json дають проблему відкату (=> exit 2).
    $sb3 = Join-Path ([IO.Path]::GetTempPath()) ('bravo_rb289c_' + [guid]::NewGuid().ToString('N'))
    $script:RbPrevCtl = $env:BRAVO_RB_CTL; $script:RbPrevLog = $env:BRAVO_RB_LOG
    try {
        $orchAst = [System.Management.Automation.Language.Parser]::ParseInput($updaterText, [ref]$null, [ref]$null)
        $orchFn = $orchAst.Find({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Invoke-BRAVODeployUpdaterRollback' }, $true)
        . ([scriptblock]::Create($orchFn.Extent.Text))
        function Write-Note { param([string]$T) }
        # Паузу завдань перевіряє блок Deploy/Quiesce* нижче.
        $script:OrchRunning = @()
        $script:OrchNewer = $null
        $script:OrchNotDisabled = @()
        function Suspend-BRAVODeployUpdaterTask { param([switch]$AfterSetup)
            $script:OrchNotDisabled
            if ($AfterSetup) { [IO.File]::AppendAllText($env:BRAVO_RB_LOG, ('suspend-after-setup' + [Environment]::NewLine)) } }
        function Wait-BRAVODeployUpdaterTask { $script:OrchRunning }
        $script:OrchRemoveFailed = @()
        function Remove-BRAVODeployUpdaterNewTask { $script:OrchRemoveFailed }
        function Get-BRAVODeployUpdaterNewerVersion { param([string]$Version) $script:OrchNewer }
        # Скрипти комплекту справді запускаються дочірнім powershell.exe.
        . (Join-Path (Join-Path $root 'deploy') 'BRAVO.Deploy.Version.ps1')
        $orchLog = Join-Path $sb3 'calls.log'
        $orchCtl = Join-Path $sb3 'codes.json'
        # Шляхи передаються у фейкові скрипти через змінні середовища, а не
        # вбудовуються в текст коду: не-ASCII шлях TEMP не має ламати літерал.
        $env:BRAVO_RB_CTL = $orchCtl; $env:BRAVO_RB_LOG = $orchLog
        $orchGuard = "`$c = [IO.File]::ReadAllText(`$env:BRAVO_RB_CTL) | ConvertFrom-Json`r`n" +
            "[IO.File]::AppendAllText(`$env:BRAVO_RB_LOG, ('guard:' + (Get-Location).Path + [Environment]::NewLine))`r`nexit [int]`$c.Guard`r`n"
        $orchSetup = "param([string]`$Action, [switch]`$ValidateOnly, [switch]`$NoPause)`r`n" +
            "`$c = [IO.File]::ReadAllText(`$env:BRAVO_RB_CTL) | ConvertFrom-Json`r`n" +
            "`$m = if (`$ValidateOnly) { 'ValidateOnly' } else { `$Action }`r`n" +
            "[IO.File]::AppendAllText(`$env:BRAVO_RB_LOG, ('setup:' + `$m + ':' + (Get-Content -LiteralPath (Join-Path (Get-Location).Path 'VERSION.json') -Raw | ConvertFrom-Json).packageVersion + [Environment]::NewLine))`r`n" +
            "exit [int]`$c.`$m`r`n"
        $orchRun = {
            param([int]$Guard, [int]$Scheduler, [int]$Validate, [string]$StagedVersion)
            if (Test-Path -LiteralPath $sb3) { Remove-Item -LiteralPath $sb3 -Recurse -Force }
            [void][IO.Directory]::CreateDirectory($sb3)
            $RuntimeRoot = Join-Path $sb3 'runtime'; $BackupRoot = Join-Path $sb3 'backup'; $staged = Join-Path $sb3 'staged'
            $excludeFiles = $script:RbExF; $excludeDirs = $script:RbExD
            $currentVersion = [pscustomobject]@{ packageVersion = '5.2.0' }
            Write-RbFile $sb3 'codes.json' ((@{ Guard = $Guard; Scheduler = $Scheduler; ValidateOnly = $Validate } | ConvertTo-Json))
            Write-RbFile $RuntimeRoot 'BRAVO_RUNTIME_GUARD.ps1' $orchGuard
            Write-RbFile $RuntimeRoot 'BRAVO_SETUP.ps1' $orchSetup
            Write-RbFile $RuntimeRoot 'A.ps1' 'A-old'
            Write-RbFile $RuntimeRoot 'VERSION.json' '{"packageVersion":"5.2.0"}'
            Write-RbManifest -Root $RuntimeRoot -Rels @('BRAVO_RUNTIME_GUARD.ps1', 'BRAVO_SETUP.ps1', 'A.ps1', 'VERSION.json')
            Copy-RbTree -From $RuntimeRoot -To $BackupRoot
            if ($StagedVersion) { Write-RbFile $BackupRoot 'VERSION.json' ('{"packageVersion":"' + $StagedVersion + '"}') }
            Write-RbFile $staged 'A.ps1' 'A-new'
            Write-RbFile $staged 'C.ps1' 'C-new'
            Write-RbFile $staged 'VERSION.json' '{"packageVersion":"5.3.0"}'
            Write-RbManifest -Root $staged -Rels @('A.ps1', 'C.ps1', 'VERSION.json')
            Copy-RbTree -From $staged -To $RuntimeRoot
            $script:RollbackProblems = @('not-run')
            Invoke-BRAVODeployUpdaterRollback | Out-Null
            $calls = @()
            if ([IO.File]::Exists($orchLog)) { $calls = @([IO.File]::ReadAllLines($orchLog) | Where-Object { $_ }) }
            return [pscustomobject]@{
                Problems = @($script:RollbackProblems)
                Calls = $calls
                RuntimeRoot = $RuntimeRoot
                A = (Read-RbFile $RuntimeRoot 'A.ps1')
                C = (Read-RbFile $RuntimeRoot 'C.ps1')
            }
        }

        $okRun = & $orchRun 0 0 0 ''
        Test-BRAVOCondition `
            -Condition (
                @($okRun.Problems).Count -eq 0 -and $okRun.A -eq 'A-old' -and $null -eq $okRun.C -and
                @($okRun.Calls).Count -eq 4 -and $okRun.Calls[0] -like 'guard:*' -and
                $okRun.Calls[1] -eq 'setup:Scheduler:5.2.0' -and $okRun.Calls[2] -eq 'suspend-after-setup' -and
                $okRun.Calls[3] -eq 'setup:ValidateOnly:5.2.0'
            ) `
            -Name "Rollback/UpdaterOrchestrationReRegistersSchedulerFromRestoredKit" `
            -Failure "успішний відкат: без проблем, A старий, C видалено, guard -> Scheduler -> ValidateOnly зі старого комплекту (5.2.0); Problems=$(@($okRun.Problems) -join ' | ') Calls=$(@($okRun.Calls) -join ' | ')"

        $warnRun = & $orchRun 0 10 10 ''
        Test-BRAVOCondition `
            -Condition (@($warnRun.Problems).Count -eq 0 -and @($warnRun.Calls).Count -eq 4) `
            -Name "Rollback/UpdaterOrchestrationAcceptsSetupWarningExit10" `
            -Failure "BRAVO_SETUP exit 10 (PASS WITH WARNING) після відкату не є збоєм відкату; Problems=$(@($warnRun.Problems) -join ' | ')"

        $guardRun = & $orchRun 33 0 0 ''
        $schedRun = & $orchRun 0 1 0 ''
        $validRun = & $orchRun 0 0 1 ''
        $verRun = & $orchRun 0 0 0 '5.3.0'
        Test-BRAVOCondition `
            -Condition (
                @($guardRun.Problems | Where-Object { $_ -like 'guard*33' }).Count -eq 1 -and
                @($schedRun.Problems | Where-Object { $_ -like '*Scheduler*exit 1' }).Count -eq 1 -and
                @($validRun.Problems | Where-Object { $_ -like '*ValidateOnly*exit 1' }).Count -eq 1 -and
                @($verRun.Problems | Where-Object { $_ -like 'VERSION.json*' }).Count -eq 1
            ) `
            -Name "Rollback/UpdaterOrchestrationReportsEveryFailedStep" `
            -Failure "кожен збій після відновлення (guard, Scheduler, ValidateOnly, VERSION.json) мусить ставати проблемою відкату (=> exit 2); guard=$(@($guardRun.Problems) -join ' | ') sched=$(@($schedRun.Problems) -join ' | ') valid=$(@($validRun.Problems) -join ' | ') ver=$(@($verRun.Problems) -join ' | ')"

        $restoredFlags = @(
            foreach ($case in @(@(0, 1, 0), @(0, 0, 1), @(33, 0, 0), @(0, 0, 0))) {
                [void](& $orchRun $case[0] $case[1] $case[2] '')
                [int]$script:RollbackKitRestored
            }) -join ''
        Test-BRAVOCondition `
            -Condition ($restoredFlags -eq '1100' -and
                $updaterText.Contains("if (`$script:RollbackKitRestored -and -not `$script:NewTaskRemovalFailed) { return 'Untouched' }") -and
                [regex]::Matches($updaterText, 'ФАЙЛИ ВІДНОВЛЕНО').Count -eq 2) `
            -Name "Rollback/RestoredFilesWithFailedSetupCheckAreNotReportedAsUnknown" `
            -Failure "файли == попередній комплект і не пройшов лише BRAVO_SETUP: повідомлення каже «файли відновлено», а не «невизначений стан»; збій guard - ні (flags=$restoredFlags)"

        $script:OrchRemoveFailed = @('не прибрано нове завдання X')
        $removeRun = & $orchRun 0 0 0 ''
        $removeFlags = '' + [int]$script:RollbackKitRestored + [int]$script:NewTaskRemovalFailed
        $script:OrchRemoveFailed = @()
        Test-BRAVOCondition `
            -Condition (@($removeRun.Problems | Where-Object { $_ -like '*завдання X' }).Count -eq 1 -and $removeFlags -eq '11' -and
                $updaterText.Contains("if (`$script:RollbackKitRestored -and -not `$script:NewTaskRemovalFailed) { return 'Untouched' }")) `
            -Name "Rollback/FailedNewTaskRemovalKeepsMarker" `
            -Failure "неприбране нове завдання - проблема відкату з позначкою, але не «невизначений стан» (flags=$removeFlags)"

        # --- стан комплекту після відкату вирішує, чи вмикати завдання ---
        $stateFn = $orchAst.Find({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Get-BRAVODeployUpdaterKitState' }, $true)
        . ([scriptblock]::Create($stateFn.Extent.Text))
        $kitStates = @(
            foreach ($case in @(
                    @(0, 0, 0, '', '', ''), @(0, 1, 0, '', '', ''), @(0, 0, 0, '', 'X', ''),
                    @(33, 0, 0, '', '', ''), @(0, 0, 0, '5.3.0', '', ''),
                    @(0, 0, 0, '', '', '5.3.0'), @(0, 0, 0, '5.3.0', '', '5.3.0'))) {
                $script:VersionBlocked = $false
                $script:OrchRemoveFailed = @(if ($case[4]) { 'не прибрано нове завдання ' + $case[4] })
                $script:OrchNewer = $(if ($case[5]) { $case[5] } else { $null })
                [void](& $orchRun $case[0] $case[1] $case[2] $case[3])
                Get-BRAVODeployUpdaterKitState
            }) -join ','
        $script:OrchRemoveFailed = @(); $script:OrchNewer = $null; $script:VersionBlocked = $false
        Test-BRAVOCondition `
            -Condition ($kitStates -eq 'Consistent,Untouched,RestoredWithNewTasks,Broken,Broken,VersionBlocked,Broken') `
            -Name "Rollback/OnlyConfirmedKitGetsItsTasksBack" `
            -Failure "стан комплекту після відкату (успіх; збій BRAVO_SETUP; неприбране завдання; збій guard; непідтверджені файли; записана вища версія; вища версія й непідтверджені файли): $kitStates"

        # Проблеми самих завдань про файли нічого не кажуть: хеші й guard у порядку.
        $script:OrchNotDisabled = @('BRAVO_HEALTH (відмовлено)')
        [void](& $orchRun 0 0 0 '')
        $notDisabledState = Get-BRAVODeployUpdaterKitState
        $notDisabledShown = @($script:RollbackProblems | Where-Object { $_ -like 'не вимкнено завдання BRAVO_HEALTH*' }).Count
        $script:OrchNotDisabled = @()
        $script:OrchRunning = @('BRAVO_ARCHIV')
        [void](& $orchRun 0 0 0 '5.3.0')
        $busyBrokenState = Get-BRAVODeployUpdaterKitState
        $busyRun = & $orchRun 0 0 0 ''
        $busyState = Get-BRAVODeployUpdaterKitState
        $script:OrchRunning = @()
        Test-BRAVOCondition `
            -Condition ($notDisabledState -eq 'Untouched' -and $notDisabledShown -gt 0 -and $busyState -eq 'Untouched' -and $busyBrokenState -eq 'Broken') `
            -Name "Rollback/TaskProblemsDoNotMakeConfirmedKitBroken" `
            -Failure "підтверджений комплект повертає завдання, навіть якщо якесь виконувалося чи не вимкнулося (проблему показано); непідтверджений - ні (notDisabled=$notDisabledState/$notDisabledShown busy=$busyState busyBroken=$busyBrokenState)"
        $script:OrchNewer = '5.3.0'
        $script:VersionBlocked = $false
        $newerRun = & $orchRun 0 0 0 ''
        $newerFlag = $script:VersionBlocked
        $script:OrchNewer = $null
        Test-BRAVOCondition `
            -Condition (@($busyRun.Problems | Where-Object { $_ -like '*BRAVO_ARCHIV*' }).Count -eq 1 -and $busyRun.A -eq 'A-old') `
            -Name "Rollback/RunningTaskIsReportedAsRollbackProblem" `
            -Failure "завдання, що не завершилося перед відкатом файлів, мусить бути в проблемах відкату; Problems=$(@($busyRun.Problems) -join ' | ')"
        Test-BRAVOCondition `
            -Condition ($newerFlag -and @($newerRun.Calls).Count -eq 0 -and $newerRun.A -eq 'A-old' -and
                @($newerRun.Problems | Where-Object { $_ -like '*5.3.0*' }).Count -eq 1) `
            -Name "Rollback/NewerRecordedVersionStopsRollbackBeforeGuard" `
            -Failure "записана вища версія: файли відновлено, guard і BRAVO_SETUP старого комплекту не запускаються, відкат не вдався; Calls=$(@($newerRun.Calls) -join ' | ')"

        # --- #330: гейт після розгортання приймає exit 10 BRAVO_SETUP ---
        # Блок гейта (if ($gateFailures.Count -eq 0) { Scheduler; ValidateOnly })
        # витягується з Update-BRAVOServer.ps1 і виконується реально з фейковим
        # BRAVO_SETUP.ps1: 0 => PASS, 10 => PASS WITH WARNING (без провалу гейта),
        # інший код => провал гейта (а отже відкат).
        $gateAst = $orchAst.Find({ param($n)
            $n -is [System.Management.Automation.Language.IfStatementAst] -and
            $n.Clauses.Count -ge 1 -and
            $n.Clauses[0].Item1.Extent.Text -eq '$gateFailures.Count -eq 0' -and
            $n.Extent.Text.Contains("'-Action', 'Scheduler'")
        }, $true)
        $gateVerdicts = @(
            foreach ($code in @(0, 10, 1, 2, 11)) { Get-BRAVODeploySetupExitVerdict -ExitCode $code }
        )
        $gateRun = {
            param([int]$Scheduler, [int]$Validate)
            if (Test-Path -LiteralPath $sb3) { Remove-Item -LiteralPath $sb3 -Recurse -Force }
            [void][IO.Directory]::CreateDirectory($sb3)
            Write-RbFile $sb3 'codes.json' ((@{ Guard = 0; Scheduler = $Scheduler; ValidateOnly = $Validate } | ConvertTo-Json))
            Write-RbFile $sb3 'VERSION.json' '{"packageVersion":"5.3.0"}'
            Write-RbFile $sb3 'BRAVO_SETUP.ps1' $orchSetup
            Write-RbFile $sb3 'BRAVO_RUNTIME_GUARD.ps1' $orchGuard
            $RuntimeRoot = $sb3
            $gateFailures = New-Object System.Collections.Generic.List[string]
            $script:GateWarnings = 0
            function Write-Ok { param([string]$T) }
            function Write-Warn2 { param([string]$T) $script:GateWarnings++ }
            Push-Location $sb3
            # Виняток блока гейта (напр. ParseException) стає звичайним провалом
            # перевірки, а не перериває всю секцію.
            try { . ([scriptblock]::Create($gateAst.Extent.Text)) }
            catch { [void]$gateFailures.Add('GATE-HARNESS-EXCEPTION: ' + $_.Exception.Message) }
            finally { Pop-Location }
            return [pscustomobject]@{ Failures = @($gateFailures.ToArray()); Warnings = $script:GateWarnings }
        }
        $gateOk = & $gateRun 0 0
        $gateWarn = & $gateRun 10 10
        $gateFailSched = & $gateRun 1 0
        $gateFailVal = & $gateRun 0 2
        Test-BRAVOCondition `
            -Condition (
                $null -ne $gateAst -and
                ($gateVerdicts -join ',') -eq 'PASS,PASS_WITH_WARNING,FAIL,FAIL,FAIL' -and
                @($gateOk.Failures).Count -eq 0 -and $gateOk.Warnings -eq 0 -and
                @($gateWarn.Failures).Count -eq 0 -and $gateWarn.Warnings -eq 2 -and
                @($gateFailSched.Failures | Where-Object { $_ -like '*Scheduler exit 1' }).Count -eq 1 -and
                @($gateFailVal.Failures | Where-Object { $_ -like '*ValidateOnly exit 2' }).Count -eq 1
            ) `
            -Name "Rollback/PostDeployGateTreatsSetupExit10AsPassWithWarning" `
            -Failure "гейт після розгортання: BRAVO_SETUP exit 0 => PASS, 10 => PASS WITH WARNING без провалу гейта (інакше справне оновлення відкочується), інший код => провал (#330); verdicts=$($gateVerdicts -join ',') ok=$(@($gateOk.Failures) -join ' | ') warn=$(@($gateWarn.Failures) -join ' | ')/$($gateWarn.Warnings) sched=$(@($gateFailSched.Failures) -join ' | ') val=$(@($gateFailVal.Failures) -join ' | ')"

        # --- #330: матриця вердиктів (Scheduler x ValidateOnly) і відкату ---
        # Реально виконується витягнутий блок гейта; вердикт: є провал гейта =>
        # FAIL, інакше є попередження => PASS WITH WARNING, інакше PASS.
        $matrix = @(
            @{ S = 0; V = 0; E = 'PASS' }, @{ S = 10; V = 0; E = 'PASS WITH WARNING' },
            @{ S = 0; V = 10; E = 'PASS WITH WARNING' }, @{ S = 10; V = 10; E = 'PASS WITH WARNING' },
            @{ S = 1; V = 0; E = 'FAIL' }, @{ S = 0; V = 2; E = 'FAIL' }, @{ S = 10; V = 2; E = 'FAIL' }
        )
        $matrixBad = New-Object System.Collections.Generic.List[string]
        foreach ($case in $matrix) {
            $r = & $gateRun $case.S $case.V
            # Виняток самого harness-у (не вердикт гейта) — завжди розбіжність,
            # навіть у випадках, де очікується FAIL: інакше зламаний фікстур
            # маскувався б під «правильний» провал.
            $harnessExceptions = @($r.Failures | Where-Object { [string]$_ -like 'GATE-HARNESS-EXCEPTION*' })
            $got = if (@($r.Failures).Count -gt 0) { 'FAIL' } elseif ($r.Warnings -gt 0) { 'PASS WITH WARNING' } else { 'PASS' }
            if ($harnessExceptions.Count -gt 0) { [void]$matrixBad.Add(('{0}/{1}: виняток harness: {2}' -f $case.S, $case.V, ($harnessExceptions -join '; '))) }
            elseif ($got -ne $case.E) { [void]$matrixBad.Add(('{0}/{1}: очікувано {2}, отримано {3}' -f $case.S, $case.V, $case.E, $got)) }
        }
        $rbMatrix = @(
            @{ C = 0; E = 'PASS' }, @{ C = 10; E = 'PASS WITH WARNING' }, @{ C = 3; E = 'FAIL' }
        )
        foreach ($case in $rbMatrix) {
            $r = & $orchRun 0 $case.C 0 ''
            $got = if (@($r.Problems).Count -gt 0) { 'FAIL' }
                   elseif ((Get-BRAVODeploySetupExitVerdict -ExitCode $case.C) -eq 'PASS_WITH_WARNING') { 'PASS WITH WARNING' }
                   else { 'PASS' }
            if ($got -ne $case.E) { [void]$matrixBad.Add(('rollback {0}: очікувано {1}, отримано {2}' -f $case.C, $case.E, $got)) }
        }
        Test-BRAVOCondition `
            -Condition ($null -ne $gateAst -and $matrixBad.Count -eq 0) `
            -Name "Rollback/SetupExitVerdictMatrixGateAndRollback" `
            -Failure "матриця вердиктів BRAVO_SETUP (#330): Scheduler/Validate 0/0 PASS; 10/0, 0/10, 10/10 PASS WITH WARNING; 1/0, 0/2, 10/2 FAIL; після відкату 0 PASS, 10 PASS WITH WARNING, 3 FAIL; розбіжності: $($matrixBad -join '; ')"

        # Діагностичний крок 7 Install-BRAVOServer.ps1 (-ValidateOnly) теж бере
        # вердикт з канонічного помічника, без окремого `-eq 0` (#330).
        $installVerdictText = [IO.File]::ReadAllText((Join-Path $root 'deploy\Install-BRAVOServer.ps1'), [Text.Encoding]::UTF8)
        Test-BRAVOCondition `
            -Condition (
                $installVerdictText.Contains('Get-BRAVODeploySetupExitVerdict -ExitCode $validateCode') -and
                -not [regex]::IsMatch($installVerdictText, '\$validateCode\s+-(eq|ne)\s+\d')
            ) `
            -Name "Rollback/InstallValidateOnlyUsesCanonicalSetupVerdict" `
            -Failure "deploy\Install-BRAVOServer.ps1: вердикт -ValidateOnly має йти через Get-BRAVODeploySetupExitVerdict (0 PASS, 10 PASS WITH WARNING), без окремого порівняння коду з числом (#330)"
    } finally {
        $script:RollbackProblems = @()
        $env:BRAVO_RB_CTL = $script:RbPrevCtl; $env:BRAVO_RB_LOG = $script:RbPrevLog
        if (Test-Path -LiteralPath $sb3) { Remove-Item -LiteralPath $sb3 -Recurse -Force -ErrorAction SilentlyContinue }
    }

    # --- структурні перевірки оркестратора ---
    $fnStart = $updaterText.IndexOf('function Invoke-BRAVODeployUpdaterRollback')
    $fnEnd = $updaterText.IndexOf('$script:DeployStarted = $false', [Math]::Max($fnStart, 0))
    $fnText = ''
    if ($fnStart -ge 0 -and $fnEnd -gt $fnStart) { $fnText = $updaterText.Substring($fnStart, $fnEnd - $fnStart) }
    $gateStart = $updaterText.IndexOf('ПРОВАЛ ГЕЙТА')
    $gateText = ''
    if ($gateStart -ge 0) { $gateText = $updaterText.Substring($gateStart) }
    Test-BRAVOCondition `
        -Condition (
            $updaterText.Contains("Join-Path `$PSScriptRoot 'BRAVO.Deploy.Rollback.ps1'") -and
            $fnText.Contains('Invoke-BRAVODeployExactRestore') -and
            $fnText.Contains('Test-BRAVODeployRuntimeMatchesManifest') -and
            $gateText.Contains('Invoke-BRAVODeployUpdaterRollback') -and
            -not ($updaterText -match '(?m)^\s*\$rcBack\s*=\s*robocopy')
        ) `
        -Name "Rollback/UpdaterUsesExactRestoreNotRobocopyOverlay" `
        -Failure "відкат Update-BRAVOServer.ps1 мусить викликати Invoke-BRAVODeployExactRestore і верифікацію manifest, а не robocopy backup поверх runtime (#289)"
    Test-BRAVOCondition `
        -Condition (
            $fnText.Contains("'-Action', 'Scheduler'") -and $fnText.Contains("'-ValidateOnly'") -and
            $gateText.Contains('ВІДКАТ НЕ ВДАВСЯ') -and $gateText.Contains('exit 2')
        ) `
        -Name "Rollback/UpdaterReRegistersSchedulerAndFailsLoudly" `
        -Failure "після відкату мусить повторно виконуватись BRAVO_SETUP -Action Scheduler + -ValidateOnly зі старого комплекту, а будь-який збій відкату — exit 2 'ВІДКАТ НЕ ВДАВСЯ' (#289)"

    # Збій після початку розгортання теж відкочується тим самим шляхом.
    $backupPos = $updaterText.IndexOf('$rcBackup = New-BRAVODeployBackupCopy')
    $flagPos = $updaterText.IndexOf('$script:DeployStarted = $true')
    $deployPos = $updaterText.IndexOf('$rcDeploy = robocopy')
    $catchPos = $updaterText.LastIndexOf('} catch {')
    $catchText = ''
    if ($catchPos -ge 0) { $catchText = $updaterText.Substring($catchPos) }
    Test-BRAVOCondition `
        -Condition (
            $backupPos -ge 0 -and $backupPos -lt $flagPos -and $flagPos -lt $deployPos -and
            $catchText.Contains('$script:DeployStarted') -and
            $catchText.Contains('Invoke-BRAVODeployUpdaterRollback') -and
            $catchText.Contains('$script:RollbackFailed = $true') -and
            $updaterText.Contains('if ($script:RollbackFailed) { exit 2 }')
        ) `
        -Name "Rollback/UpdaterRollsBackOnFailureAfterDeployStarted" `
        -Failure "виняток/збій robocopy після backup і до проходження гейтів мусить запускати той самий точний відкат (прапорець DeployStarted між backup і розгортанням, відкат у catch, exit 2 при невдачі) — інакше лишається напіврозгорнутий комплект із exit 33 (#289)"
}

# =====================================================================
# Update-BRAVOServer.ps1: копія комплекту перед заміною
# =====================================================================
# За типового BackupRoot = "" резервні копії баз лежать у самому каталозі
# комплекту: копія мусить містити комплект, але не їх. robocopy тут справжній.
& {
    $bDeploy = Join-Path $root 'deploy'
    $bUpdater = [IO.File]::ReadAllText((Join-Path $bDeploy 'Update-BRAVOServer.ps1'), [Text.Encoding]::UTF8)
    . (Join-Path $bDeploy 'BRAVO.Deploy.Rollback.ps1')
    . (Join-Path $bDeploy 'BRAVO.Deploy.Backup.ps1')
    $bAst = [System.Management.Automation.Language.Parser]::ParseInput($bUpdater, [ref]$null, [ref]$null)
    $bNames = @($bAst.Find({ param($n) $n -is [System.Management.Automation.Language.AssignmentStatementAst] -and
                $n.Left.Extent.Text -eq '$excludeDirs' }, $true).Right.Expression.SafeGetValue())

    # Канонічні назви - у модулях; новий каталог даних не має тихо потрапити в копію.
    $bCanonical = @(
        foreach ($pair in @(
                @('modules\BRAVO.Configuration\BRAVO.Configuration.Derivation.psm1', 'Combine\(\$backupRootPath, "([^"]+)"\)'),
                @('modules\BRAVO.ArchiveHelpers\BRAVO.ArchiveHelpers.psm1', "Join-Path \`$BackupRoot '([^']+)'"),
                @('modules\BRAVO.RestoreVerify\BRAVO.RestoreVerify.psm1', "Combine\(\`$BackupRoot, '([^']+)'\)"),
                @('modules\BRAVO.DataRestore\BRAVO.DataRestore.Runtime.ps1', "Join-Path \`$backupRootPath '([^']+)'"))) {
            $found = @([regex]::Matches([IO.File]::ReadAllText((Join-Path $root $pair[0]), [Text.Encoding]::UTF8), $pair[1]) |
                ForEach-Object { $_.Groups[1].Value })
            if ($found.Count -eq 0) { 'НЕ ЗНАЙДЕНО в ' + $pair[0] } else { $found }
        }) | Sort-Object -Unique
    $bMissing = @($bCanonical | Where-Object { $bNames -notcontains $_ })
    Test-BRAVOCondition -Condition ($bCanonical.Count -ge 8 -and $bMissing.Count -eq 0) `
        -Name 'Deploy/BackupCopyKnowsEveryDataDirectory' `
        -Failure "`$excludeDirs оновлювача мусить містити всі каталоги, які модулі створюють у BackupRoot; бракує: $($bMissing -join ', ')"

    $bBox = Join-Path ([IO.Path]::GetTempPath()) ('bravo_копія комплекту_' + [guid]::NewGuid().ToString('N'))
    try {
        $bRuntime = Join-Path $bBox 'ARCHIV'
        $bWrite = {
            param([string]$Relative, [string]$Text)
            $path = Join-Path $bRuntime $Relative
            [void][IO.Directory]::CreateDirectory((Split-Path -Parent $path))
            [IO.File]::WriteAllText($path, $Text)
        }
        # Однойменні з каталогами даних каталоги глибше - частина комплекту.
        $bKit = @('A.ps1', 'modules\BRAVO.X\MODEL\x.psm1', 'docs\LOGS\y.md', 'BRAVO.local.config')
        foreach ($name in $bKit) { & $bWrite $name 'kit-old' }
        & $bWrite 'RUNTIME_MANIFEST.json' (@{ files = @{ 'A.ps1' = (Get-BRAVODeployFileSha256 -Path (Join-Path $bRuntime 'A.ps1')) } } | ConvertTo-Json)
        $bKit += 'RUNTIME_MANIFEST.json'
        $bBig = 'd' * 300000
        foreach ($name in $bNames) { & $bWrite ($name + '\data.7z') $bBig }
        & $bWrite 'STORE\MODEL\data.7z' $bBig
        & $bWrite 'STORE\BAZA_APP\2026\data.pdf' $bBig
        $bKitBytes = (@($bKit | ForEach-Object { (Get-Item -LiteralPath (Join-Path $bRuntime $_)).Length }) | Measure-Object -Sum).Sum

        $bExclude = @(Get-BRAVODeployBackupExcludePath -RuntimeRoot $bRuntime -DataRoot (Join-Path $bRuntime 'store') -DirectoryNames $bNames)
        $bCopy = $bRuntime + '.old_1'
        $bPlan = Get-BRAVODeployBackupPlan -RuntimeRoot $bRuntime -BackupRoot $bCopy -ExcludePath $bExclude -FreeByteProvider { [long]10GB }
        $bPlanWrote = Test-Path -LiteralPath $bCopy
        [void](New-BRAVODeployBackupCopy -RuntimeRoot $bRuntime -BackupRoot $bCopy -ExcludePath $bExclude)
        $bCopied = @(Get-ChildItem -LiteralPath $bCopy -Recurse -File | ForEach-Object { $_.FullName.Substring($bCopy.Length + 1) } | Sort-Object) -join '|'
        Test-BRAVOCondition -Condition ($bCopied -eq (@($bKit | Sort-Object) -join '|')) `
            -Name 'Deploy/BackupCopyHoldsKitWithoutDataDirectories' `
            -Failure "копія мусить містити весь комплект (і вкладені однойменні каталоги) без каталогів даних верхнього рівня та підкаталогу BackupRoot; у копії: $bCopied"
        Test-BRAVOCondition -Condition ($bPlan.Allowed -and $bPlan.Bytes -eq $bKitBytes -and -not $bPlanWrote) `
            -Name 'Deploy/BackupPlanMeasuresExactlyWhatIsCopied' `
            -Failure "обсяг рахується з тими самими виключеннями й нічого не створює (план $($bPlan.Bytes), комплект $bKitBytes, wrote=$bPlanWrote)"

        # Відкат за такою копією: файли комплекту повернуто, дані не зачеплено.
        $bStaged = Join-Path $bBox 'staged'
        foreach ($name in @('A.ps1', 'NEW.ps1')) {
            [void][IO.Directory]::CreateDirectory($bStaged)
            [IO.File]::WriteAllText((Join-Path $bStaged $name), 'kit-new')
            & $bWrite $name 'kit-new'
        }
        $bRestore = Invoke-BRAVODeployExactRestore -RuntimeRoot $bRuntime -BackupRoot $bCopy -StagedRoot $bStaged `
            -ExcludeFiles @('BRAVO.local.config') -ExcludeDirs $bNames
        $bMatch = Test-BRAVODeployRuntimeMatchesManifest -RuntimeRoot $bRuntime -ManifestPath (Join-Path $bCopy 'RUNTIME_MANIFEST.json') -ExcludeDirs ($bNames + 'modules')
        $bDataLost = @(@($bNames | ForEach-Object { $_ + '\data.7z' }) + @('STORE\MODEL\data.7z', 'STORE\BAZA_APP\2026\data.pdf') |
            Where-Object { -not (Test-Path -LiteralPath (Join-Path $bRuntime $_)) -or (Get-Item -LiteralPath (Join-Path $bRuntime $_)).Length -ne $bBig.Length })
        Test-BRAVOCondition -Condition (@($bRestore.Errors).Count -eq 0 -and $bMatch.IsMatch -and $bDataLost.Count -eq 0 -and
                [IO.File]::ReadAllText((Join-Path $bRuntime 'A.ps1')) -eq 'kit-old' -and -not (Test-Path -LiteralPath (Join-Path $bRuntime 'NEW.ps1'))) `
            -Name 'Deploy/RollbackFromKitOnlyCopyLeavesDataUntouched' `
            -Failure "відкат за копією без даних повертає комплект і не змінює каталогів даних (errors=$(@($bRestore.Errors) -join '; '); problems=$(@($bMatch.Problems) -join '; '); втрачено: $($bDataLost -join ', '))"

        # Форма шляху не має значення: '/', подвійні '\', кінцевий '\', відносний.
        $bForms = @(
            foreach ($form in @($bRuntime.Replace('\', '/'), $bRuntime.Replace('\', '\\'), ($bRuntime + '\'), '.\ARCHIV')) {
                Push-Location -LiteralPath $bBox
                try {
                    $paths = @(Get-BRAVODeployBackupExcludePath -RuntimeRoot $form -DataRoot (Join-Path $bRuntime 'store') -DirectoryNames $bNames)
                    $target = '.\копія форми\'
                    [void](New-BRAVODeployBackupCopy -RuntimeRoot $form -BackupRoot $target -ExcludePath $paths)
                    [string](Get-BRAVODeployBackupSize -RuntimeRoot $form -BackupRoot '.\інша\' -ExcludePath $paths) + '/' +
                        @(Get-ChildItem -LiteralPath (Join-Path $bBox 'копія форми') -Recurse -File | Where-Object { $_.Name -like 'data.*' }).Count
                } catch { 'ВИНЯТОК ' + $_.Exception.Message } finally {
                    Pop-Location
                    if (Test-Path -LiteralPath (Join-Path $bBox 'копія форми')) { Remove-Item -LiteralPath (Join-Path $bBox 'копія форми') -Recurse -Force }
                }
            })
        $bSize = [string](Get-BRAVODeployBackupSize -RuntimeRoot $bRuntime -BackupRoot ($bRuntime + '.old_3') -ExcludePath $bExclude) + '/0'
        Push-Location -LiteralPath $bRuntime
        try { $bRelativeInside = Get-BRAVODeployBackupPlan -RuntimeRoot $bRuntime -BackupRoot '.\old' -ExcludePath $bExclude -FreeByteProvider { [long]10GB } } finally { Pop-Location }
        Test-BRAVOCondition -Condition (@($bForms | Where-Object { $_ -ne $bSize }).Count -eq 0 -and -not $bRelativeInside.Allowed) `
            -Name 'Deploy/BackupCopyDoesNotDependOnPathForm' `
            -Failure "'/', подвійні '\', кінцевий '\' і відносні шляхи (від `$PWD) дають ту саму копію без даних, а відносний -BackupRoot усередині комплекту відхиляється (очікувано $bSize; факт $($bForms -join ' ; '); inside=$($bRelativeInside.Allowed))"

        # Сам оновлювач зводить параметри до повних шляхів до UAC-перезапуску.
        $bNormalize = $bAst.Find({ param($n) $n -is [System.Management.Automation.Language.ForEachStatementAst] -and
                $n.Variable.Extent.Text -eq '$pathParameter' }, $true)
        $bParameters = ''
        if ($null -ne $bNormalize) {
            Push-Location -LiteralPath $bBox
            try {
                $bParameters = & {
                    $RuntimeRoot = 'ARCHIV/'; $BackupRoot = '\\server.invalid\share\kit copy\'; $ZipPath = '..\kit.zip'; $StagingRoot = ''
                    . ([scriptblock]::Create($bNormalize.Extent.Text))
                    @($RuntimeRoot, $BackupRoot, $ZipPath, $StagingRoot) -join '|'
                }
            } finally { Pop-Location }
        }
        $bExpected = @($bRuntime, '\\server.invalid\share\kit copy', (Join-Path (Split-Path -Parent $bBox) 'kit.zip'), '') -join '|'
        Test-BRAVOCondition -Condition ($bParameters -eq $bExpected -and
                $bNormalize.Extent.StartOffset -lt $bUpdater.IndexOf('if (-not $isElevated) {')) `
            -Name 'Deploy/UpdaterResolvesPathsBeforeElevation' `
            -Failure "RuntimeRoot, BackupRoot і ZipPath мають стати повними до UAC-перезапуску, UNC лишається UNC; факт: $bParameters; очікувано: $bExpected"

        # Місце: нестача, невідоме (UNC), копія всередині комплекту.
        $bNew = $bRuntime + '.old_2'
        $bShort = Get-BRAVODeployBackupPlan -RuntimeRoot $bRuntime -BackupRoot $bNew -ExcludePath $bExclude -FreeByteProvider { [long]100MB }
        $bUnknown = Get-BRAVODeployBackupPlan -RuntimeRoot $bRuntime -BackupRoot $bNew -ExcludePath $bExclude `
            -FreeByteProvider { Get-BRAVODeployFreeByte -Path '\\server.invalid\share\kit' }
        $bInside = Get-BRAVODeployBackupPlan -RuntimeRoot $bRuntime -BackupRoot (Join-Path $bRuntime 'old') -ExcludePath $bExclude -FreeByteProvider { [long]10GB }
        $bPlanAt = $bUpdater.IndexOf('$backupPlan = Get-BRAVODeployBackupPlan')
        $bRecheckAt = $bUpdater.LastIndexOf('$backupPlan = Get-BRAVODeployBackupPlan')
        Test-BRAVOCondition -Condition (-not $bShort.Allowed -and $bShort.Message.Contains('100 MB') -and $bShort.Message.Contains('513 MB') -and
                $bUnknown.Allowed -and $bUnknown.Severity -eq 'Warning' -and -not $bInside.Allowed -and
                [long](Get-BRAVODeployFreeByte -Path $bNew) -gt 0 -and
                $bPlanAt -gt 0 -and $bPlanAt -lt $bUpdater.IndexOf("Write-Step 'ЗУПИНЕНО — блокери preflight'") -and
                $bRecheckAt -gt $bPlanAt -and $bRecheckAt -lt $bUpdater.IndexOf('$script:Quiesce = New-BRAVODeployQuiesce')) `
            -Name 'Deploy/BackupSpaceIsCheckedBeforeTasksAreDisabled' `
            -Failure "нестача місця зупиняє з числами ще до вимкнення завдань, невизначене місце - попередження, копія всередині комплекту - відмова (short=$($bShort.Message); unknown=$($bUnknown.Message); inside=$($bInside.Message))"

        # Збій копіювання: зайнятий файл дає robocopy код 8 і більше.
        $bLocked = [IO.File]::Open((Join-Path $bRuntime 'A.ps1'), [IO.FileMode]::Open, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
        $bError = ''
        try { [void](New-BRAVODeployBackupCopy -RuntimeRoot $bRuntime -BackupRoot $bNew -ExcludePath $bExclude) } catch { $bError = $_.Exception.Message } finally { $bLocked.Dispose() }
        $bForeign = Join-Path $bBox 'foreign'
        [void][IO.Directory]::CreateDirectory($bForeign)
        [IO.File]::WriteAllText((Join-Path $bForeign 'keep.txt'), 'x')
        $bForeignError = ''
        try { [void](New-BRAVODeployBackupCopy -RuntimeRoot $bRuntime -BackupRoot $bForeign -ExcludePath $bExclude) } catch { $bForeignError = $_.Exception.Message }
        Test-BRAVOCondition -Condition ($bError.Contains('robocopy backup завершився з кодом') -and $bError.Contains($bNew) -and
                -not (Test-Path -LiteralPath $bNew) -and $bForeignError -and (Test-Path -LiteralPath (Join-Path $bForeign 'keep.txt'))) `
            -Name 'Deploy/FailedBackupCopyIsNamedAndRemoved' `
            -Failure "невдала копія названа й прибрана, а наявний каталог не чіпається (error=$bError; foreign=$bForeignError)"
    } finally {
        if (Test-Path -LiteralPath $bBox) { Remove-Item -LiteralPath $bBox -Recurse -Force -ErrorAction SilentlyContinue }
    }
}

# =====================================================================
# Update-BRAVOServer.ps1: цільова версія і пауза завдань на час заміни
# =====================================================================
# Планувальник тут фейковий: функції нижче затіняють cmdlet-и ScheduledTasks,
# а lock, позначка й комплекти лежать у тимчасовому каталозі.
& {
    $qDeploy = Join-Path $root 'deploy'
    $qUpdater = [IO.File]::ReadAllText((Join-Path $qDeploy 'Update-BRAVOServer.ps1'), [Text.Encoding]::UTF8)
    . (Join-Path $qDeploy 'BRAVO.Deploy.Rollback.ps1')
    . (Join-Path $qDeploy 'BRAVO.Deploy.Version.ps1')
    . (Join-Path $qDeploy 'BRAVO.Deploy.Quiesce.ps1')

    $qBox = Join-Path ([IO.Path]::GetTempPath()) ('bravo_quiesce_' + [guid]::NewGuid().ToString('N'))
    [void][IO.Directory]::CreateDirectory($qBox)
    try {
        # --- цільова версія ---------------------------------------------------
        $tagGateAt = $qUpdater.IndexOf('if ([string]::IsNullOrWhiteSpace($Tag)) {')
        Test-BRAVOCondition `
            -Condition ($qUpdater.Contains("[string]`$Tag = '',") -and $tagGateAt -ge 0 -and
                $tagGateAt -lt $qUpdater.IndexOf('Start-Process') -and
                $qUpdater.IndexOf('if (-not $versionOrder.Allowed)') -lt $qUpdater.IndexOf('New-BRAVODeployQuiesce')) `
            -Name 'Deploy/UpdaterRequiresTagAndOrderBeforeAnyChange' `
            -Failure 'Update-BRAVOServer.ps1 не має типового -Tag, зупиняється без нього до UAC, а порядок версій перевіряє до паузи завдань і backup'

        # Інсталятор: реальний запуск без -Tag. ZipPath веде на неіснуючий
        # файл, тож навіть регресія не дійде до мережі чи запису.
        $noTagRuntime = Join-Path $qBox 'install_no_tag'
        $noTagOutput = (& powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass `
                -File (Join-Path $qDeploy 'Install-BRAVOServer.ps1') -RuntimeRoot $noTagRuntime `
                -ZipPath (Join-Path $qBox 'missing.zip') -NoElevation -NoPause *>&1 | Out-String) -replace '\s+', ' '
        $noTagExit = $LASTEXITCODE
        Test-BRAVOCondition `
            -Condition ($noTagExit -ne 0 -and $noTagOutput.Contains('Не задано -Tag') -and
                -not (Test-Path -LiteralPath $noTagRuntime)) `
            -Name 'Deploy/InstallerRequiresTag' `
            -Failure "Install-BRAVOServer.ps1 без -Tag має зупинитися з поясненням і нічого не створити (код $noTagExit): $noTagOutput"

        $qState = Join-Path $qBox 'BRAVO_VERSION_STATE.json'
        $qGuard = Join-Path $root 'BRAVO_RUNTIME_GUARD.ps1'
        $qOrder = {
            param([string]$From, [string]$To, [string]$Allow = '', [string]$Guard = $qGuard)
            Get-BRAVODeployVersionOrderDecision -GuardPaths @($Guard) -InstalledVersion $From -TargetVersion $To `
                -RuntimeRoot $qBox -StatePath $qState -AllowDowngrade $Allow
        }
        $qWrong = @(
            foreach ($case in @(
                    @('5.2.7', '5.3.0', $true), @('5.3.0', '5.3.0', $true), @('5.3.0-dev.3', '5.3.0-rc.1', $true),
                    @('5.3.0-rc.2', '5.3.0-rc.10', $true), @('5.3.0-rc.1', '5.3.0', $true),
                    @('5.3.0', '5.2.7', $false), @('5.3.0', '5.3.0-rc.1', $false), @('5.3.0-rc.10', '5.3.0-rc.2', $false),
                    @('5.3.0-rc.1', '5.3.0-dev.9', $false), @('5.2.7', 'latest', $false), @('', '5.3.0', $false))) {
                if ((& $qOrder $case[0] $case[1]).Allowed -ne $case[2]) { $case[0] + '->' + $case[1] }
            })
        Test-BRAVOCondition -Condition ($qWrong.Count -eq 0) -Name 'Deploy/TargetVersionOrderHonoursPrerelease' `
            -Failure ('нижча цільова версія (з урахуванням -dev.N/-rc.N) мусить зупиняти, решта - проходити; розбіжності: ' + ($qWrong -join ', '))

        $qOverride = & $qOrder '5.3.0' '5.2.7' '1'
        [IO.File]::WriteAllText($qState, '{"highestVersion":"5.3.0","highestVersionFull":"5.3.0"}')
        $qRecorded = & $qOrder '5.2.7' '5.3.0-rc.1'
        Remove-Item -LiteralPath $qState -Force
        $qNoGuard = & $qOrder '5.2.7' '5.3.0' '' (Join-Path $qBox 'absent.ps1')
        Test-BRAVOCondition `
            -Condition ($qOverride.Allowed -and $qOverride.Severity -eq 'Warning' -and
                -not $qRecorded.Allowed -and $qRecorded.Message.Contains('5.3.0') -and -not $qNoGuard.Allowed) `
            -Name 'Deploy/TargetVersionFollowsDowngradeContract' `
            -Failure "BRAVO_ALLOW_DOWNGRADE=1 дозволяє відкат із попередженням; ціль нижча за записану на сервері й відсутній guard зупиняють (override=$($qOverride.Message); recorded=$($qRecorded.Message); noguard=$($qNoGuard.Message))"

        # 5.2.4: guard без порівняння -dev.N/-rc.N, стан лише з highestVersion
        $qOldGuard = Join-Path $qBox 'old-guard.ps1'
        [IO.File]::WriteAllText($qOldGuard, 'function Test-BRAVOVersionDowngrade { }')
        [IO.File]::WriteAllText($qState, '{"highestVersion":"5.2.4"}')
        $qFrom524 = Get-BRAVODeployVersionOrderDecision -GuardPaths @($qGuard, $qOldGuard) -InstalledVersion '5.2.4' `
            -TargetVersion '5.3.0-rc.1' -RuntimeRoot $qBox -StatePath $qState
        $qOnlyOld = & $qOrder '5.2.4' '5.3.0' '' $qOldGuard
        $qNewerOf = {
            param([string]$Version, [string]$Machine = '')
            Get-BRAVODeployNewerRecordedVersion -GuardPaths @($qOldGuard, $qGuard) -Version $Version -RuntimeRoot $qBox `
                -StatePath $qState -MachineAllowDowngrade $Machine
        }
        $qSame = & $qNewerOf '5.2.4'
        [IO.File]::WriteAllText($qState, '{"highestVersion":"5.3.0","highestVersionFull":"5.3.0"}')
        $qHigher = & $qNewerOf '5.2.5'
        $qAllowed = & $qNewerOf '5.2.5' '1'
        Remove-Item -LiteralPath $qState -Force
        Test-BRAVOCondition `
            -Condition ($qFrom524.Allowed -and -not $qOnlyOld.Allowed -and $null -eq $qSame -and $qHigher -eq '5.3.0' -and $null -eq $qAllowed) `
            -Name 'Deploy/OlderInstalledKitUsesNewGuardForVersions' `
            -Failure "з 5.2.4/5.2.5 порівняння бере новий guard, а записана вища версія виявляється (from524=$($qFrom524.Message); higher=$qHigher)"

        # --- перевірка встановленого комплекту до оновлення -------------------
        $qKit = Join-Path $qBox 'installed'
        [void][IO.Directory]::CreateDirectory($qKit)
        $qSetup = {
            param([int]$Code, [string]$Newer = '', [switch]$Force)
            [IO.File]::WriteAllText((Join-Path $qKit 'BRAVO_SETUP.ps1'),
                "param([switch]`$ValidateOnly, [switch]`$NoPause)`r`nif (-not `$ValidateOnly -or -not `$NoPause) { exit 99 }`r`nexit $Code`r`n")
            Get-BRAVODeployInstalledKitDecision -RuntimeRoot $qKit -NewerRecordedVersion $Newer -Force:$Force
        }
        $qPass = & $qSetup 0
        $qWarn = & $qSetup 10
        $qFail = & $qSetup 1
        $qForced = & $qSetup 1 -Force
        $qSkipped = & $qSetup 1 '5.3.0'
        $qCheckAt = $qUpdater.IndexOf('$installedCheck = Get-BRAVODeployInstalledKitDecision')
        Test-BRAVOCondition `
            -Condition ($qPass.Allowed -and $qPass.Severity -eq 'Ok' -and $qWarn.Allowed -and $qWarn.Severity -eq 'Warning' -and
                -not $qFail.Allowed -and $qFail.Message.Contains('код 1') -and
                $qForced.Allowed -and $qForced.Severity -eq 'Warning' -and $qSkipped.Allowed -and
                $qCheckAt -gt 0 -and $qCheckAt -lt $qUpdater.IndexOf("Write-Step ('3. Артефакт") -and
                $qCheckAt -lt $qUpdater.IndexOf('New-BRAVODeployQuiesce')) `
            -Name 'Deploy/InstalledKitMustValidateBeforeUpdate' `
            -Failure "BRAVO_SETUP -ValidateOnly встановленого комплекту: FAIL зупиняє до завантаження й паузи завдань, 0/10 і -Force проходять, за записаної вищої версії не перевіряється (fail=$($qFail.Message))"

        # --- пауза завдань ----------------------------------------------------
        $script:QTasks = [ordered]@{}
        $script:QEnableFails = ''
        $script:QDisableFails = ''
        function Get-ScheduledTask {
            [CmdletBinding()] param([string]$TaskPath)
            foreach ($name in @($script:QTasks.Keys)) { $script:QTasks[$name] }
        }
        function Disable-ScheduledTask {
            [CmdletBinding()] param([string]$TaskPath, [string]$TaskName)
            if ($TaskName -eq $script:QDisableFails) { throw 'відмовлено в доступі' }
            $script:QTasks[$TaskName].Settings.Enabled = $false
        }
        $script:QUnregisterFails = ''
        function Unregister-ScheduledTask {
            [CmdletBinding(SupportsShouldProcess = $true)] param([string]$TaskPath, [string]$TaskName)
            if ($TaskName -eq $script:QUnregisterFails) { throw 'відмовлено в доступі' }
            $script:QTasks.Remove($TaskName)
        }
        function Enable-ScheduledTask {
            [CmdletBinding()] param([string]$TaskPath, [string]$TaskName)
            if ($TaskName -eq $script:QEnableFails) { throw 'відмовлено в доступі' }
            $script:QTasks[$TaskName].Settings.Enabled = $true
        }
        $qReset = {
            $script:QTasks = [ordered]@{}
            $script:QEnableFails = ''
            foreach ($pair in @(@('A', $true), @('B', $false), @('C', $true))) {
                $script:QTasks[$pair[0]] = [pscustomobject]@{ TaskName = $pair[0]; State = 'Ready'
                    Settings = [pscustomobject]@{ Enabled = $pair[1] } }
            }
        }
        $qFlags = { (@($script:QTasks.Values | ForEach-Object { [int]$_.Settings.Enabled }) -join '') }
        $qMarker = Join-Path $qBox 'pending.json'
        $qLock = Join-Path $qBox 'BRAVO_OPERATION.lock'
        $qRuntime = Join-Path $qBox 'runtime'
        $qBackup = Join-Path $qBox 'backup'
        $qStart = {
            New-BRAVODeployQuiesce -TaskPath 'BRAVO-SELFTEST' -LockPath $qLock -MarkerPath $qMarker `
                -RuntimeRoot $qRuntime -BackupRoot $qBackup -FromVersion '5.2.7' -ToVersion '5.3.0'
        }

        # успіх: BRAVO_SETUP вмикає A і B, а C вимкнено конфігурацією; D - власне
        & $qReset
        $script:QTasks['D'] = [pscustomobject]@{ TaskName = 'D'; State = 'Ready'; Settings = [pscustomobject]@{ Enabled = $true } }
        $q = New-BRAVODeployQuiesce -TaskPath 'BRAVO-SELFTEST' -LockPath $qLock -MarkerPath $qMarker `
            -RuntimeRoot $qRuntime -BackupRoot $qBackup -FromVersion '5.2.7' -ToVersion '5.3.0' -ManagedNames @('A', 'B', 'C')
        $qNotDisabled = @(Suspend-BRAVODeployKitTask -State $q)
        $qDuring = & $qFlags
        $qBusy = Test-BRAVODeployOperationLockBusy -Path $qLock
        $qSecond = $false
        try { [void](& $qStart) } catch { $qSecond = $true }
        $qMarkerText = [IO.File]::ReadAllText($qMarker)
        $script:QTasks['A'].Settings.Enabled = $true
        $script:QTasks['B'].Settings.Enabled = $true
        $qNotDisabled += @(Suspend-BRAVODeployKitTask -State $q -AfterSetup)
        $qBetween = & $qFlags
        $qDone = Complete-BRAVODeployQuiesce -State $q -KitState Consistent
        Test-BRAVOCondition `
            -Condition ($qNotDisabled.Count -eq 0 -and $qDuring -eq '0000' -and $qBetween -eq '0000' -and
                -not $qDone.HasFailure -and (& $qFlags) -eq '1001' -and -not (Test-Path -LiteralPath $qMarker)) `
            -Name 'Deploy/QuiesceKeepsTasksDisabledUntilBothGates' `
            -Failure "між BRAVO_SETUP і -ValidateOnly усі вимкнені; далі - увімкнене ним і власні, без вимкнених конфігурацією чи оператором (between=$qBetween after=$(& $qFlags))"
        Test-BRAVOCondition `
            -Condition ($qBusy -and $qSecond -and $qMarkerText.Contains('enabledTasks') -and
                -not (Test-BRAVODeployOperationLockBusy -Path $qLock)) `
            -Name 'Deploy/QuiesceHoldsOperationLockUntilCompletion' `
            -Failure 'пауза мусить тримати BRAVO_OPERATION.lock (другий прогін і операції не стартують) і відпускати його по завершенні'

        # завдання, якого після BRAVO_SETUP немає, - не збій
        & $qReset
        $q = New-BRAVODeployQuiesce -TaskPath 'BRAVO-SELFTEST' -LockPath $qLock -MarkerPath $qMarker `
            -RuntimeRoot $qRuntime -BackupRoot $qBackup -FromVersion '5.2.7' -ToVersion '5.3.0' -ManagedNames @('A', 'B')
        [void](Suspend-BRAVODeployKitTask -State $q)
        $script:QTasks.Remove('C')
        $script:QTasks['A'].Settings.Enabled = $true
        [void](Suspend-BRAVODeployKitTask -State $q -AfterSetup)
        $qDone = Complete-BRAVODeployQuiesce -State $q -KitState Consistent
        Test-BRAVOCondition `
            -Condition (-not $qDone.HasFailure -and (& $qFlags) -eq '10') `
            -Name 'Deploy/QuiesceMissingTaskAfterSetupIsNotFailure' `
            -Failure "прибране після BRAVO_SETUP завдання не є збоєм повернення (after=$(& $qFlags))"

        # комплект старіший за записану версію: завдання лишаються вимкненими
        & $qReset
        $q = & $qStart
        [void](Suspend-BRAVODeployKitTask -State $q)
        $qDone = Complete-BRAVODeployQuiesce -State $q -KitState VersionBlocked
        $qBlockText = @($qDone.Messages | ForEach-Object { $_.Message }) -join ' '
        $qNext = Resolve-BRAVODeployInterruptedUpdate -MarkerPath $qMarker -RuntimeRoot $qRuntime
        Test-BRAVOCondition `
            -Condition ($qDone.HasFailure -and $qBlockText.Contains('"Відкат"') -and $qBlockText.Contains('35') -and
                -not $qNext.CanContinue -and (& $qFlags) -eq '000' -and (Test-Path -LiteralPath $qMarker)) `
            -Name 'Deploy/QuiesceVersionBlockedKeepsTasksDisabled' `
            -Failure "записана вища версія: завдання вимкнені, позначка лишається, інструкція посилається на розділ «Відкат» (flags=$(& $qFlags); $qBlockText)"
        Remove-Item -LiteralPath $qMarker -Force

        # зупинка до заміни; запущене завдання виявляється
        & $qReset
        $q = & $qStart
        [void](Suspend-BRAVODeployKitTask -State $q)
        $script:QTasks['A'].State = 'Running'
        $qRunning = @(Wait-BRAVODeployKitTaskIdle -State $q -TimeoutSeconds 0)
        $qDone = Complete-BRAVODeployQuiesce -State $q -KitState Untouched
        Test-BRAVOCondition `
            -Condition (($qRunning -join ',') -eq 'A' -and -not $qDone.HasFailure -and (& $qFlags) -eq '101' -and
                -not (Test-Path -LiteralPath $qMarker)) `
            -Name 'Deploy/QuiesceStopBeforeReplaceRestoresTasks' `
            -Failure "запущене завдання мусить виявлятися, а зупинка до заміни - повертати увімкнені (running=$($qRunning -join ',') after=$(& $qFlags))"

        # збій повернення видимий і лишає позначку для наступного запуску
        & $qReset
        $q = & $qStart
        [void](Suspend-BRAVODeployKitTask -State $q)
        $script:QEnableFails = 'C'
        $qDone = Complete-BRAVODeployQuiesce -State $q -KitState Untouched
        $qFailText = @($qDone.Messages | Where-Object { $_.Severity -eq 'Error' } | ForEach-Object { $_.Message }) -join ' '
        $qStageKept = [IO.File]::ReadAllText($qMarker) -match '"stage":\s*"TasksPending"'
        $script:QEnableFails = ''
        $qNext = Resolve-BRAVODeployInterruptedUpdate -MarkerPath $qMarker -RuntimeRoot $qRuntime
        Test-BRAVOCondition `
            -Condition ($qDone.HasFailure -and $qFailText.Contains("-TaskName 'C'") -and $qStageKept -and
                $qNext.CanContinue -and (& $qFlags) -eq '101' -and -not (Test-Path -LiteralPath $qMarker)) `
            -Name 'Deploy/QuiesceRestoreFailureIsReportedAndRetried' `
            -Failure "неповернуте завдання мусить бути названо, а наступний запуск - повернути його ($qFailText)"

        # переривання посеред заміни
        foreach ($dir in @($qRuntime, $qBackup)) {
            [void][IO.Directory]::CreateDirectory($dir)
            [IO.File]::WriteAllText((Join-Path $dir 'A.ps1'), 'old')
            [IO.File]::WriteAllText((Join-Path $dir 'RUNTIME_MANIFEST.json'),
                (@{ files = @{ 'A.ps1' = (Get-BRAVODeployFileSha256 -Path (Join-Path $dir 'A.ps1')) } } | ConvertTo-Json))
        }
        [IO.File]::WriteAllText((Join-Path $qRuntime 'A.ps1'), 'new-half')
        & $qReset
        $q = & $qStart
        [void](Suspend-BRAVODeployKitTask -State $q)
        Set-BRAVODeployQuiesceStage -State $q -Stage Replacing
        $script:QTasks['A'].Settings.Enabled = $true
        $qDone = Complete-BRAVODeployQuiesce -State $q -KitState Replacing
        $qPreflight = Resolve-BRAVODeployInterruptedUpdate -MarkerPath $qMarker -RuntimeRoot $qRuntime -ReadOnly
        $qOtherRoot = Resolve-BRAVODeployInterruptedUpdate -MarkerPath $qMarker -RuntimeRoot $qBox
        $qMixed = Resolve-BRAVODeployInterruptedUpdate -MarkerPath $qMarker -RuntimeRoot $qRuntime
        $qMixedFlags = & $qFlags
        Test-BRAVOCondition `
            -Condition ($qDone.HasFailure -and -not $qPreflight.CanContinue -and -not $qOtherRoot.CanContinue -and
                -not $qMixed.CanContinue -and $qMixedFlags -eq '000' -and (Test-Path -LiteralPath $qMarker)) `
            -Name 'Deploy/InterruptedReplaceKeepsTasksDisabled' `
            -Failure "перервана заміна: завдання вимкнені, позначка лишається, наступний запуск зупиняється (flags=$qMixedFlags)"

        # відкат не вдався: те саме, і оператор знає, що копій немає й що робити
        Remove-Item -LiteralPath $qMarker -Force
        & $qReset
        $q = & $qStart
        [void](Suspend-BRAVODeployKitTask -State $q)
        Set-BRAVODeployQuiesceStage -State $q -Stage Replacing
        $qDone = Complete-BRAVODeployQuiesce -State $q -KitState Broken
        $qBrokenFlags = & $qFlags
        $qBrokenText = @($qDone.Messages | ForEach-Object { $_.Message }) -join ' '
        $qAgain = Resolve-BRAVODeployInterruptedUpdate -MarkerPath $qMarker -RuntimeRoot $qRuntime -ReadOnly
        $qAgainText = @($qAgain.Messages | ForEach-Object { $_.Message }) -join ' '
        Test-BRAVOCondition `
            -Condition ($qDone.HasFailure -and $qBrokenFlags -eq '000' -and (Test-Path -LiteralPath $qMarker) -and
                $qBrokenText.Contains('РЕЗЕРВНІ КОПІЇ НЕ СТВОРЮВАТИМУТЬСЯ') -and $qBrokenText.Contains('запустіть цей скрипт ще раз') -and
                $qBrokenText.Contains("-TaskName 'A'") -and $qBrokenText.Contains($qBackup) -and
                -not $qAgain.CanContinue -and $qAgainText.Contains('Відкат того оновлення не вдався')) `
            -Name 'Deploy/FailedRollbackKeepsTasksDisabledWithInstructions' `
            -Failure "після невдалого відкату комплект не підтверджено: завдання лишаються вимкненими, позначка й інструкція є, наступний запуск пояснює стан (flags=$qBrokenFlags; $qBrokenText; again: $qAgainText)"

        [IO.File]::WriteAllText((Join-Path $qRuntime 'A.ps1'), 'old')
        $script:QTasks['A'].Settings.Enabled = $true
        $qNewer = Resolve-BRAVODeployInterruptedUpdate -MarkerPath $qMarker -RuntimeRoot $qRuntime -NewerVersionCheck { '5.3.0' }
        Test-BRAVOCondition `
            -Condition (-not $qNewer.CanContinue -and (& $qFlags) -eq '000') `
            -Name 'Deploy/InterruptedUpdateWithNewerStateKeepsTasksDisabled' `
            -Failure "цілий старий комплект, але записано вищу версію: завдання не вмикаються (flags=$(& $qFlags))"
        $qOld = Resolve-BRAVODeployInterruptedUpdate -MarkerPath $qMarker -RuntimeRoot $qRuntime
        [IO.File]::WriteAllText($qMarker, '{ broken')
        $qCorrupt = Resolve-BRAVODeployInterruptedUpdate -MarkerPath $qMarker -RuntimeRoot $qRuntime
        Test-BRAVOCondition `
            -Condition ($qOld.CanContinue -and (& $qFlags) -eq '101' -and -not $qCorrupt.CanContinue) `
            -Name 'Deploy/InterruptedUpdateResumesOnlyIntactKit' `
            -Failure "цілий комплект із backup повертає завдання й дозволяє продовжити; пошкоджена позначка зупиняє (flags=$(& $qFlags))"

        # --- нові завдання після відкату --------------------------------------
        # A увімкнене, B вимкнене оператором, нових (CATCH, VERIFY, RECOVER) ще немає.
        $qNewNames = @('CATCH', 'VERIFY', 'RECOVER')
        $qManaged = @('A', 'B') + $qNewNames
        $qTwo = {
            $script:QTasks = [ordered]@{}
            foreach ($pair in @(@('A', $true), @('B', $false))) {
                $script:QTasks[$pair[0]] = [pscustomobject]@{ TaskName = $pair[0]; State = 'Ready'
                    Settings = [pscustomobject]@{ Enabled = $pair[1] } }
            }
        }
        $qBegin = {
            New-BRAVODeployQuiesce -TaskPath 'BRAVO-SELFTEST' -LockPath $qLock -MarkerPath $qMarker -RuntimeRoot $qRuntime `
                -BackupRoot $qBackup -FromVersion '5.2.7' -ToVersion '5.3.0' -ManagedNames $qManaged
        }
        $qSetupNew = {
            foreach ($name in $qNewNames + @('FOREIGN')) {
                $script:QTasks[$name] = [pscustomobject]@{ TaskName = $name; State = 'Ready'
                    Settings = [pscustomobject]@{ Enabled = $true } }
            }
            $script:QTasks['A'].Settings.Enabled = $true
            $script:QTasks['B'].Settings.Enabled = $true
        }
        $qNames = { (@($script:QTasks.Keys) -join ',') }
        $qOn = { (@($script:QTasks.Values | Where-Object { $_.Settings.Enabled } | ForEach-Object { $_.TaskName }) -join ',') }

        & $qTwo
        $q = & $qBegin
        [void](Suspend-BRAVODeployKitTask -State $q)
        & $qSetupNew
        [void](Suspend-BRAVODeployKitTask -State $q -AfterSetup)
        $qRemoval = Remove-BRAVODeployNewKitTask -TaskPath $q.TaskPath -NamesBefore $q.NamesBefore -ManagedNames $q.ManagedNames
        [void](Complete-BRAVODeployQuiesce -State $q -KitState Untouched)
        $qAfterRollback = & $qNames
        $qAfterRollbackOn = & $qOn
        $q = & $qBegin
        [void](Suspend-BRAVODeployKitTask -State $q)
        $script:QTasks.Remove('FOREIGN')
        & $qSetupNew
        [void](Suspend-BRAVODeployKitTask -State $q -AfterSetup)
        [void](Complete-BRAVODeployQuiesce -State $q -KitState Consistent)
        Test-BRAVOCondition `
            -Condition (($qRemoval.Removed -join ',') -eq 'CATCH,VERIFY,RECOVER' -and $qRemoval.Failed.Count -eq 0 -and
                $qAfterRollback -eq 'A,B,FOREIGN' -and $qAfterRollbackOn -eq 'A' -and
                (& $qOn) -eq 'A,CATCH,VERIFY,RECOVER') `
            -Name 'Deploy/RollbackRemovesNewTasksSoNextUpdateEnablesThem' `
            -Failure "відкат прибирає лише нові завдання комплекту (не чужі); наступне успішне оновлення вмикає їх, а вимкнене оператором лишає вимкненим (rollback=$qAfterRollback/$qAfterRollbackOn final=$(& $qOn))"

        $script:QUnregisterFails = 'VERIFY'
        $qRemoval = Remove-BRAVODeployNewKitTask -TaskPath '\BRAVO-SELFTEST\' -NamesBefore @('A', 'B') -ManagedNames $qManaged
        $script:QUnregisterFails = ''
        Test-BRAVOCondition `
            -Condition ($qRemoval.Failed.Count -eq 1 -and
                $qRemoval.Failed[0].Contains("Unregister-ScheduledTask -TaskPath '\BRAVO-SELFTEST\' -TaskName 'VERIFY' -Confirm:`$false")) `
            -Name 'Deploy/FailedNewTaskRemovalNamesExactCommand' `
            -Failure "неприбране завдання мусить називатися з точною командою ($($qRemoval.Failed -join '; '))"

        # переривання між реєстрацією й відкатом: знімок лежить у позначці
        [IO.File]::WriteAllText((Join-Path $qRuntime 'A.ps1'), 'old')
        & $qTwo
        $q = & $qBegin
        [void](Suspend-BRAVODeployKitTask -State $q)
        & $qSetupNew
        [void](Suspend-BRAVODeployKitTask -State $q -AfterSetup)
        Set-BRAVODeployQuiesceStage -State $q -Stage Replacing
        $q.LockStream.Dispose()
        $qNext = Resolve-BRAVODeployInterruptedUpdate -MarkerPath $qMarker -RuntimeRoot $qRuntime
        $qResumed = & $qNames
        & $qTwo
        $q = & $qBegin
        $q.LockStream.Dispose()
        & $qSetupNew
        $qOldMarker = [IO.File]::ReadAllText($qMarker) | ConvertFrom-Json
        $qOldMarker.PSObject.Properties.Remove('namesBefore')
        $qOldMarker.PSObject.Properties.Remove('managedNames')
        $qOldMarker.stage = 'Replacing'
        [IO.File]::WriteAllText($qMarker, ($qOldMarker | ConvertTo-Json))
        $qLegacy = Resolve-BRAVODeployInterruptedUpdate -MarkerPath $qMarker -RuntimeRoot $qRuntime
        Test-BRAVOCondition `
            -Condition ($qNext.CanContinue -and $qResumed -eq 'A,B,FOREIGN' -and
                $qLegacy.CanContinue -and (& $qNames) -eq 'A,B,CATCH,VERIFY,RECOVER,FOREIGN') `
            -Name 'Deploy/InterruptedUpdateRemovesNewTasksFromSnapshot' `
            -Failure "після переривання нові завдання прибираються за знімком із позначки; позначка без знімка нічого не прибирає (resumed=$qResumed legacy=$(& $qNames))"

        # переривання ДО повторного вимкнення: BRAVO_SETUP уже ввімкнув і B
        & $qTwo
        $q = & $qBegin
        [void](Suspend-BRAVODeployKitTask -State $q)
        & $qSetupNew
        Set-BRAVODeployQuiesceStage -State $q -Stage Replacing
        $q.LockStream.Dispose()
        $qNext = Resolve-BRAVODeployInterruptedUpdate -MarkerPath $qMarker -RuntimeRoot $qRuntime
        Test-BRAVOCondition `
            -Condition ($qNext.CanContinue -and (& $qOn) -eq 'A,FOREIGN' -and -not (Test-Path -LiteralPath $qMarker)) `
            -Name 'Deploy/InterruptedUpdateKeepsOperatorDisabledTask' `
            -Failure "після переривання завдання, вимкнене оператором, лишається вимкненим, хоч BRAVO_SETUP його ввімкнув (on=$(& $qOn))"

        # збій повторного вимкнення: позначка мусить пам'ятати, що B вимкнув оператор
        & $qTwo
        $q = & $qBegin
        [void](Suspend-BRAVODeployKitTask -State $q)
        & $qSetupNew
        $script:QDisableFails = 'B'
        $qDone = Complete-BRAVODeployQuiesce -State $q -KitState Untouched
        $script:QDisableFails = ''
        $qKeptMarker = Test-Path -LiteralPath $qMarker
        $qLeftOn = & $qOn
        $qNext = Resolve-BRAVODeployInterruptedUpdate -MarkerPath $qMarker -RuntimeRoot $qRuntime
        Test-BRAVOCondition `
            -Condition ($qDone.HasFailure -and $qKeptMarker -and $qLeftOn -match '(^|,)B(,|$)' -and $qNext.CanContinue -and
                (& $qOn) -notmatch '(^|,)B(,|$)' -and -not (Test-Path -LiteralPath $qMarker)) `
            -Name 'Deploy/FailedDisableKeepsMarkerForRetry' `
            -Failure "не вимкнене знову завдання лишає позначку, і наступний запуск його вимикає (marker=$qKeptMarker before=$qLeftOn after=$(& $qOn))"

        # після повернення файлів завдання реєструються з повернутого комплекту
        $qInterrupt = {
            & $qTwo
            $q = & $qBegin
            [void](Suspend-BRAVODeployKitTask -State $q)
            & $qSetupNew
            Set-BRAVODeployQuiesceStage -State $q -Stage Replacing
            $q.LockStream.Dispose()
        }
        $script:QRegistered = 0
        $qRegister = { $script:QRegistered++; $script:QTasks['A'].Settings.Enabled = $true; $script:QTasks['B'].Settings.Enabled = $true }
        & $qInterrupt
        $qBad = Resolve-BRAVODeployInterruptedUpdate -MarkerPath $qMarker -RuntimeRoot $qRuntime -TaskRegistration { [void](& $qRegister); 'код 1' }
        $qBadOn = & $qOn
        $qBadMarker = Test-Path -LiteralPath $qMarker
        $qGood = Resolve-BRAVODeployInterruptedUpdate -MarkerPath $qMarker -RuntimeRoot $qRuntime -TaskRegistration $qRegister
        Test-BRAVOCondition `
            -Condition (-not $qBad.CanContinue -and $qBadMarker -and $qBadOn -eq 'A,FOREIGN' -and
                $qGood.CanContinue -and $script:QRegistered -eq 2 -and (& $qOn) -eq 'A,FOREIGN' -and
                -not (Test-Path -LiteralPath $qMarker) -and $qUpdater.Contains('} -TaskRegistration {')) `
            -Name 'Deploy/InterruptedUpdateReregistersRestoredTasks' `
            -Failure "після переривання завдання реєструються з повернутого комплекту; збій лишає позначку, але не бекапи без завдань (bad=$qBadOn marker=$qBadMarker calls=$($script:QRegistered) after=$(& $qOn))"

        # --- точне відновлення наступним запуском (лише deploy\) ---------------
        $qStaged = Join-Path $qBox 'staged'
        $qMixed2 = Join-Path $qBox 'runtime2'
        $qBackup2 = Join-Path $qBox 'backup2'
        $qWrite = {
            param([string]$Dir, [hashtable]$Files, [string]$Version)
            if (Test-Path -LiteralPath $Dir) { Remove-Item -LiteralPath $Dir -Recurse -Force }
            [void][IO.Directory]::CreateDirectory($Dir)
            $all = @{} + $Files
            $all['VERSION.json'] = '{"packageVersion":"' + $Version + '"}'
            $hashes = @{}
            foreach ($name in $all.Keys) {
                [IO.File]::WriteAllText((Join-Path $Dir $name), $all[$name])
                $hashes[$name] = Get-BRAVODeployFileSha256 -Path (Join-Path $Dir $name)
            }
            [IO.File]::WriteAllText((Join-Path $Dir 'RUNTIME_MANIFEST.json'), (@{ files = $hashes } | ConvertTo-Json))
        }
        $qInterrupt = {
            param([string]$BackupText = 'old', [string]$Newer = '')
            & $qWrite $qStaged @{ 'A.ps1' = 'new'; 'C.ps1' = 'new' } '5.3.0'
            & $qWrite $qBackup2 @{ 'A.ps1' = 'old' } '5.2.7'
            [IO.File]::WriteAllText((Join-Path $qBackup2 'A.ps1'), $BackupText)
            & $qWrite $qMixed2 @{ 'A.ps1' = 'new'; 'C.ps1' = 'new' } '5.3.0'
            [IO.File]::WriteAllText((Join-Path $qMixed2 'A.ps1'), 'new-half')
            [IO.File]::WriteAllText((Join-Path $qMixed2 'operator.txt'), 'site')
            & $qTwo
            $state = New-BRAVODeployQuiesce -TaskPath 'BRAVO-SELFTEST' -LockPath $qLock -MarkerPath $qMarker -RuntimeRoot $qMixed2 `
                -BackupRoot $qBackup2 -FromVersion '5.2.7' -ToVersion '5.3.0' -ManagedNames $qManaged -StagedRoot $qStaged
            [void](Suspend-BRAVODeployKitTask -State $state)
            Set-BRAVODeployQuiesceStage -State $state -Stage Replacing
            $state.LockStream.Dispose()
            & $qSetupNew
            $script:QNewer = $Newer
            Resolve-BRAVODeployInterruptedUpdate -MarkerPath $qMarker -RuntimeRoot $qMixed2 -KitRoot (Join-Path $qBox 'deploy-only') `
                -ScriptPath 'D:\kit\deploy\Update-BRAVOServer.ps1' -ExcludeFiles @('BRAVO.local.config') `
                -NewerVersionCheck { if ($script:QNewer) { $script:QNewer } }
        }
        $qRead = { param([string]$Name) [IO.File]::ReadAllText((Join-Path $qMixed2 $Name)) }

        $qAuto = & $qInterrupt
        Test-BRAVOCondition `
            -Condition ($qAuto.CanContinue -and (& $qRead 'A.ps1') -eq 'old' -and (& $qRead 'operator.txt') -eq 'site' -and
                -not (Test-Path -LiteralPath (Join-Path $qMixed2 'C.ps1')) -and (& $qNames) -eq 'A,B,FOREIGN' -and
                (& $qOn) -eq 'A,FOREIGN' -and -not (Test-Path -LiteralPath $qMarker)) `
            -Name 'Deploy/InterruptedReplaceIsRestoredExactlyFromConfirmedBackup' `
            -Failure "підтверджений backup: наступний запуск точно відновлює файли, прибирає нові завдання й повертає увімкнені (names=$(& $qNames) on=$(& $qOn); $(@($qAuto.Messages | ForEach-Object { $_.Message }) -join ' | '))"

        $qRefused = @(
            foreach ($case in @(@('tampered', ''), @('old', '5.3.0'))) {
                $result = & $qInterrupt $case[0] $case[1]
                $text = @($result.Messages | ForEach-Object { $_.Message }) -join "`n"
                [int](-not $result.CanContinue -and (& $qRead 'A.ps1') -eq 'new-half' -and (Test-Path -LiteralPath $qMarker) -and
                    $text.Contains("Enable-ScheduledTask -TaskPath '\BRAVO-SELFTEST\' -TaskName 'A'") -and
                    $text.Contains('Remove-Item -LiteralPath ') -and
                    $text.Contains("& 'D:\kit\deploy\Update-BRAVOServer.ps1' -RuntimeRoot ") -and $text.Contains("-Tag 'v5.3.0' -Force"))
                Remove-Item -LiteralPath $qMarker -Force
            }) -join ''
        Test-BRAVOCondition -Condition ($qRefused -eq '11') -Name 'Deploy/InterruptedReplaceWithoutConfirmedBackupLeavesRuntime' `
            -Failure "непідтверджений backup або вища записана версія: runtime не чіпається, оператор отримує один блок команд (flags=$qRefused)"

        # --- корінь Планувальника ----------------------------------------------
        $script:QTasks = [ordered]@{}
        foreach ($pair in @(@('NightlyBackup', $true), @('Foreign', $true), @('BRAVO_OFF', $false))) {
            $script:QTasks[$pair[0]] = [pscustomobject]@{ TaskName = $pair[0]; State = 'Ready'
                Settings = [pscustomobject]@{ Enabled = $pair[1] } }
        }
        $q = New-BRAVODeployQuiesce -TaskPath '\' -LockPath $qLock -MarkerPath $qMarker -RuntimeRoot $qRuntime `
            -BackupRoot $qBackup -FromVersion '5.2.7' -ToVersion '5.3.0' -ManagedNames @('nightlybackup')
        [void](Suspend-BRAVODeployKitTask -State $q)
        $qRootDuring = & $qOn
        $q.LockStream.Dispose()
        $qNext = Resolve-BRAVODeployInterruptedUpdate -MarkerPath $qMarker -RuntimeRoot $qRuntime
        Test-BRAVOCondition `
            -Condition (($q.EnabledBefore -join ',') -eq 'NightlyBackup' -and ($q.DisabledBefore -join ',') -eq 'BRAVO_OFF' -and
                $qRootDuring -eq 'Foreign' -and $qNext.CanContinue -and (& $qOn) -eq 'NightlyBackup,Foreign') `
            -Name 'Deploy/RootTaskFolderIncludesConfiguredNamesOnly' `
            -Failure "у корені Планувальника зупиняються й повертаються BRAVO* та налаштовані імена, чужі не чіпаються (during=$qRootDuring after=$(& $qOn))"

        # --- копії після оновлення ---------------------------------------------
        $qNoBackup = {
            param([bool]$Archive)
            $script:QTasks = [ordered]@{}
            foreach ($pair in @(@('BRAVO_ARCHIV', $Archive), @('BRAVO_HEALTH', $true))) {
                $script:QTasks[$pair[0]] = [pscustomobject]@{ TaskName = $pair[0]; State = 'Ready'
                    Settings = [pscustomobject]@{ Enabled = $pair[1] } }
            }
            Get-BRAVODeployNoBackupWarning -TaskPath '\BRAVO-SELFTEST\' -BackupTaskName 'BRAVO_ARCHIV'
        }
        $qOff = & $qNoBackup $false
        $qFine = & $qNoBackup $true
        Test-BRAVOCondition `
            -Condition ($null -eq $qFine -and $qOff.Contains('НЕ СТВОРЮВАТИМУТЬСЯ') -and
                $qUpdater.LastIndexOf('if ($noBackup) { Write-Warn2 $noBackup }') -gt $qUpdater.LastIndexOf("Write-Step 'ГОТОВО'")) `
            -Name 'Deploy/SummaryWarnsWhenBackupTaskDisabled' `
            -Failure "після успішного оновлення з вимкненим BRAVO_ARCHIV останнім рядком має бути попередження, що копій не буде ($qOff)"

        # --- лише deploy\: guard встановленого комплекту останній ---------------
        $wrapper = [System.Management.Automation.Language.Parser]::ParseInput($qUpdater, [ref]$null, [ref]$null).Find({ param($n)
            $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Get-BRAVODeployUpdaterNewerVersion' }, $true)
        . ([scriptblock]::Create($wrapper.Extent.Text))
        function Get-BRAVODeployNewerRecordedVersion {
            param([string[]]$GuardPaths, $Version, $RuntimeRoot, $StatePath, $MachineAllowDowngrade)
            $script:QGuards = $GuardPaths
        }
        $qPrevKitRoot = Get-Variable -Name KitRoot -Scope Script -ValueOnly -ErrorAction SilentlyContinue
        $script:KitRoot = Join-Path $qBox 'deploy-only'
        $staged = $null
        $RuntimeRoot = $qRuntime
        [void](Get-BRAVODeployUpdaterNewerVersion -Version '5.2.7')
        $qGuardsPlain = @($script:QGuards)
        [void](Get-BRAVODeployUpdaterNewerVersion -Version '5.2.7' -StagedRoot $qStaged)
        $qGuardsStaged = @($script:QGuards)
        $script:KitRoot = $qPrevKitRoot
        Test-BRAVOCondition `
            -Condition ($qGuardsPlain.Count -eq 2 -and $qGuardsPlain[-1] -eq (Join-Path $qRuntime 'BRAVO_RUNTIME_GUARD.ps1') -and
                $qGuardsStaged.Count -eq 3 -and $qGuardsStaged[-1] -eq $qGuardsPlain[-1] -and
                $qGuardsStaged[1] -eq (Join-Path $qStaged 'BRAVO_RUNTIME_GUARD.ps1')) `
            -Name 'Deploy/RecoveryFallsBackToInstalledGuard' `
            -Failure "без guard поруч і без staging (скопійовано лише deploy\) версію читає guard встановленого комплекту: $($qGuardsPlain -join '; ')"

        # --- порядок у самому оновлювачі --------------------------------------
        $qAt = {
            param([string]$Needle, [int]$From = 0)
            $qUpdater.IndexOf($Needle, $From)
        }
        $qBackupAt = & $qAt '$rcBackup = New-BRAVODeployBackupCopy'
        Test-BRAVOCondition `
            -Condition (
                (& $qAt '$notDisabled = @(Suspend-BRAVODeployUpdaterTask)') -ge 0 -and
                (& $qAt '$notDisabled = @(Suspend-BRAVODeployUpdaterTask)') -lt $qBackupAt -and
                (& $qAt 'Wait-BRAVODeployKitTaskIdle -State') -lt $qBackupAt -and
                (& $qAt "-Stage 'Replacing'") -lt (& $qAt '$rcDeploy = robocopy') -and
                (& $qAt 'Suspend-BRAVODeployUpdaterTask -AfterSetup' (& $qAt '$sched = Invoke-BRAVODeployKitScript')) -lt
                    (& $qAt '$val = Invoke-BRAVODeployKitScript') -and
                -not ($qUpdater -match '&\s+\.\\BRAVO_') -and
                $qUpdater.Substring($qUpdater.LastIndexOf('} finally {')).Contains('Complete-BRAVODeployUpdaterTask')) `
            -Name 'Deploy/UpdaterPausesTasksAroundReplace' `
            -Failure 'Update-BRAVOServer.ps1 мусить вимикати завдання й чекати до backup, позначати етап до заміни, лишати їх вимкненими між BRAVO_SETUP і -ValidateOnly, запускати скрипти комплекту окремим процесом і повертати завдання у finally'
    } finally {
        $script:QTasks = $null
        if (Test-Path -LiteralPath $qBox) { Remove-Item -LiteralPath $qBox -Recurse -Force -ErrorAction SilentlyContinue }
    }
}

# =====================================================================
# Update-BRAVOServer.ps1: дві папки завдань і конфігурація встановленого комплекту
# =====================================================================
# Планувальник фейковий і розрізняє папки: ключ завдання - "папка|ім'я".
& {
    $fDeploy = Join-Path $root 'deploy'
    $fUpdater = [IO.File]::ReadAllText((Join-Path $fDeploy 'Update-BRAVOServer.ps1'), [Text.Encoding]::UTF8)
    . (Join-Path $fDeploy 'BRAVO.Deploy.Rollback.ps1')
    . (Join-Path $fDeploy 'BRAVO.Deploy.Staging.ps1')
    . (Join-Path $fDeploy 'BRAVO.Deploy.Version.ps1')
    . (Join-Path $fDeploy 'BRAVO.Deploy.Quiesce.ps1')

    $fBox = Join-Path ([IO.Path]::GetTempPath()) ('bravo_folders_' + [guid]::NewGuid().ToString('N'))
    [void][IO.Directory]::CreateDirectory($fBox)
    try {
        $script:FTasks = [ordered]@{}
        function Get-ScheduledTask {
            [CmdletBinding()] param([string]$TaskPath)
            foreach ($key in @($script:FTasks.Keys)) { if ($script:FTasks[$key].TaskPath -eq $TaskPath) { $script:FTasks[$key] } }
        }
        function Disable-ScheduledTask {
            [CmdletBinding()] param([string]$TaskPath, [string]$TaskName)
            $script:FTasks[$TaskPath + '|' + $TaskName].Settings.Enabled = $false
        }
        function Enable-ScheduledTask {
            [CmdletBinding()] param([string]$TaskPath, [string]$TaskName)
            $script:FTasks[$TaskPath + '|' + $TaskName].Settings.Enabled = $true
        }
        function Unregister-ScheduledTask {
            [CmdletBinding(SupportsShouldProcess = $true)] param([string]$TaskPath, [string]$TaskName)
            $script:FTasks.Remove($TaskPath + '|' + $TaskName)
        }
        $fAdd = {
            param([string]$Folder, [string]$Name, [bool]$Enabled)
            $script:FTasks[$Folder + '|' + $Name] = [pscustomobject]@{ TaskPath = $Folder; TaskName = $Name; State = 'Ready'
                Settings = [pscustomobject]@{ Enabled = $Enabled } }
        }
        $fOn = { (@($script:FTasks.Values | Where-Object { $_.Settings.Enabled } | ForEach-Object { $_.TaskPath + $_.TaskName }) -join ',') }
        $fAll = { (@($script:FTasks.Values | ForEach-Object { $_.TaskPath + $_.TaskName }) -join ',') }
        $fManaged = @('BRAVO_ARCHIV', 'BRAVO_HEALTH', 'BRAVO_NEW')
        # 5.2.7: завдання в \OLD\ (папка з BRAVO.config). У \BRAVO\, куди писатиме
        # інсталятор 5.3, уже лежать однойменні: одне увімкнене, одне вимкнув оператор.
        $fSeed = {
            $script:FTasks = [ordered]@{}
            & $fAdd '\OLD\' 'BRAVO_ARCHIV' $true
            & $fAdd '\OLD\' 'BRAVO_HEALTH' $true
            & $fAdd '\OLD\' 'OWN' $true
            & $fAdd '\OLD\' 'OPOFF' $false
            & $fAdd '\BRAVO\' 'BRAVO_ARCHIV' $true
            & $fAdd '\BRAVO\' 'BRAVO_HEALTH' $false
        }
        $fSeedOn = '\OLD\BRAVO_ARCHIV,\OLD\BRAVO_HEALTH,\OLD\OWN,\BRAVO\BRAVO_ARCHIV'
        # BRAVO_SETUP нового комплекту: реєструє свої завдання увімкненими лише в \BRAVO\.
        $fSetupNew = { foreach ($name in $fManaged) { & $fAdd '\BRAVO\' $name $true } }
        $fMarker = Join-Path $fBox 'pending.json'
        $fLock = Join-Path $fBox 'BRAVO_OPERATION.lock'
        $fRuntime = Join-Path $fBox 'runtime'
        $fBackup = Join-Path $fBox 'backup'
        foreach ($dir in @($fRuntime, $fBackup)) {
            [void][IO.Directory]::CreateDirectory($dir)
            [IO.File]::WriteAllText((Join-Path $dir 'A.ps1'), 'old')
            [IO.File]::WriteAllText((Join-Path $dir 'RUNTIME_MANIFEST.json'),
                (@{ files = @{ 'A.ps1' = (Get-BRAVODeployFileSha256 -Path (Join-Path $dir 'A.ps1')) } } | ConvertTo-Json))
        }
        $fBegin = {
            param([string[]]$Other = @('\BRAVO\'))
            New-BRAVODeployQuiesce -TaskPath '\OLD\' -OtherTaskPath $Other -LockPath $fLock -MarkerPath $fMarker `
                -RuntimeRoot $fRuntime -BackupRoot $fBackup -FromVersion '5.2.7' -ToVersion '5.3.0' -ManagedNames $fManaged
        }
        # Сценарій, що кидає виняток (зокрема на коді без другої папки), - це провал перевірки, а не suite.
        $fRun = {
            param([scriptblock]$Scenario)
            try { & $Scenario } catch {
                if (Test-Path -LiteralPath $fMarker) { Remove-Item -LiteralPath $fMarker -Force -ErrorAction SilentlyContinue }
                [pscustomobject]@{ Error = $_.Exception.Message }
            }
        }
        $fText = { param($Result) $(if ($null -ne $Result.PSObject.Properties['Error']) { 'виняток: ' + $Result.Error } else { ($Result | ConvertTo-Json -Compress -Depth 3) }) }

        # --- 5.2.7 -> 5.3, папки різні: успіх --------------------------------
        $fSuccess = & $fRun {
            & $fSeed
            $q = & $fBegin
            $notDisabled = @(Suspend-BRAVODeployKitTask -State $q)
            $during = & $fOn
            $marker = [IO.File]::ReadAllText($fMarker) | ConvertFrom-Json
            $script:FTasks['\BRAVO\|BRAVO_ARCHIV'].State = 'Running'
            $running = @(Wait-BRAVODeployKitTaskIdle -State $q -TimeoutSeconds 0)
            $script:FTasks['\BRAVO\|BRAVO_ARCHIV'].State = 'Ready'
            & $fSetupNew
            $notDisabled += @(Suspend-BRAVODeployKitTask -State $q -AfterSetup)
            $between = & $fOn
            $done = Complete-BRAVODeployQuiesce -State $q -KitState Consistent
            $warnings = @($done.Messages | Where-Object { $_.Severity -eq 'Warning' } | ForEach-Object { $_.Message }) -join ' | '
            $archiveOn = Get-BRAVODeployNoBackupWarning -TaskPath $q.TaskPath -OtherTaskPath $q.TaskPaths -BackupTaskName 'BRAVO_ARCHIV' -ManagedNames $fManaged
            $after = & $fOn
            $script:FTasks['\BRAVO\|BRAVO_ARCHIV'].Settings.Enabled = $false
            $archiveOff = Get-BRAVODeployNoBackupWarning -TaskPath $q.TaskPath -OtherTaskPath $q.TaskPaths -BackupTaskName 'BRAVO_ARCHIV' -ManagedNames $fManaged
            [pscustomobject]@{
                NotDisabled = $notDisabled.Count; During = $during; Between = $between; After = $after
                Running = ($running -join ','); HasFailure = $done.HasFailure; Warnings = $warnings
                MarkerPaths = (@($marker.taskPaths) -join ','); MarkerEnabled = (@($marker.enabledTasks) -join ',')
                MarkerLeft = (Test-Path -LiteralPath $fMarker); ArchiveOn = [string]$archiveOn; ArchiveOff = [string]$archiveOff
            }
        }
        Test-BRAVOCondition `
            -Condition ($null -eq $fSuccess.PSObject.Properties['Error'] -and $fSuccess.NotDisabled -eq 0 -and
                $fSuccess.During -eq '' -and $fSuccess.Between -eq '' -and $fSuccess.Running -eq '\BRAVO\BRAVO_ARCHIV' -and
                $fSuccess.MarkerPaths -eq '\OLD\,\BRAVO\' -and
                $fSuccess.MarkerEnabled -eq 'BRAVO_ARCHIV,BRAVO_HEALTH,OWN,\BRAVO\BRAVO_ARCHIV') `
            -Name 'Deploy/QuiesceCoversInstallerTaskFolder' `
            -Failure "папка інсталятора нового комплекту відрізняється від папки встановленого: на час заміни вимикаються завдання обох, запущене в будь-якій виявляється, а позначка зберігає папку кожного завдання ($(& $fText $fSuccess))"
        Test-BRAVOCondition `
            -Condition ($null -eq $fSuccess.PSObject.Properties['Error'] -and -not $fSuccess.HasFailure -and -not $fSuccess.MarkerLeft -and
                $fSuccess.After -eq '\OLD\OWN,\BRAVO\BRAVO_ARCHIV,\BRAVO\BRAVO_NEW' -and
                $fSuccess.Warnings.Contains('\OLD\BRAVO_ARCHIV') -and $fSuccess.Warnings.Contains('\OLD\BRAVO_HEALTH') -and
                $fSuccess.Warnings.Contains('видаліть') -and $fSuccess.Warnings.Contains("-TaskPath '\BRAVO\' -TaskName 'BRAVO_HEALTH'") -and
                $fSuccess.ArchiveOn -eq '' -and $fSuccess.ArchiveOff.Contains("-TaskPath '\BRAVO\' -TaskName 'BRAVO_ARCHIV'")) `
            -Name 'Deploy/OldFolderKitTasksStayDisabledNextToNewOnes' `
            -Failure "після успіху вмикаються завдання нового комплекту й власні; завдання комплекту зі старої папки лишаються вимкненими з попередженням, однойменне вимкнене оператором у новій папці не вмикається, а попередження про копії дивиться в обидві папки ($(& $fText $fSuccess))"

        # --- 5.2.7 -> 5.3, папки різні: відкат -------------------------------
        $fRollback = & $fRun {
            & $fSeed
            $q = & $fBegin
            [void](Suspend-BRAVODeployKitTask -State $q)
            & $fSetupNew
            [void](Suspend-BRAVODeployKitTask -State $q -AfterSetup)
            $removal = Remove-BRAVODeployNewKitTask -TaskPath $q.TaskPath -OtherTaskPath $q.TaskPaths `
                -NamesBefore $q.NamesBefore -ManagedNames $q.ManagedNames
            $done = Complete-BRAVODeployQuiesce -State $q -KitState Untouched
            [pscustomobject]@{ Removed = ($removal.Removed -join ','); Failed = @($removal.Failed).Count
                HasFailure = $done.HasFailure; All = (& $fAll); On = (& $fOn); MarkerLeft = (Test-Path -LiteralPath $fMarker) }
        }
        Test-BRAVOCondition `
            -Condition ($null -eq $fRollback.PSObject.Properties['Error'] -and $fRollback.Removed -eq '\BRAVO\BRAVO_NEW' -and
                $fRollback.Failed -eq 0 -and -not $fRollback.HasFailure -and -not $fRollback.MarkerLeft -and $fRollback.On -eq $fSeedOn -and
                $fRollback.All -eq '\OLD\BRAVO_ARCHIV,\OLD\BRAVO_HEALTH,\OLD\OWN,\OLD\OPOFF,\BRAVO\BRAVO_ARCHIV,\BRAVO\BRAVO_HEALTH') `
            -Name 'Deploy/RollbackAcrossTaskFoldersRestoresEachFolder' `
            -Failure "відкат прибирає лише нові завдання з папки інсталятора й повертає кожній папці її стан; однойменні завдання двох папок не плутаються ($(& $fText $fRollback))"

        # --- обрив після BRAVO_SETUP і відновлення наступним запуском ---------
        $fInterrupt = {
            & $fSeed
            $q = & $fBegin
            [void](Suspend-BRAVODeployKitTask -State $q)
            Set-BRAVODeployQuiesceStage -State $q -Stage Replacing
            & $fSetupNew
            $q.LockStream.Dispose()
        }
        $fResume = & $fRun {
            # файли вже замінено частково, а зареєстроване новим комплектом завдання виконується
            & $fInterrupt
            [IO.File]::WriteAllText((Join-Path $fRuntime 'A.ps1'), 'new-half')
            $script:FTasks['\BRAVO\|BRAVO_NEW'].State = 'Running'
            $busy = Resolve-BRAVODeployInterruptedUpdate -MarkerPath $fMarker -RuntimeRoot $fRuntime
            $busyOn = & $fOn
            [IO.File]::WriteAllText((Join-Path $fRuntime 'A.ps1'), 'old')
            # файли старі, але на сервері вже записано вищу версію
            & $fInterrupt
            $blocked = Resolve-BRAVODeployInterruptedUpdate -MarkerPath $fMarker -RuntimeRoot $fRuntime -NewerVersionCheck { '5.3.0' }
            $blockedOn = & $fOn
            # файли старі: наступний запуск повертає все сам
            & $fInterrupt
            $next = Resolve-BRAVODeployInterruptedUpdate -MarkerPath $fMarker -RuntimeRoot $fRuntime
            [pscustomobject]@{ Busy = (-not $busy.CanContinue); BusyOn = $busyOn
                BusyText = (@($busy.Messages | ForEach-Object { $_.Message }) -join ' | ')
                Blocked = (-not $blocked.CanContinue); BlockedOn = $blockedOn
                BlockedText = (@($blocked.Messages | ForEach-Object { $_.Message }) -join ' | ')
                CanContinue = $next.CanContinue; All = (& $fAll); On = (& $fOn); MarkerLeft = (Test-Path -LiteralPath $fMarker) }
        }
        Test-BRAVOCondition `
            -Condition ($null -eq $fResume.PSObject.Properties['Error'] -and
                $fResume.Busy -and $fResume.BusyOn -eq '' -and $fResume.BusyText.Contains('Виконуються завдання: \BRAVO\BRAVO_NEW') -and
                $fResume.Blocked -and $fResume.BlockedOn -eq '' -and
                $fResume.BlockedText.Contains("-TaskPath '\BRAVO\' -TaskName 'BRAVO_ARCHIV'") -and
                $fResume.BlockedText.Contains("-TaskPath '\OLD\' -TaskName 'BRAVO_ARCHIV'") -and
                $fResume.CanContinue -and -not $fResume.MarkerLeft -and $fResume.On -eq $fSeedOn -and
                $fResume.All -eq '\OLD\BRAVO_ARCHIV,\OLD\BRAVO_HEALTH,\OLD\OWN,\OLD\OPOFF,\BRAVO\BRAVO_ARCHIV,\BRAVO\BRAVO_HEALTH') `
            -Name 'Deploy/InterruptedUpdateAcrossTaskFoldersIsResumed' `
            -Failure "після обриву наступний запуск за позначкою вимикає завдання обох папок і бачить запущене в будь-якій, прибирає зареєстровані перерваним оновленням і повертає кожній папці її стан ($(& $fText $fResume))"

        # --- позначка попереднього формату (5.3.0-rc.2): одна папка, самі імена --
        $fLegacy = & $fRun {
            & $fSeed
            foreach ($task in @($script:FTasks.Values)) { $task.Settings.Enabled = $false }
            [IO.File]::WriteAllText($fMarker, (([ordered]@{
                        schemaVersion = 1; stage = 'Replacing'; runtimeRoot = $fRuntime; backupRoot = $fBackup; stagedRoot = ''
                        fromVersion = '5.2.7'; toVersion = '5.3.0'; lockPath = $fLock; taskPath = '\OLD\'
                        enabledTasks = @('BRAVO_ARCHIV', 'BRAVO_HEALTH', 'OWN')
                        namesBefore = @('BRAVO_ARCHIV', 'BRAVO_HEALTH', 'OWN', 'OPOFF'); managedNames = $fManaged
                        createdAt = (Get-Date).ToString('o') }) | ConvertTo-Json), (New-Object Text.UTF8Encoding($true)))
            $next = Resolve-BRAVODeployInterruptedUpdate -MarkerPath $fMarker -RuntimeRoot $fRuntime
            [pscustomobject]@{ CanContinue = $next.CanContinue; On = (& $fOn); MarkerLeft = (Test-Path -LiteralPath $fMarker)
                Text = (@($next.Messages | ForEach-Object { $_.Message }) -join ' | ') }
        }
        Test-BRAVOCondition `
            -Condition ($null -eq $fLegacy.PSObject.Properties['Error'] -and $fLegacy.CanContinue -and -not $fLegacy.MarkerLeft -and
                $fLegacy.On -eq '\OLD\BRAVO_ARCHIV,\OLD\BRAVO_HEALTH,\OLD\OWN' -and
                $fLegacy.Text.Contains('завдання в \OLD\: BRAVO_ARCHIV, BRAVO_HEALTH, OWN')) `
            -Name 'Deploy/InterruptedUpdateReadsPreviousMarkerFormat' `
            -Failure "позначку без переліку папок читаємо як одну папку з іменами: завдання в ній повертаються, однойменні в іншій папці не чіпаються ($(& $fText $fLegacy))"

        # --- та сама папка: стан, позначка й повідомлення без змін --------------
        $fSame = & $fRun {
            & $fSeed
            $q = & $fBegin @('OLD', '\old\', '')
            [void](Suspend-BRAVODeployKitTask -State $q)
            $during = & $fOn
            $marker = [IO.File]::ReadAllText($fMarker) | ConvertFrom-Json
            $script:FTasks['\OLD\|OWN'].State = 'Running'
            $running = @(Wait-BRAVODeployKitTaskIdle -State $q -TimeoutSeconds 0)
            $script:FTasks['\OLD\|OWN'].State = 'Ready'
            $done = Complete-BRAVODeployQuiesce -State $q -KitState Untouched
            [pscustomobject]@{ Paths = (@($q.TaskPaths) -join ','); Enabled = (@($q.EnabledBefore) -join ','); Before = (@($q.NamesBefore) -join ',')
                MarkerPaths = (@($marker.taskPaths) -join ','); MarkerEnabled = (@($marker.enabledTasks) -join ','); MarkerPath = [string]$marker.taskPath
                During = $during; Running = ($running -join ','); On = (& $fOn); HasFailure = $done.HasFailure
                Text = (@($done.Messages | ForEach-Object { $_.Message }) -join ' | ') }
        }
        Test-BRAVOCondition `
            -Condition ($null -eq $fSame.PSObject.Properties['Error'] -and $fSame.Paths -eq '\OLD\' -and $fSame.MarkerPaths -eq '\OLD\' -and
                $fSame.MarkerPath -eq '\OLD\' -and $fSame.Enabled -eq 'BRAVO_ARCHIV,BRAVO_HEALTH,OWN' -and
                $fSame.MarkerEnabled -eq $fSame.Enabled -and $fSame.Before -eq 'BRAVO_ARCHIV,BRAVO_HEALTH,OWN,OPOFF' -and
                $fSame.During -eq '\BRAVO\BRAVO_ARCHIV' -and $fSame.Running -eq 'OWN' -and -not $fSame.HasFailure -and
                $fSame.On -eq $fSeedOn -and $fSame.Text -eq 'завдання Планувальника повернуто (увімкнено: 3)') `
            -Name 'Deploy/SameTaskFolderKeepsStateAndMarkerShape' `
            -Failure "папка інсталятора та сама, що у встановленого комплекту: одна папка, завдання названо іменами, сусідню папку не зачеплено, повідомлення ті самі ($(& $fText $fSame))"

        # --- конфігурація встановленого комплекту ------------------------------
        # Завантажувач фейковий: повертає, з якими параметрами його викликано й звідки.
        $fKit = Join-Path $fBox 'kit'
        [void][IO.Directory]::CreateDirectory($fKit)
        $fLoader = @'
function Import-BravoConfiguration {
    param([string]$ConfigRoot, [string]$ConfigPath, [string]$RuntimeRoot, [switch]$DisallowLegacyPrimaryAutoDetect)
    if ($env:BRAVO_SELFTEST_PROBE_FAIL -eq '1') { exit 3 }
    $caller = [string]$MyInvocation.ScriptName
    $global:maintenanceSettings = @{ Limits = @{ MinimumFreeSpaceGB = 7
            ExcludedDrives = @($caller, (Get-Acl -LiteralPath (Split-Path -Parent $caller)).Sddl) } }
    $global:effectiveLimsRoot = (@($PSBoundParameters.Keys | Sort-Object) -join ',')
    $global:schedulerSettings = @{ TaskPath = $(if ($ConfigPath) { '\FROM_BRAVO_CONFIG\' } else { '\BRAVO\' })
        Backup = @{ TaskName = 'BRAVO_ARCHIV' }; Health = @{ TaskName = 'BRAVO_HEALTH' } }
    $global:operationLockSettings = @{ Path = [string]$ConfigPath }
}
'@
        [IO.File]::WriteAllText((Join-Path $fKit 'BRAVO_CONFIG_LOADER.ps1'), $fLoader, (New-Object Text.UTF8Encoding($true)))
        [IO.File]::WriteAllText((Join-Path $fKit 'BRAVO.config'), '@{}')
        $fWork = Join-Path $fBox 'work'
        [void][IO.Directory]::CreateDirectory($fWork)
        $fProbe = & $fRun {
            $new = Invoke-BRAVODeployInstalledKitConfigurationProbe -RuntimeRoot $fKit -IgnoresLegacyConfig $true -WorkDirectory $fWork
            $old = Invoke-BRAVODeployInstalledKitConfigurationProbe -RuntimeRoot $fKit -IgnoresLegacyConfig $false -WorkDirectory $fWork
            [pscustomobject]@{ NewBound = [string]$new.LimsRoot; NewTaskPath = [string]$new.TaskPath; NewLock = [string]$new.LockPath
                OldBound = [string]$old.LimsRoot; OldTaskPath = [string]$old.TaskPath; OldLock = [string]$old.LockPath
                Names = (@($new.TaskNames | Sort-Object) -join ','); Floor = [double]$new.Floor }
        }
        Test-BRAVOCondition `
            -Condition ($null -eq $fProbe.PSObject.Properties['Error'] -and
                $fProbe.NewBound -eq 'ConfigRoot,DisallowLegacyPrimaryAutoDetect,RuntimeRoot' -and $fProbe.NewTaskPath -eq '\BRAVO\' -and
                $fProbe.NewLock -eq '' -and $fProbe.OldBound -eq 'ConfigPath,ConfigRoot,RuntimeRoot' -and
                $fProbe.OldTaskPath -eq '\FROM_BRAVO_CONFIG\' -and $fProbe.OldLock -eq (Join-Path $fKit 'BRAVO.config') -and
                $fProbe.Names -eq 'BRAVO_ARCHIV,BRAVO_HEALTH' -and $fProbe.Floor -eq 7) `
            -Name 'Deploy/InstalledKitConfigurationIsReadLikeItsTasks' `
            -Failure "комплект, що не виконує BRAVO.config, читається без -ConfigPath і з -DisallowLegacyPrimaryAutoDetect (залишений файл не дає папки завдань), старіший - з явним BRAVO.config ($(& $fText $fProbe))"

        $fPrivateBase = Join-Path $env:SystemRoot 'Temp'
        $fListProbeDirs = { @(Get-ChildItem -LiteralPath $fPrivateBase -Directory -Filter 'BRAVO_UPDATE_PROBE_*' -Force -ErrorAction SilentlyContinue | ForEach-Object { $_.Name }) }
        $fIsElevated = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
            [Security.Principal.WindowsBuiltInRole]::Administrator)
        $fPrivate = & $fRun {
            $before = & $fListProbeDirs
            $threw = ''
            $config = $null
            try { $config = Get-BRAVODeployInstalledKitConfiguration -RuntimeRoot $fKit -IgnoresLegacyConfig $true } catch { $threw = $_.Exception.Message }
            $failed = ''
            $env:BRAVO_SELFTEST_PROBE_FAIL = '1'
            try { [void](Get-BRAVODeployInstalledKitConfiguration -RuntimeRoot $fKit -IgnoresLegacyConfig $true) } catch { $failed = $_.Exception.Message }
            finally { $env:BRAVO_SELFTEST_PROBE_FAIL = $null }
            $left = @(& $fListProbeDirs | Where-Object { $before -notcontains $_ })
            $file = $(if ($null -ne $config) { [string]@($config.Excluded)[0] } else { '' })
            [pscustomobject]@{ Threw = $threw; Failed = $failed; Left = ($left -join ','); File = $file
                Sddl = $(if ($null -ne $config) { [string]@($config.Excluded)[1] } else { '' })
                FileLeft = $(if ($file) { Test-Path -LiteralPath (Split-Path -Parent $file) } else { $false }) }
        }
        $fPrivateOk = $null -eq $fPrivate.PSObject.Properties['Error'] -and $fPrivate.Left -eq '' -and $fPrivate.Failed -ne ''
        if ($fPrivateOk -and $fIsElevated) {
            $fPrivateOk = $fPrivate.Threw -eq '' -and -not $fPrivate.FileLeft -and
                [string]::Equals((Split-Path -Parent (Split-Path -Parent $fPrivate.File)), $fPrivateBase, [StringComparison]::OrdinalIgnoreCase) -and
                (Split-Path -Leaf (Split-Path -Parent $fPrivate.File)) -like 'BRAVO_UPDATE_PROBE_*' -and
                $fPrivate.Sddl -match '^O:BA.*D:P[A-Z]*\(A;OICI;FA;;;(BA|SY)\)\(A;OICI;FA;;;(BA|SY)\)$'
        } elseif ($fPrivateOk) {
            # Без елевації приватний каталог не створити: читання зупиняється, а не пише деінде.
            $fPrivateOk = $fPrivate.Threw -match '[\u0400-\u04FF]'
        }
        Test-BRAVOCondition `
            -Condition ($fPrivateOk -and @(Get-ChildItem -LiteralPath $fWork -Force).Count -eq 1) `
            -Name 'Deploy/ConfigurationProbeFileLivesInPrivateDirectory' `
            -Failure "службовий файл перевірки створюється в приватному каталозі (BRAVO.Deploy.Staging.ps1) і прибирається разом із ним і після успіху, і після збою читання ($(& $fText $fPrivate))"

        # --- зв'язок в оновлювачі ----------------------------------------------
        $fProbeAt = $fUpdater.IndexOf('$effective = Get-BRAVODeployInstalledKitConfiguration -RuntimeRoot $RuntimeRoot')
        Test-BRAVOCondition `
            -Condition ($fProbeAt -gt 0 -and
                $fUpdater.IndexOf('$installedKitIgnoresLegacyConfig = Test-BRAVODeployInstalledKitIgnoresLegacyConfig -RuntimeRoot $RuntimeRoot') -lt $fProbeAt -and
                $fUpdater.Contains('-IgnoresLegacyConfig $installedKitIgnoresLegacyConfig') -and
                $fProbeAt -lt $fUpdater.IndexOf("Write-Step '2. Preflight") -and
                -not $fUpdater.Contains('$env:TEMP') -and -not $fUpdater.Contains('Import-BravoConfiguration -ConfigRoot') -and
                $fUpdater.Contains('New-BRAVODeployQuiesce -TaskPath $taskPath -OtherTaskPath @($installerTaskFolder)') -and
                $fUpdater.IndexOf('$installerTaskFolder = $installerTaskPath') -gt $fUpdater.IndexOf('if ($configStopCount -gt 0) {') -and
                $fUpdater.Contains('Remove-BRAVODeployNewKitTask -TaskPath $script:Quiesce.TaskPath -OtherTaskPath $script:Quiesce.TaskPaths') -and
                $fUpdater.Contains('Get-BRAVODeployNoBackupWarning -TaskPath $script:Quiesce.TaskPath -OtherTaskPath $script:Quiesce.TaskPaths')) `
            -Name 'Deploy/UpdaterUsesInstalledKitConfigurationAndBothTaskFolders' `
            -Failure 'Update-BRAVOServer.ps1 мусить читати конфігурацію так, як її читає встановлений комплект (до preflight завдань, без файла в %TEMP%), і передавати паузі, прибиранню нових завдань та попередженню про копії папку інсталятора нового комплекту'
    } finally {
        $script:FTasks = $null
        if (Test-Path -LiteralPath $fBox) { Remove-Item -LiteralPath $fBox -Recurse -Force -ErrorAction SilentlyContinue }
    }
}

# =====================================================================
# Приватний staging розкатки (#545, AUD-AG14-001)
# =====================================================================
# Раніше Update-BRAVOServer.ps1 і Install-BRAVOServer.ps1 розпаковували комплект
# у C:\Temp\BRAVO_UPDATE / C:\Temp\BRAVO_INSTALL, створені звичайним New-Item.
# C:\Temp може створити й контролювати будь-який локальний користувач: архів між
# Get-FileHash і Expand-Archive чи staged-файли перед robocopy підмінювались, і
# підмінений код виконувався від SYSTEM. Контракт тепер:
#   * staging — щоразу новий каталог у $env:SystemRoot\Temp, створений ОДРАЗУ з
#     DACL «лише Administrators і SYSTEM», власник Administrators; наявний
#     каталог або інший DACL — відмова до розпакування;
#   * SHA-256 рахується на копії архіву в цьому каталозі, і розпаковується вона ж;
#   * staged-дерево звіряється з RUNTIME_MANIFEST.json комплекту ДО першої зміни
#     runtime: файл, змінений після хешування, зупиняє розкатку.
# Блок — у власній області (& { ... }) за конвенцією #163.
& {
    $stgDeployRoot = Join-Path $root 'deploy'
    $stgUpdaterText = [IO.File]::ReadAllText((Join-Path $stgDeployRoot 'Update-BRAVOServer.ps1'), [Text.Encoding]::UTF8)
    $stgInstallerText = [IO.File]::ReadAllText((Join-Path $stgDeployRoot 'Install-BRAVOServer.ps1'), [Text.Encoding]::UTF8)
    $stgHelperPath = Join-Path $stgDeployRoot 'BRAVO.Deploy.Staging.ps1'

    # --- Статично: канонічний helper, жодного C:\Temp ---
    Test-BRAVOCondition `
        -Condition (
            [IO.File]::Exists($stgHelperPath) -and
            $stgUpdaterText.Contains("Join-Path `$PSScriptRoot 'BRAVO.Deploy.Staging.ps1'") -and
            $stgUpdaterText.Contains("throw ('Поруч зі скриптом немає BRAVO.Deploy.Staging.ps1") -and
            $stgInstallerText.Contains("Join-Path `$PSScriptRoot 'BRAVO.Deploy.Staging.ps1'") -and
            $stgInstallerText.Contains("throw ('Поруч зі скриптом немає BRAVO.Deploy.Staging.ps1") -and
            -not ($stgUpdaterText -match '(?i)''C:\\Temp\\BRAVO_') -and
            -not ($stgInstallerText -match '(?i)''C:\\Temp\\BRAVO_')
        ) `
        -Name 'Deploy/StagingNotInUserCreatableTemp' `
        -Failure 'скрипти розкатки не повинні мати staging у C:\Temp (його створює й контролює звичайний користувач); оновлювач бере приватний staging з deploy\BRAVO.Deploy.Staging.ps1 і зупиняється без нього (#545)'

    # Порядок операторів: приватний каталог -> копія архіву -> SHA-256 копії ->
    # розпакування копії. Будь-який запис у staging раніше за створення каталогу
    # з DACL лишив би вікно з правами батьківського каталогу.
    $stgOrder = {
        param([string]$Text, [string]$RootVar, [string]$BaseFunction, [string]$CreateFunction)
        $problems = @()
        $assign = $Text.IndexOf('$' + $RootVar + ' = Join-Path (' + $BaseFunction + ') ')
        $create = $Text.IndexOf($CreateFunction + ' -Path $' + $RootVar)
        $firstWrites = @(
            $Text.IndexOf('Invoke-WebRequest -Uri ($base + $zipName)'),
            $Text.IndexOf('Copy-Item -LiteralPath $sourceZipPath'),
            $Text.IndexOf('Get-FileHash -LiteralPath $ZipPath'),
            $Text.IndexOf('Expand-Archive -LiteralPath $ZipPath')) | Where-Object { $_ -ge 0 }
        $zipReassign = $Text.IndexOf('$ZipPath = Join-Path $' + $RootVar + ' (Split-Path -Leaf $sourceZipPath)')
        $copy = $Text.IndexOf('Copy-Item -LiteralPath $sourceZipPath -Destination $ZipPath')
        $hash = $Text.IndexOf('Get-FileHash -LiteralPath $ZipPath')
        $expand = $Text.IndexOf('Expand-Archive -LiteralPath $ZipPath -DestinationPath $staged')
        if ($assign -lt 0) { $problems += ('немає $' + $RootVar + ' = Join-Path (' + $BaseFunction + ') ...') }
        if ($create -lt 0 -or $create -lt $assign) { $problems += ($CreateFunction + ' -Path $' + $RootVar + ' не знайдено після присвоєння') }
        if (@($firstWrites).Count -ne 4) { $problems += ('знайдено ' + @($firstWrites).Count + ' з 4 операцій staging') }
        foreach ($write in @($firstWrites)) { if ($write -lt $create) { $problems += ('запис у staging до ' + $CreateFunction + ' (позиція ' + $write + ')') } }
        if (-not ($zipReassign -ge 0 -and $zipReassign -lt $copy -and $copy -lt $hash -and $hash -lt $expand)) {
            $problems += 'порядок «копія архіву в приватний staging -> SHA-256 копії -> розпакування копії» порушено'
        }
        if (-not $Text.Contains('$staged = Join-Path $' + $RootVar + " 'staged'")) { $problems += ('$staged не під $' + $RootVar) }
        if ($Text -match '(?i)New-Item[^\r\n]*-Path\s+\$StagingRoot\b' -or $Text -match '(?i)Join-Path\s+\$StagingRoot\b') {
            $problems += '$StagingRoot оператора досі використовується як каталог'
        }
        if ($Text -match '(?i)Join-Path \(Split-Path -Parent \$ZipPath\) ''release-manifest\.json''') {
            $problems += 'release-manifest.json шукається поруч із копією, а не з вихідним архівом'
        }
        return @($problems)
    }
    $stgUpdaterOrder = @(& $stgOrder $stgUpdaterText 'privateStagingRoot' 'Get-BRAVODeployPrivateDirectoryBase' 'New-BRAVODeployPrivateDirectory')
    Test-BRAVOCondition `
        -Condition ($stgUpdaterOrder.Count -eq 0) `
        -Name 'Deploy/UpdaterStagingPrivateBeforeFirstWrite' `
        -Failure ('Update-BRAVOServer.ps1: приватний staging має створюватись до першого запису, а SHA-256 і розпакування — над тією самою копією архіву (#545): ' + ($stgUpdaterOrder -join '; '))
    $stgInstallerOrder = @(& $stgOrder $stgInstallerText 'installStagingRoot' 'Get-BRAVOInstallPrivateDirectoryBase' 'New-BRAVOInstallPrivateDirectory')
    Test-BRAVOCondition `
        -Condition ($stgInstallerOrder.Count -eq 0) `
        -Name 'Deploy/InstallerStagingPrivateBeforeFirstWrite' `
        -Failure ('Install-BRAVOServer.ps1: приватний staging має створюватись до першого запису, а SHA-256 і розпакування — над тією самою копією архіву (#545): ' + ($stgInstallerOrder -join '; '))

    # --- Staged-дерево звіряється ДО першої зміни runtime ---
    $stgUpdaterCheck = $stgUpdaterText.IndexOf('$stagedIntegrity = Test-BRAVODeployRuntimeMatchesManifest -RuntimeRoot $staged')
    $stgUpdaterThrow = $stgUpdaterText.IndexOf('if (-not $stagedIntegrity.IsMatch) {')
    $stgUpdaterFlag = $stgUpdaterText.IndexOf('$script:DeployStarted = $true')
    $stgUpdaterDeploy = $stgUpdaterText.IndexOf('$rcDeploy = robocopy')
    $stgUpdaterBackup = $stgUpdaterText.IndexOf('$rcBackup = New-BRAVODeployBackupCopy')
    $stgInstallerCheck = $stgInstallerText.IndexOf('Assert-BRAVOInstallBundleIntegrity -BundleRoot $staged -BeforeDeploy')
    $stgInstallerMkdir = $stgInstallerText.IndexOf('[void](New-Item -ItemType Directory -Path $RuntimeRoot -Force)')
    $stgInstallerCopy = $stgInstallerText.IndexOf('& robocopy.exe $staged $RuntimeRoot')
    # Звірка з УСІМА записами перевіреної копії архіву (а не лише з маніфестом:
    # він не охоплює .json/.md/.config, які robocopy теж копіює) і відмова за розбіжності.
    $stgArchiveCall = '$stagedArchiveMatch = Test-BRAVODeployStagedTreeMatchesArchive -ArchivePath $ZipPath -StagedRoot $staged'
    $stgArchiveThrow = 'if (-not $stagedArchiveMatch.IsMatch) {'
    $stgUpdaterArchive = $stgUpdaterText.IndexOf($stgArchiveCall)
    $stgUpdaterArchiveThrow = $stgUpdaterText.IndexOf($stgArchiveThrow)
    $stgInstallerArchive = $stgInstallerText.IndexOf($stgArchiveCall)
    $stgInstallerArchiveThrow = $stgInstallerText.IndexOf($stgArchiveThrow)
    $stgUpdaterExpand = $stgUpdaterText.IndexOf('Expand-Archive -LiteralPath $ZipPath -DestinationPath $staged')
    $stgInstallerExpand = $stgInstallerText.IndexOf('Expand-Archive -LiteralPath $ZipPath -DestinationPath $staged')
    Test-BRAVOCondition `
        -Condition (
            $stgUpdaterCheck -ge 0 -and $stgUpdaterCheck -lt $stgUpdaterThrow -and $stgUpdaterThrow -lt $stgUpdaterFlag -and
            $stgUpdaterFlag -lt $stgUpdaterDeploy -and $stgUpdaterBackup -lt $stgUpdaterCheck -and
            $stgUpdaterArchive -gt $stgUpdaterExpand -and $stgUpdaterArchive -lt $stgUpdaterArchiveThrow -and $stgUpdaterArchiveThrow -lt $stgUpdaterFlag -and
            $stgInstallerCheck -ge 0 -and $stgInstallerCheck -lt $stgInstallerMkdir -and $stgInstallerCheck -lt $stgInstallerCopy -and
            $stgInstallerArchive -gt $stgInstallerExpand -and $stgInstallerArchive -lt $stgInstallerArchiveThrow -and
            $stgInstallerArchiveThrow -lt $stgInstallerMkdir -and $stgInstallerArchiveThrow -lt $stgInstallerCopy
        ) `
        -Name 'Deploy/StagedTreeVerifiedBeforeFirstRuntimeChange' `
        -Failure 'staged-дерево має звірятися з усіма записами перевіреної копії архіву (Test-BRAVODeployStagedTreeMatchesArchive) і з RUNTIME_MANIFEST.json до першої зміни runtime: в оновлювачі — до DeployStarted і robocopy, в інсталяторі — до створення каталогу й robocopy (#545)'

    # Поведінка звірки з архівом: файл поза RUNTIME_MANIFEST.json (.md), змінений
    # після хешування, зайвий і відсутній файл — відмова; чисте розпакування — збіг.
    $stgZipSandbox = Join-Path ([IO.Path]::GetTempPath()) ('bravo_stg545zip_' + [guid]::NewGuid().ToString('N'))
    try {
        $stgArchiveResults = & {
            param([string]$HelperPath, [string]$Sandbox)
            . $HelperPath
            $utf8 = New-Object System.Text.UTF8Encoding($false)
            $source = Join-Path $Sandbox 'source'
            [void][IO.Directory]::CreateDirectory((Join-Path $source 'docs'))
            [IO.File]::WriteAllText((Join-Path $source 'BRAVO_A.ps1'), "'a'", $utf8)
            [IO.File]::WriteAllText((Join-Path $source 'docs\NOTES.md'), 'notes', $utf8)
            [IO.File]::WriteAllText((Join-Path $source 'VERSION.json'), '{}', $utf8)
            $zip = Join-Path $Sandbox 'bundle.zip'
            Add-Type -AssemblyName System.IO.Compression.FileSystem
            [System.IO.Compression.ZipFile]::CreateFromDirectory($source, $zip)
            $staged = Join-Path $Sandbox 'staged'
            Expand-Archive -LiteralPath $zip -DestinationPath $staged
            $out = [ordered]@{}
            $out.Clean = Test-BRAVODeployStagedTreeMatchesArchive -ArchivePath $zip -StagedRoot $staged
            [IO.File]::WriteAllText((Join-Path $staged 'docs\NOTES.md'), 'tampered', $utf8)
            [IO.File]::WriteAllText((Join-Path $staged 'EXTRA.config'), 'x', $utf8)
            [IO.File]::Delete((Join-Path $staged 'VERSION.json'))
            $out.Tampered = Test-BRAVODeployStagedTreeMatchesArchive -ArchivePath $zip -StagedRoot $staged
            return [pscustomobject]$out
        } $stgHelperPath $stgZipSandbox
        $stgTamperedProblems = @($stgArchiveResults.Tampered.Problems)
        Test-BRAVOCondition `
            -Condition (
                $stgArchiveResults.Clean.IsMatch -and -not $stgArchiveResults.Tampered.IsMatch -and
                $stgTamperedProblems -contains 'змінено після перевірки архіву: docs/NOTES.md' -and
                $stgTamperedProblems -contains 'файла немає в архіві: EXTRA.config' -and
                $stgTamperedProblems -contains 'відсутній у staging: VERSION.json'
            ) `
            -Name 'Deploy/StagedTreeMatchesArchiveCoversEveryFile' `
            -Failure ("звірка staged-дерева з архівом має охоплювати кожен файл будь-якого розширення: змінений .md, зайвий і відсутній файл — відмова (#545). clean=[$(@($stgArchiveResults.Clean.Problems) -join '; ')] tampered=[$($stgTamperedProblems -join '; ')]")
    } finally {
        if (Test-Path -LiteralPath $stgZipSandbox) { Remove-Item -LiteralPath $stgZipSandbox -Recurse -Force -ErrorAction SilentlyContinue }
    }

    # Поведінка тієї самої звірки: файл, змінений після хешування, і сторонній скрипт.
    . (Join-Path $stgDeployRoot 'BRAVO.Deploy.Rollback.ps1')
    $stgSandbox = Join-Path ([IO.Path]::GetTempPath()) ('bravo_stg545_' + [guid]::NewGuid().ToString('N'))
    try {
        $stgUtf8 = New-Object System.Text.UTF8Encoding($false)
        [void][IO.Directory]::CreateDirectory((Join-Path $stgSandbox 'modules'))
        [IO.File]::WriteAllText((Join-Path $stgSandbox 'BRAVO_A.ps1'), "'a'", $stgUtf8)
        [IO.File]::WriteAllText((Join-Path $stgSandbox 'modules\B.psm1'), "'b'", $stgUtf8)
        $stgFiles = [ordered]@{}
        foreach ($stgRel in @('BRAVO_A.ps1', 'modules\B.psm1')) {
            $stgFiles[$stgRel] = Get-BRAVODeployFileSha256 -Path (Join-Path $stgSandbox $stgRel)
        }
        $stgManifest = Join-Path $stgSandbox 'RUNTIME_MANIFEST.json'
        [IO.File]::WriteAllText($stgManifest, (([pscustomobject]@{ files = $stgFiles }) | ConvertTo-Json -Depth 4), $stgUtf8)
        $stgClean = Test-BRAVODeployRuntimeMatchesManifest -RuntimeRoot $stgSandbox -ManifestPath $stgManifest
        [IO.File]::WriteAllText((Join-Path $stgSandbox 'modules\B.psm1'), "'tampered'", $stgUtf8)
        $stgTampered = Test-BRAVODeployRuntimeMatchesManifest -RuntimeRoot $stgSandbox -ManifestPath $stgManifest
        [IO.File]::WriteAllText((Join-Path $stgSandbox 'modules\B.psm1'), "'b'", $stgUtf8)
        [IO.File]::WriteAllText((Join-Path $stgSandbox 'BRAVO_EXTRA.ps1'), "'x'", $stgUtf8)
        $stgExtra = Test-BRAVODeployRuntimeMatchesManifest -RuntimeRoot $stgSandbox -ManifestPath $stgManifest
        Test-BRAVOCondition `
            -Condition (
                $stgClean.IsMatch -and
                -not $stgTampered.IsMatch -and @($stgTampered.Problems) -contains 'змінено: modules/B.psm1' -and
                -not $stgExtra.IsMatch -and @($stgExtra.Problems) -contains 'сторонній скрипт: BRAVO_EXTRA.ps1'
            ) `
            -Name 'Deploy/StagedFileChangedAfterHashIsRefused' `
            -Failure ("звірка staged-дерева має відхиляти файл, змінений після хешування, і сторонній скрипт (#545). clean=$($stgClean.IsMatch) tampered=[$(@($stgTampered.Problems) -join '; ')] extra=[$(@($stgExtra.Problems) -join '; ')]")
    } finally {
        if (Test-Path -LiteralPath $stgSandbox) { Remove-Item -LiteralPath $stgSandbox -Recurse -Force -ErrorAction SilentlyContinue }
    }

    # --- Поведінка helper-а приватного каталогу ---
    $stgAclFailures = @()
    $stgIsWindows = ($env:OS -eq 'Windows_NT')
    $stgIsElevated = $false
    if ($stgIsWindows) {
        $stgIsElevated = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
            [Security.Principal.WindowsBuiltInRole]::Administrator)
    }
    $stgAclResults = & {
        param([string]$HelperPath, [bool]$IsWindows)
        . $HelperPath
        $out = [ordered]@{}
        # Основа: без $env:SystemRoot чи з неіснуючим — відмова з українською причиною.
        $savedSystemRoot = $env:SystemRoot
        $baseOutcomes = @()
        try {
            foreach ($caseRoot in @('', (Join-Path ([IO.Path]::GetTempPath()) ('no_systemroot_' + [guid]::NewGuid().ToString('N'))))) {
                $env:SystemRoot = $caseRoot
                try { [void](Get-BRAVODeployPrivateDirectoryBase); $baseOutcomes += "'$caseRoot': без відмови" } catch {
                    if ($_.Exception.Message -notmatch '[\u0400-\u04FF]') { $baseOutcomes += "'$caseRoot': причина не українська" }
                }
            }
        } finally { $env:SystemRoot = $savedSystemRoot }
        $out.BaseOutcomes = @($baseOutcomes)
        # Наявний каталог (підкладений заздалегідь) — відмова, вміст не чіпається.
        $squat = Join-Path ([IO.Path]::GetTempPath()) ('BRAVO_STG545_SQUAT_' + [guid]::NewGuid().ToString('N'))
        [void][IO.Directory]::CreateDirectory($squat)
        [IO.File]::WriteAllText((Join-Path $squat 'planted.ps1'), "'planted'")
        try {
            try { New-BRAVODeployPrivateDirectory -Path $squat; $out.Squat = 'без відмови' } catch {
                $out.Squat = $(if ($_.Exception.Message -match 'уже існує' -and [IO.File]::Exists((Join-Path $squat 'planted.ps1'))) { 'OK' } else { 'інша причина: ' + $_.Exception.Message })
            }
        } finally { Remove-Item -LiteralPath $squat -Recurse -Force -ErrorAction SilentlyContinue }
        if ($IsWindows) {
            $probe = Join-Path ([IO.Path]::GetTempPath()) ('BRAVO_STG545_ACL_' + [guid]::NewGuid().ToString('N'))
            try {
                try {
                    New-BRAVODeployPrivateDirectory -Path $probe
                    $out.Threw = $false; $out.Message = ''; $out.Acl = (Get-Acl -LiteralPath $probe)
                } catch {
                    $out.Threw = $true; $out.Message = $_.Exception.Message; $out.Acl = $null
                }
            } finally {
                if (Test-Path -LiteralPath $probe) { Remove-Item -LiteralPath $probe -Recurse -Force -ErrorAction SilentlyContinue }
            }
        }
        return [pscustomobject]$out
    } $stgHelperPath $stgIsWindows
    foreach ($stgBaseOutcome in @($stgAclResults.BaseOutcomes)) { $stgAclFailures += ('Get-BRAVODeployPrivateDirectoryBase ' + $stgBaseOutcome) }
    if ($stgAclResults.Squat -ne 'OK') { $stgAclFailures += ('наявний каталог: ' + $stgAclResults.Squat) }
    if ($stgIsWindows) {
        if ($stgIsElevated) {
            if ($stgAclResults.Threw -or $null -eq $stgAclResults.Acl) {
                $stgAclFailures += ('елевований Windows: каталог не створено: ' + $stgAclResults.Message)
            } else {
                $stgRules = @($stgAclResults.Acl.GetAccessRules($true, $true, [Security.Principal.SecurityIdentifier]))
                $stgSids = @($stgRules | ForEach-Object { $_.IdentityReference.Value } | Sort-Object -Unique)
                if (-not $stgAclResults.Acl.AreAccessRulesProtected) { $stgAclFailures += 'успадкування DACL не вимкнено' }
                if (@($stgRules | Where-Object { $_.IsInherited }).Count -ne 0) { $stgAclFailures += 'є успадковані правила' }
                if (($stgSids -join ',') -ne 'S-1-5-18,S-1-5-32-544') { $stgAclFailures += ('SID у DACL: ' + ($stgSids -join ',')) }
                $stgOwner = $stgAclResults.Acl.GetOwner([Security.Principal.SecurityIdentifier]).Value
                if ($stgOwner -ne 'S-1-5-32-544') { $stgAclFailures += ('власник: ' + $stgOwner) }
            }
        } elseif (-not $stgAclResults.Threw -or $stgAclResults.Message -notmatch '[\u0400-\u04FF]') {
            # Без елевації DACL «лише Administrators/SYSTEM» з власником
            # Administrators не встановити — fail closed.
            $stgAclFailures += ("неелевований Windows: очікувалась відмова з українською причиною, отримано Threw=$($stgAclResults.Threw) '$($stgAclResults.Message)'")
        }
    }
    Test-BRAVOCondition `
        -Condition ($stgAclFailures.Count -eq 0) `
        -Name 'Deploy/PrivateStagingDirectoryProtectedOrRefused' `
        -Failure ('BRAVO.Deploy.Staging.ps1: приватний staging — новий каталог у $env:SystemRoot\Temp з DACL лише Administrators/SYSTEM (власник Administrators); наявний каталог чи неможливість встановити DACL — відмова до розпакування (#545): ' + ($stgAclFailures -join '; '))
}
} catch { Register-BRAVOSelfTestSectionFault -ErrorRecord $_ } finally { Complete-BRAVOSelfTestSection -Name 'Governance/GenericObjectListBinderGate' } }
if (Enter-BRAVOSelfTestSection -Name 'Governance/SelfTestClosureScope') { try {

# =====================================================================
# P2-selftest-scope: .GetNewClosure() у великій області self-test
# =====================================================================
# BRAVO_SELF_TEST.ps1 піднімає $MaximumVariableCount своєї області до
# 8192 (#163), а динамічний модуль, який створює .GetNewClosure(),
# лишається з глобальним лімітом (типово 4096). Копіювання змінних у
# модуль ковтає переповнення без помилки, тож найпізніші змінні області
# у closure тихо стають $null (PR #374: логер TraceArchive на CI).
# Безпечна ідіома: будувати closure у вузькому дочірньому scope, який
# отримує лише свої залежності:
#   $callback = & { param($Dependency) { ...$Dependency... }.GetNewClosure() } $dependency
& {
    # --- Структурний guard: closure, що захоплює зовнішні змінні, ---
    # --- створюється лише у функції або в дочірньому scope & { }. ---
    # Не залежить від версії PowerShell і від кількості змінних: ловить
    # сам шаблон до того, як він дасть тиху втрату на якомусь хості.
    function Test-BRAVOSelfTestClosureNarrowScope {
        param([Parameter(Mandatory = $true)]$CallAst)
        $parentAst = $CallAst.Parent
        while ($null -ne $parentAst) {
            if ($parentAst -is [Management.Automation.Language.FunctionDefinitionAst]) { return $true }
            if ($parentAst -is [Management.Automation.Language.ScriptBlockExpressionAst]) {
                $ownerAst = $parentAst.Parent
                if ($ownerAst -is [Management.Automation.Language.CommandAst] -and
                    $ownerAst.InvocationOperator -eq [Management.Automation.Language.TokenKind]::Ampersand) {
                    return $true
                }
            }
            $parentAst = $parentAst.Parent
        }
        return $false
    }

    function Get-BRAVOSelfTestClosureCapturedNames {
        param([Parameter(Mandatory = $true)]$CallAst)
        $bodyAst = $null
        if ($CallAst.Expression -is [Management.Automation.Language.ScriptBlockExpressionAst]) {
            $bodyAst = $CallAst.Expression.ScriptBlock
        }
        if ($null -eq $bodyAst) { return @('<не literal scriptblock>') }
        $localNames = @{}
        foreach ($parameterAst in @($bodyAst.FindAll({ param($node) $node -is [Management.Automation.Language.ParameterAst] }, $true))) {
            $localNames[$parameterAst.Name.VariablePath.UserPath] = $true
        }
        foreach ($assignmentAst in @($bodyAst.FindAll({ param($node) $node -is [Management.Automation.Language.AssignmentStatementAst] }, $true))) {
            $leftAst = $assignmentAst.Left
            if ($leftAst -is [Management.Automation.Language.ConvertExpressionAst]) { $leftAst = $leftAst.Child }
            if ($leftAst -is [Management.Automation.Language.VariableExpressionAst]) {
                $localNames[$leftAst.VariablePath.UserPath] = $true
            }
        }
        foreach ($loopAst in @($bodyAst.FindAll({ param($node) $node -is [Management.Automation.Language.ForEachStatementAst] }, $true))) {
            $localNames[$loopAst.Variable.VariablePath.UserPath] = $true
        }
        $automaticNames = @('_', 'PSItem', 'args', 'input', 'this', 'true', 'false', 'null',
            'Error', 'LASTEXITCODE', 'PSBoundParameters', 'MyInvocation', 'PSCmdlet',
            'ErrorActionPreference', 'PSScriptRoot', 'PSCommandPath', 'Matches', 'PSVersionTable')
        $capturedNames = @{}
        foreach ($variableAst in @($bodyAst.FindAll({ param($node) $node -is [Management.Automation.Language.VariableExpressionAst] }, $true))) {
            $variablePath = $variableAst.VariablePath
            if ($variablePath.IsDriveQualified -or $variablePath.IsGlobal -or $variablePath.IsScript) { continue }
            $variableName = $variablePath.UserPath
            if ($localNames.ContainsKey($variableName) -or ($automaticNames -contains $variableName)) { continue }
            $capturedNames[$variableName] = $true
        }
        return @($capturedNames.Keys | Sort-Object)
    }

    $closureScanFiles = New-Object System.Collections.Generic.List[string]
    $closureScanFiles.Add((Join-Path $root 'BRAVO_SELF_TEST.ps1'))
    foreach ($closureFragment in @(Get-ChildItem -LiteralPath (Join-Path $root 'selftest') -Filter '*.ps1' | Sort-Object Name)) {
        $closureScanFiles.Add($closureFragment.FullName)
    }
    $closureOffenders = New-Object System.Collections.Generic.List[string]
    $closureParseFailures = New-Object System.Collections.Generic.List[string]
    $closureSiteCount = 0
    foreach ($closureFile in $closureScanFiles) {
        $closureParsed = Get-BRAVOSelfTestParsedFile -Path $closureFile
        $closureRelative = $closureFile.Substring($root.Length).TrimStart('\', '/')
        if (@($closureParsed.Errors).Count -gt 0) { $closureParseFailures.Add($closureRelative); continue }
        $closureCalls = @($closureParsed.Ast.FindAll({
                    param($node)
                    $node -is [Management.Automation.Language.InvokeMemberExpressionAst] -and
                    $node.Member -is [Management.Automation.Language.StringConstantExpressionAst] -and
                    $node.Member.Value -eq 'GetNewClosure'
                }, $true))
        foreach ($closureCall in $closureCalls) {
            $closureSiteCount++
            if (Test-BRAVOSelfTestClosureNarrowScope -CallAst $closureCall) { continue }
            $closureCaptured = @(Get-BRAVOSelfTestClosureCapturedNames -CallAst $closureCall)
            if ($closureCaptured.Count -eq 0) { continue }
            $closureOffenders.Add(("{0}:{1} [{2}]" -f $closureRelative, $closureCall.Extent.StartLineNumber, ($closureCaptured -join ',')))
        }
    }
    Test-BRAVOCondition `
        -Condition ($closureSiteCount -gt 0 -and $closureParseFailures.Count -eq 0 -and $closureOffenders.Count -eq 0) `
        -Name 'Governance/SelfTestClosuresCreatedInNarrowScope' `
        -Failure ("closure, що захоплює зовнішні змінні, у self-test створюється лише у функції або в дочірньому scope (& { param(`$Dep) { ... }.GetNewClosure() } `$dep): у великій області self-test модуль closure обрізається на глобальному ліміті змінних, і пізні змінні тихо стають `$null. Сайтів знайдено: $closureSiteCount; помилки розбору: [$([string]::Join(', ', $closureParseFailures.ToArray()))]; порушники ($($closureOffenders.Count)): $([string]::Join('; ', $closureOffenders.ToArray()))")

    # --- Поведінкова характеризація (лише Windows PowerShell) ---
    # Відтворює умови self-test у дочірньому scope: локальний ліміт
    # піднято, змінних більше за глобальний ліміт, залежність створена
    # останньою. Поріг не зашитий числом: він береться з глобального
    # $MaximumVariableCount хоста. У PowerShell 7 цього ліміту немає,
    # тож там характеризація не має що відтворювати.
    $closureGlobalLimitVariable = Get-Variable -Name MaximumVariableCount -Scope Global -ErrorAction SilentlyContinue
    if ($PSVersionTable.PSVersion.Major -le 5 -and $null -ne $closureGlobalLimitVariable) {
        $closureProbe = & {
            param([int]$GlobalLimit)
            $MaximumVariableCount = $GlobalLimit * 4
            # Змінні створюються звичайними присвоєннями (dot-source згенерованого
            # блоку в ЦІЙ області), а не Set-Variable -Name у циклі: Set-Variable
            # трактує -Name як шаблон і щоразу скануює всі змінні області —
            # квадратична вартість (~19 с на 8448 змінних проти ~0.3 с). Кількість,
            # імена й значення змінних, область і ефект на closure ті самі.
            $closurePadBuilder = New-Object System.Text.StringBuilder
            for ($padIndex = 0; $padIndex -lt ($GlobalLimit + 256); $padIndex++) {
                [void]$closurePadBuilder.Append('$closurePad').Append($padIndex).Append('=').Append($padIndex).Append(';')
            }
            . ([scriptblock]::Create($closurePadBuilder.ToString()))
            $closureDependency = New-Object System.Collections.Generic.List[string]
            $directCallback = { param($Message) if ($null -ne $closureDependency) { [void]$closureDependency.Add($Message) } }.GetNewClosure()
            $narrowCallback = & { param($closureDependency) { param($Message) if ($null -ne $closureDependency) { [void]$closureDependency.Add($Message) } }.GetNewClosure() } $closureDependency
            try { & $directCallback 'direct' } catch { $null = $_ }
            & $narrowCallback 'narrow'
            [pscustomobject]@{
                Direct = $closureDependency.Contains('direct')
                Narrow = $closureDependency.Contains('narrow')
            }
        } ([int]$closureGlobalLimitVariable.Value)
        Test-BRAVOCondition `
            -Condition ($closureProbe.Narrow -eq $true) `
            -Name 'Governance/SelfTestClosureNarrowScopeSurvivesLargeCreatorScope' `
            -Failure "closure, побудований у дочірньому scope, мусить бачити залежність навіть тоді, коли область-творець має більше змінних, ніж глобальний ліміт: Narrow=$($closureProbe.Narrow)"
        # Чутливість: без цієї перевірки попередня могла б проходити на
        # хості, де небезпеку взагалі не відтворено (тавтологія). Якщо
        # майбутнє оновлення PowerShell прибере обрізання, тут буде
        # чесний [FAIL] з поясненням, а не тихий PASS.
        Test-BRAVOCondition `
            -Condition ($closureProbe.Direct -eq $false) `
            -Name 'Governance/SelfTestClosureHazardReproducedOnHost' `
            -Failure "характеризація очікує, що closure, побудований прямо у великій області, губить пізню залежність (обрізання на глобальному ліміті змінних). Direct=$($closureProbe.Direct): небезпеку на цьому хості не відтворено; перегляньте P2-selftest-scope і цю пробу"
    }
}

} catch { Register-BRAVOSelfTestSectionFault -ErrorRecord $_ } finally { Complete-BRAVOSelfTestSection -Name 'Governance/SelfTestClosureScope' } }
if (Enter-BRAVOSelfTestSection -Name 'Governance/NoAgentFilesInTree') { try {

# =====================================================================
# У продуктовому дереві немає файлів AI-агентів
# =====================================================================
# Файли агентів (.claude/, .codex/, AGENTS.md, CLAUDE.md, .mcp.json) вилучено
# з репозиторію; цей guard не дає їм повернутись. Політика - єдина
# канонічна реалізація ci\BRAVOAgentFilePolicy.ps1 (її ж застосовує гейт
# AGENT_FILES_IN_ARTIFACT у ci\New-BRAVOReleaseArtifact.ps1).
#
# Джерело істини:
#   * корінь є верхом git work tree (git доступний) -> git-індекс
#     (git ls-files): на машині розробника ігнорований/неперевіряний локальний
#     .claude\ легітимний, неприпустимо лише щоб файл знову став tracked.
#     Збій git у цьому режимі - FAIL (fail closed), а не пропуск;
#   * інакше (встановлений комплект / staging без git, git відсутній, корінь
#     не верх репозиторію) -> файлова система під коренем (разом із
#     порожніми й прихованими каталогами).
# Верх work tree визначається порожнім `git rev-parse --show-prefix`, а не
# порівнянням рядків шляху: тимчасові каталоги Windows мають короткі (8.3)
# імена, і рядкове порівняння з довгим шляхом від git давало б хибний режим.
. (Join-Path $root 'ci\BRAVOAgentFilePolicy.ps1')

# --- Чиста політика: заборонені форми ---
$agentPolicyForbidden = @(
    '.claude', '.claude/settings.json', '.claude\settings.json', 'sub/.CLAUDE/x', 'a\b\.codex', '.codex/config.toml',
    'CLAUDE.md', 'claude.md', 'sub/AGENTS.md', 'docs\Agents.MD', '.mcp.json', 'x/y/.MCP.JSON'
)
$agentPolicyLookalikes = @(
    'docs/agents/issue-tracker.md', 'CLAUDE.md.example', 'my.claude/x', 'x.codex', 'x.codex/y.txt', 'docs/AGENTS-notes.md',
    'docs\CLAUDE-notes.md', 'claude.md.txt', 'mcp.json', '.mcp.json.bak', 'docs/claude/x.md', 'README.md', ''
)
$agentPolicyForbiddenHit = @(Get-BRAVOAgentFilePolicyViolation -RelativePath $agentPolicyForbidden)
$agentPolicyLookalikeHit = @(Get-BRAVOAgentFilePolicyViolation -RelativePath $agentPolicyLookalikes)
Test-BRAVOCondition `
    -Condition ($agentPolicyForbiddenHit.Count -eq $agentPolicyForbidden.Count) `
    -Name 'Governance/NoAgentFilesInTree.PolicyFlagsEveryForbiddenForm' `
    -Failure ("політика мусить позначати КОЖНУ заборонену форму (обидва роздільники, будь-який регістр, будь-яка глибина); позначено " +
        "$($agentPolicyForbiddenHit.Count) з $($agentPolicyForbidden.Count): [" + [string]::Join(', ', $agentPolicyForbiddenHit) + "]")
Test-BRAVOCondition `
    -Condition ($agentPolicyLookalikeHit.Count -eq 0) `
    -Name 'Governance/NoAgentFilesInTree.PolicyIgnoresLookalikes' `
    -Failure ("схожі імена (CLAUDE.md.example, my.claude/x, x.codex, docs/agents/..., docs/AGENTS-notes.md) НЕ є порушенням; хибно позначено: [" +
        [string]::Join(', ', $agentPolicyLookalikeHit) + "]")

# --- Режим файлової системи: фікстура у TEMP ---
$agentFixtureDirty = ''
$agentFixtureClean = ''
$agentFixtureDirtyScan = $null
$agentFixtureCleanScan = $null
try {
    $agentFixtureDirty = Join-Path ([IO.Path]::GetTempPath()) ("BRAVO_AGENTFILES_DIRTY_{0}" -f [guid]::NewGuid().ToString('N'))
    $agentFixtureClean = Join-Path ([IO.Path]::GetTempPath()) ("BRAVO_AGENTFILES_CLEAN_{0}" -f [guid]::NewGuid().ToString('N'))
    $agentUtf8NoBom = New-Object Text.UTF8Encoding($false)
    [void][IO.Directory]::CreateDirectory((Join-Path $agentFixtureDirty '.claude'))
    [IO.File]::WriteAllText((Join-Path $agentFixtureDirty '.claude\settings.json'), "{}`r`n", $agentUtf8NoBom)
    [IO.File]::WriteAllText((Join-Path $agentFixtureDirty 'CLAUDE.md'), "x`r`n", $agentUtf8NoBom)
    [void][IO.Directory]::CreateDirectory((Join-Path $agentFixtureDirty 'sub\.codex'))
    [IO.File]::WriteAllText((Join-Path $agentFixtureDirty 'ok.txt'), "x`r`n", $agentUtf8NoBom)

    [void][IO.Directory]::CreateDirectory((Join-Path $agentFixtureClean 'docs\agents'))
    [IO.File]::WriteAllText((Join-Path $agentFixtureClean 'docs\agents\issue-tracker.md'), "x`r`n", $agentUtf8NoBom)
    [IO.File]::WriteAllText((Join-Path $agentFixtureClean 'CLAUDE.md.example'), "x`r`n", $agentUtf8NoBom)
    [void][IO.Directory]::CreateDirectory((Join-Path $agentFixtureClean 'my.claude'))
    [IO.File]::WriteAllText((Join-Path $agentFixtureClean 'my.claude\x'), "x`r`n", $agentUtf8NoBom)

    $agentFixtureDirtyScan = Get-BRAVOAgentFileScan -TreeRoot $agentFixtureDirty
    $agentFixtureCleanScan = Get-BRAVOAgentFileScan -TreeRoot $agentFixtureClean
} finally {
    if (-not [string]::IsNullOrEmpty($agentFixtureDirty)) { Remove-Item -LiteralPath $agentFixtureDirty -Recurse -Force -ErrorAction SilentlyContinue }
    if (-not [string]::IsNullOrEmpty($agentFixtureClean)) { Remove-Item -LiteralPath $agentFixtureClean -Recurse -Force -ErrorAction SilentlyContinue }
}
$agentFixtureDirtyHit = if ($null -ne $agentFixtureDirtyScan) { @($agentFixtureDirtyScan.Violations) } else { @() }
Test-BRAVOCondition `
    -Condition (
        $null -ne $agentFixtureDirtyScan -and $agentFixtureDirtyScan.Mode -eq 'filesystem' -and $agentFixtureDirtyScan.Error -eq '' -and
        $agentFixtureDirtyHit.Count -eq 4 -and
        ($agentFixtureDirtyHit -contains '.claude') -and ($agentFixtureDirtyHit -contains '.claude\settings.json') -and
        ($agentFixtureDirtyHit -contains 'CLAUDE.md') -and ($agentFixtureDirtyHit -contains 'sub\.codex')
    ) `
    -Name 'Governance/NoAgentFilesInTree.FilesystemFixtureFlagged' `
    -Failure ("фікстура без git (.claude\settings.json, CLAUDE.md, порожній sub\.codex) мусить давати рівно 4 порушення в режимі filesystem; отримано: [" +
        [string]::Join(', ', $agentFixtureDirtyHit) + "] режим=$(if ($null -ne $agentFixtureDirtyScan) { $agentFixtureDirtyScan.Mode } else { '<немає>' }) помилка=$(if ($null -ne $agentFixtureDirtyScan) { $agentFixtureDirtyScan.Error } else { '' })")
Test-BRAVOCondition `
    -Condition ($null -ne $agentFixtureCleanScan -and $agentFixtureCleanScan.Mode -eq 'filesystem' -and $agentFixtureCleanScan.Error -eq '' -and @($agentFixtureCleanScan.Violations).Count -eq 0) `
    -Name 'Governance/NoAgentFilesInTree.FilesystemCleanFixtureNotFlagged' `
    -Failure ("чиста фікстура (лише схожі імена) не повинна давати порушень; отримано: [" +
        $(if ($null -ne $agentFixtureCleanScan) { [string]::Join(', ', @($agentFixtureCleanScan.Violations)) } else { '<немає>' }) + "]")

# --- Режим git-індексу: тимчасовий репозиторій ---
# Production-сервери запускають self-test без git: тоді перевірка позначається
# НЕДОСТУПНО через -EnvironmentLimitation (існуюча конвенція, див.
# ReleaseArtifact/RejectsStaleProvenanceContent), а не мовчки проходить.
# Спершу доводимо наявність git: без нього жоден git-залежний фікстурний крок
# (включно з builder-фікстурами нижче) не виконується - виклик відсутньої
# команди дав би CommandNotFoundException і обірвав би секцію ДО перевірки
# реального дерева.
$agentGitAvailable = (@(Get-Command -Name 'git' -CommandType Application -ErrorAction SilentlyContinue).Count -gt 0)
$agentNoGitLimitation = ''
if (-not $agentGitAvailable) { $agentNoGitLimitation = 'git відсутній на цьому хості (встановлений комплект без git); git-залежні фікстури не виконувались' }

# Проба відсутнього git (незалежно від наявності справжнього): корінь із каталогом
# .git та неіснуючою командою git мусить перевірятись у режимі filesystem без
# винятку - так поводиться встановлений комплект без git.
$agentNoGitProbeRoot = ''
$agentNoGitDirtyScan = $null
$agentNoGitCleanScan = $null
try {
    $agentNoGitProbeRoot = Join-Path ([IO.Path]::GetTempPath()) ("BRAVO_AGENTFILES_NOGIT_{0}" -f [guid]::NewGuid().ToString('N'))
    $agentNoGitBogus = 'no-such-git-' + [guid]::NewGuid().ToString('N')
    [void][IO.Directory]::CreateDirectory((Join-Path $agentNoGitProbeRoot 'clean\.git'))
    [void][IO.Directory]::CreateDirectory((Join-Path $agentNoGitProbeRoot 'dirty\.git'))
    [void][IO.Directory]::CreateDirectory((Join-Path $agentNoGitProbeRoot 'dirty\.claude'))
    $agentNoGitCleanScan = Get-BRAVOAgentFileScan -TreeRoot (Join-Path $agentNoGitProbeRoot 'clean') -GitCommandName $agentNoGitBogus
    $agentNoGitDirtyScan = Get-BRAVOAgentFileScan -TreeRoot (Join-Path $agentNoGitProbeRoot 'dirty') -GitCommandName $agentNoGitBogus
} finally {
    if (-not [string]::IsNullOrEmpty($agentNoGitProbeRoot)) { Remove-Item -LiteralPath $agentNoGitProbeRoot -Recurse -Force -ErrorAction SilentlyContinue }
}
Test-BRAVOCondition `
    -Condition (
        $null -ne $agentNoGitCleanScan -and $agentNoGitCleanScan.Mode -eq 'filesystem' -and $agentNoGitCleanScan.Error -eq '' -and @($agentNoGitCleanScan.Violations).Count -eq 0 -and
        $null -ne $agentNoGitDirtyScan -and $agentNoGitDirtyScan.Mode -eq 'filesystem' -and $agentNoGitDirtyScan.Error -eq '' -and @($agentNoGitDirtyScan.Violations).Count -eq 1
    ) `
    -Name 'Governance/NoAgentFilesInTree.GitAbsentFallsBackToFilesystemWithoutException' `
    -Failure "без git (імітація неіснуючою командою) перевірка мусить іти у режимі filesystem без винятку; очікується: clean=0 (.git не порушення), dirty=1 (.claude). Отримано clean=$(if ($null -ne $agentNoGitCleanScan) { @($agentNoGitCleanScan.Violations).Count } else { '<немає>' }) dirty=$(if ($null -ne $agentNoGitDirtyScan) { @($agentNoGitDirtyScan.Violations).Count } else { '<немає>' })"

$agentGitFixture = ''
$agentGitLimitation = $agentNoGitLimitation
$agentGitReady = $false
$agentGitUntrackedScan = $null
$agentGitTrackedScan = $null
$agentGitSubdirScan = $null
if ($agentGitAvailable) {
try {
    $agentGitFixture = Join-Path ([IO.Path]::GetTempPath()) ("BRAVO_AGENTFILES_GIT_{0}" -f [guid]::NewGuid().ToString('N'))
    [void][IO.Directory]::CreateDirectory($agentGitFixture)
    $agentUtf8NoBomGit = New-Object Text.UTF8Encoding($false)
    $previousErrorActionAgentGit = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $null = & git -C $agentGitFixture -c init.defaultBranch=master init --quiet 2>&1
        $agentGitReady = ($LASTEXITCODE -eq 0)
        if ($agentGitReady) {
            [IO.File]::WriteAllText((Join-Path $agentGitFixture '.gitignore'), ".claude/`r`n", $agentUtf8NoBomGit)
            [IO.File]::WriteAllText((Join-Path $agentGitFixture 'ok.txt'), "x`r`n", $agentUtf8NoBomGit)
            [void][IO.Directory]::CreateDirectory((Join-Path $agentGitFixture '.claude'))
            [IO.File]::WriteAllText((Join-Path $agentGitFixture '.claude\settings.json'), "{}`r`n", $agentUtf8NoBomGit)
            [void][IO.Directory]::CreateDirectory((Join-Path $agentGitFixture 'sub'))
            [IO.File]::WriteAllText((Join-Path $agentGitFixture 'sub\a.txt'), "x`r`n", $agentUtf8NoBomGit)
            $null = & git -C $agentGitFixture add -A 2>&1
            $agentGitReady = ($LASTEXITCODE -eq 0)
        }
        if ($agentGitReady) {
            # Ігнорований untracked .claude\ є, але в індексі його немає.
            $agentGitUntrackedScan = Get-BRAVOAgentFileScan -TreeRoot $agentGitFixture
            # Підкаталог репозиторію не є верхом work tree -> режим файлової системи.
            $agentGitSubdirScan = Get-BRAVOAgentFileScan -TreeRoot (Join-Path $agentGitFixture 'sub')
            [IO.File]::WriteAllText((Join-Path $agentGitFixture 'CLAUDE.md'), "x`r`n", $agentUtf8NoBomGit)
            $null = & git -C $agentGitFixture add -f CLAUDE.md 2>&1
            $agentGitReady = ($LASTEXITCODE -eq 0)
        }
        if ($agentGitReady) {
            $agentGitTrackedScan = Get-BRAVOAgentFileScan -TreeRoot $agentGitFixture
        } else {
            $agentGitLimitation = 'git недоступний або не може створити тимчасовий репозиторій'
        }
    } finally {
        $ErrorActionPreference = $previousErrorActionAgentGit
    }
} finally {
    if (-not [string]::IsNullOrEmpty($agentGitFixture)) { Remove-Item -LiteralPath $agentGitFixture -Recurse -Force -ErrorAction SilentlyContinue }
}
}
$agentGitUntrackedOk = ($null -ne $agentGitUntrackedScan -and $agentGitUntrackedScan.Mode -eq 'git-index' -and $agentGitUntrackedScan.Error -eq '' -and @($agentGitUntrackedScan.Violations).Count -eq 0)
$agentGitTrackedOk = ($null -ne $agentGitTrackedScan -and $agentGitTrackedScan.Mode -eq 'git-index' -and $agentGitTrackedScan.Error -eq '' -and
    @($agentGitTrackedScan.Violations).Count -eq 1 -and @($agentGitTrackedScan.Violations)[0] -eq 'CLAUDE.md')
$agentGitSubdirOk = ($null -ne $agentGitSubdirScan -and $agentGitSubdirScan.Mode -eq 'filesystem' -and $agentGitSubdirScan.Error -eq '')
Test-BRAVOCondition `
    -Condition ($agentGitUntrackedOk -and $agentGitTrackedOk) `
    -Name 'Governance/NoAgentFilesInTree.GitIndexFlagsTrackedIgnoresIgnoredUntracked' `
    -EnvironmentLimitation $agentGitLimitation `
    -Failure ("у git-режимі tracked CLAUDE.md мусить бути порушенням, а ігнорований untracked .claude\ - ні. untracked-ok=$agentGitUntrackedOk (режим=$(if ($null -ne $agentGitUntrackedScan) { $agentGitUntrackedScan.Mode } else { '<немає>' }), помилка=$(if ($null -ne $agentGitUntrackedScan) { $agentGitUntrackedScan.Error } else { '' })), " +
        "tracked-ok=$agentGitTrackedOk (порушень=$(if ($null -ne $agentGitTrackedScan) { [string]::Join(', ', @($agentGitTrackedScan.Violations)) } else { '<немає>' }))")
Test-BRAVOCondition `
    -Condition $agentGitSubdirOk `
    -Name 'Governance/NoAgentFilesInTree.SubdirectoryOfRepoUsesFilesystemMode' `
    -EnvironmentLimitation $agentGitLimitation `
    -Failure "корінь, що не є верхом git work tree (підкаталог репозиторію), мусить перевірятись у режимі filesystem; режим=$(if ($null -ne $agentGitSubdirScan) { $agentGitSubdirScan.Mode } else { '<немає>' })"

# --- Гейт AGENT_FILES_IN_ARTIFACT у ci\New-BRAVOReleaseArtifact.ps1 ---
# Фікстура-репозиторій: база з (або без) CLAUDE.md + чистий коміт-штамп
# (змінені лише VERSION.json і RUNTIME_MANIFEST.json), щоб провенанс пройшов
# і збірка дійшла до розпакованого staging. Маркер ASCII (кодова сторінка
# stderr дочірнього процесу), як у ReleaseArtifact/RejectsStaleProvenanceContent.
$agentBuilderLimitation = $agentNoGitLimitation
$agentBuilderDirtyOutput = ''
$agentBuilderCleanOutput = ''
$agentBuilderRoots = @('', '')
if ($agentGitAvailable) {
try {
    $agentBuilderRoots = @(
        (Join-Path ([IO.Path]::GetTempPath()) ("BRAVO_AGENTFILES_ART_D_{0}" -f [guid]::NewGuid().ToString('N'))),
        (Join-Path ([IO.Path]::GetTempPath()) ("BRAVO_AGENTFILES_ART_C_{0}" -f [guid]::NewGuid().ToString('N')))
    )
    $agentBuilderUtf8 = New-Object Text.UTF8Encoding($false)
    $previousErrorActionAgentBuilder = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        for ($agentBuilderIndex = 0; $agentBuilderIndex -lt 2; $agentBuilderIndex++) {
            $agentBuilderRoot = $agentBuilderRoots[$agentBuilderIndex]
            [void][IO.Directory]::CreateDirectory($agentBuilderRoot)
            $null = & git -C $agentBuilderRoot -c init.defaultBranch=master init --quiet 2>&1
            if ($LASTEXITCODE -ne 0) { $agentBuilderLimitation = 'git недоступний або не може створити коміт у тимчасовому репозиторії'; break }
            [IO.File]::WriteAllText((Join-Path $agentBuilderRoot 'code.txt'), "v1`r`n", $agentBuilderUtf8)
            [IO.File]::WriteAllText((Join-Path $agentBuilderRoot 'RUNTIME_MANIFEST.json'), "{}`r`n", $agentBuilderUtf8)
            if ($agentBuilderIndex -eq 0) { [IO.File]::WriteAllText((Join-Path $agentBuilderRoot 'CLAUDE.md'), "x`r`n", $agentBuilderUtf8) }
            $zeroCommit = '0000000000000000000000000000000000000000'
            [IO.File]::WriteAllText((Join-Path $agentBuilderRoot 'VERSION.json'),
                ('{{"product":"BRAVO-Toolkit","packageVersion":"4.5.0","releaseChannel":"stable","releaseDate":"2026-08-05","buildId":"{0}","sourceCommit":"{1}"}}' -f $zeroCommit.Substring(0, 7), $zeroCommit), $agentBuilderUtf8)
            $null = & git -C $agentBuilderRoot add -A 2>&1
            $null = & git -C $agentBuilderRoot -c user.email='selftest@bravo.local' -c user.name='BRAVO self-test' commit -m 'code' --quiet 2>&1
            $agentBuilderBase = (& git -C $agentBuilderRoot rev-parse HEAD 2>&1 | Out-String).Trim()
            if ($LASTEXITCODE -ne 0 -or $agentBuilderBase -notmatch '^[0-9a-f]{40}$') { $agentBuilderLimitation = 'git недоступний або не може створити коміт у тимчасовому репозиторії'; break }
            [IO.File]::WriteAllText((Join-Path $agentBuilderRoot 'VERSION.json'),
                ('{{"product":"BRAVO-Toolkit","packageVersion":"4.5.0","releaseChannel":"stable","releaseDate":"2026-08-05","buildId":"{0}","sourceCommit":"{1}"}}' -f $agentBuilderBase.Substring(0, 7), $agentBuilderBase), $agentBuilderUtf8)
            [IO.File]::WriteAllText((Join-Path $agentBuilderRoot 'RUNTIME_MANIFEST.json'), "{ }`r`n", $agentBuilderUtf8)
            $null = & git -C $agentBuilderRoot add -A 2>&1
            $null = & git -C $agentBuilderRoot -c user.email='selftest@bravo.local' -c user.name='BRAVO self-test' commit -m 'stamp' --quiet 2>&1
            $agentBuilderOutput = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'ci\New-BRAVOReleaseArtifact.ps1') -RepositoryRoot $agentBuilderRoot -Ref 'HEAD' -OutputDir (Join-Path $agentBuilderRoot 'out') 2>&1 | Out-String
            if ($agentBuilderIndex -eq 0) { $agentBuilderDirtyOutput = $agentBuilderOutput } else { $agentBuilderCleanOutput = $agentBuilderOutput }
        }
    } finally {
        $ErrorActionPreference = $previousErrorActionAgentBuilder
    }
} finally {
    foreach ($agentBuilderCleanup in $agentBuilderRoots) {
        if (-not [string]::IsNullOrEmpty($agentBuilderCleanup)) { Remove-Item -LiteralPath $agentBuilderCleanup -Recurse -Force -ErrorAction SilentlyContinue }
    }
}
}
Test-BRAVOCondition `
    -Condition ($agentBuilderDirtyOutput.Contains('AGENT_FILES_IN_ARTIFACT:') -and $agentBuilderDirtyOutput.Contains('CLAUDE.md')) `
    -Name 'Governance/NoAgentFilesInTree.ReleaseArtifactRejectsCommittedAgentFile' `
    -EnvironmentLimitation $agentBuilderLimitation `
    -Failure "ci\New-BRAVOReleaseArtifact.ps1 мусить відмовляти (маркер AGENT_FILES_IN_ARTIFACT з іменем файлу), коли ref містить закомічений CLAUDE.md; вивід: $agentBuilderDirtyOutput"
Test-BRAVOCondition `
    -Condition (-not $agentBuilderCleanOutput.Contains('AGENT_FILES_IN_ARTIFACT:') -and $agentBuilderCleanOutput.Contains('AGENT_FILES_IN_ARTIFACT (')) `
    -Name 'Governance/NoAgentFilesInTree.ReleaseArtifactAcceptsTreeWithoutAgentFiles' `
    -EnvironmentLimitation $agentBuilderLimitation `
    -Failure "ci\New-BRAVOReleaseArtifact.ps1 НЕ має спрацьовувати AGENT_FILES_IN_ARTIFACT на дереві без файлів агентів, а гейт мусить явно підтвердити проходження (рядок 'Гейт AGENT_FILES_IN_ARTIFACT (...)', ASCII-маркер 'AGENT_FILES_IN_ARTIFACT ('); вивід: $agentBuilderCleanOutput"

# --- Ранній CI-крок ci\Test-BRAVOAgentFilePolicy.ps1 (AUD-12) ---
# Той самий скан, що й нижче для реального дерева, але окремим процесом, як у
# static-checks: порушення -> exit 1 з маркером AGENT_FILES_IN_TREE:, чисте
# дерево -> exit 0 з підтвердженням 'AGENT_FILES_IN_TREE ('. Фікстури без git
# (режим filesystem) з маркером кореня BRAVO_SELF_TEST.ps1.
$agentGateRoots = @('', '')
$agentGateOutputs = @('', '')
$agentGateExits = @(-1, -1)
try {
    for ($agentGateIndex = 0; $agentGateIndex -lt 2; $agentGateIndex++) {
        $agentGateRoots[$agentGateIndex] = Join-Path ([IO.Path]::GetTempPath()) ("BRAVO_AGENTGATE_{0}" -f [guid]::NewGuid().ToString('N'))
        [void][IO.Directory]::CreateDirectory((Join-Path $agentGateRoots[$agentGateIndex] 'docs\agents'))
        [IO.File]::WriteAllText((Join-Path $agentGateRoots[$agentGateIndex] 'BRAVO_SELF_TEST.ps1'), "# marker`r`n", (New-Object Text.UTF8Encoding($false)))
        [IO.File]::WriteAllText((Join-Path $agentGateRoots[$agentGateIndex] 'docs\agents\issue-tracker.md'), "x`r`n", (New-Object Text.UTF8Encoding($false)))
        if ($agentGateIndex -eq 0) { [IO.File]::WriteAllText((Join-Path $agentGateRoots[$agentGateIndex] 'docs\AGENTS.md'), "x`r`n", (New-Object Text.UTF8Encoding($false))) }
        $agentGateOutputs[$agentGateIndex] = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'ci\Test-BRAVOAgentFilePolicy.ps1') -Root $agentGateRoots[$agentGateIndex] 2>&1 | Out-String
        $agentGateExits[$agentGateIndex] = $LASTEXITCODE
    }
} finally {
    foreach ($agentGateCleanup in $agentGateRoots) {
        if (-not [string]::IsNullOrEmpty($agentGateCleanup)) { Remove-Item -LiteralPath $agentGateCleanup -Recurse -Force -ErrorAction SilentlyContinue }
    }
}
Test-BRAVOCondition `
    -Condition ($agentGateExits[0] -eq 1 -and $agentGateOutputs[0].Contains('AGENT_FILES_IN_TREE: docs\AGENTS.md') -and -not $agentGateOutputs[0].Contains('issue-tracker')) `
    -Name 'Governance/NoAgentFilesInTree.EarlyCiStepRejectsAgentFile' `
    -Failure "ci\Test-BRAVOAgentFilePolicy.ps1 мусить завершуватись кодом 1 з маркером 'AGENT_FILES_IN_TREE: docs\AGENTS.md' (і не позначати docs\agents\...); код $($agentGateExits[0]), вивід: $($agentGateOutputs[0])"
Test-BRAVOCondition `
    -Condition ($agentGateExits[1] -eq 0 -and $agentGateOutputs[1].Contains('AGENT_FILES_IN_TREE (0)')) `
    -Name 'Governance/NoAgentFilesInTree.EarlyCiStepAcceptsCleanTree' `
    -Failure "ci\Test-BRAVOAgentFilePolicy.ps1 на дереві без файлів агентів мусить завершуватись кодом 0 з підтвердженням 'AGENT_FILES_IN_TREE (0)'; код $($agentGateExits[1]), вивід: $($agentGateOutputs[1])"

# --- Реальне дерево ---
$agentRealScan = Get-BRAVOAgentFileScan -TreeRoot $root
$agentRealHit = @($agentRealScan.Violations)
Test-BRAVOCondition `
    -Condition ($agentRealScan.Error -eq '' -and $agentRealHit.Count -eq 0) `
    -Name 'Governance/NoAgentFilesInTree.RealTreeHasNoAgentFiles' `
    -Failure ("продуктове дерево (режим: $($agentRealScan.Mode)) не повинно містити файлів AI-агентів (.claude/, .codex/, AGENTS.md, CLAUDE.md, .mcp.json); " +
        "порушення ($($agentRealHit.Count)): [" + [string]::Join(', ', @($agentRealHit | Select-Object -First 10)) + "] помилка перевірки: '$($agentRealScan.Error)'")

} catch { Register-BRAVOSelfTestSectionFault -ErrorRecord $_ } finally { Complete-BRAVOSelfTestSection -Name 'Governance/NoAgentFilesInTree' } }
if (Enter-BRAVOSelfTestSection -Name 'Governance/CommitAttribution') { try {

# =====================================================================
# AI-атрибуція в повідомленнях комітів (AUD-08)
# =====================================================================
# Гейт ci\Test-BRAVOCommitAttribution.ps1 (крок 'Commit attribution policy' у
# static-checks) перевіряє коміти PR/push. Правила й визначення діапазону
# екстрагуються з канонічного скрипта - жодної другої копії правил.
$attributionScriptText = [IO.File]::ReadAllText((Join-Path $root 'ci\Test-BRAVOCommitAttribution.ps1'), [Text.Encoding]::UTF8)
$attributionModule = New-BRAVOSelfTestRuntimeModule `
    -SourceText $attributionScriptText `
    -FunctionNames @('Get-BRAVOCommitAttributionViolation', 'Get-BRAVOCommitAttributionRange', 'Format-BRAVOGitErrorText')

# --- Правила: заборонені форми й те, що забороненим НЕ є ---
$attributionScenarios = @(
    @{ Label = 'CleanMessage'; Message = "fix: звичайний коміт`n`nОпис зміни."; Author = 'dev@example.invalid'; Expect = @() }
    @{ Label = 'CoAuthoredByAiWithNoreply'; Message = "fix: x`n`nCo-Authored-By: Claude <noreply@anthropic.com>"; Author = 'dev@example.invalid'; Expect = @('CO_AUTHORED_BY_AI', 'AI_NOREPLY_ADDRESS') }
    @{ Label = 'CoAuthoredByAiLowerCase'; Message = "fix: x`n`nco-authored-by: codex <bot@example.invalid>"; Author = 'dev@example.invalid'; Expect = @('CO_AUTHORED_BY_AI') }
    @{ Label = 'CoAuthoredByHumanAllowed'; Message = "fix: x`n`nCo-Authored-By: Jane Doe <jane@example.invalid>"; Author = 'dev@example.invalid'; Expect = @() }
    @{ Label = 'CoAuthoredByHumanNamedLikeToolAllowed'; Message = "fix: x`n`nCo-Authored-By: Claude Martin <claude.martin@example.org>"; Author = 'dev@example.invalid'; Expect = @() }
    @{ Label = 'CoAuthoredByHumanAtAiCompanyAllowed'; Message = "fix: x`n`nCo-Authored-By: Jane Doe <jane@openai.com>"; Author = 'dev@example.invalid'; Expect = @() }
    @{ Label = 'CoAuthoredByAiWithCrLf'; Message = "fix: x`r`n`r`nCo-Authored-By: Claude <bot@example.invalid>`r`n"; Author = 'dev@example.invalid'; Expect = @('CO_AUTHORED_BY_AI') }
    @{ Label = 'CoAuthoredByAiModelName';Message = "fix: x`n`nCo-Authored-By: Claude Opus 4.5 <bot@example.invalid>"; Author = 'dev@example.invalid'; Expect = @('CO_AUTHORED_BY_AI') }
    @{ Label = 'CoAuthoredByAiGitHubBotAddress'; Message = "fix: x`n`nCo-Authored-By: Helper <175728472+Copilot@users.noreply.github.com>"; Author = 'dev@example.invalid'; Expect = @('CO_AUTHORED_BY_AI', 'AI_NOREPLY_ADDRESS') }
    @{ Label = 'SessionTrailerAndLink'; Message = "fix: x`n`nClaude-Session: https://claude.ai/code/session_0000"; Author = 'dev@example.invalid'; Expect = @('SESSION_TRAILER', 'AI_SESSION_LINK') }
    @{ Label = 'AiAssistedTrailer'; Message = "fix: x`n`nAI-assisted: yes"; Author = 'dev@example.invalid'; Expect = @('AI_ASSISTED_TRAILER') }
    @{ Label = 'GeneratedFooter'; Message = "fix: x`n`nGenerated with [Claude Code](https://claude.com/claude-code)"; Author = 'dev@example.invalid'; Expect = @('GENERATED_BY_AI', 'AI_SESSION_LINK') }
    @{ Label = 'ChatLink'; Message = "docs: x`n`nДив. https://chatgpt.com/c/0000"; Author = 'dev@example.invalid'; Expect = @('AI_SESSION_LINK') }
    @{ Label = 'AiAuthorIdentity'; Message = 'fix: x'; Author = 'noreply@anthropic.com'; Expect = @('AI_AUTHOR_IDENTITY') }
    @{ Label = 'AiAuthorOtherProviderIdentity'; Message = 'fix: x'; Author = 'noreply@openai.com'; Expect = @('AI_AUTHOR_IDENTITY') }
    @{ Label = 'AiCommitterGitHubBotIdentity'; Message = 'fix: x'; Author = 'dev@example.invalid'; Committer = '175728472+Copilot@users.noreply.github.com'; Expect = @('AI_COMMITTER_IDENTITY') }
    @{ Label = 'HumanAuthorAtAiCompanyAllowed'; Message = 'fix: x'; Author = 'jane@openai.com'; Expect = @() }
    # Codex-рев'ю PR #531: QA-001 (футер з назвою продукту), QA-002 (адреса в прозі), SEC-001 (керівний символ в адресі).
    @{ Label = 'GeneratedByGitHubCopilotFooter'; Message = "fix: x`n`nGenerated by GitHub Copilot"; Author = 'dev@example.invalid'; Expect = @('GENERATED_BY_AI') }
    @{ Label = 'ServiceAddressInProseAllowed'; Message = 'docs: explain why noreply@anthropic.com is forbidden in attribution'; Author = 'dev@example.invalid'; Expect = @() }
    @{ Label = 'ServiceAddressInOtherTrailer'; Message = "fix: x`n`nSigned-off-by: Helper <noreply@openai.com>"; Author = 'dev@example.invalid'; Expect = @('AI_NOREPLY_ADDRESS') }
    @{ Label = 'ControlCharacterInAuthorFailsClosed'; Message = 'fix: x'; Author = ('human' + [char]0x1f + '@example.invalid'); Expect = @('MALFORMED_AUTHOR_IDENTITY') }
    @{ Label = 'RuleMentionedInProseAllowed'; Message = "ci: гейт забороняє трейлер Co-Authored-By: на AI-інструмент і футер Generated with"; Author = 'dev@example.invalid'; Expect = @() }
    @{ Label = 'GeneratedWithToolInProseAllowed'; Message = "docs: explain why Generated with Claude footers are forbidden"; Author = 'dev@example.invalid'; Expect = @() }
    @{ Label = 'GeneratedFooterWithEmoji'; Message = "fix: x`n`n" + [char]::ConvertFromUtf32(0x1F916) + " Generated with Codex"; Author = 'dev@example.invalid'; Expect = @('GENERATED_BY_AI') }
)
foreach ($scenario in $attributionScenarios) {
    $scenarioHits = @(& $attributionModule {
        param($ScenarioMessage, $ScenarioAuthor, $ScenarioCommitter)
        Get-BRAVOCommitAttributionViolation -Message $ScenarioMessage -AuthorEmail $ScenarioAuthor -CommitterEmail $ScenarioCommitter
    } $scenario.Message $scenario.Author $(if ($scenario.ContainsKey('Committer')) { $scenario.Committer } else { 'dev@example.invalid' }))
    $scenarioExpected = @($scenario.Expect)
    $scenarioMatches = ($scenarioHits.Count -eq $scenarioExpected.Count) -and (@($scenarioExpected | Where-Object { $scenarioHits -notcontains $_ }).Count -eq 0)
    Test-BRAVOCondition `
        -Condition $scenarioMatches `
        -Name "Governance/CommitAttribution.Rules[$($scenario.Label)]" `
        -Failure "Get-BRAVOCommitAttributionViolation ($($scenario.Label)) має дати [$($scenarioExpected -join ', ')]; отримано [$($scenarioHits -join ', ')]"
}

# --- stderr git у повідомленні помилки ---
$attributionGitError = [string](& $attributionModule {
    Format-BRAVOGitErrorText -Text "fatal: a`r`n::error::b ##[warning]c %0A https://example.invalid/x"
})
Test-BRAVOCondition `
    -Condition ($attributionGitError -ceq 'fatal: a : :error: :b ## [warning]c %250A <url>') `
    -Name 'Governance/CommitAttribution.GitErrorTextSanitized' `
    -Failure "stderr git мусить ставати одним рядком без команд workflow і посилань; отримано: $attributionGitError"

# --- Діапазон із події GitHub ---
$attributionEventDir = Join-Path ([IO.Path]::GetTempPath()) ("BRAVO_ATTRIBUTION_EVENT_{0}" -f [guid]::NewGuid().ToString('N'))
$attributionRangeResults = @{}
try {
    [void][IO.Directory]::CreateDirectory($attributionEventDir)
    $shaA = 'a' * 40
    $shaB = 'b' * 40
    $attributionPayloads = @(
        @{ Label = 'PullRequest'; Event = 'pull_request'; Json = ('{{"pull_request":{{"base":{{"sha":"{0}"}},"head":{{"sha":"{1}"}}}}}}' -f $shaA, $shaB) }
        @{ Label = 'PullRequestWithoutSha'; Event = 'pull_request'; Json = '{"pull_request":{"base":{},"head":{}}}' }
        @{ Label = 'Push'; Event = 'push'; Json = ('{{"before":"{0}","after":"{1}"}}' -f $shaA, $shaB) }
        @{ Label = 'PushNewBranch'; Event = 'push'; Json = ('{{"before":"{0}","after":"{1}"}}' -f ('0' * 40), $shaB) }
        @{ Label = 'PushDeleteBranch'; Event = 'push'; Json = ('{{"before":"{0}","after":"{1}"}}' -f $shaA, ('0' * 40)) }
        @{ Label = 'WorkflowDispatch'; Event = 'workflow_dispatch'; Json = '{}' }
    )
    foreach ($payload in $attributionPayloads) {
        $payloadPath = Join-Path $attributionEventDir ($payload.Label + '.json')
        [IO.File]::WriteAllText($payloadPath, $payload.Json, (New-Object Text.UTF8Encoding($false)))
        $attributionRangeResults[$payload.Label] = & $attributionModule {
            param($EventNameArg, $EventPathArg)
            Get-BRAVOCommitAttributionRange -EventName $EventNameArg -EventPath $EventPathArg -RefName 'feature/x'
        } $payload.Event $payloadPath
    }
    $attributionRangeResults['PushWithoutEventPath'] = & $attributionModule {
        Get-BRAVOCommitAttributionRange -EventName 'push' -EventPath '' -RefName 'developer'
    }
} finally {
    Remove-Item -LiteralPath $attributionEventDir -Recurse -Force -ErrorAction SilentlyContinue
}
$rangeText = { param($Label) if ($attributionRangeResults.ContainsKey($Label)) { (@($attributionRangeResults[$Label].Range) -join ' ') + ' | error=' + $attributionRangeResults[$Label].Error } else { '<немає>' } }
Test-BRAVOCondition `
    -Condition ((@($attributionRangeResults['PullRequest'].Range) -join ' ') -eq ('a' * 40 + '..' + 'b' * 40) -and $attributionRangeResults['PullRequest'].Error -eq '') `
    -Name 'Governance/CommitAttribution.RangePullRequestIsBaseToHead' `
    -Failure "діапазон pull_request мусить бути base.sha..head.sha; отримано: $(& $rangeText 'PullRequest')"
Test-BRAVOCondition `
    -Condition ((@($attributionRangeResults['Push'].Range) -join ' ') -eq ('a' * 40 + '..' + 'b' * 40)) `
    -Name 'Governance/CommitAttribution.RangePushIsBeforeToAfter' `
    -Failure "діапазон push мусить бути before..after; отримано: $(& $rangeText 'Push')"
Test-BRAVOCondition `
    -Condition ((@($attributionRangeResults['PushNewBranch'].Range) -join ' ') -eq ('b' * 40 + ' --not --exclude=origin/feature/x --remotes=origin')) `
    -Name 'Governance/CommitAttribution.RangeNewBranchExcludesOtherRemoteBranches' `
    -Failure "push нової гілки мусить перевіряти коміти, яких немає в інших гілках origin; отримано: $(& $rangeText 'PushNewBranch')"
Test-BRAVOCondition `
    -Condition (@($attributionRangeResults['PushDeleteBranch'].Range).Count -eq 0 -and $attributionRangeResults['PushDeleteBranch'].Error -eq '' -and
        @($attributionRangeResults['WorkflowDispatch'].Range).Count -eq 0 -and $attributionRangeResults['WorkflowDispatch'].Error -eq '') `
    -Name 'Governance/CommitAttribution.RangeEmptyForDeleteAndDispatch' `
    -Failure "видалення гілки й workflow_dispatch не несуть нових комітів; отримано: delete=$(& $rangeText 'PushDeleteBranch') dispatch=$(& $rangeText 'WorkflowDispatch')"
Test-BRAVOCondition `
    -Condition ($attributionRangeResults['PullRequestWithoutSha'].Error -ne '' -and $attributionRangeResults['PushWithoutEventPath'].Error -ne '') `
    -Name 'Governance/CommitAttribution.RangeUnknownFailsClosed' `
    -Failure "невизначений діапазон (payload без sha, подія без GITHUB_EVENT_PATH) мусить давати помилку, а не порожній діапазон; отримано: pr=$(& $rangeText 'PullRequestWithoutSha') push=$(& $rangeText 'PushWithoutEventPath')"

# --- Наскрізно: тимчасовий репозиторій ---
# Базова лінія тимчасового репозиторію передається через -Baseline (канонічної
# у ньому немає). Без git перевірка позначається НЕДОСТУПНО.
$attributionRepo = ''
$attributionLimitation = ''
$attributionDirtyOutput = ''; $attributionDirtyExit = -1
$attributionCleanOutput = ''; $attributionCleanExit = -1
$attributionMissingBaselineOutput = ''; $attributionMissingBaselineExit = -1
$attributionDirtySha = ''
$attributionCleanSha = ''
$attributionReadFailOutput = ''; $attributionReadFailExit = -1
$attributionIdentityOutput = ''; $attributionIdentityExit = -1
$attributionBase = ''
$attributionNewBranchShas = @()
if (@(Get-Command -Name 'git' -CommandType Application -ErrorAction SilentlyContinue).Count -eq 0) {
    $attributionLimitation = 'git відсутній на цьому хості (встановлений комплект без git)'
} else {
    $previousErrorActionAttribution = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $attributionRepo = Join-Path ([IO.Path]::GetTempPath()) ("BRAVO_ATTRIBUTION_REPO_{0}" -f [guid]::NewGuid().ToString('N'))
        [void][IO.Directory]::CreateDirectory($attributionRepo)
        [IO.File]::WriteAllText((Join-Path $attributionRepo 'BRAVO_SELF_TEST.ps1'), "# marker`r`n", (New-Object Text.UTF8Encoding($false)))
        $null = & git -C $attributionRepo -c init.defaultBranch=master init --quiet 2>&1
        $attributionCommit = {
            param($MessageText)
            $messageFile = Join-Path $attributionRepo '.git\SELFTEST_MSG'
            [IO.File]::WriteAllText($messageFile, $MessageText, (New-Object Text.UTF8Encoding($false)))
            $null = & git -C $attributionRepo add -A 2>&1
            $null = & git -C $attributionRepo -c user.email='selftest@bravo.local' -c user.name='BRAVO self-test' commit --allow-empty -F $messageFile --quiet 2>&1
            (& git -C $attributionRepo rev-parse HEAD 2>&1 | Out-String).Trim()
        }
        $attributionBase = & $attributionCommit 'base'
        $attributionCleanSha = & $attributionCommit "fix: clean`n`nCo-Authored-By: Jane Doe <jane@example.invalid>"
        $attributionDirtySha = & $attributionCommit "fix: dirty`n`nCo-Authored-By: Claude <noreply@anthropic.com>"
        if ($attributionBase -notmatch '^[0-9a-f]{40}$' -or $attributionDirtySha -notmatch '^[0-9a-f]{40}$') {
            $attributionLimitation = 'git не може створити коміт у тимчасовому репозиторії'
        } else {
            $attributionScript = Join-Path $root 'ci\Test-BRAVOCommitAttribution.ps1'
            $attributionDirtyOutput = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $attributionScript -Root $attributionRepo -Range "$attributionBase..HEAD" -Baseline $attributionBase 2>&1 | Out-String
            $attributionDirtyExit = $LASTEXITCODE
            $attributionCleanOutput = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $attributionScript -Root $attributionRepo -Range "$attributionBase..$attributionCleanSha" -Baseline $attributionBase 2>&1 | Out-String
            $attributionCleanExit = $LASTEXITCODE
            # Неіснуюча базова лінія -> fail closed, а не перевірка всієї історії.
            $attributionMissingBaselineOutput = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $attributionScript -Root $attributionRepo -Range 'HEAD' -Baseline ('c' * 40) 2>&1 | Out-String
            $attributionMissingBaselineExit = $LASTEXITCODE
            # Push нової гілки: діапазон мусить реально вибирати її коміти, а не
            # виключати їх самою гілкою (Codex QA-001) - перевіряється git rev-list.
            $null = & git -C $attributionRepo update-ref refs/remotes/origin/developer $attributionBase 2>&1
            $null = & git -C $attributionRepo update-ref refs/remotes/origin/feature/x $attributionDirtySha 2>&1
            $attributionNewBranchEvent = Join-Path $attributionRepo '.git\SELFTEST_EVENT.json'
            [IO.File]::WriteAllText($attributionNewBranchEvent, ('{{"before":"{0}","after":"{1}"}}' -f ('0' * 40), $attributionDirtySha), (New-Object Text.UTF8Encoding($false)))
            $attributionNewBranchRange = & $attributionModule {
                param($EventPathArg)
                Get-BRAVOCommitAttributionRange -EventName 'push' -EventPath $EventPathArg -RefName 'feature/x'
            } $attributionNewBranchEvent
            $attributionNewBranchShas = @(& git -C $attributionRepo rev-list @($attributionNewBranchRange.Range) 2>&1 | ForEach-Object { ([string]$_).Trim() })
            # git show падає (rev-list - ні): значення конфігурації потрапляє в stderr.
            $null = & git -C $attributionRepo config log.date '::warning::injected' 2>&1
            $attributionReadFailOutput = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $attributionScript -Root $attributionRepo -Range "$attributionBase..$attributionCleanSha" -Baseline $attributionBase 2>&1 | Out-String
            $attributionReadFailExit = $LASTEXITCODE
            $null = & git -C $attributionRepo config --unset log.date 2>&1
            # Керівний символ в адресі автора не зсуває поля: комітер читається своїм (SEC-001).
            $previousAuthorEmail = $env:GIT_AUTHOR_EMAIL
            $previousCommitterEmail = $env:GIT_COMMITTER_EMAIL
            try {
                $env:GIT_AUTHOR_EMAIL = 'human' + [char]0x1f + '@example.invalid'
                $env:GIT_COMMITTER_EMAIL = 'noreply@openai.com'
                $attributionIdentitySha = & $attributionCommit 'fix: identity'
            } finally {
                $env:GIT_AUTHOR_EMAIL = $previousAuthorEmail
                $env:GIT_COMMITTER_EMAIL = $previousCommitterEmail
            }
            $attributionIdentityOutput = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $attributionScript -Root $attributionRepo -Range "$attributionDirtySha..$attributionIdentitySha" -Baseline $attributionBase 2>&1 | Out-String
            $attributionIdentityExit = $LASTEXITCODE
        }
    } finally {
        $ErrorActionPreference = $previousErrorActionAttribution
        if (-not [string]::IsNullOrEmpty($attributionRepo)) { Remove-Item -LiteralPath $attributionRepo -Recurse -Force -ErrorAction SilentlyContinue }
    }
}
Test-BRAVOCondition `
    -Condition ($attributionDirtyExit -eq 1 -and $attributionDirtySha.Length -eq 40 -and $attributionDirtyOutput.Contains('COMMIT_ATTRIBUTION_FORBIDDEN: ' + $attributionDirtySha.Substring(0, 12)) -and $attributionDirtyOutput.Contains('CO_AUTHORED_BY_AI')) `
    -Name 'Governance/CommitAttribution.GateRejectsAttributedCommit' `
    -EnvironmentLimitation $attributionLimitation `
    -Failure "гейт мусить завершуватись кодом 1 з маркером COMMIT_ATTRIBUTION_FORBIDDEN і SHA коміту з AI-трейлером; код $attributionDirtyExit, вивід: $attributionDirtyOutput"
Test-BRAVOCondition `
    -Condition ($attributionCleanExit -eq 0 -and $attributionCleanOutput.Contains('COMMIT_ATTRIBUTION (1)')) `
    -Name 'Governance/CommitAttribution.GateAcceptsCleanRangeAndExcludesBaseline' `
    -EnvironmentLimitation $attributionLimitation `
    -Failure "діапазон із одним чистим комітом (базова лінія виключена) мусить проходити з 'COMMIT_ATTRIBUTION (1)'; код $attributionCleanExit, вивід: $attributionCleanOutput"
Test-BRAVOCondition `
    -Condition ($attributionMissingBaselineExit -eq 1 -and $attributionMissingBaselineOutput.Contains('COMMIT_ATTRIBUTION_RANGE_UNKNOWN')) `
    -Name 'Governance/CommitAttribution.GateFailsClosedWithoutBaseline' `
    -EnvironmentLimitation $attributionLimitation `
    -Failure "без базового коміту в історії гейт мусить падати з COMMIT_ATTRIBUTION_RANGE_UNKNOWN; код $attributionMissingBaselineExit, вивід: $attributionMissingBaselineOutput"
Test-BRAVOCondition `
    -Condition ($attributionDirtySha.Length -eq 40 -and ($attributionNewBranchShas -contains $attributionDirtySha) -and ($attributionNewBranchShas -contains $attributionCleanSha) -and
        -not ($attributionNewBranchShas -contains $attributionBase)) `
    -Name 'Governance/CommitAttribution.NewBranchRangeSelectsItsOwnCommits' `
    -EnvironmentLimitation $attributionLimitation `
    -Failure "push нової гілки (origin/feature/x уже у fetch) мусить вибирати її власні коміти й не вибирати коміти origin/developer; git rev-list повернув: [$($attributionNewBranchShas -join ', ')]"

Test-BRAVOCondition `
    -Condition ($attributionReadFailExit -eq 1 -and $attributionReadFailOutput.Contains('COMMIT_ATTRIBUTION_READ_FAILED') -and
        $attributionReadFailOutput.Contains('unknown date format') -and -not $attributionReadFailOutput.Contains('::warning::')) `
    -Name 'Governance/CommitAttribution.GateReportsSanitizedGitStderrOnReadFailure' `
    -EnvironmentLimitation $attributionLimitation `
    -Failure "збій git show мусить давати код 1, COMMIT_ATTRIBUTION_READ_FAILED і знешкоджений stderr git; код $attributionReadFailExit, вивід: $attributionReadFailOutput"
Test-BRAVOCondition `
    -Condition ($attributionIdentityExit -eq 1 -and $attributionIdentityOutput.Contains('[MALFORMED_AUTHOR_IDENTITY, AI_COMMITTER_IDENTITY]')) `
    -Name 'Governance/CommitAttribution.GateKeepsFieldsApartWithControlCharacter' `
    -EnvironmentLimitation $attributionLimitation `
    -Failure "керівний символ в адресі автора не мусить зсувати поля коміту; код $attributionIdentityExit, вивід: $attributionIdentityOutput"

# --- Кроки в ci.yml: обидва ранні гейти до парсера, у static-checks ---
$attributionWorkflow = [IO.File]::ReadAllText((Join-Path $root '.github\workflows\ci.yml'), [Text.Encoding]::UTF8)
$attributionAgentStep = $attributionWorkflow.IndexOf('run: .\ci\Test-BRAVOAgentFilePolicy.ps1')
$attributionCommitStep = $attributionWorkflow.IndexOf('run: .\ci\Test-BRAVOCommitAttribution.ps1')
$attributionParserStep = $attributionWorkflow.IndexOf('- name: PowerShell parser')
$attributionStaticJob = $attributionWorkflow.IndexOf('static-checks:')
Test-BRAVOCondition `
    -Condition ($attributionStaticJob -ge 0 -and $attributionAgentStep -gt $attributionStaticJob -and $attributionCommitStep -gt $attributionStaticJob -and
        $attributionParserStep -gt $attributionAgentStep -and $attributionParserStep -gt $attributionCommitStep) `
    -Name 'Governance/CommitAttribution.EarlyGatesWiredIntoStaticChecks' `
    -Failure "ci.yml: кроки 'Agent files policy' (ci\Test-BRAVOAgentFilePolicy.ps1) і 'Commit attribution policy' (ci\Test-BRAVOCommitAttribution.ps1) мусять бути в static-checks до парсера; позиції: static-checks=$attributionStaticJob agent=$attributionAgentStep commit=$attributionCommitStep parser=$attributionParserStep"

} catch { Register-BRAVOSelfTestSectionFault -ErrorRecord $_ } finally { Complete-BRAVOSelfTestSection -Name 'Governance/CommitAttribution' } }

if (Enter-BRAVOSelfTestSection -Name 'Governance/CodeSize') { try {

# =====================================================================
# Розмір production-коду: гейт ci\Test-BRAVOCodeGrowth.ps1
# =====================================================================
. (Join-Path $root 'ci\BRAVOCodeSize.ps1')

# Функція рівно на $CodeLines рядків коду разом із рядками function і }.
$codeSizeFunction = {
    param([string]$Name, [int]$CodeLines, [string]$Extra = '')
    "function $Name {`r`n$Extra" + ("    `$null = 1`r`n" * ($CodeLines - 2)) + "}`r`n"
}
$codeSizeMeasure = { param([string]$Text) Measure-BRAVOCodeSize -Text $Text }

$codeSizeCounted = & $codeSizeMeasure (& $codeSizeFunction 'Get-Outer' 10 "    # коментар`r`n`r`n    <#`r`n    блок`r`n    #>`r`n")
$codeSizeNested = & $codeSizeMeasure ("function Get-Outer {`r`n" + (& $codeSizeFunction 'Get-Inner' 6) + "    1`r`n}`r`n")
$codeSizeNestedText = @($codeSizeNested.Functions | Sort-Object Name | ForEach-Object { "$($_.Name)=$($_.CodeLines)" }) -join ' '
Test-BRAVOCondition `
    -Condition ($codeSizeCounted.TotalLines -eq 15 -and $codeSizeCounted.CodeLines -eq 10 -and @($codeSizeCounted.Functions).Count -eq 1 -and
        $codeSizeCounted.Functions[0].CodeLines -eq 10 -and $codeSizeNestedText -ceq 'Get-Inner=6 Get-Outer=3') `
    -Name 'Governance/CodeSize.CountsOwnCodeLinesOnly' `
    -Failure "коментарі, порожні рядки й вкладені функції не рахуються: усього=$($codeSizeCounted.TotalLines) код=$($codeSizeCounted.CodeLines), вкладені: $codeSizeNestedText"

$codeSizeScope = @('modules/BRAVO.X/BRAVO.X.psm1', 'BRAVO_ARCHIV.ps1', 'deploy\Install-BRAVOServer.ps1',
    'BRAVO_SELF_TEST.ps1', 'selftest/BRAVO_SELF_TEST.Paths.ps1', 'ci/Test-BRAVOCodeGrowth.ps1',
    'BRAVO_DATA_RESTORE_MATRIX_TEST.ps1', 'modules/BRAVO.X/BRAVO.X.psd1') | Where-Object { Test-BRAVOCodeSizeScope -RelativePath $_ }
Test-BRAVOCondition `
    -Condition ((@($codeSizeScope) -join '|') -ceq 'modules/BRAVO.X/BRAVO.X.psm1|BRAVO_ARCHIV.ps1|deploy\Install-BRAVOServer.ps1') `
    -Name 'Governance/CodeSize.ScopeIsProductionCode' `
    -Failure "гейт мусить охоплювати лише production-код, отримано: $(@($codeSizeScope) -join '|')"

$codeSizeBig = "`$null = 1`r`n" * 1200
$codeSizeScenarios = @(
    @{ Label = 'NewFunctionAtLimit'; Base = @{}; Current = @{ 'modules\A.psm1' = (& $codeSizeFunction 'Get-A' 100) }; Expect = '' }
    @{ Label = 'NewFunctionOverLimit'; Base = @{}; Current = @{ 'modules\A.psm1' = (& $codeSizeFunction 'Get-A' 101) }; Expect = 'Error:FUNCTION_OVER_LIMIT' }
    @{ Label = 'LargeFunctionUnchanged'; Base = @{ 'modules\A.psm1' = (& $codeSizeFunction 'Get-A' 150) }; Current = @{ 'modules\A.psm1' = (& $codeSizeFunction 'Get-A' 150 "    # пояснення`r`n") }; Expect = '' }
    @{ Label = 'LargeFunctionGrew'; Base = @{ 'modules\A.psm1' = (& $codeSizeFunction 'Get-A' 150) }; Current = @{ 'modules\A.psm1' = (& $codeSizeFunction 'Get-A' 151) }; Expect = 'Error:LARGE_FUNCTION_GREW' }
    @{ Label = 'LargeFunctionMoved'; Base = @{ 'modules\A.psm1' = (& $codeSizeFunction 'Get-A' 150) }; Current = @{ 'modules\A.psm1' = "1`r`n"; 'modules\B.psm1' = (& $codeSizeFunction 'Get-A' 150) }; Expect = '' }
    @{ Label = 'LargeFunctionCopied'; Base = @{ 'modules\A.psm1' = (& $codeSizeFunction 'Get-A' 150) }; Current = @{ 'modules\A.psm1' = (& $codeSizeFunction 'Get-A' 150); 'modules\B.psm1' = (& $codeSizeFunction 'Get-A' 150) }; Expect = 'Error:FUNCTION_OVER_LIMIT' }
    @{ Label = 'NewLargeFile'; Base = @{}; Current = @{ 'modules\A.psm1' = $codeSizeBig }; Expect = 'Error:FILE_OVER_LIMIT' }
    @{ Label = 'LargeFileOnlyComments'; Base = @{ 'modules\A.psm1' = $codeSizeBig }; Current = @{ 'modules\A.psm1' = $codeSizeBig + "# пояснення`r`n" }; Expect = '' }
    @{ Label = 'LargeFileGrew'; Base = @{ 'modules\A.psm1' = $codeSizeBig }; Current = @{ 'modules\A.psm1' = $codeSizeBig + "2`r`n" }; Expect = 'Error:LARGE_FILE_GREW' }
    @{ Label = 'LargeFileMoved'; Base = @{ 'modules\A.psm1' = $codeSizeBig }; Current = @{ 'modules\X\A.psm1' = $codeSizeBig }; Expect = '' }
    @{ Label = 'RootScriptNeedsReview'; Base = @{}; Current = @{ 'BRAVO_X.ps1' = "1`r`n" * 351 }; Expect = 'Warning:FILE_NEEDS_REVIEW' }
    @{ Label = 'GrowthAllowedByException'; Base = @{ 'modules\A.psm1' = $codeSizeBig }; Current = @{ 'modules\A.psm1' = $codeSizeBig + "2`r`n" }; Expect = 'Excepted:LARGE_FILE_GREW'
        Exception = '{"exceptions":[{"path":"modules/A.psm1","function":"","maxCodeLines":1201,"reason":"терміново"}]}' }
    @{ Label = 'GrowthBeyondException'; Base = @{ 'modules\A.psm1' = $codeSizeBig }; Current = @{ 'modules\A.psm1' = $codeSizeBig + "2`r`n3`r`n" }; Expect = 'Error:LARGE_FILE_GREW'
        Exception = '{"exceptions":[{"path":"modules/A.psm1","function":"","maxCodeLines":1201,"reason":"терміново"}]}' }
)
foreach ($scenario in $codeSizeScenarios) {
    $codeSizeMaps = @{}
    foreach ($side in @('Base', 'Current')) {
        $codeSizeMaps[$side] = @{}
        foreach ($path in $scenario[$side].Keys) { $codeSizeMaps[$side][$path] = & $codeSizeMeasure $scenario[$side][$path] }
    }
    $codeSizeExceptions = @()
    if ($scenario.ContainsKey('Exception')) { $codeSizeExceptions = @(ConvertFrom-BRAVOCodeSizeException -Json $scenario.Exception) }
    $codeSizeActual = @(Compare-BRAVOCodeSize -Base $codeSizeMaps.Base -Current $codeSizeMaps.Current -Exception $codeSizeExceptions |
        ForEach-Object { $_.Level + ':' + $_.Code }) -join ' '
    Test-BRAVOCondition -Condition ($codeSizeActual -ceq $scenario.Expect) `
        -Name "Governance/CodeSize[$($scenario.Label)]" `
        -Failure "очікувано '$($scenario.Expect)', отримано '$codeSizeActual'"
}

$codeSizeBadException = ''
try {
    $null = @(ConvertFrom-BRAVOCodeSizeException -Json '{"exceptions":[{"path":"a.ps1","function":"","maxCodeLines":5,"reason":" "}]}')
} catch { $codeSizeBadException = $_.Exception.Message }
$codeSizeRealException = @(ConvertFrom-BRAVOCodeSizeException -Json ([IO.File]::ReadAllText((Join-Path $root 'ci\CODE_SIZE_EXCEPTIONS.json'), [Text.Encoding]::UTF8)))
Test-BRAVOCondition `
    -Condition ($codeSizeBadException.Contains('reason') -and @($codeSizeRealException | Where-Object { $_.MaxCodeLines -le 0 }).Count -eq 0) `
    -Name 'Governance/CodeSize.ExceptionRequiresReason' `
    -Failure "виняток без причини мусить відхилятись, а наявний файл винятків - розбиратись; помилка: '$codeSizeBadException'"

# --- Номер PR у коментарі: блокується лише нова згадка ---
. (Join-Path $root 'ci\BRAVOCommentHistory.ps1')
$commentHistoryScenarios = @(
    @{ Label = 'NewMention'; Base = "1`r`n"; Current = "# Виправлено (PR #12, рев'ю)`r`n1`r`n"; Expect = 1 }
    @{ Label = 'NewLinkInBlockComment'; Base = "1`r`n"; Current = "<#`r`n  https://example.invalid/pull/12`r`n#>`r`n1`r`n"; Expect = 2 }
    @{ Label = 'ExistingMentionMovedDown'; Base = "# PR #12`r`n1`r`n"; Current = "0`r`n    # PR #12`r`n1`r`n"; Expect = 0 }
    @{ Label = 'ExistingMentionCopied'; Base = "# PR #12`r`n1`r`n"; Current = "# PR #12`r`n# PR #12`r`n1`r`n"; Expect = 2 }
    @{ Label = 'IssueReferenceAllowed'; Base = "1`r`n"; Current = "# Обхід до виправлення #12; етап PR2`r`n1`r`n"; Expect = 0 }
    @{ Label = 'StringLiteralAllowed'; Base = "1`r`n"; Current = "'# PR #12'`r`n"; Expect = 0 }
)
foreach ($scenario in $commentHistoryScenarios) {
    $commentHistoryActual = @(Get-BRAVONewCommentHistoryLine -Base @{ 'a.ps1' = $scenario.Base } -Current @{ 'b.ps1' = $scenario.Current } | ForEach-Object { $_.Line }) -join ','
    $commentHistoryExpected = if ($scenario.Expect -gt 0) { [string]$scenario.Expect } else { '' }
    Test-BRAVOCondition -Condition ($commentHistoryActual -ceq $commentHistoryExpected) `
        -Name "Governance/CommentHistory[$($scenario.Label)]" `
        -Failure "очікувано рядки '$commentHistoryExpected', отримано '$commentHistoryActual'"
}

# --- Гейт окремим процесом у тимчасовому репозиторії ---
$codeSizeLimitation = ''
$codeSizeRuns = @{}
if (@(Get-Command -Name 'git' -CommandType Application -ErrorAction SilentlyContinue).Count -eq 0) {
    $codeSizeLimitation = 'git відсутній на цьому хості (встановлений комплект без git)'
} else {
    $previousErrorActionCodeSize = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    $codeSizeRepo = Join-Path ([IO.Path]::GetTempPath()) ("BRAVO_CODESIZE_{0}" -f [guid]::NewGuid().ToString('N'))
    try {
        [void][IO.Directory]::CreateDirectory((Join-Path $codeSizeRepo 'modules'))
        $codeSizeFile = Join-Path $codeSizeRepo 'modules\A.psm1'
        [IO.File]::WriteAllText((Join-Path $codeSizeRepo 'BRAVO_SELF_TEST.ps1'), "# marker`r`n", (New-Object Text.UTF8Encoding($false)))
        [IO.File]::WriteAllText($codeSizeFile, (& $codeSizeFunction 'Get-A' 150), (New-Object Text.UTF8Encoding($true)))
        $null = & git -C $codeSizeRepo init --quiet 2>&1
        $null = & git -C $codeSizeRepo add -A 2>&1
        $null = & git -C $codeSizeRepo -c user.email='selftest@bravo.local' -c user.name='BRAVO self-test' commit -m base --quiet 2>&1
        foreach ($run in @(@{ Label = 'Grew'; Lines = 151; Ref = 'HEAD' }, @{ Label = 'Shrank'; Lines = 149; Ref = 'HEAD' }, @{ Label = 'Mention'; Lines = 149; Ref = 'HEAD'; Extra = "# PR #12`r`n" }, @{ Label = 'NoBase'; Lines = 149; Ref = 'no-such-ref' })) {
            [IO.File]::WriteAllText($codeSizeFile, (& $codeSizeFunction 'Get-A' $run.Lines ([string]$run['Extra'])), (New-Object Text.UTF8Encoding($true)))
            $output = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'ci\Test-BRAVOCodeGrowth.ps1') -Root $codeSizeRepo -BaseRef $run.Ref 2>&1 | Out-String
            $codeSizeRuns[$run.Label] = "$LASTEXITCODE $output"
        }
    } finally {
        $ErrorActionPreference = $previousErrorActionCodeSize
        Remove-Item -LiteralPath $codeSizeRepo -Recurse -Force -ErrorAction SilentlyContinue
    }
}
Test-BRAVOCondition `
    -Condition ("$($codeSizeRuns['Grew'])" -match '^1 [\s\S]*LARGE_FUNCTION_GREW' -and "$($codeSizeRuns['Shrank'])" -match '^0 ' -and
        "$($codeSizeRuns['NoBase'])" -match '^1 [\s\S]*CODE_GROWTH_BASE_UNKNOWN' -and
        "$($codeSizeRuns['Mention'])" -match '^1 [\s\S]*PR_NUMBER_IN_COMMENT') `
    -Name 'Governance/CodeSize.GateBlocksGrowthMentionAndUnknownBase' `
    -EnvironmentLimitation $codeSizeLimitation `
    -Failure "очікувано коди 1/0/1/1; Mention: $($codeSizeRuns['Mention']) Grew: $($codeSizeRuns['Grew']) Shrank: $($codeSizeRuns['Shrank']) NoBase: $($codeSizeRuns['NoBase'])"

$codeSizeWorkflow = [IO.File]::ReadAllText((Join-Path $root '.github\workflows\ci.yml'), [Text.Encoding]::UTF8)
Test-BRAVOCondition `
    -Condition ($codeSizeWorkflow -match "if: github\.event_name == 'pull_request' && github\.base_ref == 'developer'\s+shell: powershell\s+run: \.\\ci\\Test-BRAVOCodeGrowth\.ps1") `
    -Name 'Governance/CodeSize.WiredIntoStaticChecks' `
    -Failure 'ci.yml: крок ci\Test-BRAVOCodeGrowth.ps1 мусить виконуватись для PR у developer'

} catch { Register-BRAVOSelfTestSectionFault -ErrorRecord $_ } finally { Complete-BRAVOSelfTestSection -Name 'Governance/CodeSize' } }

if (Enter-BRAVOSelfTestSection -Name 'StaticAnalysis/SiteIdentifierGuard') { try {

    # 5.2.6 (D7): guard реальних ідентифікаторів майданчиків у
    # ci\Test-BRAVOForbiddenPattern.ps1 має ловити значення і всередині
    # складених токенів (суфікс, розширення, UNC-шлях, злиття з іншим
    # словом на межі регістру), і в UTF-16-файлах, але не заглушки. Перевірка на СИНТЕТИЧНИХ токенах через
    # -ExtraIdentifierHash: справжні значення в self-test не потрапляють.
    $identifierGuardScript = Join-Path $root 'ci\Test-BRAVOForbiddenPattern.ps1'
    $identifierProbeSha256 = [Security.Cryptography.SHA256]::Create()
    $identifierProbeHashes = @(
        foreach ($probeToken in @('ZZPROBE-HOST', '198.51.100.77', 'ZZPROBEHOST')) {
            -join ($identifierProbeSha256.ComputeHash([Text.Encoding]::UTF8.GetBytes($probeToken.ToUpperInvariant())) | ForEach-Object { $_.ToString('x2') })
        }
    )
    $identifierProbeSha256.Dispose()
    $identifierProbeScenarios = @(
        @{ Label = 'PlaceholderOnly'; Encoding = 'UTF8'; Text = "Хост HOST-11, майданчик SITE-A, адреса 203.0.113.10."; ExpectViolation = $false },
        @{ Label = 'ExactToken'; Encoding = 'UTF8'; Text = "Прогін на zzprobe-host завершився."; ExpectViolation = $true },
        @{ Label = 'UnderscoreSuffix'; Encoding = 'UTF8'; Text = "Копія ZZPROBE-HOST_backup створена."; ExpectViolation = $true },
        @{ Label = 'UncPathWithDomain'; Encoding = 'UTF8'; Text = "Шлях \\ZZPROBE-HOST.example.invalid\share\BRAVO"; ExpectViolation = $true },
        @{ Label = 'IpWithExtension'; Encoding = 'UTF8'; Text = "Файл 198.51.100.77.log збережено."; ExpectViolation = $true },
        @{ Label = 'Utf16Le'; Encoding = 'Unicode'; Text = "Звіт з ZZPROBE-HOST у UTF-16."; ExpectViolation = $true },
        @{ Label = 'CamelCaseCompound'; Encoding = 'UTF8'; Text = "Каталог BRAVO-ZzprobeHostAcceptance створено."; ExpectViolation = $true },
        @{ Label = 'UpperPrefixCompound'; Encoding = 'UTF8'; Text = "Каталог BRAVOZzprobeHostLogs створено."; ExpectViolation = $true },
        # Межа регістру всередині слова не ділить: 'Hosting' — не 'Host'.
        @{ Label = 'CamelCaseNoBoundary'; Encoding = 'UTF8'; Text = "Сервіс ZzprobeHosting працює."; ExpectViolation = $false },
        # Кеш вердиктів чутливий до регістру: той самий токен в одному
        # регістрі раніше в тексті не ховає злиття на межі регістру.
        @{ Label = 'CaseSensitiveCache'; Encoding = 'UTF8'; Text = "Каталоги ZZPROBEHOSTLOGS і ZzprobeHostLogs."; ExpectViolation = $true }
    )
    $identifierProbeRoot = Join-Path ([IO.Path]::GetTempPath()) ("BRAVO_IDENTIFIER_GUARD_PROBE_{0}" -f [guid]::NewGuid().ToString('N'))
    $identifierProbeResults = @{}
    try {
        [void][IO.Directory]::CreateDirectory($identifierProbeRoot)
        # Маркер кореня репозиторію для власної перевірки скрипта.
        [IO.File]::WriteAllText((Join-Path $identifierProbeRoot 'BRAVO_SELF_TEST.ps1'), '', (New-Object Text.UTF8Encoding($true)))
        $probeDocPath = Join-Path $identifierProbeRoot 'PROBE.md'
        $previousErrorAction = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'
        try {
            foreach ($scenario in $identifierProbeScenarios) {
                if ($scenario.Encoding -eq 'Unicode') {
                    [IO.File]::WriteAllText($probeDocPath, $scenario.Text, [Text.Encoding]::Unicode)
                } else {
                    [IO.File]::WriteAllText($probeDocPath, $scenario.Text, (New-Object Text.UTF8Encoding($false)))
                }
                $null = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $identifierGuardScript -Root $identifierProbeRoot -ExtraIdentifierHash ($identifierProbeHashes -join ',') 2>&1
                $identifierProbeResults[$scenario.Label] = $LASTEXITCODE
            }
        } finally {
            $ErrorActionPreference = $previousErrorAction
        }
    } finally {
        Remove-Item -LiteralPath $identifierProbeRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
    foreach ($scenario in $identifierProbeScenarios) {
        $probeExitCode = $identifierProbeResults[$scenario.Label]
        Test-BRAVOCondition `
            -Condition ((($probeExitCode -ne 0) -eq $scenario.ExpectViolation) -and $null -ne $probeExitCode) `
            -Name "StaticAnalysis/SiteIdentifierGuard[$($scenario.Label)]" `
            -Failure "ci\Test-BRAVOForbiddenPattern.ps1: сценарій $($scenario.Label) — очікувалось $(if ($scenario.ExpectViolation) { 'порушення (код не 0)' } else { 'чистий прохід (код 0)' }), отримано код $probeExitCode"
    }

} catch { Register-BRAVOSelfTestSectionFault -ErrorRecord $_ } finally { Complete-BRAVOSelfTestSection -Name 'StaticAnalysis/SiteIdentifierGuard' } }
