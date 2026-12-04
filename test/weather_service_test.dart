import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:agrimind_v2/services/weather_service.dart';

/// Minimal HttpClient stand-in: only the members WeatherService actually uses.
class _FakeHttpClient implements HttpClient {
  _FakeHttpClient(this._handler);

  final _FakeResponse Function(Uri uri) _handler;
  final List<Uri> requested = <Uri>[];

  @override
  Future<HttpClientRequest> getUrl(Uri url) async {
    requested.add(url);
    return _FakeRequest(_handler(url));
  }

  @override
  void close({bool force = false}) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeRequest implements HttpClientRequest {
  _FakeRequest(this._response);

  final _FakeResponse _response;

  @override
  bool followRedirects = true;

  @override
  HttpHeaders get headers => _FakeHeaders();

  @override
  Future<HttpClientResponse> close() async => _response;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeHeaders implements HttpHeaders {
  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeResponse extends Stream<Uint8List> implements HttpClientResponse {
  _FakeResponse(this.statusCode, this.body);

  @override
  final int statusCode;
  final String body;

  @override
  StreamSubscription<Uint8List> listen(
    void Function(Uint8List event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    return Stream<Uint8List>.fromIterable(
            <Uint8List>[Uint8List.fromList(utf8.encode(body))])
        .listen(onData, onError: onError, onDone: onDone, cancelOnError: cancelOnError);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _geocode = <String, dynamic>{
  'results': <Map<String, dynamic>>[
    <String, dynamic>{
      'name': 'Patna',
      'latitude': 25.6,
      'longitude': 85.1,
      'country': 'India',
      'admin1': 'Bihar',
      'timezone': 'Asia/Kolkata',
    },
  ],
};

const _forecast = <String, dynamic>{
  'timezone': 'Asia/Kolkata',
  'current': <String, dynamic>{
    'temperature_2m': 31.5,
    'apparent_temperature': 35.0,
    'relative_humidity_2m': 62,
    'precipitation': 0.0,
    'wind_speed_10m': 8.4,
    'weather_code': 2,
  },
  'daily': <String, dynamic>{
    'time': <String>['2026-12-04', '2026-12-05'],
    'temperature_2m_max': <double>[32.0, 30.0],
    'temperature_2m_min': <double>[21.0, 20.0],
    'precipitation_probability_max': <int>[10, 40],
  },
};

void main() {
  group('WeatherService', () {
    test('parses a real forecast into location, current and daily values', () async {
      final client = _FakeHttpClient((uri) => uri.host.contains('geocoding')
          ? _FakeResponse(200, jsonEncode(_geocode))
          : _FakeResponse(200, jsonEncode(_forecast)));
      final service = WeatherService(client: client);

      final result = await service.fetchForecast('Patna');

      expect(result.location.name, 'Patna');
      expect(result.location.displayName, 'Patna, Bihar, India');
      expect(result.current.temperature, 31.5);
      expect(result.current.weatherCode, 2);
      expect(result.daily, hasLength(2));
      expect(result.daily.first.temperatureMax, 32.0);
      expect(result.daily.last.precipitationProbability, 40);
      expect(result.timezone, 'Asia/Kolkata');
      expect(client.requested, hasLength(2));
      service.close();
    });

    test('rejects an empty place name without any network call', () async {
      final client = _FakeHttpClient((_) => _FakeResponse(200, '{}'));
      final service = WeatherService(client: client);
      await expectLater(
        service.fetchForecast('   '),
        throwsA(isA<WeatherServiceException>().having(
            (e) => e.kind, 'kind', WeatherServiceErrorKind.invalidInput)),
      );
      expect(client.requested, isEmpty);
      service.close();
    });

    test('reports HTTP failures with the upstream status code', () async {
      final client = _FakeHttpClient((_) => _FakeResponse(500, 'boom'));
      final service = WeatherService(client: client);
      await expectLater(
        service.fetchForecast('Patna'),
        throwsA(isA<WeatherServiceException>()
            .having((e) => e.kind, 'kind', WeatherServiceErrorKind.http)
            .having((e) => e.statusCode, 'statusCode', 500)),
      );
      service.close();
    });

    test('reports malformed JSON as an invalid response', () async {
      final client = _FakeHttpClient((_) => _FakeResponse(200, 'not-json'));
      final service = WeatherService(client: client);
      await expectLater(
        service.fetchForecast('Patna'),
        throwsA(isA<WeatherServiceException>().having(
            (e) => e.kind, 'kind', WeatherServiceErrorKind.invalidResponse)),
      );
      service.close();
    });

    test('reports an unknown place instead of inventing coordinates', () async {
      final client = _FakeHttpClient(
          (_) => _FakeResponse(200, jsonEncode(<String, dynamic>{'results': []})));
      final service = WeatherService(client: client);
      await expectLater(
        service.fetchForecast('Nowhereville'),
        throwsA(isA<WeatherServiceException>().having(
            (e) => e.kind, 'kind', WeatherServiceErrorKind.invalidResponse)),
      );
      service.close();
    });

    test('rejects daily arrays with inconsistent lengths', () async {
      final broken = <String, dynamic>{
        'timezone': 'Asia/Kolkata',
        'current': _forecast['current'],
        'daily': <String, dynamic>{
          'time': <String>['2026-12-04', '2026-12-05'],
          'temperature_2m_max': <double>[32.0],
          'temperature_2m_min': <double>[21.0, 20.0],
          'precipitation_probability_max': <int>[10, 40],
        },
      };
      final client = _FakeHttpClient((uri) => uri.host.contains('geocoding')
          ? _FakeResponse(200, jsonEncode(_geocode))
          : _FakeResponse(200, jsonEncode(broken)));
      final service = WeatherService(client: client);
      await expectLater(
        service.fetchForecast('Patna'),
        throwsA(isA<WeatherServiceException>().having(
            (e) => e.kind, 'kind', WeatherServiceErrorKind.invalidResponse)),
      );
      service.close();
    });
  });
}
