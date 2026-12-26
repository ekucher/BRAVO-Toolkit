function Get-BRAVOCodeSizeLimit {
    <#
        Єдине місце порогів розміру коду. FunctionCodeLines рахується без
        порожніх рядків і коментарів; FileLines, ModuleReviewLines і
        RootReviewLines - усі рядки файлу, як у docs\engineering\architecture.md.
    #>
    [CmdletBinding()]
    param()
    return [pscustomobject]@{
        FunctionCodeLines = 100
        FileLines         = 1000
        ModuleReviewLines = 800
        RootReviewLines   = 350
    }
}

function Test-BRAVOCodeSizeScope {
    <#
        Чи є шлях production-кодом, на який діють пороги. Тести, ci\ і Tools\
        не входять: довгий перелік сценаріїв там не є ознакою складності.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$RelativePath)

    $path = $RelativePath.Replace('/', '\')
    if ($path -notmatch '\.(ps1|psm1)$') { return $false }
    return ($path -notmatch '^(selftest|ci|Tools)\\' -and
        $path -notmatch '^BRAVO_SELF_TEST\.ps1$' -and
        $path -notmatch 'MATRIX_?TEST')
}

function Measure-BRAVOCodeSize {
    <#
        Розмір PowerShell-тексту за AST і токенами: { TotalLines; CodeLines;
        Functions = @({ Name; CodeLines; StartLine }) }. Рядок рахується, якщо на
        ньому є бодай один токен, крім коментаря й переносу. Текст, що не
        розбирається, - помилка, а не нульовий розмір. Розмір функції не включає
        вкладених у неї функцій.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][AllowEmptyString()][string]$Text)

    $source = $Text.TrimStart([char]0xFEFF)
    $tokens = $null
    $parseErrors = $null
    $ast = [Management.Automation.Language.Parser]::ParseInput($source, [ref]$tokens, [ref]$parseErrors)
    if (@($parseErrors).Count -gt 0) {
        throw ('PowerShell-текст не розбирається: ' + $parseErrors[0].Message)
    }

    $lines = [regex]::Split($source, '\r\n|\n|\r')
    $totalLines = $lines.Length
    if ($lines[$totalLines - 1].Length -eq 0) { $totalLines-- }

    $isCode = New-Object 'bool[]' ($lines.Length + 2)
    foreach ($token in $tokens) {
        if ($token.Kind -in @('NewLine', 'Comment', 'LineContinuation', 'EndOfInput')) { continue }
        for ($number = $token.Extent.StartLineNumber; $number -le $token.Extent.EndLineNumber; $number++) {
            # Порожній рядок усередині here-string кодом не рахується.
            if ($lines[$number - 1].Trim().Length -gt 0) { $isCode[$number] = $true }
        }
    }
    # Накопичувальна сума: розмір будь-якого діапазону - різниця двох елементів.
    $codeUpTo = New-Object 'int[]' ($lines.Length + 2)
    for ($number = 1; $number -le $lines.Length; $number++) {
        $codeUpTo[$number] = $codeUpTo[$number - 1] + [int]$isCode[$number]
    }

    $definitions = @($ast.FindAll({ param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst] }, $true))
    # Вкладена функція має власний розмір і до зовнішньої не додається: інакше
    # Invoke-BRAVOMaintenance, що містить майже весь файл, росла б від кожної зміни.
    $ownLines = @{}
    foreach ($definition in $definitions) {
        $span = $codeUpTo[$definition.Extent.EndLineNumber] - $codeUpTo[$definition.Extent.StartLineNumber - 1]
        $ownLines[$definition] = [int]$ownLines[$definition] + $span
        $outer = $definition.Parent
        while ($null -ne $outer -and $outer -isnot [Management.Automation.Language.FunctionDefinitionAst]) { $outer = $outer.Parent }
        if ($null -ne $outer) { $ownLines[$outer] = [int]$ownLines[$outer] - $span }
    }
    $functions = @(foreach ($definition in $definitions) {
        [pscustomobject]@{
            Name      = $definition.Name
            CodeLines = $ownLines[$definition]
            StartLine = $definition.Extent.StartLineNumber
        }
    })
    return [pscustomobject]@{
        TotalLines = $totalLines
        CodeLines  = $codeUpTo[$lines.Length]
        Functions  = $functions
    }
}

function ConvertFrom-BRAVOCodeSizeException {
    <#
        Розбирає ci\CODE_SIZE_EXCEPTIONS.json. Виняток без причини, шляху чи
        додатної межі - помилка: мовчазного послаблення порогу немає.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$Json)

    $document = ConvertFrom-Json -InputObject $Json
    if ($null -eq $document.PSObject.Properties['exceptions']) { throw 'у файлі винятків немає поля exceptions' }
    foreach ($entry in @($document.exceptions)) {
        if ($null -eq $entry) { continue }
        foreach ($field in @('path', 'function', 'maxCodeLines', 'reason')) {
            if ($null -eq $entry.PSObject.Properties[$field]) { throw "виняток без поля $field" }
        }
        $maximum = 0
        if ([string]::IsNullOrWhiteSpace($entry.path) -or [string]::IsNullOrWhiteSpace($entry.reason) -or
            -not [int]::TryParse([string]$entry.maxCodeLines, [ref]$maximum) -or $maximum -le 0) {
            throw "виняток '$($entry.path)' мусить мати path, reason і додатне maxCodeLines"
        }
        [pscustomobject]@{
            Path         = ([string]$entry.path).Replace('/', '\')
            Function     = [string]$entry.function
            MaxCodeLines = $maximum
        }
    }
}

