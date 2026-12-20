import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/localization/locale_formatters.dart';
import '../../workspace/record_editor.dart' show tr;
import '../domain/project.dart';
import 'projects_controller.dart';

class StageList extends ConsumerStatefulWidget {
  const StageList({required this.project, super.key});
  final ProjectData project;

  @override
  ConsumerState<StageList> createState() => _StageListState();
}

class _StageListState extends ConsumerState<StageList> {
  final draft = TextEditingController();
  final collapsed = <String>{};
  String? parent;

  @override
  void dispose() {
    draft.dispose();
    super.dispose();
  }

  void add() {
    if (draft.text.trim().isEmpty) return;
    ref.read(projectsProvider.notifier).addChecklist(
      widget.project.id, draft.text, parentId: parent,
    );
    draft.clear();
    setState(() {
      collapsed.remove(parent);
      parent = null;
    });
  }

  Future<void> edit(ProjectChecklistItem stage, bool group) async {
    var title = stage.title;
    var weight = stage.weight.toDouble();
    var percent = stage.done ? 100.0 : stage.partial.toDouble();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(builder: (c, redraw) {
        final locale = Localizations.localeOf(c);
        return AlertDialog(
          scrollable: true,
          title: Text(tr(c, 'ویرایش مرحله', 'Edit stage')),
          content: SizedBox(
            width: 360,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              TextFormField(
                initialValue: title,
                onChanged: (value) => redraw(() => title = value),
              ),
              const SizedBox(height: 16),
              Text('${tr(c, 'وزن مرحله', 'Stage weight')} · ${localizeDigits(weight.round(), locale)}'),
              Slider(value: weight, min: 1, max: 100, divisions: 99,
                  onChanged: (v) => redraw(() => weight = v)),
              if (!group) ...[
                Text('${tr(c, 'پیشرفت', 'Progress')} · ${localizeDigits(percent.round(), locale)}%'),
                Slider(value: percent, max: 100, divisions: 100,
                    onChanged: (v) => redraw(() => percent = v)),
              ] else
                Text(tr(c, 'پیشرفت از زیرمرحله‌ها محاسبه می‌شود.', 'Progress follows the child stages.')),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: Text(tr(c, 'لغو', 'Cancel'))),
            FilledButton(onPressed: title.trim().isEmpty ? null : () => Navigator.pop(c, true),
                child: Text(tr(c, 'ذخیره', 'Save'))),
          ],
        );
      }),
    );
    if (!mounted || confirmed != true) return;
    ref.read(projectsProvider.notifier).editStage(
      widget.project.id, stage.id, title, weight.round(), percent.round(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final project = widget.project;
    final tree = StageTree(project.checklist);
    final rows = tree.visible(collapsed);
    final templates = ref.watch(projectsProvider)
        .where((p) => p.id != project.id && p.checklist.isNotEmpty).toList();
    final locale = Localizations.localeOf(context);
    final selected = project.checklist.where((i) => i.id == parent).firstOrNull;
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 90),
      itemCount: rows.length + 1,
      itemBuilder: (c, index) {
        if (index == 0) {
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (templates.isNotEmpty)
              PopupMenuButton<String>(
                tooltip: tr(c, 'کپی ساختار بدون پیشرفت', 'Copy structure without progress'),
                onSelected: (id) => ref.read(projectsProvider.notifier).applyTemplate(project.id, id),
                itemBuilder: (_) => [
                  for (final p in templates) PopupMenuItem(value: p.id, child: Text(p.title)),
                ],
                child: Padding(padding: const EdgeInsets.symmetric(vertical: 14),
                    child: Text(tr(c, 'افزودن مراحل از پروژهٔ دیگر', 'Append stages from another project'),
                        style: TextStyle(color: Theme.of(c).colorScheme.primary))),
              ),
            if (selected != null)
              InputChip(label: Text(selected.title, overflow: TextOverflow.ellipsis),
                  onDeleted: () => setState(() => parent = null)),
            TextField(
              controller: draft,
              decoration: InputDecoration(
                labelText: selected == null ? tr(c, 'مرحلهٔ جدید', 'New stage') : tr(c, 'زیرمرحلهٔ جدید', 'New substage'),
                suffixIcon: IconButton(onPressed: add, icon: const Icon(Icons.add),
                    tooltip: tr(c, 'افزودن', 'Add')),
              ),
              onSubmitted: (_) => add(),
            ),
            const SizedBox(height: 10),
          ]);
        }
        final row = rows[index - 1];
        final group = tree.children.containsKey(row.id);
        final value = tree.progress[row.id]!;
        return Padding(
          padding: EdgeInsetsDirectional.only(start: 10.0 * tree.depth[row.id]!.clamp(0, 4)),
          child: Row(children: [
            Checkbox(
              tristate: true,
              value: value == 1 ? true : value == 0 ? false : null,
              onChanged: (_) => ref.read(projectsProvider.notifier).toggleChecklist(project.id, row.id),
            ),
            Expanded(child: InkWell(
              onTap: () => edit(row, group),
              child: Padding(padding: const EdgeInsets.symmetric(vertical: 10),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(row.title),
                  Text(localizeDigits('${(value * 100).round()}% · ×${row.weight}', locale),
                      style: Theme.of(c).textTheme.bodySmall),
                  if (value > 0 && value < 1) LinearProgressIndicator(value: value),
                ])),
            )),
            if (group)
              IconButton(
                tooltip: tr(c, 'نمایش یا بستن زیرمرحله‌ها', 'Toggle children'),
                onPressed: () => setState(() {
                  if (!collapsed.remove(row.id)) collapsed.add(row.id);
                }),
                icon: Icon(collapsed.contains(row.id) ? Icons.expand_more : Icons.expand_less),
              ),
            IconButton(
              tooltip: tr(c, 'زیرمرحله', 'Substage'),
              onPressed: () {
                setState(() => parent = row.id);
                Scrollable.of(c).position.animateTo(0,
                    duration: const Duration(milliseconds: 220), curve: Curves.easeOut);
              },
              icon: const Icon(Icons.subdirectory_arrow_right),
            ),
          ]),
        );
      },
    );
  }
}
