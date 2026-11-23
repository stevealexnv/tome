// Plays hero voice lines from Tome's own copy (see voice_import.dart): a
// random selection line when a hero is clicked, a random line for an ability
// when it is clicked (or the hero's generic casting lines if it has none).

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_soloud/flutter_soloud.dart';
import 'package:path_provider/path_provider.dart';

import '../data/models.dart';
import 'voice_import.dart';
import 'voice_lines.dart';

/// What the Settings page shows about the imported lines.
class VoiceStatus {
  const VoiceStatus({required this.heroes, required this.lines, this.importedAt});
  final int heroes;
  final int lines;
  final DateTime? importedAt;

  bool get imported => lines > 0;
}

class VoicePlayer extends ChangeNotifier {
  VoicePlayer._();
  static final instance = VoicePlayer._();

  bool enabled = true;
  double volume = 0.7;

  VoiceIndex _index = const {};
  String? _dir;
  DateTime? _importedAt;
  GameData? _data;

  /// Ability key -> lines, worked out per hero on first use.
  final _abilityLines = <String, Map<String, List<String>>>{};
  final _lastPlayed = <String, String>{};
  final _random = Random();

  /// Audio engine start-up, shared by clicks that arrive before it's done.
  /// (flutter_soloud plays through FFI: audioplayers' Windows plugin sent
  /// events from a background thread, which crashed the app.)
  Future<void>? _init;
  SoundHandle? _current;
  int _request = 0;

  VoiceStatus get status => VoiceStatus(
        heroes: _index.length,
        lines: _index.values.fold(0, (n, h) => n + h.values.fold(0, (m, l) => m + l.length)),
        importedAt: _importedAt,
      );

  Future<String> _voiceDir() async {
    final base = await getApplicationSupportDirectory();
    return '${base.path}${Platform.pathSeparator}voice';
  }

  Future<void>? _firstLoad;

  /// [load], once: for startup, and for callers that need the status.
  Future<void> ensureLoaded() => _firstLoad ??= load();

  /// Reads the imported index, if there is one. Cheap; safe to call again.
  Future<void> load() async {
    try {
      final dir = await _voiceDir();
      final file = File('$dir${Platform.pathSeparator}index.json');
      if (!await file.exists()) {
        _index = const {};
      } else {
        final json = jsonDecode(await file.readAsString());
        _index = parseVoiceIndex(json);
        _importedAt = json is Map ? DateTime.tryParse('${json['importedAt']}') : null;
      }
      _dir = dir;
    } catch (e) {
      debugPrint('Tome: could not read voice lines: $e');
      _index = const {};
    }
    _abilityLines.clear();
    notifyListeners();
  }

  /// The game data, for matching abilities to their lines.
  void attach(GameData data) {
    _data = data;
    _abilityLines.clear();
  }

  /// Plays a random selection line for [heroKey] (for heroes who don't
  /// speak, one of their vocal sounds).
  Future<void> playHero(String heroKey) {
    final c = _index[heroKey];
    return _play(heroKey, c?['spawn'] ?? c?['sounds']);
  }

  /// Plays a random line for [abilityKey], or one of its hero's generic
  /// casting lines when the ability has none of its own (for heroes who
  /// don't speak, one of their vocal sounds).
  Future<void> playAbility(String abilityKey) {
    final data = _data;
    final hero = data?.abilities[abilityKey]?.heroKey;
    if (data == null || hero == null) return Future.value();
    final categories = _index[hero];
    if (categories == null) return Future.value();
    final byAbility = _abilityLines.putIfAbsent(
      hero,
      () => matchAbilityLines(hero, categories, voiceAbilities(data, hero)),
    );
    return _play(hero, byAbility[abilityKey] ?? categories['cast'] ?? categories['sounds']);
  }

  Future<void> _play(String hero, List<String>? files) async {
    final dir = _dir;
    if (!enabled || dir == null || files == null || files.isEmpty) return;
    // Random, but not the same line twice in a row.
    var file = files[_random.nextInt(files.length)];
    if (files.length > 1 && file == _lastPlayed[hero]) {
      file = files[(files.indexOf(file) + 1 + _random.nextInt(files.length - 1)) % files.length];
    }
    _lastPlayed[hero] = file;
    final request = ++_request;
    try {
      final soloud = SoLoud.instance;
      if (!soloud.isInitialized) await (_init ??= soloud.init());
      // A new click cuts off the previous line.
      final current = _current;
      _current = null;
      if (current != null && soloud.getIsValidVoiceHandle(current)) await soloud.stop(current);
      final source = await soloud.loadFile(
        '$dir${Platform.pathSeparator}$hero${Platform.pathSeparator}$file',
        autoDispose: true, // freed when it finishes playing
      );
      if (request != _request) {
        // Clicked again while this was loading: play the newer one only.
        await soloud.disposeSource(source);
        return;
      }
      _current = soloud.play(source, volume: volume);
    } catch (e) {
      debugPrint('Tome: could not play $file: $e');
    }
  }

  /// Copies voice lines from the installed Dota 2 into Tome's folder,
  /// replacing any earlier import. Throws a [VoiceImportException] with a
  /// message for the user when it can't.
  Future<VoiceImportResult> importFromDota({
    required Set<String> heroKeys,
    void Function(int done, int total)? onProgress,
  }) async {
    final archive = await findDotaArchive();
    if (archive == null) {
      throw const VoiceImportException(
          "Couldn't find Dota 2. Tome looks in your Steam libraries for "
          'steamapps\\common\\dota 2 beta.');
    }
    final VoiceImportResult result;
    try {
      result = await importVoiceLines(
        archive: archive,
        voiceDir: await _voiceDir(),
        heroKeys: heroKeys,
        onProgress: onProgress,
      );
    } catch (e) {
      debugPrint('Tome: voice import failed: $e');
      throw VoiceImportException('The import failed: $e');
    }
    await load();
    return result;
  }
}

class VoiceImportException implements Exception {
  const VoiceImportException(this.message);
  final String message;

  @override
  String toString() => message;
}
