import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../../app/app_strings.dart';
import '../../../../core/di/injection.dart';
import '../../../sync/domain/repositories/sync_repository.dart';
import '../../data/services/commercial_client.dart';
import '../../domain/repositories/activation_repository.dart';

/// Check on resume and periodically while foregrounded. A local deadline
/// is independent of reachability; the posting gate also checks every write.
class SubscriptionMonitor extends StatefulWidget {
  const SubscriptionMonitor({required this.child, super.key});
  final Widget child;
  @override
  State<SubscriptionMonitor> createState() => _SubscriptionMonitorState();
}

class _SubscriptionMonitorState extends State<SubscriptionMonitor>
    with WidgetsBindingObserver {
  Timer? _poll, _expiry;
  bool _running = false;
  late final _activation = getIt<ActivationRepository>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _activation.statusChanges.addListener(_schedule);
    _schedule();
    _poll = Timer.periodic(const Duration(minutes: 5), (_) => _refresh());
    WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
  }

  void _schedule() {
    _expiry?.cancel();
    final until = getIt<CommercialClient>().licence?.offlineGraceUntil;
    if (until == null) return;
    final remaining = until.difference(DateTime.now().toUtc());
    if (remaining > Duration.zero) {
      _expiry = Timer(remaining, () {
        if (mounted) _activation.notifyStatusChanged();
      });
    }
  }

  Future<void> _refresh() async {
    if (!mounted ||
        _running ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return;
    }
    _running = true;
    try {
      final device = await _activation.getActiveDevice();
      if (!mounted || device == null || device.branchId == null) return;
      _activation.notifyStatusChanged();
      await getIt<SyncRepository>().syncAll(
        merchantId: device.merchantId,
        branchId: device.branchId,
      );
    } catch (_) {
      // Preserve the last signed entitlement; the next poll retries.
    } finally {
      _running = false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_refresh());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _activation.statusChanges.removeListener(_schedule);
    _poll?.cancel();
    _expiry?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class SubscriptionNotice extends StatelessWidget {
  const SubscriptionNotice({super.key});
  @override
  Widget build(BuildContext context) {
    if (!getIt.isRegistered<CommercialClient>()) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: getIt<ActivationRepository>().statusChanges,
      builder: (context, _) {
        final licence = getIt<CommercialClient>().licence;
        if (licence == null) return const SizedBox.shrink();
        final remaining = licence.validUntil.difference(DateTime.now().toUtc());
        final days = (remaining.inSeconds / 86400).ceil();
        final trial = licence.rawSubscriptionStatus == 'trial';
        if (!trial && days > 3) return const SizedBox.shrink();
        final end = licence.validUntil.toLocal().toString().substring(0, 16);
        final grace = licence.offlineGraceUntil.toLocal().toString().substring(
          0,
          16,
        );
        final text = days <= 0
            ? context.tr(
                'انتهت المدة. آخر موعد للعمل دون اتصال $grace',
                'Period ended. Offline access ends $grace',
              )
            : trial
            ? context.tr(
                'تجربة مجانية · متبقي $days يومًا · تنتهي $end',
                'Free trial · $days days remaining · ends $end',
              )
            : context.tr(
                'متبقي $days يومًا على انتهاء الاشتراك · $end',
                'Subscription ends in $days days · $end',
              );
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text(
            text,
            style: Theme.of(context).textTheme.titleSmall
                ?.copyWith(color: Theme.of(context).colorScheme.primary),
          ),
        );
      },
    );
  }
}
