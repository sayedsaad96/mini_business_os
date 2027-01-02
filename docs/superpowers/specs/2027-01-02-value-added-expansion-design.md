# Mini Business OS — تصميم توسيع المزايا ذات القيمة المضافة (12 ميزة عبر 4 موجات)

**التاريخ:** 2027-01-02
**الحالة:** معتمد للتخطيط (Approved Design Baseline)
**المرجع الإلزامي:** [18_BUSINESS_INTEGRITY_CONTRACT.md](../../18_BUSINESS_INTEGRITY_CONTRACT.md) و[17_COMPETITIVE_POSITIONING_AND_SIMPLICITY.md](../../17_COMPETITIVE_POSITIONING_AND_SIMPLICITY.md)
**الخطط المرتبطة:**
- [خارطة الطريق الرئيسية للموجات الأربع](../plans/2027-01-02-value-added-master-roadmap-ar.md)
- [خطة تنفيذ الموجة 1 التفصيلية (TDD)](../plans/2027-01-02-wave-1-smart-pos-and-sales.md)

---

## 1. الهدف والغرض (Intent & Why)

إضافة 12 ميزة عالية الأثر لنظام **Mini Business OS** تزيد قيمة التطبيق الفعلية لدى التجار والورش والمصانع وأصحاب المحلات، مع الالتزام الصارم بهوية المنتج:

> **بسيط افتراضياً، بلغة التاجر، يخدم المالك أولاً، وقوي محاسبياً تحت السطح.**

كل ميزة في هذا التصميم تخدم واحدة أو أكثر من النتائج التجارية المباشرة: تسريع الكاشير، استعادة مبيعات كانت ستضيع، حماية هامش الربح وتكلفة التعويض، تقليل احتكاك الإدخال، حماية السيولة والرقابة على التلاعب، وتقليل مخاطر فقدان البيانات.

---

## 2. الأهداف وما خارج النطاق والممنوعات

### الأهداف (Goals)
- تنفيذ جميع المزايا الـ 12 عبر **4 موجات مستقلة** قابلة للاختبار والدمج والتعطيل دون التأثير على أي ميزة قائمة.
- **عدم التراجع الصفري (Zero Regression):** الحفاظ على دقة وسرعة مسارات البيع (`POS`)، الشراء، المخزون، القيود، المزامنة، والنسخ الاحتياطي.
- إعادة استخدام البنى الموجودة بالفعل في المشروع بدل بناء أنظمة موازية.
- عزل كل ميزة جديدة خلف بوابة التفعيل والصلاحيات (`ValueFeature` / `CommercialScope` / `AppCapability` / `MerchantSettings` / `OperatorControlService`).

### خارج النطاق (Non-Goals)
- لا يوجد تكامل مباشر مع البنوك أو InstaPay أو المحافظ الإلكترونية أو بوابات الدفع.
- لا يوجد تكامل مباشر مع منظومة الفاتورة/الإيصال الإلكتروني (ETA).
- لا يوجد اشتراك أو تكامل رسمي مع WhatsApp Cloud Business API.
- لا يتحول وضع المالك (`Owner Control`) إلى كاتب تشغيلي ثانٍ للفرع؛ يظل للقراءة والقرار فقط.
- لا يتحول `PartyTransactions` إلى نظام قيد مزدوج (GL) كامل.

### الممنوعات المعمارية (Anti-Goals)
- يُمنع تكرار الخدمات الموجودة فعلياً: `MissedDemandService`، `OperationReviewService`، `ReceiptPrinterService`، `BusinessDocumentService`، `PosState.lastCustomerPrices`، `ApprovalActionType.belowMinPrice`، وحقول `batchCode`/`expiryDate` في `WorkOrderRepository.completeWorkOrder`.
- يُمنع استخدام `double` في أي حساب أو تخزين مالي أو كمي؛ الحسابات تمر حصراً عبر `Money` و`Quantity`.
- يُمنع الكتابة المباشرة في جداول القيود (`sales`, `purchases`, `stock_levels`, `party_transactions`, `money_account_movements`) دون المرور بـ `PostingGateway` و`SyncOutbox` و`AuditLogs`.
- يُمنع استخدام `git worktree` منفصل؛ العمل يتم عبر فرع Git عادي يُنشأ من `master` نظيف داخل نفس المستودع.
- يُمنع كسر `_validateHistoricalSchema` أو `_validateHistoricalColumns` أو `BackupSerializer`/`BackupDeserializer`.

