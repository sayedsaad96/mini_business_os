import '../../../../core/money/currency.dart';
import '../../../../core/money/money.dart';
import '../../../../core/quantity/quantity_input.dart';
import 'policy_limit.dart';

String _normalizeDigits(String raw) {
  return raw.trim().replaceAllMapped(RegExp(r'[٠-٩۰-۹]'), (match) {
    final code = match[0]!.codeUnitAt(0);
    return String.fromCharCode(48 + code - (code >= 0x06f0 ? 0x06f0 : 0x0660));
  }).replaceAll('٫', '.');
}

/// Parses a required percentage integer within `0..100`.
int parsePolicyPercent(String raw) {
  final normalized = _normalizeDigits(raw);
  if (normalized.isEmpty) {
    throw ArgumentError('Percentage is required');
  }
  if (!RegExp(r'^[+-]?\d+$').hasMatch(normalized)) {
    throw ArgumentError('Percentage must be a whole number');
  }
  final parsed = int.tryParse(normalized);
  if (parsed == null) {
    throw ArgumentError('Percentage exceeds the supported integer range');
  }
  if (parsed < 0 || parsed > 100) {
    throw RangeError.range(parsed, 0, 100, 'percent');
  }
  return parsed;
}

/// Returns a localized validation message for a policy percentage field, or
/// `null` when valid.
String? validatePolicyPercentField(String? raw, {required bool isEnglish}) {
  try {
    parsePolicyPercent(raw ?? '');
    return null;
  } on RangeError {
    return isEnglish
        ? 'Enter a percentage between 0 and 100'
        : 'أدخل نسبة مئوية بين 0 و 100';
  } on ArgumentError {
    return isEnglish
        ? 'Enter a valid whole number between 0 and 100'
        : 'أدخل رقماً صحيحاً بين 0 و 100';
  }
}

/// Parses a required non-negative monetary amount without floating-point math.
Money parsePolicyAmount(String raw, {Currency currency = Currency.egp}) {
  final normalized = _normalizeDigits(raw);
  if (normalized.isEmpty) {
    throw ArgumentError('Amount is required');
  }
  final quantity = parseQuantityInput(normalized, scale: currency.scaleFactor);
  if (quantity.rawValue < 0) {
    throw RangeError.value(quantity.rawValue, 'amount', 'must be non-negative');
  }
  return Money(quantity.rawValue, currency: currency);
}

/// Returns a localized validation message for a policy money field, or `null`
/// when valid.
String? validatePolicyAmountField(
  String? raw, {
  required bool isEnglish,
  Currency currency = Currency.egp,
}) {
  try {
    parsePolicyAmount(raw ?? '', currency: currency);
    return null;
  } on RangeError {
    return isEnglish
        ? 'Amount cannot be negative'
        : 'لا يمكن أن يكون المبلغ سالباً';
  } on ArgumentError {
    return isEnglish
        ? 'Enter a valid non-negative amount'
        : 'أدخل مبلغاً صحيحاً غير سالب';
  }
}

/// Validates all bounded numeric fields of a role-level [PolicyLimit].
void validatePolicyLimit(PolicyLimit policy) {
  _validatePercent(policy.maxDiscountPercent, 'maxDiscountPercent');
  _validatePercent(
    policy.emergencyManagerCapPercent,
    'emergencyManagerCapPercent',
  );
  _validateNonNegativeMinor(
    policy.maxRefundAmount.minorUnits,
    'maxRefundAmount',
  );
  _validateNonNegativeMinor(
    policy.maxExpenseAmount.minorUnits,
    'maxExpenseAmount',
  );
  _validateNonNegativeMinor(
    policy.maxShiftVariance.minorUnits,
    'maxShiftVariance',
  );
}

/// Validates optional override fields before persisting a staff override.
void validatePolicyOverride({
  int? maxDiscountPercent,
  int? maxRefundAmountCents,
  int? maxExpenseAmountCents,
  int? maxShiftVarianceCents,
  int? emergencyManagerCapPercent,
}) {
  _validatePercent(maxDiscountPercent, 'maxDiscountPercent');
  _validatePercent(emergencyManagerCapPercent, 'emergencyManagerCapPercent');
  _validateNonNegativeMinor(maxRefundAmountCents, 'maxRefundAmountCents');
  _validateNonNegativeMinor(maxExpenseAmountCents, 'maxExpenseAmountCents');
  _validateNonNegativeMinor(maxShiftVarianceCents, 'maxShiftVarianceCents');
}

void _validatePercent(int? value, String name) {
  if (value != null && (value < 0 || value > 100)) {
    throw RangeError.range(value, 0, 100, name);
  }
}

void _validateNonNegativeMinor(int? value, String name) {
  if (value != null && value < 0) {
    throw RangeError.value(value, name, 'must be non-negative');
  }
}
