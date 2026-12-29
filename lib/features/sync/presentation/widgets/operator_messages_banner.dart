import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/app_tone.dart';
import '../../../../core/design/design_tokens.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/l10n/app_locale_state.dart';
import '../../../../core/ui/app_card.dart';
import '../../domain/models/operator_control_models.dart';
import '../../domain/services/operator_control_service.dart';

/// Operator messages for this device at the top of the home screen. They
/// follow the sync: the last received ones stay visible offline, each one
/// leaves on its own when it expires, and a dismissed one stays hidden.
class OperatorMessagesBanner extends StatefulWidget {
  const OperatorMessagesBanner({super.key, this.service});

  /// Resolves from the service locator when omitted; nothing is shown while
  /// the control plane is not registered.
  final OperatorControlService? service;

  /// Expiry is re-checked this often so a message leaves without a sync.
  static const expiryCheck = Duration(minutes: 1);

  @override
  State<OperatorMessagesBanner> createState() => _OperatorMessagesBannerState();
}

class _OperatorMessagesBannerState extends State<OperatorMessagesBanner> {
  OperatorControlService? _service;
  StreamSubscription<void>? _subscription;
  Timer? _expiryTimer;
  int _generation = 0;
  List<OperatorMessage> _messages = const [];

  @override
  void initState() {
    super.initState();
    _service =
        widget.service ??
        (getIt.isRegistered<OperatorControlService>()
            ? getIt<OperatorControlService>()
            : null);
    if (_service == null) return;
    _subscription = _service!.changes.listen((_) => _load());
    _expiryTimer = Timer.periodic(OperatorMessagesBanner.expiryCheck, (_) {
      _load();
    });
    _load();
  }

  Future<void> _load() async {
    final generation = ++_generation;
    final service = _service;
    if (service == null) return;
    List<OperatorMessage> messages;
    try {
      final shown = await service.isEnabled(
        FeatureFlagKeys.operatorMessages,
        defaultValue: true,
      );
      messages = shown ? await service.activeMessages() : const [];
    } catch (_) {
      return;
    }
    if (!mounted || generation != _generation) return;
    setState(() => _messages = messages);
  }

  @override
  void dispose() {
    _expiryTimer?.cancel();
    _subscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_messages.isEmpty) return const SizedBox.shrink();
    return Semantics(
      container: true,
      liveRegion: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final message in _messages)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.sm),
              child: _MessageCard(
                message: message,
                onDismiss: () => _service!.dismissMessage(message.id),
              ),
            ),
        ],
      ),
    );
  }
}

class _MessageCard extends StatelessWidget {
  const _MessageCard({required this.message, required this.onDismiss});

  final OperatorMessage message;
  final Future<void> Function() onDismiss;

  @override
  Widget build(BuildContext context) {
    final semantic = AppSemanticColors.of(context);
    final (tone, icon) = switch (message.severity) {
      'urgent' => (AppTone.danger, AppIcons.error),
      'warning' => (AppTone.warning, AppIcons.warning),
      _ => (AppTone.info, AppIcons.info),
    };
    final (accent, _) = tone.resolveColors(context);

    return AppCard(
      key: Key('operator-message-${message.id}'),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm,
      ),
      borderColor: accent.withValues(alpha: 0.4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.xs),
            child: Icon(icon, size: 20, color: accent),
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  message.title,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: semantic.textPrimary,
                  ),
                ),
                if (message.body.isNotEmpty)
                  Text(
                    message.body,
                    style: TextStyle(color: semantic.textSecondary),
                  ),
              ],
            ),
          ),
          IconButton(
            key: Key('operator-message-dismiss-${message.id}'),
            tooltip: l10n('إخفاء الرسالة', 'Hide message'),
            onPressed: () => unawaited(onDismiss()),
            icon: const Icon(AppIcons.close, size: 18),
          ),
        ],
      ),
    );
  }
}
