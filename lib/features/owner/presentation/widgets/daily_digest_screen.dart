import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart' as share;

import '../../../../app/app_strings.dart';
import '../../../../core/di/injection.dart';
import '../../../auth/domain/models/app_capability.dart';
import '../../../auth/domain/services/staff_auth_service.dart';
import '../../../commercial/domain/feature_access.dart';
import '../../domain/models/opportunity.dart';
import '../../domain/services/daily_digest.dart';
import '../../domain/services/opportunity_service.dart';

class DailyDigestScreen extends StatefulWidget {
  const DailyDigestScreen({
    super.key,
    required this.scope,
    this.actionLabel,
    this.onOpen,
  });
  final CommercialScope scope;
  final String Function(ValueKind, bool)? actionLabel;
  final Future<void> Function(BuildContext, Opportunity)? onOpen;
  @override
  State<DailyDigestScreen> createState() => _DailyDigestScreenState();
}

class _DailyDigestScreenState extends State<DailyDigestScreen> {
  late final DailyDigestService service = DailyDigestService(widget.scope);
  DailyDigest? digest;
  List<Opportunity> decisions = [];
  List<String> get actions => [
    for (final item in decisions) widget.actionLabel!(item.kind, english),
  ];

  Future<List<Opportunity>> _decisions() async {
    if (widget.actionLabel == null) {
      return [];
    }
    try {
      return (await OpportunityService(widget.scope).load(forDigest: true))
          .take(3)
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> _checkActions() async {
    final latest = await _decisions();
    if (!listEquals(
      latest.map((i) => i.evidence).toList(),
      decisions.map((i) => i.evidence).toList(),
    )) {
      throw StateError('Actions changed');
    }
  }

  Set<String> selected = {};
  final Set<DigestField> fields = {
    DigestField.sales,
    DigestField.collections,
    DigestField.expenses,
    DigestField.cashVariance,
  };
  List<Map<String, dynamic>> saved = [];
  String currency = '';
  String? error;
  bool busy = true,
      english = false,
      profitAllowed = false,
      initializedLocale = false;
  String tr(String ar, String en) => context.tr(ar, en);

  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!initializedLocale) {
      english = context.isEnglish;
      initializedLocale = true;
    }
  }

  Future<void> _reload() async {
    if (mounted) {
      setState(() {
        busy = true;
        error = null;
      });
    }
    try {
      final result = await service.load();
      decisions = await _decisions();
      final merchant = await (widget.scope.db.select(
        widget.scope.db.merchants,
      )..where((m) => m.id.equals(widget.scope.merchantId))).getSingle();
      var profit = false;
      try {
        await widget.scope.require(
          ValueFeature.ownerDigest,
          AppCapability.viewProfitReports,
        );
        profit = true;
      } on StateError {
        /* Profit is not available to this employee. */
      }
      if (!mounted) {
        return;
      }
      final ids = result.branches.map((b) => b.id).toSet();
      setState(() {
        digest = result;
        currency = _clean(merchant.currency);
        selected = selected.isEmpty ? ids : selected.intersection(ids);
        profitAllowed = profit;
        if (!profit) {
          fields.remove(DigestField.profit);
        }
      });
      try {
        saved = await service.history();
      } catch (_) {
        saved = [];
      }
    } catch (_) {
      if (mounted) {
        digest = null;
        saved = [];
        decisions = [];
        error = tr(
          'تعذر تحميل الملخص. تحقق من الاتصال والصلاحيات.',
          'Could not load the digest. Check the connection and access.',
        );
      }
    } finally {
      if (mounted) {
        setState(() => busy = false);
      }
    }
  }

  DailyDigest get current => buildDailyDigest(
    asOf: digest!.asOf,
    offline: digest!.offline,
    branches: digest!.branches.where((b) => selected.contains(b.id)).toList(),
  );

  String label(DigestField field, bool en) => switch (field) {
    DigestField.sales => en ? 'Net sales' : 'صافي المبيعات',
    DigestField.collections => en ? 'Collections' : 'التحصيلات',
    DigestField.expenses => en ? 'Expenses' : 'المصروفات',
    DigestField.cashVariance =>
      en ? 'Closed-shift cash variance' : 'فرق الوردية المغلقة',
    DigestField.profit => en ? 'Estimated net profit' : 'صافي الربح التقديري',
  };

