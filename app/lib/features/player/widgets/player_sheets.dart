import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';

import '../../../core/player/player_ui_state.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/sw_widgets.dart';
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
    isScrollControlled: true,
    builder: (ctx) {
      final cs = Theme.of(ctx).colorScheme;
      final subTracks = tracks.subtitle.contains(SubtitleTrack.no())
          ? tracks.subtitle
          : [...tracks.subtitle, SubtitleTrack.no()];

      final isAndroidPgs = Platform.isAndroid &&
          (current.subtitle.codec?.toLowerCase().contains('pgs') ?? false);

      return SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(ctx).height * 0.8,
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      const Expanded(
                        child: SwSectionHeader(
                          icon: Icons.subtitles_outlined,
                          title: 'Audio & Subtitles',
                          subtitle: 'Changes apply only on your device.',
                        ),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: () {
                          Navigator.of(ctx).pop();
                          onPickExternalSubtitle();
                        },
                        icon: const Icon(Icons.add_rounded, size: 18),
                        label: const Text('Load File'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  if (isAndroidPgs)
                    Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: SwColors.warning.withAlpha(28),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: SwColors.warning.withAlpha(110),
                        ),
                      ),
                      child: const Row(
                        children: [
                          Icon(
                            Icons.warning_amber_rounded,
                            color: SwColors.warning,
                          ),
                          SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'PGS bitmap subtitles are detected on Android but '
                              'cannot render in libmpv mobile texture mode.',
                              style:
                                  TextStyle(color: Colors.white, fontSize: 12),
                            ),
                          ),
                        ],
                      ),
                    ),
                  SwSurfaceCard(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Padding(
                          padding: EdgeInsets.only(left: 6, bottom: 6),
                          child: Text(
                            'AUDIO TRACKS',
                            style: TextStyle(
                              color: SwColors.textMuted,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 1,
                            ),
                          ),
                        ),
                        for (final t in tracks.audio)
                          _TrackTile(
                            selected: t == current.audio,
                            title: t.id == 'no'
                                ? 'Off'
                                : (t.title ?? t.language ?? 'Track ${t.id}'),
                            badge: t.codec,
                            accent: cs.primary,
                            onTap: () {
                              onSelectAudio(t);
                              Navigator.of(ctx).pop();
                            },
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  SwSurfaceCard(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Padding(
                          padding: EdgeInsets.only(left: 6, bottom: 6),
                          child: Text(
                            'SUBTITLE TRACKS',
                            style: TextStyle(
                              color: SwColors.textMuted,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 1,
                            ),
                          ),
                        ),
                        for (final t in subTracks)
                          _TrackTile(
                            selected: t == current.subtitle,
                            title: t.id == 'no'
                                ? 'Off'
                                : (t.title ?? t.language ?? 'Track ${t.id}'),
                            badge: t.codec,
                            accent: cs.secondary,
                            onTap: () {
                              onSelectSubtitle(t);
                              Navigator.of(ctx).pop();
                            },
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}

class _TrackTile extends StatelessWidget {
  const _TrackTile({
    required this.selected,
    required this.title,
    required this.badge,
    required this.accent,
    required this.onTap,
  });

  final bool selected;
  final String title;
  final String? badge;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      dense: true,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      tileColor: selected ? accent.withAlpha(30) : null,
      leading: Icon(
        selected ? Icons.check_circle_rounded : Icons.circle_outlined,
        color: selected ? accent : SwColors.textMuted,
        size: 20,
      ),
      title: Text(
        title,
        style: TextStyle(
          color: selected ? Colors.white : SwColors.textSecondary,
          fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
        ),
      ),
      trailing: badge != null && badge!.isNotEmpty
          ? Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: Colors.white.withAlpha(14),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                badge!.toUpperCase(),
                style: const TextStyle(
                  fontSize: 10.5,
                  color: SwColors.textSecondary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            )
          : null,
      onTap: onTap,
    );
  }
}

Color _parseArgbHex(String argbHex, Color fallback) {
  final clean = argbHex.replaceFirst('#', '');
  final val = int.tryParse(clean, radix: 16);
  return val != null ? Color(val) : fallback;
}

/// Shows local subtitle styling (size, color, position, background) with a live
/// preview plus A/V delay sliders.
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
    isScrollControlled: true,
    builder: (ctx) {
      var style = initialStyle;
      var subDelay = initialSubDelay;
      var audioDelay = initialAudioDelay;

      return StatefulBuilder(
        builder: (ctx, setModalState) {
          final previewTextColor = _parseArgbHex(style.textColorHex, Colors.white);
          final previewBgColor =
              _parseArgbHex(style.bgColorHex, Colors.transparent);

          return SafeArea(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(ctx).height * 0.85,
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const SwSectionHeader(
                        icon: Icons.tune_rounded,
                        title: 'Subtitle Appearance & Timing',
                        subtitle: 'Customize readability only on your screen.',
                      ),
                      const SizedBox(height: 14),
                      // Live subtitle preview card
                      Container(
                        width: double.infinity,
                        height: 82,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(14),
                          gradient: const LinearGradient(
                            colors: [Color(0xFF191D2F), Color(0xFF0C0E18)],
                          ),
                          border: Border.all(color: SwColors.border),
                        ),
                        child: Align(
                          alignment: Alignment(
                            0,
                            ((style.verticalPos - 50) / 50).clamp(-1.0, 1.0),
                          ),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: previewBgColor,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              'Preview subtitle text',
                              style: TextStyle(
                                color: previewTextColor,
                                fontSize: (style.fontSize * 0.36).clamp(11, 24),
                                fontWeight: FontWeight.w600,
                                shadows: const [
                                  Shadow(color: Colors.black, blurRadius: 4),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      SwSurfaceCard(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Font size: ${style.fontSize.round()}',
                              style: const TextStyle(fontWeight: FontWeight.w600),
                            ),
                            Slider(
                              value: style.fontSize,
                              min: 20,
                              max: 72,
                              divisions: 26,
                              onChanged: (v) {
                                setModalState(
                                  () => style = style.copyWith(fontSize: v),
                                );
                                onStyleChanged(style);
                              },
                            ),
                            Text(
                              'Vertical position: ${style.verticalPos}%',
                              style: const TextStyle(fontWeight: FontWeight.w600),
                            ),
                            Slider(
                              value: style.verticalPos.toDouble(),
                              min: 10,
                              max: 100,
                              divisions: 18,
                              onChanged: (v) {
                                setModalState(
                                  () => style =
                                      style.copyWith(verticalPos: v.round()),
                                );
                                onStyleChanged(style);
                              },
                            ),
                            const SizedBox(height: 4),
                            const Text(
                              'Text color',
                              style: TextStyle(fontWeight: FontWeight.w600),
                            ),
                            const SizedBox(height: 8),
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
                                      decoration: BoxDecoration(
                                        color: entry.value,
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                    selected: style.textColorHex == entry.key,
                                    onSelected: (_) {
                                      setModalState(
                                        () => style = style.copyWith(
                                          textColorHex: entry.key,
                                        ),
                                      );
                                      onStyleChanged(style);
                                    },
                                  ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            const Text(
                              'Background opacity',
                              style: TextStyle(fontWeight: FontWeight.w600),
                            ),
                            const SizedBox(height: 8),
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
                                        () => style = style.copyWith(
                                          bgColorHex: entry.key,
                                        ),
                                      );
                                      onStyleChanged(style);
                                    },
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      SwSurfaceCard(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Text(
                                  'Subtitle delay: ${subDelay.toStringAsFixed(2)} s',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const Spacer(),
                                if (subDelay.abs() > 0.01)
                                  TextButton(
                                    onPressed: () {
                                      setModalState(() => subDelay = 0);
                                      onSubDelayChanged(0);
                                    },
                                    child: const Text('Reset'),
                                  ),
                              ],
                            ),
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
                            Row(
                              children: [
                                Text(
                                  'Audio delay: ${audioDelay.toStringAsFixed(2)} s',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const Spacer(),
                                if (audioDelay.abs() > 0.01)
                                  TextButton(
                                    onPressed: () {
                                      setModalState(() => audioDelay = 0);
                                      onAudioDelayChanged(0);
                                    },
                                    child: const Text('Reset'),
                                  ),
                              ],
                            ),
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
                    ],
                  ),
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
    isScrollControlled: true,
    builder: (ctx) {
      return SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(ctx).height * 0.8,
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SwSectionHeader(
                    icon: Icons.info_outline_rounded,
                    title: 'Media Stats & Chapters',
                    subtitle: 'Hardware decoder and stream details.',
                  ),
                  const SizedBox(height: 14),
                  SwSurfaceCard(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      children: [
                        _InfoRow('Video codec', info.videoCodec),
                        _InfoRow('Audio codec', info.audioCodec),
                        _InfoRow('Resolution', info.resolution),
                        _InfoRow('Frame rate', info.fps),
                        _InfoRow('Bitrate', info.bitrate),
                        _InfoRow('Hardware decode', info.hwdec),
                      ],
                    ),
                  ),
                  if (info.chapters.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    SwSurfaceCard(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Padding(
                            padding: EdgeInsets.only(left: 6, bottom: 6),
                            child: Text(
                              'CHAPTERS',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 1,
                                color: SwColors.textMuted,
                              ),
                            ),
                          ),
                          for (final ch in info.chapters)
                            ListTile(
                              dense: true,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                              leading: const Icon(
                                Icons.bookmark_outline_rounded,
                                size: 18,
                              ),
                              title: Text(ch.title),
                              trailing: Text(
                                formatMediaDuration(ch.time),
                                style: const TextStyle(
                                  color: SwColors.textSecondary,
                                  fontFeatures: [FontFeature.tabularFigures()],
                                ),
                              ),
                              onTap: () {
                                Navigator.of(ctx).pop();
                                onJumpToChapter(ch.time);
                              },
                            ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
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
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: const TextStyle(
              color: SwColors.textSecondary,
              fontSize: 13,
            ),
          ),
          Text(
            value,
            style: const TextStyle(
              color: SwColors.textPrimary,
              fontWeight: FontWeight.w600,
              fontSize: 13,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}
