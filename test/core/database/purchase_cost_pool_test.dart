import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/database/invoice_revision_snapshot.dart';
import 'package:mini_business_os/core/database/purchase_cost_pool.dart';

void main() {
  test(
    'replays fractional issue costs before calculating inventory credit',
    () {
      final firstDate = DateTime(2026, 11, 19);
      final secondDate = DateTime(2026, 11, 20);
      final saleDate = DateTime(2026, 11, 21);

      StockMovementEntry movement({
        required String id,
        required String type,
        required int quantity,
        required int value,
        required DateTime date,
      }) => StockMovementEntry(
        id: id,
        merchantId: 'merchant',
        branchId: 'branch',
        productId: 'product',
        movementType: type,
        quantityValue: BigInt.from(quantity),
        inventoryValueDelta: BigInt.from(value),
        quantityScale: 1,
        costPrice: 1,
        referenceType: '${type}_invoice',
        referenceId: id,
        createdAt: date,
      );

      PurchaseItemEntry purchase(String id, int quantity, DateTime date) =>
          PurchaseItemEntry(
            id: 'line-$id',
            purchaseId: id,
            productId: 'product',
            productName: 'Product',
            unitId: 'unit',
            unitName: 'Unit',
            quantityValue: quantity,
            quantityScale: 1,
            baseUnitMultiplier: 1,
            unitCost: 1,
            discountAmount: 0,
            totalCost: 1,
            previousAverageCost: id == 'first' ? 0 : 1,
            newAverageCost: 1,
            createdAt: date,
          );

      final first = movement(
        id: 'first',
        type: 'purchase',
        quantity: 1,
        value: 100,
        date: firstDate,
      );
      final second = movement(
        id: 'second',
        type: 'purchase',
        quantity: 2,
        value: 100,
        date: secondDate,
      );
      final issue = movement(
        id: 'sale',
        type: 'sale',
        quantity: -1,
        value: -67,
        date: saleDate,
      );
      final saleLine = SaleItemEntry(
        id: 'sale-line',
        saleId: 'sale',
        productId: 'product',
        productName: 'Product',
        unitId: 'unit',
        unitName: 'Unit',
        quantityValue: 1,
        issuedInventoryValue: BigInt.from(67),
        quantityScale: 1,
        baseUnitMultiplier: 1,
        unitPrice: 1,
        costPriceSnapshot: 1,
        discountAmount: 0,
        totalPrice: 1,
        createdAt: saleDate,
      );
      final result = replayPurchaseCostPool(
        receipt: first,
        history: [
          (
            movement: first,
            purchase: purchase('first', 1, firstDate),
            sale: null,
            credit: null,
          ),
          (
            movement: second,
            purchase: purchase('second', 2, secondDate),
            sale: null,
            credit: null,
          ),
          (movement: issue, purchase: null, sale: saleLine, credit: null),
        ],
        previousNet: 1,
        netCredit: 1,
        asOf: saleDate,
      );
      expect(result.quantity, BigInt.from(2));
      expect(result.value, BigInt.from(133));
      expect(result.inventoryCredit, BigInt.from(66));
      expect(BigInt.from(100) - result.inventoryCredit, BigInt.from(34));
      expect(result.lastReceiptId, 'second');
      expect(result.saleMovementIds, ['sale']);
    },
  );
  test('replays legacy correction rounding before a later receipt', () {
    final firstDate = DateTime(2026, 11, 19);
    final saleDate = DateTime(2026, 11, 20);
    final creditDate = DateTime(2026, 11, 21);
    final secondDate = DateTime(2026, 11, 22);

    StockMovementEntry movement({
      required String id,
      required String type,
      required int quantity,
      required int value,
      required int cost,
      required String referenceType,
      required String referenceId,
      required DateTime date,
    }) => StockMovementEntry(
      id: id,
      merchantId: 'merchant',
      branchId: 'branch',
      productId: 'product',
      movementType: type,
      quantityValue: BigInt.from(quantity),
      inventoryValueDelta: BigInt.from(value),
      quantityScale: 1000,
      costPrice: cost,
      referenceType: referenceType,
      referenceId: referenceId,
      createdAt: date,
    );
    PurchaseItemEntry purchase(String id, DateTime date, int previous) =>
        PurchaseItemEntry(
          id: 'line-$id',
          purchaseId: id,
          productId: 'product',
          productName: 'Product',
          unitId: 'unit',
          unitName: 'Unit',
          quantityValue: 1000,
          quantityScale: 1000,
          baseUnitMultiplier: 1,
          unitCost: 2,
          discountAmount: 0,
          totalCost: 2,
          previousAverageCost: previous,
          newAverageCost: 2,
          createdAt: date,
        );
    final first = movement(
      id: 'receipt-a',
      type: 'purchase',
      quantity: 1000,
      value: 200,
      cost: 2,
      referenceType: 'purchase_invoice',
      referenceId: 'a',
      date: firstDate,
    );
    final sale = movement(
      id: 'sale-movement',
      type: 'sale',
      quantity: -125,
      value: -25,
      cost: 2,
      referenceType: 'sale_invoice',
      referenceId: 'sale',
      date: saleDate,
    );
    final credit = movement(
      id: 'credit-movement',
      type: 'purchase_price_revaluation',
      quantity: 0,
      value: -87,
      cost: 1,
      referenceType: 'invoice_price_revision',
      referenceId: 'revision',
      date: creditDate,
    );
    final second = movement(
      id: 'receipt-b',
      type: 'purchase',
      quantity: 1000,
      value: 200,
      cost: 2,
      referenceType: 'purchase_invoice',
      referenceId: 'b',
      date: secondDate,
    );
    final saleLine = SaleItemEntry(
      id: 'sale-line',
      saleId: 'sale',
      productId: 'product',
      productName: 'Product',
      unitId: 'unit',
      unitName: 'Unit',
      quantityValue: 125,
      issuedInventoryValue: BigInt.from(25),
      quantityScale: 1000,
      baseUnitMultiplier: 1,
      unitPrice: 2,
      costPriceSnapshot: 2,
      discountAmount: 0,
      totalPrice: 1,
      createdAt: saleDate,
    );
    const snapshot = InvoiceRevisionSnapshot(
      invoice: {},
      lines: [],
      notes: null,
    );
    final revision = InvoiceRevisionEntry(
      id: 'revision',
      merchantId: 'merchant',
      branchId: 'branch',
      invoiceKind: 'purchase',
      invoiceId: 'a',
      revisionNumber: 1,
      beforeSnapshot: snapshot.encode(notes: null),
      afterSnapshot: snapshot.encode(
        notes: null,
        purchaseStockIssueIds: ['sale-movement'],
      ),
      reason: 'Supplier credit',
      actorId: 'owner',
      deviceId: 'device',
      creditAmount: 1,
      taxCreditAmount: 0,
      createdAt: creditDate,
      businessTransactionId: 'credit-movement',
    );
    final history = <PurchaseCostPoolEntry>[
      (
        movement: first,
        purchase: purchase('a', firstDate, 0),
        sale: null,
        credit: null,
      ),
      (movement: sale, purchase: null, sale: saleLine, credit: null),
      (movement: credit, purchase: null, sale: null, credit: revision),
      (
        movement: second,
        purchase: purchase('b', secondDate, 1),
        sale: null,
        credit: null,
      ),
    ];
    final result = replayPurchaseCostPool(
      receipt: first,
      history: history,
      previousNet: 1,
      netCredit: 1,
      asOf: secondDate,
    );
    expect(result.value, BigInt.from(288));
    expect(result.inventoryCredit, BigInt.from(88));
    final taxOnly = replayPurchaseCostPool(
      receipt: first,
      history: history,
      previousNet: 1,
      netCredit: 0,
      asOf: secondDate,
    );
    expect(taxOnly.inventoryCredit, BigInt.zero);
  });
}
