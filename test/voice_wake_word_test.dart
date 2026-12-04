import 'package:flutter_test/flutter_test.dart';
import 'package:agrimind_v2/services/voice_assistant_service.dart';

void main() {
  group('AgriMind wake-word extraction', () {
    test('matches the wake word with and without a prefix', () {
      expect(extractAgriMindWakeCommand('AgriMind pump on'), 'pump on');
      expect(extractAgriMindWakeCommand('Hey AgriMind status'), 'status');
      expect(extractAgriMindWakeCommand('OK AgriMind, motor band karo'),
          'motor band karo');
    });

    test('tolerates common Hindi speech-to-text mis-hearings', () {
      expect(extractAgriMindWakeCommand('antimind pump on'), 'pump on');
      expect(extractAgriMindWakeCommand('agri mind scan'), 'scan');
    });

    test('returns an empty command when only the wake word is spoken', () {
      expect(extractAgriMindWakeCommand('Hey AgriMind'), '');
    });

    test('ignores speech without the wake word', () {
      expect(extractAgriMindWakeCommand('pump on karo'), isNull);
      expect(extractAgriMindWakeCommand(''), isNull);
      expect(extractAgriMindWakeCommand('   '), isNull);
    });

    test('is case insensitive', () {
      expect(extractAgriMindWakeCommand('AGRIMIND STATUS'), 'STATUS');
    });
  });
}
