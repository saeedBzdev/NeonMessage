part of 'main.dart';

// ---------------------------------------------------------------------------
// Motion system (1.3.6, spec 002-performance-smoothness).
//
// One set of durations and curves for the whole app, translated from Emil
// Kowalski's motion standards and Apple's fluid-interface guidance:
//  - UI motion stays short (press 100-160 ms, popups ~200 ms, pages ~340 ms)
//    and exits are faster than entrances.
//  - Strong ease-out for anything entering, never ease-in on UI.
//  - Only transform and opacity are animated (composited, no relayout).
//  - Critically damped springs (no bounce) for settling motion.
//  - Reduce motion (Android "Remove animations") turns movement into short
//    cross-fades; direct manipulation (drag) still tracks the finger.
// ---------------------------------------------------------------------------

abstract final class NeonMotion {
  /// Strong ease-out: cubic-bezier(0.23, 1, 0.32, 1).
  static const Curve easeOut = Cubic(0.23, 1, 0.32, 1);

  /// Strong ease-in-out for on-screen movement: (0.77, 0, 0.175, 1).
  static const Curve easeInOut = Cubic(0.77, 0, 0.175, 1);

  /// iOS sheet / drawer curve: (0.32, 0.72, 0, 1).
  static const Curve drawer = Cubic(0.32, 0.72, 0, 1);

  /// Press-down feedback (fast, the finger is already there).
  static const Duration pressIn = Duration(milliseconds: 100);

  /// Release back to rest.
  static const Duration pressOut = Duration(milliseconds: 160);

  /// Scale of a pressed control (0.95-0.98 reads as "pressed", not "shrunk").
  static const double pressScale = 0.96;

  /// Push / pop of a full page.
  static const Duration pageIn = Duration(milliseconds: 340);
  static const Duration pageOut = Duration(milliseconds: 300);

  /// Reduce motion: pages and popups only cross-fade, briefly.
  static const Duration reducedFade = Duration(milliseconds: 150);

  /// Glass popup menus and alerts.
  static const Duration popupIn = Duration(milliseconds: 200);
  static const Duration popupOut = Duration(milliseconds: 140);

  /// Bottom sheets.
  static const Duration sheetIn = Duration(milliseconds: 320);
  static const Duration sheetOut = Duration(milliseconds: 220);

  /// A new message bubble (sent or received while the chat is open).
  static const Duration bubbleIn = Duration(milliseconds: 280);

  /// Small state changes (send button enabled, page dots...).
  static const Duration small = Duration(milliseconds: 160);

  /// True when the system asks for reduced motion: Android "Remove
  /// animations" (disableAnimations) or the iOS-style reduceMotion flag.
  static bool reduced(BuildContext context) =>
      (MediaQuery.maybeDisableAnimationsOf(context) ?? false) ||
      (MediaQuery.maybeReduceMotionOf(context) ?? false);
}

/// The page transition used by every pushed screen: the iOS slide (with
/// the parallax of the page below and the back-swipe gesture) at
/// [NeonMotion.pageIn] / [NeonMotion.pageOut] instead of Cupertino's
/// 500 ms, and a short cross-fade when reduce motion is on.
class NeonPageTransitionsBuilder extends CupertinoPageTransitionsBuilder {
  const NeonPageTransitionsBuilder();

  @override
  Duration get transitionDuration => NeonMotion.pageIn;

  @override
  Duration get reverseTransitionDuration => NeonMotion.pageOut;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (NeonMotion.reduced(context)) {
      return FadeTransition(
        opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
        child: child,
      );
    }
    return super.buildTransitions(
        route, context, animation, secondaryAnimation, child);
  }
}

/// The one route every screen is pushed with. Same transition as the
/// theme's [NeonPageTransitionsBuilder]; with reduce motion on, the
/// cross-fade is also short.
class NeonPageRoute<T> extends MaterialPageRoute<T> {
  NeonPageRoute({required super.builder, super.settings});

  bool get _reduced {
    final ctx = navigator?.context;
    return ctx != null && NeonMotion.reduced(ctx);
  }

  @override
  Duration get transitionDuration =>
      _reduced ? NeonMotion.reducedFade : NeonMotion.pageIn;

