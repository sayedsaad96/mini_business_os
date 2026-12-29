import '../../../../core/l10n/app_locale_state.dart';
import '../../../../core/money/money.dart';

enum ApprovalActionType {
  discount,
  belowMinPrice,
  refund,
  cancellation,
  expense,
  shiftVariance,
  priceOverride;

  String get arabicName {
    switch (this) {
      case ApprovalActionType.discount:
        return 'خصم يدوي إضافي';
      case ApprovalActionType.belowMinPrice:
        return 'بيع بأقل من السعر الأدنى';
      case ApprovalActionType.refund:
        return 'رد نقدي لمرتجع مبيعات';
      case ApprovalActionType.cancellation:
        return 'إلغاء فاتورة بالكامل';
      case ApprovalActionType.expense:
        return 'صرف مصروف نقدي';
      case ApprovalActionType.shiftVariance:
        return 'إغلاق وردية بعجز نقدي';
      case ApprovalActionType.priceOverride:
        return 'تعديل سعر الصنف يدوياً';
    }
  }

  String get englishName {
    switch (this) {
      case ApprovalActionType.discount:
        return 'Extra manual discount';
      case ApprovalActionType.belowMinPrice:
        return 'Sale below minimum price';
      case ApprovalActionType.refund:
        return 'Cash refund for sales return';
      case ApprovalActionType.cancellation:
        return 'Full invoice cancellation';
      case ApprovalActionType.expense:
        return 'Cash expense disbursement';
      case ApprovalActionType.shiftVariance:
        return 'Close shift with cash shortage';
      case ApprovalActionType.priceOverride:
        return 'Manual item price override';
    }
  }

  String localizedName(bool isEnglish) => isEnglish ? englishName : arabicName;

  static ApprovalActionType fromString(String val) {
    switch (val) {
      case 'belowMinPrice':
        return ApprovalActionType.belowMinPrice;
      case 'refund':
        return ApprovalActionType.refund;
      case 'cancellation':
        return ApprovalActionType.cancellation;
      case 'expense':
        return ApprovalActionType.expense;
      case 'shiftVariance':
        return ApprovalActionType.shiftVariance;
      case 'priceOverride':
        return ApprovalActionType.priceOverride;
      case 'discount':
      default:
        return ApprovalActionType.discount;
    }
  }
}

class ApprovalAction {
  final ApprovalActionType type;
  final String targetEntityId;
  final String targetEntityDescription;
  final int? requestedPercent;
  final Money? requestedAmount;

  const ApprovalAction({
    required this.type,
    required this.targetEntityId,
    required this.targetEntityDescription,
    this.requestedPercent,
    this.requestedAmount,
  });

  String get formattedValue =>
      localizedFormattedValue(AppLocaleState.isEnglish);

  String localizedFormattedValue(bool isEnglish) {
    if (requestedPercent != null) {
      return isEnglish
          ? 'Discount $requestedPercent%'
          : 'خصم $requestedPercent%';
    }
    if (requestedAmount != null) {
      final money = requestedAmount!.formatLocalized(isEnglish);
      return isEnglish ? 'Amount $money' : 'مبلغ $money';
    }
    return type.localizedName(isEnglish);
  }
}
