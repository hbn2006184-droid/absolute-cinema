import 'dart:async';
import 'dart:io' show Platform;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart' hide Title;

import '../core/place.dart';
import '../core/theme.dart';
import '../data/account_client.dart';
import '../data/grouping.dart';
import '../data/letterboxd_client.dart';
import '../data/models.dart';
import '../data/store.dart';
import '../state/app_state.dart';
import '../state/bells.dart';
import '../state/health.dart';
import '../state/prefs.dart';
import '../state/updates.dart';
import 'account_page.dart';
import 'arrange_dialogs.dart';
import 'census_page.dart';
import 'first_run.dart';
import 'link_page.dart';
import 'login_page.dart';
import 'missing_page.dart';
import 'logo.dart';
import 'motion.dart';
import 'open.dart';
import 'phone.dart';
import 'player_host.dart' show subtitleStyle;
import 'widgets.dart';
import 'window.dart';

enum SettingsTab {
  account('الحساب'),
  source('الاشتراك'),
  display('العرض'),
  playback('التشغيل'),
  subtitles('الترجمة'),
  content('المحتوى'),
  letterboxd('Letterboxd'),
  stats('الإحصائيات'),
  about('حول البرنامج');

  const SettingsTab(this.label);
  final String label;
}

/// One line of the settings.
class _Row {
  const _Row(this.title, this.note, this.control);
  final String title, note;
  final Widget control;
}

class _Group {
  const _Group(this.title, this.rows, {this.note = '', this.top});
  final String title, note;
  final List<_Row> rows;

