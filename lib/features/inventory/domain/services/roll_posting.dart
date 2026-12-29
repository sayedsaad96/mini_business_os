part of 'roll_allocation.dart';

/// Called only by invoice posting callbacks, before their corresponding
/// nonzero stock movements. Both writes roll back with the invoice.
class RollPosting {
  RollPosting(this.db, [this._scope]);
  final AppDatabase db;
  final CommercialScope? _scope;

  Future<RollAllocation?> _access(
    String merchant,
    String branch,
    String product,
    String? actor,
    AppCapability permission,
  ) async {
    // Check membership even when the UI switch or the entitlement is off.
    final enrolled =
        await (db.select(db.commercialRecords)..where(
              (r) =>
                  r.merchantId.equals(merchant) &
                  r.branchId.equals(branch) &
                  r.kind.equals(_profiles) &
                  r.id.equals(product),
            ))
            .getSingleOrNull();
    if (enrolled == null) {
      return null;
    }
    final scope = _scope ?? await CommercialScope.current(_feature, permission);
    if (scope == null ||
        scope.db != db ||
        scope.branchId != branch ||
        scope.merchantId != merchant ||
        scope.userId != actor && actor != null) {
      throw StateError(
        l10n(
          'يلزم تفعيل حزمة الأقمشة وصلاحية الموظف لهذا الصنف',
          'Active fabric access required for this product',
        ),
      );
    }
    await scope.require(_feature, permission);
    return RollAllocation(scope);
  }

  Future<void> _advance(CommercialScope scope, String product) async {
    final profile = (await scope.read(_profiles, product))!;
    await scope.put(_profiles, product, {
      ...profile,
      'movements': (profile['movements'] as int) + 1,
    });
  }

  Future<void> cut({
    required StockQuantity stock,
    required String merchant,
    required String branch,
    required String actor,
    required String saleId,
    required String itemId,
    required RollSelection? selected,
    required Quantity length,
    required int netMinor,
  }) async {
    final product = stock.product.id;
    final service = await _access(merchant, branch, product, actor, _sell);
    if (service == null) {
      if (selected != null) {
        throw StateError('Roll no longer available');
      }
      return;
    }
    final p = await service._position(stock);
    if (!p.balanced) {
      throw StateError(
        l10n('راجع جرد اللفات قبل القص', 'Reconcile the rolls before cutting'),
      );
    }
    if (selected == null) {
      throw StateError(
        l10n(
          'اختر لفة لكل قطعة قماش في السلة',
          'Select a roll for each fabric line',
        ),
      );
    }
    final roll = p.rolls.where((r) => r.id == selected.rollId).firstOrNull;
    if (roll == null ||
        roll.version != selected.version ||
        selected.revision != p.revision ||
        selected.barcode != roll.barcode ||
        selected.scale != p.scale ||
        length.scale != p.scale ||
        selected.lengthRaw != length.rawValue) {
      throw StateError(
        l10n(
          'تغيّرت بيانات القص. اختر اللفة من جديد',
          'Cut details changed. Select the roll again',
        ),
      );
    }
    final proposal = proposeCut(length, [
      roll,
    ], CutConstraints(thresholdRaw: p.thresholdRaw));
    if (!proposal.canCut) {
      throw StateError(
        l10n('الطول المتصل غير كافٍ', 'Insufficient continuous length'),
      );
    }
    await service.scope.put(_rolls, roll.id, {
      ...roll.toJson(),
      'product_id': product,
      'version': roll.version + 1,
      'remaining_raw': proposal.remainderRaw,
      'remnant': true,
    });
    await service._event(product, 'cut', {
      'roll_id': roll.id,
      'barcode': roll.barcode,
      'sale_id': saleId,
      'sale_item_id': itemId,
      'before': roll.toJson(),
      'delta_raw': -length.rawValue,
      'scale': p.scale,
      'sellable_raw': proposal.sellableRaw,
      'waste_raw': proposal.wasteRaw,
      'remnant_sales_minor': roll.remnant ? netMinor : 0,
    }, id: 'cut:$itemId');
    await _advance(service.scope, product);
  }

  /// A sold cut becomes a separate piece, never an extension of the parent.
  /// Legacy lines without allocation are handled by the physical recount gate.
  Future<void> restorePiece({
    required String merchant,
    required String branch,
    required String? actor,
    required String product,
    required String saleId,
    required String itemId,
    required String? returnItemId,
    required Quantity length,
    bool damaged = false,
  }) async {
    final service = await _access(
      merchant,
      branch,
      product,
      actor,
      AppCapability.createReturn,
    );
    if (service == null) {
      return;
    }
    final scope = service.scope;
    final cut = await scope.read(_events, 'cut:$itemId');
    if (cut == null) {
      return;
    }
    if (cut['product_id'] != product ||
        cut['sale_id'] != saleId ||
        cut['scale'] != length.scale ||
        !length.isPositive ||
        length.rawValue > -(cut['delta_raw'] as int)) {
      throw StateError('Incorrect fabric return');
    }
    final parent = Roll.fromJson(cut['before'] as Map<String, dynamic>);
    final kind = returnItemId == null ? 'cancel' : 'return';
    final id = _uuid.v4();
    final code = 'R-$id';
    if (!damaged) {
      await scope.put(_rolls, id, {
        ...parent.toJson(),
        'id': id,
        'barcode': code,
        'source': '$kind $saleId / $itemId',
        'product_id': product,
        'version': 1,
        'remaining_raw': length.rawValue,
        'original_raw': length.rawValue,
        'remnant': true,
      });
    }
    await service._event(product, kind, {
      'sale_id': saleId,
      'sale_item_id': itemId,
      'parent_id': parent.id,
      'roll_id': damaged ? parent.id : id,
      'barcode': damaged ? parent.barcode : code,
      'delta_raw': damaged ? 0 : length.rawValue,
      'damaged_raw': damaged ? length.rawValue : 0,
    }, id: '$kind:${returnItemId ?? itemId}');
    await _advance(scope, product);
  }

  Future<void> cancelSale(
    String merchant,
    String branch,
    String? actor,
    String saleId,
  ) async {
    final lines = await (db.select(
      db.saleItems,
    )..where((s) => s.saleId.equals(saleId))).get();
    for (final line in lines) {
      final cut =
          await (db.select(db.commercialRecords)..where(
                (r) =>
                    r.merchantId.equals(merchant) &
                    r.branchId.equals(branch) &
                    r.kind.equals(_events) &
                    r.id.equals('cut:${line.id}'),
              ))
              .getSingleOrNull();
      if (cut == null) {
        continue;
      }
      final stock = await StockQuantity.read(
        db,
        merchantId: merchant,
        branchId: branch,
        productId: line.productId,
      );
      await restorePiece(
        merchant: merchant,
        branch: branch,
        actor: actor,
        product: line.productId,
        saleId: saleId,
        itemId: line.id,
        returnItemId: null,
        length: stock.normalize(
          Quantity(line.quantityValue, scale: line.quantityScale),
          multiplier: line.baseUnitMultiplier,
        ),
      );
    }
  }
}
