import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart' hide TextDirection;

import '../../../../core/di/injection.dart';
import '../../../activation/domain/repositories/activation_repository.dart';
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
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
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
    final messenger = ScaffoldMessenger.of(context);
    final theme = Theme.of(context);

    showDialog(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: Row(
          children: [
            Icon(Icons.file_open_rounded, color: theme.colorScheme.primary),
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
              const Text(
                'الصق محتوى ملف النسخة الاحتياطية (.mbos أو JSON) أو أدخل المسار الكامل للملف:',
                style: TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: textController,
                maxLines: 8,
                decoration: InputDecoration(
                  hintText: '{"manifest": { ... }, "data": { ... }} أو C:/path/backup.mbos',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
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
                  messenger.showSnackBar(
                    const SnackBar(
                      content: Text('الملف غير موجود في المسار المحدد'),
                      backgroundColor: Colors.red,
                    ),
                  );
                }
              }
            },
            icon: const Icon(Icons.search_rounded, size: 18),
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
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () {
              if (_merchantId != null) {
                context.read<BackupCubit>().loadBackupsHistory(_merchantId!);
              }
            },
          ),
        ],
      ),
      body: Directionality(
        textDirection: TextDirection.rtl,
        child: BlocConsumer<BackupCubit, BackupState>(
          listener: (context, state) {
            if (state.errorMessage != null &&
                state.status == BackupStatus.error) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(state.errorMessage!),
                  backgroundColor: Colors.red.shade800,
                  behavior: SnackBarBehavior.floating,
                ),
              );
            }

            if (state.successMessage != null &&
                state.status == BackupStatus.success) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(state.successMessage!),
                  backgroundColor: Colors.green.shade800,
                  behavior: SnackBarBehavior.floating,
                ),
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

            return Stack(
              children: [
                SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Security Banner
                      _buildSecurityStatusCard(context, state),
                      const SizedBox(height: 16),

                      // Action Buttons
                      _buildActionButtons(context, isBusy),
                      const SizedBox(height: 24),

                      // Backups History Section
                      _buildHistorySection(context, state),
                    ],
                  ),
                ),
                if (isBusy)
                  Container(
                    color: Colors.black38,
                    child: Center(
                      child: Card(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 32,
                            vertical: 24,
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const CircularProgressIndicator(),
                              const SizedBox(height: 16),
                              Text(
                                state.status == BackupStatus.creating
                                    ? 'جارٍ إنشاء النسخة الاحتياطية وحساب البصمة...'
                                    : state.status == BackupStatus.restoring
                                    ? 'جارٍ استعادة البيانات وتطبيق المعاملات بأمان...'
                                    : 'جارٍ فحص وتحليل سلامة الملف...',
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildSecurityStatusCard(BuildContext context, BackupState state) {
    final theme = Theme.of(context);
    final lastDateStr = state.lastBackupDate != null
        ? _dateFormatter.format(state.lastBackupDate!.toLocal())
        : 'لم يتم إجراء نسخ احتياطي بعد';

    return Card(
      elevation: 0,
      color: theme.colorScheme.primaryContainer.withValues(alpha: 0.35),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: theme.colorScheme.primary.withValues(alpha: 0.2),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: theme.colorScheme.primary.withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.shield_outlined,
                color: theme.colorScheme.primary,
                size: 32,
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'مركز حماية ونقل البيانات',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'آخر نسخة محفوظة: $lastDateStr',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  if (state.lastSavedFilePath != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      'المسار: ${state.lastSavedFilePath}',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.outline,
                      ),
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
    return Row(
      children: [
        Expanded(
          child: FilledButton.icon(
            key: const Key('create_backup_button'),
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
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
            icon: const Icon(Icons.cloud_upload_rounded),
            label: const Text(
              'إنشاء نسخة احتياطية الآن',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: OutlinedButton.icon(
            key: const Key('restore_backup_button'),
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            onPressed: isBusy ? null : () => _showImportDialog(context),
            icon: const Icon(Icons.restore_page_rounded),
            label: const Text(
              'استيراد واستعادة من ملف',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildHistorySection(BuildContext context, BackupState state) {
    final history = state.backupsHistory;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.history_rounded, size: 20),
            const SizedBox(width: 8),
            const Text(
              'سجل النسخ الاحتياطية على هذا الجهاز',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const Spacer(),
            Text(
              '${history.length} نسخة',
              style: const TextStyle(color: Colors.grey, fontSize: 13),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (history.isEmpty)
          Card(
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(color: Colors.grey.shade300),
            ),
            child: const Padding(
              padding: EdgeInsets.symmetric(vertical: 36, horizontal: 16),
              child: Center(
                child: Column(
                  children: [
                    Icon(
                      Icons.folder_open_rounded,
                      size: 48,
                      color: Colors.grey,
                    ),
                    SizedBox(height: 12),
                    Text(
                      'لا توجد نسخ احتياطية مسجلة محلياً حتى الآن.',
                      style: TextStyle(color: Colors.grey, fontSize: 14),
                    ),
                  ],
                ),
              ),
            ),
          )
        else
          ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: history.length,
            separatorBuilder: (context, index) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              final manifest = history[index];
              return _buildHistoryItemCard(context, manifest);
            },
          ),
      ],
    );
  }

  Widget _buildHistoryItemCard(BuildContext context, BackupManifest manifest) {
    final theme = Theme.of(context);
    final isMatching = manifest.merchantId == _merchantId;

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.5),
        ),
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        leading: CircleAvatar(
          backgroundColor: isMatching
              ? theme.colorScheme.primaryContainer
              : Colors.amber.shade100,
          child: Icon(
            Icons.inventory_2_outlined,
            color: isMatching
                ? theme.colorScheme.primary
                : Colors.amber.shade900,
            size: 20,
          ),
        ),
        title: Text(
          manifest.merchantName,
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 4),
            Text(
              _dateFormatter.format(manifest.createdAt.toLocal()),
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 4),
            if (manifest.storageId == null)
              Row(
                children: [
                  Text(
                    'إجمالي السجلات: ${manifest.totalEntities}',
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '• بصمة: ${manifest.checksum.substring(0, 8)}...',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.outline,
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
          icon: const Icon(Icons.manage_search_rounded, size: 16),
          label: const Text('فحص واستعادة', style: TextStyle(fontSize: 12)),
          onPressed: () async {
            context.read<BackupCubit>().clearInspected();
            final passphrase = await _askPassphrase(create: false);
            if (!context.mounted || passphrase == null || _merchantId == null) {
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
    );
  }
}
