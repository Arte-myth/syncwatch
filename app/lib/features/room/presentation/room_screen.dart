import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../../../core/player/pip_service.dart';
import '../../../core/player/player_controller.dart';
import '../../../core/player/player_provider.dart';
import '../../../core/player/player_ui_state.dart';
import '../../../core/player/window_state_service.dart';
import '../../../core/protocol/protocol_models.dart';
import '../../../core/sync/sync_engine.dart';
import '../../chat/presentation/chat_panel.dart';
import '../../player/widgets/syncwatch_video_surface.dart';
import '../../sources/local_file_source.dart';
import '../../sources/mode_a/bandwidth_probe.dart';
import '../../sources/mode_a/host_stream_source.dart';
import '../../sources/mode_a/webrtc_p2p_manager.dart';
import '../../sources/playback_source.dart';
import '../../sources/url_classifier.dart';
import '../../sources/url_source.dart';
import '../../sources/youtube_source.dart';
import '../../sources/yt_dlp_resolver.dart';
import '../../voice/voice_controller.dart';
import '../../voice/voice_controls_bar.dart';
import '../data/room_client.dart';
import '../data/user_identity_store.dart';
import 'member_list_panel.dart';
import 'settings_sheet.dart';

/// Returns true when the current primary focus is inside an [EditableText] or
/// [TextField] (such as room chat or a modal dialog).
bool isPrimaryFocusTextInput() {
  final primaryCtx = FocusManager.instance.primaryFocus?.context;
  if (primaryCtx == null) return false;
  if (primaryCtx.widget is EditableText) return true;
  if (primaryCtx.findAncestorWidgetOfExactType<EditableText>() != null) {
    return true;
  }
  return primaryCtx.findAncestorWidgetOfExactType<TextField>() != null;
}

/// Room screen integrating the custom player, sync engine, Mode B/C sources,
/// live member list, reconnect status, and three-layout text chat.
class RoomScreen extends ConsumerStatefulWidget {
  const RoomScreen({
    super.key,
    required this.roomCode,
    this.initialPassword,
    this.serverUrl,
  });

  final String roomCode;
  final String? initialPassword;
  final String? serverUrl;

  @override
  ConsumerState<RoomScreen> createState() => _RoomScreenState();
}

class _RoomScreenState extends ConsumerState<RoomScreen> {
  final FocusNode _focusNode = FocusNode();
  RoomClient? _client;
  SyncEngine? _syncEngine;
  VoiceController? _voiceCtrl;
  WebRtcP2pManager? _p2pManager;
  StreamSubscription<RoomConnectionPhase>? _phaseSub;
  StreamSubscription<Map<String, dynamic>>? _msgSub;
  StreamSubscription<String>? _errSub;

  RoomConnectionPhase _phase = RoomConnectionPhase.connecting;
  UserSettings? _settings;
  String? _memberId;
  ControlMode _controlMode = ControlMode.everyone;
  bool _waitForEveryone = true;
  PlaybackStateModel _playbackState = const PlaybackStateModel();
  List<MemberInfo> _members = const [];
  final List<ChatMessageModel> _messages = [];
  final Map<String, String> _typingUsers = {};
  final List<String> _floatingReactions = [];

  PlayerUiState _uiState = const PlayerUiState();
  bool _showDockedChat = true;
  bool _showFloatingChat = true;
  int _unreadChat = 0;
  int _sideTab = 0;
  int _localDriftMs = 0;
  String? _errorBanner;
  bool _needsLocalCopySelection = false;
  FileMatchStatus _localFileStatus = FileMatchStatus.none;
  bool _isHostingModeA = false;
  bool _modeASharingPaused = false;
  YouTubeSource? _activeYouTubeSource;
  String? _activeYouTubeVideoId;
  StreamSubscription<String>? _ytErrSub;

  @override
  void initState() {
    super.initState();
    _connect();
  }

  Future<void> _connect() async {
    final loaded = await UserIdentityStore.load();
    if (!mounted) return;
    setState(() => _settings = loaded);

    final playerCtrl = ref.read(playerControllerProvider);
    final baseUrl = widget.serverUrl ?? loaded.serverUrl;
    final client = RoomClient(serverBaseUrl: baseUrl);
    _client = client;

    final sync = SyncEngine(
      client: client,
      applyRemoteAction: playerCtrl.applyRemoteState,
      onStateChanged: (st) {
        if (mounted) setState(() => _playbackState = st);
      },
      onLocalDriftUpdated: (ms) {
        if (mounted) setState(() => _localDriftMs = ms);
      },
      onSourceRequired: _handleRemoteSourceChanged,
    );
    sync.manualOffsetMs = loaded.manualOffsetMs;
    sync.start();
    _syncEngine = sync;

    final voice = VoiceController(
      playerController: playerCtrl,
      onSyncVoiceStatus: ({bool? muted, bool? speaking}) {
        client.send({
          'type': 'settings',
          if (muted != null) 'muted': muted,
          if (speaking != null) 'speaking': speaking,
        });
      },
    )..updatePreferences(autoDuckEnabled: loaded.autoDuck);
    _voiceCtrl = voice;

    _phaseSub = client.phaseStream.listen((p) {
      if (mounted) setState(() => _phase = p);
    });
    _errSub = client.errorStream.listen((e) {
      if (mounted) setState(() => _errorBanner = e);
    });
    _msgSub = client.messageStream.listen(_handleServerMessage);

    await client.connect(
      roomCode: widget.roomCode,
      displayName: loaded.displayName,
      color: loaded.avatarColor,
      password: widget.initialPassword,
    );
  }

