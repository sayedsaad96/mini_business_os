import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/database/stock_quantity.dart';
import '../../../../core/l10n/app_locale_state.dart';
import '../../../../core/money/money.dart';
import '../../../../core/posting/posting_context.dart';
import '../../../../core/posting/posting_gateway.dart';
import '../../../../core/quantity/quantity.dart';
import '../../../auth/domain/models/staff_session.dart';
import '../../../auth/domain/services/staff_auth_service.dart';
import '../../domain/models/stock_movement.dart';
import '../../domain/repositories/inventory_repository.dart';
import '../../domain/repositories/stock_count_repository.dart';

class StockCountRepositoryImpl implements StockCountRepository {
  StockCountRepositoryImpl(this._db, this._auth, this._inventory, {this._postingGateway});

  final AppDatabase _db;
  final StaffAuthService _auth;
  final InventoryRepository _inventory;
  final PostingGateway? _postingGateway;
  static const _uuid = Uuid();

  @override
  Future<List<StockCount>> listCounts(String branchId) async {
    final session = _captureSession();
    final actor = await _requireActor(session, branchId);
    final headers = _db.stockCounts;
    final items = _db.stockCountItems;
    final rows =
        await (_db.select(headers).join([
                innerJoin(items, items.countId.equalsExp(headers.id)),
              ])
              ..where(
                headers.branchId.equals(branchId) &
                    headers.merchantId.equals(actor.merchantId),
              )
              ..orderBy([
                OrderingTerm.desc(headers.createdAt),
                OrderingTerm.desc(headers.id),
                OrderingTerm.asc(items.productId),
              ]))
            .get();
    final grouped = <StockCountEntry, List<StockCountItemEntry>>{};
    for (final row in rows) {
      final header = row.readTable<$StockCountsTable, StockCountEntry>(headers);
      (grouped[header] ??= []).add(
        row.readTable<$StockCountItemsTable, StockCountItemEntry>(items),
      );
    }
    _requireSession(session);
    return grouped.entries.map((row) => _toCount(row.key, row.value)).toList();
  }

  @override
  Future<StockCount> start({
    required String branchId,
    required Set<String> productIds,
    bool blind = false,
  }) async {
    final session = _captureSession();
    final ids = productIds.toList()..sort();
    return _db.transaction(() async {
      final actor = await _requireActor(session, branchId, write: true);
      if (ids.isEmpty) {
        throw StateError(
          l10n(
            'اختر صنفًا واحدًا على الأقل للجرد',
            'Select at least one product to count',
          ),
        );
      }
      final countId = _uuid.v4();
      await _db
          .into(_db.stockCounts)
          .insert(
            StockCountsCompanion.insert(
              id: countId,
              merchantId: actor.merchantId,
              branchId: branchId,
              openedByUserId: actor.id,
              status: StockCountStatus.counting.name,
              blind: Value(blind),
            ),
          );

      for (final productId in ids) {
        final stock = await StockQuantity.load(
          _db,
          merchantId: actor.merchantId,
          branchId: branchId,
          productId: productId,
        );
        if (!stock.product.trackStock || !stock.product.isActive) {
          throw StateError(
            l10n(
              'الصنف ${stock.product.name} غير قابل للجرد',
              'Product ${stock.product.name} cannot be counted',
            ),
          );
        }
        final version = await _snapshotVersion(stock, branchId);
        await _db
            .into(_db.stockCountItems)
            .insert(
              StockCountItemsCompanion.insert(
                countId: countId,
                productId: productId,
                productName: stock.product.name,
                snapshotQuantity: BigInt.from(stock.onHand.rawValue),
                quantityScale: stock.onHand.scale,
                snapshotVersion: version,
              ),
            );
        await _db
            .into(_db.stockCountLocks)
            .insert(
              StockCountLocksCompanion.insert(
                merchantId: actor.merchantId,
                branchId: branchId,
                productId: productId,
                countId: countId,
              ),
            );
      }
      final header = await _header(countId);
      await _audit(header, actor.id, 'stock_count_started');
      return _result(countId, session);
    });
  }

