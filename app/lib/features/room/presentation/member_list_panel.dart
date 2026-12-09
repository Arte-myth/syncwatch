import 'package:material_ui/material_ui.dart';

import '../../../core/protocol/protocol_models.dart';
import '../../chat/presentation/chat_panel.dart';

/// Displays connected members with speaking indicator, mic state, buffering
/// badge, Mode B file match status, connection quality, and sync drift in ms.
class MemberListPanel extends StatelessWidget {
  const MemberListPanel({
    super.key,
    required this.members,
    required this.localMemberId,
    required this.isLocalHost,
    this.onTransferHost,
  });

  final List<MemberInfo> members;
  final String? localMemberId;
  final bool isLocalHost;
  final ValueChanged<String>? onTransferHost;

  @override
  Widget build(BuildContext context) {
    if (members.isEmpty) {
      return const Center(
        child: Text(
          'Waiting for members...',
          style: TextStyle(color: Colors.white54),
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.symmetric(vertical: 6),
      itemCount: members.length,
      itemBuilder: (ctx, i) {
        final m = members[i];
        final isMe = m.id == localMemberId;
        final avatarColor = parseHexColor(m.color);

        return ListTile(
          dense: true,
          leading: Container(
            padding: const EdgeInsets.all(2),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: m.speaking ? Colors.greenAccent : Colors.transparent,
                width: 2,
              ),
            ),
            child: CircleAvatar(
              radius: 14,
              backgroundColor: avatarColor,
              child: Text(
                m.displayName.isNotEmpty
                    ? m.displayName[0].toUpperCase()
                    : '?',
                style: const TextStyle(color: Colors.white, fontSize: 12),
              ),
            ),
          ),
          title: Row(
            children: [
              Flexible(
                child: Text(
                  isMe ? '${m.displayName} (You)' : m.displayName,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13),
                ),
              ),
              if (m.isHost) ...[
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.amber.withAlpha(45),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: const Text(
                    'HOST',
                    style: TextStyle(
                      color: Colors.amberAccent,
                      fontSize: 9,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ],
          ),
          subtitle: Wrap(
            spacing: 8,
            children: [
              Text(
                '${m.driftMs >= 0 ? '+' : ''}${m.driftMs} ms',
                style: TextStyle(
                  fontSize: 11,
                  color: m.driftMs.abs() < 80
                      ? Colors.greenAccent
                      : m.driftMs.abs() < 250
                          ? Colors.amberAccent
                          : Colors.redAccent,
                ),
              ),
              if (m.buffering)
                const Text(
                  'Buffering...',
                  style: TextStyle(fontSize: 11, color: Colors.amberAccent),
                ),
              if (m.fileStatus != FileMatchStatus.none)
                Text(
                  _fileLabel(m.fileStatus),
                  style: TextStyle(
                    fontSize: 11,
                    color: m.fileStatus == FileMatchStatus.matched
                        ? Colors.greenAccent
                        : Colors.orangeAccent,
                  ),
                ),
            ],
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                m.muted ? Icons.mic_off : Icons.mic,
                size: 16,
                color: m.muted ? Colors.white38 : Colors.greenAccent,
              ),
              const SizedBox(width: 6),
              Icon(
                Icons.signal_cellular_alt,
                size: 15,
                color: switch (m.connectionQuality) {
                  ConnectionQuality.good => Colors.greenAccent,
                  ConnectionQuality.fair => Colors.amberAccent,
                  ConnectionQuality.poor => Colors.redAccent,
                },
              ),
              if (isLocalHost && !isMe && onTransferHost != null)
                PopupMenuButton<String>(
                  iconSize: 18,
                  onSelected: (_) => onTransferHost!(m.id),
                  itemBuilder: (_) => const [
                    PopupMenuItem<String>(
                      value: 'transfer',
                      child: Text('Make Host'),
                    ),
                  ],
                ),
            ],
          ),
        );
      },
    );
  }

  static String _fileLabel(FileMatchStatus s) => switch (s) {
        FileMatchStatus.matched => 'File matched',
        FileMatchStatus.mismatch => 'Version mismatch',
        FileMatchStatus.unselected => 'No file selected',
        FileMatchStatus.none => '',
      };
}
