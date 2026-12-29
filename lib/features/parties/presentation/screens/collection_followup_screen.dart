import 'package:material_ui/material_ui.dart';

import '../../../../app/app_strings.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/files/export_destination.dart';
import '../../../../core/money/money_input.dart';
import '../../../auth/domain/models/app_capability.dart';
import '../../../commercial/domain/feature_access.dart';
import '../../../commercial/presentation/feature_gate.dart';
import '../../domain/models/party_transaction.dart';
import '../../domain/services/collection_followup.dart';
import '../collection_statement.dart';
import 'party_detail_screen.dart';

class CollectionFollowupScreen extends StatefulWidget {
  const CollectionFollowupScreen({super.key, required this.scope});
  final CommercialScope scope;
  @override
  State<CollectionFollowupScreen> createState() => _CollectionState();
}

class _CollectionState extends State<CollectionFollowupScreen> {
  late final service = CollectionFollowup(widget.scope);
  List<FollowUp> debts = [];
  Map<String, String> staff = {};
  List<Map<String, dynamic>> history = [];
  Map<String, List<CollectionPayment>> receipts = {};
  int linked = 0, onTime = 0, due = 0, filter = 0;
  bool busy = true;
  String? error;
  CollectionStatement? statement;
  String currency = '';
  String tr(String ar, String en) => context.tr(ar, en);
  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload([Future<void> Function()? change]) async {
    if (!mounted) {
      return;
    }
    setState(() {
      busy = true;
      statement = null;
      error = null;
    });
    try {
      if (change != null) {
        try {
          await change();
        } catch (_) {
          if (mounted) {
            error = tr(
              'لم يكتمل الإجراء. تحقق من الرصيد والموافقة والصلاحيات وأعد المعاينة.',
              'Action not completed. Recheck the balance, consent and access before previewing again.',
            );
          }
        }
      }
      final items = await service.load();
      final names = await service.assignees();
      final events = await service.history();
      final summary = await service.outcomes();
      final db = widget.scope.db;
      currency =
          (await (db.select(db.merchants)
                    ..where((m) => m.id.equals(widget.scope.merchantId)))
                  .getSingle())
              .currency;
      if (!mounted) {
        return;
      }
      debts = items;
      staff = names;
      history = events;
      receipts = summary.receipts;
      linked = summary.linkedMinor;
      onTime = summary.onTime;
      due = summary.promises;
    } catch (_) {
      debts = [];
      history = [];
      staff = {};
      receipts = {};
      linked = 0;
      due = 0;
      onTime = 0;
      if (mounted) {
        error = tr(
          'تعذّر تحميل المتابعات. راجع صلاحية الفرع.',
          'Cannot load follow-ups. Check branch access.',
        );
      }
    } finally {
      if (mounted) {
        setState(() => busy = false);
      }
    }
  }

