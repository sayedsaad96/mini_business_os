import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/di/injection.dart';
import 'package:mini_business_os/core/documents/business_document_service.dart';
import 'package:mini_business_os/core/money/money.dart';
import 'package:mini_business_os/core/quantity/quantity.dart';
import 'package:mini_business_os/features/activation/domain/models/business_preset.dart';
import 'package:mini_business_os/features/activation/domain/repositories/activation_repository.dart';
import 'package:mini_business_os/features/auth/domain/services/staff_auth_service.dart';
import 'package:mini_business_os/features/parties/domain/models/customer.dart';
import 'package:mini_business_os/features/parties/domain/models/money_account.dart';
import 'package:mini_business_os/features/parties/domain/models/party_transaction.dart';
import 'package:mini_business_os/features/parties/domain/models/payment_cheque.dart';
import 'package:mini_business_os/features/parties/domain/repositories/party_repository.dart';
import 'package:mini_business_os/features/products/domain/models/product.dart';
import 'package:mini_business_os/features/products/domain/repositories/product_repository.dart';
import 'package:mini_business_os/features/purchases/domain/models/purchase_invoice.dart';
import 'package:mini_business_os/features/purchases/domain/models/purchase_item.dart';
import 'package:mini_business_os/features/returns/domain/models/return_enums.dart';
import 'package:mini_business_os/features/returns/domain/models/return_item_record.dart';
import 'package:mini_business_os/features/returns/domain/models/return_record.dart';
import 'package:mini_business_os/features/sales/domain/models/sale_invoice.dart';
import 'package:mini_business_os/features/sales/domain/models/sale_item.dart';
import 'package:mini_business_os/features/sales/domain/models/sale_payment.dart';
import 'package:mini_business_os/features/sales/domain/repositories/sale_repository.dart';
import 'package:mini_business_os/features/sales/domain/services/barcode_scanner_service.dart';
import 'package:mini_business_os/features/sales/presentation/cubit/pos_cubit.dart';
import 'package:mini_business_os/features/sales/presentation/cubit/pos_state.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../support/staff_pin_fixture.dart';

