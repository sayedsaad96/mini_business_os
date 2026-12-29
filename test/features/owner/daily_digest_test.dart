import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/di/injection.dart';
import 'package:mini_business_os/core/time/business_time_zone.dart';
import 'package:mini_business_os/features/activation/domain/repositories/activation_repository.dart';
import 'package:mini_business_os/features/auth/domain/services/staff_auth_service.dart';
import 'package:mini_business_os/features/auth/domain/models/user_role.dart';
import 'package:mini_business_os/features/auth/domain/models/app_capability.dart';
import 'package:mini_business_os/features/auth/domain/repositories/staff_repository.dart';
import 'package:mini_business_os/features/commercial/domain/feature_access.dart';
import 'package:mini_business_os/features/owner/domain/models/branch_pulse_summary.dart';
import 'package:mini_business_os/features/owner/domain/models/data_freshness.dart';
import 'package:mini_business_os/features/owner/domain/models/owner_pulse_metrics.dart';
import 'package:mini_business_os/features/owner/domain/repositories/owner_remote_repository.dart';
import 'package:mini_business_os/features/owner/domain/services/daily_digest.dart';
import 'package:mini_business_os/features/owner/domain/services/owner_cloud_client.dart';
import 'package:mini_business_os/features/owner/presentation/widgets/daily_digest_screen.dart';

import '../../support/staff_pin_fixture.dart';

class _Pulse implements OwnerRemoteRepository {
  _Pulse(this.branch);
  final String branch;
  int amount = 120000;
  @override
  Future<OwnerPulseMetrics> getPulseMetrics(
    String merchantId, {
    String? branchId,
  }) async => OwnerPulseMetrics(
    totalSalesToday: amount,
    salesCountToday: 1,
    totalCollectionsToday: 70000,
    totalExpensesToday: 100,
    totalReceivables: 0,
    totalPayables: 0,
    totalCashInDrawers: 0,
    freshness: const DataFreshness.local(),
    branchSummaries: [
      BranchPulseSummary(
        branchId: branch,
        branchName: 'Main',
        salesToday: amount,
        salesCountToday: 1,
        collectionsToday: 70000,
        expensesToday: 100,
        cashVarianceToday: 0,
        businessDate: BusinessTimeZone.dateAt(DateTime.now(), 'Africa/Cairo'),
        freshness: const DataFreshness.local(),
      ),
    ],
  );
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('legacy pulse never acquires invented dates or optional totals', () {
    final input = <String, dynamic>{
      'branch_id': 'b',
      'totals': {
        'sales': '120000',
        'count': '1',
        'collections': '30000',
        'expenses': '0',
        'cash': '0',
        'receivables': '0',
        'payables': '0',
        'shifts': '0',
      },
    };
    final old = OwnerCloudBranchFreshness.fromJson(input);
    expect(old.businessDate, isNull);
    expect(old.totals!['digest_variance'], isNull);
    final updated = OwnerCloudBranchFreshness.fromJson({
      ...input,
      'business_date': '2026-12-27',
      'totals': {...input['totals'] as Map, 'digest_variance': '-150'},
    });
    expect(updated.businessDate, DateTime.utc(2026, 12, 27));
    expect(updated.totals!['digest_variance'], -150);
    expect(updated.totals!['digest_profit'], isNull);
  });
  final day = DateTime.utc(2026, 12, 27);
  final moment = DateTime.utc(2026, 12, 27, 18);
  DigestBranch branch(
    String id,
    int sales, {
    bool fresh = true,
    DateTime? businessDay,
    int? collections = 7000,
  }) => DigestBranch(
    id: id,
    name: id,
    businessDay: businessDay ?? day,
    timeZone: 'Africa/Cairo',
    sourceAt: moment.subtract(const Duration(minutes: 3)),
    fresh: fresh,
    sales: sales,
    collections: collections,
    expenses: 100,
    cashVariance: 0,
  );

  test('excludes delayed branches and adds an updated branch only once', () {
    final before = buildDailyDigest(
      asOf: moment,
      branches: [branch('one', 120000), branch('two', 80000, fresh: false)],
    );
    expect(before.total(DigestField.sales), 120000);
    expect(before.delayed.map((b) => b.name), ['two']);
    expect(before.complete, isFalse);
    final after = buildDailyDigest(
      asOf: moment,
      branches: [branch('one', 120000), branch('two', 90000)],
    );
    expect(after.total(DigestField.sales), 210000);
    expect(after.complete, isTrue);
    expect(before.contentKey, isNot(after.contentKey));
    expect(
      () => buildDailyDigest(
        asOf: moment,
        branches: [branch('one', 1), branch('one', 2)],
      ),
      throwsArgumentError,
    );
  });

