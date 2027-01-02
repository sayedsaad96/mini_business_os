import 'opportunities_view.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/app_strings.dart';
import '../../../../app/locale_cubit.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/design_tokens.dart';
import '../../../activation/domain/repositories/activation_repository.dart';
import '../../../auth/presentation/cubit/staff_auth_cubit.dart';
import '../../../auth/presentation/dialogs/staff_switch_dialog.dart';
import '../../../auth/presentation/widgets/active_staff_badge.dart';
import '../cubit/decision_inbox_cubit.dart';
import '../cubit/decision_inbox_state.dart';
import '../cubit/owner_pulse_cubit.dart';
import '../cubit/owner_pulse_state.dart';
import 'app_mode_switcher.dart';
import 'data_freshness_badge.dart';
import 'decision_inbox_view.dart';
import 'owner_branches_view.dart';
import 'owner_desktop_details_section.dart';
import 'owner_manufacturing_card.dart';
import 'owner_pulse_view.dart';
import '../../../sales/domain/repositories/sale_repository.dart';
import '../../../sync/domain/models/operator_control_models.dart';
import '../../../sync/domain/services/operator_control_service.dart';

class OwnerShellScreen extends StatelessWidget {
  final String? businessName;
  final int initialTab;
  final String? merchantId;
  final String? decisionBranchId;
  final bool? isOwnerOnlyDevice;

  const OwnerShellScreen({
    super.key,
    this.businessName,
    this.initialTab = 0,
    this.merchantId,
    this.decisionBranchId,
    this.isOwnerOnlyDevice,
  });

  @override
  Widget build(BuildContext context) {
    OwnerPulseCubit? existingPulse;
    DecisionInboxCubit? existingInbox;
    try {
      existingPulse = context.read<OwnerPulseCubit>();
    } catch (_) {}
    try {
      existingInbox = context.read<DecisionInboxCubit>();
    } catch (_) {}

    if (existingPulse != null && existingInbox != null) {
      return _OwnerShellView(
        businessName: businessName,
        initialTab: initialTab,
        merchantId: merchantId,
        decisionBranchId: decisionBranchId,
        isOwnerOnlyDevice: isOwnerOnlyDevice,
      );
    }

    return MultiBlocProvider(
      providers: [
        if (existingPulse != null)
          BlocProvider<OwnerPulseCubit>.value(value: existingPulse)
        else
          BlocProvider<OwnerPulseCubit>(
            create: (_) =>
                getIt<OwnerPulseCubit>(param1: merchantId)..loadMetrics(),
          ),
        if (existingInbox != null)
          BlocProvider<DecisionInboxCubit>.value(value: existingInbox)
        else
          BlocProvider<DecisionInboxCubit>(
            create: (_) => getIt<DecisionInboxCubit>(
              param1: merchantId,
              param2: isOwnerOnlyDevice == true ? null : decisionBranchId,
            )..loadDecisions(),
          ),
      ],
      child: _OwnerShellView(
        businessName: businessName,
        initialTab: initialTab,
        merchantId: merchantId,
        decisionBranchId: decisionBranchId,
        isOwnerOnlyDevice: isOwnerOnlyDevice,
      ),
    );
  }
}

class _OwnerShellView extends StatefulWidget {
  final String? businessName;
  final int initialTab;
  final String? merchantId;
  final String? decisionBranchId;
  final bool? isOwnerOnlyDevice;

  const _OwnerShellView({
    this.businessName,
    this.initialTab = 0,
    this.merchantId,
    this.decisionBranchId,
    this.isOwnerOnlyDevice,
  });

  @override
  State<_OwnerShellView> createState() => _OwnerShellViewState();
}

class _OwnerShellViewState extends State<_OwnerShellView> {
  late int _currentIndex;
  String? _loadedBusinessName;
  bool _resolvedOwnerOnly = false;
  int _refreshTick = 0;
  Set<String>? _seenPendingIds;

