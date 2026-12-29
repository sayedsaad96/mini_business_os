import 'dart:math' as math;

import 'package:drift/drift.dart';

import '../../../core/quantity/quantity.dart';
import '../../auth/domain/models/app_capability.dart';
import 'feature_access.dart';

/// A quantity linked to one sale line, in millionths of the base unit.
class SaleEvidence {
  const SaleEvidence(
    this.line,
    this.invoice,
    this.netMinor,
    this.netUnits,
    this.linkedUnits,
  );
  final String line, invoice;
  final int netMinor, netUnits, linkedUnits;
  int get credited => netUnits <= 0
      ? 0
      : (BigInt.from(netMinor) *
                BigInt.from(math.min(netUnits, linkedUnits)) ~/
                BigInt.from(netUnits))
            .toInt();
}

class EvidenceTotals {
  const EvidenceTotals(
    this.uniqueSalesMinor,
    this.collectionsMinor,
    this.invoiceCount,
  );
  final int uniqueSalesMinor, collectionsMinor, invoiceCount;
}

/// Bindings do not identify physical items. Take the larger proven slice,
/// never assume the two sources refer to disjoint quantities on one line.
EvidenceTotals combineEvidence(
  Iterable<SaleEvidence> sources,
  Map<String, int> receipts,
) {
  final lines = <String, SaleEvidence>{};
  for (final e in sources) {
    if (e.netUnits <= 0 || e.linkedUnits <= 0) {
      continue;
    }
    if (!lines.containsKey(e.line) || lines[e.line]!.credited < e.credited) {
      lines[e.line] = e;
    }
  }
  final invoices = lines.values.map((e) => e.invoice).toSet();
  return EvidenceTotals(
    lines.values.fold<int>(0, (n, e) => n + e.credited),
    invoices.fold<int>(0, (n, id) => n + (receipts[id] ?? 0)),
    invoices.length,
  );
}

