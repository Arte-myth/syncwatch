import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../core/protocol/protocol_models.dart';
import 'voice_controller.dart';

/// Compact voice toolbar + audio settings sheet integrated into [RoomScreen].
/// Meets >=48dp touch targets and renders join/leave, mute/unmute, push-to-talk
/// (Windows configurable hotkey + Android hold button), Bluetooth/speaker routing,
/// auto-duck indicator, and per-user volume controls.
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
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final s = controller.state;
        final isConnected = s.phase == VoiceConnectionPhase.connected;
        final isConnecting = s.phase == VoiceConnectionPhase.connecting ||
            s.phase == VoiceConnectionPhase.reconnecting;

        return Material(
          color: const Color(0xFF141720),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  if (!isConnected && !isConnecting)
                    ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 48),
                      child: FilledButton.tonalIcon(
                        key: const Key('voice_join_button'),
                        onPressed: onJoinVoice,
                        icon: const Icon(Icons.headset_mic_outlined, size: 18),
                        label: const Text('Join Voice'),
                      ),
                    ),
                  if (isConnecting)
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 12),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                          SizedBox(width: 8),
                          Text(
                            'Connecting voice...',
                            style: TextStyle(fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                  if (isConnected) ...[
                    ConstrainedBox(
                      constraints:
                          const BoxConstraints(minWidth: 48, minHeight: 48),
                      child: IconButton(
                        key: const Key('voice_mute_button'),
                        tooltip: s.muted ? 'Unmute mic' : 'Mute mic',
                        onPressed:
                            s.pushToTalk ? null : controller.toggleMute,
                        icon: Icon(
                          s.muted ? Icons.mic_off : Icons.mic,
                          color: s.muted
                              ? Colors.redAccent
                              : s.localSpeaking
                                  ? Colors.greenAccent
                                  : Colors.white,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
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
                                  ? Colors.green
                                  : Colors.indigo,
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
                        constraints:
                            const BoxConstraints(minWidth: 48, minHeight: 48),
                        child: IconButton(
                          tooltip: s.speakerphoneOn
                              ? 'Speakerphone (tap for Headset/BT)'
                              : 'Headset / Bluetooth',
                          icon: Icon(
                            s.speakerphoneOn
                                ? Icons.volume_up
                                : Icons.bluetooth_audio,
                          ),
                          onPressed: () => controller.setSpeakerphonePreferred(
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
                        icon: const Icon(Icons.tune),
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
                          Icons.call_end,
                          color: Colors.redAccent,
                        ),
                        onPressed: controller.leave,
                      ),
                    ),
                  ],
                  if (s.errorMessage != null) ...[
                    const SizedBox(width: 8),
                    Tooltip(
                      message: s.errorMessage!,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 260),
                        child: SelectableText(
                          s.errorMessage!,
                          style: const TextStyle(
                            color: Colors.redAccent,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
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
      builder: (ctx) => ListenableBuilder(
        listenable: controller,
        builder: (context, _) {
          final s = controller.state;
          final remoteMembers =
              members.where((m) => m.id != localMemberId).toList();
          return Padding(
            padding: const EdgeInsets.all(16),
            child: ListView(
              shrinkWrap: true,
              children: [
                const Text(
                  'Voice Settings',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  title: const Text('Auto-duck movie while speaking'),
                  value: s.autoDuckEnabled,
                  onChanged: (v) =>
                      controller.updatePreferences(autoDuckEnabled: v),
                ),
                if (Platform.isWindows)
                  ListTile(
                    title: const Text('Push-to-Talk Hotkey'),
                    trailing: DropdownButton<String>(
                      value: s.pttKeyLabel,
                      items: VoiceController.supportedPttKeys
                          .map(
                            (k) => DropdownMenuItem(value: k, child: Text(k)),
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
                        if (dev != null) controller.selectAudioOutput(dev);
                      },
                    ),
                  ),
                if (remoteMembers.isNotEmpty) ...[
                  const Divider(),
                  const Text(
                    'Participant Volumes',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  for (final m in remoteMembers)
                    ListTile(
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
              ],
            ),
          );
        },
      ),
    );
  }
}
