import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart';

import '../../core/player/player_controller.dart';
import '../../core/protocol/protocol_models.dart';

/// Descriptor passed to [PlaybackSource.load].
@immutable
class SourceDescriptor {
  const SourceDescriptor({
    required this.sourceId,
    required this.sourceType,
    required this.uriOrPath,
    this.meta = const {},
  });

  final String sourceId;
  final SourceType sourceType;
  final String uriOrPath;
  final Map<String, dynamic> meta;
}

enum SourceEventType {
  ready,
  playingChanged,
  bufferingChanged,
  completed,
  error,
}

@immutable
class SourceEvent {
  const SourceEvent({
    required this.type,
    this.boolValue,
    this.errorMessage,
  });

  final SourceEventType type;
  final bool? boolValue;
  final String? errorMessage;
}

/// Source-agnostic playback seam required by Section 3.
/// The sync engine talks ONLY to this interface.
abstract interface class PlaybackSource {
  Future<void> load(SourceDescriptor descriptor);
  Future<void> play();
  Future<void> pause();
  Future<void> seek(Duration position);
  Future<void> setRate(double rate);

  Duration get position;
  Duration get duration;
  bool get isBuffering;
  Stream<SourceEvent> get events;

  Future<void> dispose();
}

/// Shared [PlaybackSource] implementation backed by [PlayerController] (libmpv),
/// used by Mode B ([LocalFileSource]), Mode C ([UrlSource]), and Mode A
/// ([HostStreamSource]).
class MpvPlaybackSource implements PlaybackSource {
  MpvPlaybackSource(this.playerController) {
    _playSub = playerController.playingStream.listen(
      (v) => _events.add(
        SourceEvent(type: SourceEventType.playingChanged, boolValue: v),
      ),
    );
    _bufSub = playerController.bufferingStream.listen(
      (v) => _events.add(
        SourceEvent(type: SourceEventType.bufferingChanged, boolValue: v),
      ),
    );
    _compSub = playerController.completedStream.listen((done) {
      if (done) {
        _events.add(const SourceEvent(type: SourceEventType.completed));
      }
    });
    _errSub = playerController.errorStream.listen((err) {
      if (err.trim().isNotEmpty) {
        _events.add(
          SourceEvent(type: SourceEventType.error, errorMessage: err),
        );
      }
    });
  }

  final PlayerController playerController;
  final _events = StreamController<SourceEvent>.broadcast();

  StreamSubscription<bool>? _playSub;
  StreamSubscription<bool>? _bufSub;
  StreamSubscription<bool>? _compSub;
  StreamSubscription<String>? _errSub;

  @override
  Duration get position => playerController.position;

  @override
  Duration get duration => playerController.duration;

  @override
  bool get isBuffering => playerController.buffering;

  @override
  Stream<SourceEvent> get events => _events.stream;

  @override
  Future<void> load(SourceDescriptor descriptor) async {
    await playerController.open(Media(descriptor.uriOrPath), play: false);
    _events.add(const SourceEvent(type: SourceEventType.ready));
  }

  @override
  Future<void> play() => playerController.play();

  @override
  Future<void> pause() => playerController.pause();

  @override
  Future<void> seek(Duration position) => playerController.seek(position);

  @override
  Future<void> setRate(double rate) => playerController.setRate(rate);

  @override
  Future<void> dispose() async {
    await _playSub?.cancel();
    await _bufSub?.cancel();
    await _compSub?.cancel();
    await _errSub?.cancel();
    await _events.close();
  }
}
