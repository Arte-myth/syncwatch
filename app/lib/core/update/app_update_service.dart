import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

@immutable
class UpdateCheckResult {
  const UpdateCheckResult({
    required this.currentVersion,
    required this.hasUpdate,
    this.latestVersion,
    this.releaseNotes,
    this.assetName,
    this.downloadUrl,
    this.releaseUrl,
    this.errorMessage,
  });

  final String currentVersion;
  final bool hasUpdate;
  final String? latestVersion;
  final String? releaseNotes;
  final String? assetName;
  final String? downloadUrl;
  final String? releaseUrl;
  final String? errorMessage;
}

/// Checks GitHub Releases for newer SyncWatch versions and downloads/launches
/// platform installers (`SyncWatch-Setup-*-win64.exe` on Windows, `.apk` on Android).
class AppUpdateService {
  AppUpdateService._();

  static const String currentVersion = '0.1.1';
  static const String repoOwner = 'Arte-myth';
  static const String repoName = 'syncwatch';
  static const MethodChannel _androidUpdaterChannel =
      MethodChannel('app.syncwatch.syncwatch/updater');

  static Uri latestReleaseApiUri() => Uri.parse(
        'https://api.github.com/repos/$repoOwner/$repoName/releases/latest',
      );

  /// Compares two semantic version strings (e.g. `v0.2.0` > `0.1.0`).
  static bool isNewerVersion(String remoteTag, String current) {
    final r = _parseSemver(remoteTag);
    final c = _parseSemver(current);
    for (var i = 0; i < 3; i++) {
      if (r[i] > c[i]) return true;
      if (r[i] < c[i]) return false;
    }
    return false;
  }

  static List<int> _parseSemver(String raw) {
    var cleaned = raw.trim();
    if (cleaned.startsWith('v') || cleaned.startsWith('V')) {
      cleaned = cleaned.substring(1);
    }
    cleaned = cleaned.split('+').first.split('-').first;
    final parts = cleaned.split('.');
    return List<int>.generate(
      3,
      (i) => i < parts.length ? (int.tryParse(parts[i]) ?? 0) : 0,
    );
  }

