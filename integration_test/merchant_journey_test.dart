import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mini_business_os/core/config/activation_mode.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/money/money.dart';
import 'package:mini_business_os/core/posting/posting_context.dart';
import 'package:mini_business_os/core/posting/posting_gateway.dart';
import 'package:mini_business_os/core/quantity/quantity.dart';
import 'package:mini_business_os/features/activation/data/repositories/activation_repository_impl.dart';
import 'package:mini_business_os/features/auth/data/repositories/staff_repository_impl.dart';
import 'package:mini_business_os/features/auth/data/repositories/policy_repository_impl.dart';
import 'package:mini_business_os/features/auth/data/services/local_posting_approvals.dart';
import 'package:mini_business_os/features/auth/data/services/local_posting_authorizer.dart';
import 'package:mini_business_os/features/auth/data/services/staff_auth_service_impl.dart';
import 'package:mini_business_os/features/auth/domain/models/user_role.dart';
import 'package:mini_business_os/features/purchases/data/repositories/purchase_repository_impl.dart';
import 'package:mini_business_os/features/purchases/domain/models/purchase_invoice.dart';
import 'package:mini_business_os/features/purchases/domain/models/purchase_item.dart';
import 'package:mini_business_os/features/returns/data/repositories/return_repository_impl.dart';
import 'package:mini_business_os/features/returns/domain/models/return_enums.dart';
import 'package:mini_business_os/features/returns/domain/models/return_item_record.dart';
import 'package:mini_business_os/features/returns/domain/models/return_record.dart';
import 'package:mini_business_os/features/reports/data/repositories/report_repository_impl.dart';
import 'package:mini_business_os/features/sales/domain/models/sale_payment.dart';
import 'package:mini_business_os/features/parties/data/repositories/party_repository_impl.dart';
import 'package:mini_business_os/features/parties/domain/models/party_transaction.dart';
import 'package:mini_business_os/features/sales/data/repositories/sale_repository_impl.dart';
import 'package:mini_business_os/features/sales/domain/models/sale_invoice.dart';
import 'package:mini_business_os/features/sales/domain/models/sale_item.dart';
import 'package:mini_business_os/features/shifts/data/repositories/shift_repository_impl.dart';

import '../test/support/fixture_checkout_authorization.dart';
import '../test/support/staff_pin_fixture.dart';

