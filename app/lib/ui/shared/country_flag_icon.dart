import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../icons/azadi_icon.dart';
import '../icons/azadi_icons.dart';
import '../theme/azadi_colors.dart';

/// Crisp UI-harmonized 4:3 vector country flag rendered with [CustomPainter] for
/// 40 major global VPS regions (avoids broken Unicode flag emojis on Windows),
/// falling back cleanly to a globe [AzadiIcon] for `auto` or unknown codes.
class CountryFlagIcon extends StatelessWidget {
  const CountryFlagIcon({
    super.key,
    required this.countryCode,
    this.size = 20,
    this.iconColor,
    this.borderRadius,
  });

  final String countryCode;
  final double size;
  final Color? iconColor;
  final double? borderRadius;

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
    'TR',
    'AE',
    'SE',
    'NO',
    'DK',
    'ES',
    'IT',
    'PT',
    'BE',
    'IE',
    'LU',
    'CZ',
    'HU',
    'RO',
    'BG',
    'GR',
    'UA',
    'RU',
    'HK',
    'KR',
    'TW',
    'AU',
    'NZ',
    'BR',
    'MX',
    'IN',
    'ZA',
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

    final square = size;
    final palette = context.azadiColors;
    final radius = borderRadius ?? (size * 0.24);
    final borderColor = palette.isDark
        ? Colors.white.withValues(alpha: 0.14)
        : Colors.black.withValues(alpha: 0.10);

    return Container(
      width: square,
      height: square,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(
          color: borderColor,
          width: 0.85,
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(math.max(2.0, radius - 0.8)),
        child: CustomPaint(
          size: Size(square, square),
          painter: _CountryFlagPainter(norm),
        ),
      ),
    );
  }
}

class _CountryFlagPainter extends CustomPainter {
  const _CountryFlagPainter(this.code);

  final String code;

  // Harmonized, slightly softened flag tones calibrated for Dark Midnight &
  // Joshaghan Marble Light themes (avoids jarring neon saturation).
  static const Color _fWhite = Color(0xFFF3F5F8);
  static const Color _fBlack = Color(0xFF171A21);
  static const Color _fRed = Color(0xFFD62839);
  static const Color _fCrimson = Color(0xFFC1121F);
  static const Color _fNavy = Color(0xFF13295B);
  static const Color _fBlue = Color(0xFF1D4ED8);
  static const Color _fSky = Color(0xFF2B8CBE);
  static const Color _fGold = Color(0xFFF4B942);
  static const Color _fGreen = Color(0xFF198754);
  static const Color _fForest = Color(0xFF136F46);
  static const Color _fOrange = Color(0xFFE07A2E);
  static const Color _fSaffron = Color(0xFFE67E22);
  static const Color _fBronze = Color(0xFF9C6B30);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final p = Paint()..isAntiAlias = true;

