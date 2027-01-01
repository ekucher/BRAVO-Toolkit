# Звіт сервера до BHub: які файли випущених релізів тут уже застосовано.
#
# GET  <BaseUrl>/api/agent/releases -> релізи цього сервера з незастосованими файлами;
# POST <BaseUrl>/api/agent/report   -> стан кожного файлу.
#
# Модуль лише читає диск: нічого не встановлює, не розпаковує й не видаляє.
# Файл, стан якого не вдалося з'ясувати, у звіт не потрапляє — «немає» і
# «не змогли перевірити» для BHub не одне й те саме.

# Завантажувач конфігурації вмикає StrictMode 2.0 для всього процесу. Тут він
# заданий явно, щоб модуль поводився однаково в завданні, вручну й у тестах.
Set-StrictMode -Version 2.0

$modulesRoot = Split-Path $PSScriptRoot -Parent
foreach ($dependencyName in @('BRAVO.Compatibility', 'BRAVO.Credentials', 'BRAVO.ExitCodes', 'BRAVO.System')) {
    Import-Module -Name (Join-Path $modulesRoot "$dependencyName\$dependencyName.psd1") -ErrorAction Stop
}

# BHub приймає до 1000 рядків і 256 КБ за раз, тому довгий перелік
# надсилається частинами із запасом.
# Повторна частина нічого не змінює, тож обрив посередині безпечний.
$script:BHubReportBatchSize = 200

# Скільки разів усього надсилати запит, на який BHub відповідає 429.
$script:BHubRequestAttempts = 4

function Resolve-BRAVOBHubBaseUrl {
    [CmdletBinding()]
    param([string]$BaseUrl)

    $uri = $null
    if (-not [Uri]::TryCreate(([string]$BaseUrl).Trim(), [UriKind]::Absolute, [ref]$uri) -or
        $uri.Scheme -ne [Uri]::UriSchemeHttps -or
        -not [string]::IsNullOrEmpty($uri.UserInfo + $uri.Query + $uri.Fragment)) {
        # Саме значення не друкується: у ньому міг опинитися логін або токен.
        throw 'bhubSettings.BaseUrl має бути адресою виду https://bhub.example.com, без логіна й параметрів'
    }
    return $uri.AbsoluteUri.TrimEnd('/')
}

function Get-BRAVOBHubErrorResponse {
    # Відповідь сервера є не в кожного винятку: заборонена переадресація,
    # не-JSON чи власний throw її не мають, і звернення до відсутньої
    # властивості під StrictMode саме стало б помилкою.
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][Exception]$Exception)

    $property = $Exception.PSObject.Properties['Response']
    if ($null -eq $property) { return $null }
    return $property.Value
}

function Get-BRAVOBHubErrorStatus {
    # Код HTTP або 0, якщо відповіді не було.
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][Exception]$Exception)

    $response = Get-BRAVOBHubErrorResponse -Exception $Exception
    if ($null -eq $response) { return 0 }
    return [int]$response.StatusCode
}

function Get-BRAVOBHubRetryDelay {
    # Retry-After у секундах, у межах 1-60; без придатного заголовка — 60.
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][Exception]$Exception)

    $seconds = 0
    try {
        $response = Get-BRAVOBHubErrorResponse -Exception $Exception
        $header = [string](@($response.Headers.GetValues('Retry-After'))[0])
        if (-not [int]::TryParse($header, [ref]$seconds)) { return 60 }
    } catch {
        return 60
    }
    return [Math]::Min(60, [Math]::Max(1, $seconds))
}

