import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/di/injection.dart';
import 'package:mini_business_os/features/activation/domain/models/business_preset.dart';
import 'package:mini_business_os/features/activation/domain/repositories/activation_repository.dart';
import 'package:mini_business_os/features/shifts/presentation/screens/cash_shift_screen.dart';

import '../../support/staff_pin_fixture.dart';

void main() {
  late AppDatabase db;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await setupTestInjection(testDb: db);

    final actRepo = getIt<ActivationRepository>();
    await actRepo.activateDevice(
      activationCode: 'ACT-GENERAL-2026',
      deviceName: 'POS 1',
        ownerPin: '7416',
      customPreset: BusinessPreset.supermarket,
    );
  });

  tearDown(() async {
    await db.close();
  });

  group('CashShiftScreen Widget Tests', () {
    testWidgets('CashShiftScreen displays open shift form when no active shift exists', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: CashShiftScreen(),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('إدارة الخزينة والوردية (Cash Shift)'), findsOneWidget);
      expect(find.text('الخزينة مقفلة حالياً'), findsOneWidget);
      expect(find.text('بدء وردية جديدة (فتح الخزينة)'), findsOneWidget);
    });
  });
}
