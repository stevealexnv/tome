// "A newer Tome is out": checks the repository's latest GitHub Release at
// most once a day (api.github.com/repos/<repo>/releases/latest, no login;
// the repository is public). Tome never downloads or installs anything
// itself: it shows the version and a link to the release page.

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../app_info.dart';

/// A release newer than this Tome.
class AppRelease {
  const AppRelease({required this.version, required this.url, this.installerUrl});

  /// "0.4.1", from the release's tag ("v0.4.1").
  final String version;

  /// The release page on GitHub.
  final String url;

  /// The Tome-Setup-*.exe attached to it, if any.
  final String? installerUrl;
}

/// Compares "0.4.10" and "0.4.9" as versions, not text. Missing parts are 0;
/// anything after a "-" or "+" is ignored.
int compareVersions(String a, String b) {
  List<int> parts(String v) => [
        for (final p in v.trim().replaceFirst(RegExp(r'^[vV]'), '').split(RegExp(r'[-+]')).first.split('.'))
          int.tryParse(p) ?? 0,
      ];
  final x = parts(a), y = parts(b);
  for (var i = 0; i < 3; i++) {
    final c = (i < x.length ? x[i] : 0).compareTo(i < y.length ? y[i] : 0);
    if (c != 0) return c;
  }
  return 0;
}

/// GitHub's latest release, if it's newer than [current]. Null otherwise,
/// and for drafts and pre-releases (GitHub's "latest" skips those anyway).
AppRelease? newerRelease(Object? json, {String current = appVersion}) {
  if (json is! Map || json['tag_name'] is! String || json['html_url'] is! String) return null;
  if (json['draft'] == true || json['prerelease'] == true) return null;
  final version = (json['tag_name'] as String).replaceFirst(RegExp(r'^[vV]'), '');
  if (compareVersions(version, current) <= 0) return null;
  // Links Tome will open: only into Tome's own repository on GitHub.
  bool ours(Object? url) => url is String && url.startsWith('https://github.com/$releasesRepo/');
  if (!ours(json['html_url'])) return null;
  String? installer;
  for (final a in (json['assets'] as List?) ?? const []) {
    if (a is Map && '${a['name']}'.toLowerCase().endsWith('.exe') && ours(a['browser_download_url'])) {
      installer = a['browser_download_url'] as String;
    }
  }
  return AppRelease(version: version, url: json['html_url'] as String, installerUrl: installer);
}

/// Holds what the last check found. Settings and the home footer listen.
class AppUpdates extends ChangeNotifier {
  /// [client], [file] and [current] are for tests.
  AppUpdates({http.Client? client, Future<File> Function()? file, this.current = appVersion})
      : _client = client ?? http.Client(),
        _file = file ?? _defaultFile;

  static final instance = AppUpdates();

  final http.Client _client;
  final Future<File> Function() _file;
  final String current;

  static const _checkEvery = Duration(hours: 24);
  static const _latestUrl = 'https://api.github.com/repos/$releasesRepo/releases/latest';

  static Future<File> _defaultFile() async =>
      File('${(await getApplicationSupportDirectory()).path}${Platform.pathSeparator}app_update.json');

  AppRelease? _newer;

  /// A newer release, or null when this Tome is the newest (or unknown).
  AppRelease? get newer => _newer;

  /// Reads the last answer, then asks GitHub if it's a day old (or
  /// [force]). Failures keep the last answer: offline is not "up to date".
  /// Returns the release when this check is the first to find it, so the
  /// app tells about each version once.
  Future<AppRelease?> check({bool force = false}) async {
    try {
      final file = await _file();
      Map<String, dynamic> saved = {};
      if (await file.exists()) saved = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      final before = newerRelease(saved['release'], current: current);
      _set(before);
      final last = DateTime.tryParse('${saved['checked']}');
      if (!force && last != null && DateTime.now().difference(last) < _checkEvery) return null;

      final res = await _client
          .get(Uri.parse(_latestUrl), headers: {'Accept': 'application/vnd.github+json'})
          .timeout(const Duration(seconds: 20));
      // 404: no release published yet.
      if (res.statusCode != 200 && res.statusCode != 404) return null;
      final release = res.statusCode == 200 ? jsonDecode(utf8.decode(res.bodyBytes)) : null;
      await file.parent.create(recursive: true);
      await file.writeAsString(jsonEncode({'checked': DateTime.now().toIso8601String(), 'release': release}));
      final now = newerRelease(release, current: current);
      _set(now);
      return now != null && now.version != before?.version ? now : null;
    } catch (_) {
      return null; // offline: try again next time
    }
  }

  void _set(AppRelease? r) {
    if (r?.version == _newer?.version) return;
    _newer = r;
    notifyListeners();
  }
}