function Invoke-BRAVOBHubRequest {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][ValidateSet('Get', 'Post')][string]$Method,
        [Parameter(Mandatory = $true)][string]$Uri,
        [Parameter(Mandatory = $true)][Security.SecureString]$Token,
        [string]$Body,
        [Parameter(Mandatory = $true)][int]$TimeoutSeconds
    )

    Enable-BRAVOTls12
    $ProgressPreference = 'SilentlyContinue'
    $requestParameters = @{
        Uri = $Uri
        Method = $Method
        Headers = @{ Authorization = 'Bearer ' + (ConvertFrom-BRAVOSecureSecret -Secret $Token).Trim() }
        TimeoutSec = $TimeoutSeconds
        # Переадресація могла б повести токен на іншу адресу або на http.
        MaximumRedirection = 0
        UseBasicParsing = $true
        ErrorAction = 'Stop'
    }
    if ($Method -eq 'Post') {
        $requestParameters.ContentType = 'application/json; charset=utf-8'
        $requestParameters.Body = [Text.Encoding]::UTF8.GetBytes($Body)
    }
    for ($attempt = 1; ; $attempt++) {
        try {
            $response = Invoke-WebRequest @requestParameters
            break
        } catch {
            # Повторюється лише 429: BHub такий запит не обробляв і сам каже,
            # скільки чекати. Решту помилок повторить наступний запуск.
            if ((Get-BRAVOBHubErrorStatus -Exception $_.Exception) -ne 429 -or
                $attempt -ge $script:BHubRequestAttempts) { throw }
            $delay = Get-BRAVOBHubRetryDelay -Exception $_.Exception
            Write-Host "BHub просить зачекати (429): повтор через $delay с" -ForegroundColor Yellow
            Start-Sleep -Seconds $delay
        }
    }
    # Не $response.Content: без charset у Content-Type Windows PowerShell 5.1
    # декодує JSON як ISO-8859-1 і псує кирилицю в іменах файлів.
    return ([Text.Encoding]::UTF8.GetString($response.RawContentStream.ToArray()) | ConvertFrom-Json)
}

function Get-BRAVOBHubServerLabel {
    # Код і назва сервера, якому BHub видав токен: за ними в журналі видно
    # токен, переплутаний між серверами. Старіший BHub коду не передає.
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)]$Response)

    $values = @{ code = ''; name = '' }
    $server = $Response.PSObject.Properties['server']
    if ($null -ne $server -and $null -ne $server.Value) {
        foreach ($key in @($values.Keys)) {
            $property = $server.Value.PSObject.Properties[$key]
            if ($null -ne $property) { $values[$key] = ([string]$property.Value).Trim() }
        }
    }
    if ($values.code -eq '') { return "'$($values.name)' (код не передано)" }
    return "$($values.code) '$($values.name)'"
}

function Resolve-BRAVOBHubSearchRoots {
    # Модель — каталог із bravo.ini ([model] MODEL). Каталог інсталяції
    # (LIMS або VETOFFICE) — батько каталогу моделі (те саме правило, що для
    # BAZA_APP у Discovery) і каталог служби BRAVO; UPGRADE лежить у ньому.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$DiscoveryResult,
        [string[]]$UpgradeDirectories
    )

    $modelRoot = [string]$DiscoveryResult.MODEL_SOURCE
    $installationRoots = @(
        if (-not [string]::IsNullOrWhiteSpace($modelRoot)) { Split-Path -Path $modelRoot -Parent }
        [string]$DiscoveryResult.BRAVO_ROOT
    ) | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Sort-Object -Unique

    $existing = { -not [string]::IsNullOrWhiteSpace($_) -and (Test-Path -LiteralPath $_ -PathType Container) }
    # Явно вказаний каталог не відсіюється, навіть якщо його немає: помилка в
    # налаштуванні має дати попередження, а не тихе «файлів немає».
    $upgradeRoots = @($UpgradeDirectories | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    if ($upgradeRoots.Count -eq 0) {
        $upgradeRoots = @($installationRoots | ForEach-Object { Join-Path $_ 'UPGRADE' } | Where-Object $existing)
    }

    return [pscustomobject]@{
        ModelRoot = @($modelRoot | Where-Object $existing) | Select-Object -First 1
        InstallationRoots = @($installationRoots | Where-Object $existing)
        UpgradeDirectories = $upgradeRoots
    }
}

