import 'dart:io';

/// Opens an https link in the default browser. Only https links: Tome's
/// own (the release page, credits), never one read from data.
Future<bool> openUrl(String url) async {
  final uri = Uri.tryParse(url);
  if (uri == null || uri.scheme != 'https') return false;
  try {
    final ProcessResult r;
    if (Platform.isWindows) {
      r = await Process.run('rundll32', ['url.dll,FileProtocolHandler', uri.toString()]);
    } else if (Platform.isMacOS) {
      r = await Process.run('open', [uri.toString()]);
    } else if (Platform.isLinux) {
      r = await Process.run('xdg-open', [uri.toString()]);
    } else {
      return false;
    }
    return r.exitCode == 0;
  } catch (_) {
    return false;
  }
}
