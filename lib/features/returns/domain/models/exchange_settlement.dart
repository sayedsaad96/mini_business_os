import '../../../../core/l10n/app_locale_state.dart';
import '../../../../core/money/money.dart';

class ExchangeSettlement {
  ExchangeSettlement({
    required this.returnTotal,
    required this.replacementTotal,
    required Money sourceOutstanding,
  }) : sourceDebtApplied = returnTotal.minorUnits < sourceOutstanding.minorUnits
           ? returnTotal
           : sourceOutstanding {
    if ([
          replacementTotal,
          sourceOutstanding,
        ].any((amount) => amount.currency != returnTotal.currency) ||
        [
          returnTotal,
          replacementTotal,
          sourceOutstanding,
        ].any((amount) => amount.isNegative)) {
      throw ArgumentError(
        l10n('قيم تسوية الاستبدال غير صالحة', 'Invalid exchange settlement values'),
      );
    }
  }

  final Money returnTotal;
  final Money replacementTotal;
  final Money sourceDebtApplied;

  Money get availableCredit => returnTotal - sourceDebtApplied;
  Money get replacementCredit =>
      availableCredit < replacementTotal ? availableCredit : replacementTotal;
  Money get netDifference => replacementTotal - availableCredit;
}