/// Reads the sale lines for a single branch, with later returns through [now].
/// The caller supplies only evidence from its authorized features.
Future<({EvidenceTotals totals, List<String> lineIds})> readLinkedSales(
  CommercialScope scope, {
  required DateTime start,
  required DateTime end,
  required DateTime now,
  required Map<String, int> requested,
  required Map<String, int> moved,
}) async {
  final db = scope.db, merchant = scope.merchantId, branch = scope.branchId;
  if (requested.isNotEmpty) {
    await scope.require(ValueFeature.lostSales, AppCapability.viewReports);
  }
  if (moved.isNotEmpty) {
    await scope.require(
      ValueFeature.slowStock,
      AppCapability.viewProfitReports,
    );
    await scope.require(ValueFeature.slowStock, AppCapability.viewInventory);
  }
  final linkedIds = {...requested.keys, ...moved.keys};
  final evidence = <SaleEvidence>[];
  final receipts = <String, int>{};
  if (linkedIds.isNotEmpty) {
    final args = [Variable.withString(merchant), Variable.withString(branch)];
    final lines = await db
        .customSelect(
          """
          SELECT i.* FROM sale_items i JOIN sales s ON s.id=i.sale_id
          WHERE s.merchant_id=? AND s.branch_id=? AND s.status='completed'
          AND s.created_at>=? AND s.created_at<? AND s.created_at<=?
        """,
          variables: [
            ...args,
            Variable.withDateTime(start),
            Variable.withDateTime(end),
            Variable.withDateTime(now),
          ],
        )
        .get();
    final returned = <String, ({int units, int amount})>{};
    final returns = await db
        .customSelect(
          """
          SELECT i.* FROM return_items i JOIN returns r ON r.id=i.return_id
          WHERE r.merchant_id=? AND r.branch_id=? AND r.return_type='sale_return'
          AND r.created_at>=? AND r.created_at<=?
        """,
          variables: [
            ...args,
            Variable.withDateTime(start),
            Variable.withDateTime(now),
          ],
        )
        .get();
    for (final r in returns) {
      final id = r.readNullable<String>('source_invoice_item_id');
      if (id == null || !linkedIds.contains(id)) {
        continue;
      }
      final prev = returned[id];
      final units =
          Quantity(
                r.read<int>('quantity'),
                scale: r.readNullable<int>('quantity_scale') ?? 1000,
              )
              .rescaleExact(
                1000000,
                multiplier: r.read<int>('base_unit_multiplier'),
              )
              .rawValue;
      returned[id] = (
        units: (prev?.units ?? 0) + units,
        amount: (prev?.amount ?? 0) + r.read<int>('total_amount'),
      );
    }
    for (final line in lines) {
      final id = line.read<String>('id');
      if (!linkedIds.contains(id)) {
        continue;
      }
      final units =
          Quantity(
                line.read<int>('quantity_value'),
                scale: line.read<int>('quantity_scale'),
              )
              .rescaleExact(
                1000000,
                multiplier: line.read<int>('base_unit_multiplier'),
              )
              .rawValue;
      final net =
          line.readNullable<int>('line_net_amount') ??
          (line.read<int>('total_price') -
              (line.readNullable<int>('invoice_discount_share') ?? 0));
      for (final source in [requested, moved]) {
        if (source.containsKey(id)) {
          evidence.add(
            SaleEvidence(
              id,
              line.read<String>('sale_id'),
              math.max(0, net - (returned[id]?.amount ?? 0)),
              units - (returned[id]?.units ?? 0),
              source[id]!,
            ),
          );
        }
      }
    }
    // Only confirmed, dated movements. Cash is identified at invoice
    // level, never guessed from the amount owed or a product's price.
    final cash = await db
        .customSelect(
          """
          WITH ledger AS (SELECT * FROM money_account_movements
            WHERE merchant_id=? AND branch_id=? AND currency=(SELECT currency FROM merchants WHERE id=money_account_movements.merchant_id) AND effective_at>=? AND effective_at<? AND effective_at<=?)
          SELECT transaction_id invoice,signed_amount amount FROM ledger WHERE kind='sale'
          UNION ALL
          SELECT a.invoice_id,a.signed_amount FROM payment_allocations a
          WHERE a.merchant_id=? AND a.branch_id=? AND a.party_type='customer'
            AND EXISTS(SELECT 1 FROM ledger m WHERE m.transaction_id=a.payment_id AND m.currency=a.currency
              AND ((m.kind='customer_receipt' AND m.signed_amount>0)
                OR EXISTS (SELECT 1 FROM payment_cheques c WHERE c.merchant_id=m.merchant_id
                  AND c.branch_id=m.branch_id AND c.account_id=m.account_id AND c.currency=m.currency AND c.party_type='customer'
                  AND ((m.kind='cheque_clearance' AND c.clearing_payment_id=m.transaction_id AND c.cleared_at=m.effective_at AND m.signed_amount=c.amount)
                  OR (m.kind='cheque_reversal' AND c.reversal_payment_id=m.transaction_id AND c.reversed_at=m.effective_at AND m.signed_amount=-c.amount)))))
          UNION ALL
          SELECT coalesce(r.source_invoice_id,v.invoice_id),m.signed_amount FROM ledger m
          LEFT JOIN returns r ON r.id=m.transaction_id AND r.merchant_id=m.merchant_id AND r.branch_id=m.branch_id
          LEFT JOIN invoice_revisions v ON v.business_transaction_id=m.transaction_id
             AND v.merchant_id=m.merchant_id AND v.branch_id=m.branch_id AND v.invoice_kind='sale'
          WHERE m.kind='customer_refund'
        """,
          variables: [
            ...args,
            Variable.withDateTime(start),
            Variable.withDateTime(end),
            Variable.withDateTime(now),
            ...args,
          ],
        )
        .get();
    for (final row in cash) {
      final id = row.readNullable<String>('invoice');
      if (id != null) {
        receipts[id] = (receipts[id] ?? 0) + row.read<int>('amount');
      }
    }
  }
  final totals = combineEvidence(evidence, receipts);

  return (
    totals: totals,
    lineIds:
        (evidence
            .where((e) => e.netUnits > 0)
            .map((e) => e.line)
            .toSet()
            .toList()
          ..sort()),
  );
}
