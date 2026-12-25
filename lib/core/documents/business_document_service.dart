import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../money/money.dart';
import '../../features/parties/domain/models/party_transaction.dart';
import '../../features/purchases/domain/models/purchase_invoice.dart';
import '../../features/purchases/domain/models/purchase_item.dart';
import '../../features/returns/domain/models/return_record.dart';
import '../../features/sales/domain/models/sale_invoice.dart';
import '../../features/sales/domain/models/sale_item.dart';
import '../../features/sales/domain/models/sale_payment.dart';

enum DocumentPaperFormat { a4, thermal80mm }

enum DocumentLanguage { arabic, english }

enum PrinterOutcomeStatus { printed, exported, printerDisconnected, error }

class PrinterOutcome {
  const PrinterOutcome({
    required this.status,
    required this.message,
    this.bytes,
  });

  final PrinterOutcomeStatus status;
  final String message;
  final Uint8List? bytes;
}

/// Abstracts thermal receipt printing so disconnected hardware is always
/// reported accurately (never faking print success).
abstract interface class ReceiptPrinterService {
  Future<PrinterOutcome> printReceipt(Uint8List escPosBytes);
}

class OfflineThermalPrinterService implements ReceiptPrinterService {
  const OfflineThermalPrinterService({this.connected = false});

  final bool connected;

  @override
  Future<PrinterOutcome> printReceipt(Uint8List escPosBytes) async {
    if (!connected) {
      return PrinterOutcome(
        status: PrinterOutcomeStatus.printerDisconnected,
        message: 'الطابعة الحرارية غير متصلة حالياً. يمكنك تصدير أو مشاركة PDF.',
        bytes: escPosBytes,
      );
    }
    return PrinterOutcome(
      status: PrinterOutcomeStatus.printed,
      message: 'تم إرسال الإيصال إلى الطابعة الحرارية',
      bytes: escPosBytes,
    );
  }
}

class DocumentLineItem {
  const DocumentLineItem({
    required this.name,
    required this.unit,
    required this.quantityDisplay,
    required this.unitPrice,
    required this.lineTotal,
    this.taxAmount,
  });

  final String name;
  final String unit;
  final String quantityDisplay;
  final Money unitPrice;
  final Money lineTotal;
  final Money? taxAmount;
}

class BusinessDocumentSnapshot {
  const BusinessDocumentSnapshot({
    required this.docType,
    required this.branchId,
    required this.businessName,
    this.branchName,
    this.taxNumber,
    required this.documentNumber,
    required this.issuedAt,
    this.partyName,
    required this.lines,
    required this.subtotal,
    required this.discountAmount,
    required this.taxAmount,
    required this.totalAmount,
    this.paidAmount,
    this.remainingAmount,
    this.paymentSummary,
    this.notes,
    this.isCancelled = false,
  });

  final String docType;
  final String branchId;
  final String businessName;
  final String? branchName;
  final String? taxNumber;
  final String documentNumber;
  final DateTime issuedAt;
  final String? partyName;
  final List<DocumentLineItem> lines;
  final Money subtotal;
  final Money discountAmount;
  final Money taxAmount;
  final Money totalAmount;
  final Money? paidAmount;
  final Money? remainingAmount;
  final String? paymentSummary;
  final String? notes;
  final bool isCancelled;

  /// Non-PII reference QR payload: contains NO phone, address, PIN, or secret.
  String get qrReference =>
      'mbos:doc:v1:$branchId:$docType:$documentNumber:${totalAmount.minorUnits}:${totalAmount.currency.code}';
}

/// Deterministic ESC/POS byte builder for 80mm thermal receipt printers.
class EscPosReceiptBuilder {
  const EscPosReceiptBuilder();

