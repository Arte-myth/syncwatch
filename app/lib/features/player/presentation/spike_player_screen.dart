import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../../../core/player/player_controller.dart';
import '../../../core/player/player_provider.dart';

/// M0 spike screen – demonstrates:
///   • Opening a local MKV file picked from disk
///   • Audio track switching
///   • Subtitle track switching (ASS/SRT; PGS on Android is a known limitation)
///   • Hardware-decoded playback on Windows (D3D11VA) and Android (MediaCodec)
///
/// This screen is replaced by the full player UI in M1.
class SpikePlayerScreen extends ConsumerStatefulWidget {
  const SpikePlayerScreen({super.key});

  @override
  ConsumerState<SpikePlayerScreen> createState() => _SpikePlayerScreenState();
}

class _SpikePlayerScreenState extends ConsumerState<SpikePlayerScreen> {
  String? _currentFile;
  String? _errorMessage;
  bool _loading = false;

  // ── Keyboard focus ────────────────────────────────────────────────────
  final _focusNode = FocusNode();

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  // ── File picker ───────────────────────────────────────────────────────

  Future<void> _pickFile() async {
    setState(() {
      _loading = true;
      _errorMessage = null;
    });

    try {
      final picked = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: [
          'mkv', 'mp4', 'avi', 'mov', 'webm',
          'ts', 'flv', 'wmv', 'm4v', 'mpg', 'mpeg',
        ],
        dialogTitle: 'Open video file',
      );

      if (picked == null) {
        setState(() => _loading = false);
        return;
      }

      final path = picked.path;
      if (path == null) {
        setState(() {
          _loading = false;
          _errorMessage = 'Could not resolve file path.';
        });
        return;
      }

      await _openFile(path);
    } on Exception catch (e) {
      setState(() {
        _loading = false;
        _errorMessage = 'Error picking file: $e';
      });
    }
  }

  Future<void> _openFile(String path) async {
    final controller = ref.read(playerControllerProvider);

    try {
      // Check the file exists (guards against race conditions on Android).
      if (!File(path).existsSync()) {
        setState(() {
          _loading = false;
          _errorMessage = 'File not found: $path';
        });
        return;
      }

      await controller.open(Media(path));

      setState(() {
        _currentFile = path.split(Platform.pathSeparator).last;
        _loading = false;
      });
    } on Exception catch (e) {
      setState(() {
        _loading = false;
        _errorMessage = 'Error opening file: $e';
      });
    }
  }

  // ── Keyboard handler (Windows shortcuts preview) ──────────────────────

  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;

    final controller = ref.read(playerControllerProvider);

    switch (event.logicalKey) {
      case LogicalKeyboardKey.space:
        controller.playing ? controller.pause() : controller.play();
        return KeyEventResult.handled;
      case LogicalKeyboardKey.arrowLeft:
        final target = controller.position - const Duration(seconds: 10);
        controller.seek(target < Duration.zero ? Duration.zero : target);
        return KeyEventResult.handled;
      case LogicalKeyboardKey.arrowRight:
        controller.seek(controller.position + const Duration(seconds: 10));
        return KeyEventResult.handled;
      default:
        return KeyEventResult.ignored;
    }
  }

  // ── Build ─────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final controller = ref.watch(playerControllerProvider);

    return KeyboardListener(
      focusNode: _focusNode,
      autofocus: true,
      onKeyEvent: (event) => _handleKey(_focusNode, event),
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          title: Text(
            _currentFile ?? 'SyncWatch – M0 Spike',
            overflow: TextOverflow.ellipsis,
          ),
          actions: [
            IconButton(
              icon: const Icon(Icons.folder_open),
              tooltip: 'Open file',
              onPressed: _loading ? null : _pickFile,
            ),
          ],
        ),
        body: Column(
          children: [
            // ── Video area ───────────────────────────────────────────
            Expanded(
              child: Stack(
                children: [
                  Video(controller: controller.videoController),
                  if (_loading)
                    const Center(child: CircularProgressIndicator()),
                  if (_errorMessage != null)
                    Center(
                      child: Container(
                        margin: const EdgeInsets.all(24),
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: Colors.red.shade900.withAlpha(220),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          _errorMessage!,
                          style: const TextStyle(color: Colors.white),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                ],
              ),
            ),

            // ── Control strip ────────────────────────────────────────
            _SpikeControlStrip(controller: controller),

            // ── Track pickers ────────────────────────────────────────
            _SpikeTrackPanel(controller: controller),
          ],
        ),
      ),
    );
  }
}

// ── Control strip ─────────────────────────────────────────────────────────

