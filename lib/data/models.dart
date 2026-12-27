import 'package:crypto/crypto.dart';
import 'dart:convert';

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
  const Channel({required this.id, required this.name, required this.categoryId, this.logo = ''});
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
