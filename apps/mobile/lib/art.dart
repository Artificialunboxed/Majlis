import 'dart:math';
import 'package:flutter/material.dart';

const bg = Color(0xff06110e),
    surface = Color(0xff0c1e19),
    felt = Color(0xff0f2d24),
    gold = Color(0xffe5b85b),
    mint = Color(0xff10b981),
    rose = Color(0xfff43f5e),
    cream = Color(0xfffff4d9);

class Oasis extends CustomPainter {
  const Oasis({this.landscape = false});
  final bool landscape;
  @override
  void paint(Canvas c, Size size) {
    final w = size.width, h = size.height;
    final p = Paint();
    c.drawRect(
        Offset.zero & size,
        p
          ..shader = const RadialGradient(
                  center: Alignment(0, -.1),
                  radius: .62,
                  colors: [Color(0xff326553), Color(0xff102f28), bg])
              .createShader(Offset.zero & size));
    p.shader = null;
    final r = Random(76);
    for (int i = 0; i < 68; i++) {
      final pt = Offset(w * r.nextDouble(), h * .7 * r.nextDouble());
      c.drawCircle(pt, r.nextDouble() * 1.3,
          p..color = gold.withValues(alpha: r.nextDouble()));
    }
    c.drawCircle(Offset(w * .51, h * .49), h * .23, p..color = gold);
    for (final layer in [0, 1, 2]) {
      final y = h * (.61 + layer * .11);
      final d = Path()
        ..moveTo(0, h)
        ..lineTo(0, y)
        ..cubicTo(w * .3, y - h * .23, w * .65, y + h * .16, w, y - h * .08)
        ..lineTo(w, h)
        ..close();
      c.drawPath(
          d,
          p
            ..color =
                [const Color(0xff987447), const Color(0xff21493b), bg][layer]);
    }
    for (final x in [.15, .25, .79, .86]) {
      c.save();
      c.translate(w * x, h * .82);
      c.scale(h * (x == .15 || x == .86 ? 0.0041 : .0028));
      c.rotate(x < .5 ? 0.12 : -.15);
      c.drawPath(
          Path()
            ..moveTo(-5, 0)
            ..lineTo(1, -112)
            ..lineTo(6, 0)
            ..close(),
          p..color = bg);
      c.translate(0, -109);
      for (final dir in [-1.0, 1.0]) {
        c.save();
        c.scale(dir, 1);
        for (int j = 0; j < 5; j++) {
          c.drawPath(
              Path()
                ..moveTo(0, 0)
                ..quadraticBezierTo(24, -42, 59, -10)
                ..quadraticBezierTo(29, -23, 0, 0),
              p);
          c.rotate(.43);
        }
        c.restore();
      }
      c.restore();
    }
    if (landscape) {
      return;
    }
    c.save();
    c.translate(w * .5, h * .64);
    for (final j in [-1, 1, 0]) {
      c.save();
      c.rotate(j * .34);
      c.translate(0, -h * .12);
      final box = RRect.fromRectAndRadius(
          Rect.fromCenter(
              center: Offset.zero, width: h * .245, height: h * .34),
          const Radius.circular(8));
      c.drawRRect(box, p..color = [cream, felt, cream][j + 1]);
      c.drawRRect(
          box.deflate(4),
          Paint()
            ..color = gold
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.4);
      label(c, ['♥', '✦', '♠'][j + 1], Offset.zero, h * .15,
          [rose, gold, bg][j + 1]);
      c.restore();
    }
    c.restore();
  }

  @override
  bool shouldRepaint(Oasis old) => old.landscape != landscape;
}

void label(Canvas c, String t, Offset point, double size, Color color) {
  final tp = TextPainter(
      text: TextSpan(
          text: t,
          style: TextStyle(
              fontFamily: 'Symbols',
              fontSize: size,
              color: color,
              fontWeight: FontWeight.bold)),
      textDirection: TextDirection.ltr)
    ..layout();
  tp.paint(c, point - Offset(tp.width / 2, tp.height / 2));
}

class Avatar extends StatelessWidget {
  const Avatar(this.index, {super.key, this.size = 48});
  final int index;
  final double size;
  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size.square(size), painter: _Portrait(index));
}

