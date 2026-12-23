# Спільний шар сумісності BRAVO для Windows 7 і новіших ОС.
# Мінімальна підтримувана версія: Windows PowerShell 3.0.
# Функції спочатку використовують сучасний командлет, а якщо його немає
# або він недоступний на поточній ОС — сумісний API .NET/WMI/COM.

function Assert-BRAVOPowerShellCompatibility {
    param([int]$MinimumMajorVersion = 3)

    $currentMajor = [int]$PSVersionTable.PSVersion.Major
    if ($currentMajor -lt $MinimumMajorVersion) {
        $compatibilityError = (
            "BRAVO потребує Windows PowerShell {0}.0 або новішої версії. " +
            "Поточна версія: {1}. Для Windows 7 встановіть Windows Management Framework 3.0+ " +
            "(рекомендовано WMF 5.1)."
        ) -f $MinimumMajorVersion, $PSVersionTable.PSVersion
        throw $compatibilityError
    }
}

# Чи безпечно перемикати кодову сторінку самої консолі. На Windows до 10
# (Server 2012/2012 R2, Windows 8.1) консоль із кодовою сторінкою 65001
# не може вивести не-ASCII текст: WriteConsole повертає ERROR_GEN_FAILURE
# (31, "A device attached to the system is not functioning"), і перший же
# Write-Host з кирилицею обриває скрипт. У ручному запуску консоль із
# TrueType-шрифтом це переживає, а консоль SYSTEM у сесії 0 (заплановані
# завдання) — ні: завдання завершувались з кодом 1 ще до відкриття логу.
# Тому на старих ОС у неінтерактивній сесії кодову сторінку консолі не
# чіпаємо: Write-Host виводить Unicode через WriteConsoleW і без неї.
function Test-BRAVOConsoleCodePageChangeSafe {
    [CmdletBinding()]
    param(
        [int]$CodePage = 65001,
        [Version]$OSVersion = [Environment]::OSVersion.Version,
        [bool]$UserInteractive = [Environment]::UserInteractive
    )

    if ($CodePage -ne 65001) { return $true }
    if ($OSVersion.Major -ge 10) { return $true }
    return $UserInteractive
}

function Initialize-BRAVOConsoleEncoding {
    # -OSVersion/-UserInteractive/-SetConsoleOutputEncoding — лише для
    # поведінкових тестів (матриця ОС і сесій); production-виклики їх не
    # передають і отримують фактичні значення процесу.
    [CmdletBinding()]
    param(
        [int]$CodePage = 65001,
        [Version]$OSVersion = [Environment]::OSVersion.Version,
        [bool]$UserInteractive = [Environment]::UserInteractive,
        [scriptblock]$SetConsoleOutputEncoding = { param($Encoding) [Console]::OutputEncoding = $Encoding }
    )

    try {
        $consoleEncoding = if ($CodePage -eq 65001) {
            # Конструктор без BOM сумісний з Windows PowerShell 3.0.
            New-Object System.Text.UTF8Encoding($false)
        } else {
            [System.Text.Encoding]::GetEncoding($CodePage)
        }

        # $OutputEncoding використовується під час обміну з консольними
        # програмами, а Console.OutputEncoding узгоджує кодову сторінку
        # самого вікна консолі. Помилка в сеансі без консолі не є критичною.
        $global:OutputEncoding = $consoleEncoding
        if (-not (Test-BRAVOConsoleCodePageChangeSafe -CodePage $CodePage -OSVersion $OSVersion -UserInteractive $UserInteractive)) {
            return $false
        }
        try {
            & $SetConsoleOutputEncoding $consoleEncoding
        } catch {
            return $false
        }

        return $true
    } catch {
        return $false
    }
}

function Test-BRAVOCommandAvailable {
    param([Parameter(Mandatory = $true)][string]$Name)

    # Діагностичний режим дає змогу перевірити fallback-гілки на новій ОС:
    # set BRAVO_FORCE_LEGACY_API=1
    if ($env:BRAVO_FORCE_LEGACY_API -eq "1" -and
        @(
            "Get-CimInstance",
            "Get-FileHash",
            "Test-NetConnection",
            "Get-ScheduledTask",
            "Register-ScheduledTask",
            "ConvertTo-Json",
            "ConvertFrom-Json",
            "Get-ChildItem"
        ) -contains $Name) {
        return $false
    }

    return $null -ne (Get-Command -Name $Name -ErrorAction SilentlyContinue)
}

function ConvertTo-BRAVOAccountSidValue {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$AccountName
    )

    $trimmedAccount = $AccountName.Trim()
    if ([string]::IsNullOrWhiteSpace($trimmedAccount)) {
        return $null
    }

    $canonicalAccount = $trimmedAccount.Replace(" ", "").ToUpperInvariant()
    switch ($canonicalAccount) {
        "SYSTEM" { return "S-1-5-18" }
        "NTAUTHORITY\SYSTEM" { return "S-1-5-18" }
        "LOCALSERVICE" { return "S-1-5-19" }
        "NTAUTHORITY\LOCALSERVICE" { return "S-1-5-19" }
        "NETWORKSERVICE" { return "S-1-5-20" }
        "NTAUTHORITY\NETWORKSERVICE" { return "S-1-5-20" }
    }

    if ($trimmedAccount -match "^(?i)S-\d+(?:-\d+)+$") {
        try {
            return (
                New-Object Security.Principal.SecurityIdentifier($trimmedAccount)
            ).Value
        } catch {
            return $null
        }
    }

    try {
        # Task Scheduler повертає локалізовані назви вбудованих облікових
        # записів (наприклад, "СИСТЕМА"). SID залишається мовно-незалежним.
        $ntAccount = New-Object Security.Principal.NTAccount($trimmedAccount)
        $sid = $ntAccount.Translate(
            [Security.Principal.SecurityIdentifier]
        )
        return [string]$sid.Value
    } catch {
        return $null
    }
}

function Test-BRAVOAccountIdentityEquivalent {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$ExpectedAccount,

        [Parameter(Mandatory = $true)]
        [string]$ActualAccount
    )

    $expectedSid = ConvertTo-BRAVOAccountSidValue -AccountName $ExpectedAccount
    $actualSid = ConvertTo-BRAVOAccountSidValue -AccountName $ActualAccount
    if (-not [string]::IsNullOrWhiteSpace($expectedSid) -and
        -not [string]::IsNullOrWhiteSpace($actualSid)) {
        return [string]::Equals(
            $expectedSid,
            $actualSid,
            [StringComparison]::OrdinalIgnoreCase
        )
    }

    $expectedName = $ExpectedAccount.Trim().Replace(
        "NT AUTHORITY\",
        ""
    )
    $actualName = $ActualAccount.Trim().Replace(
        "NT AUTHORITY\",
        ""
    )
    return [string]::Equals(
        $expectedName,
        $actualName,
        [StringComparison]::OrdinalIgnoreCase
    )
}

function Get-BRAVOCompatibilityInfo {
    $windowsVersion = [Environment]::OSVersion.Version
    $hasCim = Test-BRAVOCommandAvailable -Name "Get-CimInstance"
    $hasFileHash = Test-BRAVOCommandAvailable -Name "Get-FileHash"
    $hasTestNetConnection = Test-BRAVOCommandAvailable -Name "Test-NetConnection"
    $hasScheduledTasks = (
        (Test-BRAVOCommandAvailable -Name "Get-ScheduledTask") -and
        (Test-BRAVOCommandAvailable -Name "Register-ScheduledTask")
    )
    $getChildItemCommand = Get-Command -Name "Get-ChildItem" -ErrorAction SilentlyContinue
    $hasFileDirectorySwitches = (
        (Test-BRAVOCommandAvailable -Name "Get-ChildItem") -and
        $null -ne $getChildItemCommand -and
        $getChildItemCommand.Parameters.ContainsKey("File") -and
        $getChildItemCommand.Parameters.ContainsKey("Directory")
    )

    return New-Object PSObject -Property @{
        PowerShellVersion = $PSVersionTable.PSVersion.ToString()
        WindowsVersion = $windowsVersion.ToString()
        WmiProvider = $(if ($hasCim) { "CIM" } else { "WMI" })
        FileHashProvider = $(if ($hasFileHash) { "Get-FileHash" } else { ".NET" })
        NetworkProvider = $(if ($hasTestNetConnection) { "Test-NetConnection" } else { "TcpClient" })
        ChildItemProvider = $(if ($hasFileDirectorySwitches) { "NativeFilter" } else { "PSIsContainer" })
        TaskSchedulerProvider = $(if ($hasScheduledTasks) { "ScheduledTasks/COM-fallback" } else { "COM" })
        JsonProvider = $(if (Test-BRAVOCommandAvailable -Name "ConvertTo-Json") { "PowerShell" } else { ".NET" })
        IsCompatibilityMode = -not (
            $hasCim -and
            $hasFileHash -and
            $hasTestNetConnection -and
            $hasFileDirectorySwitches
        )
    }
}

