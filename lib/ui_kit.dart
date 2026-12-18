part of 'main.dart';

// ---------------------------------------------------------------------------
// UI kit: skins, wallpapers, glass chrome, cards, compact glass popups.
//
// Performance rules (1.3.0):
//  - BackdropFilter is only used by fixed chrome (header buttons, bottom
//    dock, popups, send bar), always inside ClipRRect + RepaintBoundary.
//    Anything that scrolls uses [Glass]: a solid semi-opaque card, no blur.
//  - Every screen wraps its body in [GlassScope] (a BackdropGroup) and the
//    chrome uses BackdropFilter.grouped with one identical filter, so the
//    engine captures the backdrop once and blurs once per screen instead
//    of once per pill/circle (5 on Home, 4-6 in a chat).
//  - Blur sigma is capped at [GlassChrome.maxSigma].
//  - List cards and icon tiles only use small-blur shadows.
// ---------------------------------------------------------------------------

/// Visual skin ("پوسته"): 0 Liquid Glass, 1 Minimal, 2 Neon.
/// Static so every widget follows without threading params everywhere;
/// driven by [AppSettings.skin].
class Skin {
  static int id = 0;
  static bool get minimal => id == 1;
  static bool get neon => id == 2;
  static bool get blur => id != 1;

  static const neonCyan = Color(0xFF00E5FF);
  static const neonMagenta = Color(0xFFFF2BD6);
  static const destructive = Color(0xFFFF3B30);

  static Color fg(bool dark) =>
      dark ? Colors.white : const Color(0xFF1C1C1E);
  static Color secondary(bool dark) =>
      dark ? const Color(0xFF98989F) : const Color(0xFF8A8A8E);
  static Color hairline(bool dark) => neon
      ? neonCyan.withValues(alpha: 0.18)
      : (dark ? const Color(0x33FFFFFF) : const Color(0x1F3C3C43));

  // ---- Cards (scrolling content: solid, never blurred) ----
  static Color cardFill(bool dark) => switch (id) {
        1 => dark ? const Color(0xFF1C1C1E) : Colors.white,
        2 => const Color(0xFF141733).withValues(alpha: 0.86),
        _ => dark
            ? const Color(0xFF1C1C1E).withValues(alpha: 0.80)
            : Colors.white.withValues(alpha: 0.84),
      };
  static Border? cardBorder(bool dark) => switch (id) {
        1 => dark
            ? null
            : Border.all(color: const Color(0x0F000000), width: 0.6),
        2 => Border.all(color: neonCyan.withValues(alpha: 0.20), width: 0.8),
        _ => Border.all(
            color: Colors.white.withValues(alpha: dark ? 0.07 : 0.75),
            width: 0.8),
      };
  static List<BoxShadow> cardShadow(bool dark) => switch (id) {
        1 => dark
            ? const []
            : const [
                BoxShadow(
                    color: Color(0x0D000000),
                    blurRadius: 6,
                    offset: Offset(0, 1))
              ],
        // Cheap shadows: cards are list items, many on screen at once.
        2 => [
            BoxShadow(
                color: neonMagenta.withValues(alpha: 0.10),
                blurRadius: 5,
                offset: const Offset(0, 2))
          ],
        _ => dark
            ? const []
            : const [
                BoxShadow(
                    color: Color(0x0D000000),
                    blurRadius: 4,
                    offset: Offset(0, 1))
              ],
      };


  // ---- Chrome (fixed: header buttons, dock, popups, send bar) ----
  static Color chromeFill(bool dark) => switch (id) {
        1 => dark ? const Color(0xFF2C2C2E) : Colors.white,
        2 => const Color(0xFF0B0E24).withValues(alpha: 0.58),
        _ => dark
            ? const Color(0xFF2C2C2E).withValues(alpha: 0.58)
            : Colors.white.withValues(alpha: 0.70),
      };
  static Color popupFill(bool dark) => switch (id) {
        1 => dark ? const Color(0xFF2C2C2E) : Colors.white,
        2 => const Color(0xFF0E1230).withValues(alpha: 0.78),
        _ => dark
            ? const Color(0xFF2C2C2E).withValues(alpha: 0.74)
            : Colors.white.withValues(alpha: 0.72),
      };
  static Color chromeBorder(bool dark) => switch (id) {
        1 => dark ? const Color(0x22FFFFFF) : const Color(0x14000000),
        2 => neonCyan.withValues(alpha: 0.45),
        _ => Colors.white.withValues(alpha: dark ? 0.14 : 0.85),
      };
  static List<BoxShadow> chromeShadow(bool dark) => switch (id) {
        1 => [
            BoxShadow(
                color: Colors.black.withValues(alpha: dark ? 0.4 : 0.10),
                blurRadius: 12,
                offset: const Offset(0, 3))
          ],
        2 => [
            BoxShadow(
                color: neonCyan.withValues(alpha: 0.20), blurRadius: 18)
          ],
        _ => [
            BoxShadow(
                color: Colors.black.withValues(alpha: dark ? 0.26 : 0.06),
                blurRadius: 12,
                offset: const Offset(0, 3))
          ],
      };
  static Color chromeIcon(bool dark) =>
      neon ? neonCyan : fg(dark).withValues(alpha: 0.88);

  // ---- Bubbles ----
  static Color receivedBubble(bool dark) => switch (id) {
        2 => const Color(0xFF1D2142),
        _ => dark ? const Color(0xFF262628) : const Color(0xFFE9E9EB),
      };
  static Gradient? mineGradient() => neon
      ? const LinearGradient(
          begin: AlignmentDirectional.topStart,
          end: AlignmentDirectional.bottomEnd,
          colors: [Color(0xFF00B8D4), Color(0xFFC51BD6)])
      : null;
}

/// One scroll feel everywhere: iOS bounce, no Android glow / stretch
/// (the stretch effect + blur was part of the pull-down flicker).
class NeonScrollBehavior extends MaterialScrollBehavior {
  const NeonScrollBehavior();
  @override
  Widget buildOverscrollIndicator(
          BuildContext context, Widget child, ScrollableDetails details) =>
      child;
  @override
  ScrollPhysics getScrollPhysics(BuildContext context) =>
      const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics());
}

// ---------------------------------------------------------------------------
// Wallpapers
// ---------------------------------------------------------------------------

