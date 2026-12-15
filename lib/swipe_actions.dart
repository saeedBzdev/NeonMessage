/// iOS Mail/Messages-style swipe actions for a list row.
///
/// Drag the row toward the trailing edge to reveal the [leading] actions
/// (start side), toward the leading edge to reveal the [trailing] actions
/// (end side). Start/end follow the ambient [Directionality], so the whole
/// thing mirrors in RTL (Persian, Arabic, ...).
///
/// Motion (emil-design-eng): the row tracks the finger 1:1, rubber-bands
/// past the revealed width, and settles with a critically-damped spring
/// (no bounce, ~250 ms). A selection haptic ticks once when the drag
/// crosses the snap-open threshold, a light impact on an action tap.
/// Only one row is open at a time ([SwipeActionRow.openRow]); scrolling or
/// tapping the open row closes it. Every action is also exposed as a
/// semantics custom action for TalkBack users.
library;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';

class SwipeAction {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  /// Close the row before running [onTap] (true for everything except
  /// actions that open their own confirmation).
  final bool closeFirst;
  const SwipeAction({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
    this.closeFirst = true,
  });
}

class SwipeActionRow extends StatefulWidget {
  final Widget child;
  final List<SwipeAction> leading;
  final List<SwipeAction> trailing;
  final BorderRadius borderRadius;
  final double actionWidth;

  const SwipeActionRow({
    super.key,
    required this.child,
    this.leading = const [],
    this.trailing = const [],
    this.borderRadius = BorderRadius.zero,
    this.actionWidth = 74,
  });

  /// The row that is open right now (by State identity); others close.
  static final ValueNotifier<Object?> openRow = ValueNotifier<Object?>(null);

  /// Closes whichever row is open (call on scroll start).
  static void closeAll() => openRow.value = null;

  @override
  State<SwipeActionRow> createState() => _SwipeActionRowState();
}

class _SwipeActionRowState extends State<SwipeActionRow>
    with SingleTickerProviderStateMixin {
  // Offset in "logical" units: + = moved toward the end edge (leading
  // actions visible), - = toward the start edge (trailing visible).
  late final AnimationController _c =
      AnimationController.unbounded(vsync: this);
  bool _pastThreshold = false;

  double get _leadW => widget.leading.length * widget.actionWidth;
  double get _trailW => widget.trailing.length * widget.actionWidth;

  @override
  void initState() {
    super.initState();
    SwipeActionRow.openRow.addListener(_onOpenRowChanged);
  }

  @override
  void dispose() {
    SwipeActionRow.openRow.removeListener(_onOpenRowChanged);
    if (SwipeActionRow.openRow.value == this)
      SwipeActionRow.openRow.value = null;
    _c.dispose();
    super.dispose();
  }

  void _onOpenRowChanged() {
    if (SwipeActionRow.openRow.value != this && _c.value != 0) _settle(0);
  }

  bool get _rtl => Directionality.of(context) == TextDirection.rtl;

  void _settle(double target, [double velocity = 0]) {
    const spring = SpringDescription(mass: 1, stiffness: 420, damping: 41);
    _c.animateWith(SpringSimulation(spring, _c.value, target, velocity));
    if (target != 0) {
      SwipeActionRow.openRow.value = this;
    } else if (SwipeActionRow.openRow.value == this) {
      SwipeActionRow.openRow.value = null;
    }
  }

  void _onStart(DragStartDetails d) {
    _c.stop();
    _pastThreshold = _c.value.abs() > 0;
  }

  void _onUpdate(DragUpdateDetails d) {
    final dx = d.primaryDelta ?? 0;
    final delta = _rtl ? -dx : dx;
    var next = _c.value + delta;
    final maxPos = _leadW, maxNeg = _trailW;
    if (maxPos == 0 && next > 0) next = 0;
    if (maxNeg == 0 && next < 0) next = 0;
    // Rubber band past the revealed width.
    if (next > maxPos && maxPos > 0) {
      next = maxPos + (next - maxPos) * 0.35;
    } else if (next < -maxNeg && maxNeg > 0) {
      next = -maxNeg + (next + maxNeg) * 0.35;
    }
    _c.value = next;
    final w = next > 0 ? maxPos : maxNeg;
    final past = w > 0 && next.abs() > w * 0.5;
    if (past != _pastThreshold) {
      _pastThreshold = past;
      if (past) HapticFeedback.selectionClick();
    }
  }

  void _onEnd(DragEndDetails d) {
    final vx = d.primaryVelocity ?? 0;
    final v = _rtl ? -vx : vx;
    final x = _c.value;
    double target = 0;
    if (x > 0 && _leadW > 0) {
      if (v > 350 || (v > -350 && x > _leadW * 0.5)) target = _leadW;
    } else if (x < 0 && _trailW > 0) {
      if (v < -350 || (v < 350 && -x > _trailW * 0.5)) target = -_trailW;
    }
    _settle(target, v);
  }

  void _run(SwipeAction a) {
    HapticFeedback.lightImpact();
    if (a.closeFirst) _settle(0);
    a.onTap();
  }

  Widget _actions(List<SwipeAction> list, double revealed, bool start) {
    final n = list.length;
    final per = n == 0 ? 0.0 : revealed / n;
    final buttons = [
      for (final a in list)
        SizedBox(
          width: per,
          child: Material(
            color: a.color,
            child: InkWell(
              onTap: () => _run(a),
              child: ClipRect(
                child: OverflowBox(
                  maxWidth: widget.actionWidth,
                  minWidth: widget.actionWidth,
                  child: Opacity(
                    opacity: (per / widget.actionWidth).clamp(0.0, 1.0),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(a.icon, color: Colors.white, size: 22),
                        const SizedBox(height: 4),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: Text(a.label,
                              maxLines: 2,
                              textAlign: TextAlign.center,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 11.5,
                                  height: 1.15,
                                  fontWeight: FontWeight.w700)),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
    ];
    return Row(
      mainAxisAlignment:
          start ? MainAxisAlignment.start : MainAxisAlignment.end,
      children: buttons,
    );
  }

  @override
  Widget build(BuildContext context) {
    final hasAny = widget.leading.isNotEmpty || widget.trailing.isNotEmpty;
    if (!hasAny) return widget.child;
    return Semantics(
      customSemanticsActions: {
        for (final a in [...widget.leading, ...widget.trailing])
          CustomSemanticsAction(label: a.label): a.onTap,
      },
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onHorizontalDragStart: _onStart,
        onHorizontalDragUpdate: _onUpdate,
        onHorizontalDragEnd: _onEnd,
        child: AnimatedBuilder(
          animation: _c,
          builder: (context, child) {
            final x = _c.value;
            final open = x != 0;
            return ClipRRect(
              borderRadius: widget.borderRadius,
              clipBehavior: open ? Clip.antiAlias : Clip.none,
              child: Stack(
                children: [
                  if (x > 0)
                    Positioned.fill(child: _actions(widget.leading, x, true)),
                  if (x < 0)
                    Positioned.fill(
                        child: _actions(widget.trailing, -x, false)),
                  Transform.translate(
                    offset: Offset(_rtl ? -x : x, 0),
                    child: child,
                  ),
                  // While open, a tap on the row only closes it.
                  if (open)
                    Positioned.fill(
                      child: Transform.translate(
                        offset: Offset(_rtl ? -x : x, 0),
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => _settle(0),
                        ),
                      ),
                    ),
                ],
              ),
            );
          },
          // Cached layer: dragging / settling only moves it (no repaint
          // of the row's text, avatar and card every frame).
          child: RepaintBoundary(child: widget.child),
        ),
      ),
    );
  }
}
