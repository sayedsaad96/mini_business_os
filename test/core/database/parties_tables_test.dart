import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/database/app_database.dart';

void main() {
  late AppDatabase db;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());

    // Setup foreign key prerequisites: merchant & branch
    await db.into(db.merchants).insert(
          MerchantsCompanion.insert(
            id: 'm-test-1',
            merchantCode: 'M-001',
            businessName: 'محل البركة لمستلزمات الملابس',
            businessPreset: 'garment_supplies',
          ),
        );

    await db.into(db.branches).insert(
          BranchesCompanion.insert(
            id: 'b-test-1',
            branchCode: 'B-01',
            merchantId: 'm-test-1',
            name: 'الفرع الرئيسي (الأزهر)',
          ),
        );
  });

  tearDown(() async {
    await db.close();
  });

  group('Parties & Money Accounts Database Tables Integration Tests', () {
    test('can insert and retrieve Customer with credit limit and balances', () async {
      await db.into(db.customers).insert(
            CustomersCompanion.insert(
              id: 'c-101',
              merchantId: 'm-test-1',
              name: 'أتيليه مروة للأزياء',
              phone: const Value('01012345678'),
              creditLimit: const Value(500000), // 5,000.00 EGP credit ceiling
              openingBalance: const Value(150000), // 1,500.00 EGP debtor
              currentBalance: const Value(150000),
            ),
          );

      final customer = await (db.select(db.customers)..where((c) => c.id.equals('c-101'))).getSingle();

      expect(customer.name, 'أتيليه مروة للأزياء');
      expect(customer.phone, '01012345678');
      expect(customer.creditLimit, 500000);
      expect(customer.openingBalance, 150000);
      expect(customer.currentBalance, 150000);
      expect(customer.isActive, true);
    });

    test('can insert and retrieve Supplier with contact person and payables balance', () async {
      await db.into(db.suppliers).insert(
            SuppliersCompanion.insert(
              id: 's-201',
              merchantId: 'm-test-1',
              name: 'شركة الخيوط الذهبية الحديثة',
              contactPerson: const Value('أ / إبراهيم كمال'),
              phone: const Value('01198765432'),
              openingBalance: const Value(350000), // 3,500.00 EGP payable (we owe supplier)
              currentBalance: const Value(350000),
            ),
          );

      final supplier = await (db.select(db.suppliers)..where((s) => s.id.equals('s-201'))).getSingle();

      expect(supplier.name, 'شركة الخيوط الذهبية الحديثة');
      expect(supplier.contactPerson, 'أ / إبراهيم كمال');
      expect(supplier.phone, '01198765432');
      expect(supplier.openingBalance, 350000);
      expect(supplier.currentBalance, 350000);
    });

    test('can insert and retrieve MoneyAccounts (Cash, Wallet, Bank)', () async {
      await db.into(db.moneyAccounts).insert(
            MoneyAccountsCompanion.insert(
              id: 'ma-cash-1',
              merchantId: 'm-test-1',
              branchId: const Value('b-test-1'),
              name: 'درج الكاشير الرئيسي',
              type: 'cash',
              openingBalance: const Value(100000), // 1,000.00 EGP initial float
              currentBalance: const Value(100000),
              isDefault: const Value(true),
            ),
          );

      await db.into(db.moneyAccounts).insert(
            MoneyAccountsCompanion.insert(
              id: 'ma-wallet-1',
              merchantId: 'm-test-1',
              branchId: const Value('b-test-1'),
              name: 'محفظة فودافون كاش',
              type: 'wallet',
              openingBalance: const Value(50000), // 500.00 EGP
              currentBalance: const Value(50000),
            ),
          );

      final accounts = await (db.select(db.moneyAccounts)..where((m) => m.merchantId.equals('m-test-1'))).get();

      expect(accounts.length, 2);
      final cash = accounts.firstWhere((a) => a.type == 'cash');
      expect(cash.name, 'درج الكاشير الرئيسي');
      expect(cash.isDefault, true);
      expect(cash.currentBalance, 100000);

      final wallet = accounts.firstWhere((a) => a.type == 'wallet');
      expect(wallet.name, 'محفظة فودافون كاش');
      expect(wallet.currentBalance, 50000);
    });

    test('can insert and query PartyTransactions linking party and money account', () async {
      // Setup money account
      await db.into(db.moneyAccounts).insert(
            MoneyAccountsCompanion.insert(
              id: 'ma-cash-main',
              merchantId: 'm-test-1',
              branchId: const Value('b-test-1'),
              name: 'درج الكاشير',
              type: 'cash',
            ),
          );

      // Record a customer collection transaction (قبض)
      await db.into(db.partyTransactions).insert(
            PartyTransactionsCompanion.insert(
              id: 'pt-1001',
              merchantId: 'm-test-1',
              branchId: 'b-test-1',
              partyType: 'customer',
              partyId: 'c-101',
              transactionType: 'payment_collection',
              amount: 50000, // 500.00 EGP
              direction: 'credit', // Credit reduces customer debt
              moneyAccountId: const Value('ma-cash-main'),
              notes: const Value('دفعة نقدية تحت الحساب'),
            ),
          );

      final txs = await (db.select(db.partyTransactions)..where((t) => t.partyId.equals('c-101'))).get();

      expect(txs.length, 1);
      expect(txs.first.partyType, 'customer');
      expect(txs.first.amount, 50000);
      expect(txs.first.direction, 'credit');
      expect(txs.first.moneyAccountId, 'ma-cash-main');
      expect(txs.first.notes, 'دفعة نقدية تحت الحساب');
    });
  });
}
