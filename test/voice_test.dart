// Voice line import and matching. Run with: flutter test
// Uses small archives built here; never reads a real Dota 2 install.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:tome/data/models.dart';
import 'package:tome/settings/settings_store.dart';
import 'package:tome/voice/voice_lines.dart';
import 'package:tome/voice/vpk.dart';
import 'package:tome/voice/voice_import.dart';

/// A compiled Source 2 sound: resource header, one block, then [audio].
Uint8List vsnd(List<int> audio) {
  final b = BytesBuilder();
  void u32(int v) => b.add((ByteData(4)..setUint32(0, v, Endian.little)).buffer.asUint8List());
  void u16(int v) => b.add((ByteData(2)..setUint16(0, v, Endian.little)).buffer.asUint8List());
  u32(32); // file size: where the audio starts
  u16(12); // header version
  u16(5); // resource version
  u32(8); // blocks start 8 bytes after this field (at 16)
  u32(1); // one block
  b.add(ascii.encode('DATA'));
  u32(8); // block data 8 bytes after this field (at 28)
  u32(4); // block size
  b.add([0, 0, 0, 0]); // block data
  b.add(audio);
  return b.toBytes();
}

const mp3 = [0xFF, 0xFB, 0x90, 0x44, 1, 2, 3, 4];

/// An older compiled sound: bare 16-bit PCM after a DATA block describing
/// it. Version 4 (Marci) states rate, format and channels in its first four
/// bytes; version 1 (Io) packs them into bits, given here as [packed].
Uint8List vsndV4(List<int> pcm, {int rate = 44100, int channels = 1, int? sizeField, int? packed}) {
  final samples = pcm.length ~/ (2 * channels);
  final data = ByteData(68);
  if (packed != null) {
    data.setUint32(0, packed, Endian.little);
  } else {
    data
      ..setUint16(0, rate, Endian.little)
      ..setUint8(2, 0) // 16-bit PCM
      ..setUint8(3, channels);
  }
  data
    ..setInt32(4, -1, Endian.little)
    ..setUint32(8, samples, Endian.little)
    ..setFloat32(12, samples / rate, Endian.little) // duration
    ..setUint32(28, sizeField ?? pcm.length, Endian.little);
  final b = BytesBuilder();
  void u32(int v) => b.add((ByteData(4)..setUint32(0, v, Endian.little)).buffer.asUint8List());
  void u16(int v) => b.add((ByteData(2)..setUint16(0, v, Endian.little)).buffer.asUint8List());
  u32(28 + 68); // file size: where the audio starts
  u16(12);
  u16(4);
  u32(8); // blocks at 16
  u32(1);
  b.add(ascii.encode('DATA'));
  u32(8); // block data at 28
  u32(68);
  b.add(data.buffer.asUint8List());
  b.add(pcm);
  return b.toBytes();
}

/// A VPK v2 directory with every file stored in the directory itself.
Uint8List vpkDir(Map<String, Uint8List> files) {
  final tree = BytesBuilder();
  final data = BytesBuilder();
  void str(String s) => tree.add([...utf8.encode(s), 0]);
  void u32(int v) => tree.add((ByteData(4)..setUint32(0, v, Endian.little)).buffer.asUint8List());
  void u16(int v) => tree.add((ByteData(2)..setUint16(0, v, Endian.little)).buffer.asUint8List());
  // ext -> path -> name
  final byExt = <String, Map<String, Map<String, Uint8List>>>{};
  files.forEach((full, bytes) {
    final dot = full.lastIndexOf('.'), slash = full.lastIndexOf('/');
    byExt.putIfAbsent(full.substring(dot + 1), () => {})
        .putIfAbsent(full.substring(0, slash), () => {})[full.substring(slash + 1, dot)] = bytes;
  });
  byExt.forEach((ext, paths) {
    str(ext);
    paths.forEach((path, names) {
      str(path);
      names.forEach((name, bytes) {
        str(name);
        u32(0); // crc
        u16(0); // preload
        u16(VpkEntry.inDirectory);
        u32(data.length);
        u32(bytes.length);
        u16(0xffff);
        data.add(bytes);
      });
      str('');
    });
    str('');
  });
  str('');
  final t = tree.toBytes();
  final header = ByteData(28)
    ..setUint32(0, 0x55aa1234, Endian.little)
    ..setUint32(4, 2, Endian.little)
    ..setUint32(8, t.length, Endian.little)
    ..setUint32(12, data.length, Endian.little);
  return Uint8List.fromList([...header.buffer.asUint8List(), ...t, ...data.toBytes()]);
}

