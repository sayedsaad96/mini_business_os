import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/money/money.dart';
import 'package:mini_business_os/features/parties/data/repositories/party_repository_impl.dart';
import 'package:mini_business_os/features/parties/domain/models/customer.dart';
import 'package:mini_business_os/features/parties/domain/models/supplier.dart';
import 'package:mini_business_os/features/parties/domain/models/party_transaction.dart';
import 'package:mini_business_os/features/parties/domain/repositories/party_repository.dart';

void main() {
  late AppDatabase db;
  late PartyRepository repository;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    repository = PartyRepositoryImpl(db);

    // Setup foreign key prerequisites: merchant & branch
    await db.into(db.merchants).insert(
          MerchantsCompanion.insert(
            id: 'm-repo-test',
            merchantCode: 'M-001',
            businessName: 'محل البركة لمستلزمات الملابس',
            businessPreset: 'garment_supplies',
          ),
        );

    await db.into(db.branches).insert(
          BranchesCompanion.insert(
            id: 'b-repo-test',
            branchCode: 'B-01',
            merchantId: 'm-repo-test',
            name: 'الفرع الرئيسي',
          ),
        );
  });

  tearDown(() async {
    await db.close();
  });

  group('PartyRepositoryImpl Integration Tests', () {
    test('seedDefaultPartiesIfEmpty creates general cash customer and primary cash drawer', () async {
      await repository.seedDefaultPartiesIfEmpty('m-repo-test', 'b-repo-test');

      final customers = await repository.getCustomers(merchantId: 'm-repo-test');
      expect(customers.length, 1);
      expect(customers.first.name, 'عميل نقدي عام');
      expect(customers.first.currentBalance, Money.zero());

      final accounts = await repository.getMoneyAccounts(merchantId: 'm-repo-test');
      expect(accounts.length, 2);
      final cashDrawer = accounts.firstWhere((a) => a.isDefault);
      expect(cashDrawer.name, 'درج الكاشير الرئيسي');
    });

    test('saveCustomer with initial debtor balance creates party and opening transaction', () async {
      final customer = Customer(
        id: 'c-test-1',
        merchantId: 'm-repo-test',
        name: 'أتيليه ريم للأزياء',
        phone: '01011112222',
        creditLimit: const Money(300000), // 3,000.00 EGP limit
      );

      await repository.saveCustomer(
        customer,
        initialBalance: const Money(120000), // 1,200.00 EGP debtor
        initialDirection: TransactionDirection.debit,
        branchId: 'b-repo-test',
      );

      final fetched = await repository.getCustomerById('c-test-1');
      expect(fetched, isNotNull);
      expect(fetched!.name, 'أتيليه ريم للأزياء');
      expect(fetched.currentBalance, const Money(120000));
      expect(fetched.isDebtor, true);

      // Verify opening transaction was recorded in ledger
      final txs = await repository.getPartyTransactions('c-test-1', PartyType.customer);
      expect(txs.length, 1);
      expect(txs.first.transactionType, PartyTransactionType.openingBalance);
      expect(txs.first.amount, const Money(120000));
      expect(txs.first.direction, TransactionDirection.debit);
    });

    test('saveSupplier with initial payable creates supplier and opening transaction', () async {
      final supplier = Supplier(
        id: 's-test-1',
        merchantId: 'm-repo-test',
        name: 'مصنع الأهرام للأزرار',
        contactPerson: 'الحاج محمود',
        phone: '01233334444',
      );

      await repository.saveSupplier(
        supplier,
        initialBalance: const Money(450000), // 4,500.00 EGP payable
        initialDirection: TransactionDirection.credit,
        branchId: 'b-repo-test',
      );

      final fetched = await repository.getSupplierById('s-test-1');
      expect(fetched, isNotNull);
      expect(fetched!.name, 'مصنع الأهرام للأزرار');
      expect(fetched.currentBalance, const Money(450000));
      expect(fetched.hasPayable, true);

      final txs = await repository.getPartyTransactions('s-test-1', PartyType.supplier);
      expect(txs.length, 1);
      expect(txs.first.transactionType, PartyTransactionType.openingBalance);
      expect(txs.first.amount, const Money(450000));
      expect(txs.first.direction, TransactionDirection.credit);
    });

    test('recordPartyTransaction customer collection reduces debt and increases cash drawer', () async {
      // 1. Seed defaults to have cash drawer
      await repository.seedDefaultPartiesIfEmpty('m-repo-test', 'b-repo-test');
      final accounts = await repository.getMoneyAccounts(merchantId: 'm-repo-test');
      final cashDrawer = accounts.firstWhere((a) => a.isDefault);

      // 2. Create customer with 1,000.00 EGP debt
      final customer = Customer(
        id: 'c-debtor',
        merchantId: 'm-repo-test',
        name: 'مشغل النور',
      );
      await repository.saveCustomer(
        customer,
        initialBalance: const Money(100000), // 1,000.00 EGP
        branchId: 'b-repo-test',
      );

      // 3. Customer pays 400.00 EGP cash (سند قبض)
      final collectionTx = PartyTransaction(
        id: 'tx-collect-1',
        merchantId: 'm-repo-test',
        branchId: 'b-repo-test',
        partyType: PartyType.customer,
        partyId: 'c-debtor',
        transactionType: PartyTransactionType.paymentCollection,
        amount: const Money(40000), // 400.00 EGP
        direction: TransactionDirection.credit,
        moneyAccountId: cashDrawer.id,
        notes: 'دفعة نقدية تحت الحساب',
      );

      await repository.recordPartyTransaction(collectionTx);

      // 4. Verify Customer balance reduced to 600.00 EGP
      final updatedCust = await repository.getCustomerById('c-debtor');
      expect(updatedCust!.currentBalance, const Money(60000)); // 1,000 - 400 = 600 EGP

      // 5. Verify Cash Drawer balance increased by 400.00 EGP
      final updatedCash = await repository.getMoneyAccountById(cashDrawer.id);
      expect(updatedCash!.currentBalance, const Money(40000));
    });

    test('recordPartyTransaction supplier settlement reduces payable and decreases cash drawer', () async {
      await repository.seedDefaultPartiesIfEmpty('m-repo-test', 'b-repo-test');
      final accounts = await repository.getMoneyAccounts(merchantId: 'm-repo-test');
      final cashDrawer = accounts.firstWhere((a) => a.isDefault);

      // Set initial cash in drawer: 1,000 EGP
      await repository.saveMoneyAccount(cashDrawer.copyWith(
        openingBalance: const Money(100000),
        currentBalance: const Money(100000),
      ));

      // Create supplier with 500.00 EGP payable
      final supplier = Supplier(
        id: 's-payable',
        merchantId: 'm-repo-test',
        name: 'شركة الخيوط التركية',
      );
      await repository.saveSupplier(
        supplier,
        initialBalance: const Money(50000),
        branchId: 'b-repo-test',
      );

      // Pay supplier 300.00 EGP from cash drawer (سند دفع)
      final paymentTx = PartyTransaction(
        id: 'tx-pay-1',
        merchantId: 'm-repo-test',
        branchId: 'b-repo-test',
        partyType: PartyType.supplier,
        partyId: 's-payable',
        transactionType: PartyTransactionType.paymentSettlement,
        amount: const Money(30000), // 300.00 EGP
        direction: TransactionDirection.debit,
        moneyAccountId: cashDrawer.id,
        notes: 'سداد دفعة من الفاتورة',
      );

      await repository.recordPartyTransaction(paymentTx);

      // Verify supplier balance is 200.00 EGP
      final updatedSupplier = await repository.getSupplierById('s-payable');
      expect(updatedSupplier!.currentBalance, const Money(20000));

      // Verify cash drawer is 700.00 EGP (1,000 - 300)
      final updatedCash = await repository.getMoneyAccountById(cashDrawer.id);
      expect(updatedCash!.currentBalance, const Money(70000));
    });

    test('computes total receivables and total payables accurately without floats', () async {
      await repository.saveCustomer(
        Customer(id: 'c-rec-1', merchantId: 'm-repo-test', name: 'عميل 1'),
        initialBalance: const Money(150000), // 1,500 EGP
        branchId: 'b-repo-test',
      );
      await repository.saveCustomer(
        Customer(id: 'c-rec-2', merchantId: 'm-repo-test', name: 'عميل 2'),
        initialBalance: const Money(250000), // 2,500 EGP
        branchId: 'b-repo-test',
      );

      await repository.saveSupplier(
        Supplier(id: 's-pay-1', merchantId: 'm-repo-test', name: 'مورد 1'),
        initialBalance: const Money(300000), // 3,000 EGP
        branchId: 'b-repo-test',
      );

      final totalReceivables = await repository.getTotalReceivables(merchantId: 'm-repo-test');
      expect(totalReceivables, const Money(400000)); // 4,000 EGP

      final totalPayables = await repository.getTotalPayables(merchantId: 'm-repo-test');
      expect(totalPayables, const Money(300000)); // 3,000 EGP
    });
  });
}
