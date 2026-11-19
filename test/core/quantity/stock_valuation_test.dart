import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/quantity/stock_valuation.dart';

void main() {
  test('preserves fractional piastre pack cost', () {
    final issue = StockValuation.applyIssue(
      onHandRaw: BigInt.from(100),
      carryingValue: BigInt.from(5000),
      issuedRaw: BigInt.one,
    );
    expect(issue.issueCost, BigInt.from(50));
    expect(issue.remainingRaw, BigInt.from(99));
    expect(issue.remainingValue, BigInt.from(4950));
  });

  test('rounds half up and consumes the last residual', () {
    final first = StockValuation.applyIssue(
      onHandRaw: BigInt.from(2),
      carryingValue: BigInt.one,
      issuedRaw: BigInt.one,
    );
    expect(first.issueCost, BigInt.one);
    final last = StockValuation.applyIssue(
      onHandRaw: first.remainingRaw,
      carryingValue: first.remainingValue,
      issuedRaw: BigInt.one,
    );
    expect(last.issueCost, BigInt.zero);
    expect(last.remainingValue, BigInt.zero);
    final full = StockValuation.applyIssue(
      onHandRaw: BigInt.from(3),
      carryingValue: BigInt.from(10),
      issuedRaw: BigInt.from(3),
    );
    expect(full.issueCost, BigInt.from(10));
    expect(full.remainingRaw, BigInt.zero);
  });

  test('rejects invalid balances and issues', () {
    for (final values in [
      (0, 1, 1),
      (1, -1, 1),
      (1, 1, 0),
      (1, 1, -1),
      (1, 1, 2),
      (-1, 1, 1),
    ]) {
      expect(
        () => StockValuation.applyIssue(
          onHandRaw: BigInt.from(values.$1),
          carryingValue: BigInt.from(values.$2),
          issuedRaw: BigInt.from(values.$3),
        ),
        throwsArgumentError,
      );
    }
  });
}
