import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/theme.dart';
import '../data/account_client.dart';
import '../state/app_state.dart';
import 'link_page.dart';
import 'logo.dart';
import 'phone.dart';
import 'widgets.dart';

enum AccountStep { email, code, subscription }

/// Signs in with a code sent by email. There is no password to make up or forget.
class AccountPage extends StatefulWidget {
  const AccountPage({super.key, this.step = AccountStep.email, this.email = ''});
  final AccountStep step;
  final String email;
  @override
  State<AccountPage> createState() => _AccountPageState();
}

class _AccountPageState extends State<AccountPage> {
  late final _email = TextEditingController(text: widget.email);
  final _code = TextEditingController();
  late AccountStep _step = widget.step;
  bool _busy = false;
  String? _error;
  int _wait = 0;
  Timer? _clock;

  @override
  void dispose() {
    _clock?.cancel();
    _email.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() work) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    String? error;
    try {
      await work();
    } on AccountException catch (e) {
      error = e.problem.message;
    } catch (_) {
      error = 'ما كدرنا نحفظ دخولك على هذا الجهاز';
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = error;
    });
  }

  Future<void> _send() => _run(() async {
        final email = _email.text.trim();
        if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) throw const AccountException(AccountProblem.badEmail);
        await AppScope.read(context).cloud.sendCode(email);
        if (!mounted) return;
        _code.clear();
        _step = AccountStep.code;
        _wait = 60;
        _clock?.cancel();
        _clock = Timer.periodic(const Duration(seconds: 1), (t) {
          if (!mounted || _wait <= 1) t.cancel();
          if (mounted) setState(() => _wait--);
        });
      });

  Future<void> _enter() => _run(() async {
        if (_code.text.length < 6) throw const AccountException(AccountProblem.badCode);
        final s = AppScope.read(context);
        await s.cloud.enter(_email.text, _code.text);
        if (!mounted) return;
        if (s.cloud.shouldAsk(s.client?.login)) {
          setState(() => _step = AccountStep.subscription);
        } else {
          _done();
        }
      });

  void _done() => Navigator.of(context).popUntil((r) => r.isFirst);

  Future<void> _choose({required bool save}) => _run(() async {
        final s = AppScope.read(context);
        final login = s.client?.login;
        if (login != null) await (save ? s.cloud.saveSubscription(login) : s.cloud.keepHere(login));
        if (mounted) _done();
      });

  Widget _head(String title, String note) => Column(children: [
        Text(title, textAlign: TextAlign.center, style: TextStyle(fontSize: Phone.of(context) ? 26 : 32, fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        Text(note, textAlign: TextAlign.center, style: const TextStyle(color: C.muted, fontSize: 16, height: 1.7)),
        const SizedBox(height: 30),
      ]);

  Widget _field(String label, TextEditingController c, {required bool code}) =>
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500)),
        const SizedBox(height: 10),
        TextField(
          key: ValueKey(code),
          controller: c,
          enabled: !_busy,
          autofocus: true,
          autocorrect: false,
          enableSuggestions: false,
          textDirection: TextDirection.ltr,
          textAlign: code ? TextAlign.center : TextAlign.start,
          keyboardType: code ? TextInputType.number : TextInputType.emailAddress,
          autofillHints: [code ? AutofillHints.oneTimeCode : AutofillHints.email],
          inputFormatters: code ? [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(10)] : null,
          style: code
              ? const TextStyle(fontSize: 28, fontWeight: FontWeight.w700, letterSpacing: 10)
              : const TextStyle(fontSize: 17),
          decoration: InputDecoration(
              hintText: code ? null : 'name@example.com',
              hintTextDirection: TextDirection.ltr,
              contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 17)),
          onSubmitted: (_) => unawaited(code ? _enter() : _send()),
        ),
      ]);

  List<Widget> _content(AppState s) => switch (_step) {
        AccountStep.email => [
            _head('ادخل لحسابك', 'اكتب إيميلك وندزلك كود. إذا ما عندك حساب، ينفتح لوحده، وما تحتاج كلمة سر.'),
            _field('الإيميل', _email, code: false),
            if (s.cloud.hasPastViewer)
              const Padding(
                padding: EdgeInsets.only(top: 14),
                child: Text('إذا تدخل بغير الإيميل اللي جان على هذا الجهاز، تنشال علاماته من هنا وتبقى محفوظة بحسابه.',
                    style: TextStyle(color: C.muted, fontSize: 14, height: 1.7)),
              ),
            ..._problem(),
            const SizedBox(height: 24),
            Btn(_busy ? 'دندز الكود' : 'دز الكود', _busy ? null : () => unawaited(_send()), height: 56, wide: true),
            if (Linking.any) ...[const SizedBox(height: 12), const LinkButton()],
          ],
        AccountStep.code => [
            _head('اكتب الكود', 'دزيناه على \u2066${_email.text.trim()}\u2069. إذا ما لكيته، شوف الرسائل غير المهمة.'),
            _field('الكود', _code, code: true),
            ..._problem(),
            const SizedBox(height: 24),
            Btn(_busy ? 'دندخلك ونجيب مشاهداتك' : 'دخول', _busy ? null : () => unawaited(_enter()), height: 56, wide: true),
            const SizedBox(height: 14),
            Wrap(alignment: WrapAlignment.center, spacing: 14, children: [
              TextButton(
                  onPressed: _busy || _wait > 0 ? null : () => unawaited(_send()),
                  child: Text(_wait > 0 ? 'كود جديد بعد $_wait ثانية' : 'دز كود جديد')),
              TextButton(
                  onPressed: _busy
                      ? null
                      : () => setState(() {
                            _step = AccountStep.email;
                            _error = null;
                          }),
                  child: const Text('تغيير الإيميل')),
            ]),
          ],
        AccountStep.subscription => [
            _head('تحفظ اشتراكك بحسابك؟',
                'من تدخل على جهاز ثاني يطلع جاهز بدون ما تكتبه. ينحفظ مشفّر، وتكدر تشيله بأي وقت من الإعدادات.'),
            ..._problem(),
            Btn('احفظه بحسابي', _busy ? null : () => unawaited(_choose(save: true)), height: 56, wide: true),
            const SizedBox(height: 12),
            Btn('خليه بس بهذا الجهاز', _busy ? null : () => unawaited(_choose(save: false)),
                tone: Tone.quiet, height: 56, wide: true),
          ],
      };

  List<Widget> _problem() => [
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 16, bottom: 4),
            child: Semantics(liveRegion: true, child: Text(_error!, style: const TextStyle(color: C.redText, height: 1.7))),
          ),
      ];

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return Scaffold(
      body: Stack(children: [
        Center(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
                28, 28 + topOf(context) + (Phone.of(context) ? 24 : 0), 28, 28 + MediaQuery.paddingOf(context).bottom),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const Center(child: Logo(width: 88)),
                const SizedBox(height: 28),
                ..._content(s),
              ]),
            ),
          ),
        ),
        PositionedDirectional(
            top: Phone.of(context) ? topOf(context) + 6 : 22,
            start: Phone.of(context) ? 12 : 26,
            child: RoundButton(Icons.arrow_back, 'رجوع', () => unawaited(Navigator.of(context).maybePop()), color: C.raised)),
      ]),
    );
  }
}
