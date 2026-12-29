import 'package:flutter_test/flutter_test.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/features/commercial/domain/feature_access.dart';
import 'package:mini_business_os/features/auth/domain/models/app_capability.dart';
import 'package:mini_business_os/features/products/domain/services/replacement_pricing.dart';

void main() {
  test('cashier receives only the alert capability, not profit access', () {
    const grants = {'replacement_cost'};
    expect(
      canUse(
        ValueFeature.replacementCost,
        AppCapability.createSale,
        grants,
        staffAllowed: true,
        enabled: true,
      ),
      isTrue,
    );
    expect(
      canUse(
        ValueFeature.replacementCost,
        AppCapability.viewProfitReports,
        grants,
        staffAllowed: false,
        enabled: true,
      ),
      isFalse,
    );
    expect(
      canUse(
        ValueFeature.replacementCost,
        AppCapability.createSale,
        grants,
        staffAllowed: true,
        enabled: false,
      ),
      isFalse,
    );
  });
  test('normalizes a carton and rounds the target margin upward', () {
    final quote = ReplacementQuote.manual(
      id: 'q',
      productId: 'p',
      supplierId: 's',
      packPriceMinor: 168000,
      packSize: 12,
      observedAt: DateTime.utc(2026),
      expiresAt: DateTime.utc(2027),
      currency: 'EGP',
    );
    expect(quote.unitCostMinor, 14000);
    final advice = assessPrice(quote, 13000, 2000);
    expect(advice.gapMinor, -1000);
    expect(advice.suggestedMinor, 17500);
  });

  test('rejects invalid inputs and rounds fractional minor units upward', () {
    expect(
      () => ReplacementQuote.manual(
        id: 'q',
        productId: 'p',
        supplierId: 's',
        packPriceMinor: -1,
        packSize: 1,
        observedAt: DateTime.utc(2026),
        expiresAt: DateTime.utc(2027),
        currency: 'EGP',
      ),
      throwsArgumentError,
    );
    final quote = ReplacementQuote.manual(
      id: 'q',
      productId: 'p',
      supplierId: 's',
      packPriceMinor: 101,
      packSize: 3,
      observedAt: DateTime.utc(2026),
      expiresAt: DateTime.utc(2027),
      currency: 'EGP',
    );
    expect(quote.unitCostMinor, 34);
    expect(() => assessPrice(quote, 100, 10000), throwsArgumentError);
  });

  test(
    'approval detects collisions, expires quotes and records audited undo',
    () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      await db
          .into(db.merchants)
          .insert(
            MerchantsCompanion.insert(
              id: 'm',
              merchantCode: 'M',
              businessName: 'Shop',
              businessPreset: 'general_trade',
            ),
          );
      await db
          .into(db.branches)
          .insert(
            BranchesCompanion.insert(
              id: 'b',
              merchantId: 'm',
              branchCode: 'B',
              name: 'Branch',
            ),
          );
      await db
          .into(db.units)
          .insert(
            UnitsCompanion.insert(
              id: 'u',
              merchantId: 'm',
              branchId: const Value('b'),
              name: 'Meter',
              symbol: 'm',
            ),
          );
      await db
          .into(db.products)
          .insert(
            ProductsCompanion.insert(
              id: 'p',
              merchantId: 'm',
              branchId: const Value('b'),
              name: 'Fabric',
              baseUnitId: 'u',
              defaultSellingPrice: 13000,
              purchaseCost: 10000,
            ),
          );
      await db
          .into(db.suppliers)
          .insert(
            SuppliersCompanion.insert(
              id: 's',
              merchantId: 'm',
              branchId: const Value('b'),
              name: 'Supplier',
            ),
          );
      final scope = CommercialScope.forTesting(db, 'm', 'b', 'owner');
      final service = ReplacementPricing(scope);
      final now = DateTime.now().toUtc();
      final quote = ReplacementQuote.manual(
        id: 'q',
        productId: 'p',
        supplierId: 's',
        packPriceMinor: 168000,
        packSize: 12,
        observedAt: now.subtract(const Duration(days: 1)),
        expiresAt: now.add(const Duration(days: 1)),
        currency: 'EGP',
      );
      await service.saveQuote(quote);
      expect((await service.validQuotes()).single.unitCostMinor, 14000);
      expect(
        await service.validQuotes(now: now.add(const Duration(days: 2))),
        isEmpty,
      );
      final first = (await service.preview(2000)).single;
      final second = (await service.preview(2000)).single;
      expect(await service.approve(first), isTrue);
      expect(await service.approve(second), isFalse);
      expect((await db.select(db.products).getSingle()).purchaseCost, 10000);
      final change = (await scope.rows('price_changes')).single;
      expect(await service.undo(change['id'] as String), isTrue);
      expect(
        (await db.select(db.products).getSingle()).defaultSellingPrice,
        13000,
      );
      expect(await db.select(db.auditLogs).get(), hasLength(2));
      expect(await service.undo(change['id'] as String), isFalse);
      final stale = (await service.preview(2000)).single;
      await service.saveQuote(
        ReplacementQuote.manual(
          id: 'q',
          productId: 'p',
          supplierId: 's',
          packPriceMinor: 180000,
          packSize: 12,
          observedAt: quote.observedAt,
          expiresAt: quote.expiresAt,
          currency: 'EGP',
        ),
      );
      expect(await service.approve(stale), isFalse);
      await db
          .into(db.merchantSettings)
          .insert(
            MerchantSettingsCompanion.insert(
              merchantId: 'm',
              taxesEnabled: const Value(true),
              pricesIncludeTax: const Value(true),
              defaultTaxRateBasisPoints: const Value(1400),
            ),
          );
      final taxed = (await service.preview(2000)).single;
      expect(taxed.currentNetMinor, 11404);
      expect(taxed.newPriceMinor, 21375);
      await (db.update(
        db.merchantSettings,
      )..where((s) => s.merchantId.equals('m'))).write(
        const MerchantSettingsCompanion(pricesIncludeTax: Value(false)),
      );
      expect(await service.approve(taxed), isFalse);
      await db
          .into(db.purchases)
          .insert(
            PurchasesCompanion.insert(
              id: 'purchase',
              merchantId: 'm',
              branchId: 'b',
              invoiceNumber: 'P1',
              supplierId: 's',
              subtotal: 168000,
              totalAmount: 168000,
              paidAmount: const Value(168000),
              remainingAmount: const Value(0),
              createdAt: Value(now.subtract(const Duration(days: 2))),
            ),
          );
      await db
          .into(db.purchaseItems)
          .insert(
            PurchaseItemsCompanion.insert(
              id: 'pi',
              purchaseId: 'purchase',
              productId: 'p',
              productName: 'Fabric',
              unitId: 'u',
              unitName: 'Meter',
              quantityValue: 1,
              quantityScale: 1,
              baseUnitMultiplier: const Value(12),
              unitCost: 168000,
              totalCost: 168000,
            ),
          );
      final purchaseQuote = (await service.validQuotes()).singleWhere(
        (q) => q.source == 'purchase',
      );
      expect(purchaseQuote.unitCostMinor, 14000);
      await (db.update(db.purchases)..where((p) => p.id.equals('purchase')))
          .write(const PurchasesCompanion(status: Value('cancelled')));
      expect(
        (await service.validQuotes()).where((q) => q.source == 'purchase'),
        isEmpty,
      );
    },
  );
}
