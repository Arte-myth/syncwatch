import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncwatch/core/protocol/protocol_models.dart';
import 'package:syncwatch/features/voice/voice_controller.dart';
import 'package:syncwatch/features/voice/voice_controls_bar.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('VoiceController', () {
    test('auto-ducks movie volume while speaking and restores after silence',
        () async {
      var movieVol = 100.0;
      final ctrl = VoiceController(
        getMovieVolume: () => movieVol,
        setMovieVolume: (v) async => movieVol = v,
      );
      addTearDown(ctrl.dispose);

      ctrl.handleSpeakersChangedForTest({'peer-1'});
      expect(ctrl.state.isDucking, isTrue);
      expect(movieVol, closeTo(35.0, 0.1));

      ctrl.handleSpeakersChangedForTest(const {});
      // Wait for 450 ms debounce to restore volume.
      await Future<void>.delayed(const Duration(milliseconds: 520));
      expect(ctrl.state.isDucking, isFalse);
      expect(movieVol, closeTo(100.0, 0.1));
    });

    test('does not duck when autoDuckEnabled is false', () async {
      var movieVol = 90.0;
      final ctrl = VoiceController(
        getMovieVolume: () => movieVol,
        setMovieVolume: (v) async => movieVol = v,
      );
      addTearDown(ctrl.dispose);

      ctrl.updatePreferences(autoDuckEnabled: false);
      ctrl.handleSpeakersChangedForTest({'peer-1'});
      expect(ctrl.state.isDucking, isFalse);
      expect(movieVol, closeTo(90.0, 0.1));
    });

    test('maps push-to-talk hotkey labels cleanly', () {
      expect(VoiceController.keyForLabel('T'), LogicalKeyboardKey.keyT);
      expect(VoiceController.keyForLabel('v'), LogicalKeyboardKey.keyV);
      expect(VoiceController.keyForLabel('G'), LogicalKeyboardKey.keyG);
      expect(VoiceController.keyForLabel('B'), LogicalKeyboardKey.keyB);
      expect(VoiceController.keyForLabel('Alt'), LogicalKeyboardKey.altLeft);
    });

    test('syncs mute state to server callback and supports push-to-talk',
        () async {
      bool? lastMuted;
      bool? lastSpeaking;
      final ctrl = VoiceController(
        onSyncVoiceStatus: ({bool? muted, bool? speaking}) {
          if (muted != null) lastMuted = muted;
          if (speaking != null) lastSpeaking = speaking;
        },
      );
      addTearDown(ctrl.dispose);

      await ctrl.setMuted(false);
      expect(ctrl.state.muted, isFalse);
      expect(lastMuted, isFalse);

      await ctrl.setPushToTalk(true);
      expect(ctrl.state.pushToTalk, isTrue);
      expect(ctrl.state.muted, isTrue);
      expect(lastMuted, isTrue);
      expect(lastSpeaking, isFalse);
    });

    test('headphone tip persistence shows once per install', () async {
      SharedPreferences.setMockInitialValues({});
      expect(await VoiceController.shouldShowHeadphonesTip(), isTrue);
      await VoiceController.markHeadphonesTipShown();
      expect(await VoiceController.shouldShowHeadphonesTip(), isFalse);
    });
  });

  group('VoiceControlsBar widget', () {
    testWidgets('shows Join Voice button with >=48dp touch target',
        (tester) async {
      var joined = false;
      final ctrl = VoiceController();
      addTearDown(ctrl.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: VoiceControlsBar(
              controller: ctrl,
              members: const [
                MemberInfo(
                  id: 'm1',
                  displayName: 'Host',
                  color: '#6C63FF',
                  role: 'host',
                ),
              ],
              localMemberId: 'm1',
              onJoinVoice: () => joined = true,
            ),
          ),
        ),
      );

      final btn = find.byKey(const Key('voice_join_button'));
      expect(btn, findsOneWidget);
      expect(tester.getSize(btn).height, greaterThanOrEqualTo(48));

      await tester.tap(btn);
      expect(joined, isTrue);
    });
  });
}
