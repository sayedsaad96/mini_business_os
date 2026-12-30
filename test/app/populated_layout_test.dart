import 'package:drift/native.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mini_business_os/app/app.dart';
import 'package:mini_business_os/app/app_router.dart';
import 'package:mini_business_os/app/app_theme.dart';
import 'package:mini_business_os/features/returns/presentation/widgets/invoice_price_correction_dialog.dart';
import 'package:mini_business_os/app/locale_cubit.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/di/injection.dart';
import 'package:mini_business_os/core/money/money.dart';
import 'package:mini_business_os/core/quantity/quantity.dart';
import 'package:mini_business_os/features/activation/domain/repositories/activation_repository.dart';
import 'package:mini_business_os/features/auth/domain/services/staff_auth_service.dart';
import 'package:mini_business_os/features/commercial/domain/feature_access.dart';
import 'package:mini_business_os/features/owner/presentation/widgets/daily_digest_screen.dart';
import 'package:mini_business_os/features/owner/presentation/widgets/operation_review_screen.dart';
import 'package:mini_business_os/features/parties/domain/models/customer.dart';
import 'package:mini_business_os/features/parties/domain/models/supplier.dart';
import 'package:mini_business_os/features/parties/domain/repositories/party_repository.dart';
import 'package:mini_business_os/features/products/domain/models/product.dart';
import 'package:mini_business_os/features/products/domain/repositories/product_repository.dart';
import 'package:mini_business_os/features/purchases/domain/models/purchase_invoice.dart';
import 'package:mini_business_os/features/purchases/domain/models/purchase_item.dart';
import 'package:mini_business_os/features/purchases/domain/repositories/purchase_repository.dart';
import 'package:mini_business_os/features/sales/domain/models/sale_invoice.dart';
import 'package:mini_business_os/features/sales/domain/models/sale_item.dart';
import 'package:mini_business_os/features/sales/domain/repositories/sale_repository.dart';

import '../support/layout_fonts.dart';
import '../support/staff_pin_fixture.dart';

const _name =
    'المجموعة الدولية لتصنيع وتوريد المستلزمات الصناعية والتجارية • International Wholesale Distribution and Logistics';
const _address = 'المنطقة الصناعية الثالثة، مبنى رقم ١٢٣، الطابق الرابع، مكتب التوريدات والمخازن الرئيسية';
const _count = 32;
const _cost = 12345678901;
const _price = 98765432109;

Future<CommercialScope> _populate(AppDatabase db, String language) async {
  await setupTestInjection(testDb: db);
  await getIt.unregister<LocaleCubit>();
  getIt.registerSingleton<LocaleCubit>(LocaleCubit(initialLocale: Locale(language)));
  await getIt<ActivationRepository>().activateDevice(
    activationCode: 'ACT-GARMENT-2026',
    deviceName: 'QA',
    ownerPin: '7416',
  );
  final owner = await db.select(db.users).getSingle();
  final auth = getIt<StaffAuthService>();
  expect(await auth.switchActiveUser(userId: owner.id, pin: '7416'), isTrue);
  final session = auth.activeSession!;
  final m = session.merchantId;
  final b = session.branchId;
  final parties = getIt<PartyRepository>();
  final products = getIt<ProductRepository>();
  final unit = await products.createUnit('عبوة صناعية كبيرة', 'عبوة', merchantId: m, branchId: b);
  for (var i = 0; i < _count; i++) {
    await parties.saveCustomer(
      Customer(
        id: 'c$i',
        merchantId: m,
        branchId: b,
        name: 'عميل $i $_name',
        address: _address,
        phone: '0101234${i.toString().padLeft(4, "0")}',
        notes: _name,
        openingBalance: const Money(_price),
      ),
    );
    await parties.saveSupplier(
      Supplier(
        id: 's$i',
        merchantId: m,
        branchId: b,
        name: 'مورد $i $_name',
        address: _address,
        contactPerson: _name,
        notes: _name,
        openingBalance: const Money(_cost),
      ),
    );
    await products.saveProduct(
      Product(
        id: 'p$i',
        merchantId: m,
        branchId: b,
        name: 'صنف $i $_name',
        sku: 'LONG-STOCK-KEEPING-UNIT-WITHOUT-SPACES-00000$i',
        baseUnit: unit,
        purchaseCost: const Money(_cost),
        defaultSellingPrice: const Money(_price),
      ),
      branchId: b,
      initialStock: const Quantity(100),
    );
  }
  final now = DateTime.now();
  for (var n = 0; n < 10; n++) {
    final lines = n == 0 ? 16 : 1;
    final cost = Money(_cost * lines);
    final price = Money(_price * lines);
    await getIt<PurchaseRepository>().receivePurchase(
      purchase: PurchaseInvoice(
        id: 'buy$n',
        merchantId: m,
        branchId: b,
        invoiceNumber: 'PUR-2026-00000000123$n',
        supplierInvoiceNumber: 'SUPPLIER-INVOICE-REFERENCE-00000000123$n',
        supplierId: 's0',
        supplierName: 'مورد 0 $_name',
        subtotal: cost,
        totalAmount: cost,
        remainingAmount: cost,
        paymentStatus: PurchasePaymentStatus.unpaid,
        paymentTerms: PurchasePaymentTerms.net30,
        createdAt: now,
        updatedAt: now,
        notes: _address,
      ),
      items: [
        for (var i = 0; i < lines; i++)
          PurchaseItem(
            id: 'pi-$n-$i',
            purchaseId: 'buy$n',
            productId: 'p$i',
            productName: 'صنف $i $_name',
            unitId: unit.id,
            unitName: unit.name,
            quantity: const Quantity(1),
            unitCost: const Money(_cost),
            totalCost: const Money(_cost),
            createdAt: now,
          ),
      ],
      payments: [],
    );
    await getIt<SaleRepository>().checkoutSale(
      sale: SaleInvoice(
        id: 'sell$n',
        merchantId: m,
        branchId: b,
        invoiceNumber: 'INV-2026-00000000123$n',
        customerId: 'c0',
        customerName: 'عميل 0 $_name',
        subtotal: price,
        discountAmount: const Money(0),
        taxAmount: const Money(0),
        totalAmount: price,
        remainingAmount: price,
        paidAmount: const Money(0),
        paymentStatus: PaymentStatus.unpaid,
        createdAt: now,
        updatedAt: now,
        notes: _address,
      ),
      items: [
        for (var i = 0; i < lines; i++)
          SaleItem(
            id: 'si-$n-$i',
            saleId: 'sell$n',
            productId: 'p$i',
            productName: 'صنف $i $_name',
            unitId: unit.id,
            unitName: unit.name,
            quantity: const Quantity(1),
            unitPrice: const Money(_price),
            totalPrice: const Money(_price),
            createdAt: now,
          ),
      ],
      payments: [],
    );
  }
  return CommercialScope.forTesting(db, m, b, session.userId);
}

