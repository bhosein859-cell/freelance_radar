import 'package:flutter_test/flutter_test.dart';

import 'package:freelance_radar/models/project_model.dart';
import 'package:freelance_radar/scrapers/karlancer_scraper.dart';
import 'package:freelance_radar/scrapers/parscoders_scraper.dart';
import 'package:freelance_radar/scrapers/ponisha_scraper.dart';

/// Fixture driven tests: every HTML sample imitates markup the real sites
/// have produced (desktop cards, mobile cards, JSON-LD, `__NEXT_DATA__`).
void main() {
  group('Karlancer parse', () {
    final html = _karlancerHtml;
    late List<FreelanceProject> projects;
    // Parsed in setUpAll, not at group level: an exception during suite load is
    // reported as "Failed to load" with no diagnosable message.
    setUpAll(() {
      projects = KarlancerScraper().parse(html, 'https://www.karlancer.com/search');
    });

    test('finds cards, JSON-LD entries and __NEXT_DATA__ entries exactly once', () {
      final urls = projects.map((project) => project.url).toList();
      expect(urls, hasLength(projects.length));
      expect(projects.length, greaterThanOrEqualTo(5));
      // Duplicates across strategies are collapsed by URL.
      expect(urls.toSet().length, urls.length);
    });

    test('never returns navigation links as projects', () {
      expect(projects.any((project) => project.url.endsWith('/search')), isFalse);
      expect(projects.any((project) => project.title == 'همه پروژه‌ها'), isFalse);
    });

    test('parses budget, date, skills and id from the visible card', () {
      final logo = projects.firstWhere(
        (project) => project.title.contains('لوگو'),
      );
      expect(logo.sourceKey, 'karlancer');
      expect(logo.sourceName, 'کارلنسر');
      expect(logo.budget, isNotNull);
      expect(logo.budget, contains('تومان'));
      expect(logo.postedAt, isNotNull);
      expect(logo.skills, isNotEmpty);
      expect(logo.description, contains('لوگو'));
    });

    test('uses the JSON-LD entry when only structured data is available', () {
      final item = projects.firstWhere(
        (project) => project.url.contains('w1870720e60r'),
        orElse: () => throw StateError('structured entry missing'),
      );
      expect(item.title, contains('تولید محتوا'));
      expect(item.budget, isNotNull);
    });

    test('uses __NEXT_DATA__ when the card markup is absent', () {
      final item = projects.firstWhere(
        (project) => project.url.contains('74853wee9823'),
        orElse: () => throw StateError('next data entry missing'),
      );
      expect(item.title, contains('اسلایدر'));
      expect(item.skills, contains('فتوشاپ'));
      expect(item.proposalCount, 7);
    });

    test('every project has a stable, source prefixed id', () {
      for (final project in projects) {
        expect(project.id, startsWith('karlancer_'));
        expect(project.url, startsWith('https://www.karlancer.com/projects/'));
      }
    });
  });

  group('Ponisha parse', () {
    late List<FreelanceProject> projects;
    // Parsed in setUpAll, not at group level: an exception during suite
    // load is reported as "Failed to load" with no diagnosable message.
    setUpAll(() {
      projects = PonishaScraper().parse(_ponishaHtml, 'https://ponisha.ir/search/projects');
    });

    test('finds every distinct project id once', () {
      expect(projects, hasLength(3));
      final ids = projects.map((project) => project.url).toSet();
      expect(ids, hasLength(3));
    });

    test('parses relative dates, budgets and proposals', () {
      final links = projects.firstWhere((project) => project.url.contains('/project/153894/'));
      expect(links.title, contains('لینک سازی'));
      expect(links.budget, isNotNull);
      expect(links.postedAt, isNotNull);
      expect(links.proposalCount, 12);
      expect(links.skills, isNotEmpty);
    });

    test('handles the mobile-only card variant', () {
      final app = projects.firstWhere((project) => project.url.contains('/project/190001/'));
      expect(app.title, contains('اپلیکیشن'));
      expect(app.budget, contains('تومان'));
    });

    test('ignores pagination links', () {
      expect(projects.any((project) => project.url.contains('page=2')), isFalse);
    });
  });

  group('Parscoders parse', () {
    late List<FreelanceProject> projects;
    // Parsed in setUpAll, not at group level: an exception during suite
    // load is reported as "Failed to load" with no diagnosable message.
    setUpAll(() {
      projects = ParscodersScraper().parse(_parscodersHtml, 'https://parscoders.com/');
    });

    test('finds projects and skips skill listing pages', () {
      expect(projects, hasLength(2));
      expect(projects.any((project) => project.url.contains('/project/skills/')), isFalse);
    });

    test('extracts hashtag skills and budget', () {
      final bot = projects.firstWhere((project) => project.url.contains('/project/615737/'));
      expect(bot.title, contains('ربات تلگرام'));
      expect(bot.skills, isNotEmpty);
      expect(bot.budget, isNotNull);
      expect(bot.postedAt, isNotNull);
      expect(bot.proposalCount, 21);
    });

    test('falls back to the slug when the anchor text is a bare code', () {
      final python = projects.firstWhere((project) => project.url.contains('/project/615785/'));
      expect(python.title.toLowerCase(), contains('پایتون'));
    });
  });

  group('Cross-source hygiene', () {
    test('no project is ever produced from an empty body', () {
      final scrapers = <Object>[KarlancerScraper(), PonishaScraper(), ParscodersScraper()];
      for (final scraper in scrapers) {
        List<FreelanceProject> Function() run;
        if (scraper is KarlancerScraper) {
          run = () => scraper.parse('', 'https://www.karlancer.com/search');
        } else if (scraper is PonishaScraper) {
          run = () => scraper.parse('', 'https://ponisha.ir/search/projects');
        } else {
          run = () => (scraper as ParscodersScraper).parse('', 'https://parscoders.com/');
        }
        expect(run, throwsA(anything));
      }
    });
  });
}

