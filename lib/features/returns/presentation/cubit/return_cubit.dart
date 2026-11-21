import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/money/money.dart';
import '../../../../core/quantity/quantity.dart';
import '../../../auth/domain/models/posting_approval_required.dart';
import '../../../parties/domain/models/money_account.dart';
import '../../../parties/domain/repositories/party_repository.dart';
import '../../../purchases/domain/repositories/purchase_repository.dart';
import '../../../sales/domain/repositories/sale_repository.dart';
import '../../domain/models/return_enums.dart';
import '../../domain/models/return_item_record.dart';
import '../../domain/models/return_record.dart';
import '../../domain/repositories/return_repository.dart';
import 'return_state.dart';

class ReturnCubit extends Cubit<ReturnState> {
  final ReturnRepository _returnRepo;
  final SaleRepository _saleRepo;
  final PurchaseRepository _purchaseRepo;
  final PartyRepository _partyRepo;
  static const _uuid = Uuid();

  ReturnCubit({
    required ReturnRepository returnRepository,
    required SaleRepository saleRepository,
    required PurchaseRepository purchaseRepository,
    required PartyRepository partyRepository,
  })  : _returnRepo = returnRepository,
        _saleRepo = saleRepository,
        _purchaseRepo = purchaseRepository,
        _partyRepo = partyRepository,
        super(const ReturnState());

  /// Initializes return flow for an existing sales invoice
  Future<void> loadForSale({
    required String saleId,
    required String merchantId,
    String? branchId,
  }) async {
    emit(state.copyWith(isLoading: true, errorMessage: null));
    try {
      final sale = await _saleRepo.getSaleById(saleId);
      if (sale == null || sale.merchantId != merchantId ||
          (branchId != null && sale.branchId != branchId)) {
        emit(state.copyWith(isLoading: false, errorMessage: 'فاتورة المبيعات غير موجودة'));
        return;
      }
      final saleItems = await _saleRepo.getSaleItems(saleId);
      final accounts = await _partyRepo.getMoneyAccounts(
        merchantId: merchantId, branchId: sale.branchId,
      );

      final items = saleItems.map((si) {
        return ReturnItemRecord(
          sourceInvoiceItemId: si.id,
          id: _uuid.v4(),
          returnId: '',
          productId: si.productId,
          productName: si.productName,
          unitId: si.unitId,
          unitName: si.unitName,
          baseUnitMultiplier: si.baseUnitMultiplier,
          quantity: si.quantity,
          unitCost: si.costPriceSnapshot,
          unitPrice: si.unitPrice,
          totalAmount: si.totalPrice,
          condition: ReturnCondition.resaleable,
        );
      }).toList();

      final defaultAccount = accounts.where((a) => a.type == MoneyAccountType.cash).firstOrNull ??
          (accounts.isNotEmpty ? accounts.first : null);

      emit(state.copyWith(
        isLoading: false,
        sourceInvoiceId: sale.id,
        sourceInvoiceNumber: sale.invoiceNumber,
        partyId: sale.customerId,
        partyName: sale.customerName ?? 'عميل نقدي',
        returnType: ReturnType.saleReturn,
        items: items,
        moneyAccounts: accounts,
        selectedMoneyAccountId: defaultAccount?.id,
      ));
    } catch (e) {
      emit(state.copyWith(isLoading: false, errorMessage: 'فشل تحميل بيانات الفاتورة: $e'));
    }
  }

  /// Initializes return flow for an existing purchase invoice
  Future<void> loadForPurchase({
    required String purchaseId,
    required String merchantId,
    String? branchId,
  }) async {
    emit(state.copyWith(isLoading: true, errorMessage: null));
    try {
      final purchase = await _purchaseRepo.getPurchaseById(purchaseId);
      if (purchase == null || purchase.merchantId != merchantId ||
          (branchId != null && purchase.branchId != branchId)) {
        emit(state.copyWith(isLoading: false, errorMessage: 'فاتورة المشتريات غير موجودة'));
        return;
      }
      final purchaseItems = await _purchaseRepo.getPurchaseItems(purchaseId);
      final accounts = await _partyRepo.getMoneyAccounts(
        merchantId: merchantId, branchId: purchase.branchId,
      );

      final items = purchaseItems.map((pi) {
        return ReturnItemRecord(
          id: _uuid.v4(),
          returnId: '',
          productId: pi.productId,
          productName: pi.productName,
          unitId: pi.unitId,
          unitName: pi.unitName,
          baseUnitMultiplier: pi.baseUnitMultiplier,
          quantity: pi.quantity,
          unitCost: pi.unitCost,
          unitPrice: pi.unitCost,
          totalAmount: pi.totalCost,
          condition: ReturnCondition.resaleable,
        );
      }).toList();

      final defaultAccount = accounts.where((a) => a.type == MoneyAccountType.cash).firstOrNull ??
          (accounts.isNotEmpty ? accounts.first : null);

      emit(state.copyWith(
        isLoading: false,
        sourceInvoiceId: purchase.id,
        sourceInvoiceNumber: purchase.invoiceNumber,
        partyId: purchase.supplierId,
        partyName: purchase.supplierName ?? 'مورد',
        returnType: ReturnType.purchaseReturn,
        refundMethod: RefundMethod.customerBalance, // default for supplier return
        items: items,
        moneyAccounts: accounts,
        selectedMoneyAccountId: defaultAccount?.id,
      ));
    } catch (e) {
      emit(state.copyWith(isLoading: false, errorMessage: 'فشل تحميل بيانات الفاتورة: $e'));
    }
  }