---

## 3. القيود العالمية الثابتة (Global Constraints)

- **البيئة:** Flutter / Dart (`sdk: ^3.13.0` في `pubspec.yaml`).
- **قاعدة البيانات الحالية:** Drift / SQLite عند **`schemaVersion = 39`** (`lib/core/database/app_database.dart`).
  - الموجات 1 و2 و3 تبقي `schemaVersion = 39` (صفر تعديل على الجداول المالية الأساسية).
  - الموجة 4 تجمع كل الإضافات الهيكلية في **ترحيل واحد تراكمي `schemaVersion = 40`**.
- **قاعدة الخادم الحالية:** آخر ترحيل Supabase في المشروع هو **`supabase/migrations/0021_vertical_tools.sql`**. أول ترحيل جديد سيكون `0022` (للموجة 3: النسخ السحابي وتحديث قائمة `private.value_features` إن لزم).
- **الدقة المالية والكمية:** المبالغ بوحدات صغرى صحيحة (`Money`) وتكلفة المخزون بدقة محاسبية (`1/10000`) والكميات بمقياس ثابت (`Quantity.rawValue / scale`).
- **العزل والنطاق:** كل سجل تجاري جديد مقيد بـ `(merchant_id, branch_id)` داخل `CommercialRecords` (`lib/core/database/tables/commercial_records_table.dart`)، وهو مشمول تلقائياً في `BackupSerializer` (`lib/features/backup/data/services/backup_serializer.dart`) و`BackupDeserializer` (`lib/features/backup/data/services/backup_deserializer.dart`).
- **الترخيص والصلاحيات:** لا يكفي إخفاء الزر في الواجهة؛ كل عملية تتحقق من `CommercialScope` + `AppCapability` + `OperatorControlService` قبل التنفيذ.
- **اللغة والإتاحة:** دعم كامل للعربية (RTL) والإنجليزية (LTR) عبر `context.tr(...)` و`l10n(...)` على Windows Desktop وAndroid Mobile (بعرض يبدأ من 320 نقطة).
- **سياسة Git:** التحقق من نظافة `master` وإيداع التعديلات المعلقة الحالية (ميزة الدليل/الكتالوج) على `master` بعد موافقة المستخدم، ثم إنشاء فرع عادي مثل `feature/value-added-wave-1` من `master` دون `git worktree`.

---

## 4. البدائل المعمارية والقرار المعتمد (Approaches)

### الخيار أ — الهجين المعزول (معتمد)
- بناء الموجات **1–3** فوق جدول `commercial_records` القائم مع إعادة استخدام `PostingGateway` لأي أثر مالي فعلي (العربون كسند قبض دائن، والمصروفات المتكررة والسلف عبر مسار `createExpense`/الصرف المعتمد).
- تجميع كل التعديلات الهيكلية الاختيارية للموجة **4** في ترحيل واحد نظيف `schemaVersion = 40` مع تحديث واحد متكامل لـ `_validateHistoricalSchema` و`_validateHistoricalColumns` و`BackupSerializer`/`BackupDeserializer` واختبارات ترقية v39 → v40.
- **المزايا:** أقل مخاطرة على البيانات الحية، صفر ترحيلات متكررة، نسخ احتياطي واستعادة تلقائي للموجات 1–3، سهولة تعطيل كل ميزة منفردة، وتوافق تام مع نهج المشروع الحالي.
- **المقايضة:** تخزين بيانات مساعدة بصيغة JSON مُصنّفة (`kind`) داخل `commercial_records` بدلاً من أعمدة SQL مفهرسة لكل حقل، وهو مقبول ومناسب لحجم البيانات الاستشارية والتجارية المحلية للفرع.

