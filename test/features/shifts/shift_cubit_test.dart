import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/money/money.dart';
import 'package:mini_business_os/features/shifts/data/repositories/shift_repository_impl.dart';
import 'package:mini_business_os/features/shifts/presentation/cubit/shift_cubit.dart';

void main() {
  late AppDatabase db;
  late ShiftRepositoryImpl shiftRepo;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    shiftRepo = ShiftRepositoryImpl.forTesting(db);

    await db.into(db.merchants).insert(
          MerchantsCompanion.insert(
            id: 'm-sc-1',
            merchantCode: 'M-SC-01',
            businessName: 'محل الورديات',
            businessPreset: 'retail',
          ),
        );

    await db.into(db.branches).insert(
          BranchesCompanion.insert(
            id: 'b-sc-1',
            branchCode: 'B-01',
            merchantId: 'm-sc-1',
            name: 'الفرع الرئيسي',
          ),
        );

    await db.into(db.moneyAccounts).insert(
          MoneyAccountsCompanion.insert(
            id: 'acc-drawer-1',
            merchantId: 'm-sc-1',
            branchId: const Value('b-sc-1'),
            name: 'درج الكاشير',
            type: 'cash',
            currentBalance: const Value(50000),
          ),
        );
  });

  tearDown(() async {
    await db.close();
  });

  group('ShiftCubit Tests', () {
    test('loadActiveShift correctly detects no active shift, opens shift, and closes shift', () async {
      final cubit = ShiftCubit(shiftRepo);

      await cubit.loadActiveShift(branchId: 'b-sc-1');
      expect(cubit.state.hasActiveShift, isFalse);
      expect(cubit.state.history.isEmpty, isTrue);

      // Open shift with 500.00 EGP
      final opened = await cubit.openShift(
        merchantId: 'm-sc-1',
        branchId: 'b-sc-1',
        openingCash: const Money(50000),
      );
      expect(opened, isTrue);
      expect(cubit.state.hasActiveShift, isTrue);
      expect(cubit.state.activeShift?.shiftNumber, equals(1));
      expect(cubit.state.summary?.openingCash.minorUnits, equals(50000));

      // Close shift with 490.00 EGP (10.00 EGP deficit = -1000 minor units)
      final closed = await cubit.closeShift(
        actualCash: const Money(49000),
        closingNotes: 'عجز 10 ج.م فكة',
      );

      expect(closed, isNotNull);
      expect(closed!.isClosed, isTrue);
      expect(closed.variance?.minorUnits, equals(-1000));
      expect(cubit.state.hasActiveShift, isFalse);
      expect(cubit.state.justClosedShift?.id, equals(closed.id));
      expect(cubit.state.history.length, equals(1));
    });
  });
}
