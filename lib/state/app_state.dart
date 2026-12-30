import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart' hide Title;
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../core/theme.dart' show appVersion;
import '../data/genres.dart';
import '../data/grouping.dart';
import '../data/models.dart';
import '../data/store.dart';
import '../data/tmdb_client.dart';
import '../data/xtream_client.dart';
import '../data/account_client.dart';
import 'account.dart';
import 'bells.dart';
import 'census.dart';
import 'imdb.dart';
import 'letterboxd.dart';
import 'matches.dart';
import 'prefs.dart';
import 'presence.dart';
import 'street.dart';
import 'suggest.dart';
import 'tips.dart';
import 'updates.dart';
import '../sync/tap.dart';
import '../core/place.dart';

const allCategory = 'all', favoritesCategory = 'favorites', recentsCategory = 'recents';

enum HomeRow {
  resume('إكمال المشاهدة'),
  tips('رشحولك'),
  pick('شنو نشوف الليلة؟'),
  tv('على قنواتك هسه'),
  newEpisodes('حلقات جديدة إلك'),
  followed('جديد من اللي تتابعهم'),
  friends('جماعتك شافوا'),
  myList('قائمتي'),
  topMovies('الأفلام الرائجة'),
  topSeries('المسلسلات الرائجة'),
  recommended('مقترح إلك'),
  newMovies('أفلام مضافة حديثاً'),
  newSeries('مسلسلات مضافة حديثاً');

  const HomeRow(this.label);
  final String label;
}

/// The titles of one kind in the source.
class Shelfful {
  List<Title> titles = const [], newest = const [], top = const [], trending = const [];
  List<Category> categories = const [];
  Map<String, String> categoryNames = const {};

  /// The titles of each category, each as the copy that stands there: the subtitled one among the subtitled.
  Map<String, List<Title>> inCategory = const {};
}

class AppState extends ChangeNotifier {
  AppState(this.store, {FlutterSecureStorage? secure, AccountClient? accounts}) : _secure = secure ?? const FlutterSecureStorage() {
    cloud = Account(this, _secure, client: accounts);
    prefs = Prefs(store, notifyListeners);
  }
  /// The viewer's account and the other devices.
  late final Account cloud;
  late final Updates updates = Updates(notifyListeners);
  late final Letterboxd letterboxd = Letterboxd(this);
  late final Bells bells = Bells(this);
  late final Suggest suggest = Suggest(this);
  late final Matches matches = Matches(this);
  late final Street street = Street(this);

  /// For the parts of the state that live in their own classes.
  void changed() => notifyListeners();
  final Store store;
  final FlutterSecureStorage _secure;
  static const loginKey = 'xtream_login';
  static const _loginKey = loginKey, _othersKey = 'xtream_others', _tmdbKey = 'tmdb_token', _subsKey = 'opensubtitles_key';
  late final Prefs prefs;

  /// Other subscriptions on this device, besides the one in use.
  List<XtreamLogin> others = [];
  AccountInfo? account;

  /// Built into the app from the build's secrets, so friends need no key of their own. Empty when there is none.
  static const _sharedTmdbKey = String.fromEnvironment('TMDB_KEY');
  bool sharedTmdb = false;

  /// The viewer's own OpenSubtitles key, empty when there is none.
  String subtitlesKey = '';

  XtreamClient? client;
  TmdbClient? tmdb;
  late final imdb = Imdb(this);
  late final tips = Tips(this);
  late final census = Census(this);
  late final presence = Presence(this);
  bool ready = false, refreshing = false;

  /// True while the very first download of a subscription runs, and how many of its three parts are done.
  bool firstLoad = false;
  int partsDone = 0;
  String? refreshError;

  List<Category> categories = const [];
  List<ChannelGroup> groups = const [];
  Set<String> favorites = {}, dead = {};
  List<String> recents = [];
  String category = allCategory, query = '';
  bool get showDead => prefs.on(Flag.showDead);

  final movies = Shelfful(), series = Shelfful();
  Map<String, List<Title>> _versions = {};
  Map<int, Title> _byTmdb = {};
  List<String> myList = [];
  List<Progress> progress = [];
  List<Title> recommended = const [], fromFollowed = const [];
  Map<String, Map<(int, int), int>> _seen = {};
  Map<String, (int, int)> _counts = {};
  List<(Person, int)> follows = const [];

  /// Every category of the source by kind (live, movie, series), hidden ones too.
  Map<String, List<Category>> allCategories = const {};
  List<HomeRow> rowOrder = HomeRow.values;
  Set<HomeRow> hiddenRows = {};

  String get source => client!.login.sourceKey;
  Shelfful shelf(TitleKind k) => k == TitleKind.movie ? movies : series;

  // Who is watching

  static const avatars = [
    'popcorn', 'monkey', 'bear', 'wolf', 'cat', 'fox', 'lion', 'panda', 'owl', 'rabbit', 'tiger', 'penguin', //
  ];
  String get profileName => store.setting('profile_name') ?? '';
  String get avatar => switch (store.setting('profile_avatar')) {
        final v? when avatars.contains(v) => v,
        _ => avatars.first,
      };

  /// False until the viewer chose a name, or said later.
  bool get hasProfile => profileName.isNotEmpty || store.setting('profile_later') != null;

  void setProfile(String name, String avatar) {
    store.setSetting('profile_name', name.trim());
    store.setSetting('profile_avatar', avatar);
    notifyListeners();
  }

  void profileLater() {
    store.setSetting('profile_later', '1');
    notifyListeners();
  }

