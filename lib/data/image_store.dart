// Disk cache for hero, item and ability images from Valve's CDN.
//
// Each image is saved to the app support folder the first time it is loaded,
// and refresh() fills in the rest in the background, so after one run every
// image loads from disk and Tome works fully offline.
//
// Saved files carry the CDN's Last-Modified date as their modified time.
// After a data update (a new patch, a letter patch or a data fix), and at
// least every 30 days, refresh() asks the CDN about each saved image with
// If-Modified-Since: unchanged images cost an empty 304, redrawn ones are
// replaced. (The CDN ignores ETags, so dates it is.)

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show debugPrint, visibleForTesting;
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

/// The CDN has no image at this URL (HTTP 404), now or when last asked.
class NotOnCdn implements Exception {
  const NotOnCdn(this.url);
  final String url;

  @override
  String toString() => 'Image not on the CDN: $url';
}

class ImageStore {
  /// Tests pass a folder, a fake client and a clock; the app uses [instance].
  @visibleForTesting
  ImageStore({Directory? directory, http.Client? client, DateTime Function()? now})
      : _client = client ?? http.Client(),
        _now = now ?? DateTime.now,
        _dir = directory == null ? null : Future.value(directory);

  static final instance = ImageStore();

  static const _timeout = Duration(seconds: 20);

  /// Requests at a time in the background: enough to finish in a minute or
  /// so, few enough not to compete with images the user is looking at.
  static const _workers = 4;

  /// Background work gives up after this many network failures in a row
  /// (likely offline). A 404 doesn't count: the CDN answered.
  static const _giveUpAfter = 10;

  /// Saved images are re-checked at least this often, even without a data
  /// update, in case Valve changes art between patches.
  static const recheckEvery = Duration(days: 30);

  /// Marks when saved images were last checked against the CDN. The leading
  /// dot keeps it apart from image names, which never start with one.
  static const _recheckStamp = '.last_recheck';

  final http.Client _client;
  final DateTime Function() _now;
  Future<Directory>? _dir;
  final _inFlight = <String, Future<Uint8List>>{};

  bool _running = false;
  Iterable<String>? _queuedUrls;
  bool _queuedDataChanged = false;

  /// Called with the URLs of images that were replaced by a newer version,
  /// so the app can drop them from its memory cache.
  void Function(List<String> urls)? onReplaced;

  Future<Directory> _imagesDir() => _dir ??= () async {
        final base = await getApplicationSupportDirectory();
        final dir = Directory('${base.path}${Platform.pathSeparator}images');
        await dir.create(recursive: true);
        return dir;
      }();

  /// The cache file name for an image URL: its path (and query, if any) as
  /// one flat, filesystem-safe name.
  static String fileNameFor(String url) {
    final uri = Uri.parse(url);
    final key = uri.query.isNotEmpty ? '${uri.path}?${uri.query}' : uri.path;
    return key.replaceFirst(RegExp(r'^/+'), '').replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
  }

  Future<File> _fileFor(String url) async => _inDir(fileNameFor(url));

  Future<File> _inDir(String name) async =>
      File('${(await _imagesDir()).path}${Platform.pathSeparator}$name');

  /// The image's bytes: from disk when saved, otherwise downloaded and saved.
  /// Throws [NotOnCdn] for images the CDN doesn't have, or another error
  /// when it can't be downloaded right now.
  Future<Uint8List> bytes(String url) {
    final pending = _inFlight[url];
    if (pending != null) return pending;
    // A block body on purpose: remove() returns this same future, and
    // whenComplete waits on a returned future, so `=>` would deadlock.
    final future = _load(url).whenComplete(() {
      _inFlight.remove(url);
    });
    _inFlight[url] = future;
    return future;
  }

  Future<Uint8List> _load(String url) async {
    final file = await _fileFor(url);
    if (await file.exists()) {
      final saved = await file.readAsBytes();
      // An empty file marks an image the CDN doesn't have (some innate
      // abilities and old items), so it isn't asked for on every start.
      if (saved.isEmpty) throw NotOnCdn(url);
      return saved;
    }
    final res = await _get(url);
    if (res.statusCode == 404) {
      await file.writeAsBytes(const []);
      throw NotOnCdn(url);
    }
    _ensureImage(url, res);
    await _save(file, res);
    return res.bodyBytes;
  }

  Future<http.Response> _get(String url, {DateTime? ifModifiedSince}) => _client
      .get(
        Uri.parse(url),
        headers: {
          if (ifModifiedSince != null) HttpHeaders.ifModifiedSinceHeader: HttpDate.format(ifModifiedSince),
        },
      )
      .timeout(_timeout);

  static void _ensureImage(String url, http.Response res) {
    if (res.statusCode != 200 || res.bodyBytes.isEmpty) {
      throw HttpException('HTTP ${res.statusCode}', uri: Uri.parse(url));
    }
  }

