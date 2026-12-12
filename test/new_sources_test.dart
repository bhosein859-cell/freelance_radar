import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:freelance_radar/models/project_model.dart';
import 'package:freelance_radar/scrapers/anjammidam_scraper.dart';
import 'package:freelance_radar/scrapers/base_scraper.dart';
import 'package:freelance_radar/scrapers/cafeprozhe_scraper.dart';
import 'package:freelance_radar/scrapers/hamiworks_scraper.dart';
import 'package:freelance_radar/scrapers/kaya_scraper.dart';
import 'package:freelance_radar/scrapers/lancerify_scraper.dart';
import 'package:freelance_radar/scrapers/parsfreelancer_scraper.dart';
import 'package:freelance_radar/scrapers/scrape_result.dart';
import 'package:freelance_radar/scrapers/support/listing_fields.dart';
import 'package:freelance_radar/scrapers/typeiran_scraper.dart';
import 'package:freelance_radar/services/aggregator_service.dart';
import 'package:freelance_radar/services/storage_service.dart';

import 'support/mock_http.dart';

/// Fixtures below are trimmed copies of the **real** markup observed on each
/// site (see the scraper doc comments): same labels, same link shapes, same
/// duplicated action links. They are not synthetic "happy path" HTML.
const String _typeiranHtml = '''
<html><body>
<div class="rows">
  <div class="row">
    <a href="/project/882355/%D8%AA%D8%A7%DB%8C%D9%BE-%D9%81%D9%88%D8%B1%DB%8C">
      <span>B</span><span>behnamalami</span><span>۴ ساعت پیش</span><span>باز</span>
      <h3>[#882355] تایپ فوری</h3>
      <p>این 2 صفحه رو لطفا به همین صورت تایپ کنید</p>
      <ul><li>2 ساعت</li><li>141</li><li>21</li></ul>
    </a>
  </div>
  <div class="row">
    <a href="/project/882341/%D8%AA%D8%A7%DB%8C%D9%BE-%D9%86%D9%88%DB%8C%D8%B3%DB%8C">
      <span>ر</span><span>رومینا زاده</span><span>۶ ساعت پیش</span><span>باز</span>
      <h3>[#882341] تایپ نویسی</h3>
      <p>سلام میخوام من رومینا هستم پروژه هاتون و به من بسپارید زود براتون انجام میدم</p>
      <ul><li>1 روز و 2 ساعت</li><li>32</li><li>0</li></ul>
    </a>
  </div>
</div>
</body></html>
''';

const String _cafeprozheHtml = '''
<html><body>
<div class="list">
  <div class="project-box">
    <h2><a href="/project/21772/%D8%AA%D8%AD%D9%84%DB%8C%D9%84-%DA%A9%D8%A7%D9%85%D9%BE%D9%88%D8%B2%DB%8C%D8%AA">تحلیل کامپوزیت</a></h2>
    <span>انتشار 17 ساعت پیش</span>
    <p>سلام، وقت بخیر. برای یک سازه کامپوزیت نیاز به تحلیل دارم.</p>
    <div>
      <a href="/project/suggestion/create/21772">ثبت پیشنهاد</a>
      <a href="/project/21772/%D8%AA%D8%AD%D9%84%DB%8C%D9%84-%DA%A9%D8%A7%D9%85%D9%BE%D9%88%D8%B2%DB%8C%D8%AA">مشاهده پروژه</a>
    </div>
    <span>مهارت‌ها</span>
    <a href="/projects?skills=760">آباکوس (Abaqus)</a>
    <a href="/projects?skills=2018">سالیدورک (SolidWorks)</a>
    <ul>
      <li>زمان پیشنهادی 30 روز</li>
      <li>بودجه 5,000,000 تومان</li>
      <li>1 پیشنهاد</li>
    </ul>
  </div>
  <div class="project-box">
    <h2><a href="/project/21770/121543-%D9%85%D8%A7%DA%A9%D8%B3%D9%88%D9%84">121543 - ماکسول</a></h2>
    <span>انتشار 21 ساعت پیش</span>
    <p>یک درایو برای راه اندازی موتور القایی خطی نیاز دارم.</p>
    <div><a href="/project/suggestion/create/21770">ثبت پیشنهاد</a></div>
    <ul>
      <li>زمان پیشنهادی 4 روز</li>
      <li>بودجه 1,000,000 تومان</li>
      <li>75 پیشنهاد</li>
    </ul>
  </div>
</div>
</body></html>
''';

