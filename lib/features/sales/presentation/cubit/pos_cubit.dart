import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/l10n/app_locale_state.dart';
import '../../../../core/money/invoice_tax.dart';
import '../../../../core/money/money.dart';
import '../../../../core/quantity/quantity.dart';
import '../../../activation/domain/repositories/activation_repository.dart';
import '../../../auth/domain/models/checkout_approval_required.dart';
import '../../../auth/domain/services/staff_auth_service.dart';
import '../../../inventory/domain/models/roll.dart';
import '../../../parties/domain/models/customer.dart';
import '../../../parties/domain/models/money_account.dart';
import '../../../parties/domain/models/party_transaction.dart';
import '../../../parties/domain/repositories/party_repository.dart';
import '../../../products/domain/models/product.dart';
import '../../../products/domain/models/unit.dart';
import '../../../products/domain/repositories/product_repository.dart';
import '../../../settings/domain/models/merchant_settings.dart';
import '../../../settings/domain/repositories/settings_repository.dart';
import '../../domain/models/cart.dart';
import '../../domain/models/sale_invoice.dart';
import '../../domain/models/sale_item.dart';
import '../../domain/models/sale_payment.dart';
import '../../domain/repositories/sale_repository.dart';
import '../../domain/services/barcode_scanner_service.dart';
import 'pos_state.dart';

class PendingChequePayment {
  const PendingChequePayment({
    required this.bankAccountId,
    required this.chequeNumber,
    required this.amount,
  });

  final String bankAccountId;
  final String chequeNumber;
  final Money amount;
}

typedef CheckoutApprovalPrompt = Future<String?> Function(
  CheckoutApprovalRequired review,
);

class PosCubit extends Cubit<PosState> {
  final SaleRepository _saleRepo;
  final ProductRepository _productRepo;
  final PartyRepository _partyRepo;
  final ActivationRepository? _activationRepository;
  final StaffAuthService? _staffAuth;
  final SettingsRepository? _settingsRepository;
  final BarcodeScannerService _barcodeScanner;
  MerchantSettingsModel? _settings;
  String? _merchantId;
  String? _branchId;
  String? _deviceId;
  static const _uuid = Uuid();
  int _catalogVersion = 0;
  int _scopeVersion = 0;
  String? _catalogCursor;

  PosCubit({
    required SaleRepository saleRepository,
    required ProductRepository productRepository,
    required PartyRepository partyRepository,
    this._activationRepository,
    this._staffAuth,
    this._settingsRepository,
    BarcodeScannerService? barcodeScanner,
  }) : _saleRepo = saleRepository,
       _productRepo = productRepository,
       _partyRepo = partyRepository,
       _barcodeScanner = barcodeScanner ?? const UnavailableCameraBarcodeScanner(),
       super(PosState.initial());

