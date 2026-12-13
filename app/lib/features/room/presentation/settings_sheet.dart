import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../../core/player/player_config.dart';
import '../../../core/protocol/protocol_models.dart';
import '../data/user_identity_store.dart';

/// App & Room settings modal sheet for M5:
/// - Manual local audio/video offset (±1000 ms) + read-only drift thresholds
/// - Fullscreen floating chat opacity & corner preference
/// - Voice auto-duck preference
/// - Live host-only room permissions (`controlMode`, `waitForEveryone`)
/// - Advanced experimental `yt-dlp` toggle (Windows only, off by default)
class SettingsSheet extends StatefulWidget {
  const SettingsSheet({
    super.key,
    required this.initialSettings,
    required this.onSettingsChanged,
    this.isInRoom = false,
    this.isLocalHost = false,
    this.controlMode = ControlMode.everyone,
    this.waitForEveryone = true,
    this.onRoomControlModeChanged,
    this.onRoomWaitForEveryoneChanged,
  });

  final UserSettings initialSettings;
  final ValueChanged<UserSettings> onSettingsChanged;
  final bool isInRoom;
  final bool isLocalHost;
  final ControlMode controlMode;
  final bool waitForEveryone;
  final ValueChanged<ControlMode>? onRoomControlModeChanged;
  final ValueChanged<bool>? onRoomWaitForEveryoneChanged;

  @override
  State<SettingsSheet> createState() => _SettingsSheetState();
}

class _SettingsSheetState extends State<SettingsSheet> {
  late UserSettings _s;
  late ControlMode _controlMode;
  late bool _waitForEveryone;
  late final TextEditingController _ytDlpPathCtrl;

  @override
  void initState() {
    super.initState();
    _s = widget.initialSettings;
    _controlMode = widget.controlMode;
    _waitForEveryone = widget.waitForEveryone;
    _ytDlpPathCtrl = TextEditingController(text: _s.ytDlpPath);
  }

  @override
  void dispose() {
    _ytDlpPathCtrl.dispose();
    super.dispose();
  }

  Future<void> _update(UserSettings next) async {
    setState(() => _s = next);
    await UserIdentityStore.save(next);
    widget.onSettingsChanged(next);
  }

