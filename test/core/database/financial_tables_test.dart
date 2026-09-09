import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/database/app_database.dart';

void main() {
  late AppDatabase db;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());

    // Setup prerequisites: merchant, branch, money accounts
    await db.into(db.merchants).insert(
          MerchantsCompanion.insert(
            id: 'm-fin-1',
            merchantCode: 'M-FIN-01',
            businessName: 'مؤسسة الأمل للتجارة',
            businessPreset: 'general_retail',
          ),
        );

    await db.into(db.branches).insert(
          BranchesCompanion.insert(
            id: 'b-fin-1',
            branchCode: 'B-01',
            merchantId: 'm-fin-1',
            name: 'فرع وسط البلد',
          ),
        );

    await db.into(db.moneyAccounts).insert(
          MoneyAccountsCompanion.insert(
            id: 'acc-drawer-1',
            merchantId: 'm-fin-1',
            branchId: const Value('b-fin-1'),
            name: 'درج الكاشير الرئيسي',
            type: 'cash',
            currentBalance: const Value(100000), // 1,000.00 EGP
          ),
        );

    await db.into(db.moneyAccounts).insert(
          MoneyAccountsCompanion.insert(
            id: 'acc-bank-1',
            merchantId: 'm-fin-1',
            branchId: const Value('b-fin-1'),
            name: 'حساب البنك الأهلي',
            type: 'bank',
            currentBalance: const Value(500000), // 5,000.00 EGP
          ),
        );
  });

  tearDown(() async {
    await db.close();
  });

  group('Financial Database Tables Integration Tests', () {
    test('can insert and retrieve ExpenseEntry with category and payment details', () async {
      final now = DateTime.now();

      await db.into(db.expenses).insert(
            ExpensesCompanion.insert(
              id: 'exp-001',
              merchantId: 'm-fin-1',
              branchId: 'b-fin-1',
              moneyAccountId: 'acc-drawer-1',
              categoryId: 'rent',
              categoryName: 'إيجار المحل',
              amount: 250000, // 2,500.00 EGP
              paymentMethod: const Value('cash'),
              recipientName: const Value('الحاج إبراهيم (مالك العقار)'),
              receiptNumber: const Value('REC-7788'),
              notes: const Value('إيجار شهر سبتمبر 2026'),
              expenseDate: now,
            ),
          );

      final fetched = await (db.select(db.expenses)..where((e) => e.id.equals('exp-001'))).getSingle();
      expect(fetched.id, equals('exp-001'));
      expect(fetched.categoryName, equals('إيجار المحل'));
      expect(fetched.amount, equals(250000));
      expect(fetched.recipientName, equals('الحاج إبراهيم (مالك العقار)'));
      expect(fetched.receiptNumber, equals('REC-7788'));
      expect(fetched.paymentMethod, equals('cash'));
    });

    test('can insert and retrieve MoneyTransferEntry between two accounts', () async {
      await db.into(db.moneyTransfers).insert(
            MoneyTransfersCompanion.insert(
              id: 'trf-001',
              merchantId: 'm-fin-1',
              branchId: 'b-fin-1',
              fromAccountId: 'acc-drawer-1',
              toAccountId: 'acc-bank-1',
              amount: 50000, // 500.00 EGP
              referenceNumber: const Value('DEP-998877'),
              notes: const Value('إيداع نقدية من الدرج إلى البنك'),
            ),
          );

      final fetched = await (db.select(db.moneyTransfers)..where((t) => t.id.equals('trf-001'))).getSingle();
      expect(fetched.id, equals('trf-001'));
      expect(fetched.fromAccountId, equals('acc-drawer-1'));
      expect(fetched.toAccountId, equals('acc-bank-1'));
      expect(fetched.amount, equals(50000));
      expect(fetched.referenceNumber, equals('DEP-998877'));
    });

    test('can insert, retrieve and update CashShiftEntry with reconciliation variance', () async {
      final openedAt = DateTime.now().subtract(const Duration(hours: 8));

      await db.into(db.cashShifts).insert(
            CashShiftsCompanion.insert(
              id: 'shift-001',
              merchantId: 'm-fin-1',
              branchId: 'b-fin-1',
              shiftNumber: 1,
              openedAt: openedAt,
              openingCash: 50000, // 500.00 EGP
              status: const Value('open'),
            ),
          );

      final active = await (db.select(db.cashShifts)..where((s) => s.id.equals('shift-001'))).getSingle();
      expect(active.shiftNumber, equals(1));
      expect(active.openingCash, equals(50000));
      expect(active.status, equals('open'));
      expect(active.closedAt, isNull);

      // Close shift with physical count: expected 1,200 EGP, actual 1,180 EGP (20 EGP deficit = -2000 minor units)
      final closedAt = DateTime.now();
      await (db.update(db.cashShifts)..where((s) => s.id.equals('shift-001'))).write(
        CashShiftsCompanion(
          closedAt: Value(closedAt),
          expectedCash: const Value(120000),
          actualCash: const Value(118000),
          variance: const Value(-2000),
          status: const Value('closed'),
          closingNotes: const Value('عجز 20 ج.م في الفكة'),
        ),
      );

      final closed = await (db.select(db.cashShifts)..where((s) => s.id.equals('shift-001'))).getSingle();
      expect(closed.status, equals('closed'));
      expect(closed.expectedCash, equals(120000));
      expect(closed.actualCash, equals(118000));
      expect(closed.variance, equals(-2000));
      expect(closed.closingNotes, equals('عجز 20 ج.م في الفكة'));
    });
  });
}