class Wallpaper extends StatelessWidget {
  final AppSettings s;
  /// A conversation's address: paints that chat's own wallpaper when it
  /// has one, otherwise the app wallpaper.
  final String? chat;
  const Wallpaper({super.key, required this.s, this.chat});

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    // Narrow MediaQuery dependencies: keyboard insets must not rebuild it.
    final width = MediaQuery.sizeOf(context).width;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return RepaintBoundary(
      child: preset(chat == null ? s.wallpaper : s.wallpaperFor(chat!), dark,
          accent: s.accent,
          path: chat == null ? s.wallpaperPath : s.wallpaperPathFor(chat!),
          cacheWidth: (width * dpr).round()),
    );
  }

  /// Paints one wallpaper preset; also used by the Settings previews.
  static Widget preset(String id, bool dark,
      {Color accent = const Color(0xFF0A84FF),
      String path = '',
      int? cacheWidth}) {
    // The Neon skin always runs dark, so 'white' / 'grey' paint their
    // dark counterparts (black / graphite) there.
    switch (id) {
      case 'custom':
        if (path.isEmpty) return _ios26(dark);
        return Stack(
          fit: StackFit.expand,
          children: [
            Image.file(
              io.File(path),
              fit: BoxFit.cover,
              gaplessPlayback: true,
              cacheWidth: cacheWidth,
              errorBuilder: (_, __, ___) => _ios26(dark),
            ),
            // Light scrim keeps text readable on busy photos.
            ColoredBox(
                color: dark
                    ? Colors.black.withValues(alpha: 0.35)
                    : Colors.white.withValues(alpha: 0.18)),
          ],
        );
      case 'white':
        return ColoredBox(
            color: dark ? const Color(0xFF000000) : Colors.white);
      case 'grey':
        return ColoredBox(
            color: dark ? const Color(0xFF1C1C1E) : const Color(0xFFF2F2F7));
      case 'dark':
        return const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFF000000), Color(0xFF101014)],
            ),
          ),
        );
      case 'aurora':
        return _aurora(dark || Skin.neon, accent);
      default:
        return _ios26(dark);
    }
  }

  /// iOS 26 Messages: very light pale sky-blue melting into mint.
  static Widget _ios26(bool dark) => DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: dark
                ? const [Color(0xFF0A1220), Color(0xFF0B1620), Color(0xFF0C1C1A)]
                : const [Color(0xFFDCEBFA), Color(0xFFEEF5FB), Color(0xFFE2F3EA)],
            stops: const [0, 0.55, 1],
          ),
        ),
      );

  /// Static aurora: base gradient + 4 soft colour blobs painted in ONE
  /// CustomPaint (no animation, repaints only when the colours change; the
  /// enclosing RepaintBoundary lets the engine cache it).
  static Widget _aurora(bool dark, Color accent) {
    return CustomPaint(
      painter: _AuroraPainter(
        dark: dark,
        c1: (Skin.neon ? Skin.neonCyan : accent).withValues(alpha: 0.40),
        c2: (Skin.neon ? Skin.neonMagenta : const Color(0xFFBF5AF2))
            .withValues(alpha: dark ? 0.38 : 0.35),
        c3: const Color(0xFFFF375F).withValues(alpha: dark ? 0.28 : 0.30),
        c4: const Color(0xFF30D158).withValues(alpha: dark ? 0.24 : 0.26),
      ),
      child: const SizedBox.expand(),
    );
  }
}

/// One wallpaper choice: a 62x100 preview with its label; used by the
/// per-conversation wallpaper sheet.
class WallpaperTile extends StatelessWidget {
  final AppSettings s;
  final bool dark;
  final String label;
  final bool selected;
  final Widget? preview;
  final IconData? icon;
  final VoidCallback onTap;
  const WallpaperTile(
      {super.key,
      required this.s,
      required this.dark,
      required this.label,
      required this.selected,
      required this.onTap,
      this.preview,
      this.icon});

