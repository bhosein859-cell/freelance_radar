# رادار فریلنسر (Freelance Radar)

اپلیکیشن شخصی Flutter برای گردآوری آگهی‌های پروژه از **کارلنسر**، **پونیشا**، **پارس‌کدرز**،
**لنسریفای**، **پارس‌فریلنسر**، **تایپیران**، **کافه پروژه**، **انجام میدم** و **کایا**.
پردازش و ذخیره‌سازی کامل روی دستگاه انجام می‌شود؛ این پروژه هیچ سرور، حساب کاربری یا بک‌اند اختصاصی ندارد.

## امکانات

- دریافت مستقیم آگهی‌ها با درخواست HTTP از برنامهٔ Android یا Windows (بدون واسط)
- استخراج عنوان، توضیح کوتاه، بودجهٔ احتمالی، مهارت‌ها، تعداد پیشنهاد و زمان انتشار
- تاریخ‌های شمسی و عبارت‌های نسبی («۳ ساعت پیش») به تاریخ میلادی نرمال می‌شوند تا فهرست بر اساس زمان مرتب شود
- پیوندهای منو/فوتر/دسته‌بندی/«ثبت پروژه»/«ورود»/«قوانین» با `isNonProjectUrl` حذف می‌شوند تا فقط صفحهٔ واقعی پروژه بماند
- پارس‌کدرز از نقطهٔ پایانی عمومی `project/ajax/project-search` (۲۵ کارت در هر صفحه) خوانده می‌شود
- جست‌وجوی محلی روی نتایج + امکان دریافت از منابع با یک واژهٔ کلیدی
  (کارلنسر `?q=`، پونیشا `?query=`، پارس‌کدرز `?search=` — در صورت نادیده‌گرفتن پارامتر توسط سایت، فیلتر سمت برنامه اعمال می‌شود)
- **علاقه‌مندی و دیده‌شده مستقل‌اند**: علامت‌زدن یکی، دیگری را پاک نمی‌کند (`radar_project_state`)
- پروژه‌های علاقه‌مندی‌شده به‌صورت کامل ذخیره می‌شوند و حتی اگر از صفحهٔ اول سایت حذف شوند در تب علاقه‌مندی‌ها می‌مانند
- فهرست آخرین دریافت روی دستگاه کش می‌شود؛ در اجرای بعدی فوراً همان فهرست نمایش داده می‌شود و سپس به‌روزرسانی می‌گردد
- پروژه‌های تازه‌یافته از آخرین بررسی با نشان **«جدید»** مشخص می‌شوند
- چیپ‌های فیلتر سریع منبع (همه + هر منبع فعال) + گزینهٔ **«مخفی‌کردن دیده‌شده‌ها»**
- دکمهٔ به‌روزرسانی و pull-to-refresh با همان واژهٔ داخل جعبهٔ جست‌وجو کار می‌کنند؛ دکمهٔ × جست‌وجو را پاک می‌کند
- «آخرین بررسی» به‌صورت خوانا: «۵ دقیقه پیش» یا تاریخ شمسی
- صفحهٔ **وضعیت منابع**: برای هر منبع، نتیجهٔ آخرین بررسی، کد HTTP، پیام فارسی دقیق و جزئیات فنی
- رابط راست‌به‌چپ فارسی با تاریخ شمسی

## اصل طلایی: هیچ دادهٔ ساختگی

اگر سایتی خطا بدهد، زمان‌بندی تمام شود، یا با Cloudflare / آروان‌کلاد / CAPTCHA مسدود کند:

- فهرست پروژه‌های آن منبع **خالی** برمی‌گردد،
- یک `ScrapeResult` با `errorMessage` فارسی و `statusCode` واقعی ساخته می‌شود،
- هرگز پروژهٔ نمونه/ساختگی/هاردکد نمایش داده نمی‌شود.

## ساختار

