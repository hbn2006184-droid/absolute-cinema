import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart' hide Title;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../core/theme.dart';
import '../data/genres.dart';
import '../data/grouping.dart';
import '../data/models.dart';
import '../data/store.dart';
import '../data/tmdb_client.dart';
import '../data/xtream_client.dart';

const allCategory = 'all', favoritesCategory = 'favorites', recentsCategory = 'recents';

enum HomeRow {
  resume('إكمال المشاهدة'),
  pick('شنو أشوف؟'),
  tv('على قنواتك هسه'),
  newEpisodes('حلقات جديدة إلك'),
  recentChannels('شوهد مؤخراً'),
  myList('قائمتي'),
  topMovies('الأفلام الرائجة'),
  topSeries('المسلسلات الرائجة'),
  recommended('مقترح إلك'),
  newMovies('أفلام مضافة حديثاً'),
  newSeries('مسلسلات مضافة حديثاً'),
  newChannels('قنوات مضافة حديثاً');

  const HomeRow(this.label);
  final String label;
}

/// The titles of one kind in the source.
class Shelfful {
  List<Title> titles = const [], newest = const [], top = const [], trending = const [];
  List<Category> categories = const [];
  Map<String, String> categoryNames = const {};
}

class AppState extends ChangeNotifier {
  AppState(this.store, {FlutterSecureStorage? secure}) : _secure = secure ?? const FlutterSecureStorage();
  final Store store;
  final FlutterSecureStorage _secure;
  static const _loginKey = 'xtream_login', _tmdbKey = 'tmdb_token';

  XtreamClient? client;
  TmdbClient? tmdb;
  bool ready = false, refreshing = false;
  String? refreshError;
  int accentIndex = 0;

  List<Category> categories = const [];
  List<ChannelGroup> groups = const [], newChannels = const [];
  Set<String> favorites = {}, dead = {};
  List<String> recents = [];
  String category = allCategory, query = '';
  bool showDead = false;

  final movies = Shelfful(), series = Shelfful();
  Map<String, List<Title>> _versions = {};
  Map<int, Title> _byTmdb = {};
  List<String> myList = [];
  List<Progress> progress = [];
  List<Title> recommended = const [];
  List<HomeRow> rowOrder = HomeRow.values;
  Set<HomeRow> hiddenRows = {};

  Color get accent => C.accents[accentIndex];
  String get source => client!.login.sourceKey;
  Shelfful shelf(TitleKind k) => k == TitleKind.movie ? movies : series;

  Future<void> init() async {
    accentIndex = (int.tryParse(store.setting('accent') ?? '') ?? 0).clamp(0, C.accents.length - 1);
    _loadRows();
    try {
      final token = await _secure.read(key: _tmdbKey);
      if (token != null) tmdb = TmdbClient(token, store);
      final saved = await _secure.read(key: _loginKey);
      if (saved != null) client = XtreamClient(XtreamLogin.fromJson(jsonDecode(saved) as Map<String, dynamic>));
    } catch (_) {
      client = null; // Unreadable saved login: ask for it again.
    }
    if (client != null) await _loadLocal();
    ready = true;
    notifyListeners();
    if (client == null) return;
    final at = store.fetchedAt(source);
    final stale = at == null || DateTime.now().difference(at) > const Duration(hours: 12);
    if (stale || groups.isEmpty || (movies.titles.isEmpty && series.titles.isEmpty)) {
      unawaited(refresh());
    } else {
      unawaited(_loadSuggestions());
    }
  }

  Future<void> signIn(String server, String username, String password) async {
    final login = parseLogin(server, username, password);
    if (login.username.isEmpty || login.password.isEmpty) throw const XtreamException(XtreamProblem.badLogin);
    final next = XtreamClient(login);
    try {
      await next.signIn();
      await _secure.write(key: _loginKey, value: jsonEncode(login.toJson()));
    } catch (_) {
      next.close();
      rethrow;
    }
    client = next;
    category = allCategory;
    query = '';
    await _loadLocal();
    notifyListeners();
    unawaited(refresh());
  }

