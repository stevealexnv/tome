import 'package:material_ui/material_ui.dart';

import 'data/models.dart';
import 'data/repository.dart';
import 'desktop/desktop_shell.dart';
import 'search/search_index.dart';
import 'ui/home_view.dart';
import 'ui/theme.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  final shell = isDesktop ? DesktopShell.instance : null;
  await shell?.init(startHidden: args.contains(DesktopShell.startHiddenArg));
  runApp(TomeApp(shell: shell));
}

class TomeApp extends StatefulWidget {
  const TomeApp({super.key, this.shell});
  final DesktopShell? shell;

  @override
  State<TomeApp> createState() => _TomeAppState();
}

class _TomeAppState extends State<TomeApp> {
  final _repo = DataRepository();
  final _homeKey = GlobalKey<TomeHomeState>();
  final _messenger = GlobalKey<ScaffoldMessengerState>();

  GameData? _data;
  SearchIndex? _index;
  Object? _error;

  @override
  void initState() {
    super.initState();
    widget.shell
      ?..onShown = (() => _homeKey.currentState?.resume())
      ..onHiding = (() => _homeKey.currentState?.saveState());
    _load();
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
      if (afterUpdate) {
        _messenger.currentState?.showSnackBar(
          const SnackBar(content: Text('Updated to the latest patch data')),
        );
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
        footer: '${data.heroes.length} heroes · ${data.items.length} items'
            '${shell != null ? ' · ${DesktopShell.hotKeyLabel} to open' : ''}',
      );
    }

    return MaterialApp(
      title: 'Tome',
      debugShowCheckedModeBanner: false,
      theme: buildTomeTheme(),
      scaffoldMessengerKey: _messenger,
      home: home,
    );
  }
}