  bool get _isOwnerOnly => widget.isOwnerOnlyDevice ?? _resolvedOwnerOnly;

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialTab;
    _fetchBusinessName();
    _resolveOwnerDeviceFlag();
    if (getIt.isRegistered<OperatorControlService>()) {
      getIt<OperatorControlService>().track(
        TelemetryEventNames.ownerDashboardViewed,
      );
    }
  }

  Future<void> _resolveOwnerDeviceFlag() async {
    if (widget.isOwnerOnlyDevice != null ||
        !getIt.isRegistered<ActivationRepository>()) {
      return;
    }
    try {
      final ownerOnly = await getIt<ActivationRepository>().isOwnerOnlyDevice();
      if (mounted && ownerOnly != _resolvedOwnerOnly) {
        setState(() => _resolvedOwnerOnly = ownerOnly);
      }
    } catch (_) {}
  }

  void _handleRefresh(BuildContext context) {
    setState(() => _refreshTick++);
    context.read<OwnerPulseCubit>().refresh();
    context.read<DecisionInboxCubit>().loadDecisions();
  }

  Future<void> _fetchBusinessName() async {
    if (widget.businessName != null) return;
    try {
      final merchant = await getIt<ActivationRepository>().getActiveMerchant();
      if (merchant != null && mounted) {
        setState(() {
          _loadedBusinessName = merchant.businessName;
        });
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final semantic = AppSemanticColors.of(context);
    final strings = context.l10n;
    final width = MediaQuery.of(context).size.width;
    final textScale = MediaQuery.textScalerOf(context).scale(1);
    final isDesktop = width >= 800;
    final isMobile = width < 600;
    final isUltraNarrow = width < 380;
    final showFullStaffBadge = width >= 960;
    final displayName =
        widget.businessName ?? _loadedBusinessName ?? 'Mini Business OS';

    Widget languageToggle() => getIt.isRegistered<LocaleCubit>()
        ? Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: Tooltip(
              message: strings.languageToggleTooltip,
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  key: const Key('owner-language-toggle-button'),
                  borderRadius: AppRadius.pill,
                  onTap: () => getIt<LocaleCubit>().toggle(),
                  child: Container(
                    padding: EdgeInsets.symmetric(
                      horizontal: isUltraNarrow ? 6 : 10,
                      vertical: isUltraNarrow ? 4 : 6,
                    ),
                    decoration: BoxDecoration(
                      color: semantic.cardBackground,
                      borderRadius: AppRadius.pill,
                      border: Border.all(color: semantic.cardBorder),
                    ),
                    child: Text(
                      strings.languageToggleLabel,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: isUltraNarrow ? 11 : 12,
                        color: semantic.textPrimary,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          )
        : const SizedBox.shrink();

    return BlocListener<DecisionInboxCubit, DecisionInboxState>(
      listener: (context, state) {
        if (state.status != DecisionInboxStatus.loaded) return;
        final currentIds = state.pendingDecisions.map((d) => d.id).toSet();
        final previous = _seenPendingIds;
        _seenPendingIds = currentIds;
        if (previous == null) return;
        if (currentIds.any((id) => !previous.contains(id)) && mounted) {
          ScaffoldMessenger.maybeOf(context)?.showSnackBar(
            SnackBar(
              content: Text(
                strings.tr(
                  'وصل طلب موافقة جديد',
                  'New approval request received',
                ),
              ),
              action: SnackBarAction(
                label: strings.tr('عرض', 'View'),
                onPressed: () {
                  if (mounted) {
                    setState(() => _currentIndex = 1);
                  }
                },
              ),
            ),
          );
        }
      },
      child: Scaffold(
      appBar: AppBar(
        titleSpacing: isUltraNarrow ? 8 : 16,
        title: Row(
          children: [
            if (!isUltraNarrow) ...[
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: semantic.successContainer,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  AppIcons.owner,
                  size: 18,
                  color: semantic.success,
                ),
              ),
              const SizedBox(width: 10),
            ],
            Expanded(
              child: Text(
                displayName,
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: isUltraNarrow ? 14 : 16,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        actions: [
          if (!isUltraNarrow)
            BlocBuilder<OwnerPulseCubit, OwnerPulseState>(
              builder: (context, state) {
                final freshness = state.metrics?.freshness;
                if (freshness == null) return const SizedBox.shrink();
                return Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: 8,
                    horizontal: 4,
                  ),
                  child: DataFreshnessBadge(
                    freshness: freshness,
                    isRefreshing: state.isRefreshing,
                    onRefresh: () => _handleRefresh(context),
                  ),
                );
              },
            ),
          if (textScale <= 1.3) languageToggle(),
          if (!isMobile)
            IconButton(
              key: const Key('owner-user-guide-button'),
              tooltip: strings.tr('دليل الاستخدام', 'User Guide'),
              icon: const Icon(AppIcons.help, size: 20),
              onPressed: () {
                final router = GoRouter.maybeOf(context);
                if (router != null) {
                  router.push('/help');
                }
              },
            ),
          if (widget.merchantId != null &&
              getIt.isRegistered<StaffAuthCubit>()) ...[
            if (showFullStaffBadge)
              Padding(
                padding: const EdgeInsets.symmetric(
                  vertical: 8,
                  horizontal: 4,
                ),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 280),
                  child: ActiveStaffBadge(
                    merchantId: widget.merchantId!,
                    branchId: widget.decisionBranchId,
                  ),
                ),
              )
            else
              IconButton(
                key: const Key('owner-staff-switch-btn'),
                tooltip: strings.switchUser,
                visualDensity: isUltraNarrow ? VisualDensity.compact : null,
                padding: isUltraNarrow ? const EdgeInsets.all(6) : null,
                constraints: isUltraNarrow
                    ? const BoxConstraints(minWidth: 34, minHeight: 34)
                    : null,
                icon: Icon(AppIcons.exchange, size: isUltraNarrow ? 18 : 22),
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => BlocProvider.value(
                    value: getIt<StaffAuthCubit>(),
                    child: StaffSwitchDialog(
                      merchantId: widget.merchantId!,
                      branchId: widget.decisionBranchId,
                    ),
                  ),
                ),
              ),
          ],
          Padding(
            padding: EdgeInsetsDirectional.only(
              top: 8,
              bottom: 8,
              start: isUltraNarrow ? 2 : 4,
              end: isUltraNarrow ? 6 : 12,
            ),
            child: _isOwnerOnly
                ? Container(
                    key: const Key('owner-device-mode-badge'),
                    padding: EdgeInsets.symmetric(
                      horizontal: isMobile ? 8 : 12,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: semantic.successContainer,
                      borderRadius: AppRadius.pill,
                      border: Border.all(
                        color: semantic.success.withValues(alpha: 0.25),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(AppIcons.owner, size: 15, color: semantic.success),
                        if (!isMobile) ...[
                          const SizedBox(width: 6),
                          Text(
                            strings.tr('جهاز المالك', 'Owner Device'),
                            style: TextStyle(
                              color: semantic.successOnContainer,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ],
                    ),
                  )
                : AppModeSwitcher(isOwnerMode: true, compact: isMobile),
          ),
        ],
      ),
      body: isDesktop
          ? _buildDesktopLayout(showFreshness: isUltraNarrow)
          : _buildMobileLayout(showFreshness: isUltraNarrow),
      bottomNavigationBar: isDesktop ? null : _buildBottomNavBar(semantic),
      ),
    );
  }

  Widget _buildContextBar(BuildContext context, {required bool showFreshness}) {
    final semantic = AppSemanticColors.of(context);
    final strings = context.l10n;
    return BlocBuilder<OwnerPulseCubit, OwnerPulseState>(
      builder: (context, state) {
        final freshness = state.metrics?.freshness;
        final selectedBranchId = state.selectedBranchId;
        final showBadge = showFreshness && freshness != null;
        if (!showBadge && selectedBranchId == null) {
          return const SizedBox.shrink();
        }
        String? branchName;
        if (selectedBranchId != null) {
          for (final b in state.metrics?.branchSummaries ?? const []) {
            if (b.branchId == selectedBranchId) {
              branchName = b.branchName;
              break;
            }
          }
          branchName ??= selectedBranchId;
        }
        return Container(
          key: const Key('owner-context-bar'),
          width: double.infinity,
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.lg,
            vertical: AppSpacing.sm,
          ),
          decoration: BoxDecoration(
            color: semantic.surfaceSubtle,
            border: Border(bottom: BorderSide(color: semantic.gridDivider)),
          ),
          child: Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              if (showBadge)
                DataFreshnessBadge(
                  freshness: freshness,
                  isRefreshing: state.isRefreshing,
                  onRefresh: () => _handleRefresh(context),
                ),
              if (selectedBranchId != null)
                Wrap(
                  spacing: AppSpacing.xs,
                  runSpacing: AppSpacing.xs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Container(
                      key: const Key('owner-active-branch-scope'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: semantic.infoContainer,
                        borderRadius: AppRadius.pill,
                        border: Border.all(
                          color: semantic.info.withValues(alpha: 0.25),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            AppIcons.branch,
                            size: 14,
                            color: semantic.infoOnContainer,
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              strings.tr(
                                'الفرع: $branchName',
                                'Branch: $branchName',
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: semantic.infoOnContainer,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    TextButton(
                      key: const Key('owner-clear-branch-scope'),
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                      ),
                      onPressed: () =>
                          context.read<OwnerPulseCubit>().selectBranch(null),
                      child: Text(strings.tr('كل الفروع', 'All Branches')),
                    ),
                  ],
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildMobileLayout({required bool showFreshness}) {
    return Column(
      children: [
        _buildContextBar(context, showFreshness: showFreshness),
        Expanded(child: _buildCurrentView(isDesktop: false)),
      ],
    );
  }

  Widget _buildDesktopLayout({required bool showFreshness}) {
    final semantic = AppSemanticColors.of(context);
    final strings = context.l10n;
    return Row(
      children: [
        BlocBuilder<DecisionInboxCubit, DecisionInboxState>(
          builder: (context, state) {
            final pendingCount = state.pendingDecisions.length;

            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 0),
              child: NavigationRail(
                backgroundColor: semantic.surfaceSubtle,
                selectedIndex: _currentIndex,
                onDestinationSelected: (index) {
                  setState(() {
                    _currentIndex = index;
                  });
                },
                labelType: NavigationRailLabelType.all,
                destinations: [
                  NavigationRailDestination(
                    icon: const Icon(AppIcons.reports),
                    selectedIcon: const Icon(AppIcons.reports),
                    label: Text(strings.tr('نبض المالك', 'Owner Pulse')),
                  ),
                  NavigationRailDestination(
                    icon: Badge(
                      isLabelVisible: pendingCount > 0,
                      label: Text('$pendingCount'),
                      child: const Icon(AppIcons.audit),
                    ),
                    selectedIcon: Badge(
                      isLabelVisible: pendingCount > 0,
                      label: Text('$pendingCount'),
                      child: const Icon(AppIcons.audit),
                    ),
                    label: Text(strings.decisionInboxTitle),
                  ),
                  NavigationRailDestination(
                    icon: const Icon(AppIcons.branch),
                    selectedIcon: const Icon(AppIcons.branch),
                    label: Text(strings.tr('الفروع', 'Branches')),
                  ),
                ],
              ),
            );
          },
        ),
        VerticalDivider(thickness: 1, width: 1, color: semantic.gridDivider),
        Expanded(
          child: Column(
            children: [
              _buildContextBar(context, showFreshness: showFreshness),
              Expanded(child: _buildCurrentView(isDesktop: true)),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildBottomNavBar(AppSemanticColors semantic) {
    final strings = context.l10n;
    return BlocBuilder<DecisionInboxCubit, DecisionInboxState>(
      builder: (context, state) {
        final pendingCount = state.pendingDecisions.length;

        return DecoratedBox(
          decoration: BoxDecoration(
            color: semantic.cardBackground,
            border: Border(top: BorderSide(color: semantic.gridDivider)),
            boxShadow: AppShadows.subtle(Theme.of(context).brightness),
          ),
          child: BottomNavigationBar(
            backgroundColor: Colors.transparent,
            elevation: 0,
            currentIndex: _currentIndex,
            onTap: (index) {
              setState(() {
                _currentIndex = index;
              });
            },
            selectedItemColor: semantic.success,
            unselectedItemColor: semantic.textSecondary,
            items: [
              BottomNavigationBarItem(
                icon: const Icon(AppIcons.reports),
                activeIcon: const Icon(AppIcons.reports),
                label: strings.tr('نبض المالك', 'Owner Pulse'),
              ),
              BottomNavigationBarItem(
                icon: Badge(
                  isLabelVisible: pendingCount > 0,
                  label: Text('$pendingCount'),
                  child: const Icon(AppIcons.audit),
                ),
                activeIcon: Badge(
                  isLabelVisible: pendingCount > 0,
                  label: Text('$pendingCount'),
                  child: const Icon(AppIcons.audit),
                ),
                label: strings.decisionInboxTitle,
              ),
              BottomNavigationBarItem(
                icon: const Icon(AppIcons.branch),
                activeIcon: const Icon(AppIcons.branch),
                label: strings.tr('الفروع', 'Branches'),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildCurrentView({required bool isDesktop}) {
    switch (_currentIndex) {
      case 0:
        return BlocBuilder<OwnerPulseCubit, OwnerPulseState>(
          builder: (context, pulseState) {
            final showDesktopDetails =
                isDesktop &&
                !_isOwnerOnly &&
                widget.merchantId != null &&
                getIt.isRegistered<SaleRepository>();
            return OwnerPulseView(
              tools: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const OwnerTools(),
                  if (widget.merchantId != null)
                    OwnerManufacturingCard(
                      merchantId: widget.merchantId!,
                      branchId:
                          pulseState.selectedBranchId ?? widget.decisionBranchId,
                      isOwnerOnly: _isOwnerOnly,
                      refreshTick: _refreshTick,
                    ),
                ],
              ),
              desktopDetails: showDesktopDetails
                  ? OwnerDesktopDetailsSection(
                      merchantId: widget.merchantId!,
                      branchId:
                          pulseState.selectedBranchId ?? widget.decisionBranchId,
                      refreshTick: _refreshTick,
                    )
                  : null,
              onTapDecisions: () {
                setState(() {
                  _currentIndex = 1;
                });
              },
            );
          },
        );
      case 1:
        return const DecisionInboxView();
      case 2:
        return BlocBuilder<OwnerPulseCubit, OwnerPulseState>(
          builder: (context, state) {
            return OwnerBranchesView(
              branches: state.metrics?.branchSummaries ?? [],
              onBranchSelected: (branchId) {
                context.read<OwnerPulseCubit>().selectBranch(branchId);
                setState(() {
                  _currentIndex = 0;
                });
              },
            );
          },
        );
      default:
        return const SizedBox.shrink();
    }
  }
}