  @override
  Widget build(BuildContext context) {
    final hasPreview = preview != null;
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 10),
      child: Semantics(
        button: true,
        selected: selected,
        label: label,
        child: GestureDetector(
          onTap: onTap,
          child: Column(
            children: [
              Container(
                width: 62,
                height: 100,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                      color: selected ? s.accent : Skin.hairline(dark),
                      width: selected ? 2.4 : 1),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ColoredBox(color: Skin.cardFill(dark)),
                      if (hasPreview) RepaintBoundary(child: preview!),
                      if (icon != null)
                        Center(
                          child: Icon(icon,
                              color: hasPreview
                                  ? Colors.white
                                  : Skin.secondary(dark),
                              shadows: hasPreview
                                  ? const [
                                      Shadow(
                                          color: Colors.black54,
                                          blurRadius: 6)
                                    ]
                                  : null),
                        ),
                      if (selected)
                        Align(
                          alignment: Alignment.bottomCenter,
                          child: Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: Container(
                              width: 20,
                              height: 20,
                              decoration: BoxDecoration(
                                  color: s.accent, shape: BoxShape.circle),
                              child: const Icon(Icons.check_rounded,
                                  size: 14, color: Colors.white),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 6),
              SizedBox(
                width: 66,
                child: Text(label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        color: selected ? s.accent : Skin.secondary(dark),
                        fontSize: 11.5,
                        fontWeight:
                            selected ? FontWeight.w800 : FontWeight.w600)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AuroraPainter extends CustomPainter {
  final bool dark;
  final Color c1, c2, c3, c4;
  const _AuroraPainter(
      {required this.dark,
      required this.c1,
      required this.c2,
      required this.c3,
      required this.c4});

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final colors = dark
        ? const [Color(0xFF070A1F), Color(0xFF160B33), Color(0xFF04202C)]
        : const [Color(0xFFDCEBFF), Color(0xFFF3E8FF), Color(0xFFFFE9F2)];
    canvas.drawRect(
        rect,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: colors,
          ).createShader(rect));
    void blob(Alignment a, double d, Color c) {
      // Same placement as the old Align(alignment) + d x d circle.
      final cx = (size.width - d) / 2 * (1 + a.x) + d / 2;
      final cy = (size.height - d) / 2 * (1 + a.y) + d / 2;
      final r = Rect.fromCircle(center: Offset(cx, cy), radius: d / 2);
      canvas.drawOval(
          r,
          Paint()
            ..shader = RadialGradient(colors: [c, c.withValues(alpha: 0)])
                .createShader(r));
    }

    blob(const Alignment(-1.1, -0.85), 340, c1);
    blob(const Alignment(1.15, -0.35), 300, c2);
    blob(const Alignment(0.9, 0.95), 360, c3);
    blob(const Alignment(-1.0, 0.75), 280, c4);
  }

  @override
  bool shouldRepaint(_AuroraPainter old) =>
      old.dark != dark ||
      old.c1 != c1 ||
      old.c2 != c2 ||
      old.c3 != c3 ||
      old.c4 != c4;
}

/// Wrap a screen body in this so every [GlassChrome] on it shares one
/// backdrop capture + blur pass (BackdropGroup / BackdropFilter.grouped).
/// Use one per route: chrome of different routes must not share a group
/// (during a push transition the lower route's capture would be reused).
class GlassScope extends StatelessWidget {
  final Widget child;
  const GlassScope({super.key, required this.child});
  @override
  Widget build(BuildContext context) => BackdropGroup(child: child);
}

// ---------------------------------------------------------------------------
// Surfaces
// ---------------------------------------------------------------------------

/// Card surface for anything that scrolls (thread rows, settings groups,
/// trash items...). Solid semi-opaque fill + soft shadow — NO blur.
/// (Name kept from the original glass card so all call sites still work.)
class Glass extends StatelessWidget {
  final Widget child;
  final double radius;
  final double intensity; // kept for API compatibility
  final EdgeInsetsGeometry padding;
  final bool dark;

  const Glass({
    super.key,
    required this.child,
    required this.dark,
    this.radius = 22,
    this.intensity = 0.75,
    this.padding = EdgeInsets.zero,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: Skin.cardFill(dark),
        borderRadius: BorderRadius.circular(radius),
        border: Skin.cardBorder(dark),
        boxShadow: Skin.cardShadow(dark),
      ),
      child: child,
    );
  }
}

/// 3D "liquid glass" for FIXED chrome only: header buttons and pills, the
/// bottom dock, the send bar and the attachment panel. Never used inside
/// scrolling lists (that was the 1.1.0 flicker). Layers, back to front:
///  - soft outer drop shadow (+ a tight contact shadow)
///  - backdrop blur with a slight saturation boost
///  - light translucent fill (top a bit brighter than bottom)
///  - inner soft shadow along the lower edge + inner glow along the rim
///  - gloss sheen over the top half
///  - bright specular rim: strong top-left highlight fading to a faint
///    bottom-right reflection (drawn above the content, 1px)
/// The Minimal skin draws it flat (no blur); Neon uses dark glass with a
/// cyan→magenta rim.
class GlassChrome extends StatelessWidget {
  final Widget child;
  final bool dark;
  final double radius;
  final double intensity;
  final EdgeInsetsGeometry padding;
  final Color? fill;
  final double? sigma;
  /// false: same 3D glass look without its own BackdropFilter (tiles that
  /// already sit on a blurred glass panel).
  final bool backdrop;

  const GlassChrome({
    super.key,
    required this.child,
    required this.dark,
    this.radius = 999,
    this.intensity = 0.75,
    this.padding = EdgeInsets.zero,
    this.fill,
    this.sigma,
    this.backdrop = true,
  });

  /// Blur cap: beyond ~24 the extra blur is barely visible but the cost
  /// (kernel size) keeps growing.
  static const double maxSigma = 24;

  static ui.ImageFilter? _cachedFilter;
  static double _cachedSigma = -1, _cachedSat = -1;

  /// One filter object per (sigma, saturation): identical filters are what
  /// lets the BackdropGroup collapse all chrome into one blur pass.
  static ui.ImageFilter filterFor(double sigma, double sat) {
    if (_cachedFilter != null && sigma == _cachedSigma && sat == _cachedSat) {
      return _cachedFilter!;
    }
    _cachedSigma = sigma;
    _cachedSat = sat;
    return _cachedFilter = ui.ImageFilter.compose(
      outer: _saturate(sat),
      inner: ui.ImageFilter.blur(
          sigmaX: sigma, sigmaY: sigma, tileMode: TileMode.mirror),
    );
  }

  static ui.ColorFilter _saturate(double v) {
    const lr = 0.2126, lg = 0.7152, lb = 0.0722;
    final sr = (1 - v) * lr, sg = (1 - v) * lg, sb = (1 - v) * lb;
    return ui.ColorFilter.matrix(<double>[
      sr + v, sg, sb, 0, 0, //
      sr, sg + v, sb, 0, 0, //
      sr, sg, sb + v, 0, 0, //
      0, 0, 0, 1, 0,
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final border = BorderRadius.circular(radius);
    if (!Skin.blur) {
      // Minimal: flat, opaque, no blur.
      return RepaintBoundary(
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            color: fill ?? Skin.chromeFill(dark),
            borderRadius: border,
            border: Border.all(color: Skin.chromeBorder(dark), width: 0.8),
            boxShadow: Skin.chromeShadow(dark),
          ),
          child: child,
        ),
      );
    }
    // ~22 at the default 0.75, never above maxSigma.
    final sg = (sigma ?? (10 + intensity * 16)).clamp(0.0, maxSigma);
    final sat = 1.0 + 0.5 * intensity;
    final painted = CustomPaint(
          painter: _LiquidGlassPainter(
              radius: radius,
              dark: dark,
              neon: Skin.neon,
              tint: fill,
              intensity: intensity),
          foregroundPainter: _LiquidRimPainter(
              radius: radius,
              dark: dark,
              neon: Skin.neon,
              tinted: fill != null),
          child: Padding(padding: padding, child: child),
        );
    final body = !backdrop
        ? ClipRRect(borderRadius: border, child: painted)
        : ClipRRect(
      borderRadius: border,
      // .grouped: shares the backdrop of the nearest GlassScope; outside
      // one (popups, sheets) it behaves like a plain BackdropFilter.
      child: BackdropFilter.grouped(
        filter: filterFor(sg, sat),
        child: painted,
      ),
    );
    return RepaintBoundary(
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: border,
          boxShadow: [
            ...Skin.chromeShadow(dark),
            BoxShadow(
                color: Colors.black.withValues(alpha: dark ? 0.30 : 0.07),
                blurRadius: 3,
                offset: const Offset(0, 1)),
          ],
        ),
        child: body,
      ),
    );
  }
}

RRect _rrectOf(Size size, double radius) {
  final r = radius.clamp(0.0, size.shortestSide / 2);
  return RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(r));
}

class _LiquidGlassPainter extends CustomPainter {
  final double radius;
  final bool dark;
  final bool neon;
  final Color? tint;
  final double intensity;
  _LiquidGlassPainter(
      {required this.radius,
      required this.dark,
      required this.neon,
      required this.tint,
      required this.intensity});

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rr = _rrectOf(size, radius);
    final rect = Offset.zero & size;
    canvas.save();
    canvas.clipRRect(rr);

    // 1. Translucent fill.
    final List<Color> fillColors;
    if (tint != null) {
      final a = tint!.a;
      fillColors = [
        Color.lerp(tint!, Colors.white, 0.18)!.withValues(alpha: a * 0.92),
        tint!.withValues(alpha: a * 0.86),
      ];
    } else if (neon) {
      fillColors = [
        const Color(0xFF1A1F48).withValues(alpha: 0.44),
        const Color(0xFF0B0E24).withValues(alpha: 0.52),
      ];
    } else if (dark) {
      fillColors = [
        const Color(0xFF3A3A3E).withValues(alpha: 0.34),
        const Color(0xFF1C1C1E).withValues(alpha: 0.42),
      ];
    } else {
      // ~35% at the top, ~25% at the bottom (default intensity); the
      // stronger blur + saturation behind keeps text readable.
      final k = 0.85 + 0.15 * (1 - intensity);
      fillColors = [
        Colors.white.withValues(alpha: 0.38 * k),
        Colors.white.withValues(alpha: 0.27 * k),
      ];
    }
    canvas.drawRect(
        rect,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: fillColors,
          ).createShader(rect));

