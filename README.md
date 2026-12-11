# رادار فریلنسر (Freelance Radar)

اپلیکیشن شخصی Flutter برای گردآوری آگهی‌های پروژه از کارلنسر، پونیشا و پارس‌کدرز. پردازش و ذخیره‌سازی در خود دستگاه انجام می‌شود و این پروژه هیچ سرور یا حساب کاربری اختصاصی ندارد.

## امکانات

- دریافت آگهی‌ها به‌صورت مستقیم با درخواست HTTP از برنامهٔ Android یا Windows
- استخراج عنوان، توضیحات کوتاه، نشانی، نام پلتفرم و بودجهٔ احتمالی از HTML صفحات
- جست‌وجوی محلی براساس واژه‌های کلیدی و فیلتر پلتفرم
- ذخیرهٔ آگهی‌های دیده‌شده/علاقه‌مند و تنظیمات در `shared_preferences`
- بازکردن صفحهٔ اصلی پروژه در مرورگر خارجی
- رابط راست‌به‌چپ فارسی

## ساختار

- `lib/scrapers/`: درخواست‌ها و استخراج DOM؛ هر پلتفرم scraper مستقل دارد.
- `lib/services/aggregator_service.dart`: جمع‌آوری هم‌زمان و حذف موارد تکراری.
- `lib/services/storage_service.dart`: نگه‌داری محلی واژه‌ها، تنظیمات و وضعیت‌ها.
- `lib/screens/`: صفحهٔ فهرست و تنظیمات.
- `.github/workflows/build.yml`: ساخت خودکار APK و بستهٔ قابل اجرای Windows.

## نکات مهم دربارهٔ scraping

پلتفرم‌ها ممکن است ساختار HTML، مسیر آگهی‌ها، محدودیت نرخ، ضدربات یا نیازمندی ورود به حساب را تغییر دهند. استخراج‌گرها عمداً بر پایهٔ چند الگوی عمومی HTML کار می‌کنند و برای نصب شخصی ممکن است لازم باشد selectorها و نشانی‌های جست‌وجو در فایل‌های `lib/scrapers/*_scraper.dart` مطابق نسخهٔ فعلی سایت تنظیم شوند. برنامه در صورت خطای یک منبع، منابع دیگر را همچنان نمایش می‌دهد. رعایت شرایط استفاده و محدودیت درخواست هر وب‌سایت بر عهدهٔ کاربر است.

این برنامه HTML صفحه‌های عمومی را در دستگاه کاربر دریافت می‌کند؛ داده‌ای به backend این پروژه ارسال نمی‌شود. درخواست‌ها همچنان به خود وب‌سایت‌های انتخاب‌شده می‌روند و آن سایت‌ها ممکن است سیاست‌ها و لاگ‌های مستقل خود را داشته باشند.

## اجرای محلی

نیازمند Flutter stable و Android SDK برای APK، یا Visual Studio با workload «Desktop development with C++» برای Windows است.

```bash
# چون پوشه‌های پلتفرم در این مخزن نگه‌داری نمی‌شوند، یک‌بار فایل‌های لازم را بسازید:
flutter create . --platforms=android,windows
flutter pub get
flutter run -d <device>
flutter build apk --release
flutter build windows --release
```

برای Windows، فایل اجرایی به‌تنهایی کافی نیست؛ کل محتوای پوشهٔ `build/windows/x64/runner/Release` لازم است. CI این پوشه را به شکل `freelance-radar-windows-x64.zip` بسته‌بندی می‌کند.

## خروجی‌های CI

Workflow با push به شاخهٔ `main` یا اجرای دستی (`workflow_dispatch`) دو artifact بارگذاری می‌کند:

1. `freelance-radar-android-apk` — فایل APK انتشار Android
2. `freelance-radar-windows-x64` — ZIP شامل EXE و کتابخانه‌های runtime لازم برای اجرای برنامه

اگر پوشهٔ پلتفرم مربوطه در مخزن وجود نداشته باشد، CI پیش از `flutter pub get` با `flutter create . --platforms=android` یا `flutter create . --platforms=windows` آن را ایجاد می‌کند.
