import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/di/injection.dart';
import 'package:mini_business_os/core/money/money.dart';
import 'package:mini_business_os/core/quantity/quantity.dart';
import 'package:mini_business_os/features/activation/domain/models/business_preset.dart';
import 'package:mini_business_os/features/activation/domain/repositories/activation_repository.dart';
import 'package:mini_business_os/features/auth/domain/models/user_role.dart';
import 'package:mini_business_os/features/auth/domain/repositories/staff_repository.dart';
import 'package:mini_business_os/features/auth/domain/services/staff_auth_service.dart';
import 'package:mini_business_os/features/reports/data/services/csv_export_service.dart';
import 'package:mini_business_os/features/reports/domain/models/report_filter.dart';
import 'package:mini_business_os/features/reports/domain/repositories/report_repository.dart';

import '../../support/staff_pin_fixture.dart';

void main() {
  late AppDatabase db;
  late Merchant merchant;
  late Branch branchA;
  late String branchBId;
  late String ownerId;
  late String cashierId;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await setupTestInjection(testDb: db);
    await getIt<ActivationRepository>().activateDevice(
      activationCode: 'ACT-GARMENT-2026',
      deviceName: 'Branch A Reports',
      ownerPin: '7416',
      customPreset: BusinessPreset.garmentSupplies,
    );
    merchant = (await getIt<ActivationRepository>().getActiveMerchant())!;
    branchA = (await getIt<ActivationRepository>().getActiveBranch())!;
    ownerId = (await db.select(db.users).get())
        .singleWhere((row) => row.role == 'owner')
        .id;
    expect(
      await getIt<StaffAuthService>().switchActiveUser(
        userId: ownerId,
        pin: '7416',
      ),
      isTrue,
    );
    branchBId = 'branch-b-reports';
    await db.into(db.branches).insert(
          BranchesCompanion.insert(
            id: branchBId,
            merchantId: merchant.id,
            branchCode: 'B-02',
            name: 'فرع الإسكندرية',
            businessTimeZone: const Value('Africa/Cairo'),
          ),
        );
    final cashier = await getIt<StaffRepository>().createStaffMember(
      merchantId: merchant.id,
      branchId: branchA.id,
      name: 'كاشير 1',
      role: UserRole.cashier,
      pin: '5511',
    );
    cashierId = cashier.id;
  });

  tearDown(() async => db.close());

  Future<void> seedFixtures() async {
    await db.into(db.units).insert(
          UnitsCompanion.insert(
            id: 'u-rep',
            merchantId: merchant.id,
            branchId: Value(branchA.id),
            name: 'قطعة',
            symbol: 'pc',
            scale: const Value(1),
          ),
        );
    await db.into(db.categories).insert(
          CategoriesCompanion.insert(
            id: 'cat-fabrics',
            merchantId: merchant.id,
            branchId: Value(branchA.id),
            name: 'أقمشة',
          ),
        );
    await db.into(db.categories).insert(
          CategoriesCompanion.insert(
            id: 'cat-threads',
            merchantId: merchant.id,
            branchId: Value(branchA.id),
            name: 'خيوط',
          ),
        );
    await db.into(db.products).insert(
          ProductsCompanion.insert(
            id: 'p-fabric',
            merchantId: merchant.id,
            branchId: Value(branchA.id),
            name: 'قماش فاخر',
            categoryId: const Value('cat-fabrics'),
            baseUnitId: 'u-rep',
            defaultSellingPrice: 10000,
            purchaseCost: 6000,
          ),
        );
    await db.into(db.products).insert(
          ProductsCompanion.insert(
            id: 'p-thread',
            merchantId: merchant.id,
            branchId: Value(branchA.id),
            name: 'خيط تركي',
            categoryId: const Value('cat-threads'),
            baseUnitId: 'u-rep',
            defaultSellingPrice: 3000,
            purchaseCost: 1500,
          ),
        );
    await db.into(db.stockLevels).insert(
          StockLevelsCompanion.insert(
            id: 'sl-1',
            merchantId: merchant.id,
            branchId: branchA.id,
            productId: 'p-fabric',
            currentQuantityValue: BigInt.from(10),
            quantityScale: const Value(1),
            averageCost: const Value(6000),
            inventoryValue: Value(BigInt.from(6000000)),
          ),
        );
    await db.into(db.stockLevels).insert(
          StockLevelsCompanion.insert(
            id: 'sl-2',
            merchantId: merchant.id,
            branchId: branchA.id,
            productId: 'p-thread',
            currentQuantityValue: BigInt.from(5),
            quantityScale: const Value(1),
            averageCost: const Value(1500),
            inventoryValue: Value(BigInt.from(750000)),
          ),
        );
    await db.into(db.customers).insert(
          CustomersCompanion.insert(
            id: 'cust-a',
            merchantId: merchant.id,
            branchId: Value(branchA.id),
            name: 'عميل أ',
            currentBalance: const Value(12000),
          ),
        );
    await db.into(db.customers).insert(
          CustomersCompanion.insert(
            id: 'cust-b',
            merchantId: merchant.id,
            branchId: Value(branchA.id),
            name: 'عميل ب',
            currentBalance: const Value(4000),
          ),
        );
    await db.into(db.suppliers).insert(
          SuppliersCompanion.insert(
            id: 'supp-a',
            merchantId: merchant.id,
            branchId: Value(branchA.id),
            name: 'مورد أ',
            currentBalance: const Value(9000),
          ),
        );
    await db.into(db.moneyAccounts).insert(
          MoneyAccountsCompanion.insert(
            id: 'acc-cash-a',
            merchantId: merchant.id,
            branchId: Value(branchA.id),
            name: 'درج أ',
            type: 'cash',
            currentBalance: const Value(50000),
          ),
        );
    await db.into(db.moneyAccounts).insert(
          MoneyAccountsCompanion.insert(
            id: 'acc-bank-a',
            merchantId: merchant.id,
            branchId: Value(branchA.id),
            name: 'بنك أ',
            type: 'bank',
            currentBalance: const Value(80000),
          ),
        );

    final day = DateTime.utc(2026, 12, 20, 10);
    // Sale 1: cashierId, cust-a, cash, acc-cash-a, p-fabric (100 EGP, cost 60)
    await db.into(db.sales).insert(
          SalesCompanion.insert(
            id: 's-1',
            merchantId: merchant.id,
            branchId: branchA.id,
            cashierId: Value(cashierId),
            invoiceNumber: 'INV-1',
            customerId: 'cust-a',
            subtotal: 10000,
            totalAmount: 10000,
            paidAmount: const Value(10000),
            remainingAmount: const Value(0),
            createdAt: Value(day),
            updatedAt: Value(day),
          ),
        );
    await db.into(db.saleItems).insert(
          SaleItemsCompanion.insert(
            id: 'si-1',
            saleId: 's-1',
            productId: 'p-fabric',
            productName: 'قماش فاخر',
            unitId: 'u-rep',
            unitName: 'قطعة',
            quantityValue: 1,
            quantityScale: 1,
            unitPrice: 10000,
            costPriceSnapshot: const Value(6000),
            issuedInventoryValue: Value(BigInt.from(600000)),
            totalPrice: 10000,
            createdAt: Value(day),
          ),
        );
    await db.into(db.payments).insert(
          PaymentsCompanion.insert(
            id: 'pay-1',
            merchantId: merchant.id,
            branchId: branchA.id,
            saleId: 's-1',
            moneyAccountId: 'acc-cash-a',
            amount: 10000,
            paymentMethod: 'cash',
            createdAt: Value(day),
          ),
        );

    // Sale 2: ownerId, cust-b, card, acc-bank-a, p-thread (30 EGP, cost 15)
    await db.into(db.sales).insert(
          SalesCompanion.insert(
            id: 's-2',
            merchantId: merchant.id,
            branchId: branchA.id,
            cashierId: Value(ownerId),
            invoiceNumber: 'INV-2',
            customerId: 'cust-b',
            subtotal: 3000,
            totalAmount: 3000,
            paidAmount: const Value(3000),
            remainingAmount: const Value(0),
            createdAt: Value(day.add(const Duration(hours: 1))),
            updatedAt: Value(day.add(const Duration(hours: 1))),
          ),
        );
    await db.into(db.saleItems).insert(
          SaleItemsCompanion.insert(
            id: 'si-2',
            saleId: 's-2',
            productId: 'p-thread',
            productName: 'خيط تركي',
            unitId: 'u-rep',
            unitName: 'قطعة',
            quantityValue: 1,
            quantityScale: 1,
            unitPrice: 3000,
            costPriceSnapshot: const Value(1500),
            issuedInventoryValue: Value(BigInt.from(150000)),
            totalPrice: 3000,
            createdAt: Value(day.add(const Duration(hours: 1))),
          ),
        );
    await db.into(db.payments).insert(
          PaymentsCompanion.insert(
            id: 'pay-2',
            merchantId: merchant.id,
            branchId: branchA.id,
            saleId: 's-2',
            moneyAccountId: 'acc-bank-a',
            amount: 3000,
            paymentMethod: 'card',
            createdAt: Value(day.add(const Duration(hours: 1))),
          ),
        );

    // Sale 3 in Branch B: must never leak into Branch A reports!
    await db.into(db.sales).insert(
          SalesCompanion.insert(
            id: 's-b',
            merchantId: merchant.id,
            branchId: branchBId,
            cashierId: Value(ownerId),
            invoiceNumber: 'INV-B1',
            customerId: 'cust-a',
            subtotal: 77700,
            totalAmount: 77700,
            paidAmount: const Value(77700),
            remainingAmount: const Value(0),
            createdAt: Value(day),
            updatedAt: Value(day),
          ),
        );

    // Operations rows: stock movements (damaged + adjustment), cheque, shift, approval
    await db.into(db.stockMovements).insert(
          StockMovementsCompanion.insert(
            id: 'mv-1',
            merchantId: merchant.id,
            branchId: branchA.id,
            productId: 'p-fabric',
            movementType: 'damaged',
            quantityValue: BigInt.from(-2),
            quantityScale: 1,
            costPrice: 6000,
            inventoryValueDelta: Value(BigInt.from(-1200000)),
            createdAt: Value(day),
            createdByUserId: Value(cashierId),
          ),
        );
    await db.into(db.stockMovements).insert(
          StockMovementsCompanion.insert(
            id: 'mv-2',
            merchantId: merchant.id,
            branchId: branchA.id,
            productId: 'p-thread',
            movementType: 'adjustment',
            quantityValue: BigInt.from(1),
            quantityScale: 1,
            costPrice: 1500,
            inventoryValueDelta: Value(BigInt.from(150000)),
            createdAt: Value(day),
            createdByUserId: Value(ownerId),
          ),
        );
    await db.into(db.stockCounts).insert(
          StockCountsCompanion.insert(
            id: 'sc-1',
            merchantId: merchant.id,
            branchId: branchA.id,
            openedByUserId: cashierId,
            status: 'closed',
            createdAt: Value(day),
          ),
        );
    await db.into(db.paymentCheques).insert(
          PaymentChequesCompanion.insert(
            id: 'chq-1',
            merchantId: merchant.id,
            branchId: branchA.id,
            partyType: 'customer',
            partyId: 'cust-a',
            accountId: 'acc-bank-a',
            currency: 'EGP',
            amount: 15000,
            chequeNumber: 'CHQ-100',
            requestHash: 'hash-100',
            status: 'pending',
            registeredAt: day,
          ),
        );
    await db.into(db.cashShifts).insert(
          CashShiftsCompanion.insert(
            id: 'sh-1',
            merchantId: merchant.id,
            branchId: branchA.id,
            userId: Value(cashierId),
            shiftNumber: 1,
            openedAt: day,
            openingCash: 10000,
            expectedCash: const Value(20000),
            actualCash: const Value(19500),
            variance: const Value(-500),
            status: const Value('closed'),
          ),
        );
    await db.into(db.approvalRequests).insert(
          ApprovalRequestsCompanion.insert(
            id: 'apr-1',
            merchantId: merchant.id,
            branchId: branchA.id,
            requestedByUserId: cashierId,
            actionType: 'discount',
            targetEntityId: 's-1',
            targetEntityDescription: 'Discount 10%',
            requestedValue: '10',
            policyLimit: '5',
            status: 'pending',
            createdAt: Value(day),
          ),
        );
  }

  test('combined filters align across all 6 reports and CSV export matches totals', () async {
    await seedFixtures();
    final repo = getIt<ReportRepository>();
    final csv = CsvExportService();
    final start = DateTime.utc(2026, 12, 20);
    final end = DateTime.utc(2026, 12, 21);

    final filter = ReportFilter(
      staffId: cashierId,
      customerId: 'cust-a',
      categoryId: 'cat-fabrics',
      paymentMethod: 'cash',
      moneyAccountId: 'acc-cash-a',
    );

    final sales = await repo.getSalesReport(
      merchantId: merchant.id,
      branchId: branchA.id,
      startDate: start,
      endDate: end,
      filter: filter,
    );
    expect(sales.invoicesCount, 1);
    expect(sales.netSales, const Money(10000));
    expect(sales.topProducts.single.productId, 'p-fabric');

    final pl = await repo.getProfitLossReport(
      merchantId: merchant.id,
      branchId: branchA.id,
      startDate: start,
      endDate: end,
      filter: filter,
    );
    expect(pl.netSalesRevenue, const Money(10000));
    expect(pl.costOfGoodsSold, const Money(6000));
    expect(pl.grossProfit, const Money(4000));

    final daily = await repo.getDailyClosingSummary(
      merchantId: merchant.id,
      branchId: branchA.id,
      date: DateTime(2026, 12, 20),
      filter: filter,
    );
    expect(daily.salesCount, 1);
    expect(daily.netSales, const Money(10000));
    expect(daily.cashSales, const Money(10000));

    final inv = await repo.getInventoryValuationReport(
      merchantId: merchant.id,
      branchId: branchA.id,
      filter: const ReportFilter(categoryId: 'cat-fabrics'),
    );
    expect(inv.totalUniqueProducts, 1);
    expect(inv.totalCostValue, const Money(60000));

    final debts = await repo.getDebtsAgingReport(
      merchantId: merchant.id,
      branchId: branchA.id,
      filter: const ReportFilter(customerId: 'cust-a', supplierId: 'supp-a'),
    );
    expect(debts.totalCustomerReceivables, const Money(12000));
    expect(debts.totalSupplierPayables, const Money(9000));

    final ops = await repo.getOperationsReport(
      merchantId: merchant.id,
      branchId: branchA.id,
      startDate: start,
      endDate: end,
      filter: ReportFilter(staffId: cashierId, categoryId: 'cat-fabrics'),
    );
    expect(ops.damagedCount, 1);
    expect(ops.adjustmentsCount, 0);
    expect(ops.stockCountsCount, 1);
    expect(ops.closedShiftsCount, 1);
    expect(ops.totalShiftVariance, const Money(-500));
    expect(ops.pendingApprovalsCount, 1);
    expect(ops.stockMovements.single.totalQuantity, Quantity(-2, scale: 1));

    // CSV parity checks: active filter header and matching totals appear verbatim.
    final salesCsv = csv.exportSalesReport(sales, filter: filter);
    expect(salesCsv, contains('الفلاتر المطبقة'));
    expect(salesCsv, contains(sales.netSales.formatted));
    final opsCsv = csv.exportOperationsReport(ops, filter: filter);
    expect(opsCsv, contains('الفلاتر المطبقة'));
    expect(opsCsv, contains(ops.totalShiftVariance.formatted));
    expect(opsCsv, contains('الموافقات المعلقة,1'));
  });

  test('cashier is denied profit report under strict capability enforcement', () async {
    await seedFixtures();
    expect(
      await getIt<StaffAuthService>().switchActiveUser(
        userId: cashierId,
        pin: '5511',
      ),
      isTrue,
    );
    await expectLater(
      getIt<ReportRepository>().getProfitLossReport(
        merchantId: merchant.id,
        branchId: branchA.id,
        startDate: DateTime.utc(2026, 12, 20),
        endDate: DateTime.utc(2026, 12, 21),
      ),
      throwsA(isA<StateError>()),
    );
  });
}
