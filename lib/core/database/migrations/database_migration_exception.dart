/// Opening was stopped to protect a database that needs manual recovery.
class DatabaseMigrationException implements Exception {
  const DatabaseMigrationException(this.message, {this.backupPath});

  final String message;
  final String? backupPath;

  @override
  String toString() =>
      'Database migration failed: $message'
      '${backupPath == null ? '' : ' Backup: $backupPath'}';
}
