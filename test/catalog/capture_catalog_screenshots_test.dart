import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mini_business_os/app/app_strings.dart';
import 'package:mini_business_os/app/app_theme.dart';
import 'package:mini_business_os/app/locale_cubit.dart';
import 'package:mini_business_os/app/screens/merchant_home_screen.dart';
import 'package:mini_business_os/app/theme_cubit.dart';
import 'package:mini_business_os/core/config/activation_mode.dart';
import 'package:mini_business_os/core/database/app_database.dart' as db;
import 'package:mini_business_os/core/di/injection.dart';
import 'package:mini_business_os/core/money/money.dart';
import 'package:mini_business_os/core/quantity/quantity.dart';
import 'package:mini_business_os/features/activation/domain/models/activation_payload.dart';
import 'package:mini_business_os/features/activation/domain/models/business_preset.dart';
import 'package:mini_business_os/features/activation/domain/repositories/activation_repository.dart';
import 'package:mini_business_os/features/activation/presentation/screens/activation_screen.dart';
import 'package:mini_business_os/features/auth/domain/models/user_role.dart';
import 'package:mini_business_os/features/auth/domain/repositories/staff_repository.dart';
import 'package:mini_business_os/features/auth/domain/services/staff_auth_service.dart';
import 'package:mini_business_os/features/auth/presentation/cubit/policy_settings_cubit.dart';
import 'package:mini_business_os/features/auth/presentation/cubit/staff_auth_cubit.dart';
import 'package:mini_business_os/features/auth/presentation/cubit/staff_management_cubit.dart';
import 'package:mini_business_os/features/auth/presentation/screens/policy_settings_screen.dart';
import 'package:mini_business_os/features/auth/presentation/screens/staff_management_screen.dart';
import 'package:mini_business_os/features/backup/presentation/screens/backup_recovery_screen.dart';
import 'package:mini_business_os/features/commercial/domain/feature_access.dart';
import 'package:mini_business_os/features/expenses/domain/models/expense.dart';
import 'package:mini_business_os/features/expenses/domain/repositories/expense_repository.dart';
import 'package:mini_business_os/features/expenses/presentation/screens/expenses_list_screen.dart';
import 'package:mini_business_os/features/inventory/domain/models/warehouse.dart';
import 'package:mini_business_os/features/inventory/domain/repositories/warehouse_repository.dart';
import 'package:mini_business_os/features/inventory/presentation/screens/inventory_screen.dart';
import 'package:mini_business_os/features/inventory/presentation/screens/slow_stock_screen.dart';
import 'package:mini_business_os/features/inventory/presentation/screens/warehouses_screen.dart';
import 'package:mini_business_os/features/manufacturing/domain/models/bill_of_material.dart';
import 'package:mini_business_os/features/manufacturing/domain/models/work_order.dart';
import 'package:mini_business_os/features/manufacturing/domain/repositories/bom_repository.dart';
import 'package:mini_business_os/features/manufacturing/domain/repositories/work_order_repository.dart';
import 'package:mini_business_os/features/manufacturing/presentation/screens/bom_list_screen.dart';
import 'package:mini_business_os/features/manufacturing/presentation/screens/mrp_planner_screen.dart';
import 'package:mini_business_os/features/manufacturing/presentation/screens/work_order_detail_screen.dart';
import 'package:mini_business_os/features/manufacturing/presentation/screens/work_orders_list_screen.dart';
import 'package:mini_business_os/features/owner/presentation/widgets/daily_digest_screen.dart';
import 'package:mini_business_os/features/owner/presentation/widgets/owner_shell_screen.dart';
import 'package:mini_business_os/features/parties/domain/models/customer.dart';
import 'package:mini_business_os/features/parties/domain/models/party_transaction.dart';
import 'package:mini_business_os/features/parties/domain/models/supplier.dart';
import 'package:mini_business_os/features/parties/domain/repositories/party_repository.dart';
import 'package:mini_business_os/features/parties/presentation/screens/cheques_screen.dart';
import 'package:mini_business_os/features/parties/presentation/screens/collection_followup_screen.dart';
import 'package:mini_business_os/features/parties/presentation/screens/parties_list_screen.dart';
import 'package:mini_business_os/features/parties/presentation/screens/receipt_voucher_screen.dart';
import 'package:mini_business_os/features/products/domain/models/product.dart';
import 'package:mini_business_os/features/products/domain/models/product_item_type.dart';
import 'package:mini_business_os/features/products/domain/repositories/product_repository.dart';
import 'package:mini_business_os/features/products/presentation/screens/catalog_setup_screen.dart';
import 'package:mini_business_os/features/products/presentation/screens/product_form_screen.dart';
import 'package:mini_business_os/features/products/presentation/screens/products_list_screen.dart';
import 'package:mini_business_os/features/products/presentation/screens/replacement_pricing_screen.dart';
import 'package:mini_business_os/features/purchases/domain/models/purchase_invoice.dart';
import 'package:mini_business_os/features/purchases/domain/models/purchase_item.dart';
import 'package:mini_business_os/features/purchases/domain/models/purchase_payment.dart';
import 'package:mini_business_os/features/purchases/domain/repositories/purchase_repository.dart';
import 'package:mini_business_os/features/purchases/presentation/screens/purchase_planner_screen.dart';
import 'package:mini_business_os/features/purchases/presentation/screens/purchases_list_screen.dart';
import 'package:mini_business_os/features/reports/presentation/screens/reports_dashboard_screen.dart';
import 'package:mini_business_os/features/returns/domain/models/return_enums.dart';
import 'package:mini_business_os/features/returns/domain/models/return_item_record.dart';
import 'package:mini_business_os/features/returns/domain/models/return_record.dart';
import 'package:mini_business_os/features/returns/domain/repositories/return_repository.dart';
import 'package:mini_business_os/features/returns/presentation/screens/returns_list_screen.dart';
import 'package:mini_business_os/features/sales/domain/models/sale_invoice.dart';
import 'package:mini_business_os/features/sales/domain/models/sale_item.dart';
import 'package:mini_business_os/features/sales/domain/models/sale_payment.dart';
import 'package:mini_business_os/features/sales/domain/repositories/sale_repository.dart';
import 'package:mini_business_os/features/sales/domain/services/missed_demand.dart';
import 'package:mini_business_os/features/sales/presentation/screens/pos_screen.dart';
import 'package:mini_business_os/features/sales/presentation/screens/sale_detail_screen.dart';
import 'package:mini_business_os/features/sales/presentation/screens/sales_list_screen.dart';
import 'package:mini_business_os/features/sales/presentation/widgets/missed_demand_screen.dart';
import 'package:mini_business_os/features/settings/domain/repositories/settings_repository.dart';
import 'package:mini_business_os/features/settings/presentation/screens/merchant_settings_screen.dart';
import 'package:mini_business_os/features/shifts/domain/repositories/shift_repository.dart';
import 'package:mini_business_os/features/shifts/presentation/screens/cash_shift_screen.dart';
import 'package:path/path.dart' as p;

