# Tome

Fast, offline Dota 2 reference app: press a global hotkey, type a few letters, get any hero, item or ability. Flutter app, Windows first; Android, macOS, Linux and iOS later from the same code. Not affiliated with Valve.

## Commands

- `flutter analyze` and `flutter test` must pass before committing.
- `flutter run -d windows` to run. After changing `lib/desktop/desktop_shell.dart`, `lib/main.dart` or anything in `windows/runner/`, quit Tome from the tray and run again: hot restart keeps the old native window, tray icon and hotkey.
- Only one copy runs at a time (mutex in `windows/runner/main.cpp`). Quit the running Tome from the tray before `flutter run`, or the new build exits immediately.
- A Windows build takes about 100 s even for Dart-only changes, so keep one `flutter run` going and hot reload. From a background shell (Git Bash: Windows PowerShell holds piped input back until it ends): `tail -f cmd.txt | flutter run -d windows > run.log 2>&1`, then `echo r >> cmd.txt` (hot reload, about 0.1 s) or `echo R >> cmd.txt` (hot restart: reloads data and assets).
- `build\windows\x64\runner\Debug\tome.exe --hidden` starts it in the tray only (this is how the login entry starts it).
- Installer: `powershell -ExecutionPolicy Bypass -File installer\build.ps1` makes the release build and `installer\Output\Tome-Setup-<version>.exe` (needs Inno Setup 6: `winget install JRSoftware.InnoSetup`). Bump `version:` in `pubspec.yaml` and `appVersion` together first; the script refuses if they differ. Never change `AppId` in `installer\tome.iss`.

## Layout

