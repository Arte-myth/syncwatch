import 'dart:async';

import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:material_ui/material_ui.dart';

import 'playback_source.dart';

/// Platform-agnostic WebView JS bridge contract so [YouTubeSource] can run
/// with `flutter_inappwebview` on Windows (WebView2) & Android (WebView) and
/// remain cleanly testable without a live WebView runtime.
abstract interface class YouTubeWebViewAdapter {
  Future<dynamic> evaluateJavaScript(String js);
  void dispose();
}

class InAppYouTubeWebViewAdapter implements YouTubeWebViewAdapter {
  InAppYouTubeWebViewAdapter(this.controller);

  final InAppWebViewController controller;

  @override
  Future<dynamic> evaluateJavaScript(String js) =>
      controller.evaluateJavascript(source: js);

  @override
  void dispose() {}
}

/// Maps official YouTube IFrame Player API `onError` codes into actionable,
/// user-friendly messages per Section 8 & Amendment 4.
class YouTubeIFrameErrors {
  YouTubeIFrameErrors._();

  static String describe(int code) => switch (code) {
        2 =>
          'Invalid YouTube video ID or request parameter (Error 2).',
        5 =>
          'The YouTube HTML5 player could not play this video in the embedded view (Error 5).',
        100 =>
          'This YouTube video was not found, has been removed, or is private (Error 100).',
        101 || 150 =>
          'Embedding is disabled or age/region-restricted by the video owner (Error $code).',
        153 =>
          'YouTube rejected the embedded player origin/referer configuration (Error 153).',
        _ => 'YouTube player error (code $code).',
      };

  static bool isEmbedRestricted(int code) =>
      code == 101 || code == 150 || code == 153;
}

/// Official YouTube IFrame Player API [PlaybackSource] supporting Windows
/// (WebView2 via `flutter_inappwebview`) and Android WebView behind one adapter.
class YouTubeSource implements PlaybackSource {
  YouTubeSource({YouTubeWebViewAdapter? adapter}) : _adapter = adapter;

  YouTubeWebViewAdapter? _adapter;
  final _events = StreamController<SourceEvent>.broadcast();
  final _errorController = StreamController<String>.broadcast();

  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  bool _isBuffering = false;
  bool _isPlaying = false;
  bool _inAdBreak = false;
  double _rate = 1.0;
  String? _videoId;
  bool _disposed = false;
  Timer? _pollTimer;

  /// Callback invoked once a local YouTube ad ends so the room's [SyncEngine]
  /// can immediately snap back to expected synchronized position.
  VoidCallback? onAdEndedResync;

  Stream<String> get errorMessages => _errorController.stream;
  bool get inAdBreak => _inAdBreak;
  bool get isPlaying => _isPlaying;
  double get rate => _rate;
  String? get videoId => _videoId;

  @override
  Duration get position => _position;

  @override
  Duration get duration => _duration;

  @override
  bool get isBuffering => _isBuffering;

  @override
  Stream<SourceEvent> get events => _events.stream;

  void attachAdapter(YouTubeWebViewAdapter adapter) {
    _adapter = adapter;
    _startPolling();
  }

