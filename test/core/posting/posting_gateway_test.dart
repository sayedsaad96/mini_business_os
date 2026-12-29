import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/posting/posting_context.dart';
import 'package:mini_business_os/core/posting/posting_gateway.dart';

class Authority implements PostingAuthority {
  PostingContext context = const PostingContext(
    merchantId: 'm',
    branchId: 'b',
    deviceId: 'd',
    writerEpoch: 1,
    actorId: 'u',
    sessionId: 's',
  );
  int authorizations = 0;
  @override
  String captureSession() => context.sessionId;
  @override
  Future<PostingContext> resolve(
    PostingRequest request,
    String sessionId,
  ) async => context;
  @override
  Future<void> authorize(PostingRequest request, PostingContext context) async {
    authorizations++;
  }

  @override
  void verifyCurrentSession(PostingContext context) {}
}

void main() {
  late AppDatabase db;
  late Authority authority;
  late PostingGateway gateway;
  late Directory directory;
  late File databaseFile;
  const request = PostingRequest(
    transactionId: 't',
    action: 'sale',
    payloadHash: 'hash',
  );
  setUp(() async {
    directory = await Directory.systemTemp.createTemp('posting_gateway_test_');
    databaseFile = File('${directory.path}/posting.sqlite');
    db = AppDatabase.forTesting(NativeDatabase(databaseFile));
    await db
        .into(db.merchants)
        .insert(
          MerchantsCompanion.insert(
            id: 'm',
            merchantCode: 'm',
            businessName: 'shop',
            businessPreset: 'general',
          ),
        );
    await db
        .into(db.branches)
        .insert(
          BranchesCompanion.insert(
            id: 'b',
            merchantId: 'm',
            branchCode: 'b',
            name: 'branch',
          ),
        );
    await db
        .into(db.devices)
        .insert(
          DevicesCompanion.insert(
            id: 'd',
            merchantId: 'm',
            branchId: const Value('b'),
            deviceName: 'device',
            platform: 'test',
          ),
        );
    await db
        .into(db.users)
        .insert(
          UsersCompanion.insert(
            id: 'u',
            merchantId: 'm',
            branchId: const Value('b'),
            name: 'staff',
            role: 'cashier',
            pinHash: 'hash',
          ),
        );
    authority = Authority();
    gateway = PostingGateway(db, authority);
  });
  tearDown(() async {
    await db.close();
    await directory.delete(recursive: true);
  });

  test('retries return durable receipt and reject changed requests', () async {
    var applications = 0;
    Future<PostingCommit> apply(PostingContext context) async {
      applications++;
      await context.allocateDocumentNumber(
        documentType: 'sale',
        documentId: 'invoice',
      );
      return const PostingCommit(effects: {'invoice': 'invoice'});
    }

    final first = await gateway.post(request, apply);
    await db.delete(db.syncOutbox).go();
    final retry = await gateway.post(request, apply);
    expect(retry.eventId, first.eventId);
    expect(retry.documents.single.number, first.documents.single.number);
    expect(applications, 1);
    expect(authority.authorizations, 1);
    authority.context = const PostingContext(
      merchantId: 'm',
      branchId: 'b',
      deviceId: 'd',
      writerEpoch: 1,
      actorId: 'u',
      sessionId: 'new-session',
    );
    final reissuedSession = await gateway.post(request, apply);
    expect(reissuedSession.eventId, first.eventId);
    await expectLater(
      gateway.post(
        const PostingRequest(
          transactionId: 't',
          action: 'sale',
          payloadHash: 'changed',
        ),
        apply,
      ),
      throwsStateError,
    );
  });

  test(
    'a committed event reports its action once; replays and rejections do not',
    () async {
      final posted = <String>[];
      gateway = PostingGateway(db, authority, onPosted: posted.add);
      Future<PostingCommit> apply(PostingContext context) async =>
          const PostingCommit(effects: {'invoice': 'invoice'});

      await gateway.post(request, apply);
      // The same request again is a replay of the stored receipt.
      await gateway.post(request, apply);
      expect(posted, [request.action]);

      // A post the authority rejects commits nothing and reports nothing.
      authority.context = const PostingContext(
        merchantId: 'm',
        branchId: 'b',
        deviceId: 'd',
        writerEpoch: 0,
        actorId: 'u',
        sessionId: 's',
      );
      await expectLater(
        gateway.post(
          const PostingRequest(
            transactionId: 't2',
            action: 'sale',
            payloadHash: 'hash',
          ),
          apply,
        ),
        throwsStateError,
      );
      expect(posted, [request.action]);
    },
  );

  test('retry after reopening returns the original receipt', () async {
    final first = await gateway.post(request, (context) async {
      await context.allocateDocumentNumber(
        documentType: 'sale',
        documentId: 'invoice',
      );
      return const PostingCommit(effects: {'invoice': 'invoice'});
    });
    await db.close();
    db = AppDatabase.forTesting(NativeDatabase(databaseFile));
    gateway = PostingGateway(db, authority);
    final retry = await gateway.post(
      request,
      (_) async => throw StateError('must not apply twice'),
    );
    expect(retry.eventId, first.eventId);
    expect(retry.documents.single.number, first.documents.single.number);
    expect(authority.authorizations, 1);
  });

  test('rejects inactive scope before applying', () async {
    await (db.update(db.devices)..where((d) => d.id.equals('d'))).write(
      const DevicesCompanion(isActive: Value(false)),
    );
    await expectLater(
      gateway.post(request, (_) async => const PostingCommit(effects: {})),
      throwsStateError,
    );
  });

  test('rejects unscoped staff and viewer roles', () async {
    final user = db.update(db.users)..where((u) => u.id.equals('u'));
    await user.write(const UsersCompanion(branchId: Value(null)));
    await expectLater(
      gateway.post(request, (_) async => const PostingCommit(effects: {})),
      throwsStateError,
    );
    await user.write(
      const UsersCompanion(branchId: Value('b'), role: Value('viewer')),
    );
    await expectLater(
      gateway.post(request, (_) async => const PostingCommit(effects: {})),
      throwsStateError,
    );
    expect(authority.authorizations, 0);
  });

  test('writes bundle hash from canonical effects and scope', () async {
    final receipt = await gateway.post(request, (context) async {
      await context.allocateDocumentNumber(
        documentType: 'sale',
        documentId: 'invoice',
      );
      return PostingCommit(
        effects: const {'z': 2, 'a': 1},
        dependencies: const ['prior'],
        effectiveAt: DateTime.utc(2026, 1, 1),
      );
    });
    final entry = await db.select(db.syncOutbox).getSingle();
    final bundle = jsonDecode(entry.payload) as Map<String, dynamic>;
    final actualHash = bundle.remove('payload_hash');
    Object? canonical(Object? value) {
      if (value is Map<String, dynamic>) {
        final keys = value.keys.toList()..sort();
        return {for (final key in keys) key: canonical(value[key])};
      }
      if (value is List) return value.map(canonical).toList();
      return value;
    }

    expect(
      actualHash,
      sha256.convert(utf8.encode(jsonEncode(canonical(bundle)))).toString(),
    );
    expect(bundle['request_hash'], 'hash');
    expect(bundle['event_id'], receipt.eventId);
    expect(bundle['device_sequence'], 1);
    expect(bundle['effective_at'], '2026-01-01T00:00:00.000Z');
    expect(entry.version, 2);
  });

  test(
    'parallel allocations within one posting get distinct numbers',
    () async {
      final receipt = await gateway.post(request, (context) async {
        await Future.wait([
          context.allocateDocumentNumber(documentType: 'sale', documentId: 'a'),
          context.allocateDocumentNumber(documentType: 'sale', documentId: 'b'),
        ]);
        return const PostingCommit(effects: {});
      });
      expect(receipt.documents.map((d) => d.number).toSet(), hasLength(2));
    },
  );

  test('rolls back effects and allocations on failure', () async {
    await expectLater(
      gateway.post(request, (context) async {
        await context.allocateDocumentNumber(
          documentType: 'sale',
          documentId: 'invoice',
        );
        await db
            .into(db.customers)
            .insert(
              CustomersCompanion.insert(
                id: 'c',
                merchantId: 'm',
                name: 'customer',
              ),
            );
        throw StateError('failure');
      }),
      throwsStateError,
    );
    expect(await db.select(db.customers).get(), isEmpty);
    expect(await db.select(db.auditLogs).get(), isEmpty);
    expect(await db.select(db.syncOutbox).get(), isEmpty);
    final receipt = await gateway.post(request, (context) async {
      await context.allocateDocumentNumber(
        documentType: 'sale',
        documentId: 'invoice',
      );
      return const PostingCommit(effects: {});
    });
    expect(receipt.documents.single.number.endsWith('-1'), isTrue);
  });

  for (final table in ['audit_logs', 'sync_outbox']) {
    test('rolls back invoice and receipt when $table insert fails', () async {
      await db
          .into(db.customers)
          .insert(
            CustomersCompanion.insert(
              id: 'c',
              merchantId: 'm',
              name: 'customer',
            ),
          );
      await db.customStatement(
        "CREATE TRIGGER fail_posting BEFORE INSERT ON $table BEGIN SELECT RAISE(ABORT, 'injected failure'); END",
      );
      await expectLater(
        gateway.post(request, (context) async {
          final number = await context.allocateDocumentNumber(
            documentType: 'sale',
            documentId: 'invoice',
          );
          await db
              .into(db.sales)
              .insert(
                SalesCompanion.insert(
                  id: 'invoice',
                  merchantId: 'm',
                  branchId: 'b',
                  invoiceNumber: number,
                  customerId: 'c',
                  subtotal: 100,
                  totalAmount: 100,
                ),
              );
          return const PostingCommit(effects: {'invoice': 'invoice'});
        }),
        throwsA(anything),
      );
      expect(await db.select(db.sales).get(), isEmpty);
      expect(await db.select(db.postingReceipts).get(), isEmpty);
      expect(await db.select(db.issuedDocumentNumbers).get(), isEmpty);
      expect(await db.select(db.auditLogs).get(), isEmpty);
      expect(await db.select(db.syncOutbox).get(), isEmpty);
    });
  }

  test('concurrent postings allocate distinct numbers', () async {
    Future<PostingReceipt> post(String id) => gateway.post(
      PostingRequest(transactionId: id, action: 'sale', payloadHash: id),
      (context) async {
        await context.allocateDocumentNumber(
          documentType: 'sale',
          documentId: id,
        );
        return PostingCommit(effects: {'id': id});
      },
    );
    final receipts = await Future.wait([post('a'), post('b')]);
    expect(
      receipts[0].documents.single.number,
      isNot(receipts[1].documents.single.number),
    );
  });

  // One membership rule for the gateway and the posting authorizer.
  group('branch membership', () {
    Future<void> addBranch(String id) => db
        .into(db.branches)
        .insert(
          BranchesCompanion.insert(
            id: id,
            merchantId: 'm',
            branchCode: id,
            name: id,
          ),
        );

    Future<PostingReceipt> postIn(String branchId, String deviceId, String id) {
      authority.context = PostingContext(
        merchantId: 'm',
        branchId: branchId,
        deviceId: deviceId,
        writerEpoch: 1,
        actorId: 'u',
        sessionId: 's',
      );
      return gateway.post(
        PostingRequest(transactionId: id, action: 'sale', payloadHash: id),
        (_) async => const PostingCommit(effects: {}),
      );
    }

    setUp(() async {
      // The staff member's primary branch is A, with explicit memberships in
      // A and B; the device and every request stay in B.
      await addBranch('a');
      await db.customStatement("UPDATE users SET branch_id='a' WHERE id='u'");
      await db.customStatement(
        "INSERT INTO user_branch_memberships (user_id, merchant_id, branch_id) VALUES ('u','m','a'), ('u','m','b')",
      );
    });

    test(
      'a member of a second branch posts there and retries return one receipt',
      () async {
        final first = await postIn('b', 'd', 't');
        final retry = await postIn('b', 'd', 't');
        expect(retry.eventId, first.eventId);
        expect(authority.authorizations, 1);
        expect(await db.select(db.postingReceipts).get(), hasLength(1));
        expect(await db.select(db.syncOutbox).get(), hasLength(1));
      },
    );

    test(
      'the primary branch stays available beside the extra membership',
      () async {
        await db
            .into(db.devices)
            .insert(
              DevicesCompanion.insert(
                id: 'd-a',
                merchantId: 'm',
                branchId: const Value('a'),
                deviceName: 'device a',
                platform: 'test',
              ),
            );
        await postIn('a', 'd-a', 'primary');
        expect(await db.select(db.postingReceipts).get(), hasLength(1));
      },
    );

    test('a branch the member was never assigned stays closed', () async {
      await addBranch('c');
      await db
          .into(db.devices)
          .insert(
            DevicesCompanion.insert(
              id: 'd-c',
              merchantId: 'm',
              branchId: const Value('c'),
              deviceName: 'device c',
              platform: 'test',
            ),
          );
      await expectLater(
        postIn('c', 'd-c', 'unassigned'),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            'Inactive or invalid posting scope',
          ),
        ),
      );
      expect(authority.authorizations, 0);
      expect(await db.select(db.postingReceipts).get(), isEmpty);
    });

    test('withdrawing the membership closes the second branch again', () async {
      await postIn('b', 'd', 'before');
      await db.customStatement(
        "DELETE FROM user_branch_memberships WHERE user_id='u' AND branch_id='b'",
      );
      await expectLater(postIn('b', 'd', 'after'), throwsStateError);
      expect(await db.select(db.postingReceipts).get(), hasLength(1));
    });

    test('a membership under another merchant never grants access', () async {
      await db.customStatement(
        "DELETE FROM user_branch_memberships WHERE user_id='u' AND branch_id='b'",
      );
      await db
          .into(db.merchants)
          .insert(
            MerchantsCompanion.insert(
              id: 'other',
              merchantCode: 'other',
              businessName: 'other shop',
              businessPreset: 'general',
            ),
          );
      await db.customStatement(
        "INSERT INTO user_branch_memberships (user_id, merchant_id, branch_id) VALUES ('u','other','b')",
      );
      await expectLater(postIn('b', 'd', 'foreign'), throwsStateError);
      expect(await db.select(db.postingReceipts).get(), isEmpty);
    });

    test('a member whose primary branch differs from every device branch is refused', () async {
      // No explicit memberships at all: only the primary branch applies.
      await db.customStatement(
        "DELETE FROM user_branch_memberships WHERE user_id='u'",
      );
      await expectLater(postIn('b', 'd', 'primary-only'), throwsStateError);
    });
  });
}
