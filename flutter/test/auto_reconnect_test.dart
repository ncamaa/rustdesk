import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/generated_bridge.dart';
import 'package:flutter_hbb/models/model.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_hbb/models/state_model.dart';
import 'package:flutter_test/flutter_test.dart';

class _Binding extends Fake implements RustdeskImpl {
  int reconnects = 0;

  @override
  String translate(
          {required String name, required String locale, dynamic hint}) =>
      name;

  @override
  String mainGetLocalOption({required String key, dynamic hint}) => '';

  @override
  String getLocalFlutterOption({required String k, dynamic hint}) => '';

  @override
  bool isDisableAb({dynamic hint}) => false;

  @override
  bool isDisableAccount({dynamic hint}) => false;

  @override
  bool isDisableGroupPanel({dynamic hint}) => false;

  @override
  Future<void> sessionReconnect(
      {required SessionID sessionId,
      required bool forceRelay,
      dynamic hint}) async {
    reconnects++;
  }
}

const unreachable = 'Failed to connect to 10.0.0.1:21116';

void main() {
  final binding = _Binding();

  setUpAll(() async {
    isTest = true;
    platformFFI.setBindingForTesting(binding);
    await initGlobalFFI();
  });

  setUp(() {
    binding.reconnects = 0;
    gFFI.ffiModel.clear();
  });

  Future<void> pumpApp(WidgetTester tester) => tester.pumpWidget(MaterialApp(
        navigatorKey: globalKey,
        home: const Scaffold(),
      ));

  Future<void> fail(WidgetTester tester, String text,
      {bool hasRetry = false}) async {
    gFFI.ffiModel.handleMsgBox({
      'type': 'error',
      'title': 'Connection Error',
      'text': text,
      'link': '',
      'hasRetry': hasRetry ? 'true' : '',
    }, gFFI.sessionId, '');
    await tester.pump();
  }

  Future<void> dismiss(WidgetTester tester) async {
    gFFI.dialogManager.dismissAll();
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('a dropped session reconnects without an error for two hours',
      (tester) async {
    await pumpApp(tester);
    gFFI.ffiModel.pi.isSet.value = true;
    var tries = 0;
    for (final delay in [1, 1, 2, 3, 5, 8, 13, 21, 34, 55, 89, 89]) {
      await fail(tester, unreachable);
      expect(find.text('Connection Error'), findsNothing);
      expect(find.text('Cancel'), findsOneWidget);
      expect(find.text('Reconnect'), findsOneWidget);
      await tester.pump(Duration(milliseconds: delay * 1000 - 100));
      expect(binding.reconnects, tries);
      await tester.pump(const Duration(milliseconds: 200));
      expect(binding.reconnects, ++tries);
    }

    await tester.pump(kReconnectWindow);
    await fail(tester, unreachable);
    await tester.pump(const Duration(minutes: 5));
    expect(binding.reconnects, tries);
    expect(find.text('Connection Error'), findsOneWidget);
    expect(find.text('OK'), findsOneWidget);
    await tester.tap(find.text('Reconnect'));
    expect(binding.reconnects, tries + 1);
    await dismiss(tester);
  });

  testWidgets('a dropped session reconnects at once when the user is back',
      (tester) async {
    await pumpApp(tester);
    gFFI.ffiModel.pi.isSet.value = true;
    stateGlobal.isFocused.value = false;
    await fail(tester, 'Timeout', hasRetry: true);
    stateGlobal.isFocused.value = true;
    await tester.pump();
    expect(binding.reconnects, 1);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await fail(tester, 'Timeout', hasRetry: true);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(binding.reconnects, 2);
    gFFI.ffiModel.clear();
    await dismiss(tester);
  });

  testWidgets('a first connect that fails only offers a manual reconnect',
      (tester) async {
    await pumpApp(tester);
    await fail(tester, unreachable);
    await tester.pump(const Duration(minutes: 5));
    expect(binding.reconnects, 0);
    expect(find.text('Connection Error'), findsOneWidget);
    expect(find.text('OK'), findsOneWidget);
    expect(find.text('Reconnect'), findsOneWidget);
    await dismiss(tester);
  });

  testWidgets('a refusal does not offer a reconnect', (tester) async {
    await pumpApp(tester);
    gFFI.ffiModel.pi.isSet.value = true;
    for (final text in [
      'ID does not exist',
      'Key mismatch',
      'Connection not allowed',
      'Closed manually by the peer',
      'Failed to connect via relay server: Key mismatch',
    ]) {
      await fail(tester, text);
      expect(find.text('OK'), findsOneWidget, reason: text);
      expect(find.textContaining('Reconnect'), findsNothing, reason: text);
      await dismiss(tester);
    }
    expect(binding.reconnects, 0);
  });
}