    // 2. Inner soft shadow along the lower edge (depth).
    final outer = Path()..addRect(rect.inflate(24));
    final shifted = Path()..addRRect(rr.shift(const Offset(0, -2.5)));
    canvas.drawPath(
        Path.combine(PathOperation.difference, outer, shifted),
        Paint()
          ..color = Colors.black
              .withValues(alpha: neon ? 0.35 : (dark ? 0.32 : 0.07))
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5));

    // 3. Inner glow just inside the rim.
    canvas.drawRRect(
        rr.deflate(1.2),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..color = (neon ? Skin.neonCyan : Colors.white)
              .withValues(alpha: neon ? 0.12 : (dark ? 0.12 : 0.55))
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3));

    // 3b. Refraction-ish edge: a thin band inside the rim where the
    // backdrop looks bent — bright on the lit top-left, a faint cyan /
    // pink dispersion towards the bottom-right, clear in the middle.
    canvas.drawRRect(
        rr.deflate(3),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: neon
                ? [
                    Skin.neonCyan.withValues(alpha: 0.16),
                    Colors.transparent,
                    Colors.transparent,
                    Skin.neonMagenta.withValues(alpha: 0.14),
                  ]
                : [
                    Colors.white.withValues(alpha: dark ? 0.14 : 0.40),
                    Colors.white.withValues(alpha: 0),
                    const Color(0xFF7FE7FF).withValues(alpha: dark ? 0.05 : 0.10),
                    const Color(0xFFFFB3E6).withValues(alpha: dark ? 0.08 : 0.16),
                  ],
            stops: const [0.0, 0.35, 0.75, 1.0],
          ).createShader(rect));

    // 4. Gloss sheen over the top half.
    final sheenRect = Rect.fromLTWH(
        size.width * 0.04, 0.8, size.width * 0.92, size.height * 0.52);
    final sheen = RRect.fromRectAndCorners(sheenRect,
        topLeft: rr.tlRadius,
        topRight: rr.trRadius,
        bottomLeft: Radius.elliptical(sheenRect.width / 2, sheenRect.height * 0.5),
        bottomRight:
            Radius.elliptical(sheenRect.width / 2, sheenRect.height * 0.5))
        .scaleRadii();
    canvas.drawRRect(
        sheen,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Colors.white.withValues(alpha: neon ? 0.12 : (dark ? 0.16 : 0.55)),
              Colors.white.withValues(alpha: 0),
            ],
          ).createShader(sheenRect));
    canvas.restore();
  }

  @override
  bool shouldRepaint(_LiquidGlassPainter old) =>
      old.radius != radius ||
      old.dark != dark ||
      old.neon != neon ||
      old.tint != tint ||
      old.intensity != intensity;
}

class _LiquidRimPainter extends CustomPainter {
  final double radius;
  final bool dark;
  final bool neon;
  final bool tinted;
  _LiquidRimPainter(
      {required this.radius,
      required this.dark,
      required this.neon,
      this.tinted = false});

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rr = _rrectOf(size, radius).deflate(0.6);
    final rect = Offset.zero & size;
    final colors = neon
        ? [
            Skin.neonCyan.withValues(alpha: 0.85),
            Skin.neonCyan.withValues(alpha: 0.22),
            Skin.neonMagenta.withValues(alpha: 0.14),
            Skin.neonMagenta.withValues(alpha: 0.55),
          ]
        : dark
            ? [
                Colors.white.withValues(alpha: 0.70),
                Colors.white.withValues(alpha: 0.16),
                Colors.white.withValues(alpha: 0.05),
                Colors.white.withValues(alpha: 0.30),
              ]
            : [
                Colors.white.withValues(alpha: 1.0),
                Colors.white.withValues(alpha: 0.55),
                Colors.white.withValues(alpha: 0.18),
                Colors.white.withValues(alpha: 0.70),
              ];
    canvas.drawRRect(
        rr,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.3
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: colors,
            stops: const [0.0, 0.38, 0.72, 1.0],
          ).createShader(rect));
    // Specular highlight: a short bright streak along the top edge.
    if (!tinted && size.width > 24) {
      final w = size.width;
      final hl = Rect.fromLTWH(w * 0.12, 0, w * 0.76, 2.4);
      canvas.save();
      canvas.clipRRect(_rrectOf(size, radius));
      canvas.drawRRect(
          RRect.fromRectAndRadius(hl.shift(const Offset(0, 0.9)),
              const Radius.circular(2)),
          Paint()
            ..shader = LinearGradient(
              colors: [
                Colors.white.withValues(alpha: 0),
                Colors.white.withValues(alpha: neon ? 0.35 : (dark ? 0.45 : 0.95)),
                Colors.white.withValues(alpha: 0),
              ],
              stops: const [0.0, 0.35, 1.0],
            ).createShader(hl));
      canvas.restore();
    }
    if (!dark && !neon) {
      // Faint dark hairline outside the bright rim so the pill reads on
      // white wallpapers too.
      canvas.drawRRect(
          _rrectOf(size, radius),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 0.5
            ..color = Colors.black.withValues(alpha: 0.06));
    }
  }

  @override
  bool shouldRepaint(_LiquidRimPainter old) =>
      old.radius != radius ||
      old.dark != dark ||
      old.neon != neon ||
      old.tinted != tinted;
}

/// Fades the edges of a scrolling list that runs edge-to-edge behind the
/// floating glass header and docks, so text under the glass stays
/// readable. [top]/[bottom] are the heights of the chrome bands.
///
/// 1.3.6: the mask shader is built once per size instead of on every
/// scroll frame (the ShaderMask's callback runs on each repaint).
class EdgeFade extends StatefulWidget {
  final Widget child;
  final double top;
  final double bottom;
  const EdgeFade(
      {super.key, required this.child, required this.top, required this.bottom});

  @override
  State<EdgeFade> createState() => _EdgeFadeState();
}

class _EdgeFadeState extends State<EdgeFade> {
  Rect? _rect;
  List<double>? _stops;
  Shader? _shader;

  Shader _shaderFor(Rect rect, List<double> stops) {
    if (_shader != null && rect == _rect && _sameDoubles(stops, _stops)) {
      return _shader!;
    }
    _rect = rect;
    _stops = stops;
    return _shader = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: const [
        Color(0x33000000),
        Color(0x8C000000),
        Color(0xFF000000),
        Color(0xFF000000),
        Color(0x99000000),
        Color(0x40000000),
      ],
      stops: stops,
    ).createShader(rect);
  }

  @override
  Widget build(BuildContext context) {
    final top = widget.top, bottom = widget.bottom, child = widget.child;
    if (Skin.minimal) return child;
    return LayoutBuilder(builder: (context, c) {
      final h = c.maxHeight;
      if (!h.isFinite || h <= 0 || top + bottom >= h) return child;
      final t1 = (top * 0.55 / h).clamp(0.0, 1.0);
      final t2 = ((top + 6) / h).clamp(0.0, 1.0);
      final b1 = (1 - (bottom + 6) / h).clamp(t2, 1.0);
      final b2 = (1 - bottom * 0.45 / h).clamp(b1, 1.0);
      final stops = [0.0, t1, t2, b1, b2, 1.0];
      return ShaderMask(
        blendMode: BlendMode.dstIn,
        shaderCallback: (rect) => _shaderFor(rect, stops),
        child: child,
      );
    });
  }
}

bool _sameDoubles(List<double>? a, List<double>? b) {
  if (identical(a, b)) return true;
  if (a == null || b == null || a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// Reports its child's size after layout (used to pad lists that scroll
/// behind a send bar of changing height).
class MeasureSize extends StatefulWidget {
  final Widget child;
  final ValueChanged<Size> onChange;
  const MeasureSize({super.key, required this.child, required this.onChange});
  @override
  State<MeasureSize> createState() => _MeasureSizeState();
}

class _MeasureSizeState extends State<MeasureSize> {
  Size? _last;
  @override
  Widget build(BuildContext context) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final box = context.findRenderObject();
      if (box is RenderBox && box.hasSize && box.size != _last) {
        _last = box.size;
        widget.onChange(box.size);
      }
    });
    return widget.child;
  }
}

