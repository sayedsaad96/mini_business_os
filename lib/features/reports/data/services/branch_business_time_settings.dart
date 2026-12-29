import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/l10n/app_locale_state.dart';
import '../../../../core/posting/posting_context.dart';
import '../../../../core/posting/posting_gateway.dart';
import '../../../../core/time/business_time_zone.dart';

class BranchBusinessTimeSettings {
  BranchBusinessTimeSettings(this._db, this._gateway, this._authority);

  final AppDatabase _db;
  final PostingGateway _gateway;
  final PostingAuthority _authority;

  Future<void> save({
    required String merchantId,
    required String branchId,
    required String timeZoneId,
  }) async {
    if (!BusinessTimeZone.isKnown(timeZoneId)) {
      throw ArgumentError(
        l10n('اختر منطقة زمنية صالحة للفرع', 'Choose a valid time zone for the branch'),
      );
    }
    final request = PostingRequest(
      transactionId: 'branch-business-time/${const Uuid().v4()}',
      action: branchBusinessTimeChangeAction,
      payloadHash: sha256
          .convert(utf8.encode(jsonEncode([branchId, timeZoneId])))
          .toString(),
      merchantId: merchantId,
      branchId: branchId,
      sessionId: _authority.captureSession(),
    );
    await _gateway.post(request, (context) async {
      final branches = _db.branches;
      final update = _db.update(branches)
        ..where(
          (row) =>
              row.id.equals(context.branchId) &
              row.merchantId.equals(context.merchantId) &
              row.status.equals('active'),
        );
      final written = await update.write(
        BranchesCompanion(businessTimeZone: Value(timeZoneId)),
      );
      if (written != 1) {
        throw StateError(l10n('الفرع غير متاح', 'Branch is unavailable'));
      }
      return PostingCommit(effects: {'business_time_zone': timeZoneId});
    });
  }
}
