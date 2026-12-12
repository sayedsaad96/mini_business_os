# خادم Mini Business OS — حدود السحابة

الحد مستقل عن المزود: تطبيقات العميل تتعامل مع واجهات HTTP مجردة
(`ActivationClient` و`CloudSyncClient`)، وبوابة واحدة
(`functions/gateway`) تنفّذها على Supabase وتتحقق من هوية الجهاز أو
المشغّل قبل أي استدعاء لقاعدة البيانات بصلاحية `service_role`.

## الهيكل

| المسار | الغرض |
|---|---|
| `config.toml` | إعداد مشروع Supabase المحلي (`supabase start`) |
| `migrations/0001_activation_and_identities.sql` | التاجر والفرع والجهاز والكاتب، استرداد الرمز مرة واحدة، RLS، مفتاح التوقيع في `private` |
| `migrations/0002_sync_ingest_and_pull.sql` | استقبال حزم الترحيل بهوية الأحداث، مؤشرات القراءة الصادرة من الخادم |
| `migrations/0003_owner_decisions_and_replacement.sql` | انتقال القرار من الحالة المعلقة مرة واحدة، لحظة تأكيد القراءة لكل فرع، استبدال الكاتب |
| `migrations/0004_sync_pull_page_cursors.sql` | ترقيم استلام الخادم، ومؤشر ثابت لكل صفحة يعيدها الخادم |
| `migrations/0005_sync_exact_bundle_retries.sql` | إقرار إعادة الإرسال المطابقة ورفض تغيّر الحزمة تحت هوية سبق قبولها |
| `migrations/0006_subscriptions_licences_and_admin.sql` | اشتراك مستقل لكل تاجر (فترة + مهلة أوفلاين + حالة)، حمولة الترخيص للجهاز، إنشاء `writer_epoch` عند التفعيل، دوال لوحة المشغّل وسجل إجراءاته |
| `functions/gateway/index.ts` | البوابة: تفعيل، مزامنة، تجديد ترخيص، واجهة إدارة المشغّل |
| `admin/index.html` | لوحة المشغّل (صفحة ثابتة تتصل بالبوابة) |
| `tests/` | اختبارات pgTAP للاسترداد والعزل والقرارات والاشتراكات |

## تعيين الواجهات

يُضبط عنوان الخادم في بناء التطبيق على عنوان البوابة:
`MBOS_SERVER_URL=https://<project>.supabase.co/functions/v1/gateway`

| مسار العميل | التنفيذ |
|---|---|
| `POST {base}/activation/redeem` | `public.redeem_activation_code` ثم توقيع الترخيص وإصدار توكن الجهاز |
| `GET {base}/sync/health` | `ok` + `capabilities` تضم `posting_bundles_v2` عند تحقق توكن الجهاز |
| `POST {base}/sync/push` | تحقق من نطاق التوكن ثم `sync.push_bundle` لكل حزمة؛ تعيد `results` فيها `id` و`ok` و`payload_hash` |
| `GET {base}/sync/delta?merchant_id&branch_id&after` | تحقق من النطاق ثم `sync.pull_delta(merchant, branch, after)` |
| `GET {base}/sync/licence` | ترخيص موقّع جديد + توكن جهاز جديد من `public.get_device_licence` |
| `/admin/*` | عمليات المشغّل (انظر الأسفل) بعد تحقق جلسة مشغّل |

## الترخيص والاشتراك

- لكل تاجر صف في `public.subscriptions` (فترة مدفوعة + `grace_days` + حالة).
  انتهاء كود التفعيل لم يعد نهاية الصلاحية؛ هو مجرد مهلة لاسترداد الكود.
- عند التفعيل تُنشأ أول `writer_epoch` للجهاز، ويصدر الخادم ترخيصًا موقّعًا
  (ECDSA P-256) فيه `valid_until` و`offline_grace_until`.
- الجهاز يتحقق من التوقيع بمفتاح عام مضمّن في البناء
  (`MBOS_LICENCE_PUBLIC_KEY`) ويحتفظ بالترخيص وتوكن الجهاز في التخزين
  الآمن، لا في قاعدة البيانات ولا في النسخ الاحتياطية.
- داخل مهلة الأوفلاين يبيع المحل طبيعيًا. بعدها تتوقف الترحيلات المالية
  الجديدة، بينما تبقى القراءة والتصدير والنسخ الاحتياطي وتسليم الصندوق
  الصادر (العمليات المحفوظة) متاحة، وتقبل البوابة دفع تلك الحزم.
