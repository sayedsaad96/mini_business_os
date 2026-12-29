import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mini_business_os/core/ui/app_card.dart';
import 'package:mini_business_os/features/sync/domain/models/operator_control_models.dart';
import 'package:mini_business_os/features/sync/presentation/widgets/operator_messages_banner.dart';

import '../../support/recording_telemetry.dart';

void main() {
  late RecordingTelemetry telemetry;

  setUp(() => telemetry = RecordingTelemetry());

  tearDown(() => telemetry.dispose());

  Widget host({TextDirection direction = TextDirection.ltr}) => MaterialApp(
    home: Directionality(
      textDirection: direction,
      child: Scaffold(body: OperatorMessagesBanner(service: telemetry)),
    ),
  );

  /// Lets the asynchronous first load finish.
  Future<void> settle(WidgetTester tester) => tester.pump();

  testWidgets('shows the live messages and hides a dismissed one', (
    tester,
  ) async {
    telemetry.messages = [
      telemetryMessage(
        'urgent-1',
        title: 'تحديث طارئ',
        body: 'سيتم التحديث الساعة 2',
        severity: 'urgent',
      ),
      telemetryMessage('info-1', title: 'تنبيه', body: ''),
    ];
    await tester.pumpWidget(host());
    await settle(tester);

    expect(find.text('تحديث طارئ'), findsOneWidget);
    expect(find.text('سيتم التحديث الساعة 2'), findsOneWidget);
    expect(find.text('تنبيه'), findsOneWidget);

    await tester.tap(
      find.byKey(const Key('operator-message-dismiss-urgent-1')),
    );
    await tester.pump();

    expect(find.text('تحديث طارئ'), findsNothing);
    expect(find.text('تنبيه'), findsOneWidget);
    expect(telemetry.dismissed, ['urgent-1']);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a message leaves at its expiry without a new sync', (
    tester,
  ) async {
    var now = DateTime.now();
    telemetry.now = () => now;
    telemetry.messages = [
      telemetryMessage('info-1', lifetime: const Duration(minutes: 30)),
    ];
    await tester.pumpWidget(host());
    await settle(tester);
    expect(find.text('تحديث مجدول'), findsOneWidget);

    now = now.add(const Duration(minutes: 31));
    await tester.pump(OperatorMessagesBanner.expiryCheck);
    await tester.pump();

    expect(find.text('تحديث مجدول'), findsNothing);
    expect(telemetry.dismissed, isEmpty);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a message that arrives after the first load shows up', (
    tester,
  ) async {
    await tester.pumpWidget(host());
    await settle(tester);
    expect(find.byKey(const Key('operator-message-info-1')), findsNothing);

    telemetry.messages = [telemetryMessage('info-1')];
    telemetry.notify();
    // Deliver the broadcast, then paint the frame requested by the async load.
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('operator-message-info-1')), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the operator_messages flag switches the banner off', (
    tester,
  ) async {
    telemetry.flags[FeatureFlagKeys.operatorMessages] = false;
    telemetry.messages = [telemetryMessage('info-1')];
    await tester.pumpWidget(host());
    await settle(tester);

    expect(find.byKey(const Key('operator-message-info-1')), findsNothing);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('nothing is drawn while the control plane is not registered', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: OperatorMessagesBanner())),
    );
    await settle(tester);

    expect(find.byType(AppCard), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('long Arabic messages fit a narrow right-to-left screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 900);
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      tester.platformDispatcher.clearTextScaleFactorTestValue();
    });

    telemetry.messages = [
      telemetryMessage(
        'urgent-1',
        title: 'تحديث طارئ لنظام الفوترة سيبدأ الليلة',
        body:
            'يرجى إنهاء كل الفواتير المفتوحة وإغلاق الوردية قبل الساعة الثانية صباحاً '
            'حتى لا تُفقد أي عملية معلّقة على هذا الجهاز',
        severity: 'warning',
      ),
    ];
    await tester.pumpWidget(host(direction: TextDirection.rtl));
    await settle(tester);

    expect(find.text('تحديث طارئ لنظام الفوترة سيبدأ الليلة'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox());
  });
}
