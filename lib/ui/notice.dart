import 'dart:async';

import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../state/app_state.dart';
import 'phone.dart';
import 'widgets.dart';
import 'window.dart';

/// One line at the bottom of the page, with what can be done about it.
class Notice extends StatelessWidget {
  const Notice(this.text, this.actions, {super.key});
  final String text;
  final List<Widget> actions;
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
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Flexible(child: Text(text, style: const TextStyle(fontWeight: FontWeight.w600))),
              const SizedBox(width: 18),
              ...actions,
            ]),
          ),
        ),
      );
}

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
                : 'نسخة \u2066${u.ready}\u2069 جاهزة${u.notes.isEmpty ? '' : '. ${u.notes}'}';
    return Notice(text, [
      if (!u.phone || !u.busy) ...[
        TextButton(onPressed: u.hush, child: const Text('بعدين')),
        const SizedBox(width: 8),
        Btn(u.phone ? 'حدّث' : 'حدّث هسه', () => unawaited(AppWindow.update(u)), height: 44),
      ],
    ]);
  }
}
