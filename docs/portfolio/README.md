# البورتفوليو التسويقي لتطبيق Mini Business OS

ملف عرض تسويقي احترافي جاهز للإرسال للعملاء المحتملين (أصحاب المحلات والمصانع) بصيغتين متطابقتين تعملان بدون إنترنت، ويستخدم **نفس الصور الحقيقية الملتقطة من التطبيق**:

1. **بروشور PDF جاهز لواتساب والاجتماعات (12 صفحة A4):**
   `docs/portfolio/dist/MiniBusinessOS-Portfolio-AR.pdf`
2. **صفحة عرض تفاعلية في ملف HTML واحد (مع تكبير الصور وزر واتساب):**
   `docs/portfolio/dist/MiniBusinessOS-Portfolio-AR.html`

## إضافة اسمك ورقم واتسابك في ثوانٍ

افتح ملف `docs/portfolio/portfolio_content.json` واملأ قسم `contact`:

```json
"contact": {
  "companyOrOwnerName": "اسم شركتك أو اسمك",
  "phone": "010xxxxxxxx",
  "whatsappNumber": "2010xxxxxxxx",
  "email": "info@example.com",
  "website": "https://example.com"
}
```

> عند ترك أي خانة فارغة، يتم إخفاؤها تلقائياً دون إظهار أي نصوص ناقصة.

## إعادة التوليد بعد التعديل

- **لتحديث البورتفوليو فقط (خلال 3 ثوانٍ):**
  ```powershell
  powershell -ExecutionPolicy Bypass -File tool/catalog/build-portfolio.ps1 -SkipCapture
  ```
- **لتحديث الصور الحقيقية + دليل الاستخدام + البورتفوليو التسويقي معاً:**
  ```powershell
  powershell -ExecutionPolicy Bypass -File tool/catalog/build-catalog.ps1
  ```
