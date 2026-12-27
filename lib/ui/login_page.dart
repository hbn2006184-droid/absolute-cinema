import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/theme.dart';
import '../data/models.dart' show XtreamLogin;
import '../data/xtream_client.dart';
import '../state/app_state.dart';
import '../data/account_client.dart';
import 'account_page.dart';
import 'first_run.dart' show StepDots;
import 'logo.dart';
import 'notice.dart';
import 'open.dart' show push;
import 'phone.dart';
import 'widgets.dart';

/// Adds a subscription: the first one, or one more from the settings.
class LoginPage extends StatefulWidget {
  const LoginPage({super.key, bool another = false, this.edit}) : another = another || edit != null;

  /// Whether it opened from the settings, over the app.
  final bool another;

  /// The subscription whose details are being changed; a new one is added when null.
  final XtreamLogin? edit;
  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _server = TextEditingController(), _user = TextEditingController(), _pass = TextEditingController();
  bool _busy = false, _hidden = true, _keep = true;
  String? _error;
  XtreamProblem? _problem;

  @override
  void initState() {
    super.initState();
    final e = widget.edit;
    if (e == null) return;
    _server.text = '${e.server}';
    _user.text = e.username;
    _pass.text = e.password;
    _keep = AppScope.read(context).cloud.isSaved(e);
  }

  @override
  void dispose() {
    _server.dispose();
    _user.dispose();
    _pass.dispose();
    super.dispose();
  }

  /// A full playlist link holds all three parts; this spreads it over the boxes.
  bool _spread(String text) {
    if (!text.contains('username=') || !text.contains('password=')) return false;
    try {
      final login = parseLogin(text, '', '');
      if (login.username.isEmpty || login.password.isEmpty) return false;
      _server.text = '${login.server}';
      _user.text = login.username;
      _pass.text = login.password;
      return true;
    } on XtreamException {
      return false;
    }
  }

  Future<void> _paste() async {
    final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '';
    if (!mounted) return;
    setState(() {
      _problem = null;
      _error = _spread(text) ? null : 'اللي ناسخه مو رابط اشتراك كامل. لازم يكون بيه username و password';
    });
  }

  Future<void> _submit() async {
    if (_busy) return;
    _spread(_server.text);
    setState(() {
      _busy = true;
      _error = null;
      _problem = null;
    });
    String? error;
    XtreamProblem? problem;
    try {
      final s = AppScope.read(context);
      final old = widget.edit;
      if (old != null) {
        await s.editLogin(old, _server.text, _user.text, _pass.text);
        if (s.cloud.signedIn) {
          try {
            await s.cloud.replaceSubscription(old, parseLogin(_server.text, _user.text, _pass.text), keep: _keep);
          } on AccountException {
            // As below: it works here either way.
          }
        }
        if (mounted) {
          say(context, 'تعدّل الاشتراك');
          Navigator.of(context).popUntil((r) => r.isFirst);
        }
        return;
      }
      await s.signIn(_server.text, _user.text, _pass.text);
      if (s.cloud.signedIn && s.client != null) {
        try {
          await (_keep ? s.cloud.saveSubscription(s.client!.login) : s.cloud.keepHere(s.client!.login));
        } on AccountException {
          // The subscription works here either way; the settings show that it is on this device only.
        }
      }
      if (widget.another && mounted) return Navigator.of(context).popUntil((r) => r.isFirst);
    } on XtreamException catch (e) {
      problem = e.problem;
      error = switch (e.problem) {
        XtreamProblem.badLogin => 'اسم المستخدم أو كلمة السر غلط، تأكد منهم وجرب مرة ثانية',
        _ => e.problem.message,
      };
      if (widget.edit != null) error = '$error. اشتراكك القديم باقي مثل ما هو';
    } catch (_) {
      error = 'ما كدرنا نحفظ الاشتراك على هذا الجهاز';
    }
    if (mounted) {
      setState(() {
        _busy = false;
        _error = error;
        _problem = problem;
      });
    }
  }

