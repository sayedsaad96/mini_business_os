import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/l10n/app_locale_state.dart';
import '../../../../core/money/money.dart';
import '../../../../core/quantity/quantity.dart';
import '../../../auth/domain/models/checkout_approval_required.dart';
import '../../../auth/domain/models/posting_approval_required.dart';
import '../../../parties/domain/models/money_account.dart';
import '../../../parties/domain/repositories/party_repository.dart';
import '../../../products/domain/models/product.dart';
import '../../../sales/domain/models/sale_invoice.dart';
import '../../../sales/domain/models/sale_item.dart';
import '../../../sales/domain/models/sale_payment.dart';
import '../../../sales/domain/repositories/sale_repository.dart';
import '../../domain/models/exchange_cart.dart';
import '../../domain/models/return_enums.dart';
import '../../domain/models/return_item_record.dart';
import '../../domain/models/return_record.dart';
import '../../domain/models/source_return_pricing.dart';
import '../../domain/repositories/return_repository.dart';
import '../../../inventory/domain/models/roll.dart';
import 'exchange_state.dart';

class ExchangeCubit extends Cubit<ExchangeState> {
  final ReturnRepository _returnRepo;
  final SaleRepository _saleRepo;
  final PartyRepository _partyRepo;
  static const _uuid = Uuid();
  Map<String, SourceReturnPricing> _sourcePricing = {};

  ExchangeCubit({
    required ReturnRepository returnRepository,
    required SaleRepository saleRepository,
    required PartyRepository partyRepository,
  }) : _returnRepo = returnRepository,
       _saleRepo = saleRepository,
       _partyRepo = partyRepository,
       super(const ExchangeState());

  Future<void> loadPrerequisites({
    required String merchantId,
    required String branchId,
    String? sourceSaleId,
  }) async {
    _sourcePricing = {};
    emit(ExchangeState(isLoading: true, sourceSaleId: sourceSaleId));
    try {
      if (sourceSaleId == null) {
        await _partyRepo.seedDefaultPartiesIfEmpty(merchantId, branchId);
      }
      final accounts = await _partyRepo.getMoneyAccounts(merchantId: merchantId, branchId: branchId);
      final defaultAccount =
          accounts.where((a) => a.type == MoneyAccountType.cash).firstOrNull ??
          (accounts.isNotEmpty ? accounts.first : null);

      List<ReturnItemRecord> prefilledReturns = [];
      var sourceOutstanding = const Money(0);
      String? customerId;
      String? customerName;

      if (sourceSaleId != null) {
        final sale = await _saleRepo.getSaleById(sourceSaleId);
        if (sale == null || sale.merchantId != merchantId || sale.branchId != branchId) {
          throw StateError(
            l10n(
              'الفاتورة الأصلية غير متاحة في هذا الفرع',
              'Original invoice is unavailable in this branch',
            ),
          );
        }
        customerId = sale.customerId;
        customerName = sale.customerName;
        sourceOutstanding = sale.remainingAmount;
        final saleItems = await _saleRepo.getSaleItems(sourceSaleId);
        final pricing = await _returnRepo.loadSourcePricing(
          merchantId: merchantId, branchId: branchId,
          invoiceId: sourceSaleId, type: ReturnType.saleReturn,
        );
        _sourcePricing = pricing;
        prefilledReturns = saleItems.where((si) =>
            pricing[si.id]?.availableQuantity.isPositive ?? false).map((si) {
          final option = pricing[si.id]!;
          final quantity = option.availableQuantity;
          final quote = option.quote(quantity);
          return ReturnItemRecord(
            sourceInvoiceItemId: si.id,
            id: _uuid.v4(),
            returnId: '',
            productId: si.productId,
            productName: si.productName,
            unitId: si.unitId,
            unitName: si.unitName,
            baseUnitMultiplier: si.baseUnitMultiplier,
            quantity: quantity,
            unitCost: si.costPriceSnapshot,
            unitPrice: si.unitPrice,
            totalAmount: quote.subtotal,
            taxAmount: quote.taxAmount,
            condition: ReturnCondition.resaleable,
          );
        }).toList();
      } else {
        final customers = await _partyRepo.getCustomers(merchantId: merchantId, branchId: branchId);
        final walkIn = customers.where((c) => c.isWalkIn).firstOrNull;
        customerId = walkIn?.id;
        customerName = walkIn?.name;
      }

      emit(state.copyWith(
        isLoading: false,
        cart: ExchangeCart(returnedItems: prefilledReturns, sourceOutstanding: sourceOutstanding),
        sourceSaleId: sourceSaleId,
        customerId: customerId,
        customerName: customerName,
        moneyAccounts: accounts,
        selectedMoneyAccountId: defaultAccount?.id,
      ));
    } catch (e) {
      emit(
        state.copyWith(
          isLoading: false,
          errorMessage: l10n(
            'فشل تحميل بيانات الاستبدال: $e',
            'Failed to load exchange data: $e',
          ),
        ),
      );
    }
  }