  Future<void> init({String? merchantId, String? branchId}) async {
    final version = ++_catalogVersion;
    ++_scopeVersion;
    _catalogCursor = null;
    emit(
      state.copyWith(
        status: PosStatus.loading,
        products: [],
        hasMoreProducts: false,
        loadingProducts: false,
        searchQuery: '',
        clearCategory: true,
      ),
    );
    try {
      final device = await _activationRepository?.getActiveDevice();
      if (isClosed || version != _catalogVersion) return;
      if (device != null &&
          ((merchantId != null && merchantId != device.merchantId) ||
              (branchId != null && branchId != device.branchId))) {
        throw StateError('Active device scope does not match');
      }
      merchantId ??= device?.merchantId;
      branchId ??= device?.branchId;
      if (merchantId == null || branchId == null) {
        throw StateError(l10n('لم يتم تحديد فرع نشط', 'No active branch selected'));
      }
      _merchantId = merchantId;
      _branchId = branchId;
      _deviceId = device?.id;
      final (
        products,
        categories,
        existingAccounts,
        existingCustomers,
      ) = await (
        _initialProducts(merchantId, branchId),
        _productRepo.getCategories(merchantId: merchantId, branchId: branchId),
        _partyRepo.getMoneyAccounts(merchantId: merchantId, branchId: branchId),
        _partyRepo.getCustomers(merchantId: merchantId, branchId: branchId),
      ).wait;
      var accounts = existingAccounts;
      var customers = existingCustomers;
      if (accounts.isEmpty || !customers.any((customer) => customer.isWalkIn)) {
        await _partyRepo.seedDefaultPartiesIfEmpty(merchantId, branchId);
        (accounts, customers) = await (
          _partyRepo.getMoneyAccounts(
            merchantId: merchantId,
            branchId: branchId,
          ),
          _partyRepo.getCustomers(merchantId: merchantId, branchId: branchId),
        ).wait;
      }
      final walkIn = customers.where((c) => c.isWalkIn).firstOrNull;
      if (walkIn == null) {
        throw StateError(
          l10n(
            'العميل النقدي العام غير متاح لهذا الفرع',
            'Walk-in customer is unavailable for this branch',
          ),
        );
      }

      final drawers = accounts.where((a) => a.type == MoneyAccountType.cash);
      final defaultDrawer =
          drawers.where((a) => a.isDefault).firstOrNull ?? drawers.firstOrNull;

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

      if (isClosed || version != _catalogVersion) return;
      _catalogCursor = products.nextCursor;
      emit(
        state.copyWith(
          status: PosStatus.ready,
          cart: Cart().copyWith(
            customerId: walkIn.id,
            customerName: walkIn.name,
          ),
          clearCustomer: true,
          lastCustomerPrices: const {},
          products: products.products,
          hasMoreProducts: products.nextCursor != null,
          categories: categories,
          customers: customers,
          moneyAccounts: accounts,
          defaultCashDrawer: defaultDrawer,
          clearDefaultCashDrawer: defaultDrawer == null,
        ),
      );
    } catch (e) {
      if (isClosed || version != _catalogVersion) return;
      emit(
        state.copyWith(
          status: PosStatus.failure,
          errorMessage: l10n(
            'فشل تحميل بيانات نقطة البيع: $e',
            'Failed to load point of sale data: $e',
          ),
        ),
      );
    }
  }

  String? get _activeCashierId =>
      _staffAuth?.isLocked == false ? _staffAuth?.activeUser?.id : null;

  Future<ProductCatalogPage> _initialProducts(
    String merchantId,
    String branchId,
  ) async {
    final repo = _productRepo;
    if (repo is PagedProductRepository) {
      return (repo as PagedProductRepository).getCatalogPage(
        merchantId: merchantId,
        branchId: branchId,
      );
    }
    return ProductCatalogPage(
      (await repo.getProducts(merchantId: merchantId, branchId: branchId))
          .where((p) => p.isSellable)
          .toList(),
      null,
    );
  }

  Future<void> search(String query) async {
    emit(state.copyWith(searchQuery: query));
    await _reloadCatalog();
  }

  Future<void> selectCategory(String? categoryId) async {
    if (state.selectedCategoryId == categoryId) {
      emit(state.copyWith(clearCategory: true));
    } else {
      emit(state.copyWith(selectedCategoryId: categoryId));
    }
    await _reloadCatalog();
  }

  Future<void> _reloadCatalog() async {
    if (_productRepo is! PagedProductRepository ||
        _merchantId == null ||
        _branchId == null) {
      return;
    }
    ++_catalogVersion;
    _catalogCursor = null;
    emit(
      state.copyWith(
        products: [],
        hasMoreProducts: true,
        loadingProducts: false,
      ),
    );
    await loadMoreProducts();
  }

  Future<void> loadMoreProducts() async {
    final repo = _productRepo;
    final merchant = _merchantId;
    final branch = _branchId;
    if (repo is! PagedProductRepository ||
        merchant == null ||
        branch == null ||
        state.loadingProducts ||
        !state.hasMoreProducts) {
      return;
    }
    final version = _catalogVersion;
    emit(state.copyWith(loadingProducts: true));
    try {
      final page = await (repo as PagedProductRepository).getCatalogPage(
        merchantId: merchant,
        branchId: branch,
        afterId: _catalogCursor,
        categoryId: state.selectedCategoryId,
        query: state.searchQuery,
      );
      if (isClosed || version != _catalogVersion) return;
      _catalogCursor = page.nextCursor;
      emit(
        state.copyWith(
          products: [...state.products, ...page.products],
          hasMoreProducts: page.nextCursor != null,
          loadingProducts: false,
        ),
      );
    } catch (e) {
      if (isClosed || version != _catalogVersion) return;
      emit(
        state.copyWith(
          loadingProducts: false,
          errorMessage: l10n('فشل تحميل الأصناف: $e', 'Failed to load items: $e'),
        ),
      );
    }
  }