  Future<void> signOut() async {
    await _secure.delete(key: _loginKey);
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
      tmdb = null;
    } else {
      final next = TmdbClient(token, store);
      final ok = await next.accepted();
      if (ok != true) {
        next.close();
        return ok == null ? 'ما كدرنا نوصل لـ TMDB، تأكد من النت' : 'TMDB رفض المفتاح، تأكد إنك نسخته كامل';
      }
      await _secure.write(key: _tmdbKey, value: token);
      tmdb?.close();
      tmdb = next;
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
    final grouped = await groupInBackground(store.channels(src), cats);
    if (client == null || src != source) return;
    categories = cats;
    apply(grouped, {for (final k in TitleKind.values) k: store.titles(src, k)},
        {for (final k in TitleKind.values) k: store.categories(src, k.name)});
  }

  /// Puts a loaded catalogue in place and works out the lists the pages show.
  void apply(List<ChannelGroup> grouped, Map<TitleKind, List<Title>> titles, Map<TitleKind, List<Category>> cats) {
    groups = grouped;
    int added(ChannelGroup g) => g.variants.fold(0, (m, v) => v.channel.added > m ? v.channel.added : m);
    newChannels = ([...groups]..sort((a, b) => added(b).compareTo(added(a)))).take(24).toList();
    favorites = store.favorites(source);
    recents = store.recents(source);
    dead = store.dead(source);
    _versions = {};
    _byTmdb = {};
    for (final k in TitleKind.values) {
      final distinct = <Title>[];
      for (final t in titles[k] ?? const <Title>[]) {
        final list = _versions[t.key] ??= [];
        if (list.isEmpty) distinct.add(t);
        list.add(t);
        if (t.tmdbId case final id?) _byTmdb[id * 2 + k.index] ??= t;
      }
      final top = distinct.where((t) => t.rating >= 5 && t.rating < 9.9 && t.poster.isNotEmpty).toList()
        ..sort((a, b) => b.rating.compareTo(a.rating));
      shelf(k)
        ..titles = distinct
        ..categories = cats[k] ?? const []
        ..categoryNames = {for (final c in cats[k] ?? const <Category>[]) c.id: c.name}
        ..newest = ([...distinct]..sort((a, b) => b.added.compareTo(a.added)))
        ..top = top.take(300).toList();
    }
    _loadPersonal();
  }

  void _loadPersonal() {
    myList = store.myList(source);
    progress = store.progress(source);
  }

  Future<void> refresh() async {
    final c = client;
    if (c == null || refreshing) return;
    refreshing = true;
    refreshError = null;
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
    notifyListeners();
    unawaited(_loadSuggestions());
  }

  // Titles

  List<Title> versions(Title t) => _versions[t.key] ?? [t];
  Title? byKey(String key) => _versions[key]?.first;

