import 'package:raha_life/core/native/search.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:raha_life/core/native/core.dart';
void main() {
  test('search ignores script variants, marks, spaces and digit sets', () {
    expect(searchKey('  كِتاب‌های ۱۲٣  '), searchKey('کتاب هاي 123'));
    expect(searchKey('ABC 😀'), 'abc 😀');
  });
  test('native contract and safe legacy fallback', () {
    if (const bool.fromEnvironment('EXPECT_RUST')) {
      expect(rustAvailable, isTrue);
      expect(evaluate(5,1,2,1),3);
      expect(evaluate(3,5,0), isNull);
      expect(evaluate(4,3,1,1),3);
      expect(evaluate(2,15,14),4<<12|3<<6|3);
    }
    expect(evaluate(5,0,0x80000000,0),isNull);
    for (var d = 1; d <= 31; d++) {
      for (var length = 28; length <= 31; length++) {
        expect(monthDay(d,length),d.clamp(1,length));
      }
    }
  });
}
