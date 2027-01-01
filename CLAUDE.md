# Token Meter

A native macOS app in SwiftUI that shows how many tokens the coding agents on
this Mac use, what that would cost at API prices, and where it goes. It reads
each agent's files (read only, never written) into its own SQLite database
(system `SQLite3`, no SwiftData). Two agents have a reader: Claude Code
(`~/.claude/projects`, `~/.config/claude/projects` and the folders of
`CLAUDE_CONFIG_DIR`) and Codex (the folders of `CODEX_HOME`, or `~/.codex`, each
with `sessions` and `archived_sessions`, compressed journals included). Other
agents come one by one. The app goes on the
network for two things, each once a day, each a bare request with fixed headers
and nothing about the person: the price table from models.dev (LiteLLM if that
fails), turned off by the `prices.autoUpdate` preference, and `version.json` on
GitHub, turned off by `updates.autoCheck`. Tests, snapshots and the self-test never do. The app speaks English and French.

This repository is public. Nothing personal goes in: no name (except the exact
name of the GitHub account, `ReleaseSource.account`), no e-mail address, no home folder other than `/Users/demo`, no real project names.
`tools/traces.py` checks it (see below).

## Layout

- `Sources/TokenMeter/` the app. `App.swift` has the window, menus, and the database location (`~/Library/Application Support/Token Meter/TokenMeter.sqlite`).
- `Sources/TokenMeterKit/` rules and data logic with no SwiftUI. Tests in `Tests/TokenMeterKitTests/`.
- `Sources/TokenMeterUI/` drawing shared by the app and the widget: the map's palette (`HeatmapPalette`), the color helpers, the widget's face (`WidgetCard`), and the marks both draw (`SharedMarks.swift`: share bar, map legend).
- `Sources/TokenMeterWidget/` the three desktop widgets (WidgetKit): Heatmap, Projects, Day by Day, one question and one large figure each. They read one file and nothing else: `WidgetSnapshot.sharedFile`, written by `WidgetFeed.swift` in `Application Support/Token Meter/Widget/`. `Bundle/` has its Info.plist and its sandbox, which opens that folder only: change both paths together. `build.sh` packs it in `Contents/PlugIns/`; a lot's copy keeps it beside the app, so the widget gallery never shows two.
- `Sources/TokenMeter/Background.swift` the life without a window (closing it does not quit; the pages are then computed every 5 minutes, for the widget), the login switch, and `LoginRelay` (`--login`). `Sources/TokenMeterKit/LoginAgent.swift` the file in `~/Library/LaunchAgents` that opens the app at login. Not `SMAppService`: without a certificate, macOS refuses to start the next version (`docs/REGLES.md`).
- `Package.swift` a Swift package. There is no Xcode project.
- `build.sh` builds, signs ad hoc (never with a certificate), and installs `~/Applications/Token Meter.app` (program `Contents/MacOS/TokenMeter`, bundle id `org.tokenmeter.app`). It strips the debug map so the program keeps no build folder. Both signatures name the app by its identifier (`-r`), so macOS sees the next version as the same app.
- `Bundle/token-meter` the command people type after `brew install`: it copies the app into `~/Applications` when the version or the build changed, quits and reopens it; `token-meter uninstall` removes it and its login file, and asks before the data. Plain `sh`, in French or English like the Mac. It finds everything from `$HOME` and the running app by its path, never by its name. An app of the same name with another identifier is left alone. Its tests are `InstallCommandTests.swift`. Never run it with your own `$HOME`: it would replace or remove the app in use.
- `tools/package.py` the Homebrew package and its formula. A formula with a ready-made bottle, not a cask (macOS refuses an uncertified app from a cask). The app travels as `libexec/Token Meter`, without `.app`, or macOS would show it twice. The archives name no owner.
- `Icon/AppIcon.icon` the app icon, an Icon Composer file (JSON plus SVG layers). A coin with a small chart, on raspberry. `build.sh` compiles it with `tools/make_icon.sh`; `tools/icon_review.sh` renders every look into one PNG.
- `docs/` `BRIEF.md` the why, `REGLES.md` the counting rules, prices, periods and what is left out, `GLOSSARY.md` one name per thing in French and English, `LANGUES.md` how to add a text in both languages and rename a word.
- `Localization/Localizable.xcstrings` every text of the app, English (the keys) and French, in Apple's format. `build.sh` compiles it into `en.lproj` and `fr.lproj`. `tools/strings.py` keeps it in step with the code. `Localization/not-text.txt` lists the literals that look like words but are never shown.
- `Sources/TokenMeterKit/Lang.swift` the language (words) and the region (numbers, dates, first day of the week) every text is written with. `Formats.swift` writes every number and date with Apple's formats.
- `Sources/TokenMeterKit/Contract.swift` the types every part shares. The rules behind them are in `docs/REGLES.md`; change both together.
- `Sources/TokenMeterKit/AgentReader.swift` the interface every agent's reader follows (where it looks, the form of its files, how it reads them, its precision, what it did not understand), and `GrowingLog`, the shared reading of journals that only grow. One file per reader: `ClaudeCodeReader.swift`, `CodexReader.swift` (with `Zstd.swift` and `Sources/CZstd/`, the Zstandard decoder shipped with the app, its source and checksums in its README), and `TestAgentReader.swift`, a fake agent for tests only. Each reader has a `readerVersion`: raise it when the reader changes what it understands, and the journals read by an older version are read again on their own. `LogEngine` runs the readers; it never knows a file format. `Database.swift` says what every table keeps.
- `Sources/TokenMeterKit/Backups.swift` the daily backups (seven kept, in `Backups/` next to the database) and the repair of a damaged or lost database. `CompteurImport.swift` imports the history of Compteur, the app this one comes from. A change of database format is a new step in the `migrations` list of `Database.swift`, with its test.
- `Sources/TokenMeterKit/FormatWatch.swift` the banner "an agent changed the format of its logs" and its thresholds. `AgentReport.swift` the Agents page, the shares, and the filter by agent (`UsageReport.only`, done in memory; the widget always shows every agent). `DataControl.swift` restoring, erasing, chosen folders, the numbers of discreet mode, and `TestSafety`, which refuses in any test run to touch a database outside a temporary folder.
- `Sources/TokenMeterKit/ModelCatalog.swift` the provider of a model from its id, the groups of the Models page, and the order the models were first seen, which gives each its color. `Sources/TokenMeter/UI/UsagePalette.swift` the colors of the agents and the models: one per model, the same on every page. `Sources/TokenMeter/SampleUsage.swift` made-up figures for the snapshots only (five agents, fifteen models: the `palette-*` pictures).
- `Sources/TokenMeterKit/ReleaseChecker.swift` a new version (P-031): the address and the command (`ReleaseSource`, the only place in the code with the GitHub account's name; the two notices hold it too), `version.json`, the daily check, the ignored version. `Sources/TokenMeter/Updates.swift` its banner, `Clipboard` (a test run has its own, never the person's), and `CopyButton`. Test runs use the made-up account `example`, never the real one.
- `version.json`, in the `homebrew-apps` repository, written by the release script. `Fixtures/release/version.json` is the model:
  `{"version": "1.1", "date": "2027-01-15", "summary": {"en": "One sentence.", "fr": "Une phrase."}}`.
  `version` is digits and dots, the same as `CFBundleShortVersionString` in `Info.plist.in`; `date` is `yyyy-MM-dd`; each sentence is at most 240 characters (a longer one is dropped), `en` is required. Unknown keys are ignored. A file without a valid version, date or `en` sentence is refused and nothing new shows.
