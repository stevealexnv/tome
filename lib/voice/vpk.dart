// Reader for Valve's VPK v2 archives (the game's pak01_dir.vpk plus its
// numbered pak01_NNN.vpk parts) and the MP3 inside a compiled sound file.
// Pure Dart; used only by the user-started voice line import.

import 'dart:io';
import 'dart:typed_data';

/// One file listed in a VPK directory.
class VpkEntry {
  VpkEntry({
    required this.path,
    required this.name,
    required this.ext,
    required this.archive,
    required this.offset,
    required this.length,
    required this.preload,
  });

  /// Folder, like "sounds/vo/axe".
  final String path;

  /// File name without extension, like "axe_spawn_01".
  final String name;
  final String ext;

  /// Which pak01_NNN.vpk holds the data; [inDirectory] means the dir file.
  final int archive;
  final int offset;
  final int length;

  /// Bytes stored in the directory itself, before the archive data.
  final Uint8List preload;

  static const inDirectory = 0x7fff;
}

/// A VPK v2 directory: the list of files, and reading them.
class Vpk {
  Vpk._(this.dirPath, this.entries, this._dataStart);

  /// Path of the pak01_dir.vpk file.
  final String dirPath;
  final List<VpkEntry> entries;

  /// Where data stored in the dir file itself begins.
  final int _dataStart;

  /// Reads the directory of [dirPath]. Throws [FormatException] if it isn't
  /// a VPK v1 or v2 directory.
  static Vpk open(String dirPath) => parse(dirPath, File(dirPath).readAsBytesSync());

  /// Parses directory bytes (split out from [open] for tests).
  static Vpk parse(String dirPath, Uint8List bytes) {
    final b = ByteData.sublistView(bytes);
    if (bytes.length < 12 || b.getUint32(0, Endian.little) != 0x55aa1234) {
      throw const FormatException('Not a VPK directory');
    }
    final version = b.getUint32(4, Endian.little);
    if (version != 1 && version != 2) throw FormatException('Unsupported VPK version $version');
    final treeSize = b.getUint32(8, Endian.little);
    final headerSize = version == 2 ? 28 : 12;
    final treeEnd = headerSize + treeSize;
    if (treeEnd > bytes.length) throw const FormatException('VPK directory is truncated');

    var p = headerSize;
    String str() {
      final start = p;
      while (p < treeEnd && bytes[p] != 0) {
        p++;
      }
      if (p >= treeEnd) throw const FormatException('Unterminated name in VPK directory');
      return String.fromCharCodes(bytes, start, p++);
    }

    final entries = <VpkEntry>[];
    while (p < treeEnd) {
      final ext = str();
      if (ext.isEmpty) break;
      while (true) {
        final path = str();
        if (path.isEmpty) break;
        while (true) {
          final name = str();
          if (name.isEmpty) break;
          if (p + 18 > treeEnd) throw const FormatException('VPK entry is truncated');
          final preloadSize = b.getUint16(p + 4, Endian.little);
          final archive = b.getUint16(p + 6, Endian.little);
          final offset = b.getUint32(p + 8, Endian.little);
          final length = b.getUint32(p + 12, Endian.little);
          p += 18; // crc, preload size, archive, offset, length, terminator
          final preload = Uint8List.sublistView(bytes, p, p + preloadSize);
          p += preloadSize;
          entries.add(VpkEntry(
            // A single space means "root folder" in VPK directories.
            path: path == ' ' ? '' : path,
            name: name,
            ext: ext,
            archive: archive,
            offset: offset,
            length: length,
            preload: Uint8List.fromList(preload),
          ));
        }
      }
    }
    return Vpk._(dirPath, entries, treeEnd);
  }

  /// The numbered archive holding [archive]'s data.
  String archivePath(int archive) =>
      dirPath.replaceFirst(RegExp(r'_dir\.vpk$'), '_${archive.toString().padLeft(3, '0')}.vpk');

  /// Reads [e]'s full contents. Pass [open] to reuse archive file handles
  /// when reading many entries.
  Uint8List read(VpkEntry e, {RandomAccessFile Function(String path)? open}) {
    if (e.length == 0) return e.preload;
    final path = e.archive == VpkEntry.inDirectory ? dirPath : archivePath(e.archive);
    final offset = e.archive == VpkEntry.inDirectory ? _dataStart + e.offset : e.offset;
    final shared = open != null;
    final file = open?.call(path) ?? File(path).openSync();
    try {
      file.setPositionSync(offset);
      final data = file.readSync(e.length);
      if (data.length != e.length) throw FormatException('Short read for ${e.path}/${e.name}');
      if (e.preload.isEmpty) return data;
      return Uint8List.fromList([...e.preload, ...data]);
    } finally {
      if (!shared) file.closeSync();
    }
  }
}

/// The audio inside a compiled Source 2 sound (.vsnd_c), and its kind.
class SoundAudio {
  const SoundAudio(this.bytes, this.extension);
  final Uint8List bytes;