  /// Shown above the rows, in the same box.
  final Widget? top;
}

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, this.start = SettingsTab.account, this.open = false, this.onBack});

  /// On a phone: starts inside [start] instead of at the list of sections.
  final bool open;
  final VoidCallback? onBack;
  final SettingsTab start;
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late SettingsTab _tab = widget.start;
  int _taps = 0;
  late bool _inside = widget.open;
  String _find = '';
  Health? _health;
  bool _checking = false;
  DateTime? _checkedAt;

  AppState get _s => AppScope.read(context);

  Future<void> _check() async {
    if (_checking) return;
    setState(() {
      _checking = true;
      _health = null;
    });
    try {
      await for (final h in checkHealth(_s)) {
        if (!mounted) return;
        setState(() => _health = h);
      }
    } finally {
      if (mounted) {
        setState(() {
          _checking = false;
          _checkedAt = DateTime.now();
        });
      }
    }
  }

  Future<bool> _sure(String title, String text, String yes) async =>
      await showDialog<bool>(
        context: context,
        builder: (d) => AlertDialog(
          title: Text(title),
          content: Text(text, style: const TextStyle(height: 1.7)),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('لا')),
            Btn(yes, () => Navigator.pop(d, true), height: 44),
          ],
        ),
      ) ??
      false;

  // Controls

  Widget _flag(String title, Flag f, {VoidCallback? then}) {
    final on = _s.prefs.on(f);
    return Semantics(
      label: title,
      child: Switch(
        value: on,
        activeTrackColor: C.red,
        activeThumbColor: Colors.white,
        inactiveTrackColor: Colors.transparent,
        inactiveThumbColor: C.muted,
        onChanged: (v) {
          _s.prefs.set(f, v);
          then?.call();
        },
      ),
    );
  }

  Widget _pick(String title, Pick p, {void Function(String)? then}) => DropPill<String>(
      name: '',
      value: _s.prefs.get(p),
      options: p.options,
      onPick: (v) => then == null ? _s.prefs.choose(p, v) : then(v));

  Widget _do(String text, VoidCallback? on, {bool danger = false}) =>
      Btn(text, on, tone: danger ? Tone.danger : Tone.quiet, height: 44);

  Widget _open(String title, VoidCallback on) =>
      IconButton(tooltip: title, onPressed: on, icon: const Icon(Icons.chevron_right_rounded, color: C.muted));

  Widget _say(String text, {Color color = C.text, bool ltr = false}) => Text(text,
      textDirection: ltr ? TextDirection.ltr : null,
      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500, color: color));

  // Sections

  List<_Group> _groups(AppState s, SettingsTab tab) => switch (tab) {
        SettingsTab.account => _account(s),
        SettingsTab.source => _source(s),
        SettingsTab.display => [
            _Group('الصفحات', [
              _Row('أول صفحة من تفتح البرنامج', '', _pick('أول صفحة', Pick.startPage)),
              _Row('حركة فتح البرنامج', '', _flag('حركة فتح البرنامج', Flag.intro)),
              _Row('حجم البوسترات', '', _pick('حجم البوسترات', Pick.posterSize)),
            ]),
            _Group('الرئيسية', [
              _Row('ترتيب الصفوف', 'اسحب الصف حتى تغير مكانه أو تخفيه',
                  _open('ترتيب الصفوف', () => showRowSettings(context))),
              _Row('البنر الكبير', 'أفلام ومسلسلات رائجة فوق الصفحة', _flag('البنر الكبير', Flag.hero)),
              _Row('أرقام الأفلام الرائجة', '', _flag('أرقام الأفلام الرائجة', Flag.ranks)),
              _Row('اللي موجود باشتراكك بس', 'يخفي أي فلم ما تكدر تشغله',
                  _flag('اللي موجود باشتراكك بس', Flag.onlyMine)),
            ]),
            _Group('المباشر', [
              _Row('أول قسم يطلع بالمباشر', 'القنوات اللي تشوفها من تفتح تبويب مباشر',
                  _pick('أول قسم', Pick.liveStart)),
              _Row('شوهد مؤخراً', '', _flag('شوهد مؤخراً', Flag.liveRecents)),
              _Row('كل القنوات', 'قائمة وحدة بكل قنواتك', _flag('كل القنوات', Flag.liveAll)),
            ]),
          ],
        SettingsTab.playback => [
            _Group('الصوت والصورة', [
              _Row('لغة الصوت', 'إذا الفلم بيه أكثر من لغة', _pick('لغة الصوت', Pick.audioLang)),
              _Row('قياس الصورة', 'تكدر تغيره من المشغل بأي وقت', _pick('قياس الصورة', Pick.fit)),
            ]),
            _Group('إذا أكو أكثر من نسخة', [
              _Row('اختيار النسخة تلقائي', 'حسب الخيارات جوه، وإذا طفيته يسألك كل مرة',
                  _flag('اختيار النسخة تلقائي', Flag.autoVersion)),
              _Row('أعلى جودة', 'للأفلام والقنوات', _pick('أعلى جودة', Pick.quality)),
              _Row('مترجم لو مدبلج', '', _pick('مترجم لو مدبلج', Pick.version)),
              _Row('نقل تلقائي إذا البث كطع', 'يجرب نسخة ثانية لوحده', _flag('نقل تلقائي', Flag.failover)),
            ]),
            if (s.street.can)
              _Group('الشارع', [
                _Row('تنبيه دخول الأصدقاء', 'سطر صغير بالزاوية من واحد يدخل للصالة', _flag('تنبيه دخول الأصدقاء', Flag.arrivals)),
              ]),
            if (Platform.isWindows)
              _Group('Discord', [
                _Row('اعرض شنو جاي أشوف', 'يطلع تحت اسمك بـ\u2066Discord\u2069 اسم الفلم وبوستره ووين وصلت، وبدون أي شي عن اشتراكك',
                    _flag('اعرض شنو جاي أشوف', Flag.discord)),
              ]),
            _Group('إكمال المشاهدة', [
              _Row('تشغيل بضغطة وحدة', 'من صف إكمال المشاهدة يشتغل مباشرة', _flag('تشغيل بضغطة وحدة', Flag.oneTap)),
              _Row('نفس مكان التوقف لكل النسخ', 'إذا بديت FHD وكملت 4K، يكمل من نفس الدقيقة',
                  _flag('نفس مكان التوقف', Flag.sharePlace)),
            ]),
            _Group('المسلسلات', [
              _Row('الحلقة التالية تلقائي', '', _flag('الحلقة التالية تلقائي', Flag.autoNext)),
              _Row('زر تخطي المقدمة', 'يطلع إذا الملف نفسه معلّم وقت المقدمة', _flag('زر تخطي المقدمة', Flag.skipButton)),
              _Row('تخطي المقدمة لوحده', '', _flag('تخطي المقدمة لوحده', Flag.autoSkip)),
              if (Bells.here)
                _Row(
                    'إشعارات الحلقات الجديدة',
                    s.bells.on && s.bells.allowed == false
                        ? 'التلفون مانعها، شغّلها من هنا'
                        : 'تجيك من تنزل حلقة باشتراكك، حتى والتطبيق مسدود. ومن صفحة المسلسل تكدر تطفي جرسه وحده',
                    Semantics(
                      label: 'إشعارات الحلقات الجديدة',
                      child: Switch(
                        value: s.bells.on && s.bells.allowed != false,
                        activeTrackColor: C.red,
                        activeThumbColor: Colors.white,
                        inactiveTrackColor: Colors.transparent,
                        inactiveThumbColor: C.muted,
                        onChanged: (v) => unawaited(s.bells.turn(v)),
                      ),
                    )),
            ]),
          ],
        SettingsTab.subtitles => [
            _Group('شكل الترجمة', [
              _Row('الحجم', '', _pick('الحجم', Pick.subSize)),
              _Row('اللون', '', _colors(s)),
              _Row('الخلفية', '', _pick('الخلفية', Pick.subBack)),
              _Row('حافة الحروف', '', _pick('حافة الحروف', Pick.subEdge)),
              _Row('خط عريض', '', _flag('خط عريض', Flag.subBold)),
              _Row('المكان', '', _pick('المكان', Pick.subPlace)),
            ], top: _preview(s)),
            _Group('اللغة والتوقيت', [
              _Row('لغة الترجمة', '', _pick('لغة الترجمة', Pick.subLang)),
              _Row('حفظ تأخير الترجمة والصوت', 'تضبطه مرة، ويبقى لباقي حلقات المسلسل',
                  _flag('حفظ التأخير', Flag.keepDelay)),
            ]),
            _Group('البحث عن ترجمة', [
              _Row(
                  'مفتاح OpenSubtitles',
                  s.subtitlesKey.isEmpty
                      ? 'مجاني من موقعهم. بعدها تدوّر على ترجمة من المشغل نفسه'
                      : 'محفوظ على هذا الجهاز',
                  s.subtitlesKey.isEmpty
                      ? _do('إضافة', () => unawaited(_subtitlesKey()))
                      : _do('حذف', () => unawaited(s.setSubtitlesKey('')), danger: true)),
            ]),
          ],
        SettingsTab.content => [
            _Group('الأقسام', [
              _Row('إخفاء وترتيب الأقسام', 'القنوات والأفلام والمسلسلات',
                  _open('إخفاء وترتيب الأقسام', () => showCategorySettings(context))),
              _Row(
                  'الأقسام المخفية',
                  '',
                  _say(
                      '${s.client == null ? 0 : ['live', 'movie', 'series'].fold(0, (n, k) => n + s.hiddenCategories(k).length)}')),
            ]),
            _Group('الأسماء والتجميع', [
              _Row('تنظيف أسماء القنوات', 'يشيل الزوايد مثل "IT:" و"HD"',
                  _flag('تنظيف أسماء القنوات', Flag.cleanNames, then: () => unawaited(s.reloadLibrary()))),
              _Row('دمج القنوات المتشابهة', 'نسخ HD وFHD و4K تصير قناة وحدة',
                  _flag('دمج القنوات المتشابهة', Flag.mergeChannels, then: () => unawaited(s.reloadLibrary()))),
              _Row('إظهار القنوات اللي ما تشتغل', 'تنخفي القناة بعد ما تفشل 3 مرات',
                  _flag('إظهار القنوات اللي ما تشتغل', Flag.showDead)),
            ]),
            _Group('معلومات الأفلام', [
              _Row('لغة المعلومات', 'القصص والأسماء، إذا موجودة بهاي اللغة',
                  _pick('لغة المعلومات', Pick.infoLang, then: s.setInfoLanguage)),
              _Row('مفتاح TMDB', s.tmdb == null
                      ? 'يجيب الصور والممثلين والتريلر والرائج'
                      : s.sharedTmdb
                          ? 'مربوط بمفتاح البرنامج'
                          : 'مربوط بمفتاحك',
                  s.tmdb == null || s.sharedTmdb
                      ? _do('إضافة', () => unawaited(_tmdbKey()))
                      : _do('فصل', () => unawaited(s.setTmdbToken('')), danger: true)),
            ]),
            _Group('البيانات', [
              _Row('مسح المعلومات المؤقتة', 'تنحمل من جديد من تحتاجها', _do('مسح', () {
                s.store.clearPictures();
                PaintingBinding.instance.imageCache.clear();
                say(context, 'انمسحت المعلومات المؤقتة');
              })),
              _Row('تصفير المشاهدة', 'يحذف مكان توقفك وعلامات "شفته" كلها', _do('تصفير', () async {
                if (await _sure('تصفّر المشاهدة؟', 'ينحذف مكان توقفك وكل علامات "شفته". ما تكدر ترجعهن.', 'صفّرها')) {
                  s.clearHistory();
                }
              }, danger: true)),
            ]),
          ],
        SettingsTab.letterboxd => _letterboxd(s),
        SettingsTab.stats => _stats(s),
        SettingsTab.about => [
            _Group('Absolute Cinema', [
              _Row('النسخة', '', GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    // Seven taps open what is for whoever looks after the app.
                    if (++_taps != 7) return;
                    s.store.setSetting('census_page', '1');
                    s.changed();
                  },
                  child: _say(appVersion, ltr: true))),
              if (s.updates.enabled) _update(s.updates),
              if (Platform.isWindows && !Place.second)
                _Row('نسخة ثانية بنفس الحاسبة', 'شباك منفصل بحساب ثاني واشتراك ثاني، حتى تجرب الشارع وحدك',
                    _do('افتحها', () => unawaited(Place.openSecond()))),
            ], top: const Padding(
                padding: EdgeInsets.all(28),
                child: Align(alignment: AlignmentDirectional.centerStart, child: Logo(width: 96, on: C.panel)))),
            if (Platform.isWindows && s.client != null && s.census.shown)
              _Group('التجارب', [
                _Row('قياس التعرف على الأفلام', 'كم فلم ومسلسل باشتراكك معروف بالضبط',
                    _do('افتح', () => unawaited(push(context, const EscapeOut(child: CensusPage()))))),
              ]),
            _Group('المصادر', [
              _Row('معلومات الأفلام والصور', '\u2066This product uses the TMDB API but is not endorsed or certified by TMDB.\u2069',
                  _say('TMDB', ltr: true)),
              _Row('التقييمات', '\u2066Information courtesy of IMDb (https://www.imdb.com). Used with permission.\u2069', _say('IMDb', ltr: true)),
              _Row('الترجمة', '', _say('OpenSubtitles', ltr: true)),
            ]),
          ],
      };

  _Row _update(Updates u) {
    if (u.offered case final v? when !u.busy && !(u.phone && u.failed)) {
      return _Row('نسخة \u2066$v\u2069 ${u.ready == null ? 'جديدة، ${(u.size / 1048576).round()} ميغا' : 'جاهزة'}', u.notes, Btn('حدّث هسه', () => unawaited(AppWindow.update(u)), height: 44));
    }
    return _Row(
        'التحديث',
        u.busy
            ? (u.progress > 0 ? 'دننزل نسخة جديدة، ${(u.progress * 100).round()}%' : '')
            : u.failed
                ? 'ما كدرنا نتأكد، تأكد من النت'
                : u.newest == true
                    ? 'عندك آخر نسخة'
                    : u.phone
                        ? 'يتأكد لوحده ويخبرك'
                        : 'يتأكد لوحده وينزلها بالخلفية',
        _do(u.busy ? 'دنتأكد' : 'تأكد هسه', u.busy ? null : () => unawaited(u.check())));
  }

  static String ago(DateTime at) {
    final m = DateTime.now().difference(at).inMinutes;
    return switch (m) {
      < 1 => 'هسه',
      < 60 => 'قبل $m دقيقة',
      < 1440 => 'قبل ${m ~/ 60} ساعة',
      _ => '${at.day}/${at.month}/${at.year}',
    };
  }

  /// Runs an account request and says what went wrong, if anything.
  Future<void> _ask(Future<void> Function() work, [String? done]) async {
    String? text = done;
    try {
      await work();
    } on AccountException catch (e) {
      text = e.problem.message;
    }
    if (mounted && text != null) say(context, text);
  }

  List<_Group> _account(AppState s) {
    final c = s.cloud;
    final who = _Group('ملفك', const [],
        top: InkWell(
          onTap: () => unawaited(push(context, const ProfilePage(edit: true))),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
            child: Row(children: [
              Avatar(s.avatar, size: 60),
              const SizedBox(width: 16),
              Expanded(
                  child: Text(s.profileName.isEmpty ? 'اختار اسمك وصورتك' : s.profileName,
                      style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700))),
              const Icon(Icons.edit_rounded, size: 20, color: C.muted),
            ]),
          ),
        ));
    if (!c.signedIn) {
      return [
        who,
        _Group('حسابك', [
          _Row('ادخل لحسابك', c.problem?.message ?? 'بإيميلك وكود يوصلك، بدون كلمة سر',
              Btn('دخول', () => unawaited(push(context, const AccountPage())), height: 44)),
        ]),
        _Group('شنو تستفاد منه', [
          _Row('تكمل من نفس المكان', 'توقف بجهاز وتكمل بالثاني', const Icon(Icons.play_circle_outline_rounded, color: C.muted)),
          _Row('كل علاماتك وياك', 'المفضلة، قائمتي، "شفته"، وترتيب الأقسام',
              const Icon(Icons.bookmark_outline_rounded, color: C.muted)),
          _Row('اشتراكك جاهز', 'تحفظه مشفّر بحسابك، أو تخليه بس بهذا الجهاز',
              const Icon(Icons.lock_outline_rounded, color: C.muted)),
        ]),
      ];
    }
    final login = s.client?.login;
    return [
      who,
      _Group('حسابك', [
        _Row(c.email, '', _do('خروج', () async {
          if (await _sure('تطلع من حسابك؟', 'مشاهداتك تبقى محفوظة بحسابك وعلى هذا الجهاز.', 'اطلع')) {
            await c.signOut();
          }
        }, danger: true)),
        _Row(
            'المزامنة',
            c.problem?.message ?? (c.syncedAt == null ? 'بعدها ما صارت' : 'آخر مرة ${ago(c.syncedAt!)}'),
            _do(c.syncing ? 'دنزامن' : 'زامن هسه', c.syncing ? null : () => unawaited(c.sync()))),
        if (login != null)
          _Row(
              'حفظ الاشتراك بحسابك',
              c.isSaved(login) ? 'محفوظ مشفّر، ويطلع بباقي أجهزتك' : 'موجود بس بهذا الجهاز',
              Semantics(
                label: 'حفظ الاشتراك بحسابك',
                child: Switch(
                  value: c.isSaved(login),
                  activeTrackColor: C.red,
                  activeThumbColor: Colors.white,
                  inactiveTrackColor: Colors.transparent,
                  inactiveThumbColor: C.muted,
                  onChanged: c.saved == null
                      ? null
                      : (v) => unawaited(_ask(() => v ? c.saveSubscription(login) : c.keepHere(login))),
                ),
              )),
      ]),
      _Group('أجهزتي', [
        for (final d in c.devices)
          _Row(
              d.name,
              '${switch (d.platform) { 'ios' => 'iPhone', 'android' => 'Android', 'tizen' => 'شاشة', _ => 'Windows' }}، آخر استعمال ${ago(d.seen)}',
              d.id == c.thisDevice
                  ? _say('هذا الجهاز', color: C.good)
                  : _do('شيله', () async {
                      if (await _sure('تشيل ${d.name}؟', 'يطلع من حسابك خلال ساعة، ويحتاج كود جديد حتى يرجع.', 'شيله')) {
                        await _ask(() => c.removeDevice(d), 'انشال ${d.name}');
                      }
                    }, danger: true)),
        if (Linking.shows)
          _Row('دخّل تلفونك', 'باركود تصوره من تطبيق الأندرويد، بدون كود ولا كتابة',
              _do('طلّع الباركود', () => unawaited(push(context, const LinkPage(invite: true)))))
        else if (Linking.scans)
          _Row('دخّل حاسبتك', 'صوّر الباركود الطالع بيها',
              _do('امسح باركود', () => unawaited(scanLink(context)))),
        if (c.devices.isEmpty) _Row('ما كدرنا نجيب الأجهزة', '', _do('جرب مرة ثانية', () => unawaited(c.refresh()))),
      ]),
      _Group('حذف الحساب', [
        _Row('احذف حسابي', 'ينمسح من السيرفر كل شي: مشاهداتك واشتراكك المحفوظ', _do('حذف', () async {
          if (await _sure('تحذف حسابك نهائياً؟', 'ينمسح كل شي من السيرفر وما يرجع. اللي على هذا الجهاز يبقى.', 'احذفه')) {
            await _ask(c.deleteAccount, 'انحذف حسابك');
          }
        }, danger: true)),
      ]),
    ];
  }

  List<_Group> _letterboxd(AppState s) {
    final lb = s.letterboxd;
    final me = lb.me;
    Future<void> ask({required bool mine}) => showDialog<void>(
        context: context,
        builder: (_) => _KeyDialog(
            title: mine ? 'حسابك بـ Letterboxd' : 'واحد من جماعتك',
            note: 'اكتب اسم الحساب أو الصق رابطه. لازم يكون الحساب عام${mine ? '' : '، والأحسن تستأذنه'}.',
            secret: false,
            save: (v) => lb.add(v, me: mine)));
    return [
      _Group('حسابك', [
        if (me == null)
          _Row('اربط حسابك', 'اللي تسجله هناك يتعلّم هنا "شفته" لوحده، بدون كلمة سر',
              _do('إضافة', () => unawaited(ask(mine: true))))
        else ...[
          _Row(me.shown, me.name, _do('فصل', () => lb.remove(me), danger: true)),
          _Row('استيراد القديم', 'ملف ZIP من إعدادات Letterboxd، قسم Data. ياخذ منه كل اللي شفته وتقييماتك والـ Watchlist',
              _do('اختار الملف', () => unawaited(_import(s)))),
          if (lb.waiting > 0) _Row('دنتعرف على أفلامك', 'باقي ${lb.waiting}، وبعدها نشوف شنو موجود منهم باشتراكك', const Loading(width: 34)),
          _Row('اللي ما موجودات باشتراكك', 'من أفلامك وقائمتك بـ Letterboxd',
              _open('اللي ما موجودات باشتراكك', () => unawaited(push(context, const EscapeOut(child: MissingPage()))))),
        ],
      ]),
      _Group('جماعتك', [
        for (final m in lb.friends) _Row(m.shown, m.name, _do('شيله', () => lb.remove(m), danger: true)),
        _Row('إضافة واحد من جماعتك', 'يطلع شنو شاف وشكد قيّم، بالرئيسية وبصفحة الفلم',
            _open('إضافة واحد من جماعتك', () => unawaited(ask(mine: false)))),
      ]),
      if (lb.members.isNotEmpty)
        _Group('التحديث', [
          _Row('حدّث هسه', lb.problem ?? 'يتحدث لوحده كل ما تفتح البرنامج',
              _do(lb.busy ? 'دنحدّث' : 'تحديث', lb.busy ? null : () => unawaited(lb.refresh()))),
        ]),
    ];
  }

  Future<void> _import(AppState s) async {
    final file = await openFile(acceptedTypeGroups: const [
      XTypeGroup(label: 'Letterboxd', extensions: ['zip', 'csv']),
    ]);
    if (file == null) return;
    String text;
    try {
      final (all, here) = s.letterboxd.take(await file.readAsBytes(), file.name);
      text = s.letterboxd.waiting > 0 ? 'أخذنا $all فلم. دنتعرف عليهم هسه، وتشوف اللي ما موجودات من جوه' : 'أخذنا $all فلم، منهم $here موجودين باشتراكك';
    } on LetterboxdException catch (e) {
      text = e.problem.message;
    } catch (_) {
      text = 'ما كدرنا نقرا هذا الملف';
    }
    if (mounted) say(context, text);
  }

  List<_Group> _source(AppState s) {
    final login = s.client?.login;
    final a = s.account;
    final now = DateTime.now();
    final days = a?.daysLeft(now);
    final h = _health;
    String date(DateTime d) => '${d.day}/${d.month}/${d.year}';
    Widget waiting(bool has) => has || !_checking ? _say('ما انقاس', color: C.muted) : const Loading(width: 30);
    return [
      _Group('الاشتراك الحالي', [
        _Row(login?.server.host ?? '', 'اسم المستخدم: ${login?.username ?? ''}',
            Wrap(spacing: 10, runSpacing: 8, children: [
              if (login != null) _edit(login),
              _do('حذف', () => unawaited(_forget(s)), danger: true),
            ])),
        if (a == null)
          _Row('معلومات الاشتراك', '', _do('جيبها', () => unawaited(s.checkAccount())))
        else ...[
          _Row(
              'ينتهي',
              days == null ? '' : expiryNote(days),
              a.expires == null
                  ? _say('بدون تاريخ')
                  : _say(date(a.expires!), color: days! <= 0 ? C.redText : (days <= 7 ? C.warn : C.text), ltr: true)),
          if (a.maxConnections > 0)
            _Row('الأجهزة المسموحة سوة', a.maxConnections == 1 ? 'إذا شغلت على جهاز ثاني، واحد منهم يكطع' : '',
                _say('${a.activeConnections} شغال من ${a.maxConnections}')),
        ],
        _Row('المحتوى', '',
            _say('${s.groups.length} قناة، ${s.movies.titles.length} فلم، ${s.series.titles.length} مسلسل')),
      ], note: 'محفوظ مشفر على هذا الجهاز'),
      _Group('فحص الاشتراك', [
        _Row(
            'اتصال السيرفر',
            h?.problem ?? '',
            h == null
                ? waiting(false)
                : h.reply == null
                    ? _say('ما يرد', color: C.redText)
                    : _say('يرد خلال ${h.reply!.inMilliseconds} ملي ثانية', color: C.good)),
        _Row('سرعة نتك', '', h?.internet == null ? waiting(h?.done ?? false) : _speed(h!.internet!)),
        _Row('سرعة السيرفر', '', h?.server == null ? waiting(h?.done ?? false) : _speed(h!.server!)),
        _Row(
            h != null && h.done ? h.verdict : 'إذا تقطع البث',
            _checkedAt == null || _checking
                ? 'يفحص ويكولك المشكلة منين، تاخذ ربع دقيقة'
                : 'آخر فحص ${_checkedAt!.hour}:${'${_checkedAt!.minute}'.padLeft(2, '0')}',
            _do(_checking ? 'دنفحص' : (h == null ? 'افحص' : 'افحص مرة ثانية'),
                _checking ? null : () => unawaited(_check()))),
      ]),
      _Group('التنبيه والتحديث', [
        _Row('نبهني قبل انتهاء الاشتراك', '', _pick('نبهني قبل', Pick.expiryWarn)),
        _Row('تحديث المحتوى', 'القنوات والأفلام والمسلسلات', _pick('تحديث المحتوى', Pick.refreshEvery)),
        _Row('حدّث هسه', s.refreshError ?? '',
            _do(s.refreshing ? 'دنحدّث' : 'تحديث', s.refreshing ? null : () => unawaited(s.refresh()))),
      ]),
      _Group('اشتراكات ثانية', [
        for (final l in s.others)
          _Row(
              l.server.host,
              'اسم المستخدم: ${l.username}',
              Wrap(spacing: 10, runSpacing: 8, children: [
                _edit(l),
                _do('استعمله', () => unawaited(s.switchTo(l))),
              ])),
        _Row('إضافة اشتراك', '',
            _open('إضافة اشتراك', () => unawaited(push(context, const LoginPage(another: true))))),
      ]),
    ];
  }

  Widget _edit(XtreamLogin l) => _do('تعديل', () => unawaited(push(context, LoginPage(edit: l))));

  static String expiryNote(int days) => switch (days) {
        <= 0 => 'انتهى',
        1 => 'باقي يوم',
        2 => 'باقي يومين',
        <= 10 => 'باقي $days أيام',
        _ => 'باقي $days يوم',
      };

  Widget _speed(double v) => Row(mainAxisSize: MainAxisSize.min, children: [
        _say(Health.enough(v), color: v >= Health.fhd ? C.good : C.warn),
        const SizedBox(width: 12),
        _say(Health.speed(v), color: v >= Health.fhd ? C.good : C.warn, ltr: true),
      ]);

  Future<void> _forget(AppState s) async {
    final yes = await _sure(
        'تحذف هذا الاشتراك؟',
        'تنمسح بيانات الدخول من الجهاز. قائمتك ومشاهدتك تبقى إذا رجعت لنفس الاشتراك.',
        'احذفه');
    if (yes) await s.signOut();
  }

  Future<void> _tmdbKey() => showDialog<void>(
      context: context,
      builder: (_) => _KeyDialog(
          title: 'مفتاح TMDB',
          note: 'الصق API Key أو Read Access Token. يبقى محفوظ على هذا الجهاز بس.',
          save: _s.setTmdbToken));

  Future<void> _subtitlesKey() => showDialog<void>(
      context: context,
      builder: (_) => _KeyDialog(
          title: 'مفتاح OpenSubtitles',
          note: 'من حسابك بموقع opensubtitles.com، قسم API consumers. يبقى محفوظ على هذا الجهاز بس.',
          save: (v) async {
            await _s.setSubtitlesKey(v);
            return null;
          }));

  static const _swatches = {
    'white': Colors.white,
    'yellow': Color(0xFFFFE066),
    'green': Color(0xFF9BE7A8),
    'blue': Color(0xFF9AD4FF),
  };

  Widget _colors(AppState s) => Row(mainAxisSize: MainAxisSize.min, children: [
        for (final e in _swatches.entries)
          IconButton(
            tooltip: Pick.subColor.options[e.key],
            onPressed: () => s.prefs.choose(Pick.subColor, e.key),
            icon: Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                  color: e.value,
                  shape: BoxShape.circle,
                  border: Border.all(
                      color: s.prefs.get(Pick.subColor) == e.key ? C.red : Colors.transparent, width: 5)),
            ),
          ),
      ]);

  Widget _preview(AppState s) {
    final size = switch (s.prefs.get(Pick.subSize)) { 's' => 20.0, 'l' => 32.0, 'xl' => 40.0, _ => 26.0 };
    final hero = s.heroTitles.firstOrNull;
    return SizedBox(
      height: 240,
      child: Stack(fit: StackFit.expand, children: [
        if (hero == null)
          const ColoredBox(color: C.raised)
        else
          FutureBuilder<Details>(
              future: s.details(hero),
              builder: (_, d) => Art(d.data?.backdrop ?? '', cacheWidth: 1000)),
        Align(
          alignment: switch (s.prefs.get(Pick.subPlace)) {
            'top' => Alignment.topCenter,
            'raised' => const Alignment(0, .5),
            _ => Alignment.bottomCenter,
          },
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Text('هيج راح تطلع الترجمة على الفلم',
                textAlign: TextAlign.center,
                style: subtitleStyle(s.prefs, size, _swatches[s.prefs.get(Pick.subColor)]!)),
          ),
        ),
      ]),
    );
  }

  List<_Group> _stats(AppState s) {
    if (s.client == null) return const [];
    final now = DateTime.now();
    final year = DateTime(now.year);
    final perDay = s.store.secondsPerDay(s.source, Store.dayOf(year.subtract(const Duration(days: 7))));
    final inYear = {
      for (final e in perDay.entries)
        if (e.key.compareTo(Store.dayOf(year)) >= 0) e.key: e.value,
    };
    final total = inYear.values.fold(0, (a, b) => a + b);
    final best = inYear.entries.fold<MapEntry<String, int>?>(null, (m, e) => m == null || e.value > m.value ? e : m);
    final genre = s.store.secondsPerGenre(s.source, Store.dayOf(year)).keys.firstOrNull;
    final (movies, episodes) = s.finishedSince(year);
    return [
      _Group('آخر 7 أيام', const [], top: _Week(perDay: perDay, today: now)),
      _Group('سنة ${now.year}', [
        _Row('وقت المشاهدة', '', _say(spent(total))),
        _Row('أفلام كملتها', '', _say('$movies')),
        _Row('حلقات شفتها', '', _say('$episodes')),
        if (genre != null) _Row('أكثر نوع تشوفه', '', _say(genre)),
        if (best != null)
          _Row('أكثر يوم شفت بيه', best.key.split('-').reversed.map(int.parse).join('/'), _say(spent(best.value))),
      ], note: 'الوقت ينحسب من نسخة 0.3 وهسه'),
      _Group('السجل', [
        _Row('كل اللي شفته', 'بالتاريخ، وتكدر تحذف أي شي',
            _open('كل اللي شفته', () => unawaited(showDialog<void>(context: context, builder: (_) => const _History())))),
        _Row('إيقاف السجل', 'اللي تشوفه ما ينحفظ ولا يدخل بالإحصائيات', _flag('إيقاف السجل', Flag.pauseHistory)),
      ]),
    ];
  }

  static String spent(int seconds) {
    final m = seconds ~/ 60;
    if (m < 60) return '$m دقيقة';
    final h = m ~/ 60;
    final hours = switch (h) { 1 => 'ساعة', 2 => 'ساعتين', <= 10 => '$h ساعات', _ => '$h ساعة' };
    return m % 60 == 0 ? hours : '$hours و${m % 60} د';
  }

  // Layout

  Widget _box(_Group g) => Padding(
        padding: const EdgeInsets.only(bottom: 32),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
            Expanded(child: Text(g.title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700))),
            if (g.note.isNotEmpty) Text(g.note, style: const TextStyle(fontSize: 13, color: C.muted)),
          ]),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: Material(
              color: C.panel,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (g.top != null) g.top!,
                for (final (i, r) in g.rows.indexed) ...[
                  if (i > 0 || g.top != null) const Divider(height: 1, thickness: 1, color: C.raised),
                  Container(
                    constraints: const BoxConstraints(minHeight: 70),
                    padding: EdgeInsets.symmetric(horizontal: Phone.of(context) ? 16 : 22, vertical: 12),
                    child: Row(children: [
                      Expanded(
                        child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(r.title, style: TextStyle(fontSize: Phone.of(context) ? 15 : 17, fontWeight: FontWeight.w500)),
                              if (r.note.isNotEmpty)
                                Text(r.note, style: TextStyle(fontSize: Phone.of(context) ? 13 : 14, height: 1.7, color: C.muted)),
                            ]),
                      ),
                      SizedBox(width: Phone.of(context) ? 12 : 24),
                      Flexible(flex: Phone.of(context) ? 0 : 1, child: Align(alignment: AlignmentDirectional.centerEnd, child: r.control)),
                    ]),
                  ),
                ],
              ]),
            ),
          ),
        ]),
      );

  static const _icons = {
    SettingsTab.account: Icons.person_rounded,
    SettingsTab.source: Icons.dns_rounded,
    SettingsTab.display: Icons.grid_view_rounded,
    SettingsTab.playback: Icons.play_circle_rounded,
    SettingsTab.subtitles: Icons.subtitles_rounded,
    SettingsTab.content: Icons.category_rounded,
    SettingsTab.letterboxd: Icons.groups_rounded,
    SettingsTab.stats: Icons.bar_chart_rounded,
    SettingsTab.about: Icons.info_rounded,
  };

  /// A list of sections first, then one section at a time.
  Widget _phone(BuildContext context, List<_Group> groups, bool finding) {
    final inside = _inside || finding;
    return PopScope(
      canPop: !_inside,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) setState(() => _inside = false);
      },
      child: Padding(
        padding: EdgeInsets.only(top: topOf(context) + 4),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: EdgeInsets.symmetric(horizontal: padOf(context) - 10),
            child: Row(children: [
              IconButton(
                  tooltip: 'رجوع',
                  onPressed: () => _inside ? setState(() => _inside = false) : widget.onBack?.call(),
                  icon: const Icon(Icons.arrow_back)),
              const SizedBox(width: 4),
              Text(_inside && !finding ? _tab.label : 'الإعدادات',
                  style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
            ]),
          ),
          if (!_inside)
            Padding(
              padding: EdgeInsets.fromLTRB(padOf(context), 8, padOf(context), 8),
              child: TextField(
                  onChanged: (v) => setState(() => _find = v),
                  decoration: const InputDecoration(
                      hintText: 'دوّر بالإعدادات', isDense: true, prefixIcon: Icon(Icons.search_rounded, color: C.muted))),
            ),
          Expanded(
            child: ListView(
              key: ValueKey((_tab, inside)),
              padding: EdgeInsets.fromLTRB(padOf(context), 10, padOf(context), 24 + tabsOf(context)),
              children: [
                if (inside) ...[
                  if (groups.isEmpty) const Text('ماكو إعداد بهذا الاسم', style: TextStyle(color: C.muted)),
                  for (final g in groups) _box(g),
                ] else
                  ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: Material(
                      color: C.panel,
                      child: Column(children: [
                        InkWell(
                          onTap: () => setState(() {
                            _tab = SettingsTab.account;
                            _inside = true;
                          }),
                          child: Container(
                            padding: const EdgeInsets.all(16),
                            decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: C.raised))),
                            child: Row(children: [
                              Avatar(_s.avatar, size: 56),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  Text(_s.profileName.isEmpty ? 'اختار اسمك وصورتك' : _s.profileName,
                                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                                  Text(_s.cloud.signedIn ? _s.cloud.email : 'بدون حساب',
                                      style: const TextStyle(fontSize: 13, color: C.muted)),
                                ]),
                              ),
                              const Icon(Icons.chevron_right_rounded, color: C.muted),
                            ]),
                          ),
                        ),
                        for (final t in SettingsTab.values.skip(1))
                          InkWell(
                            onTap: () => setState(() {
                              _tab = t;
                              _inside = true;
                            }),
                            child: Container(
                              height: 58,
                              padding: const EdgeInsets.symmetric(horizontal: 16),
                              decoration: BoxDecoration(
                                  border: t == SettingsTab.values.last
                                      ? null
                                      : const Border(bottom: BorderSide(color: C.raised))),
                              child: Row(children: [
                                Icon(_icons[t], size: 22, color: C.redText),
                                const SizedBox(width: 14),
                                Expanded(
                                    child:
                                        Text(t.label, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500))),
                                const Icon(Icons.chevron_right_rounded, color: C.muted),
                              ]),
                            ),
                          ),
                      ]),
                    ),
                  ),
              ],
            ),
          ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final q = loose(_find.trim());
    final groups = q.isEmpty
        ? _groups(s, _tab)
        : [
            for (final t in SettingsTab.values)
              for (final g in _groups(s, t))
                if (g.rows.where((r) => loose('${g.title} ${r.title} ${r.note}').contains(q)).toList()
                    case final hits when hits.isNotEmpty)
                  _Group('${t.label}، ${g.title}', hits),
          ];
    final list = ListView(
      key: ValueKey((_tab, q.isEmpty)),
      padding: const EdgeInsets.fromLTRB(28, 0, 28, 40),
      children: [
        Align(
          alignment: AlignmentDirectional.topStart,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 860),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(q.isEmpty ? _tab.label : 'نتائج البحث',
                  style: const TextStyle(fontSize: 32, height: 1.4, fontWeight: FontWeight.w700)),
              const SizedBox(height: 24),
              if (groups.isEmpty) const Text('ماكو إعداد بهذا الاسم', style: TextStyle(color: C.muted)),
              for (final g in groups) _box(g),
            ]),
          ),
        ),
      ],
    );
    final find = TextField(
        onChanged: (v) => setState(() => _find = v),
        decoration: const InputDecoration(hintText: 'دوّر بالإعدادات', isDense: true));
    if (Phone.of(context)) return _phone(context, groups, q.isNotEmpty);
    return Padding(
      padding: const EdgeInsets.only(top: 104),
      child: LayoutBuilder(builder: (context, box) {
        if (box.maxWidth < 900) {
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 28),
              child: Wrap(spacing: 8, runSpacing: 8, children: [
                for (final t in SettingsTab.values)
                  Choice(t.label, on: t == _tab, onTap: () => setState(() => _tab = t)),
              ]),
            ),
            const SizedBox(height: 18),
            Expanded(child: list),
          ]);
        }
        return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SizedBox(
            width: 330,
            child: ListView(padding: EdgeInsetsDirectional.fromSTEB(padOf(context), 4, 0, 30), children: [
              find,
              const SizedBox(height: 18),
              for (final t in SettingsTab.values)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Lift(
                    scale: 1.02,
                    child: Material(
                      color: t == _tab && q.isEmpty ? C.red : Colors.transparent,
                      borderRadius: BorderRadius.circular(10),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: () => setState(() => _tab = t),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
                          child: Text(t.label,
                              style: TextStyle(
                                  fontSize: 16, fontWeight: t == _tab ? FontWeight.w700 : FontWeight.w500)),
                        ),
                      ),
                    ),
                  ),
                ),
            ]),
          ),
          const SizedBox(width: 28),
          Expanded(child: list),
        ]);
      }),
    );
  }
}