function Get-BRAVOPowerShellUpdateRecommendation {
    [CmdletBinding()]
    param(
        [version]$PowerShellVersion = $PSVersionTable.PSVersion,
        [object]$OperatingSystemInfo,
        [int]$DotNetRelease = -1
    )

    $targetVersion = [version]"5.1"
    if ($PowerShellVersion -ge $targetVersion) {
        return New-Object PSObject -Property @{
            IsUpdateRecommended = $false
            IsDirectUpdateSupported = $false
            CurrentVersion = $PowerShellVersion.ToString()
            TargetVersion = $targetVersion.ToString()
            OperatingSystem = [Environment]::OSVersion.VersionString
            Message = $null
        }
    }

    if ($null -eq $OperatingSystemInfo) {
        try {
            $OperatingSystemInfo = Get-BRAVOWmiInstance `
                -ClassName Win32_OperatingSystem |
                Select-Object -First 1
        } catch {
            $OperatingSystemInfo = $null
        }
    }

    $registryProductName = $null
    try {
        $registryProductName = [string](
            Get-ItemProperty `
                -LiteralPath "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion" `
                -Name "ProductName" `
                -ErrorAction Stop
        ).ProductName
    } catch {
        $registryProductName = $null
    }

    $osVersion = if ($null -ne $OperatingSystemInfo -and
        $null -ne $OperatingSystemInfo.Version) {
        [version]([string]$OperatingSystemInfo.Version)
    } else {
        [Environment]::OSVersion.Version
    }
    $osCaption = if ($null -ne $OperatingSystemInfo -and
        -not [string]::IsNullOrWhiteSpace([string]$OperatingSystemInfo.Caption)) {
        ([string]$OperatingSystemInfo.Caption).Trim()
    } elseif (-not [string]::IsNullOrWhiteSpace($registryProductName)) {
        $registryProductName.Trim()
    } else {
        [Environment]::OSVersion.VersionString
    }
    $servicePackMajor = if ($null -ne $OperatingSystemInfo -and
        $null -ne $OperatingSystemInfo.ServicePackMajorVersion) {
        [int]$OperatingSystemInfo.ServicePackMajorVersion
    } else {
        $environmentServicePack = [string][Environment]::OSVersion.ServicePack
        if ($environmentServicePack -match "(\d+)") {
            [int]$matches[1]
        } else {
            0
        }
    }
    $productType = if ($null -ne $OperatingSystemInfo -and
        $null -ne $OperatingSystemInfo.ProductType) {
        [int]$OperatingSystemInfo.ProductType
    } elseif ($osCaption -match "(?i)\bServer\b") {
        3
    } else {
        1
    }
    $isServer = $productType -ne 1
    $directUpdateSupported = $false
    $action = $null

    if ($DotNetRelease -lt 0) {
        try {
            $DotNetRelease = [int](
                Get-ItemProperty `
                    -LiteralPath "HKLM:\SOFTWARE\Microsoft\NET Framework Setup\NDP\v4\Full" `
                    -Name "Release" `
                    -ErrorAction Stop
            ).Release
        } catch {
            $DotNetRelease = 0
        }
    }
    # Мінімальна версія для WMF 5.1 — .NET Framework 4.5.2.
    $hasRequiredDotNet = $DotNetRelease -ge 379893

    if ($osVersion.Major -eq 6 -and $osVersion.Minor -eq 1) {
        if ($servicePackMajor -ge 1) {
            $directUpdateSupported = $true
            $action = "можна встановити Windows Management Framework 5.1"
        } else {
            $action = "спочатку встановіть Service Pack 1, після цього Windows Management Framework 5.1"
        }
    } elseif ($osVersion.Major -eq 6 -and $osVersion.Minor -eq 2) {
        if ($isServer) {
            $directUpdateSupported = $true
            $action = "можна встановити Windows Management Framework 5.1"
        } else {
            $action = "для Windows 8 спочатку потрібне оновлення ОС до Windows 8.1 або новішої"
        }
    } elseif ($osVersion.Major -eq 6 -and $osVersion.Minor -eq 3) {
        $directUpdateSupported = $true
        $action = "можна встановити Windows Management Framework 5.1"
    } elseif ($osVersion.Major -ge 10) {
        $action = "PowerShell 5.1 є компонентом Windows; виконайте Windows Update або відновлення системних компонентів"
    } elseif ($osVersion.Major -gt 6 -or
        ($osVersion.Major -eq 6 -and $osVersion.Minor -gt 3)) {
        $action = "оновіть PowerShell засобами оновлення поточної версії Windows"
    } else {
        $action = "ця версія Windows не підтримує рекомендоване оновлення; спочатку оновіть ОС"
    }

    $wmf51OsFamily = (
        $osVersion.Major -eq 6 -and
        $osVersion.Minor -ge 1 -and
        $osVersion.Minor -le 3
    )
    if ($wmf51OsFamily -and -not $hasRequiredDotNet) {
        if ($directUpdateSupported) {
            $directUpdateSupported = $false
            $action = (
                "спочатку встановіть .NET Framework 4.5.2 або новіший, " +
                "після цього Windows Management Framework 5.1"
            )
        } elseif ($action -notmatch "\.NET Framework") {
            $action += "; перед встановленням WMF 5.1 також потрібен .NET Framework 4.5.2 або новіший"
        }
    }

    $availabilityText = if ($directUpdateSupported) {
        "Можливе пряме оновлення"
    } else {
        "Пряме оновлення зараз недоступне"
    }
    $message = (
        "{0}: поточна версія PowerShell {1}, рекомендована 5.1. " +
        "ОС: {2}. Дія: {3}. Пакет оновлення завантажуйте лише з офіційного " +
        "Microsoft Download Center або Microsoft Update Catalog; після встановлення перезавантажте ПК. " +
        "Скрипт продовжує роботу, автоматичне встановлення не виконується."
    ) -f $availabilityText, $PowerShellVersion, $osCaption, $action

    return New-Object PSObject -Property @{
        IsUpdateRecommended = $true
        IsDirectUpdateSupported = $directUpdateSupported
        CurrentVersion = $PowerShellVersion.ToString()
        TargetVersion = $targetVersion.ToString()
        OperatingSystem = $osCaption
        OperatingSystemVersion = $osVersion.ToString()
        ServicePackMajorVersion = $servicePackMajor
        DotNetRelease = $DotNetRelease
        HasRequiredDotNet = $hasRequiredDotNet
        IsServer = $isServer
        Message = $message
    }
}

function Get-BRAVOWmiInstance {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ClassName,
        [string]$Namespace = "root\cimv2",
        [string]$Filter
    )

    if (Test-BRAVOCommandAvailable -Name "Get-CimInstance") {
        $parameters = @{
            ClassName = $ClassName
            Namespace = $Namespace
            ErrorAction = "Stop"
        }
        if (-not [string]::IsNullOrWhiteSpace($Filter)) {
            $parameters.Filter = $Filter
        }
        try {
            return @(Get-CimInstance @parameters)
        } catch {
            # Старі CIM/WinRM-конфігурації іноді присутні, але не працюють.
            # У такому разі повторюємо запит через DCOM/WMI.
        }
    }

    $wmiParameters = @{
        Class = $ClassName
        Namespace = $Namespace
        ErrorAction = "Stop"
    }
    if (-not [string]::IsNullOrWhiteSpace($Filter)) {
        $wmiParameters.Filter = $Filter
    }
    return @(Get-WmiObject @wmiParameters)
}

function Get-BRAVOFiles {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true, ParameterSetName = "Path")][string]$Path,
        [Parameter(Mandatory = $true, ParameterSetName = "LiteralPath")][string]$LiteralPath,
        [string]$Filter = "*",
        [switch]$Recurse,
        [switch]$Force
    )

    $parameters = @{
        Filter = $Filter
        ErrorAction = "SilentlyContinue"
    }
    if ($PSCmdlet.ParameterSetName -eq "LiteralPath") {
        $parameters.LiteralPath = $LiteralPath
    } else {
        $parameters.Path = $Path
    }
    if ($Recurse) {
        $parameters.Recurse = $true
    }
    if ($Force) {
        $parameters.Force = $true
    }

    $command = Get-Command -Name "Get-ChildItem" -ErrorAction Stop
    if ((Test-BRAVOCommandAvailable -Name "Get-ChildItem") -and
        $command.Parameters.ContainsKey("File")) {
        $parameters.File = $true
        return @(Get-ChildItem @parameters)
    }

    return @(Get-ChildItem @parameters | Where-Object { -not $_.PSIsContainer })
}

function Get-BRAVODirectories {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [string]$Filter = "*",
        [switch]$Recurse
    )

    $parameters = @{
        Path = $Path
        Filter = $Filter
        ErrorAction = "SilentlyContinue"
    }
    if ($Recurse) {
        $parameters.Recurse = $true
    }

    $command = Get-Command -Name "Get-ChildItem" -ErrorAction Stop
    if ((Test-BRAVOCommandAvailable -Name "Get-ChildItem") -and
        $command.Parameters.ContainsKey("Directory")) {
        $parameters.Directory = $true
        return @(
            Get-ChildItem @parameters |
                Where-Object {
                    ($_.Attributes -band [IO.FileAttributes]::ReparsePoint) -eq 0
                }
        )
    }

    return @(
        Get-ChildItem @parameters |
            Where-Object {
                $_.PSIsContainer -and
                ($_.Attributes -band [IO.FileAttributes]::ReparsePoint) -eq 0
            }
    )
}

function Get-BRAVOFileHash {
    # #498: власне хешування через FileStream з буфером 1 MiB замість
    # Get-FileHash (читає по 4 KB). Контракт той самий: -LiteralPath,
    # відсутній шлях кидає виняток, каталог мовчки дає нічого (як Get-FileHash),
    # фабрика хешера в тому ж порядку, що й Get-FileHash, для сумісності з FIPS
    # (${Algorithm}CryptoServiceProvider, а не SHA512Managed).
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [ValidateSet("MD5", "SHA1", "SHA256", "SHA384", "SHA512")]
        [string]$Algorithm = "SHA512"
    )

    $bufferSize = 1048576  # #498: 1 MiB, а не 4 MiB (LOH, 32-бітні хости)
    $stream = $null
    $hasher = $null
    try {
        $resolved = @(Resolve-Path -LiteralPath $Path -ErrorAction Stop | ForEach-Object { $_.ProviderPath })
        if ($resolved.Count -ne 1) {
            throw "Шлях має вказувати рівно на один елемент: $Path"
        }
        $p = $resolved[0]
        if (Test-Path -LiteralPath $p -PathType Container) {
            return
        }

        $hasherType = "System.Security.Cryptography.${Algorithm}CryptoServiceProvider" -as [Type]
        if ($null -ne $hasherType) {
            $hasher = New-Object -TypeName $hasherType.FullName
        } else {
            $algorithmType = "System.Security.Cryptography.$Algorithm" -as [Type]
            if ($null -ne $algorithmType) {
                $hasher = $algorithmType::Create()
            }
        }
        if ($null -eq $hasher) {
            throw "Алгоритм хешування не підтримується: $Algorithm"
        }
        $stream = New-Object -TypeName System.IO.FileStream -ArgumentList @(
            $p,
            [System.IO.FileMode]::Open,
            [System.IO.FileAccess]::Read,
            [System.IO.FileShare]::Read,
            [int]$bufferSize,
            [System.IO.FileOptions]::SequentialScan
        ) -ErrorAction Stop
        $hashBytes = $hasher.ComputeHash($stream)
        return New-Object PSObject -Property @{
            Algorithm = $Algorithm
            Hash = ([System.BitConverter]::ToString($hashBytes)).Replace("-", "")
            Path = $p
        }
    } catch {
        # Помилка конструктора (statement-terminating) без зовнішнього try інакше
        # дала б мовчазний $null; перекидаємо як завершальний виняток.
        throw
    } finally {
        if ($null -ne $hasher) {
            $hasher.Dispose()
        }
        if ($null -ne $stream) {
            $stream.Dispose()
        }
    }
}

function Get-BRAVOOSSupportTier {
    # Аудит P0.4: попередній README блок "Windows 7 / Windows Server 2008 R2
    # або новіша" фактично не мав жодного рівня — усе, що технічно
    # запускалось, вважалось однаково підтримуваним. Ця функція formalizує
    # три рівні (Supported/LegacyBestEffort/Unsupported) і повертає точну
    # версію ОС/build/PowerShell/.NET для журналу, незалежно від рівня.
    [CmdletBinding()]
    param(
        # OperatingSystemInfo — той самий injectable-патерн, що й у
        # Get-BRAVOPowerShellUpdateRecommendation: об'єкт з .Version/.Caption/
        # .ProductType (як Win32_OperatingSystem), щоб self-test міг
        # підставити синтетичні дані без реальної іншої ОС.
        [object]$OperatingSystemInfo,
        [version]$PowerShellVersion = $PSVersionTable.PSVersion,
        [int]$DotNetRelease = -1
    )

    if ($null -eq $OperatingSystemInfo) {
        try {
            $OperatingSystemInfo = Get-BRAVOWmiInstance `
                -ClassName Win32_OperatingSystem |
                Select-Object -First 1
        } catch {
            $OperatingSystemInfo = $null
        }
    }

    $registryProductName = $null
    try {
        $registryProductName = [string](
            Get-ItemProperty `
                -LiteralPath "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion" `
                -Name "ProductName" `
                -ErrorAction Stop
        ).ProductName
    } catch {
        $registryProductName = $null
    }

    $osVersion = if ($null -ne $OperatingSystemInfo -and
        $null -ne $OperatingSystemInfo.Version) {
        [version]([string]$OperatingSystemInfo.Version)
    } else {
        [Environment]::OSVersion.Version
    }
    $osCaption = if ($null -ne $OperatingSystemInfo -and
        -not [string]::IsNullOrWhiteSpace([string]$OperatingSystemInfo.Caption)) {
        ([string]$OperatingSystemInfo.Caption).Trim()
    } elseif (-not [string]::IsNullOrWhiteSpace($registryProductName)) {
        $registryProductName.Trim()
    } else {
        [Environment]::OSVersion.VersionString
    }
    $productType = if ($null -ne $OperatingSystemInfo -and
        $null -ne $OperatingSystemInfo.ProductType) {
        [int]$OperatingSystemInfo.ProductType
    } elseif ($osCaption -match "(?i)\bServer\b") {
        3
    } else {
        1
    }
    $isServer = $productType -ne 1

    if ($DotNetRelease -lt 0) {
        try {
            $DotNetRelease = [int](
                Get-ItemProperty `
                    -LiteralPath "HKLM:\SOFTWARE\Microsoft\NET Framework Setup\NDP\v4\Full" `
                    -Name "Release" `
                    -ErrorAction Stop
            ).Release
        } catch {
            $DotNetRelease = 0
        }
    }

    # Рівень за самою ОС (build 10.0.17763 — Windows Server 2019 RTM).
    $osTier = if ($osVersion.Major -eq 6 -and $osVersion.Minor -eq 1) {
        "Unsupported" # Windows 7 / Server 2008 R2
    } elseif ($osVersion.Major -eq 6 -and ($osVersion.Minor -eq 2 -or $osVersion.Minor -eq 3)) {
        "LegacyBestEffort" # Windows 8/8.1, Server 2012/2012 R2
    } elseif ($osVersion.Major -ge 10) {
        if ($isServer -and $osVersion.Build -lt 17763) {
            "LegacyBestEffort" # Server 2016 та ранішні білди гілки 10.0
        } else {
            "Supported" # Server 2019+, Windows 10/11
        }
    } else {
        "Unsupported" # усе старіше за Windows 7 / Server 2008 R2
    }

    # Рівень за PowerShell: 5.1 потрібна для "Supported"; 3.x — явно
    # unsupported (аудит називає PowerShell 3.0 unsupported окремим пунктом,
    # незалежно від того, наскільки нова сама ОС).
    $psTier = if ($PowerShellVersion.Major -ge 5 -and
        ($PowerShellVersion.Major -gt 5 -or $PowerShellVersion.Minor -ge 1)) {
        "Supported"
    } elseif ($PowerShellVersion.Major -eq 4) {
        "LegacyBestEffort"
    } else {
        "Unsupported"
    }

    $tierRank = @{ Unsupported = 0; LegacyBestEffort = 1; Supported = 2 }
    $tier = if ($tierRank[$osTier] -le $tierRank[$psTier]) { $osTier } else { $psTier }

    $message = switch ($tier) {
        "Unsupported" {
            (
                "ОС {0} (версія {1}) або PowerShell {2} не входять до підтримуваного " +
                "baseline BRAVO (Windows Server 2019+/Windows 10/11, PowerShell 5.1). " +
                "Production-запуск заблоковано. Встановіть змінну середовища " +
                "BRAVO_ALLOW_UNSUPPORTED_OS=1, якщо потрібно свідомо продовжити " +
                "на цій системі."
            ) -f $osCaption, $osVersion, $PowerShellVersion
        }
        "LegacyBestEffort" {
            (
                "ОС {0} (версія {1}) або PowerShell {2} належать до рівня " +
                "'legacy best-effort' (наприклад Windows Server 2012 R2/2016) — " +
                "підтримуються без гарантій, рекомендовано перейти на Windows " +
                "Server 2019+ або Windows 10/11 з PowerShell 5.1."
            ) -f $osCaption, $osVersion, $PowerShellVersion
        }
        default { $null }
    }

    return New-Object PSObject -Property @{
        Tier = $tier
        OperatingSystem = $osCaption
        OperatingSystemVersion = $osVersion.ToString()
        Build = [string]$osVersion.Build
        IsServer = $isServer
        PowerShellVersion = $PowerShellVersion.ToString()
        DotNetRelease = $DotNetRelease
        Message = $message
    }
}

function Get-BRAVOToolIntegrityRecommendation {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string[]]$ToolPaths,
        [Parameter(Mandatory = $true)][string]$ManifestPath
    )

    # Довіряємо стану на перший запуск (trust-on-first-use) і зберігаємо
    # контрольні суми SHA-256 у маніфесті поруч із самими інструментами —
    # той самий каталог, який Set-BRAVOProtectedRuntimeAcl вже захищає
    # рекурсивно (запис лише для SYSTEM/Administrators). Це виявляє
    # випадкове пошкодження чи підміну файлу між запусками, але не
    # замінює зовнішній підпис виробника: якщо зловмисник мав доступ на
    # запис у момент першого запуску, і файл, і маніфест можна підмінити
    # одночасно.
    #
    # Відсутність інструменту на диску — це окрема, вже наявна перевірка
    # шляхів (Test-PathWithLog тощо); тут перевіряється лише цілісність
    # того, що реально присутнє.
    $existingTools = @(
        $ToolPaths |
        Where-Object {
            -not [string]::IsNullOrWhiteSpace($_) -and
            (Test-Path -LiteralPath $_ -PathType Leaf)
        }
    )
    if ($existingTools.Count -eq 0) {
        return New-Object PSObject -Property @{
            HasIntegrityIssue = $false
            Message = $null
            ManifestPath = $ManifestPath
            MismatchedTools = @()
        }
    }

    $manifest = @{}
    $manifestExisted = Test-Path -LiteralPath $ManifestPath -PathType Leaf
    if ($manifestExisted) {
        try {
            $rawManifest = [System.IO.File]::ReadAllText($ManifestPath, [System.Text.Encoding]::UTF8)
            $parsedManifest = ConvertFrom-BRAVOJson -InputObject $rawManifest
            foreach ($manifestProperty in $parsedManifest.PSObject.Properties) {
                $manifest[$manifestProperty.Name] = [string]$manifestProperty.Value
            }
        } catch {
            # Пошкоджений маніфест не повинен зупиняти роботу — трактуємо
            # як відсутній і перестворюємо базову лінію нижче.
            $manifest = @{}
            $manifestExisted = $false
        }
    }

    $mismatchedTools = New-Object System.Collections.Generic.List[string]
    $manifestChanged = $false
    foreach ($toolPath in $existingTools) {
        $toolName = [System.IO.Path]::GetFileName($toolPath)
        try {
            $currentHash = (Get-BRAVOFileHash -Path $toolPath -Algorithm SHA256 -ErrorAction Stop).Hash.ToUpperInvariant()
        } catch {
            continue
        }
        if ($manifest.ContainsKey($toolName)) {
            if (-not [string]::Equals(
                    $manifest[$toolName],
                    $currentHash,
                    [System.StringComparison]::OrdinalIgnoreCase
                )) {
                [void]$mismatchedTools.Add($toolName)
            }
        } else {
            $manifest[$toolName] = $currentHash
            $manifestChanged = $true
        }
    }

    if (-not $manifestExisted -or $manifestChanged) {
        try {
            $manifestDirectory = Split-Path -Path $ManifestPath -Parent
            if (-not [string]::IsNullOrWhiteSpace($manifestDirectory) -and
                -not (Test-Path -LiteralPath $manifestDirectory -PathType Container)) {
                [void][System.IO.Directory]::CreateDirectory($manifestDirectory)
            }
            $manifestJson = $manifest | ConvertTo-BRAVOJson
            [System.IO.File]::WriteAllText(
                $ManifestPath,
                $manifestJson,
                (New-Object System.Text.UTF8Encoding($true))
            )
        } catch {
            # Не вдалося зберегти базову лінію зараз — спробуємо на наступному
            # запуску; це не привід зупиняти поточну операцію.
        }
    }

    if ($mismatchedTools.Count -eq 0) {
        return New-Object PSObject -Property @{
            HasIntegrityIssue = $false
            Message = $null
            ManifestPath = $ManifestPath
            MismatchedTools = @()
        }
    }

    $toolWord = if ($mismatchedTools.Count -eq 1) { "інструмента" } else { "інструментів" }
    $message = (
        "Виявлено розбіжність контрольної суми для {0}: {1}. Це може бути " +
        "легітимне оновлення інструменту або ознака підміни файлу. Якщо " +
        "оновлення свідоме — видаліть '{2}', щоб зафіксувати нову базову " +
        "лінію. Якщо ні — перевірте походження файлу й права доступу до " +
        "каталогу Tools. Скрипт продовжує роботу, автоматичних дій не виконується."
    ) -f $toolWord, ($mismatchedTools -join ", "), $ManifestPath

    return New-Object PSObject -Property @{
        HasIntegrityIssue = $true
        Message = $message
        ManifestPath = $ManifestPath
        MismatchedTools = @($mismatchedTools)
    }
}

