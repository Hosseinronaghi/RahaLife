import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:raha_life/core/security/device_gate.dart';

void main() {
  testWidgets('locked content stays offstage after cancellation and relocks on pause', (tester) async {
    DeviceGate.enabled.value = true;
    const channel = MethodChannel('com.raha.life/privacy');
    var accepted = false;
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) async => accepted);
    addTearDown(() {
      DeviceGate.enabled.value = false;
      messenger.setMockMethodCallHandler(channel, null);
    });
    await tester.pumpWidget(const MaterialApp(home: DeviceGate(child: Text('private'))));
    expect(find.text('private'), findsNothing);
    await tester.tap(find.text('Unlock Raha Life'));
    await tester.pumpAndSettle();
    expect(find.text('private'), findsNothing);
    accepted = true;
    await tester.tap(find.text('Unlock Raha Life'));
    await tester.pumpAndSettle();
    expect(find.text('private'), findsOneWidget);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('private'), findsNothing);
  });
}
