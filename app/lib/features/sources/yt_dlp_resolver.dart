import 'dart:async';
import 'dart:io';

/// Experimental Windows-only resolver using `yt-dlp` to extract direct media
/// stream URLs for non-YouTube pages when explicitly enabled by the user.
/// Disabled on Android for binary/policy reliability.
class YtDlpResolver {
  YtDlpResolver._();

  static bool get isSupportedOnCurrentPlatform => Platform.isWindows;

  /// Resolves [pageUrl] into a direct media stream URL readable by libmpv.
  static Future<String> resolveDirectUrl(
    String pageUrl, {
    String customBinaryPath = '',
    Duration timeout = const Duration(seconds: 15),
  }) async {
    if (!isSupportedOnCurrentPlatform) {
      throw UnsupportedError(
        'Experimental yt-dlp resolution is only supported on Windows desktop.',
      );
    }

    final binary = customBinaryPath.trim().isNotEmpty
        ? customBinaryPath.trim()
        : 'yt-dlp';

    late ProcessResult result;
    try {
      result = await Process.run(
        binary,
        [
          '--no-playlist',
          '--no-warnings',
          '--get-url',
          '-f',
          'best[ext=mp4]/best',
          pageUrl,
        ],
      ).timeout(timeout);
    } on ProcessException catch (e) {
      throw StateError(
        'Could not launch yt-dlp ($binary): ${e.message}. '
        'Install yt-dlp on PATH or specify its executable path in Settings -> Advanced.',
      );
    }

    if (result.exitCode != 0) {
      final err = (result.stderr as String? ?? '').trim();
      throw StateError(
        err.isNotEmpty
            ? 'yt-dlp failed: $err'
            : 'yt-dlp exited with code ${result.exitCode}',
      );
    }

    final lines = (result.stdout as String? ?? '')
        .split(RegExp(r'\r?\n'))
        .map((l) => l.trim())
        .where((l) => l.startsWith('http://') || l.startsWith('https://'))
        .toList();

    if (lines.isEmpty) {
      throw StateError('yt-dlp returned no playable HTTP stream URL.');
    }
    return lines.first;
  }
}
