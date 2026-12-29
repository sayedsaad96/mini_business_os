import 'package:mini_business_os/features/parties/domain/models/customer.dart';
import 'package:mini_business_os/features/parties/domain/models/supplier.dart';

import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/money/invoice_tax.dart';
import 'package:mini_business_os/core/di/injection.dart';
import 'package:mini_business_os/core/money/money.dart';
import 'package:mini_business_os/core/posting/posting_context.dart';
import 'package:mini_business_os/core/posting/posting_gateway.dart';
import 'package:mini_business_os/core/quantity/quantity.dart';
import 'package:mini_business_os/features/activation/data/services/device_licence_store_impl.dart';
import 'package:mini_business_os/features/activation/domain/services/device_licence_store.dart';
import 'package:mini_business_os/features/auth/data/repositories/policy_repository_impl.dart';
import 'package:mini_business_os/features/auth/data/repositories/staff_repository_impl.dart';
import 'package:mini_business_os/features/auth/data/services/local_posting_approvals.dart';
import 'package:mini_business_os/features/auth/data/services/local_posting_authorizer.dart';
import 'package:mini_business_os/features/auth/domain/models/app_capability.dart';
import 'package:mini_business_os/features/auth/domain/models/checkout_approval_required.dart';
import 'package:mini_business_os/features/auth/domain/models/posting_approval_required.dart';
import 'package:mini_business_os/features/auth/domain/models/user_role.dart';
import 'package:mini_business_os/features/auth/domain/repositories/staff_repository.dart';
import 'package:mini_business_os/features/auth/domain/services/staff_auth_service.dart';
import 'package:mini_business_os/features/auth/domain/services/staff_access_authorizer.dart';
import 'package:mini_business_os/features/backup/data/services/backup_deserializer.dart';
import 'package:mini_business_os/features/backup/data/services/backup_serializer.dart';
import 'package:mini_business_os/features/backup/domain/models/backup_package.dart';
import 'package:mini_business_os/features/expenses/domain/models/expense.dart';
import 'package:mini_business_os/features/expenses/domain/repositories/expense_repository.dart';
import 'package:mini_business_os/features/inventory/domain/models/stock_movement.dart';
import 'package:mini_business_os/features/inventory/domain/repositories/inventory_repository.dart';
import 'package:mini_business_os/features/parties/domain/models/money_account.dart';
import 'package:mini_business_os/features/parties/domain/models/payment_allocation.dart';
import 'package:mini_business_os/features/parties/domain/models/party_transaction.dart';
import 'package:mini_business_os/features/parties/data/repositories/party_repository_impl.dart';
import 'package:mini_business_os/features/parties/domain/repositories/party_repository.dart';
import 'package:mini_business_os/features/purchases/domain/models/purchase_invoice.dart';
import 'package:mini_business_os/features/purchases/domain/models/purchase_item.dart';
import 'package:mini_business_os/features/purchases/domain/models/purchase_payment.dart';
import 'package:mini_business_os/features/purchases/domain/repositories/purchase_repository.dart';
import 'package:mini_business_os/features/purchases/presentation/screens/purchase_detail_screen.dart';
import 'package:mini_business_os/features/reports/domain/repositories/report_repository.dart';
import 'package:mini_business_os/features/reports/data/services/branch_business_time_settings.dart';
import 'package:mini_business_os/features/returns/data/services/historical_return_credit_reconciliation.dart';
import 'package:mini_business_os/features/returns/domain/models/invoice_revision.dart';
import 'package:mini_business_os/features/returns/domain/models/invoice_price_correction.dart';
import 'package:mini_business_os/features/returns/domain/models/sale_price_correction.dart';
import 'package:mini_business_os/features/returns/domain/models/return_enums.dart';
import 'package:mini_business_os/features/returns/domain/models/return_item_record.dart';
import 'package:mini_business_os/features/returns/domain/models/return_record.dart';
import 'package:mini_business_os/features/returns/domain/repositories/return_repository.dart';
import 'package:mini_business_os/features/returns/domain/repositories/invoice_revision_repository.dart';
import 'package:mini_business_os/features/sales/domain/models/sale_invoice.dart';
import 'package:mini_business_os/features/sales/domain/models/sale_item.dart';
import 'package:mini_business_os/features/sales/domain/models/sale_payment.dart';
import 'package:mini_business_os/features/sales/domain/repositories/sale_repository.dart';
import 'package:mini_business_os/features/sales/presentation/screens/sale_detail_screen.dart';
import 'package:mini_business_os/features/shifts/domain/repositories/shift_repository.dart';

import '../../support/licence_fixture.dart';
import '../../support/staff_pin_fixture.dart';

