import 'dart:convert';

class InvoiceRevisionSnapshot {
  static const purchaseStockIssueKey = 'purchaseStockIssueIds';
  static const _purchaseRestockKey = 'purchaseRestockMovementId';

  const InvoiceRevisionSnapshot({
    required this.invoice,
    required this.lines,
    required this.notes,
    this.purchaseStockIssueIds = const [],
    this.purchaseRestockMovementId,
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
    final issues = json[purchaseStockIssueKey];
    if (json.containsKey(purchaseStockIssueKey) &&
        (issues is! List ||
            issues.isEmpty ||
            issues.any((id) => id is! String || id.isEmpty) ||
            issues.toSet().length != issues.length)) {
      throw const FormatException('Invalid purchase stock issues');
    }
    final restock = json[_purchaseRestockKey];
    if (json.containsKey(_purchaseRestockKey) &&
        (restock is! String || restock.isEmpty || issues == null)) {
      throw const FormatException('Invalid purchase stock restock evidence');
    }
    return InvoiceRevisionSnapshot(
      invoice: json['invoice'] as Map<String, dynamic>,
      lines: (json['lines'] as List).cast<Map<String, dynamic>>(),
      notes: json['notes'] as String?,
      purchaseStockIssueIds: issues == null
          ? const []
          : List<String>.unmodifiable(issues as List),
      purchaseRestockMovementId: restock as String?,
    );
  }

  final Map<String, Object?> invoice;
  final List<Map<String, Object?>> lines;
  final String? notes;
  final List<String> purchaseStockIssueIds;
  final String? purchaseRestockMovementId;

  // A new revision includes only the movement IDs verified for that revision.
  String encode({
    required String? notes,
    List<String> purchaseStockIssueIds = const [],
    String? purchaseRestockMovementId,
  }) => jsonEncode({
    'invoice': invoice,
    'lines': lines,
    'notes': notes,
    if (purchaseStockIssueIds.isNotEmpty)
      purchaseStockIssueKey: purchaseStockIssueIds,
    _purchaseRestockKey: ?purchaseRestockMovementId,
  });
}