const String _karlancerHtml = '''
<!DOCTYPE html>
<html lang="fa" dir="rtl">
<head>
  <meta charset="utf-8">
  <title>جست‌وجوی پروژه ها | کارلنسر</title>
  <script type="application/ld+json">
  {"@context":"https://schema.org","@type":"ItemList","itemListElement":[
    {"@type":"ListItem","position":1,"item":{"@type":"Product","name":"تولید محتوا برای وبسایت فروشگاهی","url":"https://www.karlancer.com/projects/تولید-محتوا-برای-وبسایت-فروشگاهی-w1870720e60r","description":"نوشتن ده مقاله سئو شده درباره محصولات فروشگاه","offers":{"@type":"Offer","price":"2000000","priceCurrency":"IRT"}}}
  ]}
  </script>
  <script id="__NEXT_DATA__" type="application/json">
  {"props":{"pageProps":{"projects":[
    {"id":99887,"title":"طراحی اسلایدر و بنر فروشگاهی","url":"https://www.karlancer.com/projects/طراحی-اسلایدر-بنر-فروشگاهی-74853wee9823","budget":{"min":800000,"max":2500000},"created_at":"2025-12-09T10:15:00Z","skills":["فتوشاپ","طراحی بنر"],"proposals_count":7}
  ]}}}
  </script>
</head>
<body>
  <nav><a href="/search">همه پروژه‌ها</a><a href="/projects">پروژه‌ها</a></nav>
  <main>
    <h1>پروژه‌های باز</h1>
    <div class="projects-list">
      <article class="project-card">
        <a href="/projects/طراحی-لوگو-هویت-بصری-206e1455o675">
          <h3 class="project-title">طراحی لوگو و هویت بصری</h3>
        </a>
        <p class="project-description">نیاز به طراحی لوگو و ست اداری برای شرکت نوپا داریم؛ تحویل فایل لایه باز الزامی است.</p>
        <div class="project-budget">بودجه: بین ۸۰۰,۰۰۰ تا ۲,۵۰۰,۰۰۰ تومان</div>
        <time class="project-date" datetime="2025-12-10T08:30:00Z">دوشنبه ۱۰ آذر ۱۴۰۴</time>
        <span class="project-proposals">۵ پیشنهاد</span>
        <div class="tags"><span class="skill">#طراحی_لوگو</span><span class="skill">#ایلوستریتور</span></div>
      </article>
      <div class="card">
        <a href="https://www.karlancer.com/projects/ورود-داده-وردپرس-1e82r00m983w"><h3>ورود داده و ساخت ۷۱۳ صفحه در وردپرس</h3></a>
        <p>درج اطلاعات محصولات در وردپرس با ساختار مشخص و لینک‌دهی داخلی.</p>
        <div class="budget">۴,۵۰۰,۰۰۰ تا ۹,۰۰۰,۰۰۰ تومان</div>
        <time datetime="2025-12-11T06:00:00Z"></time>
      </div>
      <div class="card">
        <a href="/search?skill=logo">جست‌وجوی مهارت لوگو</a>
      </div>
      <div class="card">
        <a href="/projects/2w6o0mr348ne">بهینه سازی وبسایت فروشگاهی مارکت پلیس</a>
      </div>
    </div>
  </main>
  <footer><a href="/about">درباره ما</a><a href="/contact">تماس</a></footer>
</body>
</html>
''';

