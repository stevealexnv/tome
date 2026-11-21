import 'dart:convert';
import 'dart:io';

import 'package:hotkey_manager/hotkey_manager.dart';
import 'package:path_provider/path_provider.dart';

/// The user's choices, saved as settings.json in Tome's app data folder.
/// "Start with Windows" is not stored here: the OS login entry is the source
/// of truth for that.
class AppSettings {
  const AppSettings({this.hotKey, this.hideOnBlur = true});

  /// Null means "use the default hotkey".
  final HotKey? hotKey;
  final bool hideOnBlur;

  AppSettings copyWith({HotKey? hotKey, bool? hideOnBlur}) => AppSettings(
        hotKey: hotKey ?? this.hotKey,
        hideOnBlur: hideOnBlur ?? this.hideOnBlur,
      );

  Map<String, dynamic> toJson() => {
        if (hotKey != null) 'hotKey': hotKey!.toJson(),
        'hideOnBlur': hideOnBlur,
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
    return AppSettings(
      hotKey: hotKey,
      hideOnBlur: json['hideOnBlur'] is bool ? json['hideOnBlur'] as bool : true,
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
