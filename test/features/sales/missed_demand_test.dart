import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/features/commercial/domain/feature_access.dart';
import 'package:mini_business_os/features/sales/domain/services/missed_demand.dart';

void main() {
  late AppDatabase db;
  late MissedDemandService service;
  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    final scope = CommercialScope.forTesting(db, 'merchant', 'branch', 'user');
    service = MissedDemandService(scope);
    await db.customStatement('PRAGMA foreign_keys = OFF');
    await db.customStatement(
      "INSERT INTO units (id,merchant_id,name,symbol,scale) VALUES ('piece','merchant','Piece','pc',1)",
    );
    await db.customStatement(
      "INSERT INTO products (id,merchant_id,name,base_unit_id,default_selling_price,purchase_cost) VALUES ('product','merchant','Item','piece',7500,0)",
    );
    await db.customStatement(
      "INSERT INTO stock_levels (id,merchant_id,branch_id,product_id,current_quantity_value) VALUES ('stock','merchant','branch','product',10)",
    );
    await db.customStatement(
      "INSERT INTO sales (id,merchant_id,branch_id,invoice_number,customer_id,subtotal,total_amount,created_at) VALUES ('sale','merchant','branch','INV','customer',22500,22500,unixepoch()+5)",
    );
    await db.customStatement(
      "INSERT INTO sale_items (id,sale_id,product_id,product_name,unit_id,unit_name,quantity_value,quantity_scale,base_unit_multiplier,unit_price,total_price) VALUES ('line','sale','product','Item','piece','Piece',3,1,1,7500,22500)",
    );
  });
  tearDown(() async => db.close());

  test('a retried request cannot change or claim an earlier sale', () async {
    const input = MissInput(
      name: 'Item',
      productId: 'product',
      quantity: 2,
      scale: 1,
    );
    await service.recordMiss(input, requestId: 'd');
    await service.recordMiss(input, requestId: 'd');
    expect(await service.openCounts(), {'product': 1});
    await expectLater(
      service.recordMiss(
        const MissInput(name: 'Changed', quantity: 1, scale: 1),
        requestId: 'd',
      ),
      throwsStateError,
    );
    await db.customStatement("UPDATE sales SET created_at=1");
    expect(
      await service.saleOptions('product', since: DateTime.now()),
      isEmpty,
    );
    await expectLater(
      service.allocate(
        id: 'link',
        demandId: 'd',
        saleItemId: 'line',
        quantity: 1,
        scale: 1,
      ),
      throwsStateError,
    );
  });

  test(
    'records demand without changing sales and refuses contact without consent',
    () async {
      await expectLater(
        service.recordMiss(
          const MissInput(name: 'Item', quantity: 3, scale: 1, phone: '0100'),
        ),
        throwsArgumentError,
      );
      await service.recordMiss(
        const MissInput(
          productId: 'product',
          name: 'Item',
          quantity: 3,
          scale: 1,
          priceMinor: 7500,
        ),
      );
      expect(await service.openCounts(), {'product': 1});
      expect((await service.summary())['requests'], 1);
      expect(
        (await db.customSelect('SELECT count(*) AS n FROM sales').getSingle())
            .read<int>('n'),
        1,
      );
    },
  );

  test('allocation is idempotent, bounded, and net of posted returns or cancellation', () async {
    final id = await service.recordMiss(
      const MissInput(
        productId: 'product',
        name: 'Item',
        quantity: 3,
        scale: 1,
      ),
    );
    await service.allocate(
      id: 'allocation',
      demandId: id,
      saleItemId: 'line',
      quantity: 3,
      scale: 1,
    );
    await service.allocate(
      id: 'allocation',
      demandId: id,
      saleItemId: 'line',
      quantity: 3,
      scale: 1,
    );
    expect((await service.summary())['recovered_minor'], 22500);
    await db.customStatement(
      "INSERT INTO returns (id,merchant_id,branch_id,return_number,return_type,subtotal,total_amount,refund_method) VALUES ('ret','merchant','branch','R','sale_return',7500,7500,'cash')",
    );
    await db.customStatement(
      "INSERT INTO return_items (id,return_id,product_id,product_name,source_invoice_item_id,quantity,quantity_scale,unit_cost,unit_price,total_amount) VALUES ('ri','ret','product','Item','line',1,1,0,7500,7500)",
    );
    expect((await service.summary())['recovered_minor'], 15000);
    await expectLater(
      service.allocate(
        id: 'other',
        demandId: id,
        saleItemId: 'line',
        quantity: 1,
        scale: 1,
      ),
      throwsStateError,
    );
    await db.customStatement(
      "UPDATE sales SET status='cancelled' WHERE id='sale'",
    );
    expect((await service.summary())['recovered_minor'], 0);
  });

  test(
    'returns are allocated once across two demands in stable order',
    () async {
      final first = await service.recordMiss(
        const MissInput(
          productId: 'product',
          name: 'Item',
          quantity: 2,
          scale: 1,
        ),
      );
      final second = await service.recordMiss(
        const MissInput(
          productId: 'product',
          name: 'Item',
          quantity: 1,
          scale: 1,
        ),
      );
      await service.allocate(
        id: 'first',
        demandId: first,
        saleItemId: 'line',
        quantity: 2,
        scale: 1,
      );
      await service.allocate(
        id: 'second',
        demandId: second,
        saleItemId: 'line',
        quantity: 1,
        scale: 1,
      );
      await db.customStatement(
        "INSERT INTO returns (id,merchant_id,branch_id,return_number,return_type,subtotal,total_amount,refund_method) VALUES ('ret','merchant','branch','R','sale_return',7500,7500,'cash')",
      );
      await db.customStatement(
        "INSERT INTO return_items (id,return_id,product_id,product_name,source_invoice_item_id,quantity,quantity_scale,unit_cost,unit_price,total_amount) VALUES ('ri','ret','product','Item','line',1,1,0,7500,7500)",
      );
      final remaining = await service.remainingByDemand();
      expect(remaining[first], 0);
      expect(remaining[second], 1000000);
      expect(await service.openCounts(), {'product': 1});
      expect((await service.summary())['recovered_minor'], 15000);
    },
  );

  test('packaging and scaled returns use base quantities exactly', () async {
    await db.customStatement(
      "INSERT INTO sale_items (id,sale_id,product_id,product_name,unit_id,unit_name,quantity_value,quantity_scale,base_unit_multiplier,unit_price,total_price) VALUES ('pack','sale','product','Item','box','Box',2,1,12,12000,24000)",
    );
    final id = await service.recordMiss(
      const MissInput(
        productId: 'product',
        name: 'Item',
        quantity: 24,
        scale: 1,
      ),
    );
    await service.allocate(
      id: 'pack-allocation',
      demandId: id,
      saleItemId: 'pack',
      quantity: 2,
      scale: 1,
      baseMultiplier: 12,
    );
    await db.customStatement(
      "INSERT INTO returns (id,merchant_id,branch_id,return_number,return_type,subtotal,total_amount,refund_method) VALUES ('ret','merchant','branch','R','sale_return',6000,6000,'cash')",
    );
    await db.customStatement(
      "INSERT INTO return_items (id,return_id,product_id,product_name,source_invoice_item_id,quantity,quantity_scale,base_unit_multiplier,unit_cost,unit_price,total_amount) VALUES ('ri','ret','product','Item','pack',500,1000,12,0,12000,6000)",
    );
    expect((await service.summary())['recovered_minor'], 18000);
    expect((await service.remainingByDemand())[id], 6000000);
  });

  test(
    'free name mapping preserves original and availability is scoped',
    () async {
      final id = await service.recordMiss(
        const MissInput(name: 'Blue shirt', quantity: 1, scale: 1),
      );
      await service.mapProduct(id, 'product');
      await service.setStatus(id, 'available');
      final rows = await service.list();
      expect(rows.single['name'], 'Blue shirt');
      expect((await service.summary())['available'], 1);
    },
  );
}