/// Minutes watched on each of the last seven days.
class _Week extends StatelessWidget {
  const _Week({required this.perDay, required this.today});
  final Map<String, int> perDay;
  final DateTime today;
  static const _names = ['الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت', 'الأحد'];

  @override
  Widget build(BuildContext context) {
    final days = [for (var i = 6; i >= 0; i--) DateTime(today.year, today.month, today.day - i)];
    final minutes = [for (final d in days) (perDay[Store.dayOf(d)] ?? 0) ~/ 60];
    final most = minutes.fold(1, (a, b) => b > a ? b : a);
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 24, 22, 20),
      child: SizedBox(
        height: 190,
        child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          for (final (i, m) in minutes.indexed)
            Expanded(
              child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                Text('$m د', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
                const SizedBox(height: 8),
                Container(
                  width: 56,
                  height: 4 + 112 * m / most,
                  decoration: BoxDecoration(
                      color: m == 0 ? C.line : C.red, borderRadius: const BorderRadius.vertical(top: Radius.circular(6))),
                ),
                const SizedBox(height: 8),
                Text(_names[days[i].weekday - 1],
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, color: C.muted)),
              ]),
            ),
        ]),
      ),
    );
  }
}

class _History extends StatelessWidget {
  const _History();
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final list = s.history;
    return Dialog(
      child: SizedBox(
        width: 640,
        height: 720,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(26, 20, 14, 10),
            child: Row(children: [
              const Expanded(child: Text('كل اللي شفته', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700))),
              IconButton(tooltip: 'إغلاق', onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close)),
            ]),
          ),
          Expanded(
            child: list.isEmpty
                ? const Center(child: Text('ماكو شي بالسجل بعد', style: TextStyle(color: C.muted)))
                : ListView.builder(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    itemCount: list.length,
                    itemBuilder: (context, i) {
                      final (t, at) = list[i];
                      final w = s.watchedOf(t);
                      return ListTile(
                        leading: SizedBox(
                            width: 40,
                            height: 60,
                            child: ClipRRect(borderRadius: BorderRadius.circular(6), child: Art(t.poster))),
                        title: Text(t.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: Text([
                          '${at.day}/${at.month}/${at.year}',
                          if (t.kind == TitleKind.series && w.done > 0) '${w.done} حلقة' else if (w.all) 'شفته كله',
                        ].join('، ')),
                        onTap: () => openTitle(context, t),
                        trailing: IconButton(
                          tooltip: 'احذفه من السجل',
                          onPressed: () async {
                            s.forget(t);
                            await s.setSeen(t, false);
                          },
                          icon: const Icon(Icons.delete_outline_rounded, color: C.redText),
                        ),
                      );
                    },
                  ),
          ),
        ]),
      ),
    );
  }
}

