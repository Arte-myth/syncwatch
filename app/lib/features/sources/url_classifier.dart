enum UrlKind {
  youtube,
  directMedia,
  other,
  invalid,
}

class ClassifiedUrl {
  const ClassifiedUrl({
    required this.kind,
    required this.normalizedUrl,
    this.youtubeVideoId,
  });

  final UrlKind kind;
  final String normalizedUrl;
  final String? youtubeVideoId;
}

/// Auto-classifies pasted URLs into YouTube, direct media stream/file, other
/// webpage (eligible for experimental yt-dlp on Windows), or invalid.
class UrlClassifier {
  UrlClassifier._();

  static const Set<String> _directExtensions = {
    'mp4',
    'mkv',
    'webm',
    'mov',
    'avi',
    'ts',
    'm4v',
    'm3u8',
    'mpd',
    'mp3',
    'aac',
    'flac',
    'opus',
    'ogg',
    'wav',
  };

  static final RegExp _ytIdRegex = RegExp(r'^[A-Za-z0-9_-]{11}$');

  static ClassifiedUrl classify(String raw) {
    final trimmed = raw.trim();
    final uri = Uri.tryParse(trimmed);
    if (uri == null || !uri.hasScheme || !uri.hasAuthority) {
      return ClassifiedUrl(kind: UrlKind.invalid, normalizedUrl: trimmed);
    }
    final scheme = uri.scheme.toLowerCase();
    if (scheme != 'http' && scheme != 'https') {
      return ClassifiedUrl(kind: UrlKind.invalid, normalizedUrl: trimmed);
    }

    final host = uri.host.toLowerCase().replaceFirst(RegExp(r'^www\.'), '');
    final ytId = _extractYouTubeId(host, uri);
    if (ytId != null) {
      return ClassifiedUrl(
        kind: UrlKind.youtube,
        normalizedUrl: trimmed,
        youtubeVideoId: ytId,
      );
    }

    final pathLower = uri.path.toLowerCase();
    final dotIdx = pathLower.lastIndexOf('.');
    if (dotIdx != -1 && dotIdx < pathLower.length - 1) {
      final ext = pathLower.substring(dotIdx + 1);
      if (_directExtensions.contains(ext)) {
        return ClassifiedUrl(kind: UrlKind.directMedia, normalizedUrl: trimmed);
      }
    }

    return ClassifiedUrl(kind: UrlKind.other, normalizedUrl: trimmed);
  }

  static String? _extractYouTubeId(String host, Uri uri) {
    if (host == 'youtu.be') {
      final seg = uri.pathSegments.isNotEmpty ? uri.pathSegments.first : '';
      return _ytIdRegex.hasMatch(seg) ? seg : null;
    }

    if (host == 'youtube.com' ||
        host == 'm.youtube.com' ||
        host == 'music.youtube.com' ||
        host == 'youtube-nocookie.com') {
      final segs = uri.pathSegments;
      if (segs.isNotEmpty && segs.first == 'watch') {
        final v = uri.queryParameters['v'] ?? '';
        return _ytIdRegex.hasMatch(v) ? v : null;
      }
      if (segs.length >= 2 &&
          (segs.first == 'shorts' ||
              segs.first == 'embed' ||
              segs.first == 'live')) {
        final id = segs[1];
        return _ytIdRegex.hasMatch(id) ? id : null;
      }
    }
    return null;
  }
}
