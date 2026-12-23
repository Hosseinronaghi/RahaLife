import '../../../core/sync/providers/android_folder.dart';
import 'package:raha_life/core/widgets/action_grid.dart';
import 'sync_quarantine_sheet.dart';
import 'restore_preview_dialog.dart';

import 'package:go_router/go_router.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../../core/security/device_gate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/localization/locale_formatters.dart';
import '../../../core/sync/providers/backup_target.dart';
import '../domain/sync_settings.dart';
import 'sync_conflicts_sheet.dart';
import 'sync_controller.dart';
import 'widgets/sync_connection_sheet.dart';
import 'widgets/cloud_connect_button.dart';
import '../../../core/sync/providers/backup_target_factory.dart';
import '../../../core/sync/providers/icloud_backup_target.dart';

class SyncCenterScreen extends ConsumerWidget {
  const SyncCenterScreen({this.advanced = false, super.key});
  final bool advanced;

  bool _fa(BuildContext context) =>
      Localizations.localeOf(context).languageCode == 'fa';

  String _t(BuildContext context, String fa, String en) =>
      _fa(context) ? fa : en;

  bool get _canShareBackupFile =>
      kIsWeb || defaultTargetPlatform != TargetPlatform.linux;

  bool _canRecordSync(SyncConnectionProfile connection) =>
      connection.enabled &&
      (connection.kind == SyncProviderKind.rahaServer ||
          connection.kind == SyncProviderKind.customHttp) &&
      (connection.purpose == SyncTargetPurpose.sync ||
          connection.purpose == SyncTargetPurpose.both);

  bool _canBackup(SyncConnectionProfile connection) =>
      connection.enabled &&
      (connection.purpose == SyncTargetPurpose.backup ||
          connection.purpose == SyncTargetPurpose.both) &&
      supportsAutomaticBackup(connection.kind);

  Future<void> _connectICloud(BuildContext context, WidgetRef ref) async {
    final controller = ref.read(syncSettingsProvider.notifier);
    final result = await ICloudBackupTarget().testConnection();
    if (!context.mounted) return;
    if (!result.success) {
      await _showResult(
        context,
        success: false,
        successFa: '',
        successEn: '',
        failureDetails: _t(
          context,
          'حساب iCloud و فعال بودن دسترسی پشتیبان در نسخهٔ امضاشده را بررسی کنید.',
          result.message,
        ),
      );
      return;
    }
    try {
      await controller.addConnection(
        name: 'iCloud',
        kind: SyncProviderKind.iCloud,
        purpose: SyncTargetPurpose.backup,
        config: const {},
        credentials: const {},
      );
      if (!context.mounted) return;
      await _showResult(
        context,
        success: true,
        successFa: 'پوشهٔ پشتیبان iCloud در دسترس است.',
        successEn: 'The iCloud backup folder is available.',
      );
    } catch (_) {
      if (!context.mounted) return;
      await _showResult(context, success: false, successFa: '', successEn: '');
    }
  }

