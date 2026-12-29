import 'package:material_ui/material_ui.dart';

import '../../app/app_strings.dart';
import '../../app/app_theme.dart';
import '../design/app_colors.dart';
import '../design/app_icons.dart';
import '../design/design_tokens.dart';

/// Pill-style search field with clear button; the standard search box for
/// list screens.
class SearchField extends StatefulWidget {
  final String hintText;
  final ValueChanged<String> onChanged;
  final TextEditingController? controller;

  const SearchField({
    super.key,
    required this.hintText,
    required this.onChanged,
    this.controller,
  });

  @override
  State<SearchField> createState() => _SearchFieldState();
}

class _SearchFieldState extends State<SearchField> {
  TextEditingController? _internalController;

  TextEditingController get _effectiveController =>
      widget.controller ?? (_internalController ??= TextEditingController());

  @override
  void dispose() {
    _internalController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final semantic = AppSemanticColors.of(context);
    final brightness = Theme.of(context).brightness;
    final focusColor = brightness == Brightness.light
        ? AppTheme.emeraldAction
        : AppTheme.emeraldDark;

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: AppRadius.pill,
        boxShadow: AppShadows.subtle(brightness),
      ),
      child: TextField(
        controller: _effectiveController,
        onChanged: widget.onChanged,
        decoration: InputDecoration(
          filled: true,
          fillColor: semantic.cardBackground,
          hintText: widget.hintText,
          prefixIcon: const Icon(AppIcons.search, size: 20),
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.lg,
            vertical: 12,
          ),
          border: OutlineInputBorder(
            borderRadius: AppRadius.pill,
            borderSide: BorderSide(color: semantic.cardBorder),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: AppRadius.pill,
            borderSide: BorderSide(color: semantic.cardBorder),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: AppRadius.pill,
            borderSide: BorderSide(color: focusColor, width: 1.8),
          ),
          suffixIcon: ValueListenableBuilder<TextEditingValue>(
            valueListenable: _effectiveController,
            builder: (context, value, _) {
              if (value.text.isEmpty) return const SizedBox.shrink();
              return IconButton(
                tooltip: context.tr('مسح البحث', 'Clear search'),
                icon: Icon(
                  AppIcons.close,
                  size: 16,
                  color: semantic.textSecondary,
                ),
                onPressed: () {
                  _effectiveController.clear();
                  widget.onChanged('');
                },
              );
            },
          ),
        ),
      ),
    );
  }
}
