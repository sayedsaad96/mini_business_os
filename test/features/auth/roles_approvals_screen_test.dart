import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mini_business_os/core/ui/app_card.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/di/injection.dart';
import 'package:mini_business_os/features/auth/data/repositories/staff_repository_impl.dart';
import 'package:mini_business_os/features/auth/domain/models/approval_action.dart';
import 'package:mini_business_os/features/auth/domain/models/user_role.dart';
import 'package:mini_business_os/features/auth/domain/repositories/approval_repository.dart';
import 'package:mini_business_os/features/auth/domain/services/staff_auth_service.dart';
import 'package:mini_business_os/features/auth/presentation/cubit/approval_audit_cubit.dart';
import 'package:mini_business_os/features/auth/presentation/cubit/policy_settings_cubit.dart';
import 'package:mini_business_os/features/auth/presentation/cubit/staff_management_cubit.dart';
import 'package:mini_business_os/features/auth/presentation/dialogs/manager_override_dialog.dart';
import 'package:mini_business_os/features/auth/presentation/screens/approval_audit_screen.dart';
import 'package:mini_business_os/features/auth/presentation/screens/policy_settings_screen.dart';
import 'package:mini_business_os/features/auth/presentation/screens/staff_management_screen.dart';

import '../../support/staff_pin_fixture.dart';

