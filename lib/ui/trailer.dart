import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_windows/webview_windows.dart';

import 'logo.dart';
import 'widgets.dart';

/// Plays a YouTube trailer inside the app, or in the browser when this device has no web view.
Future<void> showTrailer(BuildContext context, String id) async {
  final browser = Uri.https('www.youtube.com', '/watch', {'v': id});
  if (Platform.isWindows) {
    String? version;
    try {
      version = await WebviewController.getWebViewVersion();
    } catch (_) {
      version = null;
    }
    if (version != null && context.mounted) {
      return showDialog<void>(
          context: context, barrierColor: const Color(0xE6000000), builder: (_) => _Trailer(id: id, browser: browser));
    }
  }
  await launchUrl(browser);
}

class _Trailer extends StatefulWidget {
  const _Trailer({required this.id, required this.browser});
  final String id;
  final Uri browser;
  @override
  State<_Trailer> createState() => _TrailerState();
}

class _TrailerState extends State<_Trailer> {
  final _web = WebviewController();
  bool _ready = false, _failed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_open());
  }

  Future<void> _open() async {
    try {
      await _web.initialize();
      await _web.setPopupWindowPolicy(WebviewPopupWindowPolicy.deny);
      await _web.setBackgroundColor(Colors.black);
      // YouTube only plays inside a page that has an address, so a small local page gets one.
      final dir = Directory(p.join((await getApplicationSupportDirectory()).path, 'trailer'));
      await dir.create(recursive: true);
      await File(p.join(dir.path, 'index.html')).writeAsString(_page);
      await _web.addVirtualHostNameMapping('trailer.example', dir.path, WebviewHostResourceAccessKind.allow);
      await _web.loadUrl('https://trailer.example/index.html?v=${Uri.encodeComponent(widget.id)}');
      if (mounted) setState(() => _ready = true);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  static const _page = '''
<!doctype html><meta charset="utf-8"><meta name="referrer" content="strict-origin-when-cross-origin">
<style>html,body{margin:0;height:100%;background:#000;overflow:hidden}iframe{border:0;width:100%;height:100%}</style>
<script>
const v = (new URLSearchParams(location.search).get('v') || '').replace(/[^\\w-]/g, '');
const f = document.createElement('iframe');
f.allow = 'autoplay; encrypted-media; fullscreen';
f.src = 'https://www.youtube.com/embed/' + v + '?autoplay=1&rel=0&playsinline=1&origin=' + encodeURIComponent(location.origin);
document.documentElement.appendChild(document.createElement('body')).appendChild(f);
</script>''';

  @override
  void dispose() {
    unawaited(_web.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Dialog(
        backgroundColor: Colors.black,
        insetPadding: const EdgeInsets.all(40),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1240),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Flexible(
              child: AspectRatio(
                aspectRatio: 16 / 9,
                child: _failed
                    ? const Center(child: Text('ما كدرنا نفتح التريلر هنا'))
                    : _ready
                        ? Webview(_web)
                        : const Center(child: Loading()),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Row(children: [
                Btn('إغلاق', () => Navigator.pop(context), height: 44),
                const Spacer(),
                TextButton(onPressed: () => unawaited(launchUrl(widget.browser)), child: const Text('افتحه بالمتصفح')),
              ]),
            ),
          ]),
        ),
      );
}