  void addReturnedItem(ReturnItemRecord item) {
    if (state.isSubmitting || isClosed) return;
    if (state.sourceSaleId != null) return;
    final updated = List<ReturnItemRecord>.from(state.cart.returnedItems)..add(item);
    emit(state.copyWith(cart: state.cart.copyWith(returnedItems: updated)));
  }

  void removeReturnedItem(int index) {
    if (state.isSubmitting || isClosed) return;
    if (index < 0 || index >= state.cart.returnedItems.length) return;
    final updated = List<ReturnItemRecord>.from(state.cart.returnedItems)..removeAt(index);
    emit(state.copyWith(cart: state.cart.copyWith(returnedItems: updated)));
  }

  void updateReturnedQuantity(String itemId, Quantity quantity) {
    if (state.isSubmitting || isClosed) return;
    final updated = List<ReturnItemRecord>.of(state.cart.returnedItems);
    final index = updated.indexWhere((item) => item.id == itemId);
    if (index < 0) return;
    final item = updated[index];
    final pricing = _sourcePricing[item.sourceInvoiceItemId];
    if (pricing == null) return;
    try {
      final quote = pricing.quote(quantity);
      updated[index] = item.copyWith(
        quantity: quantity,
        totalAmount: quote.subtotal,
        taxAmount: quote.taxAmount,
      );
      emit(state.copyWith(cart: state.cart.copyWith(returnedItems: updated)));
    } on ArgumentError catch (error) {
      emit(
        state.copyWith(
          errorMessage: l10n(
            'كمية المرتجع غير صالحة: $error',
            'Invalid return quantity: $error',
          ),
        ),
      );
    } on StateError catch (error) {
      emit(
        state.copyWith(
          errorMessage: l10n(
            'كمية المرتجع غير صالحة: $error',
            'Invalid return quantity: $error',
          ),
        ),
      );
    }
  }

  void toggleReturnedItemCondition(int index, ReturnCondition condition) {
    if (state.isSubmitting || isClosed) return;
    if (index < 0 || index >= state.cart.returnedItems.length) return;
    final updated = List<ReturnItemRecord>.from(state.cart.returnedItems);
    updated[index] = updated[index].copyWith(condition: condition);
    emit(state.copyWith(cart: state.cart.copyWith(returnedItems: updated)));
  }

  void addReplacementProduct(
    Product product, {
    Quantity quantity = const Quantity(1000),
    Money? price,
  }) {
    if (state.isSubmitting || isClosed) return;
    final effectivePrice = price ?? product.defaultSellingPrice;
    final totalPrice = Money((effectivePrice.minorUnits * quantity.toDouble()).round());

    final newItem = SaleItem(
      id: _uuid.v4(),
      saleId: '',
      productId: product.id,
      productName: product.name,
      productBarcode: product.barcode,
      unitId: product.baseUnit.id,
      unitName: product.baseUnit.name,
      quantity: quantity,
      unitPrice: effectivePrice,
      costPriceSnapshot: product.purchaseCost,
      totalPrice: totalPrice,
      createdAt: DateTime.now(),
    );

    final updated = List<SaleItem>.from(state.cart.replacementItems)..add(newItem);
    emit(state.copyWith(cart: state.cart.copyWith(replacementItems: updated)));
  }

