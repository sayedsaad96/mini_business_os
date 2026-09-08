import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/money/money.dart';
import 'package:mini_business_os/features/parties/data/repositories/party_repository_impl.dart';
import 'package:mini_business_os/features/parties/domain/models/customer.dart';
import 'package:mini_business_os/features/parties/domain/models/supplier.dart';
import 'package:mini_business_os/features/parties/domain/models/party_transaction.dart';
import 'package:mini_business_os/features/parties/domain/repositories/party_repository.dart';
import 'package:mini_business_os/features/parties/presentation/cubit/parties_cubit.dart';
import 'package:mini_business_os/features/parties/presentation/cubit/parties_state.dart';

void main() {
  late AppDatabase db;
  late PartyRepository repository;
  late PartiesCubit cubit;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    repository = PartyRepositoryImpl(db);
    cubit = PartiesCubit(repository);

    // Setup prerequisites: merchant & branch
    await db.into(db.merchants).insert(
          MerchantsCompanion.insert(
            id: 'm-cubit-test',
            merchantCode: 'M-001',
            businessName: 'محل البركة لمستلزمات الملابس',
            businessPreset: 'garment_supplies',
          ),
        );

    await db.into(db.branches).insert(
          BranchesCompanion.insert(
            id: 'b-cubit-test',
            branchCode: 'B-01',
            merchantId: 'm-cubit-test',
            name: 'الفرع الرئيسي',
          ),
        );
  });

  tearDown(() async {
    await cubit.close();
    await db.close();
  });

  group('PartiesCubit Unit Tests', () {
    test('initial state is PartiesInitial', () {
      expect(cubit.state, isA<PartiesInitial>());
    });

    test('loadParties seeds defaults and emits PartiesLoaded with customers, accounts and metrics', () async {
      await cubit.loadParties(merchantId: 'm-cubit-test', branchId: 'b-cubit-test');

      expect(cubit.state, isA<PartiesLoaded>());
      final loaded = cubit.state as PartiesLoaded;

      // Seeded customer and cash drawer should be loaded
      expect(loaded.customers.length, 1);
      expect(loaded.customers.first.name, 'عميل نقدي عام');
      expect(loaded.moneyAccounts.length, 2);
      expect(loaded.totalReceivables, Money.zero());
      expect(loaded.totalPayables, Money.zero());
      expect(loaded.activeTab, 0);
    });

    test('switchTab changes active tab index in state', () async {
      await cubit.loadParties(merchantId: 'm-cubit-test', branchId: 'b-cubit-test');
      cubit.switchTab(1);

      final state = cubit.state as PartiesLoaded;
      expect(state.activeTab, 1);
    });

    test('saveCustomer saves customer and updates state', () async {
      await cubit.loadParties(merchantId: 'm-cubit-test', branchId: 'b-cubit-test');

      final newCustomer = Customer(
        id: 'c-new',
        merchantId: 'm-cubit-test',
        name: 'مشغل الياسمين',
        phone: '01099998888',
      );

      await cubit.saveCustomer(
        newCustomer,
        initialBalance: const Money(200000), // 2,000 EGP debtor
        branchId: 'b-cubit-test',
      );

      final loaded = cubit.state as PartiesLoaded;
      expect(loaded.customers.length, 2);
      expect(loaded.customers.any((c) => c.name == 'مشغل الياسمين'), true);
      expect(loaded.totalReceivables, const Money(200000));
    });

    test('saveSupplier saves supplier and updates state', () async {
      await cubit.loadParties(merchantId: 'm-cubit-test', branchId: 'b-cubit-test');

      final newSupplier = Supplier(
        id: 's-new',
        merchantId: 'm-cubit-test',
        name: 'مؤسسة الغزل والنسيج',
      );

      await cubit.saveSupplier(
        newSupplier,
        initialBalance: const Money(350000), // 3,500 EGP payable
        branchId: 'b-cubit-test',
      );

      final loaded = cubit.state as PartiesLoaded;
      expect(loaded.suppliers.length, 1);
      expect(loaded.suppliers.first.name, 'مؤسسة الغزل والنسيج');
      expect(loaded.totalPayables, const Money(350000));
    });

    test('recordTransaction updates balance and refreshes ledger', () async {
      await cubit.loadParties(merchantId: 'm-cubit-test', branchId: 'b-cubit-test');

      // Add customer with 1,000 EGP debt
      final cust = Customer(
        id: 'c-ledger-test',
        merchantId: 'm-cubit-test',
        name: 'عميل بالآجل',
      );
      await cubit.saveCustomer(cust, initialBalance: const Money(100000), branchId: 'b-cubit-test');

      // Record collection of 300 EGP
      final tx = PartyTransaction(
        id: 'pt-col-1',
        merchantId: 'm-cubit-test',
        branchId: 'b-cubit-test',
        partyType: PartyType.customer,
        partyId: 'c-ledger-test',
        transactionType: PartyTransactionType.paymentCollection,
        amount: const Money(30000),
        direction: TransactionDirection.credit,
      );

      await cubit.recordTransaction(tx, merchantId: 'm-cubit-test', branchId: 'b-cubit-test');

      final loaded = cubit.state as PartiesLoaded;
      final updatedCust = loaded.customers.firstWhere((c) => c.id == 'c-ledger-test');
      expect(updatedCust.currentBalance, const Money(70000)); // 1000 - 300 = 700 EGP
      expect(loaded.selectedPartyTransactions.length, 2); // opening + collection
    });
  });
}
