// Regression tests for spec 002 (performance & smoothness, 1.3.6).
// Each test maps to a functional requirement in
// specs/002-performance-smoothness/spec.md.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neon_message/i18n.dart';
import 'package:neon_message/main.dart';

import 'support/neon_harness.dart';

/// Bubbles whose one-shot entrance wrapper is present (only bubbles that
/// were sent / received while the chat was open get one).
Finder _entrances() => find.descendant(
    of: find.byType(BubbleEntrance),
    matching: find.byType(FadeTransition),
    matchRoot: false);

int _countEntrances(WidgetTester tester) => _entrances().evaluate().length;

Future<void> _send(WidgetTester tester, String text) async {
  await tester.enterText(find.byType(EditableText).last, text);
  await tester.pump();
  final handle = tester.ensureSemantics();
  await tester.tap(find.bySemanticsLabel('Send'));
  handle.dispose();
}

void main() {
  group('FR-001/002 page transitions', () {
    testWidgets('every page uses the shared 340/300 ms iOS slide',
        (tester) async {
      final p = FakeProvider()..messages = fakeMessages(50);
      await bootApp(tester, p);
      await tester.tap(find.text('Alex Morgan'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      final route =
          ModalRoute.of(tester.element(find.byType(ConversationPage)))!;
      expect(route, isA<NeonPageRoute<void>>());
      expect(route.transitionDuration, const Duration(milliseconds: 340));
      expect(
          route.reverseTransitionDuration, const Duration(milliseconds: 300));
      // Interruptible: popping mid-push reverses from where it is.
      await tester.pump(const Duration(milliseconds: 100));
      final mid = route.animation!.value;
      expect(mid, inExclusiveRange(0.0, 1.0));
      tester.state<NavigatorState>(find.byType(Navigator).first).pop();
      await tester.pump(const Duration(milliseconds: 16));
      expect(route.animation!.value, lessThanOrEqualTo(mid));
      await settle(tester, 30);
      expect(find.byType(ConversationPage), findsNothing);
    });

    testWidgets('reduce motion: short cross-fade, no slide', (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
          tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
      final p = FakeProvider()..messages = fakeMessages(20);
      await bootApp(tester, p);
      await tester.tap(find.text('Alex Morgan'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      final route =
          ModalRoute.of(tester.element(find.byType(ConversationPage)))!;
      expect(route.transitionDuration, const Duration(milliseconds: 150));
      expect(
          find.ancestor(
              of: find.byType(ConversationPage),
              matching: find.byType(SlideTransition)),
          findsNothing);
      await settle(tester, 20);
    });
  });

  group('FR-003/004 message bubbles', () {
    testWidgets('no entrance on open / scroll; once for a sent message',
        (tester) async {
      final p = FakeProvider()..messages = fakeMessages(300);
      await bootApp(tester, p);
      await openBigConversation(tester);
      expect(find.byType(BubbleEntrance), findsWidgets);
      expect(_countEntrances(tester), 0,
          reason: 'history must appear without per-bubble animation');

      // Scrolling the history never animates bubbles.
      await tester.fling(
          find.byType(Scrollable).first, const Offset(0, 1200), 3000);
      await settle(tester, 40);
      expect(_countEntrances(tester), 0);
      await tester.fling(
          find.byType(Scrollable).first, const Offset(0, -3000), 4000);
      await settle(tester, 40);

      await _send(tester, 'Hello there');
      await tester.pump(const Duration(milliseconds: 16));
      expect(_countEntrances(tester), 1,
          reason: 'only the new bubble animates');
      final fade = tester.widget<FadeTransition>(_entrances().first);
      expect(fade.opacity.value, lessThan(1.0));
      await settle(tester, 30);
      expect(
          tester.widget<FadeTransition>(_entrances().first).opacity.value, 1.0);
      expect(p.sendCount, 1);
    });

    testWidgets(
        'a message received while open animates once; a restore '
        'that adds hundreds does not', (tester) async {
      final p = FakeProvider()..messages = fakeMessages(100);
      await bootApp(tester, p);
      await openBigConversation(tester);
      expect(_countEntrances(tester), 0);

      // One incoming SMS arrives in this thread.
      final now = DateTime.now().millisecondsSinceEpoch;
      p.messages = [
        ...p.messages,
        {
          'id': 999999,
          'body': 'New incoming message',
          'date': now,
          'mine': false,
          'isMms': false,
        },
      ];
      SmsBridge.changes.add(null);
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pump(const Duration(milliseconds: 16));
      expect(find.text('New incoming message'), findsOneWidget);
      expect(_countEntrances(tester), 1);
      await settle(tester, 30);

      // A restore inserts 400 older messages at once: no animation.
      p.messages = [...fakeMessages(400, idBase: 50000), ...p.messages];
      SmsBridge.changes.add(null);
      await tester.pump(const Duration(milliseconds: 450));
      await settle(tester, 10);
      expect(_countEntrances(tester), 1,
          reason: 'only the earlier received bubble keeps its wrapper');
    });

    testWidgets(
        'the optimistic bubble keeps its place when the provider '
        'confirms it', (tester) async {
      final p = FakeProvider()..messages = fakeMessages(30);
      await bootApp(tester, p);
      await openBigConversation(tester);
      await _send(tester, 'Confirm me');
      await settle(tester, 5);
      final before = tester.state(find.ancestor(
          of: find.text('Confirm me'), matching: find.byType(BubbleEntrance)));
      // The provider now has the sent row (real id, status sent).
      p.messages = [
        ...p.messages,
        {
          'id': 777777,
          'body': 'Confirm me',
          'date': DateTime.now().millisecondsSinceEpoch,
          'mine': true,
          'isMms': false,
          'status': 'sent',
        },
      ];
      SmsBridge.changes.add(null);
      await tester.pump(const Duration(milliseconds: 450));
      await settle(tester, 10);
      expect(find.text('Confirm me'), findsOneWidget);
      final after = tester.state(find.ancestor(
          of: find.text('Confirm me'), matching: find.byType(BubbleEntrance)));
      expect(identical(before, after), isTrue,
          reason: 'same bubble, updated in place (no second entrance)');
      await settle(tester, 30);
      final entrances = _countEntrances(tester);

      // Second reload: a new object for the same provider row (delivery
      // report). It must be matched to the confirmed bubble (inherited
      // key), not treated as a new message.
      p.messages = [
        for (final m in p.messages)
          if (m['id'] == 777777) {...m, 'status': 'delivered'} else m,
      ];
      SmsBridge.changes.add(null);
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pump(const Duration(milliseconds: 16));
      expect(find.text('Confirm me'), findsOneWidget);
      final again = tester.state(find.ancestor(
          of: find.text('Confirm me'), matching: find.byType(BubbleEntrance)));
      expect(identical(before, again), isTrue,
          reason: 'same bubble after a second reload');
      expect(_countEntrances(tester), entrances,
          reason: 'no new entrance wrapper on the second reload');
      for (final e in _entrances().evaluate()) {
        expect((e.widget as FadeTransition).opacity.value, 1.0,
            reason: 'no entrance replays on the second reload');
      }
      await settle(tester, 10);
    });
  });

  group('FR-005/006 conversation rebuild budget', () {
    testWidgets('keyboard animation does not rebuild the chat or bubbles',
        (tester) async {
      final p = FakeProvider()..messages = fakeMessages(2000);
      await bootApp(tester, p);
      await openBigConversation(tester);
      final probe = BuildProbe()..start();
      for (var i = 1; i <= 12; i++) {
        tester.view.viewInsets = FakeViewPadding(bottom: 900 * i / 12);
        await tester.pump(const Duration(milliseconds: 16));
      }
      final r = probe.stop();
      expect(r.counts['ConversationPage'] ?? 0, 0);
      expect(r.counts['SmartText'] ?? 0, 0);
      expect(r.counts['BubbleEntrance'] ?? 0, 0);
    });

    testWidgets(
        'identical provider reload rebuilds nothing and keeps '
        'bubble state', (tester) async {
      final p = FakeProvider()..messages = fakeMessages(2000);
      await bootApp(tester, p);
      await openBigConversation(tester);
      final before = tester.state(find.byType(SmartText).first);
      final probe = BuildProbe()..start();
      SmsBridge.changes.add(null);
      await tester.pump(const Duration(milliseconds: 450));
      await settle(tester, 5);
      final r = probe.stop();
      expect(r.counts['ConversationPage'] ?? 0, 0);
      expect(r.counts['SmartText'] ?? 0, 0);
      expect(identical(before, tester.state(find.byType(SmartText).first)),
          isTrue);
    });

    testWidgets('typing rebuilds neither the chat nor the bubbles',
        (tester) async {
      final p = FakeProvider()..messages = fakeMessages(500);
      await bootApp(tester, p);
      await openBigConversation(tester);
      final probe = BuildProbe()..start();
      for (final text in ['H', 'He', 'Hel', 'Hell', 'Hello']) {
        await tester.enterText(find.byType(EditableText).last, text);
        await tester.pump(const Duration(milliseconds: 16));
      }
      final r = probe.stop();
      expect(r.counts['ConversationPage'] ?? 0, 0);
      expect(r.counts['SmartText'] ?? 0, 0);
    });

    testWidgets('no list rebuild in the middle of the push / pop animation',
        (tester) async {
      final p = FakeProvider()..messages = fakeMessages(2000);
      await bootApp(tester, p);
      final probe = BuildProbe();
      await tester.tap(find.text('Alex Morgan'));
      await tester.pump(); // first frame of the push (page inflates)
      ModalRoute<Object?>? route;
      var frames = 0;
      while (frames < 60) {
        probe.start();
        await tester.pump(const Duration(milliseconds: 16));
        final r = probe.stop();
        frames++;
        route ??= ModalRoute.of(tester.element(find.byType(ConversationPage)));
        if (!route!.animation!.isAnimating) break;
        expect(r.counts['Shell'] ?? 0, 0, reason: 'frame $frames of push');
        expect(r.counts['SmartText'] ?? 0, 0, reason: 'frame $frames');
      }
      await settle(tester, 10);
      tester.state<NavigatorState>(find.byType(Navigator).first).pop();
      frames = 0;
      while (frames < 60) {
        probe.start();
        await tester.pump(const Duration(milliseconds: 16));
        final r = probe.stop();
        frames++;
        // The chat must not rebuild as a whole when the pop starts (or at
        // any point of the slide back): it must not depend on the route.
        expect(r.counts['ConversationPage'] ?? 0, 0,
            reason: 'chat rebuilt on frame $frames of pop');
        if (!route!.animation!.isAnimating) break;
        expect(r.counts['Shell'] ?? 0, 0, reason: 'frame $frames of pop');
      }
      await settle(tester, 20);
    });
  });

  group('FR-005/006 route status', () {
    testWidgets('route status changes do not rebuild the whole chat',
        (tester) async {
      // The chat must not depend on its route (ModalRoute.of): a status
      // change of the route (pop start, a page pushed on top and popped
      // again) would otherwise rebuild the whole conversation.
      final p = FakeProvider()..messages = fakeMessages(500);
      await bootApp(tester, p);
      await openBigConversation(tester);
      final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
      final probe = BuildProbe()..start();
      nav.push(NeonPageRoute<void>(builder: (_) => const SizedBox()));
      await settle(tester, 30);
      var r = probe.stop();
      expect(r.counts['ConversationPage'] ?? 0, 0,
          reason: 'page pushed over the chat');
      probe.start();
      nav.pop();
      await tester.pump(const Duration(milliseconds: 16));
      r = probe.stop();
      expect(r.counts['ConversationPage'] ?? 0, 0,
          reason: 'first frame of popping back to the chat');
      await settle(tester, 30);
      // Pop start of the chat itself.
      probe.start();
      nav.pop();
      await tester.pump(const Duration(milliseconds: 16));
      r = probe.stop();
      expect(r.counts['ConversationPage'] ?? 0, 0,
          reason: 'first frame of the chat pop');
      await settle(tester, 30);
      expect(find.byType(ConversationPage), findsNothing);
    });
  });

  group('FR-007 micro-interactions', () {
    testWidgets('press feedback scales to 0.96 without rebuilding the child',
        (tester) async {
      var builds = 0;
      var taps = 0;
      await tester.pumpWidget(Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: Pressable(
            onTap: () => taps++,
            child: Builder(builder: (_) {
              builds++;
              return const SizedBox(width: 60, height: 60);
            }),
          ),
        ),
      ));
      expect(builds, 1);
      final gesture =
          await tester.startGesture(tester.getCenter(find.byType(Pressable)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      final scale = tester.widget<ScaleTransition>(find.descendant(
          of: find.byType(Pressable), matching: find.byType(ScaleTransition)));
      expect(scale.scale.value, closeTo(0.96, 0.001));
      await gesture.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(scale.scale.value, 1.0);
      expect(taps, 1);
      expect(builds, 1, reason: 'press must not rebuild the control');
    });

    testWidgets('reduce motion: no press scale', (tester) async {
      await tester.pumpWidget(MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Center(
            child: Pressable(
                onTap: () {}, child: const SizedBox(width: 60, height: 60)),
          ),
        ),
      ));
      final gesture =
          await tester.startGesture(tester.getCenter(find.byType(Pressable)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      final scale = tester.widget<ScaleTransition>(find.descendant(
          of: find.byType(Pressable), matching: find.byType(ScaleTransition)));
      expect(scale.scale.value, 1.0);
      await gesture.up();
      await tester.pump();
    });
  });

  group('FR-005 parsing', () {
    test('parseMessages == messageFromMap + isTrashed, and is faster', () {
      final t = Strings.of('en');
      final raw = fakeMessages(2000);
      final now = DateTime.now().millisecondsSinceEpoch;
      store.trash = [
        for (var i = 0; i < 300; i++)
          TrashItem(
              threadId: 't$i',
              name: '',
              address: i.isEven ? kBigAddress : '+1999',
              // every 7th one matches a real message body
              text: i % 7 == 0
                  ? 'Plain message number ${i * 4 + 3} with some ordinary '
                      'words in it.'
                  : 'deleted $i',
              mine: false,
              time: '',
              deletedAt: now),
      ];
      List<SmsMessage> oldWay() => [
            for (final m in raw) messageFromMap(m, t, 'solar')
          ].where((m) => !isTrashed(kBigAddress, m)).toList();
      final a = oldWay();
      final b = parseMessages(raw, kBigAddress, t, 'solar');
      expect(b.length, a.length);
      expect(a.length, lessThan(raw.length), reason: 'some are trashed');
      for (var i = 0; i < a.length; i++) {
        expect(sameMessage(a[i], b[i]), isTrue, reason: 'row $i');
      }
      // Timing (JIT, indicative only).
      for (var k = 0; k < 3; k++) {
        oldWay();
        parseMessages(raw, kBigAddress, t, 'solar');
      }
      final sw1 = Stopwatch()..start();
      for (var k = 0; k < 10; k++) {
        oldWay();
      }
      sw1.stop();
      final sw2 = Stopwatch()..start();
      for (var k = 0; k < 10; k++) {
        parseMessages(raw, kBigAddress, t, 'solar');
      }
      sw2.stop();
      // ignore: avoid_print
      print('PERF P2-parse-2000-trash-300: old='
          '${(sw1.elapsedMicroseconds / 10000).toStringAsFixed(2)}ms '
          'new=${(sw2.elapsedMicroseconds / 10000).toStringAsFixed(2)}ms');
      expect(sw2.elapsedMicroseconds, lessThan(sw1.elapsedMicroseconds));
      store.trash = [];
    });
  });
}
