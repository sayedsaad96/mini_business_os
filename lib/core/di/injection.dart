import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:get_it/get_it.dart';

import '../../app/locale_cubit.dart';
import '../../features/auth/domain/models/app_capability.dart';
import '../../features/commercial/domain/feature_access.dart';
import '../../features/sales/domain/services/missed_demand.dart';
import '../../app/theme_cubit.dart';
import '../config/licence_config.dart';
import '../config/server_config.dart';
import '../database/app_database.dart';
import '../documents/business_document_service.dart';
import '../documents/tcp_receipt_printer_service.dart';
import '../files/export_destination.dart';
import '../../features/activation/data/services/device_licence_store_impl.dart';
import '../../features/activation/data/services/commercial_client.dart';
import '../../features/settings/data/services/profile_sync.dart';
import '../../features/activation/data/services/http_activation_client.dart';
import '../../features/activation/domain/models/device_licence.dart';
import '../../features/activation/domain/services/device_licence_store.dart';
import '../../features/auth/data/services/local_posting_authorizer.dart';
import '../../features/auth/data/services/local_posting_approvals.dart';
import '../posting/posting_gateway.dart';
import '../../features/activation/data/repositories/activation_repository_impl.dart';
import '../../features/activation/domain/repositories/activation_repository.dart';
import '../../features/activation/presentation/cubit/activation_cubit.dart';
import '../../features/products/data/repositories/product_repository_impl.dart';
import '../../features/products/domain/repositories/product_repository.dart';
import '../../features/products/presentation/cubit/products_cubit.dart';
import '../../features/inventory/data/repositories/inventory_repository_impl.dart';
import '../../features/inventory/data/repositories/production_repository_impl.dart';
import '../../features/inventory/domain/repositories/production_repository.dart';
import '../../features/inventory/data/repositories/stock_count_repository_impl.dart';
import '../../features/inventory/data/repositories/warehouse_repository_impl.dart';
import '../../features/inventory/domain/repositories/inventory_repository.dart';
import '../../features/inventory/domain/repositories/stock_count_repository.dart';
import '../../features/inventory/domain/repositories/warehouse_repository.dart';
import '../../features/manufacturing/data/repositories/bom_repository_impl.dart';
import '../../features/manufacturing/data/repositories/mrp_repository_impl.dart';
import '../../features/manufacturing/data/repositories/work_order_repository_impl.dart';
import '../../features/manufacturing/domain/repositories/bom_repository.dart';
import '../../features/manufacturing/domain/repositories/mrp_repository.dart';
import '../../features/manufacturing/domain/repositories/work_order_repository.dart';
import '../../features/inventory/presentation/cubit/inventory_cubit.dart';
import '../../features/parties/data/repositories/party_repository_impl.dart';
import '../../features/parties/domain/repositories/party_repository.dart';
import '../../features/parties/presentation/cubit/parties_cubit.dart';

import '../../features/sales/data/repositories/sale_repository_impl.dart';
import '../../features/sales/domain/repositories/sale_repository.dart';
import '../../features/sales/domain/services/barcode_scanner_service.dart';
import '../../features/sales/presentation/cubit/pos_cubit.dart';
import '../../features/sales/presentation/cubit/sales_cubit.dart';

import '../../features/purchases/data/repositories/purchase_repository_impl.dart';
import '../../features/purchases/domain/repositories/purchase_repository.dart';
import '../../features/purchases/presentation/cubit/purchase_form_cubit.dart';
import '../../features/purchases/presentation/cubit/purchases_cubit.dart';

