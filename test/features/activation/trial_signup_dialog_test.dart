import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mini_business_os/features/activation/data/services/commercial_client.dart';
import 'package:mini_business_os/features/activation/presentation/screens/trial_signup_dialog.dart';

class FakeCommercialClient implements CommercialClient {
  Map<String, dynamic> result = {'code': 'SECRET-ACTIVATION-CODE'};
  bool failVerification = false;
  int sends = 0;
  bool? recovery;
  String? phone;
  String? token;

  @override
  Future<void> sendCode(String phone, {required bool recovery}) async {
    sends++;
    this.phone = phone;
    this.recovery = recovery;
  }

  @override
  Future<Map<String, dynamic>> verifyPhone(String phone, String otp) async {
    if (failVerification) throw StateError('private error');
    return {'access_token': 'test-token'};
  }

  @override
  Future<Map<String, dynamic>> provision(
    String token,
    String name,
    String branch, {
    required bool recovery,
  }) async {
    this.token = token;
    this.recovery = recovery;
    return result;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  Future<void> open(
    WidgetTester tester,
    FakeCommercialClient client, {
    bool recovery = false,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                final code = await showDialog<String>(
                  context: context,
                  builder: (_) =>
                      TrialSignupDialog(client: client, recovery: recovery),
                );
                if (context.mounted && code != null) {
                  ScaffoldMessenger.of(
                    context,
                  ).showSnackBar(const SnackBar(content: Text('authorized')));
                }
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Future<void> send(WidgetTester tester) async {
    await tester.enterText(
      find.byKey(const Key('trial-phone')),
      '+201234567890',
    );
    await tester.ensureVisible(find.byKey(const Key('trial-send')));
    await tester.tap(find.byKey(const Key('trial-send')));
    await tester.pump();
  }

  testWidgets(
    'trial verifies and returns code internally with resend cooldown',
    (tester) async {
      final client = FakeCommercialClient();
      await open(tester, client);
      await send(tester);
      expect(client.phone, '+201234567890');
      expect(client.recovery, false);
      expect(
        tester
            .widget<TextButton>(find.byKey(const Key('trial-send')))
            .onPressed,
        isNull,
      );
      await tester.enterText(find.byKey(const Key('trial-business')), 'Shop');
      await tester.enterText(find.byKey(const Key('trial-branch')), 'Main');
      await tester.enterText(find.byKey(const Key('trial-otp')), '123456');
      await tester.ensureVisible(find.byKey(const Key('trial-verify')));
      await tester.tap(find.byKey(const Key('trial-verify')));
      await tester.pumpAndSettle();
      expect(client.token, 'test-token');
      expect(find.text('authorized'), findsOneWidget);
      expect(find.text('SECRET-ACTIVATION-CODE'), findsNothing);
    },
  );

  testWidgets(
    'recovery of registered writer stays in dialog and gives support instructions',
    (tester) async {
      final client = FakeCommercialClient()
        ..result = {'existing': true, 'merchant_code': 'MBOS-123'};
      await open(tester, client, recovery: true);
      await send(tester);
      await tester.enterText(find.byKey(const Key('trial-otp')), '123456');
      await tester.tap(find.byKey(const Key('trial-verify')));
      await tester.pump();
      expect(client.recovery, true);
      expect(find.byKey(const Key('trial-message')), findsOneWidget);
      expect(find.textContaining('MBOS-123'), findsOneWidget);
      expect(find.text('authorized'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('rejects invalid phone and does not expose verification errors', (
    tester,
  ) async {
    final client = FakeCommercialClient()..failVerification = true;
    await open(tester, client);
    await tester.enterText(find.byKey(const Key('trial-phone')), '123');
    await tester.tap(find.byKey(const Key('trial-send')));
    await tester.pump();
    expect(client.sends, 0);
    await send(tester);
    await tester.enterText(find.byKey(const Key('trial-business')), 'Shop');
    await tester.enterText(find.byKey(const Key('trial-branch')), 'Main');
    await tester.enterText(find.byKey(const Key('trial-otp')), '123456');
    await tester.ensureVisible(find.byKey(const Key('trial-verify')));
    await tester.tap(find.byKey(const Key('trial-verify')));
    await tester.pump();
    expect(find.byKey(const Key('trial-message')), findsOneWidget);
    expect(find.textContaining('private error'), findsNothing);
    expect(client.token, isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
