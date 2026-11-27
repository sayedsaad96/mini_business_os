import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../app/app_theme.dart';
import '../../../../core/di/injection.dart';
import '../../../activation/domain/repositories/activation_repository.dart';
import '../cubit/decision_inbox_cubit.dart';
import '../cubit/decision_inbox_state.dart';
import '../cubit/owner_pulse_cubit.dart';
import '../cubit/owner_pulse_state.dart';
import 'app_mode_switcher.dart';
import 'data_freshness_badge.dart';
import 'decision_inbox_view.dart';
import 'owner_branches_view.dart';
import 'owner_pulse_view.dart';

class OwnerShellScreen extends StatelessWidget {
  final String? businessName;
  final int initialTab;
  final String? merchantId;
  final String? decisionBranchId;

  const OwnerShellScreen({
    super.key,
    this.businessName,
    this.initialTab = 0,
    this.merchantId,
    this.decisionBranchId,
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
              param2: decisionBranchId,
            )..loadDecisions(),
          ),
      ],
      child: _OwnerShellView(
        businessName: businessName,
        initialTab: initialTab,
      ),
    );
  }
}

class _OwnerShellView extends StatefulWidget {
  final String? businessName;
  final int initialTab;

  const _OwnerShellView({this.businessName, this.initialTab = 0});

  @override
  State<_OwnerShellView> createState() => _OwnerShellViewState();
}

class _OwnerShellViewState extends State<_OwnerShellView> {
  late int _currentIndex;
  String? _loadedBusinessName;

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialTab;
    _fetchBusinessName();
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
    final isDesktop = MediaQuery.of(context).size.width >= 800;
    final isMobile = MediaQuery.of(context).size.width < 600;
    final displayName =
        widget.businessName ?? _loadedBusinessName ?? 'Mini Business OS';

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          titleSpacing: 12,
          title: Text(
            displayName,
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
            overflow: TextOverflow.ellipsis,
          ),
          actions: [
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
                    onRefresh: () => context.read<OwnerPulseCubit>().refresh(),
                  ),
                );
              },
            ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
              child: AppModeSwitcher(isOwnerMode: true, compact: isMobile),
            ),
          ],
        ),
        body: isDesktop ? _buildDesktopLayout() : _buildMobileLayout(),
        bottomNavigationBar: isDesktop ? null : _buildBottomNavBar(),
      ),
    );
  }

  Widget _buildMobileLayout() {
    return _buildCurrentView();
  }

  Widget _buildDesktopLayout() {
    return Row(
      children: [
        BlocBuilder<DecisionInboxCubit, DecisionInboxState>(
          builder: (context, state) {
            final pendingCount = state.pendingDecisions.length;

            return NavigationRail(
              selectedIndex: _currentIndex,
              onDestinationSelected: (index) {
                setState(() {
                  _currentIndex = index;
                });
              },
              labelType: NavigationRailLabelType.all,
              destinations: [
                const NavigationRailDestination(
                  icon: Icon(Icons.analytics_outlined),
                  selectedIcon: Icon(Icons.analytics_rounded),
                  label: Text('نبض المالك'),
                ),
                NavigationRailDestination(
                  icon: Badge(
                    isLabelVisible: pendingCount > 0,
                    label: Text('$pendingCount'),
                    child: const Icon(Icons.inbox_outlined),
                  ),
                  selectedIcon: Badge(
                    isLabelVisible: pendingCount > 0,
                    label: Text('$pendingCount'),
                    child: const Icon(Icons.inbox_rounded),
                  ),
                  label: const Text('صندوق القرارات'),
                ),
                const NavigationRailDestination(
                  icon: Icon(Icons.storefront_outlined),
                  selectedIcon: Icon(Icons.storefront_rounded),
                  label: Text('الفروع'),
                ),
              ],
            );
          },
        ),
        const VerticalDivider(thickness: 1, width: 1),
        Expanded(child: _buildCurrentView()),
      ],
    );
  }

  Widget _buildBottomNavBar() {
    return BlocBuilder<DecisionInboxCubit, DecisionInboxState>(
      builder: (context, state) {
        final pendingCount = state.pendingDecisions.length;

        return BottomNavigationBar(
          currentIndex: _currentIndex,
          onTap: (index) {
            setState(() {
              _currentIndex = index;
            });
          },
          selectedItemColor: AppTheme.slatePrimary,
          unselectedItemColor: Colors.grey.shade600,
          items: [
            const BottomNavigationBarItem(
              icon: Icon(Icons.analytics_outlined),
              activeIcon: Icon(Icons.analytics_rounded),
              label: 'نبض المالك',
            ),
            BottomNavigationBarItem(
              icon: Badge(
                isLabelVisible: pendingCount > 0,
                label: Text('$pendingCount'),
                child: const Icon(Icons.inbox_outlined),
              ),
              activeIcon: Badge(
                isLabelVisible: pendingCount > 0,
                label: Text('$pendingCount'),
                child: const Icon(Icons.inbox_rounded),
              ),
              label: 'صندوق القرارات',
            ),
            const BottomNavigationBarItem(
              icon: Icon(Icons.storefront_outlined),
              activeIcon: Icon(Icons.storefront_rounded),
              label: 'الفروع',
            ),
          ],
        );
      },
    );
  }

  Widget _buildCurrentView() {
    switch (_currentIndex) {
      case 0:
        return OwnerPulseView(
          onTapDecisions: () {
            setState(() {
              _currentIndex = 1;
            });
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