/// Press-down scale feedback, the one micro-interaction every glass
/// control shares (header and dock buttons, title pills, attachment
/// tiles, the send button).
///
/// 1.3.6: driven by an AnimationController + ScaleTransition, so a press
/// never rebuilds the control (1.3.5 called setState twice per tap and
/// rebuilt the glass subtree). Presses in fast ([NeonMotion.pressIn]),
/// releases a little slower ([NeonMotion.pressOut]) with a strong
/// ease-out, scale [NeonMotion.pressScale]. No scale with reduce motion.
class Pressable extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final String? semanticLabel;
  final bool enabled;
  const Pressable(
      {super.key,
      required this.child,
      this.onTap,
      this.onLongPress,
      this.semanticLabel,
      this.enabled = true});
  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
      vsync: this,
      duration: NeonMotion.pressIn,
      reverseDuration: NeonMotion.pressOut);
  late final Animation<double> _scale = Tween<double>(
          begin: 1, end: NeonMotion.pressScale)
      .animate(CurvedAnimation(
          parent: _c, curve: NeonMotion.easeOut, reverseCurve: NeonMotion.easeOut));

  bool get _active => widget.onTap != null || widget.onLongPress != null;

  void _down() {
    if (!_active || NeonMotion.reduced(context)) return;
    _c.forward();
  }

  void _up() {
    if (_c.value == 0 && !_c.isAnimating) return;
    _c.reverse();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      enabled: widget.enabled,
      label: widget.semanticLabel,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => _down(),
        onTapUp: (_) => _up(),
        onTapCancel: _up,
        onTap: widget.onTap,
        onLongPress: widget.onLongPress == null
            ? null
            : () {
                _up();
                widget.onLongPress!();
              },
        child: ScaleTransition(scale: _scale, child: widget.child),
      ),
    );
  }
}

/// iOS 26 round glass button (header Settings / Filter, back, send bar +).
class GlassCircleButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onTap;
  final bool dark;
  final double intensity;
  final double size;
  final double? iconSize;
  final Color? iconColor;
  final Color? fill;
  final String? tooltip;
  final bool badge;

  const GlassCircleButton({
    super.key,
    required this.icon,
    required this.dark,
    this.onTap,
    this.intensity = 0.75,
    this.size = 44,
    this.iconSize,
    this.iconColor,
    this.fill,
    this.tooltip,
    this.badge = false,
  });

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      semanticLabel: tooltip,
      child: SizedBox(
        width: size,
        height: size,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              child: GlassChrome(
                dark: dark,
                intensity: intensity,
                radius: size / 2,
                fill: fill,
                child: Center(
                  child: Icon(icon,
                      size: iconSize ?? size * 0.46,
                      color: iconColor ?? Skin.chromeIcon(dark)),
                ),
              ),
            ),
            if (badge)
              PositionedDirectional(
                end: 1,
                top: 1,
                child: Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: Skin.destructive,
                    shape: BoxShape.circle,
                    border: Border.all(
                        color: dark ? Colors.black : Colors.white, width: 1.4),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Header for pushed pages: glass back button (mirrors in RTL), centered
/// title, optional trailing glass buttons.
class NeonHeader extends StatelessWidget {
  final AppSettings s;
  final String title;
  final String? subtitle;
  final Widget? leading;
  final List<Widget> actions;
  final bool showBack;
  final Widget? titleWidget;
  const NeonHeader({
    super.key,
    required this.s,
    required this.title,
    this.subtitle,
    this.leading,
    this.actions = const [],
    this.showBack = true,
    this.titleWidget,
  });

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final fg = Skin.fg(dark);
    final side = 8.0 + 52.0 * (actions.length > 1 ? actions.length : 1);
    final lead = leading ??
        (showBack
            ? GlassCircleButton(
                icon: Icons.arrow_back_ios_new_rounded, // auto-mirrors in RTL
                iconSize: 19,
                dark: dark,
                intensity: s.glass,
                tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                onTap: () => Navigator.of(context).maybePop(),
              )
            : const SizedBox(width: 44));
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 6, 14, 6),
      child: SizedBox(
        height: 48,
        child: Stack(
          children: [
            Positioned.fill(
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: side),
                child: Center(
                  child: titleWidget ??
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  color: fg,
                                  fontSize: 17,
                                  fontWeight: FontWeight.w800)),
                          if (subtitle != null && subtitle!.isNotEmpty)
                            Text(subtitle!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    color: Skin.secondary(dark),
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600)),
                        ],
                      ),
                ),
              ),
            ),
            Align(alignment: AlignmentDirectional.centerStart, child: lead),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var i = 0; i < actions.length; i++) ...[
                    if (i > 0) const SizedBox(width: 8),
                    actions[i],
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A pushed page: wallpaper + [NeonHeader] + body. Rebuilds whenever the
/// settings change so sub-settings pages stay live.
class NeonPage extends StatelessWidget {
  final AppSettings s;
  final String title;
  final String? subtitle;
  final List<Widget> Function(BuildContext context, bool dark)? actions;
  final Widget Function(BuildContext context, bool dark) builder;
  const NeonPage({
    super.key,
    required this.s,
    required this.title,
    required this.builder,
    this.subtitle,
    this.actions,
  });

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: s,
      builder: (context, _) {
        final dark = Theme.of(context).brightness == Brightness.dark;
        return Scaffold(
          body: GlassScope(child: Stack(
            children: [
              Positioned.fill(child: Wallpaper(s: s)),
              SafeArea(
                bottom: false,
                child: Column(
                  children: [
                    NeonHeader(
                      s: s,
                      title: title,
                      subtitle: subtitle,
                      actions: actions?.call(context, dark) ?? const [],
                    ),
                    Expanded(child: builder(context, dark)),
                  ],
                ),
              ),
            ],
          )),
        );
      },
    );
  }
}

/// Direction of the first strong character (Persian/Arabic -> RTL,
/// Latin -> LTR); null when the text has none (digits, emoji...).
TextDirection? textDirOf(String text) {
  for (final r in text.runes) {
    if ((r >= 0x0590 && r <= 0x08FF) ||
        (r >= 0xFB1D && r <= 0xFDFF) ||
        (r >= 0xFE70 && r <= 0xFEFF)) {
      return TextDirection.rtl;
    }
    if ((r >= 0x41 && r <= 0x5A) ||
        (r >= 0x61 && r <= 0x7A) ||
        (r >= 0xC0 && r <= 0x24F) ||
        (r >= 0x0370 && r <= 0x052F)) {
      return TextDirection.ltr;
    }
  }
  return null;
}

/// Bidi-safe direction for a name / number: phone numbers and short
/// codes ("+98912…") stay LTR inside RTL layouts.
TextDirection nameDirOf(String text) =>
    textDirOf(text) ?? TextDirection.ltr;

/// TextAlign that pins text to the layout's start edge regardless of the
/// text's own direction (so an LTR number sits on the right in RTL).
TextAlign layoutStart(BuildContext context) =>
    Directionality.of(context) == TextDirection.rtl
        ? TextAlign.right
        : TextAlign.left;

/// Grey centered placeholder for empty lists.
Widget emptyState(IconData icon, String text, bool dark) {
  return Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 46, color: Skin.secondary(dark).withValues(alpha: 0.7)),
          const SizedBox(height: 12),
          Text(text,
              textAlign: TextAlign.center,
              style: TextStyle(
                  color: Skin.secondary(dark),
                  fontSize: 15,
                  fontWeight: FontWeight.w600)),
        ],
      ),
    ),
  );
}