void main() {
  late AppDatabase db;
  const merchantId = 'm-scr-1';
  const branchId = 'b-scr-1';

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await setupTestInjection(testDb: db);

    // Setup base merchant and branch
    await db.into(db.merchants).insert(
          MerchantsCompanion.insert(
            id: merchantId,
            merchantCode: 'M-SCR-01',
            businessName: 'متجر الاختبارات',
            businessPreset: 'general_retail',
          ),
        );

    await db.into(db.branches).insert(
          BranchesCompanion.insert(
            id: branchId,
            branchCode: 'B-01',
            merchantId: merchantId,
            name: 'الفرع التجريبي',
          ),
        );

    // Seed Owner and Cashier
    await db.into(db.devices).insert(DevicesCompanion.insert(id: 'register', merchantId: merchantId,
      branchId: const Value(branchId), deviceName: 'Register', platform: 'test'));
    final staffRepo = StaffRepositoryImpl(db, credentials: testStaffPinCredentials(db));
    final owner = await staffRepo.createStaffMember(
      merchantId: merchantId,
      branchId: branchId,
      name: 'سعيد المالك',
      role: UserRole.owner,
      pin: '9999',
    );
    expect(await getIt<StaffAuthService>().switchActiveUser(userId: owner.id, pin: '9999'), isTrue);

    await staffRepo.createStaffMember(
      merchantId: merchantId,
      branchId: branchId,
      name: 'أحمد الكاشير',
      role: UserRole.cashier,
      pin: '1234',
    );

    await staffRepo.createStaffMember(
      merchantId: merchantId,
      branchId: branchId,
      name: 'طارق المدير',
      role: UserRole.manager,
      pin: '5555',
    );
  });

  tearDown(() async {
    await db.close();
  });

  group('Roles & Approvals Presentation Screens & Dialogs Tests', () {
    testWidgets('StaffManagementScreen renders team list and add button', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: MultiBlocProvider(
            providers: [
              BlocProvider<StaffManagementCubit>(
                create: (_) => getIt<StaffManagementCubit>()
                  ..loadStaff(merchantId: merchantId, branchId: branchId),
              ),
            ],
            child: const StaffManagementScreen(
              merchantId: merchantId,
              branchId: branchId,
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('فريق العمل والصلاحيات'), findsOneWidget);
      expect(find.text('سعيد المالك'), findsOneWidget);
      expect(find.text('أحمد الكاشير'), findsOneWidget);
      expect(find.text('طارق المدير'), findsOneWidget);
      expect(find.byType(FloatingActionButton), findsOneWidget);
    });

    testWidgets('adds staff member from dialog without ProviderNotFoundException', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: BlocProvider<StaffManagementCubit>(
            create: (_) => getIt<StaffManagementCubit>()
              ..loadStaff(merchantId: merchantId, branchId: branchId),
            child: const StaffManagementScreen(
              merchantId: merchantId,
              branchId: branchId,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();

      final dialogFields = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      );
      await tester.enterText(dialogFields.at(0), 'سيد سعد');
      await tester.enterText(dialogFields.at(1), '4321');
      await tester.tap(find.widgetWithText(FilledButton, 'إضافة'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('سيد سعد'), findsOneWidget);
    });

    testWidgets('owner selects a fresh role and PIN for pending staff', (tester) async {
      await db.into(db.users).insert(UsersCompanion.insert(
        id: 'restored-staff', merchantId: merchantId, branchId: const Value(branchId),
        name: 'موظف مستعاد', role: 'owner', pinHash: '', isActive: const Value(false),
      ));
      await tester.pumpWidget(MaterialApp(home: BlocProvider(
        create: (_) => getIt<StaffManagementCubit>()..loadStaff(merchantId: merchantId, branchId: branchId),
        child: const StaffManagementScreen(merchantId: merchantId, branchId: branchId),
      )));
      await tester.pumpAndSettle();

      expect(find.text('بانتظار إعادة التسجيل'), findsOneWidget);
      final staffCard = find.ancestor(of: find.text('موظف مستعاد'), matching: find.byType(AppCard));
      await tester.tap(find.descendant(of: staffCard, matching: find.byType(PopupMenuButton<String>)));
      await tester.pumpAndSettle();
      expect(find.text('تنشيط الحساب'), findsNothing);
      await tester.tap(find.text('إعادة تسجيل الموظف'));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(FilledButton, 'إعادة تسجيل الموظف'));
      await tester.pumpAndSettle();
      expect(find.text('اختر الدور الوظيفي'), findsOneWidget);
      await tester.tap(find.byType(DropdownButtonFormField<UserRole>));
      await tester.pumpAndSettle();
      final options = find.byType(DropdownMenuItem<UserRole>);
      expect(find.descendant(of: options, matching: find.text(UserRole.owner.arabicName)), findsNothing);
      await tester.tap(find.descendant(of: options, matching: find.text(UserRole.accountant.arabicName)).last);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), '5913');
      await tester.tap(find.widgetWithText(FilledButton, 'إعادة تسجيل الموظف'));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('بانتظار إعادة التسجيل'), findsNothing);
      expect(find.text(UserRole.accountant.arabicName), findsOneWidget);
    });

    testWidgets('PolicySettingsScreen renders limit configuration fields', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: MultiBlocProvider(
            providers: [
              BlocProvider<PolicySettingsCubit>(
                create: (_) => getIt<PolicySettingsCubit>()..loadPolicies(merchantId),
              ),
            ],
            child: const PolicySettingsScreen(merchantId: merchantId),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('سياسات وحدود الصلاحيات'), findsOneWidget);
      expect(find.text('صلاحيات الكاشير'), findsOneWidget);
      expect(find.text('صلاحيات المدير'), findsOneWidget);
      expect(find.text('حفظ السياسات'), findsOneWidget);
    });

    testWidgets('ApprovalAuditScreen renders log history and filter chips', (tester) async {
      final apprRepo = getIt<ApprovalRepository>();
      await apprRepo.recordApprovalLog(
        merchantId: merchantId,
        branchId: branchId,
        requestedByUserId: 'u-1',
        actionType: ApprovalActionType.discount,
        targetEntityId: 'sale-9',
        targetEntityDescription: 'فاتورة بيع INV-009',
        requestedValue: 'خصم 15%',
        policyLimit: 'سقف الكاشير 5%',
        status: 'approvedLocally',
        reason: 'موافقة شفهية',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: MultiBlocProvider(
            providers: [
              BlocProvider<ApprovalAuditCubit>(
                create: (_) => getIt<ApprovalAuditCubit>()
                  ..loadLogs(merchantId: merchantId, branchId: branchId),
              ),
            ],
            child: const ApprovalAuditScreen(
              merchantId: merchantId,
              branchId: branchId,
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('سجل تدقيق الموافقات والاستثناءات'), findsOneWidget);
      expect(find.text('فاتورة بيع INV-009'), findsOneWidget);
      expect(find.textContaining('خصم 15%'), findsOneWidget);
    });

    testWidgets('ManagerOverrideDialog renders exception details and handles approval', (tester) async {
      final action = ApprovalAction(
        type: ApprovalActionType.discount,
        targetEntityId: 'sale-1',
        targetEntityDescription: 'فاتورة بيع INV-001',
        requestedPercent: 12,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) {
                return ElevatedButton(
                  onPressed: () {
                    showDialog<bool>(
                      context: context,
                      builder: (_) => ManagerOverrideDialog(
                        merchantId: merchantId,
                        branchId: branchId,
                        requestedByUserId: 'u-cashier-1',
                        action: action,
                        policyLimitDescription: 'سقف الكاشير 5%',
                        requiredRole: UserRole.manager,
                      ),
                    );
                  },
                  child: const Text('فتح الموافقة'),
                );
              },
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      await tester.tap(find.text('فتح الموافقة'));
      await tester.pumpAndSettle();

      expect(find.text('موافقة واعتماد المدير'), findsOneWidget);
      expect(find.text('العملية: خصم 12%'), findsOneWidget);
      expect(find.text('سقف الكاشير 5%'), findsOneWidget);
      expect(find.text('إلغاء التجاوز'), findsOneWidget);
    });

    testWidgets('staff, policy, and audit screens self-provide cubits when opened standalone', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: StaffManagementScreen(
            merchantId: merchantId,
            branchId: branchId,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('فريق العمل والصلاحيات'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(
        const MaterialApp(
          home: PolicySettingsScreen(merchantId: merchantId),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('سياسات وحدود الصلاحيات'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(
        const MaterialApp(
          home: ApprovalAuditScreen(
            merchantId: merchantId,
            branchId: branchId,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('سجل تدقيق الموافقات والاستثناءات'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });
  });
}