  Future<void> _preview(FollowUp d) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final preview = await service.preview(d);
      if (mounted) {
        setState(() {
          statement = CollectionStatement(preview, context.isEnglish);
          busy = false;
        });
      }
    } catch (_) {
      if (!mounted) {
        return;
      }
      await _reload();
      if (mounted) {
        setState(
          () => error = tr(
            'تغيّر الرصيد أو بيانات التواصل. راجع البيانات المحدّثة.',
            'The balance or contact details changed. Review the updated data.',
          ),
        );
      }
    }
  }

  Future<void> _export(CollectionStatement snapshot) async {
    await _reload(() async {
      final bytes = await snapshot.pdf();
      if (!mounted) {
        return;
      }
      final result = await const ExportDestination().deliver(
        name: 'statement-${civil(snapshot.preview.debt.today)}.pdf',
        mimeType: 'application/pdf',
        bytes: bytes,
        beforeRelease: () async {
          if (!mounted) {
            throw StateError('Closed');
          }
          await service.authorizeShare(snapshot.preview);
          if (!mounted) {
            throw StateError('Closed');
          }
        },
      );
      if (mounted && result != ExportResult.cancelled) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              tr(
                'تم تجهيز الكشف. لا يوجد تأكيد تسليم.',
                'Statement prepared. Delivery is unconfirmed.',
              ),
            ),
          ),
        );
      }
    });
  }

  Future<void> _party(FollowUp d) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => FeatureGate(
          feature: ValueFeature.collections,
          capability: AppCapability.manageParties,
          hidden: Scaffold(appBar: AppBar()),
          builder: (_, active) => active.sessionId == widget.scope.sessionId
              ? PartyDetailScreen(
                  partyId: d.customerId,
                  partyType: PartyType.customer,
                )
              : Scaffold(appBar: AppBar()),
        ),
      ),
    );
    if (mounted) {
      await _reload();
    }
  }

  String _event(String kind) => switch (kind) {
    'promise' => tr('وعد سداد', 'Promise'),
    'contact' => tr('متابعة', 'Contact'),
    'dispute' => tr('تسجيل نزاع', 'Disputed'),
    'resolve' => tr('حل النزاع', 'Resolved'),
    'opt_in' => tr('موافقة على التواصل', 'Consent recorded'),
    'opt_out' => tr('انسحاب من التذكيرات', 'Opted out'),
    _ => tr('تجهيز الكشف', 'Statement prepared'),
  };
  Widget _history() => ExpansionTile(
    title: Text(tr('سجل المتابعات والسندات', 'History and receipts')),
    children: [
      for (final e in history)
        ListTile(
          title: Text(
            [
              _event(e['kind'] as String),
              e['invoice_number'] ?? e['invoice_id'],
              if (e['amount_minor'] != null)
                collectionAmount(e['amount_minor'] as int, currency),
            ].join(' · '),
          ),
          subtitle: Text(
            [
              staff[e['user_id']] ?? e['user_id'],
              DateTime.parse(e['at'] as String)
                  .toLocal()
                  .toString()
                  .substring(0, 16),
              if (e['note'] != null) e['note'],
              if (e['promised_for'] != null) e['promised_for'],
              if (e['next_contact'] != null)
                tr("متابعة ${e['next_contact']}", "Next ${e['next_contact']}"),
              if (e['assignee_id'] != null)
                staff[e['assignee_id']] ?? e['assignee_id'],
              for (final receipt
                  in receipts[e['id']] ?? const <CollectionPayment>[])
                tr(
                  'سند ${receipt.id} · ${collectionAmount(receipt.amountMinor, currency)}',
                  'Receipt ${receipt.id} · ${collectionAmount(receipt.amountMinor, currency)}',
                ),
            ].join('  ·  '),
          ),
        ),
    ],
  );
  @override
  Widget build(BuildContext context) {
    final snapshot = statement;
    final visible = debts
        .where(
          (d) => switch (filter) {
            1 => d.nextContact.isAfter(d.today),
            2 => d.nextContact == d.today,
            3 => d.nextContact.isBefore(d.today) || d.missedPromise,
            4 => d.disputed,
            _ => true,
          },
        )
        .toList();
    final labels = [
      tr('الكل', 'All'),
      tr('قبل الموعد', 'Upcoming'),
      tr('اليوم', 'Today'),
      tr('المتأخر', 'Overdue'),
      tr('نزاع', 'Disputed'),
    ];
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('متابعة اليوم', 'Collection follow-ups')),
        actions: [
          IconButton(
            tooltip: tr('تحديث', 'Refresh'),
            onPressed: busy ? null : _reload,
            icon: const Icon(AppIcons.refresh),
          ),
        ],
      ),
      body: busy
          ? const Center(child: CircularProgressIndicator())
          : Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 880),
                child: snapshot != null
                    ? ListView(
                        key: ValueKey(snapshot.preview.debt.key),
                        primary: false,
                        padding: const EdgeInsets.all(18),
                        children: [
                          Text(
                            snapshot.title,
                            style: theme.textTheme.headlineSmall,
                          ),
                          Text(
                            snapshot.preview.merchantName,
                            style: theme.textTheme.titleMedium,
                          ),
                          for (final (label, value) in snapshot.lines)
                            ListTile(
                              contentPadding: EdgeInsets.zero,
                              title: Text(label),
                              subtitle: Text(value),
                            ),
                          Text(snapshot.note),
                          const Divider(),
                          Text(
                            tr(
                              'تأكد من المستلم بنفسك قبل مشاركة الملف. تجهيز التذكير متاح مرة واحدة لهذا الموعد.',
                              'Check the recipient before sharing. This reminder can be prepared once for this date.',
                            ),
                          ),
                          Text(snapshot.preview.debt.phone ?? ''),
                          FilledButton(
                            onPressed: () => _export(snapshot),
                            child: Text(
                              tr('حفظ أو مشاركة PDF', 'Save or share PDF'),
                            ),
                          ),
                          TextButton(
                            onPressed: _reload,
                            child: Text(tr('إلغاء المعاينة', 'Cancel preview')),
                          ),
                        ],
                      )
                    : ListView.builder(
                        key: const ValueKey('follow-ups'),
                        padding: const EdgeInsets.all(14),
                        itemCount: visible.length + 1,
                        itemBuilder: (context, index) {
                          if (index == 0) {
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (error != null)
                                  Text(
                                    error!,
                                    style: TextStyle(
                                      color: theme.colorScheme.error,
                                    ),
                                  ),
                                Text(
                                  tr(
                                    'تحصيل مرتبط خلال 7 أيام',
                                    'Collections linked within 7 days',
                                  ),
                                  style: theme.textTheme.titleMedium,
                                ),
                                Text(
                                  collectionAmount(linked, currency),
                                  style: theme.textTheme.headlineSmall,
                                ),
                                if (due > 0)
                                  Text(
                                    tr(
                                      'وعود مستحقة سُددت في موعدها  $onTime / $due',
                                      'Due promises paid on time  $onTime / $due',
                                    ),
                                  ),
                                if (history.isNotEmpty) _history(),
                                Wrap(
                                  spacing: 6,
                                  children: [
                                    for (final (i, label) in labels.indexed)
                                      ChoiceChip(
                                        label: Text(label),
                                        selected: filter == i,
                                        onSelected: (_) =>
                                            setState(() => filter = i),
                                      ),
                                  ],
                                ),
                                if (visible.isEmpty)
                                  Padding(
                                    padding: const EdgeInsets.all(20),
                                    child: Text(
                                      tr(
                                        'لا توجد استحقاقات في هذه القائمة',
                                        'No matching obligations',
                                      ),
                                    ),
                                  ),
                              ],
                            );
                          }
                          final d = visible[index - 1];
                          return _DebtCard(
                            key: ValueKey(d.revision),
                            debt: d,
                            staff: staff,
                            service: service,
                            change: _reload,
                            preview: () => _preview(d),
                            open: () => _party(d),
                          );
                        },
                      ),
              ),
            ),
    );
  }
}