### الخيار ب — جداول Drift مستقلة لكل ميزة (مرفوض)
- إنشاء 15+ جدولاً جديداً عبر ترحيلات متتابعة من `v40` إلى `v45`.
- **سبب الرفض:** يضاعف نقاط الفشل في المخطط التاريخي (`_validateHistoricalSchema`) والنسخ الاحتياطي والمزامنة ويزيد زمن التنفيذ دون فائدة عملية للمزايا التجارية والاستشارية.

---

## 5. القرارات التقنية المعتمدة

| المحور | القرار المعتمد | السبب |
|---|---|---|
| **قناة واتساب (1.4 و2.3)** | رابط `https://wa.me/...` مجهّز برسالة AR/EN ومشاركة عبر `share_plus` المثبّتة حالياً (مع احترام `contact_consent == true`). لا يتطلب إضافة حزمة جديدة أو حساب Meta Business. | مجاني 100%، يعمل فوراً، ويحترم سياسة المشروع الحالية. |
| **طابعة البلوتوث (2.1)** | إنشاء `BluetoothReceiptPrinterService` + `CompositeReceiptPrinterService` خلف الواجهة الموجودة `ReceiptPrinterService`، مع توسيع `ThermalPrinterSettings` لاختيار نوع النقل (`tcp` / `bluetooth`) وعرض الورق (`58mm` / `80mm`). يبقى `TcpReceiptPrinterService` دون تغيير. | عزل تام على Android مع Fallback آمن على Windows. |
| **مسح فاتورة المورد والاستيراد (4.1)** | استيراد `CSV/Excel` يعمل **100% أوفلاين** مع معاينة وتحقق قبل الحفظ + مسح صورة فاتورة المورد عبر بوابة `Supabase Gateway` (Gemini Vision) عند توفر الإنترنت. **الناتج مسودة قابلة للتعديل فقط ولا يُرحَّل تلقائياً.** | يجمع بين الدقة العالية للفواتير العربية والعمل أوفلاين للاستيراد المجمع. |
| **النسخ السحابي التلقائي (3.4)** | تشفير محلي صفر-معرفة (Zero-Knowledge) يعيد استخدام `BackupSerializer` و`BackupFileCodec` قبل رفع الملف المشفر إلى Supabase Storage المعزول بـ RLS للتاجر والفرع (ترحيل `0022`). | الخادم لا يرى بيانات التاجر مطلقاً، ويعيد استخدام التشفير المختبر حالياً. |
| **العربون (2.4)** | لا يُخترع قيد جديد للعربون؛ يُسجل كـ **سند قبض (Advance Receipt)** عبر `PostingGateway` الموجود (رصيد دائن للعميل يُخصم عند تحويل عرض السعر إلى فاتورة بيع). | يحفظ سلامة أرصدة العملاء والدرج ويلتزم بعقد السلامة v4.3. |
| **إدخال الملاحظات والموافقات في POS** | إعادة استخدام `Products.minSellingPrice` و`ApprovalActionType.belowMinPrice` مع `PosState.lastCustomerPrices`. | صفر تكرار، وخضوع مباشر لسياسات وحدود الصلاحيات الحالية. |

---

## 6. خريطة إعادة استخدام الكود الحالي (Codebase Reuse Map)