function Resolve-BRAVOBHubFileFolder {
    # Папка файлу відносно каталогу інсталяції: '' — її корінь, 'Model\...' —
    # модель, $null — не визначено. BHub передає її двома способами: path
    # («DANIO\Model\...», DANIO — каталог інсталяції) для шаблонів Excel і Word,
    # relDir («Model/#/Form») для решти файлів, зокрема .frm.
    [CmdletBinding()]
    param($Path, $RelDir)

    if ([string]::IsNullOrWhiteSpace($Path)) {
        if ($null -eq $RelDir) { return $null }
        $segments = @([string]$RelDir -split '[\\/]' | Where-Object { $_ -ne '' })
    } else {
        $segments = @([string]$Path -split '[\\/]' | Where-Object { $_ -ne '' })
        if ($segments.Count -lt 2 -or $segments[0] -ne 'DANIO' -or $segments[1] -ne 'Model') {
            throw "місце файлу не в DANIO\Model: $Path"
        }
        $segments = @($segments | Select-Object -Skip 1)
    }
    if (@($segments | Where-Object { -not (Test-BRAVOBHubPathSegment -Name $_) }).Count -gt 0) {
        throw "недопустиме місце файлу: $Path$RelDir"
    }
    return ($segments -join '\')
}

function Test-BRAVOBHubPathSegment {
    # Імена приходять із мережі, а завдання працює від SYSTEM: шлях не має
    # вийти за каталог моделі чи UPGRADE. Крапка чи пробіл у кінці заборонені,
    # бо Windows їх відкидає (і так само відсіюються «.» та «..»).
    [CmdletBinding()]
    param([string]$Name)

    return ($Name -match '^[^\\/:*?"<>|\x00-\x1f]*[^\\/:*?"<>|\x00-\x1f. ]\z')
}

function Open-BRAVOBHubFile {
    # Файли моделі може тримати відкритими сама BRAVO; Get-FileHash у такому
    # разі падає, бо не дозволяє іншим процесам запис.
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$Path)

    return [IO.File]::Open($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]'ReadWrite, Delete')
}

function Get-BRAVOBHubStreamHash {
    # Читає не більше заявленої довжини: розмір у заголовку zip може бути
    # неправдивим, і такий запис розпаковувався б без кінця.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][IO.Stream]$Stream,
        [Parameter(Mandatory = $true)][long]$Length
    )

    $buffer = New-Object byte[] 1048576
    $remaining = $Length
    $hasher = [Security.Cryptography.SHA256]::Create()
    try {
        while ($remaining -gt 0) {
            $read = $Stream.Read($buffer, 0, [int][Math]::Min($buffer.Length, $remaining))
            if ($read -eq 0) { break }
            [void]$hasher.TransformBlock($buffer, 0, $read, $buffer, 0)
            $remaining -= $read
        }
        if ($remaining -ne 0 -or $Stream.ReadByte() -ne -1) {
            throw "вміст не відповідає заявленій довжині ($Length байт)"
        }
        [void]$hasher.TransformFinalBlock($buffer, 0, 0)
        return [BitConverter]::ToString($hasher.Hash).Replace('-', '')
    } finally {
        $hasher.Dispose()
    }
}

function Test-BRAVOBHubFileExists {
    # [IO.File]::Exists повертає $false і тоді, коли до файлу немає доступу, а
    # такий файл не можна назвати відсутнім. Тут $false — файлу справді немає,
    # решта помилок іде викликачу.
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$Path)

    try {
        return (([IO.File]::GetAttributes($Path) -band [IO.FileAttributes]::Directory) -eq 0)
    } catch [IO.FileNotFoundException], [IO.DirectoryNotFoundException] {
        return $false
    }
}

function Test-BRAVOBHubFileContent {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)]$File
    )

    $stream = Open-BRAVOBHubFile -Path $Path
    try {
        return ($stream.Length -eq $File.Size -and (Get-BRAVOBHubStreamHash -Stream $stream -Length $File.Size) -eq $File.Sha256)
    } finally {
        $stream.Dispose()
    }
}

function Get-BRAVOBHubArchiveIndex {
    # SHA-256 вмісту zip-архівів UPGRADE -> дата найранішого архіву. Записи
    # порівнюються за вмістом, а не за іменем: кирилицю в іменах різні
    # архіватори кодують по-різному. На диск нічого не розпаковується.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string[]]$Directories,
        [Parameter(Mandatory = $true)][long[]]$Sizes
    )

    Add-Type -AssemblyName System.IO.Compression
    $dates = @{}
    $problems = New-Object System.Collections.Generic.List[string]
    foreach ($directory in $Directories) {
        $archives = @()
        try {
            $archives = @(Get-ChildItem -LiteralPath $directory -File -Force -ErrorAction Stop |
                Where-Object { $_.Extension -eq '.zip' })
        } catch {
            $problems.Add("${directory}: $($_.Exception.Message)")
        }
        foreach ($archive in $archives) {
            $stream = $null
            $zip = $null
            try {
                $stream = Open-BRAVOBHubFile -Path $archive.FullName
                $zip = New-Object System.IO.Compression.ZipArchive($stream, [IO.Compression.ZipArchiveMode]::Read)
                foreach ($entry in $zip.Entries) {
                    if ($entry.Length -eq 0 -or $Sizes -notcontains $entry.Length) { continue }
                    $entryStream = $entry.Open()
                    try {
                        $hash = Get-BRAVOBHubStreamHash -Stream $entryStream -Length $entry.Length
                    } finally {
                        $entryStream.Dispose()
                    }
                    if (-not $dates.ContainsKey($hash) -or $archive.LastWriteTimeUtc -lt $dates[$hash]) {
                        $dates[$hash] = $archive.LastWriteTimeUtc
                    }
                }
            } catch {
                $problems.Add("$($archive.FullName): $($_.Exception.Message)")
            } finally {
                if ($null -ne $zip) { $zip.Dispose() }
                if ($null -ne $stream) { $stream.Dispose() }
            }
        }
    }
    return [pscustomobject]@{ Dates = $dates; Problems = $problems.ToArray() }
}

