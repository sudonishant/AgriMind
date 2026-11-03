import 'dart:async';

import 'package:agrimind_app/services/device_location_service.dart';
import 'package:agrimind_app/widgets/device_location_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';

class FakeLocationPlatform implements DeviceLocationPlatform {
  bool enabled = true;
  LocationPermission permission = LocationPermission.denied;
  LocationPermission responsePermission = LocationPermission.whileInUse;
  Position? position;
  Object? positionError;
  int requests = 0;
  int fixes = 0;
  int appSettings = 0;
  int locationSettings = 0;

  @override
  Future<bool> isLocationServiceEnabled() async => enabled;
  @override
  Future<LocationPermission> checkPermission() async => permission;
  @override
  Future<LocationPermission> requestPermission() async {
    requests++;
    permission = responsePermission;
    return responsePermission;
  }

  @override
  Future<Position> getCurrentPosition(Duration timeout) async {
    fixes++;
    if (positionError != null) throw positionError!;
    if (position != null) return position!;
    throw StateError('No real position provided');
  }

  @override
  Future<bool> openAppSettings() async {
    appSettings++;
    return true;
  }

  @override
  Future<bool> openLocationSettings() async {
    locationSettings++;
    return true;
  }
}

Position samplePosition({
  double lat = 44.123456,
  double lon = -93.456789,
  double accuracy = 27.5,
  bool mocked = false,
}) => Position(
  isMocked: mocked,
  latitude: lat,
  longitude: lon,
  timestamp: DateTime.utc(2026),
  accuracy: accuracy,
  altitude: 0,
  altitudeAccuracy: 0,
  heading: 0,
  headingAccuracy: 0,
  speed: 0,
  speedAccuracy: 0,
);

void main() {
  group('DeviceLocationService', () {
    test(
      'does nothing until explicitly invoked and returns actual fix',
      () async {
        final fake = FakeLocationPlatform()..position = samplePosition();
        final service = DeviceLocationService(platform: fake);
        expect(fake.requests, 0);
        expect(fake.fixes, 0);
        final fix = await service.getCurrentLocation();
        expect(fake.requests, 1);
        expect(fix.latitude, 44.123456);
        expect(fix.longitude, -93.456789);
        expect(fix.accuracyMeters, 27.5);
      },
    );

    test(
      'blocked permission does not prompt again or read coordinates',
      () async {
        final fake = FakeLocationPlatform()
          ..permission = LocationPermission.deniedForever;
        final service = DeviceLocationService(platform: fake);
        await expectLater(
          service.getCurrentLocation(),
          throwsA(
            isA<DeviceLocationException>().having(
              (e) => e.failure,
              'failure',
              DeviceLocationFailure.permissionDeniedForever,
            ),
          ),
        );
        expect(fake.requests, 0);
        expect(fake.fixes, 0);
        expect(fake.appSettings, 0);
        await service.openAppSettings();
        expect(fake.appSettings, 1);
      },
    );

    test(
      'location services disabled is handled before permission prompt',
      () async {
        final fake = FakeLocationPlatform()..enabled = false;
        await expectLater(
          DeviceLocationService(platform: fake).getCurrentLocation(),
          throwsA(
            isA<DeviceLocationException>().having(
              (e) => e.failure,
              'failure',
              DeviceLocationFailure.servicesDisabled,
            ),
          ),
        );
        expect(fake.requests, 0);
        expect(fake.fixes, 0);
      },
    );

    test('OS-marked mock GPS is rejected', () async {
      final fake = FakeLocationPlatform()
        ..position = samplePosition(mocked: true);
      await expectLater(
        DeviceLocationService(platform: fake).getCurrentLocation(),
        throwsA(isA<DeviceLocationException>()),
      );
    });

    test('denial, timeout and invalid result never produce a fix', () async {
      final denied = FakeLocationPlatform()
        ..responsePermission = LocationPermission.denied;
      await expectLater(
        DeviceLocationService(platform: denied).getCurrentLocation(),
        throwsA(isA<DeviceLocationException>()),
      );
      expect(denied.fixes, 0);

      final timedOut = FakeLocationPlatform()
        ..permission = LocationPermission.whileInUse
        ..positionError = TimeoutException('no fix');
      await expectLater(
        DeviceLocationService(platform: timedOut).getCurrentLocation(),
        throwsA(
          isA<DeviceLocationException>().having(
            (e) => e.failure,
            'failure',
            DeviceLocationFailure.timedOut,
          ),
        ),
      );

      final invalid = FakeLocationPlatform()
        ..permission = LocationPermission.whileInUse
        ..position = samplePosition(lat: 300);
      await expectLater(
        DeviceLocationService(platform: invalid).getCurrentLocation(),
        throwsA(
          isA<DeviceLocationException>().having(
            (e) => e.failure,
            'failure',
            DeviceLocationFailure.unavailable,
          ),
        ),
      );
    });
  });

  testWidgets(
    'card asks only on tap; optional callback requires explicit opt-in',
    (tester) async {
      final fake = FakeLocationPlatform()..position = samplePosition();
      var callbackCount = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DeviceLocationCard(
              locationService: DeviceLocationService(platform: fake),
              onLocationReceived: (lat, lon) async {
                expect(lat, 44.123456);
                expect(lon, -93.456789);
                callbackCount++;
              },
            ),
          ),
        ),
      );
      expect(fake.requests, 0);
      expect(callbackCount, 0);
      await tester.tap(find.text('Get device location'));
      await tester.pumpAndSettle();
      expect(
        find.text('Location fix received from this device'),
        findsOneWidget,
      );
      expect(find.textContaining('44.123456'), findsOneWidget);
      expect(callbackCount, 0);
      expect(
        find.text('This is the device position, not necessarily your farm.'),
        findsNothing,
      );
      expect(find.textContaining('not necessarily your farm'), findsOneWidget);
      await tester.tap(find.text('Use these coordinates for weather setup'));
      await tester.tap(find.text('Get device location'));
      await tester.pumpAndSettle();
      expect(callbackCount, 1);
    },
  );

  testWidgets('card offers settings action only after a relevant error', (
    tester,
  ) async {
    final fake = FakeLocationPlatform()..enabled = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DeviceLocationCard(
            locationService: DeviceLocationService(platform: fake),
          ),
        ),
      ),
    );
    expect(fake.locationSettings, 0);
    await tester.tap(find.text('Get device location'));
    await tester.pumpAndSettle();
    expect(find.text('Open location settings'), findsOneWidget);
    expect(fake.locationSettings, 0);
    await tester.tap(find.text('Open location settings'));
    await tester.pumpAndSettle();
    expect(fake.locationSettings, 1);
  });

  testWidgets('permanently denied permission opens app settings only on tap', (
    tester,
  ) async {
    final fake = FakeLocationPlatform()
      ..permission = LocationPermission.deniedForever;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DeviceLocationCard(
            locationService: DeviceLocationService(platform: fake),
          ),
        ),
      ),
    );
    expect(fake.requests, 0);
    expect(fake.appSettings, 0);
    await tester.tap(find.text('Get device location'));
    await tester.pumpAndSettle();
    expect(fake.requests, 0);
    expect(find.text('Open app settings'), findsOneWidget);
    expect(fake.appSettings, 0);
    await tester.tap(find.text('Open app settings'));
    await tester.pumpAndSettle();
    expect(fake.appSettings, 1);
  });
}
