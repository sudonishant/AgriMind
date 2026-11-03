import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:agrimind_app/services/ai_service.dart';
import 'package:agrimind_app/services/weather_service.dart';

const _chatSuccess = {'answer': 'Check the underside of several leaves first.'};
const _weatherSuccess = {
  'available': true,
  'source': 'WeatherAPI',
  'city': 'Ranchi',
  'region': 'Jharkhand',
  'latitude': 23.36,
  'longitude': 85.33,
  'current_temp_c': 26.0,
  'current_humidity': 60,
  'condition': 'Partly cloudy',
  'max_rain_probability_72h': 40,
  'total_rain_mm_72h': 4.2,
  'timeline_72h': [
    {
      'time': '2026-10-22T09:00:00',
      'temp_c': 25.0,
      'humidity': 61,
      'rain_probability_percent': 10,
      'rain_mm': 0.0,
    },
    {
      'time': '2026-10-22T10:00:00',
      'temp_c': 26.5,
      'humidity': 59,
      'rain_probability_percent': 40,
      'rain_mm': 4.2,
    },
  ],
};

http.Response _json(Map<String, dynamic> body, {int status = 200}) =>
    http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json'},
    );

void main() {
  group('AgriMind backend service integration', () {
    test(
      'chat sends the contract fields and parses a nonempty answer',
      () async {
        var calls = 0;
        AiService.configure(
          baseUrl: 'https://api.example.test',
          apiKey: 'gateway-key',
          client: MockClient((request) async {
            calls++;
            expect(request.method, 'POST');
            expect(request.url.path, '/api/ai/chat');
            expect(request.headers['X-API-Key'], 'gateway-key');
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            expect(body, {
              'prompt': 'How to inspect blight?',
              'context': 'tomato field',
              'language': 'hi',
            });
            return _json(_chatSuccess);
          }),
        );

        final answer = await AiService.chatWithAgriMind(
          prompt: '  How to inspect blight? ',
          currentContext: 'tomato field',
          isHindi: true,
        );
        expect(answer, 'Check the underside of several leaves first.');
        expect(calls, 1);
      },
    );

    test('chat rejects unavailable and malformed backend responses', () async {
      AiService.configure(
        baseUrl: 'https://api.example.test',
        apiKey: 'gateway-key',
        client: MockClient(
          (_) async => _json({
            'detail': {
              'code': 'SERVICE_UNAVAILABLE',
              'message': 'OpenRouter not configured',
            },
          }, status: 503),
        ),
      );
      await expectLater(
        AiService.chatWithAgriMind(
          prompt: 'question',
          currentContext: '',
          isHindi: false,
        ),
        throwsA(
          isA<AiServiceException>().having(
            (e) => e.message,
            'message',
            contains('not configured'),
          ),
        ),
      );

      AiService.configure(
        baseUrl: 'https://api.example.test',
        apiKey: 'gateway-key',
        client: MockClient((_) async => _json({'answer': '  '})),
      );
      await expectLater(
        AiService.chatWithAgriMind(
          prompt: 'question',
          currentContext: '',
          isHindi: false,
        ),
        throwsA(
          isA<AiServiceException>().having(
            (e) => e.message,
            'message',
            contains('empty or invalid'),
          ),
        ),
      );
    });

    test('chat validates prompt locally before making a request', () async {
      var called = false;
      AiService.configure(
        baseUrl: 'https://api.example.test',
        apiKey: 'gateway-key',
        client: MockClient((_) async {
          called = true;
          return _json(_chatSuccess);
        }),
      );
      await expectLater(
        AiService.chatWithAgriMind(
          prompt: '   ',
          currentContext: '',
          isHindi: false,
        ),
        throwsA(isA<AiServiceException>()),
      );
      expect(called, isFalse);
    });

    test(
      'weather parses the backend response and encodes requested coordinates',
      () async {
        WeatherService.configure(
          baseUrl: 'https://api.example.test/root/',
          apiKey: 'gateway-key',
          client: MockClient((request) async {
            expect(request.method, 'GET');
            expect(request.url.path, '/root/api/weather');
            expect(request.url.queryParameters['latitude'], '23.36');
            expect(request.url.queryParameters['longitude'], '85.33');
            expect(request.url.queryParameters['city'], 'Ranchi');
            expect(request.headers['X-API-Key'], 'gateway-key');
            return _json(_weatherSuccess);
          }),
        );

        final result = await WeatherService().fetchRealWeather(
          manualLat: 23.36,
          manualLon: 85.33,
          manualCity: 'Ranchi',
        );
        expect(result.providerSource, 'WeatherAPI');
        expect(result.city, 'Ranchi');
        expect(result.currentHumidity, 60);
        expect(result.timeline72h, hasLength(2));
        expect(result.timeline72h.last.rainProbPercent, 40);
      },
    );

    test('weather unavailable and out-of-range payloads fail closed', () async {
      WeatherService.configure(
        baseUrl: 'https://api.example.test',
        apiKey: 'gateway-key',
        client: MockClient(
          (_) async => _json({
            'detail': {
              'code': 'SERVICE_UNAVAILABLE',
              'message': 'WeatherAPI not configured',
            },
          }, status: 503),
        ),
      );
      await expectLater(
        WeatherService().fetchRealWeather(manualLat: 23, manualLon: 85),
        throwsA(
          isA<WeatherServiceException>().having(
            (e) => e.message,
            'message',
            contains('not configured'),
          ),
        ),
      );

      final invalid = Map<String, dynamic>.from(_weatherSuccess)
        ..['current_humidity'] = 145;
      WeatherService.configure(
        baseUrl: 'https://api.example.test',
        apiKey: 'gateway-key',
        client: MockClient((_) async => _json(invalid)),
      );
      await expectLater(
        WeatherService().fetchRealWeather(manualLat: 23, manualLon: 85),
        throwsA(
          isA<WeatherServiceException>().having(
            (e) => e.message,
            'message',
            contains('out-of-range'),
          ),
        ),
      );
    });

    test(
      'weather rejects invalid coordinates before requesting the server',
      () async {
        var called = false;
        WeatherService.configure(
          baseUrl: 'https://api.example.test',
          apiKey: 'gateway-key',
          client: MockClient((_) async {
            called = true;
            return _json(_weatherSuccess);
          }),
        );
        await expectLater(
          WeatherService().fetchRealWeather(manualLat: 91, manualLon: 85),
          throwsA(isA<WeatherServiceException>()),
        );
        expect(called, isFalse);
      },
    );

    test(
      'leaf upload sends actual image multipart and parses cautious diagnosis',
      () async {
        final directory = await Directory.systemTemp.createTemp(
          'agrimind-leaf-test',
        );
        addTearDown(() => directory.delete(recursive: true));
        final image = File('${directory.path}/leaf.jpg');
        final bytes = Uint8List.fromList([0xff, 0xd8, 0xff, 0xe0, 1, 2, 3]);
        await image.writeAsBytes(bytes);
        http.BaseRequest? sentRequest;
        AiService.configure(
          baseUrl: 'https://api.example.test',
          apiKey: 'gateway-key',
          client: MockClient((request) async {
            sentRequest = request;
            return _json({
              'diagnosed': true,
              'analysis': 'Possible fungal spots; inspect more leaves and seek local confirmation.',
              'disease': null,
              'confidence': null,
              'severity': null,
              'recommendations': [],
              'model': 'vision-model',
              'caveat': 'AI visual suggestions are not a confirmed diagnosis.',
            });
          }),
        );
        final result = await AiService.analyzeImage(
          imagePath: image.path,
          fileName: image.path,
          crop: 'Tomato',
          context: 'north plot',
          isHindi: false,
        );
        expect(sentRequest, isA<http.Request>());
        final request = sentRequest! as http.Request;
        expect(request.url.path, '/api/leaf/diagnose');
        expect(request.headers['X-API-Key'], 'gateway-key');
        expect(
          request.headers['content-type'],
          startsWith('multipart/form-data; boundary='),
        );
        final body = latin1.decode(request.bodyBytes);
        expect(body, contains('name="crop"'));
        expect(body, contains('Tomato'));
        expect(body, contains('name="context"'));
        expect(body, contains('north plot'));
        expect(body, contains('name="language"'));
        expect(body, contains('name="image"; filename="leaf.jpg"'));
        expect(body, contains('content-type: image/jpeg'));
        expect(request.bodyBytes, containsAll(bytes));
        expect(result['success'], isTrue);
        expect(result['analysis'], contains('Possible fungal spots'));
        expect(result['confidence'], isNull);
        expect(result['caveat'], contains('not a confirmed diagnosis'));
      },
    );

    test('leaf upload enforces type and size before any request', () async {
      final directory = await Directory.systemTemp.createTemp(
        'agrimind-invalid-leaf-test',
      );
      addTearDown(() => directory.delete(recursive: true));
      final image = File('${directory.path}/leaf.bmp')
        ..writeAsBytesSync([1, 2, 3]);
      var called = false;
      AiService.configure(
        baseUrl: 'https://api.example.test',
        apiKey: 'gateway-key',
        client: MockClient((_) async {
          called = true;
          return _json({'diagnosed': false});
        }),
      );
      await expectLater(
        AiService.analyzeImage(
          imagePath: image.path,
          fileName: image.path,
          crop: 'Wheat',
          context: '',
          isHindi: false,
        ),
        throwsA(
          isA<AiServiceException>().having(
            (e) => e.message,
            'message',
            contains('not supported'),
          ),
        ),
      );
      expect(called, isFalse);
    });
  });
}
