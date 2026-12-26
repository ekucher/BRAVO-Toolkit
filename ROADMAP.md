# BRAVO-Toolkit — дорожня карта

Цей документ визначає актуальний порядок розвитку BRAVO-Toolkit. Детальні технічні design notes для окремих великих функцій залишаються в `TODO_FEATURES.md`; `ROADMAP.md` є канонічним джерелом пріоритетів і послідовності реалізації.

## Принципи планування

- Спочатку усуваються відомі production-ризики й прогалини release-процесу, потім додаються нові функції.
- Backup вважається надійним лише тоді, коли його регулярно перевірено реальним restore drill.
- Компрометація одного LIMS-сервера не повинна давати можливість знищити всю історію резервних копій.
- Root `BRAVO_*.ps1` залишаються thin entrypoints; нова доменна логіка належить `modules/BRAVO.<Domain>/`.
- Telemetry/monitoring не повинні змінювати exit code або результат Archive/Health/Maintenance/Restore.
- Auto-update не реалізується раніше, ніж існують стабільний release artifact, перевірка цілісності, atomic activation і rollback.

## Актуальні технічні обмеження

### Автентифікація SFTP

Production SFTP для Hetzner Storage Box залишається password-based. Перехід на public-key authentication не є поточним завданням, оскільки використовуване сховище в цьому deployment-профілі працює з парольною автентифікацією.

Найближчі роботи в цій області обмежуються посиленням існуючої моделі:

- host-key pinning залишається обов'язковим;
- credentials зберігаються у Windows Credential Manager;
- секрети не записуються в config/logs;
- зберігається мінімально необхідний доступ SFTP-акаунта;
- окремо опрацьовується захист remote backup history від масового видалення/шифрування.

Public-key authentication можна переглянути пізніше, якщо зміниться backend або з'явиться сумісний режим без погіршення операційної підтримки.

### Authenticode / підписані релізи

Authenticode, підписані git tags і криптографічно підписаний release manifest не входять до найближчого плану. До них повертаємось, якщо реалізація не потребує істотних додаткових витрат, окремої складної PKI або значного операційного навантаження.

До того часу основними контролями цілісності лишаються:

- `RUNTIME_MANIFEST.json`;
- `TOOLS_MANIFEST.json`;
- CI;
- PSScriptAnalyzer security rules;
- gitleaks;
- release policy;
- provenance через `VERSION.json.sourceCommit`/`buildId`.

## P0 — стабілізація й production safety

### P0.1 — Завершити hotfix 5.0.1

**Статус (2026-08-25): цикл закрито.** PR #45 (`hotfix/5.0.1`) злито,
stable `5.0.1` випущено 2026-08-18 (тег `v5.0.1`, CHANGELOG §5.0.1) і
синхронізовано назад у `developer`. Формального real-server acceptance
саме PR #45 у репозиторії не зафіксовано (промоція спиралась на
CI + повний self-test із regression-доказом); notification
routing/override поведінку повторно підтверджено real-server
acceptance циклу 5.1.0 (rc.2/rc.4 PASS).

Поточний production-дефект notification override має бути закритий до нових feature-релізів.

Критерії завершення:

- [ ] PR #45 проходить real-server acceptance. *(не зафіксовано окремо;
      покрито опосередковано acceptance 5.1.0-rc.2/rc.4)*
- [ ] Перевірено `NotificationMode=none/errors_only/all` з `-EnableAllSlack`/`-DisableAllSlack`. *(окремий протокол відсутній)*
- [ ] Перевірено GENERAL/ALERTS routing і credential fallback. *(routing підтверджено acceptance 5.1.0-rc.4)*
- [ ] Перевірено Maintenance final report і критичні alerts. *(окремий протокол відсутній)*
- [x] `5.0.1-rc.1` промотовано у stable `5.0.1` без функціональних змін після acceptance.
- [x] Hotfix синхронізовано назад у `developer`.

### P0.2 — Закрити release governance

Мета — унеможливити повторення прямого feature merge у `master` в обхід RC/acceptance.

