import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:syncwatch/core/player/player_ui_state.dart';
import 'package:syncwatch/features/player/widgets/player_controls_overlay.dart';
import 'package:syncwatch/features/player/widgets/player_seek_bar.dart';

void main() {
  group('PlayerSeekBar', () {
    testWidgets('displays formatted timestamps and synced badge', (
      WidgetTester tester,
    ) async {
      Duration? sought;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 400,
                child: PlayerSeekBar(
                  position: const Duration(minutes: 1, seconds: 5),
                  duration: const Duration(minutes: 10),
                  buffered: const Duration(minutes: 3),
                  isSynced: true,
                  onSeek: (d) => sought = d,
                ),
              ),
            ),
          ),
        ),
      );

      expect(find.text('01:05 / 10:00'), findsOneWidget);
      expect(find.text('SYNCED CONTROLS'), findsOneWidget);

      await tester.tap(find.byType(PlayerSeekBar));
      await tester.pump();
      expect(sought, isNotNull);
    });
  });

  group('PlayerControlsOverlay', () {
    testWidgets('wires play/pause, skip, aspect, and fullscreen callbacks', (
      WidgetTester tester,
    ) async {
      var playPauseTapped = false;
      int? skippedSeconds;
      var aspectCycled = false;
      var fullscreenToggled = false;
      var tracksOpened = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 900,
              height: 500,
              child: PlayerControlsOverlay(
                visible: true,
                title: 'Sample Movie.mkv',
                playing: false,
                buffering: false,
                position: const Duration(seconds: 30),
                duration: const Duration(minutes: 20),
                buffered: const Duration(minutes: 2),
                rate: 1.0,
                volume: 100.0,
                uiState: const PlayerUiState(),
                chapters: const [],
                canControlPlayback: true,
                isRoomMode: true,
                onUserInteraction: () {},
                onOpenFile: () {},
                onPlayPause: () => playPauseTapped = true,
                onSeek: (_) {},
                onSkipSeconds: (s) => skippedSeconds = s,
                onRateChanged: (_) {},
                onVolumeChanged: (_) {},
                onToggleMute: () {},
                onCycleAspect: () => aspectCycled = true,
                onToggleLoop: () {},
                onScreenshot: () {},
                onOpenTracks: () => tracksOpened = true,
                onOpenSubStyle: () {},
                onOpenMediaInfo: () {},
                onToggleFullscreen: () => fullscreenToggled = true,
              ),
            ),
          ),
        ),
      );

      expect(find.text('Sample Movie.mkv'), findsOneWidget);
      expect(find.text('Fit'), findsOneWidget);

      await tester.tap(find.byTooltip('Play (synced)'));
      expect(playPauseTapped, isTrue);

      await tester.tap(find.byTooltip('Skip +10 s (synced)'));
      expect(skippedSeconds, 10);

      await tester.tap(find.text('Fit'));
      expect(aspectCycled, isTrue);

      await tester.tap(find.byTooltip('Audio & Subtitles (local)'));
      expect(tracksOpened, isTrue);

      await tester.tap(find.byTooltip('Fullscreen (F, local)'));
      expect(fullscreenToggled, isTrue);
    });
  });
}
