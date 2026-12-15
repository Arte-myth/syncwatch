import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncwatch/core/theme/app_theme.dart';
import 'package:syncwatch/features/room/data/user_identity_store.dart';
import 'package:syncwatch/features/room/presentation/home_screen.dart';
import 'package:syncwatch/features/room/presentation/settings_sheet.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('HomeScreen renders redesigned theater join, host, and guide UI',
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
    expect(find.text('Join a Room'), findsOneWidget);
    expect(find.text('Host a Watch Party'), findsOneWidget);
    expect(find.text('WAYS TO WATCH'), findsOneWidget);
    expect(find.text('Solo Player'), findsOneWidget);
  });

  testWidgets('SettingsSheet switches live AppThemePreset', (tester) async {
    SharedPreferences.setMockInitialValues({});
    AppTheme.themeNotifier.value = AppThemePreset.amber;

    var latest = const UserSettings(
      displayName: 'Viewer',
      avatarColor: '#F59E0B',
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

    await tester.tap(find.byKey(const Key('settings_tab_appearanceAndChat')));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Theater Scarlet'));
    await tester.pumpAndSettle();

    expect(latest.themePreset, AppThemePreset.scarlet);
    expect(AppTheme.themeNotifier.value, AppThemePreset.scarlet);
  });
}
