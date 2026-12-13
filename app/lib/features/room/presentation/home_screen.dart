import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/protocol/protocol_models.dart';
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
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Text('Welcome to SyncWatch'),
        content: const Text(
          'SyncWatch is a peer-synchronized watch-party player. '
          'SyncWatch servers never store, proxy, or catalog media.\n\n'
          'You are responsible for the content you share and watch.',
        ),
        actions: [
          FilledButton(
            onPressed: () async {
              final updated = current.copyWith(firstRunAccepted: true);
              await UserIdentityStore.save(updated);
              if (mounted) setState(() => _settings = updated);
              if (ctx.mounted) Navigator.of(ctx).pop();
            },
            child: const Text('I Understand'),
          ),
        ],
      ),
    );
  }

  Future<void> _persistIdentity() async {
    final cur = _settings ??
        const UserSettings(
          displayName: 'Viewer',
          avatarColor: '#6C63FF',
          serverUrl: 'http://127.0.0.1:3000',
        );
    final updated = cur.copyWith(
      displayName: _nameCtrl.text.trim().isEmpty
          ? 'Viewer'
          : _nameCtrl.text.trim(),
      serverUrl: _serverCtrl.text.trim().isEmpty
          ? 'http://127.0.0.1:3000'
          : _serverCtrl.text.trim(),
    );
    await UserIdentityStore.save(updated);
    if (mounted) setState(() => _settings = updated);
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
      setState(() => _error = 'Create room failed: $e');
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
        setState(() => _error = 'Room "$code" not found or expired.');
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
      setState(() => _error = 'Join failed: $e');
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('SyncWatch'),
        actions: [
          TextButton.icon(
            onPressed: () => context.push('/player-spike'),
            icon: const Icon(Icons.play_circle_outline),
            label: const Text('Solo Player'),
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            child: IconButton(
              key: const Key('home_settings_button'),
              tooltip: 'Settings',
              icon: const Icon(Icons.settings_outlined),
              onPressed: _openSettings,
            ),
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_error != null)
                  Container(
                    margin: const EdgeInsets.only(bottom: 16),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.red.shade900.withAlpha(180),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(_error!),
                  ),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Profile & Server',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _nameCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Display Name',
                            border: OutlineInputBorder(),
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _serverCtrl,
                          decoration: const InputDecoration(
                            labelText: 'SyncWatch Server URL',
                            hintText: 'http://127.0.0.1:3000',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Join Room',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _joinCodeCtrl,
                                textCapitalization:
                                    TextCapitalization.characters,
                                decoration: const InputDecoration(
                                  labelText: 'Room Code',
                                  hintText: 'ABC234',
                                  border: OutlineInputBorder(),
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: TextField(
                                controller: _joinPasswordCtrl,
                                obscureText: true,
                                decoration: const InputDecoration(
                                  labelText: 'Password (if required)',
                                  border: OutlineInputBorder(),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        FilledButton.icon(
                          onPressed: _busy ? null : _joinRoom,
                          icon: const Icon(Icons.login),
                          label: const Text('Join Room'),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Create Room',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _createPasswordCtrl,
                          obscureText: true,
                          decoration: const InputDecoration(
                            labelText: 'Optional Password',
                            border: OutlineInputBorder(),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 16,
                          runSpacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            DropdownButton<ControlMode>(
                              value: _controlMode,
                              onChanged: (v) {
                                if (v != null) setState(() => _controlMode = v);
                              },
                              items: const [
                                DropdownMenuItem(
                                  value: ControlMode.everyone,
                                  child: Text('Control: Everyone'),
                                ),
                                DropdownMenuItem(
                                  value: ControlMode.hostOnly,
                                  child: Text('Control: Host only'),
                                ),
                              ],
                            ),
                            DropdownButton<int>(
                              value: _maxMembers,
                              onChanged: (v) {
                                if (v != null) setState(() => _maxMembers = v);
                              },
                              items: const [4, 8, 12, 16]
                                  .map(
                                    (n) => DropdownMenuItem(
                                      value: n,
                                      child: Text('Max: $n'),
                                    ),
                                  )
                                  .toList(),
                            ),
                            FilterChip(
                              label: const Text('Wait for everyone'),
                              selected: _waitForEveryone,
                              onSelected: (v) =>
                                  setState(() => _waitForEveryone = v),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        FilledButton.icon(
                          onPressed: _busy ? null : _createRoom,
                          icon: const Icon(Icons.add_box_outlined),
                          label: const Text('Create & Enter Room'),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
