# Автоматичний Discovery джерел BRAVO: визначення BRAVO_ROOT/WEB_ROOT і
# джерел MODEL/BLOG/BRAVOEXCH/BAZA_APP/BAZA_WWW/BACKUP_ROOT за встановленими
# Windows-службами та активним bravo.ini, з повним ручним перевизначенням
# через BRAVO.config.
#
# BRAVO_ROOT — каталог встановлення служби BRAVO (де лежить bravo.exe); він же
# EffectiveLIMSRoot при AUTO-визначенні (Resolve-BRAVOEffectiveLimsRoot).
# Не плутати з RuntimeRoot (BRAVO.config) — каталогом самого комплекту
# скриптів (де лежать Tools\/modules\/TOOLS_MANIFEST.json, завжди поруч зі
# скриптом, ніколи не через Discovery), із SystemLogRoot (каталог системних
# журналів) і з BackupRoot (куди зберігаються самі архіви). Усі чотири —
# окремі поняття, які легко сплутати через спільне слово "ARCHIV"/"архів".
#
# Мінімальна підтримувана версія: Windows PowerShell 3.0.
#
# Явна залежність від BRAVO.Compatibility (Get-BRAVOWmiInstance): кожен
# PowerShell-модуль має власний session state, тому імпорт Compatibility
# кудись ІНШИМ модулем/скриптом (наприклад, BRAVO.Health.Runtime.ps1 перед
# Import-BravoConfiguration) не робить її функції видимими тут — це підтвердив
# живий прогін BRAVO_HEALTH.ps1: Get-BRAVOWmiInstance була "не розпізнана"
# всередині Find-BRAVOServiceByCandidates, хоча той самий виклик успішно
# знаходив реальну службу Br-a-vo.web поза цим модулем. Той самий патерн уже
# в BRAVO.Notifications/BRAVO.ArchiveRuntime/BRAVO.ArchiveHelpers.
$compatibilityManifest = Join-Path (Split-Path $PSScriptRoot -Parent) 'BRAVO.Compatibility\BRAVO.Compatibility.psd1'
Import-Module -Name $compatibilityManifest -ErrorAction Stop

function Get-BRAVOServiceExecutablePath {
    # Парсить Win32_Service.PathName ("C:\...\bravo.exe" -k runservice ->
    # C:\...\bravo.exe). Перенесено з BRAVO.config без зміни поведінки:
    # Find-BRAVOWebBAZASource (BRAVO.config) продовжує використовувати цю
    # саму функцію з модуля.
    [CmdletBinding()]
    param([string]$PathName)

    $expandedPath = [Environment]::ExpandEnvironmentVariables(
        [string]$PathName
    ).Trim()
    if ($expandedPath -match '^\s*"([^"]+)"') {
        return $matches[1]
    }
    if ($expandedPath -match '^\s*([^\s]+)') {
        return $matches[1]
    }
    return $null
}

function Get-BRAVOServiceInventory {
    # Win32_Service із повною відображуваною назвою. Поки служба запускається
    # (Start Pending), WMI повертає в DisplayName її коротке ім'я: 'BRAVO'
    # замість 'BRAVO Service'. Перевірка Name + DisplayName тоді не знаходила
    # встановлену службу, і операція, що стартувала разом із Windows (зокрема
    # BRAVO_RESTORE_RECOVERY), завершувалася помилкою конфігурації. Справжня
    # назва — у реєстрі, звідки її бере сам SCM. Вимога до ідентичності не
    # послаблюється: порівняння лишається точним.
    # -Services і -RegistryRoot — для self-test.
    [CmdletBinding()]
    param(
        [object[]]$Services,
        [string]$RegistryRoot = 'HKLM:\SYSTEM\CurrentControlSet\Services'
    )

    if ($null -eq $Services) { $Services = @(Get-BRAVOWmiInstance -ClassName Win32_Service) }
    foreach ($service in $Services) {
        $registeredName = ''
        if ([string]$service.DisplayName -ieq [string]$service.Name) {
            $registryEntry = Get-ItemProperty -LiteralPath (Join-Path $RegistryRoot ([string]$service.Name)) -ErrorAction SilentlyContinue
            if ($null -ne $registryEntry -and $null -ne $registryEntry.PSObject.Properties['DisplayName']) {
                $registeredName = ([string]$registryEntry.DisplayName).Trim()
            }
        }
        # '@бібліотека,-ресурс' — посилання на текст, а не назва.
        if ([string]::IsNullOrEmpty($registeredName) -or $registeredName.StartsWith('@') -or $registeredName -ieq [string]$service.Name) {
            $service
            continue
        }
        $corrected = $service | Select-Object -Property *
        $corrected.DisplayName = $registeredName
        $corrected
    }
}

function Find-BRAVOServiceByCandidates {
    # Generic-версія enumerate-частини Find-BRAVOWebBAZASource: знаходить
    # встановлені служби за списком кандидатів імен (Name/DisplayName,
    # case-insensitive), опційно доповнює список службами, які запускають
    # виконуваний файл із заданою назвою (ExecutableNameFallback),
    # незалежно від імені самої служби — той самий підхід, що вже
    # застосований для httpd.exe. Активні (Running) служби завжди йдуть
    # перед зупиненими.
    #
    # Стан служби (Running/Stopped/Disabled) НЕ впливає на identity — той
    # самий принцип, що вже документує Resolve-BRAVOEffectiveLimsRoot:
    # шлях встановлення не залежить від того, чи служба зараз запущена, чи
    # дозволено її автозапуск. Раніше тут відкидались служби зі
    # StartMode=Disabled ("встановлені (не Disabled)"), що фактично
    # плутало "Disabled" із "не встановлено": Disabled-служба лишається
    # зареєстрованою в SCM із тим самим PathName, лише не запускається
    # автоматично/вручну. Наслідок (audit safety-review): адміністративне
    # вимкнення служби BRAVO Web (напр. планове обслуговування) непомітно
    # вимикало BAZA_WWW backup — service-state гейтив backup без жодної
    # реальної файлової помилки, хоча каталог DocumentRoot на диску лишався
    # доступним. Фільтр знято; недоступність каталогу тепер виявляє
    # виключно downstream файлова перевірка (Test-PathWithLog), а не WMI
    # StartMode.
    #
    # -Services дозволяє self-test підставити синтетичні Win32_Service-
    # подібні об'єкти замість реального WMI-запиту — той самий injectable-
    # патерн, що вже використовує Get-BRAVOOSSupportTier/
    # Get-BRAVOPowerShellUpdateRecommendation (modules\BRAVO.Compatibility).
    [CmdletBinding()]
    param(
        [string[]]$ServiceCandidates,
        [string]$ExecutableNameFallback,
        [object[]]$Services
    )

    if ($null -eq $Services) {
        try {
            $Services = @(
                Get-BRAVOServiceInventory |
                    Where-Object {
                        -not [string]::IsNullOrWhiteSpace([string]$_.PathName)
                    }
            )
        } catch {
            return @()
        }
    } else {
        $Services = @(
            $Services | Where-Object {
                -not [string]::IsNullOrWhiteSpace([string]$_.PathName)
            }
        )
    }

    $ordered = New-Object System.Collections.Generic.List[object]
    foreach ($runningOnly in @($true, $false)) {
        foreach ($candidateName in @($ServiceCandidates)) {
            foreach ($service in @(
                $Services | Where-Object {
                    ($_.Name -ieq $candidateName -or
                    $_.DisplayName -ieq $candidateName) -and
                    (
                        ($runningOnly -and $_.State -eq "Running") -or
                        (-not $runningOnly -and $_.State -ne "Running")
                    )
                }
            )) {
                if (-not $ordered.Contains($service)) {
                    $ordered.Add($service)
                }
            }
        }
    }

    if (-not [string]::IsNullOrWhiteSpace($ExecutableNameFallback)) {
        foreach ($service in @(
            $Services |
                Where-Object {
                    $executable = Get-BRAVOServiceExecutablePath -PathName $_.PathName
                    -not [string]::IsNullOrWhiteSpace($executable) -and
                    [System.IO.Path]::GetFileName($executable) -ieq $ExecutableNameFallback
                } |
                Sort-Object @{
                    Expression = { if ($_.State -eq "Running") { 0 } else { 1 } }
                }
        )) {
            if (-not $ordered.Contains($service)) {
                $ordered.Add($service)
            }
        }
    }

    return @($ordered | ForEach-Object {
        $executablePath = Get-BRAVOServiceExecutablePath -PathName $_.PathName
        [pscustomobject]@{
            Name = [string]$_.Name
            DisplayName = [string]$_.DisplayName
            State = [string]$_.State
            StartMode = [string]$_.StartMode
            ExecutablePath = $executablePath
        }
    })
}

function ConvertFrom-BRAVOIniFile {
    # Мінімальний INI-парсер: секції [Name], рядки KEY=VALUE, коментарі ";"
    # (після trim рядка), порожні рядки ігноруються, ключі case-insensitive,
    # останнє неекрановане значення для дубльованого ключа виграє. Точно
    # покриває формат наданого bravo.ini (секції [system]/[archiv]/[model]/
    # /[net]/[Debug], закоментовані й задубльовані ключі).
    #
    # Звичайний Hashtable (не [ordered]) для узгодженості з
    # BRAVO.ExitCodes: тут немає позиційного індексатора, порядок секцій
    # не потрібен для читання значень за іменем.
    [CmdletBinding()]
    param(
        [string]$Path,
        [string[]]$Content
    )

    if ($null -eq $Content) {
        if ([string]::IsNullOrWhiteSpace($Path) -or
            -not (Test-Path -LiteralPath $Path -PathType Leaf)) {
            return $null
        }
        $Content = Get-Content -LiteralPath $Path -Encoding UTF8
    }

    $result = @{}
    $currentSectionName = ""
    $result[$currentSectionName] = @{}

    foreach ($rawLine in @($Content)) {
        $line = [string]$rawLine
        $trimmed = $line.Trim()
        if ([string]::IsNullOrWhiteSpace($trimmed)) {
            continue
        }
        if ($trimmed.StartsWith(";")) {
            continue
        }
        if ($trimmed.StartsWith("[") -and $trimmed.EndsWith("]")) {
            $currentSectionName = $trimmed.Substring(1, $trimmed.Length - 2).Trim()
            if (-not $result.ContainsKey($currentSectionName)) {
                $result[$currentSectionName] = @{}
            }
            continue
        }
        $separatorIndex = $trimmed.IndexOf("=")
        if ($separatorIndex -lt 0) {
            continue
        }
        $key = $trimmed.Substring(0, $separatorIndex).Trim()
        if ([string]::IsNullOrWhiteSpace($key)) {
            continue
        }
        $value = $trimmed.Substring($separatorIndex + 1).Trim()
        $result[$currentSectionName][$key] = $value
    }

    return $result
}

function Get-BRAVOIniValue {
    # Case-insensitive пошук значення в результаті ConvertFrom-BRAVOIniFile;
    # $null, якщо секції/ключа немає або значення порожнє.
    [CmdletBinding()]
    param(
        [object]$IniData,
        [string]$Section,
        [string]$Key
    )

    if ($null -eq $IniData -or -not ($IniData -is [System.Collections.IDictionary])) {
        return $null
    }
    $sectionData = $null
    foreach ($sectionName in $IniData.Keys) {
        if ($sectionName -ieq $Section) {
            $sectionData = $IniData[$sectionName]
            break
        }
    }
    if ($null -eq $sectionData -or -not ($sectionData -is [System.Collections.IDictionary])) {
        return $null
    }
    foreach ($keyName in $sectionData.Keys) {
        if ($keyName -ieq $Key) {
            $value = [string]$sectionData[$keyName]
            if ([string]::IsNullOrWhiteSpace($value)) {
                return $null
            }
            return $value
        }
    }
    return $null
}

function ConvertTo-BRAVOIniPathValue {
    # Нормалізація значення-шляху, прочитаного з INI: trim, зняття зовнішніх
    # лапок, розкриття змінних середовища. Повертає $null, якщо після
    # нормалізації нічого не лишилось — викликач відрізняє "ключа немає" від
    # "ключ є, але порожній" за вхідним значенням, а не за результатом.
    #
    # Окремо від ConvertFrom-BRAVOIniFile навмисно: парсер повертає значення
    # як є (це його контракт для всіх ключів), а лапки й %ENV% доречно
    # розкривати лише там, де значення справді є шляхом.
    [CmdletBinding()]
    param([string]$Value)

    if ([string]::IsNullOrWhiteSpace($Value)) {
        return $null
    }
    $normalized = $Value.Trim()
    foreach ($quoteCharacter in @('"', "'")) {
        if ($normalized.Length -ge 2 -and
            $normalized.StartsWith($quoteCharacter) -and
            $normalized.EndsWith($quoteCharacter)) {
            $normalized = $normalized.Substring(1, $normalized.Length - 2).Trim()
            break
        }
    }
    $normalized = [Environment]::ExpandEnvironmentVariables($normalized)
    if ([string]::IsNullOrWhiteSpace($normalized)) {
        return $null
    }
    return $normalized
}

function Test-BRAVOAbsolutePath {
    # Абсолютний = "X:\..." або UNC "\\server\share". [IO.Path]::IsPathRooted
    # самого по собі недостатньо: воно вважає rooted і "\log\bravo.out", і
    # "C:bravo.out" — обидва залежать від поточного каталогу процесу, тобто
    # для шляху з конфігурації служби це не адреса, а лотерея.
    [CmdletBinding()]
    param([string]$Path)

    if ([string]::IsNullOrWhiteSpace($Path)) {
        return $false
    }
    return ($Path -match '^([A-Za-z]:[\\/]|\\\\[^\\/]+[\\/])')
}

function Get-BRAVOApacheDocumentRoot {
    # Мінімальний парсер httpd.conf: шукає перше неекрановане "DocumentRoot"
    # (Apache-директиви регістронезалежні). Значення може бути в лапках чи
    # без них, зі слешами в будь-який бік — Apache на Windows традиційно
    # пише шлях через "/" (підтверджено наданим httpd.conf: DocumentRoot
    # "c:/br-a-vo.web/www"). Не заходить усередину <VirtualHost>-блоків:
    # для інсталяції, поставленої разом з BRAVO, основний DocumentRoot
    # завжди в головній секції конфігу.
    [CmdletBinding()]
    param(
        [string]$Path,
        [string[]]$Content
    )

    if ($null -eq $Content) {
        if ([string]::IsNullOrWhiteSpace($Path) -or
            -not (Test-Path -LiteralPath $Path -PathType Leaf)) {
            return $null
        }
        $Content = Get-Content -LiteralPath $Path -Encoding UTF8
    }

    foreach ($rawLine in @($Content)) {
        $line = ([string]$rawLine).Trim()
        if ([string]::IsNullOrWhiteSpace($line) -or $line.StartsWith("#")) {
            continue
        }
        $quotedMatch = [regex]::Match($line, '(?i)^DocumentRoot\s+"([^"]*)"\s*$')
        if ($quotedMatch.Success) {
            $rawValue = $quotedMatch.Groups[1].Value.Trim()
        } else {
            $unquotedMatch = [regex]::Match($line, '(?i)^DocumentRoot\s+(\S+)\s*$')
            $rawValue = if ($unquotedMatch.Success) {
                $unquotedMatch.Groups[1].Value.Trim()
            } else {
                $null
            }
        }
        if (-not [string]::IsNullOrWhiteSpace($rawValue)) {
            return $rawValue.Replace('/', '\')
        }
    }
    return $null
}

function Join-BRAVODiscoveryPathLexical {
    # Суто лексичне з'єднання шляхів без доступу до файлової системи. На
    # відміну від Join-Path, не кидає DriveNotFoundException для диска, якого
    # зараз немає (офлайн-том, відключений мережевий диск), і не кидає виняток
    # на недопустимих символах. На наявних дисках результат збігається з
    # Join-Path. Не використовує [IO.Path]::Combine: той кидає на недопустимих
    # символах, а rooted-child підміняє parent. Приватна функція модуля.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Parent,
        [Parameter(Mandatory = $true)][string]$Child
    )

    # Правило Join-Path (звірено емпірично на наявних дисках): '/' -> '\' в обох
    # частинах; роздільник додається, лише коли його немає в жодній частині;
    # коли він є в обох - відкидається рівно один (із child). Кілька
    # роздільників наприкінці parent зберігаються.
    $lexicalParent = $Parent.Replace('/', '\')
    $lexicalChild = $Child.Replace('/', '\')
    if ($lexicalParent.EndsWith('\') -and $lexicalChild.StartsWith('\')) {
        $lexicalChild = $lexicalChild.Substring(1)
    } elseif (-not $lexicalParent.EndsWith('\') -and -not $lexicalChild.StartsWith('\')) {
        $lexicalParent = $lexicalParent + '\'
    }
    return ($lexicalParent + $lexicalChild)
}

function Test-BRAVODiscoveryPathProbe {
    # Test-Path з розрізненням «достовірно немає» і «не вдалося перевірити»:
    # недосяжний UNC кидає IOException, який тут перетворюється на структурний
    # результат (Error = текст винятку), а не на аварію Discovery. Нічого не
    # приховується: виняток повертається в Error і потрапляє в Reason/помилку.
    # Приватна функція модуля.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [ValidateSet('Any', 'Container', 'Leaf')][string]$PathType = 'Any'
    )

    try {
        $exists = [bool](Test-Path -LiteralPath $Path -PathType $PathType -ErrorAction Stop)
        return [pscustomobject]@{ Exists = $exists; Error = $null }
    } catch {
        $probeMessage = ([string]$_.Exception.Message) -replace '\s*[\r\n]+\s*', ' '
        if ([string]::IsNullOrWhiteSpace($probeMessage)) { $probeMessage = [string]$_.Exception.GetType().Name }
        return [pscustomobject]@{ Exists = $false; Error = $probeMessage.Trim() }
    }
}

function Test-BRAVODiscoverySourceDirectory {
    # Канонічна структурна перевірка каталогу-кандидата для БУДЬ-ЯКОГО
    # компонента discovery (#158, етап 2). Раніше рівно ця логіка існувала
    # тільки всередині Test-BRAVOBazaWwwInstallation; presence-контракт
    # решти компонентів потребує саме її, тому реалізація лишається одна,
    # а BAZA_WWW-специфічна обгортка стоїть над нею (без copy/paste).
    #
    # Сигнал навмисно мінімальний, generic і недеструктивний: каталог
    # існує, є РЕАЛЬНИМ каталогом (не reparse point/symlink — той самий
    # клас перевірки, що вже застосовується для BRAVO.DataRestore
    # live-source, аби уникнути path-traversal через підмінений каталог)
    # і НЕ порожній. Порожній чи відсутній каталог з правильною назвою —
    # законний привід лишитись Absent, а не Present з помилковими даними.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$Path,
        # Лише для тексту Reason: "не схожий на реальну інсталяцію X".
        [string]$ComponentLabel = 'компонента'
    )

    # Kind розрізняє «достовірно немає» (NoPath/NotFound/NotDirectory/Empty)
    # і «не вдалося прочитати» (Unreadable/Reparse). Другий клас — це НЕ
    # відсутність: офлайн-диск, відмова в доступі чи помилка читання не
    # мають права тихо виключити компонент із резервного копіювання.
    if ([string]::IsNullOrWhiteSpace($Path)) {
        return [pscustomobject]@{ Valid = $false; Kind = 'NoPath'; Reason = "шлях не задано" }
    }
    $item = $null
    try {
        $item = Get-Item -LiteralPath $Path -Force -ErrorAction Stop
    } catch {
        # Офлайн/відсутній диск - це «не вдалося прочитати», а не «каталогу
        # немає»: перевіряється ДО загального мапінгу not-found.
        if ($_.Exception -is [System.Management.Automation.DriveNotFoundException]) {
            $driveQualifier = $(if ($Path -match '^[A-Za-z]:') { $Path.Substring(0, 2) } else { $Path })
            return [pscustomobject]@{ Valid = $false; Kind = 'Unreadable'; Reason = "диск $driveQualifier недоступний: $Path" }
        }
        $isNotFound = ($_.Exception -is [System.Management.Automation.ItemNotFoundException] -or
            $_.Exception -is [System.IO.DirectoryNotFoundException] -or
            $_.Exception -is [System.IO.FileNotFoundException] -or
            $_.CategoryInfo.Category -eq [System.Management.Automation.ErrorCategory]::ObjectNotFound)
        if ($isNotFound) {
            return [pscustomobject]@{ Valid = $false; Kind = 'NotFound'; Reason = "каталог не існує: $Path" }
        }
        return [pscustomobject]@{ Valid = $false; Kind = 'Unreadable'; Reason = "каталог не вдалося прочитати ($($_.Exception.Message)): $Path" }
    }
    if ($null -eq $item -or -not $item.PSIsContainer) {
        return [pscustomobject]@{ Valid = $false; Kind = 'NotFound'; Reason = "каталог не існує: $Path" }
    }
    if (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
        return [pscustomobject]@{ Valid = $false; Kind = 'Reparse'; Reason = "каталог є reparse point/symlink — небезпечно приймати без ручної перевірки: $Path" }
    }
    $firstEntry = $null
    try {
        $firstEntry = Get-ChildItem -LiteralPath $Path -Force -ErrorAction Stop | Select-Object -First 1
    } catch {
        return [pscustomobject]@{ Valid = $false; Kind = 'Unreadable'; Reason = "вміст каталогу не вдалося прочитати ($($_.Exception.Message)): $Path" }
    }
    if ($null -eq $firstEntry) {
        return [pscustomobject]@{ Valid = $false; Kind = 'Empty'; Reason = "каталог порожній (не схожий на реальну інсталяцію $ComponentLabel): $Path" }
    }
    return [pscustomobject]@{ Valid = $true; Kind = 'Ok'; Reason = $null }
}

function Test-BRAVOBazaWwwInstallation {
    # Структурна перевірка кандидата BAZA_WWW: сам факт наявності Apache
    # (навіть з дійсним DocumentRoot) ще НЕ означає, що BAZA_WWW присутній —
    # DocumentRoot може належати зовсім іншому сайту на тій самій Apache-
    # службі. Кандидат тут — це вже <DocumentRoot>\BAZA (конвенція,
    # застосована викликачем нижче), тому перевірка навмисно НЕ є
    # full-fledged BAZA application fingerprint (у репозиторії немає жодного
    # задокументованого/перевіреного internal-layout BAZA_WWW, який можна
    # було б безпечно закласти сюди без вигадування — вигадувати customer-
    # specific структуру заборонено ТЗ). Замість цього — мінімальний,
    # generic, недеструктивний сигнал: кандидат існує, є РЕАЛЬНИМ каталогом
    # (не reparse point/symlink — той самий клас перевірки, що вже
    # застосовується для BRAVO.DataRestore live-source, аби уникнути
    # path-traversal через підмінений каталог) і НЕ порожній. Порожній чи
    # відсутній каталог з тим самим ім'ям — законний привід лишитись
    # Absent, а не Present з помилковими даними.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Path
    )

    return Test-BRAVODiscoverySourceDirectory -Path $Path -ComponentLabel 'BAZA_WWW'
}

function Get-BRAVOSystemDirectoryPath {
    # BRAVO — 32-бітний процес. На x64 Windows звернення служби до
    # System32 прозоро перенаправляється WOW64 у SysWOW64; на x86 правильним
    # системним каталогом лишається System32. Системні артефакти BRAVO
    # (bravo.ini і range_id_log.json) мають один authoritative каталог.
    # Injectable параметри тримають поведінку детермінованою у self-test.
    [CmdletBinding()]
    param(
        [string]$SystemRoot,
        [Nullable[bool]]$Is64BitOperatingSystem
    )

    $resolvedSystemRoot = if (-not [string]::IsNullOrWhiteSpace($SystemRoot)) {
        $SystemRoot
    } else {
        $env:SystemRoot
    }
    if ([string]::IsNullOrWhiteSpace($resolvedSystemRoot)) {
        return $null
    }
    $resolvedIs64Bit = if ($null -ne $Is64BitOperatingSystem) {
        [bool]$Is64BitOperatingSystem
    } else {
        [Environment]::Is64BitOperatingSystem
    }
    $systemSubDirectory = if ($resolvedIs64Bit) { 'SysWOW64' } else { 'System32' }
    return Join-Path $resolvedSystemRoot $systemSubDirectory
}

function Get-BRAVOSystemBravoIniPath {
    [CmdletBinding()]
    param(
        [string]$SystemRoot,
        [Nullable[bool]]$Is64BitOperatingSystem
    )

    $systemDirectory = Get-BRAVOSystemDirectoryPath `
        -SystemRoot $SystemRoot `
        -Is64BitOperatingSystem $Is64BitOperatingSystem
    if ([string]::IsNullOrWhiteSpace($systemDirectory)) {
        return $null
    }
    return Join-Path $systemDirectory 'bravo.ini'
}

function Get-BRAVOSystemRangeIdLogPath {
    [CmdletBinding()]
    param(
        [string]$SystemRoot,
        [Nullable[bool]]$Is64BitOperatingSystem
    )

    $systemDirectory = Get-BRAVOSystemDirectoryPath `
        -SystemRoot $SystemRoot `
        -Is64BitOperatingSystem $Is64BitOperatingSystem
    if ([string]::IsNullOrWhiteSpace($systemDirectory)) {
        return $null
    }
    return Join-Path $systemDirectory 'range_id_log.json'
}

function New-BRAVODiscoveryComponentPresence {
    # Спільна структура presence-результату для всіх компонентів
    # (#158, етап 2). Модель узагальнює те, що вже діяло для BAZA_WWW:
    #
    #   Present   — є однозначне підтверджене джерело;
    #   Absent    — джерело достовірно відсутнє;
    #   Ambiguous — кілька правдоподібних джерел (ніколи не "беремо перше");
    #   Error     — стан НЕ визначено через технічну відмову discovery.
    #
    # Інваріанти, які тут забезпечуються механічно, а не домовленістю:
    # Path непорожній ЛИШЕ для Present (тому Ambiguous/Error неможливо
    # випадково спожити як Present), а ValidateSet не дає з'явитись
    # четвертому-п'ятому стану поза контрактом.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Component,
        [Parameter(Mandatory = $true)]
        [ValidateSet('Present', 'Absent', 'Ambiguous', 'Error')]
        [string]$Presence,
        [string]$Source = 'None',
        [string]$Path,
        [string]$Reason,
        # Лише для Absent (#301): чому джерела немає - 'Empty' (каталог
        # існує, але порожній), 'NotFound' чи 'NoPath'. Порожній оголошений
        # каталог пропускається з Info/Warning, а відсутній лишається Error.
        [string]$AbsenceKind,
        # Лише для AbsenceKind 'Empty': шлях порожнього каталогу. Path для
        # не-Present лишається порожнім (інваріант), а цей шлях потрібен як
        # доказ у baseline, коли сире поле компонента порожнє (BAZA_WWW).
        [string]$EmptyPath
    )

    return [pscustomobject]@{
        Component = $Component
        Presence = $Presence
        Source = $Source
        Path = $(if ($Presence -eq 'Present' -and -not [string]::IsNullOrWhiteSpace($Path)) { $Path } else { $null })
        Reason = $Reason
        AbsenceKind = $(if ($Presence -eq 'Absent' -and -not [string]::IsNullOrWhiteSpace($AbsenceKind)) { $AbsenceKind } else { $null })
        EmptyPath = $(if ($Presence -eq 'Absent' -and $AbsenceKind -eq 'Empty' -and -not [string]::IsNullOrWhiteSpace($EmptyPath)) { $EmptyPath } else { $null })
    }
}

