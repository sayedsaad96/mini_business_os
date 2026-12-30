import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/database/money_account_ledger.dart';
import 'package:mini_business_os/core/money/currency.dart';
import 'package:mini_business_os/core/money/money.dart';
import 'package:mini_business_os/features/parties/data/repositories/party_repository_impl.dart';
import 'package:mini_business_os/features/parties/domain/models/customer.dart';
import 'package:mini_business_os/features/parties/domain/models/money_account.dart';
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
    test('a customer profile cannot be overwritten from another branch', () async {
      await db.into(db.branches).insert(BranchesCompanion.insert(
        id: 'second-branch', merchantId: 'm-repo-test', branchCode: 'B-02', name: 'Second',
      ));
      final customer = Customer(
        id: 'branch-owned', merchantId: 'm-repo-test', name: 'Original',
        phone: '01000000123',
      );
      await repository.saveCustomer(customer, branchId: 'b-repo-test');

      await expectLater(repository.saveCustomer(
        customer.copyWith(name: 'Changed from another branch'),
        branchId: 'second-branch',
      ), throwsStateError);
      expect((await repository.getCustomerById(customer.id))!.name, 'Original');
    });

    test('same-phone customers keep separate balances and vouchers by branch', () async {
      const firstBranch = 'b-repo-test';
      const secondBranch = 'second-branch';
      const merchant = 'm-repo-test';
      await db.into(db.branches).insert(BranchesCompanion.insert(
        id: secondBranch, merchantId: merchant, branchCode: 'B-02', name: 'Second',
      ));
      for (final (id, branch, balance) in [
        ('customer-one', firstBranch, 10000),
        ('customer-two', secondBranch, 24000),
      ]) {
        await repository.saveCustomer(
          Customer(id: id, merchantId: merchant, name: id, phone: '01000000123'),
          branchId: branch, initialBalance: Money(balance),
        );
      }
      await expectLater(repository.recordPartyTransaction(PartyTransaction(
        id: 'wrong-branch-receipt',
        merchantId: merchant, branchId: secondBranch, partyId: 'customer-one',
        partyType: PartyType.customer, transactionType: PartyTransactionType.paymentCollection,
        amount: const Money(1000), direction: TransactionDirection.credit,
      )), throwsStateError);
      expect(await repository.getPartyTransactions('customer-one', PartyType.customer), hasLength(1));

      for (final (id, branch, balance) in [
        ('customer-one', firstBranch, 10000),
        ('customer-two', secondBranch, 24000),
      ]) {
        final parties = await repository.getCustomers(merchantId: merchant, branchId: branch);
        expect(parties.single.id, id);
        expect(parties.single.phone, '01000000123');
        expect(parties.single.currentBalance, Money(balance));
        expect(await repository.getTotalReceivables(merchantId: merchant, branchId: branch), Money(balance));
      }
    });

    test('unassigned historical parties remain readable and cannot be edited', () async {
      await db.into(db.suppliers).insert(SuppliersCompanion.insert(
        id: 'legacy', merchantId: 'm-repo-test', name: 'Legacy supplier',
        currentBalance: const Value(2500),
      ));
      final supplier = (await repository.getSupplierById('legacy'))!;
      expect(supplier.branchId, isNull);
      expect(supplier.currentBalance, const Money(2500));
      expect(await repository.getSuppliers(branchId: 'b-repo-test'), isEmpty);
      await expectLater(repository.saveSupplier(
        supplier.copyWith(name: 'Reassigned'), branchId: 'b-repo-test',
      ), throwsStateError);
      expect((await repository.getSupplierById('legacy'))!.name, 'Legacy supplier');
    });

    test('rejects a transfer to another branch and preserves both balances', () async {
      await db.into(db.branches).insert(BranchesCompanion.insert(
        id: 'branch-other', merchantId: 'm-repo-test', branchCode: 'B-02', name: 'Other',
      ));
      for (final (id, branch, balance) in [
        ('from', 'b-repo-test', 10000),
        ('to', 'branch-other', 2000),
      ]) {
        await db.into(db.moneyAccounts).insert(MoneyAccountsCompanion.insert(
          id: id, merchantId: 'm-repo-test', branchId: Value(branch), name: id,
          type: 'bank', currentBalance: Value(balance),
        ));
      }

      await expectLater(repository.transferMoney(
        merchantId: 'm-repo-test', branchId: 'b-repo-test', fromAccountId: 'from',
        toAccountId: 'to', amount: const Money(1000),
      ), throwsStateError);
      expect((await repository.getMoneyAccountById('from'))!.currentBalance, const Money(10000));
      expect((await repository.getMoneyAccountById('to'))!.currentBalance, const Money(2000));
      expect(await repository.getMoneyTransfers(), isEmpty);
      expect(await db.select(db.moneyAccountMovements).get(), isEmpty);
      expect(
        (await repository.getMoneyAccounts(merchantId: 'm-repo-test', branchId: 'b-repo-test'))
            .map((account) => account.id),
        ['from'],
      );
    });

    test('checks that the transfer currency matches the branch accounts', () async {
      await repository.seedDefaultPartiesIfEmpty('m-repo-test', 'b-repo-test');
      final accounts = await repository.getMoneyAccounts(
        merchantId: 'm-repo-test', branchId: 'b-repo-test',
      );
      await expectLater(repository.transferMoney(
        merchantId: 'm-repo-test', branchId: 'b-repo-test',
        fromAccountId: accounts.first.id, toAccountId: accounts.last.id,
        amount: const Money(1000, currency: Currency.usd),
      ), throwsStateError);
      expect(await repository.getMoneyTransfers(), isEmpty);
    });

    test('posts two opposite legs and safely retries the same transfer', () async {
      for (final (id, balance) in [('from', 10000), ('to', 2000)]) {
        await db.into(db.moneyAccounts).insert(MoneyAccountsCompanion.insert(
          id: id, merchantId: 'm-repo-test', branchId: const Value('b-repo-test'),
          name: id, type: 'bank', currentBalance: Value(balance),
        ));
      }
      Future<void> transfer(Money amount) => repository.transferMoney(
        merchantId: 'm-repo-test', branchId: 'b-repo-test',
        fromAccountId: 'from', toAccountId: 'to', transactionId: 'transfer-once',
        amount: amount,
      );
      await transfer(const Money(2500));
      await transfer(const Money(2500));
      await expectLater(transfer(const Money(2600)), throwsStateError);

      expect(await repository.getMoneyTransfers(), hasLength(1));
      final movements = await db.select(db.moneyAccountMovements).get();
      final legs = movements.where((row) => row.transactionId == 'transfer-once');
      expect(legs.map((row) => row.signedAmount), unorderedEquals([-2500, 2500]));
      expect(legs.every((row) => row.currency == 'EGP' && row.shiftId == null), isTrue);
      for (final (id, expected) in [('from', 7500), ('to', 4500)]) {
        final rebuilt = movements.where((row) => row.accountId == id)
            .fold<int>(0, (balance, row) => balance + row.signedAmount);
        expect(rebuilt, expected);
        expect((await repository.getMoneyAccountById(id))!.currentBalance, Money(expected));
      }
    });

    test('attributes cash movements only to a matching open shift', () async {
      await repository.seedDefaultPartiesIfEmpty('m-repo-test', 'b-repo-test');
      final drawer = (await repository.getMoneyAccounts(branchId: 'b-repo-test'))
          .firstWhere((account) => account.isDefault);
      await db.into(db.users).insert(UsersCompanion.insert(
        id: 'cashier', merchantId: 'm-repo-test', branchId: const Value('b-repo-test'),
        name: 'Cashier', role: 'cashier', pinHash: 'fixture',
      ));
      await db.into(db.devices).insert(DevicesCompanion.insert(
        id: 'pos', merchantId: 'm-repo-test', branchId: const Value('b-repo-test'),
        deviceName: 'POS', platform: 'windows',
      ));
      final now = DateTime.now();
      await db.into(db.cashShifts).insert(CashShiftsCompanion.insert(
        id: 'shift', merchantId: 'm-repo-test', branchId: 'b-repo-test',
        userId: const Value('cashier'), deviceId: const Value('pos'),
        shiftNumber: 1, openedAt: now, openingCash: 900,
      ));
      final ledger = MoneyAccountLedger(db);
      Future<void> post(String id, String device) => ledger.post(
        merchantId: 'm-repo-test', branchId: 'b-repo-test', accountId: drawer.id,
        transactionId: id, kind: 'sale', signedAmount: 500, effectiveAt: now,
        actorId: 'cashier', deviceId: device,
      );
      await post('matched', 'pos');
      await post('unmatched', 'unknown');
      final moves = await db.select(db.moneyAccountMovements).get();
      final matched = moves.singleWhere((row) => row.transactionId == 'matched');
      final unmatched = moves.singleWhere((row) => row.transactionId == 'unmatched');
      expect(matched.shiftId, 'shift');
      expect(matched.actorId, 'cashier');
      expect(matched.deviceId, 'pos');
      expect(unmatched.shiftId, isNull);
      expect(unmatched.deviceId, isNull);
      expect((await repository.getMoneyAccountById(drawer.id))!.currentBalance, const Money(1000));
    });

    test('account metadata edits keep the posted balance and opening intact', () async {
      await repository.seedDefaultPartiesIfEmpty('m-repo-test', 'b-repo-test');
      final accounts = await repository.getMoneyAccounts(branchId: 'b-repo-test');
      final drawer = accounts.firstWhere((account) => account.isDefault);
      final wallet = accounts.singleWhere((account) => !account.isDefault);
      await repository.transferMoney(
        merchantId: 'm-repo-test', branchId: 'b-repo-test',
        fromAccountId: wallet.id, toAccountId: drawer.id, amount: const Money(500),
      );
      await repository.saveMoneyAccount(drawer.copyWith(name: 'Renamed drawer'));
      await expectLater(repository.saveMoneyAccount(
        drawer.copyWith(openingBalance: const Money(500)),
      ), throwsStateError);

      final updated = (await repository.getMoneyAccountById(drawer.id))!;
      expect(updated.name, 'Renamed drawer');
      expect(updated.openingBalance, Money.zero());
      expect(updated.currentBalance, const Money(500));
    });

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
      final ledger = await db.select(db.moneyAccountMovements).get();
      final receipt = ledger.singleWhere((row) => row.transactionId == collectionTx.id);
      expect(receipt.kind, 'customer_receipt');
      expect(receipt.signedAmount, 40000);
    });

    test('recordPartyTransaction supplier settlement reduces payable and decreases cash drawer', () async {
      await repository.seedDefaultPartiesIfEmpty('m-repo-test', 'b-repo-test');
      final accounts = await repository.getMoneyAccounts(merchantId: 'm-repo-test');
      final cashDrawer = accounts.firstWhere((a) => a.isDefault).copyWith(
        id: 'supplier-drawer',
        openingBalance: const Money(100000),
        currentBalance: const Money(100000),
      );
      await repository.saveMoneyAccount(cashDrawer);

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
      final ledger = await db.select(db.moneyAccountMovements).get();
      final opening = ledger.singleWhere((row) => row.transactionId == cashDrawer.id);
      expect(opening.kind, 'opening');
      expect(opening.signedAmount, 100000);
      final payment = ledger.singleWhere((row) => row.transactionId == paymentTx.id);
      expect(payment.kind, 'supplier_payment');
      expect(payment.signedAmount, -30000);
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

    test('creates new bank account with opening balance, switches default, and rejects empty name', () async {
      await repository.seedDefaultPartiesIfEmpty('m-repo-test', 'b-repo-test');
      final initialAccounts = await repository.getMoneyAccounts(
        merchantId: 'm-repo-test',
        branchId: 'b-repo-test',
      );
      final oldDefault = initialAccounts.singleWhere((a) => a.isDefault);

      // Empty name rejected
      await expectLater(
        repository.saveMoneyAccount(
          MoneyAccount(
            id: 'acc-empty-name',
            merchantId: 'm-repo-test',
            branchId: 'b-repo-test',
            name: '   ',
            type: MoneyAccountType.bank,
          ),
        ),
        throwsArgumentError,
      );

      // Create bank account with opening balance
      final bank = MoneyAccount(
        id: 'acc-bank-1',
        merchantId: 'm-repo-test',
        branchId: 'b-repo-test',
        name: '  حساب البنك الأهلي  ',
        type: MoneyAccountType.bank,
        openingBalance: const Money(500000),
        currentBalance: const Money(500000),
        isDefault: false,
      );
      await repository.saveMoneyAccount(bank);

      final created = (await repository.getMoneyAccountById('acc-bank-1'))!;
      expect(created.name, 'حساب البنك الأهلي');
      expect(created.type, MoneyAccountType.bank);
      expect(created.openingBalance, const Money(500000));
      expect(created.currentBalance, const Money(500000));
      expect(created.isDefault, isFalse);

      // Update name, type, and make default
      await repository.saveMoneyAccount(
        created.copyWith(
          name: 'بنك مصر الرئيسي',
          type: MoneyAccountType.posTerminal,
          isDefault: true,
        ),
      );

      final updated = (await repository.getMoneyAccountById('acc-bank-1'))!;
      final oldDefaultAfter =
          (await repository.getMoneyAccountById(oldDefault.id))!;
      expect(updated.name, 'بنك مصر الرئيسي');
      expect(updated.type, MoneyAccountType.posTerminal);
      expect(updated.isDefault, isTrue);
      expect(updated.openingBalance, const Money(500000));
      expect(updated.currentBalance, const Money(500000));
      expect(oldDefaultAfter.isDefault, isFalse);
    });
  });
}
