import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/l10n/app_locale_state.dart';
import '../../../../core/money/invoice_tax.dart';
import '../../../../core/money/money.dart';
import '../../../../core/posting/posting_context.dart';
import '../../domain/models/sale_invoice.dart';
import '../../domain/models/sale_item.dart';
import '../../domain/models/sale_payment.dart';

class SalePostingRequest {
  const SalePostingRequest(this._db);

  final AppDatabase _db;

  Future<({PostingRequest request, InvoiceTaxQuote? taxQuote})> build(
    SaleInvoice sale,
    List<SaleItem> items,
    List<SalePayment> payments, {
    required String sessionId,
    String? approvalId,
  }) async {
    final taxQuote = calculateInvoiceTax(
      invoiceDiscount: sale.discountAmount.minorUnits,
      lines: [for (final item in items) InvoiceTaxLine(
        unitPrice: item.unitPrice.minorUnits,
        quotedSubtotal: item.totalPrice.minorUnits,
        rule: item.taxRule,
      )],
    );
    final terms = await _terms(sale, items, taxQuote);
    if (taxQuote != null && !terms.amountsValid) {
      throw StateError(
        l10n(
          'إجمالي البيع أو ضريبته لا يطابق حساب البنود',
          'Sale total or tax does not match line item calculations',
        ),
      );
    }
    final request = PostingRequest(
      transactionId: sale.id,
      action: saleCheckoutAction,
      merchantId: sale.merchantId,
      branchId: sale.branchId,
      sessionId: sessionId,
      approvalId: approvalId,
      checkoutTerms: terms,
      payloadHash: sha256
          .convert(utf8.encode(jsonEncode(_payload(sale, items, payments, taxQuote))))
          .toString(),
    );
    return (request: request, taxQuote: taxQuote);
  }

  Future<CheckoutApprovalTerms> _terms(
    SaleInvoice sale,
    List<SaleItem> items,
    InvoiceTaxQuote? taxQuote,
  ) async {
    final currency = sale.totalAmount.currency;
    final subtotal = BigInt.from(sale.subtotal.minorUnits);
    final invoiceDiscount = BigInt.from(sale.discountAmount.minorUnits);
    var catalogGross = BigInt.zero;
    var netLines = BigInt.zero;
    var discount = invoiceDiscount;
    var catalogPricesKnown = true;
    var priceChanged = false;
    var valid =
        items.isNotEmpty &&
        subtotal >= BigInt.zero &&
        invoiceDiscount >= BigInt.zero &&
        invoiceDiscount <= subtotal &&
        [
          sale.subtotal,
          sale.discountAmount,
          sale.taxAmount,
          sale.paidAmount,
          sale.remainingAmount,
        ].every(
          (amount) => amount.currency == currency && amount.minorUnits >= 0,
        );
    final catalog = await _catalogFor(sale, items);
    for (final item in items) {
      if (!item.quantity.isPositive ||
          item.quantity.scale <= 0 ||
          [item.unitPrice, item.discountAmount, item.totalPrice].any(
            (amount) => amount.currency != currency || amount.minorUnits < 0,
          )) {
        valid = false;
        continue;
      }
      final catalogPrice = _catalogPrice(catalog, item);
      final quotedPrice = BigInt.from(item.unitPrice.minorUnits);
      final catalogPriceKnown =
          catalogPrice != null && !catalogPrice.isNegative;
      catalogPricesKnown &= catalogPriceKnown;
      final baseline = catalogPriceKnown ? catalogPrice : quotedPrice;
      priceChanged |= baseline != quotedPrice;
      final factor = BigInt.from(item.quantity.rawValue);
      final scale = BigInt.from(item.quantity.scale);
      final listGross = baseline * factor ~/ scale;
      final quotedGross = quotedPrice * factor ~/ scale;
      final lineDiscount = BigInt.from(item.discountAmount.minorUnits);
      final lineNet = quotedGross - lineDiscount;
      if (lineNet < BigInt.zero ||
          lineNet != BigInt.from(item.totalPrice.minorUnits)) {
        valid = false;
      }
      catalogGross += listGross;
      netLines += lineNet;
      discount += lineDiscount;
      if (listGross > quotedGross) discount += listGross - quotedGross;
    }
    valid &=
        (taxQuote?.matches(
          subtotal: sale.subtotal.minorUnits,
          taxAmount: sale.taxAmount.minorUnits,
          total: sale.totalAmount.minorUnits,
        ) ?? (netLines == subtotal)) &&
        catalogGross.isValidInt &&
        discount.isValidInt &&
        subtotal - invoiceDiscount + BigInt.from(sale.taxAmount.minorUnits) ==
            BigInt.from(sale.totalAmount.minorUnits);
    return CheckoutApprovalTerms(
      documentRevision: sale.updatedAt.microsecondsSinceEpoch.toString(),
      amountMinor: sale.totalAmount.minorUnits,
      currency: currency.code,
      catalogGrossMinor: valid ? catalogGross.toInt() : 0,
      discountMinor: valid ? discount.toInt() : 0,
      catalogPricesKnown: catalogPricesKnown,
      priceChanged: priceChanged,
      amountsValid: valid,
    );
  }

