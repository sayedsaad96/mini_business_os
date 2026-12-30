import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/money/money.dart';
import 'package:mini_business_os/features/expenses/domain/models/expense_category.dart';
import 'package:mini_business_os/features/expenses/domain/repositories/expense_repository.dart';
import 'package:mini_business_os/features/expenses/presentation/cubit/expense_form_cubit.dart';
import 'package:mini_business_os/features/expenses/presentation/cubit/expenses_list_cubit.dart';
import 'package:mini_business_os/features/parties/data/repositories/party_repository_impl.dart';
import 'package:mini_business_os/features/parties/domain/models/customer.dart';
import 'package:mini_business_os/features/parties/domain/models/supplier.dart';
import 'package:mini_business_os/features/parties/presentation/cubit/disbursement_voucher_cubit.dart';
import 'package:mini_business_os/features/parties/presentation/cubit/receipt_voucher_cubit.dart';

import '../../support/fixture_expense_staff.dart';

void main() {
  late AppDatabase db;
  late ExpenseRepository expenseRepo;
  late PartyRepositoryImpl partyRepo;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    partyRepo = PartyRepositoryImpl(db);

    // Setup base merchant, branch, accounts, customer, supplier
    await db.into(db.merchants).insert(
          MerchantsCompanion.insert(
            id: 'm-1',
            merchantCode: 'M-01',
            businessName: 'تجارة تجريبية',
            businessPreset: 'retail',
          ),
        );

    await db.into(db.branches).insert(
          BranchesCompanion.insert(
            id: 'b-1',
            branchCode: 'B-01',
            merchantId: 'm-1',
            name: 'الفرع الرئيسي',
          ),
        );

    await db.into(db.moneyAccounts).insert(
          MoneyAccountsCompanion.insert(
            id: 'acc-drawer',
            merchantId: 'm-1',
            branchId: const Value('b-1'),
            name: 'درج الكاشير',
            type: 'cash',
            currentBalance: const Value(50000),
            isDefault: const Value(true),
          ),
        );

    await partyRepo.saveCustomer(
      Customer(
        id: 'cust-1',
        merchantId: 'm-1',
        branchId: 'b-1',
        name: 'عميل آجل',
        currentBalance: const Money(30000),
        openingBalance: const Money(30000),
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      ),
    );

    await partyRepo.saveSupplier(
      Supplier(
        id: 'sup-1',
        merchantId: 'm-1',
        branchId: 'b-1',
        name: 'مورد أقمشة',
        currentBalance: const Money(40000),
        openingBalance: const Money(40000),
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      ),
    );
    expenseRepo = await expenseRepositoryForFixture(db, 'm-1', 'b-1');
  });

  tearDown(() async {
    await db.close();
  });

  group('ExpenseFormCubit & ExpensesListCubit Tests', () {
    test('ExpenseFormCubit loads accounts and successfully submits an expense', () async {
      final cubit = ExpenseFormCubit(expenseRepo, partyRepo);

      await cubit.loadMoneyAccounts(merchantId: 'm-1', branchId: 'b-1');
      expect(cubit.state.moneyAccounts.length, equals(1));
      expect(cubit.state.selectedAccount?.id, equals('acc-drawer'));

      final category = ExpenseCategory.findById('rent');
      cubit.selectCategory(category);
      cubit.setAmount(const Money(15000)); // 150.00 EGP
      cubit.setRecipient('صاحب المحل');
      cubit.setNotes('إيجار جزئي');

      final success = await cubit.submitExpense(merchantId: 'm-1', branchId: 'b-1');
      expect(success, isTrue);
      expect(cubit.state.isSuccess, isTrue);

      final listCubit = ExpensesListCubit(expenseRepo);
      await listCubit.loadExpenses(merchantId: 'm-1', branchId: 'b-1');
      expect(listCubit.state.expenses.length, equals(1));
      expect(listCubit.state.totalAmount.minorUnits, equals(15000));
    });

    test('ExpenseFormCubit supports custom categories and ExpensesListCubit filters and resets cleanly', () async {
      final formCubit = ExpenseFormCubit(expenseRepo, partyRepo);
      await formCubit.loadMoneyAccounts(merchantId: 'm-1', branchId: 'b-1');

      // Record one standard expense
      formCubit.selectCategory(ExpenseCategory.findById('rent'));
      formCubit.setAmount(const Money(10000));
      expect(
        await formCubit.submitExpense(merchantId: 'm-1', branchId: 'b-1'),
        isTrue,
      );

      // Custom category mode rejects empty name
      final customForm = ExpenseFormCubit(expenseRepo, partyRepo);
      await customForm.loadMoneyAccounts(merchantId: 'm-1', branchId: 'b-1');
      customForm.selectCustomCategoryMode();
      customForm.setAmount(const Money(12000));
      expect(
        await customForm.submitExpense(merchantId: 'm-1', branchId: 'b-1'),
        isFalse,
      );
      expect(customForm.state.errorMessage, isNotNull);

      // Submit valid custom category
      customForm.setCustomCategoryName('  عمولة فنيين  ');
      expect(
        await customForm.submitExpense(merchantId: 'm-1', branchId: 'b-1'),
        isTrue,
      );
      const expectedCustomId = 'custom:عمولة_فنيين';

      // Reloading ExpenseFormCubit surfaces the saved custom category
      final reloadedForm = ExpenseFormCubit(expenseRepo, partyRepo);
      await reloadedForm.loadMoneyAccounts(merchantId: 'm-1', branchId: 'b-1');
      expect(
        reloadedForm.state.categories.any(
          (c) => c.id == expectedCustomId && c.nameArabic == 'عمولة فنيين',
        ),
        isTrue,
      );

      // ExpensesListCubit exposes customCategories, filters, and clears filter on null
      final listCubit = ExpensesListCubit(expenseRepo);
      await listCubit.loadExpenses(merchantId: 'm-1', branchId: 'b-1');
      expect(listCubit.state.expenses.length, 2);
      expect(
        listCubit.state.customCategories.map((c) => c.id),
        contains(expectedCustomId),
      );

      await listCubit.filterByCategory(expectedCustomId);
      expect(listCubit.state.selectedCategoryId, expectedCustomId);
      expect(listCubit.state.expenses.length, 1);
      expect(listCubit.state.expenses.single.categoryName, 'عمولة فنيين');

      await listCubit.filterByCategory(null);
      expect(listCubit.state.selectedCategoryId, isNull);
      expect(listCubit.state.expenses.length, 2);

      await formCubit.close();
      await customForm.close();
      await reloadedForm.close();
      await listCubit.close();
    });

    test('receipt customer list excludes the branch walk-in', () async {
      await partyRepo.seedDefaultPartiesIfEmpty('m-1', 'b-1');
      final walkIn = (await partyRepo.getCustomers(merchantId: 'm-1', branchId: 'b-1'))
          .singleWhere((customer) => customer.isWalkIn);
      final cubit = ReceiptVoucherCubit(partyRepo);
      await cubit.loadInitialData(merchantId: 'm-1', branchId: 'b-1', preselectedCustomerId: walkIn.id);
      expect(cubit.state.customers.any((customer) => customer.isWalkIn), isFalse);
      expect(cubit.state.selectedCustomer, isNull);
      await cubit.close();
    });

    test('ReceiptVoucherCubit loads customers, selects customer and records collection', () async {
      final cubit = ReceiptVoucherCubit(partyRepo);

      await cubit.loadInitialData(merchantId: 'm-1', branchId: 'b-1');
      expect(cubit.state.customers.length, equals(1));
      expect(cubit.state.moneyAccounts.length, equals(1));

      cubit.selectCustomer(cubit.state.customers.first);
      // Auto fills current balance: 30,000 minor units
      expect(cubit.state.amount.minorUnits, equals(30000));

      final success = await cubit.submitVoucher(merchantId: 'm-1', branchId: 'b-1');
      expect(success, isTrue);
      expect(cubit.state.isSuccess, isTrue);

      // Verify customer balance is reduced
      final updatedCust = await partyRepo.getCustomerById('cust-1');
      expect(updatedCust!.currentBalance.minorUnits, equals(0));
    });

    test('DisbursementVoucherCubit loads suppliers, selects supplier and records payment', () async {
      final cubit = DisbursementVoucherCubit(partyRepo);

      await cubit.loadInitialData(merchantId: 'm-1', branchId: 'b-1');
      expect(cubit.state.suppliers.length, equals(1));

      cubit.selectSupplier(cubit.state.suppliers.first);
      expect(cubit.state.amount.minorUnits, equals(40000));

      final success = await cubit.submitVoucher(merchantId: 'm-1', branchId: 'b-1');
      expect(success, isTrue);
      expect(cubit.state.isSuccess, isTrue);

      // Verify supplier balance is reduced
      final updatedSup = await partyRepo.getSupplierById('sup-1');
      expect(updatedSup!.currentBalance.minorUnits, equals(0));
    });
  });
}
