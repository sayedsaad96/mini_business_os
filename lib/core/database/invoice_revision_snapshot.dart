import 'dart:convert';

class InvoiceRevisionSnapshot {
  const InvoiceRevisionSnapshot({
    required this.invoice,
    required this.lines,
    required this.notes,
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
    return InvoiceRevisionSnapshot(
      invoice: json['invoice'] as Map<String, dynamic>,
      lines: (json['lines'] as List).cast<Map<String, dynamic>>(),
      notes: json['notes'] as String?,
    );
  }

  final Map<String, Object?> invoice;
  final List<Map<String, Object?>> lines;
  final String? notes;

  String encode({required String? notes}) =>
      jsonEncode({'invoice': invoice, 'lines': lines, 'notes': notes});
}
