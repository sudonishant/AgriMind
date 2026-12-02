import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// The category of failure reported by [WeatherServiceException].
enum WeatherServiceErrorKind {
  invalidInput,
  timeout,
  http,
  invalidResponse,
}

/// A failure while resolving a place or loading its forecast.
class WeatherServiceException implements Exception {
  const WeatherServiceException(
    this.kind,
    this.message, {
    this.statusCode,
    this.uri,
    this.cause,
  });

  final WeatherServiceErrorKind kind;
  final String message;
  final int? statusCode;
  final Uri? uri;
  final Object? cause;

  @override
  String toString() => 'WeatherServiceException: $message';
}

/// A geocoded place returned by Open-Meteo.
class WeatherLocation {
  const WeatherLocation({
    required this.name,
    required this.latitude,
    required this.longitude,
    this.country,
    this.admin1,
    this.timezone,
  });

  final String name;
  final double latitude;
  final double longitude;
  final String? country;
  final String? admin1;
  final String? timezone;

  String get displayName => <String?>[name, admin1, country]
      .whereType<String>()
      .where((part) => part.isNotEmpty)
      .join(', ');
}

/// Current weather measurements for a [WeatherLocation].
class WeatherCurrent {
  const WeatherCurrent({
    required this.temperature,
    required this.apparentTemperature,
    required this.humidity,
    required this.precipitation,
    required this.windSpeed,
    required this.weatherCode,
  });

  final double temperature;
  final double apparentTemperature;
  final double humidity;
  final double precipitation;
  final double windSpeed;
  final int weatherCode;
}

/// One day in a [WeatherForecast].
class WeatherDaily {
  const WeatherDaily({
    required this.date,
    required this.temperatureMax,
    required this.temperatureMin,
    required this.precipitationProbability,
  });

  final DateTime date;
  final double temperatureMax;
  final double temperatureMin;
  final double precipitationProbability;
}

/// A location and its current plus daily Open-Meteo forecast.
class WeatherForecast {
  const WeatherForecast({
    required this.location,
    required this.current,
    required this.daily,
    required this.timezone,
  });

  final WeatherLocation location;
  final WeatherCurrent current;
  final List<WeatherDaily> daily;
  final String timezone;
}

/// Loads weather without an API key using Open-Meteo's public HTTPS APIs.
class WeatherService {
  WeatherService({
    HttpClient? client,
    this.timeout = const Duration(seconds: 15),
  }) : _client = client ?? (HttpClient()..connectionTimeout = timeout);

  static const _geocodingEndpoint =
      'https://geocoding-api.open-meteo.com/v1/search';
  static const _forecastEndpoint = 'https://api.open-meteo.com/v1/forecast';

  final HttpClient _client;
  final Duration timeout;
  bool _isClosed = false;

  /// Resolves [placeName] and returns its current and seven-day forecast.
  Future<WeatherForecast> fetchForecast(String placeName) async {
    _ensureOpen();
    final place = placeName.trim();
    if (place.isEmpty) {
      throw const WeatherServiceException(
        WeatherServiceErrorKind.invalidInput,
        'Place name must not be empty.',
      );
    }
    if (place.length > 200) {
      throw const WeatherServiceException(
        WeatherServiceErrorKind.invalidInput,
        'Place name must be 200 characters or fewer.',
      );
    }

    final geocodingUri = Uri.parse(_geocodingEndpoint).replace(
      queryParameters: <String, String>{
        'name': place,
        'count': '1',
        'language': 'en',
        'format': 'json',
      },
    );
    final geocoding = await _getJson(geocodingUri);
    final location = _parseLocation(geocoding, geocodingUri);

    return _fetchAtLocation(location);
  }

