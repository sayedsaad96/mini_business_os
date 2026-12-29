import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/money/money.dart';
import 'package:mini_business_os/core/posting/posting_context.dart';
import 'package:mini_business_os/core/posting/posting_gateway.dart';
import 'package:mini_business_os/core/quantity/quantity.dart';
import 'package:mini_business_os/features/auth/domain/models/app_capability.dart';
import 'package:mini_business_os/features/backup/data/repositories/backup_repository_impl.dart';
import 'package:mini_business_os/features/backup/data/services/backup_deserializer.dart';
import 'package:mini_business_os/features/backup/data/services/backup_serializer.dart';
import 'package:mini_business_os/features/commercial/domain/feature_access.dart';
import 'package:mini_business_os/features/inventory/domain/services/roll_allocation.dart';
import 'package:mini_business_os/features/returns/data/repositories/return_repository_impl.dart';
import 'package:mini_business_os/features/returns/domain/models/return_enums.dart';
import 'package:mini_business_os/features/returns/domain/models/return_record.dart';
import 'package:mini_business_os/features/returns/domain/models/return_item_record.dart';
import 'package:mini_business_os/features/sales/data/repositories/sale_repository_impl.dart';
import 'package:mini_business_os/features/sales/domain/models/sale_invoice.dart';
import 'package:mini_business_os/features/sales/domain/models/sale_item.dart';

import '../../support/fixture_checkout_authorization.dart';
import '../../support/staff_pin_fixture.dart';

class _Authority extends FixtureCheckoutAuthorization
    implements PostingAuthority {
  _Authority(super.db);
  @override
  Future<PostingContext> resolve(PostingRequest request, String sessionId) =>
      authorizeCheckout(
        merchantId: 'm',
        branchId: 'b',
        sessionId: sessionId,
        deviceId: 'd',
        cashierId: 'u',
      );
  @override
  Future<void> authorize(
    PostingRequest request,
    PostingContext context,
  ) async {}
}

Roll roll(int m, {String color = 'blue', int width = 1500}) => Roll(
  barcode: 'B$m',
  color: color,
  shade: 'navy',
  widthMm: width,
  location: 'A1',
  remainingRaw: m * 1000,
  source: 'Receipt 1',
);
const six = Quantity(6000, scale: 1000);
const ten = Quantity(10000, scale: 1000);
const any = CutConstraints();
final rolls = [roll(8), roll(7), roll(5)];

