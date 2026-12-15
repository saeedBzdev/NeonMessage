// Shared test harness for the 1.3.6 performance / motion tests: mocked
// platform channels with fictional data, a conversation of any size, and
// a build-count probe (FlutterTimeline + debugProfileBuildsEnabled).
//
// Only public app API is used, so the same probes run against 1.3.5 and
// 1.3.6 (see specs/002-performance-smoothness/research.md).
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neon_message/main.dart';

/// Thread id of the big fictional conversation ("Alex Morgan").
const kBigThreadId = 11;
const kBigAddress = '+12025550143';

Map<String, Object?> fakeThread(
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

List<Map<String, Object?>> fakeThreads(int count) => [
      fakeThread(kBigThreadId, 'Alex Morgan', kBigAddress,
          'Sounds great! See you at 7 at the café', const Duration(minutes: 12),
          unread: 1),
      for (var i = 1; i < count; i++)
        fakeThread(100 + i, 'Contact $i', '+1202555${(1000 + i)}',
            'Message preview number $i with a little more text to wrap',
            Duration(minutes: 30 + i * 7),
            unread: i % 5 == 0 ? 1 : 0),
    ];

/// [count] messages, oldest first like MainActivity.getMessages returns
/// them. Some carry links / numbers / codes so SmartText does real work.
List<Map<String, Object?>> fakeMessages(int count, {int idBase = 1000}) {
  final now = DateTime.now().millisecondsSinceEpoch;
  final out = <Map<String, Object?>>[];
  for (var i = 0; i < count; i++) {
    final mine = i % 3 == 0;
    final body = switch (i % 4) {
      0 => 'Message $i — see https://example.com/item/$i when you can',
      1 => 'Your code is ${100000 + i}. Do not share it.',
      2 => 'Call me on 09121234567 later, ok? ($i)',
      _ => 'Plain message number $i with some ordinary words in it.',
    };
    out.add({
      'id': idBase + i,
      'body': body,
      'date': now - (count - i) * 60000,
      'mine': mine,
      'isMms': false,
      if (mine) 'status': 'sent',
    });
  }
  return out;
}

/// Mutable fake provider state the mocks read from.
class FakeProvider {
  List<Map<String, Object?>> threads = fakeThreads(30);
  List<Map<String, Object?>> messages = fakeMessages(400);
  int sendCount = 0;
}

void installMocks(FakeProvider p) {
  final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  m.setMockMethodCallHandler(const MethodChannel('neon_message/settings'),
      (call) async {
    switch (call.method) {
      case 'getAll':
        return <String, Object?>{'language': 'en', 'themeMode': 'light'};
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
        return p.threads;
      case 'getMessages':
        return p.messages;
      case 'getContacts':
      case 'getScheduled':
      case 'getSims':
        return <Object?>[];
      case 'sendSms':
        p.sendCount++;
        return true;
      case 'isDefaultSmsApp':
      case 'canExactAlarm':
        return true;
      case 'appInfo':
        return <String, Object?>{'versionName': '1.3.6', 'versionCode': 11};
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

void setPhoneView(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 3;
  tester.view.padding = const FakeViewPadding(top: 72, bottom: 48);
  tester.view.viewPadding = const FakeViewPadding(top: 72, bottom: 48);
  addTearDown(tester.view.reset);
}

Future<void> settle(WidgetTester tester, [int frames = 30]) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

/// Boots the app on the conversation list.
Future<void> bootApp(WidgetTester tester, FakeProvider p) async {
  installMocks(p);
  setPhoneView(tester);
  SmsBridge.init();
  await tester.pumpWidget(const NeonMessageApp());
  // App lock check waits 350 ms; thread load is async.
  await settle(tester, 40);
}

/// Counts widget builds / updates per widget type between [start] and
/// [stop] (debug-mode timeline blocks, one per inflate or rebuild).
class BuildProbe {
  void start() {
    debugProfileBuildsEnabled = true;
    FlutterTimeline.debugCollectionEnabled = true;
    FlutterTimeline.debugReset();
  }

  ({Map<String, int> counts, double buildMs, int total}) stop() {
    final t = FlutterTimeline.debugCollect();
    FlutterTimeline.debugCollectionEnabled = false;
    debugProfileBuildsEnabled = false;
    final counts = <String, int>{};
    var total = 0;
    for (final b in t.aggregatedBlocks) {
      counts[b.name] = b.count;
      if (b.name != 'BUILD' && b.name != 'FINALIZE TREE') total += b.count;
    }
    final build = t.getAggregated('BUILD');
    return (counts: counts, buildMs: build.duration / 1000.0, total: total);
  }
}

/// Opens the big conversation from the list and waits for its messages.
Future<void> openBigConversation(WidgetTester tester) async {
  await tester.tap(find.text('Alex Morgan'));
  await settle(tester, 40);
}
