import 'package:mini_business_os/core/posting/posting_context.dart';

import 'user_role.dart';

/// Explicit operational and administrative capabilities enforced across routes,
/// repositories, reports, exports, and home navigation.
enum AppCapability {
  viewHome,
  viewProducts,
  manageProducts,
  viewInventory,
  manageInventory,
  viewManufacturing,
  manageManufacturing,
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
        AppCapability.viewManufacturing,
        AppCapability.manageManufacturing,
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
        AppCapability.viewManufacturing,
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
        AppCapability.viewManufacturing,
        AppCapability.viewParties,
        AppCapability.viewSales,
        AppCapability.viewPurchases,
        AppCapability.viewExpenses,
        AppCapability.viewReturns,
        AppCapability.viewReports,
      };
  }
}

/// The capability that authorizes a gateway posting [action].
///
/// Routes, screens and the posting authorizer all read the same role matrix
/// through this mapping, so a role can never reach a posting from the
/// repository that its screens deny, or the other way round. Actions with no
/// capability of their own return null and keep the explicit role sets held
/// by the posting authorizer.
AppCapability? capabilityForPostingAction(String action) => switch (action) {
  saleCheckoutAction => AppCapability.createSale,
  saleReturnAction ||
  saleVoidAction ||
  purchaseReturnAction ||
  purchaseVoidAction => AppCapability.createReturn,
  saleExchangeAction => AppCapability.createExchange,
  purchaseReceiveAction => AppCapability.createPurchase,
  expenseRecordAction => AppCapability.createExpense,
  expenseReverseAction => AppCapability.reverseExpense,
  shiftOpenAction || shiftCloseAction => AppCapability.manageShifts,
  moneyTransferAction ||
  partyTransactionAction ||
  moneyAccountOpenAction => AppCapability.manageParties,
  stockMovementAction => AppCapability.manageInventory,
  customerReceiptAction => AppCapability.recordReceipt,
  supplierPaymentAction => AppCapability.recordDisbursement,
  branchBusinessTimeChangeAction => AppCapability.manageSettings,
  _ when isChequePostingAction(action) =>
    action.endsWith('.customer')
        ? AppCapability.recordReceipt
        : AppCapability.recordDisbursement,
  _ => null,
};
