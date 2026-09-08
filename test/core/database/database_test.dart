import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:uuid/uuid.dart';

void main() {
  late AppDatabase db;
  const uuid = Uuid();

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
  });

  tearDown(() async {
    await db.close();
  });

  group('AppDatabase Foundation Integration Tests', () {
    test('can create and query merchant', () async {
      final merchantId = uuid.v4();
      final merchant = MerchantsCompanion.insert(
        id: merchantId,
        merchantCode: 'MER-00101',
        businessName: 'محل البركة للخياطة والأقمشة',
        businessPreset: 'garment_supplies',
      );

      await db.into(db.merchants).insert(merchant);

      final result = await (db.select(db.merchants)..where((tbl) => tbl.id.equals(merchantId))).getSingle();

      expect(result.id, merchantId);
      expect(result.merchantCode, 'MER-00101');
      expect(result.businessName, 'محل البركة للخياطة والأقمشة');
      expect(result.businessPreset, 'garment_supplies');
      expect(result.currency, 'EGP');
      expect(result.syncStatus, 'synced');
    });

    test('can create and link branch and device', () async {
      final merchantId = uuid.v4();
      final branchId = uuid.v4();
      final deviceId = uuid.v4();

      await db.into(db.merchants).insert(
            MerchantsCompanion.insert(
              id: merchantId,
              merchantCode: 'MER-00102',
              businessName: 'سوبرماركت الخير',
              businessPreset: 'supermarket',
            ),
          );

      await db.into(db.branches).insert(
            BranchesCompanion.insert(
              id: branchId,
              merchantId: merchantId,
              branchCode: 'MER-00102-B01',
              name: 'الفرع الرئيسي',
            ),
          );

      await db.into(db.devices).insert(
            DevicesCompanion.insert(
              id: deviceId,
              merchantId: merchantId,
              deviceName: 'Windows POS Lane 1',
              platform: 'windows',
            ),
          );

      final branches = await db.select(db.branches).get();
      final devices = await db.select(db.devices).get();

      expect(branches.length, 1);
      expect(branches.first.branchCode, 'MER-00102-B01');
      expect(devices.length, 1);
      expect(devices.first.platform, 'windows');
      expect(devices.first.isActive, isTrue);
    });

    test('can create user with hashed PIN and query role', () async {
      final merchantId = uuid.v4();
      final userId = uuid.v4();

      await db.into(db.users).insert(
            UsersCompanion.insert(
              id: userId,
              merchantId: merchantId,
              name: 'أحمد محمود',
              role: 'cashier',
              pinHash: 'sha256_mock_hash_for_test',
            ),
          );

      final user = await (db.select(db.users)..where((tbl) => tbl.id.equals(userId))).getSingle();
      expect(user.name, 'أحمد محمود');
      expect(user.role, 'cashier');
      expect(user.isActive, isTrue);
    });

    test('can write and query audit logs', () async {
      final merchantId = uuid.v4();
      final logId = uuid.v4();

      await db.into(db.auditLogs).insert(
            AuditLogsCompanion.insert(
              id: logId,
              merchantId: merchantId,
              action: 'device_activated',
              entityType: 'device',
              entityId: 'DEV-001',
            ),
          );

      final logs = await db.select(db.auditLogs).get();
      expect(logs.length, 1);
      expect(logs.first.action, 'device_activated');
      expect(logs.first.entityType, 'device');
    });
  });
}
