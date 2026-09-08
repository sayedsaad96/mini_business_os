import 'package:uuid/uuid.dart';
import '../../../../core/money/money.dart';
import '../../../../core/quantity/quantity.dart';
import '../../../products/domain/models/product.dart';
import '../../../products/domain/models/unit.dart';

class CartItem {
  final String id;
  final Product product;
  final Unit unit;
  final Quantity quantity;
  final int baseUnitMultiplier;
  final Money unitPrice;
  final Money costPrice;
  final Money lineDiscount;

  const CartItem({
    required this.id,
    required this.product,
    required this.unit,
    required this.quantity,
    this.baseUnitMultiplier = 1,
    required this.unitPrice,
    required this.costPrice,
    this.lineDiscount = const Money(0),
  });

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
    String? id,
    Product? product,
    Unit? unit,
    Quantity? quantity,
    int? baseUnitMultiplier,
    Money? unitPrice,
    Money? costPrice,
    Money? lineDiscount,
  }) {
    return CartItem(
      id: id ?? this.id,
      product: product ?? this.product,
      unit: unit ?? this.unit,
      quantity: quantity ?? this.quantity,
      baseUnitMultiplier: baseUnitMultiplier ?? this.baseUnitMultiplier,
      unitPrice: unitPrice ?? this.unitPrice,
      costPrice: costPrice ?? this.costPrice,
      lineDiscount: lineDiscount ?? this.lineDiscount,
    );
  }
}

class Cart {
  final String customerId;
  final String customerName;
  final List<CartItem> items;
  final Money invoiceDiscount;
  final Money taxAmount;

  Cart({
    this.customerId = 'cust-general-cash',
    this.customerName = 'عميل نقدي عام',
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

  Cart addItem({
    required Product product,
    required Unit unit,
    Quantity? quantity,
    Money? customPrice,
    int baseUnitMultiplier = 1,
  }) {
    final qty = quantity ?? Quantity.integer(1);
    final price = customPrice ?? product.defaultSellingPrice;

    // Check if matching item exists in cart (same product, unit, price, and multiplier)
    final existingIndex = items.indexWhere(
      (i) => i.product.id == product.id && i.unit.id == unit.id && i.unitPrice == price && i.baseUnitMultiplier == baseUnitMultiplier,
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
    return Cart(customerId: customerId, customerName: customerName);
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
      taxAmount: taxAmount ?? this.taxAmount,
    );
  }
}