  /// Queries GitHub Releases for the latest release and matches the platform installer.
  static Future<UpdateCheckResult> checkForUpdate({
    http.Client? client,
    bool isWindowsOverride = false,
    bool isAndroidOverride = false,
  }) async {
    final httpClient = client ?? http.Client();
    final ownsClient = client == null;
    try {
      final resp = await httpClient
          .get(
            latestReleaseApiUri(),
            headers: const {
              'Accept': 'application/vnd.github+json',
              'User-Agent': 'SyncWatch-Updater/$currentVersion',
            },
          )
          .timeout(const Duration(seconds: 8));

      if (resp.statusCode == 404) {
        return const UpdateCheckResult(
          currentVersion: currentVersion,
          hasUpdate: false,
          latestVersion: currentVersion,
        );
      }

      if (resp.statusCode != 200) {
        return UpdateCheckResult(
          currentVersion: currentVersion,
          hasUpdate: false,
          errorMessage: 'Update server returned HTTP ${resp.statusCode}.',
        );
      }

      final json = jsonDecode(resp.body) as Map<String, dynamic>;
      final tagName = (json['tag_name'] as String?)?.trim() ?? '';
      if (tagName.isEmpty) {
        return const UpdateCheckResult(
          currentVersion: currentVersion,
          hasUpdate: false,
        );
      }

      final normalizedLatest =
          tagName.startsWith('v') || tagName.startsWith('V')
              ? tagName.substring(1)
              : tagName;
      final hasUpdate = isNewerVersion(normalizedLatest, currentVersion);
      final releaseUrl = json['html_url'] as String?;
      final notes = (json['body'] as String?)?.trim();
      final assets = (json['assets'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .toList();

      final wantWin = isWindowsOverride || (!isAndroidOverride && Platform.isWindows);
      final wantAndroid =
          isAndroidOverride || (!isWindowsOverride && Platform.isAndroid);

      String? assetName;
      String? downloadUrl;

      if (wantWin) {
        final match = assets.where((a) {
          final name = (a['name'] as String? ?? '').toLowerCase();
          return name.endsWith('.exe') &&
              (name.contains('setup') || name.contains('win'));
        }).firstOrNull ??
            assets.where((a) {
              final name = (a['name'] as String? ?? '').toLowerCase();
              return name.endsWith('.exe');
            }).firstOrNull;
        assetName = match?['name'] as String?;
        downloadUrl = match?['browser_download_url'] as String?;
      } else if (wantAndroid) {
        final match = assets.where((a) {
          final name = (a['name'] as String? ?? '').toLowerCase();
          return name.endsWith('.apk');
        }).firstOrNull;
        assetName = match?['name'] as String?;
        downloadUrl = match?['browser_download_url'] as String?;
      }

      return UpdateCheckResult(
        currentVersion: currentVersion,
        hasUpdate: hasUpdate,
        latestVersion: normalizedLatest,
        releaseNotes: notes,
        assetName: assetName,
        downloadUrl: downloadUrl,
        releaseUrl: releaseUrl,
      );
    } on Exception catch (e) {
      return UpdateCheckResult(
        currentVersion: currentVersion,
        hasUpdate: false,
        errorMessage: 'Could not check for updates: $e',
      );
    } finally {
      if (ownsClient) httpClient.close();
    }
  }

  /// Downloads and installs the update on Windows, or opens the APK/release URL on Android.
  static Future<String?> installUpdate(
    UpdateCheckResult update, {
    void Function(double? progress)? onProgress,
  }) async {
    final targetUrl = update.downloadUrl ?? update.releaseUrl;
    if (targetUrl == null || targetUrl.isEmpty) {
      return 'No downloadable installer was found for this release.';
    }

    if (Platform.isAndroid) {
      try {
        await _androidUpdaterChannel.invokeMethod<void>(
          'openUrl',
          {'url': targetUrl},
        );
        return null;
      } on PlatformException catch (e) {
        return 'Could not open download link: ${e.message}';
      }
    }

    if (!Platform.isWindows) {
      return 'Automatic install is only supported on Windows and Android.';
    }

    if (update.downloadUrl == null) {
      // Fallback: open GitHub release page in default browser.
      await Process.start('cmd', ['/c', 'start', '', targetUrl]);
      return null;
    }

    final client = http.Client();
    try {
      final req = http.Request('GET', Uri.parse(update.downloadUrl!));
      req.headers['User-Agent'] = 'SyncWatch-Updater/$currentVersion';
      final streamed =
          await client.send(req).timeout(const Duration(minutes: 5));
      if (streamed.statusCode < 200 || streamed.statusCode >= 300) {
        return 'Download failed (HTTP ${streamed.statusCode}).';
      }

      final tempDir = await getTemporaryDirectory();
      final safeVer =
          (update.latestVersion ?? 'latest').replaceAll(RegExp(r'[^0-9A-Za-z._-]'), '_');
      final file = File(
        '${tempDir.path}${Platform.pathSeparator}SyncWatch-Setup-$safeVer-win64.exe',
      );
      final sink = file.openWrite();
      final total = streamed.contentLength ?? 0;
      var received = 0;

      await for (final chunk in streamed.stream) {
        sink.add(chunk);
        received += chunk.length;
        if (total > 0) {
          onProgress?.call((received / total).clamp(0.0, 1.0));
        } else {
          onProgress?.call(null);
        }
      }
      await sink.flush();
      await sink.close();

      await Process.start(
        file.path,
        const ['/CLOSEAPPLICATIONS', '/RESTARTAPPLICATIONS'],
        mode: ProcessStartMode.detached,
      );
      await Future<void>.delayed(const Duration(milliseconds: 300));
      exit(0);
    } on Exception catch (e) {
      return 'Update download failed: $e';
    } finally {
      client.close();
    }
  }
}
