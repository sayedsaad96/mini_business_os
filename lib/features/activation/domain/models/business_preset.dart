/// Business Presets configure relevant defaults (units, credit, workflow)
/// based on what the merchant sells without modifying the generic commerce core.
enum BusinessPreset {
  garmentSupplies(
    code: 'garment_supplies',
    nameArabic: 'مستلزمات ملابس وخياطة',
    descriptionArabic: 'وحدات قياس كسرية (متر، طاقة، بكرة)، فواتير آجلة ومتابعة ديون العملاء',
    defaultUnits: ['متر', 'طاقة', 'بكرة', 'كرتونة', 'دستة'],
    isFractionalEnabled: true,
    isCreditDefault: true,
  ),
  supermarket(
    code: 'supermarket',
    nameArabic: 'سوبرماركت وبقالة',
    descriptionArabic: 'بيع سريع بالباركود، دفع نقدي افتراضي، وزن بالكيلو والقطعة',
    defaultUnits: ['قطعة', 'كرتونة', 'كجم', 'جرام', 'لتر'],
    isFractionalEnabled: true,
    isCreditDefault: false,
  ),
  clothing(
    code: 'clothing',
    nameArabic: 'ملابس وأحذية',
    descriptionArabic: 'بيع بالقطعة، استبدال ومرتجعات مرنة مع تتبع المقاسات مستقبلاً',
    defaultUnits: ['قطعة', 'علبة', 'دستة'],
    isFractionalEnabled: false,
    isCreditDefault: false,
  ),
  generalTrade(
    code: 'general_trade',
    nameArabic: 'تجارة عامة',
    descriptionArabic: 'وحدات متنوعة، أسعار مرنة، ودعم كامل للبيع النقدي والآجل',
    defaultUnits: ['قطعة', 'كرتونة', 'متر', 'كجم'],
    isFractionalEnabled: true,
    isCreditDefault: true,
  );

  final String code;
  final String nameArabic;
  final String descriptionArabic;
  final List<String> defaultUnits;
  final bool isFractionalEnabled;
  final bool isCreditDefault;

  const BusinessPreset({
    required this.code,
    required this.nameArabic,
    required this.descriptionArabic,
    required this.defaultUnits,
    required this.isFractionalEnabled,
    required this.isCreditDefault,
  });

  static BusinessPreset fromCode(String code) {
    return BusinessPreset.values.firstWhere(
      (p) => p.code == code,
      orElse: () => BusinessPreset.generalTrade,
    );
  }
}
