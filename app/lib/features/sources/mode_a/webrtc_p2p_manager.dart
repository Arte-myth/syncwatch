import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:http/http.dart' as http;

import '../../room/data/room_client.dart';
import 'bandwidth_probe.dart';
import 'chunk_cache.dart';
import 'chunk_protocol.dart';
import 'host_file_server.dart';

enum PeerLinkType {
  connecting,
  direct,
  relayed,
}

/// Manages Mode A WebRTC DataChannels, STUN + TURN credential negotiation,
/// host-to-viewer & peer-assisted chunk transfers, SHA-256 verification, and
/// direct-vs-relayed ICE link telemetry.
class WebRtcP2pManager extends ChangeNotifier {
  WebRtcP2pManager({
    required this.client,
    required this.localMemberId,
    required this.serverBaseUrl,
    http.Client? httpClient,
  })  : _http = httpClient ?? http.Client(),
        _ownsHttp = httpClient == null {
    _msgSub = client.messageStream.listen(_onRoomMessage);
  }

  final RoomClient client;
  final String localMemberId;
  final String serverBaseUrl;
  final http.Client _http;
  final bool _ownsHttp;

  final Map<String, RTCPeerConnection> _peers = {};
  final Map<String, RTCDataChannel> _channels = {};
  final Map<String, Future<void>> _sendQueues = {};
  final Map<String, PeerLinkType> _linkTypes = {};
  final Map<String, ChunkAssembler> _assemblers = {};
  final Map<int, Completer<Uint8List>> _pendingChunkRequests = {};

  StreamSubscription<Map<String, dynamic>>? _msgSub;
  List<Map<String, dynamic>> _iceServers = const [
    {'urls': 'stun:stun.l.google.com:19302'},
  ];

  // Host state
  HostFileServer? _hostServer;
  int _hostChunkSize = 512 * 1024;
  ChunkManifest? _hostManifest;
  bool _sharingPaused = false;
  final UploadRateLimiter _uploadLimiter = UploadRateLimiter();
  String? _hostMemberId;

  // Viewer cache & peer directory
  ChunkDiskCache? _viewerCache;
  List<String> _expectedHashes = const [];
  PeerChunkDirectory? _directory;
  Timer? _chunkMapTimer;
  Timer? _statsTimer;
  bool _disposed = false;

  Map<String, PeerLinkType> get linkTypes => Map.unmodifiable(_linkTypes);
  bool get sharingPaused => _sharingPaused;
  int? get uploadCapBytesPerSec => _uploadLimiter.maxBytesPerSecond;
  ChunkManifest? get hostManifest => _hostManifest;

  set uploadCapBytesPerSec(int? bytesPerSec) {
    _uploadLimiter.maxBytesPerSecond = bytesPerSec;
    notifyListeners();
  }

  void setSharingPaused(bool paused) {
    _sharingPaused = paused;
    notifyListeners();
  }

  Future<void> refreshIceServers(String roomCode) async {
    try {
      final base = serverBaseUrl.trim().replaceAll(RegExp(r'/+$'), '');
      final uri = Uri.parse(
        '$base/rooms/${roomCode.trim().toUpperCase()}/turn-credentials?memberId=$localMemberId',
      );
      final resp = await _http.get(uri).timeout(const Duration(seconds: 6));
      if (resp.statusCode != 200) return;

      final json = jsonDecode(resp.body) as Map<String, dynamic>;
      final uris = (json['uris'] as List<dynamic>? ?? const [])
          .whereType<String>()
          .toList();
      final configured = json['configured'] as bool? ?? false;
      final username = json['username'] as String?;
      final credential = json['credential'] as String?;

      if (uris.isEmpty) return;
      _iceServers = [
        for (final u in uris)
          if (configured && u.startsWith('turn'))
            {
              'urls': u,
              if (username != null) 'username': username,
              if (credential != null) 'credential': credential,
            }
          else
            {'urls': u},
      ];
    } on Exception {
      // Retain public STUN fallback when TURN endpoint is unreachable.
    }
  }

  /// Starts hosting [filePath] for [viewerMemberIds]. Computes chunk manifest in
  /// the background without blocking startup.
  Future<HostFileServer> startHosting({
    required String roomCode,
    required String filePath,
    required List<String> viewerMemberIds,
    int chunkSize = 512 * 1024,
  }) async {
    await stopAll();
    _hostMemberId = localMemberId;
    _hostChunkSize = chunkSize;
    _sharingPaused = false;
    await refreshIceServers(roomCode);

    final server = HostFileServer(filePath: filePath);
    await server.start();
    _hostServer = server;

    // Generate SHA-256 manifest asynchronously so playback starts immediately.
    unawaited(
      ChunkManifest.fromFile(filePath, chunkSize: chunkSize).then((m) {
        if (!_disposed && _hostServer == server) {
          _hostManifest = m;
          notifyListeners();
        }
      }),
    );

    for (final peerId in viewerMemberIds) {
      if (peerId == localMemberId) continue;
      await connectToPeer(peerId, initiator: true);
    }
    _startStatsPolling();
    return server;
  }