  /// "mp3" or "wav".
  final String extension;
}

/// Pulls the audio out of a compiled sound file: a resource header and
/// blocks, followed by the audio. Newer files (resource version 5) carry
/// the original MP3 or WAV file; older ones (versions 1-4, e.g. Marci's and
/// Io's) carry bare 16-bit PCM samples described by the DATA block, which
/// get a WAV header here. Returns null for anything else.
SoundAudio? extractSoundAudio(Uint8List file) {
  if (file.length < 16) return null;
  final b = ByteData.sublistView(file);
  final blockStart = 8 + b.getUint32(8, Endian.little);
  final blockCount = b.getUint32(12, Endian.little);
  if (blockCount > 64 || blockStart + blockCount * 12 > file.length) return null;
  // The audio follows the last block; the header's file size says where
  // that is, but take the furthest block end in case it doesn't.
  var end = b.getUint32(0, Endian.little);
  int? dataAt, dataSize;
  for (var i = 0; i < blockCount; i++) {
    final at = blockStart + i * 12;
    final offset = at + 4 + b.getUint32(at + 4, Endian.little);
    final size = b.getUint32(at + 8, Endian.little);
    if (String.fromCharCodes(file, at, at + 4) == 'DATA') {
      dataAt = offset;
      dataSize = size;
    }
    if (offset + size > end) end = offset + size;
  }
  if (end <= 0 || end + 4 > file.length) return null;
  final audio = Uint8List.sublistView(file, end);
  final isMp3 = (audio[0] == 0xFF && (audio[1] & 0xE0) == 0xE0) ||
      (audio[0] == 0x49 && audio[1] == 0x44 && audio[2] == 0x33); // frame sync or "ID3"
  final isWav = audio[0] == 0x52 && audio[1] == 0x49 && audio[2] == 0x46 && audio[3] == 0x46; // "RIFF"
  if (isMp3 || isWav) return SoundAudio(Uint8List.fromList(audio), isMp3 ? 'mp3' : 'wav');

  // Older sound info (resource versions 1-4), little-endian. Shared by all:
  // sample count (u32 at +8), duration in seconds (f32 at +12), audio size
  // in bytes (u32 at +28). Version 4 also states the rate (u16 at +0) and
  // format (u8 at +2, 0 = 16-bit PCM); earlier versions pack them into bits
  // that differ, so the rate is worked out as samples / duration instead.
  if (dataAt == null || dataSize == null || dataSize < 32 || dataAt + 32 > file.length) return null;
  final samples = b.getUint32(dataAt + 8, Endian.little);
  final seconds = b.getFloat32(dataAt + 12, Endian.little);
  final size = b.getUint32(dataAt + 28, Endian.little);
  if (samples == 0 || size != audio.length || !(seconds > 0)) return null;
  // 16-bit PCM: the size must be exactly samples x 2 bytes x channels.
  final channels = size ~/ (samples * 2);
  if (channels < 1 || channels > 2 || samples * 2 * channels != size) return null;
  final rate = _standardRate(samples / seconds);
  if (rate == null) return null;
  // Where the version 4 fields are there, they must agree.
  final statedRate = b.getUint16(dataAt, Endian.little);
  if (_rates.contains(statedRate) && (statedRate != rate || file[dataAt + 2] != 0 || file[dataAt + 3] != channels)) {
    return null;
  }
  return SoundAudio(_wavFromPcm16(audio, rate, channels), 'wav');
}

const _rates = [8000, 11025, 16000, 22050, 24000, 32000, 44100, 48000];

/// The standard sample rate within 2% of [rate], or null.
int? _standardRate(double rate) {
  for (final r in _rates) {
    if ((rate - r).abs() <= r * 0.02) return r;
  }
  return null;
}

/// A WAV file around bare 16-bit little-endian PCM samples.
Uint8List _wavFromPcm16(Uint8List pcm, int rate, int channels) {
  final header = ByteData(44);
  void tag(int at, String s) {
    for (var i = 0; i < 4; i++) {
      header.setUint8(at + i, s.codeUnitAt(i));
    }
  }

  tag(0, 'RIFF');
  header.setUint32(4, 36 + pcm.length, Endian.little);
  tag(8, 'WAVE');
  tag(12, 'fmt ');
  header
    ..setUint32(16, 16, Endian.little) // fmt chunk size
    ..setUint16(20, 1, Endian.little) // PCM
    ..setUint16(22, channels, Endian.little)
    ..setUint32(24, rate, Endian.little)
    ..setUint32(28, rate * channels * 2, Endian.little) // bytes per second
    ..setUint16(32, channels * 2, Endian.little) // block align
    ..setUint16(34, 16, Endian.little); // bits per sample
  tag(36, 'data');
  header.setUint32(40, pcm.length, Endian.little);
  return Uint8List.fromList([...header.buffer.asUint8List(), ...pcm]);
}
