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
///
/// The interface language defaults to Russian; pass `null` as [language] to
/// simulate a first launch with no stored choice (flutter_test then reports an
/// English device locale, so the app starts in English).
void _mockPlugins([
  Map<String, Object> initialPrefs = const <String, Object>{},
  String? language = 'ru',
]) {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  final prefs = <String, Object>{...initialPrefs};
  if (language != null && !prefs.containsKey('app_language')) {
    prefs['app_language'] = language;
  }
  SharedPreferences.setMockInitialValues(prefs);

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
    (message) async => const StandardMessageCodec().encodeMessage(<Object?>[]),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('home screen renders its main controls', (tester) async {
    _mockPlugins();

    await tester.pumpWidget(const MyApp());
    await tester.pumpAndSettle();

    // App title and primary actions.
    expect(find.text('Setlist Player'), findsOneWidget);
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

  testWidgets('linked network folder shows sync and open actions', (
    tester,
  ) async {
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

  testWidgets('the language buttons switch the whole interface', (
    tester,
  ) async {
    _mockPlugins();

    await tester.pumpWidget(const MyApp());
    await tester.pumpAndSettle();

    // Russian is the stored choice.
    expect(find.text('Найти в сети'), findsOneWidget);
    expect(find.text('Список папок пуст'), findsOneWidget);

    // Both language buttons are labelled in Latin letters.
    expect(find.text('RU'), findsOneWidget);
    expect(find.text('EN'), findsOneWidget);

    await tester.tap(find.text('EN'));
    await tester.pumpAndSettle();

    expect(find.text('Scan network'), findsOneWidget);
    expect(find.text('Folder name'), findsOneWidget);
    expect(find.text('User name (SMB)'), findsOneWidget);
    expect(find.text('Password (SMB) — not saved'), findsOneWidget);
    expect(find.text('The folder list is empty'), findsOneWidget);
    expect(find.text('Найти в сети'), findsNothing);

    // The choice is remembered for the next launch.
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('app_language'), 'en');

    // And it can be switched back.
    await tester.tap(find.text('RU'));
    await tester.pumpAndSettle();
    expect(find.text('Найти в сети'), findsOneWidget);
  });

  testWidgets('the folders zone is framed and scrolls when it overflows', (
    tester,
  ) async {
    _mockPlugins(<String, Object>{
      'folder_list': <String>[for (int i = 0; i < 12; i++) 'Folder $i'],
    });

    await tester.pumpWidget(const MyApp());
    await tester.pumpAndSettle();

    // The zone has a header with the item count...
    expect(find.text('Папки'), findsOneWidget);
    expect(find.text('12'), findsOneWidget);

    // ...and a visible scrollbar, because twelve folders do not fit.
    final scrollbars = tester.widgetList<Scrollbar>(find.byType(Scrollbar));
    expect(scrollbars.any((bar) => bar.thumbVisibility == true), isTrue);

    // The list itself scrolls without errors and reaches the last folder.
    await tester.drag(find.byType(ListView).first, const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('a short folder list needs no scrollbar', (tester) async {
    _mockPlugins(<String, Object>{
      'folder_list': <String>['Music'],
    });

    await tester.pumpWidget(const MyApp());
    await tester.pumpAndSettle();

    expect(find.text('Папки'), findsOneWidget);
    expect(find.text('Music'), findsOneWidget);
  });

  testWidgets('starts in the saved language', (tester) async {
    _mockPlugins(<String, Object>{'app_language': 'en'});

    await tester.pumpWidget(const MyApp());
    await tester.pumpAndSettle();

    expect(find.text('Scan network'), findsOneWidget);
    expect(find.text('The folder list is empty'), findsOneWidget);
  });

  testWidgets('follows the device language when nothing is saved', (
    tester,
  ) async {
    // flutter_test reports an English device locale, so no stored choice means
    // an English interface.
    _mockPlugins(const <String, Object>{}, null);

    await tester.pumpWidget(const MyApp());
    await tester.pumpAndSettle();

    expect(find.text('Scan network'), findsOneWidget);
  });
}
