import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/localization/locale_formatters.dart';
import '../../core/persistence/write_status.dart';
import '../home/domain/home_entry.dart';
import '../home/presentation/entry_details_sheet.dart';
import '../home/presentation/home_controller.dart';
import '../notes/presentation/notes_controller.dart';
import '../projects/domain/project.dart';
import '../projects/presentation/projects_controller.dart';
import '../workspace/record_editor.dart' show tr;

List<HomeEntry> overdueEntries(Iterable<HomeEntry> entries, DateTime now) {
  final today = DateTime(now.year, now.month, now.day);
  return entries.where((e) =>
      (e.type == HomeEntryType.affair || e.type == HomeEntryType.appointment) &&
      !e.recurring && !e.completed && e.dateTime.toLocal().isBefore(today))
      .toList()..sort((a, b) => a.dateTime.compareTo(b.dateTime));
}

class DeskScreen extends ConsumerStatefulWidget {
  const DeskScreen({super.key});
  @override
  ConsumerState<DeskScreen> createState() => _DeskState();
}

class _DeskState extends ConsumerState<DeskScreen> {
  final text = TextEditingController();
  String kind = 'note';
  String? projectId;
  bool saving = false, retry = false;

  @override
  void dispose() {
    text.dispose();
    super.dispose();
  }

