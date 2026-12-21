import 'dart:typed_data';

Future<T> useCloudCache<T>(String name, Uint8List? bytes,
    Future<T> Function(String) action, {bool retainForShare = false}) =>
    throw UnsupportedError('Android storage unavailable');

Future<Uint8List> readCloudCache(String name) =>
    throw UnsupportedError('Android storage unavailable');
