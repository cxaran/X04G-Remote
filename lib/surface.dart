import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'model.dart';

const ink = Color(0xff172832),
    mint = Color(0xff90f0d1),
    green = Color(0xff006b62),
    muted = Color(0xff526671),
    ice = Color(0xfff2f5f6),
    sea = Color(0xffd9f5ed),
    danger = Color(0xffae362d),
    line = Color(0xffe3eaec);
const strong = TextStyle(
  color: ink,
  fontSize: 16,
  fontWeight: FontWeight.w800,
  letterSpacing: -.35,
);
const small = TextStyle(
  color: muted,
  fontSize: 13,
  height: 1.45,
  fontWeight: FontWeight.w500,
);
const headline = TextStyle(
  color: ink,
  fontSize: 28,
  height: 1.18,
  fontWeight: FontWeight.w800,
  letterSpacing: -1.05,
);
const gap = SizedBox(height: 16);

ThemeData appTheme() {
  const border = OutlineInputBorder(
    borderRadius: BorderRadius.all(Radius.circular(16)),
    borderSide: BorderSide(color: Color(0xffaebcc2)),
  );
  return ThemeData(
    fontFamily: 'Manrope',
    colorScheme: ColorScheme.fromSeed(seedColor: green).copyWith(
      primary: green,
      surface: Colors.white,
      onSurface: ink,
      onSurfaceVariant: muted,
      error: danger,
    ),
    scaffoldBackgroundColor: ice,
    appBarTheme: const AppBarTheme(
      scrolledUnderElevation: 0,
      backgroundColor: ice,
      foregroundColor: ink,
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: Colors.white,
      indicatorColor: sea,
      surfaceTintColor: Colors.transparent,
      shadowColor: Colors.transparent,
      height: 72,
      elevation: 0,
      iconTheme: WidgetStateProperty.resolveWith(
        (s) => IconThemeData(
          color: s.contains(WidgetState.selected) ? green : muted,
          size: 23,
        ),
      ),
      labelTextStyle: WidgetStateProperty.resolveWith(
        (s) => TextStyle(
          fontFamily: 'Manrope',
          fontSize: 12,
          fontWeight: s.contains(WidgetState.selected)
              ? FontWeight.w800
              : FontWeight.w600,
          color: s.contains(WidgetState.selected) ? green : muted,
        ),
      ),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      dragHandleColor: Color(0xffced8dd),
      constraints: BoxConstraints(maxWidth: 560),
    ),
    inputDecorationTheme: const InputDecorationTheme(
      filled: true,
      fillColor: ice,
      enabledBorder: border,
      border: border,
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.all(Radius.circular(16)),
        borderSide: BorderSide(color: green, width: 1.8),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 52),
        textStyle: strong.copyWith(fontSize: 15),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: const Size(48, 48),
        textStyle: strong.copyWith(fontSize: 14),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(48, 50),
        textStyle: strong.copyWith(fontSize: 14),
      ),
    ),
    snackBarTheme: const SnackBarThemeData(
      backgroundColor: ink,
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(16)),
      ),
    ),
  );
}

enum Product { garage, tv, speaker, fan, air, remote, widgets }

Product product(Obj remote) {
  final name = plain(remote['name']);
  if (displayType(remote) == 'Portón') return Product.garage;
  if (RegExp(r'ventil|abanico|\bfan\b').hasMatch(name)) return Product.fan;
  if (RegExp(r'audio|bocina|altavoz|estereo|speaker|musica|sonido')
      .hasMatch(name)) {
    return Product.speaker;
  }
  if (RegExp(r'aire|clima|mini ?split|a/c').hasMatch(name)) return Product.air;
  return displayType(remote) == 'Televisión' ? Product.tv : Product.remote;
}

class ProductArt extends StatelessWidget {
  const ProductArt(this.type, {super.key, this.size = 60, this.dark = false});
  final Product type;
  final double size;
  final bool dark;
  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: SizedBox.square(
      dimension: size,
      child: CustomPaint(painter: _Drawing(type, dark)),
    ),
  );
}

