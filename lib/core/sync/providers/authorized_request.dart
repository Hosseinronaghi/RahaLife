import 'package:dio/dio.dart';
import 'provider_credentials.dart';

/// Retry one explicit 401. Never replay a timeout or a consumed request body.
Future<T> authorizedRequest<T>({
  required String profileId,
  required ProviderCredentialsStore store,
  required Future<String> Function() token,
  required Future<T> Function(String) send,
  void Function()? clearNative,
}) async {
  final bearer = await token();
  try {
    return await send(bearer);
  } on DioException catch (error) {
    if (error.response?.statusCode != 401 || profileId == 'oauth-validation') {
      rethrow;
    }
  }
  final current = await store.read(profileId);
  if (current.isEmpty) throw StateError('Connection removed');
  if (current['androidDriveUser'] != null && clearNative != null) {
    clearNative();
  } else if (current['accessToken'] == bearer) {
    final updated = await store.replaceIfUnchanged(profileId, expected: current,
      replacement: {...current, 'expiresAt': '1970-01-01T00:00:00Z'});
    if (!updated) throw StateError('Connection changed');
  }
  final fresh = await token();
  if (fresh == bearer || fresh.isEmpty) throw StateError('Reconnect account');
  return send(fresh);
}
