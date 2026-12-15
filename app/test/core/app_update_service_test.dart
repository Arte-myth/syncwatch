import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:syncwatch/core/update/app_update_service.dart';

void main() {
  test('AppUpdateService.isNewerVersion compares semantic versions accurately', () {
    expect(AppUpdateService.isNewerVersion('v0.1.1', '0.1.0'), isTrue);
    expect(AppUpdateService.isNewerVersion('0.2.0', '0.1.0'), isTrue);
    expect(AppUpdateService.isNewerVersion('1.0.0', '0.9.9'), isTrue);
    expect(AppUpdateService.isNewerVersion('v0.1.0', '0.1.0'), isFalse);
    expect(AppUpdateService.isNewerVersion('0.0.9', '0.1.0'), isFalse);
  });

  test('AppUpdateService selects Windows setup exe or Android apk from GitHub release',
      () async {
    final mockClient = MockClient(
      (_) async => http.Response(
        jsonEncode({
          'tag_name': 'v0.2.0',
          'html_url': 'https://github.com/Arte-myth/syncwatch/releases/tag/v0.2.0',
          'body': 'Faster P2P sync and UI fixes',
          'assets': [
            {
              'name': 'SyncWatch-Setup-0.2.0-win64.exe',
              'browser_download_url':
                  'https://github.com/Arte-myth/syncwatch/releases/download/v0.2.0/SyncWatch-Setup-0.2.0-win64.exe',
            },
            {
              'name': 'app-release.apk',
              'browser_download_url':
                  'https://github.com/Arte-myth/syncwatch/releases/download/v0.2.0/app-release.apk',
            },
          ],
        }),
        200,
      ),
    );

    final win = await AppUpdateService.checkForUpdate(
      client: mockClient,
      isWindowsOverride: true,
    );
    expect(win.hasUpdate, isTrue);
    expect(win.latestVersion, '0.2.0');
    expect(win.assetName, 'SyncWatch-Setup-0.2.0-win64.exe');
    expect(win.downloadUrl, endsWith('.exe'));

    final android = await AppUpdateService.checkForUpdate(
      client: mockClient,
      isAndroidOverride: true,
    );
    expect(android.hasUpdate, isTrue);
    expect(android.assetName, 'app-release.apk');
    expect(android.downloadUrl, endsWith('.apk'));
  });

  test('AppUpdateService treats 404 (no releases yet) as up to date', () async {
    final mockClient = MockClient((_) async => http.Response('Not Found', 404));
    final res = await AppUpdateService.checkForUpdate(client: mockClient);
    expect(res.hasUpdate, isFalse);
    expect(res.errorMessage, isNull);
  });
}
