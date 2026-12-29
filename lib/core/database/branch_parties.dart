import 'package:drift/drift.dart';

import '../l10n/app_locale_state.dart';
import 'app_database.dart';

/// Validates the branch that owns a party before an operational write.
class BranchParties {
  BranchParties(this._db);

  final AppDatabase _db;

  Future<void> requireBranch(String merchantId, String branchId) async {
    final branch =
        await (_db.select(_db.branches)..where(
              (row) =>
                  row.id.equals(branchId) &
                  row.merchantId.equals(merchantId) &
                  row.status.equals('active'),
            ))
            .getSingleOrNull();
    if (branch == null) {
      throw StateError(
        l10n(
          'الفرع غير متاح لهذا النشاط',
          'This branch is not available for the business',
        ),
      );
    }
  }

  Future<CustomerEntry> customer(
    String merchantId,
    String branchId,
    String customerId, {
    bool activeOnly = true,
  }) async {
    await requireBranch(merchantId, branchId);
    final query = _db.select(_db.customers)
      ..where(
        (row) =>
            row.id.equals(customerId) &
            row.merchantId.equals(merchantId) &
            row.branchId.equals(branchId),
      );
    if (activeOnly) query.where((row) => row.isActive.equals(true));
    final customer = await query.getSingleOrNull();
    if (customer == null || customer.id == 'cust-general-cash') {
      throw StateError(
        l10n(
          'العميل غير متاح للتعامل في هذا الفرع',
          'This customer is not available in this branch',
        ),
      );
    }
    return customer;
  }

  Future<SupplierEntry> supplier(
    String merchantId,
    String branchId,
    String supplierId, {
    bool activeOnly = true,
  }) async {
    await requireBranch(merchantId, branchId);
    final query = _db.select(_db.suppliers)
      ..where(
        (row) =>
            row.id.equals(supplierId) &
            row.merchantId.equals(merchantId) &
            row.branchId.equals(branchId),
      );
    if (activeOnly) query.where((row) => row.isActive.equals(true));
    final supplier = await query.getSingleOrNull();
    if (supplier == null) {
      throw StateError(
        l10n(
          'المورد غير متاح للتعامل في هذا الفرع',
          'This supplier is not available in this branch',
        ),
      );
    }
    return supplier;
  }
}
