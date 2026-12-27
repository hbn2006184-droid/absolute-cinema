import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../data/models.dart' as m;
import 'widgets.dart' show pagePad;

/// A page with its categories down the side, or along the top on a narrow window.
class SideLayout extends StatelessWidget {
  const SideLayout(
      {super.key,
      required this.title,
      required this.items,
      required this.selected,
      required this.onSelect,
      required this.child});
  final String title, selected;
  final List<m.Category> items;
  final void Function(String) onSelect;
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 92),
        child: LayoutBuilder(builder: (context, box) {
          if (box.maxWidth < 860) {
            return Column(children: [
              SizedBox(height: 56, child: _list(Axis.horizontal)),
              const SizedBox(height: 10),
              Expanded(child: child),
            ]);
          }
          return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SizedBox(
              width: 300,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(pagePad, 0, 0, 14),
                  child: Text(title, style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w700)),
                ),
                Expanded(child: _list(Axis.vertical)),
              ]),
            ),
            Expanded(child: child),
          ]);
        }),
      );

  Widget _list(Axis axis) {
    final down = axis == Axis.vertical;
    return ListView.builder(
      scrollDirection: axis,
      padding: down
          ? const EdgeInsetsDirectional.fromSTEB(34, 0, 8, 24)
          : const EdgeInsets.symmetric(horizontal: 20),
      itemCount: items.length,
      itemBuilder: (context, i) {
        final on = items[i].id == selected;
        return Padding(
          padding: const EdgeInsets.all(2),
          child: Material(
            color: on ? C.red : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => onSelect(items[i].id),
              child: Container(
                constraints: const BoxConstraints(minHeight: 46),
                alignment: down ? AlignmentDirectional.centerStart : null,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                child: Text(items[i].name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 15,
                        color: on ? Colors.white : const Color(0xFFCFCBC6),
                        fontWeight: on ? FontWeight.w700 : FontWeight.w400)),
              ),
            ),
          ),
        );
      },
    );
  }
}