void main() {
  late AppDatabase db;
  late Merchant merchant;
  late Branch branch;
  late String ownerId;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await setupTestInjection(testDb: db);
    await getIt<ActivationRepository>().activateDevice(
      activationCode: 'ACT-GARMENT-2026',
      deviceName: 'POS Commercial Register',
      ownerPin: '7416',
      customPreset: BusinessPreset.garmentSupplies,
    );
    merchant = (await getIt<ActivationRepository>().getActiveMerchant())!;
    branch = (await getIt<ActivationRepository>().getActiveBranch())!;
    ownerId = (await db.select(db.users).get())
        .singleWhere((row) => row.role == 'owner')
        .id;
    expect(
      await getIt<StaffAuthService>().switchActiveUser(
        userId: ownerId,
        pin: '7416',
      ),
      isTrue,
    );
  });

  tearDown(() async => db.close());

  Future<({Product product, Customer customer, MoneyAccount bank, MoneyAccount cash})>
      seedCommercialData() async {
    final productRepo = getIt<ProductRepository>();
    final partyRepo = getIt<PartyRepository>();
    await productRepo.seedDefaultsIfEmpty(
      BusinessPreset.garmentSupplies,
      merchantId: merchant.id,
      branchId: branch.id,
    );
    await partyRepo.seedDefaultPartiesIfEmpty(merchant.id, branch.id);
    final unit = (await productRepo.getUnits(
      merchantId: merchant.id,
      branchId: branch.id,
    )).first;
    final product = Product(
      id: 'prod-silk',
      merchantId: merchant.id,
      branchId: branch.id,
      name: 'حرير طبيعي',
      barcode: '6221000001234',
      baseUnit: unit,
      defaultSellingPrice: const Money(20000),
      purchaseCost: const Money(12000),
    );
    await productRepo.saveProduct(
      product,
      branchId: branch.id,
      initialStock: Quantity.integer(50),
      initialCost: const Money(12000),
    );
    final customer = Customer(
      id: 'cust-vip',
      merchantId: merchant.id,
      branchId: branch.id,
      name: 'عميل جملة',
      phone: '01012345678',
      address: 'وسط البلد - القاهرة',
    );
    await partyRepo.saveCustomer(customer, branchId: branch.id);
    final bank = MoneyAccount(
      id: 'acc-bank-cib',
      merchantId: merchant.id,
      branchId: branch.id,
      name: 'حساب البنك الأهلي',
      type: MoneyAccountType.bank,
      currentBalance: Money.zero(),
    );
    await partyRepo.saveMoneyAccount(bank);
    final accounts = await partyRepo.getMoneyAccounts(
      merchantId: merchant.id,
      branchId: branch.id,
    );
    final cash = accounts.firstWhere((a) => a.type == MoneyAccountType.cash);
    return (product: product, customer: customer, bank: bank, cash: cash);
  }

  test('last customer unit price is hinted without silent override and applied explicitly', () async {
    final data = await seedCommercialData();
    final saleRepo = getIt<SaleRepository>();

    // First posted sale at custom price 175.00 EGP.
    final pos1 = getIt<PosCubit>();
    await pos1.init(merchantId: merchant.id, branchId: branch.id);
    pos1.selectCustomer(data.customer);
    pos1.addToCart(data.product, customPrice: const Money(17500));
    await pos1.checkoutCash(tenderedAmount: const Money(17500));
    expect(pos1.state.status, PosStatus.checkoutSuccess);
    await pos1.close();

    final last = await saleRepo.getLastCustomerUnitPrice(
      merchantId: merchant.id,
      branchId: branch.id,
      customerId: data.customer.id,
      productId: data.product.id,
      unitId: data.product.baseUnit.id,
    );
    expect(last, isNotNull);
    expect(last!.unitPrice, const Money(17500));

    // New sale for same customer must keep catalog price (200.00) until explicit apply.
    final pos2 = getIt<PosCubit>();
    await pos2.init(merchantId: merchant.id, branchId: branch.id);
    pos2.selectCustomer(data.customer);
    pos2.addToCart(data.product);
    await Future<void>.delayed(const Duration(milliseconds: 50));

    final key = '${data.product.id}:${data.product.baseUnit.id}';
    expect(pos2.state.lastCustomerPrices[key]?.unitPrice, const Money(17500));
    expect(pos2.state.cart.items.single.unitPrice, const Money(20000));

    await pos2.applyLastCustomerPrice(pos2.state.cart.items.single.id);
    expect(pos2.state.cart.items.single.unitPrice, const Money(17500));
    await pos2.close();
  });

  test('camera barcode permission denied falls back gracefully while manual scan works', () async {
    final data = await seedCommercialData();
    final deniedPos = PosCubit(
      saleRepository: getIt<SaleRepository>(),
      productRepository: getIt<ProductRepository>(),
      partyRepository: getIt<PartyRepository>(),
      activationRepository: getIt<ActivationRepository>(),
      staffAuth: getIt<StaffAuthService>(),
      barcodeScanner: const UnavailableCameraBarcodeScanner(
        permissionDenied: true,
      ),
    );
    await deniedPos.init(merchantId: merchant.id, branchId: branch.id);

    final scanResult = await deniedPos.scanCameraBarcode();
    expect(scanResult.status, BarcodeScanStatus.permissionDenied);
    expect(deniedPos.state.cart.isEmpty, isTrue);

    final found = await deniedPos.scanBarcode(data.product.barcode!);
    expect(found, isTrue);
    expect(deniedPos.state.cart.items.single.product.id, data.product.id);
    await deniedPos.close();
  });

  test('checkoutSale rejects PaymentMethod.cheque directly and pending cheque does not inflate cash or bank', () async {
    final data = await seedCommercialData();
    final saleRepo = getIt<SaleRepository>();
    final partyRepo = getIt<PartyRepository>();
    final now = DateTime.now();

    // Direct cheque payment in checkoutSale must throw.
    await expectLater(
      saleRepo.checkoutSale(
        sale: SaleInvoice(
          id: 'sale-bad-cheque',
          merchantId: merchant.id,
          branchId: branch.id,
          invoiceNumber: '',
          customerId: data.customer.id,
          subtotal: const Money(20000),
          discountAmount: Money.zero(),
          taxAmount: Money.zero(),
          totalAmount: const Money(20000),
          paidAmount: const Money(20000),
          remainingAmount: Money.zero(),
          paymentStatus: PaymentStatus.paid,
          status: SaleStatus.completed,
          createdAt: now,
          updatedAt: now,
        ),
        items: [
          SaleItem(
            id: 'si-bad-cheque',
            saleId: 'sale-bad-cheque',
            productId: data.product.id,
            productName: data.product.name,
            unitId: data.product.baseUnit.id,
            unitName: data.product.baseUnit.name,
            quantity: Quantity.integer(1),
            unitPrice: const Money(20000),
            costPriceSnapshot: const Money(12000),
            discountAmount: Money.zero(),
            totalPrice: const Money(20000),
            createdAt: now,
          ),
        ],
        payments: [
          SalePayment(
            id: 'pay-bad-cheque',
            merchantId: merchant.id,
            branchId: branch.id,
            saleId: 'sale-bad-cheque',
            moneyAccountId: data.bank.id,
            amount: const Money(20000),
            paymentMethod: PaymentMethod.cheque,
            createdAt: now,
          ),
        ],
      ),
      throwsA(isA<ArgumentError>()),
    );

    // Split checkout with 50 cash + 150 pending cheque keeps bank balance at 0.
    final pos = getIt<PosCubit>();
    await pos.init(merchantId: merchant.id, branchId: branch.id);
    pos.selectCustomer(data.customer);
    pos.addToCart(data.product); // 200.00 EGP
    await pos.checkoutSplit(
      payments: [
        SalePayment(
          id: '',
          merchantId: merchant.id,
          branchId: branch.id,
          saleId: '',
          moneyAccountId: data.cash.id,
          amount: const Money(5000),
          paymentMethod: PaymentMethod.cash,
          createdAt: now,
        ),
      ],
      pendingCheque: PendingChequePayment(
        bankAccountId: data.bank.id,
        chequeNumber: 'CHQ-9988',
        amount: const Money(15000),
      ),
    );
    expect(pos.state.status, PosStatus.checkoutSuccess);
    final saleId = pos.state.lastCheckoutSaleId!;
    await pos.close();

    final postedSale = (await saleRepo.getSaleById(saleId))!;
    expect(postedSale.paidAmount, const Money(5000));
    expect(postedSale.remainingAmount, const Money(15000));

    final bankAfter = (await partyRepo.getMoneyAccountById(data.bank.id))!;
    final cashAfter = (await partyRepo.getMoneyAccountById(data.cash.id))!;
    expect(bankAfter.currentBalance, Money.zero());
    expect(cashAfter.currentBalance, const Money(5000));

    final cheques = await partyRepo.getCheques(
      merchantId: merchant.id,
      branchId: branch.id,
    );
    expect(cheques, hasLength(1));
    expect(cheques.single.chequeNumber, 'CHQ-9988');
    expect(cheques.single.amount, const Money(15000));
    expect(cheques.single.status, PaymentChequeStatus.pending);
  });

  test('BusinessDocumentService produces real A4/80mm PDFs, non-PII QR, ESC/POS, disconnected status, and read-only reprints', () async {
    final data = await seedCommercialData();
    final now = DateTime(2026, 12, 25, 10, 30);
    final service = const BusinessDocumentService();
    final font = pw.Font.helvetica();

    final sale = SaleInvoice(
      id: 'sale-doc-1',
      merchantId: merchant.id,
      branchId: branch.id,
      invoiceNumber: 'INV-0099',
      customerId: data.customer.id,
      customerName: data.customer.name,
      subtotal: const Money(20000),
      discountAmount: Money.zero(),
      taxAmount: const Money(2800),
      totalAmount: const Money(22800),
      paidAmount: const Money(22800),
      remainingAmount: Money.zero(),
      paymentStatus: PaymentStatus.paid,
      status: SaleStatus.completed,
      createdAt: now,
      updatedAt: now,
    );
    final items = [
      SaleItem(
        id: 'si-doc-1',
        saleId: sale.id,
        productId: data.product.id,
        productName: 'Silk Fabric',
        unitId: data.product.baseUnit.id,
        unitName: 'pc',
        quantity: Quantity.integer(1),
        unitPrice: const Money(20000),
        costPriceSnapshot: const Money(12000),
        discountAmount: Money.zero(),
        totalPrice: const Money(20000),
        createdAt: now,
      ),
    ];

    final saleSnap = service.saleSnapshot(
      sale: sale,
      items: items,
      payments: const [],
      businessName: 'Noor Trade',
      branchName: 'Nasr City',
      taxNumber: '123-456-789',
    );
    // QR reference must stay non-PII.
    expect(saleSnap.qrReference, contains('INV-0099'));
    expect(saleSnap.qrReference, contains('22800'));
    expect(saleSnap.qrReference, isNot(contains('01012345678')));
    expect(saleSnap.qrReference, isNot(contains('7416')));
    expect(saleSnap.qrReference, isNot(contains('وسط البلد')));

    final a4Ar = await service.buildPdf(
      saleSnap,
      format: DocumentPaperFormat.a4,
      language: DocumentLanguage.arabic,
      fontOverride: font,
    );
    final thermalEn = await service.buildPdf(
      saleSnap,
      format: DocumentPaperFormat.thermal80mm,
      language: DocumentLanguage.english,
      fontOverride: font,
    );
    expect(utf8.decode(a4Ar.take(5).toList()), '%PDF-');
    expect(utf8.decode(thermalEn.take(5).toList()), '%PDF-');

    final purchaseSnap = service.purchaseSnapshot(
      purchase: PurchaseInvoice(
        id: 'pur-doc-1',
        merchantId: merchant.id,
        branchId: branch.id,
        invoiceNumber: 'PUR-0042',
        supplierId: 'supp-1',
        supplierName: 'Main Supplier',
        subtotal: const Money(12000),
        totalAmount: const Money(12000),
        createdAt: now,
        updatedAt: now,
      ),
      items: [
        PurchaseItem(
          id: 'pi-doc-1',
          purchaseId: 'pur-doc-1',
          productId: data.product.id,
          productName: 'Silk Fabric',
          unitId: data.product.baseUnit.id,
          unitName: 'pc',
          quantity: Quantity.integer(1),
          unitCost: const Money(12000),
          totalCost: const Money(12000),
          createdAt: now,
        ),
      ],
    );
    expect(
      utf8.decode(
        (await service.buildPdf(purchaseSnap, fontOverride: font))
            .take(5)
            .toList(),
      ),
      '%PDF-',
    );

    final returnSnap = service.returnSnapshot(
      record: ReturnRecord(
        id: 'ret-doc-1',
        merchantId: merchant.id,
        branchId: branch.id,
        returnNumber: 'RET-0007',
        returnType: ReturnType.saleReturn,
        partyName: 'Wholesale Customer',
        subtotal: const Money(20000),
        taxAmount: const Money(2800),
        totalAmount: const Money(22800),
        refundMethod: RefundMethod.cash,
        createdAt: now,
        items: [
          ReturnItemRecord(
            id: 'ri-doc-1',
            returnId: 'ret-doc-1',
            productId: data.product.id,
            productName: 'Silk Fabric',
            unitName: 'pc',
            quantity: Quantity.integer(1),
            unitCost: const Money(12000),
            unitPrice: const Money(20000),
            totalAmount: const Money(20000),
            taxAmount: const Money(2800),
          ),
        ],
      ),
    );
    expect(
      utf8.decode(
        (await service.buildPdf(returnSnap, fontOverride: font))
            .take(5)
            .toList(),
      ),
      '%PDF-',
    );

    final stmtPdf = await service.buildPartyStatementPdf(
      branchId: branch.id,
      businessName: 'Noor Trade',
      partyName: 'Wholesale Customer',
      partyId: data.customer.id,
      currentBalance: const Money(15000),
      transactions: [
        PartyTransaction(
          id: 'pt-1',
          merchantId: merchant.id,
          branchId: branch.id,
          partyType: PartyType.customer,
          partyId: data.customer.id,
          transactionType: PartyTransactionType.invoice,
          amount: const Money(15000),
          direction: TransactionDirection.debit,
          createdAt: now,
        ),
      ],
      fontOverride: font,
    );
    expect(utf8.decode(stmtPdf.take(5).toList()), '%PDF-');

    // Deterministic ESC/POS bytes + disconnected printer honesty.
    final esc1 = const EscPosReceiptBuilder().build(saleSnap);
    final esc2 = const EscPosReceiptBuilder().build(saleSnap);
    expect(esc1, equals(esc2));
    expect(esc1, isNotEmpty);

    final salesBefore = (await db.select(db.sales).get()).length;
    final itemsBefore = (await db.select(db.saleItems).get()).length;
    final paysBefore = (await db.select(db.payments).get()).length;
    final auditsBefore = (await db.select(db.auditLogs).get()).length;

    const printer = OfflineThermalPrinterService(connected: false);
    final outcome = await printer.printReceipt(esc1);
    expect(outcome.status, PrinterOutcomeStatus.printerDisconnected);

    // Reprinting must never mutate database rows.
    expect((await db.select(db.sales).get()).length, salesBefore);
    expect((await db.select(db.saleItems).get()).length, itemsBefore);
    expect((await db.select(db.payments).get()).length, paysBefore);
    expect((await db.select(db.auditLogs).get()).length, auditsBefore);
  });
}
