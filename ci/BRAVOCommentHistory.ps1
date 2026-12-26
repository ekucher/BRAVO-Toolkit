function Get-BRAVOCommentHistoryLine {
    <#
        Рядки коментарів PowerShell-тексту, що називають номер PR:
        { Line; Text }. Історію змін зберігає git, а коментар пояснює причину.

        Перевіряються токени Comment, а не весь текст: рядковий літерал чи
        повідомлення не рахується. Посилання на issue ('#123' без слова PR)
        дозволене: воно може пояснювати обхід, що чекає на виправлення.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][AllowEmptyString()][string]$Text)

    $tokens = $null
    $parseErrors = $null
    $null = [Management.Automation.Language.Parser]::ParseInput($Text.TrimStart([char]0xFEFF), [ref]$tokens, [ref]$parseErrors)
    $pattern = '(?i)\bPRs?\s*[#№]\s*\d+|\bPRs?\s+\d{2,}|\bpull request\s*[#№]?\s*\d+|/pull/\d+'
    foreach ($token in @($tokens | Where-Object { $_.Kind -eq 'Comment' -and $_.Text -match $pattern })) {
        $number = $token.Extent.StartLineNumber
        foreach ($line in [regex]::Split($token.Text, '\r\n|\n|\r')) {
            if ($line -match $pattern) { [pscustomobject]@{ Line = $number; Text = $line.Trim() } }
            $number++
        }
    }
}

function Get-BRAVONewCommentHistoryLine {
    <#
        Лише НОВІ згадки: рядок, який уже був у базі будь-якого зі змінених
        файлів, проходить (зокрема перенесений разом із кодом). Кожна згадка
        бази покриває одну поточну, тож копія рахується новою.
        Base і Current - hashtable 'відносний шлях' -> текст файлу.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][hashtable]$Base,
        [Parameter(Mandatory = $true)][hashtable]$Current
    )

    $known = New-Object 'System.Collections.Generic.Dictionary[string,int]' ([StringComparer]::Ordinal)
    foreach ($path in $Base.Keys) {
        foreach ($entry in @(Get-BRAVOCommentHistoryLine -Text $Base[$path])) {
            $count = 0
            $null = $known.TryGetValue($entry.Text, [ref]$count)
            $known[$entry.Text] = $count + 1
        }
    }
    foreach ($path in @($Current.Keys | Sort-Object)) {
        foreach ($entry in @(Get-BRAVOCommentHistoryLine -Text $Current[$path])) {
            $count = 0
            if ($known.TryGetValue($entry.Text, [ref]$count) -and $count -gt 0) {
                $known[$entry.Text] = $count - 1
                continue
            }
            [pscustomobject]@{ Path = $path; Line = $entry.Line; Text = $entry.Text }
        }
    }
}
