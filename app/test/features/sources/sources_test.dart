import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:syncwatch/core/protocol/protocol_models.dart';
import 'package:syncwatch/features/sources/local_file_source.dart';
import 'package:syncwatch/features/sources/url_classifier.dart';

void main() {
  group('UrlClassifier', () {
    test('classifies YouTube watch, youtu.be, and shorts links', () {
      final c1 = UrlClassifier.classify('https://www.youtube.com/watch?v=dQw4w9WgXcQ');
      expect(c1.kind, UrlKind.youtube);
      expect(c1.youtubeVideoId, 'dQw4w9WgXcQ');

      final c2 = UrlClassifier.classify('https://youtu.be/dQw4w9WgXcQ');
      expect(c2.kind, UrlKind.youtube);
      expect(c2.youtubeVideoId, 'dQw4w9WgXcQ');

      final c3 = UrlClassifier.classify('https://youtube.com/shorts/dQw4w9WgXcQ');
      expect(c3.kind, UrlKind.youtube);
      expect(c3.youtubeVideoId, 'dQw4w9WgXcQ');
    });

    test('classifies direct media URLs and rejects non-http schemes', () {
      expect(
        UrlClassifier.classify('https://cdn.example.com/movie.mkv').kind,
        UrlKind.directMedia,
      );
      expect(
        UrlClassifier.classify('https://cdn.example.com/live/stream.m3u8').kind,
        UrlKind.directMedia,
      );
      expect(
        UrlClassifier.classify('https://example.com/some-video-page').kind,
        UrlKind.other,
      );
      expect(
        UrlClassifier.classify('file:///C:/movie.mkv').kind,
        UrlKind.invalid,
      );
    });
  });

  group('FileFingerprintService', () {
    test('computes deterministic fingerprint and detects middle-byte difference', () async {
      final tmpDir = await Directory.systemTemp.createTemp('sw_fp_test_');
      addTearDown(() => tmpDir.delete(recursive: true));

      final f1 = File('${tmpDir.path}/a.bin');
      final f2 = File('${tmpDir.path}/b.bin');

      // > 3 MiB file so first, middle, and last 1 MiB slices are exercised
      final bytes = Uint8List(3 * 1024 * 1024 + 512);
      for (var i = 0; i < bytes.length; i += 4096) {
        bytes[i] = i % 251;
      }
      await f1.writeAsBytes(bytes);

      // Flip 1 byte in the exact middle slice
      bytes[bytes.length ~/ 2] ^= 0xFF;
      await f2.writeAsBytes(bytes);

      final fp1 = await FileFingerprintService.compute(f1.path);
      final fp2 = await FileFingerprintService.compute(f2.path);

      expect(fp1.sizeBytes, fp2.sizeBytes);
      expect(fp1.hash, isNot(equals(fp2.hash)));

      expect(
        FileFingerprintService.compareWithMeta(
          fp1,
          fp1.toMeta(durationMs: 60000),
          localDurationMs: 60200,
        ),
        FileMatchStatus.matched,
      );
      expect(
        FileFingerprintService.compareWithMeta(
          fp2,
          fp1.toMeta(durationMs: 60000),
          localDurationMs: 60000,
        ),
        FileMatchStatus.mismatch,
      );
    });
  });
}