  @override
  Future<StockCount> submit({
    required String countId,
    required Map<String, Quantity> quantities,
  }) async {
    final session = _captureSession();
    final recorded = Map<String, Quantity>.of(quantities);
    return _db.transaction(() async {
      final header = await _header(countId);
      final actor = await _requireActor(
        session,
        header.branchId,
        write: true,
        merchantId: header.merchantId,
      );
      _requireOwner(header, actor);
      _requireStatus(header, StockCountStatus.counting);
      final items = await _items(countId);
      if (items.isEmpty ||
          recorded.length != items.length ||
          items.any((item) => !recorded.containsKey(item.productId))) {
        throw StateError(
          l10n(
            'سجّل الكمية الفعلية لكل الأصناف المختارة',
            'Enter the actual quantity for all selected products',
          ),
        );
      }
      for (final item in items) {
        final quantity = recorded[item.productId]!.rescaleExact(
          item.quantityScale,
        );
        if (quantity.isNegative) {
          throw StateError(
            l10n(
              'الكمية المعدودة لا يمكن أن تكون سالبة',
              'Counted quantity cannot be negative',
            ),
          );
        }
        await (_db.update(_db.stockCountItems)..where(
              (row) =>
                  row.countId.equals(countId) &
                  row.productId.equals(item.productId),
            ))
            .write(
              StockCountItemsCompanion(
                countedQuantity: Value(BigInt.from(quantity.rawValue)),
              ),
            );
      }
      await _changeStatus(header, StockCountStatus.review);
      await _audit(header, actor.id, 'stock_count_submitted');
      return _result(countId, session);
    });
  }

  @override
  Future<StockCount> post(String countId) async {
    final session = _captureSession();
    return _db.transaction(() async {
      final header = await _header(countId);
      final gateway = _postingGateway;
      if (gateway == null) {
        await _postCount(header, session, enqueueLegacy: true);
      } else {
        await _requireActor(session, header.branchId, write: true, merchantId: header.merchantId);
        final items = await _items(countId);
        final payloadHash = sha256.convert(utf8.encode(jsonEncode([
          for (final item in items) [item.productId, item.snapshotVersion, item.countedQuantity?.toString()],
        ]))).toString();
        await gateway.post(
          PostingRequest(
            transactionId: countId,
            action: stockCountPostAction,
            payloadHash: payloadHash,
            merchantId: header.merchantId,
            branchId: header.branchId,
            sessionId: session.id,
          ),
          (_) async {
            await _postCount(header, session, enqueueLegacy: false);
            final posted = await _header(countId);
            final postedItems = await _items(countId);
            final movements = await (_db.select(_db.stockMovements)
              ..where((row) => row.id.isIn(postedItems.map((item) => item.adjustmentMovementId).nonNulls))).get();
            return PostingCommit(
              effectiveAt: posted.closedAt,
              effects: {
                'stock_count': posted.toJson(),
                'stock_count_items': [for (final item in postedItems) {
                  ...item.toJson(),
                  'snapshotQuantity': item.snapshotQuantity.toString(),
                  'countedQuantity': item.countedQuantity?.toString(),
                }],
                'stock_movements': [for (final movement in movements) {
                  ...movement.toJson(),
                  'quantityValue': movement.quantityValue.toString(),
                  'inventoryValueDelta': movement.inventoryValueDelta?.toString(),
                }],
              },
            );
          },
        );
      }
      return _result(countId, session);
    });
  }

