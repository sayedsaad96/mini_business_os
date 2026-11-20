import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:mini_business_os/core/money/money.dart';
import 'package:mini_business_os/core/quantity/quantity.dart';
import 'package:mini_business_os/features/sales/data/repositories/sale_repository_impl.dart';
import '../../support/fixture_checkout_authorization.dart';
import 'package:mini_business_os/features/sales/domain/models/sale_invoice.dart';
import 'package:mini_business_os/features/sales/domain/models/sale_item.dart';
import 'package:mini_business_os/features/sales/domain/models/sale_payment.dart';
import 'package:mini_business_os/features/sales/domain/repositories/sale_repository.dart';
import 'package:mini_business_os/features/sales/presentation/cubit/sales_cubit.dart';
import 'package:mini_business_os/features/sales/presentation/cubit/sales_state.dart';

void main() {
  late AppDatabase db;
  late SaleRepository saleRepo;
  late SalesCubit cubit;

  const merchantId = 'm-sales-cubit-1';
  const branchId = 'b-sales-cubit-1';

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    saleRepo = SaleRepositoryImpl(db, FixtureCheckoutAuthorization(db));
    cubit = SalesCubit(saleRepo);

    // Setup base merchant & branch
    await db.into(db.merchants).insert(
          MerchantsCompanion.insert(
            id: merchantId,
            merchantCode: 'M-001',
            businessName: 'محل البركة للأقمشة',
            businessPreset: 'textiles',
          ),
        );

    await db.into(db.branches).insert(
          BranchesCompanion.insert(
            id: branchId,
            branchCode: 'B-01',
            merchantId: merchantId,
            name: 'الفرع الرئيسي',
          ),
        );

    // Setup customer
    await db.into(db.customers).insert(
          CustomersCompanion.insert(
            id: 'c-test-1',
            merchantId: merchantId,
            branchId: const Value(branchId),
            name: 'سارة للخياطة',
            creditLimit: const Value(500000),
            currentBalance: const Value(0),
          ),
        );

    // Setup unit & product
    await db.into(db.units).insert(
          UnitsCompanion.insert(
            id: 'u-1',
            merchantId: merchantId,
            branchId: const Value(branchId),
            name: 'قطعة',
            symbol: 'قطعة',
            scale: const Value(1),
          ),
        );

    await db.into(db.products).insert(
          ProductsCompanion.insert(
            id: 'p-1',
            merchantId: merchantId,
            branchId: const Value(branchId),
            name: 'دانتيل فرنسي',
            baseUnitId: 'u-1',
            defaultSellingPrice: 4000,
            purchaseCost: 2000,
          ),
        );

    await db.into(db.stockLevels).insert(StockLevelsCompanion.insert(
      id: 'stock-p-1',
      merchantId: merchantId,
      branchId: branchId,
      productId: 'p-1',
      currentQuantityValue: BigInt.from(20),
      quantityScale: const Value(1),
    ));

    // Setup money account
    await db.into(db.moneyAccounts).insert(
          MoneyAccountsCompanion.insert(
            id: 'acc-1',
            merchantId: merchantId,
            branchId: const Value(branchId),
            name: 'درج الكاشير',
            type: 'cash',
            currentBalance: const Value(0),
          ),
        );

    // Create a seed invoice
    final now = DateTime.now();
    await saleRepo.checkoutSale(
      sale: SaleInvoice(
        id: 'sale-hist-1',
        merchantId: merchantId,
        branchId: branchId,
        invoiceNumber: 'INV-1001',
        customerId: 'c-test-1',
        customerName: 'سارة للخياطة',
        subtotal: const Money(4000),
        discountAmount: Money.zero(),
        taxAmount: Money.zero(),
        totalAmount: const Money(4000),
        paidAmount: const Money(4000),
        remainingAmount: Money.zero(),
        paymentStatus: PaymentStatus.paid,
        status: SaleStatus.completed,
        createdAt: now,
        updatedAt: now,
      ),
      items: [
        SaleItem(
          id: 'item-hist-1',
          saleId: 'sale-hist-1',
          productId: 'p-1',
          productName: 'دانتيل فرنسي',
          unitId: 'u-1',
          unitName: 'قطعة',
          quantity: const Quantity(1),
          baseUnitMultiplier: 1,
          unitPrice: const Money(4000),
          totalPrice: const Money(4000),
          createdAt: now,
        ),
      ],
      payments: [
        SalePayment(
          id: 'pay-hist-1',
          merchantId: merchantId,
          branchId: branchId,
          saleId: 'sale-hist-1',
          moneyAccountId: 'acc-1',
          amount: const Money(4000),
          paymentMethod: PaymentMethod.cash,
          createdAt: now,
        ),
      ],
    );
  });

  tearDown(() async {
    await cubit.close();
    await db.close();
  });

  group('SalesCubit Unit Tests', () {
    test('loadSales loads invoices list with customer names', () async {
      await cubit.loadSales(merchantId: merchantId, branchId: branchId);

      expect(cubit.state.status, SalesStatus.loaded);
      expect(cubit.state.sales.length, 1);
      expect(cubit.state.sales.first.invoiceNumber, 'INV-1001');
      expect(cubit.state.sales.first.customerName, 'سارة للخياطة');
    });

    test('search filters invoices by invoice number or customer name', () async {
      await cubit.search('1001', merchantId: merchantId, branchId: branchId);
      expect(cubit.state.sales.length, 1);

      await cubit.search('خياطة', merchantId: merchantId, branchId: branchId);
      expect(cubit.state.sales.length, 1);

      await cubit.search('غير موجود', merchantId: merchantId, branchId: branchId);
      expect(cubit.state.sales.isEmpty, true);
    });

    test('loadSaleDetails retrieves invoice, items and payments', () async {
      await cubit.loadSaleDetails('sale-hist-1');

      expect(cubit.state.status, SalesStatus.loaded);
      expect(cubit.state.selectedSale, isNotNull);
      expect(cubit.state.selectedSale!.id, 'sale-hist-1');
      expect(cubit.state.selectedSaleItems.length, 1);
      expect(cubit.state.selectedSaleItems.first.productName, 'دانتيل فرنسي');
      expect(cubit.state.selectedSalePayments.length, 1);
      expect(cubit.state.selectedSalePayments.first.paymentMethod, PaymentMethod.cash);
    });
  });
}