  /// Loads a forecast for a farmer-saved field pin without reverse geocoding.
  Future<WeatherForecast> fetchForecastAtCoordinates({
    required double latitude,
    required double longitude,
    required String label,
  }) async {
    _ensureOpen();
    if (!latitude.isFinite ||
        latitude < -90 ||
        latitude > 90 ||
        !longitude.isFinite ||
        longitude < -180 ||
        longitude > 180) {
      throw const WeatherServiceException(
        WeatherServiceErrorKind.invalidInput,
        'Field coordinates are outside the valid range.',
      );
    }
    final location = WeatherLocation(
      name: label.trim().isEmpty ? 'Saved field location' : label.trim(),
      latitude: latitude,
      longitude: longitude,
    );
    return _fetchAtLocation(location);
  }

  Future<WeatherForecast> _fetchAtLocation(WeatherLocation location) async {
    final forecastUri = Uri.parse(_forecastEndpoint).replace(
      queryParameters: <String, String>{
        'latitude': location.latitude.toString(),
        'longitude': location.longitude.toString(),
        'current':
            'temperature_2m,apparent_temperature,relative_humidity_2m,precipitation,wind_speed_10m,weather_code',
        'daily':
            'temperature_2m_max,temperature_2m_min,precipitation_probability_max',
        'timezone': 'auto',
        'forecast_days': '7',
      },
    );
    final forecast = await _getJson(forecastUri);
    return _parseForecast(forecast, forecastUri, location);
  }