// Each device shares a 100-unit drawing grid. The large version reverses
// the linework and adds a second plane behind the device.
class _Drawing extends CustomPainter {
  const _Drawing(this.type, this.dark);
  final Product type;
  final bool dark;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 100, size.height / 100);
    final fg = dark ? mint : ink,
        accent = dark ? const Color(0xff56c0aa) : green;
    final wash = dark
        ? const Color(0xff31555b)
        : switch (type) {
            Product.tv => const Color(0xffb4d5ef),
            Product.fan => const Color(0xffa6e6d7),
            Product.speaker => const Color(0xffffc8b6),
            Product.air => const Color(0xffbbdcec),
            _ => const Color(0xffa4edd7),
          };
    final pen = Paint()
      ..color = fg
      ..strokeWidth = dark ? 1.5 : 3.8
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    void stroke(double a, double b, double c, double d, [Color? col]) =>
        canvas.drawLine(Offset(a, b), Offset(c, d), pen..color = col ?? fg);
    void rect(
      double x,
      double y,
      double w,
      double h,
      double r,
      Color color, {
      bool outline = true,
    }) {
      final box = RRect.fromRectAndRadius(
        Rect.fromLTWH(x, y, w, h),
        Radius.circular(r),
      );
      canvas.drawRRect(box, Paint()..color = color);
      if (outline) canvas.drawRRect(box, pen..color = fg);
    }

    void dot(double x, double y, double r, Color col, {bool outline = false}) {
      canvas.drawCircle(Offset(x, y), r, Paint()..color = col);
      if (outline) canvas.drawCircle(Offset(x, y), r, pen..color = fg);
    }

    if (dark) {
      for (final r in [33.0, 44.0, 55.0]) {
        canvas.drawCircle(
          const Offset(50, 50),
          r,
          Paint()
            ..color = const Color(0x2066d7bb)
            ..style = PaintingStyle.stroke
            ..strokeWidth = .7,
        );
      }
      for (double x = 4; x < 100; x += 8) {
        for (double y = 10; y < 96; y += 8) {
          dot(x, y, .48, const Color(0x4472e6c7));
        }
      }
    }
    switch (type) {
      case Product.garage:
        final roof = Path()
          ..moveTo(13, 42)
          ..lineTo(50, 20)
          ..lineTo(87, 42)
          ..lineTo(87, 82)
          ..lineTo(13, 82)
          ..close();
        canvas.drawPath(roof, Paint()..color = wash);
        canvas.drawPath(roof, pen..color = fg);
        stroke(6, 40, 50, 14);
        stroke(50, 14, 94, 40);
        rect(24, 43, 52, 39, 2, dark ? ink : Colors.white);
        for (final y in [51.0, 59.0, 67.0]) {
          stroke(25, y, 75, y, accent);
        }
        stroke(45, 75, 55, 75);
        stroke(6, 82, 94, 82);
        dot(50, 33, 2.7, dark ? mint : green);
        if (dark) {
          stroke(23, 88, 77, 88, accent);
          stroke(31, 93, 69, 93, accent);
        }
      case Product.tv:
        rect(9, 20, 82, 53, 6, wash);
        stroke(50, 74, 50, 82);
        stroke(34, 82, 66, 82);
        stroke(19, 39, 28, 30, Colors.white);
        stroke(20, 51, 41, 30, Colors.white);
        dot(82, 65, 2.3, accent);
      case Product.speaker:
        rect(23, 10, 54, 80, 9, wash);
        dot(50, 30, 7, fg);
        dot(50, 61, 17, dark ? ink : Colors.white, outline: true);
        dot(50, 61, 7, fg);
        dot(67, 20, 2.5, fg);
      case Product.fan:
        stroke(50, 67, 50, 83);
        stroke(34, 85, 66, 85);
        dot(50, 43, 32, wash, outline: true);
        canvas.save();
        canvas.translate(50, 43);
        for (int i = 0; i < 3; i++) {
          canvas.drawPath(
            Path()
              ..moveTo(0, -4)
              ..cubicTo(-3, -24, 13, -29, 17, -19)
              ..quadraticBezierTo(20, -10, 0, -4),
            Paint()..color = fg,
          );
          canvas.rotate(2 * math.pi / 3);
        }
        canvas.restore();
        dot(50, 43, 5, fg);
      case Product.air:
        rect(9, 21, 82, 37, 8, wash);
        stroke(17, 48, 83, 48);
        dot(78, 33, 2, fg);
        for (double x = 32; x <= 69; x += 18) {
          stroke(x, 66, x - 4, 79, accent);
        }
      case Product.remote:
        canvas.save();
        canvas.translate(50, 50);
        canvas.rotate(.29);
        canvas.translate(-50, -50);
        rect(30, 8, 40, 84, 11, wash);
        dot(42, 20, 4, fg);
        dot(50, 44, 12, dark ? ink : Colors.white, outline: true);
        dot(50, 44, 4, fg);
        stroke(42, 67, 42, 77);
        stroke(58, 67, 58, 77);
        canvas.restore();
      case Product.widgets:
        rect(9, 9, 37, 37, 10, ink, outline: false);
        dot(27.5, 27.5, 9, mint, outline: true);
        rect(54, 9, 37, 37, 19, green, outline: false);
        stroke(69, 22, 69, 33, Colors.white);
        stroke(76, 22, 76, 33, Colors.white);
        rect(9, 54, 37, 37, 19, const Color(0xffffbca9), outline: false);
        stroke(21, 72, 34, 72);
        stroke(27.5, 66, 27.5, 78);
        rect(54, 54, 37, 37, 10, mint, outline: false);
        stroke(65, 73, 71, 79);
        stroke(71, 79, 81, 66);
    }
  }

  @override
  bool shouldRepaint(_Drawing old) => old.type != type || old.dark != dark;
}

class Group extends StatelessWidget {
  const Group(this.items, {super.key});
  final List<Widget> items;
  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white,
    borderRadius: BorderRadius.circular(22),
    clipBehavior: Clip.antiAlias,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (int i = 0; i < items.length; i++) ...[
          if (i > 0)
            const Divider(height: 1, indent: 18, endIndent: 18, color: line),
          items[i],
        ],
      ],
    ),
  );
}

class EntryRow extends StatelessWidget {
  const EntryRow(
    this.leading,
    this.name,
    this.caption,
    this.onTap, {
    super.key,
    this.trailing,
  });
  final Widget leading;
  final String name, caption;
  final VoidCallback? onTap;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    button: onTap != null ? true : null,
    child: InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            leading,
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    style: strong,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (caption.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(caption, style: small),
                  ],
                ],
              ),
            ),
            if (trailing != null || onTap != null) ...[
              const SizedBox(width: 6),
              trailing ??
                  const Icon(
                    Icons.chevron_right_rounded,
                    color: muted,
                    size: 22,
                  ),
            ],
          ],
        ),
      ),
    ),
  );
}