/// Avatar: gradient initial for named senders, iOS-style grey person
/// silhouette for number-only senders.
class Avatar extends StatelessWidget {
  final String initials;
  final List<Color> colors;
  final double size;
  final bool person;
  const Avatar({
    super.key,
    required this.initials,
    required this.colors,
    this.size = 50,
    this.person = false,
  });

  @override
  Widget build(BuildContext context) {
    if (person) {
      return Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: Skin.neon
                ? const [Color(0xFF3A3F7A), Color(0xFF23264D)]
                : const [Color(0xFFA5ABC4), Color(0xFF7D85A6)],
          ),
        ),
        child: Icon(Icons.person_rounded,
            color: Colors.white.withValues(alpha: 0.95), size: size * 0.62),
      );
    }
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: colors),
      ),
      child: Text(initials,
          style: TextStyle(
              color: Colors.white,
              fontSize: size * 0.40,
              fontWeight: FontWeight.w800)),
    );
  }
}

void _toast(BuildContext context, String text) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(text),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(milliseconds: 1800),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        margin: const EdgeInsets.fromLTRB(24, 0, 24, 96),
      ),
    );
}

// ---------------------------------------------------------------------------
// Compact glass popup menu (iOS 26 style). One style for every menu in the
// app: the home filter menu, long-press thread / message / contact menus,
// pickers (language, SIM, font...).
// ---------------------------------------------------------------------------

class GlassMenuItem {
  final IconData? icon;
  final List<Color>? colors; // legacy tint, unused by the compact style
  final String label;
  final bool destructive;
  final VoidCallback onTap;
  final bool checked;
  final String? trailing;
  final String? section; // small grey header drawn above this item
  final bool dividerBefore;
  const GlassMenuItem({
    this.icon,
    this.colors,
    required this.label,
    this.destructive = false,
    required this.onTap,
    this.checked = false,
    this.trailing,
    this.section,
    this.dividerBefore = false,
  });
}

/// Rect of the widget behind [key] in global coordinates (menu anchor).
Rect? rectOf(GlobalKey key) {
  final box = key.currentContext?.findRenderObject();
  if (box is! RenderBox || !box.hasSize) return null;
  return box.localToGlobal(Offset.zero) & box.size;
}

/// Shows the compact glass popup. [anchor] is a widget rect (e.g. the
/// header filter button); without it the menu opens at the last touch.
Future<void> showGlassMenu(BuildContext context, AppSettings s,
    {String? title, required List<GlassMenuItem> items, Rect? anchor}) {
  final size = MediaQuery.sizeOf(context);
  final point = lastPointerDown ?? size.center(Offset.zero);
  final rect = anchor ?? Rect.fromCenter(center: point, width: 2, height: 2);
  return Navigator.of(context).push(_GlassPopupRoute(
    s: s,
    anchor: rect,
    title: title,
    items: items,
    barrierLabel:
        MaterialLocalizations.of(context).modalBarrierDismissLabel,
  ));
}

class _GlassPopupRoute extends PopupRoute<void> {
  final AppSettings s;
  final Rect anchor;
  final String? title;
  final List<GlassMenuItem> items;
  _GlassPopupRoute({
    required this.s,
    required this.anchor,
    required this.items,
    required this.barrierLabel,
    this.title,
  });

  @override
  final String barrierLabel;
  @override
  Color? get barrierColor => Colors.black.withValues(alpha: 0.06);
  @override
  bool get barrierDismissible => true;
  @override
  Duration get transitionDuration => NeonMotion.popupIn;
  @override
  Duration get reverseTransitionDuration => NeonMotion.popupOut;

  @override
  Widget buildPage(BuildContext context, Animation<double> animation,
      Animation<double> secondaryAnimation) {
    final mq = MediaQuery.of(context);
    final screen = mq.size;
    final right = anchor.center.dx > screen.width / 2;
    final below = anchor.center.dy < screen.height * 0.58;
    // 1.3.6: grows from 0.9 at the anchor corner with a strong ease-out
    // (no overshoot: a menu that just appeared should not bounce), fades
    // in over the first half; closes faster than it opens. Reduce motion:
    // fade only.
    final reduced = NeonMotion.reduced(context);
    final curved = CurvedAnimation(
        parent: animation,
        curve: NeonMotion.easeOut,
        reverseCurve: Curves.easeOut);
    final fade = CurvedAnimation(
        parent: animation,
        curve: const Interval(0, 0.5, curve: Curves.easeOut),
        reverseCurve: Curves.easeOut);
    final body = RepaintBoundary(
        child: _GlassPopupBody(s: s, title: title, items: items));
    return CustomSingleChildLayout(
      delegate: _PopupLayout(anchor: anchor, padding: mq.padding + mq.viewInsets),
      child: FadeTransition(
        opacity: fade,
        child: reduced
            ? body
            : ScaleTransition(
                alignment: Alignment(right ? 1 : -1, below ? -1 : 1),
                scale: Tween<double>(begin: 0.9, end: 1).animate(curved),
                child: body,
              ),
      ),
    );
  }
}

class _PopupLayout extends SingleChildLayoutDelegate {
  final Rect anchor;
  final EdgeInsets padding;
  _PopupLayout({required this.anchor, required this.padding});

  static const double width = 244;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final w = width.clamp(0.0, constraints.maxWidth - 24).toDouble();
    return BoxConstraints(
      minWidth: w,
      maxWidth: w,
      maxHeight: (constraints.maxHeight - padding.vertical - 24)
          .clamp(80.0, double.infinity),
    );
  }

  @override
  Offset getPositionForChild(Size size, Size child) {
    final right = anchor.center.dx > size.width / 2;
    var x = right ? anchor.right - child.width : anchor.left;
    x = x.clamp(12.0, (size.width - child.width - 12).clamp(12.0, double.infinity)).toDouble();
    final top = padding.top + 8;
    final bottom = size.height - padding.bottom - 12;
    var y = anchor.bottom + 8;
    final preferBelow = anchor.center.dy < size.height * 0.58;
    if (!preferBelow || y + child.height > bottom) {
      final above = anchor.top - 8 - child.height;
      y = above >= top ? above : (bottom - child.height);
    }
    y = y.clamp(top, (bottom - child.height).clamp(top, double.infinity)).toDouble();
    return Offset(x, y);
  }

  @override
  bool shouldRelayout(_PopupLayout old) =>
      old.anchor != anchor || old.padding != padding;
}

