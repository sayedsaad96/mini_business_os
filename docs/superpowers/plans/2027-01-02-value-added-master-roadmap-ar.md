# خارطة طريق تنفيذ المزايا الـ 12 ذات القيمة المضافة (4 موجات)

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement each wave's plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** تنفيذ جميع المزايا الـ 12 المقترحة لتطبيق **Mini Business OS** عبر 4 موجات مستقلة تحافظ على صفر تراجع (`Zero Regression`) في الوظائف القائمة وتلتزم بعقد سلامة البيانات v4.3.

**Architecture:** اعتماد الخيار الهجين المعزول: الموجات 1–3 فوق `commercial_records` و`PostingGateway` والخدمات القائمة (إبقاء `schemaVersion = 39` في الموجات 1–3)، وتجميع تعديلات المخطط الاختيارية للموجة 4 في ترحيل Drift تراكمي واحد `schemaVersion = 40`.

**Tech Stack:** Flutter / Dart (`sdk: ^3.13.0`), Drift / SQLite (`schemaVersion = 39`), `flutter_bloc`, `get_it`, `pdf`, `share_plus`, `csv`, `file_selector`, `flutter_secure_storage`, Supabase / PostgreSQL / Deno Gateway (`0021_vertical_tools.sql` ← `0022`).

**Spec:** [docs/superpowers/specs/2027-01-02-value-added-expansion-design.md](../specs/2027-01-02-value-added-expansion-design.md)

## Global Constraints

- **Git Branching (بدون Worktree):** لا يُنشأ `git worktree` منفصل إطلاقاً. كل موجة تبدأ من `master` نظيف ومُتحقق منه عبر فرع Git عادي (`git checkout -b feature/value-added-wave-N`).
- **قاعدة البيانات الحالية:** `schemaVersion = 39` في `lib/core/database/app_database.dart`. لا يتغير في الموجات 1–3، ويرتقي مرة واحدة فقط إلى `40` في الموجة 4.
- **الترحيل الخادمي:** آخر ملف حالي `supabase/migrations/0021_vertical_tools.sql`. أول ترحيل جديد هو `0022` في الموجة 3.
- **الدقة:** `Money` بوحدات صغرى صحيحة و`Quantity` بدقة ثابتة (`rawValue / scale`)؛ يُمنع `double` في الحسابات أو التخزين.
- **السلامة المالية:** كل أثر مالي أو مخزني فعلي يمر عبر `PostingGateway` و`SyncOutbox` و`AuditLogs`. وضع المالك يظل للقراءة والقرار فقط.
- **الصلاحيات والمفاتيح:** التحقق يتم في الطبقة التشغيلية عبر `CommercialScope` و`AppCapability` و`OperatorControlService` وليس بإخفاء الواجهة فقط.
- **التجربة:** عربي (RTL) وإنجليزي (LTR) متكاملان على Windows وAndroid (عرض 320dp فأكثر).

## Review Focus

- **تعديلات `master` المعلقة:** لا يبدأ أي فرع موجة قبل فحص وإيداع التعديلات المعلقة الحالية (ميزة الدليل/الكتالوج) على `master` بموافقة المستخدم؛ هذا يحمي التاريخ من اختلاط المهام.
- **تضارب وحدات القياس في الأسعار والمقارنات:** مقارنة أو تطبيق سعر الكرتونة مقابل القطعة عبر `baseUnitMultiplier` و`Quantity` فقط دون فقدان كسور.
- **الموافقات والحماية:** عدم السماح بتجاوز `Products.minSellingPrice` أو `contact_consent` أو إظهار أدوات غير مرخصة لموظف لا يملك `AppCapability`.
- **عدم التراجع عند الاستعادة:** شمول جميع مفاتيح `commercial_records` الجديدة وترحيل `v40` في `BackupSerializer` و`BackupDeserializer` مع اختبار دورة كاملة (Backup → Restore).
- **فصل الأخطاء الاستشارية عن الترحيل المالي:** فشل أي خطاف مساعد (تنبيه توفر، اقتراح سعر، رفع نسخة سحابية) لا يُفشل ولا يتراجع عن معاملة بيع أو شراء أو إقفال أمر تشغيل.

