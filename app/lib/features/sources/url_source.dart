import 'dart:async';

import 'package:http/http.dart' as http;

import 'playback_source.dart';
import 'url_classifier.dart';

/// Mode C direct media URL [PlaybackSource] (MP4, MKV, WebM, MOV, HLS `.m3u8`,
/// DASH `.mpd`, audio). Validates http/https, probes reachability for clear
/// user error messages (404 / 403 geo-block / unsupported), and plays via mpv.
class UrlSource extends MpvPlaybackSource {
  UrlSource(super.playerController);

  @override
  Future<void> load(SourceDescriptor descriptor) async {
    final uri = Uri.tryParse(descriptor.uriOrPath.trim());
    if (uri == null ||
        (uri.scheme.toLowerCase() != 'http' &&
            uri.scheme.toLowerCase() != 'https')) {
      throw const FormatException('Only http:// and https:// URLs are allowed.');
    }

    final classified = UrlClassifier.classify(descriptor.uriOrPath);
    if (classified.kind == UrlKind.invalid) {
      throw const FormatException('Invalid media URL.');
    }

    // Quick HEAD check (best-effort; falls back cleanly if server blocks HEAD).
    try {
      final resp = await http
          .head(uri)
          .timeout(const Duration(seconds: 5));
      if (resp.statusCode == 404) {
        throw Exception('Media not found (HTTP 404).');
      }
      if (resp.statusCode == 403 || resp.statusCode == 451) {
        throw Exception(
          'Access denied or geo-blocked (HTTP ${resp.statusCode}).',
        );
      }
      if (resp.statusCode >= 400 && resp.statusCode != 405) {
        throw Exception('Server returned HTTP ${resp.statusCode}.');
      }
    } on TimeoutException {
      // Let mpv attempt streaming directly if HEAD timed out.
    }

    await super.load(descriptor);
  }
}