const String _lancerifyHtml = '''
<html><body>
<div class="cards">
  <div class="card">
    <span>1 روز پیش</span><span>ویژه</span><span>فوری</span>
    <h2><a href="/project/%D8%A7%D8%AD%D8%B1%D8%A7%D8%B2-%D9%87%D9%88%DB%8C%D8%AA-vtmarkets-20625">احراز هویت بروکر vtmarkets و پراپ</a></h2>
    <p>نیازمند مدارک جهت احراز هویت در بروکر vtmarkets و پراپ ftmo هستم.</p>
    <a href="/projects/account-verification">Account verification</a>
    <a href="/projects/verifypro">خدمات احراز هویت</a>
    <span>بودجه</span><strong>25,000,000 تومان</strong>
    <span>مهلت تحویل</span><strong>5 روز</strong>
    <span>پیشنهادها</span><strong>1 نفر</strong>
    <a href="/project/%D8%A7%D8%AD%D8%B1%D8%A7%D8%B2-%D9%87%D9%88%DB%8C%D8%AA-vtmarkets-20625">ارسال پیشنهاد</a>
  </div>
  <div class="card">
    <span>9 روز پیش</span><span>فوری</span>
    <h2><a href="/project/%D9%88%D8%B1%DB%8C%D9%81%D8%A7%DB%8C%DB%8C-20587">وریفایی در سایت خارجی</a></h2>
    <p>اکانتم در بای بیت نیاز به بانک استیت منت داره، سه ماه گذشته، کشور قطر</p>
    <a href="/projects/verifypro">خدمات احراز هویت</a>
    <span>بودجه</span><strong>6,000,000 تومان</strong>
    <span>مهلت تحویل</span><strong>2 روز</strong>
    <span>پیشنهادها</span><strong>3 نفر</strong>
  </div>
</div>
</body></html>
''';

const String _parsfreelancerHtml = '''
<html><body>
<div class="list">
  <div class="item">
    <span>3 روز پیش</span>
    <h3><a href="/project/%D8%AE%DB%8C%D8%B1%DB%8C%D9%87-%DA%A9%D8%B1%DB%8C%D9%85%D8%A7%D9%86">طراحی سایت خیریه کریمان</a></h3>
    <p>طراحی و پیاده‌سازی سایت خیریه با امکان پرداخت آنلاین.</p>
    <a href="/projects/webcraftpro">طراحی سایت</a>
    <span>بودجه</span><strong>500,000 تومان</strong>
    <span>مهلت تحویل</span><strong>27 روز</strong>
    <span>پیشنهادها</span><strong>0 نفر</strong>
  </div>
</div>
</body></html>
''';

const String _anjammidamHtml = '''
<html><body>
<div class="gigs">
  <div class="gig">
    <a href="/kareh/mohammad-yaghvhian/%D9%88%DB%8C%D8%AF%DB%8C%D9%88-%D8%B5%D9%88%D8%B1%D8%AA/107278?ajm-data=hpvip">
      <img alt="ویدیو-صورت-حرفه" src="/media/thumb.jpg">
      من میتونم ویدیو های شما رو به صورت حرفه ای با جزییات درخواستی شما تدوین کنم
      100 هزار تومان
    </a>
    <a href="/mohammad-yaghvhian">mohammad-yaghvhian</a>
  </div>
  <div class="gig">
    <a href="/kareh/hossein.rasouli.app/%D8%A7%D9%BE%D9%84%DB%8C%DA%A9%DB%8C%D8%B4%D9%86/195346">
      من میتونم اپلیکیشن اندروید و ios بسازم
      از 3 میلیون تومان
    </a>
    <a href="/hossein.rasouli.app">hossein.rasouli.app</a>
  </div>
</div>
</body></html>
''';

