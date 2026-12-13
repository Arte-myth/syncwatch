import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import 'package:syncwatch/core/player/player_config.dart';
import 'package:syncwatch/core/player/player_controller.dart';
import 'package:syncwatch/features/sources/mode_a/chunk_cache.dart';
import 'package:syncwatch/features/sources/mode_a/chunk_protocol.dart';
import 'package:syncwatch/features/sources/mode_a/host_file_server.dart';
import 'package:syncwatch/features/sources/mode_a/loopback_proxy.dart';

/// Amendment 2 Mode A Feasibility Spike:
/// Host file -> HostFileServer -> WebRTC DataChannel (12B binary framing +
/// serialized send queue + backpressure check) -> LoopbackMediaProxy -> mpv.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  PlayerConfig.applyGlobalDefaults();

  testWidgets('Mode A WebRTC data channel -> loopback proxy -> mpv spike', (
    WidgetTester tester,
  ) async {
    final temp = Platform.environment['TEMP'] ?? r'C:\Windows\Temp';
    final mediaPath = '$temp\\syncwatch_test_media\\multi_track_h264.mkv';
    expect(File(mediaPath).existsSync(), isTrue, reason: 'Missing $mediaPath');

    final hostServer = HostFileServer(filePath: mediaPath);
    await hostServer.start();
    addTearDown(hostServer.dispose);

    final cacheDir = await Directory.systemTemp.createTemp('sw_modea_spike_');
    final cache = ChunkDiskCache(
      cacheDir: cacheDir,
      fileSize: hostServer.fileLength,
      chunkSize: 512 * 1024,
    );

    final config = <String, dynamic>{
      'iceServers': [
        {'urls': 'stun:stun.l.google.com:19302'},
      ],
    };

    var closing = false;
    final hostPc = await createPeerConnection(config);
    final viewerPc = await createPeerConnection(config);

    hostPc.onIceCandidate = (c) {
      if (!closing && c.candidate != null) viewerPc.addCandidate(c);
    };
    viewerPc.onIceCandidate = (c) {
      if (!closing && c.candidate != null) hostPc.addCandidate(c);
    };

    final hostDc = await hostPc.createDataChannel(
      'chunks',
      RTCDataChannelInit()..ordered = true,
    );
    hostDc.bufferedAmountLowThreshold = 512 * 1024;

    final viewerDcCompleter = Completer<RTCDataChannel>();
    viewerPc.onDataChannel = (dc) {
      if (!viewerDcCompleter.isCompleted) viewerDcCompleter.complete(dc);
    };

    final Map<int, Completer<Uint8List>> pendingChunks = {};
    final assembler = ChunkAssembler();

    int backpressurePauses = 0;
    int totalBytesSent = 0;
    final stopwatch = Stopwatch();
    Future<void> sendQueue = Future.value();

    addTearDown(() async {
      closing = true;
      await sendQueue.catchError((_) {});
      await hostDc.close();
      await hostPc.close();
      await viewerPc.close();
    });

    hostDc.onMessage = (RTCDataChannelMessage msg) {
      if (msg.isBinary || closing) return;
      final req = jsonDecode(msg.text) as Map<String, dynamic>;
      if (req['type'] != 'getChunk') return;
      final idx = (req['index'] as num).toInt();

      sendQueue = sendQueue.then((_) async {
        if (closing || hostDc.state != RTCDataChannelState.RTCDataChannelOpen) {
          return;
        }
        final offset = idx * cache.chunkSize;
        final slice = await hostServer.readSlice(offset, cache.chunkSize);
        if (!stopwatch.isRunning) stopwatch.start();

        const frameSize = ChunkFrameCodec.defaultFramePayloadBytes;
        for (var off = 0; off < slice.length; off += frameSize) {
          if (closing || hostDc.state != RTCDataChannelState.RTCDataChannelOpen) {
            break;
          }
          int buffered = 0;
          try {
            buffered = await hostDc.getBufferedAmount();
          } on Exception {
            break;
          }
          if (buffered > 2 * 1024 * 1024) {
            backpressurePauses++;
            await Future<void>.delayed(const Duration(milliseconds: 10));
          }
          final end =
              (off + frameSize) < slice.length ? (off + frameSize) : slice.length;
          final frame = ChunkFrameCodec.encode(
            chunkIndex: idx,
            totalChunkLength: slice.length,
            offset: off,
            payload: Uint8List.fromList(slice.sublist(off, end)),
          );
          await hostDc.send(RTCDataChannelMessage.fromBinary(frame));
          totalBytesSent += (end - off);
        }
      });
    };

    final offer = await hostPc.createOffer();
    await hostPc.setLocalDescription(offer);
    await viewerPc.setRemoteDescription(offer);
    final answer = await viewerPc.createAnswer();
    await viewerPc.setLocalDescription(answer);
    await hostPc.setRemoteDescription(answer);

    final viewerDc = await viewerDcCompleter.future.timeout(
      const Duration(seconds: 15),
    );
    final openCompleter = Completer<void>();
    if (viewerDc.state == RTCDataChannelState.RTCDataChannelOpen) {
      openCompleter.complete();
    } else {
      viewerDc.onDataChannelState = (s) {
        if (s == RTCDataChannelState.RTCDataChannelOpen &&
            !openCompleter.isCompleted) {
          openCompleter.complete();
        }
      };
    }
    await openCompleter.future.timeout(const Duration(seconds: 15));

    viewerDc.onMessage = (RTCDataChannelMessage msg) {
      if (!msg.isBinary || closing) return;
      final frame = ChunkFrameCodec.decode(msg.binary);
      if (frame == null) return;
      final completed = assembler.acceptFrame(frame);
      if (completed != null) {
        pendingChunks.remove(frame.chunkIndex)?.complete(completed);
      }
    };

    final proxy = LoopbackMediaProxy(
      fileSize: hostServer.fileLength,
      cache: cache,
      prefetchAheadChunks: 4,
      fetchChunk: (chunkIndex, {required bool urgent}) async {
        if (closing) throw StateError('Closing');
        final existing = pendingChunks[chunkIndex];
        if (existing != null) return existing.future;
        final c = Completer<Uint8List>();
        pendingChunks[chunkIndex] = c;
        await viewerDc.send(
          RTCDataChannelMessage(
            jsonEncode({'type': 'getChunk', 'index': chunkIndex}),
          ),
        );
        return c.future.timeout(const Duration(seconds: 15));
      },
    );
    await proxy.start();
    addTearDown(proxy.dispose);

    final player = PlayerController();
    addTearDown(player.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 320,
            height: 180,
            child: Video(controller: player.videoController),
          ),
        ),
      ),
    );
    await tester.pump();

    final startPlaySw = Stopwatch()..start();
    await player.open(Media(proxy.streamUrl), play: true);

    final deadline = DateTime.now().add(const Duration(seconds: 15));
    while (DateTime.now().isBefore(deadline)) {
      if (player.playing && player.position > const Duration(milliseconds: 300)) {
        break;
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    expect(player.playing, isTrue);
    expect(player.position, greaterThan(const Duration(milliseconds: 250)));

    final startupMs = startPlaySw.elapsedMilliseconds;

    await player.seek(const Duration(seconds: 8));
    final seekDeadline = DateTime.now().add(const Duration(seconds: 10));
    while (DateTime.now().isBefore(seekDeadline)) {
      if (player.position >= const Duration(seconds: 7)) break;
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    expect(player.position, greaterThanOrEqualTo(const Duration(seconds: 7)));

    stopwatch.stop();
    final elapsedSecs = stopwatch.elapsedMilliseconds / 1000.0;
    final mbps = elapsedSecs > 0
        ? (totalBytesSent * 8 / 1000000.0) / elapsedSecs
        : 0.0;

    // Stop prefetch/stream cleanly before tearing down PeerConnections.
    closing = true;
    await proxy.dispose();
    await sendQueue.catchError((_) {});

    // ignore: avoid_print
    print('[MODE_A_SPIKE] PASS startupMs=$startupMs '
        'bytesSent=$totalBytesSent elapsed=${elapsedSecs.toStringAsFixed(2)}s '
        'throughputMbps=${mbps.toStringAsFixed(2)} '
        'backpressurePauses=$backpressurePauses');

    await cache.dispose();
  });
}