class _DebtCard extends StatefulWidget {
  const _DebtCard({
    super.key,
    required this.debt,
    required this.staff,
    required this.service,
    required this.change,
    required this.preview,
    required this.open,
  });
  final FollowUp debt;
  final Map<String, String> staff;
  final CollectionFollowup service;
  final Future<void> Function(Future<void> Function()) change;
  final VoidCallback preview, open;
  @override
  State<_DebtCard> createState() => _DebtCardState();
}

class _DebtCardState extends State<_DebtCard> {
  FollowUp get d => widget.debt;
  late DateTime promised = d.today,
      next = d.nextContact.isBefore(d.today) ? d.today : d.nextContact;
  late String assignee = widget.staff.containsKey(d.assigneeId)
      ? d.assigneeId
      : widget.service.scope.userId;
  String amount = '', note = '';
  String? validation;
  String tr(String ar, String en) => context.tr(ar, en);
  Future<void> pick(bool promise) async {
    final value = await showDatePicker(
      context: context,
      initialDate: promise ? promised : next,
      firstDate: d.today,
      lastDate: DateTime(d.today.year + 20, 12, 31),
    );
    if (value != null && mounted) {
      setState(() {
        final date = DateTime.utc(value.year, value.month, value.day);
        if (promise) {
          promised = date;
          next = date;
        } else {
          next = date;
        }
      });
    }
  }

