# Оновлення BRAVO-Toolkit 5.2.4–5.2.7 → 5.3.0: що зробити й що зміниться

Обов'язково прочитати перед оновленням production-сервера. Документ описує
перехід зі stable `5.2.4`, `5.2.5`, `5.2.6` і `5.2.7`; далі «попередня
версія» — та, з якої ви оновлюєтесь. Повний перелік змін — `CHANGELOG.md`;
параметри скриптів розкатки — `deploy/README.md`.

Дізнатися свою версію:

```powershell
(Get-Content -LiteralPath 'C:\Program Files\BRAVO-Toolkit\VERSION.json' -Raw -Encoding UTF8 | ConvertFrom-Json).packageVersion
```

## Звідки оновлюєтесь → що врахувати

| Що | `5.2.4`, `5.2.5`, `5.2.6` | `5.2.7` |
|---|---|---|
| `-SyncBAZA` (завдання кожні 4 години) | дзеркалить BAZA на SFTP і перезаписує змінені файли; у 5.3 — ні | уже не дзеркалить (крім явного `BAZA.Mode = "Legacy"`) |
| Авто-архівування змінених файлів BAZA; у 5.3 — код `0` і попередження | нічний прогін завершується кодом `50` | і нічний прогін, і `-SyncBAZA` — кодом `50` |
| Перший цикл BAZA після оновлення | одна позачергова повна звірка з SFTP: може тривати довго й виявити давно змінені файли (`AUDIT_DRIFT`, код `50`) | звірку вже виконала `5.2.7` |
| Ручний відкат, крок 1 (вимкнути `BAZASync`) | потрібен | не потрібен, лише перевірка `BAZA.Mode` |

