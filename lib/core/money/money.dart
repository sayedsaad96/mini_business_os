import 'package:equatable/equatable.dart';
import '../l10n/app_locale_state.dart';
import 'currency.dart';

/// Immutable representation of monetary value in minor units (e.g. piastres/cents).
///
/// Strictly prohibits binary floating-point calculations to avoid rounding discrepancies
/// in financial calculations, invoices, discounts, and balances.
class Money extends Equatable implements Comparable<Money> {
  final int minorUnits;
  final Currency currency;

  const Money(this.minorUnits, {this.currency = Currency.egp});

  /// Factory to construct Money from a major numerical amount (e.g. 100.50).
  /// Safe against binary floating-point conversion errors.
  factory Money.fromMajor(num amount, {Currency currency = Currency.egp}) {
    final scale = currency.scaleFactor;
    // Round to avoid floating point precision artifacts like 0.29 * 100 = 28.999999999999996
    final units = (amount * scale).round();
    return Money(units, currency: currency);
  }

  /// Zero amount in specified currency.
  factory Money.zero({Currency currency = Currency.egp}) => Money(0, currency: currency);

  /// Double representation strictly for display / charting where integer math is not required.
  double get majorUnits => minorUnits / currency.scaleFactor;

  bool get isZero => minorUnits == 0;
  bool get isPositive => minorUnits > 0;
  bool get isNegative => minorUnits < 0;

  /// Returns 0 if negative, otherwise returns this.
  Money clampAtZero() => minorUnits < 0 ? Money.zero(currency: currency) : this;

  /// Returns the absolute value of this Money.
  Money abs() => Money(minorUnits.abs(), currency: currency);

  void _assertSameCurrency(Money other) {
    if (currency.code != other.currency.code) {
      throw ArgumentError(
        'Cannot perform operations between different currencies (${currency.code} and ${other.currency.code})',
      );
    }
  }

  Money operator +(Money other) {
    _assertSameCurrency(other);
    return Money(minorUnits + other.minorUnits, currency: currency);
  }

  Money operator -(Money other) {
    _assertSameCurrency(other);
    return Money(minorUnits - other.minorUnits, currency: currency);
  }

  Money operator -() {
    return Money(-minorUnits, currency: currency);
  }

  /// Multiplies the money amount by an integer factor (e.g. item count).
  Money multiply(int factor) {
    return Money(minorUnits * factor, currency: currency);
  }

  /// Calculates percentage discount based on basis points (1% = 100 basis points).
  ///
  /// Example: 5% discount = 500 basis points.
  /// 1000.00 EGP * 500 / 10000 = 50.00 EGP.
  Money applyDiscountBasisPoints(int basisPoints) {
    if (basisPoints < 0) {
      throw ArgumentError('Basis points cannot be negative');
    }
    final discountUnits = ((minorUnits * basisPoints) / 10000).round();
    return Money(discountUnits, currency: currency);
  }

  bool operator <(Money other) {
    _assertSameCurrency(other);
    return minorUnits < other.minorUnits;
  }

  bool operator <=(Money other) {
    _assertSameCurrency(other);
    return minorUnits <= other.minorUnits;
  }

  bool operator >(Money other) {
    _assertSameCurrency(other);
    return minorUnits > other.minorUnits;
  }

  bool operator >=(Money other) {
    _assertSameCurrency(other);
    return minorUnits >= other.minorUnits;
  }

  @override
  int compareTo(Money other) {
    _assertSameCurrency(other);
    return minorUnits.compareTo(other.minorUnits);
  }

  /// Formats amount in standard English format, e.g. "1250.50" or "1250.50 EGP".
  String formatEnglish({bool includeCurrency = true}) {
    final absUnits = minorUnits.abs();
    final whole = absUnits ~/ currency.scaleFactor;
    final frac = absUnits % currency.scaleFactor;
    final fracStr = frac.toString().padLeft(currency.decimalDigits, '0');
    final sign = minorUnits < 0 ? '-' : '';
    final numStr = '$sign$whole.$fracStr';

    return includeCurrency ? '$numStr ${currency.code}' : numStr;
  }

  /// Formats amount in Arabic format, e.g. "1250.50 ج.م".
  String formatArabic({bool includeCurrency = true}) {
    final absUnits = minorUnits.abs();
    final whole = absUnits ~/ currency.scaleFactor;
    final frac = absUnits % currency.scaleFactor;
    final fracStr = frac.toString().padLeft(currency.decimalDigits, '0');
    final sign = minorUnits < 0 ? '-' : '';
    final numStr = '$sign$whole.$fracStr';

    return includeCurrency ? '$numStr ${currency.symbolArabic}' : numStr;
  }

  /// Formats amount according to [isEnglish] (`true` -> English, `false` -> Arabic).
  String formatLocalized(bool isEnglish, {bool includeCurrency = true}) =>
      isEnglish
      ? formatEnglish(includeCurrency: includeCurrency)
      : formatArabic(includeCurrency: includeCurrency);

  /// Default formatted string following the active app locale.
  String get formatted => formatLocalized(AppLocaleState.isEnglish);

  @override
  String toString() => formatEnglish();

  @override
  List<Object?> get props => [minorUnits, currency];
}
