import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/money/currency.dart';
import 'package:mini_business_os/core/money/money.dart';
import 'package:mini_business_os/core/quantity/quantity.dart';
import 'package:mini_business_os/features/backup/data/services/backup_deserializer.dart';
import 'package:mini_business_os/features/backup/data/services/backup_serializer.dart';
import 'package:mini_business_os/features/parties/data/repositories/party_repository_impl.dart';
import 'package:mini_business_os/features/parties/domain/models/payment_allocation.dart';
import 'package:mini_business_os/features/parties/domain/models/payment_cheque.dart';
import 'package:mini_business_os/features/parties/domain/models/party_transaction.dart';
import 'package:mini_business_os/features/parties/presentation/cubit/receipt_voucher_cubit.dart';
import 'package:mini_business_os/features/purchases/data/repositories/purchase_repository_impl.dart';
import 'package:mini_business_os/features/reports/data/repositories/report_repository_impl.dart';
import 'package:mini_business_os/features/returns/data/repositories/return_repository_impl.dart';
import 'package:mini_business_os/features/returns/domain/models/return_enums.dart';
import 'package:mini_business_os/features/returns/domain/models/return_item_record.dart';
import 'package:mini_business_os/features/returns/domain/models/return_record.dart';
import 'package:mini_business_os/features/sales/data/repositories/sale_repository_impl.dart';
import '../../support/fixture_checkout_authorization.dart';
import 'package:mini_business_os/features/shifts/data/repositories/shift_repository_impl.dart';

