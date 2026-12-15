import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../../core/player/player_config.dart';
import '../../../core/protocol/protocol_models.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/sw_widgets.dart';
import '../../../core/update/app_update_service.dart';
import '../../chat/presentation/chat_panel.dart';
import '../data/user_identity_store.dart';

enum SettingsCategory {
  syncAndAudio,
  roomControls,
  appearanceAndChat,
  generalAndServer,
  updates,
  advanced,
}

/// Clean categorized Settings modal dialog/sheet with a sidebar rail on wide
/// screens and category pills on narrow screens.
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
    this.onLeaveRoom,
  });

  final UserSettings initialSettings;
  final ValueChanged<UserSettings> onSettingsChanged;
  final bool isInRoom;
  final bool isLocalHost;
  final ControlMode controlMode;
  final bool waitForEveryone;
  final ValueChanged<ControlMode>? onRoomControlModeChanged;
  final ValueChanged<bool>? onRoomWaitForEveryoneChanged;
  final VoidCallback? onLeaveRoom;

  @override
  State<SettingsSheet> createState() => _SettingsSheetState();
}

class _SettingsSheetState extends State<SettingsSheet> {
  late UserSettings _s;
  late ControlMode _controlMode;
  late bool _waitForEveryone;
  late SettingsCategory _category;
  late final TextEditingController _nameCtrl;
  late final TextEditingController _serverCtrl;
  late final TextEditingController _ytDlpPathCtrl;
  bool _showDriftFormula = false;
  bool _checkingUpdates = false;
  bool _downloadingUpdate = false;
  double? _downloadProgress;
  UpdateCheckResult? _updateResult;
  String? _updateError;

  @override
  void initState() {
    super.initState();
    _s = widget.initialSettings;
    _controlMode = widget.controlMode;
    _waitForEveryone = widget.waitForEveryone;
    _category = widget.isInRoom && widget.isLocalHost
        ? SettingsCategory.roomControls
        : SettingsCategory.syncAndAudio;
    _nameCtrl = TextEditingController(text: _s.displayName);
    _serverCtrl = TextEditingController(text: _s.serverUrl);
    _ytDlpPathCtrl = TextEditingController(text: _s.ytDlpPath);
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _serverCtrl.dispose();
    _ytDlpPathCtrl.dispose();
    super.dispose();
  }

  Future<void> _update(UserSettings next) async {
    setState(() => _s = next);
    await UserIdentityStore.save(next);
    widget.onSettingsChanged(next);
  }

  List<SettingsCategory> get _visibleCategories => [
        if (widget.isInRoom && widget.isLocalHost) SettingsCategory.roomControls,
        SettingsCategory.syncAndAudio,
        SettingsCategory.appearanceAndChat,
        if (!widget.isInRoom) SettingsCategory.generalAndServer,
        SettingsCategory.updates,
        SettingsCategory.advanced,
      ];

