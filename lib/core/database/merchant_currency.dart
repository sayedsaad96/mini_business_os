import '../money/currency.dart';
import 'app_database.dart';

/// Resolves the active business [Currency] for [merchantId], falling back to
/// [Currency.egp] when [merchantId] is omitted or not found.
Future<Currency> resolveMerchantCurrency(
  AppDatabase db,
  String? merchantId,
) async {
  if (merchantId == null || merchantId.isEmpty) {
    return Currency.egp;
  }
  final row = await (db.select(
    db.merchants,
  )..where((m) => m.id.equals(merchantId))).getSingleOrNull();
  return Currency.fromCode(row?.currency);
}

/// Resolves [Currency] values for a batch of merchant IDs in a single query.
Future<Map<String, Currency>> resolveMerchantCurrencies(
  AppDatabase db,
  Iterable<String> merchantIds,
) async {
  final ids = merchantIds.where((id) => id.isNotEmpty).toSet();
  if (ids.isEmpty) {
    return const {};
  }
  final rows = await (db.select(
    db.merchants,
  )..where((m) => m.id.isIn(ids))).get();
  return {
    for (final row in rows) row.id: Currency.fromCode(row.currency),
  };
}
