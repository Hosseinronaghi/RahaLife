import 'package:raha_life/features/sync/domain/sync_settings.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:raha_life/core/sync/providers/backup_target.dart';
import 'package:raha_life/core/sync/providers/transport_security.dart';

void main() {
  test(
    'local, disabled and backup-only destinations cannot drive auto sync',
    () {
      const target = SyncConnectionProfile(
        id: 'x',
        name: 'x',
        kind: SyncProviderKind.customHttp,
        purpose: SyncTargetPurpose.both,
      );
      const local = SyncSettingsState(connections: [target]);
      expect(local.canAutoSync, isFalse);
      final online = local.copyWith(
        strategy: PersonalSyncStrategy.providerBased,
      );
      expect(online.canAutoSync, isTrue);
      expect(
        online
            .copyWith(connections: [target.copyWith(enabled: false)])
            .canAutoSync,
        isFalse,
      );
      expect(
        online
            .copyWith(
              connections: [target.copyWith(purpose: SyncTargetPurpose.backup)],
            )
            .canAutoSync,
        isFalse,
      );
    },
  );

  test('only an upload delays backups for its own destination', () {
    final now = DateTime.utc(2026, 12, 1);
    final tested = SyncConnectionProfile(
      id: 'a',
      name: 'Drive',
      kind: SyncProviderKind.googleDrive,
      purpose: SyncTargetPurpose.backup,
      lastSuccessAt: now,
    );
    final failed = tested.copyWith(lastError: 'private diagnostic');
    expect(failed.toJson().toString(), isNot(contains('private diagnostic')));
    expect(
      SyncConnectionProfile.fromJson(failed.toJson()).lastError,
      isNotNull,
    );
    final legacy = tested.toJson()..remove('lastUploadAt');
    expect(SyncConnectionProfile.fromJson(legacy).backupDue(now), isTrue);
    final saved = SyncConnectionProfile.fromJson(
      tested.copyWith(lastUploadAt: now).toJson(),
    );
    expect(saved.backupDue(now.add(const Duration(minutes: 359))), isFalse);
    expect(saved.backupDue(now.add(const Duration(hours: 6))), isTrue);
    expect(saved.backupDue(now.subtract(const Duration(hours: 1))), isTrue);
    expect(saved.copyWith(resetUpload: true).backupDue(now), isTrue);
  });

  test('sync connection profile survives json round-trip', () {
    final profile = SyncConnectionProfile(
      id: 'connection-1',
      name: 'Home NAS',
      kind: SyncProviderKind.webDav,
      purpose: SyncTargetPurpose.backup,
      isPrimary: true,
      config: const <String, String>{
        'baseUrl': 'https://nas.example.com/dav',
        'remotePath': 'RahaLife',
      },
      lastTestedAt: DateTime.utc(2026, 8, 14, 18),
    );

    final restored = SyncConnectionProfile.fromJson(profile.toJson());

    expect(restored.id, profile.id);
    expect(restored.kind, SyncProviderKind.webDav);
    expect(restored.isPrimary, isTrue);
    expect(restored.config['remotePath'], 'RahaLife');
    expect(restored.lastTestedAt, DateTime.utc(2026, 8, 14, 18));
  });

  test('HTTP requires an explicit trusted-network override', () {
    const blocked = SyncConnectionProfile(
      id: 'blocked',
      name: 'LAN server',
      kind: SyncProviderKind.rahaServer,
      purpose: SyncTargetPurpose.backup,
      config: <String, String>{'baseUrl': 'http://192.168.1.20:8080'},
    );
    const allowed = SyncConnectionProfile(
      id: 'allowed',
      name: 'LAN server',
      kind: SyncProviderKind.rahaServer,
      purpose: SyncTargetPurpose.backup,
      config: <String, String>{
        'baseUrl': 'http://192.168.1.20:8080',
        'allowInsecureHttp': 'true',
      },
    );

    expect(() => validateTransportSecurity(blocked), throwsFormatException);
    expect(() => validateTransportSecurity(allowed), returnsNormally);
  });
}
