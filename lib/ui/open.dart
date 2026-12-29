import 'dart:async';

import 'package:flutter/material.dart' hide Title;
import 'package:url_launcher/url_launcher.dart';

import '../core/theme.dart';
import '../data/letterboxd_client.dart';
import '../data/models.dart';
import '../state/app_state.dart';
import '../state/playback.dart';
import '../state/prefs.dart';
import 'person_page.dart';
import 'player_page.dart';
import 'title_page.dart';
import 'vod_player_page.dart';
import 'window.dart';

/// Pages fade in, quicker than the platform default.
Future<void> push(BuildContext context, Widget page) => Navigator.of(context).push(_fade(page));

PageRoute<void> _fade(Widget page) => PageRouteBuilder<void>(
      transitionDuration: const Duration(milliseconds: 220),
      reverseTransitionDuration: const Duration(milliseconds: 160),
      pageBuilder: (_, __, ___) => page,
      transitionsBuilder: (_, a, __, child) => FadeTransition(opacity: a, child: child),
    );

/// Opens a title's page as the copy the viewer keeps or prefers. [exact] opens [t] itself, as from its own category.
void openTitle(BuildContext context, Title t, {bool exact = false}) =>
    unawaited(push(context, EscapeOut(child: TitlePage(title: exact ? t : AppScope.read(context).bestVersion(t)))));
void openPerson(BuildContext context, Person p) => unawaited(push(context, EscapeOut(child: PersonPage(person: p))));

/// Takes the place of the player, which closes and keeps its stopping place.
void openTitleInstead(BuildContext context, Title t) =>
    unawaited(Navigator.of(context).pushReplacement(_fade(EscapeOut(child: TitlePage(title: AppScope.read(context).bestVersion(t))))));
void openPersonInstead(BuildContext context, Person p) =>
    unawaited(Navigator.of(context).pushReplacement(_fade(EscapeOut(child: PersonPage(person: p)))));

/// With [playing], the channel already on screen carries on without connecting again.
Future<void> openChannel(BuildContext context, List<ChannelGroup> groups, int index, {Playback? playing}) =>
    push(context, PlayerPage(state: AppScope.read(context), groups: groups, index: index, playing: playing));

void playMovie(BuildContext context, Title t, {bool fromStart = false}) =>
    unawaited(_playMovie(context, t, fromStart: fromStart));

Future<void> _playMovie(BuildContext context, Title t, {required bool fromStart}) async {
  final s = AppScope.read(context);
  final began = DateTime.now().microsecondsSinceEpoch;
  await push(context, VodPlayerPage(state: s, title: t, episodes: const [], index: 0, fromStart: fromStart));
  // Finished it just now: offer to rate it.
  if (s.client == null || s.letterboxd.me == null) return;
  if (!s.store.progress(s.source).any((p) => p.titleKey == t.key && p.done && p.at > began)) return;
  final id = (await s.details(t)).tmdbId;
  if (id == null || !context.mounted) return;
  ScaffoldMessenger.maybeOf(context)
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
        width: 520,
        duration: const Duration(seconds: 15),
        content: Text('خلصت ${t.name}، شكد تنطيه؟'),
        action: SnackBarAction(label: 'قيّمه بـ Letterboxd', textColor: C.redText, onPressed: () => rateFilm(id))));
}

void rateFilm(int tmdbId) => unawaited(launchUrl(LetterboxdClient.filmPage(tmdbId)));

void playEpisode(BuildContext context, Title t, List<Episode> episodes, int index) => unawaited(
    push(context, VodPlayerPage(state: AppScope.read(context), title: t, episodes: episodes, index: index)));

/// The version to play: chosen by the settings, or asked for.
Future<Title?> chooseVersion(BuildContext context, Title t) async {
  final s = AppScope.read(context);
  final list = s.versions(t);
  if (list.length < 2) return t;
  if (s.prefs.on(Flag.autoVersion)) return s.bestVersion(t);
  return showDialog<Title>(
    context: context,
    builder: (d) => SimpleDialog(title: Text('أي نسخة من ${t.name}؟'), children: [
      for (final v in list)
        SimpleDialogOption(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
          onPressed: () => Navigator.pop(d, v),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(v.rawName),
            Text(s.shelf(v.kind).categoryNames[v.categoryId] ?? '', style: const TextStyle(color: C.muted, fontSize: 13)),
          ]),
        ),
    ]),
  );
}

/// Plays from wherever the viewer is: the stopping place, the next episode, or the start.
Future<void> playTitle(BuildContext context, Title t) async {
  final s = AppScope.read(context);
  final p = s.lastProgress(t);
  if (p != null && (p.resumable || p.upNext)) return resume(context, t, p);
  final v = await chooseVersion(context, t);
  if (v == null || !context.mounted) return;
  if (t.kind == TitleKind.movie) return playMovie(context, v);
  final d = await s.details(v);
  if (!context.mounted) return;
  if (d.episodes.isEmpty) return openTitle(context, v, exact: true);
  final next = d.episodes.indexWhere((e) => !s.episodeSeen(v, e));
  playEpisode(context, v, d.episodes, next < 0 ? 0 : next);
}

/// Goes straight back to where the viewer stopped.
Future<void> resume(BuildContext context, Title t, Progress p) async {
  final state = AppScope.read(context);
  final version = state.versions(t).where((v) => v.id == p.titleId).firstOrNull ?? t;
  if (t.kind == TitleKind.movie) return playMovie(context, version);
  final d = await state.details(version);
  if (!context.mounted) return;
  var i = d.episodes.indexWhere((e) => e.id == p.itemId);
  if (i < 0) i = d.episodes.indexWhere((e) => e.season == p.season && e.number == p.episode);
  i < 0 ? openTitle(context, version, exact: true) : playEpisode(context, version, d.episodes, i);
}
