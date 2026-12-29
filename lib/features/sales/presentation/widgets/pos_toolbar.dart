import 'package:material_ui/material_ui.dart';

import '../../../../app/app_strings.dart';
import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/design_tokens.dart';

/// Responsive barcode scanner and product search toolbar for POS.
///
/// Keeps permanent visible labels for both distinct workflows:
/// - Barcode scanner (explicit submit)
/// - Product search (incremental filter, F2 shortcut on desktop)
class PosToolbar extends StatelessWidget {
  final TextEditingController barcodeController;
  final FocusNode barcodeFocus;
  final TextEditingController searchController;
  final FocusNode searchFocus;
  final bool isDesktop;
  final ValueChanged<String> onBarcodeSubmitted;
  final VoidCallback onCameraScanPressed;
  final ValueChanged<String> onSearchChanged;

  const PosToolbar({
    super.key,
    required this.barcodeController,
    required this.barcodeFocus,
    required this.searchController,
    required this.searchFocus,
    required this.isDesktop,
    required this.onBarcodeSubmitted,
    required this.onCameraScanPressed,
    required this.onSearchChanged,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = AppSemanticColors.of(context);

    InputDecoration fieldDecoration({
      required String label,
      required String hint,
      required IconData icon,
      Widget? suffixIcon,
    }) {
      return InputDecoration(
        labelText: label,
        hintText: hint,
        floatingLabelBehavior: FloatingLabelBehavior.always,
        prefixIcon: Icon(icon, size: 19, color: semantic.textSecondary),
        suffixIcon: suffixIcon,
        isDense: true,
        filled: true,
        fillColor: semantic.innerTile,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 12,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
          borderSide: BorderSide(color: semantic.cardBorder),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
          borderSide: BorderSide(color: semantic.cardBorder),
        ),
      );
    }

    final barcodeField = TextField(
      controller: barcodeController,
      focusNode: barcodeFocus,
      decoration: fieldDecoration(
        label: context.tr('مسح الباركود', 'Scan barcode'),
        hint: context.tr('مرّر القارئ أو اكتب الكود', 'Scan or type code'),
        icon: AppIcons.scan,
      ),
      onSubmitted: onBarcodeSubmitted,
    );

    final cameraButton = IconButton.filledTonal(
      key: const Key('pos-camera-scan-button'),
      tooltip: context.tr('مسح بالكاميرا', 'Scan with camera'),
      constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
      style: IconButton.styleFrom(
        backgroundColor: semantic.successContainer,
        foregroundColor: semantic.successOnContainer,
      ),
      icon: const Icon(AppIcons.qrCode, size: 22),
      onPressed: onCameraScanPressed,
    );

    final searchField = TextField(
      controller: searchController,
      focusNode: searchFocus,
      decoration: fieldDecoration(
        label: isDesktop
            ? context.tr('بحث الأصناف (F2)', 'Search items (F2)')
            : context.tr('بحث الأصناف', 'Search items'),
        hint: context.tr(
          'بحث باسم الصنف أو الكود...',
          'Search by item name or code...',
        ),
        icon: AppIcons.search,
        suffixIcon: ValueListenableBuilder<TextEditingValue>(
          valueListenable: searchController,
          builder: (context, value, _) {
            if (value.text.isEmpty) return const SizedBox.shrink();
            return IconButton(
              tooltip: context.tr('مسح البحث', 'Clear search'),
              icon: Icon(
                AppIcons.close,
                size: 18,
                color: semantic.textSecondary,
              ),
              onPressed: () {
                searchController.clear();
                onSearchChanged('');
              },
            );
          },
        ),
      ),
      onChanged: onSearchChanged,
    );

    return Container(
      padding: const EdgeInsets.fromLTRB(10, 12, 10, 10),
      decoration: BoxDecoration(
        color: semantic.cardBackground,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: semantic.cardBorder),
        boxShadow: AppShadows.subtle(Theme.of(context).brightness),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final textScale = MediaQuery.textScalerOf(context).scale(1);
          final singleRow = constraints.maxWidth >= 560 && textScale <= 1.35;

          if (singleRow) {
            return Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(flex: 2, child: barcodeField),
                const SizedBox(width: 6),
                cameraButton,
                const SizedBox(width: 8),
                Expanded(flex: 3, child: searchField),
              ],
            );
          }

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(child: barcodeField),
                  const SizedBox(width: 6),
                  cameraButton,
                ],
              ),
              const SizedBox(height: 10),
              searchField,
            ],
          );
        },
      ),
    );
  }
}
