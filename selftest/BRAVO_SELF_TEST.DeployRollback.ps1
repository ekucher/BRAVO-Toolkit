# Домен-фрагмент self-test: DeployRollback (deploy\: права копії комплекту, з якої
# Update-BRAVOServer.ps1 робить відкат і відновлення перерваного оновлення).
# Dot-sourced з кореневого BRAVO_SELF_TEST.ps1 - НЕ запускається напряму.
# Успадковує $root, Test-BRAVOCondition.
#
# Оновлювач запускається СПРАВЖНІЙ і цілком, окремим powershell.exe, з власними
# підключеннями, але лише проти тимчасового каталогу: фейкові комплекти й cmdlet-и
# Планувальника (стан у tasks.json), підмінений шлях позначки. Мережі немає: завжди
# -ZipPath. Приватний staging вимагає піднятих прав, тож без них сценарії позначено
# обмеженням середовища.

& {
    $drDeploy = Join-Path $root 'deploy'
    $drUpdaterPath = Join-Path $drDeploy 'Update-BRAVOServer.ps1'
    $drElevated = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
        [Security.Principal.WindowsBuiltInRole]::Administrator)

    # Кожна функція deploy\, яку викликає виконавець, є у файлах, які він сам підключає
    # без умов: підключення в самому тесті приховало б їх нестачу.
    & {
        $parse = { param([string]$Path) [Management.Automation.Language.Parser]::ParseFile($Path, [ref]$null, [ref]$null) }
        $all = { param($Tree, [string]$Type) @($Tree.FindAll({ param($n) $n.GetType().Name -eq $Type }, $true)) }
        $problems = @(foreach ($script in @($drUpdaterPath, (Join-Path $drDeploy 'Install-BRAVOServer.ps1'))) {
                $leaf = Split-Path -Leaf $script
                $trees = @{ $leaf = (& $parse $script) }
                foreach ($text in (& $all $trees[$leaf] 'StringConstantExpressionAst')) {
                    if ($text.Value -notmatch '^BRAVO\.Deploy\.\w+\.ps1$') { continue }
                    $node = $text.Parent
                    while ($null -ne $node -and @('IfStatementAst', 'FunctionDefinitionAst') -notcontains $node.GetType().Name) { $node = $node.Parent }
                    if ($null -eq $node) { $trees[$text.Value] = (& $parse (Join-Path $drDeploy $text.Value)) }
                }
                if ($trees.Count -lt 4) { $leaf + ': підключень ' + ($trees.Count - 1) }
                $known = @(foreach ($tree in $trees.Values) { & $all $tree 'FunctionDefinitionAst' | ForEach-Object { $_.Name } })
                foreach ($name in $trees.Keys) { foreach ($call in (& $all $trees[$name] 'CommandAst')) {
                        if ($call.GetCommandName() -match 'BRAVODeploy' -and $known -notcontains $call.GetCommandName()) {
                            $leaf + ' -> ' + $name + ':' + $call.Extent.StartLineNumber + ' ' + $call.GetCommandName() } } }
            })
        Test-BRAVOCondition -Condition ($problems.Count -eq 0) -Name 'DeployRollback/EveryCalledHelperIsLoaded' `
            -Failure ('виклики функцій, яких немає в підключених файлах: ' + ($problems -join '; '))
    }

    if (-not $drElevated) {
        Test-BRAVOCondition -Condition $false -Name 'DeployRollback/UpdaterEndToEnd' `
            -EnvironmentLimitation 'приватний staging оновлювача створюється лише з правами адміністратора' `
            -Failure 'наскрізні сценарії відкату не виконувались: потрібен елевований процес'
        return
    }

    . (Join-Path $drDeploy 'BRAVO.Deploy.Staging.ps1')
    $drUtf8 = New-Object Text.UTF8Encoding($false)
    $drUtf8Bom = New-Object Text.UTF8Encoding($true)
    $drPowerShell = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $drInherit = 'ContainerInherit, ObjectInherit'
    $drLeftovers = New-Object 'System.Collections.Generic.List[string]'
    # Не %TEMP%: права профілю на різних машинах різні, а тут батьківські каталоги захищені.
    # На деяких машинах (образи CI) і %SystemRoot%\Temp може замінити будь-який користувач.
    $drBase = @((Get-BRAVODeployPrivateDirectoryBase), $env:ProgramFiles) |
        Where-Object { -not (Get-BRAVODeployDirectoryProblem -Path (Join-Path $_ 'bravo_dr') -ParentOnly) } | Select-Object -First 1
    if (-not $drBase) { throw 'немає каталогу, який може замінити лише адміністратор: сценарії відкату не виконувались' }
    $drBox = Join-Path $drBase ('bravo_dr_' + [guid]::NewGuid().ToString('N'))
    New-BRAVODeployPrivateDirectory -Path $drBox

    function Write-DrFile { param([string]$Path, [string]$Text)
        [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($Path))
        [IO.File]::WriteAllText($Path, $Text, $(if ($Path -match '\.ps1$') { $drUtf8Bom } else { $drUtf8 }))
    }
    function Get-DrTreeText { param([string]$Path)
        return (@(Get-ChildItem -LiteralPath $Path -Recurse -File -Force | Sort-Object FullName | ForEach-Object {
                    $_.FullName.Substring($Path.Length) + '=' + (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash }) -join "`n")
    }
    $drSet = { param([string]$Path, [string]$Rights, [string]$Inheritance = 'None', [string]$Propagation = 'None', [string]$Sid = 'S-1-5-32-545')
        $acl = Get-Acl -LiteralPath $Path
        $acl.AddAccessRule((New-Object Security.AccessControl.FileSystemAccessRule((New-Object Security.Principal.SecurityIdentifier($Sid)), $Rights, $Inheritance, $Propagation, 'Allow')))
        Set-Acl -LiteralPath $Path -AclObject $acl }

    # --- фейкові комплекти 90.0.0 і 90.1.0 та запуск справжнього оновлювача ------
    $drGuardStub = "param([string]`$RuntimeRoot)`r`nexit 0`r`n"
    # -Action Scheduler вмикає завдання, як справжній інсталятор завдань.
    $drSetupStub = "param([string]`$Action, [switch]`$ValidateOnly, [switch]`$NoPause)`r`n" +
        "if (`$ValidateOnly) { exit `$(if ('@V@' -eq '90.1.0' -and `$env:BRAVO_DR_HOOK -eq 'gate-fails') { 30 } else { 0 }) }`r`n" +
        "`$path = `$env:BRAVO_DR_BOX + '\tasks.json'`r`n`$tasks = @([IO.File]::ReadAllText(`$path) | ConvertFrom-Json | ForEach-Object { `$_ })`r`n" +
        "foreach (`$t in `$tasks) { `$t.enabled = `$true }`r`n[IO.File]::WriteAllText(`$path, (ConvertTo-Json -InputObject `$tasks))`r`nexit 0`r`n"
    $drLoaderStub = @'