  Future<
    ({Map<String, ProductEntry> products, List<ProductUnitEntry> packages})
  >
  _catalogFor(SaleInvoice sale, List<SaleItem> items) async {
    final ids = items.map((item) => item.productId).toSet();
    if (ids.isEmpty) {
      return (
        products: const <String, ProductEntry>{},
        packages: const <ProductUnitEntry>[],
      );
    }
    final products =
        await (_db.select(_db.products)..where(
              (row) =>
                  row.id.isIn(ids) &
                  row.merchantId.equals(sale.merchantId) &
                  row.branchId.equals(sale.branchId),
            ))
            .get();
    final packages = await (_db.select(
      _db.productUnits,
    )..where((row) => row.productId.isIn(ids))).get();
    return (
      products: {for (final row in products) row.id: row},
      packages: packages,
    );
  }

  BigInt? _catalogPrice(
    ({Map<String, ProductEntry> products, List<ProductUnitEntry> packages})
    catalog,
    SaleItem item,
  ) {
    final product = catalog.products[item.productId];
    if (product == null) return null;
    final base = BigInt.from(product.defaultSellingPrice);
    if (product.baseUnitId == item.unitId && item.baseUnitMultiplier == 1) {
      return base;
    }
    final prices = catalog.packages
        .where(
          (row) =>
              row.productId == item.productId &&
              row.unitId == item.unitId &&
              row.conversionFactor == item.baseUnitMultiplier,
        )
        .map(
          (row) => row.sellingPrice != null
              ? BigInt.from(row.sellingPrice!)
              : base * BigInt.from(row.conversionFactor),
        )
        .toSet();
    return prices.singleOrNull;
  }

  List<Object?> _payload(
    SaleInvoice sale,
    List<SaleItem> items,
    List<SalePayment> payments,
    InvoiceTaxQuote? taxQuote,
  ) => [
    taxQuote == null ? 'sale-v1' : 'sale-v2',
    sale.id,
    sale.merchantId,
    sale.branchId,
    sale.invoiceNumber,
    sale.customerId,
    _money(sale.subtotal),
    _money(sale.discountAmount),
    _money(sale.taxAmount),
    _money(sale.totalAmount),
    _money(sale.paidAmount),
    _money(sale.remainingAmount),
    sale.paymentStatus.name,
    sale.status.name,
    sale.notes,
    sale.createdAt.microsecondsSinceEpoch,
    sale.updatedAt.microsecondsSinceEpoch,
    for (final (index, item) in items.indexed)
      [
        item.id,
        item.productId,
        item.productName,
        item.productBarcode,
        item.unitId,
        item.unitName,
        item.quantity.rawValue,
        item.quantity.scale,
        item.baseUnitMultiplier,
        _money(item.unitPrice),
        _money(item.costPriceSnapshot),
        _money(item.discountAmount),
        _money(item.totalPrice),
        if (item.rollSelection != null) item.rollSelection!.toJson(),
        if (taxQuote != null) _taxFields(taxQuote.lines[index]),
      ],
    [
      for (final payment in payments)
        [
          payment.id,
          payment.moneyAccountId,
          _money(payment.amount),
          payment.paymentMethod.name,
          payment.referenceNumber,
          payment.notes,
        ],
    ],
  ];

  List<Object> _taxFields(InvoiceLineTax tax) => [
    tax.rule.mode.name, tax.rule.rateBasisPoints, tax.discountShare,
    tax.unitNetPrice, tax.unitGrossPrice, tax.netAmount, tax.taxAmount,
  ];

  List<Object> _money(Money value) => [value.minorUnits, value.currency.code];
}