  Future<dynamic> _getJson(Uri uri) async {
    try {
      final request = await _client.getUrl(uri).timeout(timeout);
      request.followRedirects = false;
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final response = await request.close().timeout(timeout);
      final body = await utf8.decoder.bind(response).join().timeout(timeout);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw WeatherServiceException(
          WeatherServiceErrorKind.http,
          'Open-Meteo returned HTTP ${response.statusCode}.',
          statusCode: response.statusCode,
          uri: uri,
        );
      }
      try {
        return jsonDecode(body);
      } on FormatException catch (error) {
        throw WeatherServiceException(
          WeatherServiceErrorKind.invalidResponse,
          'Open-Meteo returned invalid JSON.',
          uri: uri,
          cause: error,
        );
      }
    } on WeatherServiceException {
      rethrow;
    } on TimeoutException catch (error) {
      throw WeatherServiceException(
        WeatherServiceErrorKind.timeout,
        'The weather request timed out.',
        uri: uri,
        cause: error,
      );
    } on SocketException catch (error) {
      throw WeatherServiceException(
        WeatherServiceErrorKind.http,
        'Could not connect to Open-Meteo.',
        uri: uri,
        cause: error,
      );
    } on HttpException catch (error) {
      throw WeatherServiceException(
        WeatherServiceErrorKind.http,
        'The weather request failed.',
        uri: uri,
        cause: error,
      );
    }
  }

  WeatherLocation _parseLocation(dynamic payload, Uri uri) {
    if (payload is! Map<String, dynamic> || payload['results'] is! List) {
      _invalidResponse('Geocoding response has no results list.', uri);
    }
    final results = payload['results'] as List<dynamic>;
    if (results.isEmpty || results.first is! Map<String, dynamic>) {
      throw WeatherServiceException(
        WeatherServiceErrorKind.invalidResponse,
        'No place was found for the requested name.',
        uri: uri,
      );
    }
    final result = results.first as Map<String, dynamic>;
    return WeatherLocation(
      name: _requiredString(result, 'name', uri),
      latitude: _requiredDouble(result, 'latitude', uri),
      longitude: _requiredDouble(result, 'longitude', uri),
      country: _optionalString(result, 'country'),
      admin1: _optionalString(result, 'admin1'),
      timezone: _optionalString(result, 'timezone'),
    );
  }

  WeatherForecast _parseForecast(
    dynamic payload,
    Uri uri,
    WeatherLocation location,
  ) {
    if (payload is! Map<String, dynamic>) {
      _invalidResponse('Forecast response is not a JSON object.', uri);
    }
    final current = payload['current'];
    final daily = payload['daily'];
    if (current is! Map<String, dynamic> || daily is! Map<String, dynamic>) {
      _invalidResponse(
          'Forecast response is missing current or daily data.', uri);
    }
    final currentData = WeatherCurrent(
      temperature: _requiredDouble(current, 'temperature_2m', uri),
      apparentTemperature:
          _requiredDouble(current, 'apparent_temperature', uri),
      humidity: _requiredDouble(current, 'relative_humidity_2m', uri),
      precipitation: _requiredDouble(current, 'precipitation', uri),
      windSpeed: _requiredDouble(current, 'wind_speed_10m', uri),
      weatherCode: _requiredInt(current, 'weather_code', uri),
    );

    final dates = _requiredList(daily, 'time', uri);
    final max = _requiredList(daily, 'temperature_2m_max', uri);
    final min = _requiredList(daily, 'temperature_2m_min', uri);
    final probability =
        _requiredList(daily, 'precipitation_probability_max', uri);
    if (dates.length != max.length ||
        dates.length != min.length ||
        dates.length != probability.length) {
      _invalidResponse('Daily forecast arrays have inconsistent lengths.', uri);
    }
    final days = <WeatherDaily>[];
    for (var index = 0; index < dates.length; index++) {
      final rawDate = dates[index];
      if (rawDate is! String) {
        _invalidResponse('Daily forecast contains an invalid date.', uri);
      }
      final date = DateTime.tryParse(rawDate);
      if (date == null) {
        _invalidResponse('Daily forecast contains an invalid date.', uri);
      }
      days.add(WeatherDaily(
        date: date,
        temperatureMax: _listDouble(max, index, 'temperature_2m_max', uri),
        temperatureMin: _listDouble(min, index, 'temperature_2m_min', uri),
        precipitationProbability: _listDouble(
            probability, index, 'precipitation_probability_max', uri),
      ));
    }
    return WeatherForecast(
      location: location,
      current: currentData,
      daily: List<WeatherDaily>.unmodifiable(days),
      timezone: _requiredString(payload, 'timezone', uri),
    );
  }

  static List<dynamic> _requiredList(
      Map<String, dynamic> data, String key, Uri uri) {
    final value = data[key];
    if (value is! List<dynamic>) {
      _invalidResponse('Forecast field "$key" is missing or invalid.', uri);
    }
    return value;
  }

  static String _requiredString(
      Map<String, dynamic> data, String key, Uri uri) {
    final value = data[key];
    if (value is! String || value.trim().isEmpty) {
      _invalidResponse('Response field "$key" is missing or invalid.', uri);
    }
    return value;
  }

  static String? _optionalString(Map<String, dynamic> data, String key) {
    final value = data[key];
    return value is String && value.trim().isNotEmpty ? value : null;
  }

  static double _requiredDouble(
      Map<String, dynamic> data, String key, Uri uri) {
    final value = data[key];
    if (value is! num || !value.isFinite) {
      _invalidResponse('Response field "$key" is missing or invalid.', uri);
    }
    return value.toDouble();
  }

  static int _requiredInt(Map<String, dynamic> data, String key, Uri uri) {
    final value = data[key];
    if (value is! num || !value.isFinite || value % 1 != 0) {
      _invalidResponse('Response field "$key" is missing or invalid.', uri);
    }
    return value.toInt();
  }

  static double _listDouble(
      List<dynamic> data, int index, String key, Uri uri) {
    final value = data[index];
    if (value is! num || !value.isFinite) {
      _invalidResponse('Forecast field "$key" contains an invalid value.', uri);
    }
    return value.toDouble();
  }

  static Never _invalidResponse(String message, Uri uri) {
    throw WeatherServiceException(
      WeatherServiceErrorKind.invalidResponse,
      message,
      uri: uri,
    );
  }

  void _ensureOpen() {
    if (_isClosed) {
      throw StateError('WeatherService has been closed.');
    }
  }

  /// Closes the underlying [HttpClient]. The operation is idempotent.
  void close() {
    if (!_isClosed) {
      _isClosed = true;
      _client.close(force: true);
    }
  }

  /// Alias for callers that use Flutter's common disposable naming.
  void dispose() => close();
}
