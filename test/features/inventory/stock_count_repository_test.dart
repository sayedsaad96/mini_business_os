import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/money/money.dart';
import 'package:mini_business_os/core/posting/posting_gateway.dart';
import 'package:mini_business_os/core/quantity/quantity.dart';
import 'package:mini_business_os/features/activation/data/repositories/activation_repository_impl.dart';
import 'package:mini_business_os/features/auth/data/repositories/staff_repository_impl.dart';
import 'package:mini_business_os/features/auth/data/repositories/policy_repository_impl.dart';
import 'package:mini_business_os/features/auth/data/services/local_posting_approvals.dart';
import 'package:mini_business_os/features/auth/data/services/local_posting_authorizer.dart';
import 'package:mini_business_os/features/auth/data/services/staff_auth_service_impl.dart';
import 'package:mini_business_os/features/auth/domain/models/user_role.dart';
import 'package:mini_business_os/features/backup/data/services/backup_deserializer.dart';
import 'package:mini_business_os/features/backup/data/services/backup_serializer.dart';
import 'package:mini_business_os/features/inventory/data/repositories/inventory_repository_impl.dart';
import 'package:mini_business_os/features/inventory/data/repositories/stock_count_repository_impl.dart';
import 'package:mini_business_os/features/inventory/domain/models/stock_movement.dart';
import 'package:mini_business_os/features/inventory/domain/repositories/stock_count_repository.dart';
import 'package:mini_business_os/features/purchases/data/repositories/purchase_repository_impl.dart';
import 'package:mini_business_os/features/purchases/domain/models/purchase_invoice.dart';
import 'package:mini_business_os/features/purchases/domain/models/purchase_item.dart';
import 'package:mini_business_os/features/sales/data/repositories/sale_repository_impl.dart';
import '../../support/fixture_checkout_authorization.dart';
import 'package:mini_business_os/features/sales/domain/models/sale_invoice.dart';
import 'package:mini_business_os/features/sales/domain/models/sale_item.dart';

import '../../support/staff_pin_fixture.dart';

