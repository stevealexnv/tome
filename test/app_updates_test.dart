// "A newer Tome is out": GitHub's latest release compared with this
// version, at most once a day. Run with: flutter test
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tome/app_info.dart';
import 'package:tome/data/app_updates.dart';

Map<String, Object?> release(String tag, {bool prerelease = false, String? page}) => {
      'tag_name': tag,
      'html_url': page ?? 'https://github.com/$releasesRepo/releases/tag/$tag',
      'draft': false,
      'prerelease': prerelease,
      'assets': [
        {'name': 'Tome-Setup-${tag.substring(1)}.exe', 'browser_download_url': 'https://github.com/$releasesRepo/releases/download/$tag/x.exe'},
      ],
    };

void main() {
  test('versions compare as numbers', () {
    expect(compareVersions('0.4.10', '0.4.9'), greaterThan(0));
    expect(compareVersions('v1.0.0', '0.9.9'), greaterThan(0));
    expect(compareVersions('0.4', '0.4.0'), 0);
    expect(compareVersions('0.4.0+10', '0.4.0'), 0);
  });

  test('only a newer, released version from Tome\'s own repository', () {
    expect(newerRelease(release('v0.4.1'), current: '0.4.0')?.version, '0.4.1');
    expect(newerRelease(release('v0.4.1'), current: '0.4.0')?.installerUrl, endsWith('x.exe'));
    expect(newerRelease(release('v0.4.0'), current: '0.4.0'), isNull);
    expect(newerRelease(release('v0.3.9'), current: '0.4.0'), isNull);
    expect(newerRelease(release('v0.5.0', prerelease: true), current: '0.4.0'), isNull);
    // Tome only opens links into its own repository.
    expect(newerRelease(release('v0.5.0', page: 'https://example.com/tome'), current: '0.4.0'), isNull);
  });

  group('the daily check', () {
    late Directory dir;
    late Object? latest; // what GitHub answers; null = 404 (nothing published)
    late int asked;
    late bool online;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('tome_updates_test');
      latest = null;
      asked = 0;
      online = true;
    });
    tearDown(() => dir.deleteSync(recursive: true));

    AppUpdates updates() => AppUpdates(
          current: '0.4.0',
          file: () async => File('${dir.path}/app_update.json'),
          client: MockClient((req) async {
            asked++;
            if (!online) throw const SocketException('offline');
            expect(req.url.toString(), 'https://api.github.com/repos/$releasesRepo/releases/latest');
            return latest == null ? http.Response('{"message":"Not Found"}', 404) : http.Response(jsonEncode(latest), 200);
          }),
        );

    test('nothing published yet: no notice', () async {
      final u = updates();
      expect(await u.check(), isNull);
      expect(u.newer, isNull);
    });

    test('a newer release is announced once, then remembered', () async {
      latest = release('v0.4.1');
      final first = updates();
      expect((await first.check())?.version, '0.4.1'); // tell the user
      expect(first.newer?.version, '0.4.1');

      final later = updates(); // next start, same day
      expect(await later.check(), isNull); // not announced again
      expect(later.newer?.version, '0.4.1'); // still shown in Settings
      expect(asked, 1); // and GitHub not asked again today

      latest = release('v0.4.2');
      expect((await updates().check(force: true))?.version, '0.4.2'); // a newer one is announced
    });

    test('offline keeps the last answer', () async {
      latest = release('v0.4.1');
      await updates().check();
      online = false;
      final u = updates();
      await u.check(force: true);
      expect(u.newer?.version, '0.4.1');
    });
  });
}
