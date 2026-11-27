# خادم Mini Business OS — حدود السحابة

الحد مستقل عن المزود: تطبيقات العميل تتعامل مع واجهات HTTP مجردة
(`ActivationClient` و`CloudSyncClient`)، وهذه المجلدات تنفّذها على Supabase.
بيئة المرحلة شرط لتشغيل اختبارات الخادم (`supabase test db`) قبل أي اعتماد.

## الهيكل

| المسار | الغرض |
|---|---|
| `config.toml` | إعداد مشروع Supabase المحلي (`supabase start`) |
| `migrations/0001_activation_and_identities.sql` | التاجر والفرع والجهاز والكاتب، استرداد الرمز مرة واحدة، RLS، مفتاح التوقيع في `private` |
| `migrations/0002_sync_ingest_and_pull.sql` | استقبال حزم الترحيل بهوية الأحداث، مؤشرات القراءة الصادرة من الخادم |
| `migrations/0003_owner_decisions_and_replacement.sql` | انتقال القرار من الحالة المعلقة مرة واحدة، لحظة تأكيد القراءة لكل فرع، استبدال الكاتب |
| `tests/` | اختبارات pgTAP للاسترداد والعزل والقرارات |

## تعيين الواجهات

| مسار العميل | الدالة |
|---|---|
| `POST {base}/activation/redeem` | `public.redeem_activation_code(code, device_name, fingerprint, platform)` |
| `GET {base}/sync/health` | فحص جهوزية (أي استجابة 200 بحقل `ok` أو `status`) |
| `POST {base}/sync/push` | `sync.push_bundle(bundle)` لكل حدث، بالنتيجة `{event_id, ok, duplicate}` |
| `GET {base}/sync/delta?merchant_id&branch_id&after` | `sync.pull_delta(merchant, branch, after)` |

في بيئة Supabase تُنفَّذ هذه المسارات عبر دالة حافة (Edge Function) تمرر
الاستدعاء إلى PostgREST RPC مع تحقق بصمة الجهاز، أو بواسطة بوابة تخصّص
المسارات. العميل لا يفترض المزود؛ يكفي تطابق شكل الاستجابة الموثق في
`HttpActivationClient` و`ServerCloudSyncClient`.

## عقود ثابتة

- **الاسترداد مرة واحدة:** الرمز المستهلك يرفض أي جهاز آخر، وإعادة نفس الجهاز
  (نفس `fingerprint`) تعيد التسجيل الأصلي كما هو.
- **الدفع المتكرر:** إعادة إرسال نفس `event_id` تُقرّ كنجاح مكرر دون صفوف
  إضافية؛ الخسارة بعد القبول تُصلح بإعادة الإرسال بنفس الهوية.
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
supabase db push        # ترحيل إلى البيئة المرحلية المرتبطة
```
