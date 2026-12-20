import 'package:raha_life/features/entertainment/entertainment_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:raha_life/features/projects/domain/project.dart';
import 'package:raha_life/features/projects/presentation/projects_controller.dart';
import 'package:raha_life/features/mininote/desk.dart';
import 'package:raha_life/features/home/domain/home_entry.dart';

void main() {
  test('media accepts localized counters and rejects invalid entries', () {
    expect(mediaNumber(' ۱۲۳ '), 123);
    expect(mediaNumber('٠٢'), 2);
    expect(mediaNumber('-1'), isNull);
    expect(mediaNumber('1.5'), isNull);
    expect(mediaNumber('10000000'), isNull);
  });

  test('a corrupt duplicate stage never loops in the tree', () {
    const row = ProjectChecklistItem(id: 'a', title: 'A', parentId: 'a');
    expect(StageTree([row]).visible({}), [row]);
    expect(() => StageTree([row, row]), throwsFormatException);
  });

  test('legacy rows keep exact shape, order and equal weights', () {
    final old = {'id': 'a', 'title': 'طراحی', 'done': true};
    final rows = [ProjectChecklistItem.fromJson(old),
      const ProjectChecklistItem(id: 'b', title: 'Build')];
    expect(rows.first.toJson(), old);
    expect(StageTree(rows).average(null), .5);
    expect(StageTree(rows).visible({}), rows);
  });

  test('weighted groups, nested toggle, round trip and template isolation', () {
    final n = ProjectsNotifier(persistenceEnabled: false);
    addTearDown(n.dispose);
    final project = n.add(title: 'Site', stages: ['Design', ' ', 'Build']);
    final root = project.checklist.first.id;
    n.addChecklist(project.id, 'Page', parentId: root);
    final child = n.state.single.checklist.last.id;
    n.editStage(project.id, root, 'New design', 3, 0);
    n.editStage(project.id, child, 'Page', 1, 50);
    final saved = ProjectData.fromJson(n.state.single.toJson());
    expect(saved.checklistProgress, .375);
    expect(StageTree(saved.checklist).visible({root}), hasLength(2));
    n.toggleChecklist(project.id, root);
    expect(n.state.single.checklistProgress, .75);
    expect(n.state.single.checklist.last.done, isTrue);
    final other = n.add(title: 'Copy', stages: ['Keep']);
    n.applyTemplate(other.id, project.id);
    final clone = n.state.last;
    expect(clone.checklist, hasLength(4));
    expect(clone.checklist.last.parentId, clone.checklist[1].id);
    expect(clone.checklist[1].id, isNot(root));
    expect(clone.checklistProgress, 0);
    expect(n.state.first.checklistProgress, .75);
    expect(() => n.addChecklist(other.id, 'Invalid', parentId: root), throwsStateError);
  });

  test('overdue excludes today, completed, habits and non-task records', () {
    final now = DateTime(2026, 12, 21, 17);
    final old = HomeEntry(id: 'a', type: HomeEntryType.affair, title: 'A',
        dateTime: DateTime(2026, 12, 20, 23));
    expect(overdueEntries([old, old.copyWith(completed: true),
      old.copyWith(dateTime: DateTime(2026, 12, 21)),
      HomeEntry(id: 'h', type: HomeEntryType.habit, title: 'H', dateTime: old.dateTime),
    ], now), [old]);
  });
}
