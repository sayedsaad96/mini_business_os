import 'package:drift/drift.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/database/invoice_price_revision.dart';
import '../../../../core/l10n/app_locale_state.dart';
import '../../../../core/money/money.dart';
import '../../../../core/quantity/quantity.dart';
import '../../domain/models/return_enums.dart';
import '../../domain/models/return_item_record.dart';
import '../../domain/models/return_record.dart';
import '../../domain/models/source_return_pricing.dart';

typedef _SourceLine = ({
  String id,
  String productId,
  String unitId,
  int multiplier,
  Quantity quantity,
  int unitPrice,
  int subtotal,
  int? discount,
  int? tax,
  int? netAmount,
});

class SourceReturnPricingLoader {
  const SourceReturnPricingLoader(this._db);

  final AppDatabase _db;

  Future<Map<String, SourceReturnPricing>> load({
    required String merchantId,
    required String branchId,
    required String invoiceId,
    required ReturnType type,
  }) async => {
    for (final entry in (await _load(
      merchantId,
      branchId,
      invoiceId,
      type,
    )).entries)
      entry.key: entry.value.pricing,
  };

  Future<void> validate(
    ReturnRecord record,
    List<ReturnItemRecord> items,
    String? invoiceId,
  ) async {
    if (record.sourceInvoiceId != null && record.sourceInvoiceId != invoiceId) {
      throw StateError(
        l10n(
          'مرجع الفاتورة الأصلية لا يطابق المرتجع',
          'Original invoice reference does not match this return',
        ),
      );
    }
    if (invoiceId == null) {
      if (items.any((item) => item.sourceInvoiceItemId != null)) {
        throw StateError(
          l10n(
            'حدد الفاتورة الأصلية لبنود المرتجع',
            'Specify the original invoice for the return items',
          ),
        );
      }
      return;
    }
    final quotes = await _load(
      record.merchantId,
      record.branchId,
      invoiceId,
      record.returnType,
    );
    final used = <String>{};
    var net = BigInt.zero;
    var tax = BigInt.zero;
    for (final item in items) {
      final id = item.sourceInvoiceItemId;
      final option = quotes[id];
      if (id == null ||
          option == null ||
          !used.add(id) ||
          item.productId != option.source.productId ||
          item.unitId != option.source.unitId ||
          item.baseUnitMultiplier != option.source.multiplier ||
          item.unitPrice.minorUnits != option.source.unitPrice) {
        throw StateError(
          l10n(
            'بند المرتجع لا يطابق البند الأصلي في الفاتورة',
            'Return item does not match the original invoice line',
          ),
        );
      }
      final amounts = option.pricing.quote(item.quantity);
      if (item.totalAmount != amounts.subtotal ||
          (item.taxAmount ?? const Money(0)) != amounts.taxAmount ||
          (option.pricing.originalTax.isPositive && item.taxAmount == null)) {
        throw StateError(
          l10n(
            'تغيّرت قيمة المرتجع. أعد تحميل الفاتورة الأصلية',
            'Return value has changed. Reload the original invoice',
          ),
        );
      }
      net += BigInt.from(amounts.subtotal.minorUnits);
      tax += BigInt.from(amounts.taxAmount.minorUnits);
    }
    if (items.isEmpty ||
        net != BigInt.from(record.subtotal.minorUnits) ||
        tax != BigInt.from(record.taxAmount.minorUnits) ||
        net + tax != BigInt.from(record.totalAmount.minorUnits)) {
      throw StateError(
        l10n(
          'إجمالي المرتجع والضريبة لا يطابقان الفاتورة الأصلية',
          'Return total and tax do not match the original invoice',
        ),
      );
    }
  }

