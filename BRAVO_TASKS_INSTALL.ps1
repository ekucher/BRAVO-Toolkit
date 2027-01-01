[CmdletBinding()]
param(
    [string]$ConfigPath,
    [switch]$ValidateOnly
)

$helperLoggingPath = Join-Path $PSScriptRoot "modules\BRAVO.HelperLogging\BRAVO.HelperLogging.psd1"
Import-Module -Name $helperLoggingPath -ErrorAction Stop
$null = Start-BRAVOHelperLog -ScriptPath $PSCommandPath -ConfigPath $ConfigPath

$tasksInstallConsoleModulePath = Join-Path $PSScriptRoot "modules\BRAVO.Console\BRAVO.Console.psd1"
Import-Module -Name $tasksInstallConsoleModulePath -ErrorAction Stop

$bravoScriptDirectory = if (-not [string]::IsNullOrWhiteSpace($PSCommandPath)) {
    Split-Path -Path $PSCommandPath -Parent
} elseif (-not [string]::IsNullOrWhiteSpace($MyInvocation.MyCommand.Path)) {
    Split-Path -Path $MyInvocation.MyCommand.Path -Parent
} else {
    [Environment]::CurrentDirectory
}

$compatibilityModulePath = Join-Path $bravoScriptDirectory "modules\BRAVO.Compatibility\BRAVO.Compatibility.psd1"
$systemModulePath = Join-Path $bravoScriptDirectory "modules\BRAVO.System\BRAVO.System.psd1"
if (-not (Test-Path -LiteralPath $compatibilityModulePath -PathType Leaf)) {
    Write-Error "Не знайдено модуль сумісності: $compatibilityModulePath"
    Complete-BRAVOHelperLog -ExitCode 1
}
try {
    $rollbackRecords = New-Object System.Collections.ArrayList
    $installationCommitted = $false
    # Обробник помилок читає $taskFolder, а присвоюється воно значно нижче.
    # Якщо збій стається раніше (наприклад, під час hardening ACL), StrictMode
    # кидає другу помилку прямо в catch і ховає справжню причину.
    $taskFolder = $null
    Import-Module -Name $compatibilityModulePath -ErrorAction Stop
    Import-Module -Name $systemModulePath -ErrorAction Stop
    Assert-BRAVOPowerShellCompatibility
    [void](Initialize-BRAVOConsoleEncoding -CodePage 65001)
    $script:BRAVOCompatibility = Get-BRAVOCompatibilityInfo
    $script:BRAVOPowerShellUpdate = Get-BRAVOPowerShellUpdateRecommendation
} catch {
    Write-Error "Помилка сумісності: $($_.Exception.Message)"
    Complete-BRAVOHelperLog -ExitCode 1
}
if ($BRAVOPowerShellUpdate.IsUpdateRecommended) {
    Write-Warning $BRAVOPowerShellUpdate.Message
}
# Свіжість накопичувальних оновлень Windows — health-метрика, а не умова
# запуску. Її місце в BRAVO_HEALTH, який для цього й існує: тут вона лише
# додавала WARNING (а отже, ненульовий код завершення 10) до операції, на
# результат якої вік патчів не впливає жодним чином. Перевірки платформи
# (ОС, build, PowerShell, .NET, архітектура, API) лишаються на місці.
# P0 Configuration Foundation (PR C): свідомий намір оператора фіксується
# ТУТ, на межі справжнього виклику скрипта, ДО підстановки auto-дефолту —
# використовується і для Import-BravoConfiguration, і для рішення, чи
# вбудовувати -ConfigPath у Task Scheduler XML/UAC relaunch (Секція 6).
$configPathWasExplicit = $PSBoundParameters.ContainsKey('ConfigPath') -and
    -not [string]::IsNullOrWhiteSpace($ConfigPath)
if ([string]::IsNullOrWhiteSpace($ConfigPath)) {
    $ConfigPath = Join-Path $bravoScriptDirectory "BRAVO.config"
}

$ErrorActionPreference = "Stop"



