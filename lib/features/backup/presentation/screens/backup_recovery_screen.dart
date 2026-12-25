import 'dart:convert';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart' hide TextDirection;

import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/app_tone.dart';
import '../../../../core/design/design_tokens.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/files/export_destination.dart';
import '../../../../core/motion/motion.dart';
import '../../../../core/ui/app_card.dart';
import '../../../../core/ui/app_snack_bar.dart';
import '../../../../core/ui/state_views.dart';
import '../../../activation/domain/repositories/activation_repository.dart';
import '../../../sync/domain/repositories/sync_repository.dart';
import '../../data/services/backup_file_codec.dart';
import '../../domain/repositories/backup_repository.dart';
import '../../domain/models/backup_manifest.dart';
import '../../domain/models/backup_validation_result.dart';
import '../cubit/backup_cubit.dart';
import '../cubit/backup_state.dart';
import '../dialogs/backup_inspect_dialog.dart';
import '../dialogs/restore_confirm_dialog.dart';

class BackupRecoveryScreen extends StatelessWidget {
  const BackupRecoveryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (_) => getIt<BackupCubit>(),
      child: const _BackupRecoveryView(),
    );
  }
}

class _BackupRecoveryView extends StatefulWidget {
  const _BackupRecoveryView();

  @override
  State<_BackupRecoveryView> createState() => _BackupRecoveryViewState();
}

class _BackupRecoveryViewState extends State<_BackupRecoveryView> {
  String? _merchantId;
  String? _branchId;
  final DateFormat _dateFormatter = DateFormat('yyyy/MM/dd - hh:mm a');

  @override
  void initState() {
    super.initState();
    _initMerchantContext();
  }

