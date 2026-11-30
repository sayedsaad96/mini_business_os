import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/money/money.dart';
import 'package:mini_business_os/features/parties/data/repositories/party_repository_impl.dart';
import 'package:mini_business_os/features/shifts/data/repositories/shift_repository_impl.dart';

void main() {
  late AppDatabase db;
  late ShiftRepositoryImpl shiftRepo;
  late PartyRepositoryImpl partyRepo;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    shiftRepo = ShiftRepositoryImpl.forTesting(db);
    partyRepo = PartyRepositoryImpl(db);

    // 1. Setup Merchant and Branch
    await db.into(db.merchants).insert(
          MerchantsCompanion.insert(
            id: 'm-shift-1',
            merchantCode: 'M-SH-01',
            businessName: 'محل البركة',
            businessPreset: 'retail',
          ),
        );

    await db.into(db.branches).insert(
          BranchesCompanion.insert(
            id: 'b-shift-1',
            branchCode: 'B-01',
            merchantId: 'm-shift-1',
            name: 'الفرع الرئيسي',
          ),
        );

    // 2. Setup Cash Drawer and Bank accounts
    await db.into(db.moneyAccounts).insert(
          MoneyAccountsCompanion.insert(
            id: 'acc-drawer-1',
            merchantId: 'm-shift-1',
            branchId: const Value('b-shift-1'),
            name: 'درج الكاشير الرئيسي',
            type: 'cash',
            currentBalance: const Value(50000), // 500.00 EGP
          ),
        );

    await db.into(db.moneyAccounts).insert(
          MoneyAccountsCompanion.insert(
            id: 'acc-bank-1',
            merchantId: 'm-shift-1',
            branchId: const Value('b-shift-1'),
            name: 'حساب بنك مصر',
            type: 'bank',
            currentBalance: const Value(300000), // 3,000.00 EGP
          ),
        );

    // 3. Setup Customer and Supplier
    await db.into(db.customers).insert(
          CustomersCompanion.insert(
            id: 'c-1',
            merchantId: 'm-shift-1',
            branchId: const Value('b-shift-1'),
            name: 'عميل آجل تجريبي',
            currentBalance: const Value(100000),
          ),
        );

    await db.into(db.suppliers).insert(
          SuppliersCompanion.insert(
            id: 's-1',
            merchantId: 'm-shift-1',
            branchId: const Value('b-shift-1'),
            name: 'مورد جملة تجريبي',
            currentBalance: const Value(150000),
          ),
        );
  });

  tearDown(() async {
    await db.close();
  });

  group('ShiftRepositoryImpl & Money Transfers Tests', () {
    test('can open a shift, prevents opening duplicate active shifts', () async {
      final activeInitially = await shiftRepo.getActiveShift('b-shift-1');
      expect(activeInitially, isNull);

      final opened = await shiftRepo.openShift(
        merchantId: 'm-shift-1',
        branchId: 'b-shift-1',
        openingCash: const Money(50000), // 500.00 EGP
      );

      expect(opened.shiftNumber, equals(1));
      expect(opened.isOpen, isTrue);
      expect(opened.openingCash.minorUnits, equals(50000));

      final current = await shiftRepo.getActiveShift('b-shift-1');
      expect(current, isNotNull);
      expect(current!.id, equals(opened.id));

      // Attempting to open another shift while first is open should throw
      expect(
        () => shiftRepo.openShift(
          merchantId: 'm-shift-1',
          branchId: 'b-shift-1',
          openingCash: const Money(20000),
        ),
        throwsA(isA<StateError>()),
      );
    });

    test('pending reconciliation remains the active shift and blocks handoff', () async {
      final shift = await shiftRepo.openShift(
        merchantId: 'm-shift-1', branchId: 'b-shift-1',
        openingCash: const Money(50000),
      );
      await (db.update(db.cashShifts)..where((s) => s.id.equals(shift.id)))
          .write(const CashShiftsCompanion(status: Value('close_pending_approval')));
      expect((await shiftRepo.getActiveShift('b-shift-1'))?.id, shift.id);
      await expectLater(
        shiftRepo.openShift(merchantId: 'm-shift-1', branchId: 'b-shift-1', openingCash: const Money(0)),
        throwsStateError,
      );
    });
    test('calculateShiftSummary aggregates cash sales, collections, disbursements, expenses and transfers', () async {
      final shift = await shiftRepo.openShift(
        merchantId: 'm-shift-1',
        branchId: 'b-shift-1',
        openingCash: const Money(100000), // 1,000.00 EGP opening
      );

      final now = DateTime.now();

      // 1. Record a cash sale payment
      await db.into(db.sales).insert(
            SalesCompanion.insert(
              id: 'sale-1',
              merchantId: 'm-shift-1',
              branchId: 'b-shift-1',
              customerId: 'c-1',
              invoiceNumber: 'INV-001',
              subtotal: 200000,
              totalAmount: 200000,
              paidAmount: const Value(200000),
              createdAt: Value(now),
            ),
          );

      await db.into(db.payments).insert(
            PaymentsCompanion.insert(
              id: 'pay-1',
              merchantId: 'm-shift-1',
              branchId: 'b-shift-1',
              saleId: 'sale-1',
              moneyAccountId: 'acc-drawer-1',
              amount: 200000, // 2,000.00 EGP cash sale
              paymentMethod: 'cash',
              createdAt: Value(now),
            ),
          );

      // 2. Record a cash collection ("قبضت")
      await db.into(db.partyTransactions).insert(
            PartyTransactionsCompanion.insert(
              id: 'pt-1',
              merchantId: 'm-shift-1',
              branchId: 'b-shift-1',
              partyType: 'customer',
              partyId: 'c-1',
              transactionType: 'payment_collection',
              amount: 50000, // 500.00 EGP cash collected
              direction: 'credit',
              moneyAccountId: const Value('acc-drawer-1'),
              createdAt: Value(now),
            ),
          );

      // 3. Record a cash disbursement ("دفعت")
      await db.into(db.partyTransactions).insert(
            PartyTransactionsCompanion.insert(
              id: 'pt-2',
              merchantId: 'm-shift-1',
              branchId: 'b-shift-1',
              partyType: 'supplier',
              partyId: 's-1',
              transactionType: 'payment_settlement',
              amount: 70000, // 700.00 EGP paid to supplier
              direction: 'debit',
              moneyAccountId: const Value('acc-drawer-1'),
              createdAt: Value(now),
            ),
          );

      // 4. Record a cash expense ("صرفت")
      await db.into(db.expenses).insert(
            ExpensesCompanion.insert(
              id: 'exp-1',
              merchantId: 'm-shift-1',
              branchId: 'b-shift-1',
              moneyAccountId: 'acc-drawer-1',
              categoryId: 'utilities',
              categoryName: 'كهرباء',
              amount: 30000, // 300.00 EGP expense
              paymentMethod: const Value('cash'),
              expenseDate: now,
              createdAt: Value(now),
            ),
          );

      await db.batch((batch) => batch.insertAll(db.partyTransactions, [
        PartyTransactionsCompanion.insert(
          id: 'bank-receipt', merchantId: 'm-shift-1', branchId: 'b-shift-1',
          partyType: 'customer', partyId: 'c-1', transactionType: 'payment_collection',
          amount: 12000, direction: 'credit',
          moneyAccountId: const Value('acc-bank-1'), createdAt: Value(now),
        ),
        PartyTransactionsCompanion.insert(
          id: 'bank-disbursement', merchantId: 'm-shift-1', branchId: 'b-shift-1',
          partyType: 'supplier', partyId: 's-1', transactionType: 'payment_settlement',
          amount: 5000, direction: 'debit',
          moneyAccountId: const Value('acc-bank-1'), createdAt: Value(now),
        ),
      ]));

      // Summary:
      // Opening: 1,000 EGP (100,000)
      // Cash Sales: 2,000 EGP (200,000)
      // Cash Collections: 500 EGP (50,000)
      // Cash Disbursements: 700 EGP (70,000)
      // Cash Expenses: 300 EGP (30,000)
      // Expected = 100,000 + 200,000 + 50,000 - 70,000 - 30,000 = 250,000 minor units (2,500.00 EGP)
      final summary = await shiftRepo.calculateShiftSummary(shift.id);

      expect(summary.openingCash.minorUnits, equals(100000));
      expect(summary.cashSales.minorUnits, equals(200000));
      expect(summary.cashCollections.minorUnits, equals(50000));
      expect(summary.cashDisbursements.minorUnits, equals(70000));
      expect(summary.cashExpenses.minorUnits, equals(30000));
      expect(summary.expectedCash.minorUnits, equals(250000));

      // Close shift with physical count: 2,480 EGP (20 EGP deficit = -2000 minor units)
      final closed = await shiftRepo.closeShift(
        shiftId: shift.id,
        actualCash: const Money(248000),
        closingNotes: 'عجز 20 ج.م فكة',
      );

      expect(closed.isClosed, isTrue);
      expect(closed.expectedCash!.minorUnits, equals(250000));
      expect(closed.actualCash!.minorUnits, equals(248000));
      expect(closed.variance!.minorUnits, equals(-2000));
      expect(closed.hasDeficit, isTrue);

      // Active shift query should now return null
      final activeAfter = await shiftRepo.getActiveShift('b-shift-1');
      expect(activeAfter, isNull);
    });

    test('partyRepo.transferMoney atomically transfers funds between accounts', () async {
      // Transfer 200.00 EGP (20,000 minor units) from drawer (50,000) to bank (300,000)
      await partyRepo.transferMoney(
        merchantId: 'm-shift-1',
        branchId: 'b-shift-1',
        fromAccountId: 'acc-drawer-1',
        toAccountId: 'acc-bank-1',
        amount: const Money(20000),
        referenceNumber: 'REF-DEP-1',
        notes: 'إيداع بنكي من الدرج',
      );

      final drawer = await (db.select(db.moneyAccounts)..where((m) => m.id.equals('acc-drawer-1'))).getSingle();
      final bank = await (db.select(db.moneyAccounts)..where((m) => m.id.equals('acc-bank-1'))).getSingle();

      expect(drawer.currentBalance, equals(30000)); // 50,000 - 20,000
      expect(bank.currentBalance, equals(320000)); // 300,000 + 20,000

      final transfers = await partyRepo.getMoneyTransfers(merchantId: 'm-shift-1');
      expect(transfers.length, equals(1));
      expect(transfers.first.fromAccountName, equals('درج الكاشير الرئيسي'));
      expect(transfers.first.toAccountName, equals('حساب بنك مصر'));
      expect(transfers.first.amount.minorUnits, equals(20000));
    });
  });
}
