/// Business Presets configure relevant defaults (units, credit, workflow)
/// based on what the merchant sells without modifying the generic commerce core.
enum BusinessPreset {
  garmentSupplies(
    code: 'garment_supplies',
    nameArabic: 'مستلزمات ملابس وخياطة',
    nameEnglish: 'Garment & Sewing Supplies',
    descriptionArabic:
        'وحدات قياس كسرية (متر، طاقة، بكرة)، فواتير آجلة ومتابعة ديون العملاء',
    descriptionEnglish: 'Fractional units (meter, roll, spool), credit invoices and customer debt tracking',
    defaultUnits: ['متر', 'طاقة', 'بكرة', 'كرتونة', 'دستة'],
    defaultUnitsEnglish: ['Meter', 'Roll', 'Spool', 'Carton', 'Dozen'],
    isFractionalEnabled: true,
    isCreditDefault: true,
  ),
  supermarket(
    code: 'supermarket',
    nameArabic: 'سوبرماركت وبقالة',
    nameEnglish: 'Supermarket & Grocery',
    descriptionArabic:
        'بيع سريع بالباركود، دفع نقدي افتراضي، وزن بالكيلو والقطعة',
    descriptionEnglish:
        'Fast barcode checkout, cash default, weight by kg and piece',
    defaultUnits: ['قطعة', 'كرتونة', 'كجم', 'جرام', 'لتر'],
    defaultUnitsEnglish: ['Piece', 'Carton', 'Kg', 'Gram', 'Liter'],
    isFractionalEnabled: true,
    isCreditDefault: false,
  ),
  clothing(
    code: 'clothing',
    nameArabic: 'ملابس وأحذية',
    nameEnglish: 'Clothing & Footwear',
    descriptionArabic:
        'بيع بالقطعة، استبدال ومرتجعات مرنة مع تتبع المقاسات مستقبلاً',
    descriptionEnglish: 'Per-piece selling, flexible exchanges and returns with future size tracking',
    defaultUnits: ['قطعة', 'علبة', 'دستة'],
    defaultUnitsEnglish: ['Piece', 'Box', 'Dozen'],
    isFractionalEnabled: false,
    isCreditDefault: false,
  ),
  factoryOperations(
    code: 'factory',
    nameArabic: 'المصانع والإنتاج',
    nameEnglish: 'Factories & Production',
    descriptionArabic:
        'وصفات التصنيع وأوامر التشغيل وتكلفة الإنتاج، والمخزون والمشتريات والمبيعات',
    descriptionEnglish: 'Bills of materials, work orders, production costs, inventory, purchasing and sales',
    defaultUnits: ['قطعة', 'كرتونة', 'كجم', 'طن', 'متر', 'لتر'],
    defaultUnitsEnglish: ['Piece', 'Carton', 'Kg', 'Tonne', 'Meter', 'Liter'],
    isFractionalEnabled: true,
    isCreditDefault: true,
  ),
  generalTrade(
    code: 'general_trade',
    nameArabic: 'تجارة عامة',
    nameEnglish: 'General Trade',
    descriptionArabic:
        'وحدات متنوعة، أسعار مرنة، ودعم كامل للبيع النقدي والآجل',
    descriptionEnglish:
        'Mixed units, flexible pricing, and full cash & credit sales support',
    defaultUnits: ['قطعة', 'كرتونة', 'متر', 'كجم'],
    defaultUnitsEnglish: ['Piece', 'Carton', 'Meter', 'Kg'],
    isFractionalEnabled: true,
    isCreditDefault: true,
  );

  final String code;
  final String nameArabic;
  final String nameEnglish;
  final String descriptionArabic;
  final String descriptionEnglish;
  final List<String> defaultUnits;
  final List<String> defaultUnitsEnglish;
  final bool isFractionalEnabled;
  final bool isCreditDefault;

  const BusinessPreset({
    required this.code,
    required this.nameArabic,
    required this.nameEnglish,
    required this.descriptionArabic,
    required this.descriptionEnglish,
    required this.defaultUnits,
    required this.defaultUnitsEnglish,
    required this.isFractionalEnabled,
    required this.isCreditDefault,
  });

  String localizedName(bool isEnglish) => isEnglish ? nameEnglish : nameArabic;

  String localizedDescription(bool isEnglish) =>
      isEnglish ? descriptionEnglish : descriptionArabic;

  List<String> localizedDefaultUnits(bool isEnglish) =>
      isEnglish ? defaultUnitsEnglish : defaultUnits;

  static BusinessPreset fromCode(String code) {
    return BusinessPreset.values.firstWhere(
      (p) => p.code == code,
      orElse: () => BusinessPreset.generalTrade,
    );
  }
}