function Test-BRAVOToolManifestIntegrity {
    [CmdletBinding()]
    param(
        # Каталог Tools, який перевіряємо.
        [Parameter(Mandatory = $true)][string]$ToolsDirectory,

        # Version-controlled TOOLS_MANIFEST.json з еталонними хешами.
        [Parameter(Mandatory = $true)][string]$ManifestPath,

        # Enforce — блокувати запуск при будь-якій розбіжності.
        # Warn — лише повідомляти (поведінка, сумісна з попередньою
        # моделлю trust-on-first-use).
        [ValidateSet('Enforce', 'Warn')]
        [string]$Mode = 'Enforce',

        # Ін'єкція вмісту маніфесту для self-test без файлу на диску.
        [string]$ManifestContent
    )

    # Принципова відмінність від Get-BRAVOToolIntegrityRecommendation:
    # ця функція НІКОЛИ не створює й не оновлює маніфест. Еталон —
    # частина репозиторію, він потрапляє на сервер разом з комплектом і
    # проходить код-рев'ю. Функція, яка вміє записати новий baseline на
    # production-сервері, знецінює саму перевірку: зловмисник, що має
    # права на підміну 7za.exe, тим самим доступом перепише й baseline.
    #
    # Найнебезпечніший сценарій, який це закриває: scheduled task
    # виконується від NT AUTHORITY\SYSTEM, тому підмінений 7za.exe або
    # WinSCP.com отримує найвищі права в системі.

    $result = [pscustomobject]@{
        IsValid = $true
        Mode = $Mode
        ManifestPath = $ManifestPath
        MismatchedTools = @()
        MissingTools = @()
        UnknownTools = @()
        Message = $null
        ShouldBlock = $false
    }

    $rawManifest = $null
    if ($PSBoundParameters.ContainsKey('ManifestContent')) {
        $rawManifest = $ManifestContent
    } elseif (Test-Path -LiteralPath $ManifestPath -PathType Leaf) {
        try {
            $rawManifest = [System.IO.File]::ReadAllText($ManifestPath, [System.Text.Encoding]::UTF8)
        } catch {
            $rawManifest = $null
        }
    }

    # Відсутній або пошкоджений еталон у режимі Enforce — це відмова, а
    # не привід мовчки продовжити: саме видалення маніфесту було б
    # найпростішим способом обійти перевірку.
    if ([string]::IsNullOrWhiteSpace($rawManifest)) {
        $result.IsValid = $false
        $result.Message = "Не знайдено або не вдалося прочитати еталонний маніфест інструментів: $ManifestPath"
        $result.ShouldBlock = ($Mode -eq 'Enforce')
        return $result
    }

    try {
        $parsed = ConvertFrom-BRAVOJson -InputObject $rawManifest
    } catch {
        $result.IsValid = $false
        $result.Message = "Пошкоджений еталонний маніфест інструментів ($ManifestPath): $($_.Exception.Message)"
        $result.ShouldBlock = ($Mode -eq 'Enforce')
        return $result
    }

    $expected = @{}
    if ($null -ne $parsed -and $null -ne $parsed.tools) {
        foreach ($property in $parsed.tools.PSObject.Properties) {
            $expected[$property.Name] = ([string]$property.Value).Trim()
        }
    }
    if ($expected.Count -eq 0) {
        $result.IsValid = $false
        $result.Message = "Еталонний маніфест інструментів не містить жодного запису: $ManifestPath"
        $result.ShouldBlock = ($Mode -eq 'Enforce')
        return $result
    }

    $mismatched = New-Object System.Collections.Generic.List[string]
    $missing = New-Object System.Collections.Generic.List[string]
    $unknown = New-Object System.Collections.Generic.List[string]

    foreach ($toolName in @($expected.Keys)) {
        $toolPath = Join-Path $ToolsDirectory $toolName
        if (-not (Test-Path -LiteralPath $toolPath -PathType Leaf)) {
            [void]$missing.Add($toolName)
            continue
        }
        try {
            $actualHash = (Get-BRAVOFileHash -Path $toolPath -Algorithm SHA256 -ErrorAction Stop).Hash.ToUpperInvariant()
        } catch {
            # Нечитабельний файл трактуємо як розбіжність, а не як "все
            # гаразд": заблокований на читання бінарник міг бути саме
            # щойно підмінений.
            [void]$mismatched.Add("$toolName (не вдалося обчислити хеш: $($_.Exception.Message))")
            continue
        }
        if (-not [string]::Equals($expected[$toolName], $actualHash, [System.StringComparison]::OrdinalIgnoreCase)) {
            [void]$mismatched.Add($toolName)
        }
    }

    # Сторонній .exe/.dll/.com у Tools/ — це порушення, а не лише
    # інформація. Причина — DLL side-loading: щоб виконати довільний код,
    # зловмиснику не обов'язково підміняти WinSCP.exe чи 7za.exe. Windows
    # шукає залежності насамперед у каталозі самого виконуваного файлу,
    # тому достатньо ПІДКЛАСТИ DLL з відповідним іменем — жоден хеш у
    # маніфесті при цьому не зміниться, бо самі інструменти лишились
    # недоторканими. Легітимна додаткова залежність має бути внесена в
    # TOOLS_MANIFEST.json свідомо, через код-рев'ю.
    if (Test-Path -LiteralPath $ToolsDirectory -PathType Container) {
        $presentExecutables = @(
            Get-ChildItem -LiteralPath $ToolsDirectory -File -ErrorAction SilentlyContinue |
                Where-Object { $_.Extension -in @('.exe', '.dll', '.com') } |
                ForEach-Object { $_.Name }
        )
        foreach ($presentName in $presentExecutables) {
            if (-not $expected.ContainsKey($presentName)) {
                [void]$unknown.Add($presentName)
            }
        }
    }

    $result.MismatchedTools = @($mismatched)
    $result.MissingTools = @($missing)
    $result.UnknownTools = @($unknown)

    $hasViolation = (
        $mismatched.Count -gt 0 -or
        $missing.Count -gt 0 -or
        $unknown.Count -gt 0
    )
    if (-not $hasViolation) {
        return $result
    }

    $result.IsValid = $false
    $result.ShouldBlock = ($Mode -eq 'Enforce')

    $details = New-Object System.Collections.Generic.List[string]
    if ($mismatched.Count -gt 0) {
        [void]$details.Add("контрольна сума не збігається з еталоном: $($mismatched -join ', ')")
    }
    if ($missing.Count -gt 0) {
        [void]$details.Add("вiдсутнi файли з еталонного манiфесту: $($missing -join ', ')")
    }
    if ($unknown.Count -gt 0) {
        [void]$details.Add(
            "стороннi виконуванi файли, яких немає в манiфестi (ризик DLL side-loading): $($unknown -join ', ')"
        )
    }

    $action = if ($Mode -eq 'Enforce') {
        "Запуск заблоковано (ToolIntegrityMode = Enforce)."
    } else {
        "Запуск продовжується (ToolIntegrityMode = Warn), але це слiд перевiрити."
    }

    $result.Message = (
        "ЦIЛIСНIСТЬ IНСТРУМЕНТIВ ПОРУШЕНО: {0}. {1} Заплановане завдання виконується вiд " +
        "NT AUTHORITY\SYSTEM, тому пiдмiнений iнструмент отримав би найвищi права в системi. " +
        "Якщо оновлення iнструментiв свiдоме — оновiть TOOLS_MANIFEST.json у репозиторiї " +
        "(ci\Update-BRAVOToolsManifest.ps1 -Apply) i розгорнiть новий комплект; манiфест " +
        "навмисно не оновлюється автоматично на серверi."
    ) -f ($details -join "; "), $action

    return $result
}

function Test-BRAVOTcpConnection {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ComputerName,
        [Parameter(Mandatory = $true)][int]$Port,
        [int]$TimeoutMilliseconds = 5000
    )

    # Test-NetConnection малює власний Write-Progress ("Attempting TCP
    # connect", "Waiting for response"), який перекриває єдиний індикатор
    # BRAVO. Локальне присвоєння $ProgressPreference (без $global:/$script:)
    # цього надійно НЕ придушує — реальний випадок: прогрес-бокс Test-NetConnection
    # все одно з'являвся в консолі поверх кроків BRAVO, хоча за дизайном мав
    # бути прихованим. Відомий нюанс Windows PowerShell 5.1: сам командлет
    # не завжди резолвить preference-змінну лише з локального scope
    # виклику. Тому тимчасово підміняємо ГЛОБАЛЬНЕ значення й гарантовано
    # повертаємо попереднє в finally — саме так, як і задумувалось коментарем
    # вище (не має вплинути на прогрес BRAVO за межами цієї функції).
    $previousGlobalProgressPreference = $global:ProgressPreference
    $global:ProgressPreference = 'SilentlyContinue'
    try {
        if (Test-BRAVOCommandAvailable -Name "Test-NetConnection") {
            try {
                return [bool](Test-NetConnection `
                    -ComputerName $ComputerName `
                    -Port $Port `
                    -InformationLevel Quiet `
                    -WarningAction SilentlyContinue `
                    -ErrorAction Stop)
            } catch {
                # Якщо командлет є, але не підтримується поточною ОС/мережею,
                # перевіряємо той самий TCP endpoint через .NET.
            }
        }

        $client = New-Object System.Net.Sockets.TcpClient
        $asyncResult = $null
        try {
            $asyncResult = $client.BeginConnect($ComputerName, $Port, $null, $null)
            if (-not $asyncResult.AsyncWaitHandle.WaitOne($TimeoutMilliseconds, $false)) {
                return $false
            }
            $client.EndConnect($asyncResult)
            return $client.Connected
        } catch {
            return $false
        } finally {
            if ($null -ne $asyncResult -and $null -ne $asyncResult.AsyncWaitHandle) {
                $asyncResult.AsyncWaitHandle.Close()
            }
            $client.Close()
        }
    } finally {
        $global:ProgressPreference = $previousGlobalProgressPreference
    }
}

function Get-BRAVOScheduledTaskState {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$TaskPath,
        [Parameter(Mandatory = $true)][string]$TaskName
    )

    $normalizedPath = if ([string]::IsNullOrWhiteSpace($TaskPath) -or $TaskPath -eq "\") {
        "\"
    } else {
        "\" + $TaskPath.Trim("\") + "\"
    }

    if (Test-BRAVOCommandAvailable -Name "Get-ScheduledTask") {
        try {
            $task = Get-ScheduledTask `
                -TaskPath $normalizedPath `
                -TaskName $TaskName `
                -ErrorAction Stop
            return New-Object PSObject -Property @{
                Exists = $true
                State = [string]$task.State
                IsRunning = ([string]$task.State -eq "Running")
                Provider = "ScheduledTasks"
                Task = $task
            }
        } catch {
            # Windows 8+ може мати модуль, але провайдер іноді недоступний.
            # Повторюємо перевірку через базовий COM API планувальника.
        }
    }

    try {
        $service = New-Object -ComObject "Schedule.Service"
        $service.Connect()
        $folderPath = if ($normalizedPath -eq "\") {
            "\"
        } else {
            $normalizedPath.TrimEnd("\")
        }
        $folder = $service.GetFolder($folderPath)
        $task = $folder.GetTask($TaskName)
        return New-Object PSObject -Property @{
            Exists = $true
            State = $(switch ([int]$task.State) {
                0 { "Unknown" }
                1 { "Disabled" }
                2 { "Queued" }
                3 { "Ready" }
                4 { "Running" }
                default { [string]$task.State }
            })
            IsRunning = ([int]$task.State -eq 4)
            Provider = "COM"
            Task = $task
        }
    } catch {
        # Рев'ю PR #432 (A-P3-2): «задачі немає» — лише HRESULT 0x80070002
        # (задачу не знайдено) чи 0x80070003 (немає теки задач). Інша помилка
        # COM (доступ, недоступна служба Планувальника) — State 'Unavailable'
        # з текстом у Error: викликач не має приймати її за відсутню задачу.
        $comNotFound = $false
        for ($comException = $_.Exception; $null -ne $comException; $comException = $comException.InnerException) {
            if (@(-2147024894, -2147024893) -contains [int]$comException.HResult) { $comNotFound = $true; break }
        }
        return New-Object PSObject -Property @{
            Exists = $false
            State = $(if ($comNotFound) { "NotFound" } else { "Unavailable" })
            IsRunning = $false
            Provider = "COM"
            Task = $null
            Error = $(if ($comNotFound) { $null } else { $_.Exception.Message })
        }
    }
}

function Start-BRAVOScheduledTask {
    # Запуск зареєстрованої задачі Планувальника «зараз» (#314 FR-7: Health
    # просить Планувальник запустити BRAVO_SERVICE_RECOVERY, а не стартує
    # службу сам). Той самий вибір провайдера, що в Get-BRAVOScheduledTaskState:
    # Start-ScheduledTask (Windows 8+), інакше COM IRegisteredTask.Run($null)
    # (Task Scheduler 2.0, Windows 7 / Server 2008 R2 без модуля ScheduledTasks).
    # Відсутню, вимкнену чи вже запущену задачу не запускає (MultipleInstances
    # задачі вирішив би те саме, але викликач має знати причину). Не кидає:
    # збій запуску — у Error. Exists = $false з непорожнім Error — стан задачі
    # не прочитано (помилка COM), а не «задачі немає».
    # Повертає { Exists; Enabled; AlreadyRunning; Started; Error }.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$TaskPath,
        [Parameter(Mandatory = $true)][string]$TaskName
    )

    $result = New-Object PSObject -Property @{
        Exists = $false
        Enabled = $false
        AlreadyRunning = $false
        Started = $false
        Error = $null
    }
    try {
        $taskState = Get-BRAVOScheduledTaskState -TaskPath $TaskPath -TaskName $TaskName
    } catch {
        $result.Error = $_.Exception.Message
        return $result
    }
    if (-not [bool]$taskState.Exists) {
        # Стан не прочитано (не «задачі немає», A-P3-2) — причина в Error.
        $stateErrorProperty = $taskState.PSObject.Properties['Error']
        if ($null -ne $stateErrorProperty -and -not [string]::IsNullOrWhiteSpace([string]$stateErrorProperty.Value)) {
            $result.Error = 'стан задачі не прочитано: ' + [string]$stateErrorProperty.Value
        }
        return $result
    }
    $result.Exists = $true
    $result.Enabled = ([string]$taskState.State -ne 'Disabled')
    if (-not $result.Enabled) { return $result }
    if ([bool]$taskState.IsRunning) {
        $result.AlreadyRunning = $true
        return $result
    }
    try {
        if ([string]$taskState.Provider -eq 'ScheduledTasks') {
            Start-ScheduledTask -InputObject $taskState.Task -ErrorAction Stop
        } else {
            [void]$taskState.Task.Run($null)
        }
        $result.Started = $true
    } catch {
        $result.Error = $_.Exception.Message
    }
    return $result
}

function Enable-BRAVOTls12 {
    # 3072 = TLS 1.2. Число працює навіть у старих .NET, де enum Tls12
    # ще не має символічного імені.
    $tls12 = [Enum]::ToObject([System.Net.SecurityProtocolType], 3072)
    [System.Net.ServicePointManager]::SecurityProtocol =
        [System.Net.ServicePointManager]::SecurityProtocol -bor $tls12
}

function Read-BRAVOTextFile {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [System.Text.Encoding]$Encoding = [System.Text.Encoding]::UTF8
    )

    return [System.IO.File]::ReadAllText($Path, $Encoding)
}