  /// Whether the very first page was passed, by signing in or by going on without an account.
  bool get welcomed => cloud.signedIn || client != null || store.setting('welcomed') != null;
  void welcome() {
    store.setSetting('welcomed', '1');
    notifyListeners();
  }

  /// Shows what a new subscription holds, until the viewer goes in.
  bool summary = false;
  void goIn() {
    summary = false;
    notifyListeners();
  }

  /// What this version brought, until it is shown once.
  String news = '';

  Future<void> init() async {
    _loadRows();
    await cloud.open();
    try {
      final own = await _secure.read(key: _tmdbKey);
      final token = own ?? _sharedTmdbKey;
      sharedTmdb = own == null && token.isNotEmpty;
      if (token.isNotEmpty) tmdb = TmdbClient(token, store, language: prefs.get(Pick.infoLang));
      subtitlesKey = await _secure.read(key: _subsKey) ?? '';
      if (await _secure.read(key: _othersKey) case final more?) {
        others = [for (final j in jsonDecode(more) as List) XtreamLogin.fromJson(j as Map<String, dynamic>)];
      }
      final saved = await _secure.read(key: _loginKey);
      if (saved != null) client = XtreamClient(XtreamLogin.fromJson(jsonDecode(saved) as Map<String, dynamic>));
    } catch (_) {
      client = null; // Unreadable saved login: ask for it again.
    }
    if (client != null) {
      await _loadLocal();
      _startLive();
    }
    if (store.setting('news_seen') != appVersion) {
      // Only for whoever had the version before; someone new has nothing to compare with.
      try {
        if (client != null) news = (await rootBundle.loadString('installer/notes.txt')).trim();
      } catch (_) {
        news = '';
      }
      store.setSetting('news_seen', appVersion);
    }
    ready = true;
    notifyListeners();
    unawaited(cloud.start());
    updates.start();
    unawaited(bells.start());
    unawaited(matches.start());
    unawaited(imdb.start());
    tips.start();
    if (street.can) unawaited(street.look());
    unawaited(Place.temp().then((d) => Tap.sweep('${d.path}/absolute_cinema_tap')).catchError((_) {}));
    if (client == null) return;
    final at = store.fetchedAt(source);
    final stale = at == null || DateTime.now().difference(at) > Duration(hours: int.parse(prefs.get(Pick.refreshEvery)));
    if (stale || groups.isEmpty || (movies.titles.isEmpty && series.titles.isEmpty)) {
      unawaited(refresh());
    } else {
      unawaited(checkAccount());
      unawaited(_loadSuggestions());
    }
    unawaited(letterboxd.refresh().then((_) => letterboxd.numbered()));
  }

  void _startLive() {
    final last = store.setting('live_category:$source');
    category = switch (prefs.get(Pick.liveStart)) {
      'favorites' => favoritesCategory,
      'recents' => recentsCategory,
      'all' => allCategory,
      _ => last != null && (last.length > 3 || categories.any((c) => c.id == last)) ? last : allCategory,
    };
    final id = category;
    if ({favoritesCategory, recentsCategory, allCategory}.contains(id) || categories.any((c) => c.id == id)) return;
    category = allCategory;
  }

  /// Asks the source how long the subscription lasts and how many devices use it now.
  Future<AccountInfo?> checkAccount() async {
    final c = client;
    if (c == null) return null;
    try {
      final info = await c.signIn();
      if (!identical(c, client)) return null;
      account = info;
      notifyListeners();
      return info;
    } on XtreamException {
      return null;
    }
  }

  /// Days left when it is time to say so, otherwise null.
  int? get expiryNotice {
    final days = account?.daysLeft(DateTime.now());
    final warn = int.parse(prefs.get(Pick.expiryWarn));
    return days != null && days <= warn && store.setting('expiry_hushed') != Store.dayOf(DateTime.now()) ? days : null;
  }

  void hushExpiry() {
    store.setSetting('expiry_hushed', Store.dayOf(DateTime.now()));
    notifyListeners();
  }

  Future<void> _saveOthers() =>
      _secure.write(key: _othersKey, value: jsonEncode([for (final l in others) l.toJson()]));

  Future<void> switchTo(XtreamLogin next) async {
    final old = client?.login;
    others = [if (old != null) old, ...others.where((l) => l.sourceKey != next.sourceKey && l.sourceKey != old?.sourceKey)];
    await _secure.write(key: _loginKey, value: jsonEncode(next.toJson()));
    await _saveOthers();
    await _use(XtreamClient(next));
  }

  /// Brings in the subscriptions kept in the account. The first is used when this device has none.
  Future<void> takeSubscriptions(List<XtreamLogin> found) async {
    final have = {if (client != null) source, for (final l in others) l.sourceKey};
    final fresh = found.where((l) => !have.contains(l.sourceKey)).toList();
    if (fresh.isEmpty) return;
    final first = client == null ? fresh.removeAt(0) : null;
    others = [...others, ...fresh];
    await _saveOthers();
    if (first == null) return notifyListeners();
    await _secure.write(key: _loginKey, value: jsonEncode(first.toJson()));
    await _use(XtreamClient(first));
  }

  /// Shows what other devices changed.
  void marksArrived(Set<String> kinds) {
    if (kinds.contains('setting')) {
      prefs.reload();
      _loadRows();
      tmdb?.language = prefs.get(Pick.infoLang);
      if (client != null) unawaited(reloadLibrary());
    }
    if (kinds.contains('lb')) letterboxd.reload();
    if (client == null) return notifyListeners();
    favorites = store.favorites(source);
    recents = store.recents(source);
    reloadPersonal();
  }

