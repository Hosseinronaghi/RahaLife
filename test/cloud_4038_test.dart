import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:raha_life/core/sync/providers/authorized_request.dart';
import 'package:raha_life/core/sync/providers/provider_credentials.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('retry 401 once with fresh token and never retry 403', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final store = ProviderCredentialsStore();
    for (final code in [401, 403]) {
      await store.write('one', {'accessToken':'old'});
      var calls = 0;
      final request = authorizedRequest<String>(
        profileId: 'one', store: store,
        token: () async => (await store.read('one')).containsKey('expiresAt') ? 'new' : 'old',
        send: (value) async {
          calls++;
          if (value == 'new') return value;
          final options = RequestOptions(path: '/');
          throw DioException(requestOptions: options,
            response: Response(requestOptions: options, statusCode: code));
        });
      if (code == 401) {
        expect(await request, 'new');
        expect(calls, 2);
      } else {
        await expectLater(request, throwsA(isA<DioException>()));
        expect(calls, 1);
      }
    }
  });
}
