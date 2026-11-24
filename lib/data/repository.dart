import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'hero_feed.dart';
import 'models.dart';

/// What the settings page shows about the game data.
class DataStatus {
  const DataStatus({required this.usingDownloaded, this.patch, this.lastUpdated, this.lastChecked});

  /// False while Tome still uses the copy bundled with the app.
  final bool usingDownloaded;

  /// The game patch the data is for, like "7.42".
  final String? patch;

  /// When newer data was last downloaded.
  final DateTime? lastUpdated;

  /// When Tome last asked GitHub for new data.
  final DateTime? lastChecked;
}

/// Loads game data. Uses downloaded patch data when present, otherwise the
/// copy bundled in assets/data. Updates come from the dotaconstants repo.
class DataRepository {
  /// [client] and [dataDir] are for tests.
  DataRepository({http.Client? client, Future<Directory> Function()? dataDir})
      : _client = client ?? http.Client(),
        _dataDirOverride = dataDir;

  final http.Client _client;
  final Future<Directory> Function()? _dataDirOverride;

  static const _files = ['heroes', 'items', 'abilities', 'hero_abilities'];

  /// The patch list and the Aghanim's Scepter/Shard descriptions. Optional
  /// on disk: data downloaded by older versions of Tome doesn't have them,
  /// so the bundled copies stand in until the next update.
  static const _optionalFiles = ['patch', 'aghs_desc'];
  /// Level 1 health/mana and role levels from Valve's hero datafeed (see
  /// hero_feed.dart). Not from dotaconstants: refreshed after its data
  /// changes, bundled copy until then.
  static const _heroStats = 'hero_stats';
  static const _remoteBase =
      'https://raw.githubusercontent.com/odota/dotaconstants/master/build/';
  static const _checkEvery = Duration(hours: 24);

  Future<Directory> _dataDir() async {
    if (_dataDirOverride != null) return _dataDirOverride();
    final base = await getApplicationSupportDirectory();
    return Directory('${base.path}${Platform.pathSeparator}data');
  }

  /// Loads and parses all game data off the UI thread.
  Future<GameData> load() async {
    final raw = await _readDownloaded() ?? await _readBundled();
    for (final f in [..._optionalFiles, _heroStats]) {
      raw[f] = await _readOptional(f);
    }
    return Isolate.run(() => _parse(raw));
  }

  /// An optional file: the downloaded copy if there is one, else bundled.
  Future<String> _readOptional(String f) async {
    try {
      final file = File('${(await _dataDir()).path}${Platform.pathSeparator}$f.json');
      if (await file.exists()) return await file.readAsString();
    } catch (_) {}
    return rootBundle.loadString('assets/data/$f.json');
  }

