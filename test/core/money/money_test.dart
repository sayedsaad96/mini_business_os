import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/money/money.dart';
import 'package:mini_business_os/core/money/currency.dart';

void main() {
  group('Money Value Object', () {
    test('creates Money from minor units', () {
      const money = Money(10050, currency: Currency.egp);
      expect(money.minorUnits, 10050);
      expect(money.currency, Currency.egp);
      expect(money.majorUnits, 100.50);
    });

    test('creates Money from major amount safely', () {
      final m1 = Money.fromMajor(100.50);
      expect(m1.minorUnits, 10050);

      final m2 = Money.fromMajor(0.99);
      expect(m2.minorUnits, 99);

      final m3 = Money.fromMajor(150);
      expect(m3.minorUnits, 15000);

      final m4 = Money.fromMajor(0.001); // rounds to nearest piastre
      expect(m4.minorUnits, 0);
    });

    test('value equality', () {
      final m1 = Money.fromMajor(250.75);
      const m2 = Money(25075, currency: Currency.egp);
      expect(m1, equals(m2));
    });

    test('addition and subtraction with same currency', () {
      final a = Money.fromMajor(100.25);
      final b = Money.fromMajor(50.50);

      expect(a + b, equals(Money.fromMajor(150.75)));
      expect(a - b, equals(Money.fromMajor(49.75)));
    });

    test('throws ArgumentError on arithmetic with different currencies', () {
      final egp = Money(100, currency: Currency.egp);
      const usd = Money(100, currency: Currency.usd);

      expect(() => egp + usd, throwsArgumentError);
      expect(() => egp - usd, throwsArgumentError);
    });

    test('multiplication by integer factor', () {
      final price = Money.fromMajor(12.50);
      expect(price.multiply(3), equals(Money.fromMajor(37.50)));
    });

    test('percentage discount calculation using basis points', () {
      final total = Money.fromMajor(1000.00); // 100000 minor units
      // 5% = 500 basis points
      final discount5Percent = total.applyDiscountBasisPoints(500);
      expect(discount5Percent, equals(Money.fromMajor(50.00)));

      // 12.5% = 1250 basis points
      final discount12_5 = total.applyDiscountBasisPoints(1250);
      expect(discount12_5, equals(Money.fromMajor(125.00)));
    });

    test('comparisons and status checks', () {
      final positive = Money.fromMajor(10);
      final zero = Money.zero();
      final negative = Money.fromMajor(-10);

      expect(positive > zero, isTrue);
      expect(negative < zero, isTrue);
      expect(positive.isPositive, isTrue);
      expect(zero.isZero, isTrue);
      expect(negative.isNegative, isTrue);
    });

    test('formats English and Arabic amounts correctly', () {
      final m = Money.fromMajor(1250.50);
      expect(m.formatEnglish(includeCurrency: false), '1250.50');
      expect(m.formatEnglish(includeCurrency: true), '1250.50 EGP');
      expect(m.formatArabic(includeCurrency: false), '1250.50');
      expect(m.formatArabic(includeCurrency: true), '1250.50 ج.م');
    });

    test('Currency.fromCode and tryFromCode resolve known, ISO, and invalid codes', () {
      expect(Currency.tryFromCode('egp'), Currency.egp);
      expect(Currency.tryFromCode(' SAR '), Currency.sar);
      expect(Currency.tryFromCode('aed'), Currency.aed);
      expect(Currency.tryFromCode('KWD'), Currency.kwd);
      expect(Currency.tryFromCode('USD'), Currency.usd);
      expect(Currency.tryFromCode('eur'), Currency.eur);

      final custom = Currency.tryFromCode('gbp');
      expect(custom, isNotNull);
      expect(custom!.code, 'GBP');
      expect(custom.symbol, 'GBP');
      expect(custom.symbolArabic, 'GBP');
      expect(custom.decimalDigits, 2);

      expect(Currency.tryFromCode(''), isNull);
      expect(Currency.tryFromCode('   '), isNull);
      expect(Currency.tryFromCode('INVALID'), isNull);
      expect(Currency.tryFromCode(null), isNull);

      expect(Currency.fromCode(''), Currency.egp);
      expect(Currency.fromCode('BAD1'), Currency.egp);
      expect(Currency.fromCode('sar'), Currency.sar);
    });
  });
}
