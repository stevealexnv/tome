// The one-time, user-started import of hero voice lines from an installed
// Dota 2: finds the game's archive, copies each hero's selection and ability
// lines into Tome's own folder as audio files, and writes an index. Tome
// reads only that copy afterwards, never the game folder.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'vpk.dart';

/// Lines kept per hero: "spawn" (said when picked/spawning, played when the
/// hero is clicked), "cast" (generic casting lines, for abilities without
/// their own) and one list per ability, `ability_` plus its short name
/// ("ability_berserk").
typedef HeroLines = Map<String, List<VpkEntry>>;

/// Voice folders whose name doesn't match the hero's key in the game data.
const _folderAliases = {
  'outworld_destroyer': 'obsidian_destroyer',
  'pangolin': 'pangolier',
};

String _norm(String s) => s.replaceAll('_', '').toLowerCase();

/// Picks the lines Tome plays from a VPK listing: per hero folder, the
/// spawn, cast and ability lines of every voice set (each prefix with spawn
/// lines: the main voice, arcanas and personas like "pud_arc", forms like
/// Lone Druid's bear), all mixed together. Skipped: "auto_" sets, which
/// duplicate the main voice, and ability lines that only look like a voice
/// set ("broo_ability_spawn_NN" is Spawn Spiderlings). Heroes who don't
/// speak (Marci, Phoenix, Io) get all their vocal sounds as "sounds".
Map<String, HeroLines> selectVoiceLines(Iterable<VpkEntry> entries, Set<String> heroKeys) {
  final heroByFolder = {for (final h in heroKeys) _norm(h): h};
  final byFolder = <String, List<VpkEntry>>{};
  for (final e in entries) {
    if (e.ext != 'vsnd_c' || !e.path.startsWith('sounds/vo/')) continue;
    final parts = e.path.split('/');
    if (parts.length != 3) continue;
    byFolder.putIfAbsent(parts[2], () => []).add(e);
  }

  final spawnRe = RegExp(r'^(.+?)_spawn_\d+$');
  final out = <String, HeroLines>{};
  byFolder.forEach((folder, files) {
    final hero = heroByFolder[_norm(_folderAliases[folder] ?? folder)];
    if (hero == null) return; // announcers, events, etc.

    final prefixes = <String>{
      for (final f in files)
        if (spawnRe.firstMatch(f.name)?[1] case final p? when !p.startsWith('auto_') && !p.contains('ability')) p,
    };
    if (prefixes.isEmpty) {
      // Heroes who don't speak (Marci, Phoenix, Io) have no named lines,
      // only vocal sounds: keep them all as one "sounds" set.
      final sounds = files.where((f) => !f.name.startsWith('auto_')).toList()
        ..sort((a, b) => a.name.compareTo(b.name));
      if (sounds.isNotEmpty) out[hero] = {'sounds': sounds};
      return;
    }

    // One pattern for all the voice sets. Ability lines are named
    // "ability_<name>" or, for some heroes, numbered by slot: "ability1".
    final voices = prefixes.map(RegExp.escape).join('|');
    final lineRe = RegExp('^(?:$voices)_(spawn|cast|ability_?([a-z0-9_]+?))_\\d+\$');
    final lines = <String, List<VpkEntry>>{};
    for (final f in files) {
      final m = lineRe.firstMatch(f.name);
      if (m == null) continue;
      // Ability lines keep their "ability_" prefix: Broodmother's Spawn
      // Spiderlings lines are "broo_ability_spawn_NN", which must not mix
      // with her own "spawn" (selection) lines.
      final category = m[2] != null ? 'ability_${m[2]}' : m[1]!;
      // "failure" is said when a cast fails, not tied to an ability.
      if (category == 'ability_failure') continue;
      lines.putIfAbsent(category, () => []).add(f);
    }
    for (final l in lines.values) {
      l.sort((a, b) => a.name.compareTo(b.name));
    }
    out[hero] = lines;
  });
  return out;
}

