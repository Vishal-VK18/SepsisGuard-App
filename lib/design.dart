import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_svg/flutter_svg.dart';
export 'package:material_ui/material_ui.dart';

const sun = Color(0xffFCE17B),
    jade = Color(0xffBCDCC9),
    lemon = Color(0xffEDE288),
    lilac = Color(0xffE5D5E1),
    forest = Color(0xff214D40),
    warm = Color(0xffFAFBF8),
    mint = Color(0xffE8F5ED),
    cream = Color(0xffFFF7D6),
    mist = Color(0xffF5EFF5),
    foam = Color(0xffDDF0E5),
    ink = Color(0xff191C1A),
    secondary = Color(0xff56615B),
    muted = Color(0xff68736D),
    green = Color(0xff23734F),
    critical = Color(0xffC52E45),
    rose = Color(0xffFFECEF),
    warning = Color(0xffFFF3B8);
const white = Colors.white, fast = Duration(milliseconds: 210);
final border = OutlineInputBorder(
  borderRadius: BorderRadius.circular(17),
  borderSide: BorderSide.none,
);
ThemeData style() => ThemeData(
  fontFamily: 'Jakarta',
  scaffoldBackgroundColor: mint,
  colorScheme: ColorScheme.fromSeed(
    seedColor: forest,
    primary: forest,
    surface: warm,
    onSurface: ink,
    error: critical,
  ),
  inputDecorationTheme: InputDecorationTheme(
    filled: true,
    fillColor: white,
    border: border,
    focusedBorder: border.copyWith(borderSide: const BorderSide(color: forest)),
    errorMaxLines: 3,
  ),
  filledButtonTheme: FilledButtonThemeData(
    style: FilledButton.styleFrom(
      backgroundColor: forest,
      foregroundColor: white,
      minimumSize: const Size(48, 54),
      textStyle: const TextStyle(
        fontFamily: 'Jakarta',
        fontWeight: FontWeight.w700,
        fontSize: 16,
      ),
    ),
  ),
);
Widget title(String s, [double size = 22]) => Text(
  s,
  style: TextStyle(
    fontWeight: FontWeight.w800,
    fontSize: size,
    height: 1.23,
    letterSpacing: -.55,
  ),
);
Widget sub(String s) => Text(
  s,
  style: const TextStyle(color: secondary, fontSize: 13, height: 1.5),
);
Widget art(String name, [double h = 90]) => SvgPicture.asset(
  'assets/${name.contains('/') ? name : 'characters/$name'}.svg',
  height: h,
  fit: BoxFit.contain,
);
Widget action(String label, VoidCallback? tap, {bool danger = false}) =>
    FilledButton(
      onPressed: tap,
      style: danger ? FilledButton.styleFrom(backgroundColor: critical) : null,
      child: Text(label, textAlign: TextAlign.center),
    );
Widget panel(
  Widget child, {
  Color color = white,
  VoidCallback? tap,
  double pad = 16,
}) => Material(
  color: color,
  borderRadius: BorderRadius.circular(23),
  clipBehavior: Clip.antiAlias,
  child: InkWell(
    onTap: tap,
    child: Padding(padding: EdgeInsets.all(pad), child: child),
  ),
);
Widget tile(
  String label,
  String detail, {
  String? pic,
  VoidCallback? tap,
  Color color = white,
}) => panel(
  Row(
    children: [
      if (pic != null) ...[
        SizedBox(width: 54, child: art(pic, 55)),
        const SizedBox(width: 10),
      ],
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [title(label, 16), if (detail.isNotEmpty) sub(detail)],
        ),
      ),
      if (tap != null) art('icons/Chevron', 21),
    ],
  ),
  color: color,
  tap: tap,
  pad: 13,
);
Widget stack(List<Widget> items, {double gap = 12}) => Column(
  crossAxisAlignment: CrossAxisAlignment.stretch,
  spacing: gap,
  children: items,
);
Widget page(List<Widget> items, {String? key}) => SafeArea(
  bottom: false,
  child: Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 600),
      child: ListView(
        key: key == null ? null : PageStorageKey(key),
        padding: const EdgeInsets.fromLTRB(20, 22, 20, 36),
        children: [stack(items)],
      ),
    ),
  ),
);
Future<bool> confirm(BuildContext c, String label, String body) async =>
    await showDialog<bool>(
      context: c,
      builder: (d) => AlertDialog(
        title: title(label),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(d, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(d, true),
            child: Text(label),
          ),
        ],
      ),
    ) ??
    false;