  Future<void> _use(XtreamClient next) async {
    client?.close();
    client = next;
    account = null;
    refreshing = false;
    query = '';
    _guide.clear();
    _details.clear();
    recommended = const [];
    fromFollowed = const [];
    for (final k in TitleKind.values) {
      shelf(k).trending = const [];
    }
    await _loadLocal();
    _startLive();
    notifyListeners();
    unawaited(refresh());
  }

  Future<void> setSubtitlesKey(String key) async {
    subtitlesKey = key.trim();
    subtitlesKey.isEmpty
        ? await _secure.delete(key: _subsKey)
        : await _secure.write(key: _subsKey, value: subtitlesKey);
    notifyListeners();
  }

  /// How a subscription is reached. Tests put their own source here.
  @visibleForTesting
  XtreamClient Function(XtreamLogin) connect = XtreamClient.new;

  /// Changes the details of a subscription. The new ones are tried first; when they fail nothing changes.
  Future<void> editLogin(XtreamLogin old, String server, String username, String password) async {
    final login = parseLogin(server, username, password);
    if (login.username.isEmpty || login.password.isEmpty) throw const XtreamException(XtreamProblem.badLogin);
    final next = connect(login);
    final current = client?.login.sourceKey == old.sourceKey;
    final AccountInfo info;
    try {
      info = await next.signIn();
      if (current) await _secure.write(key: _loginKey, value: jsonEncode(login.toJson()));
    } catch (_) {
      next.close();
      rethrow;
    }
    if (login.sourceKey != old.sourceKey) {
      store.carryOver(old.sourceKey, login.sourceKey, same: login.server.host == old.server.host);
    }
    others = [
      for (final l in others)
        if (l.sourceKey == old.sourceKey) login else if (l.sourceKey != login.sourceKey) l,
    ];
    await _saveOthers();
    if (current) {
      await _use(next);
      account = info;
    } else {
      next.close();
    }
    notifyListeners();
  }

  Future<void> signIn(String server, String username, String password) async {
    final login = parseLogin(server, username, password);
    if (login.username.isEmpty || login.password.isEmpty) throw const XtreamException(XtreamProblem.badLogin);
    final next = XtreamClient(login);
    final AccountInfo info;
    try {
      info = await next.signIn();
      await _secure.write(key: _loginKey, value: jsonEncode(login.toJson()));
    } catch (_) {
      next.close();
      rethrow;
    }
    final old = client?.login;
    if (old != null && old.sourceKey != login.sourceKey) {
      others = [old, ...others.where((l) => l.sourceKey != login.sourceKey && l.sourceKey != old.sourceKey)];
      await _saveOthers();
    }
    await _use(next);
    account = info;
    notifyListeners();
  }

  /// Forgets the subscription in use, and moves to another one when there is one.
  Future<void> signOut() async {
    if (others.isNotEmpty) {
      final next = others.first;
      others = others.skip(1).toList();
      await _secure.write(key: _loginKey, value: jsonEncode(next.toJson()));
      await _saveOthers();
      return _use(XtreamClient(next));
    }
    await _secure.delete(key: _loginKey);
    account = null;
    client?.close();
    client = null;
    refreshing = false;
    groups = const [];
    recommended = const [];
    for (final k in TitleKind.values) {
      shelf(k)
        ..titles = const []
        ..trending = const [];
    }
    _guide.clear();
    _details.clear();
    notifyListeners();
  }

  /// Returns a message when the token can't be used. An empty token turns TMDB off.
  Future<String?> setTmdbToken(String text) async {
    final token = TmdbClient.tidy(text);
    if (token.isEmpty) {
      await _secure.delete(key: _tmdbKey);
      tmdb?.close();
      sharedTmdb = _sharedTmdbKey.isNotEmpty;
      tmdb = sharedTmdb ? TmdbClient(_sharedTmdbKey, store, language: prefs.get(Pick.infoLang)) : null;
    } else {
      final next = TmdbClient(token, store, language: prefs.get(Pick.infoLang));
      final ok = await next.accepted();
      if (ok != true) {
        next.close();
        return ok == null ? 'ما كدرنا نوصل لـ TMDB، تأكد من النت' : 'TMDB رفض المفتاح، تأكد إنك نسخته كامل';
      }
      await _secure.write(key: _tmdbKey, value: token);
      tmdb?.close();
      tmdb = next;
      sharedTmdb = false;
    }
    _details.clear();
    movies.trending = const [];
    series.trending = const [];
    notifyListeners();
    if (client != null) unawaited(_loadSuggestions());
    return null;
  }

  Future<void> _loadLocal() async {
    final src = source;
    final cats = store.categories(src);
    final grouped = await groupInBackground(store.channels(src), cats,
        clean: prefs.on(Flag.cleanNames), merge: prefs.on(Flag.mergeChannels));
    if (client == null || src != source) return;
    allCategories = {'live': cats, for (final k in TitleKind.values) k.name: store.categories(src, k.name)};
    final off = {for (final k in allCategories.keys) k: hiddenCategories(k)};
    categories = _arranged('live');
    apply(
      off['live']!.isEmpty
          ? grouped
          : grouped.where((g) => g.variants.any((v) => !off['live']!.contains(v.channel.categoryId))).toList(),
      {for (final k in TitleKind.values) k: store.titles(src, k).where((t) => !off[k.name]!.contains(t.categoryId)).toList()},
      {for (final k in TitleKind.values) k: _arranged(k.name)},
    );
  }

