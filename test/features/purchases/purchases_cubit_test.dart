import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/money/money.dart';
import 'package:mini_business_os/core/quantity/quantity.dart';
import 'package:mini_business_os/features/purchases/data/repositories/purchase_repository_impl.dart';
import 'package:mini_business_os/features/purchases/domain/models/purchase_invoice.dart';
import 'package:mini_business_os/features/purchases/domain/models/purchase_item.dart';
import 'package:mini_business_os/features/purchases/domain/models/purchase_payment.dart';
import 'package:mini_business_os/features/purchases/domain/repositories/purchase_repository.dart';
import 'package:mini_business_os/features/purchases/presentation/cubit/purchases_cubit.dart';
import 'package:mini_business_os/features/purchases/presentation/cubit/purchases_state.dart';
import 'package:mini_business_os/features/sales/domain/models/sale_payment.dart';

void main() {
  late AppDatabase db;
  late PurchaseRepository purchaseRepo;
  late PurchasesCubit cubit;

  const merchantId = 'm-pc-1';
  const branchId = 'b-pc-1';

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    purchaseRepo = PurchaseRepositoryImpl.forTesting(db);
    cubit = PurchasesCubit(purchaseRepo);

    // Setup base merchant & branch
    await db.into(db.merchants).insert(
          MerchantsCompanion.insert(
            id: merchantId,
            merchantCode: 'M-001',
            businessName: 'سوبرماركت الأمل',
            businessPreset: 'grocery',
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

    // Setup unit & product
    await db.into(db.units).insert(
          UnitsCompanion.insert(
            id: 'u-piece',
            merchantId: merchantId,
            branchId: const Value(branchId),
            name: 'قطعة',
            symbol: 'ق',
            scale: const Value(1),
          ),
        );

    await db.into(db.products).insert(
          ProductsCompanion.insert(
            id: 'p-tea',
            merchantId: merchantId,
            branchId: const Value(branchId),
            name: 'شاي العروسة',
            baseUnitId: 'u-piece',
            defaultSellingPrice: 2000,
            purchaseCost: 1500,
          ),
        );

    // Setup supplier
    await db.into(db.suppliers).insert(
          SuppliersCompanion.insert(
            id: 's-tea-co',
            merchantId: merchantId,
            branchId: const Value(branchId),
            name: 'شركة الشاي الوطنية',
            phone: const Value('01112223334'),
            openingBalance: const Value(0),
            currentBalance: const Value(0),
          ),
        );

    // Setup money account
    await db.into(db.moneyAccounts).insert(
          MoneyAccountsCompanion.insert(
            id: 'acc-drawer',
            merchantId: merchantId,
            branchId: const Value(branchId),
            name: 'درج الكاشير',
            type: 'cash',
            currentBalance: const Value(500000),
          ),
        );
  });

  tearDown(() async {
    await cubit.close();
    await db.close();
  });

  group('PurchasesCubit Tests', () {
    test('loadPurchases loads purchases with supplier details', () async {
      final now = DateTime.now();

      await purchaseRepo.receivePurchase(
        purchase: PurchaseInvoice(
          id: 'p-inv-1',
          merchantId: merchantId,
          branchId: branchId,
          invoiceNumber: 'PUR-0001',
          supplierId: 's-tea-co',
          subtotal: const Money(15000),
          totalAmount: const Money(15000),
          paidAmount: const Money(15000),
          createdAt: now,
          updatedAt: now,
        ),
        items: [
          PurchaseItem(
            id: 'pi-1',
            purchaseId: 'p-inv-1',
            productId: 'p-tea',
            productName: 'شاي العروسة',
            unitId: 'u-piece',
            unitName: 'قطعة',
            quantity: Quantity.integer(10),
            unitCost: const Money(1500),
            totalCost: const Money(15000),
            createdAt: now,
          ),
        ],
        payments: [
          PurchasePayment(
            id: 'pp-1',
            merchantId: merchantId,
            branchId: branchId,
            purchaseId: 'p-inv-1',
            moneyAccountId: 'acc-drawer',
            amount: const Money(15000),
            paymentMethod: PaymentMethod.cash,
            createdAt: now,
          ),
        ],
      );

      await cubit.loadPurchases(merchantId: merchantId);

      expect(cubit.state.status, equals(PurchasesStatus.loaded));
      expect(cubit.state.purchases.length, equals(1));
      expect(cubit.state.purchases.first.invoiceNumber, equals('PUR-0001'));
      expect(cubit.state.purchases.first.supplierName, equals('شركة الشاي الوطنية'));
    });

    test('loadPurchaseDetails loads single purchase with items and payments', () async {
      final now = DateTime.now();

      await purchaseRepo.receivePurchase(
        purchase: PurchaseInvoice(
          id: 'p-inv-2',
          merchantId: merchantId,
          branchId: branchId,
          invoiceNumber: 'PUR-0002',
          supplierInvoiceNumber: 'SRC-999',
          supplierId: 's-tea-co',
          subtotal: const Money(30000),
          totalAmount: const Money(30000),
          paidAmount: const Money(30000),
          createdAt: now,
          updatedAt: now,
        ),
        items: [
          PurchaseItem(
            id: 'pi-2',
            purchaseId: 'p-inv-2',
            productId: 'p-tea',
            productName: 'شاي العروسة',
            unitId: 'u-piece',
            unitName: 'قطعة',
            quantity: Quantity.integer(20),
            unitCost: const Money(1500),
            totalCost: const Money(30000),
            createdAt: now,
          ),
        ],
        payments: [
          PurchasePayment(
            id: 'pp-2',
            merchantId: merchantId,
            branchId: branchId,
            purchaseId: 'p-inv-2',
            moneyAccountId: 'acc-drawer',
            amount: const Money(30000),
            paymentMethod: PaymentMethod.cash,
            createdAt: now,
          ),
        ],
      );

      await cubit.loadPurchaseDetails('p-inv-2');

      expect(cubit.state.status, equals(PurchasesStatus.loaded));
      expect(cubit.state.selectedPurchase, isNotNull);
      expect(cubit.state.selectedPurchase!.supplierInvoiceNumber, equals('SRC-999'));
      expect(cubit.state.selectedPurchaseItems.length, equals(1));
      expect(cubit.state.selectedPurchaseItems.first.productName, equals('شاي العروسة'));
      expect(cubit.state.selectedPurchasePayments.length, equals(1));
      expect(cubit.state.selectedPurchasePayments.first.moneyAccountName, equals('درج الكاشير'));

      cubit.clearSelectedPurchase();
      expect(cubit.state.selectedPurchase, isNull);
      expect(cubit.state.selectedPurchaseItems, isEmpty);
    });
  });
}
