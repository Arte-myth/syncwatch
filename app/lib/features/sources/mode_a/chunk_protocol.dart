import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// Binary wire framing for Mode A chunks over WebRTC DataChannels.
/// Header layout (12 bytes big-endian):
///   bytes 0..3 : uint32 chunkIndex
///   bytes 4..7 : uint32 totalChunkLength
///   bytes 8..11: uint32 byteOffsetWithinChunk
/// Followed by frame payload bytes (<= 64 KiB for SCTP safety).
class ChunkFrameCodec {
  ChunkFrameCodec._();

  static const int headerBytes = 12;
  static const int defaultFramePayloadBytes = 64 * 1024;

  static Uint8List encode({
    required int chunkIndex,
    required int totalChunkLength,
    required int offset,
    required Uint8List payload,
  }) {
    final out = Uint8List(headerBytes + payload.length);
    final bd = ByteData.sublistView(out);
    bd.setUint32(0, chunkIndex, Endian.big);
    bd.setUint32(4, totalChunkLength, Endian.big);
    bd.setUint32(8, offset, Endian.big);
    out.setRange(headerBytes, out.length, payload);
    return out;
  }

  static DecodedChunkFrame? decode(Uint8List packet) {
    if (packet.length < headerBytes) return null;
    final bd = ByteData.sublistView(packet);
    return DecodedChunkFrame(
      chunkIndex: bd.getUint32(0, Endian.big),
      totalChunkLength: bd.getUint32(4, Endian.big),
      offset: bd.getUint32(8, Endian.big),
      payload: Uint8List.sublistView(packet, headerBytes),
    );
  }
}

class DecodedChunkFrame {
  const DecodedChunkFrame({
    required this.chunkIndex,
    required this.totalChunkLength,
    required this.offset,
    required this.payload,
  });

  final int chunkIndex;
  final int totalChunkLength;
  final int offset;
  final Uint8List payload;
}

/// Reassembles out-of-order/multiplexed binary frames into complete verified
/// chunks, safe when `mpv` issues concurrent Byte-Range reads (e.g., header
/// + MKV Cues index at EOF + prefetch).
class ChunkAssembler {
  final Map<int, _ChunkBuffer> _partial = {};

  Uint8List? acceptFrame(DecodedChunkFrame frame) {
    final total = frame.totalChunkLength;
    if (total <= 0) {
      return frame.payload.isEmpty ? Uint8List(0) : null;
    }
    final buf = _partial.putIfAbsent(
      frame.chunkIndex,
      () => _ChunkBuffer(total),
    );
    buf.write(frame.offset, frame.payload);
    if (buf.isComplete) {
      _partial.remove(frame.chunkIndex);
      return buf.bytes;
    }
    return null;
  }

  void clear() => _partial.clear();
}

class _ChunkBuffer {
  _ChunkBuffer(this.totalLength) : bytes = Uint8List(totalLength);

  final int totalLength;
  final Uint8List bytes;
  final Set<int> _receivedOffsets = {};
  int _receivedBytes = 0;

  bool get isComplete => _receivedBytes >= totalLength;

  void write(int offset, Uint8List payload) {
    if (offset < 0 || offset >= totalLength) return;
    if (_receivedOffsets.contains(offset)) return;
    final maxCopy = totalLength - offset;
    final len = payload.length < maxCopy ? payload.length : maxCopy;
    bytes.setRange(offset, offset + len, payload);
    _receivedOffsets.add(offset);
    _receivedBytes += len;
  }
}

/// Computes SHA-256 hashes per chunk for host verification and tracks which
/// viewers have cached which chunks (peer-assisted relay).
class ChunkManifest {
  const ChunkManifest({
    required this.fileSize,
    required this.chunkSize,
    required this.hashes,
  });

  final int fileSize;
  final int chunkSize;
  final List<String> hashes;

  int get totalChunks => hashes.length;

  static Future<ChunkManifest> fromFile(
    String path, {
    int chunkSize = 512 * 1024,
  }) async {
    final file = File(path);
    final length = await file.length();
    final hashes = <String>[];
    final raf = await file.open();
    try {
      var offset = 0;
      while (offset < length) {
        final toRead = (length - offset) < chunkSize
            ? (length - offset)
            : chunkSize;
        final buf = await raf.read(toRead);
        hashes.add(sha256.convert(buf).toString());
        offset += buf.length;
      }
    } finally {
      await raf.close();
    }
    return ChunkManifest(
      fileSize: length,
      chunkSize: chunkSize,
      hashes: hashes,
    );
  }

  String? expectedHash(int index) {
    if (index < 0 || index >= hashes.length) return null;
    return hashes[index];
  }

  static bool verifyChunk(Uint8List bytes, String? expectedSha256) {
    if (expectedSha256 == null) return true;
    return sha256.convert(bytes).toString() == expectedSha256;
  }
}

/// Tracks peer-assisted chunk availability and selects a source peer for each
/// chunk, preferring non-host viewers first so host upload approaches 1x.
class PeerChunkDirectory {
  PeerChunkDirectory({required this.hostMemberId});

  final String hostMemberId;
  final Map<String, Set<int>> _peerChunks = {};
  final Queue<String> _rotation = Queue<String>();

  void updatePeerChunkMap(String peerId, List<int> chunkIndices) {
    _peerChunks[peerId] = chunkIndices.toSet();
    if (!_rotation.contains(peerId)) {
      _rotation.addLast(peerId);
    }
  }

  void markPeerHasChunk(String peerId, int chunkIndex) {
    _peerChunks.putIfAbsent(peerId, () => <int>{}).add(chunkIndex);
    if (!_rotation.contains(peerId)) {
      _rotation.addLast(peerId);
    }
  }

  void removePeer(String peerId) {
    _peerChunks.remove(peerId);
    _rotation.remove(peerId);
  }

  /// Picks the best peer to fetch [chunkIndex] from, skipping [hostMemberId]
  /// whenever any connected viewer has already cached that chunk.
  String selectPeerForChunk(
    int chunkIndex, {
    required Set<String> connectedPeerIds,
  }) {
    final eligibleViewers = <String>[];
    for (final peerId in _rotation) {
      if (peerId == hostMemberId) continue;
      if (!connectedPeerIds.contains(peerId)) continue;
      if (_peerChunks[peerId]?.contains(chunkIndex) ?? false) {
        eligibleViewers.add(peerId);
      }
    }
    if (eligibleViewers.isNotEmpty) {
      final chosen = eligibleViewers.first;
      // Rotate so swarm load spreads evenly across viewers.
      _rotation.remove(chosen);
      _rotation.addLast(chosen);
      return chosen;
    }
    return hostMemberId;
  }
}
