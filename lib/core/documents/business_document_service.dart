import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../l10n/app_locale_state.dart';
import '../money/money.dart';
import 'document_text.dart';
import '../../features/manufacturing/domain/models/work_order.dart';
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
    return PrinterOutcome(
      status: PrinterOutcomeStatus.printerDisconnected,
      message: l10n(
        'الطابعة الحرارية غير متصلة حالياً. يمكنك تصدير أو مشاركة PDF.',
        'Thermal printer is disconnected. You can export or share a PDF instead.',
      ),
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
    writeLine(formatLocalizedDateTime24(doc.issuedAt, dateSeparator: '-'));
    if (doc.partyName != null && doc.partyName!.isNotEmpty) {
      writeLine('Party: ${doc.partyName!}');
    }
    if (doc.isCancelled) {
      writeLine('*** VOIDED / CANCELLED ***');
    }
    writeLine('--------------------------------');
    for (final line in doc.lines) {
      writeLine(
        '${line.name} (${line.quantityDisplay} ${line.unit})  ${line.lineTotal.formatEnglish()}',
      );
    }
    writeLine('--------------------------------');
    writeLine('Subtotal: ${doc.subtotal.formatEnglish()}');
    if (doc.discountAmount.isPositive) {
      writeLine('Discount: -${doc.discountAmount.formatEnglish()}');
    }
    if (doc.taxAmount.isPositive) {
      writeLine('Tax: ${doc.taxAmount.formatEnglish()}');
    }
    writeLine('TOTAL: ${doc.totalAmount.formatEnglish()}');
    if (doc.paidAmount != null) {
      writeLine('Paid: ${doc.paidAmount!.formatEnglish()}');
    }
    if (doc.remainingAmount != null && doc.remainingAmount!.isPositive) {
      writeLine('Due: ${doc.remainingAmount!.formatEnglish()}');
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

  /// The bundled Cairo faces. Bold text is drawn with the real bold face:
  /// a single regular face leaves bold Arabic to the engine's default font,
  /// which has no Arabic glyphs.
  static Future<({pw.Font regular, pw.Font bold})> _loadFonts(
    pw.Font? override,
  ) async {
    if (override != null) return (regular: override, bold: override);
    final regular = await rootBundle.load('assets/fonts/Cairo-Regular.ttf');
    final bold = await rootBundle.load('assets/fonts/Cairo-Bold.ttf');
    return (regular: pw.Font.ttf(regular), bold: pw.Font.ttf(bold));
  }

  BusinessDocumentSnapshot saleSnapshot({
    required SaleInvoice sale,
    required List<SaleItem> items,
    required List<SalePayment> payments,
    String businessName = 'Mini Business OS',
    String? branchName,
    String? taxNumber,
    DocumentLanguage? language,
  }) {
    final isEn =
        (language ??
            (AppLocaleState.isEnglish
                ? DocumentLanguage.english
                : DocumentLanguage.arabic)) ==
        DocumentLanguage.english;
    return BusinessDocumentSnapshot(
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
                .map(
                  (p) =>
                      '${p.paymentMethod.localizedName(isEn)}: ${p.amount.formatLocalized(isEn)}',
                )
                .join(' | '),
      notes: sale.notes,
      isCancelled: sale.status == SaleStatus.cancelled,
    );
  }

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
    DocumentLanguage? language,
    pw.Font? fontOverride,
  }) async {
    final fonts = await _loadFonts(fontOverride);
    final effectiveLanguage =
        language ??
        (AppLocaleState.isEnglish
            ? DocumentLanguage.english
            : DocumentLanguage.arabic);
    final isRtl = effectiveLanguage == DocumentLanguage.arabic;
    final isEn = !isRtl;
    final pageFormat = format == DocumentPaperFormat.thermal80mm
        ? const PdfPageFormat(
            80 * PdfPageFormat.mm,
            240 * PdfPageFormat.mm,
            marginAll: 6 * PdfPageFormat.mm,
          )
        : PdfPageFormat.a4;
    final titleFontSize = format == DocumentPaperFormat.thermal80mm
        ? 11.0
        : 16.0;
    final bodyFontSize = format == DocumentPaperFormat.thermal80mm ? 7.5 : 10.0;
    final qrSize = format == DocumentPaperFormat.thermal80mm ? 64.0 : 88.0;

    String tr(String ar, String en) => isRtl ? ar : en;
    String fmt(Money money) => money.formatLocalized(isEn);
    pw.Widget txt(String text, pw.TextStyle style) =>
        documentText(text, style: style, rtlDocument: isRtl);
    pw.Widget summary(
      String label,
      String value,
      double size, {
      bool bold = false,
    }) => _summaryRow(label, value, size, rtlDocument: isRtl, bold: bold);

    final document = pw.Document();
    document.addPage(
      pw.MultiPage(
        pageFormat: pageFormat,
        textDirection: isRtl ? pw.TextDirection.rtl : pw.TextDirection.ltr,
        theme: pw.ThemeData.withFont(
          base: fonts.regular,
          bold: fonts.bold,
          italic: fonts.regular,
          boldItalic: fonts.bold,
        ),
        build: (_) => [
          pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.center,
            children: [
              txt(
                doc.businessName,
                pw.TextStyle(
                  fontSize: titleFontSize,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
              if (doc.branchName != null && doc.branchName!.isNotEmpty)
                txt(doc.branchName!, pw.TextStyle(fontSize: bodyFontSize)),
              if (doc.taxNumber != null && doc.taxNumber!.isNotEmpty)
                txt(
                  '${tr('الرقم الضريبي', 'Tax No')}: ${doc.taxNumber}',
                  pw.TextStyle(fontSize: bodyFontSize - 1),
                ),
              if (doc.isCancelled)
                txt(
                  tr('*** مستند ملغى ***', '*** VOIDED ***'),
                  pw.TextStyle(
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
              txt(
                '${tr('رقم', 'No')}: ${doc.documentNumber}',
                pw.TextStyle(fontSize: bodyFontSize),
              ),
              txt(
                formatLocalizedDateTime24(doc.issuedAt),
                pw.TextStyle(fontSize: bodyFontSize - 1),
              ),
            ],
          ),
          if (doc.partyName != null && doc.partyName!.isNotEmpty)
            txt(
              '${tr('الطرف', 'Party')}: ${doc.partyName}',
              pw.TextStyle(fontSize: bodyFontSize),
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
                    child: txt(
                      '${line.name} (${line.quantityDisplay} ${line.unit})',
                      pw.TextStyle(fontSize: bodyFontSize),
                    ),
                  ),
                  pw.SizedBox(width: 6),
                  txt(
                    fmt(line.lineTotal),
                    pw.TextStyle(fontSize: bodyFontSize),
                  ),
                ],
              ),
            ),
          pw.Divider(),
          summary(
            tr('المجموع الفرعي', 'Subtotal'),
            fmt(doc.subtotal),
            bodyFontSize,
          ),
          if (doc.discountAmount.isPositive)
            summary(
              tr('الخصم', 'Discount'),
              '-${fmt(doc.discountAmount)}',
              bodyFontSize,
            ),
          if (doc.taxAmount.isPositive)
            summary(tr('الضريبة', 'Tax'), fmt(doc.taxAmount), bodyFontSize),
          summary(
            tr('الإجمالي', 'Total'),
            fmt(doc.totalAmount),
            bodyFontSize + 1,
            bold: true,
          ),
          if (doc.paidAmount != null)
            summary(tr('المدفوع', 'Paid'), fmt(doc.paidAmount!), bodyFontSize),
          if (doc.remainingAmount != null && doc.remainingAmount!.isPositive)
            summary(
              tr('المتبقي', 'Balance Due'),
              fmt(doc.remainingAmount!),
              bodyFontSize,
            ),
          if (doc.paymentSummary != null && doc.paymentSummary!.isNotEmpty)
            pw.Padding(
              padding: const pw.EdgeInsets.only(top: 4),
              child: txt(
                doc.paymentSummary!,
                pw.TextStyle(fontSize: bodyFontSize - 1),
              ),
            ),
          if (doc.notes != null && doc.notes!.isNotEmpty)
            pw.Padding(
              padding: const pw.EdgeInsets.only(top: 4),
              child: txt(
                '${tr('ملاحظات', 'Notes')}: ${doc.notes}',
                pw.TextStyle(fontSize: bodyFontSize - 1),
              ),
            ),
          pw.SizedBox(height: 10),
          pw.Center(
            child: pw.BarcodeWidget(
              barcode: pw.Barcode.qrCode(),
              data: doc.qrReference,
              width: qrSize,
              height: qrSize,
              // A QR code has no caption; asking for one embeds the engine's
              // non-Unicode fallback font next to the Cairo faces.
              drawText: false,
            ),
          ),
          pw.SizedBox(height: 4),
          pw.Center(
            child: txt(
              doc.documentNumber,
              pw.TextStyle(fontSize: bodyFontSize - 2),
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
    DocumentLanguage? language,
    pw.Font? fontOverride,
  }) {
    final effectiveLanguage =
        language ??
        (AppLocaleState.isEnglish
            ? DocumentLanguage.english
            : DocumentLanguage.arabic);
    final isEn = effectiveLanguage == DocumentLanguage.english;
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
            name:
                '${tx.transactionType.localizedName(isEn)} (${formatLocalizedDate(tx.createdAt)})',
            unit: tx.direction == TransactionDirection.debit
                ? (isEn ? 'Debit' : 'مدين')
                : (isEn ? 'Credit' : 'دائن'),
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
      language: effectiveLanguage,
      fontOverride: fontOverride,
    );
  }

  Future<Uint8List> buildWorkOrderJobCardPdf({
    required WorkOrder order,
    required String businessName,
    String? branchName,
    DocumentLanguage? language,
    pw.Font? fontOverride,
  }) {
    final effectiveLanguage =
        language ??
        (AppLocaleState.isEnglish
            ? DocumentLanguage.english
            : DocumentLanguage.arabic);
    final isEn = effectiveLanguage == DocumentLanguage.english;
    final zero = Money.zero(currency: order.totalCost.currency);

    final metaParts = <String>[
      '${isEn ? 'Planned' : 'المخطط'}: ${order.plannedQuantity.toDisplayString()} ${order.outputUnitSymbol ?? ''}',
      if (order.producedQuantity.isPositive)
        '${isEn ? 'Produced' : 'المنتج'}: ${order.producedQuantity.toDisplayString()} ${order.outputUnitSymbol ?? ''}',
      if (order.scrapQuantity.isPositive)
        '${isEn ? 'Scrap' : 'الهالك'}: ${order.scrapQuantity.toDisplayString()} ${order.outputUnitSymbol ?? ''}',
      if (order.batchCode != null && order.batchCode!.isNotEmpty)
        '${isEn ? 'Batch' : 'تشغيلة'}: ${order.batchCode}',
      if (order.expiryDate != null)
        '${isEn ? 'Expiry' : 'الصلاحية'}: ${formatLocalizedDate(order.expiryDate!)}',
      if (order.sourceWarehouseName != null || order.targetWarehouseName != null)
        '${order.sourceWarehouseName ?? '-'} -> ${order.targetWarehouseName ?? '-'}',
      if (order.notes != null && order.notes!.isNotEmpty) order.notes!,
    ];

    final summary =
        '${isEn ? 'Materials' : 'الخامات'}: ${order.materialCost.formatted} | '
        '${isEn ? 'Overhead' : 'التكاليف الصناعية'}: ${order.overheadCost.formatted} | '
        '${isEn ? 'Unit Cost' : 'تكلفة الوحدة'}: ${order.unitCost.formatted}';

    final snapshot = BusinessDocumentSnapshot(
      docType: 'work_order',
      branchId: order.branchId,
      businessName: businessName,
      branchName: branchName,
      documentNumber: order.orderNumber,
      issuedAt: order.createdAt,
      partyName:
          '${order.outputProductName ?? order.outputProductId} • ${order.status.localizedName(isEn)}',
      lines: [
        for (final m in order.materials)
          DocumentLineItem(
            name: m.materialProductName ?? m.materialProductId,
            unit: m.unitSymbol ?? '',
            quantityDisplay:
                '${m.plannedQuantity.toDisplayString()} / ${m.netIssuedQuantity.toDisplayString()}',
            unitPrice: m.unitCostSnapshot,
            lineTotal: m.totalCost,
          ),
        for (final c in order.costs)
          DocumentLineItem(
            name: '${c.costType.localizedName(isEn)}: ${c.description}',
            unit: '',
            quantityDisplay: '1',
            unitPrice: c.amount,
            lineTotal: c.amount,
          ),
      ],
      subtotal: order.totalCost,
      discountAmount: zero,
      taxAmount: zero,
      totalAmount: order.totalCost,
      paymentSummary: summary,
      notes: metaParts.join(' • '),
      isCancelled: order.isCancelled,
    );
    return buildPdf(
      snapshot,
      format: DocumentPaperFormat.a4,
      language: effectiveLanguage,
      fontOverride: fontOverride,
    );
  }

  pw.Widget _summaryRow(
    String label,
    String value,
    double size, {
    required bool rtlDocument,
    bool bold = false,
  }) {
    final style = pw.TextStyle(
      fontSize: size,
      fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
    );
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 1),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          documentText(label, style: style, rtlDocument: rtlDocument),
          documentText(value, style: style, rtlDocument: rtlDocument),
        ],
      ),
    );
  }
}
