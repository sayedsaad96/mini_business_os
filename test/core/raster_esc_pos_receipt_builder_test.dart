import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/documents/business_document_service.dart';
import 'package:mini_business_os/core/documents/raster_esc_pos_receipt_builder.dart';
import 'package:mini_business_os/core/money/money.dart';

void main() {
  testWidgets('renders Arabic receipt text as ESC/POS raster data', (
    tester,
  ) async {
    final snapshot = BusinessDocumentSnapshot(
      docType: 'sale',
      branchId: '1',
      businessName: 'متجر',
      documentNumber: '1',
      issuedAt: DateTime(2024),
      lines: const [
        DocumentLineItem(
          name: 'تفاح',
          unit: 'كيلو',
          quantityDisplay: '1',
          unitPrice: Money(100),
          lineTotal: Money(100),
        ),
      ],
      subtotal: const Money(100),
      discountAmount: const Money(0),
      taxAmount: const Money(0),
      totalAmount: const Money(100),
    );
    final bytes = (await tester.runAsync(
      () => const RasterEscPosReceiptBuilder().build(snapshot),
    ))!;
    expect(bytes.take(5), [0x1b, 0x40, 0x1b, 0x61, 0]);
    expect(bytes.skip(5).take(3), [0x1d, 0x76, 0x30]);
    expect(
      bytes.take(100).toList(),
      isNot(containsAllInOrder(utf8.encode('متجر'))),
    );
    expect(bytes.skip(13).take(3000), contains(isNot(0)));
    expect(bytes.sublist(bytes.length - 3), [0x1d, 0x56, 0]);
  });
}
