import 'package:flutter/foundation.dart';
import 'package:hotkey_manager/hotkey_manager.dart';

import '../data/repository.dart';
import '../desktop/desktop_shell.dart';
import 'settings_store.dart';

/// Connects the settings page to the saved settings, the desktop shell and
/// the game data. Notifies listeners whenever something shown there changes.
class SettingsController extends ChangeNotifier {
  SettingsController({
    required this.store,
    required this.repository,
    required this.initial,
    this.shell,
    this.onDataUpdated,
  }) : _settings = initial {
    shell?.onStartupChanged = notifyListeners;
  }

  final SettingsStore store;
  final DataRepository repository;
  final AppSettings initial;
  final DesktopShell? shell;

  /// Called after "Check now" downloads newer data, so the app can reload.
  final Future<void> Function()? onDataUpdated;

  AppSettings _settings;

  bool get isDesktop => shell != null;

  // Hotkey ------------------------------------------------------------------

  HotKey? get hotKey => shell?.hotKey;
  String? get hotKeyLabel => shell?.hotKeyLabel;

  Future<void> pauseHotKey() async => shell?.pauseHotKey();
  Future<void> resumeHotKey() async => shell?.resumeHotKey();

  /// Null on success, otherwise a message for the user.
  Future<String?> changeHotKey(HotKey next) async {
    final s = shell;
    if (s == null) return 'Global shortcuts are only available on desktop.';
    final error = await s.changeHotKey(next);
    if (error == null) {
      _settings = _settings.copyWith(hotKey: s.hotKey);
      await _save();
    }
    notifyListeners();
    return error;
  }

  Future<void> resetHotKey() async {
    await changeHotKey(DesktopShell.defaultHotKey);
  }

  // Window behaviour --------------------------------------------------------

  bool get hideOnBlur => _settings.hideOnBlur;

  Future<void> setHideOnBlur(bool value) async {
    _settings = _settings.copyWith(hideOnBlur: value);
    shell?.hideOnBlur = value;
    notifyListeners();
    await _save();
  }

  bool get supportsStartWithWindows => shell?.supportsStartWithWindows ?? false;
  bool get startsWithWindows => shell?.startsWithWindows ?? false;

  void setStartsWithWindows(bool value) {
    shell?.setStartsWithWindows(value);
    notifyListeners();
  }

  // Game data ---------------------------------------------------------------

  Future<DataStatus> dataStatus() => repository.status();

  /// Returns true when newer data was downloaded (and the app reloaded).
  Future<bool> checkForUpdatesNow() async {
    final changed = await repository.checkForUpdates(force: true);
    if (changed) await onDataUpdated?.call();
    notifyListeners();
    return changed;
  }

  Future<void> _save() async {
    try {
      await store.save(_settings);
    } catch (e) {
      debugPrint('Tome: could not save settings: $e');
    }
  }

  @override
  void dispose() {
    if (shell?.onStartupChanged == notifyListeners) shell?.onStartupChanged = null;
    super.dispose();
  }
}