Однакове для всіх чотирьох версій: заводські значення `BRAVO.config`, читання
`BRAVO.local.config`, `-ConfigPath` у завданнях, відсутність каталогу `deploy\`
і трьох нових завдань.

## 1. Головне: перенесіть налаштування сервера до оновлення

`BRAVO.config` у 5.3 **не читається** у звичайному запуску й не входить до
комплекту. Діють вбудовані дефолти плюс `BRAVO.local.config`.

Чому це треба зробити саме **до** оновлення. У 5.2.4–5.2.7 кожне завдання
Планувальника передає `-ConfigPath` на `BRAVO.config`. Під час оновлення
`deploy\Update-BRAVOServer.ps1` виконує `BRAVO_SETUP.ps1 -Action Scheduler`, і
завдання перереєстровуються вже без цього параметра. Тому до backup і заміни
файлів `Update-BRAVOServer.ps1` зупиняється й називає неперенесені ключі. Якщо
оновити комплект іншим способом, помилки не буде, лише попередження, що
знайдений `BRAVO.config` проігноровано: найближчий нічний прогін піде з
дефолтами замість налаштувань сервера.

Звірте SHA-256 завантаженого архіву з файлом `.sha256` і зніміть з нього позначку
«з Інтернету» **до** розпакування, інакше Windows може блокувати скрипти:

```powershell
Unblock-File -LiteralPath '<шлях до BRAVO-Toolkit-5.3.0.zip>'
```

Розпакуйте комплект 5.3.0 в окремий каталог і порівняйте з ним налаштування
сервера. Команда нічого не змінює:

```powershell
.\deploy\Get-BRAVOConfigSiteDelta.ps1 -RuntimeRoot '<розпакований комплект 5.3.0>' -ConfigRoot 'C:\Program Files\BRAVO-Toolkit'
```

Перенесіть потрібні рядки в `BRAVO.local.config` поруч із `BRAVO.config`.
Старий `BRAVO.config` не видаляйте: він потрібен для відкату.

### До оновлення — лише ключі, які знає попередня версія

`BRAVO.local.config` читає і встановлена попередня версія. Якщо в ній немає розділу, до
якого належить ключ (першої або проміжної частини шляху), зупиняються **всі** її
запуски, зокрема нічна архівація, а автоматичний відкат після невдалого
оновлення завершиться як невдалий. Новий останній елемент у наявному розділі
вона приймає мовчки й не використовує, так само як і опечатку в ньому. Тому до
оновлення:

- не додавайте рядок `configSchemaVersion = 2` і не копіюйте файл із
  `BRAVO.local.config.example` комплекту 5.3.0 (там цей рядок є);
- не редагуйте файл через `BRAVO_CONFIGURATOR.ps1` з комплекту 5.3.0;
- не додавайте ключів, що з'явилися в 5.3: `operationsReportingSettings.*`, `bhubSettings.*`,
  `componentSettings.Archive.Exclusions.*`,
  `maintenanceSettings.Restore.ClientClose.*`,
  `schedulerSettings.RestoreVerify.*` та інших. Їх додають після оновлення.

Після правки, ще на попередній версії, перевірте файл із каталогу встановленого комплекту:

```powershell
.\BRAVO_SETUP.ps1 -ValidateOnly
```

Повідомлення `BRAVO.local.config (...): не вдалося застосувати ключ(і): ...`
називає зайві ключі. Приберіть їх одразу: до цього не працює й нічна архівація.
Опечатку в останній частині ключа ця перевірка не покаже: звірте назви очима.

### Явні джерела: додати в `BRAVO.local.config`, з `BRAVO.config` не прибирати

Ключі `discoverySettings.Sources.*` версії 5.2.x беруть лише з `BRAVO.config`. У
`BRAVO.local.config` вони такі ключі приймають мовчки й не використовують, тож
додати їх туди до оновлення безпечно. **Прибирати їх із `BRAVO.config` до
оновлення не можна:** 5.2.x перестане бачити ці джерела, а
`BRAVO_SETUP.ps1 -ValidateOnly` завершиться кодом `1`.

Значення в обох файлах мають збігатися (шляхи порівнюються без урахування
регістру й кінцевого `\`). Те саме стосується решти ключів `discoverySettings.*`.
Якщо значення різні (зокрема в `BRAVO.config` порожньо, тобто автовизначення, а
в `BRAVO.local.config` задано шлях), `Update-BRAVOServer.ps1` зупиняється й
називає ключ та обидва значення: досі діяло значення з `BRAVO.config`, а 5.3
взяла б значення з `BRAVO.local.config` і архівувала б інший каталог.
`-AcceptConfigDefaults` цю зупинку не обходить.

### Ключі `BRAVO.local.config`, які 5.3 не застосовує

Частину похідних ключів 5.2.x брала з `BRAVO.local.config`, а 5.3 обчислює сама
й значення з файлу замінює: `backupMonitoring.Notification*`,
`schedulerSettings.Recovery.Enabled`, `maintenanceSettings.General.ArchivePrefix`
тощо. Так само не діє ключ з невідомою останньою частиною. `Update-BRAVOServer.ps1`
називає такі ключі й, де відомо, первинний ключ (наприклад,
`bravoSettings.ArchivePrefix`) у попередженні. Оновлення воно не зупиняє; задайте
потрібне первинним ключем.

### Що не переносити

**Закоментовані рядки.** Комплект 5.3.0 обчислює поля з позначкою
`[похідне поле, комплект обчислює його сам]` без вашої участі: шляхи до скриптів,
імена записів Credential Manager, маршрути сповіщень, шляхи стану. Рядки
`НЕ ПЕРЕНОСИТИ` і `НЕ ПРИЙМАЄТЬСЯ` він відхилить. Не розкоментовуйте їх. Якщо ви
змінювали саме таке поле, перенесіть первинне налаштування, з якого воно
обчислюється (наприклад, `bravoSettings.NotificationMode`, а не
`backupMonitoring.NotificationMode`).

**Змінені заводські дефолти — лише свідомо.** Ці п'ять
заводських дефолтів 5.2.4–5.2.7 у 5.3 інші, тож порівняння покаже їх як «відмінності
сервера», навіть якщо їх ніхто не змінював. Переносьте рядок лише тоді, коли це
свідомий вибір саме для цього сервера. Незмінені п'ять значень дають під час
оновлення лише попередження; інше значення того самого ключа зупиняє його.

| Ключ | 5.2.4–5.2.7 | 5.3.0 | Якщо не переносити |
|---|---|---|---|
| `maintenanceSettings.Restore.Time` | `03:00` | `21:00` | плановий слот реставрації — неділя, 21:00; фактичний час — нижче |
| `hostInformationSettings.PublicIPLookupEnabled` | `$false` | `$true` | сервер звертатиметься до зовнішніх сервісів, щоб визначити публічну IP-адресу |
| `maintenanceSettings.Limits.ExcludedDrives` | `@('F:\')` | `@()` | диск `F:` знову потрапить у перевірку вільного місця |
| `lunchArchiveCleanupPath` | `E:\Archiv` | порожньо | очищення цього каталогу не налаштоване |
| `smbSettings.RootPath` | шаблонний шлях NAS | порожньо | копію на NAS треба налаштувати явно |

**Реставрація й відкриті програми BIS.** `Restore.Time` не запускає реставрацію
сам: її виконує завдання `BRAVO_MAINTENANCE` (типово о 23:55), якщо слот уже
настав і відкрите вікно `Restore.WindowStart`–`WindowEnd` (типово 21:00–03:00).
Якщо на цьому сервері `schedulerSettings.Maintenance.DailyAt` пересунуто на
вечір, з новим дефолтом реставрація може початися вже з 21:00, коли люди ще
працюють. Перед нею BIS закривається примусово в усіх сесіях:

- 5.2.x завершує процес одразу, без попередження, під час кожної зупинки служби
  BRAVO, а не лише перед реставрацією;
- 5.3 перед реставрацією показує активним користувачам повідомлення й чекає
  5 хвилин (`maintenanceSettings.Restore.ClientClose.WaitMinutes`), потім
  закриває. Від'єднані сесії закриваються одразу. Якщо BIS не вдалося закрити або її
  знову відкрили, поки архівувалась модель, реставрація не починається (код `60`).

Незбережена робота в обох випадках втрачається. Попередьте користувачів.

## 2. Перевірте до оновлення

- **Зупинені служби.** Служба BRAVO, exchangAPI або BRAVO Web, яка стоїть і не
  має типу запуску `Disabled`, вважається впалою, і 5.3 її запустить. Якщо
  службу зупинено навмисно, встановіть `Disabled`.
- **Ключ SFTP-сервера.** `sftpHostKey` приймається лише як `<тип> <біти> <відбиток>`.
  Значення `*` чи `acceptnew` у `BRAVO.local.config` зупиняє запуск із кодом `30`.
- **Формат `BRAVO.local.config`.** Дозволені лише літерали: рядок, число,
  `$true`/`$false`/`$null`, масив, вкладена таблиця. Обчислення, змінні й
  значення неправильного типу зупиняють запуск.
- **Хмарні папки.** Якщо джерело копії лежить у OneDrive, Google Drive, Dropbox
  або Synology Drive і містить файли «лише онлайн», компонент не архівується.
  Зробіть файли локальними; `backupConsistency.CloudPlaceholderPolicy = 'Warn'`
  лише замінює зупинку попередженням.
- **Каталог `deploy\`.** У 5.2.x його немає. Беріть з комплекту 5.3.0 цілком:
  окремий скрипт без сусідніх файлів зупиниться.

## 3. Оновлення

Запускайте оновлення від облікового запису, для якого налаштовано облікові дані
BRAVO. У віддаленому сеансі SSH сховище Windows Credential Manager недоступне, і
передперевірка зупинить оновлення: працюйте в локальному сеансі цього облікового
запису.

`-Tag` обов'язковий, типового значення немає (потрібен і з `-ZipPath`):

```powershell
Set-Location -LiteralPath '<розпакований комплект 5.3.0>'
.\deploy\Update-BRAVOServer.ps1 -Tag v5.3.0 -PreflightOnly
.\deploy\Update-BRAVOServer.ps1 -Tag v5.3.0
```

Для кандидата `v5.3.0-rc.N` потрібен ще `-AllowPrereleaseChannel`: без нього
розкатка prerelease відхиляється.

Ще до завантаження скрипт запускає `BRAVO_SETUP.ps1 -ValidateOnly` встановленого
комплекту. Якщо він не проходить, оновлення не починається (код `1`): усуньте
причину. `-Force` продовжує попри це, лише коли оновлення саме має
виправити помилку.

Після розпакування, до backup, скрипт перевіряє завдання Планувальника,
`BRAVO.local.config` і неперенесені налаштування `BRAVO.config`. Якщо він
зупинився на цьому, runtime не змінено: усуньте **всі** названі причини й
повторіть. `-PreflightOnly` цих перевірок не виконує. Причини та дії для кожної —
`deploy/README.md`, «Перехід з 5.2.x на 5.3».

Якщо скрипт радить видалити старе завдання, спершу усуньте решту причин і видаляйте
безпосередньо перед повторним запуском: без завдання резервні копії не створюються.

`-AcceptConfigDefaults` — свідомий перехід на дефолти для неперенесених
налаштувань. Проблем із завданнями й `BRAVO.local.config` він не обходить.

На час backup, заміни файлів і обох перевірок скрипт сам вимикає завдання BRAVO й
повертає їх лише після успіху. Не запускайте операції BRAVO вручну до рядка `ГОТОВО`. Якщо вікно
закрили або сервер перезавантажився посеред оновлення, копії не створюються, доки
не запустите `Update-BRAVOServer.ps1` ще раз: він пояснить стан і поверне завдання
або скаже, що зробити (`deploy/README.md`, «Перерване оновлення»). Частково
замінені файли скрипт відновлює з backup сам, якщо backup цілий, і заново реєструє
завдання з відновленого комплекту. Після `ГОТОВО`
прочитайте останній рядок: якщо там «резервні копії не створюватимуться», увімкніть
назване завдання.

## 4. Перевірте після оновлення

```powershell
.\BRAVO_SETUP.ps1 -ValidateOnly
.\BRAVO_DRY_RUN.ps1
.\BRAVO_TASKS_DIAGNOSE.ps1 -InspectOnly
```

- Ефективні шляхи, час завдань і канали збігаються з тими, що були.
- У розділі `LEGACY -ConfigPath У ЗАВДАННЯХ BRAVO` підсумковий рядок
  `[INFO] LegacyConfigPath:` має `LegacyPrimary=0`. Якщо комплект лежить на диску
  даних (наприклад, `D:\LIMS\ARCHIV`), для кожного завдання може бути
  `[WARN] ... Unknown` — це очікувано (розділ 7). Тоді перевірте аргументи самі:
  `-ConfigPath` у них не має бути.

  ```powershell
  Get-ScheduledTask -TaskPath '\BRAVO\' | ForEach-Object { $_.Actions.Arguments }
  ```
- З'явилися нові завдання з таблиці нижче. Якщо їх немає, виконайте
  `.\BRAVO_TASKS_INSTALL.ps1`.

5.2.4 реєструє чотири завдання: `BRAVO_ARCHIV`, `BRAVO_ARCHIV_HEALTH`,
`BRAVO_MAINTENANCE` і `BRAVO BAZA Synchronization`, усі з `-ConfigPath` на
`BRAVO.config`. Після прямого оновлення на 5.3 їх сім.

| Нове завдання | Коли | Що робить |
|---|---|---|
| `BRAVO_RESTORE_VERIFY` | субота, 04:00 | розпаковує останню повну копію в окремий каталог і перевіряє її; якщо в `%ProgramData%` не вміщується, бере `<BackupRoot>\RESTORE_DRILL` (лише локальний диск), а якщо не вміщується ніде — `WARN` без розпакування |
| `BRAVO_SERVICE_RECOVERY` | падіння служби, старт Windows, кожні 15 хв | запускає впалі служби BRAVO, крім `Disabled` |
| `BRAVO_ARCHIV_CATCHUP` | після старту Windows, затримка 7 хв | робить пропущену нічну копію |

## 5. Що ще зміниться в роботі

- **Синхронізація BAZA.** `BRAVO_ARCHIV -SyncBAZA` не дзеркалить каталог
  поверх хмари (після `5.2.7` це не новина): наявні віддалені файли не перезаписуються мовчки. Невелику
  кількість змінених файлів (`AutoArchiveMutationThreshold`, типово 25) BRAVO
  архівує сам, завершується кодом `0` і надсилає про це попередження (окреме або у звіті Health); більша кількість або конфлікт дає код `50` і потребує розбору
  (`OPERATIONS.md`).
- **Невстановлені компоненти.** Увімкнений, але не встановлений на сервері
  компонент пропускається без помилки. Зниклий компонент, який раніше
  копіювався, лишається помилкою.
- **Коди завершення.** Помилка SFTP-конфігурації в `-SyncBAZA` дає `30` замість
  `50`, невалідний ключ SFTP-сервера в Health — `30` замість `70`. Оновіть
  правила моніторингу, якщо вони спираються на ці коди.
- **Доступ до журналів.** Під час перереєстрації завдань `LOGS`, `TEMP` і
  `%ProgramData%\BRAVO\State` стають недоступними для звичайних користувачів.

### Сервери робочого часу (вмикаються лише вдень)

`maintenanceSettings.Restore.BootRestoreMode = 'HoldServices'` виконує пропущену
реставрацію одразу після ввімкнення сервера, доки служби ще не запущені
(`OPERATIONS.md`, [«Профілі реставрації»](../OPERATIONS.md#профілі-реставрації-247-vs-сервер-робочого-часу)).
Якщо значення задане в `BRAVO.config`, перенесіть його в `BRAVO.local.config`.

У 5.2.x на цьому профілі BRAVO Web стартує без затримки, а вона залежить від
BRAVO, тож Windows піднімає й BRAVO раніше за реставрацію. 5.3 переводить BRAVO
Web теж на відкладений запуск. `Update-BRAVOServer.ps1` робить це сам; після
оновлення іншим способом виконайте `.\BRAVO_TASKS_INSTALL.ps1`.

## 6. Відкат

### Автоматичний

`Update-BRAVOServer.ps1` перед розгортанням робить копію комплекту
(`<каталог комплекту>.old_<попередня версія>_<дата_час>`, без `LOGS` і каталогів даних:
`MODEL`, `BLOG`, `BRAVOEXCH`, `BAZA_APP`, `BAZA_WWW` та інших) і сам повертає її,
якщо перевірки після оновлення не пройшли. `BRAVO.config` і
`BRAVO.local.config` при цьому не змінюються. Якщо гейт провалився, код `1`
означає успішний відкат, код `2` — потрібне ручне втручання. Повідомлення «файли
відновлено» з кодом `2` означає, що комплект попередньої версії повернуто, а не пройшов лише
`BRAVO_SETUP`: усуньте названу причину; ручний відкат не потрібен. Інакше —
**відкат не вдався**. Типова причина `2` —
`BRAVO.local.config` містить ключі 5.3 (розділ 1). У такому разі виконайте
ручний відкат нижче.

Після відкату, який **не вдався**, завдання BRAVO лишаються вимкненими, і **резервні
копії не створюються, доки комплект не відновлено**. Спершу усуньте причину з рядків
`[FAIL]` (наприклад, закрийте програму, що тримає файл) і запустіть скрипт ще раз із
тими самими параметрами: він відновить файли й поверне завдання. Якщо не допомогло —
ручний відкат; після нього видаліть позначку
`%ProgramFiles%\BRAVO-Toolkit.update-pending.json`.

Трьох нових завдань із розділу 4 попередня версія не знає. Автоматичний відкат видаляє
їх сам і називає в повідомленнях. Перевірте, чи не лишилися (наприклад, якщо
видалити не вдалося):

```powershell
$old = @(Get-ScheduledTask | Where-Object { @('BRAVO_RESTORE_VERIFY', 'BRAVO_SERVICE_RECOVERY', 'BRAVO_ARCHIV_CATCHUP', 'BRAVO_OPERATIONS_HEARTBEAT', 'BRAVO_BHUB_REPORT') -contains $_.TaskName })
$old | Select-Object TaskPath, TaskName, State
```

Якщо у списку лише завдання BRAVO, видаліть їх:

```powershell
$old | Unregister-ScheduledTask -Confirm:$false
```

Відкат на `5.2.6` чи старішу повертає й дзеркальну синхронізацію BAZA, яка
перезаписує файли у хмарі (пояснення — у кроці 1 нижче). Якщо 5.3 уже працювала на цьому сервері
раніше, додайте рядок із кроку 1 до `BRAVO.local.config` ще **до** повторного
оновлення. Через цей рядок скрипт зупиниться — що робити, описано в кроці 7.

Якщо під час перевірок 5.3 все ж запустилася (наприклад, вручну), сервер уже
записав її версію, і повернута попередня версія завершувалася б кодом `35`. Тоді скрипт не
пише «відкат виконано»: код `2`, завдання лишаються вимкненими, позначка лишається.
Далі виконайте ручний відкат нижче або поверніться на 5.3 (повідомлення скрипта
називає команди).

### Ручний: 5.3 уже працювала на сервері

Скопіювати backup поверх 5.3 недостатньо: зайві файли 5.3 дадуть код `33`, а
записана на сервері версія 5.3 — код `35`.

> **Межа перевірки.** Кроки звірено з кодом 5.3 і 5.2.4–5.2.7. Процедуру цілком, із
> поверненням на 5.3, виконано на тестових машинах: для `5.2.7` — на чотирьох
> (`5.3.0-rc.2`; дві з них зі службами BRAVO), для `5.2.4` — на Windows 10 без
> служб. Для `5.2.5` і `5.2.6` її не виконували, нічної архівації між відкатом і
> поверненням не було. Не пропускайте крок 6.

**Перед початком**

- Від кроку 2 до кінця кроку 5 **резервні копії не створюються**. Почніть так, щоб
  завершити до нічної архівації.
- Працюйте в одному вікні Windows PowerShell, відкритому від імені адміністратора.
  Якщо відкрили нове, спершу повторіть крок 0.
- Виконуйте блоки по одному. Не переходьте далі, доки не побачите очікуваний
  результат.

**Якщо процедуру перервано**

| Зупинилися | Стан сервера | Що робити |
|---|---|---|
| після кроку 0 або 1 | працює 5.3 | продовжте або відкладіть, виконавши пункт 2 «Повернення на 5.3» |
| після кроку 2 | файли 5.3, **завдань і копій немає** | крок 0, потім крок 3 — або «Повернення на 5.3», пункти 2–4 |
| під час кроку 3 | суміш версій, **завдань і копій немає** | не запускайте скрипти BRAVO; крок 0, потім крок 3 до `True` — або «Повернення на 5.3» |
| після кроку 3 або 4 | файли попередньої версії, **завдань і копій немає** | крок 0, потім кроки 4 і 5 |
| після кроку 5 | завдання є, але можуть завершуватися з кодом `35` | обов'язково крок 6 |

**Повернення на 5.3**, якщо відкат вирішили не завершувати. Спершу крок 0.

1. Файли (лише якщо починали крок 3):

   ```powershell
   $back = Invoke-BRAVODeployExactRestore -RuntimeRoot $runtime -BackupRoot $kit53 -StagedRoot $kit53 -ExcludeFiles $excludeFiles -ExcludeDirs $excludeDirs
   $check = Test-BRAVODeployRuntimeMatchesManifest -RuntimeRoot $runtime -ManifestPath "$kit53\RUNTIME_MANIFEST.json" -ExcludeDirs $excludeDirs
   $back.Errors
   $check.Problems
   'Комплект 5.3 цілий: ' + ($check.IsMatch -and @($back.Errors).Count -eq 0)
   ```

   Очікувано: лише `Комплект 5.3 цілий: True`. Якщо файл зайнятий, закрийте програму,
   що його тримає, або перезавантажте Windows і повторіть.
2. Конфігурація 5.3:

   ```powershell
   if (Test-Path -LiteralPath $saved) { Copy-Item -LiteralPath $saved -Destination "$runtime\BRAVO.local.config" -Force }
   ```

3. Завдання (якщо виконували крок 2): команди кроку 5. Очікувано `0`, а у списку є й
   `BRAVO BAZA Synchronization` та три нові завдання з розділу 4.
4. Якщо виконували крок 4, зніміть дозвіл командою з кроку 7.

#### Крок 0. Шляхи й перевірка комплектів

`$kit53` — розпакований комплект **тієї самої** версії 5.3, що встановлена зараз.
Якщо backup уже видалено, вкажіть у `$backup` розпакований офіційний архів
тієї версії, з якої оновлювалися: конфігурація сервера звідти не береться.

```powershell
$runtime = 'C:\Program Files\BRAVO-Toolkit'
$backup  = 'C:\Program Files\BRAVO-Toolkit.old_<попередня версія>_<дата_час>'
$kit53   = '<розпакований комплект 5.3.0>'
$copy    = "$runtime.before_rollback"
$saved   = "$runtime\BRAVO.local.config.5.3"
$names   = @('BRAVO_ARCHIV', 'BRAVO_MAINTENANCE', 'BRAVO_ARCHIV_HEALTH', 'BRAVO_RESTORE_RECOVERY',
    'BRAVO BAZA Synchronization', 'BRAVO_RESTORE_VERIFY', 'BRAVO_ARCHIV_CATCHUP', 'BRAVO_SERVICE_RECOVERY',
    'BRAVO_OPERATIONS_HEARTBEAT', 'BRAVO_BHUB_REPORT')
$excludeFiles = @('BRAVO.config', 'BRAVO.local.config', 'TOOLS_INTEGRITY.json', 'WinSCP.ini', 'BRAVO_OPERATION.lock')
$excludeDirs  = @('LOGS', 'MODEL', 'BLOG', 'BRAVOEXCH', 'BAZA', 'BAZA_APP', 'BAZA_WWW', 'MANIFESTS',
    'RESTORE_DRILL', 'RESTORE_STAGING', 'artifacts')
$excludePaths = @($excludeDirs | ForEach-Object { "$runtime\$_" })
. "$kit53\deploy\BRAVO.Deploy.Rollback.ps1"
$oldVersion = (Get-Content -LiteralPath "$backup\VERSION.json" -Raw -Encoding UTF8 | ConvertFrom-Json).packageVersion
```

Якщо `pathSettings.BackupRoot` вказує на підкаталог комплекту (наприклад,
`<каталог комплекту>\STORE`), додайте його, інакше копія на кроці 3 забере й резервні
копії баз: `$excludePaths += "$runtime\STORE"`.

Очікувано: жодного повідомлення. Якщо Windows блокує скрипт, а SHA-256 архіву ви
звірили, виконайте `Get-ChildItem -LiteralPath $kit53 -Recurse -File | Unblock-File`
і повторіть.

```powershell
foreach ($d in @($runtime, $backup, $kit53)) {
    $d + ' : ' + (Get-Content -LiteralPath "$d\VERSION.json" -Raw -Encoding UTF8 | ConvertFrom-Json).packageVersion
}
```

Очікувано: 5.3, попередня версія (`5.2.4`–`5.2.7`), та сама 5.3. Після
автоматичного відкату з кодом `2` або перерваного кроку 3 перша версія може бути
вже попередньою.

```powershell
foreach ($d in @($backup, $kit53)) {
    (Test-BRAVODeployRuntimeMatchesManifest -RuntimeRoot $d -ManifestPath "$d\RUNTIME_MANIFEST.json" -ExcludeDirs $excludeDirs).IsMatch
}
```

Очікувано: `True` двічі. `False` — комплект неповний або змінений, візьміть інший.
Порожній результат — не завантажилася функція: поверніться до першого блоку.

Тепер стан служб:

```powershell
Test-Path -LiteralPath "$env:ProgramData\BRAVO\State\BRAVO_SERVICE_QUIESCENCE.json"
Get-Service -Name 'BRAVO', 'exchangAPI', 'BRAVOWeb', 'BRAVO Web', 'Br-a-vo.web', 'Apache*' -ErrorAction SilentlyContinue |
    Select-Object Name, Status, StartType
```

Очікувано: `False`, і `Disabled` мають лише служби, які вимкнули навмисно.

- `True` — служби зупинила операція BRAVO, і вона ще триває або не завершилася
  штатно. Не відкочуйтесь: дочекайтеся завершення, а якщо позначка лишилась,
  розберіть її ще на 5.3 (`OPERATIONS.md`,
  [«Аварійне відновлення служб»](../OPERATIONS.md#аварійне-відновлення-служб-ownership-маркер)).
- Служба `Disabled` після реставрації чи відновлення даних, а вимикали не ви, —
  поверніть тип запуску (`sc.exe config '<Name>' start= auto`, `delayed-auto`
  або `demand`).

Попередня версія цього сама не виправить: типи запуску з позначки вона не
повертає, позначки відновлення служб від 5.3 не читає, а службу `Disabled`
вважає вимкненою навмисно.

#### Крок 1. Конфігурація, яку прочитає попередня версія

Спершу збережіть файл 5.3. Наявну копію повтор не перезапише:

```powershell
if ((Test-Path -LiteralPath "$runtime\BRAVO.local.config") -and -not (Test-Path -LiteralPath $saved)) {
    Copy-Item -LiteralPath "$runtime\BRAVO.local.config" -Destination $saved
}
```

**Повертаєтесь на `5.2.7`:** рядок нижче не додавайте, перейдіть одразу до
перевірки файла.

**Повертаєтесь на `5.2.6` чи старішу:** відкрийте файл:

```powershell
notepad "$runtime\BRAVO.local.config"
```

Додайте рядок між `@{` і `}`. Якщо файлу немає, створіть його з цими трьома
рядками:

```powershell
@{
    'schedulerSettings.BAZASync.Enabled' = $false
}
```

**Навіщо.** Завдання `BRAVO BAZA Synchronization` у `5.2.6` і старіших кожні 4 години робить дзеркало
BAZA у хмару й перезаписує там кожен файл, що відрізняється від локального часом
або розміром. Файли, які 5.3 заблокувала з кодом `50`, щоб не зіпсувати справну
копію, перший же запуск перезаписав би без збереження старої версії. Рядок
вимикає лише це завдання. BAZA й далі передають нічна архівація та health-check;
у режимі `IncrementalAppendOnly` вони змінені файли наосліп не перезаписують.
Заблоковані файли розберіть за `OPERATIONS.md` («Розв'язання мутацій»). Не
запускайте на них вручну `BRAVO_ARCHIV.ps1 -SyncBAZA`.

Перевірте файл завантажувачем попередньої версії (команда нічого не змінює):

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "`$ErrorActionPreference = 'Stop'; . '$backup\BRAVO_CONFIG_LOADER.ps1'; Import-BravoConfiguration -ConfigRoot '$runtime' -ConfigPath '$runtime\BRAVO.config' -RuntimeRoot '$backup'; Import-Module '$backup\modules\BRAVO.ArchiveRuntime\BRAVO.ArchiveRuntime.psd1'; 'BAZASync.Enabled = ' + `$global:schedulerSettings.BAZASync.Enabled; 'BAZA.Mode = ' + (Get-BRAVOBazaSyncModeEffective)"
```

Очікувано: `BAZA.Mode = IncrementalAppendOnly`; для `5.2.6` і старіших ще
`BAZASync.Enabled = False`.

- `BAZASync.Enabled = True` на `5.2.6` чи старішій — рядок не додано.
- Інший `BAZA.Mode` (наприклад, `Legacy`) — 5.3 цього значення з `BRAVO.config` не
  читала, а в попередній версії воно поверне перезапис у хмарі й у нічну архівацію. Виправте
  `Mode` у блоці `BAZA` файлу `BRAVO.config` на `"IncrementalAppendOnly"`. Не
  додавайте цей ключ до `BRAVO.local.config`: 5.3 з ним не запуститься.
- Помилка називає ключі `BRAVO.local.config` — приберіть їх і
  `configSchemaVersion`.

Після правки повторіть перевірку.

#### Крок 2. Видалити завдання

Знайдіть завдання за назвами: шлях у Планувальнику на сервері міг бути змінений.

```powershell
$tasks = @(Get-ScheduledTask | Where-Object { $names -contains $_.TaskName })
$tasks | Select-Object TaskPath, TaskName, State
```

Очікувано: завдання BRAVO з одним шляхом, типово `\BRAVO\`. Якщо є чуже завдання з
такою самою назвою, лишіть лише свої:
`$tasks = @($tasks | Where-Object { $_.TaskPath -eq '<шлях BRAVO>' })`. Порожній
список на сервері, де завдання ще не видаляли, — зупиніться.

```powershell
if (@($tasks | Get-ScheduledTask | Where-Object { $_.State -eq 'Running' }).Count -gt 0) {
    'СТОП: завдання виконується. Нічого не видалено, дочекайтеся завершення й повторіть.'
} else {
    $tasks | Unregister-ScheduledTask -Confirm:$false
}
```

Повторіть перший блок. Очікувано: завдань BRAVO немає.

#### Крок 3. Повернути файли попередньої версії

Каталог комплекту не перейменовуйте. Спершу копія 5.3. Блок копіює лише з чистої
5.3, тож повтор не запише в копію суміш версій. Журнали й каталоги даних (резервні копії
баз можуть лежати в каталозі комплекту) не копіюються:

```powershell
$clean53 = (Test-BRAVODeployRuntimeMatchesManifest -RuntimeRoot $runtime -ManifestPath "$kit53\RUNTIME_MANIFEST.json" -ExcludeDirs $excludeDirs).IsMatch
$copyOk = $true
if ($clean53) {
    robocopy $runtime $copy /E /R:2 /W:2 /NFL /NDL /NJH /NJS /XD $excludePaths
    $copyOk = ($LASTEXITCODE -lt 8)
}
$copyOk = $copyOk -and (Test-Path -LiteralPath "$copy\VERSION.json") -and
    (Test-BRAVODeployRuntimeMatchesManifest -RuntimeRoot $copy -ManifestPath "$kit53\RUNTIME_MANIFEST.json" -ExcludeDirs $excludeDirs).IsMatch
"Чиста 5.3: $clean53; копія готова: $copyOk"
```

- `копія готова: True` — продовжуйте.
- `Чиста 5.3: True; копія готова: False` — копія не вдалася. Звільніть місце або
  перейменуйте стару `.before_rollback` від попереднього відкату й повторіть.
- `Чиста 5.3: False; копія готова: False` — у комплекті вже не лише файли 5.3
  (наприклад, після автоматичного відкату з кодом `2`), копіювати нема чого.
  Повернутися на 5.3 можна буде з `$kit53`. Щоб продовжити, виконайте
  `$copyOk = $true`.

Тепер повернення файлів. `BRAVO.config`, `BRAVO.local.config`, `LOGS` і каталоги
даних не змінюються:

```powershell
if ($copyOk) {
    $restore = Invoke-BRAVODeployExactRestore -RuntimeRoot $runtime -BackupRoot $backup -StagedRoot $kit53 -ExcludeFiles $excludeFiles -ExcludeDirs $excludeDirs
    $match = Test-BRAVODeployRuntimeMatchesManifest -RuntimeRoot $runtime -ManifestPath "$backup\RUNTIME_MANIFEST.json" -ExcludeDirs $excludeDirs
    $restore.Errors
    $match.Problems
    'Комплект ' + $oldVersion + ' цілий: ' + ($match.IsMatch -and @($restore.Errors).Count -eq 0)
} else {
    'СТОП: копії 5.3 немає, файли не змінено.'
}
```

Очікувано: лише рядок `Комплект <попередня версія> цілий: True`. `False` — рядки вище називають
причину (наприклад, відкритий файл): усуньте її й повторіть цей блок. Немає
`True` або `False` — функція не спрацювала: крок 0 і знову цей крок. Без `True`
далі не йдіть; якщо повтори не допомагають — «Повернення на 5.3».

#### Крок 4. Дозволити старішу версію

```powershell
& "$runtime\BRAVO_RUNTIME_GUARD.ps1"
$LASTEXITCODE
```

- `35` — очікувано, виконайте блок нижче.
- `0` — 5.3 ще не записала свою версію або дозвіл уже діє. Перевірте
  `[Environment]::GetEnvironmentVariable('BRAVO_ALLOW_DOWNGRADE', 'Machine')`:
  `1` — перейдіть до кроку 5; порожньо й рядка `BRAVO_ALLOW_DOWNGRADE` у виводі
  немає — дозвіл не потрібен, крок 5.
- Інший код — зупиніться й розберіть його за `OPERATIONS.md`.

```powershell
[Environment]::SetEnvironmentVariable('BRAVO_ALLOW_DOWNGRADE', '1', 'Machine')
$env:BRAVO_ALLOW_DOWNGRADE = '1'
& "$runtime\BRAVO_RUNTIME_GUARD.ps1"
$LASTEXITCODE
```

Очікувано: рядок `Продовжено через BRAVO_ALLOW_DOWNGRADE=1` і `0`. Запишіть причину
відкату в журнал змін установи.

- Потрібна саме системна змінна (`Machine`): `$env:` завдання `SYSTEM` не бачать.
- Дозвіл не змінює записану версію, тому змінна потрібна весь час, поки працює
  попередня версія. Весь цей час захист не зупинить і інший старіший комплект.
- Не видаляйте `BRAVO_VERSION_STATE.json` (`OPERATIONS.md`, розділ про код `35`).

#### Крок 5. Зареєструвати завдання

Саме в окремому процесі, щоб не використати модулі іншої версії з цього вікна:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$runtime\BRAVO_TASKS_INSTALL.ps1"
$LASTEXITCODE
```

Очікувано: `0`. Інший код — завдань може не бути, а отже й копій: усуньте причину з
виводу й повторіть.

```powershell
Get-ScheduledTask | Where-Object { $names -contains $_.TaskName } | Select-Object TaskPath, TaskName, State
```

| Завдання | Очікувано |
|---|---|
| `BRAVO_ARCHIV`, `BRAVO_MAINTENANCE`, `BRAVO_ARCHIV_HEALTH` | є, `Ready` (якщо їх не вимкнено в конфігурації) |
| `BRAVO_RESTORE_RECOVERY` | лише за `Restore.BootRestoreMode = 'HoldServices'` |
| `BRAVO BAZA Synchronization` | `5.2.6` і старіші: **немає** (якщо є, одразу вимкніть командою нижче й перевірте крок 1). `5.2.7`: є, якщо BAZA SFTP увімкнено |

```powershell
Get-ScheduledTask -TaskName 'BRAVO BAZA Synchronization' | Disable-ScheduledTask
```

Не використовуйте тут `BRAVO_SETUP.ps1`: він починає з `BRAVO_DRY_RUN.ps1`, а той у
5.2.x позначає старішу версію як `FAIL` навіть із дозволом, і до реєстрації не
доходить. З тієї самої причини, поки працює попередня версія, `FAIL` «Цілісність / Версія» у
`BRAVO_DRY_RUN.ps1` і `BRAVO_SETUP.ps1 -ValidateOnly` очікуваний. Інші `FAIL`
треба розібрати.

#### Крок 6. Перевірити завдання `SYSTEM` і служби

```powershell
$health = @(Get-ScheduledTask -TaskName 'BRAVO_ARCHIV_HEALTH')
$health | Select-Object TaskPath, TaskName, State
```

Очікувано: один рядок зі шляхом BRAVO.

```powershell
$health | Start-ScheduledTask
```

Повторюйте, доки `LastTaskResult` не перестане бути `267009` («ще виконується»):

```powershell
($health | Get-ScheduledTaskInfo).LastTaskResult
```

| Результат | Що робити |
|---|---|
| `0` або `10` | дозвіл діє; за `10` перегляньте попередження в журналі health |
| `35` | Планувальник не бачить змінної, **архівація теж не працює**: перезавантажте Windows і повторіть крок |
| `33`, `34` | запуск заблоковано, **архівація теж не працює**: `OPERATIONS.md`, розділ цього коду |
| інший код до `90` | захист від відкату пройдено, але є інша проблема: `OPERATIONS.md`, розділ цього коду |
| `267011` або довге число (наприклад, `2147942402`) | завдання не запустилося: `OPERATIONS.md`, «Вручну працює, а за розкладом — ні» |

Служби BRAVO:

```powershell
Get-Service -Name 'BRAVO', 'exchangAPI', 'BRAVOWeb', 'BRAVO Web', 'Br-a-vo.web', 'Apache*' -ErrorAction SilentlyContinue |
    Select-Object Name, Status, StartType
```

Очікувано: установлені служби, крім `Disabled`, мають стан `Running`. Якщо служба
стоїть, запустіть її `Start-Service -Name '<Name>'`: попередня версія не має завдання
`BRAVO_SERVICE_RECOVERY`, яке робило це в 5.3.

Наступного ранку переконайтеся, що нічна архівація й обслуговування завершилися.

#### Крок 7. Після повернення на 5.3

Рядок із кроку 1 під час повторного оновлення лишіть: 5.3 його не застосовує, а якщо
оновлення саме відкотиться, він захистить BAZA. Через нього `Update-BRAVOServer.ps1`
зупиниться до змін із повідомленням «Змінено обчислювані значення…». Якщо там названо
**лише** `schedulerSettings.BAZASync.Enabled`, повторіть ту саму команду з
`-AcceptConfigDefaults`. Якщо є й інші ключі, спершу перенесіть їх.

Команди нижче виконуйте лише після успішного оновлення: без змінної завдання
попередньої версії зупиняться з кодом `35`.

```powershell
[Environment]::SetEnvironmentVariable('BRAVO_ALLOW_DOWNGRADE', $null, 'Machine')
$env:BRAVO_ALLOW_DOWNGRADE = $null
```

Потім приберіть з `BRAVO.local.config` рядок `schedulerSettings.BAZASync.Enabled`,
якщо додавали його,
поверніть потрібні ключі з `BRAVO.local.config.5.3`, видаліть цю копію й каталог
`.before_rollback` і перезавантажте Windows, щоб змінну не бачили й процеси,
запущені раніше.

## 7. Відомі обмеження 5.3.0

- **Windows 10/11 без `diskshadow.exe`.** Якщо джерела архіву лежать на кількох
  томах, вони не архівуються: код `40`, архів не створюється. Перевірте
  `Test-Path "$env:SystemRoot\System32\diskshadow.exe"`; без нього тримайте
  `MODEL`, `BLOG` і `BRAVOEXCH` на одному томі.
- **Відновлення `-Mode OutOfPlace`.** Не задавайте `-TargetPath` усередині
  каталогу BAZA: скрипт такого шляху не відхиляє, а відновлені файли
  синхронізація передасть на SFTP.
- **`BRAVO_TASKS_DIAGNOSE.ps1` і комплект на диску даних.** Якщо власник кореня
  диска — `NETWORK SERVICE`, захисна перевірка не підтверджує шлях, і для кожного
  завдання буде `[WARN] ... Unknown — ціль -ConfigPath не класифіковано: param()
  скрипта недоступний`. На роботу завдань це не впливає. Орієнтуйтесь на
  `LegacyPrimary=0` і аргументи завдань у Планувальнику (розділ 4).
- **Код `10` у `BRAVO_HEALTH.ps1` на справному сервері (#620).** Якщо SFTP-архіви
  не вдається перевірити через WinSCP .NET, Health успішно перевіряє їх резервним
  способом, але записує перехід як `WARNING`, тому код завершення `10`, а не `0`.
  Так само поводиться `5.2.x`. Орієнтуйтесь на підсумковий рядок журналу.
