import 'package:flutter_test/flutter_test.dart';
import 'package:agrimind_v2/services/pi_api_client.dart';

void main() {
  group('Pi endpoint validation', () {
    test('normalizes HTTPS origins', () {
      expect(PiApiClient.normalizeEndpoint('https://pi.example.org/'),
          'https://pi.example.org');
    });

    test('permits private IPv4 and .local HTTP only', () {
      expect(PiApiClient.normalizeEndpoint('http://192.168.1.25:8080'),
          'http://192.168.1.25:8080');
      expect(PiApiClient.normalizeEndpoint('http://agrimind-pi.local'),
          'http://agrimind-pi.local');
    });

    test('rejects public HTTP and URLs with embedded credentials/query', () {
      expect(() => PiApiClient.normalizeEndpoint('http://example.org'),
          throwsFormatException);
      expect(
          () =>
              PiApiClient.normalizeEndpoint('https://user:pass@pi.example.org'),
          throwsFormatException);
      expect(
          () => PiApiClient.normalizeEndpoint('https://pi.example.org?token=x'),
          throwsFormatException);
    });

    test('requires a server origin, not an API path', () {
      expect(() => PiApiClient.normalizeEndpoint('https://pi.example.org/api'),
          throwsFormatException);
    });
  });
}
