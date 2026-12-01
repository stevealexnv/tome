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
  const DataStatus({
    required this.usingDownloaded,
    this.patch,
    this.lastUpdated,
    this.lastChecked,
    this.newerPatch,
    this.newerPatchReleased,
  });

  /// False while Tome still uses the copy bundled with the app.
  final bool usingDownloaded;

  /// The game patch the data is for, like "7.42".
  final String? patch;

  /// When newer data was last downloaded.
  final DateTime? lastUpdated;

  /// When Tome last asked GitHub for new data.
  final DateTime? lastChecked;

  /// A patch Valve has released since dotaconstants last changed its data,
  /// like "7.42a": the data source hasn't caught up yet. Null when the data
  /// is current or Tome couldn't tell.
  final String? newerPatch;
  final DateTime? newerPatchReleased;
}

/// The message after a check that saved something: new game data from
/// dotaconstants (its last_update is from this check), or only what comes
/// from Valve (patch notes, hero stats).
String updatedMessage(DataStatus s, {DateTime? now}) {
  final updated = s.lastUpdated;
  final dataNew = updated != null && (now ?? DateTime.now()).difference(updated) < const Duration(minutes: 5);
  if (!dataNew) return 'Updated patch notes and hero stats from Valve';
  return s.patch == null ? 'Updated to the latest data' : 'Updated to patch ${s.patch} data';
}

/// What the last check learned about patches: Valve's newest patch and when
/// dotaconstants last changed its data. Saved as patches.json.
class PatchInfo {
  const PatchInfo({required this.latest, required this.released, this.dataChanged});

  final String latest;
  final DateTime released;
  final DateTime? dataChanged;

  /// True when Valve released [latest] after the data last changed.
  bool get dataBehind => dataChanged != null && released.isAfter(dataChanged!);

  Map<String, dynamic> toJson() => {
        'latest': latest,
        'released': released.toUtc().toIso8601String(),
        if (dataChanged != null) 'data_changed': dataChanged!.toUtc().toIso8601String(),
      };

  static PatchInfo? fromJson(Object? j) {
    if (j is! Map) return null;
    final latest = j['latest'];
    final released = DateTime.tryParse('${j['released']}');
    if (latest is! String || released == null) return null;
    return PatchInfo(
      latest: latest,
      released: released,
      dataChanged: j['data_changed'] == null ? null : DateTime.tryParse('${j['data_changed']}'),
    );
  }
}

/// The newest patch in Valve's patch list
/// (dota2.com/datafeed/patchnoteslist), which, unlike dotaconstants' list,
/// has the letter patches. Null if the answer isn't what Tome expects.
({String name, DateTime released})? latestValvePatch(Object? json) {
  final all = valvePatches(json);
  return all.isEmpty ? null : all.last;
}