  Future<void> _postCount(StockCountEntry header, StaffSession session, {required bool enqueueLegacy}) async {
      final countId = header.id;
      final actor = await _requireActor(
        session,
        header.branchId,
        write: true,
        merchantId: header.merchantId,
      );
      if (!_canReview(actor)) {
        throw StateError(
          l10n(
            'اعتماد الجرد يتطلب مديرًا أو مالكًا مسجّلًا لهذا الفرع',
            'Posting a stock count requires a manager or owner signed in for this branch',
          ),
        );
      }
      _requireStatus(header, StockCountStatus.review);
      final items = await _items(countId);
      final claims =
          await (_db.select(_db.stockCountLocks)..where(
                (lock) =>
                    lock.countId.equals(countId) &
                    lock.merchantId.equals(header.merchantId) &
                    lock.branchId.equals(header.branchId),
              ))
              .get();
      final claimedProducts = claims.map((lock) => lock.productId).toSet();
      if (items.isEmpty ||
          claimedProducts.length != items.length ||
          items.any((item) => !claimedProducts.contains(item.productId))) {
        throw StateError(
          l10n(
            'تجميد الأصناف غير مكتمل لهذا الجرد',
            'Item freeze locks are incomplete for this stock count',
          ),
        );
      }

      final adjustments = <StockMovement>[];
      for (final item in items) {
        final stock = await StockQuantity.read(
          _db,
          merchantId: header.merchantId,
          branchId: header.branchId,
          productId: item.productId,
        );
        final counted = item.countedQuantity;
        if (counted == null ||
            !stock.product.trackStock ||
            item.quantityScale != stock.onHand.scale ||
            !await _snapshotMatches(
              stock,
              header.branchId,
              item.snapshotVersion,
            )) {
          throw StateError(
            l10n(
              'تغيّر الرصيد المسجّل للصنف ${item.productName}. ألغِ الجرد وابدأ جردًا جديدًا',
              'Recorded balance changed for ${item.productName}. Cancel this count and start a new one',
            ),
          );
        }
        final difference = counted - item.snapshotQuantity;
        if (difference == BigInt.zero) continue;
        final magnitude = difference.abs();
        if (magnitude > (BigInt.one << 63) - BigInt.one) {
          throw RangeError(
            l10n(
              'فرق كمية الجرد يتجاوز الحد المسموح',
              'Stock count variance exceeds the supported limit',
            ),
          );
        }
        adjustments.add(
          StockMovement(
            id: _uuid.v4(),
            merchantId: header.merchantId,
            branchId: header.branchId,
            productId: item.productId,
            movementType: difference.isNegative
                ? StockMovementType.adjustmentOut
                : StockMovementType.adjustmentIn,
            quantity: Quantity(magnitude.toInt(), scale: item.quantityScale),
            costPrice: Money(stock.level?.averageCost ?? 0),
            referenceType: 'stock_count',
            referenceId: countId,
            notes: l10n('ترحيل فروق الجرد', 'Stock count variance posting'),
            createdAt: DateTime.now(),
            createdByUserId: actor.id,
          ),
        );
      }

      // Releasing claims here lets the ordinary writer perform the adjustments.
      // The transaction prevents any other writer from observing the release early.
      await _releaseClaims(header);
      for (final movement in adjustments) {
        await _inventory.recordMovement(movement, enqueueLegacy: enqueueLegacy);
        await (_db.update(_db.stockCountItems)..where(
              (row) =>
                  row.countId.equals(countId) &
                  row.productId.equals(movement.productId),
            ))
            .write(
              StockCountItemsCompanion(
                adjustmentMovementId: Value(movement.id),
              ),
            );
      }
      await _changeStatus(
        header,
        StockCountStatus.posted,
        reviewer: actor.id,
        closedAt: DateTime.now(),
      );
      await _audit(header, actor.id, 'stock_count_posted');
  }

  @override
  Future<StockCount> cancel(String countId) async {
    final session = _captureSession();
    return _db.transaction(() async {
      final header = await _header(countId);
      final actor = await _requireActor(
        session,
        header.branchId,
        write: true,
        merchantId: header.merchantId,
      );
      if (header.status == StockCountStatus.counting.name) {
        _requireOwner(header, actor);
      } else {
        _requireStatus(header, StockCountStatus.review);
        if (!_canReview(actor)) {
          throw StateError(
            l10n(
              'إلغاء الجرد المرسل يتطلب مديرًا أو مالكًا لهذا الفرع',
              'Cancelling a submitted count requires a manager or owner for this branch',
            ),
          );
        }
      }
      await _releaseClaims(header);
      await _changeStatus(
        header,
        StockCountStatus.cancelled,
        closedAt: DateTime.now(),
      );
      await _audit(header, actor.id, 'stock_count_cancelled');
      return _result(countId, session);
    });
  }

