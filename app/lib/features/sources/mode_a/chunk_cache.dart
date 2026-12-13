import 'dart:collection';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// Bounded on-disk LRU chunk cache (default 2 GiB) for Mode A P2P playback,
/// plus a priority scheduler ensuring urgent playhead/seek chunks always
/// preempt background prefetch chunks.
class ChunkDiskCache {
  ChunkDiskCache({
    required Directory cacheDir,
    required this.fileSize,
    this.chunkSize = 512 * 1024, // 512 KiB (within 256 KiB - 1 MiB)
    this.maxCacheBytes = 2 * 1024 * 1024 * 1024, // 2 GiB
  }) : _cacheDir = cacheDir;

  final Directory _cacheDir;
  final int fileSize;
  final int chunkSize;
  final int maxCacheBytes;

  final LinkedHashMap<int, int> _lruSizes = LinkedHashMap<int, int>();
  int _totalBytes = 0;

  int get totalChunks =>
      fileSize <= 0 ? 0 : ((fileSize + chunkSize - 1) ~/ chunkSize);

  int get cachedChunkCount => _lruSizes.length;
  int get totalCachedBytes => _totalBytes;
  List<int> get cachedChunkIndices => _lruSizes.keys.toList();

  Future<void> init() async {
    if (!await _cacheDir.exists()) {
      await _cacheDir.create(recursive: true);
    }
  }

  File _chunkFile(int index) =>
      File('${_cacheDir.path}${Platform.pathSeparator}chunk_$index.bin');

  bool hasChunk(int index) => _lruSizes.containsKey(index);

  Future<Uint8List?> readChunk(int index) async {
    if (!_lruSizes.containsKey(index)) return null;
    final file = _chunkFile(index);
    if (!await file.exists()) {
      final sz = _lruSizes.remove(index) ?? 0;
      _totalBytes -= sz;
      return null;
    }
    // Touch LRU
    final sz = _lruSizes.remove(index)!;
    _lruSizes[index] = sz;
    return file.readAsBytes();
  }

  /// Stores [bytes] for [index], optionally verifying its SHA-256 against
  /// [expectedSha256]. Evicts oldest chunks if over [maxCacheBytes].
  Future<bool> putChunk(
    int index,
    Uint8List bytes, {
    String? expectedSha256,
  }) async {
    if (expectedSha256 != null) {
      final actual = sha256.convert(bytes).toString();
      if (actual != expectedSha256) return false;
    }

    await init();
    final file = _chunkFile(index);
    await file.writeAsBytes(bytes, flush: false);

    final prevSize = _lruSizes.remove(index) ?? 0;
    _totalBytes -= prevSize;

    _lruSizes[index] = bytes.length;
    _totalBytes += bytes.length;

    while (_totalBytes > maxCacheBytes && _lruSizes.isNotEmpty) {
      final oldestIndex = _lruSizes.keys.first;
      if (oldestIndex == index) break;
      final oldestSize = _lruSizes.remove(oldestIndex) ?? 0;
      _totalBytes -= oldestSize;
      final oldFile = _chunkFile(oldestIndex);
      if (await oldFile.exists()) {
        await oldFile.delete();
      }
    }
    return true;
  }

  Future<void> dispose() async {
    _lruSizes.clear();
    _totalBytes = 0;
    if (await _cacheDir.exists()) {
      await _cacheDir.delete(recursive: true);
    }
  }
}

/// Priority chunk request scheduler: urgent seek/playhead requests (priority 0)
/// always run ahead of background prefetch requests (priority 1).
class ChunkPriorityScheduler {
  final List<int> _urgentQueue = [];
  final List<int> _prefetchQueue = [];
  final Set<int> _inFlight = {};

  void enqueueUrgent(int chunkIndex) {
    if (_inFlight.contains(chunkIndex)) return;
    _prefetchQueue.remove(chunkIndex);
    if (!_urgentQueue.contains(chunkIndex)) {
      _urgentQueue.add(chunkIndex);
    }
  }

  void enqueuePrefetch(int chunkIndex) {
    if (_inFlight.contains(chunkIndex) ||
        _urgentQueue.contains(chunkIndex) ||
        _prefetchQueue.contains(chunkIndex)) {
      return;
    }
    _prefetchQueue.add(chunkIndex);
  }

  int? nextToFetch() {
    if (_urgentQueue.isNotEmpty) {
      final idx = _urgentQueue.removeAt(0);
      _inFlight.add(idx);
      return idx;
    }
    if (_prefetchQueue.isNotEmpty) {
      final idx = _prefetchQueue.removeAt(0);
      _inFlight.add(idx);
      return idx;
    }
    return null;
  }

  void markDone(int chunkIndex) {
    _inFlight.remove(chunkIndex);
  }

  bool get hasPending => _urgentQueue.isNotEmpty || _prefetchQueue.isNotEmpty;
}
