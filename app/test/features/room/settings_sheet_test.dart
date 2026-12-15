import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncwatch/core/protocol/protocol_models.dart';
import 'package:syncwatch/features/room/data/user_identity_store.dart';
import 'package:syncwatch/features/room/presentation/settings_sheet.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('SettingsSheet toggles host permissions, auto-duck, and notices',
      (tester) async {
    SharedPreferences.setMockInitialValues({});

    var latest = const UserSettings(
      displayName: 'Host',
      avatarColor: '#F59E0B',
      serverUrl: 'http://127.0.0.1:3000',
    );
    ControlMode? changedMode;
    bool? changedWait;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SettingsSheet(
            initialSettings: latest,
            isInRoom: true,
            isLocalHost: true,
            controlMode: ControlMode.everyone,
            waitForEveryone: true,
            onSettingsChanged: (s) => latest = s,
            onRoomControlModeChanged: (m) => changedMode = m,
            onRoomWaitForEveryoneChanged: (w) => changedWait = w,
          ),
        ),
      ),
    );

    // Room Rules category is selected first for host in room
    await tester.tap(find.text('Host Only'));
    await tester.pumpAndSettle();
    expect(changedMode, ControlMode.hostOnly);

    await tester.tap(find.byKey(const Key('settings_wait_for_everyone')));
    await tester.pumpAndSettle();
    expect(changedWait, isFalse);

    // Switch to Audio & Sync tab
    await tester.tap(find.byKey(const Key('settings_tab_syncAndAudio')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('settings_auto_duck')));
    await tester.pumpAndSettle();
    expect(latest.autoDuck, isFalse);

    // Switch to Advanced tab and verify experimental yt-dlp prompt gate
    await tester.tap(find.byKey(const Key('settings_tab_advanced')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('settings_ytdlp_switch')));
    await tester.pumpAndSettle();
    expect(find.text('Experimental yt-dlp Support'), findsOneWidget);

    await tester.tap(find.text('Enable'));
    await tester.pumpAndSettle();
    expect(latest.ytDlpEnabled, isTrue);
    expect(latest.ytDlpNoticeAccepted, isTrue);
  });
}