function Set-BRAVOBHubUpgradeState {
    # .def/.dsl: файл копіюють в UPGRADE, після успішного встановлення пакують
    # у zip і видаляють. Тож сам файл — ще не встановлено (навіть якщо поруч є
    # старий архів), лише архів — встановлено.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][object[]]$Files,
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][string[]]$Directories
    )

    if ($Files.Count -eq 0) { return }
    if ($Directories.Count -eq 0) {
        foreach ($file in $Files) { $file.Problem = 'не знайдено каталог UPGRADE' }
        return
    }

    # Спершу самі файли, потім архіви: файл, який саме зараз пакують, інакше
    # не знайшовся б ні там, ні там.
    foreach ($file in $Files) {
        try {
            foreach ($directory in $Directories) {
                $path = Join-Path $directory $file.Name
                if (-not (Test-BRAVOBHubFileExists -Path $path)) { continue }
                if (Test-BRAVOBHubFileContent -Path $path -File $file) {
                    $file.State = 'pending'
                    break
                }
                $file.State = 'differs'
            }
        } catch {
            $file.Problem = "не вдалося прочитати файл: $($_.Exception.Message)"
        }
    }

    $remaining = @($Files | Where-Object { $_.State -ne 'pending' -and $null -eq $_.Problem })
    if ($remaining.Count -eq 0) { return }
    $archiveIndex = Get-BRAVOBHubArchiveIndex -Directories $Directories -Sizes @($remaining | ForEach-Object { $_.Size })
    foreach ($file in $remaining) {
        if ($archiveIndex.Dates.ContainsKey($file.Sha256)) {
            $file.State = 'applied'
            $file.AppliedAt = $archiveIndex.Dates[$file.Sha256]
        } elseif ($archiveIndex.Problems.Count -gt 0) {
            $file.Problem = "не вдалося прочитати архіви UPGRADE: $($archiveIndex.Problems -join '; ')"
        } elseif ($null -eq $file.State) {
            $file.State = 'absent'
        }
    }
}

function Find-BRAVOBHubFilesByName {
    # Файли без визначеної папки: у всьому дереві моделі та в корені
    # інсталяції (туди кладуть DLL і classes.zip). Ім'я -> знайдені шляхи.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string[]]$Names,
        [Parameter(Mandatory = $true)]$SearchRoots
    )

    if ([string]::IsNullOrWhiteSpace($SearchRoots.ModelRoot)) { throw 'не знайдено каталог моделі' }
    $found = @{}
    foreach ($name in $Names) { $found[$name] = New-Object System.Collections.Generic.List[string] }
    foreach ($root in $SearchRoots.InstallationRoots) {
        foreach ($name in @($found.Keys)) {
            $path = Join-Path $root $name
            if (Test-BRAVOBHubFileExists -Path $path) { $found[$name].Add($path) }
        }
    }
    Get-ChildItem -LiteralPath $SearchRoots.ModelRoot -Recurse -File -Force -ErrorAction Stop | ForEach-Object {
        if ($found.ContainsKey($_.Name)) { $found[$_.Name].Add($_.FullName) }
    }
    return $found
}

