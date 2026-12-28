import 'dart:convert';

import 'package:crypto/crypto.dart';

enum Quality {
  sd('SD'), normal('عادي'), hd('HD'), fhd('FHD'), uhd('4K');

  const Quality(this.label);
  final String label;
}

class XtreamLogin {
  const XtreamLogin({required this.server, required this.username, required this.password});
  final Uri server;
  final String username;
  final String password;

  /// Identifies the source in local data and later in sync without revealing it.
  String get sourceKey => sha256.convert(utf8.encode('$server|$username')).toString().substring(0, 32);

  Map<String, String> toJson() => {'server': '$server', 'username': username, 'password': password};
  static XtreamLogin fromJson(Map<String, dynamic> j) => XtreamLogin(
      server: Uri.parse(j['server'] as String), username: j['username'] as String, password: j['password'] as String);

  @override
  String toString() => 'XtreamLogin(hidden)';
}

class Category {
  const Category(this.id, this.name);
  final String id;
  final String name;
}

class Channel {
  const Channel({required this.id, required this.name, required this.categoryId, this.logo = '', this.added = 0});
  final int added;
  final String id;
  final String name;
  final String categoryId;
  final String logo;
}

class ChannelVariant {
  const ChannelVariant(this.channel, this.quality);
  final Channel channel;
  final Quality quality;
}

/// One channel as the viewer sees it, with its quality variants, best first.
class ChannelGroup {
  const ChannelGroup({required this.key, required this.name, required this.logo, required this.variants});
  final String key;
  final String name;
  final String logo;
  final List<ChannelVariant> variants;
  bool inCategory(String id) => variants.any((v) => v.channel.categoryId == id);
}

class Programme {
  const Programme(this.title, this.start, this.end);
  final String title;
  final DateTime start;
  final DateTime end;
  double progress(DateTime now) {
    final total = end.difference(start).inSeconds;
    return total <= 0 ? 0 : (now.difference(start).inSeconds / total).clamp(0.0, 1.0);
  }
}

enum TitleKind {
  movie('فلم'), series('مسلسل');

  const TitleKind(this.label);
  final String label;
}

/// A movie or series in a source's catalogue, or a TMDB title the source lacks.
class Title {
  const Title({
    required this.kind, required this.id, required this.key, required this.name, this.rawName = '',
    this.poster = '', this.rating = 0, this.year, this.categoryId = '', this.added = 0, this.genre = '',
    this.tmdbId, this.ext = 'mp4', this.available = true, this.votes = 0,
  });
  final TitleKind kind;
  final String id;

  /// Same for every version of one title.
  final String key;
  final String name, rawName, poster, categoryId, genre, ext;
  final double rating;
  final int? year, tmdbId;
  final int added;
  final bool available;

  /// How many people rated it. Only TMDB says.
  final int votes;
}

class Person {
  const Person(this.name, {this.role = '', this.photo = '', this.id});
  final String name, role, photo;

  /// TMDB number, or null when only the source named them.
  final int? id;
}

/// One title a person worked on.
class Work {
  const Work(this.title, {this.acted = false, this.directed = false, this.popularity = 0, this.role = ''});
  final Title title;
  final bool acted, directed;
  final double popularity;
  final String role;
}

class PersonInfo {
  const PersonInfo({required this.id, required this.name, this.photo = '', this.about = '', this.born, this.died,
      this.place = '', this.works = const []});
  final int id;
  final String name, photo, about, place;
  final DateTime? born, died;
  final List<Work> works;

  int? age(DateTime now) {
    final b = born;
    if (b == null) return null;
    final end = died ?? now;
    final had = end.month > b.month || (end.month == b.month && end.day >= b.day);
    return end.year - b.year - (had ? 0 : 1);
  }
}

/// What the source says about the subscription.
class AccountInfo {
  const AccountInfo({this.expires, this.maxConnections = 0, this.activeConnections = 0});
  final DateTime? expires;