```
lib/
├── main.dart
├── models/project_model.dart          # FreelanceProject (+ alias ProjectModel)
├── scrapers/
│   ├── base_scraper.dart              # زیرساخت مشترک: Dio، تلاش مجدد، تشخیص ضدربات، کمکی‌های DOM
│   ├── scrape_result.dart             # ScrapeResult + ScrapeStatus
│   ├── karlancer_scraper.dart         # پارسر اختصاصی کارلنسر
│   ├── ponisha_scraper.dart           # پارسر اختصاصی پونیشا
│   ├── parscoders_scraper.dart        # پارسر اختصاصی پارس‌کدرز
│   ├── lancerify_scraper.dart         # لنسریفای (search-projects، /project/<slug>-<id>)
│   ├── parsfreelancer_scraper.dart    # پارس‌فریلنسر (parsfl.ir/search-projects)
│   ├── typeiran_scraper.dart          # تایپیران (project/<id>، جست‌وجوی ?keyword=)
│   ├── cafeprozhe_scraper.dart        # کافه پروژه (app.cafeprozhe.com/projects)
│   ├── anjammidam_scraper.dart        # انجام میدم (کاره‌های عمومی)
│   ├── kaya_scraper.dart              # کایا (فقط جاوااسکریپت → وضعیت «در دسترس نیست»)
│   ├── hamiworks_scraper.dart         # حامی‌ورکس (دامنه ربوده شده → خاموش)
│   ├── scrapers.dart                  # barrel file
│   ├── support/flat_listing_parser.dart # اسکلت مشترک فهرست‌های بدون کلاس پایدار
│   ├── support/listing_fields.dart    # بودجه/مهلت/پیشنهاد/زمان بر پایهٔ برچسب‌های فارسی
│   ├── support/structured_data.dart   # JSON-LD و __NEXT_DATA__
│   └── support/http_adapter.dart      # کلاینت واقعی dio برای Android/Windows
├── services/
│   ├── aggregator_service.dart        # اجرای هم‌زمان، ادغام، حذف تکراری، خطای جزئی، نشان «جدید»
│   └── storage_service.dart           # shared_preferences: نشان‌ها، آرشیو علاقه‌مندی‌ها، کش
├── screens/                           # فهرست، تنظیمات، وضعیت منابع
└── utils/
    ├── jalali_date.dart               # تبدیل دقیق شمسی ↔ میلادی
    └── text_utils.dart                # پاک‌سازی متن، بودجه، تاریخ
```

### `BaseScraper` فقط زیرساخت است

`BaseScraper` هیچ منطق مخصوص یک سایت ندارد. مسئولیت‌های آن:

- کلاینت `Dio` با تایماوت، هدرهای مرورگر و تلاش مجدد کنترل‌شده (فقط برای تایم‌اوت، ۵xx، ۴۲۹)
- تأخیر بین درخواست‌ها به یک دامنه (ادب در برابر منابع)
- تشخیص چالش ضدربات (Cloudflare، ArvanCloud، CAPTCHA، چالش جاوااسکریپت)
- نگاشت خطا به `ScrapeStatus` با پیام فارسی و کد HTTP
- کمک‌های DOM: `queryAll` (مقاوم به selector نامعتبر)، `isHiddenElement`، `visibleText`، `makeProject` با شناسهٔ پایدار

هر اسکریپر سایت (`karlancer`، `ponisha`، `parscoders`، `lancerify`، `parsfreelancer`،
`typeiran`، `cafeprozhe`، `anjammidam`) فقط `parse` مخصوص خودش را دارد و از چند استراتژی استفاده می‌کند:

1. **لنگرهای واقعی پروژه**: الگوی مسیر مخصوص هر سایت
   - کارلنسر: `/projects/<slug>-<publicId>` با شناسهٔ ۱۲ کاراکتری در انتها
   - پونیشا: `/project/<numericId>/...`
   - پارس‌کدرز: `/project/<numericId>/...`