  /// Generates clean IFrame API HTML loaded with a valid `https://www.youtube.com`
  /// origin/baseUrl so YouTube embedding, `getAdState`, `getCurrentTime`,
  /// `seekTo`, and `setPlaybackRate` work cleanly.
  static String buildEmbedHtml(String videoId) {
    final safeId = videoId.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '');
    return '''
<!DOCTYPE html>
<html>
<head>
<meta charset="utf-8" />
<meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no" />
<style>
  html, body, #player { margin: 0; padding: 0; width: 100%; height: 100%; background: #000; overflow: hidden; }
</style>
</head>
<body>
<div id="player"></div>
<script src="https://www.youtube.com/iframe_api"></script>
<script>
  var swPlayer = null;
  function _emit(evt) {
    try {
      if (window.flutter_inappwebview && window.flutter_inappwebview.callHandler) {
        window.flutter_inappwebview.callHandler('syncwatchYt', evt);
      }
    } catch (_) {}
  }
  function onYouTubeIframeAPIReady() {
    swPlayer = new YT.Player('player', {
      videoId: '$safeId',
      playerVars: {
        playsinline: 1,
        enablejsapi: 1,
        controls: 1,
        rel: 0,
        origin: 'https://www.youtube.com'
      },
      events: {
        onReady: function() {
          _emit({ type: 'ready', duration: swPlayer.getDuration() || 0 });
        },
        onStateChange: function(e) {
          var adState = 0;
          try { if (swPlayer.getAdState) adState = swPlayer.getAdState(); } catch(_) {}
          _emit({
            type: 'stateChange',
            state: e.data,
            adState: adState,
            time: swPlayer.getCurrentTime ? swPlayer.getCurrentTime() : 0,
            duration: swPlayer.getDuration ? swPlayer.getDuration() : 0
          });
        },
        onError: function(e) {
          _emit({ type: 'error', code: e.data });
        }
      }
    });
  }
  window.swPoll = function() {
    if (!swPlayer || !swPlayer.getCurrentTime) return null;
    var adState = 0;
    try { if (swPlayer.getAdState) adState = swPlayer.getAdState(); } catch(_) {}
    return {
      time: swPlayer.getCurrentTime() || 0,
      duration: swPlayer.getDuration() || 0,
      state: swPlayer.getPlayerState ? swPlayer.getPlayerState() : -1,
      adState: adState
    };
  };
</script>
</body>
</html>
''';
  }

  /// Processes JSON events sent from JavaScript (`onReady`, `onStateChange`,
  /// `onError`, and `swPoll`) and updates sync state + ad tolerance.
  void handleJsMessage(Map<String, dynamic> msg) {
    if (_disposed) return;
    final type = msg['type'] as String?;
    if (type == 'ready') {
      final dur = (msg['duration'] as num?)?.toDouble() ?? 0.0;
      if (dur > 0) _duration = Duration(milliseconds: (dur * 1000).round());
      _events.add(const SourceEvent(type: SourceEventType.ready));
      return;
    }

    if (type == 'error') {
      final code = (msg['code'] as num?)?.toInt() ?? -1;
      final err = YouTubeIFrameErrors.describe(code);
      _errorController.add(err);
      _events.add(SourceEvent(type: SourceEventType.error, errorMessage: err));
      return;
    }

    final timeSec = (msg['time'] as num?)?.toDouble();
    final durSec = (msg['duration'] as num?)?.toDouble();
    if (timeSec != null && timeSec >= 0) {
      _position = Duration(milliseconds: (timeSec * 1000).round());
    }
    if (durSec != null && durSec > 0) {
      _duration = Duration(milliseconds: (durSec * 1000).round());
    }

    final adState = (msg['adState'] as num?)?.toInt() ?? 0;
    final wasInAd = _inAdBreak;
    final nowInAd = adState == 1;
    if (wasInAd != nowInAd) {
      _inAdBreak = nowInAd;
      if (wasInAd && !nowInAd) {
        onAdEndedResync?.call();
      }
    }

    if (type == 'stateChange' || msg.containsKey('state')) {
      final ytState = (msg['state'] as num?)?.toInt() ?? -1;
      switch (ytState) {
        case 1: // PLAYING
          if (_isBuffering) {
            _isBuffering = false;
            _events.add(
              const SourceEvent(
                type: SourceEventType.bufferingChanged,
                boolValue: false,
              ),
            );
          }
          if (!_isPlaying) {
            _isPlaying = true;
            _events.add(
              const SourceEvent(
                type: SourceEventType.playingChanged,
                boolValue: true,
              ),
            );
          }
          break;
        case 2: // PAUSED
          if (_isBuffering) {
            _isBuffering = false;
            _events.add(
              const SourceEvent(
                type: SourceEventType.bufferingChanged,
                boolValue: false,
              ),
            );
          }
          if (_isPlaying) {
            _isPlaying = false;
            _events.add(
              const SourceEvent(
                type: SourceEventType.playingChanged,
                boolValue: false,
              ),
            );
          }
          break;
        case 3: // BUFFERING
          if (!_isBuffering) {
            _isBuffering = true;
            _events.add(
              const SourceEvent(
                type: SourceEventType.bufferingChanged,
                boolValue: true,
              ),
            );
          }
          break;
        case 0: // ENDED
          _isPlaying = false;
          _events.add(
            const SourceEvent(
              type: SourceEventType.playingChanged,
              boolValue: false,
            ),
          );
          _events.add(const SourceEvent(type: SourceEventType.completed));
          break;
      }
    }
  }

  void _startPolling() {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(milliseconds: 250), (_) async {
      final adapter = _adapter;
      if (adapter == null || _disposed) return;
      try {
        final raw = await adapter.evaluateJavaScript('window.swPoll && window.swPoll();');
        if (raw is Map) {
          handleJsMessage(Map<String, dynamic>.from(raw));
        }
      } on Exception {
        // Ignore transient JS errors before WebView IFrame API finishes mounting.
      }
    });
  }

  @override
  Future<void> load(SourceDescriptor descriptor) async {
    _videoId = descriptor.meta['videoId'] as String? ?? descriptor.uriOrPath;
    _position = Duration.zero;
    _duration = Duration.zero;
    _isPlaying = false;
    _inAdBreak = false;
    _startPolling();
  }

  @override
  Future<void> play() async {
    await _adapter?.evaluateJavaScript(
      'if (swPlayer && swPlayer.playVideo) swPlayer.playVideo();',
    );
  }

  @override
  Future<void> pause() async {
    await _adapter?.evaluateJavaScript(
      'if (swPlayer && swPlayer.pauseVideo) swPlayer.pauseVideo();',
    );
  }

  @override
  Future<void> seek(Duration position) async {
    if (_inAdBreak) return; // Defer seek until local ad finishes.
    final secs = position.inMilliseconds / 1000.0;
    _position = position;
    await _adapter?.evaluateJavaScript(
      'if (swPlayer && swPlayer.seekTo) swPlayer.seekTo($secs, true);',
    );
  }

  @override
  Future<void> setRate(double rate) async {
    _rate = rate;
    await _adapter?.evaluateJavaScript(
      'if (swPlayer && swPlayer.setPlaybackRate) swPlayer.setPlaybackRate($rate);',
    );
  }

  @override
  Future<void> dispose() async {
    _disposed = true;
    _pollTimer?.cancel();
    _adapter?.dispose();
    _adapter = null;
    await _events.close();
    await _errorController.close();
  }
}