| Path | What it does |
| --- | --- |
| `lib/main.dart` | Loads settings, starts the desktop shell, loads data, opens Settings |
| `lib/data/models.dart` | Parses dotaconstants JSON (heroes, items, abilities, hero_abilities, plus optional patch and aghs_desc). Aghanim's upgrades attach to the ability they name; the few that match none show on the hero page. Pure Dart |
| `lib/data/repository.dart` | Bundled data in `assets/data/`, downloaded updates in the app support folder, daily update check |
| `lib/data/hero_feed.dart` | Level 1 health, mana, regen, armor, role levels (1-3), complexity (1-3) and release order (`order_id`, the #111 next to the name on dota2.com) from Valve's public datafeed. `HeroData.statsAt(level)` builds the hero page's level slider on these (+20 health, +0.1 regen per Strength; +12 mana, +0.05 regen per Intelligence; +1/6 armor, +1 attack speed per Agility; damage +1 per primary point, or +0.45 per point of each for Universal), checked in `test/hero_stats_test.dart`. If Valve changes these, that test fails (`dota2.com/datafeed/herodata`, one request per hero), saved as `hero_stats.json`. Fetched after a data update (or while the saved copy is missing or older than the data); a bundled copy stands in until then. Tested in `test/hero_stats_test.dart` |
| `lib/data/image_store.dart` | Disk cache for CDN images (`images/` in the app support folder). `refresh()` downloads missing ones after each data load, and re-checks saved ones with If-Modified-Since (file mtime = CDN Last-Modified; the CDN ignores ETags) after a data update or every 30 days. Empty file = CDN 404. Tested in `test/image_store_test.dart` |
| `lib/voice/` | Hero voice lines. `vpk.dart` reads Valve's VPK v2 archives and the audio inside a `.vsnd_c` (version 5: the original MP3/WAV; versions 1-4, e.g. Marci and Io: bare 16-bit PCM, wrapped in a WAV header, rate = samples / duration from the DATA block); `voice_import.dart` finds Dota 2 via Steam's library list and copies each hero's `spawn`, `cast` and `ability_*` lines from every voice set (main, arcanas, personas, forms; mixed, as the user chose; not the duplicate `auto_` sets; heroes who don't speak, Marci, Phoenix and Io, get all their vocal sounds as `sounds`, played for both hero and ability clicks) to `voice/` in the app support folder with an `index.json` (version 2: ability categories are `ability_<name>`, so Broodmother's Spawn Spiderlings doesn't mix with `spawn`); `voice_lines.dart` matches ability names ("berserk") to abilities (exact, prefix, inside the name, abbreviation) and numbered ones ("pangolin_ability1") to slots; `voice_player.dart` plays them with flutter_soloud (FFI; audioplayers' Windows plugin crashed the app by messaging Flutter from a background thread). Clicking a hero plays a `spawn` line; an ability its own lines, else the hero's `cast` lines. Tested in `test/voice_test.dart` |
| `lib/search/search_index.dart` | In-memory typo-tolerant search with community aliases (`itemAliases`). A query naming a mechanic ("stun", "lion stun", "silence item", "stun heroes") lists everything with it instead. Pure Dart, tested in `test/widget_test.dart` and `test/mechanics_test.dart` |
| `lib/data/mechanics.dart` | Mechanics (stun, silence, dispels, pierces debuff immunity...) and the words that name them. The data has fields only for pierce, dispellable, damage type and behaviour; the rest comes from regexes over descriptions and stat names, tuned against the real data ("disabling it" is a stun, "stunned units" isn't). After a big patch, spot-check a few. Ability and item pages show them as tags that search when clicked |
| `lib/ui/` | Theme, home (search list + detail pane), detail views, settings page. `compare_view.dart`: two heroes side by side at the level slider's level, better value in green (`EntryKind.compare`, key `a\|b`; opened by "axe vs sven" in search or Compare on a hero page) |
| `lib/settings/` | `settings.json` store and the controller the settings page uses |
| `lib/desktop/desktop_shell.dart` | Everything desktop: frameless popup window, tray icon and menu, global hotkey, start with Windows. The only file that touches window/tray/hotkey packages |
| `windows/runner/` | Single-instance mutex; `--hidden` skips the first show; no minimize/maximize/close button styles (Windows drew dead ones under Mica); always-dark frame |
| `installer/` | Inno Setup script (per-user install, no admin; uninstall removes the login entry, keeps settings and cached images) and `build.ps1` |

## Conventions and gotchas

- Flutter 3.50: import `package:material_ui/material_ui.dart`, not `package:flutter/material.dart`.
- window_manager 0.7 and tray_manager 0.9 use the native API (built on nativeapi). Do not import their `legacy.dart`; it is deprecated and will be removed. Native objects (TrayIcon, Menu, MenuItem) must stay referenced or they disappear.
- Track window visibility with `DesktopShell._visible`, not `window.isVisible`: the native answer can be stale while the window is losing focus, which broke click-away hiding before.
- The global hotkey uses one fixed identifier (`tome-toggle`), so registering a new one replaces the old. Default: Ctrl+Shift+Space. If registration fails, keep the old one working and tell the user.
- Game data comes from github.com/odota/dotaconstants (`build/*.json`), except `hero_stats.json` (see `hero_feed.dart`): dotaconstants' health is the base before Strength and its roles have no levels. To refresh the bundled copy, run `fetchHeroStats` over the ids in `assets/data/heroes.json`. `patch.json` gives the patch number shown in the app; it lists major patches only, so updates are triggered by any change in the data, not by the patch number (letter patches and data fixes change the data too). Hero facets are all marked deprecated in the current data, so they are not shown.
- Ground rule: Tome never reads the running Dota 2 client, its memory or live match data (Valve bans for that). Game data is public data only. One exception, agreed with the user: the voice line import (Settings → Voice lines, only when the user presses Import) reads sound files from the installed game's `pak01_*.vpk` archives, copies them into Tome's own folder, and stops. Nothing else may read the game folder, and nothing may start the import automatically. A one-time prompt (`VoiceImportPrompt`, shown once when Dota 2's archive exists and nothing is imported; `voicePromptShown` in settings) may offer it; only checking that the archive file exists happens before the user says yes.
- Keep `appVersion` in `lib/app_info.dart` in step with `version:` in `pubspec.yaml`.

## Status and next steps

Done: search, hero/item/ability pages, tray popup with hotkey, reopen where you left off, daily data updates, start with Windows (hidden), single instance, settings (custom hotkey, hide on click-away, data status), Aghanim's Scepter/Shard on hero and ability pages, background choice in Settings → Window (see below), hero voice lines imported from the user's Dota 2 install (Settings → Voice lines), search by mechanic, hero level slider, hero comparison.

Backgrounds (`Backdrop` in `desktop_shell.dart`, chosen in Settings): Mica and Acrylic (Windows 11 22H2+) are window effects, and the theme paints the page as a translucent tint over them (`DesktopShell.tintsBackground`). Clear fades the whole window with `window.opacity` instead: on Windows 11 a see-through Flutter view with no Mica/Acrylic under it shows black, not what's behind (tried transparent accent, `DWMSBT_NONE` and empty blur-behind; none work). The same slider sets the tint or the window opacity. The runner forces a dark frame so Mica and Acrylic are dark.

Next:
1. Release build and installer: done with Inno Setup (see Commands); not code-signed, so Windows SmartScreen warns on first run.
2. Content depth: patch history, talents in the level slider.
3. Android: phone layout (home view already switches to a list + pushed detail pages under 720 px wide).
