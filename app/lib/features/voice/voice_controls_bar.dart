import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../core/protocol/protocol_models.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/sw_widgets.dart';
import 'voice_controller.dart';

/// Compact voice toolbar + audio settings sheet integrated into [RoomScreen].
/// Meets >=48dp touch targets and renders join/leave, mute/unmute, push-to-talk
/// (Windows configurable hotkey + Android hold button), Bluetooth/speaker routing,
/// auto-duck indicator, per-user volume controls, and a clean error pill.
class VoiceControlsBar extends StatelessWidget {
  const VoiceControlsBar({
    super.key,
    required this.controller,
    required this.members,
    required this.localMemberId,
    required this.onJoinVoice,
  });

  final VoiceController controller;
  final List<MemberInfo> members;
  final String? localMemberId;
  final VoidCallback onJoinVoice;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final s = controller.state;
        final isConnected = s.phase == VoiceConnectionPhase.connected;
        final isConnecting = s.phase == VoiceConnectionPhase.connecting ||
            s.phase == VoiceConnectionPhase.reconnecting;

        return Container(
          decoration: const BoxDecoration(
            color: SwColors.bar,
            border: Border(bottom: BorderSide(color: SwColors.border)),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Row(
            children: [
              if (!isConnected && !isConnecting)
                ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: OutlinedButton.icon(
                    key: const Key('voice_join_button'),
                    onPressed: onJoinVoice,
                    icon: const Icon(Icons.headset_mic_outlined, size: 17),
                    label: const Text('Join Voice'),
                  ),
                ),
              if (isConnecting)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: SwGlassPill(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 13,
                          height: 13,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: cs.primary,
                          ),
                        ),
                        const SizedBox(width: 8),
                        const Text(
                          'Connecting voice...',
                          style: TextStyle(fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                ),
              if (isConnected)
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        ConstrainedBox(
                          constraints:
                              const BoxConstraints(minWidth: 48, minHeight: 48),
                          child: IconButton(
                            key: const Key('voice_mute_button'),
                            tooltip: s.muted ? 'Unmute mic' : 'Mute mic',
                            onPressed:
                                s.pushToTalk ? null : controller.toggleMute,
                            style: IconButton.styleFrom(
                              backgroundColor: s.muted
                                  ? SwColors.danger.withAlpha(30)
                                  : s.localSpeaking
                                      ? SwColors.success.withAlpha(32)
                                      : SwColors.surfaceElevated,
                            ),
                            icon: Icon(
                              s.muted
                                  ? Icons.mic_off_rounded
                                  : Icons.mic_rounded,
                              color: s.muted
                                  ? SwColors.danger
                                  : s.localSpeaking
                                      ? SwColors.success
                                      : Colors.white,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        FilterChip(
                          key: const Key('voice_ptt_toggle'),
                          label: Text(
                            s.pushToTalk
                                ? 'PTT (${s.pttKeyLabel})'
                                : 'Open Mic',
                          ),
                          selected: s.pushToTalk,
                          onSelected: (v) => controller.setPushToTalk(v),
                        ),
                        if (s.pushToTalk) ...[
                          const SizedBox(width: 6),
                          Listener(
                            onPointerDown: (_) =>
                                controller.setPushToTalkPressed(true),
                            onPointerUp: (_) =>
                                controller.setPushToTalkPressed(false),
                            onPointerCancel: (_) =>
                                controller.setPushToTalkPressed(false),
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(minHeight: 48),
                              child: FilledButton(
                                key: const Key('voice_ptt_hold_button'),
                                onPressed: () {},
                                style: FilledButton.styleFrom(
                                  backgroundColor: !s.muted
                                      ? SwColors.success
                                      : SwColors.surfaceHighest,
                                  foregroundColor:
                                      !s.muted ? Colors.black : Colors.white,
                                ),
                                child: Text(
                                  !s.muted ? 'Talking...' : 'Hold to Talk',
                                ),
                              ),
                            ),
                          ),
                        ],
                        if (Platform.isAndroid) ...[
                          const SizedBox(width: 4),
                          ConstrainedBox(
                            constraints: const BoxConstraints(
                              minWidth: 48,
                              minHeight: 48,
                            ),
                            child: IconButton(
                              tooltip: s.speakerphoneOn
                                  ? 'Speakerphone (tap for Headset/BT)'
                                  : 'Headset / Bluetooth',
                              icon: Icon(
                                s.speakerphoneOn
                                    ? Icons.volume_up_rounded
                                    : Icons.bluetooth_audio_rounded,
                              ),
                              onPressed: () =>
                                  controller.setSpeakerphonePreferred(
                                !s.speakerphoneOn,
                              ),
                            ),
                          ),
                        ],
                        if (s.isDucking) ...[
                          const SizedBox(width: 6),
                          const Tooltip(
                            message: 'Movie volume lowered while someone speaks',
                            child: Chip(
                              avatar: Icon(Icons.graphic_eq, size: 14),
                              label: Text(
                                'Ducking',
                                style: TextStyle(fontSize: 11),
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(width: 4),
                        ConstrainedBox(
                          constraints:
                              const BoxConstraints(minWidth: 48, minHeight: 48),
                          child: IconButton(
                            key: const Key('voice_settings_button'),
                            tooltip: 'Voice devices & participant volumes',
                            icon: const Icon(Icons.tune_rounded),
                            onPressed: () => _openVoiceSheet(context),
                          ),
                        ),
                        ConstrainedBox(
                          constraints:
                              const BoxConstraints(minWidth: 48, minHeight: 48),
                          child: IconButton(
                            key: const Key('voice_leave_button'),
                            tooltip: 'Leave voice',
                            icon: const Icon(
                              Icons.call_end_rounded,
                              color: SwColors.danger,
                            ),
                            onPressed: controller.leave,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              if (s.errorMessage != null) ...[
                const SizedBox(width: 8),
                Flexible(
                  child: Tooltip(
                    message: s.errorMessage!,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(999),
                      onTap: () => showDialog<void>(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          title: const Text('Voice Connection Issue'),
                          content: SelectableText(s.errorMessage!),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.of(ctx).pop(),
                              child: const Text('Close'),
                            ),
                            FilledButton(
                              onPressed: () {
                                Navigator.of(ctx).pop();
                                onJoinVoice();
                              },
                              child: const Text('Retry'),
                            ),
                          ],
                        ),
                      ),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: SwColors.danger.withAlpha(28),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: SwColors.danger.withAlpha(110),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.error_outline_rounded,
                              size: 14,
                              color: SwColors.danger,
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                s.errorMessage!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: SwColors.danger,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Future<void> _openVoiceSheet(BuildContext context) async {
    await controller.refreshDevices();
    if (!context.mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => ListenableBuilder(
        listenable: controller,
        builder: (context, _) {
          final s = controller.state;
          final remoteMembers =
              members.where((m) => m.id != localMemberId).toList();
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
              child: ListView(
                shrinkWrap: true,
                children: [
                  const SwSectionHeader(
                    icon: Icons.headset_mic_outlined,
                    title: 'Voice Settings',
                    subtitle: 'Microphones, speakers, and individual volumes.',
                  ),
                  const SizedBox(height: 14),
                  SwSurfaceCard(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      children: [
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Auto-duck movie while speaking'),
                          value: s.autoDuckEnabled,
                          onChanged: (v) =>
                              controller.updatePreferences(autoDuckEnabled: v),
                        ),
                        if (Platform.isWindows)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('Push-to-Talk Hotkey'),
                            trailing: DropdownButton<String>(
                              value: s.pttKeyLabel,
                              items: VoiceController.supportedPttKeys
                                  .map(
                                    (k) => DropdownMenuItem(
                                      value: k,
                                      child: Text(k),
                                    ),
                                  )
                                  .toList(),
                              onChanged: (k) {
                                if (k != null) {
                                  controller.updatePreferences(pttKeyLabel: k);
                                }
                              },
                            ),
                          ),
                        if (s.audioInputs.isNotEmpty)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('Input Microphone'),
                            subtitle: DropdownButton<String>(
                              isExpanded: true,
                              value: s.selectedInputId,
                              items: s.audioInputs
                                  .map(
                                    (d) => DropdownMenuItem(
                                      value: d.deviceId,
                                      child: Text(
                                        d.label.isEmpty ? d.deviceId : d.label,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  )
                                  .toList(),
                              onChanged: (id) {
                                final dev = s.audioInputs
                                    .where((d) => d.deviceId == id)
                                    .firstOrNull;
                                if (dev != null) controller.selectAudioInput(dev);
                              },
                            ),
                          ),
                        if (s.audioOutputs.isNotEmpty)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('Output Speaker / Headset'),
                            subtitle: DropdownButton<String>(
                              isExpanded: true,
                              value: s.selectedOutputId,
                              items: s.audioOutputs
                                  .map(
                                    (d) => DropdownMenuItem(
                                      value: d.deviceId,
                                      child: Text(
                                        d.label.isEmpty ? d.deviceId : d.label,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  )
                                  .toList(),
                              onChanged: (id) {
                                final dev = s.audioOutputs
                                    .where((d) => d.deviceId == id)
                                    .firstOrNull;
                                if (dev != null) {
                                  controller.selectAudioOutput(dev);
                                }
                              },
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (remoteMembers.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    SwSurfaceCard(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Participant Volumes',
                            style: TextStyle(fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 6),
                          for (final m in remoteMembers)
                            ListTile(
                              contentPadding: EdgeInsets.zero,
                              dense: true,
                              title: Text(m.displayName),
                              subtitle: Slider(
                                min: 0,
                                max: 1,
                                divisions: 20,
                                value: s.participantVolumes[m.id] ?? 1.0,
                                onChanged: (v) =>
                                    controller.setParticipantVolume(m.id, v),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