class _SpikeControlStrip extends StatelessWidget {
  const _SpikeControlStrip({required this.controller});

  final PlayerController controller;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<bool>(
      stream: controller.playingStream,
      builder: (context, snap) {
        final playing = snap.data ?? false;
        return Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            IconButton(
              icon: const Icon(Icons.replay_10),
              color: Colors.white,
              tooltip: '−10 s',
              onPressed: () {
                final target =
                    controller.position - const Duration(seconds: 10);
                controller.seek(
                  target < Duration.zero ? Duration.zero : target,
                );
              },
            ),
            IconButton(
              icon: Icon(playing ? Icons.pause : Icons.play_arrow),
              color: Colors.white,
              iconSize: 40,
              tooltip: playing ? 'Pause' : 'Play',
              onPressed: playing ? controller.pause : controller.play,
            ),
            IconButton(
              icon: const Icon(Icons.forward_10),
              color: Colors.white,
              tooltip: '+10 s',
              onPressed: () {
                controller.seek(
                  controller.position + const Duration(seconds: 10),
                );
              },
            ),
            const SizedBox(width: 16),
            // Position label
            StreamBuilder<Duration>(
              stream: controller.positionStream,
              builder: (context, snap) {
                final pos = snap.data ?? Duration.zero;
                return StreamBuilder<Duration>(
                  stream: controller.durationStream,
                  builder: (context, durSnap) {
                    final dur = durSnap.data ?? Duration.zero;
                    return Text(
                      '${_fmt(pos)} / ${_fmt(dur)}',
                      style: const TextStyle(color: Colors.white70),
                    );
                  },
                );
              },
            ),
          ],
        );
      },
    );
  }

  static String _fmt(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return h > 0 ? '$h:$m:$s' : '$m:$s';
  }
}

// ── Track panel ───────────────────────────────────────────────────────────

class _SpikeTrackPanel extends StatelessWidget {
  const _SpikeTrackPanel({required this.controller});

  final PlayerController controller;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<Tracks>(
      stream: controller.tracksStream,
      initialData: controller.tracks,
      builder: (context, tracksSnap) {
        final tracks = tracksSnap.data;
        if (tracks == null) {
          return const SizedBox(height: 56);
        }

        return StreamBuilder<Track>(
          stream: controller.trackStream,
          initialData: controller.track,
          builder: (context, trackSnap) {
            final current = trackSnap.data ?? controller.track;
            final subtitleTracks = tracks.subtitle.contains(SubtitleTrack.no())
                ? tracks.subtitle
                : [...tracks.subtitle, SubtitleTrack.no()];

            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Wrap(
                spacing: 12,
                runSpacing: 4,
                children: [
                  // Audio track dropdown
                  if (tracks.audio.isNotEmpty)
                    _TrackDropdown<AudioTrack>(
                      label: 'Audio',
                      tracks: tracks.audio,
                      current: current.audio,
                      titleOf: (t) => t.title ?? t.language ?? t.id,
                      onSelect: controller.setAudioTrack,
                    ),
                  // Subtitle track dropdown (includes 'no' to disable subtitles)
                  if (subtitleTracks.isNotEmpty)
                    _TrackDropdown<SubtitleTrack>(
                      label: 'Subtitles',
                      tracks: subtitleTracks,
                      current: current.subtitle,
                      titleOf: (t) => t.id == 'no'
                          ? 'Off'
                          : (t.title ?? t.language ?? t.id),
                      onSelect: controller.setSubtitleTrack,
                    ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

class _TrackDropdown<T> extends StatelessWidget {
  const _TrackDropdown({
    required this.label,
    required this.tracks,
    required this.current,
    required this.titleOf,
    required this.onSelect,
  });

  final String label;
  final List<T> tracks;
  final T current;
  final String Function(T) titleOf;
  final Future<void> Function(T) onSelect;

  @override
  Widget build(BuildContext context) {
    final selected = tracks.contains(current) ? current : null;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '$label:',
          style: const TextStyle(color: Colors.white70, fontSize: 13),
        ),
        const SizedBox(width: 6),
        DropdownButton<T>(
          value: selected,
          dropdownColor: const Color(0xFF1E1E1E),
          style: const TextStyle(color: Colors.white, fontSize: 13),
          underline: const SizedBox(),
          items: tracks
              .map(
                (t) => DropdownMenuItem<T>(
                  value: t,
                  child: Text(
                    titleOf(t),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              )
              .toList(),
          onChanged: (t) {
            if (t != null) onSelect(t);
          },
        ),
      ],
    );
  }
}
