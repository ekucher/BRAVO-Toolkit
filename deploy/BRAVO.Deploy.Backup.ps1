# Копія встановленого комплекту перед заміною (deploy\Update-BRAVOServer.ps1).
#
# Копіюється комплект без каталогів даних. За типового pathSettings.BackupRoot = ""
# резервні копії баз лежать у самому каталозі комплекту (<LIMS>\ARCHIV\MODEL,
# BAZA_APP, ...). Відкатові вони не потрібні: він відновлює лише файли комплекту
# (BRAVO.Deploy.Rollback.ps1), а каталогів даних не читає й не змінює.
#
# Закритий каталог копії створює New-BRAVODeployPrivateDirectory (BRAVO.Deploy.Staging.ps1).
#
# Файл нічого не друкує: повертає результат або кидає виняток, а writer обирає
# викликач.

Set-StrictMode -Version 2.0

function Resolve-BRAVODeployPath {
    # Один вигляд шляху: повний, лише з '\', без подвійних і кінцевого. robocopy
    # порівнює /XD як текст, а '\' перед закривальною лапкою псує йому аргументи.
    # Відносний шлях рахується від $PWD: каталог процесу .NET за cd не змінюється.
    param([Parameter(Mandatory = $true)][string]$Path)
    $provider = $null
    $drive = $null
    $resolved = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path.Trim(), [ref]$provider, [ref]$drive)
    if ($provider.Name -ne 'FileSystem') { throw ('Шлях не вказує на файлову систему: ' + $Path) }
    $full = [System.IO.Path]::GetFullPath($resolved)
    $trimmed = $full.TrimEnd('\')
    if ($trimmed.Length -lt [System.IO.Path]::GetPathRoot($full).Length) { return $full }
    return $trimmed
}