function Set-BRAVOBHubModelState {
    # Форми, звіти та решта файлів: застосовано — коли на місці лежить саме
    # цей вміст. Дата застосування невідома, тому не передається.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][object[]]$Files,
        [Parameter(Mandatory = $true)]$SearchRoots
    )

    $byName = New-Object System.Collections.Generic.List[object]
    foreach ($file in $Files) {
        try {
            $folder = Resolve-BRAVOBHubFileFolder -Path $file.Path -RelDir $file.RelDir
            if ($null -eq $folder) {
                $byName.Add($file)
                continue
            }
            $directories = if ($folder -match '^Model(\\|$)') {
                # Каталог моделі — з bravo.ini, хоч би як він звався.
                if ([string]::IsNullOrWhiteSpace($SearchRoots.ModelRoot)) { throw 'не знайдено каталог моделі' }
                Join-Path $SearchRoots.ModelRoot $folder.Substring(5)
            } else {
                if ($SearchRoots.InstallationRoots.Count -eq 0) { throw 'не знайдено каталог інсталяції' }
                $SearchRoots.InstallationRoots | ForEach-Object { Join-Path $_ $folder }
            }
            $file.Candidates = @($directories | ForEach-Object { Join-Path $_ $file.Name } |
                Where-Object { Test-BRAVOBHubFileExists -Path $_ })
            # Сама Model без підпапки — це й типове місце, коли підпапку в
            # BHub не уточнили, тож файл може лежати глибше.
            if ($file.Candidates.Count -eq 0 -and $folder -eq 'Model') { $byName.Add($file) }
        } catch {
            $file.Problem = $_.Exception.Message
        }
    }

    if ($byName.Count -gt 0) {
        try {
            $found = Find-BRAVOBHubFilesByName -Names @($byName | ForEach-Object { $_.Name }) -SearchRoots $SearchRoots
            foreach ($file in $byName) { $file.Candidates = $found[$file.Name].ToArray() }
        } catch {
            foreach ($file in $byName) { $file.Problem = "не вдалося переглянути каталог моделі: $($_.Exception.Message)" }
        }
    }

    foreach ($file in @($Files | Where-Object { $null -eq $_.Problem })) {
        try {
            # Кілька однойменних файлів — застосовано, лише коли всі вони нові:
            # котрий із них мав замінити реліз, звідси не видно.
            $matching = @($file.Candidates | Where-Object { Test-BRAVOBHubFileContent -Path $_ -File $file })
            $file.State = if ($file.Candidates.Count -eq 0) {
                'absent'
            } elseif ($matching.Count -eq $file.Candidates.Count) {
                'applied'
            } else {
                'differs'
            }
        } catch {
            $file.Problem = "не вдалося прочитати файл: $($_.Exception.Message)"
        }
    }
}

function Get-BRAVOBHubField {
    # Під StrictMode звернення до відсутнього поля відповіді BHub зупинило б
    # увесь звіт; тут відсутнє поле — $null.
    [CmdletBinding()]
    param($InputObject, [Parameter(Mandatory = $true)][string]$Name)

    if ($null -eq $InputObject) { return $null }
    $property = $InputObject.PSObject.Properties[$Name]
    if ($null -eq $property) { return $null }
    return $property.Value
}

function Test-BRAVOBHubRestoreActive {
    # Відновлення на місці перейменовує каталог моделі, а відкритий звітом файл
    # цьому завадив би. Копії й обслуговування читанню не заважають, тому
    # рахується лише DataRestore. Метадані лишаються у файлі й після операції:
    # операція триває доти, доки власник тримає файл відкритим для запису.
    [CmdletBinding()]
    param([string]$LockPath)

    if ([string]::IsNullOrWhiteSpace($LockPath) -or -not (Test-Path -LiteralPath $LockPath -PathType Leaf)) { return $false }
    $holder = Read-BRAVOOperationLockHolder -Path $LockPath
    if ($null -eq $holder -or [string]$holder.Operation -ne 'DataRestore') { return $false }
    try {
        $stream = [IO.File]::Open($LockPath, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::Read)
        $stream.Dispose()
        return $false
    } catch {
        return $true
    }
}

