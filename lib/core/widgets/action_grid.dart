import 'package:flutter/material.dart';

typedef ActionItem = ({String label, IconData icon, VoidCallback run, bool selected});

ActionItem actionItem(String label, IconData icon, VoidCallback run, {bool selected = false}) =>
    (label: label, icon: icon, run: run, selected: selected);

/// Equal bounds across the entire group, including the last incomplete row.
class ActionGrid extends StatelessWidget {
  const ActionGrid(this.items, {this.columns = 2, this.compact = false, super.key});
  final List<ActionItem> items;
  final int columns;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ButtonRows(columns: columns, compact: compact, children: [
      for (final item in items)
        Semantics(
          selected: item.selected,
          child: OutlinedButton(
            onPressed: item.run,
            style: OutlinedButton.styleFrom(
              backgroundColor: item.selected ? scheme.primary : scheme.surfaceContainerLow,
              foregroundColor: item.selected ? scheme.onPrimary : scheme.onSurface,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              side: BorderSide(color: item.selected ? scheme.primary : scheme.outlineVariant),
            ),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(item.icon, size: 19, color: item.selected ? scheme.onPrimary : scheme.primary),
              const SizedBox(width: 6),
              Flexible(child: Text(item.label, textAlign: TextAlign.center, maxLines: 2,
                  overflow: TextOverflow.ellipsis)),
            ]),
          ),
        ),
    ]);
  }
}

class ButtonRows extends StatelessWidget {
  const ButtonRows({required this.children, this.columns = 2,
      this.compact = false, super.key});
  final List<Widget> children;
  final int columns;
  final bool compact;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (c, size) {
    final scale = MediaQuery.textScalerOf(c).scale(14) / 14;
    const gap = 10.0;
    final minimum = (compact ? 92.0 : 140.0) * scale.clamp(1.0, 1.6);
    final count = ((size.maxWidth + gap) / (minimum + gap)).floor().clamp(1, columns).toInt();
    final width = (size.maxWidth - gap * (count - 1)) / count;
    final height = (compact ? 50.0 : 64.0) * scale.clamp(1.0, 2.2);
    return Wrap(spacing: gap, runSpacing: gap, children: [
      for (final child in children)
        SizedBox(width: width, height: height, child: child),
    ]);
  });
}

/// Short selections stay centered. Long filters scroll in equal-width cells.
class EqualTabs extends StatelessWidget {
  const EqualTabs({required this.labels, required this.current, required this.onTap, super.key});
  final List<String> labels;
  final int current;
  final ValueChanged<int>? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    Widget tab(int index) {
      final selected = current == index;
      return Semantics(selected: selected, child: TextButton(
        onPressed: onTap == null ? null : () => onTap!(index),
        style: TextButton.styleFrom(
          backgroundColor: selected ? colors.primary : Colors.transparent,
          foregroundColor: selected ? colors.onPrimary : colors.onSurface,
          disabledForegroundColor: selected ? colors.onPrimary : colors.onSurfaceVariant,
          padding: const EdgeInsets.symmetric(horizontal: 4),
        ),
        child: FittedBox(fit: BoxFit.scaleDown, child: Text(labels[index])),
      ));
    }
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(18),
      ),
      child: labels.length <= 4
          ? Row(children: [
              for (var i = 0; i < labels.length; i++) Expanded(child: tab(i)),
            ])
          : SizedBox(height: 48, child: ListView.builder(
              scrollDirection: Axis.horizontal,
              itemExtent: 100 * MediaQuery.textScalerOf(context).scale(14) / 14,
              itemCount: labels.length,
              itemBuilder: (_, i) => tab(i),
            )),
    );
  }
}
