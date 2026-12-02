import 'dart:async';
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:agrimind_v2/controllers/farm_profile_controller.dart';
import 'package:agrimind_v2/services/cloud_sync_service.dart';

class MemoryStorage extends FlutterSecureStorage {
  final Map<String, String> values = <String, String>{};
  String? failKey;

  @override
  Future<String?> read(
          {required String key,
          IOSOptions? iOptions,
          AndroidOptions? aOptions,
          LinuxOptions? lOptions,
          WebOptions? webOptions,
          MacOsOptions? mOptions,
          WindowsOptions? wOptions}) async =>
      values[key];

  @override
  Future<void> write(
      {required String key,
      required String? value,
      IOSOptions? iOptions,
      AndroidOptions? aOptions,
      LinuxOptions? lOptions,
      WebOptions? webOptions,
      MacOsOptions? mOptions,
      WindowsOptions? wOptions}) async {
    if (key == failKey) throw StateError('durable write failed');
    if (value == null) {
      values.remove(key);
    } else {
      values[key] = value;
    }
  }

  @override
  Future<void> delete(
      {required String key,
      IOSOptions? iOptions,
      AndroidOptions? aOptions,
      LinuxOptions? lOptions,
      WebOptions? webOptions,
      MacOsOptions? mOptions,
      WindowsOptions? wOptions}) async {
    if (key == failKey) throw StateError('durable delete failed');
    values.remove(key);
  }
}

class FakeCloudSyncService extends CloudSyncService {
  Completer<void>? fetchGate;
  Completer<String>? uploadGate;
  CloudSyncSnapshot nextFetch =
      const CloudSyncSnapshot(snapshotId: null, snapshot: null);
  int uploads = 0;
  int? uploadedVersion;
  bool deleted = false;

  @override
  Future<CloudSyncSnapshot> fetchSnapshot(String token) async =>
      fetchGate == null ? nextFetch : fetchGate!.future.then((_) => nextFetch);

  @override
  Future<String> uploadSnapshot(String token, Map<String, dynamic> snapshot,
      {int? clientVersion}) async {
    uploads++;
    uploadedVersion = clientVersion;
    if (uploadGate != null) await uploadGate!.future;
    return 'snapshot-$uploads';
  }

  @override
  Future<void> deleteSnapshot(String token) async {
    deleted = true;
  }

  @override
  void close() {}
}

const validToken =
    '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';

FarmProfile configured(String name) => FarmProfile.fromFields(
      <FarmField>[FarmField(id: 'field-1', name: name)],
      'field-1',
    );

