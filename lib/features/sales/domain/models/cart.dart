import 'package:uuid/uuid.dart';
import '../../../../core/money/currency.dart';
import '../../../../core/money/invoice_tax.dart';
import '../../../../core/money/money.dart';
import '../../../../core/quantity/quantity.dart';
import '../../../products/domain/models/product.dart';
import '../../../products/domain/models/unit.dart';

import '../../../inventory/domain/models/roll.dart';

class CartItem {
  final RollSelection? rollSelection;
  final String id;
  final Product product;
  final Unit unit;
  final Quantity quantity;
  final int baseUnitMultiplier;
  final Money unitPrice;
  final Money costPrice;
  final Money lineDiscount;
  final InvoiceTaxRule? taxRule;

  CartItem({
    required this.id,
    this.rollSelection,
    required this.product,
    required this.unit,
    required this.quantity,
    this.baseUnitMultiplier = 1,
    required this.unitPrice,
    required this.costPrice,
    Money? lineDiscount,
    this.taxRule,
  }) : lineDiscount = lineDiscount ?? Money.zero(currency: unitPrice.currency);

  Money get subtotal {
    final totalMinorUnits = (unitPrice.minorUnits * quantity.rawValue) ~/ quantity.scale;
    return Money(totalMinorUnits, currency: unitPrice.currency);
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

  CartItem copyWith({
    RollSelection? rollSelection,
    String? id,
    Product? product,
    Unit? unit,
    Quantity? quantity,
    int? baseUnitMultiplier,
    Money? unitPrice,
    Money? costPrice,
    Money? lineDiscount,
    InvoiceTaxRule? taxRule,
    bool clearTaxRule = false,
  }) {
    return CartItem(
      id: id ?? this.id,
      rollSelection: quantity != null || product != null || unit != null ||
              baseUnitMultiplier != null
          ? null
          : rollSelection ?? this.rollSelection,
      product: product ?? this.product,
      unit: unit ?? this.unit,
      quantity: quantity ?? this.quantity,
      baseUnitMultiplier: baseUnitMultiplier ?? this.baseUnitMultiplier,
      unitPrice: unitPrice ?? this.unitPrice,
      costPrice: costPrice ?? this.costPrice,
      lineDiscount: lineDiscount ?? this.lineDiscount,
      taxRule: clearTaxRule ? null : taxRule ?? this.taxRule,
    );
  }
}

class Cart {
  final String customerId;
  final String customerName;
  final List<CartItem> items;
  final Money invoiceDiscount;
  final Money _manualTaxAmount;

  Cart({
    String customerId = 'cust-general-cash',
    String customerName = 'عميل نقدي عام',
    List<CartItem> items = const [],
    Money? invoiceDiscount,
    Money? taxAmount,
  }) : this._internal(
         customerId: customerId,
         customerName: customerName,
         items: items,
         targetCurrency: items.isNotEmpty
             ? items.first.unitPrice.currency
             : (invoiceDiscount?.currency ??
                   taxAmount?.currency ??
                   Currency.egp),
         invoiceDiscount: invoiceDiscount,
         taxAmount: taxAmount,
       );

  Cart._internal({
    required this.customerId,
    required this.customerName,
    required List<CartItem> items,
    required Currency targetCurrency,
    Money? invoiceDiscount,
    Money? taxAmount,
  }) : items = List.unmodifiable(items),
       invoiceDiscount = items.any((item) => item.taxRule != null)
           ? limitInvoiceDiscount(
               _alignZero(invoiceDiscount, targetCurrency),
               items.map((item) => item.netTotal),
             )
           : _alignZero(invoiceDiscount, targetCurrency),
       _manualTaxAmount = _alignZero(taxAmount, targetCurrency);

  static Money _alignZero(Money? value, Currency target) =>
      value == null || value.isZero ? Money.zero(currency: target) : value;

  Currency get currency =>
      items.isNotEmpty ? items.first.unitPrice.currency : invoiceDiscount.currency;

  bool get isEmpty => items.isEmpty;
  bool get isNotEmpty => items.isNotEmpty;
  int get itemCount => items.length;

  bool get isWalkInCustomer =>
      customerId == 'cust-general-cash' || customerName == 'عميل نقدي عام';

  String localizedCustomerName(bool isEnglish) =>
      isEnglish && isWalkInCustomer ? 'Walk-in Customer' : customerName;

  bool get usesLineTax => _taxQuote != null;

