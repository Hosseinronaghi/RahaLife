import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../core/database/vault_settings.dart';

class VaultTile extends StatefulWidget {
  const VaultTile({super.key, required this.fa});
  final bool fa;
  @override
  State<VaultTile> createState() => _VaultTileState();
}

class _VaultTileState extends State<VaultTile> {
  final _prefs = SharedPreferences.getInstance();
  bool _busy = false;

  Future<void> _change(bool cancel) async {
    final fa = widget.fa;
    if (_busy) return;
    setState(() => _busy = true);
    try {
      if (!cancel) {
        final ok = await showDialog<bool>(
          context: context,
          builder: (dialog) => AlertDialog(
            title: Text(fa ? 'رمزگذاری پایگاه داده' : 'Encrypt local database'),
            content: SingleChildScrollView(child: Text(fa
                ? 'قبل از ادامه، یک پشتیبان خارج از دستگاه بگیرید، پیش‌نمایش آن را بررسی کنید و کلید بازیابی را جدا نگه دارید.\n\nدر اجرای بعدی، کپی رمزگذاری‌شده پس از بررسی جای فایل فعلی را می‌گیرد. برنامه را روی دستگاه‌های دیگر با این فایل باز نکنید. با از دست رفتن کلید دستگاه، به پشتیبان نیاز دارید. بازگشت به نسخهٔ قدیمی ممکن نیست. این کار پشتیبان‌های قبلی و تنظیمات خارج از پایگاه را رمزگذاری نمی‌کند.'
                : 'Verify an external backup and keep its recovery key separately. On the next full restart, a verified encrypted copy replaces this database. Losing the device key requires restoring a backup. Older versions cannot open it. Existing backups and external preferences are unaffected.')),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialog), child: Text(fa ? 'انصراف' : 'Cancel')),
              TextButton(onPressed: () => Navigator.pop(dialog, false), child: Text(fa ? 'پشتیبان‌گیری' : 'Back up')),
              FilledButton(onPressed: () => Navigator.pop(dialog, true),
                child: Text(fa ? 'پشتیبان دارم، فعال شود' : 'I have a backup. Enable')),
            ],
          ),
        );
        if (!mounted) return;
        if (ok == false) context.push('/backup');
        if (ok != true) return;
      }
      await requestEncryption(enabled: !cancel);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(fa ? 'ذخیرهٔ درخواست ممکن نشد' : 'Could not save request')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (kIsWeb) return const SizedBox.shrink();
    final fa = widget.fa;
    return FutureBuilder<SharedPreferences>(
      future: _prefs,
      builder: (context, state) {
        final prefs = state.data;
        if (prefs == null) return const SizedBox.shrink();
        final active = prefs.getBool(encryptionActive) == true;
        final pending = prefs.getBool(encryptionRequest) == true;
        return ListTile(
          leading: Icon(active ? Icons.lock_outline : Icons.lock_open),
          title: Text(fa ? 'رمزگذاری پایگاه داده' : 'Local database encryption'),
          subtitle: Text(active ? (fa ? 'فعال' : 'Enabled')
              : pending ? (fa ? 'در اجرای بعدی فعال می‌شود. برای لغو لمس کنید.' : 'Scheduled for restart. Tap to cancel.')
              : (fa ? 'غیرفعال' : 'Off')),
          onTap: active || _busy ? null : () => _change(pending),
        );
      },
    );
  }
}