function Get-BRAVOBHubFileStates {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][object[]]$Releases,
        [Parameter(Mandatory = $true)]$SearchRoots
    )

    $files = @(foreach ($release in $Releases) {
        foreach ($releaseFile in @(Get-BRAVOBHubField $release 'files' | Where-Object { $null -ne $_ })) {
            $size = 0L
            $sizeKnown = [long]::TryParse([string](Get-BRAVOBHubField $releaseFile 'size'), [ref]$size)
            $file = [pscustomobject]@{
                ReleaseId = Get-BRAVOBHubField $release 'id'
                Version = [string](Get-BRAVOBHubField $release 'version')
                FileId = Get-BRAVOBHubField $releaseFile 'id'
                Name = [string](Get-BRAVOBHubField $releaseFile 'name')
                Path = Get-BRAVOBHubField $releaseFile 'path'
                RelDir = Get-BRAVOBHubField $releaseFile 'relDir'
                Size = $size
                Sha256 = ([string](Get-BRAVOBHubField $releaseFile 'sha256')).ToUpperInvariant()
                Candidates = @()
                State = $null
                AppliedAt = $null
                Problem = $null
            }
            if (-not (Test-BRAVOBHubPathSegment -Name $file.Name) -or $file.Sha256 -notmatch '^[0-9A-F]{64}$') {
                $file.Problem = 'BHub передав некоректне ім''я або SHA-256 файлу'
            } elseif (-not $sizeKnown -or $null -eq $file.ReleaseId -or $null -eq $file.FileId) {
                $file.Problem = 'BHub не передав розміру файлу або номера файлу чи релізу'
            }
            $file
        }
    })

    $valid = @($files | Where-Object { $null -eq $_.Problem })
    Set-BRAVOBHubUpgradeState `
        -Files @($valid | Where-Object { $_.Name -match '\.(def|dsl)$' }) `
        -Directories $SearchRoots.UpgradeDirectories
    Set-BRAVOBHubModelState `
        -Files @($valid | Where-Object { $_.Name -notmatch '\.(def|dsl)$' }) `
        -SearchRoots $SearchRoots
    return $files
}

function ConvertTo-BRAVOBHubReportBody {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][object[]]$Files,
        [string]$ToolkitVersion
    )

    $results = @(foreach ($file in $Files) {
        $row = [ordered]@{ releaseId = $file.ReleaseId; fileId = $file.FileId; state = $file.State }
        if ($null -ne $file.AppliedAt) {
            $row.appliedAt = $file.AppliedAt.ToString("yyyy-MM-dd'T'HH:mm:ss'Z'", [Globalization.CultureInfo]::InvariantCulture)
        }
        $row
    })
    return ([ordered]@{ toolkitVersion = $ToolkitVersion; results = $results } | ConvertTo-Json -Depth 4 -Compress)
}

