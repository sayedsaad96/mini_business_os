import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/money/money.dart';
import 'package:mini_business_os/features/expenses/domain/models/expense.dart';
import 'package:mini_business_os/features/expenses/domain/models/expense_category.dart';

void main() {
  group('Expense Domain Models Tests', () {
    test('ExpenseCategory standard categories exist and findById returns correct category', () {
      expect(ExpenseCategory.standardCategories.length, greaterThanOrEqualTo(8));

      final rent = ExpenseCategory.findById('rent');
      expect(rent.id, equals('rent'));
      expect(rent.nameArabic, equals('إيجار المحل'));

      final fallback = ExpenseCategory.findById('unknown_non_existent');
      expect(fallback.id, equals('other'));
    });

    test('Expense model holds zero-float Money amount and supports copyWith', () {
      final now = DateTime.now();
      final expense = Expense(
        id: 'exp-1',
        merchantId: 'm-1',
        branchId: 'b-1',
        moneyAccountId: 'acc-1',
        moneyAccountName: 'درج الكاشير',
        categoryId: 'utilities',
        categoryName: 'كهرباء ومياه وإنترنت',
        amount: const Money(35050), // 350.50 EGP
        paymentMethod: 'cash',
        recipientName: 'محصل شركة الكهرباء',
        receiptNumber: 'ELEC-1234',
        notes: 'فاتورة أغسطس',
        expenseDate: now,
        createdAt: now,
      );

      expect(expense.amount.minorUnits, equals(35050));
      expect(expense.amount.majorUnits, equals(350.50));
      expect(expense.paymentMethod, equals('cash'));

      final updated = expense.copyWith(
        amount: const Money(40000),
        notes: 'تم تعديل الفاتورة',
      );

      expect(updated.amount.minorUnits, equals(40000));
      expect(updated.notes, equals('تم تعديل الفاتورة'));
      expect(updated.id, equals('exp-1'));
    });
  });
}
