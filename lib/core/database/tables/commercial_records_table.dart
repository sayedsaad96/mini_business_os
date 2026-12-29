import 'package:drift/drift.dart';

const commercialRecordKinds = {
  'missed_demands',
  'missed_sale_allocations',
  'supplier_quotes',
  'price_changes',
  'supplier_terms',
  'purchase_drafts',
  'purchase_inputs',
  'opportunity_reviews',
  'value_summaries',
  'daily_digests',
  'digest_access',
  'stock_actions',
  'stock_exclusions',
  'payment_promises',
  'collection_contacts',
  'collection_consent',
  'operation_reviews',
  'review_rules',
  'fabric_profiles',
  'fabric_rolls',
  'roll_movements',
};

/// Branch-scoped commercial documents and stock allocation details. Versioned payloads in the same
/// database transaction as their local audit and backup snapshot.
@DataClassName('CommercialRecord')
class CommercialRecords extends Table {
  TextColumn get merchantId => text()();
  TextColumn get branchId => text()();
  TextColumn get kind => text()();
  TextColumn get id => text()();
  TextColumn get payload => text()();
  TextColumn get actorId => text()();
  IntColumn get revision => integer()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {merchantId, branchId, kind, id};
}
