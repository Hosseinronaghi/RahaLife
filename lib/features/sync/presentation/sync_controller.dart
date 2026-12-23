import '../../../core/sync/private_transport.dart';
import '../../../core/sync/providers/android_folder.dart';
// Public parameter names remain stable for callers and stored-model compatibility.
// ignore_for_file: prefer_initializing_formals
import '../../../core/sync/sync_scope.dart';

import 'dart:async';

import '../../../core/persistence/write_status.dart';

import 'dart:convert';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:share_plus/share_plus.dart';
import 'package:uuid/uuid.dart';

import '../../../core/sync/backup/local_backup_service.dart';
import '../../../core/sync/backup/sync_crypto_service.dart';
import '../../../core/sync/drift_sync_store.dart';
import '../../../core/sync/providers/backup_target.dart';
import '../../../core/sync/providers/verified_archive.dart';
import '../../../core/sync/providers/backup_target_factory.dart';
import '../../../core/sync/providers/provider_credentials.dart';
import '../../../core/sync/providers/raha_http_sync_transport.dart';
import '../../../core/sync/sync_contract.dart';
import '../domain/sync_settings.dart';
import 'synced_feature_refresh.dart';

class SyncSettingsNotifier extends StateNotifier<SyncSettingsState> {
  SyncSettingsNotifier({
    bool boot = true,
    LocalBackupService? backupService,
    SyncCryptoService? cryptoService,
    ProviderCredentialsStore? credentialsStore,
    void Function()? onDataChanged,
  }) : _onDataChanged = onDataChanged,
       _backupService = backupService ?? LocalBackupService(),
       _cryptoService = cryptoService ?? SyncCryptoService(),
       _credentialsStore = credentialsStore ?? ProviderCredentialsStore(),
       super(const SyncSettingsState()) {
    if (boot) unawaited(_load());
  }

  static const _strategyKey = 'sync.strategy.v2';
  static const _connectionsKey = 'sync.connections.v2';
  static const _autoBackupKey = 'sync.auto_backup.v2';
  static const _autoSyncKey = 'sync.auto_sync.v1';
  static const _wifiOnlyKey = 'sync.wifi_only.v2';
  static const _lastBackupKey = 'sync.last_backup.v2';
  static const _lastSyncKey = 'sync.last.v1';
  static const _deviceKey = 'sync.device.v1';
  static const _activeRecordProviderKey = 'sync.active_record_provider.v1';
  static const _uuid = Uuid();

  final LocalBackupService _backupService;
  final SyncCryptoService _cryptoService;
  final ProviderCredentialsStore _credentialsStore;
  final void Function()? _onDataChanged;
  StreamSubscription<int>? _pendingMetricSubscription;
  StreamSubscription<int>? _conflictMetricSubscription;
  Timer? _autoSyncDebounce;
  Timer? _poll;
  Timer? _backupPoll;
  Future<void> _operationTail = Future<void>.value();
  Future<T> _exclusive<T>(Future<T> Function() action) {
    final next = _operationTail.then((_) => action());
    _operationTail = next.then<void>(
      (_) {},
      onError: (Object error, StackTrace stack) {},
    );
    return next;
  }

