import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/features/owner/domain/models/data_freshness.dart';
import 'package:mini_business_os/features/owner/domain/models/decision_item.dart';
import 'package:mini_business_os/features/owner/domain/models/owner_pulse_metrics.dart';
import 'package:mini_business_os/features/owner/domain/repositories/owner_remote_repository.dart';
import 'package:mini_business_os/features/owner/presentation/cubit/decision_inbox_cubit.dart';
import 'package:mini_business_os/features/owner/presentation/cubit/decision_inbox_state.dart';
import 'package:mini_business_os/features/owner/presentation/cubit/owner_pulse_cubit.dart';
import 'package:mini_business_os/features/owner/presentation/cubit/owner_pulse_state.dart';

class MockOwnerRemoteRepository implements OwnerRemoteRepository {
  OwnerPulseMetrics metricsToReturn = OwnerPulseMetrics.empty();
  Future<OwnerPulseMetrics> Function(String? branchId)? loadPulse;
  List<DecisionItem> pendingDecisions = [];
  List<DecisionItem> resolvedDecisions = [];
  bool pinIsValid = true;
  String? lastApprovedId;
  String? lastRejectedId;

  final _pulseController = StreamController<OwnerPulseMetrics>.broadcast();
  final _decisionsController = StreamController<List<DecisionItem>>.broadcast();

  void dispose() {
    _pulseController.close();
    _decisionsController.close();
  }

  @override
  Future<OwnerPulseMetrics> getPulseMetrics(String merchantId, {String? branchId}) async {
    if (loadPulse case final load?) return load(branchId);
    return metricsToReturn;
  }

  @override
  Stream<OwnerPulseMetrics> watchPulseMetrics(String merchantId, {String? branchId}) {
    return _pulseController.stream;
  }

  @override
  Future<List<DecisionItem>> getPendingDecisions(String merchantId, {String? branchId}) async {
    return pendingDecisions;
  }

  @override
  Stream<List<DecisionItem>> watchPendingDecisions(String merchantId, {String? branchId}) {
    return _decisionsController.stream;
  }

  @override
  Future<List<DecisionItem>> getResolvedDecisions(String merchantId, {String? branchId, int limit = 30}) async {
    return resolvedDecisions;
  }

  @override
  Future<void> approveDecision({
    required String merchantId,
    required String decisionId,
    String? pin,
    String? note,
  }) async {
    if (pendingDecisions.any((item) => item.id == decisionId && item.isSensitive) && !pinIsValid) {
      throw StateError('رمز PIN غير صحيح، تعذر إتمام الموافقة');
    }
    lastApprovedId = decisionId;
    pendingDecisions.removeWhere((d) => d.id == decisionId);
  }

  @override
  Future<void> rejectDecision({
    required String merchantId,
    required String decisionId,
    required String reason,
  }) async {
    lastRejectedId = decisionId;
    pendingDecisions.removeWhere((d) => d.id == decisionId);
  }

  @override
  Future<DecisionItem> createDecisionRequest({
    required String merchantId,
    required String branchId,
    required String actionType,
    required String targetEntityId,
    required String targetDescription,
    required int requestedValue,
    required int policyLimit,
    required String transactionId,
    int revisionNumber = 1,
    required String payloadHash,
    required String policyVersion,
    DateTime? expiresAt,
  }) async {
    final item = DecisionItem(
      id: 'req-$transactionId',
      branchId: branchId,
      branchName: 'Branch',
      requesterId: 'u-1',
      requesterName: 'Cashier',
      category: DecisionCategory.discountOverride,
      title: targetDescription,
      description: targetDescription,
      requestedValue: requestedValue,
      thresholdLimit: policyLimit,
      createdAt: DateTime.now(),
      transactionId: transactionId,
      payloadHash: payloadHash,
      policyVersion: policyVersion,
      expiresAt: expiresAt,
    );
    pendingDecisions.add(item);
    return item;
  }

  @override
  Future<void> consumeDecision({
    required String merchantId,
    required String branchId,
    required String decisionId,
    required String transactionId,
    required String payloadHash,
    required String policyVersion,
  }) async {
    pendingDecisions.removeWhere((d) => d.id == decisionId);
  }

  @override
  Future<bool> checkRemoteApprovalAvailable() async => false;
}

