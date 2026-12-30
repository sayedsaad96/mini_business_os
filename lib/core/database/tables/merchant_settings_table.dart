import 'package:drift/drift.dart';

@DataClassName('MerchantSettingRow')
class MerchantSettings extends Table {
  TextColumn get merchantId => text()();
  TextColumn get logoPath => text().nullable()();
  TextColumn get ownerName => text().nullable()();
  TextColumn get phone => text().nullable()();
  TextColumn get address => text().nullable()();
  TextColumn get taxNumber => text().nullable()();
  BoolColumn get taxesEnabled => boolean().withDefault(const Constant(false))();
  IntColumn get defaultTaxRateBasisPoints =>
      integer().withDefault(const Constant(1400))();
  BoolColumn get pricesIncludeTax =>
      boolean().withDefault(const Constant(false))();
  BoolColumn get defaultProductTaxable =>
      boolean().withDefault(const Constant(true))();
  BoolColumn get allowNegativeStock =>
      boolean().withDefault(const Constant(false))();
  BoolColumn get manufacturingEnabled =>
      boolean().withDefault(const Constant(false))();
  BoolColumn get multiWarehouseEnabled =>
      boolean().withDefault(const Constant(false))();
  IntColumn get defaultCreditLimit => integer().nullable()();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {merchantId};
}