  test('unknown data stays unknown and yesterday is excluded at midnight', () {
    final midnight = DateTime.utc(2026, 12, 27, 22, 10);
    final old = buildDailyDigest(
      asOf: midnight,
      branches: [branch('one', 120000, collections: null)],
    );
    expect(old.total(DigestField.sales), isNull);
    expect(old.delayed, hasLength(1));
    final today = buildDailyDigest(
      asOf: midnight,
      branches: [
        branch(
          'one',
          120000,
          businessDay: DateTime.utc(2026, 12, 28),
          collections: null,
        ),
      ],
    );
    expect(today.total(DigestField.sales), 120000);
    expect(today.total(DigestField.collections), isNull);
    expect(today.complete, isFalse);
  });

  test('version changes only when data or inclusion changes', () {
    final first = buildDailyDigest(
      asOf: moment,
      branches: [branch('one', 120000)],
    );
    final again = buildDailyDigest(
      asOf: moment.add(const Duration(minutes: 1)),
      branches: [branch('one', 120000)],
    );
    expect(first.contentKey, again.contentKey);
    expect(nextDigestVersion(first.contentKey, const []), 1);
    final saved = [
      <String, dynamic>{'content_key': first.contentKey, 'version': 1},
    ];
    expect(nextDigestVersion(first.contentKey, saved), 1);
    final second = buildDailyDigest(
      asOf: moment,
      branches: [branch('one', 130000)],
    );
    expect(nextDigestVersion(second.contentKey, saved), 2);
    final unordered = [
      <String, dynamic>{'content_key': second.contentKey, 'version': 2},
      ...saved,
    ];
    expect(nextDigestVersion(first.contentKey, unordered), 3);
    expect(nextDigestVersion(second.contentKey, unordered), 2);
  });

  testWidgets('rechecks data before a preview can be shared', (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    await setupTestInjection(testDb: db);
    await getIt<ActivationRepository>().activateDevice(
      activationCode: 'ACT-GARMENT-2026',
      deviceName: 'Till',
      ownerPin: '7416',
    );
    final owner = await db.select(db.users).getSingle();
    expect(
      await getIt<StaffAuthService>().switchActiveUser(
        userId: owner.id,
        pin: '7416',
      ),
      isTrue,
    );
    final session = getIt<StaffAuthService>().activeSession!;
    final scope = CommercialScope.forTesting(
      db,
      session.merchantId,
      session.branchId,
      session.userId,
    );
    final fake = _Pulse(session.branchId);
    await getIt.unregister<OwnerRemoteRepository>();
    getIt.registerSingleton<OwnerRemoteRepository>(fake);
    await tester.pumpWidget(MaterialApp(home: DailyDigestScreen(scope: scope)));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('تجهيز ومعاينة'));
    await tester.tap(find.text('تجهيز ومعاينة'));
    await tester.pumpAndSettle();
    expect(find.text('معاينة الملخص'), findsOneWidget);
    expect(
      tester.widget<SelectableText>(find.byType(SelectableText)).data,
      contains('1200.00'),
    );
    fake.amount = 130000;
    await tester.tap(
      find.text('نسخ النص').evaluate().isEmpty
          ? find.text('مشاركة يدوية')
          : find.text('نسخ النص'),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('تغيرت البيانات أو الصلاحيات'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('closes the preview when the owner session changes', (
    tester,
  ) async {
    if (!CommercialScope.pilot) return;
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    await setupTestInjection(testDb: db);
    await getIt<ActivationRepository>().activateDevice(
      activationCode: 'ACT-GARMENT-2026',
      deviceName: 'Till',
      ownerPin: '7416',
    );
    final owner = await db.select(db.users).getSingle();
    expect(
      await getIt<StaffAuthService>().switchActiveUser(
        userId: owner.id,
        pin: '7416',
      ),
      isTrue,
    );
    final session = getIt<StaffAuthService>().activeSession!;
    final scope = (await CommercialScope.current(
      ValueFeature.ownerDigest,
      AppCapability.viewOwnerControl,
    ))!;
    await getIt.unregister<OwnerRemoteRepository>();
    getIt.registerSingleton<OwnerRemoteRepository>(_Pulse(session.branchId));
    final cashier = await getIt<StaffRepository>().createStaffMember(
      merchantId: session.merchantId,
      branchId: session.branchId,
      name: 'Cashier',
      role: UserRole.cashier,
      pin: '4781',
    );
    await tester.pumpWidget(MaterialApp(home: DailyDigestScreen(scope: scope)));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('تجهيز ومعاينة'));
    await tester.tap(find.text('تجهيز ومعاينة'));
    await tester.pumpAndSettle();
    expect(find.text('معاينة الملخص'), findsOneWidget);
    expect(
      await getIt<StaffAuthService>().switchActiveUser(
        userId: cashier.id,
        pin: '4781',
      ),
      isTrue,
    );
    await tester.pumpAndSettle();
    expect(find.text('معاينة الملخص'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
