import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/features/owner/domain/models/decision_item.dart';
import 'package:mini_business_os/features/owner/presentation/cubit/decision_inbox_cubit.dart';
import 'package:mini_business_os/features/owner/presentation/widgets/decision_inbox_view.dart';
import 'package:mini_business_os/features/owner/presentation/widgets/owner_pin_confirm_dialog.dart';

import 'owner_cubits_test.dart';

void main() {
  group('OwnerPinConfirmDialog Widget Tests', () {
    testWidgets('entering 4 digits returns PIN', (tester) async {
      String? returnedPin;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () async {
                  returnedPin = await showOwnerPinConfirmDialog(
                    context,
                    title: 'تأكيد برمز المالك',
                    prompt: 'هذا الإجراء حساس ويتطلب رمز المالك',
                  );
                },
                child: const Text('افتح الحوار'),
              ),
            ),
          ),
        ),
      );

      // Open dialog
      await tester.tap(find.text('افتح الحوار'));
      await tester.pumpAndSettle();

      expect(find.text('تأكيد برمز المالك'), findsOneWidget);
      expect(find.text('هذا الإجراء حساس ويتطلب رمز المالك'), findsOneWidget);

      // Tap digits 1, 2, 3, 4
      await tester.tap(find.text('1'));
      await tester.pump();
      await tester.tap(find.text('2'));
      await tester.pump();
      await tester.tap(find.text('3'));
      await tester.pump();
      await tester.tap(find.text('4'));
      await tester.pumpAndSettle();

      expect(returnedPin, equals('1234'));
      expect(find.text('تأكيد برمز المالك'), findsNothing);
    });

    testWidgets('canceling dialog returns null', (tester) async {
      String? returnedPin = 'initial';

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () async {
                  returnedPin = await showOwnerPinConfirmDialog(
                    context,
                    title: 'تأكيد',
                  );
                },
                child: const Text('افتح'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('افتح'));
      await tester.pumpAndSettle();

      // Tap cancel
      final cancelBtn = find.text('إلغاء');
      expect(cancelBtn, findsOneWidget);
      await tester.tap(cancelBtn);
      await tester.pumpAndSettle();

      expect(returnedPin, isNull);
    });
  });

  group('DecisionInboxView Widget Tests', () {
    late MockOwnerRemoteRepository mockRepo;
    late DecisionInboxCubit cubit;

    final routineItem = DecisionItem(
      id: 'dec-routine',
      branchId: 'b-1',
      branchName: 'الفرع الرئيسي',
      requesterId: 'u-1',
      requesterName: 'علي الكاشير',
      category: DecisionCategory.discountOverride,
      title: 'طلب خصم على فاتورة',
      description: 'خصم 5% بقيمة 20.00 ج.م',
      requestedValue: 2000,
      thresholdLimit: 0,
      percentage: 5.0,
      status: DecisionStatus.pending,
      createdAt: DateTime.now(),
    );

    final sensitiveItem = DecisionItem(
      id: 'dec-sensitive',
      branchId: 'b-1',
      branchName: 'الفرع الرئيسي',
      requesterId: 'u-2',
      requesterName: 'محمود البائع',
      category: DecisionCategory.creditLimitOverride,
      title: 'تجاوز حد الائتمان',
      description: 'طلب بيع آجل لعميل بقيمة 5,000.00 ج.م',
      requestedValue: 500000,
      thresholdLimit: 300000,
      status: DecisionStatus.pending,
      createdAt: DateTime.now(),
    );

    final resolvedItem = DecisionItem(
      id: 'dec-resolved',
      branchId: 'b-1',
      branchName: 'الفرع الرئيسي',
      requesterId: 'u-1',
      requesterName: 'علي الكاشير',
      category: DecisionCategory.largeExpense,
      title: 'مصروفات نظافة',
      description: 'دفع فاتورة نظافة بقيمة 150.00 ج.م',
      requestedValue: 15000,
      thresholdLimit: 100000,
      status: DecisionStatus.approved,
      resolvedAt: DateTime.now(),
      resolvedBy: 'owner-1',
      createdAt: DateTime.now().subtract(const Duration(hours: 1)),
    );

    setUp(() {
      mockRepo = MockOwnerRemoteRepository();
      mockRepo.pendingDecisions = [routineItem, sensitiveItem];
      mockRepo.resolvedDecisions = [resolvedItem];
      cubit = DecisionInboxCubit(
        repository: mockRepo,
        merchantId: 'm-1',
      );
    });

    tearDown(() {
      cubit.close();
      mockRepo.dispose();
    });

    testWidgets('renders pending decisions with sensitive badges and categories', (tester) async {
      await cubit.loadDecisions();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: BlocProvider<DecisionInboxCubit>.value(
              value: cubit,
              child: const DecisionInboxView(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('بانتظار القرار'), findsOneWidget);
      expect(find.text('سجل القرارات'), findsOneWidget);

      expect(find.text('طلب خصم على فاتورة'), findsOneWidget);
      expect(find.text('تجاوز حد الائتمان'), findsOneWidget);

      // Sensitive badge
      expect(find.text('يتطلب رمز المالك'), findsOneWidget);

      // Requester names
      expect(find.textContaining('علي الكاشير'), findsOneWidget);
      expect(find.textContaining('محمود البائع'), findsOneWidget);
    });

    testWidgets('routine item approval triggers fast 1-tap approve without PIN dialog', (tester) async {
      await cubit.loadDecisions();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: BlocProvider<DecisionInboxCubit>.value(
              value: cubit,
              child: const DecisionInboxView(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Find approve button for routine item
      final routineApproveBtn = find.byKey(Key('approve_btn_${routineItem.id}'));
      expect(routineApproveBtn, findsOneWidget);

      await tester.tap(routineApproveBtn);
      await tester.pumpAndSettle();

      // Ensure no PIN dialog appeared and approve was called
      expect(find.text('تأكيد برمز المالك'), findsNothing);
      expect(mockRepo.lastApprovedId, equals(routineItem.id));
    });

    testWidgets('sensitive item approval opens PIN dialog and verifies PIN before approving', (tester) async {
      await cubit.loadDecisions();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: BlocProvider<DecisionInboxCubit>.value(
              value: cubit,
              child: const DecisionInboxView(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Find approve button for sensitive item
      final sensitiveApproveBtn = find.byKey(Key('approve_btn_${sensitiveItem.id}'));
      expect(sensitiveApproveBtn, findsOneWidget);

      await tester.tap(sensitiveApproveBtn);
      await tester.pumpAndSettle();

      // PIN dialog should be displayed
      expect(find.text('تأكيد برمز المالك'), findsOneWidget);

      // Tap PIN digits 1, 2, 3, 4
      await tester.tap(find.byKey(const Key('pin_key_1')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('pin_key_2')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('pin_key_3')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('pin_key_4')));
      await tester.pumpAndSettle();

      expect(mockRepo.lastApprovedId, equals(sensitiveItem.id));
    });

    testWidgets('rejection opens reason dialog and rejects decision with reason', (tester) async {
      await cubit.loadDecisions();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: BlocProvider<DecisionInboxCubit>.value(
              value: cubit,
              child: const DecisionInboxView(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final rejectBtn = find.byKey(Key('reject_btn_${routineItem.id}'));
      expect(rejectBtn, findsOneWidget);

      await tester.tap(rejectBtn);
      await tester.pumpAndSettle();

      // Prompt for rejection reason
      expect(find.text('سبب الرفض'), findsOneWidget);
      final reasonField = find.byType(TextField);
      expect(reasonField, findsOneWidget);

      await tester.enterText(reasonField, 'النسبة غير مبررة');
      await tester.pump();

      // Tap confirm rejection
      final confirmRejectBtn = find.text('تأكيد الرفض');
      expect(confirmRejectBtn, findsOneWidget);
      await tester.tap(confirmRejectBtn);
      await tester.pumpAndSettle();

      expect(mockRepo.lastRejectedId, equals(routineItem.id));
    });

    testWidgets('switching to resolved tab displays history items', (tester) async {
      await cubit.loadDecisions();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: BlocProvider<DecisionInboxCubit>.value(
              value: cubit,
              child: const DecisionInboxView(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Tap resolved tab
      await tester.tap(find.text('سجل القرارات'));
      await tester.pumpAndSettle();

      expect(find.text('مصروفات نظافة'), findsOneWidget);
      expect(find.text('تمت الموافقة'), findsOneWidget);
    });

    testWidgets('renders empty state when no pending decisions exist', (tester) async {
      mockRepo.pendingDecisions = [];
      await cubit.loadDecisions();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: BlocProvider<DecisionInboxCubit>.value(
              value: cubit,
              child: const DecisionInboxView(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('لا توجد قرارات معلقة'), findsOneWidget);
    });

    testWidgets('renders consumed, expired, cancelled, and emergency override badges in history', (tester) async {
      final now = DateTime.now();
      mockRepo.pendingDecisions = [];
      mockRepo.resolvedDecisions = [
        resolvedItem.copyWith(
          id: 'd-consumed',
          status: DecisionStatus.consumed,
          isEmergencyOverride: true,
          resolvedBy: 'المالك',
          resolutionNote: 'موافقة طارئة',
        ),
        resolvedItem.copyWith(
          id: 'd-expired',
          status: DecisionStatus.expired,
          resolvedAt: now,
        ),
        resolvedItem.copyWith(
          id: 'd-cancelled',
          status: DecisionStatus.cancelled,
          resolvedAt: now,
        ),
      ];
      await cubit.loadDecisions();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: BlocProvider<DecisionInboxCubit>.value(
              value: cubit,
              child: const DecisionInboxView(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('سجل القرارات'));
      await tester.pumpAndSettle();

      expect(find.text('مستهلكة'), findsOneWidget);
      expect(find.text('تجاوز طارئ'), findsOneWidget);
      expect(find.text('منتهية الصلاحية'), findsOneWidget);
      expect(find.text('ملغاة'), findsOneWidget);
      expect(find.text('بواسطة: المالك'), findsOneWidget);
    });
  });
}
