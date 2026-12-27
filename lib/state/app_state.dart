import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../core/theme.dart';
import '../data/grouping.dart';
import '../data/models.dart';
import '../data/store.dart';
import '../data/xtream_client.dart';

const allCategory = 'all', favoritesCategory = 'favorites', recentsCategory = 'recents';

class AppState extends ChangeNotifier {
  AppState(this.store, {FlutterSecureStorage? secure}) : _secure = secure ?? const FlutterSecureStorage();
  final Store store;
  final FlutterSecureStorage _secure;
  static const _loginKey = 'xtream_login';

  XtreamClient? client;
  bool ready = false, refreshing = false;
  String? refreshError;
  List<Category> categories = const [];
  List<ChannelGroup> groups = const [];
  Set<String> favorites = {}, dead = {};
  List<String> recents = [];
  String category = allCategory, query = '';
  bool showDead = false;
  int accentIndex = 0;

  Color get accent => C.accents[accentIndex];
  String get source => client!.login.sourceKey;

  Future<void> init() async {
    accentIndex = (int.tryParse(store.setting('accent') ?? '') ?? 0).clamp(0, C.accents.length - 1);
    try {
      final saved = await _secure.read(key: _loginKey);
      if (saved != null) {
        client = XtreamClient(XtreamLogin.fromJson(jsonDecode(saved) as Map<String, dynamic>));
        _loadLocal();
      }
    } catch (_) {
      client = null; // Unreadable saved login: ask for it again.
    }
    ready = true;
    notifyListeners();
    if (client != null) {
      final at = store.fetchedAt(source);
      if (groups.isEmpty || at == null || DateTime.now().difference(at) > const Duration(hours: 12)) {
        unawaited(refresh());
      }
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
    _loadLocal();
    notifyListeners();
    unawaited(refresh());
  }

  Future<void> signOut() async {
    await _secure.delete(key: _loginKey);
    client?.close();
    client = null;
    groups = const [];
    categories = const [];
    _guide.clear();
    notifyListeners();
  }

  void _loadLocal() {
    categories = store.categories(source);
    groups = groupChannels(store.channels(source), categories);
    favorites = store.favorites(source);
    recents = store.recents(source);
    dead = store.dead(source);
  }

  Future<void> refresh() async {
    final c = client;
    if (c == null || refreshing) return;
    refreshing = true;
    refreshError = null;
    notifyListeners();
    try {
      final cats = await c.categories();
      final channels = await c.channels();
      if (!identical(c, client)) return;
      if (channels.isEmpty && groups.isNotEmpty) throw const XtreamException(XtreamProblem.badReply);
      store.saveCatalogue(source, cats, channels);
      _loadLocal();
    } on XtreamException catch (e) {
      if (identical(c, client)) refreshError = e.problem.message;
    } finally {
      refreshing = false;
      notifyListeners();
    }
  }

  bool isDead(ChannelGroup g) => g.variants.every((v) => dead.contains(v.channel.id));

  List<ChannelGroup> get visible {
    Iterable<ChannelGroup> list = groups;
    if (category == favoritesCategory) {
      list = list.where((g) => favorites.contains(g.key));
    } else if (category == recentsCategory) {
      final byKey = {for (final g in groups) g.key: g};
      list = recents.map((k) => byKey[k]).nonNulls;
    } else if (category != allCategory) {
      list = list.where((g) => g.inCategory(category));
    }
    if (!showDead) list = list.where((g) => !isDead(g));
    final words = normalize(query).split(' ').where((w) => w.isNotEmpty).toList();
    if (words.isNotEmpty) list = list.where((g) => words.every(normalize(g.name).contains));
    return list.toList();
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
    final on = !favorites.contains(g.key);
    store.setFavorite(source, g.key, on);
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
