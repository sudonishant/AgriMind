import 'dart:convert';
import 'dart:async';

import 'package:http/http.dart' as http;

class WeatherServiceException implements Exception {
  final String message;
  const WeatherServiceException(this.message);

  @override
  String toString() => message;
}

class WeatherHourlyPoint {
  final String time;
  final double tempC;
  final int humidity;
  final int rainProbPercent;
  final double rainMm;

  WeatherHourlyPoint({
    required this.time,
    required this.tempC,
    required this.humidity,
    required this.rainProbPercent,
    required this.rainMm,
  });
}

class WeatherForecastResult {
  final String city;
  final String region;
  final double latitude;
  final double longitude;
  final double currentTempC;
  final int currentHumidity;
  final String condition;
  final int maxRainProbability72h;
  final double totalRainMm72h;
  final String providerSource;
  final List<WeatherHourlyPoint> timeline72h;

  WeatherForecastResult({
    required this.city,
    required this.region,
    required this.latitude,
    required this.longitude,
    required this.currentTempC,
    required this.currentHumidity,
    required this.condition,
    required this.maxRainProbability72h,
    required this.totalRainMm72h,
    required this.providerSource,
    required this.timeline72h,
  });
}

/// Retrieves provider-backed forecast data through the AgriMind backend.
/// No IP-location guess or synthetic weather fallback is used.
class WeatherService {
  static String _baseUrl = '';
  static String _apiKey = '';
  static http.Client _client = http.Client();
  static const Duration _timeout = Duration(seconds: 12);

  /// Called by the settings/state layer after reading the HTTPS URL and
  /// user/gateway-scoped API key from device storage.
  static void configure({
    required String baseUrl,
    required String apiKey,
    http.Client? client,
  }) {
    _baseUrl = baseUrl.trim();
    _apiKey = apiKey.trim();
    if (client != null) _client = client;
  }

  static Uri _endpoint({
    required double latitude,
    required double longitude,
    String? city,
  }) {
    final base = Uri.tryParse(_baseUrl);
    if (base == null ||
        base.scheme != 'https' ||
        base.host.isEmpty ||
        base.userInfo.isNotEmpty) {
      throw const WeatherServiceException(
        'Weather is not configured. Set the HTTPS AgriMind backend URL in app settings.',
      );
    }
    if (_apiKey.isEmpty) {
      throw const WeatherServiceException(
        'Weather is not configured. Set the backend API key in secure app settings.',
      );
    }
    final prefix = base.path.replaceFirst(RegExp(r'/+$'), '');
    return base.replace(
      path: '$prefix/api/weather',
      queryParameters: {
        'latitude': latitude.toString(),
        'longitude': longitude.toString(),
        if (city?.trim().isNotEmpty ?? false) 'city': city!.trim(),
      },
      fragment: null,
    );
  }