  void save(bool promise) {
    int? minor;
    if (promise) {
      try {
        minor = parseOptionalNonNegativeMoney(amount)?.minorUnits;
      } on ArgumentError {
        minor = null;
      }
      if (minor == null || minor <= 0 || minor > d.balanceMinor) {
        setState(
          () => validation = tr(
            'أدخل مبلغًا موجبًا في حدود الرصيد.',
            'Enter a positive amount within the balance.',
          ),
        );
        return;
      }
    } else if (note.trim().isEmpty) {
      setState(
        () => validation = tr('أدخل ملخص التواصل.', 'Enter a contact note.'),
      );
      return;
    }
    widget.change(
      () => promise
          ? widget.service.promise(
              d,
              amountMinor: minor!,
              promisedFor: promised,
              nextContact: next,
              assigneeId: assignee,
            )
          : widget.service.contact(
              d,
              note: note,
              nextContact: next,
              assigneeId: assignee,
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    String money(int amount) => collectionAmount(amount, d.currency);
    return Card(
      child: ExpansionTile(
        title: Text('${d.customerName} · ${d.invoiceNumber}'),
        subtitle: Text(
          [
            tr(
              'الرصيد ${money(d.balanceMinor)}',
              'Due ${money(d.balanceMinor)}',
            ),
            if (d.promiseMinor != null)
              tr(
                'المتبقي من الوعد ${money(d.remainingMinor)}',
                'Promise left ${money(d.remainingMinor)}',
              ),
            if (d.disputed) tr('متنازع عليه', 'Disputed'),
            if (d.missedPromise) tr('وعد فائت', 'Missed promise'),
            tr(
              'المتابعة ${civil(d.nextContact)}',
              'Follow-up ${civil(d.nextContact)}',
            ),
            widget.staff[d.assigneeId] ?? d.assigneeId,
          ].join(' · '),
        ),
        childrenPadding: const EdgeInsets.all(14),
        expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            tr(
              'الاستحقاق الأصلي ${civil(d.dueDate)}',
              'Original due ${civil(d.dueDate)}',
            ),
          ),
          if (d.promisedFor != null)
            Text(
              tr(
                'موعد الوعد ${civil(d.promisedFor!)}',
                'Promised date ${civil(d.promisedFor!)}',
              ),
            ),
          if (d.suggestCreditReview)
            Text(
              tr(
                'راجع الحد الائتماني، فالوعد فات والاستحقاق متأخر ${d.overdueDays} يومًا.',
                'Consider reviewing the credit limit. Missed promise and ${d.overdueDays} days overdue.',
              ),
            ),
          if (d.needsReview)
            Text(
              tr(
                'يلزم تدقيق الرصيد قبل تسجيل الوعد أو التذكير.',
                'Reconcile this balance before promising or reminding.',
              ),
            ),
          if (d.canManage) ...[
            if (d.phone != null) Text(d.phone!),
            if (d.sharedPhone)
              Text(
                tr(
                  'رقم مشترك، التذكير متوقف.',
                  'Shared phone. Reminders blocked.',
                ),
              ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(
                tr(
                  'أكّد العميل موافقته على التذكير',
                  'Customer confirmed reminder consent',
                ),
              ),
              value: d.consented,
              onChanged: d.consented || (!d.sharedPhone && d.phone != null)
                  ? (value) =>
                        widget.change(() => widget.service.consent(d, value))
                  : null,
            ),
          ],
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(tr('الدين محل نزاع', 'Debt disputed')),
            value: d.disputed,
            onChanged: (v) => widget.change(() => widget.service.dispute(d, v)),
          ),
          if (widget.staff.isNotEmpty)
            DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: widget.staff.containsKey(assignee)
                  ? assignee
                  : null,
              decoration: InputDecoration(
                labelText: tr('مسؤول المتابعة', 'Assigned to'),
              ),
              items: [
                for (final e in widget.staff.entries)
                  DropdownMenuItem(value: e.key, child: Text(e.value)),
              ],
              onChanged: (v) => setState(() => assignee = v ?? assignee),
            ),
          if (!d.disputed && !d.needsReview) ...[
            TextField(
              onChanged: (v) => amount = v,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText: tr('قيمة الوعد', 'Promised amount'),
              ),
            ),
            TextButton(
              onPressed: () => pick(true),
              child: Text(
                tr(
                  'موعد الوعد ${civil(promised)}',
                  'Promised date ${civil(promised)}',
                ),
              ),
            ),
          ],
          TextButton(
            onPressed: () => pick(false),
            child: Text(
              tr(
                'المتابعة التالية ${civil(next)}',
                'Next contact ${civil(next)}',
              ),
            ),
          ),
          TextField(
            onChanged: (v) => note = v,
            maxLength: 300,
            decoration: InputDecoration(
              labelText: tr('ملخص التواصل', 'Contact note'),
            ),
          ),
          if (validation != null)
            Text(
              validation!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          if (d.prepared)
            Text(
              tr(
                'سبق تجهيز التذكير لهذا الموعد.',
                'Reminder already prepared for this date.',
              ),
            ),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              if (!d.disputed && !d.needsReview)
                FilledButton.tonal(
                  onPressed: () => save(true),
                  child: Text(tr('تسجيل وعد', 'Save promise')),
                ),
              TextButton(
                onPressed: () => save(false),
                child: Text(tr('سجّل المتابعة', 'Log contact')),
              ),
              if (d.canManage)
                TextButton(
                  onPressed: widget.open,
                  child: Text(
                    tr('حساب العميل وسند القبض', 'Account and receipt'),
                  ),
                ),
              if (d.canExport)
                FilledButton(
                  onPressed: d.canSend ? widget.preview : null,
                  child: Text(tr('معاينة التذكير', 'Preview reminder')),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