  /// Configures viewer-side chunk fetching and peer-assisted relay for a remote
  /// host file.
  Future<void> startViewing({
    required String roomCode,
    required String hostMemberId,
    required ChunkDiskCache cache,
    required List<String> peerMemberIds,
    List<String> expectedHashes = const [],
  }) async {
    await stopAll();
    _hostMemberId = hostMemberId;
    _viewerCache = cache;
    _expectedHashes = expectedHashes;
    _directory = PeerChunkDirectory(hostMemberId: hostMemberId);

    await refreshIceServers(roomCode);
    await cache.init();

    // Connect to host and other viewers (viewers initiate to host if needed,
    // plus offer peer relay connections deterministically by memberId order).
    await connectToPeer(hostMemberId, initiator: true);
    for (final peerId in peerMemberIds) {
      if (peerId == localMemberId || peerId == hostMemberId) continue;
      final initiator = localMemberId.compareTo(peerId) < 0;
      if (initiator) {
        await connectToPeer(peerId, initiator: true);
      }
    }

    _chunkMapTimer?.cancel();
    _chunkMapTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      final cached = _viewerCache?.cachedChunkIndices;
      if (cached != null && cached.isNotEmpty) {
        client.send({
          'type': 'chunkMap',
          'chunks': cached,
        });
      }
    });
    _startStatsPolling();
  }

  Future<void> connectToPeer(
    String peerId, {
    required bool initiator,
  }) async {
    if (_peers.containsKey(peerId) || _disposed) return;

    final pc = await createPeerConnection({
      'iceServers': _iceServers,
    });
    _peers[peerId] = pc;
    _linkTypes[peerId] = PeerLinkType.connecting;
    _assemblers[peerId] = ChunkAssembler();
    notifyListeners();

    pc.onIceCandidate = (candidate) {
      if (candidate.candidate == null || _disposed) return;
      client.send({
        'type': 'webrtc.ice',
        'toMemberId': peerId,
        'candidate': {
          'candidate': candidate.candidate,
          'sdpMid': candidate.sdpMid,
          'sdpMLineIndex': candidate.sdpMLineIndex,
        },
      });
    };

    pc.onIceConnectionState = (state) {
      if (state == RTCIceConnectionState.RTCIceConnectionStateConnected ||
          state == RTCIceConnectionState.RTCIceConnectionStateCompleted) {
        unawaited(_updatePeerLinkType(peerId, pc));
      } else if (state == RTCIceConnectionState.RTCIceConnectionStateFailed ||
          state == RTCIceConnectionState.RTCIceConnectionStateClosed) {
        _directory?.removePeer(peerId);
      }
    };

    if (initiator) {
      final dc = await pc.createDataChannel(
        'chunks',
        RTCDataChannelInit()..ordered = true,
      );
      _attachDataChannel(peerId, dc);

      final offer = await pc.createOffer();
      await pc.setLocalDescription(offer);
      client.send({
        'type': 'webrtc.offer',
        'toMemberId': peerId,
        'sdp': offer.sdp,
      });
    } else {
      pc.onDataChannel = (dc) {
        _attachDataChannel(peerId, dc);
      };
    }
  }

  void _attachDataChannel(String peerId, RTCDataChannel dc) {
    dc.bufferedAmountLowThreshold = 512 * 1024;
    _channels[peerId] = dc;

    dc.onMessage = (RTCDataChannelMessage msg) {
      if (!msg.isBinary) {
        _handleTextDcMessage(peerId, dc, msg.text);
        return;
      }

      final frame = ChunkFrameCodec.decode(msg.binary);
      if (frame == null) return;
      final assembler = _assemblers.putIfAbsent(peerId, ChunkAssembler.new);
      final completed = assembler.acceptFrame(frame);
      if (completed == null) return;

      final expected = frame.chunkIndex < _expectedHashes.length
          ? _expectedHashes[frame.chunkIndex]
          : null;
      if (!ChunkManifest.verifyChunk(completed, expected)) {
        final c = _pendingChunkRequests.remove(frame.chunkIndex);
        c?.completeError(
          StateError('Chunk ${frame.chunkIndex} SHA-256 mismatch from $peerId'),
        );
        return;
      }

      _pendingChunkRequests.remove(frame.chunkIndex)?.complete(completed);
    };
  }

  void _handleTextDcMessage(
    String peerId,
    RTCDataChannel dc,
    String text,
  ) {
    final decoded = jsonDecode(text);
    if (decoded is! Map<String, dynamic>) return;
    final type = decoded['type'] as String?;

    if (type == 'getChunk') {
      final idx = (decoded['index'] as num?)?.toInt();
      if (idx == null) return;
      _enqueueServeChunk(peerId, dc, idx);
    } else if (type == 'chunkError') {
      final idx = (decoded['index'] as num?)?.toInt();
      final msg = decoded['message'] as String? ?? 'Peer cannot serve chunk';
      if (idx != null) {
        _pendingChunkRequests.remove(idx)?.completeError(StateError(msg));
      }
    }
  }

  void _enqueueServeChunk(String peerId, RTCDataChannel dc, int chunkIndex) {
    final prev = _sendQueues[peerId] ?? Future<void>.value();
    _sendQueues[peerId] = prev.then((_) async {
      if (_disposed) return;

      if (_sharingPaused) {
        await dc.send(
          RTCDataChannelMessage(
            jsonEncode({
              'type': 'chunkError',
              'index': chunkIndex,
              'message': 'Host paused sharing',
            }),
          ),
        );
        return;
      }

      Uint8List? chunkBytes;
      final hostServer = _hostServer;
      if (hostServer != null) {
        final offset = chunkIndex * _hostChunkSize;
        if (offset >= 0 && offset < hostServer.fileLength) {
          final raw = await hostServer.readSlice(offset, _hostChunkSize);
          chunkBytes = Uint8List.fromList(raw);
        }
      } else {
        // Peer-assisted relay: serve directly from local verified disk cache.
        chunkBytes = await _viewerCache?.readChunk(chunkIndex);
      }

      if (chunkBytes == null) {
        await dc.send(
          RTCDataChannelMessage(
            jsonEncode({
              'type': 'chunkError',
              'index': chunkIndex,
              'message': 'Chunk unavailable',
            }),
          ),
        );
        return;
      }

      const frameSize = ChunkFrameCodec.defaultFramePayloadBytes;
      for (var off = 0; off < chunkBytes.length; off += frameSize) {
        if (_disposed || dc.state != RTCDataChannelState.RTCDataChannelOpen) {
          break;
        }
        int buffered = 0;
        try {
          buffered = await dc.getBufferedAmount();
        } on Exception {
          break;
        }
        if (buffered > 2 * 1024 * 1024) {
          await Future<void>.delayed(const Duration(milliseconds: 12));
        }

        final end = (off + frameSize) < chunkBytes.length
            ? (off + frameSize)
            : chunkBytes.length;
        final payload = Uint8List.fromList(chunkBytes.sublist(off, end));
        await _uploadLimiter.throttle(payload.length);

        final frame = ChunkFrameCodec.encode(
          chunkIndex: chunkIndex,
          totalChunkLength: chunkBytes.length,
          offset: off,
          payload: payload,
        );
        await dc.send(RTCDataChannelMessage.fromBinary(frame));
      }
    });
  }

  /// Requests [chunkIndex] from an eligible cached viewer peer first,
  /// automatically falling back to the host if the peer fails or times out.
  Future<Uint8List> fetchChunkFromSwarm(
    int chunkIndex, {
    required bool urgent,
  }) async {
    final existing = _pendingChunkRequests[chunkIndex];
    if (existing != null) return existing.future;

    final openPeers = _channels.entries
        .where((e) => e.value.state == RTCDataChannelState.RTCDataChannelOpen)
        .map((e) => e.key)
        .toSet();

    final hostId = _hostMemberId;
    if (hostId == null || !openPeers.contains(hostId)) {
      if (openPeers.isEmpty) {
        throw StateError('No open P2P data channels for Mode A transfer');
      }
    }

    final targetPeer = _directory?.selectPeerForChunk(
          chunkIndex,
          connectedPeerIds: openPeers,
        ) ??
        hostId ??
        openPeers.first;

    try {
      return await _requestChunkFromPeer(targetPeer, chunkIndex).timeout(
        Duration(seconds: targetPeer == hostId ? 15 : 4),
      );
    } on Exception catch (_) {
      if (hostId != null && targetPeer != hostId && openPeers.contains(hostId)) {
        return _requestChunkFromPeer(hostId, chunkIndex).timeout(
          const Duration(seconds: 15),
        );
      }
      rethrow;
    }
  }

  Future<Uint8List> _requestChunkFromPeer(String peerId, int chunkIndex) async {
    final dc = _channels[peerId];
    if (dc == null || dc.state != RTCDataChannelState.RTCDataChannelOpen) {
      throw StateError('Peer $peerId data channel not open');
    }
    final completer = Completer<Uint8List>();
    _pendingChunkRequests[chunkIndex] = completer;
    await dc.send(
      RTCDataChannelMessage(
        jsonEncode({'type': 'getChunk', 'index': chunkIndex}),
      ),
    );
    return completer.future;
  }

  Future<void> _onRoomMessage(Map<String, dynamic> msg) async {
    if (_disposed) return;
    final type = msg['type'] as String?;
    final fromId = msg['fromMemberId'] as String?;

    if (type == 'chunkMap' && fromId != null) {
      final list = (msg['chunks'] as List<dynamic>? ?? const [])
          .whereType<num>()
          .map((n) => n.toInt())
          .toList();
      _directory?.updatePeerChunkMap(fromId, list);
      return;
    }

    if (fromId == null) return;
    if (type == 'webrtc.offer') {
      final sdp = msg['sdp'] as String?;
      if (sdp == null) return;
      await connectToPeer(fromId, initiator: false);
      final pc = _peers[fromId];
      if (pc == null) return;
      await pc.setRemoteDescription(RTCSessionDescription(sdp, 'offer'));
      final answer = await pc.createAnswer();
      await pc.setLocalDescription(answer);
      client.send({
        'type': 'webrtc.answer',
        'toMemberId': fromId,
        'sdp': answer.sdp,
      });
    } else if (type == 'webrtc.answer') {
      final sdp = msg['sdp'] as String?;
      final pc = _peers[fromId];
      if (sdp == null || pc == null) return;
      await pc.setRemoteDescription(RTCSessionDescription(sdp, 'answer'));
    } else if (type == 'webrtc.ice') {
      final candMap = msg['candidate'];
      final pc = _peers[fromId];
      if (candMap is! Map<String, dynamic> || pc == null) return;
      final candidate = RTCIceCandidate(
        candMap['candidate'] as String? ?? '',
        candMap['sdpMid'] as String?,
        (candMap['sdpMLineIndex'] as num?)?.toInt(),
      );
      await pc.addCandidate(candidate);
    }
  }

  void _startStatsPolling() {
    _statsTimer?.cancel();
    _statsTimer = Timer.periodic(const Duration(seconds: 4), (_) {
      for (final entry in _peers.entries) {
        unawaited(_updatePeerLinkType(entry.key, entry.value));
      }
    });
  }

  Future<void> _updatePeerLinkType(String peerId, RTCPeerConnection pc) async {
    try {
      final reports = await pc.getStats();
      String? localCandId;
      for (final r in reports) {
        if (r.type == 'candidate-pair' &&
            (r.values['nominated'] == true || r.values['state'] == 'succeeded')) {
          localCandId = r.values['localCandidateId'] as String?;
          break;
        }
      }
      if (localCandId != null) {
        for (final r in reports) {
          if (r.id == localCandId && r.type == 'local-candidate') {
            final cType = (r.values['candidateType'] as String?) ?? '';
            final next = cType == 'relay'
                ? PeerLinkType.relayed
                : PeerLinkType.direct;
            if (_linkTypes[peerId] != next) {
              _linkTypes[peerId] = next;
              notifyListeners();
            }
            return;
          }
        }
      }
    } on Exception {
      // Ignore transient stats errors on closing peer connections.
    }
  }

  Future<void> stopAll() async {
    _chunkMapTimer?.cancel();
    _chunkMapTimer = null;
    _statsTimer?.cancel();
    _statsTimer = null;

    for (final c in _pendingChunkRequests.values) {
      if (!c.isCompleted) {
        c.completeError(StateError('Mode A transfer stopped'));
      }
    }
    _pendingChunkRequests.clear();

    for (final dc in _channels.values) {
      try {
        await dc.close();
      } on Exception {
        // Ignore errors while closing data channels on teardown.
      }
    }
    _channels.clear();
    _sendQueues.clear();
    _assemblers.clear();
    _linkTypes.clear();

    for (final pc in _peers.values) {
      try {
        await pc.close();
      } on Exception {
        // Ignore errors while closing peer connections on teardown.
      }
    }
    _peers.clear();

    await _hostServer?.dispose();
    _hostServer = null;
    _hostManifest = null;
    await _viewerCache?.dispose();
    _viewerCache = null;
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_msgSub?.cancel());
    unawaited(stopAll());
    if (_ownsHttp) _http.close();
    super.dispose();
  }
}
