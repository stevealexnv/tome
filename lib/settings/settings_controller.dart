import 'package:flutter/foundation.dart';
import 'package:hotkey_manager/hotkey_manager.dart';

import '../data/repository.dart';
import '../desktop/desktop_shell.dart';
import '../voice/voice_import.dart' show findDotaArchive;
import '../voice/voice_player.dart';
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
    required this.voice,
    required this.heroKeys,
    this.findDota = findDotaArchive,
  }) : _settings = initial {
    shell?.onStartupChanged = notifyListeners;
    voice
      ..enabled = initial.voiceEnabled
      ..volume = initial.voiceVolume;
  }

  final VoicePlayer voice;

  /// The heroes in the loaded game data (which voice folders to import).
  final Set<String> Function() heroKeys;

  /// Finds the installed Dota 2's archive (replaced in tests).
  final Future<String?> Function() findDota;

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

  /// The chosen backdrop (what the user picked, even if refused).
  Backdrop get backdrop => Backdrop.fromName(_settings.backdrop);

  /// True while a backdrop is in effect, so the opacity slider does something.
  bool get isTranslucent => shell?.backdrop != null;

  /// True when the slider fades the whole window (Clear) rather than the
  /// tint over Mica or Acrylic.
  bool get fadesWindow => shell?.backdrop == Backdrop.clear;

  bool supportsBackdrop(Backdrop b) => shell != null && DesktopShell.supportsBackdrop(b);

  /// Switches the window right away and saves the choice. Returns false
  /// when the system refused it (the window is then solid).
  Future<bool> setBackdrop(Backdrop b) async {
    _settings = _settings.copyWith(backdrop: b.name);
    // Each background has its own opacity: load it before switching, so
    // the window never shows the new background at the old one's opacity.
    shell?.setOpacity(_settings.backgroundOpacity);
    final active = shell?.setBackdrop(b);
    notifyListeners();
    await _save();
    return active == b;
  }

  /// The opacity of the chosen background.
  double get backgroundOpacity => _settings.backgroundOpacity;

  /// What Reset goes back to for the chosen background.
  double get defaultOpacity => AppSettings.defaultOpacityFor(_settings.backdrop);

  /// Sets the chosen background's opacity. Applies right away so the window
  /// previews it while dragging; pass [save] when the drag ends.
  Future<void> setBackgroundOpacity(double value, {bool save = true}) async {
    _settings = _settings.withOpacity(value);
    shell?.setOpacity(_settings.backgroundOpacity);
    notifyListeners();
    if (save) await _save();
  }

  bool get supportsStartWithWindows => shell?.supportsStartWithWindows ?? false;
  bool get startsWithWindows => shell?.startsWithWindows ?? false;

  void setStartsWithWindows(bool value) {
    shell?.setStartsWithWindows(value);
    notifyListeners();
  }

  // Voice lines -------------------------------------------------------------

  VoiceStatus get voiceStatus => voice.status;
  bool get voiceEnabled => _settings.voiceEnabled;
  double get voiceVolume => _settings.voiceVolume;

  /// (done, total) while an import runs, else null.
  (int, int)? get voiceImportProgress => _voiceProgress;
  (int, int)? _voiceProgress;

  Future<void> setVoiceEnabled(bool value) async {
    _settings = _settings.copyWith(voiceEnabled: value);
    voice.enabled = value;
    notifyListeners();
    await _save();
  }

  /// Applies right away; pass [save] when the slider is released.
  Future<void> setVoiceVolume(double value, {bool save = true}) async {
    _settings = _settings.copyWith(voiceVolume: value.clamp(0.0, 1.0));
    voice.volume = _settings.voiceVolume;
    notifyListeners();
    if (save) await _save();
  }

  /// Whether to ask "Import voice lines?" now: on desktop, not asked before,
  /// nothing imported yet, and Dota 2 found (its archive exists; no game
  /// file is opened).
  Future<bool> shouldOfferVoiceImport() async {
    if (!isDesktop || _settings.voicePromptShown) return false;
    await voice.ensureLoaded();
    if (voice.status.imported) return false;
    return await findDota() != null;
  }

  /// Records that the prompt was shown, so it isn't shown again.
  Future<void> markVoicePromptShown() async {
    _settings = _settings.copyWith(voicePromptShown: true);
    await _save();
  }

  /// Imports voice lines from the installed Dota 2 (user-started only).
  /// Returns null on success, or a message for the user.
  Future<String?> importVoiceLines() async {
    if (_voiceProgress != null) return null;
    final heroes = heroKeys();
    if (heroes.isEmpty) return 'The game data is still loading. Try again in a moment.';
    _voiceProgress = (0, 0);
    notifyListeners();
    try {
      await voice.importFromDota(
        heroKeys: heroes,
        onProgress: (done, total) {
          _voiceProgress = (done, total);
          notifyListeners();
        },
      );
      return null;
    } on VoiceImportException catch (e) {
      return e.message;
    } finally {
      _voiceProgress = null;
      notifyListeners();
    }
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