  void addToCart(
    Product product, {
    Unit? unit,
    Quantity? quantity,
    Money? customPrice,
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
      customPrice: customPrice,
      baseUnitMultiplier: baseUnitMultiplier,
      taxRule: defaultTaxRule,
    );
    emit(state.copyWith(cart: updatedCart));
    final customer = state.selectedCustomer;
    if (customer != null && !customer.isWalkIn) {
      unawaited(
        _lookupLastCustomerPrice(customer.id, product.id, effectiveUnit.id),
      );
    }
  }

  Future<BarcodeScanResult> scanCameraBarcode() async {
    final result = await _barcodeScanner.scanCode();
    if (result.hasCode) {
      await scanBarcode(result.code!);
    }
    return result;
  }

  Future<void> _lookupLastCustomerPrice(
    String customerId,
    String productId,
    String unitId,
  ) async {
    final merchantId = _merchantId;
    final branchId = _branchId;
    if (merchantId == null || branchId == null) return;
    final scopeVersion = _scopeVersion;
    try {
      final last = await _saleRepo.getLastCustomerUnitPrice(
        merchantId: merchantId,
        branchId: branchId,
        customerId: customerId,
        productId: productId,
        unitId: unitId,
      );
      if (isClosed ||
          scopeVersion != _scopeVersion ||
          state.selectedCustomer?.id != customerId ||
          last == null) {
        return;
      }
      final key = '$productId:$unitId';
      final next = Map<String, CustomerLastPrice>.from(state.lastCustomerPrices)
        ..[key] = last;
      emit(state.copyWith(lastCustomerPrices: next));
    } catch (_) {
      // Price memory hints must never block POS checkout.
    }
  }

  Future<void> _refreshLastCustomerPricesForCart(String customerId) async {
    final seen = <String>{};
    for (final item in state.cart.items) {
      final key = '${item.product.id}:${item.unit.id}';
      if (!seen.add(key)) continue;
      await _lookupLastCustomerPrice(customerId, item.product.id, item.unit.id);
    }
  }

  Future<void> applyLastCustomerPrice(String itemId) async {
    final item = state.cart.items.where((i) => i.id == itemId).firstOrNull;
    if (item == null) return;
    final last = state.lastCustomerPrices['${item.product.id}:${item.unit.id}'];
    if (last == null) return;
    emit(state.copyWith(cart: state.cart.updateItemPrice(itemId, last.unitPrice)));
  }

  /// Handles barcode scanner inputs. Returns true if a product was found and added.
  Future<bool> scanBarcode(String barcode) async {
    final cleanBarcode = barcode.trim();
    if (cleanBarcode.isEmpty) return false;
    final repo = _productRepo;
    ProductScanMatch? match;
    if (repo is PagedProductRepository &&
        _merchantId != null &&
        _branchId != null) {
      final version = _scopeVersion;
      match = await (repo as PagedProductRepository).findScanMatch(
        cleanBarcode,
        merchantId: _merchantId!,
        branchId: _branchId!,
      );
      if (isClosed || version != _scopeVersion) return false;
    } else {
      final matches = <ProductScanMatch>[];
      for (final product in state.products.where((p) => p.isActive)) {
        if (product.barcode == cleanBarcode || product.sku == cleanBarcode) {
          matches.add(ProductScanMatch(product, null));
        }
        for (final packaging in product.packagingUnits) {
          if (packaging.barcode == cleanBarcode) {
            matches.add(ProductScanMatch(product, packaging));
          }
        }
      }
      match = matches.singleOrNull;
    }
    if (match == null) return false;
    final packaging = match.packaging;
    if (packaging == null) {
      addToCart(match.product);
    } else {
      addToCart(
        match.product,
        unit: packaging.unit,
        customPrice:
            packaging.sellingPrice ??
            match.product.defaultSellingPrice.multiply(
              packaging.conversionFactor,
            ),
        baseUnitMultiplier: packaging.conversionFactor,
      );
    }
    return true;
  }

  void updateItemQuantity(String itemId, Quantity newQuantity) {
    final updatedCart = state.cart.updateItemQuantity(itemId, newQuantity);
    emit(state.copyWith(cart: updatedCart));
  }

  void updateItemDiscount(String itemId, Money discount) {
    final updatedCart = state.cart.updateItemDiscount(itemId, discount);
    emit(state.copyWith(cart: updatedCart));
  }

