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
        : (carryingValue * issuedRaw * BigInt.two + onHandRaw) ~/
              (onHandRaw * BigInt.two);
    return StockIssue(
      remainingRaw: onHandRaw - issuedRaw,
      remainingValue: carryingValue - cost,
      issueCost: cost,
    );
  }
}
