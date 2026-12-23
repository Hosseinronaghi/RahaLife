import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class DeviceGate extends StatefulWidget {
  const DeviceGate({super.key, required this.child});
  final Widget child;
  static bool get supported => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  static const _channel = MethodChannel('com.raha.life/privacy');
  static const _storage = FlutterSecureStorage();
  static const _key = 'privacy.lock.v1';
  static final enabled = ValueNotifier(false);
  static bool _pending = false;
  static final _lockSignal = ValueNotifier<int>(0);
  static void lockNow() {
    if (enabled.value) _lockSignal.value++;
  }

  static Future<void> initialize() async {
    if (!supported) return;
    enabled.value = await _storage.read(key: _key) == 'on';
    await _channel.invokeMethod<void>('secure', enabled.value);
  }

  static Future<bool> authenticate() async {
    if (!supported || _pending) return false;
    _pending = true;
    try {
      return await _channel.invokeMethod<bool>('authenticate') == true;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    } finally {
      _pending = false;
    }
  }

  static Future<bool> change(bool value) async {
    if (!await authenticate()) return false;
    await _storage.write(key: _key, value: value ? 'on' : 'off');
    enabled.value = value;
    await _channel.invokeMethod<void>('secure', value);
    return true;
  }

  static Future<void> protectKey(bool visible) async {
    if (supported) await _channel.invokeMethod<void>('secure', visible || enabled.value);
  }

  @override
  State<DeviceGate> createState() => _DeviceGateState();
}

class _DeviceGateState extends State<DeviceGate> with WidgetsBindingObserver {
  bool locked = DeviceGate.enabled.value;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    DeviceGate._lockSignal.addListener(_lock);
  }

  @override
  void dispose() {
    DeviceGate._lockSignal.removeListener(_lock);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _lock() {
    if (locked || !mounted) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => locked = true);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (DeviceGate.enabled.value && !locked && state == AppLifecycleState.paused) {
      _lock();
    }
  }

  @override
  Widget build(BuildContext context) {
    final fa = Localizations.localeOf(context).languageCode == 'fa';
    return Stack(fit: StackFit.expand, children: [
      ExcludeFocus(excluding: locked,
        child: Offstage(offstage: locked, child: widget.child)),
      if (locked)
        Material(child: SafeArea(child: Center(child: FilledButton.icon(
          icon: const Icon(Icons.lock_open_rounded),
          label: Text(fa ? 'باز کردن رها لایف' : 'Unlock Raha Life'),
          onPressed: () async {
            if (await DeviceGate.authenticate() && mounted) {
              setState(() => locked = false);
            }
          },
        )))),
    ]);
  }
}