- ترتيب إعادة الاتصال في العميل: تجديد الترخيص أولًا، ثم الدفع والسحب.

## لوحة المشغّل

`admin/index.html` لوحة عربية تتصل بمسارات `/admin/*`:

- بحث العملاء بالاسم أو التليفون أو **كود العميل الدائم** (`MBOS-…`)،
  وإنشاء عميل بفرع أول وفترة تجريبية ومهلة أوفلاين.
- عرض الفروع والأجهزة وآخر مزامنة لكل جهاز، وإضافة فروع.
- إصدار **كود تفعيل مؤقت لكل جهاز** (يُعرض مرة واحدة).
- تسجيل التحصيل والتجديد يدويًا (مبلغ وطريقة ومدة)، وتمد الفـترة من
  نهايتها الحالية عند التجديد المبكر.
- إيقاف الاشتراك أو إعادة تفعيله، وتعديل بيانات التواصل.
- كل إجراء حساس يُسجَّل في `public.admin_audit_logs`.

التوثيق: جلسة Supabase Auth لمستخدم مشغّل (`app_metadata.role = 'operator'`
أو مدرج في `ADMIN_EMAILS`)، والتطبيق يُحقق من الجلسة لدى خادم Auth.
فعّل MFA (TOTP) لمستخدمي المشغّلين في لوحة Supabase وضع
`ADMIN_REQUIRE_MFA=true` على البوابة لاشتراط جلسة `aal2`.
`ADMIN_BEARER_TOKEN` بديل محلي/تطويري فقط — لا تضبطه في الإنتاج.

## أسرار البوابة

```bash
supabase secrets set \
  SUPABASE_URL=https://<project>.supabase.co \
  SUPABASE_SERVICE_ROLE_KEY=... \
  SUPABASE_ANON_KEY=... \
  DEVICE_TOKEN_SECRET=... \
  LICENCE_SIGNING_KEY_PKCS8_B64=... \
  ADMIN_EMAILS=operator@example.com \
  ADMIN_REQUIRE_MFA=true
supabase functions deploy gateway
```

توليد مفتاح توقيع الترخيص (EC P-256):

```bash
openssl genpkey -algorithm EC -pkeyopt ec_paramgen_curve:prime256v1 -out licence.pem
openssl pkcs8 -topk8 -nocrypt -in licence.pem -outform DER -out licence.der
base64 licence.der   # -> LICENCE_SIGNING_KEY_PKCS8_B64
# المفتاح العام للبناء: آخر 65 بايت من DER العام (نقطة 0x04||x||y) base64url
openssl ec -in licence.pem -pubout -outform DER -out licence-pub.der
```

## عقود ثابتة

- **الاسترداد مرة واحدة:** الرمز المستهلك يرفض أي جهاز آخر، وإعادة نفس الجهاز
  (نفس `fingerprint`) تعيد التسجيل الأصلي كما هو.
- **الدفع المتكرر:** إعادة إرسال نفس `event_id` بمحتوى مطابق تُقرّ كنجاح مكرر
  دون صفوف إضافية. يرفض الخادم إعادة استخدام المعرّف مع محتوى مختلف.
- **السحب والمؤشر:** المؤشر الصادر يُحفظ محليًا فقط بعد تطبيق الدفعة في معاملة
  واحدة؛ فقدانه يعيد التسليم للتطبيق المتسامح (idempotent).
- **القرار:** انتقال واحد من `pending`؛ القرار الثاني للطلب نفسه يرفض مع الحفاظ
  على النتيجة الأولى وهوية المراجع.
- **استبدال الكاتب:** يتطلب إغلاق وردية الفرع وتفريغ الانتظار إلا في الطوارئ،
  ويقفل الكتابة عن الجهاز المستبدل مع إبقاء أحداثه للمراجعة.

## أوامر التشغيل

```bash
supabase start          # بيئة محلية
supabase db reset       # تطبيق الترحيلات من الصفر
supabase test db        # اختبارات pgTAP داخل supabase/tests
deno check supabase/functions/gateway/index.ts
deno test --allow-env supabase/functions/gateway/contract_test.ts
supabase db push        # ترحيل إلى البيئة المرحلية المرتبطة
supabase functions deploy gateway
```

لاختبار مسار الترقية من آخر مخطط منشور (0005) إلى الرأس الحالي:

```bash
supabase db reset --last 1   # ينشئ 0001–0005 فقط
supabase migration up        # يطبّق 0006 على قاعدة قائمة
supabase test db             # يعيد فحص العقد على المخطط المرقّى
```