  /// Zero when the source does not say.
  final int maxConnections, activeConnections;
  int? daysLeft(DateTime now) => expires == null ? null : (expires!.difference(now).inMinutes / 1440).ceil();
  bool get full => maxConnections > 0 && activeConnections >= maxConnections;
}

/// How much of a title was watched to the end.
class Watched {
  const Watched({this.all = false, this.done = 0, this.total = 0});
  final bool all;
  final int done, total;
}

class Episode {
  const Episode({required this.id, required this.season, required this.number, required this.title,
      this.ext = 'mp4', this.image = '', this.plot = '', this.seconds = 0});
  final String id, title, ext, image, plot;
  final int season, number, seconds;
}

/// A trailer or another short video about a title, on YouTube.
class ClipInfo {
  const ClipInfo(this.id, this.name, this.type);
  final String id, name, type;
  String get picture => 'https://i.ytimg.com/vi/$id/hqdefault.jpg';
}

class Details {
  const Details({this.plot = '', this.genres = const [], this.director = '', this.crew = const [], this.cast = const [], this.trailer = '',
      this.backdrop = '', this.tall = '', this.poster = '', this.logo = '', this.minutes = 0, this.year, this.rating = 0,
      this.age = '', this.episodes = const [], this.similar = const [], this.tmdbId, this.originalName = '',
      this.clips = const [], this.language = '', this.released = '', this.status = ''});
  final List<ClipInfo> clips;

  /// Facts for the foot of the page, already in words.
  final String language, released, status;
  final String plot, director, trailer, backdrop, poster, logo, age;

  /// An upright picture with no words on it.
  final String tall;

  /// The name in the title's own language, from TMDB.
  final String originalName;
  final List<String> genres;

  /// Directors of a movie, or the makers of a series.
  final List<Person> crew;
  final List<Person> cast;
  final int minutes;
  final int? year, tmdbId;
  final double rating;
  final List<Episode> episodes;
  final List<Title> similar;

  List<int> get seasons => ({for (final e in episodes) e.season}.toList())..sort();

  /// TMDB wins where it has something; episodes always come from the source.
  Details enrichedBy(Details t) => Details(
        plot: t.plot.isNotEmpty ? t.plot : plot,
        genres: t.genres.isNotEmpty ? t.genres : genres,
        director: t.director.isNotEmpty ? t.director : director,
        crew: t.crew.isNotEmpty ? t.crew : crew,
        cast: t.cast.isNotEmpty ? t.cast : cast,
        trailer: t.trailer.isNotEmpty ? t.trailer : trailer,
        backdrop: t.backdrop.isNotEmpty ? t.backdrop : backdrop,
        poster: t.poster.isNotEmpty ? t.poster : poster,
        logo: t.logo,
        tall: t.tall,
        minutes: t.minutes > 0 ? t.minutes : minutes,
        year: t.year ?? year,
        rating: t.rating > 0 ? t.rating : rating,
        age: t.age,
        episodes: episodes,
        similar: t.similar,
        tmdbId: t.tmdbId,
        originalName: t.originalName,
        clips: t.clips,
        language: t.language,
        released: t.released,
        status: t.status,
      );
}

/// Where the viewer stopped in a movie or an episode.
class Progress {
  const Progress({required this.kind, required this.itemId, required this.titleKey, required this.titleId,
      this.season = 0, this.episode = 0, required this.position, required this.duration, required this.done, required this.at});
  final TitleKind kind;
  final String itemId, titleKey, titleId;
  final int season, episode, position, duration, at;
  final bool done;
  double get fraction => duration <= 0 ? 0 : (position / duration).clamp(0.0, 1.0);
  int get minutesLeft => ((duration - position) / 60).ceil().clamp(0, 9999);
  bool get resumable => !done && position > 30;

  /// The episode after a finished one, not started yet.
  bool get upNext => !done && kind == TitleKind.series && position == 0 && duration == 0;
}
