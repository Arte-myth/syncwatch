import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/protocol/protocol_models.dart';
import 'playback_source.dart';

/// Fingerprint computed in a background isolate for Mode B matching:
/// `fileSize` + SHA-256 of the first, middle, and last 1 MiB.
@immutable
class FileFingerprint {
  const FileFingerprint({
    required this.fileName,
    required this.sizeBytes,
    required this.hash,
  });

  final String fileName;
  final int sizeBytes;
  final String hash;

  Map<String, dynamic> toMeta({int? durationMs}) => {
        'fileName': fileName,
        'sizeBytes': sizeBytes,
        'fingerprint': hash,
        if (durationMs != null) 'durationMs': durationMs,
      };
}

class FileFingerprintService {
  FileFingerprintService._();

  static const int _chunkBytes = 1024 * 1024; // 1 MiB
  static const String _cachePrefsKey = 'sw_modeb_fp_paths';

  /// Computes a non-blocking fingerprint off the UI isolate.
  static Future<FileFingerprint> compute(String path) {
    return Isolate.run(() => _computeSync(path));
  }

  static FileFingerprint _computeSync(String path) {
    final file = File(path);
    final size = file.lengthSync();
    final name = path.split(RegExp(r'[/\\]')).last;

    final raf = file.openSync(mode: FileMode.read);
    try {
      final digestSink = AccumulatorSink<Digest>();
      final hasher = sha256.startChunkedConversion(digestSink);

      hasher.add(utf8.encode('$size:'));

      if (size <= _chunkBytes * 3) {
        final buf = raf.readSync(size);
        hasher.add(buf);
      } else {
        // First 1 MiB
        raf.setPositionSync(0);
        hasher.add(raf.readSync(_chunkBytes));
        // Middle 1 MiB
        final midOffset = (size ~/ 2) - (_chunkBytes ~/ 2);
        raf.setPositionSync(midOffset);
        hasher.add(raf.readSync(_chunkBytes));
        // Last 1 MiB
        raf.setPositionSync(size - _chunkBytes);
        hasher.add(raf.readSync(_chunkBytes));
      }

      hasher.close();
      return FileFingerprint(
        fileName: name,
        sizeBytes: size,
        hash: digestSink.events.single.toString(),
      );
    } finally {
      raf.closeSync();
    }
  }

  /// Compares a local file's fingerprint and optional duration against host
  /// metadata. Returns [FileMatchStatus.matched] or [FileMatchStatus.mismatch].
  static FileMatchStatus compareWithMeta(
    FileFingerprint local,
    Map<String, dynamic> meta, {
    int? localDurationMs,
  }) {
    final expectedHash = meta['fingerprint'] as String?;
    final expectedSize = (meta['sizeBytes'] as num?)?.toInt();
    final expectedDur = (meta['durationMs'] as num?)?.toInt();

    if (expectedHash == null || expectedSize == null) {
      return FileMatchStatus.unselected;
    }
    if (local.sizeBytes != expectedSize || local.hash != expectedHash) {
      return FileMatchStatus.mismatch;
    }
    if (expectedDur != null &&
        localDurationMs != null &&
        (expectedDur - localDurationMs).abs() > 1500) {
      return FileMatchStatus.mismatch;
    }
    return FileMatchStatus.matched;
  }

  static Future<void> rememberPath(String fingerprint, String path) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_cachePrefsKey);
    final map = raw != null
        ? Map<String, dynamic>.from(jsonDecode(raw) as Map<String, dynamic>)
        : <String, dynamic>{};
    map[fingerprint] = path;
    if (map.length > 30) {
      map.remove(map.keys.first);
    }
    await prefs.setString(_cachePrefsKey, jsonEncode(map));
  }

  static Future<String?> lookupCachedPath(String fingerprint) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_cachePrefsKey);
    if (raw == null) return null;
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      final path = map[fingerprint] as String?;
      if (path != null && File(path).existsSync()) {
        return path;
      }
    } on FormatException {
      return null;
    }
    return null;
  }
}

class AccumulatorSink<T> implements Sink<T> {
  final List<T> events = [];

  @override
  void add(T event) => events.add(event);

  @override
  void close() {}
}

/// Mode B [PlaybackSource] playing a verified local file on the user's device.
class LocalFileSource extends MpvPlaybackSource {
  LocalFileSource(super.playerController);
}