  /// Writes a downloaded image and dates it with the CDN's Last-Modified,
  /// which the next re-check sends back as If-Modified-Since.
  Future<void> _save(File file, http.Response res) async {
    // Write to a temp file and rename, so a crash never leaves half an image.
    final tmp = File('${file.path}.part');
    await tmp.writeAsBytes(res.bodyBytes, flush: true);
    // Without a usable date the download time stays, which works too: any
    // later change on the CDN is newer than it.
    final header = res.headers[HttpHeaders.lastModifiedHeader];
    if (header != null) {
      try {
        await tmp.setLastModified(HttpDate.parse(header));
      } catch (_) {}
    }
    await tmp.rename(file.path);
  }

  /// Keeps the cache in step with [urls]: downloads images not saved yet,
  /// then re-checks saved ones against the CDN when [dataChanged] or when
  /// the last re-check is over [recheckEvery] old. Runs in the background;
  /// a call while one is running runs once the current one ends.
  Future<void> refresh(Iterable<String> urls, {bool dataChanged = false}) async {
    if (_running) {
      _queuedUrls = urls;
      _queuedDataChanged |= dataChanged;
      return;
    }
    _running = true;
    try {
      final all = urls.toSet().toList();
      await _fetchMissing(all);
      if (await _recheckDue(dataChanged)) await _recheck(all);
    } catch (e) {
      debugPrint('Tome: image refresh failed: $e');
    } finally {
      _running = false;
      final queued = _queuedUrls;
      final queuedDataChanged = _queuedDataChanged;
      _queuedUrls = null;
      _queuedDataChanged = false;
      if (queued != null) unawaited(refresh(queued, dataChanged: queuedDataChanged));
    }
  }

  Future<void> _fetchMissing(List<String> urls) async {
    final missing = <String>[];
    for (final url in urls) {
      if (!await (await _fileFor(url)).exists()) missing.add(url);
    }
    if (missing.isEmpty) return;
    final r = await _forEach(missing, (url) async {
      await bytes(url);
      return true;
    });
    debugPrint('Tome: saved ${r.changed} of ${missing.length} missing images${r.summary}');
  }

  Future<bool> _recheckDue(bool dataChanged) async {
    if (dataChanged) return true;
    final stamp = await _inDir(_recheckStamp);
    if (!await stamp.exists()) {
      // First run with re-checks: the images were all just downloaded, so
      // start the clock instead of asking about every one right away.
      await _writeRecheckStamp();
      return false;
    }
    final last = DateTime.tryParse(await stamp.readAsString());
    return last == null || _now().difference(last) >= recheckEvery;
  }

  Future<void> _writeRecheckStamp() async =>
      (await _inDir(_recheckStamp)).writeAsString(_now().toIso8601String());

  Future<void> _recheck(List<String> urls) async {
    final replaced = <String>[];
    final r = await _forEach(urls, (url) async {
      final file = await _fileFor(url);
      if (!await file.exists()) return false; // nothing saved to compare
      final saved = await file.length();
      // A 404 marker is asked again plainly: the image may exist by now.
      final res = await _get(url, ifModifiedSince: saved == 0 ? null : (await file.lastModified()).toUtc());
      if (res.statusCode == 304) return false;
      // Gone from the CDN: keep whatever we have (old art beats no art).
      if (res.statusCode == 404) return false;
      _ensureImage(url, res);
      await _save(file, res);
      replaced.add(url);
      return true;
    });
    // If the network gave out midway, leave the stamp so it runs again.
    if (!r.gaveUp) await _writeRecheckStamp();
    debugPrint('Tome: re-checked ${urls.length} images, ${r.changed} updated${r.summary}');
    if (replaced.isNotEmpty) onReplaced?.call(replaced);
  }

  /// Runs [task] over [urls] with a few workers. A task returns whether it
  /// changed something. Stops early after [_giveUpAfter] network failures
  /// in a row.
  Future<_PoolResult> _forEach(List<String> urls, Future<bool> Function(String url) task) async {
    var next = 0, changed = 0, failed = 0, failedInARow = 0;
    Future<void> worker() async {
      while (next < urls.length && failedInARow < _giveUpAfter) {
        final url = urls[next++];
        try {
          if (await task(url)) changed++;
          failedInARow = 0;
        } on NotOnCdn {
          failed++; // the CDN answered, so we're online: keep going
          failedInARow = 0;
        } catch (_) {
          failed++;
          failedInARow++;
        }
      }
    }

    await Future.wait(List.generate(_workers, (_) => worker()));
    return _PoolResult(changed, failed, failedInARow >= _giveUpAfter);
  }
}

class _PoolResult {
  const _PoolResult(this.changed, this.failed, this.gaveUp);
  final int changed;
  final int failed;
  final bool gaveUp;

  String get summary =>
      '${failed > 0 ? ', $failed failed' : ''}${gaveUp ? ' (stopped: too many failures)' : ''}';
}
