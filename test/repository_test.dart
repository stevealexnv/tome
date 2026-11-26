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

  String etagOf(String body) => '"${body.hashCode}"';

  setUp(() {
    valveReleased = DateTime.utc(2026, 11, 25);
    dataCommitted = DateTime.utc(2026, 11, 18);
    heroFeedRequests = 0;
    dir = Directory.systemTemp.createTempSync('tome_repo_test');
    remote = {
      for (final f in ['heroes', 'items', 'abilities', 'hero_abilities', 'patch', 'aghs_desc'])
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
    expect(bodies, 6);

    asked.clear();
    bodies = 0;
    expect(await repo().checkForUpdates(force: true), isFalse);
    expect(asked, hasLength(6));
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
