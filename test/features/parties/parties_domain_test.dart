import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/money/money.dart';
import 'package:mini_business_os/features/parties/domain/models/customer.dart';
import 'package:mini_business_os/features/parties/domain/models/supplier.dart';
import 'package:mini_business_os/features/parties/domain/models/money_account.dart';
import 'package:mini_business_os/features/parties/domain/models/party_transaction.dart';

void main() {
  group('Customer Domain Model Unit Tests', () {
    test('creates customer with zero balance by default and computes debt state accurately', () {
      final customer = Customer(
        id: 'c-1',
        merchantId: 'm-1',
        name: 'ورشة الفردوس للأزياء',
      );

      expect(customer.openingBalance, Money.zero());
      expect(customer.currentBalance, Money.zero());
      expect(customer.isSettled, true);
      expect(customer.isDebtor, false);
      expect(customer.isCreditor, false);
    });

    test('detects debtor, creditor, and credit limit breach states', () {
      // Customer owes 6,000 EGP (credit limit is 5,000 EGP)
      final debtor = Customer(
        id: 'c-2',
        merchantId: 'm-1',
        name: 'أتيليه مروة',
        creditLimit: const Money(500000), // 5,000.00 EGP
        currentBalance: const Money(600000), // 6,000.00 EGP
      );

      expect(debtor.isDebtor, true);
      expect(debtor.isCreditor, false);
      expect(debtor.isSettled, false);
      expect(debtor.isCreditLimitExceeded, true);

      // Customer has advance credit of 1,000 EGP
      final creditor = Customer(
        id: 'c-3',
        merchantId: 'm-1',
        name: 'مصنع الأمل',
        currentBalance: const Money(-100000), // -1,000.00 EGP
      );

      expect(creditor.isDebtor, false);
      expect(creditor.isCreditor, true);
      expect(creditor.isCreditLimitExceeded, false);
    });
  });

  group('Supplier Domain Model Unit Tests', () {
    test('computes payables, advance credit, and settled states', () {
      final supplier = Supplier(
        id: 's-1',
        merchantId: 'm-1',
        name: 'شركة مصر للغزل والنسيج',
        currentBalance: const Money(250000), // 2,500.00 EGP payable
      );

      expect(supplier.hasPayable, true);
      expect(supplier.hasAdvanceCredit, false);
      expect(supplier.isSettled, false);

      final advanceSupplier = Supplier(
        id: 's-2',
        merchantId: 'm-1',
        name: 'وكيل خيوط تركيا',
        currentBalance: const Money(-50000), // 500.00 EGP advance deposit
      );

      expect(advanceSupplier.hasPayable, false);
      expect(advanceSupplier.hasAdvanceCredit, true);
      expect(advanceSupplier.isSettled, false);
    });
  });

  group('MoneyAccount Domain Model Unit Tests', () {
    test('parses types and provides localized Arabic names', () {
      expect(MoneyAccountType.cash.arabicName, contains('كاش'));
      expect(MoneyAccountType.bank.arabicName, contains('بنكي'));
      expect(MoneyAccountType.wallet.arabicName, contains('محفظة إلكترونية'));
      expect(MoneyAccountType.posTerminal.arabicName, contains('نقاط بيع'));
      expect(MoneyAccountType.posTerminal.englishName, contains('POS'));

      expect(MoneyAccountType.fromString('cash'), MoneyAccountType.cash);
      expect(MoneyAccountType.fromString('wallet'), MoneyAccountType.wallet);
      expect(MoneyAccountType.fromString('bank'), MoneyAccountType.bank);
      expect(MoneyAccountType.fromString('pos_terminal'), MoneyAccountType.posTerminal);
    });

    test('creates MoneyAccount with zero float Money balances', () {
      final account = MoneyAccount(
        id: 'ma-1',
        merchantId: 'm-1',
        name: 'درج الكاشير الرئيسي',
        type: MoneyAccountType.cash,
        openingBalance: const Money(150000), // 1,500.00 EGP
        isDefault: true,
      );

      expect(account.openingBalance, const Money(150000));
      expect(account.currentBalance, const Money(150000));
      expect(account.isDefault, true);
    });
  });

  group('PartyTransaction Domain Model Unit Tests', () {
    test('defines correct Arabic transaction types and directions', () {
      expect(PartyTransactionType.paymentCollection.arabicName, 'سند قبض / تحصيل');
      expect(PartyTransactionType.paymentSettlement.arabicName, 'سند دفع / سداد');
      expect(PartyTransactionType.openingBalance.arabicName, 'رصيد افتتاحي');
      expect(PartyTransactionType.invoice.arabicName, 'فاتورة');

      expect(TransactionDirection.debit.arabicName, 'مدين (+)');
      expect(TransactionDirection.credit.arabicName, 'دائن (-)');

      final tx = PartyTransaction(
        id: 'pt-1',
        merchantId: 'm-1',
        branchId: 'b-1',
        partyType: PartyType.customer,
        partyId: 'c-1',
        transactionType: PartyTransactionType.paymentCollection,
        amount: const Money(50000),
        direction: TransactionDirection.credit,
        moneyAccountId: 'ma-cash',
      );

      expect(tx.partyType, PartyType.customer);
      expect(tx.amount.minorUnits, 50000);
      expect(tx.direction, TransactionDirection.credit);
    });
  });
}
