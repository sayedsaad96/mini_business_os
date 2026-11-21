import '../../../../core/database/app_database.dart';
import '../../domain/models/backup_package.dart';
import 'backup_value_serializer.dart';

List<ReturnItemEntry> readBackupReturnLines(BackupPackage package) {
  final current = package.manifest.schemaVersion >= 16;
  final data = package.data;
  final originals = data['returnItems'];
  if (current && originals == null) {
    throw StateError('Return lines are missing from backup');
  }
  final rows = [
    for (final row in originals ?? const <Map<String, dynamic>>[])
      ReturnItemEntry.fromJson(
        current ? row : {...row, 'lineTaxAmount': null},
        serializer: const BackupValueSerializer(),
      ),
  ];
  if (!current) return rows;

  final headers = {
    for (final row in data['returns'] ?? const [])
      if (row['merchantId'] == package.manifest.merchantId) row['id']: row,
  };
  final byReturn = <String, List<ReturnItemEntry>>{};
  for (final line in rows) {
    if (!headers.containsKey(line.returnId) || (line.lineTaxAmount ?? 0) < 0) {
      throw StateError('Invalid return line in backup');
    }
    (byReturn[line.returnId] ??= []).add(line);
  }
  for (final entry in byReturn.entries) {
    if (entry.value.every((line) => line.lineTaxAmount == null)) continue;
    final header = headers[entry.key]!;
    final subtotal = entry.value.fold(
      BigInt.zero,
      (sum, line) => sum + BigInt.from(line.totalAmount),
    );
    final tax = entry.value.fold(
      BigInt.zero,
      (sum, line) => sum + BigInt.from(line.lineTaxAmount ?? 0),
    );
    if (subtotal != _minorUnits(header['subtotal']) ||
        tax != _minorUnits(header['taxAmount']) ||
        subtotal + tax != _minorUnits(header['totalAmount'])) {
      throw StateError('Return line amounts do not reconcile in backup');
    }
  }
  return rows;
}

BigInt? _minorUnits(Object? value) => value is int ? BigInt.from(value) : null;
