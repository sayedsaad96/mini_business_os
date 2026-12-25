import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/money/invoice_tax.dart';
import '../../../../core/money/money.dart';
import '../../../../core/quantity/quantity.dart';
import '../../../activation/domain/repositories/activation_repository.dart';
import '../../../parties/domain/models/money_account.dart';
import '../../../parties/domain/models/supplier.dart';
import '../../../parties/domain/repositories/party_repository.dart';
import '../../../products/domain/models/product.dart';
import '../../../products/domain/models/unit.dart';
import '../../../products/domain/repositories/product_repository.dart';
import '../../../sales/domain/models/sale_payment.dart';
import '../../../settings/domain/models/merchant_settings.dart';
import '../../../settings/domain/repositories/settings_repository.dart';
import '../../domain/models/purchase_cart.dart';
import '../../domain/models/purchase_invoice.dart';
import '../../domain/models/purchase_item.dart';
import '../../domain/models/purchase_payment.dart';
import '../../domain/repositories/purchase_repository.dart';
import 'purchase_form_state.dart';

class PurchaseFormCubit extends Cubit<PurchaseFormState> {
  final PurchaseRepository _purchaseRepo;
  final ProductRepository _productRepo;
  final PartyRepository _partyRepo;
  final ActivationRepository? _activationRepository;
  final SettingsRepository? _settingsRepository;
  MerchantSettingsModel? _settings;
  String? _merchantId;
  String? _branchId;
  ({Object key, String id, DateTime createdAt, List<String> itemIds, String paymentId})? _submission;
  static const _uuid = Uuid();

  PurchaseFormCubit({
    required PurchaseRepository purchaseRepository,
    required ProductRepository productRepository,
    required PartyRepository partyRepository,
    this._activationRepository,
    this._settingsRepository,
  }) : _purchaseRepo = purchaseRepository,
       _productRepo = productRepository,
       _partyRepo = partyRepository,
       super(PurchaseFormState.initial());

  Future<void> init({String? merchantId, String? branchId}) async {
    emit(state.copyWith(status: PurchaseFormStatus.loading));
    try {
      final device = await _activationRepository?.getActiveDevice();
      if (device != null &&
          ((merchantId != null && merchantId != device.merchantId) ||
              (branchId != null && branchId != device.branchId))) {
        throw StateError('Active device scope does not match');
      }
      merchantId ??= device?.merchantId;
      branchId ??= device?.branchId;
      if (merchantId == null || branchId == null) {
        throw StateError('لم يتم تحديد فرع نشط');
      }
      _merchantId = merchantId;
      _branchId = branchId;
      final products = await _productRepo.getProducts(merchantId: merchantId, branchId: branchId);
      final suppliers = await _partyRepo.getSuppliers(merchantId: merchantId, branchId: branchId);
      var accounts = await _partyRepo.getMoneyAccounts(merchantId: merchantId, branchId: branchId);
      if (accounts.isEmpty) {
        await _partyRepo.seedDefaultPartiesIfEmpty(merchantId, branchId);
        accounts = await _partyRepo.getMoneyAccounts(merchantId: merchantId, branchId: branchId);
      }

      final drawers = accounts.where((a) => a.type == MoneyAccountType.cash);
      final defaultAccount =
          drawers.where((a) => a.isDefault).firstOrNull ??
          drawers.firstOrNull ??
          accounts.firstOrNull;

      MerchantSettingsModel? settings;
      if (_settingsRepository != null) {
        try {
          settings = await _settingsRepository.getSettings(
            merchantId,
            branchId: branchId,
          );
        } catch (_) {
          settings = null;
        }
      }
      _settings = settings;

      emit(state.copyWith(
        status: PurchaseFormStatus.ready,
        products: products,
        suppliers: suppliers,
        moneyAccounts: accounts,
        selectedMoneyAccount: defaultAccount,
        clearMoneyAccount: defaultAccount == null,
      ));
    } catch (e) {
      emit(state.copyWith(
        status: PurchaseFormStatus.failure,
        errorMessage: 'فشل تحميل بيانات فاتورة المشتريات: $e',
      ));
    }
  }

  void search(String query) {
    emit(state.copyWith(searchQuery: query));
  }