  Widget _field(String label, TextEditingController c, {String? hint, bool secret = false, bool bad = false}) =>
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500)),
        const SizedBox(height: 10),
        TextField(
          controller: c,
          enabled: !_busy,
          textDirection: TextDirection.ltr,
          obscureText: secret && _hidden,
          autocorrect: false,
          enableSuggestions: false,
          style: const TextStyle(fontSize: 17),
          textInputAction: secret ? TextInputAction.done : TextInputAction.next,
          onSubmitted: secret ? (_) => unawaited(_submit()) : null,
          onChanged: identical(c, _server)
              ? (v) {
                  if (_spread(v)) setState(() {});
                }
              : null,
          decoration: InputDecoration(
            hintText: hint,
            hintTextDirection: TextDirection.ltr,
            contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 17),
            enabledBorder: bad
                ? OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: const BorderSide(color: C.bright, width: 2))
                : null,
            suffixIcon: secret
                ? IconButton(
                    tooltip: _hidden ? 'إظهار' : 'إخفاء',
                    onPressed: () => setState(() => _hidden = !_hidden),
                    icon: Icon(_hidden ? Icons.visibility : Icons.visibility_off, color: C.muted),
                  )
                : null,
          ),
        ),
      ]);

  @override
  Widget build(BuildContext context) {
    final login = _problem == XtreamProblem.badLogin;
    final cloud = AppScope.of(context).cloud;
    return Scaffold(
      body: Stack(children: [
        Center(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
                28, 28 + topOf(context) + 24, 28, 28 + MediaQuery.paddingOf(context).bottom),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Center(child: Logo(width: Phone.of(context) ? 76 : 104)),
                const SizedBox(height: 18),
                const Text(appName,
                    textAlign: TextAlign.center,
                    textDirection: TextDirection.ltr,
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
                const SizedBox(height: 28),
                Text(widget.edit != null ? 'تعديل الاشتراك' : widget.another ? 'ضيف اشتراك ثاني' : 'ضيف اشتراكك',
                    textAlign: TextAlign.center, style: TextStyle(fontSize: Phone.of(context) ? 26 : 32, fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                Text(
                    widget.edit != null
                        ? 'غيّر اللي تريده، وقائمتك ومشاهداتك تبقى'
                        : 'اكتب معلومات Xtream اللي وصلتك من صاحب الاشتراك',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: C.muted, fontSize: 16)),
                const SizedBox(height: 30),
                _field('رابط السيرفر', _server,
                    hint: 'http://example.com:8080',
                    bad: _problem == XtreamProblem.badAddress || _problem == XtreamProblem.unreachable),
                const SizedBox(height: 20),
                if (Phone.of(context)) ...[
                  _field('اسم المستخدم', _user, bad: login),
                  const SizedBox(height: 18),
                  _field('كلمة السر', _pass, secret: true, bad: login),
                ] else
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(child: _field('اسم المستخدم', _user, bad: login)),
                    const SizedBox(width: 16),
                    Expanded(child: _field('كلمة السر', _pass, secret: true, bad: login)),
                  ]),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 16),
                    child: Semantics(
                        liveRegion: true,
                        child: Text(_error!, style: const TextStyle(color: C.redText, height: 1.7))),
                  ),
                const SizedBox(height: 24),
                Btn(_busy ? 'دنتأكد من الاشتراك' : widget.edit != null ? 'احفظ التعديل' : 'إضافة الاشتراك', _busy ? null : () => unawaited(_submit()),
                    height: 56, wide: true),
                const SizedBox(height: 16),
                if (cloud.signedIn)
                  SwitchListTile(
                    value: _keep,
                    onChanged: _busy ? null : (v) => setState(() => _keep = v),
                    activeTrackColor: C.red,
                    activeThumbColor: Colors.white,
                    contentPadding: EdgeInsets.zero,
                    title: const Text('احفظه بحسابي'),
                    subtitle: Text(_keep ? 'مشفّر، ويطلع بباقي أجهزتك' : 'يبقى بس بهذا الجهاز',
                        style: const TextStyle(color: C.muted)),
                  )
                else
                  const Text('تنحفظ مشفرة على هذا الجهاز',
                      textAlign: TextAlign.center, style: TextStyle(color: C.muted, fontSize: 14)),
                const SizedBox(height: 14),
                Center(
                    child: TextButton(
                        onPressed: _busy ? null : () => unawaited(_paste()), child: const Text('عندي رابط كامل، الصقه'))),
                if (!cloud.signedIn && !widget.another)
                  Center(
                      child: TextButton(
                          onPressed: _busy ? null : () => unawaited(push(context, const AccountPage())),
                          child: const Text('عندي حساب، ادخل بيه'))),
              ]),
            ),
          ),
        ),
        if (!widget.another)
          Positioned(top: topOf(context) + 26, left: 0, right: 0, child: const StepDots(at: 2)),
        if (UpdateNotice.due(AppScope.of(context))) const UpdateNotice(),
        if (widget.another)
          PositionedDirectional(
              top: Phone.of(context) ? topOf(context) + 6 : 22,
              start: Phone.of(context) ? 12 : 26,
              child: RoundButton(Icons.arrow_back, 'رجوع', () => unawaited(Navigator.of(context).maybePop()),
                  color: C.raised)),
      ]),
    );
  }
}
