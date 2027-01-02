import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../app/app_strings.dart';
import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/app_tone.dart';
import '../../../../core/design/design_tokens.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/ui/app_card.dart';
import '../../../../core/ui/loading_view.dart';
import '../../../../core/ui/page_layout.dart';
import '../../../../core/ui/search_field.dart';
import '../../../../core/ui/state_views.dart';
import '../../../../core/ui/status_pill.dart';
import '../../../auth/domain/models/app_capability.dart';
import '../../../auth/domain/services/staff_access_authorizer.dart';
import '../../../auth/domain/services/staff_auth_service.dart';
import '../../data/user_guide_loader.dart';
import '../../domain/models/user_guide_models.dart';

class UserGuideScreen extends StatefulWidget {
  const UserGuideScreen({super.key, this.loader});

  final UserGuideLoader? loader;

  @override
  State<UserGuideScreen> createState() => _UserGuideScreenState();
}

class _UserGuideScreenState extends State<UserGuideScreen> {
  final TextEditingController _searchController = TextEditingController();
  late final UserGuideLoader _loader = widget.loader ?? UserGuideLoader();

  UserGuideDocument? _document;
  String? _error;
  bool _loading = true;
  String _query = '';
  String? _selectedChapterId; // null = all, '_faq' = FAQ only

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final doc = await _loader.load();
      if (!mounted) return;
      setState(() {
        _document = doc;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  void _resetFilters() {
    _searchController.clear();
    setState(() {
      _query = '';
      _selectedChapterId = null;
    });
  }

  bool _canOpenRoute(String? route, String? capabilityName) {
    if (route == null || route.isEmpty) return false;
    if (GoRouter.maybeOf(context) == null) return false;
    if (capabilityName == null || capabilityName.isEmpty) return true;
    if (!getIt.isRegistered<StaffAuthService>() ||
        !getIt.isRegistered<StaffAccessAuthorizer>()) {
      return true;
    }
    final auth = getIt<StaffAuthService>();
    final session = auth.activeSession;
    if (auth.isLocked || session == null) return true;
    final cap = AppCapability.values
        .where((c) => c.name == capabilityName)
        .firstOrNull;
    if (cap == null) return false;
    return getIt<StaffAccessAuthorizer>().canAccess(
      cap,
      branchId: session.branchId,
    );
  }

  IconData _chapterIcon(String key) => switch (key) {
    'home' => AppIcons.home,
    'settings' => AppIcons.settings,
    'products' => AppIcons.products,
    'pointOfSale' => AppIcons.pointOfSale,
    'shifts' => AppIcons.shifts,
    'customers' => AppIcons.customers,
    'purchases' => AppIcons.purchases,
    'inventory' => AppIcons.inventory,
    'manufacturing' => AppIcons.calculate,
    'reports' => AppIcons.reports,
    'staff' => AppIcons.staff,
    'owner' => AppIcons.owner,
    _ => AppIcons.help,
  };

  void _openZoomDialog(UserGuideSection section, bool isEnglish) {
    showDialog<void>(
      context: context,
      barrierColor: Colors.black87,
      builder: (dialogContext) => Dialog(
        key: const Key('user-guide-zoom-dialog'),
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    section.localizedTitle(isEnglish),
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                      fontSize: 15,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                IconButton(
                  tooltip: dialogContext.tr('إغلاق', 'Close'),
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  icon: const Icon(AppIcons.close, color: Colors.white),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Flexible(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(AppRadius.md),
                child: ColoredBox(
                  color: Colors.white,
                  child: InteractiveViewer(
                    minScale: 1,
                    maxScale: 4,
                    child: Image.asset(
                      section.assetPath,
                      fit: BoxFit.contain,
                      errorBuilder: (_, _, _) => const SizedBox(
                        height: 220,
                        child: Center(child: Icon(AppIcons.help, size: 48)),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final isEnglish = strings.isEnglish;
    final semantic = AppSemanticColors.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(strings.tr('دليل الاستخدام', 'User Guide')),
        actions: [
          if (_document != null)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 12),
              child: Center(
                child: StatusPill(
                  label: 'v${_document!.version}',
                  tone: AppTone.success,
                ),
              ),
            ),
        ],
      ),
      body: _loading
          ? const LoadingView()
          : _error != null || _document == null
          ? ErrorStateView(
              message: strings.tr(
                'تعذر تحميل دليل الاستخدام: ${_error ?? ''}',
                'Could not load user guide: ${_error ?? ''}',
              ),
              onRetry: _load,
            )
          : LayoutBuilder(
              builder: (context, constraints) {
                final isWide = constraints.maxWidth >= 900;
                final doc = _document!;
                final filteredChapters = _filterChapters(doc);
                final filteredFaqs = _filterFaqs(doc);

                final content = _buildContent(
                  context,
                  doc: doc,
                  filteredChapters: filteredChapters,
                  filteredFaqs: filteredFaqs,
                  isEnglish: isEnglish,
                  semantic: semantic,
                );

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.lg,
                        AppSpacing.md,
                        AppSpacing.lg,
                        AppSpacing.md,
                      ),
                      decoration: BoxDecoration(
                        color: semantic.cardBackground,
                        border: Border(
                          bottom: BorderSide(color: semantic.gridDivider),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SearchField(
                            key: const Key('user-guide-search-field'),
                            controller: _searchController,
                            hintText: strings.tr(
                              'ابحث في الدليل (بيع، وردية، مرتجع، تصنيع)...',
                              'Search guide (sale, shift, return, BOM)...',
                            ),
                            onChanged: (value) =>
                                setState(() => _query = value),
                          ),
                          if (!isWide) ...[
                            const SizedBox(height: AppSpacing.sm),
                            _buildChapterChips(doc, isEnglish),
                          ],
                        ],
                      ),
                    ),
                    Expanded(
                      child: isWide
                          ? Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                SizedBox(
                                  width: 270,
                                  child: _buildChapterRail(
                                    doc,
                                    isEnglish,
                                    semantic,
                                  ),
                                ),
                                VerticalDivider(
                                  width: 1,
                                  color: semantic.gridDivider,
                                ),
                                Expanded(child: content),
                              ],
                            )
                          : content,
                    ),
                  ],
                );
              },
            ),
    );
  }

