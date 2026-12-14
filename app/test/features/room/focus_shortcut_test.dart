import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:syncwatch/features/room/presentation/room_screen.dart';

void main() {
  testWidgets(
      'isPrimaryFocusTextInput blocks playback shortcuts while typing in chat TextField',
      (tester) async {
    final outerFocus = FocusNode();
    addTearDown(outerFocus.dispose);
    var shortcutTriggered = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Focus(
            focusNode: outerFocus,
            autofocus: true,
            onKeyEvent: (node, event) {
              if (isPrimaryFocusTextInput()) return KeyEventResult.ignored;
              if (event is KeyDownEvent &&
                  event.logicalKey == LogicalKeyboardKey.space) {
                shortcutTriggered++;
                return KeyEventResult.handled;
              }
              return KeyEventResult.ignored;
            },
            child: const Column(
              children: [
                Text('Video Surface'),
                TextField(key: Key('chat_input')),
              ],
            ),
          ),
        ),
      ),
    );

    // Focusing video area -> Space triggers playback shortcut
    outerFocus.requestFocus();
    await tester.pump();
    expect(isPrimaryFocusTextInput(), isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    expect(shortcutTriggered, 1);

    // Focusing chat TextField -> Space goes to TextField, NOT playback shortcut
    await tester.tap(find.byKey(const Key('chat_input')));
    await tester.pump();
    expect(isPrimaryFocusTextInput(), isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    expect(shortcutTriggered, 1);

    // Clicking back to video area restores shortcut handling
    outerFocus.requestFocus();
    await tester.pump();
    expect(isPrimaryFocusTextInput(), isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    expect(shortcutTriggered, 2);
  });
}