/// Finds an installed Dota 2's pak01_dir.vpk through Steam's library list.
/// Windows only for now; null when not found.
Future<String?> findDotaArchive() async {
  if (!Platform.isWindows) return null;
  final libraries = <String>[];
  try {
    final reg = await Process.run('reg', ['query', r'HKCU\Software\Valve\Steam', '/v', 'SteamPath']);
    final m = RegExp(r'SteamPath\s+REG_SZ\s+(.+)').firstMatch('${reg.stdout}');
    final steam = m?[1]?.trim();
    if (steam != null) {
      libraries.add(steam);
      final vdf = File('$steam/steamapps/libraryfolders.vdf');
      if (await vdf.exists()) {
        for (final l in RegExp(r'"path"\s+"([^"]+)"').allMatches(await vdf.readAsString())) {
          libraries.add(l[1]!.replaceAll(r'\\', r'\'));
        }
      }
    }
  } catch (_) {}
  libraries.add(r'C:\Program Files (x86)\Steam');
  for (final lib in libraries) {
    final vpk = File('$lib/steamapps/common/dota 2 beta/game/dota/pak01_dir.vpk');
    if (await vpk.exists()) return vpk.path;
  }
  return null;
}

/// What an import did.
class VoiceImportResult {
  const VoiceImportResult({required this.heroes, required this.lines, required this.bytes});
  final int heroes;
  final int lines;
  final int bytes;
}

/// Copies the selected lines from [archive] into [voiceDir] (replacing what
/// was there) and writes index.json. Runs on a background isolate;
/// [onProgress] gets (done, total).
Future<VoiceImportResult> importVoiceLines({
  required String archive,
  required String voiceDir,
  required Set<String> heroKeys,
  void Function(int done, int total)? onProgress,
}) async {
  // Only plain values cross to the isolate (not closures, which would drag
  // along whatever they capture from the UI).
  final port = ReceivePort();
  final errors = ReceivePort();
  final result = Completer<VoiceImportResult>();
  port.listen((m) {
    if (m is List && m.length == 2) {
      onProgress?.call(m[0] as int, m[1] as int);
    } else if (m is List && m.length == 3) {
      result.complete(VoiceImportResult(heroes: m[0] as int, lines: m[1] as int, bytes: m[2] as int));
    }
  });
  errors.listen((e) {
    if (!result.isCompleted) result.completeError(Exception(e is List ? e.first : e));
  });
  try {
    await Isolate.spawn(
      _importEntry,
      [archive, voiceDir, heroKeys.toList(), port.sendPort],
      onError: errors.sendPort,
    );
    return await result.future;
  } finally {
    port.close();
    errors.close();
  }
}

void _importEntry(List<Object> args) {
  final send = args[3] as SendPort;
  final r = _importSync(args[0] as String, args[1] as String, (args[2] as List).cast<String>().toSet(), send);
  send.send([r.heroes, r.lines, r.bytes]);
}

VoiceImportResult _importSync(String archive, String voiceDir, Set<String> heroKeys, SendPort progress) {
  final vpk = Vpk.open(archive);
  final selected = selectVoiceLines(vpk.entries, heroKeys);
  final total = selected.values.fold<int>(0, (n, h) => n + h.values.fold<int>(0, (m, l) => m + l.length));

  // Build the new copy beside the old one and swap at the end, so a failed
  // import leaves the previous one working.
  final staging = Directory('$voiceDir.new');
  if (staging.existsSync()) staging.deleteSync(recursive: true);
  staging.createSync(recursive: true);

  final handles = <String, RandomAccessFile>{};
  RandomAccessFile open(String path) => handles.putIfAbsent(path, () => File(path).openSync());
  var done = 0, lines = 0, bytes = 0;
  final index = <String, Map<String, List<String>>>{};
  try {
    selected.forEach((hero, categories) {
      final heroDir = Directory('${staging.path}${Platform.pathSeparator}$hero')..createSync();
      categories.forEach((category, entries) {
        for (final e in entries) {
          done++;
          if (done % 50 == 0 || done == total) progress.send([done, total]);
          final audio = extractSoundAudio(vpk.read(e, open: open));
          if (audio == null) continue;
          final file = '${e.name}.${audio.extension}';
          File('${heroDir.path}${Platform.pathSeparator}$file').writeAsBytesSync(audio.bytes);
          index.putIfAbsent(hero, () => {}).putIfAbsent(category, () => []).add(file);
          lines++;
          bytes += audio.bytes.length;
        }
      });
    });
  } finally {
    for (final h in handles.values) {
      h.closeSync();
    }
  }

  File('${staging.path}${Platform.pathSeparator}index.json').writeAsStringSync(jsonEncode({
    'version': 2, // 2: ability categories carry the "ability_" prefix
    'importedAt': DateTime.now().toIso8601String(),
    'heroes': index,
  }));

  final target = Directory(voiceDir);
  if (target.existsSync()) target.deleteSync(recursive: true);
  staging.renameSync(voiceDir);
  return VoiceImportResult(heroes: index.length, lines: lines, bytes: bytes);
}