  WebRtcP2pManager? _ensureP2pManager() {
    if (_p2pManager != null) return _p2pManager;
    final client = _client;
    final id = _memberId;
    final settings = _settings;
    if (client == null || id == null || settings == null) return null;
    final baseUrl = widget.serverUrl ?? settings.serverUrl;
    final mgr = WebRtcP2pManager(
      client: client,
      localMemberId: id,
      serverBaseUrl: baseUrl,
    );
    _p2pManager = mgr;
    return mgr;
  }

  Future<void> _hostStreamLocalFile() async {
    final picked = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const ['mkv', 'mp4', 'avi', 'mov', 'webm', 'ts', 'm4v'],
      dialogTitle: 'Select video file to stream (Mode A)',
    );
    final path = picked?.path;
    if (path == null) return;

    final p2p = _ensureP2pManager();
    if (p2p == null) {
      setState(() => _errorBanner = 'Connect to room before hosting a stream.');
      return;
    }

    final fileLength = await File(path).length();
    final playerCtrl = ref.read(playerControllerProvider);
    final src = HostStreamSource(playerCtrl, p2pManager: p2p);
    final sourceId = const Uuid().v4();

    await src.load(
      SourceDescriptor(
        sourceId: sourceId,
        sourceType: SourceType.hostStream,
        uriOrPath: path,
        meta: const {'isHostLocal': true},
      ),
    );
    await _waitForDuration(playerCtrl);
    final durationMs = playerCtrl.duration.inMilliseconds;
    final viewers = _members.where((m) => m.id != _memberId).toList();
    final bitrateBps = BandwidthProbe.estimateBitrateBps(
      fileSizeBytes: fileLength,
      durationMs: durationMs,
    );

    if (!mounted) {
      await src.dispose();
      return;
    }

    final confirmResult = await _showModeABandwidthDialog(
      fileName: p.basename(path),
      fileSizeBytes: fileLength,
      bitrateBps: bitrateBps,
      viewerCount: viewers.length,
    );
    if (confirmResult == null) {
      await src.dispose();
      return;
    }

    p2p.uploadCapBytesPerSec = confirmResult.capBytesPerSec;

    final server = await p2p.startHosting(
      roomCode: widget.roomCode,
      filePath: path,
      viewerMemberIds: viewers.map((m) => m.id).toList(),
    );