function Set-BRAVOProtectedRuntimeAcl {
    # #482 / P3 (після security-ревю #474): контракт щодо reparse point
    # узгоджений з Set-BRAVOProtectedDataDirectoryAcl, але ЖОРСТКІШИЙ для
    # вмісту (runtime виконує SYSTEM, комплект не постачає жодного reparse
    # point, тому будь-який такий елемент - підозрілий).
    # (1) Якщо сам runtime-корінь або БУДЬ-ЯКИЙ предок його шляху (до кореня
    # диска) є reparse point (junction/symlink) - throw ДО першого Set-Acl:
    # Set-Acl через посилання змінив би ACL стороннього каталогу, а
    # інсталятор працює elevated. Resolve-Path посилання не розкриває, тож
    # перевірка йде по кожному компоненту окремо
    # (Get-BRAVOReparsePointInPathChain; для runtime з -Strict: зниклий
    # компонент теж небезпечний).
    # (2) Дерево СПОЧАТКУ повністю перелічується (без Set-Acl); reparse point
    # на будь-якій глибині -> throw ДО першого Set-Acl з назвою шляху. Явний
    # власний обхід потрібен, бо Get-ChildItem -Recurse у PS 5.1 перелічує
    # саме посилання як елемент, а Set-Acl -LiteralPath пішов би крізь нього
    # в чужий каталог.
    # (3) ПЕРЕД кожним Set-Acl ланцюг елемента до кореня диска
    # перевіряється повторно (підміна компонента посеред обходу): reparse
    # point на БУДЬ-ЯКОМУ рівні (корінь, предок, внутрішній компонент) ->
    # throw (fail-closed), ніколи пропуск. На відміну від data-directory
    # helper-а: немає другої фази (runtime не видає додаткових ACE), немає
    # перевірки власника, ланцюг іде до кореня диска, а внутрішній reparse
    # point фатальний. Дескриптори, відкриті до зачистки ACL, і hardlink-и
    # див. OPERATIONS.md / THREAT_MODEL.md (#482).
    param([string]$RuntimeRoot)

    $resolvedRoot = (Resolve-Path -LiteralPath $RuntimeRoot).Path
    $reparseComponent = Get-BRAVOReparsePointInPathChain -Path $resolvedRoot -Strict
    if ($reparseComponent -ne '') {
        throw (
            "Небезпечний шлях runtime: '$reparseComponent' є reparse point (junction/symlink) " +
            "на шляху '$resolvedRoot'. Встановлення перервано до зміни ACL (Set-Acl через " +
            "посилання змінив би сторонній каталог). Видаліть посилання від імені " +
            "адміністратора й повторіть."
        )
    }
    $resolvedUserProfile = [IO.Path]::GetFullPath(
        [Environment]::GetFolderPath("UserProfile")
    ).TrimEnd("\") + "\"
    if (($resolvedRoot.TrimEnd("\") + "\").StartsWith(
            $resolvedUserProfile,
            [StringComparison]::OrdinalIgnoreCase
        )) {
        throw (
            "SYSTEM-завдання не можна встановлювати з профілю користувача: " +
            "$resolvedRoot. Перенесіть runtime до захищеного каталогу, " +
            "наприклад C:\Program Files\BRAVO-Toolkit."
        )
    }
    $inheritance = [Security.AccessControl.InheritanceFlags]::ContainerInherit -bor
        [Security.AccessControl.InheritanceFlags]::ObjectInherit
    $propagation = [Security.AccessControl.PropagationFlags]::None
    $allow = [Security.AccessControl.AccessControlType]::Allow
    $administrators = New-Object Security.Principal.SecurityIdentifier("S-1-5-32-544")
    $system = New-Object Security.Principal.SecurityIdentifier("S-1-5-18")
    $users = New-Object Security.Principal.SecurityIdentifier("S-1-5-32-545")

    # Захищаємо не тільки корінь: існуючі дочірні файли могли успадкувати
    # дозвіл запису до того, як комплект був перенесений у runtime. SYSTEM
    # запускає ці файли з ExecutionPolicy Bypass, тому кожен із них має
    # отримати власний закритий ACL.
    $innerReparsePoints = New-Object 'System.Collections.Generic.List[string]'
    $unsafeRuntimeNames = New-Object 'System.Collections.Generic.List[string]'
    $runtimeItems = New-Object 'System.Collections.Generic.List[string]'
    $runtimeItems.Add($resolvedRoot)
    $pendingRuntimeDirectories = New-Object 'System.Collections.Generic.Stack[string]'
    $pendingRuntimeDirectories.Push($resolvedRoot)
    while ($pendingRuntimeDirectories.Count -gt 0) {
        $enumeratedDirectory = $pendingRuntimeDirectories.Pop()
        # Підміна черговий каталог між постановкою в чергу й переліком: ланцюг (strict)
        # перевіряється безпосередньо ПЕРЕД Get-ChildItem; reparse point або зниклий
        # компонент -> throw (ще до будь-якого Set-Acl).
        $preflightComponent = Get-BRAVOReparsePointInPathChain -Path $enumeratedDirectory -Strict
        if ($preflightComponent -ne '') {
            throw (
                "Небезпечний шлях runtime: '$preflightComponent' став reparse point або зник під час " +
                "попереднього переліку (каталог '$enumeratedDirectory', корінь '$resolvedRoot'). " +
                "Встановлення перервано до зміни ACL; перевірте походження змін і повторіть."
            )
        }
        foreach ($child in @(Get-ChildItem -LiteralPath $enumeratedDirectory -Force -ErrorAction Stop)) {
            $childPath = [string]$child.FullName
            # Ім'я з крапкою/пробілом у кінці (створюється лише через \\?\) Win32
            # нормалізує до іншого імені: перевірки й Set-Acl діяли б на сусіда, а
            # вміст самого елемента лишився б неперевіреним. Фатально, як reparse point.
            # Так само зарезервовані імена пристроїв (CON, NUL, COM1, 'nul.txt' тощо):
            # Win32-шлях до них веде на пристрій, а не на файл.
            if ($child.Name.EndsWith('.') -or $child.Name.EndsWith(' ') -or
                $child.Name -match '^(?i:CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])(\..*)?$') {
                $unsafeRuntimeNames.Add($childPath)
                continue
            }
            if (Test-BRAVOPathIsReparsePoint -Path $childPath) {
                $innerReparsePoints.Add($childPath)
                continue
            }
            $runtimeItems.Add($childPath)
            if ($child.PSIsContainer) { $pendingRuntimeDirectories.Push($childPath) }
        }
    }
    if ($innerReparsePoints.Count -gt 0) {
        throw (
            "Небезпечний вміст runtime: знайдено reparse point (junction/symlink) усередині '$resolvedRoot': " +
            ($innerReparsePoints -join '; ') + ". Комплект не постачає reparse point, а runtime " +
            "виконує SYSTEM. Встановлення перервано до зміни ACL. Перевірте походження посилань і " +
            "видаліть їх від імені адміністратора (rmdir для junction), після чого повторіть."
        )
    }
    if ($unsafeRuntimeNames.Count -gt 0) {
        throw (
            "Небезпечний вміст runtime: знайдено елементи з крапкою або пробілом у кінці імені чи із зарезервованим іменем пристрою усередині '$resolvedRoot': " +
            ($unsafeRuntimeNames -join '; ') + ". Windows звертається до них під іншим іменем, тому ACL не можна " +
            "застосувати надійно. Встановлення перервано до зміни ACL. Видаліть ці елементи від імені " +
            "адміністратора (шлях із префіксом \\?\) і повторіть."
        )
    }
    foreach ($runtimeItem in $runtimeItems) {
        $changedComponent = Get-BRAVOReparsePointInPathChain -Path $runtimeItem -Strict
        if ($changedComponent -ne '') {
            throw (
                "Небезпечний шлях runtime: '$changedComponent' став reparse point або зник під час " +
                "встановлення (елемент '$runtimeItem', корінь '$resolvedRoot'). ACL застосовано " +
                "частково; зупиніть завдання, видаліть посилання від імені адміністратора й " +
                "повторіть встановлення."
            )
        }
        # Прапорці успадкування допустимі лише для каталогів. Для файлу
        # FileSystemAccessRule кидає "No flags can be set", через що весь
        # hardening ACL зривався на першому ж дочірньому файлі.
        $itemInheritance = if ([System.IO.Directory]::Exists($runtimeItem)) {
            $inheritance
        } else {
            [Security.AccessControl.InheritanceFlags]::None
        }
        # Навмисно НЕ читаємо існуючий ACL через Get-Acl: мета — повна заміна
        # на рівно 3 правила нижче, і читання/мутація старого DACL ламається
        # на реальних runtime-каталогах двома способами: "This access
        # control list is not in canonical form" (SetAccessRuleProtection на
        # успадкованому неканонічному DACL) і "Some or all identity
        # references could not be translated" (RemoveAccessRuleAll на
        # правилі з orphaned SID — видалений обліковий запис). Чистий
        # порожній security-descriptor не має старих правил, тож обидва
        # шляхи відмови неможливі, а кінцевий результат ідентичний.
        $acl = if ([System.IO.Directory]::Exists($runtimeItem)) {
            New-Object Security.AccessControl.DirectorySecurity
        } else {
            New-Object Security.AccessControl.FileSecurity
        }
        $acl.SetAccessRuleProtection($true, $false)
        $acl.SetOwner($administrators)
        $acl.AddAccessRule((New-Object Security.AccessControl.FileSystemAccessRule(
            $administrators,
            [Security.AccessControl.FileSystemRights]::FullControl,
            $itemInheritance,
            $propagation,
            $allow
        )))
        $acl.AddAccessRule((New-Object Security.AccessControl.FileSystemAccessRule(
            $system,
            [Security.AccessControl.FileSystemRights]::FullControl,
            $itemInheritance,
            $propagation,
            $allow
        )))
        $acl.AddAccessRule((New-Object Security.AccessControl.FileSystemAccessRule(
            $users,
            [Security.AccessControl.FileSystemRights]::ReadAndExecute,
            $itemInheritance,
            $propagation,
            $allow
        )))
        Set-Acl -LiteralPath $runtimeItem -AclObject $acl -ErrorAction Stop
    }

    Write-Host (
        "Runtime рекурсивно захищено ACL: $resolvedRoot; запис дозволений лише SYSTEM " +
        "і Administrators."
    ) -ForegroundColor Green
}

function Test-BRAVOPathIsReparsePoint {
    # B7 / P1: junction/symlink/mount point у шляху даних. Відсутній шлях —
    # не reparse point; інші помилки доступу не ковтаємо (fail-closed).
    param([Parameter(Mandatory = $true)][string]$Path)

    try {
        $attributes = [System.IO.File]::GetAttributes($Path)
    } catch [System.IO.FileNotFoundException], [System.IO.DirectoryNotFoundException] {
        return $false
    }
    return (([int]$attributes -band [int][System.IO.FileAttributes]::ReparsePoint) -ne 0)
}

function Get-BRAVOReparsePointInPathChain {
    # #482: перший (найглибший) компонент шляху, що є reparse point,
    # від Path до кореня диска (сам корінь диска reparse point бути не може);
    # '' - якщо жоден. Кожен компонент перевіряється окремо:
    # GetAttributes на повному шляху пройшов би крізь junction проміжного
    # каталогу.
    # -Strict (runtime-шлях): компонент, якого більше немає, теж небезпечний
    # (повертається як знайдений) - зниклий компонент не вважається безпечним.
    # Без -Strict поведінка Test-BRAVOPathIsReparsePoint (відсутній шлях - не
    # reparse point) не змінюється.
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [switch]$Strict
    )

    $cursor = [System.IO.Path]::GetFullPath($Path).TrimEnd('\')
    while ($true) {
        $parentPath = [System.IO.Path]::GetDirectoryName($cursor)
        if ([string]::IsNullOrEmpty($parentPath)) { break }
        if (Test-BRAVOPathIsReparsePoint -Path $cursor) { return [string]$cursor }
        if ($Strict -and -not ([System.IO.Directory]::Exists($cursor) -or [System.IO.File]::Exists($cursor))) {
            return [string]$cursor
        }
        $cursor = $parentPath
    }
    return ''
}

function Get-BRAVORuntimeRootReparseWarning {
    # #482: попередження для -ValidateOnly - той самий strict-ланцюг, що й у
    # Set-BRAVOProtectedRuntimeAcl; '' - якщо шлях runtime безпечний.
    param([Parameter(Mandatory = $true)][string]$RuntimeRoot)

    $reparseComponent = Get-BRAVOReparsePointInPathChain -Path $RuntimeRoot -Strict
    if ($reparseComponent -eq '') { return '' }
    return (
        "Небезпечний шлях runtime: '$reparseComponent' є reparse point (junction/symlink/mount point) " +
        "або недоступний на шляху '$RuntimeRoot'. Фактична інсталяція чи оновлення (крок " +
        "BRAVO_SETUP -Action Scheduler) буде відхилена до зміни ACL, а оновлення відкотиться; " +
        "перенесіть комплект на шлях без reparse point."
    )
}

function Get-BRAVOPathOwnerSid {
    # B7 / P1: SID власника каталогу (лише Owner-секція, без DACL).
    param([Parameter(Mandatory = $true)][string]$Path)

    $directoryInfo = New-Object System.IO.DirectoryInfo($Path)
    $security = $directoryInfo.GetAccessControl([Security.AccessControl.AccessControlSections]::Owner)
    return [string]($security.GetOwner([Security.Principal.SecurityIdentifier])).Value
}

function Set-BRAVOProtectedDataDirectoryAcl {
    # F6 (security review): LOGS/TEMP/State лежать під RuntimeRoot (або
    # %ProgramData%\BRAVO), де успадкований/рекурсивний ACL надає
    # BUILTIN\Users ReadAndExecute. Журнали за політикою мають бути під
    # захистом, а BRAVO_WINSCP.lock (FileShare.None) не повинен
    # відкриватися непривілейованим користувачем на читання (блокування
    # всіх SFTP-операцій). Тому ці каталоги отримують ЗАХИЩЕНИЙ DACL БЕЗ
    # ACE для Users: SYSTEM і Administrators — FullControl, обліковий запис
    # завдань (якщо це не SYSTEM) — Modify. ACL runtime-кореня цією
    # функцією НЕ змінюється. Патерн повторює Set-BRAVOProtectedRuntimeAcl:
    # порожній security-descriptor замість читання наявного DACL (неканонічний DACL /
    # orphaned SID).
    #
    # B7 / P1 (захист від попередньо підкладеного junction): інсталятор
    # працює elevated, а %ProgramData% і записуваний runtime дозволяють
    # звичайному користувачеві створити каталог/junction. Тому ДО будь-якого
    # Set-Acl: (1) жоден наявний компонент шляху від каталогу даних до
    # BoundaryRoot включно не може бути reparse point; (2) власник кожного
    # наявного компонента нижче BoundaryRoot — SYSTEM, Administrators або
    # поточна elevated-особа інсталятора (вбудований Administrator RID 500
    # без Admin Approval Mode стає власником створеного ним каталогу під
    # власним SID), інакше throw (fail-closed). ModifySid (обліковий запис
    # завдань) НЕ довірений як власник предків (інакше RunAsUser, який
    # перейменував State, підклав би junction); лише для самого каталогу
    # даних він допустимий, бо функція все одно замінює власника на
    # Administrators; (3) під час рекурсії дочірні reparse point пропускаються
    # (не заходимо всередину, Set-Acl не викликаємо) з WARNING, а ПЕРЕД
    # кожним переліком вмісту ланцюг reparse point (корінь -> BoundaryRoot)
    # перевіряється повторно: якщо він змінився, обхід цього каталогу
    # пропускається з WARNING зі списком не оброблених елементів. Файл, що
    # зник під час проходу, перериває встановлення (fail-closed) з точним
    # переліком не оброблених каталогів: на час перевстановлення завдання
    # мають бути зупинені.
    # Обхід двофазний: фаза 1 (згори вниз) залишає кожному елементу лише
    # SYSTEM + Administrators, перед кожним Set-Acl/переліком перевіряється кожен
    # компонент шляху до BoundaryRoot; фаза 2 додає ACE ModifySid.
    # Корінь отримує для ModifySid лише ReadAndExecute|Write БЕЗ DELETE
    # (обліковий запис завдань не може перейменувати/замінити корінь), а
    # Modify для вмісту — окремим inherit-only ACE.
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [string[]]$ModifySid = @(),
        [string]$BoundaryRoot = ''
    )

    $inheritance = [Security.AccessControl.InheritanceFlags]::ContainerInherit -bor
        [Security.AccessControl.InheritanceFlags]::ObjectInherit
    $propagation = [Security.AccessControl.PropagationFlags]::None
    $allow = [Security.AccessControl.AccessControlType]::Allow
    $administrators = New-Object Security.Principal.SecurityIdentifier("S-1-5-32-544")
    $system = New-Object Security.Principal.SecurityIdentifier("S-1-5-18")
    $users = New-Object Security.Principal.SecurityIdentifier("S-1-5-32-545")
    $modifySids = @(
        @($ModifySid) | Where-Object {
            -not [string]::IsNullOrWhiteSpace($_) -and
            $_ -ne $system.Value -and $_ -ne $administrators.Value -and $_ -ne $users.Value
        } | Select-Object -Unique
    )
    # Поточна elevated-особа (RID 500 без UAC-фільтрації володіє створеним
    # нею каталогом під власним SID, а не під Administrators).
    $currentIdentitySid = [string][Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    $trustedOwnerSids = @($administrators.Value, $system.Value, $currentIdentitySid)

    $fullPath = [System.IO.Path]::GetFullPath($Path).TrimEnd('\')
    $boundaryPath = ''
    if (-not [string]::IsNullOrWhiteSpace($BoundaryRoot)) {
        $candidateBoundary = [System.IO.Path]::GetFullPath($BoundaryRoot).TrimEnd('\')
        if ($fullPath.Equals($candidateBoundary, [StringComparison]::OrdinalIgnoreCase) -or
            $fullPath.StartsWith($candidateBoundary + '\', [StringComparison]::OrdinalIgnoreCase)) {
            $boundaryPath = $candidateBoundary
        }
    }
    # Ланцюг: каталог даних -> ... -> BoundaryRoot (включно).
    $chain = New-Object 'System.Collections.Generic.List[string]'
    $cursor = $fullPath
    while ($true) {
        $chain.Add($cursor)
        if ($boundaryPath -eq '' -or $cursor.Equals($boundaryPath, [StringComparison]::OrdinalIgnoreCase)) {
            break
        }
        $parentPath = [System.IO.Path]::GetDirectoryName($cursor)
        if ([string]::IsNullOrEmpty($parentPath)) { break }
        $cursor = $parentPath
    }

    $assertChainSafe = {
        param([bool]$CheckOwner)
        foreach ($component in $chain) {
            if (Test-BRAVOPathIsReparsePoint -Path $component) {
                throw (
                    "Небезпечний шлях даних: '$component' є reparse point (junction/symlink). " +
                    "Встановлення перервано до зміни ACL цього каталогу (Set-Acl через посилання змінив би " +
                    "сторонній каталог). Видаліть посилання від імені адміністратора й повторіть."
                )
            }
            if (-not $CheckOwner) { continue }
            if ($boundaryPath -ne '' -and $component.Equals($boundaryPath, [StringComparison]::OrdinalIgnoreCase)) {
                continue
            }
            if (-not [System.IO.Directory]::Exists($component)) { continue }
            $ownerSid = Get-BRAVOPathOwnerSid -Path $component
            $allowedOwnerSids = $trustedOwnerSids
            if ($component.Equals($fullPath, [StringComparison]::OrdinalIgnoreCase)) {
                # Лише сам каталог даних: власник замінюється на Administrators.
                $allowedOwnerSids = @($trustedOwnerSids) + @($modifySids)
            }
            if ($allowedOwnerSids -notcontains $ownerSid) {
                throw (
                    "Небезпечний власник каталогу даних: '$component' належить $ownerSid, " +
                    "очікується SYSTEM, Administrators або обліковий запис, що виконує встановлення. " +
                    "Каталог міг бути створений " +
                    "стороннім користувачем; встановлення перервано до зміни ACL. " +
                    "Перевірте вміст, змініть власника (takeown /A) або видаліть каталог."
                )
            }
        }
    }

    & $assertChainSafe $false
    [void][System.IO.Directory]::CreateDirectory($fullPath)
    & $assertChainSafe $true

    $applyProtectedAcl = {
        param([string]$Item, [bool]$IsDirectory, [bool]$IsRoot = $false, [bool]$Grant = $false)
        $itemInheritance = if ($IsDirectory) {
            $inheritance
        } else {
            [Security.AccessControl.InheritanceFlags]::None
        }
        $acl = if ($IsDirectory) {
            New-Object Security.AccessControl.DirectorySecurity
        } else {
            New-Object Security.AccessControl.FileSecurity
        }
        $acl.SetAccessRuleProtection($true, $false)
        $acl.SetOwner($administrators)
        foreach ($fullControlSid in @($administrators, $system)) {
            $acl.AddAccessRule((New-Object Security.AccessControl.FileSystemAccessRule(
                $fullControlSid,
                [Security.AccessControl.FileSystemRights]::FullControl,
                $itemInheritance,
                $propagation,
                $allow
            )))
        }
        # Фаза 1 ($Grant = $false): лише SYSTEM + Administrators. ModifySid
        # додається у фазі 2 ($Grant = $true).
        $grantSids = if ($Grant) { $modifySids } else { @() }
        foreach ($sidText in $grantSids) {
            $modifySidObject = New-Object Security.Principal.SecurityIdentifier($sidText)
            if ($IsRoot) {
                # Корінь: без DELETE/DeleteSubdirectoriesAndFiles для облікового
                # запису завдань (не перейменує й не замінить корінь), Modify
                # для вмісту - окремим inherit-only ACE.
                $acl.AddAccessRule((New-Object Security.AccessControl.FileSystemAccessRule(
                    $modifySidObject,
                    ([Security.AccessControl.FileSystemRights]::ReadAndExecute -bor
                        [Security.AccessControl.FileSystemRights]::Write),
                    [Security.AccessControl.InheritanceFlags]::None,
                    [Security.AccessControl.PropagationFlags]::None,
                    $allow
                )))
                $acl.AddAccessRule((New-Object Security.AccessControl.FileSystemAccessRule(
                    $modifySidObject,
                    [Security.AccessControl.FileSystemRights]::Modify,
                    $inheritance,
                    [Security.AccessControl.PropagationFlags]::InheritOnly,
                    $allow
                )))
                continue
            }
            $acl.AddAccessRule((New-Object Security.AccessControl.FileSystemAccessRule(
                $modifySidObject,
                [Security.AccessControl.FileSystemRights]::Modify,
                $itemInheritance,
                $propagation,
                $allow
            )))
        }
        Set-Acl -LiteralPath $Item -AclObject $acl -ErrorAction Stop
    }

    # Двофазний обхід (повторний security-review, P2).
    # Фаза 1 (згори вниз, pre-order): корінь і кожен нащадок отримують DACL лише
    # з SYSTEM + Administrators (власник Administrators, без успадкування).
    # Обліковий запис завдань втрачає DELETE/AddSubdirectory на каталозі ДО
    # того, як перелічуються його діти, тож підмінити вже оброблений
    # компонент (rename + junction) він не може. ПЕРЕД кожним Set-Acl і кожним
    # переліком перевіряється КОЖЕН компонент від елемента до BoundaryRoot
    # окремо (GetAttributes на повному шляху пройшов би крізь junction
    # проміжного компонента). Фаза 2 (лише за наявності ModifySid): повторна
    # перевірка ланцюга й додавання ACE для ModifySid лише для елементів,
    # успішно оброблених у фазі 1.
    $findChangedComponent = {
        param([string]$Item)
        $walker = $Item
        while (-not $walker.Equals($fullPath, [StringComparison]::OrdinalIgnoreCase)) {
            if (Test-BRAVOPathIsReparsePoint -Path $walker) { return $walker }
            $walkerParent = [System.IO.Path]::GetDirectoryName($walker)
            if ([string]::IsNullOrEmpty($walkerParent) -or $walkerParent.Length -ge $walker.Length) { break }
            $walker = $walkerParent
        }
        foreach ($component in $chain) {
            if (Test-BRAVOPathIsReparsePoint -Path $component) { return [string]$component }
        }
        return ''
    }

    $skippedReparsePoints = New-Object 'System.Collections.Generic.List[string]'
    $unprocessedDirectories = New-Object 'System.Collections.Generic.List[string]'
    $changedChainItems = New-Object 'System.Collections.Generic.List[string]'
    $processedItems = New-Object 'System.Collections.Generic.List[object]'
    $pendingDirectories = New-Object 'System.Collections.Generic.Stack[string]'
    $currentDirectory = ''
    $currentItem = ''
    $phase = 1
    $phaseTwoIndex = 0

    $stripItem = {
        param([string]$Item, [bool]$IsDirectory, [bool]$IsRoot)
        $currentItem = $Item
        $changed = & $findChangedComponent $Item
        if ($changed -ne '') {
            $changedChainItems.Add("$Item (змінений компонент: $changed)")
            return $false
        }
        & $applyProtectedAcl $Item $IsDirectory $IsRoot $false
        [void]$processedItems.Add([pscustomobject]@{ Path = $Item; IsDirectory = $IsDirectory; IsRoot = $IsRoot })
        return $true
    }

    try {
        # Фаза 1: корінь першим (Users втрачають право створювати в ньому
        # нові елементи/junction), потім вміст.
        $currentItem = $fullPath
        if (& $stripItem $fullPath $true $true) { $pendingDirectories.Push($fullPath) }
        while ($pendingDirectories.Count -gt 0) {
            $currentDirectory = $pendingDirectories.Pop()
            $currentItem = $currentDirectory
            $changed = & $findChangedComponent $currentDirectory
            if ($changed -ne '') {
                $unprocessedDirectories.Add("$currentDirectory (змінений компонент: $changed)")
                continue
            }
            foreach ($child in @(Get-ChildItem -LiteralPath $currentDirectory -Force -ErrorAction Stop)) {
                $childPath = [string]$child.FullName
                $currentItem = $childPath
                if (Test-BRAVOPathIsReparsePoint -Path $childPath) {
                    $skippedReparsePoints.Add($childPath)
                    continue
                }
                $childIsDirectory = [bool]$child.PSIsContainer
                if ((& $stripItem $childPath $childIsDirectory $false) -and $childIsDirectory) {
                    $pendingDirectories.Push($childPath)
                }
            }
        }

        # Фаза 2: ACE для ModifySid.
        if ($modifySids.Count -gt 0) {
            $phase = 2
            # Зворотний порядок: поки елемент отримує ACE, його батько ще позбавлений AddSubdirectory/DELETE для облікового запису завдань (елемент не перейменувати/підмінити); корінь (Write) - останнім.
            for ($phaseTwoIndex = $processedItems.Count - 1; $phaseTwoIndex -ge 0; $phaseTwoIndex--) {
                $processed = $processedItems[$phaseTwoIndex]
                $currentItem = [string]$processed.Path
                $changed = & $findChangedComponent $processed.Path
                if ($changed -ne '') {
                    $changedChainItems.Add("$($processed.Path) (змінений компонент: $changed; ACE облікового запису завдань не додано)")
                    continue
                }
                & $applyProtectedAcl ([string]$processed.Path) ([bool]$processed.IsDirectory) ([bool]$processed.IsRoot) $true
            }
        }
    } catch {
        $failureMessage = $_.Exception.Message
        if ($phase -eq 2) {
            $leftItems = @()
            for ($leftIndex = $phaseTwoIndex; $leftIndex -ge 0; $leftIndex--) {
                $leftItems += [string]$processedItems[$leftIndex].Path
            }
            $leftItems = @($leftItems) + @($unprocessedDirectories)
        } else {
            $leftItems = @($currentDirectory, $currentItem) + @($pendingDirectories.ToArray()) + @($unprocessedDirectories)
        }
        $leftItems = @($leftItems | Where-Object { -not [string]::IsNullOrEmpty($_) } | Select-Object -Unique)
        throw (
            "Обхід каталогу даних $fullPath перервано на '$currentItem' (фаза $phase): $failureMessage. " +
            "ACL застосовано частково; не оброблені каталоги/елементи: " + ($leftItems -join '; ') +
            ". Зупиніть завдання й повторіть встановлення."
        )
    }
    if ($unprocessedDirectories.Count -gt 0 -or $changedChainItems.Count -gt 0) {
        Write-Warning (
            "Ланцюг reparse point каталогу даних $fullPath змінився під час обходу; ці елементи пропущено " +
            "(ACL не змінено або ACE облікового запису завдань не додано, вміст не обходився): " +
            ((@($unprocessedDirectories) + @($changedChainItems)) -join '; ') +
            ". Перевірте каталоги й повторіть встановлення."
        )
    }
    if ($skippedReparsePoints.Count -gt 0) {
        Write-Warning (
            "У каталозі даних $fullPath пропущено reparse point (ACL не змінено, вміст не обходився): " +
            ($skippedReparsePoints -join '; ')
        )
    }

    Write-Host "Каталог даних захищено ACL (без доступу для Users): $fullPath" -ForegroundColor Green
}

function Enable-BRAVOTaskSchedulerOperationalLog {
    $wevtutil = Join-Path $env:SystemRoot "System32\wevtutil.exe"
    if (-not (Test-Path -LiteralPath $wevtutil -PathType Leaf)) {
        Write-Warning "wevtutil.exe не знайдено; журнал Task Scheduler не увімкнено."
        return
    }
    & $wevtutil sl "Microsoft-Windows-TaskScheduler/Operational" /e:true
    if ($LASTEXITCODE -ne 0) {
        Write-Warning "Не вдалося увімкнути Task Scheduler Operational log."
    } else {
        Write-Host "Task Scheduler Operational log увімкнено." -ForegroundColor Green
    }
}



function ConvertTo-ScheduleTime {
    param(
        [string]$Value,
        [string]$SettingName
    )

    $parsedTime = [datetime]::MinValue
    $valid = [datetime]::TryParseExact(
        $Value,
        "HH:mm",
        [System.Globalization.CultureInfo]::InvariantCulture,
        [System.Globalization.DateTimeStyles]::None,
        [ref]$parsedTime
    )
    if (-not $valid) {
        throw "$SettingName повинен мати формат HH:mm, наприклад 23:00"
    }

    return (Get-Date).Date.Add($parsedTime.TimeOfDay)
}

function Test-TaskName {
    param(
        [string]$TaskName,
        [string]$SettingName
    )

    if ([string]::IsNullOrWhiteSpace($TaskName) -or $TaskName -match '[\\/]') {
        throw "$SettingName має некоректне ім'я завдання"
    }
}

function Ensure-ScheduledTaskFolder {
    param(
        $TaskService,
        [string]$TaskPath
    )

    if ($TaskPath -eq "\") {
        return $TaskService.GetFolder("\")
    }

    $currentFolder = $TaskService.GetFolder("\")

    foreach ($segment in $TaskPath.Trim("\").Split("\")) {
        try {
            $currentFolder = $currentFolder.GetFolder($segment)
        } catch {
            $currentFolder = $currentFolder.CreateFolder($segment, $null)
        }
    }
    return $currentFolder
}

function Get-BRAVOScheduledTaskFolder {
    param(
        $TaskService,
        [string]$TaskPath
    )

    $comPath = if ($TaskPath -eq "\") {
        "\"
    } else {
        $TaskPath.TrimEnd("\")
    }
    try {
        return $TaskService.GetFolder($comPath)
    } catch {
        return $null
    }
}

function Get-BRAVORegisteredTask {
    param(
        $TaskFolder,
        [string]$TaskName
    )

    if ($null -eq $TaskFolder) {
        return $null
    }
    try {
        return $TaskFolder.GetTask($TaskName)
    } catch {
        return $null
    }
}

function ConvertTo-BRAVOMultipleInstancesPolicy {
    param([string]$Value)

    switch ($Value) {
        "Parallel" { return 0 }
        "Queue" { return 1 }
        "IgnoreNew" { return 2 }
        "StopExisting" { return 3 }
        default { throw "Некоректне значення schedulerSettings.MultipleInstances: $Value" }
    }
}

# ConvertTo-BRAVOSchedulerLogonType і Get-BRAVOExpectedSchedulerPrincipal
# перенесено до модуля BRAVO.System: Installer застосовує expected principal
# під час створення, а Diagnose перевіряє проти НЬОГО ж — спільне правило.

function New-BRAVOTaskDefinition {
    param(
        $TaskService,
        [hashtable]$TaskSettings,
        [ValidateSet("Backup", "Maintenance", "Health", "Recovery", "BAZASync", "RestoreVerify", "BackupCatchUp", "ServiceRecovery", "OperationsHeartbeat", "BHubReport")]
        [string]$TaskType,
        [string]$ResolvedConfigPath,

        # P0 Configuration Foundation (PR C, Секція 6): AUTO-інсталяція
        # (оператор НЕ передав -ConfigPath) НЕ повинна вбудовувати
        # -ConfigPath у заплановане завдання — інакше майбутнє
        # додавання/видалення BRAVO.config на цьому сервері вимагало б
        # переінсталяції задач, і auto-задача мовчки ставала б explicit.
        # Кожен запуск задачі сам виконує ту саму AUTO-резолюцію, що й
        # цей інсталятор (entrypoint без -ConfigPath -> Import-BravoConfiguration
        # сама визначає no-config/legacy-primary шлях). EXPLICIT-інсталяція
        # (оператор свідомо передав -ConfigPath, зокрема зовнішній
        # ConfigRoot != RuntimeRoot) зберігає точний шлях у задачі.
        [bool]$ConfigPathWasExplicit,

        # #314: відображувані імена керованих служб для фільтра події 7036
        # задачі ServiceRecovery (Get-BRAVOServiceRecoveryStopEventFilter).
        [AllowEmptyCollection()][string[]]$ServiceRecoveryStopEventDisplayNames = @()
    )

    # Task Scheduler 2.0 COM API доступний починаючи з Windows Vista/7 і
    # не залежить від модуля ScheduledTasks, якого немає у Windows 7.
    $definition = $TaskService.NewTask(0)
    $definition.RegistrationInfo.Description = [string]$TaskSettings.Description

    $definition.Settings.Enabled = $true
    # Recovery окремо від інших task types: StartWhenAvailable=true, а не
    # глобальний schedulerSettings.StartWhenAvailable (типово false).
    # Історично це страхувало пропущений daily-тик; з 5.2.0 Recovery має
    # лише boot-trigger, на який StartWhenAvailable семантично не впливає
    # (це властивість «пропущений запланований момент», а не подієвий
    # тригер) — значення збережено як нешкідливе і сумісне з майбутніми
    # розкладовими тригерами, якщо вони колись повернуться.
    $definition.Settings.StartWhenAvailable = if ($TaskType -eq "Recovery") {
        $true
    } else {
        [bool]$schedulerSettings.StartWhenAvailable
    }
    $definition.Settings.WakeToRun = [bool]$schedulerSettings.WakeToRun
    $definition.Settings.Hidden = [bool]$schedulerSettings.Hidden
    $definition.Settings.DisallowStartIfOnBatteries =
        -not [bool]$schedulerSettings.AllowStartIfOnBatteries
    $definition.Settings.StopIfGoingOnBatteries =
        -not [bool]$schedulerSettings.DontStopIfGoingOnBatteries
    # Heartbeat ніколи не накладається сам на себе, незалежно від глобальної
    # політики.
    $definition.Settings.MultipleInstances = ConvertTo-BRAVOMultipleInstancesPolicy `
        -Value $(if ($TaskType -eq "OperationsHeartbeat") { "IgnoreNew" } else { [string]$schedulerSettings.MultipleInstances })
    # Та сама конверсія, з якої Get-BRAVOOperationLockWaitBudget бере ліміт
    # задачі для очікування операційного lock (T025, BRAVO.System).
    $definition.Settings.ExecutionTimeLimit = [System.Xml.XmlConvert]::ToString(
        (ConvertTo-BRAVOSchedulerExecutionTimeLimit -Hours $TaskSettings.ExecutionTimeLimitHours)
    )
    if ([int]$schedulerSettings.RestartCount -gt 0) {
        $definition.Settings.RestartCount = [int]$schedulerSettings.RestartCount
        $definition.Settings.RestartInterval = [System.Xml.XmlConvert]::ToString(
            [timespan]::FromMinutes([int]$schedulerSettings.RestartIntervalMinutes)
        )
    }

    # Один канонічний розрахунок principal (BRAVO.System). Diagnose перевіряє
    # фактичне визначення проти цих самих значень.
    $expectedPrincipal = Get-BRAVOExpectedSchedulerPrincipal -SchedulerSettings $schedulerSettings
    $logonType = $expectedPrincipal.LogonType
    $definition.Principal.UserId = $expectedPrincipal.UserId
    $definition.Principal.LogonType = $expectedPrincipal.LogonType
    $definition.Principal.RunLevel = $expectedPrincipal.RunLevel

    $triggerTime = if ($TaskType -eq "Health" -or $TaskType -eq "BAZASync" -or $TaskType -eq "OperationsHeartbeat" -or $TaskType -eq "BHubReport") {
        ConvertTo-ScheduleTime `
            -Value $TaskSettings.StartAt `
            -SettingName "$TaskType.StartAt"
    } elseif ($TaskType -eq "Recovery" -or $TaskType -eq "BackupCatchUp") {
        $null
    } elseif ($TaskType -eq "ServiceRecovery") {
        # Розклад задачі — три фіксовані тригери нижче, не час із конфігурації.
        $null
    } elseif ($TaskType -eq "RestoreVerify") {
        ConvertTo-ScheduleTime -Value $TaskSettings.At -SettingName "$TaskType.At"
    } else {
        ConvertTo-ScheduleTime -Value $TaskSettings.DailyAt -SettingName "$TaskType.DailyAt"
    }
    # Recovery-завдання (5.2.0) існує ЛИШЕ на серверах робочого часу
    # (Restore.BootRestoreMode="HoldServices" -> Scheduler.Recovery.Enabled;
    # на 24/7-профілі "None" завдання вимикається інсталятором, а пропущений
    # слот підхоплює щонічне Maintenance у вікні реставрації). Тому тут воно
    # має рівно ОДИН boot-trigger БЕЗ Repetition: реставрація виконується
    # одразу після старту сервера, поки служби (Automatic Delayed Start) ще
    # не запущені; повтор невдалої спроби — наступний старт сервера.
    # Раніший дизайн (daily-trigger о WindowStart + boot-Repetition
    # 15 хв/8 год) прибрано: на production-сервері BRAVO 2026-08-20 repetition-хвіст будив
    # завдання кожні 15 хв ще довго після успішної реставрації.
    # BackupCatchUp — той самий єдиний boot-trigger із затримкою: пропущену
    # нічну копію робимо через StartupDelayMinutes після старту ОС (рішення
    # власника 2026-09-30: 5-10 хв). Чи слот справді пропущено, вирішує сам
    # BRAVO_ARCHIV -CatchUpMissedBackup.
    if ($TaskType -eq "Recovery" -or $TaskType -eq "BackupCatchUp") {
        $trigger = $definition.Triggers.Create(8) # TASK_TRIGGER_BOOT
        $delayMinutes = [math]::Max(0, [int]$TaskSettings.StartupDelayMinutes)
        if ($delayMinutes -gt 0) {
            $trigger.Delay = [System.Xml.XmlConvert]::ToString(
                [timespan]::FromMinutes($delayMinutes)
            )
        }
        $trigger.Enabled = $true
    } elseif ($TaskType -eq "ServiceRecovery") {
        # #314 FR-4: BRAVO_SERVICE_RECOVERY — три тригери (подія Service
        # Control Manager із затримкою 1 хв, старт ОС із затримкою 5 хв,
        # кожні 15 хв протягом доби) і фіксовані MultipleInstances=IgnoreNew,
        # StartWhenAvailable=false, ExecutionTimeLimit=PT1H. Канонічна
        # реалізація — BRAVO.System; Diagnose перевіряє зареєстровану задачу
        # проти тих самих значень (Test-BRAVOServiceRecoveryTaskDefinition).
        Initialize-BRAVOServiceRecoveryTaskDefinition -Definition $definition -StopEventDisplayNames $ServiceRecoveryStopEventDisplayNames
    } elseif ($TaskType -eq "RestoreVerify") {
        # Щотижневий restore drill (P1.1): один weekly-тригер. DaysOfWeek —
        # канонічний bitmask ConvertTo-BRAVODaysOfWeekMask (BRAVO.System),
        # той самий розрахунок використовує Diagnose.
        $trigger = $definition.Triggers.Create(3) # TASK_TRIGGER_WEEKLY
        $trigger.StartBoundary = $triggerTime.ToString("yyyy-MM-dd'T'HH:mm:ss")
        $trigger.Enabled = $true
        $trigger.WeeksInterval = 1
        $trigger.DaysOfWeek = ConvertTo-BRAVODaysOfWeekMask -DayOfWeek ([string]$TaskSettings.WeeklyOn)
    } else {
        $trigger = $definition.Triggers.Create(2) # TASK_TRIGGER_DAILY
        $trigger.StartBoundary = $triggerTime.ToString("yyyy-MM-dd'T'HH:mm:ss")
        $trigger.Enabled = $true
        $trigger.DaysInterval = 1
    }

    if ($TaskType -eq "Health" -or $TaskType -eq "OperationsHeartbeat") {
        $trigger.Repetition.Interval = [System.Xml.XmlConvert]::ToString(
            [timespan]::FromMinutes([int]$TaskSettings.RepeatEveryMinutes)
        )
        $trigger.Repetition.Duration = "P1D"
        $trigger.Repetition.StopAtDurationEnd = $false
    }
    if ($TaskType -eq "BAZASync" -or $TaskType -eq "BHubReport") {
        $trigger.Repetition.Interval = [System.Xml.XmlConvert]::ToString(
            [timespan]::FromHours([int]$TaskSettings.RepeatEveryHours)
        )
        $trigger.Repetition.Duration = "P1D"
        $trigger.Repetition.StopAtDurationEnd = $false
    }
    $scriptPath = (Resolve-Path -Path $TaskSettings.ScriptPath).Path
    $actionArguments = "-NoLogo -NoProfile -NonInteractive"
    $actionArguments += " -WindowStyle $($schedulerSettings.WindowStyle)"
    $actionArguments += " -ExecutionPolicy Bypass"
    $actionArguments += " -File `"$scriptPath`""
    if ($ConfigPathWasExplicit) {
        $actionArguments += " -ConfigPath `"$ResolvedConfigPath`""
    }
    # -NoPause — безумовно, для КОЖНОГО типу завдання, а не вибірково за
    # типом. Заплановане завдання ніколи не повинно чекати на клавішу: це
    # зупинило б автоматизацію назавжди, без жодного індикатора для
    # моніторингу. Раніше Recovery і Maintenance не отримували -NoPause
    # взагалі — байдуже, доки в самих скриптах не було паузи; ця
    # безумовна форма унеможливлює саме такий тип прогалини надалі.
    $actionArguments += " -NoPause"
    if ($TaskType -eq "Health") {
        $actionArguments += " -NotifyOnSuccess"
        if ($TaskSettings.SkipIfBackupTaskRunning) {
            $actionArguments += " -SkipIfBackupTaskRunning"
        }
    }
    if ($TaskType -eq "Recovery") {
        $actionArguments += " -RunMissedRestoreOnly"
    }
    if ($TaskType -eq "BackupCatchUp") {
        $actionArguments += " -CatchUpMissedBackup"
    }
    if ($TaskType -eq "ServiceRecovery") {
        $actionArguments += " -RecoverServices"
    }
    if ($TaskType -eq "BAZASync") {
        $actionArguments += " -SyncBAZA"
    }
    if ($TaskType -eq "RestoreVerify") {
        # Щотижневе SUCCESS-підтвердження в GENERAL (рішення власника,
        # 2026-08-26): «тиша» не відрізняється від «задача мертва».
        $actionArguments += " -NotifyOnSuccess"
    }
    $action = $definition.Actions.Create(0) # TASK_ACTION_EXEC
    $action.Path = [string]$schedulerSettings.PowerShellExecutable
    $action.Arguments = $actionArguments
    $action.WorkingDirectory = Split-Path -Path $scriptPath -Parent

    # Присвоєння XmlText іншому COM-об'єкту змушує Task Scheduler
    # перевірити XML без реєстрації завдання.
    $validatedDefinition = $TaskService.NewTask(0)
    $validatedDefinition.XmlText = $definition.XmlText

    return [pscustomobject]@{
        Definition = $validatedDefinition
        LogonType = $expectedPrincipal.LogonType
        UserId = $expectedPrincipal.UserId
    }
}

function Format-BRAVOInstalledTaskSummaryNextRun {
    param(
        [ValidateSet("Backup", "Maintenance", "Health", "Recovery", "BAZASync", "RestoreVerify", "BackupCatchUp", "ServiceRecovery", "OperationsHeartbeat", "BHubReport")]
        [string]$TaskType,
        $TaskSettings,
        $NextRunTime
    )

    $nextRunArguments = @{
        TaskType = $TaskType
        NextRunTime = $NextRunTime
    }
    if ($TaskType -eq "Recovery" -or $TaskType -eq "BackupCatchUp") {
        $nextRunArguments.StartupDelayMinutes = [int]$TaskSettings.StartupDelayMinutes
    }

    return Format-BRAVOSchedulerNextRun @nextRunArguments
}

function Get-BRAVOServiceRecoveryTaskSettings {
    # Вузол schedulerSettings.ServiceRecovery (#314 FR-4, похідний від
    # Maintenance.Enabled) або $null, якщо його немає.
    if ($schedulerSettings -is [System.Collections.IDictionary] -and
        $schedulerSettings.Contains('ServiceRecovery') -and
        $schedulerSettings.ServiceRecovery -is [System.Collections.IDictionary]) {
        return $schedulerSettings.ServiceRecovery
    }
    return $null
}

function Get-BRAVOOperationsHeartbeatTaskSettings {
    # Вузол schedulerSettings.OperationsHeartbeat (увімкнений лише разом з
    # operationsReportingSettings.Enabled) або $null, якщо його немає.
    if ($schedulerSettings -is [System.Collections.IDictionary] -and
        $schedulerSettings.Contains('OperationsHeartbeat') -and
        $schedulerSettings.OperationsHeartbeat -is [System.Collections.IDictionary]) {
        return $schedulerSettings.OperationsHeartbeat
    }
    return $null
}

function Get-BRAVOBHubReportTaskSettings {
    # Вузол schedulerSettings.BHubReport (увімкнений лише разом із
    # bhubSettings.Enabled) або $null, якщо його немає.
    if ($schedulerSettings -is [System.Collections.IDictionary] -and
        $schedulerSettings.Contains('BHubReport') -and
        $schedulerSettings.BHubReport -is [System.Collections.IDictionary]) {
        return $schedulerSettings.BHubReport
    }
    return $null
}

function Get-BRAVOBackupCatchUpTaskSettings {
    # Вузол schedulerSettings.BackupCatchUp або $null для legacy-конфігурації,
    # у якій його ще немає.
    if ($schedulerSettings -is [System.Collections.IDictionary] -and
        $schedulerSettings.Contains('BackupCatchUp') -and
        $schedulerSettings.BackupCatchUp -is [System.Collections.IDictionary]) {
        return $schedulerSettings.BackupCatchUp
    }
    return $null
}

function Test-SchedulerConfiguration {
    param([string]$ResolvedConfigPath)

    if ($null -eq $schedulerSettings) {
        throw "У конфігурації відсутній schedulerSettings"
    }
    if ($null -eq $credentialSettings -or
        [string]::IsNullOrWhiteSpace([string]$credentialSettings.HelperPath) -or
        -not (Test-Path -LiteralPath $credentialSettings.HelperPath -PathType Leaf)) {
        throw "Не знайдено модуль Credential Manager: $($credentialSettings.HelperPath)"
    }
    # RuntimeRoot — каталог КОМПЛЕКТУ (звідки запущено Installer), а не каталог
    # конфігурації: модулі є runtime-ресурсами й лежать поруч зі скриптами.
    # $global:runtimeRoot публікує завантажувач із -RuntimeRoot $bravoScriptDirectory.
    $runtimeRoot = [string]$global:runtimeRoot
    $requiredModuleNames = @(
        'BRAVO.Compatibility',
        'BRAVO.Credentials',
        'BRAVO.Notifications',
        'BRAVO.ArchiveHelpers',
        'BRAVO.ArchiveRuntime',
        'BRAVO.Archive',
        'BRAVO.Health',
        'BRAVO.Maintenance',
        'BRAVO.HelperLogging',
        'BRAVO.System',
        'BRAVO.RestoreVerify',
        'BRAVO.Status'
    )
    foreach ($moduleName in $requiredModuleNames) {
        $manifestPath = Join-Path $runtimeRoot "modules\$moduleName\$moduleName.psd1"
        if (-not (Test-Path -LiteralPath $manifestPath -PathType Leaf)) {
            throw "Не знайдено required PowerShell-модуль: $manifestPath"
        }
        try {
            Import-Module -Name $manifestPath -DisableNameChecking -ErrorAction Stop
        } catch {
            throw "Не вдалося імпортувати required PowerShell-модуль '$moduleName': $($_.Exception.Message)"
        }
    }
    if ([string]::IsNullOrWhiteSpace([string]$credentialSettings.SetupScriptPath) -or
        -not (Test-Path -LiteralPath $credentialSettings.SetupScriptPath -PathType Leaf)) {
        throw "Не знайдено скрипт налаштування секретів: $($credentialSettings.SetupScriptPath)"
    }
    if (-not (Test-Path -Path $schedulerSettings.PowerShellExecutable -PathType Leaf)) {
        throw "PowerShellExecutable не знайдено: $($schedulerSettings.PowerShellExecutable)"
    }
    $validWindowStyles = @("Normal", "Minimized", "Maximized", "Hidden")
    if (-not ($validWindowStyles -icontains [string]$schedulerSettings.WindowStyle)) {
        throw "Некоректне schedulerSettings.WindowStyle. Дозволено: Normal, Minimized, Maximized або Hidden"
    }

    $configuredLogonType = [string]$schedulerSettings.LogonType
    if ($configuredLogonType -notin @("ServiceAccount", "Interactive")) {
        throw "Підтримуються лише schedulerSettings.LogonType: ServiceAccount або Interactive"
    }
    if ($configuredLogonType -eq "ServiceAccount") {
        $supportedAccounts = @(
            "SYSTEM",
            "NT AUTHORITY\SYSTEM",
            "LOCALSERVICE",
            "NT AUTHORITY\LOCAL SERVICE",
            "NETWORKSERVICE",
            "NT AUTHORITY\NETWORK SERVICE"
        )
        if (-not ($supportedAccounts -icontains [string]$schedulerSettings.RunAsUser)) {
            throw "Для LogonType=ServiceAccount потрібно вказати системний обліковий запис"
        }
    } elseif ([string]::IsNullOrWhiteSpace([string]$schedulerSettings.RunAsUser)) {
        throw "Для LogonType=Interactive потрібно вказати RunAsUser"
    }

    $validMultipleInstances = @("Parallel", "Queue", "IgnoreNew", "StopExisting")
    if (-not ($validMultipleInstances -icontains [string]$schedulerSettings.MultipleInstances)) {
        throw "Некоректне значення schedulerSettings.MultipleInstances"
    }
    if ($schedulerSettings.Contains("OperationLockWaitMinutes") -and
        ([int]$schedulerSettings.OperationLockWaitMinutes -lt 0 -or
         [int]$schedulerSettings.OperationLockWaitMinutes -gt 1440)) {
        throw "OperationLockWaitMinutes повинен бути в межах від 0 до 1440"
    }
    if ([int]$schedulerSettings.RestartCount -lt 0) {
        throw "RestartCount не може бути від'ємним"
    }
    if ([int]$schedulerSettings.RestartCount -gt 0 -and
        [int]$schedulerSettings.RestartIntervalMinutes -le 0) {
        throw "RestartIntervalMinutes повинен бути більшим за 0"
    }

    Test-TaskName -TaskName $schedulerSettings.Backup.TaskName -SettingName "Backup.TaskName"
    Test-TaskName -TaskName $schedulerSettings.Maintenance.TaskName -SettingName "Maintenance.TaskName"
    Test-TaskName -TaskName $schedulerSettings.Health.TaskName -SettingName "Health.TaskName"
    Test-TaskName -TaskName $schedulerSettings.Recovery.TaskName -SettingName "Recovery.TaskName"
    Test-TaskName -TaskName $schedulerSettings.BAZASync.TaskName -SettingName "BAZASync.TaskName"
    Test-TaskName -TaskName $schedulerSettings.RestoreVerify.TaskName -SettingName "RestoreVerify.TaskName"
    # BackupCatchUp може бути відсутнім у legacy-конфігурації — тоді
    # завдання просто не реєструється.
    $backupCatchUpSettings = Get-BRAVOBackupCatchUpTaskSettings
    if ($null -ne $backupCatchUpSettings) {
        Test-TaskName -TaskName $backupCatchUpSettings.TaskName -SettingName "BackupCatchUp.TaskName"
    }
    $serviceRecoverySettings = Get-BRAVOServiceRecoveryTaskSettings
    if ($null -ne $serviceRecoverySettings) {
        Test-TaskName -TaskName $serviceRecoverySettings.TaskName -SettingName "ServiceRecovery.TaskName"
    }
    $operationsHeartbeatSettings = Get-BRAVOOperationsHeartbeatTaskSettings
    if ($null -ne $operationsHeartbeatSettings) {
        Test-TaskName -TaskName $operationsHeartbeatSettings.TaskName -SettingName "OperationsHeartbeat.TaskName"
    }
    $bhubReportSettings = Get-BRAVOBHubReportTaskSettings
    if ($null -ne $bhubReportSettings) {
        Test-TaskName -TaskName $bhubReportSettings.TaskName -SettingName "BHubReport.TaskName"
    }
    $taskNames = @(
        [string]$schedulerSettings.Backup.TaskName,
        [string]$schedulerSettings.Maintenance.TaskName,
        [string]$schedulerSettings.Health.TaskName,
        [string]$schedulerSettings.Recovery.TaskName,
        [string]$schedulerSettings.BAZASync.TaskName,
        [string]$schedulerSettings.RestoreVerify.TaskName
    )
    if ($null -ne $backupCatchUpSettings) {
        $taskNames += [string]$backupCatchUpSettings.TaskName
    }
    if ($null -ne $serviceRecoverySettings) {
        $taskNames += [string]$serviceRecoverySettings.TaskName
    }
    if ($null -ne $operationsHeartbeatSettings) {
        $taskNames += [string]$operationsHeartbeatSettings.TaskName
    }
    if ($null -ne $bhubReportSettings) {
        $taskNames += [string]$bhubReportSettings.TaskName
    }
    if (@($taskNames | Select-Object -Unique).Count -ne $taskNames.Count) {
        throw "Імена Backup, Maintenance, Health, Recovery, BAZASync, RestoreVerify, BackupCatchUp, ServiceRecovery, OperationsHeartbeat і BHubReport завдань повинні відрізнятися"
    }

    foreach ($taskSettings in @(
        $schedulerSettings.Backup,
        $schedulerSettings.Maintenance,
        $schedulerSettings.Health,
        $schedulerSettings.Recovery,
        $schedulerSettings.BAZASync,
        $schedulerSettings.RestoreVerify,
        $backupCatchUpSettings,
        $serviceRecoverySettings,
        $operationsHeartbeatSettings,
        $bhubReportSettings
    )) {
        if ($null -eq $taskSettings) { continue }
        if ($taskSettings.Enabled -and -not (Test-Path -Path $taskSettings.ScriptPath -PathType Leaf)) {
            throw "Скрипт завдання не знайдено: $($taskSettings.ScriptPath)"
        }
        if ($taskSettings.Enabled -and [double]$taskSettings.ExecutionTimeLimitHours -le 0) {
            throw "ExecutionTimeLimitHours повинен бути більшим за 0"
        }
    }
    if ($schedulerSettings.Backup.Enabled) {
        [void](ConvertTo-ScheduleTime -Value $schedulerSettings.Backup.DailyAt -SettingName "Backup.DailyAt")
    }
    if ($schedulerSettings.Maintenance.Enabled) {
        [void](ConvertTo-ScheduleTime -Value $schedulerSettings.Maintenance.DailyAt -SettingName "Maintenance.DailyAt")
    }
    if ($schedulerSettings.Health.Enabled) {
        [void](ConvertTo-ScheduleTime -Value $schedulerSettings.Health.StartAt -SettingName "Health.StartAt")
        if ([int]$schedulerSettings.Health.RepeatEveryMinutes -lt 1 -or
            [int]$schedulerSettings.Health.RepeatEveryMinutes -gt 1440) {
            throw "Health.RepeatEveryMinutes повинен бути в межах від 1 до 1440"
        }
    }
    if ($schedulerSettings.BAZASync.Enabled) {
        [void](ConvertTo-ScheduleTime `
            -Value $schedulerSettings.BAZASync.StartAt `
            -SettingName "BAZASync.StartAt")
        if ([int]$schedulerSettings.BAZASync.RepeatEveryHours -lt 1 -or
            [int]$schedulerSettings.BAZASync.RepeatEveryHours -gt 24) {
            throw "BAZASync.RepeatEveryHours повинен бути в межах від 1 до 24"
        }
    }
    if ($schedulerSettings.Recovery.Enabled -and
        [int]$schedulerSettings.Recovery.StartupDelayMinutes -lt 0) {
        throw "Recovery.StartupDelayMinutes не може бути від'ємним"
    }
    if ($null -ne $backupCatchUpSettings -and $backupCatchUpSettings.Enabled -and
        ([int]$backupCatchUpSettings.StartupDelayMinutes -lt 0 -or
         [int]$backupCatchUpSettings.StartupDelayMinutes -gt 120)) {
        throw "BackupCatchUp.StartupDelayMinutes повинен бути в межах від 0 до 120"
    }
    if ($schedulerSettings.RestoreVerify.Enabled) {
        [void](ConvertTo-ScheduleTime `
            -Value $schedulerSettings.RestoreVerify.At `
            -SettingName "RestoreVerify.At")
        # Канонічний конвертер (BRAVO.System) кидає на невідомій назві дня —
        # невалідний розклад ловиться тут, а не під час створення тригера.
        [void](ConvertTo-BRAVODaysOfWeekMask -DayOfWeek ([string]$schedulerSettings.RestoreVerify.WeeklyOn))
    }

    # P1 (safety-review): BRAVO_MAINTENANCE/BRAVO_RESTORE_RECOVERY реально
    # керують службою й ротацією системних журналів — якщо вони увімкнені, а
    # effectiveLimsRoot/systemLogRoot не резолвляться, реєстрація завдання
    # гарантовано створює завдання, приречене на негайний exit 30 при
    # КОЖНОМУ запуску (BRAVO_MAINTENANCE.ps1 має власну guard-перевірку
    # одразу після Import-BravoConfiguration). BRAVO_SETUP вже захищений
    # своїм першим DryRun-preflight (той самий Get-BRAVOTaskRootReadinessResults),
    # але цей скрипт можна викликати напряму, в обхід Setup — тому перевірка
    # МАЄ стояти й тут, а не лише в DryRun. Спільна функція (BRAVO.System,
    # уже імпортована вище) — та сама, що BRAVO_DRY_RUN.ps1, щоб правило не
    # розходилось між ними.
    #
    # НЕ throw на BackupRoot тут: BRAVO.config уже безумовно throw-ить на
    # нього під час Import-BravoConfiguration (виконання не дійшло б навіть
    # до цієї функції, якби BackupRoot не резолвився) — дублювати цю
    # перевірку нема сенсу. Backup/Health/BAZASync НЕ вимагають LIMSRoot/
    # SystemLogRoot (service state != backup policy) — їх реєстрація
    # лишається дозволеною незалежно від цих коренів.
    $maintenanceTaskEnabled = [bool]$schedulerSettings.Maintenance.Enabled
    $recoveryTaskEnabled = [bool]$schedulerSettings.Recovery.Enabled
    if ($maintenanceTaskEnabled -or $recoveryTaskEnabled) {
        $taskRootReadiness = Get-BRAVOTaskRootReadinessResults `
            -BackupRootSource ([string]$global:backupRootResult.Source) `
            -BackupRootValue ([string]$global:backupRootPath) `
            -BackupRootReason ([string]$global:backupRootResult.Reason) `
            -LimsRootSource ([string]$global:limsRootResult.Source) `
            -LimsRootValue ([string]$global:effectiveLimsRoot) `
            -LimsRootReason ([string]$global:limsRootResult.Reason) `
            -SystemLogRootSource ([string]$global:systemLogRootResult.Source) `
            -SystemLogRootValue ([string]$global:systemLogRoot) `
            -SystemLogRootReason ([string]$global:systemLogRootResult.Reason) `
            -MaintenanceTaskEnabled $maintenanceTaskEnabled `
            -RecoveryTaskEnabled $recoveryTaskEnabled
        $blockingRootFailures = @(
            $taskRootReadiness | Where-Object {
                $_.Status -eq 'FAIL' -and ($_.Label -like 'LIMSRoot*' -or $_.Label -like 'SystemLogRoot*')
            }
        )
        if ($blockingRootFailures.Count -gt 0) {
            throw (
                "Реєстрацію Maintenance/Recovery заблоковано — обов'язковий корінь не визначено: " +
                (($blockingRootFailures | ForEach-Object { "$($_.Label): $($_.Detail)" }) -join ' | ')
            )
        }
    }

}

# P0 Configuration Foundation: BRAVO.config став опційним основним
# override-шаром — попередні жорсткі "файл мусить існувати" перевірки тут
# (і в Test-SchedulerConfiguration вище, і Resolve-Path, який теж вимагав
# існування) дублювали те саме рішення, яке Import-BravoConfiguration
# тепер приймає коректно сама. schedulerSettings/credentialSettings.
# HelperPath/SetupScriptPath повністю заповнюються canonical дефолтами +
# derivation незалежно від наявності BRAVO.config — Test-SchedulerConfiguration
# і далі валідно перевіряє РЕАЛЬНІ шляхи runtime-ресурсів на диску, лише не
# наявність самого BRAVO.config. $ResolvedConfigPath, вбудований у аргументи
# запланованого завдання (New-BRAVOTaskDefinition), за відсутності
# BRAVO.config дорівнюватиме auto-derived шляху (ConfigRoot\BRAVO.config) —
# той самий шлях, який завантажувач під час майбутнього запуску завдання
# коректно розпізнає як no-config (synthetic) сценарій, а не помилку.
# GetFullPath (а не Resolve-Path) нормалізує шлях без вимоги існування.
$resolvedConfigPath = [System.IO.Path]::GetFullPath($ConfigPath)
try {
    $configRoot = Split-Path -Path $resolvedConfigPath -Parent
    $configurationLoaderPath = Join-Path $bravoScriptDirectory 'BRAVO_CONFIG_LOADER.ps1'
    if (-not (Test-Path -LiteralPath $configurationLoaderPath -PathType Leaf)) {
        throw "Configuration loader not found: $configurationLoaderPath"
    }
    . $configurationLoaderPath
    # Issue #216 (Wave B): production operator entrypoint — не виконує
    # BRAVO.config автоматично лише тому, що він опинився поруч на диску;
    # див. коментар біля $DisallowLegacyPrimaryAutoDetect у
    # BRAVO_CONFIG_LOADER.ps1.
    Import-BravoConfiguration `
        -ConfigRoot $configRoot `
        -ConfigPath $resolvedConfigPath `
        -RuntimeRoot $bravoScriptDirectory `
        -ConfigPathWasExplicit:$configPathWasExplicit `
        -DisallowLegacyPrimaryAutoDetect

    # schedulerSettings.BAZASync (разом із його .Enabled) визначає BRAVO.config
    # через канонічний $bazaSyncEffective (BAZA_APP_SFTP OR BAZA_WWW_SFTP).
    # Installer більше НЕ синтезує цей вузол і не звужує його лише до
    # BAZA_APP_SFTP: інакше валідна пара BAZA_APP_SFTP=$false/BAZA_WWW_SFTP=$true
    # мовчки лишала б BAZA_WWW без запланованої синхронізації, а Diagnose (який
    # читає config напряму) не бачив би BAZASync взагалі.

    # Розклад є єдиним джерелом правди у BRAVO.config. Інсталятор не має
    # непомітно змінювати періодичність health-check під час реєстрації задач.

    Initialize-BRAVOConsole
    Initialize-BRAVOProgress -Enabled $false
    Write-BRAVOHeader `
        -Title ("BRAVO Tasks Setup {0}" -f $global:ScriptVersion) `
        -Institution ([string]$bravoSettings.InstitutionName) `
        -InstitutionCode ([string]$bravoSettings.InstitutionCode) `
        -Mode $(if ($ValidateOnly) { 'VALIDATE' } else { 'INSTALL' })
    $script:BRAVOTasksInstallStepTotal = 5
    $script:BRAVOTasksInstallStepCurrent = 0
    function Write-BRAVOTasksInstallStep {
        param(
            [Parameter(Mandatory = $true)][string]$Name,
            [ValidateSet('OK', 'SKIPPED', 'WARNING', 'ERROR')][string]$Status = 'OK',
            [string]$Details
        )
        $script:BRAVOTasksInstallStepCurrent++
        Write-BRAVOStepResult `
            -Current $script:BRAVOTasksInstallStepCurrent `
            -Total $script:BRAVOTasksInstallStepTotal `
            -Name $Name `
            -Status $Status
        if (-not [string]::IsNullOrWhiteSpace($Details)) {
            if ($Status -eq 'SKIPPED') {
                Write-BRAVOSkipReason -Reason $Details
            } elseif ($Status -in @('WARNING', 'ERROR')) {
                Write-BRAVOOperatorReason -Reason $Details
            } else {
                Write-BRAVOStepDetail -Message $Details
            }
        }
    }

    $taskPath = ConvertTo-BRAVOTaskPath -TaskPath $schedulerSettings.TaskPath
    Test-SchedulerConfiguration -ResolvedConfigPath $resolvedConfigPath
    $taskService = New-Object -ComObject "Schedule.Service"
    $taskService.Connect()
} catch {
    Write-Error "Помилка конфігурації планувальника: $($_.Exception.Message)"
    Complete-BRAVOHelperLog -ExitCode 1
}

if (-not $ValidateOnly -and -not (Test-IsAdministrator)) {
    Write-Host "Потрібні права адміністратора. Відкривається запит UAC..." -ForegroundColor Yellow
    # P0 Configuration Foundation (PR C, Секція 6): зберігаємо operator
    # intent при UAC relaunch — AUTO (оператор НЕ передав -ConfigPath) не
    # повинен ставати EXPLICIT лише тому, що elevated-процес отримує
    # передані аргументи. Без цього no-config-інсталяція втратила б
    # AUTO-намір одразу після першого UAC-запиту.
    $elevationArguments = "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`""
    if ($configPathWasExplicit) {
        $elevationArguments += " -ConfigPath `"$resolvedConfigPath`""
    }
    try {
        $elevatedProcess = Start-Process `
            -FilePath $schedulerSettings.PowerShellExecutable `
            -ArgumentList $elevationArguments `
            -Verb RunAs `
            -Wait `
            -PassThru `
            -WindowStyle Normal
        Complete-BRAVOHelperLog -ExitCode $elevatedProcess.ExitCode
    } catch {
        Write-Error "Не вдалося отримати права адміністратора: $($_.Exception.Message)"
        Complete-BRAVOHelperLog -ExitCode 1
    }
}

try {
    Write-Host "API планувальника: Task Scheduler 2.0 COM (Windows 7+); доступні сучасні API: $($BRAVOCompatibility.TaskSchedulerProvider)" -ForegroundColor DarkGray
    $taskPlans = @(
        [pscustomobject]@{ Type = "Backup"; Settings = $schedulerSettings.Backup },
        [pscustomobject]@{ Type = "Maintenance"; Settings = $schedulerSettings.Maintenance },
        [pscustomobject]@{ Type = "Health"; Settings = $schedulerSettings.Health },
        [pscustomobject]@{ Type = "Recovery"; Settings = $schedulerSettings.Recovery },
        [pscustomobject]@{ Type = "BAZASync"; Settings = $schedulerSettings.BAZASync },
        [pscustomobject]@{ Type = "RestoreVerify"; Settings = $schedulerSettings.RestoreVerify }
    )
    $backupCatchUpSettings = Get-BRAVOBackupCatchUpTaskSettings
    if ($null -ne $backupCatchUpSettings) {
        $taskPlans += [pscustomobject]@{ Type = "BackupCatchUp"; Settings = $backupCatchUpSettings }
    }
    $serviceRecoverySettings = Get-BRAVOServiceRecoveryTaskSettings
    if ($null -ne $serviceRecoverySettings) {
        $taskPlans += [pscustomobject]@{ Type = "ServiceRecovery"; Settings = $serviceRecoverySettings }
    }
    $operationsHeartbeatSettings = Get-BRAVOOperationsHeartbeatTaskSettings
    if ($null -ne $operationsHeartbeatSettings) {
        $taskPlans += [pscustomobject]@{ Type = "OperationsHeartbeat"; Settings = $operationsHeartbeatSettings }
    }
    $bhubReportSettings = Get-BRAVOBHubReportTaskSettings
    if ($null -ne $bhubReportSettings) {
        $taskPlans += [pscustomobject]@{ Type = "BHubReport"; Settings = $bhubReportSettings }
    }

    $requireProtectedRuntime = (
        $schedulerSettings.Contains("RequireProtectedRuntime") -and
        [System.Convert]::ToBoolean($schedulerSettings.RequireProtectedRuntime)
    )
    # ACL hardening застосовується до RuntimeRoot (каталог, який SYSTEM
    # виконує), а не до каталогу конфігурації. Раніше тут стояло
    # Split-Path $resolvedConfigPath, тому при -ConfigPath з іншого каталогу
    # захищався б не той каталог.
    $runtimeRoot = [string]$global:runtimeRoot
    if ($requireProtectedRuntime) {
        $profileRoot = [IO.Path]::GetFullPath(
            [Environment]::GetFolderPath("UserProfile")
        ).TrimEnd("\") + "\"
        if (($runtimeRoot.TrimEnd("\") + "\").StartsWith(
                $profileRoot,
                [StringComparison]::OrdinalIgnoreCase
            )) {
            $unsafeRuntimeMessage = (
                "SYSTEM runtime розташований у профілі користувача: " +
                "$runtimeRoot. Фактична інсталяція буде відхилена; " +
                "перенесіть комплект до C:\Program Files\BRAVO-Toolkit."
            )
            if ($ValidateOnly) {
                Write-Warning $unsafeRuntimeMessage
            } else {
                throw $unsafeRuntimeMessage
            }
        }
        # #482: фактичну відмову через reparse point дає Set-BRAVOProtectedRuntimeAcl,
        # який під -ValidateOnly не виконується; без цього попередження гейти
        # Install/Update-BRAVOServer (-ValidateOnly) пройшли б, а крок Scheduler
        # оновлення впав би й запустив відкат.
        if ($ValidateOnly) {
            $reparseRuntimeMessage = Get-BRAVORuntimeRootReparseWarning -RuntimeRoot $runtimeRoot
            if ($reparseRuntimeMessage -ne '') { Write-Warning $reparseRuntimeMessage }
        }
    }
    if ($ValidateOnly) {
        if ($requireProtectedRuntime) {
            Write-BRAVOTasksInstallStep -Name 'Захист runtime ACL' -Status SKIPPED -Details "лише перевірка: $runtimeRoot"
        } else {
            Write-BRAVOTasksInstallStep -Name 'Захист runtime ACL' -Status SKIPPED -Details 'лише перевірка'
        }
        Write-BRAVOTasksInstallStep -Name 'Захист LOGS/TEMP/State ACL' -Status SKIPPED -Details 'лише перевірка'
        Write-BRAVOTasksInstallStep -Name 'Task Scheduler Operational log' -Status SKIPPED -Details 'лише перевірка'
    } else {
        # B7 / P3a: обліковий запис завдань резолвиться ДО будь-якої зміни ACL;
        # якщо RunAsUser заданий, але SID не визначено — throw (інакше ACE
        # Modify мовчки пропустився б і завдання втратили б доступ до даних).
        $dataDirectoryModifySids = @()
        if (-not [string]::IsNullOrWhiteSpace([string]$schedulerSettings.RunAsUser)) {
            $runAsSid = ConvertTo-BRAVOAccountSidValue -AccountName ([string]$schedulerSettings.RunAsUser)
            if ([string]::IsNullOrWhiteSpace([string]$runAsSid)) {
                throw (
                    "Не вдалося визначити SID облікового запису завдань '$($schedulerSettings.RunAsUser)'; " +
                    "ACL LOGS/TEMP/State не змінено. Перевірте RunAsUser у BRAVO.config."
                )
            }
            $dataDirectoryModifySids += [string]$runAsSid
        }
        if ($requireProtectedRuntime) {
            Set-BRAVOProtectedRuntimeAcl -RuntimeRoot $runtimeRoot
            Write-BRAVOTasksInstallStep -Name 'Захист runtime ACL' -Status OK
        } else {
            Write-BRAVOTasksInstallStep -Name 'Захист runtime ACL' -Status WARNING -Details 'RequireProtectedRuntime=false: SYSTEM виконуватиме файли без автоматичного hardening ACL.'
        }
        # F6: LOGS/TEMP/State закриваються від BUILTIN\Users ПІСЛЯ рекурсивного
        # ACL runtime-кореня (інакше той знову додав би Users ACE дочірнім
        # елементам). Не залежить від RequireProtectedRuntime: журнали й
        # lock-файли не мають читатися звичайними користувачами в жодному
        # режимі. Обліковий запис завдань (не SYSTEM) отримує Modify.
        foreach ($protectedDataDirectory in @(
                [string]$global:runtimeLogRoot,
                (Join-Path $runtimeRoot 'TEMP'),
                [string]$global:stateRoot
            )) {
            # BoundaryRoot: перевірка reparse point/власника йде від каталогу
            # даних вгору до RuntimeRoot (LOGS/TEMP) або %ProgramData% (State).
            $dataDirectoryBoundary = if (
                ([System.IO.Path]::GetFullPath($protectedDataDirectory).TrimEnd('\') + '\').StartsWith(
                    ([System.IO.Path]::GetFullPath($runtimeRoot).TrimEnd('\') + '\'),
                    [StringComparison]::OrdinalIgnoreCase)
            ) { $runtimeRoot } else { [Environment]::GetFolderPath('CommonApplicationData') }
            Set-BRAVOProtectedDataDirectoryAcl -Path $protectedDataDirectory -ModifySid $dataDirectoryModifySids -BoundaryRoot $dataDirectoryBoundary
        }
        Write-BRAVOTasksInstallStep -Name 'Захист LOGS/TEMP/State ACL' -Status OK
        Enable-BRAVOTaskSchedulerOperationalLog
        Write-BRAVOTasksInstallStep -Name 'Task Scheduler Operational log' -Status OK
    }

    # Start type керованих служб — частина профілю Restore.BootRestoreMode
    # (BRAVO.config): HoldServices -> Automatic (Delayed Start), щоб
    # Recovery-boot-завдання встигло виконати пропущену реставрацію до
    # старту служб; None -> повернення звичайного Automatic лише зі стану
    # delayed-auto. Канонічна реалізація — BRAVO.System
    # (Set-BRAVOBootRestoreServiceStartType); Manual/Disabled не чіпаються.
    $bootRestoreHoldServices = ([string]$maintenanceSettings.Restore.BootRestoreMode -eq 'HoldServices')
    $discoveryVariableForLog = Get-Variable -Name bravoDiscoveryResult -Scope Global -ErrorAction SilentlyContinue
    $bootRestoreServiceNames = @(Get-BRAVOBootRestoreServiceNames `
        -ServicesSettings $maintenanceSettings.Services `
        -DiscoveryResult $(if ($null -ne $discoveryVariableForLog) { $discoveryVariableForLog.Value }) `
        -HoldServices $bootRestoreHoldServices)
    $startTypeResults = Set-BRAVOBootRestoreServiceStartType `
        -ServiceNames $bootRestoreServiceNames `
        -HoldServices $bootRestoreHoldServices `
        -ValidateOnly:$ValidateOnly
    $startTypeFailures = @($startTypeResults | Where-Object { -not $_.Success })
    $startTypeChanges = @($startTypeResults | Where-Object { $_.Action -in @('SetDelayedAuto', 'SetAuto') })
    $startTypeDetailsText = ($startTypeResults | ForEach-Object {
        $delayedText = if ($_.DelayedAutoStart) { 'delayed-auto' } else { [string]$_.StartType }
        "{0}: {1} ({2})" -f $_.Name, $delayedText, $_.Action
    }) -join '; '
    if ($ValidateOnly) {
        Write-BRAVOTasksInstallStep -Name 'Start type служб (BootRestoreMode)' -Status SKIPPED -Details "лише перевірка: $startTypeDetailsText"
    } elseif ($startTypeFailures.Count -gt 0) {
        # Невдала зміна start type ламає гарантію «клієнти не зайдуть до
        # реставрації» у HoldServices-профілі — це помилка інсталяції.
        throw "Не вдалося змінити start type служб: $(($startTypeFailures | ForEach-Object { "$($_.Name): $($_.Details)" }) -join '; ')"
    } elseif ($startTypeChanges.Count -gt 0) {
        Write-BRAVOTasksInstallStep -Name 'Start type служб (BootRestoreMode)' -Status OK -Details $startTypeDetailsText
    } else {
        Write-BRAVOTasksInstallStep -Name 'Start type служб (BootRestoreMode)' -Status OK -Details "змін не потрібно: $startTypeDetailsText"
    }
    # #314 FR-4: тип запуску ВСІХ трьох керованих служб (і BRAVO Web) — у
    # журнал інсталятора: задача BRAVO_SERVICE_RECOVERY відновлює кожну з них,
    # крім Disabled, тож саме цей рядок показує, що буде підніматися.
    $managedServiceNamesForLog = @(Get-BRAVOServiceRecoveryManagedServiceNames `
        -ServicesSettings $maintenanceSettings.Services `
        -DiscoveryResult $(if ($null -ne $discoveryVariableForLog) { $discoveryVariableForLog.Value }))
    $managedServiceStartModeText = try {
        Get-BRAVOManagedServiceStartModeSummary -ServiceNames $managedServiceNamesForLog
    } catch {
        "не вдалося прочитати: $($_.Exception.Message)"
    }
    Write-Host (
        "Тип запуску керованих служб (автоматичне відновлення не чіпає лише Disabled): " +
        $managedServiceStartModeText
    ) -ForegroundColor DarkGray
    # #314: штатну зупинку служби (подія 7036) задача BRAVO_SERVICE_RECOVERY
    # підхоплює за відображуваними іменами, прочитаними тут; без імені —
    # лише 15-хвилинний тик. Diagnose звіряє фільтр з поточними іменами.
    $serviceRecoveryStopEventFilter = Get-BRAVOServiceRecoveryStopEventFilter -ServiceNames $managedServiceNamesForLog
    foreach ($serviceRecoveryStopEventWarning in @($serviceRecoveryStopEventFilter.Warnings)) {
        Write-Host "[WARNING] Фільтр події 7036 задачі відновлення служб: $serviceRecoveryStopEventWarning" -ForegroundColor Yellow
    }
    Write-Host (
        "Фільтр події 7036 (штатна зупинка) задачі відновлення служб: " +
        $(if (@($serviceRecoveryStopEventFilter.DisplayNames).Count -gt 0) { @($serviceRecoveryStopEventFilter.DisplayNames) -join '; ' } else { 'немає служб — зупинку підхопить 15-хвилинний тик' })
    ) -ForegroundColor DarkGray

    $taskFolder = Get-BRAVOScheduledTaskFolder -TaskService $taskService -TaskPath $taskPath
    if (-not $ValidateOnly -and @($taskPlans | Where-Object { $_.Settings.Enabled }).Count -gt 0) {
        $taskFolder = Ensure-ScheduledTaskFolder -TaskService $taskService -TaskPath $taskPath
    }

    # Банер-перед-циклом (той самий патерн, що Setup для дочірніх процесів):
    # кожен запис завдання друкує власний "[ПЕРЕВІРКА]"/"встановлено" рядок
    # усередині цього кроку, тому "OK" з'являється ПІСЛЯ них, а не ковтає їх.
    $script:BRAVOTasksInstallStepCurrent++
    Write-Host ("[{0}/{1}] Створення завдань" -f $script:BRAVOTasksInstallStepCurrent, $script:BRAVOTasksInstallStepTotal) -ForegroundColor Cyan
    $taskSummaries = New-Object System.Collections.Generic.List[object]
    foreach ($taskPlan in $taskPlans) {
        $taskSettings = $taskPlan.Settings
        $taskName = [string]$taskSettings.TaskName
        $existingTaskBeforeChange = Get-BRAVORegisteredTask `
            -TaskFolder $taskFolder `
            -TaskName $taskName
        if (-not $ValidateOnly) {
            [void]$rollbackRecords.Add([pscustomobject]@{
                TaskName = $taskName
                Existed = $null -ne $existingTaskBeforeChange
                Xml = if ($null -ne $existingTaskBeforeChange) {
                    [string]$existingTaskBeforeChange.Xml
                } else {
                    $null
                }
                Enabled = if ($null -ne $existingTaskBeforeChange) {
                    [bool]$existingTaskBeforeChange.Enabled
                } else {
                    $false
                }
            })
        }

        if (-not $taskSettings.Enabled) {
            $existingTask = $existingTaskBeforeChange
            if ($existingTask) {
                if ($ValidateOnly) {
                    Write-Host "[ПЕРЕВІРКА] Завдання буде вимкнено: $taskPath$taskName" -ForegroundColor Yellow
                } else {
                    $existingTask.Enabled = $false
                    Write-Host "Завдання вимкнено: $taskPath$taskName" -ForegroundColor Yellow
                }
                $taskSummaries.Add([pscustomobject]@{
                    Name = $taskName
                    Status = if ($ValidateOnly) { 'БУДЕ ВИМКНЕНО' } else { 'DISABLED' }
                    Account = $null
                    NextRun = $null
                })
            } else {
                Write-Host "Завдання вимкнено в конфігурації: $taskPath$taskName" -ForegroundColor DarkGray
            }
            continue
        }

        $definition = New-BRAVOTaskDefinition `
            -TaskService $taskService `
            -TaskSettings $taskSettings `
            -TaskType $taskPlan.Type `
            -ResolvedConfigPath $resolvedConfigPath `
            -ConfigPathWasExplicit $configPathWasExplicit `
            -ServiceRecoveryStopEventDisplayNames @($serviceRecoveryStopEventFilter.DisplayNames)

        if ($ValidateOnly) {
            $scheduleText = if ($taskPlan.Type -eq "Backup" -or $taskPlan.Type -eq "Maintenance") {
                "щодня о $($taskSettings.DailyAt)"
            } elseif ($taskPlan.Type -eq "Recovery") {
                "після старту сервера (затримка $($taskSettings.StartupDelayMinutes) хв.; профіль робочого часу)"
            } elseif ($taskPlan.Type -eq "BackupCatchUp") {
                "після старту сервера (затримка $($taskSettings.StartupDelayMinutes) хв.), лише якщо нічну копію пропущено"
            } elseif ($taskPlan.Type -eq "ServiceRecovery") {
                "за подією падіння служби (затримка 1 хв.), після старту сервера (затримка 5 хв.) і кожні 15 хв."
            } elseif ($taskPlan.Type -eq "BAZASync" -or $taskPlan.Type -eq "BHubReport") {
                "кожні $($taskSettings.RepeatEveryHours) год., починаючи з $($taskSettings.StartAt)"
            } elseif ($taskPlan.Type -eq "RestoreVerify") {
                "щотижня ($($taskSettings.WeeklyOn)) о $($taskSettings.At)"
            } else {
                if (([int]$taskSettings.RepeatEveryMinutes % 60) -eq 0) {
                    "кожні $([int]$taskSettings.RepeatEveryMinutes / 60) год., починаючи з $($taskSettings.StartAt)"
                } else {
                    "кожні $($taskSettings.RepeatEveryMinutes) хв., починаючи з $($taskSettings.StartAt)"
                }
            }
            Write-Host "[ПЕРЕВІРКА] $taskPath$taskName — $scheduleText" -ForegroundColor Cyan
            $taskSummaries.Add([pscustomobject]@{
                Name = $taskName
                Status = 'БУДЕ ВСТАНОВЛЕНО'
                Account = [string]$schedulerSettings.RunAsUser
                NextRun = $scheduleText
            })
            continue
        }

        # TASK_CREATE_OR_UPDATE = 6. Пароль не потрібний для InteractiveToken
        # та вбудованих ServiceAccount.
        $registeredTask = $taskFolder.RegisterTaskDefinition(
            $taskName,
            $definition.Definition,
            6,
            $definition.UserId,
            $null,
            $definition.LogonType,
            $null
        )
        $registeredTask = $taskFolder.GetTask($taskName)
        if ($null -eq $registeredTask -or -not $registeredTask.Enabled) {
            throw "Task Scheduler не підтвердив активну реєстрацію '$taskPath$taskName'"
        }
        $actualTaskUser = [string]$registeredTask.Definition.Principal.UserId
        if (-not (Test-BRAVOAccountIdentityEquivalent `
                -ExpectedAccount ([string]$schedulerSettings.RunAsUser) `
                -ActualAccount $actualTaskUser)) {
            $expectedTaskSid = ConvertTo-BRAVOAccountSidValue `
                -AccountName ([string]$schedulerSettings.RunAsUser)
            $actualTaskSid = ConvertTo-BRAVOAccountSidValue `
                -AccountName $actualTaskUser
            throw (
                "Завдання '$taskPath$taskName' зареєстровано для " +
                "'$actualTaskUser' (SID='$actualTaskSid') замість " +
                "'$($schedulerSettings.RunAsUser)' (SID='$expectedTaskSid')"
            )
        }
        Write-Host "Завдання встановлено: $($registeredTask.Path)" -ForegroundColor Green
        $nextRunRaw = try { $registeredTask.NextRunTime } catch { $null }
        $nextRunText = Format-BRAVOInstalledTaskSummaryNextRun `
            -TaskType $taskPlan.Type `
            -TaskSettings $taskSettings `
            -NextRunTime $nextRunRaw
        $taskSummaries.Add([pscustomobject]@{
            Name = $taskName
            Status = if ($null -eq $existingTaskBeforeChange) { 'INSTALLED' } else { 'UPDATED' }
            Account = $actualTaskUser
            NextRun = $nextRunText
        })
    }

    $installationCommitted = $true

    if (-not $ValidateOnly -and
        $schedulerSettings.LegacyTaskPath -and $schedulerSettings.LegacyTaskNames) {
        $legacyTaskPath = ConvertTo-BRAVOTaskPath -TaskPath ([string]$schedulerSettings.LegacyTaskPath)
        $legacyFolder = Get-BRAVOScheduledTaskFolder `
            -TaskService $taskService `
            -TaskPath $legacyTaskPath
        foreach ($legacyTaskName in @($schedulerSettings.LegacyTaskNames)) {
            $legacyTask = Get-BRAVORegisteredTask `
                -TaskFolder $legacyFolder `
                -TaskName ([string]$legacyTaskName)
            if (-not $legacyTask) {
                continue
            }
            if ([int]$legacyTask.State -eq 4) {
                Write-Host "Старе завдання зараз виконується і залишене без змін: $legacyTaskPath$legacyTaskName" -ForegroundColor Yellow
                continue
            }
            try {
                $legacyFolder.DeleteTask([string]$legacyTaskName, 0)
                Write-Host "Старе завдання видалено після міграції: $legacyTaskPath$legacyTaskName" -ForegroundColor Yellow
            } catch {
                Write-Warning "Нове завдання вже встановлено, але старе '$legacyTaskPath$legacyTaskName' не видалено: $($_.Exception.Message)"
            }
        }
    }
    Write-BRAVOTasksInstallStep -Name 'Перевірка конфігурації' -Status OK -Details $(
        if ($ValidateOnly) { 'Конфігурація планувальника коректна. Системні зміни не виконувалися.' }
        else { 'Налаштування планувальника BRAVO завершено.' }
    )

    if ($taskSummaries.Count -gt 0) {
        Write-BRAVOResultBlankLine
        Write-Host 'Завдання:'
        foreach ($taskSummary in $taskSummaries) {
            Write-BRAVOResultBlankLine
            Write-Host ("  {0}" -f $taskSummary.Name)
            $taskStatusColor = switch ($taskSummary.Status) {
                { $_ -in @('INSTALLED', 'UPDATED') } { [ConsoleColor]::Green }
                'БУДЕ ВСТАНОВЛЕНО' { [ConsoleColor]::Cyan }
                default { [ConsoleColor]::Yellow }
            }
            Write-Host '    Статус:       ' -NoNewline
            Write-Host $taskSummary.Status -ForegroundColor $taskStatusColor
            if (-not [string]::IsNullOrWhiteSpace($taskSummary.Account)) {
                Write-Host ("    Обліковий:    {0}" -f $taskSummary.Account)
            }
            if (-not [string]::IsNullOrWhiteSpace($taskSummary.NextRun)) {
                Write-Host ("    Наступний:    {0}" -f $taskSummary.NextRun)
            }
        }
    }

    $installedCount = @($taskSummaries | Where-Object { $_.Status -eq 'INSTALLED' }).Count
    $updatedCount = @($taskSummaries | Where-Object { $_.Status -eq 'UPDATED' }).Count
    $plannedCount = @($taskSummaries | Where-Object { $_.Status -in @('БУДЕ ВСТАНОВЛЕНО', 'БУДЕ ВИМКНЕНО') }).Count

    Write-BRAVOResultBlankLine
    Write-BRAVOSeparator
    Write-Host ' РЕЗУЛЬТАТ'
    Write-BRAVOSeparator
    Write-BRAVOResultField -Label 'Статус' -Value 'УСПІШНО' -Color ([ConsoleColor]::Green)
    if ($ValidateOnly) {
        Write-BRAVOResultField -Label 'Заплановано' -Value ([string]$plannedCount)
    } else {
        Write-BRAVOResultField -Label 'Встановлено' -Value ([string]$installedCount)
        Write-BRAVOResultField -Label 'Оновлено' -Value ([string]$updatedCount)
        Write-BRAVOResultField -Label 'Помилок' -Value '0'
    }
    Write-BRAVOSeparator
    Complete-BRAVOHelperLog -ExitCode 0
} catch {
    if (-not $ValidateOnly -and
        -not $installationCommitted -and
        $null -ne $taskFolder -and
        $rollbackRecords.Count -gt 0) {
        Write-Warning "Помилка інсталяції; відновлення попередніх визначень завдань..."
        $recordsToRestore = @($rollbackRecords)
        [array]::Reverse($recordsToRestore)
        foreach ($record in $recordsToRestore) {
            try {
                if ($record.Existed) {
                    $restoredTask = $taskFolder.RegisterTask(
                        [string]$record.TaskName,
                        [string]$record.Xml,
                        6,
                        $null,
                        $null,
                        0,
                        $null
                    )
                    $restoredTask.Enabled = [bool]$record.Enabled
                } else {
                    $newTask = Get-BRAVORegisteredTask `
                        -TaskFolder $taskFolder `
                        -TaskName ([string]$record.TaskName)
                    if ($null -ne $newTask) {
                        $taskFolder.DeleteTask([string]$record.TaskName, 0)
                    }
                }
            } catch {
                Write-Warning "Rollback '$($record.TaskName)' не завершено: $($_.Exception.Message)"
            }
        }
    }
    Write-BRAVOResultBlankLine
    Write-BRAVOSeparator
    Write-Host ' РЕЗУЛЬТАТ'
    Write-BRAVOSeparator
    Write-BRAVOResultField -Label 'Статус' -Value 'ПОМИЛКА' -Color ([ConsoleColor]::Red)
    Write-BRAVOResultField -Label 'Причина' -Value $_.Exception.Message
    Write-BRAVOSeparator
    Write-Error "Не вдалося налаштувати завдання: $($_.Exception.Message)"
    Complete-BRAVOHelperLog -ExitCode 1
}
