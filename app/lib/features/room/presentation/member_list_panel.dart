import 'package:material_ui/material_ui.dart';

import '../../../core/protocol/protocol_models.dart';
import '../../../core/theme/app_theme.dart';
import '../../chat/presentation/chat_panel.dart';

/// Displays connected members with speaking indicator ring, mic state, buffering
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
          style: TextStyle(color: SwColors.textMuted),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.all(10),
      itemCount: members.length,
      separatorBuilder: (_, __) => const SizedBox(height: 6),
      itemBuilder: (ctx, i) {
        final m = members[i];
        final isMe = m.id == localMemberId;
        final avatarColor = parseHexColor(m.color);
        final driftColor = m.driftMs.abs() < 80
            ? SwColors.success
            : m.driftMs.abs() < 250
                ? SwColors.warning
                : SwColors.danger;

        return AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: SwColors.surfaceElevated,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: m.speaking
                  ? SwColors.success.withAlpha(150)
                  : SwColors.border,
            ),
          ),
          child: Row(
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: m.speaking ? SwColors.success : Colors.transparent,
                    width: 2,
                  ),
                ),
                child: CircleAvatar(
                  radius: 15,
                  backgroundColor: avatarColor,
                  child: Text(
                    m.displayName.isNotEmpty
                        ? m.displayName[0].toUpperCase()
                        : '?',
                    style: const TextStyle(
                      color: Colors.black,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            isMe ? '${m.displayName} (You)' : m.displayName,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: SwColors.textPrimary,
                            ),
                          ),
                        ),
                        if (m.isHost) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: SwColors.warning.withAlpha(32),
                              borderRadius: BorderRadius.circular(5),
                            ),
                            child: const Text(
                              'HOST',
                              style: TextStyle(
                                color: SwColors.warning,
                                fontSize: 9,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.4,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 3),
                    Wrap(
                      spacing: 8,
                      runSpacing: 2,
                      children: [
                        Text(
                          '${m.driftMs >= 0 ? '+' : ''}${m.driftMs} ms',
                          style: TextStyle(
                            fontSize: 11,
                            color: driftColor,
                            fontWeight: FontWeight.w600,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        if (m.buffering)
                          const Text(
                            'Buffering...',
                            style: TextStyle(
                              fontSize: 11,
                              color: SwColors.warning,
                            ),
                          ),
                        if (m.fileStatus != FileMatchStatus.none)
                          Text(
                            _fileLabel(m.fileStatus),
                            style: TextStyle(
                              fontSize: 11,
                              color: m.fileStatus == FileMatchStatus.matched
                                  ? SwColors.success
                                  : SwColors.warning,
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              Icon(
                m.muted ? Icons.mic_off_rounded : Icons.mic_rounded,
                size: 16,
                color: m.muted ? SwColors.textMuted : SwColors.success,
              ),
              const SizedBox(width: 6),
              Icon(
                Icons.signal_cellular_alt_rounded,
                size: 15,
                color: switch (m.connectionQuality) {
                  ConnectionQuality.good => SwColors.success,
                  ConnectionQuality.fair => SwColors.warning,
                  ConnectionQuality.poor => SwColors.danger,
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