  void setInfoLanguage(String v) {
    prefs.choose(Pick.infoLang, v);
    tmdb?.language = v;
    _details.clear();
    _people.clear();
    notifyListeners();
  }

  /// Movies and episodes finished since [from].
  (int, int) finishedSince(DateTime from) {
    var movies = 0, episodes = 0;
    _seen.forEach((key, items) {
      final n = items.values.where((at) => at >= from.microsecondsSinceEpoch).length;
      key.startsWith('${TitleKind.movie.name}/') ? movies += n : episodes += n;
    });
    return (movies, episodes);
  }

  /// Everything watched, newest first.
  List<(Title, DateTime)> get history {
    final at = <String, int>{};
    void note(String key, int when) => at[key] = when > (at[key] ?? 0) ? when : at[key]!;
    for (final p in progress) {
      if (!p.upNext) note(p.titleKey, p.at);
    }
    _seen.forEach((key, items) => items.values.forEach((v) => note(key, v)));
    final keys = at.keys.toList()..sort((a, b) => at[b]!.compareTo(at[a]!));
    return [
      for (final k in keys)
        if (byKey(k) case final t?) (t, DateTime.fromMicrosecondsSinceEpoch(at[k]!)),
    ];
  }

  Future<void> reloadLibrary() async {
    if (client == null) return;
    await _loadLocal();
    notifyListeners();
  }

  // Categories the viewer hid or moved.

  Set<String> hiddenCategories(String kind) => _idsIn('cats_hidden:$source:$kind').toSet();
  List<String> _idsIn(String setting) {
    final v = store.setting(setting);
    return v == null || v.isEmpty ? const [] : (jsonDecode(v) as List).map((e) => '$e').toList();
  }

  /// All categories of a kind in the viewer's order.
  List<Category> orderedCategories(String kind) {
    final all = allCategories[kind] ?? const <Category>[];
    final order = _idsIn('cats_order:$source:$kind');
    if (order.isEmpty) return all;
    final at = {for (final (i, id) in order.indexed) id: i};
    final list = all.indexed.toList()
      ..sort((a, b) {
        final c = (at[a.$2.id] ?? 1 << 20).compareTo(at[b.$2.id] ?? 1 << 20);
        return c != 0 ? c : a.$1.compareTo(b.$1);
      });
    return [for (final e in list) e.$2];
  }

  List<Category> _arranged(String kind) {
    final off = hiddenCategories(kind);
    return orderedCategories(kind).where((c) => !off.contains(c.id)).toList();
  }

  Future<void> arrangeCategories(String kind, List<String> order, Set<String> hidden) {
    store.setSetting('cats_order:$source:$kind', jsonEncode(order));
    store.setSetting('cats_hidden:$source:$kind', jsonEncode(hidden.toList()));
    return reloadLibrary();
  }

  /// Puts a loaded catalogue in place and works out the lists the pages show.
  void apply(List<ChannelGroup> grouped, Map<TitleKind, List<Title>> titles, Map<TitleKind, List<Category>> cats) {
    groups = grouped;
    favorites = store.favorites(source);
    recents = store.recents(source);
    dead = store.dead(source);
    _versions = {};
    _byTmdb = {};
    _looseKeys = null;
    for (final k in TitleKind.values) {
      final distinct = <Title>[];
      final inCategory = <String, List<Title>>{};
      for (final t in titles[k] ?? const <Title>[]) {
        final list = _versions[t.key] ??= [];
        if (list.isEmpty) distinct.add(t);
        if (!list.any((x) => x.categoryId == t.categoryId)) (inCategory[t.categoryId] ??= []).add(t);
        list.add(t);
        if (t.tmdbId case final id?) _byTmdb[id * 2 + k.index] ??= t;
      }
      final top = distinct.where((t) => t.rating >= 5 && t.rating < 9.9 && t.poster.isNotEmpty).toList()
        ..sort((a, b) => b.rating.compareTo(a.rating));
      shelf(k)
        ..titles = distinct
        ..inCategory = inCategory
        ..categories = cats[k] ?? const []
        ..categoryNames = {for (final c in cats[k] ?? const <Category>[]) c.id: c.name}
        ..newest = ([...distinct]..sort((a, b) => b.added.compareTo(a.added)))
        ..top = top.take(300).toList();
    }
    _loadPersonal();
  }

  /// Changes whenever the viewer's own marks do.
  int personalStamp = 0;

  void _loadPersonal() {
    personalStamp++;
    _copies.clear();
    myList = store.myList(source);
    progress = store.progress(source);
    _seen = store.seen(source);
    _counts = store.episodeCounts(source);
    follows = store.follows();
  }

