import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../../core/player/player_config.dart';
import '../../../core/protocol/protocol_models.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/sw_widgets.dart';
import '../../chat/presentation/chat_panel.dart';
import '../data/user_identity_store.dart';

/// App & Room settings modal sheet:
/// - Live theme accent presets & avatar customization
/// - Live host-only room permissions (`controlMode`, `waitForEveryone`)
/// - Manual local audio/video offset (±1000 ms) with quick presets
/// - Fullscreen floating chat opacity & corner preference with live preview
/// - Voice auto-duck preference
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
  bool _showSyncDetails = false;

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
    final cs = Theme.of(context).colorScheme;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(16, 4, 16, 16 + bottomInset),
      child: ListView(
        shrinkWrap: true,
        children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: cs.primary.withAlpha(32),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(Icons.tune_rounded, color: cs.primary, size: 20),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Settings',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        'Everything saves automatically',
                        style: TextStyle(
                          fontSize: 12,
                          color: SwColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                ConstrainedBox(
                  constraints:
                      const BoxConstraints(minWidth: 48, minHeight: 48),
                  child: IconButton(
                    tooltip: 'Close settings',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),

            // 1. Live Host Controls (when inside a room as host)
            if (widget.isInRoom && widget.isLocalHost) ...[
              SwSurfaceCard(
                padding: const EdgeInsets.all(16),
                accentBorder: cs.primary.withAlpha(80),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SwSectionHeader(
                      icon: Icons.admin_panel_settings_outlined,
                      title: 'Room Host Controls',
                      subtitle: 'Applies immediately for everyone in the room.',
                      accent: cs.primary,
                    ),
                    const SizedBox(height: 14),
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
                    const SizedBox(height: 8),
                    SwitchListTile(
                      key: const Key('settings_wait_for_everyone'),
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Wait for everyone when buffering'),
                      subtitle: const Text(
                        'Pauses playback if any viewer buffers for over 1 second.',
                        style: TextStyle(
                          fontSize: 12,
                          color: SwColors.textSecondary,
                        ),
                      ),
                      value: _waitForEveryone,
                      onChanged: (v) {
                        setState(() => _waitForEveryone = v);
                        widget.onRoomWaitForEveryoneChanged?.call(v);
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ],

            // 2. Audio & Sync Calibration
            SwSurfaceCard(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SwSectionHeader(
                    icon: Icons.sync_rounded,
                    title: 'Audio & Sync Calibration',
                    subtitle:
                        'Use a manual offset if Bluetooth headphones feel slightly early or late.',
                    accent: cs.secondary,
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    key: const Key('settings_auto_duck'),
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Auto-duck movie volume during voice chat'),
                    subtitle: const Text(
                      'Gently lowers movie audio whenever someone talks.',
                      style: TextStyle(
                        fontSize: 12,
                        color: SwColors.textSecondary,
                      ),
                    ),
                    value: _s.autoDuck,
                    onChanged: (v) => _update(_s.copyWith(autoDuck: v)),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      const Text(
                        'Manual Sync Offset',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const Spacer(),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: cs.primary.withAlpha(32),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          '${_s.manualOffsetMs >= 0 ? '+' : ''}${_s.manualOffsetMs} ms',
                          style: TextStyle(
                            color: cs.primary,
                            fontWeight: FontWeight.w700,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                      if (_s.manualOffsetMs != 0) ...[
                        const SizedBox(width: 6),
                        TextButton(
                          onPressed: () =>
                              _update(_s.copyWith(manualOffsetMs: 0)),
                          child: const Text('Reset'),
                        ),
                      ],
                    ],
                  ),
                  Slider(
                    key: const Key('settings_manual_offset_slider'),
                    min: -1000,
                    max: 1000,
                    divisions: 80,
                    value: _s.manualOffsetMs.clamp(-1000, 1000).toDouble(),
                    onChanged: (v) =>
                        _update(_s.copyWith(manualOffsetMs: v.round())),
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      for (final ms in const [-200, -100, 0, 100, 250])
                        ChoiceChip(
                          label: Text(ms == 0 ? '0 ms' : '${ms > 0 ? '+' : ''}$ms ms'),
                          selected: _s.manualOffsetMs == ms,
                          onSelected: (_) =>
                              _update(_s.copyWith(manualOffsetMs: ms)),
                        ),
                    ],
                  ),
                  InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () =>
                        setState(() => _showSyncDetails = !_showSyncDetails),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(
                        children: [
                          Icon(
                            _showSyncDetails
                                ? Icons.expand_less
                                : Icons.info_outline,
                            size: 16,
                            color: SwColors.textMuted,
                          ),
                          const SizedBox(width: 6),
                          const Text(
                            'How automatic drift correction works',
                            style: TextStyle(
                              fontSize: 12,
                              color: SwColors.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (_showSyncDetails)
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: SwColors.canvas.withAlpha(150),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Text(
                        'Under ${PlayerConfig.driftIgnoreMs} ms: ignored • '
                        '${PlayerConfig.driftIgnoreMs}–${PlayerConfig.driftRateNudgeMaxMs} ms: smooth ±3% speed catch-up • '
                        'Over ${PlayerConfig.driftRateNudgeMaxMs} ms: instant seek.',
                        style: TextStyle(
                          color: SwColors.textSecondary,
                          fontSize: 11.5,
                          height: 1.4,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // 3. Theme & Appearance
            SwSurfaceCard(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SwSectionHeader(
                    icon: Icons.palette_outlined,
                    title: 'Theme & Style',
                    subtitle: 'Pick your accent glow and chat avatar color.',
                    accent: cs.primary,
                  ),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final preset in AppThemePreset.values)
                        _ThemePresetTile(
                          preset: preset,
                          selected: _s.themePreset == preset,
                          onTap: () => _update(_s.copyWith(themePreset: preset)),
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    'Avatar Color',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: SwColors.textSecondary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      for (final hex in UserIdentityStore.avatarPalette)
                        GestureDetector(
                          onTap: () => _update(_s.copyWith(avatarColor: hex)),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 180),
                            width: 26,
                            height: 26,
                            decoration: BoxDecoration(
                              color: parseHexColor(hex),
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: _s.avatarColor == hex
                                    ? Colors.white
                                    : Colors.transparent,
                                width: 2.5,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // 4. Fullscreen Floating Chat with Live Mini-Preview
            SwSurfaceCard(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SwSectionHeader(
                    icon: Icons.chat_bubble_outline_rounded,
                    title: 'Fullscreen Floating Chat',
                    subtitle:
                        'Transparent chat messages shown only in fullscreen that fade away after 5 seconds.',
                    accent: cs.primary,
                  ),
                  const SizedBox(height: 14),
                  // Mini corner preview
                  _FloatingChatPreview(
                    corner: _s.floatingChatCorner,
                    opacity: _s.floatingChatOpacity,
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      const Text(
                        'Overlay Opacity',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        '${(_s.floatingChatOpacity * 100).round()}%',
                        style: const TextStyle(
                          color: SwColors.textSecondary,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                  Slider(
                    key: const Key('settings_floating_opacity_slider'),
                    min: 0.25,
                    max: 1.0,
                    divisions: 15,
                    value: _s.floatingChatOpacity.clamp(0.25, 1.0),
                    onChanged: (v) =>
                        _update(_s.copyWith(floatingChatOpacity: v)),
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
                ],
              ),
            ),
            const SizedBox(height: 12),

            // 5. Advanced (yt-dlp)
            SwSurfaceCard(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SwSectionHeader(
                    icon: Icons.science_outlined,
                    title: 'Advanced',
                    subtitle: 'Optional desktop-only tools.',
                    accent: SwColors.warning,
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    key: const Key('settings_ytdlp_switch'),
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Experimental yt-dlp URL resolver'),
                    subtitle: Text(
                      Platform.isAndroid
                          ? 'Unavailable on Android (Windows desktop only).'
                          : 'Off by default. Requires yt-dlp binary on Windows.',
                      style: const TextStyle(
                        fontSize: 12,
                        color: SwColors.textSecondary,
                      ),
                    ),
                    value: Platform.isAndroid ? false : _s.ytDlpEnabled,
                    onChanged: Platform.isAndroid ? null : _toggleYtDlp,
                  ),
                  if (!Platform.isAndroid && _s.ytDlpEnabled)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: TextField(
                        controller: _ytDlpPathCtrl,
                        decoration: const InputDecoration(
                          labelText:
                              'yt-dlp binary path (leave blank for PATH)',
                        ),
                        onChanged: (v) =>
                            _update(_s.copyWith(ytDlpPath: v.trim())),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
    );
  }
}

class _ThemePresetTile extends StatelessWidget {
  const _ThemePresetTile({
    required this.preset,
    required this.selected,
    required this.onTap,
  });

  final AppThemePreset preset;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          color: selected ? preset.primary.withAlpha(36) : SwColors.canvas,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? preset.primary : SwColors.border,
            width: selected ? 1.4 : 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 14,
              height: 14,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(
                  colors: [preset.primary, preset.secondary],
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              preset.label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected ? Colors.white : SwColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FloatingChatPreview extends StatelessWidget {
  const _FloatingChatPreview({
    required this.corner,
    required this.opacity,
  });

  final FloatingChatCorner corner;
  final double opacity;

  @override
  Widget build(BuildContext context) {
    final alignment = switch (corner) {
      FloatingChatCorner.topLeft => Alignment.topLeft,
      FloatingChatCorner.topRight => Alignment.topRight,
      FloatingChatCorner.bottomLeft => Alignment.bottomLeft,
      FloatingChatCorner.bottomRight => Alignment.bottomRight,
    };

    return Container(
      height: 82,
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        gradient: const LinearGradient(
          colors: [Color(0xFF1A1F33), Color(0xFF0B0D16)],
        ),
        border: Border.all(color: SwColors.border),
      ),
      child: Align(
        alignment: alignment,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: Colors.black.withAlpha((opacity * 255).round().clamp(40, 230)),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: Colors.white12),
          ),
          child: const Text(
            'Nyu: This scene is awesome!',
            style: TextStyle(fontSize: 11.5, color: Colors.white),
          ),
        ),
      ),
    );
  }
}