  bool _canReview(User actor) =>
      actor.role == 'owner' || actor.role == 'manager';

  Future<User> _requireActor(
    StaffSession session,
    String branchId, {
    bool write = false,
    String? merchantId,
  }) async {
    _requireSession(session);
    if (session.branchId != branchId ||
        (merchantId != null && merchantId != session.merchantId)) {
      throw StateError(
        l10n(
          'جلسة الموظف لا تطابق فرع الجرد',
          'Staff session does not match the count branch',
        ),
      );
    }
    final branch =
        await (_db.select(_db.branches)..where(
              (row) =>
                  row.id.equals(branchId) &
                  row.merchantId.equals(session.merchantId),
            ))
            .getSingleOrNull();
    final actor =
        await (_db.select(_db.users)..where(
              (row) =>
                  row.id.equals(session.userId) &
                  row.merchantId.equals(session.merchantId) &
                  row.branchId.equals(branchId) &
                  row.isActive.equals(true),
            ))
            .getSingleOrNull();
    const writers = {'owner', 'manager', 'accountant', 'cashier'};
    final devices =
        await (_db.select(_db.devices)
              ..where((row) => row.isActive.equals(true))
              ..limit(2))
            .get();
    final device = devices.singleOrNull;
    if (branch == null ||
        branch.status != 'active' ||
        device == null ||
        device.id != session.deviceId ||
        device.merchantId != session.merchantId ||
        device.branchId != branchId ||
        actor == null ||
        (write && !writers.contains(actor.role))) {
      throw StateError(
        l10n(
          'اختر موظفًا نشطًا ومصرّحًا له في هذا الفرع',
          'Select an active authorized staff member in this branch',
        ),
      );
    }
    _requireSession(session);
    return actor;
  }

  StaffSession _captureSession() =>
      _auth.activeSession ??
      (throw StateError(
        l10n(
          'سجّل الدخول إلى جلسة الموظف أولًا',
          'Sign in to a staff session first',
        ),
      ));

  void _requireSession(StaffSession session) {
    if (_auth.activeSession?.id != session.id) {
      throw StateError(
        l10n(
          'تغيّرت جلسة الموظف أثناء العملية',
          'Staff session changed during the operation',
        ),
      );
    }
  }

  void _requireOwner(StockCountEntry count, User actor) {
    if (count.openedByUserId != actor.id && !_canReview(actor)) {
      throw StateError(
        l10n(
          'هذا الجرد يخص موظفًا آخر',
          'This stock count belongs to another staff member',
        ),
      );
    }
  }

  void _requireStatus(StockCountEntry count, StockCountStatus expected) {
    if (count.status != expected.name) {
      throw StateError(
        l10n(
          'حالة الجرد لا تسمح بهذا الإجراء',
          'Stock count status does not allow this action',
        ),
      );
    }
  }

  Future<StockCountEntry> _header(String countId) async {
    final count = await (_db.select(
      _db.stockCounts,
    )..where((row) => row.id.equals(countId))).getSingleOrNull();
    if (count == null) {
      throw StateError(l10n('الجرد غير متاح', 'Stock count is unavailable'));
    }
    return count;
  }

  Future<List<StockCountItemEntry>> _items(String countId) =>
      (_db.select(_db.stockCountItems)
            ..where((row) => row.countId.equals(countId))
            ..orderBy([(row) => OrderingTerm.asc(row.productId)]))
          .get();

  Future<StockCount> _result(String countId, StaffSession session) async {
    final result = _toCount(await _header(countId), await _items(countId));
    _requireSession(session);
    return result;
  }

