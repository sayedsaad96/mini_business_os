# سجل مرشح A0 — 12 ديسمبر 2026

**الحالة** — خط أساس A0 مكتمل محليًا وقابل لإعادة البناء، مع CI أخضر على نفس
SHA. هذا السجل لا يعتمد الإصدار؛ الاعتماد الكامل يبقى معلقًا على E1–E3
(staging، الأجهزة، التوقيع، والأداء).

## المصدر

| العنصر | القيمة |
| --- | --- |
| الفرع | `release/v1-candidate` |
| SHA كود المرشح | `69c9e4686839056ad2e3511e5d8d67d1ccef3c80` |
| قاعدة المقارنة | `95eedfd` |
| تشغيل CI | [`48985589287`](https://github.com/sayedsaad96/mini_business_os/actions/runs/48985589287) — نجح بالكامل |
| Flutter / Dart | 3.50.1 / 3.14.0 |
| قفل الحزم | `pubspec.lock` مثبت، و`flutter pub get --enforce-lockfile` ينجح |
| مخطط Drift | 33 (`AppDatabase.schemaVersion`) |
| رأس ترحيلات Supabase | `0006_subscriptions_licences_and_admin.sql` |

## الهويات

| المنصة | الهوية الحالية | حالة التثبيت |
| --- | --- | --- |
| الحزمة | `1.0.0+1` | مثبتة في `pubspec.yaml` |
| Android | `com.example.mini_business_os` (namespace وapplicationId) | بناء الإصدار يرفض هذا المعرّف ويشترط `MBOS_ANDROID_APPLICATION_ID` المعتمد. البصمة النهائية تنتظر E2 |
| iOS | `com.example.miniBusinessOs` | معرّف تطويري؛ التوقيع وتثبيت iPhone ينتظران E2 |
| Windows | `mini_business_os.exe`، المنتج `Mini Business OS`، الإصدار `1.0.0+1` | التوقيع Authenticode والطابع الزمني ينتظران E2 |
| مفتاح الترخيص | مفتاح P-256 العام فقط (`MBOS_LICENCE_PUBLIC_KEY`) | المفتاح الخاص يبقى في أسرار البوابة ولا يدخل العميل |

## أدلة التحقق

| الفحص | النتيجة |
| --- | --- |
| `flutter pub get --enforce-lockfile` | نجح |
| `flutter analyze --no-pub` | نجح، لا مشكلات (280.6s) |
| `flutter test --no-pub` | نجح، 676 اختبارًا (4:16) |
| `deno check supabase/functions/gateway/index.ts` | نجح |
| `deno test --allow-env supabase/functions/gateway/contract_test.ts` | نجح، 11 اختبارًا |
| فحص YAML لسيري العمل | نجح (`ci.yml` و`signed-candidates.yml`) |
| بناء Windows بمرشح staging وهمي ومفتاح عام اصطناعي | نجح؛ الظهور في `data/app.so` مؤكد |
| رفض إعدادات البناء الناقصة | يرفض URL فارغًا أو غير HTTPS، ويرفض مفتاح الترخيص الفارغ |
| اختبار Drift 32→33 | نجح؛ ينشئ `sync_pull_cursors` ويحافظ على بيانات الفرع |
| pgTAP قاعدة نظيفة | نجح في CI: طُبقت 0001–0006 ثم `Result: PASS` |
| pgTAP ترقية 0005→0006 | نجح في CI: `db reset --last 1` ثم `migration up` ثم `Result: PASS` |
| بوابة Deno وفحص الأنواع | نجح في CI (Deno check + 11 اختبار عقد) |
| بناء Windows وAndroid على CI | نجح؛ حزمة Windows والأثر `windows-ci-build`، وAPK debug `android-debug-ci-build` |

### هوية حزمة Windows المبنية

| الملف | SHA-256 |
| --- | --- |
| `mini_business_os.exe` | `10A0A4D86B272CEED38956DC9463ADD9B614F96708CE1ADD9618026FEF8C1F85` |
| `data/app.so` | `502775AA4BBDA2C6C6FE1AE32A87E94376FF7B7F7804CAE350B46D98007DB155` |

البناء استخدم `MBOS_SERVER_URL=https://staging.invalid/functions/v1/gateway`
والمفتاح العام الاصطناعي `04` + 64 بايت، لإثبات تمرير قيم البناء ووصولها إلى
الحزمة. ليس بديلًا عن staging حقيقي في E1.

## مراجعة الترحيلات

- `0001_activation_and_identities.sql` أعيد إلى состояния `95eedfd`؛ لا تعديل
  على ترحيل مطبّق. الأثر المطلوب (إنشاء `sync.writer_epochs` عند التفعيل)
  موجود في `0006` الذي يعيد تعريف `redeem_activation_code`.
- `0006` ترحيل أمامي فقط: إضافات جداول ودوال و`create or replace`، دون حذف
  أو truncated. يعتمد على `0001`–`0005` ولا يغيّر دلالة بيانات قائمة.
- أظهر تشغيل pgTAP الأول في CI عيبين في `0006` قبل تجميده: توقيع
  `extensions.hmac` يعيد `bytea` لا `text`، و`gen_random_bytes` يُحل من
  `extensions` بينما `encode` من `pg_catalog` عند `search_path = ''`. صُححا
  في `0006` نفسه لأنه لم يُنشر بعد. كما صار اختبار العزل في
  `0001_activation_rls.test.sql` ينفّذ الاستعلامات بدور `authenticated` حتى
  لا يحجب تجاوز مالك الجدول سياسات RLS.
- مسار الترقية المختبر: `supabase db reset --last 1` (0001–0005) ثم
  `supabase migration up` (0006) ثم `supabase test db`. مسار الإنشاء النظيف:
  `supabase db reset` ثم `supabase test db`.

## حدود الدليل المتبقي

- **pgTAP محليًا** — Docker Desktop على هذا الجهاز يعلّق عند إنشاء أي حاوية
  (`docker run` يتوقف بعد `created`)، لذا نُفّذ الفحص في CI. هذا قيد بيئة
  محلية وليس نتيجة اختبار.
- **staging حقيقي** — لا يوجد عنوان staging معتمد بعد؛ E1 ينشر المشروع
  والمفاتيح والترحيلات على نفس SHA.
- **التوقيع والأجهزة** — بصمات Android/iOS، شهادة Windows، وتركيب الحزم على
  الأجهزة المرجعية تنتظر E2.
- **مصادقة المالك السحابية** — أزيلت تهيئة Supabase غير المستخدمة من
  `lib/main.dart`؛ ربط تهيئة المالك ببيئة البناء يتم في B2.

## القرار

اكتمل A0 محليًا: CI رقم `48985589287` نجح على SHA
`69c9e4686839056ad2e3511e5d8d67d1ccef3c80` بما فيه pgTAP على مساري الإنشاء
والترقية، وعقد البوابة، وبناء Windows وAndroid. لا اعتماد إصدار من هذا
السجل؛ تبقى الهويات الموقعة وstaging والأجهزة ضمن E1–E2، ويُستأنف A1 من هذا
الـSHA.
