import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:agrimind_app/models/agrimind_state.dart';
import 'package:agrimind_app/theme/app_theme.dart';
import 'package:agrimind_app/widgets/pi_scan_view.dart';

// Genuine JPEG (16x12), used as one actual annotated-frame transport fixture.
const _jpeg =
    '/9j/4AAQSkZJRgABAQAAAQABAAD/2wBDAAYEBQYFBAYGBQYHBwYIChAKCgkJChQODwwQFxQYGBcUFhYaHSUfGhsjHBYWICwgIyYnKSopGR8tMC0oMCUoKSj/2wBDAQcHBwoIChMKChMoGhYaKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCj/wAARCAAMABADASIAAhEBAxEB/8QAHwAAAQUBAQEBAQEAAAAAAAAAAAECAwQFBgcICQoL/8QAtRAAAgEDAwIEAwUFBAQAAAF9AQIDAAQRBRIhMUEGE1FhByJxFDKBkaEII0KxwRVS0fAkM2JyggkKFhcYGRolJicoKSo0NTY3ODk6Q0RFRkdISUpTVFVWV1hZWmNkZWZnaGlqc3R1dnd4eXqDhIWGh4iJipKTlJWWl5iZmqKjpKWmp6ipqrKztLW2t7i5usLDxMXGx8jJytLT1NXW19jZ2uHi4+Tl5ufo6erx8vP09fb3+Pn6/8QAHwEAAwEBAQEBAQEBAQAAAAAAAAECAwQFBgcICQoL/8QAtREAAgECBAQDBAcFBAQAAQJ3AAECAxEEBSExBhJBUQdhcRMiMoEIFEKRobHBCSMzUvAVYnLRChYkNOEl8RcYGRomJygpKjU2Nzg5OkNERUZHSElKU1RVVldYWVpjZGVmZ2hpanN0dXZ3eHl6goOEhYaHiImKkpOUlZaXmJmaoqOkpaanqKmqsrO0tba3uLm6wsPExcbHyMnK0tPU1dbX2Nna4uPk5ebn6Onq8vP09fb3+Pn6/9oADAMBAAIRAxEAPwDh6KKK84+RP//Z';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('parser handles split chunks and renders without next boundary', () {
    final now = DateTime.utc(2026, 10, 22, 5);
    final parser = PiMjpegParser();
    final bytes = _multipart(_jpeg, now);
    final frames = <PiScanFrame>[];
    for (var i = 0; i < bytes.length; i += 7) {
      frames.addAll(
        parser.add(bytes.sublist(i, (i + 7).clamp(0, bytes.length))),
      );
    }
    expect(frames.length, 1);
    expect(frames.single.capturedAt, now);
    expect(frames.single.jpeg, base64Decode(_jpeg));
    expect(
      parser.add(_multipart(_jpeg, now.add(const Duration(seconds: 1)))).length,
      1,
    );
  });
  test('parser handles multiple consecutive frames in one chunk', () {
    final now = DateTime.utc(2026, 10, 22, 5);
    expect(
      PiMjpegParser().add([
        ..._multipart(_jpeg, now),
        ..._multipart(_jpeg, now),
      ]).length,
      2,
    );
  });
  test('parser rejects oversized buffers, frame lengths, and corrupt JPEG', () {
    final now = DateTime.utc(2026, 10, 22, 5);
    expect(
      () => PiMjpegParser().add(List.filled(1024 * 1024 + 1, 0)),
      throwsFormatException,
    );
    final oversized = ascii.encode(
      '--agrimindframe\r\nContent-Type: image/jpeg\r\nContent-Length: 999999\r\nX-Captured-At: ${now.toIso8601String()}\r\n\r\n',
    );
    expect(() => PiMjpegParser().add(oversized), throwsFormatException);
    final corrupt = _multipart(_jpeg, now);
    corrupt[corrupt.length - 3] = 0;
    expect(() => PiMjpegParser().add(corrupt), throwsFormatException);
  });

  testWidgets('does not connect on render; explicit start renders real frames', (
    tester,
  ) async {
    final now = DateTime.utc(2026, 10, 22, 5);
    var opens = 0;
    final state = _FakeState();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: Scaffold(
          body: PiScanView(
            state: state,
            isHindi: false,
            now: () => now,
            openStream: () async {
              opens++;
              return _frameResponse(_jpeg, now);
            },
          ),
        ),
      ),
    );
    expect(opens, 0, reason: 'No automatic streaming or network activity.');
    expect(find.text('Start live video scan'), findsOneWidget);
    await tester.tap(find.text('Start live video scan'));
    await tester.pump();
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(opens, 1);
    expect(find.text('Live • stream'), findsOneWidget);
    expect(find.textContaining('Frame: 2026-10-22'), findsOneWidget);
    final local = now.toLocal();
    expect(
      find.textContaining(
        '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}:00',
      ),
      findsOneWidget,
    );
    expect(find.text('YOLOX-Nano'), findsOneWidget);
    expect(
      find.textContaining('Detection boxes, labels, and confidence'),
      findsOneWidget,
    );
    expect(find.text('Stop live scan'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    state.dispose();
  });

  testWidgets('stale frame is hidden and never labeled live', (tester) async {
    final now = DateTime.utc(2026, 10, 22, 5);
    final state = _FakeState();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: Scaffold(
          body: PiScanView(
            state: state,
            isHindi: false,
            now: () => now,
            openStream: () async => _frameResponse(_jpeg, now),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Start live video scan'));
    await tester.pump();
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Live • stream'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    expect(find.text('Live • stream'), findsNothing);
    expect(find.text('Not live'), findsOneWidget);
    expect(find.text('Stale — not live'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    state.dispose();
  });

  testWidgets('stop cancels the stream; malformed framing fails closed', (
    tester,
  ) async {
    final state = _FakeState();
    final controller = StreamController<List<int>>();
    var canceled = false;
    controller.onCancel = () => canceled = true;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: Scaffold(
          body: PiScanView(
            state: state,
            isHindi: false,
            openStream: () async => _response(controller.stream),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Start live video scan'));
    await tester.pump();
    controller.add(utf8.encode('not a multipart frame'));
    await tester.pump();
    expect(find.textContaining('Pi stream stopped'), findsOneWidget);
    expect(canceled, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
    unawaited(controller.close());
    await tester.pump();
    state.dispose();
  });
}

http.StreamedResponse _frameResponse(String base64, DateTime time) {
  late StreamController<List<int>> controller;
  controller = StreamController<List<int>>(
    onListen: () {
      scheduleMicrotask(() => controller.add(_multipart(base64, time)));
    },
  );
  return _response(controller.stream);
}

http.StreamedResponse _response(Stream<List<int>> stream) =>
    http.StreamedResponse(
      stream,
      200,
      headers: const {
        'content-type': 'multipart/x-mixed-replace; boundary=agrimindframe',
      },
    );

List<int> _multipart(String base64, DateTime capturedAt) {
  final bytes = base64Decode(base64);
  final prefix =
      '--agrimindframe\r\n'
      'Content-Type: image/jpeg\r\n'
      'Content-Length: ${bytes.length}\r\n'
      'X-Captured-At: ${capturedAt.toUtc().toIso8601String()}\r\n\r\n';
  return <int>[...ascii.encode(prefix), ...bytes, ...ascii.encode('\r\n')];
}

class _FakeState extends AgriMindState {
  @override
  Future<http.StreamedResponse> authenticatedApiStream(String path) async =>
      throw StateError('Network was not expected in this test.');
}