void main() {
  test('pull does not overwrite an edit made while fetch is pending', () async {
    final storage = MemoryStorage();
    final cloud = FakeCloudSyncService()..fetchGate = Completer<void>();
    storage.values['agrimind.v2.cloud_sync_enabled'] = 'true';
    storage.values['agrimind.v2.cloud_sync_token'] = validToken;
    final controller =
        FarmProfileController(storage: storage, cloudSyncService: cloud);
    await controller.load();
    final restoring = controller.syncCloudNow();
    await Future<void>.delayed(Duration.zero);
    await controller.save(configured('phone edit'));
    cloud.nextFetch = CloudSyncSnapshot(
      snapshotId: 'remote',
      clientVersion: 1,
      snapshot: <String, dynamic>{
        'profile': configured('remote').toJson(),
        'soilTests': <dynamic>[],
        'chatMessages': <dynamic>[]
      },
    );
    cloud.fetchGate!.complete();
    await restoring;
    expect(controller.profile.activeField.name, 'phone edit');
  });

  test('missing token cannot claim cloud deletion', () async {
    final storage = MemoryStorage();
    final cloud = FakeCloudSyncService();
    final controller =
        FarmProfileController(storage: storage, cloudSyncService: cloud);
    await controller.deleteCloudCopy();
    expect(cloud.deleted, isFalse);
    expect(
        controller.cloudSyncStatus, 'Cloud copy was not confirmed as deleted.');
    expect(
        controller.cloudSyncError, contains('cannot be verified or deleted'));
  });

  test('concurrent local edits are serialized and retained', () async {
    final storage = MemoryStorage();
    final controller = FarmProfileController(
        storage: storage, cloudSyncService: FakeCloudSyncService());
    await controller.load();
    await Future.wait(<Future<void>>[
      controller.save(configured('first')),
      controller.save(configured('second')),
    ]);
    expect(controller.profile.activeField.name, 'second');
    final envelope =
        jsonDecode(storage.values['agrimind.v2.user_data_envelope']!);
    expect(envelope['clientVersion'], 2);
    expect(envelope['dirty'], isTrue);
  });

  test('durable write failure does not publish the model', () async {
    final storage = MemoryStorage()..failKey = 'agrimind.v2.user_data_envelope';
    final controller = FarmProfileController(
        storage: storage, cloudSyncService: FakeCloudSyncService());
    await controller.load();
    await expectLater(controller.save(configured('not published')),
        throwsA(isA<StateError>()));
    expect(controller.profile.isConfigured, isFalse);
  });

  test('edit during upload remains dirty and schedules a newer version',
      () async {
    final storage = MemoryStorage();
    final cloud = FakeCloudSyncService()..uploadGate = Completer<String>();
    final controller =
        FarmProfileController(storage: storage, cloudSyncService: cloud);
    await controller.load();
    await controller.enableCloudSync();
    await controller.save(configured('initial'));
    await Future<void>.delayed(Duration.zero);
    await controller.save(configured('newer'));
    cloud.uploadGate!.complete('done');
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(controller.profile.activeField.name, 'newer');
    expect(controller.cloudSyncStatus,
        anyOf(contains('Synced'), contains('waiting')));
  });

  test('restart preserves dirty envelope for a later retry', () async {
    final storage = MemoryStorage();
    final failing = FakeCloudSyncService()..uploadGate = Completer<String>();
    final first =
        FarmProfileController(storage: storage, cloudSyncService: failing);
    await first.load();
    await first.save(configured('offline edit'));
    expect(
        jsonDecode(storage.values['agrimind.v2.user_data_envelope']!)['dirty'],
        isTrue);
    final second = FarmProfileController(
        storage: storage, cloudSyncService: FakeCloudSyncService());
    await second.load();
    expect(second.profile.activeField.name, 'offline edit');
    expect(
        jsonDecode(storage.values['agrimind.v2.user_data_envelope']!)['dirty'],
        isTrue);
  });

  test('valid clean envelope ignores stale legacy dirty flag', () async {
    final storage = MemoryStorage();
    storage.values['agrimind.v2.user_data_envelope'] =
        jsonEncode(<String, dynamic>{
      'schema': 1,
      'profile': configured('clean').toJson(),
      'soilTests': <dynamic>[],
      'chatMessages': <dynamic>[],
      'clientVersion': 3,
      'dirty': false,
    });
    storage.values['agrimind.v2.cloud_sync_dirty'] = 'true';
    final controller = FarmProfileController(
        storage: storage, cloudSyncService: FakeCloudSyncService());

    await controller.load();
    expect(controller.cloudSyncStatus, 'Cloud backup is off.');
    await controller.enableCloudSync();
    expect(controller.cloudSyncStatus, isNot(contains('waiting')));
  });

  test('failed clean envelope write stays dirty and manual sync retries',
      () async {
    final storage = MemoryStorage();
    final cloud = FakeCloudSyncService()..uploadGate = Completer<String>();
    final controller =
        FarmProfileController(storage: storage, cloudSyncService: cloud);
    await controller.load();
    await controller.enableCloudSync();
    await controller.save(configured('retry me'));
    await Future<void>.delayed(Duration.zero);
    storage.failKey = 'agrimind.v2.user_data_envelope';
    cloud.uploadGate!.complete('uploaded');
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(
        jsonDecode(storage.values['agrimind.v2.user_data_envelope']!)['dirty'],
        isTrue);

    storage.failKey = null;
    await controller.syncCloudNow();
    expect(
        jsonDecode(storage.values['agrimind.v2.user_data_envelope']!)['dirty'],
        isFalse);
  });
}