  void setSupplier(Supplier? supplier) {
    if (supplier == null) {
      final updatedCart = state.cart.copyWith(
        supplierId: '',
        supplierName: '',
      );
      emit(state.copyWith(
        cart: updatedCart,
        clearSupplier: true,
      ));
    } else {
      if (!state.suppliers.any((s) => s.id == supplier.id)) return;
      final updatedCart = state.cart.setSupplier(supplier.id, supplier.name);
      emit(state.copyWith(
        cart: updatedCart,
        selectedSupplier: supplier,
      ));
    }
  }

  void setSupplierInvoiceNumber(String? number) {
    final updatedCart = state.cart.setSupplierInvoiceNumber(number);
    emit(state.copyWith(cart: updatedCart));
  }

  void setPaymentTerms(PurchasePaymentTerms terms, {DateTime? dueDate}) {
    final resolvedDueDate = dueDate ?? terms.defaultDueDateFrom(DateTime.now());
    final updatedCart = state.cart.setPaymentTerms(
      terms,
      dueDate: resolvedDueDate,
    );
    emit(state.copyWith(cart: updatedCart));
  }

  void addItem(
    Product product, {
    Unit? unit,
    Quantity? quantity,
    Money? customCost,
    int baseUnitMultiplier = 1,
  }) {
    final effectiveUnit = unit ?? product.baseUnit;
    final defaultTaxRule = _settings?.defaultTaxRuleForProduct(
      isTaxable: product.isTaxable,
    );
    final updatedCart = state.cart.addItem(
      product: product,
      unit: effectiveUnit,
      quantity: quantity,
      customCost: customCost,
      baseUnitMultiplier: baseUnitMultiplier,
      taxRule: defaultTaxRule,
    );
    emit(state.copyWith(cart: updatedCart));
  }

  void updateItemQuantity(String itemId, Quantity newQuantity) {
    final updatedCart = state.cart.updateItemQuantity(itemId, newQuantity);
    emit(state.copyWith(cart: updatedCart));
  }

  void updateItemCost(String itemId, Money newCost) {
    final updatedCart = state.cart.updateItemCost(itemId, newCost);
    emit(state.copyWith(cart: updatedCart));
  }

  void updateItemDiscount(String itemId, Money discount) {
    final updatedCart = state.cart.updateItemDiscount(itemId, discount);
    emit(state.copyWith(cart: updatedCart));
  }

  void setLineTax(String itemId, InvoiceTaxRule? rule) {
    if (isClosed || state.status == PurchaseFormStatus.submitting) return;
    emit(state.copyWith(cart: state.cart.setLineTax(itemId, rule)));
  }

  void removeItem(String itemId) {
    final updatedCart = state.cart.removeItem(itemId);
    emit(state.copyWith(cart: updatedCart));
  }

  void applyInvoiceDiscount(Money discount) {
    final updatedCart = state.cart.setInvoiceDiscount(discount);
    emit(state.copyWith(cart: updatedCart));
  }

  void setTaxAmount(Money tax) {
    final updatedCart = state.cart.setTaxAmount(tax);
    emit(state.copyWith(cart: updatedCart));
  }

  void setPaymentMode(PurchasePaymentMode mode) {
    emit(state.copyWith(
      paymentMode: mode,
      paidAmount: mode == PurchasePaymentMode.cash ? state.cart.total : Money.zero(),
    ));
  }

  void setPaymentMethod(PaymentMethod method) {
    emit(state.copyWith(paymentMethod: method));
  }

  void setPaidAmount(Money amount) {
    emit(state.copyWith(paidAmount: amount));
  }

  void setMoneyAccount(MoneyAccount account) {
    emit(state.copyWith(selectedMoneyAccount: account));
  }

  void clearCart() {
    emit(state.copyWith(
      cart: PurchaseCart(),
      paidAmount: Money.zero(),
      paymentMode: PurchasePaymentMode.cash,
    ));
  }

