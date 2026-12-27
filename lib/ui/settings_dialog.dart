import 'dart:async';

import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../state/app_state.dart';
import 'widgets.dart';

void _show(BuildContext context, Widget panel) => unawaited(
    showDialog<void>(context: context, builder: (_) => Dialog(backgroundColor: C.panel, child: panel)));
void showSettings(BuildContext context) => _show(context, const SettingsPanel());
void showRowSettings(BuildContext context) => _show(context, const _RowsPanel());

class SettingsPanel extends StatefulWidget {
  const SettingsPanel({super.key});
  @override
  State<SettingsPanel> createState() => _SettingsPanelState();
}

class _SettingsPanelState extends State<SettingsPanel> {
  final _token = TextEditingController();
  bool _busy = false;
  String? _message;

  @override
  void dispose() {
    _token.dispose();
    super.dispose();
  }

  Future<void> _save(String token) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    String? problem;
    try {
      problem = await AppScope.read(context).setTmdbToken(token);
    } catch (_) {
      problem = 'ما كدرنا نحفظ المفتاح على هذا الجهاز';
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _message = problem ?? (token.trim().isEmpty ? 'انفصل TMDB' : 'اشتغل TMDB');
      if (problem == null) _token.clear();
    });
  }

  Future<void> _signOut(AppState s) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('تطلع من هذا الاشتراك؟'),
        content: const Text('تنمسح بيانات الدخول من الجهاز. قائمتك ومشاهدتك تبقى إذا رجعت لنفس الاشتراك.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('لا')),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('اطلع')),
        ],
      ),
    );
    if (!(yes ?? false) || !mounted) return;
    Navigator.pop(context);
    await s.signOut();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 620),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(28),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Row(children: [
            const Expanded(child: Text('الإعدادات', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700))),
            IconButton(tooltip: 'إغلاق', onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close)),
          ]),
          const SizedBox(height: 18),
          const Text('اللون', style: heading),
          const SizedBox(height: 10),
          Wrap(spacing: 6, children: [
            for (var i = 0; i < C.accents.length; i++)
              IconButton(
                tooltip: C.accentNames[i],
                onPressed: () => s.setAccent(i),
                icon: Icon(s.accentIndex == i ? Icons.check_circle : Icons.circle, color: C.accents[i], size: 34),
              ),
          ]),
          const SizedBox(height: 22),
          const Text('معلومات الأفلام من TMDB', style: heading),
          const SizedBox(height: 8),
          Text(
              s.tmdb != null
                  ? 'شغال: صور عريضة وممثلين وإعلانات والرائج هذا الأسبوع.'
                  : 'الصق مفتاح TMDB (API Key أو Read Access Token) حتى تطلع الصور العريضة والممثلين والإعلانات والرائج. يبقى محفوظ على هذا الجهاز بس.',
              style: const TextStyle(color: C.muted, height: 1.6)),
          const SizedBox(height: 12),
          if (s.tmdb == null) ...[
            TextField(
                controller: _token,
                obscureText: true,
                enableSuggestions: false,
                autocorrect: false,
                textDirection: TextDirection.ltr,
                onSubmitted: _save,
                decoration: const InputDecoration(labelText: 'مفتاح TMDB', fillColor: C.bg)),
            const SizedBox(height: 12),
            FilledButton(
                onPressed: _busy ? null : () => _save(_token.text), child: Text(_busy ? 'دنتأكد منه' : 'حفظ المفتاح')),
          ] else
            FilledButton(style: quietButton, onPressed: _busy ? null : () => _save(''), child: const Text('فصل TMDB')),
          if (_message != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(_message!)),
          const SizedBox(height: 26),
          const Text('المكتبة', style: heading),
          SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('إظهار القنوات الميتة'),
              value: s.showDead,
              onChanged: (_) => s.toggleShowDead()),
          if (s.refreshError != null)
            Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Text(s.refreshError!, style: const TextStyle(color: Color(0xFFF2C46B)))),
          Wrap(spacing: 10, runSpacing: 10, children: [
            FilledButton(
                style: quietButton,
                onPressed: s.refreshing ? null : s.refresh,
                child: Text(s.refreshing ? 'دنحدّث المكتبة' : 'تحديث المكتبة')),
            FilledButton(style: quietButton, onPressed: () => _signOut(s), child: const Text('تغيير الاشتراك')),
          ]),
          const SizedBox(height: 24),
          const Text('This product uses the TMDB API but is not endorsed or certified by TMDB.',
              textDirection: TextDirection.ltr, style: TextStyle(color: C.muted, fontSize: 12)),
        ]),
      ),
    );
  }
}

class _RowsPanel extends StatelessWidget {
  const _RowsPanel();
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return SizedBox(
      width: 480,
      height: 640,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(24, 20, 14, 8),
          child: Row(children: [
            const Expanded(
                child: Text('رتّب الرئيسية', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700))),
            IconButton(tooltip: 'إغلاق', onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close)),
          ]),
        ),
        const Padding(
            padding: EdgeInsets.symmetric(horizontal: 24),
            child: Text('اسحب الصف حتى تغير مكانه', style: TextStyle(color: C.muted))),
        Expanded(
          child: ReorderableListView(
            padding: const EdgeInsets.all(14),
            onReorder: (from, to) {
              final list = [...s.rowOrder];
              final r = list.removeAt(from);
              list.insert(to > from ? to - 1 : to, r);
              s.setRows(list, s.hiddenRows);
            },
            children: [
              for (final r in s.rowOrder)
                CheckboxListTile(
                  key: ValueKey(r),
                  controlAffinity: ListTileControlAffinity.leading,
                  title: Text(r.label),
                  value: !s.hiddenRows.contains(r),
                  onChanged: (on) => s.setRows(
                      s.rowOrder, on ?? true ? ({...s.hiddenRows}..remove(r)) : {...s.hiddenRows, r}),
                ),
            ],
          ),
        ),
      ]),
    );
  }
}
