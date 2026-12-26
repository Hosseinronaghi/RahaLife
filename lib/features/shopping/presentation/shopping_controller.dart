import 'catalog.dart';
import '../../../core/persistence/write_status.dart';

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../core/notifications/reminder_models.dart';
import '../../../core/notifications/reminder_service.dart';
import '../data/shopping_drift_repository.dart';
import '../domain/shopping_list.dart';

class ShoppingNotifier extends StateNotifier<List<ShoppingListData>> {
  ShoppingNotifier({
    this.persistenceEnabled = true,
    ShoppingDriftRepository? repository,
  }) : _repository = repository ?? ShoppingDriftRepository(),
       super(const []) {
    if (persistenceEnabled) {
      _ready = WriteStatus.load(_load);
    }
  }

  static const _uuid = Uuid();
  Future<void> _ready = Future<void>.value();
  final bool persistenceEnabled;
  final ShoppingDriftRepository _repository;

  bool _loadFailed = false;

  Future<void> _load() async {
    try {
      state = await _repository.load();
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
    await _repository.saveAll(state);
  }

  ShoppingListData addList(
    String title,
    List<String> itemTitles, {
    DateTime? scheduledAt,
    String? location,
    String? address,
    ReminderPlan reminder = const ReminderPlan(),
  }) {
    final seen = <String>{};
    final items = itemTitles
        .where((item) => item.trim().isNotEmpty && seen.add(groceryKey(item)))
        .map((item) => ShoppingItemData(id: _uuid.v4(), title: item.trim()))
        .toList();
    final list = ShoppingListData(
      id: _uuid.v4(),
      title: title.trim(),
      items: items,
      scheduledAt: scheduledAt,
      location: location?.trim().isEmpty ?? true ? null : location!.trim(),
      address: address?.trim().isEmpty ?? true ? null : address!.trim(),
      reminder: reminder,
    );
    state = [...state, list];
    WriteStatus.track(_persist(), retry: _persist);
    return list;
  }

  void linkAffair(String listId, String affairId) {
    state = [
      for (final list in state)
        if (list.id == listId)
          list.copyWith(linkedAffairId: affairId)
        else
          list,
    ];
    WriteStatus.track(_persist(), retry: _persist);
  }

  void addItems(String listId, List<String> itemTitles) => addProducts(
    listId,
    itemTitles.map(
      (t) => (title: t, alt: t, unit: '', category: '', group: 20),
    ),
  );
  void addProducts(String listId, Iterable<Grocery> products) {
    final list = state.firstWhere((e) => e.id == listId);
    final keys = list.items.map((e) => groceryKey(e.title)).toSet();
    final additions = [
      for (final g in products)
        if (g.title.trim().isNotEmpty &&
            !keys.contains(groceryKey(g.alt)) &&
            keys.add(groceryKey(g.title)))
          ShoppingItemData(
            id: _uuid.v4(),
            title: g.title.trim(),
            unit: g.unit.isEmpty ? null : g.unit,
            quantity: g.unit.isEmpty ? null : 1,
          ),
    ];
    if (additions.isEmpty) return;
    state = [
      for (final row in state)
        row.id == listId
            ? row.copyWith(
                items: [...list.items, ...additions],
                completed: false,
              )
            : row,
    ];
    WriteStatus.track(_persist(), retry: _persist);
  }

  bool editProduct(String listId, ShoppingItemData updated) {
    final list = state.firstWhere((e) => e.id == listId);
    if (list.items.any(
      (e) =>
          e.id != updated.id &&
          groceryKey(e.title) == groceryKey(updated.title),
    )) {
      return false;
    }
    state = [
      for (final row in state)
        row.id == listId
            ? row.copyWith(
                items: [
                  for (final item in row.items)
                    item.id == updated.id ? updated : item,
                ],
              )
            : row,
    ];
    WriteStatus.track(_persist(), retry: _persist);
    return true;
  }

  void toggleItem(String listId, String itemId) {
    state = [
      for (final list in state)
        if (list.id == listId)
          list.copyWith(
            items: [
              for (final item in list.items)
                if (item.id == itemId)
                  item.copyWith(checked: !item.checked)
                else
                  item,
            ],
            completed:
                list.items.isNotEmpty &&
                list.items.every(
                  (item) => item.id == itemId ? !item.checked : item.checked,
                ),
          )
        else
          list,
    ];
    WriteStatus.track(_persist(), retry: _persist);
  }

  void deleteList(String id) {
    state = state.where((list) => list.id != id).toList();
    if (persistenceEnabled) {
      unawaited(ReminderService.instance.cancel('shopping:$id'));
    }
    WriteStatus.track(_persist(), retry: _persist);
  }
}

final shoppingProvider =
    StateNotifierProvider<ShoppingNotifier, List<ShoppingListData>>(
      (ref) => ShoppingNotifier(),
    );
