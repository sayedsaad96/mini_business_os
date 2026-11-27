import 'package:material_ui/material_ui.dart';

import '../core/database/migrations/database_migration_exception.dart';

class DatabaseRecoveryScreen extends StatelessWidget {
  const DatabaseRecoveryScreen({super.key, required this.failure});

  final DatabaseMigrationException failure;

  @override
  Widget build(BuildContext context) {
    final backupPath = failure.backupPath;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'تعذّر ترقية قاعدة البيانات',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'احتفظ بملف قاعدة البيانات وراجع تفاصيل الخطأ قبل إعادة تشغيل التطبيق.',
                  ),
                  const SizedBox(height: 12),
                  SelectableText(
                    failure.message,
                    textDirection: TextDirection.ltr,
                  ),
                  if (backupPath != null) ...[
                    const SizedBox(height: 16),
                    const Text('مسار نسخة الأمان'),
                    SelectableText(
                      backupPath,
                      textDirection: TextDirection.ltr,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