class _GlassPopupBody extends StatelessWidget {
  final AppSettings s;
  final String? title;
  final List<GlassMenuItem> items;
  const _GlassPopupBody({required this.s, required this.items, this.title});

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final fg = Skin.fg(dark);
    final grey = Skin.secondary(dark);
    final hasChecks = items.any((i) => i.checked);
    Widget divider() => Container(
          height: 0.6,
          margin: const EdgeInsets.symmetric(vertical: 5, horizontal: 14),
          color: Skin.hairline(dark),
        );
    final children = <Widget>[];
    if (title != null && title!.isNotEmpty) {
      children.add(Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 2),
        child: Text(title!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
                color: grey, fontSize: 13, fontWeight: FontWeight.w700)),
      ));
      children.add(divider());
    }
    for (final item in items) {
      if (item.dividerBefore && children.isNotEmpty) children.add(divider());
      if (item.section != null) {
        children.add(Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 4, 16, 2),
          child: Text(item.section!,
              style: TextStyle(
                  color: grey, fontSize: 13, fontWeight: FontWeight.w600)),
        ));
      }
      final color = item.destructive ? Skin.destructive : fg;
      children.add(InkWell(
        onTap: () {
          Navigator.of(context).pop();
          item.onTap();
        },
        child: SizedBox(
          height: 44,
          child: Padding(
            padding: const EdgeInsetsDirectional.only(start: 12, end: 16),
            child: Row(
              children: [
                if (hasChecks)
                  SizedBox(
                    width: 24,
                    child: item.checked
                        ? Icon(Icons.check_rounded,
                            size: 18,
                            color: Skin.neon ? Skin.neonCyan : fg)
                        : null,
                  )
                else
                  const SizedBox(width: 4),
                if (item.icon != null) ...[
                  Icon(item.icon, size: 20, color: color.withValues(alpha: 0.9)),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: Text(item.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          color: color,
                          fontSize: 15.5,
                          fontWeight: FontWeight.w500)),
                ),
                if (item.trailing != null)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(start: 8),
                    child: Text(item.trailing!,
                        style: TextStyle(color: grey, fontSize: 14)),
                  ),
              ],
            ),
          ),
        ),
      ));
    }
    return GlassChrome(
      dark: dark,
      intensity: 0.75,
      sigma: GlassChrome.maxSigma,
      radius: 22,
      fill: Skin.popupFill(dark),
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Material(
        type: MaterialType.transparency,
        child: SingleChildScrollView(
          physics: const ClampingScrollPhysics(),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          ),
        ),
      ),
    );
  }
}

/// Compact glass alert (iOS style): title, body, Cancel | Confirm.
Future<bool> showGlassConfirm(BuildContext context, AppSettings s,
    {required String title, required String body}) async {
  final t = s.t;
  final result = await showGeneralDialog<bool>(
    context: context,
    barrierDismissible: true,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: Colors.black.withValues(alpha: 0.25),
    transitionDuration: NeonMotion.popupIn,
    pageBuilder: (dialogContext, _, __) {
      final dark = Theme.of(dialogContext).brightness == Brightness.dark;
      final fg = Skin.fg(dark);
      Widget button(String label, bool value, {bool bold = false}) =>
          Expanded(
            child: InkWell(
              onTap: () => Navigator.of(dialogContext).pop(value),
              child: SizedBox(
                height: 46,
                child: Center(
                  child: Text(label,
                      style: TextStyle(
                          color: value ? Skin.destructive : s.accent,
                          fontSize: 16,
                          fontWeight:
                              bold ? FontWeight.w700 : FontWeight.w500)),
                ),
              ),
            ),
          );
      return Center(
        child: SizedBox(
          width: 280,
          child: GlassChrome(
            dark: dark,
            radius: 22,
            sigma: GlassChrome.maxSigma,
            fill: Skin.popupFill(dark),
            child: Material(
              type: MaterialType.transparency,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 18, 18, 14),
                    child: Column(
                      children: [
                        Text(title,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                                color: fg,
                                fontSize: 16.5,
                                fontWeight: FontWeight.w800)),
                        const SizedBox(height: 6),
                        Text(body,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                                color: fg.withValues(alpha: 0.75),
                                fontSize: 13.5,
                                height: 1.5)),
                      ],
                    ),
                  ),
                  Container(height: 0.6, color: Skin.hairline(dark)),
                  Row(
                    children: [
                      button(t.cancel, false),
                      Container(
                          width: 0.6, height: 46, color: Skin.hairline(dark)),
                      button(t.confirm, true, bold: true),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
    transitionBuilder: (ctx, anim, __, child) => FadeTransition(
      opacity: CurvedAnimation(parent: anim, curve: Curves.easeOut),
      child: NeonMotion.reduced(ctx)
          ? child
          : ScaleTransition(
              scale: Tween<double>(begin: 1.06, end: 1).animate(
                  CurvedAnimation(parent: anim, curve: NeonMotion.easeOut)),
              child: child,
            ),
    ),
  );
  return result ?? false;
}

/// Bottom glass sheet used for longer content (select text, permission).
Future<T?> showGlassSheet<T>(BuildContext context,
    {required Widget Function(BuildContext sheetContext, bool dark) builder}) {
  return showModalBottomSheet<T>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    // iOS sheet curve, exits faster than it enters (1.3.6).
    sheetAnimationStyle: NeonMotion.reduced(context)
        ? AnimationStyle(
            duration: NeonMotion.reducedFade,
            reverseDuration: NeonMotion.reducedFade)
        : const AnimationStyle(
            duration: NeonMotion.sheetIn,
            reverseDuration: NeonMotion.sheetOut,
            curve: NeonMotion.drawer,
            reverseCurve: Curves.easeOut),
    builder: (sheetContext) {
      final dark = Theme.of(sheetContext).brightness == Brightness.dark;
      return SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          child: GlassChrome(
            dark: dark,
            radius: 28,
            sigma: GlassChrome.maxSigma,
            fill: Skin.popupFill(dark),
            child: Material(
              type: MaterialType.transparency,
              child: builder(sheetContext, dark),
            ),
          ),
        ),
      );
    },
  );
}

/// Harmonious gradient hues for the glass icon system. Every dock,
/// menu and sheet icon gets its own iOS-Settings-like colour pair.
class GlassPalette {
  static const blue = [Color(0xFF32ADE6), Color(0xFF0A84FF)];
  static const indigo = [Color(0xFF7D7AFF), Color(0xFF5E5CE6)];
  static const violet = [Color(0xFFDA8FFF), Color(0xFFBF5AF2)];
  static const pink = [Color(0xFFFF6482), Color(0xFFFF375F)];
  static const red = [Color(0xFFFF6961), Color(0xFFFF3B30)];
  static const orange = [Color(0xFFFFB340), Color(0xFFFF9500)];
  static const amber = [Color(0xFFFFD60A), Color(0xFFFF9F0A)];
  static const green = [Color(0xFF30DB5B), Color(0xFF28CD41)];
  static const teal = [Color(0xFF64D2FF), Color(0xFF30B0C7)];
  static const cyan = [Color(0xFF70D7FF), Color(0xFF32ADE6)];
  static const slate = [Color(0xFFAEAEB2), Color(0xFF636366)];
}

/// Modern glass icon tile with FIVE selectable themes (Saeed picked
/// model 5, pastel soft, as the default; all five live in
/// Personalization):
///  0 = model 1 liquid-glass 3D glossy gradient + coloured glow
///  1 = model 2 frosted minimal: white frosted circle, thin glyph
///  2 = model 3 neon glow: dark tile, neon outline + glowing glyph
///  3 = model 4 iOS 26 clear glass: transparent, white rim-light glyph
///  4 = model 5 pastel soft: pastel squircle, chunky coloured glyph
class GlassIcon extends StatelessWidget {
  /// Current theme/scale, driven by AppSettings (static so every dock
  /// and menu icon follows without threading params everywhere).
  static int theme = 4;
  static double scale = 1.0;