Future<PostingApprovalRequired> _postingReview(
  Future<void> Function() attempt,
) async {
  try {
    await attempt();
    throw TestFailure('Expected an approval review');
  } on PostingApprovalRequired catch (review) {
    return review;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;

  Future<void> seedCustomer() => db
      .into(db.customers)
      .insert(
        CustomersCompanion.insert(
          id: 'customer',
          merchantId: 'merchant',
          branchId: const Value('branch'),
          name: 'Customer',
        ),
      );

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await setupTestInjection(testDb: db);
    await db
        .into(db.merchants)
        .insert(
          MerchantsCompanion.insert(
            id: 'merchant',
            merchantCode: 'M',
            businessName: 'Shop',
            businessPreset: 'general_trade',
          ),
        );
    await db
        .into(db.branches)
        .insert(
          BranchesCompanion.insert(
            id: 'branch',
            merchantId: 'merchant',
            branchCode: 'B',
            name: 'Branch',
          ),
        );
    await db
        .into(db.devices)
        .insert(
          DevicesCompanion.insert(
            id: 'device',
            merchantId: 'merchant',
            branchId: const Value('branch'),
            deviceName: 'Register',
            platform: 'windows',
          ),
        );
    await seedCustomer();
    await db
        .into(db.units)
        .insert(
          UnitsCompanion.insert(
            id: 'unit',
            merchantId: 'merchant',
            branchId: const Value('branch'),
            name: 'Unit',
            symbol: 'u',
          ),
        );
    await db
        .into(db.products)
        .insert(
          ProductsCompanion.insert(
            id: 'product',
            merchantId: 'merchant',
            branchId: const Value('branch'),
            name: 'Product',
            baseUnitId: 'unit',
            defaultSellingPrice: 2000,
            purchaseCost: 1000,
            trackStock: const Value(false),
          ),
        );
  });

  tearDown(() async {
    await getIt.reset();
    await db.close();
  });

  Future<String> post({
    String? actorId,
    String? deviceId,
    String branchId = 'branch',
    int discount = 0,
    int priceCut = 0,
    int quantity = 1,
    String? approvalId,
    String? notes,
    String id = 'sale',
    int paid = 0,
    int tax = 0,
    InvoiceTaxRule? taxRule,
    DateTime? createdAt,
  }) {
    final now = createdAt ?? DateTime(2026, 11, 20);
    final unitPrice = Money(2000 - priceCut);
    final subtotal = Money((2000 - priceCut) * quantity);
    final total = Money(subtotal.minorUnits - discount + tax);
    return getIt<SaleRepository>().checkoutSale(
      sale: SaleInvoice(
        id: id,
        merchantId: 'merchant',
        branchId: branchId,
        invoiceNumber: 'INV-1',
        customerId: 'customer',
        cashierId: actorId,
        deviceId: deviceId,
        subtotal: subtotal,
        discountAmount: Money(discount),
        taxAmount: Money(tax),
        totalAmount: total,
        paidAmount: Money(paid),
        remainingAmount: total - Money(paid),
        paymentStatus: paid == 0
            ? PaymentStatus.unpaid
            : paid == total.minorUnits
            ? PaymentStatus.paid
            : PaymentStatus.partiallyPaid,
        createdAt: now,
        updatedAt: now,
        notes: notes,
      ),
      items: [
        SaleItem(
          id: 'line-$id',
          saleId: id,
          productId: 'product',
          productName: 'Product',
          unitId: 'unit',
          unitName: 'Unit',
          quantity: Quantity(quantity),
          unitPrice: unitPrice,
          totalPrice: subtotal,
          taxRule: taxRule,
          createdAt: now,
        ),
      ],
      payments: [
        if (paid > 0)
          SalePayment(
            id: 'payment-$id',
            merchantId: 'merchant',
            branchId: branchId,
            saleId: id,
            moneyAccountId: 'bank',
            amount: Money(paid),
            paymentMethod: PaymentMethod.bankTransfer,
            createdAt: now,
          ),
      ],
      approvalId: approvalId,
    );
  }

  Future<String> createStaff(
    UserRole role, {
    String branchId = 'branch',
    String pin = '2481',
  }) async {
    final user =
        await StaffRepositoryImpl(
          db,
          credentials: testStaffPinCredentials(db),
        ).createStaffMember(
          merchantId: 'merchant',
          branchId: branchId,
          name: role.name,
          role: role,
          pin: pin,
        );
    return user.id;
  }

  Future<void> enter(String id, {String pin = '2481'}) async {
    expect(
      await getIt<StaffAuthService>().switchActiveUser(userId: id, pin: pin),
      isTrue,
    );
  }

  Future<CheckoutApprovalRequired> reviewFor({
    int discount = 180,
    int priceCut = 0,
    InvoiceTaxRule? taxRule,
  }) async {
    try {
      await post(discount: discount, priceCut: priceCut, taxRule: taxRule);
      throw TestFailure('Expected an approval prompt');
    } on CheckoutApprovalRequired catch (review) {
      return review;
    }
  }

  Future<String> approve(
    PostingApprovalRequired review, {
    String pin = '9062',
    String? reason,
  }) =>
      getIt<LocalPostingApprovals>().approve(review, pin: pin, reason: reason);

  Future<void> seedExpenseAccount(String id, {String type = 'bank'}) => db
      .into(db.moneyAccounts)
      .insert(
        MoneyAccountsCompanion.insert(
          id: id,
          merchantId: 'merchant',
          branchId: const Value('branch'),
          name: id,
          type: type,
          currentBalance: const Value(100000),
        ),
      );

  const purchaseTarget = InvoiceRevisionTarget(
    kind: InvoiceKind.purchase,
    invoiceId: 'purchase',
    merchantId: 'merchant',
    branchId: 'branch',
  );

  Future<void> receiveTaxedPurchase({int paid = 500}) async {
    await seedExpenseAccount('bank');
    await db
        .into(db.suppliers)
        .insert(
          SuppliersCompanion.insert(
            id: 'supplier',
            merchantId: 'merchant',
            branchId: const Value('branch'),
            name: 'Supplier',
          ),
        );
    await (db.update(db.products)..where((row) => row.id.equals('product')))
        .write(const ProductsCompanion(trackStock: Value(true)));
    final date = DateTime(2026, 11, 19);
    await getIt<PurchaseRepository>().receivePurchase(
      purchase: PurchaseInvoice(
        id: purchaseTarget.invoiceId,
        merchantId: 'merchant',
        branchId: 'branch',
        invoiceNumber: 'P-1',
        supplierId: 'supplier',
        subtotal: const Money(2000),
        taxAmount: const Money(200),
        totalAmount: const Money(2200),
        paidAmount: Money(paid),
        remainingAmount: Money(2200 - paid),
        paymentStatus: paid == 2200
            ? PurchasePaymentStatus.paid
            : PurchasePaymentStatus.partiallyPaid,
        createdAt: date,
        updatedAt: date,
      ),
      items: [
        PurchaseItem(
          id: 'purchase-line',
          purchaseId: purchaseTarget.invoiceId,
          productId: 'product',
          productName: 'Product',
          unitId: 'unit',
          unitName: 'Unit',
          quantity: const Quantity(2),
          unitCost: const Money(1000),
          totalCost: const Money(2000),
          taxRule: const InvoiceTaxRule(
            mode: InvoiceTaxMode.exclusive,
            rateBasisPoints: 1000,
          ),
          createdAt: date,
        ),
      ],
      payments: [
        PurchasePayment(
          id: 'purchase-payment',
          merchantId: 'merchant',
          branchId: 'branch',
          purchaseId: purchaseTarget.invoiceId,
          moneyAccountId: 'bank',
          amount: Money(paid),
          paymentMethod: PaymentMethod.bankTransfer,
          createdAt: date,
        ),
      ],
    );
  }

  Expense expenseDraft({int amount = 30001, String accountId = 'bank'}) {
    final date = DateTime(2026, 11, 21);
    return Expense(
      id: 'expense',
      merchantId: 'merchant',
      branchId: 'branch',
      moneyAccountId: accountId,
      categoryId: 'rent',
      categoryName: 'Rent',
      amount: Money(amount),
      paymentMethod: 'bank_transfer',
      expenseDate: date,
      createdAt: date,
    );
  }

  Future<PostingApprovalRequired> expenseReview(Expense expense) async {
    try {
      await getIt<ExpenseRepository>().recordExpense(expense);
      throw TestFailure('Expected an expense approval');
    } on PostingApprovalRequired catch (review) {
      return review;
    }
  }

  test(
    'checkout requires an authenticated staff session inside the repository',
    () async {
      await expectLater(post(), throwsStateError);
      expect(await db.select(db.sales).get(), isEmpty);
      expect(await db.select(db.partyTransactions).get(), isEmpty);
      expect(await db.select(db.syncOutbox).get(), isEmpty);
    },
  );

  test('party openings require a writable branch and post the opening ledger atomically', () async {
    await enter(await createStaff(UserRole.owner));
    final parties = getIt<PartyRepository>();
    Future<void> customer() => parties.saveCustomer(
      Customer(
        id: 'new-c',
        merchantId: 'merchant',
        branchId: 'branch',
        name: 'New',
        openingBalance: const Money(100),
      ),
    );
    Future<void> supplier() => parties.saveSupplier(
      Supplier(
        id: 'new-s',
        merchantId: 'merchant',
        branchId: 'branch',
        name: 'New',
        openingBalance: const Money(200),
      ),
    );
    await db
        .into(db.syncMeta)
        .insert(
          SyncMetaCompanion.insert(
            key: 'restore_reconciliation_required',
            value: 'true',
            updatedAt: DateTime.now(),
          ),
        );
    await expectLater(customer(), throwsStateError);
    await expectLater(supplier(), throwsStateError);
    expect(await db.select(db.partyTransactions).get(), isEmpty);
    await db.delete(db.syncMeta).go();
    await customer();
    await supplier();
    final events = await db.select(db.syncOutbox).get();
    expect(events, hasLength(2));
    for (final row in await db.select(db.partyTransactions).get()) {
      expect(events.where((e) => e.payload.contains(row.id)), hasLength(1));
    }
  });

  test(
    'changing branch time requires its owner and records the setting',
    () async {
      final settings = getIt<BranchBusinessTimeSettings>();
      Future<void> save(String branch, String zone) => settings.save(
        merchantId: 'merchant',
        branchId: branch,
        timeZoneId: zone,
      );
      await enter(await createStaff(UserRole.cashier));
      await expectLater(save('branch', 'Asia/Riyadh'), throwsStateError);
      await enter(await createStaff(UserRole.owner));
      await expectLater(save('other-branch', 'Asia/Riyadh'), throwsStateError);
      await expectLater(save('branch', 'Invalid/Zone'), throwsArgumentError);
      await save('branch', 'Asia/Riyadh');

      final branch = await (db.select(
        db.branches,
      )..where((b) => b.id.equals('branch'))).getSingle();
      expect(branch.businessTimeZone, 'Asia/Riyadh');
      final audit =
          await (db.select(db.auditLogs)..where(
                (row) => row.action.equals(branchBusinessTimeChangeAction),
              ))
              .getSingle();
      expect(audit.branchId, 'branch');
      expect(audit.userId, getIt<StaffAuthService>().activeSession!.userId);
    },
  );

  test('a cashier cannot credit a customer return above the refund limit without approval', () async {
    await createStaff(UserRole.manager, pin: '9062');
    await enter(await createStaff(UserRole.cashier));
    final date = DateTime(2026, 11, 21);
    const amount = Money(50001);
    final record = ReturnRecord(
      id: 'return',
      merchantId: 'merchant',
      branchId: 'branch',
      returnNumber: '',
      returnType: ReturnType.saleReturn,
      partyId: 'customer',
      subtotal: amount,
      totalAmount: amount,
      refundMethod: RefundMethod.customerBalance,
      createdAt: date,
    );
    const line = ReturnItemRecord(
      id: 'return-line',
      returnId: 'return',
      productId: 'product',
      productName: 'Product',
      unitId: 'unit',
      quantity: Quantity(1),
      unitCost: Money(0),
      unitPrice: amount,
      totalAmount: amount,
    );
    final save = getIt<ReturnRepository>().processSaleReturn;
    final review = await _postingReview(
      () => save(returnRecord: record, items: [line]),
    );
    expect(review.requiredRole, UserRole.manager);
    expect(await db.select(db.returns).get(), isEmpty);
    expect(await db.select(db.partyTransactions).get(), isEmpty);

    final approvalId = await approve(review);
    await expectLater(
      save(
        returnRecord: record,
        items: [line.copyWith(condition: ReturnCondition.damaged)],
        approvalId: approvalId,
      ),
      throwsStateError,
    );
    expect(
      await save(returnRecord: record, items: [line], approvalId: approvalId),
      record.id,
    );
    expect(
      await save(returnRecord: record, items: [line], approvalId: approvalId),
      record.id,
    );
    expect((await db.select(db.customers).getSingle()).currentBalance, -50001);
    expect(await db.select(db.returns).get(), hasLength(1));
    expect(
      (await db.select(db.postingReceipts).getSingle()).action,
      saleReturnAction,
    );
  });

  test('a cash refund requires the operator shift and records the ledger attribution', () async {
    await seedExpenseAccount('drawer', type: 'cash');
    final cashier = await createStaff(UserRole.cashier);
    await enter(cashier);
    final record = ReturnRecord(
      id: 'drawer-return',
      merchantId: 'merchant',
      branchId: 'branch',
      returnNumber: '',
      returnType: ReturnType.saleReturn,
      subtotal: const Money(1000),
      totalAmount: const Money(1000),
      refundMethod: RefundMethod.cash,
      moneyAccountId: 'drawer',
      createdAt: DateTime(2026, 11, 21),
    );
    const line = ReturnItemRecord(
      id: 'drawer-line',
      returnId: 'drawer-return',
      productId: 'product',
      productName: 'Product',
      quantity: Quantity(1),
      unitCost: Money(0),
      unitPrice: Money(1000),
      totalAmount: Money(1000),
    );
    Future<String> refund() => getIt<ReturnRepository>().processSaleReturn(
      returnRecord: record,
      items: [line],
    );
    await expectLater(refund(), throwsStateError);
    expect(await db.select(db.returns).get(), isEmpty);
    final shift = await getIt<ShiftRepository>().openShift(
      merchantId: 'merchant',
      branchId: 'branch',
      openingCash: const Money(0),
    );
    expect(await refund(), record.id);
    final movement = (await db.select(db.moneyAccountMovements).get())
        .singleWhere((row) => row.kind == 'customer_refund');
    expect(movement.actorId, cashier);
    expect(movement.deviceId, 'device');
    expect(movement.shiftId, shift.id);
    expect(movement.signedAmount, -1000);
    final summary = await getIt<ShiftRepository>().calculateShiftSummary(
      shift.id,
    );
    expect(summary.cashRefunds, const Money(1000));
    expect(summary.expectedCash, const Money(-1000));
  });

  test('exchange first clears source debt and posts the same net collection only once', () async {
    await seedExpenseAccount('drawer', type: 'cash');
    await enter(await createStaff(UserRole.cashier));
    await post(discount: 2, tax: 7);
    await getIt<ShiftRepository>().openShift(
      merchantId: 'merchant',
      branchId: 'branch',
      openingCash: const Money(0),
    );
    final date = DateTime.now();
    final record = ReturnRecord(
      id: 'exchange',
      merchantId: 'merchant',
      branchId: 'branch',
      returnNumber: '',
      sourceInvoiceId: 'sale',
      returnType: ReturnType.saleReturn,
      partyId: 'customer',
      subtotal: const Money(1998),
      taxAmount: const Money(7),
      totalAmount: const Money(2005),
      refundMethod: RefundMethod.exchange,
      moneyAccountId: 'drawer',
      createdAt: date,
    );
    final replacement = SaleInvoice(
      id: 'replacement',
      merchantId: 'merchant',
      branchId: 'branch',
      invoiceNumber: 'INV-2',
      customerId: 'customer',
      subtotal: const Money(2000),
      discountAmount: const Money(0),
      taxAmount: const Money(0),
      totalAmount: const Money(2000),
      paidAmount: const Money(2000),
      remainingAmount: const Money(0),
      paymentStatus: PaymentStatus.paid,
      createdAt: date,
      updatedAt: date,
    );
    Future<String> apply(Money quote) =>
        getIt<ReturnRepository>().processExchange(
          returnRecord: record,
          returnItems: const [
            ReturnItemRecord(
              id: 'return-line',
              returnId: 'exchange',
              sourceInvoiceItemId: 'line-sale',
              productId: 'product',
              productName: 'Product',
              unitId: 'unit',
              quantity: Quantity(1),
              unitCost: Money(1000),
              unitPrice: Money(2000),
              totalAmount: Money(1998),
              taxAmount: Money(7),
            ),
          ],
          newSale: replacement,
          newItems: [
            SaleItem(
              id: 'replacement-line',
              saleId: 'replacement',
              productId: 'product',
              productName: 'Product',
              unitId: 'unit',
              unitName: 'Unit',
              quantity: const Quantity(1),
              unitPrice: const Money(2000),
              totalPrice: const Money(2000),
              createdAt: date,
            ),
          ],
          payments: [
            SalePayment(
              id: 'net-payment',
              merchantId: 'merchant',
              branchId: 'branch',
              saleId: 'replacement',
              moneyAccountId: 'drawer',
              paymentMethod: PaymentMethod.cash,
              amount: const Money(2000),
              createdAt: date,
            ),
          ],
          expectedNetDifference: quote,
        );
    await expectLater(apply(const Money(0)), throwsStateError);
    expect(await db.select(db.returns).get(), isEmpty);
    expect(await apply(const Money(2000)), 'replacement');
    expect(await apply(const Money(2000)), 'replacement');
    expect((await db.select(db.returnItems).getSingle()).lineTaxAmount, 7);
    final source = (await getIt<SaleRepository>().getSaleById('sale'))!;
    expect(source.remainingAmount, const Money(0));
    expect((await db.select(db.customers).getSingle()).currentBalance, 0);
    expect((await db.select(db.payments).getSingle()).amount, 2000);
    final exchangeReceipts = (await db.select(db.postingReceipts).get()).where(
      (receipt) => receipt.action == saleExchangeAction,
    );
    expect(exchangeReceipts, hasLength(1));
    await expectLater(
      getIt<ReturnRepository>().cancelSaleInvoice(
        saleId: 'replacement',
        merchantId: 'merchant',
        branchId: 'branch',
        reason: 'changed mind',
      ),
      throwsStateError,
    );
  });

  test('cashier requires approval to void an invoice', () async {
    await createStaff(UserRole.manager, pin: '9062');
    await enter(await createStaff(UserRole.cashier));
    final saleId = await post();
    Future<void> cancel({
      String reason = 'Customer changed order',
      String? approvalId,
    }) => getIt<ReturnRepository>().cancelSaleInvoice(
      saleId: saleId,
      merchantId: 'merchant',
      branchId: 'branch',
      reason: reason,
      approvalId: approvalId,
    );
    final review = await _postingReview(cancel);
    expect(review.requiredRole, UserRole.manager);
    expect((await db.select(db.sales).getSingle()).status, 'completed');
    final approvalId = await approve(review);
    await expectLater(
      cancel(approvalId: approvalId, reason: 'Different reason'),
      throwsStateError,
    );
    await cancel(approvalId: approvalId);
    await cancel(approvalId: approvalId);
    expect((await db.select(db.sales).getSingle()).status, 'cancelled');
    final voidReceipts = (await db.select(db.postingReceipts).get()).where(
      (receipt) => receipt.action == saleVoidAction,
    );
    expect(voidReceipts, hasLength(1));
    expect((await db.select(db.customers).getSingle()).currentBalance, 0);
  });

  test(
    'expense above cashier limit leaves the expense and ledger untouched',
    () async {
      await seedExpenseAccount('bank');
      await enter(await createStaff(UserRole.cashier));
      expect(
        (await expenseReview(expenseDraft())).requiredRole,
        UserRole.manager,
      );
      expect(await db.select(db.expenses).get(), isEmpty);
      expect(await db.select(db.moneyAccountMovements).get(), isEmpty);
      expect(await db.select(db.syncOutbox).get(), isEmpty);
    },
  );

  test(
    'expense approval is exact and rolls back with a failed account movement',
    () async {
      await seedExpenseAccount('bank');
      await seedExpenseAccount('other-bank');
      await createStaff(UserRole.manager, pin: '9062');
      final cashier = await createStaff(UserRole.cashier);
      await enter(cashier);
      final expense = expenseDraft();
      final record = getIt<ExpenseRepository>().recordExpense;
      final approval = await approve(await expenseReview(expense));

      for (final edit in [
        expense.copyWith(notes: 'edited'),
        expense.copyWith(moneyAccountId: 'other-bank'),
      ]) {
        await expectLater(record(edit, approvalId: approval), throwsStateError);
      }
      final bank = db.update(db.moneyAccounts)
        ..where((row) => row.id.equals('bank'));
      await bank.write(
        const MoneyAccountsCompanion(
          currentBalance: Value(-9223372036854775807),
        ),
      );
      await expectLater(
        record(expense, approvalId: approval),
        throwsA(isA<RangeError>()),
      );
      expect(
        (await db.select(db.postingApprovals).getSingle()).consumedAtMillis,
        isNull,
      );
      expect(await db.select(db.expenses).get(), isEmpty);
      expect(await db.select(db.syncOutbox).get(), isEmpty);

      await bank.write(
        const MoneyAccountsCompanion(currentBalance: Value(100000)),
      );
      await Future.wait([
        record(expense, approvalId: approval),
        record(expense, approvalId: approval),
      ]);
      expect(await db.select(db.expenses).get(), hasLength(1));
      final debit = (await db.select(db.moneyAccountMovements).get())
          .singleWhere((move) => move.kind == 'expense');
      expect(debit.actorId, cashier);
      expect(debit.deviceId, 'device');
      expect(debit.shiftId, isNull);
      expect(debit.signedAmount, -30001);
      expect(
        (await db.select(db.postingApprovals).getSingle())
            .consumedTransactionId,
        expense.id,
      );
      expect(
        (await db.select(db.syncOutbox).getSingle()).entityType,
        'expense',
      );
      await expectLater(
        getIt<ExpenseRepository>().deleteExpense(expense.id),
        throwsStateError,
      );
      expect(await db.select(db.expenses).get(), hasLength(1));
    },
  );

  test('expense roles enforce an inclusive limit and require owner above the manager cap', () async {
    await seedExpenseAccount('bank');
    final record = getIt<ExpenseRepository>().recordExpense;
    await expectLater(record(expenseDraft()), throwsStateError);
    await enter(await createStaff(UserRole.viewer));
    await expectLater(record(expenseDraft(amount: 1)), throwsStateError);

    await enter(await createStaff(UserRole.cashier, pin: '3817'), pin: '3817');
    expect(
      (await expenseReview(expenseDraft(amount: 200001))).requiredRole,
      UserRole.owner,
    );
    await record(expenseDraft(amount: 30000));
    await enter(
      await createStaff(UserRole.accountant, pin: '8516'),
      pin: '8516',
    );
    await record(
      expenseDraft(amount: 500000).copyWith(id: 'accountant-expense'),
    );
    expect(await db.select(db.expenses).get(), hasLength(2));
  });

  test('revising the expense policy invalidates an unspent approval', () async {
    await seedExpenseAccount('bank');
    await createStaff(UserRole.manager, pin: '9062');
    await enter(await createStaff(UserRole.cashier));
    final expense = expenseDraft();
    final approval = await approve(await expenseReview(expense));
    final policies = PolicyRepositoryImpl(db);
    await policies.savePolicy(
      await policies.getPolicyForRole(
        merchantId: 'merchant',
        role: UserRole.manager,
      ),
    );

    await expectLater(
      getIt<ExpenseRepository>().recordExpense(expense, approvalId: approval),
      throwsStateError,
    );
    expect(
      (await db.select(db.postingApprovals).getSingle()).consumedAtMillis,
      isNull,
    );
    expect(await db.select(db.expenses).get(), isEmpty);
  });

  test('shift variance checks allow the owner to reconcile a legacy unassigned drawer', () async {
    final owner = await createStaff(UserRole.owner);
    final cashier = await createStaff(UserRole.cashier);
    await db
        .into(db.cashShifts)
        .insert(
          CashShiftsCompanion.insert(
            id: 'legacy-shift',
            merchantId: 'merchant',
            branchId: 'branch',
            shiftNumber: 1,
            openedAt: DateTime.now(),
            openingCash: 1000,
          ),
        );
    await expectLater(
      getIt<StaffAuthService>().switchActiveUser(userId: cashier, pin: '2481'),
      throwsA(isA<StaffHandoffBlocked>()),
    );
    await enter(owner);
    final closed = await getIt<ShiftRepository>().closeShift(
      shiftId: 'legacy-shift',
      actualCash: const Money(1000),
    );
    expect(closed.variance, Money.zero());
    expect(closed.userId, owner);
    expect(closed.deviceId, 'device');
  });

  test('shift variance limit is inclusive and applies to surplus', () async {
    final cashier = await createStaff(UserRole.cashier);
    await enter(cashier);
    final shifts = getIt<ShiftRepository>();
    final first = await shifts.openShift(
      merchantId: 'merchant',
      branchId: 'branch',
      openingCash: const Money(50000),
    );
    final closed = await shifts.closeShift(
      shiftId: first.id,
      actualCash: const Money(60000),
    );
    expect(closed.variance!.minorUnits, 10000);
    final second = await shifts.openShift(
      merchantId: 'merchant',
      branchId: 'branch',
      openingCash: const Money(50000),
    );
    final review = await _postingReview(() async {
      await shifts.closeShift(
        shiftId: second.id,
        actualCash: const Money(60001),
      );
    });
    expect(review.request.shiftCloseTerms!.amountMinor, 10001);
    expect(
      (await shifts.getActiveShift('branch'))!.variance!.minorUnits,
      10001,
    );
  });

  test('shift variance requires an authenticated matching approval and freezes the drawer', () async {
    await seedExpenseAccount('drawer', type: 'cash');
    final manager = await createStaff(UserRole.manager, pin: '9062');
    final cashier = await createStaff(UserRole.cashier);
    await enter(cashier);
    final shifts = getIt<ShiftRepository>();
    final shift = await shifts.openShift(
      merchantId: 'merchant',
      branchId: 'branch',
      openingCash: const Money(50000),
    );
    final review = await _postingReview(() async {
      await shifts.closeShift(
        shiftId: shift.id,
        actualCash: const Money(35000),
      );
    });
    expect(review.requiredRole, UserRole.manager);
    final pending = await shifts.getActiveShift('branch');
    expect(pending!.variance!.minorUnits, -15000);
    expect(pending.status.toDbString(), 'close_pending_approval');
    await expectLater(
      getIt<StaffAuthService>().switchActiveUser(userId: manager, pin: '9062'),
      throwsA(isA<StaffHandoffBlocked>()),
    );
    await expectLater(
      shifts.openShift(
        merchantId: 'merchant',
        branchId: 'branch',
        openingCash: const Money(0),
      ),
      throwsStateError,
    );
    await expectLater(
      getIt<ExpenseRepository>().recordExpense(
        expenseDraft(
          amount: 100,
          accountId: 'drawer',
        ).copyWith(paymentMethod: 'cash'),
      ),
      throwsStateError,
    );
    final grant = await approve(review);
    await expectLater(
      shifts.closeShift(
        shiftId: shift.id,
        actualCash: const Money(36000),
        approvalId: grant,
      ),
      throwsStateError,
    );
    final closed = await shifts.closeShift(
      shiftId: shift.id,
      actualCash: const Money(35000),
      approvalId: grant,
      sessionId: review.context.sessionId,
    );
    expect(closed.isClosed, isTrue);
    expect(closed.variance!.minorUnits, -15000);
  });

  test('opening a shift binds it to the current operator and allows a cash expense', () async {
    await seedExpenseAccount('drawer', type: 'cash');
    final shifts = getIt<ShiftRepository>();
    final open = shifts.openShift;
    await expectLater(
      open(
        merchantId: 'merchant',
        branchId: 'branch',
        openingCash: const Money(0),
      ),
      throwsStateError,
    );
    final cashier = await createStaff(UserRole.cashier);
    await enter(cashier);
    await expectLater(
      open(
        merchantId: 'merchant',
        branchId: 'branch',
        userId: 'different-user',
        openingCash: const Money(0),
      ),
      throwsStateError,
    );
    final shift = await open(
      merchantId: 'merchant',
      branchId: 'branch',
      openingCash: const Money(0),
    );
    expect(shift.userId, cashier);
    expect(shift.deviceId, 'device');

    final expense = expenseDraft(
      amount: 100,
      accountId: 'drawer',
    ).copyWith(paymentMethod: 'cash');
    await getIt<ExpenseRepository>().recordExpense(expense);
    final debit = (await db.select(db.moneyAccountMovements).get()).singleWhere(
      (move) => move.kind == 'expense',
    );
    expect(debit.shiftId, shift.id);
  });

  test('cash expense requires the active employee shift even when the drawer has a balance', () async {
    await seedExpenseAccount('drawer', type: 'cash');
    final cashier = await createStaff(UserRole.cashier);
    await enter(cashier);
    final record = getIt<ExpenseRepository>().recordExpense;
    final expense = expenseDraft(
      amount: 100,
      accountId: 'drawer',
    ).copyWith(paymentMethod: 'cash');
    await expectLater(record(expense), throwsStateError);
    await db
        .into(db.cashShifts)
        .insert(
          CashShiftsCompanion.insert(
            id: 'shift',
            merchantId: 'merchant',
            branchId: 'branch',
            userId: Value(cashier),
            deviceId: const Value('device'),
            shiftNumber: 1,
            openedAt: DateTime.now(),
            openingCash: 0,
            status: const Value('close_pending_approval'),
          ),
        );
    await expectLater(record(expense), throwsStateError);
    await expectLater(
      getIt<ShiftRepository>().openShift(
        merchantId: 'merchant',
        branchId: 'branch',
        openingCash: const Money(0),
      ),
      throwsStateError,
    );
    expect(await db.select(db.expenses).get(), isEmpty);
    expect(await db.select(db.moneyAccountMovements).get(), isEmpty);
  });

  test(
    'cashier cannot post a discount above policy without approval',
    () async {
      await enter(await createStaff(UserRole.cashier));
      await expectLater(post(discount: 180), throwsStateError);
      expect(await db.select(db.sales).get(), isEmpty);
      expect(await db.select(db.partyTransactions).get(), isEmpty);
      expect(await db.select(db.syncOutbox).get(), isEmpty);
    },
  );

  test(
    'approval binds the exact sale, actor, payload and a single posting',
    () async {
      final cashier = await createStaff(UserRole.cashier);
      final manager = await createStaff(UserRole.manager, pin: '9062');
      await enter(cashier);
      final review = await reviewFor();
      expect(review.requiredRole, UserRole.manager);
      final id = await approve(review);
      expect(getIt<StaffAuthService>().activeSession?.userId, cashier);

      await expectLater(
        post(discount: 180, notes: 'changed', approvalId: id),
        throwsStateError,
      );
      await expectLater(post(discount: 181, approvalId: id), throwsStateError);
      await expectLater(
        post(discount: 180, id: 'different-sale', approvalId: id),
        throwsStateError,
      );
      expect(await db.select(db.sales).get(), isEmpty);
      expect(
        (await db.select(db.postingApprovals).getSingle()).consumedAtMillis,
        isNull,
      );

      expect(await post(discount: 180, approvalId: id), 'sale');
      expect(await post(discount: 180, approvalId: id), 'sale');
      expect(await db.select(db.sales).get(), hasLength(1));
      expect(await db.select(db.syncOutbox).get(), hasLength(1));
      final grant = await db.select(db.postingApprovals).getSingle();
      expect(grant.consumedTransactionId, 'sale');
      expect(grant.approverId, manager);
      expect((await db.select(db.approvalRequests).getSingle()).id, id);
    },
  );

  test('an approval binds the explicit tax rate even when both rates round to zero', () async {
    await createStaff(UserRole.manager, pin: '9062');
    await enter(await createStaff(UserRole.cashier));
    const reviewed = InvoiceTaxRule(
      mode: InvoiceTaxMode.exclusive,
      rateBasisPoints: 1,
    );
    const changed = InvoiceTaxRule(
      mode: InvoiceTaxMode.exclusive,
      rateBasisPoints: 2,
    );
    final approval = await approve(await reviewFor(taxRule: reviewed));
    await expectLater(
      post(discount: 180, taxRule: changed, approvalId: approval),
      throwsStateError,
    );
    expect(await db.select(db.sales).get(), isEmpty);
    expect(
      await post(discount: 180, taxRule: reviewed, approvalId: approval),
      'sale',
    );
    expect(
      await post(discount: 180, taxRule: reviewed, approvalId: approval),
      'sale',
    );
    final line = await db.select(db.saleItems).getSingle();
    expect(line.taxRateBasisPoints, 1);
    expect(line.lineTaxAmount, 0);
  });

  test('lowering a catalog price cannot bypass the discount cap', () async {
    await enter(await createStaff(UserRole.cashier));
    expect(
      (await reviewFor(discount: 0, priceCut: 220)).requiredRole,
      UserRole.owner,
    );
    expect(await db.select(db.sales).get(), isEmpty);
  });

  test(
    'switching back to the same cashier invalidates an unused approval',
    () async {
      await createStaff(UserRole.manager, pin: '9062');
      final cashier = await createStaff(UserRole.cashier);
      await enter(cashier);
      final id = await approve(await reviewFor());
      final session = getIt<StaffAuthService>().activeSession!.id;

      getIt<StaffAuthService>().lockSession();
      await enter(cashier);
      expect(getIt<StaffAuthService>().activeSession!.id, isNot(session));
      await expectLater(post(discount: 180, approvalId: id), throwsStateError);
      expect(await db.select(db.sales).get(), isEmpty);
      expect(
        (await db.select(db.postingApprovals).getSingle()).consumedAtMillis,
        isNull,
      );
    },
  );

  const saleTarget = InvoiceRevisionTarget(
    kind: InvoiceKind.sale,
    invoiceId: 'sale',
    merchantId: 'merchant',
    branchId: 'branch',
  );
  const firstCorrection = InvoiceNoteCorrection(
    id: 'revision-1',
    target: saleTarget,
    previousRevisionId: null,
    notes: 'Corrected note',
    reason: 'Confirmed with customer',
  );
  const secondCorrection = InvoiceNoteCorrection(
    id: 'revision-2',
    target: saleTarget,
    previousRevisionId: 'revision-1',
    notes: null,
    reason: 'Note no longer applies',
  );

  test(
    'sale note revisions retain the posted sale, payments and allocations',
    () async {
      await seedExpenseAccount('bank');
      final manager = await createStaff(UserRole.manager);
      await enter(manager);
      await post(notes: 'Original note', paid: 500);
      await getIt<PartyRepository>().recordPartyTransaction(
        PartyTransaction(
          id: 'collection',
          merchantId: 'merchant',
          branchId: 'branch',
          partyId: 'customer',
          partyType: PartyType.customer,
          transactionType: PartyTransactionType.paymentCollection,
          amount: const Money(500),
          direction: TransactionDirection.credit,
          moneyAccountId: 'bank',
        ),
        allocations: const [
          PaymentAllocationRequest(invoiceId: 'sale', amount: Money(500)),
        ],
      );
      final sale = await db.select(db.sales).getSingle();
      final line = await db.select(db.saleItems).getSingle();
      final payment = await db.select(db.payments).getSingle();
      final allocation = await db.select(db.paymentAllocations).getSingle();
      final movements = await db.select(db.moneyAccountMovements).get();
      final transactions = await db.select(db.partyTransactions).get();
      final account = await db.select(db.moneyAccounts).getSingle();

      final repository = getIt<InvoiceRevisionRepository>();
      final created = await repository.correctNotes(firstCorrection);
      final retry = await repository.correctNotes(firstCorrection);
      expect(created.notesBefore, 'Original note');
      expect(created.actorId, manager);
      expect(retry.id, created.id);
      expect(retry.createdAt, created.createdAt);
      await expectLater(
        repository.correctNotes(
          const InvoiceNoteCorrection(
            id: 'revision-1',
            target: saleTarget,
            previousRevisionId: null,
            notes: 'Different payload',
            reason: 'Other reason',
          ),
        ),
        throwsStateError,
      );
      await expectLater(
        repository.correctNotes(
          const InvoiceNoteCorrection(
            id: 'stale',
            target: saleTarget,
            previousRevisionId: null,
            notes: 'Stale edit',
            reason: 'Late submission',
          ),
        ),
        throwsStateError,
      );
      final removed = await repository.correctNotes(secondCorrection);
      expect(removed.notesBefore, 'Corrected note');
      expect(removed.notesAfter, isNull);
      final history = await repository.history(saleTarget);
      expect(history.map((row) => row.revisionNumber), [2, 1]);
      expect(history.first.previousRevisionId, created.id);

      expect(await db.select(db.sales).getSingle(), sale);
      expect(await db.select(db.saleItems).getSingle(), line);
      expect(await db.select(db.payments).getSingle(), payment);
      expect(await db.select(db.paymentAllocations).getSingle(), allocation);
      expect(await db.select(db.moneyAccountMovements).get(), movements);
      expect(await db.select(db.partyTransactions).get(), transactions);
      expect(await db.select(db.moneyAccounts).getSingle(), account);
      expect(await db.select(db.stockMovements).get(), isEmpty);
      final revisions = await db.select(db.invoiceRevisions).get();
      final original = revisions.singleWhere((row) => row.revisionNumber == 1);
      final snapshot =
          jsonDecode(original.beforeSnapshot) as Map<String, dynamic>;
      expect(snapshot['invoice']['totalAmount'], sale.totalAmount);
      expect(snapshot['lines'].single['id'], line.id);
      final receipts = await (db.select(
        db.postingReceipts,
      )..where((row) => row.action.equals(invoiceNotesCorrectionAction))).get();
      expect(receipts, hasLength(2));
      final events = await (db.select(
        db.syncOutbox,
      )..where((row) => row.id.isIn(receipts.map((row) => row.eventId)))).get();
      expect(events, hasLength(2));
    },
  );

  test(
    'sale price correction reduces verified debt and keeps settled payments',
    () async {
      await seedExpenseAccount('bank');
      await enter(await createStaff(UserRole.owner));
      await post(
        paid: 500,
        tax: 200,
        taxRule: const InvoiceTaxRule(
          mode: InvoiceTaxMode.exclusive,
          rateBasisPoints: 1000,
        ),
      );
      await getIt<PartyRepository>().recordPartyTransaction(
        PartyTransaction(
          id: 'later-payment',
          merchantId: 'merchant',
          branchId: 'branch',
          partyType: PartyType.customer,
          partyId: 'customer',
          transactionType: PartyTransactionType.paymentCollection,
          amount: const Money(500),
          direction: TransactionDirection.credit,
          moneyAccountId: 'bank',
        ),
        allocations: const [
          PaymentAllocationRequest(invoiceId: 'sale', amount: Money(500)),
        ],
      );
      final rawSale = await db.select(db.sales).getSingle();
      final rawLine = await db.select(db.saleItems).getSingle();
      final payments = await db.select(db.payments).get();
      final allocations = await db.select(db.paymentAllocations).get();
      final ledger = await db.select(db.moneyAccountMovements).get();
      final revisions = getIt<InvoiceRevisionRepository>();
      final quote = await revisions.previewSalePriceCorrection(
        target: saleTarget,
        itemId: 'line-sale',
        unitPrice: const Money(1500),
      );
      expect(quote.netCredit, const Money(500));
      expect(quote.taxCredit, const Money(50));
      expect(quote.remainingAfter, const Money(650));
      final command = SalePriceCorrection(
        id: 'price-credit',
        target: saleTarget,
        itemId: 'line-sale',
        unitPrice: quote.newUnitPrice,
        previousRevisionId: quote.previousRevisionId,
        previewId: quote.previewId,
        reason: 'Correct the quoted unit price',
      );
      expect((await revisions.correctSalePrice(command)).id, command.id);
      expect((await revisions.correctSalePrice(command)).id, command.id);
      expect(await db.select(db.sales).getSingle(), rawSale);
      expect(await db.select(db.saleItems).getSingle(), rawLine);
      expect(await db.select(db.payments).get(), payments);
      expect(await db.select(db.paymentAllocations).get(), allocations);
      expect(await db.select(db.moneyAccountMovements).get(), ledger);
      expect((await db.select(db.customers).getSingle()).currentBalance, 650);
      final projected = (await getIt<SaleRepository>().getSaleById('sale'))!;
      expect(projected.totalAmount, const Money(1650));
      expect(projected.taxAmount, const Money(150));
      expect(projected.paidAmount, const Money(1000));
      expect(projected.remainingAmount, const Money(650));
      final pricing = await getIt<ReturnRepository>().loadSourcePricing(
        merchantId: 'merchant',
        branchId: 'branch',
        invoiceId: 'sale',
        type: ReturnType.saleReturn,
      );
      expect(pricing['line-sale']!.quote(const Quantity(1)), (
        subtotal: const Money(1500),
        taxAmount: const Money(150),
      ));
      await expectLater(
        revisions.previewSalePriceCorrection(
          target: saleTarget,
          itemId: 'line-sale',
          unitPrice: const Money(0),
        ),
        throwsStateError,
      );
      await revisions.correctNotes(
        const InvoiceNoteCorrection(
          id: 'note-after-credit',
          target: saleTarget,
          previousRevisionId: 'price-credit',
          notes: 'Verified with the customer',
          reason: 'Record the conversation',
        ),
      );
      final credit = await (db.select(
        db.invoiceRevisions,
      )..where((row) => row.id.equals(command.id))).getSingle();
      final day = DateTime(
        credit.createdAt.year,
        credit.createdAt.month,
        credit.createdAt.day,
      );
      final closing = await getIt<ReportRepository>().getDailyClosingSummary(
        merchantId: 'merchant',
        branchId: 'branch',
        date: day,
      );
      expect(closing.salePriceCredits, const Money(550));
      final originalDay = DateTime(
        rawSale.createdAt.year,
        rawSale.createdAt.month,
        rawSale.createdAt.day,
      );
      final firstDay = originalDay.isBefore(day) ? originalDay : day;
      final lastDay = originalDay.isAfter(day) ? originalDay : day;
      final report = await getIt<ReportRepository>().getSalesReport(
        merchantId: 'merchant',
        branchId: 'branch',
        startDate: firstDay,
        endDate: DateTime(lastDay.year, lastDay.month, lastDay.day + 1),
      );
      expect(report.netSales, const Money(1500));
      expect(report.netTax, const Money(150));
      expect(report.averageInvoiceValue, const Money(2200));
      expect(report.salesByStaff.single.totalRevenue, const Money(1500));
      expect(report.topProducts.single.totalRevenue, const Money(1500));
      expect(report.salesByCategory.single.totalRevenue, const Money(1500));
      final backup = await BackupSerializer(db)
          .serialize(merchantId: 'merchant');
      await getIt<BackupDeserializer>().restore(backup);
      expect(
        (await getIt<SaleRepository>().getSaleById('sale'))!.remainingAmount,
        const Money(650),
      );
      expect((await revisions.history(saleTarget)).map((row) => row.id), [
        'note-after-credit',
        command.id,
      ]);
      final damaged = {
        ...backup.data,
        'partyTransactions': [
          for (final row in backup.data['partyTransactions']!)
            if (row['id'] == 'invoice-revision/${command.id}')
              {...row, 'amount': 549}
            else
              row,
        ],
      };
      final tampered = BackupPackage.fromJson({
        'manifest': {
          ...backup.manifest.toJson(),
          'checksum': BackupPackage.computeChecksum(damaged),
        },
        'data': damaged,
      });
      await expectLater(
        getIt<BackupDeserializer>().restore(tampered),
        throwsStateError,
      );
      expect(
        (await getIt<SaleRepository>().getSaleById('sale'))!.remainingAmount,
        const Money(650),
      );
    },
  );

  test('a scheduled sale credit reduces the latest unpaid installments without rewriting payments', () async {
    await seedExpenseAccount('bank');
    await enter(await createStaff(UserRole.owner));
    await post(
      paid: 500,
      tax: 200,
      taxRule: const InvoiceTaxRule(
        mode: InvoiceTaxMode.exclusive,
        rateBasisPoints: 1000,
      ),
    );
    final parties = getIt<PartyRepository>();
    const branch = 'branch';
    const merchant = 'merchant';
    final firstDue = DateTime(2026, 12, 1);
    final lastDue = DateTime(2026, 12, 15);
    await parties.createPaymentSchedule(
      merchantId: merchant,
      branchId: branch,
      partyType: PartyType.customer,
      partyId: 'customer',
      invoiceId: 'sale',
      installments: [
        PaymentInstallmentDraft(dueDate: firstDue, amount: const Money(800)),
        PaymentInstallmentDraft(dueDate: lastDue, amount: const Money(900)),
      ],
    );
    final targets = await parties.getPaymentTargets(
      merchantId: merchant,
      branchId: branch,
      partyType: PartyType.customer,
      partyId: 'customer',
    );
    await parties.recordPartyTransaction(
      PartyTransaction(
        id: 'later-installment',
        merchantId: merchant,
        branchId: branch,
        partyType: PartyType.customer,
        partyId: 'customer',
        transactionType: PartyTransactionType.paymentCollection,
        amount: const Money(500),
        direction: TransactionDirection.credit,
        moneyAccountId: 'bank',
      ),
      allocations: [
        PaymentAllocationRequest(
          invoiceId: 'sale',
          installmentId: targets.last.installmentId,
          amount: const Money(500),
        ),
      ],
    );
    final schedule = await db.select(db.paymentSchedules).getSingle();
    final items = await db.select(db.paymentScheduleItems).get();
    final allocation = await db.select(db.paymentAllocations).getSingle();
    final cash = await db.select(db.moneyAccountMovements).get();
    final revisions = getIt<InvoiceRevisionRepository>();
    final quote = await revisions.previewSalePriceCorrection(
      target: saleTarget,
      itemId: 'line-sale',
      unitPrice: const Money(1500),
    );
    expect(quote.remainingAfter, const Money(650));
    await expectLater(
      revisions.previewSalePriceCorrection(
        target: saleTarget,
        itemId: 'line-sale',
        unitPrice: Money.zero(),
      ),
      throwsStateError,
    );
    expect(
      quote.installmentAdjustments.map(
        (change) => (
          change.installmentId,
          change.dueDate,
          change.previousOutstanding,
          change.remainingAfter,
        ),
      ),
      [
        (
          targets.first.installmentId,
          firstDue,
          const Money(800),
          const Money(650),
        ),
        (targets.last.installmentId, lastDue, const Money(400), Money.zero()),
      ],
    );
    final command = InvoicePriceCorrection(
      id: 'scheduled-sale-credit',
      target: saleTarget,
      itemId: 'line-sale',
      unitPrice: quote.newUnitPrice,
      previousRevisionId: quote.previousRevisionId,
      previewId: quote.previewId,
      reason: 'Correct the price on a scheduled invoice',
    );
    await revisions.correctSalePrice(command);
    await revisions.correctSalePrice(command);
    final next = (await parties.getPaymentTargets(
      merchantId: merchant,
      branchId: branch,
      partyType: PartyType.customer,
      partyId: 'customer',
    )).single;
    expect(next.installmentId, targets.first.installmentId);
    expect(next.dueDate, firstDue);
    expect(next.outstanding, const Money(650));
    expect(await db.select(db.paymentSchedules).getSingle(), schedule);
    expect(await db.select(db.paymentScheduleItems).get(), items);
    expect(await db.select(db.paymentAllocations).getSingle(), allocation);
    expect(await db.select(db.moneyAccountMovements).get(), cash);
    final receipt = await (db.select(
      db.postingReceipts,
    )..where((row) => row.action.equals(salePriceCreditAction))).getSingle();
    final event = await (db.select(
      db.syncOutbox,
    )..where((row) => row.id.equals(receipt.eventId))).getSingle();
    final effects = (jsonDecode(event.payload) as Map)['effects'] as Map;
    expect(effects['installment_adjustments'], hasLength(2));

    final backup = await BackupSerializer(db).serialize(merchantId: merchant);
    await getIt<BackupDeserializer>().restore(backup);
    final restored = (await parties.getPaymentTargets(
      merchantId: merchant,
      branchId: branch,
      partyType: PartyType.customer,
      partyId: 'customer',
    )).single;
    expect(restored.installmentId, next.installmentId);
    expect(restored.dueDate, firstDue);
    expect(restored.outstanding, const Money(650));
    expect(await db.select(db.paymentAllocations).getSingle(), allocation);
  });

  test('bank refund on a scheduled sale closes the due installments and releases only paid excess', () async {
    await seedExpenseAccount('bank');
    await enter(await createStaff(UserRole.owner));
    await post(
      paid: 500,
      tax: 200,
      taxRule: const InvoiceTaxRule(
        mode: InvoiceTaxMode.exclusive,
        rateBasisPoints: 1000,
      ),
    );
    final parties = getIt<PartyRepository>();
    const merchant = 'merchant';
    const branch = 'branch';
    const party = 'customer';
    await parties.createPaymentSchedule(
      merchantId: merchant,
      branchId: branch,
      partyType: PartyType.customer,
      partyId: party,
      invoiceId: 'sale',
      installments: [
        PaymentInstallmentDraft(
          dueDate: DateTime(2026, 12, 1),
          amount: const Money(800),
        ),
        PaymentInstallmentDraft(
          dueDate: DateTime(2026, 12, 15),
          amount: const Money(900),
        ),
      ],
    );
    Future<List<PaymentTarget>> targets() => parties.getPaymentTargets(
      merchantId: merchant,
      branchId: branch,
      partyType: PartyType.customer,
      partyId: party,
    );
    final installments = await targets();
    for (final (index, amount) in [800, 700].indexed) {
      await parties.recordPartyTransaction(
        PartyTransaction(
          id: 'scheduled-voucher-$index',
          merchantId: merchant,
          branchId: branch,
          partyType: PartyType.customer,
          partyId: party,
          transactionType: PartyTransactionType.paymentCollection,
          amount: Money(amount),
          direction: TransactionDirection.credit,
          moneyAccountId: 'bank',
          createdAt: DateTime(2026, 11, 21, 9 + index),
        ),
        allocations: [
          PaymentAllocationRequest(
            invoiceId: 'sale',
            installmentId: installments[index].installmentId,
            amount: Money(amount),
          ),
        ],
      );
    }
    final originalPayments = await db.select(db.payments).get();
    final originalSchedule = await db.select(db.paymentScheduleItems).get();
    final originalAllocations = await db.select(db.paymentAllocations).get();
    final revisions = getIt<InvoiceRevisionRepository>();
    final quote = await revisions.previewSalePriceCorrection(
      target: saleTarget,
      itemId: 'line-sale',
      unitPrice: const Money(1500),
      refundAccountId: 'bank',
    );
    expect(quote.creditAmount, const Money(550));
    expect(quote.refundAmount, const Money(350));
    expect(quote.remainingAfter, Money.zero());
    expect(
      quote.installmentAdjustments.single.installmentId,
      installments.last.installmentId,
    );
    expect(
      quote.installmentAdjustments.single.previousOutstanding,
      const Money(200),
    );
    expect(quote.installmentAdjustments.single.remainingAfter, Money.zero());
    final command = InvoicePriceCorrection(
      id: 'scheduled-bank-refund',
      target: saleTarget,
      itemId: 'line-sale',
      unitPrice: quote.newUnitPrice,
      previousRevisionId: quote.previousRevisionId,
      previewId: quote.previewId,
      reason: 'Return the excess from the last installment',
      refundAccountId: 'bank',
    );
    await revisions.correctSalePrice(command);
    await revisions.correctSalePrice(command);
    expect(await targets(), isEmpty);
    expect(await db.select(db.payments).get(), originalPayments);
    expect(await db.select(db.paymentScheduleItems).get(), originalSchedule);
    expect(
      await db.select(db.paymentAllocations).get(),
      containsAll(originalAllocations),
    );
    final refund = await (db.select(
      db.moneyAccountMovements,
    )..where((row) => row.kind.equals('customer_refund'))).getSingle();
    expect(refund.signedAmount, -350);
    expect((await db.select(db.customers).getSingle()).currentBalance, 0);
    final firstVoucher = (await parties.getPaymentAllocationSummary(
      'scheduled-voucher-0',
      merchantId: merchant,
      branchId: branch,
    ))!;
    final lastVoucher = (await parties.getPaymentAllocationSummary(
      'scheduled-voucher-1',
      merchantId: merchant,
      branchId: branch,
    ))!;
    expect(firstVoucher.allocated, const Money(800));
    expect(lastVoucher.allocated, const Money(350));
    expect(lastVoucher.refunded, const Money(350));
    expect(lastVoucher.unallocated, Money.zero());
    final backup = await BackupSerializer(db).serialize(merchantId: merchant);
    final restore = getIt<BackupDeserializer>().restore;
    await restore(backup);
    expect(await targets(), isEmpty);
    final restored = (await parties.getPaymentAllocationSummary(
      'scheduled-voucher-1',
      merchantId: merchant,
      branchId: branch,
    ))!;
    expect(restored.refunded, const Money(350));
    expect(restored.unallocated, Money.zero());

    final olderFormat = BackupPackage.fromJson({
      'manifest': {...backup.manifest.toJson(), 'schemaVersion': 23},
      'data': backup.data,
    });
    await expectLater(restore(olderFormat), throwsStateError);
    final backedUpAllocations = backup.data['paymentAllocations']!;
    final kept = backedUpAllocations.singleWhere(
      (row) =>
          !originalAllocations.any((original) => original.id == row['id']) &&
          (row['signedAmount'] as int) > 0,
    );
    BackupPackage withAllocations(List<Map<String, dynamic>> rows) {
      final data = {...backup.data, 'paymentAllocations': rows};
      return BackupPackage.fromJson({
        'manifest': {
          ...backup.manifest.toJson(),
          'checksum': BackupPackage.computeChecksum(data),
        },
        'data': data,
      });
    }

    await expectLater(
      restore(
        withAllocations([
          for (final row in backedUpAllocations)
            if (row['id'] == kept['id'])
              {...row, 'installmentId': installments.first.installmentId}
            else
              row,
        ]),
      ),
      throwsStateError,
    );
    final extraAssignment = {
      ...kept,
      'id': 'extra-voucher-allocation',
      'signedAmount': 100,
    };
    await expectLater(
      restore(withAllocations([...backedUpAllocations, extraAssignment])),
      throwsStateError,
    );
    expect(await targets(), isEmpty);
  });

  test('a fully settled purchase schedule can carry the price difference to the supplier account', () async {
    await enter(await createStaff(UserRole.owner));
    await receiveTaxedPurchase();
    final parties = getIt<PartyRepository>();
    const merchant = 'merchant';
    const branch = 'branch';
    const supplier = 'supplier';
    await parties.createPaymentSchedule(
      merchantId: merchant,
      branchId: branch,
      partyType: PartyType.supplier,
      partyId: supplier,
      invoiceId: 'purchase',
      installments: [
        PaymentInstallmentDraft(
          dueDate: DateTime(2026, 12, 4),
          amount: const Money(850),
        ),
        PaymentInstallmentDraft(
          dueDate: DateTime(2026, 12, 17),
          amount: const Money(850),
        ),
      ],
    );
    Future<List<PaymentTarget>> targets() => parties.getPaymentTargets(
      merchantId: merchant,
      branchId: branch,
      partyType: PartyType.supplier,
      partyId: supplier,
    );
    final installments = await targets();
    await parties.recordPartyTransaction(
      PartyTransaction(
        id: 'settled-purchase-schedule',
        merchantId: merchant,
        branchId: branch,
        partyType: PartyType.supplier,
        partyId: supplier,
        transactionType: PartyTransactionType.paymentSettlement,
        amount: const Money(1700),
        direction: TransactionDirection.debit,
        moneyAccountId: 'bank',
      ),
      allocations: [
        for (final item in installments)
          PaymentAllocationRequest(
            invoiceId: 'purchase',
            installmentId: item.installmentId,
            amount: item.outstanding,
          ),
      ],
    );
    expect(await targets(), isEmpty);
    final revisions = getIt<InvoiceRevisionRepository>();
    final quote = await revisions.previewPurchasePriceCorrection(
      target: purchaseTarget,
      itemId: 'purchase-line',
      unitPrice: const Money(750),
      creditSupplierBalance: true,
    );
    expect(quote.creditAmount, const Money(550));
    expect(quote.supplierBalanceCredit, const Money(550));
    expect(quote.installmentAdjustments, isEmpty);
    final command = InvoicePriceCorrection(
      id: 'paid-purchase-schedule-credit',
      target: purchaseTarget,
      itemId: 'purchase-line',
      unitPrice: quote.newUnitPrice,
      previousRevisionId: quote.previousRevisionId,
      previewId: quote.previewId,
      reason: 'Credit the fully settled purchase schedule',
      creditSupplierBalance: true,
    );
    final originalSchedule = await db.select(db.paymentScheduleItems).get();
    final originalAllocations = await db.select(db.paymentAllocations).get();
    final money = await db.select(db.moneyAccountMovements).get();
    await revisions.correctPurchasePrice(command);
    await revisions.correctPurchasePrice(command);
    expect(await targets(), isEmpty);
    expect(await db.select(db.paymentScheduleItems).get(), originalSchedule);
    expect(
      await db.select(db.paymentAllocations).get(),
      containsAll(originalAllocations),
    );
    expect(await db.select(db.moneyAccountMovements).get(), money);
    expect((await db.select(db.suppliers).getSingle()).currentBalance, -550);
    expect(
      (await db.select(db.stockLevels).getSingle()).inventoryValue,
      BigInt.from(150000),
    );
    final voucher = (await parties.getPaymentAllocationSummary(
      'settled-purchase-schedule',
      merchantId: merchant,
      branchId: branch,
    ))!;
    expect(voucher.allocated, const Money(1150));
    expect(voucher.refunded, Money.zero());
    expect(voucher.unallocated, const Money(550));
  });

  test('a supplier cheque reversal restores scheduled debt after a price credit and backup', () async {
    await enter(await createStaff(UserRole.owner));
    await receiveTaxedPurchase();
    final parties = getIt<PartyRepository>();
    final revisions = getIt<InvoiceRevisionRepository>();
    const merchant = 'merchant';
    const branch = 'branch';
    const supplier = 'supplier';
    const chequeId = 'purchase-cheque-before-schedule';
    final dueDate = DateTime(2026, 12, 4);
    Future<List<PaymentTarget>> targets() => parties.getPaymentTargets(
      merchantId: merchant,
      branchId: branch,
      partyType: PartyType.supplier,
      partyId: supplier,
    );

    await parties.registerCheque(
      PartyTransaction(
        id: chequeId,
        merchantId: merchant,
        branchId: branch,
        partyType: PartyType.supplier,
        partyId: supplier,
        transactionType: PartyTransactionType.paymentSettlement,
        amount: const Money(1500),
        direction: TransactionDirection.debit,
        moneyAccountId: 'bank',
        referenceId: 'PUR-101',
      ),
    );
    await parties.clearCheque(
      merchantId: merchant,
      branchId: branch,
      chequeId: chequeId,
    );
    await parties.createPaymentSchedule(
      merchantId: merchant,
      branchId: branch,
      partyType: PartyType.supplier,
      partyId: supplier,
      invoiceId: 'purchase',
      installments: [
        PaymentInstallmentDraft(dueDate: dueDate, amount: const Money(200)),
      ],
    );
    final originalInstallment = await db
        .select(db.paymentScheduleItems)
        .getSingle();
    final firstCredit = await revisions.previewPurchasePriceCorrection(
      target: purchaseTarget,
      itemId: 'purchase-line',
      unitPrice: const Money(750),
      creditSupplierBalance: true,
    );
    expect(firstCredit.supplierBalanceCredit, const Money(350));
    await revisions.correctPurchasePrice(
      InvoicePriceCorrection(
        id: 'price-credit-before-cheque-reversal',
        target: purchaseTarget,
        itemId: 'purchase-line',
        unitPrice: firstCredit.newUnitPrice,
        previousRevisionId: firstCredit.previousRevisionId,
        previewId: firstCredit.previewId,
        reason: 'Correct the purchase price before reversing the cheque',
        creditSupplierBalance: true,
      ),
    );
    expect(await targets(), isEmpty);

    await parties.reverseCheque(
      merchantId: merchant,
      branchId: branch,
      chequeId: chequeId,
    );
    final reopened = await targets();
    expect(
      reopened.singleWhere((item) => item.isReopenedBalance).outstanding,
      const Money(950),
    );
    expect(
      reopened.singleWhere((item) => !item.isReopenedBalance).outstanding,
      const Money(200),
    );
    final secondCredit = await revisions.previewPurchasePriceCorrection(
      target: purchaseTarget,
      itemId: 'purchase-line',
      unitPrice: const Money(700),
    );
    expect(secondCredit.remainingAfter, const Money(1040));
    expect(secondCredit.installmentAdjustments, isEmpty);
    await revisions.correctPurchasePrice(
      InvoicePriceCorrection(
        id: 'price-credit-after-cheque-reversal',
        target: purchaseTarget,
        itemId: 'purchase-line',
        unitPrice: secondCredit.newUnitPrice,
        previousRevisionId: secondCredit.previousRevisionId,
        previewId: secondCredit.previewId,
        reason: 'Correct the reopened purchase balance',
      ),
    );

    final backup = await BackupSerializer(db).serialize(merchantId: merchant);
    await getIt<BackupDeserializer>().restore(backup);
    final restored = await targets();
    expect(
      restored.singleWhere((item) => item.isReopenedBalance).outstanding,
      const Money(840),
    );
    expect(
      restored.singleWhere((item) => !item.isReopenedBalance).dueDate,
      dueDate,
    );
    expect(
      await db.select(db.paymentScheduleItems).getSingle(),
      originalInstallment,
    );
  });

  test('purchase installment credit verifies the schedule and binds owner approval to its dates', () async {
    await createStaff(UserRole.owner, pin: '9062');
    await enter(await createStaff(UserRole.manager));
    await receiveTaxedPurchase();
    final parties = getIt<PartyRepository>();
    final firstDue = DateTime(2026, 12, 4);
    final lastDue = DateTime(2026, 12, 17);
    await parties.createPaymentSchedule(
      merchantId: 'merchant',
      branchId: 'branch',
      partyType: PartyType.supplier,
      partyId: 'supplier',
      invoiceId: 'purchase',
      installments: [
        PaymentInstallmentDraft(dueDate: firstDue, amount: const Money(850)),
        PaymentInstallmentDraft(dueDate: lastDue, amount: const Money(850)),
      ],
    );
    final items = await (db.select(
      db.paymentScheduleItems,
    )..orderBy([(row) => OrderingTerm.asc(row.dueDate)])).get();
    final revisions = getIt<InvoiceRevisionRepository>();
    Future<InvoicePriceCorrectionQuote> preview() =>
        revisions.previewPurchasePriceCorrection(
          target: purchaseTarget,
          itemId: 'purchase-line',
          unitPrice: const Money(750),
        );
    await (db.update(db.paymentScheduleItems)
          ..where((row) => row.id.equals(items.last.id)))
        .write(const PaymentScheduleItemsCompanion(amount: Value(700)));
    await expectLater(preview(), throwsStateError);
    await (db.update(db.paymentScheduleItems)
          ..where((row) => row.id.equals(items.last.id)))
        .write(const PaymentScheduleItemsCompanion(amount: Value(850)));

    InvoicePriceCorrection command(
      String id,
      InvoicePriceCorrectionQuote quote,
    ) => InvoicePriceCorrection(
      id: id,
      target: purchaseTarget,
      itemId: 'purchase-line',
      unitPrice: quote.newUnitPrice,
      previousRevisionId: quote.previousRevisionId,
      previewId: quote.previewId,
      reason: 'Apply the supplier credit to remaining installments',
    );
    final first = await preview();
    expect(first.installmentAdjustments.single.dueDate, lastDue);
    expect(
      first.installmentAdjustments.single.remainingAfter,
      const Money(300),
    );
    final stale = command('stale-installment-credit', first);
    final review = await _postingReview(() async {
      await revisions.correctPurchasePrice(stale);
    });
    final approvalId = await approve(review);
    final newDue = DateTime(2026, 12, 24);
    await (db.update(db.paymentScheduleItems)
          ..where((row) => row.id.equals(items.last.id)))
        .write(PaymentScheduleItemsCompanion(dueDate: Value(newDue)));
    await expectLater(
      revisions.correctPurchasePrice(stale, approvalId: approvalId),
      throwsStateError,
    );
    expect(
      (await db.select(db.postingApprovals).getSingle()).consumedAtMillis,
      isNull,
    );
    expect(await revisions.history(purchaseTarget), isEmpty);

    final current = await preview();
    expect(current.installmentAdjustments.single.dueDate, newDue);
    final confirmed = command('approved-installment-credit', current);
    final currentReview = await _postingReview(() async {
      await revisions.correctPurchasePrice(confirmed);
    });
    final currentApproval = await approve(currentReview);
    await revisions.correctPurchasePrice(
      confirmed,
      approvalId: currentApproval,
    );
    final targets = await parties.getPaymentTargets(
      merchantId: 'merchant',
      branchId: 'branch',
      partyType: PartyType.supplier,
      partyId: 'supplier',
    );
    expect(targets.map((target) => (target.dueDate, target.outstanding)), [
      (firstDue, const Money(850)),
      (newDue, const Money(300)),
    ]);
    expect(
      (await db.select(db.stockLevels).getSingle()).inventoryValue,
      BigInt.from(150000),
    );
    expect((await db.select(db.suppliers).getSingle()).currentBalance, 1150);
  });

  testWidgets(
    'invoice preview shows the installment due date and reduced amount',
    (tester) async {
      final due = DateTime(2026, 12, 15);
      await tester.runAsync(() async {
        await enter(await createStaff(UserRole.owner));
        await post();
        await getIt<PartyRepository>().createPaymentSchedule(
          merchantId: 'merchant',
          branchId: 'branch',
          partyType: PartyType.customer,
          partyId: 'customer',
          invoiceId: 'sale',
          installments: [
            PaymentInstallmentDraft(
              dueDate: DateTime(2026, 12, 1),
              amount: const Money(1000),
            ),
            PaymentInstallmentDraft(dueDate: due, amount: const Money(1000)),
          ],
        );
      });
      await tester.pumpWidget(
        const MaterialApp(home: SaleDetailScreen(saleId: 'sale')),
      );
      await tester.pumpAndSettle();
      final correction = find.text('تخفيض سعر الوحدة');
      await tester.ensureVisible(correction);
      await tester.tap(correction);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'سعر الوحدة الجديد'),
        '١٥',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'سبب التخفيض (مطلوب)'),
        'تخفيض الأقساط',
      );
      final preview = find.text('معاينة التخفيض');
      await tester.ensureVisible(preview);
      await tester.tap(preview);
      await tester.pumpAndSettle();
      expect(find.text('الأقساط المتأثرة'), findsOneWidget);
      expect(find.text('استحقاق 2026/12/15'), findsOneWidget);
      expect(find.text('استحقاق 2026/12/01'), findsNothing);
      await tester.tap(find.text('تأكيد التخفيض'));
      await tester.pumpAndSettle();
      final sale = await tester.runAsync(
        () => getIt<SaleRepository>().getSaleById('sale'),
      );
      expect(sale?.remainingAmount, const Money(1500));
    },
  );

  test(
    'a verified sale paid at checkout can be credited once to a named customer',
    () async {
      await seedExpenseAccount('bank');
      await enter(await createStaff(UserRole.owner));
      await post(
        paid: 2200,
        tax: 200,
        taxRule: const InvoiceTaxRule(
          mode: InvoiceTaxMode.exclusive,
          rateBasisPoints: 1000,
        ),
      );
      final repository = getIt<InvoiceRevisionRepository>();
      Future<InvoicePriceCorrectionQuote> preview({
        bool creditCustomerBalance = false,
      }) => repository.previewSalePriceCorrection(
        target: saleTarget,
        itemId: 'line-sale',
        unitPrice: const Money(1500),
        creditCustomerBalance: creditCustomerBalance,
      );
      await expectLater(preview(), throwsStateError);
      final quote = await preview(creditCustomerBalance: true);
      expect(quote.creditAmount, const Money(550));
      expect(quote.customerBalanceCredit, const Money(550));
      expect(quote.remainingAfter, Money.zero());
      final correction = InvoicePriceCorrection(
        id: 'paid-sale-credit',
        target: saleTarget,
        itemId: 'line-sale',
        unitPrice: quote.newUnitPrice,
        previousRevisionId: quote.previousRevisionId,
        previewId: quote.previewId,
        reason: 'Correction after the customer paid',
        creditCustomerBalance: true,
      );
      final originalPayments = await db.select(db.payments).get();
      final originalMoney = await db.select(db.moneyAccountMovements).get();
      final originalSale = await db.select(db.sales).getSingle();
      await repository.correctSalePrice(correction);
      await repository.correctSalePrice(correction);
      expect(await db.select(db.sales).getSingle(), originalSale);
      expect(await db.select(db.payments).get(), originalPayments);
      expect(await db.select(db.moneyAccountMovements).get(), originalMoney);
      expect(await db.select(db.paymentAllocations).get(), isEmpty);
      expect((await db.select(db.customers).getSingle()).currentBalance, -550);
      expect(
        (await repository.history(saleTarget))
            .single
            .customerBalanceCreditMinor,
        550,
      );
      final sale = (await getIt<SaleRepository>().getSaleById('sale'))!;
      expect(sale.totalAmount, const Money(1650));
      expect(sale.paidAmount, const Money(2200));
      expect(sale.remainingAmount, Money.zero());
      expect(sale.customerBalanceCredit, const Money(550));
      final backup = await BackupSerializer(db)
          .serialize(merchantId: 'merchant');
      final restorer = getIt<BackupDeserializer>();
      await restorer.restore(backup);
      expect(
        (await repository.history(saleTarget))
            .single
            .customerBalanceCreditMinor,
        550,
      );
      final data = {
        ...backup.data,
        'invoiceRevisions': [
          for (final revision in backup.data['invoiceRevisions']!)
            if (revision['id'] == correction.id)
              {...revision, 'customerBalanceCreditAmount': 551}
            else
              revision,
        ],
      };
      final damaged = BackupPackage.fromJson({
        'manifest': {
          ...backup.manifest.toJson(),
          'checksum': BackupPackage.computeChecksum(data),
        },
        'data': data,
      });
      await expectLater(restorer.restore(damaged), throwsStateError);
      expect((await db.select(db.customers).getSingle()).currentBalance, -550);
    },
  );

  test('sale correction applies to debt first and releases only excess voucher allocations', () async {
    await seedExpenseAccount('bank');
    final owner = await createStaff(UserRole.owner, pin: '9062');
    await enter(await createStaff(UserRole.manager));
    await post(
      paid: 500,
      tax: 200,
      taxRule: const InvoiceTaxRule(
        mode: InvoiceTaxMode.exclusive,
        rateBasisPoints: 1000,
      ),
    );
    final parties = getIt<PartyRepository>();
    await parties.recordPartyTransaction(
      PartyTransaction(
        id: 'settling-voucher',
        merchantId: 'merchant',
        branchId: 'branch',
        partyType: PartyType.customer,
        partyId: 'customer',
        transactionType: PartyTransactionType.paymentCollection,
        amount: const Money(1500),
        direction: TransactionDirection.credit,
        moneyAccountId: 'bank',
      ),
      allocations: const [
        PaymentAllocationRequest(invoiceId: 'sale', amount: Money(1500)),
      ],
    );
    final original = await db.select(db.paymentAllocations).getSingle();
    final cash = await db.select(db.moneyAccountMovements).get();
    final revisions = getIt<InvoiceRevisionRepository>();
    final quote = await revisions.previewSalePriceCorrection(
      target: saleTarget,
      itemId: 'line-sale',
      unitPrice: const Money(1500),
      creditCustomerBalance: true,
    );
    expect(quote.creditAmount, const Money(550));
    expect(quote.customerBalanceCredit, const Money(350));
    expect(quote.remainingAfter, Money.zero());
    final command = InvoicePriceCorrection(
      id: 'release-excess',
      target: saleTarget,
      itemId: 'line-sale',
      unitPrice: quote.newUnitPrice,
      previousRevisionId: quote.previousRevisionId,
      previewId: quote.previewId,
      reason: 'Credit the customer for the price difference',
      creditCustomerBalance: true,
    );
    final review = await _postingReview(() async {
      await revisions.correctSalePrice(command);
    });
    expect(review.requiredRole, UserRole.owner);
    expect(
      review.request.returnTerms!.description,
      contains(const Money(350).formatArabic()),
    );
    final approval = await approve(review);
    await revisions.correctSalePrice(command, approvalId: approval);
    await revisions.correctSalePrice(command, approvalId: approval);
    final allocations = await db.select(db.paymentAllocations).get();
    expect(allocations, hasLength(3));
    expect(allocations, contains(original));
    expect(
      allocations
          .singleWhere((entry) => entry.reversesAllocationId == original.id)
          .signedAmount,
      -1500,
    );
    final summary = (await parties.getPaymentAllocationSummary(
      'settling-voucher',
      merchantId: 'merchant',
      branchId: 'branch',
    ))!;
    expect(summary.amount, const Money(1500));
    expect(summary.allocated, const Money(1150));
    expect(summary.unallocated, const Money(350));
    expect(await db.select(db.moneyAccountMovements).get(), cash);
    expect((await db.select(db.customers).getSingle()).currentBalance, -350);
    final receipt =
        await (db.select(db.postingReceipts)
              ..where((entry) => entry.action.equals(salePriceCreditAction)))
            .getSingle();
    final event = await (db.select(
      db.syncOutbox,
    )..where((entry) => entry.id.equals(receipt.eventId))).getSingle();
    final effects = (jsonDecode(event.payload) as Map)['effects'] as Map;
    expect(effects['payment_allocations'], hasLength(2));

    final backup = await BackupSerializer(db).serialize(merchantId: 'merchant');
    await enter(owner, pin: '9062');
    await getIt<BackupDeserializer>().restore(backup);
    final restored = (await parties.getPaymentAllocationSummary(
      'settling-voucher',
      merchantId: 'merchant',
      branchId: 'branch',
    ))!;
    expect(restored.allocated, const Money(1150));
    expect(restored.unallocated, const Money(350));
    expect(
      (await revisions.history(saleTarget)).single.customerBalanceCreditMinor,
      350,
    );
  });

  test('bank price refund pays only the verified excess and does not credit it to the customer', () async {
    await seedExpenseAccount('bank');
    await enter(await createStaff(UserRole.owner));
    await post(paid: 2000);
    final revisions = getIt<InvoiceRevisionRepository>();
    final quote = await revisions.previewSalePriceCorrection(
      target: saleTarget,
      itemId: 'line-sale',
      unitPrice: const Money(1500),
      refundAccountId: 'bank',
    );
    expect(quote.refundAmount, const Money(500));
    expect(quote.customerBalanceCredit, Money.zero());
    final originalPayment = await db.select(db.payments).getSingle();
    final correction = InvoicePriceCorrection(
      id: 'bank-price-refund',
      target: saleTarget,
      itemId: 'line-sale',
      unitPrice: quote.newUnitPrice,
      previousRevisionId: quote.previousRevisionId,
      previewId: quote.previewId,
      reason: 'Refund the price difference through the bank',
      refundAccountId: 'bank',
    );
    await revisions.correctSalePrice(correction);
    await revisions.correctSalePrice(correction);
    expect(await db.select(db.payments).getSingle(), originalPayment);
    expect((await db.select(db.customers).getSingle()).currentBalance, 0);
    expect(
      (await db.select(db.moneyAccounts).getSingle()).currentBalance,
      101500,
    );
    final payout = await (db.select(
      db.moneyAccountMovements,
    )..where((row) => row.kind.equals('customer_refund'))).getSingle();
    expect(payout.signedAmount, -500);
    expect(payout.shiftId, isNull);
    final report = await getIt<ReportRepository>().getDailyClosingSummary(
      merchantId: 'merchant',
      branchId: 'branch',
      date: payout.effectiveAt,
    );
    expect(report.salePriceCredits, const Money(500));
    expect(report.salePriceRefunds, const Money(500));
    expect(report.totalRefunds, Money.zero());
    final sale = (await getIt<SaleRepository>().getSaleById('sale'))!;
    expect(sale.totalAmount, const Money(1500));
    expect(sale.priceRefundAmount, const Money(500));
    expect(sale.remainingAmount, Money.zero());
    expect((await revisions.history(saleTarget)).single.refundAmountMinor, 500);
    final backup = await BackupSerializer(db).serialize(merchantId: 'merchant');
    final restore = getIt<BackupDeserializer>().restore;
    await restore(backup);
    final brokenData = {
      ...backup.data,
      'moneyAccountMovements': [
        for (final movement in backup.data['moneyAccountMovements']!)
          if (movement['id'] == payout.id)
            {...movement, 'signedAmount': -499}
          else
            movement,
      ],
    };
    final damaged = BackupPackage.fromJson({
      'manifest': {
        ...backup.manifest.toJson(),
        'checksum': BackupPackage.computeChecksum(brokenData),
      },
      'data': brokenData,
    });
    await expectLater(restore(damaged), throwsStateError);
    expect(
      (await db.select(db.moneyAccounts).getSingle()).currentBalance,
      101500,
    );
  });

  test('cash price refund applies to debt first and follows an approved drawer shift', () async {
    await seedExpenseAccount('bank');
    await seedExpenseAccount('drawer', type: 'cash');
    final owner = await createStaff(UserRole.owner, pin: '9062');
    await enter(await createStaff(UserRole.manager));
    await post(paid: 500);
    final parties = getIt<PartyRepository>();
    await parties.recordPartyTransaction(
      PartyTransaction(
        id: 'cash-refund-voucher',
        merchantId: 'merchant',
        branchId: 'branch',
        partyType: PartyType.customer,
        partyId: 'customer',
        transactionType: PartyTransactionType.paymentCollection,
        amount: const Money(1300),
        direction: TransactionDirection.credit,
        moneyAccountId: 'bank',
      ),
      allocations: const [
        PaymentAllocationRequest(invoiceId: 'sale', amount: Money(1300)),
      ],
    );
    final revisions = getIt<InvoiceRevisionRepository>();
    Future<InvoicePriceCorrectionQuote> preview() =>
        revisions.previewSalePriceCorrection(
          target: saleTarget,
          itemId: 'line-sale',
          unitPrice: const Money(1500),
          refundAccountId: 'drawer',
        );
    await expectLater(
      preview(),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          'reason',
          contains('وردية نقدية مفتوحة'),
        ),
      ),
    );
    final shifts = getIt<ShiftRepository>();
    final shift = await shifts.openShift(
      merchantId: 'merchant',
      branchId: 'branch',
      openingCash: const Money(1000),
    );
    final quote = await preview();
    expect(quote.creditAmount, const Money(500));
    expect(quote.refundAmount, const Money(300));
    final correction = InvoicePriceCorrection(
      id: 'cash-price-refund',
      target: saleTarget,
      itemId: 'line-sale',
      unitPrice: quote.newUnitPrice,
      previousRevisionId: quote.previousRevisionId,
      previewId: quote.previewId,
      reason: 'Refund the paid excess',
      refundAccountId: 'drawer',
    );
    final review = await _postingReview(() async {
      await revisions.correctSalePrice(correction);
    });
    expect(review.requiredRole, UserRole.owner);
    expect(review.request.returnTerms?.shiftId, shift.id);
    final approvalId = await approve(review);
    await expectLater(
      revisions.correctSalePrice(
        InvoicePriceCorrection(
          id: correction.id,
          target: saleTarget,
          itemId: correction.itemId,
          unitPrice: correction.unitPrice,
          previousRevisionId: correction.previousRevisionId,
          previewId: correction.previewId,
          reason: correction.reason,
          refundAccountId: 'bank',
        ),
        approvalId: approvalId,
      ),
      throwsStateError,
    );
    expect(
      (await db.select(db.postingApprovals).getSingle()).consumedAtMillis,
      isNull,
    );
    await revisions.correctSalePrice(correction, approvalId: approvalId);
    await revisions.correctSalePrice(correction, approvalId: approvalId);
    expect(
      (await shifts.calculateShiftSummary(shift.id)).cashRefunds,
      const Money(300),
    );
    expect((await db.select(db.customers).getSingle()).currentBalance, 0);
    final voucher = (await parties.getPaymentAllocationSummary(
      'cash-refund-voucher',
      merchantId: 'merchant',
      branchId: 'branch',
    ))!;
    expect(voucher.amount, const Money(1300));
    expect(voucher.allocated, const Money(1000));
    expect(voucher.refunded, const Money(300));
    expect(voucher.unallocated, Money.zero());
    final closing = await shifts.calculateShiftSummary(shift.id);
    await shifts.closeShift(
      shiftId: shift.id,
      actualCash: closing.expectedCash,
    );
    final backup = await BackupSerializer(db).serialize(merchantId: 'merchant');
    await enter(owner, pin: '9062');
    await getIt<BackupDeserializer>().restore(backup);
    final restored = (await parties.getPaymentAllocationSummary(
      'cash-refund-voucher',
      merchantId: 'merchant',
      branchId: 'branch',
    ))!;
    expect(restored.refunded, const Money(300));
    expect(restored.unallocated, Money.zero());
  });

  test('price correction keeps the excess on account when a cleared cheque can be reversed', () async {
    await seedExpenseAccount('bank');
    await enter(await createStaff(UserRole.owner));
    await post();
    final parties = getIt<PartyRepository>();
    await parties.registerCheque(
      PartyTransaction(
        id: 'reversible-payment',
        merchantId: 'merchant',
        branchId: 'branch',
        partyType: PartyType.customer,
        partyId: 'customer',
        transactionType: PartyTransactionType.paymentCollection,
        amount: const Money(1800),
        direction: TransactionDirection.credit,
        moneyAccountId: 'bank',
        referenceId: 'CHEQUE-42',
      ),
    );
    await parties.clearCheque(
      merchantId: 'merchant',
      branchId: 'branch',
      chequeId: 'reversible-payment',
    );
    final revisions = getIt<InvoiceRevisionRepository>();
    await expectLater(
      revisions.previewSalePriceCorrection(
        target: saleTarget,
        itemId: 'line-sale',
        unitPrice: const Money(1500),
        refundAccountId: 'bank',
      ),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          'reason',
          contains('دفعة مخصصة بشيك'),
        ),
      ),
    );
    final quote = await revisions.previewSalePriceCorrection(
      target: saleTarget,
      itemId: 'line-sale',
      unitPrice: const Money(1500),
      creditCustomerBalance: true,
    );
    expect(quote.customerBalanceCredit, const Money(300));
    expect(await db.select(db.invoiceRevisions).get(), isEmpty);
  });

  testWidgets(
    'owner chooses a bank account for the price refund from invoice details',
    (tester) async {
      await tester.runAsync(() async {
        await seedExpenseAccount('bank');
        await seedExpenseAccount('wallet', type: 'wallet');
        await enter(await createStaff(UserRole.owner));
        await post(paid: 2000);
      });
      await tester.pumpWidget(
        const MaterialApp(home: SaleDetailScreen(saleId: 'sale')),
      );
      await tester.pumpAndSettle();
      final action = find.text('تخفيض سعر الوحدة');
      await tester.ensureVisible(action);
      await tester.tap(action);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'سعر الوحدة الجديد'),
        '١٥',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'سبب التخفيض (مطلوب)'),
        'رد فرق السعر',
      );
      final toggle = find.text('استرداد الفرق من حساب نقدي أو بنكي');
      await tester.ensureVisible(toggle);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      final account = find.byType(DropdownButtonFormField<String>);
      await tester.ensureVisible(account);
      await tester.tap(account);
      await tester.pumpAndSettle();
      expect(find.textContaining('wallet'), findsNothing);
      await tester.tap(find.text('bank (حساب بنكي)').last);
      await tester.pumpAndSettle();
      final preview = find.text('معاينة التخفيض');
      await tester.ensureVisible(preview);
      await tester.tap(preview);
      await tester.pumpAndSettle();
      expect(find.text('المسترد من bank'), findsOneWidget);
      await tester.tap(find.text('تأكيد التخفيض'));
      await tester.pumpAndSettle();
      final updated = await tester.runAsync(
        () => getIt<SaleRepository>().getSaleById('sale'),
      );
      expect(updated?.priceRefundAmount, const Money(500));
    },
  );

  test(
    'a paid invoice header alone cannot justify customer balance credit',
    () async {
      await seedExpenseAccount('bank');
      await enter(await createStaff(UserRole.owner));
      await post(paid: 2000);
      await db.delete(db.payments).go();

      await expectLater(
        getIt<InvoiceRevisionRepository>().previewSalePriceCorrection(
          target: saleTarget,
          itemId: 'line-sale',
          unitPrice: const Money(1500),
          creditCustomerBalance: true,
        ),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'reason',
            contains('المدفوعات عند إصدار الفاتورة'),
          ),
        ),
      );
      expect(await db.select(db.invoiceRevisions).get(), isEmpty);
      expect((await db.select(db.customers).getSingle()).currentBalance, 0);
    },
  );

  testWidgets(
    'owner explicitly adds a fully paid sale reduction to the customer account',
    (tester) async {
      await tester.runAsync(() async {
        await seedExpenseAccount('bank');
        await enter(await createStaff(UserRole.owner));
        await post(paid: 2000);
      });
      await tester.pumpWidget(
        const MaterialApp(home: SaleDetailScreen(saleId: 'sale')),
      );
      await tester.pumpAndSettle();
      final action = find.text('تخفيض سعر الوحدة');
      await tester.ensureVisible(action);
      await tester.tap(action);
      await tester.pumpAndSettle();
      final settle = find.text('إضافة الفرق إلى حساب العميل');
      expect(
        tester
            .widget<CheckboxListTile>(
              find.widgetWithText(
                CheckboxListTile,
                'إضافة الفرق إلى حساب العميل',
              ),
            )
            .value,
        isFalse,
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'سعر الوحدة الجديد'),
        '١٥',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'سبب التخفيض (مطلوب)'),
        'خصم بعد الدفع',
      );
      await tester.ensureVisible(settle);
      await tester.tap(settle);
      final preview = find.text('معاينة التخفيض');
      await tester.ensureVisible(preview);
      await tester.tap(preview);
      await tester.pumpAndSettle();
      expect(find.text('المضاف إلى حساب العميل'), findsOneWidget);
      await tester.tap(find.text('تأكيد التخفيض'));
      await tester.pumpAndSettle();
      final updated = await tester.runAsync(
        () => getIt<SaleRepository>().getSaleById('sale'),
      );
      expect(updated?.customerBalanceCredit, const Money(500));
    },
  );

  test('manager credit requires owner approval for the current outstanding balance', () async {
    await seedExpenseAccount('bank');
    await createStaff(UserRole.owner, pin: '9062');
    await enter(await createStaff(UserRole.manager));
    await post();
    final revisions = getIt<InvoiceRevisionRepository>();

    Future<SalePriceCorrection> command(String id) async {
      final quote = await revisions.previewSalePriceCorrection(
        target: saleTarget,
        itemId: 'line-sale',
        unitPrice: const Money(1700),
      );
      return SalePriceCorrection(
        id: id,
        target: saleTarget,
        itemId: 'line-sale',
        unitPrice: quote.newUnitPrice,
        previousRevisionId: quote.previousRevisionId,
        previewId: quote.previewId,
        reason: 'Correct the quoted price',
      );
    }

    final stale = await command('stale-price-credit');
    final oldReview = await _postingReview(() async {
      await revisions.correctSalePrice(stale);
    });
    final oldApproval = await approve(oldReview);
    await getIt<PartyRepository>().recordPartyTransaction(
      PartyTransaction(
        id: 'concurrent-payment',
        merchantId: 'merchant',
        branchId: 'branch',
        partyType: PartyType.customer,
        partyId: 'customer',
        transactionType: PartyTransactionType.paymentCollection,
        amount: const Money(100),
        direction: TransactionDirection.credit,
        moneyAccountId: 'bank',
      ),
      allocations: const [
        PaymentAllocationRequest(invoiceId: 'sale', amount: Money(100)),
      ],
    );
    await expectLater(
      revisions.correctSalePrice(stale, approvalId: oldApproval),
      throwsStateError,
    );
    expect(
      (await db.select(db.postingApprovals).getSingle()).consumedAtMillis,
      isNull,
    );
    expect(await revisions.history(saleTarget), isEmpty);

    final current = await command('current-price-credit');
    final review = await _postingReview(() async {
      await revisions.correctSalePrice(current);
    });
    final approval = await approve(review);
    expect(
      (await revisions.correctSalePrice(current, approvalId: approval)).id,
      current.id,
    );
    expect(
      (await revisions.correctSalePrice(current, approvalId: approval)).id,
      current.id,
    );
    expect((await revisions.history(saleTarget)).single.creditAmountMinor, 300);
    expect((await db.select(db.customers).getSingle()).currentBalance, 1600);
  });

  test('fully paid purchase reduction becomes verified supplier credit and revalues stock once', () async {
    await enter(await createStaff(UserRole.owner));
    await receiveTaxedPurchase(paid: 2200);
    final revisions = getIt<InvoiceRevisionRepository>();
    await expectLater(
      revisions.previewPurchasePriceCorrection(
        target: purchaseTarget,
        itemId: 'purchase-line',
        unitPrice: const Money(750),
      ),
      throwsStateError,
    );
    final quote = await revisions.previewPurchasePriceCorrection(
      target: purchaseTarget,
      itemId: 'purchase-line',
      unitPrice: const Money(750),
      creditSupplierBalance: true,
    );
    expect(quote.creditAmount, const Money(550));
    expect(quote.supplierBalanceCredit, const Money(550));
    expect(quote.remainingAfter, Money.zero());
    final command = InvoicePriceCorrection(
      id: 'paid-purchase-credit',
      target: purchaseTarget,
      itemId: 'purchase-line',
      unitPrice: quote.newUnitPrice,
      previousRevisionId: quote.previousRevisionId,
      previewId: quote.previewId,
      reason: 'Record the supplier credit for paid stock',
      creditSupplierBalance: true,
    );
    final payments = await db.select(db.purchasePayments).get();
    final money = await db.select(db.moneyAccountMovements).get();
    final original = await db.select(db.purchases).getSingle();
    await revisions.correctPurchasePrice(command);
    await revisions.correctPurchasePrice(command);
    expect(await db.select(db.purchases).getSingle(), original);
    expect(await db.select(db.purchasePayments).get(), payments);
    expect(await db.select(db.moneyAccountMovements).get(), money);
    expect((await db.select(db.suppliers).getSingle()).currentBalance, -550);
    final stock = await db.select(db.stockLevels).getSingle();
    expect(stock.currentQuantityValue, BigInt.from(2));
    expect(stock.inventoryValue, BigInt.from(150000));
    final purchase = (await getIt<PurchaseRepository>().getPurchaseById(
      'purchase',
    ))!;
    expect(purchase.supplierBalanceCredit, const Money(550));
    expect(purchase.totalAmount, const Money(1650));
    expect(purchase.paidAmount, const Money(2200));
    expect(
      (await revisions.history(purchaseTarget))
          .single
          .supplierBalanceCreditMinor,
      550,
    );
    final backup = await BackupSerializer(db).serialize(merchantId: 'merchant');
    final restore = getIt<BackupDeserializer>().restore;
    await restore(backup);
    expect(
      (await revisions.history(purchaseTarget))
          .single
          .supplierBalanceCreditMinor,
      550,
    );
    final damaged = {
      ...backup.data,
      'purchasePayments': [
        for (final payment in backup.data['purchasePayments']!)
          {...payment, 'amount': 2199},
      ],
    };
    final tampered = BackupPackage.fromJson({
      'manifest': {
        ...backup.manifest.toJson(),
        'checksum': BackupPackage.computeChecksum(damaged),
      },
      'data': damaged,
    });
    await expectLater(restore(tampered), throwsStateError);
    expect((await db.select(db.suppliers).getSingle()).currentBalance, -550);
    expect(
      (await db.select(db.stockLevels).getSingle()).inventoryValue,
      BigInt.from(150000),
    );
  });

  test('verified purchase excess received into the bank revalues stock and settles supplier credit once', () async {
    await enter(await createStaff(UserRole.owner));
    await receiveTaxedPurchase(paid: 2200);
    final revisions = getIt<InvoiceRevisionRepository>();
    final quote = await revisions.previewPurchasePriceCorrection(
      target: purchaseTarget,
      itemId: 'purchase-line',
      unitPrice: const Money(750),
      refundAccountId: 'bank',
    );
    expect(quote.refundAmount, const Money(550));
    expect(quote.supplierBalanceCredit, Money.zero());
    expect(quote.remainingAfter, Money.zero());
    final command = InvoicePriceCorrection(
      id: 'bank-supplier-price-refund',
      target: purchaseTarget,
      itemId: 'purchase-line',
      unitPrice: quote.newUnitPrice,
      previousRevisionId: quote.previousRevisionId,
      previewId: quote.previewId,
      reason: 'Record the supplier bank refund',
      refundAccountId: 'bank',
    );
    final payment = await db.select(db.purchasePayments).getSingle();
    await revisions.correctPurchasePrice(command);
    await revisions.correctPurchasePrice(command);
    expect(await db.select(db.purchasePayments).getSingle(), payment);
    expect((await db.select(db.suppliers).getSingle()).currentBalance, 0);
    expect(
      (await db.select(db.moneyAccounts).getSingle()).currentBalance,
      98350,
    );
    final movement = await (db.select(
      db.moneyAccountMovements,
    )..where((row) => row.kind.equals('supplier_refund'))).getSingle();
    expect(movement.signedAmount, 550);
    expect(movement.shiftId, isNull);
    final report = await getIt<ReportRepository>().getDailyClosingSummary(
      merchantId: 'merchant',
      branchId: 'branch',
      date: movement.effectiveAt,
    );
    expect(report.purchasePriceRefunds, const Money(550));
    expect(report.salePriceRefunds, Money.zero());
    expect(report.netSales, Money.zero());
    final stock = await db.select(db.stockLevels).getSingle();
    expect(stock.currentQuantityValue, BigInt.from(2));
    expect(stock.inventoryValue, BigInt.from(150000));
    final invoice = (await getIt<PurchaseRepository>().getPurchaseById(
      'purchase',
    ))!;
    expect(invoice.totalAmount, const Money(1650));
    expect(invoice.paidAmount, const Money(2200));
    expect(invoice.priceRefundAmount, const Money(550));
    final backup = await BackupSerializer(db).serialize(merchantId: 'merchant');
    final restore = getIt<BackupDeserializer>().restore;
    await restore(backup);
    expect(
      (await revisions.history(purchaseTarget)).single.refundAmountMinor,
      550,
    );
    final downgraded = BackupPackage.fromJson({
      'manifest': {...backup.manifest.toJson(), 'schemaVersion': 22},
      'data': backup.data,
    });
    await expectLater(restore(downgraded), throwsStateError);
    final damaged = {
      ...backup.data,
      'moneyAccountMovements': [
        for (final entry in backup.data['moneyAccountMovements']!)
          if (entry['id'] == movement.id)
            {...entry, 'signedAmount': -550}
          else
            entry,
      ],
    };
    final tampered = BackupPackage.fromJson({
      'manifest': {
        ...backup.manifest.toJson(),
        'checksum': BackupPackage.computeChecksum(damaged),
      },
      'data': damaged,
    });
    await expectLater(restore(tampered), throwsStateError);
    expect(
      (await db.select(db.moneyAccounts).getSingle()).currentBalance,
      98350,
    );
  });

  test('supplier cash refund settles verified excess, releases the voucher and adds to the open shift', () async {
    final owner = await createStaff(UserRole.owner, pin: '9062');
    await enter(await createStaff(UserRole.manager));
    await receiveTaxedPurchase();
    await seedExpenseAccount('drawer', type: 'cash');
    final parties = getIt<PartyRepository>();
    await parties.recordPartyTransaction(
      PartyTransaction(
        id: 'purchase-voucher-refund',
        merchantId: 'merchant',
        branchId: 'branch',
        partyType: PartyType.supplier,
        partyId: 'supplier',
        transactionType: PartyTransactionType.paymentSettlement,
        amount: const Money(1500),
        direction: TransactionDirection.debit,
        moneyAccountId: 'bank',
      ),
      allocations: const [
        PaymentAllocationRequest(invoiceId: 'purchase', amount: Money(1500)),
      ],
    );
    final revisions = getIt<InvoiceRevisionRepository>();
    Future<InvoicePriceCorrectionQuote> preview() =>
        revisions.previewPurchasePriceCorrection(
          target: purchaseTarget,
          itemId: 'purchase-line',
          unitPrice: const Money(750),
          refundAccountId: 'drawer',
        );
    await expectLater(preview(), throwsStateError);
    final shifts = getIt<ShiftRepository>();
    final shift = await shifts.openShift(
      merchantId: 'merchant',
      branchId: 'branch',
      openingCash: const Money(1000),
    );
    final before = await shifts.calculateShiftSummary(shift.id);
    expect(before.expectedCash, const Money(1000));
    final quote = await preview();
    expect(quote.creditAmount, const Money(550));
    expect(quote.refundAmount, const Money(350));
    expect(quote.remainingAfter, Money.zero());
    final command = InvoicePriceCorrection(
      id: 'cash-supplier-price-refund',
      target: purchaseTarget,
      itemId: 'purchase-line',
      unitPrice: quote.newUnitPrice,
      previousRevisionId: quote.previousRevisionId,
      previewId: quote.previewId,
      reason: 'Cash received from supplier',
      refundAccountId: 'drawer',
    );
    final review = await _postingReview(() async {
      await revisions.correctPurchasePrice(command);
    });
    expect(review.requiredRole, UserRole.owner);
    expect(review.request.returnTerms?.shiftId, shift.id);
    final approval = await approve(review);
    await revisions.correctPurchasePrice(command, approvalId: approval);
    await revisions.correctPurchasePrice(command, approvalId: approval);
    final after = await shifts.calculateShiftSummary(shift.id);
    expect(after.cashSupplierRefunds, const Money(350));
    expect(after.cashRefunds, Money.zero());
    expect(after.expectedCash - before.expectedCash, const Money(350));
    expect((await db.select(db.suppliers).getSingle()).currentBalance, 0);
    final voucher = (await parties.getPaymentAllocationSummary(
      'purchase-voucher-refund',
      merchantId: 'merchant',
      branchId: 'branch',
    ))!;
    expect(voucher.amount, const Money(1500));
    expect(voucher.allocated, const Money(1150));
    expect(voucher.refunded, const Money(350));
    expect(voucher.unallocated, Money.zero());
    await shifts.closeShift(shiftId: shift.id, actualCash: after.expectedCash);
    final backup = await BackupSerializer(db).serialize(merchantId: 'merchant');
    await enter(owner, pin: '9062');
    await getIt<BackupDeserializer>().restore(backup);
    expect(
      (await shifts.calculateShiftSummary(shift.id)).cashSupplierRefunds,
      const Money(350),
    );
    final restored = (await parties.getPaymentAllocationSummary(
      'purchase-voucher-refund',
      merchantId: 'merchant',
      branchId: 'branch',
    ))!;
    expect(restored.refunded, const Money(350));
    expect(restored.unallocated, Money.zero());
  });

  test('approved supplier credit leaves only the released voucher amount unapplied', () async {
    await createStaff(UserRole.owner, pin: '9062');
    await enter(await createStaff(UserRole.manager));
    await receiveTaxedPurchase();
    final parties = getIt<PartyRepository>();
    await parties.recordPartyTransaction(
      PartyTransaction(
        id: 'purchase-voucher',
        merchantId: 'merchant',
        branchId: 'branch',
        partyType: PartyType.supplier,
        partyId: 'supplier',
        transactionType: PartyTransactionType.paymentSettlement,
        amount: const Money(1500),
        direction: TransactionDirection.debit,
        moneyAccountId: 'bank',
      ),
      allocations: const [
        PaymentAllocationRequest(invoiceId: 'purchase', amount: Money(1500)),
      ],
    );
    final voucher = await db.select(db.paymentAllocations).getSingle();
    final money = await db.select(db.moneyAccountMovements).get();
    final revisions = getIt<InvoiceRevisionRepository>();
    final preview = await revisions.previewPurchasePriceCorrection(
      target: purchaseTarget,
      itemId: 'purchase-line',
      unitPrice: const Money(750),
      creditSupplierBalance: true,
    );
    expect(preview.creditAmount, const Money(550));
    expect(preview.supplierBalanceCredit, const Money(350));
    expect(preview.remainingAfter, Money.zero());
    final command = InvoicePriceCorrection(
      id: 'supplier-voucher-credit',
      target: purchaseTarget,
      itemId: 'purchase-line',
      unitPrice: preview.newUnitPrice,
      previousRevisionId: preview.previousRevisionId,
      previewId: preview.previewId,
      reason: 'Record supplier price adjustment',
      creditSupplierBalance: true,
    );
    final review = await _postingReview(() async {
      await revisions.correctPurchasePrice(command);
    });
    expect(review.requiredRole, UserRole.owner);
    expect(
      review.request.returnTerms!.description,
      contains(const Money(350).formatArabic()),
    );
    final approvalId = await approve(review);
    await revisions.correctPurchasePrice(command, approvalId: approvalId);
    await revisions.correctPurchasePrice(command, approvalId: approvalId);
    final allocations = await db.select(db.paymentAllocations).get();
    expect(allocations, hasLength(3));
    expect(allocations, contains(voucher));
    final summary = (await parties.getPaymentAllocationSummary(
      'purchase-voucher',
      merchantId: 'merchant',
      branchId: 'branch',
    ))!;
    expect(summary.amount, const Money(1500));
    expect(summary.allocated, const Money(1150));
    expect(summary.unallocated, const Money(350));
    expect(await db.select(db.moneyAccountMovements).get(), money);
    expect((await db.select(db.suppliers).getSingle()).currentBalance, -350);
  });

  test('purchase price credit reduces supplier debt and revalues unissued stock once', () async {
    await enter(await createStaff(UserRole.owner));
    await receiveTaxedPurchase();
    await getIt<PartyRepository>().recordPartyTransaction(
      PartyTransaction(
        id: 'later-supplier-payment',
        merchantId: 'merchant',
        branchId: 'branch',
        partyType: PartyType.supplier,
        partyId: 'supplier',
        transactionType: PartyTransactionType.paymentSettlement,
        amount: const Money(500),
        direction: TransactionDirection.debit,
        moneyAccountId: 'bank',
      ),
      allocations: const [
        PaymentAllocationRequest(invoiceId: 'purchase', amount: Money(500)),
      ],
    );
    final issued = await db.select(db.purchases).getSingle();
    final issuedLine = await db.select(db.purchaseItems).getSingle();
    final receipt = await db.select(db.stockMovements).getSingle();
    final allocations = await db.select(db.paymentAllocations).get();
    final payments = await db.select(db.purchasePayments).get();
    final cashLedger = await db.select(db.moneyAccountMovements).get();
    final revisions = getIt<InvoiceRevisionRepository>();
    final quote = await revisions.previewPurchasePriceCorrection(
      target: purchaseTarget,
      itemId: issuedLine.id,
      unitPrice: const Money(750),
    );
    expect(quote.netCredit, const Money(500));
    expect(quote.taxCredit, const Money(50));
    expect(quote.remainingAfter, const Money(650));
    final correction = InvoicePriceCorrection(
      id: 'supplier-price-credit',
      target: purchaseTarget,
      itemId: issuedLine.id,
      unitPrice: quote.newUnitPrice,
      previousRevisionId: quote.previousRevisionId,
      previewId: quote.previewId,
      reason: 'Reconcile the supplier price',
    );
    await revisions.correctPurchasePrice(correction);
    await revisions.correctPurchasePrice(correction);
    expect(await db.select(db.purchases).getSingle(), issued);
    expect(await db.select(db.purchaseItems).getSingle(), issuedLine);
    expect(await db.select(db.paymentAllocations).get(), allocations);
    expect(await db.select(db.purchasePayments).get(), payments);
    expect(await db.select(db.moneyAccountMovements).get(), cashLedger);
    expect((await db.select(db.suppliers).getSingle()).currentBalance, 650);
    final stock = await db.select(db.stockLevels).getSingle();
    expect(stock.currentQuantityValue, BigInt.from(2));
    expect(stock.inventoryValue, BigInt.from(150000));
    expect(stock.averageCost, 750);
    expect(stock.lastCost, 750);
    expect((await db.select(db.products).getSingle()).purchaseCost, 750);
    final movements = await db.select(db.stockMovements).get();
    expect(movements, hasLength(2));
    expect(movements, contains(receipt));
    final adjustment = movements.singleWhere((row) => row.id != receipt.id);
    expect(adjustment.quantityValue, BigInt.zero);
    expect(adjustment.inventoryValueDelta, BigInt.from(-50000));
    final purchase = (await getIt<PurchaseRepository>().getPurchaseById(
      'purchase',
    ))!;
    expect(purchase.totalAmount, const Money(1650));
    expect(purchase.paidAmount, const Money(1000));
    expect(purchase.remainingAmount, const Money(650));
    final pricing = await getIt<ReturnRepository>().loadSourcePricing(
      merchantId: 'merchant',
      branchId: 'branch',
      invoiceId: purchase.id,
      type: ReturnType.purchaseReturn,
    );
    expect(pricing[issuedLine.id]!.quote(const Quantity(1)), (
      subtotal: const Money(750),
      taxAmount: const Money(75),
    ));
    final backup = await BackupSerializer(db).serialize(merchantId: 'merchant');
    await getIt<BackupDeserializer>().restore(backup);
    expect((await revisions.history(purchaseTarget)).single.id, correction.id);
    expect(
      (await db.select(db.stockLevels).getSingle()).inventoryValue,
      BigInt.from(150000),
    );

    final damaged = {
      ...backup.data,
      'stockMovements': [
        for (final row in backup.data['stockMovements']!)
          if (row['id'] == adjustment.id)
            {...row, 'inventoryValueDelta': '-55000'}
          else
            row,
      ],
    };
    final tampered = BackupPackage.fromJson({
      'manifest': {
        ...backup.manifest.toJson(),
        'checksum': BackupPackage.computeChecksum(damaged),
      },
      'data': damaged,
    });
    await expectLater(
      getIt<BackupDeserializer>().restore(tampered),
      throwsStateError,
    );
    expect(
      (await db.select(db.stockLevels).getSingle()).inventoryValue,
      BigInt.from(150000),
    );
  });

  for (final sold in [1, 2]) {
    test(
      'purchase price credit posts the stock and sold-cost shares after $sold sales',
      () async {
        await enter(await createStaff(UserRole.owner));
        await receiveTaxedPurchase();
        await post();
        if (sold == 2) await post(id: 'sale-2');
        final postedLines = await db.select(db.saleItems).get();
        final originalMovements = await db.select(db.stockMovements).get();
        final revisions = getIt<InvoiceRevisionRepository>();
        final quote = await revisions.previewPurchasePriceCorrection(
          target: purchaseTarget,
          itemId: 'purchase-line',
          unitPrice: const Money(750),
        );
        final onHand = 2 - sold;
        expect(quote.inventoryPriceCredit, Money(onHand * 250));
        expect(quote.soldCostPriceCredit, Money(sold * 250));
        expect(quote.remainingAfter, const Money(1150));
        final command = InvoicePriceCorrection(
          id: 'price-credit-after-sale',
          target: purchaseTarget,
          itemId: 'purchase-line',
          unitPrice: quote.newUnitPrice,
          previousRevisionId: quote.previousRevisionId,
          previewId: quote.previewId,
          reason: 'Apply the supplier credit after the stock was sold',
        );
        await revisions.correctPurchasePrice(command);
        await revisions.correctPurchasePrice(command);

        expect(
          await db.select(db.saleItems).get(),
          unorderedEquals(postedLines),
        );
        final movements = await db.select(db.stockMovements).get();
        expect(movements, containsAll(originalMovements));
        final adjustment = movements.singleWhere(
          (row) => row.id == 'invoice-revision/${command.id}',
        );
        expect(adjustment.quantityValue, BigInt.zero);
        expect(adjustment.inventoryValueDelta, BigInt.from(-onHand * 25000));
        final stock = await db.select(db.stockLevels).getSingle();
        expect(stock.currentQuantityValue, BigInt.from(onHand));
        expect(stock.inventoryValue, BigInt.from(onHand * 75000));
        expect(
          (await db.select(db.suppliers).getSingle()).currentBalance,
          1150,
        );

        await expectLater(
          getIt<ReturnRepository>().cancelSaleInvoice(
            saleId: 'sale',
            merchantId: 'merchant',
            branchId: 'branch',
            reason:
                'Attempt to cancel a sale linked to a purchase price credit',
          ),
          throwsA(
            isA<StateError>().having(
              (error) => error.message,
              'reason',
              contains('تصحيح سعر شراء'),
            ),
          ),
        );

        final reports = getIt<ReportRepository>();
        final reportStart = DateTime(2026, 11, 19);
        final date = adjustment.createdAt;
        final report = await reports.getProfitLossReport(
          merchantId: 'merchant',
          branchId: 'branch',
          startDate: reportStart,
          endDate: date.add(const Duration(seconds: 1)),
        );
        expect(report.costOfGoodsSold, Money(sold * 1000));
        expect(report.purchasePriceCostCredit, Money(sold * 250));
        expect(report.grossProfit, Money(sold * 1250));
        final beforeCorrection = await reports.getProfitLossReport(
          merchantId: 'merchant',
          branchId: 'branch',
          startDate: reportStart,
          endDate: date,
        );
        expect(beforeCorrection.purchasePriceCostCredit, Money.zero());

        final backup = await BackupSerializer(db)
            .serialize(merchantId: 'merchant');
        await getIt<BackupDeserializer>().restore(backup);
        expect(
          await db.select(db.saleItems).get(),
          unorderedEquals(postedLines),
        );
        final restored = await reports.getProfitLossReport(
          merchantId: 'merchant',
          branchId: 'branch',
          startDate: reportStart,
          endDate: date.add(const Duration(seconds: 1)),
        );
        expect(restored, report);

        if (sold == 1) {
          final data = {
            ...backup.data,
            'invoiceRevisions': [
              for (final row in backup.data['invoiceRevisions']!)
                {
                  ...row,
                  'afterSnapshot': jsonEncode({
                    ...jsonDecode(row['afterSnapshot'] as String)
                        as Map<String, dynamic>,
                    'purchaseStockIssueIds': ['missing-issue'],
                  }),
                },
            ],
          };
          final invalid = BackupPackage.fromJson({
            'manifest': {
              ...backup.manifest.toJson(),
              'checksum': BackupPackage.computeChecksum(data),
            },
            'data': data,
          });
          await expectLater(
            getIt<BackupDeserializer>().restore(invalid),
            throwsStateError,
          );
          expect(await db.select(db.stockLevels).getSingle(), stock);

          final secondQuote = await revisions.previewPurchasePriceCorrection(
            target: purchaseTarget,
            itemId: 'purchase-line',
            unitPrice: const Money(650),
          );
          expect(secondQuote.inventoryPriceCredit, const Money(100));
          expect(secondQuote.soldCostPriceCredit, const Money(100));
          await revisions.correctPurchasePrice(
            InvoicePriceCorrection(
              id: 'another-price-credit-after-sale',
              target: purchaseTarget,
              itemId: 'purchase-line',
              unitPrice: secondQuote.newUnitPrice,
              previousRevisionId: secondQuote.previousRevisionId,
              previewId: secondQuote.previewId,
              reason: 'Apply the second supplier price reduction',
            ),
          );
          expect(
            (await db.select(db.stockLevels).getSingle()).inventoryValue,
            BigInt.from(65000),
          );
        }
      },
    );
  }

  Future<void> receiveReplacementPurchase({DateTime? createdAt}) async {
    final date = createdAt ?? DateTime(2026, 11, 21);
    await getIt<PurchaseRepository>().receivePurchase(
      purchase: PurchaseInvoice(
        id: 'replacement-purchase',
        merchantId: 'merchant',
        branchId: 'branch',
        invoiceNumber: 'P-2',
        supplierId: 'supplier',
        subtotal: const Money(3200),
        taxAmount: Money.zero(),
        totalAmount: const Money(3200),
        paidAmount: Money.zero(),
        remainingAmount: const Money(3200),
        paymentStatus: PurchasePaymentStatus.unpaid,
        createdAt: date,
        updatedAt: date,
      ),
      items: [
        PurchaseItem(
          id: 'replacement-purchase-line',
          purchaseId: 'replacement-purchase',
          productId: 'product',
          productName: 'Product',
          unitId: 'unit',
          unitName: 'Unit',
          quantity: const Quantity(2),
          unitCost: const Money(1600),
          totalCost: const Money(3200),
          createdAt: date,
        ),
      ],
      payments: [],
    );
  }

  test('purchase credit after a later receipt preserves replacement stock and historic sales', () async {
    await enter(await createStaff(UserRole.owner));
    await receiveTaxedPurchase();
    await post();
    await post(id: 'sale-2');
    await receiveReplacementPurchase();
    final stock = await db.select(db.stockLevels).getSingle();
    final product = await db.select(db.products).getSingle();
    final sales = await db.select(db.sales).get();
    final saleItems = await db.select(db.saleItems).get();
    final originalMovements = await db.select(db.stockMovements).get();
    expect(stock.currentQuantityValue, BigInt.from(2));
    expect(product.purchaseCost, 1600);
    final revisions = getIt<InvoiceRevisionRepository>();
    final quote = await revisions.previewPurchasePriceCorrection(
      target: purchaseTarget,
      itemId: 'purchase-line',
      unitPrice: const Money(750),
    );
    expect(quote.inventoryPriceCredit, Money.zero());
    expect(quote.soldCostPriceCredit, const Money(500));
    final command = InvoicePriceCorrection(
      id: 'old-purchase-credit-after-restock',
      target: purchaseTarget,
      itemId: 'purchase-line',
      unitPrice: quote.newUnitPrice,
      previousRevisionId: quote.previousRevisionId,
      previewId: quote.previewId,
      reason: 'Credit for the fully sold original purchase',
    );
    await revisions.correctPurchasePrice(command);
    await revisions.correctPurchasePrice(command);
    expect(await db.select(db.stockLevels).getSingle(), stock);
    expect(await db.select(db.products).getSingle(), product);
    expect(await db.select(db.sales).get(), unorderedEquals(sales));
    expect(await db.select(db.saleItems).get(), unorderedEquals(saleItems));
    final movements = await db.select(db.stockMovements).get();
    expect(movements, hasLength(originalMovements.length + 1));
    expect(movements, containsAll(originalMovements));
    final adjustment = movements.singleWhere(
      (row) => row.id == 'invoice-revision/${command.id}',
    );
    expect(adjustment.quantityValue, BigInt.zero);
    expect(adjustment.inventoryValueDelta, BigInt.zero);
    final reports = getIt<ReportRepository>();
    final reportStart = DateTime(2026, 11, 19);
    final report = await reports.getProfitLossReport(
      merchantId: 'merchant',
      branchId: 'branch',
      startDate: reportStart,
      endDate: adjustment.createdAt.add(const Duration(seconds: 1)),
    );
    expect(report.costOfGoodsSold, const Money(2000));
    expect(report.purchasePriceCostCredit, const Money(500));
    final before = await reports.getProfitLossReport(
      merchantId: 'merchant',
      branchId: 'branch',
      startDate: reportStart,
      endDate: adjustment.createdAt,
    );
    expect(before.purchasePriceCostCredit, Money.zero());
    final backup = await BackupSerializer(db).serialize(merchantId: 'merchant');
    await getIt<BackupDeserializer>().restore(backup);
    expect(await db.select(db.stockLevels).getSingle(), stock);
    expect(await db.select(db.products).getSingle(), product);
    expect(await db.select(db.sales).get(), unorderedEquals(sales));
    expect(await db.select(db.saleItems).get(), unorderedEquals(saleItems));
    expect(
      await db.select(db.stockMovements).get(),
      unorderedEquals(movements),
    );
    expect((await revisions.history(purchaseTarget)).single.id, command.id);
    expect(
      await reports.getProfitLossReport(
        merchantId: 'merchant',
        branchId: 'branch',
        startDate: reportStart,
        endDate: adjustment.createdAt.add(const Duration(seconds: 1)),
      ),
      report,
    );

    final reorderedMovements = backup.data['stockMovements']!.toList();
    final replacementIndex = reorderedMovements.indexWhere(
      (movement) => movement['referenceId'] == 'replacement-purchase',
    );
    final replacement = reorderedMovements.removeAt(replacementIndex);
    reorderedMovements.insert(1, replacement);
    final reorderedData = {
      ...backup.data,
      'stockMovements': reorderedMovements,
    };
    final invalid = BackupPackage.fromJson({
      'manifest': {
        ...backup.manifest.toJson(),
        'checksum': BackupPackage.computeChecksum(reorderedData),
      },
      'data': reorderedData,
    });
    await expectLater(
      getIt<BackupDeserializer>().restore(invalid),
      throwsStateError,
    );
    expect(await db.select(db.stockLevels).getSingle(), stock);

    final nextQuote = await revisions.previewPurchasePriceCorrection(
      target: purchaseTarget,
      itemId: 'purchase-line',
      unitPrice: const Money(700),
    );
    expect(nextQuote.inventoryPriceCredit, Money.zero());
    expect(nextQuote.soldCostPriceCredit, const Money(100));
    await revisions.correctPurchasePrice(
      InvoicePriceCorrection(
        id: 'second-old-purchase-credit-after-restock',
        target: purchaseTarget,
        itemId: 'purchase-line',
        unitPrice: nextQuote.newUnitPrice,
        previousRevisionId: nextQuote.previousRevisionId,
        previewId: nextQuote.previewId,
        reason: 'Apply a second discount to the exhausted purchase',
      ),
    );
    expect(await db.select(db.stockLevels).getSingle(), stock);
    expect(await db.select(db.products).getSingle(), product);

    await getIt<ReturnRepository>().cancelPurchaseInvoice(
      purchaseId: 'replacement-purchase',
      merchantId: 'merchant',
      branchId: 'branch',
      reason: 'Cancel the independent replacement purchase',
    );
    final stockAfterCancellation = await db.select(db.stockLevels).getSingle();
    expect(stockAfterCancellation.currentQuantityValue, BigInt.zero);
    final laterBackup = await BackupSerializer(db)
        .serialize(merchantId: 'merchant');
    await getIt<BackupDeserializer>().restore(laterBackup);
    expect(await db.select(db.stockLevels).getSingle(), stockAfterCancellation);
    expect(await revisions.history(purchaseTarget), hasLength(2));
  });

  test('purchase price credit follows weighted average through overlapping receipts', () async {
    await enter(await createStaff(UserRole.owner));
    await receiveTaxedPurchase();
    await post();
    await receiveReplacementPurchase();
    await post(id: 'sale-after-receipt', createdAt: DateTime(2026, 11, 22));
    final originalLines = await db.select(db.saleItems).get();
    final originalMovements = await db.select(db.stockMovements).get();
    final originalStock = await db.select(db.stockLevels).getSingle();
    final revisions = getIt<InvoiceRevisionRepository>();
    final quote = await revisions.previewPurchasePriceCorrection(
      target: purchaseTarget,
      itemId: 'purchase-line',
      unitPrice: const Money(700),
    );
    expect(quote.inventoryPriceCredit, const Money(200));
    expect(quote.soldCostPriceCredit, const Money(400));
    final command = InvoicePriceCorrection(
      id: 'overlapping-purchase-credit',
      target: purchaseTarget,
      itemId: 'purchase-line',
      unitPrice: quote.newUnitPrice,
      previousRevisionId: quote.previousRevisionId,
      previewId: quote.previewId,
      reason: 'Supplier corrected the original price',
    );
    await revisions.correctPurchasePrice(command);
    await revisions.correctPurchasePrice(command);
    expect(await db.select(db.saleItems).get(), unorderedEquals(originalLines));
    final movements = await db.select(db.stockMovements).get();
    expect(movements, containsAll(originalMovements));
    expect(movements, hasLength(originalMovements.length + 1));
    final adjustment = movements.singleWhere(
      (row) => row.id == 'invoice-revision/${command.id}',
    );
    expect(adjustment.inventoryValueDelta, BigInt.from(-20000));
    final stock = await db.select(db.stockLevels).getSingle();
    expect(
      stock.inventoryValue,
      originalStock.inventoryValue! - BigInt.from(20000),
    );
    expect(stock.lastCost, 1600);
    expect(await revisions.history(purchaseTarget), hasLength(1));
    final backup = await BackupSerializer(db).serialize(merchantId: 'merchant');
    final formattedData = {
      ...backup.data,
      'invoiceRevisions': [
        for (final row in backup.data['invoiceRevisions']!)
          {
            ...row,
            'afterSnapshot': (row['afterSnapshot'] as String).replaceFirst(
              '"purchasePoolMovementIds":',
              '"purchasePoolMovementIds" : ',
            ),
          },
      ],
    };
    final formatted = BackupPackage.fromJson({
      'manifest': {
        ...backup.manifest.toJson(),
        'checksum': BackupPackage.computeChecksum(formattedData),
      },
      'data': formattedData,
    });
    await getIt<BackupDeserializer>().restore(formatted);
    expect(await db.select(db.stockLevels).getSingle(), stock);
    expect(await revisions.history(purchaseTarget), hasLength(1));

    await expectLater(
      getIt<ReturnRepository>().cancelPurchaseInvoice(
        purchaseId: 'replacement-purchase',
        merchantId: 'merchant',
        branchId: 'branch',
        reason: 'The other purchase is part of the cost pool proof',
      ),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          'reason',
          contains('مرتبطة بتصحيح سعر شراء'),
        ),
      ),
    );

    final next = await revisions.previewPurchasePriceCorrection(
      target: purchaseTarget,
      itemId: 'purchase-line',
      unitPrice: const Money(550),
    );
    expect(next.inventoryPriceCredit, const Money(100));
    expect(next.soldCostPriceCredit, const Money(200));
    await revisions.correctPurchasePrice(
      InvoicePriceCorrection(
        id: 'second-overlapping-purchase-credit',
        target: purchaseTarget,
        itemId: 'purchase-line',
        unitPrice: next.newUnitPrice,
        previousRevisionId: next.previousRevisionId,
        previewId: next.previewId,
        reason: 'Apply a further price reduction from the same supplier',
      ),
    );
    final twiceCorrected = await db.select(db.stockLevels).getSingle();
    expect(twiceCorrected.inventoryValue, BigInt.from(250000));
    expect(twiceCorrected.lastCost, 1600);
    final laterBackup = await BackupSerializer(db)
        .serialize(merchantId: 'merchant');
    await getIt<BackupDeserializer>().restore(laterBackup);
    expect(await db.select(db.stockLevels).getSingle(), twiceCorrected);
    final report = await getIt<ReportRepository>().getProfitLossReport(
      merchantId: 'merchant',
      branchId: 'branch',
      startDate: DateTime(2026, 11, 19),
      endDate: DateTime.now().add(const Duration(seconds: 1)),
    );
    expect(report.costOfGoodsSold, const Money(2400));
    expect(report.purchasePriceCostCredit, const Money(600));

    final alteredData = {
      ...laterBackup.data,
      'stockMovements': [
        for (final row in laterBackup.data['stockMovements']!)
          if (row['referenceId'] == 'sale-after-receipt')
            {...row, 'inventoryValueDelta': '-139999'}
          else
            row,
      ],
    };
    final invalid = BackupPackage.fromJson({
      'manifest': {
        ...laterBackup.manifest.toJson(),
        'checksum': BackupPackage.computeChecksum(alteredData),
      },
      'data': alteredData,
    });
    await expectLater(
      getIt<BackupDeserializer>().restore(invalid),
      throwsStateError,
    );
    expect(await db.select(db.stockLevels).getSingle(), twiceCorrected);
  });

  test('resaleable return retains original cost and reverses weighted purchase credit', () async {
    await enter(await createStaff(UserRole.owner));
    await receiveTaxedPurchase();
    await post();
    await receiveReplacementPurchase();
    await post(id: 'sale-after-receipt', createdAt: DateTime(2026, 11, 22));
    final revisions = getIt<InvoiceRevisionRepository>();
    final quote = await revisions.previewPurchasePriceCorrection(
      target: purchaseTarget,
      itemId: 'purchase-line',
      unitPrice: const Money(700),
    );
    expect(quote.inventoryPriceCredit, const Money(200));
    expect(quote.soldCostPriceCredit, const Money(400));
    await revisions.correctPurchasePrice(
      InvoicePriceCorrection(
        id: 'return-weighted-purchase-credit',
        target: purchaseTarget,
        itemId: 'purchase-line',
        unitPrice: quote.newUnitPrice,
        previousRevisionId: quote.previousRevisionId,
        previewId: quote.previewId,
        reason: 'Supplier corrected the original price',
      ),
    );

    final beforeReturn = await db.select(db.stockMovements).get();
    final correction = (await revisions.history(purchaseTarget)).single;
    final record = ReturnRecord(
      id: 'weighted-sale-return',
      merchantId: 'merchant',
      branchId: 'branch',
      returnNumber: '',
      sourceInvoiceId: 'sale-after-receipt',
      returnType: ReturnType.saleReturn,
      partyId: 'customer',
      subtotal: const Money(2000),
      totalAmount: const Money(2000),
      refundMethod: RefundMethod.customerBalance,
      createdAt: correction.createdAt.add(const Duration(seconds: 2)),
    );
    const line = ReturnItemRecord(
      id: 'weighted-return-line',
      returnId: 'weighted-sale-return',
      sourceInvoiceItemId: 'line-sale-after-receipt',
      productId: 'product',
      productName: 'Product',
      unitId: 'unit',
      quantity: Quantity(1),
      unitCost: Money(1400),
      unitPrice: Money(2000),
      totalAmount: Money(2000),
      condition: ReturnCondition.resaleable,
    );
    Future<String> returnSale() => getIt<ReturnRepository>().processSaleReturn(
      returnRecord: record,
      items: [line],
    );
    expect(await returnSale(), record.id);
    expect(await returnSale(), record.id);

    Future<void> verifyReturn() async {
      final stock = await db.select(db.stockLevels).getSingle();
      expect(stock.currentQuantityValue, BigInt.from(3));
      expect(stock.inventoryValue, BigInt.from(390000));
      final movements = await db.select(db.stockMovements).get();
      expect(movements, containsAll(beforeReturn));
      final added = movements
          .where((row) => !beforeReturn.contains(row))
          .toList();
      expect(added, hasLength(2));
      expect(
        added.where(
          (row) =>
              row.quantityValue == BigInt.one &&
              row.inventoryValueDelta == BigInt.from(140000),
        ),
        hasLength(1),
      );
      expect(
        added.where(
          (row) =>
              row.quantityValue == BigInt.zero &&
              row.inventoryValueDelta == BigInt.from(-10000),
        ),
        hasLength(1),
      );
      final returned = await db.select(db.returnItems).getSingle();
      expect(returned.allocatedInventoryValue, BigInt.from(140000));
      expect(await db.select(db.returns).get(), hasLength(1));
      final report = await getIt<ReportRepository>().getProfitLossReport(
        merchantId: 'merchant',
        branchId: 'branch',
        startDate: DateTime(2026, 11, 19),
        endDate: record.createdAt.add(const Duration(seconds: 1)),
      );
      expect(report.netSalesRevenue, const Money(2000));
      expect(report.costOfGoodsSold, const Money(1000));
      expect(report.purchasePriceCostCredit, const Money(400));
      expect(report.returnedPurchasePriceCostCredit, const Money(100));
      expect(report.grossProfit, const Money(1300));
      final returnPeriod = await getIt<ReportRepository>().getProfitLossReport(
        merchantId: 'merchant',
        branchId: 'branch',
        startDate: record.createdAt,
        endDate: record.createdAt.add(const Duration(seconds: 1)),
      );
      expect(returnPeriod.costOfGoodsSold, const Money(-1400));
      expect(returnPeriod.purchasePriceCostCredit, Money.zero());
      expect(returnPeriod.returnedPurchasePriceCostCredit, const Money(100));
    }

    await verifyReturn();
    final backup = await BackupSerializer(db).serialize(merchantId: 'merchant');
    await getIt<BackupDeserializer>().restore(backup);
    await verifyReturn();
    final data = {
      ...backup.data,
      'stockMovements': [
        for (final row in backup.data['stockMovements']!)
          if (row['referenceId'] == line.id)
            {...row, 'inventoryValueDelta': '-9999'}
          else
            row,
      ],
    };
    final tampered = BackupPackage.fromJson({
      'manifest': {
        ...backup.manifest.toJson(),
        'checksum': BackupPackage.computeChecksum(data),
      },
      'data': data,
    });
    await expectLater(
      getIt<BackupDeserializer>().restore(tampered),
      throwsStateError,
    );
    await verifyReturn();
  });

  Future<DateTime> seedHistoricalSaleReturn() async {
    await receiveTaxedPurchase();
    await post();
    final revisions = getIt<InvoiceRevisionRepository>();
    final purchaseQuote = await revisions.previewPurchasePriceCorrection(
      target: purchaseTarget,
      itemId: 'purchase-line',
      unitPrice: const Money(750),
    );
    expect(purchaseQuote.inventoryPriceCredit, const Money(250));
    expect(purchaseQuote.soldCostPriceCredit, const Money(250));
    await revisions.correctPurchasePrice(
      InvoicePriceCorrection(
        id: 'historical-purchase-credit',
        target: purchaseTarget,
        itemId: 'purchase-line',
        unitPrice: purchaseQuote.newUnitPrice,
        previousRevisionId: purchaseQuote.previousRevisionId,
        previewId: purchaseQuote.previewId,
        reason: 'Supplier corrected the price',
      ),
    );
    final beforeReturn = await db.select(db.stockMovements).get();
    final revision = (await revisions.history(purchaseTarget)).single;
    final returnDate = revision.createdAt.add(const Duration(milliseconds: 1));
    await getIt<ReturnRepository>().processSaleReturn(
      returnRecord: ReturnRecord(
        id: 'historical-return',
        merchantId: 'merchant',
        branchId: 'branch',
        returnNumber: '',
        sourceInvoiceId: 'sale',
        returnType: ReturnType.saleReturn,
        partyId: 'customer',
        subtotal: const Money(2000),
        totalAmount: const Money(2000),
        refundMethod: RefundMethod.customerBalance,
        createdAt: returnDate,
      ),
      items: const [
        ReturnItemRecord(
          id: 'historical-return-line',
          returnId: 'historical-return',
          sourceInvoiceItemId: 'line-sale',
          productId: 'product',
          productName: 'Product',
          unitId: 'unit',
          quantity: Quantity(1),
          unitCost: Money(1000),
          unitPrice: Money(2000),
          totalAmount: Money(2000),
          condition: ReturnCondition.resaleable,
        ),
      ],
    );
    final afterReturn = await db.select(db.stockMovements).get();
    final offset = afterReturn.singleWhere(
      (row) =>
          !beforeReturn.contains(row) &&
          row.quantityValue == BigInt.zero &&
          row.inventoryValueDelta == BigInt.from(-25000),
    );
    await (db.delete(
      db.stockMovements,
    )..where((row) => row.id.equals(offset.id))).go();
    await db
        .update(db.stockLevels)
        .write(
          StockLevelsCompanion(
            inventoryValue: Value(BigInt.from(175000)),
            averageCost: const Value(875),
          ),
        );
    return returnDate;
  }

  test(
    'owner reconciles a historical return credit once across backup restore',
    () async {
      final owner = await createStaff(UserRole.owner);
      await enter(owner);
      final returnDate = await seedHistoricalSaleReturn();
      final purchase = await db.select(db.purchases).get();
      final purchaseItems = await db.select(db.purchaseItems).get();
      final sale = await db.select(db.sales).get();
      final saleItems = await db.select(db.saleItems).get();
      final returns = await db.select(db.returns).get();
      final returnItems = await db.select(db.returnItems).get();
      final originalMovements = await db.select(db.stockMovements).get();
      final reconciliation = getIt<HistoricalReturnCreditReconciliation>();
      Future<HistoricalReturnCreditQuote?> preview() => reconciliation.preview(
        merchantId: 'merchant',
        branchId: 'branch',
        returnId: 'historical-return',
        returnItemId: 'historical-return-line',
      );
      await enter(await createStaff(UserRole.manager));
      await expectLater(preview(), throwsStateError);
      await enter(owner);
      final separateReportingPeriod = returnDate.add(
        const Duration(seconds: 1),
      );
      final waitForPostingDate = separateReportingPeriod.difference(
        DateTime.now(),
      );
      if (!waitForPostingDate.isNegative) {
        await Future<void>.delayed(waitForPostingDate);
      }
      final quote = await preview();
      expect(quote, isNotNull);
      expect(quote!.accountingUnits, BigInt.from(25000));
      final beforePosting = DateTime.now();
      Future<void> reconcile() => reconciliation.post(
        merchantId: 'merchant',
        branchId: 'branch',
        returnId: 'historical-return',
        returnItemId: 'historical-return-line',
        previewId: quote.id,
        reason: 'Correct historical return inventory value',
      );
      final rollBackProbe = Object();
      await expectLater(
        db.transaction(() async {
          await post(
            id: 'movement-after-historical-return',
            createdAt: DateTime.now(),
          );
          await expectLater(reconcile(), throwsStateError);
          throw rollBackProbe;
        }),
        throwsA(same(rollBackProbe)),
      );
      await reconcile();
      await reconcile();
      final movements = await db.select(db.stockMovements).get();
      final added = movements
          .where((row) => !originalMovements.contains(row))
          .toList();
      expect(added, hasLength(1));
      expect(added.single.quantityValue, BigInt.zero);
      expect(added.single.inventoryValueDelta, BigInt.from(-25000));
      expect(
        added.single.createdAt.isBefore(
          beforePosting.subtract(const Duration(seconds: 1)),
        ),
        isFalse,
      );
      expect(
        added.single.createdAt.isBefore(
          returnDate.subtract(const Duration(seconds: 1)),
        ),
        isFalse,
      );
      final stock = await db.select(db.stockLevels).getSingle();
      expect(stock.currentQuantityValue, BigInt.from(2));
      expect(stock.inventoryValue, BigInt.from(150000));
      expect(stock.averageCost, 750);
      expect(await db.select(db.purchases).get(), purchase);
      expect(await db.select(db.purchaseItems).get(), purchaseItems);
      expect(await db.select(db.sales).get(), sale);
      expect(await db.select(db.saleItems).get(), saleItems);
      expect(await db.select(db.returns).get(), returns);
      expect(await db.select(db.returnItems).get(), returnItems);
      final reports = getIt<ReportRepository>();
      Future<Money> offsetOn(DateTime date) async =>
          (await reports.getProfitLossReport(
            merchantId: 'merchant',
            branchId: 'branch',
            startDate: date,
            endDate: date.add(const Duration(seconds: 1)),
          )).returnedPurchasePriceCostCredit;
      expect(await offsetOn(returns.single.createdAt), Money.zero());
      expect(await offsetOn(added.single.createdAt), const Money(250));
      final backup = await BackupSerializer(db)
          .serialize(merchantId: 'merchant');
      await getIt<BackupDeserializer>().restore(backup);
      await reconcile();
      expect(
        await db.select(db.stockMovements).get(),
        unorderedEquals(movements),
      );
      expect(await db.select(db.stockLevels).getSingle(), stock);

      await post(
        id: 'sale-after-historical-correction',
        createdAt: DateTime.now(),
      );
      final laterStock = await db.select(db.stockLevels).getSingle();
      final laterBackup = await BackupSerializer(db)
          .serialize(merchantId: 'merchant');
      final damaged = {
        ...laterBackup.data,
        'auditLogs': [
          for (final row in laterBackup.data['auditLogs']!)
            if (row['action'] != historicalReturnPriceCreditAction) row,
        ],
      };
      final missingAudit = BackupPackage.fromJson({
        'manifest': {
          ...laterBackup.manifest.toJson(),
          'checksum': BackupPackage.computeChecksum(damaged),
        },
        'data': damaged,
      });
      await expectLater(
        getIt<BackupDeserializer>().restore(missingAudit),
        throwsStateError,
      );
      await getIt<BackupDeserializer>().restore(laterBackup);
      expect(await db.select(db.stockLevels).getSingle(), laterStock);
    },
  );

  for (final adjustedAtPosting in [true, false]) {
    test(
      'historical partial return credit preserves aggregate rounding after a later return '
      'with a ${adjustedAtPosting ? 'native' : 'historical'} adjustment',
      () async {
        await enter(await createStaff(UserRole.owner));
        await receiveTaxedPurchase();
        await post();
        await receiveReplacementPurchase();
        await post(
          id: 'sale-after-receipt',
          quantity: 2,
          priceCut: 1000,
          createdAt: DateTime(2026, 11, 22),
        );
        final revisions = getIt<InvoiceRevisionRepository>();
        final purchaseQuote = await revisions.previewPurchasePriceCorrection(
          target: purchaseTarget,
          itemId: 'purchase-line',
          unitPrice: const Money(999),
        );
        await revisions.correctPurchasePrice(
          InvoicePriceCorrection(
            id: 'rounding-purchase-credit',
            target: purchaseTarget,
            itemId: 'purchase-line',
            unitPrice: purchaseQuote.newUnitPrice,
            previousRevisionId: purchaseQuote.previousRevisionId,
            previewId: purchaseQuote.previewId,
            reason: 'Correct supplier price',
          ),
        );
        final revision = (await revisions.history(purchaseTarget)).single;
        Future<void> returnPart(String id, DateTime date) async {
          await getIt<ReturnRepository>().processSaleReturn(
            returnRecord: ReturnRecord(
              id: id,
              merchantId: 'merchant',
              branchId: 'branch',
              returnNumber: '',
              sourceInvoiceId: 'sale-after-receipt',
              returnType: ReturnType.saleReturn,
              partyId: 'customer',
              subtotal: const Money(1000),
              totalAmount: const Money(1000),
              refundMethod: RefundMethod.customerBalance,
              createdAt: date,
            ),
            items: [
              ReturnItemRecord(
                id: '$id-line',
                returnId: id,
                sourceInvoiceItemId: 'line-sale-after-receipt',
                productId: 'product',
                productName: 'Product',
                unitId: 'unit',
                quantity: const Quantity(1),
                unitCost: const Money(1400),
                unitPrice: const Money(1000),
                totalAmount: const Money(1000),
                condition: ReturnCondition.resaleable,
              ),
            ],
          );
        }

        final date = revision.createdAt.add(const Duration(milliseconds: 1));
        final before = await db.select(db.stockMovements).get();
        await returnPart('rounding-first', date);
        final firstOffset = (await db.select(db.stockMovements).get())
            .singleWhere(
              (row) =>
                  !before.contains(row) &&
                  row.quantityValue == BigInt.zero &&
                  row.inventoryValueDelta == BigInt.from(-34),
            );
        await (db.delete(
          db.stockMovements,
        )..where((row) => row.id.equals(firstOffset.id))).go();
        final firstStock = await db.select(db.stockLevels).getSingle();
        await db
            .update(db.stockLevels)
            .write(
              StockLevelsCompanion(
                inventoryValue: Value(
                  firstStock.inventoryValue! + BigInt.from(34),
                ),
              ),
            );
        final beforeSecond = await db.select(db.stockMovements).get();
        await returnPart(
          'rounding-second',
          date.add(const Duration(milliseconds: 1)),
        );
        final secondOffset = (await db.select(db.stockMovements).get())
            .singleWhere(
              (row) =>
                  !beforeSecond.contains(row) &&
                  row.quantityValue == BigInt.zero &&
                  row.inventoryValueDelta == BigInt.from(-33),
            );
        final reconciliation = getIt<HistoricalReturnCreditReconciliation>();
        Future<void> reconcilePart(String id, int expected) async {
          final quote = (await reconciliation.preview(
            merchantId: 'merchant',
            branchId: 'branch',
            returnId: id,
            returnItemId: '$id-line',
          ))!;
          expect(quote.accountingUnits, BigInt.from(expected));
          await reconciliation.post(
            merchantId: 'merchant',
            branchId: 'branch',
            returnId: id,
            returnItemId: '$id-line',
            previewId: quote.id,
            reason: 'Correct historical return inventory value',
          );
        }

        final stockBefore = await db.select(db.stockLevels).getSingle();
        if (!adjustedAtPosting) {
          await (db.delete(
            db.stockMovements,
          )..where((row) => row.id.equals(secondOffset.id))).go();
          await db
              .update(db.stockLevels)
              .write(
                StockLevelsCompanion(
                  inventoryValue: Value(
                    stockBefore.inventoryValue! + BigInt.from(33),
                  ),
                ),
              );
          await reconcilePart('rounding-second', 33);
        }
        await reconcilePart('rounding-first', 34);
        final stock = await db.select(db.stockLevels).getSingle();
        expect(stock.currentQuantityValue, stockBefore.currentQuantityValue);
        expect(
          stock.inventoryValue,
          stockBefore.inventoryValue! - BigInt.from(34),
        );
        final movements = await db.select(db.stockMovements).get();
        final backup = await BackupSerializer(db)
            .serialize(merchantId: 'merchant');
        await getIt<BackupDeserializer>().restore(backup);
        expect(await db.select(db.stockLevels).getSingle(), stock);
        expect(
          await db.select(db.stockMovements).get(),
          unorderedEquals(movements),
        );
        final stockRows = backup.data['stockMovements']!.toList();
        final laterAdjustment = stockRows.removeAt(
          stockRows.indexWhere((row) => row['id'] == secondOffset.id),
        );
        stockRows.add(laterAdjustment);
        final reordered = {...backup.data, 'stockMovements': stockRows};
        final invalid = BackupPackage.fromJson({
          'manifest': {
            ...backup.manifest.toJson(),
            'checksum': BackupPackage.computeChecksum(reordered),
          },
          'data': reordered,
        });
        await expectLater(
          getIt<BackupDeserializer>().restore(invalid),
          throwsStateError,
        );
        expect(await db.select(db.stockLevels).getSingle(), stock);
      },
    );
  }

  test(
    'owner reconciles historical return credit after a replacement purchase',
    () async {
      await enter(await createStaff(UserRole.owner));
      await seedHistoricalSaleReturn();
      final reconciliation = getIt<HistoricalReturnCreditReconciliation>();
      Future<HistoricalReturnCreditQuote?> preview() => reconciliation.preview(
        merchantId: 'merchant',
        branchId: 'branch',
        returnId: 'historical-return',
        returnItemId: 'historical-return-line',
      );
      Future<void> reconcile(HistoricalReturnCreditQuote quote) =>
          reconciliation.post(
            merchantId: 'merchant',
            branchId: 'branch',
            returnId: 'historical-return',
            returnItemId: 'historical-return-line',
            previewId: quote.id,
            reason: 'Correct historical return inventory value after a receipt',
          );

      final beforePurchase = (await preview())!;
      await receiveReplacementPurchase(createdAt: DateTime.now());
      await expectLater(reconcile(beforePurchase), throwsStateError);
      final receipt =
          await (db.select(
                db.stockMovements,
              )..where((row) => row.referenceId.equals('replacement-purchase')))
              .getSingle();
      final rollback = Object();
      await expectLater(
        db.transaction(() async {
          await (db.update(
            db.stockMovements,
          )..where((row) => row.id.equals(receipt.id))).write(
            StockMovementsCompanion(costPrice: Value(receipt.costPrice + 1)),
          );
          await expectLater(preview(), throwsStateError);
          throw rollback;
        }),
        throwsA(same(rollback)),
      );

      final quote = (await preview())!;
      expect(quote.accountingUnits, beforePurchase.accountingUnits);
      expect(quote.id, isNot(beforePurchase.id));
      await reconcile(quote);
      final stock = await db.select(db.stockLevels).getSingle();
      expect(stock.currentQuantityValue, BigInt.from(4));
      expect(stock.inventoryValue, BigInt.from(470000));
      expect(stock.averageCost, 1175);

      final backup = await BackupSerializer(db)
          .serialize(merchantId: 'merchant');
      await getIt<BackupDeserializer>().restore(backup);
      await reconcile(quote);
      expect(await db.select(db.stockLevels).getSingle(), stock);
      final movements = backup.data['stockMovements']!.toList();
      final receiptRow = movements.removeAt(
        movements.indexWhere((row) => row['id'] == receipt.id),
      );
      movements.add(receiptRow);
      final reordered = {...backup.data, 'stockMovements': movements};
      final invalid = BackupPackage.fromJson({
        'manifest': {
          ...backup.manifest.toJson(),
          'checksum': BackupPackage.computeChecksum(reordered),
        },
        'data': reordered,
      });
      await expectLater(
        getIt<BackupDeserializer>().restore(invalid),
        throwsStateError,
      );
      expect(await db.select(db.stockLevels).getSingle(), stock);

      await getIt<ReturnRepository>().cancelPurchaseInvoice(
        purchaseId: 'replacement-purchase',
        merchantId: 'merchant',
        branchId: 'branch',
        reason: 'Cancel independent replacement purchase after the adjustment',
      );
      final afterCancellation = await db.select(db.stockLevels).getSingle();
      expect(afterCancellation.currentQuantityValue, BigInt.from(2));
      expect(afterCancellation.inventoryValue, BigInt.from(150000));
      final laterBackup = await BackupSerializer(db)
          .serialize(merchantId: 'merchant');
      await getIt<BackupDeserializer>().restore(laterBackup);
      expect(await db.select(db.stockLevels).getSingle(), afterCancellation);
    },
  );

  test(
    'partial resaleable returns each reverse their share of purchase credit',
    () async {
      await enter(await createStaff(UserRole.owner));
      await receiveTaxedPurchase();
      await post(quantity: 2);
      final revisions = getIt<InvoiceRevisionRepository>();
      final quote = await revisions.previewPurchasePriceCorrection(
        target: purchaseTarget,
        itemId: 'purchase-line',
        unitPrice: const Money(750),
      );
      expect(quote.inventoryPriceCredit, Money.zero());
      expect(quote.soldCostPriceCredit, const Money(500));
      await revisions.correctPurchasePrice(
        InvoicePriceCorrection(
          id: 'partial-return-purchase-credit',
          target: purchaseTarget,
          itemId: 'purchase-line',
          unitPrice: quote.newUnitPrice,
          previousRevisionId: quote.previousRevisionId,
          previewId: quote.previewId,
          reason: 'Supplier corrected the original price',
        ),
      );
      final beforeReturns = await db.select(db.stockMovements).get();
      final returnDate = DateTime.now().add(const Duration(seconds: 1));
      for (var index = 1; index <= 2; index++) {
        final id = 'partial-return-$index';
        await getIt<ReturnRepository>().processSaleReturn(
          returnRecord: ReturnRecord(
            id: id,
            merchantId: 'merchant',
            branchId: 'branch',
            returnNumber: '',
            sourceInvoiceId: 'sale',
            returnType: ReturnType.saleReturn,
            partyId: 'customer',
            subtotal: const Money(2000),
            totalAmount: const Money(2000),
            refundMethod: RefundMethod.customerBalance,
            createdAt: returnDate.add(Duration(seconds: index)),
          ),
          items: [
            ReturnItemRecord(
              id: '$id-line',
              returnId: id,
              sourceInvoiceItemId: 'line-sale',
              productId: 'product',
              productName: 'Product',
              unitId: 'unit',
              quantity: const Quantity(1),
              unitCost: const Money(1000),
              unitPrice: const Money(2000),
              totalAmount: const Money(2000),
              condition: ReturnCondition.resaleable,
            ),
          ],
        );
      }
      final movements = await db.select(db.stockMovements).get();
      final added = movements
          .where((row) => !beforeReturns.contains(row))
          .toList();
      expect(added, hasLength(4));
      expect(
        added.where(
          (row) =>
              row.quantityValue == BigInt.one &&
              row.inventoryValueDelta == BigInt.from(100000),
        ),
        hasLength(2),
      );
      expect(
        added.where(
          (row) =>
              row.quantityValue == BigInt.zero &&
              row.inventoryValueDelta == BigInt.from(-25000),
        ),
        hasLength(2),
      );
      final stock = await db.select(db.stockLevels).getSingle();
      expect(stock.currentQuantityValue, BigInt.from(2));
      expect(stock.inventoryValue, BigInt.from(150000));
      expect(
        (await db.select(db.returnItems).get()).map(
          (row) => row.allocatedInventoryValue,
        ),
        everyElement(BigInt.from(100000)),
      );
      final backup = await BackupSerializer(db)
          .serialize(merchantId: 'merchant');
      await getIt<BackupDeserializer>().restore(backup);
      expect(await db.select(db.stockLevels).getSingle(), stock);
      expect(
        await db.select(db.stockMovements).get(),
        unorderedEquals(movements),
      );
    },
  );

  test(
    'a backdated sale amid overlapping receipts blocks a price credit',
    () async {
      await enter(await createStaff(UserRole.owner));
      await receiveTaxedPurchase();
      await post();
      await receiveReplacementPurchase();
      await post(id: 'sale-entered-after-replacement');
      final stock = await db.select(db.stockLevels).getSingle();
      final revisions = getIt<InvoiceRevisionRepository>();
      await expectLater(
        revisions.previewPurchasePriceCorrection(
          target: purchaseTarget,
          itemId: 'purchase-line',
          unitPrice: const Money(750),
        ),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'reason',
            contains('دفعات المخزون الأخرى'),
          ),
        ),
      );
      expect(await revisions.history(purchaseTarget), isEmpty);
      expect(await db.select(db.stockLevels).getSingle(), stock);
    },
  );

  test('a backdated replacement sale needs stock history review', () async {
    await enter(await createStaff(UserRole.owner));
    await receiveTaxedPurchase();
    await post();
    await post(id: 'sale-2');
    await receiveReplacementPurchase();
    await post(id: 'backdated-replacement-sale');
    final revisions = getIt<InvoiceRevisionRepository>();
    await expectLater(
      revisions.previewPurchasePriceCorrection(
        target: purchaseTarget,
        itemId: 'purchase-line',
        unitPrice: const Money(750),
      ),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          'reason',
          contains('ترتيب حركات الدفعة الجديدة'),
        ),
      ),
    );
    expect(await revisions.history(purchaseTarget), isEmpty);
  });

  test('sold stock cannot be assigned to the purchase after an intervening adjustment', () async {
    final owner = await createStaff(UserRole.owner);
    await enter(owner);
    await receiveTaxedPurchase();
    await post();
    await getIt<InventoryRepository>().adjustStock(
      branchId: 'branch',
      productId: 'product',
      actualQuantity: const Quantity(2),
      reason: 'Record additional stock from a separate source',
      userId: owner,
    );
    final stock = await db.select(db.stockLevels).getSingle();
    final revisions = getIt<InvoiceRevisionRepository>();
    await expectLater(
      revisions.previewPurchasePriceCorrection(
        target: purchaseTarget,
        itemId: 'purchase-line',
        unitPrice: const Money(750),
      ),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          'reason',
          contains('دفعات المخزون الأخرى'),
        ),
      ),
    );
    expect(await revisions.history(purchaseTarget), isEmpty);
    expect(await db.select(db.stockLevels).getSingle(), stock);
  });

  test('stock issued after preview invalidates owner approval for the purchase credit', () async {
    await createStaff(UserRole.owner, pin: '9062');
    await enter(await createStaff(UserRole.manager));
    await receiveTaxedPurchase();
    final revisions = getIt<InvoiceRevisionRepository>();
    final quote = await revisions.previewPurchasePriceCorrection(
      target: purchaseTarget,
      itemId: 'purchase-line',
      unitPrice: const Money(750),
    );
    final command = InvoicePriceCorrection(
      id: 'purchase-credit-stale',
      target: purchaseTarget,
      itemId: 'purchase-line',
      unitPrice: quote.newUnitPrice,
      previousRevisionId: quote.previousRevisionId,
      previewId: quote.previewId,
      reason: 'Supplier corrected the price',
    );
    final review = await _postingReview(() async {
      await revisions.correctPurchasePrice(command);
    });
    final approval = await approve(review);
    await post();
    final afterSale = await db.select(db.stockLevels).getSingle();
    expect(afterSale.currentQuantityValue, BigInt.one);

    await expectLater(
      revisions.correctPurchasePrice(command, approvalId: approval),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          'reason',
          contains('تغيّرت الفاتورة'),
        ),
      ),
    );
    expect(
      (await db.select(db.postingApprovals).getSingle()).consumedAtMillis,
      isNull,
    );
    expect(
      (await db.select(db.postingApprovals).getSingle()).consumedAtMillis,
      isNull,
    );
    expect(await revisions.history(purchaseTarget), isEmpty);
    expect(await db.select(db.stockLevels).getSingle(), afterSale);
    expect((await db.select(db.suppliers).getSingle()).currentBalance, 1700);
  });

  testWidgets(
    'owner previews and confirms a purchase credit from invoice details',
    (tester) async {
      await tester.runAsync(() async {
        await enter(await createStaff(UserRole.owner));
        await receiveTaxedPurchase();
      });
      await tester.pumpWidget(
        const MaterialApp(home: PurchaseDetailScreen(purchaseId: 'purchase')),
      );
      await tester.pumpAndSettle();
      final action = find.text('تخفيض سعر الوحدة');
      await tester.ensureVisible(action);
      await tester.tap(action);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'سعر الوحدة الجديد'),
        '٧٫٥',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'سبب التخفيض (مطلوب)'),
        'سعر المورد المصحح',
      );
      await tester.tap(find.text('معاينة التخفيض'));
      await tester.pumpAndSettle();
      expect(find.text('المتبقي بعد التخفيض'), findsOneWidget);
      await tester.tap(find.text('تأكيد التخفيض'));
      await tester.pumpAndSettle();
      expect(find.text('تأكيد التخفيض'), findsNothing);
      final updated = await tester.runAsync(
        () => getIt<PurchaseRepository>().getPurchaseById('purchase'),
      );
      expect(updated?.remainingAmount, const Money(1150));
    },
  );

  testWidgets(
    'owner explicitly records the difference on a paid purchase in the supplier account',
    (tester) async {
      await tester.runAsync(() async {
        await enter(await createStaff(UserRole.owner));
        await receiveTaxedPurchase(paid: 2200);
      });
      await tester.pumpWidget(
        const MaterialApp(home: PurchaseDetailScreen(purchaseId: 'purchase')),
      );
      await tester.pumpAndSettle();
      final action = find.text('تخفيض سعر الوحدة');
      await tester.ensureVisible(action);
      await tester.tap(action);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'سعر الوحدة الجديد'),
        '٧٫٥',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'سبب التخفيض (مطلوب)'),
        'فرق سعر من المورد',
      );
      final choice = find.widgetWithText(
        CheckboxListTile,
        'إضافة الفرق إلى حساب المورد',
      );
      expect(tester.widget<CheckboxListTile>(choice).value, isFalse);
      await tester.ensureVisible(choice);
      await tester.tap(choice);
      await tester.pumpAndSettle();
      final preview = find.text('معاينة التخفيض');
      await tester.ensureVisible(preview);
      await tester.tap(preview);
      await tester.pumpAndSettle();
      expect(find.text('المضاف إلى حساب المورد'), findsOneWidget);
      await tester.tap(find.text('تأكيد التخفيض'));
      await tester.pumpAndSettle();
      final updated = await tester.runAsync(
        () => getIt<PurchaseRepository>().getPurchaseById('purchase'),
      );
      expect(updated?.supplierBalanceCredit, const Money(550));
    },
  );

  testWidgets('owner selects the receiving bank for a paid purchase refund', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await enter(await createStaff(UserRole.owner));
      await receiveTaxedPurchase(paid: 2200);
    });
    await tester.pumpWidget(
      const MaterialApp(home: PurchaseDetailScreen(purchaseId: 'purchase')),
    );
    await tester.pumpAndSettle();
    final correction = find.text('تخفيض سعر الوحدة');
    await tester.ensureVisible(correction);
    await tester.tap(correction);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'سعر الوحدة الجديد'),
      '٧٫٥',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'سبب التخفيض (مطلوب)'),
      'استرداد فرق السعر',
    );
    final refund = find.text('استرداد الفرق من المورد');
    await tester.ensureVisible(refund);
    await tester.tap(refund);
    await tester.pumpAndSettle();
    final account = find.byType(DropdownButtonFormField<String>);
    await tester.ensureVisible(account);
    await tester.tap(account);
    await tester.pumpAndSettle();
    await tester.tap(find.text('bank (حساب بنكي)').last);
    await tester.pumpAndSettle();
    final preview = find.text('معاينة التخفيض');
    await tester.ensureVisible(preview);
    await tester.tap(preview);
    await tester.pumpAndSettle();
    expect(find.text('المستلم في bank'), findsOneWidget);
    await tester.tap(find.text('تأكيد التخفيض'));
    await tester.pumpAndSettle();
    final invoice = await tester.runAsync(
      () => getIt<PurchaseRepository>().getPurchaseById('purchase'),
    );
    expect(invoice?.priceRefundAmount, const Money(550));
  });

  test('corrections enforce scope and role and protect revised purchases from voiding', () async {
    final owner = await createStaff(UserRole.owner);
    final cashier = await createStaff(UserRole.cashier);
    final viewer = await createStaff(UserRole.viewer);
    await enter(cashier);
    await post();
    final repository = getIt<InvoiceRevisionRepository>();
    await expectLater(
      repository.correctNotes(firstCorrection),
      throwsStateError,
    );
    expect(await repository.history(saleTarget), isEmpty);
    await expectLater(
      repository.history(
        const InvoiceRevisionTarget(
          kind: InvoiceKind.sale,
          invoiceId: 'sale',
          merchantId: 'merchant',
          branchId: 'other',
        ),
      ),
      throwsStateError,
    );

    await enter(owner);
    await db
        .into(db.suppliers)
        .insert(
          SuppliersCompanion.insert(
            id: 'supplier',
            merchantId: 'merchant',
            branchId: const Value('branch'),
            name: 'Supplier',
          ),
        );
    await db
        .into(db.purchases)
        .insert(
          PurchasesCompanion.insert(
            id: 'sale',
            merchantId: 'merchant',
            branchId: 'branch',
            invoiceNumber: 'P-1',
            supplierId: 'supplier',
            subtotal: 900,
            totalAmount: 900,
          ),
        );
    const purchase = InvoiceRevisionTarget(
      kind: InvoiceKind.purchase,
      invoiceId: 'sale',
      merchantId: 'merchant',
      branchId: 'branch',
    );
    await repository.correctNotes(
      const InvoiceNoteCorrection(
        id: 'purchase-revision',
        target: purchase,
        previousRevisionId: null,
        notes: 'Received at side entrance',
        reason: 'Recording delivery location',
      ),
    );
    expect(await repository.history(saleTarget), isEmpty);
    expect((await repository.history(purchase)).single.actorId, owner);
    await expectLater(
      getIt<ReturnRepository>().cancelPurchaseInvoice(
        purchaseId: purchase.invoiceId,
        merchantId: purchase.merchantId,
        branchId: purchase.branchId,
        reason: 'Duplicate',
      ),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          'reason',
          contains('تصحيح'),
        ),
      ),
    );
    expect((await db.select(db.purchases).getSingle()).status, 'received');
    await enter(viewer);
    expect((await repository.history(purchase)).single.actorId, owner);
    await (db.update(db.users)..where((row) => row.id.equals(viewer))).write(
      const UsersCompanion(isActive: Value(false)),
    );
    await expectLater(repository.history(purchase), throwsStateError);
  });

  test(
    'backup restore preserves revision history and rejects broken links',
    () async {
      await enter(await createStaff(UserRole.owner));
      await post(notes: 'Original note');
      final repository = getIt<InvoiceRevisionRepository>();
      await repository.correctNotes(firstCorrection);
      await repository.correctNotes(secondCorrection);
      final backup = await BackupSerializer(db)
          .serialize(merchantId: 'merchant');
      await db.delete(db.invoiceRevisions).go();
      await getIt<BackupDeserializer>().restore(backup);
      expect((await repository.history(saleTarget)).map((row) => row.id), [
        'revision-2',
        'revision-1',
      ]);
      final damaged = {
        ...backup.data,
        'invoiceRevisions': [
          for (final row in backup.data['invoiceRevisions']!)
            if (row['id'] == 'revision-2')
              {...row, 'previousRevisionId': 'wrong'}
            else
              row,
        ],
      };
      final tampered = BackupPackage.fromJson({
        'manifest': {
          ...backup.manifest.toJson(),
          'checksum': BackupPackage.computeChecksum(damaged),
        },
        'data': damaged,
      });
      await expectLater(
        getIt<BackupDeserializer>().restore(tampered),
        throwsStateError,
      );
      expect((await repository.history(saleTarget)).map((row) => row.id), [
        'revision-2',
        'revision-1',
      ]);
    },
  );

  test('only the current owner can restore a backup and it excludes unused approvals', () async {
    final owner = await createStaff(UserRole.owner, pin: '1506');
    await createStaff(UserRole.manager, pin: '9062');
    final cashier = await createStaff(UserRole.cashier);
    await enter(cashier);
    final id = await approve(await reviewFor());

    final backup = await BackupSerializer(db).serialize(merchantId: 'merchant');
    expect(backup.data, isNot(contains('postingApprovals')));
    final restore = getIt<BackupDeserializer>().restore;
    await expectLater(restore(backup), throwsStateError);
    getIt<StaffAuthService>().lockSession();
    await expectLater(restore(backup), throwsStateError);
    expect((await db.select(db.postingApprovals).getSingle()).id, id);
    await enter(owner, pin: '1506');
    await restore(backup);

    expect(await db.select(db.postingApprovals).get(), isEmpty);
    expect((await db.select(db.approvalRequests).getSingle()).id, id);
    await enter(cashier);
    await expectLater(post(discount: 180, approvalId: id), throwsStateError);
    expect(await db.select(db.sales).get(), isEmpty);
  });

  test('expired and revised policy approvals leave no postings', () async {
    await createStaff(UserRole.manager, pin: '9062');
    await enter(await createStaff(UserRole.cashier));
    final id = await approve(await reviewFor());
    await (db.update(
      db.postingApprovals,
    )..where((grant) => grant.id.equals(id))).write(
      PostingApprovalsCompanion(
        expiresAtMillis: Value(DateTime.now().millisecondsSinceEpoch - 1),
      ),
    );
    await expectLater(post(discount: 180, approvalId: id), throwsStateError);

    final policies = PolicyRepositoryImpl(db);
    final policy = await policies.getPolicyForRole(
      merchantId: 'merchant',
      role: UserRole.cashier,
    );
    await policies.savePolicy(policy);
    final unexpired = await approve(await reviewFor());
    // Saving identical values still advances the policy revision.
    await policies.savePolicy(policy);
    await expectLater(
      post(discount: 180, approvalId: unexpired),
      throwsStateError,
    );
    expect(await db.select(db.sales).get(), isEmpty);
    expect(await db.select(db.syncOutbox).get(), isEmpty);
  });

  test(
    'a failed sale rolls back approval consumption, allowing a retry',
    () async {
      await createStaff(UserRole.manager, pin: '9062');
      await enter(await createStaff(UserRole.cashier));
      final id = await approve(await reviewFor());
      await db.delete(db.customers).go();
      await expectLater(post(discount: 180, approvalId: id), throwsStateError);
      expect(
        (await db.select(db.postingApprovals).getSingle()).consumedAtMillis,
        isNull,
      );
      expect(await db.select(db.syncOutbox).get(), isEmpty);
      await seedCustomer();
      expect(await post(discount: 180, approvalId: id), 'sale');
    },
  );

  test('manager limit and emergency reason are enforced inside the approval service', () async {
    await createStaff(UserRole.manager, pin: '9062');
    await enter(await createStaff(UserRole.cashier));
    final ownerReview = await reviewFor(discount: 220);
    expect(ownerReview.requiredRole, UserRole.owner);
    await expectLater(approve(ownerReview), throwsStateError);

    final policies = PolicyRepositoryImpl(db);
    final managerPolicy = await policies.getPolicyForRole(
      merchantId: 'merchant',
      role: UserRole.manager,
    );
    await policies.savePolicy(
      managerPolicy.copyWith(emergencyManagerCapPercent: 12),
    );
    final emergency = await reviewFor(discount: 220);
    expect(emergency.emergency, isTrue);
    await expectLater(approve(emergency), throwsStateError);
    final id = await approve(emergency, reason: 'Customer service');
    expect(await post(discount: 220, approvalId: id), 'sale');
    expect(
      (await db.select(db.approvalRequests).getSingle()).status,
      'emergencyOverride',
    );
    final sync = await db.select(db.syncOutbox).get();
    expect(
      sync.map((event) => event.entityType),
      containsAll(['approval_request', 'posting_bundle']),
    );
  });

  test(
    'a Viewer and a cashier without the correct branch cannot post a sale',
    () async {
      await db
          .into(db.branches)
          .insert(
            BranchesCompanion.insert(
              id: 'other',
              merchantId: 'merchant',
              branchCode: 'O',
              name: 'Other branch',
            ),
          );
      await enter(await createStaff(UserRole.viewer));
      await expectLater(post(), throwsStateError);
      await enter(await createStaff(UserRole.cashier));
      await expectLater(post(branchId: 'other'), throwsStateError);
      expect(await db.select(db.sales).get(), isEmpty);
    },
  );

  test('checkout attaches the verified worker and device, including after rejected identity mismatches', () async {
    final id = await createStaff(UserRole.cashier);
    await enter(id);
    final auth = getIt<StaffAuthService>();
    final previousSession = auth.activeSession!.id;
    await expectLater(post(actorId: 'other-staff'), throwsStateError);
    await expectLater(post(deviceId: 'other-device'), throwsStateError);
    auth.lockSession();
    await expectLater(post(), throwsStateError);
    expect(await auth.unlockSession('2481'), isTrue);
    expect(auth.activeSession!.id, isNot(previousSession));
    expect(await post(), 'sale');
    final sale = await db.select(db.sales).getSingle();
    expect(sale.cashierId, id);
    expect(sale.deviceId, 'device');
  });

  test(
    'locking during a gateway write rolls back the document and outbox',
    () async {
      await enter(await createStaff(UserRole.cashier));
      final started = Completer<void>();
      final resume = Completer<void>();
      final result = getIt<PostingGateway>().post(
        const PostingRequest(
          transactionId: 'txn',
          action: saleCheckoutAction,
          payloadHash: 'synthetic',
          checkoutTerms: CheckoutApprovalTerms(
            documentRevision: '1',
            amountMinor: 0,
            currency: 'EGP',
            catalogGrossMinor: 0,
            discountMinor: 0,
          ),
        ),
        (context) async {
          await context.allocateDocumentNumber(
            documentType: 'sale',
            documentId: 'invoice',
          );
          started.complete();
          await resume.future;
          return const PostingCommit(effects: {});
        },
      );
      final rejected = expectLater(result, throwsStateError);
      await started.future.timeout(const Duration(seconds: 5));
      getIt<StaffAuthService>().lockSession();
      resume.complete();
      await rejected;
      expect(await db.select(db.issuedDocumentNumbers).get(), isEmpty);
      expect(await db.select(db.postingReceipts).get(), isEmpty);
      expect(await db.select(db.syncOutbox).get(), isEmpty);
    },
  );

  test(
    'manager PIN review is scoped and preserves the cashier session',
    () async {
      final cashier = await createStaff(UserRole.cashier);
      final manager = await createStaff(UserRole.manager, pin: '9062');
      await enter(cashier);
      final auth = getIt<StaffAuthService>();
      final current = auth.activeSession;
      expect(
        (await auth.verifyOverridePin(merchantId: 'merchant', pin: '9062'))?.id,
        manager,
      );
      expect(auth.activeSession, same(current));
      expect(auth.activeUser?.id, cashier);

      await createStaff(UserRole.owner, pin: '9062');
      expect(
        await auth.verifyOverridePin(merchantId: 'merchant', pin: '9062'),
        isNull,
      );
      expect(auth.activeSession, same(current));
    },
  );

  test(
    'staff PIN changes require an unlocked owner from the same branch',
    () async {
      final cashier = await createStaff(UserRole.cashier);
      final owner = await createStaff(UserRole.owner, pin: '1506');
      final staff = getIt<StaffRepository>();
      await expectLater(
        staff.setStaffPin(id: cashier, newPin: '3031'),
        throwsStateError,
      );
      await enter(cashier);
      await expectLater(
        staff.setStaffPin(id: cashier, newPin: '3031'),
        throwsStateError,
      );
      await enter(owner, pin: '1506');
      await staff.setStaffPin(id: cashier, newPin: '3031');
      expect(await staff.verifyStaffPin(id: cashier, pin: '3031'), isTrue);
    },
  );

  // Readiness review 2026-12-26: money operations must pass the same gates
  // whether they are reached from a screen or from a repository directly.
  group('money protection boundaries', () {
    const transferAmount = Money(2500);

    Future<void> seedTransferAccounts() async {
      await seedExpenseAccount('source');
      await seedExpenseAccount('target');
    }

    Future<void> setRestoreLock() => db
        .into(db.syncMeta)
        .insertOnConflictUpdate(
          SyncMetaCompanion.insert(
            key: 'restore_reconciliation_required',
            value: 'true',
            updatedAt: DateTime.now(),
          ),
        );

    Future<void> expectTransferAccountsUntouched() async {
      for (final id in ['source', 'target']) {
        final account = await (db.select(
          db.moneyAccounts,
        )..where((row) => row.id.equals(id))).getSingle();
        expect(account.currentBalance, 100000, reason: '$id balance moved');
      }
      expect(await db.select(db.moneyTransfers).get(), isEmpty);
      expect(
        await (db.select(
          db.moneyAccountMovements,
        )..where((row) => row.kind.equals('transfer'))).get(),
        isEmpty,
      );
      expect(await db.select(db.postingReceipts).get(), isEmpty);
      expect(await db.select(db.syncOutbox).get(), isEmpty);
    }

    Future<void> transfer(
      PartyRepository parties, {
      String transactionId = 'audit-transfer',
    }) => parties.transferMoney(
      merchantId: 'merchant',
      branchId: 'branch',
      fromAccountId: 'source',
      toAccountId: 'target',
      amount: transferAmount,
      transactionId: transactionId,
    );

    /// A party repository whose gateway checks a real signed device licence.
    Future<PartyRepository> licensedParties(
      Map<String, dynamic> licence,
    ) async {
      final key = TestLicenceKey();
      final store = InMemoryDeviceLicenceStore();
      await store.save(
        StoredDeviceCredentials(
          licenceToken: key.sign(licence),
          deviceToken: 'device-token',
          production: true,
        ),
      );
      return PartyRepositoryImpl(
        db,
        postingGateway: PostingGateway(
          db,
          LocalPostingAuthorizer(
            db,
            getIt<StaffAuthService>(),
            getIt<LocalPostingApprovals>(),
            licenceStore: store,
            licenceVerifier: key.verifier,
          ),
        ),
      );
    }

    test('a transfer during restore reconciliation is refused without moving funds', () async {
      await enter(await createStaff(UserRole.owner));
      await seedTransferAccounts();
      await setRestoreLock();
      await expectLater(
        transfer(getIt<PartyRepository>()),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('المصالحة السحابية'),
          ),
        ),
      );
      await expectTransferAccountsUntouched();
    });

    test('a transfer after the device licence expired is refused without moving funds', () async {
      await enter(await createStaff(UserRole.owner));
      await seedTransferAccounts();
      final yesterday = DateTime.now().toUtc().subtract(
        const Duration(days: 1),
      );
      final parties = await licensedParties(
        licencePayload(
          merchantId: 'merchant',
          branchId: 'branch',
          deviceId: 'device',
          writerId: 'writer-1',
          writerEpoch: 1,
          validUntil: yesterday,
          graceUntil: yesterday,
        ),
      );
      await expectLater(
        transfer(parties),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('انتهت صلاحية'),
          ),
        ),
      );
      await expectTransferAccountsUntouched();
    });

    test(
      'a transfer from an owner pairing device is refused without moving funds',
      () async {
        await enter(await createStaff(UserRole.owner));
        await seedTransferAccounts();
        final parties = await licensedParties(
          licencePayload(
            merchantId: 'merchant',
            branchId: 'branch',
            deviceId: 'device',
            role: 'owner',
          ),
        );
        await expectLater(
          transfer(parties),
          throwsA(
            isA<StateError>().having(
              (e) => e.message,
              'message',
              contains('جهاز اقتران المالك'),
            ),
          ),
        );
        await expectTransferAccountsUntouched();
      },
    );

    test('a cashier cannot transfer funds', () async {
      await enter(await createStaff(UserRole.cashier));
      await seedTransferAccounts();
      await expectLater(transfer(getIt<PartyRepository>()), throwsStateError);
      await expectTransferAccountsUntouched();
    });

    test('a transfer requires a signed-in staff session', () async {
      await seedTransferAccounts();
      await expectLater(transfer(getIt<PartyRepository>()), throwsStateError);
      await expectTransferAccountsUntouched();
    });

    test('a healthy transfer posts two equal opposite legs once with the real actor and one event', () async {
      final owner = await createStaff(UserRole.owner);
      await enter(owner);
      final session = getIt<StaffAuthService>().activeSession!;
      await seedTransferAccounts();
      final parties = getIt<PartyRepository>();
      Future<void> transferOk({Money amount = transferAmount}) =>
          parties.transferMoney(
            merchantId: 'merchant',
            branchId: 'branch',
            fromAccountId: 'source',
            toAccountId: 'target',
            amount: amount,
            transactionId: 'transfer-ok',
            referenceNumber: 'REF-1',
            notes: 'Bank deposit',
          );

      await transferOk();
      // The response was lost: the same transfer is submitted again.
      await transferOk();
      // Edited content under the same identity is refused.
      await expectLater(
        transferOk(amount: const Money(2600)),
        throwsStateError,
      );

      final legs = await (db.select(
        db.moneyAccountMovements,
      )..where((row) => row.transactionId.equals('transfer-ok'))).get();
      expect(legs, hasLength(2));
      expect(
        legs.map((leg) => leg.signedAmount),
        unorderedEquals([-2500, 2500]),
      );
      expect(
        legs.every(
          (leg) =>
              leg.kind == 'transfer' &&
              leg.currency == 'EGP' &&
              leg.actorId == owner &&
              leg.deviceId == 'device' &&
              leg.sessionId == session.id,
        ),
        isTrue,
      );
      expect(
        (await (db.select(
          db.moneyAccounts,
        )..where((row) => row.id.equals('source'))).getSingle()).currentBalance,
        97500,
      );
      expect(
        (await (db.select(
          db.moneyAccounts,
        )..where((row) => row.id.equals('target'))).getSingle()).currentBalance,
        102500,
      );
      expect(await db.select(db.moneyTransfers).get(), hasLength(1));

      final receipt = await db.select(db.postingReceipts).getSingle();
      expect(receipt.action, moneyTransferAction);
      expect(receipt.actorId, owner);
      final events = await db.select(db.syncOutbox).get();
      expect(events, hasLength(1));
      expect(events.single.entityType, postingBundleEntityType);
      final bundle = jsonDecode(events.single.payload) as Map<String, dynamic>;
      expect(bundle['action'], moneyTransferAction);
      expect(bundle['actor_id'], owner);
      final effects = bundle['effects'] as Map<String, dynamic>;
      expect(effects['money_transfer'], containsPair('amount', 2500));
      expect(effects['money_account_movements'], hasLength(2));

      final audit = await (db.select(
        db.auditLogs,
      )..where((row) => row.entityId.equals('transfer-ok'))).get();
      expect(
        audit.map((row) => row.action),
        unorderedEquals([moneyTransferAction, 'money_transferred']),
      );
      expect(audit.every((row) => row.userId == owner), isTrue);
    });

    PartyTransaction voucher(
      String id,
      PartyType partyType,
      Money amount, {
      String? referenceId,
    }) => PartyTransaction(
      id: id,
      merchantId: 'merchant',
      branchId: 'branch',
      partyId: partyType == PartyType.customer ? 'customer' : 'supplier',
      partyType: partyType,
      transactionType: partyType == PartyType.customer
          ? PartyTransactionType.paymentCollection
          : PartyTransactionType.paymentSettlement,
      amount: amount,
      direction: partyType == PartyType.customer
          ? TransactionDirection.credit
          : TransactionDirection.debit,
      moneyAccountId: 'bank',
      referenceId: referenceId,
    );

    Future<Money> bankBalance() async => Money(
      (await (db.select(
        db.moneyAccounts,
      )..where((row) => row.id.equals('bank'))).getSingle()).currentBalance,
    );

    Future<List<Map<String, dynamic>>> postedBundles() async {
      final rows =
          await (db.select(db.syncOutbox)..orderBy([
                (row) => OrderingTerm.asc(row.createdAt),
                (row) => OrderingTerm.asc(row.rowId),
              ]))
              .get();
      return [
        for (final row in rows) jsonDecode(row.payload) as Map<String, dynamic>,
      ];
    }

    test('a customer receipt during restore reconciliation is refused without moving funds', () async {
      await enter(await createStaff(UserRole.owner));
      await seedExpenseAccount('bank');
      await setRestoreLock();
      await expectLater(
        getIt<PartyRepository>().recordPartyTransaction(
          voucher('locked-receipt', PartyType.customer, const Money(2500)),
        ),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('المصالحة السحابية'),
          ),
        ),
      );
      expect(await db.select(db.partyTransactions).get(), isEmpty);
      expect(await db.select(db.moneyAccountMovements).get(), isEmpty);
      expect(await db.select(db.postingReceipts).get(), isEmpty);
      expect(await db.select(db.syncOutbox).get(), isEmpty);
      expect(await bankBalance(), const Money(100000));
    });

    test(
      'a customer receipt posts once with the real actor and one event',
      () async {
        final cashier = await createStaff(UserRole.cashier);
        await enter(cashier);
        final session = getIt<StaffAuthService>().activeSession!;
        await seedExpenseAccount('bank');
        final parties = getIt<PartyRepository>();
        final collected = voucher(
          'receipt-1',
          PartyType.customer,
          const Money(2500),
        );
        Future<void> collect() => parties.recordPartyTransaction(collected);

        await collect();
        // The response was lost: the identical voucher is submitted again.
        await collect();
        // A different voucher under the same reference is refused.
        await expectLater(
          parties.recordPartyTransaction(
            voucher('receipt-1', PartyType.customer, const Money(2600)),
          ),
          throwsStateError,
        );

        final legs = await (db.select(
          db.moneyAccountMovements,
        )..where((row) => row.transactionId.equals('receipt-1'))).get();
        expect(legs, hasLength(1));
        expect(legs.single.signedAmount, 2500);
        expect(legs.single.kind, 'customer_receipt');
        expect(legs.single.actorId, cashier);
        expect(legs.single.deviceId, 'device');
        expect(legs.single.sessionId, session.id);
        expect(await db.select(db.partyTransactions).get(), hasLength(1));
        expect(await bankBalance(), const Money(102500));
        final customer = await (db.select(
          db.customers,
        )..where((row) => row.id.equals('customer'))).getSingle();
        expect(customer.currentBalance, -2500);
        final receipts = await db.select(db.postingReceipts).get();
        expect(receipts.single.action, customerReceiptAction);
        expect(receipts.single.actorId, cashier);
        final bundles = await postedBundles();
        expect(bundles, hasLength(1));
        expect(bundles.single['action'], customerReceiptAction);
        final effects = bundles.single['effects'] as Map<String, dynamic>;
        expect(effects['money_account_movements'], hasLength(1));
        expect(effects['party_transaction'], isA<Map>());
      },
    );

    test('a cashier may register and clear a customer cheque but never a supplier cheque', () async {
      await db
          .into(db.suppliers)
          .insert(
            SuppliersCompanion.insert(
              id: 'supplier',
              merchantId: 'merchant',
              branchId: const Value('branch'),
              name: 'Supplier',
            ),
          );
      await seedExpenseAccount('bank');
      await enter(await createStaff(UserRole.cashier));
      final parties = getIt<PartyRepository>();
      const cheque = Money(4000);

      final customerCheque = voucher(
        'cheque-c',
        PartyType.customer,
        cheque,
        referenceId: 'CH-1001',
      );
      await parties.registerCheque(customerCheque);
      // A lost response replayed: still one cheque.
      await parties.registerCheque(customerCheque);
      await expectLater(
        parties.registerCheque(
          voucher(
            'cheque-s',
            PartyType.supplier,
            cheque,
            referenceId: 'CH-1002',
          ),
        ),
        throwsStateError,
      );
      expect(await db.select(db.paymentCheques).get(), hasLength(1));

      await parties.clearCheque(
        merchantId: 'merchant',
        branchId: 'branch',
        chequeId: 'cheque-c',
      );
      await parties.clearCheque(
        merchantId: 'merchant',
        branchId: 'branch',
        chequeId: 'cheque-c',
      );
      var row = await db.select(db.paymentCheques).getSingle();
      expect(row.status, 'cleared');
      expect(await bankBalance(), const Money(104000));

      await parties.reverseCheque(
        merchantId: 'merchant',
        branchId: 'branch',
        chequeId: 'cheque-c',
      );
      await parties.reverseCheque(
        merchantId: 'merchant',
        branchId: 'branch',
        chequeId: 'cheque-c',
      );
      row = await db.select(db.paymentCheques).getSingle();
      expect(row.status, 'reversed');
      // Clearance in and reversal out cancel exactly.
      expect(await bankBalance(), const Money(100000));
      final customer = await (db.select(
        db.customers,
      )..where((c) => c.id.equals('customer'))).getSingle();
      expect(customer.currentBalance, 0);

      final receipts = await db.select(db.postingReceipts).get();
      expect(
        receipts.map((receipt) => receipt.action),
        unorderedEquals([
          chequePostingAction('register', customer: true),
          chequePostingAction('clearance', customer: true),
          chequePostingAction('reversal', customer: true),
        ]),
      );
      final bundles = await postedBundles();
      expect(bundles, hasLength(3));
      final clearance = bundles[1]['effects'] as Map<String, dynamic>;
      expect(clearance['payment_cheque'], isA<Map>());
      expect(clearance['money_account_movements'], hasLength(1));

      // Cancelling a cheque is a write too: a viewer may no longer do it.
      await parties.registerCheque(
        voucher('cheque-2', PartyType.customer, cheque, referenceId: 'CH-1003'),
      );
      await enter(await createStaff(UserRole.viewer, pin: '7402'), pin: '7402');
      await expectLater(
        parties.cancelCheque(
          merchantId: 'merchant',
          branchId: 'branch',
          chequeId: 'cheque-2',
        ),
        throwsStateError,
      );
      row = await (db.select(
        db.paymentCheques,
      )..where((c) => c.id.equals('cheque-2'))).getSingle();
      expect(row.status, 'pending');
    });

    test('a funded new money account is one posting and an unfunded one is a plain write', () async {
      await enter(await createStaff(UserRole.owner));
      final parties = getIt<PartyRepository>();
      MoneyAccount account(String id, Money opening) => MoneyAccount(
        id: id,
        merchantId: 'merchant',
        branchId: 'branch',
        name: id,
        type: MoneyAccountType.bank,
        openingBalance: opening,
      );

      await parties.saveMoneyAccount(account('vault', const Money(7000)));
      await parties.saveMoneyAccount(account('empty', Money.zero()));
      final receipts = await db.select(db.postingReceipts).get();
      expect(receipts.single.action, moneyAccountOpenAction);
      expect(await db.select(db.syncOutbox).get(), hasLength(1));
      expect(
        (await parties.getMoneyAccountById('vault'))!.currentBalance,
        const Money(7000),
      );

      // Saving the same funded account again never posts the opening twice.
      await parties.saveMoneyAccount(account('vault', const Money(7000)));
      final openings =
          await (db.select(db.moneyAccountMovements)..where(
                (row) =>
                    row.accountId.equals('vault') & row.kind.equals('opening'),
              ))
              .get();
      expect(openings, hasLength(1));
      expect(await db.select(db.postingReceipts).get(), hasLength(1));
    });

    test('stock changes pass the same gates as money postings', () async {
      final owner = await createStaff(UserRole.owner);
      await enter(owner);
      await (db.update(db.products)..where((row) => row.id.equals('product')))
          .write(const ProductsCompanion(trackStock: Value(true)));
      await db
          .into(db.stockLevels)
          .insert(
            StockLevelsCompanion.insert(
              id: 'level',
              merchantId: 'merchant',
              branchId: 'branch',
              productId: 'product',
              currentQuantityValue: BigInt.from(40),
              quantityScale: const Value(1),
              averageCost: const Value(1000),
            ),
          );
      final inventory = getIt<InventoryRepository>();
      Future<StockMovement> adjust(String reason) => inventory.adjustStock(
        branchId: 'branch',
        productId: 'product',
        actualQuantity: const Quantity(35),
        reason: reason,
        userId: owner,
      );

      // A cashier may see stock but never adjust it.
      await enter(await createStaff(UserRole.cashier));
      await expectLater(adjust('cashier'), throwsStateError);
      expect(await db.select(db.stockMovements).get(), isEmpty);

      // During restore reconciliation nothing moves.
      await enter(owner);
      await setRestoreLock();
      await expectLater(
        adjust('locked'),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('المصالحة السحابية'),
          ),
        ),
      );
      expect(await db.select(db.stockMovements).get(), isEmpty);
      expect(await db.select(db.postingReceipts).get(), isEmpty);
      expect(await db.select(db.syncOutbox).get(), isEmpty);

      // Healthy: an adjustment and a damage report, each one event carrying
      // the staff member who posted it and no second queue row.
      await (db.delete(db.syncMeta)
            ..where((row) => row.key.equals('restore_reconciliation_required')))
          .go();
      await adjust('physical count');
      await inventory.recordDamage(
        branchId: 'branch',
        productId: 'product',
        damagedQuantity: const Quantity(2),
        reason: 'torn bolt',
        userId: owner,
      );
      final level = await (db.select(
        db.stockLevels,
      )..where((row) => row.id.equals('level'))).getSingle();
      expect(level.currentQuantityValue, BigInt.from(33));
      final receipts = await db.select(db.postingReceipts).get();
      expect(
        receipts.map((receipt) => receipt.action),
        everyElement(stockMovementAction),
      );
      expect(receipts.every((receipt) => receipt.actorId == owner), isTrue);
      final bundles = await postedBundles();
      expect(bundles, hasLength(2));
      expect(
        (bundles.first['effects'] as Map<String, dynamic>)['stock_level'],
        isA<Map>(),
      );
      expect(await db.select(db.stockMovements).get(), hasLength(2));
    });

    test('a cashier purchase receipt is refused without touching stock, supplier or cash', () async {
      await enter(await createStaff(UserRole.cashier));
      await expectLater(receiveTaxedPurchase(), throwsStateError);

      expect(await db.select(db.purchases).get(), isEmpty);
      expect(await db.select(db.purchaseItems).get(), isEmpty);
      expect(await db.select(db.purchasePayments).get(), isEmpty);
      expect(await db.select(db.stockMovements).get(), isEmpty);
      expect(await db.select(db.stockLevels).get(), isEmpty);
      expect((await db.select(db.suppliers).getSingle()).currentBalance, 0);
      expect(
        (await (db.select(
          db.moneyAccounts,
        )..where((row) => row.id.equals('bank'))).getSingle()).currentBalance,
        100000,
      );
      expect(
        await (db.select(
          db.moneyAccountMovements,
        )..where((row) => row.kind.equals('purchase'))).get(),
        isEmpty,
      );
      expect(await db.select(db.postingReceipts).get(), isEmpty);
      expect(await db.select(db.syncOutbox).get(), isEmpty);
    });

    test('every role gets the same purchase answer from the screen rule and the repository', () async {
      await seedExpenseAccount('bank');
      await (db.update(db.products)..where((row) => row.id.equals('product')))
          .write(const ProductsCompanion(trackStock: Value(true)));
      final date = DateTime(2026, 11, 19);
      for (final role in UserRole.values) {
        final pin = '53${role.index}7';
        await enter(await createStaff(role, pin: pin), pin: pin);
        final allowed =
            role == UserRole.owner ||
            role == UserRole.manager ||
            role == UserRole.accountant;
        expect(
          getIt<StaffAccessAuthorizer>().canAccess(
            AppCapability.createPurchase,
          ),
          allowed,
          reason: '${role.name} screen rule',
        );
        final id = 'purchase-${role.name}';
        Future<void> receive() => getIt<PurchaseRepository>().receivePurchase(
          purchase: PurchaseInvoice(
            id: id,
            merchantId: 'merchant',
            branchId: 'branch',
            invoiceNumber: 'P-1',
            supplierId: 'supplier-$id',
            subtotal: const Money(2000),
            taxAmount: const Money(200),
            totalAmount: const Money(2200),
            paidAmount: const Money(500),
            remainingAmount: const Money(1700),
            paymentStatus: PurchasePaymentStatus.partiallyPaid,
            createdAt: date,
            updatedAt: date,
          ),
          items: [
            PurchaseItem(
              id: 'line-$id',
              purchaseId: id,
              productId: 'product',
              productName: 'Product',
              unitId: 'unit',
              unitName: 'Unit',
              quantity: const Quantity(2),
              unitCost: const Money(1000),
              totalCost: const Money(2000),
              taxRule: const InvoiceTaxRule(
                mode: InvoiceTaxMode.exclusive,
                rateBasisPoints: 1000,
              ),
              createdAt: date,
            ),
          ],
          payments: [
            PurchasePayment(
              id: 'payment-$id',
              merchantId: 'merchant',
              branchId: 'branch',
              purchaseId: id,
              moneyAccountId: 'bank',
              amount: const Money(500),
              paymentMethod: PaymentMethod.bankTransfer,
              createdAt: date,
            ),
          ],
        );
        Future<void> seedSupplier() => db
            .into(db.suppliers)
            .insert(
              SuppliersCompanion.insert(
                id: 'supplier-$id',
                merchantId: 'merchant',
                branchId: const Value('branch'),
                name: 'Supplier $id',
              ),
            );
        if (allowed) {
          await seedSupplier();
          await receive();
          expect(
            await (db.select(
              db.purchases,
            )..where((row) => row.id.equals(id))).getSingleOrNull(),
            isNotNull,
            reason: '${role.name} may receive purchases',
          );
        } else {
          await seedSupplier();
          await expectLater(
            receive(),
            throwsStateError,
            reason: '${role.name} repository rule',
          );
          expect(
            await (db.select(
              db.purchases,
            )..where((row) => row.id.equals(id))).getSingleOrNull(),
            isNull,
          );
          expect(
            await (db.select(
              db.postingReceipts,
            )..where((row) => row.transactionId.equals(id))).get(),
            isEmpty,
          );
          expect(
            await (db.select(
              db.syncOutbox,
            )..where((row) => row.entityId.equals(id))).get(),
            isEmpty,
          );
        }
      }
    });

    test(
      'posting actions follow the capability matrix for every role',
      () async {
        const checkout = CheckoutApprovalTerms(
          documentRevision: 'revision',
          amountMinor: 1,
          currency: 'EGP',
          catalogGrossMinor: 1,
          discountMinor: 0,
        );
        const expense = ExpenseApprovalTerms(
          documentRevision: 'revision',
          amountMinor: 1,
          currency: 'EGP',
          categoryName: 'rent',
        );
        const shiftClose = ShiftCloseApprovalTerms(
          documentRevision: 'revision',
          amountMinor: 0,
          currency: 'EGP',
        );
        const refund = ReturnApprovalTerms(
          documentRevision: 'revision',
          amountMinor: 1,
          currency: 'EGP',
          description: 'return',
        );
        PostingRequest request(String action, {PostingApprovalTerms? terms}) =>
            PostingRequest(
              transactionId: 'matrix-$action',
              action: action,
              payloadHash: 'hash-$action',
              checkoutTerms: terms is CheckoutApprovalTerms ? terms : null,
              expenseTerms: terms is ExpenseApprovalTerms ? terms : null,
              shiftCloseTerms: terms is ShiftCloseApprovalTerms ? terms : null,
              returnTerms: terms is ReturnApprovalTerms ? terms : null,
            );
        final cases = <(String, AppCapability, PostingApprovalTerms?)>[
          (saleCheckoutAction, AppCapability.createSale, checkout),
          (saleExchangeAction, AppCapability.createExchange, refund),
          (saleVoidAction, AppCapability.createReturn, refund),
          (saleReturnAction, AppCapability.createReturn, refund),
          (purchaseReturnAction, AppCapability.createReturn, refund),
          (purchaseVoidAction, AppCapability.createReturn, refund),
          (purchaseReceiveAction, AppCapability.createPurchase, null),
          (expenseRecordAction, AppCapability.createExpense, expense),
          (expenseReverseAction, AppCapability.reverseExpense, null),
          (shiftOpenAction, AppCapability.manageShifts, null),
          (shiftCloseAction, AppCapability.manageShifts, shiftClose),
          (moneyTransferAction, AppCapability.manageParties, null),
          (customerReceiptAction, AppCapability.recordReceipt, null),
          (supplierPaymentAction, AppCapability.recordDisbursement, null),
          (partyTransactionAction, AppCapability.manageParties, null),
          (moneyAccountOpenAction, AppCapability.manageParties, null),
          (stockMovementAction, AppCapability.manageInventory, null),
          (
            chequePostingAction('register', customer: true),
            AppCapability.recordReceipt,
            null,
          ),
          (
            chequePostingAction('clearance', customer: false),
            AppCapability.recordDisbursement,
            null,
          ),
          (
            chequePostingAction('reversal', customer: true),
            AppCapability.recordReceipt,
            null,
          ),
          (
            chequePostingAction('cancel', customer: false),
            AppCapability.recordDisbursement,
            null,
          ),
        ];
        for (final (action, capability, _) in cases) {
          expect(capabilityForPostingAction(action), capability);
        }
        for (final role in UserRole.values) {
          final pin = '61${role.index}3';
          await enter(await createStaff(role, pin: pin), pin: pin);
          final sessionId = getIt<StaffAuthService>().activeSession!.id;
          for (final (action, capability, terms) in cases) {
            final allowed = capabilitiesForRole(role).contains(capability);
            final attempt = getIt<LocalPostingAuthorizer>().resolve(
              request(action, terms: terms),
              sessionId,
            );
            if (allowed) {
              await attempt;
            } else {
              await expectLater(
                attempt,
                throwsStateError,
                reason: '${role.name} must not post $action',
              );
            }
          }
        }
      },
    );
  });
}
