import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/player/pip_service.dart';
import '../../../core/player/player_provider.dart';
import '../../../core/player/player_ui_state.dart';
import '../../../core/player/window_state_service.dart';
import '../../../core/protocol/protocol_models.dart';
import '../../chat/presentation/chat_panel.dart';
import '../../player/widgets/syncwatch_video_surface.dart';
import '../data/room_client.dart';
import '../data/user_identity_store.dart';
import 'member_list_panel.dart';

/// Room screen integrating the custom player, live member list, reconnect
/// status, and the three-layout text chat (docked side panel, stacked, and
/// floating-fade in fullscreen). Sync engine + modes A/B/C plug into here.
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
  StreamSubscription<RoomConnectionPhase>? _phaseSub;
  StreamSubscription<Map<String, dynamic>>? _msgSub;
  StreamSubscription<String>? _errSub;

  RoomConnectionPhase _phase = RoomConnectionPhase.connecting;
  UserSettings? _settings;
  String? _memberId;
  ControlMode _controlMode = ControlMode.everyone;
  bool _waitForEveryone = true;
  List<MemberInfo> _members = const [];
  final List<ChatMessageModel> _messages = [];
  final Map<String, String> _typingUsers = {};
  final List<String> _floatingReactions = [];

  PlayerUiState _uiState = const PlayerUiState();
  bool _showDockedChat = true;
  bool _showFloatingChat = true;
  int _unreadChat = 0;
  int _sideTab = 0; // 0 = Chat, 1 = Members
  String? _errorBanner;

  @override
  void initState() {
    super.initState();
    _connect();
  }

  Future<void> _connect() async {
    final loaded = await UserIdentityStore.load();
    if (!mounted) return;
    setState(() => _settings = loaded);

    final baseUrl = widget.serverUrl ?? loaded.serverUrl;
    final client = RoomClient(serverBaseUrl: baseUrl);
    _client = client;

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
    // Don't hijack typing inside a TextField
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

  @override
  Widget build(BuildContext context) {
    final controller = ref.watch(playerControllerProvider);
    final width = MediaQuery.sizeOf(context).width;
    final useDockedLayout = !_uiState.isFullscreen && width >= 720;

    final videoWidget = SyncWatchVideoSurface(
      controller: controller,
      title: 'Room ${widget.roomCode}',
      uiState: _uiState,
      onUiStateChanged: (next) => setState(() => _uiState = next),
      onToggleFullscreen: _toggleFullscreen,
      onToggleChat: _toggleChat,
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
      bannerWidget: _phase == RoomConnectionPhase.reconnecting
          ? Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.amber.shade900.withAlpha(220),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Text(
                'Connection lost — reconnecting...',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white),
              ),
            )
          : null,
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