function Resolve-BRAVODiscoveryPathComponentPresence {
    # Presence для компонента, чиє значення — каталог-кандидат. Семантика
    # взята з уже перевіреної поведінки BAZA_WWW і лише узагальнена:
    #
    #   явний override + непідтверджений шлях -> Error
    #       (оператор задав шлях свідомо; хибне явне значення — це
    #        помилка конфігурації, і мовчазний fallback на auto-discovery
    #        заборонений);
    #   auto-discovery + непідтверджений шлях -> Absent
    #       (джерело просто не встановлене за цим шляхом — це не поломка
    #        механізму discovery).
    #
    # Сам факт наявності каталогу з правильною назвою Present не робить:
    # структурну перевірку виконує Test-BRAVODiscoverySourceDirectory.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Component,
        [AllowEmptyString()][string]$Path,
        [Parameter(Mandatory = $true)][string]$Source,
        [string]$Reason
    )

    # «Достовірно немає» (каталог не існує/порожній) і «не вдалося прочитати»
    # (доступ, reparse, помилка читання) - різні класи. Перший для
    # auto-discovery дає Absent (як і раніше; оголошене джерело з Absent
    # scope-рівень все одно не перетворює на NotInstalled), другий - Error
    # завжди: резервне копіювання спробує компонент і гучно впаде,
    # Health підніме тривогу. Явний override з будь-якою невдачею - Error.
    $isExplicit = ($Source -eq 'ExplicitOverride')
    $failurePresence = $(if ($isExplicit) { 'Error' } else { 'Absent' })

    if (-not (Test-BRAVOAbsolutePath -Path $Path)) {
        return New-BRAVODiscoveryComponentPresence -Component $Component `
            -Presence $failurePresence -Source $Source `
            -Reason "$Reason [шлях не є absolute: '$Path']" -AbsenceKind 'NoPath'
    }

    $structural = Test-BRAVODiscoverySourceDirectory -Path $Path -ComponentLabel $Component
    if (-not $structural.Valid) {
        if ([string]$structural.Kind -in @('Unreadable', 'Reparse')) {
            $failurePresence = 'Error'
        }
        return New-BRAVODiscoveryComponentPresence -Component $Component `
            -Presence $failurePresence -Source $Source `
            -Reason "$Reason [$($structural.Reason)]" -AbsenceKind ([string]$structural.Kind)
    }

    return New-BRAVODiscoveryComponentPresence -Component $Component `
        -Presence 'Present' -Source $Source -Path $Path -Reason $Reason
}

function Resolve-BRAVOInstallationDiscovery {
    # Пріоритетний ланцюг (аудит/ТЗ ARCHIV_LIMS_MONOLITH):
    # 1. CLI-параметри runtime-скриптів — не реалізовано в цій ітерації.
    # 2. Явний override у BRAVO.config (-DiscoverySettings) — виграє й
    #    ніколи не замінюється автоматично знайденим значенням.
    # 3. Canonical bravo.ini, визначений лише архітектурою ОС.
    # 4. Похідні значення (MODEL_SOURCE/BLOG_SOURCE/BRAVOEXCH_SOURCE/
    #    BAZA_APP/WEB_ROOT/BAZA_WWW) з даних bravo.ini й Apache-служби.
    # 5. Керована помилка — тут НЕ кидається; повертається DiscoveryResult
    #    із Reasons, що пояснюють кожне поле, а остаточне рішення "це
    #    помилка чи ні" ухвалює Test-BRAVODiscoveryResult (validation),
    #    щоб точки виклику самі вирішували критичність.
    #
    # -LimsRoot НЕ Mandatory (safety-review): параметр ніде не
    # використовується в тілі функції (застаріла спадщина евристик
    # "<LIMSRoot>\Model" тощо, які свідомо прибрані — див. коментарі нижче
    # про MODEL/BLOG/BRAVOEXCH виключно з bravo.ini). Mandatory на
    # [string]-параметрі PowerShell відхиляє ПОРОЖНІЙ рядок як "не
    # передано значення" (BindArgument-помилка), а BRAVO.config тепер
    # легітимно передає сюди порожній $rootPath, коли LIMSRoot не
    # визначено (служба BRAVO відсутня) — Discovery за задумом мусить
    # відпрацювати й без нього, тому Mandatory тут суперечив би пункту 5
    # вище.
    [CmdletBinding()]
    param(
        [string]$LimsRoot,
        [hashtable]$DiscoverySettings,
        [string]$BravoServiceName = "BRAVO",
        # Джерело істини для ідентифікації служби BRAVO — Service name
        # ТА Display name одночасно, а не будь-яке з них окремо: сторонній
        # сервіс із випадково схожим ім'ям не повинен пройти як BRAVO.
        # Масив, а не один рядок: реальні інсталятори BRAVO/LIMS
        # використовували різні DisplayName ("BRAVO Service" і
        # "BRAVO Server" — підтверджено реальним DEV-майданчиком,
        # 2026-08-24). Точний збіг з БУДЬ-ЯКИМ значенням зі списку — не
        # ослаблення: це той самий строгий exact-match, лише допускає
        # кілька відомих канонічних варіантів написання.
        [string[]]$BravoDisplayName = @("BRAVO Service", "BRAVO Server"),
        [string[]]$WebServiceCandidates = @(),
        [string]$ExchangeApiServiceName,
        [object[]]$Services,
        [string]$SystemRoot,
        [Nullable[bool]]$Is64BitOperatingSystem
    )

    $reasons = @{}
    $overrides = @{}

    $normalizedDiscoverySettings = if ($null -ne $DiscoverySettings) {
        $DiscoverySettings
    } else {
        @{}
    }
    $sourceOverrides = if ($normalizedDiscoverySettings.Contains("Sources") -and
        $normalizedDiscoverySettings.Sources -is [System.Collections.IDictionary]) {
        $normalizedDiscoverySettings.Sources
    } else {
        @{}
    }

    # #158 (етап 2): перелік служб Windows читаємо РІВНО ОДИН раз і саме
    # тут. Причина не продуктивність: Find-BRAVOServiceByCandidates
    # повертає @() і коли служб справді немає, і коли сам WMI-запит упав,
    # тому presence-контракт не міг відрізнити "компонента немає" від
    # "провайдер discovery не відповів". Відмова провайдера має давати
    # Error, а не Absent (fail-closed). Коли -Services передано явно
    # (self-test), нічого не перелічуємо — поведінка незмінна.
    $serviceEnumerationFailed = $false
    $serviceEnumerationError = $null
    if ($null -eq $Services) {
        try {
            $Services = @(
                Get-BRAVOServiceInventory |
                    Where-Object {
                        -not [string]::IsNullOrWhiteSpace([string]$_.PathName)
                    }
            )
        } catch {
            $serviceEnumerationFailed = $true
            $serviceEnumerationError = $_.Exception.Message
            $Services = @()
        }
    }

    # --- BRAVO_ROOT і bravo.ini ---
    $bravoIniPathOverride = if ($normalizedDiscoverySettings.Contains("BravoIniPath")) {
        [string]$normalizedDiscoverySettings.BravoIniPath
    } else {
        $null
    }
    $bravoRootOverride = if ($normalizedDiscoverySettings.Contains("BravoRoot")) {
        [string]$normalizedDiscoverySettings.BravoRoot
    } else {
        $null
    }

    # Пошук веде за обома іменами (ширша сітка — Name АБО DisplayName
    # дорівнює будь-якому кандидату), але службою BRAVO визнається лише
    # та, що пройшла СТРОГУ перевірку нижче: Name -eq BravoServiceName
    # І DisplayName -eq BravoDisplayName одночасно. Джерело істини.
    $bravoServiceSearchCandidates = @(
        $BravoServiceName, $BravoDisplayName
    ) | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -Unique
    $bravoServicesFound = Find-BRAVOServiceByCandidates `
        -ServiceCandidates $bravoServiceSearchCandidates `
        -Services $Services
    $bravoServices = @($bravoServicesFound | Where-Object {
        $_.Name -ieq $BravoServiceName -and @($BravoDisplayName) -icontains $_.DisplayName
    })
    $bravoServiceMatch = $bravoServices | Select-Object -First 1
    # AUD-007 (аудит P1.1): кілька служб BRAVO з РІЗНИМИ виконуваними
    # файлами — ознака stale/дублюючої інсталяції. Обираємо перший
    # (running-first), як і раніше, але позначаємо неоднозначність, щоб
    # Test-BRAVODiscoveryResult міг її заблокувати для enabled-компонентів.
    $distinctBravoExecutables = @(
        $bravoServices |
            Where-Object { -not [string]::IsNullOrWhiteSpace($_.ExecutablePath) } |
            Select-Object -ExpandProperty ExecutablePath -Unique
    )
    $bravoRootAmbiguous = $distinctBravoExecutables.Count -gt 1
    $bravoRoot = $null
    $bravoRootReason = $null
    if (-not [string]::IsNullOrWhiteSpace($bravoRootOverride)) {
        $overrides["BravoRoot"] = $true
        # Issue #216 (ALLOW_WITH_VALIDATOR): раніше override приймався
        # без жодної перевірки — неіснуючий шлях мовчки ставав BRAVO_ROOT
        # і годував подальше визначення джерел Archive/backup. Той самий
        # принцип, що вже діє для discoverySettings.Sources.BAZA_WWW
        # нижче: невалідний override -> видима причина, БЕЗ мовчазного
        # прийняття хибного шляху.
        if (-not (Test-BRAVOAbsolutePath -Path $bravoRootOverride)) {
            $bravoRootReason = "явний override discoverySettings.BravoRoot не є absolute шляхом: $bravoRootOverride"
        } elseif (-not ($bravoRootProbe = Test-BRAVODiscoveryPathProbe -Path $bravoRootOverride -PathType Container).Exists) {
            $bravoRootReason = "явний override discoverySettings.BravoRoot вказує на каталог, якого не існує$(if ($bravoRootProbe.Error) { " або недоступний ($($bravoRootProbe.Error))" }): $bravoRootOverride"
        } else {
            $bravoRoot = $bravoRootOverride
            $bravoRootReason = "явний override discoverySettings.BravoRoot"
        }
    } elseif ($null -ne $bravoServiceMatch -and
        -not [string]::IsNullOrWhiteSpace($bravoServiceMatch.ExecutablePath)) {
        $bravoRoot = Split-Path -Path $bravoServiceMatch.ExecutablePath -Parent
        $bravoRootReason = "служба '$($bravoServiceMatch.Name)' -> $($bravoServiceMatch.ExecutablePath)"
        if ($bravoRootAmbiguous) {
            $bravoRootReason += " [УВАГА: знайдено кілька служб BRAVO з різними виконуваними файлами, обрано першу]"
        }
        if ($bravoServiceMatch.StartMode -ieq 'Disabled') {
            # Лише діагностика для оператора (той самий патерн, що
            # Resolve-BRAVOEffectiveLimsRoot) — Disabled НЕ блокує
            # визначення BRAVO_ROOT/backup, але оператор має бачити стан.
            $bravoRootReason += " [УВАГА: служба має тип запуску Disabled]"
        }
    } else {
        $bravoRoot = $null
        $bravoRootReason = "каталог BRAVO не визначено: немає override або служби з підтвердженими Name/DisplayName"
    }
    $reasons["BravoRoot"] = $bravoRootReason

    # Джерело істини — рівно ОДИН шлях, визначений архітектурою ОС
    # (Get-BRAVOSystemBravoIniPath): SysWOW64 на x64, System32 на x86.
    # Каталог встановлення bravo.exe тут навмисно більше не перевіряється:
    # альтернативний шлях означає, що на машині можуть співіснувати два
    # bravo.ini, і Maintenance читатиме не той, який насправді використовує
    # служба, — мовчки й правдоподібно. Краще керована помилка з назвою
    # перевіреного шляху, ніж ротація за чужою конфігурацією.
    $systemBravoIniPath = Get-BRAVOSystemBravoIniPath -SystemRoot $SystemRoot -Is64BitOperatingSystem $Is64BitOperatingSystem
    $bravoIniPath = $null
    $bravoIniReason = $null
    if (-not [string]::IsNullOrWhiteSpace($bravoIniPathOverride)) {
        $overrides["BravoIniPath"] = $true
        # Issue #216 (ALLOW_WITH_VALIDATOR) — той самий принцип, що для
        # BravoRoot вище: невалідний override не приймається мовчки.
        if (-not (Test-BRAVOAbsolutePath -Path $bravoIniPathOverride)) {
            $bravoIniReason = "явний override discoverySettings.BravoIniPath не є absolute шляхом: $bravoIniPathOverride"
        } elseif (-not ($bravoIniOverrideProbe = Test-BRAVODiscoveryPathProbe -Path $bravoIniPathOverride -PathType Leaf).Exists) {
            $bravoIniReason = "явний override discoverySettings.BravoIniPath вказує на файл, якого не існує$(if ($bravoIniOverrideProbe.Error) { " або недоступний ($($bravoIniOverrideProbe.Error))" }): $bravoIniPathOverride"
        } else {
            $bravoIniPath = $bravoIniPathOverride
            $bravoIniReason = "явний override discoverySettings.BravoIniPath"
        }
    } elseif ([string]::IsNullOrWhiteSpace($systemBravoIniPath)) {
        $bravoIniReason = "не вдалося визначити системний каталог Windows (%SystemRoot%), тому очікуваний шлях bravo.ini невідомий"
    } elseif (($systemBravoIniProbe = Test-BRAVODiscoveryPathProbe -Path $systemBravoIniPath -PathType Leaf).Exists) {
        $bravoIniPath = $systemBravoIniPath
        $bravoIniReason = "системний каталог Windows за архітектурою ОС: $systemBravoIniPath"
    } else {
        $bravoIniReason = "bravo.ini відсутній$(if ($systemBravoIniProbe.Error) { " або недоступний ($($systemBravoIniProbe.Error))" }) за єдиним очікуваним для цієї архітектури ОС шляхом: $systemBravoIniPath"
    }
    $reasons["BravoIniPath"] = $bravoIniReason

    $iniData = if (-not [string]::IsNullOrWhiteSpace($bravoIniPath)) {
        ConvertFrom-BRAVOIniFile -Path $bravoIniPath
    } else {
        $null
    }

    # --- MODEL/BLOG/BRAVOEXCH з bravo.ini, з override ---
    function Resolve-BRAVOSourceField {
        param(
            [string]$FieldName,
            [string]$IniSection,
            [string]$IniKey,
            [scriptblock]$DeriveFromIniValue
        )

        if ($sourceOverrides.Contains($FieldName) -and
            -not [string]::IsNullOrWhiteSpace([string]$sourceOverrides[$FieldName])) {
            $overrides[$FieldName] = $true
            $overrideValue = [string]$sourceOverrides[$FieldName]
            # Issue #216 (ALLOW_WITH_VALIDATOR) — той самий принцип, що для
            # BravoRoot/BravoIniPath/BAZA_WWW: невалідний override не
            # приймається мовчки. MODEL/BLOG/BRAVOEXCH — усі три завжди
            # каталоги (той самий контракт, що й ini-похідне значення
            # нижче: MODEL — Split-Path -Parent файлу, BLOG/BRAVOEXCH —
            # TrimEnd роздільника).
            if (-not (Test-BRAVOAbsolutePath -Path $overrideValue)) {
                return [pscustomobject]@{
                    Value = $null
                    FromIni = $false
                    Reason = "явний override discoverySettings.Sources.$FieldName не є absolute шляхом: $overrideValue"
                }
            }
            $overrideProbe = Test-BRAVODiscoveryPathProbe -Path $overrideValue -PathType Container
            if (-not $overrideProbe.Exists) {
                return [pscustomobject]@{
                    Value = $null
                    FromIni = $false
                    Reason = "явний override discoverySettings.Sources.$FieldName вказує на каталог, якого не існує$(if ($overrideProbe.Error) { " або недоступний ($($overrideProbe.Error))" }): $overrideValue"
                }
            }
            return [pscustomobject]@{
                Value = $overrideValue
                FromIni = $false
                Reason = "явний override discoverySettings.Sources.$FieldName"
            }
        }
        $iniValue = Get-BRAVOIniValue -IniData $iniData -Section $IniSection -Key $IniKey
        if (-not [string]::IsNullOrWhiteSpace($iniValue)) {
            $derived = if ($null -ne $DeriveFromIniValue) {
                & $DeriveFromIniValue $iniValue
            } else {
                $iniValue
            }
            return [pscustomobject]@{
                Value = $derived
                FromIni = $true
                Reason = "bravo.ini [$IniSection] $IniKey=$iniValue"
            }
        }
        $missingReason = if ($null -eq $iniData) {
            "canonical bravo.ini недоступний: $bravoIniReason"
        } else {
            "у canonical bravo.ini '$bravoIniPath' немає непорожнього ключа [$IniSection] $IniKey"
        }
        return [pscustomobject]@{ Value = $null; FromIni = $false; Reason = $missingReason }
    }

    $modelResolved = Resolve-BRAVOSourceField `
        -FieldName "MODEL" -IniSection "model" -IniKey "MODEL" `
        -DeriveFromIniValue { param($v) (Split-Path -Path $v -Parent) }
    $blogResolved = Resolve-BRAVOSourceField `
        -FieldName "BLOG" -IniSection "model" -IniKey "BLOG" `
        -DeriveFromIniValue { param($v) ($v.TrimEnd("\", "/")) }
    $bravoexchResolved = Resolve-BRAVOSourceField `
        -FieldName "BRAVOEXCH" -IniSection "model" -IniKey "BEXCH" `
        -DeriveFromIniValue { param($v) ($v.TrimEnd("\", "/")) }

    $modelProjectFile = Get-BRAVOIniValue -IniData $iniData -Section "model" -Key "MODEL"

    # --- TRACE_FILE: [Debug] FILE ---
    # Єдине джерело істини для журналу trace BRAVO. Ані BRAVO.config, ані
    # пошук "*.out" у LIMSRoot: ім'я файлу, розширення й каталог задає сам
    # BRAVO, і всі три можуть бути будь-якими. Тому тут свідомо НЕМАЄ ні
    # override з discoverySettings, ні legacy fallback — краще керована
    # помилка з поясненням, ніж мовчазна ротація не того файлу.
    #
    # Відносне значення (FILE=TraceSRV.out) резолвиться відносно каталогу
    # ІНСТАЛЯЦІЇ BRAVO — не поточного каталогу процесу, не ArchiveRoot і не
    # System32/SysWOW64, де лежить сам bravo.ini: файл створює bravo.exe,
    # тому відносний шлях у його конфігурації означає "поруч зі мною".
    $traceFileRawValue = Get-BRAVOIniValue -IniData $iniData -Section "Debug" -Key "FILE"
    $traceFileNormalized = ConvertTo-BRAVOIniPathValue -Value $traceFileRawValue
    $traceFile = $null
    $traceFileReason = $null
    $traceFileOutsideInstallation = $false
    if ($null -eq $iniData) {
        $traceFileReason = "bravo.ini недоступний: $bravoIniReason"
    } elseif ([string]::IsNullOrWhiteSpace($traceFileRawValue)) {
        $traceFileReason = "у '$bravoIniPath' немає непорожнього ключа FILE у секції [Debug]"
    } elseif ([string]::IsNullOrWhiteSpace($traceFileNormalized)) {
        $traceFileReason = "ключ FILE секції [Debug] у '$bravoIniPath' порожній після нормалізації (значення: '$traceFileRawValue')"
    } else {
        $traceFileResolved = $traceFileNormalized
        $traceFileResolvedFrom = "абсолютний шлях"
        if (-not (Test-BRAVOAbsolutePath -Path $traceFileNormalized)) {
            if ([string]::IsNullOrWhiteSpace($bravoRoot)) {
                $traceFileResolved = $null
                $traceFileReason = "ключ FILE секції [Debug] у '$bravoIniPath' задано відносним шляхом ('$traceFileRawValue'), але каталог інсталяції BRAVO невизначений: $bravoRootReason"
            } else {
                $traceFileResolved = Join-BRAVODiscoveryPathLexical -Parent $bravoRoot -Child $traceFileNormalized
                $traceFileResolvedFrom = "відносний шлях від каталогу інсталяції BRAVO ($bravoRoot)"
            }
        }
        if (-not [string]::IsNullOrWhiteSpace($traceFileResolved)) {
            try {
                $traceFileResolved = [System.IO.Path]::GetFullPath($traceFileResolved)
            } catch {
                $traceFileResolved = $null
                $traceFileReason = "ключ FILE секції [Debug] у '$bravoIniPath' не є коректним шляхом: '$traceFileRawValue' ($($_.Exception.Message))"
            }
        }
        if (-not [string]::IsNullOrWhiteSpace($traceFileResolved)) {
            $traceFile = $traceFileResolved
            $traceFileReason = "bravo.ini [Debug] FILE=$traceFileRawValue ($bravoIniPath); $traceFileResolvedFrom"
            # Trace належить каталогу інсталяції BRAVO. Розташування поза ним
            # не блокує ротацію (шлях може вести на окремий диск свідомо),
            # але це рівно та розбіжність між конфігурацією й очікуванням,
            # яку оператор має побачити в журналі, а не з'ясовувати потім.
            if (-not [string]::IsNullOrWhiteSpace($bravoRoot)) {
                $normalizedInstallationRoot = ([string]$bravoRoot).TrimEnd('\', '/')
                $traceFileDirectory = ([string](Split-Path -Path $traceFile -Parent)).TrimEnd('\', '/')
                if (-not [string]::Equals($traceFileDirectory, $normalizedInstallationRoot, [StringComparison]::OrdinalIgnoreCase) -and
                    -not $traceFileDirectory.StartsWith($normalizedInstallationRoot + '\', [StringComparison]::OrdinalIgnoreCase)) {
                    $traceFileOutsideInstallation = $true
                    $traceFileReason += "; УВАГА: поза каталогом інсталяції BRAVO ($bravoRoot)"
                }
            }
        }
    }

    # --- BAZA_APP ---
    # BAZA не має власного ключа в bravo.ini. Коли MODEL/BLOG вже взято з
    # bravo.ini (реальна інсталяція), BAZA_APP надійніше вивести як
    # сусідній каталог у тому самому корені LIMS-інсталяції, ніж через
    # BRAVO_ROOT: останній залежить від того, чи знайдено саму
    # Windows-службу BRAVO, а MODEL/BLOG з bravo.ini — ні. Реальний
    # випадок: службу BRAVO не встановлено (лише canonical bravo.ini на
    # диску). У такому разі BRAVO_ROOT лишається невизначеним, але шлях
    # MODEL/BLOG все одно дає контрольоване джерело для BAZA_APP.
    # Значення без каталожної частини (MODEL=lims, D:lims) не дає кореня:
    # Split-Path -Parent повертає порожній рядок, який далі кидав би виняток,
    # тому такий source пропускається і береться наступний.
    # Пріоритет незмінний: MODEL, а BLOG лише коли MODEL не з bravo.ini.
    # Порожній батько MODEL (напр. MODEL=C:\lims) -> $null -> BRAVO_ROOT, а не BLOG.
    $iniRootSource = if ($modelResolved.FromIni) {
        $modelResolved
    } elseif ($blogResolved.FromIni) {
        $blogResolved
    } else {
        $null
    }
    $iniInstallationRoot = $null
    if ($null -ne $iniRootSource -and
        -not [string]::IsNullOrWhiteSpace([string]$iniRootSource.Value)) {
        $iniRootCandidate = [string](Split-Path -Path ([string]$iniRootSource.Value) -Parent)
        if (-not [string]::IsNullOrWhiteSpace($iniRootCandidate)) {
            $iniInstallationRoot = $iniRootCandidate
        }
    }
    $bazaAppOverrideValue = if ($sourceOverrides.Contains("BAZA_APP") -and
        -not [string]::IsNullOrWhiteSpace([string]$sourceOverrides["BAZA_APP"])) {
        [string]$sourceOverrides["BAZA_APP"]
    } else {
        $null
    }
    $bazaAppResolved = if (-not [string]::IsNullOrWhiteSpace($bazaAppOverrideValue)) {
        $overrides["BAZA_APP"] = $true
        # Issue #216 (ALLOW_WITH_VALIDATOR) — той самий принцип, що для
        # BravoRoot/BravoIniPath/Sources.MODEL/BLOG/BRAVOEXCH/BAZA_WWW.
        if (-not (Test-BRAVOAbsolutePath -Path $bazaAppOverrideValue)) {
            [pscustomobject]@{
                Value = $null
                Reason = "явний override discoverySettings.Sources.BAZA_APP не є absolute шляхом: $bazaAppOverrideValue"
            }
        } elseif (-not ($bazaAppProbe = Test-BRAVODiscoveryPathProbe -Path $bazaAppOverrideValue -PathType Container).Exists) {
            [pscustomobject]@{
                Value = $null
                Reason = "явний override discoverySettings.Sources.BAZA_APP вказує на каталог, якого не існує$(if ($bazaAppProbe.Error) { " або недоступний ($($bazaAppProbe.Error))" }): $bazaAppOverrideValue"
            }
        } else {
            [pscustomobject]@{
                Value = $bazaAppOverrideValue
                Reason = "явний override discoverySettings.Sources.BAZA_APP"
            }
        }
    } elseif (-not [string]::IsNullOrWhiteSpace($iniInstallationRoot)) {
        [pscustomobject]@{
            Value = Join-BRAVODiscoveryPathLexical -Parent $iniInstallationRoot -Child "BAZA"
            Reason = "поруч із MODEL/BLOG з bravo.ini: $iniInstallationRoot"
        }
    } elseif (-not [string]::IsNullOrWhiteSpace($bravoRoot)) {
        [pscustomobject]@{
            Value = Join-BRAVODiscoveryPathLexical -Parent $bravoRoot -Child "BAZA"
            Reason = "service discovery: каталог інсталяції BRAVO ($bravoRoot)"
        }
    } else {
        [pscustomobject]@{
            Value = $null
            Reason = "BAZA_APP не визначено: немає override, canonical bravo.ini або підтвердженої служби BRAVO"
        }
    }

    # --- BACKUP_ROOT: каталог збереження бекапів ---
    # Discovery не визначає production destination. Єдине джерело істини —
    # explicit pathSettings.BackupRoot; старий override збережено лише для
    # діагностики конфігів перехідного періоду.
    $backupRootResolved = [pscustomobject]@{
        Value = $(if ($sourceOverrides.Contains('BACKUP_ROOT') -and
            -not [string]::IsNullOrWhiteSpace([string]$sourceOverrides['BACKUP_ROOT'])) {
            $overrides['BACKUP_ROOT'] = $true
            [string]$sourceOverrides['BACKUP_ROOT']
        } else { $null })
        Reason = $(if ($sourceOverrides.Contains('BACKUP_ROOT') -and
            -not [string]::IsNullOrWhiteSpace([string]$sourceOverrides['BACKUP_ROOT'])) {
            'явний override discoverySettings.Sources.BACKUP_ROOT'
        } else {
            'не використовується: BackupRoot задається тільки pathSettings.BackupRoot'
        })
    }

    # --- WEB_ROOT / BAZA_WWW через Apache-службу ---
    $webRootOverride = if ($normalizedDiscoverySettings.Contains("WebRoot")) {
        [string]$normalizedDiscoverySettings.WebRoot
    } else {
        $null
    }
    $webServices = if (@($WebServiceCandidates).Count -gt 0) {
        Find-BRAVOServiceByCandidates `
            -ServiceCandidates $WebServiceCandidates `
            -ExecutableNameFallback "httpd.exe" `
            -Services $Services
    } else {
        @()
    }
    $webServiceMatch = $webServices | Select-Object -First 1
    $distinctWebExecutables = @(
        $webServices |
            Where-Object { -not [string]::IsNullOrWhiteSpace($_.ExecutablePath) } |
            Select-Object -ExpandProperty ExecutablePath -Unique
    )
    $webRootAmbiguous = $distinctWebExecutables.Count -gt 1
    $webRoot = $null
    $webRootReason = $null
    # ServerRoot Apache (<ServerRoot>\conf\httpd.conf, <ServerRoot>\bin\httpd.exe)
    # — окремо від WEB_ROOT: WEB_ROOT на рівень вище (батько ServerRoot),
    # ServerRoot потрібен лише для пошуку самого httpd.conf.
    $apacheServerRoot = $null
    if (-not [string]::IsNullOrWhiteSpace($webRootOverride)) {
        $overrides["WebRoot"] = $true
        # Issue #216 (ALLOW_WITH_VALIDATOR) — той самий принцип, що для
        # BravoRoot вище.
        if (-not (Test-BRAVOAbsolutePath -Path $webRootOverride)) {
            $webRootReason = "явний override discoverySettings.WebRoot не є absolute шляхом: $webRootOverride"
        } elseif (-not ($webRootProbe = Test-BRAVODiscoveryPathProbe -Path $webRootOverride -PathType Container).Exists) {
            $webRootReason = "явний override discoverySettings.WebRoot вказує на каталог, якого не існує$(if ($webRootProbe.Error) { " або недоступний ($($webRootProbe.Error))" }): $webRootOverride"
        } else {
            $webRoot = $webRootOverride
            $webRootReason = "явний override discoverySettings.WebRoot"
        }
    } elseif ($null -ne $webServiceMatch -and
        -not [string]::IsNullOrWhiteSpace($webServiceMatch.ExecutablePath) -and
        [System.IO.Path]::GetFileName($webServiceMatch.ExecutablePath) -ieq "httpd.exe") {
        # <WEB_ROOT>\apache\bin\httpd.exe -> bin -> apache (ServerRoot) -> WEB_ROOT.
        $binDir = Split-Path -Path $webServiceMatch.ExecutablePath -Parent
        $apacheServerRoot = Split-Path -Path $binDir -Parent
        $webRoot = Split-Path -Path $apacheServerRoot -Parent
        $webRootReason = "служба '$($webServiceMatch.Name)' -> $($webServiceMatch.ExecutablePath)"
        if ($webRootAmbiguous) {
            $webRootReason += " [УВАГА: знайдено кілька Apache-подібних служб з різними виконуваними файлами, обрано першу]"
        }
        if ($webServiceMatch.StartMode -ieq 'Disabled') {
            # Лише діагностика для оператора — Disabled НЕ блокує
            # визначення WEB_ROOT/BAZA_WWW backup, той самий патерн, що й
            # BravoRoot вище.
            $webRootReason += " [УВАГА: служба має тип запуску Disabled]"
        }
    } else {
        $webRootReason = "Apache-службу не знайдено; BAZA_WWW недоступний"
    }
    $reasons["WebRoot"] = $webRootReason

    # --- DocumentRoot з httpd.conf встановленої Apache-служби ---
    # Джерело істини для BAZA_WWW: не здогадка "<WEB_ROOT>\www", а реальний
    # DocumentRoot з конфігу тієї самої служби (bravo.ini для MODEL/BLOG —
    # той самий принцип, тут для BAZA_WWW). httpd.conf лежить поруч з
    # httpd.exe за стандартним для Apache Windows розкладом:
    # <ServerRoot>\conf\httpd.conf, де <ServerRoot> = батько bin.
    $httpdConfPath = $null
    $apacheDocumentRoot = $null
    $documentRootReason = $null
    if (-not [string]::IsNullOrWhiteSpace($apacheServerRoot)) {
        $httpdConfPath = Join-BRAVODiscoveryPathLexical -Parent $apacheServerRoot -Child "conf\httpd.conf"
        $httpdConfProbe = Test-BRAVODiscoveryPathProbe -Path $httpdConfPath -PathType Leaf
        if ($httpdConfProbe.Exists) {
            $apacheDocumentRoot = Get-BRAVOApacheDocumentRoot -Path $httpdConfPath
            if (-not [string]::IsNullOrWhiteSpace($apacheDocumentRoot)) {
                $documentRootReason = "httpd.conf: DocumentRoot=$apacheDocumentRoot ($httpdConfPath)"
            } else {
                $documentRootReason = "DocumentRoot не знайдено в httpd.conf: $httpdConfPath"
            }
        } else {
            $documentRootReason = "httpd.conf не знайдено$(if ($httpdConfProbe.Error) { " або недоступний ($($httpdConfProbe.Error))" }) за очікуваним шляхом: $httpdConfPath"
        }
    } elseif ([string]::IsNullOrWhiteSpace($webRootOverride)) {
        # Apache-службу взагалі не знайдено (не Disabled — просто немає
        # жодного кандидата з підтвердженим виконуваним файлом): без цієї
        # гілки Reasons.BAZA_WWW лишався "BAZA_WWW не визначено: " з
        # порожнім хвостом — оператор бачив причину лише в Reasons.WebRoot,
        # окремому полі. Дублюємо той самий текст сюди, а не окрему
        # формулу: причина одна ("службу не знайдено"), не дві різні.
        # (elseif, а не else: коли WEB_ROOT задано явним override,
        # $apacheServerRoot теж лишається null, але причина інша — немає
        # ServerRoot/conf\httpd.conf для читання, а не "службу не знайдено"
        # — той випадок нижче отримує власне явне формулювання.)
        $documentRootReason = $webRootReason
    } else {
        $documentRootReason = "WEB_ROOT заданий явним override, тому httpd.conf службою не шукається; для BAZA_WWW потрібен окремий discoverySettings.Sources.BAZA_WWW"
    }

    # BAZA_WWW Presence-контракт (Present/Absent/Ambiguous/Error) — окремо
    # від WEB_ROOT: сама Apache-служба може бути неоднозначною/присутньою
    # без того, щоб BAZA_WWW існував чи навпаки. Пріоритет 1 (explicit
    # override) завжди перекриває Priority 2 (Apache service/config); при
    # invalid override — visible Error, БЕЗ silent fallback на auto-
    # discovery (той самий fail-closed принцип, що для BravoRoot вище).
    $bazaWwwOverride = if ($sourceOverrides.Contains('BAZA_WWW')) {
        [string]$sourceOverrides['BAZA_WWW']
    } else { $null }
    $bazaWwwPresence = $null
    $bazaWwwSource = 'None'
    # #301: 'Empty', коли <DocumentRoot>\BAZA існує, але порожній (як і для
    # компонентів з bravo.ini у Resolve-BRAVODiscoveryPathComponentPresence).
    $bazaWwwAbsenceKind = $null
    $bazaWwwEmptyPath = $null
    if (-not [string]::IsNullOrWhiteSpace($bazaWwwOverride)) {
        $overrides['BAZA_WWW'] = $true
        $bazaWwwSource = 'ExplicitOverride'
        if (-not (Test-BRAVOAbsolutePath -Path $bazaWwwOverride)) {
            $bazaWwwPresence = 'Error'
            $bazaWwwResolved = [pscustomobject]@{ Value = $null; Reason = "явний override discoverySettings.Sources.BAZA_WWW не є absolute шляхом: $bazaWwwOverride" }
        } elseif (-not ($bazaWwwProbe = Test-BRAVODiscoveryPathProbe -Path $bazaWwwOverride -PathType Container).Exists) {
            $bazaWwwPresence = 'Error'
            $bazaWwwResolved = [pscustomobject]@{ Value = $null; Reason = "явний override discoverySettings.Sources.BAZA_WWW вказує на каталог, якого не існує$(if ($bazaWwwProbe.Error) { " або недоступний ($($bazaWwwProbe.Error))" }): $bazaWwwOverride" }
        } else {
            $bazaWwwPresence = 'Present'
            $bazaWwwResolved = [pscustomobject]@{ Value = $bazaWwwOverride; Reason = 'явний override discoverySettings.Sources.BAZA_WWW' }
        }
    } elseif ($webRootAmbiguous) {
        # Кілька Apache-подібних служб із РІЗНИМИ виконуваними файлами —
        # неможливо визначити, чий саме DocumentRoot authoritative.
        # НЕ обираємо першу службу мовчки (на відміну від $webRoot/
        # $apacheDocumentRoot вище, які лишаються для діагностики
        # Reasons.WebRoot/Test-BRAVODiscoveryResult) — для самого значення
        # BAZA_WWW, яке реально споживає Archive/Health runtime, неоднозначність
        # має явно зупиняти auto-discovery.
        $bazaWwwPresence = 'Ambiguous'
        $bazaWwwResolved = [pscustomobject]@{ Value = $null; Reason = "кілька Apache-подібних служб з різними виконуваними файлами — неможливо визначити authoritative BAZA_WWW ($($distinctWebExecutables -join '; '))" }
    } elseif (-not [string]::IsNullOrWhiteSpace($apacheDocumentRoot)) {
        $bazaWwwCandidate = Join-BRAVODiscoveryPathLexical -Parent $apacheDocumentRoot -Child 'BAZA'
        $bazaWwwStructural = Test-BRAVOBazaWwwInstallation -Path $bazaWwwCandidate
        $bazaWwwSource = 'ApacheConfig'
        if ($bazaWwwStructural.Valid) {
            $bazaWwwPresence = 'Present'
            $bazaWwwResolved = [pscustomobject]@{ Value = $bazaWwwCandidate; Reason = $documentRootReason }
        } elseif ([string]$bazaWwwStructural.Kind -in @('Unreadable', 'Reparse')) {
            # Кандидат не вдалося прочитати (доступ/reparse/помилка) — це не
            # «Apache не хостить BAZA_WWW»: компонент не має права мовчки
            # зникнути з резервного копіювання.
            $bazaWwwPresence = 'Error'
            $bazaWwwResolved = [pscustomobject]@{ Value = $null; Reason = "BAZA_WWW не вдалося перевірити: $($bazaWwwStructural.Reason)" }
        } else {
            # Apache присутній і DocumentRoot реально резолвиться, але
            # <DocumentRoot>\BAZA не проходить структурну перевірку — це
            # означає "цей Apache не хостить BAZA_WWW", а НЕ помилку
            # discovery-механізму. Тому Absent, не Error (розділ 6 ТЗ:
            # сама наявність Apache не означає BAZA_WWW).
            $bazaWwwPresence = 'Absent'
            if ([string]$bazaWwwStructural.Kind -eq 'Empty') {
                $bazaWwwAbsenceKind = 'Empty'
                $bazaWwwEmptyPath = $bazaWwwCandidate
            }
            $bazaWwwResolved = [pscustomobject]@{ Value = $null; Reason = "Apache знайдено, DocumentRoot=$apacheDocumentRoot, але $($bazaWwwStructural.Reason) — BAZA_WWW на цьому Apache відсутній" }
        }
    } elseif (-not [string]::IsNullOrWhiteSpace($apacheServerRoot)) {
        # Apache-служба знайдена (однозначно), ServerRoot визначено, але
        # сам httpd.conf/DocumentRoot прочитати не вдалося — це поломка
        # discovery-механізму (config відсутній/malformed), а не законна
        # відсутність компонента.
        $bazaWwwPresence = 'Error'
        $bazaWwwResolved = [pscustomobject]@{ Value = $null; Reason = "BAZA_WWW не визначено: $documentRootReason" }
    } elseif ($serviceEnumerationFailed) {
        # #158 (етап 2): Apache-службу не знайдено ЛИШЕ тому, що перелік
        # служб Windows узагалі не вдалося прочитати. Відмова провайдера
        # discovery — це Error, а не підтверджена відсутність компонента.
        $bazaWwwPresence = 'Error'
        $bazaWwwResolved = [pscustomobject]@{ Value = $null; Reason = "BAZA_WWW не визначено: перелік служб Windows недоступний ($serviceEnumerationError)" }
    } else {
        $bazaWwwPresence = 'Absent'
        $bazaWwwResolved = [pscustomobject]@{ Value = $null; Reason = "BAZA_WWW не визначено: $documentRootReason" }
    }
    # --- ExchangeAPI: лише ідентифікація служби, шлях завжди з bravo.ini ---
    $exchangeApiServices = if (-not [string]::IsNullOrWhiteSpace($ExchangeApiServiceName)) {
        Find-BRAVOServiceByCandidates `
            -ServiceCandidates @($ExchangeApiServiceName) `
            -Services $Services
    } else {
        @()
    }

    $allServices = @($bravoServices) + @($webServices) + @($exchangeApiServices)

    # --- Presence-контракт для всіх компонентів (#158, етап 2) ---
    # Узагальнення моделі, що вже діяла для BAZA_WWW, на решту
    # компонентів: кожен отримує явний стан Present/Absent/Ambiguous/Error
    # з тими самими назвами полів і тією самою семантикою Reason. Це
    # ДІАГНОСТИЧНИЙ результат: правила enable/disable
    # (Test-BRAVODiscoveryResult) тут свідомо НЕ змінюються — fail-closed
    # споживання baseline — це етап 3. Сирі поля (*_SOURCE, BAZA_APP,
    # BRAVO_ROOT, WEB_ROOT) лишаються незмінними для наявних споживачів.
    $bravoRootIsExplicit = $overrides.Contains('BravoRoot')
    $webRootIsExplicit = $overrides.Contains('WebRoot')

    function Resolve-BRAVOIniComponentPresence {
        # MODEL/BLOG/BRAVOEXCH мають один і той самий провайдер (canonical
        # bravo.ini) і тому одну й ту саму таблицю станів:
        #   явний override            -> Present/Error за шляхом;
        #   ключ у bravo.ini          -> Present/Absent за шляхом;
        #   bravo.ini читається, ключа немає -> Absent (достовірна
        #       відсутність: інсталяція не оголошує цей компонент);
        #   bravo.ini недоступний     -> Error (провайдер не відповів,
        #       це НЕ підтверджена відсутність).
        param(
            [string]$Component,
            [object]$Resolved
        )

        if ($overrides.Contains($Component)) {
            return Resolve-BRAVODiscoveryPathComponentPresence -Component $Component `
                -Path ([string]$Resolved.Value) -Source 'ExplicitOverride' -Reason ([string]$Resolved.Reason)
        }
        # Ключ у bravo.ini є, але похідне значення порожнє (MODEL=lims без
        # каталожної частини): це не «ключа немає», а шлях без каталогу -
        # той самий шлях NoPath, що й для не-absolute значення.
        if (-not [string]::IsNullOrWhiteSpace([string]$Resolved.Value) -or
            [bool]$Resolved.FromIni) {
            return Resolve-BRAVODiscoveryPathComponentPresence -Component $Component `
                -Path ([string]$Resolved.Value) -Source 'BravoIni' -Reason ([string]$Resolved.Reason)
        }
        if ($null -eq $iniData) {
            return New-BRAVODiscoveryComponentPresence -Component $Component `
                -Presence 'Error' -Source 'None' -Reason ([string]$Resolved.Reason)
        }
        return New-BRAVODiscoveryComponentPresence -Component $Component `
            -Presence 'Absent' -Source 'None' -Reason ([string]$Resolved.Reason)
    }

    $components = [ordered]@{}

    $components['BRAVO_ROOT'] = $(
        if ($bravoRootIsExplicit) {
            Resolve-BRAVODiscoveryPathComponentPresence -Component 'BRAVO_ROOT' `
                -Path ([string]$bravoRoot) -Source 'ExplicitOverride' -Reason $bravoRootReason
        } elseif ($bravoRootAmbiguous) {
            New-BRAVODiscoveryComponentPresence -Component 'BRAVO_ROOT' -Presence 'Ambiguous' `
                -Source 'ServiceDiscovery' `
                -Reason "кілька служб BRAVO з різними виконуваними файлами — authoritative BRAVO_ROOT не визначено ($($distinctBravoExecutables -join '; '))"
        } elseif (-not [string]::IsNullOrWhiteSpace($bravoRoot)) {
            Resolve-BRAVODiscoveryPathComponentPresence -Component 'BRAVO_ROOT' `
                -Path ([string]$bravoRoot) -Source 'ServiceDiscovery' -Reason $bravoRootReason
        } elseif ($serviceEnumerationFailed) {
            New-BRAVODiscoveryComponentPresence -Component 'BRAVO_ROOT' -Presence 'Error' -Source 'None' `
                -Reason "перелік служб Windows недоступний ($serviceEnumerationError) — стан служби BRAVO не визначено"
        } else {
            New-BRAVODiscoveryComponentPresence -Component 'BRAVO_ROOT' -Presence 'Absent' -Source 'None' `
                -Reason $bravoRootReason
        }
    )

    $components['MODEL'] = Resolve-BRAVOIniComponentPresence -Component 'MODEL' -Resolved $modelResolved
    $components['BLOG'] = Resolve-BRAVOIniComponentPresence -Component 'BLOG' -Resolved $blogResolved
    $components['BRAVOEXCH'] = Resolve-BRAVOIniComponentPresence -Component 'BRAVOEXCH' -Resolved $bravoexchResolved

    $components['BAZA_APP'] = $(
        if ($overrides.Contains('BAZA_APP')) {
            Resolve-BRAVODiscoveryPathComponentPresence -Component 'BAZA_APP' `
                -Path ([string]$bazaAppResolved.Value) -Source 'ExplicitOverride' -Reason ([string]$bazaAppResolved.Reason)
        } elseif (-not [string]::IsNullOrWhiteSpace($iniInstallationRoot)) {
            # bravo.ini authoritative: неоднозначність служб на це не
            # впливає — шлях узято не зі служби.
            Resolve-BRAVODiscoveryPathComponentPresence -Component 'BAZA_APP' `
                -Path ([string]$bazaAppResolved.Value) -Source 'BravoIni' -Reason ([string]$bazaAppResolved.Reason)
        } elseif ($bravoRootAmbiguous -and -not $bravoRootIsExplicit) {
            # Єдине джерело для BAZA_APP — каталог служби BRAVO, а їх
            # кілька з різними виконуваними файлами. Сире поле BAZA_APP
            # (сумісність) і далі показує перший варіант для діагностики,
            # але presence НЕ має права називати це Present.
            New-BRAVODiscoveryComponentPresence -Component 'BAZA_APP' -Presence 'Ambiguous' `
                -Source 'ServiceDiscovery' `
                -Reason "кілька служб BRAVO з різними виконуваними файлами — authoritative BAZA_APP не визначено ($($distinctBravoExecutables -join '; '))"
        } elseif (-not [string]::IsNullOrWhiteSpace($bravoRoot)) {
            Resolve-BRAVODiscoveryPathComponentPresence -Component 'BAZA_APP' `
                -Path ([string]$bazaAppResolved.Value) `
                -Source $(if ($bravoRootIsExplicit) { 'ExplicitOverride' } else { 'ServiceDiscovery' }) `
                -Reason ([string]$bazaAppResolved.Reason)
        } elseif ($serviceEnumerationFailed -or $null -eq $iniData) {
            New-BRAVODiscoveryComponentPresence -Component 'BAZA_APP' -Presence 'Error' -Source 'None' `
                -Reason ([string]$bazaAppResolved.Reason)
        } else {
            New-BRAVODiscoveryComponentPresence -Component 'BAZA_APP' -Presence 'Absent' -Source 'None' `
                -Reason ([string]$bazaAppResolved.Reason)
        }
    )

    $components['WEB_ROOT'] = $(
        if ($webRootIsExplicit) {
            Resolve-BRAVODiscoveryPathComponentPresence -Component 'WEB_ROOT' `
                -Path ([string]$webRoot) -Source 'ExplicitOverride' -Reason $webRootReason
        } elseif ($webRootAmbiguous) {
            New-BRAVODiscoveryComponentPresence -Component 'WEB_ROOT' -Presence 'Ambiguous' `
                -Source 'ServiceDiscovery' `
                -Reason "кілька Apache-подібних служб з різними виконуваними файлами — authoritative WEB_ROOT не визначено ($($distinctWebExecutables -join '; '))"
        } elseif (-not [string]::IsNullOrWhiteSpace($webRoot)) {
            Resolve-BRAVODiscoveryPathComponentPresence -Component 'WEB_ROOT' `
                -Path ([string]$webRoot) -Source 'ServiceDiscovery' -Reason $webRootReason
        } elseif ($serviceEnumerationFailed) {
            New-BRAVODiscoveryComponentPresence -Component 'WEB_ROOT' -Presence 'Error' -Source 'None' `
                -Reason "перелік служб Windows недоступний ($serviceEnumerationError) — стан Apache-служби не визначено"
        } else {
            New-BRAVODiscoveryComponentPresence -Component 'WEB_ROOT' -Presence 'Absent' -Source 'None' `
                -Reason $webRootReason
        }
    )

    # BAZA_WWW уже має власний, раніше провалідований ланцюг пріоритетів —
    # тут його НЕ переобчислюємо, лише приводимо до спільної структури.
    $components['BAZA_WWW'] = New-BRAVODiscoveryComponentPresence -Component 'BAZA_WWW' `
        -Presence $bazaWwwPresence -Source $bazaWwwSource `
        -Path ([string]$bazaWwwResolved.Value) -Reason ([string]$bazaWwwResolved.Reason) `
        -AbsenceKind ([string]$bazaWwwAbsenceKind) -EmptyPath ([string]$bazaWwwEmptyPath)

    return [pscustomobject]@{
        BRAVO_ROOT = $bravoRoot
        WEB_ROOT = $webRoot
        # Явно, а не лише через Services: викликач (BRAVO.config) будував
        # би той самий фільтр за BravoWebCandidates вдруге, аби просто
        # залогувати, яка саме служба дала BAZA_WWW.
        WebServiceName = if ($null -ne $webServiceMatch) { [string]$webServiceMatch.Name } else { $null }
        WebServiceDisplayName = if ($null -ne $webServiceMatch) { [string]$webServiceMatch.DisplayName } else { $null }
        WebServiceExecutable = if ($null -ne $webServiceMatch) { [string]$webServiceMatch.ExecutablePath } else { $null }
        BravoIniPath = $bravoIniPath
        HttpdConfPath = $httpdConfPath
        MODEL_PROJECT_FILE = $modelProjectFile
        TRACE_FILE = $traceFile
        TRACE_FILE_OUTSIDE_INSTALLATION = $traceFileOutsideInstallation
        MODEL_SOURCE = $modelResolved.Value
        BLOG_SOURCE = $blogResolved.Value
        BRAVOEXCH_SOURCE = $bravoexchResolved.Value
        BAZA_APP = $bazaAppResolved.Value
        BAZA_WWW = $bazaWwwResolved.Value
        # Структурований Presence-контракт (Present/Absent/Ambiguous/Error)
        # — окремо від BAZA_WWW (сирий шлях, для сумісності з наявними
        # споживачами, $null у всіх трьох "непозитивних" станах). Source
        # показує, ЯКИЙ pathway дав значення (ExplicitOverride/ApacheConfig/
        # None), а не лише "чи присутній".
        BAZA_WWW_Presence = $bazaWwwPresence
        BAZA_WWW_Source = $bazaWwwSource
        # Presence-контракт для всіх компонентів (#158, етап 2). Ключ —
        # назва компонента, значення — {Component;Presence;Source;Path;
        # Reason}. Path непорожній лише для Present.
        Components = $components
        BACKUP_ROOT = $backupRootResolved.Value
        Services = $allServices
        Overrides = $overrides
        Ambiguous = @{
            BravoRoot = $bravoRootAmbiguous
            WebRoot = $webRootAmbiguous
        }
        Reasons = @{
            BravoRoot = $reasons["BravoRoot"]
            WebRoot = $reasons["WebRoot"]
            BravoIniPath = $reasons["BravoIniPath"]
            TRACE_FILE = $traceFileReason
            MODEL = $modelResolved.Reason
            BLOG = $blogResolved.Reason
            BRAVOEXCH = $bravoexchResolved.Reason
            BAZA_APP = $bazaAppResolved.Reason
            BAZA_WWW = $bazaWwwResolved.Reason
            BACKUP_ROOT = $backupRootResolved.Reason
        }
    }
}

function Write-BRAVODiscoveryPresenceReport {
    # Операторський вивід presence-контракту (#158, етап 2). Живе тут, а
    # не в BRAVO_SETUP.ps1, з двох причин: форму Components визначає цей
    # модуль (власник контракту), а кореневий entrypoint має лишатись
    # оркестрацією. Функція нічого не обчислює — лише форматує вже
    # готовий результат Resolve-BRAVOInstallationDiscovery.
    #
    # Колір — не декорація: Ambiguous і Error зобов'язані виглядати
    # інакше, ніж Absent, бо для оператора це різні дії (перевірити
    # вручну / полагодити discovery проти "компонента тут немає").
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][object]$DiscoveryResult
    )

    if (-not $DiscoveryResult.PSObject.Properties['Components'] -or
        -not ($DiscoveryResult.Components -is [System.Collections.IDictionary])) {
        return
    }

    Write-Host ''
    Write-Host ' PRESENCE КОМПОНЕНТІВ'
    foreach ($componentName in @($DiscoveryResult.Components.Keys)) {
        $entry = $DiscoveryResult.Components[$componentName]
        $presenceState = [string]$entry.Presence
        $presenceColor = switch ($presenceState) {
            'Present' { 'Green'; break }
            'Ambiguous' { 'Yellow'; break }
            'Error' { 'Red'; break }
            default { 'Gray' }
        }
        Write-Host ("  {0,-12}{1,-11}{2}" -f $componentName, $presenceState, [string]$entry.Source) -ForegroundColor $presenceColor
        # Reason друкуємо лише для непозитивних станів: для Present той
        # самий текст уже стоїть у блоці DISCOVERY поруч зі шляхом, а тут
        # він потрібен саме там, де оператор мусить щось зробити.
        if ($presenceState -ne 'Present' -and
            -not [string]::IsNullOrWhiteSpace([string]$entry.Reason)) {
            Write-Host ("               {0}" -f [string]$entry.Reason)
        }
    }
}