const String _kayaHtml = '''
<html><body>
<div id="__next"><div>در حال بارگذاری</div></div>
<h2>پروژه برای نمایش وجود ندارد</h2>
</body></html>
''';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('ListingFields', () {
    test('reads the labelled budget, not the first number of the card', () {
      final text = 'مهلت تحویل 5 روز بودجه 25,000,000 تومان پیشنهادها 1 نفر';
      expect(ListingFields.budget(text), contains('25,000,000'));
      expect(ListingFields.budget('هیچ مبلغی اینجا نیست'), isNull);
    });

    test('reads the proposal count but never the deadline', () {
      expect(ListingFields.proposalCount('پیشنهادها 3 نفر'), 3);
      expect(ListingFields.proposalCount('0 پیشنهاد'), 0);
      expect(ListingFields.proposalCount('زمان پیشنهادی 30 روز'), isNull);
    });

    test('parses relative publish times and deadlines separately', () {
      final now = DateTime(2026, 12, 11, 12);
      final posted = ListingFields.postedAt('انتشار 17 ساعت پیش', now: now);
      expect(posted, isNotNull);
      expect(now.difference(posted!).inHours, 17);
      expect(ListingFields.deadline('زمان پیشنهادی 4 روز'), '4 روز');
      expect(ListingFields.deadline('۵ روز'), isNull);
    });
  });

  group('Typeiran scraper', () {
    final scraper = TypeiranScraper();

    test('accepts only /project/<id> detail links', () {
      expect(scraper.isProjectUrl('https://typeiran.com/project/882355/تایپ-فوری'), isTrue);
      expect(scraper.isProjectUrl('https://typeiran.com/projects'), isFalse);
      expect(scraper.isProjectUrl('https://typeiran.com/project'), isFalse);
      expect(scraper.isProjectUrl('https://example.com/project/882355/x'), isFalse);
    });

    test('uses the real keyword parameter', () {
      expect(scraper.keywordParameter, 'keyword');
      expect(
        scraper.buildListingUrls(keyword: 'تایپ').single,
        'https://typeiran.com/projects?keyword=%D8%AA%D8%A7%DB%8C%D9%BE',
      );
    });

    test('parses both rows with ids, titles, snippets and times', () {
      final projects = scraper.parse(_typeiranHtml, 'https://typeiran.com/projects');
      expect(projects, hasLength(2));
      final first = projects.firstWhere((p) => p.url.contains('882355'));
      expect(first.title, 'تایپ فوری', reason: 'taken from the row heading, not the snippet');
      expect(first.description, isNot(contains('تایپ فوری')));
      expect(first.postedAt, isNotNull);
      expect(first.proposalCount, isNull, reason: 'the row only lists views/counts');
      expect(first.sourceKey, 'typeiran');
    });
  });

  group('CafeProzhe scraper', () {
    final scraper = CafeProzheScraper();

    test('rejects the proposal action and category links', () {
      expect(scraper.isProjectUrl('https://app.cafeprozhe.com/project/21772/تحلیل'), isTrue);
      expect(scraper.isProjectUrl('https://app.cafeprozhe.com/project/21772'), isTrue);
      expect(
        scraper.isProjectUrl('https://app.cafeprozhe.com/project/suggestion/create/21772'),
        isFalse,
      );
      expect(scraper.isProjectUrl('https://app.cafeprozhe.com/projects?skills=379'), isFalse);
      expect(scraper.isProjectUrl('https://app.cafeprozhe.com/profile/user32360'), isFalse);
    });

    test('parses budget, deadline, proposals and skills from the real labels', () {
      final projects = scraper.parse(_cafeprozheHtml, 'https://app.cafeprozhe.com/projects');
      expect(projects, hasLength(2));

      final composite = projects.firstWhere((p) => p.url.contains('21772'));
      expect(composite.title, 'تحلیل کامپوزیت');
      expect(composite.budget, contains('5,000,000'));
      expect(composite.proposalCount, 1);
      expect(composite.skills, contains('آباکوس (Abaqus)'));
      expect(composite.postedAt, isNotNull);
      expect(composite.description, contains('تحلیل دارم'));

      final maxwell = projects.firstWhere((p) => p.url.contains('21770'));
      expect(maxwell.title, 'ماکسول', reason: 'the «121543 -» employer code is stripped');
      expect(maxwell.budget, contains('1,000,000'));
      expect(maxwell.proposalCount, 75);
    });

    test('does not search server side (no documented GET parameter)', () {
      expect(scraper.supportsServerSearch, isFalse);
      expect(
        scraper.buildListingUrls(keyword: 'پایتون').single,
        'https://app.cafeprozhe.com/projects',
      );
    });
  });

  group('Lancerify scraper', () {
    final scraper = LancerifyScraper();

    test('accepts slug-id details only', () {
      expect(scraper.isProjectUrl('https://lancerify.com/project/ساخت-ویدیو-با-متن-20626'), isTrue);
      expect(scraper.isProjectUrl('https://lancerify.com/projects/account-verification'), isFalse);
      expect(scraper.isProjectUrl('https://lancerify.com/project/post-project'), isFalse);
      expect(scraper.projectId('https://lancerify.com/project/ساخت-ویدیو-با-متن-20626'), '20626');
    });

    test('parses cards without duplicating the «ارسال پیشنهاد» link', () {
      final projects = scraper.parse(_lancerifyHtml, 'https://lancerify.com/search-projects');
      expect(projects, hasLength(2));

      final verification = projects.firstWhere((p) => p.url.contains('20625'));
      expect(verification.title, 'احراز هویت بروکر vtmarkets و پراپ');
      expect(verification.budget, contains('25,000,000'));
      expect(verification.proposalCount, 1);
      expect(verification.skills, contains('Account verification'));
      expect(verification.postedAt, isNotNull);

      final second = projects.firstWhere((p) => p.url.contains('20587'));
      expect(second.proposalCount, 3);
      expect(second.budget, contains('6,000,000'));
      expect(second.description, contains('بانک استیت'));
    });
  });

  group('ParsFreelancer scraper', () {
    final scraper = ParsFreelancerScraper();

    test('uses the working parsfl.ir listing and slug details', () {
      expect(scraper.seedUrls.single, 'https://parsfl.ir/search-projects');
      expect(scraper.isProjectUrl('https://parsfl.ir/project/khairiyeh'), isTrue);
      expect(scraper.isProjectUrl('https://parsfl.ir/project-cat/web'), isFalse);
      expect(scraper.isProjectUrl('https://parsfl.ir/freelancer'), isFalse);
      expect(scraper.isProjectUrl('https://parsfl.ir/Proposal/Create/1'), isFalse);
    });

    test('parses the Getlancer card shape', () {
      final projects = scraper.parse(_parsfreelancerHtml, 'https://parsfl.ir/search-projects');
      expect(projects, hasLength(1));
      expect(projects.single.title, 'طراحی سایت خیریه کریمان');
      expect(projects.single.budget, contains('500,000'));
      expect(projects.single.proposalCount, 0);
    });
  });

  group('Anjammidam scraper', () {
    final scraper = AnjammidamScraper();

    test('accepts kareh details only', () {
      expect(
        scraper.isKarehUrl('https://anjammidam.com/kareh/mohammad-yaghvhian/%D9%88%DB%8C%D8%AF%DB%8C%D9%88/107278'),
        isTrue,
      );
      expect(scraper.isKarehUrl('https://anjammidam.com/kareh/special-list'), isFalse);
      expect(scraper.isKarehUrl('https://anjammidam.com/category/programming-tech'), isFalse);
      expect(scraper.isKarehUrl('https://anjammidam.com/looking-for-freelancer'), isFalse);
    });

    test('parses services with their price and seller, never inventing projects', () {
      final projects = scraper.parse(_anjammidamHtml, 'https://anjammidam.com/kareh/special-list');
      expect(projects, hasLength(2));

      final video = projects.firstWhere((p) => p.url.contains('107278'));
      expect(video.title, contains('ویدیو'));
      expect(video.budget, contains('100'));
      expect(video.skills, contains('mohammad yaghvhian'));

      final app = projects.firstWhere((p) => p.url.contains('195346'));
      expect(app.budget, contains('3 میلیون'));
    });
  });

  group('Kaya and HamiWorks', () {
    test('Kaya reports the JavaScript-only listing instead of faking an empty one', () async {
      final adapter = CannedHttpAdapter(<String, MockResponse>{
        'https://kaya.ir/projects': const MockResponse(body: _kayaHtml),
      });
      final scraper = KayaScraper(
        client: dioWith(const <String, MockResponse>{}, adapter: adapter),
        maxAttempts: 1,
        minInterval: Duration.zero,
      );
      final result = await scraper.fetch();

      expect(result.status, ScrapeStatus.unavailable);
      expect(result.projects, isEmpty);
      expect(result.errorMessage, contains('جاوااسکریپت'));
      expect(adapter.requests, hasLength(1), reason: 'a known JS listing is not retried');
    });

    test('HamiWorks never parses a hijacked domain', () async {
      final adapter = CannedHttpAdapter(<String, MockResponse>{
        'https://hamiworks.com/projects/search-projects': const MockResponse(
          body: '<html><body>COMBO88 gambling</body></html>',
        ),
      });
      final scraper = HamiWorksScraper(
        client: dioWith(const <String, MockResponse>{}, adapter: adapter),
        maxAttempts: 1,
        minInterval: Duration.zero,
      );
      final result = await scraper.fetch();

      expect(result.status, ScrapeStatus.unavailable);
      expect(result.projects, isEmpty);
      expect(result.errorMessage, contains('غیرفعال'));
    });
  });

  group('BaseScraper redirect guard', () {
    test('a foreign redirect is reported as unavailable, never parsed', () {
      expect(
        isForeignRedirect(
          Uri.parse('https://hamiworks.com/projects/search-projects'),
          Uri.parse('https://www.ludochess.com/jester_eng/jester_eng.html'),
        ),
        isTrue,
      );
      expect(
        isForeignRedirect(
          Uri.parse('https://parsfl.ir/search-projects'),
          Uri.parse('https://www.parsfl.ir/search-projects?page=1'),
        ),
        isFalse,
      );
      expect(
        isForeignRedirect(
          Uri.parse('https://example.com/x'),
          Uri.parse('https://example.com/y'),
        ),
        isFalse,
      );
    });
  });

  group('Aggregator wiring', () {
    test('ships all ten sources and keeps the original three first', () {
      final aggregator = AggregatorService();
      expect(
        aggregator.availablePlatforms.take(3).toList(growable: false),
        <String>['کارلنسر', 'پونیشا', 'پارس‌کدرز'],
      );
      expect(
        aggregator.availableKeys,
        containsAll(<String>[
          'lancerify',
          'parsfreelancer',
          'typeiran',
          'cafeprozhe',
          'anjammidam',
          'kaya',
          'hamiworks',
        ]),
      );
    });

    test('every scraper exposes a unique source key and a real listing URL', () {
      final aggregator = AggregatorService();
      expect(aggregator.availableKeys.toSet(), hasLength(aggregator.availableKeys.length));
      for (final scraper in aggregator.scrapers) {
        expect(scraper.seedUrls, isNotEmpty, reason: '${scraper.sourceKey} has no seed URL');
        for (final url in scraper.seedUrls) {
          expect(Uri.tryParse(url)?.host, isNotEmpty, reason: url);
        }
      }
    });

    test('platform defaults cover the new sources and keep HamiWorks off', () async {
      expect(
        StorageService.defaultPlatforms,
        containsAll(<String>[
          'لنسریفای',
          'پارس‌فریلنسر',
          'تایپیران',
          'کافه پروژه',
          'انجام میدم',
          'کایا',
        ]),
      );
      expect(StorageService.defaultPlatforms, isNot(contains('حامی‌ورکس')));
      final platforms = await StorageService().loadPlatforms();
      expect(platforms['حامی‌ورکس'], isFalse);
      expect(platforms['لنسریفای'], isTrue);
    });
  });
}
