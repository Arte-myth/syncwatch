import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncwatch/core/player/player_ui_state.dart';
import 'package:syncwatch/core/player/resume_store.dart';

void main() {
  group('ResumeStore', () {
    test('saves and loads resume position when mid-video', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final store = ResumeStore(prefs);

      await store.savePosition(
        'movie_100',
        const Duration(minutes: 12, seconds: 30),
        const Duration(minutes: 60),
      );

      expect(
        store.loadPosition('movie_100'),
        const Duration(minutes: 12, seconds: 30),
      );
    });

    test('clears resume position if under 5s or over 95%', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final store = ResumeStore(prefs);

      await store.savePosition(
        'movie_100',
        const Duration(minutes: 10),
        const Duration(minutes: 60),
      );
      expect(store.loadPosition('movie_100'), isNotNull);

      // Under 5 s removes entry
      await store.savePosition(
        'movie_100',
        const Duration(seconds: 3),
        const Duration(minutes: 60),
      );
      expect(store.loadPosition('movie_100'), isNull);

      // >= 95% removes entry
      await store.savePosition(
        'movie_100',
        const Duration(minutes: 58),
        const Duration(minutes: 60),
      );
      expect(store.loadPosition('movie_100'), isNull);
    });
  });

  group('PlayerUiState & SubtitleStyleConfig', () {
    test('copyWith updates only specified fields', () {
      const base = PlayerUiState();
      final next = base.copyWith(
        aspectMode: PlayerAspectMode.ratio16x9,
        isFullscreen: true,
        muted: true,
      );

      expect(next.aspectMode, PlayerAspectMode.ratio16x9);
      expect(next.isFullscreen, isTrue);
      expect(next.muted, isTrue);
      expect(next.zoomScale, 1.0);
    });

    test('SubtitleStyleConfig value equality', () {
      const a = SubtitleStyleConfig(fontSize: 42);
      const b = SubtitleStyleConfig(fontSize: 42);
      const c = SubtitleStyleConfig(fontSize: 50);
      expect(a, equals(b));
      expect(a, isNot(equals(c)));
    });
  });
}