  Uint8List build(BusinessDocumentSnapshot doc) {
    final bytes = <int>[
      0x1B, 0x40, // ESC @ initialize printer
      0x1B, 0x61, 0x01, // Center align
    ];
    void writeLine(String text) {
      bytes.addAll(utf8.encode('$text\n'));
    }

    writeLine(doc.businessName);
    if (doc.branchName != null && doc.branchName!.isNotEmpty) {
      writeLine(doc.branchName!);
    }
    if (doc.taxNumber != null && doc.taxNumber!.isNotEmpty) {
      writeLine('TAX: ${doc.taxNumber!}');
    }
    writeLine('--------------------------------');
    bytes.addAll(const [0x1B, 0x61, 0x00]); // Left align
    writeLine('#${doc.documentNumber}  [${doc.docType}]');
    writeLine(DateFormat('yyyy-MM-dd HH:mm').format(doc.issuedAt));
    if (doc.partyName != null && doc.partyName!.isNotEmpty) {
      writeLine('Party: ${doc.partyName!}');
    }
    if (doc.isCancelled) {
      writeLine('*** VOIDED / CANCELLED ***');
    }
    writeLine('--------------------------------');
    for (final line in doc.lines) {
      writeLine(
        '${line.name} (${line.quantityDisplay} ${line.unit})  ${line.lineTotal.formatted}',
      );
    }
    writeLine('--------------------------------');
    writeLine('Subtotal: ${doc.subtotal.formatted}');
    if (doc.discountAmount.isPositive) {
      writeLine('Discount: -${doc.discountAmount.formatted}');
    }
    if (doc.taxAmount.isPositive) {
      writeLine('Tax: ${doc.taxAmount.formatted}');
    }
    writeLine('TOTAL: ${doc.totalAmount.formatted}');
    if (doc.paidAmount != null) {
      writeLine('Paid: ${doc.paidAmount!.formatted}');
    }
    if (doc.remainingAmount != null && doc.remainingAmount!.isPositive) {
      writeLine('Due: ${doc.remainingAmount!.formatted}');
    }
    writeLine('QR: ${doc.qrReference}');
    bytes.addAll(const [0x0A, 0x0A, 0x0A, 0x1D, 0x56, 0x00]); // Feed & cut
    return Uint8List.fromList(bytes);
  }
}

/// Builds real A4 and 80mm thermal PDF documents strictly from posted
/// snapshots (reprinting never mutates database rows or counters).
class BusinessDocumentService {
  const BusinessDocumentService();

  static Future<pw.Font> _loadFont([pw.Font? override]) async {
    if (override != null) return override;
    final data = await rootBundle.load('assets/fonts/Cairo-Regular.ttf');
    return pw.Font.ttf(data);
  }

  BusinessDocumentSnapshot saleSnapshot({
    required SaleInvoice sale,
    required List<SaleItem> items,
    required List<SalePayment> payments,
    String businessName = 'Mini Business OS',
    String? branchName,
    String? taxNumber,
  }) => BusinessDocumentSnapshot(
    docType: 'sale',
    branchId: sale.branchId,
    businessName: businessName,
    branchName: branchName,
    taxNumber: taxNumber,
    documentNumber: sale.invoiceNumber,
    issuedAt: sale.createdAt,
    partyName: sale.customerName,
    lines: [
      for (final item in items)
        DocumentLineItem(
          name: item.productName,
          unit: item.unitName,
          quantityDisplay: item.quantity.toDisplayString(),
          unitPrice: item.unitPrice,
          lineTotal: item.totalPrice,
          taxAmount: item.lineTaxAmount,
        ),
    ],
    subtotal: sale.subtotal,
    discountAmount: sale.discountAmount,
    taxAmount: sale.taxAmount,
    totalAmount: sale.totalAmount,
    paidAmount: sale.paidAmount,
    remainingAmount: sale.remainingAmount,
    paymentSummary: payments.isEmpty
        ? null
        : payments
              .map((p) => '${p.paymentMethod.arabicName}: ${p.amount.formatted}')
              .join(' | '),
    notes: sale.notes,
    isCancelled: sale.status == SaleStatus.cancelled,
  );

  BusinessDocumentSnapshot purchaseSnapshot({
    required PurchaseInvoice purchase,
    required List<PurchaseItem> items,
    String businessName = 'Mini Business OS',
    String? branchName,
    String? taxNumber,
  }) => BusinessDocumentSnapshot(
    docType: 'purchase',
    branchId: purchase.branchId,
    businessName: businessName,
    branchName: branchName,
    taxNumber: taxNumber,
    documentNumber: purchase.invoiceNumber,
    issuedAt: purchase.createdAt,
    partyName: purchase.supplierName,
    lines: [
      for (final item in items)
        DocumentLineItem(
          name: item.productName,
          unit: item.unitName,
          quantityDisplay: item.quantity.toDisplayString(),
          unitPrice: item.unitCost,
          lineTotal: item.totalCost,
          taxAmount: item.lineTaxAmount,
        ),
    ],
    subtotal: purchase.subtotal,
    discountAmount: purchase.discountAmount,
    taxAmount: purchase.taxAmount,
    totalAmount: purchase.totalAmount,
    paidAmount: purchase.paidAmount,
    remainingAmount: purchase.remainingAmount,
    notes: purchase.notes,
    isCancelled: purchase.status == PurchaseStatus.cancelled,
  );

