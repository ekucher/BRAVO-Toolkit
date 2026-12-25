# Приватний staging-каталог для deploy\Update-BRAVOServer.ps1 (#545, AUD-AG14-001).
#
# ПРОБЛЕМА, ЯКУ ВІН ЗАКРИВАЄ. Раніше оновлювач розпаковував комплект у
# C:\Temp\BRAVO_UPDATE, створений звичайним New-Item. Каталог C:\Temp може
# створити будь-який локальний користувач і стати його власником, а отже
# підмінити архів між Get-FileHash і Expand-Archive чи staged-файли перед
# robocopy в %ProgramFiles%. Далі цей код виконується від SYSTEM (TOCTOU).
#
# КОНТРАКТ.
#   * Каталог щоразу новий, з випадковою назвою, в $env:SystemRoot\Temp. Не в
#     %TEMP%: там процес того самого користувача без елевації має
#     FILE_DELETE_CHILD на батьківський каталог і міг би перейменувати
#     захищений каталог та підкласти свій.
#   * Каталог створюється ОДРАЗУ з явним захищеним DACL (CreateDirectory з
#     DirectorySecurity, не «New-Item, потім Set-Acl»): успадкування вимкнено,
#     FullControl лише BUILTIN\Administrators (S-1-5-32-544) і NT AUTHORITY\SYSTEM
#     (S-1-5-18), власник — Administrators. Результат перечитується Get-Acl;
#     наявний каталог, будь-яке зайве правило чи інший власник — відмова.
#   * Архів копіюється в цей каталог ДО звірки SHA-256 і розпаковується з тієї
#     самої копії: перевірене й розпаковане — ті самі байти.
#   * Перед першою зміною runtime staged-дерево звіряється з ПОВНИМ переліком
#     файлів тієї самої перевіреної копії архіву (Test-BRAVODeployStagedTreeMatchesArchive):
#     кожен файл, який далі скопіює robocopy, будь-якого розширення, має
#     збігатися за SHA-256 із записом архіву; зайвий, відсутній файл чи reparse
#     point — відмова. RUNTIME_MANIFEST.json охоплює лише runtime-код і тому
#     сам по собі не покриває .json/.md/.config тощо.
#
# Той самий патерн приватного каталогу, що New-BRAVOInstallPrivateDirectory у
# Install-BRAVOServer.ps1 (#434). Інсталятор свою копію поки не переносить сюди:
# її поведінку закріплено self-test-ами BackupDestinations. Звірку з архівом
# інсталятор бере звідси.
#
# Тут же перевірка, чи можна довіряти наявному каталогу й копії комплекту для відкату
# (Get-BRAVODeployDirectoryProblem, Get-BRAVODeployBackupTrust): цей файл оновлювач
# підключає завжди.

Set-StrictMode -Version 2.0

function Get-BRAVODeployPrivateDirectoryBase {
    $systemRoot = $env:SystemRoot
    $privateBase = $(if ([string]::IsNullOrWhiteSpace($systemRoot)) { '' } else { Join-Path $systemRoot 'Temp' })
    if ([string]::IsNullOrEmpty($privateBase) -or -not (Test-Path -LiteralPath $privateBase -PathType Container)) {
        throw ('Немає каталогу для приватного staging: ' +
            $(if ([string]::IsNullOrEmpty($privateBase)) { '$env:SystemRoot не задано' } else { $privateBase }) +
            '. Нічого не змінено. Перевірте $env:SystemRoot\Temp на сервері й повторіть запуск.')
    }
    return $privateBase
}

