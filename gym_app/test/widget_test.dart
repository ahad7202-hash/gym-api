import 'package:flutter_test/flutter_test.dart';
import 'package:gym_app/utils.dart';

void main() {
  test('money formats with thousands separators', () {
    expect(money(18000), '৳18,000');
    expect(money(2500.5), '৳2,500.50');
  });

  test('fmtDate trims time', () {
    expect(fmtDate('2026-11-26 10:30:00'), '2026-11-26');
    expect(fmtDate(null), '-');
  });
}
