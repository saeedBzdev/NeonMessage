// Measurement probe for spec 002 (performance & smoothness). Prints
// "PERF <scenario> ..." lines with widget build counts and debug build
// time per scenario. It only reports numbers (no thresholds) so it runs
// unchanged against 1.3.5 (baseline) and 1.3.6; the thresholds live in
// perf_smoothness_test.dart.
//
//   flutter test test/perf_probe_test.dart
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neon_message/i18n.dart';
import 'package:neon_message/main.dart';

import 'support/neon_harness.dart';

void _report(
    String scenario, ({Map<String, int> counts, double buildMs, int total}) r,
    [String extra = '']) {
  int c(String n) => r.counts[n] ?? 0;
  // ignore: avoid_print
  print('PERF $scenario: widgetBuilds=${r.total} '
      'SmartText=${c('SmartText')} ConversationPage=${c('ConversationPage')} '
      'Shell=${c('Shell')} buildMs=${r.buildMs.toStringAsFixed(1)}'
      '${extra.isEmpty ? '' : ' $extra'}');
}

/// Pumps 16 ms frames while [animating] is true (max 120) and records the
/// builds of each frame. "worst" only looks at frames in the middle of the
/// animation; the frame on which it ends is reported as "end".
///
/// "chatBuilds" counts ConversationPage builds over all those frames and
/// "firstFrameChatBuilds" those of the first frame only (for the pop: a
/// full chat rebuild when the reverse slide starts).
Future<
        ({
          int frames,
          int sum,
          int worst,
          int end,
          double worstMs,
          int chat,
          int firstChat
        })>
    _framesWhile(WidgetTester tester, BuildProbe probe,
        bool Function() animating) async {
  var frames = 0, sum = 0, worst = 0, end = 0, chat = 0, firstChat = 0;
  var worstMs = 0.0;
  while (frames < 120) {
    probe.start();
    await tester.pump(const Duration(milliseconds: 16));
    final r = probe.stop();
    frames++;
    sum += r.total;
    final c = r.counts['ConversationPage'] ?? 0;
    chat += c;
    if (frames == 1) firstChat = c;
    if (!animating()) {
      end = r.total;
      break;
    }
    if (r.total > worst) worst = r.total;
    if (r.buildMs > worstMs) worstMs = r.buildMs;
  }
  return (
    frames: frames,
    sum: sum,
    worst: worst,
    end: end,
    worstMs: worstMs,
    chat: chat,
    firstChat: firstChat
  );
}

extension on ({
  int frames,
  int sum,
  int worst,
  int end,
  double worstMs,
  int chat,
  int firstChat
}) {
  String describe() => 'frames=$frames widgetBuilds=$sum '
      'worstMidAnimationFrameBuilds=$worst '
      'worstMidAnimationBuildMs=${worstMs.toStringAsFixed(1)} '
      'endFrameBuilds=$end chatBuilds=$chat firstFrameChatBuilds=$firstChat';
}

void main() {
  testWidgets('perf probe: conversation with 2000 messages', (tester) async {
    final p = FakeProvider()..messages = fakeMessages(2000);
    await bootApp(tester, p);
    final probe = BuildProbe();

    // S1: open the conversation. "a" = frames of the push animation (sum
    // and worst single frame), "b" = after it settled.
    await tester.tap(find.text('Alex Morgan'));
    ModalRoute<Object?>? r0;
    final push = await _framesWhile(tester, probe, () {
      final e = find.byType(ConversationPage);
      if (r0 == null && e.evaluate().isNotEmpty) {
        r0 = ModalRoute.of(tester.element(e));
      }
      return r0 == null || r0!.animation!.isAnimating;
    });
    // ignore: avoid_print
    print('PERF S1a-open-during-push: ${push.describe()} '
        'transitionMs=${r0?.transitionDuration.inMilliseconds} '
        'reverseMs=${r0?.reverseTransitionDuration.inMilliseconds}');
    probe.start();
    await settle(tester, 20);
    _report('S1b-open-after-push', probe.stop());

    // S2: keyboard slides in over 12 frames (0 -> 300 dp).
    probe.start();
    for (var i = 1; i <= 12; i++) {
      tester.view.viewInsets = FakeViewPadding(bottom: 900 * i / 12);
      await tester.pump(const Duration(milliseconds: 16));
    }
    _report('S2-keyboard-12-frames', probe.stop());

    // S3: provider "changed" with identical data (e.g. an SMS for another
    // thread arrived) -> debounced reload of all 2000 messages.
    final before = tester.state(find.byType(SmartText).first);
    probe.start();
    SmsBridge.changes.add(null);
    await tester.pump(const Duration(milliseconds: 450));
    await settle(tester, 5);
    final same = identical(before, tester.state(find.byType(SmartText).first));
    _report('S3-identical-reload', probe.stop(), 'bubbleStateKept=$same');

    // S4: typing 5 characters in the composer.
    tester.view.viewInsets = const FakeViewPadding(bottom: 900);
    await settle(tester, 3);
    probe.start();
    for (final text in ['H', 'He', 'Hel', 'Hell', 'Hello']) {
      await tester.enterText(find.byType(EditableText).last, text);
      await tester.pump(const Duration(milliseconds: 16));
    }
    _report('S4-typing-5-chars', probe.stop());

    // S5: send it (optimistic bubble + provider reload).
    final handle = tester.ensureSemantics();
    probe.start();
    await tester.tap(find.bySemanticsLabel('Send'));
    await settle(tester, 30);
    _report('S5-send-message', probe.stop(), 'sent=${p.sendCount}');
    handle.dispose();

    // S6: fling through the history.
    tester.view.viewInsets = FakeViewPadding.zero;
    await settle(tester, 10);
    probe.start();
    await tester.fling(
        find.byType(Scrollable).first, const Offset(0, 1500), 3000);
    await settle(tester, 60);
    _report('S6-fling-history', probe.stop());

    // S7: back to the list ("a" = frames of the pop animation, "b" = after).
    final route = ModalRoute.of(tester.element(find.byType(ConversationPage)))!;
    tester.state<NavigatorState>(find.byType(Navigator).first).pop();
    final pop =
        await _framesWhile(tester, probe, () => route.animation!.isAnimating);
    // ignore: avoid_print
    print('PERF S7a-pop-during-animation: ${pop.describe()}');
    probe.start();
    await settle(tester, 40);
    _report('S7b-pop-after-animation', probe.stop());
  });

  test('perf probe: parse 2000 provider rows with 300 trash items', () {
    final raw = fakeMessages(2000);
    store.trash = [
      for (var i = 0; i < 300; i++)
        TrashItem(
            threadId: 't$i',
            name: '',
            address: i.isEven ? kBigAddress : '+1999',
            text: 'deleted $i',
            mine: false,
            time: '',
            deletedAt: DateTime.now().millisecondsSinceEpoch),
    ];
    final t = Strings.of('en');
    // Warm-up (JIT) then measure.
    for (var k = 0; k < 3; k++) {
      [for (final m in raw) messageFromMap(m, t, 'solar')]
          .where((m) => !isTrashed(kBigAddress, m))
          .toList();
    }
    final sw = Stopwatch()..start();
    const rounds = 10;
    for (var k = 0; k < rounds; k++) {
      [for (final m in raw) messageFromMap(m, t, 'solar')]
          .where((m) => !isTrashed(kBigAddress, m))
          .toList();
    }
    sw.stop();
    // ignore: avoid_print
    print('PERF P1-parse-2000-with-trash-300: '
        'ms=${(sw.elapsedMicroseconds / rounds / 1000).toStringAsFixed(2)}');
    store.trash = [];
  });
}
