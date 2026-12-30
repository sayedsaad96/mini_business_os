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

    test('ExpenseCategory supports custom category identifiers and factory', () {
      expect(ExpenseCategory.isStandardId('rent'), isTrue);
      expect(ExpenseCategory.isStandardId('custom:tech_fee'), isFalse);
      expect(ExpenseCategory.isCustomId('custom:tech_fee'), isTrue);
      expect(ExpenseCategory.isCustomId('rent'), isFalse);

      final customId = ExpenseCategory.buildCustomCategoryId('  عمولة   فنيين  ');
      expect(customId, 'custom:عمولة_فنيين');
      expect(ExpenseCategory.isCustomId(customId), isTrue);

      final customCat = ExpenseCategory.custom(
        id: customId,
        name: 'عمولة فنيين',
      );
      expect(customCat.id, customId);
      expect(customCat.nameArabic, 'عمولة فنيين');
      expect(customCat.nameEnglish, 'عمولة فنيين');
    });
  });
}
