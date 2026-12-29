import 'dart:io';

import 'package:drift/drift.dart' show BooleanExpressionOperators, OrderingTerm;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../app/app_strings.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/database/app_database.dart';
import '../../../../core/files/export_destination.dart';
import '../../../auth/domain/models/app_capability.dart';
import '../../../auth/domain/services/staff_access_authorizer.dart';
import '../../../auth/presentation/cubit/staff_auth_cubit.dart';
import '../../../auth/presentation/dialogs/staff_switch_dialog.dart';
import '../../../backup/domain/repositories/backup_repository.dart';
import '../../../sync/domain/repositories/sync_repository.dart';
import '../../data/repositories/activation_repository_impl.dart';
import '../../data/services/commercial_client.dart';
import '../../domain/repositories/activation_repository.dart';

class SubscriptionRestrictedScreen extends StatefulWidget {
  const SubscriptionRestrictedScreen({super.key});

  @override
  State<SubscriptionRestrictedScreen> createState() =>
      _SubscriptionRestrictedScreenState();
}

class _SubscriptionRestrictedScreenState
    extends State<SubscriptionRestrictedScreen> {
  late final _merchant = getIt<ActivationRepository>().getActiveMerchant();
  bool _busy = false;
  String? _message;

  Future<void> _checkRenewal() async {
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final repository = getIt<ActivationRepository>();
      final device = await repository.getActiveDevice();
      if (device == null || device.branchId == null) {
        throw StateError('Device unavailable');
      }
      final result = await getIt<SyncRepository>().syncAll(
        merchantId: device.merchantId,
        branchId: device.branchId,
        force: true,
      );
      final authorized = await repository.isSessionAuthorized();
      repository.notifyStatusChanged();
      if (!mounted) return;
      setState(
        () => _message = authorized
            ? context.tr('تم التحقق من التجديد.', 'Renewal verified.')
            : result.isConnected
            ? context.tr(
                'لم يصبح الاشتراك متاحاً بعد. حاول مجدداً.',
                'The subscription is not available yet. Please try again.',
              )
            : context.tr(
                'تعذر الاتصال. حاول مجدداً.',
                'Could not connect. Please try again.',
              ),
      );
    } catch (_) {
      if (mounted) {
        setState(
          () => _message = context.tr(
            'تعذر التحقق. حاول مجدداً.',
            'Could not check renewal. Please try again.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _requestSubscription() async {
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final id = await getIt<CommercialClient>().requestRenewal();
      if (mounted) {
        setState(
          () =>
              _message = context.tr('تم إرسال الطلب: $id', 'Request sent: $id'),
        );
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _message = context.tr(
            'تعذر إرسال الطلب. حاول مجدداً.',
            'Could not send the request. Please try again.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _signIn() async {
    final device = await getIt<ActivationRepository>().getActiveDevice();
    if (!mounted || device == null || device.branchId == null) return;
    await showDialog<void>(
      context: context,
      builder: (_) => BlocProvider.value(
        value: getIt<StaffAuthCubit>(),
        child: StaffSwitchDialog(
          merchantId: device.merchantId,
          branchId: device.branchId,
        ),
      ),
    );
  }

  Future<void> _backup() async {
    final password = TextEditingController();
    final confirmation = TextEditingController();
    final route = DialogRoute<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          dialogContext.tr('حماية النسخة الاحتياطية', 'Protect backup'),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              key: const Key('restricted-backup-passphrase'),
              controller: password,
              obscureText: true,
              decoration: InputDecoration(
                labelText: dialogContext.tr('عبارة المرور', 'Passphrase'),
              ),
            ),
            TextField(
              key: const Key('restricted-backup-confirmation'),
              controller: confirmation,
              obscureText: true,
              decoration: InputDecoration(
                labelText: dialogContext.tr(
                  'تأكيد عبارة المرور',
                  'Confirm passphrase',
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(dialogContext.tr('إلغاء', 'Cancel')),
          ),
          FilledButton(
            key: const Key('restricted-backup-confirm'),
            onPressed: () {
              if (password.text.runes.length >= 12 &&
                  password.text.trim().isNotEmpty &&
                  password.text == confirmation.text) {
                Navigator.pop(dialogContext, password.text);
              }
            },
            child: Text(
              dialogContext.tr(
                'متابعة (12 حرفاً على الأقل)',
                'Continue (at least 12 characters)',
              ),
            ),
          ),
        ],
      ),
    );
    final passphrase = await Navigator.of(
      context,
      rootNavigator: true,
    ).push(route);
    await route.completed;
    password.dispose();
    confirmation.dispose();
    if (passphrase == null || !mounted) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final activation = getIt<ActivationRepository>();
      if (activation is! SubscriptionRestrictionRepository ||
          !await (activation as SubscriptionRestrictionRepository)
              .isSubscriptionRestricted()) {
        throw StateError('Restriction changed');
      }
      final device = await activation.getActiveDevice();
      if (device == null || device.branchId == null) {
        throw StateError('Device unavailable');
      }
      await getIt<StaffAccessAuthorizer>().requireCapability(
        AppCapability.manageBackupRestore,
        merchantId: device.merchantId,
        branchId: device.branchId,
      );
      final backup = getIt<BackupRepository>();
      final package = await backup.createBackupPackage(
        merchantId: device.merchantId,
        branchId: device.branchId,
      );
      final path = await backup.saveBackupToFile(
        package,
        passphrase: passphrase,
      );
      await getIt<StaffAccessAuthorizer>().requireCapability(
        AppCapability.manageBackupRestore,
        merchantId: device.merchantId,
        branchId: device.branchId,
      );
      if (!await (activation as SubscriptionRestrictionRepository)
          .isSubscriptionRestricted()) {
        throw StateError('Restriction changed');
      }
      final bytes = await File(path).readAsBytes();
      await const ExportDestination().deliver(
        name: 'backup.mbos',
        mimeType: 'application/octet-stream',
        bytes: bytes,
      );
      if (mounted) {
        setState(
          () => _message = context.tr(
            'تم إنشاء النسخة المشفرة.',
            'Encrypted backup created.',
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _message = context.tr(
            'تعذر إنشاء النسخة. سجّل الدخول بحساب مخوّل وحاول مجدداً.',
            'Could not create backup. Sign in with an authorized account and try again.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _viewSales() async {
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final activation = getIt<ActivationRepository>();
      if (activation is! SubscriptionRestrictionRepository ||
          !await (activation as SubscriptionRestrictionRepository)
              .isSubscriptionRestricted()) {
        throw StateError('Restriction changed');
      }
      final device = await activation.getActiveDevice();
      if (device == null || device.branchId == null) {
        throw StateError('Device unavailable');
      }
      await getIt<StaffAccessAuthorizer>().requireCapability(
        AppCapability.viewSales,
        merchantId: device.merchantId,
        branchId: device.branchId,
      );
      final db = getIt<AppDatabase>();
      const pageSize = 40;
      var page = 0;
      while (mounted) {
        final sales =
            await (db.select(db.sales)
                  ..where(
                    (row) =>
                        row.merchantId.equals(device.merchantId) &
                        row.branchId.equals(device.branchId!),
                  )
                  ..orderBy([
                    (row) => OrderingTerm.desc(row.createdAt),
                    (row) => OrderingTerm.desc(row.id),
                  ])
                  ..limit(pageSize + 1, offset: page * pageSize))
                .get();
        await getIt<StaffAccessAuthorizer>().requireCapability(
          AppCapability.viewSales,
          merchantId: device.merchantId,
          branchId: device.branchId,
        );
        if (!await (activation as SubscriptionRestrictionRepository)
            .isSubscriptionRestricted()) {
          throw StateError('Restriction changed');
        }
        if (!mounted) return;
        final route = DialogRoute<int>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: Text(dialogContext.tr('فواتير المبيعات', 'Sales invoices')),
            content: SizedBox(
              width: 500,
              child: sales.isEmpty
                  ? Text(dialogContext.tr('لا توجد فواتير.', 'No invoices.'))
                  : ListView.builder(
                      shrinkWrap: true,
                      itemCount: sales.length > pageSize
                          ? pageSize
                          : sales.length,
                      itemBuilder: (_, index) => ListTile(
                        title: Text(sales[index].invoiceNumber),
                        subtitle: Text(
                          dialogContext.tr(
                            'الإجمالي بالوحدة الصغرى: ${sales[index].totalAmount}',
                            'Total in minor units: ${sales[index].totalAmount}',
                          ),
                        ),
                      ),
                    ),
            ),
            actions: [
              if (page > 0)
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext, -1),
                  child: Text(dialogContext.tr('السابق', 'Previous')),
                ),
              if (sales.length > pageSize)
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext, 1),
                  child: Text(dialogContext.tr('التالي', 'Next')),
                ),
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: Text(dialogContext.tr('إغلاق', 'Close')),
              ),
            ],
          ),
        );
        void close() {
          if (route.isActive) route.navigator?.removeRoute(route);
        }

        final staff = getIt<StaffAuthCubit>().stream.listen((_) => close());
        activation.statusChanges.addListener(close);
        try {
          final delta = await Navigator.of(
            context,
            rootNavigator: true,
          ).push(route);
          if (delta == null) return;
          page += delta;
        } finally {
          activation.statusChanges.removeListener(close);
          await staff.cancel();
        }
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _message = context.tr(
            'سجّل الدخول بحساب مخوّل لعرض المبيعات.',
            'Sign in with an authorized account to view sales.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('الاشتراك', 'Subscription'))),
      body: Center(
        child: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.lock_clock, size: 48),
                const SizedBox(height: 16),
                Text(
                  context.tr(
                    'انتهى الاشتراك أو تم تعليقه. تواصل مع مقدم الخدمة للتجديد.',
                    'Your subscription has expired or is suspended. Contact your provider to renew.',
                  ),
                ),
                const SizedBox(height: 12),
                FutureBuilder(
                  future: _merchant,
                  builder: (context, snapshot) => Text(
                    context.tr(
                      'كود التاجر: ${snapshot.data?.merchantCode ?? '—'}',
                      'Merchant code: ${snapshot.data?.merchantCode ?? '—'}',
                    ),
                    key: const Key('restricted-merchant-code'),
                  ),
                ),
                const SizedBox(height: 20),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  alignment: WrapAlignment.center,
                  children: [
                    FilledButton(
                      key: const Key('check-renewal'),
                      onPressed: _busy ? null : _checkRenewal,
                      child: Text(
                        context.tr('تحقق من التجديد', 'Check renewal'),
                      ),
                    ),
                    OutlinedButton(
                      key: const Key('request-subscription'),
                      onPressed: _busy ? null : _requestSubscription,
                      child: Text(
                        context.tr('طلب اشتراك', 'Request subscription'),
                      ),
                    ),
                    OutlinedButton(
                      key: const Key('restricted-sign-in'),
                      onPressed: _busy ? null : _signIn,
                      child: Text(context.tr('تسجيل الدخول', 'Sign in')),
                    ),
                    OutlinedButton(
                      key: const Key('restricted-backup'),
                      onPressed: _busy ? null : _backup,
                      child: Text(
                        context.tr(
                          'إنشاء وتصدير نسخة مشفرة',
                          'Create and export encrypted backup',
                        ),
                      ),
                    ),
                    OutlinedButton(
                      key: const Key('restricted-sales'),
                      onPressed: _busy ? null : _viewSales,
                      child: Text(
                        context.tr(
                          'عرض فواتير المبيعات',
                          'View sales invoices',
                        ),
                      ),
                    ),
                  ],
                ),
                if (_message != null) ...[
                  const SizedBox(height: 16),
                  Text(_message!, key: const Key('restricted-message')),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