  Future<void> submitPurchase({
    String? merchantId,
    String? branchId,
    String? notes,
  }) async {
    if (state.status == PurchaseFormStatus.submitting ||
        state.status == PurchaseFormStatus.success) {
      return;
    }
    merchantId ??= _merchantId;
    branchId ??= _branchId;
    if (merchantId == null || branchId == null) {
      emit(state.copyWith(
        status: PurchaseFormStatus.failure,
        errorMessage: 'لم يتم تحديد فرع فاتورة المشتريات',
      ));
      return;
    }
    if (state.cart.isEmpty) {
      emit(state.copyWith(
        status: PurchaseFormStatus.failure,
        errorMessage: 'الفاتورة فارغة، يرجى إضافة أصناف أولاً',
      ));
      return;
    }

    final supplierId = state.selectedSupplier?.id ?? state.cart.supplierId;
    if ((state.paymentMode == PurchasePaymentMode.credit || state.remainingAmount > Money.zero()) &&
        (supplierId == null || supplierId.isEmpty)) {
      emit(state.copyWith(
        status: PurchaseFormStatus.failure,
        errorMessage: 'يجب اختيار مورد لتسجيل فاتورة مشتريات آجلة أو دفع جزئي',
      ));
      return;
    }

    if (supplierId == null || supplierId.isEmpty) {
      emit(state.copyWith(
        status: PurchaseFormStatus.failure,
        errorMessage: 'يرجى تحديد المورد قبل الحفظ',
      ));
      return;
    }

    final paid = state.effectivePaidAmount;
    if (paid > Money.zero() && state.selectedMoneyAccount == null) {
      emit(state.copyWith(
        status: PurchaseFormStatus.failure,
        errorMessage: 'يرجى اختيار حساب الخزينة/البنك لدفع المبلغ النقدي',
      ));
      return;
    }

    emit(state.copyWith(status: PurchaseFormStatus.submitting));

    try {
      final key = (merchantId, branchId, supplierId, state.cart, notes, paid,
        state.selectedMoneyAccount?.id, state.paymentMethod);
      final previous = _submission;
      final submission = previous != null && previous.key == key ? previous : (
        key: key,
        id: _uuid.v4(),
        createdAt: DateTime.now(),
        itemIds: [for (final _ in state.cart.items) _uuid.v4()],
        paymentId: _uuid.v4(),
      );
      _submission = submission;
      final now = submission.createdAt;
      final purchaseId = submission.id;

      final purchaseInvoice = PurchaseInvoice(
        id: purchaseId,
          merchantId: merchantId,
          branchId: branchId,
        invoiceNumber: '',
        supplierInvoiceNumber: state.cart.supplierInvoiceNumber,
        supplierId: supplierId,
        supplierName: state.selectedSupplier?.name ?? state.cart.supplierName,
        subtotal: state.cart.subtotal,
        discountAmount: state.cart.invoiceDiscount,
        taxAmount: state.cart.taxAmount,
        totalAmount: state.cart.total,
        paidAmount: paid,
        remainingAmount: state.remainingAmount,
        paymentStatus: state.paymentStatus,
        paymentTerms: state.cart.paymentTerms,
        dueDate: state.cart.dueDate,
        status: PurchaseStatus.received,
        notes: notes,
        createdAt: now,
        updatedAt: now,
      );

      final purchaseItems = state.cart.items.indexed.map((entry) {
        final (index, item) = entry;
        return PurchaseItem(
          id: submission.itemIds[index],
          purchaseId: purchaseId,
          productId: item.product.id,
          productName: item.product.name,
          unitId: item.unit.id,
          unitName: item.unit.name,
          quantity: item.quantity,
          baseUnitMultiplier: item.baseUnitMultiplier,
          unitCost: item.unitCost,
          discountAmount: item.lineDiscount,
          totalCost: item.netTotal,
          taxRule: item.taxRule,
          createdAt: now,
        );
      }).toList();

      final purchasePayments = <PurchasePayment>[];
      if (paid > Money.zero() && state.selectedMoneyAccount != null) {
        purchasePayments.add(
          PurchasePayment(
            id: submission.paymentId,
            merchantId: merchantId,
            branchId: branchId,
            purchaseId: purchaseId,
            moneyAccountId: state.selectedMoneyAccount!.id,
            moneyAccountName: state.selectedMoneyAccount!.name,
            amount: paid,
            paymentMethod: state.paymentMethod,
            createdAt: now,
          ),
        );
      }

      await _purchaseRepo.receivePurchase(
        purchase: purchaseInvoice,
        items: purchaseItems,
        payments: purchasePayments,
      );

      emit(state.copyWith(
        status: PurchaseFormStatus.success,
        completedPurchaseId: purchaseId,
      ));
    } catch (e) {
      emit(state.copyWith(
        status: PurchaseFormStatus.failure,
        errorMessage: 'فشل حفظ فاتورة المشتريات: $e',
      ));
    }
  }

  void reset() {
    _submission = null;
    emit(PurchaseFormState.initial().copyWith(
      products: state.products,
      suppliers: state.suppliers,
      moneyAccounts: state.moneyAccounts,
      selectedMoneyAccount: state.selectedMoneyAccount,
      status: PurchaseFormStatus.ready,
    ));
  }
}