/// Every patch in Valve's patch list, oldest first.
List<({String name, DateTime released})> valvePatches(Object? json) {
  if (json is! Map || json['patches'] is! List) return const [];
  return [
    for (final p in json['patches'] as List)
      if (p is Map && p['patch_number'] is String && p['patch_timestamp'] is num)
        (
          name: p['patch_number'] as String,
          released: DateTime.fromMillisecondsSinceEpoch((p['patch_timestamp'] as num).toInt() * 1000, isUtc: true),
        ),
  ]..sort((a, b) => a.released.compareTo(b.released));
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
  static const _optionalFiles = ['patch', 'aghs_desc', 'ability_ids'];

  /// Valve's notes for the last few patches, one file per patch, in this
  /// folder of the data folder (see patch_notes.dart).
  static const _notesDir = 'patch_notes';
  static const notesKept = 5;
  static String _notesUrl(String patch) =>
      'https://www.dota2.com/datafeed/patchnotes?version=${Uri.encodeQueryComponent(patch)}&language=english';
  /// Level 1 health/mana and role levels from Valve's hero datafeed (see
  /// hero_feed.dart). Not from dotaconstants: refreshed after its data
  /// changes, bundled copy until then.
  static const _heroStats = 'hero_stats';
  static const _remoteBase =
      'https://raw.githubusercontent.com/odota/dotaconstants/master/build/';
  static const _checkEvery = Duration(hours: 24);

  /// Valve's patch list, with the letter patches (7.42a) dotaconstants'
  /// patch.json leaves out.
  static const _valvePatches = 'https://www.dota2.com/datafeed/patchnoteslist?language=english';

  /// The newest dotaconstants commit to abilities.json, for its date. Every
  /// patch, letter patches too, changes that file; other data commits
  /// (server lists, "update clusters") don't mean a patch arrived.
  static const _sourceCommits =
      'https://api.github.com/repos/odota/dotaconstants/commits?path=build/abilities.json&per_page=1';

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
    final notes = await _readNotes();
    return Isolate.run(() => _parse(raw, notes));
  }

  /// The saved patch notes, one JSON text per patch. None until the first
  /// update check downloads them.
  Future<List<String>> _readNotes() async {
    try {
      final dir = Directory('${(await _dataDir()).path}${Platform.pathSeparator}$_notesDir');
      if (!await dir.exists()) return const [];
      return [
        await for (final f in dir.list())
          if (f is File && f.path.endsWith('.json')) await f.readAsString(),
      ];
    } catch (_) {
      return const [];
    }
  }

  /// Keeps the notes of Valve's last [notesKept] patches in the notes
  /// folder: each is downloaded once, and the newest again on every check,
  /// since Valve fixes its notes after release. Older patches' files are
  /// removed. True when a file changed. A failed download keeps what's
  /// saved.
  Future<bool> _updateNotes(Directory dataDir, List<({String name, DateTime released})> patches) async {
    if (patches.isEmpty) return false;
    final dir = Directory('${dataDir.path}${Platform.pathSeparator}$_notesDir');
    await dir.create(recursive: true);
    final kept = patches.skip(patches.length > notesKept ? patches.length - notesKept : 0).toList();
    File fileOf(String patch) => File('${dir.path}${Platform.pathSeparator}${patch.replaceAll(RegExp(r'[^0-9A-Za-z.]'), '_')}.json');
    var changed = false;
    for (final p in kept) {
      final file = fileOf(p.name);
      final saved = await file.exists() ? await file.readAsString() : null;
      if (saved != null && p != kept.last) continue;
      try {
        final res = await _client.get(Uri.parse(_notesUrl(p.name))).timeout(const Duration(seconds: 30));
        if (res.statusCode != 200) continue;
        final body = utf8.decode(res.bodyBytes);
        final j = jsonDecode(body);
        if (j is! Map || j['patch_number'] != p.name) continue; // not this patch's notes
        if (body != saved) {
          await file.writeAsString(body);
          changed = true;
        }
      } catch (_) {} // keep the saved copy, try again next check
    }
    final keep = {for (final p in kept) fileOf(p.name).path};
    await for (final f in dir.list()) {
      if (f is File && f.path.endsWith('.json') && !keep.contains(f.path)) {
        await f.delete();
        changed = true;
      }
    }
    return changed;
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
    var notesChanged = false;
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

      final (patches, valveList) = await _checkPatches(dir);
      // Patch notes come from Valve, not GitHub, so they update even when
      // the data download below fails.
      notesChanged = await _updateNotes(dir, valveList);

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
        if (res.statusCode != 200) return notesChanged;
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
      // Valve's feed has a new patch's numbers as soon as it's out, before
      // dotaconstants catches up, so a patch released after the saved copy
      // was fetched also refreshes it.
      final statsTime = await statsFile.exists() ? await statsFile.lastModified() : null;
      final statsStale = statsTime == null ||
          (await lastUpdate.exists() && statsTime.isBefore(await lastUpdate.lastModified())) ||
          (patches != null && statsTime.isBefore(patches.released));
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
      return changed || statsUpdated || notesChanged;
    } catch (_) {
      return notesChanged; // offline or GitHub unreachable: keep current data (new notes still count)
    }
  }

  /// Asks Valve for its newest patch and GitHub for when the data last
  /// changed, and saves the answers in patches.json. Neither stops the data
  /// check if it fails: without Valve's answer the saved one stays; without
  /// the data's date Tome doesn't say the data is behind.
  /// Also returns Valve's whole patch list (empty if it couldn't be had),
  /// for the patch notes.
  Future<(PatchInfo?, List<({String name, DateTime released})>)> _checkPatches(Directory dir) async {
    final file = File('${dir.path}${Platform.pathSeparator}patches.json');
    PatchInfo? saved;
    try {
      if (await file.exists()) saved = PatchInfo.fromJson(jsonDecode(await file.readAsString()));
    } catch (_) {}

    Future<Object?> getJson(String url) async {
      try {
        final res = await _client.get(Uri.parse(url)).timeout(const Duration(seconds: 30));
        return res.statusCode == 200 ? jsonDecode(utf8.decode(res.bodyBytes)) : null;
      } catch (_) {
        return null;
      }
    }

    final all = valvePatches(await getJson(_valvePatches));
    if (all.isEmpty) return (saved, all);
    final valve = all.last;
    DateTime? dataChanged;
    if (await getJson(_sourceCommits) case [{'commit': {'committer': {'date': final String date}}}, ...]) {
      dataChanged = DateTime.tryParse(date);
    }
    final info = PatchInfo(latest: valve.name, released: valve.released, dataChanged: dataChanged);
    try {
      await file.writeAsString(jsonEncode(info.toJson()));
    } catch (_) {}
    return (info, all);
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
      PatchInfo? patches;
      try {
        final f = File('${dir.path}${Platform.pathSeparator}patches.json');
        if (await f.exists()) patches = PatchInfo.fromJson(jsonDecode(await f.readAsString()));
      } catch (_) {}
      final behind = patches != null && patches.dataBehind;
      return DataStatus(
        newerPatch: behind ? patches.latest : null,
        newerPatchReleased: behind ? patches.released : null,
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

GameData _parse(Map<String, String> raw, List<String> notes) {
  Map<String, dynamic> j(String f) => jsonDecode(raw[f]!) as Map<String, dynamic>;
  return GameData.fromRaw(
    heroesJson: j('heroes'),
    itemsJson: j('items'),
    abilitiesJson: j('abilities'),
    heroAbilitiesJson: j('hero_abilities'),
    patchJson: raw['patch'] == null ? null : jsonDecode(raw['patch']!),
    aghsJson: raw['aghs_desc'] == null ? null : jsonDecode(raw['aghs_desc']!),
    heroStatsJson: raw['hero_stats'] == null ? null : jsonDecode(raw['hero_stats']!),
    abilityIdsJson: raw['ability_ids'] == null ? null : jsonDecode(raw['ability_ids']!),
    patchNotesJson: [for (final n in notes) ?_tryDecode(n)],
  );
}

/// A saved file that doesn't parse is skipped, not fatal.
Object? _tryDecode(String s) {
  try {
    return jsonDecode(s);
  } catch (_) {
    return null;
  }
}
