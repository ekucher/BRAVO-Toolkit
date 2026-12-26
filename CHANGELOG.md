# Changelog

## 5.3.0-rc.7 — 2026-12-26

Порядок оновлення не змінився, головне про `5.3.0` — у записі `5.3.0-rc.2` нижче. `configSchemaVersion` і
`stateSchemaVersion` не змінено.

### Зміни

- **Fix: невдале збереження в Configurator могло лишити сервер без `BRAVO.local.config`.** Старий файл видалявся до
  того, як на його місце ставав новий; якщо новий у цю мить тримала інша програма, наприклад антивірус, не лишалося
  жодного, а вікно казало, що файл не змінено. Тепер попередній файл лишається на місці з тими самими правами, а
  повідомлення описує справжній стан. Копія `BRAVO.local.config.bak-…` створюється, як і раніше.

## 5.3.0-rc.6 — 2026-12-26

Порядок оновлення не змінився, головне про `5.3.0` — у записі `5.3.0-rc.2` нижче. `configSchemaVersion` і
`stateSchemaVersion` не змінено.

### Зміни

- **Change: копія комплекту для відкату доступна лише адміністраторам.** `deploy\Update-BRAVOServer.ps1` створює каталог
  `.old_…` із закритими правами, а перед відкатом і відновленням перерваного оновлення їх перевіряє
  (`deploy\README.md`). `-BackupRoot` має підтримувати права NTFS.
- **Fix: пресети Configurator «Локально + SMB» і «Локально + SFTP + SMB» нічого не копіювали на SMB,** а «Локально + SMB»
  ще й лишав документи BAZA без жодної копії. Тепер пресети з SMB вмикають `SMB.ArchiveCopy`, «Локально + SMB» —
  `BAZA_APP_LOCAL` і `BAZA_WWW_LOCAL`, а пресети з SFTP вмикають `SFTP.ArchiveUpload`, якщо його раніше вимкнули.
  **Дія оператора:** якщо пресет із SMB уже застосовували, перевірте ці прапорці у вікні: оновлення їх не змінює.
- **Change: перед застосуванням пресета Configurator показує перелік «було → стане» і питає згоди.**
- **Change: Configurator попереджає, якщо документи BAZA лишаються без жодної копії,** і зберігає таку конфігурацію лише
  після явної згоди. Попередження стосується будь-якої зміни, не лише пресета. Health і Dry Run не змінено.

## 5.3.0-rc.5 — 2026-12-26

Захист моделі, коли реставрація чи відновлення обриваються. Порядок оновлення не змінився, головне про `5.3.0` — у записі
`5.3.0-rc.2` нижче. `configSchemaVersion` і `stateSchemaVersion` не змінено.

### Зміни

- **Fix: після збою `bravocmd` модель могла лишитися напівзміненою, а служби запускалися.** Цілісність визначалася лише за
  розмірами файлів. Тепер, якщо `bravocmd` завершився з помилкою або за таймаутом, модель завжди відновлюється з
  before-архіву. Якщо процес не вдалося завершити, модель не чіпають і служби не запускають (код `43`, PID у журналі).
- **Fix: `-ForceRestore` після обірваної реставрації зберігав як before-архів уже пошкоджену модель.** Тепер реставрація
  не починається (`-ForceRestore` — код `60`, нічний прогін — `10`), доки оператор не відновить модель і не видалить
  маркер. До того Maintenance не зупиняє й не запускає служби BRAVO і не видаляє архіви реставрації.
- **Fix: нічна копія після обірваного відновлення ставала найновішою придатною.** Тепер копія створюється зі статусом
  `INCOMPLETE`, кодом `40` і критичним сповіщенням; відновлення бере попередню придатну копію, старі не видаляються.
- **Fix: відновлення одного компонента знімало захист з іншого.** Після обірваної реставрації MODEL успішне відновлення
  лише BLOG запускало служби на пошкодженій моделі. Тепер `BRAVO_DATA_RESTORE.ps1 -Mode InPlace` відмовляє до будь-яких
  змін (код `30`), якщо не охоплює компоненти обірваного прогону.
- **Change: `BRAVO_DATA_RESTORE.ps1 -Mode InPlace` попереджає до підтвердження,** які програми (BIS) відкриті й будуть
  закриті примусово, і що інші компоненти лишаться поточними, якщо відновлюється лише частина. Код завершення не змінено.
- **Change: Health попереджає, якщо успішного ремонту моделі не було понад 16 діб** (код `10`). Без дати останнього
  ремонту, з вимкненою службою BRAVO чи вимкненим плановим обслуговуванням попередження немає.
- **Docs:** в `OPERATIONS.md`, розділ `43`, додано покрокове ручне відновлення MODEL з before-архіву.

## 5.3.0-rc.4 — 2026-12-25

Виправлення після другого незалежного рев'ю, головне — у скрипті оновлення. Порядок оновлення не змінився, головне
про `5.3.0` — у записі `5.3.0-rc.2` нижче. `configSchemaVersion` і `stateSchemaVersion` не змінено.

### Зміни

- **Fix: оновлення копіювало разом із комплектом усі резервні копії баз.** За типового `BackupRoot = ""` вони лежать у
  каталозі комплекту, тож копія перед заміною займала стільки ж місця, скільки всі архіви, на тому самому диску. Тепер
  `deploy\Update-BRAVOServer.ps1` копіює лише комплект і конфігурацію, перевіряє вільне місце до вимкнення завдань і
  прибирає власну часткову копію, якщо копіювання не вдалося.
- **Fix: після невдалого відкату завдання BRAVO вмикалися на непідтвердженому комплекті.** Тепер вони лишаються
  вимкненими, код `2`; скрипт прямо каже, що резервних копій не буде, доки комплект не відновлено, і як це зробити.
- **Change: реставрація моделі скасовується, якщо BIS знову відкрили під час архівації** (код `60`). Перевірка
  повторюється безпосередньо перед `bravocmd`; служби повертаються, спроба не витрачається.
  Причина тепер є в сповіщенні.
- **Fix: відносні шляхи в `deploy\Update-BRAVOServer.ps1`** (`-ZipPath`, `-BackupRoot`, `-RuntimeRoot`, `-StagingRoot`)
  зводяться до повних ще до підняття прав; раніше після нього вони вказували на інший каталог.
- **Docs:** у `README.md` з прикладу відновлення через SFTP прибрано `-ConfigPath ".\BRAVO.config"`: у новому встановленні
  цього файла немає, і команда завершувалася кодом `30`.

## 5.3.0-rc.3 — 2026-12-24

Виправлення після незалежного рев'ю `5.3.0-rc.2`. Порядок оновлення не змінився, головне про `5.3.0` — у записі
`5.3.0-rc.2` нижче. `configSchemaVersion` і `stateSchemaVersion` не змінено.

### Зміни

- **Fix: реставрація скасовувалась, хоча BIS уже закривалась.** Maintenance перевіряв перелік процесів одразу після
  завершення BIS і приймав процес, що ще звільняв пам'ять, за незакритий: код `60`, реставрації немає. Тепер перевірка
  чекає зникнення закритих нею процесів до 15 с. BIS, яку відкрили знову, як і раніше, зупиняє реставрацію.
- **Fix: після знеструмлення під час нічного Maintenance служби BRAVO могли не працювати до 4 год.** Їх чекав лише
  Health. Тепер їх піднімає `BRAVO_SERVICE_RECOVERY` на найближчому запуску (через 5 хв після старту Windows). Прогін,
  перерваний посеред реставрації, як і раніше, вимагає ручного відновлення; служби `Disabled` не чіпаються. Позначка
  «триває реставрація» тепер гарантовано записана на диск до її початку, інакше реставрація не починається.
- **Change: `BRAVO_SERVICE_RECOVERY` пише в `RECOVER_PAUSE.log`, що повернула службам типи запуску** після аварійного
  прогону; якщо повернути не вдалося, надходить сповіщення.
- **Fix: зайнятий trace-файл не робить відновлення служби невдалим.** `BRAVO_SERVICE_RECOVERY` піднімає службу й
  завершується з попередженням (код `10`), файл лишається для нічного Maintenance.
- **Fix: `BRAVO_RESTORE_VERIFY` вважав помилкою компонент, якого в копії законно немає.** Перевіряється склад саме
  обраної копії: компонент не встановлений — `SKIPPED`, джерело було порожнє — попередження (код `10`). Відсутність без
  причини в manifest, manifest до 5.3 і явний `-Component` відсутнього компонента — `FAIL`, як і раніше.
- **Fix: очищення старих копій могло видалити останні копії компонента.** Якщо увімкненого компонента немає в новіших
  захищених копіях, останні `minimumRetainedVerifiedBackups` перевірених копій, де він є, лишаються.
- **Change: `BRAVO_DATA_RESTORE.ps1 -Component All` попереджає про компоненти, яких у копії немає,** до підтвердження, у
  журналі, підсумку й сповіщенні, з порадою обрати старішу копію. Код завершення не змінено.
- **Change: оновлення зупиняється, якщо `discoverySettings.*` у `BRAVO.config` і `BRAVO.local.config` різні.** 5.2.x
  діяла за першим файлом, 5.3 — за другим, тож після оновлення мовчки архівувався б інший каталог. Скрипт називає ключ і
  обидва значення; `-AcceptConfigDefaults` цього не обходить.
- **Change: оновлення попереджає про ключі `BRAVO.local.config`, які 5.3 не застосовує,** і називає первинні.
- **Fix: на сервері з 5.3 залишений `BRAVO.config` впливав на оновлення.** Папку й імена завдань, operation lock і поріг
  вільного місця скрипт брав із нього, а не з чинної конфігурації.
- **Fix: завдання в іншій папці Планувальника.** Якщо новий комплект реєструє завдання не там, де встановлений, на час
  заміни вимикаються завдання обох папок; повернення й відкат теж охоплюють обидві. Завдання комплекту в старій папці
  після успіху лишаються вимкненими, скрипт називає їх.
- **Fix: Конфігуратор не відкривався, коли список мав один елемент або був порожній,** і коли `LIMSRoot` чи `BackupRoot`
  задано лише в `BRAVO.local.config`. Десяткова кома в числовому полі тепер відхиляється з поясненням: раніше `1,5`
  читалося як `15`.
- **Docs:** у `README.md` основний шлях оновлення — `deploy\Update-BRAVOServer.ps1`, ручна заміна файлів описана як
  виняток; в `OPERATIONS.md` службі спершу ставлять `Disabled`, потім її зупиняють.

## 5.3.0-rc.2 — 2026-12-24

Перший кандидат циклу 5.3.0, що йде на приймання: `v5.3.0-rc.1` (2026-08-26) приймання не проходив, після нього цикл
повернуто в розробку (`RELEASE_POLICY.md`, розділ 20). `configSchemaVersion` і `stateSchemaVersion` не змінено.

### Головне в 5.3.0

Оновлення з `5.2.4`–`5.2.7`. Порядок дій, перевірки й відкат —
[нотатки оновлення](docs/BRAVO_526_TO_530_UPGRADE_NOTES.md). Повний перелік змін — записи нижче.

**Зробити**

- До оновлення перенести налаштування сервера в `BRAVO.local.config`: `BRAVO.config` у 5.3 не читається.
- Оновлювати новим скриптом `deploy\Update-BRAVOServer.ps1` із розпакованого комплекту 5.3.0; `-Tag` обов'язковий.
- Службам, зупиненим навмисно, поставити тип запуску `Disabled`: решту BRAVO запускає сам.
- Після оновлення перевірити нові завдання й перший нічний прогін.

**Нове**

- Скрипт оновлення: перевірки до змін, резервна копія комплекту, автоматичний відкат і відновлення після
  перерваного оновлення.
- Завдання `BRAVO_RESTORE_VERIFY` (щотижнева перевірка відновлення), `BRAVO_SERVICE_RECOVERY` (запуск впалих
  служб), `BRAVO_ARCHIV_CATCHUP` (пропущена нічна копія).
- Перевірка відновлення враховує вільне місце перед розпакуванням.
- Сповіщення показують стан кожного етапу, навіть коли частина завершилась помилкою.
- Звітування на дашборд BSYSTEM Operations, типово вимкнене. Коли його ввімкнено, з'являється завдання
  `BRAVO_OPERATIONS_HEARTBEAT`.

**Змінилося в поведінці**

- `Disabled` означає «вимкнено навмисно». Зупинену службу з іншим типом запуску BRAVO вважає впалою.
- Сервери робочого часу (`BootRestoreMode = 'HoldServices'`): BRAVO Web теж стартує із затримкою, тож служби
  не піднімаються раніше за пропущену реставрацію.
- Авто-архівування змінених файлів BAZA: код `0` і попередження (у `5.2.x` — `50`).
- `-SyncBAZA` не дзеркалить каталог поверх SFTP (з `5.2.7`; `5.2.6` і старіші дзеркалили).
- Після оновлення з `5.2.6` і старіших перший цикл BAZA виконує одну повну звірку з SFTP і може тривати довго.

Перед оновленням прочитайте також
[відомі обмеження 5.3.0](docs/BRAVO_526_TO_530_UPGRADE_NOTES.md#7-відомі-обмеження-530).

### Зміни

- **Fix: self-test на сервері без `git` обривав розділ перевірок.** Дві фікстури провенансу викликали `git`, не
  перевіривши, чи він є: `BRAVO_SELF_TEST.ps1` завершувався з одним `[FAIL]`, а решта перевірок розділу не виконувалась.
  Через це зупинявся б і `deploy\Install-BRAVOServer.ps1` без `-SkipSelfTest`. Тепер такі перевірки позначаються
  `[НЕДОСТУПНО]`. Збирання релізу перевіряє розпакований комплект без `git`.
- **Fix: `deploy\Install-BRAVOServer.ps1` без `-Tag` ставив `5.2.4` навіть із комплекту новішої версії.** Типового
  значення більше немає: без `-Tag` інсталятор зупиняється до будь-яких змін. Self-test: `Deploy/InstallerRequiresTag`.
- **Change: `deploy\Update-BRAVOServer.ps1` вимагає `-Tag` і не ставить нижчу версію.** Без `-Tag` і з цільовою
  версією, нижчою за встановлену чи вже запущену на сервері (з урахуванням `-dev.N`/`-rc.N`), скрипт зупиняється
  без змін. Свідомий відкат — `BRAVO_ALLOW_DOWNGRADE=1`.
- **Fix: після перерваного оновлення завдання реєструються з відновленого комплекту.** Раніше поверталися лише файли, а
  завдання могли лишитися з параметрами нової версії. Якщо вимкнене до оновлення завдання не вдалося знову вимкнути,
  позначка лишається, і наступний запуск його вимикає. Self-test: `Deploy/InterruptedUpdateReregistersRestoredTasks`,
  `Deploy/FailedDisableKeepsMarkerForRetry`.
- **Change: `Update-BRAVOServer.ps1` спершу перевіряє встановлений комплект.** Якщо його `BRAVO_SETUP -ValidateOnly`
  не проходить ще до оновлення, скрипт зупиняється без змін (код `1`); `-Force` продовжує свідомо. Якщо після відкату
  файли відновлено, а не пройшла лише перевірка, повідомлення каже саме це. Self-test:
  `Deploy/InstalledKitMustValidateBeforeUpdate`.
- **Fix: після невдалого оновлення нові завдання не лишаються вимкненими в Планувальнику.** Відкат видаляє завдання,
  які вперше зареєструвала нова версія, тож наступне успішне оновлення вмикає дозапуск копій, перевірку відновлення й
  підняття служб. Self-test: `Deploy/RollbackRemovesNewTasksSoNextUpdateEnablesThem`.
- **Change: перерване посеред заміни оновлення наступний запуск відновлює сам.** За цілого backup файли повертаються
  точно, інакше runtime не чіпається й виводиться один блок команд. Якщо після оновлення архівація вимкнена, підсумок
  прямо це каже. Завдання в корені Планувальника з іменем без `BRAVO` теж зупиняються на час заміни. Self-test:
  `Deploy/InterruptedReplaceIsRestoredExactlyFromConfirmedBackup`, `Deploy/RootTaskFolderIncludesConfiguredNamesOnly`.
- **Change: `Update-BRAVOServer.ps1` на час оновлення вимикає завдання BRAVO й займає operation lock.** Якщо операція
  виконується, оновлення не починається. Завдання лишаються вимкненими до проходження обох перевірок; після успіху,
  відкату чи помилки вони повертаються, вимкнені до оновлення — ні. Якщо сервер уже записав вищу версію, ніж
  відновлений комплект, завдання лишаються вимкненими, код `2`. Preflight попереджає про змінений встановлений комплект. Перерване оновлення наступний запуск бачить за позначкою в `%ProgramFiles%`
  (`deploy/README.md`). Код `2` тепер означає будь-яку потребу ручного втручання. Беріть `deploy\` цілком.
  Self-test: `Deploy/TargetVersionOrderHonoursPrerelease`, `Deploy/QuiesceRestoresOnlyEnabledAndKeepsSetupDecision`,
  `Deploy/InterruptedReplaceKeepsTasksDisabled`.
- **Change: Operations: регулярний heartbeat за розкладом.** При `operationsReportingSettings.Enabled = $true`
  `BRAVO_TASKS_INSTALL.ps1` створює `BRAVO_OPERATIONS_HEARTBEAT` (кожні 30 хв,
  `schedulerSettings.OperationsHeartbeat.RepeatEveryMinutes`, 5..60; SYSTEM); при `$false` наявне завдання
  вимикається. Типово вимкнено. Увімкнення й перевірка — `OPERATIONS.md`, «BSYSTEM Operations». Self-test:
  `ConfigLoader/OperationsHeartbeat*`, `Operations/HeartbeatTaskDefinition`.
- **Change: Operations: більше даних для дашборду.** Кожна подія несе `bravoVersion`; події Maintenance і Health —
  `exitCode`; знімок служб — `name`, `status`, `startMode`; усі події `-SyncBAZA`, зокрема ранні виходи, —
  `syncBaza=true`; події й heartbeat — `serverProfile` (`working-hours` / `always-on`). Поля додаткові: елементи, що вже лежать у черзі, надсилаються як є. Self-test:
  `Operations/EventEnvelopeCarriesVersionAndOldItemsStillDrain`, `Operations/ServiceSnapshotShape`.
- **Fix: Operations: кожен прогін heartbeat без надсилання пише причину в журнал**, а знімок служб не містить не
  встановлених служб. Self-test: `Operations/HeartbeatSkipIsAlwaysLogged`, `Operations/ServiceSnapshotShape`.
- **Fix: Operations: heartbeat не ставиться в локальну чергу** (накопичення витісняло б події копій); запити з
  секретними заголовками не виконують редиректів; отримання API-ключа захищене міжпроцесним локом, щоб два
  процеси не скасовували ключі один одного. Self-test: `Operations/HeartbeatIsNeverQueued`,
  `Operations/RedirectIsNotFollowed`, `Operations/ApiKeyFetchIsSerialized`.
- **Fix: Operations: події з Archive, Health і Maintenance не знаходили API-ключ і лишались у черзі.** Модуль не
  імпортував Credential Manager і TLS. Self-test: `Operations/ImportChain*SeesDependencies`.
- **Fix: щотижнева перевірка відновлюваності (`BRAVO_RESTORE_VERIFY`) більше не може заповнити системний диск.** Перед
  розпакуванням кожного компонента визначається його розпакований розмір: після розпакування на диску
  має лишитися не менше `maintenanceSettings.Limits.MinimumFreeSpaceGB`. Коли на диску `%ProgramData%` не вміщується,
  компонент розпаковується в `<BackupRoot>\RESTORE_DRILL` (лише локальний фіксований диск). Якщо не вміщується ніде
  або розмір не визначено, компонент перевіряється лише `7za t`, результат — `WARN` (код 10) з тим, скільки треба і скільки є,
  а дата останньої успішної перевірки не оновлюється. Self-test: `RestoreDrill/*`.
- **Fix: видно, коли сервер працює на вбудованих дефолтах замість своїх налаштувань.** Якщо поруч лежить
  `BRAVO.config`, а `BRAVO.local.config` немає, Archive, Maintenance і Health пишуть `WARNING` у журнал з дією, а
  звіт чи алерт Health містить це попередження (Health завершується кодом 10, якщо немає тяжчого). Код завершення
  Archive й Maintenance не змінюється. Self-test: `ConfigLoader/IgnoredLegacyConfigWarningOnlyWithoutLocalConfig`,
  `Health/IgnoredLegacyConfigIsReported`.
- **Fix: Scheduler: на сервері робочого часу (`HoldServices`) BRAVO Web теж стартує із затримкою.** Вона залежить від
  BRAVO, тому Windows піднімала BRAVO одразу після старту, раніше за `BRAVO_RESTORE_RECOVERY`, і користувачі могли
  зайти в програму до реставрації. `Disabled` і `Manual` не змінюються; на серверах 24/7 тип запуску BRAVO Web не
  чіпається. Після оновлення виконайте `BRAVO_TASKS_INSTALL.ps1`. Self-test: `BootRestore/HoldServicesIncludesBravoWeb`.
- **Fix: операція BRAVO, запущена під час старту служби BRAVO, більше не завершується помилкою конфігурації.** Поки
  служба запускається, Windows повертає її коротке ім'я замість повної назви, і корінь LIMS не визначався. Через це
  `BRAVO_RESTORE_RECOVERY` після старту сервера міг не виконати пропущену реставрацію й не лишити журналу. Назва тепер
  береться з реєстру. Помилка конфігурації Maintenance зберігає код `30` (ставав `90`), а її текст називає причину.
  Self-test: `Discovery/PendingServiceKeepsRegisteredDisplayName`, `Maintenance/ConfigurationFailureKeepsExitCode30`.
- **Fix: Maintenance: Recovery не перезапускає служби, коли реставрацію цього тижня вже виконано примусово.**
  Такий слот вважався пропущеним: `-RunMissedRestoreOnly` (зокрема `BRAVO_RESTORE_RECOVERY` після старту сервера з
  `HoldServices`) зупиняв і запускав служби, хоча реставрації не робив, а recovery guard повідомляв про «не виконану»
  реставрацію. Self-test: `Maintenance/RecoverySkipsServiceCycleWhenWeeklyQuotaConsumed`,
  `ServiceRecovery/RecoveryGuardDoesNotReportQuotaCoveredRestore`.
- **Fix: Maintenance: status-файл показує і невиконане обслуговування (#598, #478).** Зайнятий lock, зміна типів служб
  під час очікування й Recovery за працюючих служб пишуть `WARNINGS` (код 20), заблокована автоматична реставрація —
  `WARNINGS` (код 10); раніше лишалося старе «OK». Такий запис не затирає `ERROR` і новіший результат іншого прогону.
  Схема файла не змінилася. Self-test: `Status/WeakerResultKeepsErrorAndNewerRun`,
  `Status/MaintenanceLockExitsRecordDeferredRun`, `Status/EveryEarlyExitWritesStatusOrIsExempt`.
- **Change: Maintenance: severity події Operations береться з `BRAVO.ExitCodes` (#479).** Відмова обслуговування
  (коди 40/41/43/60) тепер `ERROR`, як в Archive, а не `CRITICAL`; `CRITICAL` лишається за порушенням безпеки й
  цілісності. Сповіщення в Slack/Discord не змінилися. Self-test: `Status/FinalEventSeverityComesFromExitCodes`.
- **Fix: сповіщення називають подію й установу.** Сповіщення про служби мають власний заголовок і дію
  («СЛУЖБУ BRAVO ВІДНОВЛЕНО», «… НЕ ВДАЛОСЯ ПІДНЯТИ», «… ЦИКЛІЧНО ПАДАЄ») замість загального «ПОТРІБНА ДІЯ»,
  не повторюють шлях журналу й поважають `NotificationRouting`. Сповіщення `BRAVO_RESTORE_TEST` підписане назвою
  установи з Credential Manager, а не `УСТАНОВА [00000000]`. Подія Windows у тексті названа останньою, а не причиною. Self-test:
  `Maintenance/ServiceNotificationKeepsOwnTitleAndAction`, `RestoreDrill/UsesConfiguredInstitution`.
- **Fix: Maintenance: службу, яка не запустилася після нічного обслуговування, далі піднімає задача відновлення (#314).**
  Раніше ownership-маркер затуляв її, і наступну спробу робив лише Health — до 4 год простою. Маркер аварійно
  перерваного прогону, як і раніше, опрацьовує Health. Self-test: `ServiceRecovery/NightlyStartFailureLeavesRetryToRecoveryTask`.
- **Fix: Maintenance: журнал відновлення служб показує код завершення служби (#314).** `ExitCode` був порожній або
  «невідомий»: модуль `BRAVO.System` не бачив функції читання WMI. На запуск служб це не впливало. Self-test:
  `ServiceRecovery/SystemModuleReadsServiceExitCodeByItself`.
- **Change: Maintenance: служби, які не запустилися разом із Windows, BRAVO піднімає через 5 хв (було 10) (#314).**
  Правило не змінилося: `Disabled` — навмисне вимкнення, кожну іншу службу, що стоїть, BRAVO запускає в порядку
  `BRAVO` → `exchangAPI` → `BRAVO Web`. `OPERATIONS.md` описує, як вимкнути служби на час оновлення LIMS/VetOffice.
  Після оновлення комплекту виконайте `BRAVO_TASKS_INSTALL.ps1`. Self-test:
  `ServiceRecovery/RecoverServicesAfterBootStartsInOrder`, `ServiceRecovery/RecoverServicesAfterBootDisabledUntouched`.
- **Fix: Archive: синхронізація BAZA без налаштованих виключень аварійно завершувалась (код `90`).** Дефект з'явився
  разом із виключеннями #561 і зачіпав `-SyncBAZA` та нічний прогін у типовій конфігурації: порожній список ставав
  `$null`, і перевірка `.Count` падала під StrictMode. Стабільні версії 5.2.x не зачеплено. Тести `-SyncBAZA` тепер
  виконуються під StrictMode, як робочий запуск.
- **Change: Archive: результат і тривалість перевірки розміру — у журналі (#573).** Один рядок `INFO` на компонент:
  розмір, медіана попередніх архівів, відхилення, тривалість. Раніше без аномалії перевірка нічого не писала.
  Self-test: `SizeSanity/LogLineShowsResultAndDuration`.
- **Change: DataRestore: відмова через типовий staging підказує `-StagingPath`.** Коли `BackupRoot` лежить у каталозі
  комплекту, `-Source SFTP` без `-StagingPath` завершується кодом `30`, як і раніше, але тепер повідомлення називає
  параметр і наводить приклад. Self-test: `DataRestore/DefaultStagingRejectionNamesStagingPath`.
- **Fix: `BRAVO_BAZA_RECONCILE.ps1` показував у заголовку типову назву установи** замість збереженої в Credential
  Manager. Self-test: `BazaSync/ReconcileHeaderUsesConfiguredInstitution`.
- **Fix: Archive: `-SyncBAZA` мовчав про збій періодичного Full Audit** (перенесено з `5.2.7`). Тепер у журналі є
  `WARNING` «Full Audit не виконано» з причиною. Статус циклу й код завершення не змінено: наступний цикл повторить
  аудит. Self-test: `BazaSync/SyncBazaPeriodicAuditFailureIsLogged`.
- **Fix: self-test на сервері без `git` давав хибний `FAIL`.** `ci/Test-BRAVOReleasePolicy.ps1` викликав `git` без
  перевірки, чи він установлений. Для розпакованого комплекту звірка провенансу тепер пропускається з повідомленням;
  репозиторій без доступного `git` лишається відмовою. Self-test: `ReleasePolicy/MissingGitSkipsOnlyUnpackedBundle`.
- **Fix: BazaSync: каталоги BAZA, яких немає на SFTP, вважались переданими** (перенесено з `5.2.7`). Для відсутнього
  каталогу WinSCP повертає одну різницю без переліку файлів, а Full Audit її пропускав: файли каталогу отримували
  `Verified` і ніколи не передавались, а Health показував актуальну копію. Тепер вони передаються, крім виключених
  (#561), а різниця, яку не вдалося зіставити з файлами, завершує Full Audit помилкою. Стан, записаний версіями до
  `5.2.7`, отримує одну позачергову Full Audit незалежно від `FullAuditEveryDays` і `FullAuditEnabled` (додаткове поле
  стану `AuditRulesVersion`, `stateSchemaVersion` не змінено). Якщо файл тоді був виключений або відсутній локально,
  звірка повториться, коли він знову потрапить до синхронізації. Self-test:
  `BazaSync/FullAuditMissingDirectoryMarksItsFilesPending`, `BazaSync/ExclusionAppliesInsideMissingRemoteDirectory`,
  `BazaSync/OldAuditRulesStateForcesOneFullAudit`, `BazaSync/UnseenOldVerifiedIsAuditedWhenVisibleAgain`.
- **Fix: BazaSync, Maintenance: після обриву передачі копія могла стати сумішшю двох версій файла** (перенесено з
  `5.2.7`). WinSCP продовжував залишок `.filepart`, не звіряючи його з локальним файлом. Тепер залишок видаляється
  перед передачею, і файл передається з початку; якщо видалити не вдалося, файл не передається. Те саме для добових
  журнальних архівів Maintenance. Явного `BAZA.Mode = "Legacy"` не стосується. Уже зіпсовані копії автоматично не
  виправляються — `OPERATIONS.md`. Self-test: `BazaSync/StaleFilepartIsNotMixedIntoNewVersion`,
  `TraceArchive/SftpStalePartialIsRemovedBeforeTransfer`.
- **Docs: відновлення з SFTP потребує `-StagingPath`, коли `BackupRoot` лежить у каталозі комплекту** — `README.md`.
- **Change: сповіщення про задовгі імена файлів BAZA більше не повторюється щоциклу.** Раніше той самий перелік
  надсилався кожні 4 години. Тепер сповіщення йде одразу, коли перелік змінився, а про незмінний нагадує раз на добу:
  у типовому режимі BAZA — алерт Health, якщо задовгі імена є єдиною проблемою; у `BAZA.Mode = "Legacy"` — також
  окреме сповіщення Archive, спільне для нічного прогону й `-SyncBAZA`. З будь-якою іншою проблемою алерт Health
  повторюється за `RepeatAlertAfterHours`, як раніше. Обмеження діє лише після успішної доставки; відсутній або
  пошкоджений стан означає «надсилати». Статус Health, коди завершення, журнал і подія Operations не змінено. Стан
  Archive — `BRAVO_INCOMPATIBLE_NAMES_ALERT_<компонент>.json` у каталозі стану. Якщо процес Archive примусово
  зупинено під час синхронізації, перелік є лише в журналі. Self-test:
  `Archive/IncompatibleNamesAlertRepeatsOncePerDay`, `Health/IncompatibleNamesAlertRepeatsOncePerDay`.
- **Fix: Maintenance: другий збійний етап показувався як успішний.** Після першої критичної помилки стан наступних
  етапів рахувався без урахування їхніх власних помилок. Код завершення не змінено. Self-test:
  `Maintenance/SecondFailedStageIsNotShownAsSuccess`.
- **Fix: сповіщення показують стан кожного етапу, навіть якщо частина з них завершилась помилкою.** Раніше за помилки
  стан решти етапів був невідомий. Тепер алерт Health містить блок «Стан перевірок», Maintenance — «Стан етапів» із
  пропущеними й невиконаними етапами (також у сповіщеннях про нестачу місця та дострокове завершення), відновлення
  даних — «Стан компонентів», а сповіщення про несумісні імена BAZA надсилається після синхронізації разом зі станом
  етапів. Подробиці про місце на диску більше не відкидають решту повідомлення; один задовгий рядок вкорочується сам,
  а не забирає все після себе. Обробка trace і передача її архіву — окремі рядки, а збійний етап не показує деталь
  успіху замість причини. Виправлено значки `:gear:` і `:information_source:` у Discord. Коди завершення й маршрути
  сповіщень не змінено. Self-test: `Notifications/StageLinesShowEveryStage`,
  `Notifications/LongLineDoesNotDropFollowingLines`, `Maintenance/SpaceAlertKeepsStageBlock`,
  `Health/AlertShowsEveryCheckState`, `DataRestore/NotificationShowsEveryComponentState`,
  `Archive/IncompatibleNamesAlertSentOnceAfterStages`.
- **Fix: Archive: `-SyncBAZA` мовчки архівував змінені файли BAZA.** Цикл `MUTATION_AUTO_ARCHIVED` завершується кодом
  `0` (#285, не змінено), запис прибирається зі стану, тож пізніший Health нічого не бачить, а подія Operations має
  рівень `SUCCESS` без імен файлів. `THREAT_MODEL.md` обіцяв повідомлення про кожне архівування. Тепер `-SyncBAZA`
  надсилає сповіщення `WARNING`, одне на компонент у циклі, який заархівував, також разом зі статусами
  `REMOTE_CONFLICT`, `AUDIT_DRIFT`, `INCOMPATIBLE_NAME` (#293) і за часткового збою. Збій сповіщення не змінює
  результат.
- **Fix: Archive, Health: нічний прогін і Health теж повідомляють про архівування змінених файлів BAZA.** Раніше
  вони лишали тільки рядок `INFO` у журналі. Тепер подія входить у звіт або алерт Health того самого прогону
  (звіт стає «СПРАВНО, Є ПОПЕРЕДЖЕННЯ» і йде маршрутом `WARNING`); якщо жоден із них не йде, Health надсилає одне
  окреме `WARNING`, а коли Health вимкнено чи відкладено — `BRAVO_ARCHIV`. Коди завершення, статуси й стан Health не
  змінено, зокрема коли сповіщення не доставлено. Текст події й надсилання має одна реалізація в `BRAVO.BazaSync`;
  нових ключів конфігурації немає. Подія не витісняє з алерту опису інших проблем: якщо вона не вміщується в межу
  довжини, її надіслано окремо; невдалих перейменувань у сповіщенні названо до трьох, усі — у журналі. Збій Health
  після власної синхронізації BAZA події не губить. Self-test: `Health/BazaAutoArchiveNotifiedOnce[*]`,
  `Health/BazaAutoArchiveNeverDisplacesProblemsAtLimit[*]`, `BazaSync/AutoArchive*`,
  `Health/BazaAutoArchiveShownInSuccessReport`, `BazaSync/NightlyAutoArchive*`.
- **Fix: Archive: рядок помилки BAZA губив причини.** Для `MUTATION_VIOLATION` текст двигуна (зокрема «не вдалося
  зберегти стан») і причина невдалого перейменування замінювались загальною фразою. Тепер вони лишаються, а інші
  категорії циклу (конфлікти, розбіжності аудиту, несумісні імена) додаються кількістю. Збій запису стану більше не
  витісняє шляхи `REMOTE_CONFLICT`, `AUDIT_DRIFT` та `INCOMPATIBLE_NAME`.
- **Fix: BazaSync: пропущені приховані й системні файли не лишали сліду.** Їх, як і раніше, не передано, але журнал
  `BRAVO_ARCHIV` називає кількість і до трьох прикладів рядком `INFO`. Виключені за `Exclusions` не рахуються.
- **Docs: порядок дій для `AUDIT_DRIFT` після зміни файлу перед Full Audit.** Такий файл не архівується автоматично й
  не показується в `BRAVO_BAZA_RECONCILE.ps1`; `OPERATIONS.md` описує розблокування. Поведінку двигуна не змінено.
- **Test: матриця `-SyncBAZA` падала на хості без `LongPathsEnabled`.** Ім'я на 254 символи перевищувало `MAX_PATH`;
  тепер ліміт у байтах перевіряє коротше ім'я кирилицею.
- **Fix: файли BAZA з `[` в імені не потрапляли в хмару (регресія #366, PR #403).** WinSCP читає `[...]` як маску лише в remote-шляхах; у локальному шляху `PutFiles` шаблони — тільки `*` і `?`. Екранований `doc[[]1].txt` WinSCP шукав буквально, і передача щоразу падала: цикл BAZA лишався `INCOMPLETE`, Health — `CRITICAL`, код завершення — `50`. Тепер upload BAZA і публікація trace-архівів передають локальний шлях без змін; екранування remote-шляхів `RemoveFiles` і `MoveFile` збережено. Випущені версії цієї регресії не мають. Self-test: `BazaSync/UploadPassesLiteralLocalPathToWinSCP`, `TraceArchive/SftpPublishEscapesWinSCPFileMasks`; тестова модель WinSCP тепер відрізняє локальні шляхи від remote.
- **CI: гейти `TOOLS_MANIFEST.json` і `RUNTIME_MANIFEST.json` не падали за розбіжності.** Скрипти маніфестів без `-Apply` завжди завершувались кодом 0. Новий ключ `-FailOnDrift` повертає код 2; його використовують `ci.yml` і `ci/New-BRAVOReleaseArtifact.ps1`. Без ключа поведінка та сама. У `ci.yml` невдала перевірка додає анотацію `::error::` із назвою маніфесту й кодом. Self-test: `ReleasePolicy/ManifestDriftExitCode[*]`, `ReleasePolicy/ManifestGatesFailOnDrift`.
- **Fix: `Documentation/InlineReferencesResolve` завжди падала в комплекті без `.git` (#575).** Self-test створює `LOGS\HELPERS` ще до цієї перевірки, а гілка без git вважала `LOGS` каталогом комплекту, тож згадка runtime-шляху в README давала хибний FAIL, і `deploy/Install-BRAVOServer.ps1` зупинявся на кроці self-test. Перелік файлів без git тепер пропускає runtime-каталоги кореня з `.gitignore`, як це робить `git ls-files`.
- **CI: у `release-artifact.yml` право запису має лише окрема задача прикріплення до Release.** Складання й self-test працюють із `contents: read`; паралельні прогони одного тега не перетинаються.
- **CI: `release-artifact.yml` запускає повний `BRAVO_SELF_TEST.ps1` у двох розкладках (OD-36, #556).** Перший
  прогін — на checkout того самого коміта: guard-и `Framework/AffectedChangedPath.RealScenariosRunOnCi` і
  `Framework/AffectedRunner.RealScenariosRunOnCi` на GitHub Actions вимагають `.git`. Другий — у
  `artifacts\release\staging` без `.git`, тобто в розкладці, яку отримує оператор: дефекти на кшталт #575 видно
  лише там. Порядок: checkout, перевірки (HEAD — 40-символьний SHA, чисте дерево разом з untracked, немає
  `artifacts`), self-test на checkout і його лог, збирання, звірка `archiveCommit` у `release-manifest.json` з
  комітом, що пройшов self-test (порожнє значення — помилка), self-test комплекту і його лог (обидва логи
  вивантажуються завжди), upload-artifact, attach. Задача `attach` перед прикріпленням звіряє SHA-256 архіву з
  `.sha256` і `release-manifest.json`, а тег і коміт — з подією запуску (fail closed). Integrity-маніфести,
  `BRAVO_RUNTIME_GUARD.ps1`, `AGENT_FILES_IN_ARTIFACT` і cutover-гейти лишаються на staging у builder-і.
  Guard-и self-test не змінено. Зміну ще не перевірено прогоном workflow: `workflow_dispatch` потребує
  окремого дозволу власника, а на `developer` крок збирання падає з `PROVENANCE_STALE`, якщо HEAD не є
  комітом-штампом, тож повний конвеєр перевіряється лише на ref підготовки релізу.
- **CI: `config-parity.yml` і `config-v2-pilot-artifact.yml` отримали `permissions: contents: read` і `timeout-minutes: 30`.** Раніше права залежали від налаштування репозиторію, а межа часу була 360 хв.
- **Test: завантаження архіву з SFTP під час відновлення даних.** Функція завантаження архіву й sidecar у `BRAVO.DataRestore` не мала жодного поведінкового тесту; додано сценарії успіху й відмов зі стабом WinSCP. Runtime-код не змінено.
- **Fix: запис dead-letter Operations падав на MAX_PATH (#574).** Тимчасове ім'я атомарного запису містило ім'я цілі й було на 38 символів довшим за неї, тож на хості без `LongPathsEnabled` подія лишалась в outbox. Тепер ім'я завжди має 37 символів. Self-test: `Operations/AtomicWriteTemporaryNameIndependentOfTargetLength`.
- **Fix: черга Operations губила події через помилки адреси, проксі чи зайнятий файл.** HTTP 403/404/405/407 більше не переносять усю чергу в dead-letter: подія лишається в outbox до наступного дренажу, а журнал називає HTTP-код і радить перевірити `ApiBaseUrl` або проксі. Файл outbox, який зараз не читається, не видаляється й не рахується втраченим. Self-test: `Operations/EndpointError*KeepsQueueInOutbox`, `Operations/EndpointError*LogNamesStatus`, `Operations/UnreadableOutboxFileIsKeptAndNotCountedAsLost`.
- **Fix: недоставлене сповіщення змінювало результат `BRAVO_RESTORE_TEST.ps1`.** Успішний drill завершувався кодом `10` із хибним поясненням «немає верифікованого backup». Тепер збій доставки лише попереджає в консолі й журналі `LOGS\HELPERS`; з `-AsJson` попередження йдуть тільки в журнал, а stdout лишається чистим JSON. Self-test: `RestoreDrill/NotificationFailureDoesNotChangeResult`, `RestoreDrill/DeliveryFailureKeepsJsonStdoutClean`, `RestoreDrill/DeliveryFailureIsVisibleInConsole`.
- **Fix: `BRAVO_MAINTENANCE -RecoverServices` не відновлював служби без webhook (#314).** Відсутній webhook завершував профіль кодом `31` ще до роботи зі службами. Тепер профіль виконується, а недоставлені сповіщення потрапляють у журнал прогону як `ERROR` (або як `WARNING` у `RECOVER_PAUSE.log`, якщо lock тримає `BRAVO_ARCHIV`). Звичайний Maintenance поведінки не змінює. Self-test: `Maintenance/MissingWebhookDoesNotBlockServiceRecovery`.
- **Perf: перший аудит BAZA з порожньою хмарою будує перелік через `List` замість `+=`.** Час більше не росте квадратично з кількістю файлів.
- **Perf: перевірка аномалії розміру не хешує старі архіви, коли рішення від цього не залежить (#573).** Спершу порівнюються розміри архівів із коректним sidecar; повне хешування історії лишається, коли новий архів замалий або відсутність аномалії не доведено. Рішення про аномалію не змінюються.
- **Perf: Health рахує SHA-512 канонічним `Get-BRAVOFileHash` (#498).** Власна копія обходила буфер 1 MiB.
- **Fix: `BRAVO.DataRestore` звільняв lock `BRAVO_WINSCP` до завершення WinSCP після таймауту (#290).** Застосовано той самий інваріант, що в Archive і Health.
- **Fix: відновлення даних мовчки чекало операційний lock.** `BRAVO.DataRestore` мав стару копію коду lock: до `OperationLockWaitMinutes` (типово 360 хв) консоль була порожня, а сам він не показував себе як власника. Тепер виводиться одне повідомлення з власником lock і межею очікування.
- **Fix: `deploy/Install-BRAVOServer.ps1` хибно відмовляв «Недостатньо місця».** Для диска, про який `Get-PSDrive` не дає вільного місця, `[long]$null` перетворювалось на 0. Тепер місце читається через `System.IO.DriveInfo`, а невідоме значення дає попередження. Те саме джерело — у preflight `deploy/BRAVOConfigV2Pilot.Runtime.ps1`. Self-test: `Install/UnknownFreeSpaceIsNotZero`, `Install/InsufficientFreeSpaceStillRefused`.
- **Docs: рівні підтримки в README, SECURITY і матриці приймання 5.3 узгоджено з `BRAVO.Compatibility`.** Додано Windows Server 2012, Windows 8/8.1 і PowerShell 4.0 (Legacy best-effort) та PowerShell 5.0 (Unsupported); виправлено опис CI.
- **Fix: інсталятор пропускав PowerShell 5.0, а оновлювач не перевіряв версію.** Runtime блокує 5.0 кодом `30`, тож інсталяція проходила, а завдання не працювали. Тепер `deploy/Install-BRAVOServer.ps1` вимагає 5.1, а `deploy/Update-BRAVOServer.ps1` зупиняється до будь-яких дій на версіях, старіших за 5.1 (зокрема 5.0).
- **Feat: `deploy/Update-BRAVOServer.ps1` зупиняє перехід з 5.2.x на 5.3, якщо налаштування `BRAVO.config` не перенесено в `BRAVO.local.config` (#154, #281).** Завдання 5.2.x передають `-ConfigPath`, а після оновлення ні, тож неперенесені значення мовчки ставали дефолтами. До backup і першої зміни runtime скрипт кодом нового комплекту перевіряє три речі й показує всі результати разом. (1) Завдання: інший `-ConfigPath`, інший каталог комплекту, нечитабельна дія або власна дія під іменем, яке перезапише інсталятор, зупиняють оновлення; так само завдання з `BRAVO.config`, яке через інше ім'я або папку лишилося б поруч з новими; завдання без видимого зв'язку з комплектом і нечитабельні сторонні лише попереджають. (2) `BRAVO.local.config`: файл, який 5.3 відхилить, зупиняє завжди. (3) `BRAVO.config`, якщо він ще діє (за завданнями й завантажувачем встановленого комплекту, а не за номером версії, тож і для 5.3.0-rc.1): неперенесені ключі, ключі, заборонені в `BRAVO.local.config`, і неприйнятні значення названо окремо й без значень; змінені поза каноном обчислювані змінні, за якими 5.2.x вирішує, що і куди копіювати (`archiveDefinitions`, `archiveDirs`, `stateRoot` тощо), теж зупиняють. П'ять заводських значень 5.2.6, змінених у 5.3, і ключі, яких 5.3 не читає, лише попереджають. `-AcceptConfigDefaults` — свідоме рішення лише для (3). `deploy/Get-BRAVOConfigSiteDelta.ps1` розпізнає вкладену форму `BRAVO.local.config`, коментує заборонені й похідні ключі, працює, коли `BackupRoot`/`LIMSRoot` задано лише в `BRAVO.local.config`, і має `-ValidateLocalConfigOnly`. Self-test: `Deploy/LegacyConfig*`, `Update/LegacyConfigGateBeforeFirstChange`.
- **Test/CI: гейт `LEGACY_READER_ISOLATION` фіксує форму guard'а канонічного завантажувача (#239, прогалини 2 і 5).**
  У `ci/BRAVOConfigV2CutoverGates.ps1` для кореневого `BRAVO_CONFIG_LOADER.ps1` додано структурний pin (правила
  R0-R6): рівно один санкціонований виклик кожної пари (зникнення виклику тепер провалює гейт), виклик
  `Import-BravoLegacyPrimaryConfiguration` лише в `if ($legacyConfigFileExists)`, незмінні присвоєння
  `$legacyConfigFileExists` і `$legacyPrimaryAutoDetectBlocked` та параметр `-DisallowLegacyPrimaryAutoDetect`
  (switch, без перепризначень). Це не control-flow/dataflow-аналіз; рефакторинг цієї форми навмисно провалює
  гейт (fail closed). Матриця `docs/design/BRAVO_LEGACY_READER_GATE_THREAT_MATRIX.md` тепер має 153 рядки
  (раніше 122). Поведінка runtime не змінюється; прогалини 1, 4, 6, 7 лишаються відомими лімітами.
- **Test: залишок follow-up self-test (#484; з PR #494).** Maintenance: `ArchivesKeepCount` 0 і -1 за відсутності
  придатної точки відновлення мають зберігати діагностику цілісності (`criticalErrorOccurred`,
  `restoreIntegrityFailed`, exit 41) і нічого не видаляти —
  `Maintenance/RetentionKeepCountBelowOneKeepsIntegrityFailure.K0`/`.K-1`; тест
  `RetentionKeepCountBelowOneRefusesToDeleteAnything` тепер вимагає й перевірки SHA512/7-Zip. Пропозицію #484
  перенести guard `KeepCount < 1` на початок `Remove-OldRestoreArchives` відхилено: зникав би exit 41 (причину
  записано коментарем біля guard). Configurator: `Configurator/QuoteChildArgument/*` — подвоєння кінцевих `\`
  перед закривальною лапкою, звірка з `CommandLineToArgvW` (#473). `Archive/LiteralExitCodesAreCanonical` збирає
  літеральні `exit` через AST, а не regex (#470); фікстура `Archive/LiteralExitCodesAstIgnoresStringsAndComments`.
  Runtime-поведінка не змінилась.

- **Docs: виправлено твердження, що розійшлися з кодом і релізами.** Дефолт `AutoArchiveMutationThreshold` (`25`), модель каналу релізу, стан перевірок і напрямів у ROADMAP, SECURITY, THREAT_MODEL, OPERATIONS і TODO_FEATURES; фактичний захист гілки `developer` у RELEASE_POLICY, RELEASE_CHECKLIST і SECURITY; у CHANGELOG повернуто розділи `5.2.6` і `5.2.6-rc.1` зі `master`.
- **Perf/docs: пришвидшення SELF_TEST OPT-01…12 (PR #534, злито в `developer` 2026-10-30) і виправлення застарілих чисел (#555).**
  Додано baseline (OPT-01) та opt-in профіль секцій `BRAVO_SELFTEST_PROFILE=1` (OPT-02); окремі перевірки
  пришвидшено без видалення тестових ID (OPT-03/06/07: parse-memo, AST-перевірки без scriptblock на вузол,
  розбір Markdown; OPT-08: health- і maintenance-проби в одному child-процесі); OPT-11 — лише аналіз
  паралелізму (`docs/engineering/selftest-performance/parallelism-inventory.md`). Результат OPT-12 за
  `results.md`: медіана повного прогону −7,8 % (−81,8 с; 17:25,5 → 16:03,7; 3 пари на гілці
  `perf/selftest-optimization`, база `1c45476c`, не вимір на поточному `developer`); ціль плану −20–30 % не
  досягнута; вибірка мала, P95 не оцінювався. **Виправлення:** запис нижче про «961 з 2107 перевірок і 188.6 с
  із 477.5 с» застарів; такі числа більше не фіксуються в `README.md`, коментарі `BRAVO_SELF_TEST.ps1` і
  `parallelism-inventory.md` — актуальний вимір дає Timing summary (або профіль) на потрібному SHA. Також
  уточнено документацію: умова приймання Full (0 `[НЕДОСТУПНО]`, 0 перерваних секцій) перевіряється вручну, CI
  enforce-ить лише код завершення 0; Credential Manager `BRAVO_SELF_TEST_SECURESTRING` у корені self-test
  реальний, а не заглушка; станом на 2026-11-16 workflow `host-11-selftest.yml` не зареєстрований у GitHub
  Actions; live-стан branch protection перевірено 2026-11-16 (`master`: 6 required checks, `strict` і
  `enforce_admins` увімкнено; `developer` не захищено); P1.5 у `ROADMAP.md` позначено частково виконаним.
- **Docs: приймання T1–T5 на Windows закріплено в `RELEASE_POLICY.md` §9.5–§9.7 і `RELEASE_CHECKLIST.md` (#554, лише документація).**
  Для кожного stable- і hotfix-релізу T1–T5 виконуються вручну на фінальному zip із DRAFT Release після тега, до
  публікації, на Windows Server 2022 + PS 5.1 і на окремому Windows 11 + PS 5.1; T2 — шлях оновлення лінії релізу
  (`deploy\Update-BRAVOServer.ps1` з явним винятком, поки відкриті P0 за MD-10, або ручна процедура runbook для
  5.2.x). Додано підрозділ «Виняток із приймання» і формат `docs/BRAVO_<ver>_ACCEPTANCE_EVIDENCE_<date>.md`.
  Інструмент вимогу не перевіряє. Не вирішено власником: Server 2019 для 5.3.0, хто ухвалює виняток, evidence
  для 5.2.5/5.2.6, посилання з §12. Коду, скриптів і маніфестів не змінено.
- **Docs: Upgrade notes 5.2.6 → 5.3.0** (`docs/BRAVO_526_TO_530_UPGRADE_NOTES.md`). Перенесення налаштувань у `BRAVO.local.config` до оновлення, п'ять змінених дефолтів, перевірки до й після, нові завдання Планувальника, змінені коди завершення, автоматичний і покроковий ручний відкат на 5.2.6. Посилання — у README, розділ 10.
- **CI: ранні гейти файлів агентів і AI-атрибуції в комітах (AUD-08, AUD-12).**
  У `static-checks` до парсера додано два кроки. `Agent files policy` (`ci/Test-BRAVOAgentFilePolicy.ps1`)
  за секунди відхиляє повернення `.claude/`, `.codex/`, `AGENTS.md`, `CLAUDE.md`, `.mcp.json` у дерево; раніше
  це ловив лише повний self-test у кінці прогону. Скан дерева перенесено з self-test у
  `ci/BRAVOAgentFilePolicy.ps1` (`Get-BRAVOAgentFileScan`), тож self-test і крок CI користуються одним кодом.
  `Commit attribution policy` (`ci/Test-BRAVOCommitAttribution.ps1`) перевіряє повідомлення й адреси авторів
  нових комітів PR чи push. Він відхиляє трейлери співавторства AI-інструментів, сесійні трейлери, футери
  «Generated with/by» AI-інструментів, посилання на сесії й чати та службову адресу AI-провайдера. Історія до
  гейту виключена фіксованою базовою лінією; невизначений діапазон чи відсутня базова лінія — помилка (fail
  closed). Self-test `Governance/CommitAttribution.*`, `Governance/NoAgentFilesInTree.EarlyCiStep*`.
- **Fix: виключення SFTP-синхронізації BAZA не прив'язувались до кореня, а `*.` розходилось між WinSCP/7-Zip і PowerShell (#561, EXCL-02; рев'ю бота PR #564, два P2).** Маска WinSCP зі шляхом порівнюється з ПОВНИМ шляхом, тож `*/BAZA/file` для кореня `C:\Data\BAZA` виключала `C:\Data\BAZA\file`, а локальний збіг (шлях відносно кореня) його лишав — WinSCP мовчки пропускав файл, який BRAVO вважав завантаженим. Прив'язати маску WinSCP до кореня неможливо (різні корені й роздільники локальної та віддаленої сторін), тому безпечний дизайн: для `componentSettings.Synchronization.Exclusions.BAZA_APP` / `.BAZA_WWW` дозволено лише імена без роздільника (новий валідатор `SyncExclusionPatternList`, `Test-BRAVOSyncExclusionPattern`); шлях у списку SFTP-синхронізації — помилка конфігурації й fail closed у runtime (legacy `synchronize`, `CompareDirectories`, Health CLI preview, incremental-движок), а `ConvertTo-BRAVOWinSCPExclusionMask` більше не будує `*/шлях` і викидає виняток для шаблону з роздільником. Шлях-шаблони для 7-Zip (`Archive.Exclusions.*`, відносні до кореня) без змін. `Test-BRAVOExclusionPattern` тепер відхиляє й сегмент на `.` (`*.`, `name.`): WinSCP/7-Zip читають його як «без розширення», а `-like` — як ім'я з кінцевою крапкою (сегменти на `.*` відхилялись і раніше). Компроміс: вилучити з SFTP-синхронізації саме `sub\x` не можна — використовуйте ім'я (діє на будь-якому рівні). Self-test: `Authorization/SyncExclusion*`, `BazaSync/ExclusionPathPatternNeverReachesWinSCPAnchoredToRoot`, `BazaSync/ExclusionArchiveComparisonPathPatternRefused`, розширений `Authorization/ExclusionPatternValidatorRejectsForbiddenForms`. Не перевірено виконанням: семантика масок WinSCP (потрібна SFTP-сесія).
- **Feat: налаштовувані виключення файлів з архівації 7-Zip і SFTP-синхронізації BAZA (#561, EXCL-01).** Нові
  site-налаштування (клас `ALLOW_WITH_VALIDATOR`, валідатор `ExclusionPatternList`, дефолт `@()` — поведінка не
  змінюється): `componentSettings.Archive.Exclusions.MODEL` / `.BLOG` / `.BRAVOEXCH` і
  `componentSettings.Synchronization.Exclusions.BAZA_APP` / `.BAZA_WWW`. Елемент — лише ім'я або відносний шаблон із `*`
  і `?`; відхиляються абсолютні шляхи, `..`, порожні сегменти, кінцевий роздільник, керівні символи, пробіли на краях,
  лапки й `` ` ``, `| ; , < > [ ] : = %`, префікси `-`, `@`, `!` (для `@eaDir` — `?eaDir`) і сегменти на `.*` (`*.*`,
  `name.*`: WinSCP і 7-Zip трактують їх як «будь-який файл», зокрема без розширення — пишіть `*` або `name*`); повідомлення не повторює
  значення. Ті самі правила повторно перевіряються в runtime (`Test-BRAVOExclusionPattern`) перед передачею в
  інструмент — fail closed. 7-Zip отримує виключення лише через list-файл (`-scsUTF-8 "-xr@<файл>"`, UTF-8 без BOM,
  поруч із тимчасовим архівом у `.work`, прибирається після 7-Zip): шаблон без роздільника — ім'я файла чи каталогу на
  будь-якому рівні. Порожній список — рядок аргументів 7-Zip байт-у-байт попередній. Журнал показує застосовані
  виключення й кількість збігів у джерелі (файли/каталоги). SFTP-синхронізація BAZA: legacy `synchronize` отримує
  окремий токен `-filemask="|..."`, лише коли список непорожній (`sftpSynchronizationOptions` не змінюється);
  `CompareDirectories` до/після й у Health — `TransferOptions.FileMask`; incremental-режим фільтрує виключене на рівні
  знімка, плану й повного аудиту (не завантажується, не видаляється, не рахується «несинхронізованим» чи «новим після
  cutoff»); перевірка сумісності імен і `RequireNonEmptyBAZASource` ігнорують виключене. Списки BAZA резолвить один
  спільний `Get-BRAVOBazaSettingsEffective`. Нові функції: `Test-BRAVOExclusionPattern`
  (`BRAVO.Configuration.Schema`), `Test-BRAVOExclusionMatch`, `Get-BRAVOExclusionMatchCount`,
  `ConvertTo-BRAVOWinSCPExclusionMask` (`BRAVO.Compatibility`). Контракт авторизації 284→289 листів
  (`ALLOW_WITH_VALIDATOR` 28→33). Self-test: `Authorization/ExclusionPattern*`, `Archive/Exclusion*`, `BazaSync/Exclusion*`.
  Поза обсягом: `BRAVO_BAZA_RECONCILE.ps1` (звіт мутацій і реконсиляція) списків виключень не враховує.
- **Feat: виявлення віртуальних файлів Windows Cloud Files у джерелах бекапу й класифікація збоїв 7-Zip (#560,
  CF-01, фаза 1).** Клієнти синхронізації на Cloud Files API (Synology Drive, OneDrive, Google Drive, Dropbox) у
  режимі On-demand лишають у джерелі віртуальні файли («лише онлайн»: `RECALL_ON_DATA_ACCESS` 0x400000 /
  `RECALL_ON_OPEN` 0x40000). 7-Zip від SYSTEM із VSS-знімка не може прочитати їх без запущеного
  клієнта й завершувався кодом 2 без зрозумілої причини. BRAVO_ARCHIV тепер до VSS і 7-Zip обходить джерело
  MODEL/BLOG/BRAVOEXCH явно через .NET (вміст не читається, гідратація не запускається; віртуальний каталог, зокрема сам корінь джерела, не відкривається; заповнений каталог Cloud Files — reparse point без `RECALL_ON_*` — обходиться всередині зареєстрованого кореня синхронізації, junction/symlink — ні, зокрема всередині кореня, щоб посилання на предка не дало циклу; межа глибини — 256 рівнів). Віртуальний корінь джерела визначається за атрибутами ще до перевірки шляхів і SYSTEM read probe, які перелічували б його вміст. `OFFLINE` + reparse без `RECALL_ON_*` (HSM, storage tiering, dedup) віртуальним файлом не вважається. Нове site-налаштування
  `backupConsistency.CloudPlaceholderPolicy` (`ALLOW_WITH_VALIDATOR`, `Fail` | `Warn`, дефолт `Fail`): `Fail` — компонент
  не архівується (етап `CLOUDFILES`, причина `CloudPlaceholdersInSource`, кількість і перші 20 файлів у журналі,
  рядок причини в консолі й «РЕЗУЛЬТАТ», `ReasonCode` у manifest generation, решта компонентів архівується —
  generation INCOMPLETE); `Warn` — WARNING і архівація. Корінь синхронізації з
  `HKLM\...\Explorer\SyncRootManager`, що перетинається з джерелом, — WARNING. Відомий stderr 7-Zip класифікується в код
  причини з підказкою замість голого «код 2»: `CloudFilesProviderUnavailable` (`The cloud file provider is not running`),
  `SourceAccessDenied`, `SourceFileLocked`, `SourcePathTooLong` (з російськими/українськими формами системних
  текстів); код потрапляє в журнал, «РЕЗУЛЬТАТ», manifest і фінальну подію Operations (`componentReasons`, а також `details` кроку архівації). Health показує код причини поруч з етапом збою generation
  (`BRAVOEXCH/CLOUDFILES (CloudPlaceholdersInSource)`) і попереджає про корінь On-demand у джерелі бекапу;
  `BRAVO_TASKS_DIAGNOSE.ps1` має розділ `=== CLOUD FILES У ДЖЕРЕЛАХ БЕКАПУ ===` (лише читання). На Windows без Cloud Files
  API (до Windows 10 1709, зокрема Windows 7 / Server 2016) перевірка пропускається з INFO. Нові функції — у
  `BRAVO.Compatibility` (`Get-BRAVOCloudFilesSupport`, `Test-BRAVOCloudFilesPlaceholderAttributes`,
  `Get-BRAVOCloudFilesSyncRoots`, `Get-BRAVOCloudFilesSourceState`, `Get-BRAVOSevenZipFailureReason`). Self-test:
  `Archive/CloudFiles*`, `Archive/CloudPlaceholderPreflightPolicies`, `Archive/SevenZipStderrClassifiedToReasonCode`,
  `Health/ManifestFailedStageShowsReasonCode`; контракт авторизації 284→285 листів (`ALLOW_WITH_VALIDATOR` 28→29);
  guard `SevenZipClassifier/SingleCanonicalClassifierUsedByBothCallers` явно дозволяє другого власника літерала
  «зайнятий файл» (класифікатор причин створення архіву). Поза обсягом (наступні фази): політика `Skip` зі списком
  виключень, ті самі перевірки для SFTP BAZA, NAS/SMB і ротації журналів.
- **Security: розкатка більше не розпаковує комплект у `C:\Temp` (#545, AUD-AG14-001, P0).**
  `deploy\Update-BRAVOServer.ps1` і `deploy\Install-BRAVOServer.ps1` створювали staging у
  `C:\Temp\BRAVO_UPDATE` / `C:\Temp\BRAVO_INSTALL` звичайним `New-Item`. Каталог `C:\Temp` може створити й
  контролювати будь-який локальний користувач, тож архів між `Get-FileHash` і `Expand-Archive` чи staged-файли
  перед robocopy можна було підмінити, і цей код далі виконувався від SYSTEM. Тепер staging — щоразу новий
  каталог у `$env:SystemRoot\Temp`, створений одразу з DACL «лише Administrators і SYSTEM, без успадкування»
  (власник Administrators; наявний каталог чи інший DACL — відмова до розпакування). Архів копіюється туди до
  звірки SHA-256 і розпаковується з тієї самої копії. Перед першою зміною runtime staged-дерево звіряється з
  усіма записами перевіреної копії архіву (кожен файл будь-якого розширення за SHA-256; зайвий, відсутній файл
  чи reparse point — відмова), а потім із `RUNTIME_MANIFEST.json` комплекту: файл, змінений після хешування,
  зупиняє розкатку. Обидва скрипти беруть звірку з нового `deploy\BRAVO.Deploy.Staging.ps1` (fail-closed без
  нього). Приватний каталог оновлювач створює helper-ом звідти, інсталятор — наявним
  `New-BRAVOInstallPrivateDirectory` (#434). `-StagingRoot` ігнорується з попередженням. Self-test:
  `Deploy/StagingNotInUserCreatableTemp`, `Deploy/UpdaterStagingPrivateBeforeFirstWrite`,
  `Deploy/InstallerStagingPrivateBeforeFirstWrite`, `Deploy/StagedTreeVerifiedBeforeFirstRuntimeChange`,
  `Deploy/StagedTreeMatchesArchiveCoversEveryFile`, `Deploy/StagedFileChangedAfterHashIsRefused`,
  `Deploy/PrivateStagingDirectoryProtectedOrRefused`.
  `deploy\Update-BRAVO52.ps1` (#530) у цю гілку не входить, і для нього виправлення не перевірено.

- **Feat: `BRAVO_TASKS_DIAGNOSE.ps1` показує, які завдання BRAVO досі передають `-ConfigPath` на legacy
  `BRAVO.config` (#281, доказ B5 для #154; лише читання).** Новий розділ
  `=== LEGACY -ConfigPath У ЗАВДАННЯХ BRAVO ===` обходить дерево Планувальника, читає XML завдань з
  Exec-дією `powershell.exe`/`pwsh.exe` і `BRAVO_*.ps1` та розбирає аргументи: `-File`, `-Command`,
  `-EncodedCommand`, шлях у лапках і без, скорочення й alias-и та позиційне значення, що прив'язуються до
  `-ConfigPath` (за `param()` скрипта з Action). Ціль класифікується: `LegacyPrimary` (існуючий файл, який
  loader приймає через `Test-BravoLegacyConfiguration`), `Local` (`BRAVO.local.config`; `[WARN]`, бо loader
  виконує його як legacy primary і завантаження ламається), `Missing`, `Unknown` (зокрема динамічний виклик,
  `cmd.exe`-обгортка, профільні змінні середовища); для `LegacyPrimary` рядок `[WARN]` містить дію
  оператора. `[PASS]` без `-ConfigPath` видається лише для повністю змодельованої дії (allowlist: `-File
  <BRAVO_*.ps1>` або один літеральний виклик у `-Command`, усі токени прив'язано `param()`); решта, що згадує
  `BRAVO_*.ps1`, — `Unknown` (зокрема `powershell.exe` без `-NoProfile`, бо профіль акаунта завдання може задати
  `ConfigPath` через `$PSDefaultParameterValues`; голе ім'я `BRAVO_*.ps1` у `-Command` без `.\` чи абсолютного
  шляху; помилка доступу чи вводу-виводу під час перевірки файлу `-ConfigPath` — це `Unknown`, а не `Missing`).
  Дії `pwsh.exe` не моделюються (`Unknown`); опції `powershell.exe` розпізнаються за мінімальними префіксами 5.1,
  `-PSConsoleFile` — `Unknown`; значення `-InputFormat`/`-OutputFormat` (Text|XML), `-ExecutionPolicy` (імена політик) і `-WindowStyle` перевіряються, недопустиме значення або `-Version` — `Unknown`; `%змінні%` в аргументах розкриваються до розбору (стабільні) або дають `Unknown` (решта), подвоєні лапки всередині лапок — `Unknown` (неоднозначність argv), `Exec.Command` через змінну середовища, що згадує `BRAVO_*.ps1`, — `Unknown`; `[PASS]` лише для скрипта з каталогу поточного комплекту (`-TrustedRuntimeRoot`) і лише коли текст самого скрипта доводить cutover: або він сам викликає `Import-BravoConfiguration` з `-DisallowLegacyPrimaryAutoDetect` у кожному виклику, або це відомий тонкий entrypoint (`BRAVO_ARCHIV`/`MAINTENANCE`/`HEALTH`/`DATA_RESTORE`), що викликає `Invoke-BRAVO<Domain>Entrypoint`, а доменний runtime-файл поруч (`modules\BRAVO.<Domain>\BRAVO.<Domain>.Runtime.ps1`) робить такий виклик; застарілий чи довільний `BRAVO_*.ps1` у тому ж каталозі без такого доказу, а також інша інсталяція — `Unknown`. Fail-closed (`Unknown`, а не хибний `[PASS]`/`LegacyPrimary`) також для: `powershell.exe` не зі штатного `%SystemRoot%\System32` чи `SysWOW64` (`C:\Tools\powershell.exe`, голе ім'я з PATH); обгорток `cmd.exe`/`%ComSpec%` з `-EncodedCommand` (будь-яке скорочення, зокрема `-e`, `-ec`, `-enc`) — payload не декодується; `%ProgramFiles%`, коли діагностику запущено як 32-бітний процес на 64-бітній ОС; `WorkingDirectory` не у формі `X:\...` (`\dir`, `X:dir`); значення параметра поза `ValidateSet` скрипта (порівняння без урахування регістру; значення не виводиться) та будь-яких інших атрибутів валідації (`ValidateScript`/`Pattern`/`Range`/`Length`/`Count`, `Allow*`), результат яких статично не визначити; явного значення для switch у режимі `-File` (`-NoPause:$false`). Якщо частину Планувальника не вдалося прочитати, `BRAVO_TASKS_DIAGNOSE.ps1` не друкує «завдань BRAVO не знайдено» як остаточний висновок, а виводить `[WARN]` з кількістю непрочитаних елементів. Безпека читання: сканер відкриває файли (скрипт, ціль `-ConfigPath`) лише всередині `-TrustedRuntimeRoot` і лише за локальним шляхом `X:\...` без reparse point, чий кожен існуючий компонент захищений від підміни недовіреними суб'єктами за ACL (власник і Allow-ACE: лише SYSTEM, Administrators, TrustedInstaller, поточний користувач); UNC/пристрійні/мережеві шляхи, шлях поза коренем, незахищений шлях — `Unknown` без звернення до диска/мережі (тож `LegacyPrimary`/`Local`/`Missing` видаються лише для файлів усередині каталогу комплекту). Сирі аргументи/токени не виводяться у звіті. У завданні з кількома діями рядок звіту містить номер дії (`[action N]`). Логіка винесена в новий модуль `modules/BRAVO.SchedulerDiagnostics`; entrypoint лише друкує
  розділ. Нічого не змінює (ні завдань, ні файлів), не потребує UAC (працює з `-InspectOnly`), не змінює
  код виходу. Прив'язку параметрів скрипта змодельовано суворіше: обов'язковий (`Mandatory`) параметр без
  значення та значення, не доведене сумісним із типом параметра (`[int]` тощо), дають `Unknown`; прямий
  `powershell.exe -EncodedCommand` із нерозкритою змінною середовища — `Unknown`, а не мовчазний пропуск; номер
  `[action N]` рахується серед усіх дій завдання (разом із не-Exec). Також `Unknown`: `powershell.exe` з нерозкритою змінною середовища в `-Command`/`-File` (після розкриття там може опинитися виклик `BRAVO_*.ps1`), недоведене значення загальних параметрів `-ErrorAction`/`-WarningAction`/`-InformationAction` (допустимі `Stop`, `Continue`, `SilentlyContinue`, `Inquire`, `Ignore`; числа й `Suspend` не моделюються) і `-OutBuffer` (невід'ємний `Int32`), а також скрипт з наборами параметрів (`ParameterSetName`/`DefaultParameterSetName`). Те саме правило нерозкритої змінної середовища діє й для обгорток `cmd.exe` та дій, у яких сама `Exec.Command` містить `%VAR%`, навіть без згадки `BRAVO_*.ps1`; пара `%...%` у `-Command` (зокрема псевдонім `%` для ForEach-Object) теж дає обережний `Unknown`, код виходу не змінюється. Позитивний вердикт `NoConfigPath` дається лише незміненому канонічному entrypoint-у: SHA-256 скрипта (і його доменного runtime-файла, якщо entrypoint делегує) має збігатися із записом `RUNTIME_MANIFEST.json` поточного runtime, а AST-доказ захищеного виклику loader-а лишається додатковою перевіркою; змінений, невідомий чи відсутній у маніфесті скрипт, відсутній або пошкоджений маніфест — `Unknown` (рішення власника 2026-10-23 замість дедалі складнішого розбору динамічних викликів). Шлях `-ConfigPath`/`-File` з пробілами на початку чи в кінці (у лапках) — `Unknown`, без обрізання. `SupportsShouldProcess` оцінюється за значенням: `$false` робить `-WhatIf`/`-Confirm` недоступними, нелітеральне значення — `Unknown`. Класифікацію наявних `BRAVO_*.ps1` не змінено.
  Поведінку loader-а й підтримку `-ConfigPath` на legacy-файл не змінено: рішення #281 за
  власником. Self-test: `TaskConfigPath/*` на синтетичних XML-завданнях. Порядок використання як доказу —
  `OPERATIONS.md`, «Завдання, що досі передають `-ConfigPath` на legacy `BRAVO.config`».

- **Test/CI: загрозова матриця гейта `LEGACY_READER_ISOLATION` і закриття прогалин alias та типізованої змінної (#239).**
  `docs/design/BRAVO_LEGACY_READER_GATE_THREAT_MATRIX.md` описує класи обходу гейта, його результат
  (DETECTED / MISSED / FALSE-POSITIVE), компенсуючі контролі та рішення. Кожен виконуваний рядок матриці (122)
  закріплений характеризаційним self-test `ReleaseGate/LegacyReaderMatrix/*` на синтетичному тексті, рядок X2
  зафіксований як відомий ліміт; відомі обмеження
  позначені `KnownLimit` і фіксують поточний результат, тож покращення гейта стане свідомим оновленням тесту.
  У `ci/BRAVOConfigV2CutoverGates.ps1` виправлено лише прогалини 3 і 8 з #239: виклик рідера через
  `Set-Alias`/`New-Alias` (позиційна й іменована форми, `-Option`, switch-псевдоніми `-vb`/`-db`/`-wi`/`-cf`) і через типізовану змінну
  (`[string]$r = '...'`). Прогалини 1, 2, 4, 5, 6, 7 не змінювались (рішення власника: без dataflow-аналізу).
  Рев'ю PR #497: значення літерала в дужках чи з кастом (`Set-Alias rdr ('Read-...')`,
  `[string]$r = ('Read-...')`) тепер розгортає одна спільна функція (будь-який каст розгортається незалежно від типу); матриця виправлена: X2
  (`& 'iex' '...'`) не закритий сканером заборонених шаблонів і записаний як відомий ліміт, а K4 обмежений
  файлами, що ще не підключають loader. Друге рев'ю PR #497: ціль команди в дужках (`& ('rdr')`, `& ($cmd)`, `& ('Read-...')`) тепер розгортається гейтом; K1 і K2 у матриці звужено до їхнього фактичного охоплення (шлях Configurator; прапорець на `Import-BravoConfiguration`). Третє рев'ю: ціль через каст і дужки (`& ([string]$cmd)`, `& ('Set-Alias') rdr Read-...`) та виклик `& ${function:Read-...}` ловляться, K5 звужено до змін розгорнутого дерева; виконуваних рядків матриці 122 (залишок function-drive нормалізується, додано `${alias:...}`; залишкові ліміти G8/G9 зафіксовані).
  Production-дерево проходить гейт без нових хибних спрацювань; runtime-поведінка BRAVO не змінилась.

- **Fix: status-файли — код 20 дає `WARNINGS`, ранні виходи не лишають старий `OK` (#479, #478; мінімальний
  порт PR #493 у схемі v1).** Нова `Get-BRAVOExitCodeStatus` (`BRAVO.ExitCodes`) — єдине відображення код ->
  `status`, деривоване з severity: 0 -> `OK`, 10 і 20 -> `WARNINGS`, решта -> `ERROR`. Раніше Health, відкладений
  через зайнятий ресурс (20), писав `ERROR`, хоча severity — WARNING (рішення власника D-A). `BRAVO.Status` сам
  імпортує `BRAVO.ExitCodes`, тож запис статусу не залежить від сесії викликача. Ранні виходи Maintenance
  (конфігурація 30, креденшли 31, цілісність інструментів 32, середовище 90) і Archive (конфігурація 30, права 36)
  тепер пишуть статус із `details.earlyTermination`, коли каталог стану вже відомий; помилка запису не змінює код
  завершення. `schemaVersion` лишається 1, набір значень `status` не змінено. Не входять (відкладено до 5.3):
  запис статусу прогонами `-RecoverServices` без роботи/заблокованими, міжпроцесне блокування статус-файла і
  збереження сильнішої помилки. Self-test `Status/*` (мапінг, exit 20, чистий runspace без ExitCodes, статичні
  allowlist-и сирих exit, fail-soft helper-и). Ранній запис статусу виконується лише коли спільний operation lock
  вільний (короткочасне захоплення того самого lock-файла на час запису): інакше статус екземпляра, що працює, не
  перезаписується (лише журнал).

- **Fix: спостережуваність retention — видимий прогрес аудиту generation і перевірки SHA512 (#498).**
  `Remove-BRAVOExpiredBackupGenerations` тепер пише INFO про старт аудиту ще до переліку й читання
  manifest-ів, а потім підсумок інвентаризації: кількість generation, з них COMPLETE, прострочені за віком
  до захисту N (COMPLETE і failed/incomplete), окремо стан прапорців видалення (`enableArchiveDeletion`,
  `enableFailedArchiveDeletion`) і причину, чому повна перевірка SHA512 потрібна або не потрібна. Прострочені,
  дозволені до видалення та фактично видалені — різні величини: фактично видалені показує лише підсумок
  «Аудит retention». Перед
  кожною повною перевіркою SHA512 лог містить generation ID, номер спроби, скільки verified знайдено з N і
  логічний обсяг архівів; після неї — результат і тривалість (Stopwatch). Фінальний рядок «Аудит retention»
  зберігає всі наявні поля та їхній порядок; у кінець дописано: перевірено SHA512 (generation), логічний
  обсяг перевірених архівів (сума розмірів файлів, а не виміряний дисковий I/O), тривалість SHA512 і
  тривалість retention. Рішення про видалення чи захист не змінено: lazy-hash уже був у developer — SHA512
  рахується лише при `enableArchiveDeletion = $true` і наявності простроченої COMPLETE, від найновіших до N
  verified; issue описує стару 5.2.4 (f8fa5aa). Гарантії безпеки #335 без змін, нових ключів конфігурації
  немає. Self-test: розширено fixture-тести реальної функції в `selftest/BRAVO_SELF_TEST.ManifestStorage.ps1`
  (облік конкретних хешованих шляхів, свіжі generation без жодного SHA512, сценарії пошкоджених та
  недостатньо verified generation, пошкоджена COMPLETE між порогами під час активного SHA512, збій читання
  всередині `Get-BRAVOFileHash`, перевірка логів).

- **Perf: `Get-BRAVOFileHash` читає файл буфером 1 MiB замість `Get-FileHash` (#498).**
  `Get-BRAVOFileHash` (`modules/BRAVO.Compatibility`) більше не делегує Windows PowerShell 5.1 `Get-FileHash`,
  який читає по 4 KB. Хеш рахується через `FileStream` з буфером 1 MiB і `FileOptions.SequentialScan`, тому
  кількість викликів ReadFile на файл під час перевірки SHA512 N найновіших generation у retention зменшується
  приблизно в 256 разів. Зміна стосується всіх викликачів (створення архіву, retention, Maintenance, Health,
  перевірки інструментів DataRestore). Контракт не змінено: ті самі значення хешу; семантика `-LiteralPath` через
  `Resolve-Path` (ProviderPath); будь-який збій (відсутній, заблокований або нечитабельний файл) завершується
  terminating-винятком навіть без зовнішнього try/catch (до виправлення помилка конструктора `FileStream` без
  зовнішнього try дала б тихий порожній результат, 855e3998); для каталогу результату немає і помилки теж немає
  (як у `Get-FileHash`); `FileShare.Read`; фабрика хешера в тому ж порядку, що й у `Get-FileHash`
  (`<Alg>CryptoServiceProvider` першим, сумісність із FIPS); результат `Algorithm`/`Hash` (верхній
  регістр)/`Path`. Рішення retention і гарантії безпеки #335 без змін, нових ключів конфігурації немає,
  контракт журналу не змінено (поле `FileHashProvider` у стартовому записі лишається як є). Не перевірено:
  фактичне зменшення дискових IOPS чи часу на store, подібному до production (кеш Windows з read-ahead уже
  об'єднує послідовні читання; стенда немає), тому прискорення в разах не заявляється. Не входить (лишається
  відкритим у #498): кешування результатів перевірки в manifest і перенесення retention після SFTP-вивантаження.
  Self-test: `Compatibility/FileHashMatchesOracleAllAlgorithms`, `FileHashKnownAnswerSha512`,
  `FileHashLiteralBracketPath`, `FileHashMissingFileThrows`, `FileHashDirectoryReturnsNothing`,
  `FileHashExclusiveLockThrows`, `FileHashConcurrentReaderSucceeds`, `FileHashReleasesHandle`,
  `FileHashResultShape`, `FileHashStaticContract`, `FileHashFailureIsTerminatingWithoutOuterTry`,
  `FileHashFipsAlgorithmSelection`, `FileHashFipsFilterAppliedToAllLoops`. Oracle-порівняння і перевірка форми
  результату пропускають MD5 на хості лише з FIPS (один спільний відфільтрований список алгоритмів), тому self-test
  там не переривається.

- **Fix: retention backup generation fail-closed для недоступного каталогу компонента і чужого імені за записаним
  шляхом.** `Resolve-BRAVORetentionGenerationManifest` мав дві прогалини (присутні й у 5.2.6):
  (1) якщо записаний у manifest шлях збігався з канонічним, файла за ним не було, а каталог компонента був
  недоступний (відключений том, мережевий шлях), файл рахувався «уже видаленим» — manifest простроченої generation
  видалявся з SUCCESS «файлів, яких уже не було: N», і архів на недоступному томі ставав сиротою. Тепер такий
  компонент дає WARNING «каталог компонента недоступний», generation не видаляється; коли каталог доступний, а
  файла немає, поведінка без змін. (2) Існуючий файл за записаним шляхом приймався без identity-gate за
  NameTemplate, тож пошкоджений або підмінений manifest простроченої generation міг видалити архів поточної. Тепер
  діє той самий gate, що для перебудованого шляху і для відновлення (`Get-BRAVOVerifiedGenerationArchive`);
  без NameTemplate поведінка не змінилась. Self-test
  `BackupConsistency/SameRecordedPathUnavailableDestinationKeepsManifest`,
  `BackupConsistency/SameRecordedPathAvailableDestinationMissingFileStillDeletes`,
  `ManifestStorage/ExistingRecordedPathStillChecksNameTemplate`.

- **Fix: багатотомний VSS (diskshadow) при ручному запуску з профілю з не-ASCII `%TEMP%`.** Відомий дефект
  5.2.5/5.2.6: сценарій diskshadow (UTF-8 без BOM) і `SET METADATA` у `%TEMP%` diskshadow читає як ANSI/OEM,
  кирилиця в шляху ламала сценарій (diskshadow 3 -> Archive 40). Тепер сценарій і metadata-.cab кладуться в
  `%TEMP%`, лише якщо шлях ASCII, інакше в `%SystemRoot%\Temp` (з пробою запису); якщо придатного каталогу немає —
  керована помилка VSS без live-архівації. Сценарій перевіряється на ASCII-чистоту і пишеться ASCII. Завдання
  Планувальника під SYSTEM не зачеплені. Обхід для 5.2.6 (ASCII `TEMP`/`TMP` або запуск завданням) більше не
  потрібен. Self-test `Archive/VSSDiskshadowWorkDir*`, `Archive/VSSDiskshadowScriptIsAsciiInAsciiDirectory`.

- **Fix: Maintenance у local-only конфігурації більше не завершується кодом 10 через відкладену передачу Trace.**
  При `componentSettings.SFTP.Enabled = false` добові архіви Trace і exchangAPI оновлюються локально, а передача
  відкладається; раніше це логувалося WARNING «SFTP-сесія недоступна» для кожної дати backlog, і Maintenance щоночі
  давав `SuccessWithWarnings` (10). Тепер для свідомо вимкненого SFTP це INFO «SFTP вимкнено конфігурацією»; при
  увімкненому, але недоступному SFTP WARNING лишається. Джерела `.out` і надалі не видаляються без підтвердженої
  передачі (політику не змінено). Self-test `TraceArchive/RemoteDisabledDeferralLogsInfoNotWarning`,
  `TraceArchive/SessionUnavailableStillWarns`, `TraceArchive/RuntimeCallsPassRemoteDisabledFromStorageEffective`.

- **Release: збирання з lightweight-тега відхиляється (D8).**
  `ci/New-BRAVOReleaseArtifact.ps1` з `-ExpectedTag` перевіряє, що тег annotated, і інакше падає з маркером
  `RELEASE_TAG_NOT_ANNOTATED` до збирання — Release з такого тега не створюється. GitHub ruleset тип тега не
  перевіряє. `release-artifact.yml` перед збиранням перечитує тег із remote, щоб перевірка не залежала від того,
  як локальний ref створив checkout. `RELEASE_POLICY.md` 15: вимога стосується всіх релізних тегів (dev, RC,
  stable); наявні в історії lightweight-теги лишаються як є. Self-test
  `ReleaseArtifact/RejectsLightweightReleaseTag`, `ReleaseArtifact/AcceptsAnnotatedReleaseTag`.

- **Fix: `BRAVO_DRY_RUN.ps1` більше не обривається, коли перелік служб Windows недоступний.**
  Пошук опціональних служб (BravoWeb, exchangAPI) у `Get-BRAVODryRunConfiguredServiceState` викликав
  `Get-Service` без `-Name`. Без права `SC_MANAGER_ENUMERATE_SERVICE` (напр. обліковий запис у
  batch-сесії без групи INTERACTIVE/SERVICE у токені) Windows PowerShell 5.1 кидає тоді термінальний
  виняток «Cannot open Service Control Manager», який `-ErrorAction SilentlyContinue` не придушує, і
  весь Dry Run завершувався `[FAIL] Dry-run — Фатальна помилка` без жодної подальшої перевірки.
  Тепер збій переліку повертається як `EnumerationError`, компонент вважається відсутнім, а Dry Run
  показує окремий `[WARN] Служби` з причиною і продовжує решту перевірок. Поведінка з доступним
  переліком служб не змінилась. Регресія: self-test `DryRun/ServiceEnumerationDeniedIsWarnNotFatal`
  (suite `ServiceQuiescence`); наскрізно — `LocalOnly/DryRunRendersExplicitDisabledForBothDestinations`.

- **Fix(security): `Set-BRAVOProtectedRuntimeAcl` fail-closed на reparse point (#482).** Функція дотримується
  того самого reparse-КОНТРАКТУ, що й `Set-BRAVOProtectedDataDirectoryAcl` (спільний предикат
  `Test-BRAVOPathIsReparsePoint`, перевірка кожного компонента шляху окремо), але не тієї самої схеми.
  Відмінності: (1) дерево спочатку повністю перелічується, і лише потім починається `Set-Acl`;
  (2) ланцюг перевіряється до кореня диска (новий `Get-BRAVOReparsePointInPathChain`); (3) перевірки власника
  компонентів немає; (4) reparse point усередині дерева тепер ФАТАЛЬНИЙ (data-directory helper пропускає такі
  елементи з `WARNING`). Якщо runtime-корінь, будь-який його предок або будь-який елемент усередині дерева
  є junction/symlink, інсталятор кидає помилку з назвою шляху й дією оператора ДО першого `Set-Acl`; той самий
  ланцюг перевіряється strict-режимом (`-Strict`: зниклий компонент теж небезпечний; семантика
  `Test-BRAVOPathIsReparsePoint` для data-directory helper-а не змінена) безпосередньо перед переліком кожного
  каталогу й повторно перед кожним `Set-Acl`, і зміна на будь-якому рівні також перериває встановлення (throw, не
  пропуск). Комплект не постачає reparse point, а runtime виконує SYSTEM.
  Вплив на сумісність: встановлення, де шлях runtime-кореня містить reparse point у предках (mount point,
  junctioned-шлях), тепер завершується відмовою - перенесіть runtime на шлях без посилань. Так само відмовою
  завершується встановлення, де junction створено ВСЕРЕДИНІ runtime-дерева (наприклад, `LOGS`, перенесений на
  інший том через junction): раніше `Set-Acl` проходив крізь таке посилання, тепер - `throw` з назвою шляху.
  Елементи runtime з крапкою або пробілом у кінці імені (створюються лише через `\\?\`; Windows звертається до них
  під іншим іменем) і елементи із зарезервованими іменами пристроїв (`CON`, `NUL`, `COM1`, `nul.txt` тощо) теж
  призводять до відмови ДО першого `Set-Acl`. `BRAVO_TASKS_INSTALL.ps1 -ValidateOnly` (гейти `Install-BRAVOServer` /
  `Update-BRAVOServer`) не застосовує ACL, тому тепер попереджає (`WARNING`) про reparse point на шляху runtime;
  без цього гейт проходив, а крок `BRAVO_SETUP -Action Scheduler` оновлення падав і запускав відкат при кожному
  оновленні. Поведінка для
  звичайних шляхів та `Set-BRAVOProtectedDataDirectoryAcl` не змінена. OPERATIONS: дескриптори, відкриті до
  зачистки ACL, лишаються чинними - зупиняти завдання/сесії на час перевстановлення; THREAT_MODEL: hardlink
  (обидва напрямки) - залишковий ризик, `fsutil behavior` не змінюється. Відкрита знахідка (вікно між перевіркою й `Set-Acl`) очікує рішення власника, див. THREAT_MODEL. Self-test: 12 нових перевірок
  `Scheduler/RuntimeAclNormalPathUnchanged`, `RuntimeAclRefusesJunctionRoot`, `RuntimeAclRefusesJunctionAncestor`,
  `RuntimeAclRefusesJunctionChild`, `RuntimeAclRefusesSymlinkRootAndAncestor`,
  `RuntimeAclRefusesDeepJunctionChildNonAsciiPath`, `RuntimeAclMidRunSwapThrows`,
  `RuntimeAclPreflightEnumerationSwapThrows`, `RuntimeAclVanishedComponentThrows`, `RuntimeAclRefusesTrailingDotOrSpaceName`,
  `RuntimeAclRefusesReservedDeviceName`, `RuntimeAclValidateOnlyWarnsOnReparseRoot`; `Scheduler/ProtectedRuntimeRecursiveAcl`
  перевизначено як AST-перевірку тіла функції (повний обхід, перевірка ланцюга перед кожним `Set-Acl`).

- **Security: guard ідентифікаторів ловить значення, злите з іншим словом на межі регістру.**
  `ci/Test-BRAVOForbiddenPattern.ps1` другим проходом ділить токен ще й на межах регістру (`BRAVO-HostNameLogs` ->
  `BRAVO`, `Host`, `Name`, `Logs`); кеш вердиктів тепер чутливий до регістру. Знайдений так залишок у
  `.github/workflows/host-11-selftest.yml` прибрано: каталог логів на раннері — `%ProgramData%\BRAVO-Host11Acceptance`
  (нові прогони пишуть туди; старі логи лишаються в попередньому каталозі на хості). Self-test
  `StaticAnalysis/SiteIdentifierGuard[*]` — нові сценарії на синтетичних токенах. Злиття в одному регістрі не
  розпізнається.

- **Security: знеособлення реальних ідентифікаторів майданчиків і guard їх повернення (перенесено з 5.2.6, D7).**
  Реальне ім'я хоста в документах, коментарях, fixture і перевірках self-test замінено заглушкою `HOST-11`; workflow
  ручного self-test на self-hosted раннері перейменовано на `.github/workflows/host-11-selftest.yml`, мітка раннера —
  `host-11` (мітку на самому раннері перейменовує власник). Посилання на evidence-гілку rc4 подано із заглушкою.
  `ci/Test-BRAVOForbiddenPattern.ps1` перевіряє всі текстові файли репозиторію на токени, SHA-256 яких збігається зі
  списком знеособлених значень (зокрема всередині складених токенів і в UTF-16); self-test
  `StaticAnalysis/SiteIdentifierGuard[*]`. Поведінка коду не змінюється. Історію 5.2.6 зведено merge-комітом
  `-s ours` з `master`. `RUNTIME_MANIFEST.json` перегенеровано штатним скриптом.

- **Fix: self-test: проби `Framework/SuiteSelectionContract` падали при in-process запуску під батьком із `2>&1` (#483).**
  Зовнішній `2>&1` потрапляв на native-виклики дочірніх процесів проб, stderr дитини ставав `NativeCommandError` і під `Stop` кидався в catch проби (`ProbeExecution`, `UnknownSuiteExitsNonZeroUnderFile`, `FileInvocationCommaFormNeverSilentlyMisselects`). Тепер усі запуски йдуть через один хелпер з `EAP=Continue` і `2>$null`: результат залежить лише від коду завершення й stdout. Нова перевірка: `Framework/SuiteSelectionContract.ProbeChildSurvivesMergedParentStderr`.

- **Security: guard проти повернення файлів AI-агентів у продуктове дерево.**
  Нова канонічна політика `ci/BRAVOAgentFilePolicy.ps1` позначає (без урахування регістру, на будь-якій глибині)
  каталоги `.claude` і `.codex` та файли `AGENTS.md`, `CLAUDE.md`, `.mcp.json`; схожі імена
  (`CLAUDE.md.example`, `my.claude/x`, `docs/agents/...`) не збігаються. Застосовується у двох місцях: self-test
  `Governance/NoAgentFilesInTree.*` (корінь є верхом git work tree - перевіряється git-індекс, збій git є FAIL;
  інакше, зокрема у встановленому комплекті без git, - файлова система) і гейт `AGENT_FILES_IN_ARTIFACT` у
  `ci/New-BRAVOReleaseArtifact.ps1` (перевірка розпакованого staging до манифестів; збірка падає зі списком до 10
  шляхів). `RUNTIME_MANIFEST.json` перегенеровано штатним скриптом.

- **Fix: Archive: retention видаляв прострочену неперевірену COMPLETE generation, коли перевірених копій менше за мінімум (#335).**
  COMPLETE generation, яку через транзієнтну помилку читання (ACL, зайнятий файл) не вдалося перевірити, не
  потрапляла до захищених і видалялась за віком. Якщо перевірених копій менше за `minimumRetainedVerifiedBackups`,
  це могла бути остання ціла копія. Тепер, поки захищених копій менше за мінімум, жодна COMPLETE за віком не
  видаляється (WARNING «строк зберігання минув, але перевірених копій … менше за …»); коли мінімум виконано,
  поведінка не змінилась. Перенесено з `hotfix/5.2.5` (`935ee07`, знахідка рев'ю бекпорту #335). Нова перевірка:
  `BackupConsistency/ExpiredUnverifiedCompleteKeptWhileProtectedBelowMinimum`.

- **Fix: Maintenance: невдалий `-ForceRestore` без стану чи з пошкодженим станом писав файл без полів слоту (#438).**
  `BRAVO_RESTORE_STATE.json` тоді містив лише лічильник, без `Status`/`ScheduledOccurrence`/`Reason`. Читач
  `5.2.4` звертається до `$restoreState.Status` напряму під StrictMode 2.0, тож після rollback на `5.2.4`
  Maintenance падав би на кожному прогоні. Тепер відсутні поля слоту пишуться порожніми (як у
  `Write-BRAVORestoreForcedOutcome`); `Pending` для слоту примусовий шлях і далі не створює. Перенесено з
  `hotfix/5.2.5` (`1df6268`, знахідка рев'ю бекпорту #438). Перевірку
  `Maintenance/RestoreBeginThenForceFailureSemanticsAndNoSlotFieldsFromForce` розширено: виразом читача `5.2.4` під
  StrictMode 2.0 для відсутнього і пошкодженого стану.

- **Security: runtime guard: ідентифікатор SemVer із кінцевим переносом рядка проходив як числовий.**
  У `ConvertTo-BRAVOComparableVersion` і `Compare-BRAVOComparableVersion` валідація та класифікація
  prerelease/build-ідентифікаторів закінчувалась якорем `$`, який у .NET збігається і перед кінцевим `\n`.
  Тож ідентифікатор `1\n` (напр., `5.2.5-rc.1`, `\n` перед `+build`) проходив як числовий і міг виглядати новішим
  за записану версію. Тепер якір `\z`, а malformed версія йде fail-closed шляхом. Перенесено з `hotfix/5.2.5`
  (`f817e5f`, знахідка рев'ю бекпорту в 5.2.5-rc.8). Нова перевірка: `VersionState/NewlineInIdentifierFailsClosed`.

- **Інженерні правила для розробників — у `docs/engineering/`.** Правила
  архітектури, життєвого циклу релізу, інваріантів безпеки runtime,
  PowerShell 5.1, безпеки, тестування, конфігурації й мовної політики
  документації тепер живуть у нейтральних документах
  `docs/engineering/*.md` (індекс — `docs/engineering/README.md`);
  посилання в коментарях коду, self-test і design-документах оновлено. Із
  дерева прибрано службові файли локальних інструментів розробки, що не
  входять у продукт, разом із двома службовими скриптами `Tools\` (не
  runtime) і їхніми записами в `RUNTIME_MANIFEST.json`; відповідні два
  кроки CI видалено. Runtime-поведінка не змінювалась: зміни в `*.ps1` /
  `*.psm1` — лише коментарі, а в self-test — ще й тексти повідомлень.
  Жоден опублікований тег цих двох скриптів не містив, тож оновлення
  сервера з релізного комплекту «сиріт» не залишає.

- **Fix: консистентність знімка legacy-синхронізації BAZA (follow-up #501).** Закрито дві прогалини
  класифікації з PR #502, обидві fail-open.
  1. Обхід знімка неатомарний. Файл, що з'явився в уже обійденому каталозі до старту WinSCP і був
     пропущений WinSCP із кодом `0`, ставав `ПОПЕРЕДЖЕННЯ`. Тепер «новим» є лише об'єкт поза знімком,
     створений строго після межі старту передачі (`CreationTimeUtc` > `SyncStartUtc`). Межа
     встановлюється після знімка, безпосередньо перед стартом WinSCP, на фронті тіку системного
     годинника (не більше двох тіків очікування) і зі звіркою з `Stopwatch` на крок годинника назад.
     Час створення довіряється лише на локальному Fixed-томі NTFS/ReFS без UNC, мережевого диска та
     junction/mount point. Решта — ERROR, зокрема перейменування й переміщення, бо час створення
     зберігається.
  2. Пост-аудит бачить лише живе дерево. Об'єкт знімка, видалений чи перейменований локально під
     час циклу, міг дати `УСПІШНО`, а нове ім'я перейменованого — `ПОПЕРЕДЖЕННЯ`. Тепер після
     пост-аудиту знімок звіряється з деревом: новий `Compare-BRAVOBazaLocalSnapshotToLiveTree` у
     `BRAVO.BazaSync`, один потоковий прохід. Для зниклих об'єктів у тій самій сесії виконується
     read-only stat у хмарі для зниклих і змінених об'єктів, не більше 1000, без повного
     сканування.
     - Зниклий об'єкт без версії знімка у хмарі (той самий тип, розмір і час до секунди) — ERROR
       `[ЗМІНЕНО ПІД ЧАС СИНХРОНІЗАЦІЇ]`. Сюди належить і змінений, перезалитий `-mirror` та потім
       видалений файл.
     - Із версією знімка у хмарі — INFO `[ЗНИК ЛОКАЛЬНО, У ХМАРІ Є]`, без впливу на результат.
     - Змінений файл знімка, якого немає в залишку пост-аудиту (зник під час обходу пост-аудиту й
       з'явився знову з іншим вмістом), — ERROR, якщо у хмарі немає ні версії знімка, ні поточної
       версії.
     - Зміна типу файл ↔ каталог — ERROR. Неможливість звірити — теж ERROR. Збій stat окремого
       шляху робить невідомим лише цей об'єкт.
     - Об'єкт аудиту ДО, якого немає в успішному знімку й у пост-аудиті, вважається переданим лише
       за підтвердженням у хмарі (той самий вид, для файлу розмір і час поточної локальної версії);
       наявність на диску сама не доводить передачі (відтворений після пост-аудиту файл — ERROR).
  Об'єкт поза знімком, шлях до якого проходить через reparse point, теж не може бути «новим»: живий
  ланцюг від кореня тому, включно з коренем синхронізації та його предками, перевіряється для
  кожного кандидата, бо junction, створений під час обходу знімка, у знімок не потрапляє, а корінь
  може бути підмінений після початкової перевірки.
  `CompletedCount` рахується зіставленням шляхів аудиту ДО з пост-аудитом і порушеннями знімка, а не
  різницею кількостей. Об'єкт, що зник чи змінився локально без підтвердженої версії у хмарі, не
  рахується переданим, а перейменований рахується один раз. Рядок `Результат <компонент>: …` називає
  кількість таких об'єктів.
  Якщо знімок циклу не створено, об'єкт аудиту ДО, якого немає ні в пост-аудиті, ні локально, дає
  ERROR. Раніше код WinSCP `0` з порожнім пост-аудитом давав `УСПІШНО`. Те саме для успішного
  знімка: об'єкт аудиту ДО, що зник до обходу знімка (його немає у знімку, в пост-аудиті й
  локально), не рахується переданим і дає ERROR; об'єкти, що Є в успішному знімку, лишаються на
  звіряння знімка. Знімок покриває об'єкт аудиту ДО лише за того самого виду (файл/каталог) і,
  для файлу, розміру не меншого за розмір в аудиті ДО (зростання — звичайне дописування, його
  перевіряє звіряння знімка): файл, замінений каталогом чи зменшений, оригінал не захоплює, не
  рахується переданим і дає ERROR. Обмеження: аудит ДО не має часу зміни чи хешу, тож заміна
  файлом рівного або більшого розміру не виявляється. Нові поля outcome — `SnapshotUnavailableVanishedCount` і
  `SnapshotUnavailableVanished` (шляхи) — несуть зниклі об'єкти в обох випадках.
  Те саме правило діє, коли знімок циклу запитано, але він не вдався: об'єкт аудиту ДО, якого
  немає в залишку пост-аудиту, рахується переданим лише за повним stat у хмарі (той самий вид,
  розмір і час локальної версії, прочитаної безпосередньо перед цим stat), зібраним у тій самій
  сесії пост-аудиту (`Add-BAZASnapshotUnavailableEvidence`); наявності на диску для цього
  недостатньо, а зміна чи видалення файлу вже після перевірки у хмарі хибної ERROR не дає.
  Причину «не перевірено у хмарі» в ERROR приписано лише об'єктам зі збоєм stat; підказку про
  збій знімка додано лише тоді, коли знімок справді не вдався. Підтвердження у хмарі для об'єкта
  аудиту ДО при збої знімка чи поза знімком вимагає, щоб файл не був меншим за розмір в аудиті ДО
  (як і правило покриття знімком). Зникнення об'єкта аудиту ДО з несумісним для SFTP ім'ям — ERROR
  за будь-якого стану знімка; зміна такого файла, що лишається непереданим, — деградована
  `ПОПЕРЕДЖЕННЯ`, як до #501, а не ERROR.
  `Get-BRAVOBazaLocalSnapshot` отримав додаткову властивість `ReparsePointDirectoryCount` (лише з
  `-IncludeDirectories`). Outcome legacy-циклу отримав нові поля: `VanishedAfterBackupCount`,
  `SnapshotConsistencyVerified`, `SnapshotDriftViolationCount`. `SyncStartUtc` тепер означає межу
  старту передачі, а не час початку знімка. Інкрементальний двигун, ключі конфігурації, коди
  завершення й persisted state не змінено. Опис гарантій і залишкових гонок — `OPERATIONS.md`.
  Self-test: блок `Archive/501/*` — 48 перевірок (було 19), серед них 29 нових `Archive/501/F*`.
  RED на `dd4984e` відтворено для обох прогалин. Виправлення за рев'ю (повторна поява з іншим
  вмістом, junction) підтверджено мутаційною перевіркою. Відкат — revert коміту, міграція не потрібна.
  Acceptance на реальному сервері (NTFS, справжній WinSCP/SFTP, LIMS змінює дерево під час
  синхронізації) не виконано.

- **Fix: Discovery більше не кидає виняток на відсутньому диску, недосяжному UNC і значеннях `bravo.ini` без каталожної частини.** Стосується `modules/BRAVO.Discovery`. Раніше `Join-Path` на шляху з диска, якого зараз немає, `Test-Path -PathType Container` на недосяжному UNC (`IOException`) і `Split-Path -Parent` для `MODEL=lims` / `D:lims` (порожній результат) переривали `Resolve-BRAVOInstallationDiscovery` та `Test-BRAVODiscoveryResult` аварією. Тепер шляхи на потенційно офлайн-коренях з'єднуються лексично (приватний `Join-BRAVODiscoveryPathLexical`, на наявних дисках результат збігається з `Join-Path`), відсутній диск у `Test-BRAVODiscoverySourceDirectory` дає `Kind = Unreadable` (`Presence = Error`, причина `диск X: недоступний: <шлях>`) замість хибного `Absent`, явні override (включно з `BravoIniPath`) і перевірки `bravo.ini`/`httpd.conf` на недосяжний UNC повертають `Value = $null` з причиною `вказує на каталог, якого не існує або недоступний (...)`, `Test-BRAVODiscoveryResult` повідомляє звичайну проблему замість винятку, помилка перевірки каталогу призначення (самого чи його предка) тепер окрема проблема, а не прийняття вищого предка, і обхід предків зупиняється на першій помилці, а `MODEL` без каталожної частини стає `Absent` з `AbsenceKind = NoPath`. Значення на наявних дисках, пріоритет джерел, формат baseline, коди завершення та конфігурація не змінені. Self-test: `Discovery/MissingDrive*`. Acceptance на реальному сервері з відключеним диском/недосяжним UNC не виконувався.

- **Fix: legacy-синхронізація BAZA більше не дає хибну `ПОМИЛКА` через файли, створені під час
  прогону (#501).** Стосується лише legacy-шляху `Sync-FolderToSFTP`, до якого `Invoke-BRAVOBazaCanonicalSync`
  доходить за явного `backupMonitoring.SFTP.BAZA.Mode = "Legacy"`; типовий двигун `IncrementalAppendOnly` не
  змінено. У випущених 5.2.x (без #292) `-SyncBAZA` завжди йде legacy-шляхом, тож цей фікс діє на них лише після
  оновлення або окремого backport. Причина: після WinSCP пост-аудит повторно порівнював із хмарою ЖИВЕ локальне
  дерево, і файли, які LIMS створила під час роботи WinSCP, виглядали неперенесеними: «WinSCP повернув код 0,
  але синхронізація ... часткова», `Результат: ПОМИЛКА`, код `50`. Тепер безпосередньо перед стартом WinSCP для
  кожного компонента окремо знімається знімок локального дерева (канонічний `Get-BRAVOBazaLocalSnapshot` з новими
  необов'язковими `-IncludeHiddenSystem`/`-IncludeDirectories`; виклик без них не змінився), у журналі —
  `Знімок циклу <компонент>: CycleId=...; SyncStartUtc=...`. Залишок пост-аудиту класифікується за знімком, а не
  за `LastWriteTime` і без часового запасу: не переданий об'єкт знімка — ERROR, як і раніше; змінений під час
  передачі (розмір/час, зник або шлях змінив тип файл/каталог) — окремий клас `[ЗМІНЕНО ПІД ЧАС СИНХРОНІЗАЦІЇ]`, теж ERROR; новий об'єкт, якого не було у знімку, —
  WARNING `[З'ЯВИВСЯ ПІД ЧАС СИНХРОНІЗАЦІЇ]` із переліком (до 20 шляхів у підсумку, решта — у рядках `AUDIT`).
  Усе, що не зіставляється зі знімком однозначно (знімок не вдався, невідомий чи змінений нормалізацією шлях,
  об'єкта вже немає, `UploadUpdate` поза знімком), лишається ERROR. Ненульовий код WinSCP, таймаут і недоступний
  пост-аудит — ERROR без змін. Якщо лишилися тільки нові об'єкти, рядок `-SyncBAZA` `Результат:` має нове
  значення `ПОПЕРЕДЖЕННЯ` (одне слово; моніторинг за `\S+` бачить його як попередження), код завершення `10`
  (наявний `SuccessWithWarnings`), консольний підсумок жовтий, крок компонента — WARNING, Operations-подія несе
  `newAfterCutoff`. Пріоритет: `ПОМИЛКА` > `ПРОПУЩЕНО (...)` > `ПОПЕРЕДЖЕННЯ` > `УСПІШНО`. У нічному Archive такий
  компонент — WARNING з причиною «нові під час синхронізації». Нових ключів конфігурації, кодів завершення й змін
  persisted state немає; host-key pinning і поведінка на SFTP не змінені; запитів до SFTP не додано (2
  `CompareDirectories` на цикл), додано один локальний перелік дерева на legacy-цикл. Відкат — revert коміту,
  міграція не потрібна. Self-test: 19 перевірок `Archive/501/*`. Acceptance на реальному сервері (legacy-режим,
  WinSCP/SFTP, LIMS пише файли під час синхронізації) не виконано.

- **Feat: профілі напрямків резервного копіювання — «куди копіювати» (#282, хвиля 2).**
  Чотири профілі власника відповідають топологіям наявних пресетів Configurator і пишуть лише наявні
  прапорці, без нових ключів конфігурації: `Cloud` (Хмара, дефолт) ~ `LocalPlusSFTP`, `CloudAndSamba` ~
  `LocalPlusSFTPAndSMB`, `SambaOnly` ~ `LocalPlusSMB`, `LocalOnly` ~ `LocalOnly`. Таблиця пресетів винесена в
  чисту `Get-BRAVOConfiguratorPresetOverrideSet` (поведінка `Invoke-BRAVOConfiguratorPreset` не змінилась), а
  набори профілів `Get-BRAVOConfiguratorBackupDestinationProfile` визначено явно: дефолти нової інсталяції
  дорівнюють дефолтам конфігурації, крім вимикачів напрямків, тож `Cloud`/`CloudAndSamba` не пишуть
  BAZA-прапорців (`BAZA_WWW_SFTP` лишається `$false` і вмикається свідомо для сервера), на відміну від
  UI-пресетів `LocalPlusSFTP`/`LocalPlusSFTPAndSMB`. Профілі з Samba додатково пишуть
  `componentSettings.SMB.ArchiveCopy = $true`: дефолт `ArchiveCopy = $false`, і `SMB.Enabled` сам нічого не
  копіює, тож профіль «Samba» без нього мовчки не давав би копії на NAS. `SambaOnly` і `LocalOnly` вмикають
  `BAZA_APP_LOCAL`/`BAZA_WWW_LOCAL`, бо BAZA-over-SMB немає, а `BAZA_*_SFTP` без SFTP не діють. Пресет
  Configurator на налаштованому сервері, як і раніше, не чіпає `ArchiveUpload`/`ArchiveCopy`.
  `deploy\Install-BRAVOServer.ps1` отримав `-BackupDestination` (ValidateSet, дефолт `Cloud`): профіль
  застосовується лише з `-SeedLocalConfig` і лише до НОВОГО `BRAVO.local.config`, який пише канонічний
  `New-BRAVOConfiguratorSeedLocalConfig` (той самий серіалізатор і перевірка повторним читанням із
  відкатом, що й Apply; атомарний запис без перезапису). Наявний файл не змінюється, і інсталятор
  повідомляє, який профіль не застосовано. Глобальний дефолт `SMB.Enabled` не змінено: розгорнуті
  сервери поводяться як раніше, а «Samba вимкнено» для нових інсталяцій — явне значення в новому файлі.
  Health показує вимкнений головним вимикачем напрямок одним INFO-рядком у підсумку консолі
  (`Complete-BRAVOHealthResult`) і у звіті «ВСЕ СПРАВНО»: «Хмара (SFTP): вимкнено конфігурацією»,
  «NAS/SMB: вимкнено конфігурацією» (`Get-BRAVOHealthDisabledDestinationLines`), без WARNING і без зміни
  коду завершення. «Лише локально» охоплює дані й журнали; сповіщення, Operations і запит публічної IP —
  ні (рішення власника). Новий набір self-test `BackupDestinations`: точні прапорці кожного профілю,
  ефективні напрямки через канонічні функції, запис нового й незмінність наявного файлу (реальний блок
  кроку 4 інсталятора в окремому процесі), рядки Health, і сторож вихідних каналів
  `BackupDestinations/EveryOutboundChannelGatedByStorageEffective`: кожне місце runtime-коду, що
  відкриває WinSCP-сесію чи процес WinSCP.com або підключає NAS через `New-PSDrive`, має бути досяжне
  лише під `storageEffective.SFTP`/`SMB` (AST-аналіз умов, ранніх виходів і всіх викликів функції).
  Винятки названо з причиною: `BRAVO_BAZA_RECONCILE.ps1` і ручне відновлення
  `BRAVO_DATA_RESTORE.ps1 -Source SFTP`.
  Явний `-BackupDestination LocalOnly` більше не fail-open (#434): раніше без `-SeedLocalConfig` або з
  наявним `BRAVO.local.config` інсталятор лише попереджав «НЕ застосовано» і завершувався кодом 0, хоча
  SFTP/SMB лишались ефективно увімкненими. Тепер без `-SeedLocalConfig` і без наявного файла інсталятор
  зупиняється в кроці 0, до UAC-перезапуску, завантаження й будь-якого запису; наявний файл крок 4
  перевіряє за ефективними значеннями (канонічні `Read-BRAVOLocalConfigurationOverrides` ->
  `Resolve-BRAVORawConfiguration` -> `Get-BRAVOEffectiveStorageConfiguration` і нова чиста
  `Test-BRAVOConfiguratorBackupDestinationEffective`) і за ефективно ввімкненого SFTP чи SMB зупиняється
  з назвою каналу та порадою, що змінити; файл не змінюється. Якщо наявний файл уже вимикає обидва
  канали, інсталятор повідомляє, що `LocalOnly` у силі. `BackupDestinations/InstallerExistingConfigUntouched`
  закріплює «файл не чіпаємо / без seed не створюємо» для запуску без `-BackupDestination`.
  Той самий fail-closed контракт тепер діє для всіх чотирьох профілів, і все, що може відхилити явний
  `-BackupDestination`, перевіряється в кроці 1 — після SHA-256, провенансу й гейта каналу, але ДО
  копіювання в каталог інсталяції, тож відмова не лишає часткового runtime чи `VERSION.json`, а повторний
  запуск після виправлення працює (#434). Комплект без модулів `BRAVO.Configurator` або без потрібних функцій
  профілю напрямків (як знімок developer; визначення функцій звіряються розбором AST у staged-каталозі, без
  імпорту) відхиляється з підказкою `-Tag`/`-ZipPath`; наявний `BRAVO.local.config`
  читається канонічним reader-ом зі staged-комплекту, і нерозбірний файл або файл, з яким ефективні
  `SFTP.Enabled`, `SMB.Enabled` чи `SMB.ArchiveCopy` суперечать профілю, зупиняє інсталяцію з назвою
  профілю й каналу; файл не змінюється. `Test-BRAVOConfiguratorBackupDestinationEffective` для SMB тепер
  порівнює й ефективну копію на NAS (`ArchiveCopy`), тож `CloudAndSamba` при файлі без `ArchiveCopy` не
  вважається в силі. Без `-BackupDestination` поведінка як на developer: для комплекту без
  `BRAVO.Configurator` або без цих функцій `-SeedLocalConfig` знову копіює `BRAVO.local.config.example`
  з попередженням, що всі ключі в ньому закоментовані.
  Перед кожним імпортом коду комплекту інсталятор тепер звіряє його з `RUNTIME_MANIFEST.json` (#434):
  `Assert-BRAVOInstallBundleIntegrity` викликає канонічну `Test-BRAVORuntimeManifestIntegrity` з
  `BRAVO_RUNTIME_GUARD.ps1` того самого комплекту (той самий код, що й гейт кроку 5; власного переліку хешів
  в інсталяторі немає). SHA-256 архіву не захищає від локального архіву зі «своїм» `.sha256` поруч чи від
  підміни розпакованих файлів, а guard кроку 5 запускався вже після імпорту модулів `BRAVO.Configurator` у
  кроках 1 і 4. Тепер для явного `-BackupDestination` staged-каталог перевіряється в кроці 1, тож підмінений
  комплект відхиляється до копіювання без `VERSION.json`. Розгорнутий каталог перевіряється в кроці 4 перед
  канонічним seed і перед перевіркою профілю; за розбіжності інсталятор зупиняється кодом 1 і не імпортує
  код комплекту. Розгорнуті файли, як і після гейта кроку 5, не видаляються. Неявний запуск із комплектом без
  `BRAVO.Configurator` (копія прикладу) коду комплекту не імпортує й не змінився.
  `Test-BRAVOConfiguratorBackupDestinationEffective` для SFTP тепер порівнює й ефективне вивантаження архіву
  `SFTP.ArchiveUpload` з тим, що дав би seed профілю (профіль його не пише, тож береться дефолт
  `Get-BRAVODefaultConfiguration`). Тому `Cloud`/`CloudAndSamba` при `SFTP.Enabled = $true`, але
  `ArchiveUpload = $false` більше не вважаються в силі. Для `SambaOnly`/`LocalOnly` значення `ArchiveUpload`
  на рішення не впливає. Сторож `EveryOutboundChannelGatedByStorageEffective` зараховує вимикач лише з умови тієї
  гілки, у тілі якої стоїть канал. Канал у `else` чи в пізнішій `elseif` більше не вважається захищеним умовою
  попередньої гілки, окрім `else` після умови, що є рівно запереченням вимикача.
  Для явного `-BackupDestination` код комплекту в кроці 1 більше не імпортується з `-StagingRoot` (#434):
  цей каталог (дефолт `C:\Temp\BRAVO_INSTALL`) може бути створений заздалегідь і доступний на запис
  звичайному користувачеві, тож модуль, підмінений між перевіркою цілісності й `Import-Module`, виконався б
  із правами адміністратора. Тепер архів копіюється в приватний тимчасовий каталог елевованого процесу
  (`$env:SystemRoot\Temp`, випадкова назва), його SHA-256 повторно звіряється з уже перевіреним
  значенням, і перевірка можливостей, `Assert-BRAVOInstallBundleIntegrity` та імпорт виконуються над тією
  самою розпакованою копією; каталог видаляється після перевірки. Копіювання robocopy зі staged-каталогу
  в каталог інсталяції не змінилось. SHA-256 `BRAVO.local.config` (або факт його відсутності), знятий у
  кроці 1, звіряється перед першим записом у каталог інсталяції: файл, змінений чи створений після
  перевірки, зупиняє інсталяцію до копіювання, а не після неї. Перевірка можливостей комплекту тепер
  вимагає й визначень `Get-BRAVODefaultConfiguration`, `Resolve-BRAVORawConfiguration`
  (`BRAVO.Configuration.psm1`) і `Get-BRAVOEffectiveStorageConfiguration` (`BRAVO.Discovery.psm1`), а не лише
  наявності їхніх `.psd1`. Сторож `EveryOutboundChannelGatedByStorageEffective` зараховує вимикач у
  власній гілці каналу лише як позитивну вимогу: не під `-not`/`!` і поєднану з іншими умовами лише через
  `-and`. `if (-not <вимикач>) { канал }` і `if (<вимикач> -or <інше>) { канал }` більше не вважаються
  захищеними. Приватний каталог перевірки кроку 1 тепер лежить у `$env:SystemRoot\Temp`, а не в
  `%TEMP%` користувача, і створюється одразу із захищеним DACL (без успадкування; FullControl лише `BUILTIN\Administrators` і `NT AUTHORITY\SYSTEM`, власник
  Administrators; невдача — відмова), `BRAVO.local.config` читається один раз, і канонічний reader розбирає
  копію саме тих байтів, з яких знято відбиток, а для явного `-BackupDestination` після імпорту приватної
  копії кожна потрібна функція мусить бути експортована своїм модулем — інакше відмова до копіювання.
  `BRAVO.local.config` із комплекту більше не копіюється в каталог інсталяції (robocopy `/XF`), а для `SambaOnly`/`LocalOnly` перевірка профілю вимагає й ефективних `BAZA_APP_LOCAL`/`BAZA_WWW_LOCAL` = `$true` (`Get-BRAVOEffectiveSynchronizationConfiguration`).
  Після злиття з developer (вивантаження LOGS, #332/#364): `Test-BRAVOSftpCredentialsRequired` у self-test
  викликається з `-RuntimeLogSyncEnabled`; синхронізація runtime-журналів і власних логів Maintenance
  вимагає `componentSettings.SFTP.RuntimeLogSyncEnabled` ТА `storageEffective.SFTP.Enabled`, тож профілі
  `LocalOnly`/`SambaOnly` (SFTP вимкнено) вимикають і її — окремого перемикача профілю не потрібно, а сторож
  вихідних каналів бачить нові місця як захищені. Сторож тепер аналізує похідні прапорці й ранній вихід з
  полярністю: змінна — вимикач, лише коли кожне її присвоєння є `вимикач`, `вимикач -and інше` чи `-or` самих
  вимикачів (не `-not вимикач`, не `вимикач -or інше`), а ранній вихід зараховується, лише коли умова
  заперечує вимикач і кожна гілка `if` завершує потік (`return`/`exit`/`throw`/`continue`/`break` в кінці
  блока); `if (вимикач) { return }` чи вкладений `return` не рахуються. Неявний профіль (`-SeedLocalConfig`
  без `-BackupDestination`, файла ще немає) тепер проходить ту саму звірку експорту функцій профілю в
  кроці 1 над приватною копією, до копіювання: комплект, що функцію визначає, але не експортує, вважається
  несумісним, і крок 4 створює `BRAVO.local.config` з прикладу (як для комплекту без функцій), а не падає на
  імпорті після розгортання. `New-BRAVOConfiguratorSeedLocalConfig` хешує кандидата до атомарного `Move` і
  перед успіхом чи rollback звіряє поточний файл: паралельна заміна дає `Stage = Conflict` без видалення чи
  відновлення чогось (раніше чужий файл приймався за успіх або видалявся rollback-ом).

- **Безпека (SFTP, #480, F3): `sftpHostKey` перевіряється за форматом скрізь, `*`/`acceptnew`/керуючі символи відхиляються fail-closed, значення береться в лапки в WinSCP-скриптах.**
  Раніше валідатор авторизації лише вимагав непорожній рядок і діяв лише для
  `BRAVO.local.config`, а `-hostkey=$HostKey` вставлявся в WinSCP-скрипт без
  лапок: значення `*` вимикало перевірку ключа сервера, а CR/LF у значенні
  дозволяв дописати довільні команди WinSCP. Тепер `Test-BRAVOSshHostKeyFingerprint`
  / `ConvertTo-BRAVOSshHostKeyFingerprint` (BRAVO.Configuration.Schema) приймають лише
  `<тип> <біти> <відбиток>` (SHA-256 — 43 символи base64, `SHA256:` на вході приймається й відсікається під час
  нормалізації, бо .NET-збірка WinSCP відхиляє префіксну форму; або MD5 з 16 hex-пар;
  кілька ключів через `;`; `ssh-ed448` не допускається — збірка його відхиляє), валідатор реєстру `SshHostKeyFingerprint` замінив
  `NonEmptyString`, а кожен споживач (Archive, Health, DataRestore, BazaSync,
  Maintenance, `BRAVO_DRY_RUN`, `BRAVO_BAZA_RECONCILE`) перевіряє значення сам
  (покриває і legacy `BRAVO.config`) та пише `-hostkey="..."` у лапках.
  **Зміна поведінки (BREAKING для майданчиків із `*` чи значенням не за форматом):**
  `BRAVO.local.config` з невалідним `sftpHostKey` зупиняє завантаження конфігурації
  (`30`, до локального архіву); у `BRAVO.config` Archive створює локальний архів без
  SFTP і завершується `30`, `-SyncBAZA` і Health (замість `70`) також дають `30`;
  `-SyncBAZA` тепер повертає `30` для БУДЬ-ЯКОЇ помилки SFTP-конфігурації
  (`Test-SFTPConfig` = false: немає WinSCP, облікових даних, невалідний host key), раніше `50`;
  `BRAVO_BAZA_RECONCILE` з невалідним ключем завершується `30` (не `90`); Maintenance
  (trace/власний лог) за невалідного ключа лише `WARNING` і пропуск (без `30`), Health за
  зайнятого WinSCP відкладає перевірку на наступний запуск (`10`). Перший ASCII-бар'єр
  валідатора тепер регістрозалежний (`-cnotmatch`): U+212A/U+0130 відхиляються.
  Повідомлення не містять значення. Тести: `SshHostKey/FormatValidatorTable`,
  `SshHostKey/RegistryUsesFormatValidator`, `SshHostKey/EveryConsumerQuotesAndValidatesHostKey` (тепер вимагає `ConvertTo-` для кожної змінної в `-hostkey="$var"`),
  `SshHostKey/NormalizedValueAcceptedByWinScpAssembly`, `SshHostKey/ReconcileInvalidHostKeyExitsInvalidConfiguration`,
  `Loader/SftpHostKeyAcceptAnyOverrideFailsClosed`, `Archive/HostKey*`,
  `Archive/SyncBazaInvalidSftpConfigurationExits30`, `Health/OrchestrationInvalidHostKeyGivesInvalidConfiguration`,
  `BazaSync/InvalidHostKeyFailsBeforeWinSCPSession`.

- **Виправлено (безпека): єдиний fail-closed шар маскування секретів для сповіщень, подій Operations і алертів Maintenance (#481, F7, #452 п. 1).**
  Текст, що залишає сервер, раніше мав різні й неповні бар'єри: сповіщення
  `BRAVO.Notifications` не маскували нічого (пароль 7-Zip без `-p`/`password=`
  контексту, тексти винятків CredRead), події Operations і їхній локальний
  outbox зберігали сирі `message`/`details` та тексти помилок, Maintenance
  `Send-SlackAlert` клав сирий текст у черги, а `Invoke-CommandWithLog` писав у
  журнал і в алерт сирий вивід 7-Zip/`bravocmd.exe` та текст винятку запуску.
  Тепер `BRAVO.Logging` експортує `Register-BRAVOEgressSecretSource`,
  `Unregister-BRAVOEgressSecretSource`, `Resolve-BRAVOEgressSecretSet` і
  `Protect-BRAVOEgressText`: кожен runtime (Archive/Health/Maintenance/
  DataRestore, `BRAVO_RESTORE_TEST.ps1`) реєструє джерело секретів на
  `Get-BRAVOLogMaskSecretSet`, а `ConvertTo-BRAVONotificationPayloadText`
  (нові `-KnownSecret`, `-OmittedContext`) маскує текст ДО обрізання по
  довжині; `Send-BRAVONotificationChunks` додатково маскує кожен chunk за
  шаблонами, винятки CredRead і `EndpointError` теж маскуються.
  `Send-BRAVOOperationsEvent` маскує `message`/`component`/`services`/`details`
  (рекурсивно до глибини 8) до конверта, а `LastError`/`DeadLetterReason`
  маскуються централізовано; дренаж (у кожному процесі, що дренує outbox, зокрема
  `BRAVO_OPERATIONS_HEARTBEAT.ps1`, який тепер теж реєструє джерело секретів)
  маскує `payload` лише застарілих items без `EgressMasked` (файли на диску не
  переписуються; нові items уже замасковані й несуть `EgressMasked = true`).
  Прямі виклики `ConvertTo-BRAVONotificationPayloadText` в Archive/Health/
  Maintenance передають `-OmittedContext` (severity), тож заглушка fail-closed
  зберігає рівень; `Send-SlackAlert` маскує після ранніх виходів
  (SUCCESS/`route=none`). Коли маскування неможливе,
  назовні йде заглушка, а в журнал — один WARNING без тексту
  (`-Secondary`, код завершення не змінюється). `Invoke-CommandWithLog`
  маскує вивід і текст винятку; `BRAVO.Operations` тепер сам імпортує
  `BRAVO.Logging` (вкладений імпорт раніше давав `CommandNotFound` у
  `Write-BRAVOLog`). #452 п. 1: INFO-початок, SUCCESS і headline збою
  перевірки цілісності 7-Zip форматують шлях архіву одним хелпером
  `Format-BRAVOSevenZipLogPath` (маскування пароля, CR/LF -> пробіл); п. 2
  (політика коротких паролів): рішення власника (2026-10-19) — лишити суворе
  маскування, `Protect-BRAVOLogSecret -KnownSecret` маскує кожне входження
  відомого секрету незалежно від довжини і в локальному журналі, і в копії
  для SFTP; зміни коду немає, політику задокументовано (`OPERATIONS.md`,
  `THREAT_MODEL.md`), оператору рекомендовано довший пароль архіву. Тести:
  `Egress/*`, `Operations/OutboxItemOnDiskHasNoSecret*`,
  `Operations/ModuleImportsLogging`, `Maintenance/SendSlackAlertMasksBeforeQueue`,
  `Maintenance/CommandRunnerMasksOutputAndCatch`,
  `SevenZipDiagnostics/AllRecordsFormatPathIdentically`,
  `SevenZipDiagnostics/ShortKnownSecretMaskedEverywhereIncludingPath`,
  `SevenZipDiagnostics/RemoteLogCopyKeepsStrictShortSecretMasking`.
- **Виправлено (Maintenance, реставрація): рішення про реставрацію перераховується після отримання lock і перед `bravocmd.exe` (#476).**
  `$shouldRestore` і `$missedRestoreDue` обчислювалися один раз до очікування
  lock (до `OperationLockWaitMinutes`, типово 360 хв). Якщо інший прогін за
  цей час виконав той самий слот (маркер, `Status=Succeeded`), спожив тижневу
  квоту примусовою реставрацією, вичерпав ліміт поспіль-невдалих спроб чи
  залишив пошкоджений `BRAVO_RESTORE_STATE.json`, цей прогін повторював
  деструктивну реставрацію за застарілим знімком (клієнтів вигнано, служби
  зупинено, модель перезаписано вдруге). Логіку рішення винесено в чисту
  `Get-BRAVOMaintenanceRestoreDecisionSnapshot` (час заморожено, читає лише
  файли); `Get-BRAVOMaintenanceRestoreSnapshotVeto` порівнює знімок до lock зі
  знімком після нього і може лише ЗАБОРОНИТИ реставрацію (причини:
  `SucceededByOtherRun`, `StateCorrupt`, `RetryBlocked`, `WeeklyQuotaConsumed`,
  `NoLongerDue`; перехід «не планувалась → тепер потрібна» її не вмикає,
  `-ForceRestore` вето не підлягає). Знімок після lock стоїть до запису
  `Pending`, вигнання клієнтів (#316) і зупинки служб; ту саму перевірку
  виконує бар'єр 2 безпосередньо перед `bravocmd.exe` (після довгої архівації
  моделі), а `Register-BRAVORestoreAttemptBegin` відхиляє write-ahead, якщо
  ліміт повторів уже досягнуто. Recovery без пропущеної денної роботи після
  такого скасування завершується без дій (код `0`, для `RetryBlocked`/
  `StateCorrupt` — `10`); скасування через ліміт чи пошкоджений стан — `WARNING`
  і критичне сповіщення. Тести: `Maintenance/RestoreDecisionRecheckedAfterLockVetoesCompletedSlot`,
  `Maintenance/RestoreVetoNeverEnablesAndNeverBlocksForce`,
  `Maintenance/RestoreWriteAheadRejectedWhenCapReachedAfterLock`, сценарії
  оркестрації `PostLockVetoSucceeded`, `RecoveryPostLockVetoNoWork`,
  `RecoveryPostLockVetoRetryBlocked`, `PreDestructiveVetoBlocked` і структурний
  `Maintenance/RestoreRecheckAndFailClosedAreWiredInOrder`.
- **Виправлено (Maintenance, реставрація): виняток після запуску `bravocmd.exe` — код `43` і служби не стартують (#477).**
  Виняток посеред деструктивної фази (після запуску `bravocmd.exe`, до результату
  перевірки/відкату) потрапляв у загальний `catch` як збій архівації (код `40`),
  а `$script:modelIntegrityEstablished` лишався `true` — служби BRAVO піднімалися
  над напіввідновленою моделлю. Тепер прапорець цілісності стає `false` у момент
  запуску деструктиву (до результату `Invoke-BRAVOModelRestoreRecovery`), а
  `catch` через чисту `Get-BRAVORestoreExceptionDisposition` розрізняє виняток до
  `bravocmd.exe` (без змін: код `40`, служби піднімаються) і після нього:
  `restoreFailed`, код `43`, прапорці архіву/цілісності повернуто до значень до
  сесії (у `Resolve-BRAVOExitCode` `40` і `41` стоять вище за `43`), спробу
  пораховано (клас `CLASS:EXCEPTION-AFTER-BRAVOCMD`, рівно один раз), служби не
  стартують, quiescence-маркер лишається suppressed, критичне сповіщення з
  вказівкою ручного відновлення MODEL із before-архіву. Retention архівів
  реставрації теж пропускається, коли цілісність не встановлено. Те саме
  правило для `rollback=FAILED`: ненульовий код `bravocmd.exe` більше не
  підміняє `43` на `40`, а `restoreIntegrityFailed`, виставлений перевіркою
  розмірів чи відкатом ще до провалу відкату, — на `41`. Невірифікована модель
  після деструктивної фази дає `43` незалежно від того, виняток чи невдалий
  відкат її спричинив; справжній `41` лишається лише тоді, коли деструктивну
  фазу не було розпочато. Супутні посилення (рев'ю): прапорець обліку спроби
  виставляється ДО виклику обліку (виняток із його хвоста не дає другого обліку
  й не скидає ліміт); повторна перевірка після lock лише вето (`pre=false`,
  `post=true` лишає `false`); пріоритет причин вето — пошкоджений стан → ліміт
  повторів → слот виконано іншим прогоном → квота → слот більше не потрібен.
  Тести: `Maintenance/RestoreExceptionAfterBravocmdIsUnverifiedFailureCountedOnce`,
  сценарії оркестрації `ThrowAfterBravocmd` (код `43`, жодного `START`, маркер
  не прибрано), `ThrowBeforeBravocmd` (код `40`), `RollbackFailed` (код `43`,
  `Maintenance/RestoreRollbackFailedResolvesTo43`).
- **Виправлено (безпека): LOGS, TEMP і State закриті від `BUILTIN\Users`; retention не видаляє все за `ArchivesKeepCount < 1`.**
  ACL кореня комплекту надає `Users` читання й виконання з успадкуванням, тож
  `<RuntimeRoot>\LOGS`, `<RuntimeRoot>\TEMP` і `%ProgramData%\BRAVO\State`
  були читабельні для кожного локального користувача, а `BRAVO_WINSCP.lock`
  (відкривається з `FileShare.None`) міг бути відкритий на читання й
  заблокувати всі SFTP-операції. `BRAVO_TASKS_INSTALL.ps1` тепер створює ці
  каталоги й виставляє захищений DACL без ACE для `Users` (SYSTEM і
  Administrators — FullControl, обліковий запис завдань, якщо не SYSTEM, —
  Modify); ACL самого кореня комплекту не змінено.
  `BRAVO_TASKS_DIAGNOSE.ps1` попереджає (`[WARN]`, без зміни коду виходу), якщо
  LOGS/TEMP/State читаються `Users`. Виправлено хибний коментар у
  `BRAVO.Logging` про «той самий захист, що й Credential Manager».
  `Remove-OldRestoreArchives` за `ArchivesKeepCount < 1` записує `ERROR` і
  пропускає retention (раніше `0` видаляв усі придатні сесії before/after).
  Тест `Maintenance/RetentionStaleProvenCorruptSessionKeptWhenNothingRemains`
  (сценарій `KeepCount = 0`) замінено на
  `Maintenance/RetentionKeepCountBelowOneRefusesToDeleteAnything`: нова поведінка
  - ERROR і жодного видалення.
  Потрібне приймання на реальному сервері (повторне встановлення завдань).
  Повторне security-review (B7): `Set-BRAVOProtectedDataDirectoryAcl` більше
  не слідує за попередньо підкладеним junction/symlink. До будь-якого
  `Set-Acl` перевіряються каталог даних і всі його предки до `RuntimeRoot`
  (LOGS/TEMP) або `%ProgramData%` (State): reparse point або власник не
  SYSTEM/Administrators/поточна elevated-особа інсталятора — `throw`
  (fail-closed, встановлення переривається до зміни ACL цього каталогу;
  runtime ACL і LOGS на той момент можуть бути вже застосовані). Предки
  `%ProgramData%\BRAVO` мають належати SYSTEM, Administrators або
  адміністратору, що встановлює (вбудований Administrator RID 500 володіє
  створеним каталогом під власним SID). Обліковий запис завдань не довірений
  як власник предків і на корені каталогу даних не має DELETE (корінь:
  ReadAndExecute|Write, Modify для вмісту — окремий inherit-only ACE).
  Перед кожним переліком вмісту ланцюг reparse point перевіряється повторно;
  у разі зміни каталог пропускається з `WARNING`, а помилка посеред обходу
  називає не оброблені елементи. Обхід двофазний: спершу згори вниз кожен каталог
  і файл лишається лише з SYSTEM/Administrators (обліковий запис завдань втрачає
  право підмінити вже оброблений компонент), перед кожним `Set-Acl` перевіряється
  кожен компонент шляху до `BoundaryRoot`, і лише потім додаються ACE облікового
  запису завдань - знизу вгору (нащадки раніше за предків, корінь останнім: поки елемент отримує ACE, його батько ще не дозволяє обліковому запису завдань перейменувати чи підмінити його). Дочірні reparse point
  пропускаються з `WARNING` (не обходяться). Якщо `RunAsUser` заданий, але
  його SID не визначено, встановлення переривається до зміни ACL.
  `BRAVO_TASKS_DIAGNOSE.ps1` також вважає широкими `INTERACTIVE` і
  `Domain Users`, а TEMP виводить із `RuntimeRoot` так само, як інсталятор.
  `Remove-OldRestoreArchives`: guard `KeepCount < 1` винесено перед першим
  `Select-Object -First/-Skip`, тож від'ємне значення дає `ERROR`, а не
  ParameterBinding exception. Статичні перевірки доповнено поведінковими
  (точний набір SID зі stub `Set-Acl`, junction-корінь/дитина, власник,
  DIAGNOSE на реальних ACL).

- **Виправлено: автоматична реставрація MODEL більше не повторюється щоночі
  без ліміту (Issue #438).** Коли `bravocmd r` давав критичні зміни моделі й
  виконувався успішний відкат (`rollback=SUCCESS`), плановий слот лишався
  невиконаним, і кожна наступна ніч знову зупиняла служби, запускала
  `bravocmd r` і відкочувала (реальний інцидент SRV-LABA 2026-10-11..16).
  Тепер `BRAVO_RESTORE_STATE.json` веде лічильник невдалих спроб
  (`RollbackRetryCount`), клас збою (`RollbackSignature`) і write-ahead
  прапорець (`RestoreAttemptInProgress`); після **2** поспіль невдалих спроб
  одного класу автоматична реставрація зупиняється. `-ForceRestore` лишається
  доступним завжди.
  *Що рахується спробою:* лічильник атомарно записується **перед** деструктивним
  `bravocmd r`; усе після цієї точки, що не завершилось чистим результатом
  (жорстке переривання, `bravocmd` з кодом `≠ 0` без відкату, відкат, збій
  відкату, не готовий after-архів), залишається порахованим. Припинення до
  цієї точки (немає lock, вікно закрилось, before-архів не створено, службу
  не зупинено, не вдалося записати сам лічильник) не рахується — модель не
  торкнута. Чистий результат скидає лічильник.
  *Клас збою* — відсортований набір імен критичних файлів і підмножина
  відсутніх, **без розмірів** (розміри робочої моделі змінюються щоночі);
  ранні виходи порівняння без списку файлів (порожній MODEL, немає/порожній
  before-CSV, виняток) мають клас за причиною, а не порожній відбиток, тож
  лічильник не скидається. Роздільники `|` / `||` (на відміну від `;`, що
  допустимий в іменах файлів).
  *Як зняти блок:* лише дією оператора — успішний `-ForceRestore` (скидає
  лічильник явно) або обнулення `RollbackRetryCount`. Новий слот, нова ніч чи
  інший набір файлів блок не знімають; лічильник переживає зміну планового
  слоту (рішення власника щодо скидання на новому слоті ще очікується).
  *Примусовий шлях* у разі невдачі пише лише лічильник: не змінює
  `Status`/`ScheduledOccurrence` (раніше міг знизити `Succeeded` до `Pending`
  і викликати другу реставрацію тієї ж ночі) і ніколи не знижує досягнутий
  ліміт; обидва записувачі стану переносять невідомі поля (read-merge-write).
  *Пошкоджений `BRAVO_RESTORE_STATE.json`* (існує, але не читається) більше не
  означає «стану немає»: автоматична реставрація блокується (fail-closed,
  `ERROR`), сама перевірка файл не змінює, а будь-який наступний запис стану
  спершу копіює його як `BRAVO_RESTORE_STATE.json.corrupt-<мітка>`; стан старої
  версії без нових полів = 0 спроб. Невдалий `-ForceRestore` за відсутнього
  стану створює файл лише з полями лічильника/класу (без `Status`/
  `ScheduledOccurrence`/`Reason`, щоб не замовити автоматичну реставрацію).
  *Видимість:* кожна заблокована ніч дає критичне сповіщення (не лише
  `WARNING`/код `10`); текст чесно каже, що блок знімає лише оператор, а
  служби не зупиняються заради реставрації (нічний цикл зупиняє їх для
  власних кроків). Recovery на заблокованій ночі завершується жовтим підсумком
  «УСПІШНО З ПОПЕРЕДЖЕННЯМИ» і кодом `10`, як обіцяє OPERATIONS.md (раніше —
  зелений підсумок і код `0`). Код завершення ночі ескалації — `43`; збій
  запису лічильника після відкату більше не підміняє `43` на `40`. Збій
  write-ahead більше не лишає ownership-маркер у suppressed до кінця прогону
  (модель не торкнута — автостарт повертається). Профіль `HoldServices` не
  утримує служби заради заблокованої реставрації (boot-прогін не
  зупиняє/запускає їх щоранку).
  *Retention:* поки лічильник > 0, сесії архівів реставрації лише з `before`
  не зараховуються до `ArchivesKeepCount` і не видаляються — остання повна пара
  `before`/`after` переживає. Нових кодів завершення немає.
  *Відкриті рішення власника (поведінка поки саме така, змінювати лише за
  рішенням):* (1) чи скидати лічильник при переході на новий плановий слот;
  (2) чергування двох класів збою A/B ніколи не досягає ліміту — кожен новий
  клас скидає лічильник на 1; чи рахувати поспіль невдалі спроби незалежно від
  класу, ще не вирішено.

- **CI: скасування застарілих PR-прогонів, ліміти часу, лог self-test завжди, fail-fast на EOL-дрейф маніфесту.**
  У `.github/workflows/ci.yml` додано `concurrency`: новий пуш у гілку PR
  скасовує попередній незавершений прогін (~19 хв кожен); прогони `push` у
  `developer`/`master` і `workflow_dispatch` ніколи не скасовуються — для
  не-PR подій ключ групи містить `run_id`, тож кожен такий прогін у власній
  групі (спільна група за ref скасовувала б очікуваний push-прогін під час
  серії мержів). Кожна
  задача отримала `timeout-minutes` (self-test 45, решта 20 замість 360 за
  замовчуванням) і workflow має `permissions: contents: read` (задача
  `secret-scan` зберігає власні розширені права). Артефакт `self-test-log`
  тепер завантажується завжди (`if: always()`), а не лише при падінні, тож
  тривалість self-test можна відстежувати і для зелених прогонів. Назви задач
  і required checks не змінено.
  `ci\Update-BRAVORuntimeManifest.ps1` перед хешуванням (і в `-Apply`) звіряє
  кінці рядків через `git ls-files --eol`: якщо файл комплекту має LF або
  змішані кінці при `eol=crlf` у `.gitattributes` (типово новий файл, створений
  інструментом з LF), скрипт одразу завершується з кодом 1, називає файл і
  друкує команду виправлення, замість того щоб випустити маніфест, який CI
  відхилить. Для середовищ без git є перемикач `-SkipEolCheck`. Крок CI
  "Integrity manifests are current" при падінні друкує `--eol`-діагностику.

- **Виправлено: ранні виходи `BRAVO_ARCHIV.ps1` повертають канонічні коди
  `BRAVO.ExitCodes` замість голого `1`.** `BRAVO.Archive.Runtime.ps1`
  завершувався літеральним `exit 1` (поза контрактом) при збої завантаження
  конфігурації, відхиленому UAC-запиті, збої локальних параметрів установи з
  Credential Manager та відсутньому `BRAVO_HEALTH.ps1` у режимі
  `-HealthCheckOnly`. Тепер: конфігурація і параметри установи — `30`
  (`InvalidConfiguration`, як у Maintenance/DataRestore), відхилений UAC — `36`
  (`PrivilegeRequired`, як у `BRAVO_HEALTH.ps1`), відсутній health-скрипт —
  `90` (як у `BRAVO_ARCHIV.ps1`/`BRAVO_HEALTH.ps1` для компонента комплекту,
  якого бракує після guard; у режимі Enforce цей шлях недосяжний — guard
  дає `33`, тож `90` можливий лише при `BRAVO_RUNTIME_INTEGRITY_MODE=Warn`).
  Для оператора: у Task Scheduler `Last Run Result` завдання Archive у цих
  випадках замість `1` покаже `30`/`36` (а `90` — лише в режимі Warn);
  правила моніторингу, що очікують саме `1`, треба оновити. Тексти журналу й
  порядок виконання не змінено. Maintenance, що запускає Archive дочірнім
  процесом, і так трактує будь-який код, окрім `0`/`10`, як помилку. Додано
  статичну перевірку: кожен `exit <число>` у Archive.Runtime мусить бути з
  множини `BRAVO.ExitCodes`.

- **Виправлено: вивід WinSCP маскується цілим (#461).**
  `Get-SanitizedWinSCPDiagnostic` (stdout/stderr WinSCP.com для SFTP-передачі,
  синхронізації, health-check і DataRestore) мав власні заміни, які маскували
  значення `-password=` у лапках чи з екрануванням лише до пробілу, не
  маскували `password=`/`token=` і URL-креди поза `sftp://`. Вставлене ними
  `***` ще й ламало повторне маскування у `Write-BRAVOLog`, тож хвіст пароля
  лишався і в журналі. Тепер вивід маскується лише канонічним
  `Protect-BRAVOLogSecret` — тими самими правилами й межами вартості, що й
  діагностика 7-Zip (нова спільна `Protect-BRAVOLogSecretBounded` у
  `BRAVO.Logging`). Вивід маскується цілим, **до** межі в 80 рядків, і
  значення в лапках, перенесене на наступний рядок, маскується до закривної
  лапки (незакрита лапка маскує решту виводу); межа загальної довжини для
  WinSCP — 5 млн символів. Вивід понад межі вартості чи без доступного
  маскування замінюється позначкою без вмісту. Як і всюди в канонічному
  маскуванні, логін у URL лишається видимим (`sftp://user:***@host`),
  прихований лише пароль; пароль із порожнім логіном (`sftp://:***@host`)
  тепер маскується і в журналі. Схема в шаблоні URL-кредів береться цілим
  ланцюжком атомарно, тож тисячі довгих імен файлів у виводі синхронізації
  більше не роблять маскування квадратичним. Нова межа кількості збігів
  (10 тис.) замінює позначкою вивід із мільйонами коротких збігів, а кожен
  рядок виводу WinSCP обрізається до 2000 символів уже після маскування.

- **Виправлено: збій 7-Zip більше не лишає оператора без причини.**
  Діагностичний вивід 7-Zip (stdout/stderr) на шляху збою записувався рівнем
  `DEBUG`, а канонічний дефолт `consoleSettings.FileLevel` — `INFO`, тому рядок
  відкидався ще до запису у файл, і в журналі лишався лише
  `Перевiрка цiлiсностi 7-Zip не пройдена (код: …)` без тексту від самого
  інструмента. Це регресія відносно `878dd86` (рядки на `ERROR` незалежно від
  `LogLevel`), яку відкотив release-snapshot `ce4855d`; запис 4.9.0 нижче
  описує саме ту задуману поведінку.
  Тепер діагностика пише **рівнем того збою, який вона пояснює**, і ніколи не
  пише на `DEBUG`: для archive-specific збою — рівень, вибраний викликачем
  (`-ArchiveFailureLevel`, типово `ERROR`; для retention старих архівів
  #300/#422 — `WARNING`), збої виконання інструмента (7-Zip не знайдено,
  таймаут, відмова доступу, невідомий код) — завжди `ERROR`. Діагностика
  пишеться для перевірки цілісності і для створення архіву — і при таймауті,
  і при ненульовому коді виходу.
  Коли 7-Zip не повернув жодного рядка, це видно явно (`7-Zip не повернув
  діагностичного тексту (stdout/stderr порожні); причина: …`), тож «інструмент
  промовчав» відрізняється від «діагностику відфільтровано».
  Межі запису: не більше 20 непорожніх рядків і 4000 символів на все
  повідомлення разом із префіксом операції. Пріоритет має `stderr`, бо саме
  там 7-Zip друкує вердикт (`ERROR: CRC Failed : <ім'я запису>`,
  `Cannot open the file as archive`, `Wrong password?`): спершу береться його
  хвіст, `stdout` (пер-записний прогрес і кінцеві агрегати) отримує залишок
  бюджету й обрізається з початку. Обрізання позначається `(обрізано)` —
  і символьною межею, і межею рядків.
  Причина порожнього виводу й опис у рядку «не пройдена» обмежуються так само;
  у них зберігається початок тексту.
  Перед першим записом вивід 7-Zip і причини маскуються цілими, ще до
  будь-якого обрізання (`Protect-BRAVOLogSecret`): пароль архіву — як
  відомий секрет, а також стандартні шаблони (`password=…`, облікові дані
  в URL). Якщо маскування недоступне, вивід інструмента не пишеться зовсім.
  Шаблони `Protect-BRAVOLogSecret` (`-password=`, `-p`, `password|passwd|
  secret|token`) тепер маскують цілим і значення в одинарних лапках, і
  значення з екранованою лапкою всередині — подвоєною (`'AAA'' BBB'`,
  `"AAA"" BBB"`), зі зворотним слешем (`"AAA\" BBB"`, `'AAA\' BBB'`) чи
  з бектіком PowerShell (``"AAA`" BBB"``).
  Значення з незакритою лапкою маскується до кінця свого рядка, але не
  далі: маскована копія журналу для SFTP обробляється цілим текстом, і
  сусідні записи лишаються цілими. Збіги відомих значень і шаблонів тепер
  шукаються в оригінальному тексті й зливаються, тож один спосіб не
  руйнує контекст для іншого (короткий пароль `'` більше не розкриває
  лапковане значення `token='…'`). Те саме правило екранування діє і для
  значень без лапок: пробіл після `\` чи бектіка є частиною значення, а
  не його кінцем, тож хвіст пароля з екранованим пробілом не лишається
  в журналі.
  Керівні символи в іменах записів і текстах винятків (C0, C1, зокрема
  CSI U+009B, і невидимі символи форматування, зокрема керування
  напрямком тексту U+202A–U+202E, U+2066–U+2069) замінюються на `?`.
  Потік, причина, опис чи шлях понад 200 000 символів, із суцільним
  ланцюжком символів `[a-z0-9+.-]` довшим за 256 символів або з фрагментом
  без пробільних символів, що містить `://` і довший за 512 символів, не
  маскуються й не пишуться — на їхньому місці позначка з довжиною (вердикт
  `stderr` при цьому лишається). Так обробка збою лишається короткою навіть
  на сформованому виводі. Звичайний вивід 7-Zip цих меж не досягає.
  Канонічна реалізація — `Write-BRAVOSevenZipFailureDiagnostics`
  (`BRAVO.ArchiveHelpers`); `Write-SevenZipFailureDiagnostics` у
  `BRAVO.Archive.Runtime.ps1` — тонкий адаптер. Поведінку закріплено
  перевірками `SevenZipDiagnostics/*` і `BackupDiagnostics/*` проти справжніх
  `Tools\7za.exe` і `BRAVO.Logging` на `FileLevel=INFO`, зокрема AST-гейтом
  «ніколи не `DEBUG`».
  **Це виправлення робить причину збою спостережуваною — воно не змінює й не
  лікує самі збої `7za`.** Перевірка цілісності, класифікатори, fail-closed і
  legacy BOM-fallback не змінені; неперевірені архіви як і раніше не
  публікуються.

- **Нова функція: закриття клієнтів BIS перед реставрацією (#316).**
  Перед кроком «Зупинка служб» (коли на прогоні запланована реставрація —
  плановий слот, пропущений слот, boot-recovery, `-ForceRestore` будь-коли
  протягом дня) Maintenance перелічує сесії з відкритою BIS, попереджає
  активні сесії повідомленням з часом автозакриття (повтор щохвилини,
  останнє — «залишилась 1 хвилина»), закриває Disconnected/службові/
  невідомі сесії негайно без попередження, а через 5 хв (`WaitMinutes`,
  настроюваний) примусово закриває тих, хто не встиг — із журнальним
  записом сесії/користувача/PID і WARNING (exit 10). Якщо BIS не вдалося
  закрити навіть примусово — CRITICAL, реставрацію не починають (exit 60).
  Нові ключі конфігурації: `maintenanceSettings.Restore.ClientClose.
  {WaitMinutes=5, ReminderMinutes=1, PollSeconds=10, ProcessNames=@('Bis')}`.
  Ночі без реставрації й профіль `-RecoverServices` (#314) не зачіпає.
  Деталі, повідомлення операторам і коди завершення — `OPERATIONS.md`,
  розділ «Закриття клієнтів BIS перед реставрацією (#316)».

- **Perf: self-test не розбирає повторно ті самі файли й тексти (хвиля 1).**
  Self-test багаторазово розбирав одні й ті самі джерела: `New-BRAVOSelfTestRuntimeModule` для кожного виклику
  заново парсила великі runtime-тексти (Health/Maintenance/Archive) й обходила дерево окремо на кожне ім'я функції,
  а перевірки в `BRAVO_SELF_TEST.ps1` і suite-файлах `ConfigLoader`, `ConsoleUX`, `DataRestore`, `Governance`
  викликали `Parser::ParseFile`/`ParseInput` для файлів, які вже розібрав `Root/Parser`. Тепер індекс визначень
  функцій запам'ятовується за повним текстом (порівняння `Ordinal`, текст із помилками розбору не кешується),
  `ParseFile` файлів репозиторію йде через наявний кеш AST прогону (новий помічник `Get-BRAVOSelfTestParsedFileAst`),
  а `ParseInput` — через memo за точним текстом (`Get-BRAVOSelfTestParsedText`). Кеші живуть лише в пам'яті процесу;
  фікстури з тимчасовими файлами й змінені тексти розбираються наново. Жодну перевірку не змінено й не пропущено,
  набір ID тестів той самий. Повний прогін у Windows PowerShell 5.1 скоротився в середньому з 1261,6 до 1170,8 с
  (-7,2%), процесорний час — на ~25%. Production-код і `ci.yml` не змінено.

- **Зміна поведінки: ціль Credential Manager лише з пробілів у setup (#417, PR #431; примітка з #435).**
  Починаючи з PR #431, якщо в `credentialSettings.Targets.<Key>` задано значення, що складається лише з
  пробілів, `BRAVO_CREDENTIALS_SETUP.ps1` записує секрет у ціль за замовчуванням (наприклад, `BRAVO_SFTP_LOGIN`),
  а не в запис з іменем із пробілів — так само, як runtime читає цю ціль через `Get-BRAVOCredentialTargetName`.
  Якщо раніше setup уже створив запис з іменем із пробілів, runtime його не читає; задайте секрет повторно або
  виправте значення в конфігурації. Супутньо (#435): маскування журналів перед вивантаженням ловить і строгу,
  і HTML-безпечну (Windows PowerShell 5.1) JSON-форму секрету з U+0085, U+2028 чи U+2029 (`\u0085`, `\u2028`,
  `\u2029`), а guard
  `Credentials/NoDirectTargetsReadOutsideResolver` — обхід через псевдонім таблиці та `.PSObject.Properties['X']`.

- **Виправлено: хибний відкат моделі після реставрації через ущільнення малих файлів (exit 43).**
  Самоперевірка реставрації (`Compare-FileSizes`) оголошувала критичною зміну невеликого табличного файлу, який
  `bravocmd` repair штатно ущільнив (4,5 КБ → 2,0 КБ, -55,6%), — і `Invoke-BRAVOModelRestoreRecovery` відкочував
  модель із before-архіву, прогін завершувався кодом 43. Тепер для файлів, менших за поріг до реставрації
  (новий ключ `maintenanceSettings.Restore.IntegritySmallFileThresholdBytes`, типово 1048576 байт = 1 МБ),
  відсоткове правило й правило «≤ 2048 байт після» не застосовуються: критичними для них лишаються лише зникнення
  (логіка відсутніх файлів без змін) та обнулення до 0 байт. Помітне зменшення такого файлу видно в журналі рядком
  `[INFO]` «Зменшення розміру малих файлів MODEL …» — без сповіщення й без відкату. Файли від порогу й більші
  перевіряються незмінним правилом (зменшення на 50% і більше або до ≤ 2048 байт — критично). Некоректне значення
  ключа (не ціле, від'ємне, понад 104857600) не вимикає перевірку: діє типовий 1 МБ і `[WARNING]` у журналі;
  `0` — правило 50% для всіх файлів. Ключ додано в канонічні дефолти, реєстр авторизації (`ALLOW_SITE`, 278
  канонічних листів), каталог Configurator-а і `BRAVO.local.config.example`. Тести:
  `Maintenance/CompareFileSizesSmallFileShrinkNotCritical`, `Maintenance/CompareFileSizesSmallFileZeroedCritical`,
  `Maintenance/CompareFileSizesSmallFileMissingCritical`, `Maintenance/CompareFileSizesLargeFileHalfShrinkCritical`,
  `Maintenance/CompareFileSizesLargeFileMildShrinkNotCritical`, `Maintenance/CompareFileSizesZeroThresholdKeepsFullRule`,
  `Maintenance/CompareFileSizesNegativeThresholdFallsBackToDefault`, `Maintenance/RestoreSmallFileThresholdConfig[*]`,
  `Maintenance/RestoreSmallFileThresholdWiredToCompare`.

- **Hardening: маскування закодованих форм відомих секретів у журналах перед вивантаженням (#417).**
  `Protect-BRAVOLogSecret -KnownSecret` (маскована копія власного журналу Maintenance/Archive і знімка
  `range_id_log.json` перед SFTP) тепер маскує не лише сирий секрет, а й його URL-кодовану форму
  (`[Uri]::EscapeDataString`, як у `New-BRAVOSftpUrl`) і JSON-екрановану форму (тіло рядка без лапок; обидва
  варіанти екранування — Windows PowerShell 5.1 і PowerShell 7), коли вони відрізняються від сирого значення.
  Секрет без спецсимволів маскується рівно як раніше; Base64-форма свідомо не маскується. Збій маскування,
  як і раніше, блокує вивантаження (fail-closed). Конвеєри Trace/exchangAPI/backup і generation manifest не
  змінювались. Тести: `Logging/KnownSecretUrlEncodedFormMasked`, `Logging/KnownSecretJsonEscapedFormMasked`,
  `Logging/KnownSecretPlainFormStillMasked`, `TraceArchive/DailyArchiveAddParametersAlwaysCarryPassword`.

- **Виправлено: автоматичне відновлення служб після рев'ю PR #432 (#314).**
  Штатну зупинку (`Stop-Service` пише лише подію 7036) задача `BRAVO_SERVICE_RECOVERY` тепер підхоплює окремим
  Event-тригером за ~1–2 хв: 7036 фільтрується за відображуваними іменами керованих служб (`param1`); служба, якої
  немає, чи ім'я з обома видами лапок — `[WARNING]` в журналі інсталятора, і тоді зупинку підхопить тик Daily
  (до 15 хв). `BRAVO_TASKS_DIAGNOSE.ps1` додатково ловить фільтр 7036, що не відповідає поточним іменам служб,
  підписку не на журнал System, зайві й дубльовані тригери та `StopAtDurationEnd` — `[FAIL] ServiceRecovery`,
  лікування `BRAVO_TASKS_INSTALL.ps1`. **Зміни поведінки профілю `-RecoverServices`:** operation-lock
  зайнятий будь-ким, зокрема BRAVO_ARCHIV (Archive / BackupCatchUp / BAZASync), — код 20 без змін служб і рядок INFO
  з власником у `RECOVER_PAUSE.log`: відновлення без lock-а немає, бо BRAVO_ARCHIV може звільнити lock посеред
  циклу, і тоді накладуться нічний Maintenance чи DataRestore. Під lock-ом живого BRAVO_ARCHIV для впалої служби
  приходить WARNING «СЛУЖБА BRAVO НЕ ПРАЦЮЄ: ВІДНОВЛЕННЯ ВІДКЛАДЕНО» не частіше разу на 60 хв на службу (мітки —
  `BRAVO_SERVICE_RECOVERY_BACKUP_DEFERRAL.json`); службу підніме перший тик після бекапу.
  Перші 9 хв після старту ОС профіль служб не змінює (код 0, INFO): ними
  розпоряджається boot-тригер. Осиротілий маркер `BRAVO_MAINTENANCE_RECOVER` профіль переймає сам. Критичні помилки
  прогону без «не вдалося підняти» (збій зупинки залежної служби, ротації журналів, непередбачений виняток) —
  окреме CRITICAL «ВІДНОВЛЕННЯ СЛУЖБ BRAVO: КРИТИЧНІ ПОМИЛКИ»; непередбачений виняток — код 60 замість 1; таймаут
  зупинки служби, що лишилась Running, більше не дає хибного «зупинено, але не запущено». Зупинена служба з
  невідомим типом запуску (немає ні StartType, ні WMI, ні значення реєстру) — стан `Unknown`, не запускається.
  `-RunMissedRestoreOnly` впалих служб не запускає. Health: дія алерту — «запущено задачу відновлення … результат
  дивіться в журналі …»; помилка COM при читанні задачі — «не вдалося запустити», а не «задача відсутня»; фігурні
  дужки в тексті помилки більше не ламають побудову алерту. Нові коди завершення не з'явились. Після оновлення
  комплекту виконайте `BRAVO_TASKS_INSTALL.ps1`.
  Вікно після старту ОС на `HoldServices` — `Restore.StartupDelayMinutes` + 10 хв, час старту ОС не прочитано —
  тик пропускається; поки пропущена реставрація чекає (або її стан невідомий), профіль служб не запускає без
  обмеження часу (код 0, INFO «очікується пропущена реставрація»); інші профілі — 9 хв, як раніше. Залежна
  служба, яку запустили поза профілем під час збору журналів, — успіх, без CRITICAL. Health для призупиненої
  (`Paused`) служби задачу відновлення не запускає — лише issue.

- **Нове: задача Планувальника `BRAVO_SERVICE_RECOVERY` і запуск відновлення з Health (#314, хвиля 5).**
  `BRAVO_TASKS_INSTALL.ps1` ставить (завжди, коли увімкнено Maintenance) задачу `BRAVO_SERVICE_RECOVERY` під SYSTEM:
  `BRAVO_MAINTENANCE.ps1 -RecoverServices -NoPause` за трьома тригерами — подія System log від Service Control Manager
  (7000, 7009, 7011, 7022, 7023, 7024, 7031, 7034) із затримкою 1 хв, старт ОС із затримкою 10 хв і щоденний тригер
  з повтором кожні 15 хв протягом доби; `MultipleInstances=IgnoreNew`, `ExecutionTimeLimit=1 год`,
  `StartWhenAvailable=false`. `BRAVO_TASKS_DIAGNOSE.ps1` перевіряє дію і всі три тригери (відсутній або змінений
  тригер — FAIL), `BRAVO_TASKS_UNINSTALL.ps1` її видаляє. Інсталятор пише в журнал тип запуску й стан усіх трьох
  керованих служб, включно з BRAVO Web. Похідний вузол `schedulerSettings.ServiceRecovery` (як BackupCatchUp, без
  нових ключів конфігурації). **Зміна поведінки Health:** впалу службу `BRAVO_HEALTH` більше не лишає лише на alert —
  він стартує задачу `BRAVO_SERVICE_RECOVERY` (один раз за перевірку), а не саму службу; issue лишається з дією
  «служба X не працює; запущено автоматичне відновлення, перевірте журнал …». Відсутня або вимкнена задача — окремий
  issue «задача відновлення служб відсутня — виконайте BRAVO_TASKS_INSTALL». Watchdog ownership-маркера і поведінка
  для `Disabled` не змінились. Нові хелпери: `Start-BRAVOScheduledTask` (BRAVO.Compatibility; ScheduledTasks або COM
  на Windows 7), `Initialize-/Test-BRAVOServiceRecoveryTaskDefinition`, `Get-BRAVOManagedServiceStartModeSummary`
  (BRAVO.System). Після оновлення комплекту виконайте `BRAVO_TASKS_INSTALL.ps1`. Опис для підтримки — OPERATIONS.md,
  розділ «Служби BRAVO: автоматичне відновлення».

- **Нове: профіль `BRAVO_MAINTENANCE.ps1 -RecoverServices` — відновлення впалих служб BRAVO (#314, хвиля 4).**
  Профіль лише піднімає впалі служби: без реставрації, перевірки розмірів, очистки, міграції журналів, trace-архіву/SFTP,
  BRAVO_ARCHIV і автовимкнення. Якщо впалих служб немає — миттєвий вихід з кодом 0 без lock-а, файлу журналу й сповіщень.
  Якщо для всіх впалих служб пауза (0 / 5 / 15 / 60 хв) ще не минула — код 0 і один рядок INFO у добовому
  `BRAVO_MAINTENANCE_<дата>_RECOVER_PAUSE.log`. Далі операційний lock без очікування (зайнятий — код 20 без змін і
  сповіщень), повторна класифікація під lock-ом, ownership-маркер власником `BRAVO_MAINTENANCE_RECOVER` до першої
  зупинки/запуску (збій запису — CRITICAL, код 60, служби не чіпаються). Ланцюжок: впала BRAVO — зупинка працюючих
  BRAVO Web і exchangAPI, запуск BRAVO → exchangAPI → BRAVO Web; впала exchangAPI чи BRAVO Web — лише вона; кілька —
  об'єднання в канонічному порядку. Службу у стані `Paused` профіль не запускає (INFO). Докази в
  `BRAVO_MAINTENANCE_<ts>_RECOVER_PID<pid>.log`: StartMode, Status, ExitCode, ServiceSpecificExitCode і до 50 подій
  Service Control Manager (7000, 7009, 7011, 7022, 7023, 7024, 7031, 7034) від старту ОС; збій читання подій — лише
  WARNING. Журнали служб обробляються тими самими функціями циклу служб. Сповіщення: «відновлено» — WARNING, «не вдалося
  підняти» — CRITICAL, «циклічно падає» — CRITICAL. Без встановленої цілісності моделі, під маркером з
  `restartSuppressed` чи під чинним маркером іншого власника служби не запускаються. `-RecoverServices` разом з
  `-ForceRestore` або `-RunMissedRestoreOnly` — код 30. Коди завершення 0 / 10 / 20 / 30 / 60, нових немає.
  `Enter-BRAVOMaintenanceOperationLock` отримав `-NoWait`; Health і `Repair-BRAVOOrphanedServiceStartTypes` визнають
  власника `BRAVO_MAINTENANCE_RECOVER`. Задача Планувальника для профілю — `BRAVO_SERVICE_RECOVERY` (хвиля 5). Код:
  `modules\BRAVO.Maintenance\BRAVO.Maintenance.RecoverServices.ps1`.

- **Зміна поведінки: нічний Maintenance запускає зупинені служби BRAVO (#314, хвиля 3).**
  Керована служба (BRAVO, exchangAPI, BRAVO Web), яка стоїть до початку обслуговування і не має типу запуску `Disabled`,
  тепер вважається впалою і проходить повний цикл: потрапляє в ownership-маркер із наміром перезапуску, її журнали
  обробляються, після обслуговування її запускають у канонічному порядку BRAVO → exchangAPI → BRAVO Web. Тип `Automatic`
  чи `Manual` на рішення не впливає; навмисно вимкнена служба — лише `Disabled`. Раніше такі служби лишались зупиненими,
  а Maintenance надсилав WARNING «СЛУЖБИ НЕ ЗАПУЩЕНІ ПЕРЕД MAINTENANCE» з обіцянкою зберегти початковий стан.
  Це сповіщення прибрано. Натомість у журналі й підсумку кроку «Відновлення стану служб» з'являється INFO «служба X була
  зупинена до обслуговування (ExitCode N), запущена». Збій запуску, як і раніше, — CRITICAL і код 60.
  `-ForceRestore` теж завершується запущеними службами. Якщо служба BRAVO має тип `Disabled` (#321), реставрація
  виконується, але ні BRAVO, ні залежні від неї exchangAPI та BRAVO Web не запускаються: у журнал іде лише INFO, без
  WARNING і без сповіщення. Як і раніше, без встановленої цілісності моделі та під маркером з `restartSuppressed` служби
  не запускаються. Службу під маркером, зокрема `Disabled`, виставлений самим BRAVO на час реставрації, Maintenance
  впалою не вважає. Гілку `-RunMissedRestoreOnly` не змінено. Рядок «BRAVO Trace після запуску служби» тепер пишеться
  лише тоді, коли службу BRAVO справді запускали.
  **Що зробити перед оновленням:** службу, яку техпідтримка зупинила без наміру її запускати, переведіть у `Disabled`,
  інакше наступний нічний Maintenance її підніме. Це стосується й встановлених, але не потрібних exchangAPI або BRAVO Web.
  Новий облік спроб відновлення: `%ProgramData%\BRAVO\State\BRAVO_SERVICE_RECOVERY_STATE.json` (UTF-8 без BOM,
  атомарний запис). Кожен запуск впалої служби рахується як спроба; мітки старші за 24 год. видаляються. Пошкоджений
  файл або файл з іншого хоста дає WARNING і перейменовується в `.corrupt-<ts>`, облік починається заново, запуск служби
  це не блокує. Третя спроба за 24 год. дає CRITICAL «служба X циклічно падає», не частіше разу на добу; режими
  сповіщень `none` / `errors_only` / `all` поважаються. Паузи між спробами (0 / 5 / 15 / далі 60 хв) і скидання обліку
  після 30 хв стабільної роботи нічний прогін не застосовує. Їх використає профіль `-RecoverServices` (хвиля 4). Код:
  `modules\BRAVO.Maintenance\BRAVO.Maintenance.ServiceRecovery.ps1` і `BRAVO.Maintenance.ServiceCycle.ps1`. Нових
  ключів конфігурації й кодів завершення немає. Тести — suite `ServiceRecovery`; характеризаційні сценарії хвилі 2 зі
  службами, зупиненими до прогону, свідомо оновлено під нову поведінку.

- **Refactor: цикл служб Maintenance винесено в окремий файл без зміни поведінки (#314, хвиля 2).**
  Цикл «зупинка служб → обробка журналів (Trace BRAVO, exchangAPI, Apache і BRAVO Web) → запуск BRAVO → exchangAPI →
  BRAVO Web» перенесено з `BRAVO.Maintenance.Runtime.ps1` у `modules\BRAVO.Maintenance\BRAVO.Maintenance.ServiceCycle.ps1`
  (dot-source усередині `Invoke-BRAVOMaintenance`, той самий динамічний scope): `New-BRAVOMaintenanceServiceSet`,
  `Invoke-BRAVOMaintenanceServiceStopSequence`, `Invoke-BRAVOMaintenanceServiceLogProcessing`,
  `Invoke-BRAVOMaintenanceServiceStartSequence`. Тіла перенесено дослівно; порядок служб, журнали, маркер, гейт
  цілісності моделі, `-RunMissedRestoreOnly` і `-ForceRestore` не змінено, коди завершення ті самі. Завершення
  стороннього `Bis` (`Stop-BRAVOMaintenanceStrayProcess`) лишається окремим викликом-хуком перед зупинкою служби — точка
  розширення для #316. Перед винесенням додано характеризаційний suite `ServiceRecovery`
  (`selftest\BRAVO_SELF_TEST.ServiceRecovery.ps1`: 9 сценаріїв `ServiceRecovery/Cycle*` і
  `ServiceRecovery/CharacterizationProbeAvailable`), зелений до і після винесення.
  Дубль WMI-запиту `Win32_Service` у `BRAVO.System` (R379-3) замінено одним приватним `Get-BRAVOServiceWin32Info`
  поверх `Get-BRAVOWmiInstance`, який використовують `Get-BRAVOServiceStartMode` і `Get-BRAVOManagedServiceCondition`.

- **Perf: проби loader-а в self-test ConfigLoader виконуються в одному дочірньому процесі.**
  84 проби `Import-BravoConfiguration` (local-config, BusyWait/SuccessDedup/storage-switch, intent-матриця, parity,
  security-downgrade, PrimaryStrictness, атомарність, PostUpdate/Malformed) раніше запускали окремий `powershell.exe`
  кожна. Тепер `Invoke-BRAVOConfigLoaderProbe` передає текст проби одному дочірньому раннеру, який виконує кожну
  пробу у свіжому runspace (`[runspacefactory]::CreateRunspace()`), пише результат в окремий файл і після кожної
  проби відновлює змінні середовища й поточний каталог. Проба без результату дає маркер
  `BRAVO-CONFIGLOADER-PROBE-NO-RESULT`, і її перевірка FAIL (fail-closed). Імена перевірок не змінились; у трьох
  місцях, де умова могла б пройти й без виводу (`NoHintOnSupportedEnvironment`, `IntentMatrix*`,
  `DiagnosticsNeverRejectConfiguration`), її доповнено вимогою наявності результату. Окремими процесами лишились
  `BRAVO_DRY_RUN.ps1`, `Invoke-BRAVOSelfTestEffectiveSnapshotCapture` і `deploy\Get-BRAVOConfigSiteDelta.ps1`
  (важить код виходу). Нова перевірка `ConfigLoader/ProbesShareOneChildProcess` звіряє кількість проб і результатів,
  один PID раннера (не батьківський) і відсутність витоку канарок (глобальної змінної й змінної середовища) між
  пробами. Production-код не змінено.
- **Hardening: придатність сесій архівів реставрації перевіряється й тоді, коли сесій не більше за `ArchivesKeepCount` (#424).**
  Повторну перевірку сесій (SHA512 + `7z t`) і всю діагностику придатності виконує лише retention
  (`Remove-OldRestoreArchives`), а Main запускав його тільки тоді, коли сесій більше за `Restore.ArchivesKeepCount`.
  Коли сесій ≤ `ArchivesKeepCount` (наприклад, `ArchivesKeepCount = 1` і єдина сесія, що стала непридатною вже після
  створення: зміна пароля, пошкодження, видалений `.sha512`), жодна діагностика не писалась. Тепер у цьому стані Main
  викликає `Remove-OldRestoreArchives -ReportOnly`: та сама валідація і ті самі рядки (WARNING «Архів реставрації не
  зараховано як точку відновлення», WARNING #422 «Непридатну сесію … НЕ видалено», ERROR «Не лишилось жодної придатної
  точки відновлення» з прапорцями `criticalErrorOccurred`/`restoreIntegrityFailed`), але функція повертається до будь-якого
  видалення: не видаляється нічого, навіть доведено пошкоджена стара сесія (для неї окремий WARNING «НЕ видалено:
  retention працює лише в режимі перевірки»). Зміна поведінки (рішення власника 2026-10-07, «Повна перевірка»): за
  сесій ≤ `ArchivesKeepCount` Maintenance щоночі виконує `7z t` для цих сесій; непридатна сесія дає exit 10
  (WARNING), поки лишається хоча б одна підтверджена точка відновлення, зокрема коли найновішу сесію забраковано на
  SHA512, а старша пройшла SHA512 і `7z t`. Exit 41 — коли не лишилось жодної підтвердженої точки відновлення, а
  також, як і до #424 (#300), за збою `7z t` найновішої сесії чи сесії, новішої за всі підтверджені, і за збою
  виконання самої перевірки `7z t`. Гейт звичайного retention (сесій більше за
  `ArchivesKeepCount`, поточна restore-сесія не аварійна) і саме видалення не змінено; за аварійної restore-сесії
  перевірка, як і retention, пропускається з тим самим WARNING. Крок «Очистка старих даних/логів» тепер показує WARN
  або FAIL (і рахується в `stepsError`), коли за цей крок з'явилися WARNING чи помилка з прапорцями exit 41, навіть якщо
  застарілих даних для очищення немає. Раніше перевірка лише-перевірки не вважалась роботою кроку, і крок лишався
  SKIPPED за exit 41. Без нових попереджень і помилок крок, як і раніше, SKIPPED «даних для очищення немає».
  Перелік архівів реставрації (спільний `Get-BRAVORestoreArchiveMainFiles` для Main і `Remove-OldRestoreArchives`)
  відрізняє збій від порожнього каталогу. Раніше `Get-ChildItem -ErrorAction SilentlyContinue` за відмови доступу давав
  0 архівів (нічна перевірка мовчки пропускалась) або лише частину, і частковий перелік ішов у retention. Тепер за збою
  переліку пишеться ERROR «Не вдалося отримати перелік архівів реставрації», виставляються
  `criticalErrorOccurred`/`restoreIntegrityFailed` (exit 41), а в цьому циклі не виконується ні перевірка, ні retention:
  не видаляється нічого. Так само обробляється збій самої перевірки наявності каталогу (`Test-Path` за ACL чи збою
  провайдера): це не вважається відсутнім каталогом. Справді відсутній каталог, як і раніше, дає порожній перелік без
  помилки. ERROR «Не лишилось жодної придатної точки відновлення» з прапорцями exit 41 тепер пишеться завжди, коли не
  лишилось жодної підтвердженої сесії, незалежно від етапу, на якому сесії забраковано. Раніше умова вимагала збою
  `7z t`, тож єдина сесія з відсутнім, некоректним, невідповідним чи нечитабельним `.sha512` давала лише exit 10. Це
  діє і на звичайному шляху retention (сесій більше за `ArchivesKeepCount`, усі забраковано на SHA512). Видалення не
  розширено: без підтвердженої точки відновлення не видаляється жодна сесія (#422). Крок «Очистка старих даних/логів»
  має FAIL за збою цілісності архівів реставрації в цьому кроці і тоді, коли `criticalErrorOccurred` уже виставила
  попередня фаза: облік ведеться власним `-Outcome` (`$restoreArchiveIntegrityOutcome`), а не лише глобальним прапорцем.
  Каталог архівів реставрації (`ARC_DIR`) тепер переліковується і очищується як буквальний шлях
  (`-LiteralPath`): символи `[` / `]` у назві каталогу більше не є шаблоном. Раніше такий каталог вважався відсутнім,
  і перевірка мовчки пропускалась. Тести:
  `Maintenance/RetentionReportOnlyStaleSessionWarnsWithinKeepCount`,
  `Maintenance/RetentionReportOnlyNeverDeletesProvenCorrupt`,
  `Maintenance/RetentionReportOnlySingleBrokenSessionSetsFailureFlags`,
  `Maintenance/RetentionReportOnlyMainBranchWithinKeepCount`,
  `Maintenance/RetentionReportOnlyCleanupStepReportsFailure`,
  `Maintenance/RestoreArchiveEnumerationFailureNoDeletion`,
  `Maintenance/RestoreArchivePathLookupFailureNoDeletion`,
  `Maintenance/RestoreArchiveEnumerationDistinguishesFailureFromEmpty`,
  `Maintenance/RestoreArchiveMainEnumerationUsesCanonicalHelper`,
  `Maintenance/RetentionReportOnlySoleSessionHashFailureSetsFailureFlags`,
  `Maintenance/RetentionNoValidRestorePointAfterHashFailureSetsFailureFlags`,
  `Maintenance/RetentionCleanupStepFailsAfterEarlierCriticalError`,
  `Maintenance/RestoreArchiveDirectoryWithWildcardCharsIsLiteral`.

- **Hardening: ім'я запису Credential Manager розв'язується лише канонічним resolver-ом (#417).**
  Прямі читання `credentialSettings.Targets.<Key>` із власним дефолтом у runtime-файлах (`BRAVO.Archive.Runtime.ps1`,
  `BRAVO.Health.Runtime.ps1`, `BRAVO.DataRestore.Runtime.ps1`, `BRAVO.Maintenance.Runtime.ps1`,
  `BRAVO_BAZA_RECONCILE.ps1`, `BRAVO_RESTORE_TEST.ps1`, `Get-ConfiguredTarget` у `BRAVO_DRY_RUN.ps1`) замінено на
  `Get-BRAVOCredentialTargetName` (BRAVO.Credentials). Імена записів не змінилися: значення з конфігурації, а якщо воно
  відсутнє, порожнє чи лише з пробілів — той самий канонічний дефолт; ключ реєстру прочитаних секретів і пошук у
  `Get-BRAVOLogMaskSecretSet` тепер не можуть розійтися через окрему копію політики. `Get-CredentialTarget` у
  `BRAVO_CREDENTIALS_SETUP.ps1` став тонкою проекцією імен компонентів setup на resolver; єдина зміна поведінки —
  target лише з пробілів більше не використовується дослівно, а дає канонічний дефолт, як у runtime. `OperationsApiKey`
  до компонентів setup не додано: цей запис створює enrollment BRAVO.Operations. Тести:
  `Credentials/NoDirectTargetsReadOutsideResolver`,
  `Credentials/SetupCredentialTargetWhitespaceUsesCanonicalDefault`,
  `Credentials/SetupCredentialTargetMapsOntoResolver`.

- **Hardening: облік секретів процесу не ламає читання й не дає вивантажити журнал із неповним маскуванням (#417).**
  Облік значень, отриманих процесом із Credential Manager (реєстр для `Get-BRAVOLogMaskSecretSet`, #365), винесено з
  `Get-BRAVOCredentialSecureSecret` у приватний `Add-BRAVOCredentialReadSecretRecord` із власним try/catch: збій обліку
  (BSTR, пам'ять) більше не ламає звичайне читання секрету, але позначає реєстр неповним, і `Get-BRAVOLogMaskSecretSet`
  тоді кидає виняток без значень і без тексту первинного винятку — власний лог Maintenance/Archive не вивантажується
  (WARNING, як для будь-якого збою маскування; результат основної операції не змінюється). `Set-BRAVOCredential` після
  успішного запису теж додає значення в облік, тож записаний цим процесом секрет (напр. API-ключ Operations) маскується,
  навіть якщо пізніший CredRead упаде; збій самого CredWrite тепер завжди перериває `Set-BRAVOCredential` (і за викликача без
  try) і нічого не додає в облік. Ознака неповноти перевіряється ДО будь-якого доступу до реєстру, а збій доступу до
  самого реєстру в `Get-BRAVOLogMaskSecretSet` стає тим самим фіксованим винятком: текст винятку пошкодженого реєстру
  (може нести секрет) не потрапляє у WARNING. Тести: `Credentials/LogMaskSecretSetIncludesSecretsWrittenInProcess`,
  `Credentials/RegistryBookkeepingFailureDoesNotBreakReadButFailsMaskSet`,
  `Maintenance/OwnLogUploadFailsClosedWithoutLeakWhenSecretRegistryIncomplete`,
  `Credentials/RecordFailureWithReadableRegistryFailsMaskSetByFlag`,
  `Maintenance/OwnLogUploadFailsClosedWhenRecordFailsButRegistryReadable`,
  `Credentials/SetCredentialFailedWriteRecordsNothingAndPropagates`.

- **Fix: retention архівів реставрації більше не видаляє стару непридатну сесію без доказу пошкодження (#422).**
  `Remove-OldRestoreArchives` видаляв кожну непридатну сесію, старшу за `Retention.FailedArchiveDays` (типово 30 днів),
  незалежно від причини непридатності: виняток валідатора, таймаут `7z t`, відсутній чи непрацюючий 7-Zip, коди 7/8/255,
  відмова доступу, відсутній, некоректний, нечитабельний чи невідповідний `.sha512` вели до видалення так само, як
  доведене пошкодження вмісту, — навіть коли жодної підтвердженої точки відновлення не лишалось. Тепер кожна
  непридатна сесія має явний стан: `PROVEN_DELETABLE` лише тоді, коли 7-Zip сам забракував вміст УСІХ її архівів
  (archive-specific за канонічним `Test-BRAVOSevenZipArchiveSpecificFailure`, контракт #300/#394), інакше — `UNKNOWN`.
  Відхилений пароль («Wrong password») доказом не є: 7z t запускається лише після збігу SHA512 з перевіреним `.sha512`,
  тож вміст не змінився, а змінився пароль (`Test-SevenZipArchiveIntegrity` записує у `-FailureInfo` ознаку
  `PasswordRejected`; рівень рядка і коди класифікатора не змінено). Так само не є доказом непідтримуваний метод
  стиснення чи формат: `PROVEN_CORRUPT` дає лише ознака `ContentCorruption` (власні повідомлення 7-Zip про CRC,
  Data Error, пошкоджені заголовки чи обрив даних).
  Стара сесія видаляється лише в стані `PROVEN_DELETABLE` і лише поки після прогону лишається хоча б одна підтверджена
  точка відновлення (за `ArchivesKeepCount = 0` — ніколи);
  коли непридатне все, причина швидше системна (пароль, 7-Zip, доступ), і не видаляється нічого. Кожна збережена
  стара сесія дає WARNING з назвою сесії і причиною («НЕ видалено: непридатність не доведена — …»), тож оператор
  бачить, що її треба перевірити вручну (з #424 WARNING з'являється в кожному нічному прогоні: коли сесій не більше за
  `Restore.ArchivesKeepCount`, сесії перевіряються в режимі лише перевірки, див. запис #424). Звичайний retention валідних сесій понад `Restore.ArchivesKeepCount`, прапорці
  `criticalErrorOccurred`/`restoreIntegrityFailed` і коди завершення не змінено; `Test-BRAVOMaintenanceSevenZipArchiveIntegrity`
  отримав необов'язковий `-FailureInfo` (bool-контракт повернення і політика прапорців ті самі). Тести:
  `Maintenance/RetentionStaleSessionKeptOnValidationFailure/*` (виняток валідатора, таймаут, немає 7-Zip, коди 7/8/255,
  відмова доступу з `System ERROR` і локалізована), `Maintenance/RetentionStaleSessionKeptOnHashFileProblem/*`
  (немає, некоректний, невідповідний, нечитабельний `.sha512`), `Maintenance/RetentionStaleMixedSessionKeptWhenNotAllArchivesProvenCorrupt`,
  `Maintenance/RetentionNoValidRestorePointNothingInvalidDeleted`; характеризація без змін:
  `Maintenance/RetentionStaleProvenCorruptSessionStillDeleted`, `Maintenance/RetentionStaleValidSessionBeyondKeepCountStillDeleted`.
  `UnreadableHash` доказовий на Windows (блокування файлу без спільного доступу; приймальний прогін — Windows CI).

- **CI: ручний прогін (workflow_dispatch) більше не падає на gitleaks через чужі гілки.**
  На `workflow_dispatch` gitleaks-action не має діапазону комітів і запускає `gitleaks detect` без `--log-opts`,
  тобто `git log --all`. Checkout з `fetch-depth: 0` приносить усі гілки репозиторію як `refs/remotes/origin/*`,
  тож задача `Secret scanning (gitleaks) (push)` падала на КОЖНОМУ ручному прогоні будь-якої гілки (`leaks found: 17`):
  усі 17 знахідок — синтетичні тестові значення у двох покинутих гілках закритих PR, яких немає ні в `developer`,
  ні в `master`. Новий крок перед gitleaks (лише на `workflow_dispatch`) видаляє локальні remote-tracking refs
  раннера; запущена гілка з повною історією і всі теги лишаються в скані, репозиторій на GitHub не змінюється.
  Allowlist і `.gitleaksignore` не розширено, `pull_request` і `push` не змінились. Тест
  `StaticAnalysis/SecretScanDispatchScopeIsNarrow` тримає обмеження вузьким (лише `workflow_dispatch`, лише
  `refs/remotes/*`, `fetch-depth: 0`, крок перед gitleaks) і ловить три мутанти.
- **Fix: retention / 7z t: один класифікатор власних повідомлень 7-Zip замість двох копій; відмова доступу і зайнятий файл розпізнаються незалежно від мови Windows (#394).**
  Шаблон «7-Zip сам забракував архів» (archive-specific) жив двома однаковими копіями: у `Test-SevenZipArchiveIntegrity`
  (BRAVO.ArchiveHelpers) і в `Invoke-BRAVOSevenZipIntegrityTest` (друга, legacy BOM-спроба, BRAVO.Compatibility).
  Характеризація: копії не розійшлися, але виняток «відмова доступу / зайнятий файл» знав лише англійський текст
  Windows. Якщо поруч із повідомленням 7-Zip про вміст (`Can not open the file as archive`, `Data Error` тощо) стояла
  українська чи російська системна помилка, збій вважався archive-specific: у retention стара сесія давала лише WARNING
  без `criticalErrorOccurred`/`restoreIntegrityFailed` (код 10 замість 41), тоді як на англійській Windows та сама
  подія — ERROR і код 41. Тепер обидва шляхи викликають єдиний `Test-BRAVOSevenZipArchiveSpecificFailure`
  (BRAVO.Compatibility; ArchiveHelpers імпортує Compatibility, зворотної залежності немає). Він fail-closed: таймаут,
  виняток запуску, коди поза 1/2 (7, 8, 255), незавершена legacy BOM-спроба, відсутність власних повідомлень 7-Zip
  про вміст, відмова доступу чи зайнятий файл англійською, українською або російською, а також маркер 7-Zip
  `System ERROR` — збій виконання (ERROR, прапорці); так само блокування частини файлу (ERROR_LOCK_VIOLATION).
  Головна ознака в production — `System ERROR` і англійський текст: `7z t` запускається без `-scc`, тож кирилиця
  системного повідомлення зазвичай приходить нечитабельною, і український/російський текст — лише додатковий захист.
  Тому є й незалежна від мови Windows ознака: коли відомий шлях архіву, класифікатор відкриває його на читання з тим
  самим спільним доступом, що й 7-Zip, і читає перший байт; недоступний, зайнятий, заблокований чи відсутній файл —
  збій виконання, хоч би якою мовою був системний текст. `System ERROR` враховується лише як окремий рядок-маркер,
  а не як частина імені елемента архіву. Пошкоджений вміст (`CRC Failed`, `Data Error`, `Headers Error`,
  `Can not open the file as archive`) класифікується як і раніше. Контракти викликачів (bool, `FailureInfo`,
  `FallbackAttemptOperationalFailure`, рівні журналу) і коди завершення не змінено. Тести: матриця
  `SevenZipClassifier/*` (обидва шляхи, рівень рядка «не пройдена»), `SevenZipClassifier/RetentionLegacyBomFallbackLocalizedAccessDeniedIsCritical`,
  `SevenZipClassifier/RetentionLegacyBomFallbackLocalizedAccessDeniedWithContentTextIsCritical`,
  `SevenZipClassifier/SingleCanonicalClassifierUsedByBothCallers`, `ArchiveHelpers/IntegrityNullValidatorResultLogsFailureAtError`,
  `Maintenance/RetentionValidatorExceptionLogsError`.
- **Fix: Operations: карантин пошкодженої події більше не перезаписує попередній dead-letter (#397).**
  Ім'я dead-letter-файлу було детермінованим (`<EventId>` або `missing-eventid-<ім'я outbox-файлу>` після
  санітизації `[^A-Za-z0-9-_]` → `_`), а запис ішов через `File.Replace`: повернений вручну той самий файл, імена,
  що збігаються після санітизації (`a b` / `a_b`), імена, що відрізняються лише регістром (NTFS), і повтор того
  самого EventId мовчки знищували попередній артефакт для розбору. Тепер `Move-BRAVOOperationsOutboxItemToDeadLetter`
  створює файл ексклюзивно (`Write-BRAVOOperationsAtomicJsonFile -NoClobber`, `File.Move` без перезапису), а на
  зайняте ім'я бере нове з GUID-суфіксом (`<канонічне ім'я>-<guid>`); якщо запис не вдався, outbox-файл лишається
  на місці, а WARNING містить причину останньої спроби. Функція повертає результат (`$true`/`$false`), і дренаж
  більше не пише «переміщено в dead-letter» після невдалого карантину: лог каже, що item лишається в outbox. Без
  колізії імена не змінились. EventId, що не є JSON-рядком (масив, об'єкт, число, bool),
  трактується як відсутній: подія не надсилається, а карантиниться з причиною про EventId (усі продюсери пишуть
  рядок-GUID). Коди завершення не змінено. Тести: `Operations/DeadLetterRepeatedMissingEventIdFileNameKeepsEarlierArtifact`,
  `Operations/DeadLetterSanitizedFileNameCollisionKeepsBothArtifacts`,
  `Operations/DeadLetterCaseInsensitiveFileNameCollisionKeepsBothArtifacts`,
  `Operations/DeadLetterMissingEmptyWhitespaceNullEventIdUseMissingEventIdName`,
  `Operations/DeadLetterForeignServerIdWithoutEventIdKeepsEveryArtifact`, `Operations/MalformedEventIdTypeIsDeadLetteredNotSent`,
  `Operations/DeadLetterRepeatedEventIdKeepsEarlierArtifact`, `Operations/DeadLetterWriteFailureKeepsOutboxItemAndEarlierArtifact`,
  `Operations/DeadLetterWriteFailureIsNotLoggedAsMoved`. `DeadLetterCaseInsensitiveFileNameCollisionKeepsBothArtifacts`
  доказовий лише на Windows (NTFS не розрізняє регістр; приймальний прогін — Windows CI), на файловій системі з
  урахуванням регістру він проходить і до виправлення. `DeadLetterMissingEmptyWhitespaceNullEventIdUseMissingEventIdName`
  і `DeadLetterWriteFailureKeepsOutboxItemAndEarlierArtifact` фіксують наявну поведінку (characterization).
- **Security: власні журнали Maintenance і Archive йдуть на SFTP з маскованими точними значеннями секретів Credential Manager (#365).**
  Раніше журнал перед вивантаженням маскувався лише шаблонами `Protect-BRAVOLogSecret` (`password=...`,
  `user:pass@`, webhook-и Slack/Discord), тож сирий пароль 7-Zip, SFTP/SMB-пароль, bootstrap-секрет чи API-ключ
  Operations або webhook-URL без ключового слова поруч потрапив би на SFTP як є. Тепер `Invoke-BRAVOMaintenanceOwnLogUpload`
  (журнал прогону і знімок `range_id_log.json`) та `Invoke-BRAVOArchiveOwnLogUpload` вивантажують тимчасову
  масковану копію (`New-BRAVOMaskedLogCopy`, BRAVO.Logging) з тим самим ім'ям файлу, де точні значення цих секретів
  замінено на `***`; локальний журнал не змінюється, копія прибирається після передачі. Набір секретів збирає
  `Get-BRAVOLogMaskSecretSet` (BRAVO.Credentials): паролі SFTP/SMB, `ArchivePassword`, `OperationsBootstrapSecret`,
  `OperationsApiKey` і чотири webhook-и; логіни й параметри установи не маскуються. До поточних значень додаються
  всі значення цих записів, уже прочитані процесом раніше (приватний реєстр SecureString-копій у BRAVO.Credentials):
  ротований, видалений чи нечитабельний до вивантаження секрет теж маскується. Пропускається лише збій самого
  читання Credential Manager; будь-яка інша помилка зупиняє вивантаження (WARNING, нічого не вивантажено). Перекриті
  й суміжні збіги секретів зливаються в один `***` — фрагмент частково перекритого секрету не лишається. Імена записів резолвить один
  канонічний `Get-BRAVOCredentialTargetName` (дефолти збігаються з `Get-BRAVODefaultConfiguration`);
  `Get-BRAVOArchivePasswordTarget` і SFTP-сесія вивантаження власного логу Maintenance користуються ним.
  `Protect-BRAVOLogSecret` отримав необов'язковий `-KnownSecret`: порожні й
  whitespace-only не маскуються, без параметра поведінка незмінна. Запис, який не вдалося прочитати (під SYSTEM)
  або якого немає, пропускається з одним INFO-рядком (ім'я target-а і тип винятку, без тексту винятку); решта
  секретів маскується, вивантаження триває. Якщо масковану копію створити не вдалося, журнал не вивантажується
  взагалі (WARNING, як і для інших збоїв вивантаження власного журналу), результат прогону не змінюється. Нових
  кодів завершення немає. Тести: `Logging/ProtectLogSecretPatternsUnchangedWithoutKnownSecret`,
  `Logging/KnownSecretMaskedWithoutKeyword`, `Logging/KnownSecretOverlappingSecretsLongestFirst`,
  `Logging/KnownSecretBlankNeverMaskedShortAndPaddedMasked`, `Logging/KnownSecretKeepsExistingPatternMasking`,
  `Credentials/TargetNameResolverIsCanonicalAndMatchesDefaults`, `Credentials/LogMaskSecretSetCoversEverySupportedTarget`,
  `Credentials/LogMaskSecretSetSkipsMissingAndInaccessibleTargetsWithoutLeak`,
  `Maintenance/OwnLogUploadMasksEveryCredentialSecretInUploadedBytes`, `Maintenance/OwnLogUploadMasksTemporaryCopyNotLocalLog`,
  `Maintenance/OwnLogUploadInaccessibleTargetSkippedWithInfoOthersMasked`, `Maintenance/OwnLogUploadDiagnosticsNeverContainSecret`,
  `Maintenance/OwnLogUploadRangeIdSnapshotAlsoMasked`, `Maintenance/OwnLogUploadFailsClosedWhenMaskedCopyUnavailable`,
  `Archive/OwnLogUploadMasksCredentialSecretsInUploadedBytes`, `Archive/OwnLogUploadInaccessibleTargetSkippedWithInfoNoLeak`,
  `Credentials/LogMaskSecretSetIncludesSecretsReadEarlierInProcess`, `Credentials/LogMaskSecretSetPropagatesNonReadFailure`,
  `Maintenance/OwnLogUploadFailsClosedWhenSecretSetFails`, `Logging/KnownSecretPartialOverlapLeavesNoFragment`,
  `Archive/OwnLogUploadFailsClosedWhenMaskedCopyUnavailable`.
- **Fix: Archive: оголошений, але порожній каталог компонента більше не зупиняє нічний прогін (#301).**
  Рішення власника 2026-10-07. Якщо в bravo.ini є шлях компонента (новий BLOG, порожня черга BEXCH), а каталог
  існує й порожній, компонент пропускається без Error (scope `EmptySource`, для споживачів він у списку
  NotInstalled). Якщо компонент раніше мав дані (підтверджений у baseline або мав архів в останній COMPLETE
  generation), кожен прогін пише WARNING, а крок «Перевірка складу джерел» має статус WARNING. Доказ з manifest
  після першого COMPLETE прогону переноситься в baseline (сире джерело), бо нова generation цього компонента вже
  не містить: без цього Warning зник би вже наступної ночі. Health і Dry Run показують порожній каталог окремо
  від «не встановлено», а компонент, що раніше мав дані, - попередженням (Health пише WARNING у журнал, Dry Run -
  WARN). Якщо оператор підтвердив baseline, поки архівація ще йшла, доказ з manifest не повертає сирий шлях
  у свідомо порожнє поле. Operations-подія Health для прогону без issue, але з WARNING у журналі (код 10), тепер
  має severity WARNING, а не SUCCESS, і поле `logWarningCount`. Порожній `<DocumentRoot>\BAZA` для BAZA_WWW
  обробляється так само (presence-запис має `AbsenceKind = 'Empty'` і `EmptyPath`, і доказ з manifest переходить у
  baseline шляхом цього каталогу). Попередження доходить до всіх каналів: Slack/Discord-звіт Health без issue має
  severity WARNING і йде маршрутом alerts (зокрема в режимі `errors_only`, без `NotifyOnSuccess`), а відбиток
  дедуплікації містить ці компоненти; `-SyncBAZA` пише WARNING для порожнього BAZA-каталогу й завершується кодом 10.
  Відсутній чи
  нечитабельний каталог, а також порожній обов'язковий MODEL лишаються Error. Presence-запис має нове поле
  `AbsenceKind` (`Empty`/`NotFound`/`NoPath`). Baseline пише порожнє джерело лише для доведено порожнього
  каталогу, тож після `-ConfirmDiscoveryBaseline` такий компонент дає Info; Error/Ambiguous і відсутній каталог
  зберігають сире джерело. Попередній перегляд `-ValidateOnly -ConfirmDiscoveryBaseline` будує знімок тією самою
  функцією `New-BRAVODiscoveryBaselineSnapshot`, що й збереження. Нових кодів завершення немає. Тести:
  `BackupScope/DeclaredEmptySource*`, `BackupScope/PreviouslyBackedUpEmptySourceWarnsWithoutBaseline`,
  `BackupScope/DeclaredMissingSourceStaysError`, `BackupScope/MandatoryModelEmptySourceStaysError`,
  `BackupScope/BaselineBlanksOnlyProvenEmptySource`, `BackupScope/ReconfirmedEmptySourceIsInfo`,
  `BackupScope/SetupPreviewUsesBaselineSnapshot`, `BackupScope/DriftWarningReportedAsWarning`,
  `BackupScope/EmptySourceWarningPersistsAfterFirstRun`, `BackupScope/EmptySourceEvidenceExtendsExistingBaseline`,
  `BackupScope/ReadOnlyScopeReportsEmptySourceSeparately`, `BackupScope/ExplicitOverrideEmptySourceStaysError`,
  `BackupScope/ConfirmedModelEmptySourceStaysError`, `BackupScope/ConcurrentBaselineConfirmationKeepsEmptyField`,
  `Health/EmptySourceReportedSeparatelyFromNotInstalled`, `Health/CleanRunOperationsEventFollowsWarningExitCode`,
  `Discovery/EmptyBazaWwwDocumentRootIsEmptySourceWarning`, `Discovery/EmptyBazaWwwManifestEvidencePersistsInBaseline`,
  `Health/EmptySourceWarningNotifiesAsWarning`, `BackupScope/SyncBazaReportsEmptySourceWarning`.
- **Fix: Archive: оцінка місця враховує дерева з файлами нульової довжини і записи каталогів (#400).**
  Після #279 оцінка за джерелом додавала метадані кожного файлу, але джерело з нульовим сумарним розміром
  лишалось без оцінки, навіть якщо в ньому тисячі порожніх файлів, а каталоги, для яких 7-Zip теж зберігає
  окремі записи, не рахувались. Тепер `Get-BRAVOArchiveEstimatedSpaceRequirement` дає оцінку за метаданими і
  для таких дерев, а кожен каталог рахується як запис (256 B + ім'я); нове поле `SourceDirectoryCount`.
  Порожній каталог без файлів, як і раніше, оцінки не дає. Коди завершення не змінено.
- **Fix: Credentials: порожній текст винятку SYSTEM-worker-а більше не сприймається як успіх (#395).**
  Worker писав `FatalError = $_.Exception.Message`, а батьківський процес перевіряв правдивість рядка, тож виняток
  без тексту давав `FatalError = ""` і порожній список результатів вважався успіхом: SYSTEM-крок не виконано,
  сховища розходились, відкат не запускався. Тепер `Invoke-AsSystem` вважає збоєм будь-яку відповідь, де
  `FatalError` не `$null` (зокрема порожній рядок чи відсутнє поле), а worker для винятку без тексту пише ім'я
  типу винятку. Коди завершення не змінено.
- **Fix: Configurator: типографський апостроф у значенні більше не ламає BRAVO.local.config (#307).**
  PowerShell вважає одинарною лапкою не лише ASCII `'`, а й `‘ ’ ‚ ‛` (U+2018–U+201B), а Configurator
  екранував лише ASCII. Значення на кшталт «здоров’я» закривало літерал, і Preview та Apply падали з
  оманливою помилкою парсингу. Тепер усі ці лапки подвоюються (як `CodeGeneration.EscapeSingleQuotedStringContent`)
  у значеннях, ключах і шляху RuntimeRoot ізольованого обчислення; для значень без таких символів
  згенерований текст не змінився.
- **Fix: Health: відкладена SFTP-перевірка більше не показується в повідомленні як справна (#303).**
  Коли інший `WinSCP.com` працює, `Get-SFTPHealthIssues` відкладає SFTP-перевірку і не повертає
  issues. Кроки вже позначались SKIPPED, але повідомлення писали «SFTP ✓», «BAZA_APP — синхронізовано»
  і «BAZA_APP — SFTP актуальна». Тепер у звіті про успіх ці рядки WARNING з текстом «перевірку
  відкладено, WinSCP зайнятий іншою операцією», а в алерті рядок «SFTP актуальна» замінено на
  попередження про відкладену перевірку. Без відкладення повідомлення не змінились.
- **Fix: Dry run: write-probe більше не лишає порожніх батьківських каталогів (#283).**
  Probe на `<Dest>\.work` при відсутньому `<Dest>` створював обидва каталоги (`New-Item -Force`), а прибирав лише
  `.work`, тож dry run, який обіцяє не створювати каталогів, лишав порожні `<BackupRoot>\<COMP>` і `SystemLogRoot`.
  Тепер `Test-BRAVOFileSystemWriteAccess` запам'ятовує весь ланцюжок каталогів, яких не було до probe, і після
  перевірки прибирає їх від глибшого до вищого, зупиняючись на першому непорожньому. Каталоги, що існували до
  probe, не чіпаються. Коди завершення не змінено.
- **Fix: Dry run публікує результат `-ResultPath` атомарно (#306).**
  `BRAVO_TASKS_DIAGNOSE` опитує появу `dry-run.json` і одразу читає його, а dry run писав JSON прямо
  в кінцевий файл. Diagnose міг прочитати порожній чи частковий файл або натрапити на sharing violation
  і завершитись помилкою, що валило крок 5 `BRAVO_SETUP` і гейт `Update-BRAVOServer`. Тепер
  `Write-DryRunOutput` пише повний JSON у тимчасовий файл поруч і переносить його на `ResultPath`
  через `Move-Item` (як воркер `BRAVO_CREDENTIALS_SETUP`); тимчасовий файл прибирається і при збої.
- **Fix: SFTP: імена з `[`/`]` більше не трактуються WinSCP як маска (#366).**
  WinSCP читає останній сегмент remote-шляху `RemoveFiles` і джерела `MoveFile`
  як файлову маску (`*`, `?`, `[...]`), а Windows дозволяє `[`/`]` в іменах. Тож `doc[1].txt` збігався з
  `doc1.txt`: видалення чи перейменування зачепили б не той шлях. Новий
  `ConvertTo-BRAVOWinSCPFileMask` (BRAVO.Compatibility) екранує лише останній сегмент так само, як
  `RemotePath.EscapeFileMask`; застосовано в публікації trace-архівів і власного логу, міграції
  `/trace` -> `/logs/trace` і перейменуванні прийнятої мутації BAZA. Імена checkpoint-ів
  BAZA фіксовані й вільні від символів маски (перевіряє тест), тож ці виклики не змінено.

- **Fix: Operations: витіснені переповненням outbox події повертаються після enrollment, втрати рахуються (#280).**
  Коли outbox переповнювався (500 подій), найстаріші мовчки йшли в DeadLetter і після enrollment не доставлялися,
  а ретенція DeadLetter (200 файлів) видаляла їх безповоротно без жодного підсумку. Тепер (рішення власника)
  витіснення позначається `DeadLetterKind = Overflow`, і дренажі після enrollment повертають такі події з DeadLetter
  в outbox (найстаріші першими, не більше вільного місця в outbox; старі записи розпізнаються за причиною «Outbox
  переповнено»), доки не повернуть усі; після цього повернення для серверної ідентичності більше не повторюється. Події, відхилені бекендом (HTTP 4xx), пошкоджені й
  чужої ідентичності лишаються в DeadLetter. Події, остаточно видалені ретенцією DeadLetter, пошкоджені
  outbox-файли і невдалий запис в outbox збільшують наростаючий лічильник втрачених подій
  (`BRAVO_OPERATIONS_OUTBOX_LOSS.json`, `Get-BRAVOOperationsOutboxLossSummary`) з WARNING у журналі. Коди завершення
  не змінено.
- **Fix: Maintenance: ранні виходи більше не гублять критичні алерти (#299).**
  `Send-SlackAlert -IsCritical` лише додає запис у чергу, а надсилає її `Send-FinalReport`, до якого ранні виходи
  не доходили: recovery guard (`exit 20`), збій запису quiescence-маркера (`throw` → 90), блокування через
  цілісність інструментів і пропуск через lock. Новий `Send-BRAVOMaintenanceEarlyExitAlerts` одразу надсилає ще не
  доставлені записи обох черг одним повідомленням «ОБСЛУГОВУВАННЯ ПЕРЕРВАНО»; він викликається перед кожним із цих
  виходів і як страховка у спільному finally (ідемпотентно, після `Send-FinalReport` нічого не дублюється, а алерт,
  піднятий після звіту, теж доставляється). Підмінений 7za/WinSCP тепер одразу дає CRITICAL (рішення власника).
  Пропуск планового прогону через lock (зайнятий lock або зміна класифікації служб під час очікування) дає ERROR
  без зміни коду завершення; Recovery-тик через lock лише логує.
  Коди завершення не змінено.
- **Fix: Archive: оцінка місця за розміром джерела враховує метадані кожного файлу (#279).**
  Для компонента без валідної історії `Get-BRAVOArchiveEstimatedSpaceRequirement` рахував лише
  `sourceBytes * 1.02`, і коментарі називали це доведеною верхньою межею. Але 7-Zip зберігає для кожного
  запису заголовок, ім'я та метадані, які не обмежені 2%: багато дрібних файлів або довгі шляхи давали
  архів більший за оцінку, і політика `ArchivePeakSafe` могла дозволити backup нижче
  `MinimumFreeSpaceGB`. Тепер до оцінки додається `fileCount * PerFileOverheadBytes` (256 B на файл,
  свідомо консервативно) та сума `2 * довжина відносного імені + 2` по файлах; кількість файлів і довжини
  імен беруться з того самого проходу, що міряє `sourceBytes` (потоково, без масиву всіх файлів у пам'яті; якщо
  корінь не вдається нормалізувати, імена рахуються повністю, тобто з запасом). Та сама оцінка слугує стелею для
  history-оцінки; сама history-оцінка (за розміром реальних попередніх архівів) не змінена. Коментарі
  тепер називають її консервативною оцінкою з урахуванням per-file метаданих, а не доведеною межею.
  Додано поля `SourceFileCount` і `SourceMetadataBytes`, наявні поля не змінено; `MinimumFreeSpaceGB`,
  коди завершення і логіка `ArchivePeakSafe` не змінені. Тести:
  `Archive/EstimatedSpaceCountsPerFileMetadataForManySmallFiles`,
  `Archive/EstimatedSpaceSingleLargeFileNotPenalised`; очікувані значення наявних bootstrap/cap-тестів
  оновлено (+280 B за один файл `payload.bin`).

- **Fix: Operations: outbox-елемент без EventId більше не блокує доставку подій (#305).**
  Під StrictMode 2.0 прямий `$item.EventId` кидав виняток для outbox-файлу без цього поля (ручна правка, часткове
  відновлення) — у логуванні, у самому dead-letter і в логу успіху. Виняток минав поелементну ізоляцію дренажу:
  дренаж зупинявся на цьому елементі на кожному прогоні Archive/Health/Maintenance/heartbeat, події за ним не
  доставлялися, а з валідними ApiPath/RequestBody подія ще й надсилалась повторно на кожному циклі backoff. Тепер
  EventId читається через `Get-BRAVOOperationsOutboxItemEventId`; елемент без EventId до транспорту переміщується в
  DeadLetter з окремою причиною (ім'я файлу береться з імені файлу outbox), решта черги обробляється далі. Коди
  завершення не змінено. Тести: `Operations/OutboxItemWithoutEventIdIsDeadLetteredWithOwnReason`,
  `Operations/OutboxItemWithoutEventIdDoesNotBlockOrResendQueue`.
- **Fix: Credentials: FatalError SYSTEM-worker-а до запису у сховище теж відкочує поточне сховище (#302).**
  Детермінований тригер з #302 (worker під SYSTEM падає ще на завантаженні конфігурації, напр. через
  `BRAVO_ALLOW_WEAKENED_SECURITY` лише в сесії оператора) повертав `FatalError` після `Run` і йшов шляхом
  «невизначено» без відкоту. Тепер worker пише в `result.json` поле `OperationsStarted`: `$false`, якщо збій стався
  до першої операції зі сховищем (конфігурація, модулі, читання чи дешифрування payload), і `$true`, щойно почалась
  транзакція сховища. `New-SystemWorkerFatalError` позначає виняток «не розпочато» лише за булевим `$false`;
  відсутнє поле (старий worker) чи інше значення лишається невизначеним станом, як і раніше. Коди завершення не
  змінено. Тести: `Credentials/SystemWorkerFatalBeforeOperationsIsNotStarted`,
  `Credentials/SystemWorkerFatalAfterOperationsStaysIndeterminate`, `Credentials/ProtectedPayloadWorkerReportsOperationsStarted`,
  `Credentials/WorkerModeFailureReportsOperationsStartedFromEntryFlag`; guard
  `Credentials/SystemWorkerNotStartedMarkerOnlyBeforeTaskLaunch` допускає один маркер у `New-SystemWorkerFatalError`
  лише під умовою булевого `OperationsStarted`.
- **Fix: Maintenance: критична помилка без запису в чергах дає алерт за `errors_only` (#298).**
  Багато місць (ротація логів, архів і SFTP Trace, BRAVO_ARCHIV, перевірки 7-Zip) ставлять лише
  `criticalErrorOccurred` і не додають запис у `CriticalErrorsList`, тож `Send-FinalReport` за `errors_only`
  повертався нічого не надіславши, хоча прогін завершувався кодом 60. Тепер `criticalErrorOccurred` без записів
  у `CriticalErrorsList` є окремою причиною: надсилається один CRITICAL-алерт з узагальненим текстом «без
  детальної причини» і шляхом до журналу. Коли `CriticalErrorsList` непорожній, повідомлення не змінюється
  (без дубля), успішний прогін за `errors_only` і далі нічого не надсилає, коди завершення не змінено.
  Маршрутизація кожного місця окремо не робилась. Тести: `Maintenance/CriticalFlagWithoutEntriesAlertsInErrorsOnly`,
  `Maintenance/NoCriticalFlagSendsNothingInErrorsOnly`, `Maintenance/CriticalFlagWithEntryKeepsExistingMessage`.
- **Fix: Archive: `MUTATION_AUTO_ARCHIVED` більше не вважається збоєм SFTP (#285).**
  `Invoke-BRAVOBazaCanonicalSync` вважала успіхом лише `COMPLETE`, тому цикл з легітимною мутацією в межах
  `AutoArchiveMutationThreshold` (INFO за `OPERATIONS.md` і Health) завершувався exit 50 з порожньою причиною
  «ПОМИЛКА» щоразу. Тепер успіх визначає один експортований helper BazaSync `Test-BRAVOBazaSyncStatusSuccess`
  (`COMPLETE` і `MUTATION_AUTO_ARCHIVED`; усе інше, включно з незнайомим статусом, не успіх). Статуси
  `MUTATION_VIOLATION`, `REMOTE_CONFLICT`, `AUDIT_DRIFT`, `INCOMPATIBLE_NAME`, `INCOMPLETE` лишаються збоєм, як і
  раніше. Регресія: `BazaSync/CanonicalSyncMutationAutoArchivedIsSuccess`, `BazaSync/CanonicalSyncCompleteIsSuccess`,
  `BazaSync/CanonicalSyncFailureStatusesAreNotSuccess`, `BazaSync/StatusSuccessHelperWhitelistsCompleteAndAutoArchivedOnly`.
  Якщо після авто-архівування не вдалося зберегти стан BazaSync, `MUTATION_AUTO_ARCHIVED` знижується до `INCOMPLETE`
  з Error (як і `COMPLETE`), тож такий цикл не рахується успіхом. Регресія: `BazaSync/AutoArchiveStateSaveFailureIsNotSuccess`.
- **Fix: BazaSync: `MUTATION_AUTO_ARCHIVED` не ховає `AUDIT_DRIFT`, `REMOTE_CONFLICT` і `INCOMPATIBLE_NAME` того самого циклу (#293).**
  Статус `MUTATION_AUTO_ARCHIVED` обирався раніше за drift/конфлікт/несумісні імена, а Fast Health одразу
  повертав INFO/healthy, тож на сайті з регулярними мутаціями ці проблеми ставали рядками INFO назавжди
  (`RemoteConflicts` і `IncompatibleFiles` у стані не зберігаються). Авто-архівування виконується за тих самих умов
  (поріг не змінено), але підсумковий статус тепер обирає найсуворіший: за непорожніх списків drift/конфлікту/
  несумісних імен цикл отримує `AUDIT_DRIFT`/`REMOTE_CONFLICT`/`INCOMPATIBLE_NAME` (CRITICAL), а факт
  авто-архівування лишається в Info. Fast Health повертає INFO лише коли цих списків немає. Регресія:
  `BazaSync/AutoArchivedDoesNotMaskRemoteConflictInFastHealth`,
  `BazaSync/AutoArchiveWithSameCycleRemoteConflictIsNotAutoArchivedStatus`.
- **Fix: Maintenance: зламаний старий архів у retention більше не дає код 41 щоночі (#300).**
  `Remove-OldRestoreArchives` лише оцінює старі архіви реставрації, але його перевірка `7z t` через
  `Test-BRAVOMaintenanceSevenZipArchiveIntegrity` виставляла `criticalErrorOccurred` і `restoreIntegrityFailed`.
  Через один давній пошкоджений архів, який ніхто не відновлює, кожен нічний прогін Maintenance завершувався
  кодом 41 (збій цілісності реставрації). Тепер обгортка має перемикач `-NoFailureFlags`, і лише retention його
  використовує: збій лишається WARNING у журналі (щоразу, без одноразової позначки) і архів не зараховується як
  точка відновлення, але прапорці не виставляються. Решта викликів (Verify-Backup, перевірка після реставрації)
  поводяться як раніше. Коди завершення не змінено. Межі послаблення: `-NoFailureFlags` діє лише для старіших
  сесій (не найновішої за тим самим порядком, що й retention) і лише для archive-specific збою (7-Zip відпрацював
  і повернув код 1/2). Зламана найновіша точка відновлення, відсутність жодної придатної точки після збою `7z t`
  і збій виконання самої перевірки (немає 7-Zip, помилка запуску, таймаут, інші коди) й надалі дають обидва
  прапорці (код 41). На warning-only шляху рядок «Перевірка цілісності 7-Zip не пройдена» пишеться рівнем
  WARNING, а не ERROR (`Test-SevenZipArchiveIntegrity` отримав необов'язкові `-ArchiveFailureLevel` і `-FailureInfo`;
  без них поведінка інших викликачів незмінна). Регресія:
  `Maintenance/RetentionBrokenOldArchiveDoesNotSetFailureFlags`, `Maintenance/RetentionBrokenOldArchiveStillLogsWarning`,
  `Maintenance/DirectIntegrityCheckStillSetsFailureFlags`, `Maintenance/RetentionOldBrokenArchiveNoFlagsSameKeepDeleteSet`,
  `Maintenance/RetentionOldBrokenArchiveLogsWarningNotError`, `Maintenance/RetentionNewestBrokenRestorePointSetsFailureFlags`,
  `Maintenance/RetentionAllRestorePointsBrokenSetsFailureFlags`, `Maintenance/RetentionNoValidRestorePointLeftSetsFailureFlags`,
  `Maintenance/RetentionOldArchiveValidatorMissingSetsFailureFlags`, `Maintenance/RetentionOldArchiveValidatorTimeoutSetsFailureFlags`.
  Уточнення межі: warning-only отримує лише сесія, старша за вже підтверджену придатну точку відновлення (обхід від
  найновішої), тож збій сесії, новішої за всі придатні (зокрема коли найновіша непридатна лише через `.sha512`), критичний.
  Код 1/2 вважається archive-specific лише за власними (нелокалізованими) повідомленнями 7-Zip про вміст архіву
  (`Data Error`, `CRC Failed`, `Wrong password`, `Can not open the file as archive` тощо); локалізована відмова доступу
  чи зайнятий файл без них — збій виконання (код 41). Якщо в legacy BOM-fallback друга спроба не завершила перевірку
  (таймаут, помилка запуску, інший код), `Invoke-BRAVOSevenZipIntegrityTest` позначає це `FallbackAttemptOperationalFailure`,
  і збій не вважається archive-specific. Регресія: `Maintenance/RetentionOldArchiveLocalizedAccessFailureSetsFailureFlags`,
  `Maintenance/RetentionBrokenNewerThanAnyValidPointSetsFailureFlags`, `LegacyBomFallback/FallbackAttemptTimeoutIsNotArchiveSpecific`,
  `LegacyBomFallback/CompletedFallbackFailureIsNotOperational`. Друга (legacy BOM) спроба з кодом 1/2 без власних
  повідомлень 7-Zip про вміст архіву (наприклад, локалізована відмова доступу) теж позначається як незавершена
  перевірка, а порожній результат валідатора нормалізується до збою виконання до першого читання властивостей.
  Регресія: `LegacyBomFallback/FallbackAttemptLocalizedAccessFailureIsNotArchiveSpecific`,
  `ArchiveHelpers/IntegrityNullValidatorResultIsOperationalFailure`. Виняток самої перевірки 7z t у retention (а не
  результат) теж виставляє прапорці цілісності навіть для старшої сесії (перевірку не виконано). Регресія:
  `Maintenance/RetentionValidatorExceptionSetsFailureFlags`.
- **Fix: Archive: таймаут перевірки SFTP повертає `$false` і звільняє lock WinSCP (#290).**
  `Test-SFTPConnection` після таймауту вбивала WinSCP і кидала виняток раніше, ніж `Complete-BRAVOProcessOutputCapture`
  звільняла lock `BRAVO_WINSCP`. Викликачі (ручний `-SyncBAZA` і `Main`) не мають `try`, тому прогін завершувався
  кодом 90 замість шляху «SFTP недоступний», а lock лишався захопленим. Тепер при таймауті ресурси звільняються
  (збій звільнення логується WARNING), в журнал пишеться ERROR з описом таймауту, функція повертає `$false`,
  і діє наявна обробка збою SFTP з кодом 50. Значення кодів завершення не змінено. Регресія:
  `Archive/SftpConnectionTimeoutReturnsFalse`, `Archive/SftpConnectionTimeoutReleasesWinSCPLock`,
  `Archive/SftpConnectionTimeoutLogsError`. Lock звільняється лише після підтвердженого завершення WinSCP; якщо
  процес не завершився, lock лишається (capture з lock-потоком зберігається в script scope до завершення процесу BRAVO,
  щоб GC не звільнив lock), а прогін іде фатальним шляхом, щоб не запустити другий WinSCP паралельно
  (`Archive/SftpConnectionTimeoutKeepsLockWhileWinSCPAlive`).
- **Fix: Credentials: виняток SYSTEM-кроку відкочує сховище поточного користувача (#302).**
  `Restore-CredentialOperationSnapshots` запускався лише за рядками результату зі `Status=Error`. Якщо
  `Invoke-AsSystem` кидав виняток (таймаут worker-а, `FatalError`, збій Task Scheduler), блок мав лише `finally`
  зі звільненням знімків: секрети 7z/SFTP у сховищі поточного користувача лишалися зміненими, а в SYSTEM — ні.
  Тепер для мутуючих дій (`Action` не `Test`) знімок відновлюється, після чого перекидається оригінальний
  виняток, тож шлях завершення і коди виходу не змінилися. Збій самого відкоту виводиться як Warning і не
  маскує оригінал. Блок винесено у `Invoke-CredentialOperationsViaSystemWorker` без зміни поведінки; порожній
  масив знімків для `Test` більше не розгортається в `$null`. Тести: `Credentials/SystemWorkerException*`.
  Після review відкіт виконується лише тоді, коли доведено, що SYSTEM worker не запускався (виняток до
  `$registeredTask.Run`, позначений `Add-SystemWorkerNotStartedMarker`). Таймаут, `FatalError` чи збій
  `result.json` після запуску означають невизначений стан SYSTEM-сховища: поточне сховище НЕ відкочується
  (інакше розбіжність виникла б навпаки), виводиться Warning з переліком Target і порадою повторити ту саму
  команду (або `-Action Test`), а оригінальний виняток пропагується. Warning-и обробника мають
  `-WarningAction Continue` і не маскують оригінал за `$WarningPreference='Stop'`. Тести:
  `Credentials/SystemWorkerIndeterminateFailureDoesNotRollBack`,
  `Credentials/SystemWorkerRollbackWarningsSurviveWarningPreferenceStop`,
  `Credentials/SystemWorkerNotStartedMarkerOnlyBeforeTaskLaunch`.
- **Fix: Archive: status-файл оновлюється і при ранніх виходах (#291).**
  `BRAVO_STATUS_Archive.json` писався лише у хвості `Main` і у fatal catch. Провал preflight вільного
  місця (exit 40), провал очищення orphan VSS (exit 40) і `exit` усередині `Test-Compatibility`
  (непідтримувана ОС — 30, заблокована цілісність інструментів — 32) лишали статус попереднього
  прогону: після вчорашнього успіху моніторинг далі бачив OK з exit 0, хоча кожна ніч завершувалась
  помилкою. Тепер запис іде через один fail-soft helper `Write-BRAVOArchiveOperationStatus` (хвіст
  `Main` і всі ці виходи); у деталях раннього виходу — `earlyTermination` і `earlyExitReason`. Збій
  запису, як і раніше, лише логується і не змінює код завершення. Lock busy (exit 20) статус навмисно
  не пише: lock тримає інший екземпляр, і запис перезаписав би статус прогону, що ще триває;
  catch-up skip, як і раніше, лишає статус останнього справжнього прогону. Регресія:
  `Archive/OrchestrationFreeSpacePreflightFailureWritesStatus`,
  `Archive/OrchestrationOrphanVssCleanupFailureWritesStatus`, `Archive/OrchestrationLockBusyDoesNotWriteStatus`
  в orchestration-пробі, `Archive/CompatibilityExitsWriteStatusBeforeExit` (AST) і
  `Status/CallSiteAfterExitCode[ArchiveTail]`; контракт `Status/CallSiteIsFailSoft[Archive]` тепер
  перевіряє helper.
- **Fix: DataRestore: пропущені під час автовибору generation manifest-и тепер дають WARNING (#294).**
  Будь-який manifest, пропущений fail-closed під час автовибору (нечитабельний або не проходить перевірку
  ідентичності), як і раніше не використовується, але тепер кожен такий пропуск рахується як попередження: код
  завершення 10 замість 0, короткий рядок у фінальному сповіщенні WARNING (повний текст у журналі). Це
  стосується й старих пошкоджених manifest-ів, як і в контракті BRAVO_RESTORE_TEST. Для Source=SFTP
  `Invoke-BRAVODataRestoreSftpManifestFetch` повертає `SkippedManifests` у тому ж форматі, що canonical
  `Get-BRAVORestoreGenerationManifest`. Явний `-GenerationId` не змінено. Тести:
  `DataRestore/SftpManifestAutomaticSelectionReportsSkipped*`, matrix combo
  `OutOfPlace-MODEL-CorruptNewestManifestSkippedWithWarning`.
- **Fix: Health: порушення цілісності інструментів дає алерт і при вимкненому SFTP (#296).**
  Блокуючий результат перевірки `TOOLS_MANIFEST.json` (`ShouldBlock`, режим Enforce) раніше ставав Health
  issue лише всередині SFTP-перевірки. На сервері з вимкненим SFTP або при зайнятому WinSCP (перевірку
  відкладено) Health не бачив жодної проблеми: скидав стан алертів, а з `-NotifyOnSuccess` міг надіслати
  зелене «ВСЕ СПРАВНО». Підміну `7za.exe`/`WinSCP.com` видно було лише в коді 32 і в події Operations.
  Тепер порушення — окремий CRITICAL issue «Цілісність інструментів» незалежно від SFTP, з дією «перевірити
  каталог Tools і TOOLS_MANIFEST.json». Якщо SFTP-перевірка вже повідомила про гейт цілісності, окремий
  issue не додається, тож в алерті порушення рівно один раз. Код завершення 32 (ToolIntegrityViolation) не
  змінився. Регресія в orchestration-пробі: `Health/OrchestrationToolIntegrityAlertsWhenSftpDisabled`,
  `Health/OrchestrationToolIntegrityAlertsWhenWinScpBusy`, `Health/OrchestrationToolIntegrityReportedOnceWithSftp`.
- **Fix: Archive: оцінка потрібного місця вимірює production-джерело `<SRC>\*` (#284).**
  Джерела MODEL/BLOG/BRAVOEXCH у конфігурації мають форму `<SRC>\*` (так 7-Zip бере вміст каталогу), а
  `Get-BRAVOArchiveEstimatedSpaceRequirement` перевіряла цей шлях як літеральний і не вимірювала каталог. Через це
  компонент без валідної історії (перший запуск або всі попередні архіви невалідні) отримував `EstimateBasis=Unknown`
  і випадав з оцінки по тому, а стеля `HistoryCappedBySource` не діяла: перед запуском лишався тільки фіксований поріг.
  Тепер завершальний `\*` знімається перед виміром, роздільник лишається (корінь тому `D:\*` -> `D:\`). Інші
  шаблони не змінюються. Наслідок: на сервері, де вільного місця менше за розмір джерела компонента без історії,
  preflight тепер зупиняє прогін з кодом 40 до 7-Zip/VSS. Регресія: `Archive/EstimatedSpaceBootstrapMeasuresProductionStarSource`,
  `Archive/EstimatedSpaceHistoryCappedByProductionStarSource`.

- **Fix: Maintenance: перевірка розмірів `.md` виконується після реставрації моделі, а не до неї.**
  bravocmd repair штатно стискає `.md`: у реальному прогоні файл 1,64 ГБ (понад ліміт 1536 МБ) після
  реставрації став 1,21 ГБ, але сповіщення «.md перевищує ліміт» уже пішло, бо перевірка стояла перед
  реставрацією. Тепер крок `Перевірка розмірів .md` бачить модель після repair. Порядок кроків змінено:
  `[4/8] Реставрація моделі`, `[5/8] Перевірка розмірів .md` (раніше навпаки); решта нумерації та
  самоперевірка реставрації (`Compare-FileSizes`: зниклий або обнулений після repair файл критичний)
  не змінились. Перевірку стану служби BRAVO для реставрації й обробки trace тепер обчислено один раз
  (`$bravoFilePhaseAllowed`); «План операцій» показує перевірку розмірів після реставрації. Регресія:
  `Maintenance/MdSizeCheckRunsAfterRestore` в orchestration-пробі і три перевірки справжньої `Check-MdFileSizes`
  на файлах: стиснутий repair-ом файл не дає сповіщення, файл понад ліміт після repair дає одне critical-сповіщення,
  виключення діють.

- **Нове: єдина класифікація стану керованих служб `Get-BRAVOManagedServiceCondition` (#314, хвиля 1).**
  Функція в `BRAVO.System` лише читає стан служби й повертає `Condition`: `Running`, `NotInstalled`,
  `Disabled`, `OwnedByBravo`, `Failed` або `Pending`, а також тип запуску, `ExitCode` і
  `ServiceSpecificExitCode`. Тип запуску береться з канонічного `Get-BRAVOServiceStartMode` (#319),
  Automatic і Manual класифікуються однаково. `Disabled`, виставлений самим BRAVO на час реставрації
  (знімок типу в ownership-маркері, #297/#329), — це `OwnedByBravo` з `HeldByBravo`, а не «навмисно
  вимкнено». Health (`Get-ManagedServiceHealthIssues`) перейшов на неї без зміни набору й текстів
  проблем; змінився лише INFO-рядок журналу для служби, яку BRAVO тимчасово утримує в `Disabled`, і
  причина для служби, яку видалили між `Get-Service` і `Refresh()`: «не знайдена (службу видалено під час
  перевірки)» (раніше цей випадок обривав перевірку служб винятком).
  Служби поки нічого не запускає: автоматичне відновлення — наступні хвилі #314. Тести:
  `ServiceRecovery/Condition*` і `Health/ManagedServiceIssuesUnchangedUnderQuiescenceMarker`,
  `Health/ManagedServiceUsesCanonicalCondition`, `Health/ManagedServiceVanishedOrMarkerUnreadableIsHandled` у suite
  `ServiceQuiescence`.

- **Change: прибрано нагадування про застарілі оновлення Windows.**
  BRAVO_HEALTH у кожному прогоні писав WARNING «Останнє оновлення Windows встановлено … дн. тому»
  (або «Не вдалося визначити дату останнього оновлення Windows»), якщо останній hotfix старший за
  120 днів. Нагадування не впливало на результат і код завершення, але повторювалось щоразу в консолі
  та журналі Health. Виклик прибрано з Health, а функцію `Get-BRAVOWindowsPatchLevelRecommendation` —
  з модуля `BRAVO.Compatibility`. Перевірки платформи (ОС, build, рівень підтримки ОС, PowerShell,
  .NET) і нагадування про застарілий PowerShell лишились без змін. Перевірку
  `Compatibility/WindowsPatchLevelRecommendation` видалено, `Runtime/WindowsPatchLevelOnlyInHealth`
  замінено на `Runtime/NoWindowsPatchLevelReminder`.

- **Perf: сценарії оркестрації Maintenance і DataRestore у self-test виконуються в одному дочірньому процесі.**
  `Maintenance/OrchestrationRunsStepsInContractOrder` (47 сценаріїв) і
  `DataRestore/OrchestrationInPlaceRunsPhasesInContractOrder` (30 сценаріїв) раніше запускали окремий
  `powershell.exe` на кожен сценарій. Тепер `probe.ps1` отримує весь список і виконує кожен сценарій у
  власному дочірньому scope зі свіжим `Import-Module -Force`, власними `runtime.ps1` і `result.json`;
  глобальні змінні, створені сценарієм, прибираються перед наступним. Сценарій без `result.json`,
  як і раніше, дає `ProbeError` (fail-closed). Перевірки сценаріїв не змінились. Нові перевірки
  `Maintenance/OrchestrationScenariosShareOneChildProcess` і
  `DataRestore/OrchestrationScenariosShareOneChildProcess` підтверджують один PID на всі сценарії та
  відсутність витоку канарок (локальної й глобальної) між сценаріями. Production-код не змінено.
- **Fix: self-test: closure-и більше не гублять пізні змінні у великій області self-test (P2-selftest-scope).**
  `BRAVO_SELF_TEST.ps1` піднімає `$MaximumVariableCount` своєї області до 8192 (#163), а динамічний модуль,
  який створює `.GetNewClosure()`, лишається з глобальним лімітом (типово 4096) і мовчки обрізає копію
  змінних: найпізніші змінні області в closure ставали `$null` (так упав логер TraceArchive на CI у PR #374).
  23 тестові сайти (BazaSync 19, ConsoleUX 1, логери t006 у `BRAVO_SELF_TEST.ps1`) тепер будують closure
  у дочірньому scope, що отримує лише свої залежності: `& { param($Dep) { ... }.GetNewClosure() } $Dep`.
  Нова секція `Governance/SelfTestClosureScope`: структурний guard
  `Governance/SelfTestClosuresCreatedInNarrowScope` і характеризація на Windows PowerShell
  (`Governance/SelfTestClosureNarrowScopeSurvivesLargeCreatorScope`,
  `Governance/SelfTestClosureHazardReproducedOnHost`). Production-код не змінено.

- **Fix: Health: проблема локальної копії BAZA без поля `ExitCode` більше не валить Health з кодом 90 (#286).**
  Поле `ExitCode` є лише в двох robocopy-гілках `Get-BAZALocalSyncHealthIssues`; у решти семи (джерело
  не визначене/відсутнє/порожнє, локальну копію не знайдено, robocopy не знайдено, таймаут, виняток)
  його немає, а `Format-CompactLocalIssue` і журнальний рядок у `Invoke-BRAVOHealth` читали
  `.ExitCode` напряму: під `Set-StrictMode` це виняток ще до Operations-події та Slack/Discord-алерту,
  Health завершувався з кодом 90 замість 70. Обидва читачі тепер беруть поле через
  `Get-BRAVOHealthIssueField`. Текст для проблем з `ExitCode` не змінився; без нього компактний рядок
  не має суфікса `• robocopy:`, а журнал закінчується порожнім `код robocopy: `. Форма об'єктів
  проблем не змінена. Регресія: секція `Root/Health.LocalSyncIssueWithoutExitCode` у
  `BRAVO_SELF_TEST.ps1` (реальний producer і споживачі під StrictMode 2.0).

- **Fix: self-test з дефолтним `-ConfigPath` більше не читає `BRAVO.config` хоста як версійну фікстуру (D-1).**
  У `BRAVO_SELF_TEST.ps1` ознака дефолтного шляху тепер перевіряється раніше за наявність файлу: site-конфіг
  у install root мігрованого хосту не підміняє заморожену фікстуру (раніше це давало хибний FAIL
  `Notifications/PublicIPLookupEnabledByDefault`). Явний `-ConfigPath` працює як і раніше. Додано перевірки
  `Governance/SelfTestVersionFixtureIgnoresHostConfigWhenPathDefaulted` і
  `Governance/SelfTestVersionFixtureHonorsExplicitConfigPath`.
- **Fix: дефекти, знайдені ручною перевіркою runner-а Affected на Windows PowerShell 5.1 (B-4).**
  (1) Дочірня консоль `powershell.exe` (CreateNoWindow) пише в OEM-сторінці, а runner декодував вивід
  кодуванням консолі батька: кирилиця в рядках `child| ` губилась (і, ґ ставали `?`, за UTF-8 консолі
  батька - U+FFFD), разом із BOM і U+2028. Тепер тіло `-EncodedCommand` перемикає вивід дочірнього
  процесу на UTF-8 без BOM, а `Invoke-BRAVOAffectedChildProcess` читає stdout як UTF-8. stderr
  (CLIXML) Windows PowerShell 5.1 пише в OEM-сторінці і після перемикання, тому runner декодує його
  як OEM: без U+FFFD, але літери, яких в OEM-сторінці немає, у stderr лишаються `?`.
  Вердикт runner-а від дефекту не залежав: маркер - ASCII. (2) Перевірка
  `Scheduler/AclRuleAppliesToFilesAndFolders` ставить на тимчасовий каталог DACL без прав поточного
  користувача і в неелевованому прогоні не могла його видалити: секція падала, будь-який неелевований
  self-test (зокрема `-Suite`) завершувався з кодом 1, а в `%TEMP%` лишались `BRAVO_ACL_PROBE_*`. Тепер
  перед видаленням поточному користувачеві повертається FullControl через `.SetAccessControl()`
  (власник завжди має WRITE_DAC; `Set-Acl` у неелевованій сесії вимагав SeSecurityPrivilege);
  сама перевірка ACL-патерну не змінилась. Нові перевірки:
  `Framework/AffectedRunner.RealChildProcessPreservesText` (справжній дочірній `powershell.exe` на
  stub-скрипті), `Framework/AffectedRunner.RealChildScenarioRunsOnCi`,
  `Scheduler/AclProbeCleanupRemovesProtectedTree`.
- **Feat: runner Affected `ci/Invoke-BRAVOAffectedSelfTest.ps1` (VAL-05, PR3 з трьох).**
  Нова бібліотека `ci/BRAVOAffectedSelfTest.ps1` (`Invoke-BRAVOAffectedSelfTest` з ін'єкціями
  `-GitInvoker` і `-SelfTestInvoker`) і тонкий CLI `ci/Invoke-BRAVOAffectedSelfTest.ps1 -BaseRef <ref>`.
  Ланцюг: збирач шляхів (`Get-BRAVOChangedPathSet`) -> супутник маніфесту -> план за картою шляхів ->
  для класів V1/V2 дочірній `powershell.exe` з вибірковим `-Suite` -> розбір маркера -> машинний рядок
  `AFFECTED RESULT: <КОД>`. Клас V3 (зокрема будь-який невідомий шлях і змішаний набір відомих та невідомих)
  **нічого не запускає**: runner друкує вимоги (Full канонічною командою, посилання на `RELEASE_POLICY.md`
  §13.3, умовні gate-и, зокрема Config parity за рішенням `Test-BRAVOConfigParityRelevantPath`, незалежне
  рев'ю, невідомі шляхи з причинами) і завершується з `ESCALATED-V3` та кодом 1. Код 0 лише за коду 0
  дочірнього прогону, рівно одного рядка `SELF-TEST PARTIAL: <очікуваний перелік>` і жодного іншого рядка з
  маркером Self-Test (маркер — рядок, що після пробілів починається з `SELF-TEST` у будь-якому регістрі);
  інакше `CHILD-FAILED` чи `MARKER-MISMATCH`; непередбачений виняток CLI — `RUNNER-FAILED`. Будь-який статус збирача (`BASE-MISSING`,
  `BASE-INVALID`, `BASE-EQUALS-HEAD`, `EMPTY-DIFF`, `GIT-MISSING`, `GIT-FAILED`, `NOT-A-REPOSITORY`,
  `ROOT-MISMATCH`, `SHALLOW-REPOSITORY`, `NO-MERGE-BASE`) проходить без змін, план не обчислюється, дочірній
  процес не запускається. Рядки дочірнього процесу друкуються з префіксом `child| `, маркери Self-Test -
  лише розібраними (`AFFECTED CHILD MARKER: ...`), керувальні символи в шляхах і рядках екранувалися
  (`\uXXXX`), тож жоден рядок runner-а не починається з `SELF-TEST`; мітка класу - «мінімальний клас за картою
  шляхів», нагадування про класифікацію PR друкується для кожного класу, фрази «Full not required» немає;
  план ніколи не є acceptance. Команда дочірнього процесу: `-NoLogo -NoProfile -NonInteractive
  -ExecutionPolicy Bypass -EncodedCommand` з тілом `& '<шлях>' -NoPause -Suite @('A','B'); exit
  $LASTEXITCODE` (не `-File`: кома в списку suite; порожній `-Suite` не будується). Нової таблиці
  exit-кодів немає: лише `0` або `1`, `modules/BRAVO.ExitCodes` не змінено. Це локальний інструмент
  розробника: `ci.yml` не змінено, required check `BRAVO_SELF_TEST.ps1` лишається повним (підключення -
  окреме рішення VAL-10).
  Нова корінна секція `Tail/Framework.AffectedRunner` (після `Tail/Framework.AffectedChangedPath`):
  `Framework/AffectedRunner.*` - V2 із дочірнім прогоном, V3 без дочірнього процесу, документи V1,
  `CHILD-FAILED` і `MARKER-MISMATCH`, префікс `child| `, екранування керувальних символів, `HEAD`/`DIRTY`,
  мітка класу, наскрізна передача статусів збирача, gate Config parity від канонічної функції, вимоги V3,
  fail-closed контракт `-SelfTestInvoker`, незмінність `$script:BRAVOSelfTestSelectedSuite`, round-trip
  `EncodedCommand`, статичні guard-и (без `2>&1`, `-File`, порожнього `-Suite`, літералів маркера повного
  прогону, PowerShell 7-вузлів; BOM і CRLF; CLI лише з `exit 0`/`exit 1`). Сценарії на справжньому
  git-репозиторії виконуються лише в git-робочій копії (є `.git` і git); у розгорнутому пакеті без `.git`
  вони пропускаються з інформаційним рядком, без `[НЕДОСТУПНО]`, а `RealScenariosRunOnCi` не дає покриттю
  зникнути на GitHub Actions. У `ci/Test-BRAVOForbiddenPattern.ps1` додано обґрунтований виняток
  `ExecutionPolicy Bypass` для нового runner-а (дочірній self-test, як і для фрагментів self-test).
  README доповнено підрозділом про Affected (Affected не є acceptance), у
  `docs/design/BRAVO_VALIDATION_ARCHITECTURE.md` (VAL-05) оновлено формулювання про виконуваний інтерфейс.
  Збирач, мапа, план, `config-parity.yml` і `ci.yml` не змінені. Справжній прогін на Windows PowerShell 5.1
  - окрема ручна evidence (передумова acceptance PR3). Регенеровано `RUNTIME_MANIFEST.json`.
- **Feat: git-збирач змінених шляхів `ci/BRAVOChangedPath.ps1` для режиму Affected (VAL-05, PR2 з трьох).**
  Нові функції `Invoke-BRAVOGitCommand` і `Get-BRAVOChangedPathSet` — єдиний власник git-diff для
  Affected. Збирач порівнює merge-base(`BaseRef`, `HEAD`) з робочим деревом: tracked-зміни (staged і
  unstaged), untracked-файли без gitignored, видалення окремо (`DeletedPath`, також у `ChangedPath`),
  rename — обидва шляхи (`--no-renames`). Шляхи повертаються дослівно, без обрізання, без дублів, у
  порядку Ordinal; супутні тексти `RUNTIME_MANIFEST.json` беруться з merge-base (`git show`) і з диска.
  Результат: `Status`, `BaseSha`, `HeadSha`, `MergeBaseSha`, `Dirty`, `ChangedPath`, `DeletedPath`,
  `RuntimeManifestBaseText`, `RuntimeManifestCurrentText`, `FailedCommand`, `ExitCode`, `Message`.
  Статуси: `Ok`, `BASE-MISSING`, `BASE-INVALID`, `BASE-EQUALS-HEAD`, `EMPTY-DIFF`, `GIT-MISSING`,
  `GIT-FAILED`, `NOT-A-REPOSITORY`, `ROOT-MISMATCH`, `SHALLOW-REPOSITORY`, `NO-MERGE-BASE`.
  Головний інваріант fail closed: ненульовий код git, виняток запуску, непарна кількість NUL-токенів чи
  невірна форма виводу (включно зі збоєм `git status`) дають `GIT-FAILED` і порожній `ChangedPath`, а не
  `EMPTY-DIFF`. Для помилки dubious ownership статус лишається `NOT-A-REPOSITORY`, а `Message` містить
  підказку `safe.directory`. `BaseRef` перевіряється за allowlist до першого виклику git; порожній
  `BaseRef` не викликає git взагалі. Запуск — `System.Diagnostics.Process` (абсолютний шлях git,
  `GIT_TERMINAL_PROMPT=0`, `GIT_OPTIONAL_LOCKS=0`, stdout і stderr розділені, UTF-8 без BOM), сумісний
  з Windows PowerShell 5.1. Це лише бібліотека: runner і CLI (PR3), мапа, план, `config-parity.yml`,
  `ci.yml` і коди завершення не змінені.
  Нова корінна секція `Tail/Framework.AffectedChangedPath` (після `Tail/Framework.AffectedPlan`):
  `Framework/AffectedChangedPath.*` — контракт викликів git, збої та винятки запуску, stderr із кодом 0,
  `GIT-MISSING`, shallow, `ROOT-MISMATCH`, `NO-MERGE-BASE`, `NOT-A-REPOSITORY` і підказка `safe.directory`,
  дедуплікація й порядок Ordinal, `D` у обох наборах, тексти маніфесту, `BASE-EQUALS-HEAD`/`EMPTY-DIFF`,
  а також сценарії на тимчасових репозиторіях (added/modified/deleted/renamed, пробіли, кирилиця за
  `core.quotepath=true`, gitignored, merge-base, orphan-гілка, каталог без git) і статичний guard
  файлу (без `2>&1`, обрізання, PowerShell 7-синтаксису, копії мапи чи шаблонів config-parity; BOM і CRLF).
  Сценарії на реальному git-репозиторії виконуються лише в git-робочій копії (є `.git` і git); у розгорнутому пакеті без `.git` вони пропускаються з інформаційним рядком, без `[НЕДОСТУПНО]`, а `RealScenariosRunOnCi` не дає покриттю зникнути на GitHub Actions. Регенеровано `RUNTIME_MANIFEST.json`.
  Не перевірено локально: у середовищі немає Windows PowerShell; канонічний повний прогін
  `.\BRAVO_SELF_TEST.ps1 -NoPause` виконується в Windows CI.

- **Feat: мапа «змінений шлях -> suite» і консервативний план Affected винесені у `selftest/BRAVOSelfTestSuiteMap.ps1` (VAL-05, PR1 з трьох).**
  Каталог `-Suite` (дослівно), `Get-BRAVOSelfTestSuiteForChangedPath` і нові чисті функції
  `Get-BRAVOSelfTestAffectedPlan`, `Test-BRAVOSelfTestRuntimeManifestCompanion`,
  `Get-BRAVOSelfTestLeafModuleTable` (порожня на цій базі), `Get-BRAVOSelfTestConsumedDocumentTable`
  живуть в одному файлі, який `BRAVO_SELF_TEST.ps1` dot-source-ить після перевірки цілісності
  `RUNTIME_MANIFEST.json` і до розбору `-Suite`; ім'я файлу не збігається з
  `BRAVO_SELF_TEST.<Ім'я>.ps1`, тож він не є фрагментом. Поведінка `-Suite`, маркери, коди завершення і
  `ci.yml` не змінені; виконуваного режиму Affected (git-збирач, runner) ще немає — це PR2/PR3.
  План повертає клас лише V1/V2/V3 (V0 не видається ніколи), мітку «мінімальний клас за картою
  шляхів» і `IsAcceptanceEvidence = $false`; невідомий чи змішаний набір шляхів дає V3 і порожній
  `Suite`; Governance входить до union нижче V3; union упорядковано за каталогом. Супутній
  `RUNTIME_MANIFEST.json`, уся дельта `files` якого (навіть порожня) лежить у змінених шляхах,
  не підвищує клас до V3, але дає щонайменше V2; інакше — V3. Документи з таблиці споживаних (`README.md`, `CHANGELOG.md`, `OPERATIONS.md` тощо) мають V1,
  будь-який інший `*.md` — V3.
  Мапа посилена (поведінка підказки змінилась свідомо): шлях більше не обрізається (`Trim`), абсолютні
  шляхи, сегменти `..`, `.` чи порожні й двійники префікса (`xselftest\...`) дають порожній результат,
  модуль береться повним сегментом каталогу з явної таблиці (`BRAVO.Archive.Legacy` більше не Archive),
  а голий `modules\BRAVO.DiskSpace` без роздільника не відображається. Відповідно оновлено тести
  `Framework/ChangedPathMap.FragmentsMapExactlyAndOnlyToThemselves`, `.ModuleTableIsPinned`,
  `.ModulePrefixDoesNotLeak`; `.CurrentLooseMatchingIsRecorded` перейменовано на
  `.RulesAreAnchoredAtPathStart`; додано `.InvalidPathFormsMapToNothing`. Проби `-Suite` беруть
  присвоєння каталогу з AST файлу мапи.
  Нова корінна секція `Tail/Framework.AffectedPlan` (після `Tail/Framework.SuiteSelectionContract`):
  `Framework/AffectedPlan.*` — рядки матриці B (1-6, 3a-3e, 9a, 11-12, 19-26, 20a-20e, 29-36, 45-47),
  статичні guard-и (файл мапи чистий і володіє лише каталогом, не містить V0, має BOM і CRLF, підключений
  коренем у правильному місці; AST-guard вхідних ребер leaf-модулів зі синтетичним негативним
  контролем, покриття споживачів, залежні suite з каталогу, наявність документів), суворість типів
  (`IsCompanion` лише булевий `true`, `schemaVersion` 1 і `"1"` різні, не-ASCII назви → V3) і перевірка,
  що мапа не містить копії шаблонів config-parity. Gate Config parity план не обчислює: її
  рішення приймає runner (PR3) через канонічний `ci/Test-BRAVOConfigParityRelevantPath.ps1`.
  Не перевірено локально: у середовищі немає Windows PowerShell; канонічний повний прогін
  `.\BRAVO_SELF_TEST.ps1 -NoPause` виконується в Windows CI.

- **Fix: реальний `-Suite X` більше не завершується `SELF-TEST FAILED`; контракт `-Suite` і мапа
  «змінений файл -> suite» закріплені тестами (VAL-04a, VAL-02a).**
  Три Framework-перевірки стану ПОВНОГО прогону (`Framework/FullCanonicalRunIsDefault`,
  `Framework/FullRunEnablesEverySuite`, `Framework/SuiteSelectionProbeRestoresState`) були
  безумовними, тож у `-Suite X` давали `[FAIL]`: успішний вибірковий прогін (код 0 і
  `SELF-TEST PARTIAL`) був недосяжним. Тепер перші дві стоять у тілі
  `if (-not $suiteRequested)`, де прапорець обчислено з параметра `$Suite` тим самим
  фільтром порожніх елементів, що й нормалізація `-Suite` (а не зі стану вибору: gate на
  самому вибору був би тавтологією і пропускав би перевірки, коли вибір виставлено без
  `-Suite`), а `SuiteSelectionProbeRestoresState`
  лишається безумовною і порівнює вибір з тим, що був до проби
  (`[object]::ReferenceEquals`), тож вірна в обох режимах і не стає тавтологією; сама проба
  предиката теж безумовна. У повному прогоні набір перевірок не змінився. Формулу коду завершення, маркери
  `SELF-TEST PASSED`/`PARTIAL`/`FAILED`, `ci.yml` і саму мапу шляхів не змінено.
  Нова корінна секція `Tail/Framework.SuiteSelectionContract` (між
  `Tail/Framework.SelectiveSuitesHaveNoCrossSuiteDependency` і `Tail/Framework.SectionIsolation`):
  `Framework/SuiteSelectionContract.FullOnlyAssertionsAreGatedOnFullRun` (AST),
  `.ParamDeclaration`, `.CatalogShapeIsDeterministic`, `.CatalogEntriesHaveFragmentFiles`,
  `.AbsentOrEmptyMeansFull`, `.SingleSuiteSelected`, `.MultiSuiteKeepsRequestOrder`,
  `.DuplicatesAndCaseCollapse`, `.UnknownSuiteThrowsExactMessage`,
  `.UnknownSuiteListsOnlyUnknownAndNeverPartiallySelects`, `.NonSelectableNamesAreUnknown`,
  `.UnknownThrowIsUncaughtTopLevel`, `.UnknownSuiteExitsNonZeroUnderFile`,
  `.FileInvocationCommaFormNeverSilentlyMisselects`, `.SelectiveSummaryTextIsPinned`,
  `.ExitCodeIndependentOfSelectionMode`, `.RootGuardsAreNeverSuiteGated`. Розбір `-Suite`
  перевіряється кодом, витягнутим з реального файлу, у дочірніх процесах (один процес на багато
  входів і два запуски через `-File`); тимчасові файли прибираються у `finally`.
  `Framework/SectionIsolation.SelectiveCleanRunPrintsPartialNotPassed` (новий сценарій
  `SelectivePass`) доводить код 0 і `SELF-TEST PARTIAL`, але не `SELF-TEST PASSED`.
  Мапу закріплено групою `Framework/ChangedPathMap.*` з точним порівнянням замість
  `-contains`: `.FragmentsMapExactlyAndOnlyToThemselves`, `.FragmentsOutsideCatalogMapToNothing`,
  `.ModuleTableIsPinned`, `.ModulePrefixDoesNotLeak`, `.NonCodeAndInfraPathsMapToNothing`,
  `.EmptyAndNullInputNeverReturnsSuite`, `.ResultShapeNeedsArrayWrapping`,
  `.NeverReturnsMoreThanOneSuiteOrUnknownName`, `.CurrentLooseMatchingIsRecorded`. Для `-File ...
  -Suite 'Paths,Archive'` і для `$null` у мапі допустимі два результати, закодовані як «одне з двох».
  Не перевірено локально: у середовищі немає Windows PowerShell; канонічний повний прогін і
  ручний `powershell.exe -NoProfile -File .\BRAVO_SELF_TEST.ps1 -NoPause -Suite Paths`
  (очікується код 0 і `SELF-TEST PARTIAL: Paths`) виконуються в Windows CI.

- **Fix: retention не видаляє резервну копію з невідомим часом запуску чи невідомим статусом (латентні L1/L2).**
  У `Remove-BRAVOExpiredBackupGenerations` явний `"startedAt": null` перетворювався на
  `0001-01-01` (`[datetime]$null`), через що така копія вважалась найстарішою: невдала
  видалялась у першому ж прогоні, а ціла COMPLETE випадала з N захищених і видалялась як
  прострочена. Нерозбірливий `startedAt` підміняв час `LastWriteTime` файлу manifest-а, який
  міг дозволити видалення. Крім того, будь-який наявний статус, окрім COMPLETE (порожній,
  `RUNNING`, значення від майбутньої версії), потрапляв у гілку `failedArchiveRetentionDays`.
  Тепер запис із відсутнім, `null`, порожнім чи нерозбірливим `startedAt` (`TimeKnown=$false`)
  не видаляється жодною гілкою, не бере участі у виборі N захищених і дає WARNING з
  номером generation; `LastWriteTime` видалення не дозволяє. Гілка невдалих застосовується
  лише до статусів `FAILED` і `INCOMPLETE` (без урахування регістру); інший не-COMPLETE
  статус зберігається з WARNING. Поведінку COMPLETE, повідомлення наявних логів і
  підсумковий аудит не змінено. Нові перевірки (під `Set-StrictMode -Version 2.0`):
  `BackupConsistency/CompleteWithNullStartedAtIsNeverDeletedAndWarns`,
  `BackupConsistency/FailedWithNullStartedAtIsNeverDeletedAndWarns`,
  `BackupConsistency/UnparseableStartedAtIsNotDeletedByFileTime`,
  `BackupConsistency/RunningStatusOlderThanFailedRetentionIsKeptAndWarns`,
  `BackupConsistency/EmptyStatusIsKeptAndWarns`,
  `BackupConsistency/KnownFailedAndIncompleteStatusesStillExpire`,
  `BackupConsistency/NullStartedAtCompleteDoesNotDisplaceProtectedGeneration`,
  `BackupConsistency/EpochStartedAtStillExpiresByAge`,
  `BackupConsistency/ConvertToJsonStartedAtRoundTripStillExpiresByAge`,
  `BackupConsistency/ZeroDateStartedAtIsUnknownInAnyTimeZone`. Час у форматі
  `\/Date(ms)\/` (як його пише `ConvertTo-Json` Windows PowerShell 5.1) і рядок
  `/Date(ms)/` розбираються як відомий час, тож наявні manifest-и обробляються як раніше.
  UTC-час переводиться в локальний перед порівнянням з межею зберігання. Дата 0001-01-01
  (незаданий `[datetime]`) у будь-якому часовому поясі вважається невідомим часом.

- **Fix: очікувані помилки змодельованих сценаріїв self-test більше не червоні.**
  Сценарії на кшталт `Maintenance/M3-MaintenanceTargetInsufficientBlocks` проганяють
  справжній `Write-Log`, і очікувані в них ERROR/WARNING («ПОМИЛКА: Недостатньо вільного
  місця…», `BelowHealthFloorNoFreeSpaceRequirement`, `MaintenanceTargetUndetermined`)
  друкувались червоним/жовтим одразу після `[PASS]`, тож успішний прогін виглядав як збій.
  `BRAVO_SELF_TEST.ps1` на час прогону виставляє `BRAVO_SELFTEST_SIMULATED_OUTPUT=1` і
  відновлює попереднє значення у зовнішньому `finally`; під цією змінною
  `Write-BRAVOConsoleDetail` (BRAVO.Console) друкує Red/Yellow деталі кольором DarkGray.
  Вердикт self-test (`[FAIL]`, `SELF-TEST FAILED`) друкується напряму і лишається червоним;
  production-консоль без змінної не змінюється. Нові перевірки:
  `ConsoleUX/34-SelfTestSimulatedErrorsNotRed`,
  `ConsoleUX/35-SelfTestSetsAndRestoresSimulatedOutputFlag`.

- **Fix: перевищення порогу діапазонів ID більше не ховає решту перевірок Maintenance у сповіщенні.**
  Коли `Test-RangeIdUsage` фіксував перевищення порогу (`range_id_log.json`), запис потрапляв у
  `CriticalErrorsList`, і `Send-FinalReport` будував фінальне сповіщення ЛИШЕ з цього списку:
  статуси реставрації, `.md`, trace, очистки, вільного місця, проблемні етапи ("Також потребує
  уваги") і попередження з `NotificationAlertQueue` до оператора не доходили, хоча самі перевірки
  виконувались. Тепер блок "Виконано:" будує окремий helper
  `Get-BRAVOMaintenanceFinalReportCheckLines`, і він додається в КОЖНУ гілку фінального звіту:
  критична гілка містить записи `CriticalErrorsList`, попередження з черги і статуси етапів;
  гілка черги попереджень — попередження і статуси етапів. Збій побудови блоку статусів лише
  логується (`Get-BRAVOMaintenanceFinalReportCheckLinesSafe`) і не забирає саме сповіщення про
  проблему. Нові перевірки: `Maintenance/RangeIdAlertKeepsOtherChecksInFinalReport`,
  `Maintenance/AlertQueueFinalReportIncludesCheckStatuses`,
  `Maintenance/FinalReportCheckLinesFailureKeepsAlert`.

- **Fix: Maintenance не зупиняє службу, запущену після знімка стану, без ownership-маркера й наміру перезапуску (#360, #287).**
  Знімок `$serviceWasRunning` знімався один раз на початку, а фаза зупинки діє за фактичним
  станом. Служба, яку SCM autostart, recovery action чи оператор запустив між знімком і
  зупинкою, зупинялася поза ownership-маркером і утриманням від автостарту. У не-restore прогоні
  крок `[3/8]` друкувався як SKIPPED, після обслуговування служба лишалася зупиненою, а після
  аварійного переривання її не піднімав і Health-watchdog. Тепер безпосередньо перед зупинкою
  Maintenance перечитує фактичний стан увімкнених керованих служб: активна служба потрапляє в
  ownership-маркер, але намір її перезапуску записується лише тоді, коли свіжий стан у фазі
  зупинки підтверджує, що Maintenance справді її зупиняє (служба, яка встигла зупинитися сама,
  після обслуговування не запускається; якщо вона зупинилася вже після запису наміру, але до
  `Stop-Service` — напр. невдалий старт зі `StartPending` чи зупинка іншим актором, коли служба
  вже у `StopPending`, — намір знімається й з маркера; службі у `StopPending`
  `Invoke-ServiceStateChange` не надсилає `Stop-Service`, а лише чекає `Stopped`; відхилений
  `Stop-Service` теж не вважається зупинкою Maintenance). Канонічний намір перезапуску: служба працювала
  (Running/StartPending) на старті **або в момент її зупинки**, або намір успадковано (#349). Кожну зупинку пропускає `Confirm-BRAVOMaintenanceServiceStopContract`:
  утримувана служба без наміру, яка зараз активна, отримує намір у маркері ДО зупинки (так само
  перед повторною зупинкою бар'єром перед before-архівом; якщо намір не вдалося записати, бар'єр
  службу не зупиняє, а реставрацію скасовано fail-closed). Служба поза маркером, запущена вже
  після його запису в не-restore прогоні, не зупиняється (WARNING). exchangAPI зупиняється за
  свіжим, а не закешованим на старті станом; збій читання цього стану — критична помилка кроку
  `[3/8]`, а не «службу вже зупинено». Крок `[3/8]` звітує SKIPPED лише тоді, коли
  жодної зупинки не пробували й нових попереджень чи помилок немає (раніше служба, яку
  запустили вже після повторного читання стану, зупинялась під SKIPPED). #287: BRAVO і exchangAPI зупиняються й у стані
  `StartPending`; `Invoke-ServiceStateChange` спершу чекає завершення старту
  (`Wait-BRAVOServiceStartPendingSettled`: SCM відхиляє stop службі у `StartPending`). Перед
  before-архівом утримувану службу, запущену після зупинки, Maintenance зупиняє сама тією самою
  операцією (контракт маркера, потім `Invoke-ServiceStateChange` з окремим таймаутом для кожної
  служби); бар'єр `Confirm-BRAVOServicesQuiesced` лишається останньою перевіркою і служби вже
  не зупиняє (перезастосовує лише утримання `Disabled`): службу, запущену вже після його плану,
  він не зупиняє поза контрактом маркера, а реставрацію скасовано fail-closed. Таку повторну
  зупинку видно у звіті кроків окремим результатом WARN «Повторна зупинка служб перед
  архівацією» (консоль, підсумок, фінальне сповіщення) — навіть коли `[3/8]` звітував SKIPPED. Реставрація й
  обробка trace не виконуються над службою в перехідному стані (лише `Stopped` або `Paused`),
  а стан BRAVO перечитується безпосередньо перед ротацією trace. Призупинена (`Paused`) служба
  (а також `PausePending`/`ContinuePending`) не зупиняється й не запускається — і на старті, і коли її призупинили вже після знімка (BRAVO
  Web раніше зупинялася й лишалася зупиненою); якщо в неї був намір перезапуску, його знято й з
  маркера, тож Health-watchdog після аварійного переривання її не запустить; у restore-прогоні така утримувана служба
  скасовує реставрацію fail-closed ДО архіву. Служба, зупинена і на старті, і перед зупинкою, як
  і раніше не запускається; `Disabled` (оператор) не чіпається; boot-recovery без змін. Нові
  сценарії оркестрації:
  `Maintenance/LifecycleEveryStopHasRestartContract` (перевіряє всі сценарії),
  `Maintenance/LifecycleLateStartBeforeStopIsOwnedAndRestarted`,
  `Maintenance/LifecycleLateStartIntentRecordedOnlyAtStop`,
  `Maintenance/LifecycleIntentRevokedWhenServiceStopsByItself`,
  `Maintenance/LifecycleStartPendingIsStoppedAndRestarted`,
  `Maintenance/LifecycleLateStartRestartedAfterStepThrows`,
  `Maintenance/LifecycleOperatorDisabledServiceNeverTouched`,
  `Maintenance/LifecycleServiceStartedAfterContractIsNotStopped`,
  `Maintenance/LifecycleRestoreLateStartGetsRestartIntentBeforeStop`,
  `Maintenance/LifecycleIntentWriteFailureNeverStopsService`,
  `Maintenance/LifecycleStuckStartPendingGetsNoTraceProcessing`,
  `Maintenance/LifecycleBootRecoveryHoldsAllManagedWithRestart`,
  `Maintenance/LifecyclePreArchiveBarrierWaitsOutStartPending`,
  `Maintenance/LifecyclePreArchiveBarrierStopIsReported`,
  `Maintenance/LifecycleFinalBarrierNeverStopsOutsideContract`,
  `Maintenance/LifecycleUnreadableServiceStateIsNotStopped`,
  `Maintenance/LifecyclePendingPauseIsNotRestarted`,
  `Maintenance/LifecycleStopStepNotSkippedAfterActualStop`,
  `Maintenance/LifecycleStopStepFailureNotHiddenBySkipped`,
  `Maintenance/LifecyclePausedServiceStateIsPreserved`,
  `Maintenance/LifecycleTraceRotationRechecksBravoState`.

- **Fix: недосяжний UNC більше не обриває DataRestore і self-test ("The network path was not found").**
  На доменному сервері з Windows PowerShell 5.1 `Test-Path` по недосяжному UNC-хосту
  піднімає помилку провайдера замість `$false`; під `$ErrorActionPreference = 'Stop'`
  self-test DataRestore обривався з `[FAIL] Fatal`, а відновлення на тимчасово недоступну
  ціль давало некатегоризований виняток. Попередній фікс (`-ErrorAction SilentlyContinue` у
  write-probe) термінальну помилку не гарантовано гасить і покривав лише один виклик. Додано
  helper `Get-BRAVODataRestorePathProbe` (`-ErrorAction Stop` + try/catch -> `Exists`/`Error`):
  "шляху немає" і "існування не вдалося визначити" (провайдер підняв помилку) — різні стани.
  Перевірка reparse-предків цілі теж іде з `-ErrorAction Stop`, тож помилка провайдера там
  відхиляє ціль, а не стає "предка немає". Через нього йдуть перевірка
  `-TargetPath` і цілі компонента в `Get-BRAVODataRestorePlan` (недоступність -> класифікована
  відмова плану, а не "відсутня ціль"), write-probe free-space preflight (недоступна ціль ->
  проблема "ціль недоступна для перевірки", помилка перевірки probe-файлу перед прибиранням ->
  проблема preflight), а також повторні перевірки під час відновлення: out-of-place корінь і
  ціль компонента перед створенням (`RestoreFailed`, код 43, з тим самим формулюванням, що в
  плані). Out-of-place не зупиняє служб; для InPlace помилка провайдера після утримання служб
  проходить звичайний шлях відмови компонента, і finally повертає типи запуску та запускає
  служби за наміром. Self-test імітує поведінку провайдера заглушкою `Test-Path` у script-scope
  self-test-модуля або в дочірньому процесі проби (без мережі й DNS), заглушка прибирається у
  finally. Нові перевірки: `DataRestore/PathProbeSeparatesMissingFromUndeterminable`,
  `DataRestore/PlanClassifiesUnreachableUncTarget`,
  `DataRestore/PlanComponentTargetUndeterminableFailsClosed`,
  `DataRestore/FreeSpaceCleanupProbeErrorIsClassified`,
  `DataRestore/OrchestrationOutOfPlaceUnreachableTargetIsClassified`,
  `DataRestore/OrchestrationOutOfPlaceUnreachableComponentTargetIsClassified`,
  `DataRestore/StartModeRestoredWhenProviderErrorAfterQuiescence`; посилено
  `DataRestore/UnreachableUncTargetIsClassifiedNotFatal` і
  `DataRestore/WriteProbeWalkUpSuppressesPathProviderErrors`.

- **Fix: Maintenance не зупиняє службу без утримання від автостарту, коли її тип запуску неможливо зняти (#349).**
  `New-BRAVOServiceStartTypeSnapshot` мовчки пропускає службу з нечитаним ($null) або `Other` типом
  запуску (а `Disabled` пропускає свідомо), а Maintenance не порівнював знімок зі службами, які
  зупиняє, — така служба зупинялась без утримання й могла перезапуститись посеред
  обслуговування/реставрації. Тепер нова `Get-BRAVOMaintenanceUnrestorableServiceNames` (той самий
  інваріант, що в DataRestore, #345) після знімка шукає зупинювані служби поза знімком, чий реєстровий
  тип не `Disabled`; кожна така служба логується як ERROR і додається в `startModeSuppressionFailures`
  (та сама fail-closed політика: реставрація моделі before-archive/bravocmd скасовується через
  `Confirm-BRAVOServicesQuiesced`, решта обслуговування триває). Службу, вимкнену оператором
  (`Disabled`), не чіпаємо. Додано self-test `ServiceQuiescence/Maintenance*` (Other, нечитаний
  тип і збій читання реєстру) і поведінкові сценарії справжньої оркестрації Maintenance
  `Maintenance/StartMode*`: Other, нечитаний тип і збій читання реєстру скасовують реставрацію
  ДО архіву перед реставрацією й bravocmd (ERROR у журналі, служби підняті у finally), а
  Automatic/AutomaticDelayed/Manual і `Disabled` оператором доходять до архіву. Коли заплановано
  реставрацію, утримується й перевіряється КОЖНА увімкнена керована служба, а не лише ті, що
  працювали на старті (зупинка діє за фактичним станом; та сама модель, що в DataRestore), але
  у finally перезапускаються лише ті, що працювали (`Maintenance/StartModeInitiallyStopped*`).
  Намір перезапуску з маркера аварійно перерваного прогону (мертвий власник, без
  `restartSuppressed`) успадковується, як у DataRestore (#333): інакше новий маркер перезаписав би
  його з `RestartIntent = false`, і зупинені тим прогоном служби лишились би зупиненими
  (`Maintenance/StartModeOrphanRestartIntentSurvivesMarkerRewrite`).

- **Fix: на Windows Server 2012/2012 R2 заплановані завдання завершувались з кодом 1 без логу.**
  Runtime перемикав кодову сторінку консолі на UTF-8 (65001); у консолі SYSTEM (сесія 0) на
  Windows до 10 після цього перший `Write-Host` з кирилицею падав з Win32 `0x1F`, тож
  ARCHIV/HEALTH/MAINTENANCE гинули до відкриття журналу. `Test-BRAVOConsoleCodePageChangeSafe`
  (BRAVO.Compatibility) на Windows < 10 у неінтерактивній сесії кодову сторінку консолі не
  змінює; Windows 10+ та інтерактивні запуски — без змін. `$OutputEncoding` (кодування для
  зовнішніх процесів) і UTF-8-логи не змінюються; лише в цьому випадку консоль лишається на OEM-сторінці, тож нативний вивід, захоплений без явного `StandardOutputEncoding`, декодується за OEM. Перенесено з `5.2.5-rc.3`. Нові перевірки:
  `ConsoleUX/31-LegacySystemConsoleKeepsCodePage` (поведінкова матриця Server 2012 / 2012 R2 /
  Windows 10 / 11 x інтерактивна чи неінтерактивна сесія x кодова сторінка через
  `Initialize-BRAVOConsoleEncoding` з тестовими параметрами `-OSVersion`, `-UserInteractive`,
  `-SetConsoleOutputEncoding`) і `ConsoleUX/33-NoUnguardedConsoleCodePageSwitch` (жоден інший
  production-скрипт не перемикає `[Console]::OutputEncoding` напряму).

- **Fix: ізоляція suite self-test бачить Private-записи й тримає незмінний знімок функцій (#350).**
  Знімок і відновлення читали alias/function script- і global-області з області функції
  фреймворку, звідки записи з опцією `Private` у батьківських областях невидимі: такий запис
  фіксувався як відсутній, і його заміна чи видалення suite-ом не відновлювались. Тепер стан
  читається, знімається й відновлюється прямо в таблиці потрібної області
  (`Get-BRAVOSelfTestSessionScopeAccess`, `Get-/Remove-BRAVOSelfTestScopedCommandItem`;
  відсутній член рушія — виняток, а не тихе неповне читання), Options (`Private`,
  `ReadOnly` тощо) повертаються на відновлений запис. Знімок функцій більше не зберігає живі
  `FunctionInfo` (перевизначення наявної функції змінює той самий об'єкт на місці, і
  «знімок» віддавав би заглушку): на вході в suite матеріалізуються ім'я -> `ScriptBlock` та
  ім'я -> `Options` глобальних функцій. Нові перевірки `Framework/SuiteIsolation.*`:
  Private-функція й Private-аліас (заміна, видалення; script- і global-область), матриця
  наявна/видалена/нова функція та аліас, голий `New-Module`, dot-source suite-фрагмента,
  runtime-модуль над Private-функцією, відновлення після винятку suite, незмінність знімка
  функцій і поведінкова перевірка резолюції `Get-Service`, `Start-Service`, `Stop-Service`,
  `Get-Process`, `Stop-Process`, `Start-Sleep`, `Invoke-WebRequest`, `Get-CimInstance`,
  `Get-WmiObject`, `Start-Process` після Private-заглушок. Production-код не змінено.

- **Fix: self-test `TraceArchive/GraceCompletionExpiry*` не залежить від швидкості runner-а (#338).**
  Fixture виставляв `LastWriteTime` джерела за 2 с до grace-межі й перетинав межу реальним
  `Start-Sleep`; на повільному runner-і джерело вже було за межею на кроці-передумові, видалялось,
  `state.json` не створювався, а вторинний `Get-Content` обривав секцію TraceArchive. Тепер
  fixture лежить за 1 годину ПІД межею, а межа перетинається зсувом керованого годинника
  (тимчасова підміна `Get-Date` у модулі на час кроку: без параметрів — реальний час + зсув 0/+2 год,
  з параметрами — штатний), без очікування. Читання `state.json` захищене `Test-Path`, тож збій
  перевірки дає чисте `[FAIL]`, а не виняток секції. Production-код і маніфест не змінено.

- **Fix: заглушки вбудованих команд self-test не витікають між suite (#337).**
  `New-BRAVOSelfTestRuntimeModule` (голий `New-Module`) матеріалізує функції-заглушки
  (`Get-Service`, `Start-Service`, `Stop-Service`, `Get-Process`, `Stop-Process`,
  `Invoke-WebRequest`, `Start-Sleep`, `Get-CimInstance` тощо) у глобальній сесії, а
  прибиралися вони лише наприкінці прогону, тож змінювали семантику наступних suite
  (витік `Start-Sleep` уже ламав TraceArchive). Тепер єдиний життєвий цикл: на вході в
  кожну секцію `Suite/*` `Enter-BRAVOSelfTestSection` знімає знімок резолюції
  спостережуваних вбудованих команд і межу реєстру runtime-модулів, а
  `Complete-BRAVOSelfTestSection` (у `finally`, тобто й після перерваного suite) через
  `Restore-BRAVOSelfTestSuiteIsolation` прибирає модулі цього suite, знімає затінюючі
  global function/alias (у т.ч. від голого `New-Module`), повертає початкові функції та
  перевіряє результат; залишкове відхилення — `[FAIL] Framework/SuiteIsolation[...]`.
  `Clear-BRAVOSelfTestOwnedRuntimeModules` отримав `-StartIndex`/`-FunctionBaseline` і
  лишається ідемпотентною страховкою наприкінці прогону. Нові перевірки:
  `Framework/BuiltinCommandStubsDoNotLeakAcrossSuites` (фактична резолюція `Get-Command`
  після закриття проба-suite для Get-Service, Start-Service, Stop-Service, Get-Process,
  Stop-Process, Invoke-WebRequest, Start-Sleep, Get-CimInstance, Get-WmiObject,
  Start-Process, а також Invoke-RestMethod і global-аліаса Get-Date),
  `Framework/BuiltinCommandStubsDoNotLeakAcrossSuites.ProbeStubsActiveInsideSuite`,
  `Framework/BuiltinCommandStubsDoNotLeakAcrossSuites.DispatcherWiresIsolation`,
  `Framework/BuiltinCommandStubsDoNotLeakAcrossSuites.RestorerPrimitivesShadowed` (саме
  відновлення викликає cmdlet-и з модульною кваліфікацією, тож затінені suite-ом `Get-Item`,
  `Remove-Item`, `Set-Item`, `Get-ChildItem`, `Remove-Module`, `New-Object`, `Write-Host`
  теж знімаються; `Set-Item` додано до спостережуваних),
  `…FunctionHiddenBehindAliasRemoved` (alias і function під тим самим ім'ям відстежуються
  окремо), `…FailedCleanupNotMarkedCleaned` (невдале прибирання модуля повторюється фінальним
  проходом), `Framework/SectionIsolation.AbortedSuiteCleanupFaultKeepsPrimaryFault` (збій
  відновлення після перерваного suite не перезаписує первинний виняток),
  `…AliasMetadataRestored` (аліас повертається з Options/Description),
  `…FunctionOptionsRestored` (функція повертається з Options),
  `…ModuleOwnedFunctionRestored` (функція модуля лишається прив'язаною до модуля),
  `…AllScopeAliasNotSilentlyLeaked` (заміна AllScope-аліаса відновлюється або дає видимий залишок),
  `…GlobalStubBehindScriptFunctionRemoved` (global-заглушка під script-функцією знімається; глобальну
  область читає й чистить порожній динамічний модуль, бо `Remove-Item function:global:X` нічого не видаляє),
  `Framework/SectionIsolation.SuiteBoundaryRemovesBuiltinStubs` (реальний Enter/Complete
  для `Suite/*` у дочірньому процесі). Стан затінення читається прямо з Function:/Alias:
  (без `Get-Command` для відсутніх імен — дорогий пошук модулів), підмітання функцій
  зареєстрованих модулів виконується й у фінальному `Clear-...`, збій відновлення
  реєструється як збій секції, а не виходить із `finally`.
  Побічно: RestoreSynthetic раніше покладався на витік no-op `Start-Sleep` з попередніх suite
  (settle-повтори recovery 15 с x спроб, +~660 с на Windows CI); тепер власна заглушка
  `Start-Sleep` є у модулі фікстури RestoreSynthetic.

- **Fix: `Update-BRAVOServer` більше не відкочує оновлення, коли `BRAVO_SETUP` повертає exit 10 (#330).**
  Гейт після розгортання приймав від `BRAVO_SETUP -Action Scheduler` і `-ValidateOnly`
  лише `0`, тож SuccessWithWarnings (`10`) за контрактом BRAVO.ExitCodes вважався провалом
  і справне оновлення відкочувалось (після #289 — дзеркальним відкатом). Тепер гейт і
  перевірка після відкату користуються одним вердиктом `Get-BRAVODeploySetupExitVerdict`
  (`deploy\BRAVO.Deploy.Rollback.ps1`): `0` = PASS, `10` = PASS WITH WARNING (рядок
  `[УВАГА]`), інше = FAIL. Self-test `Rollback/PostDeployGateTreatsSetupExit10AsPassWithWarning`
  виконує блок гейта з `Update-BRAVOServer.ps1` із фейковим `BRAVO_SETUP` і падає без виправлення.
  Регресійна матриця `Rollback/SetupExitVerdictMatrixGateAndRollback` виконує той самий блок
  для пар Scheduler/ValidateOnly (0/0 PASS; 10/0, 0/10, 10/10 PASS WITH WARNING; 1/0, 0/2, 10/2 FAIL)
  і перевірку після відкату (0 PASS, 10 PASS WITH WARNING, 3 FAIL); падає і при поверненні гейта
  до `-eq 0`, і при зміні класифікатора (10 => FAIL).

- **Fix: Health показує ймовірну причину застарілої generation і не дублює її в хмарних рядках (#322).**
  Не-COMPLETE manifest більше не пропускається мовчки: `Get-BackupHealthIssues` запам'ятовує
  останню INCOMPLETE/FAILED спробу, а issue «остання COMPLETE generation старша за N год.»
  отримує поле `Diagnosis` з чистого класифікатора `Get-BRAVOHealthBackupStaleReason`
  (завдання вимкнене → новіша не-COMPLETE спроба зі статусом і етапом → код
  останнього запуску → не запускалося → завершився достроково → код status-файла Archive).
  «Завдання не знайдене або недоступне» перевіряється останнім (збій читання планувальника не
  видається за «не встановлене»); виконується зараз (0x41301) і ще не запускалося (0x41303 або
  рік < 2000) не вважаються «завершилось достроково»; hashtable-вхід читається як PSCustomObject.
  Boot catch-up (`BackupCatchUp`) береться як остання спроба лише коли він справді архівував
  (ненульовий результат або status-файл, записаний після його старту); no-op catch-up не
  видається за «завершився достроково».
  Кожне читання (планувальник, status-файл) у власному try/catch: збій пропускає перевірку
  з WARNING, діагностика не змінює Kind/Component/Reason, exit code та Operations. У Slack
  `LocalBackupGeneration` тепер у секції «ЛОКАЛЬНІ БЕКАПИ» (раніше «ІНШІ ПОМИЛКИ») з рядком
  «:mag: Причина: …»; age-only хмарні рядки SFTP/SMB для того самого застарілого локального
  архіву згортаються в один, помилки розміру/відсутності/з'єднання не згортаються,
  лічильник компонентів не дублюється. Self-test: `Health/StaleGenerationReasonClassifier`,
  `Health/StaleGenerationDiagnosisFromIncompleteManifest`,
  `Health/StaleGenerationInLocalSectionWithReason`,
  `Health/StaleGenerationCollapsesOnlyAgeOnlyCloudRows`,
  `Health/StaleGenerationDiagnosisKeepsKindAndComponent`.

- **Fix: DataRestore тимчасово утримує тип запуску служб на час restore (#333, продовження #297/#329).**
  Раніше InPlace-DataRestore лише писав ownership-маркер і не знімав знімок типів запуску: SCM
  міг підняти службу з delayed/automatic start посеред restore, а після аварійного Maintenance
  (служби тимчасово `Disabled`, початкові типи в чужому знімку) `Start-Service` падав і прогін
  завершувався кодом `43` з маркером `restartSuppressed`, який ніхто не знімав. Тепер DataRestore
  користується тим самим канонічним контрактом BRAVO.System, що й Maintenance (нових копій
  логіки немає): самовідновлення `Repair-BRAVOOrphanedServiceStartTypes` до читання start type;
  знімок точних початкових типів (`New-BRAVOServiceStartTypeSnapshot`, Disabled-оператором у
  знімок не потрапляє) пишеться в той самий маркер до зміни (чужий знімок зливається);
  `Suspend-BRAVOServiceAutostart` → тимчасовий `Disabled`; `Confirm-BRAVOServicesQuiesced` перед
  деструктивною фазою; у `finally` `Restore-BRAVOServiceStartTypeSnapshot` повертає типи ПЕРЕД
  стартом служб (стартують лише служби з наміром). Служба, вимкнена оператором до прогону,
  лишається `Disabled` і зупиненою. Маркер аварійного прогону з `restartSuppressed` більше не
  блокує: його знімок зливається, служби з `RestartIntent` запускаються після успішного restore.
  При незавершеному rollback служби свідомо лишаються `Disabled` (код 43). Збій знімка/утримання
  скасовує restore до змін даних. Новий експорт `Get-BRAVOForeignServiceQuiescenceContext`
  (BRAVO.System). Відновлення після аварійного прогону дає попередження, тож успішний restore
  завершується кодом `10` (SuccessWithWarnings); маркер живого власника блокує прогін (`43`) до
  будь-яких змін; записи знімка поза керованим набором служб ігноруються. Self-test: `DataRestore/StartMode*` (звичайна служба, Manual-зупинена,
  delayed automatic, вимкнена оператором, чужий знімок suppressed/repairable, відсутній знімок,
  зіпсований маркер, збій restore, збій старту служби).
  Правки рев'ю #345: керована служба зі start type `Other`/нечитаним (не потрапила б у знімок)
  скасовує restore (`43`) до змін даних, з її іменем у журналі; записи чужого знімка поза
  керованим набором відкидаються з маркера ДО запису власного (WARNING). Maintenance не змінено.
  Правки рев'ю #345 (2): очищення чужого маркера більше не викликає приватну
  `Test-BRAVOServiceQuiescenceStateOwnedByCurrentProcess` (не експортована з BRAVO.System, у проді
  давала `43`); успадковане `restartSuppressed` знімається лише успішним restore — збій цього
  прогону лишає служби зупиненими й `Disabled`, маркер suppressed (`43`); утримання від автостарту
  перевіряється (`Confirm-BRAVOServicesQuiesced`) перед КОЖНИМ компонентом, втрата утримання
  скасовує restore до торкання компонента (`43`).

- **Fix: retention не видаляє COMPLETE резервні копії як «невдалі» (#335, безпечна частина).**
  `Remove-BRAVOExpiredBackupGenerations` відносила generation до гілки `failedArchiveRetentionDays`
  за результатом сьогоднішньої повторної перевірки, а не за записаним статусом: COMPLETE копія з
  одним пошкодженим архівом через 30 днів видалялась разом із цілими архівами інших компонентів
  навіть при `enableArchiveDeletion = $false`, без попередження. Тепер гілку визначає записаний
  статус: COMPLETE видаляється лише за `archiveRetentionDays` і лише при `enableArchiveDeletion`;
  пошкодження COMPLETE (також старшої за `minimumRetainedVerifiedBackups` захищених) дає WARNING
  «Пошкоджена резервна копія» і не веде до видалення. Для WARNING кожної COMPLETE generation
  використовується дешева перевірка без читання вмісту (архів і `.sha512` на місці, розмір проти
  `ArchiveSize`, формат `.sha512`); повний SHA512 рахується лише для вибору N захищених, коли
  `enableArchiveDeletion = $true` і є прострочені COMPLETE generation, тобто не щоночі по всій
  історії. Шляхи архівів перебудовуються як у відновленні (`ConvertTo-BRAVORebasedLocalGenerationManifest`):
  після перенесення сховища manifest-и більше не стираються, а архіви не лишаються сиротами.
  Manifest видаляється останнім і лише після своїх архівів; помилка на одній generation (напр.
  заблокований файл) не зупиняє решту, а прогін повертає невдачу. Generation із типом компонента,
  якого немає в поточних `ArchiveDefinitions`, не видаляється (WARNING). Перебудова шляхів
  fail-closed: generation лишається з WARNING, якщо перебудоване ім'я не належить цій generation
  за `NameTemplate`, файл ще лежить за старим шляхом поза `BackupRoot` або канонічний каталог
  компонента недоступний; збій читання метаданих архіву стосується лише своєї generation. Архіви без manifest-а
  лише рахуються в рядку «Аудит retention» (обідні `_HHMM` копії не рахуються) і не видаляються.
  Видалено мертву `Remove-OldBackupSets` разом із симуляційним self-test. README: захист
  `minimumRetainedVerifiedBackups` типово `2` і рахується по generation. Нових ключів
  конфігурації немає. Нові self-test перевірки:
  `BackupConsistency/CompleteGenerationIsNeverDeletedAsFailedAndCorruptionWarns`,
  `BackupConsistency/CompleteGenerationNeverDeletedWhenArchiveDeletionDisabled`,
  `BackupConsistency/FailedGenerationStillExpiresByFailedRetention`,
  `BackupConsistency/OldCorruptCompleteBeyondProtectedWarnsAndIsKept`,
  `BackupConsistency/Sha512MismatchWarnsAndOlderVerifiedIsProtected`,
  `BackupConsistency/NoSha512WhenArchiveDeletionDisabled`,
  `BackupConsistency/NoSha512WhenNothingIsExpired`,
  `BackupConsistency/RelocatedRepositoryKeepsCompleteManifests`,
  `BackupConsistency/RelocatedRepositoryExpiryDeletesArchivesWithManifest`,
  `BackupConsistency/RetentionFailureOnOneGenerationDoesNotStopOthers`,
  `BackupConsistency/ManifestIsDeletedOnlyAfterItsArtifacts`,
  `BackupConsistency/RetentionRetryFinishesGenerationAfterLockReleased`,
  `BackupConsistency/UnreferencedArchivesAreReportedNotDeleted`,
  `BackupConsistency/UnknownComponentTypeKeepsGenerationAndWarns`.

- **Feat: резервне копіювання лише встановлених компонентів (#282).**
  Прапорець компонента в `componentSettings` тепер означає «копіювати, якщо компонент є на
  сервері». `Resolve-BRAVOBackupComponentScope` (BRAVO.Discovery) поверх матриці
  `Test-BRAVODiscoveryComponentDrift` класифікує склад: `Planned` / `NotInstalled` /
  `DisabledByConfig` / `Missing` / `Unknown`. Увімкнений, але не встановлений компонент без
  запису в baseline пропускається (Info) без архіву, BAZA-синхронізації й каталогів
  призначення; `MODEL` обов'язковий, порожній склад і зниклий підтверджений компонент лишаються
  помилкою. Discovery baseline створюється й доповнюється автоматично після COMPLETE generation
  (лише Planned-компоненти, наявні значення не змінюються; перше створення не бере
  DisabledByConfig). Для серверів без baseline другий доказ присутності — останній COMPLETE
  generation manifest (`Get-BRAVOLastCompleteBackupComponents`): компонент, що мав у ньому
  архів, а тепер Absent, стає `Missing` (помилка), а не `NotInstalled`. `BRAVO_ARCHIV`,
  Health, Dry Run і `BRAVO_SETUP -ValidateOnly` користуються цим самим складом (ValidateOnly і
  Test-BRAVODiscoveryResult більше не створюють каталогів); `Test-SFTPConfig` не вимагає
  SFTP-каталогів для NotInstalled-компонентів; Health показує один INFO-рядок «Не встановлено
  на цьому сервері: …» без WARNING. Оголошене (bravo.ini/служба/override), але недоступне джерело
  ніколи не стає `NotInstalled`: `Test-BRAVODiscoverySourceDirectory` розрізняє «не існує» і «не
  вдалося прочитати» (Kind), нечитабельне дає Error, а Absent з оголошеним джерелом у scope лишається
  `Missing` (backup пробує компонент і падає гучно, baseline не пишеться). Доказ з попереднього
  COMPLETE manifest діє й коли baseline старіший за цей manifest; `BRAVO_SETUP` передає той самий
  доказ, що й ARCHIV. Підсумок ARCHIV (status JSON, секція «Архіви», план, лог) враховує лише реальний
  склад.
  Дизайн складу: Health і Dry Run не читають склад зі `scope` останнього manifest, а беруть його
  з живого discovery + baseline (лише читання, `Get-BRAVOBackupNotInstalledComponents`) і
  останнього COMPLETE manifest як другого доказу присутності, бо manifest застаріває між
  прогонами: компонент, що зник після останньої копії, Health побачив би як `Planned` лише до
  наступного прогону, а новий не побачив би взагалі. Поле manifest `componentScope`
  (компонент -> `Planned` / `NotInstalled` / `DisabledByConfig` / `Missing` / `Unknown`) пишеться
  для аудиту як доказ свідомого пропуску; Health його не читає. Невизначеність (непридатний
  baseline) у read-only варіанті дає порожній список NotInstalled: очікуються всі увімкнені
  компоненти, зайва тривога краща за пропущену. Фільтри «увімкнений і встановлений» винесено в
  `Select-BRAVOExpectedArchiveDefinition`, охоронець оновлення baseline в
  `Test-BRAVOBackupBaselineUpdateAllowed`, перелік призначень SETUP у
  `Get-BRAVODiscoveryDestinationPaths`, а перевірку BAZA-синхронізації в
  `Test-BRAVOBackupComponentInstalled`, щоб їх поведінку перевіряли self-test-и, а не пошук
  тексту в коді. Нові self-test перевірки: набір `BackupScope` (зокрема `BackupScope/PreviouslyBackedUpComponentVanishedWithoutBaselineIsError`,
  `BackupScope/FirstBaselineExcludesDisabledByConfig`,
  `BackupScope/LastCompleteManifestComponentsReader`,
  `BackupScope/SftpConfigSkipsNotInstalledAndPreviousProofWired`).
- **Fix: Configurator не виконує legacy `BRAVO.config` поруч із RuntimeRoot (#320).**
  `Invoke-BRAVOConfiguratorEffectiveComputation` копіював `<RuntimeRoot>\BRAVO.config` в
  ізольований корінь, а згенерований дочірній скрипт викликав `Import-BravoConfiguration`
  без `-DisallowLegacyPrimaryAutoDetect`, тож файл, що лишився після `Update-BRAVOServer`,
  виконувався при кожному запуску Configurator (UI/Persistence/Model) і показував значення,
  які runtime 5.3 уже ігнорує. Тепер ізольований корінь не отримує копії `BRAVO.config`, а
  дочірній виклик передає `-DisallowLegacyPrimaryAutoDetect` (захист у глибину). Додатковий
  guard `GENERATED_LOADER_CALL_TEXT` у `ci\BRAVOConfigV2CutoverGates.ps1`
  (`Test-BRAVOGeneratedLoaderCallText`, підключений до `Test-BRAVOConfigV2CutoverGates`):
  AST-пошук рядкових літералів із текстом виклику loader-а без прапорця; межі описано в
  коментарі функції (склеєний/зчитаний із файлу текст не бачить). Self-test fixture
  Configurator більше не спирається на legacy `BRAVO.config`: built-in `LIMSRoot`/`BackupRoot`
  підміняються у копії модуля `BRAVO.Configuration`. Нові self-test перевірки:
  `Configurator/LegacyConfig/BaselineWithoutLegacyFile`,
  `Configurator/LegacyConfig/PoisonedLegacyDoesNotBreakEffective`,
  `Configurator/LegacyConfig/PoisonedLegacyMarkerNotWritten`,
  `Configurator/LegacyConfig/LocalCandidateStillApplied`,
  `Configurator/LegacyConfig/DiscoveryAndCredentialSettingsUnchanged`,
  `Configurator/LegacyConfig/LegacyValueDoesNotAffectEffective`,
  `Configurator/LegacyConfig/ChildPassesDisallowFlagAndDoesNotCopyLegacy`,
  `ReleaseGate/GeneratedLoaderCallTextFlagsFlaglessChildScript`,
  `ReleaseGate/GeneratedLoaderCallTextAcceptsFlaggedAndRejectsFalseBinding`,
  `ReleaseGate/GeneratedLoaderCallTextIgnoresCommentsAndSanctioned`,
  `ReleaseGate/GeneratedLoaderCallTextHoldsOnRepositoryTree`,
  `ReleaseGate/CutoverGatesEnforceGeneratedLoaderCallText`.

- **Fix: безпечне читання типу запуску служби без `ServiceController.StartType` (#319).**
  `StartType` існує лише з .NET Framework 4.6.1, а Windows PowerShell 5.1 може
  працювати на .NET 4.5.2+; під `Set-StrictMode -Version 2.0` пряме звернення
  до відсутньої властивості кидає `PropertyNotFoundStrict` (PR #310 виправив
  лише Health). Додано єдиний helper `Get-BRAVOServiceStartMode` (BRAVO.System):
  читає `StartType` через `PSObject.Properties`, потім WMI `Win32_Service.StartMode`
  (через `Get-BRAVOWmiInstance`), нормалізує до `Automatic`/`Manual`/`Disabled`
  і замість винятку повертає `Unknown` із `FailureReason`. Переведено місця з
  прямим читанням: Maintenance (верхній рівень BravoWeb та
  `Get-ConfiguredServiceState`), `Get-BRAVODataRestoreServiceSnapshot`,
  `Get-BRAVODryRunConfiguredServiceState` і `Set-BRAVOBootRestoreServiceStartType`
  (джерело типу запуску — WMI; невідомий тип у `HoldServices` — збій
  `SkippedUnknownStartType`, у `None` — без змін). Поведінка Health (#310) не
  змінена. Нові self-test перевірки:
  `ServiceStartMode/HelperNormalizationPrecedenceAndUnknown`,
  `Maintenance/ServiceStartTypeMissingDoesNotThrowUnderStrictMode`,
  `DataRestore/ServiceStartTypeMissingDoesNotThrowUnderStrictMode`,
  `DryRun/ServiceStartTypeMissingDoesNotThrowUnderStrictMode`,
  `BootRestore/ServiceStartTypeMissingUsesWmiAndFailsClosed`.

- **Fix: Maintenance/Recovery утримує BRAVO, exchangAPI і Web від автостарту на час restore (#297).**
  Boot-recovery профіль (`HoldServices`) ставить служби в Automatic (Delayed
  Start): SCM піднімав їх ~через 2 хв після завантаження посеред багатохвилинного
  before-архіву або `bravocmd`, а сторонній `Start-Service`, залежна служба чи
  SCM recovery «restart on failure» могли зробити те саме й у звичайному нічному
  вікні, тож BRAVO працював над моделлю, яку саме відновлюють (ризик пошкодження
  даних). Єдиною мірою був restart-intent в ownership-маркері. Тепер на все
  вікно «служби зупинені» керовані служби тимчасово переводяться в `Disabled`
  (блокує SCM autostart, recovery actions, `Start-Service` і автостарт
  залежностей; `Manual` цього не гарантує). Це транзакція, що перевикористовує
  наявний ownership-маркер `BRAVO_SERVICE_QUIESCENCE.json` (необов'язкове поле
  `startTypeSnapshot`, `schemaVersion` лишається 1; старі маркери читаються):
  знімок точних початкових типів (Automatic, Automatic Delayed Start, Manual)
  пишеться в маркер ДО зміни; у `finally` типи повертаються ПЕРЕД стартом служб;
  збій повернення лишає маркер і вважається збоєм відновлення служб. Аварійний
  вихід (kill, перезавантаження) самовідновлюється: наступний Maintenance/Recovery
  (до читання start type) і Health-watchdog повертають типи зі знімка маркера
  мертвого власника, гучно логуючи подію. Безпека: Disabled-служби (рішення
  оператора) не потрапляють у знімок і ніколи не змінюються й не стартують;
  відновлення чіпає лише службу, що зараз `Disabled`, тож зміна оператора не
  перезаписується; служби поза керованим набором ігноруються; маркер
  `restartSuppressed` (перервана посеред `bravocmd` реставрація) тримає служби
  `Disabled` до ручного відновлення (код 43) разом із CRITICAL-повідомленням, що
  містить початкові типи. Додатково hard-recheck: перед before-архівом
  (`Confirm-BRAVOServicesQuiesced -StopRunning`) служба, яку встигли підняти,
  зупиняється знову; безпосередньо перед `bravocmd` будь-яка запущена служба або
  втрачене утримання скасовує реставрацію fail-closed (модель не торкнута, архів
  збережено). Сам recheck без утримання недостатній (TOCTOU: служба може
  піднятися одразу після перевірки), тож він доповнює утримання, а не замінює його.
  Запис маркера не губить знімок: якщо на диску чужий маркер (мертвий власник,
  `restartSuppressed` або невдале відновлення) має непорожній `startTypeSnapshot`,
  запис Maintenance відхиляється fail-closed (гучна критична помилка, маркер
  недоторканий), а запис DataRestore переносить чужий знімок у свій маркер
  (`-PreserveForeignStartTypeSnapshot`; для тієї самої служби чинний старий
  запис). Класифікація Disabled, обчислена до очікування lock, перевіряється
  після його отримання: якщо вона змінилась (живий прогін тимчасово утримував
  служби), Maintenance завершується з кодом 20 без дій, а не пропускає BRAVO
  мовчки. Відновлення типів не відрізняє тимчасовий Disabled від Disabled,
  виставленого оператором після аварії (свідомий компроміс).
  Нові self-test перевірки: `ServiceQuiescence/StartTypeSuppressedDuringWindowAndExactlyRestored`,
  `ServiceQuiescence/StartTypeDisabledByOperatorNeverTouched`,
  `ServiceQuiescence/StartTypeRestoredAfterRestoreFailure`,
  `ServiceQuiescence/StartTypePartialRestoreFailureReported`,
  `ServiceQuiescence/StartTypeSnapshotSurvivesMarkerRewriteAndIsSanitized`,
  `ServiceQuiescence/CrashLeavesMarkerNextRunRepairsExactStartTypes`,
  `ServiceQuiescence/StartTypeRepairHandlesStaleForeignAndSuppressedMarkers`,
  `ServiceQuiescence/RecheckDetectsServiceStartedMidWindow`,
  `ServiceQuiescence/WatchdogRestoresStartTypesBeforeStartingServices`,
  `ServiceQuiescence/MaintenanceOrdersRepairSuppressRecheckRestore`,
  `ServiceQuiescence/MarkerWriteNeverDropsForeignStartTypeSnapshot`,
  `ServiceQuiescence/MaintenanceRechecksClassificationAfterLock`,
  `ServiceQuiescence/StartModeSleepStubDoesNotLeakIntoSession`.

- **Fix: Maintenance `-ForceRestore` більше не пропускається мовчки, коли служба BRAVO має тип запуску Disabled (#321).**
  `$BravoMaintenanceEnabled` дорівнює `false` при `StartMode=Disabled`, тож `$shouldRestore`
  теж ставав `false`: реставрація пропускалась, заголовок не мав рядка «Реставрація моделі»,
  крок рендерився SKIPPED «не заплановано на цей запуск», а статус був УСПІШНО. Тепер рішення
  винесене в чисту функцію `Get-BRAVOMaintenanceRestoreDecision`: `-ForceRestore` + Disabled
  -> реставрація ВИКОНУЄТЬСЯ. Служба вже зупинена, тому її не зупиняємо й не запускаємо після
  реставрації, тип запуску не змінюємо (Disabled лишається); не-Disabled-випадки та звичайний
  (не примусовий) Maintenance + Disabled поводяться як раніше (без реставрації). Заголовок
  завжди показує «Реставрація моделі: АКТИВОВАНА (Примусово)». Окремого WARNING немає: після
  успішної реставрації INFO у лозі й у Details кроку — «Реставрацію виконано; служба BRAVO має
  тип Disabled — не запускалась»; статус прогону визначає сама реставрація (збій реставрації
  провалює прогін як і раніше). Каталог архівів моделі створюється й за Disabled. Якщо
  Disabled-служба фактично працює, реставрація не стартує (fail-closed, критична помилка).
  Решта BRAVO-операцій при Disabled лишається пропущеною (trace, перевірка розмірів `.md`,
  RangeId, retention) — рішення: примусова реставрація не розширює вимкнений компонент.
  Поза обсягом: відновлення служб після зупинки вручну (#314), #316.
  Супутнє: очікування операційного lock (`Enter-BRAVOMaintenanceOperationLock`) тепер пише
  рівно два INFO — на початку очікування (operation/pid/hostname/startedAt власника, якщо JSON
  читається; нечитабельний не заважає) і після отримання lock із тривалістю очікування;
  покрокові рядки кожні 30 с прибрано, лічильник попереджень не змінюється.
  Нові self-test перевірки: `Maintenance/RestoreDecision[...]` (10 сценаріїв),
  `Maintenance/ForceRestoreDisabledDecisionIsWired`,
  `Maintenance/ForceRestoreDisabledHeaderShowsActivated`,
  `Maintenance/ForceRestoreDisabledEntersRestoreSequence`,
  `Maintenance/ForceRestoreDisabledKeepsServiceStoppedAndInfoOnly`,
  `Maintenance/OperationLockWaitLogsOnceWithHolderAndDuration`,
  `Maintenance/OperationLockWaitLogToleratesUnreadableHolder`,
  `Maintenance/ForceRestoreDisabledKillsStrayBis` (сторонній `Bis` завершується й за
  `-ForceRestore` + Disabled, спільним хелпером `Stop-BRAVOMaintenanceStrayProcess`).

- **Fix: `BRAVO_ARCHIV -SyncBAZA` більше не обходить IncrementalAppendOnly і MutationPolicy (#292).**
  Задача BAZASync (кожні 4 год) запускала `-SyncBAZA`, який завжди викликав
  legacy `Sync-FolderToSFTP` (`synchronize remote -mirror`): локально зіпсований
  чи зашифрований файл BAZA перезаписував перевірену remote-копію, а
  incremental-стан не оновлювався. Тепер Main і `-SyncBAZA` викликають ОДНУ
  функцію `Invoke-BRAVOBazaCanonicalSync`: при `Mode = "IncrementalAppendOnly"`
  (типовий) діють append-only контракт, MutationPolicy, remote conflict, audit
  drift, несумісні імена, mutation archive та оновлення стану; legacy mirror
  лишається лише за явного `Mode = "Legacy"`, а невідомий `Mode` завершується
  помилкою замість тихого переходу на legacy. Будь-який не-`COMPLETE` статус
  (`MUTATION_VIOLATION`, `REMOTE_CONFLICT`, `AUDIT_DRIFT`, `INCOMPATIBLE_NAME`,
  `MUTATION_AUTO_ARCHIVED`) у `-SyncBAZA` дає exit 50, а
  фінальна Operations-подія `-SyncBAZA` тепер несе режим і статус двигуна по
  компонентах. Lock компонента спільний з Main/Health (той самий
  `Invoke-BRAVOBazaComponentSyncSession`). Побічно: у legacy-режимі Main тепер
  завжди ініціалізує `$script:bazaAppSyncResult`/`$script:bazaWWWSyncResult`.
  `SKIPPED_CONCURRENT` у `-SyncBAZA` (lock компонента тримає Health) — INFO без збою,
  як і в Health, але підсумок запуску й Operations-подія (`runOutcome`) кажуть
  «ПРОПУЩЕНО (інший процес синхронізує компонент)», а не «УСПІШНО»
  (`BazaSync/SyncBazaSkippedConcurrentRunOutcomeIsSkippedNotSuccess`); порожній/пробільний `BAZA.Mode` = типовий `IncrementalAppendOnly`.
  `docs/BAZA_SFTP_ACCEPTANCE.md` і README оновлено. Нові self-test перевірки:
  `BazaSync/SyncBazaSkippedConcurrentIsInfoNotFailure`, `BazaSync/SyncBazaEmptyModeTreatedAsDefaultIncremental`,
  `BazaSync/SyncBazaAndMainResolveToSameCanonicalDispatcher`,
  `BazaSync/NoProductionBazaSyncPathBypassesCanonicalDispatcher`,
  `BazaSync/CanonicalDispatcherLegacyOnlyOnExplicitModeAndFailsClosed`,
  `BazaSync/SyncBazaFailureMapsToSftpFailedExitAndOperationsEvent`,
  `BazaSync/SyncBazaNewRemoteFileUploadedViaIncrementalEngineAndStateUpdated`,
  `BazaSync/SyncBazaUnchangedFileMakesNoTransfer`,
  `BazaSync/SyncBazaMutationViolationFailsAndRemoteGoodCopyNotOverwritten`,
  `BazaSync/SyncBazaRemoteChangedFileIsNeverBlindlyMirrored`,
  `BazaSync/SyncBazaRemoteConflictFailsWithoutOverwrite`,
  `BazaSync/SyncBazaIncompatibleNameFailsButCompatibleFilesTransferred`,
  `BazaSync/SyncBazaAuditDriftFailsWithoutOverwrite`,
  `BazaSync/SyncBazaMutationAutoArchivedPreservesOldRemoteThenUploadsNewVersion`,
  `BazaSync/SyncBazaLegacyMirrorOnlyWhenModeExplicitlyLegacy`,
  `BazaSync/SyncBazaDefaultModeKeepsGoodRemoteCopyUnlikeLegacyMirror`,
  `BazaSync/SyncBazaUnknownModeFailsClosedInsteadOfLegacyMirror`,
  `BazaSync/SyncBazaRespectsSharedComponentSyncLock`; замінено застарілі текстові
  перевірки call sites на `BazaSync/ArchiveBAZA_APPUsesCanonicalSyncDispatcher`,
  `BazaSync/ArchiveBAZA_WWWUsesCanonicalSyncDispatcher`,
  `BazaSync/CanonicalDispatcherPreservesIncrementalAndLegacyBranches`.

- **Fix: автоматичний відкат `Update-BRAVOServer.ps1` точний, а не «старе поверх нового» (#289).**
  Відкат копіював backup поверх runtime без видалення: файли, додані новим релізом, лишалися,
  відновлений старий `RUNTIME_MANIFEST.json` їх не знав, і `BRAVO_RUNTIME_GUARD` блокував
  Archive/Maintenance/Health/DataRestore кодом `33`, хоча robocopy звітував про успіх. Крім того,
  задачі Планувальника лишалися такими, як їх зареєстрував новий реліз. Тепер
  `deploy\BRAVO.Deploy.Rollback.ps1` (PowerShell без robocopy) відновлює owned-набір дзеркально:
  staged-файли ∪ ключі нового й старого manifest мінус виключення розгортання (`BRAVO.config`,
  `BRAVO.local.config`, `LOGS`, `MODEL` тощо); додані новим релізом файли видаляються, змінені й
  видалені повертаються з backup. Відкат успішний (exit `1`) лише коли хеші runtime == старий
  manifest, `VERSION.json` стара, guard `0`, `BRAVO_SETUP -Action Scheduler` повторно виконано зі
  старого комплекту і `-ValidateOnly` пройшов; інакше exit `2` «ВІДКАТ НЕ ВДАВСЯ». Нові self-test
  перевірки: `Rollback/PremiseNewReleaseBreaksOldManifest`, `Rollback/ChangedFilesRestoredToOldContent`,
  `Rollback/FilesAddedByNewReleaseRemoved`, `Rollback/FileDeletedByNewReleaseIsRestored`,
  `Rollback/RuntimeEqualsOldManifestAfterRollback`, `Rollback/OperatorOwnedStateSurvivesUntouched`,
  `Rollback/VerificationDetectsStrayScriptAndHashDrift`,
  `Rollback/UpdaterUsesExactRestoreNotRobocopyOverlay`,
  `Rollback/UpdaterReRegistersSchedulerAndFailsLoudly`.
  Той самий відкат (з тими самими критеріями успіху й контрактом exit `1`/`2`) тепер запускається і
  при винятку чи збої robocopy розгортання після backup (раніше catch завершував exit `1` з
  напіврозгорнутим комплектом): `Rollback/UpdaterRollsBackOnFailureAfterDeployStarted`.
  Ключі manifest з `..`, кореневою, дисковою чи UNC формою відхиляються гучно (відкат не вдався, exit `2`), а
  повний шлях цілі мусить лишатися під RuntimeRoot до будь-якого видалення/копіювання; верифікація відкату
  не обходить виключені каталоги (LOGS/MODEL/BAZA...): `Rollback/UnsafeManifestKeysRejectedLoudlyAndNothingOutsideRootTouched`,
  `Rollback/ResolvedTargetMustStayUnderRoot`, `Rollback/VerificationSkipsExcludedDirsButStillCatchesStrayScripts`,
  `Rollback/TreeWalkDoesNotEnterExcludedDirs`.
  Оркестратор відкату `Invoke-BRAVODeployUpdaterRollback` тепер виконується в self-test
  реально (фейкові guard/BRAVO_SETUP у старому комплекті): порядок guard → Scheduler →
  ValidateOnly зі старого комплекту, exit 10 не є збоєм відкату, а збій кожного кроку
  стає проблемою відкату (exit 2): `Rollback/UpdaterOrchestrationReRegistersSchedulerFromRestoredKit`,
  `Rollback/UpdaterOrchestrationAcceptsSetupWarningExit10`, `Rollback/UpdaterOrchestrationReportsEveryFailedStep`.

- **Нове: пропущена нічна копія робиться після старту сервера (#322).**
  Якщо сервер був вимкнений о `Backup.DailyAt`, нічна копія раніше
  пропускалася до наступної ночі, а Health о `00:30` показував «Generation
  старша за 24 год.». Тепер інсталятор реєструє boot-завдання
  `BRAVO_ARCHIV_CATCHUP` (затримка 7 хв. після старту ОС), яке запускає `BRAVO_ARCHIV.ps1 -CatchUpMissedBackup`.
  Після отримання спільного lock скрипт перевіряє `BRAVO_TASK_EXECUTION_STATE.json`:
  копія робиться, лише якщо після останнього слоту немає COMPLETE-копії і до
  наступного слоту більше 60 хв. (`Get-BRAVOBackupCatchUpDecision`, BRAVO.System).
  Інакше exit `0` без сповіщення, Operations-події й вивантаження журналу.
  На профілі `HoldServices` завдання вимкнене, бо пропущений backup уже
  виконує `BRAVO_RESTORE_RECOVERY`. Вузол `schedulerSettings.BackupCatchUp`
  повністю похідний (Derivation, для legacy-конфігурації — завантажувач),
  нових канонічних листів конфігурації немає. Щоб завдання з'явилося, переінсталюйте задачі
  (`BRAVO_TASKS_INSTALL.ps1`). Нові self-test перевірки:
  `Scheduler/BackupCatchUpDecision`, `Scheduler/BackupCatchUpNextRunIsBoot`,
  `Config/BackupCatchUpDerived`, `Scheduler/BackupCatchUpBootTaskWiring`.
  Межові випадки закріплено: у перші 2 хв. після слоту (включно з
  `Now == DailyAt`) підхоплення поступається звичайному запуску, щоб при
  одночасному старті не вийшло двох копій; рівно 60 хв. до наступного слоту
  = пропуск; відсутній, пошкоджений, без поля `Backup` чи з нерозбірливою
  датою стан = копія робиться (з INFO у журнал), без винятку; стан пишеться
  лише при COMPLETE generation. Нові self-test перевірки:
  `Scheduler/BackupCatchUpStateReadCategories`,
  `Scheduler/BackupExecutionStateWrittenOnlyOnComplete`,
  `Scheduler/BackupCatchUpSharesArchiveLock`.

- **Fix: BRAVO_DATA_RESTORE відхиляє диск- і корінь-відносний `-TargetPath` (#304).**
  Режим `OutOfPlace` перевіряв `-TargetPath` лише через `IsPathRooted`, який
  вважає rooted і `C:restore`, і `\restore`; після UAC-релаунчу такий шлях
  резолвився від `C:\Windows\System32`, і дані LIMS розпаковувались туди. Тепер
  `-TargetPath` перевіряється тим самим `Test-BRAVODataRestoreFullyQualifiedWindowsPath`,
  що й `-StagingPath`: до релаунчу (exit `30`) і в `Get-BRAVODataRestorePlan`.
  Побічно префікси `\\?\` та `\\.\` для `-TargetPath` тепер теж відхиляються.
  Нові self-test перевірки: `DataRestore/PlanRejectsDriveAndRootRelativeTargetPath`,
  `DataRestore/TargetPathValidatedBeforeElevation`,
  `DataRestore/TargetPathQualificationMatrix` (ACCEPT `C:\restore`, `D:\x\restore`,
  UNC; REJECT `C:restore`, `\restore`, `.\restore`, `..\restore`, `\\?\`, `\\.\`).

- **Fix: Maintenance не обривається, якщо в `range_id_log.json` немає поля `time` (#288).**
  `Test-RangeIdUsage` читав `$rangeData.time` напряму; під `Set-StrictMode -Version 2.0`
  відсутня властивість кидала виняток, і за перевищеного порогу діапазонів ID нічний прогін
  завершувався exit `60` без Trace-архіву, cleanup, backup та підсумкового звіту. Тепер `time`
  читається через `PSObject.Properties` (як `file`/`filled`); наявне значення, як і раніше,
  потрапляє в alert. Нові self-test перевірки:
  `RangeId/07-MissingTimeFieldDoesNotThrowUnderStrictMode`,
  `RangeId/08-NullTimeAndPartialEntriesUnderStrictMode` (`time = null`, записи без
  `file`/`filled`, поріг не перевищено).

- **Fix: Health не падає на хостах без `ServiceController.StartType` (#295).**
  `Get-ManagedServiceHealthIssues` читав `$service.StartType` напряму; властивість
  з'явилась лише в .NET 4.6.1, тож на Server 2012 R2 із .NET 4.5.x під
  `Set-StrictMode -Version 2.0` кожен Health (зокрема post-backup) завершувався exit `90`
  без сповіщення, а WMI-fallback на `StartMode` не виконувався. Тепер `StartType` читається
  через `PSObject.Properties`, і за його відсутності тип запуску береться з WMI. Нові
  self-test перевірки: `Health/ManagedServiceStartTypeMissingDoesNotThrowUnderStrictMode`,
  `Health/ManagedServiceStartTypePresentAndWmiFailureUnderStrictMode` (наявний `StartType`
  має пріоритет над WMI; збій WMI не обриває Health). Аналогічні звернення поза Health
  відстежуються в #319.

- **Config V2 B7: heartbeat більше не виконує підкладений `BRAVO.config`; регресійна
  матриця 5.3-шляху (#154).** `BRAVO_OPERATIONS_HEARTBEAT.ps1` (з'явився в PR #225,
  після формування переліку AUTOEXEC-цілей) викликав `Import-BravoConfiguration`
  без `-DisallowLegacyPrimaryAutoDetect`: `BRAVO.config`, що лежав поруч із
  комплектом, виконувався як primary-шар без наміру оператора. Тепер heartbeat
  передає прапорець так само, як інші операторські entrypoint-и (явний
  `-ConfigPath` лишається авторитетним), і внесений до канонічного переліку
  `Get-BRAVOProductionEntryPointRelativePath` (`ci\BRAVOConfigV2CutoverGates.ps1`).
  Щоб наступний новий entrypoint не випав так само, додано окремий гейт
  `CONFIG_LOADER_CALLER_COMPLETENESS` (`Test-BRAVOConfigLoaderCallerCompleteness`):
  AST-перелік фактичних викликачів `Import-BravoConfiguration` серед кореневих
  `*.ps1` і `modules\` мусить дорівнювати переліку AUTOEXEC-цілей плюс єдиному
  санкціонованому винятку — тестовому harness-у `BRAVO_SELF_TEST.ps1`. Коментарі,
  рядкові літерали й визначення функції викликом не вважаються; файл, який не
  розібрав парсер, провалює гейт. Крім того, кожен AST-виклик у переліченому
  production-entrypoint мусить прив'язувати `-DisallowLegacyPrimaryAutoDetect`:
  другий виклик без прапорця, явний `:$false` чи splat без прапорця провалюють гейт
  (текстовий `LEGACY_CONFIG_AUTOEXEC` бачить лише перший збіг у файлі). Непрямі
  виклики (`& $name`, аліаси) і текст дочірніх процесів лишаються поза AST-гейтом
  (#239); відомий такий випадок — дочірній процес Configurator (#320). Гейти `LEGACY_CONFIG_AUTOEXEC` і
  `LEGACY_READER_ISOLATION` не змінено. Новий гейт виконують ті самі споживачі —
  PR-workflow `config-parity.yml` і збірка release-артефакту.

  Регресійна матриця B7 у self-test (усе через канонічний `Import-BravoConfiguration`,
  знімок за `Get-BRAVOEffectiveConfigurationVariableName`, реальний
  `deploy\Get-BRAVOConfigSiteDelta.ps1`; другої моделі конфігурації немає):
  `ConfigLoader/B7CallSiteCanonicalSnapshot*` — точний виклик loader-а з Archive,
  Maintenance, Health, DataRestore runtime-ів і heartbeat, узятий з AST, дає той
  самий повний знімок, що й еталон, і не виконує підкладений `BRAVO.config`;
  `ConfigLoader/B7LocalOverride*On53Path` — заміна масиву, явний `@()`, скаляри
  зі збереженням типу, вкладений вузол зі збереженням сусідів без `BRAVO.config`;
  `ConfigLoader/B7LocalConfigDenyClassLeavesRejectedEvenAtDefault` — кожен
  `DENY_*`-лист реєстру авторизації відхиляється навіть із дефолтним значенням;
  `ConfigLoader/B7LocalConfigDerivedSecurityKeysRejected` і
  `...ToolIntegrityNodeRejected` — `toolIntegritySettings.ManifestPath`/`Mode`,
  `toolsPath`, шляхи виконуваних файлів, `stateRoot`, шлях lock через
  `BRAVO.local.config` відхиляються як невідомі ключі без часткового застосування
  (закріплює твердження T001 вище тестом); `ConfigLoader/B7MalformedLocalConfig*`
  і `B7UnknownLocalKeyNamesKeyAndConfigRootOn53Path` — діагностика називає файл або
  ConfigRoot і ключ; `ConfigLoader/B7Migration*` — репрезентативний 5.2
  `BRAVO.config` із site-перевизначеннями, мігрований реальним інструментом, дає
  той самий повний ефективний знімок, дельта детермінована, повторна міграція вже
  мігрованого сервера нічого не додає. У `BRAVO_SELF_TEST.Governance.ps1` —
  `ReleaseGate/CallerCompleteness*`, `ReleaseGate/CutoverGatesEnforceCallerCompleteness`
  і `ReleaseGate/AutoExecGuardHoldsForEveryRepositoryTarget` (гейт на фактичному
  вмісті кожної цілі). `RUNTIME_MANIFEST.json` оновлено для змінених файлів.

- **Документація і коментарі: реальні назви установ, хостів і коди замінено
  вигаданими.** У `CHANGELOG.md`, `RELEASE_POLICY.md`, `OPERATIONS.md`,
  `docs/*` та коментарях runtime- і self-test-коду реальні назви лабораторій,
  імена серверів і коди установ замінено на `ЛАБОРАТОРІЯ-N` / `SRV-LABN`;
  тестовий код установи в self-test — на `00000000`. Поведінка не змінюється:
  змінено лише коментарі, тексти документації та рядки повідомлень self-test;
  `RUNTIME_MANIFEST.json` перераховано для змінених `.ps1`/`.psm1`.

- **Документація: операторські розділи про сповіщення перекладено
  українською, виправлено латинські літери в українських словах (A10).**
  Розділи про операторські сповіщення Slack/Discord у `README.md` (§15),
  `OPERATIONS.md` (разом із каналами GENERAL/ALERTS і міграцією 5.2.1 з
  legacy webhook-ів рівня провайдера) і `BRAVO_SETUP.md` були написані
  англійською, хоча мовна політика документації вимагає української.
  Перекладено лише прозу; назви записів Credential Manager, значення
  `NotificationMode`, команди, severity-мітки й дослівні рядки сповіщень не
  змінено. Заголовки розділів `docs/BRAVO_CONFIG_V2_PILOT_RUNBOOK.md` також
  перекладено (разом із двома внутрішніми посиланнями на них); назви дій CLI
  (`-Preflight`, `-Prepare`, `-Status` тощо) лишились як є.

  Виправлено слова, у яких латинські літери стояли замість кириличних:
  «моноліт» в інженерних правилах архітектури
  (суто орфографія, без зміни змісту правил), «задане» в `README.md`,
  слова в `docs/design/BRAVO_CONFIGURATOR_DESIGN.md`,
  `docs/design/BRAVO_CONFIGURATION_V2_COMPLETION.md` і двох runbook-ах.
  Дослівні цитати рядків рантайму та історичні записи CHANGELOG, що самі
  містять латинську `i`, навмисно не змінено: оператор шукає їх у логах
  саме в такому вигляді. Runtime-код не змінювався;
  `RUNTIME_MANIFEST.json` не зачеплено.
- **Документація: поріг здоров'я і операційна вимога у перевірці вільного місця (T026).**
  README (розділ 3.3 і «Оновлення з 5.2.2 і раніше»), `OPERATIONS.md` (розділи
  `40` і `60`) та `docs/MANUAL_RUN_CONSOLE_UX.md` досі описували поведінку 5.2.3:
  нібито below-floor при достатній оцінці блокує архівацію
  (`BelowFloorEstimateNotPeakSafe`), а компонент без історії пропускається
  оцінкою. Тепер вони відповідають чинному коду: Archive викликає класифікатор з
  `RequirementPolicy = 'ArchivePeakSafe'`, `MinimumFreeSpaceGB` для archive
  destination — поріг здоров'я, і відома вимога, що вміщається в доступне місце,
  дає `WARNING` `BelowHealthFloorButRequirementSatisfied` без блокування (код
  `10`). Блокують (код `40`) `EstimatedRequirementNotMet` і
  `BelowFallbackFloorNoEstimate` (вимогу визначити не вдалось, вільного менше за
  поріг). Задокументовано два винятки: порожнє чи нульове джерело без історії
  дає невідому вимогу (запасний гейт за порогом), а для archive destination
  на UNC-шляху ємність не вимірюється — `CapacityUnknownRemote` без
  блокування. Застарілі коментарі в `BRAVO.DiskSpace.psm1`,
  `BRAVO.Archive.Runtime.ps1` і self-test виправлено; runtime-поведінка не
  змінювалась. Нова перевірка `Documentation/ReadmeArchiveBelowFloorMatchesPeakSafePolicy`
  витягує політику Archive, блокуючу below-floor політику та назви причин із
  production-коду й падає, якщо README чи `OPERATIONS.md` розходяться з ними; кожне визначення
  `BelowHealthFloorButRequirementSatisfied` (рядок таблиці README, пункт у
  `OPERATIONS.md`) має описувати причину як неблокуючу. Для destination нижче порогу
  документація веде до operational-рядка з будь-якою причиною, а не лише до
  неблокуючої.

- **Self-test: виняток в одній секції більше не зупиняє весь прогін (#219, частина B).**
  Раніше будь-який непередбачений виняток у корені `BRAVO_SELF_TEST.ps1` чи у фрагменті
  летів в єдиний зовнішній `catch`: решта прогону мовчки не виконувалась, а в підсумку
  лишався один рядок `Fatal: <повідомлення>` без файлу, рядка й стеку. Тепер тіло поділено
  на іменовані секції (`Root/…`, `Suite/<Ім'я>` навколо кожного підключення фрагмента,
  підсекції у великих фрагментах, `Tail/…`) з однією канонічною межею
  `Enter-BRAVOSelfTestSection` / `Register-BRAVOSelfTestSectionFault` /
  `Complete-BRAVOSelfTestSection`: виняток перериває лише свою секцію, реєструється як
  помилка прогону з типом, повідомленням, `файл:рядок`, позицією й скороченим стеком
  (і в момент збою, і в підсумку, першопричина — першою), фікстурні `finally` відпрацьовують
  як і раніше, а незалежні секції виконуються далі. Секція, що читає фікстуру іншої,
  оголошує це через `-DependsOn`; якщо передумову перервано, залежна секція не виконується
  й позначається `[ПРОПУЩЕНО]` — теж як помилка. Прогін і далі завершується
  `SELF-TEST FAILED` із кодом `1`; перетворити виняток на інформаційний рядок неможливо.
  Глобально-фатальними лишаються явні межі: цілісність комплекту до завантаження модулів,
  невідомий `-Suite`, секції `Bootstrap/RuntimeGuard` і `Phase0`, пошкоджений сам фреймворк
  (підмінена чи затінена модулем `Test-BRAVOCondition`, функції секцій і звіту чи лічильники —
  `Framework/RunStopped`, функції відновлюються зі знімка до звіту). Новий зовнішній
  `try/catch/finally` гарантує звіт і прибирання (`Invoke-BRAVOSelfTestFinalCleanup`:
  owned runtime modules і config root) на кожному шляху завершення, а за збою самої
  машинерії звіту — мінімальний `SELF-TEST FAILED: N` і код `1`. Нові перевірки:
  `Framework/SectionIsolation.*` (12 перевірок на 9 сценаріях, кожен в окремому дочірньому
  процесі на реальному коді фреймворку: негативний контроль із кодом `0`, кілька збоїв у різних секціях, каскадний
  пропуск, збій прибирання не маскує першопричину, вибірковий `-Suite`, затінена
  `Test-BRAVOCondition`, підмінений у хвості звіт, що друкує `PASSED` і виходить із кодом `0`,
  зламана реєстрація винятку, `GlobalFatal`-межа, виняток поза
  секціями, зламаний звіт), `Framework/SectionBoundariesAreWellFormed`,
  `Framework/SectionsCoverMainBodyAndTail`, `Framework/NoFileLevelJumpInSectionsOrFragments`,
  `Framework/GuaranteedTerminalPathSkeleton` і `Framework/SectionBoundaryGuardsAreMeaningful`.
  `Framework/EverySuiteFragmentIsGated` тепер вимагає, щоб гейт, suite, секція
  `Suite/<Ім'я>` і підключення називали один фрагмент, а
  `Framework/FatalCatchBaselineAndSuiteRegression` перевіряє справжній обробник головного
  `catch`. Опис для оператора — `OPERATIONS.md`, розділ «Перервані й `[ПРОПУЩЕНО]` секції
  self-test». Runtime-код не змінювався.
- **Self-test: кожен `-Suite` самодостатній (#219, частина A).** Кореневе тіло
  `BRAVO_SELF_TEST.ps1` виконується завжди, але читало змінні, які визначали лише
  gated-фрагменти, а фрагмент `TraceArchive` викликав функцію з фрагмента `BazaSync`.
  У повному прогоні це працювало, бо фрагменти вже виконались. Натомість будь-який
  `-Suite` без `ManifestStorage`, `LogRotation`, `ConsoleUX` чи `BazaSync` падав під
  `Set-StrictMode` ще до обраного suite. Виправлено всі залежності:
  корінь читає власний `$maintenanceScriptText` (той самий файл
  `BRAVO.Maintenance.Runtime.ps1`) замість `$maintenanceScriptTextForManifestStorage`;
  Range ID-тести мають власний тимчасовий каталог із прибиранням у `finally`
  замість `$manifestStorageTestRoot`; lock-probe `Maintenance/LockedLogNamesHoldingProcess`
  будує власну екстракцію `Get-BRAVOFileLockingProcess` замість `$logRotationModule`;
  дві структурні перевірки `Console/ManualExit*`, що читають `$waitManualExitText`,
  перенесено у фрагмент `ConsoleUX`, який цей текст витягує;
  `New-BRAVOSelfTestFakeBazaSession` визначено в bootstrap-і кореня, спільному для
  `BazaSync` і `TraceArchive`, а `TraceArchive` сам завантажує `Tools\WinSCPnet.dll`
  (тим самим ідемпотентним гардом, що й `BazaSync`) для `WinSCP.TransferOptions`.
  Динамічна перевірка вибіркових прогонів знайшла ще дві залежності від стану
  модулів, яких статичний guard не бачить: `TraceArchive` тепер сам імпортує модуль
  `BRAVO.BazaSync` (`New-BRAVOBazaRemoteDirectoryRecursive`), а хвостова перевірка
  `Framework/Phase0FailStopsDomains` викликає `BRAVO.Compatibility\Get-BRAVOFileHash`
  module-qualified, бо очищення runtime-модулів фрагментів `TraceArchive` і
  `MaintenanceOwnLog` прибирає глобальний експорт цієї функції.
  Повний прогін виконує ті самі перевірки з тими самими іменами; дві перевірки `Console/ManualExit*` тепер зараховуються до suite `ConsoleUX`.
  Нові перевірки `Framework/SelectiveSuitesHaveNoCrossSuiteDependency` (статичний
  AST-аналіз: змінна чи функція, яку визначає лише gated-фрагмент, не читається ні
  коренем, ні іншим фрагментом) і `Framework/SelectiveSuitesHaveNoCrossSuiteDependencyIsMeaningful`
  (guard знаходить синтетичну залежність і мовчить на чистому варіанті). Runtime-код
  не змінювався.
- **Security: перенаправлений маніфест інструментів тепер блокує запуск (BRAVO-T001).**
  `Test-BRAVOEffectiveSecurityInvariants` (`BRAVO_CONFIG_LOADER.ps1`) перевіряє
  ефективний `toolIntegritySettings.ManifestPath`: будь-яке значення, відмінне від
  канонічного `<RuntimeRoot>\Tools\TOOLS_MANIFEST.json`, вважається послабленням захисту
  і в режимі `Enforce` блокує запуск, як і `toolIntegritySettings.Mode`. Якір довіри —
  `RuntimeRoot`: сам `toolsPath` теж має дорівнювати `<RuntimeRoot>\Tools`, тож спільне
  перенаправлення каталогу інструментів і маніфесту не проходить. Порівняння шляхів
  враховує регістр (на NTFS із per-directory case sensitivity інший регістр — інший
  файл), а контейнер налаштувань перевіряється як будь-який `IDictionary`, як і в
  runtime-споживачів. Сьогодні цей ключ
  не можна перевизначити через конфігурацію (його завжди виводить
  `Resolve-BRAVOConfigurationDerivation`), тому на наявних серверах поведінка не
  змінюється; перевірка захищає від майбутньої регресії, за якої підмінений 7-Zip чи
  WinSCP пройшов би перевірку цілісності проти чужого маніфесту. Нові self-test
  перевірки: `ConfigLoader/ToolManifestPathRedirectionBlocks`,
  `ConfigLoader/ToolManifestPathCanonicalAllowed`;
  `ConfigLoader/ToolManifestPathEdgeCasesFailClosed` фіксує крайові випадки:
  порожній і синтаксично зіпсований шлях, `..` за межі `Tools\`, інший регістр
  імені файла, спільне перенаправлення `toolsPath` і маніфесту та перенаправлення в
  `OrderedDictionary` блокуються, а `..`, що після нормалізації веде до того самого
  канонічного файла, допускається.
- **Походження бінарників у `Tools\TOOLS_MANIFEST.json` (BRAVO-T021).**
  Для кожного інструмента маніфест тепер містить запис `provenance`: версію,
  офіційне джерело пакета, SHA-256 пакета, шлях файлу в пакеті й дату завантаження.
  7-Zip `26.02` (`7za.exe`, `7za.dll`, `7zxa.dll`) побайтово збігається з
  `7z2602-extra.7z`, WinSCP `6.5.6` (`WinSCP.com`, `WinSCP.exe`) — з
  `WinSCP-6.5.6-Portable.zip`, `WinSCPnet.dll` — з `WinSCP-6.5.6-Automation.zip`.
  `DragExt64.dll` має версію `6.5.3`, не входить до пакетів 6.5.6 і позначений
  `upstreamVerified = false`. `ci\Update-BRAVOToolsManifest.ps1 -Apply` відмовляє
  (код `1`), доки для нового чи зміненого бінарника немає запису `provenance` з тим
  самим `sha256`. Новий самотест `ToolManifest/EveryToolHasProvenance`, а
  `ToolManifest/UpdaterApplyRequiresProvenance` запускає справжній updater на
  тимчасовому корені: без `provenance`, із застарілим `sha256` і з записом для
  видаленого інструмента `-Apply` завершується кодом `1` і не змінює маніфест. Гейт
  спрацьовує й тоді, коли хеші в `tools` уже актуальні (перевірка стоїть до виходу
  «розбіжностей немає»), а запис з `upstreamVerified = true` вимагає `packageSha256` і
  непорожній `packageMember`, щоб перевірку можна було відтворити. Runtime-перевірка
  цілісності читає лише `tools`, тож поведінка серверів не змінюється.
- **Одна реалізація чанкера Discord (BRAVO-T023, крок 1).** `BRAVO.Archive.Runtime.ps1`
  більше не оголошує власну `function global:Split-DiscordNotificationText`, яка тінила
  експорт `BRAVO.Notifications` у всьому процесі. Канонічною стала поведінка з Archive:
  рядки всередині частини з'єднуються LF (раніше модуль з'єднував через
  `[Environment]::NewLine`, тобто CRLF на Windows), межі `MaximumLength` перевіряються, порожнє
  повідомлення дає одну порожню частину. Для оператора змінюється лише те, що довгі
  Discord-повідомлення поза Archive можуть ділитися на трохи менше частин. Нові самотести
  `Notifications/DiscordChunksJoinWithLineFeed`, `Notifications/DiscordChunkerHasSingleDefinition` і
  `Notifications/DiscordChunkerEdgeCases` (порожнє повідомлення, `$null`, межа `MaximumLength`,
  відхилення `MaximumLength` поза 100..2000).
- **DataRestore надсилає сповіщення через `Send-BRAVONotification` (BRAVO-T023, крок 2).**
  `Send-BRAVODataRestoreNotification` більше не збирає власний ланцюжок
  route → endpoint → payload → доставка, а викликає канонічну `Send-BRAVONotification`.
  У неї додано перемикач `-SkipWhenEndpointUnavailable`: ненастроєний webhook
  повертає `Sent = $false`, `Reason = 'EndpointUnavailable'` замість винятку. Тож
  DataRestore, як і раніше, пише WARNING «не налаштовано — сповіщення пропущено» без
  збільшення лічильника WARNING, а збій доставки лишається окремою подією. Інші
  виклики `Send-BRAVONotification` без перемикача поводяться як раніше. Єдина
  відмінність для оператора: відомості про хост для тексту сповіщення тепер
  збираються й тоді, коли webhook не налаштовано. Нові самотести
  `DataRestore/NotificationMissingEndpointSkipsWithoutWarningCount` і
  `DataRestore/NotificationDeliveryFailureCountsWarning`: збій доставки при
  налаштованому webhook, на відміну від ненастроєного, збільшує лічильник
  WARNING рівно на 1 і не виходить за межі функції.
- **Archive: статус-файл записується й на прогонах зі збоєм компонента.**
  Під `Set-StrictMode -Version 2.0`, яку вмикає `BRAVO_CONFIG_LOADER.ps1`,
  підсумок `totalCreatedBytes` для machine-readable статус-файла
  (`BRAVO.Status`, ROADMAP P2.1) звертався до ключа `Bytes` кожного
  результату компонента, а цей ключ є лише в опублікованих компонентів.
  На будь-якому прогоні з невдалим компонентом (збій VSS, конфігурації,
  access-probe, дрейф, збій архівації) звернення кидало виняток, fail-soft
  catch лише писав його в журнал, і статус-файл лишався від попереднього
  прогону — моніторинг бачив застарілий стан. Тепер ключ перевіряється
  через `ContainsKey('Bytes')`. Код завершення й Operations-подія не
  змінюються. Перевірка `Archive/OrchestrationReleasesSnapshotWhenComponentFails`
  тепер вимагає запису статусу з кодом 40.

- **Archive: поведінкові тести оркестрації Main (T011, аудит F010).**
  Порядок фаз, звільнення ресурсів узгодженої копії й код завершення Archive
  досі перевірялись лише структурно. Archive не зупиняє служб — узгодженість
  дає один VSS Snapshot Set на generation, тому парні ресурси прогону тут —
  VSS Snapshot Set (разом із файлом ownership state) і process lock. Нові
  перевірки фрагмента `selftest/BRAVO_SELF_TEST.Archive.ps1` запускають у
  дочірньому процесі runtime, зібраний з дослівного тексту
  `BRAVO.Archive.Runtime.ps1` (справжні `Main`, зовнішній
  `try`/`catch`/`finally` і фінальний `Exit`) через справжній
  `Invoke-BRAVOArchiveEntrypoint`; VSS, 7-Zip, manifest, retention, Health,
  статус-файл і Operations-подію замінюють стаби, що журналюють події.
  Жодних VSS-знімків, служб чи мережі тест не чіпає.
  `Archive/OrchestrationRunsPhasesInContractOrder` фіксує повну
  послідовність фаз щасливого шляху (`[1/8]`…`[8/8]`, VSS до архівації й
  видалення після неї, retention лише після manifest `COMPLETE`, lock
  звільнено останнім) і код 0;
  `Archive/OrchestrationReleasesSnapshotWhenComponentFails` — збій архівації
  компонента: знімок видалено рівно раз, retention для `FAILED` generation
  не запускається, код 40 (`LocalArchiveFailed`);
  `Archive/OrchestrationReleasesSnapshotAndLockWhenPhaseThrows` —
  необроблений виняток посеред фази архівації: знімок видалено у `finally`
  до обробки винятку, пізніші фази не виконуються, код 90 (`InternalError`)
  у процесі, статусі й Operations-події, lock звільнено останнім.
  Production-код не змінено.
- **Health: поведінкові тести оркестрації `Invoke-BRAVOHealth` (T011, аудит F010).**
  Досі оркестрацію Health перевіряли лише текстові контракти (`IndexOf`/`Contains`
  по тексту runtime). Шість нових перевірок `BRAVO_SELF_TEST.ps1` справді
  виконують її в дочірньому процесі: runtime збирається з дослівного тексту
  `modules/BRAVO.Health/BRAVO.Health.Runtime.ps1` (AST) — справжні
  `Initialize-BRAVOHealthSteps`, кроки, гейти сповіщень,
  `Get-SFTPHealthIssues`/`Test-SFTPHealthConfiguration`, `Write-HealthLog`,
  `Complete-BRAVOHealthResult` і invocation guard з `exit` — і запускається через
  справжній `Invoke-BRAVOHealthEntrypoint`. Преамбулу замінює seed змінних, а самі
  перевірки, WinSCP, стан алертів, статус-файл і доставку сповіщень — стаби, що
  пишуть події в журнал; служби, мережа й реальні інструменти не чіпаються.
  Перевірки фіксують: порядок секцій `[1/9]`…`[9/9]` (кожна перевірка — перед своїм
  кроком, «Сповіщення» — останнім)
  (`Health/OrchestrationRunsChecksInContractOrder`); збій служб і NAS/SMB не
  перериває решту перевірок, обидві проблеми йдуть в одне CRITICAL-сповіщення, код
  `70` (`Health/OrchestrationFailedCheckDoesNotHideOtherChecks`); порушення
  цілісності інструментів пропускає лише SFTP-гілку без жодного виклику WinSCP,
  локальні перевірки виконуються, код `32` перекриває `70`
  (`Health/OrchestrationToolIntegritySkipsOnlySftp`); `-NoSlack` прибирає лише
  маршрутизацію й доставку сповіщень і крок «Сповіщення», не змінюючи перевірок і
  коду (`Health/OrchestrationNoSlackSuppressesNotificationOnly`); відкладена
  SFTP-перевірка дає `10`, а збій доставки — `70` з кроком «Сповіщення» `ERROR`
  (`Health/OrchestrationResolvesWarningAndDeliveryFailureCodes`); ранні виходи
  (вимкнений моніторинг `0`, небезпечний webhook `30`, недоступний `LOGS` через
  права `36`) завершуються до перевірок (`Health/OrchestrationEarlyExitsSkipChecks`).
  Продакшн-код не змінено.
- **Maintenance: поведінкові тести оркестрації `Invoke-BRAVOMaintenance` (T011, аудит F010).**
  Порядок кроків, відновлення служб і код завершення Maintenance досі
  перевірялись лише текстово. Чотири нові перевірки `BRAVO_SELF_TEST.ps1` справді
  виконують оркестрацію в дочірньому процесі: runtime збирається з дослівного тексту
  `modules/BRAVO.Maintenance/BRAVO.Maintenance.Runtime.ps1` (AST) — справжні
  функції тіла (зокрема `Invoke-ServiceStateChange`, `Write-BRAVOMaintenanceStep`,
  `Get-BRAVOMaintenanceResolvedExitCode`), дослівна оркестрація від
  `Initialize-BRAVOMaintenanceSteps -Total 8` до фінального `exit`, `try`/`finally`
  служб, звільнення lock і зовнішній `finally` — і запускається через справжній
  `Invoke-BRAVOMaintenanceEntrypoint`. Служби, lock, маркер quiescence, файлові
  операції, статус-файл і мережу замінюють стаби, що пишуть події в журнал;
  реальні служби не чіпаються. Перевірки фіксують: порядок `[1/8]`…`[8/8]`, маркер
  до першої зупинки, зупинку між `[2/8]` і `[3/8]`, запуск між `[6/8]` і `[7/8]`,
  статус-файл і код `0`, звільнення lock і зовнішній `finally` з `-NoPause`
  (`Maintenance/OrchestrationRunsStepsInContractOrder`); необроблений виняток у
  `[4/8]` проходить крізь `finally` служб — служби запущено, маркер прибрано, lock
  звільнено, код `90` (`Maintenance/OrchestrationRestoresServicesWhenStepThrows`);
  служба, зупинена ще до прогону, не зупиняється й не запускається
  (`Maintenance/OrchestrationRestoreSkipsServicesStoppedBeforeRun`); контрольований
  збій зупинки служби дає `[3/8]` `FAIL` без переривання порядку, служби, зупинені
  прогоном, запускаються, статус-файл і код — `60`
  (`Maintenance/OrchestrationRestoresServicesAfterControlledStopFailure`).
  Продакшн-код не змінено.

- **DataRestore: поведінкові тести оркестрації `Invoke-BRAVODataRestore` (T011, аудит F010).**
  Порядок фаз InPlace, знімок і відновлення стану служб, прибирання у `finally` і код
  завершення DataRestore досі перевірялись лише структурно. Нові перевірки фрагмента
  `selftest/BRAVO_SELF_TEST.DataRestore.ps1` запускають у дочірньому процесі runtime,
  зібраний з дослівного тексту `BRAVO.DataRestore.Runtime.ps1` (AST): справжні функції
  знімка служб, quiescence, зупинки/запуску й контрольованого abort, головний потік від
  `Initialize-BRAVOConsole` до `exit` (lock, pipeline, `catch`, `finally` відновлення
  служб, `Resolve-BRAVOExitCode`, вибір severity сповіщення) і зовнішній `finally` —
  через справжній `Invoke-BRAVODataRestoreEntrypoint`. Після BRAVO-T023 (PR #275)
  обгортка `Send-BRAVODataRestoreNotification` і `New-BRAVOOperatorNotificationMessage`
  виконуються справжні; стабовано лише транспорт `Send-BRAVONotification` із дослівним
  param-блоком канонічної функції та мережевий `Get-HostInformation`. Служби, lock,
  маркер quiescence, 7-Zip, move-aside/rollback і Health — стаби, що журналюють події;
  реальні служби, мережа й webhook не чіпаються. Перевірки фіксують: повну послідовність
  фаз щасливого InPlace і SUCCESS-сповіщення з рядком компонента, код `0`
  (`DataRestore/OrchestrationInPlaceRunsPhasesInContractOrder`); відмову перевірки
  архіву до деструктивної фази без жодної дії над службами, код `41`
  (`DataRestore/OrchestrationFailureBeforeRestoreLeavesServicesUntouched`); відмову
  move-aside після зупинки служб без rollback незміненого каталогу, із запуском служб,
  код `43` (`DataRestore/OrchestrationMoveAsideFailureRestartsServicesWithoutRollback`);
  виняток розпакування — rollback, запуск служб у `finally` до звільнення lock, код `43`
  (`DataRestore/OrchestrationRestoresServicesWhenRestoreThrows`); службу, зупинену до
  прогону, не запускають (`DataRestore/OrchestrationRestoreSkipsServicesStoppedBeforeRun`);
  збій доставки сповіщення лишає код `0`
  (`DataRestore/OrchestrationNotificationFailureKeepsRestoreResult`); OutOfPlace не
  чіпає служб (`DataRestore/OrchestrationOutOfPlaceLeavesServicesUntouched`).
  Продакшн-код не змінено.

- **Telegram-підсумок CI: post-merge посилення доставки (два P2 з PR #270).**
  `sendMessage` не ідемпотентний, тому виклик `curl` для Telegram більше не
  використовує `--retry`, `--retry-all-errors` і `--retry-delay`: неоднозначний
  збій транспорту завершує job помилкою і не створює дубль повідомлення (один запуск
  notifier — щонайбільше одна спроба `sendMessage`). Ідемпотентні GET-запити до
  GitHub API зберігають обмежені повтори. Статуси `waiting` і `requested`
  відображаються як незавершені (значок попередження), узгоджено з підсумком
  `INCOMPLETE`; пріоритет `FAILED` > `INCOMPLETE` > `SUCCESS` не змінено. Тест
  `ci/test_telegram_ci_summary.py` розширено перевіркою аргументів `curl` для Telegram і
  для GitHub GET та сценаріями `waiting`/`requested`.

- **GitHub CI для `developer` тепер формує один підсумок у Telegram після merge/push.**
  Окремий workflow `.github/workflows/telegram-ci-summary.yml` запускається лише на
  `push` у `developer`, не виконує checkout і не запускає код PR. Він чекає
  завершення п'яти post-merge перевірок поточного SHA, знаходить пов'язаний
  merged PR і додає його вісім pre-merge checks (включно з Config parity,
  Config V2 pilot artifact і GitGuardian) в одне повідомлення. Telegram secrets
  використовуються лише в trusted `push`-контексті; значення token/chat ID та
  відповідь Telegram API не журналюються.

  Пріоритет результату: `FAILED` (є перевірка, що завершилась не успіхом) >
  `INCOMPLETE` (перевірок бракує або вони ще виконуються після таймауту) >
  `SUCCESS`; відома помилка не ховається за іншою незавершеною перевіркою.
  Пов'язаний PR — лише той merged PR у `developer`, чий `merge_commit_sha`
  дорівнює SHA пушу (інакше відкриті й пізніше злиті PR, гілки яких містять
  комміт, дали б хибний PR); прямий push звітує `N/A`. Поведінку логіки
  перевіряє `ci/test_telegram_ci_summary.py` (справжній скрипт із workflow,
  fake curl, записані відповіді API) у workflow
  `telegram-ci-summary-test.yml`.

- **Синхронізація BAZA (`BRAVO_ARCHIV -SyncBAZA`) більше не чекає
  операційний lock довше за ліміт своєї задачі (T025).** Раніше очікування
  `BRAVO_OPERATION.lock` обмежувалось лише
  `schedulerSettings.OperationLockWaitMinutes` (типово 360 хв), а задача
  `BAZASync` має `ExecutionTimeLimit` 2 год: якщо lock тримала довга
  архівація, Планувальник примусово завершував синхронізацію посеред
  очікування — без підсумку в журналі та без коду завершення з контракту
  BRAVO.

  **Що бачить оператор тепер.** Очікування обмежене
  `ExecutionTimeLimitHours` задачі, якій відповідає прогін, мінус запас
  30 хв (для `BAZASync` із типовими налаштуваннями — 90 хв). Якщо lock не
  звільнився, прогін завершується штатно: рядок `ERROR` у журналі з
  поясненням обмеження та код `20` (`SkippedLockBusy`) замість
  примусового зупинення задачі. Задачу визначає командний рядок:
  `BRAVO_ARCHIV` — `Backup`, `BRAVO_ARCHIV -SyncBAZA` — `BAZASync`,
  `BRAVO_MAINTENANCE` — `Maintenance`, `BRAVO_MAINTENANCE
  -RunMissedRestoreOnly` — `Recovery`; ручний запуск з тим самим командним
  рядком поводиться так само, як запуск Планувальником. За типових
  налаштувань змінюється лише `BAZASync`: ліміти `Backup` (30 год),
  `Maintenance` і `Recovery` (18 год) більші за 360 хв. Якщо ліміт задачі
  не більший за запас, прогін робить одну спробу захопити lock без
  очікування. Legacy-конфігурація без вузла задачі чи з некоректним
  `ExecutionTimeLimitHours` зберігає попереднє очікування. Розклади й
  ліміти задач не змінено; `BRAVO_DATA_RESTORE` (ручний інструмент без
  задачі Планувальника) чекає, як і раніше, `OperationLockWaitMinutes`.

  **Технічно.** Бюджет рахує одна функція `Get-BRAVOOperationLockWaitBudget`
  (`BRAVO.System`, поруч з іншими визначеннями задач Планувальника), а ліміт
  задачі читається тією самою `ConvertTo-BRAVOSchedulerExecutionTimeLimit`,
  якою `BRAVO_TASKS_INSTALL.ps1` будує `Settings.ExecutionTimeLimit`
  (культурно-незалежне приведення; XML задачі не змінюється). Відмова lock у
  `BRAVO_MAINTENANCE` тепер бере код із `Resolve-BRAVOExitCode -LockBusy`
  замість літерала `20` — значення те саме. Нові перевірки:
  `Scheduler/OperationLockWaitBoundedByTaskLimit`,
  `Scheduler/OperationLockWaitBudgetIsCultureInvariant`,
  `Scheduler/OperationLockWaitTimeoutIsExplicitFailure`,
  `Scheduler/OperationLockWaitCallersUseTaskBudget`,
  `Archive/OrchestrationLockWaitTimeoutEndsWithSkippedLockBusy`.
- **Загортання `List[object]` у `@()` тепер ловить один guard на весь
  репозиторій, а не точкові перевірки.** `@($x)`, де `$x` тримає
  `System.Collections.Generic.List[object]`, створений через `New-Object`,
  кидає `ArgumentException "Argument types do not match"`
  (`PSToObjectArrayBinder`) і у Windows PowerShell 5.1, і в PowerShell 7 —
  незалежно від вмісту списку й від `Set-StrictMode`. Тригер — PSObject-обгортка
  виводу `New-Object`: вона переживає присвоєння, аліас, `return ,$list`,
  передачу в параметр без типу чи `[object]`, зберігання у властивості
  (`@($group.Owners)`) та в елементі словника (`@($byKey[$k])`). Безпечні
  `.ToArray()`, каст `[object[]]`, параметр `[object[]]`/`[array]`/`[List[object]]`,
  `List[psobject]` та інші generic-типи. У PR #225 саме цей клас не давав
  generation-події Archive і двом health-подіям дійти в Operations; до того
  він тримався коментарями біля окремих змінних і одним точковим guard-ом.

  Нова перевірка self-test `Governance/GenericObjectListNeverWrappedInArraySubexpression`
  розбирає AST усіх PowerShell-файлів із `Get-BRAVOAnalyzableFile` (той самий
  перелік, що аналізує CI) і падає з `файл:рядок` і причиною на кожне таке
  `@()`, зокрема у вкладених функціях обгортки `Invoke-BRAVO<X>` (T010), де
  список читається за динамічним scope. Властивість зіставляється за іменем
  лише в межах того самого файлу. `Governance/GenericObjectListBinderGuardIsMeaningful`
  тримає детектор непорожнім на синтетичній фікстурі з небезпечними й
  безпечними формами. За review детектор також простежує ланцюги
  `return ,$v` до нерухомої точки, аліас списку в елемент словника чи
  властивість, `$global:`-джерела з інших файлів, значення параметра за
  замовчуванням і тип `[System.Management.Automation.PSObject]`; зіставляє
  позиційні аргументи з параметрами за порядком позицій, бере тип параметра
  з самого визначення функції (однойменні функції в різних файлах не
  перезаписують одна одну) і враховує затінення зовнішнього списку
  локальним присвоєнням. На поточному дереві знахідок немає; на знімку до
  виправлення PR #225 guard знаходить усі три історичні входження. Поведінка
  рантайму не змінюється. Забороняюча половина точкового
  `Archive/StepHistoryPayloadUsesToArrayNotArraySubexpression` тепер
  надлишкова, але лишається до рішення власника.

  Після другого раунду review детектор переписано як одну потокову модель з
  нерухомою точкою замість набору точкових патернів: джерело (`New-Object` з
  типом лише з `-TypeName`, зокрема `Microsoft.PowerShell.Utility\New-Object`)
  → присвоєння (ліва частина `[object]`/`[psobject]` обгортку зберігає,
  `[object[]]`/`[List[object]]` — знімає) → аліас → властивість/елемент і
  read-back з них → прив'язка параметра (іменна з `AliasAttribute`,
  позиційна) → параметр-пересилання → аргумент-вираз `(New-Object ...)` чи
  `(Get-X)` → вихід функції лише з реально емітованого `,$x` чи виклику →
  sink `@()`. `[List[object]]::new()` джерелом не є. Фікстура отримала пару
  «небезпечна / безпечна» форма на кожен клас, а нова
  `Governance/GenericObjectListBinderPremisesHold` перевіряє рантайм-передумови
  моделі на хості CI (PS 5.1). Незалежне review моделі додало до неї три
  правила того ж виду: значення присвоєного `if`/`try`/`switch`/циклу і `$( ... )`
  — те, що реально емітують їхні гілки (команда цілою, `,$x` — списком, голий
  список — розгорнутим); `$d['K']` і `$d.K` — одне місце, словник-властивість
  `$o.P[...]` — теж місце; `return (,$x)` і `$w = ,$list; return $w` зберігають
  список, а `$p = (,$x)` і `@($w)` безпечні. Третій раунд review додав
  прив'язку зі splatting `@p` (ключі літерала чи збережені `$p['K']`/`$p.K`),
  з конвеєра в параметр `ValueFromPipeline`, статичні `Set-Alias`/`New-Alias`,
  окремі місця для `$script:x` і `$global:x` та вихід функції за визначенням
  (виклик резолвиться до функції з власного файлу, інакше — до всіх
  однойменних). Четвертий раунд додав ланцюгове присвоєння
  `$a = $b = <список>`, `Write-Output -NoEnumerate`, індекс обгортки `$w[0]`
  і затінення лише домінуючим присвоєнням (умовне `if (...) { $x = @() }`
  список не знімає). Передумови тепер виконуються кожна окремо під
  `Set-StrictMode -Version Latest`, а неекранований `$x` у повідомленні
  перевірки, що валив CI на PS 5.1, прибрано; побудова правил переписана на
  хеш-таблиці, що скоротило час перевірки приблизно в 2,5 раза. П'ятий раунд
  прибрав два консервативні хибні спрацювання: копія `$copy = $items`,
  доведено раніша за кожне присвоєння списку в тому самому блоці (без циклу,
  параметра й зовнішнього джерела), більше не позначається, а функція з
  двома безумовними емісіями (`,$list; 'tail'`) віддає масив — `@($v)`
  безпечний, а `$v[0]` і конвеєр ловляться. Решта оголошених меж — у
  коментарі guard-а. На поточному дереві знахідок немає;
  на знімку до виправлення PR #225 — рівно ті самі три входження.

- **Документація: канонічний опис джерел конфігурації та секретів 5.3 (T033).**
  README, розділ 4, отримав єдиний підрозділ «Джерела конфігурації та
  секретів у 5.3»: контракт runtime (built-in дефолти + `BRAVO.local.config`
  + Windows Credential Manager + деривація), окремо — секрети (лише
  Credential Manager; конфігурація містить тільки імена записів),
  параметри установи (Credential Manager, інакше `bravoSettings.*` або
  built-in placeholder) і міграція legacy `BRAVO.config` (лише
  `deploy\Get-BRAVOConfigSiteDelta.ps1`, не runtime-fallback). Додано
  таблицю фактичної поведінки кожного скрипта за відсутнього секрету:
  код не завжди `31` — відсутні SFTP/SMB-облікові дані в `BRAVO_ARCHIV`
  дають `30`, webhook у `BRAVO_HEALTH` — `30`, SFTP/SMB у `BRAVO_HEALTH` —
  `70`, пароль архівів у `BRAVO_RESTORE_TEST` — `90`, некоректні параметри
  установи в `BRAVO_ARCHIV` — `1`. Відповідно виправлено рядки `30`/`31`
  матриці діагностики README, розділи `30`/`31` `OPERATIONS.md` і
  `SECURITY.md` (розділи 3 і 6); вони посилаються на канонічний підрозділ
  замість власних формулювань. Задокументовано відомі розбіжності: явний
  `-ConfigPath` на legacy `BRAVO.config` досі виконує його як основний шар
  (виконання сусіднього `BRAVO.config` ручним `BRAVO_OPERATIONS_HEARTBEAT.ps1`
  без `-ConfigPath` виправлено окремо в PR #317); пріоритет Credential Manager для параметрів
  установи застосовують не всі скрипти (`BRAVO_NOTIFICATION_TEST`,
  `BRAVO_RESTORE_TEST` беруть `bravoSettings.*`). Для некоректного наявного
  запису установи (`30`) `OPERATIONS.md` радить `-Action Set`, а не
  `Ensure`. Runtime не змінено.
- **Runtime Maintenance загорнуто в одну функцію — поведінка не змінилась.**
  Тіло `modules/BRAVO.Maintenance/BRAVO.Maintenance.Runtime.ps1` тепер живе
  у функції `Invoke-BRAVOMaintenance` з invocation guard наприкінці файлу —
  той самий патерн, що `BRAVO.Health.Runtime.ps1` (`Invoke-BRAVOHealth`).
  Для оператора нічого не змінилось: ті самі параметри (включно з alias
  `-ArchivLims`), коди завершення, кроки `[1/8]`…`[8/8]`, відновлення служб у
  `finally`, пауза `-NoPause` і вивід. Guard передає функції лише справді
  задані параметри (`$PSBoundParameters`), тож `-AutoShutdown` і
  `-ArchiveAfterMaintenance` з командного рядка, як і раніше, мають
  пріоритет над конфігурацією, а незадані беруться з неї. Дві правки в
  тілі зберігають наявну поведінку: сирий режим повідомлень і шлях журналу
  `$LOG_FILE` тепер явно пишуться в `$script:` — інакше валідація
  конфігурації побачила б сирий замість ефективного режиму (з
  `-DisableAllSlack`/`-EnableAllSlack`), а вивантаження власного журналу
  Maintenance на SFTP мовчки перестало б працювати. Dot-source файлу тепер
  лише визначає функцію й нічого не виконує.

  **Валідація.** Нові перевірки `BRAVO_SELF_TEST.ps1`:
  `Console/MaintenanceRuntimeWrappedInFunction` (AST: на верхньому рівні
  лише обгортка й guard, кожен `exit` — усередині обгортки, `param()`
  функції тотожний `param()` скрипта, guard викликає
  `Invoke-BRAVOMaintenance @PSBoundParameters`, тіло не пише без scope
  імен, які файл використовує через `$script:` чи
  `Get-Variable -Scope Script`),
  `Console/MaintenanceRuntimeGuardForwardsBoundParametersOnly` (проба з
  реального тексту файлу: до й після обгортання однакові ключі
  `$PSBoundParameters` і значення параметрів),
  `Console/MaintenanceRuntimeDotSourceDefinesWithoutRunning` і
  `Console/MaintenanceRuntimeDirectInvocationRunsBody` (дочірній процес).
  Перевірку порядку
  `Maintenance/LegacySweepDependencyFunctionsDefinedBeforeTopLevelInvocation`
  оновлено: оператори обгортки вважаються верхнім рівнем тіла.
- **Maintenance: перевірка before/after-архівів реставрації моделі тепер
  зосереджена в одному місці й завжди включає 7z t (T004/F002).**
  `Verify-Backup` раніше лише записував `.sha512` і повертав успіх для будь-
  якого наявного файлу; перевірку цілісності 7-Zip окремо виконував кожен
  call site. Тепер `Verify-Backup` сам виконує канонічну перевірку 7-Zip
  (`Test-SevenZipArchiveIntegrity` з `BRAVO.ArchiveHelpers`, та сама, що в
  Archive) і пише `.sha512` лише для перевіреного архіву; пошкоджений
  архів, невірний пароль, збій або відсутність 7-Zip дають збій
  (fail-closed) без `.sha512`.

  **Для оператора.** Пошкоджений before/after-архів і раніше зупиняв
  реставрацію / не давав маркера успіху — ця поведінка не змінилась, а
  7z t, як і раніше, виконується один раз на архів (тривалість вікна
  реставрації не зростає). Змінився лише текст ERROR/Slack-сповіщення
  для архіву перед реставрацією: замість двох окремих повідомлень
  («не пройшов перевірку 7-Zip» / «не вдалося створити SHA512») тепер
  одне — «не пройшов перевірку (7z t або SHA512)»; точна причина — у
  попередніх рядках журналу.
  Додатково `Verify-Backup` тепер тримає контракт «`.sha512` лише для
  перевіреного архіву» і при збої ПІСЛЯ успішного 7z t (не пораховано або
  не записано SHA512): повертає збій, виставляє `criticalErrorOccurred`
  (call sites виставляли його й раніше — для прямого виклику це нове) і
  прибирає напівзаписаний `.sha512`; застарілий `.sha512` поруч із архівом,
  що не пройшов 7z t, також видаляється. Класифікація
  `restoreIntegrityFailed`/`restoreArchiveFailed` лишається за call site.
- **Runtime Archive загорнуто в одну функцію — поведінка не змінилась.**
  Тіло `modules/BRAVO.Archive/BRAVO.Archive.Runtime.ps1` тепер живе у
  функції `Invoke-BRAVOArchive` з invocation guard наприкінці файлу — той
  самий патерн, що `BRAVO.Health.Runtime.ps1` (`Invoke-BRAVOHealth`). Для
  оператора нічого не змінилось: ті самі параметри, коди завершення
  (зокрема наявні `exit 1`), пауза `-NoPause`, вивід і фінальна
  Operations-подія. Єдина правка в тілі — початкове значення режиму
  сумісності тепер явно пишеться в `$script:`, щоб рядок «Режим
  сумiсностi» в журналі й надалі показував фактичний режим, визначений
  перевіркою сумісності. Dot-source файлу тепер лише визначає функцію й
  нічого не виконує — це передумова для оркестраційних тестів Archive.

  **Валідація.** Нові перевірки `BRAVO_SELF_TEST.ps1`:
  `Console/ArchiveRuntimeWrappedInFunction` (AST: на верхньому рівні лише
  обгортка й guard, кожен `exit` — усередині обгортки, guard передає рівно
  параметри `param()` скрипта, тіло не пише без scope імен, які файл
  використовує через `$script:`),
  `Console/ArchiveRuntimeDotSourceDefinesWithoutRunning` і
  `Console/ArchiveRuntimeDirectInvocationRunsBody` (дочірній процес:
  dot-source не виконує тіло; production-шлях
  `Invoke-BRAVOArchiveEntrypoint` з явно вказаним відсутнім `-ConfigPath`
  виконує тіло й повертає той самий код, що й раніше).
- **Runtime DataRestore загорнуто в одну функцію — поведінка не змінилась.**
  Тіло `modules/BRAVO.DataRestore/BRAVO.DataRestore.Runtime.ps1` тепер живе
  у функції `Invoke-BRAVODataRestore` з invocation guard наприкінці файлу —
  той самий патерн, що вже має `BRAVO.Health.Runtime.ps1`
  (`Invoke-BRAVOHealth`). Для оператора нічого не змінилось: ті самі
  параметри, коди завершення, пауза `-NoPause` і вивід. Dot-source файлу
  тепер лише визначає функції й нічого не виконує — це передумова для
  оркестраційних тестів DataRestore (відновлення служб і звільнення lock-а
  при збої).

  **Валідація.** Нові перевірки `BRAVO_SELF_TEST.ps1`:
  `Console/DataRestoreRuntimeWrappedInFunction` (AST: кожен `exit` і
  зовнішній `try/finally` — усередині обгортки, guard передає рівно
  параметри `param()` скрипта),
  `Console/DataRestoreRuntimeDotSourceDefinesWithoutRunning` і
  `Console/DataRestoreRuntimeDirectInvocationRunsBody` (дочірній процес:
  dot-source не виконує тіло; production-шлях
  `Invoke-BRAVODataRestoreEntrypoint` з явно вказаним відсутнім
  `-ConfigPath` повертає контрактний exit 30).
- **Архіви, що відкриваються лише через legacy BOM-fallback пароля, тепер
  дають попередження, а не тихий успіх.** Архів, зашифрований паролем із
  BOM-префіксом (U+FEFF), — так пароль потрапляв у 7-Zip під
  UTF-8-консоллю (`chcp 65001`) не лише у версіях до 5.2.0, а й у 5.2.x —
  відкривається сумісним fallback-ом. Раніше Archive, Maintenance,
  Data Restore і Restore Drill при цьому завершувались кодом 0 без
  жодного сліду для оператора.

  **Що бачить оператор.** Для кожного такого архіву в журналі з'являється
  WARNING з іменем файла (пароль не журналюється). Прогін завершується
  кодом 10 (`SuccessWithWarnings`) — гірший код, якщо він уже є, не
  знижується. Надсилається **одне** попередження на прогін (не на кожен
  архів) з переліком архівів (до 10 імен, решта — у журналі) і підказкою.
  У Restore Drill це окремий WARN-результат «Legacy BOM-пароль», тому
  прогін із таким архівом не оновлює `LastVerifiedAt`. У Maintenance,
  якщо прогін уже має критичні помилки, фінальне сповіщення лишається
  критичним, а перелік таких архівів — лише в журналі.

  **Що робити.** Дані в цих архівах читаються. Створіть нові резервні
  копії цих даних поточною версією BRAVO і переконайтеся, що прогін, який
  їх відкриває, завершується без цього попередження. Старі архіви не
  видаляйте, доки нова копія не пройде перевірку цілісності.
- **Стан реставрації та запусків завдань більше не спотворюється і не
  обривається при збої запису.** `BRAVO_RESTORE_STATE.json` (Maintenance) і
  `BRAVO_TASK_EXECUTION_STATE.json` (Maintenance і Archive) у
  `%ProgramData%\BRAVO\State` тепер читаються явно як UTF-8: у Windows
  PowerShell 5.1 вони читались у кодуванні ANSI, тож кирилиця в причині
  реставрації (`Reason`) спотворювалась і з кожним наступним записом
  спотворювалась далі. Запис тепер атомарний: новий вміст спершу
  повністю пишеться в тимчасовий файл поруч і лише потім підміняє
  попередній, тож kill процесу чи помилка запису (наприклад, брак місця)
  посеред запису лишають попередній стан цілим замість порожнього чи
  обірваного JSON (раніше такий файл далі трактувався як «стану немає», включно з
  тижневою квотою реставрації). Кодування файлів (UTF-8 без BOM) і
  поведінка на вже пошкодженому файлі не змінились. Примусового скидання
  на диск (write-through) немає, тож від раптової втрати живлення
  гарантія лише та, яку дає файлова система.
- **`BRAVO_DATA_RESTORE` тепер блокується на непідтримуваній ОС так само,
  як Archive, Health і Maintenance.** Раніше відновлення даних не
  перевіряло рівень підтримки ОС узагалі: на `Unsupported` системі
  (Windows 7/Server 2008 R2, PowerShell 3.x) воно запускалося без
  блокування й без запису рівня в журнал, всупереч розділу 1 README.md.

  Тепер на старті (до operation lock і будь-яких дій) DataRestore пише в
  журнал рівень підтримки, версію ОС, build, PowerShell і .NET. На
  `Unsupported` запуск завершується кодом `30` (InvalidConfiguration) —
  зокрема й read-only `-ListGenerations`, як і Health; свідомий обхід —
  `BRAVO_ALLOW_UNSUPPORTED_OS=1` (прогін продовжується з попередженням).
  На `Legacy best-effort` (Server 2012 R2/2016) повідомлення лише
  інформаційне й на код завершення не впливає.

  **Наслідок для аварійного відновлення.** На `Unsupported` хості (старий
  або тимчасовий замінний сервер із Windows 7/Server 2008 R2 чи
  PowerShell 3.x) відновлення даних тепер не запуститься. Якщо відновлювати
  треба саме там і іншого хоста немає, свідомо встановіть
  `BRAVO_ALLOW_UNSUPPORTED_OS=1` у середовищі цього запуску й приберіть
  після відновлення. Див. OPERATIONS.md, код `30`.
- **Maintenance більше не ескалює SuccessWithWarnings (exit 10) від
  BRAVO_ARCHIV у критичну помилку.** Раніше будь-який ненульовий код
  дочірньої архівації після maintenance, включно з 10 (архів створено, але
  з попередженнями), записувався як ERROR, і весь прогін Maintenance
  завершувався кодом 60 (`MaintenanceFailed`) зі статусом «ПОМИЛКА».

  Тепер код 10 фіксується як WARNING: операція «Архівація після
  maintenance» показує WARN з поясненням «BRAVO_ARCHIV завершився з
  попередженнями (код 10 — SuccessWithWarnings)», а прогін завершується
  кодом 10 (`SuccessWithWarnings`), якщо інших помилок не було. Код 0 і
  будь-який інший ненульовий код обробляються як і раніше.
- **Пароль 7-Zip тепер доходить без BOM і на хостах з UTF-8-кодуванням
  вводу консолі.** Гарантія 5.2.0 «пароль у stdin без BOM» на хостах, де
  кодова сторінка вводу консолі — UTF-8 (`chcp 65001`), фактично не
  виконувалась: .NET Framework записував BOM у stdin дочірнього процесу
  ще в момент запуску, до самого пароля (Windows CI зафіксував
  `EF BB BF` + пароль + CRLF). На хостах з cp866/cp1251 BOM не
  з'являвся, і для них нічого не змінюється.

  Тепер кожен процес BRAVO, що отримує дані через stdin (7-Zip для
  створення, перевірки, розпакування й листингу архівів, архівація в
  `BRAVO_MAINTENANCE.ps1`), запускається через канонічний
  `Start-BRAVOProcessWithBomFreeInput` (`BRAVO.Compatibility`) і отримує
  рівно передані байти. Якщо кодування вводу консолі має BOM і тимчасово
  замінити його неможливо, запуск відмовляє з явною помилкою замість
  передачі пароля з BOM.

  Архіви, створені на таких хостах з BOM-префіксом у паролі (до 5.2.0 і
  у 5.2.x), і далі відкриваються через наявний legacy BOM fallback
  (`LegacyBomPasswordFallbackUsed`) — тепер уже як fallback, а не з
  першої спроби, тож для них з'являтиметься його попередження. Поведінку
  самого fallback не змінено; політика щодо нього — окреме рішення
  власника (T006).

- **BRAVO_ARCHIV передає пароль архіву 7-Zip без BOM (T005).** Щоденний
  архів (`New-Archive`) був останньою production-точкою, що писала пароль у
  stdin 7-Zip напряму (`StandardInput.WriteLine`). Коли кодова сторінка
  вводу консолі — UTF-8 (chcp 65001), .NET Framework додавав перед паролем
  BOM, і 7-Zip шифрував архів паролем «U+FEFF + пароль». Тепер пароль
  передається канонічним `Write-BRAVOProcessInputText` (UTF-8 без BOM),
  як уже роблять Maintenance, DataRestore і перевірки цілісності.

  **Наслідок для наявних архівів.** Архіви BRAVO_ARCHIV, створені до цього
  виправлення під UTF-8-консоллю, зашифровані паролем «U+FEFF + пароль»:
  ручне розпакування 7-Zip звичайним паролем для них завершиться
  «Wrong password». Штатні перевірка цілісності й розпакування BRAVO
  (`Invoke-BRAVOSevenZipIntegrityTest` / `Invoke-BRAVOSevenZipExtraction` —
  DataRestore, restore drill) мають одну повторну спробу з BOM-префіксом і
  такі архіви відкривають. Подальша політика щодо цих архівів — окреме
  рішення власника (T006).

  **Валідація.** Нові перевірки self-test: точні байти stdin від
  `Write-BRAVOProcessInputText` (без BOM, CRLF, EOF), канонічний виклик у
  `New-Archive` і заборона прямого `StandardInput.Write`/`WriteLine` у
  production-коді.

- **`BRAVO_ARCHIV.ps1 -NoSlack` більше не дозволяє вбудованій перевірці
  стану резервних копій надсилати повідомлення.** Раніше прапорець діяв лише
  на повідомлення самого архіватора: крок «Перевірка резервних копій»
  (Health) після бекапу запускався без нього й міг надіслати Slack-
  повідомлення, хоча оператор явно заборонив їх для цього запуску. Тепер
  `-NoSlack` поширюється і на цей крок. Запуск без `-NoSlack` поводиться
  так само, як раніше.
- **Сповіщення Slack/Discord більше не губляться через короткочасні збої
  сервера webhook (T031).** Раніше обмежений повтор відправки працював лише
  для HTTP 429 (rate limit), а тимчасові відповіді 500/502/503/504 (збій або
  перевантаження Slack/Discord чи їхнього Cloudflare-фронту) одразу давали
  помилку і сповіщення не доходило. Тепер ці статуси повторюються за тією
  самою політикою, що й 429: максимум 4 спроби сумарно, пауза 1/2/4 с, а для
  503 — `Retry-After` сервера (не більше 30 с).

  501, 505, інші 5xx і всі 4xx, крім 429, як і раніше, не повторюються. Якщо
  всі спроби вичерпано, помилка називає конкретний HTTP-статус і кількість
  спроб (напр. `HTTP 503 після 4 спроб`).

  **Свідомий компроміс.** POST вебхука не ідемпотентний: відповідь 502/504
  від проміжного фронту може прийти вже після того, як Slack/Discord
  прийняв повідомлення. Тоді повтор дає дубль цього повідомлення (для
  довгих повідомлень — дубль окремої частини). Дубль сповіщення вважається
  прийнятнішим за втрачене.
- **TLS 1.2 більше не вимикає інші протоколи, дозволені хостом.** Старт
  `BRAVO_MAINTENANCE` і `BRAVO_DATA_RESTORE`, а також перевірка webhook-ів
  у `BRAVO_DRY_RUN.ps1` не перезаписують `SecurityProtocol` процесу
  значенням «лише TLS 1.2», а ДОДАЮТЬ TLS 1.2 до вже явно ввімкнених
  протоколів (наприклад, TLS 1.3) — так, як це вже робили інші компоненти
  й deploy-скрипти (канонічний `Enable-BRAVOTls12`). Якщо в процесі вже
  ввімкнено TLS 1.3, webhook-сповіщення цих компонентів більше не
  обмежуються TLS 1.2.

  Self-test поведінково перевіряє кожну точку ввімкнення (попередній
  прапор зберігається, TLS 1.2 додається), а AST-guard
  `StaticAnalysis/SecurityProtocolAssignmentsAreAdditive` блокує пряме
  присвоєння `[Net.ServicePointManager]::SecurityProtocol` у production-коді.

  **Обмеження (свідомо прийняте рішення власника).** Раніше ці два runtime
  примусово залишали в процесі лише TLS 1.2. Тепер вони лише додають
  TLS 1.2, тож протоколи, які хост уже вмикає за замовчуванням, лишаються
  дозволеними. На старих хостах .NET 4.5/4.6 без `SchUseStrongCrypto`
  дефолт — `Ssl3, Tls`, тому SSL 3.0 і TLS 1.0 там лишаються ввімкненими
  для HTTPS-з'єднань Maintenance і DataRestore. Практичний ризик низький:
  endpoints сповіщень і Operations приймають лише TLS 1.2+, тож з'єднання
  все одно встановлюється по TLS 1.2. Щоб прибрати застарілі протоколи на
  такому хості, увімкніть `SchUseStrongCrypto` у реєстрі .NET Framework.
- **Maintenance: успішне сповіщення (`NotificationMode=all`) більше не
  залежить від PowerShell 5.0+.** Блок «Виконано» успішного звіту
  будувався через статичний конструктор `[T]::new()`, якого немає в
  PowerShell 3.0/4.0, хоча маніфести модулів декларують
  `PowerShellVersion = '3.0'`. На такому хості обслуговування падало б
  саме в момент надсилання успішного звіту — у рідкісній гілці, яку
  звичайні прогони не зачіпають. Тепер використовується `New-Object`;
  вміст і порядок рядків сповіщення не змінились. Те саме виправлено в
  операторському acceptance-скрипті
  `ci\acceptance\Test-BRAVOVSSSingleVolumeAcceptance.ps1`, що входить
  у release-пакет.

  **Захист від повернення.** `ci\Test-BRAVOForbiddenPattern.ps1` і
  self-test (`StaticAnalysis/NoStaticNewConstructorInProductionCode`)
  тепер відхиляють будь-який виклик `::new()` у production PowerShell-коді
  (усе, крім self-test-набору). Пошук іде за синтаксичним деревом, тому
  згадки в коментарях і рядках не спрацьовують. Питання мінімальної
  підтримуваної версії PowerShell (3.0 чи 5.1) цим не вирішується.
- **Governance-перевірки workflow охоплюють усі `.github/workflows`, а не лише
  `ci.yml`; `release-artifact.yml` більше не містить кирилиці у `run:`.**
  `StaticAnalysis/CiRunBlocksAreAsciiOnly` і `StaticAnalysis/ActionsPinnedToCommitSha`
  тепер перебирають кожен `*.yml`/`*.yaml` у `.github/workflows` (перелік
  динамічний, порожній або неповний перелік — провал). Перевірка ASCII
  ловить будь-який не-ASCII символ у виконуваному рядку, а не лише кирилицю:
  у кодовій сторінці ANSI тире чи літера «є» стають типографськими лапками,
  які PowerShell сприймає як межу рядка.

  **Що було не так.** П'ять повідомлень у кроці «Прикріплення до GitHub
  Release» `release-artifact.yml` були кирилицею. GitHub Actions пише `run:`
  у файл без BOM, і Windows PowerShell 5.1 (`shell: powershell`) читає його в
  ANSI; модельне декодування показує, що зсунуті лапки ковтали `exit 1` у
  гілці «опублікований тег зібрано з іншими байтами» — тобто захист #151
  міг не спрацювати. Workflow запускається лише від тега, тому жоден
  PR-прогін цього не бачив. Тексти повідомлень переведено на ASCII (англійською);
  логіка, умови, коди виходу й політика релізу не змінювались.

- **Документацію звірено з кодом, а self-test ловить биті посилання,
  застарілі назви функцій, шляхи, модулі й номери розділів (T027, аудит
  5.2.4).** Свіжа інвентаризація всіх 38 tracked `*.md` на `developer`
  знайшла одне механічно перевірюване биття — `SECURITY.md` називав
  функцію SFTP-перевірки `BRAVO_DRY_RUN.ps1` старою назвою
  `Test-SftpReadOnlyAccess` замість `Test-SftpDestinationAccess`; решту
  виправлень знайдено звіркою тексту з кодом:
  - `SECURITY.md`: файл стану захисту від відкату версії лежить у
    `C:\ProgramData\BRAVO\State\BRAVO_VERSION_STATE.json`, а не в `LOGS`.
  - `OPERATIONS.md`: before-архів реставрації MODEL для ручного
    відновлення лежить у `<BackupRoot>\MODEL\`, а не в `<ArchiveRoot>`
    (поняття `ArchiveRoot` прибрано).
  - `README.md`, розділ 8: таблиця Планувальника перелічує всі шість
    завдань `BRAVO_TASKS_INSTALL.ps1`, а не три — додано
    `BRAVO_RESTORE_VERIFY`, `BRAVO_RESTORE_RECOVERY` (лише профіль
    робочого часу) і `BRAVO BAZA Synchronization` (лише з BAZA SFTP).
  - `RELEASE_CHECKLIST.md`: release artifact уже збирає workflow
    `release-artifact`, а restore drill уже входить до типового набору
    завдань — обидва пункти більше не значаться неавтоматизованими.

  Нові перевірки фрагмента Governance розрізняють рід посилання:
  `Documentation/RelativeLinksResolve` — навігаційні посилання (з
  заголовком у `"…"`, `'…'` чи `(…)`), `#якорі` ATX- і Setext-заголовків
  та мітки `[текст][мітка]` в усіх tracked `*.md`, включно з історичними;
  `Documentation/InlineReferencesResolve` — функції `Verb-Noun` (лише
  оголошені в робочому коді, не stub-и self-test-ів), шляхи репозиторію
  (зокрема `скрипт.ps1 -Аргумент` і `*.json`) й модулі `BRAVO.*` в
  inline-коді живих документів
  (історичні CHANGELOG/ROADMAP/`docs/`, fenced-приклади,
  placeholder-и й runtime-шляхи не перевіряються за побудовою);
  `Documentation/InlineReferenceExceptionsAreCurrent` — реєстр
  історичних/запланованих/зовнішніх згадок із категоріями не накопичує
  мертвих записів; `Documentation/SectionNumberReferencesResolve` —
  «розділ N» (і кожен номер переліку «розділи 2 і 5.3») з явно названим
  документом і `§N` ведуть на єдиний наявний розділ. Кожна перевірка повідомляє `файл:рядок` і має негативний
  контроль на фікстурі (`...CheckIsMeaningful`).

  Усі перевірки читають документи не як сирий текст, а через спільний
  шар розбору Markdown за семантикою рендера GitHub: fenced-блоки ```` ``` ````
  і `~~~` (зокрема з відступом пункту списку, у цитаті й вкладені),
  HTML-коментарі (у рядку й багаторядкові), inline-код із будь-якою
  довжиною серії бектиків і backslash-екранування (`\[`, `` \` ``) не
  рендеряться й не перевіряються; абзац і його inline-розбір
  закінчуються на заголовку, лінії, новому пункті списку чи цитаті;
  текст посилання може мати довільну вкладеність дужок; `?запит` у цілі
  відкидається; якір — slug заголовка (зокрема в цитаті чи пункті
  списку) за алгоритмом GitHub: вміст inline-коду в заголовку
  літеральний, HTML-сутності декодуються, суфікси дублікатів `-1`, `-2`
  резервуються серед усіх уже виданих якорів — або явний `<a id|name>`
  у будь-якому синтаксисі атрибутів, з яким фрагмент звіряється з
  урахуванням регістру. Функцією вважається кожне перше слово
  inline-коду форми `Дієслово-Іменник` (зокрема `ConvertFrom-…`),
  незалежно від Get-Verb і від того, які функції є в дереві сьогодні;
  зовнішні cmdlet-и й слова з дефісом, що не є командами, — лише через
  реєстр винятків (категорії Cmdlet / NotCommand); у `& Fn` і
  `pwsh -File шлях` перевіряється викликане. Модуль може мати кілька
  компонентів — каталог `modules/<назва>` або вкладений файл модуля
  (`BRAVO.DataRestore.MatrixTest`, `BRAVO.Configuration.Schema`); URL-и
  й абсолютні шляхи в inline-коді не є шляхами репозиторію, а `#якір`
  після шляху відкидається. Reference-визначення розпізнаються й у
  цитаті чи пункті списку, виноски `[^1]` посиланнями не є, а
  `[текст][мітка]` без визначення (у CommonMark — звичайний текст)
  вважається битим лише для мітки-слова, тож `$m[0][1]` чи `[A-Z][a-z]+`
  у прозі не ловляться. Явний якір — `id` будь-якого тегу (`<h2 id>`)
  чи `<a name>`; багаторядковий Setext-заголовок і reference-посилання
  в заголовку дають slug як на GitHub. Номер розділу може бути
  записаний inline-кодом (`OPERATIONS.md`, розділ `40`) чи з дужкою
  (`## 5)`), а назва документа — посиланням (`розділ 10
  [README.md](README.md)`): тоді перевіряється ціль посилання відносно
  документа, а не текст. Розширення `.md` порівнюється без урахування
  регістру всюди (GitHub рендерить і `GUIDE.MD`). Кожне правило
  розбору має на фікстурі пару «бите посилання ловиться / сусідній
  валідний чи нерендерний випадок — ні» і мутаційно перевірене; те, що
  шар свідомо не моделює, перелічено в коментарі до нього. Новий розбір
  виявив у живих документах приклади зовнішніх cmdlet-ів `Get-Service`,
  `Get-CimInstance`, `Select-String` і `ConvertTo-SecureString` — їх
  внесено до реєстру винятків із категорією Cmdlet.

- **Config V2 cutover: `BRAVO.config` прибрано з нормального production-
  runtime і з release-пакета (issue #216).** Owner-мандат (2026-09-24/26):
  у версії 5.3 `BRAVO.config` не повинен читатися, шукатися, виконуватися
  чи мовчки підхоплюватися нормальним виконанням взагалі — легітимні
  винятки лишаються лише для міграції 5.2→5.3, міграційних тестів/
  фікстур, доказів паритету й історичної документації. Це замінює цільову
  «двошарову, постійну» модель рішення власника D2 (2026-09-14, див.
  `docs/design/BRAVO_CONFIGURATION_V2_COMPLETION.md`), де `BRAVO.config`
  мав лишатися опціональним DATA-only шаром назавжди.

  **Що змінено в рантаймі.** Усі 4 канонічні production-runtime
  (Archive/Health/Maintenance/DataRestore) і 10 operator-entrypoint-ів
  передають новий прапорець `-DisallowLegacyPrimaryAutoDetect` у
  `Import-BravoConfiguration` (`BRAVO_CONFIG_LOADER.ps1`): `BRAVO.config`,
  знайдений лише тому, що він фізично лежить за auto-derived шляхом
  (оператор не запитував його явним `-ConfigPath`), більше не
  підхоплюється мовчки — діють built-in дефолти + `BRAVO.local.config`.
  Явний `-ConfigPath` лишається авторитетним наміром оператора і не
  блокується (потрібен для migration-tooling — `deploy\Get-BRAVOConfigSiteDelta.ps1`,
  `deploy\Update-BRAVOServer.ps1`). Кореневий `BRAVO.config` прибрано зі
  staged-комплекту й не відстежується git; точний історичний текст
  збережено побайтово як `selftest/fixtures/BravoConfigLegacyFrozen.config`
  для CI-паритету й forbidden-pattern перевірок.

  **Валідація.** `BRAVO_SELF_TEST.ps1` зелений на новому контракті;
  `ci/Test-BRAVOConfigFoundationParity.ps1` і суміжні parity-harness'и
  перенесено на заморожений фікстурний файл замість кореневого.

- **Ідентифікатори реальних серверів і установи прибрано з репозиторію.**
  Функціональних змін немає: у коді всі згадки були **коментарями**, а в
  self-test — фікстурними значеннями, і всі парні твердження оновлено
  разом із ними.

  **Що саме прибрано.** Назва production-сервера (16 файлів), назва
  установи разом із її кодом (7 місць у `CHANGELOG.md` і трьох
  документах `docs/`), внутрішні IP-адреси й **публічна** IP-адреса
  майданчика у фікстурах сповіщень. Останнє було найчутливішим: публічна
  адреса ідентифікує зовнішню точку входу.

  **Чим замінено.** Нейтральною роллю — «production-сервер парку» у прозі
  й «сервер парку» в коментарях коду, щоб не ламати ширину рядка. Роль
  зберігає технічний сенс кожного коментаря: чому цей тест існує і який
  реальний дефект він ловить, лишається зрозумілим без назви хоста.
  IP-адреси замінено на діапазони з RFC 5737 (`192.0.2.0/24`,
  `198.51.100.0/24`), призначені саме для документації.

  **Перший прохід був неповним — знайдено на рев'ю.** Пошук за точними
  рядками пропустив дві похідні форми: транслітерацію назви установи в
  іменах архівів (`<archivePrefix>_…`) і назву облікового запису завдань,
  утворену від імені сервера. Обидві прибрано; повторний скан веде пошук
  регістронезалежно й за транслітераціями, а не лише за кириличним
  написанням.

  **Межа, про яку треба знати.** Зміна стосується робочого дерева. Git-
  історія лишається недоторканою: прибрані рядки й далі видно через
  `git log -p`. Переписування історії не виконувалось свідомо — воно
  зробило б недосяжними `sourceCommit` усіх версій у `VERSION.json`,
  зламало б `BaseRef` parity harness і не перемістило б теги, захищені
  ruleset-ом.

- **Порівняння знімків ефективної конфігурації полагоджено — три дефекти,
  через які доказ міграції був недосяжним або хибним (#154).** Знайдено на
  рев'ю #203 уже після мержу.

  **Масив словників завжди звітував відмінність.** Гілка колекцій у
  `Test-BRAVOConfigurationValueEquality` рекурсувала в саму себе, а та
  **безумовно** повертала `$false` для будь-якого словника. Оскільки
  `$global:archiveDefinitions` — масив із трьох hashtable, два **ідентичні**
  знімки ніколи не могли зійтись: інструмент порівняння виходив з кодом 1
  завжди. Додано структурне порівняння словників усередині колекцій;
  приховати справжню відмінність воно не може — звіряються і набір ключів,
  і кожне значення. Верхньорівнева відмова для словника лишилась як була:
  там вона свідома.

  **Масиви втрачали форму при конвертації.** `return @(...)` віддає масив
  у pipeline, а pipeline його розгортає: одноелементний масив ставав
  скаляром, порожній — нічим. Тобто міграція, що перетворила `@('F:\')` на
  `'F:\'`, виглядала б у порівнянні **ідентичною**, і інструмент звітував
  би `[SUCCESS]` про зміну типу значення — рівно те, заради чого він існує.
  Виправлено поверненням `,$array`.

  **Приведення типів ховало справжні зміни.** Оператори PowerShell
  вважають `$true` рівним `1`, а `30` рівним `'30'`. Для доказу міграції
  це дірка: значення, що змінило тип, лишалось би «незмінним», і
  інструмент звітував би `[SUCCESS]`. Канонічний компаратор тепер звіряє
  КАТЕГОРІЮ типу перед значенням. Саме категорію, а не `GetType()`: усі
  цілі й дробові — одне число, інакше `Int32` проти `Int64` (звичайна
  різниця між значенням у пам'яті й ним же після JSON-циклу) давала б
  хибну відмінність на двох ідентичних знімках. Перевірка лише **додає**
  відмінності й ніколи не ховає наявних — безпечний напрямок; побічно
  вона робить суворішим і `deploy\Get-BRAVOConfigSiteDelta.ps1`, який
  раніше не показував оператору зміну типу site-значення.

  **Відкат пілота більше не падає на відсутньому site-файлі.** Якщо
  звірка на Кроці 2 не відібрала жодного значення, `BRAVO.local.config`
  не створювався взагалі — і гілка маркера `.absent` викликала
  `Remove-Item -ErrorAction Stop` на файлі, якого немає. Відкат обривався
  вже ПІСЛЯ відновлення primary-шару й ДО верифікації SHA-256, хоча
  відсутність тут є вже потрібним станом, а не помилкою. Додано
  `Test-Path` і явну зупинку на випадок, коли в `$backupDir` немає ані
  копії site-файла, ані маркера його відсутності: раніше така
  неоднозначність мовчки лишала site-шар у мігрованому стані.

  Решту дефектів runbook, знайдених на тому ж рев'ю, вже закрив
  незалежний перегляд Кроку 2а (#207): резервна копія обох шарів до
  першого запису, одноразовий каталог доказів і верифікація відновлення
  за `backup-manifest.json`.

  Регресії: `Delta/ArraysOfDictionariesCompareStructurally` — з двома
  позитивними контролями (змінене значення й зайвий ключ мусять лишатись
  видимою відмінністю); `Delta/TypeChangeIsNotHiddenByCoercion` — чотири
  позитивні випадки плюс негативний контроль `Int32`/`Int64`, без якого
  фікс «полагодив» би проблему ціною завжди червоного порівняння.
- **Ефективна конфігурація отримала канонічний знімок і доказове
  порівняння (#154, підготовка pilot migration)** — новий доменний модуль
  `BRAVO.Configuration.Snapshot`, прапорець `BRAVO_CONFIG_TEST.ps1
  -FullGraph` і `deploy\Compare-BRAVOConfigEffectiveSnapshot.ps1`.
  **Поведінка наявних шляхів не змінюється**: без `-FullGraph` вивід
  `BRAVO_CONFIG_TEST.ps1` той самий, що й раніше.

  **Навіщо.** Критерій приймання міграції site-значень — «ефективні
  значення не змінились» — був недоказовим. Ефективна конфігурація це 77
  іменованих `$global:`-змінних, а єдиний серверний інструмент показував
  п'ять із них (корені + режим завантаження). Parity harness бачить
  повний граф, але він git-залежний і підмінює `LIMSRoot`/`BackupRoot`
  фікстурними шляхами — на сервері не запускається взагалі. Тобто пілот
  можна було виконати, але не можна було **прийняти**.

  **Перелік імен переїхав до канонічного власника.** Він жив літералом
  усередині `ci\Test-BRAVOConfigFoundationParity.ps1`; поки споживач був
  один, це було нормально. Тепер споживачів два, і дві копії переліку
  означали б, що доказ паритету в CI і доказ міграції на сервері мовчки
  дивляться на різні графи. Перелік і порядок імен перенесено **без
  змін**, тож поведінка harness-а збережена; `Snapshot/ParityHarnessUsesCanonicalList`
  не дає повернути літерал назад.

  **Механіка зчитування в harness лишилась дубльованою — свідомо.**
  BEFORE-бік виконується в дереві `42cf9ad`, де цього модуля ще не існує;
  імпортувати модуль з AFTER-дерева в BEFORE-захоплення означало б внести
  код «після» у знімок «до», тобто знецінити сам characterization-тест.
  Спільним лишився тільки перелік імен, який параметризується ззовні.

  **Відсутнє поле відрізняється від `$null`.** Маркер `<<ABSENT>>` — рядок,
  а не `$null`, бо `$null` є легальним значенням конфігурації: інакше
  зникнення значення читалося б як «поле дорівнює `$null`» і проходило б
  як PASS.

  **Порівняння не заводить другої політики.** Обхід графа виконує
  канонічний `Compare-BRAVOConfigurationGraph`; у `deploy`-скрипті лише
  нормалізація JSON у hashtable (`ConvertFrom-Json -AsHashtable` у Windows
  PowerShell 5.1 немає) і поіменна класифікація полів, які міграція
  змінює **за визначенням** — вони описують джерело конфігурації, а не
  значення. Вузол метаданих навмисно не заглушено цілком: версія
  комплекту в ньому якраз мусить лишитись незмінною.

  Процедура пілота — `docs/BRAVO_CONFIG_V2_PILOT_MIGRATION_RUNBOOK_20260916.md`.
  Доказом міграції є порівняння A ↔ C (до міграції проти стану без
  `BRAVO.config`), а не A ↔ B. **На жодному сервері ще не виконувалась.**

- **Шлях до legacy `BRAVO.config` у self-test має одного власника
  (#154, підготовка до B4-2)** — `Get-BRAVOSelfTestLegacyConfigPath` /
  `Get-BRAVOSelfTestLegacyConfigText`. **Поведінка не змінюється ані на
  байт**: повертається той самий кореневий файл.

  **Навіщо.** 19 місць у кореневому наборі й у п'яти фрагментах
  незалежно будували `Join-Path $root 'BRAVO.config'` — частина як базу
  для синтетичної фікстури, частина для статичних тверджень про вміст
  комплекту. Саме цей розсип і робив крок B4-2 («прибрати файл з
  пакета») заблокованим: він означав переписати фікстурну тканину
  **одночасно** зі зміною runtime-контракту й одночасно зі зламом
  parity harness — тобто три ризики в одній зміні.

  Тепер шлях знає рівно одна функція. Коли B4-2 прибере файл із пакета,
  зміниться **одне тіло функції**, а не 19 місць.

  **Чому не заморожена копія вже зараз.** Доки файл є в пакеті, фікстури
  мають читати саме його — інакше вони перестануть характеризувати те,
  що реально відвантажується, а розбіжність між копією й оригіналом
  ніхто не помітить. Копія — крок B4-2, не цей.

  **Класифікацію довелося поширити й на кореневий файл.** Перша редакція
  розвела клас B лише у фрагментах; у `BRAVO_SELF_TEST.ps1` п'ять
  тверджень про пакет (`ConfigSecurity/RepositoryConfigIsStrict`,
  перевірки retention, discovery, size-sanity і спільний
  `$bravoConfigText`) далі йшли через фікстурний accessor. Переведено всі
  п'ять. Клас A в корені лишився рівно двома фікстурами.

  Тепер **три** канонічні власники, кожен зі своєю долею на B4-2:
  legacy-фікстури → заморожений актив, конфігурація пакета → канонічні
  дефолти, операційний `-ConfigPath` → лишається як є. Тіла
  accessor-ів навмисно не делегують одне одному й текстуально різні:
  делегування відтворило б пастку, а однакові рядки guard не розрізнив би.

  **Заміна присвоєння зламала сусідній guard — виправлено.** Guard
  `Health/SelfTestDoesNotModifyAcl` шукав кінець dev.13-блоку за текстом
  присвоєння `$bravoConfigText = [IO.File]::ReadAllText(`. Коли це
  присвоєння перейшло на accessor, `IndexOf` почав знаходити **власний
  рядковий літерал цього ж guard-а** нижче за текстом, блок розтягувався
  на коментарі з назвами `Set-Acl`/`AddAccessRule`/`FileSystemAccessRule`
  — і guard падав детерміновано, у кожному прогоні. Межу переведено на
  виділений маркер-коментар `# END-MARKER: dev.13 ACL guard block
  boundary`, який не є кодом і тому не залежить від рефакторингу сусідніх
  присвоєнь. Перевірено симуляцією семантики `String.IndexOf` на
  фактичному файлі: до правки блок містив усі чотири заборонені назви,
  після — жодної, довжина блоку збереглася.

  Обіцянка «зміниться рівно одне тіло функції» стосується **споживачів**
  accessor-ів. Сам guard `Governance/LegacyConfigPathHasSingleOwner` на
  B4-2 **заплановано впаде**: перелік легальних місць читання кореневого
  `BRAVO.config` звузиться до одного, і його доведеться звузити й у
  guard-і. Це не прихована зв'язаність, а навмисна вимога рев'ю на зміну
  цього переліку.

  **Guard звіряв ім'я файлу регістрочутливо — дірка закрита.** Цільова ФС
  регістру не розрізняє, тож `Join-Path $root 'bravo.config'` читався б
  успішно, а статичні перевантаження `[regex]::Matches`/`IsMatch` за
  замовчуванням регістрочутливі — guard звітував би PASS при живій прямій
  залежності. Ім'я файлу тепер звіряється через `(?i:BRAVO\.config)` з
  обов'язковою межею `(?![A-Za-z0-9_])`, інакше збіг ловився б усередині
  `BRAVO.Configuration`. Порівняння рядків збігів переведено з `-eq` на
  `-ceq` з тієї самої причини.

  **Ім'я змінної навмисно лишилось регістрочутливим.** Прапорець `(?i)` на
  весь шаблон дає четвертий збіг —
  `$fixtureConfigPath = Join-Path $Root 'BRAVO.config'` у
  `New-BRAVOProductionConfigFixtureResult`, де `$Root` — **параметр
  функції** (тимчасовий fixture-корінь), а не корінь репозиторію. Тобто
  guard падав би на коректному коді. Конвенція файлу: `$root` —
  репозиторій, `$Root` — локальний параметр фікстури.

  **Твердження про пакет отримали власний accessor.** Клас B
  (`DiskSpace`, `Paths`, `BazaSync` — «у конфігурації немає
  `DiskSpacePolicyMode`» тощо) перевіряє **живий** стан того, що
  відвантажується, тоді як фікстурний accessor після B4-2 навмисно
  почне вказувати на **заморожений** актив. Якби вони ділили одну
  функцію, зміна її тіла мовчки перетворила б ці твердження на перевірку
  мертвого файлу: додавання `DiskSpacePolicyMode` у канонічні дефолти
  проходило б, доки заморожений актив без змін. Тому
  `Get-BRAVOSelfTestShippedConfigText` — окрема функція з тим самим
  тілом сьогодні й іншою долею на B4-2.

  **Guard звіряє не лише кількість, а й самі рядки збігів.** Двох
  входжень замало: прибрати одне легальне посилання й додати пряме
  читання деінде — лічильник лишився б 2, а guard звітував би PASS.

  **Дефолт `-ConfigPath` лишається окремим виразом.** Спершу я завів його
  на той самий accessor — і це була помилка проєктування: з `$ConfigPath`
  виводиться `$configRoot`, поруч з яким мусить лежати
  `BRAVO_CONFIG_LOADER.ps1`. На B4-2 accessor почав би повертати
  заморожений актив із `selftest\`, і весь набір упав би з
  «Configuration loader not found» ще до запуску suite-ів. Це різні
  відповідальності, тому в кореневому файлі два легальні посилання, і
  guard знає про обидва.

  Guard дивиться на **дві** форми прямої залежності: `Join-Path` і
  інтерполяцію кореня разом з іменем файлу. Друга форма пройшла повз
  першу редакцію guard-а — у `ConfigLoader` команда дочірнього процесу
  будувала шлях через вкладений вираз з екрануванням лапок, перевірка
  звітувала PASS, а пряме читання кореневого файлу лишалось. Знахідка
  code-review; точку переведено на accessor, шаблон розширено.

  Guard `Governance/LegacyConfigPathHasSingleOwner` тримає володіння: у
  `BRAVO_SELF_TEST.ps1` допускається рівно одне входження (тіло
  accessor-а), у фрагментах — жодного.

  Окремо лишається `ci\Test-BRAVOConfigFoundationParity.ps1`: він читає
  `BRAVO.config` з кореня **кожного** порівнюваного комплекту, що
  правильно за побудовою, і потребує власного рішення на кроці B4-2.

- **Провенанс артефакту звіряється за вмістом (#199)** —
  `ci\New-BRAVOReleaseArtifact.ps1` перед збиранням вимагає, щоб між
  `sourceCommit` і комітом спакованого ref-а відрізнялися **рівно**
  `VERSION.json` і `RUNTIME_MANIFEST.json`.

  **Корінь.** Форма `sourceCommit` і рівність `packageVersion` нічого не
  кажуть про вміст, а перештампування однієї версії — штатна практика
  (`5.1.0-dev.1` штампували 25 разів). Тому провенанс, залишений від
  попереднього штампу **тієї самої** версії, проходив усі наявні
  перевірки, хоч уже не описував спакований код.

  **Чому на шляху артефакту, а не в гейті PR.** Інваріант виконується
  лише на комітах-штампах: `developer` рухається, і після кожного мержу
  різниця проти `sourceCommit` законно стає сотнями файлів — в історії
  таких проміжних станів 73. У per-PR гейті перевірка була б
  непрохідною; на шляху тегу — точною.

  Задача збирання артефакту отримала `fetch-depth: 0`: `sourceCommit` —
  це батько коміта-штампа, а тег вішається на штамп, тож при
  shallow-checkout потрібного коміта немає. Додано й звірку типу
  об'єкта — `sourceCommit` має бути комітом, а не деревом.

  `ci\New-BRAVOReleaseArtifact.ps1` отримав параметр `-RepositoryRoot`
  (типово — той самий репозиторій). Без нього перевірки провенансу
  неможливо прогнати на ізольованій фікстурі, а тестувати їх
  переписуванням тієї самої логіки в тесті безглуздо. Той самий мотив,
  що й `-Root` у `ci\Test-BRAVOReleasePolicy.ps1`.

  Регресії `ReleaseArtifact/RejectsStaleProvenanceContent` і
  `ReleaseArtifact/AcceptsCleanStampProvenance` — behavior-level, на
  справжньому тимчасовому git-репозиторії. Маркери `PROVENANCE_STALE` і
  `PROVENANCE_OBJECT` свідомо ASCII: stderr дочірнього процесу
  кодується кодовою сторінкою консолі.

- **Провенанс `5.3.0-dev.3` виправлено, і тепер його звіряє CI (P0-B)** —
  `VERSION.json` перештамповано на `b9bd4dc`, додано перевірку провенансу
  в `ci\Test-BRAVOReleasePolicy.ps1`, `fetch-depth: 0` для задачі
  `static-checks` і guard, що ця опція не зникне.

  **Корінь.** Процедура штампування (`ci\Update-BRAVOVersionStamp.ps1`)
  має чотири кроки: коміт коду релізу з новою `packageVersion` → штамп на
  чистій копії → коміт-штамп із маніфестом → тег. Для `5.3.0-dev.3`
  виконався лише перший, та й той усередині merge-резолюції PR #143.
  Пакет заявляв `5.3.0-dev.3`, а `sourceCommit` `86270a1` веде на
  `VERSION.json` з `5.3.0-dev.2`.

  **Наявний guard обіцяв саме це й не робив.** Коментар
  `Version/StampConsistency` каже «ловить неузгоджений/pre-stamp
  VERSION.json (packageVersion нова, а build/sourceCommit від іншого
  коміту)», але реалізація перевіряє лише, що `buildId` — префікс
  `sourceCommit`. Тут це виконувалось.

  **Інваріант перевірено на всій історії, а не вигадано.** Прогін по всіх
  195 станах `VERSION.json` у репозиторії: на **кожному** коміті-штампі
  `packageVersion` у `sourceCommit` збігається з поточною. Усі 73
  розбіжності — проміжні коміти кроку 1, кожен закритий наступним
  комітом-штампом. Серед них був і `developer`, який пробув у цьому стані
  три доби.

  **Перевірка git-залежна, тому живе в CI, а не в self-test**: §14.4
  вимагає, щоб `BRAVO_SELF_TEST.ps1` лишався git-незалежним. Git-вільна
  половина (`buildId` як префікс) там і лишилась.

  **`sourceCommit` має бути комітом, а не будь-яким об'єктом.** `git show`
  приймає будь-який tree-ish, тому 40-символьний ID **дерева** з підхожим
  `VERSION.json` у корені проходив і перевірку форми, і `buildId`-префікс,
  і саме читання файлу — провенанс, що не вказує на жоден коміт. Тепер тип
  звіряється через `git cat-file -t`.

  **Репозиторій шукається лише в корені комплекту.** `git rev-parse`
  веде пошук угору по батьківських каталогах, тому розпакований комплект,
  що випадково лежить усередині чужого робочого дерева, вважався б
  репозиторієм — і його `sourceCommit` звірявся б із **чужою** історією.
  Тепер перевіряється `--show-toplevel`: провенанс звіряється тільки якщо
  корінь репозиторію збігається з коренем комплекту.

  **Недосяжний `sourceCommit` — це відмова, а не попередження**, якщо
  репозиторій поруч є. Інакше вигаданий 40-символьний hash із узгодженим
  `buildId` проходив би всі перевірки провенансу, і `fetch-depth: 0`,
  доданий саме заради авторитетності звірки, не давав би нічого. Виняток
  лишається один — розпакований комплект без `.git`.

  **Перевірки, які не залежать від гілки, більше не пропускаються разом
  із гілковими.** Раніше невідома гілка (detached HEAD, розпакований
  архів) давала `exit 0` ще до звірки `releaseDate` з `CHANGELOG.md` —
  тобто рівно в тому сценарії, який §5.3 називає підтримуваним без
  `.git`. Тепер пропускається лише відповідність «гілка — версія —
  канал».

  Два guard-и на `ci.yml` тепер шукають саме крок `run:`, а не згадку
  шляху будь-де у файлі: пояснювальний коментар біля `fetch-depth: 0`
  містить той самий шлях, тому підрядковий пошук лишався б зеленим і після
  видалення справжнього кроку — перевіряв би наявність коментаря про
  перевірку замість самої перевірки.

  Регресія `ReleasePolicy/RejectsProvenanceFromDifferentVersion` —
  behavior-level: піднімає тимчасовий git-репозиторій, відтворює рівно
  стан `dev.3` і доводить, що гейт його відхиляє. Якщо git недоступний,
  перевірка звітує `[НЕДОСТУПНО]`, а не тихо зеленіє.

- **`RELEASE_POLICY.md` більше не дашборд (P0-D)** — розділ 20 перейменовано
  на «Історія релізів». Рядки `master: 5.2.0` / `developer: 5.3.0-dev.2`
  велися вручну і відстали на чотири stable-релізи (5.2.1-5.2.4). Замість
  них — таблиця машинних джерел істини; хронологія прийнятих релізів
  лишається, бо це докази acceptance, а не стан.

  Там само зафіксовано **власника кожного поля `VERSION.json`**. Головне,
  що встановлено доказом: `releaseDate` належить **версії, а не штампу** —
  `5.1.0-dev.1` штампували 25 разів, дати комітів `sourceCommit`
  охоплюють 2026-08-11…08-14, а `releaseDate` весь час лишалась
  `2026-08-12`. Тому робити штампування автором цього поля було б
  регресією.

- **`deploy/README.md` більше не наводить історичний RC як приклад (P0-E)** —
  `v5.3.0-rc.1` у прикладі prerelease-розкатки замінено на плейсхолдер
  `vX.Y.Z-rc.N`. Той кандидат приймання не проходив, а його GitHub Release
  лишається draft-ом — за тим тегом артефакт узагалі не завантажиться.

- **`releaseDate` перестав дрейфувати (П1 з аналізу тега `v5.3.0-rc.1`)** —
  поле у `VERSION.json` гілки `developer` виправлено на `2026-09-13`
  (дата заголовка `## 5.3.0-dev.3` у цьому файлі), і додано механічну
  звірку в `ci\Test-BRAVOReleasePolicy.ps1`.

  **Корінь.** Поле залишалось `2026-08-26` — датою штампу
  `5.3.0-rc.1` — наскрізь через штампи `5.3.0-dev.2`, restamp `dev.2`
  і `5.3.0-dev.3`, поки stable-штампи оновлювали його коректно
  (`5.2.4` → `2026-09-13`). Жоден скрипт `ci\` поле не записував і не
  звіряв: воно ведеться вручну, а ручна дисципліна не тримається.

  **Чому це не косметика.** `BRAVO_CONFIG_LOADER.ps1` валідує поле й
  віддає як `$global:ScriptDate`, а `ci\New-BRAVOReleaseArtifact.ps1`
  переносить у `release-manifest.json` **кожного** артефакту. Три тижні
  артефактів, зібраних з `developer`, заявляли дату 2026-08-26 —
  оператор, який звіряє провенанс за `RELEASE_POLICY.md` §16.3, бачив
  саме її.

  **Джерело істини — заголовок `CHANGELOG.md`, а не дата коміту
  `sourceCommit`.** Заголовок не потребує ані `.git`, ані повного (не
  shallow) клону, тож перевірка працює й на розпакованому архіві — там,
  де провенанс звірити вже нічим. Недатований заголовок лінії в роботі
  (`## 5.2.3-dev.1 (…, у розробці)`) поза `master` дає попередження, на
  `master` — відмову: кожен stable-заголовок датований, а вигадувати
  дату заради проходження перевірки гірше, ніж не звіряти.

  Регресії: `ReleasePolicy/RejectsReleaseDateDriftFromChangelog` і
  `ReleasePolicy/RejectsUndatedStableChangelogHeading` — обидві
  behavior-level, тобто запускають справжній gate-скрипт на
  синтетичному комплекті, а не перевіряють текст. Наявні fixture
  `ReleasePolicy/*` і `VersionState/ReleasePolicyCoreMatchesRuntimeContract`
  доповнено полем `releaseDate` і датованим заголовком: без цього кожен
  із них давав би зайву помилку дати, і assert «рівно один `::error::`»
  перестав би означати те, заради чого його писали.

  `ScriptDate` і `BravoConfigurationMetadata.ReleaseDate` додано в
  allowlist parity harness — рівно там, де вже стоять `PackageVersion`,
  `BuildId`, `ScriptVersion` і `ScriptBuildId`. У списку їх бракувало
  лише тому, що заморожене поле не відрізнялось від бази `42cf9ad`.

  Провенанс лінії (`buildId`/`sourceCommit` досі вказують на штамп
  `5.3.0-dev.2`) цією зміною **не** чіпано — це окрема знахідка П2.

- **Аналіз долі тега `v5.3.0-rc.1`** — новий документ
  `docs/BRAVO_530_RC1_TAG_DISPOSITION.md`. Тег `v5.3.0-rc.1` — коректний
  запис кандидата, який не проходив приймання (цикл 5.3.0 свідомо
  повернуто в development, `RELEASE_POLICY.md` §20); з ним не треба
  робити нічого, наступний кандидат — `rc.2`.

  **Дрейф навколо тега — потребує дій.** Аналіз зафіксував чотири знахідки, з
  них головна: `releaseDate` у `VERSION.json` гілки `developer`
  заморожено на `2026-08-26` — даті штампу `rc.1` — і воно проходить
  через `BRAVO_CONFIG_LOADER.ps1` у `ScriptDate` та через
  `ci/New-BRAVOReleaseArtifact.ps1` у `release-manifest.json` кожного
  артефакту. Жоден скрипт `ci/` це поле не записує і не звіряє.

  На початку документа — таблиця стану знахідок: усі чотири закрито
  (П1 у #195, П2-П4 у #196, П2 додатково посилено в #197), тож читати їх
  як перелік відкритих проблем не треба. Сам аналіз лишено без змін — це
  запис того, чому й на підставі чого ухвалювались рішення.

  Документ лише читання: жодної дії над тегами, релізами чи
  `VERSION.json` за ним не виконано.


- **Parity harness конфігурації виконується автоматично** — новий workflow
  `.github/workflows/config-parity.yml` запускає
  `ci\Test-BRAVOConfigFoundationParity.ps1` для PR, що торкаються
  конфігураційного пайплайна.

  **Корінь.** `RELEASE_POLICY.md` §14.4 називає цей harness **обов'язковим**
  доказом для таких змін, але виконувати його треба було вручну — і за
  шість merged PR конфігураційного пайплайна (#181, #183, #184, #185, #186
  і серію до них) він не запускався **жодного разу**. Обов'язок, який
  тримається на людській дисципліні й не має механізму, не виконується.

  **Перешкод не було.** Скрипту потрібні лише `git` і Windows PowerShell
  5.1: ні адмін-прав, ні служб, ні 7-Zip/WinSCP, ні мережі, ні
  встановленого LIMS (шляхи підмінено на фікстури всередині самого
  скрипта). Бракувало самого workflow. Єдина нетипова вимога —
  `fetch-depth: 0`: harness створює ізольований `git worktree` за
  незмінним комітом-базою, який при shallow-checkout недосяжний.

  **Окремий файл, а не задача в `ci.yml`** — з двох причин. Перевірка
  доречна лише для PR, що торкаються конфігурації, а фільтр `paths` у
  GitHub Actions задається на рівні workflow, не задачі. І guard
  `Governance/RequiredChecksListCoversCiWorkflowJobs` вимагає, щоб кожна
  `pull_request`-задача `ci.yml` була перелічена в §13.3 як required
  check — додавання туди сьомої задачі означало б заявити required check,
  якого насправді не ввімкнено, тобто відтворити дефект #149.

  **Це ще не required check**: наявність задачі в CI не робить її
  блокуючою. Промоція — свідоме рішення власника після того, як прогін
  стабільно зелений.

- **Вибірковий прогін self-test для розробника (#187, фаза 2)** —
  `BRAVO_SELF_TEST.ps1 -Suite DiskSpace,ArchiveDiskSpace` виконує лише
  названі suite-фрагменти. Повний канонічний прогін лишається режимом за
  замовчуванням і **єдиним**, що є gate-ом мержу й релізу.

  **Чому inline-тіло кореня виконується завжди.** Фрагменти не
  самодостатні: вони споживають фікстури, які готує саме воно —
  `$archiveScriptText` (11 вживань в `ArchiveDiskSpace`, жодного власного
  присвоєння), `$archiveRuntimeModuleText`, `$resolvedConfig`,
  `$backupRootPath`, `$statePath`. Пропустити корінь означало б упасти під
  `Set-StrictMode` на невизначеній змінній, і виглядало б це як дефект
  обраного фрагмента, а не як обмеження режиму — рівно той клас плутанини,
  який закриває #188. Тому економія обмежена зверху: корінь це 961 з 2107
  перевірок і 188.6 с із 477.5 с сумарного часу suite-ів, і обіцяти
  більше було б неправдою.

  **Вибірковий прогін технічно не може стати доказом релізу.** Він друкує
  `SELF-TEST PARTIAL: <фрагменти>` замість `SELF-TEST PASSED`;
  `RELEASE_CHECKLIST.md` вимагає саме дослівний `SELF-TEST PASSED`, тому
  межа тримається механізмом, а не домовленістю. Підсумок додатково
  показує рядок «Режим: вибірковий» і прямо каже, що для мержу потрібен
  повний прогін.

  **Невідоме ім'я зупиняє прогін** із переліком доступних: мовчки виконати
  не те, що просили, гірше, ніж не виконати нічого.

  Підказка «змінений файл → suite» (`Get-BRAVOSelfTestSuiteForChangedPath`)
  свідомо мінімальна: точна відповідність для фрагмента й доменного
  модуля, порожньо для всього іншого. Порожньо означає «виконуй повний
  прогін», а не довільний suite — застаріла мапа гірша за її відсутність,
  бо тихо радить пропустити те, що саме й зламано.

  Покриття: 12 перевірок `Framework/*`, серед них
  `SuiteCatalogMatchesGatedFragments` і `EverySuiteFragmentIsGated`
  (каталог і фактичні сайти підключення не можуть розійтися),
  `SelectiveRunNeverPrintsReleaseMarker`, `CiWorkflowNeverNarrowsSelfTest`
  (required check мусить лишатися повним), `FullCanonicalRunIsDefault` і
  `ChangedPathHintNeverGuesses`.

  Паралелізацію свідомо не зроблено: спільний стан між фрагментами не
  усунуто, і #187 прямо забороняє її до цього.

  Не перевірено локально: у середовищі немає Windows PowerShell.

- **Обмеження хоста в self-test більше не виглядає як дефект комплекту
  (#188)** — `BRAVO_SELF_TEST.ps1` отримав третю категорію результату.

  **Корінь.** Частина перевірок виконується в дочірньому процесі
  PowerShell (пауза `Start-Transcript`: Windows PowerShell 5.1 тримає
  лише один transcript на сесію). На RDSH-сервері така проба не
  стартувала, і `HelperLogging/SuspensionHidesConsoleOutput` та
  `HelperLogging/CanaryDetectsIneffectiveSuspension` давали `[FAIL]` з
  текстом «проба не повернула JSON». Оператор не мав способу відрізнити
  зламаний комплект від хоста, який не дає пробі працювати.

  **Причина відмови більше не зникає.** Помилка дочірнього процесу йшла
  в `stderr` батька і не потрапляла нікуди. Тепер проба звітує власну
  помилку в `stdout` (`ProbeError`), а батько додає до повідомлення код
  виходу й останні рядки виводу. Це закриває перший крок задачі —
  діагностику — навіть там, де класифікація не спрацює.

  **Третя категорія — `[НЕДОСТУПНО]`.** Не потрапляє в перелік помилок,
  тому не змінює код завершення; саме тому підсумок показує її окремим
  рядком і прямо каже «прогін НЕ повний» замість «усі перевірки
  пройдено».

  **Класифікація fail-closed.** `[НЕДОСТУПНО]` з'являється лише коли
  обмеження хоста прочитано як **факт** (`LanguageMode != FullLanguage`
  або `EnableTranscripting = 1`). Немає доказу — лишається `[FAIL]`:
  класифікувати дефект комплекту як обмеження середовища небезпечніше,
  ніж навпаки. Проба, яка відпрацювала і дала неправильний результат, —
  завжди `[FAIL]`, хоч би як налаштований хост.

  **Рішення винесено в чисту функцію** `Get-BRAVOSelfTestAssertionResult`:
  інакше та сама умова жила б і в гілці друку, і в телеметрії `Result`, а
  перевірити її можна було б лише справжнім викликом assert-а — тобто
  друком фікстурних `[FAIL]` у чистому прогоні, тобто рівно тим шумом,
  проти якого ця задача.

  Покриття: 9 перевірок `Framework/*`, серед них
  `BlankRestrictionNeverSilencesFailure` (порожня причина не глушить
  дефект), `RestrictionDoesNotOverrideSatisfiedCondition`,
  `HostRestrictionAbsentOnUnrestrictedHost` (детектор не вигадує обмежень
  там, де їх немає) і структурний
  `RestrictionReasonComesFromDetectorNotLiteral` — причина мусить
  надходити від детектора, а не рядковим літералом у місці виклику,
  інакше автор тесту міг би оголосити будь-який провал «обмеженням
  хоста».

  `OPERATIONS.md` описує всі три категорії й команди підтвердження
  причини на хості.

  Не перевірено локально: у середовищі немає Windows PowerShell.

- **RC-матриця приймання по ОС (#153)** — промоція RC → stable тепер має
  контракт доказів з реальних хостів, а не лише «щонайменше один
  сервер».

  **Корінь.** `RELEASE_POLICY.md` не містив формальної матриці ОС:
  єдиною згадкою була епізодична нотатка про acceptance 5.2.x
  (Server 2022 / хост Server 2016 LegacyBestEffort). Підстава емпірична —
  обидва дефекти, виправлені в PR #148, **неможливо було знайти в CI**:
  хибна вимога `diskshadow.exe` потребувала `bravo.ini` зі змішаним
  регістром **і** клієнтської Windows, а `The network path was not found`
  по недосяжному UNC відтворюється лише на доменному хості, де ім'я
  резолвиться.

  **Новий розділ §9.4.** Дві обов'язкові цілі (Windows Server 2022 і
  Windows 11, обидві з Windows PowerShell 5.1) і дві best-effort
  (Server 2016, Server 2012 R2). Клієнтська Windows у обов'язкових не
  випадково: саме на ній немає `diskshadow.exe`, і саме там знайдено
  перший дефект PR #148. Мінімальний набір сценаріїв на хост: архівація
  з VSS, обслуговування, завдання Планувальника від `SYSTEM`, self-test.

  **Матриця не вводить нової класифікації ОС.** Рівні лишаються за
  `modules\BRAVO.Compatibility` і `SECURITY.md`; §9.4 каже лише, що саме
  треба довести. Приймання по матриці — вимога промоції RC → stable, не
  gate на кожен PR.

  **Недоступність self-test класифікована окремо.** На жорстко
  налаштованому хості (GPO-транскрипція, Constrained Language Mode)
  дочірні проби не можуть виконатись — зафіксовано на RDSH-сервері, де
  `HelperLogging/*` дали `[FAIL]`, бо проба не повернула JSON. Такий
  результат не є ні провалом приймання, ні доказом справності:
  фіксується як `НЕДОСТУПНИЙ` із причиною. Класифікація цього стану
  самим harness-ом — окрема задача.

  **Матриця не осиротіла:** критерії готовності RC (§9.3) тепер прямо
  вимагають докази по §9.4.

  Покриття: 6 перевірок `Governance/*` — серед них
  `OsAcceptanceMatrixIsWiredIntoRcReadiness` (матриця, на яку ніхто не
  посилається, — мертвий текст), `OsAcceptanceMatrixReusesCompatibilityTiers`
  (заборона паралельної класифікації) і
  `OsAcceptanceMatrixExcludesUnsupportedSystems` — ціль приймання з рівня
  `Unsupported` неможлива за побудовою, бо production-запуск там
  блокується кодом `30`.

  Не перевірено локально: у середовищі немає Windows PowerShell.

- **Застарілий `BRAVO.config` перестав бути мовчазним (#154, B4 — частина 1)**
  — завантаження тепер називає, які саме канонічні дефолти цей файл
  перевизначає, і дає оператору шлях перенесення.

  **Проблема.** `BRAVO.config` виключений із копіювання при оновленні
  (правильно: це файл сервера). Наслідок — сервер із конфігом епохи 5.2.0
  роками не отримує жодного покращення дефолтів, і **ніде цього не
  видно**. Сам issue #154 називає це головним ризиком відмови від
  `BRAVO.config`.

  **Що зроблено.** Завантаження рахує реальну різницю між значеннями
  цього файлу й канонічними дефолтами — тим самим канонічним
  `Compare-BRAVOConfigurationGraph` (B0) і тим самим ЄДИНИМ порівнянням,
  що вже живить діагностику невідомих вкладених ключів (A3): різниця між
  ними лише в `Kind`, другого проходу графа не додано. Результат іде в
  попередження (перші 8 шляхів + кількість решти) і в метадані
  `BravoConfigurationMetadata.PrimaryConfigOverridesCanonicalDefaults`.

  **Поведінка НЕ змінена.** Файл і далі читається як primary-шар. Забрати
  його зараз означало б забрати в серверів їхні налаштування: site-значення
  парку сьогодні живуть саме там, а міграція парку (B5) ще не виконана.
  Комплект не видаляє й ніколи не видалить `BRAVO.config` сам.

  **Шлях перенесення** задокументований у `deploy/README.md`:
  `Get-BRAVOConfigSiteDelta.ps1` → `BRAVO.local.config` →
  `BRAVO_SETUP.ps1 -ValidateOnly` → лише після цього прибрати
  `BRAVO.config`.

  Покриття: `ConfigV2/StaleLegacyConfigCannotSilentlyOverrideDefaults`
  (наскрізно: застарілий конфіг називає точний шлях і при цьому НЕ ламає
  завантаження) плюс розширена
  `PrimaryStrictness/PristineConfigProducesNoDiagnostics`, яка тепер
  доводить ще й те, що комплектний `BRAVO.config` не перевизначає нічого —
  інакше попередження спрацьовувало б на кожному свіжому інсталі й
  знецінилось би.

  **Частина 2 (фізичне видалення `BRAVO.config` з пакета) НЕ зроблена**
  свідомо: кореневий файл є джерелом фікстур для 13 місць у 5 suite-ах
  self-test і для `ci\Test-BRAVOConfigFoundationParity.ps1`. Видалення
  означає переписати фікстурну тканину одночасно зі зміною
  runtime-контракту й одночасно зламати той самий parity-harness, який
  `RELEASE_POLICY` §14.4 вимагає як доказ саме для таких змін.

- **Розкатка більше не приймає prerelease мовчки (#152)** — гейт релізу
  в `deploy\Install-BRAVOServer.ps1` і `deploy\Update-BRAVOServer.ps1`
  став fail-closed.

  **Корінь.** `Install-BRAVOServer.ps1` лише друкував `[УВАГА]`, коли
  `releaseChannel != stable`, а `Update-BRAVOServer.ps1` не перевіряв
  канал **узагалі** — лише виводив його. Прапорця свідомого рішення не
  було в жодному, тобто був відсутній не лише блок, а й сам механізм
  рішення. Наслідок задокументований: production-сервер парку тривало працював у
  production на `5.2.0-rc.2`, для якого в репозиторії немає тега.

  **Провенанс перевіряється, а не друкується.** `sourceCommit` і
  `buildId` виводились, але ні з чим не звірялись: `VERSION.json`
  усередині архіву підтверджував лише той архів, у якому лежав. Тепер
  розкатка завантажує `release-manifest.json` — **окремий** ассет
  релізу — і звіряє з ним `packageVersion`, `releaseChannel`,
  `sourceCommit`, `buildId`, тег і SHA-256 архіву. Без маніфесту
  (локальний `-ZipPath`) лишаються інваріанти, які накладає сам збирач
  артефакту: `sourceCommit` — повний 40-символьний git-hash, `buildId` —
  його перші 7 символів. Відсутність маніфесту — попередження, не
  відмова: інакше зламався б документований сценарій оновлення з
  локального архіву на сервері без доступу до GitHub.

  **Одна реалізація політики, а не дві.** Рішення «що можна
  розгортати» однакове для інсталяції й оновлення, тому живе в
  `deploy\BRAVO.Deploy.ReleaseGate.ps1`; скрипти лишаються
  оркестраторами. Функції повертають рішення об'єктом, а друкує його
  викликач своїм writer-ом — інакше гейт або залежав би від функцій
  викликача неявним контрактом, або завів би третю копію писача. Ціна:
  скрипт розкатки більше не самодостатній файл, і відсутність файлу
  політики зупиняє розкатку явно (fail-closed), а не знімає гейт.

  **Найпідступніша частина — UAC.** Обидва скрипти перезапускають себе
  з піднятими правами, передаючи параметри списком. `-AllowPrereleaseChannel`
  передається далі; без цього явне рішення оператора зникало б при
  підйомі прав, гейт спрацьовував би вже під UAC, і причина виглядала б
  як дефект комплекту.

  Покриття: 17 перевірок `Deploy/*` — 6 структурних (одна реалізація
  політики, відсутність другої копії порівняння зі `stable`, передача
  прапорця через UAC, звірка з `release-manifest.json`, відповідність
  форми маніфесту збирачу артефакту) і 11 поведінкових, серед них
  `ReleaseGatePrereleaseIsRefusedByDefault`,
  `ReleaseGateMissingChannelFailsClosed` (відсутній канал — не доказ
  стабільності), `ProvenanceRejectsArtifactHashMismatch`,
  `ProvenanceRejectsTagMismatch`, `ProvenanceRejectsTruncatedSourceCommit`
  і `ProvenanceWithoutManifestWarnsButDoesNotBlock`.

  `RELEASE_POLICY.md` §16.3 фіксує політику й розводить два поняття,
  які доти змішувались: метадані гілки розробки (`sourceCommit` на
  `developer` може відставати від HEAD — це навмисно) і провенанс
  артефакту (мусить бути прив'язаний до точного ref).

  Інвентаризація парку (яка версія і `buildId` на кожному сервері) —
  операційний крок, лишається за #152.

  Не перевірено локально: у середовищі немає Windows PowerShell.

- **`BRAVO.local.config` гарантовано переживає оновлення (#154, B6)** —
  межа володіння між станом оператора й станом комплекту зафіксована в
  документації розкатки і закрита механічними перевірками.

  **Що вже було правильним і тепер доведено.** `Update-BRAVOServer.ps1`
  копіює комплект поверх runtime без `/MIR` і `/PURGE` (нічого не
  видаляє) і виключає `BRAVO.local.config` через `/XF`; backup і відкат
  працюють із повною копією runtime, тому site-файл переживає й відкат;
  `Install-BRAVOServer.ps1` створює site-файл із прикладу ЛИШЕ за
  `-SeedLocalConfig` і ніколи не чіпає наявний; site-файл git-ignored, а
  артефакт збирається виключно `git archive`, тож файл одного сервера
  фізично не може приїхати на інший. Доти жодна з цих властивостей не
  була перевіркою — вони трималися на тому, що ніхто не додасть `/MIR`.

  **Виправлено реальний дефект, внесений задачею B3.**
  `BRAVO.local.config.example` не оголошував версію формату, тому файл,
  скопійований з нього (у т.ч. через `-SeedLocalConfig`), на кожному
  завантаженні попереджав про відсутній маркер. Приклад отримав рівно
  один активний рядок — `configSchemaVersion = 2`, — тож свіжий інстал
  версійований з народження і при цьому лишається повним no-op:
  завантажувач знімає маркер до перевірки шляхів.

  **Перенесення runtime-каталогу лишається ручною операцією** — оновлення
  розгортає комплект на місці й навмисно не перейменовує runtime (ACL
  `BRAVO_TASKS_INSTALL`). Автоматичного шляху немає, і саме тому
  site-файл не може зникнути під час «переїзду»; контракт тепер записаний
  і в скрипті, і в `deploy/README.md`.

  Покриття: 7 статичних guard-ів (`Update/PreservesExistingLocalConfig`,
  `Update/DoesNotDeleteLocalConfig`,
  `Update/DoesNotReplaceLocalConfigWithExample`,
  `Install/DoesNotTreatExampleAsActiveConfig`,
  `Update/NewRuntimeKeepsOperatorOwnedConfigAccordingToMigrationContract`,
  `Deploy/LocalConfigNeverShipsInArtifact`,
  `Deploy/OwnershipDocumentedForOperator`) плюс поведінкова
  `ConfigVersion/SeededExampleIsValidVersionedNoOpConfig`, яка проганяє
  сам приклад через канонічний парсер і резолвер версії.

  Міграція парку (B5) свідомо НЕ реалізована в цій задачі.



- **Версійний контракт site-конфігурації (#154, B3)** —
  `BRAVO.local.config` тепер може оголосити версію власного формату
  зарезервованим ключем `configSchemaVersion = 2`, і завантажувач має
  явний диспетч за нею.

  **Чому маркер не є перевизначенням.** Site-файл — плоский словник
  `'dot.path' = значення`, тому `configSchemaVersion` синтаксично є
  ОДНОСЕГМЕНТНИМ шляхом, тобто top-level ключем — і
  `ConvertTo-BRAVONestedOverride` відхилив би його fail-closed як
  невідомий. Маркер знімається в єдиного канонічного читача
  (`Read-BRAVOLocalConfigurationOverrides`) ДО перевірки шляхів, тож
  жоден із його п'яти споживачів його не бачить і він ніколи не
  потрапляє в ефективну конфігурацію.

  **Матриця (обсяг B3):**

  | оголошено | результат |
  | --- | --- |
  | маркера немає | версія 1, приймається + попередження + метадані |
  | `= 1` або `= 2` | приймається |
  | інше число | FAIL CLOSED |
  | не ціле число (`'2'`, `$true`, масив, `$null`) | FAIL CLOSED |

  **Рішення щодо файлів без маркера.** Кожен розгорнутий сьогодні
  site-файл маркера не має. Відмова зупинила б увесь парк на першому ж
  оновленні, тому такий файл приймається як версія 1 — але не мовчки:
  завантаження виписує попередження, а метадані несуть
  `LocalConfigDeclaredSchemaVersion` і `LocalConfigEffectiveSchemaVersion`.
  Вікно закривається само собою: обидва серіалізатори site-файлу
  (production-запис і кандидат для ізольованого effective) тепер пишуть
  маркер із однієї канонічної функції, тож файл отримує версію при
  першому ж записі через Configurator, без ручного редагування на
  сервері.

  **Версія читається з ДАНИХ, не з виконання.** `configSchemaVersion =
  1 + 1` не стає двійкою, а відхиляється AST-парсером як вираз —
  інакше маркер версії був би єдиним полем файлу, здатним обчислювати,
  тобто діркою в data-only контракті B1.

  `VERSION.json.configSchemaVersion` **не змінено**: там версія схеми
  самого комплекту, і зміна метаданих релізу разом зі зміною
  runtime-поведінки суперечить політиці релізу. Метадані завантаження
  тепер розводять ці два поняття явно.

  Покриття: 8 перевірок `ConfigVersion/*` плюс дві наскрізні
  `ConfigLoader/LocalOverrideDeclaredSchemaVersionLoads` і
  `ConfigLoader/LocalOverrideUnsupportedSchemaVersionFailsClosed`.



- **Формальна схема Configuration v2 — типи site-шару відмовляють
  закрито (#154, B2)** — `BRAVO.local.config` більше не може мовчки
  підсунути значення неправильного роду у відомий ключ.

  **Що було.** Шар перевизначень перевірявся лише на ШЛЯХ: невідомий
  top-level або батьківський вузол відхилявся, невідомий кінцевий
  сегмент приймався (рішення власника D3). ТИП значення не перевірявся
  взагалі, тому `'maintenanceSettings.Limits.MinimumFreeSpaceGB' =
  'двадцять'` доходив до ефективної конфігурації, і наслідок оператор
  бачив не як помилку конфігурації, а як дивну поведінку перевірки
  вільного місця.

  **Що стало.** Новий модуль `BRAVO.Configuration.Schema` будує формальну
  схему з КАНОНІЧНИХ ДЕФОЛТІВ (`Get-BRAVODefaultConfiguration`) —
  `Node | Boolean | String | Number | Array` для кожного з 271 листа, плюс
  рід елементів масиву й допустимість `$null`. Руками задано рівно те,
  чого з дефолту вивести неможливо: 9 листів `discoverySettings.*` (дефолт
  `$null` = «покластись на auto-discovery») і `ExcludedDrives` (дефолт
  `@()` не має елемента, з якого виводити рід). Лист із дефолтом `$null`
  без явного запису — помилка побудови схеми, а не мовчазна діра.

  Перевірка стоїть у канонічному конвеєрі рівно там, де її місце: після
  невиконуючого вилучення даних (B1) і ДО мерджу, тож недійсне значення
  не встигає стати ефективним. Повідомлення називає точний dot-шлях,
  включно з індексом елемента масиву.

  **Що навмисно НЕ змінено.** Політика невідомих ключів лишилась
  дослівною (D3: невідомий leaf приймається + попередження + метадані);
  явний `@()` і `$null`-семантика збережені; legacy `BRAVO.config`
  типами не перевіряється (він прибирається задачею B4, а перетворення
  його розбіжностей на відмову запуску було б зміною поведінки поза
  обсягом B2); діапазони, переліки допустимих значень і семантика шляхів
  лишились у своїх канонічних власників — замість копії тих правил є
  механічний guard, що звіряє роди задокументованого каталогу
  Configurator-а зі схемою.

  **Ризик для розгорнутих серверів.** Site-файл, який сьогодні містить
  значення неправильного роду у відомому ключі, після оновлення
  зупинить запуск із явним повідомленням замість того, щоб мовчки не
  діяти. Це і є мета зміни; перевірити наявні перевизначення можна
  `deploy/Get-BRAVOConfigSiteDelta.ps1` (#154, B0).

  Покриття: 12 перевірок `Schema/*` (серед них
  `AcceptsCanonicalConfiguration` — канонічні дефолти проходять власну
  схему; `CoversEveryCanonicalLeaf` — жодного листа без придатного роду;
  `UnknownLeafForwardCompatibilityIsPreserved` і
  `NodeOverrideIsTypeChecked`) плюс наскрізна
  `ConfigLoader/LocalOverrideWrongTypeFailsClosed`.

- **`[short]` не є прискорювачем типу у Windows PowerShell 5.1** — прибрано
  з `BRAVO.Configuration.Schema` (де він валив усе завантаження
  конфігурації на першому ж нечисловому значенні) і з
  `BRAVO.Configuration.DataFile`, де лишався латентним: у ланцюзі `-or`
  дефектний операнд обчислюється лише тоді, коли жоден ранній не
  істинний, тому дострокове замикання ланцюга ховало його від тестів.
  Визначення числового типу переведено на `System.TypeCode`, який не
  залежить від таблиці прискорювачів конкретної версії; у DataFile —
  повне ім'я `[System.Int16]`. Щоб клас не повернувся, додано правило
  `ci\Test-BRAVOForbiddenPattern.ps1`: `[short]`/`[ushort]` у коді
  комплекту — заборонений патерн (PSScriptAnalyzer його не ловить).

- **Порожня колекція в обов'язковому параметрі** — `BRAVO.Configuration.Schema`
  явно дозволяє її (`[AllowEmptyCollection()]`) на кожному обов'язковому
  параметрі, який може отримати колекцію. Windows PowerShell відхиляє
  порожню колекцію тим самим неявним контролем, що й `$null` та порожній
  рядок, а для цього модуля вона штатна: порожній перелік порушень на
  валідній конфігурації, дефолт-масив `@()` і щойно створена схема `@{}`
  на початку побудови. Перевірку значень це не послаблює — її виконує код
  функцій, а не прив'язка параметрів.

- **Повний `BRAVO_SELF_TEST.ps1` став дешевшим без втрати покриття
  (#157, фаза 1)** — прибрано рівно ту роботу, яка виконувалась кілька
  разів над тими самими файлами. Жодної перевірки не видалено, не
  пропущено й не переведено в selective-режим; повний канонічний прогін
  лишається режимом за замовчуванням.

  **Що саме було вузьким місцем.** Чотири статичні аналізи — порожній
  `catch` без пояснення, statement-keyword у позиції команди,
  half-formatted `-f`-конкатенація і credential-shaped рядкові літерали —
  кожен окремо відкривав файл, ПОВНІСТЮ його розбирав і **окремо обходив
  усе дерево AST**. Тобто чотири `Parser::ParseFile` і чотири `FindAll`
  по ~4.7 МБ коду.

  Домінував саме обхід: `FindAll` викликає PowerShell-scriptblock на
  КОЖЕН вузол дерева. Перша ітерація цього виправлення прибрала лише
  зайвий розбір — і виграшу на CI **не дала**, що це й довело. Тому
  тепер спільні обидва кроки: один розбір і один обхід на файл, а
  класифікація вузлів за типом відбувається вже без повторних проходів.
  Фільтри, тексти й ПОРЯДОК assert-ів не змінені.

  Окремо — власне джерело self-test (найбільший файл комплекту, ~1.3 МБ):
  його розбирали заново три структурні guard-и і ще тричі читали як
  текст. Додано memo на один AST і один рядок; ключ memo містить час
  модифікації й розмір файлу, тож зміна файлу під час прогону не віддасть
  застарілий розбір.

  AST комплекту навмисно НЕ кешується між файлами: він живе рівно один
  виток циклу, тому пікова пам'ять лишається такою ж, як була для одного
  проходу.

  Покриття: 4 нові перевірки `Perf/*`, серед них
  `SingleAstPassOverRepositoryFiles` — механічний guard, що єдиний
  AST-прохід і далі живить УСІ чотири аналізи (тобто «прискорити»
  видаленням перевірки не вийде), що обхід дерева в ньому рівно один і
  що цикл синтаксичної перевірки `Parser/<file>` лишається окремим;
  а також `OwnSourceMemoSurvivesAlternatingAccess` — регресія на наївне
  memo, де кожен getter скидає сусідній.

- **Discovery-overrides із site-конфігу нарешті діють (#158, етап 4)** —
  `discoverySettings.BravoRoot`, `discoverySettings.WebRoot`,
  `discoverySettings.BravoIniPath` і `discoverySettings.Sources.*` у
  `BRAVO.local.config` застосовуються **до** discovery й реально
  визначають джерела.

  **Що було зламано.** `discoverySettings` не був raw-блоком: після
  мерджу конфігурації завантажувач БЕЗУМОВНО перезаписував його
  канонічним літералом. Наслідок для оператора був гіршим за «не
  подіяло»: `discoverySettings.*` у site-конфігу трактувався як
  невідомий top-level ключ і **валив запуск**, тому єдиним способом
  закріпити джерела вручну лишалась правка `BRAVO.config`, яку затирає
  кожне оновлення комплекту.

  **Власність фаз визначена явно, подвійного застосування немає.**
  Site-значення потрапляють у структуру рівно один раз — у тій самій
  фазі мерджу, що й решта raw-блоків (`Resolve-BRAVORawConfiguration`).
  Нова `Resolve-BRAVOEffectiveDiscoverySettings` нічого не мерджить
  удруге: вона лише валідує форму й нормалізує вже змерджене значення
  до канонічних ключів, і викликається один раз — після мерджу, до
  `Resolve-BRAVOConfigurationDerivation`, всередині якої й виконується
  discovery.

  **Контракт конфігурації не послаблено.** Невідомий батьківський або
  top-level ключ і далі fail-closed. Невідомий leaf під
  `discoverySettings` зберігає рішення D3: приймається з попередженням
  і метаданими, не валить запуск і не має ефекту. Типи й шляхи
  перевіряються тим самим канонічним правилом, що й test-only env-seam
  (`Assert-BRAVODiscoverySettingsShape` — одна реалізація на обидва
  джерела): дозволені лише локальні absolute шляхи з літерою диска,
  UNC/мережеві/відносні відхиляються fail-closed. Порожній рядок
  означає «не задано», а не явне порожнє значення — інакше
  розкоментований-і-очищений ключ мовчки вимикав би auto-discovery.

  Явне значення завжди перемагає auto-discovery і ніколи ним не
  замінюється; override одного поля не вимикає auto-discovery для
  сусідніх.

  Побічний коректний наслідок: legacy `BRAVO.config`, який усе ще
  оголошує `discoverySettings` інлайн, тепер працює як звичайний
  primary-шар (`DEFAULT < BRAVO.config < BRAVO.local.config`), а не
  відкидається.

  **Супутньо виправлено дефект capture primary-шару.** Ключі
  `BRAVO.config` читались із `$global:` ПІСЛЯ виконання файлу, що не
  відрізняє «файл це оголосив» від «змінна лишилась у процесі від
  ПОПЕРЕДНЬОГО завантаження конфігурації». Для ключів, які `BRAVO.config`
  оголошує, залишок щоразу перезаписувався, тому дефект був невидимий —
  але `discoverySettings` цей файл не оголошує, тож у довгоживучому
  процесі (Configurator, self-test, будь-який повторний
  `Import-BravoConfiguration`) discoverySettings попереднього прогону
  мовчки ставав primary-override наступного. Ключ тепер приймається лише
  тоді, коли `BRAVO.config` його справді оголошує — за тим самим
  AST-переліком, що вже живить діагностику `DeclaredGlobalNameSink`.
  Для чистого процесу поведінка всіх інших ключів не змінюється.

  `discoverySettings.*` додано до задокументованого override-контракту
  (`BRAVO.local.config.example`) і до каталогу Configurator-а — 9 нових
  дескрипторів у групі `Paths`/`Discovery`; механічна перевірка
  повноти схеми лишається 1:1. Застаріле «через цей файл не
  перевизначається» прибрано з прикладу конфігу і з
  `docs/BRAVO_42_TO_524_MIGRATION_20260913.md` §4.4/§6.

  Покриття: 11 регресій, серед них `DiscoveryOverride/*AffectsDiscovery`
  для `MODEL`/`BravoRoot`/`WebRoot`/`BravoIniPath`,
  `ExplicitOverrideWins`, `AutoDiscoveryNeverOverwritesExplicit`,
  `UnknownParentStillFailsClosed`, `UnknownLeafContractUnchanged`,
  `EmptyStringIsNotAnOverride`, `NonLocalPathFailsClosed` і механічний
  guard `Configuration/DiscoverySettingsDefaultsMatchCanonical`, який не
  дає розійтись raw-defaults і канонічній порожній формі.

- **Зниклий компонент більше не зникає тихо (#158, етап 3)** —
  Archive звіряє presence-стан кожного увімкненого компонента з
  підтвердженим discovery baseline і не дає раніше підтвердженому
  джерелу тихо випасти з backup set.

  **Що було зламано.** Baseline читав ЛИШЕ
  `BRAVO_SETUP.ps1 -Action Test -ValidateOnly`, і лише як необов'язкове
  попередження. Тобто захист від дрейфу діяв рівно тоді, коли оператор
  дивиться на екран, і не діяв у запланованому нічному прогоні — саме
  там, де неповна копія лишається непоміченою. Для інструменту
  резервного копіювання це найгірший клас відмови: прогін виглядає
  успішним, а компонента в копії немає.

  **Матриця рішення** (нова канонічна
  `Test-BRAVODiscoveryComponentDrift` у `BRAVO.Discovery`): `Present` —
  компонент активний; `Absent` без запису в baseline — INFO, легітимна
  відсутність; `Absent` із записом у baseline — ERROR; `Ambiguous` і
  `Error` — ERROR навіть без baseline («не можемо визначити» не
  дорівнює «немає»); компонент, вимкнений в конфігурації, — INFO і
  ніколи не дрейф (свідома політика оператора перевіряється ДО
  presence, тож вимкнений компонент не може зупинити прогін).

  **Перший запуск не ламається**: порожній baseline не містить жодного
  підтвердження, отже зникнути не могло нічого. Натомість **пошкоджений**
  baseline трактується як помилка, а не як «baseline немає»: мовчазний
  відкат на «перший запуск» знецінив би захист саме тоді, коли він
  потрібен.

  **Гранулярність.** Дрейф конкретного компонента вимикає саме його:
  решта архівуються, generation стає `INCOMPLETE`, прогін завершується
  кодом `30` (`InvalidConfiguration`) — той самий принцип, що вже
  застосований до SYSTEM access probe, і той самий механізм вимкнення,
  а не друга його копія. Скасування ВСЬОГО прогону лишилось за єдиним
  випадком, коли baseline узагалі неможливо оцінити. Зворотне рішення
  («будь-який дрейф скасовує все») означало б, що неоднозначний
  `BAZA_WWW` позбавляє резервної копії ще й `MODEL`/`BLOG`, тобто
  зменшує захист даних заради формальної суворості.

  Нового exit-коду не вводиться — `30` уже точно описує цей клас
  відмови. Нової команди підтвердження теж:
  `-ConfirmDiscoveryBaseline` лишається canonical механізмом і
  згадується в кожному повідомленні про дрейф разом з іменем
  компонента, попереднім джерелом і поточним presence-станом.

  Мапінг «увімкнені компоненти» став канонічним
  (`$global:discoveryEnabledComponents` у
  `BRAVO.Configuration.Derivation`): доти він будувався inline у
  `BRAVO_SETUP.ps1`, і Archive мусив би завести другу копію, яка
  розійшлася б із першою при першій же зміні складу компонентів. Мапа
  «компонент -> поле результату discovery» з
  `Test-BRAVODiscoveryResult` піднята на рівень модуля з тієї самої
  причини.

  Покриття: 8 регресій `Presence/*`, серед них
  `AbsentKnownComponentFailsClosed`, `AmbiguousFailsClosed`,
  `ErrorFailsClosed`, `ExplicitDisabledOverridesPresenceWithoutDriftError`,
  `FirstRunWithoutBaselineDoesNotTreatEverythingAsDisappeared`,
  `ConfirmBaselineAcceptsLegitimateChange`, `UnreadableBaselineFailsClosed`
  і структурний guard `DriftGateIsWiredIntoArchiveRuntimeAndSetup`.
  `docs/OPERATOR_CONSOLE_UX.md` §2.1 описує крок і матрицю.

- **Presence-контракт поширено на всі компоненти (#158, етап 2)** —
  `Resolve-BRAVOInstallationDiscovery` повертає нове поле `Components`:
  по одному запису `{Component; Presence; Source; Path; Reason}` для
  `BRAVO_ROOT`, `MODEL`, `BLOG`, `BRAVOEXCH`, `BAZA_APP`, `WEB_ROOT`,
  `BAZA_WWW`. Стани ті самі, що вже діяли для `BAZA_WWW`:
  `Present` / `Absent` / `Ambiguous` / `Error`.

  **Що це лагодить.** Доти «джерела немає» і «не вдалося дізнатись, чи
  воно є» виглядали для оператора однаково — порожнім полем. Тепер
  недоступний canonical `bravo.ini` дає компонентам `MODEL`/`BLOG`/
  `BRAVOEXCH` стан `Error` (відмова провайдера), а доступний `bravo.ini`
  без відповідного ключа — `Absent` (достовірна відсутність). Кілька
  служб BRAVO з різними виконуваними файлами дають `BRAVO_ROOT` і
  `BAZA_APP` стан `Ambiguous`, а не мовчазний вибір першої служби.

  **Інваріанти забезпечено механічно, а не текстом коментаря.**
  `Path` непорожній ЛИШЕ у стані `Present`, тому `Ambiguous`/`Error`
  неможливо випадково спожити як підтверджене джерело; `ValidateSet` не
  дає з'явитись стану поза контрактом. Явний
  `discoverySettings.Sources.*` на неіснуючий каталог лишається `Error`
  без мовчазного fallback на автоматичне виявлення.

  Перелік служб Windows тепер читається **рівно один раз** у самому
  `Resolve-BRAVOInstallationDiscovery`: доти `Find-BRAVOServiceByCandidates`
  повертав порожній список і коли служб справді немає, і коли WMI-запит
  упав, тож відмова провайдера була невідрізнима від відсутності
  компонента. Тепер вона дає `Error`.

  Структурна перевірка каталогу-кандидата винесена у канонічну
  `Test-BRAVODiscoverySourceDirectory`; `Test-BRAVOBazaWwwInstallation`
  лишається BAZA_WWW-специфічною обгорткою над нею (без другої
  реалізації). Сирі поля (`*_SOURCE`, `BAZA_APP`, `BRAVO_ROOT`,
  `WEB_ROOT`, `BAZA_WWW`, `BAZA_WWW_Presence`, `BAZA_WWW_Source`) не
  змінені — наявні споживачі працюють як раніше.

  `BRAVO_SETUP.ps1 -Action Test -ValidateOnly` друкує блок
  `PRESENCE КОМПОНЕНТІВ` (форматування належить `BRAVO.Discovery` як
  власнику контракту, entrypoint лишається оркестрацією). Правила
  enable/disable на цьому етапі свідомо не змінені — fail-closed
  споживання baseline заплановане на етап 3.

  Покриття: 9 регресій `Discovery/PresenceContract*`, серед них
  `MultipleCandidatesAreAmbiguousNotFirst`,
  `ProviderFailureIsErrorNotAbsent`, `StaleDirectoryIsNotPresent`,
  `PathOnlyForPresent` і `BazaWwwMirrorsLegacyFields`.

- **Discovery baseline переїхав у машинний стан (#158, етап 1)** —
  canonical розташування тепер
  `%ProgramData%\BRAVO\State\DISCOVERY_BASELINE.json` замість
  `<RuntimeRoot>\LOGS\DISCOVERY_BASELINE.json`.

  **Чому це не косметика.** Baseline описує підтверджений оператором
  склад джерел, тобто це стан, а не журнал. У `LOGS` він означав, що чиста
  інсталяція комплекту в ІНШИЙ каталог лишає його позаду **разом із
  захистом, який він дає**: новий RuntimeRoot бачив «перший запуск», і
  будь-яке зникле джерело виглядало легітимно відсутнім. Для інструменту
  резервного копіювання це найгірший клас відмови — тиха неповнота.

  **Міграція автоматична й безпечна.** Якщо canonical-файлу немає, а
  старий є, його вміст переноситься **дослівно** (не перезбирається
  знімок: інакше міграція стала б новим підтвердженням baseline, якого
  оператор не давав). Файл у `LOGS` не видаляється — це дані оператора, а
  canonical виграє завжди.

  **Пошкоджений canonical лишається видимою проблемою** і не відкочується
  ні на legacy, ні на «перший запуск»: мовчазний відкат означав би
  «baseline немає» → «дрейфу немає» → зникле джерело знову виглядає
  нормою. `BRAVO_SETUP` друкує окремий рядок
  `Baseline discovery НЕПРИДАТНИЙ до читання`.

  Запис baseline став **атомарним** (тимчасовий файл → `[IO.File]::Replace`
  → прибирання в `finally`) — той самий патерн, що вже використовує
  `Write-BRAVOOperationStatus`; друга реалізація не вводилась. Розташування
  стану лишається за canonical `$global:stateRoot`
  (`Resolve-BRAVOConfigurationDerivation`), ACL — за
  `Protect-BRAVOMachineStateRoot`, який зміцнює весь `State`-корінь: жодна
  з цих політик тут не дублюється.

  Покриття: 9 регресій `DiscoveryBaseline/*`, серед них
  `BaselineLocationIndependentOfRuntimeRoot`, `MigrationPreservesContent`,
  `InvalidCanonicalFailsClosed` і структурний guard
  `SetupUsesCanonicalStatePath`.

  Обсяг етапу 1 навмисно вузький: **жодних змін у тому, які компоненти
  вмикаються**. Автоматичне enablement, `Absent + baseline => fail` і
  presence contract — наступні етапи #158.

- **Підсумок Maintenance більше не суперечить коду завершення (#175)** —
  прогін міг завершитись `Код завершення: 10` і водночас показати
  `Попереджень: 0`.

  **Корінь.** `Invoke-BRAVOMaintenanceDiskSpaceCheck` повертає `$true` і
  для успіху, і для non-blocking WARNING, а самі попередження пише через
  `Write-Log -Level WARNING` — тобто вони інкрементують
  `$script:BRAVOWarningCount`, і саме він дає exit 10. Крок «Перевірка
  вільного місця» при цьому штампувався сталим `'OK'` замість того, щоб
  брати статус із зрізу лічильників, як усі інші кроки, тож
  `$script:BRAVOMaintenanceStepWarnCount` (його читає підсумок) лишався
  нулем.

  **Виправлено двома рівнями.** Preflight-крок тепер бере статус з
  canonical `Get-BRAVOMaintenanceStepStatus` — тим самим патерном
  `$...CriticalBefore`/`$...WarningsBefore`, що вже застосований до
  «Зупинки служб», «Перевірки розмірів .md» та інших кроків. Додатково
  попередження, які не забрав ЖОДЕН крок (конфігураційна фаза, ділянка
  після останнього кроку), зводяться в один явний результат
  `Попередження поза кроками` — інакше та сама суперечність лишалася б
  досяжною поза preflight.

  Лічильник не накручується: текст попередження не дублюється (у зводі
  лише кількість), попередження, приписане крокові, у звід не потрапляє,
  а за їх відсутності запис не створюється зовсім. Арифметика підсумку
  лишається зімкненою (`Кроків` = `Успішно` + `Попереджень` +
  `Пропущено` + `Помилок`) — саме тому звід є окремим результатом, а не
  іншою формулою поля.

  Контракт exit-кодів, fail-closed поведінка preflight і формат
  структурованих рішень не змінені: зведення виконується ПІСЛЯ резолву
  коду завершення й на нього не впливає. Той самий звід застосовано і на
  шляху раннього виходу, який оминає фінальний блок.

  Покриття: 6 регресій `Maintenance/*` у
  `selftest/BRAVO_SELF_TEST.MaintenanceDiskSpace.ps1`, включно з
  `WarningAttributedToStepIsNotCountedTwice` (заборона подвійного обліку),
  `BlockingErrorIsNotMisclassifiedAsWarning` і структурним guard-ом проти
  повернення сталого `'OK'`.
- **Перелік required checks став перевірюваним, а не рукописним
  (#149)** — `RELEASE_POLICY.md` отримав §13.3 з канонічним переліком
  імен required checks, і self-test тепер механічно доводить, що кожна
  `pull_request`-задача `ci.yml` у ньому є
  (`Governance/RequiredChecksListCoversCiWorkflowJobs`), а жодне ім'я не
  має суфікса ` (push)`
  (`Governance/RequiredChecksListUsesPullRequestNames`). Саме цей дрейф
  і був коренем #149: `ci.yml` отримав задачу
  `BRAVO_DATA_RESTORE_MATRIX_TEST.ps1`, рукописний перелік §13 про неї
  не дізнався, і провалений E2E-тест відновлення лишався технічно
  немерджблокуючим.

  Перевірено за джерелом і зафіксовано в §13.3: задача виконується на
  КОЖНОМУ PR (тригер `pull_request: {}` без умов), креденціал 7z
  генерується в самій задачі, тож зовнішніх секретів вона не потребує й
  не пропускається, а її PR-ім'я стабільне (`BRAVO_DATA_RESTORE_MATRIX_TEST.ps1`,
  без суфікса). Тобто увімкнення її як required не може заблокувати PR
  «перевіркою, якої не буде».

  **Саме увімкнення в налаштуваннях GitHub НЕ виконано** — це
  адміністративна дія власника, і §13.3 прямо каже, що доти провалений
  матричний тест мердж не блокує. Документування контролю не є його
  впровадженням.

- **Точну конфігурацію tag ruleset задокументовано (#151)** —
  `RELEASE_POLICY.md` §16.2 тепер містить не опис наміру, а таблицю
  параметрів (`refs/tags/v*`, Restrict deletions + Restrict updates +
  Block force pushes, порожній bypass-list) і пояснення, чому порожній
  bypass-list принциповий. Кодова половина контракту (§16.1: заміна
  опублікованого ассета іншими байтами провалює workflow; регресія на
  форму виклику `gh release upload` у self-test) уже закрита раніше —
  незакритим лишається саме ruleset, і це теж адміністративна дія.

- **`BRAVO.local.config` більше не виконується (#154, B1)** — site-файл
  читається невиконуючим AST-парсером
  `ConvertFrom-BRAVOConfigurationDataFileText`
  (`modules/BRAVO.Configuration/BRAVO.Configuration.DataFile.psm1`):
  текст парситься в AST і обходиться за **явним fail-closed переліком
  дозволених вузлів-літералів**, а скомпільований scriptblock не
  створюється, не викликається і не dot-source'иться. Раніше було
  «перевірити обмеженою мовою, потім виконати»
  (`CheckRestrictedLanguage` з порожніми allow-списками, далі
  `& $scriptBlock`): команди, функції та звернення до змінних справді
  відхилялись до виконання, але сам блок ВИКОНУВАВСЯ, а
  restricted-language граматика все ще приймає окремі вирази — тож,
  наприклад, `1 + 1` у значенні **обчислювалось** у `2`, і перелік
  дозволеного належав граматиці PowerShell, а не комплекту.

  **Звуження прийнятого формату (свідоме).** Дозволені значення:
  рядок, число, `$true`/`$false`/`$null`, масив `@( ... )`, вкладена
  hashtable, знак `+`/`-` безпосередньо перед числом (форма запису
  числа, не обчислення). Відхиляються: будь-які обчислення (включно з
  арифметикою й діапазонами), виклики команд, доступ до членів,
  приведення типів, підвирази, рядки з підстановкою, звернення до
  змінних (`$env:`, `$global:`, `$script:`, довільне `$foo`, і
  `$global:true`, що лише схожий на дозволену константу),
  `param()`/`begin`/`process`/`dynamicparam`/`using`, друга інструкція
  поряд з hashtable. Повторний ключ (регістронезалежно) і порожній
  ключ відхиляються явно — раніше дублікат ловив сам PowerShell під
  час виконання блока, а виконання більше немає. Усі форми, які
  генерує Configurator
  (`ConvertTo-BRAVOConfiguratorPowerShellLiteral`), лишаються
  прийнятними; жодне значення в комплекті й у
  `BRAVO.local.config.example` не потребує забороненої форми.

  Канонічний читач лишається один (`Read-BRAVOLocalConfigurationOverrides`),
  тож перехід автоматично отримали і Configurator (parse/verify/rollback
  у `BRAVO.Configurator.Persistence`), і `deploy\Get-BRAVOConfigSiteDelta.ps1`.
  Сам `BRAVO.config` (primary-шар) лишається виконуваним
  PowerShell-скриптом — це окремий крок B4.

  Покриття: 12 регресій `DataFile/*` у
  `selftest/BRAVO_SELF_TEST.Configuration.ps1` (включно з
  `EmptyArrayStaysEmptyArray` — пастка PS 5.1, де `return @()` з функції
  розгортається в `$null`) і наскрізна
  `ConfigLoader/LocalOverrideRejectsEvaluatedExpression`, яка доводить,
  що canonical читач справді перемкнено, а не лише що модуль існує.

- **D2 вирішено: назва `BRAVO.local.config` лишається (#154)** — разом
  із перейменуванням скасовано й окремий машинно-локальний шар, тож
  цільова модель Config v2 стає **двошаровою**:
  `DEFAULT < BRAVO.config < BRAVO.local.config`. Перейменування
  вимагало б власної міграції на всіх серверах без функціональної
  переваги, а третій шар не має підтвердженої потреби в парку. Рішення
  зафіксовано в `docs/design/BRAVO_CONFIGURATION_V2_COMPLETION.md`
  (блок із пріоритетом над рештою документа), `ROADMAP.md` і
  `TODO_FEATURES.md`. Секції design-документа про третій шар і матрицю
  режимів на три файли **свідомо не переписані**: коректна двошарова
  семантика конфліктів — це дизайн-робота B1–B3, а не заміна назви
  пошуком; натомість вони явно позначені як застарілі, щоб ніхто не
  реалізував скасоване. Зміни лише документаційні, runtime не
  торкнуто.

- **D3 вирішено: forward-compat для невідомого leaf зберігається (#154)** —
  вимогу Config v2 «відхилення невідомих ключів» звужено: невідомий
  top-level блок і невідомий батьківський вузол лишаються fail-closed,
  а невідомий **кінцевий сегмент** приймається. Суворість тут коштувала
  б сумісності з новішим Configurator: файл, згенерований новішою
  версією, відхилявся б старішим комплектом цілком, і оператор лишився
  б без конфігурації взагалі. Відповіддю на опечатку лишається
  **видимість**, а не відмова — попередження при завантаженні плюс
  `BravoConfigurationMetadata.LocalConfigUnknownLeafOverrides` (A2).
  Це не тимчасовий щабель до fail-closed, а кінцевий стан, і саме так
  тепер записано в `docs/design/BRAVO_CONFIGURATION_V2_COMPLETION.md`
  і `TODO_FEATURES.md`. Обсяг **B2** (формальна схема v2) звужується
  відповідно.

- **Документація leaf наздогнала поведінку (#154, A1, знахідка F2)** —
  після A2 невідомий кінцевий сегмент у `BRAVO.local.config` більше не
  мовчить: завантаження виводить попередження й записує ключі в
  `BravoConfigurationMetadata.LocalConfigUnknownLeafOverrides`. Але
  `BRAVO.local.config.example` і `BRAVO_SETUP.md` усе ще стверджували
  протилежне — «буде прийнято **мовчки**». Тобто документи відставали
  від коду **в інший бік**, ніж описувала знахідка F2: спершу вони
  перебільшували суворість, тепер — непомітність. Обидва вирівняно:
  прийом не змінився (forward-compat збережено), змінилася видимість, і
  саме це тепер і написано. `BRAVO_SETUP.md` додатково згадує
  діагностику primary-шару з A3
  (`PrimaryConfigIgnoredGlobals`, `PrimaryConfigUnknownNestedKeys`).
  README §10 крок 3 більше не відправляє оператора шукати site-правки
  вручну — він вказує на `deploy/Get-BRAVOConfigSiteDelta.ps1` (B0), який
  саме це й робить, із застереженням звіряти результат, а не копіювати
  наосліп. Наявний guard
  `ConfigLoader/LocalConfigLeafSemanticsDocumentedAccurately` посилено
  третьою умовою: обидва документи мусять згадувати
  `LocalConfigUnknownLeafOverrides`, інакше опис знову відстане від
  поведінки й цього ніхто не помітить.

- **Гейт паритету конфігурації знову прохідний (#154, A4,
  знахідка F4)** — `ci/Test-BRAVOConfigFoundationParity.ps1` падав на
  дев'яти полях, і жодне з них не було регресією. Чотири
  (`BuildId`, `PackageVersion`, `ScriptVersion`, `ScriptBuildId`)
  беруться з `VERSION.json`, а не з конфігураційного пайплайна, тож
  відрізняються між **будь-якими** двома комітами, де версію штампували:
  той самий клас, що вже внесений `LoadedAt`, просто пропущений при
  першому складанні allowlist-а. Через це harness ставав непрохідним
  після ПЕРШОГО ж штампування версії — а `RELEASE_POLICY` §14.4
  оголошує його обов'язковим для змін конфігураційного пайплайна, тобто
  гейт не міг дати PASS уже ні для чого. Решта п'ять
  (`componentSettings.SFTP.ArchiveLogUploadEnabled`,
  `.MaintenanceLogUploadEnabled`,
  `maintenanceSettings.Retention.RawSourceGraceDays`,
  `sftpDirectories.ArchivLog`, `.MaintenanceLog`) — адитивні ключі з
  коміту `5c14a70`: у базі `42cf9ad` їх не існувало взагалі, звідси
  `<null>` у BEFORE. Підтверджено прогоном harness на **чистому**
  `developer` без жодного PR: ті самі дев'ять. Ключі внесено
  **поіменно** — загальне правило «BEFORE=null, AFTER≠null — пропускаємо»
  послабило б перевірку, бо поле, яке раніше мало `$null`, а тепер має
  значення, є справжньою зміною поведінки й від адитивного ключа
  автоматично не відрізняється. `RELEASE_POLICY` §14.4 доповнено: база
  незмінна, отже allowlist зростатиме, і перед внесенням шляху треба
  довести адитивність. Заодно виправлено рекомендацію з #154
  («BaseRef = `origin/master` або тег»): вона не застосовна, поки stable
  лишається 5.2.4 — у `master` немає навіть
  `modules/BRAVO.Configuration/`.
- **Primary-шар більше не мовчить про ключі, яких не приймає (#154,
  A3, знахідка F1)** — асиметрія суворості між шарами була зворотною до
  очікуваної: `BRAVO.local.config` fail-closed на невідомий батьківський
  вузол і (з A2) звітує про невідомий leaf, а головний файл конфігурації
  мовчав в обох випадках. Невідомий top-level `$global:` просто не
  потрапляв у canonical allowlist і зникав безслідно; невідомий
  вкладений ключ мовчки зливався в ефективну конфігурацію, де його ніхто
  не читає. Оператор, що дописав поле в `BRAVO.config`, не мав жодного
  способу дізнатися, що воно ні на що не впливає. Тепер завантаження
  виводить попередження й записує обидва переліки в
  `BravoConfigurationMetadata.PrimaryConfigIgnoredGlobals` та
  `.PrimaryConfigUnknownNestedKeys`. **Прийом/відхилення не змінено** —
  як і в A2, це діагностика, а не новий fail-closed (сувора відмова
  лишається рішенням D3 у #154). Перелік оголошених файлом `$global:`
  будується з AST, а не зі знімка глобальної області: знімок дав би шум
  рантайму й пропустив би присвоєння вже наявній змінній. Перелік того,
  що встановлює сам канонічний pipeline, збирається там, де він і
  виникає (`Complete-BRAVOConfigurationLoad`), а не хардкодиться —
  інакше він застарів би при першій зміні деривації. Порівняння
  вкладених ключів — canonical `Compare-BRAVOConfigurationGraph`
  (#154, B0), без другого обходу графа. Комплектний `BRAVO.config` дає
  порожні обидва переліки (регресія
  `PrimaryStrictness/PristineConfigProducesNoDiagnostics`); усього шість
  регресій `PrimaryStrictness/*`.

- **Інструмент дельти site-конфігурації (#154, B0)** —
  `deploy/Get-BRAVOConfigSiteDelta.ps1` порівнює `BRAVO.config` сервера з
  канонічними built-in дефолтами й друкує лише відмінності у форматі
  dot-path, готовому для `BRAVO.local.config`. Досі відповіді на питання
  «що на цьому сервері справді перевизначено» не було ні в кого:
  `BRAVO.config` епохи 5.2.0 мовчки затінює будь-яке покращення дефолтів,
  а виявити це можна було лише побайтовим порівнянням двох файлів на 800
  рядків. Інструмент **нічого не змінює**: вивід у консоль, запис лише за
  явним `-OutputPath`, наявний файл не перезаписується. Порівняння графів
  винесено в новий модуль `BRAVO.Configuration.Delta`
  (`Compare-BRAVOConfigurationGraph`); читання primary-шару
  (`Read-BRAVOLegacyPrimaryRawOverrides`) винесено з
  `Import-BravoLegacyPrimaryConfiguration` окремою функцією й
  перевикористовується без зміни поведінки завантаження. Рендеринг
  літералів — наявний `ConvertTo-BRAVOConfiguratorPowerShellLiteral`.
  Тринадцять регресій у `Delta/*`.

- **Невідомий кінцевий сегмент у `BRAVO.local.config` більше не
  мовчить (#154, A2)** — `ConvertTo-BRAVONestedOverride` навмисно
  приймає dot-шлях, чий БАТЬКІВСЬКИЙ вузол існує, а самого leaf у
  канонічній конфігурації немає (forward-compat для новішого
  Configurator). Прийнятий такий ключ, однак, ні на що не впливає, і
  доти це було невидимо: оператор, що написав
  `maintenanceSettings.Limits.MinFreeSpaceGB` замість
  `MinimumFreeSpaceGB`, вважав поріг зміненим. Тепер завантаження
  виводить попередження з переліком таких ключів і записує їх у
  `BravoConfigurationMetadata.LocalConfigUnknownLeafOverrides`.
  **Прийом/відхилення не змінено** — це діагностика, а не новий
  fail-closed (перехід на сувору відмову лишається окремим рішенням D3
  у #154). Три регресії:
  `Configuration/UnknownLeafIsAcceptedAndReported`,
  `Configuration/KnownLeafIsNeverReportedAsUnknown`,
  `Configuration/UnknownParentStillFailsClosedWithSink`.

- **Health-поріг для тому, меншого за сам поріг (#155)** — коли
  загальна ємність тому менша за налаштований `MinimumFreeSpaceGB`,
  абсолютний поріг недосяжний за побудовою: попередження не можна
  закрити жодною дією оператора, бо звільнити більше місця, ніж
  фізично існує, неможливо (реальний випадок парку — том `G:` на production-сервері парку,
  15 GB ємності при порозі 20 GB, кожен прогін давав
  `BelowHealthFloorNoFreeSpaceRequirement` і `exit 10`). Для такого
  тому health-поріг тепер вироджується у частку його власної ємності
  (`-SmallVolumeFloorPercent`, за замовчуванням 10%), а перевищення
  виродженого порогу повідомляється окремою причиною
  `BelowDegradedHealthFloorSmallVolume`; фактичний поріг видно у
  `Flags` як `DegradedHealthFloorGB=<значення>`, інакше оператор бачив
  би попередження про 1.5 GB при налаштованих 20 і не розумів би, звідки
  це число. Виродження застосовується **виключно** до health-оцінки:
  том, який операційно потрібен і на якому бракує місця, блокується як
  раніше, `ExcludedDrives` зберігає нинішню семантику, а поведінка для
  тому, більшого за поріг, не змінилась. Чотири регресії:
  `DiskSpace/S65a-SmallVolumeAboveDegradedFloorIsSuccess`,
  `S65b-SmallVolumeBelowDegradedFloorWarnsWithOwnReason`,
  `S65c-NormalVolumeBehaviourUnchanged`,
  `S65d-DegradedFloorNeverWeakensOperationalRequirement`.

- **Опублікований release-артефакт більше не можна мовчки замінити
  (#151)** — `release-artifact.yml` запитував `gh release view --json
  isDraft`, але значення не використовував: `gh release upload --clobber`
  виконувався і для draft, і для опублікованого релізу. Повторний прогін
  workflow на вже опублікованому тезі замінював байти артефакту, який
  оператори вже могли завантажити, — контракт «один тег — один незмінний
  набір артефактів» не виконувався. Тепер `isDraft` вирішує: для draft
  заміна лишається (ремонтний сценарій), для опублікованого релізу
  збіг SHA-256 дає no-op, розбіжність — **FAIL** без заміни, а відсутній
  ассет доливається без `--clobber`. Звірка завантажує опублікований
  ассет і хешує його, а не довіряє `.sha256`-супутнику, бо супутник сам є
  ассетом. `RELEASE_POLICY.md` §16.1 фіксує контракт, §16.2 — вимогу
  ruleset для `refs/tags/v*` як окрему адміністративну дію.

- **SELF_TEST: стеля 4096 змінних на область (#163)** — усі 25
  фрагментів `selftest\*.ps1` dot-source'яться в ОДНУ область кореневого
  `BRAVO_SELF_TEST.ps1`, тож їхні змінні накопичуються разом і впираються
  в `$MaximumVariableCount` (типово 4096). Запас уже був меншим за 15
  змінних: блок з новими тестами завалив прогін помилкою
  `Cannot create variable ... capacity 4096 is exceeded` у **геть іншому**,
  не пов'язаному тесті (`Isolation/NoSelfTestOwnedDynamicModuleExports...`),
  через що причину шукали там, де її не було. Ліміт тепер піднімається
  явно на початку файлу, а наприкінці прогону друкується фактичне
  використання й перевіряється запас
  (`Framework/VariableScopeHeadroom`) — саме лише підняття стелі було б
  тією самою проблемою, відкладеною до 8192. Конвенцію для авторів
  тестів (виконувати блок фрагмента в дочірній області `& { ... }`)
  задокументовано там, де її побачить автор — у коментарі біля самої
  стелі.

- **Діагностика: два хибні провали на реальних серверах** — обидва
  знайдено під час розкатки 5.2.4, обидва в перевірках, а не в
  production-шляху, який у той самий момент відпрацьовував успішно.
  `Get-BRAVODryRunVolumeRoot` повертав корінь тому в регістрі джерела,
  тому `bravo.ini` з `MODEL=d:\LIMS\Model` поруч із `BLOG=D:\LIMS\BLOG`
  давав `volumes=d:, D:` — один том рахувався двічі, вмикалася вимога
  `diskshadow.exe` (відсутнього на клієнтській Windows) і dry-run
  повертав `[FAIL] VSS` на машині, де runtime тим часом успішно зняв
  один Snapshot Set; корінь тому тепер нормалізується так само, як
  `CapacityKey` у `BRAVO.DiskSpace`. `Test-BRAVODataRestoreFreeSpace`
  падав термінально на недосяжній UNC-цілі: на доменному хості
  `Test-Path` після резолву імені пробує SMB і піднімає
  `The network path was not found`, що під `$ErrorActionPreference =
  'Stop'` обривало виклик замість класифікованої проблеми (на
  CI-раннері ім'я не резолвиться, тому дефект не відтворювався);
  обхід каталогів угору тепер придушує помилки провайдера, має захист
  від нескінченного циклу на корені share і лишається fail-closed —
  недосяжний шлях дає `Success = $false` із записом у `Problems`.
  Додано три регресії: `DryRun/VolumeRootIsCaseNormalizedAcrossSources`,
  `DataRestore/UnreachableUncTargetIsClassifiedNotFatal`,
  `DataRestore/WriteProbeWalkUpSuppressesPathProviderErrors`.

- **SELF_TEST: fail-fast structural preflight і diagnostic timing
  telemetry (PR #138)** — рання fail-closed structural перевірка
  (runtime manifest integrity, обов'язкові manifest-файли, синтаксис
  production `*.Runtime.ps1`, критичний JSON) на bootstrap-межі, до
  імпорту manifest-covered helper-модулів; bootstrap integrity-scan
  збої тепер контрольований fail-closed шлях замість uncontrolled
  exception; Phase 0 short-circuit зупиняє доменні тести при провалі
  структурної перевірки. Додано diagnostic timing telemetry: total
  wall-clock (заморожується одразу після закриття останнього suite
  span, до рендерингу звіту), per-suite wall-clock, `Root (inline)`
  wall-clock, assertion interval telemetry, Top 20 найдовших
  assertion-інтервалів — вимірювання/діагностика, не оптимізація
  швидкості; `SELF_TEST` не пришвидшився внаслідок цього PR
  (P1 SELF_TEST performance optimization лишається окремим відкритим
  пунктом, `ROADMAP.md` P1.5). Розширено framework-регресії для
  bootstrap integrity, tampered manifest-covered helper, invalid
  bootstrap manifest, Phase 0 gate, fixture setup/cleanup провалів
  (включно з ACL/access-denied cleanup-станами — раніше
  `[IO.Directory]::Exists`-precheck хибно звітував `Success=$true` на
  недоступному через ACL каталозі без спроби видалення — і TEMP-
  незалежним fixture setup через `[IO.Path]::GetTempPath()`
  всередині guarded `try`). Final validation: `PASS: 1893, FAIL: 0,
  Exit: 0, Total wall-clock: 00:07:57.113`. Змерджено squash-комітом
  `57b16cba77ea4f30fa4464a9be2d8bfa122c132a`.

- **Тест-ізоляція VersionState (SELFTEST-SAFETY-0 v1.4)** — сесійний
  кортеж із трьох env-змінних `BRAVO_SELFTEST_SESSION_ID` (GUID) +
  `BRAVO_SELFTEST_ROOT` (абсолютний локальний шлях з basename рівно
  `BRAVO_SELFTEST_<GUID>`) + `BRAVO_SELFTEST_VERSION_STATE_PATH` (рівно
  `<ROOT>\State\BRAVO_VERSION_STATE.json`) переспрямовує ЛИШЕ місце
  зберігання стану (`Resolve-BRAVOSelfTestIsolationContext` +
  `Test-BRAVOVersionDowngrade`); уся валідація версій/відкату виконується
  без змін. Це внутрішній regression-test seam, не production-налаштування
  і не security boundary. Рівно два валідні режими: без жодної змінної —
  канонічна production-поведінка (machine-global
  `%ProgramData%\BRAVO\State\`); повний валідний кортеж — ізольований
  sandbox. Частковий або некоректний кортеж (не-GUID, невідповідний
  basename, відносний шлях, traversal, sibling-префікс, UNC, reparse
  point/junction на ROOT чи `State`) — fail closed (`IsValid=false`,
  `ShouldBlock=true`) БЕЗ відкату до production-шляху; перевірка
  виконується ДО будь-якого читання/запису стану. Причина: fixture-діти
  `BRAVO_DATA_RESTORE_MATRIX_TEST.ps1` (справжні
  `BRAVO_ARCHIV`/`BRAVO_DATA_RESTORE`) після SemVer-фіксу #135 писали
  production high-water mark — на сервері з установленим toolkit це
  блокувало б старіший production runtime як "відкат" (знахідка
  real-server acceptance 2026-09-05). Matrix-test і self-test створюють
  одну сесію на прогін (`RUNNER_TEMP`/TEMP) і виставляють кортеж навколо
  fixture-запусків справжніх VersionState-consumer-ів (`BRAVO_ARCHIV`,
  `BRAVO_DATA_RESTORE`, dry-run summary), process-env, відновлення у
  `finally`. Ізоляція застосована лише там, де процес дійсно підключає
  `BRAVO_RUNTIME_GUARD.ps1` і викликає `Test-BRAVOVersionDowngrade`.
  Review-нотатка: перша версія цієї зміни додавала передачу кортежу
  через USER → SYSTEM у `Invoke-AsSystem`
  (`BRAVO_CREDENTIALS_SETUP.ps1`) — прибрано після review, бо цей SYSTEM
  worker не підключає `BRAVO_RUNTIME_GUARD.ps1` і не читає/пише
  `BRAVO_VERSION_STATE.json`, тож ізолювати там було нічого; сам
  переданий механізм (одноразовий згенерований launcher-скрипт) також
  містив дефект повторної PowerShell-інтерпретації вже сформованого
  рядка аргументів, що ламало шляхи із символом `$` чи зворотною
  скісною лапкою. `Invoke-AsSystem` знову використовує рівно історичну
  пряму команду без жодного launcher-а.

- **P0 Configuration Foundation (PR B/C)** — `BRAVO.config` став опційним
  primary override-шаром замість обов'язкового джерела конфігурації:
  precedence тепер `DEFAULT < BRAVO.config (опційно) < BRAVO.local.config`,
  повністю через один canonical pipeline
  (`Complete-BRAVOConfigurationLoad`/`Import-BravoConfiguration`, немає
  окремого config-present/config-absent коду). Дизайн-рішення й обґрунтування
  розбиття на PR A/B/C — `docs/design/BRAVO_CONFIGURATION_FOUNDATION_DESIGN.md`.
  - **Явний/AUTO намір оператора для `-ConfigPath`**: кожен entrypoint
    (`BRAVO_ARCHIV`/`BRAVO_MAINTENANCE`/`BRAVO_HEALTH`/`BRAVO_SETUP`/
    `BRAVO_TASKS_INSTALL`/`BRAVO_TASKS_DIAGNOSE`/`BRAVO_TASKS_UNINSTALL`/
    `BRAVO_CONFIG_TEST`) тепер фіксує, чи оператор реально передав
    `-ConfigPath` (`$PSBoundParameters.ContainsKey(...)`), ДО auto-дефолту,
    і передає цей намір явно в `Import-BravoConfiguration
    -ConfigPathWasExplicit`. AUTO + відсутній `BRAVO.config` — легітимний
    built-in-only/local-only шлях (не помилка). EXPLICIT + відсутній файл —
    як і раніше, помилка конфігурації.
  - **Task Scheduler (`BRAVO_TASKS_INSTALL/DIAGNOSE/UNINSTALL.ps1`)**:
    генеровані завдання й UAC-relaunch більше не вбудовують `-ConfigPath` у
    Arguments завдання при AUTO-режимі (кожен запуск завдання сам виконує ту
    саму AUTO-резолюцію проти свого `RuntimeRoot`) — вбудовується лише при
    EXPLICIT. Механічно доведено реальною інспекцією `ITaskDefinition.Actions
    [0].Arguments` (COM API), не лише `-ValidateOnly` exit-кодом.
  - **`BRAVO_SETUP.ps1`**: `Get-SetupConfiguration`/`Restart-SetupElevated`/
    manual `.cmd`-launcher-и (`BRAVO_ARCHIV.cmd`, `BRAVO_MAINTENANCE.cmd`,
    `BRAVO_MAINTENANCE_FORCE_RESTORE.cmd`) отримали той самий AUTO/EXPLICIT
    контракт; AUTO-launcher більше не вимагає фізичного `BRAVO.config` для
    генерації і не вбудовує `-ConfigPath` у згенерований `.cmd`-текст
    (mechanical proof — hermetic-тест читає реальний вміст `.cmd`).
  - **Configurator**: `BRAVO.Configurator.Effective.psm1` більше не падає,
    якщо в `RuntimeRoot` немає `BRAVO.config` (раніше — жорсткий throw);
    попутно виправлено застарілий опис `PublicIPLookupEnabled` у
    Configurator-схемі (стверджував "вимкнено за замовчуванням (P1.10)",
    хоча дефолт — `$true` уже з 2026-08-30, див. запис нижче).
  - **Security**: новий `Test-BRAVOEffectiveSecurityInvariants`
    (`BRAVO_CONFIG_LOADER.ps1`) перевіряє ПОСТ-merge ефективні
    `backupConsistency.Mode`/`toolIntegritySettings.Mode` одразу після
    завантаження конфігурації — закриває сліпу зону, де pre-trust guard
    (`BRAVO_RUNTIME_GUARD.ps1`) бачив лише текст `BRAVO.config`, а
    `BRAVO.local.config` міг послабити захист непоміченим. Поважає
    `BRAVO_RUNTIME_INTEGRITY_MODE`/`BRAVO_ALLOW_WEAKENED_SECURITY` (той
    самий контракт, що й existing guard).
  - **`BRAVO.config`**: 3 літеральні значення синхронізовано з canonical
    built-in дефолтами (задокументовано в `Get-BRAVODefaultConfiguration`
    як свідомі відхилення до цього PR): `maintenanceSettings.Limits.
    ExcludedDrives` `@('F:\')` → `@()`, `lunchArchiveCleanupPath`
    `"E:\Archiv"` → `""`, `smbSettings.RootPath` — placeholder → `""`.
    Мechanically перевірено (0 розбіжностей) постійним self-test.
  - **`BRAVO.local.config`** тепер у `.gitignore` (site-специфічний шар, не
    частина release-артефакту) — розділ "10. Оновлення в установі"
    `README.md` переписано: заміна комплекту більше не вимагає ручного
    перенесення значень у новий `BRAVO.config` при кожному оновленні.
  - Формальний characterization-тест паритету (`ci\
    Test-BRAVOConfigFoundationParity.ps1`, dev/CI-інструмент, не частина
    hermetic self-test): для ідентичного `BRAVO.local.config` над повним
    effective graph (76 `$global:*`-змінних) PR B (`feature/config-
    foundation-derivation`) і PR C дають ідентичний результат — 0
    нерегламентованих відмінностей.
  - Відомий, НЕ виправлений у цьому PR блокер: `BRAVO_CONFIG_INTEGRATE.ps1`
    (одноразовий міграційний інструмент під дуже старий inline-config
    патерн) наразі завжди падає проти поточного thin-entrypoint +
    `.Runtime.ps1` коду — застаріле вже до цього PR, потребує окремого
    рішення (fix/retire).

- Явне рішення власника (2026-08-30): `maintenanceSettings.Restore.Time` у
  `BRAVO.config` тепер `"21:00"` за замовчуванням (раніше `"03:00"`).
  `Restore.Day = 7` (неділя) лишається без змін. `"21:00"` збігається з
  `Restore.WindowStart`, тож на 24/7-системах (`BootRestoreMode = "None"`,
  дефолт) планова реставрація отримує повний запас вікна (21:00-03:00) на
  завершення, замість запуску практично на межі `WindowEnd`.

- Явне рішення власника (2026-08-30): `hostInformationSettings.PublicIPLookupEnabled`
  у `BRAVO.config` тепер `$true` за замовчуванням — замінює попередній
  P1.10-дефолт (`$false`). `Get-HostInformation` знову свідомо звертається
  до `api.ipify.org`/`checkip.amazonaws.com`, і публічна IP-адреса хоста
  показується в Slack/Discord-сповіщеннях. Fail-safe код-дефолт (коли
  `BRAVO.config` не завантажено) синхронізовано в `BRAVO.Notifications.psm1`
  (`$lookupEnabled = $true`). Хто потребує колишньої P1.10-поведінки (без
  зовнішнього запиту) — вимикає `PublicIPLookupEnabled = $false` явно в
  `BRAVO.local.config`.

- Додано `BRAVO_CONFIGURATOR.ps1` — інтерактивний GUI-редактор
  `BRAVO.local.config` (`modules/BRAVO.Configurator`: Schema/Model/Effective/
  Validation/Persistence/Presets/Credentials/Preview/UI). Schema-driven форма
  з усіма 138 override-ключами (1:1 з `BRAVO.local.config.example`),
  обчислення ефективної конфігурації через ізольований child-процес,
  атомарне застосування (timestamped+GUID backup, hash-verify, автоматичний
  rollback при провалі верифікації), responsive/DPI-safe WinForms UI з
  keyboard-навігацією. Пройшов цикл P0 (backend) → P1 (UI/Presets/
  Credentials/Preview) → P2-A (reliability/UX correctness) → P2-B
  (responsive/DPI/accessibility) з незалежними рев'ю на кожному етапі
  (`docs/design/BRAVO_CONFIGURATOR_DESIGN.md`). Раніше був відсутній у
  README.md/CHANGELOG.md, хоча код і self-test-покриття (1000+483 рядки)
  вже існували — цей запис і оновлення README.md закривають цю прогалину.
  `BRAVO.config` (canonical-дефолти) редагується, як і раніше, вручну.

- Регресійний тест `Scheduler/AclRuleAppliesToFilesAndFolders` перероблено з
  суто in-memory перевірки (`Get-Acl`+`AddAccessRule`, ніколи не викликала
  `Set-Acl`) на реальний функціональний проб, що застосовує from-scratch
  `DirectorySecurity`/`FileSecurity`-патерн `Set-BRAVOProtectedRuntimeAcl`
  через `Set-Acl` на тимчасовий каталог+файл і звіряє результат через
  `Get-Acl`. Попередня версія тесту проходила навіть тоді, коли hardening
  ACL падав на бойовому сервері (code-review 2026-08-31).

- Задокументовано обмеження (2026-09-02, реальний real-server acceptance
  прогін): `diskshadow.exe` не гарантований на клієнтських Windows 10/11
  (підтверджено відсутнім на 2 машинах), тоді як на Windows Server він
  штатний. BRAVO вимагає `diskshadow.exe` лише коли джерела архіву
  (`MODEL`/`BLOG`/`BRAVOEXCH`) розташовані на кількох різних томах —
  інакше `BRAVO_DRY_RUN.ps1`/`BRAVO_SETUP.ps1` fail-closed зупиняються на
  `[FAIL] VSS`. Це навмисна поведінка (не послаблюється), задокументована
  в `README.md` §1 і `OPERATIONS.md` §"`40`" з порадою звести джерела на
  один том, якщо `diskshadow.exe` недоступний.

- Додано `ci\acceptance\Test-BRAVOVSSSingleVolumeAcceptance.ps1` —
  real-server acceptance-скрипт для перевірки фіксу вище: запускає
  канонічний `BRAVO_DRY_RUN.ps1` як дочірній процес і звіряє, що всі
  джерела архіву на одному томі та категорія `VSS` — `PASS`. Призначений
  запускати на цільовому сервері після фізичного перенесення джерел на
  один том.

> Примітка: розділи 5.2.2-* нижче перенесено з `hotfix/5.2.2` (гілка, відгалужена від релізу v5.2.1) під час інтеграції у `developer`; вони стоять вище за датою запису, хоча `developer` вже пройшов через цикл 5.3.0 — функціонал 5.2.2 тепер частина поточної лінії розробки.

## 5.3.0-dev.3 — 2026-09-13

Обов'язкова синхронізація за `RELEASE_POLICY.md` §12.2 після stable-релізу
5.2.3: merge `master` (`8b77f43`) у `developer`. Приносить у dev-лінію
`modules/BRAVO.DiskSpace` (operation-aware класифікатор вільного місця),
його інтеграцію в `BRAVO_ARCHIV`/`BRAVO_MAINTENANCE`, три self-test suite
(S1-S20, A1-A25, M1-M11) і acceptance-evidence 5.2.3. Розділи 5.2.3 нижче —
історія тієї лінії, перенесена без змін.

Номер підвищено з `5.3.0-dev.2`, бо sync приносить у dev-лінію нову
функціональність (§8); лишити `dev.2` означало б, що два різні дерева
носять один номер. Канал `development` без змін, `ModuleVersion` усіх
`modules\*\*.psd1` лишається базовою `5.3.0`.

Конфлікти злиття були двох типів: `ModuleVersion` у 17 маніфестах
(перемагає базова версія dev-лінії) і три списки, куди обидві сторони
дописали своє — там збережено обидва внески (`BRAVO.Status` +
`BRAVO.DiskSpace` у переліках імпорту Archive/Maintenance; ізоляція
VersionState + fixture-банери в `BRAVO_SELF_TEST.ps1`). Три нові suite
обгорнуто в `Enter-BRAVOSelfTestSuite` за конвенцією developer, якої лінія
5.2.3 ще не знала — без обгортки їхні перевірки потрапили б у suite
`ConfigLoader`. Окремо: `BRAVO.DiskSpace.psd1` приходить як НОВИЙ файл без
конфлікту й ніс `ModuleVersion 5.2.3` — виправлено на `5.3.0`, інакше
`RELEASE_POLICY` §3.4 впав би саме на ньому.

`RUNTIME_MANIFEST.json` перегенеровано для злитого дерева: 126 записів.

---
## 5.2.7 — 2026-12-23

Stable promotion від прийнятого `5.2.7-rc.2` (тег `v5.2.7-rc.2`, коміт-stamp `eada831`, sourceCommit `403ab8c`) —
hotfix від stable `5.2.6` (RELEASE_POLICY §12). Промоція лише метаданих: функціональних runtime-змін відносно
`5.2.7-rc.2` немає; `.ps1`/`.psm1`/`.psd1` не змінювались, `ModuleVersion` модулів уже дорівнює базовій версії
`5.2.7`, `configSchemaVersion` і `stateSchemaVersion` не змінено.

Зміст 5.2.7 відносно 5.2.6 — розділи `5.2.7-rc.2` і `5.2.7-rc.1` нижче: `-SyncBAZA` більше не перезаписує
перевірену копію BAZA на SFTP (#292), каталоги, відсутні на SFTP, передаються, а обірвана передача не змішує дві
версії файла.

**Після оновлення** перший цикл BAZA виконує одну позачергову повну звірку з SFTP і може тривати довше звичайного —
`OPERATIONS.md`, розділ «Планова й ручна синхронізація (`-SyncBAZA`)».

### Результат acceptance `5.2.7-rc.2`

Тестові сервери LIMS і VetOffice (Windows Server, копії даних) та Windows 10 і Windows 11 (синтетичні дані);
production не задіяно.

| Перевірка | Результат |
|---|---|
| Відсутні на SFTP каталоги передаються без втручання; повна звірка BAZA після тестів — без розбіжностей | PASS |
| Залишок `.filepart` попередньої версії не змішується з новою | PASS |
| `-SyncBAZA` не перезаписує перевірену копію (#292) | PASS |
| Повний архів: SHA-512 збігається локально, на SFTP і SMB; відновлення з Local і SFTP | PASS |
| Оновлення `5.2.6` → rc.2, відкат на `5.2.6` (блокується кодом `35`, свідомий — виконується) і повернення | PASS |
| Повний `BRAVO_SELF_TEST` на VetOffice, Windows 10 і Windows 11 | 1706 PASS / 0 FAIL |
| Доставка сповіщень у канали general і alerts | PASS |

### Межі доказу

Не перевірено на rc.2: збої SMB, компонент `BAZA_WWW`, нічний розклад, відкат на сервері LIMS, реставрація моделі
та відновлення `InPlace` (їхній код відносно rc.1 не змінювався), український інтерфейс Windows 10/11.

**Відоме обмеження:** на Windows 10/11 немає `diskshadow.exe`, тому джерела на кількох томах не архівуються —
код `40`, архів не створюється.

## 5.2.7-rc.2 — 2026-12-23

- **Fix: BazaSync: каталоги BAZA, яких немає на SFTP, вважались переданими.**
  Для відсутнього каталогу WinSCP повертає одну різницю без переліку файлів, а Full Audit її пропускав: усі файли
  каталогу отримували `Verified` і ніколи не передавались, цикл завершувався `COMPLETE`, а Health показував актуальну
  копію. Зачеплені новий або порожній SFTP, каталог, видалений на SFTP, і новий локальний каталог, що з'явився перед
  циклом із Full Audit. До `5.2.6` включно пропуск закривало дзеркалення `-SyncBAZA`, яке прибрано в `5.2.7-rc.1`.
  Тепер файли такого каталогу передаються, а різниця, яку не вдалося зіставити з файлами, завершує Full Audit помилкою.
  Стан, записаний попередніми версіями, отримує одну позачергову Full Audit незалежно від `FullAuditEveryDays` і
  `FullAuditEnabled` (додаткове поле стану `AuditRulesVersion`, `stateSchemaVersion` не змінено).
- **Fix: BazaSync, Maintenance: після обриву передачі копія могла стати сумішшю двох версій файла.**
  WinSCP продовжував залишок `.filepart`, не звіряючи його з локальним файлом. Якщо файл між обривом і повтором
  змінився, на SFTP опинявся початок старої версії й кінець нової, з правильним розміром і кодом `0`. Тепер залишок
  видаляється перед передачею, і файл передається з початку; якщо видалити не вдалося, файл не передається. Те саме
  для добових журнальних архівів Maintenance. Явного `BAZA.Mode = "Legacy"` виправлення не стосується.
  Уже зіпсовані копії автоматично не виправляються — `OPERATIONS.md`,
  розділ «Планова й ручна синхронізація (`-SyncBAZA`)».
- **Docs: відновлення з SFTP потребує `-StagingPath`, коли `BackupRoot` лежить у каталозі комплекту** (типове
  розгортання): без нього `BRAVO_DATA_RESTORE.ps1 -Source SFTP` завершується кодом `30`. Команда — `README.md`, 6.2.

## 5.2.7-rc.1 — 2026-12-22

Hotfix від stable `5.2.6` (RELEASE_POLICY §12).

- **Fix: Archive: `-SyncBAZA` перезаписував перевірену копію BAZA на SFTP (#292).**
  Завдання `BRAVO BAZA Synchronization` (`BRAVO_ARCHIV.ps1 -SyncBAZA`, типово кожні 4 години) завжди виконувало
  дзеркалення `synchronize remote -mirror`, навіть у типовому режимі `IncrementalAppendOnly`: локально зіпсований
  або зашифрований файл BAZA замінював добру копію на SFTP, а запуск завершувався кодом `0`. Тепер нічний прогін і
  `-SyncBAZA` викликають одну функцію `Invoke-BRAVOBazaCanonicalSync` з тим самим двигуном, станом і lock.
  Дзеркалення лишається лише за явного `backupMonitoring.SFTP.BAZA.Mode = "Legacy"`; порожній `Mode` означає типовий
  режим, невідомий — помилка (раніше і нічний прогін, і `-SyncBAZA` мовчки переходили на дзеркалення).

  **Коди завершення `-SyncBAZA`, які змінюються** (раніше `0`, тепер `50`):
  - `MUTATION_AUTO_ARCHIVED` — змінено не більше ніж `AutoArchiveMutationThreshold` (типово 25) уже переданих файлів:
    стару версію збережено як `*.replaced_<дата>`, нову передасть наступний цикл, він завершиться кодом `0`.
    Нічний прогін повертає `50` на цей статус і в `5.2.6`. `-SyncBAZA` надсилає про це сповіщення `WARNING`, одне на
    компонент у циклі, який заархівував: пізніший Health бачить уже `COMPLETE` і мовчить. Виняток — цикл із повним
    порівнянням (раз на `FullAuditEveryDays`): змінений файл отримує `AUDIT_DRIFT`, а не архівування;
  - `MUTATION_VIOLATION` — змінених файлів більше за поріг або поріг `0`: файли на SFTP не змінюються, код `50`
    повторюється щоциклу до рішення оператора (`BRAVO_BAZA_RECONCILE.ps1`);
  - `REMOTE_CONFLICT`, `AUDIT_DRIFT` — на SFTP лежить інша версія файлу: перезапису немає, код `50` повторюється
    щоциклу до ручного рішення. `BRAVO_BAZA_RECONCILE.ps1` файлів з `AUDIT_DRIFT` не показує: порядок дій — у
    `OPERATIONS.md`, розділ «Планова й ручна синхронізація (`-SyncBAZA`)»;
  - `INCOMPATIBLE_NAME` — ім'я задовге для SFTP; решту файлів передано;
  - `STATE_INVALID` і помилка запису стану (`INCOMPLETE`) — раніше `-SyncBAZA` стан не використовував;
  - невідомий `Mode` — також для нічного прогону.

  Якщо lock компонента тримає інший процес (наприклад, Health), `-SyncBAZA` завершується кодом `0` з підсумком
  «ПРОПУЩЕНО» замість «УСПIШНО». Якщо нічний прогін тримає спільний lock, поведінка не змінилась (код `20` після
  очікування). Журнал `-SyncBAZA` називає режим, статус і файли, через які цикл не успішний.

  **Після оновлення.** Наявний стан `%ProgramData%\BRAVO\State\BAZA` використовується без змін; якщо його немає,
  перший `-SyncBAZA` порівнює каталоги повністю й не передає повторно те, що вже є на SFTP. Повне порівняння раз на
  `FullAuditEveryDays` тепер може виконатись і в `-SyncBAZA`. Приховані й системні файли та порожні каталоги, які
  передавало дзеркалення, двигун не передає (як і нічний прогін); кількість пропущених файлів і приклади тепер є в
  журналі рядком `INFO`. Порожній локальний каталог BAZA лишається помилкою `-SyncBAZA`. Сповіщення про несумісні з
  SFTP імена `-SyncBAZA` у типовому режимі більше не надсилає (лише за `Mode = "Legacy"`): про них повідомляє Health
  сповіщенням `CRITICAL`.

  **Не змінено.** Хибна помилка перевірки після дзеркалення, коли файли з'являються або зникають під час циклу (#501),
  лишається за явного `Mode = "Legacy"`; типового режиму вона не стосується.
- **Fix: BazaSync: авто-архівування без збереженого стану виглядало завершеним.**
  Якщо після перейменування старої версії стан не вдалося записати, статус лишався `MUTATION_AUTO_ARCHIVED`, хоча нова
  версія не передавалась, доки запис не відновиться. Тепер це `INCOMPLETE` з причиною, для нічного прогону також; код
  `50` не змінився, а Health показує `CRITICAL` замість `INFO`. Рядок помилки називає всі категорії циклу (мутації,
  конфлікти, розбіжності аудиту, несумісні імена) і причину невдалого перейменування.
- **Fix: BazaSync: збереження старої версії файлу з `[` `]` в імені могло перейменувати сусідній файл (#366, частково).**
  WinSCP трактує джерело `MoveFile` як маску: `doc[1].pdf` збігалося з `doc1.pdf`. Ім'я тепер екранується.

## 5.2.6 — 2026-10-27

Stable promotion від прийнятого `5.2.6-rc.1` (тег `v5.2.6-rc.1`, коміт-stamp `51c179c`, sourceCommit `bc6a2df`) —
hotfix від stable `5.2.5` (RELEASE_POLICY §12) за рішенням власника D7. Промоція лише метаданих: функціональних
runtime-змін відносно `5.2.6-rc.1` немає; `.ps1`/`.psm1`/`.psd1` не змінювались, `ModuleVersion` модулів уже
дорівнює базовій версії `5.2.6`, `configSchemaVersion` і `stateSchemaVersion` не змінено.

Зміст 5.2.6 відносно 5.2.5 — розділ `5.2.6-rc.1` нижче: знеособлення реальних ідентифікаторів майданчиків у
документах, коментарях і fixture self-test, а також CI-guard їх повторного потрапляння. Поведінка комплекту не
змінюється.

### Результат acceptance `5.2.6-rc.1`

Скорочений обсяг (T1, T2) за рішенням власника, бо runtime-код не змінювався. Тестовий хост (Windows Server 2022,
Windows PowerShell 5.1, .NET release 528449), production не задіяно, кроки з правами адміністратора — вручну.

| Перевірка | Результат |
|---|---|
| T1: `BRAVO_SETUP -ValidateOnly`, `BRAVO_DRY_RUN` (зокрема `-TestAccess`), `BRAVO_SELF_TEST` — на `5.2.5` і на rc.1 | PASS |
| T2: оновлення `5.2.5` → rc.1 зі збереженням `BRAVO.config` і `BRAVO.local.config`; відкат на `5.2.5` блокується кодом `35`; свідомий відкат (`BRAVO_ALLOW_DOWNGRADE=1`) і повторне оновлення на rc.1 | PASS |
| Assets `v5.2.6-rc.1`: SHA-256, provenance (`git archive` = zip), відсутність реальних ідентифікаторів (guard пакета) | PASS |

### Межі доказу

- T3–T5 для rc.1 не виконувались (обсяг за рішенням власника); runtime-код збігається з прийнятим `5.2.5`, для
  якого T1–T5 пройдено.

**Відомі проблеми (не виправлено в 5.2.6):** ті самі, що для `5.2.5` (див. розділ нижче), зокрема код `10` у
Maintenance в режимі лише локальних копій — його відтворено й під час acceptance rc.1.

## 5.2.6-rc.1 — 2026-10-27

Hotfix від stable `5.2.5` (RELEASE_POLICY §12) за рішенням власника D7: лише знеособлення реальних ідентифікаторів
майданчиків у пакеті. Функціональних runtime-змін немає: у `modules/*`, `BRAVO.config`, `BRAVO_CONFIG_LOADER.ps1`
змінено лише коментарі; `ModuleVersion` модулів піднято до базової версії `5.2.6`; `configSchemaVersion` і
`stateSchemaVersion` не змінено.

- Документи пакета, коментарі коду, fixture і перевірки self-test: назви установ замінено на `SITE-A`…`SITE-F`,
  імена хостів — на `HOST-11`…`HOST-15`, код ЄДРПОУ — на `00000000`, IP-адреси — на приватні та RFC 5737.
- `ci/Test-BRAVOForbiddenPattern.ps1`: guard повторного потрапляння знеособлених значень (за SHA-256 токенів, зокрема
  всередині складених токенів і в UTF-16-файлах); self-test `StaticAnalysis/SiteIdentifierGuard[*]`.
- Опубліковані теги й Release `5.2.4`, `5.2.5` не змінювались.

## 5.2.5 — 2026-10-26

Stable promotion від прийнятого `5.2.5-rc.8` (тег `v5.2.5-rc.8`, коміт-stamp `8aacaac`, sourceCommit `36541ea`) —
hotfix від stable `5.2.4` (RELEASE_POLICY §12). Промоція лише метаданих: функціональних runtime-змін відносно
`5.2.5-rc.8` немає; `.ps1`/`.psm1`/`.psd1` не змінювались, `ModuleVersion` модулів уже дорівнює базовій версії
`5.2.5`, `configSchemaVersion` і `stateSchemaVersion` не змінено.

Зміст 5.2.5 відносно 5.2.4 — розділи `5.2.5-rc.1`–`5.2.5-rc.8` нижче. Головне:

- runtime guard: SemVer-перевірка відкату версії для prerelease (rc.8);
- ліміт повторів автоматичної реставрації після відкоту (#438), рішення про реставрацію після lock (#476),
  код `43` і заборона старту служб після винятку `bravocmd.exe` (#477) (rc.7);
- retention не видаляє повну (COMPLETE) резервну копію як «невдалу» (#335) (rc.7);
- WinSCP: таймаут перевірки SFTP і lock до виходу процесу (#290), захищений DACL скрипта Health (#469) (rc.7);
- хибний відкат моделі після реставрації (exit `43`) і порядок перевірки розмірів `.md` (rc.5, rc.6);
- сумісність з Windows Server 2012/2012 R2 і .NET Framework < 4.6.1 (rc.2, rc.3), недосяжний UNC у DataRestore
  (rc.1).

### Результат acceptance `5.2.5-rc.8`

Тестовий хост HOST-01 (Windows Server 2022, Windows PowerShell 5.1, .NET release 528449), production не задіяно.
Кроки з правами адміністратора виконувались вручну та обмеженим runner-ом під `SYSTEM`.

| Перевірка | Результат |
|---|---|
| T1: `BRAVO_SETUP -ValidateOnly`, `BRAVO_DRY_RUN` (зокрема `-TestAccess`), `BRAVO_SELF_TEST` — на `5.2.4` і на rc.8 | PASS |
| T2: оновлення `5.2.4` → rc.8 зі збереженням `BRAVO.config` і `BRAVO.local.config`; відкат на `5.2.4` блокується кодом `35`; свідомий відкат (`BRAVO_ALLOW_DOWNGRADE=1`) і повторне оновлення на rc.8 | PASS |
| T3: Archive, перелік generation, OutOfPlace-відновлення, Maintenance | PASS |
| T3, #438: два невдалі відкоти → автоматичну реставрацію заблоковано; `-ForceRestore` (bravocmd `0`, `MainModel=OK`, `Rollback=NONE`) скидає лічильник | PASS |
| T4: завдання Планувальника під `SYSTEM` за розкладом (Archive, Health, Maintenance) | PASS |
| T5: runtime guard — `33` (змінений файл, сторонній скрипт), `34` (`Mode=Warn`), `35` (відкат) | PASS |

### Межі доказу

- Сценарій #335 на живому хості (транзієнтна помилка читання архіву простроченої generation) не відтворювався;
  поведінку покривають регресійні перевірки self-test.
- Для rc.8 не повторено прогони на Windows Server 2012/2012 R2 і на хості з .NET Framework 4.5.x.

**Відомі проблеми (не виправлено в 5.2.5):**

- Ті самі, що для `5.2.5-rc.7` (див. розділ нижче): #422 (з мітигацією
  `'maintenanceSettings.Retention.FailedArchiveDays'`), #300, #501 і retention backup generation після перенесення
  сховища.
- **VSS при ручному запуску Archive з профілю з не-ASCII шляхом.** Сценарій `diskshadow` і metadata `.cab`
  створюються в `%TEMP%` поточного користувача; сценарій записується в UTF-8 без BOM, а `diskshadow` читає його як
  ANSI, тож кириличний шлях профілю в `SET METADATA` ламається: `diskshadow` повертає `3`, Archive — `40`. Завдання
  Планувальника під `SYSTEM` (`%TEMP%` = `C:\Windows\Temp`) не зачеплені. Обхід для ручного запуску: перед
  запуском задати ASCII-каталог у `TEMP`/`TMP`. Є і в `5.2.4`.
- **Maintenance у режимі лише локальних копій щоночі завершується кодом `10`.** При
  `componentSettings.SFTP.Enabled = $false` архівація Trace/exchangAPI для кожної групи пише WARNING «SFTP-сесія
  недоступна — передачу відкладено», хоча для режиму без SFTP очікується PASS/SKIPPED. Дані не втрачаються:
  локальні добові архіви створюються, джерела зберігаються. Є і в `5.2.4` (з `5.2.2`).

## 5.2.5-rc.8 — 2026-10-26

Hotfix від stable `5.2.4` (RELEASE_POLICY §12); містить усе з `5.2.5-rc.7` (нижче).

- **Security: runtime guard: захист від відкату версії не працював для prerelease-версій.**
  `Test-BRAVOVersionDowngrade` розбирав `packageVersion` через `[version]`, який не приймає prerelease-суфікс
  (`5.2.5-rc.7`). Виняток мовчки перехоплювався, тож для будь-якого RC перевірка відкату пропускалась, а
  `BRAVO_VERSION_STATE.json` не оновлювався: RC запускався на сервері, де вже працювала новіша версія, і відкат з
  RC на попередню stable не блокувався кодом `35`. Виявлено smoke-перевіркою пакета `5.2.5-rc.7`. Тепер
  `ConvertTo-BRAVOComparableVersion`/`Compare-BRAVOComparableVersion` порівнюють версії за SemVer: база `X.Y.Z`;
  за однакової бази stable старша за prerelease; prerelease — за dot-ідентифікаторами, числові як рядки цифр
  довільної довжини. Непарсибельна чи синтаксично некоректна `packageVersion` — fail-closed за режимом (`Enforce`
  блокує кодом `35`, `Warn` попереджає; `BRAVO_ALLOW_DOWNGRADE=1` діє як і раніше). Стан пише `highestVersion` (база
  `X.Y.Z`, сумісна з guard 5.2.4) і `highestVersionFull`; пошкоджений стан і далі не блокує. Для stable-версій
  поведінка незмінна. Наслідок для оновлення: якщо на сервері вже запускали новішу версію (напр., `5.3.0-dev`),
  rc.8 тепер блокується кодом `35`. Нові перевірки: `VersionState/PrereleaseNewerThanRecordedPasses`,
  `VersionState/PrereleaseDowngradeBlocks`, `VersionState/PrereleaseOverrideAllowsDowngrade`,
  `VersionState/UnparsableVersionFailsClosed`, `VersionState/PrereleaseRecordsFullAndLegacyBase`,
  `VersionState/HugeNumericPrereleaseComparesNumerically`, `VersionState/PrereleaseAndBuildSyntaxValidated`,
  `VersionState/MalformedPrereleaseFailsClosed`, `VersionState/StateJsonAlwaysParseable`. Перенесено з developer
  (`ebaef1f`, `5d9f86a`). Додатково до developer: ідентифікатори prerelease/build валідуються з якорем кінця рядка
  `\z` замість `$` — інакше ідентифікатор із кінцевим переносом рядка (`5.2.5-rc.1`, `\n` перед `+build`)
  проходив як числовий і міг виглядати новішим за записаний (`VersionState/NewlineInIdentifierFailsClosed`).
  Дефект присутній у `5.2.4` і `5.2.5-rc.1`–`rc.7`.

**Відомі проблеми (не виправлено в 5.2.5-rc.8):** ті самі, що для `5.2.5-rc.7` (див. розділ нижче): #422 (з
  мітигацією `'maintenanceSettings.Retention.FailedArchiveDays'`), #300, #501 і retention backup generation після
  перенесення сховища.

## 5.2.5-rc.7 — 2026-10-26

Hotfix від stable `5.2.4` (RELEASE_POLICY §12); містить усе з `5.2.5-rc.6` (нижче).

- **Fix: Maintenance: автоматична реставрація після відкоту повторювалась щоночі без ліміту (#438).**
  Коли `bravocmd r` давав критичні зміни моделі й виконувався успішний відкат (`rollback=SUCCESS`), плановий
  слот лишався невиконаним, і кожна наступна ніч знову зупиняла служби, запускала `bravocmd r` і відкочувала.
  Тепер `BRAVO_RESTORE_STATE.json` веде лічильник невдалих спроб; після **2** поспіль відкотів з однаковим
  відбитком збою (`RollbackSignature` — відсортований набір імен критичних файлів і підмножина відсутніх,
  або клас збою для ранніх виходів порівняння; розміри файлів не враховуються) автоматична реставрація
  блокується: служби заради неї не зупиняються і не утримуються, модель не змінюється. Нові поля стану:
  `RollbackRetryCount`, `RollbackSignature`, `RestoreAttemptInProgress`; старий файл стану без них
  поводиться як раніше (0 спроб), а повернення на `5.2.5-rc.6` / `5.2.4` ігнорує ці поля й втрачає лічильник.
  Лічильник записується write-ahead (атомарно, перед `bravocmd r`): перервана на цьому етапі спроба теж
  рахується. Спроба, припинена до деструктивного кроку (немає lock, вікно закрилось, before-архів не створено,
  службу не зупинено, не вдалося записати лічильник), не рахується. Кожна заблокована ніч не мовчазна:
  `WARNING` у журналі Maintenance і критичне сповіщення, доки блок діє; ніч, на якій ліміт досягнуто,
  завершується кодом `43` з критичним сповіщенням. Recovery-завдання, якому на заблокованій ночі більше нічого
  робити, завершується кодом `10` (`SuccessWithWarnings`, жовтий підсумок), а не `0`, як раніше; без блокування
  поведінка не змінилась (код `0`).
  `-ForceRestore` ліміт не обмежує. Успішна примусова або звичайна реставрація скидає лічильник; невдалий
  `-ForceRestore` змінює лише поля лічильника (наявні `Status`/`ScheduledOccurrence` не чіпає, відсутні
  створює порожніми, щоб файл стану лишався читабельним для `5.2.4` після rollback) і ніколи не знижує
  вже досягнутий ліміт. Лічильник не скидається ні новою ніччю, ні зміною планового слоту реставрації, ні
  іншим набором критичних файлів.
  **Як зняти блок (дія оператора).** Спершу з'ясуйте причину збою за журналом Maintenance (`rollback=SUCCESS`,
  перелік критичних файлів у критичному сповіщенні). Потім або запустіть `.\BRAVO_MAINTENANCE.ps1 -ForceRestore`
  (успішна реставрація скидає лічильник), або зупиніть Maintenance/Recovery і обнуліть поле `RollbackRetryCount`
  у `%ProgramData%\BRAVO\State\BRAVO_RESTORE_STATE.json`; після цього наступний плановий слот знову виконається
  автоматично.
  **Пошкоджений стан.** Якщо `BRAVO_RESTORE_STATE.json` існує, але не читається (порожній, обірваний JSON),
  автоматична реставрація блокується (fail-closed, `ERROR` у журналі); сама перевірка файл не змінює, а перед
  будь-яким наступним записом стану його копіюють як `BRAVO_RESTORE_STATE.json.corrupt-<yyyyMMdd_HHmmss_fff>`.
  Блок знімається так само: виправте чи видаліть файл, або успішний `-ForceRestore`.
  **Retention:** поки лічильник > 0, сесії архівів реставрації, що мають лише `before` (невдалі спроби), не
  зараховуються до `Restore.ArchivesKeepCount` і не видаляються — остання повна пара `before`/`after` переживає.
  Стан реставрації тепер записується атомарно (тимчасовий файл + заміна), а читається з явним UTF-8; запис
  більше не лишає обірваний файл при збої. Нового ключа конфігурації немає. Перенесено з developer (PR #456;
  атомарний запис стану — з bf8e958). Дефект присутній і в `5.2.4`.
- **Fix: Archive: retention видаляв повну (COMPLETE) резервну копію як «невдалу» (#335).**
  `Remove-BRAVOExpiredBackupGenerations` відносила generation до гілки `failedArchiveRetentionDays` за
  результатом сьогоднішньої повторної перевірки, а не за записаним статусом. COMPLETE копія, яку в момент
  retention не вдалось перевірити (один пошкоджений архів, транзієнтна помилка читання), через 30 днів
  видалялась разом із цілими архівами інших компонентів навіть при `enableArchiveDeletion = $false` і без
  попередження. Тепер гілку визначає записаний статус: COMPLETE видаляється лише за `archiveRetentionDays` і
  лише при `enableArchiveDeletion`; пошкодження COMPLETE дає WARNING «Пошкоджена резервна копія» і не веде до
  видалення. Повний SHA512 рахується лише для вибору `minimumRetainedVerifiedBackups` захищених, коли
  `enableArchiveDeletion = $true` і є прострочені COMPLETE generation; для WARNING — дешева перевірка без
  читання вмісту. Шляхи архівів перебудовуються як у відновленні (fail-closed): після перенесення сховища
  manifest-и не стираються, а архіви не лишаються сиротами. Manifest видаляється останнім і лише після своїх
  архівів; помилка на одній generation не зупиняє решту. Generation з типом компонента, якого немає в
  поточних налаштуваннях, не видаляється (WARNING). Архіви без manifest-а лише рахуються в рядку «Аудит
  retention». Видалено мертву `Remove-OldBackupSets`.
  Додатково до developer: поки перевірених (SHA512) COMPLETE generation менше за
  `minimumRetainedVerifiedBackups`, retention не видаляє жодної COMPLETE за віком (WARNING) — неперевірена
  через транзієнтну помилку читання копія може бути останньою цілою.
  Також (#363): generation з відсутнім, `null`, порожнім чи нерозбірливим `startedAt` не видаляється жодною
  гілкою і не витісняє захищені (WARNING); гілка невдалих застосовується лише до статусів `FAILED` і
  `INCOMPLETE`, інший не-COMPLETE статус (порожній, `RUNNING`, значення майбутньої версії) зберігається з
  WARNING. Час `\/Date(ms)\/` розбирається як відомий; UTC переводиться в локальний час перед порівнянням.
  Нових ключів конфігурації немає, значення за замовчуванням не змінились (README виправлено: захист
  `minimumRetainedVerifiedBackups` типово `2` і рахується по generation). Тимчасова мітигація для `5.2.4` —
  `enableFailedArchiveDeletion = $false` у local config. Перенесено з developer (PR #344, #363). Дефект
  присутній у `5.2.4`.
- **Fix: Archive, Health: таймаут перевірки SFTP і lock `BRAVO_WINSCP` (#290).**
  `Test-SFTPConnection` (Archive) після таймауту вбивала WinSCP і кидала виняток раніше, ніж
  `Complete-BRAVOProcessOutputCapture` звільняла lock `BRAVO_WINSCP`. Викликачі (ручний `-SyncBAZA` і `Main`)
  не мають `try`, тому прогін завершувався кодом 90 замість шляху «SFTP недоступний», а lock лишався
  захопленим. Тепер при таймауті ресурси звільняються, у журнал пишеться ERROR, функція повертає `$false`, і
  діє наявна обробка збою SFTP з кодом 50. Значення кодів завершення не змінено. В Archive і в SFTP-перевірці
  Health (`Invoke-WinSCPHealthSession`) lock звільняється лише після підтвердженого завершення WinSCP: якщо
  процес не завершився, lock лишається до завершення процесу BRAVO, а прогін іде фатальним шляхом, щоб не
  запустити другий WinSCP паралельно. Регресія: `Archive/SftpConnectionTimeoutReturnsFalse`,
  `Archive/SftpConnectionTimeoutReleasesWinSCPLock`, `Archive/SftpConnectionTimeoutLogsError`,
  `Archive/SftpConnectionTimeoutKeepsLockWhileWinSCPAlive`, `Health/SftpConnectionTimeoutKeepsLockWhileWinSCPAlive`.
  Перенесено з developer (PR #387, #446).
- **Security: Health: WinSCP-скрипт з обліковими даними створюється з захищеним DACL (#469).**
  Командний файл SFTP-перевірки Health містить SFTP URL з обліковими даними і раніше створювався в
  temp-каталозі з успадкованими правами. Тепер його шлях видає canonical `New-BRAVOWinSCPTemporaryScriptPath`
  (`BRAVO.ArchiveRuntime`, той самий helper, що в Archive/DataRestore): файл одразу має protected DACL
  (поточний обліковий запис, SYSTEM, Administrators) і прибирається через
  `Remove-BRAVOWinSCPSensitiveTemporaryScript`. Якщо helper недоступний, SFTP-перевірка скасовується без
  запису облікових даних. Регресія: `Health/WinSCPScriptUsesProtectedHelper`. Перенесено з developer (PR #469).
- **Fix: Maintenance: рішення про реставрацію перевіряється після lock і перед `bravocmd.exe` (#476).**
  Рішення про реставрацію обчислювалось один раз до очікування lock (до `OperationLockWaitMinutes`). Якщо інший
  прогін за цей час виконав той самий слот, спожив тижневу квоту примусовою реставрацією, вичерпав ліміт повторів чи
  пошкодив `BRAVO_RESTORE_STATE.json`, цей прогін повторював деструктивну реставрацію за застарілим знімком. Тепер
  рішення рахує чиста `Get-BRAVOMaintenanceRestoreDecisionSnapshot` (час заморожено, читає лише файли) до lock, одразу
  після нього (до запису `Pending` і зупинки служб) і безпосередньо перед `bravocmd.exe`;
  `Get-BRAVOMaintenanceRestoreSnapshotVeto` може лише заборонити реставрацію (`SucceededByOtherRun`, `StateCorrupt`,
  `RetryBlocked`, `WeeklyQuotaConsumed`, `NoLongerDue`), `-ForceRestore` вето не підлягає. Скасування через ліміт чи
  пошкоджений стан — `WARNING` і критичне сповіщення; Recovery без іншої роботи після скасування завершується кодом
  `0` (`10` для ліміту чи пошкодженого стану).
- **Fix: Maintenance: виняток після запуску `bravocmd.exe` — код `43`, служби не стартують (#477).**
  Виняток посеред деструктивної фази потрапляв у загальний `catch` як збій архівації (код `40`), а
  `modelIntegrityEstablished` лишався `true` — служби піднімалися над напіввідновленою моделлю. Тепер прапорець
  цілісності стає `false` з моменту запуску `bravocmd.exe` до результату перевірки/відкату. Виняток після запуску:
  код `43`, спробу пораховано (клас `CLASS:EXCEPTION-AFTER-BRAVOCMD`, рівно один раз), служби не стартують,
  quiescence-маркер лишається suppressed, retention архівів реставрації пропускається. Те саме для `rollback=FAILED`:
  ненульовий код `bravocmd.exe` чи прапорець перевірки розмірів більше не підміняють `43` на `40`/`41`. Виняток до
  запуску `bravocmd.exe` — як раніше, код `40`.
  Перенесено з developer (PR #485) з адаптацією до 5.2.x: без #321 (реставрація при Disabled-службі), #297
  (повторне самовідновлення типів запуску після lock) і #316 (закриття клієнтів); повторна перевірка ліміту у
  write-ahead лишається з #438. Нових ключів конфігурації немає.
**Відомі проблеми (не виправлено в 5.2.5-rc.7):**

- **Retention архівів реставрації може видалити старі «непридатні» сесії без доказу пошкодження (#422).**
  `Remove-OldRestoreArchives` вважає непридатною сесію, жоден архів якої не пройшов перевірку, незалежно від
  причини (таймаут чи відсутність 7-Zip, ACL, `Wrong password` після ротації пароля архіву), і видаляє її, коли
  вона старша за `Retention.FailedArchiveDays` (типово 30). Виправлення спирається на зміни 5.3 (#300) і
  перенесено в 5.3 (рішення власника). Тимчасова мітигація: збільшити
  `'maintenanceSettings.Retention.FailedArchiveDays'` у `BRAVO.local.config` (напр., `365`) і не змінювати пароль
  архіву без перевірки старих сесій реставрації.
- **Старий пошкоджений архів у retention Maintenance дає код `41` щоночі (#300).** Перенесено в 5.3.
- **Синхронізація BAZA_APP у режимі `BAZA.Mode=Legacy`: файли, створені під час синхронізації, дають хибний
  результат ПОМИЛКА (#501).** Не входить у 5.2.5 (рішення власника).
- **Retention backup generation після перенесення сховища.** Якщо записаний у manifest шлях архіву тимчасово
  недоступний (диск офлайн, ACL), retention шукає файл у канонічному каталозі компонента, як і відновлення. Для
  простроченої generation це може видалити manifest і лишити архів за старим шляхом без посилання (дані не
  видаляються). Відрізнити тимчасово недоступний старий диск від перенесеного сховища неможливо.

## 5.2.5-rc.6 — 2026-10-08

Hotfix від stable `5.2.4` (RELEASE_POLICY §12); містить усе з `5.2.5-rc.5` (нижче).

- **Fix: Maintenance: хибний відкат моделі після реставрації через ущільнення малих файлів (exit 43).**
  Самоперевірка реставрації (`Compare-FileSizes`) оголошувала критичною зміну невеликого табличного файлу,
  який `bravocmd` repair штатно ущільнив (4,5 КБ → 2,0 КБ, -55,6%), — і `Invoke-BRAVOModelRestoreRecovery`
  відкочував модель із before-архіву, прогін завершувався кодом 43. Тепер для файлів, менших за поріг до
  реставрації (новий ключ `maintenanceSettings.Restore.IntegritySmallFileThresholdBytes`, типово 1048576 байт
  = 1 МБ), відсоткове правило й правило «≤ 2048 байт після» не застосовуються: критичними для них лишаються
  лише зникнення (логіка відсутніх файлів без змін) та обнулення до 0 байт. Помітне зменшення такого файлу
  видно в журналі рядком `[INFO]` «Зменшення розміру малих файлів MODEL …» — без сповіщення й без відкату.
  Файли від порогу й більші перевіряються незмінним правилом (зменшення на 50% і більше або до ≤ 2048 байт —
  критично). Некоректне значення ключа (не ціле, від'ємне, понад 104857600) не вимикає перевірку: діє
  типовий 1 МБ і `[WARNING]` у журналі; `0` — правило 50% для всіх файлів. Ключ додано в `BRAVO.config`
  (`maintenanceSettings.Restore`) і `BRAVO.local.config.example`; відсутній ключ у старій конфігурації =
  типовий 1 МБ. Перенесено з developer (PR #439). Дефект присутній і в `5.2.4`.

## 5.2.5-rc.5 — 2026-10-06

Hotfix від stable `5.2.4` (RELEASE_POLICY §12); містить усе з `5.2.5-rc.4` (нижче).

- **Fix: Maintenance: перевірка розмірів `.md` виконується після реставрації моделі, а не до неї.**
  bravocmd repair штатно стискає `.md`: у реальному прогоні файл 1,64 ГБ (понад ліміт 1536 МБ) після
  реставрації став 1,21 ГБ, але сповіщення «.md перевищує ліміт» уже пішло, бо перевірка стояла перед
  реставрацією. Тепер порядок кроків: `[4/8]` Реставрація моделі, `[5/8]` Перевірка розмірів `.md`
  (раніше навпаки), решта нумерації без змін. Дозвіл на файлові операції BRAVO (реставрація і trace)
  обчислюється один раз (`$bravoFilePhaseAllowed`), тож обидві фази бачать той самий стан служби.
  Самоперевірка реставрації (`Compare-FileSizes`: зниклий або обнулений файл, зменшення на 50% і
  більше) не змінена. Перенесено з developer (PR #376). Дефект присутній і в `5.2.4`.

- **Change: прибрано нагадування про застарілі оновлення Windows (перенесено з developer, PR #377).**
  BRAVO_HEALTH у кожному прогоні писав WARNING «Останнє оновлення Windows встановлено … дн. тому»
  (або «Не вдалося визначити дату останнього оновлення Windows»), якщо останній hotfix старший за
  120 днів. На результат і код завершення нагадування не впливало, але повторювалось щоразу в
  консолі та журналі Health. Виклик прибрано з Health, а функцію
  `Get-BRAVOWindowsPatchLevelRecommendation` — з модуля `BRAVO.Compatibility`. Перевірки платформи
  (ОС, build, рівень підтримки ОС, PowerShell, .NET) і нагадування про застарілий PowerShell лишились
  без змін. Перевірку `Compatibility/WindowsPatchLevelRecommendation` видалено,
  `Runtime/WindowsPatchLevelOnlyInHealth` замінено на `Runtime/NoWindowsPatchLevelReminder`.

## 5.2.5-rc.4 — 2026-10-04

Hotfix від stable `5.2.4` (RELEASE_POLICY §12); містить усе з `5.2.5-rc.3` (нижче).

- **Fix: перевищення порогу діапазонів ID більше не ховає решту перевірок Maintenance у сповіщенні.**
  Коли `Test-RangeIdUsage` фіксував перевищення порогу (`range_id_log.json`), запис потрапляв у
  `CriticalErrorsList`, і `Send-FinalReport` будував фінальне сповіщення ЛИШЕ з цього списку:
  статуси реставрації, `.md`, trace, очистки, вільного місця, проблемні етапи ("Також потребує
  уваги") і попередження з `NotificationAlertQueue` до оператора не доходили, хоча самі перевірки
  виконувались. Тепер блок "Виконано:" будує окремий helper
  `Get-BRAVOMaintenanceFinalReportCheckLines`, і він додається в КОЖНУ гілку фінального звіту:
  критична гілка містить записи `CriticalErrorsList`, попередження з черги і статуси етапів;
  гілка черги попереджень — попередження і статуси етапів. Збій побудови блоку статусів лише
  логується (`Get-BRAVOMaintenanceFinalReportCheckLinesSafe`) і не забирає саме сповіщення про
  проблему. Дефект присутній і в `5.2.4`. Нові перевірки:
  `Maintenance/RangeIdAlertKeepsOtherChecksInFinalReport`,
  `Maintenance/AlertQueueFinalReportIncludesCheckStatuses`,
  `Maintenance/FinalReportCheckLinesFailureKeepsAlert`.

## 5.2.5-rc.3 — 2026-10-02

Hotfix від stable `5.2.4` (RELEASE_POLICY §12); містить усе з `5.2.5-rc.2` (нижче).

- **Fix: на Windows Server 2012/2012 R2 заплановані завдання завершувались з кодом 1 без логу.**
  Runtime перемикав кодову сторінку консолі на UTF-8 (65001). У консолі SYSTEM (сесія 0)
  на Windows до 10 після цього перший `Write-Host` з кирилицею падав з Win32 `0x1F`
  ("A device attached to the system is not functioning"), тож `BRAVO_ARCHIV`,
  `BRAVO_ARCHIV_HEALTH` і `BRAVO_MAINTENANCE` гинули до відкриття журналу. Ручний запуск
  з консолі адміністратора дефекту не показував. Новий `Test-BRAVOConsoleCodePageChangeSafe`
  (BRAVO.Compatibility): на Windows < 10 у неінтерактивній сесії кодова сторінка консолі не
  змінюється (`$OutputEncoding` для зовнішніх програм — як і раніше); Windows 10+ та
  інтерактивні запуски — без змін. Дефект присутній і в `5.2.4`.

## 5.2.5-rc.2 — 2026-10-01

Hotfix від stable `5.2.4` (RELEASE_POLICY §12); містить усе з `5.2.5-rc.1` (нижче).

- **Fix: на хостах з .NET Framework < 4.6.1 `BRAVO_SETUP -Action Scheduler` зупинявся на
  dry-run (#319).** `ServiceController.StartType` з'явилась лише в .NET 4.6.1; на Windows
  PowerShell 5.1 поверх .NET 4.5.x пряме `$service.StartType` під `Set-StrictMode -Version 2.0`
  кидає `PropertyNotFoundStrict`, тож `BRAVO_DRY_RUN.ps1` завершувався
  `[FAIL] Dry-run: The property 'StartType' cannot be found` і Setup зупиняв усі етапи
  (fail-closed). Дефект присутній і в `5.2.4`. Перенесено з `developer` канонічний
  `Get-BRAVOServiceStartMode` (BRAVO.System): `StartType` читається через
  `PSObject.Properties`, далі — вже отриманий `Win32_Service.StartMode` або WMI через
  `Get-BRAVOWmiInstance`; невідомий тип запуску -> `Unknown`, а не виняток. На нього
  переведено dry-run, Maintenance (Apache і керовані служби), DataRestore і
  `Set-BRAVOBootRestoreServiceStartType` (невідомий тип запуску службу не змінює; у режимі
  утримання служб — класифікований збій).
- **Fix: Health на тих самих хостах завершувався з exit 90 (#295).** `Get-ManagedServiceHealthIssues`
  читає `StartType` через `PSObject.Properties`, тож WMI-fallback знову виконується.

## 5.2.5-rc.1 — 2026-10-01

Hotfix від stable `5.2.4` (RELEASE_POLICY §12).

- **Fix: недосяжний UNC більше не обриває DataRestore і self-test ("The network path was not found").**
  На доменному сервері з Windows PowerShell 5.1 `Test-Path` по недосяжному UNC-хосту
  піднімає помилку провайдера замість `$false`; під `$ErrorActionPreference = 'Stop'`
  self-test 5.2.4 обривався з `[FAIL] Fatal` одразу після
  `DataRestore/PlanInPlaceUsesDiscoveryAndPrerestoreName`, а решта DataRestore-перевірок не
  виконувалась. Windows CI цього не бачив: там тестове ім'я хоста не резолвиться.
  Додано helper `Get-BRAVODataRestorePathProbe` (`-ErrorAction Stop` + try/catch ->
  `Exists`/`Error`); через нього йдуть write-probe free-space preflight (з захистом від
  нескінченного циклу на корені тому/share), перевірка `-TargetPath` і цілі компонента в
  `Get-BRAVODataRestorePlan` (недоступність -> класифікована відмова плану, fail-closed) та
  перевірка out-of-place кореня перед створенням (`RestoreFailed` замість некатегоризованого
  винятку). Self-test імітує недосяжний хост заглушкою `Test-Path` у script-scope
  self-test-модуля, тож CI проходить той самий шлях, що й доменний сервер. Нові перевірки:
  `DataRestore/PlanClassifiesUnreachableUncTarget`,
  `DataRestore/UnreachableUncTargetIsClassifiedNotFatal`,
  `DataRestore/WriteProbeWalkUpSuppressesPathProviderErrors`.

## 5.2.4 — 2026-09-13

Stable promotion від прийнятого `5.2.4-rc.1` (нижче) — real-server acceptance
на production-сервері парку. Зведені докази —
`docs/BRAVO_524_RC1_ACCEPTANCE_EVIDENCE_20260913.md`.

Промоція лише метаданих: жодної функціональної runtime-зміни відносно
`5.2.4-rc.1`. `.ps1`/`.psm1`/`.psd1` не змінювались, `ModuleVersion` усіх 18
модулів уже дорівнює базовій версії `5.2.4`.

### Результат acceptance

Чотири прогони архівації на томі `D:` (931.51 GB ємності, ~715 GB вільних,
сукупна потреба `AggregatedRequiredGB = 0.0686` GB):

| Поріг | `EstimatedSpaceMarginPercent` | Exit | Рішення |
|---|---|---|---|
| 20 GB | 25 | 0 | усе `Success` |
| 730 GB | 25 | 10 | `BelowHealthFloorButRequirementSatisfied`, `Blocks=False` |
| 20 GB | 2000 | 0 | усе `Success`, потреба 0.07 → 1.15 GB |
| 1000 GB | 25 | 0 | `BelowHealthFloorButRequirementSatisfied`, `Blocks=False` |

Кожен прогін — `COMPLETE`, 3 з 3 компонентів, SFTP 7 з 7, post-backup
health OK. Прогін з порогом 1000 GB окремо цінний: поріг перевищує повну
ємність тому, тобто недосяжний навіть на порожньому диску — під 5.2.3 це
був би вічний жорсткий блок. Жодного `BelowFloorEstimateNotPeakSafe` у
логах кандидата немає.

Артефакт прив'язано до CI: незалежно відтворений `git archive` з тега дав
той самий SHA-256, що й лог збирання (run `34755687320`). Self-test з
розпакованого артефакту — 1539 перевірок, 0 помилок.

### Межі доказу

Стеля за розміром джерела (`HistoryCappedBySource`) і bootstrap-компонент
без історії на сервері **не відтворені**: джерела там значно більші за
history-оцінку навіть із 20-кратним запасом, а всі три компоненти мають
валідну історію. Обидві гілки покриті юніт-тестами через реальний обхід
файлової системи.

### Знайдено під час acceptance, винесено в 5.3.0

Дві неблокуючі P2-позиції, кандидат через них не змінювався
(`docs/BRAVO_530_DISK_SPACE_HEALTH_SIGNAL_TASK.md` §3, §4):

- зведений операторський рядок рішення приписує шляхам причину першої
  entity тому — успадковано з 5.2.3, структурований лог правдивий;
- `MinimumFreeSpaceGB` лишився жорстким гейтом для Maintenance, тоді як
  для Archive став сигналом здоров'я; ключ у них спільний, тож підняття
  порогу заради архівації ламає обслуговування.

## 5.2.4-rc.1 — 2026-09-13

Hotfix-кандидат до 5.2.3. Одна змістовна зміна: **`MinimumFreeSpaceGB`
більше не блокує архівацію, якщо місця для самої операції вистачає.**

### Що було не так

5.2.3 перетворила поріг вільного місця з захисту здоров'я тому на гейт
операції. Наслідок відтворений на production-сервері парку 13.09.2026: 715.46 GB
вільного, розрахункова потреба 0.0686 GB — і `exit 40`, бо поріг стояв
вище за вільне місце.

Обґрунтуванням 5.2.3 було «оцінку не доведено peak-safe», а названими
причинами — retained generations і `.work`. Жодна не витримує перевірки:
`.work` лежить на тому самому томі й публікується ПЕРЕЙМЕНУВАННЯМ
(`New-BRAVOTemporaryArchivePath`), тобто в піку тримає один розмір архіву,
а не два; наявні генерації вже враховані у виміряному `AvailableGB`, бо
вимір відбувається до створення нової. Реальною дірою було інше —
компонент без валідної історії взагалі випадав з оцінки.

### Виправлено

- **`RequirementPolicy` для Archive: `ArchiveNotPeakSafe` →
  `ArchivePeakSafe`.** Поріг знову є тим, чим задумувався: індикатором
  здоров'я тому. Below-floor при достатній вимозі дає WARNING
  (`BelowHealthFloorButRequirementSatisfied`) і ДОЗВОЛЯЄ прогін.
  Блокує лише невиконана вимога (`EstimatedRequirementNotMet`).
- **Компонент без історії більше не випадає з оцінки.**
  `Get-BRAVOArchiveEstimatedSpaceRequirement` виводить його вимогу з
  нестиснутого розміру джерела. Архів фізично не може бути більшим за
  своє джерело, тому `sourceBytes * (1 + SourceOverheadPercent/100)` —
  доведена верхня межа, а не прогноз. До 5.2.4 перший запуск компонента
  проходив узагалі без перевірки вимоги.
- **History-оцінка обмежується згори тією ж межею.** Якщо джерело
  зменшилось із часу останнього архіву, вимога зменшується разом з ним
  (`EstimateBasis = HistoryCappedBySource`). Стеля робить вимогу
  тіснішою і ніколи не більшою.

Порожнє або невимірюване джерело стелі не дає — інакше нульовий вимір
обнулив би вимогу компонента, який має що архівувати.

### Операційний вплив

Скасовує **обидва** попередження про розкатку з розділу 5.2.3 нижче в
частині блокування: сервер, який проходив поріг лише завдяки below-floor
relaxation у 5.2.1/5.2.2, після 5.2.4 знову проходить. `ExcludedDrives`
і далі не приховує нестачу місця на required volume — ця частина 5.2.3
лишається чинною і правильною.

Нових конфігураційних ключів немає. `SourceOverheadPercent` — параметр
функції зі значенням за замовчуванням 2%.

### Перевірка

Регресії: `Archive/A24` (below-floor при достатній вимозі ДОЗВОЛЯЄ —
інвертований відносно 5.2.3), `Archive/A25` (невиконана вимога блокує й
далі), `Archive/A26` (bootstrap несе вимогу з джерела),
`Archive/EstimatedSpaceBootstrapUsesSourceUpperBound`,
`…HistoryCappedBySmallerSource`, `…EmptySourceDoesNotZeroRequirement`.
Real-server acceptance (`RELEASE_POLICY.md` §9) — окремий крок,
обов'язковий перед промоцією у stable.

## 5.2.3 — 2026-09-13

Stable promotion від прийнятого `5.2.3-rc.6` (нижче) — real-server acceptance
на production-сервері парку, де раніше провалився rc.3. Усі
обов'язкові перевірки `RELEASE_POLICY.md` §9.1 закриті; зведені докази —
`docs/BRAVO_523_RC6_ACCEPTANCE_EVIDENCE_20260913.md`.

Ключове з acceptance:

- дві повні архівації, друга — з бойового кореня `C:\Program Files\BRAVO-Toolkit`
  (generation `20260913_044758`, COMPLETE, 3 з 3, один VSS Snapshot Set,
  SHA512 і 7-Zip integrity OK, SFTP + BAZA_APP OK, post-backup health OK,
  exit 0);
- Maintenance — УСПІШНО, exit 0; health — усі копії актуальні;
- restore drill з явним `-GenerationId 20260913_035104` — 3 з 3 компоненти
  PASS з ОДНІЄЇ COMPLETE-генерації;
- запуск завдань від `NT AUTHORITY\SYSTEM`: `BRAVO_ARCHIV_HEALTH` і
  `BRAVO_MAINTENANCE` — `LastTaskResult = 0`; наскрізний SYSTEM-dry-run
  `BRAVO_TASKS_DIAGNOSE` — усі перевірки PASS;
- self-test на сервері — **1535 PASS / 0 FAIL**, exit 0, у т.ч. з бойового
  кореня; `BRAVO_RUNTIME_GUARD.ps1` — цілісність 87 файлів підтверджена;
- нова operation-aware disk-space policy перевірена в обидва боки:
  позитивні сценарії (місця вистачає, том поза операцією, Maintenance
  `ROOT_LIMS`) і блокувальні — `BelowFloorEstimateNotPeakSafe` та
  `ExclusionIgnoredForRequiredVolume`, обидва exit 40, з підтвердженим
  відкатом у бойову конфігурацію.

Побічно під час acceptance усунено ваду конфігурації production: усі чотири
завдання гілки `\BRAVO\` вказували на тимчасову теку `C:\Temp\BRAVO_523_rc3\kit`
(код rc.3, без ACL) — нічна архівація виконалася б звідти. Переустановка
`BRAVO_SETUP.ps1` перереєструвала завдання на бойовий корінь.

Release-metadata-only зміни відносно прийнятого rc.6: `VERSION.json`
(packageVersion `5.2.3-rc.6` → `5.2.3`, releaseChannel `prerelease` →
`stable`), README.md/BRAVO_SETUP.md заголовки, цей розділ CHANGELOG,
RUNTIME_MANIFEST.json регенеровано. Жодних функціональних runtime-змін
відносно прийнятого rc.6.

Операційний вплив оновлення описаний у розділі `5.2.3-rc.6` нижче —
**прочитати перед розкаткою на парк**.

## 5.2.3-rc.6 — 2026-09-13

**Нумерація:** номери `rc.4` і `rc.5` зайняті двома різними деревами —
паралельною локальною лінією розробника (коміти 2026-09-02, збережені як
`origin/backup/local-5.2.3-rc.5`, тег `v5.2.3-rc.5` не публікувався) і
проміжним metadata-комітом цієї лінії. Щоб жоден із них не плутався з
фінальним кандидатом, цикл продовжено з `rc.6`.

Локальна лінія незалежно виправила той самий disk-space дефект тим самим
механізмом; за основу взято лінію з підтвердженням (CI + real-server), а з
локальної перенесено те, чого в ній не було — fixture-банери самотесту
(`43b6f04`) і `Reason` для dead-code access-гілки. Деталі — коміт `460df95`.
Кандидат після **FAIL acceptance rc.3** на production-сервері парку
(13.09.2026). Три фікси; production-логіку зачіпає лише перший.

- **FIX (disk-space, production):** health-only гілка
  `Test-BRAVODiskSpaceEntity` читала ємність тому викликом із безумовним
  `-Drives @()`, а `Get-BRAVODiskSpaceCapacityObservation` трактує будь-який
  зв'язаний `-Drives` як інжектований список дисків — порожній масив означав
  «тому немає», тож `CapacityState=Unknown` для КОЖНОГО локального тому на
  реальному сервері. Наслідки в бою: порожні рядки `[WARNING] C:\: ` у
  консолі й журналі Archive і Maintenance, втрачене зведення вільного місця
  (`запас: немає даних` у сповіщенні, регресія проти 5.2.1/5.2.2) і
  `exit 10 SuccessWithWarnings` при нульових лічильниках етапів, через що
  фінальне сповіщення йшло в ALERTS як «ПОТРІБНА ДІЯ» на успішному прогоні.
  Тепер `-Drives` передається далі лише коли його зв'язав виклик-сайт;
  health-only результат несе `TotalGB`; невизначена ємність отримує явний
  `Reason = CapacityUndeterminedHealthOnly`; композитор повідомлень більше не
  будує заглушку `<шлях>: ` без причини.
  Регресії: `DiskSpace/S63` (перший тест, що виконує production-гілку
  `System.IO.DriveInfo` без інжектованих дисків) і `DiskSpace/S64`.
- **FIX (self-test):** фікстура планувальника вимикає SFTP через
  `BRAVO.local.config` (новий параметр `-LocalOverrides`), а не текстовою
  заміною в `BRAVO.config`. Стара regex-мутація мовчки не спрацьовувала на
  конфігураціях, де порядок або форма блоків відрізняється від комплектної
  (у файлі два блоки `SFTP = @{`), і підміняла передумову тесту замість того,
  щоб впасти. Оверлей застосовується у фазі 1 — до деривації
  `bazaSyncEffective`, тобто рівно там, де це перевіряється.
- **FIX (self-test):** асерт `Scheduler/BazaSyncTask*` спирається на розклад,
  а не на кількість згадок назви завдання. Кількість згадок залежала від
  того, чи завдання ВЖЕ зареєстроване в Планувальнику машини: на чистому
  раннері CI вимкнене завдання згадується один раз, на сервері з
  установленим комплектом — двічі (план «буде вимкнено» + запис у підсумку),
  бо інсталятор мусить активно вимкнути наявне завдання. Обидві поведінки
  коректні — хибним був асерт. Маркер тепер `StartAt "00:00"`, що в усьому
  `BRAVO.config` належить рівно BAZASync і є ASCII (не залежить від кодової
  сторінки консолі).

### Acceptance rc.3 — FAIL (13.09.2026, production-сервер парку)

- Archive і Maintenance відпрацювали функціонально без помилок (3 з 3
  архівів, VSS, SHA512, SFTP 7/7, BAZA APP, exchangAPI, health 0 errors),
  дефекти — у діагностичному шарі та похідних від нього exit code і
  маршрутизації сповіщення;
- self-test на сервері: 1532 PASS / 1 FAIL
  (`Scheduler/BazaSyncTaskSkippedWhenSftpGloballyDisabled`).

Перевірено після фіксів: CI зелений на `1855891` (усі 5 задач, включно з
повним self-test і DataRestore matrix), self-test на production-сервері парку —
**1535 PASS / 0 FAIL** (03:01, 13.09.2026), тобто на машині, де завдання
BAZASync зареєстроване й де обидві знахідки відтворювались.

Real-server acceptance rc.4 (`RELEASE_POLICY.md` §9) — окремий крок, ще не
проводився. Обов'язковий перед промоцією у stable.

### Операційний вплив оновлення (обов'язково прочитати перед розгортанням)

Обидва пункти детально описані в розділі `5.2.3-dev.1` нижче; тут вони
повторені, бо це той розділ, який читає оператор при оновленні парку:

- **Below-floor relaxation для Archive прибрано.** Сервер, який раніше
  проходив перевірку вільного місця лише завдяки цій поблажці (реальний
  приклад: ~19.4 GB вільно проти порогу 20 GB при розрахунковій потребі
  ~0.2 GB), після оновлення почне блокуватись на цьому кроці. Перед
  оновленням перевірте `Maintenance.Limits.MinimumFreeSpaceGB` — або
  підвищіть фактичне вільне місце, або свідомо знизьте поріг конфігураційно.
- **`ExcludedDrives` більше не приховує нестачу місця на required volume.**
  Виключення тепер придушує лише health-only попередження; якщо диск реально
  потрібен поточній операції (write-required destination або `ROOT_LIMS`),
  блокування залишається (`ExclusionIgnoredForRequiredVolume`).
- **Том, менший за поріг, дає постійне health-попередження.** Приклад із
  acceptance: `G:` має 15 GB загальних при порозі 20 GB, тож
  `BelowHealthFloorNoFreeSpaceRequirement` виникатиме на кожному прогоні
  (exit 10, сповіщення в ALERTS), скільки місця не звільняй. Такі томи
  вносяться в `Maintenance.Limits.ExcludedDrives`.

## 5.2.3-rc.3 — 2026-09-02

Hotfix-кандидат: rc.2 + fixture-only фікс шуму self-test, знайдений і
підтверджений на реальному сервері production-сервер парку (real-server acceptance
`RELEASE_POLICY.md` §9 — rc.2 проходив 1532/0, але з 36 рядками
діагностичного шуму навколо Archive/Maintenance disk-space-тестів).

- **FIX (self-test, Maintenance):** `selftest/BRAVO_SELF_TEST.MaintenanceDiskSpace.ps1`
  ізолював `Invoke-BRAVOMaintenanceDiskSpaceCheck`/`Write-Log` через
  `New-BRAVOSelfTestRuntimeModule`, але не екстрагував `Write-BRAVOMaintenanceLogFile`
  (яку викликає `Write-Log`) і не встановлював `$LOG_DIR`/`$LOG_FILE` перед
  M1-M11. Обидві змінні лишались невстановленими в module-scope цього
  динамічного модуля — `Test-Path $LOG_DIR` резолвився як
  `Test-Path -Path $null`, TerminatingError перехоплювався в catch і друкував
  `"Помилка запису у файл логу: Cannot bind argument to parameter 'Path'
  because it is null."` (36 разів). Сам self-test PASS не постраждав —
  catch обробляв помилку коректно, це був виключно діагностичний шум, не
  прихована регресія.
  Тепер `Write-BRAVOMaintenanceLogFile` екстрагується разом із `Write-Log`,
  і fixture встановлює обидві змінні на ізольований тимчасовий лог-файл
  перед кожним викликом (той самий патерн, що вже використовується в
  ManifestStorage-фрагменті `BRAVO_SELF_TEST.ps1`).
  **Це дефект ізоляції test-harness, не production-логіки** —
  `modules/BRAVO.Maintenance/BRAVO.Maintenance.Runtime.ps1` не змінено;
  реальний `BRAVO_MAINTENANCE.ps1` завжди виконує top-level ініціалізацію
  `$LOG_DIR`/`$LOG_FILE` до будь-якого `Write-Log`.
  Regression coverage: `Maintenance/DiskSpaceFixtureLogWritesWithoutPathError`.

Локальні гейти: повний `BRAVO_SELF_TEST.ps1` (1533 PASS / 0 FAIL — +1 новий
regression-тест). Пошук "Cannot bind argument to parameter 'Path'" і
"Помилка запису у файл логу" у новому логу self-test — 0 входжень.
Real-server acceptance для rc.3 на production-сервері парку — окремий крок, продовжується
з місця зупинки rc.2.

## 5.2.3-rc.2 — 2026-09-02 (superseded by rc.3)

Hotfix-кандидат: rc.1 + вузький фікс self-test-ізоляції, знайдений і
підтверджений на реальному сервері production-сервер парку (real-server acceptance
`RELEASE_POLICY.md` §9, не через локальний self-test — там rc.1 проходив
чисто).

- **FIX (self-test, DiskSpace):** `Resolve-BRAVODiskSpaceStorageIdentity`
  (§35.1 bootstrap — walk up до найближчого існуючого предка) виконувала
  реальний `Test-Path` проти літерального `DisplayPath` з self-test
  фікстур (`'D:\ARCHIV\MODEL'`, `'E:\ARCHIV\...'`) незалежно від
  інжектованого `-Drives`-мока, який підміняв лише
  `DriveType`/`AvailableFreeSpace`. Тому результат 11 self-test сценаріїв
  (`DiskSpace/S16` ×2, `Archive/A4,A5,A9,A10,A14,A17,A19,A24,A25`) залежав
  від того, чи фізично існують диски `D:`/`E:` на хості, що запускає
  self-test — на production-сервері парку (лише `C:`) усі 11 падали з
  `Reason=VolumeResolutionFailed`, хоча той самий коміт `5270280` проходив
  1532/0 на dev-машині з дисками `D:`/`E:`. Тепер bootstrap-перевірка
  існування довіряє мок-масиву, коли `-Drives` інжектовано; виробнича
  поведінка (реальні виклики з `BRAVO_ARCHIV`/`BRAVO_MAINTENANCE`, без
  `-Drives`) не змінена.
  **Це дефект непортативності self-test-фікстур, не самого
  disk-space-класифікатора** — production-виклики передають реальні
  шляхи з конфігурації, де реальний `Test-Path` є очікуваною поведінкою.

Локальні гейти: повний `BRAVO_SELF_TEST.ps1` (1532 PASS / 0 FAIL, ті самі
11 сценаріїв, що впали на production-сервері парку, тепер PASS). Real-server acceptance
для rc.2 на production-сервері парку — окремий крок, продовжується з місця зупинки rc.1.

## 5.2.3-rc.1 — 2026-08-31 (superseded by rc.2)

Release-metadata-only promotion `5.2.3-dev.1` → `5.2.3-rc.1` (`hotfix/5.2.3`),
per `RELEASE_POLICY.md` §8. Без функціональних runtime-змін відносно `5.2.3-dev.1`
(нижче) — лише `packageVersion`, заголовки README.md/BRAVO_SETUP.md, цей запис.

Заодно виправлено `releaseChannel` у `5.2.3-dev.1`: мало бути `development`
(RELEASE_POLICY.md §5.3, dev-релізи), помилково стояло `prerelease` —
знайдено `ci\Test-BRAVOReleasePolicy.ps1`, який не запускався до цього
моменту. Для самого `5.2.3-rc.1` значення `prerelease` коректне й без змін.

Локальні гейти: повний `BRAVO_SELF_TEST.ps1` (1532 PASS / 0 FAIL), Parser,
PSScriptAnalyzer (блокуючий ruleset), Runtime Manifest, Tools Manifest,
`ci\Test-BRAVOReleasePolicy.ps1` — усі PASS. Real-server acceptance
(RELEASE_POLICY.md §9) ще не проводився — обов'язковий перед promotion у
`master`.

## 5.2.3-dev.1 (fix/5.2.3-operation-aware-disk-space, у розробці)

Operation-aware disk-space policy для `BRAVO_ARCHIV`/`BRAVO_MAINTENANCE`: усуває
false-positive блокування, коли мало вільного місця на локальному Fixed-диску,
який поточна операція фактично не використовує (типовий приклад: C: з
runtime/логами при архівації на D:/E:).

Base: `v5.2.2` (`15ce820`), гілка `fix/5.2.3-operation-aware-disk-space` ←
`hotfix/5.2.3`.

### Додано
- **`modules/BRAVO.DiskSpace`** — новий канонічний shared classifier: розділяє
  `Participates`/`RequiresAccess`/`RequiresFreeSpace` для кожного volume/шляху,
  групує write-required entities за `CapacityKey` (не за окремим шляхом),
  підтримує `RequirementGranularity` (`Entity`/`CapacityGroup`/`Unknown`) і
  безпечний floor-fallback (`KnownRequiredLowerBoundGB`/`ResidualAvailableGB`)
  для невідомої частини вимоги. `Blocks` монотонний у межах одного evaluation.
  Використовується і Archive, і Maintenance — одна політика замість двох
  незалежних реалізацій.
- `BRAVO_ARCHIV`: `Resolve-BRAVOArchiveSpaceDecision` будує health-only sweep
  усіх локальних Fixed-дисків + per-компонент SOURCE (не потребує вільного
  місця)/ARCHIVE_DESTINATION (потребує, оцінка з
  `Get-BRAVOArchiveEstimatedSpaceRequirement`, без змін) і передає це в
  спільний класифікатор.
- `BRAVO_MAINTENANCE`: `Invoke-BRAVOMaintenanceDiskSpaceCheck` замінює
  глобальний прохід по всіх Fixed-дисках на health-only sweep +
  єдину write-required ціль `ROOT_LIMS` (усі write-операції Maintenance —
  ARC_DIR/TRACE_DIR/логи — похідні від цього дерева; жодна Maintenance-операція
  сьогодні не має exact-оцінки вимоги, тому `RequirementGranularity=Unknown` і
  чинний floor застосовується коректно лише до цього тому).

### Змінено (навмисне посилення політики, не регресія)
- **Below-floor relaxation для Archive прибрано.** У 5.2.1/5.2.2
  `Merge-BRAVOArchiveSpaceCheckResults` (реальний production acceptance
  2026-08-25) знижував фіксований поріг до WARNING, коли розрахункова оцінка
  доводила достатність місця САМЕ для того диска. У 5.2.3 ця relaxation
  вимкнена (`PeakSafeEstimate=false`): below-floor тепер БЛОКУЄ
  (`BelowFloorEstimateNotPeakSafe`), навіть якщо оцінка достатня. Причина:
  `Get-BRAVOArchiveEstimatedSpaceRequirement` не враховує вже наявні retained
  generations (cleanup виконується ПІСЛЯ створення нової generation, тобто
  пікове використання диска — це стара+нова generation одночасно) і тимчасовий
  `.work`-файл під час створення архіву — оцінка не доведена peak-safe.
  **Операційний вплив:** сервери, де фіксований поріг проходив саме завдяки
  цій relaxation (приклад із production: ~19.4 GB вільно проти порогу 20 GB,
  розрахункова потреба ~0.2 GB), після оновлення до 5.2.3 почнуть блокуватись
  на цьому кроці. Перед оновленням перевірте `Maintenance.Limits.MinimumFreeSpaceGB`
  для таких серверів — або підвищіть реальне вільне місце, або свідомо
  знизьте поріг конфігураційно.
- **`ExcludedDrives` більше не приховує operational-небезпеку required
  volume.** До 5.2.3 диск у `Maintenance.Limits.ExcludedDrives` повністю
  виключався з перевірки. Тепер виключення придушує лише health-only
  попередження; якщо той самий диск реально потрібен поточній операції
  (write-required destination чи ROOT_LIMS) і місця недостатньо — блокування
  залишається (`Flags += ExclusionIgnoredForRequiredVolume`, `Reason` — реальна
  причина). Якщо диск додано в `ExcludedDrives` саме для обходу цього типу
  блокування — перевірте конфігурацію перед оновленням: з 5.2.3 такий обхід
  більше не спрацює для required volume.

### Відомі обмеження (зафіксовано свідомо, не приховано)
- Maintenance моделює одну write-required ціль (`ROOT_LIMS`), а не окремі
  ролі для кожної операції (`RestoreTarget`/`TemporaryProcessingVolume`
  тощо) — жодна поточна Maintenance-операція не постачає exact-оцінку
  вимоги, тому детальніша модель не дала б практичної переваги в цьому
  релізі.
- `RuntimeWriteUnavailable` (проба реальної write-спроможності) не додано —
  відкладено до наступного циклу.
- Archive: `-SyncBAZA`-потік (`Invoke-ManualBAZASFTPSynchronization`) і
  SMB/SFTP-передача архівів не проходять через новий класифікатор у цьому
  релізі (не торкались ними) — поведінка незмінна відносно 5.2.2.

### Тести
Новий: `selftest/BRAVO_SELF_TEST.DiskSpace.ps1` (S1-S20, класифікатор
ізольовано), `selftest/BRAVO_SELF_TEST.ArchiveDiskSpace.ps1` (A1,A2,A4-A11,
A14-A17,A19,A20,A24,A25 — реальний виклик-сайт Archive),
`selftest/BRAVO_SELF_TEST.MaintenanceDiskSpace.ps1` (M1,M2,M3,M4,M5,M7,M8,
M10,M11 — реальний виклик-сайт Maintenance). 6 застарілих тестів
`Merge-BRAVOArchiveSpaceCheckResults` замінені (не мовчки видалені) —
диспозиція задокументована в `BRAVO_SELF_TEST.ps1` біля місця видалення.
Повний `BRAVO_SELF_TEST.ps1`: 1532 PASS / 0 FAIL.

## 5.2.2 — 2026-08-31

Stable promotion від прийнятого `5.2.2-rc.2` (нижче) — real-server acceptance
на SRV_WORK (тому самому сервері, де раніше падав ACL-баг): `BRAVO_SETUP.ps1`
[1/5] Захист runtime ACL — OK; idempotent повторний `BRAVO_TASKS_INSTALL.ps1`;
перший повний `BRAVO_ARCHIV.ps1` (MODEL/BLOG/BRAVOEXCH, VSS, SHA512, SFTP) —
COMPLETE generation; `BRAVO_HEALTH.ps1` після нього — 0 errors. Release-
metadata-only зміни відносно прийнятого rc.2: `VERSION.json` (packageVersion
`5.2.2-rc.2` → `5.2.2`, releaseChannel `prerelease` → `stable`),
README.md/BRAVO_SETUP.md заголовки, цей розділ CHANGELOG, RUNTIME_MANIFEST.json
регенеровано. Жодних функціональних runtime-змін відносно прийнятого rc.2.

## 5.2.2-rc.2 — 2026-08-30

Hotfix-кандидат: rc.1 + вузький ACL-фікс, знайдений і підтверджений на
реальному сервері SRV_WORK (не через self-test, через фактичний запуск
`BRAVO_SETUP` на встановленій копії).

- **FIX (scheduler, runtime ACL):** `BRAVO_TASKS_INSTALL.ps1` падав двома
  різними .NET-винятками при захисті runtime ACL — "This access control
  list is not in canonical form" і "Some or all identity references could
  not be translated" (orphaned SID). Причина: `Set-BRAVOProtectedRuntimeAcl`
  читав існуючий ACL через `Get-Acl` і намагався прибрати з нього старі
  правила замість повної заміни. Тепер ACL будується з чистого
  `New-Object DirectorySecurity/FileSecurity` — той самий кінцевий
  результат (Administrators/SYSTEM FullControl, Users ReadAndExecute), без
  залежності від стану попереднього ACL. Регресійний self-test:
  `Scheduler/ProtectedRuntimeAclDoesNotMutateExistingDacl`.
- **FIX (self-test, супутня знахідка):** `Scheduler/RecoveryEnabledMissingRootsFailsValidation`
  хибно падав через жорсткий CRLF-перенос ПОСЕРЕД слова у форматованому
  виводі дочірнього non-interactive `powershell.exe` (ширина консолі) —
  нормалізовано в `Invoke-BRAVOSelfTestTaskInstallValidateOnly`. Не
  впливає на production-поведінку `BRAVO_TASKS_INSTALL.ps1`.

Локальні гейти: повний `BRAVO_SELF_TEST.ps1` (1477 PASS / 0 FAIL).
Real-server acceptance для rc.2 — окремий крок, ще не проводився.

## 5.2.2-rc.1 — 2026-08-29 (superseded by rc.2)

Release-metadata-only promotion of `5.2.2-dev.1` (нижче) до Release
Candidate: `packageVersion`/`releaseChannel` bump per `RELEASE_POLICY.md`
розділ 8, без функціональних runtime-змін відносно implementation-коміту
`a5eec35` (`feat(storage): add global SFTP and SMB controls for 5.2.2`).
Локальні гейти: повний `BRAVO_SELF_TEST.ps1` (1476 PASS / 0 FAIL), Parser,
PSScriptAnalyzer, ForbiddenPattern, Runtime Manifest, Tools Manifest,
ReleasePolicy — усі PASS. Real-server acceptance ще не проводився —
обов'язковий перед промоцією в stable (SFTP ON/OFF × SMB ON/OFF та
exchangAPI legacy-міграція на ізольованій fixture).

## 5.2.2-dev.1 (hotfix/5.2.2, у розробці)

### Додано
- Глобальні master-switches зовнішніх сховищ: `componentSettings.SFTP.Enabled`
  та `componentSettings.SMB.Enabled` (відсутній ключ у legacy-конфігах = `$true`).
  `Enabled = $false` вимикає всі автоматичні мережеві операції відповідного
  destination (архіви, BAZA, Health, Maintenance, Dry Run проби) без зміни
  дочірніх налаштувань; повторне ввімкнення відновлює попередню effective-поведінку.
  Local-only режим (обидва `$false`) — підтримувана production-конфігурація.

### Виправлено
- `BRAVO_CREDENTIALS_SETUP.ps1`: формула обов'язковості SFTP-креденшелів не
  враховувала `componentSettings.Synchronization.BAZA_WWW_SFTP` — сервер лише з
  WWW-синхронізацією не вважав SFTP-креденшели обов'язковими.
- `BRAVO_ARCHIV.ps1 -SyncBAZA` при глобально вимкненому SFTP завершується
  чистим SKIPPED з кодом 0 (раніше конфігурація без жодної SFTP-цілі давала
  помилковий exit 50).
- `modules/BRAVO.Maintenance/BRAVO.Maintenance.Runtime.ps1`:
  `Invoke-BRAVOLegacyLogMigration` більше не знищує timestamp у вже
  унікальному джерельному імені exchangAPI-журналу
  (`exchangAPI_yyyy-MM-dd_HHmmss.log`) під час одноразової legacy-міграції —
  раніше такий файл перейменовувався в `exchangAPI_N.log` через sequence-
  гілку, призначену лише для старих sequence-стильних legacy-імен
  (`exchangAPI.log`/`exchangAPI_1.log`). Виявлено на продакшені. Новий
  `Test-BRAVOIsTimestampedExchangeApiLogName` розпізнає timestamped-формат і
  скеровує такі файли через `NamingPolicy='Original'` (той самий контракт,
  що вже застосовує поточна не-legacy ротація exchangAPI): ім'я зберігається
  точно, колізія імені в призначенні — fail-closed (без перезапису, без
  перейменування джерела). Старі sequence-стильні legacy-імена й далі
  проходять через незмінену послідовну нумерацію.

---

## 5.3.0-dev.2 — 2026-09-02

Повернення `developer` у development-канал поверх тегованого
`5.3.0-rc.1` (тег `v5.3.0-rc.1` лишається незмінним, pending
acceptance — не rejected, не promoted). Причина: власник доручив
почати P0 Configuration Foundation (нове canonical джерело built-in
raw defaults, `BRAVO.config` як optional override, precedence
`DEFAULT < BRAVO.config < BRAVO.local.config`, discovery/derivation
після merge) — це feature/architecture-робота, яку `RELEASE_POLICY.md`
§3.2 прямо забороняє вносити в заморожений RC («не повинен отримувати
нові функції»). Замість маскування feature під fix відкрито новий
prerelease-цикл. Лише метадані версії в цьому коміті: VERSION.json
5.3.0-dev.2/development, заголовки README/BRAVO_SETUP, RELEASE_POLICY
§20 (ModuleVersion `*.psd1` не змінюється — базова частина версії
лишається `5.3.0`). Наступний кандидат цього циклу (rc.2) успадкує
весь зафіксований scope dev.1 (P1.1 `BRAVO_RESTORE_VERIFY`, P2.1
status contract, FIX-пакет deferred-боргів 5.2.0) плюс P0
Configuration Foundation.

---

## 5.3.0-rc.1 — 2026-08-26 (candidate, pending acceptance)

Перший кандидат циклу 5.3.0. Кандидат = `5.3.0-dev.1` (розділ нижче:
P1.1 `BRAVO_RESTORE_VERIFY`, P2.1 machine-readable status contract,
FIX-пакет deferred-боргів 5.2.0). Runtime-зміни в цьому bump відсутні —
лише версійні метадані.

Scope real-server acceptance rc.1 (уся нова поверхня циклу):

- повторний запуск `BRAVO_TASKS_INSTALL.ps1` → задача
  `BRAVO_RESTORE_VERIFY` (weekly, Сб 04:00) зареєстрована;
  `BRAVO_TASKS_DIAGNOSE.ps1` зелений (включно з weekly-тригером);
- прогін drill (ручний `schtasks /Run \BRAVO\BRAVO_RESTORE_VERIFY` або
  суботній слот): консоль SCHEDULED-режиму, стан
  `BRAVO_RESTORE_VERIFY_STATE.json`, SUCCESS-повідомлення в GENERAL;
- Health: крок «Відновлюваність (restore drill)» (до першого прогону —
  нагадування, після — вік верифікації);
- файли `%ProgramData%\BRAVO\State\STATUS\BRAVO_STATUS_<Operation>.json`
  від SYSTEM-задач (Archive/Health/Maintenance/RestoreVerify) після
  нічного циклу;
- lock-wait: за конкуренції Archive/Maintenance у лозі видно, хто
  тримає lock;
- Compare-FileSizes: недільна реставрація без false-positive (нова
  enumeration + settle-retry), tripwire мовчить;
- dry-run `-SendTestNotification`: тестове повідомлення в GENERAL;
- `BRAVO_TASKS_UNINSTALL.ps1` (на тестовому сервері): видаляє й
  BAZASync-задачу.

Зміст кандидата (накопичено в developer після dev.1):

- **FIX-пакет (deferred debts циклу 5.2.0):** п'ять відкладених
  runtime/операційних боргів одним PR (окремі коміти):
  1. *Lock-wait діагностика* (порт `127e7e4` з
     `backup/local-developer-rc2-line`): обидва власники спільного
     `BRAVO_OPERATION.lock` (Archive/Maintenance) кожні 30 с очікування
     логують, ХТО тримає lock (operation/pid/hostname/startedAt/
     generationId) і залишок часу; handle власника з `FileShare.Read`
     (peek можливий, ексклюзивність не слабшає).
  2. *Compare-FileSizes* (порт `67f3ad3`+`e2c61e1`+`f7f6628` у
     переписане в 5.2.0 тіло): пряма
     `[IO.DirectoryInfo]::EnumerateFiles`-enumeration з Hidden/System-
     фільтром замість ненадійного `Get-ChildItem -Recurse`
     (детермінований інцидент ЛАБОРАТОРІЯ-6 ~364 «зниклих» файлів) +
     settle-retry 12×15с ЛИШЕ при знайдених критичних розбіжностях
     (AV-race видимості; канонічний фікс — AV-виняток, runbook у
     OPERATIONS.md код 43); tripwire розсинхрону шляхів виконується
     один раз після retry-циклу; fail-closed не послаблено (регресії
     SettleRetry* — реальний файл через Start-Job).
  3. *BOM-міграція `Get-BRAVOSevenZipArchiveInventory`* (DataRestore):
     тонкий адаптер над канонічною `Get-BRAVOSevenZipArchiveEntries` —
     остання точка legacy `StandardInput.WriteLine(пароль)` прибрана;
     контракт повернення незмінний; гейт
     `Secrets/SevenZipPasswordUsesStdin` розширено на DataRestore.
  4. *Dry-run тестове повідомлення* — у GENERAL (SUCCESS-семантика)
     замість ALERTS; SETUP/TASKS_DIAGNOSE успадковують.
  5. *TASKS_UNINSTALL* — видаляє й задачу BAZASync (історичний пропуск
     переліку деінсталяції).

- **FEATURE (P2.1, status contract): machine-readable статус останніх
  прогонів.** Новий тонкий модуль `BRAVO.Status` (schemaVersion 1) —
  канонічний власник контракту: Archive, Health, Maintenance і
  RestoreVerify після обчислення exit code атомарно пишуть
  `%ProgramData%\BRAVO\State\STATUS\BRAVO_STATUS_<Operation>.json`
  (спільне ядро: host/packageVersion/operation/status/exitCode/
  exitCodeName/startedAt/finishedAt/durationSeconds + операційні
  `details`; Health додатково несе lastCompleteGeneration/
  lastRestoreVerifiedAt/localVerified/sftpVerified/smbVerified/
  runtimeIntegrity/toolIntegrity — ескіз ROADMAP P2.1). Інваріанти:
  fail-soft (помилка запису лише WARNING-лог, ніколи не змінює exit
  code/результат операції — покрито самотестами CallSiteIsFailSoft для
  всіх 4 call-site'ів), status = проєкція exitCode (0=OK, 10=WARNINGS,
  інше=ERROR; деривація в одному місці), жодних secret-bearing значень
  (самотест), fail-closed читання невідомої schemaVersion. Archive
  пише статус і при фатальному краху (ERROR/90 best-effort); Maintenance
  — і на ранньому виході disk-preflight; вбудований у Archive
  Health-виклик статус НЕ пише (не перезаписує самостійний прогін).
  Транспорт/моніторинг (Zabbix/outbox, P2.2) свідомо не входить —
  контракт локальний. Регресії: `selftest\BRAVO_SELF_TEST.Status.ps1`.

- **FEATURE (P1.1, restore verification): планова перевірка
  відновлюваності `BRAVO_RESTORE_VERIFY`.** Новий тип задачі Планувальника
  `RestoreVerify` (weekly-тригер, типово Сб 04:00;
  `schedulerSettings.RestoreVerify` з loader-дефолтами для legacy-конфігів)
  запускає наявний `BRAVO_RESTORE_TEST.ps1 -NoPause -NotifyOnSuccess` —
  без другої копії drill-логіки. Новий тонкий модуль `BRAVO.RestoreVerify`
  володіє станом `%ProgramData%\BRAVO\State\BRAVO_RESTORE_VERIFY_STATE.json`
  (атомарний запис; `LastVerifiedAt` оновлюється лише повністю чистим
  прогоном — 0 FAIL і 0 WARN) і health-оцінкою віку. Новий Health-крок
  «Відновлюваність (restore drill)»: ERROR при FAIL останнього drill,
  пошкодженому стані або віці понад
  `restoreVerifySettings.MaxVerificationAgeHours` (типово 216 год);
  відсутній стан після оновлення — лише нагадування. `BRAVO_RESTORE_TEST`
  додатково отримав runtime guard (33/34/35, паритет з рештою
  entrypoint-ів — стосується й ручних запусків), bounded cleanup
  покинутих drill-каталогів (>7 діб, ≤10 за прогін), канонічний
  notification-маршрут (FAIL→CRITICAL/WARN→WARNING в ALERTS,
  SUCCESS→GENERAL за `-NotifyOnSuccess`) і `MinimumFileCount` з
  конфігурації. Канонічний `ConvertTo-BRAVODaysOfWeekMask` (BRAVO.System)
  спільний для Installer/Diagnose; `BRAVO_TASKS_DIAGNOSE` перевіряє
  weekly-тригер і аргументи, `BRAVO_TASKS_UNINSTALL` видаляє задачу.
  Регресії: `selftest\BRAVO_SELF_TEST.RestoreVerify.ps1` (state roundtrip,
  політика LastVerifiedAt, health-таблиця, mask, контракти, legacy-loader
  probe). Real-server acceptance розкладу — окремим прогоном. Exit-контракт
  drill незмінний (0/10/41/90).

---

## 5.3.0-dev.1 — 2026-08-26

Відкриття наступного циклу розробки після stable-релізу 5.2.0
(RELEASE_POLICY §11: негайний prerelease-bump, щоб `developer` і
`master` не несли однакову версію). Лише метадані версії: VERSION.json
5.3.0-dev.1/development, ModuleVersion усіх 17 `modules\*\*.psd1` →
5.3.0, заголовки README/BRAVO_SETUP, RELEASE_POLICY §20.

Записаний борг/план циклу 5.3.0 (пріоритети власника: P1 → P2 → далі):

- **P1 — Scheduled Restore Verification** *(виконано в dev.1,
  `BRAVO_RESTORE_VERIFY`)*.
- **P2 — Machine-readable Status Contract v1** *(виконано в dev.1,
  `BRAVO.Status`)*.
- Відкладені runtime-фікси: settle/AV/enumeration Compare-FileSizes
  (збережені в `backup/local-developer-rc2-line`), `127e7e4`
  lock-wait diagnostics. *(Виконано в dev.1 — пакет deferred-фіксів
  нижче.)*
- P2-знахідка acceptance: dry-run тест-повідомлення завжди в ALERTS.
  *(Виконано в dev.1 — тест іде в GENERAL.)*
- P3.2a (`BRAVO_UPDATE.ps1`), M1 (`WinSCP.uk` у TOOLS_MANIFEST після
  підтвердження походження), M3 — відкриті. BOM known-issue
  `Get-BRAVOSevenZipArchiveInventory` *(виконано в dev.1 — міграція на
  канонічну `Get-BRAVOSevenZipArchiveEntries`)*.
- Гігієна: видалення ~15+ злитих remote-гілок циклу 5.2.0 — відкрито.

---

## 5.2.1 — 2026-08-29

Стабільний реліз hotfix-лінії 5.2.1, промотований з прийнятого
`5.2.1-rc.9` (тег `v5.2.1-rc.9`, stamp `f99134d`) плюс додаткові
фікси/фічі нижче, наскрізно валідований через production acceptance
на preview-збірці `BRAVO-Toolkit-5.2.1-rc.10-preview-6737485.zip`
(знімок `6737485`, sha256
`8c70324596fa55a805877e767529d77d9ff4db9472f2626ae2e749bc27692155`):
Runtime Guard 82/82, SELF-TEST 1447/0, реальний Archive (MODEL/BLOG/
BRAVOEXCH + SFTP), синхронізація BAZA_APP/BAZA_WWW, доставка
CurrentUser/SYSTEM-сповіщень, retry-safe Recovery, BusyWait з 60-хв
перекриттям, CurrentUser/SYSTEM запис стану.

- **ФІКС P0 (self-test/health, ізоляція процесу): осиротіла службова
  функція-хелпер SELF-TEST могла затінювати production `Get-Service`/
  `Start-Service`/`Stop-Service`/`Get-CimInstance`/`Get-WmiObject` до
  кінця життя процесу.** `BRAVO_SELF_TEST.ps1` будує одноразові
  динамічні модулі/функції, щоб симулювати стани сервісів для своїх
  fixtures; прогалина в очищенні могла залишити одну з них затінювати
  реальний cmdlet у скоупі викликача після завершення SELF-TEST. У
  довгоживучому процесі (наприклад, хості запланованого завдання, що
  запускає SELF-TEST, а потім Health в одній сесії) це мовчки
  перетворювало реальні перевірки сервісів Health на замоковані
  результати. Новий реєстр володіння
  (`$script:BRAVOSelfTestOwnedRuntimeModules`) відстежує кожен
  динамічний модуль/функцію, що створює SELF-TEST;
  `Clear-BRAVOSelfTestOwnedRuntimeModules` видаляє їх усі перед
  поверненням SELF-TEST, виконується безумовно після
  верхньорівневого try/catch, перед обчисленням exit-коду. Пʼять
  нових fail-loud регресійних тестів підтверджують, що
  `Get-Service`/`Start-Service`/`Stop-Service` знову резолвляться в
  `Microsoft.PowerShell.Management`, і що жоден модуль/функція,
  володіні SELF-TEST, не лишаються експортованими після повного
  прогону. Повторно валідовано в тому ж процесі проти зібраного
  ZIP-артефакту (PID незмінний до/після SELF-TEST).
- **ФІЧА (health, сповіщення): семантична дедуплікація SUCCESS-звітів
  з retry-safe життєвим циклом Recovery.** Здоровий прогін Health
  тепер надсилає щонайбільше одне SUCCESS-сповіщення з дубльованим
  вмістом за вікно `backupMonitoring.SuccessDedupMinutes` (kit
  default `1380` = 23 год, один зелений звіт на день; вбудовані
  post-backup звіти та `-ForceNotification` завжди обходять
  дедуплікацію; `0` вимикає її). Recovery з нездорового стану ніколи
  не дедуплікується: новий прапорець операційного стану
  `RecoveryPending` виставляється в момент, коли Health стає
  нездоровим, і скидається лише після того, як SUCCESS-сповіщення
  Recovery дійсно доставлене — невдала доставка зберігає
  `RecoveryPending`, тож наступний здоровий прогін повторює спробу
  звіту про відновлення замість мовчазної дедуплікації.
- **ФІКС (health/scheduler): kit default
  `schedulerSettings.Health.BusyWaitMinutes` `20` -> `60`.** Production
  acceptance показав, що вікно блокування запланованого BAZASync може
  перевищувати 20 хвилин; Health тепер чекає до 60 хвилин, поки
  звільниться блокування archive, перш ніж відкласти прогін (діапазон
  завантажувача незмінний `0..90`, явний `0` усе ще вимикає
  очікування).
- **ФІЧА (discovery): виявлення BAZA_WWW на основі Apache з явним
  контрактом присутності Present/Absent/Ambiguous/Error.**
  `Test-BRAVOBazaWwwInstallation` валідує резолвнутого кандидата
  `<DocumentRoot>\BAZA` (реальна директорія, не reparse
  point/symlink, непорожня) перед тим, як прийняти його; явний
  override `discoverySettings.Sources.BAZA_WWW` усе ще має пріоритет
  і fail closed (видимий `Error`, без мовчазного fallback) при
  невалідному override, узгоджено з чинною політикою виявлення
  `BravoRoot`.
- **ЛАМКА МІГРАЦІЯ СПОВІЩЕНЬ: legacy provider-wide webhook-и
  `BRAVO_DISCORD_URL` та `BRAVO_SLACK_URL` більше не підтримуються.**
  Кожен канал резолвиться виключно через route-специфічні credentials
  (`BRAVO_DISCORD_GENERAL_URL`/`BRAVO_DISCORD_ALERTS_URL`,
  `BRAVO_SLACK_GENERAL_URL`/`BRAVO_SLACK_ALERTS_URL`) без provider-wide
  fallback і без fallback між каналами. Обов'язкова topology:
  `errors_only` -> ALERTS; `all` -> GENERAL + ALERTS; `none` -> нічого.
  Перед оновленням (або після міграційної помилки Dry Run/Setup)
  налаштуйте канальні записи для CurrentUser і SYSTEM:
  `.\BRAVO_CREDENTIALS_SETUP.ps1 -Action Ensure -Component Discord -StoreFor Both`
  (аналогічно `-Component Slack`). Старі записи ігноруються і не
  видаляються автоматично. Також: `BRAVO_RESTORE_TEST` переведено на
  канонічний notification-конвеєр; новий opt-in інтеграційний тест
  реальної доставки `BRAVO_NOTIFICATION_TEST.ps1`; у Maintenance
  видалено мертвий `SlackMessageBuffer` (6 error-повідомлень, що мовчки
  губились, тепер доставляються через ALERTS).

Докази real-server production acceptance: local Git/provenance PASS,
production regression sweep PASS (повний перелік гейтів — в
acceptance handoff). Незакритих блокуючих знахідок немає.

---

## 5.2.1-rc.9 — 2026-08-27 (hotfix candidate, pending acceptance)

Кандидат = rc.8 + фікс систематичного пропуску денних health-прогонів
(доведено логами ЛАБОРАТОРІЯ-6 25-27.08.2026) + повний каталог
`BRAVO.local.config.example`:

- **FIX (health/scheduler): денний слот health-прогону систематично
  з'їдався BAZASync.** Синхронізація (`BRAVO_ARCHIV -SyncBAZA`, кожні
  4 год о `:00`) тримає lock архівації ~16-17 хв і накривала слот
  Health `00:15`: кожен денний прогін відкладався без повтору, зелені
  звіти йшли лише з нічного post-backup Health. Двошарово:
  (1) kit-дефолт `schedulerSettings.Health.StartAt` `00:15` -> `00:30`
  (набуває чинності після повторного `BRAVO_TASKS_INSTALL.ps1`);
  (2) новий ключ `schedulerSettings.Health.BusyWaitMinutes` (kit 20;
  loader-нормалізація: legacy без ключа -> 20, некоректне значення ->
  Warning + 20, явний `0` = стара поведінка) — при зайнятій архівації
  Health обмежено чекає звільнення (повторна перевірка сигналів кожні
  30 с) і відкладається лише після вичерпання ліміту. Регресії:
  `Health/BusyBackupBoundedWaitBeforeDeferral`,
  `ConfigLoader/HealthBusyWait*` (3 сценарії).
- **Повний каталог `BRAVO.local.config.example`**: 132 підтримувані
  override-ключі по блоках/фазах, перевірені loader-ом; свідомо без
  `discoverySettings` і `sftpDirectories.BAZA/BAZAWWW` (споживаються до
  фази 2).

Acceptance rc.9 додатково включає: re-run `BRAVO_TASKS_INSTALL`
(тригер Health 00:30), зелений звіт із денного слота, сценарій
очікування (ручний Health під час активної синхронізації -> INFO
«зачекає» -> звіт після звільнення lock).

---

## 5.2.1-rc.8 — 2026-08-27 (hotfix candidate, pending acceptance)

Кандидат = rc.7 + фікс хибного ERROR у сповіщенні про несумісні імена
(знайдено аналізом acceptance-логів ЛАБОРАТОРІЯ-7 27.08: rc.5/rc.6 -SyncBAZA):

- **FIX (notifications): одно-chunk результат
  `ConvertTo-BRAVONotificationPayloadText` втрачав масивність.**
  `return @(...)` PowerShell 5.1 розгортає в скаляр-[string] на виході
  з функції; наступний `.Count` в Archive Runtime під
  `Set-StrictMode 2.0` кидав `PropertyNotFoundException` — у лог падав
  ERROR «Не вдалося відправити сповіщення про несумісні імена
  BAZA_APP», хоча webhook на той момент уже був доставлений
  (`Send-BRAVONotificationChunks` виконується до `.Count`). Канонічний
  фікс у конверторі (unary comma: `return ,@(...)`) — масив
  гарантовано для будь-якої кількості chunk-ів, усі викликачі
  (Archive/Health/Maintenance/DataRestore/`Send-BRAVONotification`
  `ChunkCount`) отримують коректний `.Count`. Дефект існував з 5.2.0
  (не регресія hotfix-лінії). Регресія
  `Notifications/PayloadTextSingleChunkKeepsArrayness`: пре-фікс
  репродукція на rc.7 відтворила точний серверний виняток; після
  фіксу — масив із Count=1.

- **FIX (self-test, CI): local-config сценарій `FileAbsentIsNoop`
  залежав від середовища прогону.** CI «Release artifact» на тегу
  v5.2.1-rc.7 упав: без `BRAVO.local.config` копія комплектного
  `BRAVO.config` виконувалась із дефолтом `BackupRoot=""` (AUTO →
  `<EffectiveLIMSRoot>\ARCHIV`), а на GitHub runner немає інсталяції
  LIMS → «Не вдалося визначити BackupRoot»; stderr дочірнього процесу
  під `$ErrorActionPreference='Stop'` валив увесь self-test як
  `[FAIL] Fatal` (на dev/серверах LIMS є, тому локально зелено).
  Сценарії тепер герметичні: у копію конфігурації запікається явний
  `BackupRoot` (окремий від override-каталогу — фаза-1 сценарій
  відтепер доводить пріоритет override над явним значенням), а
  дочірні probe-процеси загорнуто в try/catch (майбутній збій — чистий
  FAIL сценарію з причиною, не Fatal-крах прогону). Дефект лише у
  валідаційному інструментарії; runtime-поведінка rc.7 коректна.

Acceptance rc.8 (додатково до rc.7): на інсталяції з несумісними
іменами BAZA (напр., ЛАБОРАТОРІЯ-7) прогнати `-SyncBAZA` → у лозі SUCCESS
«Сповіщення про N несумісних імен … відправлено», без ERROR
«Не вдалося відправити…: Не удается найти свойство "Count"».

---

## 5.2.1-rc.7 — 2026-08-27 (hotfix candidate, NOT accepted — superseded by rc.8)

Кандидат = rc.6 + локальні site-overrides конфігурації (запит власника:
«втомився кожного разу виправляти конфіг на нетипових інсталяціях»):

- **FEATURE (config): `BRAVO.local.config` — site-відмінності, що
  переживають оновлення комплекту.** Опційний data-only файл поряд з
  effective `BRAVO.config` (шаблон `BRAVO.local.config.example` у
  комплекті): hashtable «dot-шлях → значення». Loader читає його до
  виконання конфігурації; `BRAVO.config` застосовує overrides у двох
  канонічних фазах — після первинних блоків (перевизначений
  `pathSettings.BackupRoot` коректно протягується в archiveDirs/
  discovery/scheduler; `Restore.BootRestoreMode` → `Recovery.Enabled`)
  і наприкінці (пізні leaf-блоки: `backupMonitoring`, `sftpDirectories`,
  `schedulerSettings`). Безпека/надійність: виконуваний код у файлі
  відхиляється (`CheckRestrictedLanguage`, лише літеральні дані);
  невідомий dot-шлях = помилка конфігурації (опечатки не мовчать);
  застосовані ключі — у `BravoConfigurationMetadata.LocalConfigOverrides`.
  4 регресії в ConfigLoader-фрагменті (обидві фази з деривацією,
  typo fail-closed, code-rejection, no-op без файла). Документація:
  BRAVO_SETUP.md.

Acceptance rc.7 (додатково до rc.6): на нетиповій інсталяції створити
`BRAVO.local.config` (напр., `pathSettings.BackupRoot`), оновити
комплект → налаштування діють без редагування `BRAVO.config`; ключ з
опечаткою → зрозуміла помилка конфігурації.

---

## 5.2.1-rc.6 — 2026-08-27 (hotfix candidate, NOT accepted — superseded by rc.7)

Кандидат = rc.5 + свідома зміна дефолту порогу авто-архівування BAZA
(реальний алерт ЛАБОРАТОРІЯ-6 23:00: 18 легітимних мутацій PDF-звітів →
CRITICAL «ПОТРІБНА ДІЯ», хоча механізм auto-archive існує з 5.2.0, але
був вимкнений дефолтом 0):

- **CONFIG (BAZA, рішення власника 2026-08-27):**
  `backupMonitoring.SFTP.BAZA.AutoArchiveMutationThreshold` у комплекті
  тепер `25` (було `0` = вимкнено). Мутації ≤ 25 за цикл на компонент
  авто-архівуються rename-preserve (`*.replaced_*`, нічого не
  втрачається) з інформаційним Health-повідомленням; > 25 — незмінний
  жорсткий блок/CRITICAL. Runtime-код не змінювався (механізм наявний з
  5.2.0). Site-config'и БЕЗ ключа і далі отримують fail-closed `0`
  (fallback loader-а незмінний) — нове значення діє лише там, де
  розгорнуто конфіг комплекту або ключ задано явно. Документацію
  (OPERATIONS/THREAT_MODEL/README/конфіг-коментар) синхронізовано;
  залишковий ризик per-cycle порогу зафіксовано там само.

Acceptance rc.6 (додатково до rc.5): на ЛАБОРАТОРІЯ-6 після оновлення
конфіга — наступний цикл авто-архівує ≤25 мутацій (INFO, без
«ПОТРІБНА ДІЯ»), старі remote-версії з суфіксом `.replaced_*`.

---

## 5.2.1-rc.5 — 2026-08-26 (hotfix candidate, NOT accepted — superseded by rc.6)

Кандидат = rc.4 + фікс хибного CRITICAL при зайнятому WinSCP (реальний
алерт SRV-LAB7/ЛАБОРАТОРІЯ-7 23:03: «Запуск WinSCP для SFTP
health-check заблоковано: виявлено активний WinSCP.com»):

- **FIX (health, операторський UX): зайнятий WinSCP = відкладення, а не
  CRITICAL.** `Get-SFTPHealthIssues` тепер pre-check-ом перевіряє
  доступність WinSCP до мережевих кроків: якщо інша BRAVO-передача ще
  тримає WinSCP.com — SFTP-перевірка відкладається (WARNING у лозі з
  PID і підказкою, кроки SFTP — SKIPPED, `SftpVerified` не
  підтверджується), наступний health-прогін перевірить знову. Гонковий
  випадок після pre-check лишається ERROR (друга лінія захисту).

Acceptance rc.5 (додатково до rc.4): health-прогін під час активної
передачі → ЧАСТКОВО/exit 10, жовте сповіщення «відкладено», кроки SFTP
SKIPPED; без конкуренції — звичайна повна перевірка.

---

## 5.2.1-rc.4 — 2026-08-26 (hotfix candidate, NOT accepted — superseded by rc.5)

Кандидат = rc.3 + фікс накопичення diskshadow metadata-.cab (реальний
звіт SERVER-01/Лабораторія-12: файли `NN-DD.MM.YYYY-HH_--_SERVER-01.cab` у
`C:\Program Files\BRAVO-Toolkit` після кожної багатотомної архівації):

- **FIX (archive/VSS): metadata-.cab diskshadow — у TEMP і прибирається.**
  Сценарій diskshadow.exe не задавав `SET METADATA`, тому VSS writer
  metadata `.cab` з автоіменем писався в робочий каталог планової
  задачі (= каталог комплекту) і ніколи не прибирався. BRAVO ці
  метадані не використовує (контекст `NOWRITERS`): тепер `SET METADATA`
  вказує в TEMP, файл видаляється у finally разом зі сценарієм, а
  наявні legacy-.cab цього хоста в каталозі комплекту best-effort
  зачищаються перед створенням набору. Контракт
  `BackupConsistency/VSSDiskshadowMetadataGoesToTempAndIsCleaned`.

Acceptance rc.4 (додатково до rc.3): після багатотомної архівації в
каталозі комплекту немає нових `*_--_*.cab`, старі зникли.

---

## 5.2.1-rc.3 — 2026-08-26 (hotfix candidate, NOT accepted — superseded by rc.4)

Кандидат = rc.2 + одноразова міграція legacy-розкладки архівів MODEL
(запит власника: старі сервери ARCHIV_LIMS-ери тримають архіви у
`<BackupRoot>\ARCHIV\LIMS` локально і в `archiv` на SFTP):

- **FEATURE (maintenance): міграція legacy-архівів MODEL.** Щонічний
  Maintenance best-effort переносить вміст `<BackupRoot>\ARCHIV\LIMS` →
  `<BackupRoot>\MODEL` (пофайлово, без перезаписів/видалень; колізія
  імені — WARNING, старий файл лишається; спорожнілі `LIMS` і батько
  `ARCHIV` прибираються) і `archiv` → `model` на SFTP (канонічний
  механізм trace-міграції, `.mdz`/`.sha512`; колізія — WARNING без
  критичного статусу). Idempotent: після повного переносу — no-op.

Acceptance rc.3 (додатково до сценаріїв rc.2): на legacy-сервері після
нічного Maintenance — архіви з `ARCHIV\LIMS` у `MODEL`, з `archiv` у
`model`; порожні legacy-каталоги зникли; retention/Health бачать повну
історію.

---

## 5.2.1-rc.2 — 2026-08-26 (hotfix candidate, NOT accepted — superseded by rc.3)

Hotfix-кандидат лінії 5.2.x = rc.1 + другий операторський фікс,
відтворений власником на тому самому сервері (Лабораторія-12):

- **FIX (dry-run, операторський UX):** тестове повідомлення
  `-SendTestNotification` надходило в ALERTS замість GENERAL —
  порядок резолвінгу маршрутів у `Test-DryRunWebhookCredential` клав
  ALERTS-webhook у слот надсилання. Тепер `('general','alerts')`:
  SUCCESS-семантика тесту → GENERAL; fallback на legacy provider-wide
  webhook/alerts збережено; `BRAVO_SETUP` і `BRAVO_TASKS_DIAGNOSE`
  успадковують (шлють через dry-run). Той самий фікс уже в лінії 5.3.0
  (developer); сюди перенесений cherry-pick-ом.

Acceptance rc.2: обидва сценарії — (1) денний ручний прогін
`BRAVO_MAINTENANCE.ps1` поза вікном → УСПІШНО/exit 0, SUCCESS у
GENERAL, рядок пропуску `[INFO]`; (2) `BRAVO_DRY_RUN.ps1 -TestAccess
-SendTestNotification` → тестове повідомлення в GENERAL.

---

## 5.2.1-rc.1 — 2026-08-26 (hotfix candidate, NOT accepted — superseded by rc.2)

Hotfix-кандидат лінії 5.2.x (гілка `hotfix/5.2.1` від stable 5.2.0).
На перевірці rc.1 власник відтворив другу хибну маршрутизацію (dry-run
тест в ALERTS) — кандидата одразу замінено rc.2 вище. Одна вузька зміна:

- **FIX (maintenance, операторський UX):** «Реставрацію пропущено: ...
  поза дозволеним вікном» — рівень WARNING → INFO (реальний денний
  ручний прогін ЛАБОРАТОРІЯ-12 2026-08-26: хибний алерт
  «ПОТРІБНА ДІЯ» з exit 10 при повністю зеленому прогоні; рішення
  власника — це штатна поведінка, слот не втрачається: підхоплюється
  нічним Maintenance у вікні або boot-Recovery). Текст у лозі доповнено
  поясненням про автоматичне підхоплення. Розсинхрон конфігурації, за
  якого слот справді не виконався б, і далі дає окреме попередження
  (`maintenanceDailyAtInsideRestoreWindow`). Той самий клас, що вже
  виправлена в 5.2.0 гілка `-ForceRestore` поза вікном.

Acceptance: ручний денний прогін `BRAVO_MAINTENANCE.ps1` поза вікном →
консоль/алерт УСПІШНО (SUCCESS у GENERAL), exit 0, рядок про пропуск —
`[INFO]` у журналі.

Після прийняття той самий фікс синхронізується в `developer`
(лінія 5.3.0) — обов'язкова синхронізація hotfix, RELEASE_POLICY §12.2.

---

## 5.2.0 — 2026-08-26

Стабільний реліз лінії 5.2.0, промотований (лише метадані) з
прийнятого кандидата 5.2.0-rc.13: rc-мітка `0247ac3` (sourceCommit
`12e6370`), артефакт BRAVO-Toolkit-5.2.0-rc.13.zip sha256
`6eac9695ed6053e7156ff843d8b4aed8522b4627d65c95bace1bc3de5a42af22`.

Real-server acceptance rc.13: PASS 2026-08-26 (`SRV-LAB6`/ЛАБОРАТОРІЯ-6 —
повний maintenance-цикл з реставрацією, logs pipeline v2, компактні
алерти, негативний сценарій forced+normal без повторної реставрації)
плюс A2-encoding протокол (RELEASE_CHECKLIST §1.1) PASS в обох
консольних контекстах (інтерактивно CP65001, SYSTEM CP866). Зведений
evidence: `docs/BRAVO_520_RC13_ACCEPTANCE_EVIDENCE_20260826.md`
(PR #100). Ланцюг кандидатів циклу: rc.8 (ACCEPTED, restore) →
rc.9–rc.12 (замінені без окремого acceptance) → rc.13 (фінальний).

Дерево stable додатково до rc.13 містить лише non-runtime зміни:
acceptance-evidence документ (PR #100) і governance-hardening
(PR #101, нижче) — runtime functional diff проти прийнятого rc.13
порожній.

- **GOVERNANCE (release process, P0): repository identity у гейті
  промоції master + branch protection.** `ci\Test-BRAVOMasterMergePolicy.ps1`
  тепер перевіряє не лише ім'я head-гілки (`developer`/`hotfix/*`), а й
  repository identity джерела PR (екстрагована `Test-BRAVOMasterMergeSource`:
  head-репозиторій мусить збігатися з base; fork з однойменною гілкою —
  FAIL; невизначений head-репозиторій — fail-closed FAIL). Identity
  береться з `GITHUB_EVENT_PATH` (`pull_request.head.repo.full_name`) /
  `GITHUB_REPOSITORY`; нові параметри `-HeadRepository`/`-BaseRepository`
  для локального запуску. Регресії в
  `selftest\BRAVO_SELF_TEST.Governance.ps1`: 8 сценаріїв джерела
  (same/fork/feature/unknown) + 2 додаткові версійні
  (`5.2.1>5.2.0`, `5.3.0>5.2.9`). Фактичний GitHub-стан приведено до
  політики: branch protection увімкнено для `developer` (PR-only, ті
  самі required checks, що на `master`, заборона force push/видалення,
  `enforce_admins`); документацію (`RELEASE_POLICY.md` §13,
  `RELEASE_CHECKLIST.md`, `ROADMAP.md` P0.2) синхронізовано з фактичним
  станом — застарілі твердження «branch protection потребує GitHub Pro»
  прибрано (репозиторій публічний). Runtime-код не змінювався.

---

## 5.2.0-rc.13 — 2026-08-26 (candidate, ACCEPTED 2026-08-26 — released as 5.2.0)

Фінальний кандидат циклу 5.2.0 перед stable. Кандидат = `5.2.0-rc.12`
(нижче; на acceptance зафіксовано UX-зауваження до прогресу
реставрації — закрито UX-фіксом нижче, PR #98). Acceptance rc.13
покриває всю накопичену нову поверхню rc.9-rc.13.

- **UX (operator console, maintenance): підетапи у прогресі тривалих
  native-операцій + назва моделі без прив'язки до продукту.** Звіт
  оператора з acceptance rc.12: 19-хвилинний крок «Реставрація моделі»
  показував один суцільний підстатус «Виконується N сек.» без розбивки
  на фази (архівація до ~7 хв → bravocmd ~5 хв → архівація після
  ~7 хв). Polling-цикл `Invoke-CommandWithLog` тепер включає
  `-Description` операції у running-рядок: «Реставрація моделі —
  Архівація моделі перед реставрацією — Виконується 7 сек.» — це
  автоматично охоплює всі native-виклики Maintenance. Опис
  bravocmd-фази змінено з «Виконання реставрації моделі LIMS» на
  «Виконання реставрації моделі (<ім'я проєкту>)»: проєкт моделі може
  бути будь-яким (ім'я деривується з `bravo.ini MODEL=`), суфікс
  продукту прибрано. Регресія
  `RestoreSynthetic/InvokeCommandWithLogEmitsRunningDetail` оновлена
  під формат «<Опис> — Виконується …».

---

## 5.2.0-rc.12 — 2026-08-26 (candidate, pending acceptance)

Фінальний кандидат циклу 5.2.0 перед stable. Кандидат = `5.2.0-rc.11`
(нижче; на acceptance 2026-08-26 виявлено дефект подвійної реставрації
після `-ForceRestore` — виправлено FIX-ом нижче, PR #96). Acceptance
rc.12 покриває всю накопичену нову поверхню rc.9-rc.12: повний
maintenance-цикл (скан усіх `*.out`, exchangAPI-mdz, автостворення
`logs/*`, WinSCP MoveFile-міграція `trace/`), компактні алерти,
відсутність повторної реставрації після forced+normal в один вечір +
A2-encoding протокол (RELEASE_CHECKLIST §1.1).

- **FIX (maintenance, restore scheduling): подвійна реставрація після
  `-ForceRestore` в один вечір.** Реальний інцидент (2026-08-26,
  acceptance rc.11): успішна примусова реставрація, а наступний
  ЗВИЧАЙНИЙ прогін того ж вечора запустив реставрацію вдруге. Причина:
  успішний `-ForceRestore` свідомо не закриває плановий слот
  маркером/Status (це за автоматичним шляхом) і записує квоту як
  ПОКРИТИЙ НАСТУПНИЙ слот (+7 днів), а перевірка квоти порівнювала
  покритий слот із поточним СТРОГОЮ РІВНІСТЮ — «пропущений» МИНУЛИЙ
  слот (менший за покритий) лишався незадоволеним і тригерив
  missed-гілку повторної реставрації у відкритому вікні.

  Фікс: нова `Test-BRAVORestoreWeeklyQuotaConsumed` — квота спожита,
  коли поточний слот **<=** покритого (закриває і пропущений минулий,
  і сам покритий); наступний слот (+7 днів) строго більший — квота
  знімається рівно вчасно, без межової помилки арифметики
  «різниця < 7 діб». Семантика «-ForceRestore не обмежений квотою» і
  «forced не закриває плановий слот» не змінені; даних інцидент не
  зачепив (друга реставрація пройшла повний безпечний ланцюг —
  лише зайвий downtime).

  Регресія: `Maintenance/WeeklyQuotaConsumed[MissedPastSlotCovered
  (incident)/CoveredSlotItself/NextWeekSlotNotCovered/
  LegacyStateWithoutQuota]` — реальна функція через AST-екстракцію в
  наявному quota-harness.

---

## 5.2.0-rc.11 — 2026-08-26 (candidate, pending acceptance)

Фінальний кандидат циклу 5.2.0 перед stable. Кандидат = `5.2.0-rc.10`
(нижче; acceptance не проводився — одразу замінено цим кандидатом) +
компактні Maintenance-алерти з глобальним payload guard-ом (PR #94,
нижче). Acceptance rc.11 покриває всю накопичену нову поверхню
rc.9-rc.11: повний maintenance-цикл (скан усіх `*.out`, exchangAPI-mdz,
автостворення `logs/*`, WinSCP MoveFile-міграція `trace/`), компактні
алерти + A2-encoding протокол (RELEASE_CHECKLIST §1.1).

- **UX (operator notifications): компактні Maintenance-алерти + глобальний
  payload guard.** Реальний клас інциденту: сотні critical-файлів після
  перевірки реставрації давали alert на 4×N рядків (341 файл ≈ 55 тис.
  символів), який Discord дробив на серію повідомлень, а Slack (без
  chunking взагалі) міг відхилити цілком — транспорт фактично працював
  переглядачем журналу.
  - Розділені представлення у трьох Maintenance-сайтах
    (`Compare-FileSizes` critical-файли; пороги діапазонів ID; великі
    `.md`): повна діагностика (4 рядки/файл, УСІ елементи) — як і раніше
    лише у `BRAVO_MAINTENANCE_*.log`; операторський alert — загальна
    кількість + до 5 прикладів (один файл = один короткий рядок; missing
    і редукція розрізняються зі structured-полів: «файл відсутній (було
    X)» / «X → Y (-Z%)») + «…і ще N» + вказівка на журнал. Семантика
    виявлення/severity/rollback не змінена.
  - Новий канонічний `Format-BRAVONotificationListSummary`
    (`BRAVO.Notifications`): «Приклади: • … …і ще N файл(ів).»;
    константа максимуму прикладів (5) — в одному місці; «…і ще 0»
    структурно неможливе.
  - Новий `Limit-BRAVONotificationPayload` + вбудова в
    `ConvertTo-BRAVONotificationPayloadText`: транспорт-агностичний safe
    limit 1800 символів (свідомо менший за фізичні ліміти
    Discord-chunk 1900/Slack) — «одна подія → одне повідомлення» на обох
    транспортах; обрізання по межі рядка, явний suffix «⚠️ Повідомлення
    скорочено…», рядок журналу (`:memo:`/`📝`) зберігається після
    suffix; факт truncation логуються Write-Warning з
    Original/FinalLength (без секретів). Discord-split лишається
    defense-in-depth під guard-лімітом; business-logic Maintenance
    транспортних лімітів не знає.

  Регресії (pre-fix RED продемонстровано: старий alert 341 файла =
  55 308 символів): `Maintenance/CompactAlert341FilesOneNotificationFullLog`
  (рівно 1 alert <1800, «…і ще 336 файлів.», повний список у лозі),
  `CompactAlertThreeFilesShowsAllNoRemainder`,
  `CompactAlertSixFilesShowsFivePlusRemainder`,
  `CompactAlertDistinguishesMissingVsReduction`,
  `CompactAlertHandlesUnicodeAndNestedPaths` (`#\`, кирилиця, пробіли);
  `Notifications/ListSummaryCountsAndRemainder`,
  `ListSummaryHandlesUnicodeAndPaths`,
  `PayloadGuardTruncatesSlackToSingleMessage`,
  `PayloadGuardYieldsSingleDiscordChunk`,
  `PayloadGuardLeavesSmallMessagesUntouched`;
  `DiscordChunkingStillWorks` збережено як defense-in-depth-юніт.

---

## 5.2.0-rc.10 — 2026-08-25 (candidate, pending acceptance)

Фінальний кандидат циклу 5.2.0 перед stable. Кандидат = `5.2.0-rc.9`
(нижче; acceptance rc.9 не проводився — одразу замінено цим кандидатом)
+ ci-hardening промоції (PR #92) + актуалізація release-документації
(PR #91). Acceptance rc.10 покриває всю нову поверхню rc.9/rc.10:
повний maintenance-цикл (скан усіх `*.out`, exchangAPI-mdz,
автостворення `logs/*`, WinSCP MoveFile-міграція `trace/`) +
A2-encoding протокол (RELEASE_CHECKLIST §1.1).

- **CI (release governance, підготовка до 5.2.0 stable): семантичний
  гейт версії промоції + виключення artifacts\ з генератора маніфесту.**
  - `ci/Test-BRAVOMasterMergePolicy.ps1`: нова
    `Test-BRAVOStableVersionPromotion` — PR у `master` приймається лише
    зі STABLE-версією `X.Y.Z` (prerelease-суфікс = порушення) і лише
    коли вона семантично БІЛЬША за поточну master-версію
    (`[version]`-порівняння; стара перевірка «нерівність рядків»
    пропускала downgrade і prerelease — ROADMAP P0.2). Нечитабельний
    master-VERSION.json — fail-closed.
  - `ci/Update-BRAVORuntimeManifest.ps1`: каталог `artifacts\` додано у
    виключення enumeration. Збірник артефакту навмисно лишає
    `artifacts\release\staging` (повну копію комплекту для self-test), і
    `-Apply` після локальної збірки вносив у маніфест ~85 дублікатів
    staging-файлів, яких немає на сервері → RUNTIME_GUARD exit 33
    (двічі спіймано в циклі 5.2.0-rc — раніше рятувало лише ручне
    видалення staging перед перерахунком).

  Регресії: `ReleasePolicy/StableVersionPromotion[7 сценаріїв]`
  (справжня функція з ci-скрипта через AST-екстракцію: genuine increase,
  семантичне-не-лексичне 5.10>5.9, prerelease/same/downgrade/
  unparsable-master — відхилені) і
  `ReleasePolicy/RuntimeManifestGeneratorExcludesArtifacts`.

---

## 5.2.0-rc.9 — 2026-08-25 (candidate, pending acceptance)

Кандидат = прийнятий `5.2.0-rc.8` (нижче; acceptance реставрації пройдено
на сервері інциденту) + logs pipeline v2 (PR #89) + живий підстатус
консолі Maintenance (PR #88). Обидві зміни потребують real-server
acceptance: нові SFTP-каталоги `logs/*`, WinSCP MoveFile-міграція,
повний maintenance-цикл із реальними `*.out`-варіантами.

- **FEATURE (operations, logs pipeline v2): усі `*.out` за прохід,
  exchangAPI-архіви на SFTP, нова структура `logs/`.** Запит власника за
  лістингом реального сервера: у корені інсталяції накопичуються
  `!TraceSRV.out` (214MB), `traceBIS1.out`, `TraceSRV2.out` тощо, які
  модель «два налаштовані файли» ніколи не підбирала; exchangAPI-логи
  перейменовувались у `exchangAPI_N.log` і не потрапляли на SFTP.

  **Свідомі зміни поведінки (рішення власника):**
  - Ротація trace тепер захоплює **кожен `*.out` з кореня інсталяції
    bravo.exe** (нова `Get-BRAVOInstallationTraceOutSources`: Discovery
    `BRAVO_ROOT`, фолбек LIMSRoot; SRV з `bravo.ini` і явний
    `Trace.BISSourcePath` — додаткові джерела, якщо поза коренем; дедуп
    шляхів OrdinalIgnoreCase; порожній/`'off'` BISSourcePath = нічого
    додаткового). Backlog добового архіву узагальнено до довільних
    basename (`^(.+)_(\d{8})_(\d{6})\.out$`); legacy-імена як і раніше
    не чіпаються.
  - **exchangAPI: оригінальні імена без перейменувань** (нова
    `NamingPolicy 'Original'` у спільному рушії ротації; колізія імені в
    призначенні = ПОМИЛКА fail-closed, джерело лишається). Плоске
    призначення `LOGS\exchangAPI` без каталогів-дат; добовий
    `exchangAPI_YYYYMMDD.mdz` тим САМИМ движком, що Trace
    (`Invoke-BRAVOTraceArchiveMaintenance` параметризовано:
    ComponentLabel/ArchiveNamePrefix/GroupBy=ByLastWriteTime/FileFilter),
    з тим самим ланцюгом 7z t → SHA512 → SFTP → видалення джерел лише
    після повної верифікації.
  - **SFTP-структура:** нові каталоги `sftpDirectories.TraceLogs`
    (`logs/trace`) і `sftpDirectories.ExchangeApiLogs`
    (`logs/exchangapi`); compat — legacy-конфіги без ключів отримують
    дефолти в лоадері. Наявні архіви зі старого `trace/` **одноразово
    (idempotent) мігруються** remote-move'ом з верифікацією
    (`Invoke-BRAVOTraceRemoteLogMigration`): без видалень, конфлікт
    імені = ERROR без перезапису, помилки видимі й не блокують нові
    передачі.

  Регресії: `LogRotation/09c-09e` (скан кореня, фолбек/дедуп/колізія
  basename, Original-політика), оновлені `11/12/20` під новий
  exchangAPI-контракт (колізія fail-closed),
  `TraceArchive/BacklogAcceptsArbitraryRotatedBasenames`,
  `BacklogGroupsExchangeLogsByLastWriteDate`,
  `ExchangeApiDailyArchivePipelineEndToEnd` (справжній 7za + fake SFTP),
  `RemoteMigration*` (успіх/конфлікт/no-op). Повний `BRAVO_SELF_TEST.ps1`
  PASSED. Потрібен real-server acceptance (нові SFTP-каталоги, WinSCP
  MoveFile-міграція, повний maintenance-цикл).

- **UX (operator console, maintenance): живий підстатус тривалих
  native-операцій.** Звіт оператора: під час реставрації моделі
  прогрес-смуга `BRAVO_MAINTENANCE` стояла без жодного підстатусу —
  `Invoke-CommandWithLog` блокувався в суцільному `WaitForExit(timeout)`
  на весь час роботи bravocmd/7-Zip. Тепер очікування — polling кожні
  500 мс з оновленням прогресу канонічним running-рядком `BRAVO.Console`
  (`<Фаза> — Виконується N сек.`, `Format-BRAVORunningDetail` — той
  самий, що в Archive), після завершення detail скидається. Охоплює всі
  native-виклики Maintenance через `Invoke-CommandWithLog`: реставрацію
  bravocmd і 7-Zip архівації до/після. Сумарний таймаут і kill-семантика
  не змінені. Регресія:
  `RestoreSynthetic/InvokeCommandWithLogEmitsRunningDetail` (червоний до
  зміни: `ticks=0`; зелений після).

---

## 5.2.0-rc.8 — 2026-08-25 (candidate, acceptance passed)

**UPD (2026-08-25 22:03-22:24): real-server acceptance реставрації
ПРОЙДЕНО на сервері інциденту** (`SRV-LAB6`/ЛАБОРАТОРІЯ-6, `BRAVO_MAINTENANCE
-ForceRestore`): `[5/8] Реставрація моделі OK 19:22 — bravocmd exit=0 |
RemovedByRepair=0 | Critical=0 | Rollback=NONE | MainModel=OK`; фінал
УСПІШНО/exit 0, служби відновлено автоматично, Trace-pipeline (добовий
архів + SFTP) теж пройшов. Днем раніше той самий сервер на rc.7-коді
давав 364 хибні «критичні зміни» і rollback=FAILED (exit 43).

Кандидат = зміст прийнятого `v5.2.0-rc.7` (`5.2.0-rc.5` + розрахункова
перевірка вільного місця з floor-override; повний end-to-end acceptance
2026-08-25 на `SRV-LAB11`) + `fix(maintenance)` нижче (PR #86).
Перший формальний build із гілки `developer` після злиття PR #83/#84:
rc.6/rc.7 збирались з інтеграційної гілки `rc6-merge`, функціональний
runtime-diff `developer` проти `v5.2.0-rc.7` до PR #86 був порожній.
FEATURE-запис про розрахункову перевірку місця (нижче) вже пройшов
acceptance у складі rc.7; новий у цьому кандидаті — лише FIX.

- **FIX (data-integrity, restore/maintenance): хибний тотальний провал
  перевірки цілісності моделі після repair через регістр шляху MODEL.**
  Реальний інцидент (ЛАБОРАТОРІЯ-6, 2026-08-25, exit 43): `bravocmd r`
  завершується успішно, але `Compare-FileSizes` оголошував УСІ файли
  before-CSV відсутніми (364 CRITICAL + 182 RemovedByRepair) і після
  успішного відкату повторна перевірка знову провалювалась —
  `rollback=FAILED`, служби не піднімались, хоча дані на диску цілі.
  Причина: `bravo.ini MODEL=` на сервері містить шлях з іншим регістром
  (мала літера диска, `d:\LIMS\Model`), before-CSV пишеться через .NET
  `EnumerateFiles` (зберігає регістр переданого кореня), а поточний вміст
  читається через `Get-BRAVOFiles`/`Get-ChildItem` (провайдер нормалізує
  `D:\...`); ordinal `String.Replace` не зрізав корінь — ключі порівняння
  ставали абсолютними шляхами і не збігались із відносними записами CSV.

  Виправлення: нова канонічна `Get-BRAVOModelRelativePath`
  (`modules/BRAVO.Maintenance/BRAVO.Maintenance.Runtime.ps1`) —
  регістронезалежний (OrdinalIgnoreCase, культуро-незалежний) зріз кореня;
  мігровано всі 5 місць патерну `FullName.Replace($MODEL_PATH...)` (lookup
  у `Compare-FileSizes` — сам баг; writer before-CSV, деривація hint
  головної моделі, два місця `Check-MdFileSizes` — hardening того самого
  патерну). Fail-closed поведінка не послаблена: шлях поза коренем
  повертається як є і, як і раніше, не зіставляється. Додатковий
  діагностичний tripwire: якщо жоден запис before-CSV не зіставився, а
  каталог MODEL не порожній — явний ERROR про ймовірний розсинхрон
  деривації шляхів (корінь/регістр), а не «втрату даних»; блокування і
  rollback лишаються незмінними.

  Регресія: `Maintenance/CompareFileSizesRootCaseInsensitive`,
  `Maintenance/CompareFileSizesRootCaseInsensitiveSegmentRemoved`
  (той самий каталог, змінений лише регістр рядка ModelPath) — червоні до
  фіксу, зелені після; `Maintenance/ModelRelativePath[...]` — юніт-контракт
  helper'а (регістр, підкаталог, точний збіг, поза коренем, межа
  компонента `Model` vs `ModelBackup`). Повний `BRAVO_SELF_TEST.ps1`
  PASSED. Потрібен real-server acceptance реставрації саме на сервері
  інциденту (Task Scheduler + bravocmd) — CI його не замінює.

- **FEATURE (data-integrity, archive preflight): розрахункова перевірка
  вільного місця понад фіксований поріг.** `Maintenance.Limits.
  MinimumFreeSpaceGB` (типово 20) — загальний захист від переповнення
  диска ОС на КОЖНОМУ локальному Fixed-диску, не оцінка того, скільки
  місця реально потребує НАЙБЛИЖЧИЙ backup. Джерела MODEL/BLOG/BRAVOEXCH
  ростуть з часом: сервер може мати вільного місця більше за фіксований
  поріг, але менше, ніж потрібно для нового архіву — 7-Zip/VSS падає
  посеред роботи, хоча стара preflight-перевірка проходила `OK`.

  Новий `Get-BRAVOArchiveEstimatedSpaceRequirement`
  (`modules/BRAVO.Archive/BRAVO.Archive.Runtime.ps1`), викликається в
  тому самому кроці "Перевірка вільного місця" одразу після фіксованого
  порогу: для кожного увімкненого компонента бере розмір ОСТАННЬОГО
  hash-підтвердженого валідного архіву (`Get-BRAVOValidArchiveSizeHistory`,
  `BRAVO.ArchiveHelpers` — той самий канонічний reader, що вже
  використовує `SizeSanity` для виявлення підозріло малих архівів) і
  додає запас на зростання (`Maintenance.Limits.
  EstimatedSpaceMarginPercent`, типово 25%). Компоненти на тому самому
  фізичному диску сумуються в один розрахунок (інакше можна двічі
  "витратити" те саме вільне місце). Компонент без валідної історії
  (перший запуск, bootstrap) свідомо пропускається з оцінки — не блокує
  прогін.

  `EstimatedSpaceMarginPercent` — опційний ключ (compat: старі
  `BRAVO.config` без нього отримують дефолт `25` у коді завантаження,
  не лише в шаблоні файлу).

  **UPD (2026-08-25, реальний acceptance):** оператор зафіксував
  протилежний до початкового сценарій — сервер із `19.38 GB` вільних
  проти фіксованого порогу `20 GB` блокував архівацію, хоча розрахункова
  потреба для MODEL/BLOG/BRAVOEXCH становила лише `0.2 GB`. Новий
  `Merge-BRAVOArchiveSpaceCheckResults` тепер знижує провал фіксованого
  порогу до `WARNING` (не блокує), коли розрахункова оцінка для ТОГО
  САМОГО диска реально порахована і показує достатність. Виправдання —
  строго по-диску: інший диск без жодного оціненого компонента
  (bootstrap чи взагалі не бере участі в backup) лишається під
  фіксованим порогом без послаблень, а недостатність за самою
  розрахунковою оцінкою й далі блокує незалежно від floor-статусу.

  Новий self-test: `Archive/EstimatedSpaceUsesLastValidArchiveHistoryPlusMargin`,
  `Archive/EstimatedSpaceFailsWhenBelowRequirement`,
  `Archive/EstimatedSpaceSkipsComponentWithoutHistory`,
  `Archive/EstimatedSpaceGroupsComponentsOnSameDrive`,
  `Archive/MergeSpaceResultsOverridesFloorWhenEstimateCoversDrive`,
  `Archive/MergeSpaceResultsKeepsFloorBlockingWithoutEstimate`,
  `Archive/MergeSpaceResultsKeepsFloorBlockingWhenEstimateAlsoInsufficient`,
  `Archive/MergeSpaceResultsEstimatedFailureBlocksEvenWhenFloorPasses`,
  `Archive/MergeSpaceResultsAppliesOverridePerDriveIndependently`,
  `Archive/EstimatedSpacePreflightWiredIntoFreeSpaceCheck`. Регресію
  підтверджено вручну двічі (спершу запас/групування, потім сама
  override-умова тимчасово прибиралися з коду — щоразу відповідні тести
  почервоніли, решта лишились зеленими; відновлено).

---

## 5.2.0-rc.5 — 2026-08-25 (candidate, acceptance passed)

Кандидат = `5.2.0-rc.4` (нижче) + три cherry-picked фікси з локальної гілки
`developer`, перевірені на відсутність дублювання з уже прийнятими
origin-змінами. Acceptance пройдено на двох реальних серверах:
`SRV-LAB7` (ЛАБОРАТОРІЯ-7, rc.4) і `SRV-LAB1` (ЛАБОРАТОРІЯ-1,
rc.5) — повний `BRAVO_SELF_TEST.ps1` PASSED, `BRAVO_DRY_RUN.ps1
-TestAccess` без жодного FAIL, `BRAVO_TASKS_INSTALL.ps1 -ValidateOnly`
успішний.

- **UX/DIAGNOSTICS: діагностичне збагачення помилки завантаження
  `BRAVO.config`.** На реальному DEV-майданчику (2026-08-24, Windows NT
  6.2.9200 / PowerShell 3.0 — `Get-BRAVOOSSupportTier` класифікує
  PowerShell <4.0 як `Unsupported` незалежно від ОС) виконання
  `BRAVO.config` під час `Import-BravoConfiguration` завершувалось голою
  `.NET NullReferenceException` ("Ссылка на объект не указывает на
  экземпляр объекта") без жодного натяку на причину — блокувало
  `BRAVO_SETUP.ps1`, `BRAVO_SELF_TEST.ps1` і `BRAVO_DRY_RUN.ps1`
  однаково (усі entrypoint-и зрештою проходять через ту саму спільну
  точку завантаження конфігурації). `Get-BRAVOOSSupportTier`
  (`BRAVO.Compatibility`) — уже канонічне джерело цієї класифікації
  (використовують `Maintenance`/`Health`/`Archive`), але викликається
  лише ПІСЛЯ успішного завантаження конфігурації — тобто жодного шансу
  спрацювати раніше за цей крах не було. `Import-BravoConfiguration`
  тепер, лише в catch-блоці навколо виконання `BRAVO.config`, викликає
  той самий канонічний `Get-BRAVOOSSupportTier` і за наявності
  непідтримуваного середовища додає його `.Message` до кинутої помилки —
  оригінальна причина ніколи не губиться, і збагачення саме не може
  замаскувати первинну помилку новою (мовчазний fallback, якщо модуль
  `BRAVO.Compatibility` теж недоступний). На `Supported`-середовищах
  повідомлення не змінюється. Backport сумісності з PowerShell 3.0 НЕ
  виконано (нижче задокументованого baseline 5.1) — рекомендація й далі
  «оновіть Windows Management Framework».

- **FIX (data-integrity discovery): службу BRAVO з DisplayName="BRAVO
  Server" не визнавали канонічною.** Реальний DEV-майданчик
  (2026-08-24): служба Windows `BRAVO` встановлена й запущена
  (`Get-Service BRAVO` -> `Running`), але `Import-BravoConfiguration`
  усе одно падав на "Не вдалося визначити BackupRoot: ... вимагає
  визначеного EffectiveLIMSRoot". Причина — `DisplayName` реальної
  служби виявився `"BRAVO Server"`, тоді як Discovery (навмисний
  строгий захист від хибного співставлення із чужим сервісом: Name ТА
  DisplayName одночасно) очікував рівно `"BRAVO Service"`. Обидва
  написання — реальні варіанти інсталяторів BRAVO/LIMS, не помилка
  цього конкретного сервера. `Resolve-BRAVOEffectiveLimsRoot` і
  `Resolve-BRAVOInstallationDiscovery` тепер приймають `-BravoDisplayName`
  як масив (дефолт `@("BRAVO Service", "BRAVO Server")`) — точний збіг
  з БУДЬ-ЯКИМ значенням зі списку, а не одне жорстко задане значення.
  Це НЕ послаблення identity-перевірки: збіг і далі точний
  (case-insensitive `-eq`, не substring/regex/wildcard), просто список
  канонічних варіантів написання розширено з одного до двох.
  `maintenanceSettings.Services.BravoDisplayName` у `BRAVO.config` —
  тепер `@("BRAVO Service", "BRAVO Server")`; якщо на вашому сервері
  DisplayName служби інший за обидва — додайте третім елементом
  (перевірте `Get-Service BRAVO | Select DisplayName`), не замінюйте
  список. Новий self-test:
  `Discovery/BravoServerDisplayNameAcceptedAsCanonical` і
  `Paths/01b-AutoLimsRootFromServiceBravoServerDisplayName`.

- **FIX: `BRAVO_DRY_RUN.ps1` падав удруге, ховаючи первинну причину.**
  Реальний DEV-майданчик (2026-08-24): після коректно спійманої "Не
  вдалося завантажити BRAVO.config" (єдиний try/catch dry-run, вище)
  `Write-DryRunOutput` мала намалювати звичайний `[FAIL] Dry-run/
  Фатальна помилка` — але замість цього процес падав із `Переменная
  "$global:ScriptVersion" не может быть получена, так как она не
  установлена` (`VariableIsUndefined`), ховаючи вже сформований,
  зрозумілий діагноз за новою незрозумілою помилкою.
  `BRAVO_CONFIG_LOADER.ps1` (dot-sourced) вмикає `Set-StrictMode
  -Version 2.0` у ТОМУ Ж scope (dot-source зливає scope викликача) —
  якщо `Import-BravoConfiguration` провалюється ДО рядка, що створює
  `$global:ScriptVersion`, змінна не існує взагалі (не `$null`), і
  `if ($global:ScriptVersion)` під strict mode кидає
  `VariableIsUndefined` навіть у такому "безпечному" контексті. Сусідній
  рядок для `$bravoSettings` уже коректно захищений через `Get-Variable
  -ErrorAction SilentlyContinue` — `$global:ScriptVersion` використовував
  інший, вразливий патерн. Виправлено тим самим захищеним патерном.
  Новий self-test `ConfigLoader/DryRunFailsClosedOnConfigLoadFailure` +
  `ConfigLoader/DryRunDoesNotCrashOnUnsetScriptVersion` — реальний
  дочірній процес `BRAVO_DRY_RUN.ps1` із синтетично провальним
  `BRAVO.config`.

- FIX (ci): `ci\Test-BRAVOForbiddenPattern.ps1` не мав у allowlist
  `BRAVO_SELF_TEST.ConfigLoader.ps1` для навмисного ізольованого
  дочірнього `powershell.exe -ExecutionPolicy Bypass` (той самий патерн,
  що вже allowlisted для `Governance.ps1`/`ManualLaunchers.ps1`) —
  виявлено CI на PR #83, не при первинному локальному коміті фіксу.

## 5.2.0-rc.4 — 2026-08-24 (candidate, acceptance passed)

- FIX (реліз-автоматизація): `release-artifact` workflow створював чернетку
  релізу для dev/RC **без прапорця `--prerelease`**
  (`.github/workflows/release-artifact.yml`, крок «Прикріплення до GitHub
  Release»). Через це кандидат публікувався як звичайний реліз і ставав
  «Latest release» — тобто оператор, який заходить по останню версію, бачив
  би неприйнятий RC замість stable. Це прямо суперечить `RELEASE_POLICY.md`
  розділ 16 (dev/RC → `Pre-release: true`, `Latest release: false`).
  Виявлено на чернетці `v5.2.0-rc.1`, яка досі висить із `prerelease: false`.

  Тег тепер класифікується за суфіксом (`-dev.` / `-rc.`), і для таких
  релізів додається `--prerelease`. Прапорець виставляється і наявному
  релізу через `gh release edit`, бо чернетка могла бути створена ще до
  цього фіксу або вручну. `--latest=false` свідомо НЕ використовується:
  GitHub і так виключає pre-release із Latest, а цей прапорець підтримують
  не всі версії `gh` — зайва несумісність зламала б workflow сильніше, ніж
  початковий дефект.

  Ремонт наявного релізу виконується ПЕРЕД вивантаженням асетів, а саме
  вивантаження отримало `--clobber`. Інакше шлях ремонту не працював би саме
  там, де потрібен: реліз, створений попереднім прогоном, уже несе ті самі
  три асети, тому `gh release upload` падає і крок завершується ще до
  `gh release edit`. Заміна асетів безпечна — до цього кроку доходить лише
  артефакт, що пройшов обидва integrity-маніфести, `BRAVO_RUNTIME_GUARD` і
  повний self-test.

  Self-тест `Release/ArtifactWorkflowMarksPrerelease` — перший у репозиторії
  тест на вміст workflow; він фіксує і прапорець, і порядок кроків.
  Перевірено регресійно: на коді до фіксу падає.

- **TESTING: `ManualLaunchers/*` self-test падав на кириличних Windows-
  установках.** Реальний DEV-майданчик (2026-08-24, обліковий запис
  "Администратор") показав `[FAIL] Manual launcher не підтримує не-ASCII
  шлях: ...\AppData\Local\Temp\...` — фікстура будувала свій тимчасовий
  корінь через `[IO.Path]::GetTempPath()` (`%TEMP%`), який на
  локалізованих Windows-установках наслідує кириличне імʼя профілю
  користувача. `New-BRAVOManualLauncherContent` (`BRAVO_SETUP.ps1`)
  навмисно й коректно відхиляє не-ASCII шляхи (відомі проблеми
  кодування `cmd.exe` для `.cmd`-launcher-ів) — сама production-логіка
  тут без дефекту, проблема лише в тому, що self-test-фікстура
  успадковувала не-ASCII базовий шлях НЕ навмисно, ламаючи навіть
  сценарії, які не мають нічого спільного з ASCII-перевіркою. Виправлено:
  фікстура тепер визначає, чи `%TEMP%` не-ASCII, і в такому разі
  використовує `%SystemRoot%\Temp` (не залежить від локалізованого
  імені користувача) — той самий явний, навмисний non-ASCII-сценарій
  (`ManualLaunchers/NonAsciiEmbeddedPathFailsClosed`) і далі перевіряє
  реальне відхилення, лише тепер від контрольованого ASCII-базису.
  Впливає лише на self-test; жодної зміни production-коду чи політики
  ASCII-перевірки launcher-ів.

---

## 5.2.0-rc.3 — 2026-08-24 (candidate, pending acceptance)

Кандидат зі стабілізаційними виправленнями за логами реального сервера
(`SRV-LAB7`, 2026-08-24) і двома змінами поведінки на запит власника.
Нових функцій немає — усе нижче або виправляє дефект, або змінює рівень/
видимість уже наявної поведінки (розділ 3.2 `RELEASE_POLICY.md`).

Нумерація: `5.2.0-rc.2` (build `84627f1`, 2026-08-23) існував лише як
локальна збірка на DEV-сервері і НЕ публікувався в `origin` — тега й
GitHub Release для нього немає. Щоб номер версії на сервері не збігався з
іншим за змістом кодом, наступний кандидат — `rc.3`.

Ключове для оператора: до цього кандидата на серверах, де джерела
generation лежать на різних томах, щоденні резервні копії **не
створювались узагалі** — див. перший запис нижче.

- ЗМІНА ПОВЕДІНКИ (UX інсталяції): під час `BRAVO_SETUP`/
  `BRAVO_CREDENTIALS_SETUP` оператор тепер бачить те, що набирає — усі поля,
  включно з паролями (7-Zip, SFTP, SMB) і Slack/Discord webhook-URL. Раніше
  все, крім назви/коду установи й префікса архівів, вводилось під зірочками
  (`Read-Host -AsSecureString`), тому помилку в значенні (зайвий пробіл, не та
  розкладка) не було видно, і вона спливала пізніше як відмова автентифікації
  SFTP або `[FAIL]` у dry-run — далеко від місця, де її припустилися.

  **Значення при цьому не потрапляють у власні логи BRAVO.** Helper-логи —
  дослівний `Start-Transcript`, тому ввід виконується у вікні з паузою
  transcript, і пауза знімається у `finally`. Нові функції
  `Suspend-BRAVOHelperLog` / `Resume-BRAVOHelperLog` /
  `Test-BRAVOHelperLogSuspensionEffective` (`modules/BRAVO.HelperLogging`).

  Механізм **fail-closed** і не покладається на припущення про версію
  PowerShell: перед першим запитом canary-перевірка друкує унікальний маркер
  у вікні паузи й перечитує файл логу. Якщо маркер знайдено (пауза на цьому
  хості не працює) або якщо батьківський `BRAVO_SETUP` не підтвердив, що
  зупинив свій transcript (`BRAVO_PARENT_LOG_SUSPENDED=1`) — ввід лишається
  прихованим рівно як раніше, і оператор бачить пояснення в консолі.
  Батьківська пауза обов'язкова окремо: лог `BRAVO_SETUP` захоплює стрім
  дочірнього процесу.

  Валідація значення тепер застосовується лише там, де для нього є предметне
  правило (назва/код установи, префікс) — для паролів і webhook-ів такого
  правила немає, тож лишається спільна перевірка на непорожність. Збережені
  значення НЕ перевалідовуються, тому оновлення не ламає наявні інсталяції.

  Чого це не закриває (детально — `SECURITY.md`, розділ 3): групову політику
  «PowerShell Transcription» (окремий системний лог поза контролем BRAVO),
  scrollback консолі та запис екрана, і втрату фрагмента логу, якщо процес
  аварійно завершиться під час паузи.

- FIX (архівація, критично): багатотомний VSS Snapshot Set більше не
  падає на успішно створеному наборі. На серверах, де джерела generation
  лежать на різних томах (типово `MODEL`/`BLOG` на `D:`, `BRAVOEXCH` на
  `C:`), `New-BRAVOVSSDiskshadowSnapshotSet`
  (`modules/BRAVO.Archive/BRAVO.Archive.Runtime.ps1`) завершувався
  помилкою `VSS SNAPSHOT SET FAILED: diskshadow.exe повернув код 4`, після
  чого архівація MODEL/BLOG/BRAVOEXCH скасовувалась (`опубліковано 0 з 3`),
  generation manifest не створювався, а наступний health-check доповідав
  `не знайдено жодного COMPLETE generation manifest` і три `SFTP ...:
  component відсутній у verified COMPLETE local generation`. Тобто щоденні
  резервні копії на таких серверах не створювались узагалі. Три причини,
  усі виправлені:
  1. **Подвійний запуск `diskshadow.exe`.** Після
     `Start-BRAVOProcessOutputCapture` (який САМ запускає процес) стояв ще
     й `[void]$process.Start()`. Instance-метод `Process.Start()` спершу
     робить `Close()` поточного процесу і запускає новий, тому набір
     створював перший `diskshadow.exe`, а `WaitForExit`/`ExitCode` бралися
     вже від другого — звідси код `4` при повністю успішному виводі в тому
     ж повідомленні про помилку. Зайвий `Start()` прибрано; це єдиний
     виклик у комплекті, який його мав.
  2. **Сценарій без `EXIT`.** `diskshadow.exe` доходив до кінця файлу
     сценарію як до несподіваного завершення інтерактивної сесії і
     повертав ненульовий код навіть при успішному `CREATE`. Додано
     фінальний `EXIT`.
  3. **Розбір виводу залежав від мови ОС.** Ідентифікатор набору шукався
     регулярним виразом по англійському тексту `Shadow copy set ID:`,
     якого немає ні в локалізованому виводі (`Windows Server 2022` з
     російським/українським мовним пакетом), ні, власне, в англійському
     (`diskshadow.exe` друкує `Shadow copy set:` і `%VSS_SHADOW_SET%`).
     Тепер `Get-BRAVOVSSDiskshadowSetIdFromOutput` бере GUID із рядка з
     ASCII-alias-ом `VSS_SHADOW_SET` (alias-и не перекладаються), а
     `Get-BRAVOVSSDiskshadowSetIdFromWmi` слугує резервом: єдиний `SetID`
     серед shadow copies на потрібних томах, яких не було до запуску.

- FIX (архівація, ресурси): невдалий багатотомний VSS-набір більше не
  лишає на сервері persistent shadow copies. Контекст
  `SET CONTEXT PERSISTENT NOWRITERS` означає, що знімки не звільняються
  самі, а старий cleanup спрацьовував лише коли `SetID` вдалося розібрати
  з виводу — тобто саме в тому сценарії, який падав, не спрацьовував
  ніколи. Кожен невдалий запуск (щодня, за розкладом) лишав по знімку на
  кожен том, які назавжди тримали місце в тіньовому сховищі. Новий
  `Remove-BRAVOVSSDiskshadowOrphanedShadow` прибирає знімки, яких не було
  до запуску і які лежать на наших томах, незалежно від того, чи вдалося
  визначити `SetID`; чужі знімки (створені іншим ПЗ або наявні до старту)
  свідомо не чіпаються.
  **Дія оператора:** знімки, залишені попередніми версіями, треба
  прибрати вручну одноразово — `vssadmin list shadows` і
  `vssadmin delete shadows /shadow={ID}` для тих, що належать BRAVO.

- FIX (діагностика): вивід `diskshadow.exe` читається в OEM-кодуванні
  консолі (`StandardOutputEncoding`/`StandardErrorEncoding`). Раніше
  повідомлення про помилку потрапляло в лог нечитабельними символами саме
  тоді, коли діагностика найпотрібніша. На коректність розбору це не
  впливає — він спирається лише на ASCII-alias і GUID-и.

- ЗМІНА ПОВЕДІНКИ (exit code): нагадування про застарілі оновлення Windows
  і PowerShell більше не знижують результат успішного прогону. Ці записи
  лишаються видимими як `[WARNING]`, але позначені новим прапорцем
  `-Environmental` (`Write-BRAVOLog`, `Write-HealthLog`, `Write-Log`) і не
  інкрементують лічильник попереджень. Раніше сервер із невстановленими
  оновленнями (у реальному інциденті — 1109 днів) НАЗАВЖДИ отримував
  `exit 10` (`SuccessWithWarnings`) і статус `ЧАСТКОВО` на кожному
  успішному Health/Archive/Maintenance — стан середовища підмінював собою
  результат операції. Це та сама причина, з якої legacy-tier ОС уже
  логується як INFO в Archive/Maintenance; тут обрано `-Environmental`,
  щоб зберегти видимість нагадування як попередження. `-Environmental`
  свідомо НЕ впливає на помилки: прапорець знімає лише вагу попередження,
  а не приховує відмову. Рівень WARNING для legacy-tier у `BRAVO_HEALTH`
  не змінено — це окреме, раніше прийняте рішення
  (`Runtime/LegacyOSTierIsInformationalInOperationalRuns`).
  Якщо ваш моніторинг очікував код `10` як сигнал про непропатчену ОС —
  оновіть цю логіку: рівень оновлень більше НЕ впливає на код завершення.

- ЗМІНА ПОВЕДІНКИ (dry-run більше не суто read-only): відсутній SFTP-каталог
  призначення тепер створюється, а не блокує інсталяцію.
  `Test-SftpReadOnlyAccess` перейменовано на `Test-SftpDestinationAccess` і
  отримало прапорець `-CreateMissingDirectories`; `BRAVO_DRY_RUN.ps1`
  викликає його з цим прапорцем при `-TestAccess`. Підстава: `BRAVO_ARCHIV`
  усе одно створює ці каталоги при першому запуску
  (`Initialize-BRAVOSFTPRemoteDirectories`), тому старе повідомлення
  «Dry Run не створює каталоги» описувало неіснуюче обмеження продукту й
  давало глухий кут: `BRAVO_SETUP` зупинявся fail-closed на ненульовому коді
  dry-run, а перший архівний запуск, який створив би каталог, через це ніколи
  не настав (реальний випадок: `/baza_app`). Створення підтверджується
  повторним `FileExists`, а не відсутністю винятку; невдале створення й далі
  дає `[FAIL]`. Рядок результату `SFTP / Read-only доступ` перейменовано на
  `SFTP / Доступ` — попередня назва вже не описувала поведінку.

- FIX (dry-run, критично для інсталяції): перевірка webhook у
  `BRAVO_DRY_RUN.ps1` більше не вимагає legacy-запису `BRAVO_DISCORD_URL` /
  `BRAVO_SLACK_URL`. Runtime резолвить webhook через
  `Resolve-BRAVONotificationEndpoint` (route-специфічний
  `BRAVO_DISCORD_ALERTS_URL`/`BRAVO_DISCORD_GENERAL_URL` → legacy
  provider-wide → жорсткий літерал), а dry-run перевіряв ЛИШЕ legacy-запис.
  На сервері, налаштованому на route-специфічні webhook-и (саме так їх пише
  `BRAVO_CREDENTIALS_SETUP.ps1`), сповіщення фактично працювали, але dry-run
  звітував `запис 'BRAVO_DISCORD_URL' відсутній або порожній`, а
  `BRAVO_SETUP.ps1` зупинявся fail-closed з `СТАТУС: ПОМИЛКА` —
  інсталяція не завершувалась на цілком робочій конфігурації. Тепер dry-run
  викликає той самий канонічний `Resolve-BRAVONotificationEndpoint` для обох
  маршрутів (`alerts`, `general`) замість власної паралельної політики.
  Backward compatibility збережено: інсталяція лише з legacy
  `BRAVO_DISCORD_URL` і далі проходить, а повна відсутність webhook і далі
  дає `[FAIL]`.

- FIX (dry-run, діагностика): порожній Discord/Slack webhook у перевірці
  доступності (`BRAVO_DRY_RUN.ps1`, гілка `-TestAccess`) більше не
  показується оператору сирим текстом .NET-винятку
  (`Недопустимый URI: URI пуст.`), а дає ту саму канонічну причину
  `webhook відсутній у Credential Manager`, що й решта перевірок webhook.
  Поведінка перевірки не змінюється — це лишається `[FAIL]`.

- Self-тести: додано `BackupConsistency/VSSDiskshadowSetIdIsLocaleIndependent`
  (локалізований та англійський вивід, WMI-резерв, cleanup без розібраного
  `SetID`) і `BackupConsistency/VSSDiskshadowRunsExactlyOnce` (сценарій
  завершується `EXIT`, процес запускається лише через
  `Start-BRAVOProcessOutputCapture`, немає прив'язки до англомовного
  тексту виводу). Багатотомна гілка `diskshadow` до цього не мала жодного
  покриття — тому дефект і не ловився.

---

## 5.2.0-rc.1 — 2026-08-23 (candidate, pending acceptance)

RC stabilization на основі `5.2.0-dev.1` (нижче). Без нових функцій —
лише вузько-скоуповий compatibility-фікс (B2) і документальне
приведення scope у відповідність (PR #78, PR #79):

- B2: legacy BOM-у-паролі fallback для 7-Zip архівів (нижче).
- Health-alert дедуп: типовий `RepeatAlertAfterHours` змінено `6` → `0`
  (нижче).
- P3.2a (`BRAVO_UPDATE.ps1`) перенесено на `5.3.0` — 0 змін коду в цьому
  циклі.
- M3 (великий рефакторинг: service-lifecycle/operation-lock/WinSCP-session
  dedup, декомпозиція `BRAVO.DataRestore.Runtime.ps1`) відкладено на
  наступний цикл — не входить у RC stabilization.
- M1 (`WinSCP.uk` у `TOOLS_MANIFEST.json`) відкладено на `5.3.0` —
  походження файла неможливо незалежно верифікувати з репозиторію.
- B3: `SECURITY.md`/`README.md`/`BRAVO.config`/`OPERATIONS.md` синхронізовано
  з фактичною поведінкою (Recovery task Disabled не Deleted, watchdog/
  quiescence виняток, `BRAVO_BAZA_RECONCILE.ps1` в README, SFTP `trace/`
  upgrade-примітка).

Детальні рішення — `RELEASE_POLICY.md` §20.

### Upgrade notes (5.1.0 → 5.2.0)

Обов'язково прочитати перед оновленням production-серверів:

- **Recovery scheduled task.** На 24/7-серверах (`Restore.BootRestoreMode
  = "None"`, типово) інсталятор більше не видаляє раніше зареєстроване
  Recovery-завдання — він його **вимикає** (`Enabled = $false`). Завдання
  лишається видимим у Планувальнику зі статусом Disabled, а не зникає.
  Якщо ваш моніторинг/аудит очікував повної відсутності завдання —
  оновіть очікування на "Disabled", не "відсутнє".
- **`.mdz` retention.** `Retention.CompressedLogDeletionEnabled` (default
  `$false`) означає, що стиснуті `.mdz`-журнали, включно з legacy
  `Trace_YYYY-MM-DD.mdz`, **більше не видаляються автоматично за віком**,
  доки оператор явно не увімкне прапорець і `CompressedLogDays`. Це
  свідомий вибір безпеки (архіви не зникають самі), але має прямий
  наслідок — ризик росту використання локального диска на серверах із
  давньою історією `.mdz`; перевірте вільне місце і за потреби увімкніть
  retention явно.
- **SFTP `trace/`.** Trace-архіви (`Trace_YYYYMMDD.mdz`) тепер
  завантажуються в окремий SFTP-каталог `trace/`
  (`$global:sftpDirectories.Trace`), якого не існувало раніше. Перед
  оновленням переконайтесь, що каталог існує (або буде створений) на
  SFTP/Storage Box, і що обліковий запис BRAVO має права запису й
  достатню квоту під нього — так само, як для `baza_app`/`model`.
- **Legacy OS (Windows Server 2012/2012 R2/2016, best-effort tier).**
  `BRAVO_ARCHIV`/`BRAVO_MAINTENANCE` більше не завершуються кодом `10`
  (`SuccessWithWarnings`) і не маршрутизують успішний звіт у канал
  ALERTS лише через legacy-tier ОС — повідомлення тепер INFO, exit code
  `0`, звіт іде в GENERAL. Це змінює operator/monitoring контракт: якщо
  ваш моніторинг фільтрував/очікував код `10` як сигнал про legacy-ОС,
  оновіть цю логіку — рівень ОС більше НЕ впливає на код завершення
  успішної операції. `BRAVO_HEALTH.ps1` і далі показує WARNING про
  legacy-tier як окрему, постійну environmental-метрику (не змінилось).
- **Health-alert дедуп (`RepeatAlertAfterHours`).** Типовий дефолт
  змінено `6` → `0`: дедуп повторного ідентичного CRITICAL/WARNING
  health-alert **вимкнено за замовчуванням** — сповіщення про проблему
  тепер надходить щоцикл, поки проблема триває, навіть якщо вона
  ідентична попередній. Раніше однакове повідомлення пригнічувалось на
  6 годин (`Test-AlertSuppressed`/`Save-AlertState`,
  `modules/BRAVO.Health/BRAVO.Health.Runtime.ps1`), через що повторний
  той самий alert міг мовчати до 6 год., і оператор бачив лише перше
  сповіщення інциденту. SUCCESS-звіт ("ВСЕ СПРАВНО") дедупу ніколи не
  підлягав і цією зміною не зачіпається — він і раніше надсилався щоцикл.
  Якщо ваш моніторинг покладався на природне придушення дублікатів
  (наприклад, щоб не заспамити канал під час тривалого відомого
  інциденту) — поверніть `RepeatAlertAfterHours` на потрібне значення
  вручну в `BRAVO.config`.

- FIX (сумісність, B2): додано legacy BOM-у-паролі fallback для
  читання архівів, створених версіями BRAVO до 5.2.0. До 5.2.0 пароль
  7-Zip писався в stdin через `Process.StandardInput.WriteLine`, який
  під UTF-8-консоллю (`chcp 65001`) мовчки додавав BOM (U+FEFF) ПЕРЕД
  паролем — такі архіви ефективно зашифровані паролем `U+FEFF<пароль>`.
  Новий BOM-free запис (`Write-BRAVOProcessInputText`, впроваджено в
  циклі dev.1) більше не відкриває їх нормальним паролем — без цього
  фіксу читання/відновлення legacy-backup під UTF-8-хостом провалилось
  би з "невірний пароль" на справді валідному архіві.
  `Invoke-BRAVOSevenZipIntegrityTest`/`Invoke-BRAVOSevenZipExtraction`
  (`modules/BRAVO.Compatibility`) тепер: (1) звичайна спроба з
  нормальним паролем; (2) якщо невдача класифікована як password-failure
  (новий `Test-BRAVOSevenZipPasswordFailure` — розпізнає stderr-патерни
  7-Zip, емпірично перевірені на bundled `Tools\7za.exe`: "Wrong
  password"/"Data Error in encrypted file" -> кандидат, "Cannot open
  the file as archive"/"Unexpected end of archive"/"cannot find the
  file specified"/"Access is denied" -> НЕ кандидат, жодного fallback)
  — рівно ОДНА повторна спроба з `U+FEFF + пароль`; (3) успіх другої
  спроби позначається `LegacyBomPasswordFallbackUsed=$true` і `Warning`
  з рекомендацією створити новий backup поточною версією; (4) невдача
  обох спроб повертає ПЕРШУ (нормальну) причину відмови — без
  прихованої другої спроби. `Get-BRAVOSevenZipArchiveEntries` (listing)
  свідомо НЕ отримав fallback: заголовки Trace-архівів завжди
  нешифровані (без `-mhe`), тому listing не декриптує вміст і не
  залежить від правильності пароля — гілка ніколи б не спрацювала.
  Реалізація rename-безпечна щодо існуючих викликачів: обидві публічні
  функції зберегли сигнатуру, старий однопрохідний код виділено в
  приватні `*Core`-версії (без функціональних змін), обгорнуті новою
  retry-логікою.

- НОВА ОПЦІЯ (BAZA, опційна, вимкнена за замовчуванням): `backupMonitoring.
  SFTP.BAZA.AutoArchiveMutationThreshold` (`BRAVO.config`, default `0`) для
  розгортань із великою кількістю незалежних майданчиків клієнтів, де
  ручний обхід кожного сервера при кожній легітимній append-only мутації
  (типово — застосунок перегенерував кілька документів, як в інциденті
  21.08.2026) не масштабується. При `N > 0`: якщо мутацій за один цикл на
  компонент не більше `N`, синхронізація автоматично виконує ту саму
  rename-preserve операцію, що ручний `BRAVO_BAZA_RECONCILE.ps1 -AcceptAll`
  (стара remote-версія → `*.replaced_<дата>`, нічого не видаляється, стан
  очищається, нову версію заливає наступний плановий цикл) — без
  підтвердження оператора для кожного циклу. Новий `SyncResult.Status =
  'MUTATION_AUTO_ARCHIVED'`; Health показує це як INFO (не CRITICAL/
  ПОТРІБНА ДІЯ). Понад поріг `N` за цикл — поведінка НЕ змінюється:
  жорсткий блок, `MUTATION_VIOLATION`, CRITICAL, ручний
  `BRAVO_BAZA_RECONCILE.ps1`. Реалізація повторно використовує канонічну
  rename/state-логіку `Invoke-BRAVOBazaMutationReconciliation` через нове
  спільне лок-вільне ядро `Invoke-BRAVOBazaMutationAcceptanceCore`
  (`modules/BRAVO.BazaSync/BRAVO.BazaSync.psm1`) — без другої паралельної
  архівної політики. За замовчуванням (`0`, вимкнено) поведінка всіх
  існуючих і нових інсталяцій ідентична попередній: `MutationPolicy="Fail"`
  без auto-overwrite лишається default. Свідомо прийнятий залишковий
  ризик (без сукупного добового/тижневого ліміту, лише per-cycle поріг)
  задокументовано в `OPERATIONS.md`/`THREAT_MODEL.md`.

- ЗМІНА ПОВЕДІНКИ (планувальник реставрації): АВТОМАТИЧНА реставрація
  виконується не частіше ніж раз на тиждень, і успішна ПРИМУСОВА
  (`-ForceRestore`) зараховується в той самий тижневий інтервал —
  наступний плановий слот пропускається. Раніше захист був лише
  «раз на добу» (маркер `restore_done_<дата>.marker` за сьогоднішньою
  датою), тому `-ForceRestore` у вівторок не заважав плановій реставрації
  в неділю — модель реставрувалась двічі за 5 днів.
  Реалізація: успішна примусова реставрація записує в
  `BRAVO_RESTORE_STATE.json` нове поле `ForcedRestoreCoversSlot` —
  НАСТУПНИЙ плановий слот, який вона покриває; гейт стоїть на
  `$automaticRestoreDue`. Модель детермінована (порівняння слотів, а не
  арифметика «різниця < 7 діб»), тому планова реставрація о 03:20 не
  блокує наступну о 03:00 рівно через тиждень.
  `-ForceRestore` обмежень не має і може виконуватись будь-скільки разів;
  провалена/перервана примусова реставрація квоту НЕ споживає.
  Примусова реставрація, як і раніше, НЕ закриває сам плановий слот
  (маркер і `Status='Succeeded'` лишаються за автоматичним шляхом).
  Стан, збережений попередньою версією, поля не має — поведінка як раніше;
  записи `Status='Pending'`/`'Succeeded'` квоту зберігають.
  Пропуск логується як INFO із зазначенням слоту й причини.

- ЗМІНА ПОВЕДІНКИ (операторський підсумок): рядки «Кроків/Успішно/
  Попереджень/Пропущено/Помилок» у фінальному блоці РЕЗУЛЬТАТ тепер
  враховують і ненумеровані операції (Trace-SFTP, Очистка, Міграція,
  Архівація, Автовимкнення), а не лише пронумеровані `[N/8]`. Раніше
  вони рендерилися прямо через `Write-BRAVOOperationResult`, який не
  веде ані лічильники, ані журнал етапів, тому реальний прогін показував
  «Помилок: 0» при exit 60 через збійну SFTP-передачу Trace, а
  Discord-повідомлення показувало `✅ Trace` замість `❌` і зовсім не
  містило рядка «Очистка» та блоку «Проблеми». Нумерація `[N/8]` і
  `Total=8` не змінилися.
- ЗМІНА ПОВЕДІНКИ (exit-код): примусова реставрація поза дозволеним вікном
  (`-ForceRestore`) логується як INFO, а не WARNING. Це констатація свідомої
  дії оператора, а не аномалія, але будь-який WARNING піднімав severity
  сповіщення й давав exit 10 (SuccessWithWarnings) — оператор отримував
  жовте «ПОТРІБНА ДІЯ: перевірити журнал» при повністю успішному прогоні
  без жодної підказки, що саме не так. Текст у журналі не змінився.
  Протилежна ситуація — «Реставрацію пропущено … поза дозволеним вікном»
  (заплановане не виконано) — свідомо лишається WARNING.
- Виправлено хибну атрибуцію збою: зріз лічильників етапу «Обробка trace
  і логів» знімався ДО реставрації, тому критична помилка реставрації
  фарбувала наступний етап у FAIL, хоча той відпрацював. Зріз тепер
  береться безпосередньо перед фазою обробки логів — статус етапу
  відображає його власний результат.
- Добова Trace-передача створює відсутній віддалений SFTP-каталог
  рекурсивно перед завантаженням (канонічний `New-BRAVOBazaRemoteDirectoryRecursive`
  з BRAVO.BazaSync). Раніше `session.PutFiles` не створював каталог, і
  за відсутнього `/trace/` на сервері кожен прогін падав із
  «Cannot create remote file '...new.filepart'. No such file or
  directory», даючи exit 60 обслуговуванню, яке насправді відпрацювало.
  Збій створення каталогу лишається fail-open саме для SFTP: помилка
  етапу, локальний архів і джерельні `.out` збережені, повтор наступним
  прогоном.

- Post-repair валідація: тимчасові робочі файли bravocmd `*.$$$` (як і
  сегментні `*.NNN`) більше не вважаються критичними при зникненні —
  це транзитні артефакти repair, а не дані. Раніше orphan `*.$$$`
  (залишок перерваного repair) спричиняв би false-positive rollback на
  кожному наступному прогоні.
- Fail-closed відкат при провалі/перериванні реставрації + гейт рестарту
  служб. Раніше відкат із before-архіву виконувався лише коли bravocmd
  завершувався кодом 0 і Compare-FileSizes знаходив критичні зміни;
  перерваний/провальний repair (exit≠0) лишав модель без перевірки й без
  відкату, а служби BRAVO піднімалися поверх неперевіреної моделі.
  Тепер обидва шляхи проходять єдину функцію Invoke-BRAVOModelRestoreRecovery:
  рішення про відкат приймається за фактичним станом моделі (не за кодом
  виходу); відкат виконується у режимі «очистити→розпакувати» (прибирає
  orphan-сегменти перерваного repair) лише після підтвердження цілісності
  before-архіву; після відкату модель повторно валідується. Рестарт служб
  (BRAVO/exchangAPI/BRAVO Web) гейтований на встановленій цілісності моделі —
  якщо її не доведено (відкат провалився / before-архів невалідний), служби
  НЕ піднімаються, quiescence-маркер лишається suppressed, надсилається
  CRITICAL «потрібне ручне відновлення». Провал реставрації з відкатом тепер
  має власний exit-код RestoreFailed (43), окремо від збою створення архіву
  (40) і перевірки цілісності (41).
- ЗМІНА ПОВЕДІНКИ: механізм перевірки розмірів реставрації (знімок before-CSV
  і Compare-FileSizes після repair) став невідʼємною частиною реставрації і
  виконується ЗАВЖДИ, незалежно від -DisableSizeCheck. Прапорець
  -DisableSizeCheck / CheckSize тепер керує ЛИШЕ окремим кроком
  Check-MdFileSizes («.md > ліміт»), а не самоперевіркою реставрації.

## 5.2.0-dev.1 — 2026-08-20

- Нова модель обробки Trace (щоденний накопичувальний архів): TraceSRV.out
  і новий опціональний TraceBIS.out (явний
  maintenanceSettings.Trace.BISSourcePath — надійного джерела
  авто-виявлення для BIS не існує) обробляються ВИКЛЮЧНО через
  BRAVO_MAINTENANCE (ручні та заплановані прогони діляться одним
  пайплайном; розмір файлу ніколи не є тригером). Ротація, поки
  служби зупинені, дає плоский
  Trace\<Name>_<yyyyMMdd_HHmmss>.out (колізія бере наступну вільну
  секунду, ніколи не перезаписує; движок послідовності для
  exchangAPI/Apache/BravoWeb побайтово ідентичний через новий
  параметр -NamingPolicy). Після відновлення служб ненумерована
  фаза оновлює рівно ОДИН Trace_YYYYMMDD.mdz на календарну дату (дата
  з ІМЕНІ ротованого файлу, бэклог від найстарішого серед дат):
  спершу інвентаризація (новий Compatibility експортує
  Get-BRAVOSevenZipArchiveEntries / Get-BRAVOSevenZipFileCrc), у 7za
  передаються лише НОВІ файли (наявні записи незмінні й перевіряються
  за Path+Size+CRC перед публікацією), транзакційне оновлення
  .work-partial із 7z t + SHA512-sidecar + атомарна публікація
  (невдале оновлення ніколи не торкається попереднього валідного
  архіву), потім SFTP у новий sftpDirectories.Trace («trace») через
  перевірений <name>.new перед заміною попередньої віддаленої версії;
  ротовані .out видаляються лише після повного ланцюжка
  archive+integrity+SFTP+remote-verify, а невдалий SFTP просто
  відкладається до наступного прогону без дубльованих записів.
  Локальний щоденний .mdz НІКОЛИ не видаляється пайплайном — лише
  новим явним Retention.CompressedLogDeletionEnabled (за замовчуванням
  $false: жоден стиснутий журнал .mdz, включно з legacy
  Trace_YYYY-MM-DD.mdz, не видаляється за віком, поки оператор не
  увімкне опцію; CompressedLogDays застосовується лише з цим
  прапорцем). Заголовки архіву Trace навмисно НЕ -mhe шифруються
  (так само, як backup .mdz): із зашифрованими заголовками 7za
  запитує пароль двічі при додаванні і ненадійно читає другий
  запит із перенаправленого stdin. Dry-run отримує read-only рядки
  PLAN (джерела, буде створено/оновлено, кількість у черзі, буде
  вивантажено, буде видалено), що перевикористовують канонічну
  функцію бэклогу через AST-екстракцію. Legacy директорії/архіви за
  датами лишаються недоторканими й продовжують через наявний ланцюжок
  ArchiveDays. Новий домен селфтесту TraceArchive (18 сценаріїв на
  реальних Tools 7za + фейковій SFTP-сесії) плюс гейти
  ротації/retention/dry-run.
- Фікс (латентний, знайдений при характеризації Trace): паролі
  7-Zip, що передавались через Process.StandardInput.WriteLine, мали
  BOM-префікс на UTF-8 консольних хостах (chcp 65001) — архіви
  створювались «успішно» з пошкодженим ефективним паролем. Новий
  канонічний Write-BRAVOProcessInputText (UTF-8 без BOM через
  BaseStream) тепер використовують усі 7z-обгортки Compatibility та
  Maintenance Invoke-CommandWithLog; гейт
  Secrets/SevenZipPasswordUsesStdin тепер вимагає цей хелпер. Нотатка
  про борг: приватний Get-BRAVOSevenZipArchiveInventory
  BRAVO.DataRestore (лише лічильники) варто перевести на новий
  канонічний Get-BRAVOSevenZipArchiveEntries в циклі декомпозиції
  DataRestore.

Відкриває наступний цикл розробки на developer після стабільного
релізу 5.1.0 (за RELEASE_POLICY.md розділ 11: синхронізація з master
після промоції, потім негайний prerelease-бамп, щоб обидві гілки
ніколи не несли однаковий packageVersion). Запланований фокус (з
зафіксованого боргу циклу 5.1.0): дедуплікація копій політики
service-lifecycle / operation-lock / WinSCP-сесії / ASCII-temp-root
та декомпозиція BRAVO.DataRestore Runtime.ps1.

- Новий операторський інструмент BRAVO_BAZA_RECONCILE.ps1 (guarded
  entrypoint) + експорти BRAVO.BazaSync Get-BRAVOBazaMutationReport /
  Invoke-BRAVOBazaMutationReconciliation: розвʼязання порушень
  append-only мутації однією командою (реальний інцидент 2026-08-21:
  п'ять ЗВТ PDF легітимно перегенеровані в застосунку BRAVO).
  -ListOnly показує стару (state/cloud) versus нову (local) версії з
  датою вивантаження та підказкою верифікації через TraceSRV.out;
  -Accept/-AcceptAll перейменовує стару віддалену версію в
  *.replaced_<date> (лише перейменування, ніколи не видалення) і
  видаляє запис стану під блокуванням синхронізації компонента, щоб
  наступний запланований цикл вивантажив нову версію; невдале
  перейменування зберігає запис стану (fail-closed). MutationPolicy="Fail"
  без змін — автоматична політика перезапису навмисно НЕ надається
  (ransomware мовчки поширився б у хмару). OPERATIONS отримує runbook
  розвʼязання мутацій, включно з уроками ручного fallback (хештаблиця
  Files з ключем RelativePath; I/O стану строго через [IO.File]::
  UTF-8 — сирі Get-Content/Set-Content псують кириличні ключі;
  саме лише видалення ключів перетворює блок на REMOTE_CONFLICT).
- Текст проблеми watchdog для suppressed-маркера стиснуто до однієї
  причини + однієї дії + лога власника («перерване відновлення —
  потрібне РУЧНЕ втручання за кодом 43 (автостарт заборонено); лог:
  <шлях>»); внутрішній жаргон restartSuppressed і потрійне
  повторення лишаються лише в детальному рядку логу Health.
- Компактні операторські алерти (запит оператора з польового тесту
  HOST-11): сповіщення про проблему Health показує повний Reason
  проблеми рівно один раз (у своєму тематичному розділі) — блок
  причини в заголовку тепер містить лише компактний список
  компонентів (до 4 імен) замість дублювання повного тексту першої
  проблеми, а зайвий рядок списку компонентів :package: видалено.
  Проблеми watchdog несуть власний ActionText («виконати ручне
  відновлення служб (OPERATIONS.md, код 43)» / «перевірити причину
  аварійного переривання <owner>» / «запустити служби вручну та
  перевірити ownership-маркер») замість зламаного загального шаблону
  «запустити або перевірити службу Служби після аварії <owner>»;
  прості проблеми служб зберігають старий шаблон.
- Config loader: ефективна конфігурація тепер завжди несе
  maintenanceSettings.Restore.BootRestoreMode — legacy-конфіг сайту
  (5.0/5.1) без нового ключа отримує безпечний default 'None' (24/7).
  Раніше BRAVO_TASKS_INSTALL (і будь-який інший прямий споживач)
  падав під StrictMode з «property 'BootRestoreMode' cannot be found»,
  попри власне попередження завантажувача «застарілий ключ
  ігнорується» (реальний кейс: конфіг сайту HOST-11 часів rc.4).
  Регресійний тест
  ConfigurationLoader/MissingBootRestoreModeDefaultsToNone будує
  legacy-подібний fixture і валідує як default завантажувача, так і
  прогін інсталятора.
- Self-test: тимчасові директорії тепер створюються під
  [IO.Path]::GetTempPath() замість сирого $env:TEMP. На серверах, де
  сесійна змінна TEMP несе коротку 8.3-форму профілю
  (C:\Users\E980D~1.KUC\..., реальний кейс: HOST-11 / Server 2022),
  Remove-Item -LiteralPath у Windows PowerShell 5.1 падає на
  короткому сегменті з PSArgumentException і зупиняв увесь прогін
  self-test у блоці environment-preflight.
- Посилення quiescence-watchdog (review F4/F5): watchdog запускає
  лише служби з канонічного managed-набору, резолвнутого з
  maintenanceSettings.Services (включно з резолвнутими кандидатами
  BravoWeb) — запис маркера поза цим набором відхиляється з ERROR-
  алертом, а маркер зберігається (fail-safe: недоступна конфігурація
  дає порожній набір і повну відмову), тож підкладений/відредагований
  маркер більше не може змусити SYSTEM-Health запустити довільну
  службу. BRAVO_SETUP тепер посилює ACL кореня машинного стану
  (`Protect-BRAVOMachineStateRoot`, новий експорт BRAVO.System):
  `%ProgramData%\BRAVO\State` отримує вимкнене успадкування з
  FullControl лише для SYSTEM і Administrators; ValidateOnly та
  прогони без підвищення прав звітують про відповідність, нічого не
  змінюючи. Звітування watchdog більше не рахує вже запущену службу
  як «відновлену» — оператор бачить реальний масштаб інциденту.

- CI: розділено імена перевірок для push- і pull_request-подій (jobs
  поза контекстом pull_request отримують суфікс « (push)»). Під час
  промоції stable 5.1.0 один і той самий head SHA ніс зелений PR-
  прогін і задокументований навмисно червоний push-прогін під
  однаковими іменами перевірок, тож branch protection master
  рахував обидва і блокував merge («2 of 5 required status checks are
  failing»), змушуючи до тимчасового обходу enforce_admins. Обов'язкові
  перевірки тепер постачаються виключно прогоном pull_request
  (merge-preview); push-прогони зберігають повне покриття, включно з
  гейтом release-policy для контексту гілки, під суфіксованими
  іменами. Логіка кроків не змінилась.
- Маркер володіння service quiescence + Health watchdog: Maintenance
  та DataRestore тепер пишуть атомарний маркер володіння
  (`%ProgramData%\BRAVO\State\BRAVO_SERVICE_QUIESCENCE.json`, той
  самий патерн, що й стан володіння VSS) ПЕРЕД зупинкою managed-служб
  (невдалий запис маркера скасовує зупинку — fail-closed) і очищає
  його лише після успішного перезапуску всіх служб. Запланований
  прогін BRAVO_HEALTH отримує вузький, задокументований виняток зі
  своєї read-only політики: якщо процес-власник маркера мертвий
  (перевірка живості pid+processStartTime, повторне використання PID
  виключене) і restartSuppressed=false, Health запускає саме ті
  служби, що перелічені в маркері, та надсилає алерт; suppressed-
  маркер або ручна зупинка без маркера ніколи не запускаються
  автоматично. DataRestore завжди пише свій маркер у suppressed-
  режимі (жорстке вбивство процесу посеред відновлення лишає живу
  файлову систему у невизначеному стані, тож watchdog лише піднімає
  CRITICAL-алерт про ручне відновлення й ніколи не автостартує поверх
  нього); Clear/Suppress захищені власником (pid+processStartTime), а
  watchdog перечитує маркер перед дією (TOCTOU-захист), тож
  перекривні власники не можуть видалити маркери один одного; Read
  валідує всі обов'язкові поля маркера і повертає null для частково
  відредагованих маркерів замість падіння всього прогону Health під
  StrictMode. Новий домен self-test
  `selftest/BRAVO_SELF_TEST.ServiceQuiescence.ps1`; нові експорти
  BRAVO.System (Write/Read/Clear/Suppress стану quiescence,
  Test-BRAVOProcessAlive). Див. OPERATIONS.md «Аварійне відновлення
  служб (ownership-маркер)».
- Виправлено дефект подвійного відновлення (реальний інцидент на
  production-сервері BRAVO, 2026-08-20): гілка guard Recovery для
  пропущеної денної роботи з уже запущеними службами (exit 20) без
  умов перезаписувала BRAVO_RESTORE_STATE.json на Pending, деградуючи
  стан Succeeded вже виконаного відновлення — наступний 15-хвилинний
  тік Recovery потім виконував повне відновлення моделі вдруге за той
  самий день. Тригером була гонитва з нічним прогоном BRAVO_ARCHIV
  (його позначка виконання Backup ще не була записана, поки він
  тривав, що давало хибний вердикт про пропущений Backup). Pending
  тепер записується лише коли слот відновлення дійсно ще належний;
  завершений стан відновлення ніколи не деградує. Регресійний тест
  Maintenance/RecoveryGuardNeverDegradesSucceededRestoreState.
- Legacy-рівень ОС (Server 2012 R2/2016) тепер інформаційний в
  операційних прогонах: BRAVO_ARCHIV і BRAVO_MAINTENANCE логують
  повідомлення про рівень підтримки LegacyBestEffort як INFO замість
  WARNING. Раніше кожен успішний прогін на такому сервері завершувався
  кодом 10 (SuccessWithWarnings), а його звіт маршрутизувався в канал
  ALERTS, хоча рівень ОС не впливає на саму операцію. BRAVO_HEALTH
  зберігає WARNING як канонічний власник екологічних метрик (той самий
  принцип уже застосовано до віку оновлень Windows), а рівень
  Unsupported, як і раніше, блокує прогони.
- ROADMAP: задокументовано P3.2a — BRAVO_UPDATE.ps1, ініційоване
  оператором оновлення сервера (поетапне завантаження + SHA-256 +
  гейт config diff + in-place mirror + гейти guard/scheduler/setup +
  журнал оновлень + auto-rollback), заплановано на цей цикл; мовчазне
  авто-оновлення лишається архітектурно забороненим до повного P3.2/P4.
- Редизайн пропущеного відновлення (профілі серверів). Новий ключ
  конфігурації maintenanceSettings.Restore.BootRestoreMode замінює
  RunMissedOnStartup (завантажувач попереджає про застарілий ключ):
  - «None» (default, сервер 24/7): завдання BRAVO_RESTORE_RECOVERY
    більше не реєструється (наявне вимикається інсталятором);
    пропущений слот відновлення підхоплює наступний нічний
    BRAVO_MAINTENANCE (23:55) всередині вікна відновлення — раніше
    його натомість запускав окремий денний тригер Recovery о 21:00.
  - «HoldServices» (робочо-годинний сервер, що вимикається вночі й
    ніколи не бачить вікна відновлення): інсталятор перемикає
    BRAVO/exchangAPI на Automatic (Delayed Start) (нова канонічна
    функція BRAVO.System Set-BRAVOBootRestoreServiceStartType —
    єдине місце в комплекті, що змінює типи запуску служб) і реєструє
    Recovery з одним boot-тригером (затримка 0, без повторень). При
    старті сервера пропущене відновлення виконується ПОЗА вікном,
    поки служби утримуються зупиненими, тож клієнти не можуть увійти
    в застосунок до заміни моделі; fail-open — якщо завдання не
    виконається, відкладений автостарт піднімає служби.
  - Колишнє повторення boot-тригера (15 хв протягом 8 год) видалено:
    на production-сервері BRAVO (2026-08-20) його хвіст продовжував
    будити завдання кожні 15 хвилин ще довго після успішного
    відновлення.
  - Інтеграція quiescence (review після ребейзу): деструктивна фаза
    відновлення моделі (bravocmd) тепер виконується під suppressed-
    маркером володіння — жорстке вбивство посеред відновлення змушує
    Health watchdog підняти CRITICAL-алерт про ручне відновлення
    замість автозапуску служб поверх напіввідновленої моделі (невдача
    suppression скасовує відновлення перед bravocmd, fail-closed;
    маркер повертається в режим автостарту, щойно модель знову
    консистентна). Boot-профіль HoldServices примусово вводить кожну
    увімкнену managed-службу в обсяг stop/marker/restart незалежно
    від гонитви старту з відкладеним автостартом, а знімок служб
    тепер рахує StartPending як запущену в усіх профілях.

## 5.1.0 — 2026-08-20

Стабільний реліз лінії 5.1.0, промотований (лише метадані) з
прийнятого кандидата 5.1.0-rc.4: коміт deploy/stamp `219c55b`
(sourceCommit `d90c3c2`), артефакт BRAVO-Toolkit-5.1.0-rc.4.zip sha256
`a825415c4275b8585c3b8896d655766545edfab2514902889229b80f096ca6b9`,
push CI-прогін 32346213433 SUCCESS (self-test, матриця DataRestore
E2E, PSScriptAnalyzer, parser/BOM/JSON, gitleaks).

Real-server acceptance: повний прогін HOST-11 2026-08-20 (11:18–13:42),
документ-доказ
`docs/BRAVO_DATA_RESTORE_RC4_HOST11_ACCEPTANCE_20260820.md` (гілка
`evidence/219c55b-rc4-host11-acceptance-pass`, коміт `8efb95e`). Усі
сценарії runbook PASS: Setup/Archive/Health, B4+B17 (реальне
відновлення з SFTP-джерела), B15, B16 (включно з бонусним fail-closed
переривання через брак вільного місця), B19 та B20 (детерміновані
rollback за failpoint, включно з cross-component), B21 (чисте
переривання SFTP exit-50 без жодної живої мутації), B22 (конкуренція
operation-lock). Маршрутизація severity сповіщень підтверджена наживо
в обох напрямках: SUCCESS -> GENERAL, WARNING/CRITICAL -> ALERTS.

Ключові зміни з часів stable 5.0.2:

- BRAVO_DATA_RESTORE: production-entrypoint відновлення даних +
  modules/BRAVO.DataRestore (джерело Local/SFTP, InPlace/OutOfPlace,
  move-aside копії `.prerestore_*`, детермінований cross-component
  rollback, код завершення 43 RestoreFailed, інтеграція operation-lock,
  post-restore Health, self-тести та CI E2E-матриця) — див. розділ
  кандидата rc.2 нижче.
- Маршрутизація severity сповіщень (GENERAL/ALERTS) перенесена в лінію
  5.1.0 (розділ rc.3) і розширена на сповіщення DataRestore (розділ
  rc.4, PR #62).

## 5.1.0-rc.4 — 2026-08-20 (candidate, ACCEPTED 2026-08-20 — released as 5.1.0)

Четвертий кандидат релізу лінії 5.1.0. Відкритий тому, що прогін
acceptance HOST-11 для rc.3 виявив, що сповіщення BRAVO_DATA_RESTORE
досі йшли через legacy-єдиний webhook без маршрутизації severity:
звіт про FAILED restore (exit 43) потрапляв у канал GENERAL замість
ALERTS. Не регресія (DataRestore не існує в 5.0.x, а перенесення
PR #39 охоплювало лише Archive/Health/Maintenance), але проєкт вирішив
виправити це зараз, а не документувати як відоме обмеження. Це
функціональна зміна runtime, тож частковий доказ acceptance rc.3
відкидається: **rc.4 вимагає нового повного прогону acceptance
HOST-11** перед будь-якою промоцією в stable.

- Сповіщення DataRestore маршрутизовано через канонічний ланцюжок
  BRAVO.Notifications (PR #62): Resolve-BRAVONotificationRoute
  (рішення send/no-send лишаються на місцях виклику; маршрутизація
  лише обирає канал — рівно два канали: SUCCESS -> GENERAL,
  WARNING/CRITICAL -> ALERTS), Resolve-BRAVONotificationEndpoint
  (канальні цілі Credential Manager з тим самим legacy-webhook
  fallback, що й в інших відправників), чанкування Discord і
  налаштований NotificationRequestTimeoutSeconds. Додано чотири
  регресійні self-тести; Notifications/DiscordMentionsRemainDisabled
  розширено на DataRestore.
## 5.1.0-rc.3 — 2026-08-20 (candidate, NOT accepted)

Третій кандидат релізу лінії 5.1.0. Відкритий тому, що review
ідентичності релізу під час (перерваної) промоції rc.2 у stable
виявив, що кандидату бракує фічі маршрутизації severity сповіщень
(канали GENERAL/ALERTS), наявної в stable 5.0.x: PR #39 історично
потрапив у master напряму, оминувши developer. rc.3 переносить цю
фічу в лінію 5.1.0 через рецензований merge master->developer, разом
із запізнілою синхронізацією метаданих розділів hotfix 5.0.1/5.0.2.
Це функціональна зміна runtime, тож повний PASS acceptance HOST-11,
зафіксований для rc.2 (кандидат 10e9973,
docs/BRAVO_DATA_RESTORE_RC2_HOST11_ACCEPTANCE_20260819_PASS.md),
більше не покриває runtime: **rc.3 вимагає нового прогону acceptance**
перед будь-якою промоцією в stable.

- Перенесено маршрутизацію severity сповіщень (PR #39 + його фікс
  override для 5.0.1, вже наявний у формі developer): маршрутизація
  severity -> канал GENERAL/ALERTS централізована в
  BRAVO.Notifications (Resolve-BRAVONotificationRoute /
  Resolve-BRAVONotificationEndpoint / Send-BRAVONotification),
  канальні цілі Credential Manager (BRAVO_DISCORD_GENERAL_URL /
  BRAVO_DISCORD_ALERTS_URL і пара Slack) з автоматичним fallback на
  legacy-єдиний webhook, ключ конфігурації NotificationRouting,
  відправники Archive/Health/Maintenance перевʼязані через
  канонічний API, компоненти credentials-setup та операторська
  документація.

## 5.1.0-rc.2 — 2026-08-14 (candidate, NOT accepted)

Другий кандидат релізу лінії 5.1.0. На відміну від типового RC, rc.2
несе функціональне доповнення: завершення BRAVO_DATA_RESTORE, яке
проєкт вирішив постачати всередині stable 5.1.0. Через цю
функціональну зміну доказ acceptance 5.1.0-rc.1 більше не покриває
runtime: **rc.2 вимагає нового повного прогону acceptance** (включно з
реальним acceptance відновлення HOST-11) перед будь-якою промоцією в
stable. Цей кандидат ЩЕ НЕ прийнятий. Попередня локальна,
неопублікована промоція stable 5.1.0, зроблена з rc.1 (коміт
`ac07f55`), замінена і не повинна бути запушена, змерджена, тегована
чи релізована; розділ «5.1.0» нижче описує саме ту неопубліковану
промоцію, і stable 5.1.0 буде повторно промотовано з прийнятого rc.2.

- Новий entrypoint `BRAVO_DATA_RESTORE.ps1` (тонка оркестрація над
  новим доменним модулем `modules/BRAVO.DataRestore`): реальне
  відновлення даних компонентів MODEL/BLOG/BRAVOEXCH з перевіреного
  покоління backup у стані COMPLETE — out-of-place за замовчуванням,
  in-place з move-aside і rollback, локальне BackupRoot або джерело
  SFTP, інвентаризаційний режим `-ListGenerations`. Виконує той самий
  ланцюжок guard цілісності runtime перед `Import-Module`, що й інші
  entrypoint-и.
- Вибір покоління та покомпонентна верифікація
  (`Get-BRAVORestoreGenerationManifest`,
  `Get-BRAVOVerifiedGenerationArchive`) перенесені з
  `BRAVO_RESTORE_TEST.ps1` у `modules/BRAVO.ArchiveHelpers` як єдиний
  канонічний селектор/гейт, спільний для drill-відновлення і реального
  відновлення; скрипт drill тепер викликає спільні функції замість
  локальних копій (без зміни поведінки).
- Новий код завершення `43 RestoreFailed` у `modules/BRAVO.ExitCodes`:
  збій самої операції відновлення. Специфічніші причини archive
  зберігають пріоритет (41 IntegrityTestFailed, 42
  HashValidationFailed переважають 43); 43 переважає 50 SftpFailed і
  попередження.
- In-place-відновлення тепер відкочує **весь прогін**, а не лише
  компонент, що впав. Раніше збій на другому чи третьому компоненті
  лишав production у змішаному стані: раніші компоненти вже замінені
  з покоління backup, решта — досі на старих даних — неконсистентний
  набір MODEL/BLOG/BRAVOEXCH. Компоненти, відновлені раніше в тому ж
  прогоні, тепер повертаються у зворотному порядку до стану до
  відновлення й звітуються як `ВІДКОЧЕНО` (`ROLLED_BACK`); невдача
  відкату одного компонента не зупиняє відкат інших і піднімає
  CRITICAL-сповіщення з точною командою ручного відновлення.
  Компонент, чий відкат не завершився, ніколи не лишається у звіті як
  відновлений: він отримує термінальний статус `ПОМИЛКА ВІДКАТУ`
  (`ROLLBACK_FAILED`) із конкретною причиною збою, зберігає свою копію
  `.prerestore_*` у списку для ручного відновлення, а прогін усе одно
  завершується з `43 RestoreFailed`. Жодна копія `.prerestore_*`
  ніколи не видаляється автоматично.
- Self-test розширено, щоб покрити новий entrypoint (guard перед
  import, показ build-id, профіль пріоритету exit-коду, спільне
  володіння селектором відновлення) і, поведінково, саму логіку
  відновлення: захисти шляхів, вибір компонентів, планування цілі
  (відхилення захищеної локації й непорожньої цілі, цілі виявлення
  in-place), preflight вільного місця, пост-екстракційну верифікацію
  та cross-component rollback, включно зі шляхом часткового збою.
- Операторська документація: `OPERATIONS.md` отримує розділ runbook
  для коду завершення `43`, включно з кроками відновлення для
  перерваного посеред виконання restore (вбитий процес, перезавантаження,
  BSOD), коли служби лишаються зупиненими, а жива директорія може бути
  відсутньою; `README.md` документує робочий процес відновлення
  (розділ 6.2) та його інваріанти.

Стабільний production-реліз, промотований з верифікованого кандидата
`5.1.0-rc.1` (прийнятий HEAD `852a0b9`, CI-прогін 31755546128 SUCCESS,
вердикт real-server acceptance PROMOTE). Кандидат пройшов повний
Windows CI-конвеєр і real-server acceptance на Windows PowerShell 5.1,
включно з real-SFTP acceptance BAZA за всіма 10 сценаріями (HOST-11,
2026-08-13 — див. `docs/BAZA_SFTP_ACCEPTANCE.md` розділ 13). Ця
промоція не містить жодних функціональних змін runtime відносно
прийнятого кандидата: вона прибирає prerelease-суфікс, встановлює
канал stable-релізу, оновлює заголовки операторської документації й
регенерує маніфест цілісності runtime. Жодна схема конфігурації, схема
стану, ціль credential, формат archive, default retention, протокол
передачі чи контракт підтримуваної ОС не змінились під час промоції.

## 5.1.0-dev.1 — 2026-08-12

Відкриває наступний цикл розробки поверх стабільної бази 5.0.0
(`master` змерджено в `developer`). Мінорна версія: цей цикл уже несе
нову функціональність (Retention Safety Invariants), а не лише фікси.
Схема конфігурації, схема стану, ціль облікових даних, формат архіву,
протокол передачі та контракт підтримуваних ОС не змінились. Типова
мінімальна кількість збережених верифікованих генерацій дійсно
змінилася (1 -> 2, див. Retention Safety Invariants нижче).

- Автоматичне відновлення (restore recovery) тепер гарантує щоденну
  повторну спробу всередині налаштованого вікна
  `Restore.WindowStart`/`WindowEnd` незалежно від `Maintenance.DailyAt`
  чи перезавантажень сервера. Запланована задача `Recovery` отримує
  другий, щоденний тригер на `Restore.WindowStart` у тому самому
  визначенні задачі (та сама дія `-RunMissedRestoreOnly`, що й у
  наявного тригера на завантаження) — раніше існувала лише повторна
  спроба, запущена завантаженням (15 хв протягом 8 годин), тож сервер,
  що залишався увімкненим з `Maintenance.DailyAt` поза вікном
  відновлення, міг нескінченно пропускати пропущене відновлення.
  Повідомлення в логах про Maintenance.DailyAt поза вікном більше не
  стверджує, що щоденний шлях втрачено, і знижене з `WARNING` до
  `INFO`. Сама задача `Recovery` тепер завжди реєструється
  (`Scheduler.Recovery.Enabled` більше не прив'язана до
  `Restore.RunMissedOnStartup`): щоденний тригер безумовний, а
  `Restore.RunMissedOnStartup` тепер лише керує тим, чи створюється
  додатковий тригер на завантаження — раніше встановлення `false`
  вимикало щоденну страхувальну мережу разом з повторною спробою на
  завантаження.
- Автоматичне відновлення тепер повторно валідує
  `Restore.WindowStart`/`WindowEnd` безпосередньо перед деструктивним
  викликом `bravocmd.exe`, а не лише один раз на початку запуску.
  `$shouldRestore` обчислювався до `Enter-BRAVOMaintenanceOperationLock`
  (до `OperationLockWaitMinutes`, типово 360 хв), зупинки служби та
  архіву перед відновленням — вікно могло закритися під час цього
  очікування, і стара перевірка ніколи не була фінальною
  авторизацією. Два бар'єри (перед входом у послідовність відновлення
  та безпосередньо перед `bravocmd.exe`) викликають ту саму перевірку
  `Test-BRAVORestoreExecutionStillAllowed`; вікно, що закривається між
  ними, тепер відкладає відновлення (чіткий `WARNING`, без виклику
  `bravocmd.exe`, без запису маркера успіху/стану, запланований слот
  залишається придатним для повторної спроби) замість того, щоб
  виконатись поза вікном. `-ForceRestore` не зазнає впливу жодного з
  бар'єрів.
- `Remove-BRAVOOrphanedTemporaryArchiveArtifacts` (очищення осиротілих
  `.work\*.partial*`, введене у 5.0.0) більше не використовує
  `Test-Path` для перевірки існування `.work`. `Test-Path` не може бути
  fail-visible для чистої локальної відмови ACL access-denied на
  наявному каталозі — `.NET Directory.Exists` (яку використовує
  файловий провайдер) навмисно поглинає `UnauthorizedAccessException` і
  повертає `$false`, що невідрізниме від "не існує". Перевірку
  існування тепер згорнуто в той самий виклик `Get-ChildItem`, що вже
  перелічує файли `.partial*`, класифікований за типом винятку:
  `ItemNotFoundException`/`DirectoryNotFoundException` — це безпечний
  пропуск, усе інше (`UnauthorizedAccessException`, `IOException`,
  помилки провайдера/мережі) позначає операцію як невдалу та логує
  `ERROR`.
- Щоденний тригер `Recovery` тепер має `StartWhenAvailable=true` (усі
  інші типи задач зберігають глобальне типове значення `false`): якщо
  тригер пропущено через те, що сервер спав/був офлайн, Task Scheduler
  надолужує його щойно сервер стає доступним, замість очікування
  наступного запланованого моменту. Це безпечно лише завдяки двом
  TOCTOU-бар'єрам вище — пізнє надолуження, що потрапляє поза вікно,
  тепер коректно нічого не робить.
- Retention Safety Invariants: збереження генерацій з урахуванням
  генерацій (generation-aware backup retention) тепер також вимітає
  осиротілі тимчасові артефакти архіву `.work\*.partial*`, залишені
  вбитим процесом, підвищує типову мінімальну кількість збережених
  верифікованих генерацій з 1 до 2 та видає один рядок аудиту retention
  на запуск (кількість оцінених/захищених/видалених).
- Стан виконання служби Windows (`Running`/`Stopped`/`Disabled`/не
  встановлена) більше не може блокувати backup — лише операції, що
  дійсно потребують зупиненої служби (деструктивне відновлення, інші
  деструктивні операції MODEL, ротація відкритого лога застосунку),
  можуть залежати від нього; це тепер задокументований архітектурний
  контракт (`OPERATIONS.md`, "Стан служб не визначає політику backup").
  `Find-BRAVOServiceByCandidates` (використовується виявленням шляху
  інсталяції для `BRAVO_ROOT`, `WEB_ROOT`/`BAZA_WWW`) раніше виключав
  будь-яку службу зі `StartMode=Disabled`, змішуючи "адміністративно
  вимкнено" з "не встановлено": служба BRAVO Web/Apache у стані
  `Disabled` робила backup `BAZA_WWW` (і SFTP, і локальну
  синхронізацію) мовчки нерозв'язним, навіть якщо її каталог
  `DocumentRoot` лишався повністю читабельним на диску — блокування за
  станом служби без жодної реальної помилки файлової системи.
  Виключення `Disabled` видалено; стан служби більше не впливає на
  ідентичність шляху (той самий принцип, який `Resolve-BRAVOEffectiveLimsRoot`
  уже документував для `LIMSRoot`), а збіг у стані `Disabled` тепер
  додає лише діагностичну примітку `[УВАГА: служба має тип запуску
  Disabled]` до причин `BRAVO_ROOT`/`WEB_ROOT` замість провалу
  виявлення. Коли служба BRAVO Web/Apache справді відсутня (не просто
  вимкнена) і не налаштовано перевизначення
  `discoverySettings.Sources.BAZA_WWW`/`.WebRoot`, причина невдачі
  виявлення `BAZA_WWW` тепер явно повідомляє, що службу не вдалося
  знайти (раніше — висяче, незрозуміле "BAZA_WWW не визначено: ") —
  контрольована відмова "джерело невідоме", ніколи не сформульована як
  відмова через політику стану служби. Звичайна генерація backup
  (MODEL/BLOG/BRAVOEXCH, джерело лише `bravo.ini`), backup MODEL до/після
  відновлення та `ArchiveAfterMaintenance` вже й раніше не залежали від
  стану служби; перевірено й підтверджено новим регресійним покриттям.
- Закрито другий, глибший випадок того самого інваріанта: `BRAVO.config`
  викликав `Resolve-BRAVOEffectiveLimsRoot` для `pathSettings.LIMSRoot`
  (типово `""` = AUTO від служби BRAVO) і одразу робив `throw`, коли
  служба була відсутня — ще до того, як `Resolve-BRAVOInstallationDiscovery`
  (MODEL/BLOG/BRAVOEXCH) взагалі запускався. Тест на рівні
  production-завантажувача (що керує реальним `Import-BravoConfiguration`
  + `BRAVO.config`, а не безпосередньо helper-ом Discovery) це
  підтвердив: за відсутньої служби BRAVO, цілком валідного канонічного
  `bravo.ini` та явного `BackupRoot` завантаження конфігурації все одно
  провалювалося лише через перевірку LIMSRoot. Розв'язання
  `LIMSRoot`/`SystemLogRoot` більше не кидає виняток усередині самого
  `BRAVO.config`; тепер кожен споживач сам вирішує свою критичність.
  `BRAVO_ARCHIV` не *вимагає* `LIMSRoot`/`SystemLogRoot` (MODEL/BLOG/
  BRAVOEXCH походять лише з `bravo.ini`, `BackupRoot` має власне
  незалежне явне-або-AUTO розв'язання з власним `Error`/throw) —
  `$rootPath` технічно все ще читається для інформаційного рядка лога та
  як резервний варіант sanity-перевірки free-space-preflight, але ніколи
  не блокує результат backup. `BRAVO_HEALTH` взагалі не читає жодне з
  цих значень — вона вже вимагає лише `BackupRoot`. `BRAVO_MAINTENANCE`
  не зазнає впливу: у неї вже була власна явна, незалежна перевірка
  (`effectiveLimsRoot`/`systemLogRoot`/`backupRootPath` непорожні, інакше
  `exit 30`) одразу після завантаження конфігурації, тож fail-closed
  поведінка Maintenance, коли їй дійсно потрібен корінь інсталяції,
  незмінна — тепер захищена регресійним тестом
  (`ProductionConfig/MaintenanceOwnLimsRootGuardStillBlocks`), щоб її не
  можна було мовчки послабити пізніше. Два пов'язані приховані баги,
  обидва виявлені лише тестуванням реального шляху завантаження
  конфігурації (а не helper-а Discovery ізольовано): невикористовуваний
  параметр `-LimsRoot` у `Resolve-BRAVOInstallationDiscovery` був
  `Mandatory`, тож передача тепер легітимно порожнього `$rootPath` кидала
  помилку прив'язки параметра замість продовження роботи — виправлено
  прибиранням `Mandatory` з параметра, який тіло функції взагалі не
  читає; і free-space-preflight Archive передавав той самий потенційно
  порожній `$rootPath` як `-RootPath` у `Get-BRAVOArchiveFreeSpaceResult`,
  чий власний sanity-виклик `Test-Path` кидає виняток на порожньому
  рядку — виправлено переходом на `$runtimeRoot` (завжди валідний), коли
  `$rootPath` порожній; сама перевірка free-space уже оцінює кожен
  фіксований диск незалежно від `-RootPath`, тож поведінка free-space не
  змінюється.
- Регресійне покриття: реальні тести `Schedule.Service` через COM
  доводять, що задача `Recovery` реєструє тригери на завантаження+
  щоденний, коли `RunMissedOnStartup=true`, лише щоденний (задача
  все одно зареєстрована, не вимкнена), коли `false`, і
  `StartWhenAvailable=true` лише для `Recovery`; поведінковий тест з
  ін'єктованим постачальником часу доводить, що TOCTOU-переперевірка
  блокує автоматичне відновлення після закриття вікна, при цьому
  дозволяючи `-ForceRestore`; структурні тести доводять, що обидва
  бар'єри розташовані саме там, де мають бути, перед деструктивним
  викликом; чотири поведінкові випадки очищення осиротілих файлів
  покривають відсутній `.work` (безпечний випадок), access-denied та
  окремий тип помилки вводу-виводу, плюс структурний тест, що доводить,
  що `Test-Path` більше взагалі не викликається; композитний тест
  доводить, що пошкоджена найновіша генерація backup не може витіснити
  старішу верифіковано-валідну генерацію з набору, захищеного retention.
  Незалежність від стану служби має два рівні покриття, названі
  відповідно до того, що вони реально доводять: `Discovery/BackupSourcesResolveWhenBravo*`
  та `Discovery/BazaWWWResolvesWhenApache*` — це поведінкові тести
  самого `Resolve-BRAVOInstallationDiscovery` (усі три стани служб
  BRAVO/BravoWeb однаково розв'язують `BRAVO_ROOT`/`MODEL`/`BLOG`/
  `BRAVOEXCH`/`BAZA_APP`/`BAZA_WWW`, `BAZA_WWW` — з того самого
  `httpd.conf` у кожному випадку) — попередній раунд цих тестів мав
  назву `Backup/WorksWhenBravoService*`, що вводило в оману, натякаючи
  на покриття виконання там, де насправді було лише покриття
  виявлення; перейменовано. Ще два тести на рівні Discovery окремо
  покривають випадок дійсно відсутньої служби на відміну від
  "вимкненої" (явне перевизначення все одно розв'язує `BAZA_WWW`; без
  перевизначення — контрольована відмова "джерело не знайдено", а не
  повідомлення про відмову за станом служби), і один доводить, що
  `MODEL`/`BLOG`/`BRAVOEXCH` все одно розв'язуються з `bravo.ini`, коли
  служба BRAVO повністю відсутня. Окрім виявлення, три справді
  поведінкові тести (`Backup/ArchiveInvokedWhenBravoService*`) керують
  реальним потоком керування Invoke-BRAVOComponentBackup — його власна
  атомарна оркестрація create/hash/verify/publish виконується без
  заглушок; заглушені лише примітиви архіву/хешу (`New-Archive`,
  `New-SHA512Hash`, `Get-BRAVOFileHash`, `Write-BRAVOFinalHashFile`) —
  від виявленого джерела до опублікованого архіву на диску, по одному
  разу на кожен стан служби BRAVO, підтверджуючи, що архіватор дійсно
  викликається (це доводить лічильник викликів) і що архів дійсно
  існує незалежно від стану служби. Третій рівень (`ProductionConfig/*`)
  іде ще на крок глибше: дев'ять тестів керують реальним
  `Import-BravoConfiguration` над реальним текстом `BRAVO.config`
  (цільова, перевірена regex-підстановка лише конкретних значень
  конфігурації — та сама техніка, яку `Version/AuthoritativeLoader` уже
  застосовував для `LIMSRoot`), з `Get-CimInstance`/`Get-WmiObject`,
  затіненими на глобальному рівні для детермінованого керування
  наявністю служби (єдина надійна точка перехоплення через межу
  модуля — власні функції BRAVO так затінити не можна, кожен модуль
  зберігає власний стан сесії, але сторонні cmdlet-и розв'язуються
  через ланцюжок областей видимості викликача). Ці тести доводять
  наскрізно: BRAVO відсутній + канонічний `bravo.ini` + явний
  `BackupRoot` досягає готового `archiveDefinitions[MODEL].Source`;
  BRAVO відсутній + явні перевизначення джерела працюють взагалі без
  `bravo.ini`; BRAVO відсутній + жодного джерела будь-якого типу —
  fail-closed з причиною "джерело невідоме", ніколи не за станом
  служби; ті самі два контрастні результати для `BAZA_WWW` за
  відсутнього Apache; і Running/Stopped/Disabled лишаються незмінними
  через увесь завантажувач, а не лише через helper Discovery.
  Структурні тести (чітко позначені як такі, не поведінкові) окремо
  доводять, що виклики архіву до/після відновлення та рішення про
  запуск `ArchiveAfterMaintenance` не містять повторної перевірки
  статусу служби; справжній поведінковий тест виклику для останнього
  визнано непрактичним без реструктуризації монолітного верхньорівневого
  потоку `BRAVO_MAINTENANCE.ps1` у викличну функцію суто заради
  тестованості.
- Закрито три пост-фіксні регресії, виявлені під час ревʼю фіксу LIMSRoot
  вище. `BRAVO_DRY_RUN.ps1` безумовно повідомляв `PASS` для
  `LIMSRoot`/`SystemLogRoot` навіть коли значення не було розв'язано
  (`Source -eq 'Error'`), що приховало б справжню проблему готовності
  `BRAVO_MAINTENANCE`/`BRAVO_RESTORE_RECOVERY` за зеленим результатом.
  Нова `Get-BRAVODryRunRootReadinessResults` (чиста, покрита
  unit-тестами) тепер повідомляє: нерозв'язаний `BackupRoot` завжди
  `FAIL` (обов'язковий для `BRAVO_ARCHIV`/`BRAVO_ARCHIV_HEALTH`);
  нерозв'язаний `LIMSRoot`/`SystemLogRoot` — це `WARN`, коли
  `Maintenance`/`Recovery` обидва вимкнені в `schedulerSettings`
  (контекст лише Archive — backup лишається дозволеним), і `FAIL`, коли
  хоча б один увімкнений (вони дійсно потребують кореня, а власний
  загальний вердикт готовності `BRAVO_DRY_RUN.ps1` уже перетворюється на
  "НЕ ГОТОВО" за будь-якого `FAIL`, тож самого цього достатньо, щоб
  явно позначити Maintenance/Recovery як не готові, не торкаючись
  `BRAVO_TASKS_INSTALL.ps1`, чия робота — реєстрація задач, а не
  готовність рантайму).
  По-друге, `[System.IO.Path]::Combine($SystemLogRoot, 'Trace')` (і
  еквівалент для необов'язкових каталогів логів exchangAPI/BravoWeb)
  мовчки повертав *відносний* шлях, коли `$SystemLogRoot` порожній,
  замість того, щоб кинути виняток або повернути порожнє значення —
  подальша write-проба створила б випадковий `.\Trace` у поточному
  каталозі процесу. `Get-BRAVODryRunOptionalComponentPlan` і ціль
  `SystemLog\Trace` тепер обидва захищені перевіркою непорожнього
  `SystemLogRoot`. По-третє, `Test-BRAVOFileSystemWriteAccess` створював
  відсутні цільові каталоги в рамках своєї проби готовності, але ніколи
  їх не видаляв, що суперечило власному задокументованому контракту Dry
  Run "не створює каталоги"; тепер він видаляє створений ним каталог,
  якщо той лишається порожнім після видалення пробного файлу (каталог з
  чужим вмістом, залишеним чимось іншим, ніколи не чіпається). Також
  перейменовано коментар `Get-BRAVODryRunConfiguredServiceState`, який
  усе ще стверджував, що Discovery "навмисно" виключає служби `Disabled`
  — після фіксу вище це вже неправда. Регресійне покриття: `DryRun/
  UnresolvedBackupRootIsAlwaysFail`, `DryRun/
  UnresolvedLimsRootIsWarnWhenMaintenanceRecoveryDisabled`, `DryRun/
  UnresolvedLimsRootIsFailWhenMaintenanceEnabled`, `DryRun/
  UnresolvedLimsRootIsFailWhenRecoveryEnabled`, `DryRun/
  ResolvedRootsAreAlwaysPass` (усі поведінкові, проти виокремленої
  чистої функції); `DryRun/EmptySystemLogRootProducesNoRelativeWriteTargets`
  (поведінковий, доводить, що відносна ціль запису ніколи не
  утворюється) та `Runtime/08-WriteProbeCleansUpEmptyCreatedDirectory`
  (поведінковий, доводить, що проба видаляє створений нею каталог, коли
  підтверджено, що він порожній). Ще два закривають решту прогалин
  покриття, виявлених у тому самому раунді ревʼю:
  `ProductionConfig/BravoAbsentCanonicalAutoDiscoveredIniWorks` керує
  реальним production-завантажувачем з `$env:SystemRoot`, спрямованим
  на fixture-файл `SysWOW64\bravo.ini`, і *без* перевизначення
  `discoverySettings.BravoIniPath`, доводячи, що звичайне канонічне
  автовиявлення працює, а не лише шлях з явним перевизначенням, який
  використовували всі інші тести `ProductionConfig/*` (покриття
  x86/`System32` вимагало б, щоб `BRAVO.config` явно передавав
  `-Is64BitOperatingSystem`, чого він не робить — поза межами без зміни
  production-коду); і `Backup/ArchiveInvokedWhenBravoServiceAbsent`
  розширює поведінковий ланцюжок `Backup/
  ArchiveInvokedWhenBravoService{Running,Stopped,Disabled}`
  (production-завантажувач -> `archiveDefinitions[MODEL].Source` ->
  `Invoke-BRAVOComponentBackup` -> опублікований архів) на випадок
  дійсно відсутньої служби, який перейменований
  `ProductionConfig/BravoAbsentIniSourcesPrepareArchiveDefinition`
  доводив лише до готовності `archiveDefinitions`, а не саме виконання
  backup.
- Синхронізацію/верифікацію BAZA_APP/BAZA_WWW перебудовано навколо
  інкрементного, append-only-обізнаного движка (новий модуль
  `BRAVO.BazaSync`), що замінює порівняння повного дерева
  `synchronize`/`synchronize -preview` на кожному циклі для цього
  конкретного навантаження (>50 ГБ, сотні тисяч файлів, файли ніколи не
  змінюються після надходження, віддалений `-delete` ніколи не
  використовується). Стара вартість вимірювалась *кількістю* операцій
  listing/stat/compare, а не переданими байтами, і саме вона була
  джерелом хибнопозитивних алертів Health для легітимно нових файлів,
  що з'явилися між sync і health-check. Основний інваріант:
  `SYNC -> VERIFY -> HEALTH RESULT`, а не "Health знаходить нові локальні
  файли -> алерт". Кожен цикл синхронізації (`CycleId`) один раз робить
  знімок локального каталогу (`Cutoff`); файли, присутні в цьому знімку,
  належать циклу, файли, що з'явилися після — `NewAfterCutoff`, завжди
  `INFO`, ніколи не алерт Health, незалежно від того, скільки часу минуло
  з завершення циклу. Збережений посегментно (per-component) індекс
  (`%ProgramData%\BRAVO\State\BAZA\<Component>.state.json`, налаштовується
  через `BAZA.StateRoot`; явно *не* Durable Operation Journal, який
  залишається нереалізованим) записує RelativePath/Size/LastWriteTimeUtc/
  UploadedUtc/Verified для кожного вже підтверджено переданого файлу;
  файл з `Verified=true` і незмінним локальним розміром не потребує
  жодних віддалених викликів на наступних циклах (`AlreadyVerified`) —
  `LastWriteTime` завжди лише підказка для оптимізації, ніколи не єдина
  ознака коректності, тож новий файл зі старою міткою часу все одно
  буде виявлений. Записи стану атомарні (тимчасовий файл +
  `[IO.File]::Replace`, за тим самим шаблоном, що й наявний
  `Save-BRAVOVSSOwnershipState`); аварійне завершення посеред завантаження
  залишає файл у стані `Verified=false`, і він повторюється, ніколи не
  позначається успішним мовчки. Зміна розміру вже `Verified`-файлу — це
  порушення append-only-інваріанта (мутація): `BAZA.MutationPolicy =
  "Fail"` (типово) блокує мовчазне повторне завантаження і замість цього
  повідомляє `Status=MUTATION_VIOLATION` з попереднім/поточним розміром
  та міткою часу. Відсутність/пошкодження/невідповідність схеми стану
  ніколи не призводить до мовчазної довіри до старих файлів
  (`Status=STATE_INVALID`) — потрібна повна реконсиляція. Перший запуск
  узгоджує наявне SFTP-дерево через один дорогий Full Audit (повторно
  використовуючи наявний механізм `Get-BAZASFTPComparison`/WinSCP
  `CompareDirectories` через чистий адаптер,
  `ConvertTo-BRAVOBazaFullAuditResult`, замість дублювання), який
  заповнює вже відповідні файли як верифіковані без повторного
  завантаження; Full Audit також періодично перезапускається
  (`BAZA.FullAuditEveryDays`, типово 7, або `-ForceFullAudit`), щоб
  вловити дрейф, який чисто інкрементний план сам по собі не бачить
  (наприклад, раніше верифікований файл, вручну видалений на віддаленій
  стороні, виявляється і повторно ставиться в чергу на завантаження) —
  ніколи не на кожному циклі. Bootstrap/Full Audit — виключна
  відповідальність `BRAVO_ARCHIV` (він завжди запускається першим за
  розкладом); окремий запуск `BRAVO_HEALTH.ps1` без наявного стану
  зупиняється до будь-якого планування/завантаження з контрольованим
  `Status=STATE_NOT_INITIALIZED` і нульовою кількістю викликів передачі
  замість мовчазного повторного завантаження всього (посилено записом
  про глибоке ревʼю нижче). `BRAVO_HEALTH` тепер синхронізує BAZA перед
  оцінкою (`BAZA.SynchronizeBeforeHealth`, типово `true`): якщо
  `BRAVO_ARCHIV` уже отримав `SyncResult` у тому самому запуску, він
  повторно використовується як є (без другої синхронізації —
  `Invoke-BRAVOBazaComponentSyncSession` — це та сама спільна точка
  входу сесії/синхронізації/чекпойнта, яку використовують обидва
  викликачі); окремий запуск Health без свіжого результату сам виконує
  рівно одну синхронізацію перед оцінкою, ніколи не алерт на основі
  застарілого порівняння. Fast Health
  (`Get-BRAVOBazaFastHealthResult`) оцінює лише вже обчислений
  `SyncResult` — без нового віддаленого порівняння — і відрізняє
  звичайні нові дані (`NewAfterCutoff`, лише інформаційно) від
  справді невдалої/незавершеної синхронізації (`Failed`/
  `PendingWithinCutoff` > 0, алерт з деталями циклу/виявлено/
  завантажено/невдало) та незавершеної синхронізації
  (`ERROR`/`STATE_INVALID`, алерт, що повідомляє про незавершену
  синхронізацію, ніколи "не вистачає N файлів"). Невеликий віддалений
  чекпойнт (`/baza_app/.bravo-sync.json`, лише метадані — без облікових
  даних) публікується лише як останній крок успішної синхронізації;
  невдалий/частковий цикл ніколи його не публікує. Конкурентність:
  файлове блокування на компонент (`<StateRoot>\BAZA\<Component>.sync.lock`,
  fail-fast, без циклу повторних спроб) — другий, безумовний бар'єр
  навколо секції читання-модифікації-запису стану, незалежний від
  наявної координації `SkipIfBackupTaskRunning`/`BRAVO_OPERATION.lock`,
  яка вже утримує звичайний запланований окремий запуск Health від
  перетину з `BRAVO_ARCHIV`; справжній конфлікт блокування повертає
  `Status=SKIPPED_CONCURRENT` (Health зважує його щодо свіжості
  останнього успішного циклу — див. запис про глибоке ревʼю нижче),
  тоді як збої інфраструктури блокування (ACL/шлях/введення-виведення) —
  це справжній `ERROR`, ніколи не замаскований під конкурентність. Новий
  блок конфігурації `backupMonitoring.SFTP.BAZA` (`Mode` — типово
  `"IncrementalAppendOnly"`, будь-яке інше значення повністю зберігає
  попередні незмінні шляхи коду `Sync-FolderToSFTP`/
  `Invoke-WinSCPBAZAComparison`; `SynchronizeBeforeHealth`;
  `FastHealthEnabled`; `FullAuditEnabled`; `FullAuditEveryDays`;
  `MutationPolicy`; `StateRoot`) інтерпретується рівно в одному місці
  (`Get-BRAVOBazaSettingsEffective`, `Get-BRAVOBazaSyncModeEffective`,
  `Test-BRAVOBazaIncrementalModeEnabled`, усі в уже спільному модулі
  `BRAVO.ArchiveRuntime`), яке викликають `BRAVO_ARCHIV`, `BRAVO_HEALTH`
  та `BRAVO_DRY_RUN` — закриваючи реальну невідповідність, виявлену під
  час цієї роботи, коли `BRAVO_ARCHIV` уже поважав перевизначення
  `BAZA.StateRoot`, а окрема резервна синхронізація `BRAVO_HEALTH` —
  ні, що змусило б їх писати/читати два різні файли стану для того
  самого компонента, якби це налаштування колись змінили з типового.
  `BRAVO_DRY_RUN.ps1` повідомляє режим BAZA, шлях стану, читабельність
  стану, останній успішний цикл, останній Full Audit та наступний
  запланований Full Audit виключно читанням збереженого стану — він
  ніколи не відкриває SFTP-сесію і не виконує синхронізацію. Це не
  початок Durable Operation Journal — збережений тут стан є вузьким
  індексом, обмеженим лише оптимізацією/надійністю синхронізації BAZA.
- Посилення `BRAVO.BazaSync` для усунення виробничих прогалин після
  незалежного глибокого ревʼю, що закрило кожну знахідку перед
  виведенням у production. (P1) Відсутній стан без авторизації
  bootstrap тепер зупиняється *до* планувальника з
  `Status=STATE_NOT_INITIALIZED` і гарантованим нулем викликів
  завантаження — раніше окремий запуск Health на свіжій інсталяції
  провалювався в план, де кожен локальний файл виглядав новим і міг
  спробувати завантажити повне дерево 50+ ГБ. (P1) Fast Health
  перейшов з чорного списку статусів на білий список успіху: лише
  `Status=COMPLETE` може досягти звичайної здорової оцінки;
  `INCOMPLETE` (наприклад, збій збереження стану *після* того, як усі
  завантаження вже успішні, що раніше провалювалось у "хмарна копія
  актуальна", бо `Failed=0`), `ERROR`, `STATE_INVALID`,
  `STATE_NOT_INITIALIZED`, `MUTATION_VIOLATION` і будь-який
  невідомий/майбутній статус тепер fail visible, ніколи не "відкрито".
  (P1) `Enter-BRAVOBazaSyncLock` тепер класифікує збої: лише справжнє
  порушення спільного доступу (Win32 `ERROR_SHARING_VIOLATION`) — це
  `Busy` → `SKIPPED_CONCURRENT`; access-denied/ACL, збої створення
  каталогу стану, невалідні шляхи та загальні помилки вводу-виводу — це
  `Error` → `Status=ERROR` і проблема Health — раніше кожен виняток
  блокування маскувався як "інший процес синхронізується". (P1)
  Пошкоджений/непідтримуваний за схемою стан тепер дійсно відновлюваний,
  але лише на шляху Archive (`-BootstrapIfNeeded` + `FullAuditProvider`):
  спочатку виконується Full Audit, і лише в разі успіху пошкоджений файл
  поміщається в карантин поруч з канонічним шляхом
  (`<Component>.state.corrupt.<timestamp>.json`), а свіжий стан
  будується виключно з результату аудиту (уже відповідні віддалені
  файли позначаються верифікованими, завантажуються лише файли,
  відсутні на віддаленій стороні); невдалий аудит залишає докази
  пошкодження недоторканими, не довіряє жодним файлам, нічого не
  завантажує і чесно повертає `STATE_INVALID`. Окремий Health зберігає
  попередню безпечну поведінку (`STATE_INVALID`, нуль завантажень,
  алерт, файл недоторканий). (P2) Контракт конфігурації тепер
  примусовий, а не мовчки ігнорується: `BAZA.SynchronizeBeforeHealth =
  $false` або `BAZA.FastHealthEnabled = $false` у поєднанні з `Mode =
  "IncrementalAppendOnly"` відхиляється під час валідації конфігурації
  з практичною помилкою, що вказує на `Mode = "Legacy"` як явний шлях
  до старої поведінки (`BRAVO_DRY_RUN` повідомляє про це як обмежений
  FAIL для секції BAZA, не перериваючи непов'язані перевірки). (P2)
  Віддалений чекпойнт тепер публікується через тимчасове віддалене
  імʼя (завантаження в `.bravo-sync.json.tmp-<guid>`, потім явна
  заміна — див. запис раунду 2 нижче), і його результат більше не
  відкидається: `CheckpointAttempted`/`CheckpointPublished`/
  `CheckpointError` тепер живуть у SyncResult, а збій публікації на
  інакше успішному циклі — це `WARNING` (телеметрія лише на запис для
  оператора — production Health ніколи не читає віддалений чекпойнт
  назад, і документація більше не стверджує, що читає). (P2) Невдалий
  періодичний Full Audit більше не зникає безслідно:
  `FullAuditAttempted`/`FullAuditSucceeded`/`FullAuditError`/
  `LastFullAuditUtc` тепер видно в SyncResult, і синхронізація-успішна-
  але-аудит-невдалий — це щонайменше `WARNING`, ніколи не мовчазне
  "повністю верифіковано". (P2) Застаріла перевірка сумісності імен
  файлів SFTP (ліміти в *байтах* UTF-8 на сегмент шляху — з раунду 2:
  246 для імен файлів, 255 для каталогів) тепер застосовується до
  кандидатів на інкрементне завантаження (O(кандидатів), суто локально,
  без сканування віддаленого дерева, нуль віддалених викликів для
  несумісного файлу): файл пропускається з явним записом
  `IncompatibleFiles`, що називає точний відносний шлях і причину, а
  Health піднімає `CRITICAL` — закриваючи раніше задокументовану
  залишкову прогалину. Посилення `SKIPPED_CONCURRENT`: "інший процес
  активний" більше не є доказом актуальності хмарної копії — Health
  зважує це щодо збереженого `LastSuccessfulSyncUtc` (свіжий протягом
  24 год → `INFO`/відкладено; застарілий або ніколи не успішний →
  `WARNING`), і звичайне повідомлення "хмарна копія актуальна" для
  такого випадку ніколи не формується. ~48 нових поведінкових
  самотестів покривають усе вищезазначене через реальний шлях
  планувальника/синхронізації (без потреби у WinSCP-сесії), включно зі
  структурними гарантіями відсутності видалення (без
  `SynchronizeDirectories`, `RemoveFiles` торкається лише власних
  артефактів чекпойнта движка, кожен `PutFiles` передає `remove=$false`).
- Посилення `BRAVO.BazaSync`, раунд 2 (фінальні знахідки ревʼю перед
  виведенням у production). (P1) Несумісні імена SFTP більше не дають
  успішного циклу: раніше пропущений несумісний кандидат залишав
  `Failed=0`, цикл ставав `COMPLETE`, `LastSuccessfulSyncUtc`
  просувався, і "успішний" віддалений чекпойнт міг бути опублікований,
  хоча дані свідомо не були передані. Такий цикл тепер завершується
  явним `Status=INCOMPATIBLE_NAME`: провенанс успішного циклу
  (`LastCycleId`/`LastSuccessfulSyncUtc`) не просувається, чекпойнт не
  публікується (і бар'єр на рівні сесії, і сама
  `Write-BRAVOBazaRemoteCheckpoint` відмовляють результатам, відмінним
  від `COMPLETE`), Health лишається `CRITICAL` з точними шляхами
  порушників, а сумісні кандидати того самого циклу все одно
  завантажуються і фіксуються в стані нормально (`BRAVO_ARCHIV` уже
  трактує будь-який статус, відмінний від `COMPLETE`, як
  несинхронізований компонент). (P1) Відновлено справжню legacy-семантику
  ResumeSupport: цільове завантаження тепер явно встановлює
  `TransferOptions.ResumeSupport.State = On` (замість покладання на
  типовий поріг розміру WinSCP), а ліміт валідатора імені файлу —
  246 байтів UTF-8 (255 − 9 байтів для суфікса `.filepart`, який WinSCP
  додає під час відновлюваних передач; для каталогів лишається 255) —
  саме та пара, яку legacy-шлях завжди використовував з
  `-resumesupport=on`. Раніше імʼя довжиною 247–255 байтів проходило
  валідацію і провалювалося б посеред передачі; resume support свідомо
  не вимикається, щоб відвоювати ці 9 байтів. (P2) Заміна чекпойнта
  тепер працює після першого циклу: `Session.MoveFile` не може
  портативно перезаписати наявну ціль на SFTP, тож починаючи з другого
  циклу кожна публікація провалювалася б. Тепер потік публікації —
  завантаження у тимчасовий файл, явний `RemoveFiles` наявного
  канонічного чекпойнта (телеметрія у власності движка — ніколи не
  дані), потім перейменування. Це навмисно задокументовано як
  неатомарне: читач може на мить побачити відсутність чекпойнта під час
  заміни, але ніколи частково записаний; фейкова сесія самотестів тепер
  моделює збій rename-target-exists, щоб будь-який код, що покладається
  на перезапис через перейменування, провалювався в тестах, а не в
  production. (P2) Виявлення мутацій тепер відповідає власному
  заявленому контракту: `Verified`-шлях, у якого змінився розмір АБО
  `LastWriteTimeUtc`, — це `MUTATION_VIOLATION` за `MutationPolicy =
  "Fail"` (раніше порівнювався лише розмір, тож append-only файл,
  перезаписаний з тим самим розміром, але новою mtime, мовчки зберігав
  довірений пропуск). Швидкий шлях порівняння рядків зберігає незмінною
  вартість плану для 100 тис. файлів; нерозбірні історичні мітки часу
  fail visible як мутація, а не мовчки довіряються. Це все ще не
  виявлення лише за міткою часу: шлях, відсутній у стані, лишається NEW
  і завантажується незалежно від його мітки часу. 15 нових поведінкових
  самотестів; усі інваріанти раунду 1 (нуль завантажень при
  STATE_NOT_INITIALIZED, реконсиляція пошкодженого стану лише на
  Archive, Busy-vs-Error блокування, білий список успіху Fast Health,
  відсутність повного `CompareDirectories` на звичайних циклах,
  відсутність `-delete`) повторно перевірені наявним набором тестів.
- Посилення `BRAVO.BazaSync`, раунд 3 (незалежне пост-ревʼю перед
  прийняттям у production). (P1) IncrementalAppendOnly більше не може
  мовчки перезаписати вже наявний віддалений файл BAZA: типове значення
  `TransferOptions.OverwriteMode` WinSCP — `Overwrite`, а цільове
  завантаження не мало попередньої перевірки самого віддаленого файлу,
  тож кандидат, ще не `Verified` у локальному стані, чий віддалений
  шлях уже існував (найважливіше — вікно аварії: віддалений `PutFiles`
  успішний → `Save-BRAVOBazaState` провалився → наступний цикл знову
  бачить кандидата), був би повторно завантажений поверх наявного
  незмінного файлу. Кожен кандидат `ToUpload` тепер спочатку отримує
  один цільовий `FileExists`: віддалений файл відсутній → звичайне
  завантаження; віддалений файл присутній з тим самим розміром →
  відновлено без жодного виклику `PutFiles`, зафіксовано `Verified=true`
  і пораховано як `RecoveredRemote` (цикл може бути `COMPLETE`);
  віддалений файл присутній з іншим розміром → явний
  `Status=REMOTE_CONFLICT` з `RelativePath`/`LocalSize`/`RemoteSize` для
  кожного конфлікту, нуль `PutFiles` для цього кандидата, без
  просування провенансу успішного циклу, без публікації чекпойнта,
  Health `CRITICAL` з точним шляхом та обома розмірами. Перезапис
  ніколи не є типовою політикою — будь-яка майбутня підтримка перезапису
  мала б бути окремою, явно названою політикою оператора. Записи
  Verified/TrustedSkip взагалі не отримують віддаленого пошуку, зберігаючи
  профіль вартості 100000-verified-плюс-10-кандидатів (без
  `CompareDirectories`, без `synchronize -preview`, без повного
  сканування дерева). (P2) Результат `RemoveFiles` заміни чекпойнта
  більше не відкидається: WinSCP повідомляє про збої видалення окремих
  файлів у результаті операції без кидання винятку, тож невдале
  видалення тепер дає `CheckpointPublished=false` (WARNING; попередній
  чекпойнт лишається неушкодженим) замість заявлення про успішну
  заміну. (P2) `Update-BRAVOBazaSyncResultNewAfterCutoff` тепер також
  враховує локальну діагностику NewAfterCutoff для циклів
  `INCOMPATIBLE_NAME` та `REMOTE_CONFLICT` (стан зберігається в обох
  випадках). (P2) Коли порушення мутації та несумісні імена (та/або
  віддалені конфлікти) співіснують в одному циклі, Fast Health виводить
  кожну непорожню категорію в тому самому запуску — одна лишається
  основним Status/Message, інші зʼявляються в Info, замість того, щоб
  бути виявленими лише на наступному циклі. 14 нових поведінкових
  самотестів, включно з прийняттям відновлення після аварії
  (`CrashAfterRemoteUploadBeforeStateCommitDoesNotReupload`) і доказами
  обмеження області віддаленого пошуку.
- Посилення `BRAVO.BazaSync`, раунд 4 (незалежне пост-ревʼю взаємодії
  Full Audit × AlreadyRemote). (P1) Вердикт очікування (pending) Full
  Audit поточного циклу тепер перекриває загальне відновлення
  AlreadyRemote за однаковим розміром. Production Full Audit порівнює з
  `-criteria=time,size` і повідомляє і `UploadNew`, і `UploadUpdate`,
  але `ConvertTo-BRAVOBazaFullAuditResult` зводив усе до "вже
  відповідає" і втрачав очікувану дію — тож файл, явно позначений
  аудитом як `UploadUpdate` (той самий розмір, інша mtime на
  віддаленій стороні), проваливсь би через планувальник до
  попередньої перевірки кандидата з раунду 3, збігся б за розміром,
  був би "відновлений" як `AlreadyRemote`/`Verified` і мовчки скасував
  би власну знахідку дрейфу аудиту (та сама вада застосовувалась і до
  bootstrap-заповнення очікуваних-але-однакових-за-розміром віддалених
  файлів). Адаптер тепер зберігає `PendingItems`
  (`RelativePath`/`Action`/`Reason`); цикл синхронізації тримає мапу
  очікування поточного аудиту, і будь-який очікуваний кандидат
  виключається із загального відновлення: віддалений файл відсутній →
  звичайне завантаження + верифікація; віддалений файл присутній →
  явний `Status=AUDIT_DRIFT` з Action/Reason аудиту та локальним/
  віддаленим розмірами, нуль `PutFiles`, ніколи не перезапис, без
  просування провенансу успішного циклу, без чекпойнта, Health
  `CRITICAL` з назвою шляху, дії та обох розмірів. `LastFullAuditUtc`
  все одно просувається на такому циклі (сам аудит успішно завершився
  і знайшов дрейф — свіжість аудиту не є успіхом синхронізації і
  навмисно не змішується з `LastSuccessfulSyncUtc`). Починаючи з раунду
  5 вердикт зберігається по шляху (див. запис раунду 5 нижче), а не
  обмежується лише циклом аудиту; жодних додаткових віддалених
  сканувань не додається. Коли жоден поточний аудит не позначає
  кандидата, відновлення після аварії за однаковим розміром продовжує
  працювати без змін. (P2) `NewAfterCutoff` тепер справді означає
  "після cutoff": належність визначається знімком циклу (легковаговим
  списком `CutoffSnapshotRelativePaths` у SyncResult) замість "відсутній
  у збереженому стані" — кандидати до cutoff, навмисно не збережені в
  стані (несумісні імена, віддалені конфлікти, дрейф аудиту, невдалі/
  очікувані), більше не помилково зараховуються як нові, тоді як файл,
  доданий після знімка з заднім числом у `LastWriteTime`, все одно
  зараховується (мітки часу ніколи не є тестом належності); попереднє
  очікування з раунду 3 відповідно скориговано. (P2) Тепер
  задокументовано припущення про єдиного автора запису: `FileExists →
  PutFiles` не є розподіленою атомарною операцією, а блокування BAZA —
  загальномашинне, тож IncrementalAppendOnly вимагає рівно одного
  автора запису на керований віддалений корінь BAZA; перевірка
  існування цілі додатково повторюється безпосередньо перед
  `PutFiles` (після підготовки віддаленого каталогу), щоб мінімізувати
  вікно TOCTOU, і жодної абсолютної розподіленої гарантії
  відсутності перезапису не заявляється. 13 нових/оновлених
  поведінкових самотестів.
- Посилення `BRAVO.BazaSync`, раунд 5 (фінальне ревʼю прийняття у
  production). (P1) `AUDIT_DRIFT` тепер липкий (sticky) між циклами.
  Раунд 4 тримав мапу очікування аудиту лише в пам'яті для циклу, в
  якому виконувався аудит, тож після циклу `AUDIT_DRIFT` збережений
  стан ніс лише `Verified=false` — наступний звичайний інкрементний
  цикл (без власного аудиту) бачив звичайного неверифікованого
  кандидата, знаходив віддалений шлях наявним з відповідним розміром і
  загально-відновлював його до `Verified=true`, дозволяючи
  `COMPLETE`/здоровий цикл, хоча нічого не змінилося з моменту, коли
  авторитетний аудит повідомив про дрейф (вікно хибно-зеленого стану
  до наступного періодичного аудиту, явно визначене як неприйнятне).
  Результат `AUDIT_DRIFT` тепер зберігає мінімальний блокувальник по
  шляху всередині запису стану файлу (`BlockReason="AuditDrift"`,
  `AuditAction`, `AuditReason`, `AuditDetectedUtc` — початковий час
  виявлення зберігається при повторних зустрічах; збереження/читання
  файлу стану передає додаткові поля запису без змін, тож без
  підвищення версії схеми). Кожна перевірка кандидата на фазі
  завантаження тепер звіряється і з мапою аудиту поточного циклу, і зі
  збереженим блокувальником: заблокований шлях з наявним віддаленим
  файлом лишається `AUDIT_DRIFT` (нуль `PutFiles`, без просування
  провенансу, без чекпойнта, Health `CRITICAL`) на кожному наступному
  звичайному циклі. Блокувальник знімається лише позитивним
  розв'язанням: пізніший Full Audit, що підтверджує відповідність
  шляху, повторно заповнює чистий запис `Verified=true`, або зникнення
  віддаленого файлу з подальшим успішним цільовим
  завантаженням+верифікацією; самого лише збігу розміру ніколи
  недостатньо для зняття блокування — це саме та ознака, яку аудит уже
  довів недостатньою. Bootstrap і реконсиляція пошкодженого стану
  зберігають той самий блокувальник (очікуваний аудитом шлях ніколи не
  лишається відсутнім у стані там, де наступний цикл міг би
  загально-відновити його). Звичайні неверифіковані/очікувані записи не
  несуть блокувальника, тож відновлення після аварії з раунду 3
  (успішне завантаження/невдале збереження стану → `AlreadyRemote` за
  однаковим розміром) зберігається і повторно перевірене. (P2)
  `NewAfterCutoff` тепер розрізняє валідний порожній знімок від
  недоступного: `CutoffSnapshotRelativePaths` — це `$null`, коли жодний
  знімок не було зроблено (лише тоді застосовується legacy-резервний
  варіант зі збереженого стану), і `@()` для справді порожнього
  каталогу на момент cutoff — порожній знімок є авторитетним, тож файл,
  що (повторно) з'являється після нього, зараховується як новий, навіть
  якщо старіший збережений стан усе ще про нього пам'ятає. 12 нових
  поведінкових самотестів.
- Посилення `BRAVO.BazaSync`, раунд 6 (ревʼю прийняття у production
  шляхів збою липкого блокувальника). (P1) Збережений блокувальник
  AuditDrift більше не зникає разом зі своїм локальним шляхом:
  планувальник ітерує лише знімок, тож заблокований запис, чий
  локальний файл зник, ніколи не перевірявся — цикл міг стати
  `COMPLETE`/здоровим і опублікувати чекпойнт, поки авторитетний
  вердикт аудиту лишався нерозв'язаним (зникнення локального файлу — не
  позитивне розв'язання). Кожен цикл тепер додатково сканує вже
  завантажений стан (суто локально, без віддалених викликів) на
  предмет блокувальників AuditDrift, відсутніх у поточному знімку, і
  виводить їх як записи `AUDIT_DRIFT` з `LocalMissing=$true` та точним
  відносним шляхом: цикл лишається не-COMPLETE, провенанс не
  просувається, чекпойнт не публікується, Health лишається `CRITICAL`,
  блокувальник зберігається, і пізніший Full Audit не знімає його
  мовчки лише тому, що джерело зникло (відновлений локальний шлях
  лишається заблокованим, доки не буде дійсно розв'язаний). (P1) Перехід
  довіри Full Audit тепер переживає невдале фінальне збереження стану
  завдяки вузькому write-ahead-маркеру (`AuditReconciliationPending` у
  стані компонента — навмисно не загальнопроєктний Durable Journal).
  Перед аудитом, що змінює довіру, маркер атомарно зберігається; якщо
  це збереження провалюється, аудит взагалі не запускається
  (контрольована помилка). Маркер знімається в пам'яті лише після
  інтеграції результатів аудиту і потрапляє на диск лише з успішним
  фінальним збереженням — тож аварія чи збій збереження між аудитом і
  фінальним збереженням залишає маркер на диску, і раніше небезпечне
  вікно (атомарне збереження зберігало стару довіру `Verified=true`,
  яку аудит щойно відкликав у пам'яті, дозволяючи наступному циклу
  повернути її в здоровий стан через TrustedSkip) тепер fail closed:
  окремий Health повертає `RECONCILIATION_REQUIRED` (CRITICAL, нуль
  завантажень, нуль TrustedSkip старих записів Verified), а наступний
  запуск `BRAVO_ARCHIV` примусово повторно запускає реконсиляцію Full
  Audit, знімаючи маркер лише після власного успішного фінального
  збереження. Звичайні цикли без аудиту ніколи не пишуть маркер, тож
  прості збої збереження стану при завантаженні зберігають свою
  дешеву семантику `INCOMPLETE`, а прийняття відновлення після аварії з
  раунду 3 (`CrashAfterRemoteUploadBeforeStateCommitDoesNotReupload`)
  перемодельоване як звичайний сценарій циклу, який воно завжди й
  описувало, і все ще проходить. 14 нових поведінкових самотестів.
- Фікс першого блокера real-SFTP acceptance (HOST-11, сценарій 1):
  `BRAVO_ARCHIV` аварійно завершувався з exit 90 (`The term 'if' is not
  recognized…`) ще до того, як фаза синхронізації BAZA взагалі
  запускалась. `Invoke-BRAVOBazaIncrementalSync` обчислював тайм-аут
  операції як `[int]( if … )` — усередині звичайних дужок `if`
  парситься як КОМАНДА з назвою "if" (цілком валідно для AST-парсера,
  CI та будь-якого синтаксичного гейта) і провалюється лише в
  runtime з CommandNotFoundException. Набір самотестів навмисно ніколи
  не виконує цю функцію звʼязування (вона відкриває реальну WinSCP-
  сесію; усе, що нижче, тестується через ін'єктовані фейкові сесії),
  тож перше виконання за весь час відбулося на реальному сервері.
  Виправлено на `[int]$( if … )`. Постійний захист для всього
  бандла тепер закриває весь клас проблем:
  `Diagnostics/NoKeywordParsedAsCommand` парсить кожен production-скрипт
  і провалюється на будь-якому `CommandAst`, чиє ім'я команди — це
  ключове слово оператора, яке ніколи не може бути легітимною командою
  (`if`/`elseif`/`else`/`switch`/`while`/`do`/`try`/`catch`/`finally`/`until`;
  `foreach`/`where` навмисно виключені як валідні псевдоніми
  конвеєра) — цей захист упіймав би баг ще на момент коміту.
- Фікс другого дефекту, видимого в тому самому лозі HOST-11 acceptance:
  рядок аудиту retention на запуск друкував буквальні плейсхолдери
  `{0}/{1}/{2}` у своїй першій половині (`Аудит retention: generation
  оцінено={0}; …`) — `-f` звʼязується тісніше за `+`, тож форматувався
  лише другий конкатенований рядок. Конкатенацію взято в дужки; другий
  захист для всього бандла (`Diagnostics/NoHalfFormattedStringConcatenation`)
  тепер провалюється на будь-якому виразі `+`, чий правий операнд — це
  формат `-f`, тоді як ліва сторона все ще містить невідформатовані
  плейсхолдери `{N}`.
- Фікс третього блокера real-SFTP acceptance (HOST-11, сценарій 1,
  повторна спроба): після фіксу if-як-команда фаза BAZA стартувала, але
  зависала нескінченно — голі інтерактивні запрошення `winscp>`
  протікали в консоль оператора, породжені процеси WinSCP сиділи на
  ~0% CPU, а лог зупинявся на заголовку секції синхронізації BAZA.
  Корінна причина: `Invoke-BRAVOBazaIncrementalSync` передавав
  бандловий `$winSCPPath` (`Tools\WinSCP.com`, консольний CLI-стаб,
  який використовують legacy-потоки) напряму в `Session.ExecutablePath`,
  тоді як .NET-збірка WinSCP вимагає `winscp.exe` — зі стабом `.com`
  дочірній процес запускає інтерактивну консоль, і рукостискання сесії
  ніколи не завершується. З'єднання тепер розв'язує ту саму пару
  dll+exe, яку завжди використовував legacy-код
  `Get-BAZASFTPComparison` (`Get-BRAVOWinSCPDotNetComponents`), з
  контрольованим `ERROR` SyncResult, коли сумісної пари не знайдено, а
  `Invoke-BRAVOBazaComponentSyncSession` отримав захист
  defense-in-depth: ExecutablePath, що вказує на `WinSCP.com`, тепер
  швидко провалюється з пояснювальним `ERROR` замість зависання.
  Додано поведінкові + структурні тести
  (`ComStubExecutableFailsFastInsteadOfHanging`,
  `ArchiveWiringResolvesRealWinSCPExeForEngine`).
- Фікс четвертого блокера real-SFTP acceptance (HOST-11, 2026-08-13,
  повторна спроба сценарію 1 після фіксу winscp.exe). Факти запуску:
  архіви MODEL/BLOG/BRAVOEXCH 3/3, генерація COMPLETE, VSS OK,
  завантаження архіву по SFTP OK, .NET-сесія WinSCP досягла реального
  шляху BAZA Full Audit — потім інкрементний `BAZA_APP` завершився
  `ERROR` з `CommandNotFoundException: Get-BAZASFTPComparison`,
  піднятим зсередини `FullAuditProvider`, Health після backup —
  `CRITICAL`, exit 50 `SftpFailed`; сценарій 1 ще НЕ PASS. Корінна
  причина (емпірично відтворена на Windows PowerShell 5.1):
  `.GetNewClosure()` привʼязує scriptblock провайдера до нового
  динамічного модуля — захоплені змінні копіюються, але пошук імені
  команди для приватної (на рівні script-scope, неекспортованої)
  `Get-BAZASFTPComparison` рантайму там не розв'язується, тож провайдер
  провалився на першому ж реальному виклику через межу модуля
  `BRAVO.BazaSync`. Провайдер тепер будується
  `New-BRAVOBazaArchiveFullAuditProvider`, яка захоплює явні посилання
  `Get-Command` FunctionInfo для ОБОХ викликів (`Get-BAZASFTPComparison`
  та `ConvertTo-BRAVOBazaFullAuditResult` — вкладений імпорт модуля
  може бути так само невидимим з динамічного модуля) і викликає їх
  через оператор виклику, а URL/host key/шляхи приймає як явні
  захоплені параметри замість динамічних пошуків у script-scope;
  `Get-BAZASFTPComparison` лишається приватною. Вузька межа обробки
  помилок у движку тепер нормалізує виняток провайдера в структурований
  збій аудиту (`Success=$false`, точна причина в `FullAuditError`)
  замість загальної помилки сесії; порядок write-ahead
  `AuditReconciliationPending` не змінився, тож невдалий запуск
  HOST-11 коректно залишив маркер fail-closed на диску, і наступний
  запуск Archive примусово реконсилює. Нові поведінкові тести:
  production-провайдер створюється всередині модуля з приватним
  фейковим порівнянням і виконується через межу модуля
  (`FullAuditProviderCrossesModuleBoundary`), тіло замикання захищене
  від повернення до голих приватних пошуків команд, а ланцюжок
  відновлення маркера очікування повторно перевірений наскрізно з
  межею production-провайдера
  (`PendingMarkerRecoveryWorksWithProductionProviderBoundary`).
- Фікс п'ятої знахідки real-SFTP acceptance (HOST-11, 2026-08-13):
  окрема резервна синхронізація BAZA в `BRAVO.Health.Runtime` передавала
  сирий бандловий `$winSCPPath` (`Tools\WinSCP.com`) у `-WinSCPExecutablePath`
  движка — той самий дефект, що й блокер acceptance #3, у другому місці
  з'єднання. Зазвичай він ніколи не виконується (Health повторно
  використовує SyncResult, наданий Archive), і проявився лише тоді,
  коли збій автентифікації SFTP змусив Archive пропустити фазу BAZA,
  спрямувавши Health після backup на резервний шлях — де захист
  defense-in-depth з раунду 3 упіймав стаб `.com` у production і швидко
  провалився з точним повідомленням про усунення замість зависання.
  З'єднання Health тепер розв'язує ту саму пару dll+exe через
  `Get-BRAVOWinSCPDotNetComponents` (контрольований `ERROR` SyncResult,
  коли сумісної пари не існує), дзеркалюючи фікс Archive. Новий
  структурний тест для з'єднання гілки Health плюс захист для всього
  бандла (`Diagnostics/NoRawWinSCPComPathPassedToEngine`), що забороняє
  передавати сирий `$winSCPPath` у `-WinSCPExecutablePath` будь-де — той
  самий дефект з'явився у двох незалежних місцях виклику, тож клас
  тепер закритий для всього бандла.
- Уніфіковано консольний прогрес для багатопідкрокових стадій у
  `BRAVO_ARCHIV` (рефакторинг лише UI — семантика backup/VSS/SFTP/
  BAZA/retention не змінилася). Нові канонічні helper-и в
  `BRAVO.Console` (`Format-BRAVOSubstepPhase`, `Format-BRAVOElapsedText`,
  `Format-BRAVORunningDetail`) замінюють спеціальні рядки фази/минулого
  часу, розкидані по рантайму. Завантаження архіву на SFTP тепер показує
  підкроки на рівні компонента (`Завантаження MODEL на SFTP (1 з 3)` з
  уже відомим розміром локального файлу як деталлю) замість однієї
  загальної фази — `mdz`+`sha512` компонента є одним видимим підкроком,
  а маніфест — окремою короткою фазою, тож видимий оператору лічильник
  лишається `(1 з 3)`, а не `(1 з 7)`; копіювання NAS/SMB отримало ті
  самі фази на рівні компонента; фаза SHA512 несе свою позицію
  компонента. Формулювання рядка виконання уніфіковано до
  `Виконується 7 сек.` / `Виконується 1 хв. 24 сек.` (змішаний варіант
  `Виконується, минуло …` прибрано всюди) у циклах моніторингу 7-Zip,
  Robocopy, завантаження WinSCP та legacy-синхронізації.
  Задокументовано в `docs/MANUAL_RUN_CONSOLE_UX.md`; 6 нових самотестів
  покривають формати helper-ів і з'єднання компонент-а-не-файлів.
- Maintenance більше не видає хибний `WARNING`, коли `range_id_log.json`
  перевіряється за кілька секунд після того, як сам цей запуск запустив
  службу BRAVO (спостережено на прийомному запуску HOST-11 одразу
  після повного відновлення моделі: служба запущена о 00:09:24,
  попередження о 00:09:26, файл знову присутній через кілька хвилин —
  служба створює файл асинхронно після запуску). Крок `[8/8]` (range-ID)
  тепер чекає на файл з обмеженою кількістю повторних спроб (до 30 с,
  інтервал 5 с, цикл з обмеженим дедлайном) — але ЛИШЕ коли файл
  відсутній І службу BRAVO запустив саме цей запуск; звичайний запуск з
  наявним файлом не отримує жодної додаткової затримки, а запуск, що
  ніколи не торкався служби, зберігає негайне попередження, як і
  раніше. Проміжні стани логуються на рівні `INFO`; якщо файл так і не
  з'явився, рівно один `WARNING` пояснює тайм-аут очікування запуску
  (`Файл контролю діапазонів ID не з'явився протягом 30 сек. після
  запуску BRAVO`) замість загального "не знайдено". Підсумковий рядок
  запуску також переформульовано — `Контроль діапазонів ID: УВІМКНЕНО;
  поріг >80%; файл: …` — бо старе `понад 80% у …` читалося так, ніби
  використання вже перевищило поріг, тоді як воно лише описувало поріг
  моніторингу. Оцінка порогу, формат `range_id_log.json`, планування
  відновлення та семантика лише-WARN-серйозності не змінилися. Нові
  поведінкові самотести покривають шляхи без затримки/із запізнілим
  файлом/тайм-аутом плюс структурні захисти (єдиний фінальний
  `WARNING`, очікування, обумовлене прапорцем запуску служби, відсутність
  резервних шляхів). `TimeoutSeconds` — справжня верхня межа: кожен sleep
  обмежується залишковим бюджетом (`min(interval, remaining)`), тож
  цикл ніколи не може перевищити дедлайн на повний додатковий інтервал
  — семантика дедлайну регресійно протестована детерміновано з фейковим
  годинником (`Timeout=13/Interval=5` має спати рівно `5,5,3`).

## 5.0.2 — 2026-08-19

Стабільний hotfix-реліз, промотований з верифікованого кандидата
`5.0.2-rc.1` (RELEASE_POLICY.md §12; прийнятий HEAD `26de54e`, прогін
CI 32228324024 SUCCESS — self-test, PSScriptAnalyzer, parser/BOM/JSON,
gitleaks усі зелені). Жодних функціональних змін рантайму відносно
прийнятого кандидата: ця промоція прибирає суфікс prerelease, встановлює
стабільний release channel, оновлює заголовки операторської документації
та регенерує маніфест цілісності рантайму.

Real-server acceptance (§12.1) на первісно постраждалому production-
сервері (єдиний Fixed-диск, 2026-08-19): `BRAVO_DRY_RUN.ps1`, включно з
`-TestAccess`, завершився з 58 PASS / 0 WARN / 0 FAIL, і повний запуск
`BRAVO_ARCHIV.ps1` завершився успішно — нова діагностика дисків
залогувала точно той профіль, що раніше призводив до аварії (один
Fixed-диск C:, 177.45 ГБ вільно), free-space-preflight пройшов без
жодного винятку, генерація `20260819_121141` досягла COMPLETE (3 з 3
архівів з верифікованими SHA512-sidecar-файлами), 7 з 7 файлів
завантажено на SFTP, BAZA_APP повністю синхронізована, health-check
повідомив, що всі backup актуальні. Той самий сервер узагалі не
створював backup на 5.0.x до цього фіксу.

Hotfix-кандидат (RELEASE_POLICY.md §12) для production-інциденту,
спостереженого 2026-08-19: на будь-якому сервері з рівно ОДНИМ локальним
Fixed-диском free-space-preflight Archive провалювався на кожному
запуску з "The property 'Count' cannot be found on this object" і
блокував увесь нічний цикл архівування з exit 40 -- хибнопозитивне
блокування без реальної нестачі місця (звітний сервер мав 177 ГБ
вільно проти порогу в 20 ГБ). Постраждалі релізи: 5.0.0, 5.0.0-rc.1 та
5.0.1 -- кожне розгортання лінії 5.0.x на сервері з одним диском узагалі
не створювало backup.

- Виправлено `Get-BRAVOArchiveFreeSpaceResult` у
  `modules/BRAVO.Archive/BRAVO.Archive.Runtime.ps1`: список дисків
  будувався як `$localDrives = if (...) { @(...) } else { @(...) }`; у
  Windows PowerShell 5.1 блок if/else, використаний як вираз, розгортає
  результат з одним елементом назад у скаляр при виході -- незважаючи
  на власний `@()` кожної гілки -- і подальший `$localDrives.Count`
  кидає `PropertyNotFoundException` під `Set-StrictMode -Version 2.0`
  (яку `BRAVO_CONFIG_LOADER.ps1` застосовує на кожному production-
  запуску). Фікс обгортає весь вираз if/else в один зовнішній `@()`
  — єдину форму, що надійно зберігає масивність для 0/1/N елементів.
  Відтворено детерміновано до фіксу і повторно перевірено після.
- Додано безумовне діагностичне логування на початку секції
  free-space: кожен виявлений диск (усі значення `DriveType`, не лише
  Fixed) тепер логується з типом/готовністю/форматом/вільним/загальним
  об'ємом ще до запуску самої перевірки, тож будь-який майбутній збій
  залишає в лозі точно те, що бачила система, а не лише повідомлення
  про виняток.
- Додано регресійний самотест
  `Archive/FreeSpaceSingleFixedDriveSurvivesStrictMode`, який викликає
  реальну функцію з рівно одним ін'єктованим Fixed-диском під явним
  `Set-StrictMode -Version 2.0` -- наявний раніше тест з одним диском не
  міг це виявити, бо оснастка самотестів інакше не запускається на
  production-рівні StrictMode.

Взято cherry-pick з верифікованого фіксу `developer` (`274b514`, прогін
CI зелений). Жодних інших функціональних змін відносно 5.0.1.

## 5.0.1 — 2026-08-18

Стабільний hotfix-реліз, промотований з верифікованого кандидата
`5.0.1-rc.1` (RELEASE_POLICY.md §12; прийнятий HEAD `69bf6ff`, прогін
CI 32115265892 SUCCESS — self-test, PSScriptAnalyzer, parser/BOM/JSON,
gitleaks усі зелені). Жодних функціональних змін рантайму відносно
прийнятого кандидата: ця промоція прибирає суфікс prerelease,
встановлює стабільний release channel, оновлює заголовки операторської
документації та регенерує маніфест цілісності рантайму.

Докази валідації для базового фіксу: `BRAVO_SELF_TEST.ps1` PASSED
(763 перевірки, 0 FAIL) і локально, і в CI; підтверджено, що нове
регресійне покриття дійсно вловлює первісний дефект — тимчасовим
повторним внесенням його (сирий `$SlackMode` замість ефективного
`$script:SlackMode` в одному з двох преflight-гейтів webhook) і
спостереженням очікуваного, конкретного збою самотесту, з подальшим
відкатом. `BRAVO_DRY_RUN.ps1 -TestAccess` підтвердив реальний доступ
запис/читання/видалення до всіх production-шляхів архіву/логів
(RuntimeRoot, BackupRoot, SystemLogRoot, MODEL/BLOG/BRAVOEXCH +
`.work`, ProgramData lock/state); знахідки щодо SFTP і стану
планувальника в тому запуску відображають виконання поза
production-контекстом облікового запису задачі `SYSTEM` і не є доказом
регресії в цьому фіксі. `BRAVO_RESTORE_TEST.ps1` не зміг завершитися в
середовищі валідації (на цьому хості не було доступного маніфесту
генерації `COMPLETE` — його спеціальні локальні backup не були
створені повним циклом `BRAVO_ARCHIV.ps1`); цей фікс не торкається
логіки відновлення, але цілісність відновлення для цього циклу
лишається інакше неперевіреною поза статичним/поведінковим покриттям
self-test і має бути підтверджена на реальному сервері згідно з
RELEASE_POLICY.md §9, якщо це вже не покрито прийняттям попереднього
циклу.

Цей hotfix усуває регресію доставки сповіщень, внесену маршрутизацією
webhook на основі серйозності GENERAL/ALERTS у 5.0.0.

- Виправлено `-EnableAllSlack`/`-DisableAllSlack` у
  `BRAVO_MAINTENANCE.ps1`: ефективне перевизначення режиму сповіщень
  застосовувалося до `$script:SlackMode` вже після того, як preflight
  маршрутів webhook GENERAL/ALERTS розв'язав (і провалідував) лише
  маршрути, досяжні за режимом до перевизначення. Коли `NotificationMode`
  у `BRAVO.config` було встановлено як `none` або `errors_only`,
  `-EnableAllSlack` мовчки ставав no-op: кожна спроба сповіщення шукала
  маршрут, який preflight ніколи не розв'язував, отримувала `$null`
  URL webhook і мовчки провалювалася в навколишньому `try/catch`.
  Ефективний режим тепер обчислюється один раз, одразу після сирого
  налаштованого значення, і послідовно використовується і розв'язанням/
  валідацією preflight, і всіма відправниками рантайму.
- Видалено мертвий, дубльований блок розв'язання webhook-сповіщень,
  залишений у `modules/BRAVO.Archive/BRAVO.Archive.Runtime.ps1` після
  міграції 5.0.0 на централізований конвеєр доставки
  `BRAVO.Notifications` — жоден відправник не читав його результат; він
  лише виконував зайвий пошук у Credential Manager на кожному запуску
  Archive.
- Додано `.claude` до шаблону винятків runtime-manifest/guard
  (`ci\Update-BRAVORuntimeManifest.ps1`, `BRAVO_RUNTIME_GUARD.ps1`), за
  зразком наявних винятків `.git`/`.vscode`/`local-backups` — оснастка
  сесії AI-асистента, не частина поставленого рантайму.

## 5.0.0 — 2026-08-11

Стабільний продакшн-реліз, промотований з верифікованого кандидата
5.0.0-rc.1. Кандидат пройшов повний Windows CI pipeline і перевірки на
реальному сервері на Windows Server 2022 / Windows PowerShell 5.1: генерацію
архіву та валідацію 7-Zip, публікацію SHA512, вивантаження по SFTP,
перевірку стану (health-check), обслуговування (maintenance) та сповіщення.
Під час промоції не змінювались ані схема конфігурації, ані схема стану,
ані ціль облікових даних, ані формат архіву, ані типове значення retention,
ані протокол передачі, ані контракт підтримуваних ОС.

- Archive тепер виконує ту саму преперевірку вільного місця на фіксованих
  дисках, що й Maintenance, перш ніж очищення, локальна синхронізація, VSS
  або генерація архіву зможуть змінити стан. Використовує
  `Limits.MinimumFreeSpaceGB` і `Limits.ExcludedDrives`, звітує по кожному
  перевіреному диску, зупиняється з канонічним кодом виходу локального
  архіву `40` і рендерить звичайний фінальний підсумок про невдачу замість
  завершення без результату для оператора.
- Невдала преперевірка вільного місця в Archive тепер надсилає одне
  негайне `CRITICAL`-сповіщення в Discord/Slack у режимі `errors_only` або
  `all`. Повідомлення вказує уражений диск, вільне/загальне місце,
  налаштований поріг, необхідну дію, шлях до журналу та код виходу.
  `NotificationMode=none` і `-NoSlack` залишаються визначальними; помилка
  вебхука логується з захищеними секретами і ніколи не замінює основний
  код виходу.
- Стан володіння VSS і маніфести генерацій тепер записуються через
  тимчасові файли й атомарно замінюються сумісними з Windows PowerShell
  5.1/.NET Framework легальними шляхами резервних копій. Невдала заміна
  зберігає попередній валідний стан/маніфест і очищає тимчасові файли
  резервних копій.
- Публікація архіву тепер fail-closed, якщо не вдається записати фінальний
  сайдкар `.sha512`. Вже перенесений архів і будь-який частковий сайдкар
  відкочуються, опубліковані шляхи/поля хешу очищаються, а збій
  класифікується як `PUBLISH`/exit `40`, а не вводить в оману як помилка
  валідації хешу.
- Фіналізація генерації тепер відбувається до обчислення коду виходу та
  підсумку для оператора. Неможливість зберегти фінальний стан
  передачі/health позначає прогін як невдалий. Об'єкти результату також
  несуть стабільні поля збою, скалярні лічильники успіху StrictMode-safe,
  а шляхи знімків ініціалізуються по компонентах, щоб застарілі значення
  не просочувалися у виключну (exception) гілку.
- Завершення Maintenance через нестачу диска тепер рендерить стандартний
  фінальний підсумок, використовує обчислений код виходу BRAVO, поважає
  `-NoPause` і записує унікальні імена журналів секунда-та-PID. Типовий
  запланований день реставрації тепер явно неділя (`7`).
- Вузько необхідний допуск `ExecutionPolicy Bypass` для згенерованих
  ручних launcher'ів задокументовано й обмежено `BRAVO_SETUP.ps1`; усі
  інші перевірки заборонених патернів залишаються блокуючими.
- `modules/BRAVO.Notifications/BRAVO.Notifications.psd1` тепер містить
  необхідний за політикою репозиторію UTF-8 BOM. Чистий чекаут у GitHub
  Actions раніше провалював і явний BOM-гейт, і self-test на Windows
  PowerShell 5.1, хоча локальні перевірки парсера й runtime на
  розробницькому хості проходили.
- Додано регресійне покриття для політики вільного місця та сповіщень,
  порядку преперевірок, атомарної заміни стану, невдалої публікації
  SHA512, фіналізації маніфесту, мапінгу стадій збою, обробки результату
  під StrictMode, ранніх підсумків/іменування журналів/типового розкладу
  Maintenance, а також політики launcher'ів. `RUNTIME_MANIFEST.json`
  перегенеровано з фінальних файлів RC.

## 5.0.0-dev.19 — 2026-08-11

Мінімальний реліз спостережуваності/коректності, за результатами двох
реальних acceptance-прогонів HOST-11 для 5.0.0-dev.18, з раундом ревʼю,
застосованим перед релізом, який замінив початковий, усе ще незалежний
дизайн класифікації статусу на такий, що споживає фактичний обчислений
код виходу BRAVO (див. перші два пункти нижче). Чотири точкові фікси —
не змінено семантику backup, restore, VSS, SHA512, retention, MANIFESTS,
transfer, маршрутизації сповіщень, `NotificationMode`, планувальника чи
числових кодів виходу; семантика "лише попередження" для відсутнього
файлу Range ID незмінна.

- Фінальний людиночитний статус Maintenance (журнальний рядок
  `=== СТАТУС: ... ===`, поле "Статус" у консольному `РЕЗУЛЬТАТ` і
  сповіщення Discord/Slack у гілці успіху/попереджень) тепер походить
  з ТОГО САМОГО обчисленого коду виходу BRAVO, з яким процес фактично
  завершується, — а не з незалежної повторної перевірки
  `$script:criticalErrorOccurred`/`$script:BRAVOWarningCount`.
  `Get-BRAVOMaintenanceResolvedExitCode` — єдине місце, де живе політика
  пріоритетів (critical > warnings > success, 40/41/60 через
  `Resolve-BRAVOExitCode`); `Get-BRAVOMaintenanceFinalStatus
  -ExitCode <resolved code>` — чиста функція, що класифікує це число
  через `Get-BRAVOExitCodeName` (`Success`/`SuccessWithWarnings`/
  будь-що інше) у текст/колір — вона більше не перевіряє ці два прапори
  самостійно. Обчислення коду виходу також перенесено раніше: тепер
  воно виконується одразу після закриття зовнішнього try/catch (усі
  бізнес-операції та fail-safe-обробка, включно з установленням
  прапора critical у самому catch, вже завершені) і до запису
  журнального рядка `=== СТАТУС ===`, а не після нього, як у першому
  варіанті цього фіксу, — тож журнал більше не може прочитати значення,
  обчислене з іншого, раннішого знімку, ніж фактичний код виходу
  процесу. Сповіщення `Send-FinalReport` виконується ще раніше
  (всередині try, до його catch), тож воно бере власний знімок через
  той самий канонічний resolver; якщо пізніше необроблений виняток
  змінює результат, саме реальний, пізніше обчислений
  `$script:maintenanceRuntimeExitCode` — а не це сповіщення — визначає
  код виходу процесу, точно як раніше. Реальний прогін із відсутнім
  журналом Range ID (існуючий шлях `Test-RangeIdUsage` лише з
  `WARNING` — незмінний) обчислив код виходу 10
  (`SuccessWithWarnings`), але журнал/консоль/сповіщення казали
  `УСПІШНО` без жодної згадки про попередження; тепер вони кажуть
  `УСПІШНО З
  ПОПЕРЕДЖЕННЯМИ` (консоль раніше казала `ЧАСТКОВО` для цього ж
  стану). `ПОМИЛКА` (будь-який з 40/41/60 або будь-який інший код
  не-успіху/не-попередження) і простий `УСПІШНО` незмінні.
- Сповіщення про попередження більше не поєднує іконку ✅ з "Дій не
  потрібно" — класифікація серйозності в `New-MaintenanceNotificationMessage`
  тепер перевіряє свій канонічний маркер `:warning:` раніше за збіг
  тексту `Title` з "УСПІШ" (раніше текстовий збіг завжди перемагав,
  тож `Title` з відтінком попередження та явним емодзі `:warning:`
  все одно класифікувався як SUCCESS). Відрендерене сповіщення для
  попереджень тепер показує `:warning: BRAVO MAINTENANCE — ПОТРІБНА ДІЯ` /
  "Потрібна дія: перевірити журнал BRAVO_MAINTENANCE." — наявне в
  репозиторії формулювання для серйозності "попередження" (ті самі два
  фіксовані рядки, які вже видає інша точка виклику з `:warning:`-емодзі,
  `Send-InactiveServiceWarning`), а не буквальний текст `Title`. Простий
  успіх не постраждав (як і раніше `:white_check_mark:` / "Дій не
  потрібно"); маршрутизація, `NotificationMode`, `allowed_mentions`,
  таймаут і механіка доставки незмінні.
- Голі роздільники `"==="` у runtime-журналі Maintenance — власна,
  окрема реалізація `Write-Log`/`Write-BRAVOMaintenanceLogFile`
  Maintenance, не спільна з фіксом Archive у dev.18 — більше не пишуть
  запис у журнал. Корінна причина: `Write-BRAVOMaintenanceLogFile
  -Entry ("=" * $SeparatorLength)` будував буквальний 100-символьний
  рядок `====...====` без жодної діагностичної цінності, завжди
  безпосередньо поруч зі справжнім викликом `"=== HEADING ==="`, який
  вже логує ту саму мить повним текстом. Застосовано уніфіковано до
  кожної точки виклику голого `"==="`, включно з банерами
  початку/кінця — той самий виклик, той самий аргумент `"==="`, без
  окремого шляху коду "лише для банера" в джерелі. Змістовні записи
  `=== HEADING ===` (ДЖЕРЕЛА ЖУРНАЛІВ, ПЕРЕВІРКА ВІЛЬНОГО МІСЦЯ,
  ЗУПИНКА СЛУЖБ, ПЕРЕВІРКА РОЗМІРІВ .MD ФАЙЛІВ, РЕСТАВРАЦІЯ МОДЕЛІ,
  ОБРОБКА TRACE-ФАЙЛІВ, ОБРОБКА ЛОГІВ EXCHANGAPI, ВІДНОВЛЕННЯ
  ПОЧАТКОВОГО СТАНУ СЛУЖБ, ОЧИСТКА СТАРИХ ДАНИХ, ВІДПРАВКА ПОВІДОМЛЕННЯ
  ПРО ПОДІЮ, і обидва банерні заголовки) цілком незмінні.
- Діагностичний журнальний рядок VSS в Archive ("Узгодженість архівів:
  ...") тепер фактично коректний. Раніше він казав "окремий
  VSS-знімок для кожного компонента", тоді як runtime завжди створював
  рівно один VSS Snapshot Set на генерацію (`New-BRAVOVSSSnapshotSet`),
  спільний для кожного увімкненого компонента (MODEL/BLOG/BRAVOEXCH) —
  ту саму термінологію вже використовує `BRAVO_DRY_RUN.ps1`. Це було
  позначено як відома, свідомо відкладена проблема в записі changelog
  для dev.18 вище; тут вона виправлена. Лише текст — створення/очищення
  VSS, `SnapshotContext`, `SnapshotSetId`, виявлення томів, час життя
  знімку та семантика генерації незмінні.
- Заголовок `=== СТВОРЕННЯ ХЕШУ <компонент> ===` в Archive тепер
  друкується безпосередньо перед першою дією генерації хешу
  (`New-SHA512Hash`), всередині самого `Invoke-BRAVOComponentBackup`,
  а не в `Main` після того, як увесь бекап компонента (створення +
  хеш + перевірка + публікація) вже завершився. Журнал реального
  прогону показував, що заголовок зʼявляється після роботи, яку він
  описує. Єдина точка виклику (`Invoke-BRAVOComponentBackup`, всередині
  циклу `foreach ($archive in $readyArchives)`) означає, що фікс
  застосовується уніфіковано до кожного увімкненого компонента без
  дублювання на компонент. Перенесення заголовка заразом виправляє й
  атрибуцію компонента журналу: `Resolve-BRAVOLogComponentFromHeader`/
  `Set-BRAVOLogComponent` тепер
  перемикають `$script:BRAVOLogComponent` на `HASH` до, а не після
  роботи з хешем. Обчислення SHA512, ім'я/кодування сайдкара,
  перевірка цілісності, публікація архіву, правила generation-COMPLETE
  та порядок передачі незмінні.
- Тести: 20 нових перевірок — `Maintenance/Exit0RendersSuccess` /
  `Exit10RendersSuccessWithWarnings` / `Exit40RendersFailure` /
  `Exit41RendersFailure` / `Exit60RendersFailure` (функціональні
  виклики реального, ізольованого `Get-BRAVOMaintenanceFinalStatus
  -ExitCode`, по одному на кожен код, який Maintenance фактично може
  видати); `Maintenance/FinalStatusConsumesResolvedExitCode` (AST-доказ,
  що тіло `Get-BRAVOMaintenanceFinalStatus` ніколи не звертається до
  `$script:criticalErrorOccurred`/`$script:BRAVOWarningCount`,
  `Get-BRAVOMaintenanceResolvedExitCode` дійсно викликає
  `Resolve-BRAVOExitCode`, а присвоєння LOG/console у джерелі
  відбуваються ПІСЛЯ єдиного присвоєння
  `$script:maintenanceRuntimeExitCode` — реальний потік даних, а не
  просто сусідній текст); `Maintenance/FinalStatusDoesNotCallIndependentWarningPolicy`
  (буквальний рядок `УСПІШНО З ПОПЕРЕДЖЕННЯМИ` існує в джерелі рівно
  один раз, а хелпер викликається рівно з трьох точок-споживачів);
  `Maintenance/WarningsNotificationUsesWarningMarkerNotSuccess` /
  `PureSuccessNotificationUnaffectedBySeverityReorder` (реальні,
  ізольовані виклики `New-MaintenanceNotificationMessage`, що
  підтверджують фікс узгодженості ✅/⚠️ + тексту операції/дії, і що він
  не змінює рендер простого успіху); `Maintenance/RangeIdMissingRemainsWarningOnly`
  (гілка відсутнього файлу в `Test-RangeIdUsage` незмінна: один
  `Test-Path`, жодного `New-Item`, рівень `WARNING`);
  `Maintenance/SectionSeparatorsDoNotEmitBareLogRecords` /
  `SectionHeadingsRemainLogged` / `RuntimeLogHasNoRedundantSeparatorOnlySections`
  (структурний доказ гілки голого роздільника плюс реальний
  функціональний прогін через власний `Write-Log` Maintenance у
  тимчасовий файл); `Archive/VssDiagnosticDescribesSingleGenerationSnapshotSet`
  / `VssDiagnosticDoesNotClaimPerComponentSnapshots` /
  `VssBehaviorCodeUnchangedByDiagnosticFix` (AST-доказ кількості
  викликів, що `New-BRAVOVSSSnapshotSet`/`Remove-BRAVOVSSSnapshotSet`
  незмінні); `Archive/HashHeadingPrecedesHashWork` /
  `HashHeadingPrecedesHashWorkForAllEnabledComponents` /
  `HashLogsUseHashComponentAfterHeading` /
  `HashBusinessCallsRemainUnchanged` (AST-доказ порядку джерела плюс
  реальний функціональний прогін, що підтверджує тег компонента HASH).
  Два наявні тести оновлено на місці: `Maintenance/FinalSummarySuccess`
  (dev.14, стверджував тепер уже витіснене формулювання
  `ЧАСТКОВО`/незалежний `elseif`) і `ConsoleUX/21-ExitCodeComputedBeforeRender`
  (dev.16, його якірний текст Maintenance відповідав старому вбудованому
  присвоєнню коду виходу); два тести порядку джерела
  (`Maintenance/FinalSummaryOccursBeforeManualPause`,
  `Maintenance/PostOperationsPrecedeFinalSummary`, обидва dev.15)
  автоматично підхопили той самий новий якір, оскільки повторно
  використовують спільну індексну змінну. Повний набір: 713/713.

## 5.0.0-dev.18 — 2026-08-10

Мінімальний реліз коректності операторського потоку/спостережуваності,
за результатами реального ручного прогону HOST-11 `BRAVO_ARCHIV`
5.0.0-dev.17. Три повʼязані дефекти, вузько обмежені — не змінено
семантику backup, VSS, retention-policy, MANIFESTS, transfer,
сповіщень, планувальника чи коду виходу. (Окрема, вже відома
фактологічна проблема формулювання VSS-діагностики — "Узгодженість
архівів: окремий VSS-знімок для кожного компонента", тоді як runtime
фактично використовує один Snapshot Set на генерацію — свідомо **не**
вирішується тут; вона буде опрацьована окремо.)

- Ручні операторські запуски Archive/Health/Maintenance більше не
  пропускають налаштовану паузу перед виходом лише тому, що stdin
  повідомляється як перенаправлений, коли доступна придатна
  інтерактивна консоль. Заголовок реального прогону коректно казав
  `MANUAL`, але вікно закривалося одразу після фінального RESULT
  замість очікування — `Wait-BRAVOManualExit` (`BRAVO.Console`,
  спільний для всіх трьох runtime) трактував
  `[Console]::IsInputRedirected` як незалежну, безумовну причину
  пропустити паузу, ще до того, як `$Host.UI.RawUI.ReadKey(...)`
  (який читає буфер введення консолі напряму і не залежить від
  перенаправлення stdin) взагалі отримував шанс виконатися. `-NoPause`
  залишається визначальним обходом паузи для планових/автоматизованих
  запусків (`BRAVO_TASKS_INSTALL.ps1` додає його до кожного
  запланованого завдання; дочірній запуск Maintenance→Archive та
  self-test обидва вже використовують його явно), а
  `consoleSettings.PauseOnExit = $false` залишається явним
  конфігураційним обходом — жодне з двох не змінилося. `RawUI.ReadKey`
  залишається основним, `Read-Host` залишається його резервним
  варіантом для ISE/неконсольного середовища.
- Очищення старих журналів Archive (`Очищення старих журналів`) і
  очищення генерацій резервних копій (`Очищення старих backup
  generation`) тепер беруть участь у тій самій динамічній
  пронумерованій послідовності `[N/M]`, що й будь-яка інша видима для
  оператора операція Archive, замість рендеру як непронумерованих
  рядків поза канонічною послідовністю. Очищення старих журналів
  завжди оцінюється і завжди займає один крок; очищення генерацій
  займає один крок лише коли справджується наявний вираз увімкнення
  (`enableArchiveDeletion -or enableFailedArchiveDeletion -or
  enableLunchArchiveCleanup` — незмінний), і жодного кроку, коли
  повністю вимкнено. Динамічний `Total` кроків і записи `План
  операцій:` вже керувалися тими самими прапорами й не потребували
  семантичних змін — лише сам виклик рендеру двох операцій очищення
  (`Write-BRAVOOperationResult` → `Write-BRAVOArchiveStep`). Порядок
  виконання незмінний — змінюється лише те, який рендерер використовує
  кожен виклик.
- Порожні структуровані записи runtime-журналу Archive, що
  використовувалися лише як візуальні роздільники секцій
  (`timestamp [INFO] [COMPONENT]` з порожнім Message — по одному на
  кожен перехід секції: STARTUP, CREDENTIALS, VSS, SFTP-ARCHIVE,
  PATHS, ARCHIVE, HASH, BAZA_APP, SUMMARY, ...), більше не видаються.
  Корінна причина: голий роздільник `"==="` (завжди безпосередньо
  поруч зі справжнім викликом `"=== HEADING ==="`, який вже логує ту
  саму мить і компонент повним текстом) будував свій журнальний рядок
  як `"=" * $SeparatorLength`, а типове значення `$SeparatorLength`
  розв'язувалося в порожній рядок у цьому шляху виклику. Замість того
  щоб далі переслідувати це розв'язання, гілка голого роздільника у
  `Write-Log`-обгортці Archive тепер просто взагалі не записує запис
  у журнал — сусідній заголовок вже несе інформацію про перехід
  секції, тож жодна діагностична цінність не втрачається. Змістовні
  записи `=== HEADING ===` (`=== ОПЦІЇ СКРИПТА ===`, `=== АРХІВАЦІЯ
  MODEL ===`, `=== ЗАВЕРШЕННЯ РОБОТИ СКРИПТА ===` тощо) цілком
  незмінні. Формат timestamp/рівня/компонента, шляхи файлів журналу,
  retention і консольні пороги не зачеплені; спільний `BRAVO.Logging`
  не модифікувався.
- Тести: ~19 нових/оновлених перевірок — `Console/ManualExit*`
  (функціональний обхід NoPause і PauseOnExit=false через реальні,
  неблокуючі виклики `Wait-BRAVOManualExit`; структурний доказ, що
  `IsInputRedirected` більше не є самостійною попередньою перевіркою,
  тоді як `UserInteractive` залишається такою; резервний варіант
  RawUI/Read-Host незмінний), `Archive/ManualModeAndPauseUseSameNoPauseContract`
  (Archive/Health/Maintenance усі делегують спільному хелперу, без
  дублювання `RawUI.ReadKey`), `Archive/*CleanupUsesNumberedStep*` /
  `DynamicTotalIncludesCleanupOperations` /
  `PlanAndCleanupStepsShareEnablementSemantics` /
  `CleanupNoWorkRendersSkipped` /
  `CleanupOperationsNoLongerUseUnnumberedRenderer`, і
  `Logging/RuntimeLogHasNoEmptyStructuredRecords` (реальний
  функціональний прогін через `Write-Log` Archive і `BRAVO.Logging` у
  тимчасовий файл, що стверджує відсутність фізичного рядка з порожнім
  Message), а також `Archive/SectionSeparatorsDoNotEmitEmptyLogEvents`
  / `SectionHeadingsRemainLogged`. Два наявні тести dev.16
  (`Archive/LogCleanupIsUnnumberedOperation`,
  `Archive/BackupRetentionCleanupAggregatesSubCleanup`) і один
  Console-тест dev.16 (`ConsoleUX/13-RedirectedNonInteractiveSkipsWait`)
  оновлено на місці, оскільки їхні твердження кодували саме тепер
  виправлену поведінку (непронумерований рендерер /
  IsInputRedirected-як-блокер). Повний набір: 693/693.

Нотатка: `BRAVO.Maintenance.Runtime.ps1` має власну, окрему копію того
самого патерну голого роздільника `"==="` (`Write-BRAVOMaintenanceLogFile
-Entry ("=" * $SeparatorLength)`), яка може мати той самий дефект. Її
свідомо залишено незачепленою тут — поза межами цього орієнтованого на
Archive релізу ("не змінювати бізнес-логіку Maintenance"); варта
окремого подальшого розгляду.

## 5.0.0-dev.17 — 2026-08-10

Мінімальний фікс коректності поверх dev.16, за результатами реального
acceptance-прогону HOST-11 (генерація `20260810_185725`, резервна
копія ~18:57 за місцевим часом сервера). Health підтвердив `OK` для
всіх компонентів і SFTP для цієї генерації — але успішне сповіщення
Discord показувало `🕒 Остання резервна копія: 10.08.2026 15:57` поруч
із коректним `⏳ Вік копії: 5 хв.`. Вибір генерації, обчислення віку
резервної копії та нормалізація UTC — усе було коректним; лише
людиночитний абсолютний timestamp був неправильним — він рендерив
внутрішньо нормалізоване значення UTC (`15:57`) так, ніби воно було
місцевим часом сервера (`18:57`).

- `Get-BRAVOHealthLatestBackupSummary` (`BRAVO.Health.Runtime.ps1`):
  `TimestampText` тепер конвертує UTC-timestamp у місцевий час
  (`.ToLocalTime()`) безпосередньо перед форматуванням — внутрішня
  модель, `AgeText` (як і раніше `Format-BackupAge`/`Get-BRAVOUtcAge`
  на сирому значенні UTC) і вибір генерації незмінні. Це єдина точка,
  з якої обидва конструктори сповіщень — успіху (`Остання резервна
  копія`) і проблеми (`Остання успішна резервна копія`) — читають
  `TimestampText`, тож обидва виправляються однією зміною — без
  дублювання логіки конвертації часового поясу.
- Семантика `createdAt`/`startedAt` маніфесту, `ConvertTo-BRAVOUtcDateTime`,
  вибір генерації резервної копії, `MaxBackupAgeHours`, retention,
  життєвий цикл MANIFESTS, формат архіву, VSS, SFTP/SMB, синхронізація
  BAZA, логіка PASS/WARN/FAIL Health, маршрутизація/режим сповіщень і
  коди виходу — усе незмінне.
- Тести: `Health/LatestBackupTimestampRendersLocalTime` (функціональний
  — відтворює точні цифри HOST-11 через `[datetime]::SpecifyKind`,
  незалежний від часового поясу, без жорстко закодованого UTC+3),
  `Health/BackupAgeStillUsesUtcSemantics` (підтверджує, що `AgeText`
  не постраждав), `Health/SuccessAndProblemNotificationsReuseLatestBackupTimestamp`
  (підтверджує, що обидва конструктори сповіщень поділяють одну точку
  конвертації).
  Повний набір: 679/679.

## 5.0.0-dev.16 — 2026-08-10

Мінімальний фікс надійності PowerShell 5.1 / `Set-StrictMode` поверх
опублікованого dev.15: без зміни операторської консолі/UX, без зміни
політики MANIFESTS/retention/бізнес-семантики.

Реальний acceptance dev.15 на HOST-11 підтвердив `[1/8]`..`[8/8]`,
рядок `[5/8]` Restore `SKIPPED`, одноразовий рендер `[8/8]` Range ID
і друк фінального підсумку перед ручною паузою — усе як задумано. Але
після `[8/8]` очищення викинуло `The property 'Count' cannot be found
on this object. Verify that the property exists.` Fail-safe catch з
dev.15 (блок фіналізації, введений у dev.15) коректно перетворив це
на критичний прогін (exit 60) і все одно надрукував фінальний підсумок
— саме та поведінка, для якої він був побудований — але сам базовий
виняток тепер виправлено в корені.

- `Remove-OldRestoreArchives`: два конвеєри `Where-Object`, які можуть
  легітимно повернути рівно один збіг (`$beforeCount`/`$afterCount` —
  кількість архівів до/після для збереженої сесії restore), тепер
  матеріалізують свій результат як масив через `@(...)` перед `.Count`.
  Під PowerShell 5.1 з активним `Set-StrictMode` (успадкованим від
  завантажувача конфігурації, за наявною конвенцією проєкту — див.
  прецедент `PropertyNotFoundStrict`, вже виправлений для
  `$missingDirs` у тому самому файлі) конвеєр з одним результатом
  повертає скалярний обʼєкт замість колекції, і `.Count` на цьому
  скалярі викидає саме спостережену помилку. Той самий фікс застосовано
  до `$remainingFiles` (діагностичний список "що залишилося" після
  видалення), який мав ідентичну форму `Get-ChildItem` +
  незагорнутий `.Count`.
- Обсяг: перевірено лише `Remove-OldRestoreArchives`, і лише ці дві
  точки виклику потребували фіксу — кожен інший `.Count` у цій функції
  вже був загорнутий у масив при присвоєнні (`$mainArchiveFiles`,
  `$sortedGroups`, `$groupsToKeep`, `$groupsToDelete`,
  `$staleInvalidGroups`), а `$group.Count` (`GroupInfo.Count` від
  `Group-Object`) — це реальна, завжди безпечна властивість, залишена
  незачепленою. Без наскрізної перевірки по всьому репозиторію.
- Fail-safe фіналізація з dev.15 (зовнішній `try/catch` навколо
  Range ID / очищення / `BRAVO_ARCHIV` / auto-shutdown / фінального
  звіту, непорожні тіла swallow-catch) незмінна — вона вже коректно
  виконала свою роботу для цього конкретного реального винятку й
  залишається запобіжником для будь-якого майбутнього.
- Тести: 4 нові ізольовані регресійні перевірки для
  `Remove-OldRestoreArchives` (реальна функція через AST-екстракцію,
  синтетичні TEMP-директорії — ніколи продакшн-шляхи HOST-11 —
  виконувані під реальним `Set-StrictMode
  -Version Latest` всередині виклику, що відтворюють точну умову
  збою, а не симулюють її): одноелементний підрахунок `before`/`after`
  зчитується назад як `1` без винятку, один залишений файл після
  видалення не викидає виняток, а весь виклик завершується коректно під
  strict mode з результатом конвеєра з одного елемента.

**Прохід підвищення операторської видимості** (все ще dev.16,
неопубліковано): закриває прогалину, де чотири верхньорівневі операції
`BRAVO_MAINTENANCE.ps1`, які насправді виконуються кожного разу, не
мали жодного результату виконання в консолі — лише в LOG. Затверджений
контракт `[1/8]`..`[8/8]`, `Initialize-BRAVOMaintenanceSteps -Total 8`
(буквально), MANIFESTS і семантика retention — усе незмінне; жодна з
чотирьох не отримує номер `[N/8]` і не торкається лічильників кроків.

- `Write-BRAVOOperationResult` (нова, `BRAVO.Console`): той самий
  контракт вирівнювання/статусу/тривалості/деталей, що й рендерер
  пронумерованих кроків, мінус префікс `[N/TOTAL]` (натомість відступ
  6 пробілів) і без торкання лічильників кроків — для верхньорівневих
  операцій, які реальні, але свідомо поза пронумерованим контрактом.
- Міграція застарілих журналів, очищення старих даних, запуск
  `BRAVO_ARCHIV.ps1` та планування auto-shutdown тепер кожен друкує
  рядок результату `SKIPPED`/`OK`/`WARN`/`FAIL` (з короткою причиною
  `-Details` у разі попередження/збою) у своїй наявній позиції
  виконання — міграція продовжує виконуватися між створенням
  директорій та зупинкою служб, очищення/архів/shutdown продовжують
  виконуватись після `[8/8]`. `Invoke-AutoShutdown` тепер повертає
  символічний фінальний стан — `Scheduled`/`Cancelled`/`Failed` —
  замість простого булевого значення, тож консольний рядок відображає
  те, що фактично сталося (включно з тим, коли оператор інтерактивно
  скасовує вже заплановане вимкнення), а не лише "команду було
  видано." Інтерактивний діалог підтвердження/скасування та сама
  команда вимкнення незмінні.
- `План операцій:` отримав `Очистка старих даних/логів` (завжди
  `ТАК` — перевірка виконується безумовно при кожному запуску, для
  неї немає прапора увімкнення/вимкнення; прогін без застарілих даних
  все одно рендерить `SKIPPED` на самій операції).
- Точна атрибуція збою: `$script:currentMaintenanceOperation`
  встановлюється перед Range ID / очищенням / архівом / auto-shutdown
  / фінальним звітом, тож fail-safe catch з dev.15 тепер логує
  "Помилка операції ...<назва операції>..." замість загального списку
  "Range ID/очистка/BRAVO_ARCHIV/AutoShutdown/фінальний звіт". Якщо
  виняток стався всередині операції, яка має власний рядок результату
  і цей рядок так і не надрукувався, catch друкує її `FAIL` рівно один
  раз (прапор `*Reported` на кожну операцію запобігає подвійному
  друку).
- Шлях відновлення `RunMissedRestoreOnly` без жодного очікуваного
  завдання більше не завершується голим `exit 0` без жодного
  підсумку: тепер він спершу друкує компактний підсумок `BRAVO
  MAINTENANCE — УСПІШНО` / `Код завершення` / `Результат` / `Журнал`
  (все ще без `[1/8]`..`[8/8]` — реальної роботи цього прогону немає)
  перед тим самим зовнішнім `finally` → `Wait-BRAVOManualExit`, що й
  усі інші шляхи виходу.
- Тести: 21 нова перевірка (монтаж/порядок плану, непронумерований
  рендер кожної операції та гілки SKIPPED/OK/WARN/FAIL, ізоляція
  тотал/лічильника кроків, порядок рендеру після `[8/8]` і перед
  фінальним підсумком, точна атрибуція збою, одноразовий друк при
  збої та підсумок no-op відновлення) — усі через перевірку
  джерела/AST або прямі виклики реального, без побічних ефектів
  `Write-BRAVOOperationResult`, ніколи запуском реального `Main()`
  чи реального `Invoke-AutoShutdown` (який би видав справжню команду
  `shutdown`). Два наявні тести dev.15
  (`Maintenance/FinalSummaryOccursBeforeManualPause`,
  `Maintenance/FinalSummaryContainsOnlyApprovedFields`) мали свій
  пошук джерела обмежений початком після маркера зовнішнього try,
  оскільки `Write-BRAVOFinalSummaryHeader`/`Footer` тепер також
  з'являються один раз, раніше, у новому підсумку шляху відновлення —
  обидва досі проходять незмінно.

**Прохід підвищення операторської видимості Archive/Health** (все ще
dev.16, неопубліковано): розширює той самий контракт пронумерованих
кроків/непронумерованих операцій на `BRAVO_ARCHIV.ps1` і
`BRAVO_HEALTH.ps1`, щоб реальні верхньорівневі операції та перевірки
перестали бути лише в LOG. Формат backup, період retention, життєвий
цикл MANIFESTS, протокол SFTP/SMB, маршрутизація сповіщень і семантика
коду виходу не змінюються.

- `Write-BRAVOPlan` (нова, `BRAVO.Console`): спільний рендерер `План
  операцій:`/`План перевірок:` для Archive і Health, що відповідає
  макету/стилю плану Maintenance (сам Maintenance зберігає власний
  наявний рендер, незачепленим) — обидва тепер рендерять через нього
  замість власного сирого `Write-Host` — у Health такого взагалі немає
  (`Console/HealthRendersNoRawWriteHost`).
- Archive: `План операцій:` тепер відображає ті самі ефективні
  прапори, що керують динамічним `Total` кроків (локальна синхронізація
  BAZA_APP/BAZA_WWW, компоненти на архів, передачі SFTP/SMB, очищення
  журналів/retention, post-backup Health). Локальна синхронізація
  BAZA_APP/BAZA_WWW кожна отримує власний пронумерований крок, коли
  увімкнена. `Перевірка шляхів` тепер рендериться строго після
  завершення і перевірок існування шляхів, і преперевірки доступу
  запис/читання SYSTEM — раніше вона рендерила `OK` одразу після
  перевірок існування, до того як преперевірка все ще могла скасувати
  прогін. Очищення старих журналів (`Remove-OldLogsByAge`) і очищення
  retention генерацій резервних копій (`Remove-BRAVOExpiredBackupGenerations`
  + `Remove-OldLunchArchives`, агреговані в одну операцію, а не один
  рядок на внутрішній фільтр) тепер обидва друкують рядки
  `Write-BRAVOOperationResult`; retention рендерить `OK` з фактичним
  агрегованим лічильником видалень лише коли щось справді було
  видалено, інакше `SKIPPED` — без вигаданих лічильників. `-SyncBAZA`
  (окремий, лише-SFTP потік ручної синхронізації) підтверджено
  ізольованим: його власні `Initialize-BRAVOArchiveSteps`/кроки
  виконуються і роблять `return` до нового шляху коду Plan/Total.
- Health: окремі (standalone) запуски (не вбудовані в Archive) тепер
  показують `План перевірок:` перед першою перевіркою. Комбіновані
  кроки `BAZA (локальна копія)` і `SFTP` розділені на незалежні
  динамічні кроки — `BAZA_APP (локальна копія)`/`BAZA_WWW (локальна
  копія)` і `SFTP: резервні копії`/`SFTP: BAZA_APP`/`SFTP: BAZA_WWW` —
  кожен гейтується власним прапором увімкнення і рахується в `Total`
  рівно один раз; `Get-SFTPHealthIssues` як і раніше виконує одну
  сесію WinSCP на виклик, її вже повернений список проблем
  партиціонується за наявним полем `Component`, а спільний збій
  передумови зʼєднання приєднується до кожного увімкненого кроку SFTP
  (логується один раз, а не на кожен крок). `Керовані служби`/
  `Локальні резервні копії` залишаються одиночними кроками, але
  отримують компактний рядок деталей `служби: ...`/`компоненти: ...`,
  побудований з наявних полів `Location`/`Component` проблем.
  Динамічний `Total` тепер буквальна сума прапорів, що гейтують рендер
  кожного кроку (`Health/StepTotalMatchesVisibleEnabledChecks`);
  інваріант off-by-one сповіщення `Complete-BRAVOHealthResult`,
  вбудований шлях (`-SuppressHeader`) і
  `$script:BRAVOHealthSftpStepEnabled` (все ще споживаний футером
  окремого підсумку) — усе незмінне.
- Виправлено реальний баг, внесений під час додавання лічильників
  видалень retention-очищення: параметри типу `[ref]` у PowerShell
  назавжди обмежують тип змінної для решти функції, тож однойменний
  (без урахування регістру) локальний лічильник мовчки повторно
  загортається у новий `PSReference` при кожному присвоєнні замість
  того, щоб залишатися простим `int`. Наявний `$deletedCount` у
  `Remove-OldLunchArchives` зіткнувся з першим чернетковим варіантом
  нового вихідного параметра `[ref]$DeletedCount`, через що
  `$deletedCount += 2` викидав би виняток, і кожне реальне, успішне
  видалення lunch-архіву реєструвалося б як перехоплений збій.
  Перейменовано обидва нові вихідні параметри
  (`RemovedGenerationCount`/`RemovedFileCount`), щоб уникнути будь-якого
  зіткнення без урахування регістру; перевірено ізольованим репро до
  і після.
- Maintenance: перейменовано змінну на рівні `Main`, яка дублювала
  власну локальну `$groupsToDelete` функції `Remove-OldRestoreArchives`
  під іншим, непов'язаним обчисленням (лише кількість кандидатів для
  консольного `Details`, а не рішення retention функції з урахуванням
  валідності) на `$restoreArchiveDeleteCandidateGroups`, щоб усунути
  заплутаний патерн однакового імені/різного скоупу.
  `Invoke-AutoShutdown` підтверджено має рівно одну продакшн-точку
  виклику (підраховано через AST).
- Тести: ~30 нових перевірок у Archive, Health і Maintenance (план
  відображає ефективні компоненти, незалежні кроки BAZA local/SFTP,
  порядок кроку шляхів, очищення журналів/retention SKIPPED-проти-OK,
  ізоляція `-SyncBAZA`, вбудований Health залишається одним кроком,
  точний збіг динамічного Total Health, вбудований Health пригнічує
  Plan/підсумок, рендер Scheduled/Cancelled/Failed AutoShutdown і
  єдина точка виклику, ізоляція обсягу очищення). Повний набір:
  674/674.

## 5.0.0-dev.15 — 2026-08-10

Стабілізує контракт кроків операторської консолі `BRAVO_MAINTENANCE.ps1`,
введений у dev.14, і робить фіналізацію в кінці прогону стійкою до
пізнього винятку. Без зміни вмісту архіву, 7-Zip, SHA512, VSS, шляхів
SFTP/SMB, облікових даних, маршрутизації сповіщень, порогів Health,
логіки віку резервної копії чи формули коду виходу.

- **Стабільний контракт із 8 кроків.** `Initialize-BRAVOMaintenanceSteps`
  тепер приймає буквальний `-Total 8`, ніколи обчислений вираз.
  Затверджений операторський контракт — саме `[1/8]` Перевірка
  вільного місця, `[2/8]` Створення необхідних директорій, `[3/8]`
  Зупинка служб, `[4/8]` Перевірка розмірів `.md`, `[5/8]` Реставрація
  моделі, `[6/8]` Обробка trace і логів, `[7/8]` Відновлення стану
  служб, `[8/8]` Контроль діапазонів ID — усі вісім завжди рендеряться
  в цьому фіксованому порядку на кожному прогоні; вимкнений/
  незапланований крок рендерить `SKIPPED` на своєму власному
  постійному номері замість зсуву нумерації наступних кроків.
- Міграція застарілої структури журналів, очищення старих даних і
  запуск `BRAVO_ARCHIV.ps1` підтверджено непронумеровані: кожен
  залишається операцією лише-в-детальному-LOG / видимою в Плані
  операцій і більше не викликає `Write-BRAVOMaintenanceStep`, тож
  ніколи не може роздути кількість кроків понад 8.
- Виправлено дефект порядку, коли за відсутності запланованої на цей
  прогін реставрації (типовий щоденний випадок) `[6/8]` Обробка trace
  і логів рендерився *перед* рядком `[5/8]` Реставрація моделі
  `SKIPPED`, міняючи місцями два номери відносно затвердженого
  контракту. Тепер запасний варіант реставрації завжди рендериться
  першим, незалежно від сценарію.
- **Fail-safe фіналізація в кінці прогону.** Блок Range ID / очищення /
  `BRAVO_ARCHIV` / auto-shutdown / фінального звіту тепер виконується
  всередині `try/catch`: будь-який необроблений виняток там
  перехоплюється, все одно позначає прогін критичним, і виконання все
  одно доходить до обчислення коду виходу та фінального підсумку
  `BRAVO MAINTENANCE — <СТАТУС>`, замість того щоб стрибнути прямо
  повз нього до `Wait-BRAVOManualExit` без жодного друкованого
  підсумку взагалі. Всередині catch `criticalErrorOccurred`
  встановлюється безумовно першим, а виклики діагностичного
  логування/сповіщень кожен загорнутий у власний ізольований,
  такий, що не перекидає виняток далі, `try/catch` (кожне тіло catch
  явно відкидає перехоплену помилку через `$null = $_` — жодного
  `Write-Log`/`Send-SlackAlert`/`throw`/`exit`/`return` всередині),
  тож збій запису журналу чи надсилання сповіщення Slack не може сам
  проковтнути підсумок.
- `Write-Log` отримав опційний перемикач `-NoConsole` (файл журналу
  та сповіщення не постраждали; поведінка жодної наявної точки
  виклику не змінюється). `Test-RangeIdUsage` використовує його для
  трьох попереджень, які вже показуються оператору через `-Details`
  кроку `[8/8]`, тож відсутній/нечитаний/понад-порогом
  `range_id_log.json` більше не друкується двічі. Відсутній файл
  тепер звітує деталь у два рядки (мітка, потім шлях) замість одного
  довгого рядка.
- Блок `План операцій:` тепер закривається тим самим роздільником `=`
  (`Write-BRAVOHeaderSeparator`, новий у `BRAVO.Console`), що обрамляє
  заголовок прогону, замість роздільника `-`, який використовував
  непов'язаний стиль блоку `РЕЗУЛЬТАТ`.
- Тести: 15 нових регресійних перевірок, що покривають фіксований
  тотал 8 кроків (на рівні AST, відхиляє динамічний `-Total`),
  рендер `SKIPPED` кожного вимкненого кроку, порядок кроків
  Restore/Logs, шлях fail-safe catch (включно з симульованим збоєм
  логування/сповіщення всередині нього), поведінку одноразового
  консольного рендеру та багаторядкової деталі Range ID, і стиль
  роздільника плану — усі через ізольовану екстракцію джерела/AST,
  ніколи запуском реального `Main()` у `BRAVO_MAINTENANCE.ps1`.

## 5.0.0-dev.14 — 2026-08-09

Мінімальна структурно-метаданева зміна поверх dev.13: маніфести генерацій
резервного копіювання (`BRAVO_BACKUP_<GenerationId>.json`) тепер зберігаються
у виділеному місці `<BackupRoot>\MANIFESTS\`, окремо від операційних логів
(`LOGS\`) та тимчасових runtime-даних (`TEMP\`). Жодних змін у вмісті архіву,
7-Zip, SHA512, VSS, SFTP/SMB, облікових даних, сповіщень, порогах
Health, логіці віку резервних копій, семантиці кодів завершення чи
контракті підвищення прав dev.13.

- `modules\BRAVO.ArchiveHelpers`: три нові централізовані хелпери —
  `Get-BRAVOBackupManifestRoot` (єдине джерело істини для фізичного шляху,
  `<BackupRoot>\MANIFESTS`), `Get-BRAVOBackupGenerationManifestFiles`
  (читач із пріоритетом MANIFESTS та нерекурсивним фолбеком на legacy-корінь,
  дедуплікація за GenerationId з пріоритетом MANIFESTS), та
  `Initialize-BRAVOBackupManifestStorage` (ідемпотентна, нерекурсивна
  міграція legacy-маніфестів кореня у `MANIFESTS\`: ідентичні файли
  дедуплікуються за SHA256, конфліктуючі файли ніколи не перезаписуються і
  не видаляються — обидва зберігаються, а WARNING називає GenerationId).
- `Write-BRAVOBackupGenerationManifest` (`BRAVO.Archive.Runtime.ps1`) тепер
  записує нові маніфести напряму в `MANIFESTS\`, створюючи каталог при
  першому використанні.
- `Remove-BRAVOExpiredBackupGenerations` (ретеншн), `Get-BackupHealthIssues`
  (`BRAVO_HEALTH.ps1`) та `Get-BRAVORestoreGenerationManifest`
  (`BRAVO_RESTORE_TEST.ps1`) тепер усі виявляють маніфести через
  централізований читач замість незалежного дублювання того самого виклику
  `Get-BRAVOFiles -Filter 'BRAVO_BACKUP_*.json'`. `BRAVO_HEALTH.ps1`
  залишається строго read-only — він ніколи не мігрує й не пише.
- `BRAVO_MAINTENANCE.ps1` виконує міграцію один раз за виклик, під тим самим
  operation lock, що й наявна міграція legacy-структури логів, і ніколи не
  валить запуск: помилка чи конфлікт міграції логуються лише як WARNING.
- `Get-BRAVOBackupGenerationManifestPhysicalFiles` (новий): ретеншн тепер
  видаляє *кожну* фізичну копію маніфесту генерації (`MANIFESTS\`,
  і, якщо ще не мігровано, legacy-корінь `BackupRoot`) коли ця генерація
  прострочена, замість лише однієї копії, яку читач з пріоритетом MANIFESTS
  обрав для рішення про видалення. Раніше конфліктуючий legacy-дублікат міг
  пережити видалення генерації й "воскресити" її метадані на наступному
  запуску через legacy-фолбек читача. Новий хелпер визначає кандидатів за
  збігом імені файлу серед реальних, вже перелічених файлів — він ніколи не
  будує шлях файлової системи з недовіреного рядка `generationId`,
  зчитаного з JSON маніфесту, тож сфабрикований `generationId` не може
  бути використаний для path traversal.
- `BRAVO_MAINTENANCE.ps1` UX консолі оператора: приймає той самий
  контракт кроку `[N/TOTAL] Назва... STATUS mm:ss`, що й Archive/Health, зі
  специфічним для Maintenance словником `OK`/`WARN`/`FAIL`/`SKIPPED`
  (перейменовано з `OK`/`WARNING`/`ERROR`/`SKIPPED`, лише консольне
  відображення — рівні логів і семантика кодів завершення не змінюються).
  Ініціалізація/міграція MANIFESTS тепер згорнута в деталь наявного кроку
  "Створення необхідних директорій" замість окремого рядка, тож steady-state
  запуск не показує нічого нового. "Контроль діапазонів ID" вперше отримує
  власний крок (раніше виконувався мовчки, лише лог/Slack); відсутній або
  нечитабельний `range_id_log.json` показується як `WARN` на консолі —
  наявна поведінка `Send-SlackAlert -IsCritical`/коду завершення для цього
  стану не змінюється. Рядок попереднього перегляду плану для кроку
  відновлення перейменовано на "Реставрація моделі" відповідно до фактичної
  назви кроку (раніше "Відновлення пропущених операцій", той самий базовий
  прапорець), і додано рядок "Контроль діапазонів ID", щоб план не міг
  розходитися з тим, що фактично виконується. Фінальний блок `РЕЗУЛЬТАТ`
  отримує Початок/Завершення та розбивку Кроків/Успішно/Попереджень/
  Пропущено/Помилок, дзеркалячи наявні лічильники підсумку
  `BRAVO_HEALTH.ps1`.
- Регресійні тести: 18 перевірок `ManifestStorage/*`, що покривають
  резолюцію кореня, розміщення при записі, пріоритет/фолбек/нерекурсивність
  читача та міграцію; ще 2 (`RetentionDeletesBothPhysicalManifestCopies`,
  `DeletedGenerationCannotReappearViaLegacyFallback`), що покривають фікс
  очищення ретеншну; 23 нові перевірки `Maintenance/*`, що покривають
  заголовок, зв'язування плану, формат/словник/тривалість кроку, згорнутий
  крок каталогу/MANIFESTS, крок Range ID та фінальний підсумок — усі через
  ізольовану екстракцію функцій або статичні перевірки джерела, ніколи через
  запуск реального `BRAVO_MAINTENANCE.ps1` `Main()`.
- Документація: README.md §2/§12 та OPERATIONS.md документують поділ
  сховища на три частини та поведінку оновлення/міграції, яку оператори
  побачать у журналі Maintenance.

Виправлення коректності/UX (раунд 3):
- `Get-BRAVOBackupManifestFilenameGenerationId` (новий): ретеншн тепер
  вимагає, щоб generationId, закодований у фізичному імені файлу маніфесту,
  збігався з generationId усередині його JSON-вмісту, перш ніж довіряти
  цьому маніфесту для будь-якого рішення про видалення. Невідповідність
  (пошкодження чи підробка) повністю виключає запис з ретеншну — вона більше
  не може спричинити видалення власних артефактів або, через фікс
  фізичного очищення раунду 2, метаданих сторонньої генерації, яку випадково
  назвав JSON.
- `Get-BRAVOMaintenanceExecutionMode` (новий, чистий: приймає лише SID):
  режим MANUAL/SCHEDULED заголовка Maintenance більше не залежить від
  `-NoPause` (перемикача лише для UX, який оператор може передати вручну).
  Тепер він відображає фактичного викликача: SYSTEM (S-1-5-18) — це
  SCHEDULED, будь-хто інший — MANUAL.
- Попередній перегляд плану: відновлено `Відновлення пропущених операцій`
  (стан механізму відновлення пропущених операцій: `-RunMissedRestoreOnly`
  та фактична пропущена робота) як окремий рядок, відмінний від
  `Реставрація моделі` (чи справді запуститься крок відновлення моделі цим
  викликом). Ці два були об'єднані в один рядок; рядок Range ID видалено з
  плану (сам крок не постраждав).
- Range ID: відсутній/нечитабельний `range_id_log.json` більше не робить
  увесь запуск Maintenance `MaintenanceFailed`. `Send-SlackAlert
  -IsCritical` усе ще спрацьовує (доставка сповіщень у режимі
  `errors_only` не змінюється); лише побічний ефект
  `criticalErrorOccurred` для цього конкретного виклику скасовано, і лише
  коли ніщо інше його вже не встановило.
- Виправлено мапінг статусу кроку міграції: конфлікт або помилка міграції
  маніфестів тепер мапиться на `WARN` (відповідно до неаварійного/
  повторюваного контракту з раунду 1), а не на `FAIL`. `FAIL`
  зарезервовано для реальної помилки створення каталогу.
- Деталі кроку (`Write-BRAVOMaintenanceStep`) більше не додають префікс
  "Причина:" до тексту WARN/FAIL -- кожен статус (OK/WARN/FAIL/SKIPPED)
  тепер рендериться через той самий простий, з відступом 6 пробілів,
  `Write-BRAVOConsoleDetail`.
- `Write-BRAVOFinalSummaryHeader` (новий, `BRAVO.Console`): фінальний
  підсумок Maintenance тепер відкривається з "BRAVO MAINTENANCE — <СТАТУС>"
  у тому самому стилі роздільника `=`, що й власний заголовок запуску,
  замість загального блоку " РЕЗУЛЬТАТ". Archive/Health/інші викликачі
  продовжують незмінно використовувати `Write-BRAVOResultHeader`. Поле
  "Попереджень" підсумку звітується рівно один раз (лічильник на рівні
  кроків, відповідно до наявної конвенції лічильника Health), не
  дублюючись проти окремого глобального лічильника попереджень.
- Ще 26 регресійних тестів: режим виконання (3), семантика плану (1),
  розв'язання серйозності Range ID (3), ідентичність імені файлу/JSON
  ретеншну (3), і 7 перевірок "точного рендерингу"
  (заголовок/план/крок/попередження-Range-ID/підсумок x3), що засвідчують
  фактичний рендерений макет -- роздільники, вирівнювання міток, словник
  статусів, відсутність "Причина:", відсутність дубльованого "Попереджень"
  -- а не лише наявність тексту в джерелі.

Фінальне шліфування (раунд 4):
- `Write-BRAVOFinalSummaryFooter` (новий, `BRAVO.Console`, парний з
  `Write-BRAVOFinalSummaryHeader`): підсумок Maintenance тепер закривається
  "Журнал:" + шлях до логу на власному рядку + закриваючий роздільник
  `=`, у стилі заголовка запуску, замість "Детальний журнал:" +
  роздільника `-` від `Write-BRAVOResultFooter`. Archive/Health
  продовжують незмінно використовувати `Write-BRAVOResultFooter`.
- Згорнутий крок "Створення необхідних директорій" (створення каталогу +
  ініціалізація/міграція MANIFESTS) тепер рендерить кілька деталей як окремі
  рядки з відступом 6 пробілів, а не об'єднані через `; `.
- Ще 1 регресійний тест
  (`Maintenance/DirectoryDetailsRenderAsSeparateLines`); три тести
  рендерингу підсумку тепер також засвідчують макет футера (`Журнал:`
  рівно один раз, шлях до логу на наступному рядку, закриваючий роздільник,
  відсутність `Детальний журнал:`/роздільника `-`).

Обрізання компактного підсумку (раунд 5):
- Поля `Maintenance`/`Архівація`/`Shutdown` більше не друкуються у
  фінальному компактному підсумку для оператора -- вони не входили до
  затвердженого набору полів (Статус/Код завершення/Початок/Завершення/
  Тривалість/Кроків/Успішно/Попереджень/Пропущено/Помилок/Журнал) і
  дублювали те, що блок "План операцій" уже показує на початку запуску.
- Ще 1 регресійний тест
  (`Maintenance/FinalSummaryContainsOnlyApprovedFields`) читає реальний
  блок джерела фінального підсумку в `BRAVO.Maintenance.Runtime.ps1` і
  засвідчує, що він містить точно затверджені поля, і жодного з видалених
  чи старого контракту `Write-BRAVOResultFooter`/"Детальний журнал"/
  " РЕЗУЛЬТАТ".

## 5.0.0-dev.13 — 2026-08-09

Мінімальний фікс надійності поверх UX-фіксів dev.12: ручні запуски
`BRAVO_HEALTH.ps1` без прав адміністратора більше не подають помилку
локальних прав доступу як збій SFTP.

- `BRAVO_HEALTH.ps1` тепер визначає стан підвищення прав
  (Administrator/SYSTEM/Standard) перед будь-якою роботою. Ручний
  інтерактивний запуск без підвищення прав самостійно перезапускається
  через `Start-Process -Verb RunAs` (UAC), передаючи реальні
  `$PSBoundParameters` (ConfigPath, NoPause, NotifyOnSuccess, NoSlack,
  ForceNotification, SkipIfBackupTaskRunning) як детерміновано побудований,
  коректно екранований список аргументів, після чого завершується з кодом
  завершення підвищеного дочірнього процесу. SYSTEM (заплановане завдання)
  та вже підвищена консоль не постраждали — жодного перезапуску, жодного
  UAC, поведінка така сама, як у dev.12. Скасований запит UAC друкує чітке
  повідомлення замість сирого stack trace.
- Виявлення неінтерактивності більше не покладається лише на
  `[Environment]::UserInteractive`/`[Console]::IsInputRedirected`
  (жоден з них фактично не доводить, що PowerShell отримав
  `-NonInteractive`). Точка входу тепер додатково читає власний argv
  процесу через вбудований API .NET Framework
  `[Environment]::GetCommandLineArgs()` — уже розпарсений, сумісний з
  Windows PowerShell 5.1 і, що важливо, зовсім не має залежності від
  CIM/WMI — і виконує точний (не підрядковий/`-like`) збіг для окремого
  елемента `-NonInteractive`, тож не дає хибний збіг з текстом усередині
  значення `-ConfigPath` чи шляху до файлу. Явний `-NonInteractive`
  перекриває сесію, що інакше виглядала б інтерактивною, і швидко завершує
  роботу (exit 36), ніколи не намагаючись викликати UAC.
- `BRAVO.Health.Runtime.ps1` тепер перевіряє доступ на запис до кореневих
  каталогів runtime LOGS і TEMP перед будь-якою реальною перевіркою здоров'я
  (сервіси/локальні резервні копії/SFTP/SMB). Раніше локальний
  `AccessDenied` на цих шляхах виринав аж глибоко всередині створення
  тимчасового каталогу етапу SFTP і хибно класифікувався як
  `ERROR SFTP` / `SftpVerified=False`. При збої preflight жодна реальна
  перевірка не запускається, і оператор бачить чесне повідомлення про
  середовище/права доступу (ніколи "SFTP недоступний"), надіслане як
  сповіщення, якщо налаштовано. Збій класифікується: лише
  `UnauthorizedAccessException` (будь-де в ланцюжку винятків) вважається
  проблемою прав доступу; інші I/O-збої (переповнений диск, `PathTooLong`,
  пошкоджена файлова система, ...) звітуються як загальна проблема
  середовища і не радять оператору запускати від імені адміністратора. Це
  діє навіть коли каталог runtime TEMP ще не існує: типізований виняток від
  невдалого створення каталогу тепер зберігається наскрізно (як
  `InnerException`) замість того, щоб бути сплющеним у звичайний текст
  перед класифікацією.
- Нові коди завершення в `modules\BRAVO.ExitCodes`, задокументовані в
  таблицях кодів завершення README.md: `36 = PrivilegeRequired` для
  випадку з правами доступу вище (також використовується шляхами
  скасування-UAC/швидкого-завершення-при-неінтерактивності точки входу), і
  `37 = EnvironmentUnavailable` для випадку середовища/I/O без прав
  доступу. `70 = HealthCritical` зберігає своє наявне значення — реальний
  збій перевірки здоров'я, який справді відбувся.
- Якщо сам лог перевірки здоров'я не вдалося створити/записати,
  сповіщення про середовище та консольний підсумок більше не стверджують
  про шлях до логу, якого не існує.
- `Write-HealthLog` більше не заповнює консоль тим самим попередженням
  "не вдалося записати health-check лог" на кожному з десятків викликів у
  запуску, коли файл логу став незаписним — тепер попереджає один раз і
  припиняє повторні спроби запису до кінця цього запуску.
- ACL кореня runtime ніде не послаблюється цією зміною — фікс полягає в
  підвищенні прав за потреби, а не в ширшому доступі на запис для звичайних
  користувачів.
- `BRAVO_ARCHIV.ps1`/`BRAVO_MAINTENANCE.ps1` вже мали власне, простіше
  самопідвищення прав SYSTEM/Administrator (що існувало до цієї зміни) і не
  були тут зачеплені. На відміну від нового шлюзу Health, жоден з них не
  розрізняє інтерактивність від неінтерактивності перед спробою
  `-Verb RunAs`, і Maintenance не має спеціальної обробки скасованого
  запиту UAC — відзначено як можливий подальший крок, тут не виправлено.

## 5.0.0-dev.12 — 2026-08-09

Мінімальний UX-фікс поверх уніфікації сповіщень оператора з dev.11.

- Рядки статусу компонента/призначення (BLOG/BRAVOEXCH/MODEL, Local, SFTP,
  BAZA_APP/BAZA_WWW, SMB) тепер спочатку показують статус
  (`✅ 📦 NAME — detail`) через новий спільний хелпер
  `Format-BRAVOOperatorStatusLine`, замість доповнення назви компонента
  фіксованими пробілами перед іконкою статусу. Discord і Slack рендерять
  пропорційним шрифтом, тому вирівнювання пробілами ніколи не працювало
  правильно й ламалося по-різному залежно від довжини назви компонента.
- `BRAVO_DRY_RUN.ps1 -SendTestNotification` тепер конвертує тестове
  повідомлення Discord через той самий контракт
  `ConvertTo-DiscordNotificationText`, що й Archive/Health/Maintenance,
  замість надсилання сирих токенів `:emoji:` до вебхука Discord. Slack не
  постраждав — Slack розпізнає `:shortcode:` нативно.
- Жодних змін у бізнес-логіці PASS/WARN/FAIL, семантиці
  архіву/VSS/ретеншну/SFTP, кодах завершення чи поведінці NotificationMode.

## 5.0.0-dev.11 — 2026-08-09

UX сповіщень оператора уніфіковано між Slack і Discord.

- Додано спільні презентаційні хелпери `BRAVO.Notifications` для заголовків
  серйозності, блоків установи/хоста/публічної IP, рядків версії/збірки,
  посилань на лог, тривалостей та української плюралізації кількості файлів.
- Успішні сповіщення Health тепер використовують `Остання резервна копія`,
  опускають повні імена файлів архіву і показують компактний статус
  компонента/призначення. Попереджувальні/помилкові сповіщення Health
  використовують `Остання успішна резервна копія` і ставлять конкретну дію
  перед метаданими сервера.
- Попередження про довгі імена BAZA_APP/BAZA_WWW тепер пояснюють, що
  пропущено лише проблемні файли, показують фактичне/ліміт/перевищення в
  байтах UTF-8, і включають не більше трьох прикладів у Slack/Discord,
  зберігаючи повний список у логах.
- Успішні сповіщення Maintenance компактні, уникають неоднозначного тексту
  про планування відновлення, показують лише мінімальний вільний диск при
  успіху, і показують деталі дефіциту диска при збоях через нестачу місця.
- Тестові/відновлювальні/безпекові сповіщення тепер використовують той самий
  конверт оператора, зберігаючи NotificationMode, розбиття на частини в
  Discord та вимкнені згадки.

## 5.0.0-dev.2 — 2026-08-09

Виправлення, виявлені під час тестового розгортання 5.0.0-dev.1. Централізовано
effective-конфігурацію: Setup, Dry Run, Task Installer, Task Diagnose і
production runtime тепер користуються однаковими правилами.

- Перевірка облікового запису запланованих завдань — за SID
  (`Test-BRAVOAccountIdentityEquivalent`), а не за текстом. Локалізована назва
  Task Scheduler ("СИСТЕМА") мовно-незалежно дорівнює `SYSTEM`/`S-1-5-18`, тому
  правильно встановлене завдання більше не отримує false FAIL і не валить Setup.
- `Test-BRAVOScheduledTaskDefinition` перевіряє визначення проти EFFECTIVE
  `schedulerSettings` (акаунт/LogonType/RunLevel через новий
  `Get-BRAVOExpectedSchedulerPrincipal`), а не проти хардкоду SYSTEM/5/Highest:
  прийняте Installer-ом визначення не оголошується invalid у Diagnose.
- Завершено розділення RuntimeRoot / ConfigRoot. Скрипти-завдання, Dry Run,
  модулі та ACL-hardening резолвяться з RuntimeRoot (каталог комплекту), а не з
  каталогу конфігурації; `-ConfigPath` лишається зовнішнім. RuntimeRoot більше
  не виводиться через `Split-Path $ConfigPath`.
- Новий канонічний `Get-BRAVOEffectiveSynchronizationConfiguration` (публікується
  як `$bazaSyncEffective`): чи потрібне BAZASync-завдання (`BAZA_APP_SFTP -or
  BAZA_WWW_SFTP`), які BAZA-джерела обов'язкові, які SFTP-каталоги потрібні.
  Валідна пара `BAZA_APP_SFTP=$false`/`BAZA_WWW_SFTP=$true` тепер вмикає
  заплановану синхронізацію; `BAZASync` визначено в `BRAVO.config`, тому Diagnose
  його більше не пропускає.
- Dry Run валідує джерело КОЖНОГО увімкненого BAZA-компонента (LOCAL і SFTP): без
  джерела — `FAIL` і ненульовий exit, а не `ГОТОВО ДО ЗАПУСКУ`. У `-TestAccess`
  Dry Run стат-ить кожен увімкнений SFTP-каталог призначення (`/baza_app`,
  `/baza_www`) через `FileExists`; відсутній — `FAIL` (каталоги не створюються).
- `BAZA_WWW_SFTP` за замовчуванням `$false` (узгоджено з коментарем і
  документацією): сервери без BRAVO Web більше не блокуються увімкненим прапорцем
  із невизначеним джерелом.
- Recovery (boot-тригер) показує «після наступного старту Windows (+затримка)»
  замість sentinel `30.12.1899`; `LastTaskResult` подається як історія
  виконання, окремо від валідації поточного визначення.
- Провенанс версії: `ci\Update-BRAVOVersionStamp.ps1` відхиляє stamp на брудній
  копії; self-test `Version/StampConsistency` перевіряє `buildId` як префікс
  `sourceCommit`; RELEASE_CHECKLIST документує «розгортати тег, а не проміжний
  коміт коду».

## 5.0.0-dev.1 — 2026-08-08

Рефакторинг резервного копіювання з урахуванням генерацій. ЗМІНА ПОВЕДІНКИ
(сумісність): Health/Restore тепер вимагають маніфест генерації `COMPLETE`,
небезпечні фолбеки виявлення відхиляються, а записуваний стан машини більше
не живе під кодом.

- MODEL, BLOG і BRAVOEXCH архівуються з одного VSS Snapshot Set з одним
  `GenerationId`. Джерела на одному томі поділяють одну тіньову копію;
  багатотомні джерела залишаються в одному наборі. Збій VSS не виконує
  жодної реальної роботи з архівування.
- Локальна публікація атомарна й без перезапису: `.work` -> створення
  7-Zip -> `7z t` -> створення SHA512 -> реальне порівняння SHA512 ->
  фінальний `.mdz` і sidecar. Наявні валідні резервні копії й хеші ніколи
  не видаляються першими.
- `BRAVO_BACKUP_<GenerationId>.json` фіксує стан знімка, тома та компонента,
  результати передачі та результат Health. Health оцінює найновішу генерацію
  `COMPLETE`; Restore Test обирає одну генерацію автоматично або через
  `-GenerationId`, тож компоненти з різних запусків не можуть змішатися.
- Архітектуру шляхів розділено на чотири незалежні корені: **RuntimeRoot**
  (комплект + `Tools\` + версійовані маніфести + логи скриптів
  `<RuntimeRoot>\LOGS`), **LIMSRoot**, **SystemLogRoot** та **BackupRoot**.
  `pathSettings.ArchiveRoot` видалено як production-концепцію.
  - `LIMSRoot=""` автоматично виявляє канонічний сервіс BRAVO (Name +
    DisplayName); Disabled — валідна ідентичність; відсутні або неоднозначні
    сервіси fail closed; явний `LIMSRoot` завжди перемагає.
  - `SystemLogRoot=""` резолвиться в `<EffectiveLIMSRoot>\ARCHIV\LOGS`;
    явне значення використовується точно. Trace/exchangAPI/BravoWeb живуть
    тут.
  - `BackupRoot=""` резолвиться в `<EffectiveLIMSRoot>\ARCHIV`; явне
    значення використовується точно. Усі три корені порожні — це типовий
    all-AUTO layout, тож постачальний `pathSettings` не містить шляхів,
    специфічних для машини.
  - Логи виконання PowerShell-скриптів завжди в `<RuntimeRoot>\LOGS`
    (хелпери: `<RuntimeRoot>\LOGS\HELPERS`), ніколи в data-корені.
  - Стан машини (`BRAVO_TASK_EXECUTION_STATE.json`,
    `BRAVO_ARCHIV_HEALTH_ALERT_STATE.json`, стан restore/version/VSS) та
    operation lock живуть під `%ProgramData%\BRAVO\{State,Locks}`.
  - Локальні призначення резервного копіювання —
    `BackupRoot\{MODEL,BLOG,BRAVOEXCH,BAZA_APP,BAZA_WWW}` — копія додатку
    це `BAZA_APP`, не `BAZA`.
  - Ретеншн логів скриптів, системних логів і резервних копій — три
    незалежні політики над трьома окремими коренями. Tools і маніфести
    резолвяться з RuntimeRoot; effective ConfigPath зберігається через
    guard, loader, runtime та заплановані завдання. `BRAVO_CONFIG_TEST` /
    `BRAVO_DRY_RUN` / `BRAVO_TASKS_DIAGNOSE` звітують налаштовані проти
    ефективних коренів і перевіряють їх під SYSTEM.
- Канонічний `bravo.ini` — це `%SystemRoot%\SysWOW64\bravo.ini` на x64 і
  `%SystemRoot%\System32\bravo.ini` на x86. Відсутній сервіс/INI/ключ тепер
  контрольовано валить; мовчазні фолбеки `LIMSRoot\Model`, `BLOG`,
  `bravoexch` та BRAVO_ROOT видалено.
- Production та dry-run виконують реальні перевірки читання джерела SYSTEM
  та create/write/read/delete. Archive і Maintenance поділяють
  `C:\ProgramData\BRAVO\Locks\BRAVO_OPERATION.lock`; логи виконання
  включають секунди та PID.
- SFTP використовує фактично налаштований endpoint, без передумови
  `google.com`.
  Завантаження Archive, BAZA_APP і BAZA_WWW мають окремі об'єкти результату,
  кроки консолі та діагностику; наявне порівняння WinSCP post-sync
  збережено.
- Збої створення, цілісності `7z t` та SHA512 розрізняються; збій SHA512 —
  це код завершення `42`. Свіжість Windows Update залишається лише для
  Health. Локальна генерація `COMPLETE` залишається complete, коли
  SFTP/SMB зазнає збою.
- Ретеншн працює за маніфестом генерації, захищає поточну та мінімальну
  кількість верифікованих повних генерацій, і застосовує окремий ретеншн до
  неповних/невдалих генерацій. Віддалені копії отримують маніфест генерації.
- Очищення VSS при жорсткому завершенні зберігає точні Shadow ID, що
  належать BRAVO, у `C:\ProgramData\BRAVO\State\BRAVO_VSS_OWNERSHIP.json`;
  наступний власник machine-wide lock видаляє лише ці ID. Сторонній/
  пошкоджений стан і невдале точне видалення за ID зберігаються і fail
  closed.
- Health тепер перевіряє той самий operation lock ProgramData, що
  використовують Archive і Maintenance, замість застарілого маркера,
  відносного до ArchiveRoot.

## 4.5.0-dev.3 — 2026-08-08

CODE IS NOT DATA. Комплект, LIMS, операційні журнали й резервні копії стали
чотирма незалежними поняттями, а не наслідками фізичного розташування одне
одного. Разом із цим — фактична перевірка прав SYSTEM замість припущень.

- **`RuntimeRoot`, `LIMSRoot`, `ArchiveRoot`, `BackupRoot` розділені.**
  Раніше `LIMSRoot` обчислювався як «каталог на рівень вище комплекту», а
  `ArchiveRoot` — як «каталог самого комплекту». Це працювало лише тоді,
  коли комплект випадково лежав усередині LIMS. Для комплекту в `C:\BRAVO`
  ті самі формули давали `LIMSRoot = "C:\"` і `ArchiveRoot = "C:\BRAVO"` —
  тобто журнали писалися б у каталог із виконуваним кодом, а джерелом LIMS
  вважався б корінь системного диска.

  Тепер три корені задаються в `BRAVO.config` явно; порожнє, відносне або
  некоректне значення — помилка конфігурації з назвою параметра
  (`Resolve-BravoDataRoot`), а не мовчазний здогад. Значення проходять
  зняття лапок, `ExpandEnvironmentVariables` і нормалізацію, і не залежать
  ані від поточного каталогу процесу, ані від `$PSScriptRoot`, ані від
  каталогу, з якого Планувальник запустив завдання.

  `RuntimeRoot` передається в завантажувач окремим параметром, тому
  `-ConfigPath C:\BRAVO\CONFIGS\SERVER1.config` більше не змушує шукати
  `modules\` і `VERSION.json` поруч із конфігурацією.

- **`Tools\` переїхали до `RuntimeRoot`.** `7za.exe`, `WinSCP.com`,
  `WinSCP.exe`, `WinSCPnet.dll` — це виконувані залежності комплекту під
  захистом маніфесту, а не дані бекапу. Доти, доки вони лежали в
  `ArchiveRoot`, перенесення архівів на інший диск тягнуло за собою
  перенесення виконуваного коду, а `ArchiveRoot` доводилося захищати ACL
  так само суворо, як сам комплект. Заразом Maintenance перестав шукати
  архіватор власним `Join-Path $ARCHIVE_ROOT "Tools\7za.exe"`: тепер
  джерело те саме, що в Archive.

- **Effective ConfigPath використовується всюди.** `-ConfigPath` тепер
  розкривається, нормалізується й нормалізованим іде в перевірку
  перемикачів безпеки, завантажувач і дочірні скрипти. Раніше
  `Test-BRAVORuntimeSecuritySettings` завжди читав
  `$PSScriptRoot\BRAVO.config` — тобто запуск із власною конфігурацією
  проходив перевірку ЧУЖОГО файлу, а та, за якою скрипт реально працював,
  лишалася неперевіреною. Порядок бар'єрів збережено: перевірка цілісності
  комплекту (код 33) лишається найпершою.

- **Діагностика завдань покриває всі production-завдання, включно з
  BAZASync.** Він був єдиним, чия неправильна реєстрація виявлялася б лише
  з відсутності даних у хмарі. Для кожного завдання перевіряється фактично
  зареєстроване визначення: `SYSTEM` / `ServiceAccount` / `Highest`,
  `Action.Path` = налаштований `powershell.exe`, наявність `-NoProfile`,
  `-NonInteractive`, `-ExecutionPolicy Bypass`, правильні `-File` і
  `-ConfigPath`, `WorkingDirectory` = каталог скрипта, ненульовий
  `ExecutionTimeLimit`, а також task-специфічні перемикачі (`-NoPause`,
  `-RunMissedRestoreOnly`, `-SyncBAZA`, `-NotifyOnSuccess`).

- **SYSTEM preflight перевіряє права по-справжньому.** Замість `Test-Path`
  виконується повний probe: створити → записати відомі байти → прочитати
  назад → видалити. Наявність каталогу нічого не гарантує: ACL може
  дозволяти перелічення й забороняти запис саме для SYSTEM, і тоді ротація
  падає вже на production. Перевіряються читання `RuntimeRoot`,
  `ConfigPath`, `modules\`, `Tools\`, `LIMSRoot`, `bravo.ini` і запис
  `ArchiveRoot`, `BackupRoot`, `LOGS\` та всіх каталогів призначення
  ротації.

- **Буква підключеного мережевого диска більше не може бути
  production-залежністю.** `Z:\BRAVO` існує лише в інтерактивному сеансі
  користувача: під SYSTEM такий шлях працює вручну й мовчки зникає вночі.
  І діагностика завдань, і dry-run позначають це помилкою й рекомендують
  UNC `\\server\share\...`.

- **Свіжість оновлень Windows лишилась тільки в `BRAVO_HEALTH`.** Це
  health-метрика, а не умова виконання: в Archive, Maintenance, Recovery,
  Tasks Install/Uninstall і Credentials Setup вона лише додавала WARNING
  (а з ним ненульовий код завершення) до операції, на результат якої вік
  патчів не впливає. Перевірки платформи — ОС, build, PowerShell, .NET,
  архітектура, API — лишились на місці всюди.

- Закрито 10 сценаріями `Runtime/01…10` у `BRAVO_SELF_TEST.ps1`, зокрема
  probe запису на справжніх тимчасових каталогах. Жоден сценарій не керує
  реальними службами й не змінює production-дані.

## 4.5.0-dev.2 — 2026-08-08

Ротація, міграція, архівація та retention програмних журналів доведені до
production-grade рівня. Зміна функціональна: змінюються розкладка журналів
на диску, discovery джерел, семантика нумерації та політики зберігання —
саме тому версія пакета підвищена, а не залишена попередньою.

- **`bravo.ini` шукається рівно за одним шляхом, визначеним архітектурою
  ОС.** `%SystemRoot%\SysWOW64\bravo.ini` на x64, `%SystemRoot%\System32\bravo.ini`
  на x86 — і жодного fallback. Раніше, якщо системного файлу не було,
  Discovery читав `bravo.ini` поруч із `bravo.exe`. На машині, де є обидва,
  це означало тиху роботу за чужою конфігурацією: Maintenance ротував би
  trace, якого служба не пише. Тепер відсутність файлу — керована помилка з
  назвою перевіреного шляху.

- **Відносний `[Debug]/FILE` резолвиться від каталогу інсталяції BRAVO.**
  `FILE=TraceSRV.out` при `D:\LIMS-NEW\bravo.exe` означає
  `D:\LIMS-NEW\TraceSRV.out` — не поточний каталог процесу, не ArchiveRoot і
  не `SysWOW64`, де лежить сам `bravo.ini`. Trace поза каталогом інсталяції
  не блокується (шлях може вести на окремий диск свідомо), але позначається
  окремим WARNING: це розбіжність між конфігурацією й очікуванням, яку
  оператор має побачити в журналі, а не з'ясовувати під час інциденту.

- **`exchangAPI`: обидва історичні шаблони імен + обов'язкова
  дедуплікація.** Пошук іде і за `exchangAPI_*.log`, і за `exchangAPI*.log`:
  перший не ловить поточний `exchangAPI.log`, другий писався не на всіх
  розгортаннях. `exchangAPI_1.log` відповідає обом, тому після злиття
  результатів виконується дедуплікація за `FullName` — інакше той самий
  фізичний файл обробився б двічі.

- **Apache: тільки журнали.** Фільтр `*.log` замість «усі файли каталогу».
  `httpd.pid`, `*.lock` і тимчасові файли — службові: Apache очікує знайти
  їх на місці після старту, а не в архіві за вчорашню дату.

- **BRAVO Web application logs обходяться рекурсивно зі збереженням
  структури.** `www\log` має вкладені каталоги (`API\`, `Integration\API\`),
  і в різних гілках трапляються однакові імена. Сплющування в один
  каталог-дату злило б різні `request.log` в одну послідовність і знищило б
  контекст походження, тому відносний шлях зберігається, а нумерація
  рахується окремо для кожного відносного каталогу:
  `API\request_1.log` та `Integration\API\request_1.log` незалежні.

- **Автоматична міграція старої структури.** `<ArchiveRoot>\Trace`,
  `<ArchiveRoot>\exchangAPI` і `<ArchiveRoot>\Br-a-vo.web` переїжджають під
  `<ArchiveRoot>\LOGS\...`. Просто перестати туди писати було замало:
  накопичена історія залишилася б поза будь-яким retention і поза очима
  оператора. Міграція ідемпотентна й неруйнівна — джерело видаляється лише
  після підтвердженого переміщення (призначення існує, джерела немає,
  розмір збігся), часткова невдача лишає решту для наступного запуску, а
  перезапис призначення неможливий. Плоскі журнали старого формату
  отримують каталог-дату за власним `LastWriteTime` і проходять через той
  самий sequence engine, тобто одразу стають частиною нормального циклу.

- **`CompressedLogDays` — окрема політика зберігання `.mdz`.**
  `ArchiveDays` відповідає на питання «коли пакувати каталог-дату»,
  `CompressedLogDays` — «коли видаляти вже спакований архів». Змішувати їх
  не можна: перше вимірюється тижнями, друге — місяцями, і спільне число
  означало б або роздутий диск, або втрату історії. Вік архіву рахується за
  датою в його імені, а не за `LastWriteTime`: час файлу змінює будь-яке
  копіювання комплекту. Видаляються лише архіви очікуваного формату свого
  компонента — жодного узагальненого `*.mdz`.

- **Структурований результат переміщення.** `Move-BRAVOLogWithSequence`
  повертає `Status/SourcePath/DestinationPath/SourceSize/DestinationSize/
  Sequence/Attempts/Error` — те саме джерело і для журналу, і для підсумку,
  і для тестів. Агрегована статистика компонента розширена до
  `знайдено / непорожніх / переміщено / порожніх / пропущено / помилок`.

- **Порожній журнал лишається в джерелі** — не переміщується, не
  видаляється, не перейменовується і не займає номер у послідовності.
  Відсутній trace — діагностичне повідомлення, не помилка: BRAVO створює
  його лише під час першої debug-події. Після запуску служби в журнал
  додано інформаційний рядок про те, чи trace з'явився заново; на код
  завершення це не впливає.

- Закрито 27 сценаріями `LogRotation/01…27` у `BRAVO_SELF_TEST.ps1` — на
  справжніх файлах у тимчасовому каталозі. Жоден сценарій не керує
  реальними службами: усе, що стосується BRAVO/Apache/exchangAPI,
  перевіряється на синтетичних об'єктах служб і файлових фікстурах.

## 4.5.0-dev.1 — 2026-08-05

Перший development-реліз циклу `4.5.0`. Відкриває нову модель гілок і
версій, описану в `RELEASE_POLICY.md`.

- **Ротація програмних журналів переписана: детерміноване джерело,
  детермінована нумерація, жодного перезапису.** До цієї зміни кожен із
  чотирьох компонентів шукав свої журнали власною здогадкою, і кожен
  помилявся по-своєму.

  BRAVO Trace шукався як `*.out` у `LIMSRoot` — хоча точний шлях і назву
  задає сам BRAVO в `bravo.ini`, секція `[Debug]`, ключ `FILE`. Тепер це
  єдине джерело істини: `Resolve-BRAVOInstallationDiscovery` віддає
  `TRACE_FILE` (з trim, зняттям лапок, розкриттям `%ENV%` і перевіркою,
  що шлях абсолютний), а `BRAVO.config` цей параметр не дублює —
  конфігурація trace належить BRAVO, не Maintenance. Неможливість
  визначити `[Debug]/FILE` — помилка конфігурації з поіменно названими
  `bravo.ini`, `[Debug]` і `FILE`, а не мовчазний пропуск.

  `exchangAPI` шукався фільтром `exchangAPI_*.log` відносно `LIMSRoot` —
  тобто пропускав поточний `exchangAPI.log` (єдиний, що існує завжди) і
  дивився не туди, де служба насправді працює. Джерело — фактичний
  робочий каталог служби: `Win32_Service.PathName`, а для служб під NSSM
  — `AppDirectory`/`Application` з гілки `Parameters` (де `PathName`
  вказує на сам `nssm.exe`). Файли `exchangAPI.log`, `exchangAPI_1.log`,
  `exchangAPI_2.log` тепер належать одній логічній послідовності, тому
  `exchangAPI_1.log` стає `exchangAPI_3.log`, а не `exchangAPI_1_1.log`.

  Apache і BRAVO Web application logs розділені структурно: `apache\logs`
  і `www\log` більше не змішуються в один каталог-дату.

  Усі програмні журнали переїхали під `<ArchiveRoot>\LOGS`:
  `Trace\`, `exchangAPI\`, `BravoWeb\Apache\`, `BravoWeb\Application\` —
  замість трьох окремих каталогів у корені `ArchiveRoot`.

- **`Move-WithSequence`/`Move-ExchangAPILogs` замінені спільним
  механізмом.** Дві майже однакові копії циклу переміщення розійшлися в
  поведінці рівно там, де це коштує даних: `Move-ExchangAPILogs`
  переміщував файл під тим самим іменем з `-Force`, тобто мовчки
  перезаписував уже наявний журнал у призначенні, а `Move-WithSequence`
  нумерував як `_000001` і після невдалої архівації повертався до вже
  використаних номерів.

  Тепер один `Move-BRAVOLogWithSequence`: номер — `MAX(наявних) + 1` у
  межах каталогу-дати (пропуски не перевикористовуються), ім'я
  підбирається безпосередньо перед кожною спробою (файл міг з'явитися між
  обчисленням і `Move`), `-Force` немає взагалі, а після переміщення
  звіряються три факти одночасно: джерела немає, призначення існує,
  розмір збігся з вихідним. Порожній файл не переміщується і не є
  помилкою. Кожен компонент завершується агрегованим рядком
  `знайдено / переміщено / порожніх / помилок`, а успішне переміщення
  показує обидва імені (`exchangAPI_2.log -> exchangAPI_6.log`).

- **Джерела журналів визначаються ДО зупинки служб.** Окремий блок
  `=== ДЖЕРЕЛА ЖУРНАЛІВ ===` друкує `bravo.ini`, `[Debug]/FILE`, робочий
  каталог `exchangAPI` і всі чотири каталоги призначення ще до того, як
  BRAVO зупинено: з'ясовувати «а звідки взагалі брати trace» під час
  простою служби — найдорожчий момент для цього питання. Журнали кожного
  компонента переміщуються лише після фактичного `Stopped` його служби.

- **Retention програмних журналів відокремлено від службового.**
  `Process-OldData` тепер викликається для кожної гілки окремо
  (`Trace`/`exchangAPI`/`Apache`/`BravoWeb`), каталог-дата видаляється
  лише після коду `0` і успішного `7z t`, а `Remove-OldLogFiles`
  лишається нерекурсивним whitelist-очищенням виключно верхнього рівня
  `LOGS\`. Заразом прибрано мертвий виклик `Remove-OldLogFiles` для
  каталогу `exchangAPI`: його whitelist ніколи не містив `exchangAPI_*.log`,
  тому старі журнали exchangAPI не видалялися взагалі.

- **Виправлено рядок етапу «Обробка trace і логів».** Він друкувався
  всередині блоку BRAVO Web, тому на інсталяції без Apache щоразу
  показував `SKIPPED — службу BRAVO не було зупинено`, хоча trace і
  exchangAPI щойно оброблені успішно.

- Закрито 21 сценарієм `LogRotation/01…21` у `BRAVO_SELF_TEST.ps1` —
  на справжніх файлах у тимчасовому каталозі, а не текстовим пошуком:
  нумерація, стабільний порядок джерела, незалежні послідовності для
  кожного `BaseName`, збереження наявного файлу призначення, звірка
  розміру після `Move`, NSSM-каталог і fallback.

- **`RELEASE_POLICY.md`.** Що дозволено випускати з кожної гілки:
  `developer` — лише `X.Y.Z-dev.N` / `X.Y.Z-rc.N`, `master` — лише
  `X.Y.Z`; гілки ніколи не несуть однакової версії; stable виникає лише
  promotion перевіреного RC, без нових функцій. Чек-лист відповідає на
  питання «що зробити перед випуском», політика — «що взагалі дозволено
  випускати звідси».

- **`releaseChannel` повернувся у `VERSION.json`.** AUD-016 колись
  вивів його з `.git/HEAD`, бо ручна синхронізація між гілками двічі
  підвела на fast-forward merge. Але розгорнутий на сервері комплект
  приходить ZIP-ом, копіюванням, SFTP або SMB — `.git` там немає взагалі,
  і канал нізвідки взяти. Причину AUD-016 усунуто інакше: гілки більше
  не можуть містити однакову версію, тому fast-forward між ними
  неможливий, а замість людської дисципліни працює механічний gate.

  `Resolve-BRAVOReleaseChannelFromGit` лишилась — уже не як джерело
  значення, а як перехресна перевірка (`ReleaseChannelMatchesGit`).

- **`ci\Test-BRAVOReleasePolicy.ps1` + крок CI.** Stable-версія на
  `developer` або `-dev`/`-rc` на `master` тепер валить CI, а не їде на
  сервер непоміченою. Перевіряє також `ModuleVersion`, наявність версії
  в `CHANGELOG.md` і заголовки `README.md` / `BRAVO_SETUP.md`. У Pull
  Request гілка береться з цільової (`GITHUB_BASE_REF`): promotion
  `developer` → `master` несе вже stable-версію і має перевірятись
  правилами `master`.

- **`ModuleVersion` = базова частина версії.** `ModuleVersion` це
  `[System.Version]` — prerelease-суфікса він не приймає, а
  `New-ModuleManifest` у Windows PowerShell 5.1 не має `-Prerelease`
  (перевірено на цільовій платформі). Тому маніфести модулів несуть
  `4.5.0`, а повна версія пакета (`4.5.0-dev.1`) завжди береться з
  `VERSION.json`.

- Закрито тестами `Version/DeveloperBranchCarriesPrereleaseVersion`,
  `Version/ReleaseChannelStoredInPackage`, `Version/ModuleManifests`,
  `Documentation/ReleasePolicyExists`,
  `Documentation/ReleasePolicyCoversVersionModel`,
  `ReleasePolicy/CiGateEnforcesBranchVersionChannel`.

- **Ручний запуск не через Планувальник тепер чекає на клавішу — в усіх
  трьох runtime, а не лише в Archive.** `BRAVO_ARCHIV.ps1` уже мав робочу
  паузу (`RawUI.ReadKey` з фолбеком на `Read-Host` для ISE);
  `BRAVO_HEALTH.ps1` приймав `-NoPause`, але ніде його не використовував
  — Health ніколи не чекав; `BRAVO_MAINTENANCE.ps1` не мав ні параметра,
  ні паузи взагалі. Обидва тепер працюють так само, як Archive.

  Спільна реалізація — `Wait-BRAVOManualExit` (`BRAVO.Console`) — не
  спрацьовує без явного дозволу: `-NoPause`, вимкнений `PauseOnExit` у
  `BRAVO.config`, `[Environment]::UserInteractive = $false` (сесія 0,
  де й виконуються SYSTEM-завдання) чи перенаправлений stdin — кожна з
  цих причин самостійно скасовує очікування. Для 6 ранніх `exit`
  guard-блоку (до `Import-Module`, коли жоден модуль BRAVO ще не
  довірений) — самодостатній інлайн-варіант без залежності від модулів,
  за тим самим принципом, що й сам guard.

  `Maintenance.Runtime.ps1` має майже 30 точок `exit`, розкиданих по
  всьому файлу. Замість редагування кожної — один зовнішній
  `try/finally`: `exit` усередині `try` гарантовано проходить крізь усі
  `finally` на своєму шляху, перш ніж процес завершиться (властивість
  PowerShell, перевірено емпірично, включно з вкладеними
  `try/catch/finally`), тому один `finally` на весь файл охоплює їх усі.

  Попутно знайдено й закрито реальну прогалину: `BRAVO_TASKS_INSTALL.ps1`
  додавав `-NoPause` вибірково за типом завдання — `Recovery` і
  `Maintenance` (нічний, найризикованіший) його не отримували взагалі.
  Не мало наслідків, доки в цих runtime не було паузи; після цієї зміни
  було б реальним ризиком зависання нічної автоматизації. Тепер
  `-NoPause` додається безумовно для кожного типу.

- Закрито тестами `Console/WaitManualExitChecksNoPauseFirst`,
  `Console/WaitManualExitNoPauseReturnsImmediately`,
  `Console/EarlyGuardExitsPauseBeforeClosing`,
  `Console/HealthPausesOnEveryExitPath`,
  `Console/MaintenancePausesOnEveryExitPath`,
  `Console/MaintenanceAcceptsNoPauseParameter`,
  `Console/EntrypointsForwardNoPauseToRuntime`,
  `Scheduler/EveryTaskTypeGetsNoPauseUnconditionally`.

- **Discovery: уточнене джерело істини для служби BRAVO — за прямою
  вказівкою користувача.** Три виправлення:

  1. **Ідентифікація служби BRAVO** — тепер Service name ТА Display name
     одночасно (`"BRAVO"` і `"BRAVO Service"`), а не будь-яке з них
     окремо. Сторонній сервіс із випадково схожим ім'ям більше не
     проходить як BRAVO.

  2. **`bravo.ini` шукається в системному каталозі Windows**
     (`%SystemRoot%\SysWOW64` на 64-бітній ОС, `\System32` на 32-бітній),
     а не поруч із `bravo.exe`, як вважалось раніше. Причина —
     WOW64 File System Redirector: BRAVO 32-бітний, і коли він пише в
     "System32", 64-бітна Windows прозоро перенаправляє це в SysWOW64;
     64-бітний PowerShell (типово для запланованих завдань), звертаючись
     до "System32" напряму, бачить каталог без редиректу — і файлу там
     просто немає. Підтверджено буквально: на машині розробки він
     справді лежить у `SysWOW64`, і початкова версія тестів це
     випадково довела, підхопивши реальний файл замість фікстури.
     Старий шлях (поруч із `bravo.exe`) лишився вторинним fallback.

  3. **`BACKUP_ROOT`** — каталог збереження бекапів тепер визначається як
     підкаталог `ARCHIV` усередині шляху встановлення служби BRAVO, а не
     LIMSRoot-відносний шлях. `BRAVO.config` використовує це значення як
     дефолт `pathSettings.BackupRoot`, лише якщо адміністратор не змінив
     `BackupRoot` вручну — override ніколи не перезаписується мовчки,
     той самий принцип, що й для решти discovery-полів.

  Закрито тестами `Discovery/BravoServiceRequiresNameAndDisplayNameMatch`,
  `Discovery/SystemDirectoryIsPrimaryBravoIniSource`,
  `Discovery/Win32UsesSystem32NotSysWOW64`,
  `Discovery/FallsBackNextToExecutableWhenSystemIniMissing`,
  `Discovery/BackupRootDerivedFromBravoRoot`,
  `Discovery/BackupRootOverrideWins`,
  `Discovery/ConfigUsesStrictBravoIdentityAndBackupRoot`.

  (Поле переймено на `BACKUP_ROOT` уже в цьому циклі — `ARCHIV_ROOT`
  збігалося з уже наявним `pathSettings.ArchiveRoot`, геть іншим
  поняттям: каталогом самого скрипта, де лежать `Tools\`/`LOGS\`.)

- **`Tools\TOOLS_MANIFEST.json` — маніфест переїхав у той самий
  каталог, що й самі утиліти.** Раніше шукався поруч зі скриптом
  (`$archivPath\TOOLS_MANIFEST.json`), окремо від `Tools\`, де
  фактично лежать `7za.exe`/`WinSCP.*`. Тепер — `Tools\TOOLS_MANIFEST.json`,
  узгоджено з `TOOLS_INTEGRITY.json` (TOFU-базова лінія), який завжди
  був там. Оновлено всюди: `BRAVO.config`, fallback-значення в усіх
  трьох runtime, `ci\Update-BRAVOToolsManifest.ps1`,
  `ci\Update-BRAVORuntimeManifest.ps1` (сам маніфест теж
  version-controlled і входить у `RUNTIME_MANIFEST.json` — довелось
  оновити шлях і там, інакше він випав би з перевірки цілісності
  мовчки), `README.md`, `SECURITY.md`.

  Закрито тестами `ToolManifest/ManifestPathIsInsideToolsDirectory`,
  `ToolManifest/ManifestFileLivesInsideTools`.

- **`pathSettings.ArchiveRoot` дефолтився в обчислений здогад, а не в
  каталог самого скрипта — корінь того, чому маніфест "губився".**
  Раніше: `Join-Path (Split-Path -Parent $ConfigRoot) "ARCHIV"` —
  «піднятись на рівень вище й зайти в підкаталог, що зветься буквально
  ARCHIV». Працювало лише випадково, коли комплект розгорнутий у теці з
  таким іменем. Запущений з git-чекауту (інша назва теки — наприклад,
  `ARCHIV_LIMS_MONOLITH`) — обчислення тихо вказувало на каталог, якого
  не існує, і `Tools\TOOLS_MANIFEST.json` "губився", хоча фізично лежав
  поруч зі скриптом. Тепер — `$ConfigRoot` напряму.

  Той самий недолік був і в `Resolve-BRAVOInstallationDiscovery`:
  legacy-fallback для `BACKUP_ROOT` (коли служби BRAVO не знайдено)
  теж комбінував `LIMSRoot + "ARCHIV"` — друга здогадка поверх першої,
  і гірша за власний дефолт `BRAVO.config`. Тепер у цьому випадку
  `BACKUP_ROOT` лишається порожнім, і перемагає дефолт `ArchiveRoot`.

  Закрито тестами `Discovery/ArchiveRootDefaultsToScriptDirectory`,
  `Discovery/BackupRootStaysEmptyWithoutRealService`.

- **Ручний запуск `BRAVO_ARCHIV.ps1` з відсутніми обов'язковими
  обліковими даними тепер сам пропонує їх налаштувати**, замість того
  щоб просто впасти з помилкою `Не вдалося завантажити пароль архiвiв`
  і змусити шукати окремий скрипт. Якщо запуск інтерактивний (не
  `-NoPause`, реальна консоль — та сама перевірка
  `[Environment]::UserInteractive -and -not [Console]::IsInputRedirected`,
  що вже охороняє паузу перед закриттям) і не вистачає `BRAVO_7Z_PASSWORD`
  та/або `BRAVO_SFTP_LOGIN`/`BRAVO_SFTP_PASSWORD` (останні — лише якщо
  компонент їх справді потребує), автоматично запускається
  `BRAVO_CREDENTIALS_SETUP.ps1 -Action Ensure -Component Required
  -StoreFor CurrentUser` окремим процесом (ізольовано, щоб не
  перезаписати глобальний стан поточного запуску) — і лише для
  поточного користувача; обліковий запис запланованого завдання
  (`-StoreFor ScheduledTaskAccount`) як і раніше налаштовується окремо
  через `BRAVO_SETUP.ps1`/`BRAVO_CREDENTIALS_SETUP.ps1`.

  Закрито тестами `Console/ArchiveOffersCredentialSetupOnlyWhenInteractive`,
  `Console/ArchiveCredentialSetupUsesEnsureAndCurrentUserOnly`,
  `Console/ArchiveCredentialSetupRunsAsIsolatedProcess`.

- **Лог-файл тепер показує обране джерело для MODEL/BLOG/BAZA**, а не
  лише "УВIМКНЕНО"/"ВИМКНЕНО" як раніше. Секція `=== ОПЦIЇ СКРИПТА ===`
  для кожного увімкненого компонента додатково виводить рядок
  `Джерело <TYPE>: <шлях> (<причина>)`, де причина береться з
  `bravoDiscoveryResult.Reasons` (наприклад, `bravo.ini [model]
  MODEL=D:\LIMS-NEW\Model\lims` або `legacy fallback: ...`) — той самий
  формат, що вже показує `BRAVO_SETUP.ps1 -ValidateOnly`. Якщо джерело
  не вдалось визначити — `ERROR`-рядок з тією ж причиною замість
  мовчазного `null`. BRAVOEXCH і BAZA WWW це вже мали (окремі блоки),
  тепер симетрично й для MODEL/BLOG/BAZA.

  Закрито тестами `Console/ArchiveLogsModelSource`,
  `Console/ArchiveLogsBlogSource`, `Console/ArchiveLogsBazaLocalSource`.

- **Health падав із "The property 'ActionCounts' cannot be found on
  this object" щоразу, коли синхронізація BAZA на SFTP увімкнена, а
  локальний каталог BAZA відсутній.** Той самий клас бага, що вже
  ловив AUD (`Get-AlertFingerprint` і `DifferenceCount` для `Kind =
  "Service"`), але в іншому полі й інших місцях: лише ОДИН з чотирьох
  способів побудови проблеми `"SFTPSynchronization"`
  (`Get-SFTPHealthIssues`, гілка "у хмарі відсутні...") насправді
  встановлює `ActionCounts`. Три інших ("не вдалося визначити локальне
  джерело", "локальний каталог не знайдено", "не вдалося порівняти
  каталоги") — ні, а консольний журнал і `Format-CompactSFTPIssue`
  зверталися до `$healthIssue.ActionCounts`/`$Issue.ActionCounts`
  напряму навіть усередині `if ($null -ne ...)` — під `Set-StrictMode`
  це падає ще до самого порівняння. Archive (де Health викликається
  in-process) ловив це як повну відмову health-check замість звичайної
  проблеми в звіті — оператор не отримував жодної тривоги.

  Новий `Get-BRAVOHealthIssueActionCounts` (той самий підхід, що вже
  має `Get-BRAVOHealthIssueField`: `PSObject.Properties['ActionCounts']`
  замість прямої крапки) замінив усі небезпечні звернення в обох
  місцях. Перевірено живим прогоном `BRAVO_HEALTH.ps1` за тих самих
  умов, що й реальний збій: третя проблема тепер коректно потрапляє у
  звіт (`SFTP BAZA: локальний каталог BAZA не знайдено; ...; типи
  розбіжностей: немає даних`) замість краху всього health-check.

  Закрито тестом `Health/SFTPSynchronizationToleratesMissingActionCounts`.

- **`BAZA_APP` шукався поруч із `LIMSRoot`, а не поруч із реальним
  `MODEL`/`BLOG` з `bravo.ini`.** `BAZA` не має власного ключа в
  `bravo.ini`, тому `BAZA_APP` завжди виводився як `<BRAVO_ROOT>\BAZA`
  — а `BRAVO_ROOT`, коли Windows-службу BRAVO не знайдено (типова
  dev/test-машина без встановленої служби, лише з конфігом), деградує
  до `LIMSRoot`-фолбеку. Реальний випадок: `bravo.ini` знайдено
  (системний каталог Windows не залежить від служби), `MODEL`/`BLOG` з
  нього коректно вказували на `D:\LIMS-NEW\...`, а `BAZA_APP` усе одно
  шукався в `C:\Users\...\Documents\BAZA` — зовсім іншому місці.

  Тепер, коли `MODEL` або `BLOG` вже взято з `bravo.ini`, `BAZA_APP`
  виводиться як сусідній каталог у тому самому корені інсталяції
  (`Split-Path -Parent` від `MODEL_SOURCE`/`BLOG_SOURCE`) — і лише
  якщо жоден з них з `bravo.ini` не прийшов, лишається старий
  `<BRAVO_ROOT>\BAZA` fallback.

  Закрито тестом
  `Discovery/BazaAppFollowsIniInstallationRootNotBravoRootFallback`.

- **SFTP: скрипт тепер сам створює відсутні кореневі каталоги**
  (`model`/`blog`/`bravoexch`/`baza_app`/...) замість того, щоб просто
  падати. Реальний випадок: WinSCP явно повідомляв `Error listing
  directory '/baza_app'. No such file or directory` — жоден із
  каталогів на сервері ще не існував, і кожна передача (як окремих
  файлів, так і синхронізація BAZA) провалювалася кодом 1.

  Новий `Initialize-BRAVOSFTPRemoteDirectories` викликається одним
  пакетним WinSCP-скриптом одразу після підтвердженого з'єднання, перед
  Send-FileViaWinSCP/Sync-FolderToSFTP — і в автоматичному потоці, і в
  ручній `-SyncBAZA`. `option batch continue` навмисно: `mkdir` на вже
  наявному каталозі повертає помилку (а після першого успішного запуску
  каталоги вже існують щоразу), тому виклик — best-effort і ніколи не є
  джерелом істини про успіх; реальний результат перевіряють окремі
  виклики передачі, які на це не зважають.

  Це оголило два раніше недосяжні StrictMode-баги в самій `Sync-FolderToSFTP`
  (аудит BAZA до цього завжди падав на "каталог не знайдено" ще до того,
  як доходило до цього коду):
  - `Get-BAZASFTPComparison` читав ім'я локального елемента порівняння
    через `.FullName` — а `$difference.Local` з WinSCP `CompareDirectories`
    це `WinSCP.RemoteFileInfo` (навіть для локальної сторони), а не
    `System.IO.FileInfo`: такої властивості там немає взагалі, лише
    `.FileName` (той самий API, що вже коректно працює через
    `$side.FileName` у `BRAVO.Health.Runtime.ps1`).
  - `Write-BAZASFTPComparisonAudit`/`Write-BAZARemoteNameCompatibilityAudit`
    викликали `Write-BRAVOLog -FileOnly` — цей перемикач існує лише на
    локальному шимі `Write-Log` (транслює його в `-NoConsole`), а сам
    `Write-BRAVOLog` такого параметра не має і падає з
    `InputValidationError`.

  Перевірено живим прогоном на реальному SFTP (Hetzner Storage Box):
  до фіксів — 0 з 6 файлів; після mkdir-фіксу — 6 з 6 файлів, але аудит
  BAZA падав на `.FullName`; після `.FileName`-фіксу — падав на
  `-FileOnly` при спробі залогувати 374 елементи аудиту; після всіх
  трьох фіксів разом — `374 з 374` файлів BAZA синхронізовано,
  `Каталог BAZA повнiстю синхронiзовано з /baza_app`.

  Закрито тестами `Console/ArchiveEnsuresSFTPDirectoriesBeforeTransfer`,
  `Console/BazaComparisonReadsFileNameSafely`,
  `Console/BazaAuditUsesNoConsoleNotFileOnly`.

- **Власний прогрес-бокс `Test-NetConnection` ("Attempting TCP connect",
  "Waiting for response") усе одно з'являвся в консолі поверх кроків
  BRAVO**, хоча мав бути прихованим. `Test-BRAVOTcpConnection` уже
  придушував його через `$ProgressPreference = 'SilentlyContinue'`, але
  локальне присвоєння (без `$global:`) ненадійне для цього конкретного
  командлета — відомий нюанс Windows PowerShell 5.1, коли сам
  `Test-NetConnection` не завжди резолвить preference-змінну лише з
  локального scope виклику.

  Тепер тимчасово підміняється ГЛОБАЛЬНЕ `$ProgressPreference`
  (з гарантованим відновленням попереднього значення в `finally`) —
  саме так, як і задумувалося коментарем, що вже існував у коді.

  Закрито тестом `Compatibility/TcpConnectionSuppressesGlobalProgress`.

- **`BRAVO_ARCHIV.ps1` друкував ПОВНИЙ заголовок Health усередині
  власного кроку "Перевірка резервних копій"** — "BRAVO HEALTH X.X.X /
  Установа / Початок" виглядало як друга незалежна програма всередині
  виводу Archive, з власною версією й міткою часу, хоча це один
  прогін. Реальний випадок (скріншот користувача): "дублювання
  зявляється при запуску BRAVO_ARCHIV.ps1 + BRAVO_HEALTH.ps1 — у
  кожного свої заголовки та етапи".

  `Invoke-BRAVOHealth` отримав новий `-SuppressHeader`, який передається
  лише зі шляху `Invoke-BRAVOHealthCheck` (`BRAVO.Health.psm1`) —
  вбудований виклик з Archive. Самостійний запуск `BRAVO_HEALTH.ps1`
  проходить іншим шляхом (без цього параметра), тому там заголовок
  лишається без змін. `Write-BRAVOHeader` (BRAVO.Console) отримав
  `-SuppressText`: приховує сам текст заголовка, але зберігає
  резервування порожніх рядків під прогрес-бар — без цього перші рядки
  вбудованого Health-звіту ризикували опинитися під смугою.

  Закрито тестом `Console/EmbeddedHealthSuppressesDuplicateHeader`.

- **Уніфіковано вбудований звіт Health усередині `BRAVO_ARCHIV.ps1`** —
  прибирання заголовка (див. вище) закрило лише частину проблеми
  (реальний скріншот користувача, зроблений після цього): вбудований
  виклик усе одно друкував ВЛАСНУ покрокову нумерацію `[N/5]` поряд із
  нумерацією Archive `[N/7]`, ВЛАСНИЙ підсумок (`Результат`/
  `Тривалість`/.../`Детальний журнал`) поряд із підсумком Archive —
  фактично два незалежні звіти замість одного. Плюс `SFTP MODEL:
  серверний SHA архіву недоступний; використано повний збіг
  віддаленого hash-файлу` показувалось як WARNING, хоча перевірка все
  одно успішна (просто іншим методом).

  `Write-BRAVOHealthStep` тепер пропускає власний друк `[N/5]` при
  `-SuppressHeader`, не збиваючи внутрішній лічильник кроків (від нього
  залежить нумерація кроку "Сповіщення"). `Complete-BRAVOHealthResult`
  придушує власний `Write-BRAVOSummary` — `Complete-BRAVOProgress`
  (очищення прогрес-бару) лишається безумовним. Фолбек на `.sha512`
  тепер логується як INFO, а не WARNING: перевірка успішна, це нотатка
  про метод, а не привід для уваги оператора. Разом з попереднім
  прибиранням заголовка вбудований виклик тепер показує лише те, що
  справді потрібно: значущі "Проблема ..." деталі (якщо є) і ОДИН
  підсумок Archive з ОДНИМ посиланням на лог-файл.

  Закрито тестами `Health/EmbeddedCallSuppressesStepNumbering`,
  `Health/EmbeddedCallSuppressesOwnSummary`,
  `Health/ServerSideHashFallbackIsInfoNotWarning`.

- **Зайвий порожній розрив між `[6/7]` і `[7/7]` усередині
  `BRAVO_ARCHIV.ps1`** — після прибирання заголовка й підсумку Health
  (див. вище) лишався фіксований блок із 6 порожніх рядків
  (`BRAVOConsoleProgressReservedLines`), який раніше захищав текст
  заголовка Health від накладання прогрес-бару. Без самого тексту
  захищати вже нічого, а блок лишався видимим розривом навіть тоді,
  коли Health не знаходила жодної проблеми для показу (реальний
  скріншот користувача). `Write-BRAVOHeader -SuppressText` тепер
  пропускає ввесь вивід одразу — і текст, і резервування рядків.

- **`BAZA_WWW` (бекап `{DocumentRoot}\BAZA` встановленого Apache) тепер
  визначається автоматично, а не задається вручну.** `Resolve-BRAVOInstallationDiscovery`
  шукає службу Apache2.4/Br-a-vo.web (той самий канал кандидатів, що й
  раніше), знаходить її `httpd.exe`, читає `<ServerRoot>\conf\httpd.conf`
  новим парсером `Get-BRAVOApacheDocumentRoot` і бере `DocumentRoot`
  звідти — а не вгадує його з розташування `apache\`. Синхронізація
  вмикається лише тоді, коли служба справді встановлена і `DocumentRoot`
  вдалось прочитати; каталог на SFTP лишається `baza_www`, без змін.
  `BRAVO.config` більше не містить окремої логіки пошуку (видалено
  ~130-рядковий `Find-BRAVOWebBAZASource` з обходом предків і евристикою
  "перша непорожня папка") — тепер це тонкий адаптер над результатом
  Discovery.

  Попутно знайдено й виправлено реальний баг, який виявився лише на
  живій машині з дійсно встановленою службою Apache: `BRAVO.Discovery`
  викликає `Get-BRAVOWmiInstance` (з `BRAVO.Compatibility`), не
  імпортувавши цей модуль сам — і те, що виклик модуля-споживача
  (наприклад, `BRAVO.Health.Runtime.ps1`) імпортує `BRAVO.Compatibility`
  РАНІШЕ, не робить її функції видимими всередині чужого модуля: кожен
  PowerShell-модуль має власний session state. Через це `WEB_ROOT` і
  `BAZA_WWW` мовчки лишались порожніми на машині з реально запущеною
  службою `Br-a-vo.web`, хоча той самий пошук служби прекрасно
  спрацьовував поза модулем. Виправлено додаванням явного
  `Import-Module BRAVO.Compatibility` на початку `BRAVO.Discovery.psm1`
  — той самий патерн, що вже застосовано в `BRAVO.Notifications`,
  `BRAVO.ArchiveRuntime`, `BRAVO.ArchiveHelpers`.

  Закрито тестами `Discovery/ApacheDocumentRootParserReadsQuotedForwardSlashPath`,
  `Discovery/ApacheDocumentRootParserIgnoresCommentedDirective`,
  `Discovery/BazaWwwUsesHttpdConfDocumentRoot`. Підтверджено живим
  прогоном `BRAVO_HEALTH.ps1` на машині з реальною службою
  `Br-a-vo.web`: `WEB_ROOT`, `HttpdConfPath`, `BAZA_WWW` заповнюються
  коректно зі справжнього `httpd.conf`.

- **Визначення BAZA обмежено рівно чотирма незалежними значеннями:
  `BAZA_APP_SFTP`, `BAZA_WWW_SFTP`, `BAZA_APP_LOCAL`, `BAZA_WWW_LOCAL`.**
  Раніше `componentSettings.Synchronization` називав ці прапорці
  `BAZALocal`/`BAZASFTP`/`BAZAWWWSFTP` — бареве `BAZA` без суфікса
  означало "APP", що легко сплутати з `BAZA WWW` при читанні коду чи
  конфігурації. Перейменовано наскрізно (`BRAVO.config`, `BRAVO.Archive`,
  `BRAVO.Health`, `BRAVO_DRY_RUN.ps1`, `BRAVO_SETUP.ps1`,
  `BRAVO_CREDENTIALS_SETUP.ps1`, `BRAVO_TASKS_INSTALL.ps1`) разом із
  похідними змінними (`bazaAppLocalSyncEnabled` тощо) і текстом логів
  ("Синхронiзацiя BAZA APP на SFTP" замість голого "BAZA"). Discovery-поля
  (`BAZA_APP`/`BAZA_WWW` — шляхи-джерела, не прапорці) і каталоги на SFTP
  (`baza_app`/`baza_www`) не чіпались — вони й так уже однозначні.

  **`BAZA_WWW_LOCAL` — нова функція**, а не просто перейменування: локальна
  копія `BAZA_WWW` (`{DocumentRoot}\BAZA` встановленого Apache/Br-a-vo.web)
  у каталог `BackupRoot\BAZA_WWW`, точно за тим самим принципом, що вже
  давно робить `BAZA_APP_LOCAL` (`Sync-Folders` через robocopy). За
  замовчуванням вимкнено (`$false`), як і `BAZA_APP_LOCAL`. Health отримав
  той самий read-only `robocopy /L` контроль актуальності, що вже був для
  `BAZA_APP_LOCAL` (спільна `Get-BAZALocalSyncHealthIssues`, раніше
  `Get-BAZALocalHealthIssues`, з новим параметром `-Label`).

  Закрито тестами `Discovery/ConfigDefinesExactlyFourBazaSyncFlags`,
  `Discovery/ArchiveReadsExactlyFourBazaSyncFlags`,
  `Console/ArchiveSyncsBazaWwwLocally`, `Health/BazaWwwLocalHealthCheckWired`.

- **`BRAVO_MAINTENANCE.ps1` відмовлявся запускатись, якщо каталог скрипта
  назвався не буквально `ARCHIV`.** Той самий крихкий здогад, що вже
  прибрано з `ArchiveRoot` (`pathSettings`, дивись запис нижче в цьому ж
  циклі) — і так само працював лише випадково, коли комплект розгорнутий
  саме в теці з таким іменем. Будь-яке інше розташування (наприклад,
  git-чекаут з іменем репозиторію) блокувало Maintenance повідомленням
  "Скрипт має запускатись лише з папки ARCHIV!" (код `90`) без жодної
  реальної причини — `ArchiveRoot`/`LIMSRoot` і так явно задаються
  окремо в `pathSettings`. Перевірку прибрано; жодне інше місце в
  комплекті на неї не покладалось.

- **`BRAVO_MAINTENANCE.ps1` мовчки пропускав до 3 із 7 етапів, коли
  `LIMSRoot` не вказує на реальний корінь LIMS-інсталяції.** `Check-MdFileSizes`
  сканував `$MODEL_PATH = "$ROOT_LIMS\Model"` — той самий крихкий
  LIMSRoot-відносний здогад, що вже прибрано з `MODEL_SOURCE` в Archive.
  Коли реальний каталог MODEL не збігався з цим здогадом (`LIMSRoot`
  вказував не на корінь інсталяції), `EnumerateFiles` кидав
  `DirectoryNotFoundException`, який ніхто не ловив аж до
  `Invoke-BRAVOMaintenanceEntrypoint`: `finally`-блоки встигали відновити
  служби й показати "Натисніть будь-яку клавішу", але етапи "Реставрація
  моделі"/"Обробка trace і логів"/"Очистка" пропускались мовчки, без
  видимої помилки в консолі (лише after-the-fact `Write-Error`, після
  натискання клавіші).

  Той самий здогад використовувала й **реставрація моделі через
  `bravocmd.exe`** (`$ROOT_LIMS\MODEL\lims`) та шлях до самого
  `bravocmd.exe` (`$ROOT_LIMS\bravocmd.exe`) — деструктивна операція, яка
  на нетиповій структурі диска так само вказувала б у порожнечу.

  Усі три джерела істини — `bravoDiscoveryResult.MODEL_SOURCE`,
  `.MODEL_PROJECT_FILE` (точне значення `MODEL=` з `bravo.ini`, те, що
  приймає `bravocmd.exe`) і `.BRAVO_ROOT` (каталог `bravo.exe`, де
  логічно лежить і `bravocmd.exe`) — з тим самим фолбеком на старий
  LIMSRoot-відносний шлях, коли Discovery нічого не знайшов (bravo.ini чи
  служба відсутні), тому поведінка на типовому розгортанні не змінюється.

  Перевірка: живий прогін на машині, де раніше падало на кроці
  "Перевірка розмірів .md" — тепер усі 7 етапів показуються й
  завершуються, результат УСПІШНО.

- **Заголовок `BRAVO_MAINTENANCE.ps1` дублював код установи:**
  "Установа: Тестова установа [0000000] [0000000]". `Write-BRAVOHeader`
  сам додає `[InstitutionCode]` до `-Institution`, а Maintenance передавав
  туди вже складений `$script:ObjectName` (`"$InstitutionName [$InstitutionCode]"`,
  той самий рядок, що йде в Slack/лог-підсумок) — замість самої лише
  назви, як роблять Archive і Health. Виправлено на `bravoSettings.InstitutionName`,
  узгоджено з обома іншими runtime. Підтверджено живим прогоном.

- **Консольний підсумок `BRAVO_MAINTENANCE.ps1` теж повторював установу**
  окремим рядком "Установа: ..." після "Попереджень: 0" — зайве, коли та
  сама інформація вже показана в заголовку рядком вище. Ні Archive, ні
  Health установу в підсумку не дублюють. Прибрано.

## 4.4.2 — 2026-08-05

Виправлення за результатами першого тестового розгортання на реальному
сервері. Обидва дефекти — не в тому, що BRAVO робить, а в тому, що він
**показує**: перевірка готовності звітувала «все гаразд» там, де запуск
би не відбувся, а діагностика виводила результат нечитабельним.

- **`BRAVO_DRY_RUN.ps1` не перевіряв цілісність комплекту.** Він звітував
  «помилок — 0» на комплекті, у `Tools\` якого лежали залишки старого
  розкладання; кожен запуск за розкладом на тому ж комплекті завершився б
  кодом `33`, бо entrypoint кличе guard, а dry-run — ні.

  Перевірка готовності, яка не перевіряє того, що перевіряє сам запуск,
  дає хибну впевненість — а це найгірше, що вона може зробити. Тепер
  dry-run виконує ті самі три перевірки (`33`, `34`, `35`), причому
  `Test-BRAVOVersionDowngrade` — з `-NoWrite`: dry-run не має права
  фіксувати розгортання, якого ще не було.

  Закрито тестами `DryRun/VerifiesRuntimeIntegrity` і
  `DryRun/DoesNotRecordVersionState`.

- **`OPERATIONS.md`:** два розділи за реальними симптомами цього
  розгортання — «сторонні скрипти в комплекті» (код `33`, найчастіша
  причина на свіжому сервері, з прямою забороною «узаконювати» знахідку
  оновленням маніфесту на сервері) і «Цей хост невідомий» для SFTP (це
  DNS та ім'я, що будується з логіна й шаблону, а не автентифікація).

- **Результат SYSTEM dry-run у `BRAVO_TASKS_DIAGNOSE.ps1` друкувався одним
  нечитабельним рядком.** `ConvertFrom-Json` у Windows PowerShell 5.1
  віддає JSON-масив **одним об'єктом**, не розгортаючи його в конвеєр, тому
  `@(... | ConvertFrom-Json)` давало масив із єдиного елемента-масиву: цикл
  виконувався один раз, `$result.Status` ставав `System.Object[]`, і весь
  звіт злипався у `[PASS PASS FAIL ...] Конфігурація Скрипти ...: шлях шлях`.

  Саме цей вивід читають, коли треба зрозуміти, чому завдання від `SYSTEM`
  не працює. Виявлено на тестовому сервері.

  Закрито двома тестами: функціональним (обидві форми, з перевіркою що
  хибна справді згортає) і AST-сканером усіх скриптів комплекту. Сканер
  саме по AST, а не підрядком, щоб не ловити власні пояснювальні коментарі.

## 4.4.1 — 2026-08-05

Патч безпеки, знайдений першим же тестовим розгортанням 4.4.0. Ставте
на сервер саме цю версію, а не 4.4.0.

- **Незавантажуваний `BRAVO_RUNTIME_GUARD.ps1` більше не вимикає весь шар
  цілісності.** `Test-Path` підтверджував лише наявність файлу. Якщо
  dot-source не виконувався — `ExecutionPolicy AllSigned` без підпису,
  синтаксична помилка, блокування файлу — entrypoint мовчки йшов далі:
  усі три перевірки (`33`, `34`, `35`) падали з `CommandNotFound`, не
  зупиняючи запуск, і справа доходила до `Import-Module`.

  Тобто найдешевшим способом обійти перевірку цілісності було не
  підбирати SHA-256, а зробити guard непрацездатним. Тепер dot-source
  обгорнуто в `try/catch`, а наявність усіх трьох функцій підтверджується
  через `Get-Command`; будь-який збій — код `33` до завантаження модулів.
  Виявлено під час тестового розгортання 4.4.0 на сервері з `AllSigned`.

  Закрито двома тестами: статичним (`try/catch` + `Get-Command` у всіх
  трьох entrypoint) і функціональним — справжній entrypoint поруч із
  guard-ом, що не парситься, мусить завершитись кодом `33`. До
  виправлення той самий сценарій давав `90`, тобто прохід повз перевірки.

- **`OPERATIONS.md`:** окремий розділ для `33` під `ExecutionPolicy
  AllSigned`. Це не атака, а політика виконання: заплановані завдання
  працюють (`-ExecutionPolicy Bypass`), ручний запуск із консолі — ні.
  Прямо сказано, чого робити не можна: знижувати політику машини заради
  зручності.

## 4.4.0 — 2026-08-05

Реліз для тестового розгортання. Основне — єдиний стиль операційної
консолі для всіх трьох runtime; дорогою закрито зовнішнє рев'ю, кілька
пунктів аудиту й два дефекти, через які моніторинг мовчав.

**Перед першим запуском на сервері:** `BRAVO_MAINTENANCE.ps1` цієї версії
жодного разу не виконувався наскрізь — його логування, шкала рівнів і
структура виводу змінені й перевірені статично, самотестом і на стенді,
але не живим прогоном. Перший запуск має бути ручним і під наглядом, не
за розкладом: Maintenance зупиняє служби LIMS, реставрує модель і
видаляє дані.

- **Єдиний стиль відображення для всіх трьох runtime.** `BRAVO.Console`
  існував і робив саме те, що треба — заголовок, нумеровані етапи
  `[1/7] Назва.....OK`, сталі кольори статусів, одна смуга прогресу,
  підсумок, — але користувався ним лише Archive. Health вивалював в
  консоль кожен запис журналу суцільним потоком `[LEVEL] текст` без
  жодного кольору; Maintenance малював `=== ЗАГОЛОВОК ===` і власну
  палітру. Оператор бачив три різні програми.

  Health і Maintenance переведено на `BRAVO.Console`: заголовок, етапи,
  підсумок із метриками. Вимкнений у конфігурації компонент не показуємо
  й не рахуємо — знаменник обчислюється за увімкненими, як це від
  початку робив Archive. Вимкнені BAZA, NAS/SMB і сповіщення дають
  `[1/4]…[4/4]`, а не `[1/7]…[7/7]` із трьома порожніми рядками.
  Реставрація моделі показується лише тоді, коли справді виконуватиметься
  цього запуску; якщо вона була запланована, але службу BRAVO не вдалося
  зупинити, рядок лишається — це не «не настав час», а заплановане й
  невиконане. У Health підсумок друкується з
  `Complete-BRAVOHealthResult`, через яку проходить кожен зі шляхів
  виходу, тому нова гілка не може лишитися без підсумку.

  Консольна половина журналу теж тепер іде через `BRAVO.Console`
  (`Set-BRAVOLogConsoleWriter`): `WARNING` із бізнес-логіки дописувався
  у хвіст відкритого рядка етапу й ламав розмітку рівно тоді, коли
  щось пішло не так. Це callback, а не залежність: журналювання —
  нижчий шар і має працювати там, де консолі немає взагалі.

  З підсумку Health прибрано метрики вимкнених призначень: рядок
  `NAS/SMB: True` читався як «перевірено й усе гаразд», хоча перевірки
  не було взагалі.

  Заголовок тепер зсуває вміст під смугу прогресу: у класичному хості
  `Write-Progress` малюється поверх верхніх рядків вікна й повертає їх
  лише на `-Completed`, через що заголовок і перші етапи були невидимі
  протягом усього запуску.

- **Health падав із кодом `90` щоразу, коли лежала керована служба.**
  Об'єкт проблеми `Kind = "Service"` не несе полів `DifferenceCount` і
  `ActionCounts`, а `Get-AlertFingerprint` читав їх у всіх проблем без
  розбору. Під `Set-StrictMode` це помилка, тому runtime завершувався
  внутрішньою помилкою **замість того, щоб надіслати тривогу**: рівно
  той тип мовчазного моніторингу, проти якого існує Health. Поля тепер
  читаються через `Get-BRAVOHealthIssueField`.

- **`LogLevel = "SUCCESS"` приховував помилки в Maintenance.** У
  локальній шкалі рівнів `SUCCESS=4` стояв вище за `ERROR=3`, тому
  найвища детальність відсікала саме помилки й попередження. Шкалу
  приведено до тієї, що в `BRAVO.Logging`, де `SUCCESS` свідомо нижче
  за `WARNING`. Ту саму пастку `BRAVO.Logging` виправив раніше — тут
  вона лишалася в копії.

- **`THREAT_MODEL.md` приведено у відповідність до коду.** Документ
  описував як відкриті три ризики, які код уже закрив: послаблення
  перемикачів безпеки в `BRAVO.config` (код `34`), відкат версії
  (код `35`) і секрет як звичайний .NET `string`. Модель загроз, що
  перебільшує ризик, шкодить не менше за ту, що применшує — власник
  ухвалює інфраструктурні рішення саме за її списком пріоритетів.

  Перероблено розділи 3 (`BRAVO.config` як AST, умови блокування,
  `BRAVO_ALLOW_WEAKENED_SECURITY`), 4 (`SecureString`-ланцюг і чесна межа:
  SFTP URL і пароль 7-Zip лишаються незанулюваними рядками), 7 (перевірка
  `34` стежить за перемикачами, не за самим призначенням), 8 (стан у
  `LOGS\BRAVO_VERSION_STATE.json`, `BRAVO_ALLOW_DOWNGRADE`, і прямо
  сказано, що це захист від помилкового відкату, не від зловмисного —
  файл стану лежить на тому самому сервері) і 11 (перелік пріоритетів
  перебудовано, закриті пункти винесено окремо).

  Дрейф закрито тестами `Documentation/ThreatModelReflectsImplementedControls`
  і `Documentation/ThreatModelHasNoStaleResidualRisk`.

- **Аудит #5: секрет із Credential Manager більше не матеріалізується як
  звичайний рядок.** `StoredCredential.Secret` тепер `SecureString`. У
  .NET рядок незмінний, тому його неможливо занулити — копія пароля
  лишалась у керованій купі до збирання сміття, і кожне читання
  створювало ще одну, а Archive/Health/Maintenance читають облікові дані
  кілька разів за запуск.

  Декодування blob'а йде в `char[]` (масив можна очистити) з посимвольним
  додаванням у `SecureString`; масив байтів і масив символів зануляються
  у `finally`. Повного відкритого пароля не існує в керованій пам'яті на
  жодному кроці читання.

  **SMB-шлях плейнтексту не створює взагалі:** новий
  `New-BRAVOSecureCredential` будує `PSCredential` напряму з
  `SecureString`. Раніше пароль SMB ставав рядком лише для того, щоб
  одразу перетворитись назад.

  `ConvertFrom-BRAVOSecureSecret` — єдина точка перетворення в
  плейнтекст, із детермінованим зануленням проміжного BSTR
  (`ZeroFreeBSTR`). `Get-BRAVOCredentialSecret` збережено без зміни
  сигнатури, щоб не переписувати 19 місць runtime одним махом.

  **Чесна межа задокументована в SECURITY.md:** рядок, повернутий із
  точки перетворення, лишається незанулюваним. Зміна прибирає зайві
  копії й робить кожне перетворення видимим, але не усуває плейнтекст як
  такий — WinSCP приймає URL `sftp://user:pass@host`, а 7-Zip пароль
  через stdin. Повне усунення потребує SFTP-автентифікації ключем.

  Покрито `Secrets/CredentialSecretIsSecureString`,
  `SecureSecretRoundTrip` (кирилиця й спецсимволи — C# декодує байти
  вручну), `SecureCredentialSkipsPlainText`,
  `SmbPasswordNeverBecomesPlainText`.

- **Літерали, що виглядають як облікові дані, прибрані з тестових
  фікстур.** У тесті `Protect-BRAVOLogSecret` лежали sftp-URL із паролем,
  повні Slack/Discord webhook-URL із токенами й паролі 7-Zip — записані
  літералами. Значення вигадані, але для сканера це справжні секрети:
  саме через них GitGuardian періодично піднімав інциденти, які
  доводилось закривати вручну.

  Альтернатива «додати виняток сканеру» гірша: виняток глушить і
  справжній витік у тому самому файлі. Тому фікстури тепер збираються з
  частин у рантаймі, а перевірки звіряються зі змінними — маскування
  тестується так само строго.

  Самотест `Secrets/NoCredentialShapedLiterals` не дає їм повернутись.
  Перевіряються лише **строкові літерали з AST**: коментарі й
  документація свідомо поза межами, бо там форма URL з обліковими даними
  потрібна, щоб пояснити, що саме маскується. Плейсхолдерами вважаються
  узагальнені слова (`pass`, `password`), маска `***`, підстановка
  формату `{0}` і посилання на змінну — останнє обов'язкове, бо
  `New-BRAVOSftpUrl` будує саме такий рядок із `${escapedPassword}`, і
  перша версія перевірки на цьому робочому коді спіткнулась.

- **Аудит Low #10: `Get-BRAVOWinSCPBusyMessage` формував текст в обхід
  єдиної точки санітизації.** Її результат іде у `Write-BRAVOLog`
  (Archive) і в `throw` (Health) — тобто в журнал і в сповіщення, — тоді
  як `Get-SanitizedWinSCPDiagnostic` застосовувалась лише до
  stdout/stderr WinSCP.

  Сьогодні витікати нема чому: в `$Availability.Processes` лежать самі
  `ProcessId`. Але `$Availability.Error` — це вільний текст із
  `$_.Exception.Message`, а найприроднішим розширенням діагностики «який
  саме WinSCP зараз працює» є `CommandLine` з `Win32_Process`, у якому
  лежить `sftp://user:password@host`. Тоді повідомлення про зайнятість
  стало б місцем витоку пароля в журнал і Slack/Discord.

  Тепер обидві гілки повідомлення проходять спільну санітизацію.
  Покрито двома самотестами: `Secrets/WinSCPBusyMessageIsSanitized`
  (пароль у `sftp://` і в `-password=` замаскований) і
  `Secrets/WinSCPBusyMessageKeepsDiagnostics` (PID і назва операції
  лишаються читабельними — інакше санітизацію почнуть обходити).

  На цьому закрито всі три Low-зауваження початкового аудиту (#8, #9,
  #10).

- **Аудит Low #9: вікно між створенням тимчасового WinSCP-файла й
  накладанням ACL.** `New-BRAVOWinSCPTemporaryScriptPath` створювала файл
  через `[IO.File]::Open`, а потім захищала його через `Set-Acl` —
  попри коментар, який стверджував, що файл створюється «атомарно».

  У вікні між цими двома діями файл існує з успадкованими від `%TEMP%`
  правами. Для запланованого завдання `%TEMP%` — це `C:\Windows\Temp`,
  куди має доступ значно ширше коло. Порожній файл секрету ще не
  містить, але **Windows перевіряє права в момент відкриття
  дескриптора, а не при кожному читанні**: відкритий у цьому вікні
  дескриптор переживає зміну ACL і прочитає облікові дані SFTP, які
  запише туди викликач.

  Тепер DACL будується ДО створення й передається у конструктор
  `System.IO.FileStream` разом із `FileSecurity` — файл ніколи не існує
  з успадкованими правами, вікна немає взагалі.

  Наявний функціональний тест `Runtime/ProtectedWinSCPTemporaryScript`
  посилено (жодного успадкованого правила, жодного зайвого SID), але
  сам по собі він цю ваду не ловить: **результат в обох схемах
  однаковий**, різниця лише у вікні. Регресійна перевірка це
  підтвердила — під час повернення старої схеми функціональний тест
  лишився зеленим. Тому додано статичний
  `SFTP/TemporaryScriptCreatedWithFinalAcl`, який вимагає `FileSecurity`
  у конструкторі `FileStream` і забороняє виклики `Set-Acl`/`Get-Acl` у
  цій функції. Виклики шукаються в AST, а не пошуком підрядка: текст
  функції містить слово `Set-Acl` у коментарі, що пояснює її
  відсутність.

- **Аудит Low #8: порожні `catch {}` ковтали діагностику.** У комплекті
  було 35 порожніх `catch`, з них 11 — без жодного пояснення. Проблема
  не в тому, що блок порожній (частина з них законна: прибирання у
  `finally`, де початкова помилка важливіша), а в тому, що він **мовчить
  без причини** — саме тоді, коли діагностика потрібна найбільше.

  Три з них були не діагностичною, а **безпековою** проблемою:
  `Remove-BRAVOWinSCPSensitiveTemporaryScript` затирає й видаляє
  тимчасовий WinSCP-скрипт, який містить облікові дані SFTP. Мовчазна
  помилка означала, що файл із секретом лишається в `%TEMP%`, і ніхто
  про це не дізнається. Тепер — `WARNING` з іменем файлу, який треба
  видалити вручну.

  Решта отримала `DEBUG` (завершення процесу після таймауту, DNS-запит
  локальної IP для сповіщення, читання попереднього стану завдань,
  дренаж потоків) або `Write-Warning` (невидалене тимчасове завдання
  Планувальника — наступний запуск діагностики впав би на імені, що вже
  існує). У `BRAVO.Compatibility` логування свідомо не додано: це
  найнижчий шар, він завантажується до `BRAVO.Logging` і навмисно не має
  від нього залежності — тепер це записано в самому `catch`, а не
  мається на увазі.

  Самотест `Diagnostics/NoSilentEmptyCatch` вимагає, щоб кожен порожній
  `catch` у production-комплекті або логував, або **всередині блоку**
  пояснював, чому логування тут недоречне.

- **Захист від відкату на старішу версію (новий код завершення `35`).**
  Четвертий залишковий ризик із THREAT_MODEL §11. Усі наявні перевірки
  звіряють комплект із його **власним** маніфестом — старий, внутрішньо
  узгоджений комплект проходить їх бездоганно, разом із вразливостями,
  які відтоді закрили, і без перевірок, яких у ньому ще не існувало.
  Найпростіший спосіб вимкнути `Enforce` — не ламати його, а розгорнути
  версію, де його ще не було.

  Сервер запам'ятовує найвищу версію, яку на ньому запускали
  (`LOGS\BRAVO_VERSION_STATE.json`: `highestVersion`, `sourceCommit`,
  `recordedAt`), і відмовляється виконувати старішу. Свідомий відкат —
  через `BRAVO_ALLOW_DOWNGRADE=1`.

  Файл стану навмисно НЕ поводиться як маніфест: пошкоджений або
  відсутній — не блокує. Він не є еталоном довіри, і його втрата не
  мусить зупиняти backup; наступний успішний запуск запише його наново.
  Ручний запуск `BRAVO_RUNTIME_GUARD.ps1` перевіряє версію з `-NoWrite`,
  щоб діагностика не змінювала стан, який вона перевіряє.

  Чесна межа задокументована в SECURITY.md і OPERATIONS.md: той, хто має
  права підмінити комплект, зазвичай має права й видалити файл стану.
  Перевірка робить відкат помітним і таким, що потребує ще однієї
  свідомої дії; проти випадкового відкату вона працює повністю.

  Покрито `VersionState/*` (8 тестів, включно з повним циклом запису на
  диск) і `ExitCodes/VersionDowngradePriority`.

- **Захист перемикачів безпеки в `BRAVO.config` (новий код завершення
  `34`).** THREAT_MODEL §11 називав це третім залишковим ризиком; окремо
  виявилось, що коментар у `BRAVO_RUNTIME_GUARD.ps1` уже посилався на
  `Test-BRAVORuntimeSecuritySettings` як на наявну перевірку — функції не
  існувало. Документація обіцяла захист, якого не було.

  `BRAVO.config` навмисно не входить до `RUNTIME_MANIFEST.json`: він
  різний на кожному сервері, спільного еталонного хешу не існує. Через це
  він лишався єдиним файлом комплекту, який можна змінити без сліду — а в
  ньому є перемикачі, що вимикають решту захисту:
  `toolIntegritySettings.Mode = "Warn"` (підмінений `7za.exe` більше не
  блокує) і `backupConsistency.Mode ≠ "VSS"` (архів без VSS-знімка).
  Рядок у текстовому файлі коштує дешевше за підміну бінарника.

  Значення читаються **розбором AST** (`[Parser]::ParseFile`), без
  виконання: завантажити `BRAVO.config` означало б виконати довільний
  PowerShell-код ще до перевірки. Послаблення лишається можливим, але
  вимагає двох дій у двох різних місцях — правки конфігурації й
  `BRAVO_ALLOW_WEAKENED_SECURITY=1`, за зразком уже наявного
  `BRAVO_ALLOW_UNSUPPORTED_OS`. Друга дія лишає слід поза комплектом.

  Обхід через обчислюване значення (`$m = "Warn"; Mode = $m`) статично не
  підтверджується й тому блокує так само — інакше він був би дешевшим за
  пряме послаблення.

  Код `34` у контракті стоїть нижче за `33` (там факт підміни), але вище
  за `32` і `20`: доки перемикачі вимкнені, будь-який успіх нижче
  означає менше, ніж здається. Покрито `ConfigSecurity/*` (8 тестів) і
  `ExitCodes/SecuritySettingsWeakenedPriority`.

  Під час розробки функціональний тест виявив дефект, якого не було б
  видно в рев'ю: `return ,@()` віддає порожній масив як один елемент, і
  зайве `@()` на місці виклику робило з нього масив із порожнім рядком —
  конфігурація, яка взагалі не згадує ці налаштування, помилково
  вважалася послабленою. Обидва місця тепер із поясненням у коді.

- Зовнішнє рев'ю 2026-08-05, P2: [OPERATIONS.md](OPERATIONS.md) —
  операторський runbook. README пояснює, як налаштувати; матриця в
  розділі 12 — де шукати причину. Не було документа, який відповідає на
  питання «зламалось, які дії зараз». Кожен із 12 кодів завершення
  (`20`–`90`) отримав розділ за структурою: симптом, що означає, **чого
  не робити**, команди діагностики, безпечне виправлення, умова
  ескалації. Плюс сценарії поза кодами: розбіжність контекстів
  `SYSTEM`/адміністратора, оновлення `7za`/WinSCP, помилка Discovery,
  ransomware, відновлення на чистий сервер.

  Розділ «чого не робити» — не оформлення, а суть документа. Найдорожча
  помилка в історії репозиторію (порада видалити `TOOLS_INTEGRITY.json`)
  належала саме до цієї категорії, для якої не існувало місця в
  документації. Тому в runbook зафіксовані як заборони: не видаляти
  маніфест і не оновлювати його на сервері (`32`/`33`), не підганяти
  `sftpHostKey` під те, що прийшло по мережі (`50`), не видаляти
  пошкоджений архів — він навмисно лишається для діагностики (`41`), не
  «лікувати» health ручним запуском Archive (`70`), не запускати
  Archive і Maintenance при підозрі на ransomware — вони перезапишуть і
  видалять те, що ще вціліло.

  Покрито самотестами `Documentation/OperationsRunbook*` (наявність,
  повнота за кодами завершення, наявність «чого не робити» щонайменше у
  8 сценаріях, критичні сценарії поза кодами, заборона поради видалити
  маніфест).

- Зовнішнє рев'ю 2026-08-05, P1 «документація не встигає за кодом»:
  - **README описував застарілу модель довіри до `Tools/`.** Розділ 1
    досі подавав trust-on-first-use як основний контроль і радив
    «видаліть `TOOLS_INTEGRITY.json`, щоб прийняти нову базову лінію»,
    хоча код уже блокував запуск за `TOOLS_MANIFEST.json` (код `32`).
    Ризик не теоретичний: адміністратор, який після security-алерту
    сумлінно виконає застарілу інструкцію, власноруч легітимізує
    підмінений бінарник. Розділ переписано під фактичну модель
    (`Enforce`, сторонні DLL, заборона автостворення маніфесту);
    `TOOLS_INTEGRITY.json` лишився описаним, але явно позначений як
    додатковий шар виявлення дрейфу, а не еталон. Охороняється
    самотестами `Documentation/ReadmeDescribesManifestToolTrust` і
    `ReadmeNeverAdvisesDeletingManifest` — другий забороняє будь-яку
    пораду видалити маніфест цілісності.
  - **`SECURITY.md` містив `[заповнити]` замість контакту й SLA.**
    Політика без строків не є політикою. Розділ 2 заповнено конкретним
    каналом (приватний репозиторій — Issue з міткою `security` або
    власник; Security Advisory, якщо репозиторій стане публічним) і
    таблицею строків: підтвердження 2 робочі дні, первинна оцінка 5,
    виправлення критичної вразливості 7–14 календарних днів. Самотест
    `Documentation/SecurityPolicyHasNoPlaceholders` не дає заглушці
    повернутись. Це скасовує свідоме рішення версії 4.2.0 лишити
    заглушки як є.

## 4.3.0 — 2026-08-04

- Аудит P3/P4/P5:
  - **P3.** Усі сторонні GitHub Actions зафіксовані на повний commit SHA
    замість рухомого тега (`@v4` можна переписати, 40-символьний SHA —
    ні). Версія PSScriptAnalyzer закріплена через `-RequiredVersion`,
    інакше нове правило ламає CI без жодної зміни коду. Охороняється
    самотестами `StaticAnalysis/ActionsPinnedToCommitSha` і
    `AnalyzerVersionPinned`.
  - **P4.** `VERSION.json.sourceCommit` — повний 40-символьний git-hash.
    Короткий `buildId` не давав однозначної відповіді, який саме код
    розгорнуто: короткі hash збігаються й погано шукаються в історії.
    `ci\Update-BRAVOVersionStamp.ps1` проставляє обидва поля, зберігаючи
    форматування файлу (`ConvertTo-Json` у PowerShell 5.1 переформатовує
    весь файл і вже ламав самотест).
  - **P5.** [THREAT_MODEL.md](THREAT_MODEL.md) — 9 сценаріїв
    (компрометація адміністратора, підміна Tools і runtime, витік
    credentials, ransomware, VSS, підміна призначення, rollback,
    паралельні запуски), кожен із явним розділом залишкового ризику.
    Найбільший незакритий — ransomware на SFTP-призначення: воно
    доступне на запис тими самими обліковими даними, немає
    immutable-сховища. Самотест вимагає наявності розділу залишкового
    ризику, щоб модель не перетворилась на рекламу.
  - `.gitleaks.toml`: SHA-256 у маніфестах цілісності — не секрети.
    Виняток навмисно вузький (`condition = "AND"`): лише 64-hex, лише в
    двох файлах маніфестів.

- Аудит P2: цілісність усього PowerShell-комплекту, а не лише `Tools/`.
  - `RUNTIME_MANIFEST.json` (version-controlled) — еталонні SHA-256 54
    файлів: `.ps1`, `.psm1`, `.psd1`, `VERSION.json`,
    `TOOLS_MANIFEST.json`.
  - `BRAVO_RUNTIME_GUARD.ps1` — перевірка виконується **до**
    `Import-Module`, тому guard навмисно самодостатній (лише .NET, без
    жодного модуля BRAVO): інакше довелося б завантажити модуль, щоб
    перевірити модулі. Усі три entrypoint dot-source-ять його першим і
    завершуються кодом `33` (`RuntimeIntegrityViolation`).
  - Блокує змінений хеш, відсутній файл і **підкинутий сторонній
    `.ps1`/`.psm1`** — останній може бути dot-source-нутий або
    підхоплений як модуль. Відсутній чи пошкоджений маніфест — теж
    відмова.
  - `ci\Update-BRAVORuntimeManifest.ps1` — оновлення на робочій станції;
    CI-крок «Integrity manifests are current» не дасть змержити
    застарілий маніфест (інакше свіжий комплект заблокував би сам себе).
  - `BRAVO.config` навмисно поза маніфестом (сервер-специфічний), але
    послаблення захисту через нього тепер гучне: усі три runtime пишуть
    `WARNING`, якщо `toolIntegritySettings.Mode` не `Enforce`.
  - Чесні межі задокументовані в `SECURITY.md` 4.1: сам guard і
    entrypoint уже виконуються на момент перевірки — повне закриття
    потребує Authenticode-підпису (P0.3, не реалізовано).

- Рев'ю попереднього кроку виявило дві прогалини в захисті `Tools/` —
  обидві виправлено:
  - **Health більше не запускає інструменти, цілісність яких не
    підтверджена.** Попереднє рішення («Health read-only, тому не
    блокуємо») було обґрунтоване хибно: небезпечний не запис на SFTP, а
    сам запуск `WinSCP.com` / завантаження `WinSCPnet.dll` — підмінений
    бінарник виконує довільний код з правами `SYSTEM` незалежно від
    того, що робить Health. Тепер `Test-SFTPHealthConfiguration`
    пропускає всю SFTP-гілку (єдиний шлях до `Tools/` у Health), а сам
    Health завершується кодом `32`. Локальні перевірки (служби, диски,
    вік копій) інструментів не запускають і виконуються далі.
  - **Сторонній `.exe`/`.dll`/`.com` у `Tools/` тепер блокує запуск** у
    режимі `Enforce`, а не лише повідомляється. Причина — DLL
    side-loading: підміняти `WinSCP.exe` не обов'язково, достатньо
    підкласти DLL з відповідним іменем у той самий каталог, і жоден хеш
    у маніфесті не зміниться. Самотест
    `ToolManifest/UnknownExecutableIsReportedNotBlocking`, який
    закріплював стару поведінку, замінено на
    `ToolManifest/UnknownExecutableBlocksInEnforce` і
    `ToolManifest/UnknownDllBlocksInEnforceWarnsInWarn`.

- Аудит P1 (найнебезпечніший сценарій: підмінений інструмент запускається
  від `NT AUTHORITY\SYSTEM`): цілісність `Tools/` тепер БЛОКУЄ запуск, а
  не лише попереджає.
  - Новий version-controlled `TOOLS_MANIFEST.json` — еталонні SHA-256
    усіх семи виконуваних файлів `Tools/` (не лише `.exe`: підміна
    `7za.dll` не менш небезпечна). Потрапляє на сервер разом з
    комплектом і проходить код-рев'ю як звичайна зміна.
  - `Test-BRAVOToolManifestIntegrity` (`BRAVO.Compatibility`): режим
    `Enforce` (типово) зупиняє Archive і Maintenance з кодом `32`
    (`ToolIntegrityViolation`) і надсилає критичне сповіщення; Health
    як read-only діагностика звітує рівнем `ERROR`, не блокуючи себе.
    Режим `Warn` (`$global:toolIntegritySettings.Mode`) лишає стару
    поведінку для міграції.
  - Маніфест **ніколи** не створюється й не оновлюється автоматично.
    Відсутній, порожній чи пошкоджений маніфест у `Enforce` — теж
    відмова: інакше найпростішим обходом було б просто видалити еталон.
  - Сторонній `.exe`/`.dll`/`.com` у `Tools/` повідомляється окремо, але
    не блокує запуск (може взагалі не використовуватись).
  - `ci\Update-BRAVOToolsManifest.ps1` — оновлення еталона на робочій
    станції; без `-Apply` лише показує розбіжності.
  - Новий код завершення `32` має пріоритет вище за `LockBusy`, щоб
    подія безпеки не губилась у Планувальнику як буденне «зайнято».
  - 11 нових самотестів (`ToolManifest/*`, `Runtime/ToolManifest*`,
    `ExitCodes/ToolIntegrityViolationPriority`), включно з перевіркою,
    що маніфест у репозиторії відповідає реальним `Tools/` — інакше
    свіжий комплект заблокував би сам себе на першому запуску.

- Аудит P1 (PSScriptAnalyzer майже не блокував небезпечні патерни):
  CI блокував лише `Severity=Error`, а `PSAvoidUsingInvokeExpression`,
  `PSAvoidUsingConvertToSecureStringWithPlainText`,
  `PSAvoidUsingUsernameAndPasswordParams` та інші виключались
  **глобально** — тобто новий небезпечний код у будь-якому файлі теж
  мовчки проходив CI.
  - Новий `PSScriptAnalyzerSettings.psd1`: явний блокуючий
    security-набір (`IncludeRules`) + інформаційний прохід для решти.
  - Глобальні `-ExcludeRule` для security-правил прибрані. Натомість
    11 точкових `SuppressMessageAttribute` із `Justification` біля
    конкретних функцій (плюс 3 для хибних спрацювань правила на
    параметрах, чия назва містить «Credential», але які не є секретом).
  - `New-BRAVOPlainTextCredential` (`BRAVO.Credentials`) — блок
    `ConvertTo-SecureString` + `New-Object PSCredential` був
    продубльований у Archive- і Health-runtime; тепер це одна функція з
    одним точковим виключенням замість двох розсіяних.
  - Новий CI-крок «Заборонені патерни»: `Invoke-Expression`/`iex`,
    мережеве завантаження коду (`DownloadString`/`Net.WebClient`),
    секрет у `-ArgumentList`, `ExecutionPolicy Bypass` поза allowlist
    із шести файлів, де він легітимний. Коментарі ігноруються.
  - PSScriptAnalyzer тепер обходить файли поодинці: окремі правила
    здатні кинути `NullReferenceException` на конкретному файлі й
    обірвати весь аналіз, замаскувавши решту знахідок.
  - Побічно виправлено знайдене цим набором: `clear` → `Clear-Host` і
    `$x -ne $null` → `$null -ne $x` (Maintenance), два мертвих
    присвоєння (`$compatibilityIssues` в Archive, `$pendingAge` в
    Health).
  - Самотест: `StaticAnalysis/SecurityRulesAreBlocking`,
    `StaticAnalysis/NoGlobalSecurityRuleExclusions` та ще три —
    охороняють від повернення глобальних виключень.

- Внутрішній код-рев'ю, рефакторинг: `Get-SanitizedWinSCPDiagnostic`
  (маскування паролю/host key у діагностиці WinSCP.com) перенесено зі
  `BRAVO.Archive.Runtime.ps1` у спільний `BRAVO.ArchiveRuntime` — раніше
  функція була продубльована лише в Archive, а `Invoke-WinSCPHealthSession`
  (`BRAVO.Health.Runtime.ps1`) повертав `Output`/`ErrorOutput` без
  санітизації взагалі; тепер обидва runtime використовують одну спільну
  реалізацію, і Health-сесія санітизує результат одразу в джерелі.
- Внутрішній код-рев'ю (не з формального аудиту, точкові виправлення):
  - `Enter-BRAVOWinSCPProcessLock` (`BRAVO.ArchiveRuntime`) тепер приймає
    явний параметр `-LogPath` замість мовчазного покладання на
    `$global:logPath` — якщо модуль колись імпортується до ініціалізації
    конфігу, функція явно повертає помилку замість створення lock-файлу
    у непередбачуваному відносному шляху.
  - `Get-HostInformation` (`BRAVO.Notifications`) логує `WARNING`, якщо
    `$global:hostInformationSettings` взагалі не ініціалізовано — раніше
    public IP lookup тихо трактувався як вимкнений без жодного сліду.
  - `New-BRAVOVSSSnapshotLink` (`BRAVO.Archive.Runtime.ps1`): шляхи для
    `cmd.exe /c mklink` тепер явно квотуються.
  - `BRAVO_ARCHIV.ps1`/`BRAVO_HEALTH.ps1`/`BRAVO_MAINTENANCE.ps1`:
    невдалий `Import-Module` на старті (пошкоджене розгортання) тепер
    завершує процес кодом `90` (`InternalError`) замість довільного
    коду виключення PowerShell — дотримання контракту кодів завершення
    навіть на найранішому етапі entrypoint.

- AUD-001 з ARCHIV_LIMS_MONOLITH_FULL_AUDIT.md (P0.1): доданий CI —
  `.github/workflows/ci.yml`, `windows-latest` (проєкт цільово Windows
  PowerShell 5.1, не PowerShell 7 — між ними вже траплялись реальні
  поведінкові розбіжності в цьому репозиторії, тому раннер саме
  Windows, кроки через `shell: powershell`). Запускається на кожен
  push і PR у `master`/`developer`: парсинг усіх `.ps1`/`.psm1`/`.psd1`,
  UTF-8 BOM (обов'язковий для PowerShell-файлів, заборонений для
  `.md`), валідність JSON, `PSScriptAnalyzer` (блокує на
  `Severity=Error`, `Warning`/`Information` — інформаційно, кілька
  правил навмисно виключено як такі, що суперечать усталеній
  архітектурі — `PSAvoidUsingWriteHost`/`PSAvoidGlobalVars`), повний
  `BRAVO_SELF_TEST.ps1`, сканування секретів (`gitleaks`, окрема
  Linux-джоба).

  **Явно НЕ зроблено:** GitHub branch protection (required status
  checks, заборона прямого push у `master`) — CI лише показує статус,
  технічно ще не блокує merge, доки власник репозиторію не ввімкне це
  вручну в налаштуваннях GitHub. `SECURITY.md`/`RELEASE_CHECKLIST.md`
  оновлені, щоб чесно відображати цей проміжний стан.

- AUD-016 з ARCHIV_LIMS_MONOLITH_FULL_AUDIT.md: усунено структурну
  причину повторюваного бага з `releaseChannel`. Раніше значення
  зберігалося як буквальний рядок, що вручну підтримувався різним на
  `master` (`"stable"`) і `developer` (`"development"`) — кожен merge
  `developer` → `master` вимагав окремого follow-up commit; у цій самій
  сесії fast-forward-мержі двічі мовчки протягували значення не в той
  бік (спочатку `"development"` на `master` після мержу PR, потім
  `"stable"` назад на `developer` після виправлення).

  `VERSION.json.releaseChannel` тепер — нейтральний fallback
  (`"stable"`), **однаковий на обох гілках**. Реальний channel визначає
  новий `Resolve-BRAVOReleaseChannelFromGit` (`BRAVO_CONFIG_LOADER.ps1`)
  напряму з `.git/HEAD` (без виклику `git.exe`): `master`/`main` →
  `stable`, `developer` → `development`, будь-яка інша гілка, detached
  HEAD або відсутній `.git` (розгорнутий production-сервер) — fallback
  на статичне значення з `VERSION.json`. Новий `ReleaseChannelSource`
  (`git-branch`/`VERSION.json`/`legacy`) у метаданих версії показує,
  звідки взято ефективне значення.

  Додано self-test `Version/ReleaseChannelResolvedFromGitBranch`
  (`Resolve-BRAVOReleaseChannelFromGit` із синтетичним `.git/HEAD`),
  `Version/DeveloperBranchResolvesToDevelopmentViaGit`,
  `Version/StaticReleaseChannelIsNeutralFallback`.

  Під час розробки виявлено ще один класичний PowerShell-гачок:
  непереданий параметр типу `[string]` дефолтить у `""`, а не `$null` —
  перевірка `if ($null -eq $GitHeadContent)` для визначення "чи викликач
  передав -GitHeadContent явно" завжди була `$false`, тому функція
  ніколи не читала реальний `.git/HEAD`. Виправлено через
  `$PSBoundParameters.ContainsKey('GitHeadContent')`.

- AUD-008 з ARCHIV_LIMS_MONOLITH_FULL_AUDIT.md (P1.6): sanity-check
  обсягу backup. Технічно валідний архів (7za test + SHA512 збігається)
  все одно може бути підозріло малим через неправильне джерело, зламані
  permissions чи неповний VSS exposure. Нові
  `Test-BRAVOBackupSizeAnomaly`/`Get-BRAVOValidArchiveSizeHistory`
  (`modules\BRAVO.ArchiveHelpers`) порівнюють розмір щойно створеного
  архіву з медіаною останніх валідних (hash-підтверджених) архівів того
  самого компонента; новий `backupMonitoring.SizeSanity` у `BRAVO.config`
  (`Enabled`/`HistoryCount`/`MinimumBytes`/`MaxSizeDropPercent`).
  Перший backup компонента (без історії) не вважається аномалією.
  Виявлена аномалія НЕ блокує backup — лише `WARNING` у журналі й статус
  кроку `Архівація <компонент>` підвищується до `WARNING`, що потрапляє в
  лічильник попереджень і Slack/Discord-сповіщення.

- AUD-004 з ARCHIV_LIMS_MONOLITH_FULL_AUDIT.md (P0.4): доданий restore
  drill — `BRAVO_RESTORE_TEST.ps1`. Читабельний і навіть SHA-512/7za-
  перевірений архів доводить лише незмінність байтів, не відновлюваність
  системи; новий скрипт бере найновіший локальний backup із коректним
  `.sha512` для кожного увімкненого компонента (`MODEL`/`BLOG`/`BRAVOEXCH`,
  `-Component` для одного або всіх), запускає `7za t` (перевикористано
  `Test-SevenZipArchiveIntegrity`), розпаковує в ІЗОЛЬОВАНИЙ тимчасовий
  каталог (не production-шлях, ACL SYSTEM+Administrators+поточний
  користувач, видаляється одразу після перевірки — навіть при помилці,
  через `finally`), звіряє кількість розпакованих файлів проти
  `-MinimumFileCount` і повертає контрактний exit code (`0`/`10`/`41`)
  та машинно-читаний JSON (`-ResultPath`/`-AsJson`). Сповіщення в
  Slack/Discord — лише при `WARN`/`FAIL`, якщо не задано
  `-SkipNotification`. Read-only діагностика: не видаляє, не переміщує й
  не змінює жоден існуючий backup, елевація не потрібна.

  Новий спільний компонент `Invoke-BRAVOSevenZipExtraction`
  (`modules\BRAVO.Compatibility`) — розпакування архіву, дзеркалить уже
  наявний `Invoke-BRAVOSevenZipIntegrityTest` (той самий
  ProcessStartInfo/stdin-пароль патерн, пароль ніколи не потрапляє до
  командного рядка чи логів).

  Restore drill НЕ входить до типового набору завдань
  `BRAVO_TASKS_INSTALL.ps1` — рекомендовано (розділ 6.1 README.md)
  додати окреме щотижневе/щомісячне завдання Планувальника вручну.

- AUD-007 з ARCHIV_LIMS_MONOLITH_FULL_AUDIT.md (P1.1/P1.2): захист від
  неоднозначного й дрейфового discovery. `Resolve-BRAVOInstallationDiscovery`
  тепер позначає `Ambiguous.BravoRoot`/`Ambiguous.WebRoot`, якщо знайдено
  кілька служб BRAVO/Apache із РІЗНИМИ виконуваними файлами (ознака
  stale/дублюючої інсталяції) — `Test-BRAVODiscoveryResult` блокує
  валідацію для будь-якого увімкненого компонента, що залежить від
  неоднозначного кореня. Додано `Save-BRAVODiscoveryBaseline` і
  `Compare-BRAVODiscoveryBaseline`: `BRAVO_SETUP.ps1 -ValidateOnly`
  порівнює поточний discovery-результат зі збереженим
  `LOGS\DISCOVERY_BASELINE.json` (поза git) і повідомляє про дрейф
  джерел відносно останнього підтвердженого запуску (лише попередження,
  не блокує); новий switch `-ConfirmDiscoveryBaseline` явно фіксує
  поточний результат як baseline.

  Під час розробки виявлено й виправлено реальний баг у самому модулі
  `BRAVO.Discovery`: ідіома `return ,@($collection.ToArray())`
  (застосована раніше для фіксу розгортання 1-елементного масиву в
  скаляр під Set-StrictMode -Version 2.0 на Windows PowerShell 5.1) при
  ПОРОЖНІЙ колекції створює масив з ОДНИМ елементом-порожнім-масивом, а
  не порожній масив — той самий клас бага, лише в інший бік. Спроба
  виправити через `Write-Output -NoEnumerate` натомість ламала виклики,
  де результат додатково обгортається `@(...)` на боці клієнта
  (подвійне обгортання). Остаточне рішення: звичайний `return
  $collection.ToArray()` у `Test-BRAVODiscoveryResult` і
  `Compare-BRAVODiscoveryBaseline`, а всі точки виклику (в
  `BRAVO_SETUP.ps1` і `BRAVO_SELF_TEST.ps1`) уніфіковано завжди
  обгортають виклик `@(...)` — єдиний послідовний контракт, який
  коректно повертає масив для 0, 1 і N елементів незалежно від стилю
  виклику.

- AUD-017 з ARCHIV_LIMS_MONOLITH_FULL_AUDIT.md: виправлено застарілий
  рядок у `SECURITY.md` (розділ 8), який стверджував, що
  `RELEASE_CHECKLIST.md` "наразі не існує" — файл вже доданий раніше
  (P2.6). Розділ 8 тепер лише чесно перелічує те, що справді ще не
  реалізовано (threat model, CI/CD gate, SFTP/SMB key auth,
  `AppLocker`/`WDAC`/`gMSA`), без згадки вже виконаних пунктів.
  Контакт і SLA в розділі 2 (`[заповнити]`) свідомо лишені як є —
  власник репозиторію ще не надав реальні значення.

- CLAUDE_CODE_TZ_ARCHIV_LIMS_MONOLITH.md: визначення джерел резервного
  копіювання (`MODEL`, `BLOG`, `BRAVOEXCH`, `BAZA_APP`, `BAZA_WWW`,
  `BRAVO_ROOT`, `WEB_ROOT`) тепер відбувається автоматично на основі
  активної інсталяції BRAVO (служба `BRAVO`, служба Apache, файл
  `bravo.ini`), з повним ручним перевизначенням через
  `$global:discoverySettings` у `BRAVO.config`. Новий модуль
  `modules\BRAVO.Discovery\` (`Get-BRAVOServiceExecutablePath`,
  `Find-BRAVOServiceByCandidates`, `ConvertFrom-BRAVOIniFile`,
  `Resolve-BRAVOInstallationDiscovery`, `Test-BRAVODiscoveryResult`)
  реалізує пріоритетний ланцюг: явний override → значення з `bravo.ini`
  → попередня LIMSRoot-відносна поведінка (legacy fallback) — 100%
  зворотної сумісності для інсталяцій без служби BRAVO/Apache або без
  `bravo.ini`. Слабка евристика `Find-BRAVOExchSourceDirectory`
  (фіксований список кандидатів) замінена: значення з `bravo.ini`
  (`BEXCH=`) тепер має найвищий пріоритет, а старі жорстко задані
  кандидати (`exchangAPI`, `bravoexch`, `C:\bravoexch`) лишаються лише як
  запасний варіант. `Archive.Runtime.ps1`/`Health.Runtime.ps1`/
  `Maintenance.Runtime.ps1` не змінювались — вони читають ті самі
  глобальні змінні (`$global:sourcePaths`, `$global:bazaPaths` тощо), які
  тепер заповнюються результатом discovery замість прямих обчислень.

  `BRAVO_SETUP.ps1 -ValidateOnly` виводить новий розділ
  `=== DISCOVERY ДЖЕРЕЛ ===` (знайдені служби, шлях `bravo.ini`, кожне
  джерело з поясненням походження значення) і викликає
  `Test-BRAVODiscoveryResult` для перевірки увімкнених джерел і
  каталогів призначення — без аварійного завершення самого wizard.
  `BRAVO.config` свідомо НЕ виконує жорстку валідацію (throw) при
  звичайному завантаженні: увімкнені за замовчуванням компоненти
  (`MODEL`/`BLOG`/`BRAVOEXCH`) на сервері без реальної інсталяції LIMS
  зламали б кожен виклик `Import-BravoConfiguration`, включно з
  `BRAVO_SELF_TEST.ps1`.

  Додано self-test `Discovery/IniParserHandlesRealBravoIniFormat`,
  `Discovery/ResolvesFromServiceAndIniWithoutOverride`,
  `Discovery/ExplicitOverrideWinsAndIsNeverReplaced`,
  `Discovery/LegacyFallbackWhenNoServiceFound`,
  `Discovery/ValidationDetectsMissingEnabledSourceOnly`,
  `Discovery/WiredIntoConfigLoaderAndSetup`.

  Під час розробки `Test-BRAVODiscoveryResult` спершу повертав масив
  помилок через `return @($errors)`, що на Windows PowerShell 5.1 і
  `Set-StrictMode -Version 2.0` розгортається пайплайном у скаляр при
  рівно одному елементі — виклик `.Count` на такому скалярі (рядку) падав
  з `PropertyNotFoundStrict`, бо `String` не має `.Count` до PowerShell 7.
  Виправлено уніарною комою (`return ,@($errors.ToArray())`), що
  гарантує повернення масиву незалежно від кількості елементів.

## 4.2.13 — 2026-08-04

- P2.7 з плану виправлень: виправлено дрібні зауваження документації.
  README.md більше не має дубльованого рядка-заглушки `BRAVO_*.ps1` у
  дереві каталогів (розділ 2) — дерево тепер перелічує реальні файли
  комплекту, включно з `SECURITY.md`/`RELEASE_CHECKLIST.md`/`VERSION.json`
  і каталогом `modules`. Додано матрицю діагностики за кодом завершення
  (розділ 12): для кожного коду (`20`–`90`) — найімовірніша причина і де
  саме в журналі шукати деталі, доповнює вже наявну таблицю значень
  кодів і `LastTaskResult` Task Scheduler. Пункти аудиту про lifecycle
  `.partial`, manifest архіву й restore drill свідомо НЕ додано до
  README — ці функції ще не реалізовані (P1.4/P1.5/P0.5), документувати
  їх як наявні означало б написати неправду; прогалини вже чесно
  перелічені в `SECURITY.md`/`RELEASE_CHECKLIST.md`. Опис підтримуваних
  версій ОС і чітке розділення development/stable вже було зроблено
  раніше (P0.4/P0.6) — цей пункт лише перевірено, без змін.

  Під час розробки матриці власний новий self-test спершу хибно падав
  через несподіваний артефакт: у PowerShell зворотна лапка `` ` `` є
  символом екранування навіть у звичайному подвійному рядку, тому
  `"| `31` |"` тихо перетворювалось на `"| 31 |"` (без лапок) ще на
  етапі парсингу — Contains-перевірка порівнювала вже спотворений
  рядок і завжди повертала false. Виправлено переходом на одинарні
  лапки для цього шаблону.

- P2.6 з плану виправлень: додано `RELEASE_CHECKLIST.md`. Розділ 1 —
  пункти, які реально виконуються сьогодні й частина яких уже забезпечена
  self-test (`Version/ModuleManifests`, `Version/BuildIdSurfacedInRuntimes`,
  `Version/StableBranchNotDevelopmentChannel`). Розділ 2 — свідомо окремо
  винесені рекомендації аудиту, які в цьому репозиторії ще не
  автоматизовано (PSScriptAnalyzer, secret scanning, підписаний release
  manifest, restore drill тощо) — не позначені чекбоксами обов'язкового
  виконання, щоб чек-лист не створював хибного враження виконаної роботи.
  Додано self-test `Documentation/ReleaseChecklistExists` і
  `Documentation/ReleaseChecklistCoversRequiredSteps`.

- P2.4 з плану виправлень: додано `SECURITY.md` — підтримувані версії
  (продукт і ОС/PowerShell), порядок повідомлення про вразливості, модель
  секретів (Credential Manager, `Protect-BRAVOLogSecret`, очищення
  script-scope змінних), модель довіри до Tools (TOFU, чесно
  задокументовані відсутні Authenticode/Fail-режим/підписані завдання),
  модель ACL, обмеження Credential Manager (прив'язка до облікового
  запису, відсутність gMSA), політика оновлення. Документ описує
  фактичний поточний стан, включно з відомими незакритими прогалинами —
  не видає заплановане за вже реалізоване. Секції SLA/контакту для
  повідомлення про вразливості лишено як явний placeholder для власника
  репозиторію. Додано self-test `Documentation/SecurityMdExists` і
  `Documentation/SecurityMdCoversRequiredSections`.

- P1.6 з плану виправлень (`ARCHIV_LIMS_MONOLITH_AUDIT_FIXES.md`): Health
  тепер окремо повертає `LocalVerified`/`SftpVerified`/`SmbVerified` у
  result object (усі 7 гілок `return Complete-BRAVOHealthResult`), а не
  лише агрегований `Status`/`IssueCount` — зовнішній моніторинг більше не
  втрачає деталізацію "локальні копії в порядку, а SFTP деградував" за
  єдиним `Status = "Critical"`. Кожен напрямок обчислюється незалежним
  викликом (`Get-BackupHealthIssues`/`Get-BAZALocalHealthIssues`/
  `Get-SFTPHealthIssues`/`Get-SMBHealthIssues`) — жоден не перериває
  виконання інших при відмові, тому сам механізм перевірок не
  редагувався, лише додано `Get-BRAVOHealthDestinationSummary`, яка
  зводить уже наявні незалежні списки issues у три прапорці. Додано
  self-test `Health/DestinationSummaryAlgorithm` (функціональний, на
  синтетичних issues) і `Health/DestinationSummaryWiredIntoAllResults`
  (текстовий, підтверджує підключення до всіх 7 місць повернення).

- P1.8 з плану виправлень (`ARCHIV_LIMS_MONOLITH_AUDIT_FIXES.md`):
  `BRAVO_OPERATION.lock` (спільний exclusive-lock Archive/Maintenance)
  тепер містить структуровані JSON-метадані замість голого
  `"PID=...; Started=...; Config=..."`: `pid`, `processStartTime`
  (реальний час старту процесу з `Get-Process`, не лише PID — відрізняє
  той самий PID, перевикористаний після перезавантаження сервера, від
  справді активного запуску), `hostname`, `operation`
  (`Archive`/`Maintenance`), `startedAt`, `packageVersion`, `config`.
  Сам механізм lock не змінено — це вже реальний ексклюзивний файловий
  handle (`FileShare.None`), який Windows звільняє автоматично при
  аварійному завершенні процесу, тому окремої перевірки "живий PID перед
  видаленням stale lock" не було потрібно, на відміну від класичних
  PID-файлів. Додано self-test `Scheduler/OperationLockMetadata`.

- P1.9 з плану виправлень (`ARCHIV_LIMS_MONOLITH_AUDIT_FIXES.md`):
  катастрофи ErrorRecord навколо завантаження `BRAVO.config` і читання
  Credential Manager (SFTP/SMB/архів/webhook) в Archive/Health/Maintenance
  друкували `$_.Exception.Message` через `Write-Host`/`Write-Error`
  напряму в консоль, минаючи єдину точку масковки секретів
  (`Write-Log`/`Write-BRAVOLog`/`Write-HealthLog`, яка вже маскує
  `Protect-BRAVOLogSecret`). Тепер ці catch-блоки маскують повідомлення
  винятку одразу при захопленні — так безпечним лишається кожне подальше
  читання відповідних script-scope змінних (`credentialInitializationError`,
  `archiveCredentialInitializationError`, `smbCredentialInitializationError`,
  `notificationCredentialInitializationError`,
  `ArchiveCredentialError`/`NotificationCredentialError` у Maintenance), а
  не лише перший вивід. Додано self-test
  `Runtime/CredentialAndConfigErrorsMaskedAtCapture`.

- P1.10 з плану виправлень (`ARCHIV_LIMS_MONOLITH_AUDIT_FIXES.md`):
  `hostInformationSettings.PublicIPLookupEnabled` у `BRAVO.config` тепер
  `$false` за замовчуванням — раніше кожен запуск Health/Maintenance
  звертався до `api.ipify.org`/`checkip.amazonaws.com`, зайвої зовнішньої
  залежності, яка розкриває стороннім сервісам факт і час запуску backup.
  Внутрішній fallback у `Get-HostInformation` (`BRAVO.Notifications`) на
  випадок відсутньої конфігурації узгоджено з тим самим `$false`. Якщо
  вимкнено, `Get-HostInformation` не робить жодного мережевого запиту й
  одразу повертає `PublicIP = "вимкнено"`. Додано self-test
  `Notifications/PublicIPLookupDisabledByDefault`.

- P0.4 з плану виправлень (`ARCHIV_LIMS_MONOLITH_AUDIT_FIXES.md`):
  формалізовано мінімально підтримувану ОС трьома рівнями — Supported
  (Windows Server 2019+, Windows 10/11, PowerShell 5.1), Legacy best-effort
  (Server 2012 R2, Server 2016, без гарантій) і Unsupported (Windows 7,
  Server 2008 R2, PowerShell 3.0). Раніше README декларував єдиний
  розмитий baseline "Windows 7 / Server 2008 R2 або новіша", без жодної
  різниці в поведінці між дуже старою й сучасною системою. Нова
  `Get-BRAVOOSSupportTier` (`BRAVO.Compatibility`) визначає рівень при
  кожному запуску Archive/Health/Maintenance і завжди пише в журнал точну
  версію ОС, build, PowerShell і .NET, незалежно від рівня. `Legacy
  best-effort` лише попереджає; `Unsupported` блокує production-запуск
  (код `30`, `InvalidConfiguration`) — продовжити свідомо можна лише через
  явний override `BRAVO_ALLOW_UNSUPPORTED_OS=1` в середовищі процесу.
  Для Health, яка може викликатися програмно через dot-source
  (`Invoke-BRAVOHealthCheck`), заборона повертається як звичайний
  `Status = "ConfigurationError"`, а не через `exit`, щоб не завершувати
  процес виклика́ча. Додано функціональні self-test на синтетичних
  Win32_OperatingSystem-подібних даних (Get-BRAVOOSSupportTier не можна
  протестувати на реальній іншій ОС) і текстову перевірку підключення
  guard-у в усі три runtime.

- P1.7 з плану виправлень (`ARCHIV_LIMS_MONOLITH_AUDIT_FIXES.md`):
  `Remove-OldBackupSets` більше не може видалити останню перевірену
  копію компонента. Раніше retention був прив'язаний лише до календарного
  віку (`archiveRetentionDays`) — серія невдалих backup, після якої всі
  ще валідні (SHA512 збігається) комплекти виявились старшими за retention,
  могла видалити їх усі й лишити компонент без жодної придатної копії.
  Новий `BRAVO.config`-параметр `minimumRetainedVerifiedBackups`
  (за замовчуванням `1`) захищає N найновіших перевірених комплектів від
  видалення незалежно від віку; список кандидатів на видалення будується
  через `Select-Object -Skip $minimumRetainedCount` на вже відсортованому
  за спаданням часу списку. Додано текстову перевірку self-test, що
  підтверджує підключення механізму в реальний код, і окрему функціональну
  перевірку алгоритму відбору на синтетичних даних (Archive.Runtime.ps1
  безумовно запускає `Main` при dot-source, тому саму функцію в self-test
  безпечно викликати не можна).

- Упорядковано release channels (P0.6 з плану виправлень
  `ARCHIV_LIMS_MONOLITH_AUDIT_FIXES.md`): `VERSION.json.releaseChannel`
  тепер відповідає гілці — `development` на `developer`, `stable` на
  `master`. Додано self-test `Version/StableBranchNotDevelopmentChannel`,
  який визначає поточну git-гілку і забороняє `releaseChannel=development`
  на `master`/`main`; перевірка м'яко пропускається, якщо `.git`
  недоступний (розгорнутий release-пакет без клону репозиторію). У
  README задокументовано відповідність гілка → канал.

- Повторний аудит (`ARCHIV_LIMS_MONOLITH_REPEAT_AUDIT.md`, P1) вказав: після
  релізного коміту `v.4.2.12` у код внесено суттєві зміни (StrictMode-фікси,
  VSS exposure, ACL runtime, нове логування, маскування секретів, integrity
  preflight, формальна модель exit code, класифікація restore errors,
  виправлення тегів журналу), але `VERSION.json` і всі 13 module manifests
  продовжували показувати `4.2.12` — дві збірки з однаковим номером версії
  могли мати різний код і різну поведінку.
- `VERSION.json` отримав нове обов'язкове для нових релізів (але не для
  вже розгорнутих старих копій) поле `buildId` — короткий git-hash коміту,
  з якого зібрано випуск. `Get-BravoVersionMetadata`
  (`BRAVO_CONFIG_LOADER.ps1`) читає його як необов'язкову властивість,
  щоб оновлення поверх старішого `VERSION.json` без `buildId` не ламалось.
  Значення прокидається як `$global:ScriptBuildId`, той самий шаблон, що
  вже використовувався для `ScriptVersion`/`ScriptDate`.
- Archive, Health і Maintenance тепер показують build ID у консолі/журналі
  та в Slack/Discord-сповіщеннях поруч з версією й датою (`Версiя та дата
  скрипта: 4.2.13 вiд 2026-08-04` + окремий рядок `Збірка (build): ...` в
  Archive; `(build ...)` у сповіщеннях Health і Maintenance).
- `ModuleVersion` усіх 13 module manifests і версія в заголовках `README.md`
  та `BRAVO_SETUP.md` синхронізовано з `VERSION.json` (`4.2.13`).
- Додано self-test `Version/BuildIdSurfacedInRuntimes` (build ID справді
  прокидається у всі три runtime) і розширено `Version/AuthoritativeLoader`
  перевіркою, що `ScriptBuildId` відповідає `buildId` у `VERSION.json`.

## 4.2.12 — 2026-08-03

- Виправлено хибне тегування підсумкового рядка `Результат:` у
  `BRAVO_ARCHIV`: заголовок секції health-check (`=== ПЕРЕВІРКА СТАНУ
  РЕЗЕРВНИХ КОПІЙ ===`) виставляв компонент журналу на `HEALTH` і нічого не
  повертало його назад на `SUMMARY`, тому фінальний рядок з результатом
  усього запуску потрапляв у лог під тегом `[HEALTH]` навіть тоді, коли
  сам health-check пройшов успішно, а `ПОМИЛКА` була викликана чимось
  іншим (наприклад провалом перевірки цілісності одного з архівів). Тепер
  `Set-BRAVOLogComponent -Component 'SUMMARY'` явно виставляється перед
  цим рядком.

- Формальний контракт кодів завершення (`modules/BRAVO.ExitCodes`): замість
  `0`/`1` Archive, Health і Maintenance тепер повертають одне з `0`
  (успішно), `10` (успішно з попередженнями), `20` (пропущено — lock
  зайнятий), `30` (некоректна конфігурація), `31` (немає credentials),
  `40` (помилка локальної архівації), `41` (не підтверджено цілісність),
  `50` (SFTP failed), `51` (SMB failed), `60` (Maintenance failed), `70`
  (Health critical), `90` (внутрішня непередбачена помилка). Дозволяє
  зовнішньому моніторингу (Task Scheduler history, Zabbix) розрізняти
  причину збою, а не лише факт його наявності. При одночасних відмовах
  переможець визначається пріоритетом (lock > config > creds > local
  archive > integrity > SFTP > SMB > maintenance > health > warnings).
  Заразом узгоджено: Archive більше не трактує статуси Health `Disabled`/
  `Deferred` як власну відмову — сам Health вважає їх безпечними. Maintenance
  також розрізняє `40`/`41` для власних операцій відновлення: помилка
  створення/розпакування локального архіву (`Restore-FromArchive`, попередній/
  контрольний архів навколо відновлення) повертає `40`, а провал 7-Zip test /
  SHA512-звірки чи розбіжність розміру файлів — `41`; решта відмов Maintenance
  (сервіси, диск, файлове господарство, оркестрація BRAVO_ARCHIV) лишаються
  спільним `60`, як і раніше.
- Runtime Archive, Health і Maintenance та спільні бібліотеки перенесено до
  versioned PowerShell-модулів у каталозі `modules`; task-entrypoint-и залишено
  тонкими стабільними wrappers.
- `BRAVO.ArchiveHelpers` отримав явний logger callback і більше не залежить від
  приватного `Write-Log` caller-а; додано runtime smoke-test цієї межі модуля.
- Програмний Health API гарантовано очищає SFTP/SMB credential state у `finally`.
- Пошук WinSCP .NET components і перевірку цілісності 7-Zip централізовано у
  спільних модулях без дубльованих реалізацій у domain runtime.
- Процедуру оновлення змінено на атомарну заміну всього комплекту разом із
  каталогом `modules`; опис передачі пароля 7-Zip синхронізовано з реалізацією.
- Виправлено конфігурацію SFTP, яка падала на кожному запуску: `$sftpHost`
  ніде не присвоюється, а централізований завантажувач конфігурації привніс
  `Set-StrictMode`, тому звернення до неоголошеної змінної стало помилкою.
  Archive, Health і dry-run тепер читають legacy-змінні через `Get-Variable`.
- Тим самим способом полагоджено legacy-гілки `$archiveVersions` (строк
  зберігання архівів) і `$networkCopyConfig` (шлях SMB у dry-run): раніше вони
  не могли спрацювати й обривали відповідну перевірку.
- VSS-архівація більше не передає 7-Zip шлях `\\?\GLOBALROOT\Device\...`,
  який .NET не читає: знімок експонується через каталогове символічне
  посилання, що прибирається разом зі знімком.
- Завантажувач конфігурації читає `VERSION.json` і `BRAVO.config` явно як
  UTF-8, попереджає про розбіжність версій між ними і вимагає, щоб файл
  конфігурації лежав усередині каталогу конфігурації.
- Версію в `README.md` і `BRAVO_SETUP.md` синхронізовано з `VERSION.json`.
- Прибрано `REMOVE_OLD_ARCHIV_LIMS.ps1` разом із блоком `Cleanup/*` у
  самотесті, який безумовно читав цей файл і через це падав.
- Виправлено аудит P1 (ненадійний `$LASTEXITCODE`): у `Archive.Runtime.ps1`
  повторний `throw` усередині `catch { $script:processExitCode = 1; throw }`
  ніколи не доходив до власного `Exit` runtime, і код виходу процесу
  визначала загальна поведінка PowerShell на необроблену помилку, а не
  керована логіка BRAVO. Усі три `.psm1`-обгортки (Archive/Maintenance/
  Health) тепер викликають runtime у `try/catch`: на непередбаченому
  винятку повертається керована `1` (пізніше синхронізовано з новим
  контрактом exit code — див. вище), повідомлення виводиться через
  `Write-Error`.
- Маскування секретів (`Protect-BRAVOLogSecret`) поширено з Archive також
  на Health (`Write-HealthLog`) і Maintenance (`Write-Log`): раніше вони
  писали повідомлення без маскування, і виняток WinSCP чи webhook-запиту
  міг потрапити в лог/консоль разом з обліковими даними. Заразом
  виправлено дві прогалини самого `Protect-BRAVOLogSecret`: Slack/Discord
  webhook URL не маскувались зовсім, а коротка форма пароля 7-Zip (`-p`)
  повторно "з'їдала" вже замасковане правило `-password=***`.
- Додано integrity preflight для інструментів у `Tools`
  (`7za.exe`, `WinSCP.com`, `WinSCPnet.dll`): `Get-BRAVOToolIntegrityRecommendation`
  (`BRAVO.Compatibility`) за моделлю trust-on-first-use на першому запуску
  фіксує SHA-256 кожного наявного інструмента в `Tools\TOOLS_INTEGRITY.json`,
  а на кожному наступному звіряє і лише попереджає при розбіжності —
  виконання свідомо не блокується, підміна файлу могла бути легітимним
  оновленням. Підключено в Archive/Health/Maintenance поруч із наявними
  рекомендаціями про PowerShell і Windows.

## 4.2.11 — 2026-08-03

- `BRAVO_SETUP -ValidateOnly` більше не запитує UAC: режим виконує лише
  read-only перевірки.

## 4.2.10 — 2026-08-03

- WinSCP process lock інтегровано у спільний compatibility runtime; прибрано
  дубльовані `Start/Complete-BRAVOProcessOutputCapture` з SFTP runtime.

## 4.2.9 — 2026-08-03

- Standalone `BRAVO_HEALTH` підключає SFTP runtime з перевіркою активного
  WinSCP та process lock, тому SFTP health-check не залежить від архіватора.

## 4.2.8 — 2026-08-03

- Інтервал health-check тепер визначається лише `BRAVO.config` (240 хвилин);
  інсталятор Планувальника більше не змінює його неявно.
- Перевірка активного WinSCP використовує спільний WMI/CIM fallback і працює
  на підтримуваних старих версіях Windows PowerShell.

## 4.2.7 — 2026-08-03

- Health-перевірку винесено з `BRAVO_ARCHIV.ps1` у самостійний
  `BRAVO_HEALTH.ps1`; Планувальник запускає його напряму.
- `BRAVO_ARCHIV` після backup викликає спільний health runtime, а застарілий
  параметр `-HealthCheckOnly` лише сумісно перенаправляє до нового скрипта.
- Health runtime підключає `BRAVO_COMPATIBILITY.ps1` і
  `BRAVO_CREDENTIALS.ps1`, не дублюючи їхню функціональність.
- `BRAVO_ARCHIV` і `BRAVO_MAINTENANCE` також переведено зі вбудованих копій
  compatibility/credentials на спільні файли. Специфічний WinSCP lock
  архіватора винесено до `BRAVO_ARCHIV_RUNTIME.ps1`.

## 4.2.6 — 2026-08-03

- Планувальні завдання `BRAVO_ARCHIV` і `BRAVO_MAINTENANCE`, запущені від
  `SYSTEM`, більше не намагаються відкрити інтерактивний UAC (`RunAs`). Це
  усуває код результату Планувальника `0x80070001` / `2147942401`.
- Додано регресійну перевірку, що обидва сценарії розпізнають SID LocalSystem
  `S-1-5-18` і не запускають UAC у цьому контексті.

## 4.2.5 — 2026-08-03

- Runtime ACL тепер застосовується рекурсивно до наявних файлів і папок перед
  реєстрацією SYSTEM-завдань.
- Усі BRAVO-утиліти використовують спільний loader конфігурації; VETOFFICE
  залишається окремим legacy-шляхом.
- Усунуто колізію імен у credentials-утиліті з функцією loader-а PowerShell.
- Версію та дату релізу централізовано у `VERSION.json`; усунено розбіжність
  документації з фактичною періодичністю health-check.

## 4.2.4 — 2026-08-03

- Виправлено виклики централізованого завантажувача конфігурації в обох
  entrypoint-ах `BRAVO_ARCHIV.ps1`: тепер вони передають обов'язковий
  параметр `-ConfigRoot`.
- `BRAVO_TASKS_INSTALL.ps1` і `BRAVO_SELF_TEST.ps1` переведено на спільний
  `BRAVO_CONFIG_LOADER.ps1`; додано регресійну перевірку контракту loader-а.
- Прибрано хибне попередження про розбіжність версій, коли legacy-версія в
  `BRAVO.config` навмисно відсутня.

## 4.2.1 — 2026-07-30

### Узгодженість резервних копій

- Щоденні архіви `MODEL`, `BLOG` і `BRAVOEXCH` тепер створюються з окремих
  моментальних VSS-знімків локальних томів у контексті `ClientAccessible`.
- `BRAVO_ARCHIV` не зупиняє служби під час backup. Якщо VSS-знімок створити
  неможливо, компонент завершується з помилкою без небезпечного переходу до
  архівації live-каталогу.
- Після штатного завершення або обробленої помилки компонента VSS-знімок
  видаляється у `finally`; окремо обробляються та журналюються коди помилок
  створення й очищення VSS.
- У `BRAVO.config` додано обов'язковий блок `backupConsistency`; self-test
  перевіряє режим `VSS`, контекст і побудову шляху `GLOBALROOT`.

### SFTP-синхронізація BAZA

- Режим `-SyncBAZA` синхронізує всі увімкнені джерела `BAZA_APP` і
  `BAZA_WWW`, окремо перевіряє їхні локальні шляхи та повертає загальний
  результат виконання.
- Webhook Slack/Discord завантажується також у режимі `-SyncBAZA`; виправлено
  ситуацію, коли налаштований webhook ставав порожнім через область видимості
  змінної.
- Несумісні з обмеженням WinSCP імена визначаються до синхронізації за
  фактичною довжиною UTF-8. Сумісні файли передаються, а несумісний залишок
  класифікується як завершений `degraded`-результат без марного повтору всього
  backup.
- Аудит до й після синхронізації розділяє передані, retryable та несумісні
  об'єкти; журнал пояснює, коли повторний запуск не потрібен.
- Сповіщення про несумісні імена містить установу, машину, IP-адреси, версію,
  час, ліміт WinSCP, п'ять читабельних прикладів і шлях до повного журналу.
- Імена в Discord екрануються як literal text і виводяться кожне з нового
  рядка без злиття через Markdown. Довгі повідомлення розбиваються на частини
  до 1900 символів.
- Виправлено граничний підрахунок Windows `CRLF`: двосимвольне перенесення
  рядка більше не створює Discord-повідомлення довжиною 1901 символ.

### Health-звіти

- У локальних і хмарних секціях health-звіту показується ім'я останнього
  архіву разом із віком і розміром.
- Ім'я локального еталонного архіву додається не лише до простроченої
  SFTP-копії, а й до повідомлень про відсутній файл, невідповідний розмір та
  інші помилки віддаленої копії.
- Символи Markdown у назвах файлів екрануються лише для Discord; Slack
  отримує початкове ім'я без зайвих зворотних рисок.

### Захист секретів і тимчасових файлів

- Пароль 7-Zip більше не додається до командного рядка процесу. Створення,
  перевірка та розпакування архівів передають пароль через `stdin` у
  `BRAVO_ARCHIV`, `BRAVO_MAINTENANCE`, `ARCHIV_VETOFFICE` і спільному модулі
  сумісності.
- Заборонено лише паролі з символами нового рядка; подвійні лапки більше не
  потребують вставлення або маскування в process arguments.
- Тимчасові WinSCP-скрипти `BRAVO_ARCHIV` і `ARCHIV_VETOFFICE` створюються
  атомарно з GUID-іменами та захищеним ACL лише для поточного користувача,
  `SYSTEM` і `Administrators`.
- Перед видаленням конфіденційний тимчасовий файл очищується. Шлях
  перевіряється на належність системному temp-каталогу, а застарілі файли
  прибираються під час наступного запуску.
- SYSTEM-worker налаштування Credential Manager працює без `Write-Host`, коли
  немає інтерактивної консолі.

### Maintenance, setup і очищення

- Журнал maintenance має однозначне ім'я
  `BRAVO_MAINTENANCE_yyyyMMdd_HHmm.log`; очищення журналів підтримує новий і
  попередній формати назв.
- Планову реставрацію перенесено із середи `00:20` на неділю `03:00`;
  startup-recovery пропущеного запуску збережено.
- `BRAVO_SETUP.ps1` очікує підтвердження перед закриттям інтерактивного вікна;
  для автоматизованого запуску додано `-NoPause`, який зберігається після UAC
  elevation.
- Додано кероване очищення повних пар обідніх архівів `_1300.mdz` і
  `.sha512` за календарним віком. Очищення вимкнене за замовчуванням,
  перевіряє containment каталогу та не видаляє неповні комплекти.
- Додано окремий `REMOVE_OLD_ARCHIV_LIMS.ps1` із підтримкою `-WhatIf`,
  параметрами шляху, каталогів, строку зберігання й каталогу журналів.
  Часткові помилки, відсутні або небезпечні каталоги повертають exit code `1`;
  успішне виконання повертає `0`.

### Перевірки та документація

- `BRAVO_SELF_TEST` розширено зі статичного аналізу до static + runtime:
  фактично створюється й перевіряється зашифрований 7-Zip-архів із паролем
  через `stdin`.
- Додано runtime-перевірки Discord escaping і chunking, degraded-результату
  BAZA, VSS-шляху, ACL та видалення WinSCP-файлів, а також exit codes
  cleanup-скрипта.
- Статичні перевірки блокують повернення пароля 7-Zip до process arguments,
  live-архівацію без VSS, повторне використання небезпечних temp-файлів та
  втрату імен архівів у health-звіті.
- Dry-run, README і setup-документацію синхронізовано з VSS-вимогами, новими
  параметрами та єдиною версією `4.2.1`; згадку видаленого
  `QuiesceForBackup` прибрано з preflight-звіту.

## 4.2.0 — 2026-07-30

- Єдина версія та дата релізу зберігаються у `BRAVO.config` і додаються до повідомлень архівації, обслуговування та dry-run.
- Health-звіт показує лише увімкнені компоненти резервного копіювання, включно з окремими каталогами `BAZA_APP` і `BAZA_WWW`.
- Коректні комплекти резервних копій очищуються за календарним віком; типовий строк — 183 дні.
- Додано атомарне блокування запусків WinSCP та повідомлення про несумісні імена BAZA.

## 4.9.2 — 2026-07-27

- `BRAVO_ARCHIV` більше не зупиняє і не запускає Windows-служби за жодних
  налаштувань: він лише читає їхній стан, пише його в журнал і надсилає
  попередження, якщо служба не працює.
- Видалено `QuiesceForBackup`, функції керування службами та блок
  stop/start навколо створення архівів. Керування службами залишається лише у
  `BRAVO_MAINTENANCE`.
- Self-test перевіряє відсутність `Stop-Service`, `Start-Service` і колишніх
  функцій керування службами у `BRAVO_ARCHIV`.
- Версія конфігурації: 4.9.2; BRAVO_ARCHIV: 4.0.2;
  BRAVO_MAINTENANCE: 1.7.1.

## 4.9.1 — 2026-07-27

- `BRAVO_ARCHIV` і `BRAVO_MAINTENANCE` до зупинки служб перевіряють їхній
  початковий стан та негайно надсилають одне зведене попередження у Slack/Discord,
  якщо одна або кілька керованих служб не працюють.
- Погодинний `BRAVO_ARCHIV_HEALTH` також контролює встановлені служби з типом
  запуску, відмінним від `Disabled`; активний operation lock запобігає хибним
  тривогам під час штатного backup/maintenance.
- Негайне попередження основних скриптів надсилається також у режимі
  `errors_only`, але саме по собі не змінює їхній exit code: початково зупинені
  служби не запускаються автоматично після backup/maintenance.
- Додано спільний HTTPS webhook-клієнт і статичні self-test перевірки цього сценарію.
- Версія конфігурації: 4.9.1; BRAVO_ARCHIV: 4.0.1;
  BRAVO_MAINTENANCE: 1.7.1.

## 4.9.0 — 2026-07-27

- Marker успішної реставрації MODEL тепер створюється атомарно в UTF-8 без BOM
  замість системного ANSI-кодування Windows PowerShell.
- При code `1+` або таймауті 7-Zip журнал архівації тепер записує останні
  діагностичні рядки stdout/stderr на рівні `ERROR`, незалежно від `LogLevel`;
  пароль архіву маскується.
- Перевірка principal Планувальника тепер порівнює вбудовані service accounts
  за SID, тому локалізовані назви на кшталт `СИСТЕМА` коректно розпізнаються
  як `SYSTEM` (`S-1-5-18`) і не спричиняють помилковий rollback.
- Допоміжні setup, dry-run, credentials, scheduler і self-test скрипти
  отримали окремі transcript-журнали у `LOGS\HELPERS`, фінальний exit code,
  31-денний retention і fallback до `%TEMP%`, якщо runtime недоступний.
- Додано кореневий `README.md` з єдиним маршрутом першої інсталяції,
  оновлення, dry-run, налаштування Credential Manager, Планувальника,
  діагностики запуску від `SYSTEM` і окремими командами VETOFFICE.
- Додано спільний `BRAVO_OPERATION.lock` для взаємного виключення backup і
  maintenance; конфліктуюче завдання очікує lock до шести годин.
- Щоденна архівація зупиняє лише служби, які працювали, створює та перевіряє
  локальні архіви, після чого гарантовано повертає початковий стан служб.
- Для щоденного backup вилучено `-ssw`: відкритий стороннім процесом файл
  спричиняє fail-closed помилку замість потенційно неузгодженого архіву.
- Credential setup отримав режим `Ensure`; повторний setup не перезаписує
  наявні секрети та параметри установи.
- Операції Credential Manager і реєстрація завдань отримали rollback при
  частковій помилці.
- Додано `BRAVO_TASKS_DIAGNOSE.ps1/.cmd`: перевірка реєстрації, action,
  working directory, `LastTaskResult` і dry-run від `NT AUTHORITY\SYSTEM`.
- Setup після встановлення Планувальника перевіряє SFTP, SMB, Credential
  Manager і тестове повідомлення від task account.
- Інсталятор вмикає Task Scheduler Operational log, захищає runtime ACL і
  відмовляється створювати SYSTEM-завдання з профілю користувача.
- Версія конфігурації: 4.9; BRAVO_ARCHIV: 4.0.0;
  BRAVO_MAINTENANCE: 1.7.0.
