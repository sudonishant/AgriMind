import 'package:flutter_test/flutter_test.dart';
import 'package:agrimind_v2/models/pi_event.dart';

void main() {
  group('PiEvent', () {
    test('parses journal data without assuming command success', () {
      final event = PiEvent.fromJson({
        'timestamp': '2026-10-26T12:30:00Z',
        'event': 'pump_command',
        'accepted': false,
        'reason': 'start_rejected_hardware_not_configured',
        'request_id': 'req-1',
      });
      expect(event.timestamp, isNotNull);
      expect(event.event, 'pump_command');
      expect(event.accepted, isFalse);
      expect(event.reason, contains('hardware'));
      expect(event.requestId, 'req-1');
    });

    test('uses safe labels for missing fields', () {
      final event = PiEvent.fromJson(const {});
      expect(event.event, 'Event');
      expect(event.reason, 'No detail provided');
      expect(event.accepted, isFalse);
    });
  });
}