function Test-BRAVODiscoveryResult {
    # Validation за ТЗ: існування enabled source, існування/створюваність
    # destination, destination != source, destination не вкладений у
    # source, наявність bravo.ini якщо він потрібен (тобто жоден
    # Sources.*-override не заданий), непорожність значень з bravo.ini.
    # Повертає масив рядків-помилок (порожній масив == валідно); виклик,
    # що це критично (код 30), лишається за BRAVO.config.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][object]$DiscoveryResult,
        [hashtable]$EnabledComponents = @{},
        [hashtable]$DestinationPaths = @{}
    )

    $errors = New-Object System.Collections.Generic.List[string]

    # AUD-007 (аудит P1.1): неоднозначний BRAVO_ROOT/WEB_ROOT (кілька служб
    # із різними виконуваними файлами) не має мовчки давати "успішний"
    # backup не того джерела — блокуємо лише для реально увімкнених
    # компонентів, які від цього кореня залежать.
    if ($DiscoveryResult.PSObject.Properties['Ambiguous'] -and
        $DiscoveryResult.Ambiguous -is [System.Collections.IDictionary]) {
        $bravoRootDependents = @('MODEL', 'BLOG', 'BRAVOEXCH', 'BAZA_APP') |
            Where-Object { $EnabledComponents.Contains($_) -and [bool]$EnabledComponents[$_] }
        if ([bool]$DiscoveryResult.Ambiguous['BravoRoot'] -and @($bravoRootDependents).Count -gt 0) {
            $errors.Add("Знайдено кілька служб BRAVO з різними виконуваними файлами — BRAVO_ROOT неоднозначний (впливає на: $($bravoRootDependents -join ', ')). Задайте discoverySettings.BravoRoot вручну або приберіть зайву службу.")
        }
        if ([bool]$DiscoveryResult.Ambiguous['WebRoot'] -and
            $EnabledComponents.Contains('BAZA_WWW') -and [bool]$EnabledComponents['BAZA_WWW']) {
            $errors.Add("Знайдено кілька Apache-подібних служб з різними виконуваними файлами — WEB_ROOT неоднозначний (впливає на: BAZA_WWW). Задайте discoverySettings.WebRoot вручну або приберіть зайву службу.")
        }
    }

    # Канонічна мапа компонент -> поле результату discovery живе на рівні
    # модуля ($script:BRAVODiscoveryComponentSourceFields): її читає ще й
    # Test-BRAVODiscoveryComponentDrift, а дві копії цієї відповідності
    # розійшлися б рівно тоді, коли додасться новий компонент.
    $sourceFieldsByComponent = $script:BRAVODiscoveryComponentSourceFields

    foreach ($componentName in $sourceFieldsByComponent.Keys) {
        if (-not $EnabledComponents.Contains($componentName) -or
            -not [bool]$EnabledComponents[$componentName]) {
            continue
        }
        $sourceFieldName = $sourceFieldsByComponent[$componentName]
        $sourceValue = $DiscoveryResult.$sourceFieldName
        if ([string]::IsNullOrWhiteSpace([string]$sourceValue)) {
            $errors.Add("Джерело '$componentName' увімкнено, але шлях не визначено (немає explicit override або canonical discovery value).")
            continue
        }
        $sourceForTest = ([string]$sourceValue).TrimEnd("*", "\")
        $sourceProbe = Test-BRAVODiscoveryPathProbe -Path $sourceForTest
        if (-not $sourceProbe.Exists) {
            $errors.Add("Джерело '$componentName' увімкнено, але шлях не існує$(if ($sourceProbe.Error) { " або недоступний ($($sourceProbe.Error))" }): $sourceValue")
        }
    }

    foreach ($componentName in $DestinationPaths.Keys) {
        # #282: вимкнений (або не встановлений на сервері) компонент не має
        # каталогу призначення, тому його й не перевіряємо.
        if ($sourceFieldsByComponent.Contains($componentName) -and
            (-not $EnabledComponents.Contains($componentName) -or
                -not [bool]$EnabledComponents[$componentName])) {
            continue
        }
        $destinationValue = [string]$DestinationPaths[$componentName]
        if ([string]::IsNullOrWhiteSpace($destinationValue)) {
            continue
        }
        $destinationProbe = Test-BRAVODiscoveryPathProbe -Path $destinationValue -PathType Container
        if (-not $destinationProbe.Exists) {
            # #282: перевірка нічого не створює (контракт -ValidateOnly).
            # Каталог створить перший справжній прогін; тут достатньо, щоб
            # існував найближчий батьківський каталог (диск або корінь).
            # Помилка перевірки (недосяжний UNC тощо) - це проблема, а не
            # «каталогу ще немає»: вищий існуючий предок не приймається, а обхід
            # зупиняється на першій помилці (без серії SMB-таймаутів).
            if ($destinationProbe.Error) {
                $errors.Add("Каталог призначення '$componentName' недоступний ($($destinationProbe.Error)): $destinationValue")
                continue
            }
            $existingAncestor = $null
            $ancestorProbeFailure = $null
            try {
                $ancestorCandidate = Split-Path -Path $destinationValue -Parent
                while (-not [string]::IsNullOrWhiteSpace($ancestorCandidate)) {
                    $ancestorProbe = Test-BRAVODiscoveryPathProbe -Path $ancestorCandidate -PathType Container
                    if ($ancestorProbe.Error) {
                        $ancestorProbeFailure = "батьківський каталог '$ancestorCandidate' недоступний ($($ancestorProbe.Error))"
                        break
                    }
                    if ($ancestorProbe.Exists) {
                        $existingAncestor = $ancestorCandidate
                        break
                    }
                    $nextCandidate = Split-Path -Path $ancestorCandidate -Parent
                    if ([string]::Equals($nextCandidate, $ancestorCandidate, [StringComparison]::OrdinalIgnoreCase)) { break }
                    $ancestorCandidate = $nextCandidate
                }
            } catch {
                $existingAncestor = $null
            }
            if ($null -ne $ancestorProbeFailure) {
                $errors.Add("Каталог призначення '$componentName' не існує, а $ancestorProbeFailure`: $destinationValue")
                continue
            }
            if ($null -eq $existingAncestor) {
                $errors.Add("Каталог призначення '$componentName' не існує, і жоден його батьківський каталог недоступний: $destinationValue")
                continue
            }
        }
        if ($sourceFieldsByComponent.Contains($componentName)) {
            $sourceFieldName = $sourceFieldsByComponent[$componentName]
            $sourceValue = ([string]$DiscoveryResult.$sourceFieldName).TrimEnd("*", "\")
            if (-not [string]::IsNullOrWhiteSpace($sourceValue)) {
                $normalizedSource = $sourceValue.TrimEnd("\").ToLowerInvariant()
                $normalizedDestination = $destinationValue.TrimEnd("\").ToLowerInvariant()
                if ($normalizedSource -eq $normalizedDestination) {
                    $errors.Add("Каталог призначення '$componentName' збігається з джерелом: $destinationValue")
                } elseif ($normalizedDestination.StartsWith($normalizedSource + "\")) {
                    $errors.Add("Каталог призначення '$componentName' вкладений у джерело: $destinationValue всередині $sourceValue")
                }
            }
        }
    }

    # Звичайний масив, БЕЗ унарної коми і БЕЗ -NoEnumerate: обидва
    # трюки ламають один із двох стилів виклику (пряме присвоєння vs
    # виклик, обгорнутий у @(...) на боці клієнта). Контракт цієї функції
    # — виклик ЗАВЖДИ обгортається @(...) на боці клієнта (як і
    # BRAVO_SETUP.ps1 та BRAVO_SELF_TEST.ps1 уже роблять); це коректно
    # відновлює масив для 0, 1 і N елементів під Set-StrictMode -Version 2.0
    # на Windows PowerShell 5.1.
    return $errors.ToArray()
}

$script:BRAVODiscoveryComponentSourceFields = [ordered]@{
    MODEL = 'MODEL_SOURCE'
    BLOG = 'BLOG_SOURCE'
    BRAVOEXCH = 'BRAVOEXCH_SOURCE'
    BAZA_APP = 'BAZA_APP'
    BAZA_WWW = 'BAZA_WWW'
}

# Canonical механізм підтвердження baseline. Рядок згадується в кожному
# повідомленні про дрейф, тому він тут один — нову команду під це НЕ
# вигадуємо, -ConfirmDiscoveryBaseline уже існує й задокументований.
$script:BRAVODiscoveryConfirmBaselineCommand = '.\BRAVO_SETUP.ps1 -Action Test -ValidateOnly -ConfirmDiscoveryBaseline'

$script:BRAVODiscoveryBaselineFields = @(
    'BRAVO_ROOT', 'WEB_ROOT', 'MODEL_SOURCE', 'BLOG_SOURCE',
    'BRAVOEXCH_SOURCE', 'BAZA_APP', 'BAZA_WWW', 'BACKUP_ROOT'
)

$script:BRAVODiscoveryBaselineFileName = 'DISCOVERY_BASELINE.json'

function Get-BRAVODiscoveryAbsenceKind {
    # AbsenceKind presence-запису (#301) або $null. Синтетичні й старі
    # записи поля не мають, тому читання безпечне під StrictMode.
    param([object]$Entry)

    if ($null -eq $Entry) { return $null }
    $property = $Entry.PSObject.Properties['AbsenceKind']
    if ($null -eq $property -or [string]::IsNullOrWhiteSpace([string]$property.Value)) { return $null }
    return [string]$property.Value
}

function New-BRAVODiscoveryDriftFinding {
    # Спільна структура знахідки дрейфу (#158, етап 3). Severity:
    # 'Error' зупиняє прогін, 'Info' пояснює легітимний стан, 'Warning'
    # (#301, рішення власника 2026-10-07) - компонент пропущено без
    # зупинки, але оператор має це бачити на кожному прогоні.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Component,
        [Parameter(Mandatory = $true)][ValidateSet('Error', 'Warning', 'Info')][string]$Severity,
        [string]$Presence = 'Unknown',
        [string]$BaselineSource,
        [Parameter(Mandatory = $true)][string]$Message
    )

    return [pscustomobject]@{
        Component = $Component
        Severity = $Severity
        Presence = $Presence
        BaselineSource = $BaselineSource
        Message = $Message
    }
}

function Test-BRAVODiscoveryComponentDrift {
    # #158 (етап 3): компонент, який РАНІШЕ був підтверджений у baseline,
    # не має права тихо зникнути з backup set. Це рішення про склад
    # прогону, тому воно живе поруч із presence-контрактом і baseline, а
    # не в кожному entrypoint окремо.
    #
    # Матриця (лише для УВІМКНЕНИХ компонентів):
    #
    #   Present                          -> компонент активний, знахідки немає
    #   Absent  + у baseline немає       -> Info (легітимна відсутність)
    #   Absent  + у baseline є           -> Error (fail-closed)
    #   Absent (каталог порожній, #301)  -> Info, або Warning, якщо в
    #                                       baseline є (рішення власника
    #                                       2026-10-07: не блокує)
    #   Ambiguous                        -> Error (fail-closed)
    #   Error                            -> Error (fail-closed)
    #   вимкнено в конфігурації           -> Info (свідома політика оператора)
    #
    # Інваріант, заради якого все це існує: "не знайшли" НІКОЛИ не означає
    # "значить не треба backup", якщо компонент був у baseline. Перший
    # запуск (baseline ще немає) не перетворює всі компоненти на зниклі —
    # порожній baseline не містить жодного підтвердження.
    #
    # Ambiguous/Error блокують і БЕЗ baseline: це не "зник", це "не можемо
    # визначити", а тиха неповна копія гірша за керовану помилку.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][object]$DiscoveryResult,
        # Уже прочитаний baseline (об'єкт із Import-BRAVODiscoveryBaseline)
        # або $null, якщо його ще немає. Читання файлу лишається за
        # Import-BRAVODiscoveryBaseline — другого читача не вводимо.
        [object]$Baseline,
        # Source з Import-BRAVODiscoveryBaseline: Canonical /
        # MigratedFromLegacy / None / Unreadable.
        [string]$BaselineSourceKind = 'None',
        [hashtable]$EnabledComponents = @{}
    )

    $findings = New-Object System.Collections.Generic.List[object]
    $confirmHint = "Якщо зміна легітимна — підтвердіть новий baseline: $script:BRAVODiscoveryConfirmBaselineCommand"

    if ([string]$BaselineSourceKind -eq 'Unreadable') {
        # Пошкоджений baseline НЕ дорівнює "baseline немає": мовчазний
        # відкат на "перший запуск" знецінив би весь захист рівно тоді,
        # коли він потрібен. Стан невідомий -> fail-closed.
        $findings.Add((New-BRAVODiscoveryDriftFinding `
            -Component 'BASELINE' -Severity 'Error' -Presence 'Error' `
            -Message ("Підтверджений discovery baseline непридатний до читання, тому неможливо " +
                "встановити, чи зник раніше підтверджений компонент. Прогін зупинено. $confirmHint")))
    }

    if (-not $DiscoveryResult.PSObject.Properties['Components'] -or
        -not ($DiscoveryResult.Components -is [System.Collections.IDictionary])) {
        # Presence-контракт недоступний — оцінити склад джерел нічим.
        $findings.Add((New-BRAVODiscoveryDriftFinding `
            -Component 'BASELINE' -Severity 'Error' -Presence 'Error' `
            -Message ('Результат discovery не містить presence-контракту (поле Components), ' +
                'тому склад backup set перевірити неможливо.')))
        return $findings.ToArray()
    }

    foreach ($componentName in $script:BRAVODiscoveryComponentSourceFields.Keys) {
        $isEnabled = ($EnabledComponents.Contains($componentName) -and
            [bool]$EnabledComponents[$componentName])
        if (-not $isEnabled) {
            # Explicit Disabled — свідома політика оператора, а не дрейф.
            # Саме тому ця гілка стоїть ПЕРЕД будь-яким читанням presence:
            # вимкнений компонент не має права зупинити прогін навіть у
            # стані Ambiguous/Error.
            $findings.Add((New-BRAVODiscoveryDriftFinding `
                -Component $componentName -Severity 'Info' -Presence 'Disabled' `
                -Message "Компонент '$componentName' пропущено: вимкнено явною конфігурацією оператора."))
            continue
        }

        $componentEntry = $DiscoveryResult.Components[$componentName]
        $presence = if ($null -ne $componentEntry) { [string]$componentEntry.Presence } else { 'Error' }
        $presenceReason = if ($null -ne $componentEntry) { [string]$componentEntry.Reason } else { 'запису presence для компонента немає' }

        $baselineFieldName = [string]$script:BRAVODiscoveryComponentSourceFields[$componentName]
        $baselineValue = $null
        if ($null -ne $Baseline -and $Baseline.PSObject.Properties[$baselineFieldName]) {
            $baselineValue = [string]$Baseline.$baselineFieldName
        }
        $wasConfirmed = -not [string]::IsNullOrWhiteSpace($baselineValue)

        if ($presence -eq 'Present') {
            continue
        }

        if ($presence -eq 'Absent' -and
            (Get-BRAVODiscoveryAbsenceKind -Entry $componentEntry) -eq 'Empty') {
            # #301: каталог існує, але порожній (новий BLOG, порожня черга
            # BEXCH). Це не зникнення інсталяції, тому прогін не зупиняється.
            # Раніше підтверджений компонент дає Warning на кожному прогоні:
            # каталог, що раптом спорожнів, лишається видимим.
            if ($wasConfirmed) {
                $findings.Add((New-BRAVODiscoveryDriftFinding `
                    -Component $componentName -Severity 'Warning' -Presence $presence `
                    -BaselineSource $baselineValue `
                    -Message ("Компонент '$componentName' раніше був підтверджений у baseline (джерело: " +
                        "$baselineValue), а зараз його каталог порожній ($presenceReason). Компонент пропущено " +
                        'в цьому прогоні без помилки; попередження повторюватиметься, доки в каталозі не ' +
                        "з'являться дані. $confirmHint")))
            } else {
                $findings.Add((New-BRAVODiscoveryDriftFinding `
                    -Component $componentName -Severity 'Info' -Presence $presence `
                    -Message ("Компонент '$componentName' пропущено: його каталог порожній і в baseline " +
                        "раніше не підтверджувався ($presenceReason).")))
            }
            continue
        }

        if ($presence -eq 'Absent') {
            if ($wasConfirmed) {
                $findings.Add((New-BRAVODiscoveryDriftFinding `
                    -Component $componentName -Severity 'Error' -Presence $presence `
                    -BaselineSource $baselineValue `
                    -Message ("Компонент '$componentName' раніше був підтверджений у baseline (джерело: " +
                        "$baselineValue), а зараз має presence-стан 'Absent' ($presenceReason). " +
                        'Склад backup set змінився: цей компонент більше не потрапляє в резервну копію. ' +
                        "$confirmHint")))
            } else {
                $findings.Add((New-BRAVODiscoveryDriftFinding `
                    -Component $componentName -Severity 'Info' -Presence $presence `
                    -Message ("Компонент '$componentName' увімкнено, але джерело достовірно відсутнє й " +
                        "у baseline раніше не підтверджувалось ($presenceReason).")))
            }
            continue
        }

        # Ambiguous і Error: стан джерела невідомий. Baseline тут нічого не
        # змінює — підтверджене раніше джерело лише додає деталі до
        # повідомлення.
        $ambiguousOrErrorMessage = if ($presence -eq 'Ambiguous') {
            "Компонент '$componentName' увімкнено, але джерело неоднозначне ($presenceReason). " +
                'Обрати кандидата автоматично заборонено: резервна копія не того джерела виглядала б успішною.'
        } else {
            "Компонент '$componentName' увімкнено, але стан джерела визначити не вдалося ($presenceReason). " +
                "'Не вдалося визначити' не дорівнює 'відсутній'."
        }
        if ($wasConfirmed) {
            $ambiguousOrErrorMessage += " Раніше підтверджене джерело: $baselineValue."
        }
        $findings.Add((New-BRAVODiscoveryDriftFinding `
            -Component $componentName -Severity 'Error' -Presence $presence `
            -BaselineSource $baselineValue `
            -Message ($ambiguousOrErrorMessage + " Прогін зупинено. $confirmHint")))
    }

    # Той самий контракт повернення, що й у Test-BRAVODiscoveryResult:
    # звичайний масив, викликач обгортає @(...) сам.
    return $findings.ToArray()
}

# Компоненти, без яких інсталяція не є легітимною: їхня відсутність на
# сервері — завжди помилка, навіть без baseline, а не «не встановлено».
$script:BRAVOBackupMandatoryComponents = @('MODEL')

function Resolve-BRAVOBackupComponentScope {
    # Склад backup set за наявністю компонентів на сервері (рішення
    # власника 2026-10-01, опис дизайну у CHANGELOG).
    #
    # Прапорець компонента в componentSettings означає «копіювати, ЯКЩО
    # компонент є на сервері». Фактичний склад визначають presence-контракт
    # discovery і підтверджений baseline. Матриця дрейфу лишається
    # канонічною в Test-BRAVODiscoveryComponentDrift — тут вона лише
    # перекладається в рішення «копіювати / пропустити / зупинити»:
    #
    #   вимкнено в конфігурації             -> DisabledByConfig (Info)
    #   Present                             -> Planned
    #   Absent  + у baseline немає          -> NotInstalled     (Info, пропуск без помилки)
    #   Absent  + у baseline є              -> Missing          (Error, як і раніше)
    #   Absent  обов'язкового компонента    -> Missing          (Error, навіть без baseline)
    #   Absent  + baseline немає + компонент мав архів в останній COMPLETE
    #           generation (-PreviousCompleteComponents) -> Missing (Error):
    #           другий доказ присутності для серверів, що бекапилися до
    #           появи baseline; зниклий компонент не стає «не встановленим»
    #   Ambiguous / Error                   -> Unknown          (Error, як і раніше)
    #   Absent, каталог існує, але порожній (#301, рішення власника
    #           2026-10-07)                 -> EmptySource (пропуск без помилки:
    #           Info, або Warning, якщо компонент раніше був у baseline чи в
    #           останній COMPLETE generation); обов'язковий MODEL - Missing
    #
    # Інваріант #158 не послаблено: раніше підтверджений компонент не має
    # права тихо зникнути, а «не вдалося визначити» не дорівнює «немає».
    # Послаблено лише одне: увімкнений за замовчуванням компонент, якого на
    # цьому сервері ніколи не було, більше не валить нічний прогін.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][object]$DiscoveryResult,
        [object]$Baseline,
        [string]$BaselineSourceKind = 'None',
        [hashtable]$EnabledComponents = @{},
        # Компоненти, що мали архів в останній COMPLETE generation (з її
        # manifest). Працює лише коли baseline ще немає ('None'): на такому
        # сервері це єдиний доказ, що компонент раніше був. Коли baseline
        # є, його вміст (зокрема свідома зміна оператором) головніший.
        [string[]]$PreviousCompleteComponents = @(),
        # Час (UTC) того COMPLETE manifest. З ним доказ діє й тоді, коли
        # baseline є, але старіший за manifest і не містить компонента
        # (baseline створено до того, як компонент з'явився). Без цього
        # параметра доказ діє лише за відсутнього baseline.
        [Nullable[datetime]]$PreviousCompleteAt
    )

    $driftFindings = @(Test-BRAVODiscoveryComponentDrift `
        -DiscoveryResult $DiscoveryResult `
        -Baseline $Baseline `
        -BaselineSourceKind $BaselineSourceKind `
        -EnabledComponents $EnabledComponents)

    $findings = New-Object System.Collections.Generic.List[object]
    foreach ($finding in $driftFindings) {
        if ([string]$finding.Component -eq 'BASELINE') {
            $findings.Add($finding)
        }
    }

    $scopes = [ordered]@{}
    $planned = New-Object System.Collections.Generic.List[string]
    $notInstalled = New-Object System.Collections.Generic.List[string]
    $emptySource = New-Object System.Collections.Generic.List[string]
    # EmptySource, доказ присутності якого є лише в останньому COMPLETE
    # manifest: Update-BRAVODiscoveryBaselineFromScope переносить його в
    # baseline, бо наступна generation цей компонент уже не містить, і без
    # baseline Warning зник би після першого прогону.
    $emptySourceRetained = New-Object System.Collections.Generic.List[string]
    $effectiveEnabled = @{}
    $confirmHint = "Якщо зміна легітимна — підтвердіть новий baseline: $script:BRAVODiscoveryConfirmBaselineCommand"

    foreach ($componentName in $script:BRAVODiscoveryComponentSourceFields.Keys) {
        $componentFinding = @($driftFindings | Where-Object {
            [string]$_.Component -eq $componentName
        } | Select-Object -First 1)
        $isEnabled = ($EnabledComponents.Contains($componentName) -and
            [bool]$EnabledComponents[$componentName])

        $scope = 'Planned'
        if (-not $isEnabled) {
            $scope = 'DisabledByConfig'
        } elseif ($componentFinding.Count -gt 0) {
            $finding = $componentFinding[0]
            if ([string]$finding.Severity -eq 'Error') {
                $scope = $(if ([string]$finding.Presence -eq 'Absent') { 'Missing' } else { 'Unknown' })
            } elseif ([string]$finding.Presence -eq 'Absent') {
                $scope = 'NotInstalled'
            }
        }

        $baselineBlankForComponent = ([string]$BaselineSourceKind -eq 'None')
        if (-not $baselineBlankForComponent -and $null -ne $PreviousCompleteAt -and $null -ne $Baseline) {
            # Baseline старіший за COMPLETE manifest: компонент міг з'явитись
            # після нього, і порожнє поле baseline ще нічого не доводить.
            $savedAtProperty = $Baseline.PSObject.Properties['SavedAt']
            $savedAt = [datetime]::MinValue
            if ($null -ne $savedAtProperty -and
                [datetime]::TryParse([string]$savedAtProperty.Value, [ref]$savedAt) -and
                $savedAt.ToUniversalTime() -lt ([datetime]$PreviousCompleteAt).ToUniversalTime()) {
                $baselineBlankForComponent = $true
            }
        }
        $previouslyBackedUp = ($scope -eq 'NotInstalled' -and
            $baselineBlankForComponent -and
            @($PreviousCompleteComponents) -contains $componentName)

        # #301: оголошений каталог існує, але порожній. Компонент пропускається
        # (у списку NotInstalled для споживачів, scope EmptySource); якщо він
        # раніше мав дані (baseline або останній COMPLETE manifest) - Warning.
        $absenceKind = Get-BRAVODiscoveryAbsenceKind -Entry $DiscoveryResult.Components[$componentName]
        if ($scope -eq 'NotInstalled' -and $absenceKind -eq 'Empty' -and
            $script:BRAVOBackupMandatoryComponents -notcontains $componentName) {
            $scope = 'EmptySource'
            $emptyFinding = $(if ($componentFinding.Count -gt 0) { $componentFinding[0] } else { $null })
            if ($null -ne $emptyFinding -and [string]$emptyFinding.Severity -eq 'Warning') {
                $findings.Add($emptyFinding)
            } elseif ($previouslyBackedUp) {
                $emptySourceRetained.Add($componentName)
                $findings.Add((New-BRAVODiscoveryDriftFinding `
                    -Component $componentName -Severity 'Warning' -Presence 'Absent' `
                    -Message ("Компонент '$componentName' мав архів в останній COMPLETE generation, а зараз його " +
                        "каталог порожній ($([string]$DiscoveryResult.Components[$componentName].Reason)). Компонент " +
                        "пропущено в цьому прогоні без помилки; попередження повторюватиметься, доки в каталозі " +
                        "не з'являться дані. $confirmHint")))
            } elseif ($null -ne $emptyFinding) {
                $findings.Add($emptyFinding)
            }
            $scopes[$componentName] = $scope
            $notInstalled.Add($componentName)
            $emptySource.Add($componentName)
            $effectiveEnabled[$componentName] = $false
            continue
        }

        # Оголошене джерело (bravo.ini/служба/override), яке не вдалося
        # підтвердити, не може бути «не встановлено»: NotInstalled лише коли
        # джерело не оголошено (Source 'None') або Apache не хостить BAZA.
        $declaredEntry = $DiscoveryResult.Components[$componentName]
        $declaredSourceName = $(if ($null -ne $declaredEntry) { [string]$declaredEntry.Source } else { 'None' })
        if ($scope -eq 'NotInstalled' -and
            $declaredSourceName -in @('BravoIni', 'ServiceDiscovery', 'ExplicitOverride')) {
            $scope = 'Missing'
            $findings.Add((New-BRAVODiscoveryDriftFinding `
                -Component $componentName -Severity 'Error' -Presence 'Absent' `
                -Message ("Джерело компонента '$componentName' оголошене ($declaredSourceName), але недоступне: " +
                    "$([string]$declaredEntry.Reason). Недоступне оголошене джерело не вважається 'не встановленим' - " +
                    "компонент не виключається з резервного копіювання. $confirmHint")))
            $scopes[$componentName] = $scope
            $effectiveEnabled[$componentName] = $isEnabled
            continue
        }

        if ($previouslyBackedUp -and $script:BRAVOBackupMandatoryComponents -notcontains $componentName) {
            $scope = 'Missing'
            $entry = $DiscoveryResult.Components[$componentName]
            $reason = $(if ($null -ne $entry) { [string]$entry.Reason } else { 'запису presence для компонента немає' })
            $findings.Add((New-BRAVODiscoveryDriftFinding `
                -Component $componentName -Severity 'Error' -Presence 'Absent' `
                -Message ("Компонент '$componentName' мав архів в останній COMPLETE generation, але на сервері його " +
                    "тепер не знайдено ($reason), а baseline ще немає. Раніше резервований компонент не може тихо " +
                    "зникнути, тому це помилка, а не 'не встановлено'. $confirmHint")))
        } elseif ($scope -eq 'NotInstalled' -and $script:BRAVOBackupMandatoryComponents -contains $componentName) {
            $scope = 'Missing'
            $entry = $DiscoveryResult.Components[$componentName]
            $reason = $(if ($null -ne $entry) { [string]$entry.Reason } else { 'запису presence для компонента немає' })
            $findings.Add((New-BRAVODiscoveryDriftFinding `
                -Component $componentName -Severity 'Error' -Presence 'Absent' `
                -Message ("Обов'язковий компонент '$componentName' увімкнено, але на сервері його не знайдено " +
                    "($reason). Без нього інсталяція не є легітимною, тому це помилка, а не 'не встановлено'. " +
                    "Перевірте discovery (bravo.ini / discoverySettings.Sources.$componentName). $confirmHint")))
        } elseif ($scope -eq 'NotInstalled') {
            $findings.Add((New-BRAVODiscoveryDriftFinding `
                -Component $componentName -Severity 'Info' -Presence 'Absent' `
                -Message ("Компонент '$componentName' на цьому сервері не встановлено: пропущено без помилки, " +
                    "каталоги для нього не створюються.")))
        } elseif ($componentFinding.Count -gt 0) {
            $findings.Add($componentFinding[0])
        }

        $scopes[$componentName] = $scope
        if ($scope -eq 'Planned') { $planned.Add($componentName) }
        if ($scope -eq 'NotInstalled') { $notInstalled.Add($componentName) }
        $effectiveEnabled[$componentName] = ($isEnabled -and $scope -ne 'NotInstalled')
    }

    # Порожній склад: усе, що увімкнено, на сервері не встановлено. «Успіх
    # без жодного архіву» гірший за керовану помилку.
    $anyEnabled = @($EnabledComponents.Keys | Where-Object { [bool]$EnabledComponents[$_] }).Count -gt 0
    $hasError = @($findings | Where-Object { [string]$_.Severity -eq 'Error' }).Count -gt 0
    $emptyComposition = ($anyEnabled -and $planned.Count -eq 0 -and -not $hasError)
    if ($emptyComposition) {
        # #413 (п.4): $notInstalled включає й EmptySource (каталог є, але
        # порожній) — «не встановлено» для такого компонента неточне.
        # Повідомлення називає ці компоненти окремо, коли вони є.
        $emptyCompositionMessage = "Жоден увімкнений компонент не встановлено на цьому сервері (" +
            ($notInstalled.ToArray() -join ', ') + ')'
        if ($emptySource.Count -gt 0) {
            $emptyCompositionMessage += (" — з них каталог джерела існує, але порожній: " +
                ($emptySource.ToArray() -join ', '))
        }
        $emptyCompositionMessage += '. Резервної копії не буде, прогін зупинено.'
        $findings.Add((New-BRAVODiscoveryDriftFinding `
            -Component 'BASELINE' -Severity 'Error' -Presence 'Absent' `
            -Message $emptyCompositionMessage))
    }

    return [pscustomobject]@{
        Components = $scopes
        Planned = $planned.ToArray()
        NotInstalled = $notInstalled.ToArray()
        EmptySource = $emptySource.ToArray()
        EmptySourceRetained = $emptySourceRetained.ToArray()
        # Час COMPLETE manifest, на якому тримається EmptySourceRetained
        # ($null, якщо доказ узято за відсутнього baseline). За ним
        # Update-BRAVODiscoveryBaselineFromScope розпізнає baseline,
        # підтверджений оператором уже після цього рішення.
        EmptySourceEvidenceAt = $PreviousCompleteAt
        EffectiveEnabledComponents = $effectiveEnabled
        EmptyComposition = $emptyComposition
        Findings = $findings.ToArray()
    }
}

function Get-BRAVODiscoveryBaselinePath {
    <#
    .SYNOPSIS
        Canonical шлях machine state для discovery baseline (#158, етап 1).
    .DESCRIPTION
        Baseline — це МАШИННИЙ СТАН, а не журнал: він описує підтверджений
        оператором склад джерел, а не хід прогону. Його місце —
        %ProgramData%\BRAVO\State, поруч з рештою стану (operation lock,
        BRAVO_RESTORE_STATE.json, quiescence-маркер), а не
        <RuntimeRoot>\LOGS.

        Практичний наслідок, а не лише охайність: чиста інсталяція комплекту
        в ІНШИЙ каталог раніше лишала baseline позаду разом із захистом,
        який він дає, — новий RuntimeRoot бачив «перший запуск» і будь-який
        зниклий компонент виглядав легітимно відсутнім.

        Корінь стану сюди ПЕРЕДАЄТЬСЯ ($global:stateRoot, який обчислює
        canonical Resolve-BRAVOConfigurationDerivation), а не виводиться
        тут удруге з %ProgramData%: політика розташування машинного стану
        має одного власника.

        ACL цього каталогу теж не наша справа: Protect-BRAVOMachineStateRoot
        (BRAVO.System) уже зміцнює ВЕСЬ State-корінь, і baseline потрапляє
        під той самий захист автоматично.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory = $true)][string]$StateRoot)

    if ([string]::IsNullOrWhiteSpace($StateRoot)) {
        throw 'Get-BRAVODiscoveryBaselinePath: StateRoot не може бути порожнім.'
    }
    return (Join-Path $StateRoot $script:BRAVODiscoveryBaselineFileName)
}

function Get-BRAVODiscoveryLegacyBaselinePath {
    <#
    .SYNOPSIS
        Шлях baseline до етапу 1 — <RuntimeRoot>\LOGS (#158).
    .DESCRIPTION
        Потрібен рівно для міграції й діагностики. Нові записи сюди не
        робляться ніколи; існує тому, що на працюючих серверах baseline
        лежить саме тут, і оновлення комплекту не сміє його втратити.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory = $true)][string]$RuntimeRoot)

    if ([string]::IsNullOrWhiteSpace($RuntimeRoot)) {
        throw 'Get-BRAVODiscoveryLegacyBaselinePath: RuntimeRoot не може бути порожнім.'
    }
    return (Join-Path $RuntimeRoot (Join-Path 'LOGS' $script:BRAVODiscoveryBaselineFileName))
}

function Write-BRAVODiscoveryBaselineTextAtomic {
    # Приватний: атомарний запис файлу машинного стану.
    #
    # Той самий патерн, що Write-BRAVOOperationStatus (BRAVO.Status):
    # тимчасовий файл -> [IO.File]::Replace (або ::Move, коли цілі ще
    # немає) -> прибирання в finally. Друга, несумісна реалізація тут не
    # вводиться; повторно використано саме послідовність, а не скопійовано
    # функцію, бо Status пише СВІЙ формат статусу операції, а не довільний
    # текст стану.
    #
    # Навіщо взагалі атомарність: перерваний запис (живлення, kill) лишав
    # би baseline напівзаписаним, а пошкоджений baseline — це втрата саме
    # того доказу, заради якого він існує.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$Text
    )

    $directory = Split-Path -Path $Path -Parent
    if (-not [string]::IsNullOrWhiteSpace($directory) -and -not [IO.Directory]::Exists($directory)) {
        [void][IO.Directory]::CreateDirectory($directory)
    }

    $temporaryPath = Join-Path $directory ('.DISCOVERY_BASELINE_{0}.tmp' -f [guid]::NewGuid().ToString('N'))
    $backupPath = Join-Path $directory ('.DISCOVERY_BASELINE_{0}.bak' -f [guid]::NewGuid().ToString('N'))
    $replaced = $false
    try {
        [IO.File]::WriteAllText($temporaryPath, $Text, (New-Object Text.UTF8Encoding($false)))
        if ([IO.File]::Exists($Path)) {
            [IO.File]::Replace($temporaryPath, $Path, $backupPath)
            $replaced = $true
        } else {
            [IO.File]::Move($temporaryPath, $Path)
        }
    } finally {
        if ([IO.File]::Exists($temporaryPath)) { [IO.File]::Delete($temporaryPath) }
        if ($replaced -and [IO.File]::Exists($backupPath)) {
            Remove-Item -LiteralPath $backupPath -Force -ErrorAction SilentlyContinue
        }
    }
}

function Import-BRAVODiscoveryBaseline {
    <#
    .SYNOPSIS
        Читає baseline з canonical machine state, за потреби мігрувавши
        його з legacy-розташування в LOGS (#158, етап 1).
    .DESCRIPTION
        Порядок строгий:

          1. canonical існує -> використовується він; legacy не читається
             взагалі (canonical завжди виграє);
          2. canonical відсутній, legacy існує і читається -> вміст
             переноситься в canonical АТОМАРНО і ДОСЛІВНО, далі
             використовується canonical;
          3. немає жодного -> перший запуск. Це НЕ пошкодження і НЕ дрейф;
          4. legacy пошкоджений -> проблема повідомляється, міграції немає;
             оригінал не чіпається;
          5. canonical пошкоджений -> fail closed: повідомляється проблема,
             і функція НЕ відкочується ні на legacy, ні на «перший запуск».
             Мовчазний відкат означав би «baseline немає» -> «дрейфу немає»
             -> зниклий компонент виглядав би легітимно відсутнім. Саме це
             найгірший клас відмови для інструменту резервного копіювання,
             тому пошкоджений canonical лишається ВИДИМОЮ проблемою.

        Legacy-файл після міграції НЕ видаляється: це дані оператора, і
        етап 1 не отримував повноважень їх знищувати. Canonical виграє
        завжди, тож залишений файл ні на що не впливає.

        Функція нічого не друкує й не кидає на очікуваних сценаріях —
        рішення, як показати проблеми, належить викликачу (BRAVO_SETUP).
    .OUTPUTS
        [pscustomobject] @{ Baseline; Source; Path; LegacyPath; Migrated; Problems }
        Source: 'Canonical' | 'MigratedFromLegacy' | 'None' | 'Unreadable'
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$StateRoot,
        [Parameter(Mandatory = $true)][string]$RuntimeRoot,

        # Configuration v2 Pilot Preparation (незалежний review PR #207,
        # 2026-09-16): legacy->canonical міграція нижче пише файл у
        # $StateRoot незалежно від виклику — раніше BRAVO_SETUP.ps1
        # -ValidateOnly викликав цю функцію без жодного способу
        # придушити той запис, тобто -ValidateOnly фактично мутував стан
        # машини на хостах з ще не мігрованим legacy baseline. За
        # замовчуванням $false — існуючі виклики (BRAVO.Archive.Runtime,
        # BRAVO_SELF_TEST.ps1) поведінки не змінюють.
        [switch]$ReadOnly
    )

    $canonicalPath = Get-BRAVODiscoveryBaselinePath -StateRoot $StateRoot
    $legacyPath = Get-BRAVODiscoveryLegacyBaselinePath -RuntimeRoot $RuntimeRoot
    $problems = New-Object System.Collections.Generic.List[string]

    if (Test-Path -LiteralPath $canonicalPath -PathType Leaf) {
        try {
            $canonicalBaseline = (Get-Content -LiteralPath $canonicalPath -Raw -Encoding UTF8) | ConvertFrom-Json
        } catch {
            $problems.Add("Не вдалося прочитати discovery baseline '$canonicalPath': $($_.Exception.Message)")
            return [pscustomobject]@{
                Baseline = $null; Source = 'Unreadable'; Path = $canonicalPath
                LegacyPath = $legacyPath; Migrated = $false; Problems = $problems.ToArray()
            }
        }
        return [pscustomobject]@{
            Baseline = $canonicalBaseline; Source = 'Canonical'; Path = $canonicalPath
            LegacyPath = $legacyPath; Migrated = $false; Problems = $problems.ToArray()
        }
    }

    if (Test-Path -LiteralPath $legacyPath -PathType Leaf) {
        $legacyText = $null
        try {
            $legacyText = Get-Content -LiteralPath $legacyPath -Raw -Encoding UTF8
            $legacyBaseline = $legacyText | ConvertFrom-Json
        } catch {
            $problems.Add(
                "Знайдено baseline у старому розташуванні '$legacyPath', але прочитати його не вдалося: " +
                "$($_.Exception.Message). Міграцію не виконано, файл не змінено.")
            return [pscustomobject]@{
                Baseline = $null; Source = 'Unreadable'; Path = $canonicalPath
                LegacyPath = $legacyPath; Migrated = $false; Problems = $problems.ToArray()
            }
        }

        if ($ReadOnly) {
            # -ReadOnly: показуємо викликачу, що міграція ВІДБУЛАСЬ БИ
            # (Source лишається 'MigratedFromLegacy'), але нічого не
            # записуємо. Path навмисно $legacyPath, а не $canonicalPath —
            # canonical-файл не створено, і повертати його шлях видало б
            # запис за такий, що вже стався.
            $problems.Add(
                "Baseline у старому розташуванні '$legacyPath' МІГРУВАВ БИ в '$canonicalPath' " +
                "на реальному запуску (без -ValidateOnly) — зараз нічого не записано.")
            return [pscustomobject]@{
                Baseline = $legacyBaseline; Source = 'MigratedFromLegacy'; Path = $legacyPath
                LegacyPath = $legacyPath; Migrated = $false; Problems = $problems.ToArray()
            }
        }

        try {
            # Переноситься САМЕ вихідний текст, а не перезібраний знімок:
            # міграція не має права змінити ані SavedAt, ані порядок полів
            # — інакше вона стає новим підтвердженням baseline, якого
            # оператор не давав.
            Write-BRAVODiscoveryBaselineTextAtomic -Path $canonicalPath -Text $legacyText
        } catch {
            $problems.Add(
                "Не вдалося перенести discovery baseline з '$legacyPath' у '$canonicalPath': " +
                "$($_.Exception.Message). Використано вміст зі старого розташування.")
            return [pscustomobject]@{
                Baseline = $legacyBaseline; Source = 'MigratedFromLegacy'; Path = $legacyPath
                LegacyPath = $legacyPath; Migrated = $false; Problems = $problems.ToArray()
            }
        }

        return [pscustomobject]@{
            Baseline = $legacyBaseline; Source = 'MigratedFromLegacy'; Path = $canonicalPath
            LegacyPath = $legacyPath; Migrated = $true; Problems = $problems.ToArray()
        }
    }

    return [pscustomobject]@{
        Baseline = $null; Source = 'None'; Path = $canonicalPath
        LegacyPath = $legacyPath; Migrated = $false; Problems = $problems.ToArray()
    }
}

function New-BRAVODiscoveryBaselineSnapshot {
    # Знімок baseline з результату discovery (#301). Його використовують і
    # Save-BRAVODiscoveryBaseline, і попередній перегляд
    # BRAVO_SETUP -ValidateOnly -ConfirmDiscoveryBaseline, щоб перегляд
    # погоджувався з тим, що справді буде записано.
    #
    # Сире поле джерела (BLOG_SOURCE тощо) лишається шляхом з bravo.ini і
    # для порожнього каталогу. Записане в baseline, воно перетворило б
    # «каталог ще порожній» на «раніше підтверджений компонент» і давало б
    # Warning на кожному прогоні. Тому для доведено порожнього каталогу
    # (Absent з AbsenceKind 'Empty') пишеться ''. Error/Ambiguous і
    # відсутній каталог зберігають сире значення: це «невідомо» або
    # «зникло», а не «порожньо», і стирати доказ не можна.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][object]$DiscoveryResult,
        # Якщо задано, у поля джерел компонентів потрапляють лише ці
        # компоненти (решта компонентних полів лишається порожньою).
        [string[]]$Components
    )

    $snapshot = [ordered]@{ SavedAt = (Get-Date).ToString("o") }
    $restrictedFields = $null
    if ($PSBoundParameters.ContainsKey('Components')) {
        $restrictedFields = @{}
        foreach ($componentName in @($Components)) {
            if ($script:BRAVODiscoveryComponentSourceFields.Contains($componentName)) {
                $restrictedFields[[string]$script:BRAVODiscoveryComponentSourceFields[$componentName]] = $true
            }
        }
    }
    $componentFieldNames = @($script:BRAVODiscoveryComponentSourceFields.Values)
    $emptySourceFields = @{}
    $componentsProperty = $DiscoveryResult.PSObject.Properties['Components']
    if ($null -ne $componentsProperty -and $componentsProperty.Value -is [System.Collections.IDictionary]) {
        foreach ($componentName in $script:BRAVODiscoveryComponentSourceFields.Keys) {
            $presenceEntry = $componentsProperty.Value[$componentName]
            if ($null -ne $presenceEntry -and [string]$presenceEntry.Presence -eq 'Absent' -and
                (Get-BRAVODiscoveryAbsenceKind -Entry $presenceEntry) -eq 'Empty') {
                $emptySourceFields[[string]$script:BRAVODiscoveryComponentSourceFields[$componentName]] = $true
            }
        }
    }
    foreach ($fieldName in $script:BRAVODiscoveryBaselineFields) {
        if ($emptySourceFields.ContainsKey($fieldName) -or
            ($null -ne $restrictedFields -and
            $componentFieldNames -contains $fieldName -and
            -not $restrictedFields.ContainsKey($fieldName))) {
            $snapshot[$fieldName] = ''
        } else {
            $snapshot[$fieldName] = [string]$DiscoveryResult.$fieldName
        }
    }
    return [pscustomobject]$snapshot
}

function Write-BRAVODiscoveryBaselineSnapshot {
    # #413 (п.3): спільна серіалізація знімка baseline. Save-BRAVODiscoveryBaseline
    # і перший запис з EmptySourceRetained у Update-BRAVODiscoveryBaselineFromScope
    # робили те саме (ConvertTo-Json -> атомарний запис) кожен своєю копією;
    # тепер обидва (і доповнення Extended) викликають цей helper. Чистий
    # рефакторинг: формат JSON і атомарність запису не змінюються.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][object]$Snapshot
    )

    # #158 (етап 1): запис АТОМАРНИЙ. Раніше був простий WriteAllText —
    # перерваний запис (живлення, kill) лишав би baseline напівзаписаним,
    # а пошкоджений baseline знецінює саме той доказ, заради якого він
    # існує. Каталог створює сам helper.
    Write-BRAVODiscoveryBaselineTextAtomic -Path $Path -Text ([pscustomobject]$Snapshot | ConvertTo-Json)
}

function Save-BRAVODiscoveryBaseline {
    # AUD-007 (аудит P1.1/P1.2): зберігає останній підтверджений discovery-
    # результат на диск (JSON, без BOM — узгоджено з VERSION.json), щоб
    # Compare-BRAVODiscoveryBaseline міг виявити дрейф джерел між запусками.
    # Явне збереження (не автоматичне при кожному запуску) — за задумом:
    # baseline підтверджує адміністратор через BRAVO_SETUP.ps1
    # -ConfirmDiscoveryBaseline, після ручної перевірки виводу DISCOVERY.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][object]$DiscoveryResult,
        [Parameter(Mandatory = $true)][string]$BaselinePath,
        # Якщо задано, у поля джерел компонентів потрапляють лише ці
        # компоненти (решта компонентних полів лишається порожньою).
        # Не задано — як раніше, усе discovery (-ConfirmDiscoveryBaseline).
        [string[]]$Components
    )

    if ($PSBoundParameters.ContainsKey('Components')) {
        $snapshot = New-BRAVODiscoveryBaselineSnapshot -DiscoveryResult $DiscoveryResult -Components $Components
    } else {
        $snapshot = New-BRAVODiscoveryBaselineSnapshot -DiscoveryResult $DiscoveryResult
    }

    Write-BRAVODiscoveryBaselineSnapshot -Path $BaselinePath -Snapshot $snapshot
}

function Get-BRAVOLastCompleteBackupEvidence {
    # Другий доказ присутності компонента для серверів без discovery
    # baseline: компоненти, що мали архів в останній COMPLETE generation
    # manifest (MANIFESTS\ першим, потім legacy корінь BackupRoot). Лише
    # читання. Будь-яка невизначеність (немає каталогу, немає COMPLETE
    # manifest, нечитабельний файл) дає порожній список: це «доказу немає»,
    # а не «компонентів не було».
    # Повертає { Components; CreatedAtUtc } (CreatedAtUtc = $null без доказу).
    [CmdletBinding()]
    param([string]$BackupRoot)

    $names = New-Object System.Collections.Generic.List[string]
    $noEvidence = [pscustomobject]@{ Components = @(); CreatedAtUtc = $null }
    if ([string]::IsNullOrWhiteSpace($BackupRoot) -or
        -not (Test-Path -LiteralPath $BackupRoot -PathType Container)) {
        return $noEvidence
    }
    $files = New-Object System.Collections.Generic.List[object]
    foreach ($directory in @((Join-Path $BackupRoot 'MANIFESTS'), $BackupRoot)) {
        if (-not (Test-Path -LiteralPath $directory -PathType Container)) { continue }
        foreach ($file in @(Get-ChildItem -LiteralPath $directory -Filter 'BRAVO_BACKUP_*.json' -ErrorAction SilentlyContinue)) {
            if (-not $file.PSIsContainer) { $files.Add($file) }
        }
    }
    $best = $null
    $bestTime = [datetime]::MinValue
    foreach ($file in $files) {
        try {
            $manifest = [IO.File]::ReadAllText($file.FullName) | ConvertFrom-Json -ErrorAction Stop
            $statusProperty = $manifest.PSObject.Properties['status']
            if ($null -eq $statusProperty -or [string]$statusProperty.Value -ne 'COMPLETE') { continue }
            $createdAt = $file.LastWriteTimeUtc
            foreach ($dateProperty in @('createdAt', 'startedAt')) {
                $property = $manifest.PSObject.Properties[$dateProperty]
                if ($null -ne $property -and -not [string]::IsNullOrWhiteSpace([string]$property.Value)) {
                    $createdAt = ([datetime]$property.Value).ToUniversalTime()
                    break
                }
            }
            if ($null -eq $best -or $createdAt -gt $bestTime) {
                $best = $manifest
                $bestTime = $createdAt
            }
        } catch {
            continue
        }
    }
    if ($null -eq $best) { return $noEvidence }
    $componentsProperty = $best.PSObject.Properties['components']
    if ($null -eq $componentsProperty -or $null -eq $componentsProperty.Value) { return $noEvidence }
    foreach ($componentProperty in $componentsProperty.Value.PSObject.Properties) {
        $component = $componentProperty.Value
        # null-компонент (пошкоджений або частковий manifest) - не доказ.
        if ($null -eq $component) { continue }
        $createProperty = $component.PSObject.Properties['CreateSuccess']
        $archiveProperty = $component.PSObject.Properties['ArchivePath']
        if ($null -ne $createProperty -and [bool]$createProperty.Value -and
            $null -ne $archiveProperty -and -not [string]::IsNullOrWhiteSpace([string]$archiveProperty.Value)) {
            $names.Add([string]$componentProperty.Name)
        }
    }
    return [pscustomobject]@{ Components = $names.ToArray(); CreatedAtUtc = $bestTime }
}

function Get-BRAVOLastCompleteBackupComponents {
    # Лише імена компонентів з Get-BRAVOLastCompleteBackupEvidence.
    [CmdletBinding()]
    param([string]$BackupRoot)

    return @((Get-BRAVOLastCompleteBackupEvidence -BackupRoot $BackupRoot).Components)
}

function Get-BRAVOEmptySourceWarningComponents {
    # #301: компоненти з порожнім каталогом джерела, для яких склад має
    # Warning (раніше мали дані). Спільне для read-only складу (Health, Dry
    # Run) і -SyncBAZA, щоб жоден споживач не губив це попередження.
    # -Components обмежує результат переліком компонентів.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][object]$ScopeResult,
        [string[]]$Components
    )

    $restrictToComponents = $PSBoundParameters.ContainsKey('Components')
    $emptySourceProperty = $ScopeResult.PSObject.Properties['EmptySource']
    $emptySource = @(if ($null -ne $emptySourceProperty) { $emptySourceProperty.Value })
    return @(@($ScopeResult.Findings) | Where-Object {
        [string]$_.Severity -eq 'Warning' -and
        $emptySource -contains [string]$_.Component -and
        (-not $restrictToComponents -or @($Components) -contains [string]$_.Component)
    } | ForEach-Object { [string]$_.Component } | Select-Object -Unique)
}

function Get-BRAVOBackupNotInstalledComponents {
    # Read-only варіант складу backup set для споживачів, які лише
    # звітують (Health, Dry Run): baseline читається з -ReadOnly, нічого
    # не записується. Будь-яка невизначеність дає порожній список, тобто
    # споживач очікує всі увімкнені компоненти, як і до цієї зміни: зайва
    # тривога краща за пропущену. Зокрема непридатний baseline не дає
    # записати раніше підтверджений компонент у «не встановлені».
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][object]$DiscoveryResult,
        [hashtable]$EnabledComponents = @{},
        [Parameter(Mandatory = $true)][string]$StateRoot,
        [Parameter(Mandatory = $true)][string]$RuntimeRoot,
        # Каталог резервних копій: з нього береться другий доказ присутності
        # (останній COMPLETE manifest), як і в BRAVO_ARCHIV.
        [string]$BackupRoot
    )

    try {
        $baselineImport = Import-BRAVODiscoveryBaseline `
            -StateRoot $StateRoot `
            -RuntimeRoot $RuntimeRoot `
            -ReadOnly
        if ([string]$baselineImport.Source -eq 'Unreadable') {
            return [pscustomobject]@{ NotInstalled = @(); EmptySource = @(); EmptySourceWarning = @(); Error = $null }
        }
        $previousEvidence = Get-BRAVOLastCompleteBackupEvidence -BackupRoot $BackupRoot
        $scope = Resolve-BRAVOBackupComponentScope `
            -DiscoveryResult $DiscoveryResult `
            -Baseline $baselineImport.Baseline `
            -BaselineSourceKind ([string]$baselineImport.Source) `
            -EnabledComponents $EnabledComponents `
            -PreviousCompleteComponents @($previousEvidence.Components) `
            -PreviousCompleteAt $previousEvidence.CreatedAtUtc
        # #301: EmptySource входить у NotInstalled (архів не очікується), але
        # звітується окремо: «каталог порожній» не дорівнює «не встановлено»,
        # а Warning-знахідка (компонент раніше мав дані) має бути видна й тут.
        $emptySourceWarning = @(Get-BRAVOEmptySourceWarningComponents -ScopeResult $scope)
        return [pscustomobject]@{
            NotInstalled = @($scope.NotInstalled)
            EmptySource = @($scope.EmptySource)
            EmptySourceWarning = $emptySourceWarning
            Error = $null
        }
    } catch {
        return [pscustomobject]@{ NotInstalled = @(); EmptySource = @(); EmptySourceWarning = @(); Error = $_.Exception.Message }
    }
}

function ConvertTo-BRAVOScopeFlag {
    # Прапорець із конфігурації (bool або рядок). Пряме [bool]"false" дає
    # $true, тому рядки розбираються явно.
    param([object]$Value)

    if ($Value -is [bool]) { return [bool]$Value }
    if ($null -eq $Value) { return $false }
    return ([string]$Value).Trim() -match '^(?i:true|1|yes|on|enabled)$'
}

function Select-BRAVOExpectedArchiveDefinition {
    # Єдиний фільтр архівів, які очікуються на цьому сервері: увімкнені в
    # конфігурації й не NotInstalled. Використовують Archive, Health і
    # Dry Run, щоб не мати трьох копій фільтра.
    [CmdletBinding()]
    param(
        [object[]]$ArchiveDefinitions = @(),
        [string[]]$NotInstalledComponents = @()
    )

    return @(@($ArchiveDefinitions) | Where-Object {
        (ConvertTo-BRAVOScopeFlag -Value $_.Enabled) -and
        @($NotInstalledComponents) -notcontains [string]$_.Type
    })
}

function Test-BRAVOBackupComponentInstalled {
    # $true, якщо компонент не позначено NotInstalled (BAZA_APP/BAZA_WWW
    # синхронізуються лише за цієї умови).
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Component,
        [string[]]$NotInstalledComponents = @()
    )

    return (@($NotInstalledComponents) -notcontains $Component)
}

function Test-BRAVOBackupBaselineUpdateAllowed {
    # Охоронець автоматичного оновлення discovery baseline: лише після
    # COMPLETE generation, коли поточний baseline придатний, склад
    # визначено й manifest generation записано.
    [CmdletBinding()]
    param(
        [string]$GenerationStatus,
        [bool]$BaselineValid,
        [object]$BackupScope,
        [string]$GenerationManifestPath
    )

    return (
        $GenerationStatus -eq 'COMPLETE' -and
        $BaselineValid -and
        $null -ne $BackupScope -and
        -not [string]::IsNullOrWhiteSpace($GenerationManifestPath)
    )
}

function Get-BRAVODiscoveryDestinationPaths {
    # Призначення, які перевіряє Test-BRAVODiscoveryResult у SETUP:
    # каталоги архівів завжди, а BAZA_* лише коли відповідна локальна
    # синхронізація увімкнена (інакше каталог не буде створено й не
    # потрібно вимагати).
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][hashtable]$ArchiveDirectories,
        [string]$BazaAppDestination,
        [string]$BazaWwwDestination,
        [object]$BazaAppLocal,
        [object]$BazaWwwLocal
    )

    $paths = @{
        MODEL = $ArchiveDirectories['Model']
        BLOG = $ArchiveDirectories['Blog']
        BRAVOEXCH = $ArchiveDirectories['BravoExch']
    }
    if (ConvertTo-BRAVOScopeFlag -Value $BazaAppLocal) { $paths['BAZA_APP'] = $BazaAppDestination }
    if (ConvertTo-BRAVOScopeFlag -Value $BazaWwwLocal) { $paths['BAZA_WWW'] = $BazaWwwDestination }
    return $paths
}

function Get-BRAVOEmptySourceEvidenceValue {
    # Значення, яке Update-BRAVODiscoveryBaselineFromScope пише в baseline
    # для EmptySourceRetained: сире поле джерела, а якщо воно порожнє
    # (BAZA_WWW: Absent дає $null), - шлях порожнього каталогу з
    # presence-запису. Порожній рядок - доказу немає.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][object]$DiscoveryResult,
        [Parameter(Mandatory = $true)][string]$Component,
        [Parameter(Mandatory = $true)][string]$FieldName
    )

    $rawValue = [string]$DiscoveryResult.$FieldName
    if (-not [string]::IsNullOrWhiteSpace($rawValue)) { return $rawValue }
    $componentsProperty = $DiscoveryResult.PSObject.Properties['Components']
    if ($null -eq $componentsProperty -or $componentsProperty.Value -isnot [System.Collections.IDictionary]) { return '' }
    $entry = $componentsProperty.Value[$Component]
    if ($null -eq $entry) { return '' }
    $emptyPathProperty = $entry.PSObject.Properties['EmptyPath']
    if ($null -eq $emptyPathProperty) { return '' }
    return [string]$emptyPathProperty.Value
}

