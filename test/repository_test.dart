// The daily data check downloads only files that changed (ETags and "304
// Not Modified"). Run with: flutter test
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tome/data/repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized(); // the bundled data

  late Directory dir;
  late Map<String, String> remote; // file -> body on "GitHub"
  late List<(String, String?)> asked; // (file, If-None-Match)
  late int bodies; // files actually sent
  late DateTime valveReleased; // Valve's newest patch, "7.42a"
  late DateTime? dataCommitted; // dotaconstants' last data commit
  late int heroFeedRequests;
  late List<String> notesAsked; // patch notes asked for, by version
  late List<String> olderPatches; // in Valve's list before 7.42
  late bool notesOnline; // Valve answers patch notes requests

  String etagOf(String body) => '"${body.hashCode}"';

  setUp(() {
    valveReleased = DateTime.utc(2026, 11, 25);
    dataCommitted = DateTime.utc(2026, 11, 18);
    heroFeedRequests = 0;
    notesAsked = [];
    olderPatches = [];
    notesOnline = false;
    dir = Directory.systemTemp.createTempSync('tome_repo_test');
    remote = {
      for (final f in ['heroes', 'items', 'abilities', 'hero_abilities', 'patch', 'aghs_desc', 'ability_ids'])
        f: File('assets/data/$f.json').readAsStringSync(),
    };
    asked = [];
    bodies = 0;
  });
  tearDown(() => dir.deleteSync(recursive: true));

  DataRepository repo() => DataRepository(
        dataDir: () async => dir,
        client: MockClient((req) async {
          final path = req.url.path;
          if (path.endsWith('/patchnoteslist')) {
            return http.Response(
                jsonEncode({
                  'patches': [
                    for (final (i, name) in olderPatches.indexed)
                      {'patch_number': name, 'patch_timestamp': DateTime.utc(2026, 1, 1 + i).millisecondsSinceEpoch ~/ 1000},
                    {'patch_number': '7.42', 'patch_timestamp': DateTime.utc(2026, 11, 18).millisecondsSinceEpoch ~/ 1000},
                    {'patch_number': '7.42a', 'patch_timestamp': valveReleased.millisecondsSinceEpoch ~/ 1000},
                  ],
                }),
                200);
          }
          if (path.endsWith('/commits')) {
            final date = dataCommitted;
            if (date == null) return http.Response('', 403); // GitHub's rate limit
            return http.Response(
                jsonEncode([
                  {
                    'commit': {
                      'committer': {'date': date.toIso8601String()},
                    },
                  },
                ]),
                200);
          }
          if (path.endsWith('/patchnotes')) {
            final v = req.url.queryParameters['version']!;
            notesAsked.add(v);
            if (!notesOnline) return http.Response('', 503);
            return http.Response(jsonEncode({'patch_number': v, 'patch_timestamp': 0, 'heroes': [], 'items': []}), 200);
          }
          if (path.endsWith('/herodata')) {
            heroFeedRequests++;
            return http.Response('', 404); // the stats themselves: hero_stats_test.dart
          }
          final f = path.split('/').last.replaceAll('.json', '');
          final body = remote[f]!;
          final tag = req.headers['If-None-Match'];
          asked.add((f, tag));
          if (tag == etagOf(body)) return http.Response('', 304);
          bodies++;
          return http.Response.bytes(utf8.encode(body), 200, headers: {'etag': etagOf(body)});
        }),
      );

  bool saved(String f) => File('${dir.path}/$f.json').existsSync();

  test('no change from the bundled data: nothing saved', () async {
    expect(await repo().checkForUpdates(force: true), isFalse);
    expect(asked.every((a) => a.$2 == null), isTrue); // nothing to compare with yet
    expect(saved('heroes'), isFalse);
  });

  test('a change downloads the data; the next check sends ETags and gets 304s', () async {
    remote['items'] = remote['items']!.replaceFirst('{', '{"new_item":{"dname":"New Item"},');
    expect(await repo().checkForUpdates(force: true), isTrue);
    expect(saved('items') && saved('heroes'), isTrue);
    expect(bodies, 7);

    asked.clear();
    bodies = 0;
    expect(await repo().checkForUpdates(force: true), isFalse);
    expect(asked, hasLength(7));
    expect(asked.every((a) => a.$2 != null), isTrue); // every file asked "changed since?"
    expect(bodies, 0); // and none sent again
  });

  test('only the file that changed is downloaded again', () async {
    remote['patch'] = remote['patch']!.replaceFirst('[', '[{"patch":"9.99"},');
    await repo().checkForUpdates(force: true);
    bodies = 0;

    remote['abilities'] = remote['abilities']!.replaceFirst('{', '{"new_ability":{"dname":"New"},');
    expect(await repo().checkForUpdates(force: true), isTrue);
    expect(bodies, 1);
    expect(File('${dir.path}/abilities.json').readAsStringSync(), contains('new_ability'));
    // The others are still there, unchanged.
    expect(File('${dir.path}/patch.json').readAsStringSync(), contains('9.99'));
  });

  test('the message says what a check brought', () {
    final now = DateTime(2026, 12, 2, 1);
    final fresh = DataStatus(usingDownloaded: true, patch: '7.42', lastUpdated: now.subtract(const Duration(seconds: 20)));
    expect(updatedMessage(fresh, now: now), 'Updated to patch 7.42 data');
    // The game data is from an earlier day: only Valve's notes or stats came.
    final old = DataStatus(usingDownloaded: true, patch: '7.42', lastUpdated: DateTime(2026, 11, 23));
    expect(updatedMessage(old, now: now), 'Updated patch notes and hero stats from Valve');
  });

  group('patch notes', () {
    setUp(() => notesOnline = true);

    List<String> saved() => [
          for (final f in Directory('${dir.path}/patch_notes').listSync())
            f.uri.pathSegments.last.replaceAll('.json', ''),
        ]..sort();

    test('the last 5 patches are kept, and loaded with the data', () async {
      olderPatches = ['7.41c', '7.41d', '7.41e', '7.41f'];
      expect(await repo().checkForUpdates(force: true), isTrue); // new notes: reload
      expect(saved(), ['7.41d', '7.41e', '7.41f', '7.42', '7.42a']);
      final data = await repo().load();
      expect([for (final p in data.patchNotes) p.patch], hasLength(5));
    });

    test('new notes count even when GitHub fails, so the app reloads them', () async {
      remote.remove('heroes'); // the data download throws
      expect(await repo().checkForUpdates(force: true), isTrue);
      expect(saved(), ['7.42', '7.42a']);
    });

    test('only the newest is downloaded again; a new patch drops the oldest', () async {
      olderPatches = ['7.41e', '7.41f'];
      await repo().checkForUpdates(force: true);
      notesAsked.clear();
      expect(await repo().checkForUpdates(force: true), isFalse); // nothing changed
      expect(notesAsked, ['7.42a']); // Valve may still fix its newest notes

      olderPatches = ['7.41c', '7.41d', '7.41e', '7.41f'];
      notesAsked.clear();
      await repo().checkForUpdates(force: true);
      expect(notesAsked, ['7.41d', '7.42a']); // 7.41c is too old to keep
      expect(saved(), ['7.41d', '7.41e', '7.41f', '7.42', '7.42a']);
    });
  });

  group("Valve's patch list", () {
    // Saved hero stats, fetched before 7.42a came out.
    void savedStats(DateTime fetched) {
      final f = File('${dir.path}/hero_stats.json')..writeAsStringSync('{}');
      f.setLastModifiedSync(fetched);
    }

    test('a patch newer than the data: shown, and hero stats fetched again', () async {
      savedStats(DateTime.utc(2026, 11, 20));
      expect(await repo().checkForUpdates(force: true), isFalse); // Valve's feed fails here
      expect(heroFeedRequests, greaterThan(0));
      final s = await repo().status();
      expect(s.newerPatch, '7.42a');
      expect(s.newerPatchReleased, valveReleased);
    });

    test('data updated after the patch: nothing shown, stats kept', () async {
      dataCommitted = DateTime.utc(2026, 11, 27);
      savedStats(DateTime.utc(2026, 11, 26));
      await repo().checkForUpdates(force: true);
      expect(heroFeedRequests, 0);
      expect((await repo().status()).newerPatch, isNull);
    });

    test("without GitHub's date Tome doesn't guess", () async {
      dataCommitted = null;
      savedStats(DateTime.utc(2026, 11, 26));
      await repo().checkForUpdates(force: true);
      expect((await repo().status()).newerPatch, isNull);
    });

    test('the newest patch by date', () {
      final p = latestValvePatch({
        'patches': [
          {'patch_number': '7.42a', 'patch_timestamp': 200},
          {'patch_number': '7.42', 'patch_timestamp': 100},
          {'patch_number': 'broken'},
        ],
      });
      expect(p?.name, '7.42a');
      expect(latestValvePatch({'success': false}), isNull);
    });
  });

  test('once a day unless forced', () async {
    remote['items'] = remote['items']!.replaceFirst('{', '{"x":{"dname":"X"},');
    await repo().checkForUpdates(force: true);
    asked.clear();
    expect(await repo().checkForUpdates(), isFalse);
    expect(asked, isEmpty);
  });
}
