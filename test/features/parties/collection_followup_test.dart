import 'dart:io';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:mini_business_os/core/files/export_destination.dart';
import 'package:mini_business_os/features/parties/presentation/screens/collection_followup_screen.dart';
import 'package:mini_business_os/features/parties/presentation/collection_statement.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/features/commercial/domain/feature_access.dart';
import 'package:mini_business_os/features/parties/domain/services/collection_followup.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  late CommercialScope scope;
  late CollectionFollowup service;
  Future<FollowUp> current() async => (await service.load()).single;
  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    scope = CommercialScope.forTesting(db, 'm', 'b', 'owner');
    service = CollectionFollowup(scope);
    await db.customStatement('PRAGMA foreign_keys=OFF');
    await db.customStatement(
      "INSERT INTO merchants(id,merchant_code,business_name,business_preset) VALUES('m','M','متجر النور','general_trade')",
    );
    await db.customStatement(
      "INSERT INTO branches(id,merchant_id,branch_code,name) VALUES('b','m','B','Main')",
    );
    await db.customStatement(
      "INSERT INTO users(id,merchant_id,branch_id,name,role,pin_hash) VALUES('owner','m','b','Owner','owner','unused')",
    );
    await db.customStatement(
      "INSERT INTO customers(id,merchant_id,branch_id,name,phone,current_balance) VALUES('c','m','b','أحمد عمر','٠١٠١٢٣٤٥٦٧٨',50000)",
    );
    await db.customStatement(
      "INSERT INTO sales(id,merchant_id,branch_id,invoice_number,customer_id,subtotal,total_amount,remaining_amount,created_at) VALUES('i','m','b','INV-123','c',50000,50000,50000,unixepoch()-864000)",
    );
  });
  tearDown(() async => db.close());

  Future<void> pay(String id, int amount) async {
    await db.customStatement(
      "INSERT INTO party_transactions(id,merchant_id,branch_id,party_type,party_id,transaction_type,amount,direction,payment_request_hash) VALUES(?,'m','b','customer','c','payment_collection',?,'credit','test')",
      [id, amount],
    );
    await db.customStatement(
      "INSERT INTO payment_allocations(id,merchant_id,branch_id,party_type,party_id,invoice_id,payment_id,signed_amount,currency) VALUES(?,'m','b','customer','c','i',?,?,'EGP')",
      [id, id, amount],
    );
    await db.customStatement(
      "INSERT INTO money_account_movements(id,merchant_id,branch_id,account_id,transaction_id,kind,signed_amount,currency,effective_at) VALUES(?,'m','b','bank',?,'customer_receipt',?,'EGP',unixepoch())",
      [id, id, amount],
    );
    await db.customStatement(
      "UPDATE customers SET current_balance=current_balance-? WHERE id='c'",
      [amount],
    );
  }

  test('a payment before a promise is not attributed to it, even in the same second', () async {
    await pay('prior', 10000);
    final debt = await current();
    await service.promise(
      debt,
      amountMinor: 40000,
      promisedFor: debt.today,
      nextContact: debt.today,
      assigneeId: 'owner',
    );
    expect((await service.outcomes()).linkedMinor, 0);
    await pay('after', 40000);
    final results = await service.outcomes();
    expect(results.onTime, 1);
    expect(results.linkedMinor, 40000);
    expect(results.receipts.values.single.single.id, 'after');
  });

  test(
    'withdrawal after preview prevents bytes reaching the file handler',
    () async {
      await service.consent(await current(), true);
      final old = await service.preview(await current());
      await service.consent(await current(), false);
      var calls = 0;
      final destination = ExportDestination.forTesting((_, _, _) async {
        calls++;
        return ExportResult.shared;
      });
      await expectLater(
        destination.deliver(
          name: 'test.pdf',
          mimeType: 'application/pdf',
          bytes: Uint8List(1),
          beforeRelease: () => service.authorizeShare(old),
        ),
        throwsStateError,
      );
      expect(calls, 0);
    },
  );

  testWidgets(
    'follow-up screen supports small displays and previews the right customer',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await service.consent(await current(), true);
      await tester.pumpWidget(
        MaterialApp(home: CollectionFollowupScreen(scope: scope)),
      );
      await tester.pumpAndSettle();
      final row = find.textContaining('INV-123');
      await tester.ensureVisible(row);
      await tester.pumpAndSettle();
      await tester.tap(row);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('معاينة التذكير'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('معاينة التذكير'));
      await tester.pumpAndSettle();
      expect(
        find.text('كشف متابعة السداد'),
        findsOneWidget,
        reason: tester
            .widgetList<Text>(find.byType(Text))
            .map((w) => w.data)
            .join(' • '),
      );
      expect(find.text('أحمد عمر'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  test(
    'promises never post cash and every preview is invalidated by a settlement',
    () async {
      final debt = await current();
      expect(debt.canSend, isFalse);
      await service.promise(
        debt,
        amountMinor: 50000,
        promisedFor: debt.today,
        nextContact: debt.today,
        assigneeId: 'owner',
      );
      expect(await db.select(db.moneyAccountMovements).get(), isEmpty);
      await service.consent(await current(), true);
      final full = await service.preview(await current());
      await pay('r1', 20000);
      await expectLater(service.authorizeShare(full), throwsStateError);
      final row = await current();
      expect(row.remainingMinor, 30000);
      expect(row.dueDate, debt.dueDate);
      expect(row.promisedFor, debt.today);
      expect((await service.payments(row)).single.amountMinor, 20000);
      final partial = await service.preview(row);
      await pay('r2', 30000);
      expect(await service.load(), isEmpty);
      await expectLater(service.authorizeShare(partial), throwsStateError);
      expect((await service.outcomes()).linkedMinor, 50000);
      expect((await db.select(db.moneyAccountMovements).get()).length, 2);
    },
  );
  test('returns reduce debt without counting as receipts; opt-out, dispute and shared phone block sharing', () async {
    await service.consent(await current(), true);
    final before = await service.preview(await current());
    await db.customStatement(
      "INSERT INTO returns(id,merchant_id,branch_id,return_number,return_type,source_invoice_id,party_id,subtotal,total_amount,refund_method) VALUES('ret','m','b','R','sale_return','i','c',20000,20000,'customer_balance')",
    );
    await db.customStatement(
      "UPDATE customers SET current_balance=30000 WHERE id='c'",
    );
    expect((await current()).remainingMinor, 30000);
    await expectLater(service.authorizeShare(before), throwsStateError);
    final adjusted = await service.preview(await current());
    await service.dispute(await current(), true);
    expect((await current()).canSend, isFalse);
    await service.dispute(await current(), false);
    await service.consent(await current(), false);
    await expectLater(service.authorizeShare(adjusted), throwsStateError);
    await service.consent(await current(), true);
    await db.customStatement(
      "INSERT INTO customers(id,merchant_id,branch_id,name,phone) VALUES('other','m','b','Other','+20 101-234-5678')",
    );
    expect((await current()).sharedPhone, isTrue);
    await expectLater(service.preview(await current()), throwsStateError);
    expect((await service.outcomes()).linkedMinor, 0);
  });
  test(
    'statement uses the approved party, cutoff, receipt and currency',
    () async {
      await pay('r', 20000);
      await service.consent(await current(), true);
      final pdf = CollectionStatement(
        await service.preview(await current()),
        false,
      );
      expect(pdf.lines.any((line) => line.$2 == '300.00 EGP'), isTrue);
      final bytes = await pdf.pdf();
      expect(String.fromCharCodes(bytes.take(4)), '%PDF');
      if (const bool.fromEnvironment('SAVE_COLLECTION_FIXTURE')) {
        await File('build/phase-three-baseline/statement.pdf')
            .writeAsBytes(bytes);
      }
    },
  );
  test(
    'one release per target, deadline and channel even after refresh',
    () async {
      await service.consent(await current(), true);
      final snapshot = await service.preview(await current());
      await service.authorizeShare(snapshot);
      await expectLater(service.authorizeShare(snapshot), throwsStateError);
      expect((await current()).canSend, isFalse);
      expect(
        await CollectionFollowup(
          CommercialScope.forTesting(db, 'm', 'other', 'owner'),
        ).load(),
        isEmpty,
      );
      expect(
        (await scope.rows('collection_contacts'))
            .where((r) => r['kind'] == 'prepared'),
        hasLength(1),
      );
    },
  );
}