function Get-BRAVOFunctionSizeBaseline {
    # Розмір функції в базі: той самий файл, інакше - файл, з якого її перенесено
    # (у поточному стані її там уже немає). 0 - нова функція.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$Name,
        [Parameter(Mandatory = $true)][hashtable]$Base,
        [Parameter(Mandatory = $true)][hashtable]$Current
    )

    $largest = 0
    foreach ($basePath in $Base.Keys) {
        if ($basePath -ne $Path -and $Current.ContainsKey($basePath) -and
            @($Current[$basePath].Functions | Where-Object { $_.Name -eq $Name }).Count -gt 0) { continue }
        foreach ($function in @($Base[$basePath].Functions | Where-Object { $_.Name -eq $Name })) {
            if ($basePath -eq $Path) { return $function.CodeLines }
            $largest = [Math]::Max($largest, $function.CodeLines)
        }
    }
    return $largest
}

function Get-BRAVOFileSizeFinding {
    # Знахідка для файлу загалом або $null.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)]$Size,
        [Parameter()][AllowNull()]$BaseSize
    )

    $limit = Get-BRAVOCodeSizeLimit
    $baseTotal = 0
    $baseCode = 0
    if ($null -ne $BaseSize) {
        $baseTotal = $BaseSize.TotalLines
        $baseCode = $BaseSize.CodeLines
    }
    if ($Size.TotalLines -gt $limit.FileLines) {
        if ($baseTotal -le $limit.FileLines) {
            return [pscustomobject]@{
                Level = 'Error'; Code = 'FILE_OVER_LIMIT'; Path = $Path; Function = ''; Line = 1; CodeLines = $Size.CodeLines
                Message = "файл має $($Size.TotalLines) рядків (було $baseTotal), межа $($limit.FileLines)"
            }
        }
        if ($Size.CodeLines -gt $baseCode) {
            return [pscustomobject]@{
                Level = 'Error'; Code = 'LARGE_FILE_GREW'; Path = $Path; Function = ''; Line = 1; CodeLines = $Size.CodeLines
                Message = "завеликий файл виріс: $baseCode -> $($Size.CodeLines) рядків коду"
            }
        }
        return $null
    }
    $review = if ($Path.Contains('\')) { $limit.ModuleReviewLines } else { $limit.RootReviewLines }
    if ($Size.TotalLines -gt $review -and $Size.CodeLines -gt $baseCode) {
        return [pscustomobject]@{
            Level = 'Warning'; Code = 'FILE_NEEDS_REVIEW'; Path = $Path; Function = ''; Line = 1; CodeLines = $Size.CodeLines
            Message = "файл має $($Size.TotalLines) рядків, поріг перегляду $review`: чи не кілька тут відповідальностей?"
        }
    }
    return $null
}

function Compare-BRAVOCodeSize {
    <#
        Порівнює розміри змінених файлів з базою. Base і Current - hashtable
        'відносний шлях' -> результат Measure-BRAVOCodeSize. Блокується лише те,
        що стало гіршим: наявний завеликий код проходить, доки не росте.
        Повертає знахідки { Level; Code; Path; Function; Line; CodeLines; Message }.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][hashtable]$Base,
        [Parameter(Mandatory = $true)][hashtable]$Current,
        [Parameter()][AllowEmptyCollection()][object[]]$Exception = @()
    )

    $limit = (Get-BRAVOCodeSizeLimit).FunctionCodeLines
    $findings = @(foreach ($path in @($Current.Keys | Sort-Object)) {
        $baseFile = $Base[$path]
        if ($null -eq $baseFile) {
            # Перенесений файл: у базі те саме ім'я в іншому каталозі, якого вже немає.
            $movedFrom = @($Base.Keys | Where-Object {
                -not $Current.ContainsKey($_) -and (Split-Path -Leaf $_) -eq (Split-Path -Leaf $path) })
            if ($movedFrom.Count -eq 1) { $baseFile = $Base[$movedFrom[0]] }
        }
        Get-BRAVOFileSizeFinding -Path $path -Size $Current[$path] -BaseSize $baseFile

        foreach ($function in @($Current[$path].Functions | Where-Object { $_.CodeLines -gt $limit })) {
            $before = Get-BRAVOFunctionSizeBaseline -Path $path -Name $function.Name -Base $Base -Current $Current
            if ($function.CodeLines -le $before) { continue }
            [pscustomobject]@{
                Level = 'Error'
                Code = $(if ($before -gt $limit) { 'LARGE_FUNCTION_GREW' } else { 'FUNCTION_OVER_LIMIT' })
                Path = $path; Function = $function.Name; Line = $function.StartLine; CodeLines = $function.CodeLines
                Message = "функція $($function.Name): $($function.CodeLines) рядків коду (було $before), межа $limit"
            }
        }
    })
    foreach ($finding in @($findings | Where-Object { $null -ne $_ })) {
        $allowed = @($Exception | Where-Object {
            $_.Path -eq $finding.Path -and $_.Function -eq $finding.Function -and $finding.CodeLines -le $_.MaxCodeLines })
        if ($finding.Level -eq 'Error' -and $allowed.Count -gt 0) { $finding.Level = 'Excepted' }
        $finding
    }
}
