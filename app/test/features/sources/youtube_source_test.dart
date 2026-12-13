import 'package:flutter_test/flutter_test.dart';
import 'package:syncwatch/core/protocol/protocol_models.dart';
import 'package:syncwatch/features/sources/playback_source.dart';
import 'package:syncwatch/features/sources/youtube_source.dart';

class _FakeWebViewAdapter implements YouTubeWebViewAdapter {
  final List<String> executedJs = [];
  bool disposed = false;

  @override
  Future<void> evaluateJavaScript(String js) async {
    executedJs.add(js);
  }

  @override
  void dispose() {
    disposed = true;
  }
}

void main() {
  group('YouTubeIFrameErrors', () {
    test('maps all official YouTube IFrame error codes cleanly', () {
      expect(YouTubeIFrameErrors.describe(2), contains('Error 2'));
      expect(YouTubeIFrameErrors.describe(5), contains('HTML5'));
      expect(YouTubeIFrameErrors.describe(100), contains('removed, or is private'));
      expect(YouTubeIFrameErrors.describe(101), contains('Embedding is disabled'));
      expect(YouTubeIFrameErrors.describe(150), contains('Embedding is disabled'));
      expect(YouTubeIFrameErrors.describe(153), contains('origin/referer'));

      expect(YouTubeIFrameErrors.isEmbedRestricted(101), isTrue);
      expect(YouTubeIFrameErrors.isEmbedRestricted(150), isTrue);
      expect(YouTubeIFrameErrors.isEmbedRestricted(100), isFalse);
    });
  });

  group('YouTubeSource', () {
    test('maps playback state, commands, ad-break suppression, and post-ad resync',
        () async {
      final adapter = _FakeWebViewAdapter();
      var resynced = false;
      final source = YouTubeSource(adapter: adapter)
        ..onAdEndedResync = () => resynced = true;
      addTearDown(source.dispose);

      final recordedEvents = <SourceEvent>[];
      final sub = source.events.listen(recordedEvents.add);
      addTearDown(sub.cancel);

      await source.load(
        const SourceDescriptor(
          sourceId: 'yt-1',
          sourceType: SourceType.youtube,
          uriOrPath: 'https://youtu.be/dQw4w9WgXcQ',
          meta: {'videoId': 'dQw4w9WgXcQ'},
        ),
      );
      expect(source.videoId, 'dQw4w9WgXcQ');

      source.handleJsMessage({'type': 'ready', 'duration': 212.5});
      source.handleJsMessage({
        'type': 'stateChange',
        'state': 1,
        'adState': 0,
        'time': 12.25,
        'duration': 212.5,
      });

      await Future<void>.delayed(Duration.zero);
      expect(source.duration.inMilliseconds, 212500);
      expect(source.position.inMilliseconds, 12250);
      expect(source.isPlaying, isTrue);

      // Simulate local pre/mid-roll ad start -> seeks deferred while in ad.
      source.handleJsMessage({
        'type': 'stateChange',
        'state': 1,
        'adState': 1,
        'time': 3.0,
      });
      expect(source.inAdBreak, isTrue);
      await source.seek(const Duration(seconds: 40));
      expect(
        adapter.executedJs.any((js) => js.contains('seekTo(40')),
        isFalse,
      );

      // Ad finishes -> post-ad resync callback triggers.
      source.handleJsMessage({
        'type': 'stateChange',
        'state': 1,
        'adState': 0,
        'time': 15.0,
      });
      expect(source.inAdBreak, isFalse);
      expect(resynced, isTrue);

      await source.seek(const Duration(seconds: 45));
      await source.setRate(1.5);
      await source.pause();
      await source.play();

      expect(
        adapter.executedJs.any((js) => js.contains('seekTo(45.0, true)')),
        isTrue,
      );
      expect(
        adapter.executedJs.any((js) => js.contains('setPlaybackRate(1.5)')),
        isTrue,
      );
      expect(
        adapter.executedJs.any((js) => js.contains('pauseVideo()')),
        isTrue,
      );
      expect(
        adapter.executedJs.any((js) => js.contains('playVideo()')),
        isTrue,
      );
    });
  });
}
