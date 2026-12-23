import '../../../core/persistence/write_status.dart';

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../core/persistence/drift_entity_repository.dart';
import '../domain/project.dart';

class ProjectsNotifier extends StateNotifier<List<ProjectData>> {
  ProjectsNotifier({
    this.persistenceEnabled = true,
    DriftEntityRepository? repository,
  }) : _repository = repository ?? DriftEntityRepository(),
       super(const []) {
    if (persistenceEnabled) {
      _ready = WriteStatus.load(_load);
    }
  }

  static const _entityType = 'project';
  static const _uuid = Uuid();
  Future<void> _ready = Future<void>.value();
  final bool persistenceEnabled;
  final DriftEntityRepository _repository;

  bool _loadFailed = false;

  Future<void> _load() async {
    try {
      await _repository.migrateLegacyList(
        migrationKey: 'v0.7.projects.v1',
        entityType: _entityType,
        preferenceKeys: const ['projects.v1'],
      );
      state = await _repository.loadTyped(_entityType, ProjectData.fromJson);
    } catch (error) {
      _loadFailed = true;
      WriteStatus.report(error);
    }
  }

  Future<void> _persist() async {
    if (!persistenceEnabled) return;
    await _ready;
    if (_loadFailed || _repository.incomplete) {
      throw StateError('بارگذاری ناقص است. / Reload before editing.');
    }
    await _repository.replaceAll(
      _entityType,
      state.map((item) => item.toJson()),
    );
  }

  ProjectData add({
    required String title,
    String? description,
    DateTime? startDate,
    DateTime? dueDate,
    List<String> personIds = const [],
    Iterable<String> stages = const [],
  }) {
    final project = ProjectData(
      id: _uuid.v4(),
      title: title.trim(),
      description: description?.trim().isEmpty ?? true
          ? null
          : description!.trim(),
      startDate: startDate,
      dueDate: dueDate,
      personIds: personIds,
      checklist: [
        for (final title in stages)
          if (title.trim().isNotEmpty)
            ProjectChecklistItem(id: _uuid.v4(), title: title.trim()),
      ],
      createdAt: DateTime.now().toUtc(),
    );
    state = [...state, project];
    WriteStatus.track(_persist(), retry: _persist);
    return project;
  }

  void update(ProjectData updated) {
    state = [
      for (final item in state)
        if (item.id == updated.id) updated else item,
    ];
    WriteStatus.track(_persist(), retry: _persist);
  }

  void delete(String id) {
    state = state.where((item) => item.id != id).toList(growable: false);
    WriteStatus.track(_persist(), retry: _persist);
  }

  void addChecklist(String projectId, String title, {String? parentId}) {
    final text = title.trim();
    if (text.isEmpty) return;
    final project = state.firstWhere((p) => p.id == projectId);
    if (parentId != null && !project.checklist.any((i) => i.id == parentId)) {
      throw StateError('Missing parent stage');
    }
    _saveStages(project, [
      ...project.checklist,
      ProjectChecklistItem(id: _uuid.v4(), title: text, parentId: parentId),
    ]);
  }

  void _saveStages(ProjectData project, List<ProjectChecklistItem> rows) {
    final tree = StageTree(rows);
    update(project.copyWith(checklist: [
      for (final row in rows)
        if (tree.children.containsKey(row.id))
          row.copyWith(done: tree.progress[row.id] == 1)
        else
          row,
    ]));
  }

  void editStage(String projectId, String id, String title, int weight, int percent) {
    if (title.trim().isEmpty || weight < 1 || weight > 100 ||
        percent < 0 || percent > 100) {
      throw ArgumentError('Invalid stage');
    }
    final project = state.firstWhere((p) => p.id == projectId);
    _saveStages(project, [
      for (final row in project.checklist)
        if (row.id == id)
          row.copyWith(title: title.trim(), weight: weight,
              done: percent == 100, partial: percent == 100 ? 0 : percent)
        else
          row,
    ]);
  }

  void toggleChecklist(String projectId, String checklistId) {
    final project = state.firstWhere((p) => p.id == projectId);
    final tree = StageTree(project.checklist);
    final done = tree.progress[checklistId] != 1;
    final affected = {checklistId};
    for (final row in project.checklist) {
      if (affected.contains(row.parentId)) affected.add(row.id);
    }
    _saveStages(project, [
      for (final row in project.checklist)
        if (affected.contains(row.id)) row.copyWith(done: done) else row,
    ]);
  }

  void applyTemplate(String projectId, String sourceId) {
    final target = state.firstWhere((p) => p.id == projectId);
    final source = state.firstWhere((p) => p.id == sourceId);
    if (sourceId == projectId || source.checklist.isEmpty) return;
    final ids = {for (final row in source.checklist) row.id: _uuid.v4()};
    _saveStages(target, [
      ...target.checklist,
      for (final row in source.checklist)
        ProjectChecklistItem(id: ids[row.id]!, parentId: ids[row.parentId],
            title: row.title, weight: row.weight),
    ]);
  }

  void addAttachment(String projectId, ProjectAttachment attachment) {
    state = [
      for (final item in state)
        if (item.id == projectId)
          item.copyWith(attachments: [...item.attachments, attachment])
        else
          item,
    ];
    WriteStatus.track(_persist(), retry: _persist);
  }

  void removeAttachment(String projectId, String attachmentId) {
    state = [
      for (final item in state)
        if (item.id == projectId)
          item.copyWith(
            attachments: item.attachments
                .where((attachment) => attachment.id != attachmentId)
                .toList(growable: false),
          )
        else
          item,
    ];
    WriteStatus.track(_persist(), retry: _persist);
  }
}

final projectsProvider =
    StateNotifierProvider<ProjectsNotifier, List<ProjectData>>(
      (ref) => ProjectsNotifier(),
    );