function ConvertTo-BRAVOJsonCompatibleObject {
    param(
        [object]$Value,
        [int]$Depth,
        [int]$CurrentDepth = 0
    )

    if ($null -eq $Value) {
        return $null
    }
    if ($CurrentDepth -ge $Depth -or
        $Value -is [string] -or
        $Value -is [char] -or
        $Value -is [bool] -or
        $Value -is [datetime] -or
        $Value.GetType().IsPrimitive -or
        $Value -is [decimal]) {
        return $Value
    }
    if ($Value -is [System.Collections.IDictionary]) {
        $dictionary = @{}
        foreach ($key in $Value.Keys) {
            $dictionary[[string]$key] = ConvertTo-BRAVOJsonCompatibleObject `
                -Value $Value[$key] `
                -Depth $Depth `
                -CurrentDepth ($CurrentDepth + 1)
        }
        return $dictionary
    }
    if ($Value -is [System.Collections.IEnumerable]) {
        $items = New-Object System.Collections.ArrayList
        foreach ($item in $Value) {
            [void]$items.Add((ConvertTo-BRAVOJsonCompatibleObject `
                -Value $item `
                -Depth $Depth `
                -CurrentDepth ($CurrentDepth + 1)))
        }
        return @($items)
    }

    $properties = @{}
    foreach ($property in $Value.PSObject.Properties) {
        if ($property.MemberType -match "Property") {
            $properties[$property.Name] = ConvertTo-BRAVOJsonCompatibleObject `
                -Value $property.Value `
                -Depth $Depth `
                -CurrentDepth ($CurrentDepth + 1)
        }
    }
    return $properties
}

function ConvertTo-BRAVOJson {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true, ValueFromPipeline = $true)][object]$InputObject,
        [int]$Depth = 5,
        [switch]$Compress
    )

    process {
        if (Test-BRAVOCommandAvailable -Name "ConvertTo-Json") {
            if ($Compress) {
                return ($InputObject | ConvertTo-Json -Depth $Depth -Compress)
            }
            return ($InputObject | ConvertTo-Json -Depth $Depth)
        }

        Add-Type -AssemblyName System.Web.Extensions -ErrorAction Stop
        $serializer = New-Object System.Web.Script.Serialization.JavaScriptSerializer
        $serializer.MaxJsonLength = [int]::MaxValue
        $compatibleObject = ConvertTo-BRAVOJsonCompatibleObject `
            -Value $InputObject `
            -Depth $Depth
        return $serializer.Serialize($compatibleObject)
    }
}

function ConvertFrom-BRAVOJsonCompatibleObject {
    param([object]$Value)

    if ($null -eq $Value -or $Value -is [string] -or $Value.GetType().IsPrimitive) {
        return $Value
    }
    if ($Value -is [System.Collections.IDictionary]) {
        $properties = @{}
        foreach ($key in $Value.Keys) {
            $properties[[string]$key] = ConvertFrom-BRAVOJsonCompatibleObject -Value $Value[$key]
        }
        return New-Object PSObject -Property $properties
    }
    if ($Value -is [System.Collections.IEnumerable]) {
        return @($Value | ForEach-Object {
            ConvertFrom-BRAVOJsonCompatibleObject -Value $_
        })
    }
    return $Value
}

function ConvertFrom-BRAVOJson {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true, ValueFromPipeline = $true)][string]$InputObject)

    process {
        if (Test-BRAVOCommandAvailable -Name "ConvertFrom-Json") {
            return ($InputObject | ConvertFrom-Json -ErrorAction Stop)
        }

        Add-Type -AssemblyName System.Web.Extensions -ErrorAction Stop
        $serializer = New-Object System.Web.Script.Serialization.JavaScriptSerializer
        $serializer.MaxJsonLength = [int]::MaxValue
        $value = $serializer.DeserializeObject($InputObject)
        return ConvertFrom-BRAVOJsonCompatibleObject -Value $value
    }
}

function Invoke-BRAVOInputPreambleFreeStart {
    # Приватне ядро Start-BRAVOProcessWithBomFreeInput (не експортується).
    # Доступ до кодування консолі та сам запуск передаються scriptblock-ами,
    # щоб кожну гілку рішення (запуск як є / тимчасова заміна кодування /
    # fail-closed) і відновлення кодування у finally можна було
    # детерміновано перевірити самотестом на будь-якому хості.
    #
    # [Console]::InputEncoding — процес-wide стан. Уся транзакція
    # read -> set -> start -> restore серіалізована через Monitor на
    # [System.Console] (той самий Type-об'єкт в усіх PowerShell-раншпейсах
    # одного процесу): без цього два конкурентні виклики з різних
    # раншпейсів могли б переплестись так, що другий отримав би BOM у
    # stdin попри використання цього хелпера (виявлено review PR #249).
    # BRAVO сьогодні не запускає ці процеси конкурентно (жодних
    # Runspace/Start-Job/-Parallel навколо Start-BRAVOProcessOutputCapture
    # у production-коді), тож лок не змінює наявну поведінку — це захист
    # від майбутньої регресії, а не фікс живого дефекту.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][scriptblock]$StartAction,
        [Parameter(Mandatory = $true)][scriptblock]$GetInputEncoding,
        [Parameter(Mandatory = $true)][scriptblock]$SetInputEncoding
    )

    $lockToken = [System.Console]
    $lockTaken = $false
    try {
        [System.Threading.Monitor]::Enter($lockToken, [ref]$lockTaken)

        $originalEncoding = & $GetInputEncoding
        if ($null -eq $originalEncoding) {
            throw "Запуск процесу з redirected stdin заблоковано: не вдалося визначити кодування вводу консолі."
        }
        if (@($originalEncoding.GetPreamble()).Count -eq 0) {
            # Кодування без преамбули (cp866/cp1251/UTF-8 без BOM): StreamWriter
            # stdin нічого не допише до першого запису — запуск без змін.
            $null = & $StartAction
            return
        }

        $encodingReplaced = $false
        try {
            $replaceError = $null
            try {
                & $SetInputEncoding (New-Object System.Text.UTF8Encoding($false))
                $encodingReplaced = $true
            } catch {
                $replaceError = $_.Exception.Message
            }
            if (-not $encodingReplaced) {
                # Замінити не вдалося (наприклад, процес без консолі). Безпечно
                # лише якщо фактичне кодування вводу вже без преамбули; інакше
                # дочірній процес отримав би BOM перед секретом — fail-closed.
                $currentEncoding = & $GetInputEncoding
                if ($null -eq $currentEncoding -or @($currentEncoding.GetPreamble()).Count -gt 0) {
                    throw ("Запуск процесу з redirected stdin заблоковано (fail-closed): кодування вводу консолі " +
                        "'$($originalEncoding.WebName)' має преамбулу (BOM), а тимчасово замінити його не вдалося: " +
                        "$replaceError. Дочірній процес отримав би BOM перед даними stdin (зокрема паролем).")
                }
            }
            $null = & $StartAction
        } finally {
            if ($encodingReplaced) {
                & $SetInputEncoding $originalEncoding
            }
        }
    } finally {
        if ($lockTaken) {
            [System.Threading.Monitor]::Exit($lockToken)
        }
    }
}

function Start-BRAVOProcessWithBomFreeInput {
    # Канонічний запуск процесу, stdin якого перенаправлено: дочірній
    # процес отримує в stdin РІВНО ті байти, які потім запише викликач,
    # без BOM. Причина (.NET Framework 4.x, виведено з поведінки Process і
    # StreamWriter та підтверджено Windows CI — 38 байт замість 35):
    # Process.Start створює StandardInput як
    # StreamWriter(pipe, Console.InputEncoding) і вмикає AutoFlush; сеттер
    # AutoFlush викликає Flush, який ОДРАЗУ пише преамбулу кодування в
    # pipe — ще до будь-якого запису викликача. Під UTF-8-консоллю
    # (chcp 65001) Console.InputEncoding має преамбулу, тож BOM уже в pipe,
    # і запис через BaseStream (Write-BRAVOProcessInputText) його не
    # прибирає. ProcessStartInfo.StandardInputEncoding у .NET Framework 4.x
    # немає (з'явився лише в .NET Core), тому на час Start() кодування
    # вводу консолі тимчасово замінюється на UTF-8 без BOM (та сама кодова
    # сторінка 65001) і відновлюється у finally. Якщо замінити не вдалося,
    # а преамбула лишається, запуск відмовляє (fail-closed).
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [System.Diagnostics.Process]$Process
    )

    if (-not $Process.StartInfo.RedirectStandardInput) {
        # StandardInput не створюється — кодування stdin не має значення.
        [void]$Process.Start()
        return
    }

    Invoke-BRAVOInputPreambleFreeStart `
        -StartAction { [void]$Process.Start() } `
        -GetInputEncoding { [Console]::InputEncoding } `
        -SetInputEncoding { param($Encoding) [Console]::InputEncoding = $Encoding }
}

function Start-BRAVOProcessOutputCapture {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [System.Diagnostics.Process]$Process
    )

    # Архіватор і health-check можуть підключити SFTP runtime, який надає
    # атомарний lock для WinSCP.com. Інші процеси та утиліти працюють без нього.
    $winSCPProcessLock = $null
    if ([System.IO.Path]::GetFileName([string]$Process.StartInfo.FileName) -ieq "WinSCP.com" -and
        $null -ne (Get-Command -Name "Enter-BRAVOWinSCPProcessLock" -CommandType Function -ErrorAction SilentlyContinue)) {
        $lockResult = Enter-BRAVOWinSCPProcessLock
        if (-not $lockResult.Success) {
            throw "Запуск WinSCP заблоковано атомарним lock ($($lockResult.Path)): $($lockResult.Error)"
        }
        $winSCPProcessLock = $lockResult.Stream
    }

    $readToEndAsyncMethod = [System.IO.StreamReader].GetMethod(
        "ReadToEndAsync",
        [Type[]]@()
    )
    $useModernApi = (
        $null -ne $readToEndAsyncMethod -and
        $env:BRAVO_FORCE_LEGACY_API -ne "1"
    )

    if ($useModernApi) {
        try {
            Start-BRAVOProcessWithBomFreeInput -Process $Process
        } catch {
            if ($winSCPProcessLock) { $winSCPProcessLock.Dispose() }
            throw
        }
        return New-Object PSObject -Property @{
            Mode = "Task"
            Process = $Process
            OutputTask = $Process.StandardOutput.ReadToEndAsync()
            ErrorTask = $Process.StandardError.ReadToEndAsync()
            WinSCPProcessLock = $winSCPProcessLock
        }
    }

    # .NET Framework 4.0 не має ReadToEndAsync. Події Process одночасно
    # дренують stdout і stderr та не дають зовнішньому процесу зависнути.
    $outputLines = [System.Collections.ArrayList]::Synchronized(
        (New-Object System.Collections.ArrayList)
    )
    $errorLines = [System.Collections.ArrayList]::Synchronized(
        (New-Object System.Collections.ArrayList)
    )
    $captureId = [guid]::NewGuid().ToString("N")
    $outputSource = "BRAVO_PROCESS_OUTPUT_$captureId"
    $errorSource = "BRAVO_PROCESS_ERROR_$captureId"
    $outputJob = Register-ObjectEvent `
        -InputObject $Process `
        -EventName OutputDataReceived `
        -SourceIdentifier $outputSource `
        -MessageData $outputLines `
        -Action {
            if ($null -ne $EventArgs.Data) {
                [void]$Event.MessageData.Add([string]$EventArgs.Data)
            }
        }
    $errorJob = Register-ObjectEvent `
        -InputObject $Process `
        -EventName ErrorDataReceived `
        -SourceIdentifier $errorSource `
        -MessageData $errorLines `
        -Action {
            if ($null -ne $EventArgs.Data) {
                [void]$Event.MessageData.Add([string]$EventArgs.Data)
            }
        }

    try {
        Start-BRAVOProcessWithBomFreeInput -Process $Process
        $Process.BeginOutputReadLine()
        $Process.BeginErrorReadLine()
    } catch {
        foreach ($source in @($outputSource, $errorSource)) {
            Unregister-Event -SourceIdentifier $source -ErrorAction SilentlyContinue
        }
        foreach ($job in @($outputJob, $errorJob)) {
            Remove-Job -Job $job -Force -ErrorAction SilentlyContinue
        }
        if ($winSCPProcessLock) { $winSCPProcessLock.Dispose() }
        throw
    }

    return New-Object PSObject -Property @{
        Mode = "Event"
        Process = $Process
        OutputLines = $outputLines
        ErrorLines = $errorLines
        OutputSource = $outputSource
        ErrorSource = $errorSource
        OutputJob = $outputJob
        ErrorJob = $errorJob
        WinSCPProcessLock = $winSCPProcessLock
    }
}

function Complete-BRAVOProcessOutputCapture {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        $Capture,
        [int]$WaitTimeoutMilliseconds = 5000
    )

    if ($Capture.Mode -eq "Task") {
        try {
            if (-not $Capture.Process.HasExited -and
                -not $Capture.Process.WaitForExit([math]::Max(1, $WaitTimeoutMilliseconds))) {
                throw "процес не завершився під час збору виводу"
            }
            if (-not $Capture.OutputTask.Wait([math]::Max(1, $WaitTimeoutMilliseconds)) -or
                -not $Capture.ErrorTask.Wait([math]::Max(1, $WaitTimeoutMilliseconds))) {
                throw "потоки виводу процесу не завершилися вчасно"
            }
            return New-Object PSObject -Property @{
                StandardOutput = [string]$Capture.OutputTask.Result
                StandardError = [string]$Capture.ErrorTask.Result
            }
        } finally {
            if ($Capture.WinSCPProcessLock) { $Capture.WinSCPProcessLock.Dispose() }
        }
    }

    try {
        if (-not $Capture.Process.HasExited -and
            -not $Capture.Process.WaitForExit([math]::Max(1, $WaitTimeoutMilliseconds))) {
            throw "процес не завершився під час збору виводу"
        }
        # Скасування асинхронного читання на вже завершеному процесі кидає
        # InvalidOperationException, якщо читання не було розпочате або вже
        # скасоване. Обидва стани нешкідливі: рядки вже зібрані в
        # $Capture.OutputLines/$Capture.ErrorLines нижче.
        #
        # ЧОМУ БЕЗ ЛОГУВАННЯ (свідомо, не недогляд): BRAVO.Compatibility —
        # найнижчий шар, він завантажується ДО BRAVO.Logging і навмисно не
        # має від нього залежності. Виклик Write-BRAVOLog тут або впав би,
        # або створив циклічну залежність модулів.
        try {
            $Capture.Process.CancelOutputRead()
        } catch {
            # Див. пояснення вище: стан нешкідливий, а логувати з цього
            # шару нічим — модуль навмисно без залежності від BRAVO.Logging.
        }
        try {
            $Capture.Process.CancelErrorRead()
        } catch {
            # Те саме, що для CancelOutputRead.
        }
        return New-Object PSObject -Property @{
            StandardOutput = [string](@($Capture.OutputLines) -join [Environment]::NewLine)
            StandardError = [string](@($Capture.ErrorLines) -join [Environment]::NewLine)
        }
    } finally {
        foreach ($source in @($Capture.OutputSource, $Capture.ErrorSource)) {
            Get-Event -SourceIdentifier $source -ErrorAction SilentlyContinue |
                Remove-Event -ErrorAction SilentlyContinue
            Unregister-Event -SourceIdentifier $source -ErrorAction SilentlyContinue
        }
        foreach ($job in @($Capture.OutputJob, $Capture.ErrorJob)) {
            Remove-Job -Job $job -Force -ErrorAction SilentlyContinue
        }
        if ($Capture.WinSCPProcessLock) { $Capture.WinSCPProcessLock.Dispose() }
    }
}

function Get-BRAVOSevenZipExitCodeDescription {
    [CmdletBinding()]
    param(
        [AllowNull()]
        [Nullable[int]]$ExitCode,
        [switch]$TimedOut
    )

    if ($TimedOut) {
        return "перевищено час очікування"
    }
    if ($null -eq $ExitCode) {
        return "7-Zip не повернув код завершення"
    }

    switch ([int]$ExitCode) {
        0 { return "помилок немає" }
        1 { return "попередження: частину даних не вдалося обробити" }
        2 { return "критична помилка" }
        7 { return "помилка параметрів командного рядка" }
        8 { return "недостатньо пам'яті" }
        255 { return "операцію перервано користувачем або системою" }
        default { return "невідомий код 7-Zip" }
    }
}

# Централізований operator-friendly декодер native exit code зовнішніх
# інструментів (docs/MANUAL_RUN_CONSOLE_UX.md, розділ "Native exit codes").
# Один API замість switch($LASTEXITCODE) у кожному runtime окремо — Archive/
# Health/Maintenance викликають САМЕ цю функцію, а не власні таблиці.
#
# 7-Zip: CanonicalName/Severity додано поверх уже наявного
# Get-BRAVOSevenZipExitCodeDescription (текст не дублюється — читається
# звідти ж, щоб один код не мав двох різних формулювань).
$script:BRAVOSevenZipCanonicalNames = @{
    0 = "NO_ERROR"; 1 = "WARNING"; 2 = "FATAL_ERROR"
    7 = "COMMAND_LINE_ERROR"; 8 = "NOT_ENOUGH_MEMORY"; 255 = "USER_BREAK"
}
$script:BRAVOSevenZipSeverities = @{
    0 = "success"; 1 = "warning"; 2 = "error"
    7 = "error"; 8 = "error"; 255 = "error"
}

# WinSCP.com (scripting mode) документує лише 0 (успіх) і 1 (помилка хоча б
# однієї операції або сесія не завершилась коректно) — на відміну від 7-Zip
# і robocopy тут немає розгалуженої таблиці кодів, лише ці два.
$script:BRAVOWinSCPCanonicalNames = @{ 0 = "SUCCESS"; 1 = "ERROR" }
$script:BRAVOWinSCPDescriptions = @{
    0 = "помилок немає"
    1 = "помилка виконання: з'єднання, автентифікація або передача файлів"
}

function Get-BRAVOToolExitCodeDescription {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateSet('7-Zip', 'WinSCP', 'robocopy')]
        [string]$Tool,

        [AllowNull()]
        [Nullable[int]]$ExitCode,

        [switch]$TimedOut
    )

    if ($TimedOut) {
        return [pscustomobject]@{
            Tool = $Tool
            ExitCode = $ExitCode
            CanonicalName = "TIMEOUT"
            Severity = "error"
            OperatorDescription = "перевищено час очікування"
        }
    }
    if ($null -eq $ExitCode) {
        return [pscustomobject]@{
            Tool = $Tool
            ExitCode = $null
            CanonicalName = "NO_EXIT_CODE"
            Severity = "error"
            OperatorDescription = "$Tool не повернув код завершення"
        }
    }

    $code = [int]$ExitCode
    switch ($Tool) {
        '7-Zip' {
            $canonicalName = if ($script:BRAVOSevenZipCanonicalNames.ContainsKey($code)) {
                $script:BRAVOSevenZipCanonicalNames[$code]
            } else {
                "UNKNOWN($code)"
            }
            $severity = if ($script:BRAVOSevenZipSeverities.ContainsKey($code)) {
                $script:BRAVOSevenZipSeverities[$code]
            } else {
                "error"
            }
            return [pscustomobject]@{
                Tool = $Tool
                ExitCode = $code
                CanonicalName = $canonicalName
                Severity = $severity
                OperatorDescription = (Get-BRAVOSevenZipExitCodeDescription -ExitCode $code)
            }
        }
        'WinSCP' {
            $canonicalName = if ($script:BRAVOWinSCPCanonicalNames.ContainsKey($code)) {
                $script:BRAVOWinSCPCanonicalNames[$code]
            } else {
                "UNKNOWN($code)"
            }
            $description = if ($script:BRAVOWinSCPDescriptions.ContainsKey($code)) {
                $script:BRAVOWinSCPDescriptions[$code]
            } else {
                "невідомий код WinSCP"
            }
            return [pscustomobject]@{
                Tool = $Tool
                ExitCode = $code
                CanonicalName = $canonicalName
                Severity = if ($code -eq 0) { "success" } else { "error" }
                OperatorDescription = $description
            }
        }
        'robocopy' {
            # Бітова маска (документація Microsoft): 0-7 = різні відтінки
            # успіху (0 — нічого копіювати не було потрібно), 8+ — помилка.
            # $robocopyMaxSuccessExitCode (BRAVO.config) уже кодує саме цю
            # межу "7" — тут лише пояснювальний текст поверх тих самих бітів.
            if ($code -ge 16) {
                return [pscustomobject]@{
                    Tool = $Tool; ExitCode = $code; CanonicalName = "FATAL_ERROR"
                    Severity = "error"
                    OperatorDescription = "серйозна помилка — жодного файлу не скопійовано"
                }
            }
            $bitDescriptions = New-Object System.Collections.Generic.List[string]
            if (($code -band 1) -ne 0) { $bitDescriptions.Add("скопійовано файли") }
            if (($code -band 2) -ne 0) { $bitDescriptions.Add("знайдено зайві файли/каталоги в призначенні") }
            if (($code -band 4) -ne 0) { $bitDescriptions.Add("знайдено розбіжності файлів/каталогів") }
            if (($code -band 8) -ne 0) { $bitDescriptions.Add("частину файлів не вдалося скопіювати (вичерпано спроби)") }
            if ($code -eq 0) {
                return [pscustomobject]@{
                    Tool = $Tool; ExitCode = 0; CanonicalName = "NO_CHANGES"
                    Severity = "success"
                    OperatorDescription = "помилок немає, копіювати не було потрібно"
                }
            }
            $severity = if (($code -band 8) -ne 0) { "error" } else { "success" }
            $canonicalName = if ($severity -eq "error") { "COPY_ERRORS" } else { "OK" }
            return [pscustomobject]@{
                Tool = $Tool; ExitCode = $code; CanonicalName = $canonicalName
                Severity = $severity
                OperatorDescription = ($bitDescriptions -join "; ")
            }
        }
    }
}