void main() {
  const merchant = 'merchant';
  const branch = 'branch';
  const customer = 'customer';
  const account = 'bank';
  late AppDatabase db;
  late PartyRepositoryImpl parties;
  late SaleRepositoryImpl sales;
  final firstDate = DateTime.utc(2026, 10, 1);
  final secondDate = DateTime.utc(2026, 10, 2);

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    parties = PartyRepositoryImpl(db);
    sales = SaleRepositoryImpl(db, FixtureCheckoutAuthorization(db));
    await db
        .into(db.merchants)
        .insert(
          MerchantsCompanion.insert(
            id: merchant,
            merchantCode: 'M',
            businessName: 'Shop',
            businessPreset: 'general_trade',
          ),
        );
    await db
        .into(db.branches)
        .insert(
          BranchesCompanion.insert(
            id: branch,
            merchantId: merchant,
            branchCode: 'MAIN',
            name: 'Main branch',
          ),
        );
    await db
        .into(db.customers)
        .insert(
          CustomersCompanion.insert(
            id: customer,
            merchantId: merchant,
            branchId: const Value(branch),
            name: 'Customer',
            currentBalance: const Value(22000),
          ),
        );
    await db
        .into(db.moneyAccounts)
        .insert(
          MoneyAccountsCompanion.insert(
            id: account,
            merchantId: merchant,
            branchId: const Value(branch),
            name: 'Bank',
            type: 'bank',
          ),
        );
    for (final (id, amount, date) in [
      ('second', 12000, secondDate),
      ('first', 10000, firstDate),
    ]) {
      await db
          .into(db.sales)
          .insert(
            SalesCompanion.insert(
              id: id,
              merchantId: merchant,
              branchId: branch,
              invoiceNumber: id,
              customerId: customer,
              subtotal: amount,
              totalAmount: amount,
              remainingAmount: Value(amount),
              paymentStatus: const Value('unpaid'),
              createdAt: Value(date),
            ),
          );
    }
  });

  tearDown(() => db.close());

  PartyTransaction receipt(String id, int amount, {String? chequeNumber}) =>
      PartyTransaction(
        id: id,
        merchantId: merchant,
        branchId: branch,
        partyType: PartyType.customer,
        partyId: customer,
        transactionType: PartyTransactionType.paymentCollection,
        amount: Money(amount),
        direction: TransactionDirection.credit,
        moneyAccountId: account,
        referenceId: chequeNumber,
        createdAt: DateTime.utc(2026, 10, 3),
      );

  Future<Money> collectionsOn(DateTime date) async =>
      (await ReportRepositoryImpl(db).getDailyClosingSummary(
        merchantId: merchant,
        branchId: branch,
        date: date,
      )).netCollections;

  test(
    'one 250 receipt settles two invoices and retains the 30 advance',
    () async {
      final voucher = receipt('collection', 25000);
      await Future.wait([
        parties.recordPartyTransaction(voucher),
        parties.recordPartyTransaction(voucher),
      ]);

      expect(
        (await sales.getSaleById('first'))!.remainingAmount,
        const Money(0),
      );
      expect(
        (await sales.getSaleById('second'))!.remainingAmount,
        const Money(0),
      );
      expect(
        (await parties.getCustomerById(
          customer,
          merchantId: merchant,
          branchId: branch,
        ))!.currentBalance,
        const Money(-3000),
      );
      final movements = await db.select(db.moneyAccountMovements).get();
      expect(
        movements
            .where((movement) => movement.transactionId == 'collection')
            .single
            .signedAmount,
        25000,
      );
      expect(await db.select(db.partyTransactions).get(), hasLength(1));
      final summary = (await parties.getPaymentAllocationSummary(
        'collection',
        merchantId: merchant,
        branchId: branch,
      ))!;
      expect(summary.allocated, const Money(22000));
      expect(summary.unallocated, const Money(3000));
      expect(await db.select(db.paymentAllocations).get(), hasLength(2));
      await expectLater(
        parties.recordPartyTransaction(receipt('collection', 26000)),
        throwsStateError,
      );
      expect(
        (await parties.getMoneyAccountById(account))!.currentBalance,
        const Money(25000),
      );
    },
  );

  test(
    'a receipt entered as a cheque has no financial effect before clearing',
    () async {
      final voucher = ReceiptVoucherCubit(parties);
      addTearDown(voucher.close);
      await voucher.loadInitialData(
        merchantId: merchant,
        branchId: branch,
        preselectedCustomerId: customer,
      );
      voucher.setPaymentMethod('cheque');
      voucher.setAmount(const Money(10000));
      voucher.setReference('CH-120');

      expect(
        await voucher.submitVoucher(merchantId: merchant, branchId: branch),
        isTrue,
      );
      expect(
        (await parties.getMoneyAccountById(account))!.currentBalance,
        const Money(0),
      );
      expect(
        (await sales.getSaleById('first'))!.remainingAmount,
        const Money(10000),
      );
      expect(await db.select(db.partyTransactions).get(), isEmpty);
    },
  );

  test(
    'a cheque clears and reverses once and releases only live allocations',
    () async {
      const id = 'cheque-receipt';
      final cheque = receipt(id, 25000, chequeNumber: 'R-101');
      Future<void> clear() => parties.clearCheque(
        merchantId: merchant,
        branchId: branch,
        chequeId: id,
      );
      Future<void> reverse() => parties.reverseCheque(
        merchantId: merchant,
        branchId: branch,
        chequeId: id,
      );
      Future<int> balance() async => (await parties.getCustomerById(
        customer,
        merchantId: merchant,
        branchId: branch,
      ))!.currentBalance.minorUnits;

      await Future.wait([
        parties.registerCheque(cheque),
        parties.registerCheque(cheque),
      ]);
      await expectLater(
        parties.registerCheque(receipt(id, 25400, chequeNumber: 'R-101')),
        throwsStateError,
      );
      expect(
        (await parties.getCheques(
          merchantId: merchant,
          branchId: branch,
        )).single.status,
        PaymentChequeStatus.pending,
      );
      expect(await balance(), 22000);
      expect(await db.select(db.paymentAllocations).get(), isEmpty);
      expect(await db.select(db.moneyAccountMovements).get(), isEmpty);
      expect(await collectionsOn(DateTime.now()), Money.zero());
      await expectLater(
        parties.recordPartyTransaction(cheque),
        throwsStateError,
      );
      await expectLater(reverse(), throwsStateError);

      await db
          .into(db.cashShifts)
          .insert(
            CashShiftsCompanion.insert(
              id: 'drawer-shift',
              merchantId: merchant,
              branchId: branch,
              shiftNumber: 1,
              openedAt: firstDate,
              openingCash: 700,
            ),
          );
      await Future.wait([clear(), clear()]);
      expect(
        (await sales.getSaleById('second'))!.remainingAmount,
        const Money(0),
      );
      expect(await balance(), -3000);
      final clearedOn = (await db.select(db.paymentCheques).getSingle()).clearedAt!;
      expect(await collectionsOn(clearedOn), const Money(25000));
      expect(
        (await ReportRepositoryImpl(db).getDebtsAgingReport(
          merchantId: merchant,
          branchId: branch,
        )).customerCredits,
        const Money(3000),
      );
      expect(
        (await parties.getMoneyAccountById(account))!.currentBalance,
        const Money(25000),
      );
      expect(
        (await parties.getCheques(
          merchantId: merchant,
          branchId: branch,
        )).single.status,
        PaymentChequeStatus.cleared,
      );
      final shift = await ShiftRepositoryImpl.forTesting(db)
          .calculateShiftSummary('drawer-shift');
      expect(shift.cashCollections, const Money(0));
      expect(shift.expectedCash, const Money(700));

      await expectLater(ReturnRepositoryImpl.forTesting(db, sales).cancelSaleInvoice(
        saleId: 'first',
        merchantId: merchant,
        branchId: branch,
        reason: 'Cancelled',
      ), throwsStateError);
      await (db.update(db.moneyAccounts)
            ..where((row) => row.id.equals(account)))
          .write(const MoneyAccountsCompanion(isActive: Value(false)));
      await Future.wait([reverse(), reverse()]);
      await expectLater(clear(), throwsStateError);
      final reversedOn = (await db.select(db.paymentCheques).getSingle()).reversedAt!;
      final sameDay = (clearedOn.year, clearedOn.month, clearedOn.day) ==
          (reversedOn.year, reversedOn.month, reversedOn.day);
      expect(await collectionsOn(reversedOn), Money(sameDay ? 0 : -25000));

      expect(await balance(), 22000);
      expect(
        (await sales.getSaleById('first'))!.remainingAmount,
        const Money(10000),
      );
      expect(
        (await sales.getSaleById('second'))!.remainingAmount,
        const Money(12000),
      );
      expect(
        (await parties.getMoneyAccountById(account))!.currentBalance,
        const Money(0),
      );
      final summary = (await parties.getPaymentAllocationSummary(
        id,
        merchantId: merchant,
        branchId: branch,
      ))!;
      expect(summary.reversed, isTrue);
      expect(summary.amount, const Money(25000));
      expect(summary.allocated, const Money(0));
      expect(summary.unallocated, const Money(0));
      expect(await db.select(db.paymentAllocations).get(), hasLength(4));
      final ledger = await db.select(db.moneyAccountMovements).get();
      expect(
        ledger
            .where((row) => row.kind == 'cheque_clearance')
            .single
            .signedAmount,
        25000,
      );
      expect(
        ledger
            .where((row) => row.kind == 'cheque_reversal')
            .single
            .signedAmount,
        -25000,
      );
      final history = await parties.getPartyTransactions(
        customer,
        PartyType.customer,
        merchantId: merchant,
        branchId: branch,
      );
      expect(
        history
            .where(
              (row) =>
                  row.transactionType == PartyTransactionType.chequeReversal,
            )
            .single
            .referenceId,
        id,
      );

      final backup = await BackupSerializer(db)
          .serialize(merchantId: merchant, branchId: branch);
      await BackupDeserializer.forTesting(db).restore(backup);
      expect(
        (await parties.getCheques(
          merchantId: merchant,
          branchId: branch,
        )).single.status,
        PaymentChequeStatus.reversed,
      );
      expect(
        (await parties.getMoneyAccountById(account))!.currentBalance,
        const Money(0),
      );
      expect(
        (await sales.getSaleById('second'))!.remainingAmount,
        const Money(12000),
      );
    },
  );

  test(
    'a pending cheque is scoped and can be cancelled without financial effects',
    () async {
      const id = 'withdrawn-cheque';
      const other = 'other-branch';
      await db
          .into(db.branches)
          .insert(
            BranchesCompanion.insert(
              id: other,
              merchantId: merchant,
              branchCode: 'B02',
              name: 'Other',
            ),
          );
      await parties.registerCheque(receipt(id, 10000, chequeNumber: 'R-102'));
      expect(
        await parties.getCheques(merchantId: merchant, branchId: other),
        isEmpty,
      );
      await expectLater(
        parties.clearCheque(
          merchantId: merchant,
          branchId: other,
          chequeId: id,
        ),
        throwsStateError,
      );
      Future<void> cancel() => parties.cancelCheque(
        merchantId: merchant,
        branchId: branch,
        chequeId: id,
      );
      await Future.wait([cancel(), cancel()]);
      await expectLater(
        parties.clearCheque(
          merchantId: merchant,
          branchId: branch,
          chequeId: id,
        ),
        throwsStateError,
      );
      final cancelled = (await parties.getCheques(
        merchantId: merchant,
        branchId: branch,
      )).single;
      expect(cancelled.status, PaymentChequeStatus.cancelled);
      expect(cancelled.cancelledAt, isNotNull);
      expect(await db.select(db.moneyAccountMovements).get(), isEmpty);
      expect(await db.select(db.partyTransactions).get(), isEmpty);
      expect(await db.select(db.paymentAllocations).get(), isEmpty);
    },
  );

  test('supplier cheque reverses the outgoing bank amount and restores its payable', () async {
    const id = 'supplier-cheque';
    const supplier = 'cheque-supplier';
    await db
        .into(db.suppliers)
        .insert(
          SuppliersCompanion.insert(
            id: supplier,
            merchantId: merchant,
            branchId: const Value(branch),
            name: 'Supplier',
            currentBalance: const Value(1000),
          ),
        );
    await parties.registerCheque(
      PartyTransaction(
        id: id,
        merchantId: merchant,
        branchId: branch,
        partyType: PartyType.supplier,
        partyId: supplier,
        transactionType: PartyTransactionType.paymentSettlement,
        amount: const Money(1000),
        direction: TransactionDirection.debit,
        moneyAccountId: account,
        referenceId: 'S-1',
      ),
    );
    await parties.clearCheque(
      merchantId: merchant,
      branchId: branch,
      chequeId: id,
    );
    final clearedOn = (await db.select(db.paymentCheques).getSingle()).clearedAt!;
    expect(await collectionsOn(clearedOn), Money.zero());
    expect(
      (await parties.getMoneyAccountById(account))!.currentBalance,
      const Money(-1000),
    );
    expect(
      (await parties.getSupplierById(
        supplier,
        merchantId: merchant,
        branchId: branch,
      ))!.currentBalance,
      const Money(0),
    );
    await parties.reverseCheque(
      merchantId: merchant,
      branchId: branch,
      chequeId: id,
    );
    final reversedOn = (await db.select(db.paymentCheques).getSingle()).reversedAt!;
    expect(await collectionsOn(reversedOn), Money.zero());
    expect(
      (await parties.getMoneyAccountById(account))!.currentBalance,
      const Money(0),
    );
    expect(
      (await parties.getSupplierById(
        supplier,
        merchantId: merchant,
        branchId: branch,
      ))!.currentBalance,
      const Money(1000),
    );
  });

  test(
    'oldest invoice is settled before the newer outstanding invoice',
    () async {
      await parties.recordPartyTransaction(receipt('first-in-line', 11000));

      expect(
        (await sales.getSaleById('first'))!.remainingAmount,
        const Money(0),
      );
      expect(
        (await sales.getSaleById('second'))!.remainingAmount,
        const Money(11000),
      );
    },
  );

  test(
    'reversing a cheque cleared before scheduling restores the invoice balance',
    () async {
      const chequeId = 'cheque-before-schedule';
      final installmentDate = DateTime.utc(2026, 12, 1);
      Future<List<PaymentTarget>> invoiceTargets() async =>
          (await parties.getPaymentTargets(
            merchantId: merchant,
            branchId: branch,
            partyType: PartyType.customer,
            partyId: customer,
          )).where((target) => target.invoiceId == 'first').toList();

      await parties.registerCheque(
        receipt(chequeId, 9000, chequeNumber: 'R-900'),
      );
      await parties.clearCheque(
        merchantId: merchant,
        branchId: branch,
        chequeId: chequeId,
      );
      expect((await invoiceTargets()).single.outstanding, const Money(1000));

      await parties.createPaymentSchedule(
        merchantId: merchant,
        branchId: branch,
        partyType: PartyType.customer,
        partyId: customer,
        invoiceId: 'first',
        installments: [
          PaymentInstallmentDraft(
            amount: const Money(1000),
            dueDate: installmentDate,
          ),
        ],
      );
      final originalInstallment = (await invoiceTargets()).single;

      await parties.reverseCheque(
        merchantId: merchant,
        branchId: branch,
        chequeId: chequeId,
      );

      final targets = await invoiceTargets();
      final reopened = targets.singleWhere(
        (target) => target.installmentId == null,
      );
      final installment = targets.singleWhere(
        (target) => target.installmentId != null,
      );
      expect(reopened.outstanding, const Money(9000));
      expect(reopened.dueDate.toUtc(), firstDate);
      expect(installment.installmentId, originalInstallment.installmentId);
      expect(installment.dueDate.toUtc(), installmentDate);
      expect(installment.outstanding, const Money(1000));

      await parties.recordPartyTransaction(
        receipt('collect-reopened', 9000),
        allocations: [
          PaymentAllocationRequest(
            invoiceId: reopened.invoiceId,
            amount: reopened.outstanding,
          ),
        ],
      );

      final unpaid = (await invoiceTargets()).single;
      expect(unpaid.installmentId, originalInstallment.installmentId);
      expect(unpaid.outstanding, const Money(1000));
      expect(
        (await sales.getSaleById('first'))!.remainingAmount,
        const Money(1000),
      );
    },
  );

  test('a cheque reversed before scheduling cannot justify an incomplete schedule', () async {
    const chequeId = 'cheque-reversed-before-schedule';
    await parties.registerCheque(
      receipt(chequeId, 9000, chequeNumber: 'R-901'),
    );
    await parties.clearCheque(
      merchantId: merchant,
      branchId: branch,
      chequeId: chequeId,
    );
    await parties.reverseCheque(
      merchantId: merchant,
      branchId: branch,
      chequeId: chequeId,
    );
    await parties.createPaymentSchedule(
      merchantId: merchant,
      branchId: branch,
      partyType: PartyType.customer,
      partyId: customer,
      invoiceId: 'first',
      installments: [
        PaymentInstallmentDraft(
          amount: const Money(10000),
          dueDate: DateTime.utc(2026, 12, 1),
        ),
      ],
    );

    // Reproduce a damaged schedule recorded in the same database second.
    final cheque = await db.select(db.paymentCheques).getSingle();
    await db.update(db.paymentSchedules).write(
      PaymentSchedulesCompanion(createdAt: Value(cheque.reversedAt!)),
    );
    await db.update(db.paymentScheduleItems).write(
      const PaymentScheduleItemsCompanion(amount: Value(1000)),
    );

    final targets = await parties.getPaymentTargets(
      merchantId: merchant,
      branchId: branch,
      partyType: PartyType.customer,
      partyId: customer,
    );
    final remaining = targets.singleWhere((target) => target.invoiceId == 'first');
    expect(remaining.installmentId, isNotNull);
    expect(remaining.isReopenedBalance, isFalse);
  });

  test('manual partial installment keeps its original due date and assigns just 30', () async {
    final due = DateTime.utc(2026, 11, 11);
    await parties.createPaymentSchedule(
      merchantId: merchant,
      branchId: branch,
      partyType: PartyType.customer,
      partyId: customer,
      invoiceId: 'first',
      installments: [
        PaymentInstallmentDraft(amount: const Money(10000), dueDate: due),
      ],
    );
    Future<PaymentTarget> installment() async =>
        (await parties.getPaymentTargets(
          merchantId: merchant,
          branchId: branch,
          partyType: PartyType.customer,
          partyId: customer,
        )).singleWhere((target) => target.invoiceId == 'first');
    final item = await installment();
    await parties.recordPartyTransaction(
      receipt('part', 3000),
      allocations: [
        PaymentAllocationRequest(
          invoiceId: 'first',
          installmentId: item.installmentId,
          amount: const Money(3000),
        ),
      ],
    );

    final remaining = await installment();
    expect(remaining.installmentId, item.installmentId);
    expect(remaining.dueDate.toUtc(), due);
    expect(remaining.outstanding, const Money(7000));
    expect(
      (await sales.getSaleById('first'))!.remainingAmount,
      const Money(7000),
    );
    expect(
      (await sales.getSaleById('second'))!.remainingAmount,
      const Money(12000),
    );
    expect(
      (await db.select(db.paymentScheduleItems).getSingle()).amount,
      10000,
    );
  });

  test('calendar installments keep the selected date in the branch timezone', () async {
    await db.update(db.branches).write(
      const BranchesCompanion(businessTimeZone: Value('Asia/Tokyo')),
    );
    await parties.createPaymentSchedule(
      merchantId: merchant,
      branchId: branch,
      partyType: PartyType.customer,
      partyId: customer,
      invoiceId: 'first',
      installments: [
        PaymentInstallmentDraft(
          amount: const Money(10000),
          dueDate: DateTime.utc(2026, 11, 8),
          calendarDate: true,
        ),
      ],
    );
    final target = (await parties.getPaymentTargets(
      merchantId: merchant,
      branchId: branch,
      partyType: PartyType.customer,
      partyId: customer,
    )).singleWhere((target) => target.installmentId != null);
    expect(target.dueDate.toUtc(), DateTime.utc(2026, 11, 7, 15));
    expect(target.dueDate.day, 8);
    expect(target.dueDate.timeZoneOffset, const Duration(hours: 9));
  });

  test('debt aging uses the unpaid installment due date', () async {
    final now = DateTime.now();
    final due = DateTime(now.year, now.month, now.day - 45);
    await parties.createPaymentSchedule(
      merchantId: merchant,
      branchId: branch,
      partyType: PartyType.customer,
      partyId: customer,
      invoiceId: 'first',
      installments: [
        PaymentInstallmentDraft(amount: const Money(10000), dueDate: due),
      ],
    );
    final installment = (await parties.getPaymentTargets(
      merchantId: merchant,
      branchId: branch,
      partyType: PartyType.customer,
      partyId: customer,
    )).singleWhere((target) => target.invoiceId == 'first');
    await parties.recordPartyTransaction(
      receipt('aging-payment', 3000),
      allocations: [
        PaymentAllocationRequest(
          invoiceId: 'first',
          installmentId: installment.installmentId,
          amount: const Money(3000),
        ),
      ],
    );

    final report = await ReportRepositoryImpl(db).getDebtsAgingReport(
      merchantId: merchant,
      branchId: branch,
    );
    expect(report.totalCustomerReceivables, const Money(19000));
    expect(report.receivables31To60, const Money(7000));
    expect(report.receivables0To30, const Money(0));
    expect(report.receivables60Plus, const Money(0));
    expect(report.receivablesWithoutVerifiedDueDate, const Money(12000));
    expect(report.topDebtorCustomers.single.lastTransactionDate, isNotNull);

    await parties.createPaymentSchedule(
      merchantId: merchant,
      branchId: branch,
      partyType: PartyType.customer,
      partyId: customer,
      invoiceId: 'second',
      installments: [
        PaymentInstallmentDraft(amount: const Money(3000), dueDate: now),
        PaymentInstallmentDraft(
          amount: const Money(9000),
          dueDate: DateTime(now.year, now.month, now.day + 15),
        ),
      ],
    );
    final scheduled = await ReportRepositoryImpl(db).getDebtsAgingReport(
      merchantId: merchant,
      branchId: branch,
    );
    expect(scheduled.totalCustomerReceivables, const Money(19000));
    expect(scheduled.receivables0To30, const Money(3000));
    expect(scheduled.receivables31To60, const Money(7000));
    expect(scheduled.receivablesNotDue, const Money(9000));
    expect(scheduled.receivablesWithoutVerifiedDueDate, const Money(0));

    await parties.recordPartyTransaction(
      receipt('aging-unallocated', 15000),
      allocations: const [],
    );
    final review = await ReportRepositoryImpl(db).getDebtsAgingReport(
      merchantId: merchant,
      branchId: branch,
    );
    expect(review.totalCustomerReceivables, const Money(4000));
    expect(review.receivables31To60, const Money(0));
    expect(review.receivablesNotDue, const Money(0));
    expect(review.receivablesWithoutVerifiedDueDate, const Money(4000));
  });

  test('foreign branch, party, and currency selections roll back the complete voucher', () async {
    await db
        .into(db.branches)
        .insert(
          BranchesCompanion.insert(
            id: 'other-branch',
            merchantId: merchant,
            branchCode: 'OTHER',
            name: 'Other branch',
          ),
        );
    for (final (id, ownerBranch) in [
      ('different-party', branch),
      ('different-branch', 'other-branch'),
    ]) {
      await db
          .into(db.customers)
          .insert(
            CustomersCompanion.insert(
              id: id,
              merchantId: merchant,
              branchId: Value(ownerBranch),
              name: id,
            ),
          );
      await db
          .into(db.sales)
          .insert(
            SalesCompanion.insert(
              id: id,
              merchantId: merchant,
              branchId: ownerBranch,
              invoiceNumber: id,
              customerId: id,
              subtotal: 9000,
              totalAmount: 9000,
              remainingAmount: const Value(9000),
              paymentStatus: const Value('unpaid'),
            ),
          );
    }
    for (final request in [
      const PaymentAllocationRequest(
        invoiceId: 'different-party',
        amount: Money(1000),
      ),
      const PaymentAllocationRequest(
        invoiceId: 'different-branch',
        amount: Money(1000),
      ),
      const PaymentAllocationRequest(
        invoiceId: 'first',
        amount: Money(1000, currency: Currency.usd),
      ),
    ]) {
      await expectLater(
        parties.recordPartyTransaction(
          receipt('invalid', 4000),
          allocations: [
            const PaymentAllocationRequest(
              invoiceId: 'second',
              amount: Money(1000),
            ),
            request,
          ],
        ),
        throwsStateError,
      );
    }

    expect(await db.select(db.partyTransactions).get(), isEmpty);
    expect(await db.select(db.paymentAllocations).get(), isEmpty);
    expect(await db.select(db.moneyAccountMovements).get(), isEmpty);
    expect(
      (await parties.getCustomerById(
        customer,
        merchantId: merchant,
        branchId: branch,
      ))!.currentBalance,
      const Money(22000),
    );
  });

  test(
    'older unlinked vouchers do not cause inferred assignments to invoices',
    () async {
      await db
          .into(db.partyTransactions)
          .insert(
            PartyTransactionsCompanion.insert(
              id: 'legacy',
              merchantId: merchant,
              branchId: branch,
              partyType: 'customer',
              partyId: customer,
              transactionType: 'payment_collection',
              amount: 8000,
              direction: 'credit',
              referenceId: const Value('first'),
              createdAt: Value(secondDate),
            ),
          );
      await parties.recordPartyTransaction(receipt('unassigned', 1000));

      expect(
        (await sales.getSaleById('first'))!.remainingAmount,
        const Money(10000),
      );
      expect(await db.select(db.paymentAllocations).get(), isEmpty);
      expect(
        await parties.getPaymentAllocationSummary(
          'legacy',
          merchantId: merchant,
          branchId: branch,
        ),
        isNull,
      );
      final reviewTargets = await parties.getPaymentTargets(
        merchantId: merchant,
        branchId: branch,
        partyType: PartyType.customer,
        partyId: customer,
      );
      expect(reviewTargets, hasLength(2));
      expect(reviewTargets.every((target) => target.needsReview), isTrue);
    },
  );

  test('a later voucher allocation prevents invoice cancellation', () async {
    await parties.recordPartyTransaction(receipt('collection', 25000));
    await expectLater(ReturnRepositoryImpl.forTesting(db, sales).cancelSaleInvoice(
      saleId: 'first',
      merchantId: merchant,
      branchId: branch,
      reason: 'Cancelled',
    ), throwsStateError);

    final summary = (await parties.getPaymentAllocationSummary(
      'collection',
      merchantId: merchant,
      branchId: branch,
    ))!;
    expect(summary.unallocated, const Money(3000));
    expect((await sales.getSaleById('first'))!.remainingAmount, const Money(0));
    expect(
      (await parties.getCustomerById(
        customer,
        merchantId: merchant,
        branchId: branch,
      ))!.currentBalance,
      const Money(-3000),
    );
    expect(
      (await parties.getMoneyAccountById(account))!.currentBalance,
      const Money(25000),
    );
    final rows = await db.select(db.paymentAllocations).get();
    expect(rows, hasLength(2));
    expect(rows.every((entry) => entry.reversesAllocationId == null), isTrue);
  });

  Future<void> seedReturnableSaleLine() async {
    await db
        .into(db.units)
        .insert(
          UnitsCompanion.insert(
            id: 'unit',
            merchantId: merchant,
            branchId: const Value(branch),
            name: 'Piece',
            symbol: 'ea',
          ),
        );
    await db
        .into(db.products)
        .insert(
          ProductsCompanion.insert(
            id: 'product',
            merchantId: merchant,
            branchId: const Value(branch),
            name: 'Product',
            baseUnitId: 'unit',
            defaultSellingPrice: 1000,
            purchaseCost: 0,
            trackStock: const Value(false),
          ),
        );
    await db
        .into(db.saleItems)
        .insert(
          SaleItemsCompanion.insert(
            id: 'line',
            saleId: 'first',
            productId: 'product',
            productName: 'Product',
            unitId: 'unit',
            unitName: 'Piece',
            quantityValue: 10,
            quantityScale: 1,
            unitPrice: 1000,
            totalPrice: 10000,
          ),
        );
  }

  Future<void> returnToCustomerBalance() async {
    await ReturnRepositoryImpl.forTesting(db, sales).processSaleReturn(
      returnRecord: ReturnRecord(
        id: 'return',
        merchantId: merchant,
        branchId: branch,
        returnNumber: 'RET',
        returnType: ReturnType.saleReturn,
        subtotal: const Money(3000),
        totalAmount: const Money(3000),
        refundMethod: RefundMethod.customerBalance,
        createdAt: DateTime.utc(2026, 10, 4),
      ),
      sourceSaleId: 'first',
      items: [
        ReturnItemRecord(
          id: 'returned-line',
          returnId: 'return',
          productId: 'product',
          productName: 'Product',
          sourceInvoiceItemId: 'line',
          unitId: 'unit',
          unitName: 'Piece',
          quantity: const Quantity(3),
          unitCost: const Money(0),
          unitPrice: const Money(1000),
          totalAmount: const Money(3000),
        ),
      ],
    );
  }

  test(
    'a balance return releases only excess allocation from its voucher',
    () async {
      await seedReturnableSaleLine();
      await parties.recordPartyTransaction(receipt('collection', 9000));
      await returnToCustomerBalance();

      final summary = (await parties.getPaymentAllocationSummary(
        'collection',
        merchantId: merchant,
        branchId: branch,
      ))!;
      expect(summary.allocated, const Money(7000));
      expect(summary.unallocated, const Money(2000));
      final invoice = (await sales.getSaleById('first'))!;
      expect(invoice.paidAmount, const Money(7000));
      expect(invoice.remainingAmount, const Money(0));
      expect(
        (await parties.getMoneyAccountById(account))!.currentBalance,
        const Money(9000),
      );
    },
  );

  test('debt aging excludes invoice credits with no installment assignment', () async {
    await seedReturnableSaleLine();
    final today = DateTime.now();
    await parties.createPaymentSchedule(
      merchantId: merchant,
      branchId: branch,
      partyType: PartyType.customer,
      partyId: customer,
      invoiceId: 'first',
      installments: [
        PaymentInstallmentDraft(
          amount: const Money(5000),
          dueDate: DateTime(today.year, today.month, today.day - 45),
        ),
        PaymentInstallmentDraft(
          amount: const Money(5000),
          dueDate: DateTime(today.year, today.month, today.day + 15),
        ),
      ],
    );

    final reports = ReportRepositoryImpl(db);
    final before = await reports.getDebtsAgingReport(merchantId: merchant, branchId: branch);
    expect(before.receivables31To60, const Money(5000));
    expect(before.receivablesNotDue, const Money(5000));
    await returnToCustomerBalance();

    final report = await reports.getDebtsAgingReport(merchantId: merchant, branchId: branch);
    expect(report.totalCustomerReceivables, const Money(19000));
    expect(report.receivables31To60, Money.zero());
    expect(report.receivablesNotDue, Money.zero());
    expect(report.receivablesWithoutVerifiedDueDate, const Money(19000));
  });

  test('supplier voucher respects the purchase due date rather than creation order', () async {
    await db
        .into(db.suppliers)
        .insert(
          SuppliersCompanion.insert(
            id: 'supplier',
            merchantId: merchant,
            branchId: const Value(branch),
            name: 'Supplier',
            currentBalance: const Value(200),
          ),
        );
    for (final (id, date, due) in [
      ('later-due', firstDate, secondDate),
      ('earlier-due', secondDate, firstDate),
    ]) {
      await db
          .into(db.purchases)
          .insert(
            PurchasesCompanion.insert(
              id: id,
              merchantId: merchant,
              branchId: branch,
              invoiceNumber: id,
              supplierId: 'supplier',
              subtotal: 100,
              totalAmount: 100,
              remainingAmount: const Value(100),
              paymentStatus: const Value('unpaid'),
              createdAt: Value(date),
              dueDate: Value(due),
            ),
          );
    }
    await parties.recordPartyTransaction(
      PartyTransaction(
        id: 'supplier-voucher',
        merchantId: merchant,
        branchId: branch,
        partyType: PartyType.supplier,
        partyId: 'supplier',
        transactionType: PartyTransactionType.paymentSettlement,
        amount: const Money(100),
        direction: TransactionDirection.debit,
        moneyAccountId: account,
      ),
    );

    final purchases = PurchaseRepositoryImpl.forTesting(db);
    expect(
      (await purchases.getPurchaseById('later-due'))!.remainingAmount,
      const Money(100),
    );
    expect(
      (await purchases.getPurchaseById('earlier-due'))!.remainingAmount,
      const Money(0),
    );
    expect(
      (await parties.getMoneyAccountById(account))!.currentBalance,
      const Money(-100),
    );
  });
}
