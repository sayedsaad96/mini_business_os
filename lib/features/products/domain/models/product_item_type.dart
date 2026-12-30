/// Classification of catalog items so factories can separate raw materials,
/// semi-finished goods, finished products, packaging, and services.
enum ProductItemType {
  rawMaterial('raw_material', 'مادة خام', 'Raw Material'),
  semiFinished('semi_finished', 'نصف مصنّع', 'Semi-Finished'),
  finishedGood('finished_good', 'منتج تام', 'Finished Good'),
  packaging('packaging', 'تعبئة وتغليف', 'Packaging'),
  service('service', 'خدمة', 'Service');

  const ProductItemType(this.dbValue, this.nameArabic, this.nameEnglish);

  final String dbValue;
  final String nameArabic;
  final String nameEnglish;

  bool get defaultSellable => this == finishedGood || this == service;

  String localizedName(bool isEnglish) => isEnglish ? nameEnglish : nameArabic;

  static ProductItemType fromDb(String? value) =>
      ProductItemType.values.firstWhere(
        (type) => type.dbValue == value,
        orElse: () => ProductItemType.finishedGood,
      );
}