  Future<void> _showResult(
    BuildContext context, {
    required bool success,
    required String successFa,
    required String successEn,
    String? failureDetails,
  }) async {
    if (!context.mounted) return;
    final message = !success && failureDetails == 'restore_changed'
        ? _t(
            context,
            'نتیجهٔ ادغام تغییر کرده است. پشتیبان را دوباره بررسی کنید.',
            'The merge outcome changed. Preview the backup again.',
          )
        : !success && failureDetails == 'restore_invalid'
        ? _t(
            context,
            'اعتبارسنجی ناموفق بود. فایل، پیوست‌ها و کلید بازیابی را بررسی کنید.',
            'Validation failed. Check the file, attachments and recovery key.',
          )
        : !success && failureDetails == 'backup_destinations_failed'
        ? _t(
            context,
            'پشتیبان‌گیری در بعضی مقصدها انجام نشد. زمان آخرین بارگذاری را بررسی کنید.',
            'Not all backups succeeded. Check each destination.',
          )
        : success
        ? _t(context, successFa, successEn)
        : _t(
            context,
            'عملیات انجام نشد. تنظیمات اتصال و کلید بازیابی را بررسی کنید.',
            'The operation could not be completed. Check the connection and recovery key.',
          );
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        action:
            !success &&
                failureDetails != null &&
                failureDetails.isNotEmpty &&
                !const {
                  'restore_changed',
                  'restore_invalid',
                }.contains(failureDetails)
            ? SnackBarAction(
                label: _t(context, 'جزئیات', 'Details'),
                onPressed: () {
                  showDialog<void>(
                    context: context,
                    builder: (dialogContext) => AlertDialog(
                      title: Text(
                        _t(context, 'جزئیات فنی', 'Technical details'),
                      ),
                      content: SelectableText(failureDetails),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.of(dialogContext).pop(),
                          child: Text(_t(context, 'بستن', 'Close')),
                        ),
                      ],
                    ),
                  );
                },
              )
            : null,
      ),
    );
  }

  Future<void> _addConnection(
    BuildContext context,
    WidgetRef ref,
    SyncProviderKind kind,
  ) async {
    if (kIsWeb && kind == SyncProviderKind.sftp) {
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(_t(context, 'SFTP در نسخه وب', 'SFTP on web')),
          content: Text(
            _t(
              context,
              'مرورگر اجازه اتصال مستقیم TCP/SSH نمی‌دهد. SFTP در Android، iPhone، Windows، macOS و Linux فعال است. برای وب از WebDAV، S3 یا HTTPS API استفاده کنید.',
              'Browsers cannot open direct TCP/SSH connections. SFTP is available on Android, iPhone, Windows, macOS and Linux. Use WebDAV, S3 or HTTPS API on web.',
            ),
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text(_t(context, 'متوجه شدم', 'Got it')),
            ),
          ],
        ),
      );
      return;
    }
    final draft = await showSyncConnectionSheet(context, kind: kind);
    if (draft == null || !context.mounted) return;
    final notifier = ref.read(syncSettingsProvider.notifier);
    final id = await notifier.addConnection(
      name: draft.name,
      kind: draft.kind,
      purpose: draft.purpose,
      config: draft.config,
      credentials: draft.credentials,
    );
    final result = await notifier.testConnection(id);
    if (!context.mounted) return;
    await _showResult(
      context,
      success: result.success,
      successFa: 'اتصال ذخیره شد و آزمایش اتصال موفق بود.',
      successEn: 'Connection saved and tested successfully.',
      failureDetails: result.message,
    );
  }

  Future<void> _exportBackup(BuildContext context, WidgetRef ref) async {
    final notifier = ref.read(syncSettingsProvider.notifier);
    final ok = await notifier.exportEncryptedBackup();
    if (!context.mounted) return;
    await _showResult(
      context,
      success: ok,
      successFa: 'پشتیبان رمزگذاری‌شده ذخیره شد.',
      successEn: 'Encrypted backup saved.',
      failureDetails: ref.read(syncSettingsProvider).lastActionMessage,
    );
  }

  Future<Set<String>?> _choose(BuildContext context, Set<String> groups) async {
    if (!context.mounted) return null;
    final chosen = {...groups};
    const names = {
      'finance': 'امور مالی',
      'tasks': 'تقویم و کارها',
      'health': 'سلامت و داروها',
      'shopping': 'خرید',
      'projects': 'پروژه‌ها',
      'files': 'فایل‌ها',
      'settings': 'تنظیمات',
      'notes': 'یادداشت‌ها',
      'people': 'افراد',
      'bookmarks': 'نشانک‌ها',
      'entertainment': 'سرگرمی',
      'other': 'سایر رکوردها',
    };
    return showDialog<Set<String>>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, update) => AlertDialog(
          title: Text(_t(c, 'انتخاب برای بازیابی', 'Select data to restore')),
          scrollable: true,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                _t(
                  c,
                  'پیوست‌های لازم همراه رکورد انتخابی بازیابی می‌شوند. بخش‌های مرتبط مثل پروژه و افراد را نیز در صورت نیاز انتخاب کنید.',
                  'Required attachments follow selected records. Select related projects or people if needed.',
                ),
              ),
              CheckboxListTile(
                value: chosen.length == groups.length,
                title: Text(_t(c, 'همه', 'All')),
                onChanged: (v) => update(() {
                  if (v == true) {
                    chosen.addAll(groups);
                  } else {
                    chosen.clear();
                  }
                }),
              ),
              for (final g in groups)
                CheckboxListTile(
                  value: chosen.contains(g),
                  title: Text(
                    _t(c, names[g] ?? g, g[0].toUpperCase() + g.substring(1)),
                  ),
                  onChanged: (v) => update(() {
                    if (v == true) {
                      chosen.add(g);
                    } else {
                      chosen.remove(g);
                    }
                  }),
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: Text(_t(c, 'انصراف', 'Cancel')),
            ),
            FilledButton(
              onPressed: chosen.isEmpty ? null : () => Navigator.pop(c, chosen),
              child: Text(_t(c, 'پیش‌نمایش', 'Preview')),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _history(BuildContext context, WidgetRef ref) async {
    final notifier = ref.read(syncSettingsProvider.notifier);
    final locale = Localizations.localeOf(context);
    try {
      final versions = await notifier.history();
      if (!context.mounted) return;
      final id = await showDialog<int>(
        context: context,
        builder: (c) => AlertDialog(
          scrollable: true,
          title: Text(_t(c, 'نسخه‌های این دستگاه', 'On-device versions')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                _t(
                  c,
                  'سه نسخهٔ آخر را رمزگذاری و روی همین دستگاه نگه می‌داریم. ذخیرهٔ چهارمین نسخه، قدیمی‌ترین را حذف می‌کند. برای تعویض گوشی، فایل و کلید بازیابی را جداگانه نگه دارید.',
                  'Keeps the last three encrypted snapshots here. Saving a fourth removes the oldest. Export a file and keep your recovery key separately before switching devices.',
                ),
              ),
              for (final v in versions)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.restore),
                  title: Text(primaryDateLabel(v.date, locale)),
                  subtitle: Text(
                    '${localizedTime(v.date, locale)} · ${localizedNumber((v.size / 1024).ceil(), locale)} KB',
                  ),
                  onTap: () => Navigator.pop(c, v.id),
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: Text(_t(c, 'بستن', 'Close')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, 0),
              child: Text(_t(c, 'ذخیره نسخه جدید', 'Save snapshot')),
            ),
          ],
        ),
      );
      if (id == null || !context.mounted) return;
      if (id != 0) {
        await _importBackup(context, ref, id);
        return;
      }
      await notifier.saveVersion();
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              _t(
                context,
                'نسخهٔ رمزگذاری‌شده ذخیره شد',
                'Encrypted snapshot saved',
              ),
            ),
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '${_t(context, 'خطای نسخهٔ محلی', 'Snapshot error')} • $e',
            ),
          ),
        );
      }
    }
  }

  Future<void> _importBackup(
    BuildContext context,
    WidgetRef ref, [
    int? versionId,
  ]) async {
    final notifier = ref.read(syncSettingsProvider.notifier);
    final ok = await notifier.importEncryptedBackup(
      versionId: versionId,
      choose: (groups) => _choose(context, groups),
      confirm: (preview) => showRestorePreview(context, preview),
    );
    if (!context.mounted ||
        ref.read(syncSettingsProvider).lastActionMessage ==
            'restore_cancelled') {
      return;
    }
    await _showResult(
      context,
      success: ok,
      successFa: 'پشتیبان بازیابی شد. برنامه را یک‌بار دوباره باز کنید.',
      successEn: 'Backup restored. Restart the app once.',
      failureDetails: ref.read(syncSettingsProvider).lastActionMessage,
    );
  }

  Future<void> _showRecoveryKey(BuildContext context, WidgetRef ref) async {
    if (DeviceGate.supported && !await DeviceGate.authenticate()) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(
          _t(context, 'ابتدا قفل دستگاه را فعال و هویت را تأیید کنید.', 'Enable device lock and authenticate first.'))));
      }
      return;
    }
    if (!context.mounted) return;
    await DeviceGate.protectKey(true);
    try {
      if (!context.mounted) return;
    final key = await ref
        .read(syncSettingsProvider.notifier)
        .exportRecoveryKey();
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(_t(context, 'کلید بازیابی', 'Recovery key')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _t(
                context,
                'این کلید برای بازکردن پشتیبان‌های رمزگذاری‌شده روی دستگاه جدید لازم است. آن را در جای امن نگه دارید و برای دیگران نفرستید.',
                'This key is required to open encrypted backups on a new device. Store it safely and do not share it.',
              ),
            ),
            const SizedBox(height: 14),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Text(key, textDirection: TextDirection.ltr),
            ),
          ],
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(_t(context, 'بستن', 'Close')),
          ),
        ],
      ),
    );
    } finally {
      await DeviceGate.protectKey(false);
    }
  }

  Future<bool> _confirmDestination(
    BuildContext context,
    SyncConnectionProfile profile,
  ) async {
    if (!context.mounted) return false;
    return await showDialog<bool>(
          context: context,
          builder: (dialog) => AlertDialog(
            title: Text(
              _t(context, 'تأیید مقصد سینک', 'Confirm sync destination'),
            ),
            content: Text(
              _t(
                context,
                profile.config['privateRecords'] == 'true'
                    ? 'فقط محتوای بخش‌های انتخابی به صورت رمزگذاری‌شده به ${profile.name} ارسال می‌شود. کلید را جدا نگه دارید.'
                    : 'سرور می‌تواند داده‌ها را بخواند. داده‌های محلیِ بخش‌های انتخاب‌شده به «${profile.name}» در ${profile.config['baseUrl'] ?? ''} ارسال می‌شوند. فقط اگر مقصد و حساب را می‌شناسید ادامه دهید.',
                profile.config['privateRecords'] == 'true'
                    ? 'Encrypted content will be sent to ${profile.name}. Preserve your workspace key.'
                    : 'The server can read your records. Selected local data will be sent to “${profile.name}” at ${profile.config['baseUrl'] ?? ''}. Continue only if this destination and account are intended.',
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialog, false),
                child: Text(_t(context, 'لغو', 'Cancel')),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialog, true),
                child: Text(_t(context, 'تأیید و سینک', 'Confirm and sync')),
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<void> _importRecoveryKey(BuildContext context, WidgetRef ref) async {
    final controller = TextEditingController();
    final value = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          _t(context, 'واردکردن کلید بازیابی', 'Import recovery key'),
        ),
        content: TextField(
          controller: controller,
          minLines: 2,
          maxLines: 4,
          autocorrect: false,
          enableSuggestions: false,
          decoration: InputDecoration(
            labelText: _t(context, 'کلید بازیابی', 'Recovery key'),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(_t(context, 'انصراف', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(controller.text),
            child: Text(_t(context, 'واردکردن', 'Import')),
          ),
        ],
      ),
    );
    controller.dispose();
    if (value == null || value.trim().isEmpty || !context.mounted) return;
    final ok = await ref
        .read(syncSettingsProvider.notifier)
        .importRecoveryKey(value);
    if (!context.mounted) return;
    await _showResult(
      context,
      success: ok,
      successFa: 'کلید بازیابی روی این دستگاه ثبت شد.',
      successEn: 'Recovery key imported on this device.',
      failureDetails: ref.read(syncSettingsProvider).lastActionMessage,
    );
  }

  Future<void> _linkFolder(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final name = await ref.read(syncSettingsProvider.notifier).connectFolder();
      if (!context.mounted || name == null) return;
      messenger.showSnackBar(SnackBar(content: Text(_t(context,
          'پوشهٔ «$name» به مقصدهای پشتیبان افزوده شد.',
          'Backup folder ready: $name'))));
    } catch (_) {
      if (!context.mounted) return;
      messenger.showSnackBar(SnackBar(content: Text(_t(context,
          'اجازهٔ خواندن و نوشتن پوشه در دسترس نیست. پوشهٔ دیگری انتخاب کنید یا فایل را بفرستید.',
          'Choose another writable folder or send the file instead.'))));
    }
  }

  Future<void> _cloudActions(BuildContext context, WidgetRef ref,
      SyncProviderKind kind) async {
    final name = AndroidFolder.apps[kind]!;
    String t(String fa, String en) => _t(context, fa, en);
    final action = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheet) => SafeArea(child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(name, style: Theme.of(sheet).textTheme.titleLarge),
          const SizedBox(height: 8),
          Text(t('برای پشتیبان‌گیری، فایل رمزگذاری‌شده را در حساب خود ذخیره کنید. کلید بازیابی را جدا نگه دارید.',
              'Save the encrypted file to your account. Keep the recovery key separately.')),
          const SizedBox(height: 14),
          if (AndroidFolder.supported) ...[
            FilledButton.icon(key: const ValueKey('send-cloud-app'),
              onPressed: () => Navigator.pop(sheet, 'send'),
              icon: const Icon(Icons.send_outlined),
              label: Text(t('ارسال به برنامهٔ $name', 'Send to $name app'))),
            const SizedBox(height: 10),
          ],
          OutlinedButton.icon(
            onPressed: () => Navigator.pop(sheet, 'export'),
            icon: const Icon(Icons.save_alt),
            label: Text(t('انتخاب محل ذخیره', 'Choose save location'))),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: () => Navigator.pop(sheet, 'restore'),
            icon: const Icon(Icons.restore),
            label: Text(t('پیش‌نمایش فایل پشتیبان', 'Preview a backup file'))),
          const SizedBox(height: 12),
          Text(t('در انتخاب‌گر فایل، $name را از فهرست مکان‌ها انتخاب کنید. اگر در فهرست نیست، فایل را در برنامهٔ سرویس ذخیره یا دانلود کنید.',
            'In the file picker, select $name under locations. If unavailable, use the provider app to save or download the file.'),
            style: Theme.of(sheet).textTheme.bodySmall),
          if (CloudConnectButton.registered(kind)) ...[
            const Divider(height: 28),
            CloudConnectButton(kind: kind),
          ],
        ]),
      )),
    );
    if (!context.mounted || action == null) return;
    if (action == 'restore') return _importBackup(context, ref);
    if (action == 'export') return _exportBackup(context, ref);
    if (action != 'send') return;
    try {
      final opened = await ref.read(syncSettingsProvider.notifier).sendToCloudApp(kind);
      if (!context.mounted) return;
      if (opened) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t(
          'ذخیره را در $name تکمیل و بررسی کنید.', 'Finish and check the upload in $name.'))));
        return;
      }
      final save = await showDialog<bool>(
        context: context, builder: (d) => AlertDialog(
          title: Text(name),
          content: Text(t('برنامهٔ $name برای دریافت این فایل در دسترس نیست. محل ذخیره را خودتان انتخاب می‌کنید؟',
              '$name cannot receive this file. Choose a save location instead?')),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d, false), child: Text(t('لغو', 'Cancel'))),
            FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(t('انتخاب محل ذخیره', 'Choose location'))),
          ],
        ),
      );
      if (context.mounted && save == true) await _exportBackup(context, ref);
    } catch (_) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t(
        'ایجاد یا ارسال پشتیبان انجام نشد. فضای خالی دستگاه را بررسی کنید.',
        'Could not prepare or send the backup. Check device storage.'))));
    }
  }

  Widget _cloudCard(BuildContext context, WidgetRef ref, bool busy) {
    String t(String fa, String en) => _t(context, fa, en);
    return _SectionCard(
      title: t('فضای ابری شخصی', 'Personal cloud'),
      icon: Icons.cloud_outlined,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(t('سرویس خود را برای ذخیره یا بازیابی پشتیبان رمزگذاری‌شده انتخاب کنید.',
            'Choose where to save or open an encrypted backup.')),
        const SizedBox(height: 12),
        ButtonRows(children: [
          for (final entry in AndroidFolder.apps.entries)
            OutlinedButton.icon(
              key: ValueKey(entry.key),
              onPressed: busy ? null : () => _cloudActions(context, ref, entry.key),
              icon: const Icon(Icons.cloud_outlined, size: 19),
              label: Text(entry.value, textAlign: TextAlign.center),
            ),
          OutlinedButton.icon(
            onPressed: busy ? null : () => _exportBackup(context, ref),
            icon: const Icon(Icons.folder_open_outlined, size: 19),
            label: Text(t('سایر فضاها', 'Other locations'), textAlign: TextAlign.center)),
          if (ICloudBackupTarget.supported)
            OutlinedButton.icon(
              onPressed: busy || ref.watch(syncSettingsProvider).connections.any(
                  (e) => e.kind == SyncProviderKind.iCloud) ? null : () => _connectICloud(context, ref),
              icon: const Icon(Icons.apple_rounded), label: const Text('iCloud')),
        ]),
        if (AndroidFolder.supported) ...[
          const SizedBox(height: 12),
          FilledButton.tonalIcon(
            key: const ValueKey('link-cloud-folder'),
            onPressed: busy ? null : () => _linkFolder(context, ref),
            icon: const Icon(Icons.create_new_folder_outlined),
            label: Text(t('اتصال پوشهٔ پشتیبان', 'Link backup folder'))),
          const SizedBox(height: 8),
          Text(t('برای پشتیبان‌گیری خودکار، پوشه‌ای با اجازهٔ خواندن و نوشتن انتخاب کنید. فقط بعضی سرویس‌ها این دسترسی را می‌دهند. ذخیره در پوشهٔ محلی به معنی آپلود ابری نیست.',
            'Automatic backups require a writable folder. Only some providers support this. Saving locally does not confirm a cloud upload.'),
            style: Theme.of(context).textTheme.bodySmall),
        ],
      ]),
    );
  }

  Widget _simple(BuildContext context, WidgetRef ref) {
    final state = ref.watch(syncSettingsProvider);
    final notifier = ref.read(syncSettingsProvider.notifier);
    final busy = state.busyConnectionId != null;
    final syncReady = state.connections.any(_canRecordSync);
    final destinations = state.connections.where(_canBackup).toList();
    final backupReady =
        destinations.isNotEmpty &&
        state.strategy == PersonalSyncStrategy.providerBased;
    String stamp(DateTime? date) => date == null
        ? _t(context, 'هنوز انجام نشده', 'Not yet completed')
        : '${compactDualDate(date.toLocal(), Localizations.localeOf(context))} — ${TimeOfDay.fromDateTime(date.toLocal()).format(context)}';
    return Scaffold(
      appBar: AppBar(
        title: Text(
          _t(context, 'همگام‌سازی و پشتیبان‌گیری', 'Sync and backup'),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            _t(
              context,
              'همگام‌سازی تغییرات را بین دستگاه‌ها منتقل می‌کند. پشتیبان‌گیری نسخه‌ای برای بازیابی اطلاعات نگه می‌دارد.',
              'Sync transfers changes between devices. Backups keep a copy for recovery.',
            ),
          ),
          const SizedBox(height: 16),
          _SectionCard(
            title: _t(
              context,
              'همگام‌سازی بین دستگاه‌ها',
              'Sync between devices',
            ),
            icon: Icons.sync,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  !syncReady
                      ? _t(
                          context,
                          'هنوز اتصالی تنظیم نشده است.',
                          'No connection configured yet.',
                        )
                      : busy
                      ? _t(context, 'در حال انجام…', 'Working…')
                      : state.conflicts > 0
                      ? _t(
                          context,
                          'بعضی تغییرات نیاز به بررسی دارند.',
                          'Some changes need review.',
                        )
                      : state.lastActionSucceeded == false
                      ? _t(
                          context,
                          'آخرین عملیات موفق نبود؛ اتصال را بررسی کنید.',
                          'The last operation failed. Check the connection.',
                        )
                      : _t(context, 'آخرین همگام‌سازی: ', 'Last sync: ') +
                            stamp(state.lastSyncAt),
                ),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    _t(context, 'همگام‌سازی خودکار', 'Automatic sync'),
                  ),
                  subtitle: Text(
                    _t(
                      context,
                      'هنگام بازکردن یا بازگشت به برنامه',
                      'When opening or returning to the app',
                    ),
                  ),
                  value: state.canAutoSync && state.autoSync,
                  onChanged: state.canAutoSync && !busy
                      ? notifier.setAutoSync
                      : null,
                ),
                FilledButton.tonalIcon(
                  onPressed: !syncReady || busy
                      ? null
                      : () async {
                          final ok = await notifier.syncAllEnabled(
                            confirmDestination: (profile) =>
                                _confirmDestination(context, profile),
                          );
                          if (!context.mounted) return;
                          await _showResult(
                            context,
                            success: ok,
                            successFa: 'عملیات همگام‌سازی انجام شد.',
                            successEn: 'Sync completed.',
                            failureDetails: ref
                                .read(syncSettingsProvider)
                                .lastActionMessage,
                          );
                        },
                  icon: const Icon(Icons.sync),
                  label: Text(_t(context, 'همگام‌سازی الآن', 'Sync now')),
                ),
                if (state.rejectedRows > 0)
                  ListTile(
                    leading: const Icon(Icons.warning_amber_rounded),
                    title: Text(_t(context,
                      '${state.rejectedRows} رکورد دریافتی نامعتبر جدا نگهداری شده است.',
                      '${state.rejectedRows} invalid incoming records retained separately.')),
                  ),
                if (state.quarantinedChanges > 0)
                  ListTile(
                    onTap: () => showSyncQuarantineSheet(context, ref),
                    leading: const Icon(Icons.warning_amber_rounded),
                    title: Text(
                      _t(
                        context,
                        '${state.quarantinedChanges} تغییر بزرگ جدا نگه داشته شده است',
                        '${state.quarantinedChanges} oversized changes retained separately',
                      ),
                    ),
                    subtitle: Text(
                      _t(
                        context,
                        'بقیهٔ اطلاعات همگام می‌شوند. محتوای رکورد بزرگ را کاهش دهید و دوباره ذخیره کنید؛ تاریخچهٔ اصلی حذف نشده است.',
                        'Other records continue syncing. Reduce the oversized record and save it again; the original history is retained.',
                      ),
                    ),
                  ),
                if (state.conflicts > 0)
                  TextButton(
                    onPressed: () => showSyncConflictsSheet(context, ref),
                    child: Text(
                      _t(context, 'بررسی تعارض‌ها', 'Review conflicts'),
                    ),
                  ),
                if (syncReady)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      _t(
                        context,
                        'هر بار یک مقصد فعال است. سرور محتوای اتصال‌های بدون رمزگذاری سرتاسری را می‌خواند.',
                        'One destination is active at a time. Standard connections let the server read record contents.',
                      ),
                    ),
                  ),
                TextButton(
                  onPressed: () => context.push('/sync/modules'),
                  child: Text(
                    _t(
                      context,
                      'انتخاب اطلاعات برای همگام‌سازی',
                      'Choose data to sync',
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          _cloudCard(context, ref, busy),
          const SizedBox(height: 16),
          _SectionCard(
            title: _t(context, 'پشتیبان‌گیری از اطلاعات', 'Back up your data'),
            icon: Icons.backup_outlined,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  _t(
                        context,
                        'آخرین ذخیره در فایل یا فضای ابری: ',
                        'Last file export or upload: ',
                      ) +
                      stamp(state.lastBackupAt),
                ),
                for (final target in destinations)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      target.lastUploadAt == null
                          ? Icons.cloud_outlined
                          : Icons.cloud_done_outlined,
                    ),
                    title: Text(target.name),
                    subtitle: Text(
                      target.lastUploadAt == null
                          ? _t(
                              context,
                              'هنوز بارگذاری موفقی ثبت نشده',
                              'No successful upload recorded',
                            )
                          : stamp(target.lastUploadAt),
                    ),
                    trailing: IconButton(
                      tooltip: _t(context, 'پشتیبان‌گیری اکنون', 'Back up now'),
                      icon: const Icon(Icons.cloud_upload_outlined),
                      onPressed: busy
                          ? null
                          : () async {
                              final ok = await notifier.backupToConnection(
                                target.id,
                              );
                              if (!context.mounted) return;
                              await _showResult(
                                context,
                                success: ok,
                                successFa: 'پشتیبان بارگذاری شد.',
                                successEn: 'Backup uploaded.',
                              );
                            },
                    ),
                  ),
                if (!backupReady)
                  Text(
                    _t(
                      context,
                      'برای پشتیبان‌گیری خودکار، یک مقصد پشتیبان فعال کنید.',
                      'Enable a backup destination for automatic backups.',
                    ),
                  ),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    _t(context, 'پشتیبان‌گیری خودکار', 'Automatic backup'),
                  ),
                  subtitle: Text(
                    _t(
                      context,
                      'هنگام فعالیت برنامه، برای هر مقصد با فاصلهٔ حداقل ۶ ساعت',
                      'While the app is active, at least six hours apart per destination',
                    ),
                  ),
                  value: backupReady && state.autoBackup,
                  onChanged: backupReady && !busy
                      ? notifier.setAutoBackup
                      : null,
                ),
                ButtonRows(children: [
                    FilledButton.icon(
                      onPressed: busy
                          ? null
                          : () => _exportBackup(context, ref),
                      icon: const Icon(Icons.save_alt),
                      label: Text(
                        _t(context, 'ذخیره فایل پشتیبان', 'Save backup file'),
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: busy ? null : () => _history(context, ref),
                      icon: const Icon(Icons.history),
                      label: Text(
                        _t(context, 'تاریخچهٔ محلی', 'Local history'),
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: busy
                          ? null
                          : () => _importBackup(context, ref),
                      icon: const Icon(Icons.restore),
                      label: Text(
                        _t(context, 'پیش‌نمایش بازیابی', 'Preview restore'),
                      ),
                    ),
                    TextButton(
                      onPressed: busy
                          ? null
                          : () => _showRecoveryKey(context, ref),
                      child: Text(
                        _t(
                          context,
                          'نگهداری کلید بازیابی',
                          'Save recovery key',
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: busy
                          ? null
                          : () => _importRecoveryKey(context, ref),
                      child: Text(
                        _t(
                          context,
                          'واردکردن کلید بازیابی',
                          'Import recovery key',
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          ListTile(
            leading: const Icon(Icons.settings_outlined),
            title: Text(
              _t(
                context,
                'اتصال‌ها و تنظیمات پیشرفته',
                'Connections and advanced settings',
              ),
            ),
            subtitle: Text(
              _t(
                context,
                'فضای شخصی، شبکه و جزئیات عملیات',
                'Personal storage, network and operation details',
              ),
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const SyncCenterScreen(advanced: true),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!advanced) return _simple(context, ref);
    final state = ref.watch(syncSettingsProvider);
    final notifier = ref.read(syncSettingsProvider.notifier);
    final locale = Localizations.localeOf(context);
    final busy = state.busyConnectionId != null;

    final backupReady =
        state.strategy == PersonalSyncStrategy.providerBased &&
        state.connections.any(_canBackup);
    return Scaffold(
      appBar: AppBar(
        title: Text(_t(context, 'داده و همگام‌سازی', 'Data & sync')),
        actions: [
          IconButton(
            tooltip: _t(context, 'انتخاب بخش‌ها', 'Select modules'),
            onPressed: () => context.push('/sync/modules'),
            icon: const Icon(Icons.tune),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
        children: [
          _HeroCard(
            title: _t(
              context,
              'اطلاعات شما، در اختیار خودتان',
              'Your data stays under your control',
            ),
            body: _t(
              context,
              'رها لایف Local-first است. بدون اینترنت کار می‌کند و برای پشتیبان یا همگام‌سازی می‌توانید فضای ابری یا سرور شخصی خودتان را انتخاب کنید.',
              'Raha Life is local-first. It works offline and lets you choose your own cloud or personal server for backup and sync.',
            ),
            deviceId: state.deviceId,
          ),
          const SizedBox(height: 14),
          _SectionCard(
            title: _t(context, 'حالت نگهداری داده', 'Data mode'),
            icon: Icons.shield_outlined,
            child: SegmentedButton<PersonalSyncStrategy>(
              segments: [
                ButtonSegment(
                  value: PersonalSyncStrategy.localOnly,
                  icon: const Icon(Icons.phone_android_rounded),
                  label: Text(_t(context, 'فقط دستگاه', 'Device only')),
                ),
                ButtonSegment(
                  value: PersonalSyncStrategy.encryptedBackup,
                  icon: const Icon(Icons.lock_rounded),
                  label: Text(_t(context, 'پشتیبان', 'Backup')),
                ),
                ButtonSegment(
                  value: PersonalSyncStrategy.providerBased,
                  icon: const Icon(Icons.sync_rounded),
                  label: Text(_t(context, 'اتصال‌ها', 'Providers')),
                ),
              ],
              selected: <PersonalSyncStrategy>{state.strategy},
              onSelectionChanged: (values) =>
                  notifier.setStrategy(values.first),
            ),
          ),
          const SizedBox(height: 14),
          _SectionCard(
            title: _t(context, 'پشتیبان رمزگذاری‌شده', 'Encrypted backup'),
            icon: Icons.enhanced_encryption_rounded,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  _t(
                    context,
                    'فایل .rahabackup شامل داده‌های فعلی رها لایف است و قبل از خروج از دستگاه با AES-256-GCM رمزگذاری می‌شود.',
                    'The .rahabackup file contains current Raha Life data and is encrypted with AES-256-GCM before it leaves the device.',
                  ),
                ),
                const SizedBox(height: 14),
                ButtonRows(children: [
                    FilledButton.icon(
                      onPressed: busy
                          ? null
                          : () => _exportBackup(context, ref),
                      icon: const Icon(Icons.save_alt_rounded),
                      label: Text(_t(context, 'ساخت پشتیبان', 'Create backup')),
                    ),
                    OutlinedButton.icon(
                      onPressed: busy ? null : () => _history(context, ref),
                      icon: const Icon(Icons.history),
                      label: Text(
                        _t(context, 'تاریخچهٔ محلی', 'Local history'),
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: busy
                          ? null
                          : () => _importBackup(context, ref),
                      icon: const Icon(Icons.restore_rounded),
                      label: Text(
                        _t(context, 'پیش‌نمایش بازیابی', 'Preview restore'),
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => _showRecoveryKey(context, ref),
                      icon: const Icon(Icons.key_rounded),
                      label: Text(_t(context, 'کلید بازیابی', 'Recovery key')),
                    ),
                    TextButton.icon(
                      onPressed: () => _importRecoveryKey(context, ref),
                      icon: const Icon(Icons.key_off_outlined),
                      label: Text(_t(context, 'ورود کلید', 'Import key')),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          _cloudCard(context, ref, busy),
          const SizedBox(height: 14),
          _SectionCard(
            title: _t(context, 'سرور و فضای شخصی', 'Personal server & storage'),
            icon: Icons.dns_rounded,
            child: Column(
              children: [
                _ProviderAddTile(
                  icon: Icons.cloud_sync_rounded,
                  title: 'WebDAV',
                  subtitle: _t(
                    context,
                    'هاست، NAS و سرویس‌های WebDAV',
                    'Hosting, NAS and WebDAV services',
                  ),
                  onTap: () =>
                      _addConnection(context, ref, SyncProviderKind.webDav),
                ),
                _ProviderAddTile(
                  icon: Icons.cloud_circle_outlined,
                  title: 'Nextcloud / ownCloud',
                  subtitle: _t(
                    context,
                    'فضای شخصی یا سازمانی شما',
                    'Your personal or organization cloud',
                  ),
                  onTap: () =>
                      _addConnection(context, ref, SyncProviderKind.nextcloud),
                ),
                _ProviderAddTile(
                  icon: Icons.storage_rounded,
                  title: 'S3-compatible',
                  subtitle: _t(
                    context,
                    'MinIO، NAS و Object Storage سازگار',
                    'MinIO, NAS and compatible object storage',
                  ),
                  onTap: () =>
                      _addConnection(context, ref, SyncProviderKind.s3),
                ),
                _ProviderAddTile(
                  icon: Icons.terminal_rounded,
                  title: 'SFTP',
                  subtitle: kIsWeb
                      ? _t(
                          context,
                          'در مرورگر غیرفعال؛ در اپ‌های Native فعال است',
                          'Unavailable in browser; available in native apps',
                        )
                      : _t(
                          context,
                          'مناسب پشتیبان روی VPS/NAS',
                          'Backup to VPS/NAS',
                        ),
                  onTap: () =>
                      _addConnection(context, ref, SyncProviderKind.sftp),
                ),
                _ProviderAddTile(
                  icon: Icons.hub_rounded,
                  title: 'Raha Sync Server',
                  subtitle: _t(
                    context,
                    'نسخه قابل نصب روی VPS/NAS/هاست شخصی',
                    'Self-hosted edition for VPS/NAS/personal hosting',
                  ),
                  onTap: () =>
                      _addConnection(context, ref, SyncProviderKind.rahaServer),
                ),
                _ProviderAddTile(
                  icon: Icons.api_rounded,
                  title: 'Custom HTTPS API',
                  subtitle: _t(
                    context,
                    'برای Gateway یا API سازگار شخصی',
                    'For your compatible gateway or API',
                  ),
                  onTap: () =>
                      _addConnection(context, ref, SyncProviderKind.customHttp),
                ),
              ],
            ),
          ),
          if (state.connections.isNotEmpty) ...[
            const SizedBox(height: 14),
            _SectionCard(
              title: _t(context, 'اتصال‌های من', 'My connections'),
              icon: Icons.cable_rounded,
              child: Column(
                children: [
                  for (final connection in state.connections)
                    _ConnectionTile(
                      connection: connection,
                      busy: state.busyConnectionId == connection.id,
                      fa: _fa(context),
                      canSync: _canRecordSync(connection),
                      canBackup: _canBackup(connection),
                      onEnabled: (value) =>
                          notifier.setConnectionEnabled(connection.id, value),
                      onPrimary: () =>
                          notifier.setPrimaryConnection(connection.id),
                      onTest: () async {
                        final result = await notifier.testConnection(
                          connection.id,
                        );
                        if (!context.mounted) return;
                        await _showResult(
                          context,
                          success: result.success,
                          successFa: 'اتصال با موفقیت برقرار شد.',
                          successEn: 'Connection test succeeded.',
                          failureDetails: result.message,
                        );
                      },
                      onSync: () async {
                        final result = await notifier.syncConnection(
                          connection.id,
                          confirmDestination: (profile) =>
                              _confirmDestination(context, profile),
                        );
                        if (!context.mounted) return;
                        final latestState = ref.read(syncSettingsProvider);
                        final uploaded = result?.uploaded ?? 0;
                        final downloaded = result?.downloaded ?? 0;
                        final conflicts =
                            result?.conflicts ?? latestState.conflicts;
                        final countsFa =
                            '${localizeDigits(uploaded, locale)} ارسال، '
                            '${localizeDigits(downloaded, locale)} دریافت، '
                            '${localizeDigits(conflicts, locale)} تعارض';
                        final countsEn =
                            '$uploaded uploaded, $downloaded downloaded, '
                            '$conflicts conflicts';
                        await _showResult(
                          context,
                          success: result != null,
                          successFa: 'همگام‌سازی انجام شد: $countsFa',
                          successEn: 'Sync completed: $countsEn',
                          failureDetails: latestState.lastActionMessage,
                        );
                      },
                      onBackup: () async {
                        final ok = await notifier.backupToConnection(
                          connection.id,
                        );
                        if (!context.mounted) return;
                        await _showResult(
                          context,
                          success: ok,
                          successFa:
                              'پشتیبان رمزگذاری‌شده روی این مقصد ذخیره شد.',
                          successEn:
                              'Encrypted backup uploaded to this target.',
                          failureDetails: ref
                              .read(syncSettingsProvider)
                              .lastActionMessage,
                        );
                      },
                      onRestore: () async {
                        final ok = await notifier.restoreLatestFromConnection(
                          connection.id,
                          choose: (groups) => _choose(context, groups),
                          confirm: (preview) => showRestorePreview(
                            context,
                            preview,
                            source: connection.name,
                          ),
                        );
                        if (!context.mounted ||
                            ref.read(syncSettingsProvider).lastActionMessage ==
                                'restore_cancelled') {
                          return;
                        }
                        await _showResult(
                          context,
                          success: ok,
                          successFa:
                              'آخرین پشتیبان بازیابی شد. برنامه را دوباره باز کنید.',
                          successEn: 'Latest backup restored. Restart the app.',
                          failureDetails: ref
                              .read(syncSettingsProvider)
                              .lastActionMessage,
                        );
                      },
                      onDelete: () => notifier.removeConnection(connection.id),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            _SectionCard(
              title: _t(
                context,
                'همگام‌سازی و پشتیبان خودکار',
                'Automatic sync & backup',
              ),
              icon: Icons.autorenew_rounded,
              child: Column(
                children: [
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      _t(
                        context,
                        'سینک خودکار تغییرات',
                        'Automatic change sync',
                      ),
                    ),
                    subtitle: Text(
                      _t(
                        context,
                        'هنگام بازشدن و بازگشت به برنامه، فقط تغییرات جدید با سرور/API سازگار Push/Pull می‌شوند.',
                        'When the app opens or resumes, only new changes are pushed/pulled through a compatible server/API.',
                      ),
                    ),
                    value: state.canAutoSync && state.autoSync,
                    onChanged: state.canAutoSync && !busy
                        ? notifier.setAutoSync
                        : null,
                  ),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      _t(
                        context,
                        'پشتیبان خودکار دوره‌ای',
                        'Periodic automatic backup',
                      ),
                    ),
                    subtitle: Text(
                      _t(
                        context,
                        'در صورت گذشت حداقل ۶ ساعت، یک پشتیبان رمزگذاری‌شده روی مقصدهای Backup ساخته می‌شود.',
                        'After at least 6 hours, an encrypted recovery backup is created on enabled backup targets.',
                      ),
                    ),
                    value: backupReady && state.autoBackup,
                    onChanged: backupReady && !busy
                        ? notifier.setAutoBackup
                        : null,
                  ),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      _t(
                        context,
                        'فقط Wi-Fi / شبکه ثابت',
                        'Wi-Fi / Ethernet only',
                      ),
                    ),
                    value: state.wifiOnly,
                    onChanged:
                        (backupReady && state.autoBackup) ||
                            (state.canAutoSync && state.autoSync)
                        ? notifier.setWifiOnly
                        : null,
                  ),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: ButtonRows(children: [
                        FilledButton.tonalIcon(
                          onPressed: busy
                              ? null
                              : () async {
                                  final ok = await notifier.syncAllEnabled(
                                    confirmDestination: (profile) =>
                                        _confirmDestination(context, profile),
                                  );
                                  if (!context.mounted) return;
                                  await _showResult(
                                    context,
                                    success: ok,
                                    successFa:
                                        'سینک افزایشی روی اتصال‌های فعال اجرا شد.',
                                    successEn:
                                        'Incremental sync ran on enabled connections.',
                                    failureDetails: ref
                                        .read(syncSettingsProvider)
                                        .lastActionMessage,
                                  );
                                },
                          icon: const Icon(Icons.sync_rounded),
                          label: Text(_t(context, 'سینک اکنون', 'Sync now')),
                        ),
                        FilledButton.tonalIcon(
                          onPressed: busy
                              ? null
                              : () async {
                                  final ok = await notifier.backupAllEnabled();
                                  if (!context.mounted) return;
                                  await _showResult(
                                    context,
                                    success: ok,
                                    successFa:
                                        'پشتیبان روی مقصدهای فعال اجرا شد.',
                                    successEn: 'Backup ran on enabled targets.',
                                    failureDetails: ref
                                        .read(syncSettingsProvider)
                                        .lastActionMessage,
                                  );
                                },
                          icon: const Icon(Icons.backup_rounded),
                          label: Text(
                            _t(context, 'پشتیبان اکنون', 'Back up now'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 14),
          _SectionCard(
            title: _t(
              context,
              'انتقال دستگاه به دستگاه',
              'Device-to-device transfer',
            ),
            icon: Icons.mobile_friendly_rounded,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  _t(
                    context,
                    'برای انتقال بدون سرور، روی دستگاه قدیمی پشتیبان رمزگذاری‌شده بسازید، فایل را با روش دلخواه منتقل کنید و روی دستگاه جدید ابتدا همان کلید بازیابی و سپس فایل را وارد کنید.',
                    'For serverless transfer, create an encrypted backup on the old device, transfer the file by any method, then import the same recovery key and backup on the new device.',
                  ),
                ),
                const SizedBox(height: 12),
                ButtonRows(children: [
                    OutlinedButton.icon(
                      onPressed: busy
                          ? null
                          : () => _exportBackup(context, ref),
                      icon: const Icon(Icons.send_to_mobile_rounded),
                      label: Text(
                        _t(context, 'ساخت فایل انتقال', 'Create transfer file'),
                      ),
                    ),
                    if (_canShareBackupFile)
                      FilledButton.tonalIcon(
                        onPressed: busy
                            ? null
                            : () async {
                                final ok = await notifier
                                    .shareEncryptedBackup();
                                if (!context.mounted) return;
                                await _showResult(
                                  context,
                                  success: ok,
                                  successFa: 'پنجره اشتراک فایل انتقال باز شد.',
                                  successEn:
                                      'The transfer-file share sheet was opened.',
                                  failureDetails: ref
                                      .read(syncSettingsProvider)
                                      .lastActionMessage,
                                );
                              },
                        icon: const Icon(Icons.share_rounded),
                        label: Text(
                          _t(
                            context,
                            'اشتراک فایل انتقال',
                            'Share transfer file',
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          _SectionCard(
            title: _t(context, 'این دستگاه', 'This device'),
            icon: Icons.devices_rounded,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const CircleAvatar(
                    child: Icon(Icons.devices_rounded),
                  ),
                  title: Text(_platformLabel(context)),
                  subtitle: Text(
                    state.deviceId.isEmpty
                        ? '…'
                        : state.deviceId.substring(
                            0,
                            state.deviceId.length > 8
                                ? 8
                                : state.deviceId.length,
                          ),
                  ),
                  trailing: const Icon(
                    Icons.check_circle_rounded,
                    color: Color(0xFF22C55E),
                  ),
                ),
                if (state.lastSyncAt != null)
                  Text(
                    '${_t(context, 'آخرین سینک', 'Last sync')}: '
                    '${compactDualDate(state.lastSyncAt!.toLocal(), locale)} • '
                    '${localizedTime(state.lastSyncAt!.toLocal(), locale)}',
                  ),
                if (state.lastBackupAt != null)
                  Text(
                    '${_t(context, 'آخرین پشتیبان', 'Last backup')}: '
                    '${compactDualDate(state.lastBackupAt!.toLocal(), locale)} • '
                    '${localizedTime(state.lastBackupAt!.toLocal(), locale)}',
                  ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    Chip(
                      avatar: const Icon(Icons.outbox_rounded, size: 18),
                      label: Text(
                        '${_t(context, 'تغییرات در صف', 'Pending changes')}: '
                        '${localizeDigits(state.pendingChanges, locale)}',
                      ),
                    ),
                    ActionChip(
                      avatar: const Icon(Icons.merge_type_rounded, size: 18),
                      label: Text(
                        '${_t(context, 'تعارض‌ها', 'Conflicts')}: '
                        '${localizeDigits(state.conflicts, locale)}',
                      ),
                      onPressed: state.conflicts > 0
                          ? () => showSyncConflictsSheet(context, ref)
                          : null,
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: const [
                    Chip(label: Text('Android')),
                    Chip(label: Text('iPhone / iOS')),
                    Chip(label: Text('Windows')),
                    Chip(label: Text('macOS')),
                    Chip(label: Text('Linux')),
                    Chip(label: Text('Web')),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          _ArchitectureNote(fa: _fa(context)),
        ],
      ),
    );
  }

  String _platformLabel(BuildContext context) {
    if (kIsWeb) return _t(context, 'نسخه وب', 'Web app');
    return switch (defaultTargetPlatform) {
      TargetPlatform.android => 'Android',
      TargetPlatform.iOS => 'iPhone / iOS',
      TargetPlatform.windows => 'Windows',
      TargetPlatform.macOS => 'macOS',
      TargetPlatform.linux => 'Linux',
      TargetPlatform.fuchsia => 'Fuchsia',
    };
  }
}

class _HeroCard extends StatelessWidget {
  const _HeroCard({
    required this.title,
    required this.body,
    required this.deviceId,
  });

  final String title;
  final String body;
  final String deviceId;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(
      gradient: LinearGradient(
        begin: AlignmentDirectional.topStart,
        end: AlignmentDirectional.bottomEnd,
        colors: [
          Theme.of(context).colorScheme.primaryContainer,
          Theme.of(context).colorScheme.surfaceContainerHighest,
        ],
      ),
      borderRadius: BorderRadius.circular(28),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 58,
          height: 58,
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.primary,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Icon(
            Icons.shield_outlined,
            color: Theme.of(context).colorScheme.onPrimary,
            size: 30,
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 6),
              Text(body),
              if (deviceId.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(
                  '${Localizations.localeOf(context).languageCode == 'fa' ? 'دستگاه' : 'Device'} ${deviceId.substring(0, deviceId.length > 8 ? 8 : deviceId.length)}',
                  style: Theme.of(context).textTheme.labelSmall,
                ),
              ],
            ],
          ),
        ),
      ],
    ),
  );
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({
    required this.title,
    required this.icon,
    required this.child,
  });

  final String title;
  final IconData icon;
  final Widget child;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(icon, color: Theme.of(context).colorScheme.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          child,
        ],
      ),
    ),
  );
}

class _ProviderAddTile extends StatelessWidget {
  const _ProviderAddTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: EdgeInsets.zero,
    leading: CircleAvatar(child: Icon(icon)),
    title: Text(title),
    subtitle: Text(subtitle),
    trailing: const Icon(Icons.add_circle_outline_rounded),
    onTap: onTap,
  );
}

class _ConnectionTile extends StatelessWidget {
  const _ConnectionTile({
    required this.connection,
    required this.busy,
    required this.fa,
    required this.canSync,
    required this.canBackup,
    required this.onEnabled,
    required this.onPrimary,
    required this.onTest,
    required this.onSync,
    required this.onBackup,
    required this.onRestore,
    required this.onDelete,
  });

  final SyncConnectionProfile connection;
  final bool busy;
  final bool fa;
  final bool canSync;
  final bool canBackup;
  final ValueChanged<bool> onEnabled;
  final VoidCallback onPrimary;
  final VoidCallback onTest;
  final VoidCallback onSync;
  final VoidCallback onBackup;
  final VoidCallback onRestore;
  final VoidCallback onDelete;

  String t(String faText, String enText) => fa ? faText : enText;

  @override
  Widget build(BuildContext context) {
    final statusColor = connection.lastError == null
        ? Theme.of(context).colorScheme.primary
        : Theme.of(context).colorScheme.error;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: connection.isPrimary
              ? Theme.of(context).colorScheme.primary.withValues(alpha: 0.4)
              : Theme.of(context).colorScheme.outlineVariant,
        ),
      ),
      child: Column(
        children: [
          Row(
            children: [
              CircleAvatar(child: Icon(_providerIcon(connection.kind))),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            connection.name,
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                        ),
                        if (connection.isPrimary) ...[
                          const SizedBox(width: 6),
                          Icon(
                            Icons.star_rounded,
                            size: 18,
                            color: statusColor,
                          ),
                        ],
                      ],
                    ),
                    Text(
                      '${_providerLabel(connection.kind)} • ${_purposeLabel(connection.purpose)}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              Switch.adaptive(value: connection.enabled, onChanged: onEnabled),
            ],
          ),
          if (busy) const LinearProgressIndicator(),
          const SizedBox(height: 8),
          ButtonRows(children: [
              TextButton.icon(
                onPressed: busy ? null : onTest,
                icon: const Icon(Icons.wifi_tethering_rounded),
                label: Text(t('آزمایش', 'Test')),
              ),
              if (canSync)
                FilledButton.icon(
                  onPressed: busy ? null : onSync,
                  icon: const Icon(Icons.sync_rounded),
                  label: Text(t('سینک', 'Sync')),
                ),
              if (canBackup)
                FilledButton.tonalIcon(
                  onPressed: busy ? null : onBackup,
                  icon: const Icon(Icons.cloud_upload_outlined),
                  label: Text(t('پشتیبان', 'Backup')),
                ),
              if (canBackup)
                TextButton.icon(
                  onPressed: busy ? null : onRestore,
                  icon: const Icon(Icons.cloud_download_outlined),
                  label: Text(t('پیش‌نمایش بازیابی', 'Preview restore')),
                ),
              if (!connection.isPrimary)
                TextButton.icon(
                  onPressed: onPrimary,
                  icon: const Icon(Icons.star_outline_rounded),
                  label: Text(t('اصلی', 'Primary')),
                ),
              TextButton.icon(
                onPressed: busy ? null : onDelete,
                icon: const Icon(Icons.delete_outline_rounded),
                label: Text(t('حذف', 'Remove')),
              ),
            ],
          ),
        ],
      ),
    );
  }

  String _providerLabel(SyncProviderKind kind) => switch (kind) {
    SyncProviderKind.androidFolder => t('پوشهٔ اندروید', 'Android folder'),
    SyncProviderKind.dropbox => 'Dropbox',
    SyncProviderKind.iCloud => 'iCloud',
    SyncProviderKind.googleDrive => 'Google Drive',
    SyncProviderKind.oneDrive => 'OneDrive',
    SyncProviderKind.webDav => 'WebDAV',
    SyncProviderKind.nextcloud => 'Nextcloud',
    SyncProviderKind.s3 => 'S3',
    SyncProviderKind.sftp => 'SFTP',
    SyncProviderKind.rahaServer => 'Raha Sync Server',
    SyncProviderKind.customHttp => 'HTTPS API',
    _ => kind.name,
  };

  String _purposeLabel(SyncTargetPurpose purpose) => switch (purpose) {
    SyncTargetPurpose.sync => t('سینک', 'Sync'),
    SyncTargetPurpose.backup => t('پشتیبان', 'Backup'),
    SyncTargetPurpose.both => t('سینک و پشتیبان', 'Sync & backup'),
  };

  IconData _providerIcon(SyncProviderKind kind) => switch (kind) {
    SyncProviderKind.webDav ||
    SyncProviderKind.nextcloud => Icons.cloud_sync_rounded,
    SyncProviderKind.androidFolder => Icons.folder_outlined,
    SyncProviderKind.s3 => Icons.storage_rounded,
    SyncProviderKind.sftp => Icons.terminal_rounded,
    SyncProviderKind.rahaServer => Icons.hub_rounded,
    SyncProviderKind.customHttp => Icons.api_rounded,
    _ => Icons.cloud_rounded,
  };
}

class _ArchitectureNote extends StatelessWidget {
  const _ArchitectureNote({required this.fa});

  final bool fa;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(18),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.info_outline_rounded),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              fa
                  ? 'نکته: داده‌های اصلی اکنون در Drift ثبت می‌شوند و یک اتصال Live Sync فعال در هر لحظه فقط تغییرات جدید را با Cursor، Change ID، Tombstone و Conflict منتقل می‌کند. مقصدهای پشتیبان می‌توانند متعدد باشند. اگر سرور Live Sync را عوض کنید، تاریخچه تغییرات پایدار برای مقصد جدید بازپخش می‌شود؛ دیتابیس کامل جایگزین نمی‌شود. WebDAV، S3 و SFTP برای پشتیبان رمزگذاری‌شده هستند و اتصال مستقیم MySQL/PostgreSQL از کلاینت عمداً پشتیبانی نمی‌شود.'
                  : 'Note: primary data now lives in Drift. One live record-sync connection is active at a time and transfers only new changes using cursors, change IDs, tombstones and conflict tracking, while backup targets can be multiple. If you switch the live sync server, durable change history is replayed to the new target instead of replacing a whole database. WebDAV, S3 and SFTP are encrypted-backup targets, and direct client connections to MySQL/PostgreSQL are intentionally unsupported.',
            ),
          ),
        ],
      ),
    ),
  );
}