class Motion extends StatefulWidget {
  const Motion(
    this.child, {
    this.mode = 'float',
    this.active = true,
    super.key,
  });
  final Widget child;
  final String mode;
  final bool active;
  @override
  State<Motion> createState() => _MotionState();
}

class _MotionState extends State<Motion> with SingleTickerProviderStateMixin {
  late final a = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: widget.mode == 'Heart' ? 1450 : 3200),
  );
  void update() {
    if (widget.active &&
        !MediaQuery.disableAnimationsOf(context) &&
        TickerMode.valuesOf(context).enabled) {
      if (!a.isAnimating) {
        a.repeat();
      }
    } else {
      a.stop();
      a.value = 0;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    update();
  }

  @override
  void didUpdateWidget(Motion old) {
    super.didUpdateWidget(old);
    update();
  }

  @override
  void dispose() {
    a.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: a,
    child: RepaintBoundary(child: widget.child),
    builder: (c, w) {
      final x = math.sin(a.value * 2 * math.pi);
      if (widget.mode == 'Heart' || widget.mode == 'Lungs') {
        return Transform.scale(scale: 1 + x * .027, child: w);
      }
      return Transform.translate(
        offset: Offset(0, x * 4),
        child: Transform.rotate(angle: x * .035, child: w),
      );
    },
  );
}

Widget enter(Widget child, [int i = 0]) => Builder(
  builder: (c) => TweenAnimationBuilder<double>(
    duration: MediaQuery.disableAnimationsOf(c)
        ? Duration.zero
        : Duration(milliseconds: 280 + 40 * i),
    tween: Tween(begin: 0, end: 1),
    curve: Curves.easeOut,
    child: child,
    builder: (_, v, w) => Opacity(
      opacity: v,
      child: Transform.translate(offset: Offset(0, 18 * (1 - v)), child: w),
    ),
  ),
);

class Busy extends StatefulWidget {
  const Busy(this.label, this.run, {super.key});
  final String label;
  final Future<void> Function() run;
  @override
  State<Busy> createState() => _BusyState();
}

class _BusyState extends State<Busy> {
  bool busy = false;
  String? error;
  @override
  Widget build(BuildContext context) => stack([
    if (error != null) Text(error!),
    if (busy)
      const Center(child: CircularProgressIndicator())
    else
      action(widget.label, () async {
        setState(() {
          busy = true;
          error = null;
        });
        try {
          await widget.run();
        } catch (e) {
          error = e is Notice ? e.text : 'Could not complete this action. Check access and connection, then retry.';
        } finally {
          if (mounted) {
            setState(() => busy = false);
          }
        }
      }),
  ]);
}

class Notice implements Exception {
  Notice(this.text);
  final String text;
}

/// Repaint only the rings and packet dots, never the SVG subtree.
class ActivityArt extends StatefulWidget {
  const ActivityArt({
    super.key,
    required this.child,
    required this.active,
    this.radar = false,
  });
  final Widget child;
  final bool active, radar;
  @override
  State<ActivityArt> createState() => _ActivityArtState();
}

class _ActivityArtState extends State<ActivityArt>
    with SingleTickerProviderStateMixin {
  late final AnimationController animation = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2300),
  );
  void sync() {
    if (widget.active &&
        TickerMode.valuesOf(context).enabled &&
        !MediaQuery.disableAnimationsOf(context)) {
      if (!animation.isAnimating) {
        animation.repeat();
      }
    } else {
      animation.stop();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    sync();
  }

  @override
  void didUpdateWidget(ActivityArt oldWidget) {
    super.didUpdateWidget(oldWidget);
    sync();
  }

  @override
  void dispose() {
    animation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      painter: widget.active && animation.isAnimating
          ? _ActivityPainter(animation, widget.radar)
          : null,
      child: widget.child,
    ),
  );
}

class _ActivityPainter extends CustomPainter {
  _ActivityPainter(this.animation, this.radar) : super(repaint: animation);
  final Animation<double> animation;
  final bool radar;
  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    for (int i = 0; i < 3; i++) {
      final t = (animation.value + i / 3) % 1;
      if (radar) {
        canvas.drawCircle(
          center,
          size.shortestSide * (.28 + t * .24),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2
            ..color = forest.withValues(alpha: .52 * (1 - t)),
        );
      } else {
        canvas.drawCircle(
          Offset(6 + (size.width - 12) * t, center.dy),
          4,
          Paint()
            ..color = forest.withValues(alpha: math.sin(t * math.pi).abs()),
        );
      }
    }
  }

  @override
  bool shouldRepaint(_ActivityPainter oldDelegate) =>
      oldDelegate.radar != radar || oldDelegate.animation != animation;
}