import '../../features/parties/presentation/cubit/receipt_voucher_cubit.dart';
import '../../features/parties/presentation/cubit/disbursement_voucher_cubit.dart';
import '../../features/expenses/data/repositories/expense_repository_impl.dart';
import '../../features/expenses/domain/repositories/expense_repository.dart';
import '../../features/expenses/presentation/cubit/expense_form_cubit.dart';
import '../../features/expenses/presentation/cubit/expenses_list_cubit.dart';
import '../../features/shifts/data/repositories/shift_repository_impl.dart';
import '../../features/shifts/domain/repositories/shift_repository.dart';
import '../../features/shifts/presentation/cubit/shift_cubit.dart';
import '../../features/returns/data/repositories/return_repository_impl.dart';
import '../../features/returns/data/repositories/invoice_revision_repository_impl.dart';
import '../../features/returns/data/services/historical_return_credit_reconciliation.dart';
import '../../features/returns/domain/repositories/return_repository.dart';
import '../../features/returns/domain/repositories/invoice_revision_repository.dart';
import '../../features/returns/presentation/cubit/return_cubit.dart';
import '../../features/returns/presentation/cubit/exchange_cubit.dart';
import '../../features/returns/presentation/cubit/returns_list_cubit.dart';
import '../../features/auth/domain/repositories/staff_repository.dart';
import '../../features/auth/domain/repositories/policy_repository.dart';
import '../../features/auth/domain/repositories/approval_repository.dart';
import '../../features/auth/domain/services/staff_auth_service.dart';
import '../../features/auth/domain/services/staff_access_authorizer.dart';
import '../../features/auth/domain/services/approval_service.dart';
import '../../features/auth/data/repositories/staff_repository_impl.dart';
import '../../features/auth/data/repositories/policy_repository_impl.dart';
import '../../features/auth/data/repositories/approval_repository_impl.dart';
import '../../features/auth/data/services/staff_auth_service_impl.dart';
import '../../features/auth/data/services/staff_pin_credentials.dart';
import '../../features/auth/data/services/approval_service_impl.dart';
import '../../features/auth/presentation/cubit/staff_auth_cubit.dart';
import '../../features/auth/presentation/cubit/staff_management_cubit.dart';
import '../../features/auth/presentation/cubit/policy_settings_cubit.dart';
import '../../features/auth/presentation/cubit/approval_audit_cubit.dart';
import '../../features/reports/domain/repositories/report_repository.dart';
import '../../features/reports/data/repositories/report_repository_impl.dart';
import '../../features/reports/data/services/branch_business_time_settings.dart';
import '../../features/reports/data/services/csv_export_service.dart';
import '../../features/reports/presentation/cubit/reports_cubit.dart';
import '../../features/backup/data/services/backup_serializer.dart';
import '../../features/backup/data/services/backup_deserializer.dart';
import '../../features/backup/domain/repositories/backup_repository.dart';
import '../../features/backup/data/repositories/backup_repository_impl.dart';
import '../../features/backup/presentation/cubit/backup_cubit.dart';
import '../../features/sync/data/services/connectivity_service.dart';
import '../../features/sync/data/services/operator_control_service_impl.dart';
import '../../features/sync/data/services/server_cloud_sync_client.dart';
import '../../features/sync/domain/services/operator_control_service.dart';
import '../../features/sync/domain/repositories/sync_repository.dart';
import '../../features/sync/data/repositories/sync_repository_impl.dart';
import '../../features/sync/presentation/cubit/sync_cubit.dart';
import '../../features/settings/domain/repositories/settings_repository.dart';
import '../../features/settings/data/repositories/settings_repository_impl.dart';
import '../../features/owner/domain/repositories/owner_remote_repository.dart';
import '../../features/owner/data/branch_totals.dart';
import '../../features/owner/domain/services/owner_cloud_client.dart';
import '../../features/owner/data/repositories/owner_remote_repository_impl.dart';
import '../../features/owner/presentation/cubit/owner_pulse_cubit.dart';
import '../../features/owner/presentation/cubit/decision_inbox_cubit.dart';

final getIt = GetIt.instance;

