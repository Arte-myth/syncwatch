import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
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
import '../../sources/playback_source.dart';
import '../../sources/url_classifier.dart';
import '../../sources/url_source.dart';
import '../data/room_client.dart';
import '../data/user_identity_store.dart';
import 'member_list_panel.dart';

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

  Future<void> _handleRemoteSourceChanged(PlaybackStateModel state) async {
    final sourceId = state.sourceId;
    final type = state.sourceType;
    if (sourceId == null || type == null) return;

    final playerCtrl = ref.read(playerControllerProvider);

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

  Future<void> _openUrlDialog() async {
    final ctrl = TextEditingController();
    final url = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Stream Direct Media URL (Mode C)'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: 'https://example.com/video.mp4 or .m3u8',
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

    final sourceId = const Uuid().v4();
    final playerCtrl = ref.read(playerControllerProvider);
    final src = UrlSource(playerCtrl);
    try {
      await src.load(
        SourceDescriptor(
          sourceId: sourceId,
          sourceType: SourceType.url,
          uriOrPath: classified.normalizedUrl,
        ),
      );
      _syncEngine?.setSource(
        sourceId: sourceId,
        sourceType: SourceType.url,
        meta: {'url': classified.normalizedUrl},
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
    _syncEngine?.dispose();
    _client?.dispose();
    _focusNode.dispose();
    if (_uiState.isFullscreen) {
      _applySystemFullscreen(false);
    }
    super.dispose();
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
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    if (FocusManager.instance.primaryFocus?.context?.widget is EditableText) {
      return KeyEventResult.ignored;
    }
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

    final videoWidget = SyncWatchVideoSurface(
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

    final sidebar = _buildSidebar(
      useDockedLayout ? ChatLayoutMode.docked : ChatLayoutMode.stacked,
    );

    return PopScope(
      canPop: !_uiState.isFullscreen,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _uiState.isFullscreen) _toggleFullscreen();
      },
      child: KeyboardListener(
        focusNode: _focusNode,
        onKeyEvent: (e) => _handleKey(_focusNode, e),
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
                          if (choice == 'modeB') {
                            _hostPickLocalFile();
                          } else if (choice == 'modeC') {
                            _openUrlDialog();
                          }
                        },
                        itemBuilder: (_) => const [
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
                  ],
                ),
          body: _uiState.isFullscreen
              ? videoWidget
              : useDockedLayout
                  ? Row(
                      children: [
                        Expanded(child: videoWidget),
                        if (_showDockedChat) sidebar,
                      ],
                    )
                  : Column(
                      children: [
                        AspectRatio(
                          aspectRatio: 16 / 9,
                          child: videoWidget,
                        ),
                        Expanded(child: sidebar),
                      ],
                    ),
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
            onTransferHost: (id) => _client?.send({
              'type': 'settings',
              'transferHostToMemberId': id,
            }),
          );

    return SizedBox(
      width: chatLayout == ChatLayoutMode.docked ? 320 : double.infinity,
      child: Column(
        children: [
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
