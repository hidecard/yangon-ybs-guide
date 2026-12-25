import 'package:flutter_test/flutter_test.dart';
import 'package:ybs_guide/services/local_store.dart';

void main() {
  group('stopped trip tombstone', () {
    test('active trip with stops counts as active', () {
      expect(
        LocalStore.isTripActive({
          'active': true,
          'stops': [
            {'name': 'A', 'lat': 16.8, 'lng': 96.1},
          ],
        }),
        isTrue,
      );
    });
    test('tombstone is not active', () {
      expect(
        LocalStore.isTripActive({'active': false, 'stoppedAt': 123}),
        isFalse,
      );
    });
    test('null / empty stops are not active', () {
      expect(LocalStore.isTripActive(null), isFalse);
      expect(
        LocalStore.isTripActive({'active': true, 'stops': []}),
        isFalse,
      );
    });
  });
}