  String amount(int? n, String currency, bool en) {
    if (n == null) {
      return en ? 'Unavailable' : 'غير متاح';
    }
    final sign = n < 0 ? '-' : '';
    final abs = n.abs();
    return '$sign${abs ~/ 100}.${(abs % 100).toString().padLeft(2, '0')} $currency';
  }

  String _clean(String input) =>
      input.replaceAll(RegExp(r'[\r\n\t]'), ' ').trim();

  Future<String> _text(DailyDigest data, int version) async {
    final merchant = await (widget.scope.db.select(
      widget.scope.db.merchants,
    )..where((m) => m.id.equals(widget.scope.merchantId))).getSingle();
    final currency = _clean(merchant.currency);
    final buffer = StringBuffer()
      ..writeln(
        english
            ? 'Daily owner summary — version $version'
            : 'ملخص المالك اليومي — النسخة $version',
      )
      ..writeln(
        english
            ? 'Prepared ${data.asOf.toLocal()}'
            : 'تاريخ الإعداد ${data.asOf.toLocal()}',
      )
      ..writeln(
        english
            ? 'Confirmed branches ${data.confirmed.length} of ${data.branches.length}'
            : 'الفروع المؤكدة ${data.confirmed.length} من ${data.branches.length}',
      );
    for (final field in DigestField.values.where(fields.contains)) {
      buffer.writeln(
        '${label(field, english)}: ${amount(data.total(field), currency, english)}',
      );
    }
    for (final branch in data.branches) {
      final date =
          branch.businessDay?.toIso8601String().split('T').first ??
          (english ? 'unknown' : 'غير معروف');
      final update = branch.local
          ? (english ? 'local' : 'محلي')
          : (branch.sourceAt?.toLocal().toString() ??
                (english ? 'unknown' : 'غير معروف'));
      final state = branch.confirmed(data.asOf)
          ? (english ? 'confirmed' : 'مؤكد')
          : (english ? 'delayed or incomplete' : 'متأخر أو غير مكتمل');
      buffer.writeln(
        '${_clean(branch.name)} — $state — $date — ${_clean(branch.timeZone)} — $update',
      );
      if (!branch.confirmed(data.asOf) &&
          branch.sales != null &&
          fields.contains(DigestField.sales)) {
        buffer.writeln(
          '${english ? 'Last reading, excluded' : 'آخر قراءة، غير محسوبة'}: ${amount(branch.sales, currency, english)}',
        );
      }
    }
    if (actions.isNotEmpty) {
      buffer.writeln(english ? 'Actions to review' : 'إجراءات للمراجعة');
      for (final raw in actions.take(3)) {
        final action = _clean(raw);
        if (action.isNotEmpty && action.length <= 150) {
          buffer.writeln('• $action');
        }
      }
    }
    buffer.write(
      english
          ? 'Prepared for manual sharing.'
          : 'تم تجهيز الملخص للمشاركة اليدوية.',
    );
    return buffer.toString();
  }