function Get-BRAVODeployBackupExcludePath {
    # Повні шляхи, а не імена: robocopy /XD <ім'я> відкинув би однойменний каталог
    # на будь-якій глибині, тобто й усередині modules\ чи docs\.
    param(
        [Parameter(Mandatory = $true)][string]$RuntimeRoot,
        # Ефективний BackupRoot встановленого комплекту: може бути підкаталогом комплекту.
        [AllowNull()][AllowEmptyString()][string]$DataRoot,
        [Parameter(Mandatory = $true)][string[]]$DirectoryNames
    )
    $runtime = (Resolve-BRAVODeployPath -Path $RuntimeRoot).TrimEnd('\')
    $roots = @($runtime)
    if (-not [string]::IsNullOrWhiteSpace($DataRoot)) {
        $data = Resolve-BRAVODeployPath -Path $DataRoot
        if ($data.StartsWith($runtime + '\', [StringComparison]::OrdinalIgnoreCase)) {
            $roots += $runtime + $data.Substring($runtime.Length)
        }
    }
    foreach ($base in $roots) {
        foreach ($name in $DirectoryNames) { $base + '\' + $name }
    }
}

function Format-BRAVODeployByteSize {
    param([Parameter(Mandatory = $true)][long]$Bytes)
    if ($Bytes -ge 1GB) { return ([math]::Round($Bytes / 1GB, 2).ToString() + ' GB') }
    return ([math]::Ceiling($Bytes / 1MB).ToString() + ' MB')
}

function Get-BRAVODeployBackupSize {
    # Обсяг рахує сам robocopy (/L нічого не пише) з тими самими виключеннями, що й
    # копіювання: власний обхід дерева міг би побачити інший набір файлів.
    param(
        [Parameter(Mandatory = $true)][string]$RuntimeRoot,
        [Parameter(Mandatory = $true)][string]$BackupRoot,
        [Parameter(Mandatory = $true)][string[]]$ExcludePath
    )
    $arguments = @((Resolve-BRAVODeployPath -Path $RuntimeRoot), (Resolve-BRAVODeployPath -Path $BackupRoot), '/E', '/L', '/BYTES', '/R:0', '/W:0',
        '/NDL', '/NC', '/NJH', '/NJS', '/XD') + $ExcludePath
    $output = @(robocopy.exe @arguments)
    $code = $LASTEXITCODE
    if ($code -ge 8) { throw ('robocopy /L завершився з кодом ' + $code + ': ' + (@($output | Where-Object { $_ } | Select-Object -Last 2) -join ' ')) }
    [long]$bytes = 0
    foreach ($line in $output) {
        if ($line -match '^\s*(\d+)\t') { $bytes += [long]$Matches[1] }
    }
    if ($bytes -le 0) { throw 'robocopy /L не повернув жодного файлу комплекту' }
    return $bytes
}

function Get-BRAVODeployFreeByte {
    # Вільне місце на томі, де буде копія, або $null, коли його не визначити:
    # UNC-шлях, неготовий диск, каталог за junction чи точкою монтування (літера
    # диска тоді показала б інший том).
    param([Parameter(Mandatory = $true)][string]$Path)
    try {
        $full = Resolve-BRAVODeployPath -Path $Path
        if ($full -notmatch '^[A-Za-z]:\\') { return $null }
        $directory = [System.IO.Path]::GetDirectoryName($full)
        $volume = [System.IO.Path]::GetPathRoot($directory)
        while ($directory -and $directory -ne $volume) {
            if ([System.IO.Directory]::Exists($directory) -and
                ([System.IO.File]::GetAttributes($directory) -band [System.IO.FileAttributes]::ReparsePoint)) { return $null }
            $directory = [System.IO.Path]::GetDirectoryName($directory)
        }
        $drive = New-Object System.IO.DriveInfo($volume)
        if (-not $drive.IsReady) { return $null }
        return [long]$drive.AvailableFreeSpace
    } catch {
        return $null
    }
}

function Get-BRAVODeployBackupPlan {
    # Чи вміститься копія. Нічого не змінює, тож викликається ще до вимкнення завдань.
    param(
        [Parameter(Mandatory = $true)][string]$RuntimeRoot,
        [Parameter(Mandatory = $true)][string]$BackupRoot,
        [Parameter(Mandatory = $true)][string[]]$ExcludePath,
        [scriptblock]$FreeByteProvider = { param($Path) Get-BRAVODeployFreeByte -Path $Path }
    )
    $plan = {
        param([bool]$Allowed, [string]$Severity, [string]$Message, [long]$Bytes)
        [pscustomobject]@{ Allowed = $Allowed; Severity = $Severity; Message = $Message; Bytes = $Bytes }
    }
    $RuntimeRoot = Resolve-BRAVODeployPath -Path $RuntimeRoot
    $BackupRoot = Resolve-BRAVODeployPath -Path $BackupRoot
    $runtime = $RuntimeRoot.TrimEnd('\') + '\'
    if (($BackupRoot.TrimEnd('\') + '\').StartsWith($runtime, [StringComparison]::OrdinalIgnoreCase)) {
        return (& $plan $false 'Error' ('Каталог копії комплекту ' + $BackupRoot + ' лежить усередині самого комплекту. ' +
            'Вкажіть у -BackupRoot каталог поза ' + $RuntimeRoot + '.') 0)
    }
    try {
        $bytes = Get-BRAVODeployBackupSize -RuntimeRoot $RuntimeRoot -BackupRoot $BackupRoot -ExcludePath $ExcludePath
    } catch {
        return (& $plan $false 'Error' ('Не вдалося порахувати обсяг копії комплекту ' + $RuntimeRoot + ': ' + $_.Exception.Message) 0)
    }
    # Запас: 10%, але не менше 512 MB - на округлення до кластерів, файли нового
    # комплекту й журнали, які пишуться на той самий том.
    [long]$required = $bytes + [math]::Max([long]($bytes * 0.1), 512MB)
    $need = 'копія комплекту без каталогів даних - ' + (Format-BRAVODeployByteSize -Bytes $bytes) +
        ', потрібно із запасом - ' + (Format-BRAVODeployByteSize -Bytes $required)
    $free = & $FreeByteProvider $BackupRoot
    if ($null -eq $free) {
        return (& $plan $true 'Warning' ('Вільне місце для ' + $BackupRoot + ' визначити не вдалося (мережевий шлях, junction або ' +
            'неготовий диск), переконайтеся самі: ' + $need + '. Якщо місця забракне, оновлення зупиниться до заміни файлів.') $bytes)
    }
    $have = $need + ', вільно - ' + (Format-BRAVODeployByteSize -Bytes $free) + ' (' + $BackupRoot + ')'
    if ([long]$free -lt $required) {
        return (& $plan $false 'Error' ('Недостатньо місця для копії перед оновленням: ' + $have +
            '. Звільніть місце або вкажіть -BackupRoot на іншому томі.') $bytes)
    }
    return (& $plan $true 'Ok' ('місця для копії достатньо: ' + $have) $bytes)
}

function New-BRAVODeployBackupCopy {
    # Копіює комплект. Збій або Ctrl+C прибирає часткову копію: каталог створює сама
    # функція (наявного не бере), тож чужого в ньому немає. Каталог одразу закритий
    # (лише Administrators і SYSTEM); robocopy прав не копіює (/COPY:DAT), тому вміст
    # успадковує саме їх.
    param(
        [Parameter(Mandatory = $true)][string]$RuntimeRoot,
        [Parameter(Mandatory = $true)][string]$BackupRoot,
        [Parameter(Mandatory = $true)][string[]]$ExcludePath
    )
    $RuntimeRoot = Resolve-BRAVODeployPath -Path $RuntimeRoot
    $BackupRoot = Resolve-BRAVODeployPath -Path $BackupRoot
    $existed = Test-Path -LiteralPath $BackupRoot
    try {
        New-BRAVODeployPrivateDirectory -Path $BackupRoot
    } catch {
        # Створено, але без потрібних прав (наприклад, не NTFS): лише порожній каталог.
        if (-not $existed -and [System.IO.Directory]::Exists($BackupRoot)) { try { [System.IO.Directory]::Delete($BackupRoot) } catch { Write-Warning ('не прибрано ' + $BackupRoot) } }
        throw ('Копію комплекту не створено: каталог ' + $BackupRoot + ' не вдалося захистити. Runtime не змінено. ' +
            'Вкажіть у -BackupRoot новий каталог на локальному диску NTFS. ' + $_.Exception.Message)
    }
    $problem = 'копіювання перервано'
    $leftover = ''
    try {
        $arguments = @($RuntimeRoot, $BackupRoot, '/E', '/R:2', '/W:2', '/NFL', '/NDL', '/NJH', '/NJS', '/XD') + $ExcludePath
        $output = @(robocopy.exe @arguments)
        $code = $LASTEXITCODE
        if ($code -ge 8) {
            $problem = 'robocopy backup завершився з кодом ' + $code + ': ' +
                (@($output | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -Last 2) -join ' ').Trim()
        } else {
            $problem = ''
        }
    } finally {
        if ($problem) {
            try {
                Remove-Item -LiteralPath $BackupRoot -Recurse -Force -ErrorAction Stop
                $leftover = 'Часткову копію ' + $BackupRoot + ' прибрано.'
            } catch {
                $leftover = 'Часткова копія ' + $BackupRoot + ' лишилася (' + $_.Exception.Message + '): для відкату вона непридатна, видаліть її вручну.'
                Write-Warning $leftover
            }
        }
    }
    if ($problem) { throw ('Копію комплекту не створено: ' + $problem + '. Runtime не змінено. ' + $leftover) }
    return $code
}