2. **کارت‌های معنایی**: بالاترین `<article>`/`<li>`/`<tr>` یا کلاس‌های `card`/`project` حاوی لنگر
3. **دادهٔ ساخت‌یافته**: JSON-LD (`ItemList`/`Product`/`JobPosting`) و `__NEXT_DATA__`
4. **استخراج فیلدها**: بودجه، تاریخ (`<time datetime>`، تاریخ شمسی، «x روز پیش»)، مهارت‌ها و تعداد پیشنهاد
5. **فهرست‌های تخت** (`typeiran`، `cafeprozhe`، `anjammidam`): با `FlatListingParser` دامنهٔ هر کارت از روی
   «شناسه‌های متفاوت پروژه» تعیین می‌شود و فیلدها از برچسب‌های فارسی (`بودجه`، `مهلت تحویل`، `پیشنهادها`،
   `انتشار … پیش`) خوانده می‌شوند، نه از کلاس‌های هش‌شدهٔ CSS

اگر هیچ‌کدام نتیجه نداد و صفحه هم پیام «نتیجه‌ای یافت نشد» نداشت، `ScrapeParseException` پرتاب می‌شود که به `ScrapeStatus.parseError` با پیام «ساختار صفحهٔ … شناسایی نشد» تبدیل می‌شود؛ این حالت هم بدون دادهٔ ساختگی است.

### `ScrapeResult`

```dart
class ScrapeResult {
  final String sourceName;
  final List<FreelanceProject> projects;
  final int? statusCode;
  final String? errorMessage;   // پیام فارسی دقیق در صورت خطا
  final String? debugDetails;    // جزئیات فنی کوتاه
  final DateTime timestamp;
  // به‌همراه: sourceKey, status (ScrapeStatus), elapsed, attemptedUrls
}
```

`ScrapeStatus` بین «سایت واقعاً نتیجه‌ای نداشت» (`empty`) و خطاهای واقعی (`blocked`، `rateLimited`، `notFound`، `forbidden`، `serverError`، `timeout`، `networkError`، `parseError`) تفکیک می‌کند. در حالت خطا `projects` همیشه خالی است.

#### `ScrapeStatus.unavailable`

`unavailable` برای منابعی است که ساختارشان اجازهٔ خواندن نمی‌دهد و «خالی» گفتن دربارهٔ آن‌ها دروغ می‌بود:

| منبع | چرا | رفتار |
| --- | --- | --- |
| کایا | فهرست فقط با اجرای جاوااسکریپت ساخته می‌شود و HTML هیچ پروژه‌ای ندارد | پیام «فقط با مرورگر»، بدون درخواست تکراری |
| حامی‌ورکس | دامنه ربوده شده و به سایت نامرتبط می‌رود | پیش‌فرض خاموش، کلید فعال‌سازی قفل است |

**گارد ریدایرکت خارجی:** اگر پاسخ نهایی یک دامنه به میزبان دیگری برسد (`isForeignRedirect`)، محتوا هرگز پارس نمی‌شود؛ بنابراین دامنهٔ ربوده‌شده نمی‌تواند محتوای نامرتبط را وارد فهرست کند.

## نصب و اجرا

نیازمند Flutter stable و Android SDK برای APK، یا Visual Studio با workload «Desktop development with C++» برای Windows.

```bash
flutter create . --platforms=android,windows
flutter pub get
flutter analyze
flutter test
flutter run -d <device>
flutter build apk --release
flutter build windows --release
```

برای Windows، فایل اجرایی به‌تنهایی کافی نیست؛ کل محتوای پوشهٔ `build/windows/x64/runner/Release` لازم است. CI این پوشه را به شکل `freelance-radar-windows-x64.zip` بسته‌بندی می‌کند.

## خروجی‌های CI (`.github/workflows/build.yml`)

Workflow با push به `main`، pull request یا اجرای دستی دو artifact بارگذاری می‌کند:

1. `freelance-radar-android-apk` — APK انتشار Android
2. `freelance-radar-windows-x64` — ZIP شامل EXE و کتابخانه‌های runtime

### دو باگ حیاتی Android که در CI اصلاح می‌شوند

پوشه‌های پلتفرم در مخزن نگه‌داری نمی‌شوند و CI آن‌ها را با `flutter create . --platforms=android` می‌سازد. فایل `android/app/src/main/AndroidManifest.xml` که تولید می‌شود دو کمبود دارد که فقط در نسخهٔ release خود را نشان می‌دهند:

