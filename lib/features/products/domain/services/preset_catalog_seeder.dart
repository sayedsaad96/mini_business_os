import 'package:uuid/uuid.dart';
import '../../../../core/l10n/app_locale_state.dart';
import '../../../activation/domain/models/business_preset.dart';
import '../models/category.dart';
import '../models/unit.dart';

class PresetSeedData {
  final List<Unit> units;
  final List<Category> categories;

  const PresetSeedData({required this.units, required this.categories});
}

class PresetCatalogSeeder {
  static const _uuid = Uuid();

  static PresetSeedData getSeedData({
    required BusinessPreset preset,
    required String merchantId,
  }) {
    switch (preset) {
      case BusinessPreset.garmentSupplies:
        return _garmentSuppliesData(merchantId);
      case BusinessPreset.supermarket:
        return _supermarketData(merchantId);
      case BusinessPreset.clothing:
        return _clothingData(merchantId);
      case BusinessPreset.factoryOperations:
        return _factoryData(merchantId);
      case BusinessPreset.generalTrade:
        return _generalTradeData(merchantId);
    }
  }

  static Unit _unit(
    String merchantId,
    String nameAr,
    String nameEn,
    String symbolAr,
    String symbolEn,
    int scale,
  ) => Unit(
    id: _uuid.v4(),
    merchantId: merchantId,
    name: l10n(nameAr, nameEn),
    symbol: l10n(symbolAr, symbolEn),
    scale: scale,
  );

  static Category _cat(
    String merchantId,
    String nameAr,
    String nameEn,
    String descAr,
    String descEn,
  ) => Category(
    id: _uuid.v4(),
    merchantId: merchantId,
    name: l10n(nameAr, nameEn),
    description: l10n(descAr, descEn),
  );

  static PresetSeedData _clothingData(String merchantId) {
    final units = [
      _unit(merchantId, 'قطعة', 'Piece', 'قطعة', 'pc', 1),
      _unit(merchantId, 'علبة', 'Box', 'علبة', 'box', 1),
      _unit(merchantId, 'دستة', 'Dozen', 'دستة', 'dz', 1),
      _unit(merchantId, 'كرتونة', 'Carton', 'كرتونة', 'ctn', 1),
    ];

    final categories = [
      _cat(merchantId, 'رجالي', 'Men', 'قمصان، بناطيل، بدل', 'Shirts, trousers, suits'),
      _cat(merchantId, 'حريمي', 'Women', 'فساتين، عبايات، بلوزات', 'Dresses, abayas, blouses'),
      _cat(merchantId, 'أطفال', 'Kids', 'ملابس أطفال وأولادي', 'Kids and boys apparel'),
      _cat(merchantId, 'إكسسوارات وأحذية', 'Accessories & Shoes', 'أحذية، أحزمة، إيشاربات', 'Shoes, belts, scarves'),
    ];

    return PresetSeedData(units: units, categories: categories);
  }

  static PresetSeedData _garmentSuppliesData(String merchantId) {
    final units = [
      _unit(merchantId, 'قطعة', 'Piece', 'قطعة', 'pc', 1),
      _unit(merchantId, 'متر', 'Meter', 'م', 'm', 1000),
      _unit(merchantId, 'بكرة', 'Spool', 'بكرة', 'spool', 1),
      _unit(merchantId, 'كونة', 'Cone', 'كونة', 'cone', 1),
      _unit(merchantId, 'علبة', 'Box', 'علبة', 'box', 1),
      _unit(merchantId, 'دستة', 'Dozen', 'دستة', 'dz', 1),
      _unit(merchantId, 'كرتونة', 'Carton', 'كرتونة', 'ctn', 1),
      _unit(merchantId, 'ثوب', 'Roll', 'ثوب', 'roll', 1000),
      _unit(merchantId, 'باكو', 'Pack', 'باكو', 'pk', 1),
      _unit(merchantId, 'ياردة', 'Yard', 'ياردة', 'yd', 1000),
    ];

    final categories = [
      _cat(merchantId, 'خيوط وأسلاك خياطة', 'Sewing Threads', 'خيوط بوليستر، حرير، تطريز، وسرفلة', 'Polyester, silk, embroidery and overlock threads'),
      _cat(merchantId, 'أزرار وكباسين', 'Buttons & Snaps', 'أزرار قمصان، بدل، كباسين معدن وبلاستيك', 'Shirt and suit buttons, metal and plastic snaps'),
      _cat(merchantId, 'سحابات ومفردات', 'Zippers & Sliders', 'سحابات عظم، نحاس، مسحوبة وجرارات', 'Molded, brass, invisible zippers and sliders'),
      _cat(merchantId, 'أقمشة وبطانات وفازلين', 'Fabrics & Linings', 'أقمشة، فازلين حشو، بطانات ستان وجوخ', 'Fabrics, interlining, satin and felt linings'),
      _cat(merchantId, 'كلف ودانتيل وشرائط', 'Lace & Ribbons', 'شرائط ستان، كلف تطريز، قيطان وأستك', 'Satin ribbons, lace trims, cords and elastic'),
      _cat(merchantId, 'مستلزمات وإكسسوارات خياطة', 'Sewing Accessories', 'مقصات، إبر ماكينات، طباشير، دبابيس وورق بترون', 'Scissors, machine needles, chalk, pins and pattern paper'),
    ];

    return PresetSeedData(units: units, categories: categories);
  }