  void updateReplacementQuantity(int index, Quantity quantity, {
    RollSelection? roll,
    SaleItem? expected,
  }) {
    if (state.isSubmitting || isClosed) return;
    if (index < 0 || index >= state.cart.replacementItems.length) return;
    final updated = List<SaleItem>.from(state.cart.replacementItems);
    final current = updated[index];
    if (expected != null && current != expected) {
      return;
    }
    final total = roll == null
        ? Money((current.unitPrice.minorUnits * quantity.toDouble()).round())
        : Money(current.unitPrice.minorUnits * quantity.rawValue ~/ quantity.scale,
            currency: current.unitPrice.currency);

    updated[index] = SaleItem(
      id: current.id,
      rollSelection: roll,
      saleId: current.saleId,
      productId: current.productId,
      productName: current.productName,
      productBarcode: current.productBarcode,
      unitId: current.unitId,
      unitName: current.unitName,
      quantity: quantity,
      baseUnitMultiplier: current.baseUnitMultiplier,
      unitPrice: current.unitPrice,
      costPriceSnapshot: current.costPriceSnapshot,
      discountAmount: current.discountAmount,
      totalPrice: total,
      createdAt: current.createdAt,
    );

    emit(state.copyWith(cart: state.cart.copyWith(replacementItems: updated)));
  }

  void removeReplacementItem(int index) {
    if (state.isSubmitting || isClosed) return;
    if (index < 0 || index >= state.cart.replacementItems.length) return;
    final updated = List<SaleItem>.from(state.cart.replacementItems)..removeAt(index);
    emit(state.copyWith(cart: state.cart.copyWith(replacementItems: updated)));
  }

  void setPaymentAccount(String? accountId) {
    if (state.isSubmitting || isClosed) return;
    emit(state.copyWith(selectedMoneyAccountId: accountId));
  }

  void setPaymentMethod(PaymentMethod method) {
    if (state.isSubmitting || isClosed) return;
    emit(state.copyWith(paymentMethod: method));
  }

