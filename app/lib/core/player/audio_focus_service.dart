import 'dart:async';
import 'dart:io';

import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';

/// Handles Android/iOS audio focus interruptions and headset-unplug ("becoming
/// noisy") events via `audio_session`.
class AudioFocusService {
  AudioFocusService({
    required this.onPauseRequested,
  });

  final Future<void> Function() onPauseRequested;

  StreamSubscription<void>? _noisySub;
  StreamSubscription<AudioInterruptionEvent>? _interruptSub;
  bool _initialized = false;

  Future<void> initialize() async {
    if (_initialized || (!Platform.isAndroid && !Platform.isIOS)) return;
    _initialized = true;

    try {
      final session = await AudioSession.instance;
      await session.configure(const AudioSessionConfiguration.music());

      _noisySub = session.becomingNoisyEventStream.listen((_) {
        onPauseRequested();
      });

      _interruptSub = session.interruptionEventStream.listen((event) {
        if (event.begin &&
            (event.type == AudioInterruptionType.pause ||
                event.type == AudioInterruptionType.duck ||
                event.type == AudioInterruptionType.unknown)) {
          onPauseRequested();
        }
      });
    } on Exception catch (e) {
      if (kDebugMode) {
        // ignore: avoid_print
        print('[AudioFocusService] init skipped: $e');
      }
    }
  }

  Future<void> dispose() async {
    await _noisySub?.cancel();
    await _interruptSub?.cancel();
  }
}