void main() {
  late MockOwnerRemoteRepository repository;
  late OwnerPulseCubit pulseCubit;
  late DecisionInboxCubit inboxCubit;

  setUp(() {
    repository = MockOwnerRemoteRepository();
    pulseCubit = OwnerPulseCubit(
      repository: repository,
      merchantId: 'm-01',
    );
    inboxCubit = DecisionInboxCubit(
      repository: repository,
      merchantId: 'm-01',
    );
  });

  tearDown(() async {
    await pulseCubit.close();
    await inboxCubit.close();
    repository.dispose();
  });

  group('OwnerPulseCubit Tests', () {
    test('a late result from the previous branch cannot replace the current view', () async {
      final earlier = Completer<OwnerPulseMetrics>();
      final current = OwnerPulseMetrics.empty().copyWith(totalSalesToday: 200);
      repository.loadPulse = (branch) =>
          branch == 'earlier' ? earlier.future : Future.value(current);
      final firstSelection = pulseCubit.selectBranch('earlier');
      await pulseCubit.selectBranch('current');
      earlier.complete(OwnerPulseMetrics.empty().copyWith(totalSalesToday: 100));
      await firstSelection;
      expect(pulseCubit.state.selectedBranchId, 'current');
      expect(pulseCubit.state.metrics?.totalSalesToday, 200);
    });

    test('initial state has default values', () {
      expect(pulseCubit.state.status, equals(OwnerPulseStatus.initial));
      expect(pulseCubit.state.metrics, isNull);
      expect(pulseCubit.state.selectedBranchId, isNull);
    });

    test('loadMetrics fetches metrics and transitions to loaded', () async {
      repository.metricsToReturn = const OwnerPulseMetrics(
        totalSalesToday: 500000,
        salesCountToday: 10,
        totalCollectionsToday: 400000,
        totalExpensesToday: 20000,
        totalReceivables: 1200000,
        totalPayables: 800000,
        totalCashInDrawers: 300000,
        branchSummaries: [],
        freshness: DataFreshness(),
      );

      await pulseCubit.loadMetrics();

      expect(pulseCubit.state.status, equals(OwnerPulseStatus.loaded));
      expect(pulseCubit.state.metrics?.totalSalesToday, equals(500000));
      expect(pulseCubit.state.metrics?.salesCountToday, equals(10));
    });

    test('selectBranch updates selected branch and reloads', () async {
      await pulseCubit.selectBranch('b-02');

      expect(pulseCubit.state.selectedBranchId, equals('b-02'));
      expect(pulseCubit.state.status, equals(OwnerPulseStatus.loaded));
    });
  });

  group('DecisionInboxCubit Tests', () {
    test('loadDecisions fetches pending and resolved decisions', () async {
      repository.pendingDecisions = [
        DecisionItem(
          id: 'dec-1',
          branchId: 'b-01',
          branchName: 'الفرع',
          requesterId: 'u-1',
          requesterName: 'علي',
          category: DecisionCategory.discountOverride,
          title: 'خصم',
          description: 'خصم 50 ج.م',
          requestedValue: 5000,
          thresholdLimit: 0,
          createdAt: DateTime.now(),
        ),
      ];

      await inboxCubit.loadDecisions();

      expect(inboxCubit.state.status, equals(DecisionInboxStatus.loaded));
      expect(inboxCubit.state.pendingDecisions.length, equals(1));
    });

    test('approveDecision succeeds for routine request without PIN', () async {
      final item = DecisionItem(
        id: 'dec-routine',
        branchId: 'b-01',
        branchName: 'الفرع',
        requesterId: 'u-1',
        requesterName: 'علي',
        category: DecisionCategory.discountOverride,
        title: 'خصم بسيط',
        description: 'خصم 10%',
        requestedValue: 5000,
        thresholdLimit: 0,
        createdAt: DateTime.now(),
      );
      repository.pendingDecisions = [item];
      await inboxCubit.loadDecisions();

      await inboxCubit.approve(
        item.id,
      );

      expect(repository.lastApprovedId, equals('dec-routine'));
      expect(inboxCubit.state.pendingDecisions, isEmpty);
    });

    test('approveDecision succeeds for sensitive request with valid PIN', () async {
      final item = DecisionItem(
        id: 'dec-sensitive',
        branchId: 'b-01',
        branchName: 'الفرع',
        requesterId: 'u-1',
        requesterName: 'علي',
        category: DecisionCategory.creditLimitOverride,
        title: 'تجاوز حد الائتمان',
        description: 'دين 5,000 ج.م',
        requestedValue: 500000,
        thresholdLimit: 50000,
        createdAt: DateTime.now(),
      );
      repository.pendingDecisions = [item];
      repository.pinIsValid = true;
      await inboxCubit.loadDecisions();

      await inboxCubit.approve(
        item.id,
        pin: '1234',
      );

      expect(repository.lastApprovedId, equals('dec-sensitive'));
      expect(inboxCubit.state.errorMessage, isNull);
    });

    test('approveDecision fails for sensitive request with invalid PIN', () async {
      final item = DecisionItem(
        id: 'dec-sensitive',
        branchId: 'b-01',
        branchName: 'الفرع',
        requesterId: 'u-1',
        requesterName: 'علي',
        category: DecisionCategory.creditLimitOverride,
        title: 'تجاوز حد الائتمان',
        description: 'دين 5,000 ج.م',
        requestedValue: 500000,
        thresholdLimit: 50000,
        createdAt: DateTime.now(),
      );
      repository.pendingDecisions = [item];
      repository.pinIsValid = false;
      await inboxCubit.loadDecisions();

      await inboxCubit.approve(
        item.id,
        pin: '9999',
      );

      expect(repository.lastApprovedId, isNull);
      expect(inboxCubit.state.errorMessage, contains('رمز PIN'));
    });

    test('rejectDecision updates status and removes from pending', () async {
      final item = DecisionItem(
        id: 'dec-reject',
        branchId: 'b-01',
        branchName: 'الفرع',
        requesterId: 'u-1',
        requesterName: 'علي',
        category: DecisionCategory.largeExpense,
        title: 'مصروف كبير',
        description: 'شراء أثاث',
        requestedValue: 200000,
        thresholdLimit: 50000,
        createdAt: DateTime.now(),
      );
      repository.pendingDecisions = [item];
      await inboxCubit.loadDecisions();

      await inboxCubit.reject(
        'dec-reject',
        reason: 'غير مسموح هذا الشهر',
      );

      expect(repository.lastRejectedId, equals('dec-reject'));
      expect(inboxCubit.state.pendingDecisions, isEmpty);
    });
  });
}
