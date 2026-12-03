import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../icons/azadi_icon.dart';
import '../icons/azadi_icons.dart';
import '../theme/azadi_colors.dart';

/// Crisp vector country flag rendered with [CustomPainter] for Windows & Android
/// (avoids broken Unicode flag emojis on Windows), falling back cleanly to a
/// globe [AzadiIcon] for `auto` or unrecognized country codes.
class CountryFlagIcon extends StatelessWidget {
  const CountryFlagIcon({
    super.key,
    required this.countryCode,
    this.size = 20,
    this.iconColor,
  });

  final String countryCode;
  final double size;
  final Color? iconColor;

  static const Set<String> supportedIsoCodes = <String>{
    'IR',
    'DE',
    'NL',
    'US',
    'GB',
    'FR',
    'FI',
    'CA',
    'CH',
    'SG',
    'JP',
    'AT',
    'PL',
  };

  static bool isSupportedCountry(String code) =>
      supportedIsoCodes.contains(code.trim().toUpperCase());

  @override
  Widget build(BuildContext context) {
    final norm = countryCode.trim().toUpperCase();
    if (!isSupportedCountry(norm)) {
      return AzadiIcon(
        AzadiIconId.serversGlobe,
        size: size,
        color: iconColor ?? context.azadiColors.accent,
      );
    }

    final width = size * 1.35;
    final height = size;
    final palette = context.azadiColors;

    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * 0.22),
        border: Border.all(
          color: palette.borderStrong.withValues(alpha: 0.45),
          width: 0.8,
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular((size * 0.22) - 0.6),
        child: CustomPaint(
          size: Size(width, height),
          painter: _CountryFlagPainter(norm),
        ),
      ),
    );
  }
}

class _CountryFlagPainter extends CustomPainter {
  const _CountryFlagPainter(this.code);

  final String code;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final p = Paint()..isAntiAlias = true;