  void setLineTax(String itemId, InvoiceTaxRule? rule) {
    if (isClosed || state.status == PosStatus.checkingOut) return;
    emit(state.copyWith(cart: state.cart.setLineTax(itemId, rule)));
  }

  void removeItem(String itemId) {
    final updatedCart = state.cart.removeItem(itemId);
    emit(state.copyWith(cart: updatedCart));
  }

  void applyInvoiceDiscount(Money discount) {
    final updatedCart = state.cart.applyInvoiceDiscount(discount);
    emit(state.copyWith(cart: updatedCart));
  }

  void selectCustomer(Customer? customer) {
    if (customer == null) {
      final walkIn = state.customers.where((c) => c.isWalkIn).firstOrNull;
      if (walkIn == null) return;
      final updatedCart = state.cart.copyWith(
        customerId: walkIn.id,
        customerName: walkIn.name,
      );
      emit(
        state.copyWith(
          cart: updatedCart,
          clearCustomer: true,
          lastCustomerPrices: const {},
        ),
      );
    } else {
      if (!state.customers.any((c) => c.id == customer.id)) return;
      final updatedCart = state.cart.copyWith(
        customerId: customer.id,
        customerName: customer.name,
      );
      emit(
        state.copyWith(
          cart: updatedCart,
          selectedCustomer: customer,
          lastCustomerPrices: const {},
        ),
      );
      if (!customer.isWalkIn) {
        unawaited(_refreshLastCustomerPricesForCart(customer.id));
      }
    }
  }

  void clearCart() {
    final walkIn = state.customers.where((c) => c.isWalkIn).firstOrNull;
    if (walkIn == null) return;
    emit(
      state.copyWith(
        cart: Cart().copyWith(customerId: walkIn.id, customerName: walkIn.name),
        clearCustomer: true,
        lastCustomerPrices: const {},
      ),
    );
  }

  /// 1-Tap Cash Checkout with change calculation
  Future<void> checkoutCash({
    required Money tenderedAmount,
    String? merchantId,
    String? branchId,
    String? cashierId,
    CheckoutApprovalPrompt? requestApproval,
  }) async {
    if (state.cart.isEmpty) {
      emit(state.copyWith(errorMessage: l10n('سلة المشتريات فارغة', 'Cart is empty')));
      return;
    }

    if (tenderedAmount < state.cart.total) {
      emit(
        state.copyWith(
          errorMessage: l10n(
            'المبلغ المستلم أقل من إجمالي الفاتورة',
            'Amount received is less than invoice total',
          ),
        ),
      );
      return;
    }

    final drawer = state.defaultCashDrawer;
    if (drawer == null) {
      emit(
        state.copyWith(
          errorMessage: l10n(
            'لم يتم العثور على درج كاشير نشط',
            'No active cash drawer found',
          ),
        ),
      );
      return;
    }

    final change = tenderedAmount - state.cart.total;
    final now = DateTime.now();
    final saleId = _uuid.v4();
    final mId = merchantId ?? _merchantId ?? drawer.merchantId;
    final bId = branchId ?? _branchId ?? drawer.branchId;
    if (bId == null) {
      emit(
        state.copyWith(
          errorMessage: l10n(
            'لم يتم تحديد فرع نقطة البيع',
            'Point of sale branch is not set',
          ),
        ),
      );
      return;
    }

    final sale = SaleInvoice(
      id: saleId,
      merchantId: mId,
      branchId: bId,
      cashierId: cashierId ?? _activeCashierId,
      deviceId: _deviceId,
      invoiceNumber: '',
      customerId: state.cart.customerId,
      customerName: state.cart.customerName,
      subtotal: state.cart.subtotal,
      discountAmount: state.cart.invoiceDiscount,
      taxAmount: state.cart.taxAmount,
      totalAmount: state.cart.total,
      paidAmount: state.cart.total,
      remainingAmount: Money.zero(currency: state.cart.currency),
      paymentStatus: PaymentStatus.paid,
      status: SaleStatus.completed,
      createdAt: now,
      updatedAt: now,
    );

    final items = _buildSaleItems(saleId, now);

    final payment = SalePayment(
      id: _uuid.v4(),
      merchantId: mId,
      branchId: bId,
      saleId: saleId,
      moneyAccountId: drawer.id,
      amount: state.cart.total,
      paymentMethod: PaymentMethod.cash,
      notes: change.isPositive
          ? l10n(
              'تم دفع ${tenderedAmount.formatted} والباقي ${change.formatted}',
              'Paid ${tenderedAmount.formatted}, change ${change.formatted}',
            )
          : null,
      createdAt: now,
    );

    await _executeCheckout(sale, items, [payment], changeGiven: change, requestApproval: requestApproval);
  }