import '../support/staff_pin_fixture.dart';

const bool _captureEnabled = bool.fromEnvironment('CAPTURE_CATALOG');
const String _outDir = 'assets/catalog/screenshots';

Future<void> _loadRealFonts() async {
  Future<void> loadFontFamily(String family, List<String> paths) async {
    final loader = FontLoader(family);
    var loadedAny = false;
    for (final filePath in paths) {
      final file = File(filePath);
      if (file.existsSync()) {
        final bytes = await file.readAsBytes();
        loader.addFont(Future.value(ByteData.sublistView(bytes)));
        loadedAny = true;
      }
    }
    if (loadedAny) {
      await loader.load();
    }
  }

  await loadFontFamily('Cairo', const [
    'assets/fonts/Cairo-Regular.ttf',
    'assets/fonts/Cairo-SemiBold.ttf',
    'assets/fonts/Cairo-Bold.ttf',
    'assets/fonts/Cairo-ExtraBold.ttf',
  ]);

  String? symbolsRoot;
  final pkgConfigFile = File('.dart_tool/package_config.json');
  if (pkgConfigFile.existsSync()) {
    final pkgJson = jsonDecode(pkgConfigFile.readAsStringSync()) as Map<String, dynamic>;
    final packages = (pkgJson['packages'] as List<dynamic>).cast<Map<String, dynamic>>();
    for (final pkg in packages) {
      if (pkg['name'] == 'material_symbols_icons') {
        final rootUri = Uri.parse(pkg['rootUri'] as String);
        final resolved = rootUri.isAbsolute
            ? rootUri.toFilePath()
            : p.normalize(p.join(pkgConfigFile.parent.path, rootUri.toFilePath()));
        symbolsRoot = p.join(resolved, 'lib', 'fonts');
        break;
      }
    }
  }
  const fallbackSymbolsRoot =
      'build/flutter_assets/packages/material_symbols_icons/lib/fonts';
  final fontDir = (symbolsRoot != null && Directory(symbolsRoot).existsSync())
      ? symbolsRoot
      : fallbackSymbolsRoot;

  for (final style in const [
    'MaterialSymbolsRounded',
    'MaterialSymbolsOutlined',
    'MaterialSymbolsSharp',
  ]) {
    final ttf = p.join(fontDir, '$style.ttf');
    await loadFontFamily('packages/material_symbols_icons/$style', [ttf]);
    await loadFontFamily(style, [ttf]);
  }

  final materialCandidates = <String>[
    if (Platform.environment['FLUTTER_ROOT'] != null)
      p.join(
        Platform.environment['FLUTTER_ROOT']!,
        'bin',
        'cache',
        'artifacts',
        'material_fonts',
        'MaterialIcons-Regular.otf',
      ),
    p.join(
      Directory(Platform.resolvedExecutable).parent.parent.parent.parent.path,
      'artifacts',
      'material_fonts',
      'MaterialIcons-Regular.otf',
    ),
    r'D:\dev\flutter\bin\cache\artifacts\material_fonts\MaterialIcons-Regular.otf',
  ];
  await loadFontFamily('MaterialIcons', materialCandidates);
}

Widget _wrapScreen(Widget child) {
  Widget app = AppLocaleScope(
    locale: const Locale('ar'),
    child: MaterialApp(
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      home: child,
    ),
  );
  if (getIt.isRegistered<StaffAuthCubit>()) {
    app = BlocProvider<StaffAuthCubit>.value(
      value: getIt<StaffAuthCubit>(),
      child: app,
    );
  }
  if (getIt.isRegistered<LocaleCubit>()) {
    app = BlocProvider<LocaleCubit>.value(
      value: getIt<LocaleCubit>(),
      child: app,
    );
  }
  if (getIt.isRegistered<ThemeCubit>()) {
    app = BlocProvider<ThemeCubit>.value(
      value: getIt<ThemeCubit>(),
      child: app,
    );
  }
  return app;
}

Future<void> _captureWidget(
  WidgetTester tester, {
  required String filename,
  required Widget widget,
  required Size logicalSize,
  required double pixelRatio,
  int settleFrames = 14,
  Future<void> Function(WidgetTester tester)? afterPump,
}) async {
  tester.view.devicePixelRatio = pixelRatio;
  tester.view.physicalSize = Size(
    logicalSize.width * pixelRatio,
    logicalSize.height * pixelRatio,
  );
  final boundaryKey = GlobalKey();
  await tester.pumpWidget(
    RepaintBoundary(
      key: boundaryKey,
      child: _wrapScreen(widget),
    ),
  );
  for (var i = 0; i < settleFrames; i++) {
    await tester.pump(const Duration(milliseconds: 60));
  }
  if (afterPump != null) {
    await afterPump(tester);
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
  }
  await tester.runAsync(() async {
    await Future<void>.delayed(const Duration(milliseconds: 40));
  });
  await tester.pump(const Duration(milliseconds: 60));

  final boundary =
      boundaryKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: pixelRatio);
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    if (byteData == null) {
      throw StateError('Failed to encode $filename');
    }
    final file = File(p.join(_outDir, filename));
    file.parent.createSync(recursive: true);
    await file.writeAsBytes(byteData.buffer.asUint8List());
  });
}