void main() {
  group('archive reading', () {
    test('lists entries and reads them back', () {
      final dir = Directory.systemTemp.createTempSync('tome_vpk_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final path = '${dir.path}/pak01_dir.vpk';
      File(path).writeAsBytesSync(vpkDir({
        'sounds/vo/axe/axe_spawn_01.vsnd_c': vsnd(mp3),
        'sounds/vo/axe/axe_spawn_02.vsnd_c': vsnd([...mp3, 9]),
        'scripts/x.txt': Uint8List.fromList(utf8.encode('hello')),
      }));
      final vpk = Vpk.open(path);
      expect(vpk.entries.map((e) => '${e.path}/${e.name}.${e.ext}'), containsAll([
        'sounds/vo/axe/axe_spawn_01.vsnd_c',
        'sounds/vo/axe/axe_spawn_02.vsnd_c',
        'scripts/x.txt',
      ]));
      final txt = vpk.entries.firstWhere((e) => e.ext == 'txt');
      expect(utf8.decode(vpk.read(txt)), 'hello');
      final spawn2 = vpk.entries.firstWhere((e) => e.name == 'axe_spawn_02');
      expect(extractSoundAudio(vpk.read(spawn2))!.bytes, [...mp3, 9]);
    });

    test('rejects files that are not VPK directories', () {
      expect(() => Vpk.parse('x', Uint8List.fromList(List.filled(40, 0))), throwsFormatException);
    });
  });

  group('sound extraction', () {
    test('MP3 after the resource blocks is returned as mp3', () {
      final a = extractSoundAudio(vsnd(mp3))!;
      expect(a.extension, 'mp3');
      expect(a.bytes, mp3);
    });

    test('older files with bare PCM get a WAV header', () {
      final pcm = [1, 0, 1, 0, 0xFF, 0x7F, 0, 0x80]; // 4 mono samples
      final a = extractSoundAudio(vsndV4(pcm))!;
      expect(a.extension, 'wav');
      final w = ByteData.sublistView(a.bytes);
      expect(ascii.decode(a.bytes.sublist(0, 4)), 'RIFF');
      expect(ascii.decode(a.bytes.sublist(8, 16)), 'WAVEfmt ');
      expect(w.getUint16(22, Endian.little), 1); // channels
      expect(w.getUint32(24, Endian.little), 44100);
      expect(w.getUint16(34, Endian.little), 16); // bits
      expect(w.getUint32(40, Endian.little), pcm.length);
      expect(a.bytes.sublist(44), pcm);
      expect(w.getUint32(4, Endian.little), a.bytes.length - 8);
    });

    test('the oldest files (packed info, like Io) get their rate from the duration', () {
      // Io's real first four bytes; 22050 Hz mono.
      final pcm = List.filled(22050 * 2, 1); // one second
      final a = extractSoundAudio(vsndV4(pcm, rate: 22050, packed: 0x158894C1))!;
      final w = ByteData.sublistView(a.bytes);
      expect(a.extension, 'wav');
      expect(w.getUint32(24, Endian.little), 22050);
      expect(w.getUint16(22, Endian.little), 1);
    });

    test('stereo is told apart by the size', () {
      final pcm = List.filled(44100 * 4, 0); // one second, 2 channels
      final w = ByteData.sublistView(extractSoundAudio(vsndV4(pcm, channels: 2))!.bytes);
      expect(w.getUint16(22, Endian.little), 2);
      expect(w.getUint32(28, Endian.little), 44100 * 4); // bytes per second
    });

    test('older files whose sizes disagree are skipped', () {
      expect(extractSoundAudio(vsndV4([1, 0, 1, 0], sizeField: 99)), isNull);
      expect(extractSoundAudio(vsndV4([1, 0, 1])), isNull); // odd byte count
    });

    test('WAV is kept as wav; anything else is skipped', () {
      expect(extractSoundAudio(vsnd(ascii.encode('RIFF....WAVE')))!.extension, 'wav');
      expect(extractSoundAudio(vsnd([1, 2, 3, 4, 5, 6])), isNull);
      expect(extractSoundAudio(Uint8List(10)), isNull);
    });
  });

  group('choosing lines', () {
    VpkEntry e(String path, String name) => VpkEntry(
          path: path, name: name, ext: 'vsnd_c', archive: 0, offset: 0, length: 1, preload: Uint8List(0));

    test('keeps spawn, cast and ability lines from every voice set, mixed', () {
      final picked = selectVoiceLines([
        e('sounds/vo/axe', 'axe_spawn_01'),
        e('sounds/vo/axe', 'axe_spawn_02'),
        e('sounds/vo/axe', 'axe_cast_01'),
        e('sounds/vo/axe', 'axe_ability_berserk_01'),
        e('sounds/vo/axe', 'axe_ability_failure_01'), // not tied to an ability
        e('sounds/vo/axe', 'axe_kill_01'), // not played by Tome
        e('sounds/vo/axe', 'auto_axe_spawn_01'), // duplicate of the main set
        e('sounds/vo/axe', 'auto_axe_ability_berserk_01'),
        e('sounds/vo/axe', 'jung_axe_spawn_01'), // alternate voice: mixed in
        e('sounds/vo/axe', 'jung_axe_ability_berserk_01'),
        e('sounds/vo/announcer', 'announcer_spawn_01'), // not a hero
      ], {'axe'});
      expect(picked.keys, ['axe']);
      expect(picked['axe']!.map((k, v) => MapEntry(k, v.map((x) => x.name).toList())), {
        'spawn': ['axe_spawn_01', 'axe_spawn_02', 'jung_axe_spawn_01'],
        'cast': ['axe_cast_01'],
        'ability_berserk': ['axe_ability_berserk_01', 'jung_axe_ability_berserk_01'],
      });
    });

    test('voice sets with overlapping names stay apart; numbered abilities', () {
      final picked = selectVoiceLines([
        e('sounds/vo/dragon_knight', 'drag_spawn_01'),
        e('sounds/vo/dragon_knight', 'dragon_spawn_01'), // dragon form
        e('sounds/vo/dragon_knight', 'dragon_ability_breathefire_01'),
        e('sounds/vo/pangolin', 'pangolin_spawn_01'),
        e('sounds/vo/pangolin', 'pangolin_ability1_01'),
        e('sounds/vo/pangolin', 'pangolin_ability4_02'),
      ], {'dragon_knight', 'pangolier'});
      expect(picked['dragon_knight']!['spawn']!.map((x) => x.name), ['drag_spawn_01', 'dragon_spawn_01']);
      expect(picked['dragon_knight']!['ability_breathefire']!.map((x) => x.name), ['dragon_ability_breathefire_01']);
      expect(picked['pangolier']!.keys.toSet(), {'spawn', 'ability_1', 'ability_4'});
    });

    test("an ability named spawn doesn't mix with the selection lines", () {
      // Broodmother's Spawn Spiderlings.
      final picked = selectVoiceLines([
        e('sounds/vo/broodmother', 'broo_spawn_01'),
        e('sounds/vo/broodmother', 'broo_ability_spawn_01'),
      ], {'broodmother'});
      expect(picked['broodmother']!.map((k, v) => MapEntry(k, v.map((x) => x.name).toList())), {
        'spawn': ['broo_spawn_01'],
        'ability_spawn': ['broo_ability_spawn_01'],
      });
    });

    test('maps renamed folders', () {
      final picked = selectVoiceLines([
        e('sounds/vo/outworld_destroyer', 'outworld_destroyer_spawn_01'),
        e('sounds/vo/pangolin', 'pangolin_spawn_01'),
        e('sounds/vo/crystalmaiden', 'cm_spawn_01'),
      ], {'obsidian_destroyer', 'pangolier', 'crystal_maiden'});
      expect(picked.keys.toSet(), {'obsidian_destroyer', 'pangolier', 'crystal_maiden'});
    });

    test("heroes who don't speak get all their vocal sounds", () {
      final picked = selectVoiceLines([
        e('sounds/vo/marci', 'marci_laugh_01'),
        e('sounds/vo/marci', 'marci_move_01'),
        e('sounds/vo/wisp', 'move_01'), // Io's files have no hero prefix
        e('sounds/vo/wisp', 'auto_move_01'), // duplicates are still skipped
      ], {'marci', 'wisp'});
      expect(picked.map((h, c) => MapEntry(h, c.map((k, v) => MapEntry(k, v.map((x) => x.name).toList())))), {
        'marci': {'sounds': ['marci_laugh_01', 'marci_move_01']},
        'wisp': {'sounds': ['move_01']},
      });
    });
  });

  group('matching ability lines', () {
    late GameData data;
    setUpAll(() {
      Object? read(String f) => jsonDecode(File('assets/data/$f.json').readAsStringSync());
      data = GameData.fromRaw(
        heroesJson: read('heroes') as Map<String, dynamic>,
        itemsJson: read('items') as Map<String, dynamic>,
        abilitiesJson: read('abilities') as Map<String, dynamic>,
        heroAbilitiesJson: read('hero_abilities') as Map<String, dynamic>,
        aghsJson: read('aghs_desc'),
      );
    });

    Map<String, List<String>> match(String hero, List<String> categories) => matchAbilityLines(
          hero,
          {for (final c in categories) (c == 'spawn' || c == 'cast') ? c : 'ability_$c': ['$c.mp3']},
          voiceAbilities(data, hero),
        ).map((k, v) => MapEntry(data.abilities[k]!.name, v));

    test('exact, prefix and inside-the-name matches', () {
      expect(match('axe', ['berserk', 'battlehunger', 'cullingblade']), {
        "Berserker's Call": ['berserk.mp3'],
        'Battle Hunger': ['battlehunger.mp3'],
        'Culling Blade': ['cullingblade.mp3'],
      });
      expect(match('pudge', ['hook'])['Meat Hook'], ['hook.mp3']);
      expect(match('puck', ['rift'])['Waning Rift'], ['rift.mp3']);
    });

    test('abbreviations and numbered names', () {
      expect(match('huskar', ['brnspear'])['Burning Spear'], ['brnspear.mp3']);
      expect(match('viper', ['viprstrik'])['Viper Strike'], ['viprstrik.mp3']);
    });

    test('numbered lines go to the ability in that slot', () {
      expect(match('pangolier', ['1', '4']), {
        'Swashbuckle': ['1.mp3'],
        'Rolling Thunder': ['4.mp3'],
      });
      // Snapfire's Spit Out (from Aghanim's) doesn't take a slot.
      expect(match('snapfire', ['4']), {'Mortimer Kisses': ['4.mp3']});
      expect(match('pangolier', ['9']), isEmpty);
    });

    test('names of removed abilities and generic categories match nothing', () {
      expect(match('lich', ['icefrog']), isEmpty);
      expect(match('axe', ['spawn', 'cast']), isEmpty);
    });
  });

  test('voice settings: defaults, save and load', () {
    expect(const AppSettings().voiceEnabled, isTrue);
    expect(const AppSettings().voiceVolume, 0.7);
    final s = AppSettings.fromJson(const AppSettings(voiceEnabled: false, voiceVolume: 0.3).toJson());
    expect(s.voiceEnabled, isFalse);
    expect(s.voiceVolume, 0.3);
    expect(AppSettings.fromJson({'voiceVolume': 4}).voiceVolume, 1.0);
  });

  test('the index file round-trips', () {
    final index = parseVoiceIndex(jsonDecode(jsonEncode({
      'version': 2,
      'heroes': {
        'axe': {'spawn': ['axe_spawn_01.mp3'], 'ability_berserk': ['axe_ability_berserk_01.mp3']},
      },
    })));
    expect(index['axe']!['spawn'], ['axe_spawn_01.mp3']);
    expect(index['axe']!['ability_berserk'], ['axe_ability_berserk_01.mp3']);
    expect(parseVoiceIndex('junk'), isEmpty);
  });

  test('a version 1 index (from the first import) still works', () {
    final index = parseVoiceIndex({
      'version': 1,
      'heroes': {
        'axe': {'spawn': ['s.mp3'], 'cast': ['c.mp3'], 'berserk': ['b.mp3']},
      },
    });
    expect(index['axe']!.keys.toSet(), {'spawn', 'cast', 'ability_berserk'});
  });
}