**Статус (2026-12-22): закрито — protection увімкнено на `master` і
`developer`.** PR #46 злито
(`ci/Test-BRAVOMasterMergePolicy.ps1` працює в CI). PR #92 додав
семантичне порівняння stable-версій (`Test-BRAVOStableVersionPromotion`
з регресіями, включно з кейсом `5.10.0 > 5.9.0`). Гілка
`hardening/release-governance` додала перевірку repository identity
(`Test-BRAVOMasterMergeSource`: PR у `master` приймається лише з
`developer`/`hotfix/*` ЦЬОГО репозиторію; fork з однойменною гілкою —
FAIL; невідомий head-репозиторій — fail-closed). Репозиторій став
публічним, тож branch protection доступний без GitHub Pro.

**Перевірений стан 2026-12-22 (GitHub REST API,
`GET /branches/{b}/protection`; мусить бути перечитано перед рішенням).**
На обох гілках: шість required checks (канон `RELEASE_POLICY.md` §13.3),
`strict: true`, `enforce_admins: true`, вимога PR без обов'язкових
схвалень, force push і видалення гілки заборонені. На `developer` захист
з'явився після перевірок 2026-09-30 і 2026-10-01, які його не знаходили.
Його фактичні налаштування відрізняються від цільових у
`RELEASE_POLICY.md` §13.4 двома пунктами: `strict` увімкнено (ціль —
`false`), а `Config parity (BRAVO_CONFIG_LOADER)` не входить до required
checks. Що з цього привести у відповідність — рішення власника.

Критерії завершення:

- [x] PR #46 доведено до merge після виправлення всіх review findings.
- [x] Gate перевіряє дозволене джерело PR (`developer` або `hotfix/*`) і repository identity.
- [x] Gate вимагає семантичне збільшення stable version, а не лише нерівність рядків. *(PR #92)*
- [x] `master` не приймає feature/fix PR напряму. *(CI-гейт `ci/Test-BRAVOMasterMergePolicy.ps1` + branch protection `master` з required checks і `enforce_admins`, live 2026-12-22)*
- [x] Branch/repository settings максимально обмежують direct push, force push і випадковий merge настільки, наскільки це дозволяє поточний GitHub plan. *(`master` і `developer` — protected, live 2026-12-22)*

### P0.3 — Захист remote backup history

Це головний залишковий ризик для даних. Компрометація LIMS-сервера або його SFTP credentials не повинна дозволяти знищити всі історичні копії.

Цільовий напрям:

- окремити створення нової backup generation від права масового видалення історії;
- використовувати server-side snapshots/versioning/immutable policy там, де це підтримує storage backend;
- або організувати pull-based/second-copy процес із системи, credentials якої відсутні на LIMS-сервері;
- перевіряти, що retention не може знищити останню незалежну recoverable copy.

Критерії завершення:

- [x] Обрано конкретну схему для Hetzner Storage Box/вторинного сховища:
      вбудовані Hetzner Storage Box Snapshots (20 знімків, щоденно
      о 05:00 UTC, керовані окремо через Hetzner Robot — credentials,
      відсутні на LIMS-сервері й у Credential Manager). Другий,
      pull-based/offline шар (окрема система з окремими credentials)
      свідомо відкладено на P1.3 — снапшоти вже закривають найгостріший
      сценарій розділу 5 `THREAT_MODEL.md` самостійно.
- [x] Задокументовано threat model і recovery procedure —
      `THREAT_MODEL.md` розділ 5 (мітигація/залишковий ризик) і
      розділ 12 (Recovery procedure).
- [x] Проведено тест: компрометований/видалений primary backup не знищує незалежну історичну копію.
      **Виконано 2026-08-19** на живому Hetzner Storage Box: снапшот-каталоги
      доступні read-only через SFTP (`/.zfs/snapshot/<name>/...`), файли з
      них відновлюються копіюванням без деструктивного повного Restore
      snapshot у Robot (повний Restore навмисно НЕ виконувався — він
      відкотив би весь бокс і видалив новіші снапшоти).

## P1 — доказова відновлюваність і deployment quality

### P1.1 — Автоматичний scheduled Restore Drill

**Статус (2026-08-26, цикл 5.3.0): реалізовано** (гілка
`feature/restore-verify`): задача `BRAVO_RESTORE_VERIFY` (weekly-тригер,
типово Сб 04:00, `schedulerSettings.RestoreVerify`) запускає наявний
`BRAVO_RESTORE_TEST.ps1 -NoPause -NotifyOnSuccess`; стан у
`%ProgramData%\BRAVO\State\BRAVO_RESTORE_VERIFY_STATE.json`
(модуль `BRAVO.RestoreVerify`, атомарний запис, `LastVerifiedAt`
оновлюється лише повністю чистим прогоном); Health-крок
«Відновлюваність (restore drill)» оцінює вік проти
`restoreVerifySettings.MaxVerificationAgeHours` (типово 216 год).
Drill отримав runtime guard і bounded cleanup покинутих drill-каталогів.
Real-server acceptance розкладу/нотифікацій — окремим прогоном.

`BRAVO_RESTORE_TEST.ps1` став штатним елементом експлуатації, а не ручною процедурою.

Цільова поведінка:

```text
останній COMPLETE generation
        ↓
ізольований restore
        ↓
7z/hash/manifest validation
        ↓
file-count/size sanity
        ↓
cleanup
        ↓
machine-readable result + notification
```

Критерії завершення:

- [x] Додано окремий scheduler task `BRAVO_RESTORE_VERIFY`.
- [x] Розклад задається конфігурацією (`RestoreVerify.WeeklyOn/At`); типовий інтервал — щотижня (Сб 04:00).
- [x] Restore drill не торкається production paths і не зупиняє служби. *(незмінна властивість BRAVO_RESTORE_TEST)*
- [x] Є stable exit code/result contract. *(0/10/41/90 + JSON `-ResultPath`/`-AsJson` — без змін; + state-файл)*
- [x] Health може показати вік останньої успішної restore verification. *(крок «Відновлюваність (restore drill)»)*
- [x] Failure піднімає WARNING/CRITICAL залежно від причини. *(WARN→WARNING, FAIL→CRITICAL в ALERTS; SUCCESS→GENERAL для scheduled)*
- [x] Є bounded cleanup тимчасових restore artifacts. *(сироти >7 діб, ≤10 за прогін)*

### P1.2 — Стабільний release-артефакт

Мета — перестати трактувати довільний checkout/набір файлів як release package.

Мінімальний artifact:

```text
BRAVO-Toolkit-X.Y.Z.zip
BRAVO-Toolkit-X.Y.Z.zip.sha256
release-manifest.json
```

**Статус (2026-08-25): закрито.** Реалізовано
`.github/workflows/release-artifact.yml` +
`ci/New-BRAVOReleaseArtifact.ps1`: збірка з конкретного git ref із
провенанс-гейтом (`sourceCommit` має бути повним hash), `*.zip.sha256`,
`release-manifest.json` (product/version/sourceCommit/files+hashes),
повний self-test із розпакованого артефакту (розкладка оператора без `.git`) і,
з #556, також на checkout того самого коміта (сценарії, яким потрібен `.git`)
перед публікацією; процедура
отримання/перевірки описана в `BRAVO_SETUP.md`, розділ «Отримання
комплекту (release artifact)».

Критерії завершення:

- [x] Artifact збирається автоматично з конкретного release commit/tag.
- [x] SHA-256 перевіряється до deployment.
- [x] Manifest містить product, version, sourceCommit і список файлів/хешів.
- [x] Artifact проходить CI/self-test перед публікацією.
- [x] Документація оновлення посилається на artifact, а не на ручне копіювання випадкового checkout.

Підпис artifact/manifest є optional future hardening, не blocker для цього етапу.

### P1.3 — Життєвий цикл backup / розділення retention

Мета — зменшити blast radius credentials, якими користується Archive.

Напрями:

- BRAVO створює нові generations;
- destructive retention виконується окремим authority/process там, де це технічно можливо;
- останні verified generations мають незалежний захист від помилкового або зловмисного видалення.

Цей пункт може бути реалізований разом із P0.3, якщо storage architecture дозволяє.

### P1.4 — SELF_TEST fail-fast structural validation і timing telemetry

**Статус: DONE** (PR #138, змерджено в `developer` 2026-09-09, squash
commit `57b16cba77ea4f30fa4464a9be2d8bfa122c132a`).

Реалізовано:

- рання fail-closed structural preflight (runtime manifest integrity,
  обов'язкові manifest-файли, синтаксис production `*.Runtime.ps1`,
  критичний JSON) на bootstrap-межі, до імпорту manifest-covered
  helper-модулів;
- контрольований (не uncontrolled exception) fail-closed шлях для
  bootstrap integrity-scan збоїв;
- Phase 0 short-circuit: структурний провал зупиняє доменні тести й
  виходить через стандартний report-шлях;
- diagnostic timing telemetry: total wall-clock, per-suite wall-clock,
  `Root (inline)` wall-clock, assertion interval telemetry, Top 20
  найдовших assertion-інтервалів;
- framework-регресії для bootstrap integrity, tampered manifest-covered
  helper, invalid bootstrap manifest, Phase 0 short-circuit, fixture
  setup/cleanup провалів (включно з ACL/access-denied cleanup-станами
  і TEMP-незалежним fixture setup через `[IO.Path]::GetTempPath()`).

Final validation evidence: `PASS: 1893, FAIL: 0, Exit: 0, Total
wall-clock: 00:07:57.113`.

**Важливо:** ця telemetry — вимірювання/діагностика, НЕ P1
performance optimization. `SELF_TEST` не став суттєво швидшим
внаслідок цього PR; він лише отримав інструменти для вимірювання, де
саме витрачається час. Проблема довгого `SELF_TEST` (P1.5 нижче)
залишається відкритою.

### P1.5 — Оптимізація продуктивності SELF_TEST

**Статус: IN PROGRESS (частково виконано; звірено 2026-11-16 із
`docs/engineering/selftest-performance/results.md`, PR #534 злито в
`developer`).** Окремо від P1.4 (яка додала лише вимірювання, не
пришвидшення). Результат OPT-12: медіана повного прогону −7,8 % (3 пари,
гілка `perf/selftest-optimization`, база `1c45476c`); ціль −20–30 % не
досягнута.

Напрями й стан:

- AST/text caching для повторюваних parse-операцій — частково:
  OPT-03/06/07 прискорили окремі перевірки (parse-memo, AST-перевірки без
  scriptblock на вузол, розбір Markdown); повнота охоплення не оцінювалась;
- `-Suite` / `-Affected` — вибіркове виконання підмножини тестів —
  виконано (PR #367–#371); вибірковий прогін не є доказом для релізу;
- оптимізація runtime child-process smoke-test фікстур — частково: OPT-08
  (health-проба 13 child-процесів → 1; maintenance-проба); найдорожчі
  області (Configurator, BackupDestinations, ConfigLoader) не змінювались;
- декомпозиція кореневого `BRAVO_SELF_TEST.ps1` на менші одиниці
  виконання без втрати hermetic-гарантій — частково: тематичні suite в
  `selftest/` існують, але inline-тіло кореня виконується завжди;
- скорочення/видалення непотрібних `Start-Sleep`-очікувань там, де
  timing telemetry (P1.4) підтверджує, що вони не потрібні — у
  `results.md` не згадано; статус не встановлено;
- безпечний паралелізм там, де fixture-ізоляція це дозволяє — лише аналіз
  (`parallelism-inventory.md`, OPT-11); реалізації немає.

Використовувати timing telemetry з P1.4 (per-suite wall-clock, Top 20
найдовших assertion-інтервалів) як evidence base для пріоритизації
цієї роботи, а не здогадки.

## P2 — централізована експлуатація

### P2.1 — Машинозчитуваний health/status-контракт

**Статус (2026-08-26, цикл 5.3.0): реалізовано** (гілка
`feature/status-contract`): модуль `modules/BRAVO.Status/` — канонічний
власник контракту; кожна з чотирьох операцій після обчислення exit code
атомарно пише `%ProgramData%\BRAVO\State\STATUS\BRAVO_STATUS_<Operation>.json`
(fail-soft: помилка запису ніколи не змінює результат операції).
Спільне ядро схеми + `details` per-operation; поля
`lastCompleteGeneration`/`lastRestoreVerifiedAt`/`*Verified`/
`runtimeIntegrity`/`toolIntegrity` з ескізу нижче живуть у `details`
Health-файла. Транспорт/моніторинг поверх файлів — P2.2 (свідомо не
входить у v1 за рішенням власника: «моніторинг поки не робимо,
укріплюємо основу»).

Уніфікувати JSON-result для Archive, Health, Maintenance і Restore Verification.

Мінімальні поля:

```json
{
  "schemaVersion": 1,
  "host": "...",
  "packageVersion": "...",
  "operation": "Health",
  "status": "OK",
  "exitCode": 0,
  "lastCompleteGeneration": "...",
  "lastRestoreVerifiedAt": "...",
  "localVerified": true,
  "sftpVerified": true,
  "smbVerified": true,
  "runtimeIntegrity": "OK",
  "toolIntegrity": "OK"
}
```

Критерії завершення:

- [x] Один versioned schema для machine consumers. *(BRAVO.Status, schemaVersion 1)*
- [x] Жодних secret-bearing values. *(контракт + самотест Status/NoSecretBearingFields)*
- [x] Exit codes лишаються canonical source of failure class. *(status — проєкція exitCode; fail-soft самотести CallSiteIsFailSoft)*
- [x] JSON можна використовувати Zabbix/telemetry без парсингу console text. *(4 файли в `STATUS\`; сама інтеграція — P2.2)*

### P2.2 — Віддалена телеметрія парку серверів

Продовжити FEAT-003 із `TODO_FEATURES.md`, але після появи стабільного локального machine-readable contract.

**Статус (2026-12-24): частково реалізовано** (PR #225, злито в
`developer` 2026-09-28; вимкнено за замовчуванням —
`operationsReportingSettings.Enabled = $false`). Модуль
`modules/BRAVO.Operations/` має сталу ідентичність сервера,
self-enrollment, durable outbox із retry і dead-letter та надсилає події
Archive, Health і Maintenance в Operations API. Відмінності від плану
нижче: автентифікація — API-ключ сервера, а не HMAC (крок 4); heartbeat
надсилає завдання `BRAVO_OPERATIONS_HEARTBEAT` (типово кожні 30 хв, лише при
увімкненій звітності), але стан завдань Планувальника він не передає
(крок 3). Кроки 5, 7 і 8 — поза цим репозиторієм. Real-server acceptance ще
не виконано.

Порядок:

1. schema + server identity;
2. durable outbox;
3. heartbeat і Task Scheduler inspection;
4. HTTPS/443 + per-server HMAC;
5. gateway + PostgreSQL + idempotency;
6. task.started/task.finished;
7. stale/offline/overdue evaluation;
8. fleet dashboard / Zabbix integration.

Telemetry залишається outbound-only і не перетворюється на remote-command channel.

## P3 — configuration і lifecycle automation

### P3.1 — Config v2

**Статус: Foundation completed; final declarative Config v2 completion
pending.**

FEAT-001 із `TODO_FEATURES.md` залишається важливим, але не випереджає production safety та restore verification.

Ціль: package defaults + site-local data-only overrides + deterministic schema validation + legacy migration.

**P0 Configuration Foundation — DONE** (змерджено в `developer`):
canonical built-in defaults, deterministic deep merge (array replace,
явний `@()` — валідний override, `Limits.ExcludedDrives` дефолт —
`@()`), опційний `BRAVO.config`, `-ConfigPath` AUTO/EXPLICIT-контракт,
derivation після merge, post-merge security-invariant re-validation,
data-only `BRAVO.local.config` (dot-шлях → значення).

**Site-шар перейшов на non-executing AST-parser (#154, B1).** Раніше
тут було `CheckRestrictedLanguage` з порожніми command/variable
allow-lists, а потім `& $scriptBlock`: виклики cmdlet/функцій і
посилання на недозволені змінні блокувались до виконання, але
граматика від цього не ставала суто літеральною (restricted-language
усе ще допускає окремі вирази — наприклад, арифметичні/range), і
validated `ScriptBlock` усе одно ВИКОНУВАВСЯ, тож дозволений вираз
обчислювався. Тепер site-файл парситься в AST і обходиться за явним
fail-closed переліком дозволених вузлів-літералів
(`modules/BRAVO.Configuration/BRAVO.Configuration.DataFile.psm1`);
scriptblock не створюється й не викликається. Сам `BRAVO.config`
лишається виконуваним PowerShell-скриптом — це окремий крок B4.
Precedence сьогодні: `DEFAULT <
BRAVO.config (опційно) < BRAVO.local.config (опційно)`. Деталі —
`docs/design/BRAVO_CONFIGURATION_FOUNDATION_DESIGN.md`.

**Config v2 — ціль змінено Issue #216 (2026-09-24, замінює D2).**
Рішення власника **D2** (2026-09-14) визначало цільову модель v2 як
**двошарову, постійну** (`DEFAULT < BRAVO.config < BRAVO.local.config`,
`BRAVO.config` лишається назавжди опціональним DATA-only шаром
перевизначення сайту/розгортання). Це рішення **застаріло**: чинний
мандат — Issue #216, підтверджений власником 2026-09-26
(«У версії 5.3 взагалі не повинно бути BRAVO.config»). Для 5.3
`BRAVO.config` не читається, не шукається й не виконується у
нормальному production-виконанні взагалі — legacy `BRAVO.config`
допускається лише для міграції 5.2→5.3, міграційних тестів/фікстур,
доказів паритету й історичної документації. Це реалізовано в рантаймі
для фіксованого переліку 15 production-runtime і operator-entrypoint-ів
(`Get-BRAVOProductionEntryPointRelativePath` у
`ci/BRAVOConfigV2CutoverGates.ps1`): вони передають
`-DisallowLegacyPrimaryAutoDetect` у `Import-BravoConfiguration`
(`BRAVO_CONFIG_LOADER.ps1`, issue #216 Wave B), а кореневий `BRAVO.config`
прибрано з release-пакета (issue #154 крок B4-2). Розрив із
`BRAVO_OPERATIONS_HEARTBEAT.ps1` (доданий пізніше в PR #225 і викликав
`Import-BravoConfiguration` без прапорця) закрито в PR #317 (B7, #154):
heartbeat передає прапорець і входить до переліку, а гейт
`CONFIG_LOADER_CALLER_COMPLETENESS` вимагає, щоб перелік дорівнював
фактичним AST-викликачам і кожен виклик у переліченому entrypoint
прив'язував прапорець (перевірено за кодом `developer` `610e93f`,
2026-10-01). Непрямі виклики й дочірні процеси — поза гейтом (#239,
#320). Реалізація рантайму — не те саме,
що прийнята міграція парку (B5) чи завершене release-governance. Повний перелік
залишкових gaps, історія D2-дизайну (B1–B3) і DoD regression matrix —
`docs/design/BRAVO_CONFIGURATION_V2_COMPLETION.md` (там же — банер про
заміну D2 на початку документа).

Починати наступний PR-цикл після стабілізації P0/P1, якщо ручний merge `BRAVO.config` продовжує створювати реальний операційний ризик.

### P3.2 — Атомарний версійований deployment / rollback

FEAT-002 реалізується після stable release artifact і, бажано, Config v2.

Порядок:

1. stable launcher;
2. versioned release directories;
3. deployment pointer;
4. staging + validation;
5. atomic activation;
6. automatic rollback;
7. update journal;
8. лише після цього — можливість auto-download/auto-update.

Silent auto-update production серверів до завершення цих етапів заборонений архітектурно.

### P3.2a — BRAVO_UPDATE.ps1: operator-triggered оновлення (перенесено на 5.3.0)

**Не реалізовується у 5.2.0.** Раніше запланований на цикл 5.2.0, але
перенесений на `5.3.0`: це окремий функціональний цикл із новою
поверхнею атаки (download release-артефакта з GitHub, перевірка
цілісності отриманого артефакта, staging, `robocopy /MIR` у runtime,
partial-update semantics, rollback, recovery після перерваного update,
trust/integrity guarantees) — кожен пункт вимагає власного acceptance,
який не повинен блокувати вже готовий 5.2.0 scope (виправлення
production-інцидентів циклу dev.1). У коді 5.2.0 щодо P3.2a — нуль змін;
`BRAVO_UPDATE.ps1` і `modules/BRAVO.Update/` реалізуються окремим циклом.

**Стан (2026-12-22):** у `developer` цього коду немає. Реалізація —
відкритий PR #535 (`feature/installer-v1`, BRAVO Installer v1), не злито.
До нього діють проміжні `deploy/Install-BRAVOServer.ps1` і
`deploy/Update-BRAVOServer.ps1` (`deploy/README.md`).

Проміжний етап P3.2 (закриває його кроки staging + validation +
rollback у спрощеній формі), спершу запланований на цикл 5.2.0. Автоматизує
рівно те, що виконувалось вручну при оновленні парку до v5.1.0
(production-сервер BRAVO, 2026-08-20), разом із виявленими там граблями.

Форма: thin entrypoint `BRAVO_UPDATE.ps1` + домен-модуль
`modules/BRAVO.Update/`. Запуск — ЛИШЕ явною командою оператора на
сервері (elevated); жодного scheduled-тригера і жодного silent-режиму.

Обов'язкові кроки одного прогону:

1. TLS 1.2 примусово (legacy-сервери 2016 не мають його дефолтом);
2. завантаження артефакта GitHub Release за явним тегом (`-Tag vX.Y.Z`,
   без "latest" за замовчуванням) + звірка SHA-256 з `.zip.sha256`;
3. staged-розпакування в тимчасовий каталог, НЕ в runtime;
4. диф `BRAVO.config` поточного комплекту зі staged: змінені ЗНАЧЕННЯ
   (не коментарі/нові дефолти) -> STOP з переліком, оновлення
   продовжується тільки після явного підтвердження перенесення;
5. preflight: жодне завдання `\BRAVO\` не Running;
6. backup поточного комплекту копіюванням у `<runtime>.old_<ver>`
   (Rename-Item каталогу runtime НЕМОЖЛИВИЙ — ACL-захист
   BRAVO_TASKS_INSTALL забороняє його навіть адміністратору; спроба
   rename+move кладе новий комплект УСЕРЕДИНУ старого і блокує нічні
   завдання guard-ом з кодом 33);
7. дзеркалення staged у runtime НА МІСЦІ (robocopy /MIR з виключенням
   LOGS) — шлях, ACL і визначення завдань Планувальника не змінюються;
8. гейти після заміни: VERSION.json = очікуваний тег; Runtime Guard
   exit 0; `BRAVO_SETUP -Action Scheduler` (нові завдання версії);
   `BRAVO_SETUP -Action Test` без FAIL;
9. update journal: запис (стара/нова версія, тег, sha256, оператор,
   результати гейтів) у machine state;
10. автоматичний відкат із backup-копії при провалі будь-якого гейта
    8 (дзеркалення назад тим самим механізмом), зі збереженням логів
    невдалої спроби.

Свідомо НЕ входить у P3.2a (лишається за повним P3.2/P4):
versioned-каталоги з deployment pointer, atomic activation,
auto-download за розкладом, будь-який silent-режим, підпис артефактів.
Довіра до артефакта в P3.2a = TLS до GitHub + SHA-256 з того самого
каналу — прийнятно для операції, яку ініціює і спостерігає оператор,
недостатньо для автономної.

### P3.3 — Поступове зменшення великих файлів

**Статус: заплановано, починати лише після випуску stable 5.3.0.** Це не
загальний refactoring: мета — щоб критичні шляхи архівації, реставрації та
відновлення можна було змінювати й тестувати частинами.

Стан на `5.3.0-rc.4` (рядки коду без коментарів і вкладених функцій):

| Черга | Функція | Рядків коду | Файл, усього рядків |
|---|---|---|---|
| 1 | `Main` | 2127 | `BRAVO.Archive.Runtime.ps1`, 12156 |
| 2 | `Invoke-BRAVOMaintenance` | 2840 | `BRAVO.Maintenance.Runtime.ps1`, 13409 |
| 3 | `Invoke-BRAVOHealth` | 1176 | `BRAVO.Health.Runtime.ps1`, 7228 |
| 4 | `Invoke-BRAVODataRestore` | 1284 | `BRAVO.DataRestore.Runtime.ps1`, 4836 |

`Main` в Archive перша, хоча `Invoke-BRAVOMaintenance` більша: Maintenance
змінює робочу модель, тож до неї варто братися з уже перевіреним підходом.

Порядок роботи:

- один файл за раз, одна відповідальність на PR, за «Workflow рефакторингу» в
  `docs/engineering/architecture.md`;
- спершу характеризаційні тести частини, яку виносять, потім перенесення без
  зміни поведінки;
- повний `BRAVO_SELF_TEST.ps1` після кожного кроку; для кроків, що зачіпають
  служби, VSS, SFTP чи реставрацію, — ще й перевірка на тестовому сервері;
- не поєднувати з новими функціями, виправленнями чи промоцією stable.

Супутнє прибирання:

- історію правок (номери PR, кола рев'ю, збірки) прибирати з коментарів того
  коду, який виносять, зберігаючи причину;
- інструменти пілота Config v2 (`deploy/*ConfigV2Pilot*`, їхній workflow і
  тести) видалити окремим PR після рішення власника, що міграцію серверів
  завершено.

Критерії завершення:

- [ ] жодна з чотирьох функцій не перевищує 100 рядків коду;
- [ ] поведінка, exit-коди й журнали не змінились;
- [ ] `ci/CODE_SIZE_EXCEPTIONS.json` не містить записів для цих файлів.

## P4 — опційне посилення захисту

Виконувати лише після основних operational задач або коли з'явиться дешевий/простий шлях реалізації:

- Authenticode для PowerShell;
- signed release manifest;
- signed git tags;
- SFTP public-key authentication для backend, який це підтримує;
- інші supply-chain controls, що потребують окремої PKI/сертифікатів.

Ці пункти не повинні блокувати P0–P3.

## Рекомендована послідовність

```text
1. acceptance/stable для hotfix 5.0.1                      [цикл закрито, P0.1]
2. gate управління релізами master/release governance      [закрито, P0.2]
3. захист історії віддалених резервних копій               [критерії виконано, P0.3]
4. плановий Restore Drill                                  [у developer, P1.1]
5. stable release ZIP + SHA-256 + маніфест                 [закрито, P1.2]
6. розділення повноважень retention
7. машинозчитуваний контракт статусу                       [у developer, P2.1]
8. віддалена телеметрія парку серверів / інтеграція Zabbix [частково, P2.2]
9. Config v2                                               [частково, P3.1]
10. атомарний deployment + rollback
11. auto-update
12. опційне підписання / посилення захисту public-key
13. поступове зменшення великих файлів                     [після stable 5.3.0, P3.3]
```

## Що не є поточним пріоритетом

- загальний refactoring без конкретного defect/security/testability benefit;
- microservice-style дроблення PowerShell-модулів;
- SFTP public-key migration для Hetzner Storage Box;
- Authenticode лише заради формальної наявності підпису;
- remote command execution через telemetry gateway;
- auto-update до появи atomic rollback і перевіреного release artifact.
