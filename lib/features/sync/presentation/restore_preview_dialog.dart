import 'package:flutter/material.dart';
import '../../../core/localization/locale_formatters.dart';
import '../../../core/sync/backup/local_backup_service.dart';
import '../../../core/sync/backup/logical_drift_snapshot.dart';

Future<bool> showRestorePreview(
  BuildContext context,
  RestorePreview preview, {
  String? source,
}) async {
  if (!context.mounted) return false;
  final accepted = await showDialog<bool>(
    context: context,
    builder: (c) => _Preview(preview, source),
  );
  return accepted == true && context.mounted;
}

class _Preview extends StatefulWidget {
  const _Preview(this.preview, this.source);
  final RestorePreview preview;
  final String? source;
  @override
  State<_Preview> createState() => _PreviewState();
}

class _PreviewState extends State<_Preview> {
  int filter = 0;
  @override
  Widget build(BuildContext context) {
    final locale = Localizations.localeOf(context);
    String t(String fa, String en) => locale.languageCode == 'fa' ? fa : en;
    String n(int value) => localizedNumber(value, locale);
    final preview = widget.preview;
    final plan = preview.plan;
    final date = preview.date;
    final colors = Theme.of(context).colorScheme;
    final labels = [
      t('رکوردها', 'Records'),
      t('پیوست‌ها', 'Attachments'),
      t('تعارض‌ها', 'Conflicts'),
      t('حذف‌ها', 'Deletions'),
    ];
    final items = plan?.items ?? const <PreviewItem>[];
    final shown = filter == 0
        ? items
        : items
              .where(
                (e) => switch (filter) {
                  1 => e.attachment,
                  2 => e.action == RestoreAction.conflict,
                  _ => e.action == RestoreAction.remove,
                },
              )
              .toList(growable: false);
    String action(RestoreAction a) => switch (a) {
      RestoreAction.insert => t('افزودن', 'Add'),
      RestoreAction.update => t('به‌روزرسانی', 'Update'),
      RestoreAction.remove => t('حذف از دستگاه', 'Delete locally'),
      RestoreAction.tombstone => t('ثبت نشانگر حذف', 'Save deletion marker'),
      RestoreAction.keep => t('حفظ نسخهٔ فعلی', 'Keep current'),
      RestoreAction.conflict => t(
        'تعارض، حفظ نسخهٔ محلی',
        'Conflict, keep local',
      ),
    };
    const types = {
      'rich_note': 'یادداشت',
      'home_entry': 'برنامه',
      'project': 'پروژه',
      'person': 'شخص',
      'medication_plan': 'دارو',
      'medication_dose': 'نوبت مصرف',
      'attachment_blob': 'فایل',
      'attachment_chunk': 'قطعهٔ فایل',
      'attachment_link': 'پیوند فایل',
      'finance_account': 'حساب',
      'finance_transaction': 'تراکنش',
      'shopping_list': 'فهرست خرید',
      'shopping_item': 'کالای خرید',
    };
    return Dialog(
      insetPadding: const EdgeInsets.all(12),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 580, maxHeight: 740),
        child: Column(
          children: [
            Expanded(
              child: CustomScrollView(
                slivers: [
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(18, 20, 18, 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            t('پیش‌نمایش بازیابی', 'Restore preview'),
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                          if (widget.source != null)
                            Text(
                              widget.source!,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          if (date != null)
                            Text(
                              '${primaryDateLabel(date, locale)} · ${localizedTime(date, locale)}',
                            ),
                          const SizedBox(height: 12),
                          Text(
                            t(
                              'هنوز تغییری اعمال نشده است. تنظیمات متناظر با تأیید شما جایگزین می‌شوند.',
                              'Nothing has changed. Confirming replaces matching settings.',
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            '${t("تنظیمات", "Settings")}  ${n(preview.settings)}',
                          ),
                          if (plan == null)
                            Text(
                              t(
                                'قالب قدیمی است. شمارش رکوردها، پیوست‌ها و تعارض‌ها ممکن نیست.',
                                'Legacy format. Record, file and conflict counts are unavailable.',
                              ),
                            )
                          else ...[
                            Text(
                              '${t("تغییرات قابل اعمال", "Expected writes")}  ${n(plan.writes)}',
                            ),
                            Text(
                              t(
                                'شمار رکوردها شامل قطعه‌های فایل و نشانگرهای حذف است. سلامت پیوست‌های مدیریت‌شده بررسی شد.',
                                'Records include file chunks and deletion markers. Managed attachments have been verified.',
                              ),
                            ),
                            if (plan.deletions > 0)
                              Text(
                                t(
                                  'با تأیید، ${n(plan.deletions)} رکورد فعال از دستگاه حذف می‌شود.',
                                  'Confirming deletes ${n(plan.deletions)} local records.',
                                ),
                                style: TextStyle(
                                  color: colors.error,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            if (plan.conflicts > 0)
                              Text(
                                t(
                                  'تعارض‌ها برای بررسی جداگانه ذخیره می‌شوند.',
                                  'Conflicts will be saved for separate review.',
                                ),
                              ),
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              children: [
                                for (var i = 0; i < 4; i++)
                                  ChoiceChip(
                                    key: ValueKey('filter-$i'),
                                    label: Text(
                                      '${labels[i]}  ${n([plan.total, plan.attachments, plan.conflicts, plan.deletions][i])}',
                                    ),
                                    selected: filter == i,
                                    onSelected: (_) =>
                                        setState(() => filter = i),
                                  ),
                              ],
                            ),
                            if (shown.isEmpty)
                              Text(
                                t(
                                  'موردی در این بخش نیست.',
                                  'No matching items.',
                                ),
                              ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  SliverList.builder(
                    itemCount: shown.length,
                    itemBuilder: (c, index) {
                      final e = shown[index];
                      final warning =
                          e.action == RestoreAction.conflict ||
                          e.action == RestoreAction.remove;
                      return ListTile(
                        leading: Icon(
                          warning
                              ? Icons.warning_amber_rounded
                              : e.attachment
                              ? Icons.attach_file
                              : Icons.description_outlined,
                          color: warning ? colors.error : colors.primary,
                        ),
                        title: Text(
                          e.label,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          [
                            t(
                              types[e.type] ?? e.type,
                              e.type.replaceAll('_', ' '),
                            ),
                            action(e.action),
                            if (e.size != null)
                              '${n(e.size!)} ${t("بایت", "bytes")}',
                          ].join(' · '),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.all(10),
              child: OverflowBar(
                spacing: 8,
                children: [
                  TextButton(
                    autofocus: true,
                    onPressed: () => Navigator.pop(context, false),
                    child: Text(t('انصراف', 'Cancel')),
                  ),
                  FilledButton(
                    key: const ValueKey('accept-restore'),
                    onPressed: () => Navigator.pop(context, true),
                    child: Text(t('تأیید و بازیابی', 'Confirm restore')),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
