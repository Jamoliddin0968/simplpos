import 'package:flutter_test/flutter_test.dart';
import 'package:simplpos_cashier/data/pos_api.dart';

import 'support/mock_adapter.dart';

void main() {
  test(
    'shop scopes authenticated calls, refresh and local checkout identity',
    () async {
      var productRequests = 0;
      var logins = 0;
      final api = PosApi(
        'http://localhost:8000/',
        adapter: MockAdapter((request, _) async {
          final shop = request.headers['X-Shop'];
          if (request.path == 'auth/login/') {
            expect(shop, isNull);
            logins++;
            return jsonResponse({
              'access': 'access',
              'refresh': 'refresh',
              'user': {
                'id': 1,
                'shop': logins == 1 ? {'code': 'pilot'} : null,
              },
            });
          }
          if (request.path == 'auth/refresh/') {
            expect(shop, 'pilot');
            return jsonResponse({'access': 'renewed'});
          }
          productRequests++;
          if (productRequests <= 2) {
            expect(shop, 'pilot');
          } else {
            expect(shop, isNull);
          }
          return jsonResponse([], productRequests == 1 ? 401 : 200);
        }),
      );
      addTearDown(api.close);

      await api.login('pilot_owner', 'password');
      expect(api.shopScope, 'http://localhost:8000/api/v1/#pilot');
      await api.get('products/');
      expect(productRequests, 2);

      await api.login('local_owner', 'password');
      expect(api.shopScope, 'http://localhost:8000/api/v1/');
      await api.get('products/');
    },
  );
}