  final _syncFlights = <String, Future<SyncResult?>>{};
  bool _disposed = false;
  String? _activeRecordProviderId;

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    var deviceId = prefs.getString(_deviceKey);
    if (deviceId == null || deviceId.isEmpty) {
      deviceId = _uuid.v4();
      await prefs.setString(_deviceKey, deviceId);
    }
    final strategyName = prefs.getString(_strategyKey);
    final lastBackupRaw = prefs.getString(_lastBackupKey);
    final lastSyncRaw = prefs.getString(_lastSyncKey);
    final connectionsRaw = prefs.getString(_connectionsKey);
    _activeRecordProviderId = prefs.getString(_activeRecordProviderKey);
    var connections = <SyncConnectionProfile>[];
    if (connectionsRaw != null && connectionsRaw.isNotEmpty) {
      try {
        final decoded = jsonDecode(connectionsRaw);
        if (decoded is List) {
          connections = decoded
              .whereType<Map>()
              .map(
                (item) => SyncConnectionProfile.fromJson(
                  Map<String, Object?>.from(item),
                ),
              )
              .toList();
        }
      } catch (_) {
        connections = <SyncConnectionProfile>[];
      }
    }
    state = SyncSettingsState(
      strategy: PersonalSyncStrategy.values.firstWhere(
        (value) => value.name == strategyName,
        orElse: () => connections.isEmpty
            ? PersonalSyncStrategy.localOnly
            : PersonalSyncStrategy.providerBased,
      ),
      connections: connections,
      autoBackup: prefs.getBool(_autoBackupKey) ?? false,
      autoSync: prefs.getBool(_autoSyncKey) ?? true,
      wifiOnly: prefs.getBool(_wifiOnlyKey) ?? true,
      lastBackupAt: _parseDate(lastBackupRaw),
      lastSyncAt: _parseDate(lastSyncRaw),
      deviceId: deviceId,
    );
    await _refreshSyncMetrics();
    _startMetricWatch();
    _backupPoll = Timer.periodic(const Duration(minutes: 30), (_) {
      if (!_disposed) unawaited(runAutoBackupIfDue());
    });
    _poll = Timer.periodic(const Duration(minutes: 2), (_) {
      if (!_disposed) unawaited(runAutoSyncIfEnabled());
    });
    unawaited(runAutoSyncIfEnabled());
    unawaited(runAutoBackupIfDue());
  }

  Future<void> _persistConnections() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _connectionsKey,
      jsonEncode(state.connections.map((item) => item.toJson()).toList()),
    );
    await _refreshSyncMetrics();
  }

  Future<void> setStrategy(PersonalSyncStrategy strategy) async {
    state = state.copyWith(strategy: strategy);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_strategyKey, strategy.name);
  }

  Future<void> setAutoBackup(bool value) async {
    state = state.copyWith(autoBackup: value);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_autoBackupKey, value);
    if (value) unawaited(runAutoBackupIfDue());
  }

  Future<void> setAutoSync(bool value) async {
    state = state.copyWith(autoSync: value);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_autoSyncKey, value);
    if (value) unawaited(runAutoSyncIfEnabled());
  }

  Future<void> setWifiOnly(bool value) async {
    state = state.copyWith(wifiOnly: value);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_wifiOnlyKey, value);
  }

  Future<String> addConnection({
    required String name,
    required SyncProviderKind kind,
    required SyncTargetPurpose purpose,
    required Map<String, String> config,
    required Map<String, String> credentials,
  }) async {
    final id = _uuid.v4();
    final firstPrimary = state.connections.every((item) => !item.isPrimary);
    final profile = SyncConnectionProfile(
      id: id,
      name: name.trim(),
      kind: kind,
      purpose: purpose,
      isPrimary: firstPrimary,
      config: config,
    );
    await _credentialsStore.write(id, credentials);
    state = state.copyWith(
      strategy: PersonalSyncStrategy.providerBased,
      connections: <SyncConnectionProfile>[...state.connections, profile],
    );
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _strategyKey,
      PersonalSyncStrategy.providerBased.name,
    );
    await _persistConnections();
    return id;
  }

  Future<void> updateConnection({
    required SyncConnectionProfile profile,
    Map<String, String>? credentials,
  }) async {
    final old = state.connectionById(profile.id);
    if (old?.config['baseUrl'] != profile.config['baseUrl'] ||
        old?.config['modules'] != profile.config['modules']) {
      _activeRecordProviderId = null;
    }
    if (credentials != null) {
      await _credentialsStore.write(profile.id, credentials);
    }
    state = state.copyWith(
      connections: <SyncConnectionProfile>[
        for (final item in state.connections)
          if (item.id == profile.id)
            profile.copyWith(
              resetUpload:
                  credentials != null ||
                  old?.kind != profile.kind ||
                  !mapEquals(old?.config, profile.config),
            )
          else
            item,
      ],
    );
    await _persistConnections();
  }

  Future<String?> connectFolder() => _exclusive(() async {
    final picked = await AndroidFolder.pick();
    if (picked == null) return null;
    for (final other in state.connections.where((e) => e.kind == SyncProviderKind.androidFolder)) {
      if ((await _credentialsStore.read(other.id))['tree'] == picked.uri) return other.name;
    }
    try {
      final name = await picked.label();
      await addConnection(name: name, kind: SyncProviderKind.androidFolder,
          purpose: SyncTargetPurpose.backup, config: const {},
          credentials: {'tree': picked.uri});
      return name;
    } catch (_) {
      await picked.release();
      rethrow;
    }
  });

  Future<void> removeConnection(String id) => _exclusive(() async {
    if (state.connectionById(id)?.kind == SyncProviderKind.androidFolder) {
      final tree = (await _credentialsStore.read(id))['tree'];
      if (tree != null) await AndroidFolder(tree).release();
    }
    await _credentialsStore.delete(id);
    var remaining = state.connections.where((item) => item.id != id).toList();
    if (remaining.isNotEmpty && remaining.every((item) => !item.isPrimary)) {
      remaining = <SyncConnectionProfile>[
        remaining.first.copyWith(isPrimary: true),
        ...remaining.skip(1),
      ];
    }
    state = state.copyWith(connections: remaining);
    await _persistConnections();
  });

  Future<void> setConnectionEnabled(String id, bool enabled) async {
    state = state.copyWith(
      connections: <SyncConnectionProfile>[
        for (final item in state.connections)
          if (item.id == id) item.copyWith(enabled: enabled) else item,
      ],
    );
    await _persistConnections();
  }

  Future<void> setPrimaryConnection(String id) async {
    state = state.copyWith(
      connections: <SyncConnectionProfile>[
        for (final item in state.connections)
          item.copyWith(isPrimary: item.id == id),
      ],
    );
    await _persistConnections();
  }

  Future<BackupTargetTestResult> testConnection(String id) async {
    final profile = state.connectionById(id);
    if (profile == null) {
      return const BackupTargetTestResult(
        success: false,
        message: 'Connection not found.',
      );
    }
    state = state.copyWith(busyConnectionId: id, clearActionMessage: true);
    final credentials = await _credentialsStore.read(id);
    BackupTargetTestResult result;
    try {
      final target = createBackupTarget(
        profile: profile,
        credentials: credentials,
      );
      result = await target.testConnection();
    } catch (error) {
      result = BackupTargetTestResult(
        success: false,
        message: error.toString(),
      );
    }
    final testedAt = DateTime.now().toUtc();
    final updated = profile.copyWith(
      lastTestedAt: testedAt,
      lastSuccessAt: result.success ? testedAt : profile.lastSuccessAt,
      lastError: result.success ? null : result.message,
      clearLastError: result.success,
    );
    state = state.copyWith(
      connections: <SyncConnectionProfile>[
        for (final item in state.connections)
          if (item.id == id) updated else item,
      ],
      clearBusyConnection: true,
      lastActionSucceeded: result.success,
      lastActionMessage: result.message,
    );
    await _persistConnections();
    return result;
  }

  Future<bool> backupToConnection(String id) =>
      _exclusive(() => _backupToConnection(id));

  Future<bool> _backupToConnection(
    String id, {
    Future<RahaBackupPackage> Function()? snapshot,
  }) async {
    final profile = state.connectionById(id);
    if (profile == null || !supportsAutomaticBackup(profile.kind)) return false;
    state = state.copyWith(busyConnectionId: id, clearActionMessage: true);
    try {
      final package =
          await (snapshot ?? _backupService.createEncryptedBackup)();
      final credentials = await _credentialsStore.read(id);
      final target = createBackupTarget(
        profile: profile,
        credentials: credentials,
      );
      final createdAt = package.summary.createdAtUtc;
      final object = BackupObject(
          bytes: package.bytes,
          fileName: _backupFileName(createdAt),
          createdAtUtc: createdAt,
      );
      if (target is VerifiedArchive) {
        await target.rotate(object, (bytes) async =>
            (await _backupService.previewEncryptedBackup(bytes)).date);
      } else {
        await target.upload(object);
      }
      final now = DateTime.now().toUtc();
      final updated = profile.copyWith(
        lastSuccessAt: now,
        lastUploadAt: now,
        clearLastError: true,
      );
      state = state.copyWith(
        connections: <SyncConnectionProfile>[
          for (final item in state.connections)
            if (item.id == id) updated else item,
        ],
        lastBackupAt: now,
        clearBusyConnection: true,
        lastActionSucceeded: true,
        lastActionMessage: 'backup_uploaded',
      );
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_lastBackupKey, now.toIso8601String());
      await _persistConnections();
      return true;
    } catch (error) {
      final updated = profile.copyWith(lastError: error.toString());
      state = state.copyWith(
        connections: <SyncConnectionProfile>[
          for (final item in state.connections)
            if (item.id == id) updated else item,
        ],
        clearBusyConnection: true,
        lastActionSucceeded: false,
        lastActionMessage: error.toString(),
      );
      await _persistConnections();
      return false;
    }
  }

  bool _supportsRecordSync(SyncConnectionProfile profile) =>
      profile.kind == SyncProviderKind.rahaServer ||
      profile.kind == SyncProviderKind.customHttp;

  bool _purposeIncludesSync(SyncConnectionProfile profile) =>
      profile.purpose == SyncTargetPurpose.sync ||
      profile.purpose == SyncTargetPurpose.both;

  Future<void> _refreshSyncMetrics({String? providerId}) async {
    final profile = state.primaryConnection;
    final store = DriftSyncStore(
      providerId: _activeRecordProviderId ?? providerId ?? '__metrics__',
      entityTypes: profile == null ? null : syncTypes(profile.config),
    );
    final pending = await store.pendingCount();
    final conflicts = await store.unresolvedConflictCount();
    state = state.copyWith(
      pendingChanges: pending,
      conflicts: conflicts,
      quarantinedChanges: await store.quarantinedCount(),
      rejectedRows: await store.rejectedCount(),
    );
  }

  void _startMetricWatch() {
    final store = DriftSyncStore(providerId: '__metrics__');
    unawaited(_pendingMetricSubscription?.cancel());
    unawaited(_conflictMetricSubscription?.cancel());
    _pendingMetricSubscription = store.watchPendingCount().listen((pending) {
      if (_disposed) return;
      unawaited(_refreshSyncMetrics());
      if (pending > 0) _scheduleAutoSync();
    });
    _conflictMetricSubscription = store.watchUnresolvedConflictCount().listen((
      conflicts,
    ) {
      if (_disposed) return;
      state = state.copyWith(conflicts: conflicts);
    });
  }

  void _scheduleAutoSync() {
    _autoSyncDebounce?.cancel();
    if (!state.autoSync ||
        !state.canAutoSync ||
        state.busyConnectionId != null) {
      return;
    }
    _autoSyncDebounce = Timer(const Duration(seconds: 2), () {
      if (_disposed || state.busyConnectionId != null) return;
      unawaited(runAutoSyncIfEnabled());
    });
  }

  Future<SyncResult?> syncConnection(
    String id, {
    Future<bool> Function(SyncConnectionProfile)? confirmDestination,
  }) {
    final existing = _syncFlights[id];
    if (existing != null && confirmDestination == null) return existing;
    final future = _exclusive(() => _syncConnection(id, confirmDestination))
        .catchError((Object error) {
          if (!_disposed) {
            state = state.copyWith(
              lastActionSucceeded: false,
              lastActionMessage: error.toString(),
            );
          }
          return null;
        });
    _syncFlights[id] = future;
    return future.whenComplete(() {
      if (identical(_syncFlights[id], future)) _syncFlights.remove(id);
    });
  }

  Future<SyncResult?> _syncConnection(
    String id,
    Future<bool> Function(SyncConnectionProfile)? confirmDestination,
  ) async {
    await WriteStatus.flush();
    final profile = state.connectionById(id);
    if (profile == null ||
        !profile.enabled ||
        !_supportsRecordSync(profile) ||
        !_purposeIncludesSync(profile)) {
      return null;
    }

    state = state.copyWith(busyConnectionId: id, clearActionMessage: true);
    try {
      final credentials = await _credentialsStore.read(id);
      final baseUrl = profile.config['baseUrl'] ?? '';
      final token = credentials['token'] ?? '';
      final allowInsecureHttp =
          profile.config['allowInsecureHttp']?.toLowerCase() == 'true';
      final private = profile.config['privateRecords'] == 'true';
      final key = private ? credentials['recordKey']! : '';
      final prefix = private ? privateNamespace(key) : '';
      final transport = RahaHttpSyncTransport(
        baseUrl: baseUrl,
        entityTypes: {for (final type in syncTypes(profile.config)) '$prefix$type'},
        token: token,
        allowInsecureHttp: allowInsecureHttp,
      );
      final identity = await transport.destinationIdentity();
      final scopeId = '$id:$prefix$identity:${syncScopeIdentity(profile.config)}';
      if (_activeRecordProviderId != scopeId) {
        if (confirmDestination == null || !await confirmDestination(profile)) {
          state = state.copyWith(
            clearBusyConnection: true,
            lastActionSucceeded: false,
            lastActionMessage: 'sync_destination_confirmation_required',
          );
          return null;
        }
        if (_disposed || !identical(state.connectionById(id), profile)) {
          if (!_disposed) state = state.copyWith(clearBusyConnection: true);
          return null;
        }
        final currentCredentials = await _credentialsStore.read(id);
        if (!mapEquals(currentCredentials, credentials)) {
          state = state.copyWith(
            clearBusyConnection: true,
            lastActionSucceeded: false,
            lastActionMessage: 'sync_destination_confirmation_required',
          );
          return null;
        }
        final prefs = await SharedPreferences.getInstance();
        await DriftSyncStore(providerId: scopeId, entityTypes: syncTypes(profile.config)).requeueAllChanges();
        if (!await prefs.setString(_activeRecordProviderKey, scopeId)) {
          throw StateError('Could not save sync destination confirmation.');
        }
        _activeRecordProviderId = scopeId;
      }
      final store = DriftSyncStore(
        providerId: scopeId,
        entityTypes: syncTypes(profile.config),
      );
      final engine = RecordSyncEngine(
        deviceId: state.deviceId,
        store: store,
        transport: private ? PrivateTransport(transport, store.db, key, identity) : transport,
      );
      final result = await engine.sync();
      await store.pruneAcknowledgedHistory();
      final now = DateTime.now().toUtc();
      final updated = profile.copyWith(
        lastSuccessAt: now,
        clearLastError: true,
      );
      state = state.copyWith(
        connections: <SyncConnectionProfile>[
          for (final item in state.connections)
            if (item.id == id) updated else item,
        ],
        lastSyncAt: now,
        clearBusyConnection: true,
        lastActionSucceeded: true,
        lastActionMessage:
            'sync_complete:${result.uploaded}:${result.downloaded}:${result.conflicts}',
      );
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_lastSyncKey, now.toIso8601String());
      await _persistConnections();
      await _refreshSyncMetrics(providerId: id);
      if (result.downloaded > 0) _onDataChanged?.call();
      return result;
    } catch (error) {
      final updated = profile.copyWith(lastError: error.toString());
      state = state.copyWith(
        connections: <SyncConnectionProfile>[
          for (final item in state.connections)
            if (item.id == id) updated else item,
        ],
        clearBusyConnection: true,
        lastActionSucceeded: false,
        lastActionMessage: error.toString(),
      );
      await _persistConnections();
      await _refreshSyncMetrics(providerId: id);
      return null;
    }
  }

  Future<bool> syncAllEnabled({
    Future<bool> Function(SyncConnectionProfile)? confirmDestination,
  }) async {
    final targets = state.connections
        .where(
          (item) =>
              item.enabled &&
              _supportsRecordSync(item) &&
              _purposeIncludesSync(item),
        )
        .toList(growable: false);
    if (targets.isEmpty) {
      await _refreshSyncMetrics();
      return false;
    }
    SyncConnectionProfile target = targets.first;
    for (final item in targets) {
      if (item.isPrimary) {
        target = item;
        break;
      }
    }
    if (!target.isPrimary) {
      for (final item in targets) {
        if (_activeRecordProviderId?.startsWith('${item.id}:') ?? false) {
          target = item;
          break;
        }
      }
    }
    final result = await syncConnection(
      target.id,
      confirmDestination: confirmDestination,
    );
    return result != null;
  }

  DateTime? _retryAt;
  int _failures = 0;
  Future<bool> runAutoSyncIfEnabled() async {
    if (_retryAt?.isAfter(DateTime.now()) == true) return false;
    if (!state.autoSync || !state.canAutoSync) {
      return false;
    }
    if (state.wifiOnly) {
      final connectivity = await Connectivity().checkConnectivity();
      final allowed =
          connectivity.contains(ConnectivityResult.wifi) ||
          connectivity.contains(ConnectivityResult.ethernet);
      if (!allowed) return false;
    }
    final ok = await syncAllEnabled();
    if (ok) {
      _retryAt = null;
      _failures = 0;
    } else {
      if (_failures < 6) _failures++;
      _retryAt = DateTime.now().add(Duration(minutes: 1 << _failures));
    }
    return ok;
  }

  Future<bool> runAutoBackupIfDue() async {
    if (!state.autoBackup ||
        state.strategy != PersonalSyncStrategy.providerBased) {
      return false;
    }
    if (!state.connections.any(
      (p) => _backupEnabled(p) && p.backupDue(DateTime.now().toUtc()),
    )) {
      return false;
    }
    if (state.wifiOnly) {
      final connectivity = await Connectivity().checkConnectivity();
      final allowed =
          connectivity.contains(ConnectivityResult.wifi) ||
          connectivity.contains(ConnectivityResult.ethernet);
      if (!allowed) return false;
    }
    return backupAllEnabled(onlyDue: true);
  }

  bool _backupEnabled(SyncConnectionProfile item) =>
      item.enabled &&
      item.purpose != SyncTargetPurpose.sync &&
      supportsAutomaticBackup(item.kind);

  Future<bool> backupAllEnabled({bool onlyDue = false}) {
    final ids = state.connections
        .where(_backupEnabled)
        .map((p) => p.id)
        .toList();
    return _exclusive(() async {
      // One immutable point in time for all destinations in this batch.
      late final snapshot = _backupService.createEncryptedBackup();
      var attempted = 0;
      var failed = 0;
      for (final id in ids) {
        if (_disposed) return false;
        final target = state.connectionById(id);
        if (target == null || !_backupEnabled(target)) continue;
        if (onlyDue &&
            (!state.autoBackup ||
                state.strategy != PersonalSyncStrategy.providerBased ||
                !target.backupDue(DateTime.now().toUtc()))) {
          continue;
        }
        attempted++;
        if (!await _backupToConnection(id, snapshot: () => snapshot)) failed++;
      }
      if (failed > 0 && !_disposed) {
        state = state.copyWith(
          lastActionSucceeded: false,
          lastActionMessage: 'backup_destinations_failed',
        );
      }
      return attempted > 0 && failed == 0;
    });
  }

  Future<bool> restoreLatestFromConnection(
    String id, {
    required ConfirmRestore confirm,
    ChooseGroups? choose,
  }) => _exclusive(() => _restoreLatestFromConnection(id, confirm, choose));

  Future<bool> _restoreLatestFromConnection(
    String id,
    ConfirmRestore confirm,
    ChooseGroups? choose,
  ) async {
    final profile = state.connectionById(id);
    if (profile == null || !supportsAutomaticBackup(profile.kind)) return false;
    state = state.copyWith(busyConnectionId: id, clearActionMessage: true);
    try {
      final credentials = await _credentialsStore.read(id);
      final target = createBackupTarget(
        profile: profile,
        credentials: credentials,
      );
      final object = target is VerifiedArchive
          ? await target.recoverable((bytes) async {
              await _backupService.previewEncryptedBackup(bytes);
            })
          : await target.downloadLatest();
      if (object == null) {
        state = state.copyWith(
          clearBusyConnection: true,
          lastActionSucceeded: false,
          lastActionMessage: 'backup_not_found',
        );
        return false;
      }
      await _backupService.restoreEncryptedBackup(
        object.bytes,
        choose: choose,
        confirm: confirm,
      );
      _onDataChanged?.call();
      await _refreshSyncMetrics(providerId: id);
      state = state.copyWith(
        clearBusyConnection: true,
        lastActionSucceeded: true,
        lastActionMessage: 'backup_restored',
      );
      return true;
    } on RestoreCancelled {
      state = state.copyWith(
        clearBusyConnection: true,
        lastActionMessage: 'restore_cancelled',
      );
      return false;
    } catch (error) {
      state = state.copyWith(
        clearBusyConnection: true,
        lastActionSucceeded: false,
        lastActionMessage: error is RestorePlanChanged
            ? 'restore_changed'
            : error is FormatException
            ? 'restore_invalid'
            : error.toString(),
      );
      return false;
    }
  }

  Future<bool> exportEncryptedBackup() =>
      _exclusive(() => _exportEncryptedBackup());

  Future<bool> _exportEncryptedBackup() async {
    state = state.copyWith(
      busyConnectionId: 'manual-file',
      clearActionMessage: true,
    );
    try {
      final package = await _backupService.createEncryptedBackup();
      final fileName = _backupFileName(package.summary.createdAtUtc);
      final output = await FilePicker.saveFile(
        dialogTitle: 'Raha Life encrypted backup',
        fileName: fileName,
        bytes: package.bytes,
      );
      if (output == null) {
        state = state.copyWith(clearBusyConnection: true);
        return false;
      }
      final now = DateTime.now().toUtc();
      state = state.copyWith(
        lastBackupAt: now,
        clearBusyConnection: true,
        lastActionSucceeded: true,
        lastActionMessage: 'backup_exported',
      );
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_lastBackupKey, now.toIso8601String());
      return true;
    } catch (error) {
      state = state.copyWith(
        clearBusyConnection: true,
        lastActionSucceeded: false,
        lastActionMessage: error.toString(),
      );
      return false;
    }
  }

  Future<bool> sendToCloudApp(SyncProviderKind kind) => _exclusive(() async {
    state = state.copyWith(busyConnectionId: 'cloud-share', clearActionMessage: true);
    try {
      final package = await _backupService.createEncryptedBackup();
      final date = package.summary.createdAtUtc;
      // Opening the provider is not proof of upload. Never advance lastBackupAt.
      return await AndroidFolder.send(kind, BackupObject(bytes: package.bytes,
          fileName: _backupFileName(date), createdAtUtc: date));
    } finally {
      state = state.copyWith(clearBusyConnection: true);
    }
  });

  Future<bool> shareEncryptedBackup() =>
      _exclusive(() => _shareEncryptedBackup());

  Future<bool> _shareEncryptedBackup() async {
    state = state.copyWith(
      busyConnectionId: 'manual-file',
      clearActionMessage: true,
    );
    try {
      final package = await _backupService.createEncryptedBackup();
      final fileName = _backupFileName(package.summary.createdAtUtc);
      final result = await SharePlus.instance.share(
        ShareParams(
          title: 'Raha Life encrypted transfer',
          text: 'Raha Life encrypted backup / device transfer',
          files: <XFile>[
            XFile.fromData(package.bytes, mimeType: 'application/octet-stream'),
          ],
          fileNameOverrides: <String>[fileName],
          downloadFallbackEnabled: true,
        ),
      );
      final ok = result.status != ShareResultStatus.unavailable;
      state = state.copyWith(
        clearBusyConnection: true,
        lastActionSucceeded: ok,
        lastActionMessage: ok ? 'backup_shared' : 'share_unavailable',
      );
      return ok;
    } catch (error) {
      state = state.copyWith(
        clearBusyConnection: true,
        lastActionSucceeded: false,
        lastActionMessage: error.toString(),
      );
      return false;
    }
  }

  Future<List<HistoryEntry>> history() => _exclusive(_backupService.history);
  Future<void> saveVersion() => _exclusive(() async {
    state = state.copyWith(
      busyConnectionId: 'local-history',
      clearActionMessage: true,
    );
    try {
      await _backupService.saveVersion();
    } finally {
      state = state.copyWith(clearBusyConnection: true);
    }
  });

  Future<bool> importEncryptedBackup({
    required ConfirmRestore confirm,
    ChooseGroups? choose,
    int? versionId,
  }) => _exclusive(() => _importEncryptedBackup(confirm, choose, versionId));

  Future<bool> _importEncryptedBackup(
    ConfirmRestore confirm,
    ChooseGroups? choose,
    int? versionId,
  ) async {
    state = state.copyWith(
      busyConnectionId: 'manual-file',
      clearActionMessage: true,
    );
    try {
      if (versionId != null) {
        await _backupService.restoreEncryptedBackup(
          await _backupService.versionBytes(versionId),
          confirm: confirm,
          choose: choose,
        );
      } else {
        final file = await FilePicker.pickFile(
          type: FileType.custom,
          allowedExtensions: const ['rahabackup'],
        );
        if (file == null) throw const RestoreCancelled();
        if (await file.length() > LocalBackupService.maxBackupBytes) {
          throw const FormatException('Backup exceeds the supported size.');
        }
        await _backupService.restoreEncryptedBackup(
          await file.readAsBytes(),
          confirm: confirm,
          choose: choose,
        );
      }
      _onDataChanged?.call();
      await _refreshSyncMetrics();
      state = state.copyWith(
        clearBusyConnection: true,
        lastActionSucceeded: true,
        lastActionMessage: 'backup_restored',
      );
      return true;
    } on RestoreCancelled {
      state = state.copyWith(
        clearBusyConnection: true,
        lastActionMessage: 'restore_cancelled',
      );
      return false;
    } catch (error) {
      state = state.copyWith(
        clearBusyConnection: true,
        lastActionSucceeded: false,
        lastActionMessage: error is RestorePlanChanged
            ? 'restore_changed'
            : error is FormatException
            ? 'restore_invalid'
            : error.toString(),
      );
      return false;
    }
  }

  Future<String> exportRecoveryKey() => _cryptoService.exportRecoveryKey();

  Future<bool> importRecoveryKey(String value) async {
    try {
      await _cryptoService.importRecoveryKey(value);
      state = state.copyWith(
        lastActionSucceeded: true,
        lastActionMessage: 'recovery_key_imported',
      );
      return true;
    } catch (error) {
      state = state.copyWith(
        lastActionSucceeded: false,
        lastActionMessage: error.toString(),
      );
      return false;
    }
  }

  void clearActionMessage() {
    state = state.copyWith(clearActionMessage: true);
  }

  Future<void> refreshSyncMetrics() => _refreshSyncMetrics();

  @override
  void dispose() {
    _disposed = true;
    unawaited(_pendingMetricSubscription?.cancel());
    unawaited(_conflictMetricSubscription?.cancel());
    _autoSyncDebounce?.cancel();
    _poll?.cancel();
    _backupPoll?.cancel();
    super.dispose();
  }
}

DateTime? _parseDate(String? raw) {
  if (raw == null || raw.isEmpty) return null;
  return DateTime.tryParse(raw)?.toUtc();
}

String _backupFileName(DateTime createdAtUtc) {
  final value = createdAtUtc.toUtc().toIso8601String().replaceAll(':', '-');
  return 'Raha-Life-Backup-$value.rahabackup';
}

final syncSettingsProvider =
    StateNotifierProvider<SyncSettingsNotifier, SyncSettingsState>(
      (ref) => SyncSettingsNotifier(
        onDataChanged: () => invalidateSyncedFeatureProviders(ref),
      ),
    );