  Future<void> save() async {
    final body = text.text.trim();
    if (saving || body.isEmpty) return;
    final lines = const LineSplitter().convert(body)
        .map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
    setState(() => saving = true);
    try {
      if (!retry) {
        await WriteStatus.flush();
        if (!mounted) return;
        if (kind != 'list' && projectId != null &&
            !ref.read(projectsProvider).any((p) => p.id == projectId)) {
          throw StateError('Project changed');
        }
        switch (kind) {
          case 'note':
            ref.read(notesProvider.notifier).save(
              title: lines.first, plainText: body, projectId: projectId,
              deltaJson: jsonEncode([{'insert': '$body\n'}]),
            );
          case 'task':
            ref.read(homeEntriesProvider.notifier).add(
              type: HomeEntryType.affair, title: lines.first,
              dateTime: DateTime.now(), projectId: projectId,
              details: lines.skip(1).join('\n'),
            );
          case 'list':
            ref.read(projectsProvider.notifier).add(
              title: lines.first, stages: lines.skip(1),
            );
        }
        retry = true;
      }
      await WriteStatus.flush();
      if (!mounted) return;
      retry = false;
      text.clear();
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(tr(context, 'ذخیره شد', 'Saved')),
      ));
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(tr(context, 'ذخیره تأیید نشد. متن حفظ شد.', 'Save not confirmed. Draft retained.')),
        ));
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final locale = Localizations.localeOf(context);
    final scheme = Theme.of(context).colorScheme;
    String t(String fa, String en) => tr(context, fa, en);
    final projects = ref.watch(projectsProvider)
        .where((p) => p.status == ProjectStatus.active).toList();
    final overdue = overdueEntries(ref.watch(homeEntriesProvider), DateTime.now());
    final pinned = ref.watch(notesProvider)
        .where((n) => n.pinned && !n.archived).take(5).toList();
    final locked = saving || retry;
    return Scaffold(
      appBar: AppBar(
        title: Text(t('میز کار', 'Workspace')),
        actions: [
          IconButton(onPressed: () => context.push('/search'),
              tooltip: t('جست‌وجو', 'Search'), icon: const Icon(Icons.search)),
        ],
      ),
      body: Center(child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 800),
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 80), children: [
          Card(
            color: scheme.primaryContainer,
            child: Padding(padding: const EdgeInsets.all(16), child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(spacing: 8, children: [
                  for (final k in [
                    ('note', t('یادداشت', 'Note')),
                    ('task', t('امور امروز', 'Task today')),
                    ('list', t('چک‌لیست', 'Checklist')),
                  ])
                    ChoiceChip(label: Text(k.$2), selected: kind == k.$1,
                      onSelected: locked ? null : (_) => setState(() => kind = k.$1)),
                ]),
                const SizedBox(height: 8),
                TextField(
                  controller: text, minLines: 2, maxLines: 7, readOnly: locked,
                  decoration: InputDecoration(filled: true, fillColor: scheme.surface,
                    hintText: kind == 'list'
                        ? t('خط اول نام پروژه، هر خط بعدی یک مرحله', 'Project title, then one stage per line')
                        : t('عنوان و توضیحات را بنویسید', 'Title and details')),
                ),
                if (kind != 'list' && (projects.isNotEmpty || projectId != null))
                  DropdownButton<String>(
                    isExpanded: true,
                    value: projects.any((p) => p.id == projectId) ? projectId : null,
                    hint: Text(t('بدون پروژه', 'No project')),
                    items: [
                      DropdownMenuItem(value: '', child: Text(t('بدون پروژه', 'No project'))),
                      for (final p in projects)
                        DropdownMenuItem(value: p.id, child: Text(p.title, overflow: TextOverflow.ellipsis)),
                    ],
                    onChanged: locked ? null : (id) => setState(() => projectId = id == '' ? null : id),
                  ),
                const SizedBox(height: 8),
                FilledButton.icon(onPressed: saving ? null : save,
                  icon: const Icon(Icons.add_rounded),
                  label: Text(retry ? t('تلاش دوباره', 'Retry') : t('ثبت سریع', 'Quick capture'))),
              ],
            )),
          ),
          const SizedBox(height: 8),
          Wrap(spacing: 8, children: [
            for (final a in [
              ('/notes', Icons.edit_note, t('یادداشت‌ها', 'Notes')),
              ('/projects', Icons.checklist, t('پروژه‌ها', 'Projects')),
              ('/bookmarks', Icons.bookmarks_outlined, t('نشانک‌ها', 'Bookmarks')),
              ('/entertainment', Icons.auto_stories_outlined, t('کتاب و سرگرمی', 'Media library')),
              ('/inbox', Icons.inbox_outlined, t('صندوق ورودی', 'Inbox')),
              ('/agenda', Icons.event_note, t('موعدها', 'Agenda')),
            ])
              ActionChip(avatar: Icon(a.$2, size: 18), label: Text(a.$3),
                  onPressed: () => context.push(a.$1)),
          ]),
          if (overdue.isNotEmpty) ...[
            ListTile(title: Text(t('عقب‌افتاده', 'Overdue')),
                trailing: Text(localizeDigits(overdue.length, locale),
                    style: TextStyle(color: scheme.error))),
            for (final e in overdue.take(5))
              ListTile(
                leading: Icon(Icons.schedule, color: scheme.error),
                title: Text(e.title), subtitle: Text(primaryDateLabel(e.dateTime.toLocal(), locale)),
                onTap: () => showEntryDetails(context, e),
                trailing: IconButton(icon: const Icon(Icons.check_circle_outline),
                    tooltip: t('انجام شد', 'Complete'),
                    onPressed: () => ref.read(homeEntriesProvider.notifier).toggle(e.id)),
              ),
            if (overdue.length > 5)
              TextButton(onPressed: () => context.push('/agenda'), child: Text(t('همهٔ موعدها', 'All due dates'))),
          ],
          if (projects.isNotEmpty) ...[
            ListTile(title: Text(t('پروژه‌های فعال', 'Active projects'))),
            for (final p in projects.take(5))
              Builder(builder: (c) {
                final progress = p.checklistProgress;
                return ListTile(
                  title: Text(p.title),
                  subtitle: LinearProgressIndicator(value: progress, borderRadius: BorderRadius.circular(8)),
                  trailing: Text(localizeDigits('${(progress * 100).round()}%', locale)),
                  onTap: () => c.push('/projects/${p.id}'),
                );
              }),
          ],
          if (pinned.isNotEmpty) ...[
            ListTile(title: Text(t('سنجاق‌شده‌ها', 'Pinned notes'))),
            for (final n in pinned)
              ListTile(leading: const Icon(Icons.push_pin_outlined),
                title: Text(n.title.isEmpty ? n.plainText : n.title, maxLines: 2, overflow: TextOverflow.ellipsis),
                onTap: () => context.push('/notes/edit', extra: n.id)),
          ],
        ]),
      )),
    );
  }
}