const String _ponishaHtml = '''
<!DOCTYPE html>
<html lang="fa" dir="rtl">
<head><meta charset="utf-8"><title>پروژه‌ها | پونیشا</title></head>
<body>
<div id="app">
  <div class="project-card">
    <a class="project-title" href="/project/153894/link-building-seo/لینک-سازی-در-سایت-های-انگلیسی">
      لینک سازی در سایت های انگلیسی
    </a>
    <div class="project-description">نیاز به لینک سازی منظم و روزانه در سایت های مختلف انگلیسی داریم.</div>
    <div class="project-budget">بودجه: ۱٬۲۰۰٬۰۰۰ تومان</div>
    <div class="project-date">۳ ساعت پیش</div>
    <span class="project-proposals">۱۲ پیشنهاد</span>
    <div class="skills"><span class="tag">سئو</span><span class="tag">لینک سازی</span></div>
  </div>
  <div class="card project">
    <h3><a href="https://ponisha.ir/project/177168/فتوشاپ-برنامه-نویسی-تحت-وب/لینک-سازی-و-بارگزاری-محتوای-فروشگاه">
      لینک سازی و بارگزاری محتوای فروشگاه
    </a></h3>
    <p>یک قالب آماده وبسایت خریداری شده که نیاز به تکمیل صفحات و محصولات دارد.</p>
    <div class="budget">مبلغ قابل مذاکره</div>
    <time datetime="2025-12-08T12:00:00Z">۲ روز پیش</time>
  </div>
  <div class="mobile-only">
    <a href="/project/190001/طراحی-و-توسعه-اپلیکیشن-فروشگاهی">طراحی و توسعه اپلیکیشن فروشگاهی</a>
    <span class="date">امروز</span>
    <span class="budget">۵۰,۰۰۰,۰۰۰ تا ۹۰,۰۰۰,۰۰۰ تومان</span>
  </div>
  <ul class="pagination"><li><a href="/search/projects?page=2">۲</a></li></ul>
</div>
</body>
</html>
''';

const String _parscodersHtml = '''
<!DOCTYPE html>
<html lang="fa" dir="rtl">
<head><meta charset="utf-8"><title>پارس‌کدرز</title></head>
<body>
<header><a href="/">خانه</a><a href="/project/skills/python">پروژه‌های پایتون</a></header>
<div class="list-group">
  <div class="list-group-item project-item">
    <a href="/project/615737/طراحی-ربات-تلگرامی-برای-جمع-آوری-کانال-ها">
      طراحی ربات تلگرامی برای جمع آوری و مدیریت کانال ها
    </a>
    <p class="description">به یک برنامه‌نویس مسلط به Telegram API برای ساخت ربات مدیریت کانال نیاز داریم.</p>
    <span class="tags">#telegram_bot #python #php</span>
    <span class="budget">حداقل ۴۵,۰۰۰,۰۰۰ تومان</span>
    <span class="time">چهار روز پیش</span>
    <span class="proposals">۲۱ پیشنهاد</span>
  </div>
  <div class="list-group-item">
    <a href="https://parscoders.com/project/615785/پایتون-116941">پایتون-116941</a>
    <div class="text-muted">کد پروژه: 116941</div>
    <span class="tags">#هوش_مصنوعی #پایتون</span>
  </div>
</div>
<footer><a href="/project/skills/website-design">طراحی وب سایت</a></footer>
</body>
</html>
''';
