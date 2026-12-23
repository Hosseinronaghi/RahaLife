import 'package:flutter/services.dart';
import '../app_version.dart';
import 'dart:collection';
import 'dart:async';
import 'dart:convert';
import 'package:crypto/crypto.dart';

import 'package:flutter/foundation.dart';

import 'agenda.dart';

import 'package:shared_preferences/shared_preferences.dart';

import '../../features/widgets/data/home_widget_bridge.dart';
import 'reminder_service.dart';
import 'reminder_models.dart';

String publicReminderTitle(AgendaItem item, {required bool fa}) =>
    switch (item.type) {
      'medication' || 'cycle' || 'cycle_conflict' =>
        fa ? 'یادآوری رها' : 'Raha reminder',
      _ => item.title,
    };

// Keep a single native repeating schedule per open-ended daily plan.
// Dated courses stay finite. Prefer the next dose of each plan before
// filling spare slots with later doses and non-medical reminders.
List<AgendaItem> selectSchedules(List<AgendaItem> due) {
  final unique = <String>{};
  final first = <AgendaItem>[], later = <AgendaItem>[], other = <AgendaItem>[];
  final plans = <String>{};
  for (final item in due) {
    if (item.type != 'medication') {
      other.add(item);
      continue;
    }
    final key = item.recurringKey;
    if (key != null && !unique.add(key)) continue;
    final id = key ?? item.key.substring(0, item.key.lastIndexOf(':') < 0
        ? item.key.length : item.key.lastIndexOf(':'));
    (plans.add(id) ? first : later).add(item);
  }
  return [...first, ...later, ...other];
}

const refillVersionKey = 'reminders.refill.ready';
const refillChannel = MethodChannel('com.raha.life/refill');