/// Initializes dependency injection for the entire application.
Future<void> setupInjection({
  AppDatabase? testDb,
  StaffPinCredentials? staffPinCredentials,
}) async {
  final pinCredentials = staffPinCredentials ?? StaffPinCredentials();
  if (getIt.isRegistered<OwnerPulseCubit>()) {
    await getIt.unregister<OwnerPulseCubit>();
  }
  if (getIt.isRegistered<ThemeCubit>()) {
    await getIt.unregister<ThemeCubit>();
  }
  if (getIt.isRegistered<LocaleCubit>()) {
    await getIt.unregister<LocaleCubit>();
  }
  if (getIt.isRegistered<DecisionInboxCubit>()) {
    await getIt.unregister<DecisionInboxCubit>();
  }
  if (getIt.isRegistered<SettingsRepository>()) {
    await getIt.unregister<SettingsRepository>();
  }
  if (getIt.isRegistered<BusinessDocumentService>()) {
    await getIt.unregister<BusinessDocumentService>();
  }
  if (getIt.isRegistered<ReceiptPrinterService>()) {
    await getIt.unregister<ReceiptPrinterService>();
  }
  if (getIt.isRegistered<BarcodeScannerService>()) {
    await getIt.unregister<BarcodeScannerService>();
  }
  if (getIt.isRegistered<ExportDestination>()) {
    await getIt.unregister<ExportDestination>();
  }
  if (getIt.isRegistered<OwnerRemoteRepository>()) {
    await getIt.unregister<OwnerRemoteRepository>();
  }
  if (getIt.isRegistered<OwnerCloudClient>()) {
    await getIt.unregister<OwnerCloudClient>();
  }
  if (getIt.isRegistered<OperatorControlService>()) {
    await getIt.unregister<OperatorControlService>();
  }
  if (getIt.isRegistered<SyncCubit>()) {
    await getIt.unregister<SyncCubit>();
  }
  if (getIt.isRegistered<SyncRepository>()) {
    await getIt.unregister<SyncRepository>();
  }
  if (getIt.isRegistered<ConnectivityService>()) {
    await getIt.unregister<ConnectivityService>();
  }
  if (getIt.isRegistered<BackupCubit>()) {
    await getIt.unregister<BackupCubit>();
  }
  if (getIt.isRegistered<BackupRepository>()) {
    await getIt.unregister<BackupRepository>();
  }
  if (getIt.isRegistered<BackupDeserializer>()) {
    await getIt.unregister<BackupDeserializer>();
  }
  if (getIt.isRegistered<BackupSerializer>()) {
    await getIt.unregister<BackupSerializer>();
  }
  if (getIt.isRegistered<ReportsCubit>()) {
    await getIt.unregister<ReportsCubit>();
  }
  if (getIt.isRegistered<CsvExportService>()) {
    await getIt.unregister<CsvExportService>();
  }
  if (getIt.isRegistered<ReportRepository>()) {
    await getIt.unregister<ReportRepository>();
  }
  if (getIt.isRegistered<BranchBusinessTimeSettings>()) {
    await getIt.unregister<BranchBusinessTimeSettings>();
  }
  if (getIt.isRegistered<ApprovalAuditCubit>()) {
    await getIt.unregister<ApprovalAuditCubit>();
  }
  if (getIt.isRegistered<PolicySettingsCubit>()) {
    await getIt.unregister<PolicySettingsCubit>();
  }
  if (getIt.isRegistered<StaffManagementCubit>()) {
    await getIt.unregister<StaffManagementCubit>();
  }
  if (getIt.isRegistered<StaffAuthCubit>()) {
    await getIt.unregister<StaffAuthCubit>();
  }
  if (getIt.isRegistered<ApprovalService>()) {
    await getIt.unregister<ApprovalService>();
  }
  if (getIt.isRegistered<StaffAuthService>()) {
    await getIt.unregister<StaffAuthService>();
  }
  if (getIt.isRegistered<StaffAccessAuthorizer>()) {
    await getIt.unregister<StaffAccessAuthorizer>();
  }
  if (getIt.isRegistered<ApprovalRepository>()) {
    await getIt.unregister<ApprovalRepository>();
  }
  if (getIt.isRegistered<PolicyRepository>()) {
    await getIt.unregister<PolicyRepository>();
  }
  if (getIt.isRegistered<StaffRepository>()) {
    await getIt.unregister<StaffRepository>();
  }
  if (getIt.isRegistered<ReturnsListCubit>()) {
    await getIt.unregister<ReturnsListCubit>();
  }
  if (getIt.isRegistered<ExchangeCubit>()) {
    await getIt.unregister<ExchangeCubit>();
  }
  if (getIt.isRegistered<ReturnCubit>()) {
    await getIt.unregister<ReturnCubit>();
  }
  if (getIt.isRegistered<ReturnRepository>()) {
    await getIt.unregister<ReturnRepository>();
  }
  if (getIt.isRegistered<ShiftCubit>()) {
    await getIt.unregister<ShiftCubit>();
  }
  if (getIt.isRegistered<ShiftRepository>()) {
    await getIt.unregister<ShiftRepository>();
  }
  if (getIt.isRegistered<ExpensesListCubit>()) {
    await getIt.unregister<ExpensesListCubit>();
  }
  if (getIt.isRegistered<ExpenseFormCubit>()) {
    await getIt.unregister<ExpenseFormCubit>();
  }
  if (getIt.isRegistered<ExpenseRepository>()) {
    await getIt.unregister<ExpenseRepository>();
  }
  if (getIt.isRegistered<DisbursementVoucherCubit>()) {
    await getIt.unregister<DisbursementVoucherCubit>();
  }
  if (getIt.isRegistered<ReceiptVoucherCubit>()) {
    await getIt.unregister<ReceiptVoucherCubit>();
  }
  if (getIt.isRegistered<PurchasesCubit>()) {
    await getIt.unregister<PurchasesCubit>();
  }
  if (getIt.isRegistered<PurchaseFormCubit>()) {
    await getIt.unregister<PurchaseFormCubit>();
  }
  if (getIt.isRegistered<PurchaseRepository>()) {
    await getIt.unregister<PurchaseRepository>();
  }
  if (getIt.isRegistered<SalesCubit>()) {
    await getIt.unregister<SalesCubit>();
  }
  if (getIt.isRegistered<PosCubit>()) {
    await getIt.unregister<PosCubit>();
  }
  if (getIt.isRegistered<SaleRepository>()) {
    await getIt.unregister<SaleRepository>();
  }
  if (getIt.isRegistered<PartiesCubit>()) {
    await getIt.unregister<PartiesCubit>();
  }
  if (getIt.isRegistered<PartyRepository>()) {
    await getIt.unregister<PartyRepository>();
  }
  if (getIt.isRegistered<InventoryCubit>()) {
    await getIt.unregister<InventoryCubit>();
  }
  if (getIt.isRegistered<InventoryRepository>()) {
    await getIt.unregister<InventoryRepository>();
  }
  if (getIt.isRegistered<ProductionRepository>()) {
    await getIt.unregister<ProductionRepository>();
  }
  if (getIt.isRegistered<StockCountRepository>()) {
    await getIt.unregister<StockCountRepository>();
  }
  if (getIt.isRegistered<WarehouseRepository>()) {
    await getIt.unregister<WarehouseRepository>();
  }
  if (getIt.isRegistered<BomRepository>()) {
    await getIt.unregister<BomRepository>();
  }
  if (getIt.isRegistered<MrpRepository>()) {
    await getIt.unregister<MrpRepository>();
  }
  if (getIt.isRegistered<WorkOrderRepository>()) {
    await getIt.unregister<WorkOrderRepository>();
  }
  if (getIt.isRegistered<ProductsCubit>()) {
    await getIt.unregister<ProductsCubit>();
  }
  if (getIt.isRegistered<ProductRepository>()) {
    await getIt.unregister<ProductRepository>();
  }
  if (getIt.isRegistered<ActivationCubit>()) {
    await getIt.unregister<ActivationCubit>();
  }
  if (getIt.isRegistered<ActivationRepository>()) {
    await getIt.unregister<ActivationRepository>();
  }
  if (getIt.isRegistered<InvoiceRevisionRepository>()) {
    await getIt.unregister<InvoiceRevisionRepository>();
  }
  if (getIt.isRegistered<HistoricalReturnCreditReconciliation>()) {
    await getIt.unregister<HistoricalReturnCreditReconciliation>();
  }
  if (getIt.isRegistered<PostingGateway>()) {
    await getIt.unregister<PostingGateway>();
  }
  if (getIt.isRegistered<LocalPostingAuthorizer>()) {
    await getIt.unregister<LocalPostingAuthorizer>();
  }
  if (getIt.isRegistered<LocalPostingApprovals>()) {
    await getIt.unregister<LocalPostingApprovals>();
  }
  if (getIt.isRegistered<AppDatabase>()) {
    await getIt.unregister<AppDatabase>();
  }

  // Register local SQLite database
  getIt.registerLazySingleton<AppDatabase>(() => testDb ?? AppDatabase());

  // Device licence credentials: loaded once so sync auth headers and the
  // posting authorizer share the cached licence/device token. Test widgets
  // keep credentials in memory instead of touching the platform keystore.
  final DeviceLicenceStore licenceStore = testDb != null
      ? InMemoryDeviceLicenceStore()
      : SecureDeviceLicenceStore();
  await licenceStore.load();
  final Map<String, List<int>> licencePublicKeys =
      configuredLicencePublicKeys();
  final DeviceLicenceVerifier? licenceVerifier = licencePublicKeys.isEmpty
      ? null
      : DeviceLicenceVerifier.keyring(
          licencePublicKeys,
          defaultKeyId: configuredLicenceDefaultKeyId(),
        );

  if (getIt.isRegistered<CommercialClient>()) {
    await getIt.unregister<CommercialClient>();
  }
  if (isServerConfigured) {
    getIt.registerSingleton(CommercialClient(serverBaseUrl, licenceStore, licenceVerifier));
  }

  // App appearance (theme mode and language persisted on device)
  getIt.registerLazySingleton<ThemeCubit>(
    () => ThemeCubit(storage: SecureThemeModeStorage()),
  );
  getIt.registerLazySingleton<LocaleCubit>(
    () => LocaleCubit(storage: SecureLocaleStorage()),
  );
  getIt.registerLazySingleton<LocalPostingApprovals>(
    () => LocalPostingApprovals(
      getIt<AppDatabase>(),
      getIt<StaffAuthService>(),
      getIt<PolicyRepository>(),
    ),
  );
  getIt.registerLazySingleton<LocalPostingAuthorizer>(
    () => LocalPostingAuthorizer(
      getIt<AppDatabase>(),
      getIt<StaffAuthService>(),
      getIt<LocalPostingApprovals>(),
      licenceStore: licenceStore,
      licenceVerifier: licenceVerifier,
    ),
  );
  getIt.registerLazySingleton<PostingGateway>(
    () => PostingGateway(
      getIt<AppDatabase>(),
      getIt<LocalPostingAuthorizer>(),
      // Milestone telemetry follows the committed event, never a replay.
      onPosted:
          isServerConfigured && getIt.isRegistered<OperatorControlService>()
          ? (action) => getIt<OperatorControlService>().trackPosting(action)
          : null,
    ),
  );
  getIt.registerLazySingleton<InvoiceRevisionRepository>(
    () => InvoiceRevisionRepositoryImpl(
      getIt<AppDatabase>(),
      getIt<PostingGateway>(),
      getIt<LocalPostingAuthorizer>(),
    ),
  );
  getIt.registerLazySingleton<HistoricalReturnCreditReconciliation>(
    () => HistoricalReturnCreditReconciliation(
      getIt<AppDatabase>(),
      getIt<PostingGateway>(),
      getIt<LocalPostingAuthorizer>(),
    ),
  );

  // Feature: Activation
  getIt.registerLazySingleton<ActivationRepository>(
    () => ActivationRepositoryImpl(
      getIt<AppDatabase>(),
      credentials: pinCredentials,
      client: isServerConfigured
          ? HttpActivationClient(baseUrl: serverBaseUrl)
          : null,
      licenceStore: licenceStore,
      licenceVerifier: licenceVerifier,
    ),
  );
  getIt.registerFactory<ActivationCubit>(
    () => ActivationCubit(
      getIt<ActivationRepository>(),
      staffRepository: getIt<StaffRepository>(),
      staffAuthService: getIt<StaffAuthService>(),
      telemetry: getIt.isRegistered<OperatorControlService>()
          ? getIt<OperatorControlService>()
          : null,
    ),
  );

  // Feature: Products
  getIt.registerLazySingleton<ProductRepository>(
    () => ProductRepositoryImpl(
      getIt<AppDatabase>(),
      authorizer: getIt<StaffAccessAuthorizer>(),
    ),
  );
  getIt.registerFactory<ProductsCubit>(
    () => ProductsCubit(getIt<ProductRepository>()),
  );

  // Feature: Inventory
  getIt.registerLazySingleton<InventoryRepository>(
    () => InventoryRepositoryImpl(
      getIt<AppDatabase>(),
      authorizer: getIt<StaffAccessAuthorizer>(),
      postingGateway: getIt<PostingGateway>(),
    ),
  );
  getIt.registerLazySingleton<ProductionRepository>(
    () => ProductionRepositoryImpl(
      getIt<AppDatabase>(),
      getIt<StaffAccessAuthorizer>(),
      getIt<PostingGateway>(),
    ),
  );
  getIt.registerLazySingleton<WarehouseRepository>(
    () => WarehouseRepositoryImpl(
      getIt<AppDatabase>(),
      authorizer: getIt<StaffAccessAuthorizer>(),
    ),
  );
  getIt.registerLazySingleton<BomRepository>(
    () => BomRepositoryImpl(
      getIt<AppDatabase>(),
      authorizer: getIt<StaffAccessAuthorizer>(),
    ),
  );
  getIt.registerLazySingleton<MrpRepository>(
    () => MrpRepositoryImpl(
      getIt<AppDatabase>(),
      authorizer: getIt<StaffAccessAuthorizer>(),
    ),
  );
  getIt.registerLazySingleton<WorkOrderRepository>(
    () => WorkOrderRepositoryImpl(
      getIt<AppDatabase>(),
      getIt<PostingGateway>(),
      authorizer: getIt<StaffAccessAuthorizer>(),
    ),
  );
  getIt.registerLazySingleton<StockCountRepository>(
    () => StockCountRepositoryImpl(
      getIt<AppDatabase>(),
      getIt<StaffAuthService>(),
      getIt<InventoryRepository>(),
      postingGateway: getIt<PostingGateway>(),
    ),
  );
  getIt.registerFactory<InventoryCubit>(
    () => InventoryCubit(getIt<InventoryRepository>()),
  );

  // Feature: Parties & Money Accounts
  getIt.registerLazySingleton<PartyRepository>(
    () => PartyRepositoryImpl(
      getIt<AppDatabase>(),
      authorizer: getIt<StaffAccessAuthorizer>(),
      postingGateway: getIt<PostingGateway>(),
    ),
  );
  getIt.registerFactory<PartiesCubit>(
    () => PartiesCubit(getIt<PartyRepository>()),
  );

  // Feature: Sales & POS Engine
  getIt.registerLazySingleton<SaleRepository>(
    () => SaleRepositoryImpl(
      getIt<AppDatabase>(),
      getIt<LocalPostingAuthorizer>(),
      getIt<PostingGateway>(),
    ),
  );
  getIt.registerFactory<PosCubit>(
    () => PosCubit(
      saleRepository: getIt<SaleRepository>(),
      productRepository: getIt<ProductRepository>(),
      partyRepository: getIt<PartyRepository>(),
      activationRepository: getIt<ActivationRepository>(),
      staffAuth: getIt<StaffAuthService>(),
      settingsRepository: getIt<SettingsRepository>(),
      barcodeScanner: getIt<BarcodeScannerService>(),
    ),
  );
  getIt.registerFactory<SalesCubit>(() => SalesCubit(getIt<SaleRepository>()));

  // Feature: Purchases & Supplier Invoicing
  getIt.registerLazySingleton<PurchaseRepository>(
    () => PurchaseRepositoryImpl(getIt<AppDatabase>(), getIt<PostingGateway>(),
      onReceipt: (purchase, products) async {
        final scope = await CommercialScope.current(
          ValueFeature.lostSales, AppCapability.createPurchase,
        );
        if (scope != null && scope.merchantId == purchase.merchantId &&
            scope.branchId == purchase.branchId) {
          await MissedDemandService(scope).markAvailable(products);
        }
      },
    ),
  );
  getIt.registerFactory<PurchaseFormCubit>(
    () => PurchaseFormCubit(
      purchaseRepository: getIt<PurchaseRepository>(),
      productRepository: getIt<ProductRepository>(),
      partyRepository: getIt<PartyRepository>(),
      activationRepository: getIt<ActivationRepository>(),
      settingsRepository: getIt<SettingsRepository>(),
    ),
  );
  getIt.registerFactory<PurchasesCubit>(
    () => PurchasesCubit(getIt<PurchaseRepository>()),
  );

  // Feature: Vouchers ("قبضت" & "دفعت")
  getIt.registerFactory<ReceiptVoucherCubit>(
    () => ReceiptVoucherCubit(getIt<PartyRepository>()),
  );
  getIt.registerFactory<DisbursementVoucherCubit>(
    () => DisbursementVoucherCubit(getIt<PartyRepository>()),
  );

  // Feature: Expenses ("صرفت")
  getIt.registerLazySingleton<ExpenseRepository>(
    () => ExpenseRepositoryImpl(
      getIt<AppDatabase>(),
      getIt<LocalPostingAuthorizer>(),
    ),
  );
  getIt.registerFactory<ExpenseFormCubit>(
    () =>
        ExpenseFormCubit(getIt<ExpenseRepository>(), getIt<PartyRepository>()),
  );
  getIt.registerFactory<ExpensesListCubit>(
    () => ExpensesListCubit(getIt<ExpenseRepository>()),
  );

  // Feature: Shifts & Reconciliation
  getIt.registerLazySingleton<ShiftRepository>(
    () => ShiftRepositoryImpl(
      getIt<AppDatabase>(),
      getIt<LocalPostingAuthorizer>(),
    ),
  );
  getIt.registerFactory<ShiftCubit>(() => ShiftCubit(getIt<ShiftRepository>()));

  // Feature: Returns, Exchanges & Cancellations
  getIt.registerLazySingleton<ReturnRepository>(
    () => ReturnRepositoryImpl(
      getIt<AppDatabase>(),
      getIt<SaleRepository>(),
      getIt<LocalPostingAuthorizer>(),
    ),
  );
  getIt.registerFactory<ReturnCubit>(
    () => ReturnCubit(
      returnRepository: getIt<ReturnRepository>(),
      saleRepository: getIt<SaleRepository>(),
      purchaseRepository: getIt<PurchaseRepository>(),
      partyRepository: getIt<PartyRepository>(),
    ),
  );
  getIt.registerFactory<ExchangeCubit>(
    () => ExchangeCubit(
      returnRepository: getIt<ReturnRepository>(),
      saleRepository: getIt<SaleRepository>(),
      partyRepository: getIt<PartyRepository>(),
    ),
  );
  getIt.registerFactory<ReturnsListCubit>(
    () => ReturnsListCubit(getIt<ReturnRepository>()),
  );

  // Feature: Roles, Staff Permissions & Approval Engine
  getIt.registerLazySingleton<StaffRepository>(
    () => StaffRepositoryImpl.forActiveDevice(
      getIt<AppDatabase>(),
      () => getIt<StaffAuthService>().activeSession,
      credentials: pinCredentials,
    ),
  );
  getIt.registerLazySingleton<PolicyRepository>(
    () => PolicyRepositoryImpl(
      getIt<AppDatabase>(),
      authorizer: getIt<StaffAccessAuthorizer>(),
    ),
  );
  getIt.registerLazySingleton<ApprovalRepository>(
    () => ApprovalRepositoryImpl(getIt<AppDatabase>()),
  );
  getIt.registerLazySingleton<StaffAuthService>(
    () => StaffAuthServiceImpl(
      getIt<StaffRepository>(),
      getIt<ActivationRepository>(),
      db: getIt<AppDatabase>(),
    ),
  );
  getIt.registerLazySingleton<StaffAccessAuthorizer>(
    () =>
        StaffAccessAuthorizer(getIt<AppDatabase>(), getIt<StaffAuthService>()),
  );
  getIt.registerLazySingleton<ApprovalService>(
    () => ApprovalServiceImpl(getIt<PolicyRepository>()),
  );

  getIt.registerLazySingleton<StaffAuthCubit>(
    () => StaffAuthCubit(getIt<StaffAuthService>()),
  );
  getIt.registerFactory<StaffManagementCubit>(
    () => StaffManagementCubit(getIt<StaffRepository>()),
  );
  getIt.registerFactory<PolicySettingsCubit>(
    () => PolicySettingsCubit(getIt<PolicyRepository>()),
  );
  getIt.registerFactory<ApprovalAuditCubit>(
    () => ApprovalAuditCubit(getIt<ApprovalRepository>()),
  );

  // Feature: Reporting, Analytics & Daily Closing
  getIt.registerLazySingleton<CsvExportService>(() => CsvExportService());
  getIt.registerLazySingleton<BranchBusinessTimeSettings>(
    () => BranchBusinessTimeSettings(
      getIt<AppDatabase>(),
      getIt<PostingGateway>(),
      getIt<LocalPostingAuthorizer>(),
    ),
  );
  getIt.registerLazySingleton<ReportRepository>(
    () => ReportRepositoryImpl(
      getIt<AppDatabase>(),
      authorizer: getIt<StaffAccessAuthorizer>(),
    ),
  );
  getIt.registerFactory<ReportsCubit>(
    () => ReportsCubit(getIt<ReportRepository>(), getIt<CsvExportService>()),
  );

  // Feature: Backup, Recovery & Data Portability
  getIt.registerLazySingleton<BackupSerializer>(
    () => BackupSerializer(
      getIt<AppDatabase>(),
      authorizer: getIt<StaffAccessAuthorizer>(),
    ),
  );
  getIt.registerLazySingleton<BackupDeserializer>(
    () => BackupDeserializer(
      getIt<AppDatabase>(),
      currentSession: () => getIt<StaffAuthService>().activeSession,
      credentials: pinCredentials,
    ),
  );
  getIt.registerLazySingleton<BackupRepository>(
    () => BackupRepositoryImpl(
      getIt<BackupSerializer>(),
      getIt<BackupDeserializer>(),
      db: getIt<AppDatabase>(),
      runWithSyncSuspended: <T>(Future<T> Function() action) {
        final sync = getIt<SyncRepository>();
        if (sync is SyncRepositoryImpl) return sync.runExclusive(action);
        return action();
      },
    ),
  );
  getIt.registerFactory<BackupCubit>(
    () => BackupCubit(
      getIt<BackupRepository>(),
      telemetry: getIt.isRegistered<OperatorControlService>()
          ? getIt<OperatorControlService>()
          : null,
    ),
  );

  // Feature: Cloud Sync & Outbox Pattern
  getIt.registerLazySingleton<ConnectivityService>(
    () => ConnectivityService(autoStart: testDb == null),
    dispose: (service) => service.dispose(),
  );
  final ServerCloudSyncClient? cloudSyncClient = isServerConfigured
      ? ServerCloudSyncClient(
          baseUrl: serverBaseUrl,
          authHeaders: () {
            final token = licenceStore.cached?.deviceToken;
            return token == null || token.isEmpty
                ? const <String, String>{}
                : {'Authorization': 'Bearer $token'};
          },
        )
      : null;
  if (cloudSyncClient != null) {
    getIt.registerSingleton<OwnerCloudClient>(cloudSyncClient);
  }
  getIt.registerLazySingleton<OperatorControlService>(
    () => OperatorControlServiceImpl(
      getIt<AppDatabase>(),
      client: cloudSyncClient,
      platform: defaultTargetPlatform.name,
    ),
  );
  getIt.registerLazySingleton<SyncRepository>(
    () => SyncRepositoryImpl(
      getIt<AppDatabase>(),
      // The real client is wired only when the build carries a server URL;
      // unprovisioned builds keep local-only operation.
      cloudSyncClient,
      getIt<ConnectivityService>(),
      licenceStore: licenceStore,
      licenceVerifier: licenceVerifier,
      operatorControl: getIt<OperatorControlService>(),
      onDeviceStatusChanged: () => getIt<ActivationRepository>().notifyStatusChanged(),
      refreshProfile: cloudSyncClient == null ? null : (merchantId) =>
        ProfileSync(getIt<AppDatabase>()).refresh(merchantId,
          (change) => getIt<CommercialClient>().deviceRequest('profile',change)),
      branchTotals: (status) => buildBranchTotals(
        getIt<AppDatabase>(),
        getIt<ShiftRepository>(),
        status,
      ),
      onEmployeeDisabled: (userId) {
        final auth = getIt<StaffAuthService>();
        if (!auth.isLocked && auth.activeSession?.userId == userId) {
          auth.lockSession();
        }
      },
    ),
  );
  getIt.registerFactoryParam<SyncCubit, String?, String?>(
    (merchantId, branchId) => SyncCubit(
      syncRepository: getIt<SyncRepository>(),
      connectivityService: getIt<ConnectivityService>(),
      merchantId: merchantId ?? '',
      branchId: branchId,
    ),
  );

  // Feature: Merchant Business & Tax Settings + Documents & Scanner
  getIt.registerLazySingleton<BusinessDocumentService>(
    () => const BusinessDocumentService(),
  );
  getIt.registerLazySingleton<ReceiptPrinterService>(
    () => const TcpReceiptPrinterService(),
  );
  getIt.registerLazySingleton<BarcodeScannerService>(
    () => const UnavailableCameraBarcodeScanner(),
  );
  getIt.registerLazySingleton<ExportDestination>(
    () => const ExportDestination(),
  );
  getIt.registerLazySingleton<SettingsRepository>(
    () => SettingsRepositoryImpl(
      getIt<AppDatabase>(),
      authorizer: getIt<StaffAccessAuthorizer>(),
    ),
  );

  // Feature: Owner Remote Experience & Decision Inbox
  getIt.registerLazySingleton<OwnerRemoteRepository>(
    () => OwnerRemoteRepositoryImpl(
      db: getIt<AppDatabase>(),
      staffAuth: getIt<StaffAuthService>(),
      syncRepo: getIt<SyncRepository>(),
      reports: getIt<ReportRepository>(),
      cloudClient: cloudSyncClient,
      usesOwnerDevice: () {
        final token = licenceStore.cached?.licenceToken;
        if (token == null || licenceVerifier == null) return false;
        return !licenceVerifier.verify(token).isWriter;
      },
      shiftRepo: getIt<ShiftRepository>(),
    ),
  );
  getIt.registerFactoryParam<OwnerPulseCubit, String?, String?>(
    (merchantId, branchId) => OwnerPulseCubit(
      repository: getIt<OwnerRemoteRepository>(),
      merchantId: merchantId ?? '',
      initialBranchId: branchId,
    ),
  );
  getIt.registerFactoryParam<DecisionInboxCubit, String?, String?>(
    (merchantId, branchId) => DecisionInboxCubit(
      repository: getIt<OwnerRemoteRepository>(),
      merchantId: merchantId ?? '',
      branchId: branchId,
    ),
  );
}
