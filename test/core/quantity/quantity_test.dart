import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/quantity/quantity.dart';
import 'package:mini_business_os/core/quantity/unit_scale.dart';

void main() {
  group('exact rescaling', () {
    test('converts one meter to 1000 raw units', () {
      final rescaled = const Quantity(1).rescaleExact(1000);
      expect(rescaled.rawValue, 1000);
      expect(rescaled.scale, 1000);
    });

    test('applies packaging before testing base-unit precision', () {
      final quantity = const Quantity(500, scale: 1000);
      expect(quantity.rescaleExact(1, multiplier: 2), const Quantity(1));
      expect(() => quantity.rescaleExact(1, multiplier: 0), throwsArgumentError);
    });

    test('rejects a fractional piece and invalid target scale', () {
      expect(
        () => const Quantity(1, scale: 2).rescaleExact(1),
        throwsArgumentError,
      );
      expect(() => const Quantity(1).rescaleExact(0), throwsArgumentError);
    });

    test('rejects results outside the signed integer range', () {
      expect(
        () => const Quantity(9223372036854775807).rescaleExact(2),
        throwsRangeError,
      );
    });
  });
  group('Quantity Value Object', () {
    test('creates integer quantity (piece/unit)', () {
      const q = Quantity(50, scale: UnitScale.piece);
      expect(q.rawValue, 50);
      expect(q.scale, 1);
      expect(q.toDouble(), 50.0);
    });

    test('creates fractional quantity safely (e.g. 49.525 meters)', () {
      final q = Quantity.fromDouble(49.525, scale: UnitScale.meter);
      expect(q.rawValue, 49525);
      expect(q.scale, 1000);
      expect(q.toDouble(), 49.525);
    });

    test('value equality with same scale', () {
      final q1 = Quantity.fromDouble(12.5, scale: 10);
      const q2 = Quantity(125, scale: 10);
      expect(q1, equals(q2));
    });

    test('value equality with different scales (equivalent quantities)', () {
      const q1 = Quantity(5, scale: 1); // 5 units
      const q2 = Quantity(5000, scale: 1000); // 5.000 units
      expect(q1.isEquivalentTo(q2), isTrue);
    });

    test('addition and subtraction with same scale', () {
      final q1 = Quantity.fromDouble(10.250, scale: 1000);
      final q2 = Quantity.fromDouble(5.500, scale: 1000);

      expect(q1 + q2, equals(Quantity.fromDouble(15.750, scale: 1000)));
      expect(q1 - q2, equals(Quantity.fromDouble(4.750, scale: 1000)));
    });

    test(
      'addition across different scales auto-normalizes to higher precision',
      () {
        const q1 = Quantity(2, scale: 1); // 2
        final q2 = Quantity.fromDouble(0.5, scale: 1000); // 0.500 (500/1000)

        final sum = q1 + q2;
        expect(sum.scale, 1000);
        expect(sum.rawValue, 2500);
        expect(sum.toDouble(), 2.5);
      },
    );

    test('multiplication by integer factor', () {
      final rollLength = Quantity.fromDouble(48.5, scale: 1000);
      final total = rollLength.multiply(3); // 3 rolls

      expect(total.toDouble(), 145.5);
    });

    test('convert to target scale', () {
      const q = Quantity(15, scale: 10); // 1.5
      final converted = q.convertToScale(1000);
      expect(converted.rawValue, 1500);
      expect(converted.scale, 1000);
    });

    test('formatting in Arabic and English with unit name', () {
      final fabric = Quantity.fromDouble(49.5, scale: 1000);
      expect(fabric.formatEnglish(unitName: 'm'), '49.5 m');
      expect(fabric.formatArabic(unitName: 'متر'), '49.5 متر');

      const pieces = Quantity(12, scale: UnitScale.piece);
      expect(pieces.formatArabic(unitName: 'قطعة'), '12 قطعة');
    });
  });
}
