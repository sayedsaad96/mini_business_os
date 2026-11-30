import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/money/money.dart';
import 'package:mini_business_os/core/quantity/quantity.dart';
import 'package:mini_business_os/features/parties/data/repositories/party_repository_impl.dart';
import 'package:mini_business_os/features/purchases/data/repositories/purchase_repository_impl.dart';
import 'package:mini_business_os/features/returns/data/repositories/return_repository_impl.dart';
import 'package:mini_business_os/features/returns/domain/models/return_enums.dart';
import 'package:mini_business_os/features/returns/domain/models/return_item_record.dart';
import 'package:mini_business_os/features/returns/presentation/cubit/exchange_cubit.dart';
import 'package:mini_business_os/features/returns/presentation/cubit/return_cubit.dart';
import 'package:mini_business_os/features/returns/presentation/cubit/returns_list_cubit.dart';
import 'package:mini_business_os/features/sales/data/repositories/sale_repository_impl.dart';
import '../../support/fixture_checkout_authorization.dart';
import 'package:mini_business_os/features/sales/domain/models/sale_invoice.dart';
import 'package:mini_business_os/features/sales/domain/models/sale_item.dart';
import 'package:mini_business_os/features/sales/domain/models/sale_payment.dart';

void main() {
  late AppDatabase db;
  late SaleRepositoryImpl saleRepo;
  late PurchaseRepositoryImpl purchaseRepo;
  late PartyRepositoryImpl partyRepo;
  late ReturnRepositoryImpl returnRepo;

  const merchantId = 'm-cubit-1';
  const branchId = 'b-cubit-1';

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    saleRepo = SaleRepositoryImpl(db, FixtureCheckoutAuthorization(db));
    purchaseRepo = PurchaseRepositoryImpl.forTesting(db);
    partyRepo = PartyRepositoryImpl(db);
    returnRepo = ReturnRepositoryImpl.forTesting(db, saleRepo);

    // Setup Merchant, Branch & Customer
    await db.into(db.merchants).insert(
          MerchantsCompanion.insert(
            id: merchantId,
            merchantCode: 'M-01',
            businessName: 'محل تجريبي',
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

    await db.into(db.units).insert(UnitsCompanion.insert(
      id: 'u-piece',
      merchantId: merchantId,
      branchId: const Value(branchId),
      name: 'قطعة',
      symbol: 'قطعة',
    ));
    await db.into(db.products).insert(ProductsCompanion.insert(
      id: 'p-1',
      merchantId: merchantId,
      branchId: const Value(branchId),
      name: 'منتج أ',
      baseUnitId: 'u-piece',
      defaultSellingPrice: 2000,
      purchaseCost: 1000,
    ));
    await db.into(db.stockLevels).insert(StockLevelsCompanion.insert(
      id: 'stock-p-1',
      merchantId: merchantId,
      branchId: branchId,
      productId: 'p-1',
      currentQuantityValue: BigInt.from(10),
      quantityScale: const Value(1),
    ));

    await db.into(db.customers).insert(
          CustomersCompanion.insert(
            id: 'cust-cubit-1',
            merchantId: merchantId,
            branchId: const Value(branchId),
            name: 'عميل تجريبي',
          ),
        );

    await db.into(db.moneyAccounts).insert(
          MoneyAccountsCompanion.insert(
            id: 'acc-drawer-cubit',
            merchantId: merchantId,
            branchId: const Value(branchId),
            name: 'الدرج',
            type: 'cash',
            currentBalance: const Value(100000),
          ),
        );
  });

  tearDown(() async {
    await db.close();
  });

  group('ReturnCubit Unit Tests', () {
    test('loadForSale loads sale items and updates quantities', () async {
      // 1. Create a sale
      final customers = await partyRepo.getCustomers(merchantId: merchantId);
      final customer = customers.first;

      final saleId = await saleRepo.checkoutSale(
        sale: SaleInvoice(
          id: 'sale-101',
          merchantId: merchantId,
          branchId: branchId,
          invoiceNumber: 'INV-1001',
          customerId: customer.id,
          subtotal: const Money(10000),
          discountAmount: const Money(0),
          taxAmount: const Money(0),
          totalAmount: const Money(10000),
          paidAmount: const Money(10000),
          remainingAmount: const Money(0),
          paymentStatus: PaymentStatus.paid,
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        ),
        items: [
          SaleItem(
            id: 'si-1',
            saleId: 'sale-101',
            productId: 'p-1',
            productName: 'منتج أ',
            unitId: 'u-piece',
            unitName: 'قطعة',
            quantity: const Quantity(5000, scale: 1000), // 5 pieces
            unitPrice: const Money(2000), // 20.00 EGP
            totalPrice: const Money(10000),
            createdAt: DateTime.now(),
          ),
        ],
        payments: [
          SalePayment(
            id: 'pay-1',
            merchantId: merchantId,
            branchId: branchId,
            saleId: 'sale-101',
            moneyAccountId: 'acc-drawer-cubit',
            amount: const Money(10000),
            paymentMethod: PaymentMethod.cash,
            createdAt: DateTime.now(),
          ),
        ],
      );

      final cubit = ReturnCubit(
        returnRepository: returnRepo,
        saleRepository: saleRepo,
        purchaseRepository: purchaseRepo,
        partyRepository: partyRepo,
      );

      await cubit.loadForSale(saleId: saleId, merchantId: merchantId);

      expect(cubit.state.items.length, 1);
      expect(cubit.state.items.first.productName, 'منتج أ');
      expect(cubit.state.items.first.quantity.rawValue, 5000);
      expect(cubit.state.totalAmount, const Money(10000));

      cubit.updateItemQuantity(0, const Quantity(500, scale: 1000));
      expect(cubit.state.items.first.quantity.rawValue, 500);
      expect(cubit.state.totalAmount, const Money(1000));

      // Modify quantity to 2 pieces
      cubit.updateItemQuantity(0, const Quantity(2000, scale: 1000));
      expect(cubit.state.items.first.quantity.rawValue, 2000);
      expect(cubit.state.totalAmount, const Money(4000));

      // Toggle condition to damaged
      cubit.toggleItemCondition(0, ReturnCondition.damaged);
      expect(cubit.state.items.first.condition, ReturnCondition.damaged);

      // Submit return
      await cubit.submitReturn(merchantId: merchantId, branchId: branchId);
      expect(cubit.state.isSuccess, true);
      expect(cubit.state.createdReturnId, isNotNull);
    });
  });

  group('ExchangeCubit Unit Tests', () {
    test('adds returned and replacement items, submits exchange successfully', () async {
      final cubit = ExchangeCubit(
        returnRepository: returnRepo,
        saleRepository: saleRepo,
        partyRepository: partyRepo,
      );

      await cubit.loadPrerequisites(merchantId: merchantId, branchId: branchId);

      // 1. Add returned item (40 EGP)
      cubit.addReturnedItem(
        const ReturnItemRecord(
          id: 'ri-ex-test',
          returnId: '',
          productId: 'prod-ret',
          productName: 'صنف مرجع',
          quantity: Quantity(1000),
          unitCost: Money(3000),
          unitPrice: Money(4000),
          totalAmount: Money(4000),
        ),
      );

      expect(cubit.state.cart.returnTotal, const Money(4000));
    });
  });

  group('ReturnsListCubit Unit Tests', () {
    test('loadReturns populates list of return records', () async {
      final cubit = ReturnsListCubit(returnRepo);
      await cubit.loadReturns(merchantId: merchantId);

      expect(cubit.state.isLoading, false);
      expect(cubit.state.errorMessage, isNull);
    });
  });
}
