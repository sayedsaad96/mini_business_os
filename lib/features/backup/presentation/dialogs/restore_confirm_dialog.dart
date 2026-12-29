import 'package:material_ui/material_ui.dart';

import '../../../../app/app_strings.dart';
import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/design_tokens.dart';

class RestoreConfirmDialog extends StatelessWidget {
  final String merchantName;
  final String? currentMerchantName;
  final bool isMerchantMatch;
  final VoidCallback onConfirmRestore;
  final VoidCallback? onCancel;

  const RestoreConfirmDialog({
    super.key,
    required this.merchantName,
    this.currentMerchantName,
    required this.isMerchantMatch,
    required this.onConfirmRestore,
    this.onCancel,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = AppSemanticColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final hasCurrentStore =
        currentMerchantName != null && currentMerchantName!.trim().isNotEmpty;

    return AlertDialog(
      titlePadding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
      contentPadding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.lg),
      ),
      title: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: semantic.dangerContainer,
              borderRadius: BorderRadius.circular(AppRadius.sm),
            ),
            child: Icon(AppIcons.warning, color: semantic.danger, size: 24),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              context.tr('تأكيد استعادة البيانات', 'Confirm Data Restore'),
              style: TextStyle(
                fontSize: 17.5,
                fontWeight: FontWeight.bold,
                color: semantic.danger,
              ),
            ),
          ),
        ],
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: semantic.dangerContainer,
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                  border: Border.all(color: semantic.danger),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(AppIcons.error, color: semantic.danger, size: 18),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            context.tr(
                              'إجراء نهائي لا يمكن التراجع عنه بسهولة',
                              'Permanent action that cannot be easily undone',
                            ),
                            style: TextStyle(
                              color: semantic.dangerOnContainer,
                              fontWeight: FontWeight.bold,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      hasCurrentStore
                          ? context.tr(
                              'سيتم مسح واستبدال كافة الجداول الحالية لمتجر "$currentMerchantName" (المبيعات، المخزون، الحسابات، والعملاء) بالبيانات الواردة في ملف النسخة الاحتياطية لـ "$merchantName".',
                              'All current tables for "$currentMerchantName" (sales, inventory, accounts, and customers) will be erased and replaced with data from the backup for "$merchantName".',
                            )
                          : context.tr(
                              'سيتم مسح واستبدال كافة الجداول الحالية (المبيعات، المخزون، الحسابات، والعملاء) بالبيانات الواردة في ملف النسخة الاحتياطية لـ "$merchantName".',
                              'All current tables (sales, inventory, accounts, and customers) will be erased and replaced with data from the backup for "$merchantName".',
                            ),
                      style: TextStyle(
                        color: semantic.dangerOnContainer,
                        fontSize: 13,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: semantic.infoContainer,
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                  border: Border.all(color: semantic.info),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(AppIcons.shield, color: semantic.info, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        context.tr(
                          'أمان تلقائي: سيقوم النظام بحفظ نسخة أمان احتياطية فورية من حالتك الراهنة قبل البدء في الاستعادة.',
                          'Automatic safety: The system will save an immediate safety snapshot of your current state before restoring.',
                        ),
                        style: TextStyle(
                          color: semantic.infoOnContainer,
                          fontSize: 12.5,
                          height: 1.35,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (!isMerchantMatch) ...[
                const SizedBox(height: 10),
                Text(
                  context.tr(
                    'تحذير خاص: النسخة الاحتياطية لمتجر آخر. هل توافق على استبدال متجرك الحالي بالكامل؟',
                    'Warning: This backup belongs to another store. Are you sure you want to replace your current store completely?',
                  ),
                  style: TextStyle(
                    color: semantic.dangerOnContainer,
                    fontSize: 12.5,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () {
            Navigator.of(context).pop();
            onCancel?.call();
          },
          child: Text(context.tr('تراجع', 'Back')),
        ),
        FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: semantic.danger,
            foregroundColor: isDark ? const Color(0xFF2B0B11) : Colors.white,
          ),
          onPressed: () {
            Navigator.of(context).pop();
            onConfirmRestore();
          },
          icon: const Icon(AppIcons.restore, size: 18),
          label: Text(context.tr('تأكيد الاستعادة الآن', 'Confirm Restore Now')),
        ),
      ],
    );
  }
}