    switch (code) {
      case 'DE':
        _paintHorizBands(canvas, size, p, const <Color>[
          Color(0xFF151515),
          Color(0xFFDD0000),
          Color(0xFFFFCE00),
        ]);
      case 'NL':
        _paintHorizBands(canvas, size, p, const <Color>[
          Color(0xFFAE1C28),
          Color(0xFFFFFFFF),
          Color(0xFF21468B),
        ]);
      case 'AT':
        _paintHorizBands(canvas, size, p, const <Color>[
          Color(0xFFED2939),
          Color(0xFFFFFFFF),
          Color(0xFFED2939),
        ]);
      case 'PL':
        _paintHorizBands(canvas, size, p, const <Color>[
          Color(0xFFFFFFFF),
          Color(0xFFDC143C),
        ]);
      case 'FR':
        _paintVertBands(canvas, size, p, const <Color>[
          Color(0xFF002395),
          Color(0xFFFFFFFF),
          Color(0xFFED2939),
        ]);
      case 'IR':
        _paintHorizBands(canvas, size, p, const <Color>[
          Color(0xFF239F40),
          Color(0xFFFFFFFF),
          Color(0xFFDA0000),
        ]);
        p.color = const Color(0xFFDA0000);
        p.style = PaintingStyle.stroke;
        p.strokeWidth = math.max(1.0, h * 0.065);
        final cx = w * 0.5;
        final cy = h * 0.5;
        final r = h * 0.115;
        canvas.drawArc(
          Rect.fromCircle(center: Offset(cx, cy), radius: r),
          -math.pi * 0.15,
          math.pi * 1.3,
          false,
          p,
        );
        canvas.drawLine(
          Offset(cx, cy - r * 1.05),
          Offset(cx, cy + r * 0.95),
          p,
        );
      case 'JP':
        p.color = const Color(0xFFFFFFFF);
        canvas.drawRect(Rect.fromLTWH(0, 0, w, h), p);
        p.color = const Color(0xFFBC002D);
        canvas.drawCircle(Offset(w * 0.5, h * 0.5), h * 0.28, p);
      case 'FI':
        p.color = const Color(0xFFFFFFFF);
        canvas.drawRect(Rect.fromLTWH(0, 0, w, h), p);
        p.color = const Color(0xFF003580);
        canvas.drawRect(Rect.fromLTWH(0, h * 0.37, w, h * 0.26), p);
        canvas.drawRect(Rect.fromLTWH(w * 0.28, 0, w * 0.20, h), p);
      case 'CH':
        p.color = const Color(0xFFD52B1E);
        canvas.drawRect(Rect.fromLTWH(0, 0, w, h), p);
        p.color = const Color(0xFFFFFFFF);
        canvas.drawRect(
          Rect.fromCenter(
            center: Offset(w * 0.5, h * 0.5),
            width: w * 0.54,
            height: h * 0.22,
          ),
          p,
        );
        canvas.drawRect(
          Rect.fromCenter(
            center: Offset(w * 0.5, h * 0.5),
            width: w * 0.18,
            height: h * 0.62,
          ),
          p,
        );
      case 'CA':
        p.color = const Color(0xFFFF0000);
        canvas.drawRect(Rect.fromLTWH(0, 0, w * 0.25, h), p);
        canvas.drawRect(Rect.fromLTWH(w * 0.75, 0, w * 0.25, h), p);
        p.color = const Color(0xFFFFFFFF);
        canvas.drawRect(Rect.fromLTWH(w * 0.25, 0, w * 0.50, h), p);
        p.color = const Color(0xFFFF0000);
        final leaf = Path()
          ..moveTo(w * 0.50, h * 0.22)
          ..lineTo(w * 0.56, h * 0.42)
          ..lineTo(w * 0.66, h * 0.40)
          ..lineTo(w * 0.59, h * 0.56)
          ..lineTo(w * 0.64, h * 0.64)
          ..lineTo(w * 0.52, h * 0.62)
          ..lineTo(w * 0.52, h * 0.77)
          ..lineTo(w * 0.48, h * 0.77)
          ..lineTo(w * 0.48, h * 0.62)
          ..lineTo(w * 0.36, h * 0.64)
          ..lineTo(w * 0.41, h * 0.56)
          ..lineTo(w * 0.34, h * 0.40)
          ..lineTo(w * 0.44, h * 0.42)
          ..close();
        canvas.drawPath(leaf, p);
      case 'SG':
        _paintHorizBands(canvas, size, p, const <Color>[
          Color(0xFFEF3340),
          Color(0xFFFFFFFF),
        ]);
        p.color = const Color(0xFFFFFFFF);
        canvas.drawCircle(Offset(w * 0.22, h * 0.25), h * 0.16, p);
        p.color = const Color(0xFFEF3340);
        canvas.drawCircle(Offset(w * 0.26, h * 0.25), h * 0.145, p);
        p.color = const Color(0xFFFFFFFF);
        final rStar = h * 0.095;
        for (var i = 0; i < 5; i++) {
          final a = -math.pi / 2 + (i * 2 * math.pi / 5);
          canvas.drawCircle(
            Offset(w * 0.28 + math.cos(a) * rStar, h * 0.25 + math.sin(a) * rStar),
            math.max(0.8, h * 0.032),
            p,
          );
        }
      case 'US':
        const stripeCount = 7;
        final sh = h / stripeCount;
        for (var i = 0; i < stripeCount; i++) {
          p.color = i.isEven ? const Color(0xFFB22234) : const Color(0xFFFFFFFF);
          canvas.drawRect(Rect.fromLTWH(0, i * sh, w, sh + 0.4), p);
        }
        p.color = const Color(0xFF3C3B6E);
        final cw = w * 0.46;
        final ch = sh * 4;
        canvas.drawRect(Rect.fromLTWH(0, 0, cw, ch), p);
        p.color = const Color(0xFFFFFFFF);
        final dotR = math.max(0.65, h * 0.032);
        for (var row = 0; row < 3; row++) {
          for (var col = 0; col < 4; col++) {
            canvas.drawCircle(
              Offset(cw * (0.16 + col * 0.22), ch * (0.22 + row * 0.28)),
              dotR,
              p,
            );
          }
        }
      case 'GB':
        p.color = const Color(0xFF012169);
        canvas.drawRect(Rect.fromLTWH(0, 0, w, h), p);
        final diagWhite = Paint()
          ..color = const Color(0xFFFFFFFF)
          ..strokeWidth = h * 0.20
          ..style = PaintingStyle.stroke
          ..isAntiAlias = true;
        canvas.drawLine(Offset.zero, Offset(w, h), diagWhite);
        canvas.drawLine(Offset(0, h), Offset(w, 0), diagWhite);
        final diagRed = Paint()
          ..color = const Color(0xFFC8102E)
          ..strokeWidth = h * 0.09
          ..style = PaintingStyle.stroke
          ..isAntiAlias = true;
        canvas.drawLine(Offset.zero, Offset(w, h), diagRed);
        canvas.drawLine(Offset(0, h), Offset(w, 0), diagRed);
        p.color = const Color(0xFFFFFFFF);
        canvas.drawRect(Rect.fromLTWH(0, h * 0.34, w, h * 0.32), p);
        canvas.drawRect(Rect.fromLTWH(w * 0.38, 0, w * 0.24, h), p);
        p.color = const Color(0xFFC8102E);
        canvas.drawRect(Rect.fromLTWH(0, h * 0.40, w, h * 0.20), p);
        canvas.drawRect(Rect.fromLTWH(w * 0.42, 0, w * 0.16, h), p);
    }
  }

  void _paintHorizBands(
    Canvas canvas,
    Size size,
    Paint p,
    List<Color> colors,
  ) {
    final bandH = size.height / colors.length;
    for (var i = 0; i < colors.length; i++) {
      p.color = colors[i];
      canvas.drawRect(
        Rect.fromLTWH(0, i * bandH, size.width, bandH + 0.4),
        p,
      );
    }
  }

  void _paintVertBands(
    Canvas canvas,
    Size size,
    Paint p,
    List<Color> colors,
  ) {
    final bandW = size.width / colors.length;
    for (var i = 0; i < colors.length; i++) {
      p.color = colors[i];
      canvas.drawRect(
        Rect.fromLTWH(i * bandW, 0, bandW + 0.4, size.height),
        p,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _CountryFlagPainter oldDelegate) =>
      oldDelegate.code != code;
}
