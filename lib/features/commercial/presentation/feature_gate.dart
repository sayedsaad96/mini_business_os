import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../../core/di/injection.dart';
import '../../activation/domain/repositories/activation_repository.dart';
import '../../auth/domain/models/app_capability.dart';
import '../../auth/domain/services/staff_auth_service.dart';
import '../../sync/domain/services/operator_control_service.dart';
import '../domain/feature_access.dart';

class FeatureGate extends StatefulWidget {
  const FeatureGate({
    super.key,
    required this.feature,
    required this.capability,
    required this.builder,
    this.hidden = const SizedBox.shrink(),
  });
  final ValueFeature feature;
  final AppCapability capability;
  final Widget Function(BuildContext, CommercialScope) builder;
  final Widget hidden;
  @override
  State<FeatureGate> createState() => _GateState();
}

class _GateState extends State<FeatureGate> {
  final _listeners = <StreamSubscription<dynamic>>[];
  Listenable? _activation;
  CommercialScope? _active;
  int _epoch = 0;
  @override
  void initState() {
    super.initState();
    if (!CommercialScope.configured ||
        !getIt.isRegistered<StaffAuthService>()) {
      return;
    }
    final auth = getIt<StaffAuthService>();
    _listeners.add(auth.activeUserStream.listen((_) => _reset()));
    _listeners.add(auth.lockStatusStream.listen((_) => _reset()));
    if (getIt.isRegistered<OperatorControlService>()) {
      _listeners.add(
        getIt<OperatorControlService>().changes.listen((_) => _refresh()),
      );
    }
    if (getIt.isRegistered<ActivationRepository>()) {
      _activation = getIt<ActivationRepository>().statusChanges
        ..addListener(_refresh);
    }
    _refresh();
  }

  void _reset() {
    if (!mounted) {
      return;
    }
    setState(() => _active = null);
    _refresh();
  }

  Future<void> _refresh() async {
    final epoch = ++_epoch;
    CommercialScope? next;
    try {
      next = await CommercialScope.current(widget.feature, widget.capability);
    } catch (_) {
      // Optional tools fail closed without interrupting checkout.
    }
    if (!mounted || epoch != _epoch || next?.sessionId == _active?.sessionId) {
      return;
    }
    setState(() => _active = next);
  }

  @override
  void didUpdateWidget(FeatureGate oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.feature != oldWidget.feature ||
        widget.capability != oldWidget.capability) {
      _reset();
    }
  }

  @override
  void dispose() {
    for (final s in _listeners) {
      s.cancel();
    }
    _activation?.removeListener(_refresh);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scope = _active;
    return scope == null
        ? widget.hidden
        : KeyedSubtree(
            key: ValueKey(scope.sessionId),
            child: widget.builder(context, scope),
          );
  }
}