/// Embedded cross-platform WebView widget hosting [YouTubeSource] via
/// `flutter_inappwebview` (WebView2 on Windows, Chromium WebView on Android).
class YouTubePlayerView extends StatelessWidget {
  const YouTubePlayerView({
    super.key,
    required this.videoId,
    required this.source,
  });

  final String videoId;
  final YouTubeSource source;

  @override
  Widget build(BuildContext context) {
    return InAppWebView(
      key: ValueKey('yt_$videoId'),
      initialData: InAppWebViewInitialData(
        data: YouTubeSource.buildEmbedHtml(videoId),
        baseUrl: WebUri('https://www.youtube.com'),
      ),
      initialSettings: InAppWebViewSettings(
        mediaPlaybackRequiresUserGesture: false,
        allowsInlineMediaPlayback: true,
        javaScriptEnabled: true,
      ),
      onWebViewCreated: (controller) {
        controller.addJavaScriptHandler(
          handlerName: 'syncwatchYt',
          callback: (List<dynamic> args) {
            if (args.isNotEmpty && args.first is Map) {
              source.handleJsMessage(Map<String, dynamic>.from(args.first as Map));
            }
          },
        );
        source.attachAdapter(InAppYouTubeWebViewAdapter(controller));
      },
    );
  }
}