  List<({UserGuideChapter chapter, List<UserGuideSection> sections})>
  _filterChapters(UserGuideDocument doc) {
    if (_selectedChapterId == '_faq') return const [];
    final results =
        <({UserGuideChapter chapter, List<UserGuideSection> sections})>[];
    for (final chapter in doc.chapters) {
      if (_selectedChapterId != null && chapter.id != _selectedChapterId) {
        continue;
      }
      final matches = chapter.sections
          .where((s) => s.matchesQuery(_query, chapter.titleAr, chapter.titleEn))
          .toList(growable: false);
      if (matches.isNotEmpty) {
        results.add((chapter: chapter, sections: matches));
      }
    }
    return results;
  }

  List<UserGuideFaq> _filterFaqs(UserGuideDocument doc) {
    if (_selectedChapterId != null && _selectedChapterId != '_faq') {
      return const [];
    }
    return doc.faq
        .where((item) => item.matchesQuery(_query))
        .toList(growable: false);
  }

  Widget _buildChapterChips(UserGuideDocument doc, bool isEnglish) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          ChoiceChip(
            label: Text(context.tr('الكل', 'All')),
            selected: _selectedChapterId == null,
            onSelected: (_) => setState(() => _selectedChapterId = null),
          ),
          const SizedBox(width: 6),
          for (final ch in doc.chapters) ...[
            ChoiceChip(
              label: Text('${ch.number}. ${ch.localizedTitle(isEnglish)}'),
              selected: _selectedChapterId == ch.id,
              onSelected: (_) => setState(() => _selectedChapterId = ch.id),
            ),
            const SizedBox(width: 6),
          ],
          ChoiceChip(
            label: Text(context.tr('أسئلة شائعة', 'FAQ')),
            selected: _selectedChapterId == '_faq',
            onSelected: (_) => setState(() => _selectedChapterId = '_faq'),
          ),
        ],
      ),
    );
  }

  Widget _buildChapterRail(
    UserGuideDocument doc,
    bool isEnglish,
    AppSemanticColors semantic,
  ) {
    Widget railTile({
      required String label,
      required IconData icon,
      required bool selected,
      required VoidCallback onTap,
      String? count,
    }) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
        child: Material(
          color: selected ? semantic.successContainer : Colors.transparent,
          borderRadius: BorderRadius.circular(AppRadius.md),
          child: InkWell(
            borderRadius: BorderRadius.circular(AppRadius.md),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                children: [
                  Icon(
                    icon,
                    size: 18,
                    color: selected ? semantic.success : semantic.textSecondary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: selected
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: selected
                            ? semantic.successOnContainer
                            : semantic.textPrimary,
                      ),
                    ),
                  ),
                  if (count != null) ...[
                    const SizedBox(width: 6),
                    Text(
                      count,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: semantic.textSecondary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      color: semantic.surfaceSubtle,
      child: ListView(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
        children: [
          railTile(
            label: context.tr('كل الفصول', 'All Chapters'),
            icon: AppIcons.help,
            selected: _selectedChapterId == null,
            count: '${doc.totalSections}',
            onTap: () => setState(() => _selectedChapterId = null),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Divider(height: 1),
          ),
          for (final ch in doc.chapters)
            railTile(
              label: '${ch.number}. ${ch.localizedTitle(isEnglish)}',
              icon: _chapterIcon(ch.icon),
              selected: _selectedChapterId == ch.id,
              count: '${ch.sections.length}',
              onTap: () => setState(() => _selectedChapterId = ch.id),
            ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Divider(height: 1),
          ),
          railTile(
            label: context.tr('الأسئلة الشائعة', 'FAQ'),
            icon: AppIcons.info,
            selected: _selectedChapterId == '_faq',
            count: '${doc.faq.length}',
            onTap: () => setState(() => _selectedChapterId = '_faq'),
          ),
        ],
      ),
    );
  }

  Widget _buildContent(
    BuildContext context, {
    required UserGuideDocument doc,
    required List<({UserGuideChapter chapter, List<UserGuideSection> sections})>
    filteredChapters,
    required List<UserGuideFaq> filteredFaqs,
    required bool isEnglish,
    required AppSemanticColors semantic,
  }) {
    if (filteredChapters.isEmpty && filteredFaqs.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.xl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(AppIcons.search, size: 48, color: semantic.textFaint),
              const SizedBox(height: AppSpacing.md),
              Text(
                context.tr(
                  'لا توجد نتائج مطابقة للبحث',
                  'No matching guide entries found',
                ),
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                context.tr(
                  'جرّب كلمة أخرى مثل بيع أو مخزون أو وردية أو تصنيع',
                  'Try another keyword such as sale, stock, shift, or BOM',
                ),
                style: TextStyle(color: semantic.textSecondary),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: AppSpacing.lg),
              OutlinedButton.icon(
                key: const Key('user-guide-reset-button'),
                onPressed: _resetFilters,
                icon: const Icon(AppIcons.refresh, size: 18),
                label: Text(context.tr('عرض كل الدليل', 'Show All')),
              ),
            ],
          ),
        ),
      );
    }

    return SingleChildScrollView(
      child: PageContainer(
        maxWidth: 960,
        child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_selectedChapterId == null && _query.trim().isEmpty) ...[
            _buildIntroBanner(doc, isEnglish, semantic),
            const SizedBox(height: AppSpacing.lg),
          ],
          for (final entry in filteredChapters) ...[
            _buildChapterHeader(entry.chapter, isEnglish, semantic),
            const SizedBox(height: AppSpacing.sm),
            for (final section in entry.sections) ...[
              _buildSectionCard(entry.chapter, section, isEnglish, semantic),
              const SizedBox(height: AppSpacing.md),
            ],
            const SizedBox(height: AppSpacing.md),
          ],
          if (filteredFaqs.isNotEmpty) ...[
            Text(
              context.tr('الأسئلة الشائعة', 'Frequently Asked Questions'),
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: AppSpacing.sm),
            AppCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  for (var i = 0; i < filteredFaqs.length; i++) ...[
                    if (i > 0) Divider(height: 1, color: semantic.gridDivider),
                    ExpansionTile(
                      title: Text(
                        filteredFaqs[i].localizedQuestion(isEnglish),
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
                        ),
                      ),
                      childrenPadding: const EdgeInsets.fromLTRB(
                        AppSpacing.lg,
                        0,
                        AppSpacing.lg,
                        AppSpacing.md,
                      ),
                      expandedCrossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          filteredFaqs[i].localizedAnswer(isEnglish),
                          style: TextStyle(
                            color: semantic.textSecondary,
                            fontSize: 13.5,
                            height: 1.55,
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
      ),
    );
  }

  Widget _buildIntroBanner(
    UserGuideDocument doc,
    bool isEnglish,
    AppSemanticColors semantic,
  ) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              StatusPill(
                label: isEnglish
                    ? '${doc.chapters.length} Chapters'
                    : '${doc.chapters.length} فصلاً',
                tone: AppTone.success,
              ),
              StatusPill(
                label: isEnglish
                    ? '${doc.totalSections} Screens'
                    : '${doc.totalSections} شاشة',
                tone: AppTone.info,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            doc.localizedTitle(isEnglish),
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 4),
          Text(
            doc.localizedSubtitle(isEnglish),
            style: TextStyle(
              fontSize: 13.5,
              color: semantic.textSecondary,
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildChapterHeader(
    UserGuideChapter chapter,
    bool isEnglish,
    AppSemanticColors semantic,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.lg,
        vertical: AppSpacing.md,
      ),
      decoration: BoxDecoration(
        color: semantic.successContainer,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: semantic.success.withValues(alpha: 0.25)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(_chapterIcon(chapter.icon), color: semantic.success, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isEnglish
                      ? 'Chapter ${chapter.number}: ${chapter.localizedTitle(true)}'
                      : 'الفصل ${chapter.number}: ${chapter.localizedTitle(false)}',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: semantic.successOnContainer,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  chapter.localizedSummary(isEnglish),
                  style: TextStyle(
                    fontSize: 12.5,
                    color: semantic.successOnContainer.withValues(alpha: 0.88),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionCard(
    UserGuideChapter chapter,
    UserGuideSection section,
    bool isEnglish,
    AppSemanticColors semantic,
  ) {
    final steps = section.localizedSteps(isEnglish);
    final tip = section.localizedTip(isEnglish);
    final canOpen = _canOpenRoute(section.route, section.capability);

    return AppCard(
      key: Key('guide-section-${section.id}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            section.localizedTitle(isEnglish),
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 4),
          Text(
            section.localizedSummary(isEnglish),
            style: TextStyle(
              fontSize: 13.5,
              color: semantic.textSecondary,
              height: 1.45,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: section.isDesktopFrame ? 760 : 250,
              ),
              child: Material(
                color: semantic.innerTile,
                borderRadius: BorderRadius.circular(AppRadius.md),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  key: Key('guide-screenshot-${section.id}'),
                  onTap: () => _openZoomDialog(section, isEnglish),
                  child: Stack(
                    alignment: AlignmentDirectional.bottomEnd,
                    children: [
                      AspectRatio(
                        aspectRatio: section.isDesktopFrame ? 16 / 10 : 9 / 19.5,
                        child: Image.asset(
                          section.assetPath,
                          fit: BoxFit.contain,
                          errorBuilder: (_, _, _) => Center(
                            child: Icon(
                              AppIcons.help,
                              size: 40,
                              color: semantic.textFaint,
                            ),
                          ),
                        ),
                      ),
                      Container(
                        margin: const EdgeInsets.all(8),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.68),
                          borderRadius: AppRadius.pill,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              AppIcons.search,
                              size: 13,
                              color: Colors.white,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              context.tr('تكبير', 'Zoom'),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          for (var i = 0; i < steps.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 7),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 22,
                    height: 22,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: semantic.successContainer,
                      shape: BoxShape.circle,
                    ),
                    child: Text(
                      '${i + 1}',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        color: semantic.successOnContainer,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      steps[i],
                      style: const TextStyle(fontSize: 13.5, height: 1.45),
                    ),
                  ),
                ],
              ),
            ),
          if (tip != null && tip.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.xs),
            Container(
              padding: const EdgeInsets.all(AppSpacing.md),
              decoration: BoxDecoration(
                color: semantic.warningContainer,
                borderRadius: BorderRadius.circular(AppRadius.sm),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    AppIcons.info,
                    size: 18,
                    color: semantic.warning,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      tip,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: semantic.textPrimary,
                        height: 1.45,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (canOpen) ...[
            const SizedBox(height: AppSpacing.md),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: OutlinedButton.icon(
                onPressed: () => context.push(section.route!),
                icon: const Icon(AppIcons.chevronForward, size: 16),
                label: Text(
                  context.tr('افتح هذه الشاشة', 'Open Screen'),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