  Future<void> refresh() async {
    final c = client;
    if (c == null || refreshing) return;
    refreshing = true;
    refreshError = null;
    partsDone = 0;
    firstLoad = groups.isEmpty && movies.titles.isEmpty && series.titles.isEmpty;
    if (firstLoad) summary = true;
    notifyListeners();
    final src = source;
    // Each part stands alone: a source without series still gets its movies.
    Future<void> part(Future<void> Function() work) async {
      if (!identical(c, client)) return;
      try {
        await work();
      } on XtreamException catch (e) {
        if (identical(c, client)) refreshError ??= e.problem.message;
      }
      if (!identical(c, client)) return;
      await _loadLocal();
      partsDone++;
      notifyListeners();
    }

    await part(() async {
      final cats = await c.categories();
      final channels = await c.channels();
      if (channels.isNotEmpty || groups.isEmpty) store.saveCatalogue(src, cats, channels);
    });
    for (final k in TitleKind.values) {
      await part(() async {
        final cats = await c.titleCategories(k);
        final list = await c.titles(k);
        if (list.isNotEmpty || shelf(k).titles.isEmpty) store.saveTitles(src, k, cats, list);
      });
    }
    if (!identical(c, client)) return;
    refreshing = false;
    firstLoad = false;
    letterboxd.apply();
    notifyListeners();
    unawaited(checkAccount());
    unawaited(_loadSuggestions());
  }

  // Titles

  List<Title> versions(Title t) => _versions[t.key] ?? [t];
  Title? byKey(String key) => switch (_versions[key]) { null => null, final list => bestVersion(list.first) };

  /// Remembers the copy the viewer chose, such as the subtitled one, so the title comes back as that copy on every device.
  void keepCopy(Title t) {
    if (t.available && versions(t).length > 1 && store.preferred(source, t.key) != t.id) {
      store.setPreferred(source, t.key, t.id);
      _copies[t.key] = t.id;
    }
  }

  final _copies = <String, String?>{};
  static final _dubbed = RegExp(r'مدبلج|\bdub', caseSensitive: false), _subbed = RegExp(r'مترجم|\bsub', caseSensitive: false);

  /// The copy the viewer chose, or the one the settings prefer: language first, then quality, never above the chosen quality when there is a choice.
  Title bestVersion(Title t) {
    final list = versions(t);
    if (list.length < 2) return t;
    final kept = _copies.putIfAbsent(t.key, () => store.preferred(source, t.key));
    if (kept != null) {
      for (final v in list) {
        if (v.id == kept) return v;
      }
    }
    final lang = prefs.get(Pick.version) == 'dub' ? _dubbed : _subbed;
    final want = Quality.values.byName(prefs.get(Pick.quality)).index;
    int score(Title v) {
      final q = qualityOf(v.rawName).index;
      final about = '${v.rawName} ${shelf(v.kind).categoryNames[v.categoryId] ?? ''}';
      return (about.contains(lang) ? 100 : 0) + (q > want ? 20 - q : 40 + q);
    }

    var best = list.first;
    for (final v in list.skip(1)) {
      if (score(v) > score(best)) best = v;
    }
    return best;
  }

  /// The source's copy of a TMDB title, or the TMDB title itself when it has none.
  Title inSource(Title t) {
    if (t.available) return t;
    if (census.titleOf(t) case final known?) return known;
    final hit = _byTmdb[(t.tmdbId ?? -1) * 2 + t.kind.index];
    if (hit != null) return hit;
    for (final name in {t.rawName, t.name}) {
      if (name.isEmpty) continue;
      for (final y in t.year == null ? const <int?>[null] : [t.year, t.year! - 1, t.year! + 1]) {
        final found = byKey(titleKey(t.kind, name, y));
        if (found != null) return found;
      }
    }
    return t;
  }

  final _details = <String, Future<Details>>{};
  Future<Details> details(Title t) => _details['${t.kind.name}/${t.id}'] ??= _fetchDetails(t);

  Future<Details> _fetchDetails(Title t) async {
    var base = Details(rating: t.rating, year: t.year, poster: t.poster);
    final c = client;
    if (t.available && c != null) {
      try {
        base = await c.details(t);
      } on XtreamException {
        // Not remembered, so opening the title again asks again.
        unawaited(_details.remove('${t.kind.name}/${t.id}'));
      }
    }
    if (t.kind == TitleKind.series && base.episodes.isNotEmpty) {
      store.setEpisodeCount(source, t.key, base.episodes.length);
      _counts = store.episodeCounts(source);
    }
    final db = tmdb;
    if (db == null) return base;
    final id = (client == null ? null : store.match(source, t.key)) ??
        (t.available ? census.idOf(t) : null) ??
        base.tmdbId ??
        await db.find(Title(
            kind: t.kind, id: t.id, key: t.key, name: t.name, year: t.year ?? base.year, tmdbId: t.tmdbId));
    final more = id == null ? null : await db.details(t.kind, id);
    return more == null ? base : base.enrichedBy(more);
  }

  List<Title> similarTo(Title t, Details d) {
    final out = <String, Title>{};
    for (final s in d.similar) {
      final x = inSource(s);
      if (x.available && x.key != t.key) out[x.key] = x;
    }
    if (out.length < 6) {
      final rest = shelf(t.kind)
          .titles
          .where((x) => x.categoryId == t.categoryId && x.key != t.key && x.poster.isNotEmpty)
          .toList()
        ..sort((a, b) => b.rating.compareTo(a.rating));
      for (final x in rest.take(20)) {
        out[x.key] ??= x;
      }
    }
    return out.values.take(20).toList();
  }

  /// The viewer says which TMDB title this really is.
  void setMatch(Title t, int tmdbId) {
    store.setMatch(source, t.key, tmdbId);
    imdb.forget(t);
    for (final v in versions(t)) {
      unawaited(_details.remove('${v.kind.name}/${v.id}'));
    }
    notifyListeners();
  }

  bool inMyList(Title t) => myList.contains(t.key);
  void toggleMyList(Title t) {
    if (!inMyList(t)) keepCopy(t);
    store.setInMyList(source, t.key, !inMyList(t));
    reloadPersonal();
  }