  Future<Map<String, ({_SourceLine source, SourceReturnPricing pricing})>>
  _load(
    String merchantId,
    String branchId,
    String invoiceId,
    ReturnType type,
  ) async {
    final header = type == ReturnType.saleReturn
        ? await _sale(merchantId, branchId, invoiceId)
        : await _purchase(merchantId, branchId, invoiceId);
    final historical = header.lines.every((line) => line.discount == null);
    if (header.lines.isEmpty ||
        (historical && (header.discount != 0 || header.tax != 0))) {
      _unavailable();
    }
    var invoiceDiscount = BigInt.zero;
    var invoiceTax = BigInt.zero;
    var invoiceNet = BigInt.zero;
    final sourceLines = {for (final line in header.lines) line.id: line};
    for (final line in header.lines) {
      final discount = historical ? 0 : line.discount;
      final tax = historical ? 0 : line.tax;
      if (discount == null ||
          tax == null ||
          discount < 0 ||
          tax < 0 ||
          discount > line.subtotal ||
          (line.netAmount?.isNegative ?? false) ||
          !line.quantity.isPositive ||
          line.quantity.scale <= 0 ||
          line.multiplier <= 0) {
        _unavailable();
      }
      invoiceDiscount += BigInt.from(discount);
      invoiceTax += BigInt.from(tax);
      invoiceNet += BigInt.from(line.netAmount ?? (line.subtotal - discount));
    }
    if (invoiceDiscount != BigInt.from(header.discount) ||
        invoiceTax != BigInt.from(header.tax) ||
        invoiceNet + invoiceTax != BigInt.from(header.total)) {
      _unavailable();
    }

    final history =
        await (_db.select(_db.returns).join([
              leftOuterJoin(
                _db.returnItems,
                _db.returnItems.returnId.equalsExp(_db.returns.id),
              ),
            ])..where(
              _db.returns.merchantId.equals(merchantId) &
                  _db.returns.branchId.equals(branchId) &
                  _db.returns.sourceInvoiceId.equals(invoiceId) &
                  _db.returns.returnType.equals(type.toDbString()),
            ))
            .get();
    final previous =
        <String, ({BigInt quantity, BigInt subtotal, BigInt tax})>{};
    final postedReturns =
        <String, ({ReturnEntry header, BigInt subtotal, BigInt tax})>{};
    for (final entry in history) {
      final header = entry.readTable(_db.returns);
      final item = entry.readTableOrNull(_db.returnItems);
      final source = sourceLines[item?.sourceInvoiceItemId];
      final scale = item?.quantityScale;
      final tax = item?.lineTaxAmount ?? (header.taxAmount == 0 ? 0 : null);
      if (item == null ||
          source == null ||
          scale == null ||
          scale <= 0 ||
          tax == null ||
          tax < 0 ||
          item.totalAmount < 0 ||
          item.quantity <= 0 ||
          item.productId != source.productId ||
          item.unitId != source.unitId ||
          item.baseUnitMultiplier != source.multiplier) {
        _unavailable();
      }
      final quantity =
          BigInt.from(item.quantity) * BigInt.from(source.quantity.scale);
      final denominator = BigInt.from(scale);
      if (quantity % denominator != BigInt.zero) _unavailable();
      final subtotal = BigInt.from(item.totalAmount);
      final allocatedTax = BigInt.from(tax);
      final prior = previous[source.id];
      previous[source.id] = (
        quantity: (prior?.quantity ?? BigInt.zero) + quantity ~/ denominator,
        subtotal: (prior?.subtotal ?? BigInt.zero) + subtotal,
        tax: (prior?.tax ?? BigInt.zero) + allocatedTax,
      );
      final posted = postedReturns[header.id];
      postedReturns[header.id] = (
        header: header,
        subtotal: (posted?.subtotal ?? BigInt.zero) + subtotal,
        tax: (posted?.tax ?? BigInt.zero) + allocatedTax,
      );
    }
    for (final (:header, :subtotal, :tax) in postedReturns.values) {
      if (subtotal != BigInt.from(header.subtotal) ||
          tax != BigInt.from(header.taxAmount) ||
          subtotal + tax != BigInt.from(header.totalAmount)) {
        _unavailable();
      }
    }
    final result =
        <String, ({_SourceLine source, SourceReturnPricing pricing})>{};
    for (final source in header.lines) {
      final prior = previous[source.id];
      final raw = prior?.quantity ?? BigInt.zero;
      if (raw > BigInt.from(source.quantity.rawValue)) _unavailable();
      final pricing = SourceReturnPricing(
        originalQuantity: source.quantity,
        returnedQuantity: Quantity(raw.toInt(), scale: source.quantity.scale),
        originalSubtotal: Money(source.netAmount ?? (source.subtotal - (source.discount ?? 0))),
        originalTax: Money(historical ? 0 : source.tax!),
      );
      if (prior != null) {
        final used = pricing.cumulativeAmounts(raw.toInt());
        if (prior.subtotal != BigInt.from(used.subtotal.minorUnits) ||
            prior.tax != BigInt.from(used.taxAmount.minorUnits)) {
          _unavailable();
        }
      }
      result[source.id] = (source: source, pricing: pricing);
    }
    return result;
  }

