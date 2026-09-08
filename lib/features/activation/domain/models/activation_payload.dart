import 'package:equatable/equatable.dart';
import 'business_preset.dart';

/// Parsed payload extracted from a one-time activation token.
class ActivationPayload extends Equatable {
  final String rawCode;
  final String merchantCode;
  final String businessName;
  final String branchCode;
  final String branchName;
  final BusinessPreset preset;
  final DateTime expiresAt;

  const ActivationPayload({
    required this.rawCode,
    required this.merchantCode,
    required this.businessName,
    required this.branchCode,
    required this.branchName,
    required this.preset,
    required this.expiresAt,
  });

  bool get isExpired => DateTime.now().isAfter(expiresAt);

  /// Parses activation code or throws [ArgumentError] if format is invalid.
  factory ActivationPayload.parse(String code, {BusinessPreset? fallbackPreset}) {
    final clean = code.trim().toUpperCase();
    if (clean.length < 5) {
      throw ArgumentError('Activation code is invalid or too short');
    }

    // Handle predefined demo codes for offline testing
    if (clean == 'ACT-GARMENT-2026') {
      return ActivationPayload(
        rawCode: clean,
        merchantCode: 'MER-00101',
        businessName: 'محل البركة لمستلزمات الملابس',
        branchCode: 'MER-00101-B01',
        branchName: 'الفرع الرئيسي (الأزهر)',
        preset: fallbackPreset ?? BusinessPreset.garmentSupplies,
        expiresAt: DateTime.now().add(const Duration(days: 365)),
      );
    } else if (clean == 'ACT-SUPERMARKET-2026') {
      return ActivationPayload(
        rawCode: clean,
        merchantCode: 'MER-00102',
        businessName: 'سوبرماركت الخير',
        branchCode: 'MER-00102-B01',
        branchName: 'فرع المعادي',
        preset: fallbackPreset ?? BusinessPreset.supermarket,
        expiresAt: DateTime.now().add(const Duration(days: 365)),
      );
    } else if (clean == 'ACT-CLOTHING-2026') {
      return ActivationPayload(
        rawCode: clean,
        merchantCode: 'MER-00103',
        businessName: 'بوتيك الأناقة',
        branchCode: 'MER-00103-B01',
        branchName: 'فرع وسط البلد',
        preset: fallbackPreset ?? BusinessPreset.clothing,
        expiresAt: DateTime.now().add(const Duration(days: 365)),
      );
    } else if (clean == 'ACT-GENERAL-2026') {
      return ActivationPayload(
        rawCode: clean,
        merchantCode: 'MER-00104',
        businessName: 'الشركة العامة للتجارة',
        branchCode: 'MER-00104-B01',
        branchName: 'الفرع الرئيسي',
        preset: fallbackPreset ?? BusinessPreset.generalTrade,
        expiresAt: DateTime.now().add(const Duration(days: 365)),
      );
    }

    // Generic parsed activation token
    final preset = fallbackPreset ?? BusinessPreset.generalTrade;
    final sanitized = clean.replaceAll('-', '');
    final codeHash = sanitized.length >= 5 ? sanitized.substring(0, 5) : sanitized;
    return ActivationPayload(
      rawCode: clean,
      merchantCode: 'MER-$codeHash',
      businessName: 'نشاط تجاري مرخص ($codeHash)',
      branchCode: 'MER-$codeHash-B01',
      branchName: 'الفرع التشغيلي الأول',
      preset: preset,
      expiresAt: DateTime.now().add(const Duration(minutes: 10)),
    );
  }

  @override
  List<Object?> get props => [rawCode, merchantCode, branchCode, preset];
}