function Test-BRAVOEmptySourceEvidenceNewerThanBaseline {
    # Чи доказ EmptySourceRetained (COMPLETE manifest) досі новіший за
    # baseline, прочитаний наприкінці прогону. Та сама умова, за якою
    # Resolve-BRAVOBackupComponentScope вважав поле baseline «ще нічого не
    # доводить». Немає часу доказу, немає SavedAt чи він не новіший - $false.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][object]$ScopeResult,
        [object]$Baseline
    )

    if ($null -eq $Baseline) { return $false }
    $evidenceProperty = $ScopeResult.PSObject.Properties['EmptySourceEvidenceAt']
    if ($null -eq $evidenceProperty -or $null -eq $evidenceProperty.Value) { return $false }
    $savedAtProperty = $Baseline.PSObject.Properties['SavedAt']
    $savedAt = [datetime]::MinValue
    if ($null -eq $savedAtProperty -or -not [datetime]::TryParse([string]$savedAtProperty.Value, [ref]$savedAt)) {
        return $false
    }
    return ($savedAt.ToUniversalTime() -lt ([datetime]$evidenceProperty.Value).ToUniversalTime())
}

function Update-BRAVODiscoveryBaselineFromScope {
    # Автоматичне створення й доповнення baseline після COMPLETE generation
    # (рішення власника 2026-10-01, опис дизайну у CHANGELOG).
    #
    #   baseline немає (None)          -> створюється з поточного discovery
    #                                     (Save-BRAVODiscoveryBaseline);
    #   Canonical / MigratedFromLegacy -> дописуються ЛИШЕ порожні поля
    #                                     компонентів зі станом Planned;
    #   Unreadable                     -> нічого не пишеться (fail-closed:
    #                                     пошкоджений baseline лишається
    #                                     видимою проблемою, а не
    #                                     перезаписується «першим запуском»).
    #
    # Наявні значення baseline ніколи не змінюються й не видаляються: зняти
    # компонент із захисту може лише оператор через
    # -ConfirmDiscoveryBaseline. Тому автоматичне доповнення лише розширює
    # захист від тихого зникнення і ніколи його не послаблює.
    #
    # Baseline читається заново тут, а не береться з початку прогону: між
    # ними могли минути години, і оператор міг підтвердити новий baseline.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][object]$DiscoveryResult,
        [Parameter(Mandatory = $true)][object]$ScopeResult,
        [Parameter(Mandatory = $true)][string]$StateRoot,
        [Parameter(Mandatory = $true)][string]$RuntimeRoot
    )

    $import = Import-BRAVODiscoveryBaseline -StateRoot $StateRoot -RuntimeRoot $RuntimeRoot
    $baselinePath = Get-BRAVODiscoveryBaselinePath -StateRoot $StateRoot
    $plannedComponents = @($ScopeResult.Planned)
    # #301: порожній каталог компонента, що мав архів в останній COMPLETE
    # generation. Нова generation його вже не містить, тому доказ
    # переноситься в baseline (сире поле джерела), і Warning повторюється на
    # кожному прогоні, доки в каталозі не з'являться дані або оператор не
    # підтвердить новий baseline.
    $retainedProperty = $ScopeResult.PSObject.Properties['EmptySourceRetained']
    $retainedComponents = @(if ($null -ne $retainedProperty) { $retainedProperty.Value })
    if ($retainedComponents.Count -gt 0 -and [string]$import.Source -ne 'None' -and
        -not (Test-BRAVOEmptySourceEvidenceNewerThanBaseline -ScopeResult $ScopeResult -Baseline $import.Baseline)) {
        # Рев'ю #391: baseline з'явився або підтверджений оператором
        # (-ConfirmDiscoveryBaseline), поки йшов прогін. Його свідомо порожнє
        # поле головніше за доказ manifest, тож сирий шлях не повертається.
        $retainedComponents = @()
    }
    $protectedComponents = @($plannedComponents) + @($retainedComponents)

    if ([string]$import.Source -eq 'None') {
        if ($protectedComponents.Count -eq 0) {
            return [pscustomobject]@{ Action = 'Skipped'; AddedComponents = @(); Path = $baselinePath }
        }
        # Перший запис, як і доповнення нижче, містить лише Planned-компоненти
        # (і EmptySourceRetained): DisabledByConfig не було доведено безпечним
        # першим виявленням, тому вимкнений компонент не береться під захист
        # від зникнення.
        if ($retainedComponents.Count -eq 0) {
            Save-BRAVODiscoveryBaseline -DiscoveryResult $DiscoveryResult -BaselinePath $baselinePath `
                -Components $plannedComponents
        } else {
            $firstSnapshot = [ordered]@{}
            $firstBaseline = New-BRAVODiscoveryBaselineSnapshot -DiscoveryResult $DiscoveryResult `
                -Components $plannedComponents
            foreach ($property in $firstBaseline.PSObject.Properties) {
                $firstSnapshot[$property.Name] = $property.Value
            }
            # Snapshot пише '' для порожнього каталогу; для EmptySourceRetained
            # потрібне саме сире значення як доказ.
            foreach ($componentName in $retainedComponents) {
                if (-not $script:BRAVODiscoveryComponentSourceFields.Contains($componentName)) { continue }
                $fieldName = [string]$script:BRAVODiscoveryComponentSourceFields[$componentName]
                $firstSnapshot[$fieldName] = Get-BRAVOEmptySourceEvidenceValue -DiscoveryResult $DiscoveryResult `
                    -Component $componentName -FieldName $fieldName
            }
            Write-BRAVODiscoveryBaselineSnapshot -Path $baselinePath -Snapshot $firstSnapshot
        }
        return [pscustomobject]@{ Action = 'Created'; AddedComponents = $protectedComponents; Path = $baselinePath }
    }

    if (@('Canonical', 'MigratedFromLegacy') -notcontains [string]$import.Source -or
        $null -eq $import.Baseline) {
        return [pscustomobject]@{ Action = 'Skipped'; AddedComponents = @(); Path = $baselinePath }
    }

    $snapshot = [ordered]@{}
    foreach ($property in $import.Baseline.PSObject.Properties) {
        $snapshot[$property.Name] = $property.Value
    }
    $added = New-Object System.Collections.Generic.List[string]
    foreach ($componentName in $protectedComponents) {
        if (-not $script:BRAVODiscoveryComponentSourceFields.Contains($componentName)) { continue }
        $fieldName = [string]$script:BRAVODiscoveryComponentSourceFields[$componentName]
        $currentValue = [string]$DiscoveryResult.$fieldName
        if ([string]::IsNullOrWhiteSpace($currentValue) -and $retainedComponents -contains $componentName) {
            $currentValue = Get-BRAVOEmptySourceEvidenceValue -DiscoveryResult $DiscoveryResult `
                -Component $componentName -FieldName $fieldName
        }
        if ([string]::IsNullOrWhiteSpace($currentValue)) { continue }
        $baselineValue = $(if ($snapshot.Contains($fieldName)) { [string]$snapshot[$fieldName] } else { '' })
        if (-not [string]::IsNullOrWhiteSpace($baselineValue)) { continue }
        $snapshot[$fieldName] = $currentValue
        $added.Add($componentName)
    }

    if ($added.Count -eq 0) {
        return [pscustomobject]@{ Action = 'Unchanged'; AddedComponents = @(); Path = $baselinePath }
    }

    $snapshot['UpdatedAt'] = (Get-Date).ToString('o')
    Write-BRAVODiscoveryBaselineSnapshot -Path $baselinePath -Snapshot $snapshot
    return [pscustomobject]@{ Action = 'Extended'; AddedComponents = $added.ToArray(); Path = $baselinePath }
}

