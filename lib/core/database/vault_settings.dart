import 'package:shared_preferences/shared_preferences.dart';

const encryptionRequest = 'local.database.encrypt.next';
const encryptionActive = 'local.database.encrypted';

Future<void> requestEncryption({bool enabled = true}) async {
  final prefs = await SharedPreferences.getInstance();
  if (prefs.getBool(encryptionActive) == true ||
      !await prefs.setBool(encryptionRequest, enabled)) {
    throw StateError('Encryption request was not saved');
  }
}
