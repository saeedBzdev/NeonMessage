// Phone-size screenshots rendered by the Flutter test engine (no emulator),
// with fictional data only. Skipped unless SHOTS_OUT is set:
//
//   SHOTS_OUT=out flutter test test/screenshot_test.dart
//
// shot1.png = Settings › About, shot2.png = conversation list with a swipe
// action revealed and a Draft row. 1080×2400 (360×800 dp at 3x).
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neon_message/main.dart';
import 'package:neon_message/swipe_actions.dart';

final _out = Platform.environment['SHOTS_OUT'];
final _lang = Platform.environment['SHOTS_LANG'] ?? 'en';

Future<void> _loadFonts() async {
  Future<ByteData> file(String p) async =>
      ByteData.sublistView(await File(p).readAsBytes());
  final vazir = FontLoader('Vazirmatn')
    ..addFont(file('assets/fonts/Vazirmatn-Regular.ttf'))
    ..addFont(file('assets/fonts/Vazirmatn-Bold.ttf'))
    ..addFont(file('assets/fonts/Vazirmatn-ExtraBold.ttf'));
  await vazir.load();
  final root = Platform.environment['FLUTTER_ROOT'] ?? '/opt/flutter';
  final icons = FontLoader('MaterialIcons')
    ..addFont(file(
        '$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf'));
  await icons.load();
}

Map<String, Object?> _thread(
        int id, String name, String address, String body, Duration ago,
        {int unread = 0, bool mine = false}) =>
    {
      'threadId': id,
      'address': address,
      'name': name,
      'body': body,
      'date': DateTime.now().subtract(ago).millisecondsSinceEpoch,
      'mine': mine,
      'unread': unread,
    };

final _threads = [
  _thread(11, 'Alex Morgan', '+12025550143',
      'Sounds great! See you at 7 at the café', const Duration(minutes: 12),
      unread: 1),
  _thread(12, 'Jamie Lee', '+12025550178', 'Photos from the trip are uploaded',
      const Duration(minutes: 40)),
  _thread(13, 'Sam Rivera', '+12025550191',
      'Can you call me when you are free?', const Duration(hours: 2)),
  _thread(14, '', 'BANK', 'Your code is 482913. Do not share it with anyone.',
      const Duration(hours: 3),
      unread: 1),
  _thread(15, '', 'Pharmacy', 'Your order #2041 is ready for pickup.',
      const Duration(days: 1, hours: 2)),
  _thread(16, 'Taylor Brooks', '+12025550110', 'Happy birthday!!',
      const Duration(days: 3)),
  _thread(17, 'Chris Park', '+12025550122', 'Thanks, got it.',
      const Duration(days: 4)),
];

void _mockChannels() {
  final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  m.setMockMethodCallHandler(const MethodChannel('neon_message/settings'),
      (call) async {
    switch (call.method) {
      case 'getAll':
        return <String, Object?>{
          'language': _lang,
          'themeMode': 'light',
          // Fictional draft for Sam Rivera (+1 202 555 0191).
          'drafts':
              '{"025550191":{"t":"I\'ll bring the charger and the snacks","at":1}}',
        };
      case 'hasPin':
        return false;
      case 'getAppIcon':
        return 'blue';
      default:
        return true;
    }
  });
  m.setMockMethodCallHandler(const MethodChannel('neon_message/sms'),
      (call) async {
    switch (call.method) {
      case 'getThreads':
        return _threads;
      case 'getContacts':
      case 'getMessages':
      case 'getScheduled':
      case 'getSims':
        return <Object?>[];
      case 'isDefaultSmsApp':
        return true;
      case 'appInfo':
        return <String, Object?>{'versionName': '1.3.5', 'versionCode': 10};
      case 'takeOpenThread':
      case 'takeCompose':
        return null;
      default:
        return true;
    }
  });
  m.setMockMethodCallHandler(
      const MethodChannel('neon_message/permissions'), (call) async => true);
}

Future<void> _shot(WidgetTester tester, GlobalKey key, String name) async {
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final bytes = await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 3);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    return data!.buffer.asUint8List();
  });
  final dir = Directory(_out!)..createSync(recursive: true);
  File('${dir.path}/$name').writeAsBytesSync(bytes!);
}

Future<void> _settle(WidgetTester tester, [int frames = 30]) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  setUpAll(_loadFonts);

  testWidgets('screenshots', (tester) async {
    _mockChannels();
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    tester.view.padding = const FakeViewPadding(top: 72, bottom: 48);
    tester.view.viewPadding = const FakeViewPadding(top: 72, bottom: 48);
    addTearDown(tester.view.reset);

    final key = GlobalKey();
    SmsBridge.init();
    await tester
        .pumpWidget(RepaintBoundary(key: key, child: const NeonMessageApp()));
    await _settle(tester, 40);

    // ---- shot2: conversation list, Draft row + swipe revealed ----
    expect(find.text('Sam Rivera'), findsOneWidget);
    // Toward the start edge reveals the trailing actions (mirrored in RTL).
    final rtl = const {'fa', 'ar', 'ur', 'ps', 'ku'}.contains(_lang);
    await tester.timedDrag(find.text('Jamie Lee'), Offset(rtl ? 170 : -170, 0),
        const Duration(milliseconds: 300));
    await _settle(tester, 30);
    await _shot(tester, key, 'shot2.png');

    if (_lang != 'en') return; // RTL check renders the list only.

    // ---- shot1: Settings › About ----
    SwipeActionRow.closeAll();
    await _settle(tester, 10);
    await tester.tap(find.byIcon(Icons.settings_outlined));
    await _settle(tester, 30);
    final about = find.text('About');
    await tester.scrollUntilVisible(about, 200,
        scrollable: find.byType(Scrollable).last);
    await tester.tap(about);
    await _settle(tester, 20);
    // Let the app icon asset decode (real async I/O), then repaint.
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 400)));
    await _settle(tester, 20);
    expect(find.text('Version 1.3.5 (10)'), findsOneWidget);
    await _shot(tester, key, 'shot1.png');
  }, skip: _out == null);
}
