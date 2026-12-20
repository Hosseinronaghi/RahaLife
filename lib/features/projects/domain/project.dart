class ProjectChecklistItem {
  const ProjectChecklistItem({
    required this.id,
    required this.title,
    this.done = false,
    this.parentId,
    this.weight = 1,
    this.partial = 0,
  });

  factory ProjectChecklistItem.fromJson(Map<String, Object?> json) =>
      ProjectChecklistItem(
        id: json['id']! as String,
        title: json['title']! as String,
        done: json['done'] as bool? ?? false,
        parentId: json['parentId'] as String?,
        weight: ((json['weight'] as num?)?.toInt() ?? 1).clamp(1, 100).toInt(),
        partial: ((json['partial'] as num?)?.toInt() ?? 0).clamp(0, 99).toInt(),
      );

  final String id;
  final String title;
  final bool done;

  final String? parentId;
  final int weight;
  final int partial;

  ProjectChecklistItem copyWith({bool? done, String? title, int? weight, int? partial}) =>
      ProjectChecklistItem(
        id: id,
        parentId: parentId,
        title: title ?? this.title,
        weight: weight ?? this.weight,
        done: done ?? this.done,
        partial: partial ?? (done == null ? this.partial : 0),
      );

  Map<String, Object?> toJson() => {
    'id': id, 'title': title, 'done': done,
    if (parentId != null) 'parentId': parentId,
    if (weight != 1) 'weight': weight,
    if (partial != 0) 'partial': partial,
  };
}

/// Persisted stages are parent-first. Treat broken references as roots so
/// legacy or damaged hierarchies cannot cause recursive loops.
class StageTree {
  StageTree(List<ProjectChecklistItem> items) {
    for (final item in items) {
      if (depth.containsKey(item.id)) {
        throw const FormatException('Duplicate stage identifier');
      }
      final parent = depth.containsKey(item.parentId) ? item.parentId : null;
      depth[item.id] = parent == null ? 0 : depth[parent]! + 1;
      (children[parent] ??= []).add(item);
    }
    for (final item in items.reversed) {
      progress[item.id] = children.containsKey(item.id)
          ? average(item.id)
          : item.done ? 1.0 : item.partial / 100;
    }
  }

  final children = <String?, List<ProjectChecklistItem>>{};
  final depth = <String, int>{};
  final progress = <String, double>{};

  double average(String? parent) {
    var total = 0, sum = 0.0;
    for (final child in children[parent] ?? const <ProjectChecklistItem>[]) {
      total += child.weight;
      sum += (progress[child.id] ?? 0) * child.weight;
    }
    return total == 0 ? 0 : sum / total;
  }

  List<ProjectChecklistItem> visible(Set<String> collapsed) {
    final stack = [...?children[null]?.reversed];
    final rows = <ProjectChecklistItem>[];
    while (stack.isNotEmpty) {
      final item = stack.removeLast();
      rows.add(item);
      if (!collapsed.contains(item.id)) {
        stack.addAll(children[item.id]?.reversed ?? const <ProjectChecklistItem>[]);
      }
    }
    return rows;
  }
}

class ProjectAttachment {
  const ProjectAttachment({
    required this.id,
    required this.name,
    required this.size,
    this.path,
  });

  factory ProjectAttachment.fromJson(Map<String, Object?> json) =>
      ProjectAttachment(
        id: json['id']! as String,
        name: json['name']! as String,
        size: (json['size'] as num?)?.toInt() ?? 0,
        path: json['path'] as String?,
      );

  final String id;
  final String name;
  final int size;
  final String? path;

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'size': size,
    'path': path,
  };
}

enum ProjectStatus { active, paused, done, archived }

class ProjectData {
  const ProjectData({
    required this.id,
    required this.title,
    required this.createdAt,
    this.description,
    this.status = ProjectStatus.active,
    this.progress = 0,
    this.startDate,
    this.dueDate,
    this.personIds = const [],
    this.checklist = const [],
    this.attachments = const [],
  });

  factory ProjectData.fromJson(Map<String, Object?> json) => ProjectData(
    id: json['id']! as String,
    title: json['title']! as String,
    createdAt: DateTime.parse(json['createdAt']! as String),
    description: json['description'] as String?,
    status: ProjectStatus.values.firstWhere(
      (item) => item.name == json['status'],
      orElse: () => ProjectStatus.active,
    ),
    progress: (json['progress'] as num?)?.toDouble() ?? 0,
    startDate: json['startDate'] == null
        ? null
        : DateTime.parse(json['startDate']! as String),
    dueDate: json['dueDate'] == null
        ? null
        : DateTime.parse(json['dueDate']! as String),
    personIds: (json['personIds'] as List<dynamic>? ?? const [])
        .map((item) => item.toString())
        .toList(growable: false),
    checklist: (json['checklist'] as List<dynamic>? ?? const [])
        .map(
          (item) => ProjectChecklistItem.fromJson(
            Map<String, Object?>.from(item as Map),
          ),
        )
        .toList(growable: false),
    attachments: (json['attachments'] as List<dynamic>? ?? const [])
        .map(
          (item) => ProjectAttachment.fromJson(
            Map<String, Object?>.from(item as Map),
          ),
        )
        .toList(growable: false),
  );

  final String id;
  final String title;
  final String? description;
  final ProjectStatus status;
  final double progress;
  final DateTime? startDate;
  final DateTime? dueDate;
  final List<String> personIds;
  final List<ProjectChecklistItem> checklist;
  final List<ProjectAttachment> attachments;
  final DateTime createdAt;

  double get checklistProgress {
    if (checklist.isEmpty) return progress.clamp(0, 1);
    return StageTree(checklist).average(null);
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'description': description,
    'status': status.name,
    'progress': progress,
    'startDate': startDate?.toIso8601String(),
    'dueDate': dueDate?.toIso8601String(),
    'personIds': personIds,
    'checklist': checklist.map((item) => item.toJson()).toList(),
    'attachments': attachments.map((item) => item.toJson()).toList(),
    'createdAt': createdAt.toIso8601String(),
  };

  ProjectData copyWith({
    String? title,
    String? description,
    ProjectStatus? status,
    double? progress,
    DateTime? startDate,
    DateTime? dueDate,
    List<String>? personIds,
    List<ProjectChecklistItem>? checklist,
    List<ProjectAttachment>? attachments,
  }) => ProjectData(
    id: id,
    title: title ?? this.title,
    description: description ?? this.description,
    status: status ?? this.status,
    progress: progress ?? this.progress,
    startDate: startDate ?? this.startDate,
    dueDate: dueDate ?? this.dueDate,
    personIds: personIds ?? this.personIds,
    checklist: checklist ?? this.checklist,
    attachments: attachments ?? this.attachments,
    createdAt: createdAt,
  );
}
