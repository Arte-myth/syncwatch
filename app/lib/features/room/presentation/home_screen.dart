import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/protocol/protocol_models.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/sw_widgets.dart';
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
  bool _showServerEditor = false;
  bool _showJoinPassword = false;
  bool _showCreateOptions = false;
  bool? _serverReachable;
  bool _pingingServer = false;
  String? _error;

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
  }

  Future<void> _showFirstRunNotice(UserSettings current) async {
    final cs = Theme.of(context).colorScheme;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            SwBrandLogo(size: 36),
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
              'Watch movies, shows, and links together in real-time sync with voice and chat.',
              style: TextStyle(color: SwColors.textSecondary, height: 1.4),
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: cs.primary.withAlpha(20),
                borderRadius: BorderRadius.circular(12),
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
                        height: 1.35,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          FilledButton.icon(
            onPressed: () async {
              final updated = current.copyWith(firstRunAccepted: true);
              await UserIdentityStore.save(updated);
              if (mounted) setState(() => _settings = updated);
              if (ctx.mounted) Navigator.of(ctx).pop();
            },
            icon: const Icon(Icons.check_rounded),
            label: const Text('Get Started'),
          ),
        ],
      ),
    );
  }

  Future<void> _persistIdentity() async {
    final cur = _settings ??
        const UserSettings(
          displayName: 'Viewer',
          avatarColor: '#7C6BFF',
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

  Future<void> _updateAvatarColor(String hex) async {
    final cur = _settings;
    if (cur == null) return;
    final next = cur.copyWith(avatarColor: hex);
    await UserIdentityStore.save(next);
    if (mounted) setState(() => _settings = next);
  }

  Future<void> _testServerConnection() async {
    setState(() {
      _pingingServer = true;
      _serverReachable = null;
    });
    await _persistIdentity();
    final client = RoomClient(serverBaseUrl: _serverCtrl.text.trim());
    try {
      await client.lookupRoom('PING00');
      if (mounted) setState(() => _serverReachable = true);
    } on Exception {
      if (mounted) setState(() => _serverReachable = false);
    } finally {
      await client.dispose();
      if (mounted) setState(() => _pingingServer = false);
    }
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
      setState(() => _error = 'Enter a valid 6-character room code.');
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
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SettingsSheet(
        initialSettings: cur,
        onSettingsChanged: (next) {
          if (mounted) setState(() => _settings = next);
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
    final preset = AppTheme.themeNotifier.value;
    final avatarHex = _settings?.avatarColor ?? '#7C6BFF';
    final avatarColor = parseHexColor(avatarHex, cs.primary);
    final displayName = _nameCtrl.text.trim().isEmpty
        ? (_settings?.displayName ?? 'Viewer')
        : _nameCtrl.text.trim();

    return Scaffold(
      body: Stack(
        children: [
          // Atmospheric aurora background glow
          Positioned(
            top: -140,
            left: -80,
            child: IgnorePointer(
              child: Container(
                width: 420,
                height: 420,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      preset.primary.withAlpha(42),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            bottom: -160,
            right: -100,
            child: IgnorePointer(
              child: Container(
                width: 440,
                height: 440,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      preset.secondary.withAlpha(28),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
          ),
          SafeArea(
            child: Column(
              children: [
                // Custom top bar
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 16, 8),
                  child: Row(
                    children: [
                      const SwBrandLogo(size: 36),
                      const SizedBox(width: 12),
                      const Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'SyncWatch',
                            style: TextStyle(
                              fontSize: 19,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.4,
                              color: SwColors.textPrimary,
                            ),
                          ),
                          Text(
                            'Watch together in real-time sync',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: SwColors.textMuted,
                            ),
                          ),
                        ],
                      ),
                      const Spacer(),
                      FilledButton.tonalIcon(
                        onPressed: () => context.push('/player-spike'),
                        icon: const Icon(Icons.play_circle_outline, size: 18),
                        label: const Text('Solo Player'),
                      ),
                      const SizedBox(width: 6),
                      ConstrainedBox(
                        constraints:
                            const BoxConstraints(minWidth: 48, minHeight: 48),
                        child: IconButton(
                          key: const Key('home_settings_button'),
                          tooltip: 'Settings & Theme',
                          icon: const Icon(Icons.tune_rounded),
                          onPressed: _openSettings,
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 920),
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // Profile & Server quick card
                            SwEntrance(
                              delayMs: 0,
                              child: _buildProfileBar(
                                cs,
                                avatarColor,
                                avatarHex,
                                displayName,
                              ),
                            ),
                            AnimatedSize(
                              duration: const Duration(milliseconds: 220),
                              curve: Curves.easeOutCubic,
                              child: _error == null
                                  ? const SizedBox.shrink()
                                  : Padding(
                                      padding: const EdgeInsets.only(top: 14),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 14,
                                          vertical: 12,
                                        ),
                                        decoration: BoxDecoration(
                                          color: SwColors.danger.withAlpha(32),
                                          borderRadius:
                                              BorderRadius.circular(14),
                                          border: Border.all(
                                            color:
                                                SwColors.danger.withAlpha(110),
                                          ),
                                        ),
                                        child: Row(
                                          children: [
                                            const Icon(
                                              Icons.error_outline_rounded,
                                              color: SwColors.danger,
                                              size: 20,
                                            ),
                                            const SizedBox(width: 10),
                                            Expanded(
                                              child: Text(
                                                _error!,
                                                style: const TextStyle(
                                                  color: SwColors.textPrimary,
                                                  fontSize: 13,
                                                ),
                                              ),
                                            ),
                                            IconButton(
                                              icon: const Icon(
                                                Icons.close,
                                                size: 18,
                                              ),
                                              onPressed: () =>
                                                  setState(() => _error = null),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                            ),
                            const SizedBox(height: 18),
                            // Main Join / Create cards side-by-side on desktop
                            LayoutBuilder(
                              builder: (context, constraints) {
                                final isWide = constraints.maxWidth >= 680;
                                final joinCard = SwEntrance(
                                  delayMs: 60,
                                  child: _buildJoinCard(cs),
                                );
                                final createCard = SwEntrance(
                                  delayMs: 120,
                                  child: _buildCreateCard(cs),
                                );

                                if (isWide) {
                                  return Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Expanded(child: joinCard),
                                      const SizedBox(width: 16),
                                      Expanded(child: createCard),
                                    ],
                                  );
                                }
                                return Column(
                                  children: [
                                    joinCard,
                                    const SizedBox(height: 16),
                                    createCard,
                                  ],
                                );
                              },
                            ),
                            const SizedBox(height: 20),
                            // Clear 3-mode guide strip
                            SwEntrance(
                              delayMs: 180,
                              child: _buildModesExplainer(cs),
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
        ],
      ),
    );
  }

  Widget _buildProfileBar(
    ColorScheme cs,
    Color avatarColor,
    String avatarHex,
    String displayName,
  ) {
    final hostLabel = _shortServerHost(_serverCtrl.text);
    return SwSurfaceCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 21,
                backgroundColor: avatarColor,
                child: Text(
                  displayName.isNotEmpty ? displayName[0].toUpperCase() : '?',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                    fontSize: 16,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: TextField(
                  controller: _nameCtrl,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    labelText: 'Your Display Name',
                    hintText: 'How friends see you in the room',
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              SwGlassPill(
                onTap: () =>
                    setState(() => _showServerEditor = !_showServerEditor),
                borderColor: _serverReachable == true
                    ? SwColors.success.withAlpha(120)
                    : _serverReachable == false
                        ? SwColors.danger.withAlpha(120)
                        : SwColors.borderStrong,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SwPulseDot(
                      size: 7,
                      pulse: _serverReachable == true,
                      color: _serverReachable == false
                          ? SwColors.danger
                          : _serverReachable == true
                              ? SwColors.success
                              : cs.primary,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      hostLabel.isEmpty ? 'Set Server' : hostLabel,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: SwColors.textPrimary,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      _showServerEditor
                          ? Icons.expand_less_rounded
                          : Icons.edit_outlined,
                      size: 15,
                      color: SwColors.textSecondary,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          // Avatar color picker strip
          Row(
            children: [
              const Text(
                'Avatar Color',
                style: TextStyle(
                  fontSize: 12,
                  color: SwColors.textSecondary,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    for (final hex in UserIdentityStore.avatarPalette)
                      GestureDetector(
                        onTap: () => _updateAvatarColor(hex),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 180),
                          width: 22,
                          height: 22,
                          decoration: BoxDecoration(
                            color: parseHexColor(hex),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: avatarHex == hex
                                  ? Colors.white
                                  : Colors.transparent,
                              width: 2.2,
                            ),
                            boxShadow: avatarHex == hex
                                ? [
                                    BoxShadow(
                                      color: parseHexColor(hex).withAlpha(140),
                                      blurRadius: 8,
                                    ),
                                  ]
                                : null,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          // Collapsible server editor
          AnimatedSize(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            child: !_showServerEditor
                ? const SizedBox.shrink()
                : Padding(
                    padding: const EdgeInsets.only(top: 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Divider(height: 1),
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _serverCtrl,
                                onChanged: (_) => setState(() {}),
                                decoration: const InputDecoration(
                                  labelText: 'SyncWatch Server URL',
                                  hintText: 'https://your-server.onrender.com',
                                  prefixIcon: Icon(Icons.dns_outlined, size: 18),
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            FilledButton.tonal(
                              onPressed:
                                  _pingingServer ? null : _testServerConnection,
                              child: _pingingServer
                                  ? const SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Text('Test'),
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
                                _persistIdentity();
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
                                label: Text('Server online'),
                              ),
                            if (_serverReachable == false)
                              const Chip(
                                avatar: Icon(
                                  Icons.warning_amber_rounded,
                                  size: 15,
                                  color: SwColors.warning,
                                ),
                                label: Text('Unreachable (or waking up)'),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildJoinCard(ColorScheme cs) {
    return SwSurfaceCard(
      glowColor: cs.primary.withAlpha(38),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SwSectionHeader(
            icon: Icons.login_rounded,
            title: 'Join a Watch Party',
            subtitle: 'Enter the 6-character code shared by your host.',
            accent: cs.primary,
          ),
          const SizedBox(height: 18),
          TextField(
            controller: _joinCodeCtrl,
            textCapitalization: TextCapitalization.characters,
            style: const TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              letterSpacing: 4,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
            decoration: const InputDecoration(
              labelText: 'Room Code',
              hintText: 'ABC234',
              prefixIcon: Icon(Icons.tag_rounded),
            ),
            onSubmitted: (_) => _busy ? null : _joinRoom(),
          ),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () =>
                  setState(() => _showJoinPassword = !_showJoinPassword),
              icon: Icon(
                _showJoinPassword
                    ? Icons.lock_open_rounded
                    : Icons.lock_outline_rounded,
                size: 16,
              ),
              label: Text(
                _showJoinPassword
                    ? 'Hide room password'
                    : 'Room has a password?',
                style: const TextStyle(fontSize: 12.5),
              ),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 180),
            child: !_showJoinPassword
                ? const SizedBox.shrink()
                : Padding(
                    padding: const EdgeInsets.only(top: 6, bottom: 4),
                    child: TextField(
                      controller: _joinPasswordCtrl,
                      obscureText: true,
                      decoration: const InputDecoration(
                        labelText: 'Room Password',
                        prefixIcon: Icon(Icons.key_rounded, size: 18),
                      ),
                    ),
                  ),
          ),
          const SizedBox(height: 14),
          FilledButton.icon(
            onPressed: _busy ? null : _joinRoom,
            icon: _busy
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.arrow_forward_rounded),
            label: Text(_busy ? 'Connecting...' : 'Join Room'),
          ),
        ],
      ),
    );
  }

  Widget _buildCreateCard(ColorScheme cs) {
    return SwSurfaceCard(
      accentBorder: cs.primary.withAlpha(80),
      glowColor: cs.secondary.withAlpha(32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SwSectionHeader(
            icon: Icons.live_tv_rounded,
            title: 'Host a New Room',
            subtitle:
                'Start an instant room and invite up to $_maxMembers friends.',
            accent: cs.secondary,
          ),
          const SizedBox(height: 16),
          // Friendly plain-English control permission selector
          const Text(
            'Who can pause & seek?',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: SwColors.textSecondary,
            ),
          ),
          const SizedBox(height: 8),
          SegmentedButton<ControlMode>(
            segments: const [
              ButtonSegment(
                value: ControlMode.everyone,
                icon: Icon(Icons.groups_rounded, size: 17),
                label: Text('Everyone'),
              ),
              ButtonSegment(
                value: ControlMode.hostOnly,
                icon: Icon(Icons.shield_outlined, size: 17),
                label: Text('Host Only'),
              ),
            ],
            selected: {_controlMode},
            onSelectionChanged: (s) => setState(() => _controlMode = s.first),
          ),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () =>
                  setState(() => _showCreateOptions = !_showCreateOptions),
              icon: Icon(
                _showCreateOptions
                    ? Icons.expand_less_rounded
                    : Icons.tune_rounded,
                size: 16,
              ),
              label: Text(
                _showCreateOptions
                    ? 'Hide room options'
                    : 'More options (Password, Buffering, Max $_maxMembers)',
                style: const TextStyle(fontSize: 12.5),
              ),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
            child: !_showCreateOptions
                ? const SizedBox.shrink()
                : Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          dense: true,
                          title: const Text(
                            'Wait if anyone buffers',
                            style: TextStyle(fontSize: 13.5),
                          ),
                          subtitle: const Text(
                            'Auto-pause so nobody misses scenes',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: SwColors.textMuted,
                            ),
                          ),
                          value: _waitForEveryone,
                          onChanged: (v) =>
                              setState(() => _waitForEveryone = v),
                        ),
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            const Text(
                              'Room limit',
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
                            hintText: 'Leave blank for open invite link',
                            prefixIcon: Icon(Icons.lock_outline, size: 18),
                            isDense: true,
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
          const SizedBox(height: 14),
          FilledButton.icon(
            onPressed: _busy ? null : _createRoom,
            style: FilledButton.styleFrom(
              backgroundColor: cs.primary,
              foregroundColor: Colors.white,
            ),
            icon: const Icon(Icons.add_circle_outline_rounded),
            label: const Text('Create & Enter Room'),
          ),
        ],
      ),
    );
  }

  Widget _buildModesExplainer(ColorScheme cs) {
    return SwSurfaceCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '3 WAYS TO WATCH TOGETHER',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.2,
              color: SwColors.textMuted,
            ),
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) {
              final isWide = constraints.maxWidth >= 600;
              final items = [
                _ModeMiniTile(
                  icon: Icons.bolt_rounded,
                  color: cs.primary,
                  title: 'Share Your File',
                  desc: 'Stream directly from your device via P2P — no upload.',
                ),
                _ModeMiniTile(
                  icon: Icons.folder_copy_outlined,
                  color: cs.secondary,
                  title: 'Local File Match',
                  desc: 'Everyone already owns the video? Instant zero-data sync.',
                ),
                const _ModeMiniTile(
                  icon: Icons.link_rounded,
                  color: SwColors.warning,
                  title: 'Link or YouTube',
                  desc: 'Paste any direct video link, HLS stream, or YouTube URL.',
                ),
              ];

              if (isWide) {
                return Row(
                  children: [
                    for (var i = 0; i < items.length; i++) ...[
                      Expanded(child: items[i]),
                      if (i < items.length - 1) const SizedBox(width: 12),
                    ],
                  ],
                );
              }
              return Column(
                children: [
                  for (var i = 0; i < items.length; i++) ...[
                    items[i],
                    if (i < items.length - 1) const SizedBox(height: 10),
                  ],
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _ModeMiniTile extends StatelessWidget {
  const _ModeMiniTile({
    required this.icon,
    required this.color,
    required this.title,
    required this.desc,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String desc;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: SwColors.canvas.withAlpha(140),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: SwColors.border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(7),
            decoration: BoxDecoration(
              color: color.withAlpha(30),
              borderRadius: BorderRadius.circular(9),
            ),
            child: Icon(icon, size: 17, color: color),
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
                const SizedBox(height: 3),
                Text(
                  desc,
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: SwColors.textSecondary,
                    height: 1.3,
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
