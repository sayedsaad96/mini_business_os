import 'package:drift/drift.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/di/injection.dart';
import 'package:mini_business_os/features/auth/data/repositories/staff_repository_impl.dart';
import 'package:mini_business_os/features/auth/domain/models/user_role.dart';
import 'package:mini_business_os/features/auth/domain/services/staff_auth_service.dart';
import 'package:mini_business_os/features/expenses/domain/repositories/expense_repository.dart';

import 'staff_pin_fixture.dart';

Future<ExpenseRepository> expenseRepositoryForFixture(
  AppDatabase db,
  String merchantId,
  String branchId,
) async {
  await setupTestInjection(testDb: db);
  const deviceId = 'expense-fixture-device';
  await db
      .into(db.devices)
      .insert(
        DevicesCompanion.insert(
          id: deviceId,
          merchantId: merchantId,
          branchId: Value(branchId),
          deviceName: 'Expense register',
          platform: 'test',
        ),
      );
  final owner =
      await StaffRepositoryImpl(
        db,
        credentials: testStaffPinCredentials(db),
      ).createStaffMember(
        merchantId: merchantId,
        branchId: branchId,
        name: 'Owner',
        role: UserRole.owner,
        pin: '7416',
      );
  final signedIn = await getIt<StaffAuthService>().switchActiveUser(
    userId: owner.id,
    pin: '7416',
  );
  if (!signedIn) throw StateError('Could not authenticate the fixture owner');
  await db
      .into(db.cashShifts)
      .insert(
        CashShiftsCompanion.insert(
          id: 'expense-fixture-shift',
          merchantId: merchantId,
          branchId: branchId,
          userId: Value(owner.id),
          deviceId: const Value(deviceId),
          shiftNumber: 1,
          openedAt: DateTime.now(),
          openingCash: 0,
        ),
      );
  return getIt<ExpenseRepository>();
}