function Import-BravoConfiguration {
    param([string]$ConfigRoot, [string]$ConfigPath, [string]$RuntimeRoot, [switch]$DisallowLegacyPrimaryAutoDetect)
    $global:maintenanceSettings = @{ Limits = @{ MinimumFreeSpaceGB = 0; ExcludedDrives = @() } }
    $global:effectiveLimsRoot = $env:BRAVO_DR_BOX
    $global:backupRootPath = $env:BRAVO_DR_BOX + '\data'
    $global:schedulerSettings = @{ TaskPath = '\BRAVO-SELFTEST\'; Backup = @{ TaskName = 'BRAVO_ARCHIV' }; Health = @{ TaskName = 'BRAVO_HEALTH' } }
    $global:operationLockSettings = @{ Path = $env:BRAVO_DR_BOX + '\op.lock' }
}
'@
    $drNewKit = {
        param([string]$Path, [string]$Version, [string]$Commit)
        Write-DrFile (Join-Path $Path 'VERSION.json') ('{"packageVersion":"' + $Version + '","releaseChannel":"stable","sourceCommit":"' + $Commit + '","buildId":"' + $Commit.Substring(0, 7) + '"}')
        Write-DrFile (Join-Path $Path 'BRAVO_RUNTIME_GUARD.ps1') $drGuardStub
        Write-DrFile (Join-Path $Path 'BRAVO_SETUP.ps1') $drSetupStub.Replace('@V@', $Version)
        Write-DrFile (Join-Path $Path 'BRAVO_CONFIG_LOADER.ps1') $drLoaderStub
        Write-DrFile (Join-Path $Path 'A.ps1') ("'" + $Version + "'")
        # Комплект, який сам постачає BRAVO.config, перевірки конфігурації не потребує.
        Write-DrFile (Join-Path $Path 'BRAVO.config') '# артефакт'
        $files = @{}
        foreach ($file in @(Get-ChildItem -LiteralPath $Path -Recurse -File -Filter '*.ps1')) {
            $files[$file.FullName.Substring($Path.Length + 1)] = (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash
        }
        Write-DrFile (Join-Path $Path 'RUNTIME_MANIFEST.json') (@{ schemaVersion = 1; files = $files } | ConvertTo-Json -Depth 4)
    }
    $drWrapper = Join-Path $drBox 'run.ps1'
    Write-DrFile $drWrapper @'
param([string]$Script, [string]$ArgumentsPath)
# Псевдонім сильніший за функцію: позначка йде в каталог тесту, а не в Program Files.
function Get-DrUpdateMarkerPath { $env:BRAVO_DR_BOX + '\pf\BRAVO-Toolkit.update-pending.json' }
Set-Alias -Name Get-BRAVODeployUpdateMarkerPath -Value Get-DrUpdateMarkerPath -Scope Global
function Read-T { @([IO.File]::ReadAllText(($env:BRAVO_DR_BOX + '\tasks.json')) | ConvertFrom-Json | ForEach-Object { $_ }) }
function Set-T { param($TaskName, [bool]$Enabled)
    $all = @(Read-T); foreach ($t in $all) { if ($t.name -eq $TaskName) { $t.enabled = $Enabled } }
    [IO.File]::WriteAllText(($env:BRAVO_DR_BOX + '\tasks.json'), (ConvertTo-Json -InputObject $all)) }
function Get-ScheduledTask { [CmdletBinding()]param($TaskPath, $TaskName)
    foreach ($t in Read-T) { if ($TaskPath -eq '\BRAVO-SELFTEST\') { [pscustomobject]@{ TaskName = $t.name; TaskPath = $TaskPath; State = 'Ready'; Settings = [pscustomobject]@{ Enabled = [bool]$t.enabled } } } } }
function Get-ScheduledTaskInfo { [CmdletBinding()]param($TaskPath, $TaskName) [pscustomobject]@{ NextRunTime = [datetime]'2031-02-03T01:30:00' } }
function Enable-ScheduledTask { [CmdletBinding()]param($TaskPath, $TaskName) Set-T $TaskName $true }
function Disable-ScheduledTask { [CmdletBinding()]param($TaskPath, $TaskName) Set-T $TaskName $false }
function Unregister-ScheduledTask { [CmdletBinding(SupportsShouldProcess = $true)]param($TaskPath, $TaskName) }
function New-Object { [CmdletBinding()]param([Parameter(Position = 0)][string]$TypeName, [Parameter(Position = 1)][object[]]$ArgumentList, $Property, [string]$ComObject)
    if (-not $ComObject) {
        # Порожня колекція не сміє розгорнутися в $null.
        return , (Microsoft.PowerShell.Utility\New-Object @PSBoundParameters)
    }
    $folder = [pscustomobject]@{ Path = '\' }
    $folder | Add-Member ScriptMethod GetTasks { @() }
    $folder | Add-Member ScriptMethod GetFolders { @() }
    $service = [pscustomobject]@{ Root = $folder }
    $service | Add-Member ScriptMethod Connect { }
    $service | Add-Member ScriptMethod GetFolder { $this.Root }
    $service }
if ($env:BRAVO_DR_HOOK -like 'copy-*') {
    # Лише заміна файлів: копію комплекту створює robocopy.exe.
    function robocopy {
        [IO.File]::WriteAllText($args[1] + '\A.ps1', 'напівзаписано')
        if ($env:BRAVO_DR_HOOK -eq 'copy-dies') { [Environment]::Exit(99) }
        # Права копії змінено вже після її створення.
        & (Join-Path $env:SystemRoot 'System32\icacls.exe') ($env:BRAVO_DR_BOX + '\old') /grant '*S-1-5-32-545:(OI)(CI)M' | Out-Null
        & (Join-Path $env:SystemRoot 'System32\cmd.exe') /c 'exit 16' }
}
$named = @{}
foreach ($p in ([IO.File]::ReadAllText($ArgumentsPath) | ConvertFrom-Json).PSObject.Properties) { $named[$p.Name] = $p.Value }
& $Script @named
exit $LASTEXITCODE
'@
    $drNewCase = {
        param([string]$Name)
        $case = Join-Path $drBox ('case ' + $Name)
        & $drNewKit (Join-Path $case 'kit') '90.0.0' ('a1b2c3d4' * 5)
        foreach ($directory in @('pf', 'data')) { [void][IO.Directory]::CreateDirectory((Join-Path $case $directory)) }
        Write-DrFile (Join-Path $case 'tasks.json') (ConvertTo-Json -InputObject @(
                @{ name = 'BRAVO_ARCHIV'; enabled = $true }, @{ name = 'BRAVO_HEALTH'; enabled = $true }))
        return $case
    }
    $drUpdate = {
        param([string]$Case, [string]$Hook = '', [string]$Kit = (Join-Path $Case 'kit'), [string]$Copy = (Join-Path $Case 'old'))
        $argumentsPath = Join-Path $Case 'arguments.json'
        Write-DrFile $argumentsPath (@{ RuntimeRoot = $Kit; Tag = 'v90.1.0'; ZipPath = $drZip; BackupRoot = $Copy; NoPause = $true; NoElevation = $true } | ConvertTo-Json)
        $previous = @{}
        $variables = @{ BRAVO_DR_BOX = $Case; BRAVO_DR_HOOK = $Hook }
        foreach ($key in $variables.Keys) { $previous[$key] = [Environment]::GetEnvironmentVariable($key); [Environment]::SetEnvironmentVariable($key, $variables[$key]) }
        try {
            $output = & { $ErrorActionPreference = 'Continue'
                & $drPowerShell -NoProfile -NonInteractive -File $drWrapper -Script $drUpdaterPath -ArgumentsPath $argumentsPath 2>&1 | Out-String }
            $exitCode = $LASTEXITCODE
        } finally {
            foreach ($key in $previous.Keys) { [Environment]::SetEnvironmentVariable($key, $previous[$key]) }
        }
        # Прибирається наприкінці: відновлення після переривання бере зі staging комплект.
        foreach ($match in [regex]::Matches(($output -replace '\r?\n', ''), 'BRAVO_UPDATE_[0-9a-f]{32}')) { $drLeftovers.Add((Join-Path $env:SystemRoot ('Temp\' + $match.Value))) }
        # Консоль переносить довгі рядки посеред слова.
        return [pscustomobject]@{ ExitCode = $exitCode; Output = ($output -replace '\r?\n', ''); Raw = $output
            Tasks = (@([IO.File]::ReadAllText((Join-Path $Case 'tasks.json')) | ConvertFrom-Json | ForEach-Object { $_ } | ForEach-Object { $_.enabled }) -join ',') }
    }

    try {
        $drKitNew = Join-Path $drBox 'kit_new'
        & $drNewKit $drKitNew '90.1.0' ('b2c3d4e5' * 5)
        $drZip = Join-Path $drBox 'zip\BRAVO-Toolkit-90.1.0.zip'
        [void][IO.Directory]::CreateDirectory((Split-Path -Parent $drZip))
        Compress-Archive -Path (Join-Path $drKitNew '*') -DestinationPath $drZip
        $drSha = (Get-FileHash -LiteralPath $drZip -Algorithm SHA256).Hash.ToLowerInvariant()
        Write-DrFile ($drZip + '.sha256') ($drSha + '  ' + (Split-Path -Leaf $drZip))
        Write-DrFile (Join-Path (Split-Path -Parent $drZip) 'release-manifest.json') (@{
                packageVersion = '90.1.0'; sourceCommit = ('b2c3d4e5' * 5); buildId = 'b2c3d4e'; releaseChannel = 'stable'
                tag = 'v90.1.0'; artifact = @{ sha256 = $drSha } } | ConvertTo-Json)

        # 1. Батьківський каталог дає користувачам Modify; комплект це успадкував або закритий.
        & {
            $sddl = { param([string]$Path) (@(Get-Item -LiteralPath $Path) + @(Get-ChildItem -LiteralPath $Path -Recurse -Force | Sort-Object FullName) |
                    ForEach-Object { $_.FullName.Substring($Path.Length) + '=' + (Get-Acl -LiteralPath $_.FullName).Sddl }) -join "`n" }
            $openRules = { param([string]$Path) @(@(Get-Item -LiteralPath $Path) + @(Get-ChildItem -LiteralPath $Path -Recurse -Force) | ForEach-Object {
                        (Get-Acl -LiteralPath $_.FullName).GetAccessRules($true, $true, [Security.Principal.SecurityIdentifier]) } |
                    Where-Object { @('S-1-5-18', 'S-1-5-32-544') -notcontains $_.IdentityReference.Value }).Count }
            $raw = ''
            $texts = @(foreach ($closed in @($false, $true)) {
                    $case = & $drNewCase ('weak parent ' + $closed)
                    $shared = Join-Path $case 'shared'
                    [void][IO.Directory]::CreateDirectory($shared)
                    & $drSet $shared 'Modify' $drInherit
                    $kit = Join-Path $shared 'kit'
                    if ($closed) { New-BRAVODeployPrivateDirectory -Path $kit } else { [void][IO.Directory]::CreateDirectory($kit) }
                    Copy-Item -Path (Join-Path $case 'kit\*') -Destination $kit -Recurse
                    # Явне право на файлі комплекту до копії перейти не сміє.
                    & $drSet (Join-Path $kit 'A.ps1') 'Modify'
                    $before = (& $sddl $kit) + (Get-DrTreeText $kit)
                    $copy = Join-Path $shared 'old'
                    $run = & $drUpdate $case -Hook 'gate-fails' -Kit $kit -Copy $copy
                    $raw += $run.Raw
                    '{0}: код={1}; завдання={2}; чужих прав у копії={3}; попередження={4}; комплект той самий={5}' -f $closed, $run.ExitCode, $run.Tasks, (& $openRules $copy),
                        $run.Output.Contains('Сама копія комплекту захищена'), ($before -ceq ((& $sddl $kit) + (Get-DrTreeText $kit)))
                }) -join ' / '
            $same = 'код=1; завдання=True,True; чужих прав у копії=0; попередження=True; комплект той самий=True'
            Test-BRAVOCondition -Condition ($texts -ceq ('False: ' + $same + ' / True: ' + $same)) `
                -Name 'DeployRollback/CopyIsClosedAndRuntimeRightsStay' -Failure ($texts + ' ' + $raw)
        }

        # 2. Захищений комплект: права копії змінено, файли з неї не повертаються.
        & {
            $case = & $drNewCase 'changed'
            $run = & $drUpdate $case -Hook 'copy-changed'
            $file = [IO.File]::ReadAllText((Join-Path $case 'kit\A.ps1'))
            Test-BRAVOCondition -Condition ($run.ExitCode -eq 2 -and $run.Tasks -eq 'False,False' -and $run.Output.Contains('міг змінити не лише адміністратор') -and $file -eq 'напівзаписано') `
                -Name 'DeployRollback/ChangedCopyIsNotUsed' -Failure "код $($run.ExitCode); завдання $($run.Tasks); A.ps1: $file; $($run.Raw)"
        }

        # 3. Обрив посеред заміни: закрита копія, копія старого оновлювача з доступом для інших.
        & {
            $newVersion = { param([string]$Case) [IO.File]::ReadAllText((Join-Path $Case 'kit\VERSION.json')).Contains('90.1.0') }
            $case = & $drNewCase 'recovery'
            $died = & $drUpdate $case -Hook 'copy-dies'
            $recovered = & $drUpdate $case -Copy (Join-Path $case 'old2')
            Test-BRAVOCondition -Condition ($died.ExitCode -eq 99 -and $recovered.ExitCode -eq 0 -and $recovered.Tasks -eq 'True,True' -and
                    $recovered.Output.Contains('файли відновлено (повернуто') -and (& $newVersion $case)) `
                -Name 'DeployRollback/InterruptedUpdateIsRecovered' -Failure "обрив $($died.ExitCode); повтор $($recovered.ExitCode); $($recovered.Raw)"

            $case = & $drNewCase 'old copy'
            $died = & $drUpdate $case -Hook 'copy-dies'
            & $drSet (Join-Path $case 'old') 'Modify' $drInherit
            $before = Get-DrTreeText (Join-Path $case 'kit')
            $refused = & $drUpdate $case -Copy (Join-Path $case 'old2')
            $untouched = $before -ceq (Get-DrTreeText (Join-Path $case 'kit'))
            & $drSet (Join-Path $case 'kit') 'Modify' $drInherit
            $accepted = & $drUpdate $case -Copy (Join-Path $case 'old2')
            Test-BRAVOCondition -Condition ($died.ExitCode -eq 99 -and $refused.ExitCode -eq 2 -and $untouched -and
                    $refused.Output.Contains('міг змінити не лише адміністратор') -and $refused.Output.Contains("-Tag 'v90.1.0' -Force") -and
                    $accepted.ExitCode -eq 0 -and $accepted.Output.Contains('Копію комплекту не захищено') -and (& $newVersion $case)) `
                -Name 'DeployRollback/OldOpenCopyIsExplainedNotSilentlyUsed' `
                -Failure "захищений комплект: $($refused.ExitCode), без змін: $untouched; відкритий комплект: $($accepted.ExitCode); $($refused.Raw) $($accepted.Raw)"

            # Записана вища версія й ненадійна або відсутня копія: видно, чому завдання не прибрано.
            $case = & $drNewCase 'blocked'
            $null = & $drUpdate $case -Hook 'copy-dies'
            $marker = Join-Path $case 'pf\BRAVO-Toolkit.update-pending.json'
            [IO.File]::WriteAllText($marker, [IO.File]::ReadAllText($marker).Replace('"Replacing"', '"VersionBlocked"'))
            & $drSet (Join-Path $case 'old') 'Modify' $drInherit
            $open = & $drUpdate $case
            Remove-Item -LiteralPath (Join-Path $case 'old') -Recurse -Force
            $missing = & $drUpdate $case
            Test-BRAVOCondition -Condition ($open.ExitCode -eq 2 -and $open.Output -match 'не прибрано: копію .+ міг змінити не лише' -and
                    $missing.ExitCode -eq 2 -and $missing.Output -match 'не прибрано: копії комплекту .+ немає' -and -not $missing.Output.Contains('міг змінити')) `
                -Name 'DeployRollback/VersionBlockedExplainsKeptTasks' -Failure "відкрита копія: $($open.Raw); копії немає: $($missing.Raw)"
        }

        # 4. Правила довіри до каталогу й копії без запуску оновлювача.
        & {
            $parents = [ordered]@{ None = $null; Create = 'CreateFiles, CreateDirectories'; InheritOnly = 'Modify'; DeleteChild = 'DeleteSubdirectoriesAndFiles'; Delete = 'Delete'; Full = 'FullControl' }
            $parentText = @(foreach ($name in $parents.Keys) {
                    $parent = Join-Path $drBox ('parent_' + $name)
                    New-BRAVODeployPrivateDirectory -Path $parent
                    New-BRAVODeployPrivateDirectory -Path (Join-Path $parent 'kit')
                    if ($name -eq 'InheritOnly') { & $drSet $parent 'Modify' $drInherit 'InheritOnly' }
                    elseif ($null -ne $parents[$name]) { & $drSet $parent $parents[$name] }
                    $name + '=' + ([string](Get-BRAVODeployDirectoryProblem -Path (Join-Path $parent 'kit')) -eq '') +
                        ([string](Get-BRAVODeployDirectoryProblem -Path (Join-Path $parent 'kit') -TargetOnly) -eq '')
                }) -join ' '
            Test-BRAVOCondition -Condition ($parentText -eq 'None=TrueTrue Create=TrueTrue InheritOnly=TrueTrue DeleteChild=FalseTrue Delete=FalseTrue Full=FalseTrue') `
                -Name 'DeployRollback/ParentRightsAreJudgedSeparately' -Failure "права на батьківський каталог (з батьківськими, лише каталог): $parentText"

            $case = & $drNewCase 'trust'
            $kit = Join-Path $case 'kit'
            $foreignOwner = Join-Path $case 'foreign'
            New-BRAVODeployPrivateDirectory -Path $foreignOwner
            $acl = Get-Acl -LiteralPath $foreignOwner
            $acl.SetOwner((New-Object Security.Principal.SecurityIdentifier('S-1-5-32-545')))
            $ownerSet = $true
            try { Set-Acl -LiteralPath $foreignOwner -AclObject $acl } catch { $ownerSet = $false }
            $foreign = Get-BRAVODeployBackupTrust -RuntimeRoot $kit -BackupRoot $foreignOwner

            # Збій перевірки названо збоєм; особистий запис адміністратора сервера не чужий.
            $copy = Join-Path $case 'copy'
            New-BRAVODeployPrivateDirectory -Path $copy
            $personal = 'S-1-5-21-1-2-3-1001'
            & $drSet $copy 'FullControl' $drInherit -Sid $personal
            $local = @(Get-BRAVODeployLocalAdministratorSid)
            $stranger = Get-BRAVODeployBackupTrust -RuntimeRoot $kit -BackupRoot $copy
            $member = & { function Get-BRAVODeployLocalAdministratorSid { $personal }; Get-BRAVODeployBackupTrust -RuntimeRoot $kit -BackupRoot $copy }
            $broken = & { function Get-BRAVODeployDirectoryProblem { throw 'немає доступу' }; Get-BRAVODeployBackupTrust -RuntimeRoot $kit -BackupRoot $copy }
            $hasBuiltin = @($local | Where-Object { $_ -like 'S-1-5-21-*-500' }).Count -gt 0
            Test-BRAVOCondition -Condition ((-not $ownerSet -or -not $foreign.Allowed) -and -not $stranger.Allowed -and $stranger.Message.Contains($personal) -and
                    $member.Allowed -and $member.Message -eq '' -and $hasBuiltin -and
                    -not $broken.Allowed -and $broken.Message -match 'не вдалося перевірити \(немає доступу\)' -and -not $broken.Message.Contains('міг змінити')) `
                -Name 'DeployRollback/CopyTrustReasonsAreDistinct' `
                -Failure "інший власник ($ownerSet): $($foreign.Allowed); чужий: $($stranger.Message); член групи: $($member.Allowed) $($member.Message); збій: $($broken.Message); члени групи: $($local -join ',')"
        }
    } finally {
        foreach ($leftover in $drLeftovers) { Remove-Item -LiteralPath $leftover -Recurse -Force -ErrorAction SilentlyContinue }
        Remove-Item -LiteralPath $drBox -Recurse -Force -ErrorAction SilentlyContinue
    }
}