class _Portrait extends CustomPainter {
  _Portrait(this.i);
  final int i;
  @override
  void paint(Canvas c, Size s) {
    c.scale(s.width / 64);
    final p = Paint();
    void oval(double x, double y, double a, double b, Color color) =>
        c.drawOval(Rect.fromCenter(center: Offset(x, y), width: a, height: b),
            p..color = color);
    final accent =
        [gold, mint, const Color(0xffba5953), const Color(0xff608db4)][i % 4];
    oval(32, 32, 64, 64, accent);
    c.clipPath(Path()..addOval(const Rect.fromLTWH(2, 2, 60, 60)));
    oval(32, 32, 60, 60, Color.lerp(accent, bg, .6)!);
    final tile = Rect.fromLTWH(0, 0, 64, 64);
    c.drawRect(
        tile,
        Paint()
          ..shader = LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color.lerp(accent, bg, .26)!, bg]).createShader(tile));
    void polygon(List<Offset> points, Color tint) =>
        c.drawPath(Path()..addPolygon(points, true), p..color = tint);
    if (i >= 8) {
      if (i == 8 || i == 9) {
        final fox = i == 8;
        final fur = fox ? const Color(0xffe98238) : const Color(0xff987453);
        if (fox) {
          for (final sign in [-1, 1]) {
            c.save();
            c.translate(32, 32);
            c.scale(sign.toDouble(), 1);
            polygon(
                const [Offset(22, -25), Offset(3, -10), Offset(20, 8)], fur);
            polygon(const [Offset(19, -18), Offset(9, -8), Offset(17, -1)], bg);
            c.restore();
          }
        }
        oval(32, 55, 32, 34, cream);
        oval(32, 32, 42, fox ? 36 : 46, fur);
        for (final side in [-1, 1]) {
          c.save();
          c.translate(32, 32);
          c.scale(side.toDouble(), 1);
          polygon([
            const Offset(0, 20),
            const Offset(0, 7),
            Offset(fox ? 23 : 18, fox ? 1 : -6),
            Offset(fox ? 14 : 15, 11)
          ], cream);
          if (!fox) {
            polygon(const [Offset(5, -2), Offset(15, -4), Offset(11, 14)], bg);
          }
          oval(9, -1, 7, 7, bg);
          oval(8, -2, 2, 2, cream);
          if (!fox) {
            c.drawLine(
                const Offset(3, -3),
                const Offset(16, -8),
                Paint()
                  ..color = cream
                  ..strokeWidth = 3);
          }
          c.restore();
        }
        if (fox) {
          oval(32, 41, 8, 6, bg);
        } else {
          polygon(const [Offset(24, 36), Offset(40, 36), Offset(32, 50)], gold);
        }
      } else if (i == 10) {
        oval(32, 60, 41, 27, cream);
        oval(32, 31, 48, 46, cream);
        oval(32, 31, 41, 36, gold);
        oval(32, 31, 38, 33, bg);
        oval(25, 23, 13, 5, Colors.white30);
        label(c, '✦', const Offset(38, 33), 14, gold);
        for (final x in [18.0, 46.0]) {
          oval(x, 57, 6, 13, accent);
        }
      } else {
        final stroke = Paint()
          ..style = PaintingStyle.stroke
          ..color = gold
          ..strokeWidth = 3;
        c.drawOval(const Rect.fromLTWH(39, 24, 15, 21), stroke);
        polygon(const [
          Offset(23, 33),
          Offset(7, 17),
          Offset(15, 35),
          Offset(26, 42)
        ], gold);
        oval(31, 44, 26, 19, gold);
        polygon(const [
          Offset(23, 23),
          Offset(39, 23),
          Offset(37, 35),
          Offset(44, 43),
          Offset(18, 43),
          Offset(25, 35)
        ], gold);
        polygon(const [Offset(16, 24), Offset(31, 12), Offset(46, 24)], gold);
        oval(31, 11, 6, 6, cream);
        c.drawLine(
            const Offset(19, 25),
            const Offset(43, 25),
            Paint()
              ..color = bg
              ..strokeWidth = 2);
        label(c, '✦', const Offset(31, 42), 13, felt);
      }
      return;
    }
    final cloth =
        [cream, bg, const Color(0xffc45242), const Color(0xff514266)][i % 4];
    oval(32, 66, 56, 35, cloth);
    oval(32, 34, 46, 54, cloth);
    final skin = [
      const Color(0xffbc744d),
      const Color(0xfff4bb85),
      const Color(0xff985435)
    ][i ~/ 4];
    oval(32, 35, 32, 35, skin);
    if (i.isEven) {
      oval(32, 16, 42, 12, cloth);
      if (i % 4 == 2) {
        for (int j = 0; j < 7; j++) {
          oval(17 + j * 5, 18, 2.5, 3, cream);
        }
      }
      oval(32, 14, 38, 5, bg);
      oval(32, 46, 22, 13, bg);
      oval(32, 42, 20, 9, skin);
    }
    for (final x in [25.0, 39.0]) {
      oval(x, 33, 3.8, 4.6, bg);
      oval(x - .7, 32, .95, 1.1, cream);
      if (i >= 4) {
        c.drawCircle(
            Offset(x, 33),
            5.8,
            Paint()
              ..color = gold
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.35);
      }
      oval(x, 28, 7, 1.7, bg);
    }
    if (i >= 4) {
      c.drawLine(
          const Offset(30, 33),
          const Offset(34, 33),
          Paint()
            ..color = gold
            ..strokeWidth = 1.2);
    }
    c.drawArc(
        const Rect.fromLTWH(28, 38, 8, 5),
        .2,
        2.7,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..color = bg
          ..strokeWidth = 1.3);
  }

  @override
  bool shouldRepaint(_Portrait old) => old.i != i;
}