function Compare-BRAVODiscoveryBaseline {

    # Повертає масив рядків-попереджень про дрейф джерел відносно
    # останнього збереженого baseline (порожній масив == дрейфу немає або
    # baseline ще не існує — перший запуск не є дрейфом). -Baseline
    # дозволяє self-test підставити синтетичний baseline без файлу на
    # диску (той самий injectable-патерн, що й -Services).
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][object]$DiscoveryResult,
        [string]$BaselinePath,
        [object]$Baseline
    )

    if ($null -eq $Baseline) {
        if ([string]::IsNullOrWhiteSpace($BaselinePath) -or
            -not (Test-Path -LiteralPath $BaselinePath -PathType Leaf)) {
            return @()
        }
        try {
            $rawBaseline = Get-Content -LiteralPath $BaselinePath -Raw -Encoding UTF8
            $Baseline = $rawBaseline | ConvertFrom-Json
        } catch {
            return @("Не вдалося прочитати збережений discovery baseline '$BaselinePath': $($_.Exception.Message)")
        }
    }

    $drift = New-Object System.Collections.Generic.List[string]
    foreach ($fieldName in $script:BRAVODiscoveryBaselineFields) {
        $baselineValue = if ($Baseline.PSObject.Properties[$fieldName]) {
            [string]$Baseline.$fieldName
        } else {
            $null
        }
        if ([string]::IsNullOrWhiteSpace($baselineValue)) {
            continue
        }
        $currentValue = [string]$DiscoveryResult.$fieldName
        if ([string]::IsNullOrWhiteSpace($currentValue)) {
            $drift.Add("Discovery drift: '$fieldName' раніше було '$baselineValue', зараз не визначено.")
        } elseif (-not [string]::Equals($baselineValue, $currentValue, [StringComparison]::OrdinalIgnoreCase)) {
            $drift.Add("Discovery drift: '$fieldName' змінився з '$baselineValue' на '$currentValue' відносно збереженого baseline.")
        }
    }

    return $drift.ToArray()
}