  List<Title> get myTitles => myList.map(byKey).nonNulls.toList();

  /// Newest stop per movie or series.
  List<(Title, Progress)> get resumeItems {
    final seen = <String>{};
    return [
      for (final p in progress)
        if (seen.add(p.titleKey) && (p.resumable || p.upNext))
          if (byKey(p.titleKey) case final t?) (t, p),
    ];
  }

  Progress? progressOf(TitleKind kind, String itemId) =>
      progress.where((p) => p.kind == kind && p.itemId == itemId).firstOrNull;
  Progress? lastProgress(Title t) => progress.where((p) => p.titleKey == t.key).firstOrNull;

  /// Series being watched that got episodes since.
  List<Title> get newEpisodes {
    final out = <(Title, int)>[];
    _seen.forEach((key, items) {
      final t = byKey(key);
      if (t == null || t.kind != TitleKind.series) return;
      final last = items.values.fold(0, (m, v) => v > m ? v : m);
      final w = watchedOf(t);
      if (t.added * 1000000 > last && w.total > w.done && !w.all) out.add((t, t.added));
    });
    out.sort((a, b) => b.$2.compareTo(a.$2));
    return [for (final e in out) e.$1];
  }

  // Watched to the end

  Watched watchedOf(Title t) {
    final items = _seen[t.key];
    if (items == null || items.isEmpty) return const Watched();
    if (t.kind == TitleKind.movie) return const Watched(all: true, done: 1, total: 1);
    final whole = items[(0, 0)];
    final done = items.length - (whole == null ? 0 : 1);
    final total = _counts[t.key]?.$1 ?? 0;
    return Watched(all: (total > 0 && done >= total) || (whole != null && done == 0), done: done, total: total);
  }

  bool episodeSeen(Title t, Episode e) => _seen[t.key]?.containsKey((e.season, e.number)) ?? false;

  /// Marks a whole movie or series.
  Future<void> setSeen(Title t, bool on) async {
    if (t.kind == TitleKind.movie) {
      store.setSeen(source, t.key, const [(0, 0)], on);
      return reloadPersonal();
    }
    final d = await details(t);
    if (client == null) return;
    store.setSeen(source, t.key, [if (!on || d.episodes.isEmpty) (0, 0), for (final e in d.episodes) (e.season, e.number)], on);
    _queueNext(t, d.episodes);
    reloadPersonal();
  }

  void setEpisodesSeen(Title t, List<Episode> all, Iterable<Episode> which, bool on) {
    store.setSeen(source, t.key, [if (!on) (0, 0), for (final e in which) (e.season, e.number)], on);
    _queueNext(t, all);
    reloadPersonal();
  }

  /// Puts the episode after the last finished one in the continue row.
  void _queueNext(Title t, List<Episode> all) {
    final rows = store.progress(source).where((p) => p.titleKey == t.key).toList();
    for (final p in rows.where((p) => p.upNext)) {
      store.dropProgress(source, p);
    }
    final seen = store.seen(source)[t.key] ?? const <(int, int), int>{};
    if (seen.isEmpty || rows.any((p) => p.resumable && !seen.containsKey((p.season, p.episode)))) return;
    final last = all.lastIndexWhere((e) => seen.containsKey((e.season, e.number)));
    final next = all.skip(last + 1).where((e) => !seen.containsKey((e.season, e.number))).firstOrNull;
    if (last < 0 || next == null) return;
    store.saveProgress(
        source,
        Progress(
            kind: t.kind,
            itemId: next.id,
            titleKey: t.key,
            titleId: t.id,
            season: next.season,
            episode: next.number,
            position: 0,
            duration: 0,
            done: false,
            at: DateTime.now().microsecondsSinceEpoch));
  }

  /// [episodes] lets a finished episode hand over to the next one.
  void saveProgress(Progress p, {Title? title, List<Episode> episodes = const []}) {
    if (client == null || prefs.on(Flag.pauseHistory)) return;
    store.saveProgress(source, p);
    if (title != null && title.id == p.titleId) keepCopy(title);
    if (!p.done) return;
    store.addSeen(source, p.titleKey, p.season, p.episode);
    if (title != null && episodes.isNotEmpty) _queueNext(title, episodes);
  }

  /// Where to start an item: shared by every version of it when the settings say so.
  Progress? placeFor(Title t, Episode? e) {
    final share = prefs.on(Flag.sharePlace);
    return store
        .progress(source)
        .where((p) =>
            p.kind == t.kind &&
            // The number alone is not enough: another provider gives it to another film.
            ((p.itemId == (e?.id ?? t.id) && p.titleKey == t.key) ||
                ((share || p.itemId.startsWith('moved:')) && p.titleKey == t.key && p.season == (e?.season ?? 0) && p.episode == (e?.number ?? 0))))
        .firstOrNull;
  }

  void logWatching(TitleKind? kind, String about, int seconds) {
    if (client == null || prefs.on(Flag.pauseHistory)) return;
    final genre = genres.where((g) => g.matches(about)).firstOrNull?.name ?? '';
    store.logWatching(source, kind?.name ?? 'live', genre, seconds);
  }

  void clearHistory() {
    store.clearAllProgress(source);
    reloadPersonal();
  }

  // People

  final _people = <int, Future<PersonInfo?>>{};
  Future<PersonInfo?> person(int id) => _people[id] ??= () async {
        final p = await tmdb?.person(id);
        if (p == null) unawaited(_people.remove(id));
        return p;
      }();

