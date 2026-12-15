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
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/sw_widgets.dart';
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
  List<ChatMessageModel> _messages = const [];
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
            title: const Row(
              children: [
                Icon(Icons.bolt_rounded, color: SwColors.warning),
                SizedBox(width: 8),
                Expanded(child: Text('Stream Your File (P2P)')),
              ],
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: SwColors.canvas.withAlpha(160),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: SwColors.border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          fileName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 13.5,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Video Bitrate: ${assessment.videoBitrateMbps.toStringAsFixed(1)} Mbps  •  '
                          'Viewers: $viewerCount',
                          style: const TextStyle(
                            color: SwColors.textSecondary,
                            fontSize: 12,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Est. Upload Needed: ${assessment.requiredUploadMbps.toStringAsFixed(1)} Mbps',
                          style: TextStyle(
                            color: assessment.sufficient
                                ? SwColors.success
                                : SwColors.warning,
                            fontWeight: FontWeight.w600,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: uploadCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Your Upload Speed (Mbps)',
                    ),
                    onChanged: (_) => setDialogState(() {}),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<int?>(
                    initialValue: selectedCapBytes,
                    decoration: const InputDecoration(
                      labelText: 'Upload Speed Limit',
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
                    Container(
                      margin: const EdgeInsets.only(top: 12),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: SwColors.warning.withAlpha(28),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: SwColors.warning.withAlpha(110),
                        ),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(
                            Icons.warning_amber_rounded,
                            size: 16,
                            color: SwColors.warning,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              assessment.warningMessage!,
                              style: const TextStyle(
                                color: SwColors.warning,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        ],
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
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final text = ctrl.text.trim();
          final preview = text.isEmpty ? null : UrlClassifier.classify(text);
          final chipInfo = switch (preview?.kind) {
            UrlKind.youtube => (
                'YouTube Video Detected',
                SwColors.danger,
                Icons.smart_display_rounded,
              ),
            UrlKind.directMedia => (
                'Direct Media Stream Detected',
                SwColors.success,
                Icons.play_circle_outline_rounded,
              ),
            UrlKind.other => (
                'Webpage URL',
                SwColors.warning,
                Icons.public_rounded,
              ),
            UrlKind.invalid || null => null,
          };

          return AlertDialog(
            title: const Row(
              children: [
                Icon(Icons.link_rounded),
                SizedBox(width: 8),
                Expanded(child: Text('Watch a Link or YouTube')),
              ],
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Paste a YouTube link or direct .mp4 / .mkv / .m3u8 URL. Everyone loads it directly.',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: SwColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: ctrl,
                  autofocus: true,
                  onChanged: (_) => setDialogState(() {}),
                  onSubmitted: (_) => Navigator.of(ctx).pop(ctrl.text.trim()),
                  decoration: const InputDecoration(
                    labelText: 'Video URL',
                    hintText: 'https://youtu.be/... or https://.../video.mp4',
                  ),
                ),
                if (chipInfo != null) ...[
                  const SizedBox(height: 10),
                  Chip(
                    avatar: Icon(chipInfo.$3, size: 16, color: chipInfo.$2),
                    label: Text(
                      chipInfo.$1,
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                ],
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
                child: const Text('Load Video'),
              ),
            ],
          );
        },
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
          final next = [..._messages, chat];
          if (next.length > 250) next.removeAt(0);
          _messages = next;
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

  Future<void> _leaveRoom() async {
    if (_uiState.isFullscreen) {
      _applySystemFullscreen(false);
    }
    await _clearYouTubeSource();
    await _p2pManager?.stopAll();
    await _syncEngine?.dispose();
    _syncEngine = null;
    await _voiceCtrl?.leave();
    await ref.read(playerControllerProvider).stop();
    await _client?.disconnect();
    if (mounted) {
      context.go('/');
    }
  }

  Future<void> _openRoomSettings() async {
    final cur = _settings ?? await UserIdentityStore.load();
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => SettingsSheet(
        initialSettings: cur,
        isInRoom: true,
        isLocalHost: _isLocalHost,
        controlMode: _controlMode,
        waitForEveryone: _waitForEveryone,
        onLeaveRoom: () {
          Navigator.of(ctx).pop();
          unawaited(_leaveRoom());
        },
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

  Future<void> _openSourcePickerSheet() async {
    final cs = Theme.of(context).colorScheme;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SwSectionHeader(
                icon: Icons.video_library_outlined,
                title: 'Choose What to Watch',
                subtitle: 'Pick how your room receives the video.',
              ),
              const SizedBox(height: 14),
              SwSurfaceCard(
                padding: const EdgeInsets.all(14),
                onTap: () {
                  Navigator.of(ctx).pop();
                  _hostStreamLocalFile();
                },
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: cs.primary.withAlpha(32),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(Icons.bolt_rounded, color: cs.primary),
                    ),
                    const SizedBox(width: 14),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Stream My File (P2P)',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 14.5,
                            ),
                          ),
                          SizedBox(height: 2),
                          Text(
                            'Only you need the file. Streams bytes directly to friends.',
                            style: TextStyle(
                              fontSize: 12,
                              color: SwColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Icon(
                      Icons.chevron_right_rounded,
                      color: SwColors.textMuted,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              SwSurfaceCard(
                padding: const EdgeInsets.all(14),
                onTap: () {
                  Navigator.of(ctx).pop();
                  _hostPickLocalFile();
                },
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: cs.secondary.withAlpha(32),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        Icons.folder_copy_outlined,
                        color: cs.secondary,
                      ),
                    ),
                    const SizedBox(width: 14),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Everyone Has the File',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 14.5,
                            ),
                          ),
                          SizedBox(height: 2),
                          Text(
                            'Zero bandwidth — everyone plays their own copy in sync.',
                            style: TextStyle(
                              fontSize: 12,
                              color: SwColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Icon(
                      Icons.chevron_right_rounded,
                      color: SwColors.textMuted,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              SwSurfaceCard(
                padding: const EdgeInsets.all(14),
                onTap: () {
                  Navigator.of(ctx).pop();
                  _openUrlDialog();
                },
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: SwColors.warning.withAlpha(32),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(
                        Icons.link_rounded,
                        color: SwColors.warning,
                      ),
                    ),
                    const SizedBox(width: 14),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Watch a Link or YouTube',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 14.5,
                            ),
                          ),
                          SizedBox(height: 2),
                          Text(
                            'Paste a YouTube link or direct .mp4 / .m3u8 stream URL.',
                            style: TextStyle(
                              fontSize: 12,
                              color: SwColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Icon(
                      Icons.chevron_right_rounded,
                      color: SwColors.textMuted,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyVideoStage(ColorScheme cs) {
    if (_playbackState.sourceId != null || _activeYouTubeSource != null) {
      return const SizedBox.shrink();
    }
    return Container(
      color: SwColors.canvas,
      alignment: Alignment.center,
      padding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: !_canControl
            ? SwSurfaceCard(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.hourglass_top_rounded,
                      size: 32,
                      color: cs.primary,
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Waiting for Host',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: SwColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'The host hasn\'t selected a video yet.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: SwColors.textSecondary,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Pick Something to Watch',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      color: SwColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Choose how everyone in the room receives the video.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 13,
                      color: SwColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 18),
                  SwSurfaceCard(
                    padding: const EdgeInsets.all(14),
                    onTap: _hostStreamLocalFile,
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: cs.primary.withAlpha(28),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(Icons.bolt_rounded, color: cs.primary),
                        ),
                        const SizedBox(width: 14),
                        const Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Stream My File (P2P)',
                                style: TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 14,
                                  color: SwColors.textPrimary,
                                ),
                              ),
                              SizedBox(height: 2),
                              Text(
                                'Only you need the file. Streams directly to friends.',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: SwColors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Icon(
                          Icons.chevron_right_rounded,
                          color: SwColors.textMuted,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  SwSurfaceCard(
                    padding: const EdgeInsets.all(14),
                    onTap: _hostPickLocalFile,
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: SwColors.success.withAlpha(28),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(
                            Icons.folder_copy_outlined,
                            color: SwColors.success,
                          ),
                        ),
                        const SizedBox(width: 14),
                        const Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Everyone Has the File',
                                style: TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 14,
                                  color: SwColors.textPrimary,
                                ),
                              ),
                              SizedBox(height: 2),
                              Text(
                                'Zero streaming data — sync everyone\'s local file.',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: SwColors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Icon(
                          Icons.chevron_right_rounded,
                          color: SwColors.textMuted,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  SwSurfaceCard(
                    padding: const EdgeInsets.all(14),
                    onTap: _openUrlDialog,
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: Colors.white.withAlpha(18),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(
                            Icons.link_rounded,
                            color: SwColors.textPrimary,
                          ),
                        ),
                        const SizedBox(width: 14),
                        const Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Watch Link or YouTube',
                                style: TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 14,
                                  color: SwColors.textPrimary,
                                ),
                              ),
                              SizedBox(height: 2),
                              Text(
                                'Paste a YouTube link or direct .mp4 / .m3u8 URL.',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: SwColors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Icon(
                          Icons.chevron_right_rounded,
                          color: SwColors.textMuted,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  Widget? _buildBanner() {
    if (_phase == RoomConnectionPhase.reconnecting) {
      return const _BannerCard(
        color: Color(0xEB3B2606),
        icon: Icons.wifi_off_rounded,
        text: 'Connection lost — reconnecting...',
      );
    }
    if (_playbackState.systemPausedByMember != null) {
      return _BannerCard(
        color: SwColors.surfaceHighest,
        icon: Icons.hourglass_bottom_rounded,
        text: 'Waiting for ${_playbackState.systemPausedByMember} to buffer...',
      );
    }
    if (_needsLocalCopySelection) {
      return _BannerCard(
        color: SwColors.surfaceElevated,
        icon: Icons.folder_open_rounded,
        text:
            'Select your copy of "${_playbackState.sourceMeta['fileName'] ?? 'video'}"',
        actionLabel: 'Select File',
        onAction: _viewerPickCopy,
      );
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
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
      onLeaveRoom: _leaveRoom,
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
      emptyStateWidget: _buildEmptyVideoStage(cs),
      bannerWidget: _buildBanner(),
      floatingOverlayWidget: Stack(
        children: [
          if (_floatingReactions.isNotEmpty)
            Positioned(
              right: 24,
              bottom: 92,
              child: IgnorePointer(
                child: Column(
                  children: [
                    for (var i = 0; i < _floatingReactions.length; i++)
                      TweenAnimationBuilder<double>(
                        key: ValueKey('react_${i}_${_floatingReactions[i]}'),
                        tween: Tween(begin: 0, end: 1),
                        duration: const Duration(milliseconds: 900),
                        curve: Curves.easeOutCubic,
                        builder: (context, t, child) => Opacity(
                          opacity: (1 - (t - 0.5).clamp(0.0, 0.5) * 2)
                              .clamp(0.0, 1.0),
                          child: Transform.translate(
                            offset: Offset(0, -28 * t),
                            child: Transform.scale(
                              scale: 0.8 + 0.35 * (t < 0.3 ? t / 0.3 : 1.0),
                              child: child,
                            ),
                          ),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Text(
                            _floatingReactions[i],
                            style: const TextStyle(fontSize: 30),
                          ),
                        ),
                      ),
                  ],
                ),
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
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_uiState.isFullscreen) {
          _toggleFullscreen();
        } else {
          _leaveRoom();
        }
      },
      child: Scaffold(
          appBar: _uiState.isFullscreen
              ? null
              : AppBar(
                  leading: IconButton(
                    tooltip: 'Leave room',
                    icon: const Icon(Icons.arrow_back_rounded),
                    onPressed: _leaveRoom,
                  ),
                  titleSpacing: 4,
                  title: Row(
                    children: [
                      SwGlassPill(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        onTap: () {
                          Clipboard.setData(
                            ClipboardData(text: widget.roomCode),
                          );
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                'Copied room code: ${widget.roomCode}',
                              ),
                            ),
                          );
                        },
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              widget.roomCode,
                              style: const TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 1.2,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                            const SizedBox(width: 6),
                            const Icon(
                              Icons.copy_rounded,
                              size: 13,
                              color: SwColors.textSecondary,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      SwGlassPill(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 5,
                        ),
                        borderColor: _phase == RoomConnectionPhase.connected
                            ? (_localDriftMs.abs() < 80
                                ? SwColors.success.withAlpha(90)
                                : SwColors.warning.withAlpha(110))
                            : SwColors.warning.withAlpha(110),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            SwPulseDot(
                              size: 7,
                              pulse: _phase == RoomConnectionPhase.connected,
                              color: _phase == RoomConnectionPhase.connected
                                  ? (_localDriftMs.abs() < 80
                                      ? SwColors.success
                                      : SwColors.warning)
                                  : SwColors.warning,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              _phase == RoomConnectionPhase.connected
                                  ? '${_localDriftMs >= 0 ? '+' : ''}$_localDriftMs ms'
                                  : _phase == RoomConnectionPhase.reconnecting
                                      ? 'Reconnecting'
                                      : 'Connecting',
                              style: const TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (!_waitForEveryone && width >= 620) ...[
                        const SizedBox(width: 8),
                        const Text(
                          'No Wait',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: SwColors.textMuted,
                          ),
                        ),
                      ],
                    ],
                  ),
                  actions: [
                    if (_canControl)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: OutlinedButton.icon(
                          onPressed: _openSourcePickerSheet,
                          icon: const Icon(
                            Icons.video_library_outlined,
                            size: 17,
                          ),
                          label: Text(width >= 560 ? 'Choose Video' : 'Video'),
                        ),
                      ),
                    if (_localFileStatus == FileMatchStatus.mismatch)
                      const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 4),
                        child: Tooltip(
                          message: 'Local file mismatch — check Settings offset',
                          child: Icon(
                            Icons.warning_amber_rounded,
                            color: SwColors.warning,
                          ),
                        ),
                      ),
                    IconButton(
                      icon: const Icon(Icons.link_rounded),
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
                        icon: const Icon(Icons.tune_rounded),
                        tooltip: 'Room & Sync Settings',
                        onPressed: _openRoomSettings,
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 8, 12, 8),
                      child: OutlinedButton.icon(
                        key: const Key('room_leave_button'),
                        onPressed: _leaveRoom,
                        style: OutlinedButton.styleFrom(
                          foregroundColor: SwColors.danger,
                          side: BorderSide(
                            color: SwColors.danger.withAlpha(110),
                          ),
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                        ),
                        icon: const Icon(Icons.logout_rounded, size: 17),
                        label: const Text('Leave'),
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
    final cs = Theme.of(context).colorScheme;
    final tabBar = Container(
      color: SwColors.bar,
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
      child: Container(
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: SwColors.canvas,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: SwColors.border),
        ),
        child: Row(
          children: [
            Expanded(
              child: _SidebarTabButton(
                label: 'Chat',
                selected: _sideTab == 0,
                accent: cs.primary,
                onTap: () => setState(() {
                  _sideTab = 0;
                  _unreadChat = 0;
                }),
              ),
            ),
            const SizedBox(width: 4),
            Expanded(
              child: _SidebarTabButton(
                label: 'Members (${_members.length})',
                selected: _sideTab == 1,
                accent: cs.primary,
                onTap: () => setState(() => _sideTab = 1),
              ),
            ),
          ],
        ),
      ),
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
      width: chatLayout == ChatLayoutMode.docked ? 330 : double.infinity,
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
                return Container(
                  color: SwColors.surfaceElevated,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  child: Row(
                    children: [
                      Icon(
                        hasRelay ? Icons.swap_horiz_rounded : Icons.bolt_rounded,
                        size: 15,
                        color: hasRelay ? SwColors.warning : SwColors.success,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          label,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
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

class _SidebarTabButton extends StatelessWidget {
  const _SidebarTabButton({
    required this.label,
    required this.selected,
    required this.accent,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(vertical: 7),
        decoration: BoxDecoration(
          color: selected ? SwColors.surfaceHighest : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selected ? SwColors.borderStrong : Colors.transparent,
          ),
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            color: selected ? accent : SwColors.textSecondary,
          ),
        ),
      ),
    );
  }
}

class _BannerCard extends StatelessWidget {
  const _BannerCard({
    required this.color,
    required this.text,
    this.icon,
    this.actionLabel,
    this.onAction,
  });

  final Color color;
  final String text;
  final IconData? icon;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: color,
      borderRadius: BorderRadius.circular(14),
      elevation: 4,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.white24),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 17, color: Colors.white),
              const SizedBox(width: 8),
            ],
            Flexible(
              child: Text(
                text,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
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
