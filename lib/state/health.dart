import 'package:http/http.dart' as http;

import '../data/xtream_client.dart';
import 'app_state.dart';

/// What a check of the subscription found. Speeds are in bits per second.
class Health {
  const Health({this.reply, this.problem, this.internet, this.server, this.serverTried = false, this.done = false});

  /// How long the source took to answer.
  final Duration? reply;
  final String? problem;
  final double? internet, server;
  final bool serverTried, done;

  /// Which side is slow, in words.
  String get verdict {
    if (problem != null && internet == null) return 'المشكلة من نتك: ما كدرنا نوصل لأي مكان';
    if (problem != null) return 'المشكلة من الاشتراك: $problem';
    final net = internet, src = server;
    if (net == null) return 'السيرفر يرد، بس ما كدرنا نقيس سرعة نتك';
    if (src == null) return serverTried ? 'نتك شغال، بس السيرفر ما يرسل الأفلام هسه' : 'نتك والسيرفر يردون زين';
    if (net < fhd) return 'نتك بطيء هسه، والتقطيع منه';
    if (src < fhd && src < net * .6) return 'السيرفر بطيء هسه، والتقطيع منه مو من نتك';
    return 'كلشي زين، ماكو سبب للتقطيع';
  }

  static const fhd = 8e6;
  static String speed(double v) => '${(v / 1e6).toStringAsFixed(v < 1e7 ? 1 : 0)} Mbps';
  static String enough(double v) => switch (v) {
        >= 25e6 => 'تكفي 4K',
        >= fhd => 'تكفي FHD',
        >= 4e6 => 'تكفي HD',
        _ => 'ما تكفي HD',
      };
}

/// Checks the source and the connection one after the other, reporting after each step.
Stream<Health> checkHealth(AppState app) async* {
  final client = app.client;
  if (client == null) return;
  Duration? reply;
  String? problem;
  final clock = Stopwatch()..start();
  try {
    await client.signIn();
    reply = clock.elapsed;
  } on XtreamException catch (e) {
    problem = e.problem.message;
  }
  yield Health(reply: reply, problem: problem);
  final plain = http.Client();
  final internet =
      await measureSpeed(plain, Uri.https('speed.cloudflare.com', '/__down', {'bytes': '25000000'}), const {});
  plain.close();
  yield Health(reply: reply, problem: problem, internet: internet);
  final sample = app.movies.newest.firstOrNull;
  double? server;
  if (problem == null && sample != null) server = await client.fileSpeed(sample);
  yield Health(
      reply: reply,
      problem: problem,
      internet: internet,
      server: server,
      serverTried: problem == null && sample != null,
      done: true);
}
