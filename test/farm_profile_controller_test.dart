import 'package:flutter_test/flutter_test.dart';
import 'package:agrimind_v2/controllers/farm_profile_controller.dart';

void main() {
  group('FarmProfile migration and multi-field storage', () {
    test('migrates a v2.1 single-field profile', () {
      final profile = FarmProfile.fromJson(<String, dynamic>{
        'name': 'North plot',
        'crop': 'Wheat',
        'areaAcres': '2.5',
        'location': 'Pune',
      });

      expect(profile.allFields, hasLength(1));
      expect(profile.activeField.id, 'field-default');
      expect(profile.activeField.name, 'North plot');
      expect(profile.activeField.crop, 'Wheat');
    });

    test('round-trips several fields and keeps the selected field', () {
      final fields = <FarmField>[
        const FarmField(
          id: 'field-1',
          name: 'North plot',
          crop: 'Wheat',
          location: 'Pune',
          latitude: 18.52,
          longitude: 73.85,
        ),
        const FarmField(id: 'field-2', name: 'Orchard', crop: 'Mango'),
      ];
      final original =
          FarmProfile.fromFields(fields, 'field-2', setupLanguage: 'hi');
      final restored = FarmProfile.fromJson(original.toJson());

      expect(restored.allFields, hasLength(2));
      expect(restored.activeField.name, 'Orchard');
      expect(restored.setupLanguage, 'hi');
      expect(restored.allFields.first.latitude, 18.52);
    });

    test('normalizes unsupported setup languages to English', () {
      final profile = FarmProfile.fromJson(<String, dynamic>{
        'fields': <Map<String, dynamic>>[
          <String, dynamic>{'id': 'field-1', 'name': 'One'},
        ],
        'activeFieldId': 'field-1',
        'setupLanguage': 'xx',
      });
      expect(profile.setupLanguage, 'en');
    });
  });

  group('Local records', () {
    test('round-trips soil test values and chat messages', () {
      final time = DateTime(2026, 10, 27, 9, 15);
      final soil = SoilTestRecord(
        id: 'soil-1',
        fieldId: 'field-1',
        createdAt: time,
        depthCm: '20',
        ph: '6.8',
        moisturePercent: '31',
        notes: 'Lab sample',
      );
      final restoredSoil = SoilTestRecord.fromJson(soil.toJson());
      final message = LocalChatMessage(
        id: 'chat-1',
        text: 'How should I read this pH result?',
        isUser: true,
        createdAt: time,
      );
      final restoredMessage = LocalChatMessage.fromJson(message.toJson());

      expect(restoredSoil.fieldId, 'field-1');
      expect(restoredSoil.ph, '6.8');
      expect(restoredSoil.createdAt.year, 2026);
      expect(restoredMessage.text, message.text);
      expect(restoredMessage.isUser, isTrue);
    });
  });
}