/// Takes a key without showing it, and says what went wrong when it isn't accepted.
class _KeyDialog extends StatefulWidget {
  const _KeyDialog({required this.title, required this.note, required this.save, this.secret = true});
  final String title, note;
  final bool secret;
  final Future<String?> Function(String) save;
  @override
  State<_KeyDialog> createState() => _KeyDialogState();
}

class _KeyDialogState extends State<_KeyDialog> {
  final _text = TextEditingController();
  bool _busy = false;
  String? _problem;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy || _text.text.trim().isEmpty) return;
    setState(() {
      _busy = true;
      _problem = null;
    });
    String? problem;
    try {
      problem = await widget.save(_text.text);
    } catch (_) {
      problem = 'ما كدرنا نحفظ المفتاح على هذا الجهاز';
    }
    if (!mounted) return;
    if (problem == null) return Navigator.pop(context);
    setState(() {
      _busy = false;
      _problem = problem;
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.title),
        content: SizedBox(
          width: 460,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(widget.note, style: const TextStyle(color: C.muted, height: 1.7)),
            const SizedBox(height: 16),
            TextField(
                controller: _text,
                autofocus: true,
                obscureText: widget.secret,
                enableSuggestions: false,
                autocorrect: false,
                textDirection: TextDirection.ltr,
                onSubmitted: (_) => unawaited(_save())),
            if (_problem != null)
              Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(_problem!, style: const TextStyle(color: C.redText))),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
          Btn(_busy ? 'دنتأكد منه' : 'حفظ', _busy ? null : () => unawaited(_save()), height: 44),
        ],
      );
}
