import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/di/injection.dart';
import 'package:mini_business_os/features/auth/domain/models/staff_session.dart';
import 'package:mini_business_os/features/auth/domain/models/user_profile.dart';
import 'package:mini_business_os/features/auth/domain/models/user_role.dart';
import 'package:mini_business_os/features/auth/domain/services/staff_auth_service.dart';
import 'package:mini_business_os/features/returns/domain/models/invoice_revision.dart';
import 'package:mini_business_os/features/returns/domain/repositories/invoice_revision_repository.dart';
import 'package:mini_business_os/features/returns/presentation/widgets/invoice_notes_section.dart';

const _target = InvoiceRevisionTarget(
  kind: InvoiceKind.sale,
  invoiceId: 'invoice',
  merchantId: 'merchant',
  branchId: 'branch',
);

class _Staff extends Fake implements StaffAuthService {
  _Staff(this.role);

  final UserRole role;

  @override
  bool get isLocked => false;

  @override
  StaffSession get activeSession => const StaffSession(
    id: 'session',
    userId: 'staff',
    merchantId: 'merchant',
    branchId: 'branch',
    deviceId: 'device',
  );

  @override
  UserProfile get activeUser => UserProfile(
    id: 'staff',
    merchantId: 'merchant',
    branchId: 'branch',
    name: 'Staff',
    role: role,
    isActive: true,
    createdAt: DateTime(2026),
  );
}

class _Revisions extends Fake implements InvoiceRevisionRepository {
  final saved = <InvoiceRevision>[];

  @override
  Future<List<InvoiceRevision>> history(InvoiceRevisionTarget target) async =>
      List.of(saved.reversed);

  @override
  Future<InvoiceRevision> correctNotes(InvoiceNoteCorrection correction) async {
    final revision = InvoiceRevision(
      id: correction.id,
      revisionNumber: saved.length + 1,
      previousRevisionId: correction.previousRevisionId,
      notesBefore: 'Original note',
      notesAfter: correction.notes,
      reason: correction.reason,
      actorId: 'staff',
      createdAt: DateTime(2026),
    );
    saved.add(revision);
    return revision;
  }
}

void main() {
  late _Revisions repository;

  setUp(() {
    repository = _Revisions();
    getIt.registerSingleton<InvoiceRevisionRepository>(repository);
  });
  tearDown(() => getIt.reset());

  Future<void> openNotes(WidgetTester tester, UserRole role) async {
    getIt.registerSingleton<StaffAuthService>(_Staff(role));
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: InvoiceNotesSection(
            target: _target,
            originalNotes: 'Original note',
            invoiceAllowsCorrection: true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('requires a reason and shows the saved note and history', (
    tester,
  ) async {
    await openNotes(tester, UserRole.manager);
    await tester.tap(find.text('تصحيح الملاحظة'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Updated note');
    await tester.tap(find.text('حفظ'));
    await tester.pumpAndSettle();
    expect(repository.saved, isEmpty);
    expect(find.text('يرجى تغيير الملاحظة وإدخال سبب التصحيح'), findsOneWidget);

    await tester.enterText(find.byType(TextField).last, 'Customer confirmed');
    await tester.tap(find.text('حفظ'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('Updated note'), findsOneWidget);
    await tester.tap(find.text('سجل التصحيحات (1)'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Customer confirmed'), findsOneWidget);
    expect(repository.saved.single.previousRevisionId, isNull);
  });

  testWidgets('cashier can see the note without a correction button', (
    tester,
  ) async {
    await openNotes(tester, UserRole.cashier);
    expect(find.text('Original note'), findsOneWidget);
    expect(find.text('تصحيح الملاحظة'), findsNothing);
  });
}