void main() {
  test('catalog guide JSON schema is present and well-formed', () {
    final file = File('assets/catalog/guide_content.json');
    expect(file.existsSync(), isTrue);
    final data = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    final chapters = data['chapters'] as List<dynamic>;
    expect(chapters.length, 12);
  });

  testWidgets(
    'capture all real catalog screenshots',
    skip: !_captureEnabled,
    timeout: const Timeout(Duration(minutes: 6)),
    (tester) async {
      await tester.runAsync(() async {
        await _loadRealFonts();
        Directory(_outDir).createSync(recursive: true);
      });

      const desktop = Size(1280, 800);
      const mobile = Size(390, 844);
      const desktopDpr = 1.5;
      const mobileDpr = 2.0;

      // 1. Fresh DB for Activation screen screenshot
      final emptyDb = db.AppDatabase.forTesting(NativeDatabase.memory());
      await setupTestInjection(testDb: emptyDb);
      await _captureWidget(
        tester,
        filename: '01_activation_mobile.png',
        widget: const ActivationScreen(mode: ActivationMode.demo),
        logicalSize: mobile,
        pixelRatio: mobileDpr,
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(() => emptyDb.close());

      // 2. Seed rich realistic Arabic demo database
      final database = db.AppDatabase.forTesting(NativeDatabase.memory());
      await setupTestInjection(testDb: database);

      await getIt<ActivationRepository>().activateDevice(
        activationCode: ActivationPayload.demoCodeFor(
          BusinessPreset.factoryOperations,
        ),
        deviceName: 'كاشير الفرع الرئيسي',
        ownerPin: '7416',
        customPreset: BusinessPreset.factoryOperations,
      );

      final merchant =
          (await getIt<ActivationRepository>().getActiveMerchant())!;
      final branch = (await getIt<ActivationRepository>().getActiveBranch())!;
      final ownerRow = (await database.select(database.users).get())
          .singleWhere((u) => u.role == 'owner');
      await getIt<StaffAuthService>().switchActiveUser(
        userId: ownerRow.id,
        pin: '7416',
      );

      final settingsRepo = getIt<SettingsRepository>();
      final settings = await settingsRepo.getSettings(
        merchant.id,
        branchId: branch.id,
      );
      await settingsRepo.saveSettings(
        settings.copyWith(
          businessName: 'مؤسسة النور للتجارة والتصنيع',
          branchName: 'الفرع الرئيسي - القاهرة',
          ownerName: 'أحمد محمود',
          phone: '01012345678',
          address: 'شارع التحرير - وسط البلد - القاهرة',
          currency: 'EGP',
          taxNumber: '412-889-301',
          taxesEnabled: true,
          defaultTaxRateBasisPoints: 1400,
          pricesIncludeTax: false,
          defaultProductTaxable: true,
          manufacturingEnabled: true,
          multiWarehouseEnabled: true,
        ),
        branchId: branch.id,
      );

      // Staff members
      final staffRepo = getIt<StaffRepository>();
      final manager = await staffRepo.createStaffMember(
        merchantId: merchant.id,
        branchId: branch.id,
        name: 'كريم سعيد',
        role: UserRole.manager,
        pin: '2580',
      );
      final cashier = await staffRepo.createStaffMember(
        merchantId: merchant.id,
        branchId: branch.id,
        name: 'سارة علي',
        role: UserRole.cashier,
        pin: '1357',
      );
      // Keep manager & cashier referenced and active
      expect(manager.id.isNotEmpty, isTrue);

      // Catalog: categories & units
      final productRepo = getIt<ProductRepository>();
      final catFinished = await productRepo.createCategory(
        'منتجات تامة',
        merchantId: merchant.id,
        branchId: branch.id,
      );
      final catRaw = await productRepo.createCategory(
        'مواد خام',
        merchantId: merchant.id,
        branchId: branch.id,
      );
      final catPack = await productRepo.createCategory(
        'تعبئة وتغليف',
        merchantId: merchant.id,
        branchId: branch.id,
      );
      final unitPiece = await productRepo.createUnit(
        'قطعة',
        'قطعة',
        scale: 1,
        merchantId: merchant.id,
        branchId: branch.id,
      );
      final unitMeter = await productRepo.createUnit(
        'متر',
        'م',
        scale: 100,
        merchantId: merchant.id,
        branchId: branch.id,
      );
      final unitBox = await productRepo.createUnit(
        'علبة',
        'علبة',
        scale: 1,
        merchantId: merchant.id,
        branchId: branch.id,
      );
      await productRepo.createUnit(
        'كيلو',
        'كجم',
        scale: 1000,
        merchantId: merchant.id,
        branchId: branch.id,
      );

      // Products
      final pShirt = await productRepo.saveProduct(
        Product(
          id: 'cat-prod-shirt',
          merchantId: merchant.id,
          branchId: branch.id,
          categoryId: catFinished.id,
          name: 'قميص قطن فاخر',
          barcode: '622100100101',
          baseUnit: unitPiece,
          defaultSellingPrice: const Money(45000),
          purchaseCost: const Money(24000),
          reorderLevel: const Quantity(10, scale: 1),
          itemType: ProductItemType.finishedGood,
        ),
        branchId: branch.id,
        initialStock: const Quantity(48, scale: 1),
        initialCost: const Money(24000),
      );
      final pPolo = await productRepo.saveProduct(
        Product(
          id: 'cat-prod-polo',
          merchantId: merchant.id,
          branchId: branch.id,
          categoryId: catFinished.id,
          name: 'تيشيرت بولو صيفي',
          barcode: '622100100102',
          baseUnit: unitPiece,
          defaultSellingPrice: const Money(32000),
          purchaseCost: const Money(17500),
          reorderLevel: const Quantity(15, scale: 1),
          itemType: ProductItemType.finishedGood,
        ),
        branchId: branch.id,
        initialStock: const Quantity(65, scale: 1),
        initialCost: const Money(17500),
      );
      await productRepo.saveProduct(
        Product(
          id: 'cat-prod-jeans',
          merchantId: merchant.id,
          branchId: branch.id,
          categoryId: catFinished.id,
          name: 'بنطلون جينز كلاسيك',
          barcode: '622100100103',
          baseUnit: unitPiece,
          defaultSellingPrice: const Money(68000),
          purchaseCost: const Money(39000),
          reorderLevel: const Quantity(10, scale: 1),
          itemType: ProductItemType.finishedGood,
        ),
        branchId: branch.id,
        initialStock: const Quantity(5, scale: 1), // low stock alert!
        initialCost: const Money(39000),
      );
      final pJacket = await productRepo.saveProduct(
        Product(
          id: 'cat-prod-jacket',
          merchantId: merchant.id,
          branchId: branch.id,
          categoryId: catFinished.id,
          name: 'جاكيت شتوي مبطن',
          barcode: '622100100104',
          baseUnit: unitPiece,
          defaultSellingPrice: const Money(125000),
          purchaseCost: const Money(78000),
          reorderLevel: const Quantity(5, scale: 1),
          itemType: ProductItemType.finishedGood,
        ),
        branchId: branch.id,
        initialStock: const Quantity(22, scale: 1),
        initialCost: const Money(78000),
      );
      final pFabric = await productRepo.saveProduct(
        Product(
          id: 'cat-raw-fabric',
          merchantId: merchant.id,
          branchId: branch.id,
          categoryId: catRaw.id,
          name: 'قماش قطن مصري 100%',
          barcode: '622100200201',
          baseUnit: unitMeter,
          defaultSellingPrice: const Money(14000),
          purchaseCost: const Money(9500),
          reorderLevel: const Quantity(4000, scale: 100),
          itemType: ProductItemType.rawMaterial,
        ),
        branchId: branch.id,
        initialStock: const Quantity(12000, scale: 100), // 120.00 m
        initialCost: const Money(9500),
      );
      final pButtons = await productRepo.saveProduct(
        Product(
          id: 'cat-raw-buttons',
          merchantId: merchant.id,
          branchId: branch.id,
          categoryId: catRaw.id,
          name: 'أزرار صدف فاخرة',
          barcode: '622100200202',
          baseUnit: unitPiece,
          defaultSellingPrice: const Money(400),
          purchaseCost: const Money(200),
          reorderLevel: const Quantity(100, scale: 1),
          itemType: ProductItemType.rawMaterial,
        ),
        branchId: branch.id,
        initialStock: const Quantity(180, scale: 1), // short for draft WO!
        initialCost: const Money(200),
      );
      final pBox = await productRepo.saveProduct(
        Product(
          id: 'cat-raw-box',
          merchantId: merchant.id,
          branchId: branch.id,
          categoryId: catPack.id,
          name: 'علبة تغليف كرتون فاخرة',
          barcode: '622100300301',
          baseUnit: unitBox,
          defaultSellingPrice: const Money(2500),
          purchaseCost: const Money(1500),
          reorderLevel: const Quantity(20, scale: 1),
          itemType: ProductItemType.rawMaterial,
        ),
        branchId: branch.id,
        initialStock: const Quantity(14, scale: 1), // low stock + short for MRP!
        initialCost: const Money(1500),
      );

      // Parties & money accounts
      final partyRepo = getIt<PartyRepository>();
      await partyRepo.seedDefaultPartiesIfEmpty(merchant.id, branch.id);
      final accounts = await partyRepo.getMoneyAccounts(
        merchantId: merchant.id,
        branchId: branch.id,
      );
      final cashAcc = accounts.first;
      final customers = await partyRepo.getCustomers(
        merchantId: merchant.id,
        branchId: branch.id,
      );
      final walkIn = customers.firstWhere((c) => c.isWalkIn);
      final custAmal = Customer(
        id: 'cat-cust-amal',
        merchantId: merchant.id,
        branchId: branch.id,
        name: 'شركة الأمل للتوزيع',
        phone: '01098765432',
        address: 'مدينة نصر - القاهرة',
        creditLimit: const Money(5000000),
      );
      await partyRepo.saveCustomer(
        custAmal,
        branchId: branch.id,
        initialBalance: const Money(350000),
        initialDirection: TransactionDirection.debit,
      );
      final custShrouk = Customer(
        id: 'cat-cust-shrouk',
        merchantId: merchant.id,
        branchId: branch.id,
        name: 'محل الشروق للملابس',
        phone: '01234567890',
        address: 'المعادي - القاهرة',
        creditLimit: const Money(3000000),
      );
      await partyRepo.saveCustomer(
        custShrouk,
        branchId: branch.id,
        initialBalance: const Money(125000),
        initialDirection: TransactionDirection.debit,
      );

      final supDelta = Supplier(
        id: 'cat-sup-delta',
        merchantId: merchant.id,
        branchId: branch.id,
        name: 'مصنع الدلتا للغزل والنسيج',
        phone: '01122334455',
        address: 'المحلة الكبرى',
      );
      await partyRepo.saveSupplier(
        supDelta,
        branchId: branch.id,
        initialBalance: const Money(420000),
        initialDirection: TransactionDirection.credit,
      );
      final supNile = Supplier(
        id: 'cat-sup-nile',
        merchantId: merchant.id,
        branchId: branch.id,
        name: 'شركة النيل للتوريدات والتغليف',
        phone: '01555667788',
        address: 'العاشر من رمضان',
      );
      await partyRepo.saveSupplier(supNile, branchId: branch.id);

      // Warehouses
      final whRepo = getIt<WarehouseRepository>();
      final whMain = await whRepo.saveWarehouse(
        Warehouse(
          id: 'cat-wh-main',
          merchantId: merchant.id,
          branchId: branch.id,
          name: 'المخزن الرئيسي',
          warehouseType: WarehouseType.finishedGoods,
          isDefault: true,
        ),
      );
      final whRaw = await whRepo.saveWarehouse(
        Warehouse(
          id: 'cat-wh-raw',
          merchantId: merchant.id,
          branchId: branch.id,
          name: 'مخزن الخامات',
          warehouseType: WarehouseType.rawMaterials,
        ),
      );
      final whFin = await whRepo.saveWarehouse(
        Warehouse(
          id: 'cat-wh-fin',
          merchantId: merchant.id,
          branchId: branch.id,
          name: 'مخزن الإنتاج التام',
          warehouseType: WarehouseType.finishedGoods,
        ),
      );
      await whRepo.adjustWarehouseStock(
        merchantId: merchant.id,
        branchId: branch.id,
        warehouseId: whRaw.id,
        productId: pFabric.id,
        delta: const Quantity(8000, scale: 100),
      );
      await whRepo.adjustWarehouseStock(
        merchantId: merchant.id,
        branchId: branch.id,
        warehouseId: whMain.id,
        productId: pShirt.id,
        delta: const Quantity(20, scale: 1),
      );
      await whRepo.transferBetweenWarehouses(
        merchantId: merchant.id,
        branchId: branch.id,
        fromWarehouseId: whMain.id,
        toWarehouseId: whFin.id,
        productId: pShirt.id,
        quantity: const Quantity(8, scale: 1),
        notes: 'تجهيز طلبية الأمل',
      );

      // Open Cash Shift
      await getIt<ShiftRepository>().openShift(
        merchantId: merchant.id,
        branchId: branch.id,
        userId: ownerRow.id,
        openingCash: const Money(250000),
      );

      // Sales
      final now = DateTime.now();
      final saleRepo = getIt<SaleRepository>();
      final sale1Id = 'cat-sale-1';
      await saleRepo.checkoutSale(
        sale: SaleInvoice(
          id: sale1Id,
          merchantId: merchant.id,
          branchId: branch.id,
          cashierId: ownerRow.id,
          invoiceNumber: 'INV-0001',
          customerId: custAmal.id,
          customerName: custAmal.name,
          subtotal: const Money(154000),
          discountAmount: const Money(4000),
          taxAmount: const Money(21000),
          totalAmount: const Money(171000),
          paidAmount: const Money(120000),
          remainingAmount: const Money(51000),
          paymentStatus: PaymentStatus.partiallyPaid,
          createdAt: now.subtract(const Duration(minutes: 25)),
          updatedAt: now.subtract(const Duration(minutes: 25)),
        ),
        items: [
          SaleItem(
            id: 'cat-si-1',
            saleId: sale1Id,
            productId: pShirt.id,
            productName: pShirt.name,
            productBarcode: pShirt.barcode,
            unitId: unitPiece.id,
            unitName: unitPiece.name,
            quantity: const Quantity(2, scale: 1),
            unitPrice: const Money(45000),
            costPriceSnapshot: const Money(24000),
            totalPrice: const Money(90000),
            createdAt: now,
          ),
          SaleItem(
            id: 'cat-si-2',
            saleId: sale1Id,
            productId: pPolo.id,
            productName: pPolo.name,
            productBarcode: pPolo.barcode,
            unitId: unitPiece.id,
            unitName: unitPiece.name,
            quantity: const Quantity(2, scale: 1),
            unitPrice: const Money(32000),
            costPriceSnapshot: const Money(17500),
            totalPrice: const Money(64000),
            createdAt: now,
          ),
        ],
        payments: [
          SalePayment(
            id: 'cat-sp-1',
            merchantId: merchant.id,
            branchId: branch.id,
            saleId: sale1Id,
            moneyAccountId: cashAcc.id,
            moneyAccountName: cashAcc.name,
            amount: const Money(120000),
            paymentMethod: PaymentMethod.cash,
            createdAt: now,
          ),
        ],
      );

      final sale2Id = 'cat-sale-2';
      await saleRepo.checkoutSale(
        sale: SaleInvoice(
          id: sale2Id,
          merchantId: merchant.id,
          branchId: branch.id,
          cashierId: ownerRow.id,
          invoiceNumber: 'INV-0002',
          customerId: walkIn.id,
          customerName: walkIn.name,
          customerIsWalkIn: true,
          subtotal: const Money(250000),
          discountAmount: const Money(0),
          taxAmount: const Money(0),
          totalAmount: const Money(250000),
          paidAmount: const Money(250000),
          remainingAmount: const Money(0),
          paymentStatus: PaymentStatus.paid,
          createdAt: now.subtract(const Duration(minutes: 15)),
          updatedAt: now.subtract(const Duration(minutes: 15)),
        ),
        items: [
          SaleItem(
            id: 'cat-si-3',
            saleId: sale2Id,
            productId: pJacket.id,
            productName: pJacket.name,
            productBarcode: pJacket.barcode,
            unitId: unitPiece.id,
            unitName: unitPiece.name,
            quantity: const Quantity(2, scale: 1),
            unitPrice: const Money(125000),
            costPriceSnapshot: const Money(78000),
            totalPrice: const Money(250000),
            createdAt: now,
          ),
        ],
        payments: [
          SalePayment(
            id: 'cat-sp-2',
            merchantId: merchant.id,
            branchId: branch.id,
            saleId: sale2Id,
            moneyAccountId: cashAcc.id,
            moneyAccountName: cashAcc.name,
            amount: const Money(250000),
            paymentMethod: PaymentMethod.cash,
            createdAt: now,
          ),
        ],
      );

      // Purchase invoice
      final purRepo = getIt<PurchaseRepository>();
      final pur1Id = 'cat-pur-1';
      await purRepo.receivePurchase(
        purchase: PurchaseInvoice(
          id: pur1Id,
          merchantId: merchant.id,
          branchId: branch.id,
          invoiceNumber: 'PUR-0001',
          supplierId: supDelta.id,
          supplierName: supDelta.name,
          subtotal: const Money(190000),
          totalAmount: const Money(190000),
          paidAmount: const Money(100000),
          remainingAmount: const Money(90000),
          paymentStatus: PurchasePaymentStatus.partiallyPaid,
          createdAt: now.subtract(const Duration(minutes: 30)),
          updatedAt: now.subtract(const Duration(minutes: 30)),
        ),
        items: [
          PurchaseItem(
            id: 'cat-pi-1',
            purchaseId: pur1Id,
            productId: pFabric.id,
            productName: pFabric.name,
            unitId: unitMeter.id,
            unitName: unitMeter.name,
            quantity: const Quantity(2000, scale: 100),
            unitCost: const Money(9500),
            totalCost: const Money(190000),
            createdAt: now,
          ),
        ],
        payments: [
          PurchasePayment(
            id: 'cat-pp-1',
            merchantId: merchant.id,
            branchId: branch.id,
            purchaseId: pur1Id,
            moneyAccountId: cashAcc.id,
            moneyAccountName: cashAcc.name,
            amount: const Money(100000),
            paymentMethod: PaymentMethod.cash,
            createdAt: now,
          ),
        ],
      );

      // Expenses
      final expRepo = getIt<ExpenseRepository>();
      await expRepo.recordExpense(
        Expense(
          id: 'cat-exp-1',
          merchantId: merchant.id,
          branchId: branch.id,
          moneyAccountId: cashAcc.id,
          moneyAccountName: cashAcc.name,
          categoryId: 'utilities',
          categoryName: 'كهرباء ومرافق',
          amount: const Money(35000),
          recipientName: 'شركة الكهرباء',
          notes: 'فاتورة كهرباء شهر ديسمبر',
          expenseDate: now,
          createdAt: now,
        ),
      );
      await expRepo.recordExpense(
        Expense(
          id: 'cat-exp-2',
          merchantId: merchant.id,
          branchId: branch.id,
          moneyAccountId: cashAcc.id,
          moneyAccountName: cashAcc.name,
          categoryId: 'shipping',
          categoryName: 'شحن وتوصيل',
          amount: const Money(18000),
          recipientName: 'شركة الشحن السريع',
          notes: 'توصيل طلبية شركة الأمل',
          expenseDate: now,
          createdAt: now,
        ),
      );

      // Return record (linked to sale2 with exact zero-tax/zero-discount snapshot)
      await getIt<ReturnRepository>().processSaleReturn(
        returnRecord: ReturnRecord(
          id: 'cat-ret-1',
          merchantId: merchant.id,
          branchId: branch.id,
          returnNumber: 'RET-0001',
          returnType: ReturnType.saleReturn,
          sourceInvoiceId: sale2Id,
          sourceInvoiceNumber: 'INV-0002',
          partyId: walkIn.id,
          partyName: walkIn.name,
          subtotal: const Money(125000),
          taxAmount: const Money(0),
          totalAmount: const Money(125000),
          refundMethod: RefundMethod.cash,
          moneyAccountId: cashAcc.id,
          notes: 'استرجاع مقاس غير مناسب',
          createdAt: now.subtract(const Duration(minutes: 5)),
        ),
        sourceSaleId: sale2Id,
        items: [
          ReturnItemRecord(
            id: 'cat-ri-1',
            returnId: 'cat-ret-1',
            productId: pJacket.id,
            sourceInvoiceItemId: 'cat-si-3',
            productName: pJacket.name,
            unitId: unitPiece.id,
            unitName: unitPiece.name,
            quantity: const Quantity(1, scale: 1),
            unitCost: const Money(78000),
            unitPrice: const Money(125000),
            totalAmount: const Money(125000),
          ),
        ],
      );

      // Pending cheque
      await database.into(database.paymentCheques).insert(
            db.PaymentChequesCompanion.insert(
              id: 'cat-chq-1',
              merchantId: merchant.id,
              branchId: branch.id,
              partyType: 'customer',
              partyId: custShrouk.id,
              accountId: cashAcc.id,
              currency: 'EGP',
              amount: 75000,
              chequeNumber: 'CHQ-99812',
              notes: const Value('شيك سداد دفعة من محل الشروق - بنك مصر'),
              requestHash: 'cat-chq-hash-1',
              status: 'pending',
              registeredAt: now,
            ),
          );

      // Pending approval request for Owner Decision Inbox
      await database.into(database.approvalRequests).insert(
            db.ApprovalRequestsCompanion.insert(
              id: 'cat-appr-1',
              merchantId: merchant.id,
              branchId: branch.id,
              requestedByUserId: cashier.id,
              actionType: 'discount',
              targetEntityId: 'draft-inv-003',
              targetEntityDescription: 'طلب خصم 15% على فاتورة شركة الأمل',
              requestedValue: '15%',
              policyLimit: '5%',
              status: 'pending',
              reason: const Value('عميل جملة وطلب كمية كبيرة'),
            ),
          );

      // BOM & Work Orders & MRP shortage
      final bomRepo = getIt<BomRepository>();
      final bom = await bomRepo.saveBom(
        BillOfMaterial(
          id: 'cat-bom-shirt',
          merchantId: merchant.id,
          branchId: branch.id,
          outputProductId: pShirt.id,
          outputProductName: pShirt.name,
          outputUnitId: unitPiece.id,
          outputUnitSymbol: unitPiece.symbol,
          outputQuantity: const Quantity(1, scale: 1),
          name: 'وصفة تصنيع قميص قطن فاخر',
          standardOverhead: const Money(4500),
          items: [
            BomItem(
              id: 'cat-bi-1',
              bomId: 'cat-bom-shirt',
              materialProductId: pFabric.id,
              materialProductName: pFabric.name,
              unitId: unitMeter.id,
              unitSymbol: unitMeter.symbol,
              quantity: const Quantity(150, scale: 100), // 1.50 m
            ),
            BomItem(
              id: 'cat-bi-2',
              bomId: 'cat-bom-shirt',
              materialProductId: pButtons.id,
              materialProductName: pButtons.name,
              unitId: unitPiece.id,
              unitSymbol: unitPiece.symbol,
              quantity: const Quantity(6, scale: 1),
            ),
            BomItem(
              id: 'cat-bi-3',
              bomId: 'cat-bom-shirt',
              materialProductId: pBox.id,
              materialProductName: pBox.name,
              unitId: unitBox.id,
              unitSymbol: unitBox.symbol,
              quantity: const Quantity(1, scale: 1),
            ),
          ],
        ),
      );

      final woRepo = getIt<WorkOrderRepository>();
      final wo1 = await woRepo.createWorkOrder(
        merchantId: merchant.id,
        branchId: branch.id,
        bomId: bom.id,
        outputProductId: pShirt.id,
        outputUnitId: unitPiece.id,
        plannedQuantity: const Quantity(10, scale: 1),
        sourceWarehouseId: whRaw.id,
        targetWarehouseId: whFin.id,
        batchCode: 'BATCH-2026-12A',
        notes: 'دفعة الموسم الشتوي',
        createdByUserId: ownerRow.id,
      );
      await woRepo.startAndIssueMaterials(
        orderId: wo1.id,
        merchantId: merchant.id,
        branchId: branch.id,
        warehouseId: whRaw.id,
      );
      await woRepo.addCost(
        orderId: wo1.id,
        merchantId: merchant.id,
        branchId: branch.id,
        costType: WorkOrderCostType.labor,
        description: 'أجور قص وتفصيل وتشطيب',
        amount: const Money(35000),
        createdByUserId: ownerRow.id,
      );

      // Second draft order creates a clear MRP shortage on boxes & buttons
      await woRepo.createWorkOrder(
        merchantId: merchant.id,
        branchId: branch.id,
        bomId: bom.id,
        outputProductId: pShirt.id,
        outputUnitId: unitPiece.id,
        plannedQuantity: const Quantity(40, scale: 1),
        sourceWarehouseId: whRaw.id,
        targetWarehouseId: whFin.id,
        batchCode: 'BATCH-2026-12B',
        notes: 'طلبية توزيع يناير',
        createdByUserId: ownerRow.id,
      );

      // CommercialScope for commercial tools
      final scope = CommercialScope.forTesting(
        database,
        merchant.id,
        branch.id,
        ownerRow.id,
      );
      await MissedDemandService(scope).recordMiss(
        const MissInput(
          name: 'معطف صوف رجالي مقاس XL',
          quantity: 5,
          scale: 1,
          unitName: 'قطعة',
          priceMinor: 165000,
        ),
      );

      // ---- Capture screens 02..36 ----
      await _captureWidget(
        tester,
        filename: '02_home_desktop.png',
        widget: const MerchantHomeScreen(),
        logicalSize: desktop,
        pixelRatio: desktopDpr,
      );
      await _captureWidget(
        tester,
        filename: '03_home_mobile.png',
        widget: const MerchantHomeScreen(),
        logicalSize: mobile,
        pixelRatio: mobileDpr,
      );
      await _captureWidget(
        tester,
        filename: '04_settings_mobile.png',
        widget: const MerchantSettingsScreen(),
        logicalSize: mobile,
        pixelRatio: mobileDpr,
      );
      await _captureWidget(
        tester,
        filename: '05_products_desktop.png',
        widget: const ProductsListScreen(),
        logicalSize: desktop,
        pixelRatio: desktopDpr,
      );
      await _captureWidget(
        tester,
        filename: '06_product_form_mobile.png',
        widget: const ProductFormScreen(),
        logicalSize: mobile,
        pixelRatio: mobileDpr,
      );
      await _captureWidget(
        tester,
        filename: '07_catalog_setup_mobile.png',
        widget: const CatalogSetupScreen(),
        logicalSize: mobile,
        pixelRatio: mobileDpr,
      );
      await _captureWidget(
        tester,
        filename: '08_replacement_pricing_mobile.png',
        widget: ReplacementPricingScreen(scope: scope),
        logicalSize: mobile,
        pixelRatio: mobileDpr,
      );
      await _captureWidget(
        tester,
        filename: '09_pos_desktop.png',
        widget: const PosScreen(),
        logicalSize: desktop,
        pixelRatio: desktopDpr,
      );
      await _captureWidget(
        tester,
        filename: '10_sales_list_mobile.png',
        widget: const SalesListScreen(),
        logicalSize: mobile,
        pixelRatio: mobileDpr,
      );
      await _captureWidget(
        tester,
        filename: '11_sale_detail_mobile.png',
        widget: SaleDetailScreen(saleId: sale1Id),
        logicalSize: mobile,
        pixelRatio: mobileDpr,
      );
      await _captureWidget(
        tester,
        filename: '12_missed_demand_mobile.png',
        widget: MissedDemandScreen(scope: scope),
        logicalSize: mobile,
        pixelRatio: mobileDpr,
      );
      await _captureWidget(
        tester,
        filename: '13_shifts_mobile.png',
        widget: const CashShiftScreen(),
        logicalSize: mobile,
        pixelRatio: mobileDpr,
      );
      await _captureWidget(
        tester,
        filename: '14_expenses_mobile.png',
        widget: const ExpensesListScreen(),
        logicalSize: mobile,
        pixelRatio: mobileDpr,
      );
      await _captureWidget(
        tester,
        filename: '15_parties_desktop.png',
        widget: const PartiesListScreen(),
        logicalSize: desktop,
        pixelRatio: desktopDpr,
      );
      await _captureWidget(
        tester,
        filename: '16_receipt_voucher_mobile.png',
        widget: ReceiptVoucherScreen(initialCustomerId: custAmal.id),
        logicalSize: mobile,
        pixelRatio: mobileDpr,
      );
      await _captureWidget(
        tester,
        filename: '17_cheques_mobile.png',
        widget: ChequesScreen(merchantId: merchant.id, branchId: branch.id),
        logicalSize: mobile,
        pixelRatio: mobileDpr,
      );
      await _captureWidget(
        tester,
        filename: '18_collection_followup_mobile.png',
        widget: CollectionFollowupScreen(scope: scope),
        logicalSize: mobile,
        pixelRatio: mobileDpr,
      );
      await _captureWidget(
        tester,
        filename: '19_purchases_desktop.png',
        widget: const PurchasesListScreen(),
        logicalSize: desktop,
        pixelRatio: desktopDpr,
      );
      await _captureWidget(
        tester,
        filename: '20_purchase_planner_mobile.png',
        widget: PurchasePlannerScreen(scope: scope),
        logicalSize: mobile,
        pixelRatio: mobileDpr,
      );
      await _captureWidget(
        tester,
        filename: '21_returns_mobile.png',
        widget: const ReturnsListScreen(),
        logicalSize: mobile,
        pixelRatio: mobileDpr,
      );
      await _captureWidget(
        tester,
        filename: '22_inventory_desktop.png',
        widget: const InventoryScreen(),
        logicalSize: desktop,
        pixelRatio: desktopDpr,
      );
      await _captureWidget(
        tester,
        filename: '23_warehouses_desktop.png',
        widget: const WarehousesScreen(),
        logicalSize: desktop,
        pixelRatio: desktopDpr,
      );
      await _captureWidget(
        tester,
        filename: '24_slow_stock_mobile.png',
        widget: SlowStockScreen(scope: scope),
        logicalSize: mobile,
        pixelRatio: mobileDpr,
      );
      await _captureWidget(
        tester,
        filename: '25_boms_desktop.png',
        widget: const BomListScreen(),
        logicalSize: desktop,
        pixelRatio: desktopDpr,
      );
      await _captureWidget(
        tester,
        filename: '26_work_orders_desktop.png',
        widget: const WorkOrdersListScreen(),
        logicalSize: desktop,
        pixelRatio: desktopDpr,
      );
      await _captureWidget(
        tester,
        filename: '27_work_order_detail_desktop.png',
        widget: WorkOrderDetailScreen(orderId: wo1.id),
        logicalSize: desktop,
        pixelRatio: desktopDpr,
      );
      await _captureWidget(
        tester,
        filename: '28_mrp_desktop.png',
        widget: const MrpPlannerScreen(),
        logicalSize: desktop,
        pixelRatio: desktopDpr,
      );
      await _captureWidget(
        tester,
        filename: '29_reports_daily_desktop.png',
        widget: const ReportsDashboardScreen(),
        logicalSize: desktop,
        pixelRatio: desktopDpr,
        settleFrames: 20,
      );
      await _captureWidget(
        tester,
        filename: '30_reports_profit_desktop.png',
        widget: const ReportsDashboardScreen(),
        logicalSize: desktop,
        pixelRatio: desktopDpr,
        settleFrames: 20,
        afterPump: (t) async {
          final profitTab = find.textContaining('الأرباح');
          if (profitTab.evaluate().isNotEmpty) {
            await t.tap(profitTab.first);
            for (var i = 0; i < 12; i++) {
              await t.pump(const Duration(milliseconds: 60));
            }
          }
        },
      );
      await _captureWidget(
        tester,
        filename: '31_staff_mobile.png',
        widget: BlocProvider<StaffManagementCubit>(
          create: (_) => getIt<StaffManagementCubit>()
            ..loadStaff(merchantId: merchant.id, branchId: branch.id),
          child: StaffManagementScreen(
            merchantId: merchant.id,
            branchId: branch.id,
          ),
        ),
        logicalSize: mobile,
        pixelRatio: mobileDpr,
      );
      await _captureWidget(
        tester,
        filename: '32_policies_mobile.png',
        widget: BlocProvider<PolicySettingsCubit>(
          create: (_) => getIt<PolicySettingsCubit>(),
          child: PolicySettingsScreen(merchantId: merchant.id),
        ),
        logicalSize: mobile,
        pixelRatio: mobileDpr,
      );
      await _captureWidget(
        tester,
        filename: '33_backup_mobile.png',
        widget: const BackupRecoveryScreen(),
        logicalSize: mobile,
        pixelRatio: mobileDpr,
      );
      await _captureWidget(
        tester,
        filename: '34_owner_pulse_desktop.png',
        widget: OwnerShellScreen(
          merchantId: merchant.id,
          decisionBranchId: branch.id,
          isOwnerOnlyDevice: false,
          initialTab: 0,
        ),
        logicalSize: desktop,
        pixelRatio: desktopDpr,
        settleFrames: 18,
      );
      await _captureWidget(
        tester,
        filename: '35_owner_decisions_mobile.png',
        widget: OwnerShellScreen(
          merchantId: merchant.id,
          decisionBranchId: branch.id,
          isOwnerOnlyDevice: false,
          initialTab: 1,
        ),
        logicalSize: mobile,
        pixelRatio: mobileDpr,
        settleFrames: 18,
      );
      await _captureWidget(
        tester,
        filename: '36_daily_digest_mobile.png',
        widget: DailyDigestScreen(scope: scope),
        logicalSize: mobile,
        pixelRatio: mobileDpr,
      );

      // Verify every screenshot referenced by guide_content.json exists & is non-empty
      final guide = jsonDecode(
        File('assets/catalog/guide_content.json').readAsStringSync(),
      ) as Map<String, dynamic>;
      final chapters = (guide['chapters'] as List<dynamic>).cast<Map<String, dynamic>>();
      for (final ch in chapters) {
        for (final sec in (ch['sections'] as List<dynamic>).cast<Map<String, dynamic>>()) {
          final file = File(p.join(_outDir, sec['screenshot'] as String));
          expect(file.existsSync(), isTrue, reason: 'Missing ${file.path}');
          expect(
            file.lengthSync(),
            greaterThan(5000),
            reason: 'Screenshot too small: ${file.path}',
          );
        }
      }

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(() => database.close());
    },
  );
}