  @override
  Duration get reverseTransitionDuration =>
      _reduced ? NeonMotion.reducedFade : NeonMotion.pageOut;
}

/// Completes once [route]'s transition has finished (pushed and settled,
/// or popped and gone), so heavy rebuilds never land in the middle of a
/// page animation. Never waits longer than [max].
Future<void> afterRouteTransition(ModalRoute<Object?>? route,
    {Duration max = const Duration(milliseconds: 600)}) {
  final anim = route?.animation;
  if (anim == null) return Future<void>.value();
  final done = Completer<void>();
  bool settled(AnimationStatus s) =>
      s == AnimationStatus.completed || s == AnimationStatus.dismissed;
  if (settled(anim.status)) return Future<void>.value();
  void listener(AnimationStatus s) {
    if (settled(s) && !done.isCompleted) done.complete();
  }

  anim.addStatusListener(listener);
  final fallback = Timer(max, () {
    if (!done.isCompleted) done.complete();
  });
  return done.future.whenComplete(() {
    fallback.cancel();
    anim.removeStatusListener(listener);
  });
}

/// Pushes [builder] with the shared [NeonPageRoute] and returns its result
/// once the pop animation has finished, so the caller's rebuild / reload
/// lands after the slide back instead of during it.
Future<T?> pushPage<T>(BuildContext context, WidgetBuilder builder) async {
  final route = NeonPageRoute<T>(builder: builder);
  final result = await Navigator.of(context).push<T>(route);
  await afterRouteTransition(route);
  return result;
}

/// Plays a one-shot entrance for a newly sent / received message bubble:
/// opacity 0 -> 1 and a short rise with a slight scale from the bubble's
/// own corner (transform + opacity only, no relayout). With [animate]
/// false, or reduce motion on, the child is shown as is (reduce motion:
/// a quick fade only).
class BubbleEntrance extends StatefulWidget {
  final Widget child;
  final bool animate;
  final bool mine;
  const BubbleEntrance(
      {super.key,
      required this.child,
      required this.animate,
      required this.mine});

  @override
  State<BubbleEntrance> createState() => _BubbleEntranceState();
}

class _BubbleEntranceState extends State<BubbleEntrance>
    with SingleTickerProviderStateMixin {
  AnimationController? _c;
  late Animation<double> _opacity;
  late Animation<double> _scale;
  late Animation<double> _rise;
  bool _reduced = false;

  @override
  void initState() {
    super.initState();
    if (!widget.animate) return;
    final c = _c = AnimationController(vsync: this, duration: NeonMotion.bubbleIn);
    _opacity = CurvedAnimation(
        parent: c, curve: const Interval(0, 0.55, curve: Curves.easeOut));
    final eased = CurvedAnimation(parent: c, curve: NeonMotion.easeOut);
    _scale = Tween<double>(begin: 0.94, end: 1).animate(eased);
    // A fixed 12 dp rise whatever the bubble's height (a picture bubble
    // must not travel further than a one-line one).
    _rise = Tween<double>(begin: 12, end: 0).animate(eased);
    // The wrappers stay after the entrance: at opacity 1 / offset 0 /
    // scale 1 they paint the child directly (no layer), and keeping the
    // same tree keeps the bubble's state.
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final c = _c;
    if (c == null || c.isAnimating || c.isCompleted) return;
    _reduced = NeonMotion.reduced(context);
    if (_reduced) c.duration = NeonMotion.reducedFade;
    c.forward();
  }

  @override
  void dispose() {
    _c?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = _c;
    if (c == null) return widget.child;
    if (_reduced) {
      return FadeTransition(opacity: c, child: widget.child);
    }
    final dir = Directionality.of(context);
    return FadeTransition(
      opacity: _opacity,
      child: AnimatedBuilder(
        animation: _rise,
        builder: (context, child) => Transform.translate(
            offset: Offset(0, _rise.value), child: child),
        child: ScaleTransition(
          scale: _scale,
          alignment: (widget.mine
                  ? AlignmentDirectional.bottomEnd
                  : AlignmentDirectional.bottomStart)
              .resolve(dir),
          child: widget.child,
        ),
      ),
    );
  }
}