  Future<void> submitExchange({
    required String merchantId,
    required String branchId,
    String? customerId,
    Future<String?> Function(PostingApprovalRequired)? requestApproval,
    Future<String?> Function(CheckoutApprovalRequired)? requestCheckoutApproval,
  }) async {
    if (state.isSubmitting || isClosed) return;
    if (state.cart.returnedItems.isEmpty) {
      emit(
        state.copyWith(
          errorMessage: l10n(
            'يرجى تحديد الأصناف المراد إرجاعها',
            'Please select items to return',
          ),
        ),
      );
      return;
    }
    if (state.cart.replacementItems.isEmpty) {
      emit(
        state.copyWith(
          errorMessage: l10n(
            'يرجى تحديد الأصناف البديلة',
            'Please select replacement items',
          ),
        ),
      );
      return;
    }

    final cart = state.cart;
    final netDiff = cart.netDifference;
    final accountId = state.selectedMoneyAccountId;
    if (!netDiff.isZero && !state.moneyAccounts.any((account) => account.id == accountId)) {
      emit(
        state.copyWith(
          errorMessage: l10n(
            'يرجى اختيار خزينة لتسوية الفارق',
            'Please select an account to settle the difference',
          ),
        ),
      );
      return;
    }
    final customerName = state.customerName;
    final sourceSaleId = state.sourceSaleId;
    final paymentMethod = state.paymentMethod;
    final effectiveCustomerId = (customerId != null && customerId.isNotEmpty)
        ? customerId
        : (state.customerId ?? 'walkin-customer');

    emit(state.copyWith(isSubmitting: true, errorMessage: null));

    try {
      final returnId = _uuid.v4();
      final newSaleId = _uuid.v4();
      final now = DateTime.now();

      // Return Record
      final returnRecord = ReturnRecord(
        sourceInvoiceId: sourceSaleId,
        id: returnId,
        merchantId: merchantId,
        branchId: branchId,
        returnNumber: '',
        returnType: ReturnType.saleReturn,
        partyId: effectiveCustomerId,
        partyName: customerName,
        subtotal: cart.returnSubtotal,
        taxAmount: cart.returnTax,
        totalAmount: cart.returnTotal,
        refundMethod: RefundMethod.exchange,
        moneyAccountId: netDiff.isZero ? null : accountId,
        notes: l10n(
          'استبدال أصناف مع فاتورة $newSaleId',
          'Item exchange with invoice $newSaleId',
        ),
        createdAt: now,
      );

      final itemsWithReturnId = cart.returnedItems.map((i) => i.copyWith(returnId: returnId)).toList();

      // New Sale Invoice
      final newInvoiceNum = await _saleRepo.generateNextInvoiceNumber(merchantId, branchId);
      if (isClosed) return;
      final payments = <SalePayment>[];

      if (netDiff.minorUnits > 0) {
        // Customer pays difference
        payments.add(
          SalePayment(
            id: _uuid.v4(),
            merchantId: merchantId,
            branchId: branchId,
            saleId: newSaleId,
            moneyAccountId: accountId!,
            amount: netDiff,
            paymentMethod: paymentMethod,
            notes: l10n('سداد فارق استبدال', 'Exchange difference payment'),
            createdAt: now,
          ),
        );
      }

      final saleInvoice = SaleInvoice(
        id: newSaleId,
        merchantId: merchantId,
        branchId: branchId,
        invoiceNumber: newInvoiceNum,
        customerId: effectiveCustomerId,
        customerName: customerName,
        subtotal: cart.replacementTotal,
        discountAmount: const Money(0),
        taxAmount: const Money(0),
        totalAmount: cart.replacementTotal,
        paidAmount: cart.replacementTotal,
        remainingAmount: const Money(0),
        paymentStatus: PaymentStatus.paid,
        notes: l10n(
          'فاتورة بديلة لعملية استبدال $returnId',
          'Replacement invoice for exchange $returnId',
        ),
        createdAt: now,
        updatedAt: now,
      );

      final saleItemsWithSaleId = cart.replacementItems.map((si) {
        return SaleItem(
          id: si.id,
          rollSelection: si.rollSelection,
          saleId: newSaleId,
          productId: si.productId,
          productName: si.productName,
          productBarcode: si.productBarcode,
          unitId: si.unitId,
          unitName: si.unitName,
          quantity: si.quantity,
          baseUnitMultiplier: si.baseUnitMultiplier,
          unitPrice: si.unitPrice,
          costPriceSnapshot: si.costPriceSnapshot,
          discountAmount: si.discountAmount,
          totalPrice: si.totalPrice,
          createdAt: now,
        );
      }).toList();

      String? approvalId;
      String? replacementApprovalId;
      var requestedReturn = false;
      var requestedCheckout = false;
      while (true) {
        try {
          await _returnRepo.processExchange(
            returnRecord: returnRecord,
            returnItems: itemsWithReturnId,
            newSale: saleInvoice,
            newItems: saleItemsWithSaleId,
            payments: payments,
            expectedNetDifference: netDiff,
            approvalId: approvalId,
            replacementApprovalId: replacementApprovalId,
          );
          break;
        } on CheckoutApprovalRequired catch (review) {
          if (requestedCheckout || requestCheckoutApproval == null) rethrow;
          requestedCheckout = true;
          replacementApprovalId = await requestCheckoutApproval(review);
          if (isClosed) return;
          if (replacementApprovalId == null) {
            emit(state.copyWith(isSubmitting: false));
            return;
          }
        } on PostingApprovalRequired catch (review) {
          if (requestedReturn || requestApproval == null) rethrow;
          requestedReturn = true;
          approvalId = await requestApproval(review);
          if (isClosed) return;
          if (approvalId == null) {
            emit(state.copyWith(isSubmitting: false));
            return;
          }
        }
      }
      if (isClosed) return;

      emit(state.copyWith(
        isSubmitting: false,
        isSuccess: true,
        createdSaleId: newSaleId,
      ));
    } catch (e) {
      if (isClosed) return;
      emit(
        state.copyWith(
          isSubmitting: false,
          errorMessage: l10n(
            'فشل تنفيذ عملية الاستبدال: $e',
            'Failed to complete exchange: $e',
          ),
        ),
      );
    }
  }
}
