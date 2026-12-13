import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:syncwatch/features/sources/mode_a/bandwidth_probe.dart';
import 'package:syncwatch/features/sources/mode_a/chunk_cache.dart';
import 'package:syncwatch/features/sources/mode_a/chunk_protocol.dart';
import 'package:syncwatch/features/sources/mode_a/host_file_server.dart';
import 'package:syncwatch/features/sources/mode_a/loopback_proxy.dart';

void main() {
  group('ChunkFrameCodec & ChunkAssembler', () {
    test('reassembles interleaved concurrent multi-chunk binary frames', () {
      final assembler = ChunkAssembler();
      final c0 = Uint8List.fromList(List.generate(100, (i) => i % 256));
      final c1 = Uint8List.fromList(List.generate(80, (i) => (255 - i) % 256));

      final c0p1 = ChunkFrameCodec.encode(
        chunkIndex: 0,
        totalChunkLength: 100,
        offset: 0,
        payload: Uint8List.sublistView(c0, 0, 50),
      );
      final c1p1 = ChunkFrameCodec.encode(
        chunkIndex: 1,
        totalChunkLength: 80,
        offset: 0,
        payload: Uint8List.sublistView(c1, 0, 40),
      );
      final c1p2 = ChunkFrameCodec.encode(
        chunkIndex: 1,
        totalChunkLength: 80,
        offset: 40,
        payload: Uint8List.sublistView(c1, 40, 80),
      );
      final c0p2 = ChunkFrameCodec.encode(
        chunkIndex: 0,
        totalChunkLength: 100,
        offset: 50,
        payload: Uint8List.sublistView(c0, 50, 100),
      );

      expect(assembler.acceptFrame(ChunkFrameCodec.decode(c0p1)!), isNull);
      expect(assembler.acceptFrame(ChunkFrameCodec.decode(c1p1)!), isNull);

      final done1 = assembler.acceptFrame(ChunkFrameCodec.decode(c1p2)!);
      expect(done1, orderedEquals(c1));

      final done0 = assembler.acceptFrame(ChunkFrameCodec.decode(c0p2)!);
      expect(done0, orderedEquals(c0));
    });
  });

  group('ChunkDiskCache', () {
    test('verifies SHA-256 hash and evicts least-recently-used chunk',
        () async {
      final dir = await Directory.systemTemp.createTemp('sw_cache_test_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });

      final cache = ChunkDiskCache(
        cacheDir: dir,
        fileSize: 300,
        chunkSize: 100,
        maxCacheBytes: 200,
      );
      await cache.init();

      final b0 = Uint8List.fromList(List.filled(100, 1));
      final b1 = Uint8List.fromList(List.filled(100, 2));
      final b2 = Uint8List.fromList(List.filled(100, 3));

      final h0 = sha256.convert(b0).toString();
      expect(await cache.putChunk(0, b0, expectedSha256: 'wrong'), isFalse);
      expect(await cache.putChunk(0, b0, expectedSha256: h0), isTrue);
      expect(await cache.putChunk(1, b1), isTrue);

      // Touch chunk 0 so chunk 1 becomes LRU.
      expect(await cache.readChunk(0), orderedEquals(b0));

      // Adding chunk 2 (100B -> 300B > 200B max) must evict chunk 1, keep 0 & 2.
      expect(await cache.putChunk(2, b2), isTrue);
      expect(cache.hasChunk(0), isTrue);
      expect(cache.hasChunk(1), isFalse);
      expect(cache.hasChunk(2), isTrue);
      await cache.dispose();
    });
  });

  group('PeerChunkDirectory & BandwidthProbe', () {
    test('prefers viewer seeders over host and rotates across viewers', () {
      final dir = PeerChunkDirectory(hostMemberId: 'host');
      dir.updatePeerChunkMap('viewer-a', [0, 1]);
      dir.updatePeerChunkMap('viewer-b', [1, 2]);

      const connected = {'host', 'viewer-a', 'viewer-b'};
      expect(
        dir.selectPeerForChunk(1, connectedPeerIds: connected),
        'viewer-a',
      );
      expect(
        dir.selectPeerForChunk(1, connectedPeerIds: connected),
        'viewer-b',
      );
      // Chunk 5 only exists on host
      expect(
        dir.selectPeerForChunk(5, connectedPeerIds: connected),
        'host',
      );
    });

    test('evaluates upload sufficiency with peer relay factor', () {
      // 80 MB over 80 s => 8 Mbps stream.
      // 3 viewers with peer relay => ~9.2 Mbps required.
      final ok = BandwidthProbe.evaluate(
        fileSizeBytes: 80 * 1000 * 1000,
        durationMs: 80 * 1000,
        viewerCount: 3,
        measuredUploadMbps: 25.0,
      );
      expect(ok.sufficient, isTrue);
      expect(ok.requiredUploadMbps, closeTo(9.2, 0.2));

      final low = BandwidthProbe.evaluate(
        fileSizeBytes: 80 * 1000 * 1000,
        durationMs: 80 * 1000,
        viewerCount: 3,
        measuredUploadMbps: 5.0,
      );
      expect(low.sufficient, isFalse);
      expect(low.warningMessage, isNotNull);
    });
  });

  group('HostFileServer & LoopbackMediaProxy', () {
    test('serves exact HTTP Range requests and rejects bad tokens', () async {
      final tempFile = File(
        '${Directory.systemTemp.path}${Platform.pathSeparator}sw_range_test.bin',
      );
      final data = Uint8List.fromList(List.generate(1024, (i) => i % 251));
      await tempFile.writeAsBytes(data);
      addTearDown(() async {
        if (await tempFile.exists()) await tempFile.delete();
      });

      final server = HostFileServer(filePath: tempFile.path);
      await server.start();
      addTearDown(server.dispose);

      final client = http.Client();
      addTearDown(client.close);

      final bad = await client.get(
        Uri.parse('http://127.0.0.1:${server.port}/media/badtoken'),
      );
      expect(bad.statusCode, 403);

      final rangeResp = await client.get(
        Uri.parse(server.localUrl),
        headers: {'Range': 'bytes=100-199'},
      );
      expect(rangeResp.statusCode, 206);
      expect(rangeResp.headers['content-range'], 'bytes 100-199/1024');
      expect(rangeResp.bodyBytes, orderedEquals(data.sublist(100, 200)));

      // Proxy test backed by in-memory chunk fetch from HostFileServer slices.
      final cacheDir = await Directory.systemTemp.createTemp('sw_proxy_unit_');
      final cache = ChunkDiskCache(
        cacheDir: cacheDir,
        fileSize: data.length,
        chunkSize: 256,
      );
      final proxy = LoopbackMediaProxy(
        fileSize: data.length,
        cache: cache,
        prefetchAheadChunks: 1,
        fetchChunk: (idx, {required bool urgent}) async {
          final slice = await server.readSlice(idx * 256, 256);
          return Uint8List.fromList(slice);
        },
      );
      await proxy.start();
      addTearDown(() async {
        await proxy.dispose();
        await cache.dispose();
      });

      final proxyResp = await client.get(
        Uri.parse(proxy.streamUrl),
        headers: {'Range': 'bytes=900-1023'},
      );
      expect(proxyResp.statusCode, 206);
      expect(proxyResp.bodyBytes, orderedEquals(data.sublist(900, 1024)));
    });
  });
}
