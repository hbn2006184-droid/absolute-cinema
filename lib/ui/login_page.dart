import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../data/xtream_client.dart';
import '../state/app_state.dart';

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});
  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _server = TextEditingController(), _user = TextEditingController(), _pass = TextEditingController();
  bool _busy = false, _hidden = true;
  String? _error;

  @override
  void dispose() {
    _server.dispose();
    _user.dispose();
    _pass.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    String? error;
    try {
      await AppScope.read(context).signIn(_server.text, _user.text, _pass.text);
    } on XtreamException catch (e) {
      error = e.problem.message;
    } catch (_) {
      error = 'ما كدرنا نحفظ الدخول على هذا الجهاز';
    }
    if (mounted) {
      setState(() {
        _busy = false;
        _error = error;
      });
    }
  }

  Widget _field(String label, TextEditingController c, {String? hint, bool secret = false, bool last = false}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: TextField(
          controller: c,
          enabled: !_busy,
          textDirection: TextDirection.ltr,
          obscureText: secret && _hidden,
          autocorrect: false,
          enableSuggestions: false,
          textInputAction: last ? TextInputAction.done : TextInputAction.next,
          onSubmitted: last ? (_) => _submit() : null,
          decoration: InputDecoration(
            labelText: label,
            hintText: hint,
            suffixIcon: secret
                ? IconButton(
                    tooltip: _hidden ? 'إظهار' : 'إخفاء',
                    onPressed: () => setState(() => _hidden = !_hidden),
                    icon: Icon(_hidden ? Icons.visibility : Icons.visibility_off, color: C.muted),
                  )
                : null,
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const Text(appName, style: TextStyle(fontSize: 34, fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                const Text('اربط اشتراكك حتى تطلع قنواتك', style: TextStyle(color: C.muted, fontSize: 16)),
                const SizedBox(height: 28),
                _field('عنوان السيرفر', _server, hint: 'http://example.com:8080'),
                _field('اسم المستخدم', _user),
                _field('الباسورد', _pass, secret: true, last: true),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: Semantics(
                        liveRegion: true, child: Text(_error!, style: const TextStyle(color: Color(0xFFFF9C9C)))),
                  ),
                FilledButton(onPressed: _busy ? null : _submit, child: Text(_busy ? 'دنتأكد من الاشتراك' : 'دخول')),
                const SizedBox(height: 16),
                const Text('بياناتك تنحفظ مشفرة على هذا الجهاز بس.', style: TextStyle(color: C.muted, fontSize: 13)),
              ]),
            ),
          ),
        ),
      );
}
