import 'package:flutter_test/flutter_test.dart';
import 'package:miaad_core/miaad_core.dart';

void main() {
  test('accepts the usual ways students type their number', () {
    for (final input in [
      '01012345678',
      '010 1234 5678',
      '+201012345678',
      '00201012345678',
      '201012345678',
      '1012345678',
      '٠١٠١٢٣٤٥٦٧٨',
    ]) {
      expect(normalizeEgyptianMobile(input), '+201012345678', reason: input);
    }
  });

  test('accepts all four mobile prefixes', () {
    for (final p in ['010', '011', '012', '015']) {
      expect(normalizeEgyptianMobile('${p}12345678'), '+2${p}12345678');
    }
  });

  test('rejects landlines, short numbers and other prefixes', () {
    for (final input in ['0223456789', '0101234567', '01312345678', '', 'abc']) {
      expect(normalizeEgyptianMobile(input), isNull, reason: input);
    }
  });

  test('displays in groups', () {
    expect(displayEgyptianMobile('+201012345678'), '010 1234 5678');
  });

  test('sign-in accepts an email or a mobile', () {
    expect(normalizeLogin(' Ahmed@Gmail.com '), 'ahmed@gmail.com');
    expect(normalizeLogin('010 1234 5678'), '+201012345678');
    expect(normalizeLogin('ahmed@gmail'), isNull);
    expect(normalizeLogin('12345'), isNull);
    expect(displayLogin('a@b.co'), 'a@b.co');
    expect(displayLogin('+201012345678'), '010 1234 5678');
  });
}