  (String, IconData) _catMeta(SettingsCategory c) => switch (c) {
        SettingsCategory.roomControls => (
            'Room Rules',
            Icons.admin_panel_settings_outlined,
          ),
        SettingsCategory.syncAndAudio => ('Audio & Sync', Icons.sync_rounded),
        SettingsCategory.appearanceAndChat => (
            'Theme & Chat',
            Icons.palette_outlined,
          ),
        SettingsCategory.generalAndServer => (
            'Profile & Server',
            Icons.dns_outlined,
          ),
        SettingsCategory.updates => ('Updates', Icons.system_update_rounded),
        SettingsCategory.advanced => ('Advanced', Icons.science_outlined),
      };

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
    final cats = _visibleCategories;
    final size = MediaQuery.sizeOf(context);
    final isWide = size.width >= 640;

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      backgroundColor: SwColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: SwColors.borderStrong),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 740,
          maxHeight: (size.height * 0.84).clamp(360, 640),
        ),
        child: Column(
          children: [
            // Header
            Container(
              height: 56,
              padding: const EdgeInsets.fromLTRB(20, 0, 10, 0),
              decoration: const BoxDecoration(
                color: SwColors.bar,
                borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
                border: Border(bottom: BorderSide(color: SwColors.border)),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.settings_outlined,
                    size: 20,
                    color: SwColors.textSecondary,
                  ),
                  const SizedBox(width: 10),
                  const Text(
                    'Settings',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: SwColors.textPrimary,
                    ),
                  ),
                  const Spacer(),
                  if (widget.isInRoom && widget.onLeaveRoom != null) ...[
                    OutlinedButton.icon(
                      onPressed: widget.onLeaveRoom,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: SwColors.danger,
                        side: BorderSide(color: SwColors.danger.withAlpha(110)),
                        minimumSize: const Size(44, 36),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                      ),
                      icon: const Icon(Icons.logout_rounded, size: 15),
                      label: const Text('Leave Room'),
                    ),
                    const SizedBox(width: 8),
                  ],
                  const Text(
                    'Auto-saved',
                    style: TextStyle(fontSize: 11.5, color: SwColors.textMuted),
                  ),
                  const SizedBox(width: 6),
                  IconButton(
                    tooltip: 'Close settings',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            Expanded(
              child: isWide
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // Left Navigation Rail
                        Container(
                          width: 200,
                          padding: const EdgeInsets.all(10),
                          decoration: const BoxDecoration(
                            color: SwColors.bar,
                            borderRadius: BorderRadius.only(
                              bottomLeft: Radius.circular(16),
                            ),
                            border: Border(
                              right: BorderSide(color: SwColors.border),
                            ),
                          ),
                          child: ListView(
                            children: [
                              for (final cat in cats)
                                _NavTile(
                                  key: Key('settings_tab_${cat.name}'),
                                  label: _catMeta(cat).$1,
                                  icon: _catMeta(cat).$2,
                                  selected: _category == cat,
                                  accent: cs.primary,
                                  onTap: () => setState(() => _category = cat),
                                ),
                            ],
                          ),
                        ),
                        Expanded(
                          child: AnimatedSwitcher(
                            duration: const Duration(milliseconds: 160),
                            child: SingleChildScrollView(
                              key: ValueKey(_category),
                              padding: const EdgeInsets.all(22),
                              child: _buildCategoryBody(cs),
                            ),
                          ),
                        ),
                      ],
                    )
                  : Column(
                      children: [
                        SizedBox(
                          height: 48,
                          child: ListView(
                            scrollDirection: Axis.horizontal,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            children: [
                              for (final cat in cats)
                                Padding(
                                  padding: const EdgeInsets.only(right: 8),
                                  child: ChoiceChip(
                                    key: Key('settings_tab_${cat.name}'),
                                    label: Text(_catMeta(cat).$1),
                                    selected: _category == cat,
                                    onSelected: (_) =>
                                        setState(() => _category = cat),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const Divider(height: 1),
                        Expanded(
                          child: SingleChildScrollView(
                            key: ValueKey(_category),
                            padding: const EdgeInsets.all(18),
                            child: _buildCategoryBody(cs),
                          ),
                        ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCategoryBody(ColorScheme cs) {
    switch (_category) {
      case SettingsCategory.roomControls:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SwSectionHeader(
              icon: Icons.admin_panel_settings_outlined,
              title: 'Room Host Controls',
              subtitle:
                  'Live changes take effect right away for everyone in this room.',
            ),
            const SizedBox(height: 18),
            const Text(
              'Who can play, pause, and seek?',
              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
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
            const SizedBox(height: 14),
            SwitchListTile(
              key: const Key('settings_wait_for_everyone'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Wait for everyone when buffering'),
              subtitle: const Text(
                'Pauses playback if any viewer buffers for over 1 second.',
                style: TextStyle(fontSize: 12, color: SwColors.textSecondary),
              ),
              value: _waitForEveryone,
              onChanged: (v) {
                setState(() => _waitForEveryone = v);
                widget.onRoomWaitForEveryoneChanged?.call(v);
              },
            ),
          ],
        );

      case SettingsCategory.syncAndAudio:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SwSectionHeader(
              icon: Icons.sync_rounded,
              title: 'Audio & Sync Calibration',
              subtitle: 'Local settings that only affect your own device.',
            ),
            const SizedBox(height: 16),
            SwitchListTile(
              key: const Key('settings_auto_duck'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Auto-duck movie volume during voice chat'),
              subtitle: const Text(
                'Lowers movie audio gently whenever someone is talking.',
                style: TextStyle(fontSize: 12, color: SwColors.textSecondary),
              ),
              value: _s.autoDuck,
              onChanged: (v) => _update(_s.copyWith(autoDuck: v)),
            ),
            const Divider(height: 24),
            Row(
              children: [
                const Text(
                  'Bluetooth / Audio Offset',
                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                ),
                const Spacer(),
                Text(
                  '${_s.manualOffsetMs >= 0 ? '+' : ''}${_s.manualOffsetMs} ms',
                  style: TextStyle(
                    color: cs.primary,
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                if (_s.manualOffsetMs != 0)
                  TextButton(
                    onPressed: () => _update(_s.copyWith(manualOffsetMs: 0)),
                    child: const Text('Reset'),
                  ),
              ],
            ),
            const SizedBox(height: 2),
            const Text(
              'Shift timing slightly if wireless speakers feel delayed.',
              style: TextStyle(fontSize: 12, color: SwColors.textSecondary),
            ),
            Slider(
              key: const Key('settings_manual_offset_slider'),
              min: -1000,
              max: 1000,
              divisions: 80,
              value: _s.manualOffsetMs.clamp(-1000, 1000).toDouble(),
              onChanged: (v) => _update(_s.copyWith(manualOffsetMs: v.round())),
            ),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final ms in const [-200, -100, 0, 100, 250])
                  ChoiceChip(
                    label: Text(ms == 0 ? '0 ms' : '${ms > 0 ? '+' : ''}$ms ms'),
                    selected: _s.manualOffsetMs == ms,
                    onSelected: (_) => _update(_s.copyWith(manualOffsetMs: ms)),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () =>
                  setState(() => _showDriftFormula = !_showDriftFormula),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    Icon(
                      _showDriftFormula
                          ? Icons.expand_less
                          : Icons.info_outline,
                      size: 16,
                      color: SwColors.textMuted,
                    ),
                    const SizedBox(width: 6),
                    const Text(
                      'How automatic drift correction works',
                      style: TextStyle(fontSize: 12, color: SwColors.textMuted),
                    ),
                  ],
                ),
              ),
            ),
            if (_showDriftFormula)
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: SwColors.canvas,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: SwColors.border),
                ),
                child: const Text(
                  'Under ${PlayerConfig.driftIgnoreMs} ms: ignored • '
                  '${PlayerConfig.driftIgnoreMs}–${PlayerConfig.driftRateNudgeMaxMs} ms: smooth ±3% speed catch-up • '
                  'Over ${PlayerConfig.driftRateNudgeMaxMs} ms: instant seek.',
                  style: TextStyle(
                    fontSize: 12,
                    color: SwColors.textSecondary,
                    height: 1.4,
                  ),
                ),
              ),
          ],
        );

      case SettingsCategory.appearanceAndChat:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SwSectionHeader(
              icon: Icons.palette_outlined,
              title: 'Theme & Fullscreen Chat',
              subtitle: 'Neutral dark carbon with crisp accent colors.',
            ),
            const SizedBox(height: 16),
            const Text(
              'Accent Theme',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final preset in AppThemePreset.values)
                  ChoiceChip(
                    avatar: Container(
                      width: 12,
                      height: 12,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: preset.primary,
                      ),
                    ),
                    label: Text(preset.label),
                    selected: _s.themePreset == preset,
                    onSelected: (_) =>
                        _update(_s.copyWith(themePreset: preset)),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            const Text(
              'Avatar Color',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              children: [
                for (final hex in UserIdentityStore.avatarPalette)
                  GestureDetector(
                    onTap: () => _update(_s.copyWith(avatarColor: hex)),
                    child: Container(
                      width: 26,
                      height: 26,
                      decoration: BoxDecoration(
                        color: parseHexColor(hex),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: _s.avatarColor == hex
                              ? Colors.white
                              : Colors.transparent,
                          width: 2.2,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const Divider(height: 26),
            Row(
              children: [
                const Text(
                  'Fullscreen Chat Opacity',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                ),
                const Spacer(),
                Text(
                  '${(_s.floatingChatOpacity * 100).round()}%',
                  style: const TextStyle(color: SwColors.textSecondary),
                ),
              ],
            ),
            Slider(
              key: const Key('settings_floating_opacity_slider'),
              min: 0.25,
              max: 1.0,
              divisions: 15,
              value: _s.floatingChatOpacity.clamp(0.25, 1.0),
              onChanged: (v) => _update(_s.copyWith(floatingChatOpacity: v)),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Fullscreen Chat Corner'),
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
        );

      case SettingsCategory.generalAndServer:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SwSectionHeader(
              icon: Icons.dns_outlined,
              title: 'Profile & Server',
              subtitle: 'Stored only on your device.',
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _nameCtrl,
              decoration: const InputDecoration(labelText: 'Display Name'),
              onChanged: (v) {
                if (v.trim().isNotEmpty) {
                  _update(_s.copyWith(displayName: v.trim()));
                }
              },
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _serverCtrl,
              decoration: const InputDecoration(
                labelText: 'SyncWatch Server URL',
                hintText: 'http://127.0.0.1:3000',
              ),
              onChanged: (v) {
                if (v.trim().isNotEmpty) {
                  _update(_s.copyWith(serverUrl: v.trim()));
                }
              },
            ),
          ],
        );

      case SettingsCategory.updates:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SwSectionHeader(
              icon: Icons.system_update_rounded,
              title: 'App Updates',
              subtitle:
                  'Checks GitHub Releases so everyone stays on the latest build.',
            ),
            const SizedBox(height: 16),
            SwSurfaceCard(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Text(
                        'Installed Version',
                        style: TextStyle(
                          fontSize: 13,
                          color: SwColors.textSecondary,
                        ),
                      ),
                      Spacer(),
                      Text(
                        'v${AppUpdateService.currentVersion}',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                  if (_updateResult != null) ...[
                    const Divider(height: 20),
                    if (_updateResult!.errorMessage != null)
                      Text(
                        _updateResult!.errorMessage!,
                        style: const TextStyle(
                          color: SwColors.warning,
                          fontSize: 12.5,
                        ),
                      )
                    else if (_updateResult!.hasUpdate) ...[
                      Text(
                        'New version available: v${_updateResult!.latestVersion}',
                        style: TextStyle(
                          color: cs.primary,
                          fontWeight: FontWeight.w700,
                          fontSize: 13.5,
                        ),
                      ),
                      if (_updateResult!.releaseNotes != null &&
                          _updateResult!.releaseNotes!.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text(
                          _updateResult!.releaseNotes!,
                          style: const TextStyle(
                            color: SwColors.textSecondary,
                            fontSize: 12,
                            height: 1.4,
                          ),
                        ),
                      ],
                    ] else
                      const Row(
                        children: [
                          Icon(
                            Icons.check_circle_rounded,
                            color: SwColors.success,
                            size: 17,
                          ),
                          SizedBox(width: 8),
                          Text(
                            'You are on the latest version.',
                            style: TextStyle(
                              color: SwColors.success,
                              fontWeight: FontWeight.w600,
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ),
                  ],
                  if (_updateError != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      _updateError!,
                      style: const TextStyle(
                        color: SwColors.danger,
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                  if (_downloadingUpdate) ...[
                    const SizedBox(height: 12),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(99),
                      child: LinearProgressIndicator(
                        value: _downloadProgress,
                        minHeight: 5,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  key: const Key('settings_check_updates_button'),
                  onPressed: _checkingUpdates || _downloadingUpdate
                      ? null
                      : () async {
                          setState(() {
                            _checkingUpdates = true;
                            _updateError = null;
                          });
                          final res = await AppUpdateService.checkForUpdate();
                          if (!mounted) return;
                          setState(() {
                            _checkingUpdates = false;
                            _updateResult = res;
                          });
                        },
                  icon: const Icon(Icons.refresh_rounded, size: 17),
                  label: Text(
                    _checkingUpdates ? 'Checking...' : 'Check for Updates',
                  ),
                ),
                if (_updateResult?.hasUpdate == true)
                  FilledButton.icon(
                    onPressed: _downloadingUpdate
                        ? null
                        : () async {
                            setState(() {
                              _downloadingUpdate = true;
                              _downloadProgress = null;
                              _updateError = null;
                            });
                            final err = await AppUpdateService.installUpdate(
                              _updateResult!,
                              onProgress: (p) {
                                if (mounted) {
                                  setState(() => _downloadProgress = p);
                                }
                              },
                            );
                            if (!mounted) return;
                            setState(() {
                              _downloadingUpdate = false;
                              _updateError = err;
                            });
                          },
                    icon: const Icon(Icons.download_rounded, size: 17),
                    label: Text(
                      _downloadingUpdate
                          ? 'Downloading...'
                          : 'Download & Install',
                    ),
                  ),
              ],
            ),
          ],
        );

      case SettingsCategory.advanced:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SwSectionHeader(
              icon: Icons.science_outlined,
              title: 'Advanced',
              subtitle: 'Experimental desktop features.',
              accent: SwColors.warning,
            ),
            const SizedBox(height: 12),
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
                padding: const EdgeInsets.only(top: 8),
                child: TextField(
                  controller: _ytDlpPathCtrl,
                  decoration: const InputDecoration(
                    labelText: 'yt-dlp binary path (leave blank for PATH)',
                  ),
                  onChanged: (v) => _update(_s.copyWith(ytDlpPath: v.trim())),
                ),
              ),
          ],
        );
    }
  }
}

class _NavTile extends StatelessWidget {
  const _NavTile({
    super.key,
    required this.label,
    required this.icon,
    required this.selected,
    required this.accent,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: InkWell(
        borderRadius: BorderRadius.circular(9),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
          decoration: BoxDecoration(
            color: selected ? SwColors.surfaceHighest : Colors.transparent,
            borderRadius: BorderRadius.circular(9),
            border: Border.all(
              color: selected ? SwColors.borderStrong : Colors.transparent,
            ),
          ),
          child: Row(
            children: [
              Icon(
                icon,
                size: 17,
                color: selected ? accent : SwColors.textSecondary,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                    color: selected
                        ? SwColors.textPrimary
                        : SwColors.textSecondary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