| مشکل | نتیجه | اصلاح در workflow |
| --- | --- | --- |
| `android.permission.INTERNET` فقط به manifest های debug/profile اضافه می‌شود | در APK انتشار هیچ درخواست شبکه‌ای کار نمی‌کند و همهٔ منابع خطای شبکه می‌دهند | افزودن `<uses-permission android:name="android.permission.INTERNET"/>` |
| از Android 11 (API 30) به بعد package visibility محدود شده است | `url_launcher` نمی‌تواند پیوند `https` پروژه را در مرورگر باز کند | افزودن `<queries><intent><action android:name="android.intent.action.VIEW"/><data android:scheme="https"/></intent></queries>` |

مرحلهٔ **Inject INTERNET permission and https <queries> into release manifest** بلافاصله پس از ساخت پوشهٔ `android/` و پیش از `flutter build apk --release` اجرا می‌شود. این مرحله:

- idempotent است (اجرای دوباره گرهٔ تکراری نمی‌سازد؛ وجود `<queries>` موجود مثل `PROCESS_TEXT` را حفظ می‌کند)،
- سپس مرحلهٔ **Verify** با `grep` بررسی می‌کند هر دو مورد واقعاً در فایل هستند و در غیر این صورت build را با خطا متوقف می‌کند.

## تست‌ها

`flutter test` شامل:

- `test/text_utils_test.dart`: پاک‌سازی متن، تشخیص بودجه، تاریخ‌های نسبی/مطلق و تبدیل شمسی↔میلادی (شامل رفت‌وبرگشت کامل سال ۱۴۰۴)
- `test/parser_test.dart`: پارس HTML نمونهٔ هر سه سایت (کارت دسکتاپ، کارت موبایل، JSON-LD، `__NEXT_DATA__`) و رد کردن لینک‌های ناوبری
- `test/scraper_test.dart`: نگاشت خطاها (Cloudflare، آروان‌کلاد، ۴۰۴، ۴۲۹، ۵۰۰، قطع اتصال، قالب ناشناخته) با آداپتور HTTP جعلی — بدون هیچ درخواست واقعی

## نکته‌های حقوقی و نگه‌داری

- پلتفرم‌ها ممکن است ساختار HTML، مسیر آگهی‌ها یا سیاست ضدربات خود را تغییر دهند. در این حالت برنامه به‌جای دادهٔ اشتباه، خطای شفاف نشان می‌دهد؛ برای به‌روزرسانی، selectorها و الگوهای مسیر در `lib/scrapers/*_scraper.dart` را با نسخهٔ فعلی سایت هماهنگ کنید.
- رعایت شرایط استفاده و محدودیت نرخ درخواست هر وب‌سایت بر عهدهٔ کاربر است. برنامه درخواست‌ها را با تأخیر و بدون موازی‌سازی سنگین ارسال می‌کند.
- داده‌ای به سرور این پروژه ارسال نمی‌شود؛ درخواست‌ها فقط به همان سایت‌های مقصد می‌روند.

## ساخت و دریافت خروجی‌ها

گردش‌کار `.github/workflows/build.yml` («Build Flutter apps») دو خروجی می‌سازد:

| خروجی | نام artifact | محتوا |
| --- | --- | --- |
| Android | `freelance-radar-android-apk` | `app-release.apk` (با مجوز INTERNET و `<queries>` برای بازکردن پیوندها) |
| Android (لینک مستقیم) | GitHub Release با برچسب `apk-<run>` | `freelance-radar.apk` — لینک دائمی: `https://github.com/bhosein859-cell/freelance_radar/releases/latest/download/freelance-radar.apk` |
| Windows | `freelance-radar-windows-x64` | فایل zip از کل پوشهٔ `build/windows/x64/runner/Release` (شامل exe، DLLها و `data/`) |

در هر دو job پیش از build، `flutter analyze` و `flutter test` اجرا می‌شود؛ هر هشدار یا تست شکست‌خورده، گردش‌کار را متوقف می‌کند.
