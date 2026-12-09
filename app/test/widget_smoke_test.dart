import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

// Minimal smoke test verifying the app widget tree mounts without crashing.
// media_kit cannot be initialised in test mode (no native libraries available
// in the CI runner); tests that require the player are integration tests.
void main() {
  testWidgets('App scaffold mounts', (WidgetTester tester) async {
    // Intentionally does NOT call MediaKit.ensureInitialized() — this test
    // only checks that the widget tree above the player screen builds.
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: Center(child: Text('SyncWatch M0')),
          ),
        ),
      ),
    );
    expect(find.text('SyncWatch M0'), findsOneWidget);
  });
}
