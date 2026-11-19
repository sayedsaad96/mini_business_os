import 'quantity.dart';

/// Result of issuing stock, in the same raw quantity and accounting units supplied.
class StockIssue {
  final BigInt remainingRaw;
  final BigInt remainingValue;
  final BigInt issueCost;

  const StockIssue({
    required this.remainingRaw,
    required this.remainingValue,
    required this.issueCost,
  });
}

/// Calculates carrying value allocations without floating-point arithmetic.
class StockValuation {
  StockValuation._();

  // EGP accounting units are 0.0001 EGP, or one hundredth of a piastre.
  static final _unitsPerMinor = BigInt.from(100);
  static final _maxInt64 = (BigInt.one << 63) - BigInt.one;

  static BigInt fromMinorUnits(int minorUnits) =>
      BigInt.from(minorUnits) * _unitsPerMinor;

  static int toMinorUnits(BigInt value) =>
      checkedInt64(roundRatio(value, _unitsPerMinor)).toInt();

  static BigInt checkedInt64(BigInt value) {
    if (value < -_maxInt64 - BigInt.one || value > _maxInt64) {
      throw RangeError('Inventory value exceeds the signed integer range');
    }
    return value;
  }

  static BigInt roundRatio(BigInt numerator, BigInt denominator) {
    if (numerator.isNegative || denominator <= BigInt.zero) {
      throw ArgumentError('Invalid stock value ratio');
    }
    final quotient = numerator ~/ denominator;
    return numerator.remainder(denominator) * BigInt.two >= denominator
        ? quotient + BigInt.one
        : quotient;
  }

  static BigInt valueAtUnitCost(Quantity quantity, int minorUnits) =>
      roundRatio(
        fromMinorUnits(minorUnits) * BigInt.from(quantity.rawValue),
        BigInt.from(quantity.scale),
      );

  static int unitCostMinor(BigInt value, BigInt rawQuantity, int scale) {
    if (rawQuantity == BigInt.zero && value == BigInt.zero) return 0;
    return checkedInt64(
      roundRatio(value * BigInt.from(scale), rawQuantity * _unitsPerMinor),
    ).toInt();
  }

  static StockIssue applyIssue({
    required BigInt onHandRaw,
    required BigInt carryingValue,
    required BigInt issuedRaw,
  }) {
    if (onHandRaw <= BigInt.zero ||
        carryingValue < BigInt.zero ||
        issuedRaw <= BigInt.zero ||
        issuedRaw > onHandRaw) {
      throw ArgumentError(
        'Invalid stock balance, carrying value, or issue quantity',
      );
    }
    final cost = issuedRaw == onHandRaw
        ? carryingValue
        : roundRatio(carryingValue * issuedRaw, onHandRaw);
    return StockIssue(
      remainingRaw: onHandRaw - issuedRaw,
      remainingValue: carryingValue - cost,
      issueCost: cost,
    );
  }
}
