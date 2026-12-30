import 'package:equatable/equatable.dart';

import '../../../../core/config/activation_mode.dart';
import '../../../../core/l10n/app_locale_state.dart';
import 'business_preset.dart';

/// Public profile used by the built-in demo. Production identities come from the server.
class ActivationPayload extends Equatable {
  final String merchantCode;
  final String businessName;
  final String branchCode;
  final String branchName;
  final BusinessPreset preset;

  const ActivationPayload._({
    required this.merchantCode,
    required this.businessName,
    required this.branchCode,
    required this.branchName,
    required this.preset,
  });

  factory ActivationPayload.parse(
    String code, {
    BusinessPreset? fallbackPreset,
  }) {
    if (!buildActivationMode.allowsDemo) {
      throw StateError(productionActivationUnavailableMessage);
    }
    final demo = _demoProfiles[code.trim().toUpperCase()];
    if (demo == null) {
      throw ArgumentError(l10n('رمز العرض غير صالح', 'Invalid demo code'));
    }
    return ActivationPayload._(
      merchantCode: demo.merchantCode,
      businessName: demo.businessName,
      branchCode: demo.branchCode,
      branchName: demo.branchName,
      preset: fallbackPreset ?? demo.preset,
    );
  }

  static String demoCodeFor(BusinessPreset preset) {
    if (!buildActivationMode.allowsDemo) {
      throw StateError(productionActivationUnavailableMessage);
    }
    return _demoProfiles.entries
        .singleWhere((e) => e.value.preset == preset)
        .key;
  }

  static BusinessPreset? demoPresetFor(String code) =>
      buildActivationMode.allowsDemo
      ? _demoProfiles[code.trim().toUpperCase()]?.preset
      : null;

  static const _demoProfiles = {
    'ACT-GARMENT-2026': ActivationPayload._(
      merchantCode: 'MER-00101',
      businessName: 'محل البركة لمستلزمات الملابس',
      branchCode: 'MER-00101-B01',
      branchName: 'الفرع الرئيسي (الأزهر)',
      preset: BusinessPreset.garmentSupplies,
    ),
    'ACT-SUPERMARKET-2026': ActivationPayload._(
      merchantCode: 'MER-00102',
      businessName: 'سوبرماركت الخير',
      branchCode: 'MER-00102-B01',
      branchName: 'فرع المعادي',
      preset: BusinessPreset.supermarket,
    ),
    'ACT-CLOTHING-2026': ActivationPayload._(
      merchantCode: 'MER-00103',
      businessName: 'بوتيك الأناقة',
      branchCode: 'MER-00103-B01',
      branchName: 'فرع وسط البلد',
      preset: BusinessPreset.clothing,
    ),
    'ACT-GENERAL-2026': ActivationPayload._(
      merchantCode: 'MER-00104',
      businessName: 'الشركة العامة للتجارة',
      branchCode: 'MER-00104-B01',
      branchName: 'الفرع الرئيسي',
      preset: BusinessPreset.generalTrade,
    ),
    'ACT-FACTORY-2026': ActivationPayload._(
      merchantCode: 'MER-00105',
      businessName: 'مصنع النور',
      branchCode: 'MER-00105-B01',
      branchName: 'مخزن المصنع',
      preset: BusinessPreset.factoryOperations,
    ),
  };

  @override
  List<Object?> get props => [
    merchantCode,
    businessName,
    branchCode,
    branchName,
    preset,
  ];
}
