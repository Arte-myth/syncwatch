import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../core/protocol/protocol_models.dart';
import '../../room/data/user_identity_store.dart';

enum ChatLayoutMode {
  /// Side panel beside the video on Windows/tablets (video resizes, no overlap).
  docked,

  /// Stacked below the video on portrait phones (no overlap).
  stacked,

  /// Translucent corner overlay in fullscreen whose messages fade after ~5 s.
  floatingFade,
}

Color parseHexColor(String hex, [Color fallback = const Color(0xFF6C63FF)]) {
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
  final List<DateTime> _recentSends = [];
  Timer? _typingIdleTimer;
  Timer? _fadeSweepTimer;
  bool _isTyping = false;
  bool _floatingComposerOpen = false;
  int _nowMs = DateTime.now().millisecondsSinceEpoch;

  static const _reactionEmojis = ['👍', '😂', '😮', '❤️', '🔥'];

  @override
  void initState() {
    super.initState();
    _fadeSweepTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (widget.layoutMode == ChatLayoutMode.floatingFade && mounted) {
        setState(() => _nowMs = DateTime.now().millisecondsSinceEpoch);
      }
    });
  }

  @override
  void didUpdateWidget(ChatPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.messages.length != oldWidget.messages.length) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scrollCtrl.hasClients) {
          _scrollCtrl.animateTo(
            _scrollCtrl.position.maxScrollExtent,
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOut,
          );
        }
      });
    }
  }

  @override
  void dispose() {
    _typingIdleTimer?.cancel();
    _fadeSweepTimer?.cancel();
    _textCtrl.dispose();
    _scrollCtrl.dispose();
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
  }

  @override
  Widget build(BuildContext context) {
    if (widget.layoutMode == ChatLayoutMode.floatingFade) {
      return _buildFloatingFade(context);
    }

    final isDocked = widget.layoutMode == ChatLayoutMode.docked;
    return Container(
      width: isDocked ? 320 : double.infinity,
      decoration: BoxDecoration(
        color: const Color(0xFF141418),
        border: Border(
          left: isDocked
              ? const BorderSide(color: Colors.white12)
              : BorderSide.none,
          top: !isDocked
              ? const BorderSide(color: Colors.white12)
              : BorderSide.none,
        ),
      ),
      child: Column(
        children: [
          Container(
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: Colors.white12)),
            ),
            child: Row(
              children: [
                const Icon(Icons.chat_bubble_outline, size: 18),
                const SizedBox(width: 8),
                const Text(
                  'Room Chat',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                ),
                const Spacer(),
                if (widget.headerTrailing != null) widget.headerTrailing!,
              ],
            ),
          ),
          Expanded(child: _buildMessageList()),
          if (widget.typingNames.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  '${widget.typingNames.join(', ')} typing...',
                  style: const TextStyle(
                    fontSize: 11,
                    fontStyle: FontStyle.italic,
                    color: Colors.white60,
                  ),
                ),
              ),
            ),
          if (widget.onSendReaction != null)
            SizedBox(
              height: 36,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                children: [
                  for (final emoji in _reactionEmojis)
                    TextButton(
                      onPressed: () => widget.onSendReaction!(emoji),
                      style: TextButton.styleFrom(
                        minimumSize: const Size(36, 36),
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                      ),
                      child: Text(emoji, style: const TextStyle(fontSize: 16)),
                    ),
                ],
              ),
            ),
          _buildComposer(),
        ],
      ),
    );
  }

  Widget _buildMessageList() {
    if (widget.messages.isEmpty) {
      return const Center(
        child: Text(
          'Messages live only for this session.',
          style: TextStyle(color: Colors.white38, fontSize: 12),
        ),
      );
    }

    return ListView.builder(
      controller: _scrollCtrl,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      itemCount: widget.messages.length,
      itemBuilder: (ctx, i) {
        final m = widget.messages[i];
        if (m.system) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Text(
              m.text ?? '',
              style: const TextStyle(
                color: Colors.white54,
                fontSize: 12,
                fontStyle: FontStyle.italic,
              ),
            ),
          );
        }
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: '${m.senderName}: ',
                  style: TextStyle(
                    color: parseHexColor(m.senderColor),
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                  ),
                ),
                TextSpan(
                  text: m.text ?? m.reactionEmoji ?? '',
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildComposer() {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
        child: Row(
          children: [
            Expanded(
              child: TextField(
                controller: _textCtrl,
                maxLength: 500,
                onChanged: _handleTextChanged,
                onSubmitted: (_) => _submit(),
                decoration: const InputDecoration(
                  hintText: 'Message room...',
                  counterText: '',
                  isDense: true,
                  border: OutlineInputBorder(),
                  contentPadding: EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 10,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 6),
            IconButton(
              icon: const Icon(Icons.send),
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

    final alignment = switch (widget.floatingCorner) {
      FloatingChatCorner.topLeft => Alignment.topLeft,
      FloatingChatCorner.topRight => Alignment.topRight,
      FloatingChatCorner.bottomLeft => Alignment.bottomLeft,
      FloatingChatCorner.bottomRight => Alignment.bottomRight,
    };

    // Keep messages sent within the last 5 s (or last 4 if composer is open)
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
        padding: const EdgeInsets.fromLTRB(14, 60, 14, 72),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 300, maxHeight: 220),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (recentSlice.isNotEmpty)
                // Tap-through when idle (composer closed) so video controls stay usable
                IgnorePointer(
                  ignoring: !_floatingComposerOpen,
                  child: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Colors.black.withAlpha(
                        (widget.floatingOpacity * 255).round().clamp(40, 230),
                      ),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final m in recentSlice)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 2),
                            child: Text(
                              m.system
                                  ? (m.text ?? '')
                                  : '${m.senderName}: ${m.text ?? m.reactionEmoji ?? ''}',
                              style: TextStyle(
                                color: m.system ? Colors.white70 : Colors.white,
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
              if (_floatingComposerOpen)
                Container(
                  margin: const EdgeInsets.only(top: 6),
                  decoration: BoxDecoration(
                    color: Colors.black87,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: _buildComposer(),
                ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    icon: Icon(
                      _floatingComposerOpen
                          ? Icons.keyboard_hide
                          : Icons.chat_bubble_outline,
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
                        Icons.visibility_off,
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