class GamePrint extends StatelessWidget {
  const GamePrint(this.game, {super.key});
  final String game;
  static Color tint(String g) => switch (g) {
        'baloot' || 'jackaroo' || 'trivia_g5' => gold,
        'uno' || 'ludo' || 'donkey' => const Color(0xfffa866a),
        'rummy' || 'sequence' || 'bluff' => const Color(0xff81bcff),
        _ => mint
      };
  @override
  Widget build(BuildContext context) =>
      RepaintBoundary(child: CustomPaint(painter: _Artwork(game)));
}

class _Artwork extends CustomPainter {
  const _Artwork(this.game);
  final String game;
  @override
  bool shouldRepaint(_Artwork old) => old.game != game;
  @override
  void paint(Canvas c, Size size) {
    c.save();
    c.translate(size.width / 2, size.height / 2);
    final scale = min(size.width / 144, size.height / 100);
    c.scale(scale);
    const red = Color(0xffdf4c49), blue = Color(0xff538fe3);
    const colors = [red, gold, mint, blue];
    void disc(double x, double y, double r, Color color) {
      final p = Offset(x, y);
      c.drawCircle(p.translate(0, 2), r, Paint()..color = bg);
      c.drawCircle(
          p,
          r,
          Paint()
            ..shader = RadialGradient(
                    center: const Alignment(-.42, -.55),
                    radius: .86,
                    colors: [cream, color, Color.lerp(color, bg, .6)!],
                    stops: const [0, .39, 1])
                .createShader(Rect.fromCircle(center: p, radius: r)));
    }

    void box(double w, double h, Color col) {
      final rect = RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset.zero, width: w, height: h),
          const Radius.circular(6));
      c.drawRRect(rect.shift(const Offset(0, 3)),
          Paint()..color = const Color(0x88000000));
      c.drawRRect(rect, Paint()..color = col);
      c.drawRRect(
          rect.deflate(3),
          Paint()
            ..style = PaintingStyle.stroke
            ..color = gold);
    }

    void mark(String str, double y, double font, Color color) {
      final p = TextPainter(
          text: TextSpan(
              text: str,
              style: TextStyle(
                  fontFamily: 'Jakarta',
                  fontFamilyFallback: const ['Symbols'],
                  fontSize: font,
                  fontWeight: FontWeight.w800,
                  color: color)),
          textDirection: TextDirection.ltr)
        ..layout();
      p.paint(c, Offset(-p.width / 2, y - p.height / 2));
    }

    if (['jackaroo', 'sequence', 'ludo', 'snakes_ladders'].contains(game)) {
      c.rotate(-.14);
      box(82, 82, game == 'jackaroo' ? const Color(0xff864323) : felt);
      if (game == 'jackaroo') {
        for (int i = 0; i < 24; i++) {
          final a = i * pi / 12;
          disc(30 * cos(a), 30 * sin(a), 3.5, i % 6 < 2 ? colors[i ~/ 6] : bg);
        }
        mark('✦', 0, 32, gold);
      } else if (game == 'ludo') {
        for (int i = 0; i < 4; i++) {
          c.rotate(pi / 2);
          for (final x in [14.0, 26.0]) {
            disc(x, 15, 5, colors[i]);
            disc(x, 27, 5, colors[i]);
          }
        }
        disc(0, 0, 8, cream);
      } else if (game == 'sequence') {
        for (int i = 0; i < 25; i++) {
          disc(
              (i % 5 - 2) * 14.0,
              (i ~/ 5 - 2) * 14.0,
              5,
              i % 6 == 0
                  ? red
                  : i % 3 == 0
                      ? blue
                      : cream);
        }
      } else {
        c.drawPath(
            Path()
              ..moveTo(-23, 27)
              ..cubicTo(50, 25, -50, -22, 19, -23),
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 8
              ..color = mint);
        disc(21, -23, 7, mint);
        c.rotate(.36);
        for (final x in [-24.0, -12.0]) {
          c.drawLine(
              Offset(x, -26),
              Offset(x, 22),
              Paint()
                ..color = gold
                ..strokeWidth = 3);
        }
        for (int i = -3; i <= 2; i++) {
          c.drawLine(
              Offset(-24, i * 8.0),
              Offset(-12, i * 8.0),
              Paint()
                ..color = gold
                ..strokeWidth = 2);
        }
      }
    } else {
      final symbols = const {
        'baloot': ['♣', '♥', '♠'],
        'rummy': ['7', '8', '9'],
        'uno': ['2', '5', '+'],
        'bluff': ['?', '?', '!'],
        'tarneeb': ['J', 'Q', 'K'],
        'donkey': ['A', 'A', '♣'],
        'trivia_g5': ['π', '+', '?']
      }[game]!;
      for (int i = 0; i < 3; i++) {
        c.save();
        c.translate((i - 1) * 29.0, i == 1 ? -6 : 3);
        c.rotate((i - 1) * .33);
        final bright = ['uno', 'trivia_g5', 'bluff'].contains(game);
        box(48, 68, bright ? colors[(i + 1) % 4] : cream);
        mark(
            symbols[i],
            0,
            31,
            bright
                ? Colors.white
                : i == 1
                    ? red
                    : bg);
        c.restore();
      }
    }
    c.restore();
  }
}
