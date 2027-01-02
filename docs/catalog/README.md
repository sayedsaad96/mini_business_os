# كتالوج استخدام تطبيق Mini Business OS

يتم توليد **ثلاثة مخرجات متطابقة من مصدر واحد** (`assets/catalog/guide_content.json` + صور حقيقية في `assets/catalog/screenshots/`):

1. **ملف PDF احترافي** للطباعة والإرسال عبر واتساب:
   `docs/catalog/dist/MiniBusinessOS-User-Guide-AR.pdf`
2. **كتالوج ويب تفاعلي في ملف HTML واحد** (يعمل بدون إنترنت مع بحث فوري وتكبير الصور):
   `docs/catalog/dist/MiniBusinessOS-User-Guide-AR.html`
3. **شاشة «دليل الاستخدام» المدمجة داخل التطبيق** (`/help`).

## تحديث الكتالوج بعد أي تعديل في المشروع

لتحديث **الصور الحقيقية + الـ HTML + الـ PDF** معاً بأمر واحد:

```powershell
powershell -ExecutionPolicy Bypass -File tool/catalog/build-catalog.ps1
```

إذا عدّلت **النص فقط** بدون تعديل أي شاشة، استخدم:

```powershell
powershell -ExecutionPolicy Bypass -File tool/catalog/build-catalog.ps1 -SkipCapture
```

## إضافة شاشة جديدة للكتالوج

1. أضف القسم داخل `assets/catalog/guide_content.json` باسم صورة فريد مثل `37_new_screen_mobile.png`.
2. أضف سطر التقاط الصورة في `test/catalog/capture_catalog_screenshots_test.dart`.
3. شغّل `powershell -ExecutionPolicy Bypass -File tool/catalog/build-catalog.ps1`.
