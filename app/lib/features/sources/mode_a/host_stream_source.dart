import 'dart:async';
import 'dart:io';

import 'package:media_kit/media_kit.dart';
import 'package:path/path.dart' as p;

import '../playback_source.dart';
import 'chunk_cache.dart';
import 'loopback_proxy.dart';
import 'webrtc_p2p_manager.dart';

/// Mode A [PlaybackSource] — Host shares a local file over WebRTC DataChannels,
/// viewers play via a loopback HTTP Range proxy + bounded disk LRU cache.
/// Host plays their local file directly with zero proxy overhead.
class HostStreamSource extends MpvPlaybackSource {
  HostStreamSource(
    super.playerController, {
    required this.p2pManager,
  });

  final WebRtcP2pManager p2pManager;
  LoopbackMediaProxy? _proxy;
  ChunkDiskCache? _cache;

  LoopbackMediaProxy? get proxy => _proxy;

  @override
  Future<void> load(SourceDescriptor descriptor) async {
    final isHostCopy = descriptor.meta['isHostLocal'] == true;
    if (isHostCopy) {
      await playerController.open(Media(descriptor.uriOrPath), play: false);
      return;
    }

    final fileSize = (descriptor.meta['sizeBytes'] as num?)?.toInt() ?? 0;
    final chunkSize =
        (descriptor.meta['chunkSize'] as num?)?.toInt() ?? (512 * 1024);
    final bitrateBps =
        (descriptor.meta['bitrateBps'] as num?)?.toInt() ?? (5 * 1000 * 1000);
    if (fileSize <= 0) {
      throw ArgumentError('Invalid remote hostStream fileSize: $fileSize');
    }

    final cacheDir = await Directory.systemTemp.createTemp(
      'syncwatch_modea_${p.basenameWithoutExtension(descriptor.sourceId)}_',
    );
    final cache = ChunkDiskCache(
      cacheDir: cacheDir,
      fileSize: fileSize,
      chunkSize: chunkSize,
    );
    _cache = cache;

    final hostMemberId = descriptor.meta['hostMemberId'] as String? ?? '';
    final roomCode = descriptor.meta['roomCode'] as String? ?? '';
    final peerIds = (descriptor.meta['peerIds'] as List<dynamic>? ?? const [])
        .whereType<String>()
        .toList();
    final hashes = (descriptor.meta['chunkHashes'] as List<dynamic>? ?? const [])
        .whereType<String>()
        .toList();

    await p2pManager.startViewing(
      roomCode: roomCode,
      hostMemberId: hostMemberId,
      cache: cache,
      peerMemberIds: peerIds,
      expectedHashes: hashes,
    );

    // Prefetch 30-60s ahead based on file bitrate.
    final bytesPer30s = ((bitrateBps / 8) * 30).round();
    final prefetchChunks = ((bytesPer30s + chunkSize - 1) ~/ chunkSize).clamp(4, 64);

    final proxy = LoopbackMediaProxy(
      fileSize: fileSize,
      cache: cache,
      prefetchAheadChunks: prefetchChunks,
      fetchChunk: p2pManager.fetchChunkFromSwarm,
    );
    await proxy.start();
    _proxy = proxy;

    await playerController.open(Media(proxy.streamUrl), play: false);
  }

  @override
  Future<void> dispose() async {
    await _proxy?.dispose();
    _proxy = null;
    await _cache?.dispose();
    _cache = null;
    await p2pManager.stopAll();
    await super.dispose();
  }
}
