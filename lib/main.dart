import 'package:material_ui/material_ui.dart';

import 'data/image_store.dart';
import 'data/models.dart';
import 'data/repository.dart';
import 'desktop/desktop_shell.dart';
import 'search/search_index.dart';
import 'settings/settings_controller.dart';
import 'settings/settings_store.dart';
import 'ui/home_view.dart';
import 'ui/settings_page.dart';
import 'ui/theme.dart';
import 'ui/widgets.dart' show StoredImage;

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  final store = SettingsStore();
  final settings = await store.load();
  final shell = isDesktop ? DesktopShell.instance : null;
  await shell?.init(
    startHidden: args.contains(DesktopShell.startHiddenArg),
    hotKey: settings.hotKey,
    hideOnBlur: settings.hideOnBlur,
    backdrop: Backdrop.fromName(settings.backdrop),
    opacity: settings.backgroundOpacity,
  );
  runApp(TomeApp(shell: shell, store: store, settings: settings));
}

class TomeApp extends StatefulWidget {
  const TomeApp({super.key, this.shell, required this.store, required this.settings});
  final DesktopShell? shell;
  final SettingsStore store;
  final AppSettings settings;

  @override
  State<TomeApp> createState() => _TomeAppState();
}

class _TomeAppState extends State<TomeApp> {
  final _repo = DataRepository();
  final _homeKey = GlobalKey<TomeHomeState>();
  final _messenger = GlobalKey<ScaffoldMessengerState>();
  final _navigator = GlobalKey<NavigatorState>();
  late final SettingsController _settings;

  GameData? _data;
  SearchIndex? _index;
  Object? _error;
  bool _settingsOpen = false;

  @override
  void initState() {
    super.initState();
    _settings = SettingsController(
      store: widget.store,
      repository: _repo,
      initial: widget.settings,
      shell: widget.shell,
      onDataUpdated: () => _load(afterUpdate: true),
    );
    // Rebuild the footer when the shortcut changes.
    _settings.addListener(_onSettingsChanged);
    widget.shell
      ?..onShown = (() => _homeKey.currentState?.resume())
      ..onHiding = (() => _homeKey.currentState?.saveState())
      ..onOpenSettings = _openSettings;
    // Redrawn art replaced on disk: drop the old copy from memory, so the
    // new one shows the next time the image is built.
    ImageStore.instance.onReplaced = (urls) {
      for (final url in urls) {
        PaintingBinding.instance.imageCache.evict(StoredImage(url));
      }
    };
    _load();
  }

  @override
  void dispose() {
    _settings.removeListener(_onSettingsChanged);
    _settings.dispose();
    super.dispose();
  }

  void _onSettingsChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _openSettings() async {
    final nav = _navigator.currentState;
    if (nav == null || _settingsOpen) return;
    _settingsOpen = true;
    await nav.push(MaterialPageRoute<void>(
      builder: (_) => SettingsPage(controller: _settings),
    ));
    _settingsOpen = false;
    _homeKey.currentState?.resume();
  }

  Future<void> _load({bool afterUpdate = false}) async {
    try {
      final data = await _repo.load();
      final index = SearchIndex.fromGameData(data);
      if (!mounted) return;
      setState(() {
        _data = data;
        _index = index;
        _error = null;
      });
      // Keep every image on disk, so the next start (and offline use) never
      // waits on the CDN. After a data update (new patch, letter patch or
      // data fix) saved images are also checked for redrawn art.
      ImageStore.instance.refresh(data.imageUrls, dataChanged: afterUpdate);
      if (afterUpdate) {
        final patch = data.patch;
        _messenger.currentState?.showSnackBar(SnackBar(
          content: Text(patch == null ? 'Updated to the latest data' : 'Updated to patch $patch data'),
        ));
      } else {
        _checkForUpdates();
      }
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  Future<void> _checkForUpdates() async {
    if (await _repo.checkForUpdates()) await _load(afterUpdate: true);
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    final index = _index;
    final shell = widget.shell;

    Widget home;
    if (_error != null) {
      home = Scaffold(body: Center(child: Text('Could not load game data:\n$_error')));
    } else if (data == null || index == null) {
      home = const Scaffold(body: Center(child: CircularProgressIndicator()));
    } else {
      home = TomeHome(
        key: _homeKey,
        data: data,
        index: index,
        onEscape: shell?.hide,
        onOpenSettings: _openSettings,
        footer: '${data.heroes.length} heroes · ${data.items.length} items'
            '${shell != null ? ' · ${shell.hotKeyLabel} to open' : ''}',
      );
    }

    return MaterialApp(
      title: 'Tome',
      debugShowCheckedModeBanner: false,
      theme: buildTomeTheme(
        translucent: shell?.tintsBackground ?? false,
        backgroundOpacity: _settings.backgroundOpacity,
      ),
      // Apply theme changes at once, so the opacity slider previews live.
      themeAnimationDuration: Duration.zero,
      navigatorKey: _navigator,
      scaffoldMessengerKey: _messenger,
      home: home,
    );
  }
}
