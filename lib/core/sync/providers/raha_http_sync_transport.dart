// Public parameter names remain stable for callers and stored-model compatibility.
// ignore_for_file: prefer_initializing_formals
import 'package:dio/dio.dart';
import 'package:crypto/crypto.dart';
import 'dart:convert';
import '../../app_version.dart';

import '../sync_contract.dart';
import 'transport_security.dart';
import 'verified_archive.dart';

class RahaHttpSyncTransport implements SyncTransport {
  RahaHttpSyncTransport({
    required String baseUrl,
    required String token,
    bool allowInsecureHttp = false,
    Dio? dio,
    this.entityTypes,
  }) : _baseUrl = _validatedBaseUrl(baseUrl, allowInsecureHttp),
       _token = token,
       _dio =
           dio ??
           Dio(
             BaseOptions(
               followRedirects: false,
               connectTimeout: const Duration(seconds: 15),
               receiveTimeout: const Duration(seconds: 45),
               sendTimeout: const Duration(seconds: 45),
             ),
           );

  final Set<String>? entityTypes;
  final String _baseUrl;
  final String _token;
  final Dio _dio;

  static String _validatedBaseUrl(String raw, bool allowInsecureHttp) {
    final value = raw.trim().replaceAll(RegExp(r'/+$'), '');
    final uri = Uri.tryParse(value);
    if (uri == null ||
        uri.host.isEmpty ||
        !uri.hasScheme ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment) {
      throw const FormatException('A valid Raha Sync Server URL is required.');
    }
    final scheme = uri.scheme.toLowerCase();
    if (scheme == 'https' || (scheme == 'http' && allowInsecureHttp && localHttpHost(uri.host))) {
      return value;
    }
    throw const FormatException(
      'HTTPS is required unless insecure HTTP is explicitly allowed.',
    );
  }

  Map<String, String> get _headers => <String, String>{
    if (_token.isNotEmpty) 'Authorization': 'Bearer $_token',
    'Content-Type': 'application/json',
    'X-Raha-Client': 'Raha-Life/$rahaAppVersion',
  };

  bool _verified = false;
  String? _account;
  Future<String> destinationIdentity() async {
    await _verify();
    // Older deployments cannot attest the account. Bind to the credential
    // rather than allowing a token replacement to inherit anyone's cursor.
    final account = _account ?? sha256.convert(utf8.encode(_token)).toString();
    return sha256
        .convert(utf8.encode(jsonEncode([_baseUrl, account])))
        .toString();
  }

  Future<void> _verify() async {
    if (_verified) {
      return;
    }
    final result = await _dio.get<Map<String, dynamic>>(
      '$_baseUrl/health',
      options: Options(followRedirects: false, headers: _headers),
    );
    if ((result.data?['protocolVersion'] as num? ?? 0) < 3) {
      throw StateError(
        'Upgrade Raha Sync Server to protocol 3 before synchronizing.',
      );
    }
    final account = result.data?['syncAccountId'];
    if (account is String && account.isNotEmpty) _account = account;
    _verified = true;
  }

  @override
  Future<SyncPullResult> pull({
    required String deviceId,
    String? cursor,
  }) async {
    await _verify();
    final response = await _dio.get<ResponseBody>(
      '$_baseUrl/v1/sync/pull',
      queryParameters: {
        'deviceId': deviceId,
        if (entityTypes != null) 'types': entityTypes!.join(','),
        if (cursor != null && cursor.isNotEmpty) 'cursor': cursor,
      },
      options: Options(followRedirects: false, headers: _headers, responseType: ResponseType.stream),
    );
    final body = response.data;
    if (body == null) throw const FormatException('Missing sync response');
    final bytes = await readBounded(body.stream, limit: 8 * 1024 * 1024);
    final data = jsonDecode(utf8.decode(bytes));
    if (data is! Map ||
        data['changes'] is! List ||
        data['nextCursor'] == null) {
      throw const FormatException('Incomplete sync response');
    }
    final raw = data['changes'] as List;
    if (raw.length > 500 || data['hasMore'] is! bool) {
      throw const FormatException('Unsupported sync page');
    }
    final page = decodeRemoteRows(raw, entityTypes);
    return SyncPullResult(
      changes: page.valid,
      rejected: page.rejected,
      nextCursor: data['nextCursor'].toString(),
      hasMore: data['hasMore'] == true,
    );
  }

  @override
  Future<SyncPushResult> push({
    required String deviceId,
    required List<SyncEnvelope> changes,
  }) async {
    await _verify();
    final response = await _dio.post<Object?>(
      '$_baseUrl/v1/sync/push',
      data: {
        'deviceId': deviceId,
        'changes': changes.map((e) => e.toJson()).toList(),
      },
      options: Options(followRedirects: false, headers: _headers),
    );
    final data = response.data;
    if (data is! Map ||
        data['accepted'] is! List ||
        data['conflicts'] is! List) {
      throw const FormatException('Invalid sync push response');
    }
    final accepted = data['accepted'] as List, raw = data['conflicts'] as List;
    if (accepted.any((e) => e is! String) ||
        raw.any(
          (e) => e is! Map || e['local'] is! Map || e['remote'] is! Map,
        )) {
      throw const FormatException(
        'Malformed sync acknowledgement or conflict response',
      );
    }
    return SyncPushResult(
      accepted: accepted.cast<String>(),
      conflicts: raw
          .map(
            (e) => SyncConflict(
              local: SyncEnvelope.fromJson(
                Map<String, Object?>.from(e['local'] as Map),
              ),
              remote: SyncEnvelope.fromJson(
                Map<String, Object?>.from(e['remote'] as Map),
              ),
            ),
          )
          .toList(),
    );
  }
}

({List<SyncEnvelope> valid, List<String> rejected}) decodeRemoteRows(
    List rows, Set<String>? allowed) {
  final valid = <SyncEnvelope>[];
  final rejected = <String>[];
  for (final raw in rows) {
    try {
      if (raw is! Map) throw const FormatException('Invalid row');
      if (allowed != null && raw['entityType'] is String &&
          !allowed.contains(raw['entityType'])) {
        continue;
      }
      final change = SyncEnvelope.fromJson(Map<String, Object?>.from(raw));
      if (change.version < 1 ||
          (change.operation == SyncOperation.delete) != (change.deletedAtUtc != null) ||
          (change.payload['id'] != null && change.payload['id'] != change.entityId)) {
        throw const FormatException('Invalid identity or deletion marker');
      }
      valid.add(change);
    } on FormatException {
      rejected.add(jsonEncode(raw));
    } on TypeError {
      rejected.add(jsonEncode(raw));
    } on ArgumentError {
      rejected.add(jsonEncode(raw));
    }
  }
  return (valid: valid, rejected: rejected);
}
