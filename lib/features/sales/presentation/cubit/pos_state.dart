import 'package:equatable/equatable.dart';

import '../../../../core/money/money.dart';
import '../../../parties/domain/models/customer.dart';
import '../../../parties/domain/models/money_account.dart';
import '../../../products/domain/models/category.dart';
import '../../../products/domain/models/product.dart';
import '../../domain/models/cart.dart';
import '../../domain/repositories/sale_repository.dart';

enum PosStatus { initial, loading, ready, checkingOut, checkoutSuccess, failure }

class PosState extends Equatable {
  final PosStatus status;
  final Cart cart;
  final List<Product> products;
  final bool hasMoreProducts;
  final bool loadingProducts;
  final List<Category> categories;
  final String? selectedCategoryId;
  final String searchQuery;
  final List<Customer> customers;
  final Customer? selectedCustomer;
  final List<MoneyAccount> moneyAccounts;
  final MoneyAccount? defaultCashDrawer;
  final Map<String, CustomerLastPrice> lastCustomerPrices;
  final String? errorMessage;
  final String? lastCheckoutSaleId;
  final Money? lastChangeGiven;

  const PosState({
    this.status = PosStatus.initial,
    required this.cart,
    this.products = const [],
    this.hasMoreProducts = false,
    this.loadingProducts = false,
    this.categories = const [],
    this.selectedCategoryId,
    this.searchQuery = '',
    this.customers = const [],
    this.selectedCustomer,
    this.moneyAccounts = const [],
    this.defaultCashDrawer,
    this.lastCustomerPrices = const {},
    this.errorMessage,
    this.lastCheckoutSaleId,
    this.lastChangeGiven,
  });

  factory PosState.initial() {
    return PosState(
      status: PosStatus.initial,
      cart: Cart(),
    );
  }

  List<Product> get filteredProducts {
    final category = selectedCategoryId;
    final query = searchQuery.trim().toLowerCase();
    if (category == null && query.isEmpty) return products;
    return products.where((product) {
      if (category != null && product.categoryId != category) return false;
      return query.isEmpty ||
          product.name.toLowerCase().contains(query) ||
          (product.barcode?.toLowerCase().contains(query) ?? false) ||
          (product.sku?.toLowerCase().contains(query) ?? false);
    }).toList();
  }

  PosState copyWith({
    PosStatus? status,
    Cart? cart,
    List<Product>? products,
    bool? hasMoreProducts,
    bool? loadingProducts,
    List<Category>? categories,
    String? selectedCategoryId,
    bool clearCategory = false,
    String? searchQuery,
    List<Customer>? customers,
    Customer? selectedCustomer,
    bool clearCustomer = false,
    List<MoneyAccount>? moneyAccounts,
    MoneyAccount? defaultCashDrawer,
    bool clearDefaultCashDrawer = false,
    Map<String, CustomerLastPrice>? lastCustomerPrices,
    String? errorMessage,
    String? lastCheckoutSaleId,
    Money? lastChangeGiven,
  }) {
    return PosState(
      status: status ?? this.status,
      cart: cart ?? this.cart,
      products: products ?? this.products,
      hasMoreProducts: hasMoreProducts ?? this.hasMoreProducts,
      loadingProducts: loadingProducts ?? this.loadingProducts,
      categories: categories ?? this.categories,
      selectedCategoryId: clearCategory ? null : (selectedCategoryId ?? this.selectedCategoryId),
      searchQuery: searchQuery ?? this.searchQuery,
      customers: customers ?? this.customers,
      selectedCustomer: clearCustomer ? null : (selectedCustomer ?? this.selectedCustomer),
      moneyAccounts: moneyAccounts ?? this.moneyAccounts,
      defaultCashDrawer: clearDefaultCashDrawer ? null : (defaultCashDrawer ?? this.defaultCashDrawer),
      lastCustomerPrices: lastCustomerPrices ?? this.lastCustomerPrices,
      errorMessage: errorMessage,
      lastCheckoutSaleId: lastCheckoutSaleId ?? this.lastCheckoutSaleId,
      lastChangeGiven: lastChangeGiven ?? this.lastChangeGiven,
    );
  }

  @override
  List<Object?> get props => [
        status,
        cart,
        products,
        hasMoreProducts,
        loadingProducts,
        categories,
        selectedCategoryId,
        searchQuery,
        customers,
        selectedCustomer,
        moneyAccounts,
        defaultCashDrawer,
        lastCustomerPrices,
        errorMessage,
        lastCheckoutSaleId,
        lastChangeGiven,
      ];
}