function Resolve-BRAVOEffectiveLimsRoot {
    # Канонічне визначення кореня production-інсталяції BRAVO (LIMSRoot).
    #
    # Порядок строгий (ТЗ RuntimeRoot/LIMSRoot §8-§15):
    #   1. ConfiguredPath заданий явно -> exact path, Source=ExplicitConfig.
    #      Discovery НІКОЛИ не перевизначає явний шлях.
    #   2. ConfiguredPath == "" -> AUTO через встановлену службу BRAVO,
    #      ідентифіковану ОДНОЧАСНО за Name і DisplayName. EffectiveLIMSRoot =
    #      каталог виконуваного файла служби (parent of bravo.exe).
    #   3. Служби немає / без виконуваного файла / кілька служб з різними
    #      виконуваними файлами -> Source=Error (fail-closed). Технічно
    #      валідний backup НЕ ТІЄЇ інсталяції гірший за кероване падіння.
    #
    # Стан служби (Running/Stopped/Paused/Disabled) НЕ впливає на identity:
    # шлях встановлення не залежить від того, чи служба зараз запущена.
    # Тому тут навмисно НЕ використовується Find-BRAVOServiceByCandidates
    # (він відкидає Disabled) — фільтр лише за Name/DisplayName.
    #
    # -Services дозволяє self-test підставити синтетичні Win32_Service-
    # подібні об'єкти замість WMI (той самий injectable-патерн, що й решта
    # discovery-функцій).
    [CmdletBinding()]
    param(
        [string]$ConfiguredPath,
        [string]$BravoServiceName = "BRAVO",
        # Масив, а не один рядок: реальні інсталятори BRAVO/LIMS
        # використовували різні DisplayName ("BRAVO Service" і
        # "BRAVO Server" — підтверджено реальним DEV-майданчиком,
        # 2026-08-24). Точний збіг з БУДЬ-ЯКИМ значенням зі списку — не
        # ослаблення identity-перевірки, лише допускає кілька відомих
        # канонічних варіантів написання (той самий підхід, що й у
        # Resolve-BRAVOInstallationDiscovery).
        [string[]]$BravoDisplayName = @("BRAVO Service", "BRAVO Server"),
        [object[]]$Services
    )

    $buildResult = {
        param([string]$EffectivePath, [string]$Source, [object]$Service, [string]$Reason)
        [pscustomobject]@{
            ConfiguredPath = $ConfiguredPath
            EffectivePath = $EffectivePath
            Source = $Source
            ServiceName = if ($null -ne $Service) { [string]$Service.Name } else { $null }
            ServiceDisplayName = if ($null -ne $Service) { [string]$Service.DisplayName } else { $null }
            ServiceExecutable = if ($null -ne $Service) { [string]$Service.ExecutablePath } else { $null }
            Reason = $Reason
        }
    }

    $expanded = ([Environment]::ExpandEnvironmentVariables([string]$ConfiguredPath)).Trim()

    # 1/2 explicit override.
    if (-not [string]::IsNullOrWhiteSpace($expanded)) {
        if (-not (Test-BRAVOAbsolutePath -Path $expanded)) {
            return (& $buildResult $null 'Error' $null "pathSettings.LIMSRoot задано неабсолютним шляхом: '$ConfiguredPath'")
        }
        return (& $buildResult (([IO.Path]::GetFullPath($expanded)).TrimEnd('\', '/')) 'ExplicitConfig' $null 'явно задано в pathSettings.LIMSRoot')
    }

    # 3 AUTO через службу BRAVO.
    if ($null -eq $Services) {
        try {
            $Services = @(Get-BRAVOServiceInventory)
        } catch {
            return (& $buildResult $null 'Error' $null "не вдалося перелічити служби Windows для AUTO-визначення LIMSRoot: $($_.Exception.Message)")
        }
    }

    $canonical = @(
        $Services | Where-Object {
            $_.Name -ieq $BravoServiceName -and @($BravoDisplayName) -icontains $_.DisplayName
        } | ForEach-Object {
            [pscustomobject]@{
                Name = [string]$_.Name
                DisplayName = [string]$_.DisplayName
                State = [string]$_.State
                StartMode = [string]$_.StartMode
                ExecutablePath = Get-BRAVOServiceExecutablePath -PathName $_.PathName
            }
        } | Where-Object { -not [string]::IsNullOrWhiteSpace($_.ExecutablePath) }
    )

    if ($canonical.Count -eq 0) {
        return (& $buildResult $null 'Error' $null "службу BRAVO (Name='$BravoServiceName', DisplayName один із: '$(@($BravoDisplayName) -join "', '")') не знайдено або вона без виконуваного файла; задайте pathSettings.LIMSRoot явно")
    }

    $distinctExecutables = @($canonical | Select-Object -ExpandProperty ExecutablePath -Unique)
    if ($distinctExecutables.Count -gt 1) {
        return (& $buildResult $null 'Error' $null "знайдено кілька служб BRAVO з різними виконуваними файлами ($($distinctExecutables -join ', ')); AUTO-визначення неоднозначне — задайте pathSettings.LIMSRoot явно")
    }

    $match = $canonical | Select-Object -First 1
    $effectivePath = (Split-Path -Path $match.ExecutablePath -Parent).TrimEnd('\', '/')
    $reason = "AUTO зі служби '$($match.Name)' -> $($match.ExecutablePath)"
    if ($match.StartMode -ieq 'Disabled') {
        $reason += " [УВАГА: служба має тип запуску Disabled]"
    }
    return (& $buildResult $effectivePath 'ServiceDiscovery' $match $reason)
}

function Resolve-BRAVOEffectiveSystemLogRoot {
    # SystemLogRoot — каталог системних журналів BRAVO (Trace/exchangAPI/
    # BravoWeb). "" -> <EffectiveLIMSRoot>\ARCHIV\LOGS (Source=AutoFromLIMSRoot);
    # явне значення використовується ТОЧНО, без дописування ARCHIV\LOGS.
    [CmdletBinding()]
    param(
        [string]$ConfiguredPath,
        [string]$EffectiveLimsRoot
    )

    $expanded = ([Environment]::ExpandEnvironmentVariables([string]$ConfiguredPath)).Trim()
    if (-not [string]::IsNullOrWhiteSpace($expanded)) {
        if (-not (Test-BRAVOAbsolutePath -Path $expanded)) {
            return [pscustomobject]@{
                ConfiguredPath = $ConfiguredPath; EffectivePath = $null
                Source = 'Error'; Reason = "pathSettings.SystemLogRoot задано неабсолютним шляхом: '$ConfiguredPath'"
            }
        }
        return [pscustomobject]@{
            ConfiguredPath = $ConfiguredPath
            EffectivePath = ([IO.Path]::GetFullPath($expanded)).TrimEnd('\', '/')
            Source = 'ExplicitConfig'
            Reason = 'явно задано в pathSettings.SystemLogRoot'
        }
    }

    if ([string]::IsNullOrWhiteSpace($EffectiveLimsRoot)) {
        return [pscustomobject]@{
            ConfiguredPath = $ConfiguredPath; EffectivePath = $null
            Source = 'Error'; Reason = 'SystemLogRoot="" вимагає визначеного EffectiveLIMSRoot, але його немає'
        }
    }
    return [pscustomobject]@{
        ConfiguredPath = $ConfiguredPath
        # [IO.Path]::Combine, а не Join-Path: якщо EffectiveLIMSRoot на диску,
        # якого зараз немає, Join-Path кинув би DriveNotFoundException під час
        # завантаження конфігурації. Доступність кореня перевіряє write-probe.
        EffectivePath = [System.IO.Path]::Combine($EffectiveLimsRoot, 'ARCHIV\LOGS')
        Source = 'AutoFromLIMSRoot'
        Reason = "AUTO від EffectiveLIMSRoot: $EffectiveLimsRoot\ARCHIV\LOGS"
    }
}

function Resolve-BRAVOEffectiveBackupRoot {
    # BackupRoot — корінь локальних резервних копій (MODEL/BLOG/BRAVOEXCH/
    # BAZA_APP/BAZA_WWW). "" -> <EffectiveLIMSRoot>\ARCHIV (co-located з
    # системними журналами; історичне розкладання). Явне значення — точно.
    [CmdletBinding()]
    param(
        [string]$ConfiguredPath,
        [string]$EffectiveLimsRoot
    )

    $expanded = ([Environment]::ExpandEnvironmentVariables([string]$ConfiguredPath)).Trim()
    if (-not [string]::IsNullOrWhiteSpace($expanded)) {
        if (-not (Test-BRAVOAbsolutePath -Path $expanded)) {
            return [pscustomobject]@{
                ConfiguredPath = $ConfiguredPath; EffectivePath = $null
                Source = 'Error'; Reason = "pathSettings.BackupRoot задано неабсолютним шляхом: '$ConfiguredPath'"
            }
        }
        return [pscustomobject]@{
            ConfiguredPath = $ConfiguredPath
            EffectivePath = ([IO.Path]::GetFullPath($expanded)).TrimEnd('\', '/')
            Source = 'ExplicitConfig'
            Reason = 'явно задано в pathSettings.BackupRoot'
        }
    }

    if ([string]::IsNullOrWhiteSpace($EffectiveLimsRoot)) {
        return [pscustomobject]@{
            ConfiguredPath = $ConfiguredPath; EffectivePath = $null
            Source = 'Error'; Reason = 'BackupRoot="" вимагає визначеного EffectiveLIMSRoot, але його немає'
        }
    }
    return [pscustomobject]@{
        ConfiguredPath = $ConfiguredPath
        # [IO.Path]::Combine — диск LIMSRoot може бути ще не змонтований на
        # момент завантаження; доступність перевіряє write-probe.
        EffectivePath = [System.IO.Path]::Combine($EffectiveLimsRoot, 'ARCHIV')
        Source = 'AutoFromLIMSRoot'
        Reason = "AUTO від EffectiveLIMSRoot: $EffectiveLimsRoot\ARCHIV"
    }
}

function ConvertTo-BRAVOSyncFlag {
    # Захисне приведення прапорця синхронізації до [bool]. Значення в
    # componentSettings — справжні $true/$false, але Installer історично
    # застосовував [Convert]::ToBoolean; зберігаємо ту саму толерантність в
    # одному місці, щоб усі споживачі трактували прапорці однаково.
    param($Value)
    if ($Value -is [bool]) { return $Value }
    if ($null -eq $Value) { return $false }
    try { return [System.Convert]::ToBoolean($Value) } catch { return $false }
}

function Get-BRAVOEffectiveStorageConfiguration {
    # ЄДИНЕ канонічне джерело правди про глобальні вимикачі зовнішніх
    # сховищ (з 5.2.2). Згортає componentSettings.SFTP.Enabled /
    # SMB.Enabled з дочірніми прапорцями в effective-значення ОДИН раз:
    # Archive, Health, Maintenance, Dry Run і Credentials Setup споживають
    # результат і не повторюють вираз "master AND child" самостійно.
    # Raw-значення в componentSettings ніколи не мутуються — повернення
    # Enabled = $true відновлює попередню effective-поведінку без
    # повторного налаштування дочірніх прапорців.
    [CmdletBinding()]
    param(
        [hashtable]$ComponentSettings
    )

    if ($null -eq $ComponentSettings) { $ComponentSettings = @{} }

    $sftpNode = if ($ComponentSettings.Contains('SFTP') -and $ComponentSettings['SFTP'] -is [hashtable]) { $ComponentSettings['SFTP'] } else { @{} }
    $smbNode = if ($ComponentSettings.Contains('SMB') -and $ComponentSettings['SMB'] -is [hashtable]) { $ComponentSettings['SMB'] } else { @{} }

    # Відсутній ключ Enabled (legacy-конфіг 5.2.1 і старіші) = $true.
    # Config Loader нормалізує/валідує значення до жорсткого [bool] ще до
    # цього виклику; ConvertTo-BRAVOSyncFlag тут — та сама толерантність,
    # що й для прапорців синхронізації, на випадок прямих викликів у тестах.
    $sftpEnabled = if ($sftpNode.Contains('Enabled')) { ConvertTo-BRAVOSyncFlag $sftpNode['Enabled'] } else { $true }
    $smbEnabled = if ($smbNode.Contains('Enabled')) { ConvertTo-BRAVOSyncFlag $smbNode['Enabled'] } else { $true }

    $sftpArchiveUpload = ConvertTo-BRAVOSyncFlag $sftpNode['ArchiveUpload']
    $smbArchiveCopy = ConvertTo-BRAVOSyncFlag $smbNode['ArchiveCopy']

    return [pscustomobject]@{
        SFTP = [pscustomobject]@{
            Enabled = $sftpEnabled
            ArchiveUpload = ($sftpEnabled -and $sftpArchiveUpload)
            DisabledReason = if (-not $sftpEnabled) { 'SFTP глобально вимкнено (componentSettings.SFTP.Enabled = $false)' } else { $null }
        }
        SMB = [pscustomobject]@{
            Enabled = $smbEnabled
            ArchiveCopy = ($smbEnabled -and $smbArchiveCopy)
            DisabledReason = if (-not $smbEnabled) { 'SMB глобально вимкнено (componentSettings.SMB.Enabled = $false)' } else { $null }
        }
    }
}

function Get-BRAVOEffectiveSynchronizationConfiguration {
    # ЄДИНЕ канонічне джерело правди про синхронізацію BAZA. Централізує:
    #   - чи потрібне заплановане BAZASync-завдання (SFTP-операція за
    #     визначенням: BRAVO_ARCHIV.ps1 -SyncBAZA синхронізує лише SFTP);
    #   - які BAZA-джерела обов'язкові (LOCAL АБО SFTP увімкнено -> джерело
    #     обов'язкове й має існувати);
    #   - які SFTP-каталоги призначення обов'язкові для preflight.
    # Однакові вхідні дані -> однаковий результат у Config Loader, Task
    # Installer, Task Diagnose, Dry Run і production runtime. Жоден скрипт не
    # повторює вираз "BAZA_APP_SFTP -or BAZA_WWW_SFTP" самостійно (ТЗ:
    # "Не дублювати ... у 4-5 різних скриптах").
    [CmdletBinding()]
    param(
        [hashtable]$Synchronization,
        [string]$BazaAppSource,
        [string]$BazaWWWSource,
        $BazaWWWDetection,
        [hashtable]$SftpDirectories,
        # Глобальний вимикач componentSettings.SFTP.Enabled (з 5.2.2).
        # $false вимикає ОБИДВА SFTP-напрямки BAZA незалежно від дочірніх
        # прапорців; default $true зберігає поведінку наявних викликів 5.2.1.
        [bool]$GlobalSftpEnabled = $true
    )

    if ($null -eq $Synchronization) { $Synchronization = @{} }

    $appLocal = ConvertTo-BRAVOSyncFlag $Synchronization['BAZA_APP_LOCAL']
    $appSftp = ($GlobalSftpEnabled -and (ConvertTo-BRAVOSyncFlag $Synchronization['BAZA_APP_SFTP']))
    $wwwLocal = ConvertTo-BRAVOSyncFlag $Synchronization['BAZA_WWW_LOCAL']
    $wwwSftp = ($GlobalSftpEnabled -and (ConvertTo-BRAVOSyncFlag $Synchronization['BAZA_WWW_SFTP']))

    $wwwReason = $null
    if ($null -ne $BazaWWWDetection -and
        $null -ne $BazaWWWDetection.PSObject.Properties['Reason']) {
        $wwwReason = [string]$BazaWWWDetection.Reason
    }

    $appComponent = [pscustomobject]@{
        Name = 'BAZA_APP'
        DisplayName = 'BAZA APP'
        LocalEnabled = $appLocal
        SftpEnabled = $appSftp
        AnyEnabled = ($appLocal -or $appSftp)
        Source = [string]$BazaAppSource
        SourceReason = $null
        SftpRemoteDirectory = if ($null -ne $SftpDirectories) { [string]$SftpDirectories['BAZA'] } else { $null }
    }
    $wwwComponent = [pscustomobject]@{
        Name = 'BAZA_WWW'
        DisplayName = 'BAZA WWW'
        LocalEnabled = $wwwLocal
        SftpEnabled = $wwwSftp
        AnyEnabled = ($wwwLocal -or $wwwSftp)
        Source = [string]$BazaWWWSource
        SourceReason = $wwwReason
        SftpRemoteDirectory = if ($null -ne $SftpDirectories) { [string]$SftpDirectories['BAZAWWW'] } else { $null }
    }

    $components = @($appComponent, $wwwComponent)
    return [pscustomobject]@{
        Components = $components
        ScheduledSftpSyncRequired = ($appSftp -or $wwwSftp)
        RequiredSftpDestinations = @(
            $components |
                Where-Object { $_.SftpEnabled -and -not [string]::IsNullOrWhiteSpace($_.SftpRemoteDirectory) } |
                ForEach-Object { $_.SftpRemoteDirectory }
        )
    }
}

function Get-BRAVOBazaComponentWithoutCopy {
    # ЄДИНЕ правило «документи BAZA лишилися без жодної копії». Чиста функція:
    # повертає компоненти з Get-BRAVOEffectiveSynchronizationConfiguration, для
    # яких копія очікується, але за чинними значеннями не діє жоден канал
    # (AnyEnabled = $false).
    #
    # Копія очікується, якщо хоча б один прапорець компонента ввімкнено:
    #   - у чинних (сирих) componentSettings.Synchronization: оператор хоче
    #     копію, але її вимкнув головний вимикач SFTP;
    #   - або в канонічних дефолтах: копія BAZA APP увімкнена типово, тож її
    #     зникнення завжди варте уваги.
    # BAZA WWW типово вимкнена, тому на типовій конфігурації й після свідомого
    # вимкнення обох її прапорців тривоги немає. Так само немає її, коли
    # discovery підтвердив відсутність BAZA WWW на сервері (Presence = 'Absent';
    # 'Error'/'Ambiguous' відсутності не доводять).
    #
    # Це не перевірка відповідності профілю інсталятора:
    # Test-BRAVOConfiguratorBackupDestinationEffective порівнює значення з
    # профілем, а тут питання одне — чи є хоч якась копія.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$EffectiveSynchronization,
        [Parameter(Mandatory = $true)][hashtable]$Synchronization,
        [Parameter(Mandatory = $true)][hashtable]$DefaultSynchronization,
        [string]$BazaWWWPresence
    )

    foreach ($component in @($EffectiveSynchronization.Components)) {
        if ([bool]$component.AnyEnabled) { continue }
        $localKey = [string]$component.Name + '_LOCAL'
        $sftpKey = [string]$component.Name + '_SFTP'
        $copyExpected = (ConvertTo-BRAVOSyncFlag $Synchronization[$localKey]) -or
            (ConvertTo-BRAVOSyncFlag $Synchronization[$sftpKey]) -or
            (ConvertTo-BRAVOSyncFlag $DefaultSynchronization[$localKey]) -or
            (ConvertTo-BRAVOSyncFlag $DefaultSynchronization[$sftpKey])
        if (-not $copyExpected) { continue }
        if ([string]$component.Name -eq 'BAZA_WWW' -and $BazaWWWPresence -eq 'Absent') { continue }
        [pscustomobject]@{
            Name = [string]$component.Name
            DisplayName = [string]$component.DisplayName
        }
    }
}

Export-ModuleMember -Function @(
    'Get-BRAVOServiceExecutablePath',
    'Get-BRAVOServiceInventory',
    'Find-BRAVOServiceByCandidates',
    'ConvertFrom-BRAVOIniFile',
    'Get-BRAVOIniValue',
    'ConvertTo-BRAVOIniPathValue',
    'Test-BRAVOAbsolutePath',
    'Get-BRAVOApacheDocumentRoot',
    'Test-BRAVODiscoverySourceDirectory',
    'Test-BRAVOBazaWwwInstallation',
    'Get-BRAVOSystemDirectoryPath',
    'Get-BRAVOSystemBravoIniPath',
    'Get-BRAVOSystemRangeIdLogPath',
    'Resolve-BRAVOInstallationDiscovery',
    'Resolve-BRAVOEffectiveLimsRoot',
    'Resolve-BRAVOEffectiveSystemLogRoot',
    'Resolve-BRAVOEffectiveBackupRoot',
    'Get-BRAVOEffectiveStorageConfiguration',
    'Get-BRAVOEffectiveSynchronizationConfiguration',
    'Get-BRAVOBazaComponentWithoutCopy',
    'Test-BRAVODiscoveryResult',
    'Test-BRAVODiscoveryComponentDrift',
    'Resolve-BRAVOBackupComponentScope',
    'Get-BRAVOBackupNotInstalledComponents',
    'Get-BRAVOEmptySourceWarningComponents',
    'Get-BRAVOLastCompleteBackupEvidence',
    'Get-BRAVOLastCompleteBackupComponents',
    'Select-BRAVOExpectedArchiveDefinition',
    'Test-BRAVOBackupComponentInstalled',
    'Test-BRAVOBackupBaselineUpdateAllowed',
    'Get-BRAVODiscoveryDestinationPaths',
    'Update-BRAVODiscoveryBaselineFromScope',
    'Write-BRAVODiscoveryPresenceReport',
    'Save-BRAVODiscoveryBaseline',
    'New-BRAVODiscoveryBaselineSnapshot',
    'Compare-BRAVODiscoveryBaseline',
    'Get-BRAVODiscoveryBaselinePath',
    'Get-BRAVODiscoveryLegacyBaselinePath',
    'Import-BRAVODiscoveryBaseline'
)