    _syncEngine?.setSource(
      sourceId: sourceId,
      sourceType: SourceType.hostStream,
      meta: {
        'name': p.basename(path),
        'sizeBytes': server.fileLength,
        'durationMs': durationMs,
        'bitrateBps': bitrateBps,
        'chunkSize': 512 * 1024,
        'hostMemberId': _memberId,
      },
    );
    await _syncEngine?.attachSource(src, sourceId: sourceId);
    if (mounted) {
      setState(() {
        _isHostingModeA = true;
        _modeASharingPaused = false;
        _needsLocalCopySelection = false;
        _errorBanner = null;
      });
    }
  }

  Future<({int? capBytesPerSec})?> _showModeABandwidthDialog({
    required String fileName,
    required int fileSizeBytes,
    required int bitrateBps,
    required int viewerCount,
  }) async {
    final uploadCtrl = TextEditingController(text: '25');
    int? selectedCapBytes;
    final res = await showDialog<({int? capBytesPerSec})>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final measuredMbps = double.tryParse(uploadCtrl.text.trim()) ?? 0.0;
          final assessment = BandwidthProbe.evaluate(
            fileSizeBytes: fileSizeBytes,
            durationMs:
                ((fileSizeBytes * 8) / bitrateBps * 1000).round().clamp(1000, 86400000),
            viewerCount: viewerCount,
            measuredUploadMbps: measuredMbps,
          );
          return AlertDialog(
            title: const Text('Start Mode A P2P Stream'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('File: $fileName'),
                  Text(
                    'Est. Video Bitrate: ${assessment.videoBitrateMbps.toStringAsFixed(1)} Mbps • '
                    'Viewers: $viewerCount',
                  ),
                  Text(
                    'Est. Required Host Upload (peer-assisted): '
                    '${assessment.requiredUploadMbps.toStringAsFixed(1)} Mbps',
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: uploadCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Available Upload Speed (Mbps)',
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (_) => setDialogState(() {}),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<int?>(
                    initialValue: selectedCapBytes,
                    decoration: const InputDecoration(
                      labelText: 'Host Upload Cap',
                      border: OutlineInputBorder(),
                    ),
                    items: const [
                      DropdownMenuItem(value: null, child: Text('Unlimited')),
                      DropdownMenuItem(
                        value: 5 * 1000 * 1000 ~/ 8,
                        child: Text('5 Mbps'),
                      ),
                      DropdownMenuItem(
                        value: 10 * 1000 * 1000 ~/ 8,
                        child: Text('10 Mbps'),
                      ),
                      DropdownMenuItem(
                        value: 25 * 1000 * 1000 ~/ 8,
                        child: Text('25 Mbps'),
                      ),
                    ],
                    onChanged: (v) => setDialogState(() => selectedCapBytes = v),
                  ),
                  if (!assessment.sufficient && assessment.warningMessage != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Text(
                        assessment.warningMessage!,
                        style: const TextStyle(
                          color: Colors.orangeAccent,
                          fontSize: 12,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(ctx).pop(
                  (capBytesPerSec: selectedCapBytes),
                ),
                child: const Text('Start Streaming'),
              ),
            ],
          );
        },
      ),
    );
    uploadCtrl.dispose();
    return res;
  }

  Future<void> _stopModeASharing() async {
    await _p2pManager?.stopAll();
    if (mounted) {
      setState(() {
        _isHostingModeA = false;
        _modeASharingPaused = false;
      });
    }
  }

  Future<void> _handleRemoteSourceChanged(PlaybackStateModel state) async {
    final sourceId = state.sourceId;
    final type = state.sourceType;
    if (sourceId == null || type == null) return;

    final playerCtrl = ref.read(playerControllerProvider);

    if (type == SourceType.hostStream) {
      if (state.sourceMeta['hostMemberId'] == _memberId) return;
      final p2p = _ensureP2pManager();
      if (p2p == null) return;
      final src = HostStreamSource(playerCtrl, p2pManager: p2p);
      try {
        await src.load(
          SourceDescriptor(
            sourceId: sourceId,
            sourceType: SourceType.hostStream,
            uriOrPath: '',
            meta: {
              ...state.sourceMeta,
              'roomCode': widget.roomCode,
              'peerIds': _members.map((m) => m.id).toList(),
            },
          ),
        );
        await _syncEngine?.attachSource(src, sourceId: sourceId);
        if (mounted) {
          setState(() {
            _isHostingModeA = false;
            _needsLocalCopySelection = false;
            _errorBanner = null;
          });
        }
      } on Exception catch (e) {
        await src.dispose();
        if (mounted) setState(() => _errorBanner = 'Mode A stream error: $e');
      }
      return;
    }

    if (type == SourceType.youtube) {
      final videoId = state.sourceMeta['videoId'] as String?;
      if (videoId == null || videoId.isEmpty) return;
      await _attachYouTubeSource(
        sourceId: sourceId,
        videoId: videoId,
        url: state.sourceMeta['url'] as String? ?? 'https://youtu.be/$videoId',
      );
      return;
    }

    await _clearYouTubeSource();

    if (type == SourceType.url) {
      final url = state.sourceMeta['url'] as String?;
      if (url == null || url.isEmpty) return;
      final src = UrlSource(playerCtrl);
      try {
        await src.load(
          SourceDescriptor(
            sourceId: sourceId,
            sourceType: SourceType.url,
            uriOrPath: url,
            meta: state.sourceMeta,
          ),
        );
        await _syncEngine?.attachSource(src, sourceId: sourceId);
        if (mounted) {
          setState(() {
            _needsLocalCopySelection = false;
            _errorBanner = null;
          });
        }
      } on Exception catch (e) {
        await src.dispose();
        if (mounted) setState(() => _errorBanner = 'URL load error: $e');
      }
      return;
    }

    if (type == SourceType.localFile) {
      final expectedFp = state.sourceMeta['fingerprint'] as String?;
      if (expectedFp != null) {
        final cached = await FileFingerprintService.lookupCachedPath(expectedFp);
        if (cached != null) {
          await _loadLocalFileForRoom(cached, state);
          return;
        }
      }
      if (mounted) {
        setState(() {
          _needsLocalCopySelection = true;
          _localFileStatus = FileMatchStatus.unselected;
        });
        _client?.send({
          'type': 'fileStatus',
          'status': FileMatchStatus.unselected.name,
        });
      }
    }
  }

  Future<void> _loadLocalFileForRoom(
    String path,
    PlaybackStateModel state,
  ) async {
    final playerCtrl = ref.read(playerControllerProvider);
    final fp = await FileFingerprintService.compute(path);
    final src = LocalFileSource(playerCtrl);
    await src.load(
      SourceDescriptor(
        sourceId: state.sourceId ?? const Uuid().v4(),
        sourceType: SourceType.localFile,
        uriOrPath: path,
        meta: state.sourceMeta,
      ),
    );
    await _waitForDuration(playerCtrl);
    final status = FileFingerprintService.compareWithMeta(
      fp,
      state.sourceMeta,
      localDurationMs: playerCtrl.duration.inMilliseconds,
    );
    if (status == FileMatchStatus.matched) {
      await FileFingerprintService.rememberPath(fp.hash, path);
    }
    _client?.send({'type': 'fileStatus', 'status': status.name});
    await _syncEngine?.attachSource(src, sourceId: state.sourceId ?? '');
    if (mounted) {
      setState(() {
        _needsLocalCopySelection = false;
        _localFileStatus = status;
        if (status == FileMatchStatus.mismatch) {
          _errorBanner =
              'File version mismatch (different hash or duration). Adjust manual offset if needed.';
        } else {
          _errorBanner = null;
        }
      });
    }
  }

  Future<void> _waitForDuration(PlayerController playerCtrl) async {
    for (var i = 0; i < 30; i++) {
      if (playerCtrl.duration > Duration.zero) return;
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
  }

  Future<void> _hostPickLocalFile() async {
    final picked = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const ['mkv', 'mp4', 'avi', 'mov', 'webm', 'ts', 'm4v'],
      dialogTitle: 'Select your copy (Mode B)',
    );
    final path = picked?.path;
    if (path == null) return;

    final playerCtrl = ref.read(playerControllerProvider);
    final fp = await FileFingerprintService.compute(path);
    await FileFingerprintService.rememberPath(fp.hash, path);

    final sourceId = const Uuid().v4();
    final src = LocalFileSource(playerCtrl);
    await src.load(
      SourceDescriptor(
        sourceId: sourceId,
        sourceType: SourceType.localFile,
        uriOrPath: path,
      ),
    );
    await _waitForDuration(playerCtrl);

    final meta = fp.toMeta(durationMs: playerCtrl.duration.inMilliseconds);
    _syncEngine?.setSource(
      sourceId: sourceId,
      sourceType: SourceType.localFile,
      meta: meta,
    );
    _client?.send({
      'type': 'fileStatus',
      'status': FileMatchStatus.matched.name,
    });
    await _syncEngine?.attachSource(src, sourceId: sourceId);
    if (mounted) {
      setState(() {
        _needsLocalCopySelection = false;
        _localFileStatus = FileMatchStatus.matched;
      });
    }
  }

  Future<void> _viewerPickCopy() async {
    final picked = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const ['mkv', 'mp4', 'avi', 'mov', 'webm', 'ts', 'm4v'],
      dialogTitle: 'Select matching local file',
    );
    final path = picked?.path;
    if (path == null) return;
    await _loadLocalFileForRoom(path, _playbackState);
  }

  Future<void> _attachYouTubeSource({
    required String sourceId,
    required String videoId,
    required String url,
  }) async {
    await _clearYouTubeSource();
    final yt = YouTubeSource()
      ..onAdEndedResync = () {
        _syncEngine?.forceResync();
      };
    _syncEngine?.isSourceInAdBreak = () => yt.inAdBreak;
    _ytErrSub = yt.errorMessages.listen((msg) {
      if (mounted) setState(() => _errorBanner = msg);
    });
    await yt.load(
      SourceDescriptor(
        sourceId: sourceId,
        sourceType: SourceType.youtube,
        uriOrPath: url,
        meta: {'videoId': videoId},
      ),
    );
    await _syncEngine?.attachSource(yt, sourceId: sourceId);
    if (mounted) {
      setState(() {
        _activeYouTubeSource = yt;
        _activeYouTubeVideoId = videoId;
        _needsLocalCopySelection = false;
        _errorBanner = null;
      });
    }
  }

  Future<void> _clearYouTubeSource() async {
    await _ytErrSub?.cancel();
    _ytErrSub = null;
    _syncEngine?.isSourceInAdBreak = null;
    if (_activeYouTubeSource != null) {
      if (mounted) {
        setState(() {
          _activeYouTubeSource = null;
          _activeYouTubeVideoId = null;
        });
      } else {
        _activeYouTubeSource = null;
        _activeYouTubeVideoId = null;
      }
    }
  }

  Future<bool> _ensureYouTubeOptIn() async {
    final s = _settings;
    if (s == null || s.youtubeOptInAccepted) return true;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('YouTube Embedded Player'),
        content: const Text(
          'YouTube videos play via YouTube\'s official IFrame Player inside a WebView. '
          'Ads or embed restrictions are controlled by YouTube and may temporarily pause synchronization.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Continue'),
          ),
        ],
      ),
    );
    if (ok == true) {
      final updated = s.copyWith(youtubeOptInAccepted: true);
      await UserIdentityStore.save(updated);
      if (mounted) setState(() => _settings = updated);
      return true;
    }
    return false;
  }

  Future<void> _openUrlDialog() async {
    final ctrl = TextEditingController();
    final url = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Stream URL / YouTube (Mode C)'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: 'https://youtu.be/... or direct .mp4/.m3u8 URL',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: const Text('Load'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (url == null || url.isEmpty) return;

    final classified = UrlClassifier.classify(url);
    if (classified.kind == UrlKind.invalid) {
      setState(() => _errorBanner = 'Enter a valid http:// or https:// URL.');
      return;
    }

    if (classified.kind == UrlKind.youtube &&
        classified.youtubeVideoId != null) {
      if (!await _ensureYouTubeOptIn()) return;
      final sourceId = const Uuid().v4();
      final videoId = classified.youtubeVideoId!;
      await _attachYouTubeSource(
        sourceId: sourceId,
        videoId: videoId,
        url: classified.normalizedUrl,
      );
      _syncEngine?.setSource(
        sourceId: sourceId,
        sourceType: SourceType.youtube,
        meta: {'videoId': videoId, 'url': classified.normalizedUrl},
      );
      return;
    }

    var resolvedUrl = classified.normalizedUrl;
    if (classified.kind == UrlKind.other) {
      final s = _settings;
      if (s == null || !s.ytDlpEnabled) {
        setState(
          () => _errorBanner =
              'Unsupported webpage URL. Direct media (.mp4/.mkv/.m3u8/.mpd), YouTube links, '
              'or experimental yt-dlp (Settings -> Advanced) are supported.',
        );
        return;
      }
      try {
        resolvedUrl = await YtDlpResolver.resolveDirectUrl(
          classified.normalizedUrl,
          customBinaryPath: s.ytDlpPath,
        );
      } on Object catch (e) {
        setState(() => _errorBanner = '$e');
        return;
      }
    }

    final sourceId = const Uuid().v4();
    final playerCtrl = ref.read(playerControllerProvider);
    final src = UrlSource(playerCtrl);
    try {
      await _clearYouTubeSource();
      await src.load(
        SourceDescriptor(
          sourceId: sourceId,
          sourceType: SourceType.url,
          uriOrPath: resolvedUrl,
        ),
      );
      _syncEngine?.setSource(
        sourceId: sourceId,
        sourceType: SourceType.url,
        meta: {'url': resolvedUrl},
      );
      await _syncEngine?.attachSource(src, sourceId: sourceId);
      setState(() => _errorBanner = null);
    } on Exception catch (e) {
      await src.dispose();
      setState(() => _errorBanner = 'Could not load URL: $e');
    }
  }

  void _handleServerMessage(Map<String, dynamic> msg) {
    if (!mounted) return;
    switch (msg['type'] as String?) {
      case 'welcome':
        final rawMembers = msg['members'] as List<dynamic>? ?? const [];
        setState(() {
          _memberId = msg['memberId'] as String?;
          _controlMode = ControlMode.parse(msg['controlMode'] as String?);
          _waitForEveryone = msg['waitForEveryone'] as bool? ?? true;
          _members = rawMembers
              .whereType<Map<String, dynamic>>()
              .map(MemberInfo.fromJson)
              .toList();
          _errorBanner = null;
        });
        break;
      case 'members':
        final rawMembers = msg['members'] as List<dynamic>? ?? const [];
        setState(() {
          _controlMode = ControlMode.parse(msg['controlMode'] as String?);
          _waitForEveryone = msg['waitForEveryone'] as bool? ?? true;
          _members = rawMembers
              .whereType<Map<String, dynamic>>()
              .map(MemberInfo.fromJson)
              .toList();
        });
        break;
      case 'chat':
        final chat = ChatMessageModel.fromJson(msg);
        setState(() {
          _messages.add(chat);
          if (_messages.length > 250) _messages.removeAt(0);
          final chatHidden = _uiState.isFullscreen
              ? !_showFloatingChat
              : (!_showDockedChat || _sideTab != 0);
          if (chatHidden && !chat.system) {
            _unreadChat++;
          }
          if (chat.reactionEmoji != null) {
            _floatingReactions.add(chat.reactionEmoji!);
            Future<void>.delayed(const Duration(seconds: 2), () {
              if (mounted && _floatingReactions.isNotEmpty) {
                setState(() => _floatingReactions.removeAt(0));
              }
            });
          }
        });
        break;
      case 'typing':
        final id = msg['memberId'] as String?;
        final name = msg['displayName'] as String? ?? '';
        final isTyping = msg['isTyping'] as bool? ?? false;
        if (id != null) {
          setState(() {
            if (isTyping) {
              _typingUsers[id] = name;
            } else {
              _typingUsers.remove(id);
            }
          });
        }
        break;
    }
  }

  @override
  void dispose() {
    _phaseSub?.cancel();
    _msgSub?.cancel();
    _errSub?.cancel();
    _ytErrSub?.cancel();
    _p2pManager?.dispose();
    _voiceCtrl?.dispose();
    _syncEngine?.dispose();
    _client?.dispose();
    _focusNode.dispose();
    if (_uiState.isFullscreen) {
      _applySystemFullscreen(false);
    }
    super.dispose();
  }

  Future<void> _openRoomSettings() async {
    final cur = _settings ?? await UserIdentityStore.load();
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SettingsSheet(
        initialSettings: cur,
        isInRoom: true,
        isLocalHost: _isLocalHost,
        controlMode: _controlMode,
        waitForEveryone: _waitForEveryone,
        onSettingsChanged: (next) {
          _syncEngine?.manualOffsetMs = next.manualOffsetMs;
          _voiceCtrl?.updatePreferences(autoDuckEnabled: next.autoDuck);
          if (mounted) setState(() => _settings = next);
        },
        onRoomControlModeChanged: (mode) {
          _client?.send({'type': 'settings', 'controlMode': mode.name});
        },
        onRoomWaitForEveryoneChanged: (wait) {
          _client?.send({'type': 'settings', 'waitForEveryone': wait});
        },
      ),
    );
  }

  Future<void> _confirmTransferHost(String memberId) async {
    final target = _members.where((m) => m.id == memberId).firstOrNull;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Transfer Host Role'),
        content: Text(
          'Make ${target?.displayName ?? 'this member'} the room host?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Transfer'),
          ),
        ],
      ),
    );
    if (ok == true) {
      _client?.send({'type': 'settings', 'transferHostToMemberId': memberId});
    }
  }

  Future<void> _joinVoice() async {
    final voice = _voiceCtrl;
    final memberId = _memberId;
    final settings = _settings;
    if (voice == null || memberId == null || settings == null) return;

    if (await VoiceController.shouldShowHeadphonesTip() && mounted) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Voice Chat Tip'),
          content: const Text(
            'Using headphones helps prevent your movie audio from echoing into your microphone.',
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Got it'),
            ),
          ],
        ),
      );
      await VoiceController.markHeadphonesTipShown();
    }

    final baseUrl = widget.serverUrl ?? settings.serverUrl;
    await voice.join(
      serverBaseUrl: baseUrl,
      roomCode: widget.roomCode,
      memberId: memberId,
      displayName: settings.displayName,
    );
  }

  bool get _isLocalHost {
    for (final m in _members) {
      if (m.id == _memberId) return m.isHost;
    }
    return false;
  }

  bool get _canControl =>
      _controlMode == ControlMode.everyone || _isLocalHost;

  void _toggleFullscreen() {
    final next = !_uiState.isFullscreen;
    _applySystemFullscreen(next);
    setState(() => _uiState = _uiState.copyWith(isFullscreen: next));
  }

  void _applySystemFullscreen(bool fullscreen) {
    if (Platform.isWindows) {
      WindowStateService.setFullscreen(fullscreen);
    } else if (Platform.isAndroid) {
      if (fullscreen) {
        SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
        SystemChrome.setPreferredOrientations([
          DeviceOrientation.landscapeLeft,
          DeviceOrientation.landscapeRight,
        ]);
      } else {
        SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
        SystemChrome.setPreferredOrientations(DeviceOrientation.values);
      }
    }
  }

  void _toggleChat() {
    setState(() {
      if (_uiState.isFullscreen) {
        _showFloatingChat = !_showFloatingChat;
        if (_showFloatingChat) _unreadChat = 0;
      } else {
        _showDockedChat = !_showDockedChat;
        if (_showDockedChat) _unreadChat = 0;
      }
    });
  }

  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    if (isPrimaryFocusTextInput()) {
      return KeyEventResult.ignored;
    }
    final voice = _voiceCtrl;
    if (voice != null &&
        event.logicalKey ==
            VoiceController.keyForLabel(voice.state.pttKeyLabel)) {
      if (event is KeyDownEvent) {
        voice.setPushToTalkPressed(true);
        return KeyEventResult.handled;
      } else if (event is KeyUpEvent) {
        voice.setPushToTalkPressed(false);
        return KeyEventResult.handled;
      }
    }
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.keyC:
        _toggleChat();
        return KeyEventResult.handled;
      case LogicalKeyboardKey.keyF:
        _toggleFullscreen();
        return KeyEventResult.handled;
      case LogicalKeyboardKey.space:
        if (_canControl) _syncEngine?.togglePlayPause();
        return KeyEventResult.handled;
      case LogicalKeyboardKey.arrowLeft:
        if (_canControl) _syncEngine?.skipSeconds(-10);
        return KeyEventResult.handled;
      case LogicalKeyboardKey.arrowRight:
        if (_canControl) _syncEngine?.skipSeconds(10);
        return KeyEventResult.handled;
      case LogicalKeyboardKey.escape:
        if (_uiState.isFullscreen) {
          _toggleFullscreen();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      default:
        return KeyEventResult.ignored;
    }
  }

  Widget? _buildBanner() {
    if (_phase == RoomConnectionPhase.reconnecting) {
      return _BannerCard(
        color: Colors.amber.shade900.withAlpha(220),
        text: 'Connection lost — reconnecting...',
      );
    }
    if (_playbackState.systemPausedByMember != null) {
      return _BannerCard(
        color: Colors.indigo.shade900.withAlpha(230),
        text: 'Waiting for ${_playbackState.systemPausedByMember} to buffer...',
      );
    }
    if (_needsLocalCopySelection) {
      return _BannerCard(
        color: const Color(0xE61E1E2E),
        text:
            'Mode B: Select your copy of "${_playbackState.sourceMeta['fileName'] ?? 'video'}"',
        actionLabel: 'Select File',
        onAction: _viewerPickCopy,
      );
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final controller = ref.watch(playerControllerProvider);
    final width = MediaQuery.sizeOf(context).width;
    final useDockedLayout = !_uiState.isFullscreen && width >= 720;

    final videoWidget = _activeYouTubeSource != null &&
            _activeYouTubeVideoId != null
        ? Stack(
            children: [
              Positioned.fill(
                child: YouTubePlayerView(
                  videoId: _activeYouTubeVideoId!,
                  source: _activeYouTubeSource!,
                ),
              ),
              if (_errorBanner != null)
                Positioned(
                  left: 16,
                  right: 16,
                  top: 12,
                  child: _BannerCard(
                    color: Colors.red.shade900.withAlpha(220),
                    text: _errorBanner!,
                  ),
                ),
              if (_activeYouTubeSource!.inAdBreak)
                const Positioned(
                  left: 16,
                  right: 16,
                  bottom: 12,
                  child: _BannerCard(
                    color: Colors.black87,
                    text: 'YouTube ad playing — auto re-sync after ad ends',
                  ),
                ),
              if (_uiState.isFullscreen)
                ChatPanel(
                  layoutMode: ChatLayoutMode.floatingFade,
                  messages: _messages,
                  typingNames: _typingUsers.values.toList(),
                  floatingVisible: _showFloatingChat,
                  floatingOpacity: _settings?.floatingChatOpacity ?? 0.72,
                  floatingCorner: _settings?.floatingChatCorner ??
                      FloatingChatCorner.bottomLeft,
                  onToggleFloating: _toggleChat,
                  unreadCount: _unreadChat,
                  onSendMessage: (t) => _client?.sendChat(t),
                  onTypingChanged: (v) => _client?.sendTyping(v),
                ),
            ],
          )
        : SyncWatchVideoSurface(
      controller: controller,
      title: 'Room ${widget.roomCode} (${_localDriftMs >= 0 ? '+' : ''}$_localDriftMs ms)',
      uiState: _uiState,
      onUiStateChanged: (next) => setState(() => _uiState = next),
      onToggleFullscreen: _toggleFullscreen,
      onToggleChat: _toggleChat,
      onSyncPlayPause: () => _syncEngine?.togglePlayPause(),
      onSyncSeek: (pos) => _syncEngine?.seekDebounced(pos),
      onSyncSkipSeconds: (delta) => _syncEngine?.skipSeconds(delta),
      onSyncRate: (rate) => _syncEngine?.setRate(rate),
      onEnterPip: Platform.isAndroid
          ? () => PipService.enterPip(
                width: controller.width ?? 16,
                height: controller.height ?? 9,
              )
          : null,
      canControlPlayback: _canControl,
      isRoomMode: true,
      unreadChatCount: _unreadChat,
      errorMessage: _errorBanner,
      bannerWidget: _buildBanner(),
      floatingOverlayWidget: Stack(
        children: [
          if (_floatingReactions.isNotEmpty)
            Positioned(
              right: 24,
              bottom: 90,
              child: Column(
                children: [
                  for (final e in _floatingReactions)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Text(e, style: const TextStyle(fontSize: 28)),
                    ),
                ],
              ),
            ),
          if (_uiState.isFullscreen)
            ChatPanel(
              layoutMode: ChatLayoutMode.floatingFade,
              messages: _messages,
              typingNames: _typingUsers.values.toList(),
              floatingVisible: _showFloatingChat,
              floatingOpacity: _settings?.floatingChatOpacity ?? 0.72,
              floatingCorner:
                  _settings?.floatingChatCorner ?? FloatingChatCorner.bottomLeft,
              onToggleFloating: _toggleChat,
              unreadCount: _unreadChat,
              onSendMessage: (t) => _client?.sendChat(t),
              onTypingChanged: (v) => _client?.sendTyping(v),
            ),
        ],
      ),
    );

    final clickableVideo = Focus(
      focusNode: _focusNode,
      autofocus: true,
      onKeyEvent: _handleKey,
      child: Listener(
        onPointerDown: (_) {
          if (!_focusNode.hasFocus) {
            _focusNode.requestFocus();
          }
        },
        child: videoWidget,
      ),
    );

    final sidebar = _buildSidebar(
      useDockedLayout ? ChatLayoutMode.docked : ChatLayoutMode.stacked,
    );

    return PopScope(
      canPop: !_uiState.isFullscreen,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _uiState.isFullscreen) _toggleFullscreen();
      },
      child: Scaffold(
          appBar: _uiState.isFullscreen
              ? null
              : AppBar(
                  leading: IconButton(
                    icon: const Icon(Icons.arrow_back),
                    onPressed: () {
                      _client?.disconnect();
                      context.go('/');
                    },
                  ),
                  title: Text(
                    'Room ${widget.roomCode}'
                    '${_waitForEveryone ? '' : ' (No Wait)'}',
                  ),
                  actions: [
                    if (_canControl)
                      PopupMenuButton<String>(
                        icon: const Icon(Icons.video_library_outlined),
                        tooltip: 'Choose video source',
                        onSelected: (choice) {
                          if (choice == 'modeA') {
                            _hostStreamLocalFile();
                          } else if (choice == 'modeB') {
                            _hostPickLocalFile();
                          } else if (choice == 'modeC') {
                            _openUrlDialog();
                          }
                        },
                        itemBuilder: (_) => const [
                          PopupMenuItem(
                            value: 'modeA',
                            child: Text('Mode A: Stream my local file (P2P)'),
                          ),
                          PopupMenuItem(
                            value: 'modeB',
                            child: Text('Mode B: Everyone has the file'),
                          ),
                          PopupMenuItem(
                            value: 'modeC',
                            child: Text('Mode C: Direct media URL'),
                          ),
                        ],
                      ),
                    if (_localFileStatus == FileMatchStatus.mismatch)
                      const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 4),
                        child: Icon(
                          Icons.warning_amber,
                          color: Colors.orangeAccent,
                        ),
                      ),
                    IconButton(
                      icon: const Icon(Icons.link),
                      tooltip: 'Copy invite link',
                      onPressed: () {
                        Clipboard.setData(
                          ClipboardData(
                            text: 'syncwatch://join/${widget.roomCode}',
                          ),
                        );
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              'Copied syncwatch://join/${widget.roomCode}',
                            ),
                          ),
                        );
                      },
                    ),
                    IconButton(
                      icon: Badge(
                        isLabelVisible: _unreadChat > 0,
                        label: Text('$_unreadChat'),
                        child: const Icon(Icons.forum_outlined),
                      ),
                      tooltip: 'Toggle chat/members (C)',
                      onPressed: _toggleChat,
                    ),
                    ConstrainedBox(
                      constraints:
                          const BoxConstraints(minWidth: 48, minHeight: 48),
                      child: IconButton(
                        key: const Key('room_settings_button'),
                        icon: const Icon(Icons.settings_outlined),
                        tooltip: 'Room & Sync Settings',
                        onPressed: _openRoomSettings,
                      ),
                    ),
                  ],
                ),
          body: _uiState.isFullscreen
              ? clickableVideo
              : useDockedLayout
                  ? Row(
                      children: [
                        Expanded(child: clickableVideo),
                        if (_showDockedChat) sidebar,
                      ],
                    )
                  : Column(
                      children: [
                        AspectRatio(
                          aspectRatio: 16 / 9,
                          child: clickableVideo,
                        ),
                        Expanded(child: sidebar),
                      ],
                    ),
      ),
    );
  }

  Widget _buildSidebar(ChatLayoutMode chatLayout) {
    final tabBar = Row(
      children: [
        Expanded(
          child: TextButton(
            onPressed: () => setState(() {
              _sideTab = 0;
              _unreadChat = 0;
            }),
            child: Text(
              'Chat',
              style: TextStyle(
                fontWeight:
                    _sideTab == 0 ? FontWeight.bold : FontWeight.normal,
              ),
            ),
          ),
        ),
        Expanded(
          child: TextButton(
            onPressed: () => setState(() => _sideTab = 1),
            child: Text(
              'Members (${_members.length})',
              style: TextStyle(
                fontWeight:
                    _sideTab == 1 ? FontWeight.bold : FontWeight.normal,
              ),
            ),
          ),
        ),
      ],
    );

    final body = _sideTab == 0
        ? ChatPanel(
            layoutMode: chatLayout,
            messages: _messages,
            typingNames: _typingUsers.values.toList(),
            onSendMessage: (t) => _client?.sendChat(t),
            onTypingChanged: (v) => _client?.sendTyping(v),
            onSendReaction: (e) => _client?.sendReaction(e),
          )
        : MemberListPanel(
            members: _members,
            localMemberId: _memberId,
            isLocalHost: _isLocalHost,
            onTransferHost: _confirmTransferHost,
          );

    return SizedBox(
      width: chatLayout == ChatLayoutMode.docked ? 320 : double.infinity,
      child: Column(
        children: [
          if (_p2pManager != null &&
              (_isHostingModeA ||
                  _playbackState.sourceType == SourceType.hostStream))
            ListenableBuilder(
              listenable: _p2pManager!,
              builder: (_, __) {
                final links = _p2pManager!.linkTypes;
                final hasRelay =
                    links.values.any((t) => t == PeerLinkType.relayed);
                final hasDirect =
                    links.values.any((t) => t == PeerLinkType.direct);
                final label = hasRelay
                    ? 'P2P: Relayed (TURN)'
                    : hasDirect
                        ? 'P2P: Direct'
                        : 'P2P: Connecting...';
                return Material(
                  color: const Color(0xFF1A2030),
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    child: Row(
                      children: [
                        Icon(
                          hasRelay ? Icons.swap_horiz : Icons.bolt,
                          size: 15,
                          color: hasRelay
                              ? Colors.amberAccent
                              : Colors.greenAccent,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            label,
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                        if (_isHostingModeA) ...[
                          TextButton(
                            onPressed: () {
                              final next = !_modeASharingPaused;
                              _p2pManager?.setSharingPaused(next);
                              setState(() => _modeASharingPaused = next);
                            },
                            child: Text(
                              _modeASharingPaused ? 'Resume Share' : 'Pause',
                            ),
                          ),
                          TextButton(
                            onPressed: _stopModeASharing,
                            child: const Text('Stop'),
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              },
            ),
          if (_voiceCtrl != null)
            VoiceControlsBar(
              controller: _voiceCtrl!,
              members: _members,
              localMemberId: _memberId,
              onJoinVoice: _joinVoice,
            ),
          tabBar,
          Expanded(child: body),
        ],
      ),
    );
  }
}

class _BannerCard extends StatelessWidget {
  const _BannerCard({
    required this.color,
    required this.text,
    this.actionLabel,
    this.onAction,
  });

  final Color color;
  final String text;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: color,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Flexible(
              child: Text(
                text,
                style: const TextStyle(color: Colors.white),
                textAlign: TextAlign.center,
              ),
            ),
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(width: 12),
              FilledButton(
                onPressed: onAction,
                child: Text(actionLabel!),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
