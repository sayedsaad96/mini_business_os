import 'package:equatable/equatable.dart';

import '../../../../core/l10n/app_locale_state.dart';

/// Shared filter model passed from the Reports UI down to SQL queries,
/// CSV export, and PDF export so all surfaces remain consistent.
class ReportFilter extends Equatable {
  const ReportFilter({
    this.branchId,
    this.staffId,
    this.customerId,
    this.supplierId,
    this.productId,
    this.categoryId,
    this.paymentMethod,
    this.moneyAccountId,
  });

  const ReportFilter.empty() : this();

  final String? branchId;
  final String? staffId;
  final String? customerId;
  final String? supplierId;
  final String? productId;
  final String? categoryId;
  final String? paymentMethod;
  final String? moneyAccountId;

  bool get isEmpty =>
      branchId == null &&
      staffId == null &&
      customerId == null &&
      supplierId == null &&
      productId == null &&
      categoryId == null &&
      paymentMethod == null &&
      moneyAccountId == null;

  bool get hasActiveFilters => !isEmpty;

  int get activeCount => [
    branchId,
    staffId,
    customerId,
    supplierId,
    productId,
    categoryId,
    paymentMethod,
    moneyAccountId,
  ].where((value) => value != null && value.isNotEmpty).length;

  ReportFilter copyWith({
    String? branchId,
    bool clearBranch = false,
    String? staffId,
    bool clearStaff = false,
    String? customerId,
    bool clearCustomer = false,
    String? supplierId,
    bool clearSupplier = false,
    String? productId,
    bool clearProduct = false,
    String? categoryId,
    bool clearCategory = false,
    String? paymentMethod,
    bool clearPaymentMethod = false,
    String? moneyAccountId,
    bool clearMoneyAccount = false,
  }) => ReportFilter(
    branchId: clearBranch ? null : (branchId ?? this.branchId),
    staffId: clearStaff ? null : (staffId ?? this.staffId),
    customerId: clearCustomer ? null : (customerId ?? this.customerId),
    supplierId: clearSupplier ? null : (supplierId ?? this.supplierId),
    productId: clearProduct ? null : (productId ?? this.productId),
    categoryId: clearCategory ? null : (categoryId ?? this.categoryId),
    paymentMethod: clearPaymentMethod
        ? null
        : (paymentMethod ?? this.paymentMethod),
    moneyAccountId: clearMoneyAccount
        ? null
        : (moneyAccountId ?? this.moneyAccountId),
  );

  /// Deterministic human-readable description used in UI chips and CSV/PDF headers.
  List<String> describeActiveFilters({
    Map<String, String>? labels,
    bool? isEnglish,
  }) {
    final l = labels ?? const {};
    final en = isEnglish ?? AppLocaleState.isEnglish;
    String tr(String ar, String enText) => en ? enText : ar;
    return [
      if (branchId != null)
        '${tr('الفرع', 'Branch')}: ${l['branch:$branchId'] ?? branchId}',
      if (staffId != null)
        '${tr('الموظف', 'Staff')}: ${l['staff:$staffId'] ?? staffId}',
      if (customerId != null)
        '${tr('العميل', 'Customer')}: ${l['customer:$customerId'] ?? customerId}',
      if (supplierId != null)
        '${tr('المورد', 'Supplier')}: ${l['supplier:$supplierId'] ?? supplierId}',
      if (productId != null)
        '${tr('الصنف', 'Product')}: ${l['product:$productId'] ?? productId}',
      if (categoryId != null)
        '${tr('التصنيف', 'Category')}: ${l['category:$categoryId'] ?? categoryId}',
      if (paymentMethod != null)
        '${tr('طريقة الدفع', 'Payment Method')}: ${l['paymentMethod:$paymentMethod'] ?? paymentMethod}',
      if (moneyAccountId != null)
        '${tr('الحساب', 'Account')}: ${l['account:$moneyAccountId'] ?? moneyAccountId}',
    ];
  }

  @override
  List<Object?> get props => [
    branchId,
    staffId,
    customerId,
    supplierId,
    productId,
    categoryId,
    paymentMethod,
    moneyAccountId,
  ];
}
