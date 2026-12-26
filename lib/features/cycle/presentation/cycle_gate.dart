import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../../../core/security/device_gate.dart';

/// Separate opt-in authentication for the cycle route. Never store a passcode.
class CycleGate extends StatefulWidget {
  const CycleGate({super.key, required this.child});
  final Widget child;
  static const storage = FlutterSecureStorage();
  static const lockKey = 'cycle.device.lock';
  static final enabled = ValueNotifier(false);
  static Future<void> configure(BuildContext context) async {
    final fa = Localizations.localeOf(context).languageCode == 'fa';
    final on = !enabled.value;
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(
          on
              ? (fa ? 'فعال کردن قفل چرخه؟' : 'Lock cycle screen?')
              : (fa ? 'غیرفعال کردن قفل چرخه؟' : 'Remove cycle lock?'),
        ),
        content: Text(
          fa
              ? 'برای ورود دوباره، تأیید هویت دستگاه لازم است. این قفل مخصوص این صفحه است. رمزگذاری داده‌ها در تنظیمات برنامه جداگانه فعال می‌شود.'
              : 'This screen uses device authentication. Database encryption is configured separately.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(fa ? 'لغو' : 'Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(fa ? 'ادامه' : 'Continue'),
          ),
        ],
      ),
    );
    if (yes != true) return;
    if (!await DeviceGate.authenticate()) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              fa ? 'احراز هویت انجام نشد' : 'Authentication failed',
            ),
          ),
        );
      }
      return;
    }
    try {
      await storage.write(key: lockKey, value: on ? 'on' : 'off');
      enabled.value = on;
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              fa ? 'ذخیرهٔ قفل انجام نشد' : 'Lock setting unavailable',
            ),
          ),
        );
      }
    }
  }

  @override
  State<CycleGate> createState() => _Gate();
}

class _Gate extends State<CycleGate> with WidgetsBindingObserver {
  bool open = !DeviceGate.supported,
      loading = DeviceGate.supported,
      error = false;
  @override
  void initState() {
    super.initState();
    if (DeviceGate.supported) {
      WidgetsBinding.instance.addObserver(this);
      CycleGate.enabled.addListener(change);
      check();
    }
  }

  Future<void> check() async {
    try {
      final on = await CycleGate.storage.read(key: CycleGate.lockKey) == 'on';
      if (!mounted) return;
      CycleGate.enabled.value = on;
      await DeviceGate.protectKey(on);
      if (mounted) {
        setState(() {
          loading = false;
          error = false;
          open = !on;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          loading = false;
          open = false;
          error = true;
        });
      }
    }
  }

  void change() {
    DeviceGate.protectKey(CycleGate.enabled.value);
    if (mounted) setState(() => open = !CycleGate.enabled.value);
  }

  @override
  void dispose() {
    if (DeviceGate.supported) {
      WidgetsBinding.instance.removeObserver(this);
      CycleGate.enabled.removeListener(change);
      DeviceGate.protectKey(false);
    }
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused && CycleGate.enabled.value && open) {
      final route = ModalRoute.of(context);
      if (route != null &&
          route.isActive &&
          ModalRoute.of(context)?.isCurrent == false) {
        Navigator.of(context).popUntil((r) => r == route);
      }
      setState(() => open = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (open) return widget.child;
    final fa = Localizations.localeOf(context).languageCode == 'fa';
    return Scaffold(
      appBar: AppBar(),
      body: Center(
        child: loading
            ? const SizedBox.shrink()
            : FilledButton.icon(
                onPressed: () async {
                  if (error) {
                    await check();
                    return;
                  }
                  if (await DeviceGate.authenticate() && mounted) {
                    setState(() => open = true);
                  }
                },
                icon: const Icon(Icons.lock_open),
                label: Text(
                  error
                      ? (fa ? 'تلاش دوباره' : 'Retry')
                      : (fa ? 'باز کردن چرخه' : 'Unlock cycle'),
                ),
              ),
      ),
    );
  }
}