  /// Initializes return flow for direct / ad-hoc returns (no receipt)
  Future<void> loadDirectReturnPrerequisites({
    required String merchantId,
    required String branchId,
    ReturnType returnType = ReturnType.saleReturn,
  }) async {
    emit(state.copyWith(isLoading: true, errorMessage: null));
    try {
      final accounts = await _partyRepo.getMoneyAccounts(merchantId: merchantId, branchId: branchId);
      final defaultAccount = accounts.where((a) => a.type == MoneyAccountType.cash).firstOrNull ??
          (accounts.isNotEmpty ? accounts.first : null);

      emit(state.copyWith(
        isLoading: false,
        returnType: returnType,
        items: [],
        moneyAccounts: accounts,
        selectedMoneyAccountId: defaultAccount?.id,
      ));
    } catch (e) {
      emit(state.copyWith(isLoading: false, errorMessage: 'فشل تحميل البيانات: $e'));
    }
  }

  void updateItemQuantity(int index, Quantity newQty) {
    if (state.isSubmitting || isClosed) return;
    if (index < 0 || index >= state.items.length) return;
    final updatedList = List<ReturnItemRecord>.from(state.items);
    final current = updatedList[index];

    final total = Money((current.unitPrice.minorUnits * newQty.toDouble()).round());
    updatedList[index] = current.copyWith(
      quantity: newQty,
      totalAmount: total,
    );
    emit(state.copyWith(items: updatedList));
  }

  void toggleItemCondition(int index, ReturnCondition condition) {
    if (state.isSubmitting || isClosed) return;
    if (index < 0 || index >= state.items.length) return;
    final updatedList = List<ReturnItemRecord>.from(state.items);
    updatedList[index] = updatedList[index].copyWith(condition: condition);
    emit(state.copyWith(items: updatedList));
  }

  void removeItem(int index) {
    if (state.isSubmitting || isClosed) return;
    if (index < 0 || index >= state.items.length) return;
    final updatedList = List<ReturnItemRecord>.from(state.items)..removeAt(index);
    emit(state.copyWith(items: updatedList));
  }

  void addItem(ReturnItemRecord item) {
    if (state.isSubmitting || isClosed) return;
    final updatedList = List<ReturnItemRecord>.from(state.items)..add(item);
    emit(state.copyWith(items: updatedList));
  }

  void setRefundMethod(RefundMethod method) {
    if (state.isSubmitting || isClosed) return;
    emit(state.copyWith(refundMethod: method));
  }

  void setMoneyAccount(String? accountId) {
    if (state.isSubmitting || isClosed) return;
    emit(state.copyWith(selectedMoneyAccountId: accountId));
  }

  void setNotes(String? notes) {
    if (state.isSubmitting || isClosed) return;
    emit(state.copyWith(notes: notes));
  }

  Future<void> submitReturn({
    required String merchantId,
    required String branchId,
    Future<String?> Function(PostingApprovalRequired)? requestApproval,
  }) async {
    if (state.isSubmitting || isClosed) return;
    if (state.items.isEmpty) {
      emit(state.copyWith(errorMessage: 'يرجى اختيار صنف واحد على الأقل للإرجاع'));
      return;
    }
    if (state.totalAmount.minorUnits <= 0) {
      emit(state.copyWith(errorMessage: 'إجمالي المرتجع يجب أن يكون أكبر من الصفر'));
      return;
    }
    if (state.refundMethod == RefundMethod.cash && (state.selectedMoneyAccountId == null || state.selectedMoneyAccountId!.isEmpty)) {
      emit(state.copyWith(errorMessage: 'يرجى اختيار الخزينة المسحوب منها'));
      return;
    }

    emit(state.copyWith(isSubmitting: true, errorMessage: null));

    try {
      final returnId = _uuid.v4();
      final record = ReturnRecord(
        id: returnId,
        merchantId: merchantId,
        branchId: branchId,
        returnNumber: '',
        returnType: state.returnType,
        sourceInvoiceId: state.sourceInvoiceId,
        sourceInvoiceNumber: state.sourceInvoiceNumber,
        partyId: state.partyId,
        partyName: state.partyName,
        subtotal: state.totalAmount,
        totalAmount: state.totalAmount,
        refundMethod: state.refundMethod,
        moneyAccountId: state.selectedMoneyAccountId,
        notes: state.notes,
        createdAt: DateTime.now(),
      );

      final itemsWithReturnId = state.items.map((i) => i.copyWith(returnId: returnId)).toList();

      Future<void> post([String? approvalId]) {
        if (record.returnType == ReturnType.saleReturn) {
          return _returnRepo.processSaleReturn(
          returnRecord: record,
          items: itemsWithReturnId,
          sourceSaleId: record.sourceInvoiceId,
          approvalId: approvalId,
        );
        }
        return _returnRepo.processPurchaseReturn(
          returnRecord: record,
          items: itemsWithReturnId,
          sourcePurchaseId: record.sourceInvoiceId,
          approvalId: approvalId,
        );
      }
      try {
        await post();
      } on PostingApprovalRequired catch (review) {
        if (requestApproval == null) rethrow;
        final approvalId = await requestApproval(review);
        if (isClosed) return;
        if (approvalId == null) {
          emit(state.copyWith(isSubmitting: false));
          return;
        }
        await post(approvalId);
      }
      if (isClosed) return;

      emit(state.copyWith(
        isSubmitting: false,
        isSuccess: true,
        createdReturnId: returnId,
      ));
    } catch (e) {
      if (isClosed) return;
      emit(state.copyWith(isSubmitting: false, errorMessage: 'فشل حفظ المرتجع: $e'));
    }
  }
}