- `Sources/TokenMeterKit/ProblemReport.swift` the text of Help > Report a Problem (P-035): `Problem` (a failure, kept with its kind and code only), `PersonalTraces` (takes paths and names out), `CrashSummary` (what is taken from the crash reports macOS keeps). `Sources/TokenMeter/ReportProblem.swift` its sheet. A new action that can fail goes through `AppModel.noting`, a new failure of the engine through `note`. Never put `localizedDescription` in a report: it names files.
- `Sources/TokenMeterKit/AmountOrigin.swift` « Where Does This Number Come From? » (P-025): `AmountScope` (which amount), `AmountOrigin` (its responses, prices, duplicates), `Cents` (lists that add up to the cent), `OriginText` (its words). `Sources/TokenMeter/Usage/Amount.swift` the clickable amount and `Usage/OriginSheet.swift` the panel. Every dollar amount on a page is an `Amount(text, scope)`, never a plain `Text`, and every chart of dollars has `.explainsBars`. The sheets of the main window go through `AppModel.sheet`, one at a time.
- `Sources/TokenMeter/Usage/AgentsView.swift` the Agents page, `Usage/DetailCards.swift` the cards by agent and the filter's menu (`AgentFilter`). `Sources/TokenMeter/Settings/` one file per Settings tab, and `SettingsActions.swift` for what they do.
- `Sources/TokenMeterKit/FirstLaunch.swift` the agents found before any reading and the ones it cannot read, each with its reason (`UnreadableAgent`). `Sources/TokenMeter/Welcome.swift` the sheet of the first launch (shown once, `welcome.seen`), `NoAgentView.swift` the screen of a Mac without any log, in the place of every page, `About.swift` the About window with the licenses and credits. To read one more agent, take it out of `UnreadableAgent`.
- `Sources/TokenMeter/Usage/Cards.swift` what every page is made of: `PageHeader` (the page's one large figure), `FigureBlock` (a figure in three ranks), `SectionHeader`, `Card`, `ShareStrip`.
- `Sources/TokenMeter/UI/DetailPane.swift` the detail of a chosen row, beside the list or in its place: use it for every list with a detail, never `.inspector` (it stops the app in a narrow window).
- `Sources/TokenMeter/SelfTest.swift` and `SelfTest+Settings.swift`, `SelfTest+Agents.swift`, `SelfTest+Updates.swift` (new version, problem report), `SelfTest+Origin.swift` (clicks the amounts of every page; `APP_SELFTEST_ORIGIN_ONLY=1 tools/selftest.sh` runs it alone), `SelfTest+Speed.swift` (speed of the first and next reading, at every run). `TestWindows.swift` keeps the windows of a test run invisible.
- Prices: `Pricing.swift` (dated prices, our rules on top), `PriceSources.swift`, `PriceUpdater.swift` (the daily update, which refuses an abnormal table), `BundledPrices.swift` (the table shipped with the app, made by `tools/make-prices.py`, never edited by hand). `tools/official-prices.py` and `tools/prices/official.json` hold the prices read on the publishers' own pages, each with its address and date. Prices live in files in `Prices/`, next to the database, and the database stores no cost.
- `Fixtures/<agent>/` fake logs of each agent, same format as the real ones, with their totals in `reference.json`, computed outside the app. `Fixtures/claude/projects/` is made by `tools/make-fixtures.py` (fixed seed) and `tools/reference.py`; `Fixtures/claude/README.md` lists every special case. `Fixtures/codex/` is made by `tools/make-codex-fixtures.py`, with ccusage's output to compare. `Fixtures/both/reference.json` holds the totals of the two agents together and of each one, made by `tools/reference-both.py`. `Fixtures/test-agent/` is made by `tools/make-test-agent.py`, `Fixtures/compteur/` (a fake Compteur database) by `tools/make-compteur-fixture.py`, `Fixtures/prices/` (recorded price tables) by `tools/make-price-fixtures.py`.
- `README.md` and `README.fr.md` the notice people read before installing, the same in both languages: change both together, and every time an agent, a command or a download changes. Their picture (`docs/images/overview-<en|fr>.png`) is the Overview of `tools/snap.sh`, cut to the page (the sidebar comes out blank without the Screen Recording permission) and converted to sRGB, so it does not name the screen it was taken on.
- `LICENSE` MIT. `CREDITS.md` the projects Token Meter builds on; add one there when you take its rules or its test files.

## Build and check

- Build and install: `./build.sh`. Add `--open` to restart the app with the new build. The build shows warnings; fix them.
- Unit tests: `tools/test.sh` (extra arguments go to `swift test`, e.g. `tools/test.sh --filter Pricing`). They open no window and never use the network. Each test names its language and region (`Langs.fr`, `Langs.enUS`, `Langs.enFR`), never the Mac's.
- Words: `python3 tools/strings.py check` prints `STRINGS PASS` when every text of the code is in the catalog with its French, with the same holes, without a dash, and no text is written in the code. `docs/LANGUES.md` says how to add one.
- Self-test (the app's real functions on a /tmp store): `tools/selftest.sh`. Exit 0 when every check passes. It runs `strings.py check`, then the app in French (fr, fr_FR), then again in English with a French region (en, en_FR). Add a check for every story with logic in `SelfTest.swift`.
- `tools/selftest-login.sh` starts the app as at login (`--fond`): no window, the widget's file written, and a window when the app is opened again. The self-test cannot see it. Run it after any change to the launch or the windows.
- `tools/selftest-first.sh` the first launch, which the self-test cannot see (about a minute, five runs at once; name one to run it alone): `empty` (no log, then the first one appears), `logs` and `codex` (the welcome, About), `keys` (Tab alone), `voice` (what VoiceOver reads: no figure without its unit; `APP_VOICE=1` prints it all). In the other test runs the welcome stays away unless `APP_WELCOME=1`.
- `tools/selftest-window.sh` (`ROUNDS=3`) repeats only the window checks. The test scripts answer the "reopen windows?" alert left by a crash with `tools/skip-reopen.sh`, which needs the Accessibility permission.
- Speed: `tools/speed.sh [--mb N] [--real]` reads 4 GB of fake logs, or the real ones (never written). At rest: `tools/measure-rest.py start|read|stop` writes the app's memory and processor every minute for 24 hours, without a window.
- After every UI change, take snapshots with sample data and look at them: `tools/snap.sh`.
  It writes `/tmp/TokenMeter-shots/<locale>/<page>-light.png` and `-dark.png` for every sidebar page, and `settings-<tab>-light.png` and `-dark.png` for every Settings tab, in `fr_FR` and `en_US` (and Overview and Activity in `en_FR`). Then it reads the text of every picture back (`tools/read-shots.swift`, Vision): it lists the lines cut by "…" and, with `strings.py shown`, the texts left the same in both languages. The languages run at the same time, each on its own store. It ends in failure even when all is well, because of known false alarms: the buttons whose own title ends with "…" ("Choose Folder…", "Set Price…", "Erase All Data…") are listed as cut, and "Codex" is sometimes misread ("Codey", "Coday"). Read the list: any other line is real. `APP_SNAPSHOT_PAGES=all,settings tools/snap.sh` limits the pages, `APP_SNAPSHOT_LOCALES=fr_FR` the languages. `accueil` is the welcome, the Mac without agents and About; `contraste` is every page, sheet and Settings tab with Increase Contrast (`-contraste-`; the cells of a table keep the Mac's own setting, so their grays are paler there than in reality). Pages are also taken in discreet mode (`-discret-`), with one agent, and in a narrow window, and so are the price sheet and the erase confirmation.
  Without the Screen Recording permission for the terminal, snap.sh falls back to drawing the window itself: the sidebar and glass come out blank (empty in light, a white block in dark). Judge the sidebar in the real app then, not in those pictures.
  For a panel, sheet, or popover, add a capture to `Snapshot.swift` like the Settings loop.
- Snapshots and the self-test read the fake logs (`APP_LOGS=Fixtures/claude/projects` and `APP_CODEX_HOME=Fixtures/codex/home`; leave `APP_CODEX_HOME=` empty for a single agent), with today set to 2026-12-01 (`APP_TODAY`) in Paris time, so pictures do not change from day to day. The problem report reads a made-up crash (`APP_CRASHES=Fixtures/crash`), never this Mac's own. They refuse to run without `APP_STORE` in /tmp. They never take the focus and never show a window: with `APP_STORE`, every window is transparent, behind the others, and lets clicks through, because someone works on this Mac meanwhile. The scripts refuse an app built before that. Never launch the app without `APP_STORE` in a test, and never point it at `Fixtures/` by hand: the self-test writes in the logs, so the scripts copy them first. `APP_SHOW_WINDOWS=1` shows the windows, only when the person asks to see them. They choose the language with `APP_LANGUAGE=en APP_REGION=en_FR` (read only with `APP_STORE`): `-AppleLanguages` on the command line keeps SwiftUI from opening the window.
- A test store keeps its own backups in `/tmp/Backups/`. Delete them with it: otherwise the next run restores the old store instead of starting from nothing.
- Never test against the real database in `~/Library/Application Support/Token Meter/`, and never write anything in an agent's folder (`~/.claude`…). Reading the real logs is allowed for speed measurements and for comparing totals with another tool, into a /tmp store, and without printing what the conversations say (`TOKENMETER_BENCH=1`, `TOKENMETER_REAL_STORE=/tmp/….sqlite`). `TOKENMETER_REAL_COPY=/tmp/….sqlite` opens a copy of an existing database with every reader.
- Then check the grid: `tools/grid-lint.sh` and `swift tools/check-layout.swift /tmp/TokenMeter-shots/*/*-layout.json`. Both print PASS.
- Personal traces: `python3 tools/traces.py` searches every file of the repo, file names, the git history, and the built app byte by byte (the program included). Exit 0 and `TRACES PASS` when there is none. The list of forbidden words is itself personal, so it stays outside this repo: `$TRACES_FILE`, by default `../Compteur/docs/traces-interdites.txt`. Run it before every commit that adds text, and on every app you build to share.
- A version to share: `tools/release.sh <version> "<English>" "<French>"` (about seven minutes). It checks the number, the commits and their address, the traces, the tests, makes the app, the package, the formula and `version.json`, shows what would be published, and stops: it sends nothing. First fill `ReleaseSource.account`, write the version in `Info.plist.in`, set GitHub's anonymous address with `git config --local user.email`, and commit on `main`. Every commit of the history must carry that address. `--rehearsal` does without these, into `/private/tmp/TokenMeter-releases`. Publish only when the person has said yes, in the session. `tools/test-release.sh` (under a minute) checks everything it must refuse: run it after any change to `release.sh`, `package.py` or `traces.py`.
- A change is done when the build has no errors, the tests, `strings.py check` and the grid checks pass, you looked at the light and dark snapshots in both languages, and `tools/traces.py` passes.

## Lots: two tickets at once

Work is cut into tickets, one per session, and two tickets may run side by side. Each one works in its own copy and its own lot, so they never share a folder, a build, a database, or a snapshot folder:

1. From `token-meter/`: `git worktree add ../token-meter-02 -b ticket-02`, then work in `../token-meter-02`.
2. Prefix every script with the lot: `LOT=02 tools/test.sh`, `LOT=02 ./build.sh`, `LOT=02 tools/snap.sh`, `LOT=02 tools/selftest.sh`, `LOT=02 python3 tools/traces.py` (it then checks the lot's app).
3. Each lot gets its own build folder (`~/Library/Developer/TokenMeter/build-02`, `test-build-02`), its own app copy (`~/Library/Developer/TokenMeter/lots/02/Token Meter.app`), its own test stores (`/tmp/TokenMeter-02-*.store`) and its own snapshots (`/tmp/TokenMeter-02-shots`).
4. Never `--open` with a LOT: only the main copy, built from `token-meter/` after the work is merged, is the app people open.
5. At the end: merge what the other ticket already put on the main branch, run every test again, merge your branch, remove your worktree.

## Design rules

- Use Apple's controls and system styles. Only the accent color is custom: `UI/Theme.swift` (`ThemeStore.defaultID`). People change it, and light or dark mode, in Settings > Appearance.
- Views use `.tint`, `Palette.accent`, `Palette.accentText` (accent-colored text), and `Palette.onAccent` (text on an accent fill). Never hard-code colors, radii, or durations in views.
- Compare accents: add `APP_ACCENT=<id>` to the snapshot command.
- One large figure per page, and it is the total of the drawing beside it, over the same period. Everything else stays, smaller and quieter. `docs/REGLES.md`, « La hiérarchie d'une page »; `PageFigureTests` checks it.
- Spacing comes from `Space` in `UI/Grid.swift`, on a 4 pt grid. Mark custom pages and cards with `.gridArea` and `.gridProbe`.
- Windows open calm: `.noInitialFocus()` on every window and sheet (no focus ring or selected text on open), `.fitsContent()` on sheets and Settings tabs (no scroll bar with nothing to scroll). System scroll bars. Both in `UI/WindowBehavior.swift`.
- Settings: one tab per topic in `SettingsView.swift`, one grouped Form per tab. Add a case to `SettingsTab` for a new tab.
- Window chrome (title bar, toolbar, sidebar, menus, sheets) stays system. Buttons use system styles, like `.borderedProminent`.
- Increase Contrast: a view that draws its own color reads `@Environment(\.colorSchemeContrast)` and picks the value itself (`HeatmapPalette.fill(level:contrast:)`). A dynamic `NSColor` may resolve without it.
- Colors: `.primary`, `.secondary`, `.tint`, and system colors. Never fixed grays or white for text.
- Every action has a menu bar item and a keyboard shortcut.
- Every text people read goes through the catalog, in English and French, as a whole sentence with holes (`docs/LANGUES.md`). Every number and date goes through `Formats`. English titles, buttons and menus in Title Case; French with one capital.
- `Label` for icon and text pairs. SF Symbols for icons.
- `ContentUnavailableView` for empty states.
- Liquid Glass belongs to floating controls only, never to content.

## Skills

The bama plugin has a skill for each step: `mac-design` (design rules),
`design-system` (accent and tokens), `layout-grid`, `ux-design`,
`swift-swiftui`, `os-integrations`, `performance`, `build-and-verify`,
`test-mac-app`, `app-icon`, `user-stories`, and `improve-loop`. Use them.

## Git

- This repo signs its commits as "Token Meter" with the anonymous address GitHub gives to the account, set with `git config --local` in this repo only. Never use a personal identity here.
- Commit after each working change, with a message that says what the user can now do.
