# Tome

Instant, offline search for Dota 2 heroes, items and abilities. Not affiliated with Valve.

## Run

```
flutter pub add window_manager hotkey_manager tray_manager http path_provider
flutter run -d windows
```

- **Ctrl+Shift+Space** opens or hides the popup from anywhere.
- Type to search; **↑/↓** move through results; **Esc** goes back, clears, then hides.
- Closing the window or clicking away hides it to the tray. Right-click the tray icon to quit.

## Layout

| Path | What it does |
| --- | --- |
| `lib/data/models.dart` | Parses dotaconstants JSON into heroes, items, abilities |
| `lib/data/repository.dart` | Loads bundled or downloaded data; checks GitHub for new data once a day |
| `lib/search/search_index.dart` | In-memory, typo-tolerant search with community aliases |
| `lib/ui/` | Theme, search list, detail pages |
| `lib/desktop/desktop_shell.dart` | Tray, global hotkey, frameless popup (the only file using desktop packages) |
| `assets/data/` | Bundled dotaconstants data (fallback when offline) |

Data: [odota/dotaconstants](https://github.com/odota/dotaconstants). Images load from Valve's CDN.
