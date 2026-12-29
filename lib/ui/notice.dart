import 'dart:async';

import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../state/app_state.dart';
import 'phone.dart';
import 'widgets.dart';
import 'window.dart';

/// One line at the bottom of the page, with what can be done about it.
class Notice extends StatelessWidget {
  const Notice(this.text, this.actions, {super.key, this.more = ''});
  final String text;
  final List<Widget> actions;

  /// Lines that stand under [text].
  final String more;
  @override
  Widget build(BuildContext context) => Positioned(
        bottom: 20 + tabsOf(context),
        left: 0,
        right: 0,
        child: Center(
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 20),
            padding: const EdgeInsetsDirectional.fromSTEB(22, 10, 10, 10),
            decoration: BoxDecoration(
                color: C.raised,
                borderRadius: BorderRadius.circular(12),
                boxShadow: const [BoxShadow(color: Colors.black, blurRadius: 24)]),
            constraints: more.isEmpty ? null : const BoxConstraints(maxWidth: 560),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: more.isEmpty ? CrossAxisAlignment.center : CrossAxisAlignment.stretch, children: [
              if (more.isNotEmpty) Padding(padding: const EdgeInsetsDirectional.fromSTEB(0, 8, 12, 4), child: News(more)),
              Row(mainAxisSize: more.isEmpty ? MainAxisSize.min : MainAxisSize.max, children: [
                Flexible(fit: more.isEmpty ? FlexFit.loose : FlexFit.tight, child: Text(text, style: const TextStyle(fontWeight: FontWeight.w600))),
                const SizedBox(width: 18),
                ...actions,
              ]),
            ]),
          ),
        ),
      );
}

/// What a version brought: one line for each thing, its name before the colon.
class News extends StatelessWidget {
  const News(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        for (final line in text.split('\n').where((l) => l.trim().isNotEmpty))
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text.rich(
              TextSpan(children: [
                if (line.contains(':'))
                  TextSpan(text: '${line.split(':').first}: ', style: const TextStyle(color: C.text, fontWeight: FontWeight.w700)),
                TextSpan(text: line.substring(line.indexOf(':') + 1).trim()),
              ]),
              style: const TextStyle(color: C.muted, fontSize: 15, height: 1.6),
            ),
          ),
      ]);
}

/// Shown once after an update.
Future<void> showNews(BuildContext context, String text) => showDialog<void>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('شنو الجديد'),
        content: SizedBox(width: 440, child: SingleChildScrollView(child: News(text))),
        actions: [Btn('تمام', () => Navigator.pop(d), height: 44)],
      ),
    );

/// Offers to tell about new episodes, once.
class BellNotice extends StatelessWidget {
  const BellNotice({super.key});
  @override
  Widget build(BuildContext context) {
    final b = AppScope.of(context).bells;
    return Notice('نخبرك من تنزل حلقة جديدة من مسلسلاتك؟', [
      TextButton(onPressed: () => unawaited(b.answer(false)), child: const Text('لا')),
      const SizedBox(width: 8),
      Btn('إي', () => unawaited(b.answer(true)), height: 44),
    ]);
  }
}

/// Says there is a new version, and installs it.
class UpdateNotice extends StatelessWidget {
  const UpdateNotice({super.key});
  static bool due(AppState s) => s.updates.offered != null && !s.updates.hushed;

  @override
  Widget build(BuildContext context) {
    final u = AppScope.of(context).updates;
    final text = u.phone && u.busy
        ? 'دننزل التحديث، ${(u.progress * 100).round()}%'
        : u.phone && u.failed
            ? 'ما كدرنا ننزل التحديث، تأكد من النت'
            : u.phone
                ? 'نسخة جديدة \u2066${u.offered}\u2069، ${(u.size / 1048576).round()} ميغا'
                : 'نسخة \u2066${u.ready}\u2069 جاهزة';
    return Notice(text, more: u.busy ? '' : u.notes, [
      if (!u.phone || !u.busy) ...[
        TextButton(onPressed: u.hush, child: const Text('بعدين')),
        const SizedBox(width: 8),
        Btn(u.phone ? 'حدّث' : 'حدّث هسه', () => unawaited(AppWindow.update(u)), height: 44),
      ],
    ]);
  }
}
