import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../../core/player/audio_focus_service.dart';
import '../../../core/player/pip_service.dart';
import '../../../core/player/player_provider.dart';
import '../../../core/player/player_ui_state.dart';
import '../../../core/player/resume_store.dart';
import '../../../core/player/window_state_service.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/sw_widgets.dart';
import '../widgets/syncwatch_video_surface.dart';

/// M1 full-featured local media player screen supporting Windows shortcuts,
/// Android gestures/PiP/wakelock/audio-focus, external subtitles, and per-file
/// local resume positions.
class SyncWatchPlayerScreen extends ConsumerStatefulWidget {
  const SyncWatchPlayerScreen({super.key});

  @override
  ConsumerState<SyncWatchPlayerScreen> createState() =>
      _SyncWatchPlayerScreenState();
}

class _SyncWatchPlayerScreenState extends ConsumerState<SyncWatchPlayerScreen>
    with WidgetsBindingObserver {
  static const Set<String> _subtitleExts = {
    'srt',
    'ass',
    'ssa',
    'vtt',
    'sub',
  };

  final FocusNode _focusNode = FocusNode();
  final GlobalKey<SyncWatchVideoSurfaceState> _surfaceKey =
      GlobalKey<SyncWatchVideoSurfaceState>();

  PlayerUiState _uiState = const PlayerUiState();
  String? _currentTitle;
  String? _currentFileKey;
  String? _errorMessage;
  Duration? _resumeCandidate;
  ResumeStore? _resumeStore;
  AudioFocusService? _audioFocus;
  Timer? _resumeSaveTimer;
  StreamSubscription<bool>? _playingSub;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initServices();
  }

  Future<void> _initServices() async {
    final prefs = await SharedPreferences.getInstance();
    _resumeStore = ResumeStore(prefs);

    final controller = ref.read(playerControllerProvider);
    _audioFocus = AudioFocusService(onPauseRequested: controller.pause);
    await _audioFocus?.initialize();

    _playingSub = controller.playingStream.listen((isPlaying) {
      if (isPlaying) {
        WakelockPlus.enable();
      } else {
        WakelockPlus.disable();
      }
    });

    _resumeSaveTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      final key = _currentFileKey;
      if (key != null && _resumeStore != null) {
        _resumeStore!.savePosition(
          key,
          controller.position,
          controller.duration,
        );
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      WindowStateService.saveBounds();
      final key = _currentFileKey;
      if (key != null && _resumeStore != null) {
        final c = ref.read(playerControllerProvider);
        _resumeStore!.savePosition(key, c.position, c.duration);
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _resumeSaveTimer?.cancel();
    _playingSub?.cancel();
    _audioFocus?.dispose();
    _focusNode.dispose();
    WakelockPlus.disable();
    WindowStateService.saveBounds();
    if (_uiState.isFullscreen) {
      _applySystemFullscreen(false);
    }
    super.dispose();
  }

  Future<void> _pickVideoFile() async {
    try {
      final picked = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: const [
          'mkv',
          'mp4',
          'avi',
          'mov',
          'webm',
          'ts',
          'flv',
          'wmv',
          'm4v',
          'mpg',
          'mpeg',
        ],
        dialogTitle: 'Open video file',
      );
      final path = picked?.path;
      if (path != null) {
        await _openPath(path);
      }
    } on Exception catch (e) {
      setState(() => _errorMessage = 'Could not open file picker: $e');
    }
  }

  Future<void> _openPath(String path) async {
    final ext = path.split('.').last.toLowerCase();
    final controller = ref.read(playerControllerProvider);

    if (_subtitleExts.contains(ext)) {
      await controller.loadExternalSubtitle(path);
      return;
    }

    if (!File(path).existsSync()) {
      setState(() => _errorMessage = 'File not found: $path');
      return;
    }

    setState(() {
      _errorMessage = null;
      _resumeCandidate = null;
    });

    try {
      final size = File(path).lengthSync();
      final key = '${path}_$size';
      final saved = _resumeStore?.loadPosition(key);

      await controller.open(Media(path));
      setState(() {
        _currentTitle = path.split(Platform.pathSeparator).last;
        _currentFileKey = key;
        _resumeCandidate = saved;
      });
    } on Exception catch (e) {
      setState(() => _errorMessage = 'Failed to open media: $e');
    }
  }

  Future<void> _handleDroppedFiles(List<String> paths) async {
    for (final p in paths) {
      final ext = p.split('.').last.toLowerCase();
      if (_subtitleExts.contains(ext)) {
        await ref.read(playerControllerProvider).loadExternalSubtitle(p);
      } else {
        await _openPath(p);
        break;
      }
    }
  }

  Future<void> _exitSoloPlayer() async {
    if (_uiState.isFullscreen) {
      _applySystemFullscreen(false);
    }
    final key = _currentFileKey;
    final c = ref.read(playerControllerProvider);
    if (key != null && _resumeStore != null) {
      await _resumeStore!.savePosition(key, c.position, c.duration);
    }
    await c.stop();
    if (!mounted) return;
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    } else {
      context.go('/');
    }
  }

  void _toggleFullscreen() {
    final next = !_uiState.isFullscreen;
    _applySystemFullscreen(next);
    setState(() => _uiState = _uiState.copyWith(isFullscreen: next));
  }

  void _applySystemFullscreen(bool fullscreen) {
    if (Platform.isWindows) {
      WindowStateService.setFullscreen(fullscreen);
    } else if (Platform.isAndroid) {
      if (fullscreen) {
        SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
        SystemChrome.setPreferredOrientations([
          DeviceOrientation.landscapeLeft,
          DeviceOrientation.landscapeRight,
        ]);
      } else {
        SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
        SystemChrome.setPreferredOrientations(DeviceOrientation.values);
      }
    }
  }

  Future<void> _enterPip() async {
    final c = ref.read(playerControllerProvider);
    await PipService.enterPip(
      width: c.width ?? 16,
      height: c.height ?? 9,
    );
  }

  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;

    final c = ref.read(playerControllerProvider);
    _surfaceKey.currentState?.showControlsAndRestartTimer();

    switch (event.logicalKey) {
      case LogicalKeyboardKey.space:
        c.playOrPause();
        return KeyEventResult.handled;
      case LogicalKeyboardKey.arrowLeft:
        final target = c.position - const Duration(seconds: 10);
        c.seek(target < Duration.zero ? Duration.zero : target);
        return KeyEventResult.handled;
      case LogicalKeyboardKey.arrowRight:
        c.seek(c.position + const Duration(seconds: 10));
        return KeyEventResult.handled;
      case LogicalKeyboardKey.arrowUp:
        c.setVolume((c.volume + 5).clamp(0.0, 200.0));
        return KeyEventResult.handled;
      case LogicalKeyboardKey.arrowDown:
        c.setVolume((c.volume - 5).clamp(0.0, 200.0));
        return KeyEventResult.handled;
      case LogicalKeyboardKey.keyF:
        _toggleFullscreen();
        return KeyEventResult.handled;
      case LogicalKeyboardKey.escape:
        if (_uiState.isFullscreen) {
          _toggleFullscreen();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      case LogicalKeyboardKey.keyM:
        if (_uiState.muted || c.volume <= 0) {
          c.setVolume(_uiState.lastNonZeroVolume);
          setState(() => _uiState = _uiState.copyWith(muted: false));
        } else {
          final prev = c.volume;
          c.setVolume(0);
          setState(
            () => _uiState = _uiState.copyWith(
              muted: true,
              lastNonZeroVolume: prev > 0 ? prev : 100.0,
            ),
          );
        }
        return KeyEventResult.handled;
      case LogicalKeyboardKey.keyS:
        _cycleSubtitleTrack();
        return KeyEventResult.handled;
      case LogicalKeyboardKey.keyA:
        _cycleAudioTrack();
        return KeyEventResult.handled;
      default:
        return KeyEventResult.ignored;
    }
  }

  void _cycleAudioTrack() {
    final c = ref.read(playerControllerProvider);
    final list = c.tracks.audio.where((t) => t.id != 'auto').toList();
    if (list.isEmpty) return;
    final idx = list.indexOf(c.track.audio);
    c.setAudioTrack(list[(idx + 1) % list.length]);
  }

  void _cycleSubtitleTrack() {
    final c = ref.read(playerControllerProvider);
    final list = c.tracks.subtitle.where((t) => t.id != 'auto').toList();
    if (list.isEmpty) return;
    final idx = list.indexOf(c.track.subtitle);
    c.setSubtitleTrack(list[(idx + 1) % list.length]);
  }

  @override
  Widget build(BuildContext context) {
    final controller = ref.watch(playerControllerProvider);
    final cs = Theme.of(context).colorScheme;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_uiState.isFullscreen) {
          _toggleFullscreen();
        } else {
          _exitSoloPlayer();
        }
      },
      child: KeyboardListener(
        focusNode: _focusNode,
        autofocus: true,
        onKeyEvent: (e) => _handleKey(_focusNode, e),
        child: Scaffold(
          backgroundColor: Colors.black,
          body: SyncWatchVideoSurface(
            key: _surfaceKey,
            controller: controller,
            title: _currentTitle ?? 'Solo Player',
            uiState: _uiState,
            onUiStateChanged: (next) => setState(() => _uiState = next),
            onToggleFullscreen: _toggleFullscreen,
            onOpenFile: _pickVideoFile,
            onFilesDropped: _handleDroppedFiles,
            onEnterPip: Platform.isAndroid ? _enterPip : null,
            onLeaveRoom: _exitSoloPlayer,
            errorMessage: _errorMessage,
            emptyStateWidget: _currentTitle == null
                ? Stack(
                    children: [
                      Positioned(
                        top: 12,
                        left: 12,
                        child: OutlinedButton.icon(
                          key: const Key('solo_leave_button'),
                          onPressed: _exitSoloPlayer,
                          icon: const Icon(Icons.arrow_back_rounded, size: 17),
                          label: const Text('Leave'),
                        ),
                      ),
                      Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: SwSurfaceCard(
                            padding: const EdgeInsets.all(24),
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 360),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    padding: const EdgeInsets.all(14),
                                    decoration: BoxDecoration(
                                      color: cs.primary.withAlpha(28),
                                      shape: BoxShape.circle,
                                    ),
                                    child: Icon(
                                      Icons.movie_creation_outlined,
                                      size: 32,
                                      color: cs.primary,
                                    ),
                                  ),
                                  const SizedBox(height: 14),
                                  const Text(
                                    'Solo Player',
                                    style: TextStyle(
                                      fontSize: 17,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    Platform.isWindows
                                        ? 'Drop any MKV/MP4 video here or browse your files.'
                                        : 'Choose a local video file to start watching.',
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      color: SwColors.textSecondary,
                                      fontSize: 13,
                                    ),
                                  ),
                                  const SizedBox(height: 16),
                                  FilledButton.icon(
                                    onPressed: _pickVideoFile,
                                    icon: const Icon(Icons.folder_open_rounded),
                                    label: const Text('Open Video File'),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  )
                : null,
            bannerWidget: _resumeCandidate != null
                ? _ResumeBanner(
                    position: _resumeCandidate!,
                    onResume: () {
                      final pos = _resumeCandidate!;
                      setState(() => _resumeCandidate = null);
                      controller.seek(pos);
                    },
                    onDismiss: () => setState(() => _resumeCandidate = null),
                  )
                : null,
          ),
        ),
      ),
    );
  }
}

class _ResumeBanner extends StatelessWidget {
  const _ResumeBanner({
    required this.position,
    required this.onResume,
    required this.onDismiss,
  });

  final Duration position;
  final VoidCallback onResume;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final mins = position.inMinutes;
    final secs = (position.inSeconds % 60).toString().padLeft(2, '0');
    return Center(
      child: SwGlassPill(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.history_rounded,
              size: 16,
              color: SwColors.textSecondary,
            ),
            const SizedBox(width: 8),
            Text(
              'Resume from $mins:$secs?',
              style: const TextStyle(color: Colors.white, fontSize: 13),
            ),
            const SizedBox(width: 8),
            TextButton(onPressed: onResume, child: const Text('Resume')),
            IconButton(
              icon: const Icon(Icons.close, size: 18, color: Colors.white70),
              onPressed: onDismiss,
            ),
          ],
        ),
      ),
    );
  }
}
