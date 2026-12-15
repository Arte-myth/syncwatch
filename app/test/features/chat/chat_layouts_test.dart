import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:syncwatch/core/protocol/protocol_models.dart';
import 'package:syncwatch/features/chat/presentation/chat_panel.dart';

void main() {
  final sampleMessages = [
    ChatMessageModel(
      id: '1',
      system: false,
      senderId: 'u1',
      senderName: 'Alice',
      senderColor: '#6C63FF',
      text: 'Ready to watch!',
      sentAtMs: DateTime.now().millisecondsSinceEpoch,
    ),
    ChatMessageModel(
      id: '2',
      system: true,
      senderName: 'System',
      senderColor: '#888888',
      text: 'Bob joined',
      sentAtMs: DateTime.now().millisecondsSinceEpoch,
    ),
  ];

  testWidgets('ChatPanel renders docked side layout without overflow', (
    WidgetTester tester,
  ) async {
    String? sent;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Row(
            children: [
              const Expanded(child: ColoredBox(color: Colors.black)),
              ChatPanel(
                layoutMode: ChatLayoutMode.docked,
                messages: sampleMessages,
                typingNames: const ['Bob'],
                onSendMessage: (t) => sent = t,
                onTypingChanged: (_) {},
              ),
            ],
          ),
        ),
      ),
    );

    expect(find.text('Room Chat'), findsOneWidget);
    expect(find.textContaining('Ready to watch!'), findsOneWidget);
    expect(find.text('Bob joined'), findsOneWidget);
    expect(find.text('Bob typing...'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'Hello room');
    await tester.tap(find.byIcon(Icons.send));
    expect(sent, 'Hello room');
  });

  testWidgets('ChatPanel renders stacked layout for phone portrait', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              const AspectRatio(
                aspectRatio: 16 / 9,
                child: ColoredBox(color: Colors.black),
              ),
              Expanded(
                child: ChatPanel(
                  layoutMode: ChatLayoutMode.stacked,
                  messages: sampleMessages,
                  typingNames: const [],
                  onSendMessage: (_) {},
                  onTypingChanged: (_) {},
                ),
              ),
            ],
          ),
        ),
      ),
    );

    expect(find.text('Room Chat'), findsOneWidget);
    expect(find.textContaining('Ready to watch!'), findsOneWidget);
  });

  testWidgets('ChatPanel renders floating-fade overlay in fullscreen', (
    WidgetTester tester,
  ) async {
    var hideCalled = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Stack(
            children: [
              const Positioned.fill(child: ColoredBox(color: Colors.black)),
              ChatPanel(
                layoutMode: ChatLayoutMode.floatingFade,
                messages: sampleMessages,
                typingNames: const [],
                floatingVisible: true,
                onToggleFloating: () => hideCalled = true,
                onSendMessage: (_) {},
                onTypingChanged: (_) {},
              ),
            ],
          ),
        ),
      ),
    );

    expect(find.text('Alice: Ready to watch!'), findsOneWidget);
    await tester.tap(find.byTooltip('Hide chat (C)'));
    expect(hideCalled, isTrue);
  });

  testWidgets('ChatPanel keeps focus in composer after sending via Send button or Enter', (
    WidgetTester tester,
  ) async {
    final sent = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ChatPanel(
            layoutMode: ChatLayoutMode.docked,
            messages: const [],
            typingNames: const [],
            onSendMessage: sent.add,
            onTypingChanged: (_) {},
          ),
        ),
      ),
    );

    final fieldFinder = find.byType(TextField);
    await tester.tap(fieldFinder);
    await tester.pump();
    expect(tester.widget<TextField>(fieldFinder).focusNode?.hasFocus, isTrue);

    await tester.enterText(fieldFinder, 'First message');
    await tester.tap(find.byIcon(Icons.send));
    await tester.pump();
    expect(sent, ['First message']);
    expect(tester.widget<TextField>(fieldFinder).focusNode?.hasFocus, isTrue);

    await tester.enterText(fieldFinder, 'Second message');
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pump();
    expect(sent, ['First message', 'Second message']);
    expect(tester.widget<TextField>(fieldFinder).focusNode?.hasFocus, isTrue);
  });
}
