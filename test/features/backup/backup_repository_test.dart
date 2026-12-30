import 'package:mini_business_os/features/commercial/domain/feature_access.dart';
import 'dart:convert';
import 'dart:io';
import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/features/auth/data/repositories/staff_repository_impl.dart';
import 'package:mini_business_os/features/auth/data/services/staff_pin_credentials.dart';
import 'package:mini_business_os/features/auth/domain/models/staff_session.dart';
import 'package:mini_business_os/features/auth/domain/models/user_role.dart';
import 'package:mini_business_os/features/backup/data/repositories/backup_repository_impl.dart';
import 'package:mini_business_os/features/backup/data/services/backup_deserializer.dart';
import 'package:mini_business_os/features/backup/data/services/backup_serializer.dart';
import 'package:mini_business_os/features/backup/domain/models/backup_manifest.dart';
import 'package:mini_business_os/features/backup/domain/models/backup_package.dart';

import '../../support/staff_pin_fixture.dart';

void main() {
  const passphrase = "عبارة استرداد اختبارية طويلة";
  late AppDatabase db;
  late BackupSerializer serializer;
  late BackupDeserializer deserializer;
  late BackupRepositoryImpl repository;
  late Directory tempDir;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    serializer = BackupSerializer(db);
    deserializer = BackupDeserializer.forTesting(db, credentials: testStaffPinCredentials(db));
    repository = BackupRepositoryImpl(serializer, deserializer);
    tempDir = await Directory.systemTemp.createTemp('mbos_backup_test_');

    // Seed database
    await db.into(db.merchants).insert(
          Merchant(
            id: 'm-1',
            merchantCode: 'M-100',
            businessName: 'محل البركة للملابس',
            businessPreset: 'clothing',
            currency: 'EGP',
            createdAt: DateTime.now(),
            syncStatus: 'synced',
          ),
        );

    await db.into(db.branches).insert(
          BranchesCompanion.insert(
            id: 'b-1',
            branchCode: 'B-01',
            merchantId: 'm-1',
            name: 'الفرع الرئيسي',
          ),
        );

    await db.into(db.units).insert(
          UnitsCompanion.insert(
            id: 'unit-piece',
            merchantId: 'm-1',
            name: 'قطعة',
            symbol: 'قطعة',
            scale: const Value(1),
          ),
        );

    await db.into(db.categories).insert(
          CategoriesCompanion.insert(
            id: 'cat-1',
            merchantId: 'm-1',
            name: 'قمصان',
          ),
        );

    await db.into(db.products).insert(
          ProductsCompanion.insert(
            id: 'prod-1',
            merchantId: 'm-1',
            name: 'قميص أبيض قطن',
            baseUnitId: 'unit-piece',
            categoryId: const Value('cat-1'),
            defaultSellingPrice: 25000,
            purchaseCost: 15000,
          ),
        );

    await db.into(db.customers).insert(
          CustomersCompanion.insert(
            id: 'cust-1',
            merchantId: 'm-1',
            name: 'أحمد محمود',
            phone: const Value('01012345678'),
          ),
        );
  });

  tearDown(() async {
    await db.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  Future<StaffRepositoryImpl> enrollRegister() async {
    await db.into(db.devices).insert(DevicesCompanion.insert(
      id: 'register', merchantId: 'm-1', branchId: const Value('b-1'),
      deviceName: 'Register', platform: 'windows',
    ));
    return StaffRepositoryImpl(db, credentials: testStaffPinCredentials(db));
  }

  test('branch records survive backup and v37 cannot silently discard them', () async {
    final scope = CommercialScope.forTesting(db, 'm-1', 'b-1', 'owner');
    await scope.put('missed_demands', 'd', {'status':'open'});
    final backup = await serializer.serialize(merchantId: 'm-1');
    await scope.put('missed_demands', 'd', {'status':'closed'});
    await deserializer.restore(backup);
    expect((await scope.read('missed_demands','d'))!['status'], 'open');
    const v38AndV39Tables = {
      'commercialRecords',
      'warehouses',
      'warehouseStockLevels',
      'warehouseTransfers',
      'billOfMaterials',
      'bomItems',
      'productionOrders',
      'productionOrderMaterials',
      'productionOrderCosts',
    };
    final data = {...backup.data}
      ..removeWhere((key, _) => v38AndV39Tables.contains(key));
    final counts = {...backup.manifest.entityCounts}
      ..removeWhere((key, _) => v38AndV39Tables.contains(key));
    final old = BackupPackage(data:data, manifest:BackupManifest.fromJson({
      ...backup.manifest.toJson(), 'schemaVersion':37,
      'entityCounts': counts,
      'checksum':BackupPackage.computeChecksum(data),
    }));
    await expectLater(deserializer.restore(old), throwsStateError);
    expect(await scope.rows('missed_demands'), hasLength(1));
    backup.data['commercialRecords']!.single['branchId']='foreign';
    final invalid=BackupPackage(data:backup.data,manifest:BackupManifest.fromJson({
      ...backup.manifest.toJson(),'checksum':BackupPackage.computeChecksum(backup.data),
    }));
    await expectLater(deserializer.restore(invalid),throwsStateError);
    await db.delete(db.commercialRecords).go();
    await deserializer.restore(old);
    expect(await scope.rows('missed_demands'),isEmpty);
  });

  test('staff backups omit verifiers and keep current local access on restore', () async {
    final staff = await enrollRegister();
    final owner = await staff.createStaffMember(
      merchantId: 'm-1', branchId: 'b-1', name: 'Owner', role: UserRole.owner, pin: '6347',
    );
    final cashier = await staff.createStaffMember(
      merchantId: 'm-1', branchId: 'b-1', name: 'Cashier', role: UserRole.cashier, pin: '4781',
    );
    final backup = await serializer.serialize(merchantId: 'm-1');
    expect(backup.data['users'], everyElement(isNot(contains('pinHash'))));

    await staff.setStaffPin(id: owner.id, newPin: '9514');
    await staff.updateStaffMember(id: cashier.id, name: cashier.name, role: UserRole.cashier, isActive: false);
    final oldCashier = backup.data['users']!.singleWhere((row) => row['id'] == cashier.id);
    oldCashier['role'] = 'owner';
    oldCashier['pinHash'] = 'old-backup-credential';
    final oldSnapshot = BackupPackage(
      manifest: BackupManifest.fromJson({...backup.manifest.toJson(),
        'schemaVersion': 11, 'checksum': BackupPackage.computeChecksum(backup.data),
      }),
      data: backup.data,
    );
    await deserializer.restore(oldSnapshot);
    expect(await staff.verifyStaffPin(id: owner.id, pin: '6347'), isFalse);
    expect(await staff.verifyStaffPin(id: owner.id, pin: '9514'), isTrue);
    final restoredCashier = await staff.getStaffById(cashier.id);
    expect(restoredCashier!.isActive, isFalse);
    expect(restoredCashier.role, UserRole.cashier);

    await (db.update(db.branches)..where((branch) => branch.id.equals('b-1')))
      .write(const BranchesCompanion(status: Value('inactive')));
    await expectLater(deserializer.restore(oldSnapshot), throwsStateError);
    expect((await db.select(db.branches).getSingle()).status, 'inactive');
  });

  test('staff restored without a PIN cannot use routine activation or reset', () async {
    final staff = await enrollRegister();
    final owner = await staff.createStaffMember(
      merchantId: 'm-1', branchId: 'b-1', name: 'Owner', role: UserRole.owner, pin: '6347',
    );
    final manager = await staff.createStaffMember(
      merchantId: 'm-1', branchId: 'b-1', name: 'Manager', role: UserRole.manager, pin: '4781',
    );
    final backup = await serializer.serialize(merchantId: 'm-1');
    await (db.delete(db.users)..where((row) => row.id.equals(manager.id))).go();
    await deserializer.restore(backup);

    final administration = StaffRepositoryImpl.forActiveDevice(
      db,
      () => StaffSession(id: 'session', userId: owner.id,
        merchantId: 'm-1', branchId: 'b-1', deviceId: 'register'),
      credentials: testStaffPinCredentials(db),
    );
    await expectLater(administration.updateStaffMember(
      id: manager.id, name: manager.name, role: manager.role, isActive: true,
    ), throwsStateError);
    await expectLater(administration.setStaffPin(id: manager.id, newPin: '1593'), throwsStateError);
    expect((await administration.getStaffById(manager.id))!.isActive, isFalse);
  });

  test('branch owner reenrolls the same staff ID with a fresh PIN and explicitly selected role', () async {
    final staff = await enrollRegister();
    final owner = await staff.createStaffMember(
      merchantId: 'm-1', branchId: 'b-1', name: 'Owner', role: UserRole.owner, pin: '6347',
    );
    final historicalOwner = await staff.createStaffMember(
      merchantId: 'm-1', branchId: 'b-1', name: 'Second owner', role: UserRole.owner, pin: '4781',
    );
    final backup = await serializer.serialize(merchantId: 'm-1');
    await (db.delete(db.users)..where((row) => row.id.equals(historicalOwner.id))).go();
    await deserializer.restore(backup);
    expect((await staff.getStaffById(historicalOwner.id))!.needsPinEnrollment, isTrue);
    expect((await staff.getStaffMembers(merchantId: 'm-1')).map((user) => user.id), [owner.id]);

    StaffSession? session;
    final administration = StaffRepositoryImpl.forActiveDevice(
      db, () => session, credentials: testStaffPinCredentials(db),
    );
    Future<void> reenroll({UserRole role = UserRole.cashier, String pin = '1593'}) =>
      administration.reenrollStaffMember(id: historicalOwner.id, role: role, newPin: pin);
    await expectLater(reenroll(), throwsStateError);
    await expectLater(staff.reenrollStaffMember(id: historicalOwner.id, role: UserRole.cashier, newPin: '1593'), throwsStateError);

    StaffSession ownerSession(String deviceId) => StaffSession(
      id: 'session', userId: owner.id, merchantId: 'm-1', branchId: 'b-1', deviceId: deviceId,
    );
    session = ownerSession('other-device');
    await expectLater(reenroll(), throwsStateError);
    session = ownerSession('register');
    await expectLater(reenroll(role: UserRole.owner), throwsStateError);
    await expectLater(reenroll(pin: '0000'), throwsArgumentError);
    expect(await staff.verifyStaffPin(id: historicalOwner.id, pin: '4781'), isFalse);
    expect(
      await (db.select(db.auditLogs)
            ..where((row) => row.action.equals('staff_pin_reenrolled')))
          .get(),
      isEmpty,
    );

    await reenroll();
    await expectLater(reenroll(pin: '5149'), throwsStateError);
    final profile = (await administration.getStaffById(historicalOwner.id))!;
    expect(profile.isActive, isTrue);
    expect(profile.needsPinEnrollment, isFalse);
    expect(profile.role, UserRole.cashier);
    expect(await staff.verifyStaffPin(id: historicalOwner.id, pin: '1593'), isTrue);
    expect(await staff.verifyStaffPin(id: historicalOwner.id, pin: '4781'), isFalse);
    final audit = await (db.select(db.auditLogs)
          ..where((row) => row.action.equals('staff_pin_reenrolled')))
        .getSingle();
    expect(audit.action, 'staff_pin_reenrolled');
    expect(audit.userId, owner.id);
    expect(audit.entityId, historicalOwner.id);
    expect(jsonDecode(audit.detailsJson!), {'role': 'cashier', 'deviceId': 'register'});
  });

  test('locking the owner session during restore rolls back the snapshot', () async {
    final staff = await enrollRegister();
    final owner = await staff.createStaffMember(
      merchantId: 'm-1', branchId: 'b-1', name: 'Owner', role: UserRole.owner, pin: '6347',
    );
    final backup = await serializer.serialize(merchantId: 'm-1');
    await db.update(db.products).write(const ProductsCompanion(defaultSellingPrice: Value(42000)));

    StaffSession? session = StaffSession(
      id: 'session', userId: owner.id, merchantId: 'm-1', branchId: 'b-1', deviceId: 'register',
    );
    final restore = BackupDeserializer(db, currentSession: () => session,
      credentials: StaffPinCredentials.withStorage(
        readSecret: () async {
          await testStaffPinCredentials(db).requireExistingSecret();
          session = null;
          return base64UrlEncode(List.filled(32, 1)).replaceAll('=', '');
        },
        writeSecret: (_) async => fail('Restore cannot provision a key.'),
      ),
    );

    await expectLater(restore.restore(backup), throwsA(isA<StateError>().having(
      (error) => error.message, 'message', contains('تغيّرت جلسة المالك'),
    )));
    expect((await db.select(db.products).getSingle()).defaultSellingPrice, 42000);
  });

  test('a portable staff backup cannot register a replacement device', () async {
    final staff = await enrollRegister();
    await staff.createStaffMember(
      merchantId: 'm-1', branchId: 'b-1', name: 'Owner', role: UserRole.owner, pin: '6347',
    );
    final backup = await serializer.serialize(merchantId: 'm-1');
    final replacement = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(replacement.close);
    await replacement.into(replacement.merchants).insert(MerchantsCompanion.insert(
      id: 'unrelated', merchantCode: 'U', businessName: 'Current shop', businessPreset: 'general_trade',
    ));
    await expectLater(BackupDeserializer.forTesting(replacement, credentials: testStaffPinCredentials(replacement))
      .restore(backup), throwsStateError);
    expect((await replacement.select(replacement.merchants).getSingle()).id, 'unrelated');
    expect(await replacement.select(replacement.users).get(), isEmpty);
  });

  test('round trips cheques and rejects invalid ownership atomically', () async {
    await (db.update(db.customers)..where((c) => c.id.equals('cust-1')))
        .write(const CustomersCompanion(branchId: Value('b-1')));
    await db.into(db.moneyAccounts).insert(MoneyAccountsCompanion.insert(
      id: 'account', merchantId: 'm-1', branchId: const Value('b-1'),
      name: 'Bank', type: 'bank',
    ));
    await db.into(db.paymentCheques).insert(PaymentChequesCompanion.insert(
      id: 'cheque', merchantId: 'm-1', branchId: 'b-1', partyType: 'customer',
      partyId: 'cust-1', accountId: 'account', currency: 'EGP', amount: 100,
      chequeNumber: '123', requestHash: 'hash', status: 'pending', registeredAt: DateTime(2026),
    ));
    final backup = await serializer.serialize(merchantId: 'm-1');
    expect(backup.data['paymentCheques'], hasLength(1));
    await deserializer.restore(backup);
    expect((await db.select(db.paymentCheques).getSingle()).chequeNumber, '123');
    backup.data['paymentCheques']!.single['partyId'] = 'missing';
    final invalid = BackupPackage(
      manifest: BackupManifest.fromJson({...backup.manifest.toJson(),
        'checksum': BackupPackage.computeChecksum(backup.data)}),
      data: backup.data,
    );
    await expectLater(deserializer.restore(invalid), throwsStateError);
    expect((await db.select(db.paymentCheques).getSingle()).partyId, 'cust-1');
  });
  group('BackupRepositoryImpl Integration Tests', () {
    test('branch timezones survive restore and pre-timezone backups use Cairo', () async {
      await db.update(db.branches).write(
        const BranchesCompanion(businessTimeZone: Value('Asia/Riyadh')),
      );
      final backup = await serializer.serialize(merchantId: 'm-1');
      final branch = backup.data['branches']!.single;
      expect(branch['businessTimeZone'], 'Asia/Riyadh');
      await deserializer.restore(backup);
      expect((await db.select(db.branches).getSingle()).businessTimeZone, 'Asia/Riyadh');

      final oldData = {
        ...backup.data,
        'branches': [{...branch}..remove('businessTimeZone')],
      };
      BackupPackage withoutZone(int version) => BackupPackage(
        manifest: BackupManifest.fromJson({
          ...backup.manifest.toJson(),
          'schemaVersion': version,
          'checksum': BackupPackage.computeChecksum(oldData),
        }),
        data: oldData,
      );
      await expectLater(deserializer.restore(withoutZone(32)), throwsStateError);
      expect((await db.select(db.branches).getSingle()).businessTimeZone, 'Asia/Riyadh');
      await deserializer.restore(withoutZone(31));
      expect((await db.select(db.branches).getSingle()).businessTimeZone, 'Africa/Cairo');
    });

    test(
      'round trips payment schedules and allocations including releases',
      () async {
        await db.into(db.sales).insert(SalesCompanion.insert(
          id: 'invoice', merchantId: 'm-1', branchId: 'b-1', invoiceNumber: 'INV',
          customerId: 'cust-1', subtotal: 50, totalAmount: 50, remainingAmount: const Value(50),
        ));
        await db
            .into(db.partyTransactions)
            .insert(
              PartyTransactionsCompanion.insert(
                id: 'payment',
                merchantId: 'm-1',
                branchId: 'b-1',
                partyType: 'customer',
                partyId: 'cust-1',
                transactionType: 'payment_collection',
                amount: 50,
                direction: 'credit',
                paymentRequestHash: const Value('request'),
              ),
            );
        await db
            .into(db.paymentSchedules)
            .insert(
              PaymentSchedulesCompanion.insert(
                id: 'schedule',
                merchantId: 'm-1',
                branchId: 'b-1',
                partyType: 'customer',
                partyId: 'cust-1',
                invoiceId: 'invoice',
                currency: 'EGP',
              ),
            );
        await db
            .into(db.paymentScheduleItems)
            .insert(
              PaymentScheduleItemsCompanion.insert(
                id: 'item',
                scheduleId: 'schedule',
                amount: 50,
                dueDate: DateTime(2026),
              ),
            );
        await db
            .into(db.paymentAllocations)
            .insert(
              PaymentAllocationsCompanion.insert(
                id: 'allocation',
                merchantId: 'm-1',
                branchId: 'b-1',
                partyType: 'customer',
                partyId: 'cust-1',
                invoiceId: 'invoice',
                paymentId: 'payment',
                installmentId: const Value('item'),
                signedAmount: 50,
                currency: 'EGP',
              ),
            );
        await db
            .into(db.paymentAllocations)
            .insert(
              PaymentAllocationsCompanion.insert(
                id: 'release',
                merchantId: 'm-1',
                branchId: 'b-1',
                partyType: 'customer',
                partyId: 'cust-1',
                invoiceId: 'invoice',
                paymentId: 'payment',
                installmentId: const Value('item'),
                signedAmount: -50,
                currency: 'EGP',
                reversesAllocationId: const Value('allocation'),
              ),
            );
        final backup = await serializer.serialize(merchantId: 'm-1');
        backup.data['paymentAllocations'] = backup
            .data['paymentAllocations']!
            .reversed
            .toList();
        final reordered = BackupPackage(
          manifest: BackupManifest.fromJson({
            ...backup.manifest.toJson(),
            'checksum': BackupPackage.computeChecksum(backup.data),
          }),
          data: backup.data,
        );
        await deserializer.restore(reordered);
        expect(await db.select(db.paymentSchedules).get(), hasLength(1));
        expect(await db.select(db.paymentScheduleItems).get(), hasLength(1));
        expect(await db.select(db.paymentAllocations).get(), hasLength(2));
        expect(
          (await db.select(db.partyTransactions).getSingle())
              .paymentRequestHash,
          'request',
        );
      },
    );

    test('restores v8 catalog ownership from history and retains it in a current backup', () async {
      await db.into(db.stockLevels).insert(StockLevelsCompanion.insert(
        id: 'stock', merchantId: 'm-1', branchId: 'b-1', productId: 'prod-1',
        currentQuantityValue: BigInt.one,
      ));
      final backup = await repository.createBackupPackage(merchantId: 'm-1');
      for (final table in ['products', 'units', 'categories']) {
        for (final row in backup.data[table]!) {
          row.remove('branchId');
          row.remove('legacySourceId');
        }
      }
      final legacy = BackupPackage(
        manifest: BackupManifest.fromJson({
          ...backup.manifest.toJson(), 'schemaVersion': 8,
          'checksum': BackupPackage.computeChecksum(backup.data),
        }),
        data: backup.data,
      );
      await deserializer.restore(legacy);
      final product = await db.select(db.products).getSingle();
      expect(product.branchId, 'b-1');
      expect(product.baseUnitId, isNot('unit-piece'));
      expect((await db.select(db.stockLevels).getSingle()).currentQuantityValue, BigInt.one);

      final current = await repository.createBackupPackage(merchantId: 'm-1');
      await deserializer.restore(current);
      final restored = await db.select(db.products).getSingle();
      expect(restored.branchId, 'b-1');
      expect(restored.baseUnitId, product.baseUnitId);
      expect(await db.select(db.units).get(), hasLength(2));
    });

    test('rejects an active count without its stock lock atomically', () async {
      await db
          .into(db.stockCounts)
          .insert(
            StockCountsCompanion.insert(
              id: 'count',
              merchantId: 'm-1',
              branchId: 'b-1',
              openedByUserId: 'user',
              status: 'counting',
            ),
          );
      await db
          .into(db.stockCountItems)
          .insert(
            StockCountItemsCompanion.insert(
              countId: 'count',
              productId: 'prod-1',
              productName: 'Item',
              snapshotQuantity: BigInt.one,
              quantityScale: 1,
              snapshotVersion: 'v1',
            ),
          );
      final package = await serializer.serialize(merchantId: 'm-1');
      await expectLater(deserializer.restore(package), throwsStateError);
      expect(await db.select(db.products).get(), hasLength(1));
    });
    test('round trips active stock counts and large quantities', () async {
      await db
          .into(db.stockCounts)
          .insert(
            StockCountsCompanion.insert(
              id: 'count',
              merchantId: 'm-1',
              branchId: 'b-1',
              openedByUserId: 'user',
              status: 'counting',
            ),
          );
      await db
          .into(db.stockCountItems)
          .insert(
            StockCountItemsCompanion.insert(
              countId: 'count',
              productId: 'prod-1',
              productName: 'Item',
              snapshotQuantity: BigInt.parse('9007199254740993'),
              quantityScale: 1,
              snapshotVersion: 'v1',
              countedQuantity: Value(BigInt.parse('9007199254740994')),
            ),
          );
      await db
          .into(db.stockCountLocks)
          .insert(
            StockCountLocksCompanion.insert(
              merchantId: 'm-1',
              branchId: 'b-1',
              productId: 'prod-1',
              countId: 'count',
            ),
          );
      final package = await serializer.serialize(merchantId: 'm-1');
      await deserializer.restore(package);
      expect((await db.select(db.stockCounts).getSingle()).status, 'counting');
      final item = await db.select(db.stockCountItems).getSingle();
      expect(item.snapshotQuantity, BigInt.parse('9007199254740993'));
      expect(item.countedQuantity, BigInt.parse('9007199254740994'));
      expect(
        (await db.select(db.stockCountLocks).getSingle()).countId,
        'count',
      );
    });

    test('creates backup package with accurate manifest, counts and checksum',
        () async {
      final package = await repository.createBackupPackage(
        merchantId: 'm-1',
        branchId: 'b-1',
      );

      expect(package.manifest.merchantId, equals('m-1'));
      expect(package.manifest.merchantName, equals('محل البركة للملابس'));
      expect(package.manifest.entityCounts['merchants'], equals(1));
      expect(package.manifest.entityCounts['products'], equals(1));
      expect(package.manifest.entityCounts['customers'], equals(1));
      // The package covers every business table: allTables minus the two
      // posting bookkeeping tables the serializer emits separately, and minus
      // the device-local pull cursor and sync meta tables which are never
      // backed up.
      expect(package.data.length, db.allTables.length - 4);
      for (final table in [
        'syncOutbox',
        'documentCounters',
        'issuedDocumentNumbers',
        'postingReceipts',
        'postingDeviceSequences',
      ]) {
        expect(package.data, contains(table));
        expect(package.manifest.entityCounts[table], package.data[table]!.length);
      }
      expect(package.verifyChecksum(), isTrue);
    });

    test('saves backup package to file and inspects payload correctly',
        () async {
      final package = await repository.createBackupPackage(
        merchantId: 'm-1',
        branchId: 'b-1',
      );

      final filePath = await repository.saveBackupToFile(
        package,
        passphrase: passphrase,
        customDirectory: tempDir.path,
      );

      final file = File(filePath);
      expect(await file.exists(), isTrue);

      final content = await file.readAsString();
      expect((jsonDecode(content) as Map).containsKey('data'), isFalse);
      expect(content, isNot(contains(package.manifest.merchantName)));
      final inspectResult = await repository.inspectBackupPayload(
        content,
        currentMerchantId: 'm-1',
        currentBranchId: 'b-1',
        passphrase: passphrase,
      );

      expect(inspectResult.isValid, isTrue);
      expect(inspectResult.isChecksumValid, isTrue);
      expect(inspectResult.isMerchantMatch, isTrue);
      expect(inspectResult.isSchemaSupported, isTrue);
      expect(inspectResult.canRestore, isTrue);
      await repository.restoreFromPackage(inspectResult.package!);
      await expectLater(repository.restoreFromPackage(package), throwsStateError);

      final withoutPhrase = await repository.inspectBackupPayload(
        content, currentMerchantId: 'm-1',
      );
      expect(withoutPhrase.canRestore, isFalse);
      final wrongPhrase = await repository.inspectBackupPayload(
        content, currentMerchantId: 'm-1', passphrase: 'incorrect recovery phrase',
      );
      expect(wrongPhrase.package, isNull);
      final truncated = await repository.inspectBackupPayload(
        content.substring(0, content.length - 1),
        currentMerchantId: 'm-1', passphrase: passphrase,
      );
      expect(truncated.package, isNull);

      final changedHeader = jsonDecode(content) as Map<String, dynamic>;
      changedHeader['createdAt'] = '2026-01-01T00:00:00.000Z';
      final altered = await repository.inspectBackupPayload(
        jsonEncode(changedHeader), currentMerchantId: 'm-1', passphrase: passphrase,
      );
      expect(altered.package, isNull);
      final otherBranch = await repository.inspectBackupPayload(
        content, currentMerchantId: 'm-1', currentBranchId: 'another-branch',
        passphrase: passphrase,
      );
      expect(otherBranch.canRestore, isFalse);
      expect(otherBranch.isBranchMatch, isFalse);

      final legacy = await repository.inspectBackupPayload(
        package.serialize(), currentMerchantId: 'm-1',
      );
      expect(legacy.isValid, isTrue);
      expect(legacy.canRestore, isFalse);
    });

    test('restores database state with 100% fidelity across tables', () async {
      // 1. Create initial backup
      final backup = await repository.createBackupPackage(merchantId: 'm-1');

      // 2. Modify database (delete product and add a different one)
      await db.delete(db.products).go();
      await db.into(db.products).insert(
            ProductsCompanion.insert(
              id: 'prod-altered',
              merchantId: 'm-1',
              name: 'منتج جديد تماماً',
              baseUnitId: 'unit-piece',
              defaultSellingPrice: 99000,
              purchaseCost: 50000,
            ),
          );

      var currentProducts = await db.select(db.products).get();
      expect(currentProducts.length, equals(1));
      expect(currentProducts.first.name, equals('منتج جديد تماماً'));

      // 3. Restore from backup
      await deserializer.restore(backup);

      // 4. Verify original product is restored
      final restoredProducts = await db.select(db.products).get();
      expect(restoredProducts.length, equals(1));
      expect(restoredProducts.first.id, equals('prod-1'));
      expect(restoredProducts.first.name, equals('قميص أبيض قطن'));
      expect(restoredProducts.first.defaultSellingPrice, equals(25000));

      // Verify customer is restored
      final restoredCustomers = await db.select(db.customers).get();
      expect(restoredCustomers.length, equals(1));
      expect(restoredCustomers.first.name, equals('أحمد محمود'));
    });

    test('backups retain scoped invoice line amounts and restore v14 amounts as unknown', () async {
      await db.into(db.merchants).insert(MerchantsCompanion.insert(
        id: 'm-2', merchantCode: 'M-2', businessName: 'Other shop', businessPreset: 'clothing',
      ));
      await db.into(db.branches).insert(BranchesCompanion.insert(
        id: 'b-2', merchantId: 'm-2', branchCode: '2', name: 'Other branch',
      ));
      await db.into(db.customers).insert(CustomersCompanion.insert(
        id: 'cust-2', merchantId: 'm-2', branchId: const Value('b-2'), name: 'Other customer',
      ));
      await db.into(db.units).insert(UnitsCompanion.insert(
        id: 'unit-2', merchantId: 'm-2', branchId: const Value('b-2'), name: 'Other unit', symbol: 'u',
      ));
      await db.into(db.products).insert(ProductsCompanion.insert(
        id: 'prod-2', merchantId: 'm-2', branchId: const Value('b-2'),
        name: 'Other item', baseUnitId: 'unit-2', defaultSellingPrice: 100, purchaseCost: 80,
      ));
      for (final (sale, merchant, branch, customer, product, unit) in [
        ('sale-1', 'm-1', 'b-1', 'cust-1', 'prod-1', 'unit-piece'),
        ('sale-2', 'm-2', 'b-2', 'cust-2', 'prod-2', 'unit-2'),
      ]) {
        await db.into(db.sales).insert(SalesCompanion.insert(
          id: sale, merchantId: merchant, branchId: branch, invoiceNumber: sale,
          customerId: customer, subtotal: 100, discountAmount: const Value(10),
          taxAmount: const Value(7), totalAmount: 97,
        ));
        await db.into(db.saleItems).insert(SaleItemsCompanion.insert(
          id: '$sale-line', saleId: sale, productId: product, productName: 'Product',
          unitId: unit, unitName: 'Unit', quantityValue: 1, quantityScale: 1, unitPrice: 100,
          totalPrice: 100, invoiceDiscountShare: const Value(10), lineTaxAmount: const Value(7),
          taxMode: const Value('exclusive'), taxRateBasisPoints: const Value(778),
          unitNetPrice: const Value(100), unitGrossPrice: const Value(108), lineNetAmount: const Value(90),
        ));
      }

      final backup = await serializer.serialize(merchantId: 'm-1');
      expect(backup.manifest.schemaVersion, BackupManifest.currentSchemaVersion);
      final backedUpLine = backup.data['saleItems']!.single;
      expect(backedUpLine['id'], 'sale-1-line');
      expect(backedUpLine['invoiceDiscountShare'], 10);
      expect(backedUpLine['lineTaxAmount'], 7);
      await expectLater(deserializer.restore(backup), throwsStateError);
      expect(await db.select(db.saleItems).get(), hasLength(2));
      await (db.delete(db.saleItems)..where((row) => row.saleId.equals('sale-2'))).go();
      await (db.delete(db.sales)..where((row) => row.merchantId.equals('m-2'))).go();
      await (db.delete(db.products)..where((row) => row.merchantId.equals('m-2'))).go();
      await (db.delete(db.units)..where((row) => row.merchantId.equals('m-2'))).go();
      await (db.delete(db.customers)..where((row) => row.merchantId.equals('m-2'))).go();
      await (db.delete(db.branches)..where((row) => row.merchantId.equals('m-2'))).go();
      await (db.delete(db.merchants)..where((row) => row.id.equals('m-2'))).go();
      await deserializer.restore(BackupPackage.fromJson(jsonDecode(backup.serialize()) as Map<String, dynamic>));
      final restored = await db.select(db.saleItems).getSingle();
      expect(restored.invoiceDiscountShare, 10);
      expect(restored.lineTaxAmount, 7);
      expect(restored.lineNetAmount, 90);
      expect(restored.taxRateBasisPoints, 778);

      final corrupted = {
        ...backup.data,
        'saleItems': [{...backedUpLine, 'lineNetAmount': 89}],
      };
      await expectLater(deserializer.restore(BackupPackage(
        manifest: BackupManifest.fromJson({
          ...backup.manifest.toJson(), 'checksum': BackupPackage.computeChecksum(corrupted),
        }),
        data: corrupted,
      )), throwsStateError);
      expect((await db.select(db.saleItems).getSingle()).invoiceDiscountShare, 10);

      final legacyLine = {...backedUpLine}
        ..remove('invoiceDiscountShare')
        ..remove('lineTaxAmount');
      final legacyData = {...backup.data, 'saleItems': [legacyLine]};
      await deserializer.restore(BackupPackage(
        manifest: BackupManifest.fromJson({
          ...backup.manifest.toJson(), 'schemaVersion': 14,
          'checksum': BackupPackage.computeChecksum(legacyData),
        }),
        data: legacyData,
      ));
      final legacy = await db.select(db.saleItems).getSingle();
      expect(legacy.invoiceDiscountShare, isNull);
      expect(legacy.lineTaxAmount, isNull);
      expect(legacy.taxMode, isNull);
      expect(legacy.lineNetAmount, isNull);
      expect(legacy.totalPrice, 100);
      expect((await db.select(db.sales).getSingle()).taxAmount, 7);
    });

    test('round trips movements and clears them for a v6 backup', () async {
      await db.into(db.moneyAccounts).insert(MoneyAccountsCompanion.insert(
        id: 'account', merchantId: 'm-1', name: 'Cash', type: 'cash',
      ));
      await db.into(db.moneyAccountMovements).insert(MoneyAccountMovementsCompanion.insert(
        id: 'movement', merchantId: 'm-1', branchId: 'b-1', accountId: 'account',
        transactionId: 'txn', kind: 'opening', signedAmount: 0, currency: 'EGP',
        effectiveAt: DateTime.utc(2026),
      ));
      final backup = await repository.createBackupPackage(merchantId: 'm-1');
      expect(backup.data['moneyAccountMovements'], hasLength(1));
      await deserializer.restore(BackupPackage.fromJson(jsonDecode(backup.serialize()) as Map<String, dynamic>));
      expect((await db.select(db.moneyAccountMovements).getSingle()).id, 'movement');
      final legacyData = Map<String, List<Map<String, dynamic>>>.from(backup.data)
        ..remove('moneyAccountMovements');
      final legacy = BackupPackage(
        manifest: BackupManifest.fromJson({
          ...backup.manifest.toJson(), 'schemaVersion': 6,
          'checksum': BackupPackage.computeChecksum(legacyData),
        }),
        data: legacyData,
      );
      await deserializer.restore(legacy);
      expect(await db.select(db.moneyAccountMovements).get(), isEmpty);
    });
    test('restores v4 stock without inventing historical carrying value', () async {
      await db.into(db.stockLevels).insert(StockLevelsCompanion.insert(
        id: 'stock', merchantId: 'm-1', branchId: 'b-1', productId: 'prod-1',
        currentQuantityValue: BigInt.from(3), averageCost: const Value(25),
      ));
      final backup = await repository.createBackupPackage(merchantId: 'm-1');
      backup.data['stockLevels']!.single
        ..remove('inventoryValue')
        ..remove('needsValuationReview');
      final legacy = BackupPackage(
        manifest: BackupManifest.fromJson({
          ...backup.manifest.toJson(),
          'schemaVersion': 4,
          'checksum': BackupPackage.computeChecksum(backup.data),
        }),
        data: backup.data,
      );

      await deserializer.restore(legacy);

      final stock = await db.select(db.stockLevels).getSingle();
      expect(stock.currentQuantityValue, BigInt.from(3));
      expect(stock.averageCost, 25);
      expect(stock.inventoryValue, isNull);
      expect(stock.needsValuationReview, isTrue);
    });

    test('restores v7 party ownership from branch evidence', () async {
      await db.into(db.customers).insert(CustomersCompanion.insert(
        id: 'unassigned', merchantId: 'm-1', name: 'Needs review',
        phone: const Value('01012345678'),
      ));
      await db.into(db.partyTransactions).insert(PartyTransactionsCompanion.insert(
        id: 'evidence', merchantId: 'm-1', branchId: 'b-1',
        partyType: 'customer', partyId: 'cust-1',
        transactionType: 'opening_balance', direction: 'debit', amount: 10,
      ));
      final backup = await repository.createBackupPackage(merchantId: 'm-1');
      final data = {
        ...backup.data,
        'customers': backup.data['customers']!.map((row) {
          return Map<String, dynamic>.of(row)
            ..remove('branchId')
            ..remove('isWalkIn');
        }).toList(),
      };
      final legacy = BackupPackage(
        manifest: BackupManifest.fromJson({
          ...backup.manifest.toJson(),
          'schemaVersion': 7,
          'checksum': BackupPackage.computeChecksum(data),
        }),
        data: data,
      );

      await deserializer.restore(legacy);

      final parties = {for (final row in await db.select(db.customers).get()) row.id: row};
      expect(parties['cust-1']!.branchId, 'b-1');
      expect(parties['unassigned']!.branchId, isNull);
      expect(parties.values.every((row) => !row.isWalkIn), isTrue);
    });

    test('preserves accounting-precision values through the backup JSON', () async {
      final carryingValue = BigInt.parse('9007199254740993');
      await db.into(db.stockLevels).insert(StockLevelsCompanion.insert(
        id: 'stock', merchantId: 'm-1', branchId: 'b-1', productId: 'prod-1',
        currentQuantityValue: BigInt.one, inventoryValue: Value(carryingValue),
      ));
      final backup = await repository.createBackupPackage(merchantId: 'm-1');
      final decoded = BackupPackage.fromJson(
        jsonDecode(backup.serialize()) as Map<String, dynamic>,
      );

      await deserializer.restore(decoded);

      final stock = await db.select(db.stockLevels).getSingle();
      expect(stock.inventoryValue, carryingValue);
      expect(stock.needsValuationReview, isFalse);
    });

    test('corrupted checksum throws exception and rolls back without altering DB',
        () async {
      final package = await repository.createBackupPackage(merchantId: 'm-1');

      // Corrupt data by inserting invalid product price
      package.data['products']!.first['default_selling_price'] = 999999;

      expect(
        () => deserializer.restore(package),
        throwsA(isA<StateError>()),
      );

      // Verify database still has original uncorrupted data
      final products = await db.select(db.products).get();
      expect(products.first.defaultSellingPrice, equals(25000));
    });
  });
}