function ConvertTo-BRAVOWindowsCommandLineArgument {
    [CmdletBinding()]
    param([AllowEmptyString()][string]$Argument)

    if ($null -eq $Argument -or $Argument.Length -eq 0) {
        return '""'
    }
    if ($Argument -notmatch '[\s"]') {
        return $Argument
    }

    $builder = New-Object System.Text.StringBuilder
    [void]$builder.Append('"')
    $backslashCount = 0
    foreach ($character in $Argument.ToCharArray()) {
        if ($character -eq '\') {
            $backslashCount++
            continue
        }
        if ($character -eq '"') {
            [void]$builder.Append(('\' * ($backslashCount * 2 + 1)))
            [void]$builder.Append('"')
            $backslashCount = 0
            continue
        }
        if ($backslashCount -gt 0) {
            [void]$builder.Append(('\' * $backslashCount))
            $backslashCount = 0
        }
        [void]$builder.Append($character)
    }
    if ($backslashCount -gt 0) {
        [void]$builder.Append(('\' * ($backslashCount * 2)))
    }
    [void]$builder.Append('"')
    return $builder.ToString()
}

function ConvertTo-BRAVOWinSCPFileMask {
    # Лише для REMOTE-шляхів. WinSCP трактує останній сегмент шляху
    # RemoveFiles/GetFiles і джерела MoveFile (скриптові rm/get/mv) як файлову
    # маску: `*`, `?` і `[...]` — шаблони. Windows дозволяє `[`/`]` в іменах,
    # тож без екранування `Trace[1].mdz` збігся б з `Trace1.mdz` (#366).
    # ЛОКАЛЬНИЙ шлях PutFiles (скриптовий put) не екранувати: там шаблони лише
    # `*` і `?` (у Windows-іменах неможливі), а `[[]` WinSCP шукає буквально й
    # завершує передачу помилкою (перевірено на WinSCP 6.5.6).
    # Правило те саме, що RemotePath.EscapeFileMask: лише останній сегмент
    # (після останнього `/` або `\`), `[` -> `[[]`, `*` -> `[*]`, `?` -> `[?]`.
    # Каталог не змінюється: маска в ньому не діє. FileExists/GetFileInfo
    # приймають буквальний шлях і екранування не потребують.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$Path
    )
    $separatorIndex = $Path.LastIndexOfAny([char[]]@('/', '\'))
    $directoryPart = $Path.Substring(0, $separatorIndex + 1)
    $leaf = $Path.Substring($separatorIndex + 1)
    return ($directoryPart + $leaf.Replace('[', '[[]').Replace('*', '[*]').Replace('?', '[?]'))
}

function Write-BRAVOProcessInputText {
    # Детермінований запис у stdin дочірнього процесу: UTF-8 БЕЗ BOM через
    # BaseStream, незалежно від кодування StreamWriter-а StandardInput
    # (Console.InputEncoding у .NET Framework). Під UTF-8-консоллю
    # (chcp 65001) BOM перед паролем означав для 7-Zip "BOM+пароль":
    # створення архіву «успішне», але зашифроване спотвореним паролем, а
    # додавання в існуючий архів падає з "Wrong password" (виявлено
    # характеризацією Trace-MDZ під UTF-8-хостом). Цей хелпер гарантує
    # лише власні байти: преамбулу, яку .NET Framework пише в pipe ще в
    # Process.Start (AutoFlush), прибирає лише запуск через канонічний
    # Start-BRAVOProcessWithBomFreeInput (його викликає
    # Start-BRAVOProcessOutputCapture). Кожен рядок завершується CRLF;
    # потік закривається (EOF) — як і попередній WriteLine+Close.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][System.Diagnostics.Process]$Process,
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$Text
    )

    $payloadBytes = (New-Object System.Text.UTF8Encoding($false)).GetBytes($Text + "`r`n")
    $Process.StandardInput.BaseStream.Write($payloadBytes, 0, $payloadBytes.Length)
    $Process.StandardInput.BaseStream.Flush()
    $Process.StandardInput.Close()
}

function Test-BRAVOSevenZipPasswordFailure {
    # 5.2.0 B2: єдиний доступний сигнал "невірний пароль" — 7-Zip повертає
    # ТОЙ САМИЙ exit code 2 і для невірного пароля, і для пошкодженого
    # архіву, і для відсутнього файлу; дедиційного класифікатора немає.
    # Патерни емпірично перевірені на bundled Tools\7za.exe (26.02, ц.
    # версія комплекту):
    #   невірний пароль    -> stderr "Data Error in encrypted file.
    #                          Wrong password? : <файл>" (per-file, header
    #                          не шифрований — команда test/extract єдина,
    #                          де пароль реально перевіряється);
    #   пошкоджений архів   -> "Cannot open the file as [7z] archive" /
    #                          "Unexpected end of archive" (без "password");
    #   відсутній файл      -> "The system cannot find the file specified."
    #                          (без "password").
    # Fail-safe за конструкцією: невідомий текст -> $false (без fallback).
    # Патерни-виключення перевіряються ПЕРШИМИ — якщо є хоч натяк на
    # пошкодження/відсутність, fallback не пропонується, навіть якщо десь
    # у виводі трапиться слово "password".
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [AllowNull()][AllowEmptyString()][string]$StandardError,
        [AllowNull()][AllowEmptyString()][string]$StandardOutput
    )

    $combined = "$StandardError`n$StandardOutput"
    if ([string]::IsNullOrWhiteSpace($combined)) { return $false }

    $nonPasswordPatterns = @(
        'Cannot open the file as \[?7z\]? archive'
        'Unexpected end of archive'
        'Headers [Ee]rror'
        'cannot find the file specified'
        'Access is denied'
        'Is not archive'
    )
    foreach ($pattern in $nonPasswordPatterns) {
        if ($combined -match $pattern) { return $false }
    }

    $passwordPatterns = @(
        'Wrong password'
        'Can ?not open (as )?encrypted archive'
    )
    foreach ($pattern in $passwordPatterns) {
        if ($combined -match $pattern) { return $true }
    }
    return $false
}

function Test-BRAVOSevenZipArchiveSpecificFailure {
    # #394: ЄДИНИЙ класифікатор невдалого результату "7z t": $true лише коли
    # 7-Zip справді відпрацював і сам забракував архів (archive-specific).
    # Раніше той самий шаблон жив двома копіями — у Test-SevenZipArchiveIntegrity
    # (BRAVO.ArchiveHelpers) і в Invoke-BRAVOSevenZipIntegrityTest нижче
    # (друга, legacy BOM-спроба); обидва тепер викликають цю функцію.
    # Fail-closed: усе, що не є доведеним збоєм вмісту архіву, — збій
    # виконання інструмента ($false): таймаут, виняток запуску (Error), код
    # $null або поза 1/2 (7 — командний рядок, 8 — пам'ять, 255 — зупинено),
    # позначка незавершеної fallback-спроби, відсутність власних
    # (нелокалізованих) повідомлень 7-Zip про вміст, а також будь-яка ознака
    # відмови доступу, зайнятого чи заблокованого файлу. Головна ознака у
    # production — власний маркер 7-Zip "System ERROR" (не локалізується) та
    # англійський системний текст. Український і російський тексти — лише
    # додатковий захист: "7z t" запускається без -scc, 7-Zip пише
    # перенаправлений вивід у OEM-кодовій сторінці, а .NET декодує його в
    # кодуванні консолі, тож кирилиця зазвичай приходить нечитабельною і
    # покладатися на неї не можна. Тому, якщо відомий шлях архіву, після
    # текстових ознак виконується ще й незалежна від мови перевірка: архів
    # відкривається на читання з тим самим режимом спільного доступу, що й
    # 7-Zip (FileShare.Read), і читається перший байт. Відмова доступу,
    # зайнятий чи заблокований файл тут дають виняток — це збій виконання,
    # а не доказ проти архіву, якою б мовою Windows не писала текст.
    # "System ERROR" враховується лише як окремий рядок-маркер 7-Zip, а не
    # як частина імені елемента архіву.
    # Поля читаються через PSObject.Properties: не всі джерела результату
    # (стаби, нормалізований порожній результат) мають усі поля (StrictMode).
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [AllowNull()][object]$Result,
        [AllowEmptyString()][AllowNull()][string]$ArchivePath
    )

    if ($null -eq $Result) { return $false }
    $resultProperties = $Result.PSObject.Properties
    if ($null -ne $resultProperties['Success'] -and [bool]$Result.Success) { return $false }
    if ($null -ne $resultProperties['TimedOut'] -and [bool]$Result.TimedOut) { return $false }
    if ($null -ne $resultProperties['Error'] -and
        -not [string]::IsNullOrWhiteSpace([string]$Result.Error)) { return $false }
    if ($null -eq $resultProperties['ExitCode'] -or $null -eq $Result.ExitCode) { return $false }
    if (-not (@(1, 2) -contains [int]$Result.ExitCode)) { return $false }
    # Legacy BOM-fallback: друга спроба (правильний legacy-пароль) не
    # завершила перевірку — перша спроба з кодом 2 не є доказом проти архіву.
    if ($null -ne $resultProperties['FallbackAttemptOperationalFailure'] -and
        [bool]$Result.FallbackAttemptOperationalFailure) { return $false }

    $standardError = if ($null -ne $resultProperties['StandardError']) { [string]$Result.StandardError } else { '' }
    $standardOutput = if ($null -ne $resultProperties['StandardOutput']) { [string]$Result.StandardOutput } else { '' }
    $outputText = "$standardError`n$standardOutput"
    # Локальні змінні, не script scope: функцію виконують і поза модулем
    # (AST-витяг у self-test).
    $archiveContentFailurePattern = '(?i)Data Error|CRC Failed|Headers Error|Unexpected end of (archive|data)|Can ?not open (the )?file as|is not archive|Wrong password|Unsupported (Method|feature)|Unconfirmed start of archive|There are data after the end of archive'
    $operationalFailurePattern = '(?i)Access is denied|being used by another process|has locked a portion of the file|(?m:^[ \t]*System ERROR)|Відмовлено [ву] доступі|Доступ заборонено|Отказано в доступе|Доступ запрещен|використовується іншим процесом|занят другим процессом'
    if ($outputText -notmatch $archiveContentFailurePattern) { return $false }
    if ($outputText -match $operationalFailurePattern) { return $false }
    if (-not [string]::IsNullOrEmpty($ArchivePath)) {
        $archiveProbe = $null
        try {
            $archiveProbe = [IO.File]::Open($ArchivePath, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::Read)
            $archiveProbeBuffer = New-Object byte[] 1
            [void]$archiveProbe.Read($archiveProbeBuffer, 0, 1)
        } catch {
            return $false
        } finally {
            if ($null -ne $archiveProbe) { $archiveProbe.Dispose() }
        }
    }
    return $true
}

function Invoke-BRAVOSevenZipIntegrityTestCore {
    # Лок-вільне (без ретраю) ядро ОДНІЄЇ спроби "7z t" з паролем через
    # stdin. Публічний Invoke-BRAVOSevenZipIntegrityTest нижче обгортає
    # це ядро логікою BOM-legacy fallback (5.2.0 B2) — сам процес
    # запуску 7-Zip тут НЕ змінився відносно 5.1.0.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute(
        'PSAvoidUsingPlainTextForPassword', 'Password',
        Justification = 'Пароль передається 7-Zip через redirected stdin (не в аргументи процесу); SecureString довелося б розгортати тут же.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$SevenZipPath,
        [Parameter(Mandatory = $true)][string]$ArchivePath,
        [Parameter(Mandatory = $true)][string]$Password,
        [int]$TimeoutSeconds = 43200
    )

    $process = $null
    $capture = $null
    $timedOut = $false
    $exitCode = $null
    $standardOutput = ""
    $standardError = ""

    try {
        if (-not (Test-Path -LiteralPath $SevenZipPath -PathType Leaf)) {
            throw "7-Zip не знайдено: $SevenZipPath"
        }
        if (-not (Test-Path -LiteralPath $ArchivePath -PathType Leaf)) {
            throw "архів не знайдено: $ArchivePath"
        }
        if ([string]::IsNullOrWhiteSpace($Password)) {
            throw "пароль архіву не задано"
        }
        if ($Password.IndexOfAny([char[]]"`r`n") -ge 0) {
            throw "пароль архіву не може містити символи нового рядка"
        }

        $processInfo = New-Object System.Diagnostics.ProcessStartInfo
        $processInfo.FileName = $SevenZipPath
        # Без параметра -p 7-Zip запитує пароль зашифрованого архіву зі
        # стандартного вводу. Так секрет не потрапляє до командного рядка.
        $processInfo.Arguments = "t -y -bb1 `"$ArchivePath`""
        $processInfo.RedirectStandardInput = $true
        $processInfo.RedirectStandardOutput = $true
        $processInfo.RedirectStandardError = $true
        $processInfo.UseShellExecute = $false
        $processInfo.CreateNoWindow = $true

        $process = New-Object System.Diagnostics.Process
        $process.StartInfo = $processInfo
        $capture = Start-BRAVOProcessOutputCapture -Process $process
        Write-BRAVOProcessInputText -Process $process -Text $Password

        if ($TimeoutSeconds -gt 0) {
            $timeoutMilliseconds = [int][math]::Min(
                [double][int]::MaxValue,
                [double]$TimeoutSeconds * 1000
            )
            $completed = $process.WaitForExit($timeoutMilliseconds)
        } else {
            $process.WaitForExit()
            $completed = $true
        }

        if (-not $completed) {
            $timedOut = $true
            try {
                $process.Kill()
                [void]$process.WaitForExit(5000)
            } catch {
                # Процес міг завершитися між перевіркою таймауту та Kill().
            }
        }

        if ($null -ne $capture) {
            $capturedOutput = Complete-BRAVOProcessOutputCapture -Capture $capture
            $capture = $null
            $standardOutput = [string]$capturedOutput.StandardOutput
            $standardError = [string]$capturedOutput.StandardError
        }
        if ($process.HasExited) {
            $exitCode = [int]$process.ExitCode
        }

        $description = Get-BRAVOSevenZipExitCodeDescription `
            -ExitCode $exitCode `
            -TimedOut:$timedOut
        return New-Object PSObject -Property @{
            Success = (-not $timedOut -and $exitCode -eq 0)
            ExitCode = $exitCode
            Description = $description
            TimedOut = $timedOut
            StandardOutput = $standardOutput
            StandardError = $standardError
            Error = $null
        }
    } catch {
        return New-Object PSObject -Property @{
            Success = $false
            ExitCode = $exitCode
            Description = $_.Exception.Message
            TimedOut = $timedOut
            StandardOutput = $standardOutput
            StandardError = $standardError
            Error = $_.Exception.Message
        }
    } finally {
        if ($null -ne $capture) {
            try {
                [void](Complete-BRAVOProcessOutputCapture -Capture $capture)
            } catch {
                # Збір виводу не повинен приховувати основний результат тесту.
            }
        }
        if ($null -ne $process) {
            $process.Dispose()
        }
    }
}

function Invoke-BRAVOSevenZipIntegrityTest {
    # 5.2.0 B2: legacy-сумісність. До 5.2.0 пароль писався в stdin через
    # Process.StandardInput.WriteLine, який під UTF-8-консоллю (chcp 65001)
    # мовчки додавав BOM ПЕРЕД паролем (Write-BRAVOProcessInputText вище).
    # Архіви, створені тоді, ефективно зашифровані паролем
    # "U+FEFF<Password>" — новий BOM-free запис (та сама
    # Write-BRAVOProcessInputText) їх більше не відкриє нормальним
    # паролем. Одна додаткова спроба з BOM-префіксом ЛИШЕ коли перша
    # невдача класифікована як password-failure (Test-BRAVOSevenZipPasswordFailure)
    # — жодна інша причина відмови (пошкоджений архів, відсутній файл,
    # access denied) не отримує другої спроби.
    # T006: такі архіви бувають не лише «до 5.2.0» — BOM-префікс під
    # UTF-8-консоллю давали й 5.2.x. Fallback-успіх не мовчазний: споживачі
    # реєструють його через Register-BRAVOLegacyBomPasswordFallback
    # (BRAVO.ArchiveHelpers) — WARNING, код 10 і одне сповіщення на прогін.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute(
        'PSAvoidUsingPlainTextForPassword', 'Password',
        Justification = 'Пароль передається 7-Zip через redirected stdin (не в аргументи процесу); SecureString довелося б розгортати тут же.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$SevenZipPath,
        [Parameter(Mandatory = $true)][string]$ArchivePath,
        [Parameter(Mandatory = $true)][string]$Password,
        [int]$TimeoutSeconds = 43200
    )

    # LegacyBomPasswordFallbackUsed/Warning: додаються на КОЖЕН шлях
    # повернення (не лише fallback-успіх) — StrictMode-безпечна схема
    # (той самий сентинел-патерн, що AutoArchivedMutations у
    # BRAVO.BazaSync: поле в базовій схемі для ВСІХ результатів, а не
    # умовно з'являється лише в одній гілці).
    $firstAttempt = Invoke-BRAVOSevenZipIntegrityTestCore `
        -SevenZipPath $SevenZipPath -ArchivePath $ArchivePath `
        -Password $Password -TimeoutSeconds $TimeoutSeconds
    $firstAttempt | Add-Member -MemberType NoteProperty -Name LegacyBomPasswordFallbackUsed -Value $false -Force
    $firstAttempt | Add-Member -MemberType NoteProperty -Name Warning -Value $null -Force
    if ($firstAttempt.Success) {
        return $firstAttempt
    }
    if (-not (Test-BRAVOSevenZipPasswordFailure -StandardError $firstAttempt.StandardError -StandardOutput $firstAttempt.StandardOutput)) {
        # Не password-failure (пошкодження/відсутність/доступ) — fail-closed,
        # без другої спроби, оригінальна причина не приховується.
        return $firstAttempt
    }
    $legacyPassword = ([char]0xFEFF) + $Password
    $secondAttempt = Invoke-BRAVOSevenZipIntegrityTestCore `
        -SevenZipPath $SevenZipPath -ArchivePath $ArchivePath `
        -Password $legacyPassword -TimeoutSeconds $TimeoutSeconds
    if ($secondAttempt.Success) {
        $secondAttempt | Add-Member -MemberType NoteProperty -Name LegacyBomPasswordFallbackUsed -Value $true -Force
        $secondAttempt | Add-Member -MemberType NoteProperty -Name Warning -Value (
            "Архів відкрито лише через legacy BOM-у-паролі fallback (5.2.0 B2) — " +
            "його зашифровано паролем із BOM-префіксом (U+FEFF), як передавали пароль " +
            "у 7-Zip версії BRAVO під UTF-8-консоллю (chcp 65001), зокрема й 5.2.x. " +
            "Рекомендовано після успішної перевірки/відновлення створити новий backup поточною версією."
        ) -Force
        return $secondAttempt
    }
    # Обидві спроби невдалі — повертаємо ПЕРШУ (нормальний пароль) як
    # основну причину відмови, не приховуючи її fallback-спробою.
    # #300: але якщо друга спроба не ЗАВЕРШИЛА перевірку (таймаут, помилка
    # запуску, код поза 1/2), це позначається, щоб споживачі не вважали
    # результат доведеним пошкодженням архіву.
    # #300/#394: код 1/2 другої спроби сам по собі неоднозначний (відмова
    # доступу чи зайнятий файл дають той самий код із локалізованим текстом
    # Windows). Завершеною перевірка вважається лише тоді, коли канонічний
    # класифікатор (той самий, що в Test-SevenZipArchiveIntegrity) визнає
    # збій archive-specific; усе інше — fail-closed збій виконання.
    $secondOperationalFailure = -not (Test-BRAVOSevenZipArchiveSpecificFailure -Result $secondAttempt -ArchivePath $ArchivePath)
    $firstAttempt | Add-Member -MemberType NoteProperty -Name FallbackAttemptOperationalFailure -Value ([bool]$secondOperationalFailure) -Force
    return $firstAttempt
}

function Invoke-BRAVOSevenZipExtractionCore {
    # Лок-вільне (без ретраю) ядро ОДНІЄЇ спроби "7z x" з паролем через
    # stdin. Публічний Invoke-BRAVOSevenZipExtraction нижче обгортає це
    # ядро логікою BOM-legacy fallback (5.2.0 B2, той самий підхід, що
    # Invoke-BRAVOSevenZipIntegrityTest) — сам процес запуску 7-Zip тут
    # НЕ змінився відносно 5.1.0.
    # AUD-004 (аудит P0.4): розпакування архіву в ізольований каталог для
    # restore drill. Дзеркалить Invoke-BRAVOSevenZipIntegrityTestCore один
    # в один (той самий ProcessStartInfo/stdin-пароль патерн), лише команда
    # "x" (extract, повна структура шляхів) замість "t" (test) і
    # -o<ExtractDirectory> замість цільового архіву як єдиного аргументу.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute(
        'PSAvoidUsingPlainTextForPassword', 'Password',
        Justification = 'Пароль передається 7-Zip через redirected stdin (не в аргументи процесу); SecureString довелося б розгортати тут же.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$SevenZipPath,
        [Parameter(Mandatory = $true)][string]$ArchivePath,
        [Parameter(Mandatory = $true)][string]$Password,
        [Parameter(Mandatory = $true)][string]$ExtractDirectory,
        [int]$TimeoutSeconds = 43200
    )

    $process = $null
    $capture = $null
    $timedOut = $false
    $exitCode = $null
    $standardOutput = ""
    $standardError = ""

    try {
        if (-not (Test-Path -LiteralPath $SevenZipPath -PathType Leaf)) {
            throw "7-Zip не знайдено: $SevenZipPath"
        }
        if (-not (Test-Path -LiteralPath $ArchivePath -PathType Leaf)) {
            throw "архів не знайдено: $ArchivePath"
        }
        if ([string]::IsNullOrWhiteSpace($Password)) {
            throw "пароль архіву не задано"
        }
        if ($Password.IndexOfAny([char[]]"`r`n") -ge 0) {
            throw "пароль архіву не може містити символи нового рядка"
        }
        if (-not (Test-Path -LiteralPath $ExtractDirectory -PathType Container)) {
            throw "каталог для розпакування не існує: $ExtractDirectory"
        }

        $processInfo = New-Object System.Diagnostics.ProcessStartInfo
        $processInfo.FileName = $SevenZipPath
        # Без параметра -p 7-Zip запитує пароль зашифрованого архіву зі
        # стандартного вводу — секрет не потрапляє до командного рядка.
        $processInfo.Arguments = "x -y -bb1 -o`"$ExtractDirectory`" `"$ArchivePath`""
        $processInfo.RedirectStandardInput = $true
        $processInfo.RedirectStandardOutput = $true
        $processInfo.RedirectStandardError = $true
        $processInfo.UseShellExecute = $false
        $processInfo.CreateNoWindow = $true

        $process = New-Object System.Diagnostics.Process
        $process.StartInfo = $processInfo
        $capture = Start-BRAVOProcessOutputCapture -Process $process
        Write-BRAVOProcessInputText -Process $process -Text $Password

        if ($TimeoutSeconds -gt 0) {
            $timeoutMilliseconds = [int][math]::Min(
                [double][int]::MaxValue,
                [double]$TimeoutSeconds * 1000
            )
            $completed = $process.WaitForExit($timeoutMilliseconds)
        } else {
            $process.WaitForExit()
            $completed = $true
        }

        if (-not $completed) {
            $timedOut = $true
            try {
                $process.Kill()
                [void]$process.WaitForExit(5000)
            } catch {
                # Процес міг завершитися між перевіркою таймауту та Kill().
            }
        }

        if ($null -ne $capture) {
            $capturedOutput = Complete-BRAVOProcessOutputCapture -Capture $capture
            $capture = $null
            $standardOutput = [string]$capturedOutput.StandardOutput
            $standardError = [string]$capturedOutput.StandardError
        }
        if ($process.HasExited) {
            $exitCode = [int]$process.ExitCode
        }

        $description = Get-BRAVOSevenZipExitCodeDescription `
            -ExitCode $exitCode `
            -TimedOut:$timedOut
        return New-Object PSObject -Property @{
            Success = (-not $timedOut -and $exitCode -eq 0)
            ExitCode = $exitCode
            Description = $description
            TimedOut = $timedOut
            StandardOutput = $standardOutput
            StandardError = $standardError
            Error = $null
        }
    } catch {
        return New-Object PSObject -Property @{
            Success = $false
            ExitCode = $exitCode
            Description = $_.Exception.Message
            TimedOut = $timedOut
            StandardOutput = $standardOutput
            StandardError = $standardError
            Error = $_.Exception.Message
        }
    } finally {
        if ($null -ne $capture) {
            try {
                [void](Complete-BRAVOProcessOutputCapture -Capture $capture)
            } catch {
                # Збір виводу не повинен приховувати основний результат тесту.
            }
        }
        if ($null -ne $process) {
            $process.Dispose()
        }
    }
}

function Invoke-BRAVOSevenZipExtraction {
    # 5.2.0 B2: legacy-сумісність, той самий підхід, що
    # Invoke-BRAVOSevenZipIntegrityTest (див. коментар там) — одна
    # додаткова спроба з BOM-префіксом ЛИШЕ коли перша невдача
    # класифікована як password-failure.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute(
        'PSAvoidUsingPlainTextForPassword', 'Password',
        Justification = 'Пароль передається 7-Zip через redirected stdin (не в аргументи процесу); SecureString довелося б розгортати тут же.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$SevenZipPath,
        [Parameter(Mandatory = $true)][string]$ArchivePath,
        [Parameter(Mandatory = $true)][string]$Password,
        [Parameter(Mandatory = $true)][string]$ExtractDirectory,
        [int]$TimeoutSeconds = 43200
    )

    $firstAttempt = Invoke-BRAVOSevenZipExtractionCore `
        -SevenZipPath $SevenZipPath -ArchivePath $ArchivePath -Password $Password `
        -ExtractDirectory $ExtractDirectory -TimeoutSeconds $TimeoutSeconds
    $firstAttempt | Add-Member -MemberType NoteProperty -Name LegacyBomPasswordFallbackUsed -Value $false -Force
    $firstAttempt | Add-Member -MemberType NoteProperty -Name Warning -Value $null -Force
    if ($firstAttempt.Success) {
        return $firstAttempt
    }
    if (-not (Test-BRAVOSevenZipPasswordFailure -StandardError $firstAttempt.StandardError -StandardOutput $firstAttempt.StandardOutput)) {
        return $firstAttempt
    }
    $legacyPassword = ([char]0xFEFF) + $Password
    # -y (yes to all) на другій спробі перезаписує будь-який частковий/
    # спотворений вивід першої невдалої спроби в тому самому каталозі.
    $secondAttempt = Invoke-BRAVOSevenZipExtractionCore `
        -SevenZipPath $SevenZipPath -ArchivePath $ArchivePath -Password $legacyPassword `
        -ExtractDirectory $ExtractDirectory -TimeoutSeconds $TimeoutSeconds
    if ($secondAttempt.Success) {
        $secondAttempt | Add-Member -MemberType NoteProperty -Name LegacyBomPasswordFallbackUsed -Value $true -Force
        $secondAttempt | Add-Member -MemberType NoteProperty -Name Warning -Value (
            "Архів відкрито лише через legacy BOM-у-паролі fallback (5.2.0 B2) — " +
            "його зашифровано паролем із BOM-префіксом (U+FEFF), як передавали пароль " +
            "у 7-Zip версії BRAVO під UTF-8-консоллю (chcp 65001), зокрема й 5.2.x. " +
            "Рекомендовано після успішного відновлення створити новий backup поточною версією."
        ) -Force
        return $secondAttempt
    }
    return $firstAttempt
}

function Get-BRAVOSevenZipArchiveEntries {
    # Inventory вмісту 7z-архіву для накопичувальної Trace-MDZ моделі
    # (Maintenance): список entries з Path/Size/CRC — саме те, що потрібно
    # для перевірки immutability старих записів і відбору нових кандидатів
    # перед `7za a`. Дзеркалить Invoke-BRAVOSevenZipIntegrityTest (той самий
    # ProcessStartInfo/stdin-пароль патерн), команда "l -slt" замість "t".
    # 5.2.0 B2: BOM-legacy fallback СВІДОМО НЕ додано сюди — емпірично
    # перевірено (bundled Tools\7za.exe), що "l -slt" на архіві з
    # НЕшифрованими заголовками (проєкт ніколи не використовує -mhe,
    # див. OPERATIONS.md) повертає повний список Path/Size/CRC з exit
    # code 0 навіть із ЗАВІДОМО невірним паролем — сам лістинг пароль не
    # перевіряє. Fallback тут був би мертвим кодом: гілка password-failure
    # ніколи не спрацює, бо перша спроба з "невірним" паролем і так Success.
    # NB: приватний Get-BRAVOSevenZipArchiveInventory у BRAVO.DataRestore
    # (лічильники FileCount/TotalUncompressedBytes для free-space preflight)
    # з 5.3.0 — тонкий адаптер над ЦІЄЮ функцією (борг міграції з
    # CHANGELOG 5.2.0-dev.1 закрито): друга копія 7z-listing з legacy
    # BOM-даючим WriteLine(пароль) прибрана.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute(
        'PSAvoidUsingPlainTextForPassword', 'Password',
        Justification = 'Пароль передається 7-Zip через redirected stdin (не в аргументи процесу); SecureString довелося б розгортати тут же.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$SevenZipPath,
        [Parameter(Mandatory = $true)][string]$ArchivePath,
        [Parameter(Mandatory = $true)][string]$Password,
        [int]$TimeoutSeconds = 43200
    )

    $process = $null
    $capture = $null
    $timedOut = $false
    $exitCode = $null
    $standardOutput = ""
    $standardError = ""

    try {
        if (-not (Test-Path -LiteralPath $SevenZipPath -PathType Leaf)) {
            throw "7-Zip не знайдено: $SevenZipPath"
        }
        if (-not (Test-Path -LiteralPath $ArchivePath -PathType Leaf)) {
            throw "архів не знайдено: $ArchivePath"
        }
        if ([string]::IsNullOrWhiteSpace($Password)) {
            throw "пароль архіву не задано"
        }
        if ($Password.IndexOfAny([char[]]"`r`n") -ge 0) {
            throw "пароль архіву не може містити символи нового рядка"
        }

        $processInfo = New-Object System.Diagnostics.ProcessStartInfo
        $processInfo.FileName = $SevenZipPath
        # Без параметра -p 7-Zip запитує пароль зашифрованого архіву зі
        # стандартного вводу (для -mhe=on заголовок теж шифрований — пароль
        # потрібен уже для самого листингу).
        $processInfo.Arguments = "l -slt -y `"$ArchivePath`""
        $processInfo.RedirectStandardInput = $true
        $processInfo.RedirectStandardOutput = $true
        $processInfo.RedirectStandardError = $true
        $processInfo.UseShellExecute = $false
        $processInfo.CreateNoWindow = $true

        $process = New-Object System.Diagnostics.Process
        $process.StartInfo = $processInfo
        $capture = Start-BRAVOProcessOutputCapture -Process $process
        Write-BRAVOProcessInputText -Process $process -Text $Password

        if ($TimeoutSeconds -gt 0) {
            $timeoutMilliseconds = [int][math]::Min(
                [double][int]::MaxValue,
                [double]$TimeoutSeconds * 1000
            )
            $completed = $process.WaitForExit($timeoutMilliseconds)
        } else {
            $process.WaitForExit()
            $completed = $true
        }

        if (-not $completed) {
            $timedOut = $true
            try {
                $process.Kill()
                [void]$process.WaitForExit(5000)
            } catch {
                # Процес міг завершитися між перевіркою таймауту та Kill().
            }
        }

        if ($null -ne $capture) {
            $capturedOutput = Complete-BRAVOProcessOutputCapture -Capture $capture
            $capture = $null
            $standardOutput = [string]$capturedOutput.StandardOutput
            $standardError = [string]$capturedOutput.StandardError
        }
        if ($process.HasExited) {
            $exitCode = [int]$process.ExitCode
        }

        if ($timedOut -or $exitCode -ne 0) {
            $description = Get-BRAVOSevenZipExitCodeDescription `
                -ExitCode $exitCode `
                -TimedOut:$timedOut
            return New-Object PSObject -Property @{
                Success = $false
                ExitCode = $exitCode
                TimedOut = $timedOut
                Entries = @()
                Error = "7-Zip listing не вдався: $description"
            }
        }

        # Парсинг -slt: технічний блок до роздільника "----------",
        # далі entries як групи "Key = Value", розділені порожніми рядками.
        # Порядок ключів у групі 7-Zip не гарантує — entry фіксується при
        # НАСТУПНОМУ "Path = " або наприкінці виводу.
        $entries = New-Object System.Collections.Generic.List[object]
        $inEntries = $false
        $currentPath = $null
        $currentSize = [int64]0
        $currentCrc = ''
        $currentIsDirectory = $false
        foreach ($line in ($standardOutput -split "`r?`n")) {
            if (-not $inEntries) {
                if ($line -match '^-{5,}$') { $inEntries = $true }
                continue
            }
            if ($line -match '^Path = (.+)$') {
                if ($null -ne $currentPath) {
                    [void]$entries.Add((New-Object PSObject -Property @{
                        Path = $currentPath
                        Size = $currentSize
                        Crc = $currentCrc
                        IsDirectory = $currentIsDirectory
                    }))
                }
                $currentPath = $matches[1]
                $currentSize = [int64]0
                $currentCrc = ''
                $currentIsDirectory = $false
                continue
            }
            if ($null -eq $currentPath) { continue }
            if ($line -match '^Size = (\d+)$') {
                $currentSize = [int64]$matches[1]
            } elseif ($line -match '^CRC = ([0-9A-Fa-f]+)$') {
                $currentCrc = ([string]$matches[1]).ToUpperInvariant()
            } elseif ($line -match '^Attributes = (\S*)') {
                $currentIsDirectory = ([string]$matches[1]).StartsWith('D')
            } elseif ($line -match '^Folder = \+') {
                $currentIsDirectory = $true
            }
        }
        if ($null -ne $currentPath) {
            [void]$entries.Add((New-Object PSObject -Property @{
                Path = $currentPath
                Size = $currentSize
                Crc = $currentCrc
                IsDirectory = $currentIsDirectory
            }))
        }

        return New-Object PSObject -Property @{
            Success = $true
            ExitCode = $exitCode
            TimedOut = $false
            Entries = @($entries.ToArray())
            Error = $null
        }
    } catch {
        return New-Object PSObject -Property @{
            Success = $false
            ExitCode = $exitCode
            TimedOut = $timedOut
            Entries = @()
            Error = $_.Exception.Message
        }
    } finally {
        if ($null -ne $capture) {
            try {
                [void](Complete-BRAVOProcessOutputCapture -Capture $capture)
            } catch {
                # Збір виводу не повинен приховувати основний результат.
            }
        }
        if ($null -ne $process) {
            $process.Dispose()
        }
    }
}

function Get-BRAVOSevenZipFileCrc {
    # CRC32 локального файла тим самим 7-Zip, що формує CRC в архівних
    # entries (`7za h -scrcCRC32`) — щоб порівняння «локальний .out проти
    # archived entry» у Trace-MDZ плані відбувалося ідентичним алгоритмом
    # без ручної CRC32-таблиці в PowerShell 5.1. Пароль не потрібен
    # (аргумент — незашифрований локальний файл).
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$SevenZipPath,
        [Parameter(Mandatory = $true)][string]$FilePath,
        [int]$TimeoutSeconds = 3600
    )

    $process = $null
    $capture = $null
    $timedOut = $false
    $exitCode = $null
    $standardOutput = ""

    try {
        if (-not (Test-Path -LiteralPath $SevenZipPath -PathType Leaf)) {
            throw "7-Zip не знайдено: $SevenZipPath"
        }
        if (-not (Test-Path -LiteralPath $FilePath -PathType Leaf)) {
            throw "файл не знайдено: $FilePath"
        }

        $processInfo = New-Object System.Diagnostics.ProcessStartInfo
        $processInfo.FileName = $SevenZipPath
        $processInfo.Arguments = "h -scrcCRC32 `"$FilePath`""
        $processInfo.RedirectStandardInput = $true
        $processInfo.RedirectStandardOutput = $true
        $processInfo.RedirectStandardError = $true
        $processInfo.UseShellExecute = $false
        $processInfo.CreateNoWindow = $true

        $process = New-Object System.Diagnostics.Process
        $process.StartInfo = $processInfo
        $capture = Start-BRAVOProcessOutputCapture -Process $process
        $process.StandardInput.Close()

        if ($TimeoutSeconds -gt 0) {
            $timeoutMilliseconds = [int][math]::Min(
                [double][int]::MaxValue,
                [double]$TimeoutSeconds * 1000
            )
            $completed = $process.WaitForExit($timeoutMilliseconds)
        } else {
            $process.WaitForExit()
            $completed = $true
        }

        if (-not $completed) {
            $timedOut = $true
            try {
                $process.Kill()
                [void]$process.WaitForExit(5000)
            } catch {
                # Процес міг завершитися між перевіркою таймауту та Kill().
            }
        }

        if ($null -ne $capture) {
            $capturedOutput = Complete-BRAVOProcessOutputCapture -Capture $capture
            $capture = $null
            $standardOutput = [string]$capturedOutput.StandardOutput
        }
        if ($process.HasExited) {
            $exitCode = [int]$process.ExitCode
        }

        if ($timedOut -or $exitCode -ne 0) {
            $description = Get-BRAVOSevenZipExitCodeDescription `
                -ExitCode $exitCode `
                -TimedOut:$timedOut
            return New-Object PSObject -Property @{
                Success = $false
                Crc = ''
                Error = "7-Zip CRC32 не вдався: $description"
            }
        }

        # Формат виводу `7za h`: рядок "CRC32  for data:  XXXXXXXX".
        if ($standardOutput -match 'CRC32\s+for data:\s*([0-9A-Fa-f]{1,8})') {
            return New-Object PSObject -Property @{
                Success = $true
                # 7-Zip не доповнює провідні нулі — нормалізуємо до 8 знаків,
                # як у CRC архівних entries.
                Crc = ([string]$matches[1]).ToUpperInvariant().PadLeft(8, '0')
                Error = $null
            }
        }
        return New-Object PSObject -Property @{
            Success = $false
            Crc = ''
            Error = "не вдалося розпізнати CRC32 у виводі 7-Zip для: $FilePath"
        }
    } catch {
        return New-Object PSObject -Property @{
            Success = $false
            Crc = ''
            Error = $_.Exception.Message
        }
    } finally {
        if ($null -ne $capture) {
            try {
                [void](Complete-BRAVOProcessOutputCapture -Capture $capture)
            } catch {
                # Збір виводу не повинен приховувати основний результат.
            }
        }
        if ($null -ne $process) {
            $process.Dispose()
        }
    }
}

function Send-BRAVOWebhookNotification {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateSet("slack", "discord")]
        [string]$Provider,

        [Parameter(Mandatory = $true)]
        [string]$WebhookUrl,

        [Parameter(Mandatory = $true)]
        [string]$Message,

        [int]$TimeoutSeconds = 30
    )

    $webhookUri = $null
    if (-not [Uri]::TryCreate($WebhookUrl, [UriKind]::Absolute, [ref]$webhookUri) -or
        $webhookUri.Scheme -ne [Uri]::UriSchemeHttps) {
        throw "Webhook для $Provider не налаштовано або він не використовує HTTPS"
    }
    if ([string]::IsNullOrWhiteSpace($Message)) {
        throw "Текст webhook-повідомлення порожній"
    }

    Enable-BRAVOTls12
    # ДОВЖИНА МУСИТЬ ЗБІГАТИСЯ з $separator у
    # New-BRAVOOperatorNotificationMessage (BRAVO.Notifications): нижче
    # перевіряється префікс повідомлення, і розбіжність дала б подвійний
    # роздільник. 12 замість 36 — читабельність на мобільних.
    $notificationSeparator = (("━" * 12) -join "")
    $messageForWebhook = if ($Message.TrimStart().StartsWith($notificationSeparator)) {
        $Message
    } else {
        "$notificationSeparator`n$Message"
    }
    $normalizedProvider = $Provider.ToLowerInvariant()
    $payload = if ($normalizedProvider -eq "discord") {
        @{
            content = $messageForWebhook
            allowed_mentions = @{parse = @()}
        }
    } else {
        @{text = $messageForWebhook}
    }
    $payloadJson = $payload | ConvertTo-Json -Compress -Depth 4
    $requestParameters = @{
        Uri = $webhookUri.AbsoluteUri
        Method = "Post"
        ContentType = "application/json; charset=utf-8"
        Body = [System.Text.Encoding]::UTF8.GetBytes($payloadJson)
        TimeoutSec = [math]::Max(1, $TimeoutSeconds)
        UseBasicParsing = $true
        ErrorAction = "Stop"
    }
    # Invoke-WebRequest теж має власний індикатор; глушимо його локально,
    # щоб надсилання сповіщення не перекривало смугу прогресу BRAVO.
    $ProgressPreference = 'SilentlyContinue'

    # Transient HTTP-статуси мають обмежений retry: максимум 4 спроби
    # сумарно (1 первинна + 3 повтори). Transient = 429 (Too Many Requests)
    # і 500/502/503/504 — тимчасові збої сервера/проміжного шлюзу (Discord/
    # Slack/Cloudflare-фронт), які зазвичай минають за секунди. НЕ transient:
    # 501 (Not Implemented) і 505 (HTTP Version Not Supported) — постійна
    # властивість endpoint'а, повтор дасть той самий результат; решта 5xx
    # (506-511 тощо) і всі 4xx, крім 429, так само прокидаються одразу, як і
    # мережеві збої без HTTP-статусу. Retry-After (з капом 30с) враховується
    # для 429 і 503 — саме для них RFC 6585/9110 визначають цей заголовок;
    # для 500/502/504 — фолбек 1с/2с/4с. Успішна відповідь після retry
    # вважається тим самим успішним відправленням цього chunk — виклик далі
    # не знає про кількість спроб.
    $transientWebhookStatusCodes = @(429, 500, 502, 503, 504)
    $retryAfterWebhookStatusCodes = @(429, 503)
    $maxWebhookAttempts = 4
    $webhookAttempt = 0
    $response = $null
    while ($true) {
        $webhookAttempt++
        try {
            $response = Invoke-WebRequest @requestParameters
            break
        } catch {
            $webResponse = $_.Exception.Response
            $statusCode = $null
            if ($null -ne $webResponse) {
                try { $statusCode = [int]$webResponse.StatusCode } catch { $statusCode = $null }
            }
            if ($null -eq $statusCode -or $transientWebhookStatusCodes -notcontains $statusCode) {
                throw
            }
            if ($webhookAttempt -ge $maxWebhookAttempts) {
                # Оператор має бачити конкретний HTTP-статус і скільки спроб
                # зроблено, а не генеричну помилку webhook.
                $exhaustionReason = if ($statusCode -eq 429) {
                    "rate limit не знято"
                } else {
                    "сервер webhook тимчасово недоступний"
                }
                throw "Webhook $Provider`: HTTP $statusCode після $maxWebhookAttempts спроб ($exhaustionReason): $($_.Exception.Message)"
            }

            $retryAfterSeconds = $null
            if ($retryAfterWebhookStatusCodes -contains $statusCode -and
                $null -ne $webResponse -and $null -ne $webResponse.Headers) {
                $retryAfterRaw = $webResponse.Headers["Retry-After"]
                if (-not [string]::IsNullOrWhiteSpace($retryAfterRaw)) {
                    # InvariantCulture: на uk-UA (десяткова кома) дробове
                    # "1.5" інакше не парситься і мовчки деградує до фолбеку.
                    $parsedRetryAfter = 0.0
                    if ([double]::TryParse($retryAfterRaw,
                            [Globalization.NumberStyles]::Float,
                            [Globalization.CultureInfo]::InvariantCulture,
                            [ref]$parsedRetryAfter) -and $parsedRetryAfter -ge 0) {
                        # Кап 30с і на серверний Retry-After: Cloudflare-фронт
                        # Discord повертає й великі значення (1800с) — синхронний
                        # сон на годину під час зупинених служб BRAVO заради
                        # вторинної нотифікації неприпустимий. Кап заодно усуває
                        # OverflowException у [int]-конвертації мілісекунд нижче.
                        # 30.0 (double), не 30 (int): інакше PowerShell обирає
                        # перевантаження Min(int,int) і округлює дробові
                        # значення (1.5 -> 2).
                        $retryAfterSeconds = [math]::Min(30.0, $parsedRetryAfter)
                    }
                }
            }
            if ($null -eq $retryAfterSeconds) {
                # Без Retry-After: обмежений експоненційний фолбек 1с/2с/4с,
                # межа 10с (task item 11).
                $retryAfterSeconds = [math]::Min(10, [math]::Pow(2, $webhookAttempt - 1))
            }
            $delaySeconds = $retryAfterSeconds + 0.25
            Write-Verbose "Webhook $Provider повернув HTTP $statusCode (спроба $webhookAttempt/$maxWebhookAttempts); повтор через $delaySeconds сек."
            Start-Sleep -Milliseconds ([int][math]::Ceiling($delaySeconds * 1000))
        }
    }

    if ($normalizedProvider -eq "slack") {
        $responseText = ([string]$response.Content).Trim()
        if (-not [string]::IsNullOrWhiteSpace($responseText) -and $responseText -ne "ok") {
            throw "Slack повернув неочікувану відповідь: $responseText"
        }
    }
}

