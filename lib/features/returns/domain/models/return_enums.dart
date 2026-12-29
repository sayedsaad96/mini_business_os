import '../../../../core/l10n/app_locale_state.dart';

enum ReturnCondition {
  resaleable,
  damaged;

  String get displayName => localizedName(AppLocaleState.isEnglish);

  String get arabicName {
    switch (this) {
      case ReturnCondition.resaleable:
        return 'سليم / صالح للبيع';
      case ReturnCondition.damaged:
        return 'تالف / هالك';
    }
  }

  String get englishName {
    switch (this) {
      case ReturnCondition.resaleable:
        return 'Good / Resaleable';
      case ReturnCondition.damaged:
        return 'Damaged / Scrap';
    }
  }

  String localizedName(bool isEnglish) => isEnglish ? englishName : arabicName;

  static ReturnCondition fromString(String val) {
    switch (val) {
      case 'damaged':
        return ReturnCondition.damaged;
      case 'resaleable':
      default:
        return ReturnCondition.resaleable;
    }
  }
}

enum RefundMethod {
  cash,
  customerBalance,
  bank,
  exchange;

  String get displayName => localizedName(AppLocaleState.isEnglish);

  String get arabicName {
    switch (this) {
      case RefundMethod.cash:
        return 'كاش من الخزينة';
      case RefundMethod.customerBalance:
        return 'رصيد / تخفيض مديونية';
      case RefundMethod.bank:
        return 'حساب بنكي / تحويل';
      case RefundMethod.exchange:
        return 'استبدال صنف';
    }
  }

  String get englishName {
    switch (this) {
      case RefundMethod.cash:
        return 'Cash Refund';
      case RefundMethod.customerBalance:
        return 'Account Credit / Balance';
      case RefundMethod.bank:
        return 'Bank Transfer';
      case RefundMethod.exchange:
        return 'Item Exchange';
    }
  }

  String localizedName(bool isEnglish) => isEnglish ? englishName : arabicName;

  static RefundMethod fromString(String val) {
    switch (val) {
      case 'customer_balance':
        return RefundMethod.customerBalance;
      case 'bank':
        return RefundMethod.bank;
      case 'exchange':
        return RefundMethod.exchange;
      case 'cash':
      default:
        return RefundMethod.cash;
    }
  }

  String toDbString() {
    switch (this) {
      case RefundMethod.customerBalance:
        return 'customer_balance';
      case RefundMethod.bank:
        return 'bank';
      case RefundMethod.exchange:
        return 'exchange';
      case RefundMethod.cash:
        return 'cash';
    }
  }
}

enum ReturnType {
  saleReturn,
  purchaseReturn;

  String get displayName => localizedName(AppLocaleState.isEnglish);

  String get arabicName {
    switch (this) {
      case ReturnType.saleReturn:
        return 'مرتجع مبيعات';
      case ReturnType.purchaseReturn:
        return 'مرتجع مشتريات';
    }
  }

  String get englishName {
    switch (this) {
      case ReturnType.saleReturn:
        return 'Sales Return';
      case ReturnType.purchaseReturn:
        return 'Purchase Return';
    }
  }

  String localizedName(bool isEnglish) => isEnglish ? englishName : arabicName;

  static ReturnType fromString(String val) {
    switch (val) {
      case 'purchase_return':
        return ReturnType.purchaseReturn;
      case 'sale_return':
      default:
        return ReturnType.saleReturn;
    }
  }

  String toDbString() {
    switch (this) {
      case ReturnType.purchaseReturn:
        return 'purchase_return';
      case ReturnType.saleReturn:
        return 'sale_return';
    }
  }
}

enum InvoiceStatus {
  completed,
  cancelled,
  partiallyReturned,
  fullyReturned;

  String get displayName => localizedName(AppLocaleState.isEnglish);

  String get arabicName {
    switch (this) {
      case InvoiceStatus.completed:
        return 'مكتملة';
      case InvoiceStatus.cancelled:
        return 'ملغاة';
      case InvoiceStatus.partiallyReturned:
        return 'مرتجع جزئي';
      case InvoiceStatus.fullyReturned:
        return 'مرتجع كلي';
    }
  }

  String get englishName {
    switch (this) {
      case InvoiceStatus.completed:
        return 'Completed';
      case InvoiceStatus.cancelled:
        return 'Cancelled';
      case InvoiceStatus.partiallyReturned:
        return 'Partially Returned';
      case InvoiceStatus.fullyReturned:
        return 'Fully Returned';
    }
  }

  String localizedName(bool isEnglish) => isEnglish ? englishName : arabicName;

  static InvoiceStatus fromString(String val) {
    switch (val) {
      case 'cancelled':
        return InvoiceStatus.cancelled;
      case 'partially_returned':
        return InvoiceStatus.partiallyReturned;
      case 'fully_returned':
        return InvoiceStatus.fullyReturned;
      case 'completed':
      default:
        return InvoiceStatus.completed;
    }
  }

  String toDbString() {
    switch (this) {
      case InvoiceStatus.cancelled:
        return 'cancelled';
      case InvoiceStatus.partiallyReturned:
        return 'partially_returned';
      case InvoiceStatus.fullyReturned:
        return 'fully_returned';
      case InvoiceStatus.completed:
        return 'completed';
    }
  }
}