  /// The newest patch name in the data Tome is using, like "7.42".
  Future<String?> patch() async {
    try {
      return latestPatch(jsonDecode(await _readOptional('patch')));
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, String>> _readBundled() async {
    final out = <String, String>{};
    for (final f in _files) {
      out[f] = await rootBundle.loadString('assets/data/$f.json');
    }
    return out;
  }

  Future<Map<String, String>?> _readDownloaded() async {
    try {
      final dir = await _dataDir();
      final out = <String, String>{};
      for (final f in _files) {
        final file = File('${dir.path}${Platform.pathSeparator}$f.json');
        if (!await file.exists()) return null;
        out[f] = await file.readAsString();
      }
      return out;
    } catch (_) {
      return null; // fall back to bundled data
    }
  }

  /// Checks for fresh data at most once a day. Each file is asked for with
  /// the ETag of the copy Tome already has, and GitHub answers "304 Not
  /// Modified" with no body when it hasn't changed, so a day without
  /// changes costs a few tiny requests instead of the whole 9 MB. Returns
  /// true when new data was saved, so the caller can reload.
  Future<bool> checkForUpdates({bool force = false}) async {
    try {
      final dir = await _dataDir();
      await dir.create(recursive: true);
      final stamp = File('${dir.path}${Platform.pathSeparator}last_check');
      if (!force && await stamp.exists()) {
        final last = DateTime.tryParse(await stamp.readAsString());
        if (last != null && DateTime.now().difference(last) < _checkEvery) {
          return false;
        }
      }

      // The copy in use: downloaded files, else the bundled ones.
      final current = await _readDownloaded() ?? await _readBundled();
      for (final f in _optionalFiles) {
        current[f] = await _readOptional(f);
      }
      final etagFile = File('${dir.path}${Platform.pathSeparator}etags.json');
      final etags = <String, String>{};
      try {
        if (await etagFile.exists()) {
          etags.addAll((jsonDecode(await etagFile.readAsString()) as Map).cast<String, String>());
        }
      } catch (_) {} // a broken file only means downloading everything once

      final fresh = <String, String>{};
      final newTags = <String, String>{};
      for (final f in [..._files, ..._optionalFiles]) {
        // Only ask "changed since?" for files saved on disk: the bundled
        // copies have no ETag to compare.
        final saved = await File('${dir.path}${Platform.pathSeparator}$f.json').exists();
        final tag = saved ? etags[f] : null;
        final res = await _client
            .get(Uri.parse('$_remoteBase$f.json'), headers: {'If-None-Match': ?tag})
            .timeout(const Duration(seconds: 30));
        if (res.statusCode == 304 && tag != null) {
          fresh[f] = current[f]!;
          newTags[f] = tag;
          continue;
        }
        if (res.statusCode != 200) return false;
        final body = utf8.decode(res.bodyBytes);
        jsonDecode(body); // throws if the file is broken
        fresh[f] = body;
        if (res.headers['etag'] case final etag?) newTags[f] = etag;
      }

      final changed = fresh.keys.any((f) => current[f] != fresh[f]);
      final lastUpdate = File('${dir.path}${Platform.pathSeparator}last_update');
      if (changed) {
        for (final f in fresh.keys) {
          await File('${dir.path}${Platform.pathSeparator}$f.json')
              .writeAsString(fresh[f]!);
        }
        await lastUpdate.writeAsString(DateTime.now().toIso8601String());
      }
      // The ETags of the copies now on disk. Unchanged downloads of the
      // bundled data aren't saved, so their tags would be wrong to keep.
      final onDisk = <String, String>{
        for (final MapEntry(:key, :value) in newTags.entries)
          if (changed || await File('${dir.path}${Platform.pathSeparator}$key.json').exists()) key: value,
      };
      await etagFile.writeAsString(jsonEncode(onDisk));

      // Stats and roles change with the data (a patch, a new hero), so they
      // are fetched whenever the saved copy is missing or older than the
      // data: right after a change, and again the next day if Valve's feed
      // failed. If it fails, the older copy stays.
      final statsFile = File('${dir.path}${Platform.pathSeparator}$_heroStats.json');
      final statsStale = !await statsFile.exists() ||
          (await lastUpdate.exists() && (await statsFile.lastModified()).isBefore(await lastUpdate.lastModified()));
      var statsUpdated = false;
      if (statsStale) {
        final heroes = jsonDecode(fresh['heroes']!) as Map<String, dynamic>;
        final ids = [for (final h in heroes.values) if (h is Map && h['id'] is num) (h['id'] as num).toInt()];
        final stats = await fetchHeroStats(ids, client: _client);
        if (stats != null) {
          await statsFile.writeAsString(stats);
          statsUpdated = true;
        }
      }
      await stamp.writeAsString(DateTime.now().toIso8601String());
      return changed || statsUpdated;
    } catch (_) {
      return false; // offline or GitHub unreachable: keep current data
    }
  }

  Future<DataStatus> status() async {
    try {
      final dir = await _dataDir();
      Future<DateTime?> stamp(String name) async {
        final f = File('${dir.path}${Platform.pathSeparator}$name');
        return await f.exists() ? DateTime.tryParse(await f.readAsString()) : null;
      }

      var downloaded = true;
      for (final f in _files) {
        if (!await File('${dir.path}${Platform.pathSeparator}$f.json').exists()) {
          downloaded = false;
        }
      }
      return DataStatus(
        usingDownloaded: downloaded,
        patch: await patch(),
        lastUpdated: await stamp('last_update'),
        lastChecked: await stamp('last_check'),
      );
    } catch (_) {
      return DataStatus(usingDownloaded: false, patch: await patch());
    }
  }
}

GameData _parse(Map<String, String> raw) {
  Map<String, dynamic> j(String f) => jsonDecode(raw[f]!) as Map<String, dynamic>;
  return GameData.fromRaw(
    heroesJson: j('heroes'),
    itemsJson: j('items'),
    abilitiesJson: j('abilities'),
    heroAbilitiesJson: j('hero_abilities'),
    patchJson: raw['patch'] == null ? null : jsonDecode(raw['patch']!),
    aghsJson: raw['aghs_desc'] == null ? null : jsonDecode(raw['aghs_desc']!),
    heroStatsJson: raw['hero_stats'] == null ? null : jsonDecode(raw['hero_stats']!),
  );
}
