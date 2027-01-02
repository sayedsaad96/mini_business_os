import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/design/app_colors.dart';
import '../../core/design/app_icons.dart';
import '../../core/design/app_tone.dart';
import '../../core/design/design_tokens.dart';
import '../../core/ui/app_card.dart';
import '../../features/auth/domain/models/app_capability.dart';
import '../app_strings.dart';

/// Route entry displayed in both the desktop sidebar and Home directory.
class HomeNavEntry {
  final String title;
  final String sidebarLabel;
  final String subtitle;
  final String route;
  final AppCapability capability;
  final IconData icon;
  final AppTone tone;

  const HomeNavEntry({
    required this.title,
    required this.sidebarLabel,
    required this.subtitle,
    required this.route,
    required this.capability,
    required this.icon,
    required this.tone,
  });
}

/// Quiet ledger-style directory organizing authorized routes into
/// "Operations & Stock" and "Management & System" groups.
class HomeOperationsDirectory extends StatelessWidget {
  static const Set<String> managementRoutes = {
    '/reports',
    '/staff',
    '/backup',
    '/settings',
    '/help',
  };

  final List<HomeNavEntry> entries;

  const HomeOperationsDirectory({
    super.key,
    required this.entries,
  });

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    final operations = [
      for (final entry in entries)
        if (!managementRoutes.contains(entry.route)) entry,
    ];
    final management = [
      for (final entry in entries)
        if (managementRoutes.contains(entry.route)) entry,
    ];

    if (operations.isEmpty && management.isEmpty) {
      return const SizedBox.shrink();
    }

    final textScale = MediaQuery.textScalerOf(context).scale(1);

    return LayoutBuilder(
      builder: (context, constraints) {
        final twoColumns =
            constraints.maxWidth >= 840 &&
            textScale <= 1.3 &&
            operations.isNotEmpty &&
            management.isNotEmpty;

        if (twoColumns) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _DirectoryGroupCard(
                  title: strings.tr(
                    'العمليات والمخزون',
                    'Operations & Stock',
                  ),
                  entries: operations,
                ),
              ),
              const SizedBox(width: AppSpacing.lg),
              Expanded(
                child: _DirectoryGroupCard(
                  title: strings.tr('الإدارة والنظام', 'Management & System'),
                  entries: management,
                ),
              ),
            ],
          );
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (operations.isNotEmpty)
              _DirectoryGroupCard(
                title: strings.tr('العمليات والمخزون', 'Operations & Stock'),
                entries: operations,
              ),
            if (operations.isNotEmpty && management.isNotEmpty)
              const SizedBox(height: AppSpacing.md),
            if (management.isNotEmpty)
              _DirectoryGroupCard(
                title: strings.tr('الإدارة والنظام', 'Management & System'),
                entries: management,
              ),
          ],
        );
      },
    );
  }
}

class _DirectoryGroupCard extends StatelessWidget {
  final String title;
  final List<HomeNavEntry> entries;

  const _DirectoryGroupCard({
    required this.title,
    required this.entries,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = AppSemanticColors.of(context);

    return AppCard(
      padding: EdgeInsets.zero,
      elevated: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.lg,
              vertical: 10,
            ),
            decoration: BoxDecoration(
              color: semantic.innerTile,
              border: Border(
                bottom: BorderSide(color: semantic.gridDivider),
              ),
            ),
            child: Text(
              title,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: semantic.textSecondary,
              ),
            ),
          ),
          for (var i = 0; i < entries.length; i++) ...[
            if (i > 0) Divider(height: 1, color: semantic.gridDivider),
            _DirectoryRow(entry: entries[i]),
          ],
        ],
      ),
    );
  }
}

class _DirectoryRow extends StatelessWidget {
  final HomeNavEntry entry;

  const _DirectoryRow({required this.entry});

  @override
  Widget build(BuildContext context) {
    final semantic = AppSemanticColors.of(context);
    final (accent, container) = entry.tone.resolveColors(context);

    return InkWell(
      onTap: () => context.push(entry.route),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.lg,
            vertical: 10,
          ),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: container,
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                ),
                child: Icon(entry.icon, color: accent, size: 19),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      entry.title,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                        color: semantic.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      entry.subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: semantic.textSecondary,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                AppIcons.chevronForward,
                size: 16,
                color: semantic.textFaint,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