  final IconData icon;
  final List<Color> colors;
  final double size;
  final bool circle;
  final bool muted; // unselected dock tab: softer colour, weaker glow
  final double glow; // shadow strength multiplier
  final int? themeOverride; // personalization previews
  final String? semanticLabel;
  const GlassIcon({
    super.key,
    required this.icon,
    required this.colors,
    this.size = 38,
    this.circle = false,
    this.muted = false,
    this.glow = 1,
    this.themeOverride,
    this.semanticLabel,
  });

  Color _pastel(Color c) => Color.lerp(c, Colors.white, 0.62)!;
  Color _deep(Color c) => Color.lerp(c, const Color(0xFF1C1C1E), 0.18)!;

  @override
  Widget build(BuildContext context) {
    final t = themeOverride ?? theme;
    final sz = size * (themeOverride == null ? scale : 1.0);
    final radius = circle || t == 1 || t == 3 ? sz / 2 : sz * 0.32;
    final a = muted ? 0.55 : 0.92;

    late final BoxDecoration decoration;
    late final Color glyphColor;
    var glyphShadow = <Shadow>[
      Shadow(
        color: Colors.black.withValues(alpha: 0.22),
        blurRadius: 4,
        offset: const Offset(0, 1.5),
      ),
    ];
    var specular = 0.55;

    switch (t) {
      case 1: // Frosted minimal
        decoration = BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Colors.white.withValues(alpha: muted ? 0.35 : 0.62),
              Colors.white.withValues(alpha: muted ? 0.22 : 0.4),
            ],
          ),
          border: Border.all(
              color: Colors.white.withValues(alpha: 0.85), width: 1.1),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.16 * glow),
              blurRadius: sz * 0.42,
              offset: Offset(0, sz * 0.16),
            ),
          ],
        );
        glyphColor = _deep(colors.last).withValues(alpha: muted ? 0.7 : 1);
        glyphShadow = const [];
        specular = 0.7;
      case 2: // Neon glow
        decoration = BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          color: const Color(0xFF0B1026).withValues(alpha: muted ? 0.55 : 0.82),
          border: Border.all(
              color: colors.last.withValues(alpha: muted ? 0.55 : 0.95),
              width: 1.6),
          boxShadow: [
            BoxShadow(
              color: colors.last.withValues(alpha: (muted ? 0.35 : 0.75) * glow),
              blurRadius: sz * 0.55 * glow,
              spreadRadius: 1,
            ),
          ],
        );
        glyphColor = colors.first;
        glyphShadow = [
          Shadow(color: colors.last, blurRadius: 9),
          Shadow(color: colors.last.withValues(alpha: 0.8), blurRadius: 18),
        ];
        specular = 0.12;
      case 3: // iOS 26 clear glass
        decoration = BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Colors.white.withValues(alpha: muted ? 0.14 : 0.30),
              Colors.white.withValues(alpha: muted ? 0.05 : 0.12),
            ],
          ),
          border: Border.all(
              color: Colors.white.withValues(alpha: muted ? 0.55 : 0.9),
              width: 1.3),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.18 * glow),
              blurRadius: sz * 0.4,
              offset: Offset(0, sz * 0.14),
            ),
          ],
        );
        glyphColor = Colors.white.withValues(alpha: muted ? 0.8 : 1);
        glyphShadow = [
          Shadow(
              color: Colors.black.withValues(alpha: 0.35),
              blurRadius: 5,
              offset: const Offset(0, 1)),
        ];
        specular = 0.85;
      case 4: // Pastel soft (default)
        decoration = BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              _pastel(colors.first).withValues(alpha: muted ? 0.65 : 0.95),
              _pastel(colors.last).withValues(alpha: muted ? 0.65 : 0.95),
            ],
          ),
          border: Border.all(
              color: Colors.white.withValues(alpha: 0.9), width: 1.2),
          boxShadow: [
            BoxShadow(
              color: colors.last.withValues(alpha: (muted ? 0.22 : 0.38) * glow),
              blurRadius: sz * 0.48 * glow,
              offset: Offset(0, sz * 0.18),
            ),
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.08 * glow),
              blurRadius: sz * 0.3,
              offset: Offset(0, sz * 0.1),
            ),
          ],
        );
        glyphColor = _deep(colors.last).withValues(alpha: muted ? 0.75 : 1);
        glyphShadow = const [];
        specular = 0.65;
      default: // 0 liquid-glass 3D
        decoration = BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              colors.first.withValues(alpha: a),
              colors.last.withValues(alpha: a),
            ],
          ),
          border: Border.all(
              color: Colors.white.withValues(alpha: muted ? 0.45 : 0.7),
              width: 1.1),
          boxShadow: [
            BoxShadow(
              color: colors.last.withValues(alpha: (muted ? 0.28 : 0.5) * glow),
              blurRadius: sz * 0.5 * glow,
              offset: Offset(0, sz * 0.2),
            ),
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.14 * glow),
              blurRadius: sz * 0.35,
              offset: Offset(0, sz * 0.12),
            ),
          ],
        );
        glyphColor = Colors.white.withValues(alpha: muted ? 0.92 : 1);
    }

    // Icon tiles sit in scrolling settings lists: keep their shadows
    // small-blur (large blur radii are the expensive part of a shadow).
    final cheap = decoration.copyWith(
        boxShadow: decoration.boxShadow
            ?.map((b) => BoxShadow(
                color: b.color,
                offset: b.offset * 0.6,
                blurRadius: b.blurRadius.clamp(0.0, 6.0),
                spreadRadius: b.spreadRadius))
            .toList());
    final tile = Container(
      width: sz,
      height: sz,
      decoration: cheap,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Stack(
          alignment: Alignment.center,
          children: [
            Positioned(
              top: 1.5,
              left: sz * 0.14,
              right: sz * 0.14,
              height: sz * 0.42,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(sz * 0.3),
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.white
                          .withValues(alpha: muted ? specular * 0.6 : specular),
                      Colors.white.withValues(alpha: 0),
                    ],
                  ),
                ),
              ),
            ),
            Icon(
              icon,
              size: sz * (t == 4 ? 0.58 : 0.56),
              color: glyphColor,
              shadows: glyphShadow,
            ),
          ],
        ),
      ),
    );
    return semanticLabel == null
        ? tile
        : Semantics(label: semanticLabel, child: tile);
  }
}

/// Dock action button: a circular glass icon tile with a coloured glow.
class GlassIconButton extends StatelessWidget {
  final IconData icon;
  final bool dark;
  final double intensity;
  final List<Color> colors;
  final bool badge;
  final VoidCallback? onTap;
  final double size;

  const GlassIconButton({
    super.key,
    required this.icon,
    required this.dark,
    required this.intensity,
    this.colors = GlassPalette.blue,
    this.badge = false,
    this.onTap,
    this.size = 44,
  });

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          GlassIcon(icon: icon, colors: colors, size: size, circle: true),
          if (badge)
            PositionedDirectional(
              end: -1,
              top: -1,
              child: Container(
                width: 11,
                height: 11,
                decoration: BoxDecoration(
                  color: const Color(0xFFFF375F),
                  shape: BoxShape.circle,
                  border: Border.all(
                      color: dark ? Colors.black : Colors.white, width: 1.6),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Gradient initial avatar. Plain circle — an SMS sender has no
/// presence state to show.