  Future<void> _preview() async {
    if (busy || digest == null || selected.isEmpty) {
      return;
    }
    final selectedDigest = current;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await _checkActions();
      final record = await service.prepare(
        selectedDigest,
        fields: fields,
        english: english,
        actions: actions,
      );
      final text = await _text(selectedDigest, record['version'] as int);
      await service.verifyForShare(selectedDigest);
      if (!mounted) {
        return;
      }
      setState(() => busy = false);
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => _DigestSessionGuard(
          scope: widget.scope,
          child: AlertDialog(
            title: Text(tr('معاينة الملخص', 'Digest preview')),
            content: SingleChildScrollView(child: SelectableText(text)),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: Text(tr('إغلاق', 'Close')),
              ),
              FilledButton(
                onPressed: () async {
                  try {
                    await _checkActions();
                    await service.verifyForShare(selectedDigest);
                    if (!dialogContext.mounted) {
                      return;
                    }
                    if (!kIsWeb &&
                        defaultTargetPlatform == TargetPlatform.windows) {
                      await Clipboard.setData(ClipboardData(text: text));
                    } else {
                      await share.SharePlus.instance.share(
                        share.ShareParams(text: text),
                      );
                    }
                    if (dialogContext.mounted) {
                      Navigator.pop(dialogContext);
                    }
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            tr(
                              'تم تجهيز الملخص. اختر المستلم بنفسك.',
                              'Digest prepared. Choose the recipient yourself.',
                            ),
                          ),
                        ),
                      );
                    }
                  } catch (_) {
                    if (dialogContext.mounted) {
                      Navigator.pop(dialogContext);
                    }
                    if (mounted) {
                      setState(
                        () => error = tr(
                          'تغيرت البيانات أو الصلاحيات. أعد تحميل الملخص قبل المشاركة.',
                          'Data or access changed. Reload before sharing.',
                        ),
                      );
                    }
                  }
                },
                child: Text(
                  !kIsWeb && defaultTargetPlatform == TargetPlatform.windows
                      ? tr('نسخ النص', 'Copy text')
                      : tr('مشاركة يدوية', 'Share manually'),
                ),
              ),
            ],
          ),
        ),
      );
      if (mounted) {
        saved = await service.history();
      }
    } catch (_) {
      if (mounted) {
        error = tr(
          'تعذرت المعاينة. حدّث البيانات وتحقق من صلاحية التصدير.',
          'Could not preview. Refresh and check export permission.',
        );
      }
    } finally {
      if (mounted) {
        setState(() => busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = digest;
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('ملخص المالك اليومي', 'Daily owner digest')),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (busy) const LinearProgressIndicator(),
          if (error != null)
            Text(
              error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          if (data != null) ...[
            if (selected.isNotEmpty)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        tr(
                          'الفروع المؤكدة ${current.confirmed.length} من ${selected.length}',
                          'Confirmed branches ${current.confirmed.length} of ${selected.length}',
                        ),
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      for (final f in DigestField.values.where(fields.contains))
                        Text(
                          '${label(f, context.isEnglish)}  ·  ${amount(current.total(f), currency, context.isEnglish)}',
                        ),
                    ],
                  ),
                ),
              ),
            if (data.offline)
              Text(
                tr(
                  'عرض محفوظ دون اتصال. المشاركة متوقفة لحين التحقق من الفروع.',
                  'Saved offline view. Sharing resumes after branch access is checked.',
                ),
              ),
            Text(
              tr(
                'اختر الفروع والبنود، ثم راجع النص قبل المشاركة.',
                'Choose branches and fields, then review the text before sharing.',
              ),
            ),
            for (final b in data.branches)
              CheckboxListTile(
                title: Text(b.name),
                subtitle: Text(
                  b.confirmed(data.asOf)
                      ? "${tr('مؤكد', 'Confirmed')} · ${(b.sourceAt ?? data.asOf).toLocal().toString().substring(0, 16)}"
                      : tr(
                          'متأخر أو غير مكتمل • آخر تحديث ${b.sourceAt?.toLocal() ?? '—'}${b.sales == null ? '' : ' • آخر قراءة غير محسوبة ${amount(b.sales, currency, false)}'}',
                          'Delayed or incomplete • Last update ${b.sourceAt?.toLocal() ?? '—'}${b.sales == null ? '' : ' • Last reading excluded ${amount(b.sales, currency, true)}'}',
                        ),
                ),
                value: selected.contains(b.id),
                onChanged: busy
                    ? null
                    : (v) => setState(() {
                        if (v == true) {
                          selected.add(b.id);
                        } else {
                          selected.remove(b.id);
                        }
                      }),
              ),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final f in DigestField.values.where(
                  (f) => f != DigestField.profit || profitAllowed,
                ))
                  FilterChip(
                    label: Text(label(f, context.isEnglish)),
                    selected: fields.contains(f),
                    onSelected: busy
                        ? null
                        : (v) => setState(() {
                            if (v) {
                              fields.add(f);
                            } else {
                              fields.remove(f);
                            }
                          }),
                  ),
              ],
            ),
            SwitchListTile(
              title: Text(
                tr('نص المشاركة بالإنجليزية', 'English sharing text'),
              ),
              value: english,
              onChanged: busy ? null : (v) => setState(() => english = v),
            ),
            if (actions.isNotEmpty) ...[
              Text(
                tr('أهم الإجراءات للمراجعة', 'Top actions to review'),
                style: Theme.of(context).textTheme.titleMedium,
              ),
              for (final item in decisions)
                ListTile(
                  title: Text(
                    widget.actionLabel!(item.kind, context.isEnglish),
                  ),
                  onTap: busy
                      ? null
                      : () async {
                          await widget.onOpen?.call(context, item);
                          if (mounted) {
                            await _reload();
                          }
                        },
                ),
            ],
            FilledButton(
              onPressed:
                  busy || data.offline || selected.isEmpty || fields.isEmpty
                  ? null
                  : _preview,
              child: Text(tr('تجهيز ومعاينة', 'Prepare and preview')),
            ),
            if (saved.isNotEmpty)
              ExpansionTile(
                title: Text(tr('النسخ المحفوظة', 'Saved versions')),
                children: [
                  for (final row in saved.reversed)
                    ExpansionTile(
                      title: Text(
                        tr(
                          'نسخة ${row['version']}',
                          'Version ${row['version']}',
                        ),
                      ),
                      subtitle: Text(
                        '${row['created_at']} · ${(row['branches'] as List).map((b) => b['branch_name']).join('، ')}',
                      ),
                      children: [
                        for (final raw in row['branches'] as List) ...[
                          Text(
                            '${raw['branch_name']} · ${raw['business_day'] ?? '—'} · ${raw['source_at'] ?? tr('محلي', 'Local')} · ${DigestBranch.fromJson(Map<String, dynamic>.from(raw as Map)).confirmed(DateTime.parse(row['created_at'] as String)) ? tr('مؤكد وقت الحفظ', 'Confirmed when saved') : tr('متأخر وقت الحفظ', 'Delayed when saved')}',
                          ),
                          for (final field in DigestField.values.where(
                            (f) =>
                                (row['fields'] as List).contains(f.name) &&
                                (f != DigestField.profit || profitAllowed),
                          ))
                            Text(
                              '${label(field, context.isEnglish)} · ${amount(DigestBranch.fromJson(Map<String, dynamic>.from(raw)).value(field), currency, context.isEnglish)}',
                            ),
                        ],
                      ],
                    ),
                ],
              ),
          ],
          OutlinedButton(
            onPressed: busy ? null : _reload,
            child: Text(tr('تحديث البيانات', 'Refresh data')),
          ),
        ],
      ),
    );
  }
}