  /// Finds the TMDB entry of a person the source only named.
  Future<int?> personId(Person p) async {
    if (p.id != null) return p.id;
    final found = await tmdb?.searchPeople(p.name) ?? const <Person>[];
    return (found.where((x) => loose(x.name) == loose(p.name)).firstOrNull ?? (found.length == 1 ? found.first : null))?.id;
  }

  bool isFollowed(int? id) => id != null && follows.any((f) => f.$1.id == id);
  void toggleFollow(Person p) {
    store.setFollow(p, !isFollowed(p.id));
    follows = store.follows();
    notifyListeners();
    unawaited(_loadFollowed());
  }

  Future<void> _loadFollowed() async {
    final src = source;
    final since = DateTime.now().subtract(const Duration(days: 45)).millisecondsSinceEpoch ~/ 1000;
    final out = <String, Title>{};
    for (final (p, _) in follows.take(15)) {
      final info = await person(p.id!);
      if (client == null || src != source) return;
      for (final w in info?.works ?? const <Work>[]) {
        final t = inSource(w.title);
        if (t.available && t.added >= since && !watchedOf(t).all) out[t.key] = t;
      }
    }
    fromFollowed = out.values.toList()..sort((a, b) => b.added.compareTo(a.added));
    notifyListeners();
  }

  void reloadPersonal() {
    if (client == null) return;
    _loadPersonal();
    unawaited(tips.watched());
    notifyListeners();
  }

  void forget(Title t) {
    store.clearProgress(source, t.key);
    reloadPersonal();
  }

  /// For the banner of the movies or the series page.
  List<Title> heroOf(TitleKind k) {
    final s = shelf(k);
    final have = s.trending.where((t) => t.available).take(8).toList();
    if (have.length >= 4) return have;
    return (s.newest.take(150).where((t) => t.poster.isNotEmpty && t.rating < 9.9).toList()
          ..sort((a, b) => b.rating.compareTo(a.rating)))
        .take(8)
        .toList();
  }

  List<Title> get heroTitles {
    final have = <Title>[
      for (var i = 0; i < 20; i++)
        for (final s in [movies, series])
          if (i < s.trending.length && s.trending[i].available) s.trending[i],
    ];
    if (have.length >= 4) return have.take(8).toList();
    final fresh = [...movies.newest.take(150), ...series.newest.take(80)]
        .where((t) => t.poster.isNotEmpty && t.rating < 9.9)
        .toList()
      ..sort((a, b) => b.rating.compareTo(a.rating));
    return fresh.take(8).toList();
  }

  String about(Title t) => '${t.genre} ${shelf(t.kind).categoryNames[t.categoryId] ?? ''}';

  Future<void> _loadSuggestions() async {
    final src = source;
    final db = tmdb;
    bool gone() => client == null || src != source || !identical(db, tmdb);
    if (Census.here) {
      try {
        await census.open();
      } catch (_) {
        // Pages look by name then.
      }
      if (gone()) return;
      census.begin();
    }
    if (db != null) {
      for (final k in TitleKind.values) {
        final list = await db.trending(k);
        if (gone()) return;
        shelf(k).trending = list.map(inSource).toList();
      }
      notifyListeners();
    }
    unawaited(_loadFollowed());
    // Series being watched whose listing changed: count their episodes again.
    final changed = [
      for (final key in _seen.keys)
        if (byKey(key) case final t? when t.kind == TitleKind.series && t.added * 1000000 > (_counts[key]?.$2 ?? 0)) t,
    ];
    for (final t in changed.take(12)) {
      await details(t);
      if (gone()) return;
    }
    final watched = {for (final p in progress) p.titleKey, ..._seen.keys};
    final seeds = {...progress.map((p) => p.titleKey), ...myList}.map(byKey).nonNulls.take(6).toList();
    final score = <String, double>{};
    final why = <String, String>{};
    void vote(Title t, double points) {
      if (t.available && !watched.contains(t.key) && !myList.contains(t.key)) {
        score[t.key] = (score[t.key] ?? 0) + points;
      }
    }

    for (final (n, seed) in seeds.indexed) {
      if (db != null) {
        final d = await details(seed);
        if (gone()) return;
        for (final (i, s) in d.similar.indexed) {
          if (!Suggest.worthy(s, least: 6.5, votes: 200)) continue;
          final t = inSource(s);
          vote(t, (20 - i) / 10 + (seeds.length - n) / 6);
          why[t.key] ??= seed.name;
        }
      }
      final wanted = genres.where((g) => g.matches(about(seed))).toList();
      final good = await suggest.best(seed.kind);
      if (gone()) return;
      for (final t in good) {
        if (wanted.any((g) => g.matches(about(t)))) vote(t, .4);
      }
    }
    suggest.alike = why;
    final keys = score.keys.toList()..sort((a, b) => score[b]!.compareTo(score[a]!));
    recommended = keys.map(byKey).nonNulls.take(30).toList();
    notifyListeners();
  }