---

## المرحلة 0 · تهيئة `master` وإنشاء فرع Git عادي (بدون Worktree) + خط الأساس

- [ ] مراجعة التعديلات المعلقة الحالية على `master` (`git status -sb`):
  - معدّل: `lib/app/app_router.dart`, `lib/app/screens/merchant_home_screen.dart`, `lib/app/widgets/home_operations_directory.dart`, `lib/core/design/app_icons.dart`, `lib/features/owner/presentation/widgets/owner_shell_screen.dart`, `macos/Flutter/GeneratedPluginRegistrant.swift`, `pubspec.yaml`.
  - غير متعقّب: `assets/catalog/`, `docs/catalog/`, `docs/portfolio/`, `lib/features/help/`, `test/catalog/`, `test/features/help/`, `tool/catalog/`.
- [ ] تشغيل خط الأساس على `master`:
  - `flutter analyze --no-pub`
  - `flutter test --no-pub --reporter expanded`
- [ ] بعد موافقة المستخدم، إيداع تعديلات الدليل/الكتالوج المعلقة في commit مستقل على `master` والتأكد أن `git status -sb` نظيف تماماً.
- [ ] إنشاء فرع Git عادي داخل نفس المستودع (دون `git worktree`): `git checkout -b feature/value-added-wave-1`.

---

## الموجة 1 · الكاشير الأذكى وزيادة المبيعات الفورية *(صفر تعديل على المخطط — `schemaVersion = 39`)*

> **الخطة التنفيذية الكاملة (TDD خطوة بخطوة):** [2027-01-02-wave-1-smart-pos-and-sales.md](2027-01-02-wave-1-smart-pos-and-sales.md)

| الرمز | الميزة | التكامل مع الكود الحالي | التخزين |
|---|---|---|---|
| **1.1** | **تعليق السلة (Park/Hold Cart)** | `PosCubit`, `PosState`, `Cart`, `PosToolbar` + ورقة `parked_carts_sheet.dart` | `commercial_records` (`parked_carts`) |
| **1.2** | **شرائح الأسعار + ذاكرة سعر العميل + حماية `minSellingPrice`** | `PosState.lastCustomerPrices` + `ApprovalActionType.belowMinPrice` + `party_detail_screen.dart` | `commercial_records` (`price_tiers`, `customer_price_tiers`) |
| **1.3** | **مقارنة أسعار الموردين تلقائياً** | قراءة فقط فوق `purchase_items` و`supplier_quotes` في `PurchaseFormScreen` و`PurchasePlannerScreen` | قراءة فقط |
| **1.4** | **ربط المبيعات الضائعة بتوفر المخزون + إشعار واتساب** | تمديد `MissedDemandService` + خطاف ما بعد الحفظ في `purchase_repository_impl.dart` و`WorkOrderRepositoryImpl.completeWorkOrder` + رابط `wa.me` / `share_plus` | `commercial_records` (`missed_demands`) |

**شرط الدمج:** اجتياز بوابة التحقق الإلزامية أدناه + اختبار استعادة النسخ الاحتياطي للمفاتيح الثلاثة الجديدة + مراجعة فرع الموجة قبل دمجه إلى `master`.

---

## الموجة 2 · العتاد والمستندات وعروض الأسعار *(صفر تعديل على المخطط — `schemaVersion = 39`)*

*(تُكتب خطتها التنفيذية التفصيلية بعد دمج الموجة 1 إلى `master`، ثم يُنشأ فرع `feature/value-added-wave-2` من `master` نظيف.)*