  StockCount _toCount(
    StockCountEntry header,
    List<StockCountItemEntry> items,
  ) => StockCount(
    id: header.id,
    branchId: header.branchId,
    status: StockCountStatus.values.byName(header.status),
    blind: header.blind,
    createdAt: header.createdAt,
    reviewedByUserId: header.reviewedByUserId,
    items: List.unmodifiable(
      items.map(
        (item) => StockCountItem(
          productId: item.productId,
          productName: item.productName,
          snapshotQuantity: Quantity(
            item.snapshotQuantity.toInt(),
            scale: item.quantityScale,
          ),
          countedQuantity: item.countedQuantity == null
              ? null
              : Quantity(
                  item.countedQuantity!.toInt(),
                  scale: item.quantityScale,
                ),
          adjustmentMovementId: item.adjustmentMovementId,
        ),
      ),
    ),
  );

  Future<String> _snapshotVersion(StockQuantity stock, String branchId) async {
    final snapshot = await _snapshotData(stock, branchId);
    return _snapshotHash(stock.unit.id, snapshot);
  }

  Future<bool> _snapshotMatches(
    StockQuantity stock,
    String branchId,
    String expected,
  ) async {
    final snapshot = await _snapshotData(stock, branchId);
    if (_snapshotHash(stock.unit.id, snapshot) == expected) return true;
    // During migration a branch copy can replace an otherwise unchanged base unit.
    final oldUnit = stock.unit.legacySourceId;
    return oldUnit != null && _snapshotHash(oldUnit, snapshot) == expected;
  }

  String _snapshotHash(String unitId, List<Object?> snapshot) =>
      sha256.convert(utf8.encode(jsonEncode([unitId, ...snapshot]))).toString();

  Future<List<Object?>> _snapshotData(
    StockQuantity stock,
    String branchId,
  ) async {
    final history = await _db
        .customSelect(
          'SELECT count(*) AS movement_count FROM stock_movements '
          'WHERE merchant_id = ? AND branch_id = ? AND product_id = ?',
          variables: [
            Variable(stock.product.merchantId),
            Variable(branchId),
            Variable(stock.product.id),
          ],
          readsFrom: {_db.stockMovements},
        )
        .getSingle();
    final row = stock.level;
    return [
      stock.product.trackStock,
      stock.product.isActive,
      stock.onHand.rawValue.toString(),
      stock.onHand.scale,
      row?.id,
      row?.currentQuantityValue.toString(),
      row?.quantityScale,
      row?.inventoryValue?.toString(),
      row?.averageCost,
      row?.lastCost,
      row?.needsValuationReview,
      row?.updatedAt.millisecondsSinceEpoch,
      history.read<int>('movement_count'),
    ];
  }

  Future<int> _releaseClaims(StockCountEntry count) =>
      (_db.delete(_db.stockCountLocks)..where(
            (lock) =>
                lock.countId.equals(count.id) &
                lock.merchantId.equals(count.merchantId) &
                lock.branchId.equals(count.branchId),
          ))
          .go();

  Future<void> _changeStatus(
    StockCountEntry count,
    StockCountStatus status, {
    String? reviewer,
    DateTime? closedAt,
  }) async {
    final changed =
        await (_db.update(_db.stockCounts)..where(
              (row) =>
                  row.id.equals(count.id) & row.status.equals(count.status),
            ))
            .write(
              StockCountsCompanion(
                status: Value(status.name),
                reviewedByUserId: Value(reviewer),
                closedAt: Value(closedAt),
              ),
            );
    if (changed != 1) {
      throw StateError(
        l10n(
          'تغيّرت حالة الجرد أثناء العملية',
          'Stock count status changed during the operation',
        ),
      );
    }
  }

  Future<void> _audit(
    StockCountEntry count,
    String actorId,
    String action,
  ) async {
    await _db
        .into(_db.auditLogs)
        .insert(
          AuditLogsCompanion.insert(
            id: _uuid.v4(),
            merchantId: count.merchantId,
            branchId: Value(count.branchId),
            userId: Value(actorId),
            action: action,
            entityType: 'stock_count',
            entityId: count.id,
          ),
        );
  }
}