  List<Title> searchTitles(String text) {
    final q = SmartQuery(text);
    if (q.isEmpty) return const [];
    final keys = _looseKeys ??= {
      for (final k in TitleKind.values)
        for (final t in shelf(k).titles) t.key: loose(t.key),
    };
    List<Title> look({bool forgiving = false}) => [
          for (final k in TitleKind.values)
            for (final t in shelf(k).titles)
              if (q.matches(t, shelf(k).categoryNames[t.categoryId] ?? '', key: keys[t.key], forgiving: forgiving)) t,
        ];
    var out = look();
    if (out.isEmpty && q.words.isNotEmpty) out = look(forgiving: true);
    final phrase = '/${q.words.join(' ')}/';
    int exact(Title t) => q.words.isNotEmpty && (keys[t.key] ?? '').contains(phrase) ? 1 : 0;
    out.sort((a, b) {
      final e = exact(b).compareTo(exact(a));
      if (e != 0) return e;
      return q.fresh || a.rating == b.rating ? b.added.compareTo(a.added) : b.rating.compareTo(a.rating);
    });
    return out.take(200).toList();
  }

  Map<String, String>? _looseKeys;

  /// People and titles TMDB knows by this text, whatever language it is in. Titles are the source's own copies.
  Future<(List<Person>, List<Title>)> searchOnline(String text) async {
    final db = tmdb;
    final words = SmartQuery(text).words.join(' ');
    if (db == null || words.length < 3) return (const <Person>[], const <Title>[]);
    final people = db.searchPeople(text.trim());
    final lists = [for (final k in TitleKind.values) await db.searchTitles(k, text.trim())];
    final found = {
      for (final t in lists.expand((l) => l).map(inSource))
        if (t.available) t.key: t,
    };
    return (await people, found.values.toList());
  }

  // Home rows

  void _loadRows() {
    HomeRow? row(String n) => HomeRow.values.where((r) => r.name == n).firstOrNull;
    final saved = (store.setting('row_order') ?? '').split(',').map(row).nonNulls;
    rowOrder = {...saved, ...HomeRow.values}.toList();
    hiddenRows = (store.setting('row_hidden') ?? '').split(',').map(row).nonNulls.toSet();
  }

  void setRows(List<HomeRow> order, Set<HomeRow> hidden) {
    store.setSetting('row_order', order.map((r) => r.name).join(','));
    store.setSetting('row_hidden', hidden.map((r) => r.name).join(','));
    _loadRows();
    notifyListeners();
  }

  // Channels

  bool isDead(ChannelGroup g) => g.variants.every((v) => dead.contains(v.channel.id));
  List<ChannelGroup> get favoriteGroups => _groupsOf(favorites);
  List<ChannelGroup> _groupsOf(Set<String> keys) {
    final found = {
      for (final g in groups)
        if (keys.contains(g.key)) g.key: g,
    };
    return keys.map((k) => found[k]).nonNulls.toList();
  }

  Iterable<ChannelGroup> _named(Iterable<ChannelGroup> list, String text) {
    final words = loose(normalize(text)).split(' ').where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) return list;
    return list.where((g) {
      final name = loose(normalize(g.name));
      return words.every(name.contains);
    });
  }

  List<ChannelGroup> searchChannels(String text) => normalize(text).isEmpty
      ? const []
      : _named(groups, text).where((g) => showDead || !isDead(g)).take(60).toList();

  List<ChannelGroup> get visible {
    Iterable<ChannelGroup> list = groups;
    if (category == favoritesCategory) {
      list = favoriteGroups;
    } else if (category == recentsCategory) {
      list = _groupsOf(recents.toSet());
    } else if (category != allCategory) {
      list = list.where((g) => g.inCategory(category));
    }
    if (!showDead) list = list.where((g) => !isDead(g));
    return _named(list, query).toList();
  }

  void selectCategory(String id) {
    category = id;
    store.setSetting('live_category:$source', id);
    notifyListeners();
  }

  void search(String text) {
    query = text;
    notifyListeners();
  }

  void toggleFavorite(ChannelGroup g) {
    store.setFavorite(source, g.key, !favorites.contains(g.key));
    favorites = store.favorites(source);
    notifyListeners();
  }

  void watched(ChannelGroup g) {
    store.addRecent(source, g.key);
    recents = store.recents(source);
    notifyListeners();
  }

  void reportHealth(String channelId, {required bool works}) {
    if (client == null) return;
    works ? store.reportWorking(source, channelId) : store.reportFailure(source, channelId);
    final next = store.dead(source);
    if (next.length != dead.length) {
      dead = next;
      notifyListeners();
    }
  }

  // Programme guide: small cache, at most two requests at a time.
  final _guide = <String, (DateTime, Future<List<Programme>>)>{};
  int _running = 0;
  final _waiting = <Completer<void>>[];

  Future<List<Programme>> guide(ChannelGroup g) {
    final id = g.variants.first.channel.id;
    final hit = _guide[id];
    if (hit != null && DateTime.now().difference(hit.$1) < const Duration(minutes: 10)) return hit.$2;
    final f = _fetchGuide(id);
    _guide[id] = (DateTime.now(), f);
    return f;
  }

  Future<List<Programme>> _fetchGuide(String id) async {
    if (_running >= 2) {
      final turn = Completer<void>();
      _waiting.add(turn);
      await turn.future;
    }
    _running++;
    try {
      final now = DateTime.now();
      final list = await client?.shortGuide(id) ?? const <Programme>[];
      return list.where((p) => p.end.isAfter(now)).toList();
    } on XtreamException {
      return const [];
    } finally {
      _running--;
      if (_waiting.isNotEmpty) _waiting.removeAt(0).complete();
    }
  }
}

class AppScope extends InheritedNotifier<AppState> {
  const AppScope({super.key, required AppState state, required super.child}) : super(notifier: state);
  static AppState of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;
  static AppState read(BuildContext context) => context.getInheritedWidgetOfExactType<AppScope>()!.notifier!;
}
