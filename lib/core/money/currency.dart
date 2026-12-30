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

  /// UAE Dirham
  static const Currency aed = Currency(
    code: 'AED',
    name: 'UAE Dirham',
    symbol: 'AED',
    symbolArabic: 'د.إ',
    decimalDigits: 2,
  );

  /// Kuwaiti Dinar
  static const Currency kwd = Currency(
    code: 'KWD',
    name: 'Kuwaiti Dinar',
    symbol: 'KWD',
    symbolArabic: 'د.ك',
    decimalDigits: 2,
  );

  /// Qatari Riyal
  static const Currency qar = Currency(
    code: 'QAR',
    name: 'Qatari Riyal',
    symbol: 'QAR',
    symbolArabic: 'ر.ق',
    decimalDigits: 2,
  );

  /// Bahraini Dinar
  static const Currency bhd = Currency(
    code: 'BHD',
    name: 'Bahraini Dinar',
    symbol: 'BHD',
    symbolArabic: 'د.ب',
    decimalDigits: 2,
  );

  /// Omani Rial
  static const Currency omr = Currency(
    code: 'OMR',
    name: 'Omani Rial',
    symbol: 'OMR',
    symbolArabic: 'ر.ع',
    decimalDigits: 2,
  );

  /// Jordanian Dinar
  static const Currency jod = Currency(
    code: 'JOD',
    name: 'Jordanian Dinar',
    symbol: 'JOD',
    symbolArabic: 'د.أ',
    decimalDigits: 2,
  );

  /// Euro
  static const Currency eur = Currency(
    code: 'EUR',
    name: 'Euro',
    symbol: '€',
    symbolArabic: '€',
    decimalDigits: 2,
  );

  static final RegExp _isoCodePattern = RegExp(r'^[A-Z]{3}$');

  static Currency? tryFromCode(String? code) {
    final upper = code?.trim().toUpperCase();
    if (upper == null || upper.isEmpty) return null;
    switch (upper) {
      case 'EGP':
        return egp;
      case 'USD':
        return usd;
      case 'SAR':
        return sar;
      case 'AED':
        return aed;
      case 'KWD':
        return kwd;
      case 'QAR':
        return qar;
      case 'BHD':
        return bhd;
      case 'OMR':
        return omr;
      case 'JOD':
        return jod;
      case 'EUR':
        return eur;
      default:
        if (_isoCodePattern.hasMatch(upper)) {
          return Currency(
            code: upper,
            name: upper,
            symbol: upper,
            symbolArabic: upper,
            decimalDigits: 2,
          );
        }
        return null;
    }
  }

  static Currency fromCode(String? code) => tryFromCode(code) ?? egp;

  String get nameArabic {
    switch (code) {
      case 'EGP':
        return 'جنيه مصري';
      case 'USD':
        return 'دولار أمريكي';
      case 'SAR':
        return 'ريال سعودي';
      case 'AED':
        return 'درهم إماراتي';
      case 'KWD':
        return 'دينار كويتي';
      case 'QAR':
        return 'ريال قطري';
      case 'BHD':
        return 'دينار بحريني';
      case 'OMR':
        return 'ريال عماني';
      case 'JOD':
        return 'دينار أردني';
      case 'EUR':
        return 'يورو';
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
