import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../data/models.dart' as m;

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
              width: 270,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(38, 0, 0, 12),
                  child: Text(title, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w700)),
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
          ? const EdgeInsetsDirectional.fromSTEB(24, 0, 8, 24)
          : const EdgeInsets.symmetric(horizontal: 20),
      itemCount: items.length,
      itemBuilder: (context, i) {
        final on = items[i].id == selected;
        return Padding(
          padding: const EdgeInsets.all(2),
          child: Material(
            color: on ? C.raised : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => onSelect(items[i].id),
              child: Container(
                constraints: const BoxConstraints(minHeight: 44),
                alignment: down ? AlignmentDirectional.centerStart : null,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                child: Text(items[i].name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 14,
                        color: on ? Theme.of(context).colorScheme.primary : C.text,
                        fontWeight: on ? FontWeight.w600 : FontWeight.w400)),
              ),
            ),
          ),
        );
      },
    );
  }
}
