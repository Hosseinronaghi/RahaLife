import 'backup_target.dart';

bool usesHttpTransport(SyncProviderKind kind) => switch (kind) {
  SyncProviderKind.webDav ||
  SyncProviderKind.nextcloud ||
  SyncProviderKind.s3 ||
  SyncProviderKind.rahaServer ||
  SyncProviderKind.customHttp => true,
  _ => false,
};

String? connectionEndpoint(SyncConnectionProfile profile) =>
    switch (profile.kind) {
      SyncProviderKind.webDav ||
      SyncProviderKind.nextcloud => profile.config['baseUrl'],
      SyncProviderKind.s3 => profile.config['endpoint'],
      SyncProviderKind.rahaServer ||
      SyncProviderKind.customHttp => profile.config['baseUrl'],
      _ => null,
    };

bool localHttpHost(String host) {
  if (host == 'localhost' || host == '::1') return true;
  final parts = host.split('.');
  if (parts.length != 4 ||
      parts.any((v) => !RegExp(r'^(0|[1-9][0-9]{0,2})$').hasMatch(v))) {
    return false;
  }
  final ip = parts.map(int.parse).toList();
  if (ip.any((v) => v > 255)) return false;
  return ip[0] == 127 || ip[0] == 10 ||
      (ip[0] == 172 && ip[1] >= 16 && ip[1] <= 31) ||
      (ip[0] == 192 && ip[1] == 168);
}

void validateTransportSecurity(SyncConnectionProfile profile) {
  if (!usesHttpTransport(profile.kind)) return;
  final raw = connectionEndpoint(profile)?.trim() ?? '';
  if (raw.isEmpty) return;
  final uri = Uri.tryParse(raw);
  if (uri == null ||
      uri.host.isEmpty ||
      !uri.hasScheme ||
      uri.userInfo.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment) {
    throw const FormatException('A valid server URL is required.');
  }
  if (uri.scheme.toLowerCase() == 'https') return;
  if (uri.scheme.toLowerCase() == 'http' &&
      profile.config['allowInsecureHttp'] == 'true' && localHttpHost(uri.host)) {
    return;
  }
  throw const FormatException(
    'HTTPS is required. Enable insecure HTTP only for a trusted local network.',
  );
}
