import 'package:flutter/foundation.dart';

import '../l10n/app_locale_state.dart';

enum ActivationMode {
  demo,
  production;

  bool get allowsDemo => kDebugMode && this == demo;

  String get databaseFileName =>
      allowsDemo ? 'mini_business_os_demo.sqlite' : 'mini_business_os.sqlite';

  String get backupsDirectory => allowsDemo ? 'demo_backups' : 'backups';

  String get staffPinStorageKey => allowsDemo
      ? 'demo.staff.pin.installation.v1'
      : 'staff.pin.installation.v1';
}

const buildActivationMode =
    kDebugMode && bool.fromEnvironment('MBOS_ENABLE_DEMO', defaultValue: true)
    ? ActivationMode.demo
    : ActivationMode.production;

String get productionActivationUnavailableMessage => l10n(
  'خدمة تفعيل أجهزة الإنتاج غير مهيأة في هذه النسخة.',
  'Production device activation is not configured in this build.',
);
