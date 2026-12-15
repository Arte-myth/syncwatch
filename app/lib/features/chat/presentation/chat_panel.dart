import 'dart:async';
import 'dart:ui';

import 'package:material_ui/material_ui.dart';

import '../../../core/protocol/protocol_models.dart';
import '../../../core/theme/app_theme.dart';
import '../../room/data/user_identity_store.dart';

enum ChatLayoutMode {
  /// Side panel beside the video on Windows/tablets (video resizes, no overlap).
  docked,

  /// Stacked below the video on portrait phones (no overlap).
  stacked,

  /// Translucent corner overlay in fullscreen whose messages fade after ~5 s.
  floatingFade,
}

Color parseHexColor(String hex, [Color fallback = const Color(0xFFF59E0B)]) {
  final cleaned = hex.replaceFirst('#', '');
  if (cleaned.length != 6) return fallback;
  final val = int.tryParse('FF$cleaned', radix: 16);
  return val != null ? Color(val) : fallback;
}

/// Text chat widget supporting all three required layouts (`docked`, `stacked`,
/// `floatingFade`) so chat never obscures the video.
class ChatPanel extends StatefulWidget {
  const ChatPanel({
    super.key,
    required this.layoutMode,
    required this.messages,
    required this.typingNames,
    required this.onSendMessage,
    required this.onTypingChanged,
    this.onSendReaction,
    this.floatingVisible = true,
    this.floatingOpacity = 0.72,
    this.floatingCorner = FloatingChatCorner.bottomLeft,
    this.onToggleFloating,
    this.unreadCount = 0,
    this.headerTrailing,
  });

  final ChatLayoutMode layoutMode;
  final List<ChatMessageModel> messages;
  final List<String> typingNames;
  final ValueChanged<String> onSendMessage;
  final ValueChanged<bool> onTypingChanged;
  final ValueChanged<String>? onSendReaction;
  final bool floatingVisible;
  final double floatingOpacity;
  final FloatingChatCorner floatingCorner;
  final VoidCallback? onToggleFloating;
  final int unreadCount;
  final Widget? headerTrailing;

  @override
  State<ChatPanel> createState() => _ChatPanelState();
}

class _ChatPanelState extends State<ChatPanel> {
  final _textCtrl = TextEditingController();
  final _scrollCtrl = ScrollController();
  final _composerFocusNode = FocusNode();
  final _sendBtnFocusNode = FocusNode(canRequestFocus: false);
  final List<DateTime> _recentSends = [];
  Timer? _typingIdleTimer;
  Timer? _fadeSweepTimer;
  bool _isTyping = false;
  bool _floatingComposerOpen = false;
  int _nowMs = DateTime.now().millisecondsSinceEpoch;
  int _lastMessageCount = 0;
  String? _lastMessageId;

  static const _reactionEmojis = ['👍', '😂', '😮', '❤️', '🔥'];

