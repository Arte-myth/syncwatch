import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;

import 'chunk_cache.dart';

typedef FetchChunkCallback = Future<Uint8List> Function(
  int chunkIndex, {
  required bool urgent,
});

/// Viewer-side HTTP Range proxy bound strictly to `127.0.0.1` on a random
/// token path. Translates libmpv byte-range requests (including end-of-file
/// index seeks) into prioritized chunk fetches backed by [ChunkDiskCache].
class LoopbackMediaProxy {
  LoopbackMediaProxy({
    required this.fileSize,
    required this.cache,
    required this.fetchChunk,
    this.prefetchAheadChunks = 16,
  });

  final int fileSize;
  final ChunkDiskCache cache;
  final FetchChunkCallback fetchChunk;
  final int prefetchAheadChunks;

  HttpServer? _server;
  late final String _token;
  final Map<int, Future<Uint8List>> _inflight = {};
  final ChunkPriorityScheduler _scheduler = ChunkPriorityScheduler();
  bool _disposed = false;

  int get port => _server?.port ?? 0;
  String get streamUrl => 'http://127.0.0.1:$port/stream/$_token';

  Future<void> start() async {
    await cache.init();
    _token = _randomToken();
    _server = await shelf_io.serve(
      _handleRequest,
      InternetAddress.loopbackIPv4,
      0,
    );
  }

  Future<Uint8List> _getOrFetchChunk(int index, {required bool urgent}) async {
    final cached = await cache.readChunk(index);
    if (cached != null) return cached;

    final existing = _inflight[index];
    if (existing != null) return existing;

    final future = fetchChunk(index, urgent: urgent).then((bytes) async {
      await cache.putChunk(index, bytes);
      return bytes;
    }).whenComplete(() {
      _inflight.remove(index);
      _scheduler.markDone(index);
    });

    _inflight[index] = future;
    return future;
  }

  void _triggerPrefetch(int fromChunk) {
    if (_disposed) return;
    final total = cache.totalChunks;
    for (var i = 1; i <= prefetchAheadChunks; i++) {
      final idx = fromChunk + i;
      if (idx >= total) break;
      if (!cache.hasChunk(idx) && !_inflight.containsKey(idx)) {
        _scheduler.enqueuePrefetch(idx);
      }
    }
    _drainPrefetch();
  }

  bool _draining = false;

  Future<void> _drainPrefetch() async {
    if (_draining || _disposed) return;
    _draining = true;
    try {
      while (!_disposed && _scheduler.hasPending) {
        final next = _scheduler.nextToFetch();
        if (next == null) break;
        try {
          await _getOrFetchChunk(next, urgent: false);
        } on Exception {
          break;
        }
      }
    } finally {
      _draining = false;
    }
  }

  Future<Response> _handleRequest(Request request) async {
    if (request.url.path != 'stream/$_token') {
      return Response.forbidden('Invalid proxy token');
    }

    final rangeHeader = request.headers['range'];
    int start = 0;
    int end = fileSize - 1;
    bool isPartial = false;

    if (rangeHeader != null) {
      final parsed = _parseRange(rangeHeader, fileSize);
      if (parsed == null) {
        return Response(
          416,
          headers: {'Content-Range': 'bytes */$fileSize'},
        );
      }
      start = parsed.$1;
      end = parsed.$2;
      isPartial = true;
    }

    final length = end - start + 1;
    final headers = <String, String>{
      'Accept-Ranges': 'bytes',
      'Content-Type': 'application/octet-stream',
      'Content-Length': '$length',
      if (isPartial) 'Content-Range': 'bytes $start-$end/$fileSize',
    };

    if (request.method == 'HEAD') {
      return Response(isPartial ? 206 : 200, headers: headers);
    }

    final stream = _streamRange(start, end);
    return Response(
      isPartial ? 206 : 200,
      body: stream,
      headers: headers,
    );
  }

  Stream<List<int>> _streamRange(int start, int end) async* {
    final chunkSize = cache.chunkSize;
    var cursor = start;
    while (cursor <= end && !_disposed) {
      final chunkIdx = cursor ~/ chunkSize;
      final chunkStart = chunkIdx * chunkSize;
      final data = await _getOrFetchChunk(chunkIdx, urgent: true);

      // Schedule background prefetch ahead of current cursor
      _triggerPrefetch(chunkIdx);

      final sliceStart = cursor - chunkStart;
      final remainingInRange = end - cursor + 1;
      final availableInChunk = data.length - sliceStart;
      if (availableInChunk <= 0) break;
      final take =
          remainingInRange < availableInChunk ? remainingInRange : availableInChunk;

      yield data.sublist(sliceStart, sliceStart + take);
      cursor += take;
    }
  }

  static (int, int)? _parseRange(String header, int totalLength) {
    final m = RegExp(r'^bytes=(\d*)-(\d*)$').firstMatch(header.trim());
    if (m == null || totalLength <= 0) return null;

    final startStr = m.group(1) ?? '';
    final endStr = m.group(2) ?? '';
    if (startStr.isEmpty && endStr.isEmpty) return null;

    int start;
    int end;
    if (startStr.isEmpty) {
      final suffix = int.tryParse(endStr);
      if (suffix == null || suffix <= 0) return null;
      start = (totalLength - suffix).clamp(0, totalLength - 1);
      end = totalLength - 1;
    } else {
      start = int.tryParse(startStr) ?? -1;
      end = endStr.isEmpty
          ? totalLength - 1
          : (int.tryParse(endStr) ?? -1).clamp(0, totalLength - 1);
    }

    if (start < 0 || start >= totalLength || end < start) return null;
    return (start, end);
  }

  static String _randomToken() {
    final rng = Random.secure();
    const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
    return List.generate(24, (_) => chars[rng.nextInt(chars.length)]).join();
  }

  Future<void> dispose() async {
    _disposed = true;
    await _server?.close(force: true);
    _server = null;
  }
}
