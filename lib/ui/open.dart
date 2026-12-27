import 'dart:async';

import 'package:flutter/material.dart' hide Title;

import '../data/models.dart';
import '../state/app_state.dart';
import 'player_page.dart';
import 'title_page.dart';
import 'vod_player_page.dart';

void _push(BuildContext context, Widget page) =>
    unawaited(Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page)));

void openTitle(BuildContext context, Title t) => _push(context, TitlePage(title: t));

void openChannel(BuildContext context, List<ChannelGroup> groups, int index) =>
    _push(context, PlayerPage(state: AppScope.read(context), groups: groups, index: index));

void playMovie(BuildContext context, Title t, {bool fromStart = false}) => _push(
    context,
    VodPlayerPage(
        state: AppScope.read(context), title: t, episodes: const [], index: 0, fromStart: fromStart));

void playEpisode(BuildContext context, Title t, List<Episode> episodes, int index) =>
    _push(context, VodPlayerPage(state: AppScope.read(context), title: t, episodes: episodes, index: index));

/// Goes straight back to where the viewer stopped.
Future<void> resume(BuildContext context, Title t, Progress p) async {
  final state = AppScope.read(context);
  final version = state.versions(t).where((v) => v.id == p.titleId).firstOrNull ?? t;
  if (t.kind == TitleKind.movie) return playMovie(context, version);
  final d = await state.details(version);
  if (!context.mounted) return;
  final i = d.episodes.indexWhere((e) => e.id == p.itemId);
  i < 0 ? openTitle(context, version) : playEpisode(context, version, d.episodes, i);
}