  late final InvoiceTaxQuote? _taxQuote = calculateInvoiceTax(
    invoiceDiscount: invoiceDiscount.minorUnits,
    lines: [for (final item in items) InvoiceTaxLine(
      unitPrice: item.unitPrice.minorUnits,
      quotedSubtotal: item.netTotal.minorUnits,
      rule: item.taxRule,
    )],
  );

  Money get taxAmount => _taxQuote == null
      ? _manualTaxAmount : Money(_taxQuote.taxAmount, currency: currency);

  Money get subtotal {
    if (_taxQuote case final tax?) return Money(tax.subtotal, currency: currency);
    return quotedSubtotal;
  }

  Money get quotedSubtotal =>
      items.fold(Money.zero(currency: currency), (sum, item) => sum + item.netTotal);

  Money get total {
    return (subtotal - invoiceDiscount + taxAmount).clampAtZero();
  }

  Cart addItem({
    required Product product,
    required Unit unit,
    Quantity? quantity,
    Money? customPrice,
    int baseUnitMultiplier = 1,
    InvoiceTaxRule? taxRule,
  }) {
    final qty = quantity ?? Quantity.integer(1);
    final price = customPrice ?? product.defaultSellingPrice;

    // Check if matching item exists in cart (same product, unit, price, and multiplier)
    final existingIndex = items.indexWhere(
      (i) => i.rollSelection == null && i.product.id == product.id && i.unit.id == unit.id && i.unitPrice == price && i.baseUnitMultiplier == baseUnitMultiplier,
    );

    if (existingIndex >= 0) {
      final existing = items[existingIndex];
      final updatedQty = existing.quantity + qty;
      final updatedList = List<CartItem>.from(items);
      updatedList[existingIndex] = existing.copyWith(quantity: updatedQty);
      return copyWith(items: updatedList);
    } else {
      final newItem = CartItem(
        id: const Uuid().v4(),
        product: product,
        unit: unit,
        quantity: qty,
        baseUnitMultiplier: baseUnitMultiplier,
        unitPrice: price,
        costPrice: product.purchaseCost,
        taxRule: taxRule,
      );
      return copyWith(items: [...items, newItem]);
    }
  }

  Cart updateItemQuantity(String itemId, Quantity newQuantity) {
    final updatedList = items.map((item) {
      if (item.id == itemId) {
        return item.copyWith(quantity: newQuantity);
      }
      return item;
    }).toList();
    return copyWith(items: updatedList);
  }

  Cart updateItemPrice(String itemId, Money newPrice) {
    final updatedList = items.map((item) {
      if (item.id == itemId) {
        return item.copyWith(unitPrice: newPrice);
      }
      return item;
    }).toList();
    return copyWith(items: updatedList);
  }

  Cart updateItemDiscount(String itemId, Money discount) {
    final updatedList = items.map((item) {
      if (item.id == itemId) {
        return item.copyWith(lineDiscount: discount);
      }
      return item;
    }).toList();
    return copyWith(items: updatedList);
  }

  Cart setLineTax(String itemId, InvoiceTaxRule? rule) {
    if (!items.any((item) => item.id == itemId)) return this;
    return copyWith(
      items: [for (final item in items)
        item.id == itemId ? item.copyWith(taxRule: rule, clearTaxRule: rule == null) : item],
      taxAmount: rule == null ? null : Money.zero(currency: _manualTaxAmount.currency),
    );
  }

  Cart removeItem(String itemId) {
    final updatedList = items.where((i) => i.id != itemId).toList();
    return copyWith(items: updatedList);
  }

  Cart setCustomer(String id, String name) {
    return copyWith(customerId: id, customerName: name);
  }

  Cart applyInvoiceDiscount(Money discount) {
    return copyWith(invoiceDiscount: discount);
  }

  Cart clear() {
    return Cart(
      customerId: customerId,
      customerName: customerName,
      invoiceDiscount: Money.zero(currency: currency),
      taxAmount: Money.zero(currency: currency),
    );
  }

  Cart copyWith({
    String? customerId,
    String? customerName,
    List<CartItem>? items,
    Money? invoiceDiscount,
    Money? taxAmount,
  }) {
    return Cart(
      customerId: customerId ?? this.customerId,
      customerName: customerName ?? this.customerName,
      items: items ?? this.items,
      invoiceDiscount: invoiceDiscount ?? this.invoiceDiscount,
      taxAmount: taxAmount ?? _manualTaxAmount,
    );
  }
}