function Invoke-BRAVOBHubReport {
    # Повертає код завершення за контрактом BRAVO.ExitCodes.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][hashtable]$Settings,
        [Parameter(Mandatory = $true)]$DiscoveryResult,
        [Parameter(Mandatory = $true)][string]$TokenTarget,
        [string]$ToolkitVersion,

        # Спільний файл блокування операцій (operationLockSettings.Path).
        [string]$OperationLockPath,

        # Показати стан файлів, але звіт не надсилати.
        [switch]$PreviewOnly
    )

    if (-not $Settings['Enabled']) {
        Write-Host 'Звіт у BHub вимкнено (bhubSettings.Enabled = $false).'
        return (Resolve-BRAVOExitCode)
    }

    try {
        $baseUrl = Resolve-BRAVOBHubBaseUrl -BaseUrl ([string]$Settings['BaseUrl'])
        $timeoutSeconds = 0
        if (-not [int]::TryParse([string]$Settings['RequestTimeoutSeconds'], [ref]$timeoutSeconds) -or
            $timeoutSeconds -lt 1 -or $timeoutSeconds -gt 600) {
            throw 'bhubSettings.RequestTimeoutSeconds має бути цілим числом у межах 1..600'
        }
    } catch {
        Write-Host "ПОМИЛКА конфігурації: $($_.Exception.Message)" -ForegroundColor Red
        return (Resolve-BRAVOExitCode -InvalidConfiguration)
    }

    $token = $null
    try {
        $token = Get-BRAVOCredentialSecureSecret -Target $TokenTarget
    } catch {
        Write-Host "ПОМИЛКА читання Credential Manager: $($_.Exception.Message)" -ForegroundColor Red
    }
    if ($null -eq $token -or $token.Length -eq 0) {
        Write-Host "Немає токена BHub: запис '$TokenTarget' недоступний для поточного облікового запису" -ForegroundColor Red
        return (Resolve-BRAVOExitCode -CredentialsUnavailable)
    }

    try {
        $response = Invoke-BRAVOBHubRequest -Method Get -Uri "$baseUrl/api/agent/releases" `
            -Token $token -TimeoutSeconds $timeoutSeconds
        if ($null -eq $response -or $null -eq $response.PSObject.Properties['releases']) {
            throw 'неочікувана відповідь: немає переліку releases'
        }
        $releases = @($response.releases | Where-Object { $null -ne $_ })
        Write-Host "BHub: сервер $(Get-BRAVOBHubServerLabel -Response $response), релізів із незастосованими файлами: $($releases.Count)"

        if (Test-BRAVOBHubRestoreActive -LockPath $OperationLockPath) {
            Write-Host 'Триває відновлення даних (BRAVO_DATA_RESTORE): файли не перевіряються, звіт надішле наступний запуск.' -ForegroundColor Yellow
            return (Resolve-BRAVOExitCode -LockBusy)
        }
        $searchRoots = Resolve-BRAVOBHubSearchRoots -DiscoveryResult $DiscoveryResult `
            -UpgradeDirectories $Settings['UpgradeDirectories']
        Write-Host "Модель: $($searchRoots.ModelRoot)"
        Write-Host "UPGRADE: $($searchRoots.UpgradeDirectories -join '; ')"
        $files = @(Get-BRAVOBHubFileStates -Releases $releases -SearchRoots $searchRoots)
        $known = @($files | Where-Object { $null -eq $_.Problem })
        $unknown = @($files | Where-Object { $null -ne $_.Problem })
        foreach ($file in $known) {
            Write-Host ('  [{0}] {1}: {2}' -f $file.State, $file.Version, $file.Name)
        }
        foreach ($group in @($unknown | Group-Object -Property Problem)) {
            Write-Host ('УВАГА: {0}. Не перевірено: {1}' -f $group.Name, (@($group.Group | ForEach-Object { $_.Name }) -join ', ')) -ForegroundColor Yellow
        }

        if ($PreviewOnly) {
            Write-Host 'Перегляд: звіт не надіслано.'
        } else {
            # Незараховані рядки — не помилка: BHub ігнорує, наприклад, класи й
            # DLL, яким у релізі ще не вказали дату; наступний звіт їх зарахує.
            # Порожній звіт теж надсилається: за ним BHub знає, що сервер на зв'язку.
            $accepted = 0
            $ignored = 0
            $offset = 0
            $batchSize = $script:BHubReportBatchSize
            do {
                $batch = @($known | Select-Object -Skip $offset -First $batchSize)
                try {
                    $answer = Invoke-BRAVOBHubRequest -Method Post -Uri "$baseUrl/api/agent/report" `
                        -Token $token -TimeoutSeconds $timeoutSeconds `
                        -Body (ConvertTo-BRAVOBHubReportBody -Files $batch -ToolkitVersion $ToolkitVersion)
                } catch {
                    # 413 — завелика частина: той самий запит відхилять знову,
                    # тож ці самі файли йдуть меншими частинами.
                    if ((Get-BRAVOBHubErrorStatus -Exception $_.Exception) -ne 413 -or $batch.Count -lt 2) { throw }
                    $batchSize = [int][Math]::Ceiling($batch.Count / 2)
                    continue
                }
                $accepted += [int](Get-BRAVOBHubField $answer 'accepted')
                $ignored += [int](Get-BRAVOBHubField $answer 'ignored')
                $offset += $batch.Count
            } while ($offset -lt $known.Count)
            Write-Host "Звіт надіслано: файлів $($known.Count), прийнято $accepted, не зараховано $ignored." -ForegroundColor Green
        }
        return (Resolve-BRAVOExitCode -HasWarnings:($unknown.Count -gt 0))
    } catch {
        if ((Get-BRAVOBHubErrorStatus -Exception $_.Exception) -eq 401) {
            Write-Host 'BHub не прийняв токен (401): його відкликано, або сервер чи облік вимкнено в BHub' -ForegroundColor Red
            return (Resolve-BRAVOExitCode -CredentialsUnavailable)
        }
        Write-Host "ПОМИЛКА звіту у BHub: $($_.Exception.Message)" -ForegroundColor Red
        return (Resolve-BRAVOExitCode -BHubFailed)
    }
}

Export-ModuleMember -Function 'Invoke-BRAVOBHubReport'
