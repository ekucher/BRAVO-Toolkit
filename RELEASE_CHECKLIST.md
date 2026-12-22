# RELEASE_CHECKLIST.md

Чек-лист перед випуском нового `packageVersion` на `master`
(`releaseChannel: "stable"`). Розділ 1 — те, що реально виконується
сьогодні і чого self-test уже вимагає; пропуск цих пунктів або залишає
самотест червоним, або є прямим порушенням процесу цієї гілки. Розділ 2 —
рекомендації з плану виправлень (аудит P2.6), які ще не автоматизовані:
не позначайте їх як виконані лише тому, що вони є в списку.

## 1. Обов'язково перед кожним релізом

- [ ] `VERSION.json` оновлено: `packageVersion`, `releaseDate`, `buildId`
      (короткий git-hash коміту релізу).
- [ ] **Провенанс версії** (щоб на сервер не потрапив pre-stamp артефакт —
      `packageVersion` нова, а `sourceCommit`/`buildId` від старого коміту):
      1) закомітьте весь код релізу (разом із bump `packageVersion`);
      2) на **чистій** робочій копії запустіть
      `.\ci\Update-BRAVOVersionStamp.ps1 -Apply` (брудну копію скрипт
      відхиляє — це навмисно); 3) перегенеруйте `RUNTIME_MANIFEST.json` і
      закомітьте `VERSION.json`+`RUNTIME_MANIFEST.json` окремим коміт-stamp;
      4) тег ставиться на коміт-stamp. **Розгортати треба ТЕГ (коміт-stamp), а
      не проміжний коміт коду** — інакше `VERSION.json` ще міститиме
      попередній stamp. `BRAVO_SELF_TEST.ps1` (`Version/StampConsistency`)
      перевіряє, що `buildId` є префіксом `sourceCommit`.
- [ ] `ModuleVersion` усіх `modules\*\*.psd1` синхронізовано з
      `VERSION.json.packageVersion` — `BRAVO_SELF_TEST.ps1` перевіряє це
      автоматично (`Version/ModuleManifests`), релізу без збігу не буде.
- [ ] Версія в заголовках `README.md` і `BRAVO_SETUP.md` синхронізована з
      `VERSION.json`.
- [ ] `CHANGELOG.md` містить новий розділ версії з описом усіх реальних
      змін (не лише "виправлення багів" — конкретно що і чому).
- [ ] `README.md`/`SECURITY.md` оновлені, якщо змінилась поведінка,
      конфігурація, модель безпеки чи підтримувані версії ОС.
- [ ] `BRAVO_SELF_TEST.ps1` пройдено повністю на Windows PowerShell 5.1
      (`SELF-TEST PASSED`, без жодного `[FAIL]`, 0 рядків `[НЕДОСТУПНО]` і 0
      перерваних секцій; дві останні умови перевіряються вручну за логом:
      `SELF-TEST PASSED` і код 0 друкуються й з `[НЕДОСТУПНО]`).
- [ ] `BRAVO_DRY_RUN.ps1 -TestAccess` пройдено під production task account
      (`SYSTEM`): source enumerate/metadata read, VSS capability та real
      create/write/read/delete probes для RuntimeRoot\LOGS, SystemLogRoot,
      BackupRoot, destinations, `.work`, ProgramData lock/state.
- [ ] Тестовий backup підтвердив один Snapshot Set/GenerationId для всіх
      enabled MODEL/BLOG/BRAVOEXCH, `COMPLETE` manifest і відсутність
      overwrite попереднього valid generation.
- [ ] Restore drill виконано з explicit `-GenerationId`; MODEL/BLOG/
      BRAVOEXCH взяті з одного `COMPLETE` manifest, а не independently newest.
- [ ] Приймання T1–T5 (`RELEASE_POLICY.md` §9.5) виконано на **фінальному
      zip з DRAFT Release після тега, до публікації**, на Windows Server 2022
      + PS 5.1 і на окремому Windows 11 + PS 5.1 (повний T1–T5 на обох).
      T2 — реальне оновлення шляхом лінії релізу (`deploy\Update-BRAVOServer.ps1`
      для developer/5.3 — з винятком, поки відкриті P0 за MD-10; ручна
      процедура runbook для master/5.2.x), а не лише `-PreflightOnly`. Кожен
      статус, відмінний від `PASS`, закрито винятком (`RELEASE_POLICY.md`
      §9.6). Інструмент цього не перевіряє — звірте вручну.