function New-BRAVODeployPrivateDirectory {
    param([Parameter(Mandatory = $true)][string]$Path)
    try {
        if (Test-Path -LiteralPath $Path) { throw 'каталог уже існує.' }
        $administratorsSid = New-Object System.Security.Principal.SecurityIdentifier('S-1-5-32-544')
        $systemSid = New-Object System.Security.Principal.SecurityIdentifier('S-1-5-18')
        $allowedSids = @($administratorsSid.Value, $systemSid.Value)
        $security = New-Object System.Security.AccessControl.DirectorySecurity
        $security.SetOwner($administratorsSid)
        $security.SetAccessRuleProtection($true, $false)
        foreach ($allowedSid in @($administratorsSid, $systemSid)) {
            $security.AddAccessRule((New-Object System.Security.AccessControl.FileSystemAccessRule(
                $allowedSid,
                [System.Security.AccessControl.FileSystemRights]::FullControl,
                ([System.Security.AccessControl.InheritanceFlags]::ContainerInherit -bor [System.Security.AccessControl.InheritanceFlags]::ObjectInherit),
                [System.Security.AccessControl.PropagationFlags]::None,
                [System.Security.AccessControl.AccessControlType]::Allow)))
        }
        # .NET Framework (Windows PowerShell 5.1): Directory.CreateDirectory(path, DirectorySecurity);
        # .NET (PowerShell 7): той самий виклик — FileSystemAclExtensions.CreateDirectory.
        $createWithSecurity = [System.IO.Directory].GetMethod('CreateDirectory',
            [Type[]]@([string], [System.Security.AccessControl.DirectorySecurity]))
        if ($null -ne $createWithSecurity) {
            [void][System.IO.Directory]::CreateDirectory($Path, $security)
        } else {
            [void][System.IO.FileSystemAclExtensions]::CreateDirectory($security, $Path)
        }
        $actual = Get-Acl -LiteralPath $Path
        $problems = @()
        if (([System.IO.File]::GetAttributes($Path) -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) {
            $problems += 'каталог є reparse point'
        }
        if (-not $actual.AreAccessRulesProtected) { $problems += 'успадкування прав не вимкнено' }
        $ownerSid = [string]$actual.GetOwner([System.Security.Principal.SecurityIdentifier]).Value
        if ($ownerSid -ne $administratorsSid.Value) { $problems += ('власник ' + $ownerSid + ', а не BUILTIN\Administrators') }
        $rules = @($actual.GetAccessRules($true, $true, [System.Security.Principal.SecurityIdentifier]))
        foreach ($rule in $rules) {
            $ruleSid = [string]$rule.IdentityReference.Value
            if ($rule.IsInherited -or $allowedSids -notcontains $ruleSid -or
                $rule.AccessControlType -ne [System.Security.AccessControl.AccessControlType]::Allow -or
                ($rule.FileSystemRights -band [System.Security.AccessControl.FileSystemRights]::FullControl) -ne [System.Security.AccessControl.FileSystemRights]::FullControl) {
                $problems += ('зайве правило ' + $ruleSid + ' ' + [string]$rule.AccessControlType + ' ' + [string]$rule.FileSystemRights)
            }
        }
        foreach ($allowedSidValue in $allowedSids) {
            if (@($rules | Where-Object { [string]$_.IdentityReference.Value -eq $allowedSidValue }).Count -eq 0) {
                $problems += ('немає правила для ' + $allowedSidValue)
            }
        }
        if (@(Get-ChildItem -LiteralPath $Path -Force).Count -gt 0) { $problems += 'каталог не порожній' }
        if ($problems.Count -gt 0) { throw ('DACL не той: ' + ($problems -join '; ') + '.') }
    } catch {
        throw ('Приватний staging-каталог ' + $Path + ' не вдалося створити із захищеними правами ' +
            '(без успадкування; лише BUILTIN\Administrators і NT AUTHORITY\SYSTEM): ' + $_.Exception.Message +
            ' Нічого не змінено. Запустіть скрипт у елевованій консолі адміністратора й повторіть запуск.')
    }
}

function Get-BRAVODeployDirectoryProblem {
    # Чому каталогу не можна довіряти; '' - можна. Довірені: Administrators, SYSTEM,
    # TrustedInstaller і сам адміністратор, від імені якого працює скрипт. Змінювати
    # каталог і замінювати його батьківські мають лише вони. Створювати поруч нове
    # (стандартне право користувачів у корені диска) і читати можна всім.
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        # Лише наявні батьківські каталоги, без самого каталогу.
        [switch]$ParentOnly,
        # Лише сам каталог, без батьківських.
        [switch]$TargetOnly,
        # Кому ще викликач дозволяє змінювати каталог (SID).
        [string[]]$TrustedSid = @()
    )
    $trusted = @('S-1-5-32-544', 'S-1-5-18', 'S-1-5-80-956008885-3418522649-1831038044-1853292631-2271478464')
    $trusted += $TrustedSid
    $identity = [System.Security.Principal.WindowsIdentity]::GetCurrent()
    # Claims, а не Groups: до підвищення прав група адміністраторів є в токені лише "для відмови".
    if (@($identity.Claims | Where-Object { $_.Value -eq 'S-1-5-32-544' }).Count -gt 0) { $trusted += $identity.User.Value }
    # GENERIC_ALL і GENERIC_WRITE: записи прав можуть мати їх нерозгорнутими.
    $replaceRoot = [int][System.Security.AccessControl.FileSystemRights]'DeleteSubdirectoriesAndFiles, ChangePermissions, TakeOwnership' -bor 0x10000000
    $replace = $replaceRoot -bor [int][System.Security.AccessControl.FileSystemRights]::Delete
    $write = $replace -bor [int][System.Security.AccessControl.FileSystemRights]'WriteData, AppendData, WriteExtendedAttributes, WriteAttributes' -bor 0x40000000

    $isTarget = -not $ParentOnly
    $current = [System.IO.DirectoryInfo]$Path
    if ($ParentOnly) { do { $current = $current.Parent } while ($null -ne $current -and -not $current.Exists) }
    if ($null -eq $current) { return ('немає диска для ' + $Path) }
    for (; $null -ne $current; $current = $current.Parent) {
        $isRoot = $null -eq $current.Parent
        if (-not $current.Exists) { return ('каталогу ' + $current.FullName + ' немає') }
        # Корінь тому може бути точкою підключення; він не перенаправляє шляхи нижче.
        if (-not $isRoot -and ($current.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) {
            return ($current.FullName + ' є reparse point')
        }
        $security = [System.IO.Directory]::GetAccessControl($current.FullName)
        $ownerSid = [string]$security.GetOwner([System.Security.Principal.SecurityIdentifier]).Value
        # Служба дисків Windows лишає власником кореня нового тому NETWORK SERVICE.
        if ($trusted -notcontains $ownerSid -and -not ($isRoot -and $ownerSid -eq 'S-1-5-20')) {
            return ('власник каталогу ' + $current.FullName + ' (' + $ownerSid + ') не адміністратор')
        }
        $forbidden = $(if ($isTarget) { $write } elseif ($isRoot) { $replaceRoot } else { $replace })
        foreach ($rule in $security.GetAccessRules($true, $true, [System.Security.Principal.SecurityIdentifier])) {
            $sid = [string]$rule.IdentityReference.Value
            # CREATOR OWNER і OWNER RIGHTS стосуються власника, а його перевірено вище.
            if ($rule.AccessControlType -ne [System.Security.AccessControl.AccessControlType]::Allow -or
                ($trusted + @('S-1-3-0', 'S-1-3-4')) -contains $sid) { continue }
            # Запис лише для вкладених на сам батьківський каталог не діє.
            if (-not $isTarget -and ($rule.PropagationFlags -band [System.Security.AccessControl.PropagationFlags]::InheritOnly) -ne 0) { continue }
            if (([int]$rule.FileSystemRights -band $forbidden) -ne 0) {
                return ('каталог ' + $current.FullName + ' може змінити або замінити не лише адміністратор (' + $sid + ')')
            }
        }
        if ($TargetOnly) { return '' }
        $isTarget = $false
    }
    return ''
}

function Get-BRAVODeployLocalAdministratorSid {
    # Прямі члени локальної групи Administrators. Вкладені групи не розкриваються: без
    # домену це ненадійно. Не прочитано - порожньо, тобто довіри не додано.
    try {
        $groupSid = New-Object System.Security.Principal.SecurityIdentifier('S-1-5-32-544')
        $name = ([string]$groupSid.Translate([System.Security.Principal.NTAccount]).Value -split '\\')[-1]
        $group = [ADSI]('WinNT://./' + $name + ',group')
        return @(foreach ($member in @($group.psbase.Invoke('Members'))) {
            $bytes = [byte[]]$member.GetType().InvokeMember('objectSid', 'GetProperty', $null, $member, $null)
            (New-Object System.Security.Principal.SecurityIdentifier($bytes, 0)).Value
        })
    } catch {
        return @()
    }
}

function Get-BRAVODeployBackupTrust {
    # Чи можна повертати файли з копії комплекту: { Allowed; Message }. Вирішують права на
    # копію: маніфест для звірки лежить у ній самій.
    #   * Копія закрита - придатна. Слабкий батьківський каталог дає лише попередження:
    #     відмова лишила б без відкату сервери з успадкованими правами диска.
    #   * Копію можуть змінювати й інші (її створив старий оновлювач), але так само
    #     доступний і сам комплект - придатна з попередженням.
    #   * Копію можуть змінювати й інші, а комплект захищений - непридатна.
    param(
        [Parameter(Mandatory = $true)][string]$RuntimeRoot,
        [Parameter(Mandatory = $true)][string]$BackupRoot
    )
    $result = { param([bool]$Allowed, [string]$Message) [pscustomobject]@{ Allowed = $Allowed; Message = $Message } }
    if (-not [System.IO.Directory]::Exists($BackupRoot)) { return (& $result $false ('копії комплекту ' + $BackupRoot + ' немає')) }
    # Збій самої перевірки - не те саме, що слабкі права: текст це розрізняє.
    $unchecked = ''
    $find = {
        param([hashtable]$Arguments)
        $found = [string](Get-BRAVODeployDirectoryProblem @Arguments)
        # Особистий запис іншого адміністратора цього сервера - не чужий.
        if ($found) { $found = [string](Get-BRAVODeployDirectoryProblem @Arguments -TrustedSid @(Get-BRAVODeployLocalAdministratorSid)) }
        $found
    }
    try {
        $problem = & $find @{ Path = $BackupRoot; TargetOnly = $true }
    } catch {
        $problem = 'права не перевірено'
        $unchecked = 'права копії ' + $BackupRoot + ' не вдалося перевірити (' + $_.Exception.Message + ')'
    }
    if (-not $problem) {
        try { $parent = & $find @{ Path = $BackupRoot; ParentOnly = $true } } catch { $parent = 'права не вдалося перевірити (' + $_.Exception.Message + ')' }
        if (-not $parent) { return (& $result $true '') }
        return (& $result $true ('Сама копія комплекту захищена, але її батьківський каталог - ні: ' + $parent + '.'))
    }
    try { $runtime = & $find @{ Path = $RuntimeRoot } } catch { $runtime = '' }
    if ($runtime) {
        return (& $result $true ('Копію комплекту не захищено (' + $(if ($unchecked) { $unchecked } else { $problem }) + '), як і сам комплект (' + $runtime + '). Перевірте права на обидва каталоги.'))
    }
    if ($unchecked) { return (& $result $false $unchecked) }
    return (& $result $false ('копію ' + $BackupRoot + ' міг змінити не лише адміністратор (' + $problem + ')'))
}

function Get-BRAVODeployStreamSha256 {
    param([Parameter(Mandatory = $true)][System.IO.Stream]$Stream)
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        return ([BitConverter]::ToString($sha.ComputeHash($Stream)) -replace '-', '').ToUpperInvariant()
    } finally {
        $sha.Dispose()
    }
}

