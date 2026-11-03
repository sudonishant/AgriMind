import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:camera/camera.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:agrimind_app/models/agrimind_state.dart';
import 'package:agrimind_app/services/gemini_live_service.dart';
import 'package:agrimind_app/views/gemini_live_call_view.dart';

class FakeAudio implements LiveAudio {
  @override
  Future<Stream<Uint8List>> startMicrophone() async =>
      const Stream<Uint8List>.empty();
  @override
  Future<void> startSpeaker() async {}
  @override
  Future<void> play(Uint8List pcm) async {}
  @override
  Future<void> flush() async {}
  @override
  Future<void> stop() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'offline screen starts with camera off and requires explicit consent',
    (tester) async {
      tester.view.physicalSize = const Size(320, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final state = AgriMindState();
      final service = GeminiLiveService(state: state, audio: FakeAudio());
      await tester.pumpWidget(
        MaterialApp(
          home: GeminiLiveCallView(state: state, service: service),
        ),
      );
      expect(
        find.text('तैयार नहीं — शुरू करने से पहले सहमति दें'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('cameraButton')), findsNothing);
      expect(find.byKey(const Key('freeTierNotice')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.byKey(const Key('consentCheck')));
      await tester.tap(find.byKey(const Key('consentCheck')));
      await tester.pump();
      expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('startCall')))
            .onPressed,
        isNotNull,
      );
      expect(tester.takeException(), isNull);
      service.dispose();
    },
  );
  testWidgets('camera remains absent in offline state', (tester) async {
    final state = AgriMindState();
    final service = GeminiLiveService(state: state, audio: FakeAudio());
    await tester.pumpWidget(
      MaterialApp(
        home: GeminiLiveCallView(state: state, service: service),
      ),
    );
    expect(find.byType(CameraPreview), findsNothing);
    expect(find.byKey(const Key('cameraConsent')), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    service.dispose();
  });
}