  Future<WeatherForecastResult> fetchRealWeather({
    double? manualLat,
    double? manualLon,
    String? manualCity,
  }) async {
    if (manualLat == null || manualLon == null) {
      throw const WeatherServiceException(
        'Weather is unavailable because no verified field location was provided. Set latitude and longitude first.',
      );
    }
    if (!manualLat.isFinite ||
        manualLat < -90 ||
        manualLat > 90 ||
        !manualLon.isFinite ||
        manualLon < -180 ||
        manualLon > 180) {
      throw const WeatherServiceException(
        'Invalid field location. Latitude must be −90…90 and longitude −180…180.',
      );
    }

    final uri = _endpoint(
      latitude: manualLat,
      longitude: manualLon,
      city: manualCity,
    );
    try {
      final response = await _client
          .get(
            uri,
            headers: {'X-API-Key': _apiKey, 'Accept': 'application/json'},
          )
          .timeout(_timeout);
      if (response.statusCode == 401 || response.statusCode == 403) {
        throw const WeatherServiceException(
          'The AgriMind backend rejected its API key. Check secure app settings.',
        );
      }
      if (response.statusCode == 404) {
        throw const WeatherServiceException(
          'The weather proxy endpoint is unavailable on this backend.',
        );
      }
      if (response.statusCode != 200) {
        throw WeatherServiceException(
          _httpError(response.statusCode, response.body),
        );
      }

      final data = jsonDecode(utf8.decode(response.bodyBytes));
      if (data is! Map<String, dynamic>) {
        throw const WeatherServiceException(
          'Weather provider returned an invalid response.',
        );
      }
      if (data['available'] != true) {
        throw WeatherServiceException(
          _detail(data['detail'] ?? data['message'] ?? data['code']) ??
              'Weather forecast is unavailable.',
        );
      }

      final latitude = _number(data, 'latitude');
      final longitude = _number(data, 'longitude');
      if (latitude < -90 ||
          latitude > 90 ||
          longitude < -180 ||
          longitude > 180) {
        throw const WeatherServiceException(
          'Weather backend returned invalid coordinates.',
        );
      }
      final humidity = _integer(data, 'current_humidity');
      final probability = _integer(data, 'max_rain_probability_72h');
      final totalRain = _number(data, 'total_rain_mm_72h');
      final currentTemp = _number(data, 'current_temp_c');
      if (currentTemp < -100 ||
          currentTemp > 70 ||
          humidity < 0 ||
          humidity > 100 ||
          probability < 0 ||
          probability > 100 ||
          totalRain < 0 ||
          totalRain > 144000) {
        throw const WeatherServiceException(
          'Weather backend returned out-of-range forecast values.',
        );
      }

      final rawTimeline = data['timeline_72h'];
      if (rawTimeline is! List) {
        throw const WeatherServiceException(
          'Weather backend did not return a forecast timeline.',
        );
      }
      final timeline = rawTimeline
          .map((dynamic rawPoint) {
            if (rawPoint is! Map<String, dynamic>) {
              throw const WeatherServiceException(
                'Weather backend returned an invalid forecast sample.',
              );
            }
            final pointHumidity = _integer(rawPoint, 'humidity');
            final pointProbability = _integer(
              rawPoint,
              'rain_probability_percent',
            );
            final temp = _number(rawPoint, 'temp_c');
            final rain = _number(rawPoint, 'rain_mm');
            if (temp < -100 ||
                temp > 70 ||
                pointHumidity < 0 ||
                pointHumidity > 100 ||
                pointProbability < 0 ||
                pointProbability > 100 ||
                rain < 0 ||
                rain > 2000) {
              throw const WeatherServiceException(
                'Weather backend returned out-of-range hourly values.',
              );
            }
            return WeatherHourlyPoint(
              time: _string(rawPoint, 'time'),
              tempC: temp,
              humidity: pointHumidity,
              rainProbPercent: pointProbability,
              rainMm: rain,
            );
          })
          .toList(growable: false);
      if (timeline.isEmpty) {
        throw const WeatherServiceException(
          'Weather backend returned no forecast samples.',
        );
      }

      return WeatherForecastResult(
        city: _string(data, 'city'),
        region: (data['region'] as String?) ?? '',
        latitude: latitude,
        longitude: longitude,
        currentTempC: currentTemp,
        currentHumidity: humidity,
        condition: _string(data, 'condition'),
        maxRainProbability72h: probability,
        totalRainMm72h: totalRain,
        providerSource: _string(data, 'source'),
        timeline72h: timeline,
      );
    } on WeatherServiceException {
      rethrow;
    } on TimeoutException {
      throw const WeatherServiceException(
        'Weather request timed out. Please try again.',
      );
    } on http.ClientException {
      throw const WeatherServiceException(
        'Could not connect to the AgriMind weather service. Check your internet connection.',
      );
    } on FormatException {
      throw const WeatherServiceException(
        'Weather service returned malformed data.',
      );
    } catch (error) {
      if (error.toString().contains('TimeoutException')) {
        throw const WeatherServiceException(
          'Weather request timed out. Please try again.',
        );
      }
      throw const WeatherServiceException(
        'Weather request failed. Please try again later.',
      );
    }
  }

  static String? _detail(dynamic detail) {
    if (detail is String && detail.trim().isNotEmpty) return detail.trim();
    if (detail is Map) {
      final message = detail['message'] ?? detail['code'];
      if (message is String && message.trim().isNotEmpty) return message.trim();
    }
    return null;
  }

  static String _httpError(int statusCode, String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map) {
        final message = _detail(
          decoded['detail'] ?? decoded['message'] ?? decoded['code'],
        );
        if (message != null) return message;
      }
    } catch (_) {}
    if (statusCode == 503) {
      return 'Weather forecast service is not configured on the AgriMind backend.';
    }
    return 'Weather request failed (HTTP $statusCode).';
  }

  static num _requiredNum(Map<dynamic, dynamic> data, String key) {
    final value = data[key];
    if (value is! num || !value.toDouble().isFinite) {
      throw WeatherServiceException(
        'Weather service omitted or returned invalid "$key".',
      );
    }
    return value;
  }

  static double _number(Map<dynamic, dynamic> data, String key) =>
      _requiredNum(data, key).toDouble();
  static int _integer(Map<dynamic, dynamic> data, String key) {
    final value = _requiredNum(data, key);
    if (value.toInt() != value) {
      throw WeatherServiceException(
        'Weather service returned a non-integer value for "$key".',
      );
    }
    return value.toInt();
  }

  static String _string(Map<dynamic, dynamic> data, String key) {
    final value = data[key];
    if (value is! String || value.trim().isEmpty) {
      throw WeatherServiceException(
        'Weather service omitted or returned invalid "$key".',
      );
    }
    return value.trim();
  }
}
