import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/quantity/quantity_input.dart';

void main() {
  test('parses Arabic and Latin decimals exactly at the unit scale', () {
    expect(parseQuantityInput('٢', scale: 1000).rawValue, 2000);
    expect(parseQuantityInput('١٫٢٥', scale: 1000).rawValue, 1250);
    expect(parseQuantityInput('1.2500', scale: 1000).rawValue, 1250);
  });
  test('rejects fractions that the unit cannot represent', () {
    expect(() => parseQuantityInput('1.1', scale: 1), throwsArgumentError);
    expect(() => parseQuantityInput('0.0001', scale: 1000), throwsArgumentError);
  });
}
