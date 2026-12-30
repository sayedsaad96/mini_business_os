import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/database/migrations/database_migration_exception.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

void main() {
  late Directory dir;
  late File file;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('migration_test_');
    file = File('${dir.path}/test.sqlite');
    final raw = sqlite.sqlite3.open(file.path);
    raw.execute(
      await File('test/core/database/fixtures/v4.sql').readAsString(),
    );
    raw.execute(
      "INSERT INTO merchants (id, merchant_code, business_name, business_preset) VALUES ('m1', 'M1', 'Shop', 'retail')",
    );
    raw.close();
  });

  tearDown(() async => dir.delete(recursive: true));

  void restorePreV39Shape(sqlite.Database raw) {
    for (final index in [
      'warehouse_stock_unique',
      'warehouses_scope',
      'warehouse_transfers_scope',
      'bom_scope',
      'production_orders_scope',
      'stock_movements_warehouse',
    ]) {
      raw.execute('DROP INDEX IF EXISTS $index');
    }
    for (final table in [
      'production_order_costs',
      'production_order_materials',
      'production_orders',
      'bom_items',
      'bill_of_materials',
      'warehouse_transfers',
      'warehouse_stock_levels',
      'warehouses',
    ]) {
      raw.execute('DROP TABLE IF EXISTS $table');
    }
    final productCols = raw.select('PRAGMA table_info(products)');
    for (final col in ['item_type', 'is_sellable', 'reorder_level_value']) {
      if (productCols.any((r) => r['name'] == col)) {
        raw.execute('ALTER TABLE products DROP COLUMN $col');
      }
    }
    final settingsCols = raw.select('PRAGMA table_info(merchant_settings)');
    for (final col in ['manufacturing_enabled', 'multi_warehouse_enabled']) {
      if (settingsCols.any((r) => r['name'] == col)) {
        raw.execute('ALTER TABLE merchant_settings DROP COLUMN $col');
      }
    }
    final movementCols = raw.select('PRAGMA table_info(stock_movements)');
    if (movementCols.any((r) => r['name'] == 'warehouse_id')) {
      raw.execute('ALTER TABLE stock_movements DROP COLUMN warehouse_id');
    }
  }

  test('v38 preserves operating data and upgrades cleanly to v39', () async {
    final previous = AppDatabase.forTesting(NativeDatabase(file));
    await previous.select(previous.merchants).getSingle();
    await previous.close();
    final raw = sqlite.sqlite3.open(file.path);
    restorePreV39Shape(raw);
    raw.execute('''
      INSERT INTO branches(id,merchant_id,branch_code,name) VALUES ('b38','m1','B38','Main');
      INSERT INTO units(id,merchant_id,branch_id,name,symbol,scale) VALUES ('u38','m1','b38','Piece','pc',1);
      INSERT INTO products(id,merchant_id,branch_id,name,base_unit_id,default_selling_price,purchase_cost)
        VALUES ('p38','m1','b38','Existing Item','u38',5000,3000);
      INSERT INTO merchant_settings(merchant_id,taxes_enabled) VALUES ('m1',1);
    ''');
    raw.execute('PRAGMA user_version = 38');
    raw.close();

    final db = AppDatabase.forTesting(NativeDatabase(file));
    addTearDown(db.close);
    expect(
      (await db.customSelect('PRAGMA user_version').getSingle()).read<int>(
        'user_version',
      ),
      39,
    );
    final product = await (db.select(
      db.products,
    )..where((p) => p.id.equals('p38'))).getSingle();
    expect(product.itemType, 'finished_good');
    expect(product.isSellable, isTrue);
    expect(product.reorderLevelValue, isNull);
    final settings = await (db.select(
      db.merchantSettings,
    )..where((s) => s.merchantId.equals('m1'))).getSingle();
    expect(settings.taxesEnabled, isTrue);
    expect(settings.manufacturingEnabled, isFalse);
    expect(settings.multiWarehouseEnabled, isFalse);
    for (final table in [
      'warehouses',
      'warehouse_stock_levels',
      'warehouse_transfers',
      'bill_of_materials',
      'bom_items',
      'production_orders',
      'production_order_materials',
      'production_order_costs',
    ]) {
      expect(await db.customSelect('SELECT * FROM $table').get(), isEmpty);
    }
  });

  test('v37 preserves operating balances, history and pending sync on upgrade', () async {
    final previous = AppDatabase.forTesting(NativeDatabase(file));
    await previous.select(previous.merchants).getSingle();
    await previous.close();
    final raw = sqlite.sqlite3.open(file.path);
    restorePreV39Shape(raw);
    raw.execute('DROP TABLE IF EXISTS commercial_records');
    raw.execute("""
      INSERT INTO branches(id,merchant_id,branch_code,name) VALUES ('branch','m1','B','Branch');
      INSERT INTO units(id,merchant_id,branch_id,name,symbol,scale) VALUES ('u','m1','branch','Piece','pc',1);
      INSERT INTO products(id,merchant_id,branch_id,name,base_unit_id,default_selling_price,purchase_cost)
        VALUES ('prod','m1','branch','Item','u',7500,5000);
      INSERT INTO stock_levels(id,merchant_id,branch_id,product_id,current_quantity_value,inventory_value)
        VALUES ('stock','m1','branch','prod',8,40000);
      INSERT INTO customers(id,merchant_id,branch_id,name,current_balance) VALUES ('c','m1','branch','Customer',5000);
      INSERT INTO money_accounts(id,merchant_id,branch_id,name,type,current_balance) VALUES ('till','m1','branch','Till','cash',10000);
      INSERT INTO sales(id,merchant_id,branch_id,invoice_number,customer_id,subtotal,total_amount,paid_amount,remaining_amount,payment_status)
        VALUES ('sale','m1','branch','INV-001','c',22500,22500,10000,12500,'partially_paid');
      INSERT INTO returns(id,merchant_id,branch_id,return_number,return_type,source_invoice_id,subtotal,total_amount,refund_method)
        VALUES ('ret','m1','branch','R-001','sale_return','sale',7500,7500,'customer_balance');
      INSERT INTO party_transactions(id,merchant_id,branch_id,party_type,party_id,transaction_type,amount,direction,money_account_id)
        VALUES ('pay','m1','branch','customer','c','payment_collection',10000,'credit','till');
      INSERT INTO cash_shifts(id,merchant_id,branch_id,shift_number,opened_at,opening_cash)
        VALUES ('shift','m1','branch',1,1700000000,0);
      INSERT INTO posting_device_sequences(merchant_id,device_id,writer_epoch,last_sequence) VALUES ('m1','dev',1,9);
      INSERT INTO sync_outbox(id,merchant_id,branch_id,entity_type,entity_id,operation,payload,created_at)
        VALUES ('pending','m1','branch','sale','sale','insert','{}',1700000000);
    """);
    const tables = ['customers','stock_levels','sales','returns','money_accounts','party_transactions',
      'cash_shifts','posting_device_sequences','sync_outbox'];
    final before = {for (final t in tables) t: raw.select('SELECT * FROM $t').map((r)=>Map.of(r)).toList()};
    raw.execute('PRAGMA user_version = 37');
    raw.close();
    final db = AppDatabase.forTesting(NativeDatabase(file));
    addTearDown(db.close);
    expect((await db.select(db.merchants).getSingle()).id, 'm1');
    expect(await db.customSelect('SELECT * FROM commercial_records').get(), isEmpty);
    for (final t in tables) {
      expect((await db.customSelect('SELECT * FROM $t').get()).map((r)=>r.data).toList(),before[t],reason:t);
    }
  });

  void restorePreV37Shape(sqlite.Database raw) {
    restorePreV39Shape(raw);
    final existing = raw.select('PRAGMA table_info(products)');
    if (existing.any((row) => row['name'] == 'is_taxable')) {
      raw.execute('ALTER TABLE products DROP COLUMN is_taxable');
    }
    raw.execute('DROP TABLE IF EXISTS merchant_settings');
  }

  void restorePreV36Shape(sqlite.Database raw) {
    restorePreV37Shape(raw);
    final existing = raw.select('PRAGMA table_info(approval_requests)');
    for (final column in [
      'transaction_id',
      'revision_number',
      'payload_hash',
      'policy_version',
      'expires_at',
      'reviewer_device_id',
      'emergency_override',
      'consumed_at',
      'consumed_transaction_id',
    ]) {
      if (existing.any((row) => row['name'] == column)) {
        raw.execute('ALTER TABLE approval_requests DROP COLUMN $column');
      }
    }
  }

  void restorePreV35Shape(sqlite.Database raw) {
    restorePreV36Shape(raw);
    final existing = raw.select('PRAGMA table_info(users)');
    for (final column in ['must_change_pin', 'pin_updated_at']) {
      if (existing.any((row) => row['name'] == column)) {
        raw.execute('ALTER TABLE users DROP COLUMN $column');
      }
    }
    raw.execute('DROP TABLE IF EXISTS user_branch_memberships');
    raw.execute('DROP TABLE IF EXISTS staff_policy_overrides');
  }

  void restorePreV34Shape(sqlite.Database raw) {
    restorePreV35Shape(raw);
    for (final (table, columns) in [
      ('users', ['disabled_at', 'policy_version']),
      ('sync_outbox', [
        'actor_id',
        'revocation_window',
        'window_uncertain',
        'window_note',
      ]),
    ]) {
      final existing = raw.select('PRAGMA table_info($table)');
      for (final column in columns) {
        if (existing.any((row) => row['name'] == column)) {
          raw.execute('ALTER TABLE $table DROP COLUMN $column');
        }
      }
    }
    raw.execute('DROP TABLE IF EXISTS sync_meta');
  }

  sqlite.Database openLegacyFixture() {
    final raw = sqlite.sqlite3.open(file.path);
    final columns = raw.select('PRAGMA table_info(branches)');
    if (columns.any((column) => column['name'] == 'business_time_zone')) {
      raw.execute('ALTER TABLE branches DROP COLUMN business_time_zone');
    }
    restorePreV34Shape(raw);
    return raw;
  }

  const postingTables = [
    'posting_receipts',
    'document_counters',
    'issued_document_numbers',
    'posting_device_sequences',
  ];

  void restoreV21InvoiceRevisionShape(sqlite.Database raw) {
    raw.execute('ALTER TABLE invoice_revisions DROP COLUMN supplier_balance_credit_amount');
  }

  void restoreV20InvoiceRevisionShape(sqlite.Database raw) {
    restoreV21InvoiceRevisionShape(raw);
    raw.execute('ALTER TABLE invoice_revisions DROP COLUMN refund_amount');
  }

  void restoreV19InvoiceRevisionShape(sqlite.Database raw) {
    restoreV20InvoiceRevisionShape(raw);
    raw.execute('ALTER TABLE invoice_revisions DROP COLUMN customer_balance_credit_amount');
  }

  void restoreV17InvoiceRevisionShape(sqlite.Database raw) {
    final columns = raw.select('PRAGMA table_info(invoice_revisions)');
    for (final name in ['credit_amount', 'tax_credit_amount', 'customer_balance_credit_amount', 'refund_amount', 'supplier_balance_credit_amount']) {
      if (columns.any((column) => column['name'] == name)) {
        raw.execute('ALTER TABLE invoice_revisions DROP COLUMN $name');
      }
    }
  }

  void restoreV16InvoiceTaxShape(sqlite.Database raw) {
    restoreV17InvoiceRevisionShape(raw);
    for (final table in ['sale_items', 'purchase_items']) {
      final columns = raw.select('PRAGMA table_info($table)');
      for (final name in ['tax_mode', 'tax_rate_basis_points', 'unit_net_price', 'unit_gross_price', 'line_net_amount']) {
        if (columns.any((column) => column['name'] == name)) {
          raw.execute('ALTER TABLE $table DROP COLUMN $name');
        }
      }
    }
  }

  void restoreV15ReturnLineShape(sqlite.Database raw) {
    restoreV16InvoiceTaxShape(raw);
    if (raw.select('PRAGMA table_info(return_items)').any((row) => row['name'] == 'line_tax_amount')) {
      raw.execute('ALTER TABLE return_items DROP COLUMN line_tax_amount');
    }
  }

  for (final oldVersion in [18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31]) {
    test(
      'v$oldVersion preserves previously posted price reductions',
      () async {
        final initial = AppDatabase.forTesting(NativeDatabase(file));
        await initial.customSelect('SELECT 1').get();
        await initial.close();
        final raw = openLegacyFixture();
        if (oldVersion == 21) {
          restoreV21InvoiceRevisionShape(raw);
        } else if (oldVersion == 20) {
          restoreV20InvoiceRevisionShape(raw);
        } else if (oldVersion < 20) {
          restoreV19InvoiceRevisionShape(raw);
        }
        raw.execute('PRAGMA user_version = $oldVersion');
        raw.execute('''
          INSERT INTO branches (id, merchant_id, branch_code, name) VALUES ('b','m1','B','Main');
          INSERT INTO invoice_revisions (id, merchant_id, branch_id, invoice_kind, invoice_id,
            revision_number, before_snapshot, after_snapshot, reason, actor_id, device_id,
            credit_amount, tax_credit_amount, business_transaction_id, created_at)
            VALUES ('r1','m1','b','sale','s1',1,'{}','{}','Old sale credit','u1','d1',
              220,20,'invoice-revision/r1',1);
        ''');
        if (oldVersion == 20) {
          raw.execute("UPDATE invoice_revisions SET customer_balance_credit_amount = 100 WHERE id = 'r1'");
        }
        if (oldVersion == 21) {
          raw.execute("UPDATE invoice_revisions SET refund_amount = 100 WHERE id = 'r1'");
        }
        if (oldVersion == 22) {
          raw.execute("UPDATE invoice_revisions SET invoice_kind = 'purchase', supplier_balance_credit_amount = 100 WHERE id = 'r1'");
        }
        if (oldVersion == 23) {
          raw.execute("UPDATE invoice_revisions SET invoice_kind = 'purchase', refund_amount = 100 WHERE id = 'r1'");
        }
        raw.close();

        final db = AppDatabase.forTesting(NativeDatabase(file));
        addTearDown(db.close);
        final revision = await db.select(db.invoiceRevisions).getSingle();
        final version = await db.customSelect('PRAGMA user_version').getSingle();
        expect(version.read<int>('user_version'), 39);
        final branch = await db.select(db.branches).getSingle();
        expect(branch.businessTimeZone, 'Africa/Cairo');
        expect(revision.creditAmount, 220);
        expect(revision.taxCreditAmount, 20);
        expect(revision.customerBalanceCreditAmount, oldVersion == 20 ? 100 : null);
        expect(revision.refundAmount, oldVersion == 21 || oldVersion == 23 ? 100 : null);
        expect(revision.supplierBalanceCreditAmount, oldVersion == 22 ? 100 : null);
      },
    );
  }

  test('v32 upgrade adds sync pull cursors without touching branch records', () async {
    final initial = AppDatabase.forTesting(NativeDatabase(file));
    await initial.customSelect('SELECT 1').get();
    await initial.close();
    final raw = sqlite.sqlite3.open(file.path);
    restorePreV34Shape(raw);
    raw.execute('DROP TABLE IF EXISTS sync_pull_cursors');
    raw.execute(
      "INSERT INTO branches (id, merchant_id, branch_code, name) VALUES ('b32','m1','B32','Main 32')",
    );
    raw.execute('PRAGMA user_version = 32');
    raw.close();

    final db = AppDatabase.forTesting(NativeDatabase(file));
    addTearDown(db.close);
    final version = await db.customSelect('PRAGMA user_version').getSingle();
    expect(version.read<int>('user_version'), 39);
    final branch = await db.select(db.branches).getSingle();
    expect(branch.name, 'Main 32');
    expect(await db.select(db.syncPullCursors).get(), isEmpty);
  });

  test('v36 upgrade adds merchant_settings and products.is_taxable default true without losing sales', () async {
    final initial = AppDatabase.forTesting(NativeDatabase(file));
    await initial.customSelect('SELECT 1').get();
    await initial.close();
    final raw = sqlite.sqlite3.open(file.path);
    try {
      restorePreV37Shape(raw);
      raw.execute('''
        INSERT INTO branches (id, merchant_id, branch_code, name) VALUES ('b1','m1','B1','Main');
        INSERT INTO units (id, merchant_id, branch_id, name, symbol, scale) VALUES ('u1','m1','b1','قطعة','ق',1);
        INSERT INTO products (id, merchant_id, branch_id, name, base_unit_id, default_selling_price, purchase_cost)
          VALUES ('p1','m1','b1','صنف قديم','u1',10000,6000);
        INSERT INTO customers (id, merchant_id, branch_id, name, is_walk_in) VALUES ('c1','m1','b1','عميل نقدي',1);
        INSERT INTO sales (id, merchant_id, branch_id, invoice_number, customer_id, subtotal, total_amount, paid_amount, remaining_amount)
          VALUES ('s1','m1','b1','INV-0001','c1',10000,10000,10000,0);
      ''');
      raw.execute('PRAGMA user_version = 36');
    } finally {
      raw.close();
    }

    final db = AppDatabase.forTesting(NativeDatabase(file));
    try {
      final version = await db.customSelect('PRAGMA user_version').getSingle();
      expect(version.read<int>('user_version'), 39);
      final product = await db.select(db.products).getSingle();
      expect(product.id, 'p1');
      expect(product.isTaxable, isTrue);
      final sale = await db.select(db.sales).getSingle();
      expect(sale.invoiceNumber, 'INV-0001');
      expect(sale.totalAmount, 10000);
      expect(await db.select(db.merchantSettings).get(), isEmpty);
    } finally {
      await db.close();
    }
  });

  test('v35 upgrade adds cloud decision binding columns without losing pending requests', () async {
    final initial = AppDatabase.forTesting(NativeDatabase(file));
    await initial.customSelect('SELECT 1').get();
    await initial.close();
    final raw = sqlite.sqlite3.open(file.path);
    try {
      restorePreV36Shape(raw);
      raw.execute('''
        INSERT INTO branches (id, merchant_id, branch_code, name) VALUES ('b1','m1','B1','Main');
        INSERT INTO approval_requests (
          id, merchant_id, branch_id, requested_by_user_id, action_type,
          target_entity_id, target_entity_description, requested_value,
          policy_limit, status, created_at
        ) VALUES (
          'req-35','m1','b1','u1','discount','sale-1','Discount 20%','20','5','pending',1735000000
        );
      ''');
      raw.execute('PRAGMA user_version = 35');
    } finally {
      raw.close();
    }

    final db = AppDatabase.forTesting(NativeDatabase(file));
    try {
      final version = await db.customSelect('PRAGMA user_version').getSingle();
      expect(version.read<int>('user_version'), 39);
      final req = await db.select(db.approvalRequests).getSingle();
      expect(req.id, 'req-35');
      expect(req.status, 'pending');
      expect(req.revisionNumber, 1);
      expect(req.emergencyOverride, isFalse);
      expect(req.transactionId, isNull);
      expect(req.payloadHash, isNull);
      expect(req.consumedAt, isNull);
    } finally {
      await db.close();
    }
  });

  test('v34 upgrade backfills explicit branch memberships and adds PIN rotation and overrides', () async {
    final initial = AppDatabase.forTesting(NativeDatabase(file));
    await initial.customSelect('SELECT 1').get();
    await initial.close();
    final raw = sqlite.sqlite3.open(file.path);
    try {
      restorePreV35Shape(raw);
      raw.execute('''
        INSERT INTO branches (id, merchant_id, branch_code, name) VALUES ('b1','m1','B1','Main');
        INSERT INTO branches (id, merchant_id, branch_code, name) VALUES ('b2','m1','B2','Second');
        INSERT INTO users (id, merchant_id, branch_id, name, role, pin_hash)
          VALUES ('u-assigned','m1','b1','Cashier','cashier','hash-1'),
                 ('u-null','m1',NULL,'Unassigned','viewer','hash-2'),
                 ('u-invalid','m1','missing-branch','BadBranch','cashier','hash-3');
        INSERT INTO sync_meta (key, value, updated_at) VALUES ('device_status', 'active', 1735000000);
      ''');
      raw.execute('PRAGMA user_version = 34');
    } finally {
      raw.close();
    }

    final db = AppDatabase.forTesting(NativeDatabase(file));
    try {
      final version = await db.customSelect('PRAGMA user_version').getSingle();
      expect(version.read<int>('user_version'), 39);

      final memberships = await db.select(db.userBranchMemberships).get();
      expect(memberships.length, 1);
      expect(memberships.single.userId, 'u-assigned');
      expect(memberships.single.branchId, 'b1');
      expect(memberships.single.merchantId, 'm1');

      final users = {for (final u in await db.select(db.users).get()) u.id: u};
      expect(users['u-assigned']!.mustChangePin, isFalse);
      expect(users['u-assigned']!.pinUpdatedAt, isNull);
      expect(users['u-null']!.branchId, isNull);
      expect(users['u-invalid']!.branchId, 'missing-branch');

      expect(await db.select(db.staffPolicyOverrides).get(), isEmpty);
      final meta = await db.select(db.syncMeta).getSingle();
      expect(meta.key, 'device_status');
      expect(meta.value, 'active');
    } finally {
      await db.close();
    }
  });

  test('v17 keeps existing note revisions when adding sale price credits', () async {
    final initial = AppDatabase.forTesting(NativeDatabase(file));
    await initial.customSelect('SELECT 1').get();
    await initial.close();
    final raw = openLegacyFixture();
    restoreV17InvoiceRevisionShape(raw);
    raw.execute('PRAGMA user_version = 17');
    raw.execute('''
      INSERT INTO branches (id, merchant_id, branch_code, name) VALUES ('b','m1','B','Main');
      INSERT INTO invoice_revisions (id, merchant_id, branch_id, invoice_kind, invoice_id,
        revision_number, before_snapshot, after_snapshot, reason, actor_id, device_id,
        business_transaction_id, created_at)
        VALUES ('r1','m1','b','sale','s1',1,'{}','{}','Old note edit','u1','d1','invoice-revision/r1',1);
    ''');
    raw.close();

    final db = AppDatabase.forTesting(NativeDatabase(file));
    addTearDown(db.close);
    final revision = await db.select(db.invoiceRevisions).getSingle();
    expect(revision.reason, 'Old note edit');
    expect(revision.creditAmount, isNull);
    expect(revision.taxCreditAmount, isNull);
    expect(db.schemaVersion, 39);
  });

  test('v16 keeps recorded line tax without guessing its historical rate', () async {
    final initial = AppDatabase.forTesting(NativeDatabase(file));
    await initial.customSelect('SELECT 1').get();
    await initial.close();
    final raw = openLegacyFixture();
    restoreV16InvoiceTaxShape(raw);
    raw.execute('PRAGMA user_version = 16');
    raw.execute('''
      INSERT INTO branches (id, merchant_id, branch_code, name) VALUES ('b','m1','B','Main');
      INSERT INTO customers (id, merchant_id, branch_id, name) VALUES ('c','m1','b','Customer');
      INSERT INTO units (id, merchant_id, branch_id, name, symbol) VALUES ('u','m1','b','Unit','ea');
      INSERT INTO products (id, merchant_id, branch_id, name, base_unit_id, default_selling_price, purchase_cost)
        VALUES ('p','m1','b','Product','u',100,90);
      INSERT INTO sales (id, merchant_id, branch_id, invoice_number, customer_id, subtotal, tax_amount, total_amount)
        VALUES ('sale','m1','b','S-1','c',100,15,115);
      INSERT INTO sale_items (id, sale_id, product_id, product_name, unit_id, unit_name, quantity_value,
        quantity_scale, unit_price, total_price, invoice_discount_share, line_tax_amount)
        VALUES ('sold','sale','p','Product','u','Unit',1,1,100,100,0,15);
    ''');
    raw.close();
    final db = AppDatabase.forTesting(NativeDatabase(file));
    addTearDown(db.close);
    final line = await db.select(db.saleItems).getSingle();
    expect(line.lineTaxAmount, 15);
    expect(line.taxMode, isNull);
    expect(line.lineNetAmount, isNull);
    final version = await db.customSelect('PRAGMA user_version').getSingle();
    expect(version.read<int>('user_version'), 39);
  });

  void restoreV14InvoiceLineShape(sqlite.Database raw) {
    restoreV15ReturnLineShape(raw);
    for (final table in ['sale_items', 'purchase_items']) {
      final columns = raw.select('PRAGMA table_info($table)');
      for (final column in ['invoice_discount_share', 'line_tax_amount']) {
        if (columns.any((row) => row['name'] == column)) {
          raw.execute('ALTER TABLE $table DROP COLUMN $column');
        }
      }
    }
  }

  test('v15 preserves return history without fabricating its line tax', () async {
    final initial = AppDatabase.forTesting(NativeDatabase(file));
    await initial.customSelect('SELECT 1').get();
    await initial.close();
    final raw = openLegacyFixture();
    restoreV15ReturnLineShape(raw);
    raw.execute('PRAGMA user_version = 15');
    raw.execute('''
      INSERT INTO branches (id, merchant_id, branch_code, name) VALUES ('b','m1','B','Main');
      INSERT INTO units (id, merchant_id, branch_id, name, symbol) VALUES ('u','m1','b','Unit','ea');
      INSERT INTO products (id, merchant_id, branch_id, name, base_unit_id, default_selling_price, purchase_cost)
        VALUES ('p','m1','b','Product','u',100,90);
      INSERT INTO returns (id, merchant_id, branch_id, return_number, return_type, subtotal, tax_amount, total_amount, refund_method)
        VALUES ('ret','m1','b','R-1','sale_return',100,2,102,'cash');
      INSERT INTO return_items (id, return_id, product_id, product_name, quantity, quantity_scale, unit_cost, unit_price, total_amount)
        VALUES ('line','ret','p','Product',1,1,90,100,100);
    ''');
    raw.close();

    final db = AppDatabase.forTesting(NativeDatabase(file));
    addTearDown(db.close);
    expect((await db.customSelect('PRAGMA user_version').getSingle()).read<int>('user_version'), 39);
    final line = await db.select(db.returnItems).getSingle();
    expect(line.lineTaxAmount, isNull);
    expect(line.totalAmount, 100);
    expect((await db.select(db.returns).getSingle()).taxAmount, 2);
  });

  void restoreV12ApprovalShape(sqlite.Database raw) {
    restoreV14InvoiceLineShape(raw);
    raw.execute('DROP TABLE IF EXISTS invoice_revisions');
    raw.execute('DROP TABLE IF EXISTS posting_approvals');
    if (raw.select('PRAGMA table_info(policy_limits)').any((row) => row['name'] == 'revision')) {
      raw.execute('ALTER TABLE policy_limits DROP COLUMN revision');
    }
  }

  test('v14 preserves historical invoice lines without guessing tax or discount', () async {
    final initial = AppDatabase.forTesting(NativeDatabase(file));
    await initial.customSelect('SELECT 1').get();
    await initial.close();
    final raw = openLegacyFixture();
    restoreV14InvoiceLineShape(raw);
    raw.execute('PRAGMA user_version = 14');
    raw.execute('''
      INSERT INTO branches (id, merchant_id, branch_code, name) VALUES ('b','m1','B','Main');
      INSERT INTO customers (id, merchant_id, branch_id, name) VALUES ('c','m1','b','Customer');
      INSERT INTO suppliers (id, merchant_id, branch_id, name) VALUES ('s','m1','b','Supplier');
      INSERT INTO units (id, merchant_id, branch_id, name, symbol) VALUES ('u','m1','b','Unit','ea');
      INSERT INTO products (id, merchant_id, branch_id, name, base_unit_id, default_selling_price, purchase_cost)
        VALUES ('p','m1','b','Product','u',110,90);
      INSERT INTO sales (id, merchant_id, branch_id, invoice_number, customer_id, subtotal, discount_amount, tax_amount, total_amount)
        VALUES ('sale','m1','b','S-1','c',105,5,14,114);
      INSERT INTO purchases (id, merchant_id, branch_id, invoice_number, supplier_id, subtotal, discount_amount, tax_amount, total_amount)
        VALUES ('purchase','m1','b','P-1','s',87,2,12,97);
      INSERT INTO sale_items (id, sale_id, product_id, product_name, unit_id, unit_name, quantity_value, quantity_scale, unit_price, discount_amount, total_price)
        VALUES ('sold','sale','p','Product','u','Unit',1,1,110,5,105);
      INSERT INTO purchase_items (id, purchase_id, product_id, product_name, unit_id, unit_name, quantity_value, quantity_scale, unit_cost, discount_amount, total_cost)
        VALUES ('bought','purchase','p','Product','u','Unit',1,1,90,3,87);
    ''');
    raw.close();

    final db = AppDatabase.forTesting(NativeDatabase(file));
    addTearDown(db.close);
    final version = await db.customSelect('PRAGMA user_version').getSingle();
    expect(version.read<int>('user_version'), 39);
    for (final (table, valueColumn, originalTotal) in [
      ('sale_items', 'total_price', 105),
      ('purchase_items', 'total_cost', 87),
    ]) {
      final line = await db.customSelect('SELECT invoice_discount_share, line_tax_amount, $valueColumn FROM $table').getSingle();
      expect(line.data['invoice_discount_share'], isNull);
      expect(line.data['line_tax_amount'], isNull);
      expect(line.data[valueColumn], originalTotal);
    }
    expect((await db.select(db.sales).getSingle()).taxAmount, 14);
    expect((await db.select(db.purchases).getSingle()).taxAmount, 12);
  });

  test('v13 adds invoice revision history without replacing the approval schema', () async {
    final initial = AppDatabase.forTesting(NativeDatabase(file));
    await initial.customSelect('SELECT 1').get();
    await initial.close();
    final raw = openLegacyFixture();
    restoreV14InvoiceLineShape(raw);
    raw.execute('DROP TABLE IF EXISTS invoice_revisions');
    raw.execute('PRAGMA user_version = 13');
    raw.execute("INSERT INTO policy_limits (id, merchant_id, role, revision) VALUES ('p', 'm1', 'cashier', 'policy-1')");
    raw.close();

    final db = AppDatabase.forTesting(NativeDatabase(file));
    addTearDown(db.close);
    expect((await db.customSelect('PRAGMA user_version').getSingle()).read<int>('user_version'), 39);
    expect(await db.customSelect('SELECT * FROM invoice_revisions').get(), isEmpty);
    expect((await db.select(db.policyLimits).getSingle()).revision, 'policy-1');
    expect(await db.select(db.postingApprovals).get(), isEmpty);
  });

  test('v12 upgrade keeps PIN cooldowns and historical approvals', () async {
    final initial = AppDatabase.forTesting(NativeDatabase(file));
    await initial.customSelect('SELECT 1').get();
    await initial.close();
    final raw = openLegacyFixture();
    restoreV12ApprovalShape(raw);
    raw.execute('PRAGMA user_version = 12');
    raw.execute("INSERT INTO staff_pin_attempts (scope, failures, blocked_until_millis) VALUES ('staff', 5, 2000)");
    raw.execute("INSERT INTO policy_limits (id, merchant_id, role, max_discount_percent) VALUES ('p', 'm1', 'cashier', 5)");
    raw.execute('''
      INSERT INTO approval_requests (id, merchant_id, branch_id, requested_by_user_id,
        action_type, target_entity_id, target_entity_description, requested_value, policy_limit, status)
      VALUES ('legacy','m1','b','u','discount','sale','Invoice','10','5','approvedLocally')
    ''');
    raw.close();

    final db = AppDatabase.forTesting(NativeDatabase(file));
    addTearDown(db.close);
    expect((await db.customSelect('PRAGMA user_version').getSingle()).read<int>('user_version'), 39);
    expect((await db.select(db.staffPinAttempts).getSingle()).failures, 5);
    expect((await db.select(db.policyLimits).getSingle()).revision, isNull);
    expect((await db.select(db.approvalRequests).getSingle()).id, 'legacy');
    expect(await db.select(db.postingApprovals).get(), isEmpty);
  });

  test('v11 upgrade adds local attempt state without changing cheques or users', () async {
    final initial = AppDatabase.forTesting(NativeDatabase(file));
    await initial.customSelect('SELECT 1').get();
    await initial.close();
    final raw = openLegacyFixture();
    restoreV12ApprovalShape(raw);
    raw.execute('DROP TABLE IF EXISTS staff_pin_attempts');
    raw.execute('PRAGMA user_version = 11');
    raw.execute("INSERT INTO branches (id, merchant_id, branch_code, name) VALUES ('b','m1','B','Main')");
    raw.execute("INSERT INTO users (id, merchant_id, branch_id, name, role, pin_hash) VALUES ('u','m1','b','Owner','owner','legacy-verifier')");
    raw.execute("INSERT INTO money_accounts (id, merchant_id, branch_id, name, type) VALUES ('a','m1','b','Bank','bank')");
    raw.execute('''
      INSERT INTO payment_cheques (id, merchant_id, branch_id, party_type, party_id,
        account_id, currency, amount, cheque_number, request_hash, status, registered_at)
      VALUES ('c','m1','b','customer','customer','a','EGP',300,'123','hash','pending',1720000000)
    ''');
    raw.close();

    final db = AppDatabase.forTesting(NativeDatabase(file));
    addTearDown(db.close);
    expect((await db.customSelect('PRAGMA user_version').getSingle()).read<int>('user_version'), 39);
    expect(await db.customSelect('SELECT * FROM staff_pin_attempts').get(), isEmpty);
    expect((await db.select(db.paymentCheques).getSingle()).amount, 300);
    expect((await db.select(db.users).getSingle()).pinHash, 'legacy-verifier');
  });

  test('v10 upgrade adds an empty cheque table', () async {
    final initial = AppDatabase.forTesting(NativeDatabase(file));
    await initial.customSelect('SELECT 1').get();
    await initial.close();
    final raw = openLegacyFixture();
    restoreV12ApprovalShape(raw);
    raw.execute('DROP TABLE IF EXISTS staff_pin_attempts');
    raw.execute('DROP TABLE IF EXISTS payment_cheques');
    raw.execute('PRAGMA user_version = 10');
    raw.close();
    final db = AppDatabase.forTesting(NativeDatabase(file));
    addTearDown(db.close);
    expect(await db.customSelect('SELECT * FROM payment_cheques').get(), isEmpty);
    expect((await db.customSelect('PRAGMA user_version').getSingle()).read<int>('user_version'), 39);
  });
  test('v9 upgrade preserves unassigned catalog and legacy voucher', () async {
    final initial = AppDatabase.forTesting(NativeDatabase(file));
    await initial.customSelect('SELECT 1').get();
    await initial.close();
    final raw = openLegacyFixture();
    restoreV12ApprovalShape(raw);
    raw.execute('DROP TABLE IF EXISTS staff_pin_attempts');
    raw.execute('DROP TABLE IF EXISTS payment_cheques');
    raw.execute('DROP TABLE payment_allocations');
    raw.execute('DROP TABLE payment_schedule_items');
    raw.execute('DROP TABLE payment_schedules');
    raw.execute(
      'ALTER TABLE party_transactions DROP COLUMN payment_request_hash',
    );
    raw.execute(
      "INSERT INTO branches (id, merchant_id, branch_code, name) VALUES ('b','m1','B','Main')",
    );
    raw.execute(
      "INSERT INTO units (id, merchant_id, name, symbol, scale) VALUES ('u','m1','Unit','ea',1)",
    );
    raw.execute(
      "INSERT INTO products (id, merchant_id, name, base_unit_id, default_selling_price, purchase_cost) VALUES ('p','m1','Product','u',10,5)",
    );
    raw.execute(
      "INSERT INTO stock_levels (id, merchant_id, branch_id, product_id, current_quantity_value, average_cost) VALUES ('s','m1','b','p',1,5)",
    );
    raw.execute(
      "INSERT INTO party_transactions (id, merchant_id, branch_id, party_type, party_id, transaction_type, amount, direction) VALUES ('voucher','m1','b','customer','c','payment_collection',10,'credit')",
    );
    raw.execute('PRAGMA user_version = 9');
    raw.close();
    final db = AppDatabase.forTesting(NativeDatabase(file));
    addTearDown(db.close);
    expect((await db.select(db.products).getSingle()).branchId, isNull);
    expect(
      (await db.select(db.partyTransactions).getSingle()).paymentRequestHash,
      isNull,
    );
    expect(await db.select(db.paymentAllocations).get(), isEmpty);
    expect(await db.select(db.paymentSchedules).get(), isEmpty);
    expect(await db.select(db.paymentScheduleItems).get(), isEmpty);
  });

  void restoreV8CatalogShape(sqlite.Database raw) {
    restoreV12ApprovalShape(raw);
    raw.execute('DROP TABLE IF EXISTS staff_pin_attempts');
    raw.execute('DROP TABLE IF EXISTS payment_cheques');
    raw.execute('DROP TABLE payment_allocations');
    raw.execute('DROP TABLE payment_schedule_items');
    raw.execute('DROP TABLE payment_schedules');
    raw.execute(
      'ALTER TABLE party_transactions DROP COLUMN payment_request_hash',
    );
    raw.execute('DROP INDEX IF EXISTS products_catalog_scope');
    raw.execute('DROP INDEX IF EXISTS categories_catalog_scope');
    raw.execute('DROP INDEX IF EXISTS units_catalog_scope');
    raw.execute('ALTER TABLE products DROP COLUMN branch_id');
    raw.execute('ALTER TABLE categories DROP COLUMN branch_id');
    raw.execute('ALTER TABLE units DROP COLUMN branch_id');
    raw.execute('ALTER TABLE units DROP COLUMN legacy_source_id');
  }

  void restoreV7PartyShape(sqlite.Database raw) {
    restoreV8CatalogShape(raw);
    raw.execute('DROP INDEX IF EXISTS customers_walk_in_scope');
    raw.execute('DROP INDEX IF EXISTS customers_scope');
    raw.execute('DROP INDEX IF EXISTS suppliers_scope');
    raw.execute('ALTER TABLE customers DROP COLUMN branch_id');
    raw.execute('ALTER TABLE customers DROP COLUMN is_walk_in');
    raw.execute('ALTER TABLE suppliers DROP COLUMN branch_id');
  }

  test('v4 scopes only products with unanimous branch evidence and preserves shared legacy units', () async {
    final raw = openLegacyFixture();
    raw.execute(
      "INSERT INTO branches (id, merchant_id, branch_code, name) VALUES ('b1','m1','B1','One'), ('b2','m1','B2','Two')",
    );
    raw.execute(
      "INSERT INTO units (id, merchant_id, name, symbol, scale) VALUES ('u','m1','Unit','ea',1000)",
    );
    raw.execute(
      "INSERT INTO categories (id, merchant_id, name) VALUES ('c','m1','Category')",
    );
    raw.execute(
      "INSERT INTO products (id, merchant_id, name, base_unit_id, category_id, default_selling_price, purchase_cost) VALUES ('p1','m1','One','u','c',10,5), ('p2','m1','Two','u','c',10,5), ('amb','m1','Ambiguous','u','c',10,5)",
    );
    raw.execute(
      "INSERT INTO stock_levels (id, merchant_id, branch_id, product_id, current_quantity_value, average_cost) VALUES ('s1','m1','b1','p1',42,5), ('s2','m1','b2','p2',12,5), ('s3','m1','b1','amb',1,5), ('s4','m1','b2','amb',2,5)",
    );
    raw.close();
    final db = AppDatabase.forTesting(NativeDatabase(file));
    addTearDown(db.close);
    final products = await db
        .customSelect(
          'SELECT id, branch_id, base_unit_id, category_id FROM products',
        )
        .get();
    final byId = {for (final row in products) row.read<String>('id'): row.data};
    expect(byId['p1']!['branch_id'], 'b1');
    expect(byId['p2']!['branch_id'], 'b2');
    expect(byId['amb']!['branch_id'], isNull);
    expect(byId['amb']!['base_unit_id'], 'u');
    expect(byId['p1']!['base_unit_id'], isNot(byId['p2']!['base_unit_id']));
    final clones = await db
        .customSelect(
          "SELECT branch_id, legacy_source_id, scale FROM units WHERE id != 'u'",
        )
        .get();
    expect(clones.length, 2);
    expect(
      clones.every(
        (row) =>
            row.data['legacy_source_id'] == 'u' && row.data['scale'] == 1000,
      ),
      isTrue,
    );
    final stock = await db
        .customSelect(
          "SELECT current_quantity_value FROM stock_levels WHERE id = 's1'",
        )
        .getSingle();
    expect(stock.data['current_quantity_value'], 42);
  });

  test('v4 infers only unanimous valid typed party evidence', () async {
    final raw = openLegacyFixture();
    raw.execute(
      "INSERT INTO branches (id, merchant_id, branch_code, name) VALUES ('b1', 'm1', 'B1', 'First'), ('b2', 'm1', 'B2', 'Second')",
    );
    raw.execute(
      "INSERT INTO customers (id, merchant_id, name) VALUES ('agreed', 'm1', 'A'), ('conflict', 'm1', 'C'), ('none', 'm1', 'N'), ('cust-general-cash', 'm1', 'Cash')",
    );
    raw.execute(
      "INSERT INTO audit_logs (id, merchant_id, branch_id, action, entity_type, entity_id) VALUES ('a', 'm1', 'b1', 'customer_created', 'customer', 'agreed'), ('b', 'm1', 'b1', 'customer_created', 'customer', 'conflict'), ('c', 'm1', 'b2', 'customer_created', 'customer', 'conflict'), ('d', 'm1', 'b1', 'customer_created', 'customer', 'cust-general-cash'), ('e', 'm1', 'system', 'customer_created', 'customer', 'none')",
    );
    raw.close();
    final db = AppDatabase.forTesting(NativeDatabase(file));
    addTearDown(db.close);
    final rows = await db
        .customSelect('SELECT id, branch_id, is_walk_in FROM customers')
        .get();
    final byId = {for (final row in rows) row.read<String>('id'): row.data};
    expect(byId['agreed']!['branch_id'], 'b1');
    expect(byId['conflict']!['branch_id'], isNull);
    expect(byId['none']!['branch_id'], isNull);
    expect(byId['cust-general-cash']!['branch_id'], isNull);
    expect(byId['cust-general-cash']!['is_walk_in'], 0);
  });

  test(
    'v8 assigns a sale-only product and retains its original invoice unit',
    () async {
      final initial = AppDatabase.forTesting(NativeDatabase(file));
      await initial.customSelect('SELECT 1').get();
      await initial.close();
      final raw = openLegacyFixture();
      restoreV8CatalogShape(raw);
      raw.execute('PRAGMA user_version = 8');
      raw.execute(
        "INSERT INTO branches (id, merchant_id, branch_code, name) VALUES ('b','m1','B','Main')",
      );
      raw.execute(
        "INSERT INTO customers (id, merchant_id, branch_id, name) VALUES ('c','m1','b','Customer')",
      );
      raw.execute(
        "INSERT INTO units (id, merchant_id, name, symbol, scale) VALUES ('base','m1','Unit','ea',1000), ('pack','m1','Box','bx',1)",
      );
      raw.execute(
        "INSERT INTO products (id, merchant_id, name, base_unit_id, default_selling_price, purchase_cost, track_stock) VALUES ('sold','m1','Sold','base',10,5,0), ('unknown','m1','Unknown','base',10,5,0)",
      );
      raw.execute(
        "INSERT INTO product_units (id, product_id, unit_id, conversion_factor) VALUES ('link','sold','pack',12)",
      );
      raw.execute(
        "INSERT INTO sales (id, merchant_id, branch_id, invoice_number, customer_id, subtotal, total_amount) VALUES ('sale','m1','b','INV-1','c',10,10)",
      );
      raw.execute(
        "INSERT INTO sale_items (id, sale_id, product_id, product_name, unit_id, unit_name, quantity_value, quantity_scale, unit_price, total_price) VALUES ('item','sale','sold','Sold','pack','Box',1,1,10,10)",
      );
      raw.close();

      final db = AppDatabase.forTesting(NativeDatabase(file));
      addTearDown(db.close);
      final products = {
        for (final row in await db.select(db.products).get()) row.id: row,
      };
      final link = await db.select(db.productUnits).getSingle();
      final units = {
        for (final row in await db.select(db.units).get()) row.id: row,
      };
      expect(products['sold']?.branchId, 'b');
      expect(products['unknown']?.branchId, isNull);
      expect(units[products['sold']!.baseUnitId]?.scale, 1000);
      expect(units[link.unitId]?.branchId, 'b');
      expect(units[link.unitId]?.legacySourceId, 'pack');
      expect(link.conversionFactor, 12);
      expect((await db.select(db.saleItems).getSingle()).unitId, 'pack');
    },
  );

  test('upgrades v7 and enforces one walk-in per branch', () async {
    var db = AppDatabase.forTesting(NativeDatabase(file));
    await db.customSelect('SELECT 1').get();
    await db.close();
    final raw = openLegacyFixture();
    restoreV7PartyShape(raw);
    raw.execute('PRAGMA user_version = 7');
    raw.execute(
      "INSERT INTO branches (id, merchant_id, branch_code, name) VALUES ('b', 'm1', 'B', 'Main')",
    );
    raw.execute(
      "INSERT INTO customers (id, merchant_id, name) VALUES ('c', 'm1', 'Customer')",
    );
    raw.execute(
      "INSERT INTO audit_logs (id, merchant_id, branch_id, action, entity_type, entity_id) VALUES ('a', 'm1', 'b', 'customer_created', 'customer', 'c')",
    );
    raw.close();
    db = AppDatabase.forTesting(NativeDatabase(file));
    addTearDown(db.close);
    final row = await db
        .customSelect(
          "SELECT branch_id, is_walk_in FROM customers WHERE id = 'c'",
        )
        .getSingle();
    expect(row.data, containsPair('branch_id', 'b'));
    expect(row.data, containsPair('is_walk_in', 0));
    await db.customStatement(
      "UPDATE customers SET is_walk_in = 1 WHERE id = 'c'",
    );
    await expectLater(
      db.customStatement(
        "INSERT INTO customers (id, merchant_id, branch_id, name, is_walk_in) VALUES ('other', 'm1', 'b', 'Other', 1)",
      ),
      throwsA(anything),
    );
  });

  void restoreV3Shape(sqlite.Database raw) {
    restoreV12ApprovalShape(raw);
    raw.execute('DROP TABLE IF EXISTS staff_pin_attempts');
    raw.execute('DROP TABLE IF EXISTS payment_cheques');
    for (final table in postingTables) {
      raw.execute('DROP TABLE IF EXISTS $table');
    }
    raw.execute('PRAGMA user_version = 3');
  }

  test('upgrades v6 without changing existing balances', () async {
    var db = AppDatabase.forTesting(NativeDatabase(file));
    await db.customSelect('SELECT 1').get();
    await db.close();
    final raw = openLegacyFixture();
    restoreV7PartyShape(raw);
    raw.execute(
      "INSERT INTO money_accounts (id, merchant_id, name, type, opening_balance, current_balance) VALUES ('a', 'm1', 'Cash', 'cash', 1200, 3456)",
    );
    raw.execute('DROP TABLE IF EXISTS money_account_movements');
    raw.execute('PRAGMA user_version = 6');
    raw.close();
    db = AppDatabase.forTesting(NativeDatabase(file));
    addTearDown(db.close);
    final tables = await db
        .customSelect("SELECT name FROM sqlite_master WHERE type = 'table'")
        .get();
    expect(
      tables.map((row) => row.read<String>('name')),
      contains('money_account_movements'),
    );
    expect(
      (await db.customSelect('PRAGMA user_version').getSingle()).read<int>(
        'user_version',
      ),
      39,
    );
    expect(
      await db.customSelect('SELECT * FROM money_account_movements').get(),
      isEmpty,
    );
    final account = await db
        .customSelect(
          "SELECT opening_balance, current_balance FROM money_accounts WHERE id = 'a'",
        )
        .getSingle();
    expect(account.read<int>('opening_balance'), 1200);
    expect(account.read<int>('current_balance'), 3456);
  });

  test('upgrades v4 and flags nonzero legacy stock for review', () async {
    await file.delete();
    final raw = openLegacyFixture();
    raw.execute(
      await File('test/core/database/fixtures/v4.sql').readAsString(),
    );
    raw.execute(
      "INSERT INTO merchants (id, merchant_code, business_name, business_preset) VALUES ('m', 'M', 'Shop', 'retail')",
    );
    raw.execute(
      "INSERT INTO branches (id, merchant_id, branch_code, name) VALUES ('b', 'm', 'B', 'Main')",
    );
    raw.execute(
      "INSERT INTO units (id, merchant_id, name, symbol) VALUES ('u', 'm', 'Item', 'ea')",
    );
    raw.execute(
      "INSERT INTO products (id, merchant_id, name, base_unit_id, default_selling_price, purchase_cost) VALUES ('p', 'm', 'Item', 'u', 150, 100)",
    );
    raw.execute(
      "INSERT INTO stock_levels (id, merchant_id, branch_id, product_id, current_quantity_value, average_cost) VALUES ('nonzero', 'm', 'b', 'p', 125, 99), ('zero', 'm', 'b', 'p', 0, 99)",
    );
    raw.close();
    final db = AppDatabase.forTesting(NativeDatabase(file));
    final rows = await db
        .customSelect(
          'SELECT id, current_quantity_value, average_cost, inventory_value, needs_valuation_review FROM stock_levels ORDER BY id',
        )
        .get();
    expect(rows[0].data, containsPair('current_quantity_value', 125));
    expect(rows[0].data, containsPair('average_cost', 99));
    expect(rows[0].data, containsPair('inventory_value', null));
    expect(rows[0].data, containsPair('needs_valuation_review', 1));
    expect(rows[1].data, containsPair('needs_valuation_review', 0));
    for (final entry in {
      'stock_movements': 'inventory_value_delta',
      'sale_items': 'issued_inventory_value',
      'return_items': 'source_invoice_item_id',
      'return_items.quantity_scale': 'quantity_scale',
      'return_items.allocated_inventory_value': 'allocated_inventory_value',
    }.entries) {
      final table = entry.key.split('.').first;
      final columns = await db.customSelect('PRAGMA table_info($table)').get();
      expect(
        columns.map((row) => row.read<String>('name')),
        contains(entry.value),
      );
    }
    expect(
      (await db.customSelect('PRAGMA user_version').getSingle()).read<int>(
        'user_version',
      ),
      39,
    );
    await db.close();
  });

  test('upgrades v5 with stock count tables and indexes', () async {
    var db = AppDatabase.forTesting(NativeDatabase(file));
    await db.customSelect('SELECT 1').get();
    await db.close();
    final raw = openLegacyFixture();
    restoreV7PartyShape(raw);
    raw.execute('DROP TABLE IF EXISTS money_account_movements');
    raw.execute('DROP TABLE stock_count_locks');
    raw.execute('DROP TABLE stock_count_items');
    raw.execute('DROP TABLE stock_counts');
    raw.execute('PRAGMA user_version = 5');
    raw.close();
    db = AppDatabase.forTesting(NativeDatabase(file));
    addTearDown(db.close);
    final tables = await db
        .customSelect("SELECT name FROM sqlite_master WHERE type = 'table'")
        .get();
    expect(
      tables.map((row) => row.read<String>('name')),
      containsAll(['stock_counts', 'stock_count_items', 'stock_count_locks']),
    );
    final columns = await db
        .customSelect('PRAGMA table_info(stock_count_items)')
        .get();
    expect(
      columns.map((row) => row.read<String>('name')),
      containsAll([
        'snapshot_quantity',
        'snapshot_version',
        'counted_quantity',
        'adjustment_movement_id',
      ]),
    );
    final indexes = await db
        .customSelect("SELECT name FROM sqlite_master WHERE type = 'index'")
        .get();
    expect(
      indexes.map((row) => row.read<String>('name')),
      containsAll(['stock_count_locks_count_id', 'stock_movements_scope']),
    );
  });
  test('rejects an incomplete v5 schema without applying changes', () async {
    final initial = AppDatabase.forTesting(NativeDatabase(file));
    await initial.customSelect('SELECT 1').get();
    await initial.close();
    final raw = openLegacyFixture();
    raw.execute('DROP TABLE IF EXISTS money_account_movements');
    raw.execute('DROP TABLE stock_count_locks');
    raw.execute('DROP TABLE stock_count_items');
    raw.execute('DROP TABLE stock_counts');
    raw.execute('DROP TABLE posting_receipts');
    raw.execute('PRAGMA user_version = 5');
    raw.close();
    final db = AppDatabase.forTesting(NativeDatabase(file));
    await expectLater(
      db.customSelect('SELECT 1').get(),
      throwsA(isA<DatabaseMigrationException>()),
    );
    await db.close();
    final unchanged = sqlite.sqlite3.open(
      file.path,
      mode: sqlite.OpenMode.readOnly,
    );
    expect(unchanged.select('PRAGMA user_version').single['user_version'], 5);
    expect(
      unchanged.select(
        "SELECT name FROM sqlite_master WHERE name = 'stock_counts'",
      ),
      isEmpty,
    );
    unchanged.close();
  });
  test('rejects an incomplete v4 schema without applying changes', () async {
    final raw = openLegacyFixture();
    raw.execute('DROP TABLE posting_receipts');
    raw.close();
    final db = AppDatabase.forTesting(NativeDatabase(file));
    await expectLater(
      db.customSelect('SELECT 1').get(),
      throwsA(isA<DatabaseMigrationException>()),
    );
    await db.close();
    final unchanged = sqlite.sqlite3.open(
      file.path,
      mode: sqlite.OpenMode.readOnly,
    );
    expect(unchanged.select('PRAGMA user_version').single['user_version'], 4);
    expect(
      unchanged.select('PRAGMA table_info(stock_levels)').map((r) => r['name']),
      isNot(contains('inventory_value')),
    );
    unchanged.close();
  });

  test(
    'upgrades v3 atomically without changing queued legacy events',
    () async {
      final raw = openLegacyFixture();
      restoreV3Shape(raw);
      raw.execute(
        "INSERT INTO sync_outbox (id, merchant_id, entity_type, entity_id, operation, payload, status, retry_count, created_at) VALUES ('old-event', 'm1', 'sale', 's1', 'insert', '{}', 'failed', 3, 42)",
      );
      raw.close();

      final db = AppDatabase.forTesting(
        NativeDatabase.createBackgroundConnection(file),
      );
      addTearDown(db.close);
      final tables = await db
          .customSelect("SELECT name FROM sqlite_master WHERE type = 'table'")
          .get();
      expect(
        tables.map((row) => row.read<String>('name')),
        containsAll(postingTables),
      );
      final version = await db.customSelect('PRAGMA user_version').getSingle();
      expect(version.read<int>('user_version'), 39);
      final event = await db.select(db.syncOutbox).getSingle();
      expect(event.id, 'old-event');
      expect(event.status, 'failed');
      expect(event.retryCount, 3);
    },
  );

  test('refuses to stamp an incomplete v3 database as migrated', () async {
    final raw = openLegacyFixture();
    restoreV3Shape(raw);
    raw.execute('DROP TABLE approval_requests');
    raw.close();

    final db = AppDatabase.forTesting(NativeDatabase(file));
    await expectLater(
      db.select(db.merchants).get(),
      throwsA(isA<DatabaseMigrationException>()),
    );
    await db.close();

    final original = sqlite.sqlite3.open(
      file.path,
      mode: sqlite.OpenMode.readOnly,
    );
    addTearDown(original.close);
    expect(original.select('PRAGMA user_version').single['user_version'], 3);
    expect(
      original.select(
        "SELECT name FROM sqlite_master WHERE name = 'posting_receipts'",
      ),
      isEmpty,
    );
  });

  test(
    'repairs v2 stamped with early v1 shape and keeps a WAL snapshot',
    () async {
      final initial = openLegacyFixture();
      final outboxSql =
          initial
                  .select(
                    "SELECT sql FROM sqlite_master WHERE name='sync_outbox'",
                  )
                  .single['sql']
              as String;
      initial.close();
      await file.delete();
      final raw = openLegacyFixture();
      raw.execute(
        await File('test/core/database/fixtures/v1_early.sql').readAsString(),
      );
      raw.execute(outboxSql);
      raw.execute(
        "INSERT INTO merchants (id, merchant_code, business_name, business_preset) VALUES ('m1', 'M1', 'Shop', 'retail')",
      );
      raw.execute(
        "INSERT INTO sync_outbox (id, merchant_id, entity_type, entity_id, operation, payload, status, created_at) VALUES ('event', 'm1', 'sale', 's1', 'insert', '{}', 'failed', 42)",
      );
      raw.execute('PRAGMA user_version = 2');
      raw.execute('PRAGMA journal_mode = WAL');
      raw.execute(
        "UPDATE merchants SET business_name = 'WAL Shop' WHERE id = 'm1'",
      );
      final migrated = AppDatabase.forTesting(NativeDatabase(file));
      expect(
        (await migrated
                .customSelect('SELECT business_name FROM merchants')
                .getSingle())
            .read<String>('business_name'),
        'WAL Shop',
      );
      expect(
        await migrated.customSelect('SELECT * FROM products').get(),
        isEmpty,
      );
      expect(
        (await migrated
                .customSelect(
                  "SELECT status FROM sync_outbox WHERE id = 'event'",
                )
                .getSingle())
            .read<String>('status'),
        'failed',
      );
      expect(
        (await migrated.customSelect('PRAGMA integrity_check').getSingle())
            .data
            .values
            .single,
        'ok',
      );
      expect(
        await migrated.customSelect('PRAGMA foreign_key_check').get(),
        isEmpty,
      );
      await migrated.close();
      raw.close();
      final snapshots = dir
          .listSync()
          .whereType<File>()
          .where((f) => f.path.contains('.pre-migration-'))
          .toList();
      expect(snapshots, hasLength(1));
      final snapshot = sqlite.sqlite3.open(
        snapshots.single.path,
        mode: sqlite.OpenMode.readOnly,
      );
      expect(
        snapshot
            .select("SELECT business_name FROM merchants WHERE id='m1'")
            .single['business_name'],
        'WAL Shop',
      );
      expect(snapshot.select('PRAGMA user_version').single.values.single, 2);
      snapshot.close();
      final reopened = AppDatabase.forTesting(NativeDatabase(file));
      expect(
        (await reopened
                .customSelect('SELECT count(*) AS n FROM merchants')
                .getSingle())
            .read<int>('n'),
        1,
      );
      await reopened.close();
    },
  );

  test('upgrades the early v1 schema and preserves merchant rows', () async {
    await file.delete();
    final raw = openLegacyFixture();
    raw.execute(
      await File('test/core/database/fixtures/v1_early.sql').readAsString(),
    );
    raw.execute(
      "INSERT INTO merchants (id, merchant_code, business_name, business_preset) VALUES ('m1', 'M1', 'Shop', 'retail')",
    );
    raw.close();
    final db = AppDatabase.forTesting(NativeDatabase(file));
    expect(
      (await db.customSelect('SELECT id FROM merchants').getSingle())
          .read<String>('id'),
      'm1',
    );
    expect(await db.customSelect('SELECT * FROM products').get(), isEmpty);
    expect(await db.customSelect('SELECT * FROM sync_outbox').get(), isEmpty);
    await db.close();
  });

  test(
    'upgrades the complete v1 schema without losing merchant rows',
    () async {
      await file.delete();
      final raw = openLegacyFixture();
      raw.execute(
        await File('test/core/database/fixtures/v1_pre_sync.sql')
            .readAsString(),
      );
      raw.execute(
        "INSERT INTO merchants (id, merchant_code, business_name, business_preset) VALUES ('m1', 'M1', 'Shop', 'retail')",
      );
      raw.execute(
        "INSERT INTO branches (id, merchant_id, branch_code, name) VALUES ('b1', 'm1', 'B1', 'Main')",
      );
      raw.execute(
        "INSERT INTO units (id, merchant_id, name, symbol) VALUES ('u1', 'm1', 'Item', 'ea')",
      );
      raw.execute(
        "INSERT INTO products (id, merchant_id, name, base_unit_id, default_selling_price, purchase_cost) VALUES ('p1', 'm1', 'Item', 'u1', 150, 100)",
      );
      raw.execute(
        "INSERT INTO stock_levels (id, merchant_id, branch_id, product_id, current_quantity_value, average_cost) VALUES ('stock1', 'm1', 'b1', 'p1', 125, 100)",
      );
      raw.close();
      final db = AppDatabase.forTesting(NativeDatabase(file));
      expect(
        (await db.customSelect('SELECT id FROM merchants').getSingle())
            .read<String>('id'),
        'm1',
      );
      final stock = await db
          .customSelect(
            "SELECT id, current_quantity_value, average_cost FROM stock_levels",
          )
          .getSingle();
      expect(stock.read<String>('id'), 'stock1');
      expect(stock.read<int>('current_quantity_value'), 125);
      expect(stock.read<int>('average_cost'), 100);
      expect(await db.customSelect('PRAGMA foreign_key_check').get(), isEmpty);
      expect(await db.customSelect('SELECT * FROM sync_outbox').get(), isEmpty);
      expect(
        (await db.customSelect('PRAGMA user_version').getSingle())
            .data
            .values
            .single,
        39,
      );
      await db.close();
    },
  );

  test('upgrades the complete v2 schema and preserves queued events', () async {
    final initial = openLegacyFixture();
    final outboxSql =
        initial
                .select(
                  "SELECT sql FROM sqlite_master WHERE name='sync_outbox'",
                )
                .single['sql']
            as String;
    initial.close();
    await file.delete();
    final raw = openLegacyFixture();
    raw.execute(
      await File('test/core/database/fixtures/v1_pre_sync.sql').readAsString(),
    );
    raw.execute(outboxSql);
    raw.execute(
      "INSERT INTO sync_outbox (id, merchant_id, entity_type, entity_id, operation, payload, status, retry_count, created_at) VALUES ('event', 'm1', 'sale', 's1', 'insert', '{}', 'failed', 3, 42)",
    );
    raw.execute('PRAGMA user_version = 2');
    raw.close();
    final db = AppDatabase.forTesting(NativeDatabase(file));
    final event = await db
        .customSelect('SELECT id, status, retry_count FROM sync_outbox')
        .getSingle();
    expect(event.read<String>('id'), 'event');
    expect(event.read<String>('status'), 'failed');
    expect(event.read<int>('retry_count'), 3);
    await db.close();
  });

  test(
    'rolls back schema additions when foreign key validation fails',
    () async {
      final raw = openLegacyFixture();
      final keep = {
        'merchants',
        'branches',
        'devices',
        'users',
        'audit_logs',
        'categories',
        'units',
        'products',
        'product_units',
        'stock_levels',
        'stock_movements',
      };
      for (final row in raw.select(
        "SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%'",
      )) {
        final name = row['name'] as String;
        if (!keep.contains(name)) raw.execute('DROP TABLE "$name"');
      }
      raw.execute('ALTER TABLE users DROP COLUMN branch_id');
      raw.execute(
        "INSERT INTO stock_levels (id, merchant_id, branch_id, product_id, current_quantity_value) VALUES ('stock', 'm1', 'missing', 'missing', 5)",
      );
      raw.execute('PRAGMA user_version = 1');
      raw.close();
      final db = AppDatabase.forTesting(NativeDatabase(file));
      await expectLater(
        db.customSelect('SELECT 1').get(),
        throwsA(isA<DatabaseMigrationException>()),
      );
      await db.close();
      final unchanged = sqlite.sqlite3.open(
        file.path,
        mode: sqlite.OpenMode.readOnly,
      );
      expect(unchanged.select('PRAGMA user_version').single.values.single, 1);
      expect(
        unchanged.select(
          "SELECT name FROM sqlite_master WHERE type='table' AND name='customers'",
        ),
        isEmpty,
      );
      expect(
        unchanged.select("PRAGMA table_info(users)").map((r) => r['name']),
        isNot(contains('branch_id')),
      );
      expect(
        unchanged
            .select('SELECT current_quantity_value FROM stock_levels')
            .single['current_quantity_value'],
        5,
      );
      unchanged.close();
    },
  );

  for (final version in [0, 999]) {
    test('rejects existing version $version without altering data', () async {
      final raw = openLegacyFixture();
      raw.execute('PRAGMA user_version = $version');
      raw.close();
      final db = AppDatabase.forTesting(NativeDatabase(file));
      try {
        await expectLater(
          db.customSelect('SELECT 1').get(),
          throwsA(isA<DatabaseMigrationException>()),
        );
      } finally {
        await db.close();
      }
      final unchanged = sqlite.sqlite3.open(
        file.path,
        mode: sqlite.OpenMode.readOnly,
      );
      expect(
        unchanged.select('PRAGMA user_version').single.values.single,
        version,
      );
      expect(unchanged.select('SELECT id FROM merchants').single['id'], 'm1');
      unchanged.close();
    });
  }

  test(
    'rejects unknown schema and preserves the original and snapshot',
    () async {
      final raw = openLegacyFixture();
      raw.execute('ALTER TABLE merchants ADD COLUMN unknown_column TEXT');
      raw.execute('PRAGMA user_version = 2');
      raw.close();
      final db = AppDatabase.forTesting(NativeDatabase(file));
      DatabaseMigrationException? failure;
      try {
        await db.customSelect('SELECT 1').get();
        fail('Expected a migration failure');
      } on DatabaseMigrationException catch (error) {
        failure = error;
      }
      expect(failure.backupPath, isNotNull);
      await db.close();
      final unchanged = sqlite.sqlite3.open(
        file.path,
        mode: sqlite.OpenMode.readOnly,
      );
      expect(unchanged.select('PRAGMA user_version').single.values.single, 2);
      expect(unchanged.select('SELECT id FROM merchants').single['id'], 'm1');
      unchanged.close();
      final backup = sqlite.sqlite3.open(
        failure.backupPath!,
        mode: sqlite.OpenMode.readOnly,
      );
      expect(backup.select('SELECT id FROM merchants').single['id'], 'm1');
      backup.close();
    },
  );
}
