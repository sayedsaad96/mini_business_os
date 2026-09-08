import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/features/activation/domain/models/activation_payload.dart';
import 'package:mini_business_os/features/activation/domain/models/business_preset.dart';

void main() {
  group('ActivationPayload & BusinessPreset Domain Models', () {
    test('BusinessPreset defines correct properties and localized names', () {
      expect(BusinessPreset.garmentSupplies.nameArabic, 'مستلزمات ملابس وخياطة');
      expect(BusinessPreset.garmentSupplies.isCreditDefault, isTrue);
      expect(BusinessPreset.garmentSupplies.defaultUnits, contains('متر'));

      expect(BusinessPreset.supermarket.nameArabic, 'سوبرماركت وبقالة');
      expect(BusinessPreset.supermarket.isCreditDefault, isFalse);

      expect(BusinessPreset.fromCode('garment_supplies'), BusinessPreset.garmentSupplies);
      expect(BusinessPreset.fromCode('supermarket'), BusinessPreset.supermarket);
      expect(BusinessPreset.fromCode('clothing'), BusinessPreset.clothing);
      expect(BusinessPreset.fromCode('general_trade'), BusinessPreset.generalTrade);
    });

    test('parses garment supplies demo activation code', () {
      final payload = ActivationPayload.parse('ACT-GARMENT-2026');
      expect(payload.merchantCode, 'MER-00101');
      expect(payload.businessName, 'محل البركة لمستلزمات الملابس');
      expect(payload.branchCode, 'MER-00101-B01');
      expect(payload.branchName, 'الفرع الرئيسي (الأزهر)');
      expect(payload.preset, BusinessPreset.garmentSupplies);
      expect(payload.isExpired, isFalse);
    });

    test('parses supermarket demo activation code', () {
      final payload = ActivationPayload.parse('ACT-SUPERMARKET-2026');
      expect(payload.merchantCode, 'MER-00102');
      expect(payload.businessName, 'سوبرماركت الخير');
      expect(payload.branchCode, 'MER-00102-B01');
      expect(payload.preset, BusinessPreset.supermarket);
      expect(payload.isExpired, isFalse);
    });

    test('parses general code with override preset', () {
      final payload = ActivationPayload.parse('ACT-CUSTOM-12345', fallbackPreset: BusinessPreset.clothing);
      expect(payload.preset, BusinessPreset.clothing);
      expect(payload.isExpired, isFalse);
    });

    test('throws on empty or invalid short code', () {
      expect(() => ActivationPayload.parse(''), throwsArgumentError);
      expect(() => ActivationPayload.parse('123'), throwsArgumentError);
    });
  });
}
