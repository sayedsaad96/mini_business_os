import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/database/app_database.dart';

void main() {
  late AppDatabase db;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());

    await db.into(db.merchants).insert(
          MerchantsCompanion.insert(
            id: 'm-auth-1',
            merchantCode: 'M-AUTH-01',
            businessName: 'متجر التميز',
            businessPreset: 'general_retail',
          ),
        );

    await db.into(db.branches).insert(
          BranchesCompanion.insert(
            id: 'b-auth-1',
            branchCode: 'B-01',
            merchantId: 'm-auth-1',
            name: 'الفرع الرئيسي',
          ),
        );
  });

  tearDown(() async {
    await db.close();
  });

  group('Roles, Policy Limits & Approvals Database Tables Tests', () {
    test('UsersTable supports branchId and user role persistence', () async {
      await db.into(db.users).insert(
            UsersCompanion.insert(
              id: 'u-cashier-1',
              merchantId: 'm-auth-1',
              branchId: const Value('b-auth-1'),
              name: 'أحمد محمود',
              role: 'cashier',
              pinHash: 'hash-1234',
            ),
          );

      final user = await (db.select(db.users)..where((u) => u.id.equals('u-cashier-1'))).getSingle();
      expect(user.name, 'أحمد محمود');
      expect(user.role, 'cashier');
      expect(user.branchId, 'b-auth-1');
      expect(user.isActive, isTrue);
    });

    test('PolicyLimitsTable stores and retrieves role numeric thresholds', () async {
      await db.into(db.policyLimits).insert(
            PolicyLimitsCompanion.insert(
              id: 'pol-cashier-1',
              merchantId: 'm-auth-1',
              role: 'cashier',
              maxDiscountPercent: const Value(5),
              maxRefundAmountCents: const Value(50000), // 500.00 EGP
              maxExpenseAmountCents: const Value(30000), // 300.00 EGP
              maxShiftVarianceCents: const Value(10000), // 100.00 EGP
              emergencyManagerCapPercent: const Value(0),
              canEditPrice: const Value(false),
              canCancelInvoice: const Value(false),
            ),
          );

      final policy = await (db.select(db.policyLimits)
            ..where((p) => p.merchantId.equals('m-auth-1') & p.role.equals('cashier')))
          .getSingle();

      expect(policy.maxDiscountPercent, 5);
      expect(policy.maxRefundAmountCents, 50000);
      expect(policy.maxExpenseAmountCents, 30000);
      expect(policy.maxShiftVarianceCents, 10000);
      expect(policy.canEditPrice, isFalse);
    });

    test('ApprovalRequestsTable records audit logs of overrides', () async {
      final now = DateTime.now();
      await db.into(db.approvalRequests).insert(
            ApprovalRequestsCompanion.insert(
              id: 'appr-req-1',
              merchantId: 'm-auth-1',
              branchId: 'b-auth-1',
              requestedByUserId: 'u-cashier-1',
              approvedByUserId: const Value('u-manager-1'),
              actionType: 'discount',
              targetEntityId: 'sale-inv-99',
              targetEntityDescription: 'فاتورة بيع رقم INV-0099',
              requestedValue: 'خصم 15% (150.00 ج.م)',
              policyLimit: 'سقف الكاشير 5% (50.00 ج.م)',
              status: 'approvedLocally',
              reason: const Value('موافقة شفهية لعميل دائم'),
              createdAt: Value(now),
            ),
          );

      final req = await (db.select(db.approvalRequests)..where((a) => a.id.equals('appr-req-1'))).getSingle();
      expect(req.actionType, 'discount');
      expect(req.requestedByUserId, 'u-cashier-1');
      expect(req.approvedByUserId, 'u-manager-1');
      expect(req.status, 'approvedLocally');
      expect(req.reason, 'موافقة شفهية لعميل دائم');
    });
  });
}
