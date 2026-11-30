import 'package:material_ui/material_ui.dart';

import '../../../../core/design/app_icons.dart';

class RestoreConfirmDialog extends StatelessWidget {
  final String merchantName;
  final bool isMerchantMatch;
  final VoidCallback onConfirmRestore;
  final VoidCallback? onCancel;

  const RestoreConfirmDialog({
    super.key,
    required this.merchantName,
    required this.isMerchantMatch,
    required this.onConfirmRestore,
    this.onCancel,
  });

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      titlePadding: const EdgeInsets.fromLTRB(24, 20, 24, 8),
      contentPadding: const EdgeInsets.fromLTRB(24, 12, 24, 16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: Colors.red.shade50,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(
              AppIcons.warning,
              color: Colors.red.shade700,
              size: 24,
            ),
          ),
          const SizedBox(width: 12),
          const Expanded(
            child: Text(
              'تأكيد استعادة البيانات',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: Colors.red,
              ),
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 480,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.red.shade50,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.red.shade200),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(AppIcons.error,
                          color: Colors.red.shade800, size: 18),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'إجراء نهائي لا يمكن التراجع عنه بسهولة',
                          style: TextStyle(
                            color: Colors.red.shade900,
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'سيتم مسح واستبدال كافة الجداول الحالية (المبيعات، المخزون، الحسابات، والعملاء) بالبيانات الواردة في ملف النسخة الاحتياطية لـ "$merchantName".',
                    style: TextStyle(
                      color: Colors.red.shade900,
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
                color: Colors.blue.shade50,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.blue.shade200),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(AppIcons.shield,
                      color: Colors.blue.shade800, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'أمان تلقائي: سيقوم النظام بحفظ نسخة أمان احتياطية فورية من حالتك الراهنة قبل البدء في الاستعادة.',
                      style: TextStyle(
                        color: Colors.blue.shade900,
                        fontSize: 12,
                        height: 1.3,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (!isMerchantMatch) ...[
              const SizedBox(height: 10),
              Text(
                'تحذير خاص: النسخة الاحتياطية لمتجر آخر. هل توافق على استبدال متجرك الحالي بالكامل؟',
                style: TextStyle(
                  color: Colors.red.shade800,
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () {
            Navigator.of(context).pop();
            onCancel?.call();
          },
          child: const Text('تراجع'),
        ),
        FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: Colors.red.shade700,
            foregroundColor: Colors.white, // on-danger contrast
          ),
          onPressed: () {
            Navigator.of(context).pop();
            onConfirmRestore();
          },
          icon: const Icon(AppIcons.restore, size: 18),
          label: const Text('تأكيد الاستعادة الآن'),
        ),
      ],
    );
  }
}
