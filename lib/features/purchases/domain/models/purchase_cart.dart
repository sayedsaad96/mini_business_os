import 'package:uuid/uuid.dart';
import '../../../../core/money/money.dart';
import '../../../../core/quantity/quantity.dart';
import '../../../products/domain/models/product.dart';
import '../../../products/domain/models/unit.dart';
import 'purchase_invoice.dart';

class PurchaseCartItem {
  final String id;
  final Product product;
  final Unit unit;
  final Quantity quantity;
  final int baseUnitMultiplier;
  final Money unitCost;
  final Money lineDiscount;

  const PurchaseCartItem({
    required this.id,
    required this.product,
    required this.unit,
    required this.quantity,
    this.baseUnitMultiplier = 1,
    required this.unitCost,
    this.lineDiscount = const Money(0),
  });

  Money get subtotal {
    final totalMinorUnits = (unitCost.minorUnits * quantity.rawValue) ~/ quantity.scale;
    return Money(totalMinorUnits, currency: unitCost.currency);
  }

  Money get netTotal {
    return (subtotal - lineDiscount).clampAtZero();
  }

  Quantity get totalBaseQuantity {
    return Quantity(
      quantity.rawValue * baseUnitMultiplier,
      scale: quantity.scale,
    );
  }

  PurchaseCartItem copyWith({
    String? id,
    Product? product,
    Unit? unit,
    Quantity? quantity,
    int? baseUnitMultiplier,
    Money? unitCost,
    Money? lineDiscount,
  }) {
    return PurchaseCartItem(
      id: id ?? this.id,
      product: product ?? this.product,
      unit: unit ?? this.unit,
      quantity: quantity ?? this.quantity,
      baseUnitMultiplier: baseUnitMultiplier ?? this.baseUnitMultiplier,
      unitCost: unitCost ?? this.unitCost,
      lineDiscount: lineDiscount ?? this.lineDiscount,
    );
  }
}

class PurchaseCart {
  final String? supplierId;
  final String? supplierName;
  final String? supplierInvoiceNumber;
  final PurchasePaymentTerms paymentTerms;
  final DateTime? dueDate;
  final List<PurchaseCartItem> items;
  final Money invoiceDiscount;
  final Money taxAmount;

  PurchaseCart({
    this.supplierId,
    this.supplierName,
    this.supplierInvoiceNumber,
    this.paymentTerms = PurchasePaymentTerms.immediate,
    this.dueDate,
    this.items = const [],
    this.invoiceDiscount = const Money(0),
    this.taxAmount = const Money(0),
  });

  bool get isEmpty => items.isEmpty;
  bool get isNotEmpty => items.isNotEmpty;
  int get itemCount => items.length;

  Money get subtotal {
    return items.fold(Money.zero(), (sum, item) => sum + item.netTotal);
  }

  Money get total {
    return (subtotal - invoiceDiscount + taxAmount).clampAtZero();
  }

  PurchaseCart addItem({
    required Product product,
    required Unit unit,
    Quantity? quantity,
    Money? customCost,
    int baseUnitMultiplier = 1,
  }) {
    final qty = quantity ?? Quantity.integer(1);
    final cost = customCost ?? product.purchaseCost;

    final existingIndex = items.indexWhere(
      (i) => i.product.id == product.id && i.unit.id == unit.id && i.unitCost == cost && i.baseUnitMultiplier == baseUnitMultiplier,
    );

    if (existingIndex >= 0) {
      final existingItem = items[existingIndex];
      final newRawValue = existingItem.quantity.rawValue + qty.rawValue;
      final updatedItem = existingItem.copyWith(
        quantity: Quantity(newRawValue, scale: qty.scale),
      );

      final updatedItems = List<PurchaseCartItem>.from(items);
      updatedItems[existingIndex] = updatedItem;
      return copyWith(items: updatedItems);
    } else {
      final newItem = PurchaseCartItem(
        id: const Uuid().v4(),
        product: product,
        unit: unit,
        quantity: qty,
        baseUnitMultiplier: baseUnitMultiplier,
        unitCost: cost,
      );
      return copyWith(items: [...items, newItem]);
    }
  }

  PurchaseCart updateItemQuantity(String itemId, Quantity newQuantity) {
    if (newQuantity.isZero || newQuantity.isNegative) {
      return removeItem(itemId);
    }
    final updatedItems = items.map((i) {
      return i.id == itemId ? i.copyWith(quantity: newQuantity) : i;
    }).toList();
    return copyWith(items: updatedItems);
  }

  PurchaseCart updateItemCost(String itemId, Money newCost) {
    final updatedItems = items.map((i) {
      return i.id == itemId ? i.copyWith(unitCost: newCost) : i;
    }).toList();
    return copyWith(items: updatedItems);
  }

  PurchaseCart updateItemDiscount(String itemId, Money discount) {
    final updatedItems = items.map((i) {
      return i.id == itemId ? i.copyWith(lineDiscount: discount) : i;
    }).toList();
    return copyWith(items: updatedItems);
  }

  PurchaseCart removeItem(String itemId) {
    final updatedItems = items.where((i) => i.id != itemId).toList();
    return copyWith(items: updatedItems);
  }

  PurchaseCart applyInvoiceDiscount(Money discount) {
    return copyWith(invoiceDiscount: discount);
  }

  PurchaseCart setInvoiceDiscount(Money discount) {
    return copyWith(invoiceDiscount: discount);
  }

  PurchaseCart setTaxAmount(Money tax) {
    return copyWith(taxAmount: tax);
  }

  PurchaseCart setSupplier(String id, String name) {
    return copyWith(supplierId: id, supplierName: name);
  }

  PurchaseCart setSupplierInvoiceNumber(String? number) {
    return copyWith(supplierInvoiceNumber: number);
  }

  PurchaseCart setPaymentTerms(PurchasePaymentTerms terms, {DateTime? dueDate}) {
    return copyWith(paymentTerms: terms, dueDate: dueDate);
  }

  PurchaseCart copyWith({
    String? supplierId,
    String? supplierName,
    String? supplierInvoiceNumber,
    PurchasePaymentTerms? paymentTerms,
    DateTime? dueDate,
    List<PurchaseCartItem>? items,
    Money? invoiceDiscount,
    Money? taxAmount,
  }) {
    return PurchaseCart(
      supplierId: supplierId ?? this.supplierId,
      supplierName: supplierName ?? this.supplierName,
      supplierInvoiceNumber: supplierInvoiceNumber ?? this.supplierInvoiceNumber,
      paymentTerms: paymentTerms ?? this.paymentTerms,
      dueDate: dueDate ?? this.dueDate,
      items: items ?? this.items,
      invoiceDiscount: invoiceDiscount ?? this.invoiceDiscount,
      taxAmount: taxAmount ?? this.taxAmount,
    );
  }
}
