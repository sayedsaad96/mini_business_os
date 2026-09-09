enum ReturnCondition {
  resaleable,
  damaged;

  String get displayName {
    switch (this) {
      case ReturnCondition.resaleable:
        return 'سليم / صالح للبيع';
      case ReturnCondition.damaged:
        return 'تالف / هالك';
    }
  }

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

  String get displayName {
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

  String get displayName {
    switch (this) {
      case ReturnType.saleReturn:
        return 'مرتجع مبيعات';
      case ReturnType.purchaseReturn:
        return 'مرتجع مشتريات';
    }
  }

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

  String get displayName {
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
