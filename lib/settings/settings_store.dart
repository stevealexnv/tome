import 'dart:convert';
import 'dart:io';

import 'package:hotkey_manager/hotkey_manager.dart';
import 'package:path_provider/path_provider.dart';

/// The user's choices, saved as settings.json in Tome's app data folder.
/// "Start with Windows" is not stored here: the OS login entry is the source
/// of truth for that.
class AppSettings {
  const AppSettings({
    this.hotKey,
    this.hideOnBlur = true,
    this.backdrop = defaultBackdrop,
    this.opacities = const {},
    this.voiceEnabled = true,
    this.voiceVolume = defaultVoiceVolume,
    this.voicePromptShown = false,
  });

  static const defaultBackdrop = 'mica';
  static const defaultVoiceVolume = 0.7;

  /// Opacity until the user moves the slider, per background. Mica and
  /// Acrylic: the page tint over the effect. Clear: the whole window.
  static const defaultOpacities = {'mica': 0.55, 'acrylic': 0.25, 'clear': 0.95};

  static double defaultOpacityFor(String backdrop) => defaultOpacities[backdrop] ?? 0.55;

  /// What shows behind the window, by `Backdrop` name: mica, acrylic or
  /// clear. Kept as text so this file doesn't depend on the desktop shell.
  final String backdrop;

  /// Null means "use the default hotkey".
  final HotKey? hotKey;
  final bool hideOnBlur;

  /// Opacities the user has set, by background name. Each background keeps
  /// its own, so switching back and forth doesn't lose them.
  final Map<String, double> opacities;

  double opacityFor(String backdrop) => opacities[backdrop] ?? defaultOpacityFor(backdrop);

  /// The opacity for the chosen background.
  double get backgroundOpacity => opacityFor(backdrop);

  /// Play hero voice lines on clicks (once they're imported), and how loud.
  final bool voiceEnabled;
  final double voiceVolume;

  /// True once Tome has asked "Import voice lines?" (whatever the answer),
  /// so it asks only once. The Settings button stays available.
  final bool voicePromptShown;

  AppSettings copyWith({
    HotKey? hotKey,
    bool? hideOnBlur,
    String? backdrop,
    Map<String, double>? opacities,
    bool? voiceEnabled,
    double? voiceVolume,
    bool? voicePromptShown,
  }) =>
      AppSettings(
        hotKey: hotKey ?? this.hotKey,
        hideOnBlur: hideOnBlur ?? this.hideOnBlur,
        backdrop: backdrop ?? this.backdrop,
        opacities: opacities ?? this.opacities,
        voiceEnabled: voiceEnabled ?? this.voiceEnabled,
        voiceVolume: voiceVolume ?? this.voiceVolume,
        voicePromptShown: voicePromptShown ?? this.voicePromptShown,
      );

  /// Sets the opacity of the chosen background.
  AppSettings withOpacity(double value) =>
      copyWith(opacities: {...opacities, backdrop: value.clamp(0.0, 1.0)});

  Map<String, dynamic> toJson() => {
        if (hotKey != null) 'hotKey': hotKey!.toJson(),
        'hideOnBlur': hideOnBlur,
        'backdrop': backdrop,
        if (opacities.isNotEmpty) 'opacity': opacities,
        'voiceEnabled': voiceEnabled,
        'voiceVolume': voiceVolume,
        if (voicePromptShown) 'voicePromptShown': true,
      };

  factory AppSettings.fromJson(Map<String, dynamic> json) {
    HotKey? hotKey;
    final raw = json['hotKey'];
    if (raw is Map<String, dynamic>) {
      try {
        hotKey = HotKey.fromJson(raw);
      } catch (_) {
        hotKey = null; // unreadable: fall back to the default
      }
    }
    final backdrop = json['backdrop'] is String ? json['backdrop'] as String : defaultBackdrop;
    final opacities = <String, double>{};
    // Older files have one slider value; it belonged to the background saved
    // with it (Mica, if the file predates the choice).
    final legacy = json['backgroundOpacity'];
    if (legacy is num) opacities[backdrop] = legacy.toDouble().clamp(0.0, 1.0);
    final saved = json['opacity'];
    if (saved is Map) {
      saved.forEach((k, v) {
        if (k is String && v is num) opacities[k] = v.toDouble().clamp(0.0, 1.0);
      });
    }
    return AppSettings(
      hotKey: hotKey,
      hideOnBlur: json['hideOnBlur'] is bool ? json['hideOnBlur'] as bool : true,
      backdrop: backdrop,
      opacities: opacities,
      voiceEnabled: json['voiceEnabled'] is bool ? json['voiceEnabled'] as bool : true,
      voiceVolume: json['voiceVolume'] is num
          ? (json['voiceVolume'] as num).toDouble().clamp(0.0, 1.0)
          : defaultVoiceVolume,
      voicePromptShown: json['voicePromptShown'] == true,
    );
  }
}

class SettingsStore {
  Future<File> _file() async {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}${Platform.pathSeparator}settings.json');
  }

  /// Returns defaults when the file is missing or broken.
  Future<AppSettings> load() async {
    try {
      final file = await _file();
      if (!await file.exists()) return const AppSettings();
      final json = jsonDecode(await file.readAsString());
      return json is Map<String, dynamic> ? AppSettings.fromJson(json) : const AppSettings();
    } catch (_) {
      return const AppSettings();
    }
  }

  Future<void> save(AppSettings settings) async {
    final file = await _file();
    await file.parent.create(recursive: true);
    // Write to a temp file first so a crash mid-write can't corrupt settings.
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(const JsonEncoder.withIndent('  ').convert(settings.toJson()));
    await tmp.rename(file.path);
  }
}