  @override
  void initState() {
    super.initState();
    _lastMessageCount = widget.messages.length;
    _lastMessageId =
        widget.messages.isNotEmpty ? widget.messages.last.id : null;
    if (widget.messages.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _scrollCtrl.hasClients) {
          _scrollCtrl.jumpTo(_scrollCtrl.position.maxScrollExtent);
        }
      });
    }
    _fadeSweepTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (widget.layoutMode == ChatLayoutMode.floatingFade && mounted) {
        setState(() => _nowMs = DateTime.now().millisecondsSinceEpoch);
      }
    });
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollCtrl.hasClients) return;
      _scrollCtrl.animateTo(
        _scrollCtrl.position.maxScrollExtent,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
      );
    });
  }

  @override
  void didUpdateWidget(ChatPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    final latestId =
        widget.messages.isNotEmpty ? widget.messages.last.id : null;
    if (widget.messages.length != _lastMessageCount ||
        latestId != _lastMessageId) {
      _lastMessageCount = widget.messages.length;
      _lastMessageId = latestId;
      _scrollToBottom();
    }
  }

  @override
  void dispose() {
    _typingIdleTimer?.cancel();
    _fadeSweepTimer?.cancel();
    _textCtrl.dispose();
    _scrollCtrl.dispose();
    _composerFocusNode.dispose();
    _sendBtnFocusNode.dispose();
    super.dispose();
  }

  void _handleTextChanged(String value) {
    final nonEmpty = value.trim().isNotEmpty;
    if (nonEmpty && !_isTyping) {
      _isTyping = true;
      widget.onTypingChanged(true);
    }
    _typingIdleTimer?.cancel();
    _typingIdleTimer = Timer(const Duration(seconds: 2), () {
      if (_isTyping) {
        _isTyping = false;
        widget.onTypingChanged(false);
      }
    });
  }

  void _submit() {
    final text = _textCtrl.text.trim();
    if (text.isEmpty) return;

    final now = DateTime.now();
    _recentSends.removeWhere(
      (t) => now.difference(t) > const Duration(seconds: 3),
    );
    if (_recentSends.length >= 5) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Slow down — chat rate limit reached.')),
      );
      return;
    }

    _recentSends.add(now);
    widget.onSendMessage(text.length > 500 ? text.substring(0, 500) : text);
    _textCtrl.clear();
    if (_isTyping) {
      _isTyping = false;
      widget.onTypingChanged(false);
    }
    _composerFocusNode.requestFocus();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _composerFocusNode.requestFocus();
    });
  }

  @override
  Widget build(BuildContext context) {
    if (widget.layoutMode == ChatLayoutMode.floatingFade) {
      return _buildFloatingFade(context);
    }

    final cs = Theme.of(context).colorScheme;
    final isDocked = widget.layoutMode == ChatLayoutMode.docked;

    return Container(
      width: isDocked ? 330 : double.infinity,
      decoration: BoxDecoration(
        color: SwColors.surface,
        border: Border(
          left: isDocked
              ? const BorderSide(color: SwColors.border)
              : BorderSide.none,
          top: !isDocked
              ? const BorderSide(color: SwColors.border)
              : BorderSide.none,
        ),
      ),
      child: Column(
        children: [
          Container(
            height: 42,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: const BoxDecoration(
              color: SwColors.bar,
              border: Border(bottom: BorderSide(color: SwColors.border)),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.chat_bubble_outline_rounded,
                  size: 15,
                  color: SwColors.textSecondary,
                ),
                const SizedBox(width: 8),
                const Text(
                  'Room Chat',
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                    color: SwColors.textPrimary,
                  ),
                ),
                const Spacer(),
                if (widget.headerTrailing != null) widget.headerTrailing!,
              ],
            ),
          ),
          Expanded(child: _buildMessageList()),
          AnimatedSize(
            duration: const Duration(milliseconds: 160),
            child: widget.typingNames.isEmpty
                ? const SizedBox.shrink()
                : Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.more_horiz_rounded,
                            size: 15,
                            color: cs.primary,
                          ),
                          const SizedBox(width: 5),
                          Flexible(
                            child: Text(
                              '${widget.typingNames.join(', ')} typing...',
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 11.5,
                                fontStyle: FontStyle.italic,
                                color: SwColors.textSecondary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
          ),
          if (widget.onSendReaction != null)
            Container(
              height: 40,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: const BoxDecoration(
                border: Border(top: BorderSide(color: SwColors.border)),
              ),
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  for (final emoji in _reactionEmojis)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 3,
                        vertical: 4,
                      ),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(999),
                        onTap: () => widget.onSendReaction!(emoji),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          decoration: BoxDecoration(
                            color: SwColors.surfaceElevated,
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(color: SwColors.border),
                          ),
                          alignment: Alignment.center,
                          child: Text(emoji, style: const TextStyle(fontSize: 15)),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          _buildComposer(cs),
        ],
      ),
    );
  }

  Widget _buildMessageList() {
    if (widget.messages.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.chat_bubble_outline_rounded,
                size: 24,
                color: SwColors.textMuted,
              ),
              SizedBox(height: 8),
              Text(
                'Messages live only for this session.',
                textAlign: TextAlign.center,
                style: TextStyle(color: SwColors.textMuted, fontSize: 12),
              ),
            ],
          ),
        ),
      );
    }

    return ListView.builder(
      controller: _scrollCtrl,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      itemCount: widget.messages.length,
      itemBuilder: (ctx, i) {
        final m = widget.messages[i];
        if (m.system) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Center(
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                decoration: BoxDecoration(
                  color: SwColors.surfaceElevated,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  m.text ?? '',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: SwColors.textMuted,
                    fontSize: 11.5,
                    fontStyle: FontStyle.italic,
                  ),
                ),
              ),
            ),
          );
        }

        final senderColor = parseHexColor(m.senderColor);
        return TweenAnimationBuilder<double>(
          key: ValueKey(m.id),
          tween: Tween(begin: 0, end: 1),
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOutCubic,
          builder: (context, t, child) => Opacity(
            opacity: t,
            child: Transform.translate(
              offset: Offset(0, 5 * (1 - t)),
              child: child,
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: SwColors.surfaceElevated,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: SwColors.border),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    margin: const EdgeInsets.only(top: 5),
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: senderColor,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: '${m.senderName}  ',
                            style: TextStyle(
                              color: senderColor,
                              fontWeight: FontWeight.w700,
                              fontSize: 12.5,
                            ),
                          ),
                          TextSpan(
                            text: m.text ?? m.reactionEmoji ?? '',
                            style: const TextStyle(
                              color: SwColors.textPrimary,
                              fontSize: 13,
                              height: 1.35,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildComposer(ColorScheme cs) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 6, 10, 10),
        child: Row(
          children: [
            Expanded(
              child: TextField(
                controller: _textCtrl,
                focusNode: _composerFocusNode,
                maxLength: 500,
                textInputAction: TextInputAction.send,
                onEditingComplete: () {},
                onChanged: _handleTextChanged,
                onSubmitted: (_) => _submit(),
                style: const TextStyle(fontSize: 13),
                decoration: InputDecoration(
                  hintText: 'Message room...',
                  counterText: '',
                  isDense: true,
                  fillColor: SwColors.inputFill,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: const BorderSide(color: SwColors.border),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: const BorderSide(color: SwColors.border),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(color: cs.primary, width: 1.4),
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 6),
            IconButton(
              focusNode: _sendBtnFocusNode,
              icon: const Icon(Icons.send, size: 18),
              style: IconButton.styleFrom(
                backgroundColor: cs.primary,
                foregroundColor: cs.onPrimary,
                minimumSize: const Size(42, 42),
              ),
              tooltip: 'Send message',
              onPressed: _submit,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFloatingFade(BuildContext context) {
    if (!widget.floatingVisible) {
      return const SizedBox.shrink();
    }

    final cs = Theme.of(context).colorScheme;
    final alignment = switch (widget.floatingCorner) {
      FloatingChatCorner.topLeft => Alignment.topLeft,
      FloatingChatCorner.topRight => Alignment.topRight,
      FloatingChatCorner.bottomLeft => Alignment.bottomLeft,
      FloatingChatCorner.bottomRight => Alignment.bottomRight,
    };

    final visibleMsgs = widget.messages.where((m) {
      if (_floatingComposerOpen) return true;
      return (_nowMs - m.sentAtMs) <= 5000;
    }).toList();

    final recentSlice = visibleMsgs.length > 5
        ? visibleMsgs.sublist(visibleMsgs.length - 5)
        : visibleMsgs;

    return Align(
      alignment: alignment,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 60, 16, 80),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 320, maxHeight: 240),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (recentSlice.isNotEmpty)
                IgnorePointer(
                  ignoring: !_floatingComposerOpen,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: BackdropFilter(
                      filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                      child: Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: Colors.black.withAlpha(
                            (widget.floatingOpacity * 255)
                                .round()
                                .clamp(40, 230),
                          ),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: Colors.white12),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            for (final m in recentSlice)
                              Padding(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 2),
                                child: Text(
                                  m.system
                                      ? (m.text ?? '')
                                      : '${m.senderName}: ${m.text ?? m.reactionEmoji ?? ''}',
                                  style: TextStyle(
                                    color:
                                        m.system ? Colors.white70 : Colors.white,
                                    fontSize: 12,
                                  ),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              if (_floatingComposerOpen)
                Container(
                  margin: const EdgeInsets.only(top: 6),
                  decoration: BoxDecoration(
                    color: SwColors.surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: SwColors.borderStrong),
                  ),
                  child: _buildComposer(cs),
                ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    icon: Icon(
                      _floatingComposerOpen
                          ? Icons.keyboard_hide_rounded
                          : Icons.chat_bubble_outline_rounded,
                      size: 18,
                      color: Colors.white70,
                    ),
                    tooltip: 'Reply in fullscreen chat',
                    onPressed: () => setState(
                      () => _floatingComposerOpen = !_floatingComposerOpen,
                    ),
                  ),
                  if (widget.onToggleFloating != null)
                    IconButton(
                      icon: const Icon(
                        Icons.visibility_off_rounded,
                        size: 18,
                        color: Colors.white70,
                      ),
                      tooltip: 'Hide chat (C)',
                      onPressed: widget.onToggleFloating,
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