  Future<void> _initMerchantContext() async {
    try {
      final actRepo = getIt<ActivationRepository>();
      final merchant = await actRepo.getActiveMerchant();
      final branch = await actRepo.getActiveBranch();

      if (mounted) {
        setState(() {
          _merchantId = merchant?.id ?? 'm-default';
          _branchId = branch?.id;
        });

        context.read<BackupCubit>().loadBackupsHistory(_merchantId!);
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _merchantId = 'm-default';
        });
        context.read<BackupCubit>().loadBackupsHistory('m-default');
      }
    }
  }

  Future<String?> _askPassphrase({required bool create, String? title}) async {
    final password = TextEditingController();
    final confirmation = TextEditingController();
    final formKey = GlobalKey<FormState>();
    final route = DialogRoute<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          title ??
              (create
                  ? 'حماية النسخة الاحتياطية'
                  : 'عبارة مرور النسخة الاحتياطية'),
        ),
        scrollable: true,
        content: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                key: const Key('backup_passphrase'),
                controller: password,
                obscureText: true,
                enableSuggestions: false,
                autocorrect: false,
                decoration: const InputDecoration(labelText: 'عبارة المرور'),
                validator: (value) =>
                    create &&
                        ((value?.runes.length ?? 0) < 12 ||
                            (value?.trim().isEmpty ?? true))
                    ? 'يجب أن تتكون عبارة المرور من 12 حرفاً على الأقل'
                    : null,
              ),
              if (create)
                TextFormField(
                  key: const Key('backup_passphrase_confirm'),
                  controller: confirmation,
                  obscureText: true,
                  enableSuggestions: false,
                  autocorrect: false,
                  decoration: const InputDecoration(
                    labelText: 'تأكيد عبارة المرور',
                  ),
                  validator: (value) => value != password.text
                      ? 'عبارتا المرور غير متطابقتين'
                      : null,
                ),
              if (!create)
                const Text(
                  'لنسخة قديمة غير مشفرة، اترك الحقل فارغاً للمعاينة.',
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () {
              if (formKey.currentState!.validate()) {
                Navigator.pop(dialogContext, password.text);
              }
            },
            child: const Text('متابعة'),
          ),
        ],
      ),
    );
    try {
      final result = await Navigator.of(
        context,
        rootNavigator: true,
      ).push(route);
      await route.completed;
      return result;
    } finally {
      password.dispose();
      confirmation.dispose();
    }
  }

  void _showRestoreConfirmation(
    BuildContext context,
    BackupValidationResult validation,
  ) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (confirmCtx) => RestoreConfirmDialog(
        merchantName: validation.manifest?.merchantName ?? 'غير معروف',
        isMerchantMatch: validation.isMerchantMatch,
        onConfirmRestore: () async {
          final passphrase = await _askPassphrase(
            create: true,
            title: 'عبارة استرداد نسخة الأمان',
          );
          if (!context.mounted) return;
          if (passphrase == null) {
            context.read<BackupCubit>().clearInspected();
            return;
          }
          context.read<BackupCubit>().restoreFromActivePackage(
            merchantId: _merchantId ?? 'm-default',
            passphrase: passphrase,
          );
        },
        onCancel: () {
          context.read<BackupCubit>().clearInspected();
        },
      ),
    );
  }

  void _showImportDialog(BuildContext context) {
    context.read<BackupCubit>().clearInspected();
    final textController = TextEditingController();
    final semantic = AppSemanticColors.of(context);

    showDialog(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: Row(
          children: [
            Icon(AppIcons.import, color: semantic.info),
            const SizedBox(width: 8),
            const Text('استيراد نسخة احتياطية'),
          ],
        ),
        content: SizedBox(
          width: 500,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'الصق محتوى ملف النسخة الاحتياطية (.mbos أو JSON) أو أدخل المسار الكامل للملف:',
                style: TextStyle(
                  fontSize: 13,
                  color: semantic.textSecondary,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              TextField(
                controller: textController,
                maxLines: 8,
                decoration: const InputDecoration(
                  hintText: '{"manifest": { ... }, "data": { ... }} أو C:/path/backup.mbos',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(),
            child: const Text('إلغاء'),
          ),
          OutlinedButton.icon(
            key: const Key('pick_backup_file_button'),
            onPressed: () async {
              final picked = await openFile(
                acceptedTypeGroups: const [
                  XTypeGroup(
                    label: 'MBOS Backup',
                    extensions: ['mbos', 'json'],
                  ),
                ],
              );
              if (picked == null || !dialogCtx.mounted) return;
              Navigator.of(dialogCtx).pop();
              final passphrase = await _askPassphrase(create: false);
              if (!context.mounted || passphrase == null) return;
              await context.read<BackupCubit>().inspectBackupFile(
                File(picked.path),
                currentMerchantId: _merchantId ?? 'm-default',
                currentBranchId: _branchId,
                passphrase: passphrase.isEmpty ? null : passphrase,
              );
            },
            icon: const Icon(AppIcons.import, size: 18),
            label: const Text('اختيار ملف'),
          ),
          FilledButton.icon(
            onPressed: () async {
              final input = textController.text.trim();
              if (input.isEmpty) return;

              Navigator.of(dialogCtx).pop();

              final passphrase = await _askPassphrase(create: false);
              if (!context.mounted || passphrase == null) return;
              final cubit = context.read<BackupCubit>();
              final merchantId = _merchantId ?? 'm-default';

              if (input.startsWith('{')) {
                await cubit.inspectBackupPayload(
                  input,
                  currentMerchantId: merchantId,
                  currentBranchId: _branchId,
                  passphrase: passphrase.isEmpty ? null : passphrase,
                );
              } else {
                final file = File(input);
                if (await file.exists()) {
                  await cubit.inspectBackupFile(
                    file,
                    currentMerchantId: merchantId,
                    currentBranchId: _branchId,
                    passphrase: passphrase.isEmpty ? null : passphrase,
                  );
                } else {
                  if (!context.mounted) return;
                  showAppSnackBar(
                    context,
                    'الملف غير موجود في المسار المحدد',
                    type: AppSnackBarType.error,
                  );
                }
              }
            },
            icon: const Icon(AppIcons.search, size: 18),
            label: const Text('فحص ومتابعة'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('النسخ الاحتياطي وحماية البيانات'),
        actions: [
          IconButton(
            tooltip: 'تحديث السجل',
            icon: const Icon(AppIcons.refresh),
            onPressed: () {
              if (_merchantId != null) {
                context.read<BackupCubit>().loadBackupsHistory(_merchantId!);
              }
            },
          ),
        ],
      ),
      body: BlocConsumer<BackupCubit, BackupState>(
        listener: (context, state) {
          if (state.errorMessage != null &&
              state.status == BackupStatus.error) {
            showAppSnackBar(
              context,
              state.errorMessage!,
              type: AppSnackBarType.error,
            );
          }

          if (state.successMessage != null &&
              state.status == BackupStatus.success) {
            showAppSnackBar(
              context,
              state.successMessage!,
              type: AppSnackBarType.success,
            );
          }

          if (state.status == BackupStatus.inspected &&
              state.activeValidation != null) {
            showDialog(
              context: context,
              barrierDismissible: false,
              builder: (dialogCtx) => BackupInspectDialog(
                validation: state.activeValidation!,
                onProceedToRestore: () {
                  _showRestoreConfirmation(context, state.activeValidation!);
                },
                onCancel: () {
                  context.read<BackupCubit>().clearInspected();
                },
              ),
            );
          }
        },
        builder: (context, state) {
          final isBusy =
              state.status == BackupStatus.creating ||
              state.status == BackupStatus.restoring ||
              state.status == BackupStatus.inspecting;
          final semantic = AppSemanticColors.of(context);

          return Stack(
            children: [
              SingleChildScrollView(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Security Banner
                    _buildSecurityStatusCard(context, state),
                    if (state.restoreReconciliationPending) ...[
                      const SizedBox(height: AppSpacing.md),
                      _buildReconciliationBanner(context),
                    ],
                    const SizedBox(height: AppSpacing.lg),

                    // Action Buttons
                    _buildActionButtons(context, isBusy),
                    const SizedBox(height: AppSpacing.xl),

                    // Backups History Section
                    _buildHistorySection(context, state),
                  ],
                ),
              ),
              if (isBusy)
                Container(
                  color: Theme.of(context).colorScheme.scrim
                      .withValues(alpha: 0.4),
                  child: Center(
                    child: AppCard(
                      radius: AppRadius.lg,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 32,
                        vertical: 24,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const CircularProgressIndicator(),
                          const SizedBox(height: AppSpacing.lg),
                          Text(
                            state.status == BackupStatus.creating
                                ? 'جارٍ إنشاء النسخة الاحتياطية وحساب البصمة...'
                                : state.status == BackupStatus.restoring
                                ? 'جارٍ استعادة البيانات وتطبيق المعاملات بأمان...'
                                : 'جارٍ فحص وتحليل سلامة الملف...',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: semantic.textPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _exportEncryptedBackup(String path) async {
    try {
      final file = File(path);
      if (await file.length() > BackupRepository.maxFileBytes) {
        throw const FormatException('Backup too large');
      }
      final bytes = await file.readAsBytes();
      final envelope = jsonDecode(utf8.decode(bytes));
      if (envelope is! Map<String, dynamic> ||
          envelope['ciphertext'] is! String) {
        throw const FormatException('Not an encrypted backup');
      }
      const BackupFileCodec().readHeader(envelope);
      final result = await const ExportDestination().deliver(
        name: 'backup_${DateTime.now().toUtc().millisecondsSinceEpoch}.mbos',
        mimeType: 'application/octet-stream',
        bytes: bytes,
      );
      if (!mounted || result == ExportResult.cancelled) return;
      showAppSnackBar(
        context,
        result == ExportResult.saved
            ? 'تم حفظ النسخة المشفرة'
            : 'تم فتح مشاركة النسخة المشفرة',
        type: AppSnackBarType.success,
      );
    } catch (_) {
      if (mounted) {
        showAppSnackBar(
          context,
          'تعذر تصدير النسخة المشفرة',
          type: AppSnackBarType.warning,
        );
      }
    }
  }

  Widget _buildReconciliationBanner(BuildContext context) {
    final semantic = AppSemanticColors.of(context);
    return AppCard(
      key: const Key('restore_reconciliation_banner'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(AppIcons.warning, color: semantic.warning),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  'وضع القراءة والتصدير فقط — بانتظار المصالحة السحابية',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: semantic.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'تمت استعادة نسخة احتياطية لهذا الفرع السحابي. يمكنك الاطلاع على البيانات وتصدير التقارير، ولن تُفتح العمليات الجديدة إلا بعد الاتصال بالخادم وإتمام المصالحة.',
            style: TextStyle(fontSize: 13, color: semantic.textSecondary),
          ),
          if (getIt.isRegistered<SyncRepository>() && _merchantId != null) ...[
            const SizedBox(height: AppSpacing.sm),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: FilledButton.icon(
                key: const Key('reconcile_restored_branch_button'),
                onPressed: () async {
                  final result = await getIt<SyncRepository>().syncAll(
                    merchantId: _merchantId!,
                    branchId: _branchId,
                    force: true,
                  );
                  if (!context.mounted) return;
                  await context.read<BackupCubit>().loadBackupsHistory(
                    _merchantId!,
                  );
                  if (!context.mounted) return;
                  showAppSnackBar(
                    context,
                    result.errorMessage ?? 'تمت المصالحة السحابية بنجاح.',
                    type: result.errorMessage == null
                        ? AppSnackBarType.success
                        : AppSnackBarType.warning,
                  );
                },
                icon: const Icon(AppIcons.refresh, size: 18),
                label: const Text('بدء المصالحة السحابية الآن'),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSecurityStatusCard(BuildContext context, BackupState state) {
    final semantic = AppSemanticColors.of(context);
    final lastDateStr = state.lastBackupDate != null
        ? _dateFormatter.format(state.lastBackupDate!.toLocal())
        : 'لم يتم إجراء نسخ احتياطي بعد';

    return StaggeredEntrance(
      index: 0,
      child: AppCard(
        child: Row(
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: semantic.successContainer,
                borderRadius: BorderRadius.circular(AppRadius.md),
              ),
              child: Icon(AppIcons.shield, color: semantic.success, size: 24),
            ),
            const SizedBox(width: AppSpacing.lg),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'مركز حماية ونقل البيانات',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: semantic.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'آخر نسخة محفوظة: $lastDateStr',
                    style: TextStyle(
                      fontSize: 13,
                      color: semantic.textSecondary,
                    ),
                  ),
                  if (state.lastSavedFilePath != null) ...[
                    const SizedBox(height: 4),
                    TextButton.icon(
                      onPressed: () =>
                          _exportEncryptedBackup(state.lastSavedFilePath!),
                      icon: const Icon(AppIcons.backup),
                      label: const Text('حفظ أو مشاركة النسخة المشفرة'),
                    ),
                    Text(
                      'المسار: ${state.lastSavedFilePath}',
                      style: TextStyle(fontSize: 11, color: semantic.textFaint),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildActionButtons(BuildContext context, bool isBusy) {
    return StaggeredEntrance(
      index: 1,
      child: Row(
        children: [
          Expanded(
            child: FilledButton.icon(
              key: const Key('create_backup_button'),
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
              onPressed: isBusy || _merchantId == null
                  ? null
                  : () async {
                      final passphrase = await _askPassphrase(create: true);
                      if (!context.mounted || passphrase == null) return;
                      context.read<BackupCubit>().createBackup(
                        merchantId: _merchantId!,
                        branchId: _branchId,
                        passphrase: passphrase,
                      );
                    },
              icon: const Icon(AppIcons.backup),
              label: const Text(
                'إنشاء نسخة احتياطية الآن',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: OutlinedButton.icon(
              key: const Key('restore_backup_button'),
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
              onPressed: isBusy ? null : () => _showImportDialog(context),
              icon: const Icon(AppIcons.restore),
              label: const Text(
                'استيراد واستعادة من ملف',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHistorySection(BuildContext context, BackupState state) {
    final semantic = AppSemanticColors.of(context);
    final history = state.backupsHistory;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(AppIcons.history, size: 20),
            const SizedBox(width: 8),
            Text(
              'سجل النسخ الاحتياطية على هذا الجهاز',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: semantic.textPrimary,
              ),
            ),
            const Spacer(),
            Text(
              '${history.length} نسخة',
              style: TextStyle(color: semantic.textFaint, fontSize: 13),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        if (history.isEmpty)
          const EmptyStateView(
            icon: AppIcons.database,
            title: 'لا توجد نسخ احتياطية مسجلة محلياً حتى الآن.',
          )
        else
          ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: history.length,
            separatorBuilder: (context, index) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              final manifest = history[index];
              return _buildHistoryItemCard(context, manifest, index);
            },
          ),
      ],
    );
  }

  Widget _buildHistoryItemCard(
    BuildContext context,
    BackupManifest manifest,
    int index,
  ) {
    final semantic = AppSemanticColors.of(context);
    final isMatching = manifest.merchantId == _merchantId;
    final (accent, container) = (isMatching ? AppTone.success : AppTone.warning)
        .resolveColors(context);

    return StaggeredEntrance(
      index: index,
      child: AppCard(
        padding: EdgeInsets.zero,
        child: ListTile(
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 8,
          ),
          leading: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: container,
              borderRadius: BorderRadius.circular(AppRadius.md),
            ),
            child: Icon(AppIcons.products, color: accent, size: 20),
          ),
          title: Text(
            manifest.merchantName,
            style: TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 15,
              color: semantic.textPrimary,
            ),
          ),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 4),
              Text(
                _dateFormatter.format(manifest.createdAt.toLocal()),
                style: TextStyle(fontSize: 12, color: semantic.textSecondary),
              ),
              const SizedBox(height: 4),
              if (manifest.storageId == null)
                Row(
                  children: [
                    Text(
                      'إجمالي السجلات: ${manifest.totalEntities}',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: semantic.textSecondary,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        '• بصمة: ${manifest.checksum.substring(0, 8)}...',
                        style: TextStyle(
                          fontSize: 11,
                          color: semantic.textFaint,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
            ],
          ),
          trailing: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            ),
            icon: const Icon(AppIcons.search, size: 16),
            label: const Text('فحص واستعادة', style: TextStyle(fontSize: 12)),
            onPressed: () async {
              context.read<BackupCubit>().clearInspected();
              final passphrase = await _askPassphrase(create: false);
              if (!context.mounted ||
                  passphrase == null ||
                  _merchantId == null) {
                return;
              }
              context.read<BackupCubit>().inspectSavedBackup(
                manifest,
                currentMerchantId: _merchantId!,
                currentBranchId: _branchId,
                passphrase: passphrase.isEmpty ? null : passphrase,
              );
            },
          ),
        ),
      ),
    );
  }
}
