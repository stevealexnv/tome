# Tome

A fast Dota 2 reference for Windows. Press a shortcut from anywhere, even over the game in windowed or borderless mode, type a few letters, and get any hero, item or ability. Not affiliated with Valve.

## Install

Download **Tome-Setup-&lt;version&gt;.exe** from [Releases](../../releases/latest) and run it. It installs for your user only (no admin), and a newer installer updates it and keeps your settings. Tome tells you in Settings → About when a newer version is out.

The installer isn't code-signed, so Windows SmartScreen may say it doesn't recognise the app the first time. Choose **More info**, then **Run anyway**.

## Use

- **Ctrl+Shift+Space** opens or hides Tome (change it in Settings). It lives in the tray; right-click the tray icon to quit.
- Type to search, with typos and nicknames ("bkb", "aghs", "am blink"). **↑/↓** move through results; **Esc** goes back, then clears, then hides.
- Search by mechanic: "stun", "silence item", "lion stun", "pierces debuff immunity".
- Compare two heroes: "axe vs sven", or Compare on a hero page.
- "pro" or a tournament's name: live pro games and recent results, with drafts and scoreboards.

## What's in it

- **Heroes:** stats at any level with a level slider; talents (as in the game, the other talent of each tier from 27, all eight at 30); Attribute Bonus points; abilities that change stats (on, off, stacks, conditions); items, including neutral artifacts and enchantments with their tiers; roles and complexity.
- **Abilities and items:** full details, Aghanim's Scepter and Shard upgrades, health costs, learned talents shown in the numbers, and what the last five patches changed.
- **Pro matches** from OpenDota: games being played now and recent results by tournament and series.
- **Voice lines** (optional): copied from your own Dota 2 install when you press Import in Settings; clicking a hero or ability plays one.
- **Works offline.** Game data and images are saved on your PC and updated once a day when there's something new.

Tome never reads the running game, its memory or live match data. Game data is public data only. The one exception is the voice line import above: it reads the game's sound archives once, when you ask, and copies the lines into Tome's own folder.

## Data and credits

- Heroes, items, abilities and talents: [dotaconstants](https://github.com/odota/dotaconstants) (MIT license).
- Pro matches: [OpenDota](https://www.opendota.com).
- Hero stats and roles, patch notes and images: Valve's public Dota 2 datafeed.

Dota 2 is a trademark of Valve Corporation. Tome is a fan-made tool and is not affiliated with or endorsed by Valve.

## Build

Flutter 3.50 on Windows.

```
flutter run -d windows
flutter analyze
flutter test
```

Installer (needs [Inno Setup 6](https://jrsoftware.org/isinfo.php)): bump `version:` in `pubspec.yaml` and `appVersion` in `lib/app_info.dart`, then

```
powershell -ExecutionPolicy Bypass -File installer\build.ps1
powershell -ExecutionPolicy Bypass -File installer\publish.ps1
```

`publish.ps1` creates the GitHub Release that Tome's update notice reads. `CLAUDE.md` describes the code in detail.
