import '../quantity/quantity_input.dart';
import 'currency.dart';
import 'money.dart';

/// Parses an optional non-negative money input string without floating-point
/// arithmetic.
///
/// Returns `null` only when [raw] is blank after trimming. Throws
/// [ArgumentError] or [RangeError] for malformed, negative, or over-precision
/// values so callers never silently discard invalid financial input.
Money? parseOptionalNonNegativeMoney(
  String raw, {
  Currency currency = Currency.egp,
}) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return null;
  final quantity = parseQuantityInput(trimmed, scale: currency.scaleFactor);
  if (quantity.rawValue < 0) {
    throw ArgumentError.value(raw, 'amount', 'Amount cannot be negative');
  }
  return Money(quantity.rawValue, currency: currency);
}

/// Validates an optional non-negative money field and returns a localized
/// error message when invalid, or `null` when blank or valid.
String? validateOptionalNonNegativeMoney(
  String? raw, {
  required bool isEnglish,
  Currency currency = Currency.egp,
}) {
  if (raw == null || raw.trim().isEmpty) return null;
  try {
    parseOptionalNonNegativeMoney(raw, currency: currency);
    return null;
  } on ArgumentError {
    return isEnglish
        ? 'Please enter a valid non-negative amount (up to ${currency.decimalDigits} decimal places)'
        : 'يرجى إدخال مبلغ صحيح غير سالب (بحد أقصى ${currency.decimalDigits} منزلتين عشريتين)';
  }
}
