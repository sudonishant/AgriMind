import 'dart:async';

import 'package:geolocator/geolocator.dart';

/// A validated, real location fix returned by the operating system.
class DeviceLocationFix {
  const DeviceLocationFix({
    required this.latitude,
    required this.longitude,
    required this.accuracyMeters,
  });

  final double latitude;
  final double longitude;
  final double accuracyMeters;
}

enum DeviceLocationFailure {
  servicesDisabled,
  permissionDenied,
  permissionDeniedForever,
  timedOut,
  unavailable,
}

class DeviceLocationException implements Exception {
  const DeviceLocationException(this.failure, this.message);

  final DeviceLocationFailure failure;
  final String message;

  @override
  String toString() => message;
}

/// Narrow adapter makes permission/error handling unit-testable without a device.
abstract interface class DeviceLocationPlatform {
  Future<bool> isLocationServiceEnabled();
  Future<LocationPermission> checkPermission();
  Future<LocationPermission> requestPermission();
  Future<Position> getCurrentPosition(Duration timeout);
  Future<bool> openAppSettings();
  Future<bool> openLocationSettings();
}

class GeolocatorDeviceLocationPlatform implements DeviceLocationPlatform {
  const GeolocatorDeviceLocationPlatform();

  @override
  Future<bool> isLocationServiceEnabled() =>
      Geolocator.isLocationServiceEnabled();

  @override
  Future<LocationPermission> checkPermission() => Geolocator.checkPermission();

  @override
  Future<LocationPermission> requestPermission() =>
      Geolocator.requestPermission();

  @override
  Future<Position> getCurrentPosition(Duration timeout) =>
      Geolocator.getCurrentPosition(
        locationSettings: LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: timeout,
        ),
      );

  @override
  Future<bool> openAppSettings() => Geolocator.openAppSettings();

  @override
  Future<bool> openLocationSettings() => Geolocator.openLocationSettings();
}

/// Gets one foreground location fix. No stream, background access, or polling.
/// Construction is side-effect free; callers invoke [getCurrentLocation] only
/// in response to an explicit user action.
class DeviceLocationService {
  DeviceLocationService({
    DeviceLocationPlatform? platform,
    this.timeout = const Duration(seconds: 25),
  }) : _platform = platform ?? const GeolocatorDeviceLocationPlatform();

  final DeviceLocationPlatform _platform;
  final Duration timeout;

  Future<DeviceLocationFix> getCurrentLocation() async {
    try {
      if (!await _platform.isLocationServiceEnabled()) {
        throw const DeviceLocationException(
          DeviceLocationFailure.servicesDisabled,
          'Location services are off. Turn them on, then try again.',
        );
      }

      var permission = await _platform.checkPermission();
      if (permission == LocationPermission.deniedForever) {
        throw const DeviceLocationException(
          DeviceLocationFailure.permissionDeniedForever,
          'Location permission is blocked. Allow it in app settings, then try again.',
        );
      }
      if (permission == LocationPermission.denied) {
        permission = await _platform.requestPermission();
      }
      if (permission == LocationPermission.deniedForever) {
        throw const DeviceLocationException(
          DeviceLocationFailure.permissionDeniedForever,
          'Location permission is blocked. Allow it in app settings, then try again.',
        );
      }
      if (permission != LocationPermission.whileInUse &&
          permission != LocationPermission.always) {
        throw const DeviceLocationException(
          DeviceLocationFailure.permissionDenied,
          'Location permission was not granted. You can try again when ready.',
        );
      }

      final position = await _platform
          .getCurrentPosition(timeout)
          .timeout(timeout);
      if (position.isMocked) {
        throw const DeviceLocationException(
          DeviceLocationFailure.unavailable,
          'The device marked this location as mocked. Disable mock location and try again.',
        );
      }
      final lat = position.latitude;
      final lon = position.longitude;
      final accuracy = position.accuracy;
      if (!lat.isFinite ||
          !lon.isFinite ||
          !accuracy.isFinite ||
          lat < -90 ||
          lat > 90 ||
          lon < -180 ||
          lon > 180 ||
          accuracy < 0) {
        throw const DeviceLocationException(
          DeviceLocationFailure.unavailable,
          'The device did not return a valid location fix. Please try again.',
        );
      }
      return DeviceLocationFix(
        latitude: lat,
        longitude: lon,
        accuracyMeters: accuracy,
      );
    } on DeviceLocationException {
      rethrow;
    } on TimeoutException {
      throw const DeviceLocationException(
        DeviceLocationFailure.timedOut,
        'Could not get a location fix in time. Check reception and try again.',
      );
    } on LocationServiceDisabledException {
      throw const DeviceLocationException(
        DeviceLocationFailure.servicesDisabled,
        'Location services are off. Turn them on, then try again.',
      );
    } on PermissionDeniedException {
      throw const DeviceLocationException(
        DeviceLocationFailure.permissionDenied,
        'Location permission was not granted. You can try again when ready.',
      );
    } catch (_) {
      throw const DeviceLocationException(
        DeviceLocationFailure.unavailable,
        'Could not get a location fix. Check location settings and try again.',
      );
    }
  }

  /// These settings launchers are intentionally only called from user actions.
  Future<bool> openAppSettings() => _platform.openAppSettings();
  Future<bool> openLocationSettings() => _platform.openLocationSettings();
}
