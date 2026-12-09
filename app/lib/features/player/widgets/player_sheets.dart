import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';

import '../../../core/player/player_ui_state.dart';
import 'player_seek_bar.dart';

/// Shows the Audio & Subtitle track picker sheet (local-only control).
Future<void> showTracksSheet({
  required BuildContext context,
  required Tracks tracks,
  required Track current,
  required ValueChanged<AudioTrack> onSelectAudio,
  required ValueChanged<SubtitleTrack> onSelectSubtitle,
  required VoidCallback onPickExternalSubtitle,
}) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: const Color(0xFF181818),
    isScrollControlled: true,
    builder: (ctx) {
      final subTracks = tracks.subtitle.contains(SubtitleTrack.no())
          ? tracks.subtitle
          : [...tracks.subtitle, SubtitleTrack.no()];

      final isAndroidPgs = Platform.isAndroid &&
          (current.subtitle.codec?.toLowerCase().contains('pgs') ?? false);

      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Audio & Subtitles (Local)',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                    TextButton.icon(
                      onPressed: () {
                        Navigator.of(ctx).pop();
                        onPickExternalSubtitle();
                      },
                      icon: const Icon(Icons.add),
                      label: const Text('Load external'),
                    ),
                  ],
                ),
                if (isAndroidPgs)
                  Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.amber.shade900.withAlpha(120),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Row(
                      children: [
                        Icon(Icons.warning_amber, color: Colors.amberAccent),
                        SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'PGS bitmap subtitles are detected on Android but '
                            'cannot render in libmpv mobile texture mode.',
                            style: TextStyle(color: Colors.white, fontSize: 12),
                          ),
                        ),
                      ],
                    ),
                  ),
                const Text(
                  'Audio Tracks',
                  style: TextStyle(color: Colors.white70, fontSize: 13),
                ),
                const SizedBox(height: 6),
                for (final t in tracks.audio)
                  ListTile(
                    dense: true,
                    leading: Icon(
                      t == current.audio
                          ? Icons.radio_button_checked
                          : Icons.radio_button_off,
                    ),
                    title: Text(
                      t.id == 'no'
                          ? 'Off'
                          : (t.title ?? t.language ?? 'Track ${t.id}'),
                    ),
                    subtitle: t.codec != null ? Text(t.codec!) : null,
                    onTap: () {
                      onSelectAudio(t);
                      Navigator.of(ctx).pop();
                    },
                  ),
                const Divider(),
                const Text(
                  'Subtitle Tracks',
                  style: TextStyle(color: Colors.white70, fontSize: 13),
                ),
                const SizedBox(height: 6),
                for (final t in subTracks)
                  ListTile(
                    dense: true,
                    leading: Icon(
                      t == current.subtitle
                          ? Icons.radio_button_checked
                          : Icons.radio_button_off,
                    ),
                    title: Text(
                      t.id == 'no'
                          ? 'Off'
                          : (t.title ?? t.language ?? 'Track ${t.id}'),
                    ),
                    subtitle: t.codec != null ? Text(t.codec!) : null,
                    onTap: () {
                      onSelectSubtitle(t);
                      Navigator.of(ctx).pop();
                    },
                  ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

/// Shows local subtitle styling (size, color, position, background) and A/V
/// delay sliders.
Future<void> showSubtitleStyleAndDelaySheet({
  required BuildContext context,
  required SubtitleStyleConfig initialStyle,
  required double initialSubDelay,
  required double initialAudioDelay,
  required ValueChanged<SubtitleStyleConfig> onStyleChanged,
  required ValueChanged<double> onSubDelayChanged,
  required ValueChanged<double> onAudioDelayChanged,
}) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: const Color(0xFF181818),
    isScrollControlled: true,
    builder: (ctx) {
      var style = initialStyle;
      var subDelay = initialSubDelay;
      var audioDelay = initialAudioDelay;

      return StatefulBuilder(
        builder: (ctx, setModalState) {
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'Subtitle Style & A/V Delay (Local)',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text('Font size: ${style.fontSize.round()}'),
                    Slider(
                      value: style.fontSize,
                      min: 20,
                      max: 72,
                      divisions: 26,
                      onChanged: (v) {
                        setModalState(() => style = style.copyWith(fontSize: v));
                        onStyleChanged(style);
                      },
                    ),
                    Text('Vertical position: ${style.verticalPos}%'),
                    Slider(
                      value: style.verticalPos.toDouble(),
                      min: 10,
                      max: 100,
                      divisions: 18,
                      onChanged: (v) {
                        setModalState(
                          () => style = style.copyWith(verticalPos: v.round()),
                        );
                        onStyleChanged(style);
                      },
                    ),
                    const Text('Text color'),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final entry in const <String, Color>{
                          '#FFFFFFFF': Colors.white,
                          '#FFFFFF00': Colors.yellow,
                          '#FF00FFFF': Colors.cyan,
                          '#FF90EE90': Colors.lightGreenAccent,
                        }.entries)
                          ChoiceChip(
                            label: Container(
                              width: 16,
                              height: 16,
                              color: entry.value,
                            ),
                            selected: style.textColorHex == entry.key,
                            onSelected: (_) {
                              setModalState(
                                () => style =
                                    style.copyWith(textColorHex: entry.key),
                              );
                              onStyleChanged(style);
                            },
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    const Text('Background opacity'),
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final entry in const <String, String>{
                          '#00000000': 'None',
                          '#80000000': '50%',
                          '#CC000000': '80%',
                        }.entries)
                          ChoiceChip(
                            label: Text(entry.value),
                            selected: style.bgColorHex == entry.key,
                            onSelected: (_) {
                              setModalState(
                                () => style =
                                    style.copyWith(bgColorHex: entry.key),
                              );
                              onStyleChanged(style);
                            },
                          ),
                      ],
                    ),
                    const Divider(height: 24),
                    Text('Subtitle delay: ${subDelay.toStringAsFixed(2)} s'),
                    Slider(
                      value: subDelay.clamp(-5.0, 5.0),
                      min: -5.0,
                      max: 5.0,
                      divisions: 100,
                      onChanged: (v) {
                        setModalState(() => subDelay = v);
                        onSubDelayChanged(v);
                      },
                    ),
                    Text('Audio delay: ${audioDelay.toStringAsFixed(2)} s'),
                    Slider(
                      value: audioDelay.clamp(-5.0, 5.0),
                      min: -5.0,
                      max: 5.0,
                      divisions: 100,
                      onChanged: (v) {
                        setModalState(() => audioDelay = v);
                        onAudioDelayChanged(v);
                      },
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      );
    },
  );
}

/// Displays technical media info and clickable chapters (if present).
Future<void> showMediaInfoSheet({
  required BuildContext context,
  required MediaInfoSnapshot info,
  required ValueChanged<Duration> onJumpToChapter,
}) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: const Color(0xFF181818),
    isScrollControlled: true,
    builder: (ctx) {
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Media Info',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 10),
                _InfoRow('Video codec', info.videoCodec),
                _InfoRow('Audio codec', info.audioCodec),
                _InfoRow('Resolution', info.resolution),
                _InfoRow('Frame rate', info.fps),
                _InfoRow('Bitrate', info.bitrate),
                _InfoRow('Hardware decode', info.hwdec),
                if (info.chapters.isNotEmpty) ...[
                  const Divider(height: 24),
                  const Text(
                    'Chapters',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
                  for (final ch in info.chapters)
                    ListTile(
                      dense: true,
                      title: Text(ch.title),
                      trailing: Text(formatMediaDuration(ch.time)),
                      onTap: () {
                        Navigator.of(ctx).pop();
                        onJumpToChapter(ch.time);
                      },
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

class _InfoRow extends StatelessWidget {
  const _InfoRow(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: const TextStyle(color: Colors.white70)),
          Text(
            value,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}
