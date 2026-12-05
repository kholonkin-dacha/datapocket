// Widget tests for the DataPocket home screen.
//
// The home screen talks to a few platform plugins (wakelock, network info)
// and to shared_preferences; their channels are stubbed here so the widget
// can be built without a real device.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:datapocket/main.dart';

/// Stubs the platform channels used while building the home page.
void _mockPlugins([
  Map<String, Object> initialPrefs = const <String, Object>{},
]) {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  SharedPreferences.setMockInitialValues(initialPrefs);

  // receive_sharing_intent: no incoming share during tests.
  ReceiveSharingIntent.setMockValues(
    initialMedia: <SharedMediaFile>[],
    mediaStream: const Stream<List<SharedMediaFile>>.empty(),
  );

  // network_info_plus: report a fixed Wi-Fi IP.
  messenger.setMockMethodCallHandler(
    const MethodChannel('dev.fluttercommunity.plus/network_info'),
    (call) async {
      if (call.method == 'wifiIPAddress') return '192.168.1.10';
      return null;
    },
  );

  // wakelock_plus (Pigeon BasicMessageChannel): acknowledge `toggle`.
  messenger.setMockMessageHandler(
    'dev.flutter.pigeon.wakelock_plus_platform_interface.WakelockPlusApi.toggle',
    (message) async =>
        const StandardMessageCodec().encodeMessage(<Object?>[]),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('home screen renders its main controls', (tester) async {
    _mockPlugins();

    await tester.pumpWidget(const MyApp());
    await tester.pumpAndSettle();

    // App title and primary actions.
    expect(find.text('DataPocket'), findsOneWidget);
    expect(find.text('Найти в сети'), findsOneWidget);

    // Inputs and empty folder state.
    expect(find.text('Имя папки'), findsOneWidget);
    expect(find.text('Имя пользователя (SMB)'), findsOneWidget);
    expect(find.text('Пароль (SMB) — не сохраняется'), findsOneWidget);
    expect(find.text('Список папок пуст'), findsOneWidget);
  });

  testWidgets('shows the Wi-Fi IP resolved from the platform', (tester) async {
    _mockPlugins();

    await tester.pumpWidget(const MyApp());
    await tester.pumpAndSettle();

    expect(find.text('192.168.1.10'), findsOneWidget);
  });

  testWidgets('restores the user name but never the password', (tester) async {
    _mockPlugins(<String, Object>{
      'smb_user': 'alice',
      'smb_pass': 'old-secret',
    });

    await tester.pumpWidget(const MyApp());
    await tester.pumpAndSettle();

    // The saved user name is restored.
    expect(find.text('alice'), findsOneWidget);

    // The legacy plain-text password is neither shown nor kept on disk.
    expect(find.text('old-secret'), findsNothing);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('smb_pass'), isNull);
  });

  testWidgets('linked network folder shows sync and open actions',
      (tester) async {
    _mockPlugins(<String, Object>{
      'folder_list': <String>['\\\\192.168.1.10\\Docs', 'Photos'],
    });

    await tester.pumpWidget(const MyApp());
    await tester.pumpAndSettle();

    // The linked share exposes sync + open actions; the plain folder exposes
    // only an open action.
    expect(find.byIcon(Icons.sync), findsOneWidget);
    expect(find.byIcon(Icons.folder_open), findsNWidgets(2));
  });
}