| الرمز | الميزة | التكامل مع الكود الحالي | التخزين / ملاحظة السلامة |
|---|---|---|---|
| **2.1** | **طابعة البلوتوث الحرارية 58mm/80mm (Android)** | إنشاء `BluetoothReceiptPrinterService` و`CompositeReceiptPrinterService` خلف الواجهة الموجودة `ReceiptPrinterService` وتوسيع `ThermalPrinterSettings` لاختيار النقل (`tcp` / `bluetooth`) وعرض الورق (`58mm` / `80mm`). يبقى `TcpReceiptPrinterService` بلا تعديل. | `FlutterSecureStorage` مع Fallback آمن على Windows |
| **2.2** | **طباعة ملصقات الباركود والأسعار** | تمديد `BusinessDocumentService` لتوليد PDF ملصقات (A4 لاصق + مقاسات حرارية `50×25mm` و`40×30mm`) وإضافة زر من `purchase_detail_screen.dart` وإقفال أمر التشغيل وقائمة المنتجات. | `commercial_records` (`label_templates`) |
| **2.3** | **كتالوج واتساب المصوّر (Mini Digital Catalog PDF)** | مولّد PDF في `BusinessDocumentService` يختار تصنيفاً أو المتوفر فقط بالمخزون (مع خيار إظهار/إخفاء الأسعار) ويشاركه عبر `share_plus` مع نص جاهز لواتساب. | `commercial_records` (`catalog_presets`) |
| **2.4** | **عروض الأسعار والعربون (Quotes & Deposits)** | حفظ عرض السعر في `commercial_records` (`sales_quotes`)، وتصديره PDF، وتحويله بضغطة إلى مسودة بيع أو أمر تشغيل. **العربون يُسجل حصراً كسند قبض دائن (Advance Receipt) عبر `PostingGateway` الموجود** ويُخصم تلقائياً عند الفوترة. | `commercial_records` (`sales_quotes`) + `PostingGateway` |

**نقاط مراجعة حرجة للموجة 2:** عدم تزييف نجاح طباعة بلوتوث عند انقطاع الاتصال؛ عدم خلط عروض الأسعار في مبيعات اليوم؛ عدم مضاعفة احتساب العربون عند تحويل عرض السعر لفاتورة.

---

## الموجة 3 · رادار السيولة والرقابة والنسخ السحابي التلقائي *(ترحيل Supabase `0022`)*

*(يُنشأ فرع `feature/value-added-wave-3` من `master` نظيف بعد دمج الموجة 2.)*

| الرمز | الميزة | التكامل مع الكود الحالي | التخزين / الخادم |
|---|---|---|---|
| **3.1** | **المصروفات المتكررة + دفتر سُلف وعمولات الموظفين** | جدول استحقاقات الإيجار/الكهرباء/الرواتب وسجلات السُلف والعمولات. التنفيذ الفعلي للدفع يمر دائماً بضغطة «سجّل الدفع» عبر `PostingGateway` (`createExpense` / صرف) — لا خصم تلقائي خفي. | `commercial_records` (`recurring_expenses`, `staff_ledger_items`) |
| **3.2** | **رادار السيولة المتوقعة 7 / 30 يوماً (Cashflow Runway)** | خدمة قراءة فقط تدمج الشيكات المعلقة (`payment_cheques`) + وعود التحصيل (`payment_promises`) + التزامات الموردين المستحقة (`payment_schedule_items` / `purchases`) + المصروفات المتكررة، مع شارة حداثة المزامنة داخل `OwnerPulseView`. | قراءة فقط |
| **3.3** | **استكمال كاشف الأنماط المريبة (التحايل تحت الحد)** | تمديد `OperationReviewService` لاستكمال القواعد السبع الموجودة (`discount` المتكرر قرب الحد الأقصى، `below_cost` مقارنة بتكلفة التعويض، `cancellation`, `adjustment`, `outside_hours`) وعرضها في `DecisionInbox`. | `commercial_records` (`operation_reviews`, `review_rules` موجودة) |
| **3.4** | **النسخ الاحتياطي السحابي المشفّر التلقائي** | إعادة استخدام `BackupSerializer` و`BackupFileCodec` لتشفير محلي صفر-معرفة قبل رفع النسخة المشفّرة لـ Supabase Storage معزول بـ RLS للتاجر والفرع (الاحتفاظ بآخر 7 نسخ + تنبيه عند مرور 7 أيام بلا نسخة). | ترحيل `supabase/migrations/0022_cloud_backups.sql` + `BackupRepositoryImpl` |