  Future<({int discount, int tax, int total, List<_SourceLine> lines})> _sale(
    String merchantId,
    String branchId,
    String invoiceId,
  ) async {
    final sale =
        await (_db.select(_db.sales)..where(
              (row) =>
                  row.id.equals(invoiceId) &
                  row.merchantId.equals(merchantId) &
                  row.branchId.equals(branchId) &
                  row.status.isIn([
                    'completed',
                    'partially_returned',
                    'refunded',
                  ]),
            ))
            .getSingleOrNull();
    if (sale == null) {
      throw StateError(
        l10n(
          'فاتورة البيع الأصلية غير متاحة',
          'Original sale invoice is unavailable',
        ),
      );
    }
    final effective = await loadEffectiveSalePrices(_db, sale);
    return (
      discount: sale.discountAmount,
      tax: effective.sale.taxAmount,
      total: effective.sale.totalAmount,
      lines: [
        for (final row in effective.items)
          (
            id: row.id,
            productId: row.productId,
            unitId: row.unitId,
            multiplier: row.baseUnitMultiplier,
            quantity: Quantity(row.quantityValue, scale: row.quantityScale),
            unitPrice: row.unitPrice,
            subtotal: row.totalPrice,
            discount: row.invoiceDiscountShare,
            tax: row.lineTaxAmount,
            netAmount: row.lineNetAmount,
          ),
      ],
    );
  }

  Future<({int discount, int tax, int total, List<_SourceLine> lines})>
  _purchase(String merchantId, String branchId, String invoiceId) async {
    final purchase =
        await (_db.select(_db.purchases)..where(
              (row) =>
                  row.id.equals(invoiceId) &
                  row.merchantId.equals(merchantId) &
                  row.branchId.equals(branchId) &
                  row.status.isIn(['received', 'partially_returned']),
            ))
            .getSingleOrNull();
    if (purchase == null) {
      throw StateError(
        l10n(
          'فاتورة الشراء الأصلية غير متاحة',
          'Original purchase invoice is unavailable',
        ),
      );
    }
    final effective = await loadEffectivePurchasePrices(_db, purchase);
    return (
      discount: purchase.discountAmount,
      tax: effective.purchase.taxAmount,
      total: effective.purchase.totalAmount,
      lines: [
        for (final row in effective.items)
          (
            id: row.id,
            productId: row.productId,
            unitId: row.unitId,
            multiplier: row.baseUnitMultiplier,
            quantity: Quantity(row.quantityValue, scale: row.quantityScale),
            unitPrice: row.unitCost,
            subtotal: row.totalCost,
            discount: row.invoiceDiscountShare,
            tax: row.lineTaxAmount,
            netAmount: row.lineNetAmount,
          ),
      ],
    );
  }

  Never _unavailable() => throw StateError(
    l10n(
      'بيانات الخصم أو الضريبة أو المرتجعات السابقة تحتاج مراجعة قبل حساب المرتجع المرتبط',
      'Discount, tax, or prior return data needs review before calculating the linked return',
    ),
  );
}