// Supplies an attributed local identity but deliberately bypasses permissions.
class LocalJourneyAuthority implements PostingAuthority {
  LocalJourneyAuthority(this.context);
  final PostingContext context;
  @override
  String captureSession() => context.sessionId;
  @override
  Future<PostingContext> resolve(
    PostingRequest request,
    String sessionId,
  ) async => context;
  @override
  Future<void> authorize(
    PostingRequest request,
    PostingContext context,
  ) async {}
  @override
  void verifyCurrentSession(PostingContext context) {}
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'local demo: activated owner, credit sale, collection and shift close',
    (tester) async {
      final directory = await Directory.systemTemp.createTemp(
        'mbos-merchant-journey-',
      );
      final file = File('${directory.path}/demo.sqlite');
      var db = AppDatabase.forTesting(NativeDatabase(file));
      addTearDown(() async {
        await db.close();
        await directory.delete(recursive: true);
      });
      final activation = ActivationRepositoryImpl(
        db,
        mode: ActivationMode.demo,
        credentials: testStaffPinCredentials(db),
      );
      await activation.activateDevice(
        activationCode: 'ACT-GARMENT-2026',
        deviceName: 'Local demo register',
        ownerPin: '7416',
      );
      final merchant = (await activation.getActiveMerchant())!.id;
      final branch = (await activation.getActiveBranch())!.id;
      final device = (await activation.getActiveDevice())!.id;
      final staff = StaffRepositoryImpl(
        db,
        credentials: testStaffPinCredentials(db),
      );
      final cashier = await staff.createStaffMember(
        merchantId: merchant,
        branchId: branch,
        name: 'Local cashier',
        role: UserRole.cashier,
        pin: '3827',
      );
      expect(await staff.verifyStaffPin(id: cashier.id, pin: '3827'), isTrue);
      expect(await db.select(db.users).get(), hasLength(2));
      await db
          .into(db.units)
          .insert(
            UnitsCompanion.insert(
              id: 'journey-unit',
              merchantId: merchant,
              branchId: Value(branch),
              name: 'kg',
              symbol: 'kg',
              scale: const Value(1000),
            ),
          );
      await db
          .into(db.products)
          .insert(
            ProductsCompanion.insert(
              id: 'journey-product',
              merchantId: merchant,
              branchId: Value(branch),
              name: 'Synthetic produce',
              baseUnitId: 'journey-unit',
              defaultSellingPrice: 1000,
              purchaseCost: 500,
            ),
          );
      await db
          .into(db.stockLevels)
          .insert(
            StockLevelsCompanion.insert(
              id: 'journey-stock',
              merchantId: merchant,
              branchId: branch,
              productId: 'journey-product',
              currentQuantityValue: BigInt.from(10000),
              quantityScale: const Value(1000),
              averageCost: const Value(500),
            ),
          );
      await db
          .into(db.customers)
          .insert(
            CustomersCompanion.insert(
              id: 'journey-customer',
              merchantId: merchant,
              branchId: Value(branch),
              name: 'Synthetic customer',
            ),
          );
      await db
          .into(db.moneyAccounts)
          .insert(
            MoneyAccountsCompanion.insert(
              id: 'journey-drawer',
              merchantId: merchant,
              branchId: Value(branch),
              name: 'Synthetic drawer',
              type: 'cash',
            ),
          );
      await db
          .into(db.suppliers)
          .insert(
            SuppliersCompanion.insert(
              id: 'journey-supplier',
              merchantId: merchant,
              branchId: Value(branch),
              name: 'Synthetic supplier',
            ),
          );
      final auth = StaffAuthServiceImpl(staff, activation, db: db);
      addTearDown(auth.dispose);
      final owner = (await db.select(db.users).get())
          .singleWhere((user) => user.role == UserRole.owner.name);
      expect(await auth.switchActiveUser(userId: owner.id, pin: '7416'), isTrue);
      final authority = LocalPostingAuthorizer(
        db, auth, LocalPostingApprovals(db, auth, PolicyRepositoryImpl(db)),
      );
      final purchaseTime = DateTime.now();
      await PurchaseRepositoryImpl(db, PostingGateway(db, authority)).receivePurchase(
        purchase: PurchaseInvoice(
          id: 'journey-purchase',
          merchantId: merchant,
          branchId: branch,
          invoiceNumber: 'LOCAL-P1',
          supplierId: 'journey-supplier',
          subtotal: const Money(1000),
          totalAmount: const Money(1000),
          paidAmount: Money.zero(),
          remainingAmount: const Money(1000),
          paymentStatus: PurchasePaymentStatus.unpaid,
          createdAt: purchaseTime,
          updatedAt: purchaseTime,
        ),
        items: [
          PurchaseItem(
            id: 'journey-purchase-item',
            purchaseId: 'journey-purchase',
            productId: 'journey-product',
            productName: 'Synthetic produce',
            unitId: 'journey-unit',
            unitName: 'kg',
            quantity: const Quantity(2000, scale: 1000),
            unitCost: const Money(500),
            totalCost: const Money(1000),
            createdAt: purchaseTime,
          ),
        ],
        payments: [],
      );
      expect(await auth.switchActiveUser(userId: cashier.id, pin: '3827'), isTrue);
      final shifts = ShiftRepositoryImpl(db, authority);
      final shift = await shifts.openShift(
        merchantId: merchant,
        branchId: branch,
        userId: cashier.id,
        deviceId: device,
        openingCash: Money.zero(),
      );
      final now = DateTime.now();
      final sale = SaleInvoice(
        id: 'journey-sale',
        merchantId: merchant,
        branchId: branch,
        invoiceNumber: 'LOCAL-1',
        customerId: 'journey-customer',
        subtotal: const Money(1500),
        discountAmount: Money.zero(),
        taxAmount: Money.zero(),
        totalAmount: const Money(1500),
        paidAmount: Money.zero(),
        remainingAmount: const Money(1500),
        paymentStatus: PaymentStatus.unpaid,
        createdAt: now,
        updatedAt: now,
      );
      final item = SaleItem(
        id: 'journey-item',
        saleId: sale.id,
        productId: 'journey-product',
        productName: 'Synthetic produce',
        unitId: 'journey-unit',
        unitName: 'kg',
        quantity: const Quantity(1500, scale: 1000),
        unitPrice: const Money(1000),
        totalPrice: const Money(1500),
        createdAt: now,
      );
      final sales = SaleRepositoryImpl(db, FixtureCheckoutAuthorization(db));
      await sales.checkoutSale(sale: sale, items: [item], payments: []);
      final cashSale = sale.copyWith(
        id: 'journey-cash-sale',
        invoiceNumber: 'LOCAL-2',
        subtotal: const Money(1000),
        totalAmount: const Money(1000),
        paidAmount: const Money(1000),
        remainingAmount: Money.zero(),
        paymentStatus: PaymentStatus.paid,
      );
      final cashItem = SaleItem(
        id: 'journey-cash-item',
        saleId: cashSale.id,
        productId: 'journey-product',
        productName: 'Synthetic produce',
        unitId: 'journey-unit',
        unitName: 'kg',
        quantity: const Quantity(1000, scale: 1000),
        unitPrice: const Money(1000),
        totalPrice: const Money(1000),
        createdAt: now,
      );
      await sales.checkoutSale(
        sale: cashSale,
        items: [cashItem],
        payments: [
          SalePayment(
            id: 'journey-cash-payment',
            merchantId: merchant,
            branchId: branch,
            saleId: cashSale.id,
            moneyAccountId: 'journey-drawer',
            amount: const Money(1000),
            paymentMethod: PaymentMethod.cash,
            createdAt: now,
          ),
        ],
      );
      final parties = PartyRepositoryImpl(db);
      final receipt = PartyTransaction(
        id: 'journey-receipt',
        merchantId: merchant,
        branchId: branch,
        partyType: PartyType.customer,
        partyId: 'journey-customer',
        transactionType: PartyTransactionType.paymentCollection,
        amount: const Money(600),
        direction: TransactionDirection.credit,
        moneyAccountId: 'journey-drawer',
        createdAt: now,
      );
      await parties.recordPartyTransaction(receipt);
      await parties.recordPartyTransaction(receipt);
      final returns = ReturnRepositoryImpl(
        db,
        sales,
        LocalJourneyAuthority(
          PostingContext(
            merchantId: merchant,
            branchId: branch,
            deviceId: device,
            writerEpoch: 1,
            actorId: cashier.id,
            sessionId: 'local-demo-session',
          ),
        ),
      );
      ReturnItemRecord returnedItem(String id) => ReturnItemRecord(
        id: '$id-item',
        returnId: id,
        sourceInvoiceItemId: cashItem.id,
        productId: 'journey-product',
        productName: 'Synthetic produce',
        unitId: 'journey-unit',
        quantity: const Quantity(500, scale: 1000),
        unitCost: const Money(500),
        unitPrice: const Money(1000),
        totalAmount: const Money(500),
        condition: ReturnCondition.resaleable,
      );
      await returns.processSaleReturn(
        returnRecord: ReturnRecord(
          id: 'journey-return',
          merchantId: merchant,
          branchId: branch,
          returnNumber: 'LOCAL-R1',
          returnType: ReturnType.saleReturn,
          sourceInvoiceId: cashSale.id,
          subtotal: const Money(500),
          totalAmount: const Money(500),
          refundMethod: RefundMethod.cash,
          moneyAccountId: 'journey-drawer',
          createdAt: now,
        ),
        items: [returnedItem('journey-return')],
      );
      final replacement = cashSale.copyWith(
        id: 'journey-exchange-sale',
        invoiceNumber: 'LOCAL-3',
        paidAmount: const Money(500),
      );
      await returns.processExchange(
        returnRecord: ReturnRecord(
          id: 'journey-exchange',
          merchantId: merchant,
          branchId: branch,
          returnNumber: 'LOCAL-R2',
          returnType: ReturnType.saleReturn,
          sourceInvoiceId: cashSale.id,
          subtotal: const Money(500),
          totalAmount: const Money(500),
          refundMethod: RefundMethod.exchange,
          moneyAccountId: 'journey-drawer',
          createdAt: now,
        ),
        returnItems: [returnedItem('journey-exchange')],
        newSale: replacement,
        newItems: [
          SaleItem(
            id: 'journey-exchange-item',
            saleId: replacement.id,
            productId: 'journey-product',
            productName: 'Synthetic produce',
            unitId: 'journey-unit',
            unitName: 'kg',
            quantity: const Quantity(1000, scale: 1000),
            unitPrice: const Money(1000),
            totalPrice: const Money(1000),
            createdAt: now,
          ),
        ],
        payments: [
          SalePayment(
            id: 'journey-exchange-payment',
            merchantId: merchant,
            branchId: branch,
            saleId: replacement.id,
            moneyAccountId: 'journey-drawer',
            amount: const Money(500),
            paymentMethod: PaymentMethod.cash,
            createdAt: now,
          ),
        ],
      );
      expect(
        (await sales.getSaleById(sale.id))!.remainingAmount,
        const Money(900),
      );
      expect(
        (await parties.getCustomerById(
          'journey-customer',
          merchantId: merchant,
          branchId: branch,
        ))!.currentBalance,
        const Money(900),
      );
      expect(
        (await parties.getMoneyAccountById('journey-drawer'))!.currentBalance,
        const Money(1600),
      );
      expect(
        (await db.select(db.stockLevels).getSingle()).currentQuantityValue,
        BigInt.from(9500),
      );
      expect((await db.select(db.paymentAllocations).get()), hasLength(1));
      final summary = await shifts.calculateShiftSummary(shift.id);
      expect(summary.expectedCash, const Money(1600));
      final closed = await shifts.closeShift(
        shiftId: shift.id,
        actualCash: const Money(1600),
      );
      expect(closed.variance, Money.zero());
      final report = await ReportRepositoryImpl(db).getDailyClosingSummary(
        merchantId: merchant,
        branchId: branch,
        date: now,
      );
      expect(report.salesCount, 3);
      expect(report.returnsCount, 2);
      expect(report.grossSales, const Money(3500));
      expect(report.netSales, const Money(2500));
      expect(report.totalRefunds, const Money(1000));
      expect(report.expectedCash, const Money(1600));
      expect(report.actualCash, const Money(1600));
      await db.close();
      db = AppDatabase.forTesting(NativeDatabase(file));
      expect(await db.select(db.sales).get(), hasLength(3));
      expect(await db.select(db.returns).get(), hasLength(2));
      expect(await db.select(db.paymentAllocations).get(), hasLength(1));
      expect(
        (await db.select(db.stockLevels).getSingle()).currentQuantityValue,
        BigInt.from(9500),
      );
    },
  );
}
