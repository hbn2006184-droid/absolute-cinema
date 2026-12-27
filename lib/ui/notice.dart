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

/// Says a new version is downloaded, and installs it.
class UpdateNotice extends StatelessWidget {
  const UpdateNotice({super.key});
  static bool due(AppState s) => s.updates.ready != null && !s.updates.hushed;

  @override
  Widget build(BuildContext context) {
    final u = AppScope.of(context).updates;
    return Notice('نسخة \u2066${u.ready}\u2069 جاهزة${u.notes.isEmpty ? '' : '. ${u.notes}'}', [
      TextButton(onPressed: u.hush, child: const Text('بعدين')),
      const SizedBox(width: 8),
      Btn('حدّث هسه', () => unawaited(AppWindow.update(u)), height: 44),
    ]);
  }
}