- [ ] Evidence-документ `docs/BRAVO_<ver>_ACCEPTANCE_EVIDENCE_<date>.md`
      (`RELEASE_POLICY.md` §9.7) закомічено, у ньому SHA-256 zip і `sourceCommit`; release
      notes посилаються на нього.
- [ ] Кожен новий self-test підтверджено регресійно: тимчасово зламати
      відповідну логіку, переконатися що самотест червоніє саме на новому
      тесті, відновити, переконатися що знову зелено. (Практика цієї
      гілки — не інструмент, який це вимагає автоматично; дотримуйтесь
      вручну.)
- [ ] GitHub Actions CI (`.github/workflows/ci.yml`) зелений на коміті
      релізу — перевірте вкладку Actions перед тегуванням. Цей пункт —
      обов'язкова ручна звірка: required checks (live 2026-12-22 — ті
      самі шість на `master` і `developer`) блокують merge PR, але не
      створення тега і не охоплюють push-прогін на коміті релізу. Перед
      рішенням стан захисту перечитати заново; бажана політика й
      live-стан — `RELEASE_POLICY.md`, розділи 13.3 і 13.4.
- [ ] `RUNTIME_MANIFEST.json` перегенеровано **після останньої зміни
      коду**: `ci\Update-BRAVORuntimeManifest.ps1 -Apply`. Без цього
      свіжо розгорнутий комплект заблокує сам себе на першому ж запуску
      (код `33`). Самотест `RuntimeManifest/RepositoryManifestMatchesRuntime`
      і CI-крок «Integrity manifests are current» це ловлять, але
      пам'ятайте: маніфест треба оновити ОСТАННІМ, після всіх правок.
- [ ] Якщо оновлювались `Tools/` (`7za.*`, `WinSCP.*`): `TOOLS_MANIFEST.json`
      оновлено через `ci\Update-BRAVOToolsManifest.ps1 -Apply` **на робочій
      станції** (не на сервері), `git diff -- TOOLS_MANIFEST.json`
      переглянуто вручну — нові хеші мають відповідати саме тому файлу,
      який ви свідомо завантажили з офіційного джерела. Самотест
      `ToolManifest/RepositoryManifestMatchesTools` не дасть змержити
      комплект, у якому маніфест розійшовся з реальними `Tools/`, але він
      не може перевірити ПОХОДЖЕННЯ бінарника — це ваша відповідальність.
- [ ] Якщо PSScriptAnalyzer заблокував security-правило: додано
      **точковий** `[Diagnostics.CodeAnalysis.SuppressMessageAttribute]`
      із змістовним `Justification` біля конкретної функції — НЕ
      глобальний `-ExcludeRule` у workflow і НЕ видалення правила з
      `PSScriptAnalyzerSettings.psd1` (розділ 8.2 SECURITY.md).
      Самотест це охороняє, але усвідомлюйте, що саме підписуєте.
- [ ] Усі змінені `.ps1`/`.psm1`/`.psd1` з кирилицею збережені як UTF-8 З
      BOM (`[IO.File]::ReadAllBytes` перші 3 байти `EF BB BF`) —
      `BRAVO_SELF_TEST.ps1` перевіряє парсинг, але не сам факт BOM;
      звірте вручну для кожного зміненого файла.
- [ ] `packageVersion` і `releaseChannel` відповідають гілці
      (`RELEASE_POLICY.md`, розділи 2 і 5.3): `developer` —
      `X.Y.Z-dev.N` + `development` або `X.Y.Z-rc.N` + `prerelease`;
      `master` — `X.Y.Z` + `stable`. Перевіряється механічно:
      `.\ci\Test-BRAVOReleasePolicy.ps1` локально і крок «Release policy»
      у CI. Вручну звіряти `git diff master developer -- VERSION.json`
      більше не потрібно — навпаки, різниця там тепер обов'язкова
      (розділ 4 політики: однакова версія в обох гілках заборонена).
- [ ] Git tag `vX.Y.Z` створено на **коміті-stamp** (анотований —
      `git tag -a`, з описом ключових змін версії). Розгортання бере саме тег,
      а не проміжний коміт коду (див. «Провенанс версії» вище).
- [ ] `git diff` перед комітом переглянуто вручну — жодних секретів,
      реальних облікових даних чи production-шляхів у сирцях.

## 1.1. Acceptance для релізів зі змінами кодування/сумісності архівів (A2)

Обов'язково, коли реліз змінює спосіб передачі пароля 7-Zip, кодування
stdin, чи будь-яку іншу поведінку, що впливає на читання **вже
існуючих** production-архівів (приклад: BOM-fallback для legacy
паролів, 5.2.0-rc.1) — не лише для новостворених:

- [ ] На HOST-11 або іншому контрольованому сервері перевірено
      generation, реально створену **попередньою** stable-версією
      (не свіжостворену цим релізом): `BRAVO_DATA_RESTORE.ps1
      -ListGenerations`, потім OutOfPlace restore цього generation,
      потім `BRAVO_RESTORE_TEST.ps1`.
- [ ] Перевірка виконана окремо під task account/`SYSTEM` **і** в
      інтерактивній операторській PowerShell-сесії — не припускається,
      що обидва середовища використовують той самий code page.
- [ ] Для обох запусків записано `[Console]::InputEncoding.CodePage` і
      `[Console]::OutputEncoding.CodePage` (docstring/evidence-файл
      acceptance), а не лише підсумковий PASS/FAIL.

## 2. Рекомендовано аудитом, ще НЕ автоматизовано в цьому репозиторії

Ці пункти навмисно не позначені чекбоксами обов'язкового виконання — на
сьогодні для них немає інструмента чи процесу в репозиторії. Виконуйте
вручну, де можете, і не покладайтесь на цей файл як підтвердження, що
вони справді зроблено.

- CI (аудит AUD-001) — тепер існує: `.github/workflows/ci.yml`
  (`windows-latest`, парсинг, BOM, JSON, `PSScriptAnalyzer`, повний
  `BRAVO_SELF_TEST.ps1`, `gitleaks`), запускається на кожен push/PR.
  Branch protection (перевірено через GitHub REST API 2026-12-22,
  мусить бути перечитано перед рішенням): `master` і `developer` —
  protected, шість required checks з канону `RELEASE_POLICY.md` §13.3,
  `strict`, `enforce_admins`, вимога PR, заборона force push і видалення.
  Захист не налаштовувати повторно: розбіжності з бажаною політикою —
  рішення власника, `RELEASE_POLICY.md` §13.4.
- Tools hashes (`TOOLS_INTEGRITY.json`) — TOFU, не еталонний release
  manifest; оновлюються самі при першому запуску на кожному сервері, а
  не публікуються разом з релізом (аудит P0.2).
- Підписаний release manifest / Authenticode на `.ps1`/`.psm1`/`.psd1` —
  немає (аудит P0.2/P0.3); заплановані завдання все ще
  `-ExecutionPolicy Bypass`.
- Підписаний (GPG) git tag — теги анотовані, але не підписані.
- Зібраний окремий release artifact (архів дистрибутиву з контрольною
  сумою) — тепер існує: workflow `.github/workflows/release-artifact.yml`
  на push тега `v*` збирає через `ci/New-BRAVOReleaseArtifact.ps1`
  `BRAVO-Toolkit-X.Y.Z.zip`, `.zip.sha256` і `release-manifest.json` та
  прикріплює їх до DRAFT Release лише після integrity-маніфестів,
  `BRAVO_RUNTIME_GUARD.ps1` і повного `BRAVO_SELF_TEST.ps1`, який проходить
  двічі (OD-36): на checkout того самого коміта (потрібен `.git`) і в
  розпакованому комплекті без `.git` (розкладка оператора) (деталі —
  `BRAVO_SETUP.md`). Архів і маніфест не підписані (див. пункт вище).
- Перевірка update installation / rollback на реальному сервері перед
  stable- і hotfix-релізом формалізована як ручний крок T2 у
  `RELEASE_POLICY.md` §9.5 (розділ 1 цього чек-листа); інструмент її не
  перевіряє. Clean installation як окремий обов'язковий крок не
  формалізована; `BRAVO_SETUP.ps1 -ValidateOnly` і `BRAVO_DRY_RUN.ps1` дають
  часткову впевненість, але не замінюють реальний прогін.
- Restore drill (`BRAVO_RESTORE_TEST.ps1`, аудит AUD-004/P0.4) — існує
  (розділ 6.1 README.md) і з 5.3.0 входить до типового набору завдань
  `BRAVO_TASKS_INSTALL.ps1` (`BRAVO_RESTORE_VERIFY`, щотижня), але не
  запускається автоматично при релізі.

## 3. Після релізу

- [ ] `git push origin master` і `git push origin vX.Y.Z` виконано.
- [ ] PR (`developer` → `master`), якщо використовувався, злито; гілка
      `developer` не залишилась позаду `master` без причини.
- [ ] Якщо релізу передували security-релевантні зміни — `SECURITY.md`
      відповідає новому стану (розділи 3–7).
