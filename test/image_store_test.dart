// Image cache tests. Run with: flutter test
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tome/data/image_store.dart';
import 'package:tome/data/models.dart';

/// A stand-in for Valve's CDN. Paths containing "missing" are 404s and
/// "down" fails with 503; anything else is an image, dated [defaultDate]
/// unless set in [images]. Honors If-Modified-Since like the real one.
class FakeCdn {
  static final defaultDate = DateTime.utc(2024, 12, 4, 1, 50, 24);
  final images = <String, (List<int>, DateTime)>{};
  final requests = <http.BaseRequest>[];

  late final client = MockClient((req) async {
    requests.add(req);
    final path = req.url.path;
    if (path.contains('down')) return http.Response('', 503);
    final image = images[path] ?? (path.contains('missing') ? null : ([1, 2, 3], defaultDate));
    if (image == null) return http.Response('', 404);
    final since = req.headers['if-modified-since'];
    if (since != null && !image.$2.isAfter(HttpDate.parse(since))) return http.Response('', 304);
    return http.Response.bytes(image.$1, 200, headers: {'last-modified': HttpDate.format(image.$2)});
  });

  int get conditional => requests.where((r) => r.headers.containsKey('if-modified-since')).length;
}

const _base = 'https://cdn.example.com';

void main() {
  late Directory dir;
  late FakeCdn cdn;
  var now = DateTime.utc(2026, 11, 21);
  setUp(() {
    dir = Directory.systemTemp.createTempSync('tome_images_');
    cdn = FakeCdn();
    now = DateTime.utc(2026, 11, 21);
  });
  tearDown(() => dir.deleteSync(recursive: true));

  ImageStore store() => ImageStore(directory: dir, client: cdn.client, now: () => now);
  File saved(String name) => File('${dir.path}/$name');
  const timeout = Duration(seconds: 5);

  group('bytes()', () {
    test('downloads once, saves with the CDN date, then reads from disk', () async {
      // Regression: this future used to wait on itself and never complete.
      expect(await store().bytes('$_base/heroes/axe.png').timeout(timeout), [1, 2, 3]);
      expect(saved('heroes_axe.png').lastModifiedSync().toUtc(), FakeCdn.defaultDate);

      expect(await store().bytes('$_base/heroes/axe.png').timeout(timeout), [1, 2, 3]);
      expect(cdn.requests, hasLength(1)); // second read came from disk
    });

    test('a 404 is remembered, so it is not asked for again', () async {
      const url = '$_base/missing.png';
      await expectLater(store().bytes(url), throwsA(isA<NotOnCdn>()));
      await expectLater(store().bytes(url), throwsA(isA<NotOnCdn>()));
      expect(cdn.requests, hasLength(1));
    });

    test('other failures save nothing and are retried later', () async {
      const url = '$_base/down.png';
      await expectLater(store().bytes(url), throwsA(isA<HttpException>()));
      expect(dir.listSync(), isEmpty);
      await expectLater(store().bytes(url), throwsA(isA<HttpException>()));
      expect(cdn.requests, hasLength(2));
    });
  });

  group('refresh() downloading', () {
    test('saves every missing image and skips saved ones', () async {
      final s = store();
      await s.bytes('$_base/a.png');
      cdn.requests.clear();
      final urls = [for (var i = 0; i < 20; i++) '$_base/img$i.png', '$_base/a.png'];
      await s.refresh(urls).timeout(timeout);
      expect(cdn.requests, hasLength(20));
      expect(dir.listSync().whereType<File>().where((f) => f.path.endsWith('.png')), hasLength(21));
    });

    test('keeps going past 404s, but stops when offline', () async {
      await store().refresh([for (var i = 0; i < 30; i++) '$_base/missing$i.png']);
      expect(cdn.requests, hasLength(30)); // 404s don't count as offline

      cdn.requests.clear();
      await store().refresh([for (var i = 0; i < 30; i++) '$_base/down$i.png']);
      expect(cdn.requests.length, lessThan(30)); // gave up early
    });
  });

  group('refresh() re-checking', () {
    final urls = ['$_base/heroes/axe.png', '$_base/heroes/lina.png'];

    test('the first run only starts the 30-day clock', () async {
      await store().refresh(urls);
      expect(cdn.requests, hasLength(2)); // the two downloads, no re-check
      cdn.requests.clear();
      await store().refresh(urls);
      expect(cdn.requests, isEmpty);
    });

    test('after a data update, unchanged images cost one 304 each', () async {
      await store().refresh(urls);
      cdn.requests.clear();
      await store().refresh(urls, dataChanged: true);
      expect(cdn.conditional, 2);
      expect(saved('heroes_axe.png').readAsBytesSync(), [1, 2, 3]);
    });

    test('redrawn art replaces the saved copy and is reported', () async {
      final s = store();
      final replaced = <String>[];
      s.onReplaced = replaced.addAll;
      await s.refresh(urls);

      final redrawn = DateTime.utc(2026, 11, 18, 21, 28);
      cdn.images['/heroes/axe.png'] = ([9, 9], redrawn);
      await s.refresh(urls, dataChanged: true);

      expect(saved('heroes_axe.png').readAsBytesSync(), [9, 9]);
      expect(saved('heroes_axe.png').lastModifiedSync().toUtc(), redrawn);
      expect(replaced, ['$_base/heroes/axe.png']);
      expect(saved('heroes_lina.png').readAsBytesSync(), [1, 2, 3]);
    });

    test('runs on its own once 30 days have passed', () async {
      await store().refresh(urls);
      cdn.requests.clear();

      now = now.add(const Duration(days: 29));
      await store().refresh(urls);
      expect(cdn.requests, isEmpty);

      now = now.add(const Duration(days: 2));
      await store().refresh(urls);
      expect(cdn.conditional, 2);

      cdn.requests.clear();
      await store().refresh(urls); // clock restarted
      expect(cdn.requests, isEmpty);
    });

    test('a 404 marker is asked again, and saved once the image exists', () async {
      const url = '$_base/abilities/missing_innate.png';
      await store().refresh([url]);
      expect(saved('abilities_missing_innate.png').lengthSync(), 0);

      cdn.images['/abilities/missing_innate.png'] = ([4, 5], DateTime.utc(2026, 11, 19));
      await store().refresh([url], dataChanged: true);
      expect(saved('abilities_missing_innate.png').readAsBytesSync(), [4, 5]);
    });

    test('an image gone from the CDN keeps its saved copy', () async {
      await store().refresh(['$_base/items/old.png']);
      // Same folder, but now the CDN answers 404 for everything.
      final cdnWithout = ImageStore(
        directory: dir,
        client: MockClient((_) async => http.Response('', 404)),
        now: () => now,
      );
      await cdnWithout.refresh(['$_base/items/old.png'], dataChanged: true);
      expect(saved('items_old.png').readAsBytesSync(), [1, 2, 3]);
    });
  });

  test('cache file names are flat and filesystem-safe', () {
    expect(
      ImageStore.fileNameFor('https://cdn.cloudflare.steamstatic.com/apps/dota2/images/dota_react/heroes/antimage.png'),
      'apps_dota2_images_dota_react_heroes_antimage.png',
    );
    // A query is kept, so a versioned URL gets its own file.
    expect(ImageStore.fileNameFor('$_base/items/blink.png?t=123'), 'items_blink.png_t_123');
    // A trailing bare '?' is dropped.
    expect(ImageStore.fileNameFor('$_base/items/blink.png?'), 'items_blink.png');
  });

  test('latestPatch picks the highest id', () {
    expect(latestPatch([
      {'name': '7.41', 'date': '2026-03-24', 'id': 60},
      {'name': '7.42', 'date': '2026-11-18', 'id': 61},
      {'name': '7.40', 'date': '2025-12-16', 'id': 59},
    ]), '7.42');
    expect(latestPatch(null), isNull);
    expect(latestPatch({'not': 'a list'}), isNull);
  });

  test('bundled data has a patch and lists every image once, all with distinct files', () {
    Object? read(String f) => jsonDecode(File('assets/data/$f.json').readAsStringSync());
    final data = GameData.fromRaw(
      heroesJson: read('heroes') as Map<String, dynamic>,
      itemsJson: read('items') as Map<String, dynamic>,
      abilitiesJson: read('abilities') as Map<String, dynamic>,
      heroAbilitiesJson: read('hero_abilities') as Map<String, dynamic>,
      patchJson: read('patch'),
    );
    expect(data.patch, matches(RegExp(r'^\d+\.\d+$')));
    final urls = data.imageUrls.toSet();
    expect(urls.length, greaterThan(data.heroes.length + data.items.length));
    expect(urls.every((u) => u.startsWith('https://')), isTrue);
    // Two different URLs must never share a cache file.
    expect(urls.map(ImageStore.fileNameFor).toSet().length, urls.length);
  });
}