| الميزة | الموجة | البنية الحالية التي نمددها / نعيد استخدامها | التخزين |
|---|:---:|---|---|
| **1.1 تعليق السلة (Park/Hold Cart)** | 1 | `PosCubit`، `PosState`، `Cart`، `PosToolbar` | `commercial_records` (`parked_carts`) |
| **1.2 شرائح الأسعار وذاكرة سعر العميل وحماية الحد الأدنى** | 1 | `PosState.lastCustomerPrices`، `SaleRepository.getLastCustomerUnitPrice`، `Products.minSellingPrice`، `ApprovalActionType.belowMinPrice`، `party_detail_screen.dart` | `commercial_records` (`price_tiers`, `customer_price_tiers`) |
| **1.3 مقارنة أسعار الموردين تلقائياً** | 1 | `purchase_items`، `supplier_quotes`، `PurchaseFormCubit`، `PurchasePlannerScreen` | قراءة فقط (صفر جداول) |
| **1.4 ربط المبيعات الضائعة بتوفر المخزون + واتساب** | 1 | `MissedDemandService` (`phone`, `contact_consent`, `markAvailable`)، `purchase_repository_impl.dart` (ربط ما بعد الحفظ)، `WorkOrderRepositoryImpl.completeWorkOrder`، `share_plus` | `commercial_records` (`missed_demands` موجود) |
| **2.1 طابعة البلوتوث 58mm/80mm (Android)** | 2 | `ReceiptPrinterService`، `ThermalPrinterSettings`، `TcpReceiptPrinterService` (بلا تعديل)، `RasterEscPosReceiptBuilder` | إعدادات الجهاز الآمنة (`FlutterSecureStorage`) |
| **2.2 طباعة ملصقات الباركود والأسعار** | 2 | `BusinessDocumentService`، حقول `barcode` في `Products`، `purchase_detail_screen.dart`، `work_order_detail` | `commercial_records` (`label_templates`) |
| **2.3 كتالوج واتساب المصوّر (Mini Catalog PDF)** | 2 | `BusinessDocumentService`، `share_plus`، `Products`، `StockLevels` | `commercial_records` (`catalog_presets`) |
| **2.4 عروض الأسعار والعربون** | 2 | `BusinessDocumentService`، `PostingGateway` (سند قبض دائن)، `PosCubit`، `WorkOrderRepository` | `commercial_records` (`sales_quotes`) + `PostingGateway` |
| **3.1 المصروفات المتكررة وسُلف وعمولات الموظفين** | 3 | `PostingGateway` (`createExpense` / صرف)، `Expenses`، `StaffRepository` | `commercial_records` (`recurring_expenses`, `staff_ledger_items`) |
| **3.2 رادار السيولة 7 / 30 يوماً** | 3 | `payment_cheques`، `payment_promises`، `payment_schedule_items`، `purchases`، `OwnerPulseView` | قراءة فقط (صفر جداول) |
| **3.3 كاشف الأنماط المريبة (التحايل تحت الحد)** | 3 | `OperationReviewService` (`reviewRuleKeys`: `returns, variance, discount, cancellation, below_cost, adjustment, outside_hours`)، `DecisionInbox` | `commercial_records` (`operation_reviews`, `review_rules` موجودة) |
| **3.4 النسخ السحابي المشفّر التلقائي** | 3 | `BackupSerializer`، `BackupFileCodec`، `BackupRepositoryImpl`، Supabase Storage RLS | ترحيل Supabase `0022` |
| **4.1 استيراد Excel/CSV + مسح فاتورة المورد** | 4 | `csv` (مثبّتة)، `file_selector` (مثبّتة)، `PurchaseFormCubit`، `Supabase Gateway` | مسودة مؤقتة / شاشة مراجعة |
| **4.2 الصلاحية والدفعات (FEFO)** | 4 | `MerchantSettings`، `WorkOrderRepository.completeWorkOrder` (`batchCode`, `expiryDate`)، `SlowStock` | ترحيل Drift موحّد `v40` |
| **4.3 مصفوفة المقاس واللون** | 4 | `Products` (`variant_group_id` اختياري) — تعمل تلقائياً في كل الشاشات القائمة | ترحيل Drift موحّد `v40` |
| **4.4 الرقم التسلسلي والضمان** | 4 | `BusinessDocumentService`، `returns`، `sales`، `purchases` | جدول `product_serials` في ترحيل `v40` |

---

## 7. ما يُترك للمنفّذ (Left to the Builder)

- تنسيق واجهات البطاقات والأوراق المنبثقة (`ModalBottomSheet` / `Dialog`) وفق `AppSemanticColors` و`AppRadius` و`AppIcons` الحالية في المشروع.
- صياغة نصوص رسائل واتساب المختصرة باللغتين مع الحفاظ على متغيرات الاسم والصنف والفرع وعدم كشف أي بيانات لم يُصرّح بها.
- تقسيم الحزم الاختيارية الخاصة بطباعة البلوتوث وقراءة ملفات Excel إلى ملفات منصة معزولة (`conditional import` أو واجهة مجردة) لضمان نجاح بناء Windows وAndroid معاً دون تعارض.
- إضافة اختبارات الحالات الحدية (Review Focus) في كل موجة قبل فتح طلب الدمج إلى `master`.
