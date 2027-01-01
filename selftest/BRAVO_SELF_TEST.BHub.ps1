# Домен-фрагмент self-test: BRAVO.BHub — стан файлів релізу в UPGRADE і
# моделі, звіт у BHub, коди завершення й завдання Планувальника.
# Мережі та Credential Manager тести не торкаються: запит і токен підмінено
# в області модуля, файли — у тимчасовому каталозі.
#
# Dot-sourced з кореневого BRAVO_SELF_TEST.ps1 — НЕ запускається напряму.
# Успадковує з викликача: $root, Test-BRAVOCondition,
# New-BRAVOSelfTestSchedulerFixtureConfig,
# Invoke-BRAVOSelfTestTaskInstallValidateOnly.

# Дочірня область: змінні фрагмента не займають спільного ліміту self-test.
& {
$bhubModulePath = Join-Path $root 'modules\BRAVO.BHub\BRAVO.BHub.psd1'
$bhubScenarioRoot = Join-Path ([IO.Path]::GetTempPath()) ('BRAVO_BHUB_SELF_TEST_' + [guid]::NewGuid().ToString('N'))
$bhubFixturesToClean = @()
try {
    $bhubModule = Import-Module -Name $bhubModulePath -Force -PassThru -ErrorAction Stop

    # Каталог інсталяції як на сервері: Model і UPGRADE поруч.
    $bhubInstall = Join-Path $bhubScenarioRoot 'LIMS'
    $bhubModel = Join-Path $bhubInstall 'Model'
    $bhubUpgrade = Join-Path $bhubInstall 'UPGRADE'
    $bhubForms = Join-Path (Join-Path $bhubModel '#') 'Form'
    $bhubOther = Join-Path $bhubModel 'Other'
    foreach ($bhubDirectory in @($bhubForms, $bhubOther, $bhubUpgrade)) {
        [void][IO.Directory]::CreateDirectory($bhubDirectory)
    }
    $bhubDiscovery = @{ MODEL_SOURCE = $bhubModel; BRAVO_ROOT = $bhubInstall }

    function Write-BRAVOSelfTestBHubFile {
        param([string]$Directory, [string]$Name, [string]$Text)
        [IO.File]::WriteAllText((Join-Path $Directory $Name), $Text, (New-Object Text.UTF8Encoding($false)))
    }
    function Write-BRAVOSelfTestBHubArchive {
        param([string]$Name, [string]$EntryName, [string]$Text, [datetime]$DateUtc)
        Add-Type -AssemblyName System.IO.Compression
        $archivePath = Join-Path $bhubUpgrade $Name
        $archiveStream = [IO.File]::Create($archivePath)
        try {
            $archive = New-Object System.IO.Compression.ZipArchive($archiveStream, [IO.Compression.ZipArchiveMode]::Create)
            $entryStream = $archive.CreateEntry($EntryName).Open()
            $entryBytes = [Text.Encoding]::UTF8.GetBytes($Text)
            $entryStream.Write($entryBytes, 0, $entryBytes.Length)
            $entryStream.Dispose()
            $archive.Dispose()
        } finally {
            $archiveStream.Dispose()
        }
        [IO.File]::SetLastWriteTimeUtc($archivePath, $DateUtc)
    }
    function New-BRAVOSelfTestBHubReleaseFile {
        # Файл релізу з очікуваним вмістом $Text, як його описує BHub.
        param([int]$Id, [string]$Name, [string]$Text, $Path = $null, $RelDir = $null)
        $bytes = [Text.Encoding]::UTF8.GetBytes($Text)
        $sha = [Security.Cryptography.SHA256]::Create()
        try {
            $hash = [BitConverter]::ToString($sha.ComputeHash($bytes)).Replace('-', '').ToLowerInvariant()
        } finally {
            $sha.Dispose()
        }
        return [pscustomobject]@{
            id = $Id; name = $Name; path = $Path; relDir = $RelDir; kind = 'other'; sha256 = $hash; size = $bytes.Length
        }
    }
    function Get-BRAVOSelfTestBHubStates {
        # Стани в порядку файлів, через кому; '?' = не з'ясовано (у звіт не йде).
        param([object[]]$Files, [string[]]$UpgradeDirectories = @())
        $release = [pscustomobject]@{ id = 7; version = '1.0'; files = $Files }
        $rows = @(& $bhubModule {
            param($Release, $Discovery, $UpgradeDirectories)
            Get-BRAVOBHubFileStates -Releases @($Release) -SearchRoots (
                Resolve-BRAVOBHubSearchRoots -DiscoveryResult $Discovery -UpgradeDirectories $UpgradeDirectories)
        } $release $bhubDiscovery $UpgradeDirectories)
        return (@($rows | ForEach-Object { if ($null -ne $_.Problem) { '?' } else { [string]$_.State } }) -join ',')
    }

    # ===== UPGRADE: .def/.dsl =====
    $bhubArchiveDate = New-Object DateTime(2026, 5, 4, 10, 20, 30, ([DateTimeKind]::Utc))
    Write-BRAVOSelfTestBHubFile $bhubUpgrade 'waiting.def' 'waiting'
    Write-BRAVOSelfTestBHubArchive 'waiting.zip' 'waiting.def' 'waiting' $bhubArchiveDate
    Write-BRAVOSelfTestBHubArchive 'Довідник.zip' 'renamed.def' 'installed' $bhubArchiveDate
    Write-BRAVOSelfTestBHubFile $bhubUpgrade 'changed.dsl' 'other content'
    $bhubDefinitionFiles = @(
        New-BRAVOSelfTestBHubReleaseFile 1 'waiting.def' 'waiting' -RelDir 'upd'
        New-BRAVOSelfTestBHubReleaseFile 2 'Довідник.def' 'installed' -RelDir 'upd'
        New-BRAVOSelfTestBHubReleaseFile 3 'changed.dsl' 'expected content' -RelDir 'upd'
        New-BRAVOSelfTestBHubReleaseFile 4 'missing.def' 'missing' -RelDir 'upd'
    )
    $bhubStates = Get-BRAVOSelfTestBHubStates -Files $bhubDefinitionFiles
    Test-BRAVOCondition `
        -Condition ($bhubStates -eq 'pending,applied,differs,absent') `
        -Name 'BHub/UpgradeStates' `
        -Failure "файл в UPGRADE = pending (навіть поруч з архівом), вміст у zip = applied незалежно від імені запису, інший вміст = differs, нічого = absent; отримано: $bhubStates"
    Test-BRAVOCondition `
        -Condition (@(Get-ChildItem -LiteralPath $bhubUpgrade).Count -eq 4) `
        -Name 'BHub/UpgradeIsNotModified' `
        -Failure 'перевірка не повинна нічого розпаковувати, створювати чи видаляти в UPGRADE'

    $bhubStates = Get-BRAVOSelfTestBHubStates -Files $bhubDefinitionFiles `
        -UpgradeDirectories @((Join-Path $bhubScenarioRoot 'NO_SUCH_UPGRADE'))
    Test-BRAVOCondition `
        -Condition ($bhubStates -eq '?,?,?,?') `
        -Name 'BHub/MissingUpgradeDirectoryIsNotAbsent' `
        -Failure "без каталогу UPGRADE стан .def/.dsl невідомий, а не absent; отримано: $bhubStates"

    Write-BRAVOSelfTestBHubFile $bhubUpgrade 'broken.zip' 'not a zip'
    $bhubStates = Get-BRAVOSelfTestBHubStates -Files $bhubDefinitionFiles
    [IO.File]::Delete((Join-Path $bhubUpgrade 'broken.zip'))
    Test-BRAVOCondition `
        -Condition ($bhubStates -eq 'pending,applied,?,?') `
        -Name 'BHub/UnreadableArchiveIsNotAbsent' `
        -Failure "нечитабельний архів лишає незнайдені файли нез'ясованими й не заважає знайденим; отримано: $bhubStates"

    # Потік із більшим вмістом, ніж заявлено в zip: читання має зупинитись.
    $bhubBoundedRead = & $bhubModule {
        $stream = New-Object IO.MemoryStream(, (New-Object byte[] 5000))
        $message = ''
        try { [void](Get-BRAVOBHubStreamHash -Stream $stream -Length 10) } catch { $message = $_.Exception.Message }
        [pscustomobject]@{ Message = $message; Position = $stream.Position }
    }
    Test-BRAVOCondition `
        -Condition ($bhubBoundedRead.Message.Contains('заявленій довжині') -and $bhubBoundedRead.Position -le 11) `
        -Name 'BHub/ReadIsBoundedByDeclaredLength' `
        -Failure "запис більший за заявлений — помилка без читання до кінця; прочитано $($bhubBoundedRead.Position) байт"

    # ===== Модель і корінь інсталяції =====
    Write-BRAVOSelfTestBHubFile $bhubForms 'report.xlsx' 'new report'
    Write-BRAVOSelfTestBHubFile $bhubForms 'old.xls' 'old report'
    Write-BRAVOSelfTestBHubFile $bhubForms 'print.frm' 'print'
    Write-BRAVOSelfTestBHubFile $bhubForms 'twice.frm' 'twice'
    Write-BRAVOSelfTestBHubFile $bhubOther 'twice.frm' 'previous'
    Write-BRAVOSelfTestBHubFile $bhubInstall 'lib.dll' 'library'
    $bhubStates = Get-BRAVOSelfTestBHubStates -Files @(
        New-BRAVOSelfTestBHubReleaseFile 1 'report.xlsx' 'new report' -Path 'DANIO\Model\#\Form\'
        New-BRAVOSelfTestBHubReleaseFile 2 'old.xls' 'new content' -Path 'DANIO\Model\#\Form\'
        New-BRAVOSelfTestBHubReleaseFile 3 'none.xls' 'none' -Path 'DANIO\Model\#\Form\'
    )
    Test-BRAVOCondition `
        -Condition ($bhubStates -eq 'applied,differs,absent') `
        -Name 'BHub/FormComparedByContent' `
        -Failure "збіг = applied, інший вміст = differs, немає = absent; отримано: $bhubStates"

    $bhubStates = Get-BRAVOSelfTestBHubStates -Files @(
        New-BRAVOSelfTestBHubReleaseFile 1 'print.frm' 'print' -RelDir 'Model/#/Form'
        New-BRAVOSelfTestBHubReleaseFile 2 'print.frm' 'print' -RelDir 'Model/Other'
        New-BRAVOSelfTestBHubReleaseFile 3 'twice.frm' 'twice' -RelDir 'Model/#/Form'
        New-BRAVOSelfTestBHubReleaseFile 4 'lib.dll' 'library' -RelDir ''
        New-BRAVOSelfTestBHubReleaseFile 5 'print.frm' 'print' -RelDir ''
    )
    Test-BRAVOCondition `
        -Condition ($bhubStates -eq 'applied,absent,applied,applied,absent') `
        -Name 'BHub/RelDirIsCheckedLiterally' `
        -Failure "relDir — точна папка від каталогу інсталяції, '' — її корінь; отримано: $bhubStates"

    $bhubStates = Get-BRAVOSelfTestBHubStates -Files @(
        New-BRAVOSelfTestBHubReleaseFile 1 'report.xlsx' 'new report' -Path 'DANIO\Model\'
        New-BRAVOSelfTestBHubReleaseFile 2 'print.frm' 'print'
        New-BRAVOSelfTestBHubReleaseFile 3 'lib.dll' 'library'
        New-BRAVOSelfTestBHubReleaseFile 4 'twice.frm' 'twice'
        New-BRAVOSelfTestBHubReleaseFile 5 'none.frm' 'none'
    )
    Test-BRAVOCondition `
        -Condition ($bhubStates -eq 'applied,applied,applied,differs,absent') `
        -Name 'BHub/UnknownFolderIsSearchedByName' `
        -Failure "без визначеної папки файл шукається за іменем, а стара однойменна копія не дає applied; отримано: $bhubStates"

    Write-BRAVOSelfTestBHubFile $bhubModel 'rooted.frm' 'new'
    Write-BRAVOSelfTestBHubFile $bhubForms 'rooted.frm' 'old'
    $bhubTwice = New-BRAVOSelfTestBHubReleaseFile 1 'rooted.frm' 'new' -RelDir 'Model'
    $bhubTwiceStates = @(Get-BRAVOSelfTestBHubStates -Files @($bhubTwice))
    Write-BRAVOSelfTestBHubFile $bhubForms 'rooted.frm' 'new'
    $bhubTwiceStates += Get-BRAVOSelfTestBHubStates -Files @($bhubTwice)
    [IO.File]::Delete((Join-Path $bhubModel 'rooted.frm'))
    [IO.File]::Delete((Join-Path $bhubForms 'rooted.frm'))
    Test-BRAVOCondition `
        -Condition (($bhubTwiceStates -join ' ') -ceq 'differs applied') `
        -Name 'BHub/ModelWithoutSubfolderChecksEveryCopy' `
        -Failure "папка Model без підпапки: applied, лише коли всі однойменні файли нові; отримано: $($bhubTwiceStates -join ' ')"

    # Заборона читання діє і на адміністратора, тож тест не залежить від прав.
    Write-BRAVOSelfTestBHubFile $bhubUpgrade 'locked.def' 'locked'
    $bhubLockedStates = foreach ($bhubLockedDirectory in @($bhubForms, $bhubUpgrade)) {
        $bhubLockedInfo = New-Object IO.DirectoryInfo($bhubLockedDirectory)
        $bhubDenyRule = New-Object Security.AccessControl.FileSystemAccessRule(
            (New-Object Security.Principal.SecurityIdentifier('S-1-1-0')),
            [Security.AccessControl.FileSystemRights]'ListDirectory, ReadAttributes',
            [Security.AccessControl.InheritanceFlags]'ContainerInherit, ObjectInherit',
            [Security.AccessControl.PropagationFlags]::None,
            [Security.AccessControl.AccessControlType]::Deny)
        $bhubLockedAcl = $bhubLockedInfo.GetAccessControl('Access')
        $bhubLockedAcl.AddAccessRule($bhubDenyRule)
        $bhubLockedInfo.SetAccessControl($bhubLockedAcl)
        try {
            Get-BRAVOSelfTestBHubStates -Files @(
                New-BRAVOSelfTestBHubReleaseFile 1 'print.frm' 'print' -RelDir 'Model/#/Form'
                New-BRAVOSelfTestBHubReleaseFile 2 'locked.def' 'locked' -RelDir 'upd'
            )
        } finally {
            [void]$bhubLockedAcl.RemoveAccessRule($bhubDenyRule)
            $bhubLockedInfo.SetAccessControl($bhubLockedAcl)
        }
    }
    [IO.File]::Delete((Join-Path $bhubUpgrade 'locked.def'))
    Test-BRAVOCondition `
        -Condition (($bhubLockedStates -join ' ') -eq '?,pending applied,?') `
        -Name 'BHub/InaccessibleFileIsNotAbsent' `
        -Failure "файл без доступу — нез'ясований, а не absent; отримано: $($bhubLockedStates -join ' ')"

    # Файли поза каталогом інсталяції існують і збігаються: без перевірки
    # шляху вони були б applied.
    Write-BRAVOSelfTestBHubFile $bhubScenarioRoot 'outside.txt' 'outside'
    Write-BRAVOSelfTestBHubFile $bhubInstall 'outside.def' 'outside'
    $bhubStates = Get-BRAVOSelfTestBHubStates -Files @(
        New-BRAVOSelfTestBHubReleaseFile 1 'outside.txt' 'outside' -Path 'DANIO\Model\..\..\'
        New-BRAVOSelfTestBHubReleaseFile 2 'outside.txt' 'outside' -RelDir '..'
        New-BRAVOSelfTestBHubReleaseFile 3 '..\..\outside.txt' 'outside' -Path 'DANIO\Model\'
        New-BRAVOSelfTestBHubReleaseFile 4 'outside.txt' 'outside' -RelDir 'C:/Windows'
        New-BRAVOSelfTestBHubReleaseFile 5 '..\outside.def' 'outside'
    )
    Test-BRAVOCondition `
        -Condition ($bhubStates -eq '?,?,?,?,?') `
        -Name 'BHub/PathsOutsideInstallationRejected' `
        -Failure "шлях від BHub не має виходити за каталог інсталяції; отримано: $bhubStates"

    # ===== Запит =====
    $bhubRequest = & $bhubModule {
        function script:Invoke-WebRequest {
            param($Uri, $Method, $Headers, $TimeoutSec, $MaximumRedirection, [switch]$UseBasicParsing, $ContentType, $Body)
            $script:bhubTestRequest = @{ Headers = $Headers; MaximumRedirection = $MaximumRedirection; Body = $Body }
            $bytes = [Text.Encoding]::UTF8.GetBytes('{"name":"Довідник"}')
            return [pscustomobject]@{ RawContentStream = (New-Object IO.MemoryStream(, $bytes)) }
        }
        $secret = New-Object Security.SecureString
        foreach ($character in "abc`n".ToCharArray()) { $secret.AppendChar($character) }
        $script:bhubTestAnswer = Invoke-BRAVOBHubRequest -Method Post -Uri 'https://bhub.example/x' `
            -Token $secret -Body 'тіло' -TimeoutSeconds 5
        $script:bhubTestRequest.Answer = $script:bhubTestAnswer
        $script:bhubTestRequest
    }
    Test-BRAVOCondition `
        -Condition (
            $bhubRequest.Answer.name -ceq 'Довідник' -and
            [Text.Encoding]::UTF8.GetString($bhubRequest.Body) -ceq 'тіло' -and
            $bhubRequest.Headers.Authorization -ceq 'Bearer abc' -and
            $bhubRequest.MaximumRedirection -eq 0
        ) `
        -Name 'BHub/RequestIsUtf8WithoutRedirects' `
        -Failure 'запит і відповідь мають бути в UTF-8, токен — у заголовку, а переадресації заборонені'

    # 429: той самий запит повторюється після Retry-After, але не без кінця.
    function New-BRAVOSelfTestBHubHttpError {
        param([int]$Status, [string]$RetryAfter)
        $headers = New-Object Net.WebHeaderCollection
        if ($RetryAfter) { $headers.Add('Retry-After', $RetryAfter) }
        $httpError = New-Object Exception("HTTP $Status")
        $httpError | Add-Member -MemberType NoteProperty -Name Response -Value (
            [pscustomobject]@{ StatusCode = $Status; Headers = $headers })
        return $httpError
    }
    function Invoke-BRAVOSelfTestBHubRetry {
        # Помилки по черзі, далі успіх -> кількість спроб, паузи й чи вдалося.
        param([Exception[]]$Errors)
        return (& $bhubModule {
            param($Errors)
            $script:bhubTestErrors = $Errors
            $script:bhubTestAttempts = 0
            $script:bhubTestDelays = @()
            function script:Start-Sleep { param($Seconds) $script:bhubTestDelays += $Seconds }
            function script:Invoke-WebRequest {
                $script:bhubTestAttempts++
                if ($script:bhubTestAttempts -le $script:bhubTestErrors.Count) {
                    throw $script:bhubTestErrors[$script:bhubTestAttempts - 1]
                }
                return [pscustomobject]@{ RawContentStream = (New-Object IO.MemoryStream(, [Text.Encoding]::UTF8.GetBytes('{"ok":1}'))) }
            }
            $secret = New-Object Security.SecureString
            $secret.AppendChar('t')
            $succeeded = $true
            try {
                [void](Invoke-BRAVOBHubRequest -Method Get -Uri 'https://bhub.example/x' -Token $secret -TimeoutSeconds 5)
            } catch { $succeeded = $false }
            '{0};{1};{2}' -f $script:bhubTestAttempts, ($script:bhubTestDelays -join ','), $succeeded
        } $Errors)
    }
    $bhubRetried = Invoke-BRAVOSelfTestBHubRetry @(
        (New-BRAVOSelfTestBHubHttpError 429 '7'), (New-BRAVOSelfTestBHubHttpError 429 '999'), (New-BRAVOSelfTestBHubHttpError 429))
    $bhubExhausted = Invoke-BRAVOSelfTestBHubRetry @(1..9 | ForEach-Object { New-BRAVOSelfTestBHubHttpError 429 '1' })
    $bhubNotRetried = Invoke-BRAVOSelfTestBHubRetry @((New-BRAVOSelfTestBHubHttpError 413 '1'), (New-Object Exception('offline')))
    Test-BRAVOCondition `
        -Condition ($bhubRetried -eq '4;7,60,60;True' -and $bhubExhausted -eq '4;1,1,1;False' -and $bhubNotRetried -eq '1;;False') `
        -Name 'BHub/RateLimitIsRetriedWithinLimit' `
        -Failure "лише 429 повторюється, до 4 спроб, із паузою Retry-After 1-60 с; отримано: $bhubRetried | $bhubExhausted | $bhubNotRetried"

    # ===== Звіт і коди завершення =====
    & $bhubModule {
        $script:bhubTestAnswer = [pscustomobject]@{ accepted = 1; ignored = 0 }
        function script:Get-BRAVOCredentialSecureSecret {
            param([string]$Target)
            $secret = New-Object Security.SecureString
            if ($Target -eq 'TOKEN') { $secret.AppendChar('t') }
            return $secret
        }
        function script:Invoke-BRAVOBHubRequest {
            param($Method, $Uri, $Token, $Body, $TimeoutSeconds)
            $script:bhubTestCalls += [pscustomobject]@{ Method = $Method; Uri = $Uri; Body = $Body }
            if ($null -ne $script:bhubTestError) { throw $script:bhubTestError }
            if ($Method -eq 'Get') { return $script:bhubTestReleases }
            if ([regex]::Matches($Body, '"fileId"').Count -gt $script:bhubTestMaxRows) { throw $script:bhubTestTooLarge }
            return $script:bhubTestAnswer
        }
    }
    function Invoke-BRAVOSelfTestBHubReport {
        # -> Code (код завершення), Calls (усі запити), Posts (тіла звітів).
        param(
            [object[]]$Files = @(),
            [string]$BaseUrl = 'https://bhub.example/',
            [bool]$Enabled = $true,
            $TimeoutSeconds = 5,
            [string]$TokenTarget = 'TOKEN',
            [Exception]$RequestError,
            [int]$MaxRows = 1000,
            $Server = [pscustomobject]@{ code = 'LAB-01'; name = 'test' },
            [string]$OperationLockPath,
            [switch]$PreviewOnly
        )
        $answer = [pscustomobject]@{
            server = $Server
            releases = @(if ($Files.Count -gt 0) { [pscustomobject]@{ id = 7; version = '1.0'; files = $Files } })
        }
        $settings = @{ Enabled = $Enabled; BaseUrl = $BaseUrl; RequestTimeoutSeconds = $TimeoutSeconds; UpgradeDirectories = @() }
        return (& $bhubModule {
            param($Answer, $RequestError, $Settings, $Discovery, $TokenTarget, $PreviewOnly, $MaxRows, $TooLarge, $LockPath)
            $script:bhubTestMaxRows = $MaxRows
            $script:bhubTestTooLarge = $TooLarge
            $script:bhubTestCalls = @()
            $script:bhubTestReleases = $Answer
            $script:bhubTestError = $RequestError
            $code = Invoke-BRAVOBHubReport -Settings $Settings -DiscoveryResult $Discovery `
                -TokenTarget $TokenTarget -ToolkitVersion '9.9' -OperationLockPath $LockPath -PreviewOnly:$PreviewOnly
            [pscustomobject]@{
                Code = $code
                Calls = $script:bhubTestCalls
                Posts = @($script:bhubTestCalls | Where-Object { $_.Method -eq 'Post' } | ForEach-Object { $_.Body })
            }
        } $answer $RequestError $settings $bhubDiscovery $TokenTarget ([bool]$PreviewOnly) $MaxRows (New-BRAVOSelfTestBHubHttpError 413) $OperationLockPath)
    }

    $bhubReport = Invoke-BRAVOSelfTestBHubReport -Files $bhubDefinitionFiles
    $bhubExpectedBody = '{"toolkitVersion":"9.9","results":[' +
        '{"releaseId":7,"fileId":1,"state":"pending"},' +
        '{"releaseId":7,"fileId":2,"state":"applied","appliedAt":"2026-05-04T10:20:30Z"},' +
        '{"releaseId":7,"fileId":3,"state":"differs"},' +
        '{"releaseId":7,"fileId":4,"state":"absent"}]}'
    Test-BRAVOCondition `
        -Condition (
            $bhubReport.Code -eq 0 -and $bhubReport.Calls.Count -eq 2 -and
            $bhubReport.Calls[0].Uri -ceq 'https://bhub.example/api/agent/releases' -and
            $bhubReport.Calls[1].Uri -ceq 'https://bhub.example/api/agent/report' -and
            $bhubReport.Posts[0] -ceq $bhubExpectedBody
        ) `
        -Name 'BHub/ReportFollowsProtocol' `
        -Failure "звіт має містити стан усіх файлів і дату архіву лише для встановленого; код $($bhubReport.Code), тіло: $($bhubReport.Posts[0])"

    $bhubReport = Invoke-BRAVOSelfTestBHubReport
    Test-BRAVOCondition `
        -Condition ($bhubReport.Code -eq 0 -and $bhubReport.Posts.Count -eq 1 -and $bhubReport.Posts[0].Contains('"results":[]')) `
        -Name 'BHub/EmptyReportIsSent' `
        -Failure 'без релізів надсилається порожній звіт: лише за ним BHub бачить, що сервер на зв''язку'

    $bhubReport = Invoke-BRAVOSelfTestBHubReport -Files @(
        1..401 | ForEach-Object { New-BRAVOSelfTestBHubReleaseFile $_ "many$_.def" 'many' })
    $bhubSentIds = @($bhubReport.Posts | ForEach-Object {
        [regex]::Matches($_, '"fileId":(\d+)') | ForEach-Object { $_.Groups[1].Value }
    })
    Test-BRAVOCondition `
        -Condition ($bhubReport.Posts.Count -eq 3 -and $bhubSentIds.Count -eq 401 -and @($bhubSentIds | Select-Object -Unique).Count -eq 401) `
        -Name 'BHub/LongReportIsSentInBatches' `
        -Failure "401 файл має піти трьома частинами без втрат і повторів; частин: $($bhubReport.Posts.Count), рядків: $($bhubSentIds.Count)"

    # Відхилена частина теж є в Posts, тому рахуються лише прийняті (до 2 рядків).
    $bhubFiveFiles = @(1..5 | ForEach-Object { New-BRAVOSelfTestBHubReleaseFile $_ "many$_.def" 'many' })
    $bhubReport = Invoke-BRAVOSelfTestBHubReport -Files $bhubFiveFiles -MaxRows 2
    $bhubSentIds = @($bhubReport.Posts | ForEach-Object {
        $bhubRowIds = @([regex]::Matches($_, '"fileId":(\d+)') | ForEach-Object { $_.Groups[1].Value })
        if ($bhubRowIds.Count -le 2) { $bhubRowIds }
    })
    $bhubAlwaysTooLarge = Invoke-BRAVOSelfTestBHubReport -Files $bhubFiveFiles -MaxRows 0
    Test-BRAVOCondition `
        -Condition (
            $bhubReport.Code -eq 0 -and ($bhubSentIds -join ',') -eq '1,2,3,4,5' -and
            $bhubAlwaysTooLarge.Code -eq 52 -and $bhubAlwaysTooLarge.Posts.Count -eq 4
        ) `
        -Name 'BHub/TooLargeReportIsSplit' `
        -Failure "413 ділить частину без втрат і повторів, а на одному рядку зупиняється з кодом 52; отримано: $($bhubSentIds -join ','), коди $($bhubReport.Code), $($bhubAlwaysTooLarge.Code), спроб $($bhubAlwaysTooLarge.Posts.Count)"

    $bhubReport = Invoke-BRAVOSelfTestBHubReport -Files @(
        New-BRAVOSelfTestBHubReleaseFile 1 'report.xlsx' 'new report' -Path 'DANIO\Model\..\'
        New-BRAVOSelfTestBHubReleaseFile 2 'report.xlsx' 'new report' -Path 'DANIO\Model\#\Form\'
    )
    Test-BRAVOCondition `
        -Condition ($bhubReport.Code -eq 10 -and $bhubReport.Posts[0].Contains('"fileId":2,') -and -not $bhubReport.Posts[0].Contains('"fileId":1,')) `
        -Name 'BHub/UnknownStateIsWarningNotReported' `
        -Failure "нез'ясований файл не йде у звіт і дає код 10; код $($bhubReport.Code), тіло: $($bhubReport.Posts[0])"

    $bhubReport = Invoke-BRAVOSelfTestBHubReport -Files $bhubDefinitionFiles -PreviewOnly
    Test-BRAVOCondition `
        -Condition ($bhubReport.Code -eq 0 -and $bhubReport.Calls.Count -eq 1 -and $bhubReport.Posts.Count -eq 0) `
        -Name 'BHub/PreviewDoesNotSend' `
        -Failure '-PreviewOnly має запитати релізи, але не надсилати звіт'

    # Відповідь BHub без частини полів: такий файл не перевірено, решта йде у звіт.
    $bhubPartial = @(foreach ($bhubField in @('id', 'name', 'path', 'relDir', 'size', 'sha256')) {
        $bhubPartialFile = New-BRAVOSelfTestBHubReleaseFile 90 'nowhere.def' 'nowhere'
        $bhubPartialFile.PSObject.Properties.Remove($bhubField)
        $bhubReport = Invoke-BRAVOSelfTestBHubReport -Files (@($bhubPartialFile) + $bhubDefinitionFiles)
        '{0}:{1}:{2}' -f $bhubField, $bhubReport.Code, [regex]::Matches($bhubReport.Posts[0], '"fileId"').Count
    })
    & $bhubModule { $script:bhubTestAnswer = [pscustomobject]@{ status = 'ok' } }
    $bhubNoCounts = Invoke-BRAVOSelfTestBHubReport -Files $bhubDefinitionFiles
    & $bhubModule { $script:bhubTestAnswer = [pscustomobject]@{ accepted = 1; ignored = 0 } }
    Test-BRAVOCondition `
        -Condition (
            ($bhubPartial -join ' ') -ceq 'id:10:4 name:10:4 path:0:5 relDir:0:5 size:10:4 sha256:10:4' -and
            $bhubNoCounts.Code -eq 0 -and $bhubNoCounts.Posts.Count -eq 1
        ) `
        -Name 'BHub/MissingResponseFieldsDoNotStopReport' `
        -Failure "відсутнє поле файлу чи лічильників не має зривати звіт; отримано (поле:код:рядків): $($bhubPartial -join ' '), без лічильників код $($bhubNoCounts.Code)"

    # Під час відновлення на місці файли моделі не відкриваються; копії й
    # залишені у вільному файлі метадані звіту не зупиняють.
    $bhubLockPath = Join-Path $bhubScenarioRoot 'BRAVO_OPERATION.lock'
    $bhubLockResults = @(foreach ($bhubLockCase in @('DataRestore/held', 'Archive/held', 'DataRestore/free')) {
        $bhubLockOperation, $bhubLockState = $bhubLockCase -split '/'
        [IO.File]::WriteAllText($bhubLockPath, ('{"pid":1,"operation":"' + $bhubLockOperation + '"}'))
        $bhubLockStream = $null
        try {
            if ($bhubLockState -eq 'held') {
                $bhubLockStream = [IO.File]::Open($bhubLockPath, [IO.FileMode]::Open, [IO.FileAccess]::ReadWrite, [IO.FileShare]::Read)
            }
            $bhubReport = Invoke-BRAVOSelfTestBHubReport -Files $bhubDefinitionFiles -OperationLockPath $bhubLockPath
            '{0}:{1}:{2}' -f $bhubLockCase, $bhubReport.Code, $bhubReport.Posts.Count
        } finally {
            if ($null -ne $bhubLockStream) { $bhubLockStream.Dispose() }
        }
    })
    Test-BRAVOCondition `
        -Condition (($bhubLockResults -join ' ') -ceq 'DataRestore/held:20:0 Archive/held:0:1 DataRestore/free:0:1') `
        -Name 'BHub/WaitsForActiveDataRestoreOnly' `
        -Failure "лише активне відновлення відкладає звіт (код 20); отримано: $($bhubLockResults -join ' ')"

    # Код сервера в журналі; старіша відповідь без нього не є помилкою.
    $bhubLogs = @(
        foreach ($bhubServer in @([pscustomobject]@{ code = 'LAB-01'; name = 'test' }, [pscustomobject]@{ name = 'test' }, $null)) {
            Invoke-BRAVOSelfTestBHubReport -Server $bhubServer 6>&1 | ForEach-Object {
                if ($_ -is [Management.Automation.InformationRecord]) {
                    if ([string]$_ -like 'BHub: сервер*') { [string]$_ }
                } else { [string]$_.Code }
            }
        }
    )
    $bhubLogExpected = @("LAB-01 'test'", '0', "'test' (код не передано)", '0', "'' (код не передано)", '0')
    $bhubLogMismatches = @(0..5 | Where-Object { -not ([string]$bhubLogs[$_]).Contains($bhubLogExpected[$_]) })
    Test-BRAVOCondition `
        -Condition ($bhubLogs.Count -eq 6 -and $bhubLogMismatches.Count -eq 0) `
        -Name 'BHub/LogShowsServerCode' `
        -Failure "журнал має називати код і назву сервера, а відповідь без коду не має зривати звіт; отримано: $($bhubLogs -join ' | ')"

    $bhubDisabled = Invoke-BRAVOSelfTestBHubReport -Enabled $false
    $bhubHttp = Invoke-BRAVOSelfTestBHubReport -BaseUrl 'http://bhub.example'
    $bhubNoToken = Invoke-BRAVOSelfTestBHubReport -TokenTarget 'NONE'
    Test-BRAVOCondition `
        -Condition (
            $bhubDisabled.Code -eq 0 -and $bhubHttp.Code -eq 30 -and $bhubNoToken.Code -eq 31 -and
            ($bhubDisabled.Calls.Count + $bhubHttp.Calls.Count + $bhubNoToken.Calls.Count) -eq 0
        ) `
        -Name 'BHub/NoRequestWhenDisabledOrMisconfigured' `
        -Failure "вимкнено=0, http-адреса=30, немає токена=31, і жодного запиту; отримано: $($bhubDisabled.Code), $($bhubHttp.Code), $($bhubNoToken.Code)"

    # Завантажувач ці два значення не перевіряє: це робить сам звіт.
    $bhubInvalid = @(
        @{ BaseUrl = 'SELFTEST-BHUB-VALUE' }, @{ TimeoutSeconds = 0 }, @{ TimeoutSeconds = 601 },
        @{ TimeoutSeconds = 'SELFTEST-BHUB-VALUE' }
    ) | ForEach-Object {
        $bhubInvalidArguments = $_
        $bhubInvalidOutput = @(Invoke-BRAVOSelfTestBHubReport @bhubInvalidArguments 6>&1)
        $bhubInvalidResult = $bhubInvalidOutput | Where-Object { $null -ne $_.PSObject.Properties['Code'] }
        '{0}/{1}/{2}' -f $bhubInvalidResult.Code, @($bhubInvalidResult.Calls).Count,
            ($bhubInvalidOutput | Out-String -Width 4096).Contains('SELFTEST-BHUB-VALUE')
    }
    Test-BRAVOCondition `
        -Condition (($bhubInvalid -join ' ') -ceq '30/0/False 30/0/False 30/0/False 30/0/False') `
        -Name 'BHub/InvalidSettingsRejectedWithoutPrintingValue' `
        -Failure "хибні адреса й таймаут: код 30, без запитів і без значення в журналі; отримано (код/запити/надруковано): $($bhubInvalid -join ' ')"

    # Другий виняток не має властивості Response: під StrictMode 2.0 (його
    # вмикає сам модуль) звернення до неї напряму дало б код 90.
    $bhubRejected = Invoke-BRAVOSelfTestBHubReport -RequestError (New-BRAVOSelfTestBHubHttpError 401)
    $bhubOffline = Invoke-BRAVOSelfTestBHubReport -RequestError (New-Object Exception('offline'))
    Test-BRAVOCondition `
        -Condition ($bhubRejected.Code -eq 31 -and $bhubOffline.Code -eq 52) `
        -Name 'BHub/FailureExitCodes' `
        -Failure "401 = 31, інша помилка = 52; отримано: $($bhubRejected.Code), $($bhubOffline.Code)"

    # ===== Завдання Планувальника =====
    # Фікстура — BRAVO.config попередньої версії, без блоків BHub: інсталятор
    # завдань мусить працювати з ним, як раніше. Маркер розкладу — 01:10.
    $bhubSchedulerEnabled = New-BRAVOSelfTestSchedulerFixtureConfig `
        -BreakLimsRootViaFakeService $false -MaintenanceEnabled $false -RecoveryEnabled $false `
        -LocalOverrides @{ 'bhubSettings.Enabled' = $true }
    $bhubSchedulerLegacy = New-BRAVOSelfTestSchedulerFixtureConfig `
        -BreakLimsRootViaFakeService $false -MaintenanceEnabled $false -RecoveryEnabled $false
    $bhubFixturesToClean = @($bhubSchedulerEnabled.Root, $bhubSchedulerLegacy.Root)
    $bhubLegacyText = [IO.File]::ReadAllText($bhubSchedulerLegacy.ConfigPath, [Text.Encoding]::UTF8)
    $bhubEnabledPlan = Invoke-BRAVOSelfTestTaskInstallValidateOnly -ConfigPath $bhubSchedulerEnabled.ConfigPath
    $bhubLegacyPlan = Invoke-BRAVOSelfTestTaskInstallValidateOnly -ConfigPath $bhubSchedulerLegacy.ConfigPath
    Test-BRAVOCondition `
        -Condition ($bhubEnabledPlan.ExitCode -eq 0 -and $bhubEnabledPlan.Output.Contains('BRAVO_BHUB_REPORT') -and $bhubEnabledPlan.Output.Contains('01:10')) `
        -Name 'BHub/SchedulerTaskPlannedWhenEnabled' `
        -Failure "bhubSettings.Enabled=true має планувати BRAVO_BHUB_REPORT о 01:10; ExitCode=$($bhubEnabledPlan.ExitCode)"
    Test-BRAVOCondition `
        -Condition (
            -not $bhubLegacyText.Contains('bhubSettings') -and -not $bhubLegacyText.Contains('BHubReport') -and
            $bhubLegacyPlan.ExitCode -eq 0 -and -not $bhubLegacyPlan.Output.Contains('01:10')
        ) `
        -Name 'BHub/LegacyConfigStillInstallsTasks' `
        -Failure "BRAVO.config без блоків BHub має лишатися чинним, а завдання BHub — вимкненим; ExitCode=$($bhubLegacyPlan.ExitCode)"
} finally {
    # Підміни живуть в області модуля: повторний імпорт повертає справжні функції.
    Import-Module -Name $bhubModulePath -Force -ErrorAction SilentlyContinue
    foreach ($bhubPathToClean in @($bhubScenarioRoot) + $bhubFixturesToClean) {
        Remove-Item -LiteralPath $bhubPathToClean -Recurse -Force -ErrorAction SilentlyContinue
    }
}
}
