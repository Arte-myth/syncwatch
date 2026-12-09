import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path_provider/path_provider.dart';

import 'package:syncwatch/core/player/player_config.dart';
import 'package:syncwatch/core/player/player_provider.dart';
import 'package:syncwatch/main.dart';

Future<String> _resolveMediaDir() async {
  const override = String.fromEnvironment('TEST_MEDIA_DIR');
  if (override.isNotEmpty) return override;

  if (Platform.isWindows) {
    final temp = Platform.environment['TEMP'] ?? r'C:\Windows\Temp';
    return '$temp\\syncwatch_test_media';
  }

  final downloadDir = Directory('/sdcard/Download/syncwatch_test');
  if (downloadDir.existsSync()) {
    try {
      if (downloadDir.listSync().isNotEmpty) {
        return downloadDir.path;
      }
    } on FileSystemException {
      // Fall through to app-scoped external storage if scoped storage blocks /sdcard/Download.
    }
  }

  final ext = await getExternalStorageDirectory();
  if (ext != null) {
    return '${ext.path}/syncwatch_test';
  }
  return '/sdcard/Download/syncwatch_test';
}

Future<void> _waitUntil(
  bool Function() predicate, {
  Duration timeout = const Duration(seconds: 12),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(deadline)) {
    if (predicate()) return;
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
  throw TimeoutException('Condition not met within $timeout');
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  PlayerConfig.applyGlobalDefaults();

  testWidgets('M0 real playback, track switching, seek, and codec matrix', (
    WidgetTester tester,
  ) async {
    final mediaDir = await _resolveMediaDir();
    final container = ProviderContainer();

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const SyncWatchApp(),
      ),
    );
    await tester.pumpAndSettle();

    final controller = container.read(playerControllerProvider);

    // 1. Multi-track MKV (H.264 + AAC + AC-3 + 2 ASS subtitles)
    final multiMkv = '$mediaDir${Platform.pathSeparator}multi_track_h264.mkv';
    expect(File(multiMkv).existsSync(), isTrue, reason: 'Missing $multiMkv');

    await controller.open(Media(multiMkv));
    await _waitUntil(
      () =>
          controller.playing &&
          controller.duration > const Duration(seconds: 5) &&
          controller.position > const Duration(milliseconds: 300),
    );

    final hwdecActive = await controller.getProperty('hwdec-current');
    // ignore: avoid_print
    print('[M0_VERIFY] multi_track_h264.mkv hwdec-current=$hwdecActive '
        'audioTracks=${controller.tracks.audio.length} '
        'subTracks=${controller.tracks.subtitle.length}');

    // Pause check
    await controller.pause();
    await _waitUntil(() => !controller.playing);

    // Seek check
    await controller.seek(const Duration(seconds: 6));
    await _waitUntil(() => controller.position >= const Duration(seconds: 5));

    // Play again after seek
    await controller.play();
    await _waitUntil(() => controller.playing);

    // Embedded audio track switching (exclude 'auto' and 'no')
    final realAudio = controller.tracks.audio
        .where((t) => t.id != 'auto' && t.id != 'no')
        .toList();
    expect(
      realAudio.length,
      greaterThanOrEqualTo(2),
      reason: 'Expected >=2 embedded audio tracks in multi_track_h264.mkv',
    );
    await controller.setAudioTrack(realAudio[1]);
    await _waitUntil(() => controller.track.audio.id == realAudio[1].id);
    await controller.setAudioTrack(realAudio[0]);
    await _waitUntil(() => controller.track.audio.id == realAudio[0].id);

    // Embedded subtitle track switching + disabling ('no')
    final realSubs = controller.tracks.subtitle
        .where((t) => t.id != 'auto' && t.id != 'no')
        .toList();
    expect(
      realSubs.length,
      greaterThanOrEqualTo(2),
      reason: 'Expected >=2 embedded subtitle tracks in multi_track_h264.mkv',
    );
    await controller.setSubtitleTrack(realSubs[0]);
    await _waitUntil(() => controller.track.subtitle.id == realSubs[0].id);
    await controller.setSubtitleTrack(realSubs[1]);
    await _waitUntil(() => controller.track.subtitle.id == realSubs[1].id);
    await controller.setSubtitleTrack(SubtitleTrack.no());
    await _waitUntil(() => controller.track.subtitle.id == 'no');

    // 2. Codec matrix files
    const matrixFiles = <String>[
      'sample_mp4.mp4',
      'h265_10bit_hdr.mkv',
      'av1_opus.mkv',
      'vp9_eac3.mkv',
      'dts_test.mkv',
      '4k_h264.mkv',
    ];

    for (final name in matrixFiles) {
      final path = '$mediaDir${Platform.pathSeparator}$name';
      expect(File(path).existsSync(), isTrue, reason: 'Missing $path');
      await controller.open(Media(path));
      await _waitUntil(
        () =>
            controller.playing &&
            controller.duration > Duration.zero &&
            controller.position > const Duration(milliseconds: 250),
      );
      final hw = await controller.getProperty('hwdec-current');
      final vcodec = await controller.getProperty('video-codec');
      final acodec = await controller.getProperty('audio-codec-name');
      // ignore: avoid_print
      print('[M0_VERIFY] $name: PASS dur=${controller.duration.inSeconds}s '
          'vcodec=$vcodec acodec=$acodec hwdec=$hw');
    }

    // 3. Disposal and creating a fresh PlayerController + opening another file
    container.dispose();
    final container2 = ProviderContainer();
    addTearDown(container2.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container2,
        child: const SyncWatchApp(),
      ),
    );
    await tester.pumpAndSettle();
    final fresh = container2.read(playerControllerProvider);
    await fresh.open(Media(multiMkv));
    await _waitUntil(
      () =>
          fresh.playing &&
          fresh.position > const Duration(milliseconds: 250),
    );
    // ignore: avoid_print
    print('[M0_VERIFY] Reopen after disposal: PASS');
  });
}
