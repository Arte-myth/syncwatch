import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncwatch/core/theme/app_theme.dart';
import 'package:syncwatch/features/room/data/user_identity_store.dart';
import 'package:syncwatch/features/room/presentation/home_screen.dart';
import 'package:syncwatch/features/room/presentation/settings_sheet.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('HomeScreen renders redesigned join, host, and modes cards',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'sw_first_run_accepted': true,
      'sw_display_name': 'Nyu',
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: const HomeScreen(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('SyncWatch'), findsOneWidget);
    expect(find.text('Join a Watch Party'), findsOneWidget);
    expect(find.text('Host a New Room'), findsOneWidget);
    expect(find.text('3 WAYS TO WATCH TOGETHER'), findsOneWidget);
    expect(find.text('Share Your File'), findsOneWidget);
    expect(find.text('Local File Match'), findsOneWidget);
    expect(find.text('Link or YouTube'), findsOneWidget);
  });

  testWidgets('SettingsSheet switches live AppThemePreset', (tester) async {
    SharedPreferences.setMockInitialValues({});
    AppTheme.themeNotifier.value = AppThemePreset.violet;

    var latest = const UserSettings(
      displayName: 'Viewer',
      avatarColor: '#7C6BFF',
      serverUrl: 'http://127.0.0.1:3000',
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: Scaffold(
          body: SettingsSheet(
            initialSettings: latest,
            onSettingsChanged: (s) => latest = s,
          ),
        ),
      ),
    );

    final crimson = find.text('Cinema Crimson');
    await tester.scrollUntilVisible(crimson, 150);
    await tester.tap(crimson);
    await tester.pumpAndSettle();

    expect(latest.themePreset, AppThemePreset.crimson);
    expect(AppTheme.themeNotifier.value, AppThemePreset.crimson);
  });
}
