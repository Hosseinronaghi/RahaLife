import '../../../core/widgets/module_band.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../l10n/generated/app_localizations.dart';
import '../../../core/localization/locale_formatters.dart';
import '../../projects/presentation/projects_controller.dart';
import 'notes_controller.dart';

class NotesScreen extends ConsumerStatefulWidget {
  const NotesScreen({super.key});

  @override
  ConsumerState<NotesScreen> createState() => _NotesScreenState();
}

class _NotesScreenState extends ConsumerState<NotesScreen> {
  bool filtered = false;
  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final allItems = ref
        .watch(notesProvider)
        .where((item) => !item.archived)
        .toList();
    final projects = {
      for (final project in ref.watch(projectsProvider)) project.id: project,
    };
    final locale = Localizations.localeOf(context);

    final matching = allItems
        .where((item) => item.pinned)
        .toList(growable: false);
    final notes = filtered ? matching : allItems;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.professionalNotes)),
      body: Column(
        children: [
          ModuleBand(
            Area.notes,
            matching.length,
            filtered ? 'سنجاق‌شده · نمایش همه' : 'سنجاق‌شده',
            filtered ? 'Pinned · Show all' : 'Pinned',
            active: filtered,
            action: () => setState(() => filtered = !filtered),
          ),
          Expanded(
            child: filtered && matching.isEmpty
                ? Center(
                    child: TextButton(
                      onPressed: () => setState(() => filtered = false),
                      child: Text(
                        Localizations.localeOf(context).languageCode == 'fa'
                            ? 'موردی پیدا نشد · نمایش همه'
                            : 'No matches · Show all',
                      ),
                    ),
                  )
                : notes.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(28),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.edit_note_rounded,
                            size: 72,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                          const SizedBox(height: 16),
                          Text(l10n.noNotes),
                          const SizedBox(height: 16),
                          FilledButton.icon(
                            onPressed: () => context.push('/notes/edit'),
                            icon: const Icon(Icons.add_rounded),
                            label: Text(l10n.newNote),
                          ),
                        ],
                      ),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
                    itemCount: notes.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (context, index) {
                      final note = notes[index];
                      final project = note.projectId == null
                          ? null
                          : projects[note.projectId];
                      return Card(
                        child: ListTile(
                          contentPadding: const EdgeInsets.all(16),
                          leading: Icon(
                            note.pinned
                                ? Icons.push_pin_rounded
                                : Icons.notes_rounded,
                            color: Area.notes.ink(context),
                          ),
                          title: Text(
                            note.title.isEmpty ? l10n.notes : note.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const SizedBox(height: 6),
                              Text(
                                note.plainText.trim(),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 6),
                              Text(
                                primaryDateLabel(
                                  note.updatedAt.toLocal(),
                                  locale,
                                ),
                                style: Theme.of(context).textTheme.labelMedium,
                              ),
                              if (project != null) ...[
                                const SizedBox(height: 7),
                                Chip(
                                  visualDensity: VisualDensity.compact,
                                  avatar: const Icon(
                                    Icons.workspaces_rounded,
                                    size: 16,
                                  ),
                                  label: Text(
                                    project.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ],
                          ),
                          trailing: PopupMenuButton<String>(
                            onSelected: (value) async {
                              if (value == 'pin') {
                                ref
                                    .read(notesProvider.notifier)
                                    .togglePinned(note.id);
                              } else if (value == 'archive') {
                                ref
                                    .read(notesProvider.notifier)
                                    .archive(note.id);
                              } else if (value == 'delete') {
                                final confirmed = await showDialog<bool>(
                                  context: context,
                                  builder: (dialog) => AlertDialog(
                                    scrollable: true,
                                    title: Text(
                                      locale.languageCode == 'fa'
                                          ? 'یادداشت حذف شود؟'
                                          : 'Delete note?',
                                    ),
                                    content: Text(
                                      note.title.isEmpty
                                          ? note.plainText
                                          : note.title,
                                      maxLines: 3,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    actions: [
                                      TextButton(
                                        onPressed: () =>
                                            Navigator.pop(dialog, false),
                                        child: Text(l10n.cancel),
                                      ),
                                      FilledButton(
                                        onPressed: () =>
                                            Navigator.pop(dialog, true),
                                        child: Text(l10n.delete),
                                      ),
                                    ],
                                  ),
                                );
                                if (confirmed != true || !context.mounted) {
                                  return;
                                }
                                ref
                                    .read(notesProvider.notifier)
                                    .delete(note.id);
                              }
                            },
                            itemBuilder: (_) => [
                              PopupMenuItem(
                                value: 'pin',
                                child: Text(
                                  note.pinned ? l10n.unpinNote : l10n.pinNote,
                                ),
                              ),
                              PopupMenuItem(
                                value: 'archive',
                                child: Text(l10n.archiveNote),
                              ),
                              PopupMenuItem(
                                value: 'delete',
                                child: Text(l10n.delete),
                              ),
                            ],
                          ),
                          onTap: () =>
                              context.push('/notes/edit', extra: note.id),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
      floatingActionButton: notes.isEmpty
          ? null
          : FloatingActionButton.small(
              tooltip: l10n.newNote,
              onPressed: () => context.push('/notes/edit'),
              child: const Icon(Icons.add_rounded),
            ),
    );
  }
}
