import 'package:drift/drift.dart';

import '../l10n/app_locale_state.dart';
import '../posting/posting_context.dart';
import 'app_database.dart';

class PostingAccounts {
  const PostingAccounts(this._db);

  final AppDatabase _db;

  Future<String?> requireOpenDrawerShift(
    PostingContext posting,
    Iterable<String> accountIds,
  ) async {
    final ids = accountIds.toSet();
    if (ids.isEmpty) return null;
    final accounts =
        await (_db.select(_db.moneyAccounts)..where(
              (row) =>
                  row.id.isIn(ids) &
                  row.merchantId.equals(posting.merchantId) &
                  row.branchId.equals(posting.branchId) &
                  row.isActive.equals(true),
            ))
            .get();
    if (accounts.length != ids.length) {
      throw StateError(
        l10n(
          'أحد حسابات العملية غير متاح في هذا الفرع',
          'One of the transaction accounts is unavailable in this branch',
        ),
      );
    }
    if (!accounts.any((account) => account.type == 'cash')) return null;

    final shifts =
        await (_db.select(_db.cashShifts)..where(
              (row) =>
                  row.merchantId.equals(posting.merchantId) &
                  row.branchId.equals(posting.branchId) &
                  row.status.isIn(['open', 'close_pending_approval']),
            ))
            .get();
    final open = shifts.singleOrNull;
    if (open == null ||
        open.status != 'open' ||
        open.userId != posting.actorId ||
        open.deviceId != posting.deviceId) {
      throw StateError(
        l10n(
          'يلزم وجود وردية نقدية مفتوحة للموظف على هذا الجهاز',
          'An open cash shift for this staff member is required on this device',
        ),
      );
    }
    return open.id;
  }
}