  static PresetSeedData _supermarketData(String merchantId) {
    final units = [
      _unit(merchantId, 'قطعة', 'Piece', 'قطعة', 'pc', 1),
      _unit(merchantId, 'كيلو', 'Kilogram', 'كجم', 'kg', 1000),
      _unit(merchantId, 'جرام', 'Gram', 'جم', 'g', 1000),
      _unit(merchantId, 'كرتونة', 'Carton', 'كرتونة', 'ctn', 1),
      _unit(merchantId, 'علبة', 'Box', 'علبة', 'box', 1),
      _unit(merchantId, 'لتر', 'Liter', 'لتر', 'L', 1000),
      _unit(merchantId, 'كيس', 'Bag', 'كيس', 'bag', 1),
    ];

    final categories = [
      _cat(merchantId, 'معلبات ومواد غذائية', 'Pantry & Canned Goods', 'بقوليات، زيوت، سكر، أرز، تونة', 'Grains, oils, sugar, rice, tuna'),
      _cat(merchantId, 'ألبان وأجبان', 'Dairy & Cheese', 'حليب، جبن، زبادي، زبدة', 'Milk, cheese, yogurt, butter'),
      _cat(merchantId, 'مشروبات وعصائر', 'Beverages & Juices', 'مياه معدنية، عصائر، مشروبات غازية', 'Water, juices, soft drinks'),
      _cat(merchantId, 'منظفات وعناية منزلية', 'Cleaning & Home Care', 'مساحيق غسيل، صابون، مطهرات', 'Detergents, soap, disinfectants'),
      _cat(merchantId, 'بسكويت ومقرمشات وحلويات', 'Snacks & Sweets', 'شيبس، شوكولاتة، بسكويت', 'Chips, chocolate, biscuits'),
    ];

    return PresetSeedData(units: units, categories: categories);
  }

  static PresetSeedData _factoryData(String merchantId) {
    return PresetSeedData(
      units: [
        ..._generalTradeUnits(merchantId),
        _unit(merchantId, 'طن', 'Tonne', 'طن', 't', 1000),
        _unit(merchantId, 'جرام', 'Gram', 'جم', 'g', 1000),
      ],
      categories: [
        _cat(merchantId, 'مواد خام', 'Raw Materials', 'خامات المصنع', 'Factory inputs'),
        _cat(merchantId, 'تعبئة وتغليف', 'Packaging', 'مستلزمات التعبئة والتغليف', 'Packing supplies'),
        _cat(merchantId, 'منتجات تامة', 'Finished Goods', 'منتجات جاهزة للبيع', 'Products ready for sale'),
      ],
    );
  }

  static List<Unit> _generalTradeUnits(String merchantId) => [
      _unit(merchantId, 'قطعة', 'Piece', 'قطعة', 'pc', 1),
      _unit(merchantId, 'متر', 'Meter', 'م', 'm', 1000),
      _unit(merchantId, 'كيلو', 'Kilogram', 'كجم', 'kg', 1000),
      _unit(merchantId, 'لتر', 'Liter', 'لتر', 'L', 1000),
      _unit(merchantId, 'علبة', 'Box', 'علبة', 'box', 1),
      _unit(merchantId, 'طرد', 'Parcel', 'طرد', 'pkg', 1),
      _unit(merchantId, 'كرتونة', 'Carton', 'كرتونة', 'ctn', 1),
    ];

  static PresetSeedData _generalTradeData(String merchantId) {
    final units = _generalTradeUnits(merchantId);
    final categories = [
      _cat(merchantId, 'عام', 'General', 'أصناف عامة متنوعة', 'General mixed items'),
      _cat(merchantId, 'إكسسوارات ومستلزمات', 'Accessories & Supplies', 'مستلزمات عامة', 'General supplies'),
    ];

    return PresetSeedData(units: units, categories: categories);
  }
}
