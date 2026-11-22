import 'dart:convert';

class InvoiceRevisionSnapshot {
  static const purchaseStockIssueKey = 'purchaseStockIssueIds';
  static const purchasePoolMovementKey = 'purchasePoolMovementIds';
  static const _purchaseRestockKey = 'purchaseRestockMovementId';

  const InvoiceRevisionSnapshot({
    required this.invoice,
    required this.lines,
    required this.notes,
    this.purchaseStockIssueIds = const [],
    this.purchaseRestockMovementId,
    this.purchasePoolMovementIds = const [],
  });

  factory InvoiceRevisionSnapshot.decode(String value) {
    final json = jsonDecode(value);
    if (json is! Map<String, dynamic> ||
        json['invoice'] is! Map<String, dynamic> ||
        json['lines'] is! List ||
        !json.containsKey('notes') ||
        (json['notes'] != null && json['notes'] is! String)) {
      throw const FormatException('Invalid invoice revision snapshot');
    }
    final issues = _movementIds(json, purchaseStockIssueKey);
    final pool = _movementIds(json, purchasePoolMovementKey);
    final restock = json[_purchaseRestockKey];
    if (json.containsKey(_purchaseRestockKey) &&
        (restock is! String ||
            restock.isEmpty ||
            issues.isEmpty ||
            pool.isNotEmpty)) {
      throw const FormatException('Invalid purchase stock restock evidence');
    }
    return InvoiceRevisionSnapshot(
      invoice: json['invoice'] as Map<String, dynamic>,
      lines: (json['lines'] as List).cast<Map<String, dynamic>>(),
      notes: json['notes'] as String?,
      purchaseStockIssueIds: issues,
      purchaseRestockMovementId: restock as String?,
      purchasePoolMovementIds: pool,
    );
  }

  final Map<String, Object?> invoice;
  final List<Map<String, Object?>> lines;
  final String? notes;
  final List<String> purchaseStockIssueIds;
  final String? purchaseRestockMovementId;
  final List<String> purchasePoolMovementIds;

  static List<String> _movementIds(Map<String, dynamic> json, String key) {
    if (!json.containsKey(key)) return const [];
    final ids = json[key];
    if (ids is! List ||
        ids.isEmpty ||
        ids.any((id) => id is! String || id.isEmpty) ||
        ids.toSet().length != ids.length) {
      throw const FormatException('Invalid purchase stock movements');
    }
    return List<String>.unmodifiable(ids);
  }

  // A new revision includes only the movement IDs verified for that revision.
  String encode({
    required String? notes,
    List<String> purchaseStockIssueIds = const [],
    String? purchaseRestockMovementId,
    List<String> purchasePoolMovementIds = const [],
  }) => jsonEncode({
    'invoice': invoice,
    'lines': lines,
    'notes': notes,
    if (purchaseStockIssueIds.isNotEmpty)
      purchaseStockIssueKey: purchaseStockIssueIds,
    _purchaseRestockKey: ?purchaseRestockMovementId,
    if (purchasePoolMovementIds.isNotEmpty)
      purchasePoolMovementKey: purchasePoolMovementIds,
  });
}