    switch (code) {
      case 'DE':
        _paintHorizBands(canvas, size, p, const [_fBlack, _fRed, _fGold]);
      case 'NL':
        _paintHorizBands(canvas, size, p, const [_fCrimson, _fWhite, _fNavy]);
      case 'LU':
        _paintHorizBands(canvas, size, p, const [_fRed, _fWhite, _fSky]);
      case 'AT':
        _paintHorizBands(canvas, size, p, const [_fRed, _fWhite, _fRed]);
      case 'PL':
        _paintHorizBands(canvas, size, p, const [_fWhite, _fRed]);
      case 'UA':
        _paintHorizBands(canvas, size, p, const [_fSky, _fGold]);
      case 'RU':
        _paintHorizBands(canvas, size, p, const [_fWhite, _fBlue, _fRed]);
      case 'BG':
        _paintHorizBands(canvas, size, p, const [_fWhite, _fGreen, _fRed]);
      case 'HU':
        _paintHorizBands(canvas, size, p, const [_fRed, _fWhite, _fGreen]);
      case 'FR':
        _paintVertBands(canvas, size, p, const [_fNavy, _fWhite, _fRed]);
      case 'IT':
        _paintVertBands(canvas, size, p, const [_fGreen, _fWhite, _fRed]);
      case 'BE':
        _paintVertBands(canvas, size, p, const [_fBlack, _fGold, _fRed]);
      case 'IE':
        _paintVertBands(canvas, size, p, const [_fGreen, _fWhite, _fOrange]);
      case 'RO':
        _paintVertBands(canvas, size, p, const [_fNavy, _fGold, _fRed]);
      case 'MX':
        _paintVertBands(canvas, size, p, const [_fForest, _fWhite, _fRed]);
        p.color = _fBronze;
        canvas.drawCircle(Offset(w * 0.5, h * 0.5), h * 0.11, p);
      case 'PT':
        p.color = _fForest;
        canvas.drawRect(Rect.fromLTWH(0, 0, w * 0.40, h), p);
        p.color = _fRed;
        canvas.drawRect(Rect.fromLTWH(w * 0.40, 0, w * 0.60, h), p);
        p.color = _fGold;
        canvas.drawCircle(Offset(w * 0.40, h * 0.5), h * 0.18, p);
        p.color = _fRed;
        canvas.drawCircle(Offset(w * 0.40, h * 0.5), h * 0.10, p);
      case 'ES':
        p.color = _fRed;
        canvas.drawRect(Rect.fromLTWH(0, 0, w, h * 0.25), p);
        canvas.drawRect(Rect.fromLTWH(0, h * 0.75, w, h * 0.25), p);
        p.color = _fGold;
        canvas.drawRect(Rect.fromLTWH(0, h * 0.25, w, h * 0.50), p);
        p.color = _fCrimson;
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
              center: Offset(w * 0.30, h * 0.50),
              width: w * 0.11,
              height: h * 0.24,
            ),
            Radius.circular(h * 0.04),
          ),
          p,
        );
      case 'FI':
        _paintNordicCross(canvas, size, p, _fWhite, _fNavy);
      case 'SE':
        _paintNordicCross(canvas, size, p, _fBlue, _fGold);
      case 'DK':
        _paintNordicCross(canvas, size, p, _fRed, _fWhite);
      case 'NO':
        _paintNordicCross(
          canvas,
          size,
          p,
          _fRed,
          _fNavy,
          outerCross: _fWhite,
        );
      case 'CH':
        p.color = _fRed;
        canvas.drawRect(Rect.fromLTWH(0, 0, w, h), p);
        p.color = _fWhite;
        canvas.drawRect(
          Rect.fromCenter(
            center: Offset(w * 0.5, h * 0.5),
            width: w * 0.56,
            height: h * 0.20,
          ),
          p,
        );
        canvas.drawRect(
          Rect.fromCenter(
            center: Offset(w * 0.5, h * 0.5),
            width: w * 0.20,
            height: h * 0.56,
          ),
          p,
        );
      case 'CZ':
        _paintHorizBands(canvas, size, p, const [_fWhite, _fRed]);
        p.color = _fNavy;
        final czTri = Path()
          ..moveTo(0, 0)
          ..lineTo(w * 0.50, h * 0.50)
          ..lineTo(0, h)
          ..close();
        canvas.drawPath(czTri, p);
      case 'AE':
        p.color = _fRed;
        canvas.drawRect(Rect.fromLTWH(0, 0, w * 0.26, h), p);
        final bandH = h / 3;
        final bands = const [_fGreen, _fWhite, _fBlack];
        for (var i = 0; i < 3; i++) {
          p.color = bands[i];
          canvas.drawRect(
            Rect.fromLTWH(w * 0.26, i * bandH, w * 0.74, bandH + 0.4),
            p,
          );
        }
      case 'IR':
        _paintHorizBands(canvas, size, p, const [_fGreen, _fWhite, _fRed]);
        p.color = _fCrimson;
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
        canvas.drawLine(Offset(cx, cy - r * 1.05), Offset(cx, cy + r * 0.95), p);
      case 'TR':
        p.color = _fRed;
        canvas.drawRect(Rect.fromLTWH(0, 0, w, h), p);
        p.color = _fWhite;
        canvas.drawCircle(Offset(w * 0.39, h * 0.50), h * 0.22, p);
        p.color = _fRed;
        canvas.drawCircle(Offset(w * 0.445, h * 0.50), h * 0.175, p);
        p.color = _fWhite;
        _paintStar(canvas, Offset(w * 0.65, h * 0.50), h * 0.105, 5, p);
      case 'IN':
        _paintHorizBands(canvas, size, p, const [_fSaffron, _fWhite, _fGreen]);
        p.color = _fNavy;
        p.style = PaintingStyle.stroke;
        p.strokeWidth = math.max(0.9, h * 0.045);
        canvas.drawCircle(Offset(w * 0.5, h * 0.5), h * 0.135, p);
        p.style = PaintingStyle.fill;
        canvas.drawCircle(Offset(w * 0.5, h * 0.5), h * 0.035, p);
      case 'BR':
        p.color = _fForest;
        canvas.drawRect(Rect.fromLTWH(0, 0, w, h), p);
        p.color = _fGold;
        final diamond = Path()
          ..moveTo(w * 0.50, h * 0.14)
          ..lineTo(w * 0.86, h * 0.50)
          ..lineTo(w * 0.50, h * 0.86)
          ..lineTo(w * 0.14, h * 0.50)
          ..close();
        canvas.drawPath(diamond, p);
        p.color = _fNavy;
        canvas.drawCircle(Offset(w * 0.50, h * 0.50), h * 0.20, p);
        final arc = Paint()
          ..color = _fWhite
          ..strokeWidth = math.max(1.0, h * 0.055)
          ..style = PaintingStyle.stroke
          ..isAntiAlias = true;
        canvas.drawLine(
          Offset(w * 0.36, h * 0.47),
          Offset(w * 0.64, h * 0.54),
          arc,
        );
      case 'JP':
        p.color = _fWhite;
        canvas.drawRect(Rect.fromLTWH(0, 0, w, h), p);
        p.color = _fCrimson;
        canvas.drawCircle(Offset(w * 0.5, h * 0.5), h * 0.27, p);
      case 'KR':
        p.color = _fWhite;
        canvas.drawRect(Rect.fromLTWH(0, 0, w, h), p);
        final r = h * 0.24;
        final center = Offset(w * 0.5, h * 0.5);
        p.color = _fRed;
        canvas.drawArc(
          Rect.fromCircle(center: center, radius: r),
          math.pi,
          math.pi,
          true,
          p,
        );
        p.color = _fBlue;
        canvas.drawArc(
          Rect.fromCircle(center: center, radius: r),
          0,
          math.pi,
          true,
          p,
        );
        p.color = _fRed;
        canvas.drawCircle(Offset(center.dx - r * 0.5, center.dy), r * 0.5, p);
        p.color = _fBlue;
        canvas.drawCircle(Offset(center.dx + r * 0.5, center.dy), r * 0.5, p);
        final barPaint = Paint()
          ..color = _fBlack
          ..strokeWidth = math.max(1.0, h * 0.05)
          ..strokeCap = StrokeCap.round
          ..isAntiAlias = true;
        for (final signX in const [-1.0, 1.0]) {
          for (final signY in const [-1.0, 1.0]) {
            final bx = center.dx + signX * w * 0.29;
            final by = center.dy + signY * h * 0.26;
            canvas.drawLine(
              Offset(bx - w * 0.05, by - signX * signY * h * 0.04),
              Offset(bx + w * 0.05, by + signX * signY * h * 0.04),
              barPaint,
            );
          }
        }
      case 'TW':
        p.color = _fRed;
        canvas.drawRect(Rect.fromLTWH(0, 0, w, h), p);
        p.color = _fNavy;
        canvas.drawRect(Rect.fromLTWH(0, 0, w * 0.50, h * 0.52), p);
        p.color = _fWhite;
        _paintStar(canvas, Offset(w * 0.25, h * 0.26), h * 0.145, 12, p);
      case 'HK':
        p.color = _fCrimson;
        canvas.drawRect(Rect.fromLTWH(0, 0, w, h), p);
        p.color = _fWhite;
        for (var i = 0; i < 5; i++) {
          final angle = -math.pi / 2 + i * (2 * math.pi / 5);
          canvas.drawCircle(
            Offset(
              w * 0.50 + math.cos(angle) * h * 0.16,
              h * 0.50 + math.sin(angle) * h * 0.16,
            ),
            h * 0.085,
            p,
          );
        }
      case 'CA':
        p.color = _fRed;
        canvas.drawRect(Rect.fromLTWH(0, 0, w * 0.22, h), p);
        canvas.drawRect(Rect.fromLTWH(w * 0.78, 0, w * 0.22, h), p);
        p.color = _fWhite;
        canvas.drawRect(Rect.fromLTWH(w * 0.22, 0, w * 0.56, h), p);
        p.color = _fRed;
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
        _paintHorizBands(canvas, size, p, const [_fRed, _fWhite]);
        p.color = _fWhite;
        canvas.drawCircle(Offset(w * 0.22, h * 0.25), h * 0.155, p);
        p.color = _fRed;
        canvas.drawCircle(Offset(w * 0.26, h * 0.25), h * 0.14, p);
        p.color = _fWhite;
        final rStar = h * 0.095;
        for (var i = 0; i < 5; i++) {
          final a = -math.pi / 2 + (i * 2 * math.pi / 5);
          canvas.drawCircle(
            Offset(w * 0.28 + math.cos(a) * rStar, h * 0.25 + math.sin(a) * rStar),
            math.max(0.8, h * 0.032),
            p,
          );
        }
      case 'GR':
        const stripeCount = 9;
        final sh = h / stripeCount;
        for (var i = 0; i < stripeCount; i++) {
          p.color = i.isEven ? _fBlue : _fWhite;
          canvas.drawRect(Rect.fromLTWH(0, i * sh, w, sh + 0.35), p);
        }
        p.color = _fBlue;
        final cw = w * 0.42;
        final ch = sh * 5;
        canvas.drawRect(Rect.fromLTWH(0, 0, cw, ch), p);
        p.color = _fWhite;
        canvas.drawRect(Rect.fromLTWH(0, ch * 0.40, cw, ch * 0.20), p);
        canvas.drawRect(Rect.fromLTWH(cw * 0.40, 0, cw * 0.20, ch), p);
      case 'US':
        const stripeCount = 7;
        final sh = h / stripeCount;
        for (var i = 0; i < stripeCount; i++) {
          p.color = i.isEven ? _fCrimson : _fWhite;
          canvas.drawRect(Rect.fromLTWH(0, i * sh, w, sh + 0.4), p);
        }
        p.color = _fNavy;
        final cw = w * 0.46;
        final ch = sh * 4;
        canvas.drawRect(Rect.fromLTWH(0, 0, cw, ch), p);
        p.color = _fWhite;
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
        _paintUnionJack(canvas, Rect.fromLTWH(0, 0, w, h));
      case 'AU':
        p.color = _fNavy;
        canvas.drawRect(Rect.fromLTWH(0, 0, w, h), p);
        _paintUnionJack(canvas, Rect.fromLTWH(0, 0, w * 0.48, h * 0.50));
        p.color = _fWhite;
        _paintStar(canvas, Offset(w * 0.24, h * 0.74), h * 0.11, 7, p);
        for (final pt in const [
          Offset(0.75, 0.24),
          Offset(0.64, 0.46),
          Offset(0.86, 0.43),
          Offset(0.75, 0.75),
        ]) {
          _paintStar(canvas, Offset(w * pt.dx, h * pt.dy), h * 0.06, 5, p);
        }
      case 'NZ':
        p.color = _fNavy;
        canvas.drawRect(Rect.fromLTWH(0, 0, w, h), p);
        _paintUnionJack(canvas, Rect.fromLTWH(0, 0, w * 0.48, h * 0.50));
        for (final pt in const [
          Offset(0.75, 0.22),
          Offset(0.64, 0.45),
          Offset(0.86, 0.42),
          Offset(0.75, 0.76),
        ]) {
          final c = Offset(w * pt.dx, h * pt.dy);
          p.color = _fWhite;
          _paintStar(canvas, c, h * 0.075, 5, p);
          p.color = _fRed;
          _paintStar(canvas, c, h * 0.048, 5, p);
        }
      case 'ZA':
        p.color = _fRed;
        canvas.drawRect(Rect.fromLTWH(0, 0, w, h * 0.36), p);
        p.color = _fNavy;
        canvas.drawRect(Rect.fromLTWH(0, h * 0.64, w, h * 0.36), p);
        p.color = _fWhite;
        canvas.drawRect(Rect.fromLTWH(0, h * 0.32, w, h * 0.36), p);
        final yWhite = Path()
          ..moveTo(w * 0.06, 0)
          ..lineTo(w * 0.44, h * 0.33)
          ..lineTo(w, h * 0.33)
          ..lineTo(w, h * 0.67)
          ..lineTo(w * 0.44, h * 0.67)
          ..lineTo(w * 0.06, h)
          ..lineTo(0, h)
          ..lineTo(0, 0)
          ..close();
        canvas.drawPath(yWhite, p);
        p.color = _fGreen;
        final yGreen = Path()
          ..moveTo(0, 0)
          ..lineTo(w * 0.04, 0)
          ..lineTo(w * 0.43, h * 0.39)
          ..lineTo(w, h * 0.39)
          ..lineTo(w, h * 0.61)
          ..lineTo(w * 0.43, h * 0.61)
          ..lineTo(w * 0.04, h)
          ..lineTo(0, h)
          ..close();
        canvas.drawPath(yGreen, p);
        p.color = _fGold;
        final hoistGold = Path()
          ..moveTo(0, h * 0.14)
          ..lineTo(w * 0.33, h * 0.50)
          ..lineTo(0, h * 0.86)
          ..close();
        canvas.drawPath(hoistGold, p);
        p.color = _fBlack;
        final hoistBlack = Path()
          ..moveTo(0, h * 0.24)
          ..lineTo(w * 0.24, h * 0.50)
          ..lineTo(0, h * 0.76)
          ..close();
        canvas.drawPath(hoistBlack, p);
    }
  }

  void _paintUnionJack(Canvas canvas, Rect rect) {
    final l = rect.left;
    final t = rect.top;
    final w = rect.width;
    final h = rect.height;
    final bgPaint = Paint()
      ..color = _fNavy
      ..isAntiAlias = true;
    canvas.drawRect(rect, bgPaint);

    canvas.save();
    canvas.clipRect(rect);
    final diagWhite = Paint()
      ..color = _fWhite
      ..strokeWidth = h * 0.20
      ..style = PaintingStyle.stroke
      ..isAntiAlias = true;
    canvas.drawLine(Offset(l, t), Offset(l + w, t + h), diagWhite);
    canvas.drawLine(Offset(l, t + h), Offset(l + w, t), diagWhite);

    final diagRed = Paint()
      ..color = _fCrimson
      ..strokeWidth = h * 0.09
      ..style = PaintingStyle.stroke
      ..isAntiAlias = true;
    canvas.drawLine(Offset(l, t), Offset(l + w, t + h), diagRed);
    canvas.drawLine(Offset(l, t + h), Offset(l + w, t), diagRed);

    final crossWhite = Paint()
      ..color = _fWhite
      ..isAntiAlias = true;
    canvas.drawRect(Rect.fromLTWH(l, t + h * 0.34, w, h * 0.32), crossWhite);
    canvas.drawRect(Rect.fromLTWH(l + w * 0.38, t, w * 0.24, h), crossWhite);

    final crossRed = Paint()
      ..color = _fCrimson
      ..isAntiAlias = true;
    canvas.drawRect(Rect.fromLTWH(l, t + h * 0.40, w, h * 0.20), crossRed);
    canvas.drawRect(Rect.fromLTWH(l + w * 0.42, t, w * 0.16, h), crossRed);
    canvas.restore();
  }

  void _paintNordicCross(
    Canvas canvas,
    Size size,
    Paint p,
    Color bg,
    Color cross, {
    Color? outerCross,
  }) {
    final w = size.width;
    final h = size.height;
    p.color = bg;
    canvas.drawRect(Rect.fromLTWH(0, 0, w, h), p);
    if (outerCross != null) {
      p.color = outerCross;
      canvas.drawRect(Rect.fromLTWH(0, h * 0.34, w, h * 0.32), p);
      canvas.drawRect(Rect.fromLTWH(w * 0.28, 0, w * 0.28, h), p);
      p.color = cross;
      canvas.drawRect(Rect.fromLTWH(0, h * 0.41, w, h * 0.18), p);
      canvas.drawRect(Rect.fromLTWH(w * 0.34, 0, w * 0.16, h), p);
    } else {
      p.color = cross;
      canvas.drawRect(Rect.fromLTWH(0, h * 0.37, w, h * 0.26), p);
      canvas.drawRect(Rect.fromLTWH(w * 0.30, 0, w * 0.22, h), p);
    }
  }

  void _paintStar(
    Canvas canvas,
    Offset center,
    double outerR,
    int points,
    Paint p,
  ) {
    final path = Path();
    final innerR = outerR * 0.42;
    for (var i = 0; i < points * 2; i++) {
      final r = i.isEven ? outerR : innerR;
      final a = -math.pi / 2 + i * (math.pi / points);
      final pt = Offset(center.dx + math.cos(a) * r, center.dy + math.sin(a) * r);
      if (i == 0) {
        path.moveTo(pt.dx, pt.dy);
      } else {
        path.lineTo(pt.dx, pt.dy);
      }
    }
    path.close();
    canvas.drawPath(path, p);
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