  /// Full Credit Checkout (آجل / شكك)
  Future<void> checkoutCredit({
    String? merchantId,
    String? branchId,
    String? cashierId,
    String? notes,
    CheckoutApprovalPrompt? requestApproval,
  }) async {
    if (state.cart.isEmpty) {
      emit(state.copyWith(errorMessage: l10n('سلة المشتريات فارغة', 'Cart is empty')));
      return;
    }

    if (state.customers.any(
      (c) => c.id == state.cart.customerId && c.isWalkIn,
    )) {
      emit(
        state.copyWith(
          errorMessage: l10n(
            'لا يمكن البيع بالآجل للعميل النقدي العام. الرجاء اختيار عميل أولاً.',
            'Cannot sell on credit to a walk-in customer. Please select a customer first.',
          ),
        ),
      );
      return;
    }

    final now = DateTime.now();
    final saleId = _uuid.v4();
    final mId = merchantId ?? _merchantId;
    final bId = branchId ?? _branchId;
    if (mId == null || bId == null) {
      emit(
        state.copyWith(
          errorMessage: l10n(
            'لم يتم تحديد فرع نقطة البيع',
            'Point of sale branch is not set',
          ),
        ),
      );
      return;
    }

    final sale = SaleInvoice(
      id: saleId,
      merchantId: mId,
      branchId: bId,
      cashierId: cashierId ?? _activeCashierId,
      deviceId: _deviceId,
      invoiceNumber: '',
      customerId: state.cart.customerId,
      customerName: state.cart.customerName,
      subtotal: state.cart.subtotal,
      discountAmount: state.cart.invoiceDiscount,
      taxAmount: state.cart.taxAmount,
      totalAmount: state.cart.total,
      paidAmount: Money.zero(currency: state.cart.currency),
      remainingAmount: state.cart.total,
      paymentStatus: PaymentStatus.unpaid,
      status: SaleStatus.completed,
      notes: notes,
      createdAt: now,
      updatedAt: now,
    );

    final items = _buildSaleItems(saleId, now);

    await _executeCheckout(sale, items, [], requestApproval: requestApproval);
  }

