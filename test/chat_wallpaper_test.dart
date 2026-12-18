// Per-conversation wallpaper (1.3.7): the chat's details menu offers
// "Chat wallpaper"; a choice applies to that conversation only, persists
// under 'chatWallpapers', and "App default" removes it again. Fictional
// data only. With SHOTS_OUT set it also writes wp1.png (menu) and
// wp2.png (sheet over a Dark chat wallpaper).
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neon_message/main.dart';

import 'support/neon_harness.dart';

final _out = Platform.environment['SHOTS_OUT'];

Future<void> _loadFonts() async {
  Future<ByteData> file(String p) async =>
      ByteData.sublistView(await File(p).readAsBytes());
  final vazir = FontLoader('Vazirmatn')
    ..addFont(file('assets/fonts/Vazirmatn-Regular.ttf'))
    ..addFont(file('assets/fonts/Vazirmatn-Bold.ttf'))
    ..addFont(file('assets/fonts/Vazirmatn-ExtraBold.ttf'));
  await vazir.load();
  final root = Platform.environment['FLUTTER_ROOT'];
  if (root == null) return;
  final icons = FontLoader('MaterialIcons')
    ..addFont(file(
        '$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf'));
  await icons.load();
}

Future<void> _shot(WidgetTester tester, GlobalKey key, String name) async {
  if (_out == null) return;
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

final _chatList =
    find.byWidgetPredicate((w) => w is ListView && w.reverse);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(_loadFonts);

  test('decode ignores bad entries and keeps valid ones', () {
    final s = AppSettings();
    s.chatWallpapers = {};
    s.setChatWallpaper('+1', 'dark');
    s.setChatWallpaper('+2', 'nope'); // unknown id: ignored
    s.setChatWallpaper('+3', 'custom'); // custom without a path: ignored
    expect(s.chatWallpapers.keys, ['+1']);
    expect(s.wallpaperFor('+1'), 'dark');
    expect(s.wallpaperFor('+9'), s.wallpaper);
    expect(s.themeModeFor('+1'), ThemeMode.dark);
    s.setChatWallpaper('+1', 'white');
    expect(s.themeModeFor('+1'), ThemeMode.light);
    s.clearChatWallpaper('+1');
    expect(s.hasChatWallpaper('+1'), isFalse);
    expect(s.themeModeFor('+1'), s.effectiveThemeMode);
  });

  test('locks follow the address, legacy thread-id locks still count', () {
    final s = AppSettings();
    final th = SmsThread(
        id: 't5',
        name: 'Alex',
        address: '+1555',
        initials: 'A',
        avatarColors: const [Color(0xFF0A84FF), Color(0xFF64D2FF)],
        messages: []);
    expect(s.isLocked(th), isFalse);
    s.lockedThreadIds = {'t5'}; // locked by 1.3.6
    expect(s.lockScopeOf(th), 't5');
    s.lockedThreadIds = {'addr:+1555'}; // locked by 1.3.7
    expect(s.lockScopeOf(th), 'addr:+1555');
    // The provider gives the chat a new thread id: still locked.
    final moved = SmsThread(
        id: 't99',
        name: 'Alex',
        address: '+1555',
        initials: 'A',
        avatarColors: const [Color(0xFF0A84FF), Color(0xFF64D2FF)],
        messages: []);
    expect(s.isLocked(moved), isTrue);
  });

  testWidgets('chat wallpaper from the details menu', (tester) async {
    final p = FakeProvider()..messages = fakeMessages(12);
    final saved = <String, Object?>{};
    installMocks(p);
    // Capture what the app persists.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('neon_message/settings'),
            (call) async {
      switch (call.method) {
        case 'getAll':
          return <String, Object?>{'language': 'en', 'themeMode': 'light'};
        case 'hasPin':
          return false;
        case 'getAppIcon':
          return 'blue';
        case 'set':
          final a = call.arguments as Map;
          saved['${a['key']}'] = a['value'];
          return true;
        default:
          return true;
      }
    });
    setPhoneView(tester);
    SmsBridge.init();
    final key = GlobalKey();
    await tester
        .pumpWidget(RepaintBoundary(key: key, child: const NeonMessageApp()));
    await settle(tester, 40);
    await openBigConversation(tester);

    // Avatar button opens the details menu with the new item.
    await tester.tap(find
        .byWidgetPredicate((w) =>
            w is Pressable && w.semanticLabel == 'Conversation details')
        .last);
    await settle(tester, 30);
    expect(find.text('Chat wallpaper'), findsOneWidget);
    await _shot(tester, key, 'wp1.png');

    await tester.tap(find.text('Chat wallpaper'));
    await settle(tester, 40);
    expect(find.text('App default'), findsOneWidget);
    expect(find.text('Only for this conversation'), findsOneWidget);

    await tester.ensureVisible(find.text('Dark'));
    await settle(tester, 10);
    await tester.tap(find.text('Dark'));
    await settle(tester, 20);
    final stored = jsonDecode('${saved['chatWallpapers']}') as Map;
    expect(stored[kBigAddress], {'id': 'dark', 'path': ''});
    // The chat now runs dark even though the app is light.
    final bubbleCtx = tester.element(_chatList);
    expect(Theme.of(bubbleCtx).brightness, Brightness.dark);
    await _shot(tester, key, 'wp2.png');

    // App default removes the chat's own wallpaper.
    await tester.drag(find.text('Dark'), const Offset(600, 0));
    await settle(tester, 20);
    await tester.tap(find.text('App default'));
    await settle(tester, 20);
    expect(jsonDecode('${saved['chatWallpapers']}'), isEmpty);
    expect(Theme.of(tester.element(_chatList)).brightness,
        Brightness.light);
  });
}