**نقاط مراجعة حرجة للموجة 3:** التحقق من عزل RLS بين التجار والفروع في Storage؛ عدم رفع أي بيانات غير مشفرة أو PINs؛ تمييز بيانات الفروع المتأخرة في رادار السيولة؛ فشل الرفع السحابي لا يمنع إغلاق الوردية.

---

## الموجة 4 · الإدخال الذكي والتوسعات التخصصية عبر Presets *(ترحيل Drift موحّد `v40`)*

*(يُنشأ فرع `feature/value-added-wave-4` من `master` نظيف بعد دمج الموجة 3.)*

| الرمز | الميزة | التكامل مع الكود الحالي | التخزين |
|---|---|---|---|
| **4.1** | **استيراد Excel/CSV أوفلاين + مسح فاتورة المورد بالكاميرا** | استيراد `CSV/Excel` بمسار معاينة وتحقق أوفلاين (يعيد استخدام `csv` و`file_selector`) + رفع صورة الفاتورة عبر `Supabase Gateway` (Gemini Vision) عند الاتصال لإنتاج **مسودة فاتورة شراء قابلة للتعديل فقط** (ممنوع الترحيل التلقائي). | مسودة مؤقتة / شاشة مراجعة |
| **4.2** | **تتبع الصلاحية والدفعات (FEFO)** — *خيار في `MerchantSettings`* | تخصيص دفعات عند الاستلام/البيع وربطه بحقول `batchCode`/`expiryDate` الموجودة في `WorkOrderRepository.completeWorkOrder`، وتنبيه قبل الانتهاء بـ 30 يوماً مرتبط بـ `SlowStock`. | ترحيل Drift `v40` |
| **4.3** | **مصفوفة المقاس واللون (Size/Color Matrix)** — *للملابس والأحذية* | إضافة عمود اختياري `variant_group_id` في `products` ومولّد سريع ينشئ الأصناف المرتبطة فتعمل فوراً مع POS والباركود والمخزون والتصنيع والتقارير. | ترحيل Drift `v40` |
| **4.4** | **الرقم التسلسلي والضمان (Serial & Warranty)** — *للإلكترونيات والورش* | جدول `product_serials` لتسجيل السيريال عند الشراء والبيع، وطباعته على الإيصال والـ PDF (`BusinessDocumentService`)، والتحقق منه تلقائياً عند المرتجع. | ترحيل Drift `v40` |

**نقاط مراجعة حرجة للموجة 4:** تحديث `_validateHistoricalSchema` و`_validateHistoricalColumns` و`BackupSerializer` و`BackupDeserializer` مع اختبار ترقية حقيقي من `v39` إلى `v40` واجتياز `PRAGMA integrity_check` و`PRAGMA foreign_key_check`.

---

## بوابة التحقق الإلزامية قبل دمج أي موجة إلى `master`

تُنفَّذ الأوامر التالية من جذر المستودع قبل دمج كل فرع موجة:

```powershell
flutter analyze --no-pub
flutter test --no-pub --reporter expanded
flutter build windows --release --no-pub
flutter build apk --debug --no-pub
```

وعند تعديل أي ملف في `supabase/` (مثل الموجة 3 والموجة 4.1):

```powershell
node tool/check_cloud_db.mjs
deno test --allow-env supabase/functions/gateway/contract_test.ts
```

> **شرط الدمج:** نجاح جميع الأوامر دون أخطاء جديدة، مراجعة مستقلة للفرع (`diff`)، التحقق من دورة النسخ الاحتياطي والاستعادة، ثم الدمج إلى `master` وحفظ علامة (tag) للموجة قبل فتح فرع الموجة التالية.
