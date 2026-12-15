import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/protocol/protocol_models.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/sw_widgets.dart';
import '../../../core/update/app_update_service.dart';
import '../../chat/presentation/chat_panel.dart';
import '../data/room_client.dart';
import '../data/user_identity_store.dart';
import 'settings_sheet.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    this.initialJoinCode,
  });

  final String? initialJoinCode;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _nameCtrl = TextEditingController();
  final _serverCtrl = TextEditingController();
  final _joinCodeCtrl = TextEditingController();
  final _joinPasswordCtrl = TextEditingController();
  final _createPasswordCtrl = TextEditingController();

  UserSettings? _settings;
  ControlMode _controlMode = ControlMode.everyone;
  bool _waitForEveryone = true;
  int _maxMembers = 8;
  bool _busy = false;
  bool _showJoinPassword = false;
  bool _showCreateAdvanced = false;
  bool? _serverReachable;
  bool _pingingServer = false;
  String? _error;
  UpdateCheckResult? _updateResult;
  bool _updateDismissed = false;
  bool _downloadingUpdate = false;
  double? _downloadProgress;

  @override
  void initState() {
    super.initState();
    if (widget.initialJoinCode != null) {
      _joinCodeCtrl.text = widget.initialJoinCode!.toUpperCase();
    }
    _load();
  }

  Future<void> _load() async {
    final loaded = await UserIdentityStore.load();
    if (!mounted) return;
    setState(() {
      _settings = loaded;
      _nameCtrl.text = loaded.displayName;
      _serverCtrl.text = loaded.serverUrl;
    });

    if (!loaded.firstRunAccepted && mounted) {
      await _showFirstRunNotice(loaded);
    }

    unawaited(_checkUpdatesSilently());
  }

  Future<void> _checkUpdatesSilently() async {
    final res = await AppUpdateService.checkForUpdate();
    if (!mounted) return;
    if (res.hasUpdate) {
      setState(() => _updateResult = res);
    }
  }

  Future<void> _installUpdate() async {
    final res = _updateResult;
    if (res == null || _downloadingUpdate) return;
    setState(() {
      _downloadingUpdate = true;
      _downloadProgress = null;
    });
    final err = await AppUpdateService.installUpdate(
      res,
      onProgress: (p) {
        if (mounted) setState(() => _downloadProgress = p);
      },
    );
    if (!mounted) return;
    setState(() => _downloadingUpdate = false);
    if (err != null) {
      setState(() => _error = err);
    }
  }

  Future<void> _showFirstRunNotice(UserSettings current) async {
    final cs = Theme.of(context).colorScheme;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            SwBrandLogo(size: 32),
            SizedBox(width: 12),
            Expanded(
              child: Text(
                'Welcome to SyncWatch',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Watch movies, local files, and links together in real-time sync with voice and chat.',
              style: TextStyle(color: SwColors.textSecondary, height: 1.45),
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: SwColors.surface,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: cs.primary.withAlpha(70)),
              ),
              child: const Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.shield_outlined, size: 18, color: SwColors.success),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'SyncWatch servers never store, proxy, or catalog media. '
                      'You are responsible for the content you share and watch.',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: SwColors.textPrimary,
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          FilledButton(
            onPressed: () async {
              final updated = current.copyWith(firstRunAccepted: true);
              await UserIdentityStore.save(updated);
              if (mounted) setState(() => _settings = updated);
              if (ctx.mounted) Navigator.of(ctx).pop();
            },
            child: const Text('Get Started'),
          ),
        ],
      ),
    );
  }

  Future<void> _persistIdentity() async {
    final cur = _settings ??
        const UserSettings(
          displayName: 'Viewer',
          avatarColor: '#F59E0B',
          serverUrl: 'http://127.0.0.1:3000',
        );
    final updated = cur.copyWith(
      displayName:
          _nameCtrl.text.trim().isEmpty ? 'Viewer' : _nameCtrl.text.trim(),
      serverUrl: _serverCtrl.text.trim().isEmpty
          ? 'http://127.0.0.1:3000'
          : _serverCtrl.text.trim(),
    );
    await UserIdentityStore.save(updated);
    if (mounted) setState(() => _settings = updated);
  }

  Future<void> _openProfileAndServerDialog() async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) {
          final curColor = _settings?.avatarColor ?? '#F59E0B';
          return AlertDialog(
            title: const Text('Profile & Server'),
            content: SizedBox(
              width: 420,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: _nameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Display Name',
                      hintText: 'How friends see you',
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    'Avatar Color',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: SwColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final hex in UserIdentityStore.avatarPalette)
                        GestureDetector(
                          onTap: () async {
                            final cur = _settings;
                            if (cur == null) return;
                            final next = cur.copyWith(avatarColor: hex);
                            await UserIdentityStore.save(next);
                            if (mounted) setState(() => _settings = next);
                            setDlgState(() {});
                          },
                          child: Container(
                            width: 26,
                            height: 26,
                            decoration: BoxDecoration(
                              color: parseHexColor(hex),
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: curColor == hex
                                    ? Colors.white
                                    : Colors.transparent,
                                width: 2.2,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _serverCtrl,
                          onChanged: (_) => setState(() {}),
                          decoration: const InputDecoration(
                            labelText: 'Server URL',
                            hintText: 'https://your-server.onrender.com',
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton(
                        onPressed: _pingingServer
                            ? null
                            : () async {
                                setDlgState(() {
                                  _pingingServer = true;
                                  _serverReachable = null;
                                });
                                await _persistIdentity();
                                final client = RoomClient(
                                  serverBaseUrl: _serverCtrl.text.trim(),
                                );
                                try {
                                  await client.lookupRoom('PING00');
                                  if (mounted) {
                                    setState(() => _serverReachable = true);
                                  }
                                } on Exception {
                                  if (mounted) {
                                    setState(() => _serverReachable = false);
                                  }
                                } finally {
                                  await client.dispose();
                                  if (mounted) {
                                    setState(() => _pingingServer = false);
                                  }
                                  if (ctx.mounted) setDlgState(() {});
                                }
                              },
                        child: Text(_pingingServer ? '...' : 'Test'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: [
                      ActionChip(
                        label: const Text('Localhost (:3000)'),
                        onPressed: () {
                          _serverCtrl.text = 'http://127.0.0.1:3000';
                          setDlgState(() {});
                          setState(() {});
                        },
                      ),
                      if (_serverReachable == true)
                        const Chip(
                          avatar: Icon(
                            Icons.check_circle,
                            size: 15,
                            color: SwColors.success,
                          ),
                          label: Text('Online'),
                        ),
                      if (_serverReachable == false)
                        const Chip(
                          avatar: Icon(
                            Icons.warning_amber_rounded,
                            size: 15,
                            color: SwColors.warning,
                          ),
                          label: Text('Unreachable'),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            actions: [
              FilledButton(
                onPressed: () async {
                  await _persistIdentity();
                  if (ctx.mounted) Navigator.of(ctx).pop();
                },
                child: const Text('Save'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _createRoom() async {
    setState(() {
      _busy = true;
      _error = null;
    });

    await _persistIdentity();
    final client = RoomClient(serverBaseUrl: _serverCtrl.text.trim());
    try {
      final pw = _createPasswordCtrl.text;
      final created = await client.createRoom(
        password: pw.isEmpty ? null : pw,
        maxMembers: _maxMembers,
        controlMode: _controlMode,
        waitForEveryone: _waitForEveryone,
      );
      if (!mounted) return;
      context.go(
        '/room/${created.code}',
        extra: <String, dynamic>{
          'password': pw,
          'serverUrl': _serverCtrl.text.trim(),
        },
      );
    } on Exception catch (e) {
      setState(() => _error = 'Could not create room: $e');
    } finally {
      await client.dispose();
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _joinRoom() async {
    final code = _joinCodeCtrl.text.trim().toUpperCase();
    if (code.length < 4) {
      setState(() => _error = 'Enter a valid room code.');
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
    });

    await _persistIdentity();
    final client = RoomClient(serverBaseUrl: _serverCtrl.text.trim());
    try {
      final info = await client.lookupRoom(code);
      if (!info.exists) {
        setState(() => _error = 'Room "$code" was not found or has expired.');
        return;
      }
      if (!mounted) return;
      context.go(
        '/room/${info.code}',
        extra: <String, dynamic>{
          'password': _joinPasswordCtrl.text,
          'serverUrl': _serverCtrl.text.trim(),
        },
      );
    } on Exception catch (e) {
      setState(() => _error = 'Could not join room: $e');
    } finally {
      await client.dispose();
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openSettings() async {
    final cur = _settings ?? await UserIdentityStore.load();
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => SettingsSheet(
        initialSettings: cur,
        onSettingsChanged: (next) {
          if (mounted) {
            setState(() {
              _settings = next;
              _nameCtrl.text = next.displayName;
              _serverCtrl.text = next.serverUrl;
            });
          }
        },
      ),
    );
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _serverCtrl.dispose();
    _joinCodeCtrl.dispose();
    _joinPasswordCtrl.dispose();
    _createPasswordCtrl.dispose();
    super.dispose();
  }

  String _shortServerHost(String url) {
    final parsed = Uri.tryParse(url.trim());
    if (parsed == null || parsed.host.isEmpty) return url.trim();
    return parsed.hasPort ? '${parsed.host}:${parsed.port}' : parsed.host;
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final avatarHex = _settings?.avatarColor ?? '#F59E0B';
    final avatarColor = parseHexColor(avatarHex, cs.primary);
    final displayName = _nameCtrl.text.trim().isEmpty
        ? (_settings?.displayName ?? 'Viewer')
        : _nameCtrl.text.trim();
    final hostLabel = _shortServerHost(_serverCtrl.text);

    return Scaffold(
      backgroundColor: SwColors.canvas,
      body: SafeArea(
        child: Column(
          children: [
            // Sleek Studio Header Bar
            Container(
              height: 60,
              padding: const EdgeInsets.symmetric(horizontal: 20),
              decoration: const BoxDecoration(
                color: SwColors.bar,
                border: Border(bottom: BorderSide(color: SwColors.border)),
              ),
              child: Row(
                children: [
                  const SwBrandLogo(size: 30),
                  const SizedBox(width: 10),
                  const Text(
                    'SyncWatch',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.3,
                      color: SwColors.textPrimary,
                    ),
                  ),
                  const Spacer(),
                  // Profile & Server button
                  InkWell(
                    key: const Key('home_profile_button'),
                    borderRadius: BorderRadius.circular(999),
                    onTap: _openProfileAndServerDialog,
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(6, 5, 12, 5),
                      decoration: BoxDecoration(
                        color: SwColors.surfaceElevated,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: SwColors.border),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          CircleAvatar(
                            radius: 13,
                            backgroundColor: avatarColor,
                            child: Text(
                              displayName.isNotEmpty
                                  ? displayName[0].toUpperCase()
                                  : '?',
                              style: const TextStyle(
                                color: Colors.black,
                                fontWeight: FontWeight.w700,
                                fontSize: 12,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            displayName,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: SwColors.textPrimary,
                            ),
                          ),
                          if (hostLabel.isNotEmpty) ...[
                            const SizedBox(width: 6),
                            Container(
                              width: 4,
                              height: 4,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: _serverReachable == false
                                    ? SwColors.danger
                                    : SwColors.success,
                              ),
                            ),
                            const SizedBox(width: 6),
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 160),
                              child: Text(
                                hostLabel,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  color: SwColors.textMuted,
                                ),
                              ),
                            ),
                          ],
                          const SizedBox(width: 4),
                          const Icon(
                            Icons.keyboard_arrow_down_rounded,
                            size: 16,
                            color: SwColors.textSecondary,
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ConstrainedBox(
                    constraints:
                        const BoxConstraints(minWidth: 48, minHeight: 48),
                    child: IconButton(
                      key: const Key('home_settings_button'),
                      tooltip: 'Settings & Theme',
                      icon: const Icon(Icons.settings_outlined),
                      onPressed: _openSettings,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1020),
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 28,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (_updateResult != null &&
                            _updateResult!.hasUpdate &&
                            !_updateDismissed)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 18),
                            child: _buildUpdateBanner(cs),
                          ),
                        LayoutBuilder(
                      builder: (context, constraints) {
                        final isWide = constraints.maxWidth >= 760;

                        final partyColumn = Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const SwEntrance(
                              delayMs: 0,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Watch together,\nframe by frame.',
                                    style: TextStyle(
                                      fontSize: 32,
                                      height: 1.12,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: -0.8,
                                      color: SwColors.textPrimary,
                                    ),
                                  ),
                                  SizedBox(height: 8),
                                  Text(
                                    'No uploads or accounts. Stream your file directly, sync local copies, or paste a link.',
                                    style: TextStyle(
                                      fontSize: 14,
                                      color: SwColors.textSecondary,
                                      height: 1.4,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (_error != null) ...[
                              const SizedBox(height: 14),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 10,
                                ),
                                decoration: BoxDecoration(
                                  color: SwColors.danger.withAlpha(24),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: SwColors.danger.withAlpha(110),
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    const Icon(
                                      Icons.error_outline_rounded,
                                      size: 18,
                                      color: SwColors.danger,
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        _error!,
                                        style: const TextStyle(fontSize: 13),
                                      ),
                                    ),
                                    IconButton(
                                      icon: const Icon(Icons.close, size: 16),
                                      onPressed: () =>
                                          setState(() => _error = null),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                            const SizedBox(height: 22),
                            // Quick Join Bar
                            SwEntrance(
                              delayMs: 50,
                              child: _buildJoinPanel(),
                            ),
                            const SizedBox(height: 14),
                            // Host New Party Card
                            SwEntrance(
                              delayMs: 100,
                              child: _buildHostPanel(cs),
                            ),
                          ],
                        );

                        final railColumn = Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            SwEntrance(
                              delayMs: 140,
                              child: _buildSoloPlayerCard(cs),
                            ),
                            const SizedBox(height: 14),
                            SwEntrance(
                              delayMs: 180,
                              child: _buildHowItWorksCard(cs),
                            ),
                          ],
                        );

                        if (isWide) {
                          return Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(flex: 6, child: partyColumn),
                              const SizedBox(width: 22),
                              Expanded(flex: 4, child: railColumn),
                            ],
                          );
                        }
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            partyColumn,
                            const SizedBox(height: 18),
                            railColumn,
                          ],
                        );
                      },
                    ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildUpdateBanner(ColorScheme cs) {
    final upd = _updateResult!;
    return SwSurfaceCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      borderColor: cs.primary.withAlpha(110),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.system_update_rounded, color: cs.primary, size: 22),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'SyncWatch v${upd.latestVersion ?? ''} is available',
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                        color: SwColors.textPrimary,
                      ),
                    ),
                    if (upd.releaseNotes != null &&
                        upd.releaseNotes!.isNotEmpty)
                      Text(
                        upd.releaseNotes!.split('\n').first,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          color: SwColors.textSecondary,
                        ),
                      ),
                  ],
                ),
              ),
              if (!_downloadingUpdate)
                TextButton(
                  onPressed: () => setState(() => _updateDismissed = true),
                  child: const Text('Later'),
                ),
              const SizedBox(width: 6),
              FilledButton(
                onPressed: _downloadingUpdate ? null : _installUpdate,
                child: Text(
                  _downloadingUpdate ? 'Downloading...' : 'Update Now',
                ),
              ),
            ],
          ),
          if (_downloadingUpdate) ...[
            const SizedBox(height: 10),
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
    );
  }

  Widget _buildJoinPanel() {
    return SwSurfaceCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Join a Room',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: SwColors.textPrimary,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _joinCodeCtrl,
                  textCapitalization: TextCapitalization.characters,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 3,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                  decoration: const InputDecoration(
                    hintText: 'Enter room code (e.g. PX2YQJ)',
                    prefixIcon: Icon(Icons.tag_rounded, size: 18),
                  ),
                  onSubmitted: (_) => _busy ? null : _joinRoom(),
                ),
              ),
              const SizedBox(width: 10),
              FilledButton(
                onPressed: _busy ? null : _joinRoom,
                child: Text(_busy ? 'Joining...' : 'Join'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              TextButton.icon(
                onPressed: () =>
                    setState(() => _showJoinPassword = !_showJoinPassword),
                icon: Icon(
                  _showJoinPassword
                      ? Icons.lock_open_rounded
                      : Icons.lock_outline_rounded,
                  size: 15,
                ),
                label: Text(
                  _showJoinPassword ? 'Hide password' : 'Has password?',
                  style: const TextStyle(fontSize: 12.5),
                ),
              ),
            ],
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 180),
            child: !_showJoinPassword
                ? const SizedBox.shrink()
                : Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: TextField(
                      controller: _joinPasswordCtrl,
                      obscureText: true,
                      decoration: const InputDecoration(
                        labelText: 'Room Password',
                        prefixIcon: Icon(Icons.key_rounded, size: 17),
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildHostPanel(ColorScheme cs) {
    return SwSurfaceCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Host a Watch Party',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: SwColors.textPrimary,
                      ),
                    ),
                    SizedBox(height: 2),
                    Text(
                      'Instant room code • No account needed',
                      style: TextStyle(
                        fontSize: 12,
                        color: SwColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              OutlinedButton.icon(
                onPressed: () =>
                    setState(() => _showCreateAdvanced = !_showCreateAdvanced),
                icon: Icon(
                  _showCreateAdvanced
                      ? Icons.expand_less_rounded
                      : Icons.tune_rounded,
                  size: 16,
                ),
                label: const Text('Options'),
              ),
            ],
          ),
          const SizedBox(height: 14),
          SegmentedButton<ControlMode>(
            segments: const [
              ButtonSegment(
                value: ControlMode.everyone,
                icon: Icon(Icons.groups_rounded, size: 16),
                label: Text('Everyone Controls'),
              ),
              ButtonSegment(
                value: ControlMode.hostOnly,
                icon: Icon(Icons.shield_outlined, size: 16),
                label: Text('Host Only'),
              ),
            ],
            selected: {_controlMode},
            onSelectionChanged: (s) => setState(() => _controlMode = s.first),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 180),
            child: !_showCreateAdvanced
                ? const SizedBox.shrink()
                : Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          dense: true,
                          title: const Text('Wait if someone buffers'),
                          subtitle: const Text(
                            'Auto-pause if a viewer lags over 1s',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: SwColors.textMuted,
                            ),
                          ),
                          value: _waitForEveryone,
                          onChanged: (v) =>
                              setState(() => _waitForEveryone = v),
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            const Text(
                              'Max viewers',
                              style: TextStyle(
                                fontSize: 12.5,
                                color: SwColors.textSecondary,
                              ),
                            ),
                            const Spacer(),
                            for (final n in const [4, 8, 12, 16])
                              Padding(
                                padding: const EdgeInsets.only(left: 6),
                                child: ChoiceChip(
                                  label: Text('$n'),
                                  selected: _maxMembers == n,
                                  onSelected: (_) =>
                                      setState(() => _maxMembers = n),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: _createPasswordCtrl,
                          obscureText: true,
                          decoration: const InputDecoration(
                            labelText: 'Optional Room Password',
                            prefixIcon: Icon(Icons.lock_outline, size: 17),
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: _busy ? null : _createRoom,
            icon: const Icon(Icons.add_rounded),
            label: const Text('Create & Enter Room'),
          ),
        ],
      ),
    );
  }

  Widget _buildSoloPlayerCard(ColorScheme cs) {
    return SwSurfaceCard(
      padding: const EdgeInsets.all(18),
      onTap: () => context.push('/player-spike'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(9),
                decoration: BoxDecoration(
                  color: cs.primary.withAlpha(28),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  Icons.play_circle_outline_rounded,
                  color: cs.primary,
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Solo Player',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: SwColors.textPrimary,
                      ),
                    ),
                    Text(
                      'Local MKV, 4K HDR & external subtitles',
                      style: TextStyle(
                        fontSize: 12,
                        color: SwColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(
                Icons.arrow_forward_rounded,
                size: 18,
                color: SwColors.textSecondary,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildHowItWorksCard(ColorScheme cs) {
    return SwSurfaceCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'WAYS TO WATCH',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.1,
              color: SwColors.textMuted,
            ),
          ),
          const SizedBox(height: 14),
          _HowRow(
            numLabel: '1',
            title: 'Stream Your File',
            desc: 'Send bytes directly peer-to-peer from your device.',
            accent: cs.primary,
          ),
          const SizedBox(height: 12),
          const _HowRow(
            numLabel: '2',
            title: 'Sync Local Copies',
            desc: 'Everyone already owns the file? Zero streaming bandwidth.',
            accent: SwColors.success,
          ),
          const SizedBox(height: 12),
          const _HowRow(
            numLabel: '3',
            title: 'Watch a Link or YouTube',
            desc: 'Paste a direct MP4/HLS link or YouTube URL.',
            accent: SwColors.textSecondary,
          ),
        ],
      ),
    );
  }
}

class _HowRow extends StatelessWidget {
  const _HowRow({
    required this.numLabel,
    required this.title,
    required this.desc,
    required this.accent,
  });

  final String numLabel;
  final String title;
  final String desc;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 24,
          height: 24,
          decoration: BoxDecoration(
            color: accent.withAlpha(28),
            borderRadius: BorderRadius.circular(7),
          ),
          alignment: Alignment.center,
          child: Text(
            numLabel,
            style: TextStyle(
              color: accent,
              fontWeight: FontWeight.w700,
              fontSize: 12,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: SwColors.textPrimary,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                desc,
                style: const TextStyle(
                  fontSize: 12,
                  color: SwColors.textSecondary,
                  height: 1.35,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
