import 'package:equatable/equatable.dart';

/// Represents a currency with standard precision and localization symbols.
class Currency extends Equatable {
  final String code;
  final String name;
  final String symbol;
  final String symbolArabic;
  final int decimalDigits;

  const Currency({
    required this.code,
    required this.name,
    required this.symbol,
    required this.symbolArabic,
    this.decimalDigits = 2,
  });

  /// Egyptian Pound (default currency for beachhead market)
  static const Currency egp = Currency(
    code: 'EGP',
    name: 'Egyptian Pound',
    symbol: 'EGP',
    symbolArabic: 'ج.م',
    decimalDigits: 2,
  );

  /// US Dollar
  static const Currency usd = Currency(
    code: 'USD',
    name: 'US Dollar',
    symbol: '\$',
    symbolArabic: '\$',
    decimalDigits: 2,
  );

  /// Saudi Riyal
  static const Currency sar = Currency(
    code: 'SAR',
    name: 'Saudi Riyal',
    symbol: 'SAR',
    symbolArabic: 'ر.س',
    decimalDigits: 2,
  );

  String get nameArabic {
    switch (code) {
      case 'EGP':
        return 'جنيه مصري';
      case 'USD':
        return 'دولار أمريكي';
      case 'SAR':
        return 'ريال سعودي';
      default:
        return name;
    }
  }

  String localizedName(bool isEnglish) => isEnglish ? name : nameArabic;

  String localizedSymbol(bool isEnglish) => isEnglish ? symbol : symbolArabic;

  int get scaleFactor {
    int factor = 1;
    for (int i = 0; i < decimalDigits; i++) {
      factor *= 10;
    }
    return factor;
  }

  @override
  List<Object?> get props => [code, decimalDigits];
}
