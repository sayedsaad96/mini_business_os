import 'user_role.dart';

/// Explicit operational and administrative capabilities enforced across routes,
/// repositories, reports, exports, and home navigation.
enum AppCapability {
  viewHome,
  viewProducts,
  manageProducts,
  viewInventory,
  manageInventory,
  viewParties,
  manageParties,
  createSale,
  viewSales,
  createPurchase,
  viewPurchases,
  recordReceipt,
  recordDisbursement,
  viewExpenses,
  createExpense,
  reverseExpense,
  manageShifts,
  viewReturns,
  createReturn,
  createExchange,
  viewReports,
  viewProfitReports,
  exportReports,
  manageStaff,
  managePolicies,
  viewAuditLogs,
  manageBackupRestore,
  viewOwnerControl,
  manageSettings,
}

/// Returns the explicit capability set granted to [role].
///
/// Missing roles or unknown actions never inherit implicit permissions.
Set<AppCapability> capabilitiesForRole(UserRole role) {
  switch (role) {
    case UserRole.owner:
      return Set<AppCapability>.unmodifiable(AppCapability.values);

    case UserRole.manager:
      return const {
        AppCapability.viewHome,
        AppCapability.viewProducts,
        AppCapability.manageProducts,
        AppCapability.viewInventory,
        AppCapability.manageInventory,
        AppCapability.viewParties,
        AppCapability.manageParties,
        AppCapability.createSale,
        AppCapability.viewSales,
        AppCapability.createPurchase,
        AppCapability.viewPurchases,
        AppCapability.recordReceipt,
        AppCapability.recordDisbursement,
        AppCapability.viewExpenses,
        AppCapability.createExpense,
        AppCapability.manageShifts,
        AppCapability.viewReturns,
        AppCapability.createReturn,
        AppCapability.createExchange,
        AppCapability.viewReports,
        AppCapability.viewProfitReports,
        AppCapability.exportReports,
      };

    case UserRole.cashier:
      return const {
        AppCapability.viewHome,
        AppCapability.viewProducts,
        AppCapability.viewInventory,
        AppCapability.viewParties,
        AppCapability.createSale,
        AppCapability.viewSales,
        AppCapability.recordReceipt,
        AppCapability.viewExpenses,
        AppCapability.createExpense,
        AppCapability.manageShifts,
        AppCapability.viewReturns,
        AppCapability.createReturn,
        AppCapability.createExchange,
      };

    case UserRole.accountant:
      return const {
        AppCapability.viewHome,
        AppCapability.viewProducts,
        AppCapability.viewInventory,
        AppCapability.viewParties,
        AppCapability.manageParties,
        AppCapability.viewSales,
        AppCapability.createPurchase,
        AppCapability.viewPurchases,
        AppCapability.recordReceipt,
        AppCapability.recordDisbursement,
        AppCapability.viewExpenses,
        AppCapability.createExpense,
        AppCapability.manageShifts,
        AppCapability.viewReturns,
        AppCapability.createReturn,
        AppCapability.viewReports,
        AppCapability.viewProfitReports,
        AppCapability.exportReports,
      };

    case UserRole.viewer:
      return const {
        AppCapability.viewHome,
        AppCapability.viewProducts,
        AppCapability.viewInventory,
        AppCapability.viewParties,
        AppCapability.viewSales,
        AppCapability.viewPurchases,
        AppCapability.viewExpenses,
        AppCapability.viewReturns,
        AppCapability.viewReports,
      };
  }
}