  /// Multi-Payment & Split Checkout (e.g. Cash + InstaPay + Credit remainder + pending cheque)
  Future<void> checkoutSplit({
    required List<SalePayment> payments,
    PendingChequePayment? pendingCheque,
    String? merchantId,
    String? branchId,
    String? cashierId,
    String? notes,
    CheckoutApprovalPrompt? requestApproval,
  }) async {
    if (state.cart.isEmpty) {
      emit(state.copyWith(errorMessage: l10n('سلة المشتريات فارغة', 'Cart is empty')));
      return;
    }

    if (payments.any((p) => p.paymentMethod == PaymentMethod.cheque)) {
      emit(
        state.copyWith(
          errorMessage: l10n(
            'لا يمكن تسجيل الشيك كتحصيل نقدي فوري؛ استخدم خانة الشيك المعلق',
            'A cheque cannot be recorded as immediate cash; use the pending cheque section',
          ),
        ),
      );
      return;
    }

    final hasPendingCheque =
        pendingCheque != null && pendingCheque.amount.isPositive;
    final selectedCustomerId = state.cart.customerId;
    final isWalkIn = state.customers.any(
      (c) => c.id == selectedCustomerId && c.isWalkIn,
    );

    final totalPaid = payments.fold(
      Money.zero(currency: state.cart.currency),
      (sum, p) => sum + p.amount,
    );
    if (hasPendingCheque) {
      if (isWalkIn) {
        emit(
          state.copyWith(
            errorMessage: l10n(
              'تسجيل شيك معلق يتطلب اختيار عميل مسجل أولاً',
              'Recording a pending cheque requires selecting a registered customer first',
            ),
          ),
        );
        return;
      }
      if (pendingCheque.chequeNumber.trim().isEmpty) {
        emit(
          state.copyWith(
            errorMessage: l10n(
              'يرجى إدخال رقم الشيك',
              'Please enter the cheque number',
            ),
          ),
        );
        return;
      }
      final bankExists = state.moneyAccounts.any(
        (a) =>
            a.id == pendingCheque.bankAccountId &&
            a.type == MoneyAccountType.bank,
      );
      if (!bankExists) {
        emit(
          state.copyWith(
            errorMessage: l10n(
              'يرجى اختيار حساب بنكي صالح للشيك',
              'Please select a valid bank account for the cheque',
            ),
          ),
        );
        return;
      }
      if (totalPaid + pendingCheque.amount > state.cart.total) {
        emit(
          state.copyWith(
            errorMessage: l10n(
              'مجموع المدفوعات والشيك أكبر من إجمالي الفاتورة',
              'Total payments and cheque exceed invoice total',
            ),
          ),
        );
        return;
      }
    }

    if (totalPaid > state.cart.total) {
      emit(
        state.copyWith(
          errorMessage: l10n(
            'مجموع المدفوعات أكبر من إجمالي الفاتورة',
            'Total payments exceed invoice total',
          ),
        ),
      );
      return;
    }

    final remaining = state.cart.total - totalPaid;
    if (remaining.isPositive && isWalkIn) {
      emit(
        state.copyWith(
          errorMessage: l10n(
            'يوجد متبقي بالآجل. لا يمكن إبقاء متبقي للعميل النقدي العام.',
            'There is a remaining balance. A walk-in customer cannot have a balance due.',
          ),
        ),
      );
      return;
    }

    final now = DateTime.now();
    final saleId = _uuid.v4();
    final mId = merchantId ?? _merchantId;
    final bId = branchId ?? _branchId;
    if (mId == null || bId == null) {
      emit(
        state.copyWith(
          errorMessage: l10n(
            'لم يتم تحديد فرع نقطة البيع',
            'Point of sale branch is not set',
          ),
        ),
      );
      return;
    }

    final paymentStatus = totalPaid >= state.cart.total
        ? PaymentStatus.paid
        : (totalPaid.isPositive ? PaymentStatus.partiallyPaid : PaymentStatus.unpaid);

    final sale = SaleInvoice(
      id: saleId,
      merchantId: mId,
      branchId: bId,
      cashierId: cashierId ?? _activeCashierId,
      deviceId: _deviceId,
      invoiceNumber: '',
      customerId: selectedCustomerId,
      customerName: state.cart.customerName,
      subtotal: state.cart.subtotal,
      discountAmount: state.cart.invoiceDiscount,
      taxAmount: state.cart.taxAmount,
      totalAmount: state.cart.total,
      paidAmount: totalPaid,
      remainingAmount: remaining,
      paymentStatus: paymentStatus,
      status: SaleStatus.completed,
      notes: notes,
      createdAt: now,
      updatedAt: now,
    );

    final items = _buildSaleItems(saleId, now);

    // Update payment records with proper saleId and timestamps
    final mappedPayments = payments
        .map((p) => SalePayment(
              id: p.id.isEmpty ? _uuid.v4() : p.id,
              merchantId: mId,
              branchId: bId,
              saleId: saleId,
              moneyAccountId: p.moneyAccountId,
              amount: p.amount,
              paymentMethod: p.paymentMethod,
              referenceNumber: p.referenceNumber,
              notes: p.notes,
              createdAt: now,
            ))
        .toList();

    await _executeCheckout(sale, items, mappedPayments, requestApproval: requestApproval);
    if (hasPendingCheque &&
        !isClosed &&
        state.status == PosStatus.checkoutSuccess &&
        state.lastCheckoutSaleId != null) {
      try {
        await _partyRepo.registerCheque(
          PartyTransaction(
            id: _uuid.v4(),
            merchantId: mId,
            branchId: bId,
            partyType: PartyType.customer,
            partyId: selectedCustomerId,
            transactionType: PartyTransactionType.paymentCollection,
            amount: pendingCheque.amount,
            direction: TransactionDirection.credit,
            moneyAccountId: pendingCheque.bankAccountId,
            referenceId: pendingCheque.chequeNumber.trim(),
            notes: l10n(
              'شيك معلق على فاتورة مبيعات #${state.lastCheckoutSaleId}',
              'Pending cheque for sale invoice #${state.lastCheckoutSaleId}',
            ),
            createdAt: now,
          ),
        );
      } catch (e) {
        if (!isClosed) {
          emit(
            state.copyWith(
              errorMessage: l10n(
                'تم حفظ الفاتورة على الآجل ولكن تعذر تسجيل الشيك المعلق تلقائياً؛ يرجى تسجيله من شاشة الشيكات: $e',
                'Invoice saved on credit, but the pending cheque could not be recorded automatically. Please add it from the Cheques screen: $e',
              ),
            ),
          );
        }
      }
    }
  }