void main() {
  test('fabric grant, staff capability and rollout must all match', () {
    bool allowed(AppCapability capability, {bool enabled = true, bool staff = true}) =>
        canUse(ValueFeature.verticalTools, capability, {'vertical_tools'},
            staffAllowed: staff, enabled: enabled);
    expect(allowed(AppCapability.createSale), isTrue);
    expect(allowed(AppCapability.manageInventory, staff: false), isFalse);
    expect(allowed(AppCapability.createSale, enabled: false), isFalse);
    expect(allowed(AppCapability.viewProfitReports), isFalse);
  });

  test('shortest adequate continuous piece, filters and exact threshold', () {
    final no = proposeCut(ten, rolls, any);
    expect(no.canCut, isFalse);
    expect(no.longestRaw, 8000);
    final yes = proposeCut(
      six,
      rolls,
      const CutConstraints(
        color: 'Blue',
        widthMm: 1500,
        shade: 'navy',
        thresholdRaw: 1000,
      ),
    );
    expect(yes.roll!.barcode, 'B7');
    expect(yes.sellableRaw, 1000);
    expect(yes.wasteRaw, 0);
    expect(
      proposeCut(six, rolls, const CutConstraints(thresholdRaw: 1001)).wasteRaw,
      1000,
    );
    expect(
      proposeCut(six, rolls, const CutConstraints(widthMm: 900)).canCut,
      isFalse,
    );
    expect(
      proposeCut(six, rolls, const CutConstraints(shade: 'light')).canCut,
      isFalse,
    );
    expect(
      proposeCut(six, rolls, const CutConstraints(color: 'green')).canCut,
      isFalse,
    );
    expect(
      proposeCut(
        six,
        rolls,
        const CutConstraints(barcode: 'B8'),
      ).roll!.remainingRaw,
      8000,
    );
  });

  late AppDatabase db;
  late CommercialScope scope;
  late RollAllocation service;
  late SaleRepositoryImpl sales;
  late ReturnRepositoryImpl returns;
  final now = DateTime.now();
  Future<RollPosition> count({int threshold = 500}) async {
    final snapshot = await service.position('p');
    await service.reconcile(snapshot, rolls, thresholdRaw: threshold);
    return (await service.forSale('p'))!;
  }

  Future<String> sell(
    RollSelection? selected, {
    String id = 'sale',
    SaleRepositoryImpl? repo,
    bool mixed = false,
    bool duplicateLine = false,
    RollSelection? second,
  }) async {
    final amount = Money(
      mixed
          ? 6100
          : duplicateLine || second != null
          ? 12000
          : 6000,
    );
    final sale = SaleInvoice(
      id: id,
      merchantId: 'm',
      branchId: 'b',
      invoiceNumber: id,
      customerId: 'c',
      subtotal: amount,
      discountAmount: Money.zero(),
      taxAmount: Money.zero(),
      totalAmount: amount,
      paidAmount: Money.zero(),
      remainingAmount: amount,
      paymentStatus: PaymentStatus.unpaid,
      createdAt: now,
      updatedAt: now,
      deviceId: 'd',
      cashierId: 'u',
    );
    final line = SaleItem(
      id: '$id-item',
      saleId: id,
      productId: 'p',
      productName: 'Fabric',
      unitId: 'metre',
      unitName: 'Meter',
      quantity: six,
      unitPrice: const Money(1000),
      totalPrice: const Money(6000),
      createdAt: now,
      rollSelection: selected,
    );
    return (repo ?? sales).checkoutSale(
      sale: sale,
      items: [
        line,
        if (duplicateLine) line,
        if (second != null)
          SaleItem(
            id: 'additional-cut',
            saleId: id,
            productId: 'p',
            productName: 'Fabric',
            unitId: 'metre',
            unitName: 'Meter',
            quantity: six,
            unitPrice: const Money(1000),
            totalPrice: const Money(6000),
            createdAt: now,
            rollSelection: second,
          ),
        if (mixed)
          SaleItem(
            id: 'piece',
            saleId: id,
            productId: 'q',
            productName: 'Button',
            unitId: 'piece',
            unitName: 'Piece',
            quantity: const Quantity(1),
            unitPrice: const Money(100),
            totalPrice: const Money(100),
            createdAt: now,
          ),
      ],
      payments: [],
    );
  }

  Future<String> giveBack({
    ReturnCondition condition = ReturnCondition.resaleable,
  }) => returns.processSaleReturn(
    returnRecord: ReturnRecord(
      id: 'return',
      merchantId: 'm',
      branchId: 'b',
      returnNumber: 'back',
      returnType: ReturnType.saleReturn,
      sourceInvoiceId: 'sale',
      partyId: 'c',
      subtotal: const Money(6000),
      totalAmount: const Money(6000),
      refundMethod: RefundMethod.customerBalance,
      createdAt: now,
      condition: condition,
    ),
    items: [
      ReturnItemRecord(
        id: 'part',
        returnId: 'return',
        productId: 'p',
        sourceInvoiceItemId: 'sale-item',
        productName: 'Fabric',
        unitId: 'metre',
        unitName: 'Meter',
        quantity: six,
        unitCost: const Money(500),
        unitPrice: const Money(1000),
        totalAmount: const Money(6000),
        taxAmount: Money.zero(),
        condition: condition,
      ),
    ],
  );
  group('fabric posting', () {
    setUp(() async {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      scope = CommercialScope.forTesting(db, 'm', 'b', 'u');
      service = RollAllocation(scope);
      final auth = _Authority(db);
      sales = SaleRepositoryImpl(db, auth, PostingGateway(db, auth), scope);
      returns = ReturnRepositoryImpl.forTesting(db, sales, scope);
      for (final statement in [
        "INSERT INTO merchants(id,merchant_code,business_name,business_preset) VALUES('m','M','Shop','general_trade')",
        "INSERT INTO branches(id,merchant_id,branch_code,name) VALUES('b','m','B','Main')",
        "INSERT INTO units(id,merchant_id,branch_id,name,symbol,scale) VALUES('metre','m','b','Meter','m',1000),('piece','m','b','Piece','pc',1)",
        "INSERT INTO products(id,merchant_id,branch_id,name,base_unit_id,default_selling_price,purchase_cost) VALUES('p','m','b','Fabric','metre',1000,500),('q','m','b','Button','piece',100,20)",
        "INSERT INTO stock_levels(id,merchant_id,branch_id,product_id,current_quantity_value,quantity_scale,average_cost) VALUES('s','m','b','p',20000,1000,500),('s2','m','b','q',5,1,20)",
        "INSERT INTO customers(id,merchant_id,branch_id,name,credit_limit) VALUES('c','m','b','Customer',500000)",
      ]) {
        await db.customStatement(statement);
      }
      await db
          .into(db.devices)
          .insert(
            DevicesCompanion.insert(
              id: 'd',
              merchantId: 'm',
              branchId: const Value('b'),
              deviceName: 'Counter',
              platform: 'test',
            ),
          );
      await db
          .into(db.users)
          .insert(
            UsersCompanion.insert(
              id: 'u',
              merchantId: 'm',
              branchId: const Value('b'),
              name: 'Owner',
              role: 'owner',
              pinHash: 'hash',
            ),
          );
    });

    test(
      'physical count, duplicate barcode, no silent fallback and stale recount',
      () async {
        final p = await service.position('p');
        expect((await service.catalog()).single.productId, 'p');
        expect(p.enabled, isFalse);
        expect(p.rolls, isEmpty);
        await expectLater(
          service.reconcile(p, [roll(8)], thresholdRaw: 0),
          throwsStateError,
        );
        await expectLater(
          service.reconcile(p, [roll(10), roll(10)], thresholdRaw: 0),
          throwsArgumentError,
        );
        expect(await service.forSale('p'), isNull);
        final ready = await count();
        final choice = ready.select(ready.rolls.first, six);
        await expectLater(sell(null), throwsStateError);
        await expectLater(
          sell(choice, repo: SaleRepositoryImpl(db, _Authority(db))),
          throwsStateError,
        );
        await service.reconcile(ready, ready.rolls, thresholdRaw: 10);
        await expectLater(sell(choice), throwsStateError);
        await expectLater(
          service.reconcile(ready, ready.rolls, thresholdRaw: 0),
          throwsStateError,
        );
        expect(await db.select(db.sales).get(), isEmpty);
      },
    );

    test('mixed checkout retries once, rejects changed selection, return stays separate', () async {
      final p = await count();
      await service.reject(
        'p',
        ten,
        CutConstraints(thresholdRaw: p.thresholdRaw),
      );
      final choice = p.select(proposeCut(six, p.rolls, any).roll!, six);
      final receipts = await Future.wait([
        sell(choice, mixed: true),
        sell(choice, mixed: true),
      ]);
      expect(receipts, ['sale', 'sale']);
      await sell(choice, mixed: true);
      await expectLater(
        sell(
          p.select(p.rolls.firstWhere((r) => r.barcode == 'B8'), six),
          mixed: true,
        ),
        throwsStateError,
      );
      await expectLater(sell(choice, id: 'stale'), throwsStateError);
      final after = (await service.forSale('p'))!;
      expect(after.onHandRaw, 14000);
      expect(after.balanced, isTrue);
      expect(
        after.rolls.singleWhere((r) => r.barcode == 'B7').remainingRaw,
        1000,
      );
      expect((await service.metrics('p')).rejected, 1);
      expect((await service.metrics('p')).soldRaw, 6000);
      expect((await db.select(db.stockMovements).get()).length, 2);
      await giveBack();
      final returned = (await service.forSale('p'))!;
      expect(returned.balanced, isTrue);
      expect(returned.onHandRaw, 20000);
      expect(
        returned.rolls.map((r) => r.remainingRaw),
        unorderedEquals([8000, 6000, 5000, 1000]),
      );
      expect(proposeCut(ten, returned.rolls, any).longestRaw, 8000);
      final remnant = proposeCut(six, returned.rolls, any).roll!;
      expect(remnant.remnant, isTrue);
      await sell(returned.select(remnant, six), id: 'resold');
      expect((await service.metrics('p')).remnantSalesMinor, 6000);
    });

    test('two explicit pieces can use different rolls in one transaction', () async {
      final p = await count();
      final first = p.select(p.rolls.firstWhere((r) => r.barcode == 'B7'), six);
      final second = p.select(p.rolls.firstWhere((r) => r.barcode == 'B8'), six);
      await expectLater(sell(first, second: first), throwsStateError);
      expect((await service.forSale('p'))!.onHandRaw, 20000);
      await sell(first, second: second);
      final after = (await service.forSale('p'))!;
      expect(after.balanced, isTrue);
      expect(after.onHandRaw, 8000);
      expect(after.rolls.map((r) => r.remainingRaw), unorderedEquals([1000, 2000, 5000]));
    });

    test('preview is inert, failure rolls back, cancellation creates a separate piece', () async {
      final p = await count(threshold: 1500);
      final choice = p.select(proposeCut(six, p.rolls, any).roll!, six);
      expect((await service.movements('p')).length, 3);
      await expectLater(sell(choice, duplicateLine: true), throwsStateError);
      expect((await service.forSale('p'))!.onHandRaw, 20000);
      expect((await service.movements('p')).length, 3);
      await sell(choice);
      expect((await service.metrics('p')).wasteRaw, 1000);
      await returns.cancelSaleInvoice(
        saleId: 'sale',
        merchantId: 'm',
        branchId: 'b',
        reason: 'cancel after cutting',
      );
      final restored = (await service.forSale('p'))!;
      expect(restored.balanced, isTrue);
      expect(
        restored.rolls.map((r) => r.remainingRaw),
        unorderedEquals([8000, 6000, 5000, 1000]),
      );
      expect((await service.metrics('p')).soldRaw, 0);
    });

    test('damaged return never becomes a sellable roll', () async {
      final p = await count();
      await sell(p.select(proposeCut(six, p.rolls, any).roll!, six));
      await giveBack(condition: ReturnCondition.damaged);
      final restored = (await service.forSale('p'))!;
      expect(restored.balanced, isTrue);
      expect(restored.onHandRaw, 14000);
      expect(restored.rolls.length, 3);
    });

    test(
      'a backup that predates enrolment cannot reopen aggregate sales',
      () async {
        final old = await BackupSerializer(db)
            .serialize(merchantId: 'm', branchId: 'b');
        await count();
        final reader = BackupDeserializer.forTesting(
          db,
          credentials: testStaffPinCredentials(db),
        );
        await expectLater(
          reader.restore(old),
          throwsA(
            isA<StateError>().having(
              (e) => e.message,
              'error',
              anyOf(contains('اللفات'), contains('roll tracking')),
            ),
          ),
        );
        expect((await service.forSale('p'))!.balanced, isTrue);
      },
    );
    test(
      'equal and opposite stock movements still require a recount',
      () async {
        final p = await count();
        for (final raw in [1000, -1000]) {
          await db
              .into(db.stockMovements)
              .insert(
                StockMovementsCompanion.insert(
                  id: 'm$raw',
                  merchantId: 'm',
                  branchId: 'b',
                  productId: 'p',
                  movementType: 'adjustment',
                  quantityValue: BigInt.from(raw),
                  quantityScale: 1000,
                  costPrice: 500,
                ),
              );
        }
        expect((await service.forSale('p'))!.balanced, isFalse);
        await expectLater(sell(p.select(p.rolls.first, six)), throwsStateError);
      },
    );

    test('encrypted restore requires matching register and journal, then restores rolls and sale links', () async {
      final p = await count();
      final choice = p.select(proposeCut(six, p.rolls, any).roll!, six);
      await sell(choice);
      final replacement = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(replacement.close);
      final folder = await Directory.systemTemp.createTemp('roll-restore-');
      addTearDown(() => folder.delete(recursive: true));
      BackupRepositoryImpl backups(AppDatabase target) => BackupRepositoryImpl(
        BackupSerializer(target),
        BackupDeserializer.forTesting(
          target,
          credentials: testStaffPinCredentials(target),
        ),
      );
      final source = backups(db);
      final package = await source.createBackupPackage(
        merchantId: 'm',
        branchId: 'b',
      );
      const phrase = 'A long fixture recovery phrase';
      final path = await source.saveBackupToFile(
        package,
        passphrase: phrase,
        customDirectory: folder.path,
      );
      final target = backups(replacement);
      final inspected = await target.inspectBackupPayload(
        await File(path).readAsString(),
        currentMerchantId: 'm',
        currentBranchId: 'b',
        passphrase: phrase,
      );
      expect(inspected.canRestore, isTrue);
      await expectLater(
        target.restoreFromPackage(inspected.package!),
        throwsStateError,
      );
      expect(await replacement.select(replacement.products).get(), isEmpty);
      // Model an independently provisioned replacement with an already reconciled
      // register journal. Only the portable package supplies sales and rolls.
      await replacement
          .into(replacement.merchants)
          .insert(await db.select(db.merchants).getSingle());
      await replacement
          .into(replacement.branches)
          .insert(await db.select(db.branches).getSingle());
      await replacement
          .into(replacement.devices)
          .insert(
            DevicesCompanion.insert(
              id: 'd',
              merchantId: 'm',
              branchId: const Value('b'),
              deviceName: 'Replacement',
              platform: 'test',
            ),
          );
      final pin = await testStaffPinCredentials(replacement)
          .encode(pin: '1234', identity: 'u', allowSecretCreation: true);
      await replacement
          .into(replacement.users)
          .insert(
            UsersCompanion.insert(
              id: 'u',
              merchantId: 'm',
              branchId: const Value('b'),
              name: 'Owner',
              role: 'owner',
              pinHash: pin,
            ),
          );
      for (final row in await db.select(db.syncOutbox).get()) {
        await replacement.into(replacement.syncOutbox).insert(row);
      }
      for (final row in await db.select(db.documentCounters).get()) {
        await replacement.into(replacement.documentCounters).insert(row);
      }
      for (final row in await db.select(db.issuedDocumentNumbers).get()) {
        await replacement.into(replacement.issuedDocumentNumbers).insert(row);
      }
      for (final row in await db.select(db.postingReceipts).get()) {
        await replacement.into(replacement.postingReceipts).insert(row);
      }
      for (final row in await db.select(db.postingDeviceSequences).get()) {
        await replacement.into(replacement.postingDeviceSequences).insert(row);
      }
      expect(
        await replacement.select(replacement.commercialRecords).get(),
        isEmpty,
      );
      await target.restoreFromPackage(inspected.package!);
      expect(
        (await replacement.select(replacement.users).getSingle()).pinHash,
        pin,
      );
      final restored = RollAllocation(
        CommercialScope.forTesting(replacement, 'm', 'b', 'u'),
      );
      final after = (await restored.forSale('p'))!;
      expect(after.balanced, isTrue);
      expect(
        after.rolls.singleWhere((r) => r.id == choice.rollId).version,
        choice.version + 1,
      );
      expect(
        (await restored.movements('p'))
            .singleWhere((r) => r['kind'] == 'cut')['sale_item_id'],
        'sale-item',
      );
    });
  });
}