void main() {
  const merchant = 'merchant';
  const branch = 'branch';
  const otherBranch = 'other-branch';
  const counted = 'counted';
  const otherCounted = 'other-counted';
  const available = 'available';
  late AppDatabase db;
  late StaffRepositoryImpl staff;
  late StaffAuthServiceImpl auth;
  late InventoryRepositoryImpl inventory;
  late StockCountRepository counts;
  late DateTime now;

  Future<void> signIn(String id) async {
    await auth.switchActiveUser(userId: id, pin: '1234');
  }

  Future<String> sell(String productId, {String branchId = branch}) {
    return SaleRepositoryImpl(db, FixtureCheckoutAuthorization(db)).checkoutSale(
      sale: SaleInvoice(
        id: 'sale-$branchId-$productId',
        merchantId: merchant,
        branchId: branchId,
        invoiceNumber: 'SALE-$productId',
        customerId: branchId == branch ? 'customer' : 'other-customer',
        subtotal: const Money(10),
        discountAmount: const Money(0),
        taxAmount: const Money(0),
        totalAmount: const Money(10),
        paidAmount: const Money(0),
        remainingAmount: const Money(10),
        paymentStatus: PaymentStatus.unpaid,
        createdAt: now,
        updatedAt: now,
      ),
      items: [
        SaleItem(
          id: 'line-$branchId-$productId',
          saleId: 'sale-$branchId-$productId',
          productId: productId,
          productName: productId,
          unitId: branchId == branch ? 'unit' : 'other-unit',
          unitName: 'قطعة',
          quantity: const Quantity(1),
          unitPrice: const Money(10),
          totalPrice: const Money(10),
          createdAt: now,
        ),
      ],
      payments: const [],
    );
  }

  Future<String> receive() => PurchaseRepositoryImpl.forTesting(db).receivePurchase(
    purchase: PurchaseInvoice(
      id: 'purchase',
      merchantId: merchant,
      branchId: branch,
      invoiceNumber: 'PUR-1',
      supplierId: 'supplier',
      subtotal: const Money(10),
      totalAmount: const Money(10),
      paidAmount: const Money(0),
      remainingAmount: const Money(10),
      paymentStatus: PurchasePaymentStatus.unpaid,
      createdAt: now,
      updatedAt: now,
    ),
    items: [
      PurchaseItem(
        id: 'purchase-line',
        purchaseId: 'purchase',
        productId: counted,
        productName: counted,
        unitId: 'unit',
        unitName: 'قطعة',
        quantity: const Quantity(1),
        unitCost: const Money(10),
        totalCost: const Money(10),
        createdAt: now,
      ),
    ],
    payments: const [],
  );

  setUp(() async {
    now = DateTime.now();
    db = AppDatabase.forTesting(NativeDatabase.memory());
    staff = StaffRepositoryImpl(db, credentials: testStaffPinCredentials(db));
    auth = StaffAuthServiceImpl(
      staff,
      ActivationRepositoryImpl(db, credentials: testStaffPinCredentials(db)),
    );
    inventory = InventoryRepositoryImpl(db);
    counts = StockCountRepositoryImpl(db, auth, inventory);
    await db
        .into(db.merchants)
        .insert(
          MerchantsCompanion.insert(
            id: merchant,
            merchantCode: 'M',
            businessName: 'Store',
            businessPreset: 'grocery',
          ),
        );
    for (final id in [branch, otherBranch]) {
      await db
          .into(db.branches)
          .insert(
            BranchesCompanion.insert(
              id: id,
              merchantId: merchant,
              branchCode: id,
              name: id,
            ),
          );
    }
    await db
        .into(db.devices)
        .insert(
          DevicesCompanion.insert(
            id: 'device',
            merchantId: merchant,
            branchId: const Value(branch),
            deviceName: 'Device',
            platform: 'test',
          ),
        );
    for (final (id, role, branchId) in [
      ('worker', 'cashier', branch),
      ('manager', 'manager', branch),
      ('other-manager', 'manager', otherBranch),
      ('viewer', 'viewer', branch),
      ('unassigned-owner', 'owner', null),
    ]) {
      await db
          .into(db.users)
          .insert(
            UsersCompanion.insert(
              id: id,
              merchantId: merchant,
              branchId: Value(branchId),
              name: id,
              role: role,
              pinHash: 'unused',
            ),
          );
    }
    for (final id in [
      'worker',
      'manager',
      'other-manager',
      'viewer',
      'unassigned-owner',
    ]) {
      await staff.setStaffPin(id: id, newPin: '1234');
    }
    await db
        .into(db.customers)
        .insert(
          CustomersCompanion.insert(
            id: 'customer',
            merchantId: merchant,
            branchId: const Value(branch),
            name: 'Buyer',
          ),
        );
    await db
        .into(db.customers)
        .insert(
          CustomersCompanion.insert(
            id: 'other-customer',
            merchantId: merchant,
            branchId: const Value(otherBranch),
            name: 'Second branch buyer',
          ),
        );
    await db
        .into(db.suppliers)
        .insert(
          SuppliersCompanion.insert(
            id: 'supplier',
            merchantId: merchant,
            branchId: const Value(branch),
            name: 'Supplier',
          ),
        );
    for (final (branchId, unitId) in [
      (branch, 'unit'),
      (otherBranch, 'other-unit'),
    ]) {
      await db
          .into(db.units)
          .insert(
            UnitsCompanion.insert(
              id: unitId,
              merchantId: merchant,
              branchId: Value(branchId),
              name: 'قطعة',
              symbol: 'ق',
            ),
          );
    }
    for (final (id, branchId, unitId) in [
      (counted, branch, 'unit'),
      (available, branch, 'unit'),
      (otherCounted, otherBranch, 'other-unit'),
    ]) {
      await db
          .into(db.products)
          .insert(
            ProductsCompanion.insert(
              id: id,
              merchantId: merchant,
              branchId: Value(branchId),
              name: id,
              baseUnitId: unitId,
              defaultSellingPrice: 10,
              purchaseCost: 10,
            ),
          );
    }
    for (final (branchId, productId) in [
      (branch, counted),
      (branch, available),
      (otherBranch, otherCounted),
    ]) {
      await inventory.recordMovement(
        StockMovement(
          id: 'opening-$branchId-$productId',
          merchantId: merchant,
          branchId: branchId,
          productId: productId,
          movementType: StockMovementType.opening,
          quantity: const Quantity(10),
          costPrice: const Money(10),
          createdAt: now,
        ),
      );
    }
    await signIn('worker');
  });

  tearDown(() async {
    auth.dispose();
    await db.close();
  });

  test(
    'blocks stock writes only for selected branch positions until cancelled',
    () async {
      final count = await counts.start(branchId: branch, productIds: {counted});

      await expectLater(sell(counted), throwsStateError);
      await expectLater(receive(), throwsStateError);
      await expectLater(
        inventory.recordDamage(
          branchId: branch,
          productId: counted,
          damagedQuantity: const Quantity(1),
          reason: 'Test',
          userId: 'worker',
        ),
        throwsStateError,
      );
      await expectLater(
        counts.start(branchId: branch, productIds: {counted, available}),
        throwsStateError,
      );
      expect(await db.select(db.sales).get(), isEmpty);
      expect(await db.select(db.purchases).get(), isEmpty);

      await sell(available);
      await expectLater(sell(counted, branchId: otherBranch), throwsStateError);
      await sell(otherCounted, branchId: otherBranch);
      final cancelled = await counts.cancel(count.id);
      expect(cancelled.status, StockCountStatus.cancelled);
      expect(
        (await inventory.getStockLevel(branch, counted))!.currentQuantity,
        const Quantity(10),
      );
      await sell(counted);
      expect(
        (await inventory.getStockLevel(branch, counted))!.currentQuantity,
        const Quantity(9),
      );
    },
  );

  test(
    'a signed-in reviewer posts one valued adjustment and releases the freeze',
    () async {
      final count = await counts.start(
        branchId: branch,
        productIds: {counted, available},
        blind: true,
      );
      final submitted = await counts.submit(
        countId: count.id,
        quantities: {counted: const Quantity(8), available: const Quantity(10)},
      );
      expect(submitted.status, StockCountStatus.review);
      expect(submitted.items.first.countedQuantity, isNotNull);
      await expectLater(sell(counted), throwsStateError);
      await expectLater(counts.post(count.id), throwsStateError);
      await signIn('unassigned-owner');
      await expectLater(counts.post(count.id), throwsStateError);
      await signIn('other-manager');
      await expectLater(counts.post(count.id), throwsStateError);
      await signIn('manager');
      auth.lockSession();
      await expectLater(counts.post(count.id), throwsStateError);
      await signIn('manager');

      final posted = await counts.post(count.id);
      expect(posted.status, StockCountStatus.posted);
      expect(posted.reviewedByUserId, 'manager');
      final changed = posted.items.singleWhere(
        (item) => item.productId == counted,
      );
      final unchanged = posted.items.singleWhere(
        (item) => item.productId == available,
      );
      expect(changed.adjustmentMovementId, isNotNull);
      expect(unchanged.adjustmentMovementId, isNull);
      final movement =
          await (db.select(db.stockMovements)
                ..where((row) => row.id.equals(changed.adjustmentMovementId!)))
              .getSingle();
      expect(movement.referenceId, count.id);
      expect(movement.quantityValue, BigInt.from(-2));
      expect(movement.inventoryValueDelta, BigInt.from(-2000));
      await expectLater(counts.post(count.id), throwsStateError);
      await receive();
      expect(
        (await inventory.getStockLevel(branch, counted))!.currentQuantity,
        const Quantity(9),
      );
    },
  );

  test('operational count queues one bundle for the count and its adjustments', () async {
    final approvals = LocalPostingApprovals(db, auth, PolicyRepositoryImpl(db));
    counts = StockCountRepositoryImpl(db, auth, inventory,
      postingGateway: PostingGateway(db, LocalPostingAuthorizer(db, auth, approvals)),
    );
    final count = await counts.start(branchId: branch, productIds: {counted});
    await counts.submit(countId: count.id, quantities: {counted: const Quantity(8)});
    await signIn('manager');
    final posted = await counts.post(count.id);
    expect((await counts.post(count.id)).status, StockCountStatus.posted);
    final outbox = await (db.select(db.syncOutbox)
      ..where((row) => row.entityId.equals(count.id))).getSingle();
    final adjustmentId = posted.items.single.adjustmentMovementId!;
    expect(await (db.select(db.syncOutbox)
      ..where((row) => row.entityId.equals(adjustmentId))).get(), isEmpty);
    final payload = jsonDecode(outbox.payload) as Map<String, dynamic>;
    expect(payload['action'], 'stock_count.post');
    expect(payload['effects']['stock_movements'].single['id'], adjustmentId);
  });

  test('an unchanged count can post after its base unit is migrated', () async {
    final count = await counts.start(branchId: branch, productIds: {counted});
    await db
        .into(db.units)
        .insert(
          UnitsCompanion.insert(
            id: 'branch-copy',
            merchantId: merchant,
            branchId: const Value(branch),
            legacySourceId: const Value('unit'),
            name: 'قطعة',
            symbol: 'ق',
          ),
        );
    await (db.update(db.products)..where((p) => p.id.equals(counted))).write(
      const ProductsCompanion(baseUnitId: Value('branch-copy')),
    );
    await counts.submit(
      countId: count.id,
      quantities: {counted: const Quantity(8)},
    );
    await signIn('manager');

    expect((await counts.post(count.id)).status, StockCountStatus.posted);
    expect(
      (await inventory.getStockLevel(branch, counted))!.currentQuantity,
      const Quantity(8),
    );
  });

  test('stale snapshot stops posting without releasing its freezes', () async {
    final count = await counts.start(
      branchId: branch,
      productIds: {counted, available},
    );
    await counts.submit(
      countId: count.id,
      quantities: {counted: const Quantity(8), available: const Quantity(7)},
    );
    await (db.update(db.stockLevels)..where(
          (row) =>
              row.branchId.equals(branch) & row.productId.equals(available),
        ))
        .write(
          StockLevelsCompanion(currentQuantityValue: Value(BigInt.from(9))),
        );
    await signIn('manager');

    await expectLater(counts.post(count.id), throwsStateError);
    expect(
      (await counts.listCounts(branch)).single.status,
      StockCountStatus.review,
    );
    expect(
      (await inventory.getStockLevel(branch, counted))!.currentQuantity,
      const Quantity(10),
    );
    await expectLater(sell(counted), throwsStateError);
    await expectLater(sell(available), throwsStateError);
    await counts.cancel(count.id);
    await sell(counted);
  });

  test('viewer cannot open a stock count', () async {
    await signIn('viewer');
    await expectLater(
      counts.start(branchId: branch, productIds: {counted}),
      throwsStateError,
    );
    expect(await counts.listCounts(branch), isEmpty);
  });

  test(
    'a restored count preserves the freeze and still validates its snapshot',
    () async {
      await staff.createStaffMember(
        merchantId: merchant, branchId: branch, name: 'Owner', role: UserRole.owner, pin: '8527',
      );
      final count = await counts.start(branchId: branch, productIds: {counted});
      await counts.submit(
        countId: count.id,
        quantities: {counted: const Quantity(11)},
      );
      final backup = await BackupSerializer(db).serialize(merchantId: merchant);
      await BackupDeserializer.forTesting(db, credentials: testStaffPinCredentials(db)).restore(backup);

      await expectLater(sell(counted), throwsStateError);
      await signIn('manager');
      final posted = await counts.post(count.id);
      expect(posted.status, StockCountStatus.posted);
      final stock = await db.select(db.stockLevels).get();
      final position = stock.singleWhere(
        (row) => row.branchId == branch && row.productId == counted,
      );
      expect(position.currentQuantityValue, BigInt.from(11));
      expect(position.inventoryValue, BigInt.from(11000));
    },
  );

  test(
    'an adjustment failure rolls back earlier adjustments and lock release',
    () async {
      final count = await counts.start(
        branchId: branch,
        productIds: {counted, available},
      );
      await counts.submit(
        countId: count.id,
        quantities: {counted: const Quantity(8), available: const Quantity(7)},
      );
      await db.customStatement('''
      CREATE TRIGGER reject_counted_adjustment BEFORE INSERT ON stock_movements
      WHEN NEW.reference_type = 'stock_count' AND NEW.product_id = 'counted'
      BEGIN SELECT RAISE(ABORT, 'count test failure'); END
    ''');
      await signIn('manager');

      await expectLater(
        counts.post(count.id),
        throwsA(
          predicate<Object>(
            (error) => error.toString().contains('count test failure'),
          ),
        ),
      );
      expect(
        (await counts.listCounts(branch)).single.status,
        StockCountStatus.review,
      );
      expect(
        (await inventory.getStockLevel(branch, available))!.currentQuantity,
        const Quantity(10),
      );
      final adjustments = await (db.select(
        db.stockMovements,
      )..where((row) => row.referenceId.equals(count.id))).get();
      expect(adjustments, isEmpty);
      await expectLater(sell(counted), throwsStateError);
      await expectLater(sell(available), throwsStateError);
    },
  );
}