  BusinessDocumentSnapshot returnSnapshot({
    required ReturnRecord record,
    String businessName = 'Mini Business OS',
    String? branchName,
    String? taxNumber,
  }) => BusinessDocumentSnapshot(
    docType: record.returnType.name,
    branchId: record.branchId,
    businessName: businessName,
    branchName: branchName,
    taxNumber: taxNumber,
    documentNumber: record.returnNumber,
    issuedAt: record.createdAt,
    partyName: record.partyName,
    lines: [
      for (final item in record.items)
        DocumentLineItem(
          name: item.productName,
          unit: item.unitName ?? '',
          quantityDisplay: item.quantity.toDisplayString(),
          unitPrice: item.unitPrice,
          lineTotal: item.totalAmount,
          taxAmount: item.taxAmount,
        ),
    ],
    subtotal: record.subtotal,
    discountAmount: Money.zero(currency: record.totalAmount.currency),
    taxAmount: record.taxAmount,
    totalAmount: record.totalAmount,
    notes: record.notes,
  );

  Future<Uint8List> buildPdf(
    BusinessDocumentSnapshot doc, {
    DocumentPaperFormat format = DocumentPaperFormat.a4,
    DocumentLanguage language = DocumentLanguage.arabic,
    pw.Font? fontOverride,
  }) async {
    final font = await _loadFont(fontOverride);
    final isRtl = language == DocumentLanguage.arabic;
    final pageFormat = format == DocumentPaperFormat.thermal80mm
        ? const PdfPageFormat(80 * PdfPageFormat.mm, 240 * PdfPageFormat.mm, marginAll: 6 * PdfPageFormat.mm)
        : PdfPageFormat.a4;
    final titleFontSize = format == DocumentPaperFormat.thermal80mm ? 11.0 : 16.0;
    final bodyFontSize = format == DocumentPaperFormat.thermal80mm ? 7.5 : 10.0;
    final qrSize = format == DocumentPaperFormat.thermal80mm ? 64.0 : 88.0;

    String tr(String ar, String en) => isRtl ? ar : en;

    final document = pw.Document();
    document.addPage(
      pw.MultiPage(
        pageFormat: pageFormat,
        textDirection: isRtl ? pw.TextDirection.rtl : pw.TextDirection.ltr,
        theme: pw.ThemeData.withFont(base: font),
        build: (_) => [
          pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.center,
            children: [
              pw.Text(
                doc.businessName,
                style: pw.TextStyle(fontSize: titleFontSize, fontWeight: pw.FontWeight.bold),
              ),
              if (doc.branchName != null && doc.branchName!.isNotEmpty)
                pw.Text(doc.branchName!, style: pw.TextStyle(fontSize: bodyFontSize)),
              if (doc.taxNumber != null && doc.taxNumber!.isNotEmpty)
                pw.Text(
                  '${tr('الرقم الضريبي', 'Tax No')}: ${doc.taxNumber}',
                  style: pw.TextStyle(fontSize: bodyFontSize - 1),
                ),
              if (doc.isCancelled)
                pw.Text(
                  tr('*** مستند ملغى ***', '*** VOIDED ***'),
                  style: pw.TextStyle(
                    fontSize: bodyFontSize,
                    color: PdfColors.red700,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
            ],
          ),
          pw.Divider(),
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text(
                '${tr('رقم', 'No')}: ${doc.documentNumber}',
                style: pw.TextStyle(fontSize: bodyFontSize),
              ),
              pw.Text(
                DateFormat('yyyy/MM/dd HH:mm').format(doc.issuedAt),
                style: pw.TextStyle(fontSize: bodyFontSize - 1),
              ),
            ],
          ),
          if (doc.partyName != null && doc.partyName!.isNotEmpty)
            pw.Text(
              '${tr('الطرف', 'Party')}: ${doc.partyName}',
              style: pw.TextStyle(fontSize: bodyFontSize),
            ),
          pw.SizedBox(height: 6),
          pw.Divider(),
          for (final line in doc.lines)
            pw.Padding(
              padding: const pw.EdgeInsets.symmetric(vertical: 2),
              child: pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Expanded(
                    child: pw.Text(
                      '${line.name} (${line.quantityDisplay} ${line.unit})',
                      style: pw.TextStyle(fontSize: bodyFontSize),
                    ),
                  ),
                  pw.SizedBox(width: 6),
                  pw.Text(
                    line.lineTotal.formatted,
                    style: pw.TextStyle(fontSize: bodyFontSize),
                  ),
                ],
              ),
            ),
          pw.Divider(),
          _summaryRow(tr('المجموع الفرعي', 'Subtotal'), doc.subtotal.formatted, bodyFontSize),
          if (doc.discountAmount.isPositive)
            _summaryRow(tr('الخصم', 'Discount'), '-${doc.discountAmount.formatted}', bodyFontSize),
          if (doc.taxAmount.isPositive)
            _summaryRow(tr('الضريبة', 'Tax'), doc.taxAmount.formatted, bodyFontSize),
          _summaryRow(
            tr('الإجمالي', 'Total'),
            doc.totalAmount.formatted,
            bodyFontSize + 1,
            bold: true,
          ),
          if (doc.paidAmount != null)
            _summaryRow(tr('المدفوع', 'Paid'), doc.paidAmount!.formatted, bodyFontSize),
          if (doc.remainingAmount != null && doc.remainingAmount!.isPositive)
            _summaryRow(tr('المتبقي', 'Balance Due'), doc.remainingAmount!.formatted, bodyFontSize),
          if (doc.paymentSummary != null && doc.paymentSummary!.isNotEmpty)
            pw.Padding(
              padding: const pw.EdgeInsets.only(top: 4),
              child: pw.Text(
                doc.paymentSummary!,
                style: pw.TextStyle(fontSize: bodyFontSize - 1),
              ),
            ),
          if (doc.notes != null && doc.notes!.isNotEmpty)
            pw.Padding(
              padding: const pw.EdgeInsets.only(top: 4),
              child: pw.Text(
                '${tr('ملاحظات', 'Notes')}: ${doc.notes}',
                style: pw.TextStyle(fontSize: bodyFontSize - 1),
              ),
            ),
          pw.SizedBox(height: 10),
          pw.Center(
            child: pw.BarcodeWidget(
              barcode: pw.Barcode.qrCode(),
              data: doc.qrReference,
              width: qrSize,
              height: qrSize,
            ),
          ),
          pw.SizedBox(height: 4),
          pw.Center(
            child: pw.Text(
              doc.documentNumber,
              style: pw.TextStyle(fontSize: bodyFontSize - 2),
            ),
          ),
        ],
      ),
    );
    return document.save();
  }

  Future<Uint8List> buildPartyStatementPdf({
    required String branchId,
    required String businessName,
    required String partyName,
    required String partyId,
    required Money currentBalance,
    required List<PartyTransaction> transactions,
    DocumentLanguage language = DocumentLanguage.arabic,
    pw.Font? fontOverride,
  }) {
    final snapshot = BusinessDocumentSnapshot(
      docType: 'statement',
      branchId: branchId,
      businessName: businessName,
      documentNumber: 'STMT-$partyId',
      issuedAt: DateTime.now(),
      partyName: partyName,
      lines: [
        for (final tx in transactions)
          DocumentLineItem(
            name: '${tx.transactionType.arabicName} (${DateFormat('yyyy/MM/dd').format(tx.createdAt)})',
            unit: tx.direction == TransactionDirection.debit ? 'مدين' : 'دائن',
            quantityDisplay: '',
            unitPrice: tx.amount,
            lineTotal: tx.amount,
          ),
      ],
      subtotal: currentBalance,
      discountAmount: Money.zero(currency: currentBalance.currency),
      taxAmount: Money.zero(currency: currentBalance.currency),
      totalAmount: currentBalance,
    );
    return buildPdf(
      snapshot,
      format: DocumentPaperFormat.a4,
      language: language,
      fontOverride: fontOverride,
    );
  }

  pw.Widget _summaryRow(String label, String value, double size, {bool bold = false}) =>
      pw.Padding(
        padding: const pw.EdgeInsets.symmetric(vertical: 1),
        child: pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text(
              label,
              style: pw.TextStyle(
                fontSize: size,
                fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
              ),
            ),
            pw.Text(
              value,
              style: pw.TextStyle(
                fontSize: size,
                fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
              ),
            ),
          ],
        ),
      );
}