class _DigestSessionGuard extends StatefulWidget {
  const _DigestSessionGuard({required this.scope, required this.child});
  final CommercialScope scope;
  final Widget child;
  @override
  State<_DigestSessionGuard> createState() => _DigestSessionGuardState();
}

class _DigestSessionGuardState extends State<_DigestSessionGuard> {
  final subscriptions = <StreamSubscription<dynamic>>[];
  @override
  void initState() {
    super.initState();
    if (widget.scope.sessionId != null &&
        getIt.isRegistered<StaffAuthService>()) {
      final auth = getIt<StaffAuthService>();
      subscriptions.add(auth.activeUserStream.listen((_) => _changed()));
      subscriptions.add(auth.lockStatusStream.listen((_) => _changed()));
    }
  }

  void _changed() {
    if (!mounted) {
      return;
    }
    final registered = getIt.isRegistered<StaffAuthService>();
    final auth = registered ? getIt<StaffAuthService>() : null;
    if (auth == null ||
        auth.isLocked ||
        auth.activeSession?.id != widget.scope.sessionId) {
      final route = ModalRoute.of(context);
      if (route != null && route.isActive) {
        route.navigator?.removeRoute(route);
      }
    }
  }

  @override
  void dispose() {
    for (final subscription in subscriptions) {
      subscription.cancel();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.scope.sessionId != null &&
        (!getIt.isRegistered<StaffAuthService>() ||
            getIt<StaffAuthService>().activeSession?.id !=
                widget.scope.sessionId ||
            getIt<StaffAuthService>().isLocked)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _changed();
        }
      });
      return const SizedBox.shrink();
    }
    return widget.child;
  }
}