  /// The source's copy of a TMDB title, or the TMDB title itself when it has none.
  Title inSource(Title t) {
    if (t.available) return t;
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
    final db = tmdb;
    if (db == null) return base;
    final id = base.tmdbId ??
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

  bool inMyList(Title t) => myList.contains(t.key);
  void toggleMyList(Title t) {
    store.setInMyList(source, t.key, !inMyList(t));
    reloadPersonal();
  }

  List<Title> get myTitles => myList.map(byKey).nonNulls.toList();

  /// Newest stop per movie or series.
  List<(Title, Progress)> get resumeItems {
    final seen = <String>{};
    return [
      for (final p in progress)
        if (seen.add(p.titleKey) && p.resumable)
          if (byKey(p.titleKey) case final t?) (t, p),
    ];
  }

  Progress? progressOf(TitleKind kind, String itemId) =>
      progress.where((p) => p.kind == kind && p.itemId == itemId).firstOrNull;
  Progress? lastProgress(Title t) => progress.where((p) => p.titleKey == t.key).firstOrNull;

  List<Title> get newEpisodes {
    final seen = <String>{};
    return [
      for (final p in progress)
        if (p.kind == TitleKind.series && seen.add(p.titleKey))
          if (byKey(p.titleKey) case final t? when t.added * 1000000 > p.at) t,
    ];
  }

  void saveProgress(Progress p) {
    if (client != null) store.saveProgress(source, p);
  }

  void reloadPersonal() {
    if (client == null) return;
    _loadPersonal();
    notifyListeners();
  }

  void forget(Title t) {
    store.clearProgress(source, t.key);
    reloadPersonal();
  }

  void markSeen(Title t) {
    saveProgress(Progress(
        kind: t.kind,
        itemId: 'seen-${t.id}',
        titleKey: t.key,
        titleId: t.id,
        position: 0,
        duration: 0,
        done: true,
        at: DateTime.now().microsecondsSinceEpoch));
    reloadPersonal();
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
    if (db != null) {
      for (final k in TitleKind.values) {
        final list = await db.trending(k);
        if (gone()) return;
        shelf(k).trending = list.map(inSource).toList();
      }
      notifyListeners();
    }
    final watched = {for (final p in progress) p.titleKey};
    final seeds = {...progress.map((p) => p.titleKey), ...myList}.map(byKey).nonNulls.take(6).toList();
    final score = <String, double>{};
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
          vote(inSource(s), (20 - i) / 10 + (seeds.length - n) / 6);
        }
      }
      final wanted = genres.where((g) => g.matches(about(seed))).toList();
      for (final t in shelf(seed.kind).top) {
        if (wanted.any((g) => g.matches(about(t)))) vote(t, t.rating / 20);
      }
    }
    final keys = score.keys.toList()..sort((a, b) => score[b]!.compareTo(score[a]!));
    recommended = keys.map(byKey).nonNulls.take(30).toList();
    notifyListeners();
  }

  List<Title> searchTitles(String text) {
    final q = SmartQuery(text);
    if (q.isEmpty) return const [];
    final out = <Title>[
      for (final k in TitleKind.values)
        for (final t in shelf(k).titles)
          if (q.matches(t, shelf(k).categoryNames[t.categoryId] ?? '')) t,
    ];
    final phrase = '/${q.words.join(' ')}/';
    int exact(Title t) => q.words.isNotEmpty && t.key.contains(phrase) ? 1 : 0;
    out.sort((a, b) {
      final e = exact(b).compareTo(exact(a));
      if (e != 0) return e;
      return q.fresh || a.rating == b.rating ? b.added.compareTo(a.added) : b.rating.compareTo(a.rating);
    });
    return out.take(200).toList();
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
  List<ChannelGroup> get recentGroups => _groupsOf(recents.take(16).toSet());
  List<ChannelGroup> get favoriteGroups => _groupsOf(favorites);
  List<ChannelGroup> _groupsOf(Set<String> keys) {
    final found = {
      for (final g in groups)
        if (keys.contains(g.key)) g.key: g,
    };
    return keys.map((k) => found[k]).nonNulls.toList();
  }

  Iterable<ChannelGroup> _named(Iterable<ChannelGroup> list, String text) {
    final words = normalize(text).split(' ').where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) return list;
    return list.where((g) {
      final name = normalize(g.name);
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
    notifyListeners();
  }

  void search(String text) {
    query = text;
    notifyListeners();
  }

  void toggleShowDead() {
    showDead = !showDead;
    notifyListeners();
  }

  void toggleFavorite(ChannelGroup g) {
    store.setFavorite(source, g.key, !favorites.contains(g.key));
    favorites = store.favorites(source);
    notifyListeners();
  }

  void setAccent(int i) {
    accentIndex = i;
    store.setSetting('accent', '$i');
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