  Future<void> _toggleYtDlp(bool enable) async {
    if (!enable) {
      await _update(_s.copyWith(ytDlpEnabled: false));
      return;
    }

    if (!_s.ytDlpNoticeAccepted) {
      final accepted = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Experimental yt-dlp Support'),
          content: const Text(
            'Resolving third-party links via yt-dlp is experimental, Windows-only, '
            'and off by default.\n\n'
            'Using yt-dlp may breach certain websites\' terms of service and can '
            'stop working without notice when sites change.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Enable'),
            ),
          ],
        ),
      );
      if (accepted != true) return;
    }

    await _update(
      _s.copyWith(ytDlpEnabled: true, ytDlpNoticeAccepted: true),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        left: 16,
        right: 16,
        top: 16,
        bottom: 16 + MediaQuery.of(context).viewInsets.bottom,
      ),
      child: ListView(
        shrinkWrap: true,
        children: [
          Row(
            children: [
              const Text(
                'Settings',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const Spacer(),
              ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                child: IconButton(
                  tooltip: 'Close settings',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close),
                ),
              ),
            ],
          ),
          const Divider(),
          if (widget.isInRoom && widget.isLocalHost) ...[
            const Text(
              'Room Host Controls (Live)',
              style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
            ),
            const SizedBox(height: 8),
            SegmentedButton<ControlMode>(
              key: const Key('settings_control_mode'),
              segments: const [
                ButtonSegment(
                  value: ControlMode.everyone,
                  label: Text('Everyone Controls'),
                  icon: Icon(Icons.group_outlined),
                ),
                ButtonSegment(
                  value: ControlMode.hostOnly,
                  label: Text('Host Only'),
                  icon: Icon(Icons.shield_outlined),
                ),
              ],
              selected: {_controlMode},
              onSelectionChanged: (sel) {
                final next = sel.first;
                setState(() => _controlMode = next);
                widget.onRoomControlModeChanged?.call(next);
              },
            ),
            SwitchListTile(
              key: const Key('settings_wait_for_everyone'),
              title: const Text('Wait for everyone when buffering (> 1s)'),
              value: _waitForEveryone,
              onChanged: (v) {
                setState(() => _waitForEveryone = v);
                widget.onRoomWaitForEveryoneChanged?.call(v);
              },
            ),
            const Divider(),
          ],
          const Text(
            'Local Sync & Audio Calibration',
            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(
              'Manual Sync Offset: ${_s.manualOffsetMs >= 0 ? '+' : ''}${_s.manualOffsetMs} ms',
            ),
            subtitle: Slider(
              key: const Key('settings_manual_offset_slider'),
              min: -1000,
              max: 1000,
              divisions: 80,
              value: _s.manualOffsetMs.clamp(-1000, 1000).toDouble(),
              onChanged: (v) {
                _update(_s.copyWith(manualOffsetMs: v.round()));
              },
            ),
            trailing: TextButton(
              onPressed: _s.manualOffsetMs == 0
                  ? null
                  : () => _update(_s.copyWith(manualOffsetMs: 0)),
              child: const Text('Reset'),
            ),
          ),
          const Text(
            'Drift correction (read-only): < ${PlayerConfig.driftIgnoreMs} ms ignored • '
            '${PlayerConfig.driftIgnoreMs}–${PlayerConfig.driftRateNudgeMaxMs} ms ±3% rate nudge • >= ${PlayerConfig.driftRateNudgeMaxMs} ms hard seek',
            style: TextStyle(color: Colors.white60, fontSize: 12),
          ),
          const SizedBox(height: 8),
          SwitchListTile(
            key: const Key('settings_auto_duck'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Auto-duck movie volume during voice chat'),
            value: _s.autoDuck,
            onChanged: (v) => _update(_s.copyWith(autoDuck: v)),
          ),
          const Divider(),
          const Text(
            'Fullscreen Floating Chat',
            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(
              'Overlay Opacity: ${(_s.floatingChatOpacity * 100).round()}%',
            ),
            subtitle: Slider(
              key: const Key('settings_floating_opacity_slider'),
              min: 0.25,
              max: 1.0,
              divisions: 15,
              value: _s.floatingChatOpacity.clamp(0.25, 1.0),
              onChanged: (v) => _update(_s.copyWith(floatingChatOpacity: v)),
            ),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Overlay Corner'),
            trailing: DropdownButton<FloatingChatCorner>(
              key: const Key('settings_floating_corner'),
              value: _s.floatingChatCorner,
              items: const [
                DropdownMenuItem(
                  value: FloatingChatCorner.topLeft,
                  child: Text('Top Left'),
                ),
                DropdownMenuItem(
                  value: FloatingChatCorner.topRight,
                  child: Text('Top Right'),
                ),
                DropdownMenuItem(
                  value: FloatingChatCorner.bottomLeft,
                  child: Text('Bottom Left'),
                ),
                DropdownMenuItem(
                  value: FloatingChatCorner.bottomRight,
                  child: Text('Bottom Right'),
                ),
              ],
              onChanged: (corner) {
                if (corner != null) {
                  _update(_s.copyWith(floatingChatCorner: corner));
                }
              },
            ),
          ),
          const Divider(),
          const Text(
            'Advanced',
            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
          ),
          SwitchListTile(
            key: const Key('settings_ytdlp_switch'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Experimental yt-dlp URL resolver'),
            subtitle: Text(
              Platform.isAndroid
                  ? 'Unavailable on Android (Windows desktop only).'
                  : 'Off by default. Requires yt-dlp binary on Windows.',
            ),
            value: Platform.isAndroid ? false : _s.ytDlpEnabled,
            onChanged: Platform.isAndroid ? null : _toggleYtDlp,
          ),
          if (!Platform.isAndroid && _s.ytDlpEnabled)
            TextField(
              controller: _ytDlpPathCtrl,
              decoration: const InputDecoration(
                labelText: 'yt-dlp binary path (leave blank for PATH)',
                border: OutlineInputBorder(),
              ),
              onChanged: (v) => _update(_s.copyWith(ytDlpPath: v.trim())),
            ),
        ],
      ),
    );
  }
}
