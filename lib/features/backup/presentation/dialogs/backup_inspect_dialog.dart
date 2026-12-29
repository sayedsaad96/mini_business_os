import 'package:material_ui/material_ui.dart';

import '../../../../app/app_strings.dart';
import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/design_tokens.dart';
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
    final semantic = AppSemanticColors.of(context);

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
              color: semantic.infoContainer,
              borderRadius: BorderRadius.circular(AppRadius.sm),
            ),
            child: Icon(
              AppIcons.search,
              color: semantic.infoOnContainer,
              size: 24,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              context.tr('معاينة وفحص النسخة الاحتياطية', 'Inspect Backup'),
              style: TextStyle(
                fontSize: 17.5,
                fontWeight: FontWeight.bold,
                color: semantic.textPrimary,
              ),
            ),
          ),
        ],
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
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
                        context.tr(
                          'هذه النسخة متاحة للمعاينة فقط ولا يمكن استعادتها.',
                          'This backup is preview-only and cannot be restored.',
                        ),
                    style: TextStyle(color: semantic.textSecondary),
                  ),
                ),
              if (manifest == null)
                Text(
                  context.tr(
                    'لا توجد بيانات وصفية متاحة لهذه النسخة.',
                    'No metadata available for this backup.',
                  ),
                  style: TextStyle(color: semantic.textSecondary),
                )
              else ...[
                // Business Info Card
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: semantic.innerTile,
                    borderRadius: BorderRadius.circular(AppRadius.md),
                    border: Border.all(color: semantic.cardBorder),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            AppIcons.store,
                            size: 18,
                            color: semantic.textPrimary,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              manifest.merchantName,
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 16,
                                color: semantic.textPrimary,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 12,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                AppIcons.location,
                                size: 16,
                                color: semantic.textSecondary,
                              ),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  manifest.branchName ??
                                      context.tr(
                                        'الفرع الرئيسي',
                                        'Main Branch',
                                      ),
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: semantic.textSecondary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          Text(
                            context.tr(
                              'كود: ${manifest.merchantId}',
                              'Code: ${manifest.merchantId}',
                            ),
                            style: TextStyle(
                              fontSize: 12,
                              color: semantic.textSecondary,
                            ),
                          ),
                        ],
                      ),
                      const Divider(height: 16),
                      Wrap(
                        spacing: 12,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                AppIcons.shifts,
                                size: 16,
                                color: semantic.textSecondary,
                              ),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  context.l10n.formatDateTime(
                                    manifest.createdAt.toLocal(),
                                  ),
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: semantic.textSecondary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          Text(
                            context.tr(
                              'إصدار المخطط: ${manifest.schemaVersion}',
                              'Schema v${manifest.schemaVersion}',
                            ),
                            style: TextStyle(
                              fontSize: 12,
                              color: semantic.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ],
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
                        ? semantic.successContainer
                        : semantic.dangerContainer,
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                    border: Border.all(
                      color: validation.isChecksumValid
                          ? semantic.success
                          : semantic.danger,
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        validation.isChecksumValid
                            ? AppIcons.roles
                            : AppIcons.blocked,
                        color: validation.isChecksumValid
                            ? semantic.success
                            : semantic.danger,
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          validation.isChecksumValid
                              ? context.tr(
                                  'البصمة الرقمية سليمة وموثوقة',
                                  'Checksum is valid and trusted',
                                )
                              : context.tr(
                                  'تنبيه: البصمة الرقمية تالفة أو تم التلاعب بها!',
                                  'Warning: Checksum is invalid or tampered with!',
                                ),
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: validation.isChecksumValid
                                ? semantic.successOnContainer
                                : semantic.dangerOnContainer,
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
                      color: semantic.warningContainer,
                      borderRadius: BorderRadius.circular(AppRadius.sm),
                      border: Border.all(color: semantic.warning),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          AppIcons.warning,
                          color: semantic.warning,
                          size: 20,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            context.tr(
                              'تنبيه: النسخة تتبع متجراً آخر (${manifest.merchantName})',
                              'Warning: This backup belongs to another store (${manifest.merchantName})',
                            ),
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: semantic.warningOnContainer,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                const SizedBox(height: 14),

                // Table Breakdown
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      context.tr('محتويات البيانات', 'Data Contents'),
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                        color: semantic.textPrimary,
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: semantic.infoContainer,
                        borderRadius: AppRadius.pill,
                      ),
                      child: Text(
                        context.tr(
                          'إجمالي السجلات: ${manifest.totalEntities}',
                          'Total records: ${manifest.totalEntities}',
                        ),
                        style: TextStyle(
                          fontSize: 12,
                          color: semantic.infoOnContainer,
                          fontWeight: FontWeight.w600,
                          fontFeatures: AppTypography.tabularFigures,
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
                      semantic,
                      context.tr('المنتجات', 'Products'),
                      manifest.entityCounts['products'] ?? 0,
                      AppIcons.products,
                    ),
                    _buildEntityChip(
                      semantic,
                      context.tr('العملاء', 'Customers'),
                      manifest.entityCounts['customers'] ?? 0,
                      AppIcons.customers,
                    ),
                    _buildEntityChip(
                      semantic,
                      context.tr('الموردين', 'Suppliers'),
                      manifest.entityCounts['suppliers'] ?? 0,
                      AppIcons.purchases,
                    ),
                    _buildEntityChip(
                      semantic,
                      context.tr('المبيعات', 'Sales'),
                      manifest.entityCounts['sales'] ?? 0,
                      AppIcons.pointOfSale,
                    ),
                    _buildEntityChip(
                      semantic,
                      context.tr('المشتريات', 'Purchases'),
                      manifest.entityCounts['purchases'] ?? 0,
                      AppIcons.cart,
                    ),
                    _buildEntityChip(
                      semantic,
                      context.tr('المصروفات', 'Expenses'),
                      manifest.entityCounts['expenses'] ?? 0,
                      AppIcons.sales,
                    ),
                    _buildEntityChip(
                      semantic,
                      context.tr('الحسابات', 'Accounts'),
                      manifest.entityCounts['money_accounts'] ?? 0,
                      AppIcons.wallet,
                    ),
                    _buildEntityChip(
                      semantic,
                      context.tr('حركات المخزن', 'Stock Movements'),
                      manifest.entityCounts['stock_movements'] ?? 0,
                      AppIcons.exchange,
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
          child: Text(context.l10n.cancel),
        ),
        FilledButton.icon(
          onPressed: validation.canRestore && validation.isMerchantMatch
              ? () {
                  Navigator.of(context).pop();
                  onProceedToRestore();
                }
              : null,
          icon: const Icon(AppIcons.arrowForward, size: 18),
          label: Text(context.tr('متابعة للاستعادة', 'Proceed to Restore')),
        ),
      ],
    );
  }

  Widget _buildEntityChip(
    AppSemanticColors semantic,
    String label,
    int count,
    IconData icon,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: semantic.innerTile,
        borderRadius: BorderRadius.circular(AppRadius.sm),
        border: Border.all(color: semantic.cardBorder),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: semantic.textSecondary),
          const SizedBox(width: 6),
          Text(
            '$label: $count',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              fontFeatures: AppTypography.tabularFigures,
              color: semantic.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}
