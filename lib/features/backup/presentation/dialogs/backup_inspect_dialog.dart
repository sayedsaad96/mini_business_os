import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';

import '../../domain/models/backup_validation_result.dart';

class BackupInspectDialog extends StatelessWidget {
  final BackupValidationResult validation;
  final VoidCallback onProceedToRestore;
  final VoidCallback? onCancel;

  const BackupInspectDialog({
    super.key,
    required this.validation,
    required this.onProceedToRestore,
    this.onCancel,
  });

  @override
  Widget build(BuildContext context) {
    final manifest = validation.manifest;
    final theme = Theme.of(context);
    final dateFormatter = DateFormat('yyyy/MM/dd - hh:mm a');

    return AlertDialog(
      titlePadding: const EdgeInsets.fromLTRB(24, 20, 24, 8),
      contentPadding: const EdgeInsets.fromLTRB(24, 12, 24, 16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: theme.colorScheme.primaryContainer,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(
              Icons.manage_search_rounded,
              color: theme.colorScheme.onPrimaryContainer,
              size: 24,
            ),
          ),
          const SizedBox(width: 12),
          const Expanded(
            child: Text(
              'معاينة وفحص النسخة الاحتياطية',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!validation.canRestore)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(
                    validation.errorMessage ??
                        'هذه النسخة متاحة للمعاينة فقط ولا يمكن استعادتها.',
                  ),
                ),
              if (manifest == null)
                const Text('لا توجد بيانات وصفية متاحة لهذه النسخة.')
              else ...[
                // Business Info Card
                Card(
                  elevation: 0,
                  color: theme.colorScheme.surfaceContainerHighest.withValues(
                    alpha: 0.4,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: BorderSide(
                      color: theme.colorScheme.outlineVariant.withValues(
                        alpha: 0.5,
                      ),
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.storefront_outlined, size: 18),
                            const SizedBox(width: 8),
                            Text(
                              manifest.merchantName,
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 16,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            const Icon(Icons.location_city_outlined, size: 16),
                            const SizedBox(width: 8),
                            Text(
                              manifest.branchName ?? 'الفرع الرئيسي',
                              style: theme.textTheme.bodySmall,
                            ),
                            const Spacer(),
                            Text(
                              'كود: ${manifest.merchantId}',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: theme.colorScheme.outline,
                              ),
                            ),
                          ],
                        ),
                        const Divider(height: 16),
                        Row(
                          children: [
                            const Icon(Icons.access_time_rounded, size: 16),
                            const SizedBox(width: 8),
                            Text(
                              dateFormatter.format(
                                manifest.createdAt.toLocal(),
                              ),
                              style: theme.textTheme.bodySmall,
                            ),
                            const Spacer(),
                            Text(
                              'إصدار المخطط: ${manifest.schemaVersion}',
                              style: theme.textTheme.labelSmall,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),

                // Checksum Integrity Badge
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: validation.isChecksumValid
                        ? Colors.green.shade50
                        : Colors.red.shade50,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: validation.isChecksumValid
                          ? Colors.green.shade300
                          : Colors.red.shade300,
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        validation.isChecksumValid
                            ? Icons.verified_user_rounded
                            : Icons.gpp_bad_rounded,
                        color: validation.isChecksumValid
                            ? Colors.green.shade700
                            : Colors.red.shade700,
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          validation.isChecksumValid
                              ? 'البصمة الرقمية (SHA-256) سليمة وموثوقة'
                              : 'تنبيه: البصمة الرقمية تالفة أو تم التلاعب بها!',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: validation.isChecksumValid
                                ? Colors.green.shade900
                                : Colors.red.shade900,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),

                // Merchant match badge
                if (!validation.isMerchantMatch)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.amber.shade50,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Colors.amber.shade400),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.warning_amber_rounded,
                          color: Colors.amber.shade900,
                          size: 20,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'تنبيه: النسخة تتبع متجراً آخر (${manifest.merchantName})',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: Colors.amber.shade900,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                const SizedBox(height: 14),

                // Table Breakdown
                Row(
                  children: [
                    const Text(
                      'محتويات البيانات',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                      ),
                    ),
                    const Spacer(),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.primary.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        'إجمالي السجلات: ${manifest.totalEntities}',
                        style: TextStyle(
                          fontSize: 12,
                          color: theme.colorScheme.primary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),

                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _buildEntityChip(
                      'المنتجات',
                      manifest.entityCounts['products'] ?? 0,
                      Icons.inventory_2_outlined,
                    ),
                    _buildEntityChip(
                      'العملاء',
                      manifest.entityCounts['customers'] ?? 0,
                      Icons.people_alt_outlined,
                    ),
                    _buildEntityChip(
                      'الموردين',
                      manifest.entityCounts['suppliers'] ?? 0,
                      Icons.local_shipping_outlined,
                    ),
                    _buildEntityChip(
                      'المبيعات',
                      manifest.entityCounts['sales'] ?? 0,
                      Icons.point_of_sale_rounded,
                    ),
                    _buildEntityChip(
                      'المشتريات',
                      manifest.entityCounts['purchases'] ?? 0,
                      Icons.shopping_bag_outlined,
                    ),
                    _buildEntityChip(
                      'المصروفات',
                      manifest.entityCounts['expenses'] ?? 0,
                      Icons.receipt_long_outlined,
                    ),
                    _buildEntityChip(
                      'الحسابات',
                      manifest.entityCounts['money_accounts'] ?? 0,
                      Icons.account_balance_wallet_outlined,
                    ),
                    _buildEntityChip(
                      'حركات المخزن',
                      manifest.entityCounts['stock_movements'] ?? 0,
                      Icons.sync_alt_rounded,
                    ),
                  ],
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
          child: const Text('إلغاء'),
        ),
        FilledButton.icon(
          onPressed: validation.canRestore && validation.isMerchantMatch
              ? () {
                  Navigator.of(context).pop();
                  onProceedToRestore();
                }
              : null,
          icon: const Icon(Icons.arrow_forward_rounded, size: 18),
          label: const Text('متابعة للاستعادة'),
        ),
      ],
    );
  }

  Widget _buildEntityChip(String label, int count, IconData icon) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.grey.shade100,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.grey.shade300),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: Colors.grey.shade700),
          const SizedBox(width: 6),
          Text(
            '$label: $count',
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
          ),
        ],
      ),
    );
  }
}
