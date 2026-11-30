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
| `migrations/0004_sync_pull_page_cursors.sql` | ترقيم استلام الخادم، ومؤشر ثابت لكل صفحة يعيدها الخادم |
| `migrations/0005_sync_exact_bundle_retries.sql` | إقرار إعادة الإرسال المطابقة ورفض تغيّر الحزمة تحت هوية سبق قبولها |
| `tests/` | اختبارات pgTAP للاسترداد والعزل والقرارات |

## تعيين الواجهات

| مسار العميل | الدالة |
|---|---|
| `POST {base}/activation/redeem` | `public.redeem_activation_code(code, device_name, fingerprint, platform)` |
| `GET {base}/sync/health` | فحص الجهوزية بحقل `ok` أو `status`. تعلن البوابة `posting_bundles_v2` ضمن `capabilities` بعد التحقق من هوية الجهاز ودعم الحزم |
| `POST {base}/sync/push` | `sync.push_bundle(bundle)` لكل حزمة. تعيد البوابة `results` وفيها `id` و`ok` و`payload_hash` لكل حزمة مقبولة |
| `GET {base}/sync/delta?merchant_id&branch_id&after` | `sync.pull_delta(merchant, branch, after)` |

تحتاج هذه المسارات إلى بوابة تتحقق من الهوية والنطاق قبل استدعاء إجراءات
Supabase. إجراءات دفع الحزم وسحبها متاحة لدور `service_role` من الخادم فقط.
يحتفظ التطبيق بالحزم محليًا إلى أن تتوفر بيانات اعتماد الجهاز وتعلن البوابة
دعم البروتوكول. عقود الطلب والاستجابة في `HttpActivationClient`
و`ServerCloudSyncClient`.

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
supabase db push        # ترحيل إلى البيئة المرحلية المرتبطة
```
