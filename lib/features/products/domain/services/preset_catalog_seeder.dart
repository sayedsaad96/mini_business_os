import 'package:uuid/uuid.dart';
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
      case BusinessPreset.generalTrade:
        return _generalTradeData(merchantId);
    }
  }

  static PresetSeedData _clothingData(String merchantId) {
    final units = [
      Unit(id: _uuid.v4(), merchantId: merchantId, name: 'قطعة', symbol: 'قطعة', scale: 1),
      Unit(id: _uuid.v4(), merchantId: merchantId, name: 'علبة', symbol: 'علبة', scale: 1),
      Unit(id: _uuid.v4(), merchantId: merchantId, name: 'دستة', symbol: 'دستة', scale: 1),
      Unit(id: _uuid.v4(), merchantId: merchantId, name: 'كرتونة', symbol: 'كرتونة', scale: 1),
    ];

    final categories = [
      Category(id: _uuid.v4(), merchantId: merchantId, name: 'رجالي', description: 'قمصان، بناطيل، بدل'),
      Category(id: _uuid.v4(), merchantId: merchantId, name: 'حريمي', description: 'فساتين، عبايات، بلوزات'),
      Category(id: _uuid.v4(), merchantId: merchantId, name: 'أطفال', description: 'ملابس أطفال وأولادي'),
      Category(id: _uuid.v4(), merchantId: merchantId, name: 'إكسسوارات وأحذية', description: 'أحذية، أحزمة، إيشاربات'),
    ];

    return PresetSeedData(units: units, categories: categories);
  }

  static PresetSeedData _garmentSuppliesData(String merchantId) {
    final units = [
      Unit(id: _uuid.v4(), merchantId: merchantId, name: 'قطعة', symbol: 'قطعة', scale: 1),
      Unit(id: _uuid.v4(), merchantId: merchantId, name: 'متر', symbol: 'م', scale: 1000),
      Unit(id: _uuid.v4(), merchantId: merchantId, name: 'بكرة', symbol: 'بكرة', scale: 1),
      Unit(id: _uuid.v4(), merchantId: merchantId, name: 'كونة', symbol: 'كونة', scale: 1),
      Unit(id: _uuid.v4(), merchantId: merchantId, name: 'علبة', symbol: 'علبة', scale: 1),
      Unit(id: _uuid.v4(), merchantId: merchantId, name: 'دستة', symbol: 'دستة', scale: 1),
      Unit(id: _uuid.v4(), merchantId: merchantId, name: 'كرتونة', symbol: 'كرتونة', scale: 1),
      Unit(id: _uuid.v4(), merchantId: merchantId, name: 'ثوب', symbol: 'ثوب', scale: 1000),
      Unit(id: _uuid.v4(), merchantId: merchantId, name: 'باكو', symbol: 'باكو', scale: 1),
      Unit(id: _uuid.v4(), merchantId: merchantId, name: 'ياردة', symbol: 'ياردة', scale: 1000),
    ];

    final categories = [
      Category(id: _uuid.v4(), merchantId: merchantId, name: 'خيوط وأسلاك خياطة', description: 'خيوط بوليستر، حرير، تطريز، وسرفلة'),
      Category(id: _uuid.v4(), merchantId: merchantId, name: 'أزرار وكباسين', description: 'أزرار قمصان، بدل، كباسين معدن وبلاستيك'),
      Category(id: _uuid.v4(), merchantId: merchantId, name: 'سحابات ومفردات', description: 'سحابات عظم، نحاس، مسحوبة وجرارات'),
      Category(id: _uuid.v4(), merchantId: merchantId, name: 'أقمشة وبطانات وفازلين', description: 'أقمشة، فازلين حشو، بطانات ستان وجوخ'),
      Category(id: _uuid.v4(), merchantId: merchantId, name: 'كلف ودانتيل وشرائط', description: 'شرائط ستان، كلف تطريز، قيطان وأستك'),
      Category(id: _uuid.v4(), merchantId: merchantId, name: 'مستلزمات وإكسسوارات خياطة', description: 'مقصات، إبر ماكينات، طباشير، دبابيس وورق بترون'),
    ];

    return PresetSeedData(units: units, categories: categories);
  }

  static PresetSeedData _supermarketData(String merchantId) {
    final units = [
      Unit(id: _uuid.v4(), merchantId: merchantId, name: 'قطعة', symbol: 'قطعة', scale: 1),
      Unit(id: _uuid.v4(), merchantId: merchantId, name: 'كيلو', symbol: 'كجم', scale: 1000),
      Unit(id: _uuid.v4(), merchantId: merchantId, name: 'كرتونة', symbol: 'كرتونة', scale: 1),
      Unit(id: _uuid.v4(), merchantId: merchantId, name: 'علبة', symbol: 'علبة', scale: 1),
      Unit(id: _uuid.v4(), merchantId: merchantId, name: 'لتر', symbol: 'لتر', scale: 1000),
      Unit(id: _uuid.v4(), merchantId: merchantId, name: 'كيس', symbol: 'كيس', scale: 1),
    ];

    final categories = [
      Category(id: _uuid.v4(), merchantId: merchantId, name: 'معلبات ومواد غذائية', description: 'بقوليات، زيوت، سكر، أرز، تونة'),
      Category(id: _uuid.v4(), merchantId: merchantId, name: 'ألبان وأجبان', description: 'حليب، جبن، زبادي، زبدة'),
      Category(id: _uuid.v4(), merchantId: merchantId, name: 'مشروبات وعصائر', description: 'مياه معدنية، عصائر، مشروبات غازية'),
      Category(id: _uuid.v4(), merchantId: merchantId, name: 'منظفات وعناية منزلية', description: 'مساحيق غسيل، صابون، مطهرات'),
      Category(id: _uuid.v4(), merchantId: merchantId, name: 'بسكويت ومقرمشات وحلويات', description: 'شيبس، شوكولاتة، بسكويت'),
    ];

    return PresetSeedData(units: units, categories: categories);
  }

  static PresetSeedData _generalTradeData(String merchantId) {
    final units = [
      Unit(id: _uuid.v4(), merchantId: merchantId, name: 'قطعة', symbol: 'قطعة', scale: 1),
      Unit(id: _uuid.v4(), merchantId: merchantId, name: 'علبة', symbol: 'علبة', scale: 1),
      Unit(id: _uuid.v4(), merchantId: merchantId, name: 'طرد', symbol: 'طرد', scale: 1),
      Unit(id: _uuid.v4(), merchantId: merchantId, name: 'كرتونة', symbol: 'كرتونة', scale: 1),
    ];

    final categories = [
      Category(id: _uuid.v4(), merchantId: merchantId, name: 'عام', description: 'أصناف عامة متنوعة'),
      Category(id: _uuid.v4(), merchantId: merchantId, name: 'إكسسوارات ومستلزمات', description: 'مستلزمات عامة'),
    ];

    return PresetSeedData(units: units, categories: categories);
  }
}