Future<void> _exerciseCompactScreen(WidgetTester tester, String path, String lang) async {
  Future<void> openDialog(String text, Type type) async {
    final button = find.text(text).first;
    await Scrollable.ensureVisible(tester.element(button), alignment: 0.5);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pumpAndSettle();
    final dialog = find.byType(type);
    expect(dialog, findsOneWidget, reason: path);
    Navigator.of(tester.element(dialog)).pop();
    await tester.pumpAndSettle();
  }

  if (path == '/receipts/new' || path == '/disbursements/new') {
    final customer = path == '/receipts/new';
    final field = customer
        ? find.byType(DropdownButtonFormField<Customer>)
        : find.byType(DropdownButtonFormField<Supplier>);
    await tester.tap(field);
    await tester.pumpAndSettle();
    final option = find.textContaining(_name).hitTestable();
    expect(option, findsWidgets, reason: path);
    await tester.tap(option.first);
    await tester.pumpAndSettle();
    expect(
      find.textContaining(
        customer
            ? (lang == 'ar' ? 'رصيد الحساب الحالي' : 'Current Account Balance')
            : (lang == 'ar' ? 'رصيد المستحقات' : 'Payable Balance'),
      ),
      findsWidgets,
    );
  }
  if (path.startsWith('/exchanges/new')) {
    final add = find.text(lang == 'ar' ? 'إضافة صنف بديل من الكتالوج' : 'Add Replacement Item from Catalog');
    await Scrollable.ensureVisible(tester.element(add), alignment: 0.5);
    await tester.pumpAndSettle();
    await tester.tap(add);
    await tester.pumpAndSettle();
    final product = find.descendant(of: find.byType(BottomSheet), matching: find.textContaining(_name));
    expect(product, findsWidgets);
    await Scrollable.ensureVisible(tester.element(product.first));
    await tester.pumpAndSettle();
    await tester.tap(product.first);
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.textContaining(lang == 'ar' ? 'سعر البيع:' : 'Sale Price:'), findsWidgets);
  }
  if (path == '/sales/sell0') {
    await openDialog(lang == 'ar' ? 'تخفيض سعر الوحدة' : 'Reduce Unit Price', InvoicePriceCorrectionDialog);
  }
  if (path.contains('/details/')) {
    final customer = path.contains('customer');
    await openDialog(
      customer
          ? (lang == 'ar' ? 'سجل تحصيل / قبض من العميل' : 'Record Customer Receipt')
          : (lang == 'ar' ? 'سجل سداد / دفع للمورد' : 'Record Supplier Payment'),
      AlertDialog,
    );
    await openDialog(lang == 'ar' ? 'إعداد أقساط فاتورة' : 'Set Up Invoice Installments', AlertDialog);
  }
  for (final state in tester.stateList<ScrollableState>(find.byType(Scrollable)).toList()) {
    if (!state.mounted || state.widget.axisDirection != AxisDirection.down) {
      continue;
    }
    final position = state.position;
    if (position.maxScrollExtent > 0 && position.maxScrollExtent.isFinite) {
      position.jumpTo(position.maxScrollExtent);
      await tester.pumpAndSettle();
      if (state.mounted) {
        position.jumpTo(0);
      }
      await tester.pumpAndSettle();
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadLayoutFonts);
  for (final lang in ['ar', 'en']) {
    testWidgets('populated screens with oversized names and amounts ($lang)', (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final scope = await _populate(db, lang);

      for (final path in [
        '/sales/sell0',
        '/purchases/buy0',
        '/parties/details/customer/c0',
        '/parties/details/supplier/s0',
        '/products/p0/edit',
        '/parties/customers/c0/edit',
        '/parties/suppliers/s0/edit',
        '/returns/new?saleId=sell0',
        '/returns/new?purchaseId=buy0',
        '/exchanges/new?saleId=sell0',
        '/sales',
        '/purchases',
        '/products',
        '/parties',
        '/receipts/new',
        '/disbursements/new',
        '/pos',
        '/reports',
        '/inventory',
        '/inventory/warehouses',
        '/purchases/new',
        '/owner/branches',
        '/subscription-restricted',
        'digest',
        'review',
      ]) {
        final router = createAppRouter(initialLocation: path.startsWith('/') ? path : '/owner');
        for (final (size, scale) in [
          (const Size(320, 568), 1.3),
          (const Size(360, 640), 1.6),
          (const Size(640, 320), 1.0),
          (const Size(1024, 720), 1.0),
        ]) {
          var current = '$path ${size.width}';
          tester.view.physicalSize = size;
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          await tester.pumpWidget(switch (path) {
            'digest' => MaterialApp(
              theme: AppTheme.lightTheme,
              debugShowCheckedModeBanner: false,
              locale: Locale(lang),
              supportedLocales: const [Locale('ar'), Locale('en')],
              localizationsDelegates: GlobalMaterialLocalizations.delegates,
              home: DailyDigestScreen(scope: scope),
            ),
            'review' => MaterialApp(
              theme: AppTheme.lightTheme,
              debugShowCheckedModeBanner: false,
              locale: Locale(lang),
              supportedLocales: const [Locale('ar'), Locale('en')],
              localizationsDelegates: GlobalMaterialLocalizations.delegates,
              home: OperationReviewScreen(scope: scope),
            ),
            _ => MiniBusinessOSApp(router: router),
          });
          await tester.pumpAndSettle(
            const Duration(milliseconds: 100),
            EnginePhase.sendSemanticsUpdate,
            const Duration(seconds: 6),
          );
          expect(find.byType(Scaffold), findsWidgets, reason: current);
          expect(tester.takeException(), isNull, reason: current);
          if (path.startsWith('/')) {
            expect(router.routeInformationProvider.value.uri.path, Uri.parse(path).path, reason: current);
          }
          if (size.width <= 360 &&
              const ['/inventory', '/purchases', '/receipts/new', '/disbursements/new'].contains(path)) {
            final title = tester.widget<AppBar>(find.byType(AppBar).first).title!;
            final text = find.descendant(of: find.byWidget(title), matching: find.byType(RichText));
            expect(tester.renderObject<RenderParagraph>(text).didExceedMaxLines, isFalse, reason: current);
          }
          if (size.width == 320 && (path == '/sales' || path == '/purchases')) {
            // The first invoice has 16 lines, each of the other nine has one.
            final amount = Money((path == '/sales' ? _price : _cost) * 25)
                .formatEnglish(includeCurrency: false);
            final total = find.textContaining(amount);
            expect(total, findsWidgets, reason: current);
            for (final paragraph in tester.renderObjectList<RenderParagraph>(total)) {
              expect(paragraph.didExceedMaxLines, isFalse, reason: current);
            }
          }
          if (path.endsWith('/edit')) {
            expect(
              tester
                  .widgetList<EditableText>(find.byType(EditableText))
                  .any((field) => field.controller.text.contains(_name)),
              isTrue,
              reason: current,
            );
          }
          if (path.contains('/details/') || path.endsWith('sell0') || path.endsWith('buy0')) {
            expect(find.textContaining(_name), findsWidgets, reason: current);
          }
          if (size.width == 320) {
            await _exerciseCompactScreen(tester, path, lang);
            expect(tester.takeException(), isNull, reason: current);
          }
          if (path == '/reports' ||
              path == '/parties' ||
              path == '/inventory' ||
              path == '/inventory/warehouses') {
            final bar = find.byType(TabBar);
            final tabs =
                tester.widget<TabBar>(bar).controller ?? DefaultTabController.of(tester.element(bar));
            for (var i = 1; i <= tabs.length; i++) {
              current = '$path tab ${i % tabs.length} ${size.width}';
              tabs.animateTo(i % tabs.length);
              await tester.pumpAndSettle();
              expect(tester.takeException(), isNull, reason: current);
              if (path == '/inventory' && size.width == 320) {
                expect(find.textContaining(_name), findsWidgets, reason: current);
              }
            }
          }
        }
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        router.dispose();
      }
    });
  }
}