function Get-BRAVOTaskStateName {
    param([int]$State)

    switch ($State) {
        0 { return "UNKNOWN" }
        1 { return "DISABLED" }
        2 { return "QUEUED" }
        3 { return "READY" }
        4 { return "RUNNING" }
        default { return [string]$State }
    }
}

# --- Виключення з архівації й SFTP-синхронізації (#561) ---
#
# Шаблони вже перевірено валідатором ExclusionPatternList (лише ім'я або
# відносний шаблон із * і ?). Семантика збігу та сама, що в 7-Zip -xr@:
# шаблон без роздільника — ім'я файла чи каталогу на будь-якому рівні;
# шаблон із роздільником — відносний шлях, що закінчується на будь-якому рівні.
# Збіглий каталог виключається цілком (усередину не заходимо).

function Test-BRAVOExclusionMatch {
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory = $true)][string]$RelativePath,
        [AllowEmptyCollection()][string[]]$Patterns
    )
    $normalized = $RelativePath.Replace('/', '\').Trim('\')
    $name = @($normalized -split '\\')[-1]
    foreach ($pattern in @($Patterns)) {
        if ([string]::IsNullOrEmpty($pattern)) { continue }
        $normalizedPattern = $pattern.Replace('/', '\')
        if ($normalizedPattern.IndexOf('\') -lt 0) {
            if ($name -like $normalizedPattern) { return $true }
        } elseif ($normalized -like $normalizedPattern -or $normalized -like ('*\' + $normalizedPattern)) {
            return $true
        }
    }
    return $false
}

function Get-BRAVOExclusionMatchCount {
    # Скільки файлів і каталогів джерела підпадає під виключення — для журналу.
    # Обхід через .NET, reparse-каталоги не проходяться; недоступний каталог
    # не зупиняє підрахунок (рахується окремо).
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [AllowEmptyCollection()][string[]]$Patterns
    )
    $rootPath = $Path.TrimEnd('*').TrimEnd('\')
    $result = [pscustomobject]@{ Files = 0; Directories = 0; Inaccessible = 0 }
    if ($null -eq $Patterns -or $Patterns.Count -eq 0 -or -not [System.IO.Directory]::Exists($rootPath)) { return $result }
    $pending = New-Object System.Collections.Generic.Stack[System.IO.DirectoryInfo]
    $pending.Push((New-Object System.IO.DirectoryInfo($rootPath)))
    while ($pending.Count -gt 0) {
        $directory = $pending.Pop()
        try {
            $entries = $directory.GetFileSystemInfos()
        } catch {
            $result.Inaccessible++
            continue
        }
        foreach ($entry in $entries) {
            $relative = $entry.FullName.Substring($rootPath.Length).TrimStart('\')
            $isDirectory = (($entry.Attributes -band [System.IO.FileAttributes]::Directory) -ne 0)
            if (Test-BRAVOExclusionMatch -RelativePath $relative -Patterns $Patterns) {
                if ($isDirectory) { $result.Directories++ } else { $result.Files++ }
                continue
            }
            if ($isDirectory -and ($entry.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -eq 0) {
                $pending.Push([System.IO.DirectoryInfo]$entry)
            }
        }
    }
    return $result
}

function ConvertTo-BRAVOWinSCPExclusionMask {
    # Маска виключень WinSCP для synchronize / CompareDirectories / PutFiles:
    # '|' + умови через ';'. Для кожного шаблону — і файл ('p'), і каталог
    # ('p/'). Лише імена: маска WinSCP зі шляхом порівнюється з ПОВНИМ шляхом і
    # не прив'язується до кореня синхронізації (EXCL-02), тож шаблон із
    # роздільником — виняток (fail closed), а не '*/p'.
    # Порожній список — $null (маска не задається, поведінка не змінюється).
    # Метасимволи масок (| ; , < > [ ] : =) і лапки валідатор уже відхилив.
    [CmdletBinding()]
    param([AllowEmptyCollection()][string[]]$Patterns)
    $conditions = New-Object System.Collections.Generic.List[string]
    foreach ($pattern in @($Patterns)) {
        if ([string]::IsNullOrEmpty($pattern)) { continue }
        if ($pattern.IndexOf('\') -ge 0 -or $pattern.IndexOf('/') -ge 0) {
            throw 'Шаблон виключення зі шляхом не можна передати в маску WinSCP (вона не прив''язується до кореня синхронізації); використовуйте лише імена.'
        }
        $maskPattern = $pattern
        $conditions.Add($maskPattern)
        $conditions.Add($maskPattern + '/')
    }
    if ($conditions.Count -eq 0) { return $null }
    return ('|' + ($conditions.ToArray() -join ';'))
}

# --- Windows Cloud Files (On-demand sync) у джерелах бекапу (#560, фаза 1) ---
#
# Клієнти синхронізації на основі Cloud Files API (Synology Drive, OneDrive,
# Google Drive, Dropbox) у режимі On-demand лишають на диску ВІРТУАЛЬНІ файли
# («лише онлайн»): атрибути RECALL_ON_DATA_ACCESS (0x400000) / RECALL_ON_OPEN
# (0x40000), часто з OFFLINE (0x1000) і reparse point. Прочитати їхній вміст
# можна лише через запущений провайдер. 7-Zip від SYSTEM із VSS-знімка цього
# не може і завершується кодом 2 з "The cloud file provider is not running".
# BRAVO не гідратує такі файли (від SYSTEM і з VSS-знімка це неможливо, а
# гідратація з живого тому порушила б point-in-time), а ВИЯВЛЯЄ їх і називає
# оператору причину.
#
# Біти RECALL_ON_* / PINNED / UNPINNED відсутні в [IO.FileAttributes] на
# .NET 4.x, тому перевірка йде маскою над [long] атрибутів.

function Get-BRAVOCloudFilesSupport {
    # Cloud Files API з'явився у Windows 10 1709 (build 16299). На старших ОС
    # (Windows 7 / Server 2008 R2 / Server 2012 R2 / Server 2016) віртуальних
    # файлів Cloud Files не буває, тож перевірку безпечно пропускаємо (INFO).
    [CmdletBinding()]
    param([Version]$OSVersion = [Environment]::OSVersion.Version)

    $minimum = New-Object Version(10, 0, 16299)
    $supported = ($null -ne $OSVersion -and $OSVersion -ge $minimum)
    $reason = if ($supported) {
        ''
    } else {
        "Windows $OSVersion не має Cloud Files API (потрібно Windows 10 1709 / build 16299 або новіша) — перевірку віртуальних файлів пропущено"
    }
    return [pscustomobject]@{ Supported = $supported; OSVersion = $OSVersion; Reason = $reason }
}

function Test-BRAVOCloudFilesPlaceholderAttributes {
    # Віртуальний (не гідратований) файл чи каталог Cloud Files:
    # RECALL_ON_DATA_ACCESS або RECALL_ON_OPEN. OFFLINE разом із reparse point
    # сам по собі ознакою НЕ є: так само виглядають файли HSM / storage
    # tiering / dedup інших постачальників, і політика Fail хибно вилучила б
    # їх із бекапу (рев'ю #560). PINNED/UNPINNED — теж не ознака.
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory = $true)][long]$Attributes)

    if (($Attributes -band 0x400000) -ne 0) { return $true }
    if (($Attributes -band 0x40000) -ne 0) { return $true }
    return $false
}

function Get-BRAVOCloudFilesSyncRoots {
    # Корені синхронізації, зареєстровані провайдерами Cloud Files:
    #   HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\SyncRootManager\<Id>
    #     HydrationPolicy (DWORD, молодше слово: 0 PARTIAL, 1 PROGRESSIVE,
    #                      2 FULL, 3 ALWAYS_FULL)
    #     UserSyncRoots\<SID> = <шлях кореня>
    # Провайдер — частина Id до першого '!'. OnDemand = не ALWAYS_FULL (за
    # відсутності значення — $true: віртуальні файли можливі).
    # -RegistryPath лише для self-test (HKCU-фікстура). Недоступний реєстр —
    # порожній список, а не виняток: це діагностика, не гейт.
    [CmdletBinding()]
    param([string]$RegistryPath = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\SyncRootManager')

    $roots = New-Object System.Collections.Generic.List[object]
    if (-not (Test-Path -LiteralPath $RegistryPath)) { return @() }
    try {
        $rootKeys = @(Get-ChildItem -LiteralPath $RegistryPath -ErrorAction Stop)
    } catch {
        return @()
    }
    foreach ($rootKey in $rootKeys) {
        $id = [string]$rootKey.PSChildName
        $provider = @($id -split '!')[0]
        $onDemand = $true
        $hydrationPolicy = $null
        try {
            $properties = Get-ItemProperty -LiteralPath $rootKey.PSPath -ErrorAction Stop
            $policyProperty = $properties.PSObject.Properties['HydrationPolicy']
            if ($null -ne $policyProperty -and $null -ne $policyProperty.Value) {
                $hydrationPolicy = ([long]$policyProperty.Value) -band 0xFFFF
                $onDemand = ($hydrationPolicy -ne 3)
            }
        } catch {
            # Значення недоступне — лишаємо обережне OnDemand = $true.
        }
        $userRootsPath = Join-Path $rootKey.PSPath 'UserSyncRoots'
        if (-not (Test-Path -LiteralPath $userRootsPath)) { continue }
        try {
            $userRoots = Get-ItemProperty -LiteralPath $userRootsPath -ErrorAction Stop
        } catch {
            continue
        }
        foreach ($property in @($userRoots.PSObject.Properties)) {
            if ($property.Name -like 'PS*') { continue }
            $rootPath = [string]$property.Value
            if ([string]::IsNullOrWhiteSpace($rootPath)) { continue }
            $roots.Add([pscustomobject]@{
                Id = $id
                Provider = $provider
                UserSid = [string]$property.Name
                Path = $rootPath.TrimEnd('\')
                HydrationPolicy = $hydrationPolicy
                OnDemand = $onDemand
            })
        }
    }
    return @($roots.ToArray())
}

function Test-BRAVOPathContainsOrWithin {
    # $true, коли один шлях лежить усередині іншого або вони збігаються
    # (Windows-семантика: без урахування регістру, з межею по '\').
    param([string]$First, [string]$Second)
    if ([string]::IsNullOrWhiteSpace($First) -or [string]::IsNullOrWhiteSpace($Second)) { return $false }
    $a = $First.TrimEnd('\', '*').TrimEnd('\') + '\'
    $b = $Second.TrimEnd('\', '*').TrimEnd('\') + '\'
    return ($a.StartsWith($b, [StringComparison]::OrdinalIgnoreCase) -or
        $b.StartsWith($a, [StringComparison]::OrdinalIgnoreCase))
}

$script:BRAVOCloudFilesMaxDepth = 256

function Test-BRAVOCloudFilesDirectoryIsNotLink {
    # $true — reparse-каталог не є junction/symlink (тобто це може бути
    # каталог Cloud Files, у який можна заходити). LinkType провайдера
    # FileSystem з'явився в PowerShell 5.0; без нього або за будь-якої помилки
    # — $false (не заходимо: обережно, як до #560).
    param([Parameter(Mandatory = $true)][string]$Path)
    try {
        $item = Get-Item -LiteralPath $Path -Force -ErrorAction Stop
        $linkTypeProperty = $item.PSObject.Properties['LinkType']
        if ($null -eq $linkTypeProperty) { return $false }
        return [string]::IsNullOrEmpty([string]$linkTypeProperty.Value)
    } catch {
        return $false
    }
}

function Get-BRAVOCloudFilesSourceState {
    # Обхід джерела бекапу ЯВНО через .NET (DirectoryInfo.GetFileSystemInfos),
    # без залежності від семантики Get-ChildItem -Recurse для reparse point у
    # PS 5.1/7. Віртуальний каталог не відкривається (це запустило б
    # гідратацію або впало б без провайдера); інші reparse-каталоги
    # (junction/symlink) не проходяться. Повертає кількість віртуальних файлів,
    # перші -MaxListed відносних шляхів, корені синхронізації, що перетинаються
    # з джерелом, і кількість недоступних каталогів.
    # -AttributeReader лише для self-test: справжні біти RECALL_ON_* звичайний
    # процес виставити не може.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [int]$MaxListed = 20,
        [scriptblock]$AttributeReader,
        [AllowNull()][object[]]$SyncRoots
    )

    $rootPath = $Path.TrimEnd('*').TrimEnd('\')
    if ($null -eq $AttributeReader) { $AttributeReader = { param($Item) [long][int]$Item.Attributes } }
    $listed = New-Object System.Collections.Generic.List[string]
    $placeholderCount = 0
    $filesScanned = 0
    $inaccessible = 0
    $overlapping = @()
    if ($null -ne $SyncRoots) {
        $overlapping = @($SyncRoots | Where-Object { Test-BRAVOPathContainsOrWithin -First $_.Path -Second $rootPath })
    }

    if (-not [System.IO.Directory]::Exists($rootPath)) {
        return [pscustomobject]@{
            Path = $rootPath; Exists = $false; FilesScanned = 0; PlaceholderCount = 0
            Placeholders = @(); Truncated = $false; InaccessibleCount = 0; SyncRootsInSource = $overlapping
        }
    }

    # Корінь джерела сам може бути віртуальним каталогом (джерело = корінь
    # синхронізації або його підкаталог «лише онлайн»): його атрибути
    # перевіряються ДО GetFileSystemInfos(), інакше перелік викликав би
    # провайдер (гідратація) або впав би під SYSTEM без знахідки (рев'ю #560).
    $rootInfo = New-Object System.IO.DirectoryInfo($rootPath)
    $rootAttributes = [long](& $AttributeReader $rootInfo)
    if (Test-BRAVOCloudFilesPlaceholderAttributes -Attributes $rootAttributes) {
        return [pscustomobject]@{
            Path = $rootPath; Exists = $true; FilesScanned = 0; PlaceholderCount = 1
            Placeholders = @('.'); Truncated = $false; InaccessibleCount = 0; SyncRootsInSource = $overlapping
        }
    }

    $pending = New-Object System.Collections.Generic.Stack[System.IO.DirectoryInfo]
    $pending.Push($rootInfo)
    while ($pending.Count -gt 0) {
        $directory = $pending.Pop()
        try {
            $entries = $directory.GetFileSystemInfos()
        } catch {
            $inaccessible++
            continue
        }
        foreach ($entry in $entries) {
            $attributes = [long](& $AttributeReader $entry)
            $isDirectory = (($attributes -band 0x10) -ne 0)
            if (Test-BRAVOCloudFilesPlaceholderAttributes -Attributes $attributes) {
                $placeholderCount++
                if ($listed.Count -lt $MaxListed) {
                    $listed.Add($entry.FullName.Substring($rootPath.Length).TrimStart('\'))
                }
                continue
            }
            if ($isDirectory) {
                # Звичайний каталог — обходимо. Reparse-каталог обходимо лише
                # всередині зареєстрованого кореня синхронізації: заповнений
                # локально каталог Cloud Files лишається reparse point без
                # бітів RECALL_ON_*, а під ним можуть бути віртуальні файли
                # (рев'ю #560). Junction/symlink поза коренями не проходимо.
                $descend = (($attributes -band 0x400) -eq 0)
                if (-not $descend) {
                    $entryPrefix = $entry.FullName.TrimEnd('\') + '\'
                    $insideSyncRoot = $false
                    foreach ($syncRoot in @($SyncRoots)) {
                        if ($null -eq $syncRoot -or [string]::IsNullOrWhiteSpace([string]$syncRoot.Path)) { continue }
                        if ($entryPrefix.StartsWith(([string]$syncRoot.Path).TrimEnd('\') + '\', [StringComparison]::OrdinalIgnoreCase)) {
                            $insideSyncRoot = $true
                            break
                        }
                    }
                    # Junction/symlink навіть усередині кореня синхронізації — НЕ
                    # каталог Cloud Files: посилання на предка дало б нескінченний
                    # чи експоненційний обхід ще до VSS (рев'ю PR #563).
                    if ($insideSyncRoot) { $descend = Test-BRAVOCloudFilesDirectoryIsNotLink -Path $entry.FullName }
                }
                # Запобіжник: глибина понад $script:BRAVOCloudFilesMaxDepth рівнів —
                # не заходимо (рахується як недоступний каталог).
                if ($descend -and (($entry.FullName.Length - $rootPath.Length) -gt 0) -and
                    @($entry.FullName.Substring($rootPath.Length).Split('\') | Where-Object { $_ }).Count -gt $script:BRAVOCloudFilesMaxDepth) {
                    $inaccessible++
                    $descend = $false
                }
                if ($descend) { $pending.Push([System.IO.DirectoryInfo]$entry) }
                continue
            }
            $filesScanned++
        }
    }
    return [pscustomobject]@{
        Path = $rootPath
        Exists = $true
        FilesScanned = $filesScanned
        PlaceholderCount = $placeholderCount
        Placeholders = @($listed.ToArray())
        Truncated = ($placeholderCount -gt $listed.Count)
        InaccessibleCount = $inaccessible
        SyncRootsInSource = $overlapping
    }
}

function Get-BRAVOSevenZipFailureReason {
    # Класифікація stderr/stdout 7-Zip відомих збоїв джерела у код причини з
    # підказкою оператору замість голого "код 2". Невідомий текст — $null
    # (поведінка без класифікації не змінюється). Тексти Windows локалізовані,
    # тому поруч з англійськими — російські й українські форми.
    [CmdletBinding()]
    param(
        [AllowNull()][AllowEmptyString()][string]$StandardError,
        [AllowNull()][AllowEmptyString()][string]$StandardOutput
    )

    $combined = "$StandardError`n$StandardOutput"
    if ([string]::IsNullOrWhiteSpace($combined)) { return $null }

    $rules = @(
        @{
            ReasonCode = 'CloudFilesProviderUnavailable'
            Patterns = @('(?i)cloud file provider', '(?i)облачн\w*\s+файл', '(?i)хмарн\w*\s+файл')
            Hint = 'Джерело містить віртуальні файли Cloud Files (On-demand sync: Synology Drive, OneDrive, Google Drive, Dropbox), а клієнт синхронізації не запущений. Вимкніть On-demand для каталогу в джерелі бекапу або зробіть файли «завжди на цьому пристрої».'
        },
        @{
            ReasonCode = 'SourcePathTooLong'
            Patterns = @('(?i)filename or extension is too long', '(?i)path is too long', '(?i)path too long', '(?i)слишком длинн', '(?i)задовг')
            Hint = 'Шлях до частини файлів джерела задовгий для 7-Zip. Скоротіть вкладеність чи імена каталогів у джерелі бекапу.'
        },
        @{
            ReasonCode = 'SourceFileLocked'
            Patterns = @('(?i)being used by another process', '(?i)занят друг\w+ процесс', '(?i)використовується інш\w+ процес')
            Hint = 'Частину файлів джерела тримає інший процес. Перевірте, що backup виконується з VSS-знімка, і що програма, яка тримає файл, не блокує його в знімку.'
        },
        @{
            ReasonCode = 'SourceAccessDenied'
            Patterns = @('(?i)access is denied', '(?i)отказано в доступе', '(?i)відмовлено в доступі')
            Hint = 'SYSTEM не має права читання частини файлів джерела. Перевірте ACL файлів, названих у журналі 7-Zip.'
        }
    )
    foreach ($rule in $rules) {
        foreach ($pattern in $rule.Patterns) {
            if ($combined -match $pattern) {
                return [pscustomobject]@{ ReasonCode = $rule.ReasonCode; Hint = $rule.Hint }
            }
        }
    }
    return $null
}