  void resetCheckoutSuccess() {
    emit(state.copyWith(
      status: PosStatus.ready,
      lastCheckoutSaleId: null,
      lastChangeGiven: null,
    ));
  }

  void selectRoll(CartItem line, RollSelection selection) {
    if (!state.cart.items.contains(line) ||
        state.status == PosStatus.checkingOut) {
      return;
    }
    emit(state.copyWith(cart: state.cart.copyWith(items: [
      for (final item in state.cart.items)
        if (item.id != line.id)
          item
        else if (item.baseUnitMultiplier != 1)
          item.copyWith(rollSelection: selection)
        else
          item.copyWith(
            quantity: Quantity(selection.lengthRaw, scale: selection.scale),
          ).copyWith(rollSelection: selection),
    ])));
  }

  List<SaleItem> _buildSaleItems(String saleId, DateTime createdAt) {
    return state.cart.items.map((item) {
      return SaleItem(
        id: _uuid.v4(),
        saleId: saleId,
        rollSelection: item.rollSelection,
        productId: item.product.id,
        productName: item.product.name,
        productBarcode: item.product.barcode,
        unitId: item.unit.id,
        unitName: item.unit.name,
        quantity: item.quantity,
        baseUnitMultiplier: item.baseUnitMultiplier,
        unitPrice: item.unitPrice,
        costPriceSnapshot: item.costPrice,
        discountAmount: item.lineDiscount,
        totalPrice: item.netTotal,
        taxRule: item.taxRule,
        createdAt: createdAt,
      );
    }).toList();
  }

  Future<void> _executeCheckout(
    SaleInvoice sale,
    List<SaleItem> items,
    List<SalePayment> payments, {
    Money? changeGiven,
    CheckoutApprovalPrompt? requestApproval,
  }) async {
    if (isClosed || state.status == PosStatus.checkingOut) return;
    final reviewedCart = state.cart;
    emit(state.copyWith(status: PosStatus.checkingOut));
    Future<String> post([String? approvalId]) => _saleRepo.checkoutSale(
      sale: sale, items: items, payments: payments, approvalId: approvalId,
    );
    try {
      String saleId;
      try {
        saleId = await post();
      } on CheckoutApprovalRequired catch (review) {
        if (requestApproval == null || isClosed) rethrow;
        final approvalId = await requestApproval(review);
        if (isClosed) return;
        if (approvalId == null) {
          emit(state.copyWith(status: PosStatus.ready));
          return;
        }
        if (!identical(reviewedCart, state.cart)) {
          throw StateError(
            l10n(
              'تغيّرت السلة. اطلب موافقة جديدة.',
              'The cart changed. Request a new approval.',
            ),
          );
        }
        saleId = await post(approvalId);
      }

      // Refresh customers and money accounts in background to reflect updated balances
      final updatedCustomers = await _partyRepo.getCustomers(
        merchantId: sale.merchantId,
        branchId: sale.branchId,
      );
      final updatedAccounts = await _partyRepo.getMoneyAccounts(
        merchantId: sale.merchantId,
        branchId: sale.branchId,
      );

      final walkIn = updatedCustomers.where((c) => c.isWalkIn).firstOrNull;
      if (walkIn == null) {
        throw StateError(
          l10n(
            'العميل النقدي العام غير متاح لهذا الفرع',
            'Walk-in customer is unavailable for this branch',
          ),
        );
      }
      if (isClosed) return;
      emit(
        state.copyWith(
          status: PosStatus.checkoutSuccess,
          cart: Cart().copyWith(
            customerId: walkIn.id,
            customerName: walkIn.name,
          ),
          clearCustomer: true,
          lastCustomerPrices: const {},
          customers: updatedCustomers,
          moneyAccounts: updatedAccounts,
          lastCheckoutSaleId: saleId,
          lastChangeGiven: changeGiven,
        ),
      );
    } catch (e) {
      if (isClosed) return;
      emit(state.copyWith(
        status: PosStatus.failure,
        errorMessage: l10n(
          'فشل إتمام عملية البيع: $e',
          'Failed to complete sale: $e',
        ),
      ));
    }
  }
}