class ReminderCoordinator {
  Timer? _timer;
  Future<void> _tail = Future<void>.value();
  void update(List<AgendaItem> items) {
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 700), () {
      _tail = _tail
          .catchError((Object _) {})
          .then((_) => reconcile(items))
          .catchError((Object e) {
            ReminderService.instance.lastError.value = e.toString();
          });
    });
  }

  Future<void> reconcile(List<AgendaItem> items, {bool background = false}) async {
    if (kIsWeb) return;
    final prefs = await SharedPreferences.getInstance();
    final fa = (prefs.getString('settings.locale') ?? 'fa') == 'fa';
    final service = ReminderService.instance;
    service.lastError.value = null;
    await service.initialize(background: background);
    await service.refreshTimezone();
    final now = DateTime.now();
    final due =
        items
            .where(
              (e) => !e.done && e.plan.enabled && _fireTime(e).isAfter(now),
            )
            .toList()
          ..sort((a, b) => _fireTime(a).compareTo(_fireTime(b)));
    final ordered = selectSchedules(due);
    // Android permits a larger rolling window than Darwin platforms.
    final android = defaultTargetPlatform == TargetPlatform.android;
    final capacity = android ? 180 : 60;
    final selected = ordered.take(capacity);
    if (!background && android) {
      final needsRefill = due.any((item) => item.recurringKey == null) ||
          ordered.length > capacity;
      try {
        if (needsRefill && !await prefs.setString(refillVersionKey, rahaAppVersion)) {
          throw StateError('Cannot arm background reminder refresh');
        }
        if (await refillChannel.invokeMethod<bool>('manage', needsRefill) != true) {
          throw StateError('Cannot register background reminder refresh');
        }
      } catch (_) {
        service.lastError.value = 'تمدید پس‌زمینه در دسترس نیست / Background refresh unavailable';
      }
    }
    final requests = <String, String>{
      for (final item in selected)
        (item.recurringKey ?? item.key): sha256
            .convert(
              utf8.encode(
                jsonEncode([
                  _fireTime(item).toUtc().toIso8601String(),
                  service.schedulingTimezone,
                  publicReminderTitle(item, fa: fa),
                  item.route,
                  item.plan.kind.name,
                  item.plan.repeat.name,
                  item.recurringKey,
                ]),
              ),
            )
            .toString(),
    };
    const key = 'reminders.managed_schedule.v1';
    final raw = prefs.getString(key);
    final managed = raw == null
        ? <String, String?>{}
        : Map<String, String?>.from(jsonDecode(raw) as Map);
    final existingIds = await service.pendingIds();
    final wantedItems = {for (final item in selected) (item.recurringKey ?? item.key): item};
    await reconcileReminderSchedules(
      managed: managed,
      wanted: requests,
      isPending: (key) => existingIds.contains(service.notificationId(key)),
      save: (state) async {
        if (!await prefs.setString(key, jsonEncode(state))) {
          throw StateError('Unable to persist reminder scheduling state.');
        }
      },
      schedule: (key) {
        final item = wantedItems[key]!;
        return service.schedule(
          key: key,
          title: publicReminderTitle(item, fa: fa),
          body: publicReminderTitle(item, fa: fa),
          eventDateTime: item.at,
          plan: item.recurringKey != null || item.type == 'finance_transaction'
              ? item.plan
              : item.plan.copyWith(repeat: ReminderRepeat.none),
          payload: 'route:${item.route}',
        );
      },
      cancel: service.cancelManaged,
    );
    final missed = ordered.skip(capacity).where((e) => e.type == 'medication').toList()
      ..sort((a, b) => _fireTime(a).compareTo(_fireTime(b)));
    service.firstUnscheduledDose.value = missed.isEmpty ? null : _fireTime(missed.first);
    if (background) return;
    try {
      await _updateWidget(prefs, items);
    } catch (error) {
      debugPrint('Home widget update failed: $error');
    }
  }

  DateTime _fireTime(AgendaItem item) =>
      item.at.subtract(Duration(minutes: item.plan.minutesBefore));

  Future<void> _updateWidget(
    SharedPreferences prefs,
    List<AgendaItem> items,
  ) async {
    final fa = (prefs.getString('settings.locale') ?? 'fa') == 'fa';
    final now = DateTime.now();
    final today = items
        .where(
          (e) =>
              e.at.year == now.year &&
              e.at.month == now.month &&
              e.at.day == now.day,
        )
        .toList();
    final upcoming = today.where((e) => !e.done && !e.at.isBefore(now)).firstOrNull;
    String first(String type) =>
          today.where((e) => e.type == type).map(
          (item) => publicReminderTitle(item, fa: fa),
        ).firstOrNull ?? '—';
    await RahaHomeWidgetBridge.updateDashboard(
      RahaWidgetDashboardData(
        todayTitle: fa ? 'امروز' : 'Today',
        todaySummary: '${today.length}',
        todayNextItem: upcoming == null
            ? '—'
            : publicReminderTitle(upcoming, fa: fa),
        affairsTitle: fa ? 'کارها' : 'Tasks',
        affairsSummary: first('affair'),
        medicationTitle: fa ? 'دارو' : 'Medication',
        medicationSummary: first('medication'),
        appointmentTitle: fa ? 'قرارها' : 'Appointments',
        appointmentSummary: first('appointment'),
        shoppingTitle: fa ? 'خرید' : 'Shopping',
        shoppingSummary: first('shopping_list'),
        birthdayTitle: fa ? 'تولد' : 'Birthday',
        birthdaySummary: first('birthday'),
        quickAddTitle: fa ? 'ثبت سریع' : 'Quick add',
        quickAddLabel: fa ? 'افزودن' : 'Add',
      ),
      hideSensitive: prefs.getBool('widgets.hideSensitive.v1') ?? true,
    );
  }

  void dispose() => _timer?.cancel();
}

// Only managed IDs are touched. An intent is persisted before a new OS write;
// after a crash, a null signature causes a safe retry using the same ID.
Future<void> reconcileReminderSchedules({
  required Map<String, String?> managed,
  required Map<String, String> wanted,
  required bool Function(String) isPending,
  required Future<void> Function(Map<String, String?>) save,
  required Future<bool> Function(String) schedule,
  required Future<void> Function(String) cancel,
}) async {
  var failed = false;
  for (final entry in wanted.entries) {
    if (managed[entry.key] == entry.value && isPending(entry.key)) continue;
    managed[entry.key] = null;
    await save(managed);
    if (!await schedule(entry.key)) {
      failed = true;
      continue;
    }
    managed[entry.key] = entry.value;
    await save(managed);
  }
  if (failed) return;
  for (final key
      in managed.keys.where((key) => !wanted.containsKey(key)).toList()) {
    await cancel(key);
    managed.remove(key);
    await save(managed);
  }
}