# Повертає [pscustomobject]@{ IsMatch; Problems }. Еталон — записи архіву
# $ArchivePath (копія в приватному staging, SHA-256 якої вже звірено), а не
# RUNTIME_MANIFEST.json: так перевіряється кожен файл, який далі копіюється.
# Ключ — відносний шлях із '/' без урахування регістру (Windows-семантика).
function Test-BRAVODeployStagedTreeMatchesArchive {
    param(
        [Parameter(Mandatory = $true)][string]$ArchivePath,
        [Parameter(Mandatory = $true)][string]$StagedRoot
    )
    $problems = New-Object System.Collections.Generic.List[string]
    $expected = New-Object 'System.Collections.Generic.Dictionary[string,string]' ([StringComparer]::OrdinalIgnoreCase)
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $archive = [System.IO.Compression.ZipFile]::OpenRead($ArchivePath)
    try {
        foreach ($entry in $archive.Entries) {
            $key = ([string]$entry.FullName).Replace('\', '/')
            if ($key.EndsWith('/')) { continue }
            if ($expected.ContainsKey($key)) { [void]$problems.Add('дубль запису в архіві: ' + $key); continue }
            $entryStream = $entry.Open()
            try { $expected[$key] = Get-BRAVODeployStreamSha256 -Stream $entryStream } finally { $entryStream.Dispose() }
        }
    } finally {
        $archive.Dispose()
    }

    $rootFull = [System.IO.Path]::GetFullPath($StagedRoot.TrimEnd('\', '/'))
    if (([System.IO.File]::GetAttributes($rootFull) -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) {
        [void]$problems.Add('staged-корінь є reparse point')
        return [pscustomobject]@{ IsMatch = $false; Problems = @($problems.ToArray()) }
    }
    $seen = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    $pending = New-Object System.Collections.Generic.Stack[string]
    $pending.Push($rootFull)
    while ($pending.Count -gt 0) {
        $directory = $pending.Pop()
        foreach ($childDirectory in [System.IO.Directory]::GetDirectories($directory)) {
            $relativeDirectory = $childDirectory.Substring($rootFull.Length + 1).Replace('\', '/')
            if (([System.IO.File]::GetAttributes($childDirectory) -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) {
                [void]$problems.Add('reparse point: ' + $relativeDirectory); continue
            }
            $pending.Push($childDirectory)
        }
        foreach ($file in [System.IO.Directory]::GetFiles($directory)) {
            $key = $file.Substring($rootFull.Length + 1).Replace('\', '/')
            if (([System.IO.File]::GetAttributes($file) -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) {
                [void]$problems.Add('reparse point: ' + $key); continue
            }
            [void]$seen.Add($key)
            if (-not $expected.ContainsKey($key)) { [void]$problems.Add('файла немає в архіві: ' + $key); continue }
            $fileStream = [System.IO.File]::Open($file, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::Read)
            try { $actual = Get-BRAVODeployStreamSha256 -Stream $fileStream } finally { $fileStream.Dispose() }
            if ($actual -ne $expected[$key]) { [void]$problems.Add('змінено після перевірки архіву: ' + $key) }
        }
    }
    foreach ($key in $expected.Keys) {
        if (-not $seen.Contains($key)) { [void]$problems.Add('відсутній у staging: ' + $key) }
    }
    return [pscustomobject]@{ IsMatch = ($problems.Count -eq 0); Problems = @($problems.ToArray()) }
}
